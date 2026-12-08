// Command novadrop-mcp exposes NovaDrop's local download manager to MCP-aware
// AI assistants (Claude Desktop, Cursor, VS Code, etc.) over standard input
// and output using github.com/modelcontextprotocol/go-sdk.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/modelcontextprotocol/go-sdk/mcp"

	"novadrop/internal/appdirs"
)

// version is injected at release build time via -ldflags "-X main.version=...".
var version = "1.0.0"

// daemonInfo mirrors the JSON file written by novadropd on startup.
type daemonInfo struct {
	Port  int    `json:"port"`
	Token string `json:"token"`
	PID   int    `json:"pid"`
}

// daemonClient communicates exclusively with the local novadropd HTTP API.
type daemonClient struct {
	dataDir    string
	baseURL    string
	token      string
	httpClient *http.Client
}

func newDaemonClient(dataDir string) *daemonClient {
	return &daemonClient{
		dataDir: dataDir,
		httpClient: &http.Client{
			Timeout: 30 * time.Second,
		},
	}
}

func (c *daemonClient) resolveEndpoint() (string, string, error) {
	if c.baseURL != "" && c.token != "" {
		return c.baseURL, c.token, nil
	}
	dir := c.dataDir
	if dir == "" {
		var err error
		dir, err = appdirs.DataDir()
		if err != nil {
			return "", "", fmt.Errorf("resolve NovaDrop data directory: %w", err)
		}
	}
	raw, err := os.ReadFile(filepath.Join(dir, "daemon.json"))
	if err != nil {
		return "", "", errors.New("NovaDrop daemon is not running (daemon.json not found)")
	}
	var info daemonInfo
	if err := json.Unmarshal(raw, &info); err != nil || info.Port <= 0 || info.Token == "" {
		return "", "", errors.New("NovaDrop daemon.json is invalid; restart NovaDrop")
	}
	return fmt.Sprintf("http://127.0.0.1:%d", info.Port), info.Token, nil
}

func (c *daemonClient) doJSON(ctx context.Context, method, path string, reqBody any, out any) error {
	baseURL, token, err := c.resolveEndpoint()
	if err != nil {
		return err
	}

	var bodyReader io.Reader
	if reqBody != nil {
		b, err := json.Marshal(reqBody)
		if err != nil {
			return err
		}
		bodyReader = strings.NewReader(string(b))
	}

	req, err := http.NewRequestWithContext(ctx, method, baseURL+path, bodyReader)
	if err != nil {
		return err
	}
	req.Header.Set("X-Auth-Token", token)
	if reqBody != nil {
		req.Header.Set("Content-Type", "application/json")
	}

	resp, err := c.httpClient.Do(req)
	if err != nil {
		return fmt.Errorf("cannot reach NovaDrop daemon: %w", err)
	}
	defer resp.Body.Close()

	respBytes, err := io.ReadAll(io.LimitReader(resp.Body, 4*1024*1024))
	if err != nil {
		return err
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		var errObj struct {
			Error string `json:"error"`
		}
		if json.Unmarshal(respBytes, &errObj) == nil && errObj.Error != "" {
			return fmt.Errorf("daemon error (%d): %s", resp.StatusCode, errObj.Error)
		}
		return fmt.Errorf("daemon error (%d)", resp.StatusCode)
	}

	if out != nil && len(respBytes) > 0 {
		if err := json.Unmarshal(respBytes, out); err != nil {
			return fmt.Errorf("decode daemon response: %w", err)
		}
	}
	return nil
}

func (c *daemonClient) listDownloads(ctx context.Context, status string) ([]map[string]any, error) {
	path := "/api/v1/downloads"
	if s := strings.TrimSpace(status); s != "" {
		path += "?status=" + url.QueryEscape(s)
	}
	var items []map[string]any
	if err := c.doJSON(ctx, http.MethodGet, path, nil, &items); err != nil {
		return nil, err
	}
	if items == nil {
		items = []map[string]any{}
	}
	return items, nil
}

func (c *daemonClient) getDownload(ctx context.Context, id string) (map[string]any, error) {
	var item map[string]any
	if err := c.doJSON(ctx, http.MethodGet, "/api/v1/downloads/"+url.PathEscape(id), nil, &item); err != nil {
		return nil, err
	}
	return item, nil
}

func (c *daemonClient) addHTTPDownload(ctx context.Context, rawURL, saveDir, fileName string) (map[string]any, error) {
	payload := map[string]any{
		"url":      rawURL,
		"startNow": true,
	}
	if saveDir != "" {
		payload["savePath"] = saveDir
	}
	if fileName != "" {
		payload["fileName"] = fileName
	}
	var resp map[string]any
	if err := c.doJSON(ctx, http.MethodPost, "/api/v1/downloads", payload, &resp); err != nil {
		return nil, err
	}
	return resp, nil
}

func (c *daemonClient) addMagnetDownload(ctx context.Context, magnetURL, saveDir string) (map[string]any, error) {
	var meta struct {
		ID    string `json:"id"`
		Name  string `json:"name"`
		Files []struct {
			Index int `json:"index"`
		} `json:"files"`
	}
	if err := c.doJSON(ctx, http.MethodPost, "/api/v1/torrents", map[string]any{
		"magnet": magnetURL,
	}, &meta); err != nil {
		return nil, err
	}
	if meta.ID == "" {
		return nil, errors.New("daemon did not return a torrent id")
	}

	indexes := make([]int, 0, len(meta.Files))
	for _, f := range meta.Files {
		indexes = append(indexes, f.Index)
	}
	startPayload := map[string]any{
		"fileIndexes": indexes,
	}
	if saveDir != "" {
		startPayload["savePath"] = saveDir
	}
	var started map[string]any
	if err := c.doJSON(ctx, http.MethodPost, "/api/v1/torrents/"+url.PathEscape(meta.ID)+"/start", startPayload, &started); err != nil {
		return nil, err
	}
	return started, nil
}

func (c *daemonClient) pauseDownload(ctx context.Context, id string) (map[string]any, error) {
	var resp map[string]any
	if err := c.doJSON(ctx, http.MethodPost, "/api/v1/downloads/"+url.PathEscape(id)+"/pause", nil, &resp); err != nil {
		return nil, err
	}
	return resp, nil
}

func (c *daemonClient) resumeDownload(ctx context.Context, id string) (map[string]any, error) {
	var resp map[string]any
	if err := c.doJSON(ctx, http.MethodPost, "/api/v1/downloads/"+url.PathEscape(id)+"/resume", nil, &resp); err != nil {
		return nil, err
	}
	return resp, nil
}

func (c *daemonClient) removeDownload(ctx context.Context, id string, deleteFile bool) (map[string]any, error) {
	path := "/api/v1/downloads/" + url.PathEscape(id)
	if deleteFile {
		path += "?deleteFile=true"
	}
	var resp map[string]any
	if err := c.doJSON(ctx, http.MethodDelete, path, nil, &resp); err != nil {
		return nil, err
	}
	return resp, nil
}

func main() {
	dataDir := flag.String("data-dir", "", "optional override for NovaDrop data directory")
	showVersion := flag.Bool("version", false, "print novadrop-mcp version and exit")
	flag.Parse()

	if *showVersion {
		fmt.Printf("novadrop-mcp %s\n", version)
		return
	}

	homeDir, err := os.UserHomeDir()
	if err != nil {
		fmt.Fprintf(os.Stderr, "novadrop-mcp: resolve user home directory: %v\n", err)
		os.Exit(1)
	}

	client := newDaemonClient(*dataDir)
	srv := newMCPServer(client, homeDir)

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	if err := srv.Run(ctx, &mcp.StdioTransport{}); err != nil && !errors.Is(err, context.Canceled) {
		fmt.Fprintf(os.Stderr, "novadrop-mcp: %v\n", err)
		os.Exit(1)
	}
}

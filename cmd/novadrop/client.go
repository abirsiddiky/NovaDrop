package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"github.com/gorilla/websocket"

	"novadrop/internal/appdirs"
)

// ErrDaemonUnreachable indicates the CLI could not connect to or start novadropd.
var ErrDaemonUnreachable = errors.New("daemon unreachable")

type daemonInfo struct {
	Port  int    `json:"port"`
	Token string `json:"token"`
	PID   int    `json:"pid"`
}

// daemonClient talks to the local novadropd HTTP and WebSocket API.
type daemonClient struct {
	baseURL string
	wsURL   string
	token   string
	http    *http.Client
}

func connectOrStartDaemon(dataDirOverride string) (*daemonClient, error) {
	dataDir := dataDirOverride
	if dataDir == "" {
		var err error
		dataDir, err = appdirs.DataDir()
		if err != nil {
			return nil, fmt.Errorf("%w: resolve data dir: %v", ErrDaemonUnreachable, err)
		}
	}

	infoPath := filepath.Join(dataDir, "daemon.json")
	if c, err := tryConnect(infoPath); err == nil {
		return c, nil
	}

	// Daemon is not running; try starting novadropd automatically.
	if err := spawnDaemon(dataDirOverride); err != nil {
		return nil, fmt.Errorf("%w: %v", ErrDaemonUnreachable, err)
	}

	deadline := time.Now().Add(900 * time.Millisecond)
	for time.Now().Before(deadline) {
		if c, err := tryConnect(infoPath); err == nil {
			return c, nil
		}
		time.Sleep(100 * time.Millisecond)
	}
	return nil, fmt.Errorf("%w: timed out waiting for novadropd", ErrDaemonUnreachable)
}

func tryConnect(infoPath string) (*daemonClient, error) {
	raw, err := os.ReadFile(infoPath)
	if err != nil {
		return nil, err
	}
	var info daemonInfo
	if err := json.Unmarshal(raw, &info); err != nil {
		return nil, err
	}
	if info.Port <= 0 || strings.TrimSpace(info.Token) == "" {
		return nil, errors.New("invalid daemon.json")
	}

	transport := &http.Transport{
		DialContext: (&net.Dialer{Timeout: 400 * time.Millisecond}).DialContext,
	}
	healthClient := &http.Client{Transport: transport, Timeout: 700 * time.Millisecond}
	c := &daemonClient{
		baseURL: fmt.Sprintf("http://127.0.0.1:%d", info.Port),
		wsURL:   fmt.Sprintf("ws://127.0.0.1:%d", info.Port),
		token:   info.Token,
		http:    healthClient,
	}

	var health struct {
		OK bool `json:"ok"`
	}
	if status, err := c.doJSON(http.MethodGet, "/api/v1/health", nil, &health); err != nil || status != http.StatusOK || !health.OK {
		return nil, errors.New("daemon health check failed")
	}
	// Once connected, allow standard API calls while still failing fast on dead loopback sockets.
	c.http = &http.Client{Transport: transport, Timeout: 8 * time.Second}
	return c, nil
}

func spawnDaemon(dataDirOverride string) error {
	daemonName := "novadropd"
	if runtime.GOOS == "windows" {
		daemonName += ".exe"
	}

	var daemonPath string
	if exeDir, err := appdirs.ExecutableDir(); err == nil {
		candidate := filepath.Join(exeDir, daemonName)
		if _, err := os.Stat(candidate); err == nil {
			daemonPath = candidate
		}
	}
	if daemonPath == "" {
		found, err := exec.LookPath(daemonName)
		if err != nil {
			return fmt.Errorf("could not locate %s", daemonName)
		}
		daemonPath = found
	}

	var args []string
	if dataDirOverride != "" {
		args = append(args, "--data-dir", dataDirOverride)
	}
	cmd := exec.Command(daemonPath, args...)
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("start %s: %w", daemonName, err)
	}
	return nil
}

func (c *daemonClient) doJSON(method, path string, reqBody any, respOut any) (int, error) {
	var bodyReader io.Reader
	if reqBody != nil {
		b, err := json.Marshal(reqBody)
		if err != nil {
			return 0, err
		}
		bodyReader = bytes.NewReader(b)
	}

	req, err := http.NewRequest(method, c.baseURL+path, bodyReader)
	if err != nil {
		return 0, err
	}
	req.Header.Set("X-Auth-Token", c.token)
	if reqBody != nil {
		req.Header.Set("Content-Type", "application/json")
	}

	resp, err := c.http.Do(req)
	if err != nil {
		return 0, fmt.Errorf("%w: %v", ErrDaemonUnreachable, err)
	}
	defer resp.Body.Close()

	raw, err := io.ReadAll(io.LimitReader(resp.Body, 8*1024*1024))
	if err != nil {
		return resp.StatusCode, err
	}

	if resp.StatusCode >= 400 {
		var apiErr struct {
			Error      string `json:"error"`
			Duplicate  bool   `json:"duplicate"`
			ExistingID string `json:"existingId"`
		}
		if json.Unmarshal(raw, &apiErr) == nil {
			if apiErr.Duplicate {
				return resp.StatusCode, fmt.Errorf("duplicate download already exists (id=%s)", apiErr.ExistingID)
			}
			if apiErr.Error != "" {
				return resp.StatusCode, errors.New(apiErr.Error)
			}
		}
		return resp.StatusCode, fmt.Errorf("daemon returned HTTP %d", resp.StatusCode)
	}

	if respOut != nil && len(raw) > 0 {
		if err := json.Unmarshal(raw, respOut); err != nil {
			return resp.StatusCode, fmt.Errorf("decode response: %w", err)
		}
	}
	return resp.StatusCode, nil
}

func (c *daemonClient) dialEvents() (*websocket.Conn, error) {
	u := fmt.Sprintf("%s/api/v1/events?token=%s", c.wsURL, url.QueryEscape(c.token))
	conn, _, err := websocket.DefaultDialer.Dial(u, nil)
	if err != nil {
		return nil, fmt.Errorf("%w: connect events stream: %v", ErrDaemonUnreachable, err)
	}
	return conn, nil
}

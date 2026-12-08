package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

func TestValidateDownloadURL(t *testing.T) {
	valid := []struct {
		url    string
		scheme string
	}{
		{"https://example.com/archive.zip", "https"},
		{"http://localhost:8080/file.bin", "http"},
		{"magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=test", "magnet"},
	}
	for _, tc := range valid {
		got, err := validateDownloadURL(tc.url)
		if err != nil {
			t.Fatalf("expected valid URL %q, got error: %v", tc.url, err)
		}
		if got != tc.scheme {
			t.Fatalf("expected scheme %q for %q, got %q", tc.scheme, tc.url, got)
		}
	}

	invalid := []string{
		"",
		"file:///C:/Windows/System32/cmd.exe",
		"ftp://files.example.com/a.zip",
		"javascript:alert(1)",
		"https:///missing-host",
		"magnet:?dn=missing-xt",
	}
	for _, raw := range invalid {
		if _, err := validateDownloadURL(raw); err == nil {
			t.Fatalf("expected error for invalid URL %q, got nil", raw)
		}
	}
}

func TestValidateSaveDir(t *testing.T) {
	root := t.TempDir()
	home := filepath.Join(root, "home")
	outside := filepath.Join(root, "outside")
	if err := os.MkdirAll(filepath.Join(home, "Downloads"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(outside, 0o755); err != nil {
		t.Fatal(err)
	}

	// Empty saveDir is allowed (daemon default).
	if got, err := validateSaveDir("", home); err != nil || got != "" {
		t.Fatalf("expected empty saveDir allowed, got %q, %v", got, err)
	}

	// Subfolder inside home (existing or non-existing) is allowed.
	inside := filepath.Join(home, "Downloads", "ISOs")
	wantInside, err := canonicalizeWithNonExistentTail(inside)
	if err != nil {
		t.Fatal(err)
	}
	if got, err := validateSaveDir(inside, home); err != nil {
		t.Fatalf("expected inside-home saveDir allowed, got error: %v", err)
	} else if got != wantInside {
		t.Fatalf("expected %q, got %q", wantInside, got)
	}

	// Direct outside directory must be rejected.
	if _, err := validateSaveDir(outside, home); err == nil {
		t.Fatalf("expected outside directory %q to be rejected", outside)
	}

	// Path traversal escaping home must be rejected.
	traversal := filepath.Join(home, "Downloads", "..", "..", "outside")
	if _, err := validateSaveDir(traversal, home); err == nil {
		t.Fatalf("expected traversal path %q to be rejected", traversal)
	}
}

func TestMCPServerEndToEnd(t *testing.T) {
	const testToken = "mcp-test-secret-token"

	var lastMethod, lastPath string
	var lastBody map[string]any

	mockDaemon := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-Auth-Token") != testToken {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		lastMethod = r.Method
		lastPath = r.URL.RequestURI()
		lastBody = nil
		if r.Body != nil {
			_ = json.NewDecoder(r.Body).Decode(&lastBody)
		}

		w.Header().Set("Content-Type", "application/json")
		switch {
		case r.Method == http.MethodGet && strings.HasPrefix(r.URL.Path, "/api/v1/downloads") && r.URL.Path == "/api/v1/downloads":
			_ = json.NewEncoder(w).Encode([]map[string]any{
				{"id": "dl-1", "fileName": "ubuntu.iso", "status": "downloading", "totalSize": 1000, "downloaded": 500},
			})
		case r.Method == http.MethodPost && r.URL.Path == "/api/v1/downloads":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"duplicate": false,
				"download":  map[string]any{"id": "dl-2", "fileName": "bundle.zip", "status": "downloading"},
			})
		case r.Method == http.MethodPost && r.URL.Path == "/api/v1/torrents":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"id":    "tor-1",
				"name":  "distro.iso",
				"files": []map[string]any{{"index": 0, "path": "distro.iso", "size": 4096}},
			})
		case r.Method == http.MethodPost && r.URL.Path == "/api/v1/torrents/tor-1/start":
			_ = json.NewEncoder(w).Encode(map[string]any{"id": "tor-1", "status": "downloading"})
		case r.Method == http.MethodPost && r.URL.Path == "/api/v1/downloads/dl-1/pause":
			_ = json.NewEncoder(w).Encode(map[string]any{"id": "dl-1", "status": "paused"})
		case r.Method == http.MethodPost && r.URL.Path == "/api/v1/downloads/dl-1/resume":
			_ = json.NewEncoder(w).Encode(map[string]any{"id": "dl-1", "status": "downloading"})
		case r.Method == http.MethodGet && r.URL.Path == "/api/v1/downloads/dl-1":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"id":         "dl-1",
				"fileName":   "ubuntu.iso",
				"filePath":   "/home/user/Downloads/ubuntu.iso",
				"status":     "downloading",
				"totalSize":  1000,
				"downloaded": 250,
				"speedBps":   50,
				"etaSeconds": 15,
			})
		case r.Method == http.MethodDelete && r.URL.Path == "/api/v1/downloads/dl-1":
			_ = json.NewEncoder(w).Encode(map[string]any{"deleted": true})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer mockDaemon.Close()

	home := t.TempDir()
	client := &daemonClient{
		baseURL:    mockDaemon.URL,
		token:      testToken,
		httpClient: mockDaemon.Client(),
	}

	srv := newMCPServer(client, home)
	serverTransport, clientTransport := mcp.NewInMemoryTransports()

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	serverSession, err := srv.Connect(ctx, serverTransport, nil)
	if err != nil {
		t.Fatalf("server connect: %v", err)
	}
	defer serverSession.Close()

	mcpClient := mcp.NewClient(&mcp.Implementation{Name: "test-client", Version: "1.0.0"}, nil)
	clientSession, err := mcpClient.Connect(ctx, clientTransport, nil)
	if err != nil {
		t.Fatalf("client connect: %v", err)
	}
	defer clientSession.Close()

	// 1. Verify all 6 tools are registered with descriptions.
	toolsRes, err := clientSession.ListTools(ctx, &mcp.ListToolsParams{})
	if err != nil {
		t.Fatalf("ListTools: %v", err)
	}
	if len(toolsRes.Tools) != 6 {
		t.Fatalf("expected 6 tools, got %d", len(toolsRes.Tools))
	}

	// 2. list_downloads with status filter.
	res, err := clientSession.CallTool(ctx, &mcp.CallToolParams{
		Name:      "list_downloads",
		Arguments: map[string]any{"status": "downloading"},
	})
	if err != nil || res.IsError {
		t.Fatalf("list_downloads failed: err=%v, res=%+v", err, res)
	}
	if lastPath != "/api/v1/downloads?status=downloading" {
		t.Fatalf("unexpected list path: %s", lastPath)
	}

	// 3. add_download rejects file:// scheme and saveDir outside home.
	badSchemeRes, err := clientSession.CallTool(ctx, &mcp.CallToolParams{
		Name:      "add_download",
		Arguments: map[string]any{"url": "file:///etc/passwd"},
	})
	if err != nil {
		t.Fatalf("unexpected protocol error: %v", err)
	}
	if !badSchemeRes.IsError {
		t.Fatalf("expected tool error for file:// URL")
	}

	outsideDir := filepath.Join(filepath.Dir(home), "not-allowed-outside-home")
	badDirRes, err := clientSession.CallTool(ctx, &mcp.CallToolParams{
		Name: "add_download",
		Arguments: map[string]any{
			"url":     "https://example.com/test.zip",
			"saveDir": outsideDir,
		},
	})
	if err != nil {
		t.Fatalf("unexpected protocol error: %v", err)
	}
	if !badDirRes.IsError {
		t.Fatalf("expected tool error for saveDir outside home")
	}

	// 4. add_download accepts valid HTTPS inside home.
	insideDir := filepath.Join(home, "Downloads")
	addRes, err := clientSession.CallTool(ctx, &mcp.CallToolParams{
		Name: "add_download",
		Arguments: map[string]any{
			"url":      "https://example.com/bundle.zip",
			"saveDir":  insideDir,
			"fileName": "bundle.zip",
		},
	})
	if err != nil || addRes.IsError {
		t.Fatalf("add_download valid failed: err=%v res=%+v", err, addRes)
	}
	if lastMethod != http.MethodPost || lastPath != "/api/v1/downloads" {
		t.Fatalf("unexpected add call: %s %s", lastMethod, lastPath)
	}

	// 5. add_download accepts magnet link and routes to torrent endpoints.
	magRes, err := clientSession.CallTool(ctx, &mcp.CallToolParams{
		Name: "add_download",
		Arguments: map[string]any{
			"url": "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567",
		},
	})
	if err != nil || magRes.IsError {
		t.Fatalf("add_download magnet failed: err=%v res=%+v", err, magRes)
	}
	if lastPath != "/api/v1/torrents/tor-1/start" {
		t.Fatalf("expected torrent start call, got %s", lastPath)
	}

	// 6. pause_download, resume_download, get_status, remove_download.
	for _, tc := range []struct {
		name string
		args map[string]any
		want string
	}{
		{"pause_download", map[string]any{"id": "dl-1"}, "/api/v1/downloads/dl-1/pause"},
		{"resume_download", map[string]any{"id": "dl-1"}, "/api/v1/downloads/dl-1/resume"},
		{"get_status", map[string]any{"id": "dl-1"}, "/api/v1/downloads/dl-1"},
		{"remove_download", map[string]any{"id": "dl-1", "deleteFile": true}, "/api/v1/downloads/dl-1?deleteFile=true"},
	} {
		r, err := clientSession.CallTool(ctx, &mcp.CallToolParams{Name: tc.name, Arguments: tc.args})
		if err != nil || r.IsError {
			t.Fatalf("%s failed: err=%v res=%+v", tc.name, err, r)
		}
		if lastPath != tc.want {
			t.Fatalf("%s: expected path %s, got %s", tc.name, tc.want, lastPath)
		}
	}
}

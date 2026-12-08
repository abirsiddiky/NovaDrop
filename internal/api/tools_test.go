package api

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"

	"novadrop/internal/manager"
	"novadrop/internal/store"
	"novadrop/internal/video"
)

func buildFakeToolExe(t *testing.T, dir, baseName, output string) string {
	t.Helper()
	srcPath := filepath.Join(dir, baseName+".go")
	code := fmt.Sprintf(`package main
import "fmt"
func main() { fmt.Println(%q) }
`, output)
	if err := os.WriteFile(srcPath, []byte(code), 0o644); err != nil {
		t.Fatalf("write fake tool source: %v", err)
	}
	outName := baseName
	if runtime.GOOS == "windows" {
		outName += ".exe"
	}
	outPath := filepath.Join(dir, outName)
	cmd := exec.Command("go", "build", "-o", outPath, srcPath)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("go build fake tool: %v\n%s", err, string(out))
	}
	return outPath
}

func newToolsTestServer(t *testing.T, token string, sources map[string]video.ToolSource) (*httptest.Server, *manager.Manager, func()) {
	t.Helper()
	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	mgr, err := manager.New(st, manager.Config{
		DataDir:                 t.TempDir(),
		DownloadsRoot:           t.TempDir(),
		ToolsDir:                t.TempDir(),
		DisableTorrentDiscovery: true,
		ToolSources:             sources,
		ToolDownloadOptions: video.DownloadOptions{
			ConnectTimeout: 5 * time.Second,
			StallTimeout:   5 * time.Second,
			MaxRetries:     2,
			RetryBackoff:   10 * time.Millisecond,
		},
	})
	if err != nil {
		st.Close()
		t.Fatalf("manager.New: %v", err)
	}
	srv, err := NewServer(mgr, Config{Token: token, Version: "test-1.0"})
	if err != nil {
		mgr.Close()
		st.Close()
		t.Fatalf("NewServer: %v", err)
	}
	ts := httptest.NewServer(srv.Handler())
	return ts, mgr, func() {
		ts.Close()
		mgr.Close()
		st.Close()
	}
}

func doAPIJSON(t *testing.T, method, url, token string, body any) (*http.Response, []byte) {
	t.Helper()
	var buf bytes.Buffer
	if body != nil {
		if err := json.NewEncoder(&buf).Encode(body); err != nil {
			t.Fatal(err)
		}
	}
	req, err := http.NewRequest(method, url, &buf)
	if err != nil {
		t.Fatal(err)
	}
	req.Header.Set("X-Auth-Token", token)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	var raw bytes.Buffer
	_, _ = raw.ReadFrom(resp.Body)
	resp.Body.Close()
	return resp, raw.Bytes()
}

func TestAPI_ToolsInstallStartReuseAndCancel(t *testing.T) {
	const token = "tools-token-123"
	gate := make(chan struct{})
	started := make(chan struct{}, 1)

	payload := bytes.Repeat([]byte("Y"), 16384)
	sum := sha256.Sum256(payload)
	hashHex := hex.EncodeToString(sum[:])

	assetSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/SHA2-256SUMS":
			fmt.Fprintf(w, "%s  yt-dlp.exe\n", hashHex)
		case "/yt-dlp.exe":
			select {
			case started <- struct{}{}:
			default:
			}
			w.Header().Set("Content-Length", fmt.Sprintf("%d", len(payload)))
			w.WriteHeader(http.StatusOK)
			_, _ = w.Write(payload[:1024])
			if fl, ok := w.(http.Flusher); ok {
				fl.Flush()
			}
			select {
			case <-gate:
				_, _ = w.Write(payload[1024:])
			case <-r.Context().Done():
			}
		default:
			http.NotFound(w, r)
		}
	}))
	defer assetSrv.Close()

	sources := map[string]video.ToolSource{
		"yt-dlp": {
			Tool:      "yt-dlp",
			AssetName: "yt-dlp.exe",
			Primary: video.ToolDownloadEndpoint{
				URL:         assetSrv.URL + "/yt-dlp.exe",
				ChecksumURL: assetSrv.URL + "/SHA2-256SUMS",
			},
		},
	}

	ts, _, cleanup := newToolsTestServer(t, token, sources)
	defer cleanup()

	// 1. Start install job -> returns immediately with jobId.
	resp1, raw1 := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/tools/install", token, map[string]any{
		"tools": []string{"yt-dlp"},
	})
	if resp1.StatusCode != http.StatusOK {
		t.Fatalf("install #1 status = %d body=%s", resp1.StatusCode, string(raw1))
	}
	var start1 struct {
		JobID string               `json:"jobId"`
		Job   video.ToolInstallJob `json:"job"`
	}
	if err := json.Unmarshal(raw1, &start1); err != nil {
		t.Fatal(err)
	}
	if start1.JobID == "" {
		t.Fatalf("expected non-empty jobId, got %s", string(raw1))
	}

	select {
	case <-started:
	case <-time.After(3 * time.Second):
		t.Fatalf("timed out waiting for download request to start")
	}

	// 2. Duplicate install call while running must reuse the same jobId.
	resp2, raw2 := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/tools/install", token, map[string]any{
		"tools": []string{"yt-dlp"},
	})
	if resp2.StatusCode != http.StatusOK {
		t.Fatalf("install #2 status = %d body=%s", resp2.StatusCode, string(raw2))
	}
	var start2 struct {
		JobID string               `json:"jobId"`
		Job   video.ToolInstallJob `json:"job"`
	}
	if err := json.Unmarshal(raw2, &start2); err != nil {
		t.Fatal(err)
	}
	if start2.JobID != start1.JobID {
		t.Fatalf("expected duplicate install to reuse job %q, got %q", start1.JobID, start2.JobID)
	}

	// 3. Cancel active job -> state returns to idle.
	respCancel, rawCancel := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/tools/install/cancel", token, nil)
	if respCancel.StatusCode != http.StatusOK {
		t.Fatalf("cancel status = %d body=%s", respCancel.StatusCode, string(rawCancel))
	}
	var afterCancel video.ToolStatus
	if err := json.Unmarshal(rawCancel, &afterCancel); err != nil {
		t.Fatal(err)
	}
	if afterCancel.Job.State != "idle" {
		t.Fatalf("expected job state idle after cancel, got %q", afterCancel.Job.State)
	}

	// 4. Unblock server and start fresh install -> completes to done.
	close(gate)
	resp3, raw3 := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/tools/install", token, map[string]any{
		"tools": []string{"yt-dlp"},
	})
	if resp3.StatusCode != http.StatusOK {
		t.Fatalf("install #3 status = %d body=%s", resp3.StatusCode, string(raw3))
	}

	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		_, rawSt := doAPIJSON(t, http.MethodGet, ts.URL+"/api/v1/tools/status", token, nil)
		var st video.ToolStatus
		if err := json.Unmarshal(rawSt, &st); err == nil && st.Job.State == "done" {
			return
		}
		time.Sleep(50 * time.Millisecond)
	}
	_, rawSt := doAPIJSON(t, http.MethodGet, ts.URL+"/api/v1/tools/status", token, nil)
	t.Fatalf("timed out waiting for tools install to complete; last status=%s", string(rawSt))
}

func TestAPI_ToolsSetPath(t *testing.T) {
	const token = "setpath-token-123"
	ts, _, cleanup := newToolsTestServer(t, token, nil)
	defer cleanup()

	binDir := t.TempDir()
	fakeYtDlp := buildFakeToolExe(t, binDir, "fake_ytdlp", "2026.03.17")
	fakeFfmpeg := buildFakeToolExe(t, binDir, "fake_ffmpeg", "ffmpeg version N-123456-gabcdef Copyright (c) 2000-2026")

	// 1. Invalid path must fail with 400.
	respBad, rawBad := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/tools/set-path", token, map[string]any{
		"tool": "ffmpeg",
		"path": filepath.Join(binDir, "does-not-exist.exe"),
	})
	if respBad.StatusCode != http.StatusBadRequest {
		t.Fatalf("invalid path status = %d, want 400 (body=%s)", respBad.StatusCode, string(rawBad))
	}

	// 2. Valid yt-dlp binary succeeds and exposes version.
	respYt, rawYt := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/tools/set-path", token, map[string]any{
		"tool": "yt-dlp",
		"path": fakeYtDlp,
	})
	if respYt.StatusCode != http.StatusOK {
		t.Fatalf("set-path yt-dlp status = %d body=%s", respYt.StatusCode, string(rawYt))
	}
	var stYt video.ToolStatus
	if err := json.Unmarshal(rawYt, &stYt); err != nil {
		t.Fatal(err)
	}
	if !stYt.YtDlp.Installed || stYt.YtDlp.Version != "2026.03.17" {
		t.Fatalf("unexpected yt-dlp info after set-path: %+v", stYt.YtDlp)
	}

	// 3. Valid ffmpeg binary succeeds and parses version token.
	respFf, rawFf := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/tools/set-path", token, map[string]any{
		"tool": "ffmpeg",
		"path": fakeFfmpeg,
	})
	if respFf.StatusCode != http.StatusOK {
		t.Fatalf("set-path ffmpeg status = %d body=%s", respFf.StatusCode, string(rawFf))
	}
	var stFf video.ToolStatus
	if err := json.Unmarshal(rawFf, &stFf); err != nil {
		t.Fatal(err)
	}
	if !stFf.Ffmpeg.Installed || !strings.HasPrefix(stFf.Ffmpeg.Version, "N-123456") {
		t.Fatalf("unexpected ffmpeg info after set-path: %+v", stFf.Ffmpeg)
	}
}

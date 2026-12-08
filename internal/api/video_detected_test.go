package api

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io/fs"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"novadrop/internal/manager"
	"novadrop/internal/store"
)

func buildSleepingYtDlp(t *testing.T, dir string) string {
	t.Helper()
	src := filepath.Join(dir, "slow_ytdlp.go")
	code := `package main
import (
	"fmt"
	"os"
	"time"
)
func main() {
	if len(os.Args) > 1 && os.Args[1] == "--version" {
		fmt.Println("2026.01.01")
		return
	}
	time.Sleep(30 * time.Second)
}
`
	if err := os.WriteFile(src, []byte(code), 0o644); err != nil {
		t.Fatalf("write slow yt-dlp: %v", err)
	}
	outName := "yt-dlp"
	if runtime.GOOS == "windows" {
		outName += ".exe"
	}
	outPath := filepath.Join(dir, outName)
	cmd := exec.Command("go", "build", "-o", outPath, src)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("go build slow yt-dlp: %v\n%s", err, string(out))
	}
	return outPath
}

func TestAPI_VideoDetected_FastNoYtDlp_Dedup_NoCookieLeak(t *testing.T) {
	const token = "video-detected-token"
	const secretCookie = "SID=SUPER_SECRET_COOKIE_DO_NOT_LOG_98765"

	dataDir := t.TempDir()
	toolsDir := t.TempDir()
	// Install a fake yt-dlp that sleeps 30s to prove /video/detected NEVER runs yt-dlp.
	_ = buildSleepingYtDlp(t, toolsDir)

	st, err := store.Open(filepath.Join(dataDir, "novadrop.db"))
	if err != nil {
		t.Fatalf("store.Open: %v", err)
	}
	defer st.Close()

	var launchedReqID atomic.Value
	mgr, err := manager.New(st, manager.Config{
		DataDir:                 dataDir,
		DownloadsRoot:           t.TempDir(),
		ToolsDir:                toolsDir,
		DisableTorrentDiscovery: true,
		VideoUILauncher: func(reqID string) error {
			launchedReqID.Store(reqID)
			return nil
		},
	})
	if err != nil {
		t.Fatalf("manager.New: %v", err)
	}
	defer mgr.Close()

	srv, err := NewServer(mgr, Config{Token: token, Version: "1.0.0"})
	if err != nil {
		t.Fatalf("NewServer: %v", err)
	}
	ts := httptest.NewServer(srv.Handler())
	defer ts.Close()

	// 1. Connect WebSocket subscriber first.
	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=" + token
	conn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("ws dial: %v", err)
	}
	defer conn.Close()

	payload := map[string]any{
		"pageUrl": "https://www.youtube.com/watch?v=Bzm2XpYwsGM",
		"title":   "Secret Bunker",
		"headers": map[string]string{
			"User-Agent": "Mozilla/5.0 Chrome/131.0",
			"Referer":    "https://www.youtube.com/",
		},
		"cookies": secretCookie,
		"browser": "chrome",
	}

	// 2. Call POST /api/v1/video/detected -> MUST answer in < 300 ms even with 30s sleeping yt-dlp.
	t0 := time.Now()
	resp1, raw1 := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/video/detected", token, payload)
	elapsed := time.Since(t0)
	if resp1.StatusCode != http.StatusOK {
		t.Fatalf("status=%d body=%s", resp1.StatusCode, string(raw1))
	}
	if elapsed >= 300*time.Millisecond {
		t.Fatalf("/video/detected took %s, want < 300ms", elapsed)
	}
	var det1 manager.VideoDetectedResponse
	if err := json.Unmarshal(raw1, &det1); err != nil {
		t.Fatal(err)
	}
	if !det1.OK || det1.RequestID == "" || det1.Deduplicated {
		t.Fatalf("unexpected first response: %+v", det1)
	}

	// 3. Duplicate click within 3 seconds must be ignored (returns same requestId, deduplicated=true).
	resp2, raw2 := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/video/detected", token, payload)
	if resp2.StatusCode != http.StatusOK {
		t.Fatalf("dup status=%d body=%s", resp2.StatusCode, string(raw2))
	}
	var det2 manager.VideoDetectedResponse
	if err := json.Unmarshal(raw2, &det2); err != nil {
		t.Fatal(err)
	}
	if !det2.OK || !det2.Deduplicated || det2.RequestID != det1.RequestID {
		t.Fatalf("expected deduplicated response with same id %q, got %+v", det1.RequestID, det2)
	}

	// 4. WebSocket must receive video_detected EXACTLY ONCE and without any cookie value.
	_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, msgBytes, err := conn.ReadMessage()
	if err != nil {
		t.Fatalf("read first ws event: %v", err)
	}
	if bytes.Contains(msgBytes, []byte(secretCookie)) {
		t.Fatalf("WS video_detected event leaked secret cookie: %s", string(msgBytes))
	}
	var ev struct {
		Type string                     `json:"type"`
		Data manager.VideoDetectedEvent `json:"data"`
	}
	if err := json.Unmarshal(msgBytes, &ev); err != nil {
		t.Fatal(err)
	}
	if ev.Type != manager.EventVideoDetected || ev.Data.RequestID != det1.RequestID || ev.Data.PageURL != payload["pageUrl"] {
		t.Fatalf("unexpected ws event: %+v", ev)
	}

	// Ensure NO second event arrives from the deduplicated click.
	_ = conn.SetReadDeadline(time.Now().Add(250 * time.Millisecond))
	if _, extra, err := conn.ReadMessage(); err == nil {
		t.Fatalf("expected only 1 video_detected event, got extra: %s", string(extra))
	}

	// 5. GET /api/v1/video/detected/{id} returns metadata without cookies.
	respGet, rawGet := doAPIJSON(t, http.MethodGet, ts.URL+"/api/v1/video/detected/"+det1.RequestID, token, nil)
	if respGet.StatusCode != http.StatusOK {
		t.Fatalf("GET detected status=%d body=%s", respGet.StatusCode, string(rawGet))
	}
	if bytes.Contains(rawGet, []byte(secretCookie)) {
		t.Fatalf("GET /video/detected leaked cookie: %s", string(rawGet))
	}

	// 6. Verify cookies were NEVER written anywhere inside dataDir (SQLite or logs).
	err = filepath.WalkDir(dataDir, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil || d.IsDir() {
			return nil
		}
		b, readErr := os.ReadFile(p)
		if readErr == nil && bytes.Contains(b, []byte(secretCookie)) {
			t.Errorf("secret cookie found on disk in %s", p)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}

	// 7. Close WS so no UI client is connected, send a different URL -> launches UI with requestId.
	_ = conn.Close()
	time.Sleep(100 * time.Millisecond)
	payload2 := map[string]any{
		"pageUrl": "https://www.youtube.com/watch?v=jNQXAC9IVRw",
		"title":   "Me at the zoo",
		"cookies": secretCookie,
		"browser": "chrome",
	}
	resp3, raw3 := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/video/detected", token, payload2)
	if resp3.StatusCode != http.StatusOK {
		t.Fatalf("closed-UI status=%d body=%s", resp3.StatusCode, string(raw3))
	}
	var det3 manager.VideoDetectedResponse
	_ = json.Unmarshal(raw3, &det3)

	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		if v, ok := launchedReqID.Load().(string); ok && v == det3.RequestID {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if got, _ := launchedReqID.Load().(string); got != det3.RequestID {
		t.Fatalf("expected VideoUILauncher to be called with %q, got %q", det3.RequestID, got)
	}

	// Reconnecting WS drains the queued video_detected event.
	conn2, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("ws redial: %v", err)
	}
	defer conn2.Close()
	_ = conn2.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, drainedBytes, err := conn2.ReadMessage()
	if err != nil {
		t.Fatalf("ws read drained video_detected: %v", err)
	}
	if !strings.Contains(string(drainedBytes), fmt.Sprintf(`"requestId":"%s"`, det3.RequestID)) {
		t.Fatalf("expected drained event for %q, got: %s", det3.RequestID, string(drainedBytes))
	}
}

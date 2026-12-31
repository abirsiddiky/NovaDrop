package api

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"novadrop/internal/engine"
	"novadrop/internal/manager"
	"novadrop/internal/store"
	"novadrop/internal/trace"
)

const (
	canaryAuth    = "CANARY-AUTH-7f3a"
	canaryCookie  = "CANARY-COOKIE-91bc"
	canaryProxyPW = "CANARY-PROXYPW-5d2e"
)

func TestCanaryNoPlaintextLeakAcrossAllFlows(t *testing.T) {
	baseDir := t.TempDir()
	dataDir := filepath.Join(baseDir, "data")
	dlDir := filepath.Join(baseDir, "downloads")
	toolsDir := filepath.Join(baseDir, "tools")
	if err := os.MkdirAll(dataDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(dlDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(toolsDir, 0o755); err != nil {
		t.Fatal(err)
	}

	// Copy the 1.0.0 DB fixture (contains all 3 canaries in plaintext) so startup
	// scrubbing is also verified end-to-end.
	fixtureBytes, err := os.ReadFile(filepath.Join("..", "store", "testdata", "novadrop-1.0.0.db"))
	if err != nil {
		t.Fatalf("read 1.0.0 fixture: %v", err)
	}
	dbPath := filepath.Join(dataDir, "novadrop.db")
	if err := os.WriteFile(dbPath, fixtureBytes, 0o600); err != nil {
		t.Fatalf("seed db from fixture: %v", err)
	}

	// Seed a legacy .novadrop sidecar containing plaintext sensitive headers in dlDir
	// and point the paused fixture row to it so Step 4 rewrites it cleanly.
	legacyFile := filepath.Join(dlDir, "archive.zip")
	legacySidecar := engine.SidecarPath(legacyFile)
	rawLegacySidecar := fmt.Sprintf(`{
		"id": "dl-100-paused",
		"url": "https://user:%s@a.example.test/archive.zip",
		"finalUrl": "https://user:%s@a.example.test/archive.zip",
		"filePath": %q,
		"totalSize": 1048576,
		"acceptRanges": true,
		"headers": {
			"Authorization": "Bearer %s",
			"Cookie": "sid=%s",
			"X-Custom": "keep-v100"
		},
		"segments": [{"id":0,"start":0,"end":1048575,"downloaded":0,"state":"pending"}],
		"maxConns": 4,
		"status": "paused"
	}`, canaryAuth, canaryAuth, legacyFile, canaryAuth, canaryCookie)
	if err := os.WriteFile(legacySidecar, []byte(rawLegacySidecar), 0o600); err != nil {
		t.Fatalf("write legacy sidecar: %v", err)
	}
	// Seed a completed leftover sidecar that must be removed on startup.
	doneLeftover := engine.SidecarPath(filepath.Join(dlDir, "old-done.bin"))
	if err := os.WriteFile(doneLeftover, []byte(fmt.Sprintf(`{
		"id": "dl-100-completed",
		"url": "https://a.example.test/old-done.bin",
		"filePath": %q,
		"headers": {"Authorization": "Bearer %s"},
		"status": "completed"
	}`, filepath.Join(dlDir, "old-done.bin"), canaryAuth)), 0o600); err != nil {
		t.Fatalf("write done sidecar: %v", err)
	}

	// Point fixture rows' file_path to dlDir before opening Manager so scrub scans dlDir.
	{
		stSeed, err := store.Open(dbPath)
		if err != nil {
			t.Fatalf("open seed store: %v", err)
		}
		if rec, err := stSeed.GetDownload("dl-100-paused"); err == nil {
			rec.FilePath = legacyFile
			_ = stSeed.UpdateDownload(rec)
		}
		if rec, err := stSeed.GetDownload("dl-100-completed"); err == nil {
			rec.FilePath = filepath.Join(dlDir, "old-done.bin")
			_ = stSeed.UpdateDownload(rec)
		}
		_ = stSeed.Close()
	}

	// Capture daemon logs and enable timeline trace into dataDir.
	var logMu sync.Mutex
	var logBuf bytes.Buffer
	logf := func(format string, args ...any) {
		logMu.Lock()
		defer logMu.Unlock()
		fmt.Fprintf(&logBuf, format+"\n", args...)
	}
	t.Setenv("NOVADROP_TRACE", "1")
	t.Setenv("APPDATA", baseDir)
	t.Setenv("XDG_CONFIG_HOME", baseDir)
	_ = trace.Enabled()

	// Fake yt-dlp tool for video flow test.
	fakeYtDlp := filepath.Join(toolsDir, "yt-dlp.cmd")
	if runtime.GOOS == "windows" {
		script := "@echo off\r\nif \"%1\"==\"--version\" (\r\n  echo 2026.01.01\r\n  exit /b 0\r\n)\r\nexit /b 0\r\n"
		if err := os.WriteFile(fakeYtDlp, []byte(script), 0o755); err != nil {
			t.Fatalf("write fake yt-dlp: %v", err)
		}
	} else {
		fakeYtDlp = filepath.Join(toolsDir, "yt-dlp")
		script := "#!/bin/sh\nif [ \"$1\" = \"--version\" ]; then echo 2026.01.01; exit 0; fi\nexit 0\n"
		if err := os.WriteFile(fakeYtDlp, []byte(script), 0o755); err != nil {
			t.Fatalf("write fake yt-dlp: %v", err)
		}
	}

	// Backend HTTP servers: origin (requires auth+cookie) & redirect target (different port).
	payload := bytes.Repeat([]byte("novadrop-canary-test-data!"), 24*1024) // > 512 KiB capture threshold
	var gotCaptureCookie sync.Map

	originSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/fail" {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		if r.URL.Path == "/captured.zip" {
			if strings.Contains(r.Header.Get("Cookie"), canaryCookie) {
				gotCaptureCookie.Store("seen", true)
			}
		}
		w.Header().Set("Accept-Ranges", "bytes")
		w.Header().Set("Content-Length", strconv.Itoa(len(payload)))
		if r.Method == http.MethodHead {
			w.WriteHeader(http.StatusOK)
			return
		}
		rng := r.Header.Get("Range")
		if strings.HasPrefix(rng, "bytes=") {
			parts := strings.SplitN(strings.TrimPrefix(rng, "bytes="), "-", 2)
			s, _ := strconv.Atoi(parts[0])
			e := len(payload) - 1
			if len(parts) == 2 && parts[1] != "" {
				if v, err := strconv.Atoi(parts[1]); err == nil && v < len(payload) {
					e = v
				}
			}
			w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", s, e, len(payload)))
			w.Header().Set("Content-Length", strconv.Itoa(e-s+1))
			w.WriteHeader(http.StatusPartialContent)
			_, _ = w.Write(payload[s : e+1])
			return
		}
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write(payload)
	}))
	defer originSrv.Close()

	// Start daemon #1.
	startDaemon := func() (*store.Store, *manager.Manager, *httptest.Server, string) {
		st, err := store.Open(dbPath)
		if err != nil {
			t.Fatalf("store.Open: %v", err)
		}
		mgr, err := manager.New(st, manager.Config{
			DataDir:                 dataDir,
			DownloadsRoot:           dlDir,
			ToolsDir:                toolsDir,
			DisableTorrentDiscovery: true,
			Logf:                    logf,
		})
		if err != nil {
			_ = st.Close()
			t.Fatalf("manager.New: %v", err)
		}
		token := "test-canary-token"
		srv, err := NewServer(mgr, Config{Token: token, Version: "1.0.1"})
		if err != nil {
			mgr.Close()
			_ = st.Close()
			t.Fatalf("NewServer: %v", err)
		}
		ts := httptest.NewServer(srv.Handler())
		return st, mgr, ts, token
	}

	st, mgr, ts, token := startDaemon()
	closedDaemon := false
	closeDaemon := func() {
		if closedDaemon {
			return
		}
		closedDaemon = true
		ts.Close()
		mgr.Close()
		_ = st.Close()
	}
	defer closeDaemon()

	// Record ALL REST responses and ALL WebSocket frames.
	var restBodies []string
	doReq := func(method, path string, body any) (*http.Response, string) {
		var rdr io.Reader
		if body != nil {
			b, _ := json.Marshal(body)
			rdr = bytes.NewReader(b)
		}
		req, _ := http.NewRequest(method, ts.URL+path, rdr)
		req.Header.Set("X-Auth-Token", token)
		if body != nil {
			req.Header.Set("Content-Type", "application/json")
		}
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatalf("%s %s: %v", method, path, err)
		}
		raw, _ := io.ReadAll(resp.Body)
		_ = resp.Body.Close()
		s := string(raw)
		restBodies = append(restBodies, s)
		return resp, s
	}

	// Connect WS client to record every event published.
	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=" + token
	wsConn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("WS dial: %v", err)
	}
	var wsMu sync.Mutex
	var wsFrames []string
	wsDone := make(chan struct{})
	go func() {
		defer close(wsDone)
		for {
			_, msg, err := wsConn.ReadMessage()
			if err != nil {
				return
			}
			wsMu.Lock()
			wsFrames = append(wsFrames, string(msg))
			wsMu.Unlock()
		}
	}()

	// Verify startup scrub removed completed leftover sidecar.
	if _, err := os.Stat(doneLeftover); !os.IsNotExist(err) {
		t.Errorf("expected completed leftover sidecar %s to be deleted on startup", doneLeftover)
	}

	// 1. Settings proxy check: fixture proxy should already be sanitized with proxyHasAuth=true!
	resp, raw := doReq(http.MethodGet, "/api/v1/settings", nil)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("GET /settings = %d: %s", resp.StatusCode, raw)
	}
	var gotSettings store.Settings
	_ = json.Unmarshal([]byte(raw), &gotSettings)
	if !gotSettings.ProxyHasAuth {
		t.Errorf("expected ProxyHasAuth=true after scrubbing fixture proxy")
	}
	if strings.Contains(gotSettings.Proxy, canaryProxyPW) {
		t.Fatalf("GET /settings exposed proxy password: %s", gotSettings.Proxy)
	}

	// Round-trip Options save with sanitized proxy must keep ProxyHasAuth=true.
	resp, raw = doReq(http.MethodPut, "/api/v1/settings", map[string]any{"proxy": gotSettings.Proxy})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("PUT /settings sanitized round-trip = %d: %s", resp.StatusCode, raw)
	}
	var afterRoundTrip store.Settings
	_ = json.Unmarshal([]byte(raw), &afterRoundTrip)
	if !afterRoundTrip.ProxyHasAuth {
		t.Errorf("saving sanitized proxy for same host wiped proxyHasAuth")
	}

	// Reset proxy to "none" so localhost downloads connect directly.
	doReq(http.MethodPut, "/api/v1/settings", map[string]any{"proxy": "none"})

	// 2. Capture flow: POST /api/v1/capture with sensitive headers -> WS must NOT contain canaries -> Add with captureId sends Cookie!
	resp, raw = doReq(http.MethodPost, "/api/v1/capture", map[string]any{
		"url":      originSrv.URL + "/captured.zip",
		"fileName": "captured.zip",
		"size":     len(payload),
		"headers": map[string]string{
			"Cookie":        "sid=" + canaryCookie,
			"Authorization": "Bearer " + canaryAuth,
			"X-Custom":      "ok",
		},
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("POST /capture = %d: %s", resp.StatusCode, raw)
	}
	var capResp manager.CaptureResponse
	_ = json.Unmarshal([]byte(raw), &capResp)
	if capResp.CaptureID == "" {
		t.Fatalf("expected non-empty captureId: %s", raw)
	}

	resp, raw = doReq(http.MethodPost, "/api/v1/downloads", map[string]any{
		"url":       originSrv.URL + "/captured.zip",
		"captureId": capResp.CaptureID,
		"fileName":  "captured.zip",
		"savePath":  dlDir,
		"startNow":  true,
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("POST /downloads (capture) = %d: %s", resp.StatusCode, raw)
	}
	var capDL store.DownloadRecord
	_ = json.Unmarshal([]byte(raw), &capDL)

	// Wait for capture download to finish.
	deadline := time.Now().Add(10 * time.Second)
	for time.Now().Before(deadline) {
		_, r2 := doReq(http.MethodGet, "/api/v1/downloads/"+capDL.ID, nil)
		var cur store.DownloadRecord
		_ = json.Unmarshal([]byte(r2), &cur)
		if cur.Status == engine.StatusCompleted {
			break
		}
		time.Sleep(50 * time.Millisecond)
	}
	if _, ok := gotCaptureCookie.Load("seen"); !ok {
		t.Errorf("expected capture download to send Cookie via captureId")
	}

	// 3. Direct download with URL userinfo + Authorization + Cookie -> error path + cancel path.
	// Also include a secret-like query token and verify it never leaks into error messages or logs.
	const canaryQueryTok = "CANARY-QUERYTOK-88ab"
	userURL := strings.Replace(originSrv.URL, "http://", fmt.Sprintf("http://alice:%s@", canaryAuth), 1) + "/fail?access_token=" + canaryQueryTok
	resp, raw = doReq(http.MethodPost, "/api/v1/downloads", map[string]any{
		"url":      userURL,
		"headers":  map[string]string{"Authorization": "Bearer " + canaryAuth, "Cookie": "sid=" + canaryCookie},
		"savePath": dlDir,
		"startNow": true,
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("POST /downloads (fail url) = %d: %s", resp.StatusCode, raw)
	}
	var failDL store.DownloadRecord
	_ = json.Unmarshal([]byte(raw), &failDL)
	time.Sleep(250 * time.Millisecond)
	_, failGetRaw := doReq(http.MethodGet, "/api/v1/downloads/"+failDL.ID, nil)
	var failChecked store.DownloadRecord
	_ = json.Unmarshal([]byte(failGetRaw), &failChecked)
	if strings.Contains(failChecked.ErrorMessage, canaryQueryTok) || strings.Contains(failChecked.ErrorMessage, canaryAuth) {
		t.Errorf("errorMessage leaked secret: %q", failChecked.ErrorMessage)
	}
	doReq(http.MethodPost, "/api/v1/downloads/"+failDL.ID+"/cancel", nil)

	// 4. Video detected flow: must never leak Cookie/Authorization over WS or into DB.
	resp, raw = doReq(http.MethodPost, "/api/v1/video/detected", map[string]any{
		"pageUrl": "https://www.youtube.com/watch?v=test123",
		"title":   "Test Video",
		"cookies": "sid=" + canaryCookie,
		"headers": map[string]string{
			"Authorization": "Bearer " + canaryAuth,
			"Cookie":        "sid=" + canaryCookie,
		},
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("POST /video/detected = %d: %s", resp.StatusCode, raw)
	}

	// 5. Missing secret error test: remove the secret (and restart daemon so
	// non-Windows in-memory secrets are also cleared) -> Resume yields exact message.
	pausedRec, err := st.GetDownload("dl-100-paused")
	if err != nil {
		t.Fatalf("GetDownload(dl-100-paused): %v", err)
	}
	if pausedRec.HeadersSecretID == "" {
		t.Fatalf("expected dl-100-paused to have HeadersSecretID after scrub")
	}
	_ = st.DeleteSecretBlob(pausedRec.HeadersSecretID)

	// Restart daemon to simulate a real restart (clears in-memory secrets on !windows).
	_ = wsConn.Close()
	<-wsDone
	closeDaemon()
	st, mgr, ts, token = startDaemon()
	closedDaemon = false

	// Reconnect WS client for the restarted daemon.
	wsURL = "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=" + token
	wsConn, _, err = websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("WS redial: %v", err)
	}
	wsDone = make(chan struct{})
	go func() {
		defer close(wsDone)
		for {
			_, msg, err := wsConn.ReadMessage()
			if err != nil {
				return
			}
			wsMu.Lock()
			wsFrames = append(wsFrames, string(msg))
			wsMu.Unlock()
		}
	}()

	doReq(http.MethodPost, "/api/v1/downloads/dl-100-paused/resume", nil)
	deadline = time.Now().Add(5 * time.Second)
	var missingErrMsg string
	for time.Now().Before(deadline) {
		_, r2 := doReq(http.MethodGet, "/api/v1/downloads/dl-100-paused", nil)
		var cur store.DownloadRecord
		_ = json.Unmarshal([]byte(r2), &cur)
		if cur.Status == engine.StatusError {
			missingErrMsg = cur.ErrorMessage
			break
		}
		time.Sleep(50 * time.Millisecond)
	}
	if missingErrMsg != "Login information is needed. Please add this download again." {
		t.Errorf("missing secret error message = %q, want exact prompt message", missingErrMsg)
	}

	// Fetch full downloads list.
	doReq(http.MethodGet, "/api/v1/downloads", nil)

	// Re-set authenticated proxy once more to verify sealed persistence, then shut down daemon #1.
	doReq(http.MethodPut, "/api/v1/settings", map[string]any{
		"proxy": fmt.Sprintf("http://proxyuser:%s@proxy.example.test:8080", canaryProxyPW),
	})
	doReq(http.MethodGet, "/api/v1/settings", nil)

	_ = wsConn.Close()
	<-wsDone
	closeDaemon()

	// Now scan EVERYTHING for all 3 canary strings: ZERO plaintext hits allowed!
	canaries := []string{canaryAuth, canaryCookie, canaryProxyPW}

	checkBytes := func(label string, b []byte) {
		t.Helper()
		for _, c := range canaries {
			if bytes.Contains(b, []byte(c)) {
				t.Errorf("CANARY LEAK in %s: found %q", label, c)
			}
		}
	}

	// A. Scan all files in dataDir (including novadrop.db, -wal, -shm, logs, timeline.log) and dlDir (.novadrop, etc.).
	for _, root := range []string{dataDir, dlDir} {
		_ = filepath.Walk(root, func(p string, info os.FileInfo, err error) error {
			if err != nil || info.IsDir() {
				return nil
			}
			raw, rErr := os.ReadFile(p)
			if rErr == nil {
				checkBytes("file:"+p, raw)
			}
			return nil
		})
	}

	// B. Scan daemon logs (must also not contain query token).
	logMu.Lock()
	checkBytes("daemon_logs", logBuf.Bytes())
	if bytes.Contains(logBuf.Bytes(), []byte(canaryQueryTok)) {
		t.Errorf("CANARY LEAK in daemon_logs: found %q", canaryQueryTok)
	}
	logMu.Unlock()

	// C. Scan every recorded WS frame.
	wsMu.Lock()
	for i, frame := range wsFrames {
		checkBytes(fmt.Sprintf("ws_frame[%d]", i), []byte(frame))
	}
	wsMu.Unlock()

	// D. Scan every recorded REST response.
	for i, body := range restBodies {
		checkBytes(fmt.Sprintf("rest_body[%d]", i), []byte(body))
	}

	// E. Scan OS temp dir for leftover novadrop-cookies-* files containing canaries.
	if matches, err := filepath.Glob(filepath.Join(os.TempDir(), "novadrop-cookies-*")); err == nil {
		for _, m := range matches {
			if raw, rErr := os.ReadFile(m); rErr == nil {
				checkBytes("temp_cookie:"+m, raw)
			}
		}
	}
}

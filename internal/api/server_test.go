package api

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/anacrolix/torrent/bencode"
	"github.com/anacrolix/torrent/metainfo"
	"github.com/gorilla/websocket"

	"novadrop/internal/labserver"
	"novadrop/internal/manager"
	"novadrop/internal/store"
)

func newTestAPIServer(t *testing.T, token string, uiLaunchCount *atomic.Int32) (*httptest.Server, *manager.Manager, func()) {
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
		UILauncher: func() error {
			if uiLaunchCount != nil {
				uiLaunchCount.Add(1)
			}
			return nil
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
	cleanup := func() {
		ts.Close()
		mgr.Close()
		st.Close()
	}
	return ts, mgr, cleanup
}

func TestAPI_AuthAndOriginProtection(t *testing.T) {
	const token = "secret-token-123456"
	ts, _, cleanup := newTestAPIServer(t, token, nil)
	defer cleanup()

	// 1. Missing token -> 401
	resp, err := http.Get(ts.URL + "/api/v1/health")
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusUnauthorized {
		t.Errorf("missing token status = %d, want 401", resp.StatusCode)
	}

	// 2. Wrong token -> 401
	req, _ := http.NewRequest(http.MethodGet, ts.URL+"/api/v1/health", nil)
	req.Header.Set("X-Auth-Token", "wrong-token")
	resp, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusUnauthorized {
		t.Errorf("wrong token status = %d, want 401", resp.StatusCode)
	}

	// 3. Malicious web page Origin -> 403 (even with valid token)
	req, _ = http.NewRequest(http.MethodGet, ts.URL+"/api/v1/health", nil)
	req.Header.Set("X-Auth-Token", token)
	req.Header.Set("Origin", "https://evil.example.com")
	resp, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusForbidden {
		t.Errorf("bad Origin status = %d, want 403", resp.StatusCode)
	}
	if resp.Header.Get("Access-Control-Allow-Origin") != "" {
		t.Errorf("CORS must not be enabled")
	}

	// 4. Allowed chrome-extension:// and moz-extension:// Origins with valid token -> 200
	for _, origin := range []string{"", "chrome-extension://abcdef", "moz-extension://123456"} {
		req, _ = http.NewRequest(http.MethodGet, ts.URL+"/api/v1/health", nil)
		req.Header.Set("X-Auth-Token", token)
		if origin != "" {
			req.Header.Set("Origin", origin)
		}
		resp, err = http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			t.Errorf("origin %q status = %d, want 200", origin, resp.StatusCode)
		}
	}
}

func TestAPI_ProbeDownloadsSettingsAnd501(t *testing.T) {
	const token = "api-test-token"
	ts, _, cleanup := newTestAPIServer(t, token, nil)
	defer cleanup()

	lab := httptest.NewServer(labserver.New(labserver.Config{}))
	defer lab.Close()

	doReq := func(method, path string, body any) *http.Response {
		t.Helper()
		var buf bytes.Buffer
		if body != nil {
			if err := json.NewEncoder(&buf).Encode(body); err != nil {
				t.Fatal(err)
			}
		}
		req, err := http.NewRequest(method, ts.URL+path, &buf)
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
		return resp
	}

	// Probe endpoint
	resp := doReq(http.MethodPost, "/api/v1/probe", map[string]any{"url": lab.URL + "/file/1"})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("probe status = %d, want 200", resp.StatusCode)
	}
	var pr manager.ProbeResponse
	if err := json.NewDecoder(resp.Body).Decode(&pr); err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if pr.TotalSize != 1024*1024 || !pr.AcceptRanges {
		t.Fatalf("unexpected probe response: %+v", pr)
	}

	// Add download (queued)
	resp = doReq(http.MethodPost, "/api/v1/downloads", map[string]any{
		"url":      lab.URL + "/file/1",
		"startNow": false,
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("add download status = %d, want 201", resp.StatusCode)
	}
	var dl store.DownloadRecord
	if err := json.NewDecoder(resp.Body).Decode(&dl); err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if dl.ID == "" || dl.Status != "queued" {
		t.Fatalf("unexpected created download: %+v", dl)
	}

	// Settings partial update
	resp = doReq(http.MethodPut, "/api/v1/settings", map[string]any{"theme": "dark", "maxConnsDefault": 12})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("update settings status = %d, want 200", resp.StatusCode)
	}
	var cfg store.Settings
	if err := json.NewDecoder(resp.Body).Decode(&cfg); err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if cfg.Theme != "dark" || cfg.MaxConnsDefault != 12 {
		t.Fatalf("unexpected updated settings: %+v", cfg)
	}

	// Phase 5 tools, video, and torrent validation checks.
	resp = doReq(http.MethodGet, "/api/v1/tools/status", nil)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("/api/v1/tools/status = %d, want 200", resp.StatusCode)
	}

	resp = doReq(http.MethodPost, "/api/v1/video/analyze", map[string]any{})
	resp.Body.Close()
	if resp.StatusCode != http.StatusBadRequest {
		t.Errorf("/api/v1/video/analyze empty body = %d, want 400", resp.StatusCode)
	}

	resp = doReq(http.MethodPost, "/api/v1/torrents", map[string]any{})
	resp.Body.Close()
	if resp.StatusCode != http.StatusBadRequest {
		t.Errorf("/api/v1/torrents empty body = %d, want 400", resp.StatusCode)
	}

	resp = doReq(http.MethodPost, "/api/v1/torrents/missing/start", map[string]any{"fileIndexes": []int{0}})
	resp.Body.Close()
	if resp.StatusCode != http.StatusNotFound {
		t.Errorf("/api/v1/torrents/missing/start = %d, want 404", resp.StatusCode)
	}
}

func TestAPI_CaptureQueuesUntilWSConnects(t *testing.T) {
	const token = "ws-token-xyz"
	var launches atomic.Int32
	ts, _, cleanup := newTestAPIServer(t, token, &launches)
	defer cleanup()

	// Send capture while NO WebSocket client is connected -> launches UI and queues for 30s.
	body, _ := json.Marshal(manager.CaptureRequest{
		URL:      "https://example.org/release.zip",
		FileName: "release.zip",
		Size:     2 * 1024 * 1024,
		Source:   "browser",
	})
	req, _ := http.NewRequest(http.MethodPost, ts.URL+"/api/v1/capture", bytes.NewReader(body))
	req.Header.Set("X-Auth-Token", token)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	var capRes manager.CaptureResponse
	_ = json.NewDecoder(resp.Body).Decode(&capRes)
	resp.Body.Close()
	if capRes.Action != "handled" {
		t.Fatalf("capture action = %q, want handled", capRes.Action)
	}

	// Wait briefly for async launcher goroutine.
	time.Sleep(50 * time.Millisecond)
	if launches.Load() != 1 {
		t.Fatalf("expected UI launcher to be called once, got %d", launches.Load())
	}

	// WebSocket auth failure check
	wsURLBad := "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=wrong"
	if _, wsResp, err := websocket.DefaultDialer.Dial(wsURLBad, nil); err == nil {
		t.Fatal("expected WS dial with bad token to fail")
	} else if wsResp != nil && wsResp.StatusCode != http.StatusUnauthorized {
		t.Errorf("WS bad token status = %d, want 401", wsResp.StatusCode)
	}

	// Valid WebSocket connects and immediately receives the queued capture_request.
	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=" + token
	conn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("WS dial failed: %v", err)
	}
	defer conn.Close()

	_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	var ev manager.Event
	if err := conn.ReadJSON(&ev); err != nil {
		t.Fatalf("WS read queued capture failed: %v", err)
	}
	if ev.Type != manager.EventCaptureRequest {
		t.Fatalf("WS event type = %q, want %q", ev.Type, manager.EventCaptureRequest)
	}
}

func TestAPI_AllContractRoutesCovered(t *testing.T) {
	const token = "contract-coverage-token"
	var shutdownCalled atomic.Int32

	st, err := store.Open(t.TempDir() + "/novadrop.db")
	if err != nil {
		t.Fatalf("open store: %v", err)
	}
	defer st.Close()

	mgr, err := manager.New(st, manager.Config{DataDir: t.TempDir()})
	if err != nil {
		t.Fatalf("new manager: %v", err)
	}
	defer mgr.Close()

	srv, err := NewServer(mgr, Config{
		Token:   token,
		Version: "1.0.0-test",
		OnShutdown: func() {
			shutdownCalled.Add(1)
		},
	})
	if err != nil {
		t.Fatalf("new api server: %v", err)
	}
	ts := httptest.NewServer(srv.Handler())
	defer ts.Close()

	lab := httptest.NewServer(labserver.New(labserver.Config{}))
	defer lab.Close()

	doReq := func(method, path string, body any) *http.Response {
		t.Helper()
		var buf bytes.Buffer
		if body != nil {
			if err := json.NewEncoder(&buf).Encode(body); err != nil {
				t.Fatal(err)
			}
		}
		req, err := http.NewRequest(method, ts.URL+path, &buf)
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
		return resp
	}

	// Create queued download for lifecycle checks.
	resp := doReq(http.MethodPost, "/api/v1/downloads", map[string]any{
		"url":      lab.URL + "/file/1",
		"startNow": false,
	})
	var dl store.DownloadRecord
	_ = json.NewDecoder(resp.Body).Decode(&dl)
	resp.Body.Close()
	if resp.StatusCode != http.StatusCreated || dl.ID == "" {
		t.Fatalf("POST /api/v1/downloads = %d, id=%q", resp.StatusCode, dl.ID)
	}

	// GET /downloads and GET /downloads/{id}
	resp = doReq(http.MethodGet, "/api/v1/downloads", nil)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("GET /api/v1/downloads = %d, want 200", resp.StatusCode)
	}
	resp = doReq(http.MethodGet, "/api/v1/downloads/"+dl.ID, nil)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("GET /api/v1/downloads/{id} = %d, want 200", resp.StatusCode)
	}

	// PUT /downloads/{id}
	resp = doReq(http.MethodPut, "/api/v1/downloads/"+dl.ID, map[string]any{
		"description": "updated via contract test",
		"speedLimit":  262144,
	})
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("PUT /api/v1/downloads/{id} = %d, want 200", resp.StatusCode)
	}

	// Pause, resume, stop-all, resume-all, cancel, delete
	for _, tc := range []struct {
		method string
		path   string
		want   int
	}{
		{http.MethodPost, "/api/v1/downloads/" + dl.ID + "/pause", http.StatusAccepted},
		{http.MethodPost, "/api/v1/downloads/" + dl.ID + "/resume", http.StatusOK},
		{http.MethodPost, "/api/v1/downloads/stop-all", http.StatusOK},
		{http.MethodPost, "/api/v1/downloads/resume-all", http.StatusOK},
		{http.MethodPost, "/api/v1/downloads/" + dl.ID + "/cancel", http.StatusAccepted},
		{http.MethodDelete, "/api/v1/downloads/" + dl.ID, http.StatusOK},
	} {
		r := doReq(tc.method, tc.path, nil)
		r.Body.Close()
		if r.StatusCode != tc.want {
			t.Errorf("%s %s = %d, want %d", tc.method, tc.path, r.StatusCode, tc.want)
		}
	}

	// Queues CRUD + start/stop/cancel-finish-action
	resp = doReq(http.MethodGet, "/api/v1/queues", nil)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("GET /api/v1/queues = %d, want 200", resp.StatusCode)
	}
	resp = doReq(http.MethodPost, "/api/v1/queues", map[string]any{
		"name":          "Night Queue",
		"maxConcurrent": 2,
		"enabled":       true,
		"daysMask":      127,
		"onFinish":      "none",
	})
	var q store.QueueRecord
	_ = json.NewDecoder(resp.Body).Decode(&q)
	resp.Body.Close()
	if resp.StatusCode != http.StatusCreated || q.ID == "" {
		t.Fatalf("POST /api/v1/queues = %d, id=%q", resp.StatusCode, q.ID)
	}
	resp = doReq(http.MethodPut, "/api/v1/queues/"+q.ID, map[string]any{
		"name":          "Night Queue Updated",
		"maxConcurrent": 3,
		"enabled":       true,
		"daysMask":      127,
		"onFinish":      "none",
	})
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("PUT /api/v1/queues/{id} = %d, want 200", resp.StatusCode)
	}
	for _, tc := range []struct {
		method string
		path   string
	}{
		{http.MethodPost, "/api/v1/queues/" + q.ID + "/start"},
		{http.MethodPost, "/api/v1/queues/" + q.ID + "/stop"},
		{http.MethodPost, "/api/v1/queues/" + q.ID + "/cancel-finish-action"},
		{http.MethodDelete, "/api/v1/queues/" + q.ID},
	} {
		r := doReq(tc.method, tc.path, nil)
		r.Body.Close()
		if r.StatusCode != http.StatusOK {
			t.Errorf("%s %s = %d, want 200", tc.method, tc.path, r.StatusCode)
		}
	}

	// GET /settings, POST /video/download validation, GET /torrents/{id}/details
	resp = doReq(http.MethodGet, "/api/v1/settings", nil)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("GET /api/v1/settings = %d, want 200", resp.StatusCode)
	}
	resp = doReq(http.MethodPost, "/api/v1/video/download", map[string]any{})
	resp.Body.Close()
	if resp.StatusCode != http.StatusBadRequest {
		t.Errorf("POST /api/v1/video/download empty = %d, want 400", resp.StatusCode)
	}
	resp = doReq(http.MethodGet, "/api/v1/torrents/missing/details", nil)
	resp.Body.Close()
	if resp.StatusCode != http.StatusNotFound {
		t.Errorf("GET /api/v1/torrents/missing/details = %d, want 404", resp.StatusCode)
	}

	// POST /api/v1/shutdown & POST /shutdown
	resp = doReq(http.MethodPost, "/api/v1/shutdown", nil)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("POST /api/v1/shutdown = %d, want 200", resp.StatusCode)
	}
	resp = doReq(http.MethodPost, "/shutdown", nil)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("POST /shutdown = %d, want 200", resp.StatusCode)
	}
	time.Sleep(80 * time.Millisecond)
	if shutdownCalled.Load() < 2 {
		t.Errorf("expected shutdown callback invoked twice, got %d", shutdownCalled.Load())
	}
}

func TestAPI_StartupWarningDeliveredOverWebSocket(t *testing.T) {
	const token = "warn-ws-token"
	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()

	mgr, err := manager.New(st, manager.Config{
		DataDir:         t.TempDir(),
		StartupWarnings: []string{"database recovered from backup"},
	})
	if err != nil {
		t.Fatal(err)
	}
	defer mgr.Close()

	srv, err := NewServer(mgr, Config{Token: token, Version: "1.0.0"})
	if err != nil {
		t.Fatal(err)
	}
	ts := httptest.NewServer(srv.Handler())
	defer ts.Close()

	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=" + token
	conn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("WS dial failed: %v", err)
	}
	defer conn.Close()

	_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	var ev manager.Event
	if err := conn.ReadJSON(&ev); err != nil {
		t.Fatalf("WS read startup warning failed: %v", err)
	}
	if ev.Type != manager.EventLog {
		t.Fatalf("WS event type = %q, want %q", ev.Type, manager.EventLog)
	}
}

func TestAPI_ListenerBindsLoopbackIPv4Only(t *testing.T) {
	const token = "loopback-verify-token"
	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()

	mgr, err := manager.New(st, manager.Config{
		DataDir:                 t.TempDir(),
		DownloadsRoot:           t.TempDir(),
		DisableTorrentDiscovery: true,
	})
	if err != nil {
		t.Fatal(err)
	}
	defer mgr.Close()

	srv, err := NewServer(mgr, Config{Token: token, Version: "1.0.0"})
	if err != nil {
		t.Fatal(err)
	}

	ln, err := ListenLoopback()
	if err != nil {
		t.Fatalf("ListenLoopback: %v", err)
	}
	defer ln.Close()

	tcpAddr, ok := ln.Addr().(*net.TCPAddr)
	if !ok {
		t.Fatalf("listener addr is %T, want *net.TCPAddr", ln.Addr())
	}
	if !tcpAddr.IP.Equal(net.ParseIP("127.0.0.1")) || tcpAddr.IP.String() != "127.0.0.1" {
		t.Fatalf("listener IP = %q, want 127.0.0.1", tcpAddr.IP.String())
	}
	if tcpAddr.Port <= 0 {
		t.Fatalf("listener port = %d, want > 0", tcpAddr.Port)
	}

	httpSrv := &http.Server{Handler: srv.Handler()}
	go func() { _ = httpSrv.Serve(ln) }()
	defer httpSrv.Close()

	req, _ := http.NewRequest(http.MethodGet, "http://"+tcpAddr.String()+"/api/v1/health", nil)
	req.Header.Set("X-Auth-Token", token)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("GET /api/v1/health over loopback listener: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("/api/v1/health status = %d, want 200", resp.StatusCode)
	}
}

func TestAPI_TorrentLazyInitFirstUseAndDisabledGate(t *testing.T) {
	const token = "lazy-torrent-token"
	ts, mgr, cleanup := newTestAPIServer(t, token, nil)
	defer cleanup()

	// 1. Daemon startup must NOT create the torrent client.
	if mgr.TorrentClientInitialized() {
		t.Fatal("torrent client must not be initialized at daemon startup")
	}

	doReq := func(method, path string, body any) *http.Response {
		t.Helper()
		var buf bytes.Buffer
		if body != nil {
			_ = json.NewEncoder(&buf).Encode(body)
		}
		req, _ := http.NewRequest(method, ts.URL+path, &buf)
		req.Header.Set("X-Auth-Token", token)
		req.Header.Set("Content-Type", "application/json")
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		return resp
	}

	// Build a minimal valid single-file .torrent payload in memory.
	srcFile := filepath.Join(t.TempDir(), "hello.txt")
	if err := os.WriteFile(srcFile, []byte("hello novadrop torrent"), 0o600); err != nil {
		t.Fatal(err)
	}
	info := metainfo.Info{PieceLength: 16384}
	if err := info.BuildFromFilePath(srcFile); err != nil {
		t.Fatal(err)
	}
	infoBytes, err := bencode.Marshal(info)
	if err != nil {
		t.Fatal(err)
	}
	mi := metainfo.MetaInfo{InfoBytes: infoBytes}
	var miBuf bytes.Buffer
	if err := mi.Write(&miBuf); err != nil {
		t.Fatal(err)
	}
	torrentB64 := base64.StdEncoding.EncodeToString(miBuf.Bytes())

	// 2. First POST /torrents without acknowledgement returns torrent_first_use and does NOT init client.
	resp := doReq(http.MethodPost, "/api/v1/torrents", map[string]any{
		"torrentFileBase64": torrentB64,
	})
	var firstUseBody map[string]string
	_ = json.NewDecoder(resp.Body).Decode(&firstUseBody)
	resp.Body.Close()
	if resp.StatusCode != http.StatusPreconditionRequired {
		t.Fatalf("first-use status = %d, want 428", resp.StatusCode)
	}
	if firstUseBody["error"] != "torrent_first_use" || firstUseBody["message"] == "" {
		t.Fatalf("unexpected first-use payload: %+v", firstUseBody)
	}
	if mgr.TorrentClientInitialized() {
		t.Fatal("torrent client must still be uninitialized before first-use acknowledgement")
	}

	// 3. Disabling torrents completely blocks /torrents without initializing client.
	resp = doReq(http.MethodPut, "/api/v1/settings", map[string]any{
		"torrentEnabled":              false,
		"torrentFirstUseAcknowledged": true,
	})
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("PUT /settings = %d, want 200", resp.StatusCode)
	}

	resp = doReq(http.MethodPost, "/api/v1/torrents", map[string]any{
		"torrentFileBase64": torrentB64,
	})
	var disabledBody map[string]string
	_ = json.NewDecoder(resp.Body).Decode(&disabledBody)
	resp.Body.Close()
	if resp.StatusCode != http.StatusForbidden || disabledBody["error"] != "torrent_disabled" {
		t.Fatalf("disabled torrent response = (%d, %+v), want (403, torrent_disabled)", resp.StatusCode, disabledBody)
	}
	if mgr.TorrentClientInitialized() {
		t.Fatal("torrent client must not initialize when torrentEnabled is false")
	}

	// 4. Re-enabling torrents (with acknowledgement true) lazily creates client on POST /torrents.
	resp = doReq(http.MethodPut, "/api/v1/settings", map[string]any{
		"torrentEnabled":              true,
		"torrentFirstUseAcknowledged": true,
	})
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("PUT /settings enable = %d, want 200", resp.StatusCode)
	}

	resp = doReq(http.MethodPost, "/api/v1/torrents", map[string]any{
		"torrentFileBase64": torrentB64,
	})
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("POST /torrents after acknowledgement = %d, want 200", resp.StatusCode)
	}
	if !mgr.TorrentClientInitialized() {
		t.Fatal("expected torrent client to be lazily initialized after acknowledged POST /torrents")
	}
}

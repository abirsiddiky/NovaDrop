package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"novadrop/internal/manager"
	"novadrop/internal/store"
)

func TestAPI_ExtensionHelloAndThreeMinuteExpiry(t *testing.T) {
	const token = "ext-presence-token"

	var clockMu sync.Mutex
	now := time.Date(2026, 12, 7, 10, 0, 0, 0, time.UTC)
	nowFn := func() time.Time {
		clockMu.Lock()
		defer clockMu.Unlock()
		return now
	}
	advance := func(d time.Duration) {
		clockMu.Lock()
		now = now.Add(d)
		clockMu.Unlock()
	}

	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	mgr, err := manager.New(st, manager.Config{
		DataDir:                 t.TempDir(),
		DownloadsRoot:           t.TempDir(),
		ToolsDir:                t.TempDir(),
		DisableTorrentDiscovery: true,
		NowFunc:                 nowFn,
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

	// Subscribe to WebSocket /api/v1/events to verify extension_status broadcasts.
	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=" + token
	conn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("ws dial: %v", err)
	}
	defer conn.Close()

	readExtEvent := func() []manager.ExtensionPresence {
		t.Helper()
		_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
		for {
			_, raw, err := conn.ReadMessage()
			if err != nil {
				t.Fatalf("read ws event: %v", err)
			}
			var env struct {
				Type string          `json:"type"`
				Data json.RawMessage `json:"data"`
			}
			if err := json.Unmarshal(raw, &env); err != nil {
				continue
			}
			if env.Type == manager.EventExtensionStatus {
				var statuses []manager.ExtensionPresence
				if err := json.Unmarshal(env.Data, &statuses); err != nil {
					t.Fatalf("unmarshal extension_status data: %v", err)
				}
				return statuses
			}
		}
	}

	// 1. Initially empty status list.
	req, _ := http.NewRequest(http.MethodGet, ts.URL+"/api/v1/extension/status", nil)
	req.Header.Set("X-Auth-Token", token)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	var initial []manager.ExtensionPresence
	_ = json.NewDecoder(resp.Body).Decode(&initial)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK || len(initial) != 0 {
		t.Fatalf("initial status = %d len=%d, want 200 len=0", resp.StatusCode, len(initial))
	}

	// 2. POST /api/v1/extension/hello marks Chrome connected and returns settings.
	body := bytes.NewBufferString(`{"browser":"chrome","version":"0.4.0"}`)
	req, _ = http.NewRequest(http.MethodPost, ts.URL+"/api/v1/extension/hello", body)
	req.Header.Set("X-Auth-Token", token)
	req.Header.Set("Content-Type", "application/json")
	resp, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	var helloReply struct {
		OK       bool                        `json:"ok"`
		Settings store.Settings              `json:"settings"`
		Browsers []manager.ExtensionPresence `json:"browsers"`
	}
	_ = json.NewDecoder(resp.Body).Decode(&helloReply)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK || !helloReply.OK {
		t.Fatalf("hello failed: status=%d reply=%+v", resp.StatusCode, helloReply)
	}
	if !helloReply.Settings.BrowserCaptureEnabled {
		t.Errorf("expected BrowserCaptureEnabled=true in hello settings reply")
	}

	// WebSocket must receive extension_status with connected=true.
	wsStatuses := readExtEvent()
	if len(wsStatuses) != 1 || wsStatuses[0].Browser != "chrome" || !wsStatuses[0].Connected || wsStatuses[0].Version != "0.4.0" {
		t.Fatalf("unexpected WS extension_status on hello: %+v", wsStatuses)
	}

	// 3. Advance 2m59s: still connected.
	advance(2*time.Minute + 59*time.Second)
	req, _ = http.NewRequest(http.MethodGet, ts.URL+"/api/v1/extension/status", nil)
	req.Header.Set("X-Auth-Token", token)
	resp, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	var beforeExpiry []manager.ExtensionPresence
	_ = json.NewDecoder(resp.Body).Decode(&beforeExpiry)
	resp.Body.Close()
	if len(beforeExpiry) != 1 || !beforeExpiry[0].Connected {
		t.Fatalf("expected chrome still connected at 2m59s, got %+v", beforeExpiry)
	}

	// 4. Advance 2 more seconds (total 3m01s > 3m TTL): expires to connected=false
	//    and pushes extension_status over WebSocket.
	advance(2 * time.Second)
	req, _ = http.NewRequest(http.MethodGet, ts.URL+"/api/v1/extension/status", nil)
	req.Header.Set("X-Auth-Token", token)
	resp, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	var afterExpiry []manager.ExtensionPresence
	_ = json.NewDecoder(resp.Body).Decode(&afterExpiry)
	resp.Body.Close()
	if len(afterExpiry) != 1 || afterExpiry[0].Connected {
		t.Fatalf("expected chrome disconnected after 3m, got %+v", afterExpiry)
	}
	if afterExpiry[0].LastSeenAt == "" || afterExpiry[0].Version != "0.4.0" {
		t.Fatalf("expected preserved lastSeenAt and version after expiry, got %+v", afterExpiry[0])
	}

	wsExpired := readExtEvent()
	if len(wsExpired) != 1 || wsExpired[0].Connected {
		t.Fatalf("expected WS extension_status with connected=false after expiry, got %+v", wsExpired)
	}

	// 5. Verify presence persisted in the SQLite settings table across manager reload.
	mgr2, err := manager.New(st, manager.Config{
		DataDir:                 t.TempDir(),
		DownloadsRoot:           t.TempDir(),
		ToolsDir:                t.TempDir(),
		DisableTorrentDiscovery: true,
		NowFunc:                 nowFn,
	})
	if err != nil {
		t.Fatalf("reload manager: %v", err)
	}
	defer mgr2.Close()
	reloaded := mgr2.ExtensionStatus()
	if len(reloaded) != 1 || reloaded[0].Browser != "chrome" || reloaded[0].Version != "0.4.0" {
		t.Fatalf("expected persisted chrome presence on reload, got %+v", reloaded)
	}
}

func TestAPI_ExtensionHostStatusAndRepair(t *testing.T) {
	const token = "host-status-token"
	registered := false

	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	mgr, err := manager.New(st, manager.Config{
		DataDir:                 t.TempDir(),
		DownloadsRoot:           t.TempDir(),
		ToolsDir:                t.TempDir(),
		DisableTorrentDiscovery: true,
		HostStatusChecker: func() manager.HostStatusResponse {
			return manager.HostStatusResponse{
				OK: registered,
				Browsers: []manager.HostBrowserStatus{
					{Browser: "chrome", Registered: registered, HostExists: registered},
				},
			}
		},
		NMHostRegistrar: func() error {
			registered = true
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

	// Missing initially.
	req, _ := http.NewRequest(http.MethodGet, ts.URL+"/api/v1/extension/host-status", nil)
	req.Header.Set("X-Auth-Token", token)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	var stBefore manager.HostStatusResponse
	_ = json.NewDecoder(resp.Body).Decode(&stBefore)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK || stBefore.OK {
		t.Fatalf("expected host-status ok=false initially, got status=%d %+v", resp.StatusCode, stBefore)
	}

	// Repair runs registrar and returns ok=true.
	req, _ = http.NewRequest(http.MethodPost, ts.URL+"/api/v1/extension/repair-host", nil)
	req.Header.Set("X-Auth-Token", token)
	resp, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	var stAfter manager.HostStatusResponse
	_ = json.NewDecoder(resp.Body).Decode(&stAfter)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK || !stAfter.OK {
		t.Fatalf("expected repair-host ok=true, got status=%d %+v", resp.StatusCode, stAfter)
	}
}

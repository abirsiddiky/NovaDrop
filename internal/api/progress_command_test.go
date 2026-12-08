package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"novadrop/internal/manager"
	"novadrop/internal/store"
)

func TestAPI_ShowProgressEmittedOnceAndNotStored(t *testing.T) {
	const token = "progress-test-token"

	// Local range-capable file server so the download completes deterministically.
	payload := bytes.Repeat([]byte("NOVADROP-PROGRESS-TEST-DATA-0123456789\n"), 256)
	fileSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.ServeContent(w, r, "sample.zip", time.Unix(1700000000, 0), bytes.NewReader(payload))
	}))
	defer fileSrv.Close()

	dataDir := t.TempDir()
	st, err := store.Open(filepath.Join(dataDir, "novadrop.db"))
	if err != nil {
		t.Fatalf("store.Open: %v", err)
	}
	defer st.Close()

	mgr, err := manager.New(st, manager.Config{
		DataDir:                 dataDir,
		DownloadsRoot:           t.TempDir(),
		DisableTorrentDiscovery: true,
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

	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=" + token
	conn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("ws dial: %v", err)
	}
	defer conn.Close()

	// 1. Add download with showProgress: true, startNow: true.
	resp, raw := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/downloads", token, map[string]any{
		"url":          fileSrv.URL + "/sample.zip",
		"startNow":     true,
		"showProgress": true,
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("status=%d body=%s", resp.StatusCode, string(raw))
	}
	var added store.DownloadRecord
	if err := json.Unmarshal(raw, &added); err != nil {
		t.Fatal(err)
	}

	// Read WebSocket events until the download reaches completed.
	showProgressCount := 0
	addedWithShowProgress := false
	reachedCompleted := false
	deadline := time.Now().Add(8 * time.Second)
	for time.Now().Before(deadline) {
		_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
		_, msgBytes, err := conn.ReadMessage()
		if err != nil {
			if reachedCompleted {
				break
			}
			t.Fatalf("ws read before completion: %v", err)
		}
		var env struct {
			Type string          `json:"type"`
			Data json.RawMessage `json:"data"`
		}
		if err := json.Unmarshal(msgBytes, &env); err != nil {
			continue
		}
		if env.Type == "added" || env.Type == "state" {
			var rec map[string]any
			if err := json.Unmarshal(env.Data, &rec); err != nil {
				continue
			}
			if rec["id"] != added.ID {
				continue
			}
			if sp, _ := rec["showProgress"].(bool); sp {
				showProgressCount++
				if env.Type == "added" {
					addedWithShowProgress = true
				}
			}
			if rec["status"] == "completed" {
				reachedCompleted = true
				break
			}
		}
	}

	if !reachedCompleted {
		t.Fatalf("download %s never reached completed over WS", added.ID)
	}
	if showProgressCount != 1 {
		t.Fatalf("expected showProgress:true on exactly 1 WS event, got %d", showProgressCount)
	}
	if !addedWithShowProgress {
		t.Fatalf("expected the single showProgress:true flag on the 'added' event")
	}

	// 2. Verify showProgress is NOT persisted in SQLite / GET response.
	getResp, getRaw := doAPIJSON(t, http.MethodGet, ts.URL+"/api/v1/downloads/"+added.ID, token, nil)
	if getResp.StatusCode != http.StatusOK {
		t.Fatalf("GET download status=%d body=%s", getResp.StatusCode, string(getRaw))
	}
	var persisted map[string]any
	if err := json.Unmarshal(getRaw, &persisted); err != nil {
		t.Fatal(err)
	}
	if sp, _ := persisted["showProgress"].(bool); sp {
		t.Fatalf("showProgress must not be stored in DB or returned by GET: %s", string(getRaw))
	}

	// 3. Add a second download with showProgress omitted (default false) -> must emit 0 showProgress:true events.
	resp2, raw2 := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/downloads", token, map[string]any{
		"url":            fileSrv.URL + "/sample.zip?v=2",
		"fileName":       "sample2.zip",
		"startNow":       true,
		"allowDuplicate": true,
	})
	if resp2.StatusCode != http.StatusCreated {
		t.Fatalf("second add status=%d body=%s", resp2.StatusCode, string(raw2))
	}
	var added2 store.DownloadRecord
	if err := json.Unmarshal(raw2, &added2); err != nil {
		t.Fatal(err)
	}
	deadline2 := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline2) {
		_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
		_, msgBytes, err := conn.ReadMessage()
		if err != nil {
			t.Fatalf("ws read second download: %v", err)
		}
		var env struct {
			Type string         `json:"type"`
			Data map[string]any `json:"data"`
		}
		if err := json.Unmarshal(msgBytes, &env); err != nil {
			continue
		}
		if (env.Type == "added" || env.Type == "state") && env.Data["id"] == added2.ID {
			if sp, _ := env.Data["showProgress"].(bool); sp {
				t.Fatalf("download without showProgress emitted showProgress:true on %s", env.Type)
			}
			if env.Data["status"] == "completed" {
				break
			}
		}
	}
}

func TestAPI_UICommandRelayToWebSocket(t *testing.T) {
	const token = "ui-cmd-token"

	dataDir := t.TempDir()
	st, err := store.Open(filepath.Join(dataDir, "novadrop.db"))
	if err != nil {
		t.Fatalf("store.Open: %v", err)
	}
	defer st.Close()

	mgr, err := manager.New(st, manager.Config{
		DataDir:                 dataDir,
		DownloadsRoot:           t.TempDir(),
		DisableTorrentDiscovery: true,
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

	// Bad request when target/cmd missing.
	badResp, _ := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/ui/command", token, map[string]any{
		"target": "",
		"cmd":    "focus",
	})
	if badResp.StatusCode != http.StatusBadRequest {
		t.Fatalf("expected 400 for empty target, got %d", badResp.StatusCode)
	}

	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=" + token
	conn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("ws dial: %v", err)
	}
	defer conn.Close()

	resp, raw := doAPIJSON(t, http.MethodPost, ts.URL+"/api/v1/ui/command", token, map[string]any{
		"target": "progress:dl-42",
		"cmd":    "focus",
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("ui/command status=%d body=%s", resp.StatusCode, string(raw))
	}

	_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, msgBytes, err := conn.ReadMessage()
	if err != nil {
		t.Fatalf("ws read ui_command: %v", err)
	}

	var ev struct {
		Type   string `json:"type"`
		Target string `json:"target"`
		Cmd    string `json:"cmd"`
	}
	if err := json.Unmarshal(msgBytes, &ev); err != nil {
		t.Fatalf("unmarshal ui_command: %v (%s)", err, string(msgBytes))
	}
	if ev.Type != "ui_command" || ev.Target != "progress:dl-42" || ev.Cmd != "focus" {
		t.Fatalf("unexpected ui_command event: %+v (raw=%s)", ev, string(msgBytes))
	}
}

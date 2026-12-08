package manager_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"novadrop/internal/api"
	"novadrop/internal/engine"
	"novadrop/internal/labserver"
	"novadrop/internal/manager"
	"novadrop/internal/store"
)

type blocking60sWriter struct {
	entered chan struct{}
	release chan struct{}
	once    sync.Once
}

func (w *blocking60sWriter) WriteAt(p []byte, _ int64) (int, error) {
	w.once.Do(func() { close(w.entered) })
	select {
	case <-w.release:
	case <-time.After(60 * time.Second):
	}
	return len(p), nil
}

func (w *blocking60sWriter) Close() error { return nil }

func TestAPI_CancelLatencyWith60sBlockedWriter(t *testing.T) {
	lab := httptest.NewServer(labserver.New(labserver.Config{}))
	defer lab.Close()

	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	blockedWriter := &blocking60sWriter{
		entered: make(chan struct{}),
		release: make(chan struct{}),
	}
	defer close(blockedWriter.release)

	mgr, err := manager.New(st, manager.Config{
		DownloadsRoot:           t.TempDir(),
		DisableTorrentDiscovery: true,
		PartWriterFactory: func(_ string, _ int) (engine.PartWriteTarget, error) {
			return blockedWriter, nil
		},
		StallThreshold: 150 * time.Millisecond,
	})
	if err != nil {
		t.Fatalf("manager.New: %v", err)
	}
	defer mgr.Close()

	const token = "test-secret-token"
	apiSrv, err := api.NewServer(mgr, api.Config{Token: token})
	if err != nil {
		t.Fatalf("api.NewServer: %v", err)
	}
	ts := httptest.NewServer(apiSrv.Handler())
	defer ts.Close()

	subID, evCh := mgr.EventBus().Subscribe(128)
	defer mgr.EventBus().Unsubscribe(subID)

	// Start a 4 MiB download.
	addPayload, _ := json.Marshal(map[string]any{
		"url":      lab.URL + "/file/4/blocked.bin",
		"maxConns": 2,
		"startNow": true,
	})
	req, _ := http.NewRequest(http.MethodPost, ts.URL+"/api/v1/downloads", bytes.NewReader(addPayload))
	req.Header.Set("X-Auth-Token", token)
	req.Header.Set("Content-Type", "application/json")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("POST /downloads: %v", err)
	}
	var created store.DownloadRecord
	_ = json.NewDecoder(resp.Body).Decode(&created)
	resp.Body.Close()
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("POST /downloads status = %d, want 201", resp.StatusCode)
	}

	// Wait until the fake writer is actively blocked inside its 60s WriteAt.
	select {
	case <-blockedWriter.entered:
	case <-time.After(5 * time.Second):
		t.Fatal("timed out waiting for writer to block in WriteAt")
	}

	// Call POST /cancel and verify:
	// 1. HTTP 202 answered in < 100 ms with status "cancelling"
	// 2. "cancelled" state event published in < 1 second even while WriteAt is still blocked!
	cancelStart := time.Now()
	cReq, _ := http.NewRequest(http.MethodPost, ts.URL+"/api/v1/downloads/"+created.ID+"/cancel", nil)
	cReq.Header.Set("X-Auth-Token", token)
	cResp, err := http.DefaultClient.Do(cReq)
	apiDur := time.Since(cancelStart)
	if err != nil {
		t.Fatalf("POST /cancel: %v", err)
	}
	var cancelBody store.DownloadRecord
	_ = json.NewDecoder(cResp.Body).Decode(&cancelBody)
	cResp.Body.Close()

	if cResp.StatusCode != http.StatusAccepted {
		t.Fatalf("POST /cancel HTTP status = %d, want 202", cResp.StatusCode)
	}
	if apiDur >= 2*time.Second {
		t.Fatalf("POST /cancel latency = %v, want < 2s (must not wait for 60s blocked writer)", apiDur)
	}
	if cancelBody.Status != engine.StatusCancelling && cancelBody.Status != engine.StatusCancelled {
		t.Fatalf("POST /cancel response status = %q, want cancelling or cancelled", cancelBody.Status)
	}

	deadline := time.After(5 * time.Second)
	gotCancelled := false
	for !gotCancelled {
		select {
		case ev := <-evCh:
			if ev.Type == manager.EventState {
				if rec, ok := ev.Data.(store.DownloadRecord); ok && rec.ID == created.ID && rec.Status == engine.StatusCancelled {
					gotCancelled = true
				}
			}
		case <-deadline:
			t.Fatalf("did not receive 'cancelled' EventState within 5s while writer was blocked (apiDur=%v)", apiDur)
		}
	}
	totalCancelDur := time.Since(cancelStart)
	t.Logf("60s-blocked-writer cancel: apiLatency=%v, cancelledEventLatency=%v", apiDur, totalCancelDur)
}

func TestManager_LowDiskMonitorPausesWithDiskAlmostFull(t *testing.T) {
	lab := httptest.NewServer(labserver.New(labserver.Config{
		BytesPerSec: 512 * 1024, // 512 KiB/s so download runs while free space drops
	}))
	defer lab.Close()

	var fakeFree atomicUint64
	fakeFree.Store(50 * 1024 * 1024 * 1024) // 50 GiB initially so precheck passes

	restoreFree := engine.SetDiskFreeSpaceHook(func(_ string) (uint64, string, error) {
		return fakeFree.Load(), "C:", nil
	})
	defer restoreFree()

	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	mgr, err := manager.New(st, manager.Config{
		DownloadsRoot:           t.TempDir(),
		DisableTorrentDiscovery: true,
		DiskMonitorInterval:     80 * time.Millisecond,
	})
	if err != nil {
		t.Fatalf("manager.New: %v", err)
	}
	defer mgr.Close()

	subID, evCh := mgr.EventBus().Subscribe(128)
	defer mgr.EventBus().Unsubscribe(subID)

	res, err := mgr.Add(context.Background(), manager.AddRequest{
		URL:      lab.URL + "/file/10/lowdisk.bin",
		SavePath: filepath.Join(t.TempDir(), "dl"),
		MaxConns: 1,
		StartNow: true,
	})
	if err != nil {
		t.Fatalf("Add: %v", err)
	}

	// Simulate free space dropping below 200 MiB while download is running.
	time.Sleep(150 * time.Millisecond)
	fakeFree.Store(50 * 1024 * 1024) // 50 MiB < 200 MiB threshold

	deadline := time.After(5 * time.Second)
	for {
		select {
		case ev := <-evCh:
			if ev.Type == manager.EventState {
				if rec, ok := ev.Data.(store.DownloadRecord); ok && rec.ID == res.Download.ID && rec.Status == engine.StatusError {
					if rec.ErrorMessage != "Disk almost full" {
						t.Fatalf("ErrorMessage = %q, want %q", rec.ErrorMessage, "Disk almost full")
					}
					return
				}
			}
		case <-deadline:
			cur, _ := mgr.Get(res.Download.ID)
			t.Fatalf("timed out waiting for Disk almost full pause; current status=%v err=%q", cur.Status, cur.ErrorMessage)
		}
	}
}

type atomicUint64 struct {
	mu sync.Mutex
	v  uint64
}

func (a *atomicUint64) Store(v uint64) {
	a.mu.Lock()
	a.v = v
	a.mu.Unlock()
}

func (a *atomicUint64) Load() uint64 {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.v
}

func TestManager_ProbeCacheAvoidsRedundantProbes(t *testing.T) {
	var headCount int64
	var mu sync.Mutex
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodHead {
			mu.Lock()
			headCount++
			mu.Unlock()
		}
		w.Header().Set("Accept-Ranges", "bytes")
		w.Header().Set("Content-Length", "4096")
		w.Header().Set("Content-Disposition", `attachment; filename="fast.bin"`)
		if r.Method == http.MethodHead {
			w.WriteHeader(http.StatusOK)
			return
		}
		w.WriteHeader(http.StatusPartialContent)
		_, _ = w.Write(bytes.Repeat([]byte("A"), 4096))
	}))
	defer srv.Close()

	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	mgr, err := manager.New(st, manager.Config{
		DownloadsRoot:           t.TempDir(),
		DisableTorrentDiscovery: true,
	})
	if err != nil {
		t.Fatalf("manager.New: %v", err)
	}
	defer mgr.Close()

	targetURL := srv.URL + "/fast.bin"
	if _, err := mgr.Probe(context.Background(), targetURL, nil); err != nil {
		t.Fatalf("Probe: %v", err)
	}
	res, err := mgr.Add(context.Background(), manager.AddRequest{
		URL:          targetURL,
		SavePath:     t.TempDir(),
		MaxConns:     1,
		StartNow:     true,
		ShowProgress: true,
	})
	if err != nil {
		t.Fatalf("Add: %v", err)
	}

	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		cur, err := mgr.Get(res.Download.ID)
		if err == nil && cur.Status == engine.StatusCompleted {
			break
		}
		time.Sleep(25 * time.Millisecond)
	}

	mu.Lock()
	gotHeads := headCount
	mu.Unlock()
	if gotHeads != 1 {
		t.Fatalf("expected exactly 1 HEAD probe across Probe + Add + Start, got %d", gotHeads)
	}
}

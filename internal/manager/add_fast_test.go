package manager

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"novadrop/internal/engine"
	"novadrop/internal/store"
)

func TestManager_AddAcknowledgesImmediatelyWhileProbeIsSlow(t *testing.T) {
	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	mgr, err := New(st, Config{
		DataDir:                 t.TempDir(),
		DownloadsRoot:           t.TempDir(),
		DisableTorrentDiscovery: true,
		RetryBaseDelay:          50 * time.Millisecond,
	})
	if err != nil {
		t.Fatalf("manager.New: %v", err)
	}
	defer mgr.Close()

	// Server delays probe by 1.2s before responding with 200/206.
	payload := make([]byte, 64*1024)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodHead || r.Header.Get("Range") == "bytes=0-0" {
			select {
			case <-r.Context().Done():
				return
			case <-time.After(1200 * time.Millisecond):
			}
			w.Header().Set("Content-Disposition", `attachment; filename="slow-resolved.bin"`)
			w.Header().Set("Accept-Ranges", "bytes")
			if r.Method == http.MethodHead {
				w.Header().Set("Content-Length", "65536")
				w.WriteHeader(http.StatusOK)
				return
			}
			w.Header().Set("Content-Range", "bytes 0-0/65536")
			w.Header().Set("Content-Length", "1")
			w.WriteHeader(http.StatusPartialContent)
			_, _ = w.Write(payload[:1])
			return
		}
		w.Header().Set("Content-Length", "65536")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write(payload)
	}))
	defer srv.Close()

	subID, evCh := mgr.EventBus().Subscribe(64)
	defer mgr.EventBus().Unsubscribe(subID)

	start := time.Now()
	res, err := mgr.Add(context.Background(), AddRequest{
		URL:          srv.URL + "/download",
		StartNow:     true,
		ShowProgress: true,
	})
	elapsed := time.Since(start)
	if err != nil {
		t.Fatalf("Add failed: %v", err)
	}
	if elapsed > 200*time.Millisecond {
		t.Fatalf("Add took %v, expected < 200ms (must acknowledge before slow probe)", elapsed)
	}
	if res.Download.Status != engine.StatusQueued {
		t.Fatalf("initial status = %q, want queued", res.Download.Status)
	}

	// Verify immediate EventAdded carried showProgress:true.
	select {
	case ev := <-evCh:
		if ev.Type != EventAdded {
			t.Fatalf("first event type = %q, want added", ev.Type)
		}
		rec, ok := ev.Data.(store.DownloadRecord)
		if !ok || !rec.ShowProgress || rec.ID != res.Download.ID {
			t.Fatalf("expected EventAdded with showProgress=true for %q, got %#v", res.Download.ID, ev.Data)
		}
	case <-time.After(500 * time.Millisecond):
		t.Fatal("timed out waiting for immediate EventAdded")
	}

	// Verify opening window watch keeps 500ms progress rate active immediately.
	mgr.SetWatchedDownloads(nil)
	if !mgr.IsDownloadWatched(res.Download.ID) {
		t.Fatalf("expected opening window download %q to be watched immediately", res.Download.ID)
	}

	// Verify background probe finishes, updates filename/size, and completes download.
	deadline := time.After(8 * time.Second)
	for {
		cur, gErr := mgr.Get(res.Download.ID)
		if gErr != nil {
			t.Fatalf("Get: %v", gErr)
		}
		if cur.Status == engine.StatusCompleted {
			if cur.FileName != "slow-resolved.bin" {
				t.Errorf("final FileName = %q, want slow-resolved.bin", cur.FileName)
			}
			if cur.TotalSize != 65536 {
				t.Errorf("final TotalSize = %d, want 65536", cur.TotalSize)
			}
			break
		}
		select {
		case <-evCh:
		case <-time.After(50 * time.Millisecond):
		case <-deadline:
			t.Fatalf("timed out waiting for async-probed download to complete, status=%q err=%q", cur.Status, cur.ErrorMessage)
		}
	}
}

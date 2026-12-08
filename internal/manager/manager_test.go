package manager

import (
	"context"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"

	"novadrop/internal/engine"
	"novadrop/internal/labserver"
	"novadrop/internal/store"
)

func TestManager_AddDownloadDuplicateAndLifecycle(t *testing.T) {
	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	dlRoot := t.TempDir()
	mgr, err := New(st, Config{
		DataDir:                 t.TempDir(),
		DownloadsRoot:           dlRoot,
		DisableTorrentDiscovery: true,
		RetryBaseDelay:          50 * time.Millisecond,
	})
	if err != nil {
		t.Fatalf("manager.New: %v", err)
	}
	defer mgr.Close()

	srv := labserver.New(labserver.Config{})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	ctx := context.Background()

	// Add without starting so we can test duplicate detection on unfinished URL.
	res1, err := mgr.Add(ctx, AddRequest{
		URL:      ts.URL + "/file/1",
		StartNow: false,
	})
	if err != nil {
		t.Fatalf("Add 1: %v", err)
	}
	if res1.Duplicate {
		t.Fatal("expected first Add not to be duplicate")
	}
	if res1.Download.Status != engine.StatusQueued {
		t.Fatalf("status = %q, want queued", res1.Download.Status)
	}

	// Second Add of the same URL returns Duplicate with existing ID.
	resDup, err := mgr.Add(ctx, AddRequest{
		URL:      ts.URL + "/file/1",
		StartNow: true,
	})
	if err != nil {
		t.Fatalf("Add duplicate: %v", err)
	}
	if !resDup.Duplicate || resDup.ExistingID != res1.Download.ID {
		t.Fatalf("expected duplicate pointing to %q, got %+v", res1.Download.ID, resDup)
	}

	// Resume and wait for completion.
	subID, evCh := mgr.EventBus().Subscribe(64)
	defer mgr.EventBus().Unsubscribe(subID)

	if _, err := mgr.Resume(res1.Download.ID); err != nil {
		t.Fatalf("Resume: %v", err)
	}

	deadline := time.After(15 * time.Second)
	for {
		rec, err := mgr.Get(res1.Download.ID)
		if err != nil {
			t.Fatalf("Get: %v", err)
		}
		if rec.Status == engine.StatusCompleted {
			if _, statErr := os.Stat(rec.FilePath); statErr != nil {
				t.Fatalf("expected completed file at %q: %v", rec.FilePath, statErr)
			}
			break
		}
		select {
		case <-evCh:
		case <-time.After(50 * time.Millisecond):
		case <-deadline:
			t.Fatalf("timed out waiting for completion, status=%q", rec.Status)
		}
	}

	// Delete with deleteFile=true removes file and row.
	rec, _ := mgr.Get(res1.Download.ID)
	if err := mgr.Delete(res1.Download.ID, true); err != nil {
		t.Fatalf("Delete: %v", err)
	}
	if _, err := os.Stat(rec.FilePath); !os.IsNotExist(err) {
		t.Errorf("expected file %q to be deleted", rec.FilePath)
	}
}

func TestManager_QueueConcurrencyAndSchedulerFinishAction(t *testing.T) {
	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	var powerCalled atomic.Int32
	var powerAction atomic.Value

	dlRoot := t.TempDir()
	mgr, err := New(st, Config{
		DataDir:                 t.TempDir(),
		DownloadsRoot:           dlRoot,
		DisableTorrentDiscovery: true,
		FinishActionDelay:       200 * time.Millisecond,
		PowerRunner: func(action string) error {
			powerAction.Store(action)
			powerCalled.Add(1)
			return nil
		},
	})
	if err != nil {
		t.Fatalf("manager.New: %v", err)
	}
	defer mgr.Close()

	q, err := mgr.CreateQueue(store.QueueRecord{
		ID:            "q-serial",
		Name:          "Serial",
		MaxConcurrent: 1,
		Enabled:       true,
		OnFinish:      store.OnFinishShutdown,
	})
	if err != nil {
		t.Fatalf("CreateQueue: %v", err)
	}

	srv := labserver.New(labserver.Config{BytesPerSec: 4 * 1024 * 1024})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	// Add 2 downloads queued into q-serial.
	for _, name := range []string{"one.bin", "two.bin"} {
		_, err := mgr.Add(context.Background(), AddRequest{
			URL:            ts.URL + "/file/1",
			FileName:       name,
			QueueID:        q.ID,
			StartNow:       false,
			AllowDuplicate: true,
		})
		if err != nil {
			t.Fatalf("Add %s: %v", name, err)
		}
	}

	subID, evCh := mgr.EventBus().Subscribe(64)
	defer mgr.EventBus().Unsubscribe(subID)

	if err := mgr.StartQueue(q.ID); err != nil {
		t.Fatalf("StartQueue: %v", err)
	}

	// Wait until queue_finished fires, then verify power action runs (or can be canceled).
	deadline := time.After(15 * time.Second)
	sawQueueFinished := false
	for !sawQueueFinished {
		select {
		case ev := <-evCh:
			if ev.Type == EventQueueFinished {
				sawQueueFinished = true
			}
		case <-deadline:
			t.Fatal("timed out waiting for queue_finished event")
		}
	}

	// Wait for the 200ms finish action delay to execute.
	waitDeadline := time.After(3 * time.Second)
	for powerCalled.Load() == 0 {
		select {
		case <-time.After(20 * time.Millisecond):
		case <-waitDeadline:
			t.Fatal("expected power finish action to run after countdown")
		}
	}
	if got := powerAction.Load().(string); got != store.OnFinishShutdown {
		t.Fatalf("power action = %q, want %q", got, store.OnFinishShutdown)
	}

	// Also verify CancelFinishAction cancels a pending countdown.
	powerCalled.Store(0)
	mgr.schedulePowerFinishAction(*q)
	if !mgr.CancelFinishAction(q.ID) {
		t.Fatal("expected CancelFinishAction to return true")
	}
	time.Sleep(350 * time.Millisecond)
	if powerCalled.Load() != 0 {
		t.Fatal("canceled power action should not have executed")
	}
}

func TestManager_StartupNormalizesInterruptedDownloads(t *testing.T) {
	st, err := store.OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	// Create a scheduled queue and seed downloads in both queues.
	if err := st.CreateQueue(&store.QueueRecord{
		ID:            "sched",
		Name:          "Night",
		MaxConcurrent: 2,
		Enabled:       true,
		StartTime:     "02:00",
		DaysMask:      127,
		OnFinish:      store.OnFinishNone,
	}); err != nil {
		t.Fatal(err)
	}

	dlRoot := t.TempDir()
	records := []store.DownloadRecord{
		{ID: "d-running", URL: "http://x/1", FilePath: filepath.Join(dlRoot, "1"), FileName: "1", Status: engine.StatusDownloading, QueueID: store.DefaultQueueID},
		{ID: "d-queued-main", URL: "http://x/2", FilePath: filepath.Join(dlRoot, "2"), FileName: "2", Status: engine.StatusQueued, QueueID: store.DefaultQueueID},
		{ID: "d-queued-sched", URL: "http://x/3", FilePath: filepath.Join(dlRoot, "3"), FileName: "3", Status: engine.StatusQueued, QueueID: "sched"},
	}
	for i := range records {
		if err := st.CreateDownload(&records[i]); err != nil {
			t.Fatal(err)
		}
	}

	mgr, err := New(st, Config{
		DataDir:                 t.TempDir(),
		DownloadsRoot:           dlRoot,
		DisableTorrentDiscovery: true,
	})
	if err != nil {
		t.Fatalf("manager.New: %v", err)
	}
	defer mgr.Close()

	d1, _ := mgr.Get("d-running")
	d2, _ := mgr.Get("d-queued-main")
	d3, _ := mgr.Get("d-queued-sched")

	if d1.Status != engine.StatusPaused {
		t.Errorf("d-running status = %q, want paused", d1.Status)
	}
	if d2.Status != engine.StatusPaused {
		t.Errorf("d-queued-main status = %q, want paused", d2.Status)
	}
	if d3.Status != engine.StatusQueued {
		t.Errorf("d-queued-sched status = %q, want queued (scheduled queue preserved)", d3.Status)
	}
}

func TestShouldCapture(t *testing.T) {
	cfg := store.DefaultSettings("/downloads")
	cfg.CaptureExcludedHosts = []string{"excluded.example.com"}

	if !ShouldCapture(cfg, CaptureRequest{
		URL:      "https://files.example.org/release.zip",
		FileName: "release.zip",
		Size:     2 * 1024 * 1024,
	}) {
		t.Error("expected large .zip to be captured")
	}

	if ShouldCapture(cfg, CaptureRequest{
		URL:      "https://files.example.org/tiny.zip",
		FileName: "tiny.zip",
		Size:     100 * 1024, // below 512 KB
	}) {
		t.Error("expected file below minCaptureSizeKB to be ignored")
	}

	if ShouldCapture(cfg, CaptureRequest{
		URL:      "https://sub.excluded.example.com/big.zip",
		FileName: "big.zip",
		Size:     5 * 1024 * 1024,
	}) {
		t.Error("expected excluded host to be ignored")
	}

	if ShouldCapture(cfg, CaptureRequest{
		URL:      "https://files.example.org/page.html",
		FileName: "page.html",
		Size:     5 * 1024 * 1024,
	}) {
		t.Error("expected uncaptured extension .html to be ignored")
	}
}

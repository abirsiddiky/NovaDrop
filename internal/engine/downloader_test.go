package engine

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"

	"novadrop/internal/labserver"
)

func fileSHA256(t *testing.T, path string) string {
	t.Helper()
	f, err := os.Open(path)
	if err != nil {
		t.Fatalf("open %q for sha256: %v", path, err)
	}
	defer f.Close()

	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		t.Fatalf("hash %q: %v", path, err)
	}
	return hex.EncodeToString(h.Sum(nil))
}

func TestDownloader_50MB_8Conns(t *testing.T) {
	srv := labserver.New(labserver.Config{})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	const sizeMB = 50
	const totalBytes = sizeMB * 1024 * 1024
	dest := filepath.Join(t.TempDir(), "file-50mb.bin")

	dl, err := NewDownloader(DownloaderConfig{
		ID:         "dl-50mb",
		URL:        ts.URL + "/file/50",
		FilePath:   dest,
		MaxConns:   8,
		HostLimits: NewMemoryHostLimitStore(),
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()

	if err := dl.Start(ctx); err != nil {
		t.Fatalf("Start failed: %v", err)
	}

	gotHash := fileSHA256(t, dest)
	wantHash := labserver.ExpectedSHA256(totalBytes)
	if gotHash != wantHash {
		t.Fatalf("SHA-256 mismatch: got %s, want %s", gotHash, wantHash)
	}

	if _, err := os.Stat(SidecarPath(dest)); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("expected sidecar %q to be deleted on completion", SidecarPath(dest))
	}
	if _, err := os.Stat(PartPath(dest)); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("expected part file %q to be renamed on completion", PartPath(dest))
	}
}

func TestDownloader_MaxConns2(t *testing.T) {
	srv := labserver.New(labserver.Config{
		MaxConns:    2,
		BytesPerSec: 2 * 1024 * 1024,
	})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	hostLimits := NewMemoryHostLimitStore()
	const sizeMB = 4
	const totalBytes = sizeMB * 1024 * 1024
	dest1 := filepath.Join(t.TempDir(), "maxconns-1.bin")

	dl1, err := NewDownloader(DownloaderConfig{
		ID:             "dl-maxconns-1",
		URL:            ts.URL + "/file/4",
		FilePath:       dest1,
		MaxConns:       8,
		HostLimits:     hostLimits,
		RetryBaseDelay: 50 * time.Millisecond,
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	if err := dl1.Start(ctx); err != nil {
		t.Fatalf("dl1.Start failed: %v", err)
	}

	wantHash := labserver.ExpectedSHA256(totalBytes)
	if got := fileSHA256(t, dest1); got != wantHash {
		t.Fatalf("dl1 SHA-256 mismatch: got %s, want %s", got, wantHash)
	}

	st1 := dl1.State()
	if st1.MaxConns != 2 {
		t.Fatalf("expected dl1 to settle on MaxConns=2, got %d", st1.MaxConns)
	}
	if srv.MaxObservedConns() > 2 {
		t.Fatalf("server observed %d concurrent connections, want <= 2", srv.MaxObservedConns())
	}

	// Verify the next download to the same host starts with the learned limit of 2.
	dest2 := filepath.Join(t.TempDir(), "maxconns-2.bin")
	dl2, err := NewDownloader(DownloaderConfig{
		ID:             "dl-maxconns-2",
		URL:            ts.URL + "/file/2",
		FilePath:       dest2,
		MaxConns:       8,
		HostLimits:     hostLimits,
		RetryBaseDelay: 50 * time.Millisecond,
	})
	if err != nil {
		t.Fatalf("NewDownloader dl2: %v", err)
	}
	if err := dl2.Start(ctx); err != nil {
		t.Fatalf("dl2.Start failed: %v", err)
	}
	st2 := dl2.State()
	if st2.MaxConns != 2 {
		t.Fatalf("expected dl2 to inherit learned MaxConns=2, got %d", st2.MaxConns)
	}
	if len(st2.Segments) < 2 {
		t.Fatalf("expected dl2 to use 2 initial segments, got %d", len(st2.Segments))
	}
}

func TestDownloader_DropAfterBytes(t *testing.T) {
	srv := labserver.New(labserver.Config{
		DropAfterBytes: 350 * 1024,
	})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	const sizeMB = 4
	const totalBytes = sizeMB * 1024 * 1024
	dest := filepath.Join(t.TempDir(), "drop-test.bin")

	dl, err := NewDownloader(DownloaderConfig{
		ID:             "dl-drop",
		URL:            ts.URL + "/file/4",
		FilePath:       dest,
		MaxConns:       4,
		HostLimits:     NewMemoryHostLimitStore(),
		RetryBaseDelay: 50 * time.Millisecond,
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	if err := dl.Start(ctx); err != nil {
		t.Fatalf("Start failed: %v", err)
	}

	gotHash := fileSHA256(t, dest)
	wantHash := labserver.ExpectedSHA256(totalBytes)
	if gotHash != wantHash {
		t.Fatalf("SHA-256 mismatch: got %s, want %s", gotHash, wantHash)
	}
}

func TestDownloader_PauseAndResume(t *testing.T) {
	srv := labserver.New(labserver.Config{
		BytesPerSec: 600 * 1024,
	})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	const sizeMB = 6
	const totalBytes = sizeMB * 1024 * 1024
	dest := filepath.Join(t.TempDir(), "pause-resume.bin")
	hostLimits := NewMemoryHostLimitStore()

	dl1, err := NewDownloader(DownloaderConfig{
		ID:         "dl-pause-resume",
		URL:        ts.URL + "/file/6",
		FilePath:   dest,
		MaxConns:   4,
		HostLimits: hostLimits,
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	errCh := make(chan error, 1)
	go func() {
		errCh <- dl1.Start(ctx)
	}()

	deadline := time.After(15 * time.Second)
	paused := false
	for !paused {
		select {
		case ev := <-dl1.Events():
			if ev.Downloaded >= 512*1024 && ev.Downloaded < totalBytes {
				dl1.Pause()
				paused = true
			}
		case <-deadline:
			dl1.Cancel()
			t.Fatal("timed out waiting for partial download progress before pause")
		}
	}

	if err := <-errCh; !errors.Is(err, ErrPaused) {
		t.Fatalf("expected ErrPaused, got %v", err)
	}

	saved, err := LoadState(SidecarPath(dest))
	if err != nil {
		t.Fatalf("LoadState: %v", err)
	}
	if saved.Status != StatusPaused {
		t.Fatalf("saved status = %q, want %q", saved.Status, StatusPaused)
	}

	dl2, err := NewDownloaderFromState(saved, DownloaderConfig{
		HostLimits: hostLimits,
	})
	if err != nil {
		t.Fatalf("NewDownloaderFromState: %v", err)
	}

	if err := dl2.Resume(ctx); err != nil {
		t.Fatalf("Resume failed: %v", err)
	}

	gotHash := fileSHA256(t, dest)
	wantHash := labserver.ExpectedSHA256(totalBytes)
	if gotHash != wantHash {
		t.Fatalf("resumed file SHA-256 mismatch: got %s, want %s", gotHash, wantHash)
	}
}

func TestDownloader_NoRanges(t *testing.T) {
	srv := labserver.New(labserver.Config{
		NoRanges: true,
	})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	const sizeMB = 4
	const totalBytes = sizeMB * 1024 * 1024
	dest := filepath.Join(t.TempDir(), "no-ranges.bin")

	dl, err := NewDownloader(DownloaderConfig{
		ID:         "dl-noranges",
		URL:        ts.URL + "/file/4",
		FilePath:   dest,
		MaxConns:   8,
		HostLimits: NewMemoryHostLimitStore(),
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	if err := dl.Start(ctx); err != nil {
		t.Fatalf("Start failed: %v", err)
	}

	st := dl.State()
	if st.AcceptRanges {
		t.Errorf("expected AcceptRanges=false")
	}
	if len(st.Segments) != 1 {
		t.Errorf("expected exactly 1 segment, got %d", len(st.Segments))
	}
	if srv.MaxObservedConns() != 1 {
		t.Errorf("expected exactly 1 connection on server, observed %d", srv.MaxObservedConns())
	}

	gotHash := fileSHA256(t, dest)
	wantHash := labserver.ExpectedSHA256(totalBytes)
	if gotHash != wantHash {
		t.Fatalf("SHA-256 mismatch: got %s, want %s", gotHash, wantHash)
	}
}

func TestDownloader_ChangeETag(t *testing.T) {
	srv := labserver.New(labserver.Config{
		ChangeETag:  true,
		BytesPerSec: 600 * 1024,
	})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	const sizeMB = 4
	const totalBytes = sizeMB * 1024 * 1024
	dest := filepath.Join(t.TempDir(), "change-etag.bin")
	hostLimits := NewMemoryHostLimitStore()

	dl1, err := NewDownloader(DownloaderConfig{
		ID:         "dl-etag",
		URL:        ts.URL + "/file/4",
		FilePath:   dest,
		MaxConns:   4,
		HostLimits: hostLimits,
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	errCh := make(chan error, 1)
	go func() {
		errCh <- dl1.Start(ctx)
	}()

	deadline := time.After(15 * time.Second)
	paused := false
	for !paused {
		select {
		case ev := <-dl1.Events():
			if ev.Downloaded >= 256*1024 && ev.Downloaded < totalBytes {
				dl1.Pause()
				paused = true
			}
		case <-deadline:
			dl1.Cancel()
			t.Fatal("timed out waiting for progress before pause")
		}
	}

	if err := <-errCh; !errors.Is(err, ErrPaused) {
		t.Fatalf("expected ErrPaused, got %v", err)
	}

	saved, err := LoadState(SidecarPath(dest))
	if err != nil {
		t.Fatalf("LoadState: %v", err)
	}
	oldETag := saved.ETag

	dl2, err := NewDownloaderFromState(saved, DownloaderConfig{
		HostLimits: hostLimits,
	})
	if err != nil {
		t.Fatalf("NewDownloaderFromState: %v", err)
	}

	if err := dl2.Resume(ctx); err != nil {
		t.Fatalf("Resume failed: %v", err)
	}

	st2 := dl2.State()
	if st2.ETag == oldETag {
		t.Fatalf("expected new ETag after restart, still had %q", st2.ETag)
	}

	gotHash := fileSHA256(t, dest)
	wantHash := labserver.ExpectedSHA256(totalBytes)
	if gotHash != wantHash {
		t.Fatalf("SHA-256 mismatch: got %s, want %s", gotHash, wantHash)
	}
}

func TestDownloader_SlowFirstConn(t *testing.T) {
	srv := labserver.New(labserver.Config{
		SlowFirstConn: true,
		BytesPerSec:   6 * 1024 * 1024,
	})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	const sizeMB = 8
	const totalBytes = sizeMB * 1024 * 1024
	const initialConns = 4
	dest := filepath.Join(t.TempDir(), "slow-first-conn.bin")

	dl, err := NewDownloader(DownloaderConfig{
		ID:         "dl-slow-first",
		URL:        ts.URL + "/file/8",
		FilePath:   dest,
		MaxConns:   initialConns,
		HostLimits: NewMemoryHostLimitStore(),
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	if err := dl.Start(ctx); err != nil {
		t.Fatalf("Start failed: %v", err)
	}

	st := dl.State()
	if len(st.Segments) <= initialConns {
		t.Fatalf("expected dynamic splitting to create > %d segments, got %d", initialConns, len(st.Segments))
	}

	gotHash := fileSHA256(t, dest)
	wantHash := labserver.ExpectedSHA256(totalBytes)
	if gotHash != wantHash {
		t.Fatalf("SHA-256 mismatch: got %s, want %s", gotHash, wantHash)
	}
}

func TestResolveUniquePath(t *testing.T) {
	dir := t.TempDir()
	base := filepath.Join(dir, "video.mp4")

	p0, err := ResolveUniquePath(base)
	if err != nil || p0 != base {
		t.Fatalf("first path = %q, err=%v; want %q", p0, err, base)
	}
	if err := os.WriteFile(base, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}

	p1, err := ResolveUniquePath(base)
	want1 := filepath.Join(dir, "video (1).mp4")
	if err != nil || p1 != want1 {
		t.Fatalf("second path = %q, err=%v; want %q", p1, err, want1)
	}
	if err := os.WriteFile(want1, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}

	p2, err := ResolveUniquePath(base)
	want2 := filepath.Join(dir, "video (2).mp4")
	if err != nil || p2 != want2 {
		t.Fatalf("third path = %q, err=%v; want %q", p2, err, want2)
	}
}

func TestBandwidthLimiter_LiveUpdate(t *testing.T) {
	defer SetGlobalLimit(0)

	SetGlobalLimit(0)
	lim := NewBandwidthLimiter(512 * 1024)
	ctx := context.Background()

	if err := lim.WaitN(ctx, MinLimiterBurst); err != nil {
		t.Fatalf("WaitN initial burst: %v", err)
	}

	lim.SetLimit(0)
	start := time.Now()
	if err := lim.WaitN(ctx, MinLimiterBurst); err != nil {
		t.Fatalf("WaitN after unlimited: %v", err)
	}
	if elapsed := time.Since(start); elapsed > 100*time.Millisecond {
		t.Fatalf("expected immediate return after SetLimit(0), took %v", elapsed)
	}
}

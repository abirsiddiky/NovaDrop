package engine

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"novadrop/internal/labserver"
)

func TestSparsePrealloc_12GiB_TimingComparison(t *testing.T) {
	if testing.Short() {
		t.Skip("skipping multi-GB sparse preallocation benchmark in -short mode")
	}
	if runtime.GOOS != "windows" {
		t.Skip("NTFS sparse vs non-sparse zero-fill comparison is Windows-specific")
	}

	tmpDir := t.TempDir()
	vol, err := QueryVolumeInfo(tmpDir)
	if err != nil {
		t.Fatalf("QueryVolumeInfo: %v", err)
	}
	if !vol.SupportsSparse {
		t.Skipf("temp volume %s (%s) does not support sparse files", vol.RootPath, vol.FileSystemName)
	}

	freeBytes, _, err := DiskFreeSpace(tmpDir)
	if err != nil || freeBytes < 20*1024*1024*1024 {
		t.Skipf("need >= 20 GiB free for 12 GiB sparse prealloc test (have %d)", freeBytes)
	}

	const size12GiB int64 = 12 * 1024 * 1024 * 1024
	const oneMiB = 1024 * 1024
	payload := make([]byte, oneMiB)
	for i := range payload {
		payload[i] = byte(i)
	}

	// 1. New sparse preallocation on 12 GiB file.
	sparsePath := filepath.Join(tmpDir, "sparse-12gib.part")
	defer os.Remove(sparsePath)

	sf, err := os.OpenFile(sparsePath, os.O_CREATE|os.O_RDWR|os.O_TRUNC, 0o644)
	if err != nil {
		t.Fatalf("open sparse file: %v", err)
	}
	forceSingle, err := PreallocatePartFile(sf, vol, size12GiB, false, PreallocateSparse)
	if err != nil {
		_ = sf.Close()
		t.Fatalf("PreallocatePartFile(sparse): %v", err)
	}
	if forceSingle {
		_ = sf.Close()
		t.Fatalf("expected multi-conn on sparse-capable volume %s", vol.FileSystemName)
	}

	isSparse, err := HasSparseAttribute(sparsePath)
	if err != nil {
		_ = sf.Close()
		t.Fatalf("HasSparseAttribute: %v", err)
	}
	if !isSparse {
		_ = sf.Close()
		t.Fatalf("expected FILE_ATTRIBUTE_SPARSE_FILE to be set on %s", sparsePath)
	}

	sparseStart := time.Now()
	if _, err := sf.WriteAt(payload, size12GiB-oneMiB); err != nil {
		_ = sf.Close()
		t.Fatalf("sparse WriteAt last MiB: %v", err)
	}
	sparseDur := time.Since(sparseStart)
	_ = sf.Close()
	_ = os.Remove(sparsePath)

	if sparseDur >= 200*time.Millisecond {
		t.Fatalf("sparse 12 GiB last-MiB WriteAt took %v, want < 200ms", sparseDur)
	}

	// 2. Old non-sparse Truncate + WriteAt at far offset as evidence of NTFS zero-fill stall.
	// Using 1 GiB non-sparse already triggers full synchronous zero-fill (~1-5 s on NVMe,
	// orders of magnitude slower than 12 GiB sparse).
	const oldEvidenceSize int64 = 1 * 1024 * 1024 * 1024
	oldPath := filepath.Join(tmpDir, "nonsparse-old.part")
	defer os.Remove(oldPath)

	of, err := os.OpenFile(oldPath, os.O_CREATE|os.O_RDWR|os.O_TRUNC, 0o644)
	if err != nil {
		t.Fatalf("open non-sparse file: %v", err)
	}
	if err := of.Truncate(oldEvidenceSize); err != nil {
		_ = of.Close()
		t.Fatalf("old Truncate: %v", err)
	}
	oldStart := time.Now()
	if _, err := of.WriteAt(payload, oldEvidenceSize-oneMiB); err != nil {
		_ = of.Close()
		t.Fatalf("old WriteAt last MiB: %v", err)
	}
	oldDur := time.Since(oldStart)
	_ = of.Close()
	_ = os.Remove(oldPath)

	t.Logf("PREALLOC EVIDENCE: sparse 12 GiB last-MiB WriteAt = %v (<200ms); old non-sparse 1 GiB last-MiB WriteAt = %v", sparseDur, oldDur)
	if oldDur <= sparseDur {
		t.Errorf("expected old non-sparse WriteAt (%v) to be slower than sparse 12 GiB WriteAt (%v)", oldDur, sparseDur)
	}
}

func TestDiskSpacePrecheck_RefusesInsufficientFreeSpace(t *testing.T) {
	restoreVol := SetVolumeInfoHook(func(dir string) (VolumeInfo, error) {
		return VolumeInfo{RootPath: `D:\`, FileSystemName: "NTFS", SupportsSparse: true}, nil
	})
	defer restoreVol()

	restoreFree := SetDiskFreeSpaceHook(func(dir string) (uint64, string, error) {
		return (84 * 1024 * 1024 * 1024) / 10, "D:", nil
	})
	defer restoreFree()

	const size11GiB int64 = 11 * 1024 * 1024 * 1024
	_, err := CheckDestinationPreconditions(`D:\Downloads`, size11GiB, size11GiB)
	if err == nil {
		t.Fatal("expected DiskFullPrecheckError, got nil")
	}
	var preErr *DiskFullPrecheckError
	if !errors.As(err, &preErr) {
		t.Fatalf("expected *DiskFullPrecheckError, got %T: %v", err, err)
	}
	if preErr.Code != "disk_full_precheck" {
		t.Errorf("Code = %q, want disk_full_precheck", preErr.Code)
	}
	if preErr.Drive != "D:" {
		t.Errorf("Drive = %q, want D:", preErr.Drive)
	}
	if !strings.Contains(preErr.Error(), "Not enough free space on drive D:") {
		t.Errorf("unexpected error message: %q", preErr.Error())
	}
}

func TestFAT32Rule_Refuses4GiBAndForcesSingleConnSmaller(t *testing.T) {
	restoreVol := SetVolumeInfoHook(func(dir string) (VolumeInfo, error) {
		return VolumeInfo{RootPath: `E:\`, FileSystemName: "FAT32", SupportsSparse: false}, nil
	})
	defer restoreVol()

	restoreFree := SetDiskFreeSpaceHook(func(dir string) (uint64, string, error) {
		return 100 * 1024 * 1024 * 1024, "E:", nil
	})
	defer restoreFree()

	// >= 4 GiB must be refused with exact required message.
	_, err := CheckDestinationPreconditions(`E:\Downloads`, FAT32MaxFileSize, FAT32MaxFileSize)
	if !errors.Is(err, ErrFAT32FileTooLarge) {
		t.Fatalf("expected ErrFAT32FileTooLarge, got %v", err)
	}
	wantMsg := "This drive is formatted as FAT32 and cannot store files larger than 4 GB. Choose a folder on an NTFS or exFAT drive."
	if err.Error() != wantMsg {
		t.Fatalf("FAT32 error = %q, want %q", err.Error(), wantMsg)
	}

	// Smaller file on FAT32 is allowed, must NOT pre-size, and forces MaxConns=1.
	vol, err := CheckDestinationPreconditions(`E:\Downloads`, 10*1024*1024, 10*1024*1024)
	if err != nil {
		t.Fatalf("expected <4GiB on FAT32 to pass precheck, got %v", err)
	}
	tmpFile := filepath.Join(t.TempDir(), "fat32.part")
	f, err := os.OpenFile(tmpFile, os.O_CREATE|os.O_RDWR|os.O_TRUNC, 0o644)
	if err != nil {
		t.Fatalf("open: %v", err)
	}
	defer f.Close()
	forceSingle, err := PreallocatePartFile(f, vol, 10*1024*1024, false, PreallocateSparse)
	if err != nil {
		t.Fatalf("PreallocatePartFile: %v", err)
	}
	if !forceSingle {
		t.Fatal("expected forceSingleConn=true on FAT32")
	}
	fi, _ := f.Stat()
	if fi.Size() != 0 {
		t.Fatalf("expected FAT32 part file NOT to be pre-sized, got size=%d", fi.Size())
	}
}

type failingDiskWriter struct {
	err   error
	calls atomic.Int32
}

func (f *failingDiskWriter) WriteAt(_ []byte, _ int64) (int, error) {
	f.calls.Add(1)
	return 0, f.err
}
func (f *failingDiskWriter) Close() error { return nil }

func TestDownloader_DiskFullIsFatalNoRetry(t *testing.T) {
	srv := httptest.NewServer(labserver.New(labserver.Config{}))
	defer srv.Close()

	var diskErr error = syscall.ENOSPC
	if runtime.GOOS == "windows" {
		diskErr = syscall.Errno(112) // ERROR_DISK_FULL
	}
	fakeWriter := &failingDiskWriter{err: diskErr}

	dl, err := NewDownloader(DownloaderConfig{
		ID:       "diskfull-test",
		URL:      srv.URL + "/file/2/test.bin",
		FilePath: filepath.Join(t.TempDir(), "test.bin"),
		MaxConns: 2,
		PartWriterFactory: func(_ string, _ int) (PartWriteTarget, error) {
			return fakeWriter, nil
		},
		RetryBaseDelay: 5 * time.Millisecond,
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	start := time.Now()
	runErr := dl.Start(context.Background())
	elapsed := time.Since(start)
	if runErr == nil {
		t.Fatal("expected fatal disk-full error, got nil")
	}
	if !IsDiskFullError(runErr) {
		t.Fatalf("expected IsDiskFullError=true, got %v", runErr)
	}
	if calls := fakeWriter.calls.Load(); calls > 2 {
		t.Errorf("expected immediate abort without retry loop, got %d WriteAt calls", calls)
	}
	if elapsed > 3*time.Second {
		t.Errorf("disk-full failure took too long (%v); should abort immediately", elapsed)
	}
}

func TestDownloader_CancelClosesBlockedResponseBody(t *testing.T) {
	bodyEntered := make(chan struct{}, 1)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", "1048576")
		if r.Method == http.MethodHead {
			w.WriteHeader(http.StatusOK)
			return
		}
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("x"))
		if fl, ok := w.(http.Flusher); ok {
			fl.Flush()
		}
		select {
		case bodyEntered <- struct{}{}:
		default:
		}
		// Hang forever until client closes the connection.
		<-r.Context().Done()
	}))
	defer srv.Close()

	dl, err := NewDownloader(DownloaderConfig{
		ID:       "body-watcher-test",
		URL:      srv.URL + "/stuck.bin",
		FilePath: filepath.Join(t.TempDir(), "stuck.bin"),
		MaxConns: 1,
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	errCh := make(chan error, 1)
	go func() {
		errCh <- dl.Start(context.Background())
	}()

	select {
	case <-bodyEntered:
	case <-time.After(3 * time.Second):
		t.Fatal("timed out waiting for server to enter stuck body")
	}

	cancelStart := time.Now()
	dl.Cancel()
	cancelDur := time.Since(cancelStart)

	select {
	case runErr := <-errCh:
		if !errors.Is(runErr, ErrCanceled) {
			t.Fatalf("expected ErrCanceled, got %v", runErr)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("Start() did not return after Cancel() on blocked response body")
	}

	if cancelDur > 2*time.Second {
		t.Fatalf("Cancel() took %v on stuck response body, want < 2s", cancelDur)
	}
}

type slowMemWriter struct {
	mu    sync.Mutex
	delay time.Duration
	file  *os.File
}

func (s *slowMemWriter) WriteAt(p []byte, off int64) (int, error) {
	time.Sleep(s.delay)
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.file.WriteAt(p, off)
}

func (s *slowMemWriter) Close() error {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.file.Close()
}

func TestDownloader_BoundedMemoryWithSlowWriter(t *testing.T) {
	srv := httptest.NewServer(labserver.New(labserver.Config{}))
	defer srv.Close()

	budget := NewWriteMemoryBudget(4, WriteBufferSize) // 4 MiB hard cap
	var peakBuffers atomic.Int32

	stopSampler := make(chan struct{})
	go func() {
		ticker := time.NewTicker(5 * time.Millisecond)
		defer ticker.Stop()
		for {
			select {
			case <-stopSampler:
				return
			case <-ticker.C:
				cur := int32(budget.InFlightBuffers())
				for {
					prev := peakBuffers.Load()
					if cur <= prev || peakBuffers.CompareAndSwap(prev, cur) {
						break
					}
				}
			}
		}
	}()

	targetPath := filepath.Join(t.TempDir(), "bounded-6mb.bin")
	dl, err := NewDownloader(DownloaderConfig{
		ID:          "bounded-mem-test",
		URL:         srv.URL + "/file/6/bounded.bin",
		FilePath:    targetPath,
		MaxConns:    4,
		WriteBudget: budget,
		PartWriterFactory: func(partPath string, flags int) (PartWriteTarget, error) {
			f, err := os.OpenFile(partPath, flags, 0o644)
			if err != nil {
				return nil, err
			}
			return &slowMemWriter{delay: 25 * time.Millisecond, file: f}, nil
		},
	})
	if err != nil {
		t.Fatalf("NewDownloader: %v", err)
	}

	if err := dl.Start(context.Background()); err != nil {
		close(stopSampler)
		t.Fatalf("Start: %v", err)
	}
	close(stopSampler)

	if peak := peakBuffers.Load(); peak > 4 {
		t.Fatalf("peak in-flight buffers = %d, exceeded budget cap 4", peak)
	}
	if left := budget.InFlightBuffers(); left != 0 {
		t.Fatalf("leaked %d buffers after download completed", left)
	}
}

func TestMergeAndCapSegments_Under8KB(t *testing.T) {
	segs := make([]Segment, 500)
	for i := range segs {
		st := SegmentDone
		if i%17 == 0 {
			st = SegmentRunning
		}
		segs[i] = Segment{
			ID:         i,
			Start:      int64(i) * 1024 * 1024,
			End:        int64(i+1)*1024*1024 - 1,
			Downloaded: 1024 * 1024,
			State:      st,
		}
	}
	capped := MergeAndCapSegments(segs, 64)
	if len(capped) > 64 {
		t.Fatalf("len(capped) = %d, want <= 64", len(capped))
	}
	ev := ProgressEvent{
		ID:          "test-id-1234567890",
		Status:      StatusDownloading,
		TotalSize:   500 * 1024 * 1024,
		Downloaded:  450 * 1024 * 1024,
		SpeedBps:    50 * 1024 * 1024,
		ETASeconds:  10,
		Segments:    capped,
		ActiveConns: 8,
	}
	raw, err := json.Marshal(ev)
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}
	if len(raw) >= 8192 {
		t.Fatalf("ProgressEvent JSON size = %d bytes, want < 8192", len(raw))
	}
}

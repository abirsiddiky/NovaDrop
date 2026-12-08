package main

import (
	"context"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"
)

func TestInstallWatchdog_TriggersAfterTwoConsecutiveMisses(t *testing.T) {
	tmpDir := t.TempDir()
	marker := filepath.Join(tmpDir, "novadrop_ui.exe")
	if err := os.WriteFile(marker, []byte("fake-ui-marker"), 0o644); err != nil {
		t.Fatalf("create marker: %v", err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	var triggered atomic.Int32
	done := make(chan struct{})
	go func() {
		defer close(done)
		runInstallWatchdog(ctx, marker, 20*time.Millisecond, func() {
			triggered.Add(1)
		}, nil)
	}()

	// While marker exists, watchdog must NOT trigger.
	time.Sleep(75 * time.Millisecond)
	if triggered.Load() != 0 {
		t.Fatalf("watchdog triggered while marker still existed")
	}

	// Remove marker: must trigger after 2 consecutive ticks (~40 ms).
	if err := os.Remove(marker); err != nil {
		t.Fatalf("remove marker: %v", err)
	}

	select {
	case <-done:
	case <-time.After(1 * time.Second):
		t.Fatal("watchdog did not trigger graceful shutdown after marker removal")
	}

	if got := triggered.Load(); got != 1 {
		t.Fatalf("shutdown call count = %d, want 1", got)
	}
}

func TestInstallWatchdog_ResetsOnTransientMiss(t *testing.T) {
	tmpDir := t.TempDir()
	marker := filepath.Join(tmpDir, "novadrop_ui.exe")
	if err := os.WriteFile(marker, []byte("fake-ui-marker"), 0o644); err != nil {
		t.Fatalf("create marker: %v", err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	var triggered atomic.Int32
	go runInstallWatchdog(ctx, marker, 120*time.Millisecond, func() {
		triggered.Add(1)
	}, nil)

	// Remove briefly (< 2 ticks) then restore.
	if err := os.Remove(marker); err != nil {
		t.Fatalf("remove marker: %v", err)
	}
	time.Sleep(150 * time.Millisecond)
	if err := os.WriteFile(marker, []byte("restored"), 0o644); err != nil {
		t.Fatalf("restore marker: %v", err)
	}
	time.Sleep(300 * time.Millisecond)

	if triggered.Load() != 0 {
		t.Fatalf("watchdog triggered on a single transient miss")
	}
}

func TestStartInstallWatchdog_DisabledWhenDevEnvSet(t *testing.T) {
	t.Setenv("NOVADROP_DEV", "1")
	var called atomic.Int32
	startInstallWatchdog(func() {
		called.Add(1)
	})
	time.Sleep(30 * time.Millisecond)
	if called.Load() != 0 {
		t.Fatalf("startInstallWatchdog should be disabled when NOVADROP_DEV=1")
	}
}

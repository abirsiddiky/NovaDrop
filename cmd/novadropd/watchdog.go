package main

import (
	"context"
	"errors"
	"log"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"novadrop/internal/appdirs"
)

const (
	installWatchdogInterval          = 20 * time.Second
	installWatchdogConsecutiveMisses = 2
)

func installWatchdogMarkerName() string {
	if runtime.GOOS == "windows" {
		return "novadrop_ui.exe"
	}
	return "novadrop_ui"
}

var installWatchdogLogger *log.Logger

// startInstallWatchdog starts a background watchdog that triggers shutdown if
// novadrop_ui.exe next to the daemon executable disappears for two consecutive
// 20-second checks (40 seconds total). It is automatically disabled when
// NOVADROP_DEV=1 or when no novadrop_ui.exe exists next to novadropd at
// startup (dev layout).
func startInstallWatchdog(shutdown func()) {
	startInstallWatchdogWithLogger(context.Background(), installWatchdogLogger, shutdown)
}

func startInstallWatchdogWithLogger(ctx context.Context, logger *log.Logger, shutdown func()) {
	if strings.TrimSpace(os.Getenv("NOVADROP_DEV")) == "1" {
		return
	}
	if strings.TrimSpace(os.Getenv("NOVADROP_APPIMAGE")) == "1" {
		if logger != nil {
			logger.Printf("install watchdog disabled in AppImage mode")
		}
		return
	}
	exeDir, err := appdirs.ExecutableDir()
	if err != nil || strings.TrimSpace(exeDir) == "" {
		return
	}
	markerPath := filepath.Join(exeDir, installWatchdogMarkerName())
	if _, err := os.Stat(markerPath); err != nil {
		// Dev layout (novadrop_ui.exe is not next to novadropd): watchdog disabled.
		return
	}
	if logger != nil {
		logger.Printf("install watchdog enabled (marker=%s, interval=%s)", markerPath, installWatchdogInterval)
	}
	go runInstallWatchdog(ctx, markerPath, installWatchdogInterval, shutdown, logger)
}

// runInstallWatchdog polls markerPath every interval and invokes shutdown once
// markerPath is missing for installWatchdogConsecutiveMisses consecutive ticks.
func runInstallWatchdog(
	ctx context.Context,
	markerPath string,
	interval time.Duration,
	shutdown func(),
	logger *log.Logger,
) {
	if interval <= 0 {
		interval = installWatchdogInterval
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()

	misses := 0
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			_, err := os.Stat(markerPath)
			if err == nil {
				misses = 0
				continue
			}
			if errors.Is(err, os.ErrNotExist) {
				misses++
				if logger != nil {
					logger.Printf("install watchdog: marker %s missing (%d/%d)", markerPath, misses, installWatchdogConsecutiveMisses)
				}
				if misses >= installWatchdogConsecutiveMisses {
					if logger != nil {
						logger.Printf("install watchdog: marker %s missing for %d consecutive checks, triggering graceful shutdown", markerPath, misses)
					}
					if shutdown != nil {
						shutdown()
					}
					return
				}
			}
		}
	}
}

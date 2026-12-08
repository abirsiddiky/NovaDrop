// Package devdiag provides opt-in development diagnostics (pprof on a separate
// loopback port, slow write logging, per-second runtime/memory/progress stats,
// and API handler latency logging) enabled ONLY when NOVADROP_DEV=1 is set and
// DisableInRelease is not "true".
package devdiag

import (
	"context"
	"encoding/json"
	"log"
	"net"
	"net/http"
	"net/http/pprof"
	"os"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// DisableInRelease can be set to "true" via -ldflags "-X novadrop/internal/devdiag.DisableInRelease=true"
// in release builds so dev diagnostics can never be turned on in release binaries.
var DisableInRelease = "false"

var (
	enabledOnce sync.Once
	enabledVal  bool

	loggerMu sync.RWMutex
	logger   *log.Logger

	bytesWrittenSec        atomic.Int64
	lastSegments           atomic.Int64
	lastProgressEventBytes atomic.Int64
	slowWritesOver500ms    atomic.Int64
	slowWritesOver2000ms   atomic.Int64
	maxWriteDurationMs     atomic.Int64
)

// Enabled reports whether NOVADROP_DEV=1 diagnostics are active.
func Enabled() bool {
	enabledOnce.Do(func() {
		if strings.EqualFold(strings.TrimSpace(DisableInRelease), "true") {
			enabledVal = false
			return
		}
		enabledVal = strings.TrimSpace(os.Getenv("NOVADROP_DEV")) == "1"
	})
	return enabledVal
}

// SetLogger installs the logger used for diagnostic lines.
func SetLogger(l *log.Logger) {
	loggerMu.Lock()
	logger = l
	loggerMu.Unlock()
}

func logf(format string, args ...any) {
	loggerMu.RLock()
	l := logger
	loggerMu.RUnlock()
	if l != nil {
		l.Printf(format, args...)
	}
}

// StartPprof starts a dedicated loopback-only pprof HTTP server on 127.0.0.1:0
// and returns the bound address. It shuts down cleanly when ctx is cancelled.
func StartPprof(ctx context.Context) (string, error) {
	if !Enabled() {
		return "", nil
	}
	mux := http.NewServeMux()
	mux.HandleFunc("/debug/pprof/", pprof.Index)
	mux.HandleFunc("/debug/pprof/cmdline", pprof.Cmdline)
	mux.HandleFunc("/debug/pprof/profile", pprof.Profile)
	mux.HandleFunc("/debug/pprof/symbol", pprof.Symbol)
	mux.HandleFunc("/debug/pprof/trace", pprof.Trace)

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return "", err
	}
	srv := &http.Server{
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}
	go func() {
		<-ctx.Done()
		shutCtx, cancel := context.WithTimeout(context.Background(), time.Second)
		defer cancel()
		_ = srv.Shutdown(shutCtx)
	}()
	go func() {
		_ = srv.Serve(ln)
	}()

	addr := ln.Addr().String()
	logf("devdiag: pprof listening on http://%s/debug/pprof/", addr)
	return addr, nil
}

// StartStatsLoop logs per-second runtime and download write diagnostics until
// ctx is cancelled.
func StartStatsLoop(ctx context.Context) {
	if !Enabled() {
		return
	}
	go func() {
		ticker := time.NewTicker(time.Second)
		defer ticker.Stop()
		var ms runtime.MemStats
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				written := bytesWrittenSec.Swap(0)
				runtime.ReadMemStats(&ms)
				logf(
					"devdiag: stats bytes_written=%d goroutines=%d heap_alloc_bytes=%d heap_mb=%.2f segments=%d progress_event_bytes=%d slow_writes_500ms=%d slow_writes_2000ms=%d max_write_ms=%d",
					written,
					runtime.NumGoroutine(),
					ms.HeapAlloc,
					float64(ms.HeapAlloc)/(1024*1024),
					lastSegments.Load(),
					lastProgressEventBytes.Load(),
					slowWritesOver500ms.Load(),
					slowWritesOver2000ms.Load(),
					maxWriteDurationMs.Load(),
				)
			}
		}
	}()
}

// RecordWrite tracks a single .part file WriteAt operation and logs any write
// slower than 500 ms.
func RecordWrite(downloadID string, offset, size int64, dur time.Duration) {
	if !Enabled() {
		return
	}
	if size > 0 {
		bytesWrittenSec.Add(size)
	}
	ms := dur.Milliseconds()
	for {
		prev := maxWriteDurationMs.Load()
		if ms <= prev || maxWriteDurationMs.CompareAndSwap(prev, ms) {
			break
		}
	}
	if dur > 500*time.Millisecond {
		slowWritesOver500ms.Add(1)
		if dur > 2*time.Second {
			slowWritesOver2000ms.Add(1)
		}
		logf("devdiag: slow_write id=%s offset=%d size=%d duration_ms=%d", downloadID, offset, size, ms)
	}
}

// RecordProgressEvent records the segment count and JSON byte size of the last
// emitted ProgressEvent.
func RecordProgressEvent(segments int, ev any) {
	if !Enabled() {
		return
	}
	lastSegments.Store(int64(segments))
	if raw, err := json.Marshal(ev); err == nil {
		lastProgressEventBytes.Store(int64(len(raw)))
	}
}

// RecordAPILatency logs the duration of a tracked API handler (such as POST
// /pause or POST /cancel).
func RecordAPILatency(method, path string, status int, dur time.Duration) {
	if !Enabled() {
		return
	}
	logf("devdiag: api_latency method=%s path=%s status=%d duration_ms=%d", method, path, status, dur.Milliseconds())
}

// Package trace provides opt-in, multi-process JSONL timeline tracing
// controlled by NOVADROP_TRACE=1 (or the hidden diagnostics toggle).
// It never logs URLs with query strings, cookies, or auth tokens.
package trace

import (
	"context"
	"crypto/tls"
	"encoding/json"
	"net/http/httptrace"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"novadrop/internal/appdirs"
	"novadrop/internal/redact"
)

var (
	runtimeEnabled atomic.Bool
	pathOnce       sync.Once
	cachedLogPath  string
	cachedFlagPath string
)

type lineRecord struct {
	TsMs  int64          `json:"tsMs"`
	ID    string         `json:"id"`
	Stage string         `json:"stage"`
	Proc  string         `json:"proc"`
	Extra map[string]any `json:"extra,omitempty"`
}

func resolvePaths() (string, string) {
	pathOnce.Do(func() {
		logsDir, err := appdirs.LogsDir()
		if err != nil || strings.TrimSpace(logsDir) == "" {
			logsDir = filepath.Join(os.TempDir(), "novadrop-logs")
		}
		cfgDir, cfgErr := appdirs.ConfigDir()
		if cfgErr != nil || strings.TrimSpace(cfgDir) == "" {
			cfgDir = os.TempDir()
		}
		cachedLogPath = filepath.Join(logsDir, "timeline.log")
		cachedFlagPath = filepath.Join(cfgDir, "trace.enabled")
	})
	return cachedLogPath, cachedFlagPath
}

// SetEnabled enables or disables runtime timeline tracing (used by the hidden
// diagnostics switch). It also writes/removes trace.enabled so child processes
// and nmhost pick up the setting without needing an environment restart.
func SetEnabled(on bool) {
	runtimeEnabled.Store(on)
	_, flagPath := resolvePaths()
	if on {
		_ = os.MkdirAll(filepath.Dir(flagPath), 0o755)
		_ = os.WriteFile(flagPath, []byte("1\n"), 0o600)
	} else {
		_ = os.Remove(flagPath)
	}
}

// Enabled reports whether NOVADROP_TRACE=1 or the diagnostics toggle is active.
func Enabled() bool {
	if runtimeEnabled.Load() {
		return true
	}
	if strings.TrimSpace(os.Getenv("NOVADROP_TRACE")) == "1" {
		return true
	}
	_, flagPath := resolvePaths()
	if _, err := os.Stat(flagPath); err == nil {
		return true
	}
	return false
}

// LogPath returns the path to timeline.log.
func LogPath() string {
	p, _ := resolvePaths()
	return p
}

// SafeHost extracts only scheme+host (never query strings, paths with tokens,
// or credentials) for safe diagnostic logging.
func SafeHost(rawURL string) string {
	u, err := url.Parse(strings.TrimSpace(rawURL))
	if err != nil || u.Host == "" {
		return ""
	}
	return u.Host
}

// Log appends one JSON line with the current Unix millisecond timestamp.
func Log(proc, id, stage string, extra map[string]any) {
	LogAt(time.Now().UnixMilli(), proc, id, stage, extra)
}

// LogAt appends one JSON line with an explicit Unix millisecond timestamp.
func LogAt(tsMs int64, proc, id, stage string, extra map[string]any) {
	if !Enabled() {
		return
	}
	var safeExtra map[string]any
	if len(extra) > 0 {
		safeExtra = make(map[string]any, len(extra))
		for k, v := range extra {
			if s, ok := v.(string); ok {
				safeExtra[k] = redact.Text(s)
			} else {
				safeExtra[k] = v
			}
		}
	}
	rec := lineRecord{
		TsMs:  tsMs,
		ID:    id,
		Stage: stage,
		Proc:  proc,
		Extra: safeExtra,
	}
	raw, err := json.Marshal(rec)
	if err != nil {
		return
	}
	raw = append(raw, '\n')

	logPath, _ := resolvePaths()
	_ = os.MkdirAll(filepath.Dir(logPath), 0o755)
	f, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600)
	if err != nil {
		return
	}
	_, _ = f.Write(raw)
	_ = f.Close()
}

// WithHTTPTrace attaches a net/http/httptrace.ClientTrace to ctx when tracing
// is enabled, logging dns_start, dns_done, connect_start, connect_done,
// tls_start, tls_done, and first_byte.
func WithHTTPTrace(ctx context.Context, proc, id string) context.Context {
	if !Enabled() {
		return ctx
	}
	var (
		firstByteOnce sync.Once
	)
	ct := &httptrace.ClientTrace{
		DNSStart: func(info httptrace.DNSStartInfo) {
			Log(proc, id, "dns_start", map[string]any{"host": info.Host})
		},
		DNSDone: func(info httptrace.DNSDoneInfo) {
			extra := map[string]any{"addrs": len(info.Addrs)}
			if info.Err != nil {
				extra["err"] = info.Err.Error()
			}
			Log(proc, id, "dns_done", extra)
		},
		ConnectStart: func(network, _ string) {
			Log(proc, id, "connect_start", map[string]any{"net": network})
		},
		ConnectDone: func(network, _ string, err error) {
			extra := map[string]any{"net": network}
			if err != nil {
				extra["err"] = err.Error()
			}
			Log(proc, id, "connect_done", extra)
		},
		TLSHandshakeStart: func() {
			Log(proc, id, "tls_start", nil)
		},
		TLSHandshakeDone: func(_ tls.ConnectionState, err error) {
			var extra map[string]any
			if err != nil {
				extra = map[string]any{"err": err.Error()}
			}
			Log(proc, id, "tls_done", extra)
		},
		GotFirstResponseByte: func() {
			firstByteOnce.Do(func() {
				Log(proc, id, "first_byte", nil)
			})
		},
	}
	return httptrace.WithClientTrace(ctx, ct)
}

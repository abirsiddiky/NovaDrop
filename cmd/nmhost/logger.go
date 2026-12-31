package main

import (
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"

	"novadrop/internal/appdirs"
	"novadrop/internal/redact"
)

const nmhostLogMaxBytes = 2 * 1024 * 1024

type nmhostLogger struct {
	mu      sync.Mutex
	logPath string
}

func newNMHostLogger(dataDirOverride string) *nmhostLogger {
	dir := dataDirOverride
	if dir == "" {
		if resolved, err := appdirs.DataDir(); err == nil {
			dir = resolved
		}
	}
	if dir == "" {
		return &nmhostLogger{}
	}
	return &nmhostLogger{
		logPath: filepath.Join(dir, "logs", "nmhost.log"),
	}
}

// LogRoute writes one structured line per native-messaging request with
// message type, daemon route, HTTP status, duration, and exact error string.
// It NEVER logs cookies or authentication tokens.
func (l *nmhostLogger) LogRoute(msgType, route string, status int, dur time.Duration, errMsg string) {
	if l == nil || l.logPath == "" {
		return
	}
	l.mu.Lock()
	defer l.mu.Unlock()

	if err := os.MkdirAll(filepath.Dir(l.logPath), 0o755); err != nil {
		return
	}
	if fi, err := os.Stat(l.logPath); err == nil && fi.Size() >= nmhostLogMaxBytes {
		_ = os.Remove(l.logPath + ".1")
		_ = os.Rename(l.logPath, l.logPath+".1")
	}
	f, err := os.OpenFile(l.logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600)
	if err != nil {
		return
	}
	defer f.Close()

	ts := time.Now().UTC().Format(time.RFC3339Nano)
	if errMsg == "" {
		errMsg = "-"
	} else {
		errMsg = redact.Text(errMsg)
	}
	_, _ = fmt.Fprintf(
		f,
		"%s type=%s route=%s status=%d duration_ms=%d err=%q\n",
		ts,
		msgType,
		route,
		status,
		dur.Milliseconds(),
		errMsg,
	)
}

package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"novadrop/internal/appdirs"
)

var (
	errDaemonUnreachable = errors.New("daemon_unreachable")
	errRequestTimeout    = errors.New("request_timeout")
)

type daemonInfo struct {
	Port  int    `json:"port"`
	Token string `json:"token"`
	PID   int    `json:"pid"`
}

type daemonBridge struct {
	dataDirOverride string
	baseURL         string
	token           string
	http            *http.Client
	spawnAttempted  bool
	logger          *nmhostLogger
}

func newDaemonBridge(dataDirOverride string) *daemonBridge {
	transport := &http.Transport{
		DialContext:           (&net.Dialer{Timeout: 400 * time.Millisecond}).DialContext,
		ResponseHeaderTimeout: 800 * time.Millisecond,
	}
	return &daemonBridge{
		dataDirOverride: dataDirOverride,
		http:            &http.Client{Transport: transport, Timeout: 800 * time.Millisecond},
		logger:          newNMHostLogger(dataDirOverride),
	}
}

func (b *daemonBridge) ensureConnected() error {
	if b.baseURL != "" && b.token != "" {
		if b.checkHealth() {
			return nil
		}
		b.baseURL = ""
		b.token = ""
	}

	infoPath, err := b.daemonInfoPath()
	if err != nil {
		return errDaemonUnreachable
	}

	if b.loadAndVerify(infoPath) {
		return nil
	}

	// Try starting novadropd once and wait briefly (< 900 ms total if unavailable).
	if !b.spawnAttempted {
		b.spawnAttempted = true
		if err := b.startDaemonOnce(); err == nil {
			deadline := time.Now().Add(850 * time.Millisecond)
			for time.Now().Before(deadline) {
				time.Sleep(100 * time.Millisecond)
				if b.loadAndVerify(infoPath) {
					return nil
				}
			}
		}
	}

	return errDaemonUnreachable
}

func (b *daemonBridge) daemonInfoPath() (string, error) {
	if b.dataDirOverride != "" {
		return filepath.Join(b.dataDirOverride, "daemon.json"), nil
	}
	dir, err := appdirs.DataDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "daemon.json"), nil
}

func (b *daemonBridge) loadAndVerify(infoPath string) bool {
	raw, err := os.ReadFile(infoPath)
	if err != nil {
		return false
	}
	var info daemonInfo
	if err := json.Unmarshal(raw, &info); err != nil {
		return false
	}
	if info.Port <= 0 || strings.TrimSpace(info.Token) == "" {
		return false
	}
	b.baseURL = fmt.Sprintf("http://127.0.0.1:%d", info.Port)
	b.token = info.Token
	if b.checkHealth() {
		return true
	}
	b.baseURL = ""
	b.token = ""
	return false
}

func (b *daemonBridge) checkHealth() bool {
	status, raw, err := b.rawRequestWithTimeout(http.MethodGet, "/api/v1/health", nil, 700*time.Millisecond)
	if err != nil || status != http.StatusOK {
		return false
	}
	var res struct {
		OK bool `json:"ok"`
	}
	return json.Unmarshal(raw, &res) == nil && res.OK
}

func (b *daemonBridge) startDaemonOnce() error {
	name := "novadropd"
	if runtime.GOOS == "windows" {
		name += ".exe"
	}

	var binPath string
	if exeDir, err := appdirs.ExecutableDir(); err == nil {
		candidate := filepath.Join(exeDir, name)
		if _, err := os.Stat(candidate); err == nil {
			binPath = candidate
		}
	}
	if binPath == "" {
		found, err := exec.LookPath(name)
		if err != nil {
			return err
		}
		binPath = found
	}

	var args []string
	if b.dataDirOverride != "" {
		args = append(args, "--data-dir", b.dataDirOverride)
	}
	cmd := exec.Command(binPath, args...)
	return cmd.Start()
}

func (b *daemonBridge) doJSON(method, path string, body any) (int, map[string]any, error) {
	return b.doJSONWithTimeout(method, path, body, 10*time.Second)
}

func (b *daemonBridge) doJSONWithTimeout(method, path string, body any, timeout time.Duration) (int, map[string]any, error) {
	if err := b.ensureConnected(); err != nil {
		return 0, nil, err
	}
	status, raw, err := b.rawRequestWithTimeout(method, path, body, timeout)
	if err != nil {
		if isTimeoutErr(err) {
			return 0, nil, fmt.Errorf("%w: %v", errRequestTimeout, err)
		}
		b.baseURL = ""
		b.token = ""
		return 0, nil, fmt.Errorf("%w: %v", errDaemonUnreachable, err)
	}
	var out map[string]any
	if len(raw) > 0 {
		_ = json.Unmarshal(raw, &out)
	}
	return status, out, nil
}

func isTimeoutErr(err error) bool {
	if errors.Is(err, context.DeadlineExceeded) {
		return true
	}
	var netErr net.Error
	return errors.As(err, &netErr) && netErr.Timeout()
}

func (b *daemonBridge) rawRequest(method, path string, body any) (int, []byte, error) {
	return b.rawRequestWithTimeout(method, path, body, 10*time.Second)
}

func (b *daemonBridge) rawRequestWithTimeout(method, path string, body any, timeout time.Duration) (int, []byte, error) {
	var r io.Reader
	if body != nil {
		encoded, err := json.Marshal(body)
		if err != nil {
			return 0, nil, err
		}
		r = bytes.NewReader(encoded)
	}
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, method, b.baseURL+path, r)
	if err != nil {
		return 0, nil, err
	}
	req.Header.Set("X-Auth-Token", b.token)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}

	client := b.http
	if timeout > client.Timeout {
		client = &http.Client{Timeout: timeout}
	}
	resp, err := client.Do(req)
	if err != nil {
		return 0, nil, err
	}
	defer resp.Body.Close()

	raw, err := io.ReadAll(io.LimitReader(resp.Body, MaxNativeMessageBytes))
	return resp.StatusCode, raw, err
}

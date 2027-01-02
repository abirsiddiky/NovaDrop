//go:build linux

package appdirs

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

func TestLinuxXDGPaths_SetAndUnset(t *testing.T) {
	origExe := exeDirFunc
	defer func() { exeDirFunc = origExe }()
	exeDir := t.TempDir()
	exeDirFunc = func() (string, error) { return exeDir, nil }

	fakeHome := t.TempDir()
	t.Setenv("HOME", fakeHome)

	// 1. All XDG variables explicitly set.
	xdgCfg := filepath.Join(fakeHome, "mycfg")
	xdgData := filepath.Join(fakeHome, "mydata")
	xdgState := filepath.Join(fakeHome, "mystate")
	xdgRun := filepath.Join(fakeHome, "myrun")
	t.Setenv("XDG_CONFIG_HOME", xdgCfg)
	t.Setenv("XDG_DATA_HOME", xdgData)
	t.Setenv("XDG_STATE_HOME", xdgState)
	t.Setenv("XDG_RUNTIME_DIR", xdgRun)

	if err := os.MkdirAll(xdgCfg, 0o755); err != nil {
		t.Fatal(err)
	}
	customDL := filepath.Join(fakeHome, "CustomDownloads")
	if err := os.WriteFile(
		filepath.Join(xdgCfg, "user-dirs.dirs"),
		[]byte("XDG_DOWNLOAD_DIR=\"$HOME/CustomDownloads\"\n"),
		0o644,
	); err != nil {
		t.Fatal(err)
	}

	p, err := ResolvePaths()
	if err != nil {
		t.Fatalf("ResolvePaths: %v", err)
	}
	if p.Portable {
		t.Errorf("expected Portable=false")
	}
	if p.ConfigDir != filepath.Join(xdgCfg, "NovaDrop") {
		t.Errorf("ConfigDir = %q, want %q", p.ConfigDir, filepath.Join(xdgCfg, "NovaDrop"))
	}
	if p.DataDir != filepath.Join(xdgData, "NovaDrop") {
		t.Errorf("DataDir = %q, want %q", p.DataDir, filepath.Join(xdgData, "NovaDrop"))
	}
	if p.LogsDir != filepath.Join(xdgState, "NovaDrop", "logs") {
		t.Errorf("LogsDir = %q, want %q", p.LogsDir, filepath.Join(xdgState, "NovaDrop", "logs"))
	}
	if p.RuntimeDir != filepath.Join(xdgRun, "novadrop") {
		t.Errorf("RuntimeDir = %q, want %q", p.RuntimeDir, filepath.Join(xdgRun, "novadrop"))
	}
	if p.DownloadsRoot != filepath.Join(customDL, "NovaDrop") {
		t.Errorf("DownloadsRoot = %q, want %q", p.DownloadsRoot, filepath.Join(customDL, "NovaDrop"))
	}

	// Verify RuntimeDir creates with 0700.
	rt, err := RuntimeDir()
	if err != nil {
		t.Fatalf("RuntimeDir: %v", err)
	}
	fi, err := os.Lstat(rt)
	if err != nil {
		t.Fatalf("Lstat runtime dir: %v", err)
	}
	if fi.Mode().Perm() != 0o700 {
		t.Errorf("RuntimeDir perms = %o, want 0700", fi.Mode().Perm())
	}

	// 2. All XDG variables unset -> defaults + /tmp/novadrop-<uid> fallback.
	t.Setenv("XDG_CONFIG_HOME", "")
	t.Setenv("XDG_DATA_HOME", "")
	t.Setenv("XDG_STATE_HOME", "")
	t.Setenv("XDG_RUNTIME_DIR", "")

	p2, err := ResolvePaths()
	if err != nil {
		t.Fatalf("ResolvePaths unset: %v", err)
	}
	if p2.ConfigDir != filepath.Join(fakeHome, ".config", "NovaDrop") {
		t.Errorf("default ConfigDir = %q", p2.ConfigDir)
	}
	if p2.DataDir != filepath.Join(fakeHome, ".local", "share", "NovaDrop") {
		t.Errorf("default DataDir = %q", p2.DataDir)
	}
	if p2.LogsDir != filepath.Join(fakeHome, ".local", "state", "NovaDrop", "logs") {
		t.Errorf("default LogsDir = %q", p2.LogsDir)
	}
	wantFallbackRT := fmt.Sprintf("/tmp/novadrop-%d", os.Getuid())
	if p2.RuntimeDir != wantFallbackRT {
		t.Errorf("fallback RuntimeDir = %q, want %q", p2.RuntimeDir, wantFallbackRT)
	}
}

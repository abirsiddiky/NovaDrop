//go:build linux

package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
)

func configureDetachedDaemonCmd(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	cmd.Stdin = nil
	cmd.Stdout = nil
	cmd.Stderr = nil
}

func platformPurgeTargets() []string {
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		return nil
	}
	cfg := strings.TrimSpace(os.Getenv("XDG_CONFIG_HOME"))
	if cfg == "" || !filepath.IsAbs(cfg) {
		cfg = filepath.Join(home, ".config")
	}
	const hostFile = "com.novadrop.host.json"
	return []string{
		filepath.Join(cfg, "autostart", "io.github.abirsiddiky.NovaDrop.desktop"),
		filepath.Join(cfg, "google-chrome", "NativeMessagingHosts", hostFile),
		filepath.Join(cfg, "chromium", "NativeMessagingHosts", hostFile),
		filepath.Join(cfg, "BraveSoftware", "Brave-Browser", "NativeMessagingHosts", hostFile),
		filepath.Join(cfg, "microsoft-edge", "NativeMessagingHosts", hostFile),
		filepath.Join(cfg, "vivaldi", "NativeMessagingHosts", hostFile),
		filepath.Join(home, ".mozilla", "native-messaging-hosts", hostFile),
		fmt.Sprintf("/tmp/novadrop-%d", os.Getuid()),
	}
}

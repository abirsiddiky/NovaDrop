//go:build linux

package appdirs

import (
	"bufio"
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
)

func linuxHomeDir() (string, error) {
	if h := strings.TrimSpace(os.Getenv("HOME")); h != "" && filepath.IsAbs(h) {
		return filepath.Clean(h), nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("resolve user home dir: %w", err)
	}
	return home, nil
}

func xdgBaseDir(envKey string, defaultRelParts ...string) (string, error) {
	if val := strings.TrimSpace(os.Getenv(envKey)); val != "" && filepath.IsAbs(val) {
		return filepath.Clean(val), nil
	}
	home, err := linuxHomeDir()
	if err != nil {
		return "", err
	}
	parts := append([]string{home}, defaultRelParts...)
	return filepath.Join(parts...), nil
}

func osConfigDir() (string, error) {
	base, err := xdgBaseDir("XDG_CONFIG_HOME", ".config")
	if err != nil {
		return "", err
	}
	return filepath.Join(base, appFolderName), nil
}

func osDataDir() (string, error) {
	base, err := xdgBaseDir("XDG_DATA_HOME", ".local", "share")
	if err != nil {
		return "", err
	}
	return filepath.Join(base, appFolderName), nil
}

func osLogsDir() (string, error) {
	base, err := xdgBaseDir("XDG_STATE_HOME", ".local", "state")
	if err != nil {
		return "", err
	}
	return filepath.Join(base, appFolderName, "logs"), nil
}

func osRuntimeDir() (string, error) {
	if val := strings.TrimSpace(os.Getenv("XDG_RUNTIME_DIR")); val != "" && filepath.IsAbs(val) {
		return filepath.Join(filepath.Clean(val), "novadrop"), nil
	}
	return fmt.Sprintf("/tmp/novadrop-%d", os.Getuid()), nil
}

func ensureRuntimeDir(dir string, portable bool) error {
	if portable {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return fmt.Errorf("create runtime dir: %w", err)
		}
		return nil
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return fmt.Errorf("create runtime dir: %w", err)
	}
	fi, err := os.Lstat(dir)
	if err != nil {
		return fmt.Errorf("stat runtime dir: %w", err)
	}
	if fi.Mode()&os.ModeSymlink != 0 || !fi.IsDir() {
		return fmt.Errorf("unsafe runtime dir %s: not a real directory", dir)
	}
	if st, ok := fi.Sys().(*syscall.Stat_t); ok {
		uid := uint32(os.Getuid())
		if st.Uid != uid {
			return fmt.Errorf("unsafe runtime dir %s: owned by uid %d, expected %d", dir, st.Uid, uid)
		}
	}
	if err := os.Chmod(dir, 0o700); err != nil {
		return fmt.Errorf("chmod runtime dir: %w", err)
	}
	return nil
}

func osDownloadsDir() (string, error) {
	home, err := linuxHomeDir()
	if err != nil {
		return "", err
	}

	// 1. Parse XDG_DOWNLOAD_DIR from $XDG_CONFIG_HOME/user-dirs.dirs (default ~/.config/user-dirs.dirs).
	cfgBase, cfgErr := xdgBaseDir("XDG_CONFIG_HOME", ".config")
	if cfgErr == nil {
		if dir := parseUserDirsDownload(filepath.Join(cfgBase, "user-dirs.dirs"), home); dir != "" {
			return dir, nil
		}
	}

	// 2. Fallback to `xdg-user-dir DOWNLOAD`.
	if bin, lookErr := exec.LookPath("xdg-user-dir"); lookErr == nil && bin != "" {
		out, runErr := exec.Command(bin, "DOWNLOAD").Output()
		if runErr == nil {
			cand := strings.TrimSpace(string(bytes.TrimSpace(out)))
			if cand != "" && filepath.IsAbs(cand) {
				return filepath.Clean(cand), nil
			}
		}
	}

	// 3. Final fallback: ~/Downloads.
	return filepath.Join(home, "Downloads"), nil
}

func parseUserDirsDownload(userDirsFile, home string) string {
	f, err := os.Open(userDirsFile)
	if err != nil {
		return ""
	}
	defer f.Close()

	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if !strings.HasPrefix(line, "XDG_DOWNLOAD_DIR=") {
			continue
		}
		val := strings.TrimSpace(strings.TrimPrefix(line, "XDG_DOWNLOAD_DIR="))
		if len(val) >= 2 && val[0] == '"' && val[len(val)-1] == '"' {
			val = val[1 : len(val)-1]
		}
		val = strings.ReplaceAll(val, `\"`, `"`)
		val = strings.ReplaceAll(val, `\$`, `$`)
		val = strings.ReplaceAll(val, `\\`, `\`)
		if val == "$HOME" || val == "${HOME}" {
			val = home
		} else if strings.HasPrefix(val, "$HOME/") {
			val = filepath.Join(home, strings.TrimPrefix(val, "$HOME/"))
		} else if strings.HasPrefix(val, "${HOME}/") {
			val = filepath.Join(home, strings.TrimPrefix(val, "${HOME}/"))
		}
		val = strings.TrimSpace(val)
		if val != "" && filepath.IsAbs(val) {
			return filepath.Clean(val)
		}
	}
	return ""
}

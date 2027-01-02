//go:build linux

package main

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

type linuxBrowserManifestTarget struct {
	Browser     string
	Family      string // "chromium" | "firefox"
	UserPath    string
	SystemPaths []string
}

func linuxConfigHome() (string, string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", "", fmt.Errorf("resolve home directory: %w", err)
	}
	cfg := strings.TrimSpace(os.Getenv("XDG_CONFIG_HOME"))
	if cfg == "" || !filepath.IsAbs(cfg) {
		cfg = filepath.Join(home, ".config")
	}
	return home, cfg, nil
}

func linuxManifestTargets() ([]linuxBrowserManifestTarget, error) {
	home, cfg, err := linuxConfigHome()
	if err != nil {
		return nil, err
	}
	fileName := HostName + ".json"
	return []linuxBrowserManifestTarget{
		{
			Browser:  "chrome",
			Family:   "chromium",
			UserPath: filepath.Join(cfg, "google-chrome", "NativeMessagingHosts", fileName),
			SystemPaths: []string{
				filepath.Join("/etc/opt/chrome/native-messaging-hosts", fileName),
			},
		},
		{
			Browser:  "chromium",
			Family:   "chromium",
			UserPath: filepath.Join(cfg, "chromium", "NativeMessagingHosts", fileName),
			SystemPaths: []string{
				filepath.Join("/etc/chromium/native-messaging-hosts", fileName),
			},
		},
		{
			Browser:  "brave",
			Family:   "chromium",
			UserPath: filepath.Join(cfg, "BraveSoftware", "Brave-Browser", "NativeMessagingHosts", fileName),
			SystemPaths: []string{
				filepath.Join("/etc/opt/chrome/native-messaging-hosts", fileName),
				filepath.Join("/etc/chromium/native-messaging-hosts", fileName),
			},
		},
		{
			Browser:  "edge",
			Family:   "chromium",
			UserPath: filepath.Join(cfg, "microsoft-edge", "NativeMessagingHosts", fileName),
			SystemPaths: []string{
				filepath.Join("/etc/opt/edge/native-messaging-hosts", fileName),
			},
		},
		{
			Browser:  "vivaldi",
			Family:   "chromium",
			UserPath: filepath.Join(cfg, "vivaldi", "NativeMessagingHosts", fileName),
			SystemPaths: []string{
				filepath.Join("/etc/opt/chrome/native-messaging-hosts", fileName),
			},
		},
		{
			Browser:  "firefox",
			Family:   "firefox",
			UserPath: filepath.Join(home, ".mozilla", "native-messaging-hosts", fileName),
			SystemPaths: []string{
				filepath.Join("/usr/lib/mozilla/native-messaging-hosts", fileName),
				filepath.Join("/usr/lib64/mozilla/native-messaging-hosts", fileName),
			},
		},
	}, nil
}

func registerHost(extensionID, _ string) error {
	exePath, err := os.Executable()
	if err != nil {
		return fmt.Errorf("resolve nmhost path: %w", err)
	}
	exePath, _ = filepath.Abs(exePath)

	targets, err := linuxManifestTargets()
	if err != nil {
		return err
	}

	chromiumManifest := map[string]any{
		"name":            HostName,
		"description":     "NovaDrop Native Messaging Host",
		"path":            exePath,
		"type":            "stdio",
		"allowed_origins": []string{fmt.Sprintf("chrome-extension://%s/", extensionID)},
	}
	firefoxManifest := map[string]any{
		"name":               HostName,
		"description":        "NovaDrop Native Messaging Host",
		"path":               exePath,
		"type":               "stdio",
		"allowed_extensions": []string{FirefoxExtensionID},
	}

	chromiumBytes, err := json.MarshalIndent(chromiumManifest, "", "  ")
	if err != nil {
		return err
	}
	chromiumBytes = append(chromiumBytes, '\n')
	firefoxBytes, err := json.MarshalIndent(firefoxManifest, "", "  ")
	if err != nil {
		return err
	}
	firefoxBytes = append(firefoxBytes, '\n')

	for _, t := range targets {
		if err := os.MkdirAll(filepath.Dir(t.UserPath), 0o755); err != nil {
			return fmt.Errorf("create manifest dir for %s: %w", t.Browser, err)
		}
		payload := chromiumBytes
		if t.Family == "firefox" {
			payload = firefoxBytes
		}
		if err := os.WriteFile(t.UserPath, payload, 0o644); err != nil {
			return fmt.Errorf("write manifest for %s: %w", t.Browser, err)
		}
	}

	fmt.Printf("Registered NovaDrop native messaging host (%s) -> %s\n", HostName, exePath)
	for _, t := range targets {
		fmt.Printf("  %-8s %s\n", t.Browser+":", t.UserPath)
	}
	return nil
}

func unregisterHost(_ string) error {
	targets, err := linuxManifestTargets()
	if err != nil {
		return err
	}
	for _, t := range targets {
		if err := os.Remove(t.UserPath); err != nil && !os.IsNotExist(err) {
			return fmt.Errorf("remove manifest %s: %w", t.UserPath, err)
		}
	}
	fmt.Printf("Unregistered NovaDrop per-user native messaging manifests (%s)\n", HostName)
	return nil
}

type nmhostStatusEntry struct {
	Browser      string `json:"browser"`
	Registered   bool   `json:"registered"`
	Scope        string `json:"scope,omitempty"` // "user" | "system"
	ManifestPath string `json:"manifestPath,omitempty"`
	HostPath     string `json:"hostPath,omitempty"`
	HostExists   bool   `json:"hostExists"`
}

type nmhostStatusReport struct {
	HostName         string              `json:"hostName"`
	OK               bool                `json:"ok"`
	Browsers         []nmhostStatusEntry `json:"browsers"`
	SandboxedWarning []string            `json:"sandboxedBrowsers,omitempty"`
}

func inspectLinuxManifestStatus(t linuxBrowserManifestTarget) nmhostStatusEntry {
	check := func(scope, path string) (nmhostStatusEntry, bool) {
		raw, err := os.ReadFile(path)
		if err != nil {
			return nmhostStatusEntry{}, false
		}
		var m struct {
			Path string `json:"path"`
		}
		if json.Unmarshal(raw, &m) != nil {
			return nmhostStatusEntry{Browser: t.Browser, Scope: scope, ManifestPath: path}, true
		}
		hostPath := strings.TrimSpace(m.Path)
		exists := false
		if hostPath != "" {
			if fi, statErr := os.Stat(hostPath); statErr == nil && !fi.IsDir() {
				exists = true
			}
		}
		return nmhostStatusEntry{
			Browser:      t.Browser,
			Registered:   exists,
			Scope:        scope,
			ManifestPath: path,
			HostPath:     hostPath,
			HostExists:   exists,
		}, true
	}

	if st, found := check("user", t.UserPath); found {
		return st
	}
	for _, sysPath := range t.SystemPaths {
		if st, found := check("system", sysPath); found {
			return st
		}
	}
	return nmhostStatusEntry{Browser: t.Browser}
}

func detectSandboxedLinuxBrowsers() []string {
	var found []string
	// Snap browsers
	snapCandidates := map[string]string{
		"chromium": "/snap/bin/chromium",
		"firefox":  "/snap/bin/firefox",
		"brave":    "/snap/bin/brave",
		"opera":    "/snap/bin/opera",
		"vivaldi":  "/snap/bin/vivaldi",
	}
	for name, bin := range snapCandidates {
		if _, err := os.Stat(bin); err == nil {
			found = append(found, fmt.Sprintf("%s (Snap: %s)", name, bin))
		}
	}
	// Flatpak browsers
	if fp, err := exec.LookPath("flatpak"); err == nil && fp != "" {
		if out, runErr := exec.Command(fp, "list", "--app", "--columns=application").Output(); runErr == nil {
			flatpakApps := map[string]string{
				"com.google.Chrome":         "Google Chrome (Flatpak)",
				"org.chromium.Chromium":     "Chromium (Flatpak)",
				"com.brave.Browser":         "Brave (Flatpak)",
				"com.microsoft.Edge":        "Microsoft Edge (Flatpak)",
				"com.vivaldi.Vivaldi":       "Vivaldi (Flatpak)",
				"org.mozilla.firefox":       "Firefox (Flatpak)",
				"io.gitlab.librewolf-community": "LibreWolf (Flatpak)",
			}
			for _, line := range strings.Split(string(out), "\n") {
				appID := strings.TrimSpace(line)
				if label, ok := flatpakApps[appID]; ok {
					found = append(found, label)
				}
			}
		}
	}
	return found
}

func printHostStatus(asJSON bool) error {
	targets, err := linuxManifestTargets()
	if err != nil {
		return err
	}
	report := nmhostStatusReport{
		HostName:         HostName,
		OK:               true,
		Browsers:         make([]nmhostStatusEntry, 0, len(targets)),
		SandboxedWarning: detectSandboxedLinuxBrowsers(),
	}
	for _, t := range targets {
		st := inspectLinuxManifestStatus(t)
		report.Browsers = append(report.Browsers, st)
		if (t.Browser == "chrome" || t.Browser == "chromium" || t.Browser == "firefox") && !st.Registered {
			report.OK = false
		}
	}

	if asJSON {
		enc := json.NewEncoder(os.Stdout)
		enc.SetIndent("", "  ")
		return enc.Encode(report)
	}

	statusStr := "OK"
	if !report.OK {
		statusStr = "INCOMPLETE"
	}
	fmt.Printf("NovaDrop native messaging host (%s): %s\n", HostName, statusStr)
	for _, b := range report.Browsers {
		if b.Registered {
			fmt.Printf("  %-8s registered (%s) -> %s [%s]\n", b.Browser+":", b.Scope, b.HostPath, b.ManifestPath)
		} else if b.ManifestPath != "" {
			fmt.Printf("  %-8s BROKEN (%s) manifest=%s host=%s (missing)\n", b.Browser+":", b.Scope, b.ManifestPath, b.HostPath)
		} else {
			fmt.Printf("  %-8s not registered\n", b.Browser+":")
		}
	}
	if len(report.SandboxedWarning) > 0 {
		fmt.Println("Note: Sandboxed browsers detected (Snap/Flatpak may block native messaging outside the sandbox):")
		for _, w := range report.SandboxedWarning {
			fmt.Printf("  - %s\n", w)
		}
	}
	return nil
}

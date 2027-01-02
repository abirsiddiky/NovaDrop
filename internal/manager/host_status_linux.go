//go:build linux

package manager

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
)

const linuxNativeHostName = "com.novadrop.host"

type linuxBrowserHostSpec struct {
	browser  string
	required bool
	paths    []string
}

func linuxBrowserHostSpecs() []linuxBrowserHostSpec {
	home, _ := os.UserHomeDir()
	cfgBase := strings.TrimSpace(os.Getenv("XDG_CONFIG_HOME"))
	if cfgBase == "" || !filepath.IsAbs(cfgBase) {
		cfgBase = filepath.Join(home, ".config")
	}
	fileName := linuxNativeHostName + ".json"

	return []linuxBrowserHostSpec{
		{
			browser:  "chrome",
			required: true,
			paths: []string{
				filepath.Join(cfgBase, "google-chrome", "NativeMessagingHosts", fileName),
				filepath.Join("/etc/opt/chrome/native-messaging-hosts", fileName),
			},
		},
		{
			browser:  "chromium",
			required: true,
			paths: []string{
				filepath.Join(cfgBase, "chromium", "NativeMessagingHosts", fileName),
				filepath.Join("/etc/chromium/native-messaging-hosts", fileName),
			},
		},
		{
			browser:  "brave",
			required: false,
			paths: []string{
				filepath.Join(cfgBase, "BraveSoftware", "Brave-Browser", "NativeMessagingHosts", fileName),
				filepath.Join("/etc/opt/chrome/native-messaging-hosts", fileName),
				filepath.Join("/etc/chromium/native-messaging-hosts", fileName),
			},
		},
		{
			browser:  "edge",
			required: false,
			paths: []string{
				filepath.Join(cfgBase, "microsoft-edge", "NativeMessagingHosts", fileName),
				filepath.Join("/etc/opt/edge/native-messaging-hosts", fileName),
			},
		},
		{
			browser:  "vivaldi",
			required: false,
			paths: []string{
				filepath.Join(cfgBase, "vivaldi", "NativeMessagingHosts", fileName),
				filepath.Join("/etc/opt/chrome/native-messaging-hosts", fileName),
			},
		},
		{
			browser:  "firefox",
			required: true,
			paths: []string{
				filepath.Join(home, ".mozilla", "native-messaging-hosts", fileName),
				filepath.Join("/usr/lib/mozilla/native-messaging-hosts", fileName),
				filepath.Join("/usr/lib64/mozilla/native-messaging-hosts", fileName),
			},
		},
	}
}

func inspectNativeHostStatus() HostStatusResponse {
	specs := linuxBrowserHostSpecs()
	statuses := make([]HostBrowserStatus, 0, len(specs))
	coreOK := true
	for _, spec := range specs {
		st := checkLinuxBrowserHostSpec(spec)
		if spec.required && !st.Registered {
			coreOK = false
		}
		statuses = append(statuses, st)
	}
	return HostStatusResponse{
		OK:       coreOK,
		Browsers: statuses,
	}
}

func checkLinuxBrowserHostSpec(spec linuxBrowserHostSpec) HostBrowserStatus {
	res := HostBrowserStatus{Browser: spec.browser}
	for _, manifestPath := range spec.paths {
		raw, err := os.ReadFile(manifestPath)
		if err != nil {
			continue
		}
		res.ManifestPath = manifestPath
		var manifest struct {
			Path string `json:"path"`
		}
		if err := json.Unmarshal(raw, &manifest); err != nil {
			continue
		}
		hostPath := strings.TrimSpace(manifest.Path)
		res.HostPath = hostPath
		if hostPath == "" {
			continue
		}
		if info, statErr := os.Stat(hostPath); statErr == nil && !info.IsDir() {
			res.HostExists = true
			res.Registered = true
			return res
		}
	}
	return res
}

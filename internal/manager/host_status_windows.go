//go:build windows

package manager

import (
	"encoding/json"
	"os"
	"strings"

	"golang.org/x/sys/windows/registry"
)

const nativeHostName = "com.novadrop.host"

type browserRegSpec struct {
	browser  string
	regPaths []string
}

var windowsNativeHostSpecs = []browserRegSpec{
	{
		browser:  "chrome",
		regPaths: []string{`Software\Google\Chrome\NativeMessagingHosts\` + nativeHostName},
	},
	{
		browser:  "edge",
		regPaths: []string{`Software\Microsoft\Edge\NativeMessagingHosts\` + nativeHostName},
	},
	{
		browser:  "brave",
		regPaths: []string{`Software\BraveSoftware\Brave-Browser\NativeMessagingHosts\` + nativeHostName},
	},
	{
		browser:  "firefox",
		regPaths: []string{`Software\Mozilla\NativeMessagingHosts\` + nativeHostName},
	},
	{
		// Opera on Windows reads Chromium's NativeMessagingHosts registry key.
		browser:  "opera",
		regPaths: []string{`Software\Google\Chrome\NativeMessagingHosts\` + nativeHostName},
	},
	{
		// Vivaldi on Windows reads Chromium's NativeMessagingHosts key (or its own).
		browser: "vivaldi",
		regPaths: []string{
			`Software\Vivaldi\NativeMessagingHosts\` + nativeHostName,
			`Software\Google\Chrome\NativeMessagingHosts\` + nativeHostName,
		},
	},
}

func inspectNativeHostStatus() HostStatusResponse {
	statuses := make([]HostBrowserStatus, 0, len(windowsNativeHostSpecs))
	allOK := true
	for _, spec := range windowsNativeHostSpecs {
		st := checkBrowserHostSpec(spec)
		if !st.Registered {
			allOK = false
		}
		statuses = append(statuses, st)
	}
	return HostStatusResponse{
		OK:       allOK,
		Browsers: statuses,
	}
}

func checkBrowserHostSpec(spec browserRegSpec) HostBrowserStatus {
	res := HostBrowserStatus{Browser: spec.browser}
	var manifestPath string

	for _, regPath := range spec.regPaths {
		if v := readRegistryDefault(registry.CURRENT_USER, regPath); v != "" {
			manifestPath = v
			break
		}
		if v := readRegistryDefault(registry.LOCAL_MACHINE, regPath); v != "" {
			manifestPath = v
			break
		}
	}

	if manifestPath == "" {
		return res
	}
	res.ManifestPath = manifestPath

	raw, err := os.ReadFile(manifestPath)
	if err != nil {
		return res
	}
	var manifest struct {
		Path string `json:"path"`
	}
	if err := json.Unmarshal(raw, &manifest); err != nil {
		return res
	}
	hostPath := strings.TrimSpace(manifest.Path)
	res.HostPath = hostPath
	if hostPath == "" {
		return res
	}
	if info, err := os.Stat(hostPath); err == nil && !info.IsDir() {
		res.HostExists = true
		res.Registered = true
	}
	return res
}

func readRegistryDefault(root registry.Key, path string) string {
	k, err := registry.OpenKey(root, path, registry.QUERY_VALUE)
	if err != nil {
		return ""
	}
	defer k.Close()
	val, _, err := k.GetStringValue("")
	if err != nil {
		return ""
	}
	return strings.TrimSpace(val)
}

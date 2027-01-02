//go:build windows

package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"

	"golang.org/x/sys/windows/registry"

	"novadrop/internal/appdirs"
)

var chromiumRegistryPaths = []string{
	`Software\Google\Chrome\NativeMessagingHosts\` + HostName,
	`Software\Microsoft\Edge\NativeMessagingHosts\` + HostName,
	`Software\BraveSoftware\Brave-Browser\NativeMessagingHosts\` + HostName,
	`Software\Vivaldi\NativeMessagingHosts\` + HostName,
}

const firefoxRegistryPath = `Software\Mozilla\NativeMessagingHosts\` + HostName

func registerHost(extensionID, dataDirOverride string) error {
	chromiumPath, firefoxPath, err := writeHostManifests(extensionID, dataDirOverride)
	if err != nil {
		return err
	}

	for _, keyPath := range chromiumRegistryPaths {
		if err := setRegistryDefault(keyPath, chromiumPath); err != nil {
			return fmt.Errorf("register chromium key %s: %w", keyPath, err)
		}
	}
	if err := setRegistryDefault(firefoxRegistryPath, firefoxPath); err != nil {
		return fmt.Errorf("register firefox key %s: %w", firefoxRegistryPath, err)
	}

	fmt.Printf("Registered NovaDrop native messaging host (%s)\n", HostName)
	fmt.Printf("  Chromium manifest: %s (ID: %s)\n", chromiumPath, extensionID)
	fmt.Printf("  Firefox manifest:  %s (ID: %s)\n", firefoxPath, FirefoxExtensionID)
	return nil
}

func unregisterHost(dataDirOverride string) error {
	for _, keyPath := range append(append([]string(nil), chromiumRegistryPaths...), firefoxRegistryPath) {
		if err := registry.DeleteKey(registry.CURRENT_USER, keyPath); err != nil && !errors.Is(err, registry.ErrNotExist) {
			return fmt.Errorf("delete registry key %s: %w", keyPath, err)
		}
	}

	nmDir, err := nmhostManifestDir(dataDirOverride)
	if err == nil {
		_ = os.Remove(filepath.Join(nmDir, HostName+".chromium.json"))
		_ = os.Remove(filepath.Join(nmDir, HostName+".firefox.json"))
	}
	fmt.Printf("Unregistered NovaDrop native messaging host (%s)\n", HostName)
	return nil
}

func setRegistryDefault(keyPath, value string) error {
	k, _, err := registry.CreateKey(registry.CURRENT_USER, keyPath, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	return k.SetStringValue("", value)
}

func nmhostManifestDir(dataDirOverride string) (string, error) {
	dataDir := dataDirOverride
	if dataDir == "" {
		var err error
		dataDir, err = appdirs.DataDir()
		if err != nil {
			return "", err
		}
	}
	dir := filepath.Join(dataDir, "nmhost")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	return dir, nil
}

func writeHostManifests(extensionID, dataDirOverride string) (string, string, error) {
	exePath, err := os.Executable()
	if err != nil {
		return "", "", fmt.Errorf("resolve nmhost path: %w", err)
	}
	exePath, _ = filepath.Abs(exePath)

	nmDir, err := nmhostManifestDir(dataDirOverride)
	if err != nil {
		return "", "", err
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

	chromiumPath := filepath.Join(nmDir, HostName+".chromium.json")
	firefoxPath := filepath.Join(nmDir, HostName+".firefox.json")

	if err := writeJSONFile(chromiumPath, chromiumManifest); err != nil {
		return "", "", err
	}
	if err := writeJSONFile(firefoxPath, firefoxManifest); err != nil {
		return "", "", err
	}
	return chromiumPath, firefoxPath, nil
}

func writeJSONFile(path string, v any) error {
	b, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, b, 0o644)
}

func printHostStatus(asJSON bool) error {
	type entry struct {
		Browser      string `json:"browser"`
		Registered   bool   `json:"registered"`
		ManifestPath string `json:"manifestPath,omitempty"`
		HostPath     string `json:"hostPath,omitempty"`
		HostExists   bool   `json:"hostExists"`
	}
	specs := []struct {
		name string
		key  string
	}{
		{"chrome", chromiumRegistryPaths[0]},
		{"edge", chromiumRegistryPaths[1]},
		{"brave", chromiumRegistryPaths[2]},
		{"vivaldi", chromiumRegistryPaths[3]},
		{"firefox", firefoxRegistryPath},
	}
	entries := make([]entry, 0, len(specs))
	allOK := true
	for _, s := range specs {
		e := entry{Browser: s.name}
		for _, root := range []registry.Key{registry.CURRENT_USER, registry.LOCAL_MACHINE} {
			k, err := registry.OpenKey(root, s.key, registry.QUERY_VALUE)
			if err != nil {
				continue
			}
			val, _, err := k.GetStringValue("")
			_ = k.Close()
			if err != nil || val == "" {
				continue
			}
			e.ManifestPath = val
			if raw, rErr := os.ReadFile(val); rErr == nil {
				var m struct {
					Path string `json:"path"`
				}
				if json.Unmarshal(raw, &m) == nil && m.Path != "" {
					e.HostPath = m.Path
					if fi, sErr := os.Stat(m.Path); sErr == nil && !fi.IsDir() {
						e.HostExists = true
						e.Registered = true
					}
				}
			}
			break
		}
		if !e.Registered {
			allOK = false
		}
		entries = append(entries, e)
	}
	if asJSON {
		enc := json.NewEncoder(os.Stdout)
		enc.SetIndent("", "  ")
		return enc.Encode(map[string]any{
			"hostName": HostName,
			"ok":       allOK,
			"browsers": entries,
		})
	}
	fmt.Printf("NovaDrop native messaging host (%s): ok=%t\n", HostName, allOK)
	for _, e := range entries {
		fmt.Printf("  %-8s registered=%t manifest=%s host=%s\n", e.Browser+":", e.Registered, e.ManifestPath, e.HostPath)
	}
	return nil
}

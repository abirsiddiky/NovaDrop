//go:build linux

package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

func TestLinuxRegisterUnregisterHost(t *testing.T) {
	fakeHome := t.TempDir()
	fakeCfg := filepath.Join(fakeHome, ".config")
	t.Setenv("HOME", fakeHome)
	t.Setenv("XDG_CONFIG_HOME", fakeCfg)

	if err := registerHost(ChromiumExtensionID, ""); err != nil {
		t.Fatalf("registerHost: %v", err)
	}

	expectedChromium := []string{
		filepath.Join(fakeCfg, "google-chrome", "NativeMessagingHosts", HostName+".json"),
		filepath.Join(fakeCfg, "chromium", "NativeMessagingHosts", HostName+".json"),
		filepath.Join(fakeCfg, "BraveSoftware", "Brave-Browser", "NativeMessagingHosts", HostName+".json"),
		filepath.Join(fakeCfg, "microsoft-edge", "NativeMessagingHosts", HostName+".json"),
		filepath.Join(fakeCfg, "vivaldi", "NativeMessagingHosts", HostName+".json"),
	}
	for _, p := range expectedChromium {
		raw, err := os.ReadFile(p)
		if err != nil {
			t.Fatalf("missing manifest %s: %v", p, err)
		}
		var m map[string]any
		if err := json.Unmarshal(raw, &m); err != nil {
			t.Fatalf("invalid json %s: %v", p, err)
		}
		if m["name"] != HostName {
			t.Errorf("%s name = %v, want %s", p, m["name"], HostName)
		}
		if origins, ok := m["allowed_origins"].([]any); !ok || len(origins) != 1 || origins[0] != "chrome-extension://"+ChromiumExtensionID+"/" {
			t.Errorf("%s allowed_origins = %v", p, m["allowed_origins"])
		}
	}

	ffPath := filepath.Join(fakeHome, ".mozilla", "native-messaging-hosts", HostName+".json")
	rawFF, err := os.ReadFile(ffPath)
	if err != nil {
		t.Fatalf("missing firefox manifest %s: %v", ffPath, err)
	}
	var mFF map[string]any
	if err := json.Unmarshal(rawFF, &mFF); err != nil {
		t.Fatalf("invalid firefox json: %v", err)
	}
	if exts, ok := mFF["allowed_extensions"].([]any); !ok || len(exts) != 1 || exts[0] != FirefoxExtensionID {
		t.Errorf("firefox allowed_extensions = %v", mFF["allowed_extensions"])
	}

	if err := unregisterHost(""); err != nil {
		t.Fatalf("unregisterHost: %v", err)
	}
	for _, p := range append(expectedChromium, ffPath) {
		if _, err := os.Stat(p); !os.IsNotExist(err) {
			t.Errorf("expected %s removed after unregister", p)
		}
	}
}

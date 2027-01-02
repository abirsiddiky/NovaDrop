//go:build !windows && !linux

package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"

	"novadrop/internal/appdirs"
)

func registerHost(extensionID, dataDirOverride string) error {
	exePath, err := os.Executable()
	if err != nil {
		return err
	}
	exePath, _ = filepath.Abs(exePath)

	dataDir := dataDirOverride
	if dataDir == "" {
		dataDir, err = appdirs.DataDir()
		if err != nil {
			return err
		}
	}
	nmDir := filepath.Join(dataDir, "nmhost")
	if err := os.MkdirAll(nmDir, 0o755); err != nil {
		return err
	}

	chromiumPath := filepath.Join(nmDir, HostName+".chromium.json")
	firefoxPath := filepath.Join(nmDir, HostName+".firefox.json")

	chromiumBytes, _ := json.MarshalIndent(map[string]any{
		"name":            HostName,
		"description":     "NovaDrop Native Messaging Host",
		"path":            exePath,
		"type":            "stdio",
		"allowed_origins": []string{fmt.Sprintf("chrome-extension://%s/", extensionID)},
	}, "", "  ")
	firefoxBytes, _ := json.MarshalIndent(map[string]any{
		"name":               HostName,
		"description":        "NovaDrop Native Messaging Host",
		"path":               exePath,
		"type":               "stdio",
		"allowed_extensions": []string{FirefoxExtensionID},
	}, "", "  ")

	if err := os.WriteFile(chromiumPath, chromiumBytes, 0o644); err != nil {
		return err
	}
	if err := os.WriteFile(firefoxPath, firefoxBytes, 0o644); err != nil {
		return err
	}
	fmt.Printf("Wrote native messaging manifests to %s\n", nmDir)
	return nil
}

func unregisterHost(dataDirOverride string) error {
	dataDir := dataDirOverride
	if dataDir == "" {
		var err error
		dataDir, err = appdirs.DataDir()
		if err != nil {
			return err
		}
	}
	nmDir := filepath.Join(dataDir, "nmhost")
	_ = os.Remove(filepath.Join(nmDir, HostName+".chromium.json"))
	_ = os.Remove(filepath.Join(nmDir, HostName+".firefox.json"))
	return nil
}

func printHostStatus(asJSON bool) error {
	if asJSON {
		fmt.Println(`{"hostName":"` + HostName + `","ok":false,"browsers":[]}`)
		return nil
	}
	fmt.Printf("NovaDrop native messaging host (%s): status inspection unsupported on this OS\n", HostName)
	return nil
}

//go:build !windows && !linux

package appdirs

import (
	"fmt"
	"os"
	"path/filepath"
)

func osConfigDir() (string, error) {
	cfgDir, err := userConfigDirFn()
	if err != nil {
		return "", fmt.Errorf("resolve user config dir: %w", err)
	}
	return filepath.Join(cfgDir, appFolderName), nil
}

func osDataDir() (string, error) {
	return osConfigDir()
}

func osLogsDir() (string, error) {
	dataDir, err := osDataDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dataDir, "logs"), nil
}

func osRuntimeDir() (string, error) {
	return osDataDir()
}

func ensureRuntimeDir(dir string, _ bool) error {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return fmt.Errorf("create runtime dir: %w", err)
	}
	return nil
}

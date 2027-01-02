//go:build !windows && !linux

package appdirs

import (
	"fmt"
	"os"
	"path/filepath"
)

func osDownloadsDir() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("resolve user home dir: %w", err)
	}
	return filepath.Join(home, "Downloads"), nil
}

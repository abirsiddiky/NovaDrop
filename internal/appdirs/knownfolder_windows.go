//go:build windows

package appdirs

import (
	"fmt"
	"os"
	"path/filepath"

	"golang.org/x/sys/windows"
)

func osDownloadsDir() (string, error) {
	path, err := windows.KnownFolderPath(windows.FOLDERID_Downloads, 0)
	if err == nil && path != "" {
		return path, nil
	}
	home, homeErr := os.UserHomeDir()
	if homeErr != nil {
		return "", fmt.Errorf("resolve downloads folder: known folder failed (%v), home dir failed (%w)", err, homeErr)
	}
	return filepath.Join(home, "Downloads"), nil
}

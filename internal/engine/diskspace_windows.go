//go:build windows

package engine

import (
	"errors"
	"fmt"
	"path/filepath"
	"strings"
	"syscall"

	"golang.org/x/sys/windows"
)

func diskFreeSpaceOS(dir string) (uint64, string, error) {
	absDir, err := filepath.Abs(dir)
	if err != nil {
		absDir = dir
	}
	// Walk up until an existing directory is found so GetDiskFreeSpaceEx works
	// even if a subfolder has not yet been created.
	probeDir := absDir
	for {
		ptr, ptrErr := windows.UTF16PtrFromString(probeDir)
		if ptrErr != nil {
			return 0, "", ptrErr
		}
		var freeAvail, totalBytes, totalFree uint64
		callErr := windows.GetDiskFreeSpaceEx(ptr, &freeAvail, &totalBytes, &totalFree)
		if callErr == nil {
			root := volumeRootPathWindows(probeDir)
			drive := strings.TrimRight(root, `\`)
			if drive == "" {
				drive = root
			}
			return freeAvail, drive, nil
		}
		parent := filepath.Dir(probeDir)
		if parent == probeDir {
			return 0, "", fmt.Errorf("GetDiskFreeSpaceEx(%s): %w", absDir, callErr)
		}
		probeDir = parent
	}
}

// IsDiskFullError reports whether err indicates the target disk ran out of
// space (ERROR_DISK_FULL, ERROR_HANDLE_DISK_FULL, or ENOSPC).
func IsDiskFullError(err error) bool {
	if err == nil {
		return false
	}
	if errors.Is(err, ErrDiskFull) ||
		errors.Is(err, windows.ERROR_DISK_FULL) ||
		errors.Is(err, windows.ERROR_HANDLE_DISK_FULL) ||
		errors.Is(err, syscall.ENOSPC) {
		return true
	}
	var errno syscall.Errno
	if errors.As(err, &errno) {
		return errno == syscall.Errno(windows.ERROR_DISK_FULL) ||
			errno == syscall.Errno(windows.ERROR_HANDLE_DISK_FULL) ||
			errno == syscall.ENOSPC
	}
	return false
}

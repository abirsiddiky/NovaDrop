//go:build !windows

package engine

import (
	"errors"
	"path/filepath"
	"syscall"
)

func diskFreeSpaceOS(dir string) (uint64, string, error) {
	absDir, err := filepath.Abs(dir)
	if err != nil {
		absDir = dir
	}
	var st syscall.Statfs_t
	probeDir := absDir
	for {
		if err := syscall.Statfs(probeDir, &st); err == nil {
			return st.Bavail * uint64(st.Bsize), probeDir, nil
		}
		parent := filepath.Dir(probeDir)
		if parent == probeDir {
			return 0, "", err
		}
		probeDir = parent
	}
}

// IsDiskFullError reports whether err indicates the target filesystem is full.
func IsDiskFullError(err error) bool {
	if err == nil {
		return false
	}
	return errors.Is(err, ErrDiskFull) || errors.Is(err, syscall.ENOSPC)
}

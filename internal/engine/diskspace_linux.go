//go:build linux

package engine

import (
	"errors"
	"path/filepath"
	"syscall"

	"golang.org/x/sys/unix"
)

// RootVolumeReserveBytes reserves 1 GiB on the Linux root filesystem ("/")
// so downloads into ~/Downloads or other paths on "/" cannot fill the OS volume.
const RootVolumeReserveBytes uint64 = 1024 * 1024 * 1024

func diskFreeSpaceOS(dir string) (uint64, string, error) {
	absDir, err := filepath.Abs(dir)
	if err != nil {
		absDir = dir
	}
	var st unix.Statfs_t
	probeDir := absDir
	for {
		statErr := unix.Statfs(probeDir, &st)
		if statErr == nil {
			avail := uint64(st.Bavail) * uint64(st.Bsize)
			mountPoint, _ := linuxMountInfoForPath(probeDir)
			if mountPoint == "" {
				mountPoint = probeDir
			}
			if mountPoint == "/" {
				if avail > RootVolumeReserveBytes {
					avail -= RootVolumeReserveBytes
				} else {
					avail = 0
				}
			}
			return avail, mountPoint, nil
		}
		parent := filepath.Dir(probeDir)
		if parent == probeDir {
			return 0, "", statErr
		}
		probeDir = parent
	}
}

// IsDiskFullError reports whether err indicates the target filesystem is full.
func IsDiskFullError(err error) bool {
	if err == nil {
		return false
	}
	return errors.Is(err, ErrDiskFull) || errors.Is(err, unix.ENOSPC) || errors.Is(err, syscall.ENOSPC)
}

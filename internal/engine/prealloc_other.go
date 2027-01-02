//go:build !windows && !linux

package engine

import (
	"os"
	"path/filepath"
)

func queryVolumeInfoOS(dir string) (VolumeInfo, error) {
	absDir, err := filepath.Abs(dir)
	if err != nil {
		absDir = dir
	}
	// POSIX filesystems create sparse files by default on Truncate.
	return VolumeInfo{
		RootPath:       filepath.Dir(absDir),
		FileSystemName: "posix",
		SupportsSparse: true,
		IsRotational:   nil,
	}, nil
}

// SetFileSparse is a no-op on non-Windows platforms where Truncate creates
// sparse files natively.
func SetFileSparse(_ *os.File) error {
	return nil
}

// ClearFileSparse is a no-op on non-Windows platforms.
func ClearFileSparse(_ *os.File) error {
	return nil
}

// HasSparseAttribute reports true on non-Windows platforms.
func HasSparseAttribute(_ string) (bool, error) {
	return true, nil
}

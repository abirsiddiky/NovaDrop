package engine

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

const (
	// PreallocateSparse marks files sparse before Truncate on Windows (default).
	PreallocateSparse = "sparse"
	// PreallocateNone skips pre-sizing the .part file up front.
	PreallocateNone = "none"

	// FAT32MaxFileSize is the 4 GiB hard file size limit on FAT32 volumes.
	FAT32MaxFileSize int64 = 4 * 1024 * 1024 * 1024

	// LargeFileThreshold is the file size above which rotational disks cap
	// default connections to 4.
	LargeFileThreshold int64 = 1 * 1024 * 1024 * 1024

	// MinPrecheckMarginBytes is the minimum free-space safety headroom required
	// before starting a download (256 MiB).
	MinPrecheckMarginBytes int64 = 256 * 1024 * 1024

	// LowDiskPauseThresholdBytes is the volume free-space threshold below which
	// active downloads writing to that volume are paused with "Disk almost full".
	LowDiskPauseThresholdBytes uint64 = 200 * 1024 * 1024
)

// VolumeInfo describes the target filesystem's sparse capability and media type.
type VolumeInfo struct {
	RootPath       string
	FileSystemName string
	SupportsSparse bool
	IsRotational   *bool // nil when unknown
}

// ErrFAT32FileTooLarge is returned when starting a >= 4 GiB download on FAT32.
var ErrFAT32FileTooLarge = errors.New(
	"This drive is formatted as FAT32 and cannot store files larger than 4 GB. Choose a folder on an NTFS or exFAT drive.",
)

// ErrDiskFull indicates a fatal out-of-disk-space write failure.
var ErrDiskFull = errors.New("Disk full")

// DiskFullPrecheckError is returned when the target volume does not have
// enough free space to start a download.
type DiskFullPrecheckError struct {
	Code          string
	Drive         string
	RequiredBytes uint64
	FreeBytes     uint64
}

func (e *DiskFullPrecheckError) Error() string {
	drive := strings.TrimSpace(e.Drive)
	if drive != "/" {
		drive = strings.TrimRight(drive, ":\\/")
	}
	if drive == "" {
		drive = "target"
	}
	reqGB := float64(e.RequiredBytes) / (1024 * 1024 * 1024)
	freeGB := float64(e.FreeBytes) / (1024 * 1024 * 1024)
	return fmt.Sprintf("Not enough free space on drive %s: need %.1f GB, only %.1f GB free.", drive, reqGB, freeGB)
}

var (
	volumeHooksMu       sync.RWMutex
	queryVolumeInfoFunc = queryVolumeInfoOS
	diskFreeSpaceFunc   = diskFreeSpaceOS
)

// SetVolumeInfoHook overrides volume inspection for unit tests and returns a
// restore function.
func SetVolumeInfoHook(fn func(dir string) (VolumeInfo, error)) func() {
	volumeHooksMu.Lock()
	prev := queryVolumeInfoFunc
	if fn == nil {
		queryVolumeInfoFunc = queryVolumeInfoOS
	} else {
		queryVolumeInfoFunc = fn
	}
	volumeHooksMu.Unlock()
	return func() {
		volumeHooksMu.Lock()
		queryVolumeInfoFunc = prev
		volumeHooksMu.Unlock()
	}
}

// SetDiskFreeSpaceHook overrides free-space lookup for unit tests and returns
// a restore function.
func SetDiskFreeSpaceHook(fn func(dir string) (uint64, string, error)) func() {
	volumeHooksMu.Lock()
	prev := diskFreeSpaceFunc
	if fn == nil {
		diskFreeSpaceFunc = diskFreeSpaceOS
	} else {
		diskFreeSpaceFunc = fn
	}
	volumeHooksMu.Unlock()
	return func() {
		volumeHooksMu.Lock()
		diskFreeSpaceFunc = prev
		volumeHooksMu.Unlock()
	}
}

// QueryVolumeInfo returns filesystem and storage metadata for dir.
func QueryVolumeInfo(dir string) (VolumeInfo, error) {
	volumeHooksMu.RLock()
	fn := queryVolumeInfoFunc
	volumeHooksMu.RUnlock()
	return fn(dir)
}

// DiskFreeSpace returns free bytes available to the caller and a drive label
// (e.g. "C:") for dir.
func DiskFreeSpace(dir string) (uint64, string, error) {
	volumeHooksMu.RLock()
	fn := diskFreeSpaceFunc
	volumeHooksMu.RUnlock()
	return fn(dir)
}

// VolumeKey returns a normalized volume key for per-volume writer limits and
// low-disk monitoring.
func VolumeKey(path string) string {
	dir := path
	if ext := filepath.Ext(path); ext != "" {
		dir = filepath.Dir(path)
	}
	if vol, err := QueryVolumeInfo(dir); err == nil && vol.RootPath != "" {
		return strings.ToUpper(filepath.Clean(vol.RootPath))
	}
	v := filepath.VolumeName(path)
	if v != "" {
		return strings.ToUpper(v)
	}
	return "DEFAULT"
}

// RequiredFreeSpace returns remainingBytes + max(256 MiB, 1% of remainingBytes).
func RequiredFreeSpace(remainingBytes int64) uint64 {
	if remainingBytes <= 0 {
		return uint64(MinPrecheckMarginBytes)
	}
	margin := remainingBytes / 100
	if margin < MinPrecheckMarginBytes {
		margin = MinPrecheckMarginBytes
	}
	return uint64(remainingBytes) + uint64(margin)
}

// CheckDestinationPreconditions validates the FAT32 4 GiB limit and required
// free disk space for writing remainingBytes (of totalSize) into dir.
func CheckDestinationPreconditions(dir string, totalSize, remainingBytes int64) (VolumeInfo, error) {
	vol, volErr := QueryVolumeInfo(dir)
	if volErr == nil && strings.EqualFold(strings.TrimSpace(vol.FileSystemName), "FAT32") && totalSize >= FAT32MaxFileSize {
		return vol, ErrFAT32FileTooLarge
	}

	if remainingBytes > 0 {
		freeBytes, drive, err := DiskFreeSpace(dir)
		if err == nil {
			req := RequiredFreeSpace(remainingBytes)
			if freeBytes < req {
				return vol, &DiskFullPrecheckError{
					Code:          "disk_full_precheck",
					Drive:         drive,
					RequiredBytes: req,
					FreeBytes:     freeBytes,
				}
			}
		}
	}
	return vol, nil
}

// PreallocatePartFile prepares f for writing totalSize according to vol and
// preallocateMode ("sparse" default or "none"). It returns whether sparse
// preallocation was enabled and whether MaxConns should be forced to 1.
func PreallocatePartFile(
	f *os.File,
	vol VolumeInfo,
	totalSize int64,
	canResume bool,
	preallocateMode string,
) (forceSingleConn bool, err error) {
	mode := strings.ToLower(strings.TrimSpace(preallocateMode))
	if mode == "" {
		mode = PreallocateSparse
	}

	if !vol.SupportsSparse {
		// FAT32 / exFAT / non-sparse shares: do NOT pre-size; write sequentially
		// with a single connection so the OS never zero-fills gaps.
		return true, nil
	}

	// Mark sparse BEFORE Truncate so writes at far offsets never zero-fill.
	if sparseErr := SetFileSparse(f); sparseErr != nil {
		// If setting sparse failed unexpectedly on a sparse-claimed volume,
		// fall back safely to sequential 1-connection growth without Truncate.
		return true, nil
	}

	if mode == PreallocateNone || totalSize <= 0 {
		return false, nil
	}

	if !canResume {
		if err := f.Truncate(totalSize); err != nil {
			return false, fmt.Errorf("preallocate part file: %w", err)
		}
		return false, nil
	}

	fi, statErr := f.Stat()
	if statErr != nil {
		return false, fmt.Errorf("stat part file: %w", statErr)
	}
	if fi.Size() != totalSize {
		if err := f.Truncate(totalSize); err != nil {
			return false, fmt.Errorf("resize part file: %w", err)
		}
	}
	return false, nil
}

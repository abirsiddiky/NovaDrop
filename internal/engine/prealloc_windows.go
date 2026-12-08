//go:build windows

package engine

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"unsafe"

	"golang.org/x/sys/windows"
)

const (
	fsctlSetSparse             uint32 = 0x000900C4
	fileSupportsSparseFiles    uint32 = 0x00000040
	fileAttributeSparseFile    uint32 = 0x00000200
	ioctlStorageQueryProperty  uint32 = 0x002D1400
	storageDeviceSeekPenalty   uint32 = 7
	propertyStandardQuery      uint32 = 0
)

type storagePropertyQuery struct {
	PropertyID           uint32
	QueryType            uint32
	AdditionalParameters [1]byte
}

type deviceSeekPenaltyDescriptor struct {
	Version           uint32
	Size              uint32
	IncursSeekPenalty uint8
	_                 [3]byte
}

func queryVolumeInfoOS(dir string) (VolumeInfo, error) {
	absDir, err := filepath.Abs(dir)
	if err != nil {
		absDir = dir
	}
	root := volumeRootPathWindows(absDir)
	rootPtr, err := windows.UTF16PtrFromString(root)
	if err != nil {
		return VolumeInfo{RootPath: root}, err
	}

	var (
		volNameBuf    = make([]uint16, 261)
		fsNameBuf     = make([]uint16, 261)
		serialNumber  uint32
		maxCompLen    uint32
		fsFlags       uint32
	)
	if err := windows.GetVolumeInformation(
		rootPtr,
		&volNameBuf[0],
		uint32(len(volNameBuf)),
		&serialNumber,
		&maxCompLen,
		&fsFlags,
		&fsNameBuf[0],
		uint32(len(fsNameBuf)),
	); err != nil {
		return VolumeInfo{
			RootPath:       root,
			SupportsSparse: false,
		}, fmt.Errorf("GetVolumeInformation(%s): %w", root, err)
	}

	fsName := windows.UTF16ToString(fsNameBuf)
	rotational := queryVolumeSeekPenaltyWindows(root)
	return VolumeInfo{
		RootPath:       root,
		FileSystemName: fsName,
		SupportsSparse: (fsFlags & fileSupportsSparseFiles) != 0,
		IsRotational:   rotational,
	}, nil
}

func volumeRootPathWindows(path string) string {
	pathPtr, err := windows.UTF16PtrFromString(path)
	if err == nil {
		buf := make([]uint16, windows.MAX_PATH+1)
		if err := windows.GetVolumePathName(pathPtr, &buf[0], uint32(len(buf))); err == nil {
			if root := windows.UTF16ToString(buf); root != "" {
				return root
			}
		}
	}
	vol := filepath.VolumeName(path)
	if vol != "" {
		if !strings.HasSuffix(vol, `\`) {
			return vol + `\`
		}
		return vol
	}
	return `C:\`
}

// queryVolumeSeekPenaltyWindows queries IOCTL_STORAGE_QUERY_PROPERTY with
// StorageDeviceSeekPenaltyProperty on the volume handle to detect rotational
// (HDD) vs non-rotational (SSD/NVMe) storage. Returns nil if unknown.
func queryVolumeSeekPenaltyWindows(rootPath string) *bool {
	trimmed := strings.TrimRight(rootPath, `\`)
	if trimmed == "" {
		return nil
	}
	devPath := `\\.\` + trimmed
	devPtr, err := windows.UTF16PtrFromString(devPath)
	if err != nil {
		return nil
	}
	// Opening with desiredAccess = 0 allows metadata IOCTLs without elevation.
	h, err := windows.CreateFile(
		devPtr,
		0,
		windows.FILE_SHARE_READ|windows.FILE_SHARE_WRITE,
		nil,
		windows.OPEN_EXISTING,
		0,
		0,
	)
	if err != nil {
		return nil
	}
	defer windows.CloseHandle(h)

	q := storagePropertyQuery{
		PropertyID: storageDeviceSeekPenalty,
		QueryType:  propertyStandardQuery,
	}
	var desc deviceSeekPenaltyDescriptor
	var returned uint32
	err = windows.DeviceIoControl(
		h,
		ioctlStorageQueryProperty,
		(*byte)(unsafe.Pointer(&q)),
		uint32(unsafe.Sizeof(q)),
		(*byte)(unsafe.Pointer(&desc)),
		uint32(unsafe.Sizeof(desc)),
		&returned,
		nil,
	)
	if err != nil || returned < uint32(unsafe.Sizeof(desc)) {
		return nil
	}
	val := desc.IncursSeekPenalty != 0
	return &val
}

// SetFileSparse marks f as a Windows NTFS sparse file via FSCTL_SET_SPARSE.
// Must be called BEFORE Truncate(totalSize) so writing at far offsets does not
// trigger synchronous kernel zero-fill. Never calls SetFileValidData.
func SetFileSparse(f *os.File) error {
	if f == nil {
		return nil
	}
	var bytesReturned uint32
	return windows.DeviceIoControl(
		windows.Handle(f.Fd()),
		fsctlSetSparse,
		nil,
		0,
		nil,
		0,
		&bytesReturned,
		nil,
	)
}

// ClearFileSparse attempts to clear the sparse attribute on f before final
// rename. Errors are ignored by callers per spec.
func ClearFileSparse(f *os.File) error {
	if f == nil {
		return nil
	}
	inBuf := [1]byte{0} // FILE_SET_SPARSE_BUFFER{SetSparse: FALSE}
	var bytesReturned uint32
	return windows.DeviceIoControl(
		windows.Handle(f.Fd()),
		fsctlSetSparse,
		&inBuf[0],
		uint32(len(inBuf)),
		nil,
		0,
		&bytesReturned,
		nil,
	)
}

// HasSparseAttribute reports whether the file at path has
// FILE_ATTRIBUTE_SPARSE_FILE set.
func HasSparseAttribute(path string) (bool, error) {
	p, err := windows.UTF16PtrFromString(path)
	if err != nil {
		return false, err
	}
	attrs, err := windows.GetFileAttributes(p)
	if err != nil {
		return false, err
	}
	return (attrs & fileAttributeSparseFile) != 0, nil
}

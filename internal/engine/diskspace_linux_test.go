//go:build linux

package engine

import (
	"errors"
	"os"
	"path/filepath"
	"testing"

	"golang.org/x/sys/unix"
)

func TestClassifyLinuxFsType(t *testing.T) {
	cases := []struct {
		magic      int64
		wantName   string
		wantSparse bool
	}{
		{unix.MSDOS_SUPER_MAGIC, "FAT32", false},
		{linuxExfatMagic, "exFAT", false},
		{unix.EXT4_SUPER_MAGIC, "ext4", true},
		{unix.BTRFS_SUPER_MAGIC, "btrfs", true},
		{unix.XFS_SUPER_MAGIC, "xfs", true},
		{unix.TMPFS_MAGIC, "tmpfs", true},
		{0x12345678, "unknown", false},
	}
	for _, tc := range cases {
		name, sparse := classifyLinuxFsType(tc.magic)
		if name != tc.wantName || sparse != tc.wantSparse {
			t.Errorf("classifyLinuxFsType(%#x) = (%q, %t), want (%q, %t)", tc.magic, name, sparse, tc.wantName, tc.wantSparse)
		}
	}
}

func TestLinuxPrecheckFAT32AndNonSparseFallback(t *testing.T) {
	restoreVol := SetVolumeInfoHook(func(_ string) (VolumeInfo, error) {
		return VolumeInfo{
			RootPath:       "/mnt/usb",
			FileSystemName: "FAT32",
			SupportsSparse: false,
		}, nil
	})
	defer restoreVol()

	_, err := CheckDestinationPreconditions("/mnt/usb", FAT32MaxFileSize, FAT32MaxFileSize)
	if !errors.Is(err, ErrFAT32FileTooLarge) {
		t.Fatalf("expected ErrFAT32FileTooLarge, got %v", err)
	}

	tmp := filepath.Join(t.TempDir(), "part.bin")
	f, err := os.Create(tmp)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()

	forceSingle, err := PreallocatePartFile(f, VolumeInfo{FileSystemName: "exFAT", SupportsSparse: false}, 10*1024*1024, false, PreallocateSparse)
	if err != nil {
		t.Fatalf("PreallocatePartFile non-sparse: %v", err)
	}
	if !forceSingle {
		t.Errorf("expected forceSingle=true for non-sparse volume")
	}
}

func TestLinuxRealStatfsAndVolumeInfo(t *testing.T) {
	dir := t.TempDir()
	freeBytes, mount, err := DiskFreeSpace(dir)
	if err != nil {
		t.Fatalf("DiskFreeSpace: %v", err)
	}
	if mount == "" {
		t.Errorf("expected non-empty mount point")
	}
	if freeBytes == 0 {
		t.Logf("warning: freeBytes == 0 on %s", mount)
	}
	vol, err := QueryVolumeInfo(dir)
	if err != nil {
		t.Fatalf("QueryVolumeInfo: %v", err)
	}
	if vol.RootPath == "" {
		t.Errorf("expected non-empty RootPath")
	}
}

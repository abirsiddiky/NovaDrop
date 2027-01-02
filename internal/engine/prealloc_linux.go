//go:build linux

package engine

import (
	"bufio"
	"os"
	"path/filepath"
	"strings"

	"golang.org/x/sys/unix"
)

const (
	linuxExfatMagic     int64 = 0x2011bab0
	linuxZFSMagic       int64 = 0x2fc12fc1
	linuxF2FSMagic      int64 = 0xf2f52010
	linuxOverlayFSMagic int64 = 0x794c7630
)

func queryVolumeInfoOS(dir string) (VolumeInfo, error) {
	absDir, err := filepath.Abs(dir)
	if err != nil {
		absDir = dir
	}
	var st unix.Statfs_t
	probeDir := absDir
	for {
		if statErr := unix.Statfs(probeDir, &st); statErr == nil {
			break
		}
		parent := filepath.Dir(probeDir)
		if parent == probeDir {
			return VolumeInfo{
				RootPath:       "/",
				FileSystemName: "unknown",
				SupportsSparse: false,
			}, nil
		}
		probeDir = parent
	}

	mountPoint, mountSource := linuxMountInfoForPath(probeDir)
	if mountPoint == "" {
		mountPoint = "/"
	}

	fsName, supportsSparse := classifyLinuxFsType(int64(st.Type))
	return VolumeInfo{
		RootPath:       mountPoint,
		FileSystemName: fsName,
		SupportsSparse: supportsSparse,
		IsRotational:   queryLinuxRotational(mountSource),
	}, nil
}

func classifyLinuxFsType(fsType int64) (name string, supportsSparse bool) {
	switch fsType {
	case unix.MSDOS_SUPER_MAGIC:
		return "FAT32", false
	case linuxExfatMagic:
		return "exFAT", false
	case unix.EXT4_SUPER_MAGIC:
		return "ext4", true
	case unix.BTRFS_SUPER_MAGIC:
		return "btrfs", true
	case unix.XFS_SUPER_MAGIC:
		return "xfs", true
	case unix.TMPFS_MAGIC:
		return "tmpfs", true
	case linuxZFSMagic:
		return "zfs", true
	case linuxF2FSMagic:
		return "f2fs", true
	case linuxOverlayFSMagic:
		return "overlayfs", true
	default:
		// Unknown, FUSE, or network filesystems fall back to single-connection sequential writes.
		return "unknown", false
	}
}

// linuxMountInfoForPath returns the longest-prefix mount point and mount source
// from /proc/self/mountinfo for absPath.
func linuxMountInfoForPath(absPath string) (mountPoint string, mountSource string) {
	resolved, err := filepath.EvalSymlinks(absPath)
	if err == nil && resolved != "" {
		absPath = resolved
	}
	absPath = filepath.Clean(absPath)

	f, err := os.Open("/proc/self/mountinfo")
	if err != nil {
		return "", ""
	}
	defer f.Close()

	bestLen := -1
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := sc.Text()
		left, right, ok := strings.Cut(line, " - ")
		if !ok {
			continue
		}
		leftFields := strings.Fields(left)
		rightFields := strings.Fields(right)
		if len(leftFields) < 5 || len(rightFields) < 2 {
			continue
		}
		mp := unescapeMountPath(leftFields[4])
		src := unescapeMountPath(rightFields[1])
		if mp == "" {
			continue
		}
		matched := false
		if mp == "/" {
			matched = strings.HasPrefix(absPath, "/")
		} else if absPath == mp || strings.HasPrefix(absPath, mp+"/") {
			matched = true
		}
		if matched && len(mp) > bestLen {
			bestLen = len(mp)
			mountPoint = mp
			mountSource = src
		}
	}
	return mountPoint, mountSource
}

func unescapeMountPath(s string) string {
	s = strings.ReplaceAll(s, `\040`, " ")
	s = strings.ReplaceAll(s, `\011`, "\t")
	s = strings.ReplaceAll(s, `\012`, "\n")
	s = strings.ReplaceAll(s, `\134`, `\`)
	return s
}

func queryLinuxRotational(mountSource string) *bool {
	if !strings.HasPrefix(mountSource, "/dev/") {
		return nil
	}
	resolved, err := filepath.EvalSymlinks(mountSource)
	if err == nil && resolved != "" {
		mountSource = resolved
	}
	devName := filepath.Base(mountSource)
	if devName == "" {
		return nil
	}

	candidates := []string{devName}
	// Strip partition suffix: sda2 -> sda, nvme0n1p2 -> nvme0n1, mmcblk0p1 -> mmcblk0.
	if idx := strings.LastIndexByte(devName, 'p'); idx > 0 && isAllDigits(devName[idx+1:]) &&
		(strings.HasPrefix(devName, "nvme") || strings.HasPrefix(devName, "mmcblk") || strings.HasPrefix(devName, "loop")) {
		candidates = append(candidates, devName[:idx])
	} else {
		trimmed := strings.TrimRight(devName, "0123456789")
		if trimmed != "" && trimmed != devName {
			candidates = append(candidates, trimmed)
		}
	}

	for _, name := range candidates {
		raw, err := os.ReadFile(filepath.Join("/sys/block", name, "queue", "rotational"))
		if err != nil {
			continue
		}
		s := strings.TrimSpace(string(raw))
		if s == "1" {
			v := true
			return &v
		}
		if s == "0" {
			v := false
			return &v
		}
	}
	return nil
}

func isAllDigits(s string) bool {
	if s == "" {
		return false
	}
	for i := 0; i < len(s); i++ {
		if s[i] < '0' || s[i] > '9' {
			return false
		}
	}
	return true
}

// SetFileSparse is a no-op on Linux where plain Truncate creates sparse files
// natively on ext4, btrfs, xfs, tmpfs, f2fs, and zfs.
func SetFileSparse(_ *os.File) error {
	return nil
}

// ClearFileSparse is a no-op on Linux.
func ClearFileSparse(_ *os.File) error {
	return nil
}

// HasSparseAttribute reports true on Linux filesystems that support sparse files.
func HasSparseAttribute(path string) (bool, error) {
	vol, err := queryVolumeInfoOS(filepath.Dir(path))
	if err != nil {
		return false, err
	}
	return vol.SupportsSparse, nil
}

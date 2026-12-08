// Package appdirs resolves NovaDrop's application data directory, download
// folders, portable-mode layout, and file-extension download categories.
package appdirs

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// Download category folder names.
const (
	CategoryGeneral    = "General"
	CategoryCompressed = "Compressed"
	CategoryDocuments  = "Documents"
	CategoryMusic      = "Music"
	CategoryPrograms   = "Programs"
	CategoryVideo      = "Video"
)

const (
	appFolderName    = "NovaDrop"
	portableFlagName = "portable.flag"
)

var (
	exeDirFunc       = defaultExecutableDir
	downloadsDirFunc = osDownloadsDir
	userConfigDirFn  = os.UserConfigDir
)

var extensionCategory = map[string]string{
	// Compressed
	"zip": CategoryCompressed,
	"rar": CategoryCompressed,
	"7z":  CategoryCompressed,
	"tar": CategoryCompressed,
	"gz":  CategoryCompressed,
	"iso": CategoryCompressed,
	// Documents
	"pdf":  CategoryDocuments,
	"doc":  CategoryDocuments,
	"docx": CategoryDocuments,
	"xls":  CategoryDocuments,
	"xlsx": CategoryDocuments,
	"ppt":  CategoryDocuments,
	"pptx": CategoryDocuments,
	"txt":  CategoryDocuments,
	"epub": CategoryDocuments,
	// Music
	"mp3":  CategoryMusic,
	"flac": CategoryMusic,
	"wav":  CategoryMusic,
	"aac":  CategoryMusic,
	"ogg":  CategoryMusic,
	"m4a":  CategoryMusic,
	// Programs
	"exe": CategoryPrograms,
	"msi": CategoryPrograms,
	"apk": CategoryPrograms,
	"dmg": CategoryPrograms,
	"deb": CategoryPrograms,
	"rpm": CategoryPrograms,
	// Video
	"mp4":  CategoryVideo,
	"mkv":  CategoryVideo,
	"avi":  CategoryVideo,
	"mov":  CategoryVideo,
	"webm": CategoryVideo,
	"flv":  CategoryVideo,
	"ts":   CategoryVideo,
}

func defaultExecutableDir() (string, error) {
	exe, err := os.Executable()
	if err != nil {
		return "", fmt.Errorf("resolve executable path: %w", err)
	}
	return filepath.Dir(exe), nil
}

// IsPortable reports whether portable.flag exists alongside the running
// executable.
func IsPortable() bool {
	exeDir, err := exeDirFunc()
	if err != nil {
		return false
	}
	_, err = os.Stat(filepath.Join(exeDir, portableFlagName))
	return err == nil
}

// ExecutableDir returns the directory containing the running executable.
func ExecutableDir() (string, error) {
	return exeDirFunc()
}

// DataDir returns NovaDrop's persistent data directory, creating it if needed.
// In portable mode it uses <exeDir>/data; otherwise it uses
// <UserConfigDir>/NovaDrop (%APPDATA%\NovaDrop on Windows).
func DataDir() (string, error) {
	var dir string
	if IsPortable() {
		exeDir, err := exeDirFunc()
		if err != nil {
			return "", err
		}
		dir = filepath.Join(exeDir, "data")
	} else {
		cfgDir, err := userConfigDirFn()
		if err != nil {
			return "", fmt.Errorf("resolve user config dir: %w", err)
		}
		dir = filepath.Join(cfgDir, appFolderName)
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", fmt.Errorf("create data dir: %w", err)
	}
	return dir, nil
}

// LogsDir returns the log directory inside DataDir, creating it on demand.
func LogsDir() (string, error) {
	dataDir, err := DataDir()
	if err != nil {
		return "", err
	}
	dir := filepath.Join(dataDir, "logs")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", fmt.Errorf("create logs dir: %w", err)
	}
	return dir, nil
}

// DownloadsRoot returns the root folder where NovaDrop saves downloaded files,
// creating it on demand. In portable mode this stays inside <exeDir>/data/Downloads
// so nothing is written outside the application folder; otherwise it resolves
// to <OS Downloads folder>/NovaDrop.
func DownloadsRoot() (string, error) {
	var root string
	if IsPortable() {
		exeDir, err := exeDirFunc()
		if err != nil {
			return "", err
		}
		root = filepath.Join(exeDir, "data", "Downloads")
	} else {
		dlDir, err := downloadsDirFunc()
		if err != nil {
			return "", err
		}
		root = filepath.Join(dlDir, appFolderName)
	}
	if err := os.MkdirAll(root, 0o755); err != nil {
		return "", fmt.Errorf("create downloads root: %w", err)
	}
	return root, nil
}

// CategoryDir returns the category subdirectory under DownloadsRoot, creating
// it on demand. Unknown or empty categories map to General.
func CategoryDir(category string) (string, error) {
	root, err := DownloadsRoot()
	if err != nil {
		return "", err
	}
	return CategoryDirWithRoot(root, category)
}

// CategoryDirWithRoot returns the category subdirectory under root, creating it
// on demand. Unknown or empty categories map to General.
func CategoryDirWithRoot(root, category string) (string, error) {
	if strings.TrimSpace(root) == "" {
		return CategoryDir(category)
	}
	cat := NormalizeCategory(category)
	dir := filepath.Join(root, cat)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", fmt.Errorf("create category dir: %w", err)
	}
	return dir, nil
}

// NormalizeCategory validates category against the known NovaDrop categories,
// returning General for empty or unrecognized names.
func NormalizeCategory(category string) string {
	switch strings.ToLower(strings.TrimSpace(category)) {
	case "compressed":
		return CategoryCompressed
	case "documents":
		return CategoryDocuments
	case "music":
		return CategoryMusic
	case "programs":
		return CategoryPrograms
	case "video":
		return CategoryVideo
	default:
		return CategoryGeneral
	}
}

// CategoryFor picks the download category for fileName based on its extension.
func CategoryFor(fileName string) string {
	ext := strings.ToLower(strings.TrimPrefix(filepath.Ext(strings.TrimSpace(fileName)), "."))
	if cat, ok := extensionCategory[ext]; ok {
		return cat
	}
	return CategoryGeneral
}

// AllCategories returns the ordered list of all supported download categories.
func AllCategories() []string {
	return []string{
		CategoryGeneral,
		CategoryCompressed,
		CategoryDocuments,
		CategoryMusic,
		CategoryPrograms,
		CategoryVideo,
	}
}

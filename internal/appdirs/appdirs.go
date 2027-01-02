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

// Paths holds all resolved NovaDrop directories and runtime files.
type Paths struct {
	Portable       bool   `json:"portable"`
	ConfigDir      string `json:"configDir"`
	DataDir        string `json:"dataDir"`
	LogsDir        string `json:"logsDir"`
	RuntimeDir     string `json:"runtimeDir"`
	DownloadsRoot  string `json:"downloadsRoot"`
	DaemonJSONPath string `json:"daemonJsonPath"`
	LockPath       string `json:"lockPath"`
}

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

// ResolvePaths computes all NovaDrop paths without creating directories.
func ResolvePaths() (Paths, error) {
	portable := IsPortable()
	if portable {
		exeDir, err := exeDirFunc()
		if err != nil {
			return Paths{}, err
		}
		base := filepath.Join(exeDir, "data")
		return Paths{
			Portable:       true,
			ConfigDir:      base,
			DataDir:        base,
			LogsDir:        filepath.Join(base, "logs"),
			RuntimeDir:     base,
			DownloadsRoot:  filepath.Join(base, "Downloads"),
			DaemonJSONPath: filepath.Join(base, "daemon.json"),
			LockPath:       filepath.Join(base, "novadropd.lock"),
		}, nil
	}

	cfgDir, err := osConfigDir()
	if err != nil {
		return Paths{}, err
	}
	dataDir, err := osDataDir()
	if err != nil {
		return Paths{}, err
	}
	logsDir, err := osLogsDir()
	if err != nil {
		return Paths{}, err
	}
	runtimeDir, err := osRuntimeDir()
	if err != nil {
		return Paths{}, err
	}
	dlDir, err := downloadsDirFunc()
	if err != nil {
		return Paths{}, err
	}

	return Paths{
		Portable:       false,
		ConfigDir:      cfgDir,
		DataDir:        dataDir,
		LogsDir:        logsDir,
		RuntimeDir:     runtimeDir,
		DownloadsRoot:  filepath.Join(dlDir, appFolderName),
		DaemonJSONPath: filepath.Join(runtimeDir, "daemon.json"),
		LockPath:       filepath.Join(runtimeDir, "novadropd.lock"),
	}, nil
}

// ConfigDir returns NovaDrop's configuration directory, creating it if needed.
// On Linux: $XDG_CONFIG_HOME/NovaDrop (default ~/.config/NovaDrop).
// On Windows: %APPDATA%\NovaDrop. In portable mode: <exeDir>/data.
func ConfigDir() (string, error) {
	p, err := ResolvePaths()
	if err != nil {
		return "", err
	}
	if err := os.MkdirAll(p.ConfigDir, 0o755); err != nil {
		return "", fmt.Errorf("create config dir: %w", err)
	}
	return p.ConfigDir, nil
}

// DataDir returns NovaDrop's persistent data directory, creating it if needed.
// On Linux: $XDG_DATA_HOME/NovaDrop (default ~/.local/share/NovaDrop).
// On Windows: %APPDATA%\NovaDrop. In portable mode: <exeDir>/data.
func DataDir() (string, error) {
	p, err := ResolvePaths()
	if err != nil {
		return "", err
	}
	if err := os.MkdirAll(p.DataDir, 0o755); err != nil {
		return "", fmt.Errorf("create data dir: %w", err)
	}
	return p.DataDir, nil
}

// LogsDir returns the log directory, creating it on demand.
// On Linux: $XDG_STATE_HOME/NovaDrop/logs (default ~/.local/state/NovaDrop/logs).
// On Windows: %APPDATA%\NovaDrop\logs. In portable mode: <exeDir>/data/logs.
func LogsDir() (string, error) {
	p, err := ResolvePaths()
	if err != nil {
		return "", err
	}
	if err := os.MkdirAll(p.LogsDir, 0o755); err != nil {
		return "", fmt.Errorf("create logs dir: %w", err)
	}
	return p.LogsDir, nil
}

// RuntimeDir returns the runtime directory for daemon.json and novadropd.lock,
// creating it with safe permissions (0700 and owner verification on Linux).
// On Linux: $XDG_RUNTIME_DIR/novadrop, fallback /tmp/novadrop-<uid>.
// On Windows: %APPDATA%\NovaDrop. In portable mode: <exeDir>/data.
func RuntimeDir() (string, error) {
	p, err := ResolvePaths()
	if err != nil {
		return "", err
	}
	if err := ensureRuntimeDir(p.RuntimeDir, p.Portable); err != nil {
		return "", err
	}
	return p.RuntimeDir, nil
}

// DaemonJSONPath resolves daemon.json, honoring an explicit dataDirOverride.
func DaemonJSONPath(dataDirOverride string) (string, error) {
	if strings.TrimSpace(dataDirOverride) != "" {
		return filepath.Join(dataDirOverride, "daemon.json"), nil
	}
	dir, err := RuntimeDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "daemon.json"), nil
}

// LockPath resolves novadropd.lock, honoring an explicit dataDirOverride.
func LockPath(dataDirOverride string) (string, error) {
	if strings.TrimSpace(dataDirOverride) != "" {
		return filepath.Join(dataDirOverride, "novadropd.lock"), nil
	}
	dir, err := RuntimeDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "novadropd.lock"), nil
}

// LogsDirFor resolves the logs directory, honoring an explicit dataDirOverride.
func LogsDirFor(dataDirOverride string) (string, error) {
	if strings.TrimSpace(dataDirOverride) != "" {
		dir := filepath.Join(dataDirOverride, "logs")
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return "", fmt.Errorf("create logs dir: %w", err)
		}
		return dir, nil
	}
	return LogsDir()
}

// DownloadsRoot returns the root folder where NovaDrop saves downloaded files,
// creating it on demand. In portable mode this stays inside <exeDir>/data/Downloads
// so nothing is written outside the application folder; otherwise it resolves
// to <OS Downloads folder>/NovaDrop.
func DownloadsRoot() (string, error) {
	p, err := ResolvePaths()
	if err != nil {
		return "", err
	}
	if err := os.MkdirAll(p.DownloadsRoot, 0o755); err != nil {
		return "", fmt.Errorf("create downloads root: %w", err)
	}
	return p.DownloadsRoot, nil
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

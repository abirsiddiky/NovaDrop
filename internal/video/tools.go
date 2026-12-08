// Package video wraps external yt-dlp and ffmpeg binaries for video analysis,
// format selection, progress-tracked downloading, and official tool installation.
package video

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"

	"novadrop/internal/appdirs"
)

// ToolInfo describes one external helper binary (yt-dlp or ffmpeg).
type ToolInfo struct {
	Installed bool   `json:"installed"`
	Version   string `json:"version"`
	Path      string `json:"path"`
}

// ToolInstallJob tracks the active or most recent tool installation job.
type ToolInstallJob struct {
	ID         string `json:"id"`
	State      string `json:"state"` // idle | downloading | extracting | verifying | done | error
	Tool       string `json:"tool"`  // yt-dlp | ffmpeg | ""
	Percent    int    `json:"percent"`
	BytesDone  int64  `json:"bytesDone"`
	BytesTotal int64  `json:"bytesTotal"`
	SpeedBps   int64  `json:"speedBps"`
	Error      string `json:"error"`
}

// ToolStatus reports availability, versions, resolved paths, and active install
// job state for yt-dlp and ffmpeg.
type ToolStatus struct {
	YtDlp           ToolInfo       `json:"ytDlp"`
	Ffmpeg          ToolInfo       `json:"ffmpeg"`
	Job             ToolInstallJob `json:"job"`
	ToolsDir        string         `json:"toolsDir"`
	YtDlpInstalled  bool           `json:"ytDlpInstalled"`
	YtDlpPath       string         `json:"ytDlpPath"`
	FfmpegInstalled bool           `json:"ffmpegInstalled"`
	FfmpegPath      string         `json:"ffmpegPath"`
}

// DefaultToolsDir returns DataDir()/tools (%APPDATA%\NovaDrop\tools, or
// .\data\tools in portable mode).
func DefaultToolsDir() string {
	dataDir, err := appdirs.DataDir()
	if err == nil && strings.TrimSpace(dataDir) != "" {
		return filepath.Join(dataDir, "tools")
	}
	exeDir, err := appdirs.ExecutableDir()
	if err != nil || exeDir == "" {
		return "tools"
	}
	return filepath.Join(exeDir, "tools")
}

// LocateTools searches in order:
//  1. User-specified custom paths (when provided via customPaths)
//  2. DataDir()\tools (or toolsDirOverride when explicitly set)
//  3. Folder next to novadropd.exe (<exeDir>\tools and <exeDir>)
//  4. PATH
//
// Versions are probed via `yt-dlp --version` and `ffmpeg -version` and cached
// by file path + mtime + size.
func LocateTools(toolsDirOverride string, customPaths ...map[string]string) ToolStatus {
	toolsDir := strings.TrimSpace(toolsDirOverride)
	if toolsDir == "" {
		toolsDir = DefaultToolsDir()
	}

	var overrides map[string]string
	if len(customPaths) > 0 {
		overrides = customPaths[0]
	}

	ytName := "yt-dlp"
	ffName := "ffmpeg"
	if runtime.GOOS == "windows" {
		ytName += ".exe"
		ffName += ".exe"
	}

	st := ToolStatus{
		ToolsDir: toolsDir,
		Job:      ToolInstallJob{State: "idle"},
	}

	if p := findBinaryOrdered(toolsDir, ytName, overrides["yt-dlp"]); p != "" {
		st.YtDlpInstalled = true
		st.YtDlpPath = p
		st.YtDlp = ToolInfo{
			Installed: true,
			Path:      p,
			Version:   cachedToolVersion("yt-dlp", p),
		}
	}
	if p := findBinaryOrdered(toolsDir, ffName, overrides["ffmpeg"]); p != "" {
		st.FfmpegInstalled = true
		st.FfmpegPath = p
		st.Ffmpeg = ToolInfo{
			Installed: true,
			Path:      p,
			Version:   cachedToolVersion("ffmpeg", p),
		}
	}
	return st
}

func findBinaryOrdered(toolsDir, fileName, customPath string) string {
	// 1. User-configured manual path.
	if cp := strings.TrimSpace(customPath); cp != "" {
		if abs, err := filepath.Abs(cp); err == nil {
			if fi, statErr := os.Stat(abs); statErr == nil && !fi.IsDir() {
				return abs
			}
		}
	}

	// 2. DataDir()\tools (or explicit override).
	local := filepath.Join(toolsDir, fileName)
	if fi, err := os.Stat(local); err == nil && !fi.IsDir() {
		if abs, err := filepath.Abs(local); err == nil {
			return abs
		}
		return local
	}

	// 3. Folder next to novadropd.exe.
	if exeDir, err := appdirs.ExecutableDir(); err == nil && exeDir != "" {
		for _, candidate := range []string{
			filepath.Join(exeDir, "tools", fileName),
			filepath.Join(exeDir, fileName),
		} {
			if fi, statErr := os.Stat(candidate); statErr == nil && !fi.IsDir() {
				if abs, err := filepath.Abs(candidate); err == nil {
					return abs
				}
				return candidate
			}
		}
	}

	// 4. PATH.
	if found, err := exec.LookPath(fileName); err == nil && found != "" {
		if abs, err := filepath.Abs(found); err == nil {
			return abs
		}
		return found
	}
	return ""
}

type versionCacheKey struct {
	tool    string
	path    string
	size    int64
	modNano int64
}

var (
	versionCacheMu sync.Mutex
	versionCache   = make(map[versionCacheKey]string)
)

func invalidateVersionCache() {
	versionCacheMu.Lock()
	versionCache = make(map[versionCacheKey]string)
	versionCacheMu.Unlock()
}

func cachedToolVersion(tool, absPath string) string {
	fi, err := os.Stat(absPath)
	if err != nil {
		return ""
	}
	key := versionCacheKey{
		tool:    tool,
		path:    absPath,
		size:    fi.Size(),
		modNano: fi.ModTime().UnixNano(),
	}

	versionCacheMu.Lock()
	if v, ok := versionCache[key]; ok {
		versionCacheMu.Unlock()
		return v
	}
	versionCacheMu.Unlock()

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	ver, _ := probeToolVersion(ctx, tool, absPath)

	versionCacheMu.Lock()
	versionCache[key] = ver
	versionCacheMu.Unlock()
	return ver
}

// ValidateToolBinary checks that path exists as a regular file and successfully
// runs `--version` (yt-dlp) or `-version` (ffmpeg) directly via exec.Command
// with an absolute path (never a shell).
func ValidateToolBinary(ctx context.Context, tool, rawPath string) (string, string, error) {
	tool = strings.ToLower(strings.TrimSpace(tool))
	if tool != "yt-dlp" && tool != "ffmpeg" {
		return "", "", fmt.Errorf("unsupported tool %q (expected yt-dlp or ffmpeg)", tool)
	}
	rawPath = strings.TrimSpace(rawPath)
	if rawPath == "" {
		return "", "", errors.New("path is required")
	}
	absPath, err := filepath.Abs(rawPath)
	if err != nil {
		return "", "", fmt.Errorf("invalid path: %w", err)
	}
	fi, err := os.Stat(absPath)
	if err != nil {
		return "", "", fmt.Errorf("file not found: %s", absPath)
	}
	if fi.IsDir() {
		return "", "", fmt.Errorf("path is a folder, expected executable file: %s", absPath)
	}

	probeCtx, cancel := context.WithTimeout(ctx, 8*time.Second)
	defer cancel()
	ver, err := probeToolVersion(probeCtx, tool, absPath)
	if err != nil {
		return "", "", fmt.Errorf("%s validation failed: %w", tool, err)
	}
	if ver == "" {
		return "", "", fmt.Errorf("%s did not print a valid version", tool)
	}
	invalidateVersionCache()
	return absPath, ver, nil
}

func probeToolVersion(ctx context.Context, tool, absPath string) (string, error) {
	arg := "--version"
	if tool == "ffmpeg" {
		arg = "-version"
	}
	cmd := exec.CommandContext(ctx, absPath, arg)
	configureChildCmd(cmd)
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &out
	if err := cmd.Run(); err != nil {
		return "", err
	}
	firstLine := strings.TrimSpace(strings.Split(out.String(), "\n")[0])
	if firstLine == "" {
		return "", errors.New("empty version output")
	}
	if tool == "ffmpeg" {
		// Example: "ffmpeg version N-118423-gabc123-20250201 Copyright (c) ..."
		fields := strings.Fields(firstLine)
		if len(fields) >= 3 && strings.EqualFold(fields[0], "ffmpeg") && strings.EqualFold(fields[1], "version") {
			return fields[2], nil
		}
		if !strings.Contains(strings.ToLower(firstLine), "ffmpeg") {
			return "", fmt.Errorf("unexpected output: %s", firstLine)
		}
	}
	return firstLine, nil
}

// UpdateYtDlp runs `yt-dlp -U` directly using the resolved absolute binary path.
func UpdateYtDlp(ctx context.Context, toolsDirOverride string, customPaths map[string]string) (string, ToolStatus, error) {
	st := LocateTools(toolsDirOverride, customPaths)
	if !st.YtDlpInstalled || st.YtDlpPath == "" {
		return "", st, ErrToolMissing
	}
	updateCtx, cancel := context.WithTimeout(ctx, 2*time.Minute)
	defer cancel()

	cmd := exec.CommandContext(updateCtx, st.YtDlpPath, "-U")
	configureChildCmd(cmd)
	var buf bytes.Buffer
	cmd.Stdout = &buf
	cmd.Stderr = &buf
	err := cmd.Run()
	invalidateVersionCache()
	updated := LocateTools(toolsDirOverride, customPaths)
	output := strings.TrimSpace(buf.String())
	if err != nil {
		if output != "" {
			return output, updated, fmt.Errorf("yt-dlp update failed: %s", output)
		}
		return output, updated, fmt.Errorf("yt-dlp update failed: %w", err)
	}
	return output, updated, nil
}

// RemoveTools deletes installed helper binaries and partial files from toolsDir.
func RemoveTools(toolsDirOverride string) error {
	toolsDir := strings.TrimSpace(toolsDirOverride)
	if toolsDir == "" {
		toolsDir = DefaultToolsDir()
	}
	names := []string{
		"yt-dlp",
		"yt-dlp.exe",
		"yt-dlp.exe.part",
		"yt-dlp.part",
		"ffmpeg",
		"ffmpeg.exe",
		"ffmpeg.exe.part",
		"ffprobe",
		"ffprobe.exe",
		"ffprobe.exe.part",
		"." + FfmpegWindowsZipAsset,
		"." + FfmpegWindowsZipAsset + ".part",
	}
	for _, name := range names {
		_ = os.Remove(filepath.Join(toolsDir, name))
	}
	invalidateVersionCache()
	return nil
}

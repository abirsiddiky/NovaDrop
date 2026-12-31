package engine

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

const resumeOverlapBytes int64 = 64 * 1024

// PartPath returns the temporary partial download path (<filePath>.part).
func PartPath(filePath string) string {
	return filePath + ".part"
}

// SidecarPath returns the sidecar state path (<filePath>.novadrop).
func SidecarPath(filePath string) string {
	return filePath + ".novadrop"
}

// SaveState atomically writes state as JSON to path via a temporary file in the
// same directory followed by fsync and os.Rename.
func SaveState(path string, state *DownloadState) error {
	return SaveStateWithSync(path, state, true)
}

// SaveStateWithSync atomically writes state as JSON to path via a temporary
// file and os.Rename, calling Sync() only when doSync is true (used by the
// 1-second autosave loop which fsyncs every 10 seconds).
func SaveStateWithSync(path string, state *DownloadState, doSync bool) error {
	if path == "" {
		return errors.New("save state: empty path")
	}
	if state == nil {
		return errors.New("save state: nil state")
	}

	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return fmt.Errorf("save state: create dir: %w", err)
	}

	// Never persist sensitive headers or URL userinfo in .novadrop sidecars.
	safeState := state.Clone()
	safeState.URL = StripURLUserinfo(safeState.URL)
	safeState.FinalURL = StripURLUserinfo(safeState.FinalURL)
	safeState.Headers, _ = SplitHeaders(safeState.Headers)

	data, err := json.MarshalIndent(&safeState, "", "  ")
	if err != nil {
		return fmt.Errorf("save state: marshal json: %w", err)
	}

	tmpFile, err := os.CreateTemp(dir, ".novadrop-*.tmp")
	if err != nil {
		return fmt.Errorf("save state: create temp file: %w", err)
	}
	tmpPath := tmpFile.Name()

	removeTmp := func() {
		_ = os.Remove(tmpPath)
	}

	if _, err := tmpFile.Write(data); err != nil {
		_ = tmpFile.Close()
		removeTmp()
		return fmt.Errorf("save state: write temp file: %w", err)
	}
	if doSync {
		if err := tmpFile.Sync(); err != nil {
			_ = tmpFile.Close()
			removeTmp()
			return fmt.Errorf("save state: sync temp file: %w", err)
		}
	}
	if err := tmpFile.Close(); err != nil {
		removeTmp()
		return fmt.Errorf("save state: close temp file: %w", err)
	}

	if err := os.Rename(tmpPath, path); err != nil {
		removeTmp()
		return fmt.Errorf("save state: rename: %w", err)
	}
	return nil
}

// LoadState reads and decodes a persisted DownloadState JSON file.
func LoadState(path string) (*DownloadState, error) {
	if path == "" {
		return nil, errors.New("load state: empty path")
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("load state: read file: %w", err)
	}

	var state DownloadState
	if err := json.Unmarshal(data, &state); err != nil {
		return nil, fmt.Errorf("load state: parse json: %w", err)
	}
	if strings.TrimSpace(state.URL) == "" {
		return nil, errors.New("load state: missing URL")
	}
	if strings.TrimSpace(state.FilePath) == "" {
		return nil, errors.New("load state: missing filePath")
	}
	return &state, nil
}

// RewindSegmentsForResume subtracts 64 KiB (never below 0) from every
// incomplete segment's Downloaded count and resets it to SegmentPending so
// resume re-downloads a small overlap for integrity safety.
func RewindSegmentsForResume(segments []Segment) {
	for i := range segments {
		if segments[i].State == SegmentDone {
			continue
		}
		segments[i].Downloaded -= resumeOverlapBytes
		if segments[i].Downloaded < 0 {
			segments[i].Downloaded = 0
		}
		segments[i].State = SegmentPending
	}
}

// ResolveUniquePath returns filePath if unused; otherwise it appends " (1)",
// " (2)", etc. before the extension until an available path is found.
func ResolveUniquePath(filePath string) (string, error) {
	_, err := os.Stat(filePath)
	if errors.Is(err, os.ErrNotExist) {
		return filePath, nil
	}
	if err != nil {
		return "", fmt.Errorf("resolve unique path: stat %q: %w", filePath, err)
	}

	dir := filepath.Dir(filePath)
	base := filepath.Base(filePath)
	ext := filepath.Ext(base)
	stem := strings.TrimSuffix(base, ext)

	for i := 1; i < 100000; i++ {
		candidate := filepath.Join(dir, fmt.Sprintf("%s (%d)%s", stem, i, ext))
		_, err := os.Stat(candidate)
		if errors.Is(err, os.ErrNotExist) {
			return candidate, nil
		}
		if err != nil {
			return "", fmt.Errorf("resolve unique path: stat %q: %w", candidate, err)
		}
	}
	return "", errors.New("resolve unique path: too many filename collisions")
}

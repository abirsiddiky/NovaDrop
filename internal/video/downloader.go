package video

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"

	"novadrop/internal/engine"
)

const (
	progressPrefix = "NOVADROP_PROG|"
	destPrefix     = "NOVADROP_DEST|"
)

// DownloadConfig configures a single yt-dlp video download task.
type DownloadConfig struct {
	ID               string
	PageURL          string
	FormatID         string
	SaveDir          string
	OutputPath       string
	Headers          map[string]string
	ToolsDirOverride string
	CustomToolPaths  map[string]string
}

// DownloadResult reports the final output path and total size after completion.
type DownloadResult struct {
	FilePath  string
	TotalSize int64
}

// Runner manages one active yt-dlp subprocess, converting progress output into
// engine.ProgressEvent frames and supporting pause (-c resume) and cancel.
type Runner struct {
	cfg    DownloadConfig
	events chan engine.ProgressEvent

	mu       sync.Mutex
	cmd      *exec.Cmd
	cancelFn context.CancelFunc
	stopped  string // "pause" | "cancel"
}

// NewRunner creates a Runner for cfg.
func NewRunner(cfg DownloadConfig) *Runner {
	return &Runner{
		cfg:    cfg,
		events: make(chan engine.ProgressEvent, 32),
	}
}

// Events returns the read-only channel of parsed ProgressEvent updates.
func (r *Runner) Events() <-chan engine.ProgressEvent {
	return r.events
}

// Pause terminates the active yt-dlp process while preserving partial files so
// a subsequent Run resumes with `-c`.
func (r *Runner) Pause() {
	r.stop("pause")
}

// Cancel terminates the active yt-dlp process and removes partial files.
func (r *Runner) Cancel() {
	r.stop("cancel")
}

func (r *Runner) stop(reason string) {
	r.mu.Lock()
	if r.stopped == "" {
		r.stopped = reason
	}
	cancel := r.cancelFn
	cmd := r.cmd
	r.mu.Unlock()

	if cancel != nil {
		cancel()
	}
	killChildProcess(cmd)
}

// Run executes yt-dlp until completion, pause, cancellation, or error.
func (r *Runner) Run(ctx context.Context) (*DownloadResult, error) {
	status := LocateTools(r.cfg.ToolsDirOverride, r.cfg.CustomToolPaths)
	if !status.YtDlpInstalled {
		return nil, ErrToolMissing
	}
	if err := os.MkdirAll(r.cfg.SaveDir, 0o755); err != nil {
		return nil, fmt.Errorf("create video save dir: %w", err)
	}

	hasBrowserHeaders := headerValue(r.cfg.Headers, "Cookie") != "" ||
		headerValue(r.cfg.Headers, "User-Agent") != "" ||
		headerValue(r.cfg.Headers, "Referer") != ""

	if hasBrowserHeaders && isYouTubeURL(r.cfg.PageURL) {
		res, err := r.runOnce(ctx, status, nil)
		if err != nil &&
			!errors.Is(err, engine.ErrPaused) &&
			!errors.Is(err, engine.ErrCanceled) &&
			!errors.Is(err, ErrDRMProtected) &&
			looksLikeAuthRequiredError(err.Error()) {
			return r.runOnce(ctx, status, r.cfg.Headers)
		}
		return res, err
	}

	if hasBrowserHeaders {
		res, err := r.runOnce(ctx, status, r.cfg.Headers)
		if err != nil &&
			!errors.Is(err, engine.ErrPaused) &&
			!errors.Is(err, engine.ErrCanceled) &&
			!errors.Is(err, ErrDRMProtected) &&
			ctx.Err() == nil {
			if retryRes, retryErr := r.runOnce(ctx, status, nil); retryErr == nil {
				return retryRes, nil
			}
		}
		return res, err
	}

	return r.runOnce(ctx, status, nil)
}

func (r *Runner) runOnce(ctx context.Context, status ToolStatus, headers map[string]string) (*DownloadResult, error) {
	runCtx, cancel := context.WithCancel(ctx)
	r.mu.Lock()
	r.cancelFn = cancel
	r.stopped = ""
	r.mu.Unlock()
	defer cancel()

	outTemplate := filepath.Join(r.cfg.SaveDir, "%(title)s.%(ext)s")
	if strings.TrimSpace(r.cfg.OutputPath) != "" {
		cleanOut := filepath.Clean(r.cfg.OutputPath)
		stem := strings.TrimSuffix(cleanOut, filepath.Ext(cleanOut))
		if stem != "" {
			outTemplate = stem + ".%(ext)s"
		}
	}
	progressTemplate := fmt.Sprintf(
		"download:%s%%(progress.downloaded_bytes)s|%%(progress.total_bytes)s|%%(progress.total_bytes_estimate)s|%%(progress.speed)s|%%(progress.eta)s",
		progressPrefix,
	)

	args := []string{
		"--newline",
		"--no-simulate",
		"--continue",
		"--no-mtime",
		"--no-playlist",
		"--concurrent-fragments", "4",
		"--progress-template", progressTemplate,
		"--print", "after_move:" + destPrefix + "%(filepath)s",
		"-o", outTemplate,
	}

	if r.cfg.FormatID == AudioOnlyMP3FormatID {
		args = append(args, "-f", "bestaudio/best", "-x", "--audio-format", "mp3", "--audio-quality", "0")
	} else {
		fmtID := strings.TrimSpace(r.cfg.FormatID)
		if fmtID == "" {
			fmtID = "bestvideo+bestaudio/best"
		}
		args = append(args, "-f", fmtID, "--merge-output-format", "mp4")
	}

	if status.FfmpegInstalled && status.FfmpegPath != "" {
		args = append(args, "--ffmpeg-location", filepath.Dir(status.FfmpegPath))
	}

	if cookieHeader := headerValue(headers, "Cookie"); cookieHeader != "" {
		if tmp, err := writeTempNetscapeCookies(r.cfg.PageURL, cookieHeader); err == nil && tmp != "" {
			defer os.Remove(tmp)
			args = append(args, "--cookies", tmp)
		}
	}
	if ua := headerValue(headers, "User-Agent"); ua != "" {
		args = append(args, "--user-agent", ua)
	}
	if ref := headerValue(headers, "Referer"); ref != "" {
		args = append(args, "--referer", ref)
	}

	args = append(args, r.cfg.PageURL)

	// Record existing .part files before start so Cancel only cleans newly created partials.
	beforePartials := snapshotPartials(r.cfg.SaveDir)

	cmd := exec.CommandContext(runCtx, status.YtDlpPath, args...)
	extraDirs := []string{filepath.Dir(status.YtDlpPath)}
	if status.DenoPath != "" {
		extraDirs = append(extraDirs, filepath.Dir(status.DenoPath))
	}
	if status.FfmpegPath != "" {
		extraDirs = append(extraDirs, filepath.Dir(status.FfmpegPath))
	}
	cmd.Env = buildVideoChildEnv(extraDirs...)
	configureChildCmd(cmd)

	stdoutPipe, err := cmd.StdoutPipe()
	if err != nil {
		return nil, fmt.Errorf("yt-dlp stdout pipe: %w", err)
	}
	stderrPipe, err := cmd.StderrPipe()
	if err != nil {
		return nil, fmt.Errorf("yt-dlp stderr pipe: %w", err)
	}

	if err := cmd.Start(); err != nil {
		return nil, fmt.Errorf("start yt-dlp: %w", err)
	}
	attachChildToJob(cmd)

	r.mu.Lock()
	r.cmd = cmd
	r.mu.Unlock()

	var (
		finalPath string
		stderrBuf strings.Builder
		pipeWG    sync.WaitGroup
	)

	pipeWG.Add(2)
	go func() {
		defer pipeWG.Done()
		sc := bufio.NewScanner(stdoutPipe)
		sc.Buffer(make([]byte, 64*1024), 1024*1024)
		currentStage := "downloading video"
		if r.cfg.FormatID == AudioOnlyMP3FormatID {
			currentStage = "downloading audio"
		}
		var lastDownloaded int64
		var lastTotal int64 = -1
		for sc.Scan() {
			line := strings.TrimSpace(sc.Text())
			if strings.HasPrefix(line, destPrefix) {
				finalPath = strings.TrimSpace(strings.TrimPrefix(line, destPrefix))
				continue
			}
			low := strings.ToLower(line)
			if strings.HasPrefix(low, "[download] ") && strings.HasSuffix(low, " has already been downloaded") {
				candidate := strings.TrimSpace(line[len("[download] ") : len(line)-len(" has already been downloaded")])
				if candidate != "" && finalPath == "" {
					finalPath = candidate
				}
				continue
			}
			if strings.Contains(low, "[merger]") || strings.Contains(low, "merging formats") || strings.Contains(low, "[extractaudio]") {
				currentStage = "merging"
				select {
				case r.events <- engine.ProgressEvent{
					ID:          r.cfg.ID,
					Status:      engine.StatusDownloading,
					TotalSize:   lastTotal,
					Downloaded:  lastDownloaded,
					ActiveConns: 1,
					Stage:       currentStage,
				}:
				default:
				}
				continue
			}
			if strings.HasPrefix(low, "[download] destination:") {
				if strings.Contains(low, ".m4a") || strings.Contains(low, ".opus") || strings.Contains(low, ".mp3") || strings.Contains(low, ".webm") && r.cfg.FormatID == AudioOnlyMP3FormatID {
					currentStage = "downloading audio"
				} else if currentStage == "downloading video" && lastDownloaded > 0 {
					currentStage = "downloading audio"
				} else {
					currentStage = "downloading video"
				}
				continue
			}
			if ev, ok := ParseProgressLine(r.cfg.ID, line); ok {
				ev.Stage = currentStage
				lastDownloaded = ev.Downloaded
				if ev.TotalSize > 0 {
					lastTotal = ev.TotalSize
				}
				select {
				case r.events <- ev:
				default:
				}
			}
		}
	}()
	go func() {
		defer pipeWG.Done()
		_, _ = io.Copy(&stderrBuf, io.LimitReader(stderrPipe, 64*1024))
	}()

	waitErr := cmd.Wait()
	pipeWG.Wait()

	r.mu.Lock()
	reason := r.stopped
	r.cmd = nil
	r.mu.Unlock()

	if reason == "pause" {
		return nil, engine.ErrPaused
	}
	if reason == "cancel" {
		cleanupNewPartials(r.cfg.SaveDir, beforePartials)
		return nil, engine.ErrCanceled
	}
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}

	if waitErr != nil {
		errOut := strings.TrimSpace(stderrBuf.String())
		if containsDRMMessage(errOut) {
			return nil, ErrDRMProtected
		}
		if errOut != "" {
			return nil, fmt.Errorf("yt-dlp download failed: %s", errOut)
		}
		return nil, fmt.Errorf("yt-dlp download failed: %w", waitErr)
	}

	var totalSize int64 = -1
	if finalPath != "" {
		if fi, err := os.Stat(finalPath); err == nil {
			totalSize = fi.Size()
		}
	}
	if totalSize <= 0 && strings.TrimSpace(r.cfg.OutputPath) != "" {
		if fi, err := os.Stat(r.cfg.OutputPath); err == nil && fi.Size() > 0 {
			finalPath = r.cfg.OutputPath
			totalSize = fi.Size()
		}
	}
	if totalSize <= 0 {
		errOut := strings.TrimSpace(stderrBuf.String())
		if errOut != "" {
			return nil, fmt.Errorf("yt-dlp produced an empty or missing file: %s", errOut)
		}
		return nil, errors.New("yt-dlp finished without producing a downloaded file")
	}

	return &DownloadResult{
		FilePath:  finalPath,
		TotalSize: totalSize,
	}, nil
}

// ParseProgressLine decodes one NOVADROP_PROG|... line emitted by yt-dlp's
// --progress-template into an engine.ProgressEvent.
func ParseProgressLine(id, line string) (engine.ProgressEvent, bool) {
	if !strings.HasPrefix(line, progressPrefix) {
		return engine.ProgressEvent{}, false
	}
	parts := strings.Split(strings.TrimPrefix(line, progressPrefix), "|")
	if len(parts) < 5 {
		return engine.ProgressEvent{}, false
	}

	downloaded := parseOptInt64(parts[0], 0)
	total := parseOptInt64(parts[1], -1)
	if total <= 0 {
		total = parseOptInt64(parts[2], -1)
	}
	speed := parseOptInt64(parts[3], 0)
	eta := parseOptInt64(parts[4], -1)

	return engine.ProgressEvent{
		ID:          id,
		Status:      engine.StatusDownloading,
		TotalSize:   total,
		Downloaded:  downloaded,
		SpeedBps:    speed,
		ETASeconds:  eta,
		ActiveConns: 4,
	}, true
}

func parseOptInt64(raw string, fallback int64) int64 {
	raw = strings.TrimSpace(raw)
	if raw == "" || strings.EqualFold(raw, "NA") || strings.EqualFold(raw, "none") {
		return fallback
	}
	if n, err := strconv.ParseInt(raw, 10, 64); err == nil {
		return n
	}
	if f, err := strconv.ParseFloat(raw, 64); err == nil {
		return int64(f)
	}
	return fallback
}

func snapshotPartials(dir string) map[string]bool {
	out := make(map[string]bool)
	entries, err := os.ReadDir(dir)
	if err != nil {
		return out
	}
	for _, e := range entries {
		name := e.Name()
		if isPartialVideoFile(name) {
			out[name] = true
		}
	}
	return out
}

func cleanupNewPartials(dir string, before map[string]bool) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	for _, e := range entries {
		name := e.Name()
		if !before[name] && isPartialVideoFile(name) {
			_ = os.Remove(filepath.Join(dir, name))
		}
	}
}

func isPartialVideoFile(name string) bool {
	low := strings.ToLower(name)
	return strings.HasSuffix(low, ".part") ||
		strings.HasSuffix(low, ".ytdl") ||
		strings.Contains(low, ".part-frag")
}

// IsErrNotInstalled reports whether err indicates missing external yt-dlp binary.
func IsErrNotInstalled(err error) bool {
	return errors.Is(err, ErrToolMissing)
}

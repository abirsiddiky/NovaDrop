package video

import (
	"archive/tar"
	"archive/zip"
	"bufio"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"

	"novadrop/internal/engine"
	"novadrop/internal/redact"
)

const (
	defaultConnectTimeout   = 15 * time.Second
	defaultStallTimeout     = 30 * time.Second
	defaultMaxRetries       = 3
	defaultRetryBackoff     = 1 * time.Second
	progressMinInterval     = 250 * time.Millisecond // at most 4 updates/sec
)

var (
	errChecksumMismatch = errors.New("sha256 checksum mismatch")
	errDownloadStalled  = errors.New("download stalled")
)

// DownloadOptions tunes timeouts, retries, and proxy routing for tool downloads.
type DownloadOptions struct {
	ConnectTimeout time.Duration
	StallTimeout   time.Duration
	MaxRetries     int
	RetryBackoff   time.Duration
	Proxy          string // "none" | "system" | "host:port" | "http://..."
	Transport      *http.Transport
}

func (o DownloadOptions) withDefaults() DownloadOptions {
	if o.ConnectTimeout <= 0 {
		o.ConnectTimeout = defaultConnectTimeout
	}
	if o.StallTimeout <= 0 {
		o.StallTimeout = defaultStallTimeout
	}
	if o.MaxRetries <= 0 {
		o.MaxRetries = defaultMaxRetries
	}
	if o.RetryBackoff <= 0 {
		o.RetryBackoff = defaultRetryBackoff
	}
	return o
}

// buildToolHTTPClient creates a dedicated http.Client with connect timeout and
// the app's proxy configuration. Total request timeout is intentionally unset
// because transfers are governed by the per-read stall timeout and caller ctx.
func buildToolHTTPClient(opts DownloadOptions) *http.Client {
	opts = opts.withDefaults()
	if opts.Transport != nil {
		return &http.Client{
			Transport:     opts.Transport,
			CheckRedirect: engine.NewPolicyCheckRedirect(10, nil, nil),
		}
	}

	dialer := &net.Dialer{
		Timeout:   opts.ConnectTimeout,
		KeepAlive: 30 * time.Second,
	}

	var proxyFn func(*http.Request) (*url.URL, error)
	rawProxy := strings.TrimSpace(opts.Proxy)
	switch strings.ToLower(rawProxy) {
	case "none":
		proxyFn = nil
	case "", "system":
		proxyFn = http.ProxyFromEnvironment
	default:
		proxyStr := rawProxy
		if !strings.Contains(proxyStr, "://") {
			proxyStr = "http://" + proxyStr
		}
		if parsed, err := url.Parse(proxyStr); err == nil {
			proxyFn = http.ProxyURL(parsed)
		} else {
			proxyFn = http.ProxyFromEnvironment
		}
	}

	tr := &http.Transport{
		Proxy:                 proxyFn,
		DialContext:           dialer.DialContext,
		TLSHandshakeTimeout:   opts.ConnectTimeout,
		ResponseHeaderTimeout: opts.StallTimeout,
		IdleConnTimeout:       60 * time.Second,
		ForceAttemptHTTP2:     true,
	}
	return &http.Client{
		Transport:     tr,
		CheckRedirect: engine.NewPolicyCheckRedirect(10, nil, nil),
	}
}

// downloadWithProgress downloads rawURL to destFile with a 15s connect timeout,
// 30s stall timeout, partial `.part` Range resume, 3 retries with backoff,
// optional SHA-256 verification, atomic rename, and <= 4 Hz progress callbacks.
func downloadWithProgress(
	ctx context.Context,
	rawURL, destFile, expectedSHA256 string,
	onProgress func(done, total int64),
) error {
	return downloadWithProgressOpts(
		ctx,
		rawURL,
		destFile,
		expectedSHA256,
		DownloadOptions{},
		onProgress,
	)
}

func downloadWithProgressOpts(
	ctx context.Context,
	rawURL, destFile, expectedSHA256 string,
	opts DownloadOptions,
	onProgress func(done, total int64),
) error {
	opts = opts.withDefaults()
	client := buildToolHTTPClient(opts)

	if err := os.MkdirAll(filepath.Dir(destFile), 0o755); err != nil {
		return fmt.Errorf("create destination folder: %w", err)
	}

	partPath := destFile + ".part"
	expectedSHA256 = strings.ToLower(strings.TrimSpace(expectedSHA256))

	var lastErr error
	for attempt := 1; attempt <= opts.MaxRetries; attempt++ {
		if ctx.Err() != nil {
			return ctx.Err()
		}

		err := downloadAttempt(ctx, client, rawURL, partPath, opts.StallTimeout, onProgress)
		if err == nil {
			if expectedSHA256 != "" {
				actualSHA, hashErr := hashFileSHA256(partPath)
				if hashErr != nil {
					_ = os.Remove(partPath)
					return fmt.Errorf("verify SHA-256: %w", hashErr)
				}
				if !strings.EqualFold(actualSHA, expectedSHA256) {
					_ = os.Remove(partPath)
					return fmt.Errorf("Downloaded file failed SHA-256 verification. Please retry (%w: got %s, want %s)", errChecksumMismatch, actualSHA, expectedSHA256)
				}
			}

			if err := atomicReplaceFile(partPath, destFile); err != nil {
				_ = os.Remove(partPath)
				return fmt.Errorf("finalize downloaded file: %w", err)
			}
			return nil
		}

		lastErr = err
		if errors.Is(err, context.Canceled) || errors.Is(ctx.Err(), context.Canceled) {
			return context.Canceled
		}
		// Never retry HTTP 4xx client errors except 408/429.
		var httpErr httpStatusError
		if errors.As(err, &httpErr) && httpErr.status >= 400 && httpErr.status < 500 &&
			httpErr.status != http.StatusRequestTimeout && httpErr.status != http.StatusTooManyRequests {
			return formatDownloadError(rawURL, err, opts.StallTimeout)
		}

		if attempt < opts.MaxRetries {
			backoff := opts.RetryBackoff << (attempt - 1)
			timer := time.NewTimer(backoff)
			select {
			case <-ctx.Done():
				timer.Stop()
				return ctx.Err()
			case <-timer.C:
			}
		}
	}

	return formatDownloadError(rawURL, lastErr, opts.StallTimeout)
}

type httpStatusError struct {
	status int
}

func (e httpStatusError) Error() string {
	return fmt.Sprintf("HTTP %d", e.status)
}

func downloadAttempt(
	ctx context.Context,
	client *http.Client,
	rawURL, partPath string,
	stallTimeout time.Duration,
	onProgress func(done, total int64),
) error {
	var existingSize int64
	if fi, err := os.Stat(partPath); err == nil && !fi.IsDir() {
		existingSize = fi.Size()
	}

	reqCtx, cancelReq := context.WithCancel(ctx)
	defer cancelReq()

	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, rawURL, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "NovaDrop/1.0")
	if existingSize > 0 {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-", existingSize))
	}

	resp, err := client.Do(req)
	if err != nil {
		return err
	}

	// If server rejected the range (416), truncate partial file and retry fresh.
	if resp.StatusCode == http.StatusRequestedRangeNotSatisfiable && existingSize > 0 {
		_ = resp.Body.Close()
		_ = os.Remove(partPath)
		return downloadAttempt(ctx, client, rawURL, partPath, stallTimeout, onProgress)
	}

	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusPartialContent {
		_ = resp.Body.Close()
		return httpStatusError{status: resp.StatusCode}
	}

	var (
		fileFlags int
		offset    int64
		totalSize int64 = -1
	)
	if resp.StatusCode == http.StatusPartialContent && existingSize > 0 {
		fileFlags = os.O_WRONLY | os.O_APPEND | os.O_CREATE
		offset = existingSize
		if crTotal := parseContentRangeTotal(resp.Header.Get("Content-Range")); crTotal > 0 {
			totalSize = crTotal
		} else if resp.ContentLength > 0 {
			totalSize = existingSize + resp.ContentLength
		}
	} else {
		fileFlags = os.O_WRONLY | os.O_CREATE | os.O_TRUNC
		offset = 0
		if resp.ContentLength > 0 {
			totalSize = resp.ContentLength
		}
	}

	f, err := os.OpenFile(partPath, fileFlags, 0o644)
	if err != nil {
		_ = resp.Body.Close()
		return err
	}

	// Stall watchdog: cancels reqCtx and closes resp.Body if no bytes arrive
	// within stallTimeout.
	var (
		stalledMu sync.Mutex
		stalled   bool
	)
	watchdog := time.AfterFunc(stallTimeout, func() {
		stalledMu.Lock()
		stalled = true
		stalledMu.Unlock()
		cancelReq()
		_ = resp.Body.Close()
	})
	defer func() {
		watchdog.Stop()
		_ = resp.Body.Close()
	}()

	buf := make([]byte, 64*1024)
	done := offset
	lastEmit := time.Time{}

	emit := func(force bool) {
		if onProgress == nil {
			return
		}
		now := time.Now()
		if force || lastEmit.IsZero() || now.Sub(lastEmit) >= progressMinInterval {
			lastEmit = now
			onProgress(done, totalSize)
		}
	}
	if done > 0 {
		emit(true)
	}

	for {
		n, readErr := resp.Body.Read(buf)
		if n > 0 {
			watchdog.Reset(stallTimeout)
			if _, wErr := f.Write(buf[:n]); wErr != nil {
				_ = f.Close()
				return wErr
			}
			done += int64(n)
			emit(false)
		}
		if readErr == io.EOF {
			break
		}
		if readErr != nil {
			_ = f.Close()
			stalledMu.Lock()
			wasStalled := stalled
			stalledMu.Unlock()
			if wasStalled {
				return fmt.Errorf("%w: no data received for %s", errDownloadStalled, stallTimeout)
			}
			return readErr
		}
	}

	if err := f.Close(); err != nil {
		return err
	}
	if totalSize > 0 && done < totalSize {
		return io.ErrUnexpectedEOF
	}
	emit(true)
	return nil
}

func parseContentRangeTotal(hdr string) int64 {
	// Expected format: "bytes 100-199/200"
	_, after, ok := strings.Cut(strings.TrimSpace(hdr), "/")
	if !ok || after == "*" {
		return -1
	}
	v, err := strconv.ParseInt(strings.TrimSpace(after), 10, 64)
	if err != nil || v <= 0 {
		return -1
	}
	return v
}

func hashFileSHA256(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

func atomicReplaceFile(srcPart, dstPath string) error {
	if runtime.GOOS == "windows" {
		// Windows Rename fails if destination already exists; remove best-effort first.
		_ = os.Remove(dstPath)
	}
	return os.Rename(srcPart, dstPath)
}

func formatDownloadError(rawURL string, err error, stallTimeout time.Duration) error {
	if err == nil {
		return nil
	}
	if errors.Is(err, context.Canceled) {
		return context.Canceled
	}
	if errors.Is(err, errChecksumMismatch) {
		return fmt.Errorf("Downloaded file failed SHA-256 verification. Please retry.")
	}

	host := "download server"
	if u, parseErr := url.Parse(rawURL); parseErr == nil && u.Hostname() != "" {
		host = u.Hostname()
	}

	sec := int(stallTimeout.Seconds())
	if sec < 1 {
		sec = 1
	}

	if errors.Is(err, errDownloadStalled) || errors.Is(err, context.DeadlineExceeded) {
		return fmt.Errorf("Cannot reach %s (timeout after %d s). Check your internet connection or proxy.", host, sec)
	}
	var netErr net.Error
	if errors.As(err, &netErr) {
		if netErr.Timeout() {
			return fmt.Errorf("Cannot reach %s (timeout after %d s). Check your internet connection or proxy.", host, sec)
		}
		return fmt.Errorf("Cannot reach %s (%s). Check your internet connection or proxy.", host, redact.Error(err))
	}
	var httpErr httpStatusError
	if errors.As(err, &httpErr) {
		return fmt.Errorf("%s returned HTTP %d. Please try again later.", host, httpErr.status)
	}
	return fmt.Errorf("Download from %s failed: %s", host, redact.Error(err))
}

func fetchNamedSHA256Opts(
	ctx context.Context,
	checksumURL, targetAsset string,
	opts DownloadOptions,
) (string, error) {
	opts = opts.withDefaults()
	client := buildToolHTTPClient(opts)

	reqCtx, cancel := context.WithTimeout(ctx, opts.StallTimeout)
	defer cancel()

	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, checksumURL, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", "NovaDrop/1.0")
	resp, err := client.Do(req)
	if err != nil {
		return "", formatDownloadError(checksumURL, err, opts.StallTimeout)
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", formatDownloadError(checksumURL, httpStatusError{status: resp.StatusCode}, opts.StallTimeout)
	}

	scanner := bufio.NewScanner(io.LimitReader(resp.Body, 1024*1024))
	for scanner.Scan() {
		fields := strings.Fields(scanner.Text())
		if len(fields) >= 2 {
			name := strings.TrimPrefix(fields[1], "*")
			name = filepath.Base(strings.ReplaceAll(name, "\\", "/"))
			if strings.EqualFold(name, targetAsset) && len(fields[0]) == 64 {
				return strings.ToLower(fields[0]), nil
			}
		}
	}
	if err := scanner.Err(); err != nil {
		return "", formatDownloadError(checksumURL, err, opts.StallTimeout)
	}
	return "", fmt.Errorf("checksum entry for %s not found in %s", targetAsset, checksumURL)
}

// extractFfmpegFromZip extracts ONLY bin/ffmpeg.exe and bin/ffprobe.exe from
// the yt-dlp FFmpeg-Builds zip archive atomically into toolsDir.
func extractFfmpegFromZip(zipPath, toolsDir string) error {
	zr, err := zip.OpenReader(zipPath)
	if err != nil {
		return fmt.Errorf("open ffmpeg archive: %w", err)
	}
	defer zr.Close()

	extractedFfmpeg := false
	for _, f := range zr.File {
		if f.FileInfo().IsDir() {
			continue
		}
		norm := strings.ToLower(strings.ReplaceAll(f.Name, "\\", "/"))
		base := filepath.Base(norm)
		if base != "ffmpeg.exe" && base != "ffprobe.exe" {
			continue
		}
		// Require binary to reside inside a bin/ subdirectory (or top-level fallback).
		if strings.Contains(norm, "/") && !strings.Contains("/"+norm, "/bin/") {
			continue
		}

		rc, err := f.Open()
		if err != nil {
			return err
		}

		dst := filepath.Join(toolsDir, base)
		partDst := dst + ".part"
		out, err := os.OpenFile(partDst, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o755)
		if err != nil {
			_ = rc.Close()
			return err
		}
		_, copyErr := io.Copy(out, rc)
		closeErr := out.Close()
		_ = rc.Close()
		if copyErr != nil {
			_ = os.Remove(partDst)
			return copyErr
		}
		if closeErr != nil {
			_ = os.Remove(partDst)
			return closeErr
		}
		if err := atomicReplaceFile(partDst, dst); err != nil {
			_ = os.Remove(partDst)
			return err
		}
		if base == "ffmpeg.exe" {
			extractedFfmpeg = true
		}
	}
	if !extractedFfmpeg {
		return errors.New("bin/ffmpeg.exe not found inside archive")
	}
	return nil
}

// extractFfmpegFromTarXz streams a .tar.xz archive through `xz -dc` and
// extracts ONLY bin/ffmpeg and bin/ffprobe atomically into toolsDir with 0755.
func extractFfmpegFromTarXz(ctx context.Context, archivePath, toolsDir string) error {
	xzBin, err := exec.LookPath("xz")
	if err != nil {
		return fmt.Errorf("xz tool not found in PATH to extract %s: %w", filepath.Base(archivePath), err)
	}
	cmd := exec.CommandContext(ctx, xzBin, "-dc", archivePath)
	configureChildCmd(cmd)
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return fmt.Errorf("xz stdout pipe: %w", err)
	}
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("start xz: %w", err)
	}

	tr := tar.NewReader(stdout)
	extractedFfmpeg := false
	var extractErr error
	for {
		hdr, nextErr := tr.Next()
		if errors.Is(nextErr, io.EOF) {
			break
		}
		if nextErr != nil {
			extractErr = fmt.Errorf("read ffmpeg tar archive: %w", nextErr)
			break
		}
		if hdr.Typeflag != tar.TypeReg {
			continue
		}
		norm := strings.ToLower(strings.ReplaceAll(hdr.Name, "\\", "/"))
		base := filepath.Base(norm)
		if base != "ffmpeg" && base != "ffprobe" {
			continue
		}
		if strings.Contains(norm, "/") && !strings.Contains("/"+norm, "/bin/") {
			continue
		}
		dst := filepath.Join(toolsDir, base)
		partDst := dst + ".part"
		out, openErr := os.OpenFile(partDst, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o755)
		if openErr != nil {
			extractErr = openErr
			break
		}
		_, copyErr := io.Copy(out, tr)
		closeErr := out.Close()
		if copyErr != nil {
			_ = os.Remove(partDst)
			extractErr = copyErr
			break
		}
		if closeErr != nil {
			_ = os.Remove(partDst)
			extractErr = closeErr
			break
		}
		_ = os.Chmod(partDst, 0o755)
		if err := atomicReplaceFile(partDst, dst); err != nil {
			_ = os.Remove(partDst)
			extractErr = err
			break
		}
		if base == "ffmpeg" {
			extractedFfmpeg = true
		}
	}

	_, _ = io.Copy(io.Discard, stdout)
	waitErr := cmd.Wait()
	if extractErr != nil {
		return extractErr
	}
	if waitErr != nil && !extractedFfmpeg {
		return fmt.Errorf("decompress ffmpeg archive: %w", waitErr)
	}
	if !extractedFfmpeg {
		return errors.New("bin/ffmpeg not found inside archive")
	}
	return nil
}

// extractSingleBinaryFromZip extracts targetBinary (e.g. "deno") from a zip
// archive atomically into toolsDir with executable permissions.
func extractSingleBinaryFromZip(zipPath, toolsDir, targetBinary string) error {
	zr, err := zip.OpenReader(zipPath)
	if err != nil {
		return fmt.Errorf("open %s archive: %w", targetBinary, err)
	}
	defer zr.Close()

	want := strings.ToLower(strings.TrimSpace(targetBinary))
	for _, f := range zr.File {
		if f.FileInfo().IsDir() {
			continue
		}
		norm := strings.ToLower(strings.ReplaceAll(f.Name, "\\", "/"))
		base := filepath.Base(norm)
		if base != want {
			continue
		}
		rc, err := f.Open()
		if err != nil {
			return err
		}
		dst := filepath.Join(toolsDir, targetBinary)
		partDst := dst + ".part"
		out, err := os.OpenFile(partDst, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o755)
		if err != nil {
			_ = rc.Close()
			return err
		}
		_, copyErr := io.Copy(out, rc)
		closeErr := out.Close()
		_ = rc.Close()
		if copyErr != nil {
			_ = os.Remove(partDst)
			return copyErr
		}
		if closeErr != nil {
			_ = os.Remove(partDst)
			return closeErr
		}
		_ = os.Chmod(partDst, 0o755)
		if err := atomicReplaceFile(partDst, dst); err != nil {
			_ = os.Remove(partDst)
			return err
		}
		return nil
	}
	return fmt.Errorf("%s not found inside archive", targetBinary)
}

// InstallSingleTool installs one tool (trying Primary then Mirrors) into
// toolsDir with progress, verifying, and extraction stage callbacks.
func InstallSingleTool(
	ctx context.Context,
	source ToolSource,
	toolsDir string,
	opts DownloadOptions,
	onStage func(state string, done, total int64),
) error {
	if err := os.MkdirAll(toolsDir, 0o755); err != nil {
		return fmt.Errorf("create tools folder: %w", err)
	}

	archiveFmt := source.EffectiveArchiveFormat()
	endpoints := source.AllEndpoints()
	var lastErr error
	for _, ep := range endpoints {
		if ctx.Err() != nil {
			return ctx.Err()
		}

		var expectedSHA string
		if ep.ChecksumURL != "" {
			if onStage != nil {
				onStage("verifying", 0, 0)
			}
			sha, err := fetchNamedSHA256Opts(ctx, ep.ChecksumURL, source.AssetName, opts)
			if err != nil {
				lastErr = err
				continue
			}
			expectedSHA = sha
		}

		var destFile string
		if archiveFmt != "" {
			destFile = filepath.Join(toolsDir, "."+source.AssetName)
		} else {
			destFile = filepath.Join(toolsDir, source.EffectiveBinaryName())
		}

		if onStage != nil {
			onStage("downloading", 0, -1)
		}
		err := downloadWithProgressOpts(ctx, ep.URL, destFile, expectedSHA, opts, func(done, total int64) {
			if onStage != nil {
				onStage("downloading", done, total)
			}
		})
		if err != nil {
			lastErr = err
			if errors.Is(err, context.Canceled) {
				return context.Canceled
			}
			continue
		}

		if archiveFmt != "" {
			if onStage != nil {
				onStage("extracting", 0, 0)
			}
			var extractErr error
			switch {
			case archiveFmt == "tar.xz" && source.Tool == "ffmpeg":
				extractErr = extractFfmpegFromTarXz(ctx, destFile, toolsDir)
			case archiveFmt == "zip" && source.Tool == "ffmpeg":
				extractErr = extractFfmpegFromZip(destFile, toolsDir)
			case archiveFmt == "zip":
				extractErr = extractSingleBinaryFromZip(destFile, toolsDir, source.EffectiveBinaryName())
			default:
				extractErr = fmt.Errorf("unsupported archive format %q for %s", archiveFmt, source.Tool)
			}
			_ = os.Remove(destFile)
			if extractErr != nil {
				lastErr = extractErr
				continue
			}
		} else if runtime.GOOS != "windows" {
			_ = os.Chmod(destFile, 0o755)
		}

		invalidateVersionCache()
		return nil
	}

	if lastErr != nil {
		return lastErr
	}
	return fmt.Errorf("no download sources configured for %s", source.Tool)
}

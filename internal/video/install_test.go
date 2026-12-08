package video

import (
	"archive/zip"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func sha256Hex(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

func TestDownloadWithProgress_ValidSHA256(t *testing.T) {
	payload := bytes.Repeat([]byte("NovaDropToolBinaryPayload0123456789"), 2048) // ~70 KB
	wantHash := sha256Hex(payload)

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", strconv.Itoa(len(payload)))
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write(payload)
	}))
	defer srv.Close()

	dest := filepath.Join(t.TempDir(), "yt-dlp.exe")
	var lastDone, lastTotal int64
	var callbacks int
	err := downloadWithProgressOpts(
		context.Background(),
		srv.URL+"/yt-dlp.exe",
		dest,
		wantHash,
		DownloadOptions{
			ConnectTimeout: 5 * time.Second,
			StallTimeout:   5 * time.Second,
			MaxRetries:     2,
			RetryBackoff:   10 * time.Millisecond,
		},
		func(done, total int64) {
			callbacks++
			lastDone = done
			lastTotal = total
		},
	)
	if err != nil {
		t.Fatalf("downloadWithProgressOpts failed: %v", err)
	}

	got, err := os.ReadFile(dest)
	if err != nil {
		t.Fatalf("read dest: %v", err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatalf("downloaded bytes mismatch: got %d bytes, want %d", len(got), len(payload))
	}
	if _, err := os.Stat(dest + ".part"); !os.IsNotExist(err) {
		t.Fatalf(".part file should be renamed/removed after completion")
	}
	if callbacks == 0 || lastDone != int64(len(payload)) || lastTotal != int64(len(payload)) {
		t.Fatalf("progress callbacks invalid: count=%d lastDone=%d lastTotal=%d want=%d", callbacks, lastDone, lastTotal, len(payload))
	}
}

func TestDownloadWithProgress_WrongChecksumDeletesFile(t *testing.T) {
	payload := []byte("corrupted binary content")
	wrongHash := strings.Repeat("a", 64)

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", strconv.Itoa(len(payload)))
		_, _ = w.Write(payload)
	}))
	defer srv.Close()

	dest := filepath.Join(t.TempDir(), "yt-dlp.exe")
	err := downloadWithProgressOpts(
		context.Background(),
		srv.URL+"/yt-dlp.exe",
		dest,
		wrongHash,
		DownloadOptions{
			ConnectTimeout: 5 * time.Second,
			StallTimeout:   5 * time.Second,
			MaxRetries:     3,
			RetryBackoff:   10 * time.Millisecond,
		},
		nil,
	)
	if err == nil {
		t.Fatalf("expected checksum mismatch error, got nil")
	}
	if !errors.Is(err, errChecksumMismatch) {
		t.Fatalf("expected errChecksumMismatch, got: %v", err)
	}
	if _, statErr := os.Stat(dest); !os.IsNotExist(statErr) {
		t.Fatalf("destination file must not exist after checksum failure")
	}
	if _, statErr := os.Stat(dest + ".part"); !os.IsNotExist(statErr) {
		t.Fatalf(".part file must be deleted after checksum failure")
	}
}

func TestDownloadWithProgress_StallTimeout(t *testing.T) {
	release := make(chan struct{})
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", "100000")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("initial chunk"))
		if fl, ok := w.(http.Flusher); ok {
			fl.Flush()
		}
		select {
		case <-r.Context().Done():
		case <-release:
		}
	}))
	defer func() {
		close(release)
		srv.Close()
	}()

	dest := filepath.Join(t.TempDir(), "stalled.bin")
	start := time.Now()
	err := downloadWithProgressOpts(
		context.Background(),
		srv.URL+"/stalled.bin",
		dest,
		"",
		DownloadOptions{
			ConnectTimeout: 2 * time.Second,
			StallTimeout:   250 * time.Millisecond,
			MaxRetries:     1,
			RetryBackoff:   10 * time.Millisecond,
		},
		nil,
	)
	elapsed := time.Since(start)
	if err == nil {
		t.Fatalf("expected stall timeout error, got nil")
	}
	if !strings.Contains(strings.ToLower(err.Error()), "timeout") {
		t.Fatalf("expected human timeout message, got: %v", err)
	}
	if elapsed > 3*time.Second {
		t.Fatalf("stall timeout took too long: %s", elapsed)
	}
}

func TestDownloadWithProgress_ResumesAfterMidwayDrop(t *testing.T) {
	payload := bytes.Repeat([]byte("ABCDEFGHIJKLMNOPQRSTUVWXYZ012345"), 2048) // 64 KB
	wantHash := sha256Hex(payload)
	half := len(payload) / 2

	var requests atomic.Int32
	var sawRange atomic.Bool

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		reqNum := requests.Add(1)
		rangeHdr := r.Header.Get("Range")
		if reqNum == 1 {
			// Write only the first half, flush, and abruptly close the raw TCP socket.
			hj, ok := w.(http.Hijacker)
			if !ok {
				http.Error(w, "hijack unsupported", http.StatusInternalServerError)
				return
			}
			conn, buf, err := hj.Hijack()
			if err != nil {
				return
			}
			header := fmt.Sprintf(
				"HTTP/1.1 200 OK\r\nContent-Length: %d\r\nAccept-Ranges: bytes\r\n\r\n",
				len(payload),
			)
			_, _ = buf.WriteString(header)
			_, _ = buf.Write(payload[:half])
			_ = buf.Flush()
			_ = conn.Close()
			return
		}

		if strings.HasPrefix(rangeHdr, "bytes=") {
			sawRange.Store(true)
			startStr := strings.TrimSuffix(strings.TrimPrefix(rangeHdr, "bytes="), "-")
			offset, err := strconv.Atoi(startStr)
			if err != nil || offset < 0 || offset >= len(payload) {
				w.WriteHeader(http.StatusRequestedRangeNotSatisfiable)
				return
			}
			w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", offset, len(payload)-1, len(payload)))
			w.Header().Set("Content-Length", strconv.Itoa(len(payload)-offset))
			w.WriteHeader(http.StatusPartialContent)
			_, _ = w.Write(payload[offset:])
			return
		}

		w.Header().Set("Content-Length", strconv.Itoa(len(payload)))
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write(payload)
	}))
	defer srv.Close()

	dest := filepath.Join(t.TempDir(), "ffmpeg.zip")
	err := downloadWithProgressOpts(
		context.Background(),
		srv.URL+"/ffmpeg.zip",
		dest,
		wantHash,
		DownloadOptions{
			ConnectTimeout: 5 * time.Second,
			StallTimeout:   5 * time.Second,
			MaxRetries:     3,
			RetryBackoff:   15 * time.Millisecond,
		},
		nil,
	)
	if err != nil {
		t.Fatalf("download with resume failed: %v", err)
	}
	if requests.Load() < 2 {
		t.Fatalf("expected at least 2 HTTP requests, got %d", requests.Load())
	}
	if !sawRange.Load() {
		t.Fatalf("expected retry request to include Range header")
	}
	got, err := os.ReadFile(dest)
	if err != nil {
		t.Fatalf("read resumed dest: %v", err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatalf("resumed content mismatch: got %d bytes, want %d", len(got), len(payload))
	}
}

func TestExtractFfmpegFromZip_ExtractsOnlyBinExecutables(t *testing.T) {
	tmp := t.TempDir()
	zipPath := filepath.Join(tmp, "ffmpeg.zip")
	zf, err := os.Create(zipPath)
	if err != nil {
		t.Fatal(err)
	}
	zw := zip.NewWriter(zf)
	files := map[string]string{
		"ffmpeg-master-latest-win64-gpl/bin/ffmpeg.exe":  "FAKE_FFMPEG",
		"ffmpeg-master-latest-win64-gpl/bin/ffprobe.exe": "FAKE_FFPROBE",
		"ffmpeg-master-latest-win64-gpl/bin/ffplay.exe":  "SHOULD_NOT_EXTRACT",
		"ffmpeg-master-latest-win64-gpl/LICENSE.txt":     "GPL",
	}
	for name, body := range files {
		w, err := zw.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := w.Write([]byte(body)); err != nil {
			t.Fatal(err)
		}
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	if err := zf.Close(); err != nil {
		t.Fatal(err)
	}

	toolsDir := filepath.Join(tmp, "tools")
	if err := os.MkdirAll(toolsDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := extractFfmpegFromZip(zipPath, toolsDir); err != nil {
		t.Fatalf("extractFfmpegFromZip: %v", err)
	}

	for _, name := range []string{"ffmpeg.exe", "ffprobe.exe"} {
		if _, err := os.Stat(filepath.Join(toolsDir, name)); err != nil {
			t.Fatalf("expected %s to be extracted: %v", name, err)
		}
	}
	for _, skipped := range []string{"ffplay.exe", "LICENSE.txt"} {
		if _, err := os.Stat(filepath.Join(toolsDir, skipped)); !os.IsNotExist(err) {
			t.Fatalf("unexpected file extracted: %s", skipped)
		}
	}
}

func TestWriteTempNetscapeCookies_SatisfiesCookieJarInvariant(t *testing.T) {
	cookieFile, err := writeTempNetscapeCookies("https://www.youtube.com/watch?v=Bzm2XpYwsGM", "PREF=tz=UTC; SID=abc123")
	if err != nil {
		t.Fatalf("writeTempNetscapeCookies: %v", err)
	}
	defer os.Remove(cookieFile)

	raw, err := os.ReadFile(cookieFile)
	if err != nil {
		t.Fatalf("read cookie file: %v", err)
	}
	lines := strings.Split(strings.TrimSpace(string(raw)), "\n")
	if len(lines) != 3 || lines[0] != "# Netscape HTTP Cookie File" {
		t.Fatalf("unexpected Netscape cookie file:\n%s", string(raw))
	}
	for _, line := range lines[1:] {
		cols := strings.Split(line, "\t")
		if len(cols) != 7 {
			t.Fatalf("expected 7 columns, got %d in %q", len(cols), line)
		}
		// Python http.cookiejar asserts domain_specified == domain.startswith(".")
		wantFlag := "FALSE"
		if strings.HasPrefix(cols[0], ".") {
			wantFlag = "TRUE"
		}
		if cols[1] != wantFlag {
			t.Fatalf("domain=%q has include_subdomains=%q, want %q", cols[0], cols[1], wantFlag)
		}
	}
}

package video

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"novadrop/internal/engine"
)

const fakeYtDlpSource = `package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

func main() {
	args := os.Args[1:]
	var dumpJSON bool
	var outTemplate string
	var pageURL string
	var cookiesPath string

	for i := 0; i < len(args); i++ {
		switch args[i] {
		case "--dump-single-json":
			dumpJSON = true
		case "-o":
			if i+1 < len(args) {
				i++
				outTemplate = args[i]
			}
		case "--cookies":
			if i+1 < len(args) {
				i++
				cookiesPath = args[i]
			}
		default:
			if !strings.HasPrefix(args[i], "-") {
				pageURL = args[i]
			}
		}
	}

	if cookiesPath != "" {
		if _, err := os.Stat(cookiesPath); err != nil {
			fmt.Fprintln(os.Stderr, "missing cookie file")
			os.Exit(2)
		}
	}

	if strings.Contains(pageURL, "drm-video") {
		fmt.Fprintln(os.Stderr, "ERROR: This video is DRM protected")
		os.Exit(1)
	}

	if dumpJSON {
		fmt.Println(` + "`" + `{
			"title": "Sample Test Clip",
			"thumbnail": "https://img.example.com/thumb.jpg",
			"formats": [
				{"format_id": "251", "ext": "webm", "vcodec": "none", "acodec": "opus", "filesize": 1000000},
				{"format_id": "18", "ext": "mp4", "height": 360, "vcodec": "avc1", "acodec": "mp4a", "filesize": 5000000},
				{"format_id": "137", "ext": "mp4", "height": 1080, "vcodec": "avc1", "acodec": "none", "filesize": 20000000},
				{"format_id": "999", "ext": "mp4", "height": 2160, "vcodec": "vp9", "acodec": "none", "has_drm": true}
			]
		}` + "`" + `)
		return
	}

	dir := filepath.Dir(outTemplate)
	dest := filepath.Join(dir, "Sample Test Clip.mp4")

	if strings.Contains(pageURL, "slow-pause") {
		part := dest + ".part"
		_ = os.WriteFile(part, []byte("partial"), 0o644)
		fmt.Println("NOVADROP_PROG|500000|2000000|2000000|250000|6")
		time.Sleep(10 * time.Second)
		return
	}

	fmt.Println("NOVADROP_PROG|1000000|2000000|2000000|1000000|1")
	fmt.Println("NOVADROP_PROG|2000000|2000000|2000000|1000000|0")
	_ = os.WriteFile(dest, []byte("fake-mp4-video-content"), 0o644)
	fmt.Println("NOVADROP_DEST|" + dest)
}
`

func buildFakeYtDlp(t *testing.T) string {
	t.Helper()
	toolsDir := t.TempDir()
	srcDir := t.TempDir()
	srcPath := filepath.Join(srcDir, "main.go")
	if err := os.WriteFile(srcPath, []byte(fakeYtDlpSource), 0o644); err != nil {
		t.Fatal(err)
	}
	binName := "yt-dlp"
	if runtime.GOOS == "windows" {
		binName += ".exe"
	}
	binPath := filepath.Join(toolsDir, binName)
	cmd := exec.Command("go", "build", "-o", binPath, srcPath)
	cmd.Env = append(os.Environ(), "CGO_ENABLED=0")
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("build fake yt-dlp: %v\n%s", err, string(out))
	}
	return toolsDir
}

func TestVideo_AnalyzeAndDRM(t *testing.T) {
	toolsDir := buildFakeYtDlp(t)

	res, err := Analyze(
		context.Background(),
		toolsDir,
		"https://video.example.com/watch?v=123",
		map[string]string{"Cookie": "session=abc123", "User-Agent": "TestUA"},
	)
	if err != nil {
		t.Fatalf("Analyze failed: %v", err)
	}
	if res.Title != "Sample Test Clip" {
		t.Errorf("Title = %q, want Sample Test Clip", res.Title)
	}
	if res.Thumbnail != "https://img.example.com/thumb.jpg" {
		t.Errorf("Thumbnail = %q", res.Thumbnail)
	}
	// DRM format (2160p) must be filtered out; 1080p, 360p, and audio:mp3 remain.
	if len(res.Formats) != 3 {
		t.Fatalf("expected 3 clean formats (1080p, 360p, audio:mp3), got %+v", res.Formats)
	}
	if res.Formats[0].Height != 1080 || res.Formats[0].ID != "137+bestaudio/best" {
		t.Errorf("unexpected top format: %+v", res.Formats[0])
	}
	if res.Formats[2].ID != AudioOnlyMP3FormatID {
		t.Errorf("expected audio:mp3 last, got %+v", res.Formats[2])
	}

	// DRM video returns ErrDRMProtected.
	_, err = Analyze(context.Background(), toolsDir, "https://video.example.com/drm-video", nil)
	if !errors.Is(err, ErrDRMProtected) {
		t.Fatalf("expected ErrDRMProtected, got %v", err)
	}
}

func TestVideo_DownloadProgressAndCancelCleanup(t *testing.T) {
	toolsDir := buildFakeYtDlp(t)
	saveDir := t.TempDir()

	runner := NewRunner(DownloadConfig{
		ID:               "vid-1",
		PageURL:          "https://video.example.com/watch?v=123",
		FormatID:         "137+bestaudio/best",
		SaveDir:          saveDir,
		ToolsDirOverride: toolsDir,
	})

	res, err := runner.Run(context.Background())
	if err != nil {
		t.Fatalf("Run failed: %v", err)
	}
	if res.FilePath == "" || res.TotalSize <= 0 {
		t.Fatalf("unexpected download result: %+v", res)
	}

	// Verify progress events were emitted.
	var sawProgress bool
	for {
		select {
		case ev := <-runner.Events():
			if ev.ID == "vid-1" && ev.Downloaded > 0 && ev.TotalSize == 2000000 {
				sawProgress = true
			}
		default:
			goto doneDrain
		}
	}
doneDrain:
	if !sawProgress {
		t.Fatal("expected parsed ProgressEvent from fake yt-dlp")
	}

	// Verify Cancel kills process and cleans up newly created .part files.
	cancelDir := t.TempDir()
	cancelRunner := NewRunner(DownloadConfig{
		ID:               "vid-cancel",
		PageURL:          "https://video.example.com/slow-pause",
		FormatID:         "18",
		SaveDir:          cancelDir,
		ToolsDirOverride: toolsDir,
	})
	errCh := make(chan error, 1)
	go func() {
		_, runErr := cancelRunner.Run(context.Background())
		errCh <- runErr
	}()

	select {
	case <-cancelRunner.Events():
		cancelRunner.Cancel()
	case <-time.After(5 * time.Second):
		cancelRunner.Cancel()
		t.Fatal("timed out waiting for progress before cancel")
	}

	if err := <-errCh; !errors.Is(err, engine.ErrCanceled) {
		t.Fatalf("expected ErrCanceled, got %v", err)
	}
	entries, _ := os.ReadDir(cancelDir)
	for _, e := range entries {
		if isPartialVideoFile(e.Name()) {
			t.Errorf("expected partial file %q to be deleted on cancel", e.Name())
		}
	}
}

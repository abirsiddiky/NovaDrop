package video

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func buildArgRecordingYtDlp(t *testing.T, dir string, failWithCookies bool) string {
	t.Helper()
	src := filepath.Join(dir, "fake_ytdlp.go")
	failFlag := "false"
	if failWithCookies {
		failFlag = "true"
	}
	code := `package main
import (
	"fmt"
	"os"
	"strings"
)
func main() {
	hasCookies := false
	hasUA := false
	for _, a := range os.Args[1:] {
		if a == "--cookies" { hasCookies = true }
		if a == "--user-agent" { hasUA = true }
	}
	if ` + failFlag + ` && (hasCookies || hasUA) {
		fmt.Fprintln(os.Stderr, "ERROR: [youtube] Bzm2XpYwsGM: Requested format is not available. Use --list-formats for a list of available formats")
		os.Exit(1)
	}
	if strings.Contains(os.Args[len(os.Args)-1], "members-only") && !hasCookies {
		fmt.Fprintln(os.Stderr, "ERROR: [youtube] xyz: Sign in to confirm your age")
		os.Exit(1)
	}
	fmt.Print(` + "`" + `{"title":"Demo Video","thumbnail":"","formats":[{"format_id":"137","ext":"mp4","height":1080,"vcodec":"avc1","acodec":"none","filesize":50000000},{"format_id":"140","ext":"m4a","height":0,"vcodec":"none","acodec":"mp4a","filesize":4000000}]}` + "`" + `)
}
`
	if err := os.WriteFile(src, []byte(code), 0o644); err != nil {
		t.Fatal(err)
	}
	outName := "yt-dlp"
	if runtime.GOOS == "windows" {
		outName += ".exe"
	}
	outPath := filepath.Join(dir, outName)
	cmd := exec.Command("go", "build", "-o", outPath, src)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("build fake yt-dlp: %v\n%s", err, string(out))
	}
	return outPath
}

func TestAnalyze_YouTubeSkipsBrowserCookiesFirstAndFallsBackWhenAuthNeeded(t *testing.T) {
	toolsDir := t.TempDir()
	_ = buildArgRecordingYtDlp(t, toolsDir, true)

	browserHeaders := map[string]string{
		"Cookie":     "SID=abc; HSID=def",
		"User-Agent": "Mozilla/5.0 Chrome/131.0",
		"Referer":    "https://www.youtube.com/watch?v=Bzm2XpYwsGM",
	}

	// 1. Public YouTube video with browser cookies/UA -> succeeds because clean yt-dlp runs first.
	res, err := Analyze(context.Background(), toolsDir, "https://www.youtube.com/watch?v=Bzm2XpYwsGM", browserHeaders)
	if err != nil {
		t.Fatalf("Analyze public YouTube with browser headers failed: %v", err)
	}
	if res.Title != "Demo Video" || len(res.Formats) < 2 {
		t.Fatalf("unexpected analyze result: %+v", res)
	}

	// 2. Non-YouTube (Facebook) fails with cookies -> automatically falls back to clean yt-dlp.
	resFB, err := Analyze(context.Background(), toolsDir, "https://www.facebook.com/watch/?v=123456", browserHeaders)
	if err != nil {
		t.Fatalf("Analyze Facebook fallback failed: %v", err)
	}
	if resFB.Title != "Demo Video" {
		t.Fatalf("unexpected Facebook result: %+v", resFB)
	}
}

func TestWriteTempNetscapeCookies_FacebookWildcardDomain(t *testing.T) {
	p, err := writeTempNetscapeCookies("https://www.facebook.com/reel/12345", "c_user=1; xs=secret")
	if err != nil {
		t.Fatalf("writeTempNetscapeCookies: %v", err)
	}
	defer os.Remove(p)
	raw, err := os.ReadFile(p)
	if err != nil {
		t.Fatal(err)
	}
	text := string(raw)
	if !strings.Contains(text, ".facebook.com\tTRUE\t/\tTRUE\t0\tc_user\t1") {
		t.Fatalf("expected wildcard .facebook.com Netscape entry, got:\n%s", text)
	}
}

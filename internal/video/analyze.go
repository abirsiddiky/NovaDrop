package video

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"novadrop/internal/engine"
)

// ErrDRMProtected is returned when yt-dlp reports or metadata indicates DRM.
var ErrDRMProtected = errors.New("This video is DRM-protected and cannot be downloaded")

// ErrToolMissing is returned when yt-dlp is not available in tools/ or PATH.
var ErrToolMissing = errors.New("yt-dlp is not installed; install external tools first")

// AudioOnlyMP3FormatID is the synthetic format ID representing MP3 audio extraction.
const AudioOnlyMP3FormatID = "audio:mp3"

// VideoFormat represents one selectable quality option returned by /api/v1/video/analyze.
type VideoFormat struct {
	ID         string `json:"id"`
	Label      string `json:"label"`
	Ext        string `json:"ext"`
	Height     int    `json:"height"`
	SizeApprox int64  `json:"sizeApprox"`
	HasAudio   bool   `json:"hasAudio"`
	HasVideo   bool   `json:"hasVideo"`
}

// AnalyzeResult is returned by POST /api/v1/video/analyze.
type AnalyzeResult struct {
	Title     string        `json:"title"`
	Thumbnail string        `json:"thumbnail"`
	PageURL   string        `json:"pageUrl"`
	Formats   []VideoFormat `json:"formats"`
}

type ytdlpDump struct {
	Title     string        `json:"title"`
	Thumbnail string        `json:"thumbnail"`
	HasDRM    bool          `json:"has_drm"`
	Formats   []ytdlpFormat `json:"formats"`
}

type ytdlpFormat struct {
	FormatID       string  `json:"format_id"`
	Ext            string  `json:"ext"`
	Height         int     `json:"height"`
	FPS            float64 `json:"fps"`
	VCodec         string  `json:"vcodec"`
	ACodec         string  `json:"acodec"`
	Filesize       int64   `json:"filesize"`
	FilesizeApprox int64   `json:"filesize_approx"`
	HasDRM         any     `json:"has_drm"`
	DRM            any     `json:"drm"`
}

func (f ytdlpFormat) approxSize() int64 {
	if f.Filesize > 0 {
		return f.Filesize
	}
	if f.FilesizeApprox > 0 {
		return f.FilesizeApprox
	}
	return 0
}

func (f ytdlpFormat) isDRM() bool {
	if b, ok := f.HasDRM.(bool); ok && b {
		return true
	}
	if s, ok := f.HasDRM.(string); ok && strings.TrimSpace(s) != "" && strings.ToLower(s) != "false" {
		return true
	}
	if b, ok := f.DRM.(bool); ok && b {
		return true
	}
	if s, ok := f.DRM.(string); ok && strings.TrimSpace(s) != "" && strings.ToLower(s) != "false" {
		return true
	}
	return false
}

// Analyze runs yt-dlp --dump-single-json against pageURL, passing optional
// request cookies through a short-lived Netscape cookies file, filters out any
// DRM-protected streams, and returns a clean list of selectable formats.
func Analyze(
	ctx context.Context,
	toolsDirOverride string,
	pageURL string,
	headers map[string]string,
	customPaths ...map[string]string,
) (*AnalyzeResult, error) {
	if strings.TrimSpace(pageURL) == "" {
		return nil, errors.New("video analyze: pageUrl is required")
	}

	status := LocateTools(toolsDirOverride, customPaths...)
	if !status.YtDlpInstalled {
		return nil, ErrToolMissing
	}

	analyzeCtx, cancel := context.WithTimeout(ctx, 45*time.Second)
	defer cancel()

	hasBrowserHeaders := headerValue(headers, "Cookie") != "" ||
		headerValue(headers, "User-Agent") != "" ||
		headerValue(headers, "Referer") != ""

	var (
		rawJSON []byte
		err     error
	)

	extraDirs := []string{filepath.Dir(status.YtDlpPath)}
	if status.DenoPath != "" {
		extraDirs = append(extraDirs, filepath.Dir(status.DenoPath))
	}
	if status.FfmpegPath != "" {
		extraDirs = append(extraDirs, filepath.Dir(status.FfmpegPath))
	}

	if hasBrowserHeaders && isYouTubeURL(pageURL) {
		// On YouTube, raw browser cookies/UA frequently trigger SABR/format
		// errors ("Requested format is not available"). Try clean yt-dlp first
		// (matching direct app analysis), and fall back to browser cookies only
		// when YouTube asks for sign-in / age verification / membership.
		rawJSON, err = runYtDlpAnalyze(analyzeCtx, status.YtDlpPath, extraDirs, pageURL, nil)
		if err != nil && !errors.Is(err, ErrDRMProtected) && looksLikeAuthRequiredError(err.Error()) {
			if retryJSON, retryErr := runYtDlpAnalyze(analyzeCtx, status.YtDlpPath, extraDirs, pageURL, headers); retryErr == nil {
				rawJSON, err = retryJSON, nil
			}
		}
	} else if hasBrowserHeaders {
		// On sites like Facebook/Vimeo, try with browser cookies first (needed
		// for logged-in feeds/reels), and fall back to clean yt-dlp on failure.
		rawJSON, err = runYtDlpAnalyze(analyzeCtx, status.YtDlpPath, extraDirs, pageURL, headers)
		if err != nil && !errors.Is(err, ErrDRMProtected) {
			if retryJSON, retryErr := runYtDlpAnalyze(analyzeCtx, status.YtDlpPath, extraDirs, pageURL, nil); retryErr == nil {
				rawJSON, err = retryJSON, nil
			}
		}
	} else {
		rawJSON, err = runYtDlpAnalyze(analyzeCtx, status.YtDlpPath, extraDirs, pageURL, nil)
	}

	if err != nil {
		return nil, err
	}

	var dump ytdlpDump
	if err := json.Unmarshal(rawJSON, &dump); err != nil {
		return nil, fmt.Errorf("parse yt-dlp JSON: %w", err)
	}
	if dump.HasDRM {
		return nil, ErrDRMProtected
	}

	formats, hadDRMOnly := buildCleanFormats(dump.Formats)
	if hadDRMOnly {
		return nil, ErrDRMProtected
	}

	return &AnalyzeResult{
		Title:     strings.TrimSpace(dump.Title),
		Thumbnail: strings.TrimSpace(dump.Thumbnail),
		PageURL:   pageURL,
		Formats:   formats,
	}, nil
}

func runYtDlpAnalyze(
	ctx context.Context,
	ytDlpPath string,
	extraPathDirs []string,
	pageURL string,
	headers map[string]string,
) ([]byte, error) {
	args := []string{
		"--dump-single-json",
		"--no-playlist",
		"--no-warnings",
	}

	if cookieHeader := headerValue(headers, "Cookie"); cookieHeader != "" {
		if tmp, err := writeTempNetscapeCookies(pageURL, cookieHeader); err == nil && tmp != "" {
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
	args = append(args, pageURL)

	cmd := exec.CommandContext(ctx, ytDlpPath, args...)
	cmd.Env = buildVideoChildEnv(extraPathDirs...)
	configureChildCmd(cmd)

	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr

	if err := cmd.Start(); err != nil {
		return nil, fmt.Errorf("start yt-dlp: %w", err)
	}
	attachChildToJob(cmd)

	waitErr := cmd.Wait()
	if waitErr != nil {
		errText := strings.TrimSpace(stderr.String())
		if containsDRMMessage(errText) || containsDRMMessage(stdout.String()) {
			return nil, ErrDRMProtected
		}
		if errText != "" {
			return nil, fmt.Errorf("yt-dlp analyze failed: %s", errText)
		}
		return nil, fmt.Errorf("yt-dlp analyze failed: %w", waitErr)
	}
	return stdout.Bytes(), nil
}

func isYouTubeURL(rawURL string) bool {
	u, err := url.Parse(strings.TrimSpace(rawURL))
	if err != nil {
		return false
	}
	host := strings.ToLower(u.Hostname())
	return host == "youtube.com" ||
		strings.HasSuffix(host, ".youtube.com") ||
		host == "youtu.be" ||
		strings.HasSuffix(host, ".youtu.be")
}

func looksLikeAuthRequiredError(text string) bool {
	low := strings.ToLower(text)
	return strings.Contains(low, "sign in") ||
		strings.Contains(low, "login") ||
		strings.Contains(low, "log in") ||
		strings.Contains(low, "age-restricted") ||
		strings.Contains(low, "confirm your age") ||
		strings.Contains(low, "members-only") ||
		strings.Contains(low, "members only") ||
		strings.Contains(low, "private video") ||
		strings.Contains(low, "cookies")
}

func buildCleanFormats(raw []ytdlpFormat) ([]VideoFormat, bool) {
	if len(raw) == 0 {
		return []VideoFormat{
			{
				ID:       "bestvideo+bestaudio/best",
				Label:    "Best available (MP4)",
				Ext:      "mp4",
				HasAudio: true,
				HasVideo: true,
			},
			{
				ID:       AudioOnlyMP3FormatID,
				Label:    "Audio only (MP3)",
				Ext:      "mp3",
				HasAudio: true,
				HasVideo: false,
			},
		}, false
	}

	sawDRM := false
	var usable []ytdlpFormat
	for _, f := range raw {
		if f.isDRM() {
			sawDRM = true
			continue
		}
		if f.FormatID == "" {
			continue
		}
		usable = append(usable, f)
	}
	if len(usable) == 0 && sawDRM {
		return nil, true
	}

	// Find best audio-only stream size to estimate merged video+audio sizes.
	var bestAudioSize int64
	for _, f := range usable {
		hasV := f.VCodec != "" && f.VCodec != "none"
		hasA := f.ACodec != "" && f.ACodec != "none"
		if !hasV && hasA && f.approxSize() > bestAudioSize {
			bestAudioSize = f.approxSize()
		}
	}

	// Deduplicate best option per height (prefer combined if same height, else
	// video-only merged with +bestaudio/best).
	byHeight := make(map[int]VideoFormat)
	var combinedBest []VideoFormat

	for _, f := range usable {
		hasV := f.VCodec != "" && f.VCodec != "none"
		hasA := f.ACodec != "" && f.ACodec != "none"
		if !hasV {
			continue
		}

		if hasV && hasA {
			label := fmt.Sprintf("%dp (%s)", f.Height, strings.ToUpper(f.Ext))
			if f.Height <= 0 {
				label = fmt.Sprintf("Combined (%s)", strings.ToUpper(f.Ext))
			}
			vf := VideoFormat{
				ID:         f.FormatID,
				Label:      label,
				Ext:        f.Ext,
				Height:     f.Height,
				SizeApprox: f.approxSize(),
				HasAudio:   true,
				HasVideo:   true,
			}
			combinedBest = append(combinedBest, vf)
			if prev, exists := byHeight[f.Height]; !exists || vf.SizeApprox > prev.SizeApprox {
				byHeight[f.Height] = vf
			}
			continue
		}

		// Separate video-only stream -> pair with bestaudio for ffmpeg merge.
		if f.Height <= 0 {
			continue
		}
		sizeApprox := f.approxSize()
		if sizeApprox > 0 && bestAudioSize > 0 {
			sizeApprox += bestAudioSize
		}
		vf := VideoFormat{
			ID:         f.FormatID + "+bestaudio/best",
			Label:      fmt.Sprintf("%dp (MP4 + best audio)", f.Height),
			Ext:        "mp4",
			Height:     f.Height,
			SizeApprox: sizeApprox,
			HasAudio:   true,
			HasVideo:   true,
		}
		if prev, exists := byHeight[f.Height]; !exists || (!prev.HasAudio || vf.SizeApprox > prev.SizeApprox) {
			byHeight[f.Height] = vf
		}
	}

	heights := make([]int, 0, len(byHeight))
	for h := range byHeight {
		heights = append(heights, h)
	}
	sort.Sort(sort.Reverse(sort.IntSlice(heights)))

	out := make([]VideoFormat, 0, len(heights)+2)
	for _, h := range heights {
		out = append(out, byHeight[h])
	}
	if len(out) == 0 && len(combinedBest) > 0 {
		out = append(out, combinedBest[0])
	}
	if len(out) == 0 {
		out = append(out, VideoFormat{
			ID:       "bestvideo+bestaudio/best",
			Label:    "Best available (MP4)",
			Ext:      "mp4",
			HasAudio: true,
			HasVideo: true,
		})
	}

	out = append(out, VideoFormat{
		ID:         AudioOnlyMP3FormatID,
		Label:      "Audio only (MP3)",
		Ext:        "mp3",
		Height:     0,
		SizeApprox: bestAudioSize,
		HasAudio:   true,
		HasVideo:   false,
	})
	return out, false
}

func containsDRMMessage(text string) bool {
	low := strings.ToLower(text)
	return strings.Contains(low, "drm protected") ||
		strings.Contains(low, "drm-protected") ||
		strings.Contains(low, "widevine") ||
		strings.Contains(low, "playready") ||
		strings.Contains(low, "fairplay")
}

func writeTempNetscapeCookies(rawURL, cookieInput string) (string, error) {
	cookieInput = strings.TrimSpace(cookieInput)
	if cookieInput == "" {
		return "", errors.New("empty cookies")
	}

	tmp, err := os.CreateTemp("", "novadrop-cookies-*.txt")
	if err != nil {
		return "", err
	}
	path := tmp.Name()
	_ = tmp.Chmod(0o600)

	u, err := url.Parse(rawURL)
	if err != nil || u.Hostname() == "" {
		_ = tmp.Close()
		_ = os.Remove(path)
		return "", errors.New("invalid URL for cookies")
	}
	pageHost := strings.ToLower(u.Hostname())

	var content string
	// Support raw Netscape cookie jar text directly in addition to HTTP Cookie headers,
	// filtering strictly to cookies whose domain belongs to the page URL's domain.
	if strings.HasPrefix(cookieInput, "# Netscape HTTP Cookie File") ||
		strings.Contains(cookieInput, "\t") {
		var b strings.Builder
		b.WriteString("# Netscape HTTP Cookie File\n")
		kept := 0
		for _, rawLine := range strings.Split(strings.ReplaceAll(cookieInput, "\r\n", "\n"), "\n") {
			line := strings.TrimSpace(rawLine)
			if line == "" || strings.HasPrefix(line, "#") {
				continue
			}
			fields := strings.Split(line, "\t")
			if len(fields) < 7 {
				continue
			}
			cookieDomain := strings.TrimSpace(fields[0])
			if !engine.CookieDomainMatchesPage(cookieDomain, pageHost) {
				continue
			}
			b.WriteString(line)
			b.WriteByte('\n')
			kept++
		}
		if kept == 0 {
			_ = tmp.Close()
			_ = os.Remove(path)
			return "", errors.New("no matching cookies for page domain")
		}
		content = b.String()
	} else {
		host := pageHost
		// Use base wildcard domain for common multi-subdomain video hosts
		// (e.g. www.facebook.com -> .facebook.com, www.youtube.com -> .youtube.com)
		// so Python's http.cookiejar sends cookies to mobile/CDN/API subdomains too.
		for _, base := range []string{"facebook.com", "youtube.com", "instagram.com", "vimeo.com", "tiktok.com"} {
			if host == base || strings.HasSuffix(host, "."+base) {
				host = "." + base
				break
			}
		}
		includeSubdomains := "FALSE"
		if strings.HasPrefix(host, ".") {
			includeSubdomains = "TRUE"
		}
		secure := "FALSE"
		if strings.EqualFold(u.Scheme, "https") {
			secure = "TRUE"
		}
		var b strings.Builder
		b.WriteString("# Netscape HTTP Cookie File\n")
		for _, pair := range strings.Split(cookieInput, ";") {
			k, v, ok := strings.Cut(strings.TrimSpace(pair), "=")
			k = strings.TrimSpace(k)
			v = strings.TrimSpace(v)
			if !ok || k == "" || strings.ContainsAny(k, "\r\n\t") || strings.ContainsAny(v, "\r\n\t") {
				continue
			}
			// Netscape / Python http.cookiejar invariant: column 2 (domain_specified)
			// MUST equal domain.startswith(".").
			fmt.Fprintf(&b, "%s\t%s\t/\t%s\t0\t%s\t%s\n", host, includeSubdomains, secure, k, v)
		}
		content = b.String()
	}

	if _, err := tmp.WriteString(content); err != nil {
		_ = tmp.Close()
		_ = os.Remove(path)
		return "", err
	}
	if err := tmp.Close(); err != nil {
		_ = os.Remove(path)
		return "", err
	}
	return path, nil
}

func headerValue(headers map[string]string, name string) string {
	for k, v := range headers {
		if strings.EqualFold(k, name) {
			return strings.TrimSpace(v)
		}
	}
	return ""
}

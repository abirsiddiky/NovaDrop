package engine

import (
	"mime"
	"net/url"
	"path"
	"path/filepath"
	"strings"
)

// CaptureNameInput holds every available filename hint for a captured or added
// download so ResolveCaptureFileName can pick the best safe filename in one place.
type CaptureNameInput struct {
	ExtensionFileName string // Browser-suggested filename hint (may be empty or generic)
	ProbeFileName     string // ProbeResult.FileName (Content-Disposition or URL-derived)
	ProbeCDFileName   string // ProbeResult.ContentDispositionFileName (if explicitly from Content-Disposition)
	ContentDispo      string // Optional raw Content-Disposition header
	FinalURL          string // Post-redirect URL
	OriginalURL       string // Original requested URL
	MimeType          string // Content-Type or browser mime hint
}

var genericCaptureExts = map[string]bool{
	"bin":        true,
	"download":   true,
	"php":        true,
	"asp":        true,
	"aspx":       true,
	"jsp":        true,
	"cgi":        true,
	"html":       true,
	"htm":        true,
	"tmp":        true,
	"crdownload": true,
	"part":       true,
}

var preferredMimeExts = map[string]string{
	"application/zip":                              ".zip",
	"application/x-zip-compressed":                 ".zip",
	"application/x-iso9660-image":                  ".iso",
	"application/iso9660-image":                    ".iso",
	"video/mp4":                                    ".mp4",
	"video/x-matroska":                             ".mkv",
	"video/webm":                                   ".webm",
	"audio/mpeg":                                   ".mp3",
	"audio/mp4":                                    ".m4a",
	"audio/flac":                                   ".flac",
	"application/pdf":                              ".pdf",
	"application/gzip":                             ".gz",
	"application/x-gzip":                           ".gz",
	"application/x-7z-compressed":                  ".7z",
	"application/vnd.rar":                          ".rar",
	"application/x-rar-compressed":                 ".rar",
	"application/x-tar":                            ".tar",
	"application/x-msi":                            ".msi",
	"application/vnd.microsoft.portable-executable": ".exe",
	"application/x-msdownload":                     ".exe",
	"application/vnd.android.package-archive":      ".apk",
	"application/x-apple-diskimage":                ".dmg",
	"application/vnd.debian.binary-package":        ".deb",
	"application/x-rpm":                            ".rpm",
	"image/png":                                    ".png",
	"image/jpeg":                                   ".jpg",
	"image/webp":                                   ".webp",
	"text/plain":                                   ".txt",
}

// baseNameAnySlash returns the final path segment for both '/' and '\' separators.
func baseNameAnySlash(raw string) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	raw = strings.ReplaceAll(raw, "\\", "/")
	parts := strings.Split(raw, "/")
	for i := len(parts) - 1; i >= 0; i-- {
		if seg := strings.TrimSpace(parts[i]); seg != "" {
			return seg
		}
	}
	return ""
}

// IsValidCaptureFileName returns true iff raw contains a usable, non-generic
// filename (has an extension, is not "download", and does not end with a
// generic/temporary extension such as .bin, .php, .html, .crdownload, .part).
func IsValidCaptureFileName(raw string) bool {
	base := baseNameAnySlash(raw)
	if base == "" {
		return false
	}
	if strings.EqualFold(base, "download") {
		return false
	}
	dot := strings.LastIndexByte(base, '.')
	if dot <= 0 || dot == len(base)-1 {
		return false
	}
	ext := strings.ToLower(base[dot+1:])
	return !genericCaptureExts[ext]
}

// ResolveCaptureFileName computes the final sanitized filename using the exact
// priority order:
//  (a) extension's fileName if non-empty and valid;
//  (b) Probe filename (Content-Disposition filename* then filename);
//  (c) last URL path segment of finalUrl, percent-decoded;
//  (d) last URL path segment of original url, percent-decoded;
//  (e) "download" + extension guessed from MIME (never defaulting to ".bin";
//      application/octet-stream keeps plain "download").
func ResolveCaptureFileName(in CaptureNameInput) string {
	// (a) Extension's suggested filename if valid (non-generic with extension).
	if IsValidCaptureFileName(in.ExtensionFileName) {
		if clean := sanitizeCaptureCandidate(baseNameAnySlash(in.ExtensionFileName)); clean != "" {
			return clean
		}
	}

	// (b) Probe's Content-Disposition filename (filename* preferred over filename).
	cdRaw := strings.TrimSpace(in.ProbeCDFileName)
	if cdRaw == "" && strings.TrimSpace(in.ContentDispo) != "" {
		cdRaw = parseContentDispositionFileName(in.ContentDispo)
	}
	if cdRaw != "" {
		cdBase := baseNameAnySlash(cdRaw)
		if !strings.EqualFold(cdBase, defaultFileName) && !strings.EqualFold(cdBase, "download") {
			if clean := sanitizeCaptureCandidate(cdBase); clean != "" {
				return clean
			}
		}
	}
	if IsValidCaptureFileName(in.ProbeFileName) {
		if clean := sanitizeCaptureCandidate(baseNameAnySlash(in.ProbeFileName)); clean != "" {
			return clean
		}
	}

	// (c) Last URL path segment of finalUrl, percent-decoded.
	if seg := extractURLFileName(in.FinalURL); IsValidCaptureFileName(seg) {
		if clean := sanitizeCaptureCandidate(seg); clean != "" {
			return clean
		}
	}

	// (d) Last URL path segment of original url, percent-decoded.
	if seg := extractURLFileName(in.OriginalURL); IsValidCaptureFileName(seg) {
		if clean := sanitizeCaptureCandidate(seg); clean != "" {
			return clean
		}
	}

	// Secondary fallback: if finalUrl or original url had a non-generic-extension
	// probe filename (e.g., an explicit non-default .bin URL segment when MIME
	// provides no better name), still never emit "download.bin".
	if probeBase := baseNameAnySlash(in.ProbeFileName); probeBase != "" &&
		!strings.EqualFold(probeBase, defaultFileName) &&
		!strings.EqualFold(probeBase, "download") {
		if ext := strings.ToLower(strings.TrimPrefix(filepath.Ext(probeBase), ".")); ext == "bin" {
			// Keep an explicit server-named .bin (e.g. "lab-5mb.bin" or "firmware.bin")
			// while rejecting generic "download.bin".
			if clean := sanitizeCaptureCandidate(probeBase); clean != "" {
				return clean
			}
		}
	}

	// (e) "download" + extension guessed from MIME type (never ".bin").
	if ext := guessExtensionFromMime(in.MimeType); ext != "" {
		return "download" + ext
	}
	return "download"
}

func extractURLFileName(rawURL string) string {
	rawURL = strings.TrimSpace(rawURL)
	if rawURL == "" {
		return ""
	}
	u, err := url.Parse(rawURL)
	if err != nil || u.Path == "" || strings.HasSuffix(u.Path, "/") {
		return ""
	}
	seg := path.Base(u.Path)
	if seg == "" || seg == "." || seg == "/" {
		return ""
	}
	if decoded, err := url.PathUnescape(seg); err == nil && decoded != "" {
		seg = decoded
	}
	return baseNameAnySlash(seg)
}

func sanitizeCaptureCandidate(raw string) string {
	clean := SanitizeFileName(raw)
	if strings.EqualFold(clean, defaultFileName) && !strings.EqualFold(strings.TrimSpace(raw), defaultFileName) {
		return ""
	}
	return clean
}

func guessExtensionFromMime(rawMime string) string {
	rawMime = strings.TrimSpace(rawMime)
	if rawMime == "" {
		return ""
	}
	mediaType, _, err := mime.ParseMediaType(rawMime)
	if err != nil {
		mediaType = strings.TrimSpace(strings.Split(rawMime, ";")[0])
	}
	mediaType = strings.ToLower(strings.TrimSpace(mediaType))
	if mediaType == "" || mediaType == "application/octet-stream" || mediaType == "binary/octet-stream" {
		return ""
	}
	if ext, ok := preferredMimeExts[mediaType]; ok {
		return ext
	}
	exts, err := mime.ExtensionsByType(mediaType)
	if err != nil || len(exts) == 0 {
		return ""
	}
	for _, candidate := range exts {
		ext := strings.ToLower(strings.TrimSpace(candidate))
		if ext == "" {
			continue
		}
		trimmed := strings.TrimPrefix(ext, ".")
		if genericCaptureExts[trimmed] {
			continue
		}
		return "." + trimmed
	}
	return ""
}

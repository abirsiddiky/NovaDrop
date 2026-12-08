package video

import "runtime"

// ToolDownloadEndpoint pairs a release asset download URL with its optional
// SHA-256 checksum manifest URL.
type ToolDownloadEndpoint struct {
	URL         string
	ChecksumURL string
}

// ToolSource defines the official download source and ordered fallback mirrors
// for one external video helper tool.
type ToolSource struct {
	Tool      string
	AssetName string
	IsZip     bool
	Primary   ToolDownloadEndpoint
	Mirrors   []ToolDownloadEndpoint
}

// AllEndpoints returns the primary endpoint followed by any configured mirrors.
func (s ToolSource) AllEndpoints() []ToolDownloadEndpoint {
	out := make([]ToolDownloadEndpoint, 0, 1+len(s.Mirrors))
	out = append(out, s.Primary)
	out = append(out, s.Mirrors...)
	return out
}

// Official upstream download URLs for external video helper tools.
const (
	YtDlpWindowsURL       = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe"
	YtDlpUnixURL          = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp"
	YtDlpChecksumsURL     = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS"
	FfmpegWindowsZipURL   = "https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-win64-gpl.zip"
	FfmpegWindowsSHAURL   = "https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/checksums.sha256"
	FfmpegWindowsZipAsset = "ffmpeg-master-latest-win64-gpl.zip"
)

// ToolSourcesForOS returns the central source table for the requested GOOS
// (defaulting to runtime.GOOS). Mirrors are tried in order if Primary fails.
func ToolSourcesForOS(goos string) map[string]ToolSource {
	if goos == "" {
		goos = runtime.GOOS
	}

	ytAsset := "yt-dlp"
	ytURL := YtDlpUnixURL
	if goos == "windows" {
		ytAsset = "yt-dlp.exe"
		ytURL = YtDlpWindowsURL
	}

	sources := map[string]ToolSource{
		"yt-dlp": {
			Tool:      "yt-dlp",
			AssetName: ytAsset,
			IsZip:     false,
			Primary: ToolDownloadEndpoint{
				URL:         ytURL,
				ChecksumURL: YtDlpChecksumsURL,
			},
			Mirrors: []ToolDownloadEndpoint{},
		},
	}

	if goos == "windows" {
		sources["ffmpeg"] = ToolSource{
			Tool:      "ffmpeg",
			AssetName: FfmpegWindowsZipAsset,
			IsZip:     true,
			Primary: ToolDownloadEndpoint{
				URL:         FfmpegWindowsZipURL,
				ChecksumURL: FfmpegWindowsSHAURL,
			},
			Mirrors: []ToolDownloadEndpoint{},
		}
	}

	return sources
}

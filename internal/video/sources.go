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
	Tool          string
	AssetName     string
	BinaryName    string // target binary filename in toolsDir (defaults to AssetName)
	IsZip         bool
	ArchiveFormat string // "" | "zip" | "tar.xz"
	Primary       ToolDownloadEndpoint
	Mirrors       []ToolDownloadEndpoint
}

// EffectiveArchiveFormat returns "zip", "tar.xz", or "".
func (s ToolSource) EffectiveArchiveFormat() string {
	if s.ArchiveFormat != "" {
		return s.ArchiveFormat
	}
	if s.IsZip {
		return "zip"
	}
	return ""
}

// EffectiveBinaryName returns the installed executable filename inside toolsDir.
func (s ToolSource) EffectiveBinaryName() string {
	if s.BinaryName != "" {
		return s.BinaryName
	}
	return s.AssetName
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
	YtDlpLinuxAmd64URL    = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux"
	YtDlpLinuxArm64URL    = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux_aarch64"
	YtDlpUnixURL          = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp"
	YtDlpChecksumsURL     = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS"
	FfmpegWindowsZipURL   = "https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-win64-gpl.zip"
	FfmpegWindowsSHAURL   = "https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/checksums.sha256"
	FfmpegWindowsZipAsset = "ffmpeg-master-latest-win64-gpl.zip"
	FfmpegLinuxAmd64URL   = "https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-linux64-gpl.tar.xz"
	FfmpegLinuxAmd64Asset = "ffmpeg-master-latest-linux64-gpl.tar.xz"
	FfmpegLinuxArm64URL   = "https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-linuxarm64-gpl.tar.xz"
	FfmpegLinuxArm64Asset = "ffmpeg-master-latest-linuxarm64-gpl.tar.xz"
	DenoLinuxAmd64URL     = "https://github.com/denoland/deno/releases/latest/download/deno-x86_64-unknown-linux-gnu.zip"
	DenoLinuxAmd64SHAURL  = "https://github.com/denoland/deno/releases/latest/download/deno-x86_64-unknown-linux-gnu.zip.sha256sum"
	DenoLinuxAmd64Asset   = "deno-x86_64-unknown-linux-gnu.zip"
	DenoLinuxArm64URL     = "https://github.com/denoland/deno/releases/latest/download/deno-aarch64-unknown-linux-gnu.zip"
	DenoLinuxArm64SHAURL  = "https://github.com/denoland/deno/releases/latest/download/deno-aarch64-unknown-linux-gnu.zip.sha256sum"
	DenoLinuxArm64Asset   = "deno-aarch64-unknown-linux-gnu.zip"
)

// ToolSourcesForOS returns the central source table for the requested GOOS
// (defaulting to runtime.GOOS). Mirrors are tried in order if Primary fails.
func ToolSourcesForOS(goos string) map[string]ToolSource {
	return ToolSourcesForOSArch(goos, runtime.GOARCH)
}

// ToolSourcesForOSArch returns the official source table for goos/goarch.
func ToolSourcesForOSArch(goos, goarch string) map[string]ToolSource {
	if goos == "" {
		goos = runtime.GOOS
	}
	if goarch == "" {
		goarch = runtime.GOARCH
	}

	if goos == "windows" {
		return map[string]ToolSource{
			"yt-dlp": {
				Tool:       "yt-dlp",
				AssetName:  "yt-dlp.exe",
				BinaryName: "yt-dlp.exe",
				Primary: ToolDownloadEndpoint{
					URL:         YtDlpWindowsURL,
					ChecksumURL: YtDlpChecksumsURL,
				},
				Mirrors: []ToolDownloadEndpoint{},
			},
			"ffmpeg": {
				Tool:          "ffmpeg",
				AssetName:     FfmpegWindowsZipAsset,
				IsZip:         true,
				ArchiveFormat: "zip",
				Primary: ToolDownloadEndpoint{
					URL:         FfmpegWindowsZipURL,
					ChecksumURL: FfmpegWindowsSHAURL,
				},
				Mirrors: []ToolDownloadEndpoint{},
			},
		}
	}

	if goos == "linux" {
		ytAsset := "yt-dlp_linux"
		ytURL := YtDlpLinuxAmd64URL
		ffAsset := FfmpegLinuxAmd64Asset
		ffURL := FfmpegLinuxAmd64URL
		denoAsset := DenoLinuxAmd64Asset
		denoURL := DenoLinuxAmd64URL
		denoSHA := DenoLinuxAmd64SHAURL
		if goarch == "arm64" {
			ytAsset = "yt-dlp_linux_aarch64"
			ytURL = YtDlpLinuxArm64URL
			ffAsset = FfmpegLinuxArm64Asset
			ffURL = FfmpegLinuxArm64URL
			denoAsset = DenoLinuxArm64Asset
			denoURL = DenoLinuxArm64URL
			denoSHA = DenoLinuxArm64SHAURL
		}
		return map[string]ToolSource{
			"yt-dlp": {
				Tool:       "yt-dlp",
				AssetName:  ytAsset,
				BinaryName: "yt-dlp",
				Primary: ToolDownloadEndpoint{
					URL:         ytURL,
					ChecksumURL: YtDlpChecksumsURL,
				},
				Mirrors: []ToolDownloadEndpoint{},
			},
			"ffmpeg": {
				Tool:          "ffmpeg",
				AssetName:     ffAsset,
				ArchiveFormat: "tar.xz",
				Primary: ToolDownloadEndpoint{
					URL:         ffURL,
					ChecksumURL: FfmpegWindowsSHAURL,
				},
				Mirrors: []ToolDownloadEndpoint{},
			},
			"deno": {
				Tool:          "deno",
				AssetName:     denoAsset,
				BinaryName:    "deno",
				IsZip:         true,
				ArchiveFormat: "zip",
				Primary: ToolDownloadEndpoint{
					URL:         denoURL,
					ChecksumURL: denoSHA,
				},
				Mirrors: []ToolDownloadEndpoint{},
			},
		}
	}

	return map[string]ToolSource{
		"yt-dlp": {
			Tool:       "yt-dlp",
			AssetName:  "yt-dlp",
			BinaryName: "yt-dlp",
			Primary: ToolDownloadEndpoint{
				URL:         YtDlpUnixURL,
				ChecksumURL: YtDlpChecksumsURL,
			},
			Mirrors: []ToolDownloadEndpoint{},
		},
	}
}

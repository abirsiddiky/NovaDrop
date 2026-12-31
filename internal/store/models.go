// Package store implements pure-Go SQLite persistence for NovaDrop downloads,
// queues, settings, and learned per-host connection limits.
package store

import (
	"errors"
	"strings"
)

// ErrNotFound is returned when a requested record does not exist in storage.
var ErrNotFound = errors.New("store: record not found")

// DefaultQueueID is the identifier of the built-in Main download queue.
const DefaultQueueID = "main"

// Download kind constants matching the local API contract.
const (
	KindHTTP    = "http"
	KindVideo   = "video"
	KindTorrent = "torrent"
)

// Queue finish-action constants.
const (
	OnFinishNone      = "none"
	OnFinishExitApp   = "exit_app"
	OnFinishSleep     = "sleep"
	OnFinishHibernate = "hibernate"
	OnFinishShutdown  = "shutdown"
)

// DownloadRecord represents a persisted download row plus live transfer
// metrics populated by the Manager for API responses.
type DownloadRecord struct {
	ID           string            `json:"id"`
	Kind         string            `json:"kind"`
	URL          string            `json:"url"`
	FinalURL     string            `json:"finalUrl"`
	FilePath     string            `json:"filePath"`
	FileName     string            `json:"fileName"`
	Category     string            `json:"category"`
	TotalSize    int64             `json:"totalSize"`
	Downloaded   int64             `json:"downloaded"`
	Status       string            `json:"status"`
	SpeedBps     int64             `json:"speedBps"`
	ETASeconds   int64             `json:"etaSeconds"`
	CreatedAt    string            `json:"createdAt"`
	FinishedAt   string            `json:"finishedAt"`
	LastTryAt    string            `json:"lastTryAt"`
	Description  string            `json:"description"`
	Referer         string            `json:"-"`
	UserAgent       string            `json:"-"`
	Headers         map[string]string `json:"-"`
	HeadersSecretID string            `json:"-"`
	MaxConns        int               `json:"maxConns"`
	SpeedLimit   int64             `json:"speedLimit,omitempty"`
	QueueID      string            `json:"queueId"`
	ErrorMessage string            `json:"errorMessage"`
	AcceptRanges bool              `json:"acceptRanges,omitempty"`
	// ShowProgress is an ephemeral one-shot hint emitted only on the initial
	// "added"/"state" WebSocket event; it is never stored in SQLite.
	ShowProgress bool `json:"showProgress,omitempty"`
}

// DownloadFilter specifies optional equality filters when listing downloads.
type DownloadFilter struct {
	Status   string
	Category string
	QueueID  string
}

// QueueRecord represents a download queue and its optional schedule.
type QueueRecord struct {
	ID            string `json:"id"`
	Name          string `json:"name"`
	MaxConcurrent int    `json:"maxConcurrent"`
	Enabled       bool   `json:"enabled"`
	StartTime     string `json:"startTime"` // "HH:MM" or ""
	StopTime      string `json:"stopTime"`  // "HH:MM" or ""
	DaysMask      int    `json:"daysMask"`  // bit 0 = Sun .. bit 6 = Sat
	OnFinish      string `json:"onFinish"`  // none|exit_app|sleep|hibernate|shutdown
}

// Settings holds all persistent user-configurable application settings.
type Settings struct {
	MaxConnsDefault             int               `json:"maxConnsDefault"`
	GlobalSpeedLimit            int64             `json:"globalSpeedLimit"`
	PerDownloadLimit            int64             `json:"perDownloadLimit"`
	DownloadsRoot               string            `json:"downloadsRoot"`
	BrowserCaptureEnabled       bool              `json:"browserCaptureEnabled"`
	MinCaptureSizeKB            int64             `json:"minCaptureSizeKB"`
	CaptureExtensions           []string          `json:"captureExtensions"`
	CaptureExcludedHosts        []string          `json:"captureExcludedHosts"`
	AskBeforeStart              bool              `json:"askBeforeStart"`
	StartWithWindows            bool              `json:"startWithWindows"`
	MinimizeToTray              bool              `json:"minimizeToTray"`
	KeepDaemonRunning           bool              `json:"keepDaemonRunning"`
	CategoryDirs                map[string]string `json:"categoryDirs"`
	Proxy                       string            `json:"proxy"` // none | system | host:port / proxy URL
	ProxyHasAuth                bool              `json:"proxyHasAuth"`
	UserAgent                   string            `json:"userAgent"`
	Theme                       string            `json:"theme"` // system | light | dark
	Language                    string            `json:"language"`
	TorrentEnabled              bool              `json:"torrentEnabled"`
	TorrentFirstUseAcknowledged bool              `json:"torrentFirstUseAcknowledged"`
	TorrentListenPort           int               `json:"torrentListenPort"`
	TorrentUploadLimit          int64             `json:"torrentUploadLimit"`
	SeedAfterFinish             bool              `json:"seedAfterFinish"`
	SeedRatioLimit              float64           `json:"seedRatioLimit"`
	SeedMinutesLimit            int               `json:"seedMinutesLimit"`
	ShowProgressWindow          bool              `json:"showProgressWindow"`
	ShowCompletionDialog        bool              `json:"showCompletionDialog"`
	MaxProgressWindows          int               `json:"maxProgressWindows"`
	KeepProgressStandby         bool              `json:"keepProgressStandby"`
	Preallocate                 string            `json:"preallocate"`       // "sparse" (default) | "none"
	LargeFileMaxConns           int               `json:"largeFileMaxConns"` // 0 = auto (4 on rotational/unknown, 8 on SSD); >0 = override
}

// DefaultSettings returns NovaDrop's default settings initialized with
// downloadsRoot.
func DefaultSettings(downloadsRoot string) Settings {
	return Settings{
		MaxConnsDefault:  8,
		GlobalSpeedLimit: 0,
		PerDownloadLimit: 0,
		DownloadsRoot:               downloadsRoot,
		BrowserCaptureEnabled:       true,
		MinCaptureSizeKB:            512,
		CaptureExtensions: []string{
			"zip", "rar", "7z", "tar", "gz", "iso",
			"pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "epub",
			"mp3", "flac", "wav", "aac", "ogg", "m4a",
			"exe", "msi", "apk", "dmg", "deb", "rpm",
			"mp4", "mkv", "avi", "mov", "webm", "flv", "bin",
		},
		CaptureExcludedHosts:        []string{},
		AskBeforeStart:              true,
		StartWithWindows:            false,
		MinimizeToTray:              true,
		KeepDaemonRunning:           true,
		CategoryDirs:                map[string]string{},
		Proxy:                       "system",
		UserAgent:                   "NovaDrop/1.0",
		Theme:                       "system",
		Language:                    "en",
		TorrentEnabled:              true,
		TorrentFirstUseAcknowledged: false,
		TorrentListenPort:           0,
		TorrentUploadLimit:          0,
		SeedAfterFinish:             false,
		SeedRatioLimit:              1.0,
		SeedMinutesLimit:            0,
		ShowProgressWindow:          true,
		ShowCompletionDialog:        true,
		MaxProgressWindows:          3,
		KeepProgressStandby:         true,
		Preallocate:                 "sparse",
		LargeFileMaxConns:           0,
	}
}

// NormalizeSettings clamps and fills defaults on a Settings value.
func NormalizeSettings(s Settings, fallbackDownloadsRoot string) Settings {
	def := DefaultSettings(fallbackDownloadsRoot)
	if s.MaxConnsDefault < 1 {
		s.MaxConnsDefault = def.MaxConnsDefault
	}
	if s.MaxConnsDefault > 64 {
		s.MaxConnsDefault = 64
	}
	if s.GlobalSpeedLimit < 0 {
		s.GlobalSpeedLimit = 0
	}
	if s.PerDownloadLimit < 0 {
		s.PerDownloadLimit = 0
	}
	if strings.TrimSpace(s.DownloadsRoot) == "" {
		s.DownloadsRoot = def.DownloadsRoot
	}
	if s.MinCaptureSizeKB < 0 {
		s.MinCaptureSizeKB = 0
	}
	if s.CaptureExtensions == nil {
		s.CaptureExtensions = def.CaptureExtensions
	}
	if s.CaptureExcludedHosts == nil {
		s.CaptureExcludedHosts = []string{}
	}
	if s.CategoryDirs == nil {
		s.CategoryDirs = map[string]string{}
	}
	if strings.TrimSpace(s.Proxy) == "" {
		s.Proxy = def.Proxy
	}
	if strings.TrimSpace(s.UserAgent) == "" {
		s.UserAgent = def.UserAgent
	}
	switch strings.ToLower(strings.TrimSpace(s.Theme)) {
	case "light", "dark", "system":
		s.Theme = strings.ToLower(strings.TrimSpace(s.Theme))
	default:
		s.Theme = def.Theme
	}
	if strings.TrimSpace(s.Language) == "" {
		s.Language = def.Language
	}
	if s.TorrentListenPort < 0 || s.TorrentListenPort > 65535 {
		s.TorrentListenPort = 0
	}
	if s.TorrentUploadLimit < 0 {
		s.TorrentUploadLimit = 0
	}
	if s.SeedRatioLimit < 0 {
		s.SeedRatioLimit = 0
	}
	if s.SeedMinutesLimit < 0 {
		s.SeedMinutesLimit = 0
	}
	if s.MaxProgressWindows < 1 {
		s.MaxProgressWindows = def.MaxProgressWindows
	}
	if s.MaxProgressWindows > 10 {
		s.MaxProgressWindows = 10
	}
	switch strings.ToLower(strings.TrimSpace(s.Preallocate)) {
	case "sparse", "none":
		s.Preallocate = strings.ToLower(strings.TrimSpace(s.Preallocate))
	default:
		s.Preallocate = def.Preallocate
	}
	if s.LargeFileMaxConns < 0 {
		s.LargeFileMaxConns = 0
	}
	if s.LargeFileMaxConns > 64 {
		s.LargeFileMaxConns = 64
	}
	return s
}

// ValidOnFinish reports whether action is a recognized queue on_finish value.
func ValidOnFinish(action string) bool {
	switch action {
	case OnFinishNone, OnFinishExitApp, OnFinishSleep, OnFinishHibernate, OnFinishShutdown:
		return true
	default:
		return false
	}
}

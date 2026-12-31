package manager

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"novadrop/internal/appdirs"
	"novadrop/internal/engine"
	"novadrop/internal/redact"
	"novadrop/internal/store"
	"novadrop/internal/torrentsvc"
	"novadrop/internal/video"
)

// VideoDownloadRequest carries parameters for POST /api/v1/video/download.
type VideoDownloadRequest struct {
	RequestID    string            `json:"requestId,omitempty"`
	PageURL      string            `json:"pageUrl"`
	FormatID     string            `json:"formatId"`
	SavePath     string            `json:"savePath,omitempty"`
	Title        string            `json:"title,omitempty"`
	Headers      map[string]string `json:"headers,omitempty"`
	ShowProgress bool              `json:"showProgress,omitempty"`
}

type activeVideoDownload struct {
	runner     *video.Runner
	done       chan struct{}
	speedBps   int64
	etaSeconds int64
	downloaded int64
	totalSize  int64
}

type activeTorrentMetrics struct {
	speedBps   int64
	etaSeconds int64
	downloaded int64
	totalSize  int64
	active     bool
}

// AnalyzeVideo inspects pageURL with yt-dlp and optionally emits a
// "video_detected" WebSocket event so the Flutter UI opens the video dialog.
func (m *Manager) AnalyzeVideo(
	ctx context.Context,
	pageURL string,
	headers map[string]string,
	notifyUI bool,
) (*video.AnalyzeResult, error) {
	if err := engine.ValidateHeaders(headers); err != nil {
		return nil, err
	}
	cleanURL, basicAuth, hadUserinfo, err := engine.ExtractAndStripURLUserinfo(pageURL)
	if err != nil {
		return nil, errors.New("video analyze: invalid URL")
	}
	if hadUserinfo && basicAuth != "" && headerLookup(headers, "Authorization") == "" {
		headers = engine.MergeHeaders(headers, map[string]string{"Authorization": basicAuth})
	}
	res, err := video.Analyze(ctx, m.resolvedToolsDir(), cleanURL, headers, m.copyToolPaths())
	if err != nil {
		return nil, errors.New(redact.Error(err))
	}
	if res != nil {
		res.PageURL = engine.StripURLUserinfo(res.PageURL)
	}
	if notifyUI {
		m.bus.Publish(Event{
			Type: EventVideoDetected,
			Data: res,
		})
	}
	return res, nil
}

// StartVideoDownload creates a kind="video" download record and launches yt-dlp.
func (m *Manager) StartVideoDownload(_ context.Context, req VideoDownloadRequest) (*store.DownloadRecord, error) {
	if err := engine.ValidateHeaders(req.Headers); err != nil {
		return nil, fmt.Errorf("video download: %w", err)
	}
	resolvedURL, runtimeHeaders := m.resolveVideoRequestHeaders(req.RequestID, req.PageURL, req.Headers)
	if resolvedURL == "" {
		return nil, errors.New("video download: pageUrl is required")
	}
	if cleanURL, basicAuth, hadUserinfo, err := engine.ExtractAndStripURLUserinfo(resolvedURL); err == nil && cleanURL != "" {
		resolvedURL = cleanURL
		if hadUserinfo && basicAuth != "" && headerLookup(runtimeHeaders, "Authorization") == "" {
			runtimeHeaders = engine.MergeHeaders(runtimeHeaders, map[string]string{"Authorization": basicAuth})
		}
	}
	req.PageURL = resolvedURL
	if !m.ToolsStatus().YtDlpInstalled {
		return nil, video.ErrToolMissing
	}

	cfg := m.Settings()
	category := appdirs.CategoryVideo
	if req.FormatID == video.AudioOnlyMP3FormatID {
		category = appdirs.CategoryMusic
	}

	var saveDir string
	var err error
	if strings.TrimSpace(req.SavePath) != "" {
		saveDir = filepath.Clean(req.SavePath)
		if err := os.MkdirAll(saveDir, 0o755); err != nil {
			return nil, fmt.Errorf("create video save dir: %w", err)
		}
	} else if custom := strings.TrimSpace(cfg.CategoryDirs[category]); custom != "" {
		saveDir = filepath.Clean(custom)
		if err := os.MkdirAll(saveDir, 0o755); err != nil {
			return nil, fmt.Errorf("create video category dir: %w", err)
		}
	} else {
		saveDir, err = appdirs.CategoryDirWithRoot(cfg.DownloadsRoot, category)
		if err != nil {
			return nil, err
		}
	}

	ext := ".mp4"
	if req.FormatID == video.AudioOnlyMP3FormatID {
		ext = ".mp3"
	}
	title := strings.TrimSpace(req.Title)
	if title == "" {
		title = "video"
	}
	fileName := engine.SanitizeFileName(title + ext)
	uniquePath, err := m.resolveUniqueTargetPath(filepath.Join(saveDir, fileName))
	if err != nil {
		return nil, fmt.Errorf("resolve video path: %w", err)
	}
	fileName = filepath.Base(uniquePath)

	// Persist only non-sensitive headers in SQLite; keep cookies/auth strictly in memory.
	persistedHeaders, _ := engine.SplitHeaders(req.Headers)

	rec := &store.DownloadRecord{
		ID:          newID(),
		Kind:        store.KindVideo,
		URL:         req.PageURL,
		FinalURL:    req.PageURL,
		FilePath:    uniquePath,
		FileName:    fileName,
		Category:    category,
		TotalSize:   -1,
		Downloaded:  0,
		Status:      engine.StatusDownloading,
		ETASeconds:  -1,
		CreatedAt:   m.nowFunc().UTC().Format(time.RFC3339),
		LastTryAt:   m.nowFunc().UTC().Format(time.RFC3339),
		Description: req.FormatID,
		Headers:     mergeDefaultHeaders(persistedHeaders, cfg.UserAgent),
		MaxConns:    4,
		QueueID:     store.DefaultQueueID,
	}

	if err := m.store.CreateDownload(rec); err != nil {
		return nil, err
	}
	addedEvent := *rec
	addedEvent.ShowProgress = req.ShowProgress
	m.bus.Publish(Event{Type: EventAdded, Data: addedEvent})

	runRec := *rec
	runRec.Headers = mergeDefaultHeaders(runtimeHeaders, cfg.UserAgent)
	m.launchVideoRunner(runRec, saveDir)
	return m.Get(rec.ID)
}

func (m *Manager) launchVideoRunner(rec store.DownloadRecord, saveDir string) {
	if saveDir == "" {
		saveDir = filepath.Dir(rec.FilePath)
	}
	runner := video.NewRunner(video.DownloadConfig{
		ID:               rec.ID,
		PageURL:          rec.URL,
		FormatID:         rec.Description,
		SaveDir:          saveDir,
		OutputPath:       rec.FilePath,
		Headers:          rec.Headers,
		ToolsDirOverride: m.resolvedToolsDir(),
		CustomToolPaths:  m.copyToolPaths(),
	})

	act := &activeVideoDownload{
		runner:     runner,
		done:       make(chan struct{}),
		etaSeconds: -1,
		totalSize:  rec.TotalSize,
		downloaded: rec.Downloaded,
	}

	m.mu.Lock()
	if _, exists := m.activeVideos[rec.ID]; exists {
		m.mu.Unlock()
		return
	}
	m.activeVideos[rec.ID] = act
	m.mu.Unlock()

	rec.Status = engine.StatusDownloading
	rec.LastTryAt = m.nowFunc().UTC().Format(time.RFC3339)
	rec.ErrorMessage = ""
	_ = m.store.UpdateDownload(&rec)
	m.bus.Publish(Event{Type: EventState, Data: rec})

	m.wg.Add(1)
	go func() {
		defer m.wg.Done()
		defer close(act.done)

		stopFwd := make(chan struct{})
		fwdDone := make(chan struct{})
		go func() {
			defer close(fwdDone)
			ch := runner.Events()
			for {
				select {
				case <-stopFwd:
					return
				case ev := <-ch:
					m.mu.Lock()
					act.speedBps = ev.SpeedBps
					act.etaSeconds = ev.ETASeconds
					act.downloaded = ev.Downloaded
					if ev.TotalSize > 0 {
						act.totalSize = ev.TotalSize
					}
					m.mu.Unlock()
					m.bus.Publish(Event{Type: EventProgress, Data: ev})
				}
			}
		}()

		res, runErr := runner.Run(m.ctx)
		close(stopFwd)
		<-fwdDone

		m.mu.Lock()
		delete(m.activeVideos, rec.ID)
		finalDL := act.downloaded
		finalTotal := act.totalSize
		m.mu.Unlock()

		latest, err := m.store.GetDownload(rec.ID)
		if err != nil {
			return
		}
		if res != nil && res.FilePath != "" {
			latest.FilePath = res.FilePath
			latest.FileName = filepath.Base(res.FilePath)
		}
		if res != nil && res.TotalSize > 0 {
			latest.TotalSize = res.TotalSize
			latest.Downloaded = res.TotalSize
		} else {
			latest.Downloaded = finalDL
			if finalTotal > 0 {
				latest.TotalSize = finalTotal
			}
		}
		latest.SpeedBps = 0

		switch {
		case runErr == nil:
			latest.Status = engine.StatusCompleted
			latest.FinishedAt = m.nowFunc().UTC().Format(time.RFC3339)
			latest.ETASeconds = 0
			latest.ErrorMessage = ""
		case errors.Is(runErr, engine.ErrPaused), errors.Is(runErr, engine.ErrCanceled), errors.Is(runErr, context.Canceled):
			latest.Status = engine.StatusPaused
			latest.ETASeconds = -1
		default:
			latest.Status = engine.StatusError
			latest.ErrorMessage = redact.Error(runErr)
			latest.ETASeconds = -1
		}

		_ = m.store.UpdateDownload(latest)
		m.bus.Publish(Event{Type: EventState, Data: *latest})
	}()
}

// Sentinel errors returned when torrent operations are blocked by settings
// or awaiting the user's first-time firewall explanation acknowledgement.
var (
	ErrTorrentDisabled = errors.New("torrents are disabled in settings")
	ErrTorrentFirstUse = errors.New("torrent_first_use")
)

// TorrentClientInitialized reports whether the lazy BitTorrent client has been
// started in this daemon lifetime.
func (m *Manager) TorrentClientInitialized() bool {
	return m.currentTorrentService() != nil
}

func (m *Manager) currentTorrentService() *torrentsvc.Service {
	m.torrentMu.Lock()
	defer m.torrentMu.Unlock()
	return m.torrentSvc
}

// ensureTorrentService lazily creates the daemon-wide BitTorrent client at
// most once per daemon lifetime. When torrents are disabled or (if requireAck
// is true) first-use confirmation has not been acknowledged yet, it returns a
// sentinel error without opening any sockets.
func (m *Manager) ensureTorrentService(requireAck bool) (*torrentsvc.Service, error) {
	cfg := m.Settings()
	if !cfg.TorrentEnabled {
		return nil, ErrTorrentDisabled
	}
	if requireAck && !cfg.TorrentFirstUseAcknowledged {
		return nil, ErrTorrentFirstUse
	}

	m.torrentMu.Lock()
	defer m.torrentMu.Unlock()
	if m.torrentSvc != nil {
		return m.torrentSvc, nil
	}

	// Re-check settings under lock in case they changed concurrently.
	cfg = m.Settings()
	if !cfg.TorrentEnabled {
		return nil, ErrTorrentDisabled
	}
	if requireAck && !cfg.TorrentFirstUseAcknowledged {
		return nil, ErrTorrentFirstUse
	}

	tsvc, err := torrentsvc.New(torrentsvc.Config{
		DataDir:          m.dataDir,
		ListenPort:       cfg.TorrentListenPort,
		UploadLimitBps:   cfg.TorrentUploadLimit,
		SeedAfterFinish:  cfg.SeedAfterFinish,
		SeedRatioLimit:   cfg.SeedRatioLimit,
		SeedMinutesLimit: cfg.SeedMinutesLimit,
		DisableDiscovery: m.disableTorrentDiscovery,
	})
	if err != nil {
		return nil, err
	}
	m.torrentSvc = tsvc
	return m.torrentSvc, nil
}

// AddTorrent fetches metadata for a magnet link or base64 .torrent file.
func (m *Manager) AddTorrent(ctx context.Context, req torrentsvc.AddRequest) (*torrentsvc.TorrentMetadata, error) {
	if strings.TrimSpace(req.Magnet) == "" && strings.TrimSpace(req.TorrentFileBase64) == "" {
		return nil, errors.New("torrentsvc: magnet or torrentFileBase64 is required")
	}
	tsvc, err := m.ensureTorrentService(true)
	if err != nil {
		return nil, err
	}
	return tsvc.Add(ctx, req)
}

// StartTorrent starts downloading selected files of a staged torrent and
// registers a kind="torrent" download record in the manager.
func (m *Manager) StartTorrent(torrentID string, fileIndexes []int, savePath string, showProgress ...bool) (*store.DownloadRecord, error) {
	if !m.Settings().TorrentEnabled {
		return nil, ErrTorrentDisabled
	}
	tsvc := m.currentTorrentService()
	if tsvc == nil {
		return nil, store.ErrNotFound
	}
	name, stagedSize, ok := tsvc.GetStaged(torrentID)
	if !ok {
		return nil, store.ErrNotFound
	}

	cfg := m.Settings()
	category := appdirs.CategoryFor(name)
	if category == appdirs.CategoryGeneral && !strings.Contains(name, ".") {
		category = appdirs.CategoryGeneral
	}

	var targetDir string
	var err error
	if strings.TrimSpace(savePath) != "" {
		targetDir = filepath.Join(filepath.Clean(savePath), engine.SanitizeFileName(name))
	} else if custom := strings.TrimSpace(cfg.CategoryDirs[category]); custom != "" {
		targetDir = filepath.Join(filepath.Clean(custom), engine.SanitizeFileName(name))
	} else {
		catDir, catErr := appdirs.CategoryDirWithRoot(cfg.DownloadsRoot, category)
		if catErr != nil {
			return nil, catErr
		}
		targetDir = filepath.Join(catDir, engine.SanitizeFileName(name))
	}

	dlID := torrentID
	rec := &store.DownloadRecord{
		ID:          dlID,
		Kind:        store.KindTorrent,
		URL:         "magnet:?xt=urn:btih:" + torrentID,
		FinalURL:    "magnet:?xt=urn:btih:" + torrentID,
		FilePath:    targetDir,
		FileName:    name,
		Category:    category,
		TotalSize:   stagedSize,
		Downloaded:  0,
		Status:      engine.StatusDownloading,
		ETASeconds:  -1,
		CreatedAt:   m.nowFunc().UTC().Format(time.RFC3339),
		LastTryAt:   m.nowFunc().UTC().Format(time.RFC3339),
		Description: "BitTorrent",
		MaxConns:    0,
		QueueID:     store.DefaultQueueID,
	}

	selectedTotal, err := tsvc.Start(
		torrentID,
		dlID,
		fileIndexes,
		targetDir,
		func(ev engine.ProgressEvent) {
			m.mu.Lock()
			m.activeTorrents[dlID] = &activeTorrentMetrics{
				speedBps:   ev.SpeedBps,
				etaSeconds: ev.ETASeconds,
				downloaded: ev.Downloaded,
				totalSize:  ev.TotalSize,
				active:     ev.Status == engine.StatusDownloading,
			}
			m.mu.Unlock()
			m.bus.Publish(Event{Type: EventProgress, Data: ev})
		},
		func(completedID string, totalBytes int64) {
			latest, getErr := m.store.GetDownload(completedID)
			if getErr != nil {
				return
			}
			latest.Status = engine.StatusCompleted
			latest.TotalSize = totalBytes
			latest.Downloaded = totalBytes
			latest.SpeedBps = 0
			latest.ETASeconds = 0
			latest.FinishedAt = m.nowFunc().UTC().Format(time.RFC3339)
			_ = m.store.UpdateDownload(latest)
			m.bus.Publish(Event{Type: EventState, Data: *latest})
		},
	)
	if err != nil {
		return nil, err
	}

	rec.TotalSize = selectedTotal
	if _, getErr := m.store.GetDownload(dlID); getErr == nil {
		_ = m.store.UpdateDownload(rec)
	} else {
		if err := m.store.CreateDownload(rec); err != nil {
			_ = tsvc.Remove(torrentID, false)
			return nil, err
		}
	}

	m.mu.Lock()
	m.activeTorrents[dlID] = &activeTorrentMetrics{
		etaSeconds: -1,
		totalSize:  selectedTotal,
		active:     true,
	}
	m.mu.Unlock()

	addedEvent := *rec
	if len(showProgress) > 0 && showProgress[0] {
		addedEvent.ShowProgress = true
	}
	m.bus.Publish(Event{Type: EventAdded, Data: addedEvent})
	return m.Get(dlID)
}

// TorrentDetails returns live Files, Peers, and Trackers for a torrent download.
func (m *Manager) TorrentDetails(id string) (*torrentsvc.TorrentDetails, error) {
	tsvc := m.currentTorrentService()
	if tsvc == nil {
		return nil, store.ErrNotFound
	}
	return tsvc.Details(id)
}

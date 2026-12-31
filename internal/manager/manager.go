package manager

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"novadrop/internal/appdirs"
	"novadrop/internal/engine"
	"novadrop/internal/redact"
	"novadrop/internal/secrets"
	"novadrop/internal/store"
	"novadrop/internal/torrentsvc"
	"novadrop/internal/trace"
	"novadrop/internal/video"
)

// Config configures a Manager instance.
type Config struct {
	DataDir                 string
	DownloadsRoot           string
	ToolsDir                string
	DisableTorrentDiscovery bool
	UILauncher              func() error
	VideoUILauncher         func(requestID string) error
	OnExitApp               func()
	PowerRunner             func(action string) error
	SchedulerInterval       time.Duration
	FinishActionDelay       time.Duration
	RetryBaseDelay          time.Duration
	NowFunc                 func() time.Time
	HostStatusChecker       func() HostStatusResponse
	NMHostRegistrar         func() error
	StartupWarnings         []string
	ToolSources             map[string]video.ToolSource
	ToolDownloadOptions     video.DownloadOptions
	DiskMonitorInterval     time.Duration
	ProgressFlushInterval   time.Duration
	PartWriterFactory       func(partPath string, flags int) (engine.PartWriteTarget, error)
	StallThreshold          time.Duration
	Logf                    func(format string, args ...any)
}

// ProbeResponse is returned by POST /api/v1/probe.
type ProbeResponse struct {
	FinalURL     string `json:"finalUrl"`
	FileName     string `json:"fileName"`
	TotalSize    int64  `json:"totalSize"`
	AcceptRanges bool   `json:"acceptRanges"`
	ContentType  string `json:"contentType"`
	Category     string `json:"category"`
}

// AddRequest defines the parameters accepted by Manager.Add and POST /api/v1/downloads.
type AddRequest struct {
	URL            string            `json:"url"`
	Headers        map[string]string `json:"headers,omitempty"`
	CaptureID      string            `json:"captureId,omitempty"`
	FileName       string            `json:"fileName,omitempty"`
	SavePath       string            `json:"savePath,omitempty"`
	Category       string            `json:"category,omitempty"`
	MaxConns       int               `json:"maxConns,omitempty"`
	SpeedLimit     int64             `json:"speedLimit,omitempty"`
	QueueID        string            `json:"queueId,omitempty"`
	StartNow       bool              `json:"startNow"`
	Description    string            `json:"description,omitempty"`
	Kind           string            `json:"kind,omitempty"`
	AllowDuplicate bool              `json:"allowDuplicate,omitempty"`
	ShowProgress   bool              `json:"showProgress,omitempty"`
}

// AddResult is returned by Manager.Add. When Duplicate is true, ExistingID
// identifies the unfinished download that already matches FinalURL.
type AddResult struct {
	Duplicate  bool                 `json:"duplicate,omitempty"`
	ExistingID string               `json:"existingId,omitempty"`
	Download   store.DownloadRecord `json:"download"`
}

type cachedProbe struct {
	res       *engine.ProbeResult
	expiresAt time.Time
}

type inflightProbe struct {
	done chan struct{}
	res  *engine.ProbeResult
	err  error
}

const probeCacheTTL = 2 * time.Minute

type activeDownload struct {
	dl            *engine.Downloader
	queueID       string
	filePath      string
	volumeKey     string
	done          chan struct{}
	speedBps      int64
	etaSeconds    int64
	downloaded    int64
	totalSize            int64
	transitioning        string
	diskStalled          bool
	firstProgressLogged  bool
}

// Manager coordinates downloads, queues, scheduling, persistence, bandwidth
// limits, capture requests, and real-time event fan-out.
type Manager struct {
	store                   *store.Store
	secrets                 *secrets.Store
	bus                     *EventBus
	torrentMu               sync.Mutex
	torrentSvc              *torrentsvc.Service
	disableTorrentDiscovery bool
	dataDir                 string
	downloadsRoot           string
	toolsDir                string
	uiLauncher              func() error
	videoUILauncher         func(requestID string) error
	onExitApp               func()
	powerRunner             func(action string) error
	schedulerInterval       time.Duration
	finishActionDelay       time.Duration
	retryBaseDelay          time.Duration
	nowFunc                 func() time.Time
	hostStatusChecker       func() HostStatusResponse
	nmhostRegistrar         func() error
	toolSources             map[string]video.ToolSource
	toolDownloadOpts        video.DownloadOptions
	diskMonitorInterval     time.Duration
	progressFlushInterval   time.Duration
	partWriterFactory       func(partPath string, flags int) (engine.PartWriteTarget, error)
	stallThreshold          time.Duration
	logf                    func(format string, args ...any)

	ctx    context.Context
	cancel context.CancelFunc
	wg     sync.WaitGroup

	mu                      sync.Mutex
	settings                store.Settings
	proxyHasAuth            bool
	proxyAuthHost           string
	captureSecrets          map[string]captureSecretEntry
	active                  map[string]*activeDownload
	activeVideos     map[string]*activeVideoDownload
	activeTorrents   map[string]*activeTorrentMetrics
	wantStart        map[string]bool
	startedQueues    map[string]bool
	pendingFinish    map[string]context.CancelFunc
	lastSchedStart   map[string]string
	lastSchedStop    map[string]string
	pendingCaptures  []queuedCapture
	pendingVideos    []queuedVideoDetection
	videoContexts    map[string]storedVideoContext
	pendingLogs      []map[string]any
	extPresence      map[string]extensionEntry
	extLastConnected map[string]bool
	toolPaths        map[string]string
	toolJob          video.ToolInstallJob
	toolJobCancel    context.CancelFunc
	progressDirty    map[string]store.ProgressUpdate
	watchedProgress         map[string]bool
	watchedSynced           bool
	openingWindowUntil      map[string]time.Time
	recentShowProgress      map[string]time.Time
	probeCache              map[string]cachedProbe
	probeInflight           map[string]*inflightProbe
	pendingProbes           map[string]*engine.ProbeResult
	pendingProbeCancels     map[string]context.CancelFunc
	sharedTransportProxy    string
	sharedProbeTransport    *http.Transport
	sharedDownloadTransport *http.Transport
}

// New initializes a Manager on top of st, normalizes interrupted downloads on
// startup, applies saved global bandwidth settings, and starts the scheduler.
func New(st *store.Store, cfg Config) (*Manager, error) {
	if st == nil {
		return nil, errors.New("manager: store is nil")
	}

	dlRoot := strings.TrimSpace(cfg.DownloadsRoot)
	if dlRoot == "" {
		resolved, err := appdirs.DownloadsRoot()
		if err != nil {
			return nil, fmt.Errorf("manager: resolve downloads root: %w", err)
		}
		dlRoot = resolved
	}

	settings, err := st.LoadSettings(dlRoot)
	if err != nil {
		return nil, fmt.Errorf("manager: load settings: %w", err)
	}
	engine.SetGlobalLimit(settings.GlobalSpeedLimit)

	nowFn := cfg.NowFunc
	if nowFn == nil {
		nowFn = time.Now
	}

	dataDir := strings.TrimSpace(cfg.DataDir)
	if dataDir == "" {
		if resolvedData, err := appdirs.DataDir(); err == nil {
			dataDir = resolvedData
		} else {
			dataDir = dlRoot
		}
	}

	// The BitTorrent client is intentionally NOT started here so novadropd
	// binds zero non-loopback / UDP ports at startup (preventing Windows
	// Defender Firewall popups). It is created lazily on first torrent use.
	ctx, cancel := context.WithCancel(context.Background())
	m := &Manager{
		store:                   st,
		secrets:                 secrets.NewStore(st),
		bus:                     NewEventBus(),
		disableTorrentDiscovery: cfg.DisableTorrentDiscovery,
		dataDir:                 dataDir,
		downloadsRoot:           dlRoot,
		toolsDir:                cfg.ToolsDir,
		uiLauncher:              cfg.UILauncher,
		videoUILauncher:         cfg.VideoUILauncher,
		onExitApp:               cfg.OnExitApp,
		powerRunner:             cfg.PowerRunner,
		schedulerInterval:       cfg.SchedulerInterval,
		finishActionDelay:       cfg.FinishActionDelay,
		retryBaseDelay:          cfg.RetryBaseDelay,
		nowFunc:                 nowFn,
		hostStatusChecker:       cfg.HostStatusChecker,
		nmhostRegistrar:         cfg.NMHostRegistrar,
		toolSources:             cfg.ToolSources,
		toolDownloadOpts:        cfg.ToolDownloadOptions,
		diskMonitorInterval:     cfg.DiskMonitorInterval,
		progressFlushInterval:   cfg.ProgressFlushInterval,
		partWriterFactory:       cfg.PartWriterFactory,
		stallThreshold:          cfg.StallThreshold,
		logf:                    cfg.Logf,
		ctx:                     ctx,
		cancel:                  cancel,
		settings:                settings,
		captureSecrets:          make(map[string]captureSecretEntry),
		active:                  make(map[string]*activeDownload),
		activeVideos:            make(map[string]*activeVideoDownload),
		activeTorrents:          make(map[string]*activeTorrentMetrics),
		wantStart:               make(map[string]bool),
		startedQueues:           make(map[string]bool),
		pendingFinish:           make(map[string]context.CancelFunc),
		lastSchedStart:          make(map[string]string),
		lastSchedStop:           make(map[string]string),
		extPresence:             make(map[string]extensionEntry),
		extLastConnected:        make(map[string]bool),
		toolPaths:               make(map[string]string),
		toolJob:                 video.ToolInstallJob{State: "idle"},
		videoContexts:           make(map[string]storedVideoContext),
		progressDirty:           make(map[string]store.ProgressUpdate),
		watchedProgress:         make(map[string]bool),
		openingWindowUntil:      make(map[string]time.Time),
		recentShowProgress:      make(map[string]time.Time),
		probeCache:              make(map[string]cachedProbe),
		probeInflight:           make(map[string]*inflightProbe),
		pendingProbes:           make(map[string]*engine.ProbeResult),
		pendingProbeCancels:     make(map[string]context.CancelFunc),
	}

	m.loadExtensionPresence()
	m.loadToolPaths()
	m.scrubLegacyData()

	for _, w := range cfg.StartupWarnings {
		if msg := strings.TrimSpace(w); msg != "" {
			m.pendingLogs = append(m.pendingLogs, map[string]any{
				"level":     "warning",
				"message":   msg,
				"timestamp": nowFn().UTC().Format(time.RFC3339),
			})
		}
	}

	if err := m.normalizeStartupDownloads(); err != nil {
		cancel()
		return nil, err
	}

	m.wg.Add(3)
	go func() {
		defer m.wg.Done()
		m.runScheduler(ctx)
	}()
	go func() {
		defer m.wg.Done()
		m.runProgressDBFlusher(ctx)
	}()
	go func() {
		defer m.wg.Done()
		m.runDiskSpaceMonitor(ctx)
	}()

	return m, nil
}

// DrainPendingLogs returns and clears any startup/recovery warning log entries
// queued before a UI WebSocket client connected.
func (m *Manager) DrainPendingLogs() []map[string]any {
	m.mu.Lock()
	defer m.mu.Unlock()
	if len(m.pendingLogs) == 0 {
		return nil
	}
	out := m.pendingLogs
	m.pendingLogs = nil
	return out
}

func (m *Manager) normalizeStartupDownloads() error {
	queues, err := m.store.ListQueues()
	if err != nil {
		return fmt.Errorf("manager: startup list queues: %w", err)
	}
	scheduledQueues := make(map[string]bool, len(queues))
	for _, q := range queues {
		if q.Enabled && strings.TrimSpace(q.StartTime) != "" {
			scheduledQueues[q.ID] = true
		}
	}

	downloads, err := m.store.ListDownloads(store.DownloadFilter{})
	if err != nil {
		return fmt.Errorf("manager: startup list downloads: %w", err)
	}
	for i := range downloads {
		d := downloads[i]
		if d.Status == engine.StatusCancelled || d.Status == engine.StatusCancelling || d.Status == "canceled" {
			m.deleteDownloadSecret(&d)
			if d.Status != engine.StatusCancelled {
				d.Status = engine.StatusCancelled
				d.Downloaded = 0
			}
			_ = m.store.UpdateDownload(&d)
			if d.FilePath != "" {
				go m.deletePartFilesWithRetry(d.FilePath)
			}
			continue
		}
		if d.Status == engine.StatusDownloading || d.Status == engine.StatusPausing {
			d.Status = engine.StatusPaused
			if err := m.store.UpdateDownload(&d); err != nil {
				return fmt.Errorf("manager: startup pause downloading %s: %w", d.ID, err)
			}
			continue
		}
		if d.Status == engine.StatusQueued && !scheduledQueues[d.QueueID] {
			d.Status = engine.StatusPaused
			if err := m.store.UpdateDownload(&d); err != nil {
				return fmt.Errorf("manager: startup pause queued %s: %w", d.ID, err)
			}
		}
	}
	return nil
}

// EventBus returns the manager's non-blocking event fan-out bus.
func (m *Manager) EventBus() *EventBus {
	return m.bus
}

// Close stops the scheduler, cancels pending finish countdowns, pauses all
// running downloads cleanly without deleting partial files, flushes batched
// progress to SQLite, and returns within a bounded deadline even if a disk
// write is stalled.
func (m *Manager) Close() {
	m.mu.Lock()
	for id, cancel := range m.pendingFinish {
		cancel()
		delete(m.pendingFinish, id)
	}
	actives := make([]*activeDownload, 0, len(m.active))
	for _, act := range m.active {
		actives = append(actives, act)
	}
	vids := make([]*activeVideoDownload, 0, len(m.activeVideos))
	for _, v := range m.activeVideos {
		vids = append(vids, v)
	}
	m.wantStart = make(map[string]bool)
	m.startedQueues = make(map[string]bool)
	m.mu.Unlock()

	// Signal every active download in parallel without blocking on stalled disk I/O.
	for _, act := range actives {
		act.dl.RequestPauseAsync()
	}
	for _, v := range vids {
		go v.runner.Pause()
	}

	// Wait briefly for network goroutines to settle and flush final sidecars.
	waitDeadline := time.NewTimer(1800 * time.Millisecond)
	defer waitDeadline.Stop()
	for _, act := range actives {
		select {
		case <-act.done:
		case <-waitDeadline.C:
		}
	}
	for _, v := range vids {
		select {
		case <-v.done:
		case <-waitDeadline.C:
		}
	}

	m.flushDirtyProgress()
	m.cancel()

	wgDone := make(chan struct{})
	go func() {
		m.wg.Wait()
		close(wgDone)
	}()
	select {
	case <-wgDone:
	case <-time.After(1 * time.Second):
	}

	m.torrentMu.Lock()
	tsvc := m.torrentSvc
	m.torrentMu.Unlock()
	if tsvc != nil {
		tsvc.Close()
	}
	if m.secrets != nil {
		m.secrets.Close()
	}
}

// Settings returns a copy of the current application settings.
func (m *Manager) Settings() store.Settings {
	m.mu.Lock()
	defer m.mu.Unlock()
	cp := m.settings
	cp.Proxy = redact.ProxyURL(m.settings.Proxy)
	cp.ProxyHasAuth = m.proxyHasAuth
	cp.CaptureExtensions = append([]string(nil), m.settings.CaptureExtensions...)
	cp.CaptureExcludedHosts = append([]string(nil), m.settings.CaptureExcludedHosts...)
	if m.settings.CategoryDirs != nil {
		cp.CategoryDirs = make(map[string]string, len(m.settings.CategoryDirs))
		for k, v := range m.settings.CategoryDirs {
			cp.CategoryDirs[k] = v
		}
	}
	return cp
}

// UpdateSettings validates, persists, and applies updated application settings.
func (m *Manager) UpdateSettings(next store.Settings) (store.Settings, error) {
	normalized := store.NormalizeSettings(next, m.downloadsRoot)

	sanitizedProxy, proxyHost, proxyAuth := parseProxyWithAuth(normalized.Proxy)
	normalized.Proxy = sanitizedProxy

	m.mu.Lock()
	prevAuthHost := m.proxyAuthHost
	prevHasAuth := m.proxyHasAuth
	m.mu.Unlock()

	var nextHasAuth bool
	var nextAuthHost string
	if proxyAuth != nil {
		if err := m.secrets.PutJSONWithID(proxyAuthSecretID, "proxy_auth", proxyAuth); err != nil {
			return store.Settings{}, fmt.Errorf("store proxy credentials: %w", err)
		}
		nextHasAuth = true
		nextAuthHost = proxyHost
	} else if proxyHost != "" && prevHasAuth && strings.EqualFold(proxyHost, prevAuthHost) {
		// Sanitized proxy for the same host (e.g. Options dialog round-trip):
		// preserve the existing sealed credentials.
		nextHasAuth = true
		nextAuthHost = prevAuthHost
	} else {
		_ = m.secrets.Delete(proxyAuthSecretID)
		nextHasAuth = false
		nextAuthHost = ""
	}
	normalized.ProxyHasAuth = nextHasAuth

	if err := m.store.SaveSettings(normalized); err != nil {
		return store.Settings{}, err
	}

	engine.SetGlobalLimit(normalized.GlobalSpeedLimit)
	m.torrentMu.Lock()
	tsvc := m.torrentSvc
	m.torrentMu.Unlock()
	if tsvc != nil {
		tsvc.UpdatePolicy(normalized.TorrentUploadLimit, torrentsvc.SeedingPolicy{
			SeedAfterFinish:  normalized.SeedAfterFinish,
			SeedRatioLimit:   normalized.SeedRatioLimit,
			SeedMinutesLimit: normalized.SeedMinutesLimit,
		})
	}

	m.mu.Lock()
	m.settings = normalized
	m.proxyHasAuth = nextHasAuth
	m.proxyAuthHost = nextAuthHost
	// Force shared HTTP transports to rebuild with updated proxy credentials.
	m.sharedTransportProxy = ""
	m.sharedProbeTransport = nil
	m.sharedDownloadTransport = nil
	m.mu.Unlock()

	return m.Settings(), nil
}

func cloneProbeResult(p *engine.ProbeResult) *engine.ProbeResult {
	if p == nil {
		return nil
	}
	cp := *p
	return &cp
}

// probeCacheKey builds a stable key from the URL and a SHA-256 hash of
// request headers that can affect the response (Authorization, Cookie,
// Referer, User-Agent).
func probeCacheKey(rawURL string, headers map[string]string) string {
	u := strings.TrimSpace(rawURL)
	if u == "" {
		return ""
	}
	if len(headers) == 0 {
		return u
	}
	keys := make([]string, 0, len(headers))
	norm := make(map[string]string, len(headers))
	for k, v := range headers {
		lk := strings.ToLower(strings.TrimSpace(k))
		if lk == "" || strings.TrimSpace(v) == "" {
			continue
		}
		if lk == "authorization" || lk == "cookie" || lk == "referer" || lk == "user-agent" {
			norm[lk] = strings.TrimSpace(v)
			keys = append(keys, lk)
		}
	}
	if len(keys) == 0 {
		return u
	}
	sort.Strings(keys)
	h := sha256.New()
	for _, k := range keys {
		h.Write([]byte(k))
		h.Write([]byte{'='})
		h.Write([]byte(norm[k]))
		h.Write([]byte{'\n'})
	}
	return u + "|" + hex.EncodeToString(h.Sum(nil)[:8])
}

func (m *Manager) lookupProbeCache(rawURL string, headers map[string]string) (*engine.ProbeResult, bool) {
	key := probeCacheKey(rawURL, headers)
	if key == "" {
		return nil, false
	}
	now := m.nowFunc()
	m.mu.Lock()
	entry, ok := m.probeCache[key]
	m.mu.Unlock()
	if ok && now.Before(entry.expiresAt) && entry.res != nil {
		return cloneProbeResult(entry.res), true
	}
	return nil, false
}

// probeCached returns a recently cached probe result for rawURL+headers (within
// probeCacheTTL) or coalesces with an in-flight probe (such as capture
// enrichment) so clicking "Start Download" does not repeat a 5-15s HEAD/GET.
func (m *Manager) probeCached(
	ctx context.Context,
	client *http.Client,
	rawURL string,
	headers map[string]string,
) (*engine.ProbeResult, error) {
	key := probeCacheKey(rawURL, headers)
	if key == "" {
		return engine.Probe(ctx, client, rawURL, headers)
	}

	now := m.nowFunc()
	m.mu.Lock()
	if entry, ok := m.probeCache[key]; ok && now.Before(entry.expiresAt) && entry.res != nil {
		res := cloneProbeResult(entry.res)
		m.mu.Unlock()
		return res, nil
	}
	if call, ok := m.probeInflight[key]; ok {
		m.mu.Unlock()
		select {
		case <-call.done:
			return cloneProbeResult(call.res), call.err
		case <-ctx.Done():
			return nil, ctx.Err()
		}
	}
	call := &inflightProbe{done: make(chan struct{})}
	m.probeInflight[key] = call
	m.mu.Unlock()

	res, err := engine.Probe(ctx, client, rawURL, headers)

	m.mu.Lock()
	call.res = cloneProbeResult(res)
	call.err = err
	delete(m.probeInflight, key)
	if err == nil && res != nil {
		exp := m.nowFunc().Add(probeCacheTTL)
		if len(m.probeCache) > 64 {
			cutoff := m.nowFunc()
			for k, v := range m.probeCache {
				if !cutoff.Before(v.expiresAt) {
					delete(m.probeCache, k)
				}
			}
		}
		m.probeCache[key] = cachedProbe{res: cloneProbeResult(res), expiresAt: exp}
		if fin := strings.TrimSpace(res.FinalURL); fin != "" {
			finKey := probeCacheKey(fin, headers)
			if finKey != "" && finKey != key {
				m.probeCache[finKey] = cachedProbe{res: cloneProbeResult(res), expiresAt: exp}
			}
		}
	}
	close(call.done)
	m.mu.Unlock()

	return cloneProbeResult(res), err
}

// Probe inspects rawURL with optional request headers and categorizes the
// resolved file name.
func (m *Manager) Probe(ctx context.Context, rawURL string, headers map[string]string) (*ProbeResponse, error) {
	if err := engine.ValidateHeaders(headers); err != nil {
		return nil, err
	}
	cleanURL, basicAuth, hadUserinfo, err := engine.ExtractAndStripURLUserinfo(rawURL)
	if err != nil {
		return nil, fmt.Errorf("probe: invalid URL")
	}
	cfg := m.Settings()
	mergedHeaders := mergeDefaultHeaders(headers, cfg.UserAgent)
	if hadUserinfo && basicAuth != "" && headerLookup(mergedHeaders, "Authorization") == "" {
		mergedHeaders["Authorization"] = basicAuth
	}
	client := m.buildProbeHTTPClient(cfg)

	res, err := m.probeCached(ctx, client, cleanURL, mergedHeaders)
	if err != nil {
		return nil, errors.New(redact.Error(err))
	}
	return &ProbeResponse{
		FinalURL:     engine.StripURLUserinfo(res.FinalURL),
		FileName:     res.FileName,
		TotalSize:    res.TotalSize,
		AcceptRanges: res.AcceptRanges,
		ContentType:  res.ContentType,
		Category:     appdirs.CategoryFor(res.FileName),
	}, nil
}

// Add validates req.URL, checks for an immediate unfinished duplicate, persists
// the record, and publishes the "added" event.
//
// Fix A (Acknowledge First, Probe Later): when StartNow is true and the URL is
// not already in the probe cache, Add returns HTTP 201 immediately (< 200 ms)
// with status "queued" (rendered as Connecting in the UI) and runs Probe, final
// naming, duplicate-on-redirect, disk-space precheck, and engine start in the
// background so a slow server never delays the progress window.
func (m *Manager) Add(ctx context.Context, req AddRequest) (*AddResult, error) {
	rawURL := strings.TrimSpace(req.URL)
	if rawURL == "" {
		return nil, errors.New("add download: URL is required")
	}
	if err := engine.ValidateHeaders(req.Headers); err != nil {
		return nil, fmt.Errorf("add download: %w", err)
	}
	cleanURL, basicAuth, hadUserinfo, parseErr := engine.ExtractAndStripURLUserinfo(rawURL)
	if parseErr != nil {
		return nil, fmt.Errorf("add download: invalid URL %q", redact.URL(rawURL))
	}
	if parsed, err := url.Parse(cleanURL); err != nil || (parsed.Scheme != "http" && parsed.Scheme != "https") || parsed.Host == "" {
		return nil, fmt.Errorf("add download: invalid URL %q", redact.URL(rawURL))
	}
	rawURL = cleanURL

	cfg := m.Settings()
	combinedInput := req.Headers
	if req.CaptureID != "" {
		if capSens := m.lookupCaptureSecrets(req.CaptureID); len(capSens) > 0 {
			combinedInput = engine.MergeHeaders(capSens, req.Headers)
		}
	}
	mergedHeaders := mergeDefaultHeaders(combinedInput, cfg.UserAgent)
	if hadUserinfo && basicAuth != "" && headerLookup(mergedHeaders, "Authorization") == "" {
		mergedHeaders["Authorization"] = basicAuth
	}

	queueID := store.DefaultQueueID
	if strings.TrimSpace(req.QueueID) != "" {
		q, err := m.store.GetQueue(req.QueueID)
		if err != nil {
			return nil, fmt.Errorf("resolve queue %q: %w", req.QueueID, err)
		}
		queueID = q.ID
	}

	// Fast synchronous exact-URL duplicate check before any network call.
	if !req.AllowDuplicate {
		existing, err := m.store.FindUnfinishedByFinalURL(rawURL)
		if err == nil && existing != nil {
			m.overlayRuntime(existing)
			return &AddResult{
				Duplicate:  true,
				ExistingID: existing.ID,
				Download:   *existing,
			}, nil
		}
		if err != nil && !errors.Is(err, store.ErrNotFound) {
			return nil, err
		}
	}

	maxConns := req.MaxConns
	if maxConns <= 0 {
		maxConns = cfg.MaxConnsDefault
	}
	speedLimit := req.SpeedLimit
	if speedLimit <= 0 {
		speedLimit = cfg.PerDownloadLimit
	}
	kind := req.Kind
	if kind == "" {
		kind = store.KindHTTP
	}

	// Fast async path (Fix A): if StartNow is true and probe is not cached,
	// persist and publish immediately, then probe & start in the background.
	cachedProbe, hasCachedProbe := m.lookupProbeCache(rawURL, mergedHeaders)
	if req.StartNow && !hasCachedProbe {
		return m.addAsyncProbe(req, rawURL, cfg, mergedHeaders, queueID, maxConns, speedLimit, kind)
	}

	var (
		probe *engine.ProbeResult
		err   error
	)
	if hasCachedProbe {
		probe = cachedProbe
		trace.Log("daemon", "", "probe_done", map[string]any{"method": probe.Method, "size": probe.TotalSize, "cached": true})
	} else {
		client := m.buildProbeHTTPClient(cfg)
		trace.Log("daemon", "", "probe_start", map[string]any{"host": trace.SafeHost(rawURL)})
		probe, err = m.probeCached(ctx, client, rawURL, mergedHeaders)
		if err != nil {
			errMsg := redact.Error(err)
			trace.Log("daemon", "", "probe_done", map[string]any{"err": errMsg})
			return nil, errors.New(errMsg)
		}
		trace.Log("daemon", "", "probe_done", map[string]any{"method": probe.Method, "size": probe.TotalSize})
	}
	probe.FinalURL = engine.StripURLUserinfo(probe.FinalURL)

	if !req.AllowDuplicate && probe.FinalURL != "" && probe.FinalURL != rawURL {
		existing, err := m.store.FindUnfinishedByFinalURL(probe.FinalURL)
		if err == nil && existing != nil {
			m.overlayRuntime(existing)
			return &AddResult{
				Duplicate:  true,
				ExistingID: existing.ID,
				Download:   *existing,
			}, nil
		}
		if err != nil && !errors.Is(err, store.ErrNotFound) {
			return nil, err
		}
	}

	fileName, category, saveDir, filePath, err := m.resolveDownloadTarget(req, cfg, rawURL, probe)
	if err != nil {
		return nil, err
	}

	// Step 1.2 & 2.1: Validate FAT32 4 GiB limit and available free disk space
	// BEFORE creating the download record or .part file.
	if probe.TotalSize > 0 {
		if _, preErr := engine.CheckDestinationPreconditions(saveDir, probe.TotalSize, probe.TotalSize); preErr != nil {
			return nil, preErr
		}
	}

	pubHeaders, sensHeaders := engine.SplitHeaders(mergedHeaders)
	var secretID string
	if len(sensHeaders) > 0 {
		secID, sErr := m.secrets.PutJSON("download_headers", sensHeaders)
		if sErr != nil {
			return nil, fmt.Errorf("store download credentials: %w", sErr)
		}
		secretID = secID
	}

	rec := &store.DownloadRecord{
		ID:              newID(),
		Kind:            kind,
		URL:             rawURL,
		FinalURL:        engine.StripURLUserinfo(probe.FinalURL),
		FilePath:        filePath,
		FileName:        fileName,
		Category:        category,
		TotalSize:       probe.TotalSize,
		Downloaded:      0,
		Status:          engine.StatusQueued,
		ETASeconds:      -1,
		CreatedAt:       m.nowFunc().UTC().Format(time.RFC3339),
		Description:     req.Description,
		Referer:         engine.StripURLUserinfo(headerLookup(pubHeaders, "Referer")),
		UserAgent:       headerLookup(pubHeaders, "User-Agent"),
		Headers:         pubHeaders,
		HeadersSecretID: secretID,
		MaxConns:        maxConns,
		SpeedLimit:      speedLimit,
		QueueID:         queueID,
		AcceptRanges:    probe.AcceptRanges,
	}

	if err := m.store.CreateDownload(rec); err != nil {
		m.deleteDownloadSecret(rec)
		return nil, err
	}
	if req.CaptureID != "" {
		m.deleteCaptureSecrets(req.CaptureID)
	}
	trace.Log("daemon", rec.ID, "record_created", map[string]any{"size": rec.TotalSize})

	addedEvent := *rec
	if req.ShowProgress && req.StartNow {
		addedEvent.ShowProgress = true
		m.markOpeningProgressWindow(rec.ID)
	}
	m.bus.Publish(Event{
		Type: EventAdded,
		Data: addedEvent,
	})
	trace.Log("daemon", rec.ID, "added_event_published", map[string]any{"showProgress": addedEvent.ShowProgress})

	if req.StartNow {
		m.mu.Lock()
		m.wantStart[rec.ID] = true
		if probe != nil {
			m.pendingProbes[rec.ID] = cloneProbeResult(probe)
		}
		m.mu.Unlock()
		m.dispatchQueue(queueID)
	}

	latest, err := m.Get(rec.ID)
	if err != nil {
		return &AddResult{Download: *rec}, nil
	}
	return &AddResult{Download: *latest}, nil
}

func (m *Manager) markOpeningProgressWindow(id string) {
	now := m.nowFunc()
	m.mu.Lock()
	m.openingWindowUntil[id] = now.Add(10 * time.Second)
	m.recentShowProgress[id] = now.Add(30 * time.Second)
	m.mu.Unlock()
}

func (m *Manager) resolveDownloadTarget(
	req AddRequest,
	cfg store.Settings,
	rawURL string,
	probe *engine.ProbeResult,
) (fileName, category, saveDir, filePath string, err error) {
	incomingName := strings.TrimSpace(req.FileName)
	nameWasGenericOrEmpty := !engine.IsValidCaptureFileName(incomingName)
	if !nameWasGenericOrEmpty {
		fileName = engine.SanitizeFileName(incomingName)
	} else {
		in := engine.CaptureNameInput{
			ExtensionFileName: incomingName,
			OriginalURL:       rawURL,
		}
		if probe != nil {
			in.ProbeFileName = probe.FileName
			in.ProbeCDFileName = probe.ContentDispositionFileName
			in.FinalURL = probe.FinalURL
			in.MimeType = probe.ContentType
		}
		fileName = engine.ResolveCaptureFileName(in)
	}

	category = appdirs.CategoryFor(fileName)
	if strings.TrimSpace(req.Category) != "" {
		normCat := appdirs.NormalizeCategory(req.Category)
		if !nameWasGenericOrEmpty || !strings.EqualFold(normCat, appdirs.CategoryGeneral) {
			category = normCat
		}
	}

	if strings.TrimSpace(req.SavePath) != "" {
		saveDir = filepath.Clean(req.SavePath)
		if err = os.MkdirAll(saveDir, 0o755); err != nil {
			return "", "", "", "", fmt.Errorf("create save directory: %w", err)
		}
	} else if customDir := strings.TrimSpace(cfg.CategoryDirs[category]); customDir != "" {
		saveDir = filepath.Clean(customDir)
		if err = os.MkdirAll(saveDir, 0o755); err != nil {
			return "", "", "", "", fmt.Errorf("create category directory: %w", err)
		}
	} else {
		saveDir, err = appdirs.CategoryDirWithRoot(cfg.DownloadsRoot, category)
		if err != nil {
			return "", "", "", "", err
		}
	}

	filePath, err = m.resolveUniqueTargetPath(filepath.Join(saveDir, fileName))
	if err != nil {
		return "", "", "", "", err
	}
	fileName = filepath.Base(filePath)
	return fileName, category, saveDir, filePath, nil
}

func (m *Manager) addAsyncProbe(
	req AddRequest,
	rawURL string,
	cfg store.Settings,
	mergedHeaders map[string]string,
	queueID string,
	maxConns int,
	speedLimit int64,
	kind string,
) (*AddResult, error) {
	fileName, category, _, filePath, err := m.resolveDownloadTarget(req, cfg, rawURL, nil)
	if err != nil {
		return nil, err
	}

	pubHeaders, sensHeaders := engine.SplitHeaders(mergedHeaders)
	var secretID string
	if len(sensHeaders) > 0 {
		secID, sErr := m.secrets.PutJSON("download_headers", sensHeaders)
		if sErr != nil {
			return nil, fmt.Errorf("store download credentials: %w", sErr)
		}
		secretID = secID
	}

	rec := &store.DownloadRecord{
		ID:              newID(),
		Kind:            kind,
		URL:             rawURL,
		FinalURL:        rawURL,
		FilePath:        filePath,
		FileName:        fileName,
		Category:        category,
		TotalSize:       -1,
		Downloaded:      0,
		Status:          engine.StatusQueued,
		ETASeconds:      -1,
		CreatedAt:       m.nowFunc().UTC().Format(time.RFC3339),
		Description:     req.Description,
		Referer:         engine.StripURLUserinfo(headerLookup(pubHeaders, "Referer")),
		UserAgent:       headerLookup(pubHeaders, "User-Agent"),
		Headers:         pubHeaders,
		HeadersSecretID: secretID,
		MaxConns:        maxConns,
		SpeedLimit:      speedLimit,
		QueueID:         queueID,
	}

	if err := m.store.CreateDownload(rec); err != nil {
		m.deleteDownloadSecret(rec)
		return nil, err
	}
	if req.CaptureID != "" {
		m.deleteCaptureSecrets(req.CaptureID)
	}
	trace.Log("daemon", rec.ID, "record_created", map[string]any{"size": rec.TotalSize, "asyncProbe": true})

	addedEvent := *rec
	if req.ShowProgress {
		addedEvent.ShowProgress = true
		m.markOpeningProgressWindow(rec.ID)
	}
	m.bus.Publish(Event{
		Type: EventAdded,
		Data: addedEvent,
	})
	trace.Log("daemon", rec.ID, "added_event_published", map[string]any{"showProgress": addedEvent.ShowProgress, "asyncProbe": true})

	probeCtx, probeCancel := context.WithCancel(m.ctx)
	m.mu.Lock()
	m.pendingProbeCancels[rec.ID] = probeCancel
	m.mu.Unlock()

	recCopy := *rec
	m.wg.Add(1)
	go func() {
		defer m.wg.Done()
		defer func() {
			probeCancel()
			m.mu.Lock()
			delete(m.pendingProbeCancels, recCopy.ID)
			m.mu.Unlock()
		}()
		m.probeAndStartAsync(probeCtx, recCopy, req, cfg, mergedHeaders)
	}()

	return &AddResult{Download: *rec}, nil
}

func (m *Manager) probeAndStartAsync(
	probeCtx context.Context,
	initialRec store.DownloadRecord,
	req AddRequest,
	cfg store.Settings,
	mergedHeaders map[string]string,
) {
	client := m.buildProbeHTTPClient(cfg)
	trace.Log("daemon", initialRec.ID, "probe_start", map[string]any{"host": trace.SafeHost(initialRec.URL), "async": true})
	probe, err := m.probeCached(engine.WithProbeTraceID(probeCtx, initialRec.ID), client, initialRec.URL, mergedHeaders)
	if err != nil {
		errMsg := redact.Error(err)
		trace.Log("daemon", initialRec.ID, "probe_done", map[string]any{"err": errMsg, "async": true})
		cur, gErr := m.store.GetDownload(initialRec.ID)
		if gErr != nil || cur.Status == engine.StatusCancelled || cur.Status == engine.StatusCancelling || cur.Status == engine.StatusPaused {
			return
		}
		cur.Status = engine.StatusError
		cur.ErrorMessage = errMsg
		_ = m.store.UpdateDownload(cur)
		m.bus.Publish(Event{Type: EventState, Data: *cur})
		return
	}
	probe.FinalURL = engine.StripURLUserinfo(probe.FinalURL)
	trace.Log("daemon", initialRec.ID, "probe_done", map[string]any{"method": probe.Method, "size": probe.TotalSize, "async": true})

	cur, gErr := m.store.GetDownload(initialRec.ID)
	if gErr != nil || cur.Status == engine.StatusCancelled || cur.Status == engine.StatusCancelling || cur.Status == engine.StatusPaused {
		return
	}

	// Check redirected URL duplicate against any OTHER unfinished download.
	if !req.AllowDuplicate && probe.FinalURL != "" && probe.FinalURL != initialRec.URL {
		if existing, fErr := m.store.FindUnfinishedByFinalURL(probe.FinalURL); fErr == nil && existing != nil && existing.ID != cur.ID {
			cur.Status = engine.StatusError
			cur.ErrorMessage = "A download for this URL already exists"
			_ = m.store.UpdateDownload(cur)
			m.bus.Publish(Event{Type: EventState, Data: *cur})
			return
		}
	}

	// Recompute final filename/category/path using probe metadata.
	incomingName := strings.TrimSpace(req.FileName)
	nameWasGenericOrEmpty := !engine.IsValidCaptureFileName(incomingName)
	var finalName string
	if !nameWasGenericOrEmpty {
		finalName = engine.SanitizeFileName(incomingName)
	} else {
		finalName = engine.ResolveCaptureFileName(engine.CaptureNameInput{
			ExtensionFileName: incomingName,
			ProbeFileName:     probe.FileName,
			ProbeCDFileName:   probe.ContentDispositionFileName,
			FinalURL:          probe.FinalURL,
			OriginalURL:       initialRec.URL,
			MimeType:          probe.ContentType,
		})
	}
	finalCat := appdirs.CategoryFor(finalName)
	if strings.TrimSpace(req.Category) != "" {
		normCat := appdirs.NormalizeCategory(req.Category)
		if !nameWasGenericOrEmpty || !strings.EqualFold(normCat, appdirs.CategoryGeneral) {
			finalCat = normCat
		}
	}
	saveDir := filepath.Dir(cur.FilePath)
	if strings.TrimSpace(req.SavePath) == "" {
		if customDir := strings.TrimSpace(cfg.CategoryDirs[finalCat]); customDir != "" {
			saveDir = filepath.Clean(customDir)
			_ = os.MkdirAll(saveDir, 0o755)
		} else if resolvedDir, dirErr := appdirs.CategoryDirWithRoot(cfg.DownloadsRoot, finalCat); dirErr == nil {
			saveDir = resolvedDir
		}
	}
	desiredPath := filepath.Join(saveDir, finalName)
	finalPath := cur.FilePath
	if !strings.EqualFold(desiredPath, cur.FilePath) {
		if uniq, uErr := m.resolveUniqueTargetPath(desiredPath); uErr == nil {
			finalPath = uniq
			finalName = filepath.Base(uniq)
		}
	} else {
		finalName = filepath.Base(cur.FilePath)
	}

	// FAT32 4 GiB limit and available free disk space precheck.
	if probe.TotalSize > 0 {
		if _, preErr := engine.CheckDestinationPreconditions(saveDir, probe.TotalSize, probe.TotalSize); preErr != nil {
			cur.FinalURL = probe.FinalURL
			cur.FileName = finalName
			cur.FilePath = finalPath
			cur.Category = finalCat
			cur.TotalSize = probe.TotalSize
			cur.AcceptRanges = probe.AcceptRanges
			cur.Status = engine.StatusError
			cur.ErrorMessage = preErr.Error()
			_ = m.store.UpdateDownload(cur)
			m.bus.Publish(Event{Type: EventState, Data: *cur})
			return
		}
	}

	cur.FinalURL = probe.FinalURL
	cur.FileName = finalName
	cur.FilePath = finalPath
	cur.Category = finalCat
	cur.TotalSize = probe.TotalSize
	cur.AcceptRanges = probe.AcceptRanges
	if err := m.store.UpdateDownload(cur); err != nil {
		return
	}
	m.bus.Publish(Event{Type: EventState, Data: *cur})

	m.mu.Lock()
	m.wantStart[cur.ID] = true
	m.pendingProbes[cur.ID] = cloneProbeResult(probe)
	m.mu.Unlock()
	m.dispatchQueue(cur.QueueID)
}

// RelayUICommand broadcasts a UI coordination command (e.g. focusing an
// existing progress window) to all connected WebSocket clients.
func (m *Manager) RelayUICommand(target, cmd string) {
	target = strings.TrimSpace(target)
	cmd = strings.TrimSpace(cmd)
	if target == "" || cmd == "" {
		return
	}
	m.bus.Publish(Event{
		Type:   EventUICommand,
		Target: target,
		Cmd:    cmd,
		Data: map[string]string{
			"target": target,
			"cmd":    cmd,
		},
	})
}

// UpdateDownloadMeta updates mutable metadata on a download (target queue and
// per-download speed limit) and applies speed-limit changes live if running.
func (m *Manager) UpdateDownloadMeta(id string, queueID *string, speedLimit *int64) (*store.DownloadRecord, error) {
	rec, err := m.store.GetDownload(id)
	if err != nil {
		return nil, err
	}
	if queueID != nil && strings.TrimSpace(*queueID) != "" {
		q, err := m.store.GetQueue(*queueID)
		if err != nil {
			return nil, err
		}
		rec.QueueID = q.ID
	}
	if speedLimit != nil {
		lim := *speedLimit
		if lim < 0 {
			lim = 0
		}
		rec.SpeedLimit = lim
		m.mu.Lock()
		if act, ok := m.active[id]; ok {
			act.dl.SetLimit(lim)
		}
		m.mu.Unlock()
	}
	if err := m.store.UpdateDownload(rec); err != nil {
		return nil, err
	}
	m.overlayRuntime(rec)
	m.bus.Publish(Event{Type: EventState, Data: *rec})
	return rec, nil
}

// Get retrieves a download by ID overlaid with live transfer metrics.
func (m *Manager) Get(id string) (*store.DownloadRecord, error) {
	rec, err := m.store.GetDownload(id)
	if err != nil {
		return nil, err
	}
	m.overlayRuntime(rec)
	return rec, nil
}

// List returns all downloads matching filter overlaid with live transfer metrics.
func (m *Manager) List(filter store.DownloadFilter) ([]store.DownloadRecord, error) {
	items, err := m.store.ListDownloads(filter)
	if err != nil {
		return nil, err
	}
	for i := range items {
		m.overlayRuntime(&items[i])
	}
	return items, nil
}

func (m *Manager) overlayRuntime(rec *store.DownloadRecord) {
	m.mu.Lock()
	if act, ok := m.active[rec.ID]; ok {
		rec.SpeedBps = act.speedBps
		rec.ETASeconds = act.etaSeconds
		if act.downloaded > rec.Downloaded {
			rec.Downloaded = act.downloaded
		}
		if act.transitioning != "" {
			rec.Status = act.transitioning
		} else {
			rec.Status = engine.StatusDownloading
		}
	} else if vact, ok := m.activeVideos[rec.ID]; ok {
		rec.SpeedBps = vact.speedBps
		rec.ETASeconds = vact.etaSeconds
		if vact.downloaded > rec.Downloaded {
			rec.Downloaded = vact.downloaded
		}
		if vact.totalSize > 0 {
			rec.TotalSize = vact.totalSize
		}
		rec.Status = engine.StatusDownloading
	} else if tact, ok := m.activeTorrents[rec.ID]; ok && tact.active {
		rec.SpeedBps = tact.speedBps
		rec.ETASeconds = tact.etaSeconds
		rec.Downloaded = tact.downloaded
		if tact.totalSize > 0 {
			rec.TotalSize = tact.totalSize
		}
	} else {
		rec.SpeedBps = 0
		if rec.Status == engine.StatusCompleted {
			rec.ETASeconds = 0
		} else {
			rec.ETASeconds = -1
		}
	}
	m.mu.Unlock()
}

// OverlayRecentShowProgress marks downloads that were started with
// showProgress:true within the last 30 seconds (used exclusively by WebSocket
// reconnect recovery queries so GET /downloads never exposes stored flags).
func (m *Manager) OverlayRecentShowProgress(items []store.DownloadRecord) {
	now := m.nowFunc()
	m.mu.Lock()
	for i := range items {
		if exp, ok := m.recentShowProgress[items[i].ID]; ok {
			if now.Before(exp) {
				items[i].ShowProgress = true
			} else {
				delete(m.recentShowProgress, items[i].ID)
			}
		}
	}
	m.mu.Unlock()
}

// Pause immediately initiates a non-blocking pause on a downloading or queued
// download. Active downloads transition to "pausing" immediately (< 100 ms)
// and publish "paused" once the network side stops.
func (m *Manager) Pause(id string) (*store.DownloadRecord, error) {
	rec, err := m.store.GetDownload(id)
	if err != nil {
		return nil, err
	}

	if rec.Kind == store.KindTorrent {
		if tsvc := m.currentTorrentService(); tsvc != nil {
			_ = tsvc.Pause(id)
		}
		m.mu.Lock()
		if tm, ok := m.activeTorrents[id]; ok {
			tm.active = false
			tm.speedBps = 0
		}
		m.mu.Unlock()
		rec.Status = engine.StatusPaused
		_ = m.store.UpdateDownload(rec)
		m.bus.Publish(Event{Type: EventState, Data: *rec})
		return m.Get(id)
	}

	m.mu.Lock()
	act, running := m.active[id]
	vact, vidRunning := m.activeVideos[id]
	probeCancel := m.pendingProbeCancels[id]
	delete(m.wantStart, id)
	if running {
		act.transitioning = engine.StatusPausing
	}
	m.mu.Unlock()

	if probeCancel != nil {
		probeCancel()
	}

	if running {
		rec.Status = engine.StatusPausing
		rec.SpeedBps = 0
		rec.ETASeconds = -1
		_ = m.store.UpdateDownload(rec)
		m.bus.Publish(Event{Type: EventState, Data: *rec})
		act.dl.RequestPauseAsync()
		return rec, nil
	}
	if vidRunning {
		rec.Status = engine.StatusPausing
		rec.SpeedBps = 0
		rec.ETASeconds = -1
		_ = m.store.UpdateDownload(rec)
		m.bus.Publish(Event{Type: EventState, Data: *rec})
		go vact.runner.Pause()
		return rec, nil
	}

	if rec.Status != engine.StatusCompleted && rec.Status != engine.StatusPaused {
		rec.Status = engine.StatusPaused
		if err := m.store.UpdateDownload(rec); err != nil {
			return nil, err
		}
		m.bus.Publish(Event{Type: EventState, Data: *rec})
	}
	m.dispatchQueue(rec.QueueID)
	return m.Get(id)
}

// Resume starts or resumes a paused, queued, cancelled, or errored download
// subject to its queue's max_concurrent limit.
func (m *Manager) Resume(id string) (*store.DownloadRecord, error) {
	rec, err := m.store.GetDownload(id)
	if err != nil {
		return nil, err
	}
	if rec.Status == engine.StatusCompleted {
		return m.Get(id)
	}

	if rec.Kind == store.KindVideo {
		m.launchVideoRunner(*rec, filepath.Dir(rec.FilePath))
		return m.Get(id)
	}
	if rec.Kind == store.KindTorrent {
		tsvc, err := m.ensureTorrentService(false)
		if err != nil {
			return nil, err
		}
		if err := tsvc.Resume(id); err == nil {
			m.mu.Lock()
			if tm, ok := m.activeTorrents[id]; ok {
				tm.active = true
			}
			m.mu.Unlock()
			rec.Status = engine.StatusDownloading
			_ = m.store.UpdateDownload(rec)
			m.bus.Publish(Event{Type: EventState, Data: *rec})
		}
		return m.Get(id)
	}

	// Precheck FAT32 and remaining free disk space before resuming.
	if rec.TotalSize > 0 && rec.FilePath != "" {
		rem := rec.TotalSize - rec.Downloaded
		if rem < 0 {
			rem = 0
		}
		if _, preErr := engine.CheckDestinationPreconditions(filepath.Dir(rec.FilePath), rec.TotalSize, rem); preErr != nil {
			return nil, preErr
		}
	}

	m.mu.Lock()
	_, running := m.active[id]
	if !running {
		m.wantStart[id] = true
	}
	m.mu.Unlock()

	if running {
		return m.Get(id)
	}

	if rec.Status != engine.StatusQueued {
		rec.Status = engine.StatusQueued
		rec.ErrorMessage = ""
		if err := m.store.UpdateDownload(rec); err != nil {
			return nil, err
		}
		m.bus.Publish(Event{Type: EventState, Data: *rec})
	}

	m.dispatchQueue(rec.QueueID)
	return m.Get(id)
}

// Cancel immediately initiates a non-blocking cancel. Active downloads return
// status "cancelling" in < 100 ms; once network workers exit, status becomes
// "cancelled", and .part / .novadrop cleanup runs asynchronously in background
// with retries if the disk handle is still busy.
func (m *Manager) Cancel(id string) (*store.DownloadRecord, error) {
	rec, err := m.store.GetDownload(id)
	if err != nil {
		return nil, err
	}

	if rec.Kind == store.KindTorrent {
		if tsvc := m.currentTorrentService(); tsvc != nil {
			_ = tsvc.Pause(id)
		}
	}

	m.mu.Lock()
	act, running := m.active[id]
	vact, vidRunning := m.activeVideos[id]
	probeCancel := m.pendingProbeCancels[id]
	delete(m.wantStart, id)
	delete(m.progressDirty, id)
	if running {
		act.transitioning = engine.StatusCancelling
	}
	m.mu.Unlock()

	if probeCancel != nil {
		probeCancel()
	}

	if running {
		filePath := rec.FilePath
		act.dl.SetCleanupOnClose(func() {
			m.deletePartFilesWithRetry(filePath)
		})
		rec.Status = engine.StatusCancelling
		rec.SpeedBps = 0
		rec.ETASeconds = -1
		_ = m.store.UpdateDownload(rec)
		m.bus.Publish(Event{Type: EventState, Data: *rec})
		act.dl.RequestCancelAsync()
		return rec, nil
	}

	if vidRunning {
		filePath := rec.FilePath
		rec.Status = engine.StatusCancelling
		rec.SpeedBps = 0
		rec.ETASeconds = -1
		_ = m.store.UpdateDownload(rec)
		m.bus.Publish(Event{Type: EventState, Data: *rec})
		go func() {
			vact.runner.Cancel()
			<-vact.done
			m.deletePartFilesWithRetry(filePath)
			if cur, gErr := m.store.GetDownload(id); gErr == nil && cur.Status != engine.StatusCompleted {
				cur.Status = engine.StatusCancelled
				cur.Downloaded = 0
				cur.ErrorMessage = ""
				cur.SpeedBps = 0
				cur.ETASeconds = -1
				_ = m.store.UpdateDownload(cur)
				m.bus.Publish(Event{Type: EventState, Data: *cur})
			}
		}()
		return rec, nil
	}

	if rec.Status != engine.StatusCompleted {
		m.deleteDownloadSecret(rec)
		rec.Status = engine.StatusCancelled
		rec.Downloaded = 0
		rec.ErrorMessage = ""
		rec.SpeedBps = 0
		rec.ETASeconds = -1
		if err := m.store.UpdateDownload(rec); err != nil {
			return nil, err
		}
		m.bus.Publish(Event{Type: EventState, Data: *rec})
		go m.deletePartFilesWithRetry(rec.FilePath)
	}

	m.dispatchQueue(rec.QueueID)
	return rec, nil
}

// Delete stops the download if active (without blocking on stalled disk I/O),
// removes temporary files (and the final downloaded file when deleteFile is
// true), deletes the database record, and publishes a removed event.
func (m *Manager) Delete(id string, deleteFile bool) error {
	rec, err := m.store.GetDownload(id)
	if err != nil {
		return err
	}

	if rec.Kind == store.KindTorrent {
		if tsvc := m.currentTorrentService(); tsvc != nil {
			_ = tsvc.Remove(id, deleteFile)
		}
		m.mu.Lock()
		delete(m.activeTorrents, id)
		m.mu.Unlock()
	}

	m.mu.Lock()
	act, running := m.active[id]
	vact, vidRunning := m.activeVideos[id]
	probeCancel := m.pendingProbeCancels[id]
	delete(m.wantStart, id)
	delete(m.progressDirty, id)
	if running {
		act.transitioning = engine.StatusCancelling
	}
	m.mu.Unlock()

	if probeCancel != nil {
		probeCancel()
	}

	if running {
		filePath := rec.FilePath
		act.dl.SetCleanupOnClose(func() {
			m.deletePartFilesWithRetry(filePath)
			if deleteFile && filePath != "" {
				_ = os.Remove(filePath)
			}
		})
		act.dl.RequestCancelAsync()
	} else {
		if deleteFile && rec.FilePath != "" {
			_ = os.Remove(rec.FilePath)
		}
		// Try immediate removal of partial/sidecar files; fall back to
		// background retry only if a file handle is still busy.
		partPath := engine.PartPath(rec.FilePath)
		sidecarPath := engine.SidecarPath(rec.FilePath)
		pErr := os.Remove(partPath)
		sErr := os.Remove(sidecarPath)
		if (pErr != nil && !errors.Is(pErr, os.ErrNotExist)) ||
			(sErr != nil && !errors.Is(sErr, os.ErrNotExist)) {
			go m.deletePartFilesWithRetry(rec.FilePath)
		}
	}
	if vidRunning {
		go vact.runner.Cancel()
	}

	m.deleteDownloadSecret(rec)
	if err := m.store.DeleteDownload(id); err != nil {
		return err
	}
	m.bus.Publish(Event{
		Type: EventRemoved,
		Data: map[string]string{"id": id},
	})
	m.dispatchQueue(rec.QueueID)
	return nil
}

// StopAll pauses every active and queued download across all queues without
// blocking on stalled disk writes.
func (m *Manager) StopAll() error {
	m.mu.Lock()
	m.wantStart = make(map[string]bool)
	m.startedQueues = make(map[string]bool)
	actives := make([]*activeDownload, 0, len(m.active))
	for _, act := range m.active {
		act.transitioning = engine.StatusPausing
		actives = append(actives, act)
	}
	m.mu.Unlock()

	for _, act := range actives {
		act.dl.RequestPauseAsync()
	}

	queued, err := m.store.ListDownloads(store.DownloadFilter{Status: engine.StatusQueued})
	if err != nil {
		return err
	}
	for i := range queued {
		queued[i].Status = engine.StatusPaused
		if err := m.store.UpdateDownload(&queued[i]); err == nil {
			m.bus.Publish(Event{Type: EventState, Data: queued[i]})
		}
	}
	return nil
}

// ResumeAll resumes all paused, queued, and errored downloads honoring each
// queue's max_concurrent limit.
func (m *Manager) ResumeAll() error {
	all, err := m.store.ListDownloads(store.DownloadFilter{})
	if err != nil {
		return err
	}

	queuesToDispatch := make(map[string]bool)
	for i := range all {
		d := all[i]
		if d.Status == engine.StatusCompleted || d.Status == engine.StatusDownloading {
			continue
		}
		if d.Status != engine.StatusQueued {
			d.Status = engine.StatusQueued
			d.ErrorMessage = ""
			if err := m.store.UpdateDownload(&d); err != nil {
				return err
			}
			m.bus.Publish(Event{Type: EventState, Data: d})
		}
		m.mu.Lock()
		m.wantStart[d.ID] = true
		m.mu.Unlock()
		queuesToDispatch[d.QueueID] = true
	}

	for qid := range queuesToDispatch {
		m.dispatchQueue(qid)
	}
	return nil
}

// ListQueues returns all queues.
func (m *Manager) ListQueues() ([]store.QueueRecord, error) {
	return m.store.ListQueues()
}

// GetQueue returns a queue by ID or name.
func (m *Manager) GetQueue(idOrName string) (*store.QueueRecord, error) {
	return m.store.GetQueue(idOrName)
}

// CreateQueue creates a new queue.
func (m *Manager) CreateQueue(q store.QueueRecord) (*store.QueueRecord, error) {
	if strings.TrimSpace(q.Name) == "" {
		return nil, errors.New("queue name is required")
	}
	if strings.TrimSpace(q.ID) == "" {
		q.ID = newID()
	}
	if q.MaxConcurrent < 1 {
		q.MaxConcurrent = 3
	}
	if q.DaysMask == 0 {
		q.DaysMask = 127
	}
	if !store.ValidOnFinish(q.OnFinish) {
		q.OnFinish = store.OnFinishNone
	}
	if err := m.store.CreateQueue(&q); err != nil {
		return nil, err
	}
	return m.store.GetQueue(q.ID)
}

// UpdateQueue updates an existing queue's settings and re-evaluates its
// concurrency slots.
func (m *Manager) UpdateQueue(q store.QueueRecord) (*store.QueueRecord, error) {
	if strings.TrimSpace(q.ID) == "" {
		return nil, errors.New("queue id is required")
	}
	if err := m.store.UpdateQueue(&q); err != nil {
		return nil, err
	}
	updated, err := m.store.GetQueue(q.ID)
	if err != nil {
		return nil, err
	}
	m.dispatchQueue(updated.ID)
	return updated, nil
}

// DeleteQueue deletes a non-default queue and reassigns its downloads to Main.
func (m *Manager) DeleteQueue(id string) error {
	m.CancelFinishAction(id)
	m.mu.Lock()
	delete(m.startedQueues, id)
	m.mu.Unlock()
	return m.store.DeleteQueue(id)
}

// StartQueue marks a queue as started and launches up to max_concurrent queued
// or paused downloads in that queue.
func (m *Manager) StartQueue(idOrName string) error {
	q, err := m.store.GetQueue(idOrName)
	if err != nil {
		return err
	}

	items, err := m.store.ListDownloads(store.DownloadFilter{QueueID: q.ID})
	if err != nil {
		return err
	}

	m.mu.Lock()
	m.startedQueues[q.ID] = true
	m.mu.Unlock()

	pendingCount := 0
	for i := range items {
		d := items[i]
		if d.Status == engine.StatusCompleted {
			continue
		}
		if d.Status == engine.StatusPaused || d.Status == engine.StatusError {
			d.Status = engine.StatusQueued
			d.ErrorMessage = ""
			if err := m.store.UpdateDownload(&d); err != nil {
				return err
			}
			m.bus.Publish(Event{Type: EventState, Data: d})
		}
		if d.Status == engine.StatusQueued || d.Status == engine.StatusDownloading {
			pendingCount++
			m.mu.Lock()
			m.wantStart[d.ID] = true
			m.mu.Unlock()
		}
	}

	if pendingCount == 0 {
		m.mu.Lock()
		m.startedQueues[q.ID] = false
		m.mu.Unlock()
		m.triggerQueueFinished(*q)
		return nil
	}

	m.dispatchQueue(q.ID)
	return nil
}

// StopQueue stops a queue and pauses every active download belonging to it.
func (m *Manager) StopQueue(idOrName string) error {
	q, err := m.store.GetQueue(idOrName)
	if err != nil {
		return err
	}

	m.CancelFinishAction(q.ID)

	m.mu.Lock()
	m.startedQueues[q.ID] = false
	var actives []*activeDownload
	for id, act := range m.active {
		if act.queueID == q.ID {
			actives = append(actives, act)
			delete(m.wantStart, id)
		}
	}
	m.mu.Unlock()

	items, err := m.store.ListDownloads(store.DownloadFilter{QueueID: q.ID})
	if err == nil {
		m.mu.Lock()
		for _, item := range items {
			delete(m.wantStart, item.ID)
		}
		m.mu.Unlock()
	}

	for _, act := range actives {
		act.dl.RequestPauseAsync()
	}
	return nil
}

func (m *Manager) dispatchQueue(queueID string) {
	if queueID == "" {
		queueID = store.DefaultQueueID
	}
	q, err := m.store.GetQueue(queueID)
	if err != nil {
		return
	}
	maxConc := q.MaxConcurrent
	if maxConc < 1 {
		maxConc = 1
	}

	items, err := m.store.ListDownloads(store.DownloadFilter{
		QueueID: q.ID,
		Status:  engine.StatusQueued,
	})
	if err != nil {
		return
	}

	var toLaunch []store.DownloadRecord

	m.mu.Lock()
	activeInQueue := 0
	for _, act := range m.active {
		if act.queueID == q.ID {
			activeInQueue++
		}
	}
	queueStarted := m.startedQueues[q.ID]

	for _, item := range items {
		if activeInQueue >= maxConc {
			break
		}
		if _, already := m.active[item.ID]; already {
			continue
		}
		if !queueStarted && !m.wantStart[item.ID] {
			continue
		}
		toLaunch = append(toLaunch, item)
		activeInQueue++
	}
	m.mu.Unlock()

	for _, item := range toLaunch {
		m.launchDownload(item)
	}
}

func (m *Manager) launchDownload(rec store.DownloadRecord) {
	cfg := m.Settings()
	httpClient := m.buildHTTPClient(cfg, rec.MaxConns)

	m.mu.Lock()
	initialProbe := m.pendingProbes[rec.ID]
	delete(m.pendingProbes, rec.ID)
	m.mu.Unlock()

	var (
		saved    *engine.DownloadState
		isResume bool
	)
	sidecarPath := engine.SidecarPath(rec.FilePath)
	if st, loadErr := engine.LoadState(sidecarPath); loadErr == nil {
		saved = st
		isResume = true
	}

	secretID := strings.TrimSpace(rec.HeadersSecretID)
	if secretID == "" && saved != nil {
		secretID = strings.TrimSpace(saved.HeadersSecretID)
	}
	sensHeaders, secErr := m.loadDownloadSensitiveHeaders(secretID)
	if secErr != nil {
		rec.Status = engine.StatusError
		rec.ErrorMessage = missingCredentialsText
		_ = m.store.UpdateDownload(&rec)
		m.bus.Publish(Event{Type: EventState, Data: rec})
		return
	}

	dlCfg := engine.DownloaderConfig{
		ID:                rec.ID,
		URL:               rec.URL,
		FilePath:          rec.FilePath,
		Headers:           rec.Headers,
		SensitiveHeaders:  sensHeaders,
		HeadersSecretID:   secretID,
		MaxConns:          rec.MaxConns,
		BytesPerSec:       rec.SpeedLimit,
		HostLimits:        m.store,
		HTTPClient:        httpClient,
		RetryBaseDelay:    m.retryBaseDelay,
		Preallocate:       cfg.Preallocate,
		LargeFileMaxConns: cfg.LargeFileMaxConns,
		PartWriterFactory: m.partWriterFactory,
		StallThreshold:    m.stallThreshold,
		Logf:              m.logf,
		InitialProbe:      initialProbe,
		IsProgressWatched: func() bool {
			return m.IsDownloadWatched(rec.ID)
		},
	}

	var (
		dl  *engine.Downloader
		err error
	)
	if isResume && saved != nil {
		dl, err = engine.NewDownloaderFromState(saved, dlCfg)
	} else {
		dl, err = engine.NewDownloader(dlCfg)
	}
	if err != nil {
		rec.Status = engine.StatusError
		rec.ErrorMessage = redact.Error(err)
		_ = m.store.UpdateDownload(&rec)
		m.bus.Publish(Event{Type: EventState, Data: rec})
		return
	}

	act := &activeDownload{
		dl:         dl,
		queueID:    rec.QueueID,
		filePath:   rec.FilePath,
		volumeKey:  dl.VolumeKey(),
		done:       make(chan struct{}),
		etaSeconds: -1,
		downloaded: rec.Downloaded,
		totalSize:  rec.TotalSize,
	}

	m.mu.Lock()
	if _, exists := m.active[rec.ID]; exists {
		m.mu.Unlock()
		return
	}
	m.active[rec.ID] = act
	m.mu.Unlock()

	rec.Status = engine.StatusDownloading
	rec.LastTryAt = m.nowFunc().UTC().Format(time.RFC3339)
	rec.ErrorMessage = ""
	_ = m.store.UpdateDownload(&rec)
	m.bus.Publish(Event{Type: EventState, Data: rec})
	trace.Log("daemon", rec.ID, "engine_start", map[string]any{"resume": isResume})

	m.wg.Add(1)
	go func() {
		defer m.wg.Done()
		defer close(act.done)

		stopFwd := make(chan struct{})
		fwdDone := make(chan struct{})
		go func() {
			defer close(fwdDone)
			m.forwardProgress(rec.ID, act, stopFwd)
		}()

		var runErr error
		if isResume {
			runErr = dl.Resume(m.ctx)
		} else {
			runErr = dl.Start(m.ctx)
		}

		close(stopFwd)
		<-fwdDone

		m.finishDownload(rec.ID, act, runErr)
	}()
}

func (m *Manager) forwardProgress(id string, act *activeDownload, stop <-chan struct{}) {
	ch := act.dl.Events()
	for {
		select {
		case <-stop:
			// Drain any final queued events without blocking.
			for {
				select {
				case ev := <-ch:
					m.handleProgressEvent(id, act, ev)
				default:
					return
				}
			}
		case ev := <-ch:
			m.handleProgressEvent(id, act, ev)
		}
	}
}

func (m *Manager) handleProgressEvent(id string, act *activeDownload, ev engine.ProgressEvent) {
	m.mu.Lock()
	act.speedBps = ev.SpeedBps
	act.etaSeconds = ev.ETASeconds
	act.downloaded = ev.Downloaded
	if ev.TotalSize > 0 {
		act.totalSize = ev.TotalSize
	}
	act.diskStalled = ev.DiskStalled
	if act.transitioning != "" {
		ev.Status = act.transitioning
	} else {
		m.progressDirty[id] = store.ProgressUpdate{
			ID:         id,
			Downloaded: ev.Downloaded,
			TotalSize:  ev.TotalSize,
		}
	}
	firstProg := !act.firstProgressLogged
	if firstProg {
		act.firstProgressLogged = true
	}
	m.mu.Unlock()

	m.bus.Publish(Event{
		Type: EventProgress,
		Data: ev,
	})
	if firstProg {
		trace.Log("daemon", id, "first_progress_event_published", map[string]any{"downloaded": ev.Downloaded})
	}
}

func (m *Manager) finishDownload(id string, act *activeDownload, runErr error) {
	st := act.dl.State()
	var downloaded int64
	for _, s := range st.Segments {
		downloaded += s.Downloaded
	}
	if st.Status == engine.StatusCompleted && st.TotalSize >= 0 {
		downloaded = st.TotalSize
	}

	m.mu.Lock()
	delete(m.active, id)
	delete(m.wantStart, id)
	delete(m.progressDirty, id)
	m.mu.Unlock()

	rec, err := m.store.GetDownload(id)
	if err != nil {
		// Record was already deleted by Delete().
		m.checkQueueCompletion(act.queueID)
		return
	}

	rec.FinalURL = st.FinalURL
	if st.FilePath != "" {
		rec.FilePath = st.FilePath
		rec.FileName = filepath.Base(st.FilePath)
	}
	if st.TotalSize >= 0 {
		rec.TotalSize = st.TotalSize
	}
	rec.Downloaded = downloaded
	rec.MaxConns = st.MaxConns
	rec.SpeedBps = 0

	switch {
	case runErr == nil:
		m.deleteDownloadSecret(rec)
		rec.Status = engine.StatusCompleted
		rec.FinishedAt = m.nowFunc().UTC().Format(time.RFC3339)
		rec.ErrorMessage = ""
		rec.ETASeconds = 0
	case errors.Is(runErr, engine.ErrCanceled):
		m.deleteDownloadSecret(rec)
		rec.Status = engine.StatusCancelled
		rec.Downloaded = 0
		rec.ErrorMessage = ""
		rec.ETASeconds = -1
	case errors.Is(runErr, engine.ErrPaused), errors.Is(runErr, context.Canceled):
		rec.Status = engine.StatusPaused
		rec.ETASeconds = -1
	default:
		rec.Status = engine.StatusError
		rec.ErrorMessage = redact.Error(runErr)
		rec.ETASeconds = -1
	}

	_ = m.store.UpdateDownload(rec)
	m.bus.Publish(Event{
		Type: EventState,
		Data: *rec,
	})

	if m.ctx.Err() == nil {
		m.dispatchQueue(act.queueID)
		m.checkQueueCompletion(act.queueID)
	}
}

// SetWatchedDownloads records the set of download IDs currently visible in a
// progress window or selected in the UI (receiving 500 ms progress updates;
// other downloads emit every 2 seconds).
func (m *Manager) SetWatchedDownloads(ids []string) {
	m.mu.Lock()
	next := make(map[string]bool, len(ids))
	for _, id := range ids {
		id = strings.TrimSpace(id)
		if id != "" {
			next[id] = true
		}
	}
	m.watchedProgress = next
	m.watchedSynced = true
	m.mu.Unlock()
}

// IsDownloadWatched reports whether download id should emit high-frequency
// (500 ms) progress updates.
func (m *Manager) IsDownloadWatched(id string) bool {
	now := m.nowFunc()
	m.mu.Lock()
	defer m.mu.Unlock()
	if !m.watchedSynced {
		return true
	}
	if m.watchedProgress[id] {
		return true
	}
	if until, ok := m.openingWindowUntil[id]; ok {
		if now.Before(until) {
			return true
		}
		delete(m.openingWindowUntil, id)
	}
	return false
}

func (m *Manager) runProgressDBFlusher(ctx context.Context) {
	interval := m.progressFlushInterval
	if interval <= 0 {
		interval = 2 * time.Second
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			m.flushDirtyProgress()
		}
	}
}

func (m *Manager) flushDirtyProgress() {
	m.mu.Lock()
	if len(m.progressDirty) == 0 {
		m.mu.Unlock()
		return
	}
	batch := make([]store.ProgressUpdate, 0, len(m.progressDirty))
	for _, u := range m.progressDirty {
		batch = append(batch, u)
	}
	m.progressDirty = make(map[string]store.ProgressUpdate)
	m.mu.Unlock()

	_ = m.store.BatchUpdateProgress(batch)
}

func (m *Manager) runDiskSpaceMonitor(ctx context.Context) {
	interval := m.diskMonitorInterval
	if interval <= 0 {
		interval = 10 * time.Second
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			m.checkActiveVolumesFreeSpace()
		}
	}
}

func (m *Manager) checkActiveVolumesFreeSpace() {
	type volSample struct {
		key string
		dir string
	}
	m.mu.Lock()
	seen := make(map[string]string, len(m.active))
	for _, act := range m.active {
		if act.transitioning != "" || act.filePath == "" {
			continue
		}
		vk := act.volumeKey
		if vk == "" {
			vk = "DEFAULT"
		}
		if _, exists := seen[vk]; !exists {
			seen[vk] = filepath.Dir(act.filePath)
		}
	}
	m.mu.Unlock()

	if len(seen) == 0 {
		return
	}

	samples := make([]volSample, 0, len(seen))
	for k, dir := range seen {
		samples = append(samples, volSample{key: k, dir: dir})
	}

	lowVolumes := make(map[string]bool)
	for _, s := range samples {
		freeBytes, _, err := engine.DiskFreeSpace(s.dir)
		if err == nil && freeBytes < engine.LowDiskPauseThresholdBytes {
			lowVolumes[s.key] = true
		}
	}
	if len(lowVolumes) == 0 {
		return
	}

	m.mu.Lock()
	var toPause []*activeDownload
	for id, act := range m.active {
		vk := act.volumeKey
		if vk == "" {
			vk = "DEFAULT"
		}
		if lowVolumes[vk] {
			delete(m.wantStart, id)
			toPause = append(toPause, act)
		}
	}
	m.mu.Unlock()

	lowErr := errors.New("Disk almost full")
	for _, act := range toPause {
		act.dl.PauseWithError(lowErr)
	}
}

func (m *Manager) deletePartFilesWithRetry(filePath string) {
	if strings.TrimSpace(filePath) == "" {
		return
	}
	targets := []string{
		engine.PartPath(filePath),
		engine.SidecarPath(filePath),
	}

	tryDeleteAll := func() bool {
		allGone := true
		for _, p := range targets {
			if err := os.Remove(p); err != nil && !errors.Is(err, os.ErrNotExist) {
				allGone = false
			}
		}
		return allGone
	}

	if tryDeleteAll() {
		return
	}

	// Retry every 5 seconds for up to 2 minutes if a stalled disk handle is busy.
	deadline := time.Now().Add(2 * time.Minute)
	ticker := time.NewTicker(5 * time.Second)
	defer ticker.Stop()
	for time.Now().Before(deadline) {
		select {
		case <-m.ctx.Done():
			_ = tryDeleteAll()
			return
		case <-ticker.C:
			if tryDeleteAll() {
				return
			}
		}
	}
}

func (m *Manager) checkQueueCompletion(queueID string) {
	m.mu.Lock()
	started := m.startedQueues[queueID]
	activeInQueue := 0
	for _, act := range m.active {
		if act.queueID == queueID {
			activeInQueue++
		}
	}
	m.mu.Unlock()

	if !started || activeInQueue > 0 {
		return
	}

	queued, err := m.store.ListDownloads(store.DownloadFilter{
		QueueID: queueID,
		Status:  engine.StatusQueued,
	})
	if err != nil || len(queued) > 0 {
		return
	}

	m.mu.Lock()
	if !m.startedQueues[queueID] {
		m.mu.Unlock()
		return
	}
	m.startedQueues[queueID] = false
	m.mu.Unlock()

	q, err := m.store.GetQueue(queueID)
	if err != nil {
		return
	}
	m.triggerQueueFinished(*q)
}

func (m *Manager) resolveUniqueTargetPath(desired string) (string, error) {
	candidate := desired
	dir := filepath.Dir(desired)
	base := filepath.Base(desired)
	ext := filepath.Ext(base)
	stem := strings.TrimSuffix(base, ext)

	for i := 0; i < 10000; i++ {
		if i > 0 {
			candidate = filepath.Join(dir, fmt.Sprintf("%s (%d)%s", stem, i, ext))
		}
		diskPath, err := engine.ResolveUniquePath(candidate)
		if err != nil {
			return "", err
		}
		if diskPath != candidate {
			candidate = diskPath
		}
		inDB, err := m.store.HasDownloadPath(candidate)
		if err != nil {
			return "", err
		}
		if !inDB {
			return candidate, nil
		}
	}
	return "", errors.New("could not find unique download target path")
}

func (m *Manager) getSharedTransport(cfg store.Settings, maxConns int, forProbe bool) *http.Transport {
	// Reconstruct authenticated proxy URL outside m.mu (may read SQLite secret).
	runtimeProxy := m.runtimeProxyString(cfg)
	h := sha256.Sum256([]byte(runtimeProxy))
	proxyKey := hex.EncodeToString(h[:])

	m.mu.Lock()
	defer m.mu.Unlock()

	if m.sharedTransportProxy != proxyKey {
		m.sharedTransportProxy = proxyKey
		m.sharedProbeTransport = nil
		m.sharedDownloadTransport = nil
	}

	proxyFn := resolveProxyFunc(runtimeProxy)
	if forProbe {
		if m.sharedProbeTransport == nil {
			m.sharedProbeTransport = engine.NewSharedTransport(proxyFn, 16, true)
		}
		return m.sharedProbeTransport
	}
	if m.sharedDownloadTransport == nil {
		if maxConns < 16 {
			maxConns = 16
		}
		m.sharedDownloadTransport = engine.NewSharedTransport(proxyFn, maxConns, false)
	}
	return m.sharedDownloadTransport
}

func resolveProxyFunc(proxyVal string) func(*http.Request) (*url.URL, error) {
	switch strings.ToLower(strings.TrimSpace(proxyVal)) {
	case "none":
		return nil
	case "", "system":
		return http.ProxyFromEnvironment
	default:
		rawProxy := proxyVal
		if !strings.Contains(rawProxy, "://") {
			rawProxy = "http://" + rawProxy
		}
		if parsed, err := url.Parse(rawProxy); err == nil {
			return http.ProxyURL(parsed)
		}
		return http.ProxyFromEnvironment
	}
}

func (m *Manager) buildProbeHTTPClient(cfg store.Settings) *http.Client {
	return &http.Client{
		Transport:     m.getSharedTransport(cfg, 16, true),
		CheckRedirect: engine.NewPolicyCheckRedirect(10, nil, nil),
	}
}

func (m *Manager) buildHTTPClient(cfg store.Settings, maxConns int) *http.Client {
	if maxConns < 1 {
		maxConns = cfg.MaxConnsDefault
	}
	if maxConns < 1 {
		maxConns = 8
	}
	return &http.Client{
		Transport:     m.getSharedTransport(cfg, maxConns, false),
		CheckRedirect: engine.NewPolicyCheckRedirect(10, nil, nil),
	}
}

func mergeDefaultHeaders(in map[string]string, defaultUA string) map[string]string {
	out := make(map[string]string, len(in)+1)
	hasUA := false
	for k, v := range in {
		if strings.EqualFold(k, "User-Agent") {
			hasUA = true
		}
		out[k] = v
	}
	if !hasUA && strings.TrimSpace(defaultUA) != "" {
		out["User-Agent"] = defaultUA
	}
	return out
}

func headerLookup(headers map[string]string, name string) string {
	for k, v := range headers {
		if strings.EqualFold(k, name) {
			return v
		}
	}
	return ""
}

func newID() string {
	var b [16]byte
	_, _ = rand.Read(b[:])
	return hex.EncodeToString(b[:])
}

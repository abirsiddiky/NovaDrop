package engine

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"novadrop/internal/devdiag"
	"novadrop/internal/trace"
)

const (
	defaultMaxConns          = 8
	rotationalLargeMaxConns  = 4
	maxTotalSegments         = 64
	minSegmentSize     int64 = 256 * 1024
	minSplitRemSize    int64 = 512 * 1024
	maxConsecRetries         = 10
	defaultRetryBase         = 1 * time.Second
	maxRetryBackoff          = 30 * time.Second
	autosaveInterval         = 1 * time.Second
	autosaveFsyncEvery       = 10
	eventChannelBuffer       = 32
	bufferFlushMinBytes      = 256 * 1024
	bufferFlushFastDelay     = 50 * time.Millisecond
	bufferFlushMaxDelay      = 200 * time.Millisecond
)

var (
	// ErrPaused is returned by Start or Resume when the download was paused.
	ErrPaused = errors.New("download paused")
	// ErrCanceled is returned by Start or Resume when the download was canceled.
	ErrCanceled = errors.New("download canceled")
	// ErrAlreadyRunning is returned if Start or Resume is called while active.
	ErrAlreadyRunning = errors.New("download already running")
)

// DownloaderConfig configures a new or resumed Downloader.
type DownloaderConfig struct {
	ID                string
	URL               string
	FilePath          string
	Headers           map[string]string
	SensitiveHeaders  map[string]string
	HeadersSecretID   string
	MaxConns          int
	BytesPerSec       int64
	HostLimits        HostLimitStore
	HTTPClient        *http.Client
	RetryBaseDelay    time.Duration
	Preallocate       string // "sparse" (default) | "none"
	LargeFileMaxConns int    // 0 = auto (4 on rotational/unknown for >1GiB, 8 on SSD); >0 = override
	WriteBudget       *WriteMemoryBudget
	VolumeLimiter     *VolumeWriterLimiter
	PartWriterFactory func(partPath string, flags int) (PartWriteTarget, error)
	StallThreshold    time.Duration
	IsProgressWatched func() bool
	Logf              func(format string, args ...any)
	InitialProbe      *ProbeResult
}

// Downloader executes a single multi-segment HTTP download, managing network
// workers, a decoupled pooled disk writer, dynamic segment splitting, rate
// limiting, periodic persistence, and non-blocking progress events.
type Downloader struct {
	mu                 sync.Mutex
	state              DownloadState
	sensitiveHeaders   map[string]string
	redirectDowngraded bool
	segQueued          []int64
	segReadDone        []bool
	client             *http.Client
	limiter            *BandwidthLimiter
	hostLimits         HostLimitStore
	retryBase          time.Duration
	preallocate        string
	largeFileMaxConns  int
	writeBudget        *WriteMemoryBudget
	volumeLimiter      *VolumeWriterLimiter
	partWriterFactory  func(partPath string, flags int) (PartWriteTarget, error)
	stallThreshold     time.Duration
	isProgressWatched  func() bool
	logf               func(format string, args ...any)
	initialProbe       *ProbeResult
	events             chan ProgressEvent
	speed              *speedTracker
	writer             *diskWriter
	volumeKey          string
	activeWorkers      int
	running            bool
	runCancel          context.CancelFunc
	doneCh             chan struct{}
	stopReason         string
	stopErr            error
	fallbackSingleConn bool
	fatalErr           error
	onCloseCleanup       func()
	firstReqLogged       atomic.Bool
	firstByteLogged      atomic.Bool
	firstProgressEmitted atomic.Bool
}

// NewDownloader creates a Downloader configured for a fresh download.
func NewDownloader(cfg DownloaderConfig) (*Downloader, error) {
	if strings.TrimSpace(cfg.URL) == "" {
		return nil, errors.New("new downloader: URL is required")
	}
	if strings.TrimSpace(cfg.FilePath) == "" {
		return nil, errors.New("new downloader: file path is required")
	}
	if err := ValidateHeaders(cfg.Headers); err != nil {
		return nil, fmt.Errorf("new downloader: %w", err)
	}
	if err := ValidateHeaders(cfg.SensitiveHeaders); err != nil {
		return nil, fmt.Errorf("new downloader: %w", err)
	}
	cleanURL, basicAuth, hadUserinfo, err := ExtractAndStripURLUserinfo(cfg.URL)
	if err != nil {
		return nil, fmt.Errorf("new downloader: invalid URL: %w", err)
	}
	pubHeaders, sensFromHeaders := SplitHeaders(cfg.Headers)
	sensHeaders := MergeHeaders(sensFromHeaders, cfg.SensitiveHeaders)
	if hadUserinfo && basicAuth != "" {
		hasAuth := false
		for k, v := range sensHeaders {
			if strings.EqualFold(k, "Authorization") && strings.TrimSpace(v) != "" {
				hasAuth = true
				break
			}
		}
		if !hasAuth {
			sensHeaders = MergeHeaders(sensHeaders, map[string]string{"Authorization": basicAuth})
		}
	}
	maxConns := cfg.MaxConns
	if maxConns <= 0 {
		maxConns = defaultMaxConns
	}
	state := DownloadState{
		ID:              cfg.ID,
		URL:             cleanURL,
		FilePath:        cfg.FilePath,
		Headers:         pubHeaders,
		HeadersSecretID: cfg.HeadersSecretID,
		MaxConns:        maxConns,
		Status:          StatusQueued,
	}
	return initDownloader(state, sensHeaders, cfg), nil
}

// NewDownloaderFromState creates a Downloader initialized from a persisted
// DownloadState loaded via LoadState.
func NewDownloaderFromState(state *DownloadState, cfg DownloaderConfig) (*Downloader, error) {
	if state == nil {
		return nil, errors.New("new downloader from state: state is nil")
	}
	if strings.TrimSpace(state.URL) == "" {
		return nil, errors.New("new downloader from state: URL is required")
	}
	if strings.TrimSpace(state.FilePath) == "" {
		return nil, errors.New("new downloader from state: file path is required")
	}
	if err := ValidateHeaders(cfg.Headers); err != nil {
		return nil, fmt.Errorf("new downloader from state: %w", err)
	}
	if err := ValidateHeaders(cfg.SensitiveHeaders); err != nil {
		return nil, fmt.Errorf("new downloader from state: %w", err)
	}
	cloned := state.Clone()
	cleanURL, basicAuth, hadUserinfo, err := ExtractAndStripURLUserinfo(cloned.URL)
	if err == nil && cleanURL != "" {
		cloned.URL = cleanURL
	}
	cloned.FinalURL = StripURLUserinfo(cloned.FinalURL)
	pubState, sensState := SplitHeaders(cloned.Headers)
	pubCfg, sensCfg := SplitHeaders(cfg.Headers)
	cloned.Headers = MergeHeaders(pubState, pubCfg)
	if cfg.HeadersSecretID != "" && cloned.HeadersSecretID == "" {
		cloned.HeadersSecretID = cfg.HeadersSecretID
	}
	sensHeaders := MergeHeaders(sensState, sensCfg)
	sensHeaders = MergeHeaders(sensHeaders, cfg.SensitiveHeaders)
	if hadUserinfo && basicAuth != "" {
		hasAuth := false
		for k, v := range sensHeaders {
			if strings.EqualFold(k, "Authorization") && strings.TrimSpace(v) != "" {
				hasAuth = true
				break
			}
		}
		if !hasAuth {
			sensHeaders = MergeHeaders(sensHeaders, map[string]string{"Authorization": basicAuth})
		}
	}
	if cloned.MaxConns <= 0 {
		if cfg.MaxConns > 0 {
			cloned.MaxConns = cfg.MaxConns
		} else {
			cloned.MaxConns = defaultMaxConns
		}
	}
	return initDownloader(cloned, sensHeaders, cfg), nil
}

func initDownloader(state DownloadState, sensitiveHeaders map[string]string, cfg DownloaderConfig) *Downloader {
	hostLimits := cfg.HostLimits
	if hostLimits == nil {
		hostLimits = DefaultHostLimitStore()
	}
	retryBase := cfg.RetryBaseDelay
	if retryBase <= 0 {
		retryBase = defaultRetryBase
	}
	var client *http.Client
	if cfg.HTTPClient == nil {
		client = newTunedHTTPClient(state.MaxConns)
	} else {
		cp := *cfg.HTTPClient
		cp.CheckRedirect = NewPolicyCheckRedirect(probeMaxRedirects, nil, nil)
		client = &cp
	}
	prealloc := strings.ToLower(strings.TrimSpace(cfg.Preallocate))
	if prealloc == "" {
		prealloc = PreallocateSparse
	}
	budget := cfg.WriteBudget
	if budget == nil {
		budget = defaultWriteBudget
	}
	volLim := cfg.VolumeLimiter
	if volLim == nil {
		volLim = defaultVolumeLimiter
	}
	return &Downloader{
		state:             state,
		sensitiveHeaders:  copyHeaders(sensitiveHeaders),
		client:            client,
		limiter:           NewBandwidthLimiter(cfg.BytesPerSec),
		hostLimits:        hostLimits,
		retryBase:         retryBase,
		preallocate:       prealloc,
		largeFileMaxConns: cfg.LargeFileMaxConns,
		writeBudget:       budget,
		volumeLimiter:     volLim,
		partWriterFactory: cfg.PartWriterFactory,
		stallThreshold:    cfg.StallThreshold,
		isProgressWatched: cfg.IsProgressWatched,
		logf:              cfg.Logf,
		initialProbe:      cfg.InitialProbe,
		events:            make(chan ProgressEvent, eventChannelBuffer),
		speed:             newSpeedTracker(time.Now()),
		volumeKey:         VolumeKey(state.FilePath),
	}
}

func newTunedHTTPClient(maxConns int) *http.Client {
	if maxConns < 1 {
		maxConns = defaultMaxConns
	}
	transport := &http.Transport{
		Proxy:                 http.ProxyFromEnvironment,
		DialContext:           (&net.Dialer{Timeout: 30 * time.Second, KeepAlive: 30 * time.Second}).DialContext,
		MaxIdleConns:          maxConns * 2,
		MaxIdleConnsPerHost:   maxConns,
		DisableCompression:    true,
		TLSHandshakeTimeout:   15 * time.Second,
		ResponseHeaderTimeout: 30 * time.Second,
	}
	return &http.Client{
		Transport:     transport,
		CheckRedirect: NewPolicyCheckRedirect(probeMaxRedirects, nil, nil),
	}
}

func copyHeaders(h map[string]string) map[string]string {
	if len(h) == 0 {
		return nil
	}
	cp := make(map[string]string, len(h))
	for k, v := range h {
		cp[k] = v
	}
	return cp
}

// Events returns the read-only progress event channel updated on lifecycle
// transitions and at 500 ms (watched) or 2 s (background) intervals.
func (d *Downloader) Events() <-chan ProgressEvent {
	return d.events
}

// VolumeKey returns the normalized target volume identifier for this download.
func (d *Downloader) VolumeKey() string {
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.volumeKey
}

// SetLimit changes this download's per-download bandwidth limit in bytes per
// second while running (<= 0 means unlimited).
func (d *Downloader) SetLimit(bytesPerSec int64) {
	d.limiter.SetLimit(bytesPerSec)
}

// SetCleanupOnClose registers a callback invoked once the underlying .part file
// handle has been closed after a cancel.
func (d *Downloader) SetCleanupOnClose(fn func()) {
	d.mu.Lock()
	d.onCloseCleanup = fn
	d.mu.Unlock()
}

// State returns a thread-safe deep copy of the current DownloadState.
func (d *Downloader) State() DownloadState {
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.state.Clone()
}

// Pause stops all active workers without blocking on stalled disk I/O and waits
// for the network side to settle before returning.
func (d *Downloader) Pause() {
	d.requestStop("pause", nil, true)
}

// Cancel stops all active workers without blocking on stalled disk I/O and waits
// for the network side to settle before returning.
func (d *Downloader) Cancel() {
	d.requestStop("cancel", nil, true)
}

// PauseWithError immediately stops the download and records a fatal error
// (used by the periodic low-disk monitor to pause with "Disk almost full").
func (d *Downloader) PauseWithError(err error) {
	d.requestStop("error", err, false)
}

// RequestPauseAsync signals a pause immediately without waiting for goroutines.
func (d *Downloader) RequestPauseAsync() {
	d.requestStop("pause", nil, false)
}

// RequestCancelAsync signals a cancel immediately without waiting for goroutines.
func (d *Downloader) RequestCancelAsync() {
	d.requestStop("cancel", nil, false)
}

// WaitDiskClosed waits until the background disk writer has exited and closed
// the .part file handle (primarily used by tests and graceful shutdown).
func (d *Downloader) WaitDiskClosed() {
	d.mu.Lock()
	w := d.writer
	d.mu.Unlock()
	if w != nil {
		w.WaitClosed()
	}
}

func (d *Downloader) requestStop(reason string, stopErr error, waitNetwork bool) {
	d.mu.Lock()
	if !d.running {
		d.mu.Unlock()
		return
	}
	if d.stopReason == "" {
		d.stopReason = reason
		d.stopErr = stopErr
	}
	cancel := d.runCancel
	doneCh := d.doneCh
	w := d.writer
	d.mu.Unlock()

	if w != nil {
		// Immediately discard queued buffers and wake blocked Enqueue calls.
		w.Abort()
	}
	if cancel != nil {
		cancel()
	}
	if waitNetwork && doneCh != nil {
		<-doneCh
	}
}

// Start runs a fresh download from byte 0 and blocks until completion, pause,
// cancellation, or error.
func (d *Downloader) Start(ctx context.Context) error {
	return d.run(ctx, false)
}

// Resume re-probes the remote resource, restarts from zero if validators or
// size changed, otherwise rewinds incomplete segments by 64 KiB and continues
// until completion, pause, cancellation, or error.
func (d *Downloader) Resume(ctx context.Context) error {
	return d.run(ctx, true)
}

func (d *Downloader) run(ctx context.Context, isResume bool) error {
	d.mu.Lock()
	if d.running {
		d.mu.Unlock()
		return ErrAlreadyRunning
	}
	runCtx, runCancel := context.WithCancel(ctx)
	d.running = true
	d.runCancel = runCancel
	d.doneCh = make(chan struct{})
	d.stopReason = ""
	d.stopErr = nil
	d.fallbackSingleConn = false
	d.fatalErr = nil
	d.speed.reset(time.Now())
	d.state.Status = StatusDownloading
	rawURL := d.state.URL
	headers := MergeHeaders(d.state.Headers, d.sensitiveHeaders)
	d.firstReqLogged.Store(false)
	d.firstByteLogged.Store(false)
	d.firstProgressEmitted.Store(false)
	d.mu.Unlock()

	defer func() {
		runCancel()
		d.mu.Lock()
		d.running = false
		d.runCancel = nil
		doneCh := d.doneCh
		d.mu.Unlock()
		if doneCh != nil {
			close(doneCh)
		}
	}()

	var (
		probeRes *ProbeResult
		err      error
	)
	d.mu.Lock()
	cachedProbe := d.initialProbe
	d.initialProbe = nil
	d.mu.Unlock()
	if !isResume && cachedProbe != nil {
		probeRes = cachedProbe
	} else {
		probeRes, err = Probe(WithProbeTraceID(runCtx, d.state.ID), d.client, rawURL, headers)
		if err != nil {
			return d.handlePreStartFailure(ctx, err)
		}
	}

	useIfRange, err := d.prepareFilesAndSegments(runCtx, runCancel, probeRes, isResume)
	if err != nil {
		return d.handlePreStartFailure(ctx, err)
	}

	d.mu.Lock()
	isEmptyFile := d.state.TotalSize == 0
	d.mu.Unlock()
	if isEmptyFile {
		return d.finalizeSuccess()
	}

	bgCtx, bgCancel := context.WithCancel(runCtx)
	var bgWG sync.WaitGroup
	bgWG.Add(1)
	go func() {
		defer bgWG.Done()
		d.runBackgroundLoops(bgCtx)
	}()

	for {
		genCtx, genCancel := context.WithCancel(runCtx)

		d.mu.Lock()
		d.fallbackSingleConn = false
		d.fatalErr = nil
		initialIndices := d.claimInitialSegmentsLocked()
		d.mu.Unlock()

		var workerWG sync.WaitGroup
		for _, idx := range initialIndices {
			workerWG.Add(1)
			go func(segIdx int) {
				defer workerWG.Done()
				d.workerLoop(genCtx, genCancel, segIdx, useIfRange)
			}(idx)
		}

		workerWG.Wait()
		genCancel()

		if runCtx.Err() != nil {
			break
		}

		d.mu.Lock()
		fallback := d.fallbackSingleConn
		fatal := d.fatalErr
		hasPending := d.hasPendingSegmentsLocked()
		d.mu.Unlock()

		if fallback {
			if err := d.resetForSingleConnFallback(runCtx, runCancel); err != nil {
				d.mu.Lock()
				d.fatalErr = err
				d.mu.Unlock()
				break
			}
			useIfRange = false
			continue
		}
		if fatal != nil {
			break
		}
		if hasPending {
			continue
		}
		break
	}

	bgCancel()
	bgWG.Wait()

	return d.finalizeRun(ctx, runCtx)
}

func (d *Downloader) handlePreStartFailure(parentCtx context.Context, err error) error {
	d.mu.Lock()
	reason := d.stopReason
	if reason == "pause" {
		d.state.Status = StatusPaused
	} else if reason == "cancel" || parentCtx.Err() != nil {
		d.state.Status = StatusCancelled
	} else {
		d.state.Status = StatusError
	}
	snap := d.state.Clone()
	ev := d.buildProgressEventLocked(time.Now())
	if d.state.Status == StatusError {
		ev.Error = err.Error()
	}
	d.mu.Unlock()

	if reason != "cancel" {
		_ = SaveStateWithSync(SidecarPath(snap.FilePath), &snap, false)
	}
	emitNonBlocking(d.events, ev, true)

	if reason == "pause" {
		return ErrPaused
	}
	if reason == "cancel" {
		return ErrCanceled
	}
	return err
}

func (d *Downloader) prepareFilesAndSegments(
	runCtx context.Context,
	runCancel context.CancelFunc,
	probe *ProbeResult,
	isResume bool,
) (bool, error) {
	d.mu.Lock()
	filePath := d.state.FilePath
	partPath := PartPath(filePath)
	sidecarPath := SidecarPath(filePath)
	savedTotal := d.state.TotalSize
	savedETag := d.state.ETag
	savedLastMod := d.state.LastModified
	savedURL := d.state.URL
	hasSavedSegments := len(d.state.Segments) > 0
	var savedDownloaded int64
	for _, s := range d.state.Segments {
		savedDownloaded += s.Downloaded
	}
	d.mu.Unlock()

	targetDir := filepath.Dir(filePath)
	if err := os.MkdirAll(targetDir, 0o755); err != nil {
		return false, fmt.Errorf("create target directory: %w", err)
	}

	canResume := false
	if isResume && hasSavedSegments && probe.AcceptRanges && probe.TotalSize > 0 {
		sameSize := savedTotal == probe.TotalSize
		sameETag := (savedETag == "" && probe.ETag == "") || (savedETag != "" && savedETag == probe.ETag)
		sameLastMod := savedLastMod == "" || probe.LastModified == "" || savedLastMod == probe.LastModified

		if sameSize && sameETag && sameLastMod {
			if _, err := os.Stat(partPath); err == nil {
				canResume = true
			}
		}
	}

	remainingBytes := probe.TotalSize
	if canResume && probe.TotalSize > 0 && savedDownloaded > 0 {
		remainingBytes = probe.TotalSize - savedDownloaded
		if remainingBytes < 0 {
			remainingBytes = 0
		}
	}

	// Precheck FAT32 4 GiB limit and available free disk space BEFORE creating .part.
	volInfo, preErr := CheckDestinationPreconditions(targetDir, probe.TotalSize, remainingBytes)
	if preErr != nil {
		return false, preErr
	}

	if isResume && !canResume {
		_ = os.Remove(partPath)
		_ = os.Remove(sidecarPath)
	}

	// Query host limit OUTSIDE d.mu.Lock() (HostLimitStore may query SQLite).
	host := extractHost(probe.FinalURL, savedURL)
	var rememberedLimit int
	if host != "" {
		if remembered, ok := d.hostLimits.GetHostLimit(host); ok && remembered > 0 {
			rememberedLimit = remembered
		}
	}

	d.mu.Lock()
	d.state.FinalURL = StripURLUserinfo(probe.FinalURL)
	d.redirectDowngraded = probe.RedirectDowngraded
	d.state.TotalSize = probe.TotalSize
	d.state.AcceptRanges = probe.AcceptRanges
	d.state.ETag = probe.ETag
	d.state.LastModified = probe.LastModified
	if volInfo.RootPath != "" {
		d.volumeKey = strings.ToUpper(filepath.Clean(volInfo.RootPath))
	}
	if d.state.MaxConns <= 0 {
		d.state.MaxConns = defaultMaxConns
	}
	// Step 3.3: For files > 1 GiB, cap default connections to <= 4 on rotational
	// or unknown disks; keep 8 on SSDs; respect explicit user override.
	if probe.TotalSize > LargeFileThreshold {
		if d.largeFileMaxConns > 0 {
			d.state.MaxConns = d.largeFileMaxConns
		} else if volInfo.IsRotational == nil || *volInfo.IsRotational {
			if d.state.MaxConns > rotationalLargeMaxConns {
				d.state.MaxConns = rotationalLargeMaxConns
			}
		}
	}
	if rememberedLimit > 0 && rememberedLimit < d.state.MaxConns {
		d.state.MaxConns = rememberedLimit
	}

	if canResume {
		RewindSegmentsForResume(d.state.Segments)
	} else {
		d.state.Segments = buildInitialSegments(probe.TotalSize, probe.AcceptRanges, d.state.MaxConns)
		if !probe.AcceptRanges || probe.TotalSize <= 0 {
			d.state.MaxConns = 1
		}
	}
	d.syncSegmentTrackingLocked()
	totalSize := d.state.TotalSize
	d.mu.Unlock()

	flags := os.O_CREATE | os.O_RDWR
	if !canResume {
		flags |= os.O_TRUNC
	}

	var target PartWriteTarget
	var forceSingleConn bool
	if d.partWriterFactory != nil {
		var err error
		target, err = d.partWriterFactory(partPath, flags)
		if err != nil {
			return false, fmt.Errorf("open part writer: %w", err)
		}
	} else {
		f, err := os.OpenFile(partPath, flags, 0o644)
		if err != nil {
			return false, fmt.Errorf("open part file: %w", err)
		}
		forceSingleConn, err = PreallocatePartFile(f, volInfo, totalSize, canResume, d.preallocate)
		if err != nil {
			_ = f.Close()
			return false, err
		}
		trace.Log("daemon", d.state.ID, "prealloc_done", map[string]any{"size": totalSize})
		target = f
	}

	d.mu.Lock()
	if forceSingleConn && !canResume {
		d.state.MaxConns = 1
		d.state.Segments = buildInitialSegments(totalSize, false, 1)
		d.syncSegmentTrackingLocked()
	} else if forceSingleConn {
		d.state.MaxConns = 1
	}
	dlID := d.state.ID
	volKey := d.volumeKey
	snap := d.state.Clone()
	d.mu.Unlock()

	writer := d.startDiskWriter(dlID, volKey, target, runCancel)
	d.mu.Lock()
	d.writer = writer
	d.mu.Unlock()

	if err := SaveStateWithSync(sidecarPath, &snap, false); err != nil {
		writer.Abort()
		writer.WaitClosed()
		return false, err
	}
	_ = runCtx
	return canResume, nil
}

func (d *Downloader) startDiskWriter(
	dlID string,
	volKey string,
	target PartWriteTarget,
	runCancel context.CancelFunc,
) *diskWriter {
	return newDiskWriter(diskWriterConfig{
		downloadID:    dlID,
		volumeKey:     volKey,
		target:        target,
		budget:        d.writeBudget,
		volumeLimiter: d.volumeLimiter,
		stallAfter:    d.stallThreshold,
		logf:          d.logf,
		onCommitted: func(segIdx int, written int64) {
			d.mu.Lock()
			if segIdx >= 0 && segIdx < len(d.state.Segments) {
				s := &d.state.Segments[segIdx]
				s.Downloaded += written
				if s.End >= 0 {
					maxLen := s.End - s.Start + 1
					if s.Downloaded >= maxLen {
						s.Downloaded = maxLen
						s.State = SegmentDone
					}
				}
			}
			now := time.Now()
			d.speed.add(written, now)
			var firstEv *ProgressEvent
			if d.firstProgressEmitted.CompareAndSwap(false, true) {
				ev := d.buildProgressEventLocked(now)
				firstEv = &ev
			}
			d.mu.Unlock()
			if firstEv != nil {
				devdiag.RecordProgressEvent(len(firstEv.Segments), *firstEv)
				emitNonBlocking(d.events, *firstEv, true)
			}
		},
		onError: func(err error, fatal bool) {
			d.mu.Lock()
			if d.fatalErr == nil {
				d.fatalErr = err
			}
			d.mu.Unlock()
			if fatal || err != nil {
				runCancel()
			}
		},
		onStall: func(stalled bool, _ int64) {
			d.mu.Lock()
			ev := d.buildProgressEventLocked(time.Now())
			ev.DiskStalled = stalled
			d.mu.Unlock()
			emitNonBlocking(d.events, ev, true)
		},
	})
}

func (d *Downloader) syncSegmentTrackingLocked() {
	n := len(d.state.Segments)
	d.segQueued = make([]int64, n)
	d.segReadDone = make([]bool, n)
	for i, s := range d.state.Segments {
		d.segQueued[i] = s.Downloaded
		d.segReadDone[i] = s.State == SegmentDone
	}
}

func buildInitialSegments(totalSize int64, acceptRanges bool, maxConns int) []Segment {
	if totalSize == 0 {
		return nil
	}
	if totalSize < 0 || !acceptRanges {
		end := int64(-1)
		if totalSize > 0 {
			end = totalSize - 1
		}
		return []Segment{{
			ID:         0,
			Start:      0,
			End:        end,
			Downloaded: 0,
			State:      SegmentPending,
		}}
	}

	numSegs := maxConns
	if numSegs < 1 {
		numSegs = 1
	}
	if numSegs > maxTotalSegments {
		numSegs = maxTotalSegments
	}
	if totalSize/int64(numSegs) < minSegmentSize {
		numSegs = int(totalSize / minSegmentSize)
		if numSegs < 1 {
			numSegs = 1
		}
	}

	segs := make([]Segment, numSegs)
	baseSize := totalSize / int64(numSegs)
	for i := 0; i < numSegs; i++ {
		start := int64(i) * baseSize
		end := start + baseSize - 1
		if i == numSegs-1 {
			end = totalSize - 1
		}
		segs[i] = Segment{
			ID:         i,
			Start:      start,
			End:        end,
			Downloaded: 0,
			State:      SegmentPending,
		}
	}
	return segs
}

func (d *Downloader) resetForSingleConnFallback(runCtx context.Context, runCancel context.CancelFunc) error {
	d.mu.Lock()
	oldWriter := d.writer
	d.writer = nil
	filePath := d.state.FilePath
	dlID := d.state.ID
	volKey := d.volumeKey
	d.mu.Unlock()

	if oldWriter != nil {
		oldWriter.Abort()
		oldWriter.WaitClosed()
	}

	partPath := PartPath(filePath)
	var target PartWriteTarget
	if d.partWriterFactory != nil {
		var err error
		target, err = d.partWriterFactory(partPath, os.O_CREATE|os.O_RDWR|os.O_TRUNC)
		if err != nil {
			return fmt.Errorf("reset part writer: %w", err)
		}
	} else {
		f, err := os.OpenFile(partPath, os.O_CREATE|os.O_RDWR|os.O_TRUNC, 0o644)
		if err != nil {
			return fmt.Errorf("reset part file: %w", err)
		}
		target = f
	}

	writer := d.startDiskWriter(dlID, volKey, target, runCancel)

	d.mu.Lock()
	d.state.AcceptRanges = false
	d.state.MaxConns = 1
	end := int64(-1)
	if d.state.TotalSize > 0 {
		end = d.state.TotalSize - 1
	}
	d.state.Segments = []Segment{{
		ID:         0,
		Start:      0,
		End:        end,
		Downloaded: 0,
		State:      SegmentPending,
	}}
	d.syncSegmentTrackingLocked()
	d.speed.reset(time.Now())
	d.writer = writer
	d.mu.Unlock()
	_ = runCtx
	return nil
}

func (d *Downloader) claimInitialSegmentsLocked() []int {
	var indices []int
	for i := range d.state.Segments {
		if d.activeWorkers >= d.state.MaxConns {
			break
		}
		seg := &d.state.Segments[i]
		if seg.State == SegmentDone || (i < len(d.segReadDone) && d.segReadDone[i]) {
			continue
		}
		if seg.End >= 0 && seg.Start+seg.Downloaded > seg.End {
			seg.State = SegmentDone
			if i < len(d.segReadDone) {
				d.segReadDone[i] = true
			}
			continue
		}
		seg.State = SegmentRunning
		d.activeWorkers++
		indices = append(indices, i)
	}
	return indices
}

func (d *Downloader) hasPendingSegmentsLocked() bool {
	for i := range d.state.Segments {
		seg := d.state.Segments[i]
		if seg.State == SegmentPending {
			if seg.End < 0 || seg.Start+seg.Downloaded <= seg.End {
				return true
			}
		}
	}
	return false
}

type segmentOutcome int

const (
	outcomeDone segmentOutcome = iota
	outcomeYieldWorker
	outcomeFallbackSingle
	outcomeStopped
	outcomeFailed
)

func (d *Downloader) workerLoop(genCtx context.Context, genCancel context.CancelFunc, initialSegIdx int, useIfRange bool) {
	segIdx := initialSegIdx
	workerAccounted := true

	defer func() {
		if !workerAccounted {
			return
		}
		d.mu.Lock()
		if d.activeWorkers > 0 {
			d.activeWorkers--
		}
		d.mu.Unlock()
	}()

	for {
		outcome, err := d.runSegment(genCtx, genCancel, segIdx, useIfRange)
		switch outcome {
		case outcomeYieldWorker:
			workerAccounted = false
			return
		case outcomeFallbackSingle, outcomeStopped:
			return
		case outcomeFailed:
			d.mu.Lock()
			if d.fatalErr == nil {
				d.fatalErr = err
			}
			d.mu.Unlock()
			genCancel()
			return
		case outcomeDone:
			nextIdx, ok := d.stealWork()
			if !ok {
				return
			}
			segIdx = nextIdx
		}
	}
}

func (d *Downloader) runSegment(genCtx context.Context, genCancel context.CancelFunc, segIdx int, useIfRange bool) (segmentOutcome, error) {
	consecutiveFailures := 0

	for {
		if genCtx.Err() != nil {
			return outcomeStopped, genCtx.Err()
		}

		d.mu.Lock()
		seg := d.state.Segments[segIdx]
		queuedOff := seg.Downloaded
		if segIdx < len(d.segQueued) && d.segQueued[segIdx] > queuedOff {
			queuedOff = d.segQueued[segIdx]
		}
		originURL := d.state.URL
		targetURL := d.state.FinalURL
		if targetURL == "" {
			targetURL = originURL
		}
		acceptRanges := d.state.AcceptRanges
		etag := d.state.ETag
		lastMod := d.state.LastModified
		downgraded := d.redirectDowngraded
		allHeaders := MergeHeaders(d.state.Headers, d.sensitiveHeaders)
		d.mu.Unlock()
		headers := FilterHeadersForTarget(originURL, targetURL, allHeaders, downgraded)

		start := seg.Start + queuedOff
		end := seg.End
		if end >= 0 && start > end {
			d.mu.Lock()
			if segIdx < len(d.segReadDone) {
				d.segReadDone[segIdx] = true
			}
			d.mu.Unlock()
			return outcomeDone, nil
		}

		req, err := http.NewRequestWithContext(genCtx, http.MethodGet, targetURL, nil)
		if err != nil {
			d.markSegmentFailed(segIdx)
			return outcomeFailed, fmt.Errorf("create segment request: %w", err)
		}
		applyRequestHeaders(req, headers)

		isRanged := acceptRanges && end >= 0
		if isRanged {
			req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", start, end))
			if useIfRange {
				if etag != "" {
					req.Header.Set("If-Range", etag)
				} else if lastMod != "" {
					req.Header.Set("If-Range", lastMod)
				}
			}
		}

		if d.firstReqLogged.CompareAndSwap(false, true) {
			trace.Log("daemon", d.state.ID, "first_segment_request_sent", map[string]any{"seg": segIdx})
		}
		resp, err := d.client.Do(req)
		if err != nil {
			if genCtx.Err() != nil {
				return outcomeStopped, genCtx.Err()
			}
			if isConnRefusedOrReset(err) && d.handleTooManyConns(segIdx) {
				return outcomeYieldWorker, nil
			}
			consecutiveFailures++
			if consecutiveFailures >= maxConsecRetries {
				d.markSegmentFailed(segIdx)
				return outcomeFailed, fmt.Errorf("segment %d failed after %d retries: %w", segIdx, consecutiveFailures, err)
			}
			if waitErr := d.sleepBackoff(genCtx, consecutiveFailures); waitErr != nil {
				return outcomeStopped, waitErr
			}
			continue
		}

		if resp.StatusCode == http.StatusTooManyRequests || resp.StatusCode == http.StatusServiceUnavailable {
			_ = resp.Body.Close()
			if d.handleTooManyConns(segIdx) {
				return outcomeYieldWorker, nil
			}
			consecutiveFailures++
			if consecutiveFailures >= maxConsecRetries {
				d.markSegmentFailed(segIdx)
				return outcomeFailed, fmt.Errorf("segment %d rejected with status %d after %d retries", segIdx, resp.StatusCode, consecutiveFailures)
			}
			if waitErr := d.sleepBackoff(genCtx, consecutiveFailures); waitErr != nil {
				return outcomeStopped, waitErr
			}
			continue
		}

		if isRanged && resp.StatusCode == http.StatusOK {
			_ = resp.Body.Close()
			d.mu.Lock()
			d.fallbackSingleConn = true
			d.state.AcceptRanges = false
			d.mu.Unlock()
			genCancel()
			return outcomeFallbackSingle, nil
		}

		expectedStatus := http.StatusOK
		if isRanged {
			expectedStatus = http.StatusPartialContent
		}
		if resp.StatusCode != expectedStatus {
			_ = resp.Body.Close()
			if resp.StatusCode >= 500 && resp.StatusCode < 600 {
				consecutiveFailures++
				if consecutiveFailures >= maxConsecRetries {
					d.markSegmentFailed(segIdx)
					return outcomeFailed, fmt.Errorf("segment %d received HTTP %d after %d retries", segIdx, resp.StatusCode, consecutiveFailures)
				}
				if waitErr := d.sleepBackoff(genCtx, consecutiveFailures); waitErr != nil {
					return outcomeStopped, waitErr
				}
				continue
			}
			d.markSegmentFailed(segIdx)
			return outcomeFailed, fmt.Errorf("segment %d unexpected HTTP status %d", segIdx, resp.StatusCode)
		}

		// Watcher goroutine closes resp.Body immediately when genCtx cancels,
		// unblocking any stuck body.Read call within milliseconds.
		watchDone := make(chan struct{})
		go func(body io.Closer) {
			select {
			case <-genCtx.Done():
				_ = body.Close()
			case <-watchDone:
			}
		}(resp.Body)

		streamDone, streamErr := d.streamSegmentBody(genCtx, segIdx, resp.Body, queuedOff, &consecutiveFailures)
		close(watchDone)
		_ = resp.Body.Close()

		if streamErr != nil {
			if genCtx.Err() != nil {
				return outcomeStopped, genCtx.Err()
			}
			if errors.Is(streamErr, errWriterAborted) || errors.Is(streamErr, ErrDiskFull) || IsDiskFullError(streamErr) {
				d.markSegmentFailed(segIdx)
				return outcomeFailed, streamErr
			}
			if !isRanged {
				d.mu.Lock()
				d.state.Segments[segIdx].Downloaded = 0
				if segIdx < len(d.segQueued) {
					d.segQueued[segIdx] = 0
				}
				d.mu.Unlock()
			}
			consecutiveFailures++
			if consecutiveFailures >= maxConsecRetries {
				d.markSegmentFailed(segIdx)
				return outcomeFailed, fmt.Errorf("segment %d failed after %d retries: %w", segIdx, consecutiveFailures, streamErr)
			}
			if waitErr := d.sleepBackoff(genCtx, consecutiveFailures); waitErr != nil {
				return outcomeStopped, waitErr
			}
			continue
		}

		if streamDone {
			return outcomeDone, nil
		}

		if !isRanged {
			d.mu.Lock()
			d.state.Segments[segIdx].Downloaded = 0
			if segIdx < len(d.segQueued) {
				d.segQueued[segIdx] = 0
			}
			d.mu.Unlock()
		}
		consecutiveFailures++
		if consecutiveFailures >= maxConsecRetries {
			d.markSegmentFailed(segIdx)
			return outcomeFailed, fmt.Errorf("segment %d ended prematurely after %d retries", segIdx, consecutiveFailures)
		}
		if waitErr := d.sleepBackoff(genCtx, consecutiveFailures); waitErr != nil {
			return outcomeStopped, waitErr
		}
	}
}

func (d *Downloader) streamSegmentBody(
	ctx context.Context,
	segIdx int,
	body io.Reader,
	queuedDownloaded int64,
	consecutiveFailures *int,
) (bool, error) {
	d.mu.Lock()
	w := d.writer
	segStart := d.state.Segments[segIdx].Start
	d.mu.Unlock()
	if w == nil {
		return false, errWriterAborted
	}

	var (
		poolBuf      []byte
		bufOffset    int64
		bufFilled    int
		bufFillStart time.Time
	)

	flushBuf := func() error {
		if poolBuf == nil {
			return nil
		}
		b := poolBuf
		off := bufOffset
		n := bufFilled
		poolBuf = nil
		bufFilled = 0
		if n <= 0 {
			d.writeBudget.Release(b)
			return nil
		}
		return w.Enqueue(ctx, segIdx, off, n, b)
	}

	defer func() {
		if poolBuf != nil {
			d.writeBudget.Release(poolBuf)
			poolBuf = nil
		}
	}()

	for {
		if ctx.Err() != nil {
			return false, ctx.Err()
		}

		if poolBuf == nil {
			var acqErr error
			poolBuf, acqErr = d.writeBudget.Acquire(ctx)
			if acqErr != nil {
				return false, acqErr
			}
			bufOffset = segStart + queuedDownloaded
			bufFilled = 0
			bufFillStart = time.Now()
		}

		// Compute remaining capacity in current pooled 1 MiB buffer and segment.
		d.mu.Lock()
		curEnd := d.state.Segments[segIdx].End
		d.mu.Unlock()

		writeOffset := segStart + queuedDownloaded
		if curEnd >= 0 && writeOffset > curEnd {
			if err := flushBuf(); err != nil {
				return false, err
			}
			d.mu.Lock()
			if segIdx < len(d.segReadDone) {
				d.segReadDone[segIdx] = true
			}
			d.mu.Unlock()
			return true, nil
		}

		maxRead := len(poolBuf) - bufFilled
		if curEnd >= 0 {
			maxAllow := curEnd - writeOffset + 1
			if int64(maxRead) > maxAllow {
				maxRead = int(maxAllow)
			}
		}
		if maxRead <= 0 {
			if err := flushBuf(); err != nil {
				return false, err
			}
			continue
		}

		n, readErr := body.Read(poolBuf[bufFilled : bufFilled+maxRead])
		reachedEnd := false

		if n > 0 {
			if d.firstByteLogged.CompareAndSwap(false, true) {
				trace.Log("daemon", d.state.ID, "first_segment_first_byte", map[string]any{"bytes": n})
			}
			*consecutiveFailures = 0

			// Re-check curEnd after blocking Read in case stealWork shortened this segment.
			d.mu.Lock()
			curEnd = d.state.Segments[segIdx].End
			d.mu.Unlock()

			toKeep := int64(n)
			if curEnd >= 0 {
				if writeOffset > curEnd {
					toKeep = 0
					reachedEnd = true
				} else {
					maxAllow := curEnd - writeOffset + 1
					if toKeep >= maxAllow {
						toKeep = maxAllow
						reachedEnd = true
					}
				}
			}

			if toKeep > 0 {
				if err := d.limiter.WaitN(ctx, int(toKeep)); err != nil {
					return false, err
				}
				bufFilled += int(toKeep)
				queuedDownloaded += toKeep

				d.mu.Lock()
				if segIdx < len(d.segQueued) {
					d.segQueued[segIdx] = queuedDownloaded
				}
				d.mu.Unlock()
			}
		}

		// Flush pooled buffer when full, segment done, EOF/error, or enough time passed.
		elapsed := time.Since(bufFillStart)
		shouldFlush := reachedEnd ||
			readErr != nil ||
			bufFilled >= len(poolBuf) ||
			(bufFilled >= bufferFlushMinBytes && elapsed >= bufferFlushFastDelay) ||
			(bufFilled > 0 && elapsed >= bufferFlushMaxDelay)

		if shouldFlush && bufFilled > 0 {
			if err := flushBuf(); err != nil {
				return false, err
			}
		}

		if reachedEnd {
			d.mu.Lock()
			if segIdx < len(d.segReadDone) {
				d.segReadDone[segIdx] = true
			}
			d.mu.Unlock()
			return true, nil
		}

		if readErr == io.EOF {
			d.mu.Lock()
			s := &d.state.Segments[segIdx]
			if s.End < 0 {
				d.state.TotalSize = queuedDownloaded
				if queuedDownloaded > 0 {
					s.End = queuedDownloaded - 1
				} else {
					s.End = -1
					s.State = SegmentDone
				}
				if segIdx < len(d.segReadDone) {
					d.segReadDone[segIdx] = true
				}
				d.mu.Unlock()
				return true, nil
			}
			if s.Start+queuedDownloaded > s.End {
				if segIdx < len(d.segReadDone) {
					d.segReadDone[segIdx] = true
				}
				d.mu.Unlock()
				return true, nil
			}
			d.mu.Unlock()
			return false, nil
		}

		if readErr != nil {
			return false, readErr
		}
	}
}

func (d *Downloader) handleTooManyConns(segIdx int) bool {
	d.mu.Lock()
	if d.activeWorkers <= 1 {
		d.mu.Unlock()
		return false
	}

	newLimit := d.state.MaxConns
	if d.activeWorkers < newLimit {
		newLimit = d.activeWorkers
	}
	newLimit--
	if newLimit < 1 {
		newLimit = 1
	}
	d.state.MaxConns = newLimit
	d.activeWorkers--
	d.state.Segments[segIdx].State = SegmentPending
	host := extractHost(d.state.FinalURL, d.state.URL)
	d.mu.Unlock()

	// Persist host limit OUTSIDE d.mu.Lock() (may touch SQLite).
	if host != "" {
		d.hostLimits.SetHostLimit(host, newLimit)
	}
	return true
}

func (d *Downloader) stealWork() (int, bool) {
	d.mu.Lock()
	defer d.mu.Unlock()

	if d.activeWorkers > d.state.MaxConns {
		return -1, false
	}

	for i := range d.state.Segments {
		seg := &d.state.Segments[i]
		if seg.State != SegmentPending {
			continue
		}
		if seg.End >= 0 && seg.Start+seg.Downloaded > seg.End {
			seg.State = SegmentDone
			if i < len(d.segReadDone) {
				d.segReadDone[i] = true
			}
			continue
		}
		seg.State = SegmentRunning
		return i, true
	}

	if !d.state.AcceptRanges || d.state.TotalSize <= 0 {
		return -1, false
	}
	// Step 3.4: Cap total segments at 64 per download.
	if len(d.state.Segments) >= maxTotalSegments {
		return -1, false
	}

	// Step 3.4: Minimum split size = max(512 KiB, totalSize/512).
	minSplit := minSplitRemSize
	if scaled := d.state.TotalSize / 512; scaled > minSplit {
		minSplit = scaled
	}

	bestIdx := -1
	var bestRem int64
	for i := range d.state.Segments {
		seg := d.state.Segments[i]
		if seg.State != SegmentRunning || (i < len(d.segReadDone) && d.segReadDone[i]) {
			continue
		}
		if seg.End < 0 {
			continue
		}
		progressed := seg.Downloaded
		if i < len(d.segQueued) && d.segQueued[i] > progressed {
			progressed = d.segQueued[i]
		}
		rem := (seg.End - seg.Start + 1) - progressed
		if rem > bestRem {
			bestRem = rem
			bestIdx = i
		}
	}

	if bestIdx < 0 || bestRem < minSplit {
		return -1, false
	}

	victim := &d.state.Segments[bestIdx]
	progressed := victim.Downloaded
	if bestIdx < len(d.segQueued) && d.segQueued[bestIdx] > progressed {
		progressed = d.segQueued[bestIdx]
	}
	curPos := victim.Start + progressed
	mid := curPos + bestRem/2
	oldEnd := victim.End
	if mid <= curPos || mid > oldEnd {
		return -1, false
	}
	victim.End = mid - 1

	newSeg := Segment{
		ID:         len(d.state.Segments),
		Start:      mid,
		End:        oldEnd,
		Downloaded: 0,
		State:      SegmentRunning,
	}
	d.state.Segments = append(d.state.Segments, newSeg)
	d.segQueued = append(d.segQueued, 0)
	d.segReadDone = append(d.segReadDone, false)
	return len(d.state.Segments) - 1, true
}

func (d *Downloader) markSegmentFailed(segIdx int) {
	d.mu.Lock()
	if segIdx >= 0 && segIdx < len(d.state.Segments) {
		d.state.Segments[segIdx].State = SegmentFailed
	}
	d.mu.Unlock()
}

func (d *Downloader) sleepBackoff(ctx context.Context, attempt int) error {
	shift := attempt - 1
	if shift < 0 {
		shift = 0
	}
	if shift > 5 {
		shift = 5
	}
	delay := d.retryBase * time.Duration(1<<shift)
	if delay > maxRetryBackoff {
		delay = maxRetryBackoff
	}

	timer := time.NewTimer(delay)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-timer.C:
		return nil
	}
}

func (d *Downloader) runBackgroundLoops(ctx context.Context) {
	saveTicker := time.NewTicker(autosaveInterval)
	progressTicker := time.NewTicker(progressEmitInterval)
	defer saveTicker.Stop()
	defer progressTicker.Stop()

	saveTickCount := 0
	lastEmit := time.Time{}

	for {
		select {
		case <-ctx.Done():
			return
		case <-saveTicker.C:
			saveTickCount++
			doFsync := (saveTickCount % autosaveFsyncEvery) == 0
			d.mu.Lock()
			snap := d.state.Clone()
			d.mu.Unlock()
			_ = SaveStateWithSync(SidecarPath(snap.FilePath), &snap, doFsync)
		case now := <-progressTicker.C:
			watched := d.isProgressWatched == nil || d.isProgressWatched()
			if !watched && !lastEmit.IsZero() && now.Sub(lastEmit) < progressEmitIntervalInactive {
				continue
			}
			lastEmit = now
			d.mu.Lock()
			ev := d.buildProgressEventLocked(now)
			d.mu.Unlock()
			devdiag.RecordProgressEvent(len(ev.Segments), ev)
			emitNonBlocking(d.events, ev, true)
		}
	}
}

func (d *Downloader) buildProgressEventLocked(now time.Time) ProgressEvent {
	var totalDownloaded int64
	for _, s := range d.state.Segments {
		totalDownloaded += s.Downloaded
	}
	segInfos := MergeAndCapSegments(d.state.Segments, maxProgressSegments)

	speedBps := d.speed.speedBps(now)
	var eta int64 = -1
	if d.state.TotalSize > 0 {
		if totalDownloaded >= d.state.TotalSize {
			eta = 0
		} else if speedBps > 0 {
			eta = (d.state.TotalSize - totalDownloaded) / speedBps
		}
	}

	stalled := false
	if d.writer != nil {
		stalled, _ = d.writer.IsStalled()
	}

	return ProgressEvent{
		ID:          d.state.ID,
		Status:      d.state.Status,
		TotalSize:   d.state.TotalSize,
		Downloaded:  totalDownloaded,
		SpeedBps:    speedBps,
		ETASeconds:  eta,
		Segments:    segInfos,
		ActiveConns: d.activeWorkers,
		DiskStalled: stalled,
	}
}

func (d *Downloader) finalizeRun(parentCtx, runCtx context.Context) error {
	d.mu.Lock()
	reason := d.stopReason
	stopErr := d.stopErr
	fatalErr := d.fatalErr
	writer := d.writer
	cleanupFn := d.onCloseCleanup
	d.mu.Unlock()

	if reason == "error" && stopErr != nil {
		d.mu.Lock()
		d.state.Status = StatusError
		for i := range d.state.Segments {
			if d.state.Segments[i].State == SegmentRunning {
				d.state.Segments[i].State = SegmentPending
			}
		}
		snap := d.state.Clone()
		ev := d.buildProgressEventLocked(time.Now())
		ev.Error = stopErr.Error()
		d.mu.Unlock()

		_ = SaveStateWithSync(SidecarPath(snap.FilePath), &snap, false)
		if writer != nil {
			writer.AbortAndCloseAsync(func() {
				finalSnap := d.State()
				_ = SaveStateWithSync(SidecarPath(finalSnap.FilePath), &finalSnap, false)
			})
		}
		emitNonBlocking(d.events, ev, true)
		return stopErr
	}

	if reason == "pause" {
		d.mu.Lock()
		d.state.Status = StatusPaused
		for i := range d.state.Segments {
			if d.state.Segments[i].State == SegmentRunning {
				d.state.Segments[i].State = SegmentPending
			}
		}
		snap := d.state.Clone()
		ev := d.buildProgressEventLocked(time.Now())
		d.mu.Unlock()

		// Save current committed state immediately and let handle close + final
		// sidecar flush happen asynchronously without blocking on stalled I/O.
		_ = SaveStateWithSync(SidecarPath(snap.FilePath), &snap, false)
		if writer != nil {
			writer.AbortAndCloseAsync(func() {
				finalSnap := d.State()
				_ = SaveStateWithSync(SidecarPath(finalSnap.FilePath), &finalSnap, true)
			})
		}
		emitNonBlocking(d.events, ev, true)
		return ErrPaused
	}

	if reason == "cancel" || parentCtx.Err() != nil || (runCtx.Err() != nil && fatalErr == nil) {
		d.mu.Lock()
		if reason == "cancel" {
			d.state.Status = StatusCancelled
		} else {
			d.state.Status = StatusPaused
		}
		for i := range d.state.Segments {
			if d.state.Segments[i].State == SegmentRunning {
				d.state.Segments[i].State = SegmentPending
			}
		}
		snap := d.state.Clone()
		ev := d.buildProgressEventLocked(time.Now())
		d.mu.Unlock()

		if reason == "cancel" {
			// Do NOT wait for a stalled kernel WriteAt; release handle & run
			// deletion callback asynchronously in background.
			if writer != nil {
				writer.AbortAndCloseAsync(cleanupFn)
			} else if cleanupFn != nil {
				go cleanupFn()
			}
			emitNonBlocking(d.events, ev, true)
			return ErrCanceled
		}

		// Parent context cancelled (daemon shutdown): save sidecar immediately
		// without waiting for stalled disk writes.
		_ = SaveStateWithSync(SidecarPath(snap.FilePath), &snap, false)
		if writer != nil {
			writer.AbortAndCloseAsync(func() {
				finalSnap := d.State()
				_ = SaveStateWithSync(SidecarPath(finalSnap.FilePath), &finalSnap, true)
			})
		}
		emitNonBlocking(d.events, ev, true)
		return parentCtx.Err()
	}

	if fatalErr != nil {
		d.mu.Lock()
		d.state.Status = StatusError
		snap := d.state.Clone()
		ev := d.buildProgressEventLocked(time.Now())
		ev.Error = fatalErr.Error()
		d.mu.Unlock()

		if writer != nil {
			writer.AbortAndCloseAsync(func() {
				finalSnap := d.State()
				_ = SaveStateWithSync(SidecarPath(finalSnap.FilePath), &finalSnap, false)
			})
		}
		_ = SaveStateWithSync(SidecarPath(snap.FilePath), &snap, false)
		emitNonBlocking(d.events, ev, true)
		return fatalErr
	}

	return d.finalizeSuccess()
}

func (d *Downloader) finalizeSuccess() error {
	d.mu.Lock()
	writer := d.writer
	d.mu.Unlock()

	// Normal completion: flush all buffered chunks to disk, clear sparse flag,
	// and close the .part handle before renaming.
	if writer != nil {
		if err := writer.FlushAndClose(true); err != nil {
			if errors.Is(err, errWriterAborted) {
				d.mu.Lock()
				reason := d.stopReason
				fatalErr := d.fatalErr
				cleanupFn := d.onCloseCleanup
				if fatalErr != nil && reason == "" {
					d.mu.Unlock()
					return d.failWithError(fatalErr)
				}
				if reason == "cancel" {
					d.state.Status = StatusCancelled
				} else {
					d.state.Status = StatusPaused
				}
				snap := d.state.Clone()
				ev := d.buildProgressEventLocked(time.Now())
				d.mu.Unlock()

				if reason == "cancel" {
					writer.AbortAndCloseAsync(cleanupFn)
					emitNonBlocking(d.events, ev, true)
					return ErrCanceled
				}
				_ = SaveStateWithSync(SidecarPath(snap.FilePath), &snap, false)
				writer.AbortAndCloseAsync(func() {
					finalSnap := d.State()
					_ = SaveStateWithSync(SidecarPath(finalSnap.FilePath), &finalSnap, true)
				})
				emitNonBlocking(d.events, ev, true)
				return ErrPaused
			}
			return d.failWithError(fmt.Errorf("flush/close part file: %w", err))
		}
	}

	d.mu.Lock()
	filePath := d.state.FilePath
	totalSize := d.state.TotalSize
	var sumLengths int64
	allDone := true
	for _, s := range d.state.Segments {
		if s.State != SegmentDone {
			allDone = false
			break
		}
		if s.Length() > 0 {
			sumLengths += s.Length()
		}
	}
	d.mu.Unlock()

	if !allDone {
		return d.failWithError(errors.New("download incomplete: not all segments finished"))
	}
	if totalSize > 0 && sumLengths != totalSize {
		return d.failWithError(fmt.Errorf("segment length mismatch: got %d, want %d", sumLengths, totalSize))
	}

	partPath := PartPath(filePath)
	sidecarPath := SidecarPath(filePath)

	if d.partWriterFactory == nil {
		fi, err := os.Stat(partPath)
		if err != nil {
			return d.failWithError(fmt.Errorf("stat completed part file: %w", err))
		}
		if fi.Size() != totalSize {
			return d.failWithError(fmt.Errorf("part file size mismatch: got %d, want %d", fi.Size(), totalSize))
		}

		finalPath, err := ResolveUniquePath(filePath)
		if err != nil {
			return d.failWithError(err)
		}
		if err := os.Rename(partPath, finalPath); err != nil {
			return d.failWithError(fmt.Errorf("rename part file to final path: %w", err))
		}
		filePath = finalPath
	}

	d.mu.Lock()
	d.state.FilePath = filePath
	d.state.Status = StatusCompleted
	ev := d.buildProgressEventLocked(time.Now())
	ev.ETASeconds = 0
	d.mu.Unlock()

	_ = os.Remove(sidecarPath)
	emitNonBlocking(d.events, ev, true)
	return nil
}

func (d *Downloader) failWithError(err error) error {
	d.mu.Lock()
	d.state.Status = StatusError
	snap := d.state.Clone()
	ev := d.buildProgressEventLocked(time.Now())
	ev.Error = err.Error()
	d.mu.Unlock()

	_ = SaveStateWithSync(SidecarPath(snap.FilePath), &snap, false)
	emitNonBlocking(d.events, ev, true)
	return err
}

func extractHost(primaryURL, fallbackURL string) string {
	for _, raw := range []string{primaryURL, fallbackURL} {
		if raw == "" {
			continue
		}
		if u, err := url.Parse(raw); err == nil && u.Host != "" {
			return strings.ToLower(u.Host)
		}
	}
	return ""
}

func isConnRefusedOrReset(err error) bool {
	if err == nil {
		return false
	}
	if errors.Is(err, syscall.ECONNREFUSED) || errors.Is(err, syscall.ECONNRESET) {
		return true
	}
	msg := strings.ToLower(err.Error())
	return strings.Contains(msg, "connection refused") || strings.Contains(msg, "connection reset")
}

package manager

import (
	"context"
	"net/url"
	"path"
	"path/filepath"
	"strings"
	"time"

	"novadrop/internal/appdirs"
	"novadrop/internal/engine"
	"novadrop/internal/redact"
	"novadrop/internal/store"
	"novadrop/internal/trace"
)

const (
	capturePendingTTL   = 30 * time.Second
	captureProbeTimeout = 15 * time.Second
)

// CaptureRequest represents a browser-intercepted download submitted via
// POST /api/v1/capture and published as a WebSocket "capture_request" event.
type CaptureRequest struct {
	CaptureID string            `json:"captureId,omitempty"`
	URL       string            `json:"url"`
	FinalURL  string            `json:"finalUrl,omitempty"`
	Headers   map[string]string `json:"headers,omitempty"`
	FileName  string            `json:"fileName"`
	Size      int64             `json:"size"`
	Mime      string            `json:"mime"`
	Referer   string            `json:"referer"`
	Source    string            `json:"source"`
	Category  string            `json:"category,omitempty"`
}

// CaptureUpdate is published as a WebSocket "capture_update" event after the
// daemon's asynchronous HTTP probe finishes enriching a captured download.
type CaptureUpdate struct {
	CaptureID    string `json:"captureId"`
	FinalURL     string `json:"finalUrl"`
	FileName     string `json:"fileName"`
	TotalSize    int64  `json:"totalSize"`
	AcceptRanges bool   `json:"acceptRanges"`
	Category     string `json:"category"`
	ProbeError   string `json:"probeError,omitempty"`
}

// CaptureResponse is returned by POST /api/v1/capture.
type CaptureResponse struct {
	Action    string `json:"action"` // "handled" | "ignore"
	CaptureID string `json:"captureId,omitempty"`
}

type queuedCapture struct {
	req       CaptureRequest
	update    *CaptureUpdate
	expiresAt time.Time
}

// ShouldCapture decides whether a browser download matches the user's capture
// rules (excluded hosts, minimum size, and captured file extensions).
func ShouldCapture(cfg store.Settings, req CaptureRequest) bool {
	if !cfg.BrowserCaptureEnabled {
		return false
	}
	if strings.TrimSpace(req.URL) == "" {
		return false
	}

	u, err := url.Parse(req.URL)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") {
		return false
	}

	host := strings.ToLower(u.Hostname())
	if isHostExcluded(host, cfg.CaptureExcludedHosts) {
		return false
	}
	if req.FinalURL != "" {
		if fu, err := url.Parse(req.FinalURL); err == nil {
			if isHostExcluded(strings.ToLower(fu.Hostname()), cfg.CaptureExcludedHosts) {
				return false
			}
		}
	}
	if req.Referer != "" {
		if ru, err := url.Parse(req.Referer); err == nil {
			if isHostExcluded(strings.ToLower(ru.Hostname()), cfg.CaptureExcludedHosts) {
				return false
			}
		}
	}

	if req.Size > 0 && cfg.MinCaptureSizeKB > 0 && req.Size < cfg.MinCaptureSizeKB*1024 {
		return false
	}

	ext := extractCaptureExt(req)
	if ext == "" {
		return false
	}
	for _, allowed := range cfg.CaptureExtensions {
		norm := strings.ToLower(strings.TrimPrefix(strings.TrimSpace(allowed), "."))
		if norm != "" && norm == ext {
			return true
		}
	}
	return false
}

func isHostExcluded(host string, excluded []string) bool {
	if host == "" {
		return false
	}
	for _, raw := range excluded {
		pattern := strings.ToLower(strings.TrimSpace(raw))
		pattern = strings.TrimPrefix(pattern, "*.")
		if pattern == "" {
			continue
		}
		if host == pattern || strings.HasSuffix(host, "."+pattern) {
			return true
		}
	}
	return false
}

func extractCaptureExt(req CaptureRequest) string {
	// Prefer a valid (non-generic) browser filename hint first.
	if engine.IsValidCaptureFileName(req.FileName) {
		return strings.ToLower(strings.TrimPrefix(filepath.Ext(strings.TrimSpace(req.FileName)), "."))
	}
	// Next inspect finalUrl path, then original url path.
	for _, rawURL := range []string{req.FinalURL, req.URL} {
		rawURL = strings.TrimSpace(rawURL)
		if rawURL == "" {
			continue
		}
		u, err := url.Parse(rawURL)
		if err != nil || u.Path == "" || strings.HasSuffix(u.Path, "/") {
			continue
		}
		seg := path.Base(u.Path)
		if decoded, err := url.PathUnescape(seg); err == nil && decoded != "" {
			seg = decoded
		}
		if ext := strings.ToLower(strings.TrimPrefix(filepath.Ext(seg), ".")); ext != "" {
			return ext
		}
	}
	// Fall back to MIME-derived extension if known (never ".bin").
	if guessed := engine.ResolveCaptureFileName(engine.CaptureNameInput{MimeType: req.Mime}); guessed != "download" {
		if ext := strings.ToLower(strings.TrimPrefix(filepath.Ext(guessed), ".")); ext != "" {
			return ext
		}
	}
	// Preserve explicit uncaptured extension check (e.g. "page.html") if provided.
	if trimmed := strings.TrimSpace(req.FileName); trimmed != "" {
		return strings.ToLower(strings.TrimPrefix(filepath.Ext(trimmed), "."))
	}
	return ""
}

// HandleCapture evaluates capture rules for req. If captured, it assigns a
// random captureId, computes an immediate best-effort filename & category,
// publishes "capture_request" immediately (or queues it for 30 s while launching
// the UI), and spawns a background goroutine that runs engine.Probe() (15 s
// timeout) and publishes "capture_update" with the enriched metadata.
func (m *Manager) HandleCapture(req CaptureRequest) CaptureResponse {
	cfg := m.Settings()
	if !ShouldCapture(cfg, req) {
		return CaptureResponse{Action: "ignore"}
	}

	if strings.TrimSpace(req.CaptureID) == "" {
		req.CaptureID = newID()
	}

	// Strip URL userinfo and keep all sensitive headers strictly in daemon memory
	// keyed by captureId (never sent over WebSocket to the UI).
	cleanURL, basicAuth, hadUserinfo, _ := engine.ExtractAndStripURLUserinfo(req.URL)
	if cleanURL != "" {
		req.URL = cleanURL
	}
	req.FinalURL = engine.StripURLUserinfo(req.FinalURL)
	req.Referer = engine.StripURLUserinfo(req.Referer)

	pubHeaders, sensHeaders := engine.SplitHeaders(req.Headers)
	if hadUserinfo && basicAuth != "" && headerLookup(sensHeaders, "Authorization") == "" {
		sensHeaders = engine.MergeHeaders(sensHeaders, map[string]string{"Authorization": basicAuth})
	}
	if len(sensHeaders) > 0 {
		m.storeCaptureSecrets(req.CaptureID, sensHeaders)
	}
	fullHeaders := engine.MergeHeaders(pubHeaders, sensHeaders)
	req.Headers = pubHeaders

	trace.Log("daemon", req.CaptureID, "capture_recv", map[string]any{
		"host": trace.SafeHost(req.URL),
	})
	// Fix E.4: warm the positive in-process DNS cache the moment a capture arrives.
	engine.PrefetchDNS(req.URL)
	if req.FinalURL != "" && req.FinalURL != req.URL {
		engine.PrefetchDNS(req.FinalURL)
	}

	rawExtFileName := req.FileName
	initialName := engine.ResolveCaptureFileName(engine.CaptureNameInput{
		ExtensionFileName: rawExtFileName,
		FinalURL:          req.FinalURL,
		OriginalURL:       req.URL,
		MimeType:          req.Mime,
	})
	req.FileName = initialName
	req.Category = appdirs.CategoryFor(initialName)

	if m.bus.SubscriberCount() > 0 {
		m.bus.Publish(Event{
			Type: EventCaptureRequest,
			Data: req,
		})
		trace.Log("daemon", req.CaptureID, "capture_event_published", map[string]any{"queued": false})
	} else {
		now := m.nowFunc()
		m.mu.Lock()
		m.pruneCapturesLocked(now)
		m.pendingCaptures = append(m.pendingCaptures, queuedCapture{
			req:       req,
			expiresAt: now.Add(capturePendingTTL),
		})
		launcher := m.uiLauncher
		m.mu.Unlock()
		trace.Log("daemon", req.CaptureID, "capture_event_published", map[string]any{"queued": true})

		if launcher != nil {
			go func() {
				if err := launcher(); err != nil {
					m.emitLog("warn", "", "", "failed to launch UI for capture: "+err.Error(), false, 0)
				}
			}()
		}
	}

	// Enrich asynchronously with a real HTTP Probe so the dialog opens
	// immediately and smoothly receives Content-Disposition, redirects, and size.
	m.wg.Add(1)
	go func(orig CaptureRequest, extFileName string, probeHeaders map[string]string, settings store.Settings) {
		defer m.wg.Done()
		m.enrichCaptureAsync(orig, extFileName, probeHeaders, settings)
	}(req, rawExtFileName, fullHeaders, cfg)

	return CaptureResponse{
		Action:    "handled",
		CaptureID: req.CaptureID,
	}
}

func (m *Manager) enrichCaptureAsync(req CaptureRequest, rawExtFileName string, probeHeaders map[string]string, cfg store.Settings) {
	probeCtx, cancel := context.WithTimeout(m.ctx, captureProbeTimeout)
	defer cancel()

	headers := make(map[string]string, len(probeHeaders)+2)
	for k, v := range probeHeaders {
		headers[k] = v
	}
	if req.Referer != "" && headerLookup(headers, "Referer") == "" {
		headers["Referer"] = req.Referer
	}
	mergedHeaders := mergeDefaultHeaders(headers, cfg.UserAgent)

	targetURL := strings.TrimSpace(req.FinalURL)
	if targetURL == "" {
		targetURL = strings.TrimSpace(req.URL)
	}

	client := m.buildProbeHTTPClient(cfg)
	probe, err := m.probeCached(probeCtx, client, targetURL, mergedHeaders)

	var update CaptureUpdate
	if err != nil {
		fallbackName := engine.ResolveCaptureFileName(engine.CaptureNameInput{
			ExtensionFileName: rawExtFileName,
			FinalURL:          req.FinalURL,
			OriginalURL:       req.URL,
			MimeType:          req.Mime,
		})
		update = CaptureUpdate{
			CaptureID:  req.CaptureID,
			FinalURL:   engine.StripURLUserinfo(targetURL),
			FileName:   fallbackName,
			TotalSize:  req.Size,
			Category:   appdirs.CategoryFor(fallbackName),
			ProbeError: redact.Error(err),
		}
	} else {
		probe.FinalURL = engine.StripURLUserinfo(probe.FinalURL)
		mimeType := strings.TrimSpace(probe.ContentType)
		if mimeType == "" {
			mimeType = req.Mime
		}
		finalName := engine.ResolveCaptureFileName(engine.CaptureNameInput{
			ExtensionFileName: rawExtFileName,
			ProbeFileName:     probe.FileName,
			ProbeCDFileName:   probe.ContentDispositionFileName,
			FinalURL:          probe.FinalURL,
			OriginalURL:       req.URL,
			MimeType:          mimeType,
		})
		totalSize := probe.TotalSize
		if totalSize < 0 && req.Size > 0 {
			totalSize = req.Size
		}
		update = CaptureUpdate{
			CaptureID:    req.CaptureID,
			FinalURL:     probe.FinalURL,
			FileName:     finalName,
			TotalSize:    totalSize,
			AcceptRanges: probe.AcceptRanges,
			Category:     appdirs.CategoryFor(finalName),
		}
	}

	// If the capture is still queued (UI hasn't connected yet), attach the
	// completed update so the UI receives both when it connects.
	m.mu.Lock()
	for i := range m.pendingCaptures {
		if m.pendingCaptures[i].req.CaptureID == req.CaptureID {
			cp := update
			m.pendingCaptures[i].update = &cp
			break
		}
	}
	m.mu.Unlock()

	m.bus.Publish(Event{
		Type: EventCaptureUpdate,
		Data: update,
	})
}

// PendingCapturePair holds a queued CaptureRequest and any CaptureUpdate that
// already completed before the UI WebSocket connected.
type PendingCapturePair struct {
	Request CaptureRequest
	Update  *CaptureUpdate
}

// DrainPendingCaptures returns and clears all unexpired queued browser capture
// requests (along with any completed probe updates) so a newly connected UI
// WebSocket client receives them immediately.
func (m *Manager) DrainPendingCaptures() []PendingCapturePair {
	now := m.nowFunc()
	m.mu.Lock()
	defer m.mu.Unlock()
	m.pruneCapturesLocked(now)
	if len(m.pendingCaptures) == 0 {
		return nil
	}
	out := make([]PendingCapturePair, len(m.pendingCaptures))
	for i, item := range m.pendingCaptures {
		out[i] = PendingCapturePair{
			Request: item.req,
			Update:  item.update,
		}
	}
	m.pendingCaptures = nil
	return out
}

func (m *Manager) pruneCapturesLocked(now time.Time) {
	if len(m.pendingCaptures) == 0 {
		return
	}
	kept := m.pendingCaptures[:0]
	for _, item := range m.pendingCaptures {
		if now.Before(item.expiresAt) {
			kept = append(kept, item)
		}
	}
	m.pendingCaptures = kept
}

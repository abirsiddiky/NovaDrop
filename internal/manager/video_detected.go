package manager

import (
	"context"
	"errors"
	"strings"
	"time"

	"novadrop/internal/engine"
	"novadrop/internal/video"
)

const (
	videoContextTTL    = 10 * time.Minute
	videoPendingTTL    = 60 * time.Second
	videoDedupWindow   = 3 * time.Second
)

// VideoDetectedRequest is submitted by POST /api/v1/video/detected from the
// browser extension via nmhost. It returns immediately without running yt-dlp.
type VideoDetectedRequest struct {
	PageURL string            `json:"pageUrl"`
	Title   string            `json:"title,omitempty"`
	Headers map[string]string `json:"headers,omitempty"`
	Cookies string            `json:"cookies,omitempty"`
	Browser string            `json:"browser,omitempty"`
}

// VideoDetectedEvent is published over WebSocket as "video_detected" and
// returned by GET /api/v1/video/detected/{id}. It intentionally omits cookies.
type VideoDetectedEvent struct {
	RequestID string `json:"requestId"`
	PageURL   string `json:"pageUrl"`
	Title     string `json:"title,omitempty"`
	Browser   string `json:"browser,omitempty"`
}

// VideoDetectedResponse is returned immediately by POST /api/v1/video/detected.
type VideoDetectedResponse struct {
	OK           bool   `json:"ok"`
	RequestID    string `json:"requestId"`
	Deduplicated bool   `json:"deduplicated,omitempty"`
}

type storedVideoContext struct {
	event     VideoDetectedEvent
	headers   map[string]string
	cookies   string // memory-only, never persisted to disk or logged
	createdAt time.Time
	expiresAt time.Time
}

type queuedVideoDetection struct {
	event     VideoDetectedEvent
	expiresAt time.Time
}

// HandleVideoDetected stores browser headers/cookies strictly in memory (10 min
// TTL), deduplicates repeated clicks on the same pageUrl within 3 seconds,
// publishes "video_detected" to connected UI clients (or queues it for 60 s and
// launches novadrop_ui.exe --video <requestId>), and returns immediately.
func (m *Manager) HandleVideoDetected(req VideoDetectedRequest) (VideoDetectedResponse, error) {
	pageURL := strings.TrimSpace(req.PageURL)
	if pageURL == "" {
		return VideoDetectedResponse{}, errors.New("video detected: pageUrl is required")
	}
	if cleanURL, basicAuth, hadUserinfo, err := engine.ExtractAndStripURLUserinfo(pageURL); err == nil && cleanURL != "" {
		pageURL = cleanURL
		if hadUserinfo && basicAuth != "" {
			req.Headers = engine.MergeHeaders(map[string]string{"Authorization": basicAuth}, req.Headers)
		}
	}

	now := m.nowFunc()
	m.mu.Lock()
	m.pruneVideoStateLocked(now)

	// 3-second duplicate suppression for double-clicks on the same pageUrl.
	for id, existing := range m.videoContexts {
		if existing.event.PageURL == pageURL && now.Sub(existing.createdAt) < videoDedupWindow {
			m.mu.Unlock()
			return VideoDetectedResponse{
				OK:           true,
				RequestID:    id,
				Deduplicated: true,
			}, nil
		}
	}

	reqID := newID()
	storedHeaders := make(map[string]string, len(req.Headers))
	cookies := strings.TrimSpace(req.Cookies)
	for k, v := range req.Headers {
		k = strings.TrimSpace(k)
		if k == "" || v == "" {
			continue
		}
		if strings.EqualFold(k, "Cookie") {
			if cookies == "" {
				cookies = strings.TrimSpace(v)
			}
			continue
		}
		storedHeaders[k] = v
	}

	ev := VideoDetectedEvent{
		RequestID: reqID,
		PageURL:   pageURL,
		Title:     strings.TrimSpace(req.Title),
		Browser:   strings.TrimSpace(req.Browser),
	}

	m.videoContexts[reqID] = storedVideoContext{
		event:     ev,
		headers:   storedHeaders,
		cookies:   cookies,
		createdAt: now,
		expiresAt: now.Add(videoContextTTL),
	}

	hasUI := m.bus.SubscriberCount() > 0
	var videoLauncher func(string) error
	var fallbackLauncher func() error
	if !hasUI {
		m.pendingVideos = append(m.pendingVideos, queuedVideoDetection{
			event:     ev,
			expiresAt: now.Add(videoPendingTTL),
		})
		videoLauncher = m.videoUILauncher
		fallbackLauncher = m.uiLauncher
	}
	m.mu.Unlock()

	if hasUI {
		m.bus.Publish(Event{
			Type: EventVideoDetected,
			Data: ev,
		})
	} else if videoLauncher != nil {
		go func(id string) {
			if err := videoLauncher(id); err != nil {
				m.emitLog("warn", "", "", "failed to launch UI for video: "+err.Error(), false, 0)
			}
		}(reqID)
	} else if fallbackLauncher != nil {
		go func() {
			if err := fallbackLauncher(); err != nil {
				m.emitLog("warn", "", "", "failed to launch UI for video: "+err.Error(), false, 0)
			}
		}()
	}

	return VideoDetectedResponse{
		OK:        true,
		RequestID: reqID,
	}, nil
}

// GetVideoDetected returns the non-sensitive metadata (requestId, pageUrl,
// title, browser) for a stored video detection request.
func (m *Manager) GetVideoDetected(requestID string) (VideoDetectedEvent, bool) {
	requestID = strings.TrimSpace(requestID)
	if requestID == "" {
		return VideoDetectedEvent{}, false
	}
	now := m.nowFunc()
	m.mu.Lock()
	defer m.mu.Unlock()
	m.pruneVideoStateLocked(now)
	ctxEntry, ok := m.videoContexts[requestID]
	if !ok {
		return VideoDetectedEvent{}, false
	}
	return ctxEntry.event, true
}

// DrainPendingVideoDetections returns and clears unexpired video detections
// queued while no UI WebSocket client was connected.
func (m *Manager) DrainPendingVideoDetections() []VideoDetectedEvent {
	now := m.nowFunc()
	m.mu.Lock()
	defer m.mu.Unlock()
	m.pruneVideoStateLocked(now)
	if len(m.pendingVideos) == 0 {
		return nil
	}
	out := make([]VideoDetectedEvent, len(m.pendingVideos))
	for i, item := range m.pendingVideos {
		out[i] = item.event
	}
	m.pendingVideos = nil
	return out
}

func (m *Manager) resolveVideoRequestHeaders(
	requestID string,
	pageURL string,
	headers map[string]string,
) (string, map[string]string) {
	outHeaders := make(map[string]string, len(headers)+3)
	for k, v := range headers {
		if strings.TrimSpace(k) != "" && v != "" {
			outHeaders[k] = v
		}
	}

	requestID = strings.TrimSpace(requestID)
	if requestID == "" {
		return strings.TrimSpace(pageURL), outHeaders
	}

	now := m.nowFunc()
	m.mu.Lock()
	m.pruneVideoStateLocked(now)
	stored, ok := m.videoContexts[requestID]
	m.mu.Unlock()

	if !ok {
		return strings.TrimSpace(pageURL), outHeaders
	}

	if strings.TrimSpace(pageURL) == "" {
		pageURL = stored.event.PageURL
	}
	for k, v := range stored.headers {
		if headerLookup(outHeaders, k) == "" {
			outHeaders[k] = v
		}
	}
	if stored.cookies != "" && headerLookup(outHeaders, "Cookie") == "" {
		outHeaders["Cookie"] = stored.cookies
	}
	return strings.TrimSpace(pageURL), outHeaders
}

// AnalyzeVideoWithRequestID runs yt-dlp analysis using optional in-memory
// headers/cookies associated with requestID (stored by /video/detected).
func (m *Manager) AnalyzeVideoWithRequestID(
	ctx context.Context,
	requestID string,
	pageURL string,
	headers map[string]string,
	notifyUI bool,
) (*video.AnalyzeResult, error) {
	resolvedURL, mergedHeaders := m.resolveVideoRequestHeaders(requestID, pageURL, headers)
	return m.AnalyzeVideo(ctx, resolvedURL, mergedHeaders, notifyUI)
}

func (m *Manager) pruneVideoStateLocked(now time.Time) {
	for id, item := range m.videoContexts {
		if !now.Before(item.expiresAt) {
			delete(m.videoContexts, id)
		}
	}
	if len(m.pendingVideos) > 0 {
		kept := m.pendingVideos[:0]
		for _, item := range m.pendingVideos {
			if now.Before(item.expiresAt) {
				kept = append(kept, item)
			}
		}
		m.pendingVideos = kept
	}
}

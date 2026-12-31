// Package engine implements NovaDrop's multi-segment HTTP download engine,
// including remote probing, bandwidth limiting, crash-safe sidecar persistence,
// adaptive per-host connection limits, and dynamic segment splitting.
package engine

import "sync"

// SegmentState describes the lifecycle state of a single download segment.
type SegmentState string

const (
	// SegmentPending indicates the segment is queued for a worker.
	SegmentPending SegmentState = "pending"
	// SegmentRunning indicates a worker is actively downloading the segment.
	SegmentRunning SegmentState = "running"
	// SegmentDone indicates all assigned bytes have been written to disk.
	SegmentDone SegmentState = "done"
	// SegmentFailed indicates the segment exhausted its retry budget.
	SegmentFailed SegmentState = "failed"
)

// Download lifecycle status constants shared across state persistence and events.
const (
	StatusQueued      = "queued"
	StatusDownloading = "downloading"
	StatusPausing     = "pausing"
	StatusPaused      = "paused"
	StatusCancelling  = "cancelling"
	StatusCancelled   = "cancelled"
	StatusCanceled    = StatusCancelled // alias for compatibility
	StatusError       = "error"
	StatusCompleted   = "completed"
)

// Segment describes an inclusive byte range [Start, End] within a download.
// When TotalSize is unknown, End is -1 and the segment streams until EOF.
// All accesses to Segment fields must occur under the owning Downloader mutex.
type Segment struct {
	ID         int          `json:"id"`
	Start      int64        `json:"start"`
	End        int64        `json:"end"`
	Downloaded int64        `json:"downloaded"`
	State      SegmentState `json:"state"`
}

// Length returns the total byte span assigned to the segment, or -1 if open-ended.
func (s Segment) Length() int64 {
	if s.End < 0 {
		return -1
	}
	if s.End < s.Start {
		return 0
	}
	return s.End - s.Start + 1
}

// Remaining returns the undownloaded bytes left in the segment, or -1 if open-ended.
func (s Segment) Remaining() int64 {
	if s.End < 0 {
		return -1
	}
	rem := (s.End - s.Start + 1) - s.Downloaded
	if rem < 0 {
		return 0
	}
	return rem
}

// WriteOffset returns the file byte offset for the next write in this segment.
func (s Segment) WriteOffset() int64 {
	return s.Start + s.Downloaded
}

// DownloadState holds the serializable state of a download persisted to its
// .novadrop sidecar file. While active, access must be synchronized by the
// Downloader mutex. Sensitive headers are never persisted here; only their
// secret store reference ID is stored.
type DownloadState struct {
	ID              string            `json:"id"`
	URL             string            `json:"url"`
	FinalURL        string            `json:"finalUrl"`
	FilePath        string            `json:"filePath"`
	TotalSize       int64             `json:"totalSize"`
	AcceptRanges    bool              `json:"acceptRanges"`
	ETag            string            `json:"etag,omitempty"`
	LastModified    string            `json:"lastModified,omitempty"`
	Headers         map[string]string `json:"headers,omitempty"`
	HeadersSecretID string            `json:"headersSecretId,omitempty"`
	Segments        []Segment         `json:"segments"`
	MaxConns        int               `json:"maxConns"`
	Status          string            `json:"status"`
}

// Clone returns a deep copy of DownloadState safe to inspect without holding a lock.
func (ds *DownloadState) Clone() DownloadState {
	cp := *ds
	if ds.Headers != nil {
		cp.Headers = make(map[string]string, len(ds.Headers))
		for k, v := range ds.Headers {
			cp.Headers[k] = v
		}
	}
	if ds.Segments != nil {
		cp.Segments = make([]Segment, len(ds.Segments))
		copy(cp.Segments, ds.Segments)
	}
	return cp
}

// HostLimitStore persists learned per-host maximum connection counts.
type HostLimitStore interface {
	// GetHostLimit retrieves the learned connection limit for host, if present.
	GetHostLimit(host string) (int, bool)
	// SetHostLimit records a learned connection limit for host.
	SetHostLimit(host string, limit int)
}

// MemoryHostLimitStore is a thread-safe in-memory HostLimitStore.
type MemoryHostLimitStore struct {
	mu     sync.RWMutex
	limits map[string]int
}

// NewMemoryHostLimitStore constructs an empty MemoryHostLimitStore.
func NewMemoryHostLimitStore() *MemoryHostLimitStore {
	return &MemoryHostLimitStore{
		limits: make(map[string]int),
	}
}

// GetHostLimit returns the remembered connection limit for host.
func (m *MemoryHostLimitStore) GetHostLimit(host string) (int, bool) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	v, ok := m.limits[host]
	return v, ok
}

// SetHostLimit stores a connection limit (minimum 1) for host.
func (m *MemoryHostLimitStore) SetHostLimit(host string, limit int) {
	if host == "" {
		return
	}
	if limit < 1 {
		limit = 1
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.limits[host] = limit
}

var defaultHostLimits = NewMemoryHostLimitStore()

// DefaultHostLimitStore returns the default process-wide in-memory HostLimitStore.
func DefaultHostLimitStore() HostLimitStore {
	return defaultHostLimits
}

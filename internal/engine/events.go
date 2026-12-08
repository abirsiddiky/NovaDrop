package engine

import (
	"sort"
	"time"
)

const (
	progressEmitInterval         = 500 * time.Millisecond
	progressEmitIntervalInactive = 2 * time.Second
	speedRollingWindow           = 3 * time.Second
	maxProgressSegments          = 64
)

// SegmentInfo represents a read-only segment snapshot emitted in ProgressEvent.
type SegmentInfo struct {
	Start      int64        `json:"start"`
	End        int64        `json:"end"`
	Downloaded int64        `json:"downloaded"`
	State      SegmentState `json:"state"`
}

// ProgressEvent summarizes live transfer progress, rolling 3-second speed, ETA,
// active worker count, and per-segment progress.
type ProgressEvent struct {
	ID          string        `json:"id"`
	Status      string        `json:"status"`
	TotalSize   int64         `json:"totalSize"`
	Downloaded  int64         `json:"downloaded"`
	SpeedBps    int64         `json:"speedBps"`
	ETASeconds  int64         `json:"etaSeconds"` // -1 when unknown
	Segments    []SegmentInfo `json:"segments"`
	ActiveConns int           `json:"activeConns"`
	Error       string        `json:"error,omitempty"`
	Peers       int           `json:"peers,omitempty"`
	Seeds       int           `json:"seeds,omitempty"`
	Ratio       float64       `json:"ratio,omitempty"`
	UploadBps   int64         `json:"uploadBps,omitempty"`
	Stage       string        `json:"stage,omitempty"`
	DiskStalled bool          `json:"diskStalled,omitempty"`
}

// MergeAndCapSegments merges adjacent completed segments and caps the output at
// maxSegments (64 by default) so ProgressEvent payloads remain compact (< 8 KB).
func MergeAndCapSegments(in []Segment, maxSegments int) []SegmentInfo {
	if len(in) == 0 {
		return nil
	}
	if maxSegments <= 0 {
		maxSegments = maxProgressSegments
	}

	sorted := make([]SegmentInfo, len(in))
	for i, s := range in {
		sorted[i] = SegmentInfo{
			Start:      s.Start,
			End:        s.End,
			Downloaded: s.Downloaded,
			State:      s.State,
		}
	}
	sort.Slice(sorted, func(i, j int) bool {
		return sorted[i].Start < sorted[j].Start
	})

	// 1. Merge adjacent finished segments.
	merged := make([]SegmentInfo, 0, len(sorted))
	for _, seg := range sorted {
		if len(merged) > 0 {
			last := &merged[len(merged)-1]
			if last.State == SegmentDone && seg.State == SegmentDone && last.End >= 0 && seg.End >= 0 && seg.Start <= last.End+1 {
				if seg.End > last.End {
					last.End = seg.End
				}
				last.Downloaded = last.End - last.Start + 1
				continue
			}
		}
		merged = append(merged, seg)
	}

	if len(merged) <= maxSegments {
		return merged
	}

	// 2. Cap to maxSegments by grouping contiguous ranges into buckets.
	out := make([]SegmentInfo, 0, maxSegments)
	n := len(merged)
	for b := 0; b < maxSegments; b++ {
		from := (b * n) / maxSegments
		to := ((b + 1) * n) / maxSegments
		if from >= to {
			continue
		}
		first := merged[from]
		last := merged[to-1]
		var downloaded int64
		allDone := true
		anyRunning := false
		anyFailed := false
		for i := from; i < to; i++ {
			downloaded += merged[i].Downloaded
			switch merged[i].State {
			case SegmentDone:
			case SegmentRunning:
				allDone = false
				anyRunning = true
			case SegmentFailed:
				allDone = false
				anyFailed = true
			default:
				allDone = false
			}
		}
		st := SegmentPending
		if allDone {
			st = SegmentDone
		} else if anyRunning {
			st = SegmentRunning
		} else if anyFailed {
			st = SegmentFailed
		}
		out = append(out, SegmentInfo{
			Start:      first.Start,
			End:        last.End,
			Downloaded: downloaded,
			State:      st,
		})
	}
	return out
}

type speedSample struct {
	at    time.Time
	bytes int64
}

// speedTracker maintains a rolling 3-second average byte transfer rate.
// Access must be guarded by the owning Downloader mutex.
type speedTracker struct {
	startedAt time.Time
	samples   []speedSample
}

func newSpeedTracker(now time.Time) *speedTracker {
	return &speedTracker{
		startedAt: now,
		samples:   make([]speedSample, 0, 64),
	}
}

func (st *speedTracker) reset(now time.Time) {
	st.startedAt = now
	st.samples = st.samples[:0]
}

func (st *speedTracker) add(n int64, now time.Time) {
	if n <= 0 {
		return
	}
	st.samples = append(st.samples, speedSample{at: now, bytes: n})
	st.prune(now)
}

func (st *speedTracker) prune(now time.Time) {
	cutoff := now.Add(-speedRollingWindow)
	idx := 0
	for idx < len(st.samples) && st.samples[idx].at.Before(cutoff) {
		idx++
	}
	if idx > 0 {
		copy(st.samples, st.samples[idx:])
		st.samples = st.samples[:len(st.samples)-idx]
	}
}

func (st *speedTracker) speedBps(now time.Time) int64 {
	st.prune(now)
	if len(st.samples) == 0 {
		return 0
	}
	var total int64
	for _, s := range st.samples {
		total += s.bytes
	}
	elapsed := now.Sub(st.startedAt)
	if elapsed > speedRollingWindow {
		elapsed = speedRollingWindow
	}
	if elapsed < 100*time.Millisecond {
		elapsed = 100 * time.Millisecond
	}
	return int64(float64(total) / elapsed.Seconds())
}

func emitNonBlocking(ch chan ProgressEvent, ev ProgressEvent, replaceOldest bool) {
	if ch == nil {
		return
	}
	select {
	case ch <- ev:
		return
	default:
	}
	if replaceOldest {
		select {
		case <-ch:
		default:
		}
		select {
		case ch <- ev:
		default:
		}
	}
}

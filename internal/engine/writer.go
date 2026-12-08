package engine

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"sync"
	"sync/atomic"
	"time"

	"novadrop/internal/devdiag"
)

const (
	// WriteBufferSize is the size of each pooled read/write buffer (1 MiB).
	WriteBufferSize = 1024 * 1024

	// DefaultGlobalWriteBudgetBuffers caps buffers in flight across ALL
	// concurrent downloads at 64 × 1 MiB = 64 MiB.
	DefaultGlobalWriteBudgetBuffers = 64

	// DefaultPerDownloadQueueBuffers bounds chunks queued for one download.
	DefaultPerDownloadQueueBuffers = 16

	// MaxCoalescedWriteBytes caps adjacent-chunk coalescing per WriteAt call.
	MaxCoalescedWriteBytes = 4 * 1024 * 1024

	// MaxConcurrentWritersPerVolume limits simultaneous disk writers on one
	// physical volume so many downloads cannot thrash a slow drive.
	MaxConcurrentWritersPerVolume = 2

	// WriterStallThreshold is the write duration after which NovaDrop logs a
	// warning and surfaces "Disk is slow, waiting..." to the UI.
	WriterStallThreshold = 5 * time.Second
)

var errWriterAborted = errors.New("disk writer aborted")

// PartWriteTarget is the minimal interface implemented by *os.File and by fake
// writers in unit tests (e.g., 60-second blocking writer, ERROR_DISK_FULL writer).
type PartWriteTarget interface {
	WriteAt(p []byte, off int64) (int, error)
	Close() error
}

// WriteMemoryBudget enforces a global byte cap on in-flight pooled 1 MiB write
// buffers across all downloads. When full, Acquire blocks network workers,
// providing natural TCP backpressure.
type WriteMemoryBudget struct {
	sem     chan struct{}
	bufSize int
	pool    sync.Pool
}

// NewWriteMemoryBudget creates a pooled buffer budget of maxBuffers × bufSize.
func NewWriteMemoryBudget(maxBuffers, bufSize int) *WriteMemoryBudget {
	if maxBuffers < 1 {
		maxBuffers = DefaultGlobalWriteBudgetBuffers
	}
	if bufSize < 4096 {
		bufSize = WriteBufferSize
	}
	b := &WriteMemoryBudget{
		sem:     make(chan struct{}, maxBuffers),
		bufSize: bufSize,
	}
	b.pool.New = func() any {
		return make([]byte, bufSize)
	}
	return b
}

// Acquire obtains a pooled buffer from the global memory budget, blocking until
// one is available or ctx is cancelled.
func (b *WriteMemoryBudget) Acquire(ctx context.Context) ([]byte, error) {
	select {
	case b.sem <- struct{}{}:
		raw := b.pool.Get().([]byte)
		if cap(raw) < b.bufSize {
			raw = make([]byte, b.bufSize)
		}
		return raw[:b.bufSize], nil
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}

// Release returns a previously acquired buffer to the pool and global budget.
func (b *WriteMemoryBudget) Release(buf []byte) {
	if buf != nil && cap(buf) >= b.bufSize {
		b.pool.Put(buf[:b.bufSize])
	}
	select {
	case <-b.sem:
	default:
	}
}

// InFlightBuffers returns the current number of acquired buffers across all
// downloads.
func (b *WriteMemoryBudget) InFlightBuffers() int {
	return len(b.sem)
}

// InFlightBytes returns the current in-flight memory budget usage in bytes.
func (b *WriteMemoryBudget) InFlightBytes() int64 {
	return int64(len(b.sem)) * int64(b.bufSize)
}

// CapacityBuffers returns the maximum number of buffers permitted in flight.
func (b *WriteMemoryBudget) CapacityBuffers() int {
	return cap(b.sem)
}

var defaultWriteBudget = NewWriteMemoryBudget(DefaultGlobalWriteBudgetBuffers, WriteBufferSize)

// GlobalWriteBudget returns the process-wide 64 MiB write buffer budget.
func GlobalWriteBudget() *WriteMemoryBudget {
	return defaultWriteBudget
}

// VolumeWriterLimiter limits concurrent WriteAt execution per target volume.
type VolumeWriterLimiter struct {
	mu        sync.Mutex
	maxPerVol int
	sems      map[string]chan struct{}
}

// NewVolumeWriterLimiter creates a per-volume concurrency semaphore.
func NewVolumeWriterLimiter(maxPerVol int) *VolumeWriterLimiter {
	if maxPerVol < 1 {
		maxPerVol = MaxConcurrentWritersPerVolume
	}
	return &VolumeWriterLimiter{
		maxPerVol: maxPerVol,
		sems:      make(map[string]chan struct{}),
	}
}

func (l *VolumeWriterLimiter) semFor(volKey string) chan struct{} {
	if volKey == "" {
		volKey = "DEFAULT"
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	ch, ok := l.sems[volKey]
	if !ok {
		ch = make(chan struct{}, l.maxPerVol)
		l.sems[volKey] = ch
	}
	return ch
}

// Acquire acquires a volume writer slot, returning a release function.
func (l *VolumeWriterLimiter) Acquire(ctx context.Context, volKey string) (func(), error) {
	ch := l.semFor(volKey)
	select {
	case ch <- struct{}{}:
		var once sync.Once
		return func() {
			once.Do(func() { <-ch })
		}, nil
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}

var defaultVolumeLimiter = NewVolumeWriterLimiter(MaxConcurrentWritersPerVolume)

type writeChunk struct {
	segIdx  int
	offset  int64
	length  int
	poolBuf []byte
}

type writeBatchItem struct {
	segIdx int
	length int
}

type diskWriterConfig struct {
	downloadID    string
	volumeKey     string
	target        PartWriteTarget
	budget        *WriteMemoryBudget
	volumeLimiter *VolumeWriterLimiter
	queueCap      int
	stallAfter    time.Duration
	onCommitted   func(segIdx int, written int64)
	onError       func(err error, fatal bool)
	onStall       func(stalled bool, offset int64)
	logf          func(format string, args ...any)
}

// diskWriter decouples network workers from disk WriteAt calls. Workers push
// pooled 1 MiB buffers into a bounded queue; a single writer goroutine
// coalesces adjacent chunks of the same segment and performs WriteAt under the
// per-volume semaphore without holding any Downloader mutex.
type diskWriter struct {
	cfg diskWriterConfig

	qMu       sync.Mutex
	queue     []writeChunk
	closed    bool
	aborted   bool
	hasData   chan struct{}
	hasSpace  chan struct{}
	abortCh   chan struct{}
	abortOnce sync.Once

	doneCh      chan struct{}
	closeMu     sync.Mutex
	onClosedFns []func()
	closeDone   bool
	clearSparse atomic.Bool
	writeErrMu  sync.Mutex
	writeErr    error

	inWriteStartNs atomic.Int64
	inWriteOffset  atomic.Int64
	stalled        atomic.Bool
}

func newDiskWriter(cfg diskWriterConfig) *diskWriter {
	if cfg.budget == nil {
		cfg.budget = defaultWriteBudget
	}
	if cfg.volumeLimiter == nil {
		cfg.volumeLimiter = defaultVolumeLimiter
	}
	if cfg.queueCap < 1 {
		cfg.queueCap = DefaultPerDownloadQueueBuffers
	}
	if cfg.stallAfter <= 0 {
		cfg.stallAfter = WriterStallThreshold
	}
	w := &diskWriter{
		cfg:      cfg,
		queue:    make([]writeChunk, 0, cfg.queueCap),
		hasData:  make(chan struct{}, 1),
		hasSpace: make(chan struct{}, 1),
		abortCh:  make(chan struct{}),
		doneCh:   make(chan struct{}),
	}
	go w.run()
	go w.watchStall()
	return w
}

// Enqueue hands ownership of poolBuf (containing length bytes for segIdx at
// offset) to the diskWriter. If the download is aborted or ctx cancels before
// enqueuing, Enqueue releases poolBuf back to the global budget and returns an
// error.
func (w *diskWriter) Enqueue(ctx context.Context, segIdx int, offset int64, length int, poolBuf []byte) error {
	if length <= 0 {
		w.cfg.budget.Release(poolBuf)
		return nil
	}
	for {
		w.qMu.Lock()
		if w.aborted || w.closed {
			w.qMu.Unlock()
			w.cfg.budget.Release(poolBuf)
			return errWriterAborted
		}
		if len(w.queue) < w.cfg.queueCap {
			w.queue = append(w.queue, writeChunk{
				segIdx:  segIdx,
				offset:  offset,
				length:  length,
				poolBuf: poolBuf,
			})
			w.qMu.Unlock()
			select {
			case w.hasData <- struct{}{}:
			default:
			}
			return nil
		}
		w.qMu.Unlock()

		select {
		case <-w.abortCh:
			w.cfg.budget.Release(poolBuf)
			return errWriterAborted
		case <-ctx.Done():
			w.cfg.budget.Release(poolBuf)
			return ctx.Err()
		case <-w.hasSpace:
		}
	}
}

// Abort immediately discards all queued buffers (returning them to the global
// 64 MiB memory budget) and wakes any blocked Enqueue callers, even if the
// writer goroutine is currently blocked inside a kernel WriteAt call.
func (w *diskWriter) Abort() {
	var discarded []writeChunk
	w.qMu.Lock()
	w.aborted = true
	w.closed = true
	if len(w.queue) > 0 {
		discarded = w.queue
		w.queue = nil
	}
	w.qMu.Unlock()

	w.abortOnce.Do(func() {
		close(w.abortCh)
	})
	select {
	case w.hasData <- struct{}{}:
	default:
	}
	for _, c := range discarded {
		w.cfg.budget.Release(c.poolBuf)
	}
}

// AbortAndCloseAsync aborts queued writes immediately and registers onClosed to
// run as soon as the writer goroutine finishes any in-flight WriteAt and closes
// the file handle. Never blocks on disk I/O.
func (w *diskWriter) AbortAndCloseAsync(onClosed func()) {
	w.Abort()
	if onClosed == nil {
		return
	}
	w.closeMu.Lock()
	if w.closeDone {
		w.closeMu.Unlock()
		go onClosed()
		return
	}
	w.onClosedFns = append(w.onClosedFns, onClosed)
	w.closeMu.Unlock()
}

// FlushAndClose waits for all queued chunks to finish writing to disk,
// optionally clears the NTFS sparse flag before closing, and closes the target.
// If Abort() is called while waiting (e.g. user cancels/pauses during a
// stalled final WriteAt), FlushAndClose returns errWriterAborted immediately.
func (w *diskWriter) FlushAndClose(clearSparseOnDone bool) error {
	if clearSparseOnDone {
		w.clearSparse.Store(true)
	}
	w.qMu.Lock()
	w.closed = true
	w.qMu.Unlock()
	select {
	case w.hasData <- struct{}{}:
	default:
	}
	select {
	case <-w.doneCh:
		w.writeErrMu.Lock()
		err := w.writeErr
		w.writeErrMu.Unlock()
		return err
	case <-w.abortCh:
		w.writeErrMu.Lock()
		err := w.writeErr
		w.writeErrMu.Unlock()
		if err != nil {
			return err
		}
		return errWriterAborted
	}
}

// WaitClosed blocks until the writer goroutine has exited and closed the handle.
func (w *diskWriter) WaitClosed() {
	<-w.doneCh
}

// IsStalled reports whether the writer has been stuck in a single WriteAt call
// longer than WriterStallThreshold.
func (w *diskWriter) IsStalled() (bool, int64) {
	if !w.stalled.Load() {
		return false, 0
	}
	return true, w.inWriteOffset.Load()
}

func (w *diskWriter) watchStall() {
	checkEvery := w.cfg.stallAfter / 5
	if checkEvery < 50*time.Millisecond {
		checkEvery = 50 * time.Millisecond
	}
	if checkEvery > time.Second {
		checkEvery = time.Second
	}
	ticker := time.NewTicker(checkEvery)
	defer ticker.Stop()

	var loggedStartNs int64
	for {
		select {
		case <-w.doneCh:
			if w.stalled.Swap(false) && w.cfg.onStall != nil {
				w.cfg.onStall(false, 0)
			}
			return
		case <-ticker.C:
			startNs := w.inWriteStartNs.Load()
			if startNs == 0 {
				if w.stalled.Swap(false) && w.cfg.onStall != nil {
					w.cfg.onStall(false, 0)
				}
				continue
			}
			if time.Since(time.Unix(0, startNs)) >= w.cfg.stallAfter {
				off := w.inWriteOffset.Load()
				if loggedStartNs != startNs {
					loggedStartNs = startNs
					msg := fmt.Sprintf("writer stalled in disk I/O, offset %d", off)
					if w.cfg.logf != nil {
						w.cfg.logf("%s", msg)
					} else {
						log.Printf("novadrop: %s", msg)
					}
				}
				if !w.stalled.Swap(true) && w.cfg.onStall != nil {
					w.cfg.onStall(true, off)
				}
			}
		}
	}
}

func (w *diskWriter) run() {
	defer func() {
		// Clear sparse attribute on normal completion if requested.
		if w.clearSparse.Load() {
			if osFile, ok := w.cfg.target.(*os.File); ok {
				_ = ClearFileSparse(osFile)
			}
		}
		if w.cfg.target != nil {
			_ = w.cfg.target.Close()
		}

		// Discard any leftover queued chunks (e.g. if aborted right before exit).
		w.qMu.Lock()
		left := w.queue
		w.queue = nil
		w.qMu.Unlock()
		for _, c := range left {
			w.cfg.budget.Release(c.poolBuf)
		}

		close(w.doneCh)

		w.closeMu.Lock()
		w.closeDone = true
		cbs := w.onClosedFns
		w.onClosedFns = nil
		w.closeMu.Unlock()
		for _, fn := range cbs {
			fn()
		}
	}()

	var coalesceBuf []byte

	for {
		batch, done := w.dequeueCoalescedBatch()
		if done {
			return
		}
		if len(batch) == 0 {
			continue
		}

		first := batch[0]
		var (
			payload    []byte
			totalBytes int
			items      = make([]writeBatchItem, 0, len(batch))
		)

		if len(batch) == 1 {
			payload = first.poolBuf[:first.length]
			totalBytes = first.length
			items = append(items, writeBatchItem{segIdx: first.segIdx, length: first.length})
		} else {
			for _, c := range batch {
				totalBytes += c.length
				items = append(items, writeBatchItem{segIdx: c.segIdx, length: c.length})
			}
			if cap(coalesceBuf) < totalBytes {
				coalesceBuf = make([]byte, totalBytes)
			}
			payload = coalesceBuf[:totalBytes]
			pos := 0
			for _, c := range batch {
				copy(payload[pos:], c.poolBuf[:c.length])
				pos += c.length
				w.cfg.budget.Release(c.poolBuf)
			}
			// Mark batch poolBufs already released.
			batch = nil
		}

		// Acquire per-volume writer slot (max 2 concurrent writers per volume).
		volCtx, volCancel := context.WithCancel(context.Background())
		stopVolWait := make(chan struct{})
		go func() {
			select {
			case <-w.abortCh:
				volCancel()
			case <-stopVolWait:
			}
		}()
		releaseVol, acqErr := w.cfg.volumeLimiter.Acquire(volCtx, w.cfg.volumeKey)
		close(stopVolWait)
		volCancel()

		if acqErr != nil {
			for _, c := range batch {
				w.cfg.budget.Release(c.poolBuf)
			}
			return
		}

		// Perform WriteAt without holding ANY mutex.
		w.inWriteOffset.Store(first.offset)
		w.inWriteStartNs.Store(time.Now().UnixNano())
		writeStart := time.Now()
		_, err := w.cfg.target.WriteAt(payload, first.offset)
		writeDur := time.Since(writeStart)
		w.inWriteStartNs.Store(0)
		releaseVol()

		devdiag.RecordWrite(w.cfg.downloadID, first.offset, int64(totalBytes), writeDur)

		// Release single-chunk buffer right after WriteAt.
		for _, c := range batch {
			w.cfg.budget.Release(c.poolBuf)
		}

		if err != nil {
			isFatal := IsDiskFullError(err)
			if isFatal {
				err = fmt.Errorf("%w: %v", ErrDiskFull, err)
			}
			w.writeErrMu.Lock()
			if w.writeErr == nil {
				w.writeErr = err
			}
			w.writeErrMu.Unlock()

			if w.cfg.onError != nil {
				w.cfg.onError(err, isFatal)
			}
			w.Abort()
			return
		}

		if w.cfg.onCommitted != nil {
			for _, it := range items {
				w.cfg.onCommitted(it.segIdx, int64(it.length))
			}
		}
	}
}

func (w *diskWriter) dequeueCoalescedBatch() ([]writeChunk, bool) {
	for {
		w.qMu.Lock()
		if w.aborted {
			w.qMu.Unlock()
			return nil, true
		}
		if len(w.queue) > 0 {
			first := w.queue[0]
			batch := []writeChunk{first}
			expectedOff := first.offset + int64(first.length)
			totalBytes := first.length
			consumed := 1

			// Coalesce contiguous chunks belonging to the same segment.
			for consumed < len(w.queue) {
				next := w.queue[consumed]
				if next.segIdx != first.segIdx || next.offset != expectedOff {
					break
				}
				if totalBytes+next.length > MaxCoalescedWriteBytes {
					break
				}
				batch = append(batch, next)
				expectedOff += int64(next.length)
				totalBytes += next.length
				consumed++
			}

			rem := copy(w.queue, w.queue[consumed:])
			for i := rem; i < len(w.queue); i++ {
				w.queue[i] = writeChunk{}
			}
			w.queue = w.queue[:rem]
			w.qMu.Unlock()

			select {
			case w.hasSpace <- struct{}{}:
			default:
			}
			return batch, false
		}
		if w.closed {
			w.qMu.Unlock()
			return nil, true
		}
		w.qMu.Unlock()

		select {
		case <-w.abortCh:
			return nil, true
		case <-w.hasData:
		}
	}
}

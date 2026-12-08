package engine

import (
	"context"
	"sync"

	"golang.org/x/time/rate"
)

// MinLimiterBurst is the minimum token-bucket burst size (256 KiB) so full
// 256 KiB read buffers always fit within a single WaitN call.
const MinLimiterBurst = 256 * 1024

const maxLimiterBurst = 4 * 1024 * 1024

type rateController struct {
	mu          sync.RWMutex
	bytesPerSec int64
	limiter     *rate.Limiter
}

func newRateController(bytesPerSec int64) *rateController {
	rc := &rateController{
		limiter: rate.NewLimiter(rate.Inf, MinLimiterBurst),
	}
	rc.setLimit(bytesPerSec)
	return rc
}

func calcBurst(bytesPerSec int64) int {
	if bytesPerSec <= MinLimiterBurst {
		return MinLimiterBurst
	}
	if bytesPerSec > maxLimiterBurst {
		return maxLimiterBurst
	}
	return int(bytesPerSec)
}

func (rc *rateController) setLimit(bytesPerSec int64) {
	rc.mu.Lock()
	defer rc.mu.Unlock()
	if bytesPerSec <= 0 {
		rc.bytesPerSec = 0
		rc.limiter.SetBurst(MinLimiterBurst)
		rc.limiter.SetLimit(rate.Inf)
		return
	}
	rc.bytesPerSec = bytesPerSec
	rc.limiter.SetBurst(calcBurst(bytesPerSec))
	rc.limiter.SetLimit(rate.Limit(bytesPerSec))
}

func (rc *rateController) getLimit() int64 {
	rc.mu.RLock()
	defer rc.mu.RUnlock()
	return rc.bytesPerSec
}

func (rc *rateController) waitN(ctx context.Context, n int) error {
	if n <= 0 {
		return nil
	}
	rc.mu.RLock()
	lim := rc.limiter
	bps := rc.bytesPerSec
	rc.mu.RUnlock()

	if bps <= 0 {
		return ctx.Err()
	}

	remaining := n
	for remaining > 0 {
		burst := lim.Burst()
		if burst < MinLimiterBurst {
			burst = MinLimiterBurst
		}
		chunk := remaining
		if chunk > burst {
			chunk = burst
		}
		if err := lim.WaitN(ctx, chunk); err != nil {
			return err
		}
		remaining -= chunk
	}
	return nil
}

var globalRate = newRateController(0)

// SetGlobalLimit updates the process-wide download bandwidth cap in bytes per
// second. Passing 0 or a negative value sets the limit to unlimited (rate.Inf).
func SetGlobalLimit(bytesPerSec int64) {
	globalRate.setLimit(bytesPerSec)
}

// GetGlobalLimit returns the current global bandwidth cap in bytes per second,
// or 0 if unlimited.
func GetGlobalLimit() int64 {
	return globalRate.getLimit()
}

// BandwidthLimiter enforces both the global bandwidth cap and an optional
// per-download bandwidth cap.
type BandwidthLimiter struct {
	local *rateController
}

// NewBandwidthLimiter creates a BandwidthLimiter with an initial per-download
// cap in bytes per second (<= 0 means unlimited).
func NewBandwidthLimiter(bytesPerSec int64) *BandwidthLimiter {
	return &BandwidthLimiter{
		local: newRateController(bytesPerSec),
	}
}

// SetLimit changes the per-download bandwidth cap while running (<= 0 means
// unlimited).
func (b *BandwidthLimiter) SetLimit(bytesPerSec int64) {
	b.local.setLimit(bytesPerSec)
}

// Limit returns the current per-download bandwidth cap in bytes per second, or
// 0 if unlimited.
func (b *BandwidthLimiter) Limit() int64 {
	return b.local.getLimit()
}

// WaitN blocks until both the global limiter and the per-download limiter allow
// n bytes to proceed, or ctx is cancelled.
func (b *BandwidthLimiter) WaitN(ctx context.Context, n int) error {
	if err := globalRate.waitN(ctx, n); err != nil {
		return err
	}
	return b.local.waitN(ctx, n)
}

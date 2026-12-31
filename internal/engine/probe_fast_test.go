package engine

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"
)

func TestProbe_ConcurrentHEADAndRangedGET(t *testing.T) {
	t.Run("ranged GET wins when HEAD stalls and cancels HEAD", func(t *testing.T) {
		var headStarted, headCanceled atomic.Bool
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Method == http.MethodHead {
				headStarted.Store(true)
				select {
				case <-r.Context().Done():
					headCanceled.Store(true)
				case <-time.After(3 * time.Second):
				}
				return
			}
			if r.Method == http.MethodGet && r.Header.Get("Range") == "bytes=0-0" {
				w.Header().Set("Content-Range", "bytes 0-0/54321")
				w.Header().Set("Content-Length", "1")
				w.Header().Set("Content-Type", "application/octet-stream")
				w.WriteHeader(http.StatusPartialContent)
				_, _ = w.Write([]byte{'X'})
				return
			}
			w.WriteHeader(http.StatusBadRequest)
		}))
		defer srv.Close()

		start := time.Now()
		res, err := Probe(context.Background(), srv.Client(), srv.URL+"/fast-get.bin", nil)
		elapsed := time.Since(start)
		if err != nil {
			t.Fatalf("Probe failed: %v", err)
		}
		if elapsed > 1*time.Second {
			t.Fatalf("Probe took %v, expected < 1s (ranged GET should beat stalled HEAD)", elapsed)
		}
		if res.Method != "GET" {
			t.Errorf("Method = %q, want GET", res.Method)
		}
		if res.TotalSize != 54321 || !res.AcceptRanges {
			t.Errorf("unexpected ProbeResult: %+v", res)
		}
		// Give the cancelled HEAD request handler a brief moment to observe cancellation.
		deadline := time.Now().Add(2 * time.Second)
		for headStarted.Load() && !headCanceled.Load() && time.Now().Before(deadline) {
			time.Sleep(10 * time.Millisecond)
		}
		if headStarted.Load() && !headCanceled.Load() {
			t.Errorf("expected stalled HEAD request to be cancelled once ranged GET succeeded")
		}
	})

	t.Run("HEAD wins when ranged GET stalls and cancels GET", func(t *testing.T) {
		var getStarted, getCanceled atomic.Bool
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Method == http.MethodHead {
				w.Header().Set("Accept-Ranges", "bytes")
				w.Header().Set("Content-Length", "99999")
				w.Header().Set("Content-Type", "application/zip")
				w.WriteHeader(http.StatusOK)
				return
			}
			getStarted.Store(true)
			select {
			case <-r.Context().Done():
				getCanceled.Store(true)
			case <-time.After(3 * time.Second):
			}
		}))
		defer srv.Close()

		start := time.Now()
		res, err := Probe(context.Background(), srv.Client(), srv.URL+"/fast-head.zip", nil)
		elapsed := time.Since(start)
		if err != nil {
			t.Fatalf("Probe failed: %v", err)
		}
		if elapsed > 1*time.Second {
			t.Fatalf("Probe took %v, expected < 1s (HEAD should beat stalled GET)", elapsed)
		}
		if res.Method != "HEAD" {
			t.Errorf("Method = %q, want HEAD", res.Method)
		}
		if res.TotalSize != 99999 || !res.AcceptRanges {
			t.Errorf("unexpected ProbeResult: %+v", res)
		}
		deadline := time.Now().Add(2 * time.Second)
		for getStarted.Load() && !getCanceled.Load() && time.Now().Before(deadline) {
			time.Sleep(10 * time.Millisecond)
		}
		if getStarted.Load() && !getCanceled.Load() {
			t.Errorf("expected stalled GET request to be cancelled once HEAD succeeded")
		}
	})
}

func TestDNSCache_PositiveCachingAndExpiry(t *testing.T) {
	now := time.Date(2026, 12, 14, 0, 0, 0, 0, time.UTC)
	cache := NewDNSCache(5 * time.Minute)
	cache.nowFunc = func() time.Time { return now }

	ips, err := cache.LookupIPAddr(context.Background(), "127.0.0.1")
	if err != nil || len(ips) != 1 || ips[0].IP.String() != "127.0.0.1" {
		t.Fatalf("IP literal lookup failed: ips=%v err=%v", ips, err)
	}

	// Positive lookup for localhost should populate cache.
	ips, err = cache.LookupIPAddr(context.Background(), "localhost")
	if err != nil || len(ips) == 0 {
		t.Fatalf("localhost lookup failed: ips=%v err=%v", ips, err)
	}
	if _, ok := cache.getCached("localhost"); !ok {
		t.Fatalf("expected localhost to be cached")
	}

	// Advance clock past TTL -> entry expires.
	now = now.Add(6 * time.Minute)
	if _, ok := cache.getCached("localhost"); ok {
		t.Fatalf("expected cache entry to expire after TTL")
	}
}

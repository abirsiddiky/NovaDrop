package engine

import (
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"
)

const (
	dnsCacheTTL       = 5 * time.Minute
	dnsCacheMaxSize   = 256
	dialTimeout       = 10 * time.Second
	dialKeepAlive     = 30 * time.Second
	dialFallbackDelay = 300 * time.Millisecond
)

type dnsCacheEntry struct {
	ips       []net.IPAddr
	expiresAt time.Time
}

// DNSCache caches positive DNS lookups in-process with a 5-minute TTL and
// dials with a 10 s timeout, 30 s keep-alive, and 300 ms IPv6->IPv4 fallback.
type DNSCache struct {
	mu       sync.RWMutex
	entries  map[string]dnsCacheEntry
	ttl      time.Duration
	resolver *net.Resolver
	nowFunc  func() time.Time
}

// NewDNSCache creates a positive-only DNS cache with the specified TTL.
func NewDNSCache(ttl time.Duration) *DNSCache {
	if ttl <= 0 {
		ttl = dnsCacheTTL
	}
	return &DNSCache{
		entries:  make(map[string]dnsCacheEntry, 32),
		ttl:      ttl,
		resolver: net.DefaultResolver,
		nowFunc:  time.Now,
	}
}

var defaultDNSCache = NewDNSCache(dnsCacheTTL)

// DefaultDNSCache returns the process-wide positive DNS cache.
func DefaultDNSCache() *DNSCache {
	return defaultDNSCache
}

// PrefetchDNS warms the in-process DNS cache for rawURL asynchronously without
// blocking the caller (used when browser capture requests arrive).
func PrefetchDNS(rawURL string) {
	u, err := url.Parse(strings.TrimSpace(rawURL))
	if err != nil {
		return
	}
	host := strings.TrimSpace(u.Hostname())
	if host == "" || strings.EqualFold(host, "localhost") || net.ParseIP(host) != nil {
		return
	}
	if _, ok := defaultDNSCache.getCached(host); ok {
		return
	}
	go func(h string) {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_, _ = defaultDNSCache.LookupIPAddr(ctx, h)
	}(host)
}

func (c *DNSCache) getCached(host string) ([]net.IPAddr, bool) {
	key := strings.ToLower(strings.TrimSpace(host))
	now := c.nowFunc()
	c.mu.RLock()
	e, ok := c.entries[key]
	c.mu.RUnlock()
	if !ok || !now.Before(e.expiresAt) || len(e.ips) == 0 {
		return nil, false
	}
	out := make([]net.IPAddr, len(e.ips))
	copy(out, e.ips)
	return out, true
}

func (c *DNSCache) putCached(host string, ips []net.IPAddr) {
	if len(ips) == 0 {
		return
	}
	key := strings.ToLower(strings.TrimSpace(host))
	cp := make([]net.IPAddr, len(ips))
	copy(cp, ips)
	now := c.nowFunc()

	c.mu.Lock()
	if len(c.entries) >= dnsCacheMaxSize {
		for k, v := range c.entries {
			if !now.Before(v.expiresAt) {
				delete(c.entries, k)
			}
		}
		if len(c.entries) >= dnsCacheMaxSize {
			// Evict one arbitrary entry to bound memory.
			for k := range c.entries {
				delete(c.entries, k)
				break
			}
		}
	}
	c.entries[key] = dnsCacheEntry{
		ips:       cp,
		expiresAt: now.Add(c.ttl),
	}
	c.mu.Unlock()
}

func (c *DNSCache) invalidate(host string) {
	key := strings.ToLower(strings.TrimSpace(host))
	c.mu.Lock()
	delete(c.entries, key)
	c.mu.Unlock()
}

// LookupIPAddr resolves host using the positive-only in-process cache.
func (c *DNSCache) LookupIPAddr(ctx context.Context, host string) ([]net.IPAddr, error) {
	host = strings.TrimSpace(host)
	if ip := net.ParseIP(host); ip != nil {
		return []net.IPAddr{{IP: ip}}, nil
	}
	if cached, ok := c.getCached(host); ok {
		return cached, nil
	}
	ips, err := c.resolver.LookupIPAddr(ctx, host)
	if err != nil {
		return nil, err
	}
	if len(ips) > 0 {
		c.putCached(host, ips)
	}
	return ips, nil
}

// DialContext dials addr using the in-process DNS cache and RFC 6555 fast
// IPv6->IPv4 fallback (300 ms FallbackDelay, 10 s Timeout, 30 s KeepAlive).
func (c *DNSCache) DialContext(ctx context.Context, network, addr string) (net.Conn, error) {
	dialer := &net.Dialer{
		Timeout:       dialTimeout,
		KeepAlive:     dialKeepAlive,
		FallbackDelay: dialFallbackDelay,
	}

	host, port, err := net.SplitHostPort(addr)
	if err != nil || host == "" || net.ParseIP(host) != nil {
		return dialer.DialContext(ctx, network, addr)
	}

	ips, wasCached := c.getCached(host)
	if !wasCached {
		var lookupErr error
		ips, lookupErr = c.LookupIPAddr(ctx, host)
		if lookupErr != nil {
			return nil, lookupErr
		}
	}

	conn, dialErr := dialHappyEyeballs(ctx, dialer, network, port, ips)
	if dialErr == nil {
		return conn, nil
	}

	// If we used a cached IP and dialing failed (and caller context is still
	// alive), invalidate the cache entry and retry once via fresh resolution.
	if wasCached && ctx.Err() == nil {
		c.invalidate(host)
		return dialer.DialContext(ctx, network, addr)
	}
	return nil, dialErr
}

// dialHappyEyeballs tries IPv6 and IPv4 addresses with a 300 ms fallback delay
// so a dead IPv6 route falls back to IPv4 rapidly.
func dialHappyEyeballs(
	ctx context.Context,
	dialer *net.Dialer,
	network, port string,
	ips []net.IPAddr,
) (net.Conn, error) {
	if len(ips) == 0 {
		return nil, errors.New("no addresses resolved")
	}

	var v4, v6 []net.IPAddr
	for _, ip := range ips {
		if ip.IP.To4() != nil {
			v4 = append(v4, ip)
		} else {
			v6 = append(v6, ip)
		}
	}

	// Single family: try sequentially.
	if len(v4) == 0 || len(v6) == 0 {
		return dialSequential(ctx, dialer, network, port, ips)
	}

	// Dual stack: race primary (v6) vs fallback (v4) after dialFallbackDelay.
	raceCtx, cancel := context.WithCancel(ctx)
	defer cancel()

	type dialResult struct {
		conn net.Conn
		err  error
	}
	results := make(chan dialResult, 2)

	// Start IPv6 first.
	go func() {
		conn, err := dialSequential(raceCtx, dialer, network, port, v6)
		results <- dialResult{conn: conn, err: err}
	}()

	// Wait up to FallbackDelay before starting IPv4.
	timer := time.NewTimer(dialFallbackDelay)
	defer timer.Stop()

	var firstErr error
	startedV4 := false
	startV4 := func() {
		if startedV4 {
			return
		}
		startedV4 = true
		go func() {
			conn, err := dialSequential(raceCtx, dialer, network, port, v4)
			results <- dialResult{conn: conn, err: err}
		}()
	}

	select {
	case r := <-results:
		if r.err == nil {
			cancel()
			return r.conn, nil
		}
		firstErr = r.err
		startV4()
	case <-timer.C:
		startV4()
	case <-ctx.Done():
		return nil, ctx.Err()
	}

	remaining := 2
	if firstErr != nil {
		remaining = 1
	}
	for i := 0; i < remaining; i++ {
		r := <-results
		if r.err == nil {
			cancel()
			// Drain loser asynchronously if still running so its conn is closed.
			if i+1 < remaining {
				go func() {
					if loser := <-results; loser.conn != nil {
						_ = loser.conn.Close()
					}
				}()
			}
			return r.conn, nil
		}
		if firstErr == nil {
			firstErr = r.err
		}
	}
	return nil, firstErr
}

func dialSequential(
	ctx context.Context,
	dialer *net.Dialer,
	network, port string,
	ips []net.IPAddr,
) (net.Conn, error) {
	var lastErr error
	for _, ip := range ips {
		if ctx.Err() != nil {
			if lastErr != nil {
				return nil, lastErr
			}
			return nil, ctx.Err()
		}
		target := net.JoinHostPort(ip.String(), port)
		conn, err := dialer.DialContext(ctx, network, target)
		if err == nil {
			return conn, nil
		}
		lastErr = err
	}
	if lastErr == nil {
		lastErr = errors.New("dial failed")
	}
	return nil, lastErr
}

// NewSharedTransport builds a reusable http.Transport with the in-process DNS
// cache, fast IPv6->IPv4 fallback, and TLS session ticket resumption.
func NewSharedTransport(
	proxyFn func(*http.Request) (*url.URL, error),
	maxConnsPerHost int,
	allowHTTP2 bool,
) *http.Transport {
	if maxConnsPerHost < 16 {
		maxConnsPerHost = 16
	}
	return &http.Transport{
		Proxy:                 proxyFn,
		DialContext:           defaultDNSCache.DialContext,
		MaxIdleConns:          64,
		MaxIdleConnsPerHost:   maxConnsPerHost,
		IdleConnTimeout:       90 * time.Second,
		DisableCompression:    true,
		ForceAttemptHTTP2:     allowHTTP2,
		TLSHandshakeTimeout:   10 * time.Second,
		ResponseHeaderTimeout: 15 * time.Second,
		TLSClientConfig: &tls.Config{
			ClientSessionCache: tls.NewLRUClientSessionCache(64),
		},
	}
}

// formatProbeNetworkError converts raw DNS/dial/timeout errors into honest,
// user-facing messages.
func formatProbeNetworkError(err error) error {
	if err == nil {
		return nil
	}
	var dnsErr *net.DNSError
	if errors.As(err, &dnsErr) {
		if dnsErr.Timeout() || dnsErr.IsTemporary {
			return fmt.Errorf("DNS lookup took too long (%s): %w", dnsErr.Name, err)
		}
		return fmt.Errorf("DNS lookup failed (%s): %w", dnsErr.Name, err)
	}
	if errors.Is(err, context.DeadlineExceeded) {
		return fmt.Errorf("connection timed out: %w", err)
	}
	var netErr net.Error
	if errors.As(err, &netErr) && netErr.Timeout() {
		return fmt.Errorf("connection timed out: %w", err)
	}
	return err
}

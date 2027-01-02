package engine

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"fmt"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
)

type recordedReq struct {
	Method  string
	Path    string
	Headers http.Header
}

type hostRecorder struct {
	mu   sync.Mutex
	reqs []recordedReq
}

func (r *hostRecorder) add(req *http.Request) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.reqs = append(r.reqs, recordedReq{
		Method:  req.Method,
		Path:    req.URL.Path,
		Headers: req.Header.Clone(),
	})
}

func (r *hostRecorder) snapshot() []recordedReq {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := make([]recordedReq, len(r.reqs))
	copy(out, r.reqs)
	return out
}

func makeTestTLSConfig(t *testing.T, dnsNames ...string) (*tls.Config, *x509.CertPool) {
	t.Helper()
	priv, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatalf("generate key: %v", err)
	}
	tmpl := &x509.Certificate{
		SerialNumber: big.NewInt(1),
		Subject:      pkix.Name{CommonName: "novadrop-test"},
		NotBefore:    time.Now().Add(-time.Hour),
		NotAfter:     time.Now().Add(24 * time.Hour),
		KeyUsage:     x509.KeyUsageDigitalSignature | x509.KeyUsageCertSign,
		ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		DNSNames:     dnsNames,
		IPAddresses:  []net.IP{net.ParseIP("127.0.0.1")},
		IsCA:         true,
		BasicConstraintsValid: true,
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &priv.PublicKey, priv)
	if err != nil {
		t.Fatalf("create cert: %v", err)
	}
	cert, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatalf("parse cert: %v", err)
	}
	pool := x509.NewCertPool()
	pool.AddCert(cert)
	tlsCert := tls.Certificate{
		Certificate: [][]byte{der},
		PrivateKey:  priv,
	}
	return &tls.Config{Certificates: []tls.Certificate{tlsCert}}, pool
}

func newMappedClient(hostMap map[string]string, roots *x509.CertPool) *http.Client {
	dialer := &net.Dialer{Timeout: 5 * time.Second}
	tr := &http.Transport{
		DisableCompression: true,
		TLSClientConfig:    &tls.Config{RootCAs: roots},
		DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
			if target, ok := hostMap[strings.ToLower(addr)]; ok {
				return dialer.DialContext(ctx, network, target)
			}
			host, _, err := net.SplitHostPort(addr)
			if err == nil {
				if target, ok := hostMap[strings.ToLower(host)]; ok {
					return dialer.DialContext(ctx, network, target)
				}
			}
			return dialer.DialContext(ctx, network, addr)
		},
	}
	return &http.Client{
		Transport: tr,
	}
}

func servePayloadWithRanges(rec *hostRecorder, payload []byte, slowPerChunk time.Duration) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rec.add(r)
		w.Header().Set("Accept-Ranges", "bytes")
		w.Header().Set("ETag", `"test-etag-1"`)
		if r.Method == http.MethodHead {
			w.Header().Set("Content-Length", strconv.Itoa(len(payload)))
			w.WriteHeader(http.StatusOK)
			return
		}
		rng := r.Header.Get("Range")
		if strings.HasPrefix(rng, "bytes=") {
			spec := strings.TrimPrefix(rng, "bytes=")
			parts := strings.SplitN(spec, "-", 2)
			start, _ := strconv.Atoi(parts[0])
			end := len(payload) - 1
			if len(parts) == 2 && parts[1] != "" {
				if e, err := strconv.Atoi(parts[1]); err == nil && e < len(payload) {
					end = e
				}
			}
			if start < 0 || start >= len(payload) || end < start {
				w.WriteHeader(http.StatusRequestedRangeNotSatisfiable)
				return
			}
			slice := payload[start : end+1]
			w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", start, end, len(payload)))
			w.Header().Set("Content-Length", strconv.Itoa(len(slice)))
			w.WriteHeader(http.StatusPartialContent)
			if slowPerChunk > 0 {
				const step = 32 * 1024
				for off := 0; off < len(slice); off += step {
					lim := off + step
					if lim > len(slice) {
						lim = len(slice)
					}
					_, _ = w.Write(slice[off:lim])
					if f, ok := w.(http.Flusher); ok {
						f.Flush()
					}
					select {
					case <-r.Context().Done():
						return
					case <-time.After(slowPerChunk):
					}
				}
				return
			}
			_, _ = w.Write(slice)
			return
		}
		w.Header().Set("Content-Length", strconv.Itoa(len(payload)))
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write(payload)
	})
}

type swappableHandler struct {
	mu sync.RWMutex
	h  http.Handler
}

func (s *swappableHandler) Set(h http.Handler) {
	s.mu.Lock()
	s.h = h
	s.mu.Unlock()
}

func (s *swappableHandler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	s.mu.RLock()
	h := s.h
	s.mu.RUnlock()
	h.ServeHTTP(w, r)
}

func setServerHandler(srv *httptest.Server, h http.Handler) {
	srv.Config.Handler.(*swappableHandler).Set(h)
}

func startTLSServer(t *testing.T, tlsCfg *tls.Config, h http.Handler) (*httptest.Server, string) {
	t.Helper()
	srv := httptest.NewUnstartedServer(&swappableHandler{h: h})
	srv.TLS = tlsCfg.Clone()
	srv.StartTLS()
	t.Cleanup(srv.Close)
	u, _ := url.Parse(srv.URL)
	return srv, u.Port()
}

func startHTTPServer(t *testing.T, h http.Handler) (*httptest.Server, string) {
	t.Helper()
	srv := httptest.NewServer(&swappableHandler{h: h})
	t.Cleanup(srv.Close)
	u, _ := url.Parse(srv.URL)
	return srv, u.Port()
}

func assertNoSensitiveHeaders(t *testing.T, where string, reqs []recordedReq) {
	t.Helper()
	if len(reqs) == 0 {
		t.Fatalf("%s: expected at least one request", where)
	}
	forbidden := []string{
		"Authorization",
		"Proxy-Authorization",
		"Cookie",
		"Cookie2",
		"X-Api-Key",
		"X-Auth-Token",
		"X-Session-Id",
	}
	for i, req := range reqs {
		for _, name := range forbidden {
			if val := req.Headers.Get(name); val != "" {
				t.Errorf("%s req[%d] (%s %s): sensitive header %s leaked (value=%q)", where, i, req.Method, req.Path, name, val)
			}
		}
	}
}

func assertCustomHeadersPreserved(t *testing.T, where string, reqs []recordedReq) {
	t.Helper()
	if len(reqs) == 0 {
		t.Fatalf("%s: expected at least one request", where)
	}
	for i, req := range reqs {
		if got := req.Headers.Get("X-Custom"); got != "keep-me" {
			t.Errorf("%s req[%d] (%s %s): X-Custom=%q, want keep-me", where, i, req.Method, req.Path, got)
		}
		if got := req.Headers.Get("User-Agent"); got != "NovaDropTest/1.0" {
			t.Errorf("%s req[%d] (%s %s): User-Agent=%q, want NovaDropTest/1.0", where, i, req.Method, req.Path, got)
		}
		if got := req.Headers.Get("Referer"); got != "https://a.example.test/page" {
			t.Errorf("%s req[%d] (%s %s): Referer=%q, want https://a.example.test/page", where, i, req.Method, req.Path, got)
		}
	}
}

// TestHeaderRedirectPolicy verifies:
// (a) Probe & segment requests after cross-host redirect drop all sensitive headers;
// (b) The same holds after pause, reload from sidecar (simulated restart), and resume;
// (c) HTTPS -> HTTP downgrade drops all sensitive headers (even same host / sibling);
// (d) Same-host redirect to another port drops Authorization;
// (e) Same-site sibling hosts over HTTPS receive Cookie ONLY (never Authorization), and never on downgrade;
// (f) Non-sensitive custom headers (X-Custom, Referer, User-Agent) still propagate.
func TestHeaderRedirectPolicy(t *testing.T) {
	tlsCfg, roots := makeTestTLSConfig(t, "a.example.test", "b.example.test", "evil.test")
	payload := bytes.Repeat([]byte("0123456789abcdef"), 64*1024) // 1 MiB

	testHeaders := map[string]string{
		"Authorization":       "Bearer SECRET-TOKEN-123",
		"Proxy-Authorization": "Basic cHJveHk6c2VjcmV0",
		"Cookie":              "sid=SECRET-COOKIE-456",
		"Cookie2":             "$Version=1",
		"X-Api-Key":           "APIKEY-789",
		"X-Auth-Token":        "AUTHTOK-999",
		"X-Session-Id":        "SESS-000",
		"X-Custom":            "keep-me",
		"Referer":             "https://a.example.test/page",
		"User-Agent":          "NovaDropTest/1.0",
	}

	t.Run("a_and_f_cross_host_probe_and_segments_drop_sensitive_keep_custom", func(t *testing.T) {
		evilRec := &hostRecorder{}
		evilSrv, evilPort := startTLSServer(t, tlsCfg, servePayloadWithRanges(evilRec, payload, 0))

		origRec := &hostRecorder{}
		origSrv, origPort := startTLSServer(t, tlsCfg, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			origRec.add(r)
			http.Redirect(w, r, fmt.Sprintf("https://evil.test:%s/file.bin", evilPort), http.StatusFound)
		}))

		hostMap := map[string]string{
			fmt.Sprintf("a.example.test:%s", origPort): origSrv.Listener.Addr().String(),
			fmt.Sprintf("evil.test:%s", evilPort):      evilSrv.Listener.Addr().String(),
		}
		client := newMappedClient(hostMap, roots)
		startURL := fmt.Sprintf("https://a.example.test:%s/start", origPort)

		// 1. Probe
		res, err := Probe(context.Background(), client, startURL, testHeaders)
		if err != nil {
			t.Fatalf("Probe failed: %v", err)
		}
		if !strings.Contains(res.FinalURL, "evil.test") {
			t.Fatalf("unexpected FinalURL: %s", res.FinalURL)
		}
		assertNoSensitiveHeaders(t, "probe->evil.test", evilRec.snapshot())
		assertCustomHeadersPreserved(t, "probe->evil.test", evilRec.snapshot())

		// 2. Downloader segments
		evilRec2 := &hostRecorder{}
		setServerHandler(evilSrv, servePayloadWithRanges(evilRec2, payload, 0))
		dst := filepath.Join(t.TempDir(), "file.bin")
		dl, err := NewDownloader(DownloaderConfig{
			ID:           "dl-cross-host",
			URL:          startURL,
			FilePath:     dst,
			Headers:      testHeaders,
			MaxConns:     4,
			HTTPClient:   client,
			InitialProbe: res,
		})
		if err != nil {
			t.Fatalf("NewDownloader: %v", err)
		}
		if err := dl.Start(context.Background()); err != nil {
			t.Fatalf("Start: %v", err)
		}
		assertNoSensitiveHeaders(t, "segments->evil.test", evilRec2.snapshot())
		assertCustomHeadersPreserved(t, "segments->evil.test", evilRec2.snapshot())
	})

	t.Run("b_pause_restart_resume_after_cross_host_redirect", func(t *testing.T) {
		evilRec := &hostRecorder{}
		evilSrv, evilPort := startTLSServer(t, tlsCfg, servePayloadWithRanges(evilRec, payload, 15*time.Millisecond))

		origSrv, origPort := startTLSServer(t, tlsCfg, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, fmt.Sprintf("https://evil.test:%s/file.bin", evilPort), http.StatusFound)
		}))

		hostMap := map[string]string{
			fmt.Sprintf("a.example.test:%s", origPort): origSrv.Listener.Addr().String(),
			fmt.Sprintf("evil.test:%s", evilPort):      evilSrv.Listener.Addr().String(),
		}
		client := newMappedClient(hostMap, roots)
		startURL := fmt.Sprintf("https://a.example.test:%s/start", origPort)
		dst := filepath.Join(t.TempDir(), "resume.bin")

		dl, err := NewDownloader(DownloaderConfig{
			ID:         "dl-resume",
			URL:        startURL,
			FilePath:   dst,
			Headers:    testHeaders,
			MaxConns:   2,
			HTTPClient: client,
		})
		if err != nil {
			t.Fatalf("NewDownloader: %v", err)
		}

		errCh := make(chan error, 1)
		go func() { errCh <- dl.Start(context.Background()) }()
		time.Sleep(80 * time.Millisecond)
		dl.Pause()
		if err := <-errCh; err != nil && err != ErrPaused {
			t.Fatalf("expected pause or nil, got %v", err)
		}
		dl.WaitDiskClosed()

		// Simulate restart by loading sidecar from disk into a fresh Downloader.
		loaded, err := LoadState(SidecarPath(dst))
		if err != nil {
			t.Fatalf("LoadState: %v", err)
		}
		evilRecAfter := &hostRecorder{}
		setServerHandler(evilSrv, servePayloadWithRanges(evilRecAfter, payload, 0))

		dl2, err := NewDownloaderFromState(loaded, DownloaderConfig{
			ID:         "dl-resume",
			URL:        startURL,
			FilePath:   dst,
			Headers:    testHeaders,
			MaxConns:   2,
			HTTPClient: client,
		})
		if err != nil {
			t.Fatalf("NewDownloaderFromState: %v", err)
		}
		if err := dl2.Resume(context.Background()); err != nil {
			t.Fatalf("Resume: %v", err)
		}
		assertNoSensitiveHeaders(t, "before-pause->evil.test", evilRec.snapshot())
		assertNoSensitiveHeaders(t, "after-restart-resume->evil.test", evilRecAfter.snapshot())
		assertCustomHeadersPreserved(t, "after-restart-resume->evil.test", evilRecAfter.snapshot())
	})

	t.Run("c_https_to_http_downgrade_drops_sensitive_headers", func(t *testing.T) {
		plainRec := &hostRecorder{}
		plainSrv, plainPort := startHTTPServer(t, servePayloadWithRanges(plainRec, payload, 0))

		origSrv, origPort := startTLSServer(t, tlsCfg, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, fmt.Sprintf("http://a.example.test:%s/file.bin", plainPort), http.StatusFound)
		}))

		hostMap := map[string]string{
			fmt.Sprintf("a.example.test:%s", origPort):  origSrv.Listener.Addr().String(),
			fmt.Sprintf("a.example.test:%s", plainPort): plainSrv.Listener.Addr().String(),
		}
		client := newMappedClient(hostMap, roots)
		startURL := fmt.Sprintf("https://a.example.test:%s/start", origPort)

		res, err := Probe(context.Background(), client, startURL, testHeaders)
		if err != nil {
			t.Fatalf("Probe: %v", err)
		}
		assertNoSensitiveHeaders(t, "downgrade-probe", plainRec.snapshot())

		plainRec2 := &hostRecorder{}
		setServerHandler(plainSrv, servePayloadWithRanges(plainRec2, payload, 0))
		dl, err := NewDownloader(DownloaderConfig{
			ID:           "dl-downgrade",
			URL:          startURL,
			FilePath:     filepath.Join(t.TempDir(), "downgrade.bin"),
			Headers:      testHeaders,
			MaxConns:     2,
			HTTPClient:   client,
			InitialProbe: res,
		})
		if err != nil {
			t.Fatalf("NewDownloader: %v", err)
		}
		if err := dl.Start(context.Background()); err != nil {
			t.Fatalf("Start: %v", err)
		}
		assertNoSensitiveHeaders(t, "downgrade-segments", plainRec2.snapshot())
		assertCustomHeadersPreserved(t, "downgrade-segments", plainRec2.snapshot())
	})

	t.Run("d_same_host_different_port_drops_authorization", func(t *testing.T) {
		altRec := &hostRecorder{}
		altSrv, altPort := startTLSServer(t, tlsCfg, servePayloadWithRanges(altRec, payload, 0))

		origSrv, origPort := startTLSServer(t, tlsCfg, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, fmt.Sprintf("https://a.example.test:%s/file.bin", altPort), http.StatusFound)
		}))

		hostMap := map[string]string{
			fmt.Sprintf("a.example.test:%s", origPort): origSrv.Listener.Addr().String(),
			fmt.Sprintf("a.example.test:%s", altPort):  altSrv.Listener.Addr().String(),
		}
		client := newMappedClient(hostMap, roots)
		startURL := fmt.Sprintf("https://a.example.test:%s/start", origPort)

		res, err := Probe(context.Background(), client, startURL, testHeaders)
		if err != nil {
			t.Fatalf("Probe: %v", err)
		}
		for i, req := range altRec.snapshot() {
			if v := req.Headers.Get("Authorization"); v != "" {
				t.Errorf("probe alt-port req[%d] leaked Authorization=%q", i, v)
			}
			if v := req.Headers.Get("Proxy-Authorization"); v != "" {
				t.Errorf("probe alt-port req[%d] leaked Proxy-Authorization=%q", i, v)
			}
		}

		altRec2 := &hostRecorder{}
		setServerHandler(altSrv, servePayloadWithRanges(altRec2, payload, 0))
		dl, err := NewDownloader(DownloaderConfig{
			ID:           "dl-alt-port",
			URL:          startURL,
			FilePath:     filepath.Join(t.TempDir(), "altport.bin"),
			Headers:      testHeaders,
			MaxConns:     2,
			HTTPClient:   client,
			InitialProbe: res,
		})
		if err != nil {
			t.Fatalf("NewDownloader: %v", err)
		}
		if err := dl.Start(context.Background()); err != nil {
			t.Fatalf("Start: %v", err)
		}
		for i, req := range altRec2.snapshot() {
			if v := req.Headers.Get("Authorization"); v != "" {
				t.Errorf("segment alt-port req[%d] leaked Authorization=%q", i, v)
			}
			if v := req.Headers.Get("Proxy-Authorization"); v != "" {
				t.Errorf("segment alt-port req[%d] leaked Proxy-Authorization=%q", i, v)
			}
		}
	})

	t.Run("e_same_site_sibling_https_gets_cookie_only_and_never_on_downgrade", func(t *testing.T) {
		sibRec := &hostRecorder{}
		sibSrv, sibPort := startTLSServer(t, tlsCfg, servePayloadWithRanges(sibRec, payload, 0))

		origSrv, origPort := startTLSServer(t, tlsCfg, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, fmt.Sprintf("https://b.example.test:%s/file.bin", sibPort), http.StatusFound)
		}))

		hostMap := map[string]string{
			fmt.Sprintf("a.example.test:%s", origPort): origSrv.Listener.Addr().String(),
			fmt.Sprintf("b.example.test:%s", sibPort):  sibSrv.Listener.Addr().String(),
		}
		client := newMappedClient(hostMap, roots)
		startURL := fmt.Sprintf("https://a.example.test:%s/start", origPort)

		res, err := Probe(context.Background(), client, startURL, testHeaders)
		if err != nil {
			t.Fatalf("Probe: %v", err)
		}
		for i, req := range sibRec.snapshot() {
			if got := req.Headers.Get("Cookie"); got != "sid=SECRET-COOKIE-456" {
				t.Errorf("sibling https probe req[%d]: Cookie=%q, want sid=SECRET-COOKIE-456", i, got)
			}
			if got := req.Headers.Get("Authorization"); got != "" {
				t.Errorf("sibling https probe req[%d]: Authorization leaked (%q)", i, got)
			}
			if got := req.Headers.Get("X-Api-Key"); got != "" {
				t.Errorf("sibling https probe req[%d]: X-Api-Key leaked (%q)", i, got)
			}
		}

		sibRec2 := &hostRecorder{}
		setServerHandler(sibSrv, servePayloadWithRanges(sibRec2, payload, 0))
		dl, err := NewDownloader(DownloaderConfig{
			ID:           "dl-sibling-https",
			URL:          startURL,
			FilePath:     filepath.Join(t.TempDir(), "sib.bin"),
			Headers:      testHeaders,
			MaxConns:     2,
			HTTPClient:   client,
			InitialProbe: res,
		})
		if err != nil {
			t.Fatalf("NewDownloader: %v", err)
		}
		if err := dl.Start(context.Background()); err != nil {
			t.Fatalf("Start: %v", err)
		}
		for i, req := range sibRec2.snapshot() {
			if got := req.Headers.Get("Cookie"); got != "sid=SECRET-COOKIE-456" {
				t.Errorf("sibling https segment req[%d]: Cookie=%q, want sid=SECRET-COOKIE-456", i, got)
			}
			if got := req.Headers.Get("Authorization"); got != "" {
				t.Errorf("sibling https segment req[%d]: Authorization leaked (%q)", i, got)
			}
			if got := req.Headers.Get("X-Api-Key"); got != "" {
				t.Errorf("sibling https segment req[%d]: X-Api-Key leaked (%q)", i, got)
			}
		}
		assertCustomHeadersPreserved(t, "sibling-https-segments", sibRec2.snapshot())

		// Sibling over HTTP downgrade must NOT get Cookie either!
		sibPlainRec := &hostRecorder{}
		sibPlainSrv, sibPlainPort := startHTTPServer(t, servePayloadWithRanges(sibPlainRec, payload, 0))
		origDownSrv, origDownPort := startTLSServer(t, tlsCfg, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, fmt.Sprintf("http://b.example.test:%s/file.bin", sibPlainPort), http.StatusFound)
		}))
		hostMapDown := map[string]string{
			fmt.Sprintf("a.example.test:%s", origDownPort): origDownSrv.Listener.Addr().String(),
			fmt.Sprintf("b.example.test:%s", sibPlainPort): sibPlainSrv.Listener.Addr().String(),
		}
		clientDown := newMappedClient(hostMapDown, roots)
		downURL := fmt.Sprintf("https://a.example.test:%s/start", origDownPort)
		if _, err := Probe(context.Background(), clientDown, downURL, testHeaders); err != nil {
			t.Fatalf("Probe downgrade sibling: %v", err)
		}
		assertNoSensitiveHeaders(t, "sibling-downgrade", sibPlainRec.snapshot())
	})

	t.Run("bounce_back_redirect_does_not_resurrect_stripped_headers", func(t *testing.T) {
		finalRec := &hostRecorder{}
		var origPort, evilPort string
		origSrv, origPort := startTLSServer(t, tlsCfg, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path == "/start" {
				http.Redirect(w, r, fmt.Sprintf("https://evil.test:%s/bounce", evilPort), http.StatusFound)
				return
			}
			servePayloadWithRanges(finalRec, payload, 0).ServeHTTP(w, r)
		}))
		evilSrv, evilPort := startTLSServer(t, tlsCfg, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, fmt.Sprintf("https://a.example.test:%s/final.bin", origPort), http.StatusFound)
		}))

		hostMap := map[string]string{
			fmt.Sprintf("a.example.test:%s", origPort): origSrv.Listener.Addr().String(),
			fmt.Sprintf("evil.test:%s", evilPort):      evilSrv.Listener.Addr().String(),
		}
		client := newMappedClient(hostMap, roots)
		startURL := fmt.Sprintf("https://a.example.test:%s/start", origPort)
		if _, err := Probe(context.Background(), client, startURL, testHeaders); err != nil {
			t.Fatalf("Probe bounce-back: %v", err)
		}
		assertNoSensitiveHeaders(t, "bounce-back->a.example.test", finalRec.snapshot())
		assertCustomHeadersPreserved(t, "bounce-back->a.example.test", finalRec.snapshot())
	})
}

func TestValidateHeadersAndUserinfoAndSidecarSafety(t *testing.T) {
	badCases := []map[string]string{
		{"X-Good": "line1\r\nInjected: yes"},
		{"X-Good": "line1\nInjected: yes"},
		{"Bad\rName": "val"},
		{"Content-Length": "100"},
		{"Transfer-Encoding": "chunked"},
		{"Host": "evil.test"},
		{"Connection": "close"},
		{"": "empty-name"},
	}
	for i, tc := range badCases {
		if err := ValidateHeaders(tc); err == nil {
			t.Errorf("badCase[%d] %+v: expected validation error, got nil", i, tc)
		}
	}

	if err := ValidateHeaders(map[string]string{
		"X-Custom":      "ok-value",
		"Authorization": "Bearer abc",
		"Cookie":        "a=b",
	}); err != nil {
		t.Fatalf("valid headers rejected: %v", err)
	}

	clean, auth, had, err := ExtractAndStripURLUserinfo("https://alice:s3cr3t@a.example.test/file.bin")
	if err != nil || !had {
		t.Fatalf("ExtractAndStripURLUserinfo = (%q, %q, %v, %v)", clean, auth, had, err)
	}
	if clean != "https://a.example.test/file.bin" {
		t.Fatalf("clean URL = %q", clean)
	}
	if !strings.HasPrefix(auth, "Basic ") {
		t.Fatalf("auth = %q, want Basic ...", auth)
	}

	// Verify SaveState strips sensitive headers and URL userinfo before writing .novadrop.
	scPath := filepath.Join(t.TempDir(), "test.bin.novadrop")
	err = SaveState(scPath, &DownloadState{
		ID:       "dl-sidecar",
		URL:      "https://alice:CANARY-PW@a.example.test/file.bin",
		FinalURL: "https://alice:CANARY-PW@a.example.test/file.bin",
		FilePath: filepath.Join(t.TempDir(), "test.bin"),
		Headers: map[string]string{
			"Authorization": "Bearer CANARY-AUTH-7f3a",
			"Cookie":        "sid=CANARY-COOKIE-91bc",
			"X-Custom":      "keep-me",
		},
		HeadersSecretID: "sec_1234",
	})
	if err != nil {
		t.Fatalf("SaveState: %v", err)
	}
	loaded, err := LoadState(scPath)
	if err != nil {
		t.Fatalf("LoadState: %v", err)
	}
	if strings.Contains(loaded.URL, "CANARY-PW") || strings.Contains(loaded.FinalURL, "CANARY-PW") {
		t.Fatalf("sidecar leaked URL userinfo: %+v", loaded)
	}
	if loaded.Headers["Authorization"] != "" || loaded.Headers["Cookie"] != "" {
		t.Fatalf("sidecar leaked sensitive headers: %+v", loaded.Headers)
	}
	if loaded.Headers["X-Custom"] != "keep-me" || loaded.HeadersSecretID != "sec_1234" {
		t.Fatalf("sidecar lost public header or secret ID: %+v", loaded)
	}
}

package engine

import (
	"context"
	"errors"
	"fmt"
	"io"
	"mime"
	"net/http"
	"net/url"
	"path"
	"strconv"
	"strings"
	"time"

	"novadrop/internal/trace"
)

const (
	probeTimeout      = 15 * time.Second
	probeHEADTimeout  = 5 * time.Second
	probeMaxRedirects = 10
	defaultFileName   = "download.bin"
)

// ProbeResult holds remote resource metadata gathered before downloading or
// resuming a file.
type ProbeResult struct {
	FinalURL                   string
	FileName                   string
	ContentDispositionFileName string
	TotalSize                  int64 // -1 if unknown
	AcceptRanges               bool
	ETag                       string
	LastModified               string
	ContentType                string
	Method                     string
	RedirectDowngraded         bool
}

var defaultProbeTransport = NewSharedTransport(http.ProxyFromEnvironment, 16, true)

// Probe inspects rawURL by racing HEAD (5 s timeout) and a ranged GET
// (Range: bytes=0-0, 15 s overall timeout) CONCURRENTLY, returning the first
// valid result and cancelling the loser immediately via context.
func Probe(ctx context.Context, client *http.Client, rawURL string, headers map[string]string) (*ProbeResult, error) {
	if strings.TrimSpace(rawURL) == "" {
		return nil, errors.New("probe: empty URL")
	}
	if err := ValidateHeaders(headers); err != nil {
		return nil, fmt.Errorf("probe: %w", err)
	}
	cleanURL, basicAuth, hadUserinfo, err := ExtractAndStripURLUserinfo(rawURL)
	if err != nil {
		return nil, fmt.Errorf("probe: invalid URL: %w", err)
	}
	reqHeaders := copyHeaders(headers)
	if hadUserinfo && basicAuth != "" {
		hasAuth := false
		for k, v := range reqHeaders {
			if strings.EqualFold(k, "Authorization") && strings.TrimSpace(v) != "" {
				hasAuth = true
				break
			}
		}
		if !hasAuth {
			if reqHeaders == nil {
				reqHeaders = make(map[string]string)
			}
			reqHeaders["Authorization"] = basicAuth
		}
	}

	probeCtx, cancel := context.WithTimeout(ctx, probeTimeout)
	defer cancel()
	probeCtx = trace.WithHTTPTrace(probeCtx, "daemon", traceIDFromContext(ctx))

	raceCtx, raceCancel := context.WithCancel(probeCtx)
	defer raceCancel()

	type probeOutcome struct {
		res            *ProbeResult
		err            error
		isHEAD         bool
		shouldFallback bool
	}
	results := make(chan probeOutcome, 2)

	// Run HEAD (bounded by 5 s) and ranged GET concurrently.
	go func() {
		headCtx, headCancel := context.WithTimeout(raceCtx, probeHEADTimeout)
		defer headCancel()
		var downgraded bool
		httpClient := newProbeClient(client, reqHeaders, &downgraded)
		res, fallback, err := probeHEAD(headCtx, httpClient, cleanURL, reqHeaders)
		if res != nil {
			res.RedirectDowngraded = downgraded
		}
		results <- probeOutcome{res: res, err: err, isHEAD: true, shouldFallback: fallback}
	}()

	go func() {
		var downgraded bool
		httpClient := newProbeClient(client, reqHeaders, &downgraded)
		res, err := probeRangedGET(raceCtx, httpClient, cleanURL, reqHeaders)
		if res != nil {
			res.RedirectDowngraded = downgraded
		}
		results <- probeOutcome{res: res, err: err, isHEAD: false}
	}()

	var headErr, getErr error
	for i := 0; i < 2; i++ {
		out := <-results
		if out.err == nil && out.res != nil {
			raceCancel()
			// Briefly wait for the cancelled loser goroutine to close its socket
			// so strict single-connection servers don't see an overlapping probe
			// connection when the downloader immediately starts its first GET.
			if i == 0 {
				select {
				case <-results:
				case <-time.After(50 * time.Millisecond):
				}
			}
			return out.res, nil
		}
		if out.isHEAD {
			headErr = out.err
		} else {
			getErr = out.err
		}
	}

	// Both failed: prefer a specific non-cancellation error, formatted honestly.
	chosen := getErr
	if chosen == nil || errors.Is(chosen, context.Canceled) {
		chosen = headErr
	}
	return nil, formatProbeNetworkError(chosen)
}

func newProbeClient(base *http.Client, headers map[string]string, downgraded *bool) *http.Client {
	var c http.Client
	if base != nil {
		c = *base
	} else {
		c = http.Client{
			Transport: defaultProbeTransport,
		}
	}

	c.CheckRedirect = NewPolicyCheckRedirect(probeMaxRedirects, headers, func(req *http.Request, via []*http.Request) {
		if downgraded != nil && HasSchemeDowngrade(via, req) {
			*downgraded = true
		}
	})
	return &c
}

func applyRequestHeaders(req *http.Request, headers map[string]string) {
	for k, v := range headers {
		if strings.TrimSpace(k) == "" {
			continue
		}
		req.Header.Set(k, v)
	}
}

func probeHEAD(ctx context.Context, client *http.Client, rawURL string, headers map[string]string) (*ProbeResult, bool, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodHead, rawURL, nil)
	if err != nil {
		return nil, false, fmt.Errorf("probe: invalid URL: %w", err)
	}
	applyRequestHeaders(req, headers)

	resp, err := client.Do(req)
	if err != nil {
		return nil, true, fmt.Errorf("probe: HEAD failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 1024))
	_ = resp.Body.Close()

	switch resp.StatusCode {
	case http.StatusForbidden, http.StatusMethodNotAllowed, http.StatusNotImplemented:
		return nil, true, fmt.Errorf("probe: HEAD returned status %d", resp.StatusCode)
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, false, fmt.Errorf("probe: HEAD returned status %d", resp.StatusCode)
	}

	finalURL := StripURLUserinfo(rawURL)
	if resp.Request != nil && resp.Request.URL != nil {
		finalURL = StripURLUserinfo(resp.Request.URL.String())
	}

	cdHeader := resp.Header.Get("Content-Disposition")
	cdName := parseContentDispositionFileName(cdHeader)
	if cdName != "" {
		cdName = SanitizeFileName(cdName)
	}

	return &ProbeResult{
		FinalURL:                   finalURL,
		FileName:                   ExtractFileName(cdHeader, finalURL),
		ContentDispositionFileName: cdName,
		TotalSize:                  parseContentLength(resp.Header.Get("Content-Length")),
		AcceptRanges:               strings.Contains(strings.ToLower(resp.Header.Get("Accept-Ranges")), "bytes"),
		ETag:                       resp.Header.Get("ETag"),
		LastModified:               resp.Header.Get("Last-Modified"),
		ContentType:                resp.Header.Get("Content-Type"),
		Method:                     "HEAD",
	}, false, nil
}

func probeRangedGET(ctx context.Context, client *http.Client, rawURL string, headers map[string]string) (*ProbeResult, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return nil, fmt.Errorf("probe: invalid URL: %w", err)
	}
	applyRequestHeaders(req, headers)
	req.Header.Set("Range", "bytes=0-0")

	resp, err := client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("probe: ranged GET failed: %w", err)
	}
	_ = resp.Body.Close()

	finalURL := StripURLUserinfo(rawURL)
	if resp.Request != nil && resp.Request.URL != nil {
		finalURL = StripURLUserinfo(resp.Request.URL.String())
	}

	var (
		totalSize    int64 = -1
		acceptRanges bool
	)

	switch resp.StatusCode {
	case http.StatusPartialContent:
		acceptRanges = true
		totalSize = parseContentRangeTotal(resp.Header.Get("Content-Range"))
	case http.StatusOK:
		acceptRanges = false
		totalSize = parseContentLength(resp.Header.Get("Content-Length"))
	case http.StatusRequestedRangeNotSatisfiable:
		if parseContentRangeTotal(resp.Header.Get("Content-Range")) == 0 {
			totalSize = 0
			acceptRanges = true
		} else {
			return nil, fmt.Errorf("probe: ranged GET returned status %d", resp.StatusCode)
		}
	default:
		return nil, fmt.Errorf("probe: ranged GET returned status %d", resp.StatusCode)
	}

	cdHeader := resp.Header.Get("Content-Disposition")
	cdName := parseContentDispositionFileName(cdHeader)
	if cdName != "" {
		cdName = SanitizeFileName(cdName)
	}

	return &ProbeResult{
		FinalURL:                   finalURL,
		FileName:                   ExtractFileName(cdHeader, finalURL),
		ContentDispositionFileName: cdName,
		TotalSize:                  totalSize,
		AcceptRanges:               acceptRanges,
		ETag:                       resp.Header.Get("ETag"),
		LastModified:               resp.Header.Get("Last-Modified"),
		ContentType:                resp.Header.Get("Content-Type"),
		Method:                     "GET",
	}, nil
}

type probeTraceIDKey struct{}

// WithProbeTraceID attaches an ID to ctx for opt-in httptrace timeline logging.
func WithProbeTraceID(ctx context.Context, id string) context.Context {
	if id == "" {
		return ctx
	}
	return context.WithValue(ctx, probeTraceIDKey{}, id)
}

func traceIDFromContext(ctx context.Context) string {
	if v, ok := ctx.Value(probeTraceIDKey{}).(string); ok {
		return v
	}
	return ""
}

func parseContentLength(raw string) int64 {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return -1
	}
	n, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || n < 0 {
		return -1
	}
	return n
}

func parseContentRangeTotal(header string) int64 {
	header = strings.TrimSpace(header)
	slash := strings.LastIndexByte(header, '/')
	if slash < 0 || slash == len(header)-1 {
		return -1
	}
	totalPart := strings.TrimSpace(header[slash+1:])
	if totalPart == "*" {
		return -1
	}
	n, err := strconv.ParseInt(totalPart, 10, 64)
	if err != nil || n < 0 {
		return -1
	}
	return n
}

// ExtractFileName chooses a safe local file name using the priority order:
// Content-Disposition (preferring RFC 5987 filename* over filename), the last
// URL path segment (URL-decoded), and finally "download.bin".
func ExtractFileName(contentDisposition, finalURL string) string {
	if name := parseContentDispositionFileName(contentDisposition); name != "" {
		return SanitizeFileName(name)
	}

	if u, err := url.Parse(finalURL); err == nil && u.Path != "" && !strings.HasSuffix(u.Path, "/") {
		seg := path.Base(u.Path)
		if seg != "" && seg != "." && seg != "/" {
			if decoded, err := url.PathUnescape(seg); err == nil && decoded != "" {
				seg = decoded
			}
			return SanitizeFileName(seg)
		}
	}

	return defaultFileName
}

func parseContentDispositionFileName(cd string) string {
	cd = strings.TrimSpace(cd)
	if cd == "" {
		return ""
	}
	if extName := extractRFC5987FileName(cd); extName != "" {
		return extName
	}
	_, params, err := mime.ParseMediaType(cd)
	if err != nil {
		return ""
	}
	if v, ok := params["filename"]; ok && strings.TrimSpace(v) != "" {
		return v
	}
	return ""
}

func extractRFC5987FileName(cd string) string {
	parts := strings.Split(cd, ";")
	for _, rawPart := range parts[1:] {
		part := strings.TrimSpace(rawPart)
		eq := strings.IndexByte(part, '=')
		if eq <= 0 {
			continue
		}
		if !strings.EqualFold(strings.TrimSpace(part[:eq]), "filename*") {
			continue
		}
		val := strings.Trim(strings.TrimSpace(part[eq+1:]), `"`)
		firstQuote := strings.IndexByte(val, '\'')
		if firstQuote < 0 {
			continue
		}
		rest := val[firstQuote+1:]
		secondQuote := strings.IndexByte(rest, '\'')
		if secondQuote < 0 {
			continue
		}
		charset := strings.ToLower(strings.TrimSpace(val[:firstQuote]))
		if charset != "" && charset != "utf-8" && charset != "utf8" && charset != "iso-8859-1" {
			continue
		}
		decoded, err := url.PathUnescape(rest[secondQuote+1:])
		if err != nil || strings.TrimSpace(decoded) == "" {
			continue
		}
		return decoded
	}
	return ""
}

// SanitizeFileName removes illegal Windows characters and control bytes, strips
// trailing spaces and dots, and prefixes Windows reserved names (CON, PRN, AUX,
// NUL, COM1-9, LPT1-9) with an underscore.
func SanitizeFileName(name string) string {
	var b strings.Builder
	b.Grow(len(name))
	for _, r := range name {
		if r < 0x20 || r == 0x7f {
			continue
		}
		switch r {
		case '\\', '/', ':', '*', '?', '"', '<', '>', '|':
			continue
		default:
			b.WriteRune(r)
		}
	}

	cleaned := strings.TrimRight(strings.TrimSpace(b.String()), " .")
	if cleaned == "" || cleaned == "." || cleaned == ".." {
		return defaultFileName
	}
	if isReservedWindowsName(cleaned) {
		cleaned = "_" + cleaned
	}
	return cleaned
}

func isReservedWindowsName(name string) bool {
	base := name
	if dot := strings.IndexByte(base, '.'); dot >= 0 {
		base = base[:dot]
	}
	switch strings.ToUpper(strings.TrimSpace(base)) {
	case "CON", "PRN", "AUX", "NUL",
		"COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
		"LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9":
		return true
	default:
		return false
	}
}

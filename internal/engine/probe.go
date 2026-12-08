package engine

import (
	"context"
	"errors"
	"fmt"
	"io"
	"mime"
	"net"
	"net/http"
	"net/url"
	"path"
	"strconv"
	"strings"
	"time"
)

const (
	probeTimeout      = 15 * time.Second
	probeHEADTimeout  = 4 * time.Second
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
}

// Probe inspects rawURL using HEAD (following up to 10 redirects) and falls
// back to a ranged GET (bytes=0-0) if HEAD fails or returns 403, 405, or 501.
// The entire probe is bounded by a 15-second timeout through ctx.
func Probe(ctx context.Context, client *http.Client, rawURL string, headers map[string]string) (*ProbeResult, error) {
	if strings.TrimSpace(rawURL) == "" {
		return nil, errors.New("probe: empty URL")
	}

	probeCtx, cancel := context.WithTimeout(ctx, probeTimeout)
	defer cancel()

	httpClient := newProbeClient(client, headers)

	headCtx, headCancel := context.WithTimeout(probeCtx, probeHEADTimeout)
	res, shouldFallback, err := probeHEAD(headCtx, httpClient, rawURL, headers)
	headCancel()
	if err == nil {
		return res, nil
	}
	if !shouldFallback || probeCtx.Err() != nil {
		return nil, err
	}

	return probeRangedGET(probeCtx, httpClient, rawURL, headers)
}

func newProbeClient(base *http.Client, headers map[string]string) *http.Client {
	var c http.Client
	if base != nil {
		c = *base
	} else {
		c = http.Client{
			Transport: &http.Transport{
				Proxy:                 http.ProxyFromEnvironment,
				DialContext:           (&net.Dialer{Timeout: 15 * time.Second, KeepAlive: 30 * time.Second}).DialContext,
				DisableCompression:    true,
				TLSHandshakeTimeout:   15 * time.Second,
				ResponseHeaderTimeout: 15 * time.Second,
			},
		}
	}

	c.CheckRedirect = func(req *http.Request, via []*http.Request) error {
		if len(via) >= probeMaxRedirects {
			return fmt.Errorf("probe: exceeded %d redirects", probeMaxRedirects)
		}
		if len(via) > 0 {
			applyRedirectHeaders(req, via[len(via)-1], headers)
		}
		return nil
	}
	return &c
}

func applyRedirectHeaders(req, prev *http.Request, headers map[string]string) {
	sameOrigin := strings.EqualFold(req.URL.Host, prev.URL.Host) &&
		strings.EqualFold(req.URL.Scheme, prev.URL.Scheme)
	for k, v := range headers {
		if v == "" {
			continue
		}
		lk := strings.ToLower(k)
		if (lk == "cookie" || lk == "authorization") && !sameOrigin {
			continue
		}
		if req.Header.Get(k) == "" {
			req.Header.Set(k, v)
		}
	}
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

	finalURL := rawURL
	if resp.Request != nil && resp.Request.URL != nil {
		finalURL = resp.Request.URL.String()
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

	finalURL := rawURL
	if resp.Request != nil && resp.Request.URL != nil {
		finalURL = resp.Request.URL.String()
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
	}, nil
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

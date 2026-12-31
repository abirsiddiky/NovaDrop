package engine

import (
	"encoding/base64"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"strings"

	"golang.org/x/net/publicsuffix"
)

var sensitiveHeaderSubstrings = []string{
	"token",
	"secret",
	"apikey",
	"api-key",
	"password",
	"session",
	"csrf",
	"xsrf",
	"auth",
}

var forbiddenUserHeaders = map[string]struct{}{
	"content-length":    {},
	"transfer-encoding": {},
	"host":              {},
	"connection":        {},
}

// IsCookieHeader reports whether name is Cookie or Cookie2 (case-insensitive).
func IsCookieHeader(name string) bool {
	lk := strings.ToLower(strings.TrimSpace(name))
	return lk == "cookie" || lk == "cookie2"
}

// IsSensitiveHeader reports whether name carries credentials, cookies, tokens,
// or session material that must be origin-restricted and never persisted in
// plain text.
func IsSensitiveHeader(name string) bool {
	lk := strings.ToLower(strings.TrimSpace(name))
	if lk == "" {
		return false
	}
	switch lk {
	case "authorization", "proxy-authorization", "cookie", "cookie2":
		return true
	}
	for _, sub := range sensitiveHeaderSubstrings {
		if strings.Contains(lk, sub) {
			return true
		}
	}
	return false
}

// HasSensitiveHeaders reports whether headers contains at least one sensitive header.
func HasSensitiveHeaders(headers map[string]string) bool {
	for k, v := range headers {
		if strings.TrimSpace(v) == "" {
			continue
		}
		if IsSensitiveHeader(k) {
			return true
		}
	}
	return false
}

// ValidateHeaders checks user-supplied HTTP headers for control characters
// (CR/LF/NUL), invalid header names, and hop-by-hop/framing headers that user
// input must not override.
func ValidateHeaders(headers map[string]string) error {
	for rawName, val := range headers {
		if strings.ContainsAny(rawName, "\r\n\x00") {
			return fmt.Errorf("invalid header name: contains control characters")
		}
		if strings.ContainsAny(val, "\r\n\x00") {
			return fmt.Errorf("invalid value for header %q: contains newline or control characters", strings.TrimSpace(rawName))
		}
		name := strings.TrimSpace(rawName)
		if name == "" {
			return fmt.Errorf("invalid header name: empty")
		}
		for i := 0; i < len(name); i++ {
			c := name[i]
			if c <= 0x20 || c >= 0x7f || c == ':' {
				return fmt.Errorf("invalid header name %q: contains illegal character", name)
			}
		}
		if _, forbidden := forbiddenUserHeaders[strings.ToLower(name)]; forbidden {
			return fmt.Errorf("header %q is not allowed in custom headers", name)
		}
	}
	return nil
}

// SplitHeaders partitions headers into non-sensitive public headers and
// sensitive credential/cookie headers.
func SplitHeaders(headers map[string]string) (public map[string]string, sensitive map[string]string) {
	if len(headers) == 0 {
		return nil, nil
	}
	for k, v := range headers {
		if strings.TrimSpace(k) == "" {
			continue
		}
		if IsSensitiveHeader(k) {
			if sensitive == nil {
				sensitive = make(map[string]string)
			}
			sensitive[k] = v
		} else {
			if public == nil {
				public = make(map[string]string)
			}
			public[k] = v
		}
	}
	return public, sensitive
}

// MergeHeaders returns a new map containing base with extra applied on top
// (matching keys case-insensitively so duplicates do not accumulate).
func MergeHeaders(base, extra map[string]string) map[string]string {
	if len(base) == 0 && len(extra) == 0 {
		return nil
	}
	out := make(map[string]string, len(base)+len(extra))
	canon := make(map[string]string, len(base)+len(extra))
	for k, v := range base {
		lk := strings.ToLower(strings.TrimSpace(k))
		if lk == "" {
			continue
		}
		out[k] = v
		canon[lk] = k
	}
	for k, v := range extra {
		lk := strings.ToLower(strings.TrimSpace(k))
		if lk == "" {
			continue
		}
		if oldKey, exists := canon[lk]; exists && oldKey != k {
			delete(out, oldKey)
		}
		out[k] = v
		canon[lk] = k
	}
	return out
}

func effectivePort(u *url.URL) string {
	if p := u.Port(); p != "" {
		return p
	}
	switch strings.ToLower(u.Scheme) {
	case "https", "wss":
		return "443"
	case "http", "ws":
		return "80"
	default:
		return ""
	}
}

// SameOrigin reports whether a and b have the exact same scheme, host
// (case-insensitive), and effective port.
func SameOrigin(a, b *url.URL) bool {
	if a == nil || b == nil {
		return false
	}
	return strings.EqualFold(a.Scheme, b.Scheme) &&
		strings.EqualFold(a.Hostname(), b.Hostname()) &&
		effectivePort(a) == effectivePort(b)
}

// RegistrableDomain returns the effective TLD+1 for host using the Public
// Suffix List, or "" for IP addresses, single-label hosts, or public suffixes.
func RegistrableDomain(host string) string {
	h := strings.ToLower(strings.TrimSuffix(strings.TrimSpace(host), "."))
	if h == "" || net.ParseIP(h) != nil {
		return ""
	}
	etld, err := publicsuffix.EffectiveTLDPlusOne(h)
	if err != nil {
		return ""
	}
	return strings.ToLower(etld)
}

// SameRegistrableDomain reports whether hostA and hostB share the same
// non-empty registrable domain under the Public Suffix List.
func SameRegistrableDomain(hostA, hostB string) bool {
	dA := RegistrableDomain(hostA)
	if dA == "" {
		return false
	}
	dB := RegistrableDomain(hostB)
	return dB != "" && dA == dB
}

// CookieDomainMatchesPage reports whether a Netscape cookie domain entry is
// scoped to pageHost (exact host, parent domain of pageHost, or same
// registrable domain). Bare TLDs, empty domains, and unrelated domains return false.
func CookieDomainMatchesPage(cookieDomain, pageHost string) bool {
	page := strings.ToLower(strings.TrimSuffix(strings.TrimSpace(pageHost), "."))
	dom := strings.ToLower(strings.TrimSuffix(strings.TrimSpace(cookieDomain), "."))
	if page == "" || dom == "" || dom == "." {
		return false
	}
	trimmed := strings.TrimPrefix(dom, ".")
	if trimmed == "" {
		return false
	}
	if page == trimmed {
		return true
	}
	// If pageHost is an IP address, only an exact match is allowed.
	if net.ParseIP(page) != nil || net.ParseIP(trimmed) != nil {
		return false
	}
	// Reject bare public suffixes like ".com" or ".co.uk".
	domETLD := RegistrableDomain(trimmed)
	if domETLD == "" {
		return false
	}
	pageETLD := RegistrableDomain(page)
	if pageETLD == "" {
		return false
	}
	return domETLD == pageETLD
}

// AllowSensitiveHeader decides whether headerName from origin may be sent to
// target, given whether any HTTPS->HTTP downgrade occurred along the chain.
func AllowSensitiveHeader(origin, target *url.URL, headerName string, downgraded bool) bool {
	if origin == nil || target == nil || downgraded {
		return false
	}
	if strings.EqualFold(origin.Scheme, "https") && !strings.EqualFold(target.Scheme, "https") {
		return false
	}
	if SameOrigin(origin, target) {
		return true
	}
	if IsCookieHeader(headerName) &&
		strings.EqualFold(origin.Scheme, "https") &&
		strings.EqualFold(target.Scheme, "https") &&
		SameRegistrableDomain(origin.Hostname(), target.Hostname()) {
		return true
	}
	return false
}

// FilterHeadersForTarget returns the subset of headers permitted when sending a
// request to targetURL for a download whose original URL is originURL.
func FilterHeadersForTarget(originURL, targetURL string, headers map[string]string, downgraded bool) map[string]string {
	if len(headers) == 0 {
		return nil
	}
	if strings.TrimSpace(targetURL) == "" {
		targetURL = originURL
	}
	origU, errOrig := url.Parse(strings.TrimSpace(originURL))
	targU, errTarg := url.Parse(strings.TrimSpace(targetURL))

	out := make(map[string]string, len(headers))
	for k, v := range headers {
		if strings.TrimSpace(k) == "" {
			continue
		}
		if !IsSensitiveHeader(k) {
			out[k] = v
			continue
		}
		if errOrig == nil && errTarg == nil && AllowSensitiveHeader(origU, targU, k, downgraded) {
			out[k] = v
		}
	}
	return out
}

// HasSchemeDowngrade reports whether any hop across via -> next downgraded from
// https to a non-https scheme.
func HasSchemeDowngrade(via []*http.Request, next *http.Request) bool {
	seenHTTPS := false
	for _, r := range via {
		if r == nil || r.URL == nil {
			continue
		}
		if strings.EqualFold(r.URL.Scheme, "https") {
			seenHTTPS = true
		} else if seenHTTPS {
			return true
		}
	}
	if next != nil && next.URL != nil && seenHTTPS && !strings.EqualFold(next.URL.Scheme, "https") {
		return true
	}
	return false
}

// ApplyRedirectHeaderPolicy enforces NovaDrop's redirect header policy on req
// given prior hops via and optional original custom headers.
//
// Rules enforced:
//  1. Non-sensitive headers propagate across redirects.
//  2. Sensitive headers are stripped unless AllowSensitiveHeader permits them
//     for (via[0].URL -> req.URL) with no scheme downgrade.
//  3. Once a sensitive header has been stripped on an earlier hop (i.e. it is
//     absent from via[len(via)-1].Header), it is never resurrected on a later
//     hop even if the redirect chain bounces back to the origin.
//  4. Cookie / Cookie2 are preserved across same-site HTTPS sibling redirects
//     when they were still present on the previous hop and no downgrade happened.
func ApplyRedirectHeaderPolicy(req *http.Request, via []*http.Request, originalHeaders map[string]string) {
	if req == nil || req.URL == nil || len(via) == 0 || via[0] == nil || via[0].URL == nil {
		return
	}
	origin := via[0].URL
	prev := via[len(via)-1]
	downgraded := HasSchemeDowngrade(via, req)

	// Re-apply non-sensitive custom headers if not already present.
	for k, v := range originalHeaders {
		if strings.TrimSpace(k) == "" || v == "" || IsSensitiveHeader(k) {
			continue
		}
		if req.Header.Get(k) == "" {
			req.Header.Set(k, v)
		}
	}

	// Audit every header currently on req.Header (Go's net/http copies from via[0]).
	for k := range req.Header {
		if !IsSensitiveHeader(k) {
			continue
		}
		hadOnPrev := prev != nil && len(prev.Header.Values(k)) > 0
		if !hadOnPrev || !AllowSensitiveHeader(origin, req.URL, k, downgraded) {
			req.Header.Del(k)
		}
	}

	// Go's stdlib strips Cookie/Cookie2 before calling CheckRedirect when hosts
	// differ (even for same-site HTTPS sibling hosts). Re-attach them from prev
	// ONLY when they survived every previous hop and the policy permits them.
	if prev != nil {
		for _, ck := range []string{"Cookie", "Cookie2"} {
			if len(req.Header.Values(ck)) > 0 {
				continue
			}
			vals := prev.Header.Values(ck)
			if len(vals) == 0 {
				continue
			}
			if AllowSensitiveHeader(origin, req.URL, ck, downgraded) {
				for _, v := range vals {
					req.Header.Add(ck, v)
				}
			}
		}
	}
}

// NewPolicyCheckRedirect builds a reusable http.Client CheckRedirect hook that
// bounds redirect hops and enforces ApplyRedirectHeaderPolicy on every hop.
func NewPolicyCheckRedirect(
	maxRedirects int,
	originalHeaders map[string]string,
	onHop func(req *http.Request, via []*http.Request),
) func(req *http.Request, via []*http.Request) error {
	if maxRedirects <= 0 {
		maxRedirects = probeMaxRedirects
	}
	return func(req *http.Request, via []*http.Request) error {
		if len(via) >= maxRedirects {
			return fmt.Errorf("stopped after %d redirects", maxRedirects)
		}
		ApplyRedirectHeaderPolicy(req, via, originalHeaders)
		if onHop != nil {
			onHop(req, via)
		}
		return nil
	}
}

// ExtractAndStripURLUserinfo removes any user:pass@ component from rawURL and
// returns the cleaned URL along with an equivalent HTTP Basic Authorization
// header value (if userinfo was present).
func ExtractAndStripURLUserinfo(rawURL string) (cleanURL string, authHeader string, hadUserinfo bool, err error) {
	trimmed := strings.TrimSpace(rawURL)
	if trimmed == "" {
		return "", "", false, nil
	}
	u, parseErr := url.Parse(trimmed)
	if parseErr != nil {
		return "", "", false, parseErr
	}
	if u.User == nil {
		return trimmed, "", false, nil
	}
	user := u.User.Username()
	pass, _ := u.User.Password()
	token := base64.StdEncoding.EncodeToString([]byte(user + ":" + pass))
	u.User = nil
	return u.String(), "Basic " + token, true, nil
}

// StripURLUserinfo returns rawURL with any embedded userinfo removed.
func StripURLUserinfo(rawURL string) string {
	clean, _, _, err := ExtractAndStripURLUserinfo(rawURL)
	if err != nil {
		return rawURL
	}
	return clean
}

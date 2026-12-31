// Package redact sanitizes URLs, proxy strings, headers, and error/log text so
// credentials, cookies, tokens, and proxy passwords never appear in logs,
// traces, events, or user-facing errors.
package redact

import (
	"net/url"
	"regexp"
	"strings"
)

const placeholder = "[REDACTED]"

var (
	reURLUserinfo   = regexp.MustCompile(`([a-zA-Z][a-zA-Z0-9+.-]*://)([^/\s@]+)@`)
	reQuerySecret   = regexp.MustCompile(`(?i)([?&](?:[^=&\s"']*(?:token|secret|apikey|api[-_]key|password|passwd|pwd|auth|session|cookie|credential|signature|sig)[^=&\s"']*)=)([^&#\s"']+)`)
	reHeaderSecret  = regexp.MustCompile(`(?i)\b((?:Proxy-)?Authorization|Cookie2?)\s*:\s*[^\r\n"]+`)
	reSensitiveKey  = []string{"token", "secret", "apikey", "api-key", "api_key", "password", "passwd", "pwd", "auth", "session", "cookie", "credential", "signature", "sig"}
)

// URL returns raw with any embedded userinfo removed and secret-like query
// parameter values replaced with [REDACTED]. Non-secret query parameters are
// preserved.
func URL(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return ""
	}
	u, err := url.Parse(trimmed)
	if err != nil || u.Host == "" {
		return Text(trimmed)
	}
	u.User = nil
	if u.RawQuery != "" {
		u.RawQuery = redactRawQuery(u.RawQuery)
	}
	return u.String()
}

func redactRawQuery(rawQuery string) string {
	parts := strings.Split(rawQuery, "&")
	changed := false
	for i, part := range parts {
		if part == "" {
			continue
		}
		k, v, hasEq := strings.Cut(part, "=")
		if !hasEq || v == "" {
			continue
		}
		decodedKey, err := url.QueryUnescape(k)
		if err != nil {
			decodedKey = k
		}
		if isSecretQueryKey(decodedKey) {
			parts[i] = k + "=" + placeholder
			changed = true
		}
	}
	if !changed {
		return rawQuery
	}
	return strings.Join(parts, "&")
}

func isSecretQueryKey(key string) bool {
	lk := strings.ToLower(strings.TrimSpace(key))
	if lk == "" {
		return false
	}
	for _, sub := range reSensitiveKey {
		if strings.Contains(lk, sub) {
			return true
		}
	}
	return false
}

// ProxyURL strips any user:password@ component from a proxy setting string
// while preserving "none", "system", and host:port formats.
func ProxyURL(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" || strings.EqualFold(trimmed, "none") || strings.EqualFold(trimmed, "system") {
		return trimmed
	}
	hadScheme := strings.Contains(trimmed, "://")
	parseInput := trimmed
	if !hadScheme {
		parseInput = "http://" + trimmed
	}
	u, err := url.Parse(parseInput)
	if err != nil || u.Host == "" {
		return Text(trimmed)
	}
	u.User = nil
	if !hadScheme {
		return strings.TrimPrefix(u.String(), "http://")
	}
	return u.String()
}

// Text redacts URL userinfo, secret-like query parameter values, and inline
// Authorization/Cookie header values from arbitrary log or error strings.
func Text(s string) string {
	if s == "" {
		return ""
	}
	out := reURLUserinfo.ReplaceAllString(s, "${1}")
	out = reQuerySecret.ReplaceAllString(out, "${1}"+placeholder)
	out = reHeaderSecret.ReplaceAllString(out, "${1}: "+placeholder)
	return out
}

// Error returns the redacted string representation of err, or "" if err is nil.
func Error(err error) string {
	if err == nil {
		return ""
	}
	return Text(err.Error())
}

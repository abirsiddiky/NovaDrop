package redact

import (
	"errors"
	"strings"
	"testing"
)

func TestRedactURLAndText(t *testing.T) {
	got := URL("https://alice:CANARY-PW@example.com/file.zip?v=1&access_token=CANARY-TOK&lang=en")
	if strings.Contains(got, "CANARY-PW") || strings.Contains(got, "alice") {
		t.Fatalf("URL userinfo leaked: %q", got)
	}
	if strings.Contains(got, "CANARY-TOK") {
		t.Fatalf("URL token leaked: %q", got)
	}
	if !strings.Contains(got, "v=1") || !strings.Contains(got, "lang=en") {
		t.Fatalf("non-secret query params unexpectedly removed: %q", got)
	}

	proxy := ProxyURL("http://proxyuser:CANARY-PROXYPW-5d2e@proxy.example.test:8080")
	if proxy != "http://proxy.example.test:8080" {
		t.Fatalf("ProxyURL = %q, want http://proxy.example.test:8080", proxy)
	}
	if got := ProxyURL("proxyuser:CANARY-PROXYPW-5d2e@proxy.example.test:8080"); got != "proxy.example.test:8080" {
		t.Fatalf("ProxyURL bare = %q, want proxy.example.test:8080", got)
	}

	errTxt := Error(errors.New(`Get "https://u:CANARY-PW@a.example.test/x?token=CANARY-TOK": Authorization: Bearer CANARY-AUTH-7f3a`))
	for _, canary := range []string{"CANARY-PW", "CANARY-TOK", "CANARY-AUTH-7f3a"} {
		if strings.Contains(errTxt, canary) {
			t.Fatalf("Error text leaked %q: %s", canary, errTxt)
		}
	}
}

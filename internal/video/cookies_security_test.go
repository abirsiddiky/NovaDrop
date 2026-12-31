package video

import (
	"os"
	"strings"
	"testing"
)

func TestWriteTempNetscapeCookiesDomainScoping(t *testing.T) {
	rawJar := strings.Join([]string{
		"# Netscape HTTP Cookie File",
		".youtube.com\tTRUE\t/\tTRUE\t0\tSAPISID\tKEEP-YT-1",
		"www.youtube.com\tFALSE\t/\tTRUE\t0\tPREF\tKEEP-YT-2",
		".evil.test\tTRUE\t/\tTRUE\t0\tSID\tDROP-EVIL",
		".com\tTRUE\t/\tTRUE\t0\tBAD\tDROP-TLD",
		"\tFALSE\t/\tFALSE\t0\tEMPTY\tDROP-EMPTY",
		".\tTRUE\t/\tFALSE\t0\tDOT\tDROP-DOT",
	}, "\n")

	p, err := writeTempNetscapeCookies("https://www.youtube.com/watch?v=abc123", rawJar)
	if err != nil {
		t.Fatalf("writeTempNetscapeCookies: %v", err)
	}
	defer os.Remove(p)

	raw, err := os.ReadFile(p)
	if err != nil {
		t.Fatalf("read temp cookie file: %v", err)
	}
	text := string(raw)
	if !strings.Contains(text, "KEEP-YT-1") || !strings.Contains(text, "KEEP-YT-2") {
		t.Fatalf("expected youtube cookies kept, got:\n%s", text)
	}
	for _, forbidden := range []string{"DROP-EVIL", "DROP-TLD", "DROP-EMPTY", "DROP-DOT"} {
		if strings.Contains(text, forbidden) {
			t.Fatalf("cookie file leaked cross-domain or invalid entry %s:\n%s", forbidden, text)
		}
	}

	// If no entry matches the page domain, return an error and do not leave a temp file.
	p2, err := writeTempNetscapeCookies("https://vimeo.com/12345", ".evil.test\tTRUE\t/\tTRUE\t0\tSID\tDROP-EVIL\n")
	if err == nil {
		_ = os.Remove(p2)
		t.Fatal("expected error when no cookies match page domain")
	}

	// HTTP Cookie header format should only emit domain-scoped entries and skip CRLF.
	p3, err := writeTempNetscapeCookies("https://www.example.test/video", "a=1; b=2\r\ninjected=bad")
	if err != nil {
		t.Fatalf("writeTempNetscapeCookies header mode: %v", err)
	}
	defer os.Remove(p3)
	raw3, _ := os.ReadFile(p3)
	if !strings.Contains(string(raw3), "www.example.test\tFALSE\t/\tTRUE\t0\ta\t1") {
		t.Fatalf("unexpected header-mode cookie content:\n%s", string(raw3))
	}
	if strings.Contains(string(raw3), "injected=bad") {
		t.Fatalf("CRLF-injected cookie was not rejected:\n%s", string(raw3))
	}
}

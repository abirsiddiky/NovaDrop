package engine

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
)

func TestProbe_HEADOK(t *testing.T) {
	var (
		mu                               sync.Mutex
		gotUA, gotReferer, gotCookie     string
	)

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/redirect" {
			http.Redirect(w, r, "/files/archive%202026.zip", http.StatusFound)
			return
		}
		if r.Method != http.MethodHead && r.Method != http.MethodGet {
			t.Errorf("expected HEAD or GET request, got %s", r.Method)
			w.WriteHeader(http.StatusMethodNotAllowed)
			return
		}
		mu.Lock()
		gotUA = r.Header.Get("User-Agent")
		gotReferer = r.Header.Get("Referer")
		gotCookie = r.Header.Get("Cookie")
		mu.Unlock()

		w.Header().Set("Accept-Ranges", "bytes")
		w.Header().Set("ETag", `"etag-abc"`)
		w.Header().Set("Last-Modified", "Mon, 02 Jan 2026 15:04:05 GMT")
		w.Header().Set("Content-Type", "application/zip")
		if r.Method == http.MethodGet && r.Header.Get("Range") == "bytes=0-0" {
			w.Header().Set("Content-Range", "bytes 0-0/987654321")
			w.Header().Set("Content-Length", "1")
			w.WriteHeader(http.StatusPartialContent)
			_, _ = w.Write([]byte{'P'})
			return
		}
		w.Header().Set("Content-Length", "987654321")
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	headers := map[string]string{
		"User-Agent": "NovaDrop-Test/1.0",
		"Referer":    "https://example.com/downloads",
		"Cookie":     "session=xyz",
	}

	res, err := Probe(context.Background(), srv.Client(), srv.URL+"/redirect", headers)
	if err != nil {
		t.Fatalf("Probe returned error: %v", err)
	}

	if res.FinalURL != srv.URL+"/files/archive%202026.zip" {
		t.Errorf("FinalURL = %q, want %q", res.FinalURL, srv.URL+"/files/archive%202026.zip")
	}
	if res.FileName != "archive 2026.zip" {
		t.Errorf("FileName = %q, want %q", res.FileName, "archive 2026.zip")
	}
	if res.TotalSize != 987654321 {
		t.Errorf("TotalSize = %d, want 987654321", res.TotalSize)
	}
	if !res.AcceptRanges {
		t.Errorf("AcceptRanges = false, want true")
	}
	if res.ETag != `"etag-abc"` {
		t.Errorf("ETag = %q, want %q", res.ETag, `"etag-abc"`)
	}
	if res.LastModified != "Mon, 02 Jan 2026 15:04:05 GMT" {
		t.Errorf("LastModified = %q", res.LastModified)
	}
	if res.ContentType != "application/zip" {
		t.Errorf("ContentType = %q", res.ContentType)
	}
	mu.Lock()
	ua, ref, ck := gotUA, gotReferer, gotCookie
	mu.Unlock()
	if ua != headers["User-Agent"] || ref != headers["Referer"] || ck != headers["Cookie"] {
		t.Errorf("headers not preserved across redirect: ua=%q ref=%q cookie=%q", ua, ref, ck)
	}
}

func TestProbe_HEADBlockedFallbackRangedGET(t *testing.T) {
	statuses := []int{
		http.StatusForbidden,
		http.StatusMethodNotAllowed,
		http.StatusNotImplemented,
	}

	for _, headStatus := range statuses {
		t.Run(http.StatusText(headStatus), func(t *testing.T) {
			var sawHEAD, sawRangedGET atomic.Bool

			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Method == http.MethodHead {
					sawHEAD.Store(true)
					w.WriteHeader(headStatus)
					return
				}
				if r.Method == http.MethodGet && r.Header.Get("Range") == "bytes=0-0" {
					sawRangedGET.Store(true)
					w.Header().Set("Content-Range", "bytes 0-0/12345")
					w.Header().Set("Content-Length", "1")
					w.Header().Set("Content-Type", "application/octet-stream")
					w.Header().Set("ETag", `"fallback-1"`)
					w.WriteHeader(http.StatusPartialContent)
					_, _ = w.Write([]byte{'A'})
					return
				}
				w.WriteHeader(http.StatusBadRequest)
			}))
			defer srv.Close()

			res, err := Probe(context.Background(), srv.Client(), srv.URL+"/data.bin", nil)
			if err != nil {
				t.Fatalf("Probe failed: %v", err)
			}
			if !sawRangedGET.Load() {
				t.Fatalf("expected ranged GET to succeed: sawHEAD=%v sawRangedGET=%v", sawHEAD.Load(), sawRangedGET.Load())
			}
			if !res.AcceptRanges {
				t.Errorf("AcceptRanges = false, want true")
			}
			if res.TotalSize != 12345 {
				t.Errorf("TotalSize = %d, want 12345", res.TotalSize)
			}
			if res.FileName != "data.bin" {
				t.Errorf("FileName = %q, want data.bin", res.FileName)
			}
		})
	}
}

func TestProbe_ContentDispositionFilenameStarUTF8(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Disposition", `attachment; filename="fallback.pdf"; filename*=UTF-8''caf%C3%A9%20%E6%97%A5%E6%9C%AC%E8%AA%9E.pdf`)
		w.Header().Set("Content-Length", "4096")
		w.Header().Set("Accept-Ranges", "bytes")
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	res, err := Probe(context.Background(), srv.Client(), srv.URL+"/download?id=42", nil)
	if err != nil {
		t.Fatalf("Probe failed: %v", err)
	}
	want := "café 日本語.pdf"
	if res.FileName != want {
		t.Errorf("FileName = %q, want %q", res.FileName, want)
	}
}

func TestProbe_SanitizeIllegalAndReservedNames(t *testing.T) {
	tests := []struct {
		name string
		cd   string
		url  string
		want string
	}{
		{
			name: "illegal windows characters",
			cd:   `attachment; filename="bad\name/with:illegal*chars?\"<>|.txt"`,
			url:  "https://example.com/ignored",
			want: "badnamewithillegalchars.txt",
		},
		{
			name: "trailing spaces and dots",
			cd:   `attachment; filename="report.pdf . . "`,
			url:  "https://example.com/ignored",
			want: "report.pdf",
		},
		{
			name: "reserved CON",
			cd:   `attachment; filename="CON"`,
			url:  "https://example.com/ignored",
			want: "_CON",
		},
		{
			name: "reserved nul with extension lowercase",
			cd:   `attachment; filename="nul.txt"`,
			url:  "https://example.com/ignored",
			want: "_nul.txt",
		},
		{
			name: "reserved COM1",
			cd:   `attachment; filename="COM1.log"`,
			url:  "https://example.com/ignored",
			want: "_COM1.log",
		},
		{
			name: "reserved LPT9",
			cd:   `attachment; filename="lpt9.bin"`,
			url:  "https://example.com/ignored",
			want: "_lpt9.bin",
		},
		{
			name: "fallback download.bin when URL has trailing slash",
			cd:   "",
			url:  "https://example.com/files/",
			want: "download.bin",
		},
		{
			name: "fallback download.bin when all chars illegal",
			cd:   `attachment; filename=":::???..."`,
			url:  "https://example.com/files/",
			want: "download.bin",
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			got := ExtractFileName(tc.cd, tc.url)
			if got != tc.want {
				t.Errorf("ExtractFileName(%q, %q) = %q, want %q", tc.cd, tc.url, got, tc.want)
			}
		})
	}
}

package main

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"testing"
)

func TestNativeFramingRoundTripAndSizeLimit(t *testing.T) {
	var buf bytes.Buffer
	want := map[string]any{"ok": true, "action": "handled"}
	if err := writeNativeMessage(&buf, want); err != nil {
		t.Fatalf("writeNativeMessage: %v", err)
	}

	gotRaw, err := readNativeMessage(&buf)
	if err != nil {
		t.Fatalf("readNativeMessage: %v", err)
	}
	var got map[string]any
	if err := json.Unmarshal(gotRaw, &got); err != nil {
		t.Fatalf("unmarshal: %v", err)
	}
	if got["ok"] != true || got["action"] != "handled" {
		t.Fatalf("unexpected round-trip payload: %+v", got)
	}

	// Reject any message over 1 MiB.
	var oversized bytes.Buffer
	var hdr [4]byte
	binary.LittleEndian.PutUint32(hdr[:], MaxNativeMessageBytes+1)
	oversized.Write(hdr[:])
	if _, err := readNativeMessage(&oversized); !errors.Is(err, ErrMessageTooLarge) {
		t.Fatalf("expected ErrMessageTooLarge, got %v", err)
	}
}

func TestServeStdio_PingCaptureAndUnreachable(t *testing.T) {
	const token = "nmhost-test-token"
	var sawCapture bool
	var sawCookie string

	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-Auth-Token") != token {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/api/v1/health":
			_ = json.NewEncoder(w).Encode(map[string]any{"ok": true, "version": "0.4.0"})
		case "/api/v1/settings":
			_ = json.NewEncoder(w).Encode(map[string]any{"minCaptureSizeKB": 512})
		case "/api/v1/extension/hello":
			var body map[string]any
			_ = json.NewDecoder(r.Body).Decode(&body)
			_ = json.NewEncoder(w).Encode(map[string]any{
				"ok":       true,
				"version":  "0.4.0",
				"settings": map[string]any{"browserCaptureEnabled": true, "minCaptureSizeKB": 512},
				"browsers": []map[string]any{
					{"browser": body["browser"], "connected": true, "version": body["version"]},
				},
			})
		case "/api/v1/capture":
			sawCapture = true
			var body map[string]any
			_ = json.NewDecoder(r.Body).Decode(&body)
			if hdrs, ok := body["headers"].(map[string]any); ok {
				sawCookie, _ = hdrs["Cookie"].(string)
			}
			_ = json.NewEncoder(w).Encode(map[string]any{"action": "handled"})
		case "/api/v1/video/detected":
			_ = json.NewEncoder(w).Encode(map[string]any{"ok": true, "requestId": "req-vid-1"})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer ts.Close()

	u, _ := url.Parse(ts.URL)
	port, _ := strconv.Atoi(u.Port())

	dataDir := t.TempDir()
	infoBytes, _ := json.Marshal(daemonInfo{Port: port, Token: token, PID: os.Getpid()})
	if err := os.WriteFile(filepath.Join(dataDir, "daemon.json"), infoBytes, 0o600); err != nil {
		t.Fatal(err)
	}

	var inBuf bytes.Buffer
	_ = writeNativeMessage(&inBuf, map[string]any{"type": "ping"})
	_ = writeNativeMessage(&inBuf, map[string]any{
		"type":    "hello",
		"browser": "edge",
		"version": "0.4.0",
	})
	_ = writeNativeMessage(&inBuf, map[string]any{
		"type":     "capture",
		"url":      "https://example.com/file.zip",
		"fileName": "file.zip",
		"size":     2048000,
		"cookies":  "sid=abc",
	})
	_ = writeNativeMessage(&inBuf, map[string]any{
		"type":    "video_analyze",
		"pageUrl": "https://www.youtube.com/watch?v=Bzm2XpYwsGM",
		"title":   "Test Video",
		"browser": "chrome",
		"cookies": "SECRET_YT_COOKIE_12345",
	})

	var outBuf bytes.Buffer
	bridge := newDaemonBridge(dataDir)
	bridge.spawnAttempted = true
	if err := serveStdio(&inBuf, &outBuf, bridge); err != nil {
		t.Fatalf("serveStdio: %v", err)
	}

	// Read ping reply.
	raw1, err := readNativeMessage(&outBuf)
	if err != nil {
		t.Fatalf("read ping reply: %v", err)
	}
	var r1 map[string]any
	_ = json.Unmarshal(raw1, &r1)
	if r1["ok"] != true || r1["version"] != "0.4.0" {
		t.Fatalf("unexpected ping reply: %+v", r1)
	}

	// Read hello reply.
	rawHello, err := readNativeMessage(&outBuf)
	if err != nil {
		t.Fatalf("read hello reply: %v", err)
	}
	var rHello map[string]any
	_ = json.Unmarshal(rawHello, &rHello)
	if rHello["ok"] != true || rHello["settings"] == nil {
		t.Fatalf("unexpected hello reply: %+v", rHello)
	}

	// Read capture reply.
	raw2, err := readNativeMessage(&outBuf)
	if err != nil {
		t.Fatalf("read capture reply: %v", err)
	}
	var r2 map[string]any
	_ = json.Unmarshal(raw2, &r2)
	if r2["ok"] != true || r2["action"] != "handled" || !sawCapture || sawCookie != "sid=abc" {
		t.Fatalf("unexpected capture reply=%+v sawCapture=%v cookie=%q", r2, sawCapture, sawCookie)
	}

	// Read video_analyze reply (must route to /api/v1/video/detected and return requestId immediately).
	rawVid, err := readNativeMessage(&outBuf)
	if err != nil {
		t.Fatalf("read video_analyze reply: %v", err)
	}
	var rVid map[string]any
	_ = json.Unmarshal(rawVid, &rVid)
	if rVid["ok"] != true || rVid["requestId"] != "req-vid-1" {
		t.Fatalf("unexpected video_analyze reply: %+v", rVid)
	}

	// Verify nmhost.log recorded the route/status/duration and NEVER logged the cookie secret.
	logBytes, err := os.ReadFile(filepath.Join(dataDir, "logs", "nmhost.log"))
	if err != nil {
		t.Fatalf("read nmhost.log: %v", err)
	}
	logText := string(logBytes)
	if !bytes.Contains(logBytes, []byte("route=/api/v1/video/detected status=200")) {
		t.Fatalf("expected /api/v1/video/detected log line, got:\n%s", logText)
	}
	if bytes.Contains(logBytes, []byte("SECRET_YT_COOKIE_12345")) {
		t.Fatalf("nmhost.log leaked cookies:\n%s", logText)
	}

	// Unreachable daemon returns {"ok":false,"error":"daemon_unreachable"}.
	deadBridge := newDaemonBridge(t.TempDir())
	deadBridge.spawnAttempted = true
	res := handlePing(deadBridge)
	if res["ok"] != false || res["error"] != "daemon_unreachable" {
		t.Fatalf("expected daemon_unreachable, got %+v", res)
	}
}

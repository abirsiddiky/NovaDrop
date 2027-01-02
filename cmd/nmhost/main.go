package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"time"

	"novadrop/internal/trace"
)

// version is injected at build time via -ldflags "-X main.version=...".
var version = "1.0.1"

type inboundMessage struct {
	Type       string            `json:"type"`
	Browser    string            `json:"browser,omitempty"`
	Version    string            `json:"version,omitempty"`
	URL        string            `json:"url,omitempty"`
	FinalURL   string            `json:"finalUrl,omitempty"`
	PageURL    string            `json:"pageUrl,omitempty"`
	FormatID   string            `json:"formatId,omitempty"`
	Title      string            `json:"title,omitempty"`
	Headers    map[string]string `json:"headers,omitempty"`
	FileName   string            `json:"fileName,omitempty"`
	Size       int64             `json:"size,omitempty"`
	TotalBytes int64             `json:"totalBytes,omitempty"`
	Mime       string            `json:"mime,omitempty"`
	Referer    string            `json:"referer,omitempty"`
	Cookies    string            `json:"cookies,omitempty"`
	Links                []inboundLink     `json:"links,omitempty"`
	StartNow             bool              `json:"startNow,omitempty"`
	ExtDownloadCreatedMs int64             `json:"extDownloadCreatedMs,omitempty"`
}

type inboundLink struct {
	URL      string            `json:"url"`
	FileName string            `json:"fileName,omitempty"`
	Referer  string            `json:"referer,omitempty"`
	Cookies  string            `json:"cookies,omitempty"`
	Headers  map[string]string `json:"headers,omitempty"`
}

func main() {
	registerFlag := flag.Bool("register", false, "write native messaging manifests and register with browsers")
	unregisterFlag := flag.Bool("unregister", false, "remove native messaging manifests and browser registrations")
	statusFlag := flag.Bool("status", false, "print native messaging host registration status")
	jsonFlag := flag.Bool("json", false, "output --status as JSON")
	extID := flag.String("extension-id", ChromiumExtensionID, "Chromium extension ID to allow")
	dataDir := flag.String("data-dir", "", "optional override for NovaDrop data directory")
	showVersion := flag.Bool("version", false, "print nmhost version and exit")
	flag.Parse()

	if *showVersion {
		fmt.Printf("nmhost %s\n", version)
		return
	}

	if *statusFlag {
		if err := printHostStatus(*jsonFlag); err != nil {
			fmt.Fprintf(os.Stderr, "nmhost --status failed: %v\n", err)
			os.Exit(1)
		}
		return
	}

	if *registerFlag {
		if err := registerHost(*extID, *dataDir); err != nil {
			fmt.Fprintf(os.Stderr, "nmhost --register failed: %v\n", err)
			os.Exit(1)
		}
		return
	}
	if *unregisterFlag {
		if err := unregisterHost(*dataDir); err != nil {
			fmt.Fprintf(os.Stderr, "nmhost --unregister failed: %v\n", err)
			os.Exit(1)
		}
		return
	}

	bridge := newDaemonBridge(*dataDir)
	if err := serveStdio(os.Stdin, os.Stdout, bridge); err != nil {
		os.Exit(1)
	}
}

func serveStdio(in io.Reader, out io.Writer, bridge *daemonBridge) error {
	for {
		raw, err := readNativeMessage(in)
		if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
			return nil
		}
		if err != nil {
			_ = writeNativeMessage(out, map[string]any{
				"ok":    false,
				"error": err.Error(),
			})
			return err
		}

		reply := handleInboundRaw(raw, bridge)
		if err := writeNativeMessage(out, reply); err != nil {
			return err
		}
	}
}

func handleInboundRaw(raw []byte, bridge *daemonBridge) map[string]any {
	var msg inboundMessage
	if err := json.Unmarshal(raw, &msg); err != nil {
		return map[string]any{"ok": false, "error": "invalid_json"}
	}

	switch msg.Type {
	case "ping":
		return handlePing(bridge)
	case "hello":
		return handleHello(msg, bridge)
	case "capture":
		return handleCapture(msg, bridge)
	case "video_analyze", "video_detected":
		return handleVideoAnalyze(msg, bridge)
	case "video_formats":
		return handleVideoFormats(msg, bridge)
	case "video_download":
		return handleVideoDownload(msg, bridge)
	case "add_links":
		return handleAddLinks(msg, bridge)
	default:
		bridge.logger.LogRoute(msg.Type, "-", 0, 0, "unknown_message_type")
		return map[string]any{"ok": false, "error": "unknown_message_type"}
	}
}

func mapBridgeError(err error) string {
	if errors.Is(err, errRequestTimeout) {
		return "request_timeout"
	}
	return "daemon_unreachable"
}

func handlePing(bridge *daemonBridge) map[string]any {
	t0 := time.Now()
	status, health, err := bridge.doJSON(http.MethodGet, "/api/v1/health", nil)
	if err != nil || status != http.StatusOK {
		errText := ""
		if err != nil {
			errText = err.Error()
		} else {
			errText = fmt.Sprintf("http_%d", status)
		}
		bridge.logger.LogRoute("ping", "/api/v1/health", status, time.Since(t0), errText)
		return map[string]any{"ok": false, "error": mapBridgeError(err), "detail": errText}
	}
	bridge.logger.LogRoute("ping", "/api/v1/health", status, time.Since(t0), "")
	reply := map[string]any{
		"ok":      true,
		"version": health["version"],
	}
	if sStatus, settings, err := bridge.doJSON(http.MethodGet, "/api/v1/settings", nil); err == nil && sStatus == http.StatusOK {
		reply["settings"] = settings
	}
	return reply
}

func handleHello(msg inboundMessage, bridge *daemonBridge) map[string]any {
	t0 := time.Now()
	payload := map[string]any{
		"browser": strings.TrimSpace(msg.Browser),
		"version": strings.TrimSpace(msg.Version),
	}
	status, res, err := bridge.doJSON(http.MethodPost, "/api/v1/extension/hello", payload)
	if err != nil {
		bridge.logger.LogRoute("hello", "/api/v1/extension/hello", status, time.Since(t0), err.Error())
		return map[string]any{"ok": false, "error": mapBridgeError(err), "detail": err.Error()}
	}
	if status < 200 || status >= 300 {
		apiErr := extractAPIError(res, status)
		bridge.logger.LogRoute("hello", "/api/v1/extension/hello", status, time.Since(t0), apiErr)
		return map[string]any{"ok": false, "error": apiErr, "status": status}
	}
	bridge.logger.LogRoute("hello", "/api/v1/extension/hello", status, time.Since(t0), "")
	reply := map[string]any{
		"ok":      true,
		"version": res["version"],
	}
	if settings, ok := res["settings"]; ok {
		reply["settings"] = settings
	}
	if browsers, ok := res["browsers"]; ok {
		reply["browsers"] = browsers
	}
	return reply
}

func handleCapture(msg inboundMessage, bridge *daemonBridge) map[string]any {
	t0 := time.Now()
	headers := mergeBrowserHeaders(msg.Headers, msg.Referer, msg.Cookies)
	size := msg.Size
	if size <= 0 && msg.TotalBytes > 0 {
		size = msg.TotalBytes
	}
	payload := map[string]any{
		"url":      msg.URL,
		"finalUrl": msg.FinalURL,
		"headers":  headers,
		"fileName": msg.FileName,
		"size":     size,
		"mime":     msg.Mime,
		"referer":  msg.Referer,
		"source":   "browser",
	}

	status, res, err := bridge.doJSON(http.MethodPost, "/api/v1/capture", payload)
	if err != nil {
		bridge.logger.LogRoute("capture", "/api/v1/capture", status, time.Since(t0), err.Error())
		return map[string]any{"ok": false, "error": mapBridgeError(err), "detail": err.Error()}
	}
	if status < 200 || status >= 300 {
		apiErr := extractAPIError(res, status)
		bridge.logger.LogRoute("capture", "/api/v1/capture", status, time.Since(t0), apiErr)
		return map[string]any{"ok": false, "error": apiErr, "status": status}
	}
	bridge.logger.LogRoute("capture", "/api/v1/capture", status, time.Since(t0), "")
	if msg.ExtDownloadCreatedMs > 0 {
		capID, _ := res["captureId"].(string)
		trace.LogAt(msg.ExtDownloadCreatedMs, "extension", capID, "ext_download_created", map[string]any{
			"host": trace.SafeHost(msg.URL),
		})
	}
	return map[string]any{
		"ok":     true,
		"action": res["action"],
	}
}

func handleVideoAnalyze(msg inboundMessage, bridge *daemonBridge) map[string]any {
	t0 := time.Now()
	headers := make(map[string]string, len(msg.Headers)+1)
	for k, v := range msg.Headers {
		if strings.TrimSpace(k) != "" && v != "" && !strings.EqualFold(k, "Cookie") {
			headers[k] = v
		}
	}
	if strings.TrimSpace(msg.Referer) != "" && headers["Referer"] == "" {
		headers["Referer"] = msg.Referer
	}
	payload := map[string]any{
		"pageUrl": msg.PageURL,
		"title":   msg.Title,
		"headers": headers,
		"cookies": msg.Cookies,
		"browser": msg.Browser,
	}
	const route = "/api/v1/video/detected"
	status, res, err := bridge.doJSON(http.MethodPost, route, payload)
	if err != nil {
		bridge.logger.LogRoute(msg.Type, route, status, time.Since(t0), err.Error())
		return map[string]any{"ok": false, "error": mapBridgeError(err), "detail": err.Error()}
	}
	if status < 200 || status >= 300 {
		apiErr := extractAPIError(res, status)
		bridge.logger.LogRoute(msg.Type, route, status, time.Since(t0), apiErr)
		return map[string]any{
			"ok":     false,
			"error":  apiErr,
			"status": status,
		}
	}
	bridge.logger.LogRoute(msg.Type, route, status, time.Since(t0), "")
	reply := map[string]any{"ok": true}
	for k, v := range res {
		reply[k] = v
	}
	return reply
}

func handleVideoFormats(msg inboundMessage, bridge *daemonBridge) map[string]any {
	t0 := time.Now()
	headers := mergeBrowserHeaders(msg.Headers, msg.Referer, msg.Cookies)
	payload := map[string]any{
		"pageUrl":  msg.PageURL,
		"headers":  headers,
		"notifyUi": false,
	}
	const route = "/api/v1/video/analyze"
	status, res, err := bridge.doJSONWithTimeout(http.MethodPost, route, payload, 55*time.Second)
	if err != nil {
		bridge.logger.LogRoute("video_formats", route, status, time.Since(t0), err.Error())
		return map[string]any{"ok": false, "error": mapBridgeError(err), "detail": err.Error()}
	}
	if status < 200 || status >= 300 {
		apiErr := extractAPIError(res, status)
		bridge.logger.LogRoute("video_formats", route, status, time.Since(t0), apiErr)
		return map[string]any{"ok": false, "error": apiErr, "status": status}
	}
	bridge.logger.LogRoute("video_formats", route, status, time.Since(t0), "")
	reply := map[string]any{"ok": true}
	for k, v := range res {
		reply[k] = v
	}
	return reply
}

func handleVideoDownload(msg inboundMessage, bridge *daemonBridge) map[string]any {
	t0 := time.Now()
	headers := mergeBrowserHeaders(msg.Headers, msg.Referer, msg.Cookies)
	payload := map[string]any{
		"pageUrl":      msg.PageURL,
		"formatId":     msg.FormatID,
		"title":        msg.Title,
		"headers":      headers,
		"showProgress": true,
	}
	const route = "/api/v1/video/download"
	status, res, err := bridge.doJSONWithTimeout(http.MethodPost, route, payload, 15*time.Second)
	if err != nil {
		bridge.logger.LogRoute("video_download", route, status, time.Since(t0), err.Error())
		return map[string]any{"ok": false, "error": mapBridgeError(err), "detail": err.Error()}
	}
	if status < 200 || status >= 300 {
		apiErr := extractAPIError(res, status)
		bridge.logger.LogRoute("video_download", route, status, time.Since(t0), apiErr)
		return map[string]any{"ok": false, "error": apiErr, "status": status}
	}
	bridge.logger.LogRoute("video_download", route, status, time.Since(t0), "")
	return map[string]any{
		"ok":       true,
		"download": res,
	}
}

func handleAddLinks(msg inboundMessage, bridge *daemonBridge) map[string]any {
	if len(msg.Links) == 0 {
		return map[string]any{"ok": true, "added": 0, "duplicates": 0, "errors": 0}
	}
	if err := bridge.ensureConnected(); err != nil {
		return map[string]any{"ok": false, "error": "daemon_unreachable"}
	}

	// "Download all links" batches of more than 3 links never auto-pop progress windows.
	showProgress := msg.StartNow && len(msg.Links) <= 3
	var added, duplicates, errCount int
	for _, item := range msg.Links {
		if strings.TrimSpace(item.URL) == "" {
			continue
		}
		headers := mergeBrowserHeaders(item.Headers, item.Referer, item.Cookies)
		payload := map[string]any{
			"url":          item.URL,
			"headers":      headers,
			"fileName":     item.FileName,
			"startNow":     msg.StartNow,
			"showProgress": showProgress,
		}
		status, _, err := bridge.doJSON(http.MethodPost, "/api/v1/downloads", payload)
		if err != nil {
			return map[string]any{"ok": false, "error": "daemon_unreachable"}
		}
		switch {
		case status >= 200 && status < 300:
			added++
		case status == http.StatusConflict:
			duplicates++
		default:
			errCount++
		}
	}

	return map[string]any{
		"ok":         true,
		"added":      added,
		"duplicates": duplicates,
		"errors":     errCount,
	}
}

func mergeBrowserHeaders(base map[string]string, referer, cookies string) map[string]string {
	out := make(map[string]string, len(base)+2)
	var hasRef, hasCookie bool
	for k, v := range base {
		if strings.TrimSpace(k) == "" || v == "" {
			continue
		}
		if strings.EqualFold(k, "Referer") {
			hasRef = true
		}
		if strings.EqualFold(k, "Cookie") {
			hasCookie = true
		}
		out[k] = v
	}
	if !hasRef && strings.TrimSpace(referer) != "" {
		out["Referer"] = referer
	}
	if !hasCookie && strings.TrimSpace(cookies) != "" {
		out["Cookie"] = cookies
	}
	return out
}

func extractAPIError(res map[string]any, status int) string {
	if res != nil {
		if e, ok := res["error"].(string); ok && e != "" {
			return e
		}
	}
	return fmt.Sprintf("http_%d", status)
}

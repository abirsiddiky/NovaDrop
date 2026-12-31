// Package api implements NovaDrop's authenticated local HTTP REST and
// WebSocket API server bound exclusively to 127.0.0.1.
package api

import (
	"crypto/subtle"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"strings"

	"novadrop/internal/manager"
	"novadrop/internal/redact"
)

// ListenLoopback binds a TCP listener explicitly on IPv4 loopback (127.0.0.1:0)
// so Windows Defender Firewall never prompts on daemon startup.
func ListenLoopback() (net.Listener, error) {
	return net.Listen("tcp", "127.0.0.1:0")
}

// Version is reported by GET /api/v1/health.
const Version = "0.2.0"

// Config configures the local API Server.
type Config struct {
	Token      string
	Version    string
	OnShutdown func()
}

// Server serves NovaDrop's /api/v1 REST endpoints and /api/v1/events WebSocket.
type Server struct {
	mgr        *manager.Manager
	token      string
	version    string
	onShutdown func()
	mux        *http.ServeMux
}

// NewServer creates a new API Server backed by mgr.
func NewServer(mgr *manager.Manager, cfg Config) (*Server, error) {
	if mgr == nil {
		return nil, errors.New("api: manager is nil")
	}
	if strings.TrimSpace(cfg.Token) == "" {
		return nil, errors.New("api: auth token is required")
	}
	ver := strings.TrimSpace(cfg.Version)
	if ver == "" {
		ver = Version
	}

	s := &Server{
		mgr:        mgr,
		token:      cfg.Token,
		version:    ver,
		onShutdown: cfg.OnShutdown,
		mux:        http.NewServeMux(),
	}
	s.registerRoutes()
	return s, nil
}

// Handler returns the root http.Handler wrapped with Origin and token
// authentication middleware.
func (s *Server) Handler() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !isOriginAllowed(r.Header.Get("Origin")) {
			writeError(w, http.StatusForbidden, "origin not allowed")
			return
		}

		isWS := r.URL.Path == "/api/v1/events"
		if !s.isAuthorized(r, isWS) {
			writeError(w, http.StatusUnauthorized, "unauthorized")
			return
		}

		s.mux.ServeHTTP(w, r)
	})
}

func (s *Server) registerRoutes() {
	s.mux.HandleFunc("GET /api/v1/health", s.handleHealth)
	s.mux.HandleFunc("POST /api/v1/probe", s.handleProbe)

	s.mux.HandleFunc("GET /api/v1/downloads", s.handleListDownloads)
	s.mux.HandleFunc("POST /api/v1/downloads", s.handleAddDownload)
	s.mux.HandleFunc("POST /api/v1/downloads/stop-all", s.handleStopAll)
	s.mux.HandleFunc("POST /api/v1/downloads/resume-all", s.handleResumeAll)
	s.mux.HandleFunc("GET /api/v1/downloads/{id}", s.handleGetDownload)
	s.mux.HandleFunc("PUT /api/v1/downloads/{id}", s.handleUpdateDownload)
	s.mux.HandleFunc("POST /api/v1/downloads/{id}/pause", s.handlePauseDownload)
	s.mux.HandleFunc("POST /api/v1/downloads/{id}/resume", s.handleResumeDownload)
	s.mux.HandleFunc("POST /api/v1/downloads/{id}/cancel", s.handleCancelDownload)
	s.mux.HandleFunc("DELETE /api/v1/downloads/{id}", s.handleDeleteDownload)

	s.mux.HandleFunc("GET /api/v1/queues", s.handleListQueues)
	s.mux.HandleFunc("POST /api/v1/queues", s.handleCreateQueue)
	s.mux.HandleFunc("PUT /api/v1/queues/{id}", s.handleUpdateQueue)
	s.mux.HandleFunc("DELETE /api/v1/queues/{id}", s.handleDeleteQueue)
	s.mux.HandleFunc("POST /api/v1/queues/{id}/start", s.handleStartQueue)
	s.mux.HandleFunc("POST /api/v1/queues/{id}/stop", s.handleStopQueue)
	s.mux.HandleFunc("POST /api/v1/queues/{id}/cancel-finish-action", s.handleCancelFinishAction)

	s.mux.HandleFunc("GET /api/v1/settings", s.handleGetSettings)
	s.mux.HandleFunc("PUT /api/v1/settings", s.handleUpdateSettings)

	s.mux.HandleFunc("POST /api/v1/capture", s.handleCapture)
	s.mux.HandleFunc("POST /api/v1/ui/command", s.handleUICommand)
	s.mux.HandleFunc("POST /api/v1/ui/watched", s.handleUIWatched)

	// Browser extension presence and native messaging host registration.
	s.mux.HandleFunc("POST /api/v1/extension/hello", s.handleExtensionHello)
	s.mux.HandleFunc("GET /api/v1/extension/status", s.handleExtensionStatus)
	s.mux.HandleFunc("GET /api/v1/extension/host-status", s.handleExtensionHostStatus)
	s.mux.HandleFunc("POST /api/v1/extension/repair-host", s.handleExtensionRepairHost)

	// Video, external tools, and BitTorrent endpoints.
	s.mux.HandleFunc("GET /api/v1/tools/status", s.handleToolsStatus)
	s.mux.HandleFunc("POST /api/v1/tools/install", s.handleToolsInstall)
	s.mux.HandleFunc("POST /api/v1/tools/install/cancel", s.handleToolsInstallCancel)
	s.mux.HandleFunc("POST /api/v1/tools/set-path", s.handleToolsSetPath)
	s.mux.HandleFunc("POST /api/v1/tools/update", s.handleToolsUpdate)
	s.mux.HandleFunc("POST /api/v1/tools/remove", s.handleToolsRemove)
	s.mux.HandleFunc("DELETE /api/v1/tools", s.handleToolsRemove)
	s.mux.HandleFunc("POST /api/v1/video/detected", s.handleVideoDetected)
	s.mux.HandleFunc("GET /api/v1/video/detected/{id}", s.handleGetVideoDetected)
	s.mux.HandleFunc("POST /api/v1/video/analyze", s.handleVideoAnalyze)
	s.mux.HandleFunc("POST /api/v1/video/download", s.handleVideoDownload)
	s.mux.HandleFunc("POST /api/v1/torrents", s.handleAddTorrent)
	s.mux.HandleFunc("POST /api/v1/torrents/{id}/start", s.handleStartTorrent)
	s.mux.HandleFunc("GET /api/v1/torrents/{id}/details", s.handleTorrentDetails)

	// Graceful daemon shutdown endpoints.
	s.mux.HandleFunc("POST /shutdown", s.handleShutdown)
	s.mux.HandleFunc("POST /api/v1/shutdown", s.handleShutdown)

	// Real-time event stream.
	s.mux.HandleFunc("GET /api/v1/events", s.handleEventsWS)
}

func isOriginAllowed(origin string) bool {
	if origin == "" {
		return true
	}
	return strings.HasPrefix(origin, "chrome-extension://") ||
		strings.HasPrefix(origin, "moz-extension://")
}

func (s *Server) isAuthorized(r *http.Request, allowQueryToken bool) bool {
	provided := r.Header.Get("X-Auth-Token")
	if provided == "" && allowQueryToken {
		provided = r.URL.Query().Get("token")
	}
	if len(provided) != len(s.token) {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(provided), []byte(s.token)) == 1
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func writeError(w http.ResponseWriter, status int, message string) {
	writeJSON(w, status, map[string]string{"error": redact.Text(message)})
}

func decodeJSONBody(r *http.Request, dest any) error {
	defer r.Body.Close()
	dec := json.NewDecoder(io.LimitReader(r.Body, 4*1024*1024))
	if err := dec.Decode(dest); err != nil {
		return err
	}
	return nil
}

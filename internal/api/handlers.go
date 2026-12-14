package api

import (
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"novadrop/internal/devdiag"
	"novadrop/internal/engine"
	"novadrop/internal/manager"
	"novadrop/internal/store"
	"novadrop/internal/torrentsvc"
	"novadrop/internal/trace"
	"novadrop/internal/video"
)

func (s *Server) handleHealth(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"version": s.version,
	})
}

func (s *Server) handleProbe(w http.ResponseWriter, r *http.Request) {
	var body struct {
		URL     string            `json:"url"`
		Headers map[string]string `json:"headers"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	if strings.TrimSpace(body.URL) == "" {
		writeError(w, http.StatusBadRequest, "url is required")
		return
	}

	res, err := s.mgr.Probe(r.Context(), body.URL, body.Headers)
	if err != nil {
		writeError(w, http.StatusBadGateway, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, res)
}

func (s *Server) handleListDownloads(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	items, err := s.mgr.List(store.DownloadFilter{
		Status:   q.Get("status"),
		Category: q.Get("category"),
		QueueID:  q.Get("queueId"),
	})
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	if items == nil {
		items = []store.DownloadRecord{}
	}
	if q.Get("recover") == "1" {
		s.mgr.OverlayRecentShowProgress(items)
	}
	writeJSON(w, http.StatusOK, items)
}

func (s *Server) handleGetDownload(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	rec, err := s.mgr.Get(id)
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "download not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, rec)
}

func (s *Server) handleUpdateDownload(w http.ResponseWriter, r *http.Request) {
	var body struct {
		QueueID    *string `json:"queueId"`
		SpeedLimit *int64  `json:"speedLimit"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	rec, err := s.mgr.UpdateDownloadMeta(r.PathValue("id"), body.QueueID, body.SpeedLimit)
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "download not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, rec)
}

func (s *Server) handleAddDownload(w http.ResponseWriter, r *http.Request) {
	var req manager.AddRequest
	if err := decodeJSONBody(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	if strings.TrimSpace(req.URL) == "" {
		writeError(w, http.StatusBadRequest, "url is required")
		return
	}

	trace.Log("daemon", "", "post_downloads_recv", map[string]any{
		"host":         trace.SafeHost(req.URL),
		"startNow":     req.StartNow,
		"showProgress": req.ShowProgress,
	})
	res, err := s.mgr.Add(r.Context(), req)
	if err != nil {
		writePreconditionOrError(w, http.StatusBadRequest, err)
		return
	}
	if res.Duplicate {
		writeJSON(w, http.StatusConflict, res)
		return
	}
	writeJSON(w, http.StatusCreated, res.Download)
}

func (s *Server) handlePauseDownload(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	status := http.StatusAccepted
	defer func() {
		devdiag.RecordAPILatency(r.Method, r.URL.Path, status, time.Since(start))
	}()
	rec, err := s.mgr.Pause(r.PathValue("id"))
	if errors.Is(err, store.ErrNotFound) {
		status = http.StatusNotFound
		writeError(w, status, "download not found")
		return
	}
	if err != nil {
		status = http.StatusInternalServerError
		writeError(w, status, err.Error())
		return
	}
	writeJSON(w, status, rec)
}

func (s *Server) handleResumeDownload(w http.ResponseWriter, r *http.Request) {
	rec, err := s.mgr.Resume(r.PathValue("id"))
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "download not found")
		return
	}
	if err != nil {
		writePreconditionOrError(w, http.StatusInternalServerError, err)
		return
	}
	writeJSON(w, http.StatusOK, rec)
}

func (s *Server) handleCancelDownload(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	status := http.StatusAccepted
	defer func() {
		devdiag.RecordAPILatency(r.Method, r.URL.Path, status, time.Since(start))
	}()
	rec, err := s.mgr.Cancel(r.PathValue("id"))
	if errors.Is(err, store.ErrNotFound) {
		status = http.StatusNotFound
		writeError(w, status, "download not found")
		return
	}
	if err != nil {
		status = http.StatusInternalServerError
		writeError(w, status, err.Error())
		return
	}
	writeJSON(w, status, rec)
}

func writePreconditionOrError(w http.ResponseWriter, fallbackStatus int, err error) {
	var diskErr *engine.DiskFullPrecheckError
	if errors.As(err, &diskErr) {
		writeJSON(w, http.StatusInsufficientStorage, map[string]any{
			"error":         diskErr.Error(),
			"errorCode":     diskErr.Code,
			"drive":         diskErr.Drive,
			"requiredBytes": diskErr.RequiredBytes,
			"freeBytes":     diskErr.FreeBytes,
		})
		return
	}
	if errors.Is(err, engine.ErrFAT32FileTooLarge) {
		writeJSON(w, http.StatusBadRequest, map[string]any{
			"error":     err.Error(),
			"errorCode": "fat32_file_too_large",
		})
		return
	}
	writeError(w, fallbackStatus, err.Error())
}

func (s *Server) handleUIWatched(w http.ResponseWriter, r *http.Request) {
	var body struct {
		IDs []string `json:"ids"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	s.mgr.SetWatchedDownloads(body.IDs)
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleDeleteDownload(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	deleteFile := strings.EqualFold(r.URL.Query().Get("deleteFile"), "true")
	err := s.mgr.Delete(id, deleteFile)
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "download not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "id": id})
}

func (s *Server) handleStopAll(w http.ResponseWriter, _ *http.Request) {
	if err := s.mgr.StopAll(); err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleResumeAll(w http.ResponseWriter, _ *http.Request) {
	if err := s.mgr.ResumeAll(); err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleListQueues(w http.ResponseWriter, _ *http.Request) {
	queues, err := s.mgr.ListQueues()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	if queues == nil {
		queues = []store.QueueRecord{}
	}
	writeJSON(w, http.StatusOK, queues)
}

func (s *Server) handleCreateQueue(w http.ResponseWriter, r *http.Request) {
	var q store.QueueRecord
	if err := decodeJSONBody(r, &q); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	created, err := s.mgr.CreateQueue(q)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusCreated, created)
}

func (s *Server) handleUpdateQueue(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	existing, err := s.mgr.GetQueue(id)
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "queue not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}

	merged := *existing
	if err := decodeJSONBody(r, &merged); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	merged.ID = existing.ID

	updated, err := s.mgr.UpdateQueue(merged)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, updated)
}

func (s *Server) handleDeleteQueue(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	err := s.mgr.DeleteQueue(id)
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "queue not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleStartQueue(w http.ResponseWriter, r *http.Request) {
	err := s.mgr.StartQueue(r.PathValue("id"))
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "queue not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleStopQueue(w http.ResponseWriter, r *http.Request) {
	err := s.mgr.StopQueue(r.PathValue("id"))
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "queue not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleCancelFinishAction(w http.ResponseWriter, r *http.Request) {
	canceled := s.mgr.CancelFinishAction(r.PathValue("id"))
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "canceled": canceled})
}

func (s *Server) handleGetSettings(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, s.mgr.Settings())
}

func (s *Server) handleUpdateSettings(w http.ResponseWriter, r *http.Request) {
	current := s.mgr.Settings()
	var patch json.RawMessage
	if err := decodeJSONBody(r, &patch); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	if err := json.Unmarshal(patch, &current); err != nil {
		writeError(w, http.StatusBadRequest, "invalid settings fields: "+err.Error())
		return
	}
	updated, err := s.mgr.UpdateSettings(current)
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, updated)
}

func (s *Server) handleCapture(w http.ResponseWriter, r *http.Request) {
	var req manager.CaptureRequest
	if err := decodeJSONBody(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	res := s.mgr.HandleCapture(req)
	writeJSON(w, http.StatusOK, res)
}

func (s *Server) handleUICommand(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Target string `json:"target"`
		Cmd    string `json:"cmd"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	if strings.TrimSpace(body.Target) == "" || strings.TrimSpace(body.Cmd) == "" {
		writeError(w, http.StatusBadRequest, "target and cmd are required")
		return
	}
	s.mgr.RelayUICommand(body.Target, body.Cmd)
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleExtensionHello(w http.ResponseWriter, r *http.Request) {
	var req manager.ExtensionHelloRequest
	if err := decodeJSONBody(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	if strings.TrimSpace(req.Browser) == "" {
		writeError(w, http.StatusBadRequest, "browser is required")
		return
	}
	statuses, err := s.mgr.RecordExtensionHello(req)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":       true,
		"version":  s.version,
		"settings": s.mgr.Settings(),
		"browsers": statuses,
	})
}

func (s *Server) handleExtensionStatus(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, s.mgr.ExtensionStatus())
}

func (s *Server) handleExtensionHostStatus(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, s.mgr.HostStatus())
}

func (s *Server) handleExtensionRepairHost(w http.ResponseWriter, _ *http.Request) {
	status, err := s.mgr.RepairHostRegistration()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{
			"error":  err.Error(),
			"status": status,
		})
		return
	}
	writeJSON(w, http.StatusOK, status)
}

func (s *Server) handleToolsStatus(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, s.mgr.ToolsStatus())
}

func (s *Server) handleToolsInstall(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Tools []string `json:"tools"`
	}
	if r.Body != nil {
		_ = decodeJSONBody(r, &body)
	}
	job, status := s.mgr.StartToolsInstall(body.Tools)
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":     true,
		"jobId":  job.ID,
		"job":    job,
		"status": status,
	})
}

func (s *Server) handleToolsInstallCancel(w http.ResponseWriter, _ *http.Request) {
	status := s.mgr.CancelToolsInstall()
	writeJSON(w, http.StatusOK, status)
}

func (s *Server) handleToolsSetPath(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Tool string `json:"tool"`
		Path string `json:"path"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	status, err := s.mgr.SetToolPath(r.Context(), body.Tool, body.Path)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{
			"error":  err.Error(),
			"status": status,
		})
		return
	}
	writeJSON(w, http.StatusOK, status)
}

func (s *Server) handleToolsUpdate(w http.ResponseWriter, r *http.Request) {
	output, status, err := s.mgr.UpdateYtDlp(r.Context())
	if err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]any{
			"error":  err.Error(),
			"output": output,
			"status": status,
		})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":     true,
		"output": output,
		"status": status,
	})
}

func (s *Server) handleToolsRemove(w http.ResponseWriter, _ *http.Request) {
	status, err := s.mgr.RemoveTools()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{
			"error":  err.Error(),
			"status": status,
		})
		return
	}
	writeJSON(w, http.StatusOK, status)
}

func (s *Server) handleVideoDetected(w http.ResponseWriter, r *http.Request) {
	var req manager.VideoDetectedRequest
	if err := decodeJSONBody(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	res, err := s.mgr.HandleVideoDetected(req)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, res)
}

func (s *Server) handleGetVideoDetected(w http.ResponseWriter, r *http.Request) {
	ev, ok := s.mgr.GetVideoDetected(r.PathValue("id"))
	if !ok {
		writeError(w, http.StatusNotFound, "video detection request not found or expired")
		return
	}
	writeJSON(w, http.StatusOK, ev)
}

func (s *Server) handleVideoAnalyze(w http.ResponseWriter, r *http.Request) {
	var body struct {
		RequestID string            `json:"requestId"`
		PageURL   string            `json:"pageUrl"`
		Headers   map[string]string `json:"headers"`
		NotifyUI  bool              `json:"notifyUi"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	if strings.TrimSpace(body.PageURL) == "" && strings.TrimSpace(body.RequestID) == "" {
		writeError(w, http.StatusBadRequest, "pageUrl or requestId is required")
		return
	}

	res, err := s.mgr.AnalyzeVideoWithRequestID(r.Context(), body.RequestID, body.PageURL, body.Headers, body.NotifyUI)
	if err != nil {
		if errors.Is(err, video.ErrDRMProtected) {
			writeError(w, http.StatusForbidden, err.Error())
			return
		}
		if errors.Is(err, video.ErrToolMissing) {
			writeError(w, http.StatusPreconditionFailed, err.Error())
			return
		}
		writeError(w, http.StatusBadGateway, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, res)
}

func (s *Server) handleVideoDownload(w http.ResponseWriter, r *http.Request) {
	var req manager.VideoDownloadRequest
	if err := decodeJSONBody(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	rec, err := s.mgr.StartVideoDownload(r.Context(), req)
	if err != nil {
		if errors.Is(err, video.ErrToolMissing) {
			writeError(w, http.StatusPreconditionFailed, err.Error())
			return
		}
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusCreated, rec)
}

func (s *Server) handleAddTorrent(w http.ResponseWriter, r *http.Request) {
	var req torrentsvc.AddRequest
	if err := decodeJSONBody(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	meta, err := s.mgr.AddTorrent(r.Context(), req)
	if errors.Is(err, manager.ErrTorrentFirstUse) {
		writeJSON(w, http.StatusPreconditionRequired, map[string]string{
			"error":   "torrent_first_use",
			"message": "Torrents connect directly to other peers. Please confirm torrent connections before NovaDrop opens listening ports.",
		})
		return
	}
	if errors.Is(err, manager.ErrTorrentDisabled) {
		writeJSON(w, http.StatusForbidden, map[string]string{
			"error":   "torrent_disabled",
			"message": "BitTorrent downloads are disabled in settings.",
		})
		return
	}
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, meta)
}

func (s *Server) handleStartTorrent(w http.ResponseWriter, r *http.Request) {
	var body struct {
		FileIndexes  []int  `json:"fileIndexes"`
		SavePath     string `json:"savePath"`
		ShowProgress bool   `json:"showProgress"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	rec, err := s.mgr.StartTorrent(r.PathValue("id"), body.FileIndexes, body.SavePath, body.ShowProgress)
	if errors.Is(err, manager.ErrTorrentDisabled) {
		writeJSON(w, http.StatusForbidden, map[string]string{
			"error":   "torrent_disabled",
			"message": "BitTorrent downloads are disabled in settings.",
		})
		return
	}
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "torrent not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusCreated, rec)
}

func (s *Server) handleTorrentDetails(w http.ResponseWriter, r *http.Request) {
	details, err := s.mgr.TorrentDetails(r.PathValue("id"))
	if err != nil {
		writeError(w, http.StatusNotFound, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, details)
}

func (s *Server) handleShutdown(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	if s.onShutdown != nil {
		go s.onShutdown()
	}
}

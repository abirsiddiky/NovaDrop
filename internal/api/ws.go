package api

import (
	"net/http"
	"time"

	"github.com/gorilla/websocket"

	"novadrop/internal/manager"
)

const (
	wsWriteWait  = 10 * time.Second
	wsPongWait   = 60 * time.Second
	wsPingPeriod = 25 * time.Second
)

var wsUpgrader = websocket.Upgrader{
	ReadBufferSize:  1024,
	WriteBufferSize: 4096,
	CheckOrigin: func(r *http.Request) bool {
		return isOriginAllowed(r.Header.Get("Origin"))
	},
}

func (s *Server) handleEventsWS(w http.ResponseWriter, r *http.Request) {
	conn, err := wsUpgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	defer conn.Close()

	subID, evCh := s.mgr.EventBus().Subscribe(128)
	defer s.mgr.EventBus().Unsubscribe(subID)

	// Flush any startup/recovery warning log events for the connecting UI.
	for _, entry := range s.mgr.DrainPendingLogs() {
		_ = conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
		if err := conn.WriteJSON(manager.Event{
			Type: manager.EventLog,
			Data: entry,
		}); err != nil {
			return
		}
	}

	// Flush any browser capture requests (and completed probe updates) that
	// arrived while no UI was connected.
	for _, pending := range s.mgr.DrainPendingCaptures() {
		_ = conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
		if err := conn.WriteJSON(manager.Event{
			Type: manager.EventCaptureRequest,
			Data: pending.Request,
		}); err != nil {
			return
		}
		if pending.Update != nil {
			_ = conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
			if err := conn.WriteJSON(manager.Event{
				Type: manager.EventCaptureUpdate,
				Data: pending.Update,
			}); err != nil {
				return
			}
		}
	}

	// Flush any browser video detections that arrived while no UI was connected.
	for _, pendingVid := range s.mgr.DrainPendingVideoDetections() {
		_ = conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
		if err := conn.WriteJSON(manager.Event{
			Type: manager.EventVideoDetected,
			Data: pendingVid,
		}); err != nil {
			return
		}
	}

	readDone := make(chan struct{})
	go func() {
		defer close(readDone)
		conn.SetReadLimit(4096)
		_ = conn.SetReadDeadline(time.Now().Add(wsPongWait))
		conn.SetPongHandler(func(string) error {
			return conn.SetReadDeadline(time.Now().Add(wsPongWait))
		})
		for {
			if _, _, err := conn.ReadMessage(); err != nil {
				return
			}
		}
	}()

	pingTicker := time.NewTicker(wsPingPeriod)
	defer pingTicker.Stop()

	for {
		select {
		case <-r.Context().Done():
			return
		case <-readDone:
			return
		case ev, ok := <-evCh:
			if !ok {
				return
			}
			_ = conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
			if err := conn.WriteJSON(ev); err != nil {
				return
			}
		case <-pingTicker.C:
			_ = conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
			if err := conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}

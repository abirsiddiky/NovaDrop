package manager

import (
	"context"
	"fmt"
	"strings"
	"time"

	"novadrop/internal/redact"
	"novadrop/internal/store"
)

const (
	defaultSchedulerInterval = 20 * time.Second
	defaultFinishActionDelay = 60 * time.Second
)

func (m *Manager) runScheduler(ctx context.Context) {
	interval := m.schedulerInterval
	if interval <= 0 {
		interval = defaultSchedulerInterval
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			m.checkSchedule(m.nowFunc())
			m.checkExtensionExpiry()
		}
	}
}

func (m *Manager) checkSchedule(now time.Time) {
	queues, err := m.store.ListQueues()
	if err != nil {
		return
	}

	weekdayBit := 1 << uint(now.Weekday())
	dayMinuteKey := now.Format("2006-01-02 15:04")
	hhmm := now.Format("15:04")

	for _, q := range queues {
		if !q.Enabled {
			continue
		}
		if q.DaysMask != 0 && (q.DaysMask&weekdayBit) == 0 {
			continue
		}

		if strings.TrimSpace(q.StartTime) == hhmm {
			m.mu.Lock()
			already := m.lastSchedStart[q.ID] == dayMinuteKey
			if !already {
				m.lastSchedStart[q.ID] = dayMinuteKey
			}
			m.mu.Unlock()
			if !already {
				_ = m.StartQueue(q.ID)
			}
		}

		if strings.TrimSpace(q.StopTime) == hhmm {
			m.mu.Lock()
			already := m.lastSchedStop[q.ID] == dayMinuteKey
			if !already {
				m.lastSchedStop[q.ID] = dayMinuteKey
			}
			m.mu.Unlock()
			if !already {
				_ = m.StopQueue(q.ID)
			}
		}
	}
}

func (m *Manager) triggerQueueFinished(q store.QueueRecord) {
	m.bus.Publish(Event{
		Type: EventQueueFinished,
		Data: map[string]any{
			"queueId":   q.ID,
			"queueName": q.Name,
			"onFinish":  q.OnFinish,
		},
	})

	switch q.OnFinish {
	case "", store.OnFinishNone:
		return
	case store.OnFinishExitApp:
		m.emitLog("info", q.ID, q.OnFinish, fmt.Sprintf("Queue %q finished: exiting application.", q.Name), false, 0)
		if m.onExitApp != nil {
			go m.onExitApp()
		}
		return
	case store.OnFinishShutdown, store.OnFinishSleep, store.OnFinishHibernate:
		m.schedulePowerFinishAction(q)
	}
}

func (m *Manager) schedulePowerFinishAction(q store.QueueRecord) {
	delay := m.finishActionDelay
	if delay <= 0 {
		delay = defaultFinishActionDelay
	}
	secs := int(delay.Seconds())
	if secs < 1 {
		secs = 1
	}

	m.mu.Lock()
	if prevCancel, exists := m.pendingFinish[q.ID]; exists {
		prevCancel()
	}
	actionCtx, cancel := context.WithCancel(m.ctx)
	m.pendingFinish[q.ID] = cancel
	m.mu.Unlock()

	msg := fmt.Sprintf("Queue %q finished: running %s in %d seconds. Call POST /api/v1/queues/%s/cancel-finish-action to cancel.", q.Name, q.OnFinish, secs, q.ID)
	m.emitLog("warn", q.ID, q.OnFinish, msg, true, secs)

	m.wg.Add(1)
	go func() {
		defer m.wg.Done()
		defer func() {
			m.mu.Lock()
			delete(m.pendingFinish, q.ID)
			m.mu.Unlock()
			cancel()
		}()

		timer := time.NewTimer(delay)
		defer timer.Stop()

		select {
		case <-actionCtx.Done():
			return
		case <-timer.C:
			runner := m.powerRunner
			if runner == nil {
				runner = ExecutePowerAction
			}
			if err := runner(q.OnFinish); err != nil {
				m.emitLog("error", q.ID, q.OnFinish, fmt.Sprintf("Finish action %s failed: %v", q.OnFinish, err), false, 0)
			}
		}
	}()
}

// CancelFinishAction cancels a pending 60-second finish countdown for queueID.
// Returns true if a pending finish action was canceled.
func (m *Manager) CancelFinishAction(queueID string) bool {
	q, err := m.store.GetQueue(queueID)
	resolvedID := queueID
	if err == nil {
		resolvedID = q.ID
	}

	m.mu.Lock()
	cancel, ok := m.pendingFinish[resolvedID]
	if ok {
		delete(m.pendingFinish, resolvedID)
	}
	m.mu.Unlock()

	if ok {
		cancel()
		m.emitLog("info", resolvedID, "", "Pending finish action canceled.", false, 0)
	}
	return ok
}

func (m *Manager) emitLog(level, queueID, action, message string, cancelable bool, countdownSeconds int) {
	payload := map[string]any{
		"level":     level,
		"message":   redact.Text(message),
		"timestamp": m.nowFunc().UTC().Format(time.RFC3339),
	}
	if queueID != "" {
		payload["queueId"] = queueID
	}
	if action != "" {
		payload["action"] = action
	}
	if cancelable {
		payload["cancelable"] = true
		payload["countdownSeconds"] = countdownSeconds
	}
	m.bus.Publish(Event{
		Type: EventLog,
		Data: payload,
	})
}

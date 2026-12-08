// Package manager coordinates NovaDrop's active downloads, queues, overnight
// scheduler, settings, browser capture rules, and real-time event fan-out.
package manager

import "sync"

// Event types pushed over the event bus and WebSocket /api/v1/events.
const (
	EventProgress        = "progress"
	EventState           = "state"
	EventAdded           = "added"
	EventRemoved         = "removed"
	EventCaptureRequest  = "capture_request"
	EventCaptureUpdate   = "capture_update"
	EventVideoDetected   = "video_detected"
	EventQueueFinished   = "queue_finished"
	EventExtensionStatus = "extension_status"
	EventToolsProgress   = "tools_progress"
	EventUICommand       = "ui_command"
	EventLog             = "log"
)

// Event is a typed JSON message broadcast to all WebSocket and internal
// subscribers.
type Event struct {
	Type   string `json:"type"`
	Target string `json:"target,omitempty"`
	Cmd    string `json:"cmd,omitempty"`
	Data   any    `json:"data,omitempty"`
}

type busSubscriber struct {
	mu     sync.Mutex
	ch     chan Event
	closed bool
}

// EventBus fans out events to multiple subscribers using non-blocking sends so
// slow consumers never stall the download engine or manager. No bus lock is
// ever held while sending on subscriber channels, and full subscriber buffers
// drop the oldest queued event so newer progress/state updates are preserved.
type EventBus struct {
	mu          sync.RWMutex
	nextID      uint64
	subscribers map[uint64]*busSubscriber
}

// NewEventBus creates an empty EventBus.
func NewEventBus() *EventBus {
	return &EventBus{
		subscribers: make(map[uint64]*busSubscriber),
	}
}

// Subscribe registers a new subscriber with a buffered event channel and
// returns its subscription ID and receive-only channel.
func (b *EventBus) Subscribe(buffer int) (uint64, <-chan Event) {
	if buffer < 1 {
		buffer = 64
	}
	sub := &busSubscriber{
		ch: make(chan Event, buffer),
	}
	b.mu.Lock()
	b.nextID++
	id := b.nextID
	b.subscribers[id] = sub
	b.mu.Unlock()
	return id, sub.ch
}

// Unsubscribe removes the subscriber identified by id and closes its channel.
func (b *EventBus) Unsubscribe(id uint64) {
	b.mu.Lock()
	sub, ok := b.subscribers[id]
	if ok {
		delete(b.subscribers, id)
	}
	b.mu.Unlock()
	if ok {
		sub.mu.Lock()
		if !sub.closed {
			sub.closed = true
			close(sub.ch)
		}
		sub.mu.Unlock()
	}
}

// SubscriberCount returns the number of currently registered subscribers.
func (b *EventBus) SubscriberCount() int {
	b.mu.RLock()
	defer b.mu.RUnlock()
	return len(b.subscribers)
}

// Publish sends ev to all subscribers without blocking and without holding
// b.mu while sending. If a subscriber's buffer is full, the oldest queued
// event is dropped first so fresh progress and state events get through.
func (b *EventBus) Publish(ev Event) {
	b.mu.RLock()
	subs := make([]*busSubscriber, 0, len(b.subscribers))
	for _, sub := range b.subscribers {
		subs = append(subs, sub)
	}
	b.mu.RUnlock()

	for _, sub := range subs {
		sub.sendDropOldest(ev)
	}
}

func (s *busSubscriber) sendDropOldest(ev Event) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return
	}
	select {
	case s.ch <- ev:
		return
	default:
	}
	// Buffer full: drop the oldest buffered event and retry non-blockingly.
	select {
	case <-s.ch:
	default:
	}
	select {
	case s.ch <- ev:
	default:
	}
}

package manager

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"time"

	"novadrop/internal/appdirs"
)

const (
	// ExtensionConnectedTTL is the window within which a browser extension is
	// considered actively connected after its most recent hello heartbeat.
	ExtensionConnectedTTL = 3 * time.Minute

	extensionPresenceSettingKey = "extension_presence"
)

// ExtensionHelloRequest is accepted by POST /api/v1/extension/hello.
type ExtensionHelloRequest struct {
	Browser string `json:"browser"`
	Version string `json:"version"`
}

// ExtensionPresence describes a browser extension's connection state returned
// by GET /api/v1/extension/status and pushed in "extension_status" WS events.
type ExtensionPresence struct {
	Browser    string `json:"browser"`
	Connected  bool   `json:"connected"`
	LastSeenAt string `json:"lastSeenAt"`
	Version    string `json:"version"`
}

// HostBrowserStatus reports native messaging host registration for one browser.
type HostBrowserStatus struct {
	Browser      string `json:"browser"`
	Registered   bool   `json:"registered"`
	ManifestPath string `json:"manifestPath,omitempty"`
	HostPath     string `json:"hostPath,omitempty"`
	HostExists   bool   `json:"hostExists"`
}

// HostStatusResponse is returned by GET /api/v1/extension/host-status and
// POST /api/v1/extension/repair-host.
type HostStatusResponse struct {
	OK       bool                `json:"ok"`
	Browsers []HostBrowserStatus `json:"browsers"`
}

type persistedExtensionEntry struct {
	LastSeenAt string `json:"lastSeenAt"`
	Version    string `json:"version"`
}

type extensionEntry struct {
	lastSeen time.Time
	version  string
}

func normalizeBrowserName(raw string) string {
	b := strings.ToLower(strings.TrimSpace(raw))
	switch b {
	case "chrome", "google-chrome":
		return "chrome"
	case "chromium":
		return "chromium"
	case "edge", "msedge", "microsoft-edge":
		return "edge"
	case "brave", "brave-browser":
		return "brave"
	case "firefox", "mozilla":
		return "firefox"
	case "opera":
		return "opera"
	case "vivaldi":
		return "vivaldi"
	default:
		return b
	}
}

func (m *Manager) loadExtensionPresence() {
	var saved map[string]persistedExtensionEntry
	if err := m.store.GetSetting(extensionPresenceSettingKey, &saved); err != nil || len(saved) == 0 {
		return
	}
	now := m.nowFunc().UTC()
	m.mu.Lock()
	defer m.mu.Unlock()
	for browser, entry := range saved {
		norm := normalizeBrowserName(browser)
		if norm == "" {
			continue
		}
		t, err := time.Parse(time.RFC3339, entry.LastSeenAt)
		if err != nil {
			continue
		}
		m.extPresence[norm] = extensionEntry{
			lastSeen: t.UTC(),
			version:  strings.TrimSpace(entry.Version),
		}
		m.extLastConnected[norm] = now.Sub(t.UTC()) <= ExtensionConnectedTTL
	}
}

func (m *Manager) snapshotExtensionPresenceLocked() map[string]persistedExtensionEntry {
	out := make(map[string]persistedExtensionEntry, len(m.extPresence))
	for browser, entry := range m.extPresence {
		out[browser] = persistedExtensionEntry{
			LastSeenAt: entry.lastSeen.UTC().Format(time.RFC3339),
			Version:    entry.version,
		}
	}
	return out
}

func (m *Manager) buildExtensionStatusLocked(now time.Time) []ExtensionPresence {
	if len(m.extPresence) == 0 {
		return []ExtensionPresence{}
	}
	names := make([]string, 0, len(m.extPresence))
	for name := range m.extPresence {
		names = append(names, name)
	}
	sort.Strings(names)

	out := make([]ExtensionPresence, 0, len(names))
	for _, name := range names {
		entry := m.extPresence[name]
		age := now.Sub(entry.lastSeen)
		connected := age >= -time.Minute && age <= ExtensionConnectedTTL
		out = append(out, ExtensionPresence{
			Browser:    name,
			Connected:  connected,
			LastSeenAt: entry.lastSeen.UTC().Format(time.RFC3339),
			Version:    entry.version,
		})
	}
	return out
}

// RecordExtensionHello records a browser extension heartbeat in memory and in
// the SQLite settings table, publishing an "extension_status" event whenever a
// browser's connection state or version changes.
func (m *Manager) RecordExtensionHello(req ExtensionHelloRequest) ([]ExtensionPresence, error) {
	browser := normalizeBrowserName(req.Browser)
	if browser == "" {
		return nil, fmt.Errorf("browser is required")
	}
	ver := strings.TrimSpace(req.Version)
	now := m.nowFunc().UTC()

	m.mu.Lock()
	prev, existed := m.extPresence[browser]
	wasConnected := m.extLastConnected[browser]
	m.extPresence[browser] = extensionEntry{
		lastSeen: now,
		version:  ver,
	}
	m.extLastConnected[browser] = true
	persisted := m.snapshotExtensionPresenceLocked()
	snapshot := m.buildExtensionStatusLocked(now)
	changed := !existed || !wasConnected || prev.version != ver
	m.mu.Unlock()

	// Persist outside m.mu.Lock() so SQLite I/O never blocks Manager mutex.
	_ = m.store.SetSetting(extensionPresenceSettingKey, persisted)

	if changed {
		m.bus.Publish(Event{
			Type: EventExtensionStatus,
			Data: snapshot,
		})
	}
	return snapshot, nil
}

// ExtensionStatus returns the current presence list for all extensions that
// have ever announced themselves, marking each connected iff seen within 3m.
func (m *Manager) ExtensionStatus() []ExtensionPresence {
	now := m.nowFunc().UTC()
	m.mu.Lock()
	snapshot := m.buildExtensionStatusLocked(now)
	changed := false
	for _, item := range snapshot {
		if prev, ok := m.extLastConnected[item.Browser]; !ok || prev != item.Connected {
			m.extLastConnected[item.Browser] = item.Connected
			changed = true
		}
	}
	m.mu.Unlock()

	if changed {
		m.bus.Publish(Event{
			Type: EventExtensionStatus,
			Data: snapshot,
		})
	}
	return snapshot
}

// checkExtensionExpiry publishes an "extension_status" event if any previously
// connected browser extension has exceeded the 3-minute presence TTL.
func (m *Manager) checkExtensionExpiry() {
	_ = m.ExtensionStatus()
}

// HostStatus inspects each browser's native messaging host registration.
func (m *Manager) HostStatus() HostStatusResponse {
	if m.hostStatusChecker != nil {
		return m.hostStatusChecker()
	}
	return inspectNativeHostStatus()
}

// RepairHostRegistration runs `nmhost --register` (via the configured hook or
// by locating nmhost next to novadropd / in PATH) and returns the refreshed
// host status.
func (m *Manager) RepairHostRegistration() (HostStatusResponse, error) {
	if m.nmhostRegistrar != nil {
		if err := m.nmhostRegistrar(); err != nil {
			return m.HostStatus(), err
		}
		return m.HostStatus(), nil
	}

	nmhostBin, err := locateNMHostBinary()
	if err != nil {
		return m.HostStatus(), err
	}
	var args []string
	args = append(args, "--register")
	if m.dataDir != "" {
		args = append(args, "--data-dir", m.dataDir)
	}
	cmd := exec.Command(nmhostBin, args...)
	out, err := cmd.CombinedOutput()
	if err != nil {
		return m.HostStatus(), fmt.Errorf("nmhost --register failed: %w (%s)", err, strings.TrimSpace(string(out)))
	}
	return m.HostStatus(), nil
}

func locateNMHostBinary() (string, error) {
	name := "nmhost"
	if runtime.GOOS == "windows" {
		name += ".exe"
	}
	if exeDir, err := appdirs.ExecutableDir(); err == nil {
		candidate := filepath.Join(exeDir, name)
		if info, statErr := os.Stat(candidate); statErr == nil && !info.IsDir() {
			return candidate, nil
		}
	}
	if found, err := exec.LookPath(name); err == nil {
		return found, nil
	}
	return "", fmt.Errorf("%s not found next to novadropd or in PATH", name)
}

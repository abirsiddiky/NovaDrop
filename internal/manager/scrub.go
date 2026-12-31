package manager

import (
	"errors"
	"log"
	"net/url"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"novadrop/internal/engine"
	"novadrop/internal/redact"
	"novadrop/internal/secrets"
	"novadrop/internal/store"
)

const (
	proxyAuthSecretID      = "proxy_auth"
	captureSecretTTL       = 10 * time.Minute
	missingCredentialsText = "Login information is needed. Please add this download again."
)

type proxyAuthSecret struct {
	Host     string `json:"host"`
	Username string `json:"username"`
	Password string `json:"password"`
}

type captureSecretEntry struct {
	headers   map[string]string
	expiresAt time.Time
}

// parseProxyWithAuth separates any user:password@ credentials out of raw proxy
// configuration. It returns the sanitized proxy string (safe for DB/API/UI),
// the normalized proxy host:port key, and the extracted credentials (nil if
// none were provided).
func parseProxyWithAuth(raw string) (sanitized string, host string, auth *proxyAuthSecret) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" || strings.EqualFold(trimmed, "none") || strings.EqualFold(trimmed, "system") {
		return trimmed, "", nil
	}
	hadScheme := strings.Contains(trimmed, "://")
	parseInput := trimmed
	if !hadScheme {
		parseInput = "http://" + trimmed
	}
	u, err := url.Parse(parseInput)
	if err != nil || u.Host == "" {
		return redact.ProxyURL(trimmed), "", nil
	}
	host = strings.ToLower(u.Host)
	if u.User != nil {
		pass, _ := u.User.Password()
		auth = &proxyAuthSecret{
			Host:     host,
			Username: u.User.Username(),
			Password: pass,
		}
		u.User = nil
	}
	if !hadScheme {
		sanitized = strings.TrimPrefix(u.String(), "http://")
	} else {
		sanitized = u.String()
	}
	return sanitized, host, auth
}

func (m *Manager) loadProxyAuthStateLocked() {
	_, host, _ := parseProxyWithAuth(m.settings.Proxy)
	if host == "" {
		m.proxyHasAuth = false
		m.proxyAuthHost = ""
		return
	}
	var auth proxyAuthSecret
	if err := m.secrets.GetJSON(proxyAuthSecretID, &auth); err == nil && strings.EqualFold(auth.Host, host) {
		m.proxyHasAuth = true
		m.proxyAuthHost = host
		return
	}
	m.proxyHasAuth = false
	m.proxyAuthHost = ""
}

// runtimeProxyString reconstructs an authenticated proxy URL strictly in memory
// for outbound HTTP transports without exposing credentials to settings or logs.
func (m *Manager) runtimeProxyString(cfg store.Settings) string {
	sanitized, host, _ := parseProxyWithAuth(cfg.Proxy)
	if host == "" {
		return sanitized
	}
	var auth proxyAuthSecret
	if err := m.secrets.GetJSON(proxyAuthSecretID, &auth); err != nil {
		return sanitized
	}
	if !strings.EqualFold(auth.Host, host) || (auth.Username == "" && auth.Password == "") {
		return sanitized
	}
	hadScheme := strings.Contains(sanitized, "://")
	parseInput := sanitized
	if !hadScheme {
		parseInput = "http://" + sanitized
	}
	u, err := url.Parse(parseInput)
	if err != nil {
		return sanitized
	}
	u.User = url.UserPassword(auth.Username, auth.Password)
	return u.String()
}

func (m *Manager) storeCaptureSecrets(captureID string, sens map[string]string) {
	if strings.TrimSpace(captureID) == "" || len(sens) == 0 {
		return
	}
	now := m.nowFunc()
	cp := make(map[string]string, len(sens))
	for k, v := range sens {
		cp[k] = v
	}
	m.mu.Lock()
	m.pruneCaptureSecretsLocked(now)
	m.captureSecrets[captureID] = captureSecretEntry{
		headers:   cp,
		expiresAt: now.Add(captureSecretTTL),
	}
	m.mu.Unlock()
}

func (m *Manager) lookupCaptureSecrets(captureID string) map[string]string {
	captureID = strings.TrimSpace(captureID)
	if captureID == "" {
		return nil
	}
	now := m.nowFunc()
	m.mu.Lock()
	defer m.mu.Unlock()
	m.pruneCaptureSecretsLocked(now)
	entry, ok := m.captureSecrets[captureID]
	if !ok {
		return nil
	}
	cp := make(map[string]string, len(entry.headers))
	for k, v := range entry.headers {
		cp[k] = v
	}
	return cp
}

func (m *Manager) deleteCaptureSecrets(captureID string) {
	captureID = strings.TrimSpace(captureID)
	if captureID == "" {
		return
	}
	m.mu.Lock()
	delete(m.captureSecrets, captureID)
	m.mu.Unlock()
}

func (m *Manager) pruneCaptureSecretsLocked(now time.Time) {
	for id, entry := range m.captureSecrets {
		if !now.Before(entry.expiresAt) {
			delete(m.captureSecrets, id)
		}
	}
}

func (m *Manager) deleteDownloadSecret(rec *store.DownloadRecord) {
	if rec == nil || strings.TrimSpace(rec.HeadersSecretID) == "" {
		return
	}
	_ = m.secrets.Delete(rec.HeadersSecretID)
	rec.HeadersSecretID = ""
}

var errMissingCredentials = errors.New("missing download credentials")

func (m *Manager) loadDownloadSensitiveHeaders(secretID string) (map[string]string, error) {
	secretID = strings.TrimSpace(secretID)
	if secretID == "" {
		return nil, nil
	}
	var hdrs map[string]string
	if err := m.secrets.GetJSON(secretID, &hdrs); err != nil {
		if errors.Is(err, secrets.ErrNotFound) {
			return nil, errMissingCredentials
		}
		return nil, errMissingCredentials
	}
	return hdrs, nil
}

func normalizePathKey(p string) string {
	clean := filepath.Clean(strings.TrimSpace(p))
	if runtime.GOOS == "windows" {
		return strings.ToLower(clean)
	}
	return clean
}

// ScrubStats summarizes counts modified during startup legacy-data scrubbing.
type ScrubStats struct {
	RowsScrubbed      int
	SidecarsRewritten int
	SidecarsRemoved   int
}

// scrubLegacyData upgrades any pre-1.0.1 plaintext credentials in SQLite,
// settings.proxy, and .novadrop sidecars into protected secrets and removes
// leftover sidecars for finished/cancelled downloads. It is idempotent and
// never fails daemon startup.
func (m *Manager) scrubLegacyData() ScrubStats {
	var stats ScrubStats

	_ = m.store.EnableSecureDelete()
	dbModified := false

	// 1. Scrub settings.proxy if it contains plaintext userinfo.
	m.mu.Lock()
	rawProxy := m.settings.Proxy
	m.mu.Unlock()

	sanitizedProxy, proxyHost, proxyAuth := parseProxyWithAuth(rawProxy)
	if proxyAuth != nil {
		if err := m.secrets.PutJSONWithID(proxyAuthSecretID, "proxy_auth", proxyAuth); err == nil {
			m.mu.Lock()
			m.settings.Proxy = sanitizedProxy
			m.proxyHasAuth = true
			m.proxyAuthHost = proxyHost
			settingsCopy := m.settings
			m.mu.Unlock()
			if err := m.store.SaveSettings(settingsCopy); err == nil {
				stats.RowsScrubbed++
				dbModified = true
			}
		}
	} else {
		m.mu.Lock()
		m.loadProxyAuthStateLocked()
		m.mu.Unlock()
	}

	// 2. Scrub downloads table rows and track known download folders & sidecars.
	downloads, err := m.store.ListDownloads(store.DownloadFilter{})
	knownDirs := make(map[string]string)
	activeSidecars := make(map[string]bool)
	finishedIDs := make(map[string]bool)

	if err == nil {
		for i := range downloads {
			d := downloads[i]
			if strings.TrimSpace(d.FilePath) != "" {
				dir := filepath.Dir(d.FilePath)
				knownDirs[normalizePathKey(dir)] = dir
			}

			isFinished := d.Status == engine.StatusCompleted ||
				d.Status == engine.StatusCancelled ||
				d.Status == "canceled"

			cleanURL, urlAuth, hadURLUserinfo, _ := engine.ExtractAndStripURLUserinfo(d.URL)
			cleanFinal := engine.StripURLUserinfo(d.FinalURL)
			hadFinalUserinfo := cleanFinal != d.FinalURL
			pubHeaders, sensHeaders := engine.SplitHeaders(d.Headers)
			if hadURLUserinfo && urlAuth != "" {
				hasAuth := false
				for k := range sensHeaders {
					if strings.EqualFold(k, "Authorization") {
						hasAuth = true
						break
					}
				}
				if !hasAuth {
					sensHeaders = engine.MergeHeaders(sensHeaders, map[string]string{"Authorization": urlAuth})
				}
			}

			if isFinished {
				finishedIDs[d.ID] = true
				rowChanged := false
				if d.HeadersSecretID != "" {
					_ = m.secrets.Delete(d.HeadersSecretID)
					d.HeadersSecretID = ""
					rowChanged = true
				}
				if len(sensHeaders) > 0 || hadURLUserinfo || hadFinalUserinfo {
					d.Headers = pubHeaders
					if cleanURL != "" {
						d.URL = cleanURL
					}
					d.FinalURL = cleanFinal
					rowChanged = true
				}
				if rowChanged {
					if uErr := m.store.UpdateDownload(&d); uErr == nil {
						stats.RowsScrubbed++
						dbModified = true
					}
				}
				if d.FilePath != "" {
					scPath := engine.SidecarPath(d.FilePath)
					if err := os.Remove(scPath); err == nil {
						stats.SidecarsRemoved++
					}
				}
				continue
			}

			// Unfinished download.
			var scPath string
			if d.FilePath != "" {
				scPath = engine.SidecarPath(d.FilePath)
				activeSidecars[normalizePathKey(scPath)] = true
			}

			// Also inspect sidecar on disk for any legacy sensitive headers.
			var loadedSidecar *engine.DownloadState
			var sidecarNeedsRewrite bool
			if scPath != "" {
				if rawBytes, rErr := os.ReadFile(scPath); rErr == nil {
					if st, lErr := engine.LoadState(scPath); lErr == nil {
						loadedSidecar = st
						_, scSens := engine.SplitHeaders(st.Headers)
						if len(scSens) > 0 {
							sensHeaders = engine.MergeHeaders(scSens, sensHeaders)
							sidecarNeedsRewrite = true
						}
						if engine.StripURLUserinfo(st.URL) != st.URL || engine.StripURLUserinfo(st.FinalURL) != st.FinalURL {
							sidecarNeedsRewrite = true
						}
						if len(rawBytes) > 0 && d.HeadersSecretID != "" && st.HeadersSecretID != d.HeadersSecretID {
							sidecarNeedsRewrite = true
						}
					}
				}
			}

			rowChanged := false
			if len(sensHeaders) > 0 {
				// Merge with any already-sealed secret for this download.
				mergedSens := sensHeaders
				if d.HeadersSecretID != "" {
					var existing map[string]string
					if gErr := m.secrets.GetJSON(d.HeadersSecretID, &existing); gErr == nil {
						mergedSens = engine.MergeHeaders(existing, sensHeaders)
					}
					if pErr := m.secrets.PutJSONWithID(d.HeadersSecretID, "download_headers", mergedSens); pErr == nil {
						rowChanged = true
					}
				} else {
					if secID, pErr := m.secrets.PutJSON("download_headers", mergedSens); pErr == nil {
						d.HeadersSecretID = secID
						rowChanged = true
						sidecarNeedsRewrite = true
					}
				}
				d.Headers = pubHeaders
				rowChanged = true
			}
			if hadURLUserinfo && cleanURL != "" {
				d.URL = cleanURL
				rowChanged = true
			}
			if hadFinalUserinfo {
				d.FinalURL = cleanFinal
				rowChanged = true
			}
			if rowChanged {
				if uErr := m.store.UpdateDownload(&d); uErr == nil {
					stats.RowsScrubbed++
					dbModified = true
				}
			}

			if loadedSidecar != nil && (sidecarNeedsRewrite || loadedSidecar.HeadersSecretID != d.HeadersSecretID) {
				loadedSidecar.HeadersSecretID = d.HeadersSecretID
				if engine.SaveState(scPath, loadedSidecar) == nil {
					stats.SidecarsRewritten++
				}
			}
		}
	}

	// 3. Scan save folders of all known downloads for leftover .novadrop sidecars
	// belonging to finished/cancelled downloads or containing legacy headers.
	// Never touch any file that does not end with ".novadrop".
	for _, dir := range knownDirs {
		entries, rErr := os.ReadDir(dir)
		if rErr != nil {
			continue
		}
		for _, entry := range entries {
			if entry.IsDir() || !strings.HasSuffix(strings.ToLower(entry.Name()), ".novadrop") {
				continue
			}
			fullPath := filepath.Join(dir, entry.Name())
			if activeSidecars[normalizePathKey(fullPath)] {
				continue
			}
			st, lErr := engine.LoadState(fullPath)
			if lErr != nil {
				continue
			}
			isDead := finishedIDs[st.ID] ||
				st.Status == engine.StatusCompleted ||
				st.Status == engine.StatusCancelled ||
				st.Status == "canceled"
			if isDead {
				if os.Remove(fullPath) == nil {
					stats.SidecarsRemoved++
				}
				continue
			}
			if engine.HasSensitiveHeaders(st.Headers) ||
				engine.StripURLUserinfo(st.URL) != st.URL ||
				engine.StripURLUserinfo(st.FinalURL) != st.FinalURL {
				if engine.SaveState(fullPath, st) == nil {
					stats.SidecarsRewritten++
				}
			}
		}
	}

	if dbModified {
		_ = m.store.CheckpointAndVacuum()
	}

	if stats.RowsScrubbed > 0 || stats.SidecarsRewritten > 0 || stats.SidecarsRemoved > 0 {
		msg := "startup credential maintenance complete"
		if m.logf != nil {
			m.logf("%s: rows_scrubbed=%d sidecars_rewritten=%d sidecars_removed=%d",
				msg, stats.RowsScrubbed, stats.SidecarsRewritten, stats.SidecarsRemoved)
		} else {
			log.Printf("%s: rows_scrubbed=%d sidecars_rewritten=%d sidecars_removed=%d",
				msg, stats.RowsScrubbed, stats.SidecarsRewritten, stats.SidecarsRemoved)
		}
	}

	return stats
}

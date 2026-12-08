// Package torrentsvc wraps a single process-wide github.com/anacrolix/torrent
// client for NovaDrop, supporting magnet links, .torrent files, selective file
// downloads, upload rate limiting, seeding rules, and live peer/tracker details.
package torrentsvc

import (
	"bytes"
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/anacrolix/torrent"
	"github.com/anacrolix/torrent/metainfo"
	"github.com/anacrolix/torrent/storage"
	"golang.org/x/time/rate"

	"novadrop/internal/engine"
)

const (
	metadataTimeout = 60 * time.Second
	statsTickPeriod = 500 * time.Millisecond
	minUploadBurst  = 256 * 1024
)

// Config configures the daemon-wide BitTorrent Service.
type Config struct {
	DataDir          string
	ListenPort       int
	UploadLimitBps   int64
	SeedAfterFinish  bool
	SeedRatioLimit   float64
	SeedMinutesLimit int
	// DisableDiscovery disables DHT/PEX/Trackers (used in offline loopback tests).
	DisableDiscovery bool
}

// AddRequest carries either a magnet URI or a base64-encoded .torrent file.
type AddRequest struct {
	Magnet            string `json:"magnet,omitempty"`
	TorrentFileBase64 string `json:"torrentFileBase64,omitempty"`
}

// FileEntry describes one file inside a torrent.
type FileEntry struct {
	Index          int    `json:"index"`
	Path           string `json:"path"`
	Size           int64  `json:"size"`
	BytesCompleted int64  `json:"bytesCompleted,omitempty"`
	Selected       bool   `json:"selected,omitempty"`
}

// TorrentMetadata is returned by POST /api/v1/torrents after metadata resolves.
type TorrentMetadata struct {
	ID        string      `json:"id"`
	Name      string      `json:"name"`
	InfoHash  string      `json:"infoHash"`
	TotalSize int64       `json:"totalSize"`
	Files     []FileEntry `json:"files"`
}

// PeerEntry describes a connected BitTorrent peer for the UI Peers tab.
type PeerEntry struct {
	Address    string `json:"address"`
	ClientName string `json:"clientName"`
}

// TrackerEntry describes a torrent tracker URL for the UI Trackers tab.
type TrackerEntry struct {
	URL string `json:"url"`
}

// TorrentDetails provides full live inspection data for the UI Details tabs.
type TorrentDetails struct {
	ID          string         `json:"id"`
	Name        string         `json:"name"`
	InfoHash    string         `json:"infoHash"`
	TotalSize   int64          `json:"totalSize"`
	Downloaded  int64          `json:"downloaded"`
	Uploaded    int64          `json:"uploaded"`
	Ratio       float64        `json:"ratio"`
	Peers       int            `json:"peers"`
	Seeds       int            `json:"seeds"`
	DownloadBps int64          `json:"downloadBps"`
	UploadBps   int64          `json:"uploadBps"`
	Files       []FileEntry    `json:"files"`
	PeerList    []PeerEntry    `json:"peerList"`
	Trackers    []TrackerEntry `json:"trackers"`
}

// SeedingPolicy controls post-completion seeding behavior.
type SeedingPolicy struct {
	SeedAfterFinish  bool
	SeedRatioLimit   float64
	SeedMinutesLimit int
}

type managedTorrent struct {
	id            string
	downloadID    string
	name          string
	saveDir       string
	meta          metainfo.MetaInfo
	selectedIndex map[int]bool
	handle        *torrent.Torrent
	started       bool
	paused        bool
	completed     bool
	completedAt   time.Time
	lastRead      int64
	lastWritten   int64
	lastSampleAt  time.Time
	downloadBps   int64
	uploadBps     int64
	stopMonitor   context.CancelFunc
	monitorDone   chan struct{}
}

// Service owns the single BitTorrent client shared across NovaDrop.
type Service struct {
	client        *torrent.Client
	metaDir       string
	uploadLimiter *rate.Limiter

	mu       sync.Mutex
	policy   SeedingPolicy
	torrents map[string]*managedTorrent
	byDlID   map[string]*managedTorrent
	closed   bool
}

// New creates and starts a BitTorrent Service storing metadata inside
// <DataDir>/torrent-meta.
func New(cfg Config) (*Service, error) {
	if strings.TrimSpace(cfg.DataDir) == "" {
		return nil, errors.New("torrentsvc: DataDir is required")
	}
	metaDir := filepath.Join(cfg.DataDir, "torrent-meta")
	if err := os.MkdirAll(metaDir, 0o755); err != nil {
		return nil, fmt.Errorf("torrentsvc: create meta dir: %w", err)
	}

	uploadLim := rate.NewLimiter(rate.Inf, minUploadBurst)
	if cfg.UploadLimitBps > 0 {
		uploadLim.SetLimit(rate.Limit(cfg.UploadLimitBps))
	}

	tc := torrent.NewDefaultClientConfig()
	tc.DataDir = metaDir
	tc.ListenPort = cfg.ListenPort
	tc.Seed = true
	tc.NoDHT = cfg.DisableDiscovery
	tc.DisablePEX = cfg.DisableDiscovery
	tc.DisableTrackers = cfg.DisableDiscovery
	tc.DisableUTP = cfg.DisableDiscovery
	tc.DisableWebtorrent = true
	tc.UploadRateLimiter = uploadLim
	tc.DefaultStorage = storage.NewFileOpts(storage.NewFileClientOpts{
		ClientBaseDir:   metaDir,
		PieceCompletion: storage.NewMapPieceCompletion(),
	})

	cl, err := torrent.NewClient(tc)
	if err != nil {
		return nil, fmt.Errorf("torrentsvc: create torrent client: %w", err)
	}

	return &Service{
		client:        cl,
		metaDir:       metaDir,
		uploadLimiter: uploadLim,
		policy: SeedingPolicy{
			SeedAfterFinish:  cfg.SeedAfterFinish,
			SeedRatioLimit:   cfg.SeedRatioLimit,
			SeedMinutesLimit: cfg.SeedMinutesLimit,
		},
		torrents: make(map[string]*managedTorrent),
		byDlID:   make(map[string]*managedTorrent),
	}, nil
}

// ListenPort returns the actual TCP/UDP listening port bound by the client.
func (s *Service) ListenPort() int {
	return s.client.LocalPort()
}

// UpdatePolicy updates upload speed limiting and post-completion seeding rules live.
func (s *Service) UpdatePolicy(uploadLimitBps int64, policy SeedingPolicy) {
	if uploadLimitBps <= 0 {
		s.uploadLimiter.SetLimit(rate.Inf)
	} else {
		burst := int(uploadLimitBps)
		if burst < minUploadBurst {
			burst = minUploadBurst
		}
		s.uploadLimiter.SetBurst(burst)
		s.uploadLimiter.SetLimit(rate.Limit(uploadLimitBps))
	}

	s.mu.Lock()
	s.policy = policy
	s.mu.Unlock()
}

// Close stops all monitor goroutines and shuts down the BitTorrent client.
func (s *Service) Close() {
	s.mu.Lock()
	if s.closed {
		s.mu.Unlock()
		return
	}
	s.closed = true
	list := make([]*managedTorrent, 0, len(s.torrents))
	for _, mt := range s.torrents {
		list = append(list, mt)
	}
	s.mu.Unlock()

	for _, mt := range list {
		if mt.stopMonitor != nil {
			mt.stopMonitor()
			<-mt.monitorDone
		}
	}
	s.client.Close()
}

// Add parses a magnet URI or base64-encoded .torrent file, fetches metadata
// (up to 60 seconds), stages the torrent without downloading payload files yet,
// and returns its file list.
func (s *Service) Add(ctx context.Context, req AddRequest) (*TorrentMetadata, error) {
	magnet := strings.TrimSpace(req.Magnet)
	b64 := strings.TrimSpace(req.TorrentFileBase64)
	if magnet == "" && b64 == "" {
		return nil, errors.New("torrentsvc: magnet or torrentFileBase64 is required")
	}

	var (
		t   *torrent.Torrent
		err error
	)
	if magnet != "" {
		t, err = s.client.AddMagnet(magnet)
		if err != nil {
			return nil, fmt.Errorf("torrentsvc: parse magnet: %w", err)
		}
	} else {
		raw, decErr := base64.StdEncoding.DecodeString(b64)
		if decErr != nil {
			return nil, fmt.Errorf("torrentsvc: decode base64 torrent: %w", decErr)
		}
		mi, loadErr := metainfo.Load(bytes.NewReader(raw))
		if loadErr != nil {
			return nil, fmt.Errorf("torrentsvc: parse .torrent metainfo: %w", loadErr)
		}
		t, err = s.client.AddTorrent(mi)
		if err != nil {
			return nil, fmt.Errorf("torrentsvc: add torrent: %w", err)
		}
	}

	// Prevent payload transfer during metadata probe.
	t.DisallowDataDownload()
	t.DisallowDataUpload()

	metaCtx, cancel := context.WithTimeout(ctx, metadataTimeout)
	defer cancel()

	select {
	case <-t.GotInfo():
	case <-metaCtx.Done():
		t.Drop()
		return nil, errors.New("torrentsvc: timed out fetching torrent metadata")
	}

	id := t.InfoHash().HexString()
	mi := t.Metainfo()
	files := t.Files()
	entries := make([]FileEntry, len(files))
	var totalSize int64
	for i, f := range files {
		entries[i] = FileEntry{
			Index:    i,
			Path:     f.DisplayPath(),
			Size:     f.Length(),
			Selected: true,
		}
		totalSize += f.Length()
	}

	mt := &managedTorrent{
		id:     id,
		name:   t.Name(),
		meta:   mi,
		handle: t,
	}

	s.mu.Lock()
	s.torrents[id] = mt
	s.mu.Unlock()

	return &TorrentMetadata{
		ID:        id,
		Name:      mt.name,
		InfoHash:  id,
		TotalSize: totalSize,
		Files:     entries,
	}, nil
}

// GetStaged returns metadata for a staged or active torrent by ID.
func (s *Service) GetStaged(id string) (string, int64, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	mt, ok := s.torrents[id]
	if !ok {
		return "", 0, false
	}
	var total int64
	if mt.handle != nil {
		for _, f := range mt.handle.Files() {
			total += f.Length()
		}
	}
	return mt.name, total, true
}

// Start begins downloading selected fileIndexes of staged torrent id into
// saveDir, invoking onProgress every 500 ms and onComplete when finished.
func (s *Service) Start(
	id string,
	downloadID string,
	fileIndexes []int,
	saveDir string,
	onProgress func(engine.ProgressEvent),
	onComplete func(downloadID string, totalBytes int64),
) (int64, error) {
	s.mu.Lock()
	mt, ok := s.torrents[id]
	s.mu.Unlock()
	if !ok {
		return 0, fmt.Errorf("torrentsvc: torrent %q not found", id)
	}

	if err := os.MkdirAll(saveDir, 0o755); err != nil {
		return 0, fmt.Errorf("torrentsvc: create save dir: %w", err)
	}

	// Re-add torrent backed by payload storage in saveDir.
	if mt.handle != nil {
		mt.handle.Drop()
	}

	spec, err := torrent.TorrentSpecFromMetaInfoErr(&mt.meta)
	if err != nil {
		return 0, fmt.Errorf("torrentsvc: build torrent spec: %w", err)
	}
	if len(spec.PieceLayers) == 0 {
		spec.PieceLayers = nil
	}
	spec.Storage = storage.NewFileOpts(storage.NewFileClientOpts{
		ClientBaseDir:   saveDir,
		PieceCompletion: storage.NewMapPieceCompletion(),
	})

	t, _, err := s.client.AddTorrentSpec(spec)
	if err != nil {
		return 0, fmt.Errorf("torrentsvc: start torrent spec: %w", err)
	}
	<-t.GotInfo()

	selected := make(map[int]bool)
	if len(fileIndexes) == 0 {
		for i := range t.Files() {
			selected[i] = true
		}
	} else {
		for _, idx := range fileIndexes {
			selected[idx] = true
		}
	}

	var selectedTotal int64
	for i, f := range t.Files() {
		if selected[i] {
			f.SetPriority(torrent.PiecePriorityNormal)
			selectedTotal += f.Length()
		} else {
			f.SetPriority(torrent.PiecePriorityNone)
		}
	}

	t.AllowDataDownload()
	t.AllowDataUpload()

	monCtx, cancel := context.WithCancel(context.Background())
	monDone := make(chan struct{})

	s.mu.Lock()
	mt.downloadID = downloadID
	mt.saveDir = saveDir
	mt.selectedIndex = selected
	mt.handle = t
	mt.started = true
	mt.paused = false
	mt.completed = false
	mt.lastSampleAt = time.Now()
	mt.stopMonitor = cancel
	mt.monitorDone = monDone
	s.byDlID[downloadID] = mt
	s.mu.Unlock()

	go s.monitorTorrent(monCtx, monDone, mt, selectedTotal, onProgress, onComplete)
	return selectedTotal, nil
}

// AddPeer manually adds a peer ip:port to an active torrent (used in loopback
// swarm tests and private peer connections).
func (s *Service) AddPeer(id string, ip string, port int) error {
	s.mu.Lock()
	mt, ok := s.torrents[id]
	s.mu.Unlock()
	if !ok || mt.handle == nil {
		return fmt.Errorf("torrentsvc: torrent %q not active", id)
	}
	parsedIP := net.ParseIP(ip)
	if parsedIP == nil {
		return fmt.Errorf("torrentsvc: invalid peer IP %q", ip)
	}
	mt.handle.AddPeers([]torrent.PeerInfo{{
		Addr: &net.TCPAddr{IP: parsedIP, Port: port},
	}})
	return nil
}

// Pause pauses an active torrent by download ID or torrent ID.
func (s *Service) Pause(idOrDownloadID string) error {
	s.mu.Lock()
	mt := s.lookupLocked(idOrDownloadID)
	if mt == nil || mt.handle == nil {
		s.mu.Unlock()
		return errors.New("torrentsvc: torrent not found")
	}
	mt.paused = true
	h := mt.handle
	s.mu.Unlock()

	h.DisallowDataDownload()
	h.DisallowDataUpload()
	for _, f := range h.Files() {
		f.SetPriority(torrent.PiecePriorityNone)
	}
	return nil
}

// Resume resumes a paused torrent by download ID or torrent ID.
func (s *Service) Resume(idOrDownloadID string) error {
	s.mu.Lock()
	mt := s.lookupLocked(idOrDownloadID)
	if mt == nil || mt.handle == nil {
		s.mu.Unlock()
		return errors.New("torrentsvc: torrent not found")
	}
	mt.paused = false
	h := mt.handle
	selected := mt.selectedIndex
	s.mu.Unlock()

	for i, f := range h.Files() {
		if len(selected) == 0 || selected[i] {
			f.SetPriority(torrent.PiecePriorityNormal)
		} else {
			f.SetPriority(torrent.PiecePriorityNone)
		}
	}
	h.AllowDataDownload()
	h.AllowDataUpload()
	return nil
}

// Remove drops a torrent from the client and optionally deletes its files.
func (s *Service) Remove(idOrDownloadID string, deleteFiles bool) error {
	s.mu.Lock()
	mt := s.lookupLocked(idOrDownloadID)
	if mt == nil {
		s.mu.Unlock()
		return nil
	}
	delete(s.torrents, mt.id)
	if mt.downloadID != "" {
		delete(s.byDlID, mt.downloadID)
	}
	cancel := mt.stopMonitor
	done := mt.monitorDone
	h := mt.handle
	saveDir := mt.saveDir
	s.mu.Unlock()

	if cancel != nil {
		cancel()
		<-done
	}
	if h != nil {
		h.Drop()
	}
	if deleteFiles && saveDir != "" {
		_ = os.RemoveAll(saveDir)
	}
	return nil
}

// Details returns live files, peers, and trackers for the UI torrent inspector.
func (s *Service) Details(idOrDownloadID string) (*TorrentDetails, error) {
	s.mu.Lock()
	mt := s.lookupLocked(idOrDownloadID)
	if mt == nil || mt.handle == nil {
		s.mu.Unlock()
		return nil, errors.New("torrentsvc: torrent not found")
	}
	h := mt.handle
	selected := mt.selectedIndex
	dlBps := mt.downloadBps
	upBps := mt.uploadBps
	name := mt.name
	infoHash := mt.id
	meta := mt.meta
	s.mu.Unlock()

	files := h.Files()
	fileEntries := make([]FileEntry, len(files))
	var totalSize, downloaded int64
	for i, f := range files {
		sel := len(selected) == 0 || selected[i]
		comp := f.BytesCompleted()
		fileEntries[i] = FileEntry{
			Index:          i,
			Path:           f.DisplayPath(),
			Size:           f.Length(),
			BytesCompleted: comp,
			Selected:       sel,
		}
		if sel {
			totalSize += f.Length()
			downloaded += comp
		}
	}

	st := h.Stats()
	uploaded := st.BytesWrittenData.Int64()
	var ratio float64
	if downloaded > 0 {
		ratio = float64(uploaded) / float64(downloaded)
	}

	peerConns := h.PeerConns()
	peers := make([]PeerEntry, 0, len(peerConns))
	for _, pc := range peerConns {
		addr := ""
		if pc.RemoteAddr != nil {
			addr = pc.RemoteAddr.String()
		}
		clientName, _ := pc.PeerClientName.Load().(string)
		peers = append(peers, PeerEntry{
			Address:    addr,
			ClientName: clientName,
		})
	}

	seenTrackers := make(map[string]bool)
	var trackers []TrackerEntry
	for _, tier := range meta.UpvertedAnnounceList() {
		for _, u := range tier {
			if u != "" && !seenTrackers[u] {
				seenTrackers[u] = true
				trackers = append(trackers, TrackerEntry{URL: u})
			}
		}
	}
	if trackers == nil {
		trackers = []TrackerEntry{}
	}

	return &TorrentDetails{
		ID:          infoHash,
		Name:        name,
		InfoHash:    infoHash,
		TotalSize:   totalSize,
		Downloaded:  downloaded,
		Uploaded:    uploaded,
		Ratio:       ratio,
		Peers:       st.ActivePeers,
		Seeds:       st.ConnectedSeeders,
		DownloadBps: dlBps,
		UploadBps:   upBps,
		Files:       fileEntries,
		PeerList:    peers,
		Trackers:    trackers,
	}, nil
}

func (s *Service) lookupLocked(idOrDownloadID string) *managedTorrent {
	if mt, ok := s.torrents[idOrDownloadID]; ok {
		return mt
	}
	if mt, ok := s.byDlID[idOrDownloadID]; ok {
		return mt
	}
	return nil
}

func (s *Service) monitorTorrent(
	ctx context.Context,
	done chan struct{},
	mt *managedTorrent,
	selectedTotal int64,
	onProgress func(engine.ProgressEvent),
	onComplete func(downloadID string, totalBytes int64),
) {
	defer close(done)
	ticker := time.NewTicker(statsTickPeriod)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case now := <-ticker.C:
			s.mu.Lock()
			h := mt.handle
			paused := mt.paused
			completed := mt.completed
			completedAt := mt.completedAt
			selected := mt.selectedIndex
			policy := s.policy
			prevRead := mt.lastRead
			prevWritten := mt.lastWritten
			prevAt := mt.lastSampleAt
			s.mu.Unlock()

			if h == nil {
				return
			}

			var downloaded int64
			for i, f := range h.Files() {
				if len(selected) == 0 || selected[i] {
					downloaded += f.BytesCompleted()
				}
			}

			st := h.Stats()
			readTotal := st.BytesReadData.Int64()
			writtenTotal := st.BytesWrittenData.Int64()

			dt := now.Sub(prevAt).Seconds()
			if dt <= 0 {
				dt = 0.5
			}
			dlBps := int64(float64(readTotal-prevRead) / dt)
			if dlBps < 0 {
				dlBps = 0
			}
			upBps := int64(float64(writtenTotal-prevWritten) / dt)
			if upBps < 0 {
				upBps = 0
			}

			var ratio float64
			if downloaded > 0 {
				ratio = float64(writtenTotal) / float64(downloaded)
			}

			var eta int64 = -1
			if selectedTotal > 0 {
				if downloaded >= selectedTotal {
					eta = 0
				} else if dlBps > 0 {
					eta = (selectedTotal - downloaded) / dlBps
				}
			}

			s.mu.Lock()
			mt.lastRead = readTotal
			mt.lastWritten = writtenTotal
			mt.lastSampleAt = now
			mt.downloadBps = dlBps
			mt.uploadBps = upBps
			s.mu.Unlock()

			justCompleted := false
			if !completed && selectedTotal > 0 && downloaded >= selectedTotal {
				justCompleted = true
				s.mu.Lock()
				mt.completed = true
				mt.completedAt = now
				completed = true
				completedAt = now
				s.mu.Unlock()

				if !policy.SeedAfterFinish {
					h.DisallowDataUpload()
				}
			}

			// Enforce optional post-completion seeding limits.
			if completed && policy.SeedAfterFinish {
				stopSeeding := false
				if policy.SeedRatioLimit > 0 && ratio >= policy.SeedRatioLimit {
					stopSeeding = true
				}
				if policy.SeedMinutesLimit > 0 && now.Sub(completedAt) >= time.Duration(policy.SeedMinutesLimit)*time.Minute {
					stopSeeding = true
				}
				if stopSeeding {
					h.DisallowDataUpload()
				}
			}

			status := engine.StatusDownloading
			if paused {
				status = engine.StatusPaused
			} else if completed {
				status = engine.StatusCompleted
			}

			if onProgress != nil {
				onProgress(engine.ProgressEvent{
					ID:          mt.downloadID,
					Status:      status,
					TotalSize:   selectedTotal,
					Downloaded:  downloaded,
					SpeedBps:    dlBps,
					ETASeconds:  eta,
					ActiveConns: st.ActivePeers,
					Peers:       st.ActivePeers,
					Seeds:       st.ConnectedSeeders,
					Ratio:       ratio,
					UploadBps:   upBps,
				})
			}

			if justCompleted && onComplete != nil {
				onComplete(mt.downloadID, selectedTotal)
			}
		}
	}
}

package torrentsvc

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/anacrolix/torrent"
	"github.com/anacrolix/torrent/bencode"
	"github.com/anacrolix/torrent/metainfo"
	"github.com/anacrolix/torrent/storage"

	"novadrop/internal/engine"
)

func TestTorrentSvc_LoopbackSeedAndLeechHash(t *testing.T) {
	// 1. Create a deterministic 512 KiB payload file for the seeder.
	seedDir := t.TempDir()
	payloadPath := filepath.Join(seedDir, "sample.bin")
	payload := make([]byte, 512*1024)
	for i := range payload {
		payload[i] = byte((i*31 + 17) & 0xff)
	}
	if err := os.WriteFile(payloadPath, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	wantSum := sha256.Sum256(payload)
	wantHash := hex.EncodeToString(wantSum[:])

	// 2. Build a .torrent metainfo for sample.bin.
	info := metainfo.Info{PieceLength: 32 * 1024}
	if err := info.BuildFromFilePath(payloadPath); err != nil {
		t.Fatalf("BuildFromFilePath: %v", err)
	}
	infoBytes, err := bencode.Marshal(info)
	if err != nil {
		t.Fatalf("bencode info: %v", err)
	}
	mi := metainfo.MetaInfo{InfoBytes: infoBytes}
	var torrentBuf bytes.Buffer
	if err := mi.Write(&torrentBuf); err != nil {
		t.Fatalf("write metainfo: %v", err)
	}

	// 3. Start an in-process anacrolix seeder on loopback.
	seedCfg := torrent.NewDefaultClientConfig()
	seedCfg.DataDir = seedDir
	seedCfg.ListenPort = 0
	seedCfg.Seed = true
	seedCfg.NoDHT = true
	seedCfg.DisablePEX = true
	seedCfg.DisableTrackers = true
	seedCfg.DisableUTP = true
	seedCfg.DisableWebtorrent = true
	seedCfg.DefaultStorage = storage.NewFileOpts(storage.NewFileClientOpts{
		ClientBaseDir:   seedDir,
		PieceCompletion: storage.NewMapPieceCompletion(),
	})

	seeder, err := torrent.NewClient(seedCfg)
	if err != nil {
		t.Fatalf("start seeder client: %v", err)
	}
	defer seeder.Close()

	seedTorrent, err := seeder.AddTorrent(&mi)
	if err != nil {
		t.Fatalf("seeder AddTorrent: %v", err)
	}
	<-seedTorrent.GotInfo()
	seedTorrent.VerifyData()

	// 4. Start our torrentsvc.Service leecher on loopback.
	svc, err := New(Config{
		DataDir:          t.TempDir(),
		ListenPort:       0,
		DisableDiscovery: true,
	})
	if err != nil {
		t.Fatalf("torrentsvc.New: %v", err)
	}
	defer svc.Close()

	meta, err := svc.Add(context.Background(), AddRequest{
		TorrentFileBase64: base64.StdEncoding.EncodeToString(torrentBuf.Bytes()),
	})
	if err != nil {
		t.Fatalf("svc.Add: %v", err)
	}
	if meta.Name != "sample.bin" || len(meta.Files) != 1 || meta.TotalSize != int64(len(payload)) {
		t.Fatalf("unexpected torrent metadata: %+v", meta)
	}

	leechDir := t.TempDir()
	doneCh := make(chan int64, 1)
	if _, err := svc.Start(
		meta.ID,
		"dl-torrent-1",
		[]int{0},
		leechDir,
		func(_ engine.ProgressEvent) {},
		func(_ string, total int64) {
			select {
			case doneCh <- total:
			default:
			}
		},
	); err != nil {
		t.Fatalf("svc.Start: %v", err)
	}

	if err := svc.AddPeer(meta.ID, "127.0.0.1", seeder.LocalPort()); err != nil {
		t.Fatalf("svc.AddPeer: %v", err)
	}

	select {
	case total := <-doneCh:
		if total != int64(len(payload)) {
			t.Fatalf("completed total = %d, want %d", total, len(payload))
		}
	case <-time.After(20 * time.Second):
		t.Fatal("timed out waiting for loopback torrent download to complete")
	}

	gotBytes, err := os.ReadFile(filepath.Join(leechDir, "sample.bin"))
	if err != nil {
		t.Fatalf("read leeched file: %v", err)
	}
	gotSum := sha256.Sum256(gotBytes)
	gotHash := hex.EncodeToString(gotSum[:])
	if gotHash != wantHash {
		t.Fatalf("SHA-256 mismatch: got %s, want %s", gotHash, wantHash)
	}

	details, err := svc.Details("dl-torrent-1")
	if err != nil {
		t.Fatalf("svc.Details: %v", err)
	}
	if details.Downloaded != int64(len(payload)) || len(details.Files) != 1 {
		t.Fatalf("unexpected torrent details: %+v", details)
	}
}

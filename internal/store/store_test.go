package store

import (
	"crypto/rand"
	"database/sql"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"novadrop/internal/engine"
)

func TestStore_FreshDBGetsFullSchema(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "novadrop.db")
	st, err := Open(dbPath)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	defer st.Close()

	if warn := st.RecoveryWarning(); warn != "" {
		t.Fatalf("unexpected recovery warning on fresh DB: %s", warn)
	}

	ver, err := st.SchemaVersion()
	if err != nil {
		t.Fatalf("SchemaVersion: %v", err)
	}
	if ver != LatestSchemaVersion() {
		t.Fatalf("SchemaVersion = %d, want %d", ver, LatestSchemaVersion())
	}

	// Verify every contract column exists on downloads.
	wantCols := []string{
		"id", "kind", "url", "final_url", "file_path", "file_name", "category",
		"total_size", "downloaded", "status", "created_at", "finished_at",
		"last_try_at", "description", "referer", "user_agent", "headers_json",
		"headers_secret_id", "max_conns", "speed_limit", "queue_id", "error_message",
	}
	gotCols := tableColumns(t, st.db, "downloads")
	for _, col := range wantCols {
		if !gotCols[col] {
			t.Errorf("fresh downloads table missing column %q (have: %v)", col, gotCols)
		}
	}

	// Verify required tables exist and default Main queue is seeded.
	for _, tbl := range []string{"downloads", "queues", "settings", "host_limits", "secrets"} {
		if len(tableColumns(t, st.db, tbl)) == 0 {
			t.Errorf("expected table %q to exist", tbl)
		}
	}

	q, err := st.GetQueue(DefaultQueueID)
	if err != nil {
		t.Fatalf("GetQueue(main): %v", err)
	}
	if q.Name != "Main" || q.MaxConcurrent != 3 || !q.Enabled {
		t.Fatalf("unexpected default Main queue: %+v", q)
	}
}

func TestStore_OldSchemaWithoutFinalURLMigratesAndKeepsRows(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "novadrop.db")

	// Create an old-schema database missing final_url, kind, and error_message
	// (the exact failure mode that broke migration 1 previously).
	rawDB, err := sql.Open("sqlite", dbPath)
	if err != nil {
		t.Fatalf("sql.Open: %v", err)
	}
	oldDDL := `
		CREATE TABLE downloads (
			id TEXT PRIMARY KEY,
			url TEXT NOT NULL,
			file_path TEXT NOT NULL DEFAULT '',
			file_name TEXT NOT NULL DEFAULT '',
			category TEXT NOT NULL DEFAULT 'General',
			total_size INTEGER NOT NULL DEFAULT -1,
			downloaded INTEGER NOT NULL DEFAULT 0,
			status TEXT NOT NULL DEFAULT 'queued',
			created_at TEXT NOT NULL,
			finished_at TEXT NOT NULL DEFAULT '',
			last_try_at TEXT NOT NULL DEFAULT '',
			description TEXT NOT NULL DEFAULT '',
			referer TEXT NOT NULL DEFAULT '',
			user_agent TEXT NOT NULL DEFAULT '',
			headers_json TEXT NOT NULL DEFAULT '{}',
			max_conns INTEGER NOT NULL DEFAULT 8,
			speed_limit INTEGER NOT NULL DEFAULT 0,
			queue_id TEXT NOT NULL DEFAULT 'main'
		);
		INSERT INTO downloads (id, url, file_path, file_name, category, total_size, downloaded, status, created_at, description)
		VALUES ('legacy-1', 'https://example.com/old.zip', '/dl/old.zip', 'old.zip', 'Compressed', 4096, 2048, 'paused', '2026-01-01T00:00:00Z', 'keep me');
	`
	if _, err := rawDB.Exec(oldDDL); err != nil {
		_ = rawDB.Close()
		t.Fatalf("seed old DB: %v", err)
	}
	if err := rawDB.Close(); err != nil {
		t.Fatalf("close old DB: %v", err)
	}

	// Now open with Store.Open: it must upgrade cleanly without losing rows or
	// triggering corrupted-DB recovery.
	st, err := Open(dbPath)
	if err != nil {
		t.Fatalf("Open old DB failed: %v", err)
	}
	defer st.Close()

	if warn := st.RecoveryWarning(); warn != "" {
		t.Fatalf("expected clean migration without recovery fallback, got warning: %s", warn)
	}

	ver, err := st.SchemaVersion()
	if err != nil {
		t.Fatalf("SchemaVersion: %v", err)
	}
	if ver != LatestSchemaVersion() {
		t.Fatalf("SchemaVersion = %d, want %d", ver, LatestSchemaVersion())
	}

	got, err := st.GetDownload("legacy-1")
	if err != nil {
		t.Fatalf("GetDownload(legacy-1) after migration: %v", err)
	}
	if got.URL != "https://example.com/old.zip" || got.FileName != "old.zip" || got.Downloaded != 2048 || got.Description != "keep me" {
		t.Fatalf("migrated row data lost or altered: %+v", got)
	}
	if got.Kind != KindHTTP {
		t.Fatalf("migrated row Kind = %q, want %q", got.Kind, KindHTTP)
	}

	// Verify new columns work for updates and duplicate lookups.
	got.FinalURL = "https://cdn.example.com/old.zip"
	got.ErrorMessage = "none"
	if err := st.UpdateDownload(got); err != nil {
		t.Fatalf("UpdateDownload after migration: %v", err)
	}
	dup, err := st.FindUnfinishedByFinalURL("https://cdn.example.com/old.zip")
	if err != nil || dup.ID != "legacy-1" {
		t.Fatalf("FindUnfinishedByFinalURL after migration = (%+v, %v), want legacy-1", dup, err)
	}
}

func TestStore_CorruptedFileTriggersBackupAndRecreate(t *testing.T) {
	dir := t.TempDir()
	dbPath := filepath.Join(dir, "novadrop.db")

	garbage := make([]byte, 4096)
	if _, err := rand.Read(garbage); err != nil {
		t.Fatalf("rand.Read: %v", err)
	}
	if err := os.WriteFile(dbPath, garbage, 0o600); err != nil {
		t.Fatalf("write corrupted db: %v", err)
	}
	if err := os.WriteFile(dbPath+"-wal", []byte("corrupt-wal"), 0o600); err != nil {
		t.Fatalf("write corrupted wal: %v", err)
	}
	if err := os.WriteFile(dbPath+"-shm", []byte("corrupt-shm"), 0o600); err != nil {
		t.Fatalf("write corrupted shm: %v", err)
	}

	st, err := Open(dbPath)
	if err != nil {
		t.Fatalf("Open on corrupted db should recover, got error: %v", err)
	}
	defer st.Close()

	warn := st.RecoveryWarning()
	if warn == "" || !strings.Contains(warn, "novadrop.db.broken-") {
		t.Fatalf("expected recovery warning mentioning backup file, got %q", warn)
	}

	// Verify broken DB and its -wal/-shm files were quarantined.
	brokenMatches, err := filepath.Glob(filepath.Join(dir, "novadrop.db.broken-*"))
	if err != nil {
		t.Fatalf("glob broken files: %v", err)
	}
	var hasBase, hasWal, hasShm bool
	for _, m := range brokenMatches {
		switch {
		case strings.HasSuffix(m, "-wal"):
			hasWal = true
		case strings.HasSuffix(m, "-shm"):
			hasShm = true
		default:
			hasBase = true
		}
	}
	if !hasBase || !hasWal || !hasShm {
		t.Fatalf("expected base, -wal, and -shm backups, got: %v", brokenMatches)
	}

	// Fresh database must be fully operational.
	ver, err := st.SchemaVersion()
	if err != nil || ver != LatestSchemaVersion() {
		t.Fatalf("fresh DB SchemaVersion = (%d, %v), want (%d, nil)", ver, err, LatestSchemaVersion())
	}
	if err := st.CreateDownload(&DownloadRecord{
		ID:       "after-recovery",
		URL:      "https://example.com/fresh.bin",
		FileName: "fresh.bin",
		Status:   engine.StatusQueued,
	}); err != nil {
		t.Fatalf("CreateDownload on recreated DB: %v", err)
	}
}

func TestStore_MigrationsIdempotentNoOp(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "novadrop.db")
	st, err := Open(dbPath)
	if err != nil {
		t.Fatalf("first Open: %v", err)
	}
	if err := st.CreateDownload(&DownloadRecord{
		ID:       "keep-1",
		URL:      "https://example.com/keep.bin",
		FileName: "keep.bin",
		Status:   engine.StatusQueued,
	}); err != nil {
		t.Fatalf("CreateDownload: %v", err)
	}

	// Running migrate() directly a second time must be a no-op.
	if err := st.migrate(); err != nil {
		t.Fatalf("second migrate() call: %v", err)
	}
	if err := st.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}

	// Re-opening the same DB must also be a clean no-op keeping all data.
	st2, err := Open(dbPath)
	if err != nil {
		t.Fatalf("second Open: %v", err)
	}
	defer st2.Close()

	if st2.RecoveryWarning() != "" {
		t.Fatalf("unexpected recovery warning on reopen: %s", st2.RecoveryWarning())
	}
	ver, err := st2.SchemaVersion()
	if err != nil || ver != LatestSchemaVersion() {
		t.Fatalf("SchemaVersion on reopen = (%d, %v), want %d", ver, err, LatestSchemaVersion())
	}
	if _, err := st2.GetDownload("keep-1"); err != nil {
		t.Fatalf("existing row missing after reopen: %v", err)
	}
}

func TestStore_DownloadsCRUDAndFilters(t *testing.T) {
	st, err := OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	d1 := &DownloadRecord{
		ID:        "dl-1",
		Kind:      KindHTTP,
		URL:       "https://example.com/a.zip",
		FinalURL:  "https://cdn.example.com/a.zip",
		FilePath:  "/downloads/Compressed/a.zip",
		FileName:  "a.zip",
		Category:  "Compressed",
		TotalSize: 1024,
		Status:    engine.StatusQueued,
		Headers:   map[string]string{"User-Agent": "TestUA"},
		MaxConns:  8,
		QueueID:   DefaultQueueID,
	}
	if err := st.CreateDownload(d1); err != nil {
		t.Fatalf("CreateDownload: %v", err)
	}

	got, err := st.GetDownload("dl-1")
	if err != nil {
		t.Fatalf("GetDownload: %v", err)
	}
	if got.FileName != "a.zip" || got.Headers["User-Agent"] != "TestUA" {
		t.Fatalf("unexpected download: %+v", got)
	}

	dup, err := st.FindUnfinishedByFinalURL("https://cdn.example.com/a.zip")
	if err != nil {
		t.Fatalf("FindUnfinishedByFinalURL: %v", err)
	}
	if dup.ID != "dl-1" {
		t.Fatalf("duplicate ID = %q, want dl-1", dup.ID)
	}

	got.Status = engine.StatusCompleted
	got.Downloaded = 1024
	if err := st.UpdateDownload(got); err != nil {
		t.Fatalf("UpdateDownload: %v", err)
	}

	if _, err := st.FindUnfinishedByFinalURL("https://cdn.example.com/a.zip"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("completed download should not match unfinished duplicate, err=%v", err)
	}

	list, err := st.ListDownloads(DownloadFilter{Status: engine.StatusCompleted, Category: "Compressed"})
	if err != nil {
		t.Fatalf("ListDownloads: %v", err)
	}
	if len(list) != 1 || list[0].ID != "dl-1" {
		t.Fatalf("unexpected filtered list: %+v", list)
	}

	if err := st.DeleteDownload("dl-1"); err != nil {
		t.Fatalf("DeleteDownload: %v", err)
	}
	if _, err := st.GetDownload("dl-1"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("expected ErrNotFound after delete, got %v", err)
	}
}

func TestStore_QueuesAndSettings(t *testing.T) {
	st, err := OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	night := &QueueRecord{
		ID:            "night",
		Name:          "Overnight",
		MaxConcurrent: 2,
		Enabled:       true,
		StartTime:     "01:00",
		StopTime:      "07:00",
		DaysMask:      127,
		OnFinish:      OnFinishShutdown,
	}
	if err := st.CreateQueue(night); err != nil {
		t.Fatalf("CreateQueue: %v", err)
	}

	byName, err := st.GetQueue("overnight")
	if err != nil {
		t.Fatalf("GetQueue by name: %v", err)
	}
	if byName.ID != "night" || byName.OnFinish != OnFinishShutdown {
		t.Fatalf("unexpected queue: %+v", byName)
	}

	if err := st.DeleteQueue(DefaultQueueID); err == nil {
		t.Fatal("expected error deleting Main queue")
	}
	if err := st.DeleteQueue("night"); err != nil {
		t.Fatalf("DeleteQueue(night): %v", err)
	}

	cfg := DefaultSettings("/dl")
	cfg.MaxConnsDefault = 12
	cfg.GlobalSpeedLimit = 5_000_000
	cfg.Theme = "dark"
	if err := st.SaveSettings(cfg); err != nil {
		t.Fatalf("SaveSettings: %v", err)
	}

	loaded, err := st.LoadSettings("/dl")
	if err != nil {
		t.Fatalf("LoadSettings: %v", err)
	}
	if loaded.MaxConnsDefault != 12 || loaded.GlobalSpeedLimit != 5_000_000 || loaded.Theme != "dark" {
		t.Fatalf("unexpected loaded settings: %+v", loaded)
	}
}

func TestStore_HostLimitStore(t *testing.T) {
	st, err := OpenInMemory()
	if err != nil {
		t.Fatalf("OpenInMemory: %v", err)
	}
	defer st.Close()

	// Compile-time interface check against engine.HostLimitStore.
	var hls engine.HostLimitStore = st

	if _, ok := hls.GetHostLimit("cdn.example.com"); ok {
		t.Fatal("expected no limit initially")
	}
	hls.SetHostLimit("CDN.Example.Com", 2)
	got, ok := hls.GetHostLimit("cdn.example.com")
	if !ok || got != 2 {
		t.Fatalf("GetHostLimit = (%d, %v), want (2, true)", got, ok)
	}
	hls.SetHostLimit("cdn.example.com", 4)
	got, ok = hls.GetHostLimit("cdn.example.com")
	if !ok || got != 4 {
		t.Fatalf("updated GetHostLimit = (%d, %v), want (4, true)", got, ok)
	}
}

func TestStore_MigrateFrom100Fixture(t *testing.T) {
	fixturePath := filepath.Join("testdata", "novadrop-1.0.0.db")
	raw, err := os.ReadFile(fixturePath)
	if err != nil {
		t.Fatalf("read 1.0.0 fixture %s: %v", fixturePath, err)
	}
	copyPath := filepath.Join(t.TempDir(), "novadrop.db")
	if err := os.WriteFile(copyPath, raw, 0o600); err != nil {
		t.Fatalf("copy fixture: %v", err)
	}

	st, err := Open(copyPath)
	if err != nil {
		t.Fatalf("Open(1.0.0 fixture): %v", err)
	}
	defer st.Close()

	if warn := st.RecoveryWarning(); warn != "" {
		t.Fatalf("unexpected recovery warning migrating 1.0.0 fixture: %s", warn)
	}
	ver, err := st.SchemaVersion()
	if err != nil {
		t.Fatalf("SchemaVersion: %v", err)
	}
	if ver != 3 {
		t.Fatalf("SchemaVersion = %d, want 3", ver)
	}

	if len(tableColumns(t, st.db, "secrets")) == 0 {
		t.Fatal("expected secrets table after migration v3")
	}
	if !tableColumns(t, st.db, "downloads")["headers_secret_id"] {
		t.Fatal("expected downloads.headers_secret_id after migration v3")
	}

	dl, err := st.GetDownload("dl-100-paused")
	if err != nil {
		t.Fatalf("GetDownload(dl-100-paused): %v", err)
	}
	if dl.FileName != "archive.zip" || dl.Downloaded != 524288 || dl.Headers["X-Custom"] != "keep-v100" {
		t.Fatalf("paused download altered during migration: %+v", dl)
	}
	if dl.Headers["Authorization"] != "Bearer CANARY-AUTH-7f3a" || dl.Headers["Cookie"] != "sid=CANARY-COOKIE-91bc" {
		t.Fatalf("expected original headers intact prior to scrub: %+v", dl.Headers)
	}

	cfg, err := st.LoadSettings("/dl")
	if err != nil {
		t.Fatalf("LoadSettings: %v", err)
	}
	if cfg.Theme != "dark" || cfg.MaxConnsDefault != 6 {
		t.Fatalf("settings lost during migration: %+v", cfg)
	}
	if !strings.Contains(cfg.Proxy, "proxy.example.test:8080") {
		t.Fatalf("proxy setting lost during migration: %q", cfg.Proxy)
	}

	// Verify secret blob CRUD works on the migrated DB.
	if err := st.PutSecretBlob("sec_test", "test", []byte{1, 2, 3, 4}, "2026-10-02T00:00:00Z"); err != nil {
		t.Fatalf("PutSecretBlob: %v", err)
	}
	scope, blob, err := st.GetSecretBlob("sec_test")
	if err != nil || scope != "test" || len(blob) != 4 {
		t.Fatalf("GetSecretBlob = (%q, %v, %v)", scope, blob, err)
	}
	if err := st.DeleteSecretBlob("sec_test"); err != nil {
		t.Fatalf("DeleteSecretBlob: %v", err)
	}
	if _, _, err := st.GetSecretBlob("sec_test"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("GetSecretBlob after delete = %v, want ErrNotFound", err)
	}
}

func tableColumns(t *testing.T, db *sql.DB, table string) map[string]bool {
	t.Helper()
	rows, err := db.Query("PRAGMA table_info(" + table + ");")
	if err != nil {
		t.Fatalf("PRAGMA table_info(%s): %v", table, err)
	}
	defer rows.Close()
	cols := make(map[string]bool)
	for rows.Next() {
		var (
			cid       int
			name      string
			colType   string
			notNull   int
			dfltValue sql.NullString
			pk        int
		)
		if err := rows.Scan(&cid, &name, &colType, &notNull, &dfltValue, &pk); err != nil {
			t.Fatalf("scan table_info(%s): %v", table, err)
		}
		cols[name] = true
	}
	return cols
}

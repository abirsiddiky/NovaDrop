package store

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	_ "modernc.org/sqlite" // Pure-Go SQLite driver (no CGO).
)

// Store wraps NovaDrop's SQLite database using WAL mode and a single writer
// connection to guarantee serialized, contention-free writes.
type Store struct {
	db              *sql.DB
	recoveryWarning string
}

type migration struct {
	version int
	run     func(tx *sql.Tx) error
}

// migrations are strictly append-only and NEVER edited after shipping.
// Every schema change after migration 1 must be added as a new numbered entry.
var migrations = []migration{
	{
		// Migration 1: original baseline schema (immutable).
		// Kept compatible with databases created before final_url/kind/error_message existed.
		version: 1,
		run: func(tx *sql.Tx) error {
			stmts := []string{
				`CREATE TABLE IF NOT EXISTS downloads (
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
				);`,
				`CREATE TABLE IF NOT EXISTS queues (
					id TEXT PRIMARY KEY,
					name TEXT NOT NULL UNIQUE,
					max_concurrent INTEGER NOT NULL DEFAULT 3,
					enabled INTEGER NOT NULL DEFAULT 1,
					start_time TEXT NOT NULL DEFAULT '',
					stop_time TEXT NOT NULL DEFAULT '',
					days_mask INTEGER NOT NULL DEFAULT 127,
					on_finish TEXT NOT NULL DEFAULT 'none'
				);`,
				`INSERT OR IGNORE INTO queues (id, name, max_concurrent, enabled, start_time, stop_time, days_mask, on_finish)
				 VALUES ('main', 'Main', 3, 1, '', '', 127, 'none');`,
				`CREATE TABLE IF NOT EXISTS settings (
					key TEXT PRIMARY KEY,
					value_json TEXT NOT NULL
				);`,
				`CREATE TABLE IF NOT EXISTS host_limits (
					host TEXT PRIMARY KEY,
					max_conns INTEGER NOT NULL
				);`,
			}
			for _, stmt := range stmts {
				if _, err := tx.Exec(stmt); err != nil {
					return err
				}
			}
			for _, idx := range []struct {
				col  string
				stmt string
			}{
				{"status", `CREATE INDEX IF NOT EXISTS idx_downloads_status ON downloads(status);`},
				{"queue_id", `CREATE INDEX IF NOT EXISTS idx_downloads_queue ON downloads(queue_id);`},
				{"category", `CREATE INDEX IF NOT EXISTS idx_downloads_category ON downloads(category);`},
			} {
				if ok, err := hasColumn(tx, "downloads", idx.col); err != nil {
					return err
				} else if ok {
					if _, err := tx.Exec(idx.stmt); err != nil {
						return err
					}
				}
			}
			return nil
		},
	},
	{
		// Migration 2: add all columns required by the full contract schema
		// safely via addColumnIfMissing, and create the final_url index.
		version: 2,
		run: func(tx *sql.Tx) error {
			downloadCols := []struct {
				name string
				def  string
			}{
				{"kind", "TEXT NOT NULL DEFAULT 'http'"},
				{"final_url", "TEXT NOT NULL DEFAULT ''"},
				{"file_path", "TEXT NOT NULL DEFAULT ''"},
				{"file_name", "TEXT NOT NULL DEFAULT ''"},
				{"category", "TEXT NOT NULL DEFAULT 'General'"},
				{"total_size", "INTEGER NOT NULL DEFAULT -1"},
				{"downloaded", "INTEGER NOT NULL DEFAULT 0"},
				{"status", "TEXT NOT NULL DEFAULT 'queued'"},
				{"created_at", "TEXT NOT NULL DEFAULT ''"},
				{"finished_at", "TEXT NOT NULL DEFAULT ''"},
				{"last_try_at", "TEXT NOT NULL DEFAULT ''"},
				{"description", "TEXT NOT NULL DEFAULT ''"},
				{"referer", "TEXT NOT NULL DEFAULT ''"},
				{"user_agent", "TEXT NOT NULL DEFAULT ''"},
				{"headers_json", "TEXT NOT NULL DEFAULT '{}'"},
				{"max_conns", "INTEGER NOT NULL DEFAULT 8"},
				{"speed_limit", "INTEGER NOT NULL DEFAULT 0"},
				{"queue_id", "TEXT NOT NULL DEFAULT 'main'"},
				{"error_message", "TEXT NOT NULL DEFAULT ''"},
			}
			for _, c := range downloadCols {
				if err := addColumnIfMissing(tx, "downloads", c.name, c.def); err != nil {
					return err
				}
			}

			queueCols := []struct {
				name string
				def  string
			}{
				{"max_concurrent", "INTEGER NOT NULL DEFAULT 3"},
				{"enabled", "INTEGER NOT NULL DEFAULT 1"},
				{"start_time", "TEXT NOT NULL DEFAULT ''"},
				{"stop_time", "TEXT NOT NULL DEFAULT ''"},
				{"days_mask", "INTEGER NOT NULL DEFAULT 127"},
				{"on_finish", "TEXT NOT NULL DEFAULT 'none'"},
			}
			for _, c := range queueCols {
				if err := addColumnIfMissing(tx, "queues", c.name, c.def); err != nil {
					return err
				}
			}

			indexes := []string{
				`CREATE INDEX IF NOT EXISTS idx_downloads_status ON downloads(status);`,
				`CREATE INDEX IF NOT EXISTS idx_downloads_queue ON downloads(queue_id);`,
				`CREATE INDEX IF NOT EXISTS idx_downloads_category ON downloads(category);`,
				`CREATE INDEX IF NOT EXISTS idx_downloads_final_url ON downloads(final_url);`,
				`CREATE TABLE IF NOT EXISTS queues (
					id TEXT PRIMARY KEY,
					name TEXT NOT NULL UNIQUE,
					max_concurrent INTEGER NOT NULL DEFAULT 3,
					enabled INTEGER NOT NULL DEFAULT 1,
					start_time TEXT NOT NULL DEFAULT '',
					stop_time TEXT NOT NULL DEFAULT '',
					days_mask INTEGER NOT NULL DEFAULT 127,
					on_finish TEXT NOT NULL DEFAULT 'none'
				);`,
				`INSERT OR IGNORE INTO queues (id, name, max_concurrent, enabled, start_time, stop_time, days_mask, on_finish)
				 VALUES ('main', 'Main', 3, 1, '', '', 127, 'none');`,
			}
			for _, stmt := range indexes {
				if _, err := tx.Exec(stmt); err != nil {
					return err
				}
			}
			return nil
		},
	},
	{
		// Migration 3: add protected secrets table and downloads.headers_secret_id.
		version: 3,
		run: func(tx *sql.Tx) error {
			if _, err := tx.Exec(`CREATE TABLE IF NOT EXISTS secrets (
				id TEXT PRIMARY KEY,
				scope TEXT NOT NULL,
				blob BLOB NOT NULL,
				created_at TEXT NOT NULL
			);`); err != nil {
				return err
			}
			if err := addColumnIfMissing(tx, "downloads", "headers_secret_id", "TEXT NOT NULL DEFAULT ''"); err != nil {
				return err
			}
			return nil
		},
	},
}

// LatestSchemaVersion returns the highest defined migration number.
func LatestSchemaVersion() int {
	if len(migrations) == 0 {
		return 0
	}
	return migrations[len(migrations)-1].version
}

// Open opens (or creates) the SQLite database at dbPath, enables WAL mode,
// configures a single writer connection, and applies pending schema migrations.
//
// Safety net: if opening or migrating an existing database fails for any
// reason (such as file corruption), Open closes the database, renames the
// broken database and its -wal/-shm sidecars to
// `<dbPath>.broken-<yyyymmdd-hhmmss>`, and creates a fresh database, recording
// a warning accessible via RecoveryWarning().
func Open(dbPath string) (*Store, error) {
	if strings.TrimSpace(dbPath) == "" {
		return nil, errors.New("store: dbPath is empty")
	}
	if err := os.MkdirAll(filepath.Dir(dbPath), 0o755); err != nil {
		return nil, fmt.Errorf("store: create db dir: %w", err)
	}

	st, err := openDSN(dbPath, true)
	if err == nil {
		return st, nil
	}

	// Only attempt backup-and-recreate if a file actually exists on disk.
	if _, statErr := os.Stat(dbPath); statErr != nil {
		return nil, err
	}

	backupPath, backupErr := quarantineBrokenDB(dbPath, time.Now())
	if backupErr != nil {
		return nil, fmt.Errorf("store: open failed (%v) and quarantine failed: %w", err, backupErr)
	}

	fresh, freshErr := openDSN(dbPath, true)
	if freshErr != nil {
		return nil, fmt.Errorf("store: open failed (%v) and recreating fresh db failed: %w", err, freshErr)
	}
	fresh.recoveryWarning = fmt.Sprintf(
		"database %s could not be opened (%v); renamed broken database to %s and created a fresh database",
		dbPath, err, backupPath,
	)
	return fresh, nil
}

// quarantineBrokenDB moves dbPath and any -wal / -shm sidecar files to
// `<dbPath>.broken-<yyyymmdd-hhmmss>` (with matching -wal / -shm suffixes).
func quarantineBrokenDB(dbPath string, now time.Time) (string, error) {
	stamp := now.Format("20060102-150405")
	backupBase := fmt.Sprintf("%s.broken-%s", dbPath, stamp)
	if _, err := os.Stat(backupBase); err == nil {
		backupBase = fmt.Sprintf("%s.broken-%s-%d", dbPath, stamp, now.UnixNano()%1_000_000)
	}

	if err := os.Rename(dbPath, backupBase); err != nil {
		return "", fmt.Errorf("rename %s to %s: %w", dbPath, backupBase, err)
	}
	for _, suffix := range []string{"-wal", "-shm"} {
		src := dbPath + suffix
		if _, err := os.Stat(src); err == nil {
			if err := os.Rename(src, backupBase+suffix); err != nil {
				return "", fmt.Errorf("rename %s to %s: %w", src, backupBase+suffix, err)
			}
		}
	}
	return backupBase, nil
}

// OpenInMemory opens an isolated in-memory SQLite Store for unit tests.
func OpenInMemory() (*Store, error) {
	return openDSN(":memory:", false)
}

func openDSN(dsn string, enableWAL bool) (*Store, error) {
	if dsn != ":memory:" {
		if err := validateSQLiteHeaderIfExists(dsn); err != nil {
			return nil, err
		}
	}

	db, err := sql.Open("sqlite", dsn)
	if err != nil {
		return nil, fmt.Errorf("store: open sqlite: %w", err)
	}
	// Single writer connection prevents SQLITE_BUSY across goroutines.
	db.SetMaxOpenConns(1)
	db.SetMaxIdleConns(1)

	pragmas := []string{
		"PRAGMA busy_timeout = 5000;",
		"PRAGMA foreign_keys = ON;",
		"PRAGMA synchronous = NORMAL;",
	}
	if enableWAL {
		pragmas = append([]string{"PRAGMA journal_mode = WAL;"}, pragmas...)
	}
	for _, p := range pragmas {
		if _, err := db.Exec(p); err != nil {
			_ = db.Close()
			return nil, fmt.Errorf("store: pragma %q: %w", p, err)
		}
	}

	s := &Store{db: db}
	if err := s.migrate(); err != nil {
		_ = db.Close()
		return nil, err
	}
	return s, nil
}

// sqliteHeaderMagic is the mandatory 16-byte header of every SQLite 3 database file.
const sqliteHeaderMagic = "SQLite format 3\x00"

// validateSQLiteHeaderIfExists rejects an existing non-empty file whose header
// is not a valid SQLite 3 magic string before opening SQLite, preserving any
// -wal/-shm sidecars intact for quarantine backup.
func validateSQLiteHeaderIfExists(path string) error {
	f, err := os.Open(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("store: stat db: %w", err)
	}
	defer f.Close()

	info, err := f.Stat()
	if err != nil {
		return fmt.Errorf("store: stat db: %w", err)
	}
	if info.Size() == 0 {
		return nil
	}
	var hdr [16]byte
	if _, err := f.Read(hdr[:]); err != nil {
		return fmt.Errorf("store: read db header: %w", err)
	}
	if string(hdr[:]) != sqliteHeaderMagic {
		return errors.New("store: file is not a valid SQLite database")
	}
	return nil
}

// RecoveryWarning returns a non-empty warning message if Open had to rename a
// broken database and create a fresh one.
func (s *Store) RecoveryWarning() string {
	if s == nil {
		return ""
	}
	return s.recoveryWarning
}

// Close closes the underlying SQLite database connection.
func (s *Store) Close() error {
	if s == nil || s.db == nil {
		return nil
	}
	return s.db.Close()
}

// SchemaVersion returns the current SQLite PRAGMA user_version.
func (s *Store) SchemaVersion() (int, error) {
	var v int
	if err := s.db.QueryRow(`PRAGMA user_version;`).Scan(&v); err != nil {
		return 0, fmt.Errorf("store: read user_version: %w", err)
	}
	return v, nil
}

func (s *Store) migrate() error {
	current, err := s.SchemaVersion()
	if err != nil {
		return err
	}

	for _, m := range migrations {
		if m.version <= current {
			continue
		}
		tx, err := s.db.Begin()
		if err != nil {
			return fmt.Errorf("store: begin migration %d: %w", m.version, err)
		}
		if err := m.run(tx); err != nil {
			_ = tx.Rollback()
			return fmt.Errorf("store: migration %d failed: %w", m.version, err)
		}
		if _, err := tx.Exec(fmt.Sprintf("PRAGMA user_version = %d;", m.version)); err != nil {
			_ = tx.Rollback()
			return fmt.Errorf("store: set user_version %d: %w", m.version, err)
		}
		if err := tx.Commit(); err != nil {
			return fmt.Errorf("store: commit migration %d: %w", m.version, err)
		}
		current = m.version
	}
	return nil
}

func hasColumn(tx *sql.Tx, table, column string) (bool, error) {
	rows, err := tx.Query(fmt.Sprintf("PRAGMA table_info(%s);", table))
	if err != nil {
		return false, fmt.Errorf("table_info(%s): %w", table, err)
	}
	found := false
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
			_ = rows.Close()
			return false, fmt.Errorf("scan table_info(%s): %w", table, err)
		}
		if strings.EqualFold(name, column) {
			found = true
		}
	}
	if err := rows.Close(); err != nil {
		return false, fmt.Errorf("close table_info(%s): %w", table, err)
	}
	if err := rows.Err(); err != nil {
		return false, fmt.Errorf("iterate table_info(%s): %w", table, err)
	}
	return found, nil
}

// addColumnIfMissing checks PRAGMA table_info(table) and runs
// ALTER TABLE <table> ADD COLUMN <column> <definition> only if absent.
func addColumnIfMissing(tx *sql.Tx, table, column, definition string) error {
	found, err := hasColumn(tx, table, column)
	if err != nil {
		return err
	}
	if found {
		return nil
	}
	if _, err := tx.Exec(fmt.Sprintf("ALTER TABLE %s ADD COLUMN %s %s;", table, column, definition)); err != nil {
		return fmt.Errorf("add column %s.%s: %w", table, column, err)
	}
	return nil
}

// CreateDownload inserts a new download record.
func (s *Store) CreateDownload(d *DownloadRecord) error {
	if d == nil {
		return errors.New("store: nil download")
	}
	headersJSON, err := marshalHeaders(d.Headers)
	if err != nil {
		return err
	}
	if d.Kind == "" {
		d.Kind = KindHTTP
	}
	if d.QueueID == "" {
		d.QueueID = DefaultQueueID
	}
	if d.CreatedAt == "" {
		d.CreatedAt = time.Now().UTC().Format(time.RFC3339)
	}

	_, err = s.db.Exec(`
		INSERT INTO downloads (
			id, kind, url, final_url, file_path, file_name, category,
			total_size, downloaded, status, created_at, finished_at, last_try_at,
			description, referer, user_agent, headers_json, headers_secret_id, max_conns, speed_limit,
			queue_id, error_message
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		d.ID, d.Kind, d.URL, d.FinalURL, d.FilePath, d.FileName, d.Category,
		d.TotalSize, d.Downloaded, d.Status, d.CreatedAt, d.FinishedAt, d.LastTryAt,
		d.Description, d.Referer, d.UserAgent, headersJSON, d.HeadersSecretID, d.MaxConns, d.SpeedLimit,
		d.QueueID, d.ErrorMessage,
	)
	if err != nil {
		return fmt.Errorf("store: insert download: %w", err)
	}
	return nil
}

// UpdateDownload updates all mutable fields of an existing download record.
func (s *Store) UpdateDownload(d *DownloadRecord) error {
	if d == nil {
		return errors.New("store: nil download")
	}
	headersJSON, err := marshalHeaders(d.Headers)
	if err != nil {
		return err
	}
	res, err := s.db.Exec(`
		UPDATE downloads SET
			kind = ?, url = ?, final_url = ?, file_path = ?, file_name = ?, category = ?,
			total_size = ?, downloaded = ?, status = ?, finished_at = ?, last_try_at = ?,
			description = ?, referer = ?, user_agent = ?, headers_json = ?, headers_secret_id = ?,
			max_conns = ?, speed_limit = ?, queue_id = ?, error_message = ?
		WHERE id = ?`,
		d.Kind, d.URL, d.FinalURL, d.FilePath, d.FileName, d.Category,
		d.TotalSize, d.Downloaded, d.Status, d.FinishedAt, d.LastTryAt,
		d.Description, d.Referer, d.UserAgent, headersJSON, d.HeadersSecretID, d.MaxConns,
		d.SpeedLimit, d.QueueID, d.ErrorMessage, d.ID,
	)
	if err != nil {
		return fmt.Errorf("store: update download: %w", err)
	}
	affected, _ := res.RowsAffected()
	if affected == 0 {
		return ErrNotFound
	}
	return nil
}

// ProgressUpdate carries a lightweight progress snapshot for batched SQLite
// persistence.
type ProgressUpdate struct {
	ID         string
	Downloaded int64
	TotalSize  int64
}

// BatchUpdateProgress persists a batch of active download progress counters in
// a single SQLite transaction.
func (s *Store) BatchUpdateProgress(updates []ProgressUpdate) error {
	if len(updates) == 0 {
		return nil
	}
	tx, err := s.db.Begin()
	if err != nil {
		return fmt.Errorf("store: begin batch progress: %w", err)
	}
	stmt, err := tx.Prepare(`
		UPDATE downloads
		SET downloaded = ?,
		    total_size = CASE WHEN ? > 0 THEN ? ELSE total_size END
		WHERE id = ? AND status IN ('downloading', 'pausing', 'cancelling')`)
	if err != nil {
		_ = tx.Rollback()
		return fmt.Errorf("store: prepare batch progress: %w", err)
	}
	defer stmt.Close()

	for _, u := range updates {
		if _, err := stmt.Exec(u.Downloaded, u.TotalSize, u.TotalSize, u.ID); err != nil {
			_ = tx.Rollback()
			return fmt.Errorf("store: exec batch progress %s: %w", u.ID, err)
		}
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("store: commit batch progress: %w", err)
	}
	return nil
}

// GetDownload fetches a single download by ID.
func (s *Store) GetDownload(id string) (*DownloadRecord, error) {
	row := s.db.QueryRow(`
		SELECT id, kind, url, final_url, file_path, file_name, category,
		       total_size, downloaded, status, created_at, finished_at, last_try_at,
		       description, referer, user_agent, headers_json, headers_secret_id, max_conns, speed_limit,
		       queue_id, error_message
		FROM downloads WHERE id = ?`, id)
	rec, err := scanDownload(row)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("store: get download: %w", err)
	}
	return rec, nil
}

// ListDownloads returns downloads matching filter ordered by creation time.
func (s *Store) ListDownloads(filter DownloadFilter) ([]DownloadRecord, error) {
	query := `
		SELECT id, kind, url, final_url, file_path, file_name, category,
		       total_size, downloaded, status, created_at, finished_at, last_try_at,
		       description, referer, user_agent, headers_json, headers_secret_id, max_conns, speed_limit,
		       queue_id, error_message
		FROM downloads`

	var (
		clauses []string
		args    []any
	)
	if filter.Status != "" {
		rawStatuses := strings.Split(filter.Status, ",")
		valid := make([]string, 0, len(rawStatuses))
		for _, s := range rawStatuses {
			s = strings.TrimSpace(s)
			if s != "" {
				valid = append(valid, s)
			}
		}
		if len(valid) == 1 {
			clauses = append(clauses, "status = ?")
			args = append(args, valid[0])
		} else if len(valid) > 1 {
			placeholders := strings.Repeat("?,", len(valid))
			placeholders = placeholders[:len(placeholders)-1]
			clauses = append(clauses, "status IN ("+placeholders+")")
			for _, s := range valid {
				args = append(args, s)
			}
		}
	}
	if filter.Category != "" {
		clauses = append(clauses, "category = ?")
		args = append(args, filter.Category)
	}
	if filter.QueueID != "" {
		clauses = append(clauses, "queue_id = ?")
		args = append(args, filter.QueueID)
	}
	if len(clauses) > 0 {
		query += " WHERE " + strings.Join(clauses, " AND ")
	}
	query += " ORDER BY created_at ASC, id ASC"

	rows, err := s.db.Query(query, args...)
	if err != nil {
		return nil, fmt.Errorf("store: list downloads: %w", err)
	}
	defer rows.Close()

	out := make([]DownloadRecord, 0)
	for rows.Next() {
		rec, err := scanDownload(rows)
		if err != nil {
			return nil, fmt.Errorf("store: scan download: %w", err)
		}
		out = append(out, *rec)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("store: iterate downloads: %w", err)
	}
	return out, nil
}

// FindUnfinishedByFinalURL returns an existing non-completed download with the
// given final URL, or ErrNotFound if none exists.
func (s *Store) FindUnfinishedByFinalURL(finalURL string) (*DownloadRecord, error) {
	if strings.TrimSpace(finalURL) == "" {
		return nil, ErrNotFound
	}
	row := s.db.QueryRow(`
		SELECT id, kind, url, final_url, file_path, file_name, category,
		       total_size, downloaded, status, created_at, finished_at, last_try_at,
		       description, referer, user_agent, headers_json, headers_secret_id, max_conns, speed_limit,
		       queue_id, error_message
		FROM downloads
		WHERE (final_url = ? OR (final_url = '' AND url = ?))
		  AND status != 'completed'
		ORDER BY created_at ASC
		LIMIT 1`, finalURL, finalURL)
	rec, err := scanDownload(row)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("store: find duplicate: %w", err)
	}
	return rec, nil
}

// HasDownloadPath reports whether any download already targets filePath.
func (s *Store) HasDownloadPath(filePath string) (bool, error) {
	var count int
	if err := s.db.QueryRow(`SELECT COUNT(1) FROM downloads WHERE file_path = ?`, filePath).Scan(&count); err != nil {
		return false, fmt.Errorf("store: check file_path: %w", err)
	}
	return count > 0, nil
}

// DeleteDownload removes a download row by ID.
func (s *Store) DeleteDownload(id string) error {
	res, err := s.db.Exec(`DELETE FROM downloads WHERE id = ?`, id)
	if err != nil {
		return fmt.Errorf("store: delete download: %w", err)
	}
	affected, _ := res.RowsAffected()
	if affected == 0 {
		return ErrNotFound
	}
	return nil
}

// ListQueues returns all configured queues ordered with Main first.
func (s *Store) ListQueues() ([]QueueRecord, error) {
	rows, err := s.db.Query(`
		SELECT id, name, max_concurrent, enabled, start_time, stop_time, days_mask, on_finish
		FROM queues
		ORDER BY CASE WHEN id = 'main' THEN 0 ELSE 1 END, name ASC`)
	if err != nil {
		return nil, fmt.Errorf("store: list queues: %w", err)
	}
	defer rows.Close()

	out := make([]QueueRecord, 0)
	for rows.Next() {
		q, err := scanQueue(rows)
		if err != nil {
			return nil, fmt.Errorf("store: scan queue: %w", err)
		}
		out = append(out, *q)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("store: iterate queues: %w", err)
	}
	return out, nil
}

// GetQueue fetches a queue by ID or case-insensitive name.
func (s *Store) GetQueue(idOrName string) (*QueueRecord, error) {
	row := s.db.QueryRow(`
		SELECT id, name, max_concurrent, enabled, start_time, stop_time, days_mask, on_finish
		FROM queues WHERE id = ? OR LOWER(name) = LOWER(?) LIMIT 1`, idOrName, idOrName)
	q, err := scanQueue(row)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("store: get queue: %w", err)
	}
	return q, nil
}

// CreateQueue inserts a new queue record.
func (s *Store) CreateQueue(q *QueueRecord) error {
	if q == nil {
		return errors.New("store: nil queue")
	}
	if q.MaxConcurrent < 1 {
		q.MaxConcurrent = 1
	}
	if !ValidOnFinish(q.OnFinish) {
		q.OnFinish = OnFinishNone
	}
	_, err := s.db.Exec(`
		INSERT INTO queues (id, name, max_concurrent, enabled, start_time, stop_time, days_mask, on_finish)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
		q.ID, q.Name, q.MaxConcurrent, boolToInt(q.Enabled), q.StartTime, q.StopTime, q.DaysMask, q.OnFinish,
	)
	if err != nil {
		return fmt.Errorf("store: create queue: %w", err)
	}
	return nil
}

// UpdateQueue updates an existing queue's configuration.
func (s *Store) UpdateQueue(q *QueueRecord) error {
	if q == nil {
		return errors.New("store: nil queue")
	}
	if q.MaxConcurrent < 1 {
		q.MaxConcurrent = 1
	}
	if !ValidOnFinish(q.OnFinish) {
		q.OnFinish = OnFinishNone
	}
	res, err := s.db.Exec(`
		UPDATE queues SET
			name = ?, max_concurrent = ?, enabled = ?, start_time = ?,
			stop_time = ?, days_mask = ?, on_finish = ?
		WHERE id = ?`,
		q.Name, q.MaxConcurrent, boolToInt(q.Enabled), q.StartTime,
		q.StopTime, q.DaysMask, q.OnFinish, q.ID,
	)
	if err != nil {
		return fmt.Errorf("store: update queue: %w", err)
	}
	affected, _ := res.RowsAffected()
	if affected == 0 {
		return ErrNotFound
	}
	return nil
}

// DeleteQueue deletes a non-default queue and reassigns its downloads to Main.
func (s *Store) DeleteQueue(id string) error {
	if id == DefaultQueueID {
		return errors.New("store: cannot delete default Main queue")
	}
	tx, err := s.db.Begin()
	if err != nil {
		return fmt.Errorf("store: begin delete queue: %w", err)
	}
	if _, err := tx.Exec(`UPDATE downloads SET queue_id = ? WHERE queue_id = ?`, DefaultQueueID, id); err != nil {
		_ = tx.Rollback()
		return fmt.Errorf("store: reassign queue downloads: %w", err)
	}
	res, err := tx.Exec(`DELETE FROM queues WHERE id = ?`, id)
	if err != nil {
		_ = tx.Rollback()
		return fmt.Errorf("store: delete queue: %w", err)
	}
	affected, _ := res.RowsAffected()
	if affected == 0 {
		_ = tx.Rollback()
		return ErrNotFound
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("store: commit delete queue: %w", err)
	}
	return nil
}

// SetSetting stores a single JSON-encoded setting value under key.
func (s *Store) SetSetting(key string, value any) error {
	raw, err := json.Marshal(value)
	if err != nil {
		return fmt.Errorf("store: marshal setting %q: %w", key, err)
	}
	_, err = s.db.Exec(`
		INSERT INTO settings (key, value_json) VALUES (?, ?)
		ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json`,
		key, string(raw),
	)
	if err != nil {
		return fmt.Errorf("store: write setting %q: %w", key, err)
	}
	return nil
}

// GetSetting reads a single JSON-encoded setting into dest.
func (s *Store) GetSetting(key string, dest any) error {
	var raw string
	err := s.db.QueryRow(`SELECT value_json FROM settings WHERE key = ?`, key).Scan(&raw)
	if errors.Is(err, sql.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return fmt.Errorf("store: read setting %q: %w", key, err)
	}
	if err := json.Unmarshal([]byte(raw), dest); err != nil {
		return fmt.Errorf("store: unmarshal setting %q: %w", key, err)
	}
	return nil
}

// LoadSettings loads all persisted settings keys merged over DefaultSettings.
func (s *Store) LoadSettings(fallbackDownloadsRoot string) (Settings, error) {
	def := DefaultSettings(fallbackDownloadsRoot)
	rows, err := s.db.Query(`SELECT key, value_json FROM settings`)
	if err != nil {
		return def, fmt.Errorf("store: query settings: %w", err)
	}
	defer rows.Close()

	rawMap := make(map[string]json.RawMessage)
	for rows.Next() {
		var k, v string
		if err := rows.Scan(&k, &v); err != nil {
			return def, fmt.Errorf("store: scan setting: %w", err)
		}
		rawMap[k] = json.RawMessage(v)
	}
	if err := rows.Err(); err != nil {
		return def, fmt.Errorf("store: iterate settings: %w", err)
	}

	if len(rawMap) == 0 {
		return def, nil
	}

	// Merge key-value entries into the default Settings struct via JSON.
	merged := def
	blob, err := json.Marshal(rawMap)
	if err != nil {
		return def, fmt.Errorf("store: encode settings map: %w", err)
	}
	if err := json.Unmarshal(blob, &merged); err != nil {
		return def, fmt.Errorf("store: decode settings: %w", err)
	}
	return NormalizeSettings(merged, fallbackDownloadsRoot), nil
}

// SaveSettings persists every field of Settings into the settings key-value table.
func (s *Store) SaveSettings(cfg Settings) error {
	blob, err := json.Marshal(cfg)
	if err != nil {
		return fmt.Errorf("store: marshal settings: %w", err)
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(blob, &fields); err != nil {
		return fmt.Errorf("store: unmarshal settings map: %w", err)
	}
	delete(fields, "proxyHasAuth")

	tx, err := s.db.Begin()
	if err != nil {
		return fmt.Errorf("store: begin save settings: %w", err)
	}
	for k, v := range fields {
		if _, err := tx.Exec(`
			INSERT INTO settings (key, value_json) VALUES (?, ?)
			ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json`,
			k, string(v),
		); err != nil {
			_ = tx.Rollback()
			return fmt.Errorf("store: save setting %q: %w", k, err)
		}
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("store: commit settings: %w", err)
	}
	return nil
}

// GetHostLimit implements engine.HostLimitStore on top of the host_limits table.
func (s *Store) GetHostLimit(host string) (int, bool) {
	if s == nil || s.db == nil || strings.TrimSpace(host) == "" {
		return 0, false
	}
	var limit int
	err := s.db.QueryRow(`SELECT max_conns FROM host_limits WHERE host = ?`, strings.ToLower(host)).Scan(&limit)
	if err != nil || limit < 1 {
		return 0, false
	}
	return limit, true
}

// SetHostLimit implements engine.HostLimitStore on top of the host_limits table.
func (s *Store) SetHostLimit(host string, limit int) {
	if s == nil || s.db == nil || strings.TrimSpace(host) == "" {
		return
	}
	if limit < 1 {
		limit = 1
	}
	_, _ = s.db.Exec(`
		INSERT INTO host_limits (host, max_conns) VALUES (?, ?)
		ON CONFLICT(host) DO UPDATE SET max_conns = excluded.max_conns`,
		strings.ToLower(host), limit,
	)
}

// PutSecretBlob inserts or replaces a sealed secret blob in the secrets table.
func (s *Store) PutSecretBlob(id, scope string, blob []byte, createdAt string) error {
	if s == nil || s.db == nil {
		return errors.New("store: database not open")
	}
	if createdAt == "" {
		createdAt = time.Now().UTC().Format(time.RFC3339)
	}
	_, err := s.db.Exec(`
		INSERT INTO secrets (id, scope, blob, created_at) VALUES (?, ?, ?, ?)
		ON CONFLICT(id) DO UPDATE SET scope = excluded.scope, blob = excluded.blob, created_at = excluded.created_at`,
		id, scope, blob, createdAt,
	)
	if err != nil {
		return fmt.Errorf("store: put secret: %w", err)
	}
	return nil
}

// GetSecretBlob retrieves a sealed secret blob and its scope by ID.
func (s *Store) GetSecretBlob(id string) (string, []byte, error) {
	if s == nil || s.db == nil {
		return "", nil, errors.New("store: database not open")
	}
	var (
		scope string
		blob  []byte
	)
	err := s.db.QueryRow(`SELECT scope, blob FROM secrets WHERE id = ?`, id).Scan(&scope, &blob)
	if errors.Is(err, sql.ErrNoRows) {
		return "", nil, ErrNotFound
	}
	if err != nil {
		return "", nil, fmt.Errorf("store: get secret: %w", err)
	}
	return scope, blob, nil
}

// DeleteSecretBlob removes a secret blob by ID (no error if already absent).
func (s *Store) DeleteSecretBlob(id string) error {
	if s == nil || s.db == nil {
		return nil
	}
	if _, err := s.db.Exec(`DELETE FROM secrets WHERE id = ?`, id); err != nil {
		return fmt.Errorf("store: delete secret: %w", err)
	}
	return nil
}

// EnableSecureDelete turns on SQLite PRAGMA secure_delete=ON so overwritten
// pages and deleted values are zeroed in-place.
func (s *Store) EnableSecureDelete() error {
	if s == nil || s.db == nil {
		return nil
	}
	_, err := s.db.Exec(`PRAGMA secure_delete = ON;`)
	return err
}

// CheckpointAndVacuum flushes and truncates the WAL and rebuilds the database
// file so previously deleted plaintext pages do not remain on disk.
func (s *Store) CheckpointAndVacuum() error {
	if s == nil || s.db == nil {
		return nil
	}
	_, _ = s.db.Exec(`PRAGMA wal_checkpoint(TRUNCATE);`)
	if _, err := s.db.Exec(`VACUUM;`); err != nil {
		return fmt.Errorf("store: vacuum: %w", err)
	}
	_, _ = s.db.Exec(`PRAGMA wal_checkpoint(TRUNCATE);`)
	return nil
}

type rowScanner interface {
	Scan(dest ...any) error
}

func scanDownload(sc rowScanner) (*DownloadRecord, error) {
	var (
		d           DownloadRecord
		headersJSON string
	)
	err := sc.Scan(
		&d.ID, &d.Kind, &d.URL, &d.FinalURL, &d.FilePath, &d.FileName, &d.Category,
		&d.TotalSize, &d.Downloaded, &d.Status, &d.CreatedAt, &d.FinishedAt, &d.LastTryAt,
		&d.Description, &d.Referer, &d.UserAgent, &headersJSON, &d.HeadersSecretID, &d.MaxConns, &d.SpeedLimit,
		&d.QueueID, &d.ErrorMessage,
	)
	if err != nil {
		return nil, err
	}
	d.ETASeconds = -1
	if headersJSON != "" && headersJSON != "{}" {
		var h map[string]string
		if err := json.Unmarshal([]byte(headersJSON), &h); err == nil {
			d.Headers = h
		}
	}
	return &d, nil
}

func scanQueue(sc rowScanner) (*QueueRecord, error) {
	var (
		q       QueueRecord
		enabled int
	)
	err := sc.Scan(
		&q.ID, &q.Name, &q.MaxConcurrent, &enabled,
		&q.StartTime, &q.StopTime, &q.DaysMask, &q.OnFinish,
	)
	if err != nil {
		return nil, err
	}
	q.Enabled = enabled != 0
	return &q, nil
}

func marshalHeaders(h map[string]string) (string, error) {
	if len(h) == 0 {
		return "{}", nil
	}
	b, err := json.Marshal(h)
	if err != nil {
		return "", fmt.Errorf("store: marshal headers: %w", err)
	}
	return string(b), nil
}

func boolToInt(b bool) int {
	if b {
		return 1
	}
	return 0
}

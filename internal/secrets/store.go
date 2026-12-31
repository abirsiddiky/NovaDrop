// Package secrets provides protected storage for sensitive credentials such as
// download Authorization/Cookie headers and proxy authentication.
//
// On Windows, values are sealed using DPAPI (CryptProtectData, current-user
// scope, CRYPTPROTECT_UI_FORBIDDEN) and persisted as opaque blobs via the
// configured BlobBackend (SQLite secrets table).
//
// On non-Windows platforms, secrets are kept in process memory only and are
// never written to disk in plain text. After a daemon restart on non-Windows,
// downloads that require credentials transition cleanly to an error state
// prompting the user to re-add them.
package secrets

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"
)

// ErrNotFound is returned when a secret ID does not exist or cannot be loaded.
var ErrNotFound = errors.New("secrets: not found")

// BlobBackend persists sealed secret blobs (implemented by store.Store).
type BlobBackend interface {
	PutSecretBlob(id, scope string, blob []byte, createdAt string) error
	GetSecretBlob(id string) (scope string, blob []byte, err error)
	DeleteSecretBlob(id string) error
}

// Store manages sealing, retrieval, and deletion of sensitive values.
type Store struct {
	mu      sync.RWMutex
	backend BlobBackend
	mem     map[string]memEntry
}

type memEntry struct {
	scope string
	data  []byte
}

// NewStore creates a Store backed by backend (may be nil for purely in-memory
// operation in tests or non-Windows environments).
func NewStore(backend BlobBackend) *Store {
	return &Store{
		backend: backend,
		mem:     make(map[string]memEntry),
	}
}

// Persistent reports whether secrets sealed by this Store survive daemon restarts.
func (s *Store) Persistent() bool {
	return supportsPersistentSealing() && s.backend != nil
}

// ZeroBytes overwrites b with zeros to reduce plaintext lifetime in memory.
func ZeroBytes(b []byte) {
	for i := range b {
		b[i] = 0
	}
}

// Put seals plaintext under scope and returns a newly generated secret ID.
func (s *Store) Put(scope string, plaintext []byte) (string, error) {
	id := newSecretID()
	if err := s.PutWithID(id, scope, plaintext); err != nil {
		return "", err
	}
	return id, nil
}

// PutWithID seals plaintext under a caller-specified ID (such as "proxy_auth")
// and scope, replacing any existing entry with the same ID.
func (s *Store) PutWithID(id, scope string, plaintext []byte) error {
	id = strings.TrimSpace(id)
	scope = strings.TrimSpace(scope)
	if id == "" {
		return errors.New("secrets: id is required")
	}
	if scope == "" {
		scope = "default"
	}

	if supportsPersistentSealing() {
		sealed, err := sealBytes(scope, plaintext)
		if err != nil {
			return fmt.Errorf("secrets: seal failed: %w", err)
		}
		if s.backend != nil {
			now := time.Now().UTC().Format(time.RFC3339)
			if err := s.backend.PutSecretBlob(id, scope, sealed, now); err != nil {
				return fmt.Errorf("secrets: persist failed: %w", err)
			}
			// Remove any stale in-memory copy for this ID.
			s.mu.Lock()
			if old, ok := s.mem[id]; ok {
				ZeroBytes(old.data)
				delete(s.mem, id)
			}
			s.mu.Unlock()
			return nil
		}
		s.mu.Lock()
		if old, ok := s.mem[id]; ok {
			ZeroBytes(old.data)
		}
		s.mem[id] = memEntry{scope: scope, data: sealed}
		s.mu.Unlock()
		return nil
	}

	// Non-Windows: keep in memory only; never write plaintext to backend.
	cp := make([]byte, len(plaintext))
	copy(cp, plaintext)
	s.mu.Lock()
	if old, ok := s.mem[id]; ok {
		ZeroBytes(old.data)
	}
	s.mem[id] = memEntry{scope: scope, data: cp}
	s.mu.Unlock()
	return nil
}

// Get retrieves and unseals the secret identified by id. Callers should call
// ZeroBytes on the returned slice once finished with it.
func (s *Store) Get(id string) ([]byte, error) {
	id = strings.TrimSpace(id)
	if id == "" {
		return nil, ErrNotFound
	}

	if supportsPersistentSealing() {
		var (
			scope  string
			sealed []byte
			err    error
		)
		if s.backend != nil {
			scope, sealed, err = s.backend.GetSecretBlob(id)
			if err != nil {
				return nil, ErrNotFound
			}
		} else {
			s.mu.RLock()
			entry, ok := s.mem[id]
			if ok {
				scope = entry.scope
				sealed = make([]byte, len(entry.data))
				copy(sealed, entry.data)
			}
			s.mu.RUnlock()
			if !ok {
				return nil, ErrNotFound
			}
		}
		plain, err := unsealBytes(scope, sealed)
		if err != nil {
			return nil, fmt.Errorf("secrets: unseal failed: %w", err)
		}
		return plain, nil
	}

	s.mu.RLock()
	entry, ok := s.mem[id]
	if !ok {
		s.mu.RUnlock()
		return nil, ErrNotFound
	}
	out := make([]byte, len(entry.data))
	copy(out, entry.data)
	s.mu.RUnlock()
	return out, nil
}

// Delete removes the secret identified by id from both persistent and in-memory
// storage, zeroing any in-memory bytes.
func (s *Store) Delete(id string) error {
	id = strings.TrimSpace(id)
	if id == "" {
		return nil
	}
	s.mu.Lock()
	if old, ok := s.mem[id]; ok {
		ZeroBytes(old.data)
		delete(s.mem, id)
	}
	s.mu.Unlock()

	if s.backend != nil {
		if err := s.backend.DeleteSecretBlob(id); err != nil {
			return err
		}
	}
	return nil
}

// Close zeroes all in-memory secret buffers held by Store.
func (s *Store) Close() {
	s.mu.Lock()
	defer s.mu.Unlock()
	for id, entry := range s.mem {
		ZeroBytes(entry.data)
		delete(s.mem, id)
	}
}

// PutJSON marshals v to JSON, seals it under scope, and zeroes the temporary JSON buffer.
func (s *Store) PutJSON(scope string, v any) (string, error) {
	raw, err := json.Marshal(v)
	if err != nil {
		return "", fmt.Errorf("secrets: marshal json: %w", err)
	}
	defer ZeroBytes(raw)
	return s.Put(scope, raw)
}

// PutJSONWithID marshals v to JSON, seals it under id and scope, and zeroes the temporary JSON buffer.
func (s *Store) PutJSONWithID(id, scope string, v any) error {
	raw, err := json.Marshal(v)
	if err != nil {
		return fmt.Errorf("secrets: marshal json: %w", err)
	}
	defer ZeroBytes(raw)
	return s.PutWithID(id, scope, raw)
}

// GetJSON retrieves, unseals, and unmarshals the secret identified by id into dst,
// zeroing the plaintext JSON buffer before returning.
func (s *Store) GetJSON(id string, dst any) error {
	raw, err := s.Get(id)
	if err != nil {
		return err
	}
	defer ZeroBytes(raw)
	if err := json.Unmarshal(raw, dst); err != nil {
		return fmt.Errorf("secrets: unmarshal json: %w", err)
	}
	return nil
}

func newSecretID() string {
	var b [16]byte
	_, _ = rand.Read(b[:])
	return "sec_" + hex.EncodeToString(b[:])
}

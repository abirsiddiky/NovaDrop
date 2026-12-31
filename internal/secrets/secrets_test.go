package secrets

import (
	"bytes"
	"errors"
	"runtime"
	"testing"
)

type fakeBackend struct {
	blobs map[string]struct {
		scope string
		blob  []byte
	}
}

func newFakeBackend() *fakeBackend {
	return &fakeBackend{
		blobs: make(map[string]struct {
			scope string
			blob  []byte
		}),
	}
}

func (f *fakeBackend) PutSecretBlob(id, scope string, blob []byte, _ string) error {
	cp := make([]byte, len(blob))
	copy(cp, blob)
	f.blobs[id] = struct {
		scope string
		blob  []byte
	}{scope: scope, blob: cp}
	return nil
}

func (f *fakeBackend) GetSecretBlob(id string) (string, []byte, error) {
	e, ok := f.blobs[id]
	if !ok {
		return "", nil, ErrNotFound
	}
	cp := make([]byte, len(e.blob))
	copy(cp, e.blob)
	return e.scope, cp, nil
}

func (f *fakeBackend) DeleteSecretBlob(id string) error {
	delete(f.blobs, id)
	return nil
}

func TestSecretStoreRoundTripAndOpaqueBlob(t *testing.T) {
	be := newFakeBackend()
	st := NewStore(be)
	defer st.Close()

	secret := []byte("CANARY-AUTH-7f3a-secret-payload")
	id, err := st.Put("download_headers", secret)
	if err != nil {
		t.Fatalf("Put: %v", err)
	}
	if id == "" {
		t.Fatal("expected non-empty secret ID")
	}

	if runtime.GOOS == "windows" {
		if !st.Persistent() {
			t.Fatal("expected Persistent() == true on Windows with backend")
		}
		entry, ok := be.blobs[id]
		if !ok {
			t.Fatal("expected sealed blob persisted to backend on Windows")
		}
		if bytes.Contains(entry.blob, secret) {
			t.Fatal("sealed blob must not contain plaintext")
		}
	} else {
		if st.Persistent() {
			t.Fatal("expected Persistent() == false on non-Windows")
		}
		if len(be.blobs) != 0 {
			t.Fatal("non-Windows must not persist plaintext blobs to backend")
		}
	}

	got, err := st.Get(id)
	if err != nil {
		t.Fatalf("Get: %v", err)
	}
	if !bytes.Equal(got, secret) {
		t.Fatalf("Get mismatch: got %q, want %q", got, secret)
	}
	ZeroBytes(got)
	for i, b := range got {
		if b != 0 {
			t.Fatalf("ZeroBytes failed at index %d: %d", i, b)
		}
	}

	if err := st.Delete(id); err != nil {
		t.Fatalf("Delete: %v", err)
	}
	if _, err := st.Get(id); !errors.Is(err, ErrNotFound) {
		t.Fatalf("Get after Delete: got err=%v, want ErrNotFound", err)
	}
}

func TestSecretStoreJSON(t *testing.T) {
	st := NewStore(newFakeBackend())
	defer st.Close()

	in := map[string]string{
		"Authorization": "Bearer CANARY-AUTH-7f3a",
		"Cookie":        "sid=CANARY-COOKIE-91bc",
	}
	id, err := st.PutJSON("download_headers", in)
	if err != nil {
		t.Fatalf("PutJSON: %v", err)
	}
	var out map[string]string
	if err := st.GetJSON(id, &out); err != nil {
		t.Fatalf("GetJSON: %v", err)
	}
	if out["Authorization"] != in["Authorization"] || out["Cookie"] != in["Cookie"] {
		t.Fatalf("GetJSON mismatch: %+v", out)
	}
}

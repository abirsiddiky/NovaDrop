package appdirs

import (
	"os"
	"path/filepath"
	"runtime"
	"testing"
)

func TestCategoryFor(t *testing.T) {
	cases := []struct {
		file string
		want string
	}{
		{"archive.zip", CategoryCompressed},
		{"backup.TAR.GZ", CategoryCompressed},
		{"ubuntu.ISO", CategoryCompressed},
		{"spec.pdf", CategoryDocuments},
		{"notes.txt", CategoryDocuments},
		{"book.epub", CategoryDocuments},
		{"song.mp3", CategoryMusic},
		{"track.FLAC", CategoryMusic},
		{"installer.exe", CategoryPrograms},
		{"app.apk", CategoryPrograms},
		{"movie.mkv", CategoryVideo},
		{"clip.MP4", CategoryVideo},
		{"stream.ts", CategoryVideo},
		{"unknown.bin", CategoryGeneral},
		{"README", CategoryGeneral},
	}

	for _, tc := range cases {
		if got := CategoryFor(tc.file); got != tc.want {
			t.Errorf("CategoryFor(%q) = %q, want %q", tc.file, got, tc.want)
		}
	}
}

func TestPortableModeDirs(t *testing.T) {
	origExe := exeDirFunc
	origDl := downloadsDirFunc
	origCfg := userConfigDirFn
	defer func() {
		exeDirFunc = origExe
		downloadsDirFunc = origDl
		userConfigDirFn = origCfg
	}()

	tmpExe := t.TempDir()
	tmpCfg := t.TempDir()
	tmpDl := t.TempDir()

	exeDirFunc = func() (string, error) { return tmpExe, nil }
	userConfigDirFn = func() (string, error) { return tmpCfg, nil }
	downloadsDirFunc = func() (string, error) { return tmpDl, nil }

	if runtime.GOOS == "linux" {
		t.Setenv("XDG_CONFIG_HOME", tmpCfg)
		t.Setenv("XDG_DATA_HOME", filepath.Join(tmpCfg, "share"))
		t.Setenv("XDG_STATE_HOME", filepath.Join(tmpCfg, "state"))
		t.Setenv("XDG_RUNTIME_DIR", filepath.Join(tmpCfg, "run"))
	}

	// Standard mode (no portable.flag)
	if IsPortable() {
		t.Fatal("expected IsPortable=false without portable.flag")
	}
	dataDir, err := DataDir()
	if err != nil {
		t.Fatalf("DataDir standard: %v", err)
	}
	wantDataDir := filepath.Join(tmpCfg, "NovaDrop")
	if runtime.GOOS == "linux" {
		wantDataDir = filepath.Join(tmpCfg, "share", "NovaDrop")
	}
	if dataDir != wantDataDir {
		t.Errorf("standard DataDir = %q, want %q", dataDir, wantDataDir)
	}
	dlRoot, err := DownloadsRoot()
	if err != nil {
		t.Fatalf("DownloadsRoot standard: %v", err)
	}
	if dlRoot != filepath.Join(tmpDl, "NovaDrop") {
		t.Errorf("standard DownloadsRoot = %q, want %q", dlRoot, filepath.Join(tmpDl, "NovaDrop"))
	}

	// Enable portable.flag
	if err := os.WriteFile(filepath.Join(tmpExe, portableFlagName), nil, 0o644); err != nil {
		t.Fatal(err)
	}
	if !IsPortable() {
		t.Fatal("expected IsPortable=true with portable.flag")
	}
	pDataDir, err := DataDir()
	if err != nil {
		t.Fatalf("DataDir portable: %v", err)
	}
	if pDataDir != filepath.Join(tmpExe, "data") {
		t.Errorf("portable DataDir = %q, want %q", pDataDir, filepath.Join(tmpExe, "data"))
	}
	pCatDir, err := CategoryDir(CategoryVideo)
	if err != nil {
		t.Fatalf("CategoryDir portable: %v", err)
	}
	wantCat := filepath.Join(tmpExe, "data", "Downloads", CategoryVideo)
	if pCatDir != wantCat {
		t.Errorf("portable CategoryDir = %q, want %q", pCatDir, wantCat)
	}
	if _, err := os.Stat(pCatDir); err != nil {
		t.Errorf("expected category dir to be created: %v", err)
	}
}

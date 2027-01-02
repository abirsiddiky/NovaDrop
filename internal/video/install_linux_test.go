//go:build linux

package video

import (
	"archive/tar"
	"archive/zip"
	"bytes"
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestToolSourcesForLinux(t *testing.T) {
	amd64 := ToolSourcesForOSArch("linux", "amd64")
	for _, k := range []string{"yt-dlp", "ffmpeg", "deno"} {
		src, ok := amd64[k]
		if !ok {
			t.Fatalf("missing linux/amd64 tool source %q", k)
		}
		if src.Primary.URL == "" || src.Primary.ChecksumURL == "" {
			t.Errorf("tool %q missing URL or ChecksumURL", k)
		}
	}
	if amd64["yt-dlp"].AssetName != "yt-dlp_linux" || amd64["yt-dlp"].BinaryName != "yt-dlp" {
		t.Errorf("unexpected yt-dlp linux/amd64 source: %+v", amd64["yt-dlp"])
	}
	if amd64["ffmpeg"].EffectiveArchiveFormat() != "tar.xz" {
		t.Errorf("expected tar.xz for linux ffmpeg, got %q", amd64["ffmpeg"].EffectiveArchiveFormat())
	}
	if amd64["deno"].EffectiveArchiveFormat() != "zip" {
		t.Errorf("expected zip for linux deno, got %q", amd64["deno"].EffectiveArchiveFormat())
	}
}

func TestExtractSingleBinaryFromZip_Deno(t *testing.T) {
	tmp := t.TempDir()
	zipPath := filepath.Join(tmp, "deno.zip")
	zf, err := os.Create(zipPath)
	if err != nil {
		t.Fatal(err)
	}
	zw := zip.NewWriter(zf)
	w, err := zw.Create("deno")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := w.Write([]byte("#!/bin/sh\necho deno 2.0.0\n")); err != nil {
		t.Fatal(err)
	}
	_ = zw.Close()
	_ = zf.Close()

	toolsDir := filepath.Join(tmp, "tools")
	if err := os.MkdirAll(toolsDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := extractSingleBinaryFromZip(zipPath, toolsDir, "deno"); err != nil {
		t.Fatalf("extractSingleBinaryFromZip: %v", err)
	}
	fi, err := os.Stat(filepath.Join(toolsDir, "deno"))
	if err != nil {
		t.Fatalf("stat deno: %v", err)
	}
	if fi.Mode().Perm()&0o111 == 0 {
		t.Errorf("expected executable bit on extracted deno, got %o", fi.Mode().Perm())
	}
}

func TestExtractFfmpegFromTarXz(t *testing.T) {
	if _, err := exec.LookPath("xz"); err != nil {
		t.Skip("xz not installed")
	}
	tmp := t.TempDir()
	var tarBuf bytes.Buffer
	tw := tar.NewWriter(&tarBuf)
	entries := map[string]string{
		"ffmpeg-master-latest-linux64-gpl/bin/ffmpeg":  "FAKE_FFMPEG_ELF",
		"ffmpeg-master-latest-linux64-gpl/bin/ffprobe": "FAKE_FFPROBE_ELF",
		"ffmpeg-master-latest-linux64-gpl/LICENSE.txt": "GPL",
	}
	for name, body := range entries {
		hdr := &tar.Header{
			Name: name,
			Mode: 0o755,
			Size: int64(len(body)),
		}
		if err := tw.WriteHeader(hdr); err != nil {
			t.Fatal(err)
		}
		if _, err := tw.Write([]byte(body)); err != nil {
			t.Fatal(err)
		}
	}
	_ = tw.Close()

	xzCmd := exec.Command("xz", "-z", "-c")
	xzCmd.Stdin = &tarBuf
	compressed, err := xzCmd.Output()
	if err != nil {
		t.Fatalf("xz compress: %v", err)
	}
	archivePath := filepath.Join(tmp, "ffmpeg.tar.xz")
	if err := os.WriteFile(archivePath, compressed, 0o644); err != nil {
		t.Fatal(err)
	}

	toolsDir := filepath.Join(tmp, "tools")
	if err := os.MkdirAll(toolsDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := extractFfmpegFromTarXz(context.Background(), archivePath, toolsDir); err != nil {
		t.Fatalf("extractFfmpegFromTarXz: %v", err)
	}

	for _, name := range []string{"ffmpeg", "ffprobe"} {
		fi, err := os.Stat(filepath.Join(toolsDir, name))
		if err != nil {
			t.Fatalf("expected %s extracted: %v", name, err)
		}
		if fi.Mode().Perm()&0o111 == 0 {
			t.Errorf("expected executable bit on %s", name)
		}
	}
	if _, err := os.Stat(filepath.Join(toolsDir, "LICENSE.txt")); !os.IsNotExist(err) {
		t.Errorf("unexpected LICENSE.txt extracted")
	}
}

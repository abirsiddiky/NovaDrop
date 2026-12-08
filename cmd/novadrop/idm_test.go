package main

import (
	"testing"
)

func TestParseIDMSwitches(t *testing.T) {
	opts, err := parseIDMSwitches([]string{
		"/d", "https://example.com/archive.zip",
		"/p", "/tmp/out",
		"/f", "custom.zip",
		"/n", "/a", "/s", "/q",
	})
	if err != nil {
		t.Fatalf("parseIDMSwitches failed: %v", err)
	}
	if opts.URL != "https://example.com/archive.zip" {
		t.Errorf("URL = %q", opts.URL)
	}
	if opts.SavePath != "/tmp/out" {
		t.Errorf("SavePath = %q", opts.SavePath)
	}
	if opts.FileName != "custom.zip" {
		t.Errorf("FileName = %q", opts.FileName)
	}
	if !opts.Silent || !opts.AddOnly || !opts.StartQueue || !opts.QuitAfter || opts.HangUp {
		t.Errorf("unexpected flags: %+v", opts)
	}

	// Missing URL argument after /d
	if _, err := parseIDMSwitches([]string{"/d"}); err == nil {
		t.Error("expected error when /d has no value")
	}

	// Unknown switch
	if _, err := parseIDMSwitches([]string{"/z"}); err == nil {
		t.Error("expected error on unknown switch")
	}
}

func TestParseSettingValue(t *testing.T) {
	v, err := parseSettingValue("maxConnsDefault", "16")
	if err != nil || v.(int) != 16 {
		t.Fatalf("maxConnsDefault = (%v, %v)", v, err)
	}
	v, err = parseSettingValue("askBeforeStart", "false")
	if err != nil || v.(bool) != false {
		t.Fatalf("askBeforeStart = (%v, %v)", v, err)
	}
	v, err = parseSettingValue("captureExtensions", "zip, pdf, mp4")
	if err != nil {
		t.Fatalf("captureExtensions err: %v", err)
	}
	exts := v.([]string)
	if len(exts) != 3 || exts[0] != "zip" || exts[1] != "pdf" || exts[2] != "mp4" {
		t.Fatalf("captureExtensions = %v", exts)
	}
	if _, err := parseSettingValue("unknownKey", "1"); err == nil {
		t.Error("expected error for unknown setting key")
	}
}

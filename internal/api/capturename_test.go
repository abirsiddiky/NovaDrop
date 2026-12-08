package api

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"novadrop/internal/appdirs"
	"novadrop/internal/labserver"
	"novadrop/internal/manager"
)

func TestResolveCaptureFileName(t *testing.T) {
	tests := []struct {
		name     string
		in       CaptureNameInput
		wantName string
		wantCat  string
	}{
		{
			name: "URL ending .iso with empty fileName",
			in: CaptureNameInput{
				ExtensionFileName: "",
				OriginalURL:       "https://pub.linuxmint.io/stable/22.3/linuxmint-22.3-cinnamon-64bit.iso",
				MimeType:          "application/octet-stream",
			},
			wantName: "linuxmint-22.3-cinnamon-64bit.iso",
			wantCat:  appdirs.CategoryCompressed,
		},
		{
			name: "Content-Disposition with RFC 5987 filename*=UTF-8",
			in: CaptureNameInput{
				ExtensionFileName: "",
				ContentDispo:      `attachment; filename="fallback.dat"; filename*=UTF-8''Linux%20Mint%2022.3.iso`,
				OriginalURL:       "https://cdn.example.org/download?id=99",
			},
			wantName: "Linux Mint 22.3.iso",
			wantCat:  appdirs.CategoryCompressed,
		},
		{
			name: "download.bin from extension is ignored in favor of URL name",
			in: CaptureNameInput{
				ExtensionFileName: "download.bin",
				OriginalURL:       "https://pub.linuxmint.io/stable/22.3/linuxmint-22.3-cinnamon-64bit.iso",
				MimeType:          "application/octet-stream",
			},
			wantName: "linuxmint-22.3-cinnamon-64bit.iso",
			wantCat:  appdirs.CategoryCompressed,
		},
		{
			name: "octet-stream with extensionless URL keeps plain download (never .bin)",
			in: CaptureNameInput{
				ExtensionFileName: "",
				OriginalURL:       "https://files.example.org/download?id=42",
				MimeType:          "application/octet-stream",
			},
			wantName: "download",
			wantCat:  appdirs.CategoryGeneral,
		},
		{
			name: "query string after filename is stripped",
			in: CaptureNameInput{
				ExtensionFileName: "",
				OriginalURL:       "https://cdn.example.org/releases/file.zip?token=abc&sig=123",
			},
			wantName: "file.zip",
			wantCat:  appdirs.CategoryCompressed,
		},
		{
			name: "redirect to another host where finalUrl has real name",
			in: CaptureNameInput{
				ExtensionFileName: "",
				OriginalURL:       "https://short.example.org/dl?id=7",
				FinalURL:          "https://mirror.other.net/dist/NovaDrop-Setup.exe",
			},
			wantName: "NovaDrop-Setup.exe",
			wantCat:  appdirs.CategoryPrograms,
		},
		{
			name: "MIME fallback guesses well-known extensions without .bin",
			in: CaptureNameInput{
				ExtensionFileName: "index.php",
				OriginalURL:       "https://cdn.example.org/get",
				MimeType:          "application/pdf; charset=binary",
			},
			wantName: "download.pdf",
			wantCat:  appdirs.CategoryDocuments,
		},
		{
			name: "Windows reserved name and illegal characters are sanitized",
			in: CaptureNameInput{
				ExtensionFileName: `C:\Users\Downloads\CON.zip`,
				OriginalURL:       "https://cdn.example.org/x",
			},
			wantName: "_CON.zip",
			wantCat:  appdirs.CategoryCompressed,
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			got := ResolveCaptureFileName(tc.in)
			if got != tc.wantName {
				t.Errorf("ResolveCaptureFileName() = %q, want %q", got, tc.wantName)
			}
			if gotCat := appdirs.CategoryFor(got); gotCat != tc.wantCat {
				t.Errorf("CategoryFor(%q) = %q, want %q", got, gotCat, tc.wantCat)
			}
		})
	}
}

func TestAPI_CaptureAsyncProbeAndAddSafetyNet(t *testing.T) {
	const token = "capture-enrich-token"
	ts, mgr, cleanup := newTestAPIServer(t, token, nil)
	defer cleanup()

	lab := labserver.New(labserver.Config{})
	fileSrv := httptest.NewServer(lab)
	defer fileSrv.Close()

	// Connect WebSocket client first so capture_request and capture_update stream live.
	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/api/v1/events?token=" + token
	conn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("ws dial: %v", err)
	}
	defer conn.Close()

	// 1. POST /api/v1/capture for redirecting link (/redirect/file.zip -> /file/5/real-name.zip)
	// with empty fileName from extension.
	capBody, _ := json.Marshal(manager.CaptureRequest{
		URL:      fileSrv.URL + "/redirect/file.zip",
		FileName: "",
		Size:     -1,
		Mime:     "application/octet-stream",
		Source:   "browser",
	})
	req, _ := http.NewRequest(http.MethodPost, ts.URL+"/api/v1/capture", bytes.NewReader(capBody))
	req.Header.Set("X-Auth-Token", token)
	req.Header.Set("Content-Type", "application/json")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	var capResp manager.CaptureResponse
	_ = json.NewDecoder(resp.Body).Decode(&capResp)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK || capResp.Action != "handled" || capResp.CaptureID == "" {
		t.Fatalf("unexpected capture response: status=%d resp=%+v", resp.StatusCode, capResp)
	}

	var gotReq *manager.CaptureRequest
	var gotUpd *manager.CaptureUpdate
	deadline := time.Now().Add(5 * time.Second)
	for (gotReq == nil || gotUpd == nil) && time.Now().Before(deadline) {
		_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
		var ev struct {
			Type string          `json:"type"`
			Data json.RawMessage `json:"data"`
		}
		if err := conn.ReadJSON(&ev); err != nil {
			t.Fatalf("ws read: %v", err)
		}
		switch ev.Type {
		case manager.EventCaptureRequest:
			var r manager.CaptureRequest
			if err := json.Unmarshal(ev.Data, &r); err == nil {
				gotReq = &r
			}
		case manager.EventCaptureUpdate:
			var u manager.CaptureUpdate
			if err := json.Unmarshal(ev.Data, &u); err == nil {
				gotUpd = &u
			}
		}
	}
	if gotReq == nil || gotUpd == nil {
		t.Fatalf("expected both capture_request and capture_update, got req=%v upd=%v", gotReq, gotUpd)
	}
	if gotReq.CaptureID != capResp.CaptureID || gotUpd.CaptureID != capResp.CaptureID {
		t.Fatalf("captureId mismatch: resp=%q req=%q upd=%q", capResp.CaptureID, gotReq.CaptureID, gotUpd.CaptureID)
	}
	if gotUpd.FileName != "real-name.zip" {
		t.Errorf("capture_update fileName = %q, want real-name.zip", gotUpd.FileName)
	}
	if gotUpd.Category != appdirs.CategoryCompressed {
		t.Errorf("capture_update category = %q, want Compressed", gotUpd.Category)
	}
	if gotUpd.TotalSize != 5*1024*1024 {
		t.Errorf("capture_update totalSize = %d, want %d", gotUpd.TotalSize, 5*1024*1024)
	}
	if !strings.HasSuffix(gotUpd.FinalURL, "/file/5/real-name.zip") {
		t.Errorf("capture_update finalUrl = %q, want suffix /file/5/real-name.zip", gotUpd.FinalURL)
	}

	// 2. Manager.Add() safety net: even if caller submits "download.bin" + "General",
	// Add() must override with probed real name & corrected category.
	addRes, err := mgr.Add(context.Background(), manager.AddRequest{
		URL:      fileSrv.URL + "/redirect/file.zip",
		FileName: "download.bin",
		Category: "General",
		StartNow: false,
	})
	if err != nil {
		t.Fatalf("mgr.Add safety net failed: %v", err)
	}
	if addRes.Download.FileName != "real-name.zip" {
		t.Errorf("Add safety net FileName = %q, want real-name.zip", addRes.Download.FileName)
	}
	if addRes.Download.Category != appdirs.CategoryCompressed {
		t.Errorf("Add safety net Category = %q, want Compressed", addRes.Download.Category)
	}
}

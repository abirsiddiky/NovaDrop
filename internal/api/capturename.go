package api

import "novadrop/internal/engine"

// CaptureNameInput holds every available filename hint for a browser-captured
// download.
type CaptureNameInput = engine.CaptureNameInput

// IsValidCaptureFileName reports whether raw is a usable, non-generic filename.
func IsValidCaptureFileName(raw string) bool {
	return engine.IsValidCaptureFileName(raw)
}

// ResolveCaptureFileName computes the final sanitized filename for /capture
// following the priority order:
//  (a) extension fileName if non-empty and valid;
//  (b) Probe filename (Content-Disposition filename* then filename);
//  (c) last URL path segment of finalUrl (percent-decoded);
//  (d) last URL path segment of original url (percent-decoded);
//  (e) "download" + extension guessed from MIME (never ".bin").
func ResolveCaptureFileName(in CaptureNameInput) string {
	return engine.ResolveCaptureFileName(in)
}

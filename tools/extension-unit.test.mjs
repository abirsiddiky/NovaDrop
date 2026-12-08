/**
 * Plain-Node unit tests (zero frameworks) for extension/capture_rules.js.
 * Run with: node tools/extension-unit.test.mjs
 */

import assert from "node:assert/strict";
import {
  DEFAULT_CAPTURE_SETTINGS,
  extractExtension,
  isHostExcluded,
  normalizeCaptureSettings,
  sanitizeSuggestedFileName,
  shouldCaptureDownload,
} from "../extension/capture_rules.js";
import {
  VIDEO_ERROR_MESSAGES,
  mapVideoActionError,
} from "../extension/error_mapper.js";

let passed = 0;

function test(name, fn) {
  try {
    fn();
    passed++;
    console.log(`PASS  ${name}`);
  } catch (err) {
    console.error(`FAIL  ${name}`);
    console.error(err);
    process.exitCode = 1;
  }
}

test("captures listed extension above minimum size", () => {
  const res = shouldCaptureDownload(
    {
      url: "https://cdn.example.org/files/release.zip",
      filename: "release.zip",
      fileSize: 2 * 1024 * 1024,
    },
    DEFAULT_CAPTURE_SETTINGS,
  );
  assert.equal(res.capture, true);
  assert.equal(res.reason, "extension_match");
});

test("ignores when capture is disabled", () => {
  const res = shouldCaptureDownload(
    {
      url: "https://cdn.example.org/release.zip",
      filename: "release.zip",
      fileSize: 5 * 1024 * 1024,
    },
    { ...DEFAULT_CAPTURE_SETTINGS, enabled: false },
  );
  assert.equal(res.capture, false);
  assert.equal(res.reason, "disabled");
});

test("bypasses when Alt modifier is held", () => {
  const res = shouldCaptureDownload(
    {
      url: "https://cdn.example.org/release.zip",
      filename: "release.zip",
      fileSize: 5 * 1024 * 1024,
    },
    DEFAULT_CAPTURE_SETTINGS,
    { altHeld: true },
  );
  assert.equal(res.capture, false);
  assert.equal(res.reason, "alt_bypass");
});

test("ignores re-issued Give-Back URLs", () => {
  const url = "https://cdn.example.org/release.zip";
  const res = shouldCaptureDownload(
    { url, filename: "release.zip", fileSize: 5 * 1024 * 1024 },
    DEFAULT_CAPTURE_SETTINGS,
    { reissuedUrls: new Set([url]) },
  );
  assert.equal(res.capture, false);
  assert.equal(res.reason, "reissued");
});

test("ignores blob: and data: URLs", () => {
  for (const url of ["blob:https://example.com/1234", "data:application/zip;base64,UEs="]) {
    const res = shouldCaptureDownload(
      { url, filename: "export.zip", fileSize: 2 * 1024 * 1024 },
      { ...DEFAULT_CAPTURE_SETTINGS, captureAll: true },
    );
    assert.equal(res.capture, false);
    assert.equal(res.reason, "unsupported_scheme");
  }
});

test("ignores files smaller than minSizeKB", () => {
  const res = shouldCaptureDownload(
    {
      url: "https://cdn.example.org/tiny.zip",
      filename: "tiny.zip",
      fileSize: 128 * 1024,
    },
    { ...DEFAULT_CAPTURE_SETTINGS, minSizeKB: 512 },
  );
  assert.equal(res.capture, false);
  assert.equal(res.reason, "below_min_size");
});

test("ignores excluded host and subdomains (and excluded referrer)", () => {
  const settings = {
    ...DEFAULT_CAPTURE_SETTINGS,
    excludedHosts: ["internal.example.com"],
  };
  assert.equal(isHostExcluded("sub.internal.example.com", settings.excludedHosts), true);

  const byHost = shouldCaptureDownload(
    {
      url: "https://sub.internal.example.com/app.exe",
      filename: "app.exe",
      fileSize: 10 * 1024 * 1024,
    },
    settings,
  );
  assert.equal(byHost.capture, false);
  assert.equal(byHost.reason, "excluded_host");

  const byRef = shouldCaptureDownload(
    {
      url: "https://cdn.other.org/app.exe",
      filename: "app.exe",
      fileSize: 10 * 1024 * 1024,
      referrer: "https://internal.example.com/downloads",
    },
    settings,
  );
  assert.equal(byRef.capture, false);
  assert.equal(byRef.reason, "excluded_referrer");
});

test("captures unknown extension when captureAll is enabled", () => {
  const res = shouldCaptureDownload(
    {
      url: "https://cdn.example.org/model.safetensors",
      filename: "model.safetensors",
      fileSize: 100 * 1024 * 1024,
    },
    { ...DEFAULT_CAPTURE_SETTINGS, captureAll: true },
  );
  assert.equal(res.capture, true);
  assert.equal(res.reason, "capture_all");
});

test("extractExtension falls back to URL path and normalizes dots", () => {
  assert.equal(extractExtension("", "https://example.org/path/Movie.MKV?dl=1"), "mkv");
  assert.equal(extractExtension("C:\\Users\\test\\setup.EXE", ""), "exe");
  assert.equal(
    extractExtension(
      "download.bin",
      "https://pub.linuxmint.io/stable/22.3/linuxmint-22.3-cinnamon-64bit.iso",
    ),
    "iso",
  );
  const norm = normalizeCaptureSettings({ extensions: [".ZIP", "  .Pdf "] });
  assert.deepEqual(norm.extensions, ["zip", "pdf"]);
});

test("sanitizeSuggestedFileName keeps real basenames and drops generic/temp names", () => {
  assert.equal(
    sanitizeSuggestedFileName("C:\\Users\\Downloads\\linuxmint-22.3-cinnamon-64bit.iso"),
    "linuxmint-22.3-cinnamon-64bit.iso",
  );
  assert.equal(sanitizeSuggestedFileName("/tmp/archive.tar.gz"), "archive.tar.gz");
  for (const bad of [
    "",
    "download",
    "download.bin",
    "C:\\Users\\Downloads\\download.bin",
    "noextension",
    "file.php",
    "script.aspx",
    "page.html",
    "partial.crdownload",
    "temp.part",
    "dl.tmp",
  ]) {
    assert.equal(sanitizeSuggestedFileName(bad), "", `expected ${bad} to be dropped`);
  }
});

test("mapVideoActionError classifies native host missing, daemon stopped, timeout, and raw errors", () => {
  const missing1 = mapVideoActionError(
    new Error("Specified native messaging host not found."),
  );
  assert.equal(missing1.kind, "host_missing");
  assert.equal(missing1.message, VIDEO_ERROR_MESSAGES.HOST_MISSING);

  const missing2 = mapVideoActionError(
    "Access to the specified native messaging host is forbidden.",
  );
  assert.equal(missing2.kind, "host_missing");
  assert.equal(missing2.message, VIDEO_ERROR_MESSAGES.HOST_MISSING);

  const stopped = mapVideoActionError({
    ok: false,
    error: "daemon_unreachable",
    detail: "dial tcp 127.0.0.1: connection refused",
  });
  assert.equal(stopped.kind, "daemon_unreachable");
  assert.equal(stopped.message, VIDEO_ERROR_MESSAGES.DAEMON_NOT_RUNNING);

  const timeout1 = mapVideoActionError({ ok: false, error: "request_timeout" });
  assert.equal(timeout1.kind, "timeout");
  assert.equal(timeout1.message, VIDEO_ERROR_MESSAGES.TIMEOUT);

  const timeout2 = mapVideoActionError(
    new Error("request_timeout: native messaging timed out after 15 s"),
  );
  assert.equal(timeout2.kind, "timeout");
  assert.equal(timeout2.message, VIDEO_ERROR_MESSAGES.TIMEOUT);

  const other = mapVideoActionError({
    ok: false,
    error: "http_500",
    detail: "unexpected server error",
  });
  assert.equal(other.kind, "error");
  assert.equal(other.message, "unexpected server error");
});

console.log(`\n${passed} tests passed.`);

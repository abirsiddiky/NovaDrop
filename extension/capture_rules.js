/**
 * Pure download-capture decision logic shared between the extension service
 * worker and plain-Node unit tests.
 */

export const DEFAULT_CAPTURE_SETTINGS = Object.freeze({
  enabled: true,
  captureAll: false,
  minSizeKB: 512,
  extensions: Object.freeze([
    "zip", "rar", "7z", "tar", "gz", "iso",
    "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "epub",
    "mp3", "flac", "wav", "aac", "ogg", "m4a",
    "exe", "msi", "apk", "dmg", "deb", "rpm",
    "mp4", "mkv", "avi", "mov", "webm", "flv", "bin",
  ]),
  excludedHosts: Object.freeze([]),
});

/**
 * Normalizes a partial settings object onto DEFAULT_CAPTURE_SETTINGS.
 */
export function normalizeCaptureSettings(raw = {}) {
  const src = raw && typeof raw === "object" ? raw : {};
  const exts = Array.isArray(src.extensions)
    ? src.extensions
        .map((e) => String(e).trim().replace(/^\.+/, "").toLowerCase())
        .filter(Boolean)
    : [...DEFAULT_CAPTURE_SETTINGS.extensions];
  const hosts = Array.isArray(src.excludedHosts)
    ? src.excludedHosts
        .map((h) => String(h).trim().replace(/^\*\./, "").toLowerCase())
        .filter(Boolean)
    : [];
  const minSizeKB =
    typeof src.minSizeKB === "number" && Number.isFinite(src.minSizeKB) && src.minSizeKB >= 0
      ? Math.floor(src.minSizeKB)
      : DEFAULT_CAPTURE_SETTINGS.minSizeKB;

  return {
    enabled: src.enabled !== false,
    captureAll: src.captureAll === true,
    minSizeKB,
    extensions: exts,
    excludedHosts: hosts,
  };
}

/**
 * Generic/temporary extensions that should never override a probed or URL name.
 */
export const GENERIC_FILENAME_EXTENSIONS = Object.freeze(
  new Set([
    "bin",
    "download",
    "php",
    "asp",
    "aspx",
    "jsp",
    "cgi",
    "html",
    "htm",
    "tmp",
    "crdownload",
    "part",
  ]),
);

/**
 * Extracts only the basename from a browser filename hint and drops it
 * (returning "") if it has no extension, equals "download", or ends with a
 * generic/temporary extension so the daemon probes the real file name.
 */
export function sanitizeSuggestedFileName(filePathOrName) {
  if (typeof filePathOrName !== "string") return "";
  const trimmed = filePathOrName.trim();
  if (!trimmed) return "";
  const parts = trimmed.split(/[\\/]/);
  const base = (parts[parts.length - 1] || "").trim();
  if (!base) return "";
  if (base.toLowerCase() === "download") return "";
  const dot = base.lastIndexOf(".");
  if (dot <= 0 || dot === base.length - 1) return "";
  const ext = base.slice(dot + 1).toLowerCase();
  if (GENERIC_FILENAME_EXTENSIONS.has(ext)) return "";
  return base;
}

/**
 * Extracts a lowercase file extension (without dot) from a file name or URL path.
 */
export function extractExtension(fileName, rawUrl) {
  const cleanName = sanitizeSuggestedFileName(fileName);
  let candidate = cleanName;
  if (!candidate && typeof rawUrl === "string") {
    try {
      const u = new URL(rawUrl);
      if (u.pathname && !u.pathname.endsWith("/")) {
        const segs = u.pathname.split("/");
        candidate = decodeURIComponent(segs[segs.length - 1] || "");
      }
    } catch (_) {
      return "";
    }
  }
  const dot = candidate.lastIndexOf(".");
  if (dot <= 0 || dot === candidate.length - 1) return "";
  return candidate.slice(dot + 1).toLowerCase();
}

/**
 * Checks whether a hostname matches any excluded host entry (exact or subdomain).
 */
export function isHostExcluded(host, excludedHosts) {
  if (!host || !Array.isArray(excludedHosts) || excludedHosts.length === 0) {
    return false;
  }
  const target = host.toLowerCase();
  for (const raw of excludedHosts) {
    const pattern = String(raw).trim().replace(/^\*\./, "").toLowerCase();
    if (!pattern) continue;
    if (target === pattern || target.endsWith("." + pattern)) {
      return true;
    }
  }
  return false;
}

/**
 * Decides whether NovaDrop should capture a browser DownloadItem.
 *
 * @param {object} item Browser DownloadItem ({ url, finalUrl, filename, fileSize, referrer })
 * @param {object} rawSettings Capture settings from storage
 * @param {object} [ctx] Runtime context ({ altHeld: boolean, reissuedUrls: Set<string> })
 * @returns {{ capture: boolean, reason: string }}
 */
export function shouldCaptureDownload(item, rawSettings, ctx = {}) {
  const settings = normalizeCaptureSettings(rawSettings);
  if (!settings.enabled) {
    return { capture: false, reason: "disabled" };
  }
  if (ctx.altHeld === true) {
    return { capture: false, reason: "alt_bypass" };
  }

  const downloadUrl = String(item?.finalUrl || item?.url || "").trim();
  if (!downloadUrl) {
    return { capture: false, reason: "empty_url" };
  }
  if (ctx.reissuedUrls && typeof ctx.reissuedUrls.has === "function" && ctx.reissuedUrls.has(downloadUrl)) {
    return { capture: false, reason: "reissued" };
  }

  let parsed;
  try {
    parsed = new URL(downloadUrl);
  } catch (_) {
    return { capture: false, reason: "invalid_url" };
  }
  if (parsed.protocol !== "http:" && parsed.protocol !== "https:") {
    return { capture: false, reason: "unsupported_scheme" };
  }

  if (isHostExcluded(parsed.hostname, settings.excludedHosts)) {
    return { capture: false, reason: "excluded_host" };
  }
  if (item?.referrer) {
    try {
      const refUrl = new URL(item.referrer);
      if (isHostExcluded(refUrl.hostname, settings.excludedHosts)) {
        return { capture: false, reason: "excluded_referrer" };
      }
    } catch (_) {}
  }

  if (settings.captureAll) {
    return { capture: true, reason: "capture_all" };
  }

  const fileSize =
    typeof item?.fileSize === "number" && item.fileSize > 0
      ? item.fileSize
      : typeof item?.totalBytes === "number" && item.totalBytes > 0
        ? item.totalBytes
        : -1;
  if (fileSize > 0 && settings.minSizeKB > 0 && fileSize < settings.minSizeKB * 1024) {
    return { capture: false, reason: "below_min_size" };
  }

  const ext = extractExtension(item?.filename, downloadUrl);
  if (!ext) {
    return { capture: false, reason: "no_extension" };
  }
  if (settings.extensions.includes(ext)) {
    return { capture: true, reason: "extension_match" };
  }
  return { capture: false, reason: "extension_not_listed" };
}

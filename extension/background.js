/**
 * NovaDrop MV3 service worker: intercepts browser downloads, syncs capture
 * settings from novadropd via com.novadrop.host, enforces the Give-Back rule,
 * handles Alt-key bypass, context menus, and video analyze messages.
 */

import { ext } from "./api_shim.js";
import {
  DEFAULT_CAPTURE_SETTINGS,
  normalizeCaptureSettings,
  sanitizeSuggestedFileName,
  shouldCaptureDownload,
} from "./capture_rules.js";
import { mapVideoActionError } from "./error_mapper.js";

const NATIVE_HOST = "com.novadrop.host";
const STORAGE_KEY = "novadrop_settings";
const PICKER_LINKS_KEY = "novadrop_picker_links";
const DEBUG_LOG_KEY = "novadrop_debug_log";
const VIDEO_MSG_TIMEOUT_MS = 15_000;
const VIDEO_FORMATS_TIMEOUT_MS = 60_000;
const VIDEO_FORMATS_CACHE_TTL_MS = 5 * 60_000;
const videoFormatsCache = new Map();
const HELLO_ALARM_NAME = "novadrop-hello-heartbeat";
const HELLO_INTERVAL_MS = 60_000;
const MENU_DOWNLOAD_ONE = "novadrop-download-one";
const MENU_DOWNLOAD_ALL = "novadrop-download-all";
const MENU_DOWNLOAD_SELECTED = "novadrop-download-selected";

function isFirefoxBrowser() {
  return String(navigator?.userAgent || "").includes("Firefox/");
}

function detectBrowserName() {
  const ua = String(navigator?.userAgent || "");
  if (ua.includes("Firefox/")) return "firefox";

  const brands = Array.isArray(navigator?.userAgentData?.brands)
    ? navigator.userAgentData.brands.map((b) => String(b?.brand || "").toLowerCase())
    : [];
  if (brands.some((b) => b.includes("brave"))) return "brave";
  if (brands.some((b) => b.includes("edge"))) return "edge";
  if (brands.some((b) => b.includes("opera"))) return "opera";
  if (brands.some((b) => b.includes("vivaldi"))) return "vivaldi";
  if (
    brands.some((b) => b.includes("chromium")) &&
    !brands.some((b) => b.includes("google chrome"))
  ) {
    return "chromium";
  }

  if (ua.includes("Edg/")) return "edge";
  if (ua.includes("OPR/") || ua.includes("Opera")) return "opera";
  if (ua.includes("Vivaldi/")) return "vivaldi";
  if (navigator?.brave || ua.includes("Brave")) return "brave";
  return "chrome";
}

function getExtensionVersion() {
  try {
    return String(ext.runtime.getManifest()?.version || "0.4.0");
  } catch (_) {
    return "0.4.0";
  }
}

// Tracks URLs re-issued by NovaDrop's Give-Back rule so they are not recaptured.
const reissuedUrls = new Set();

// On Chromium, onDeterminingFilename fires right after response headers arrive
// with the real Content-Disposition / URL suggested filename. We wait up to
// 400 ms for it per download id before cancelling & forwarding to nmhost.
const DETERMINING_WAIT_MS = 400;
const hasDeterminingFilename = Boolean(
  !isFirefoxBrowser() &&
    ext.downloads.onDeterminingFilename &&
    typeof ext.downloads.onDeterminingFilename.addListener === "function",
);
const suggestedFilenames = new Map();
const pendingDownloads = new Map();

// Tracks Alt modifier state reported by content/alt_tracker.js.
let altHeld = false;
let lastAltTimestamp = 0;

let cachedSettings = normalizeCaptureSettings(DEFAULT_CAPTURE_SETTINGS);
let daemonConnected = false;
let daemonVersion = "";

function isAltActive() {
  return altHeld || Date.now() - lastAltTimestamp < 1500;
}

function markReissued(url) {
  reissuedUrls.add(url);
  setTimeout(() => reissuedUrls.delete(url), 60_000);
}

async function loadSettings() {
  try {
    const res = await ext.storage.syncGet(STORAGE_KEY);
    cachedSettings = normalizeCaptureSettings(res?.[STORAGE_KEY]);
  } catch (_) {
    cachedSettings = normalizeCaptureSettings(DEFAULT_CAPTURE_SETTINGS);
  }
  await updateBadge();
}

async function saveSettings(next) {
  cachedSettings = normalizeCaptureSettings(next);
  try {
    await ext.storage.syncSet({ [STORAGE_KEY]: cachedSettings });
  } catch (_) {}
  await updateBadge();
}

const ICONS_ON = {
  16: "icons/icon-16.png",
  32: "icons/icon-32.png",
  48: "icons/icon-48.png",
  128: "icons/icon-128.png",
};

const ICONS_OFF = {
  16: "icons/icon-off-16.png",
  32: "icons/icon-off-32.png",
  48: "icons/icon-off-48.png",
  128: "icons/icon-off-128.png",
};

async function updateBadge() {
  try {
    const on = cachedSettings.enabled;
    await ext.action.setIcon({ path: on ? ICONS_ON : ICONS_OFF });
    await ext.action.setBadgeText({ text: on ? "ON" : "OFF" });
    await ext.action.setBadgeBackgroundColor({
      color: on ? "#1D5FD6" : "#6B7280",
    });
  } catch (_) {}
}

async function sendHelloAndSyncSettings() {
  const browserName = detectBrowserName();
  const extVersion = getExtensionVersion();
  try {
    const reply = await ext.runtime.sendNativeMessage(NATIVE_HOST, {
      type: "hello",
      browser: browserName,
      version: extVersion,
    });
    if (reply && reply.ok) {
      daemonConnected = true;
      daemonVersion = String(reply.version || "");
      if (reply.settings && typeof reply.settings === "object") {
        const ds = reply.settings;
        const merged = {
          ...cachedSettings,
          enabled:
            typeof ds.browserCaptureEnabled === "boolean"
              ? ds.browserCaptureEnabled
              : cachedSettings.enabled,
          minSizeKB:
            typeof ds.minCaptureSizeKB === "number"
              ? ds.minCaptureSizeKB
              : cachedSettings.minSizeKB,
          extensions: Array.isArray(ds.captureExtensions)
            ? ds.captureExtensions
            : cachedSettings.extensions,
          excludedHosts: Array.isArray(ds.captureExcludedHosts)
            ? ds.captureExcludedHosts
            : cachedSettings.excludedHosts,
        };
        await saveSettings(merged);
      }
      return { ok: true, version: daemonVersion, browser: browserName };
    }
  } catch (_) {}
  daemonConnected = false;
  daemonVersion = "";
  return { ok: false, error: "daemon_unreachable", browser: browserName };
}

function ensureHelloHeartbeat() {
  ext.alarms.create(HELLO_ALARM_NAME, { periodInMinutes: 1 });
}

async function collectCookieHeader(rawUrl) {
  try {
    const cookies = await ext.cookies.getAll({ url: rawUrl });
    if (!Array.isArray(cookies) || cookies.length === 0) return "";
    return cookies.map((c) => `${c.name}=${c.value}`).join("; ");
  } catch (_) {
    return "";
  }
}

function baseFileName(filePathOrName) {
  if (!filePathOrName) return "";
  const parts = String(filePathOrName).split(/[\\/]/);
  return parts[parts.length - 1] || "";
}

async function sendCaptureToDaemon(payload) {
  try {
    const reply = await ext.runtime.sendNativeMessage(NATIVE_HOST, {
      type: "capture",
      ...payload,
    });
    if (reply && reply.ok) {
      daemonConnected = true;
      return reply;
    }
    daemonConnected = false;
    return { ok: false, error: reply?.error || "daemon_unreachable" };
  } catch (err) {
    daemonConnected = false;
    return { ok: false, error: err?.message || "host_error" };
  }
}

async function giveBackToBrowser(downloadUrl, fileName) {
  markReissued(downloadUrl);
  const opts = { url: downloadUrl };
  const safeBase = sanitizeSuggestedFileName(fileName);
  if (safeBase) {
    opts.filename = safeBase;
  }
  try {
    await ext.downloads.download(opts);
  } catch (_) {
    try {
      await ext.downloads.download({ url: downloadUrl });
    } catch (_) {}
  }
}

async function finalizeDownloadCapture(item, suggestedName) {
  const rawUrl = String(item.url || "").trim();
  const finalUrl = String(item.finalUrl || item.url || "").trim();
  const downloadUrl = finalUrl || rawUrl;
  if (!downloadUrl) return;

  if (reissuedUrls.has(downloadUrl) || (rawUrl && reissuedUrls.has(rawUrl))) {
    reissuedUrls.delete(downloadUrl);
    if (rawUrl) reissuedUrls.delete(rawUrl);
    return;
  }

  const effectiveItem = {
    ...item,
    filename: suggestedName || item.filename || "",
  };
  const decision = shouldCaptureDownload(effectiveItem, cachedSettings, {
    altHeld: isAltActive(),
    reissuedUrls,
  });
  if (!decision.capture) return;

  // Cancel and erase the browser's own download first (only cancel while still
  // in progress so Chrome never logs "Download must be in progress").
  let shouldCancel = item.state !== "complete" && item.state !== "interrupted";
  try {
    const matches = await ext.downloads.search({ id: item.id });
    if (Array.isArray(matches) && matches.length > 0) {
      shouldCancel = matches[0].state === "in_progress";
    }
  } catch (_) {}
  if (shouldCancel) {
    try {
      await ext.downloads.cancel(item.id);
    } catch (_) {}
  }
  try {
    await ext.downloads.erase({ id: item.id });
  } catch (_) {}

  const cookies = await collectCookieHeader(downloadUrl);
  const referer = String(item.referrer || "");
  const headers = {
    "User-Agent": navigator.userAgent,
  };
  if (referer) headers.Referer = referer;
  if (cookies) headers.Cookie = cookies;

  // Send only a valid basename; never turn an unknown or generic name into
  // "download.bin" — let the daemon probe the real name instead.
  const fileName = sanitizeSuggestedFileName(suggestedName || item.filename || "");
  const totalBytes =
    typeof item.totalBytes === "number" && item.totalBytes > 0
      ? item.totalBytes
      : -1;
  const size =
    typeof item.fileSize === "number" && item.fileSize > 0
      ? item.fileSize
      : totalBytes;

  const payload = {
    url: rawUrl || finalUrl,
    finalUrl,
    headers,
    fileName,
    size,
    totalBytes,
    mime: String(item.mime || ""),
    referer,
    cookies,
    extDownloadCreatedMs: typeof item._extCreatedMs === "number" ? item._extCreatedMs : Date.now(),
  };
  console.debug("[NovaDrop] capture payload", JSON.stringify(payload));

  const reply = await sendCaptureToDaemon(payload);

  // GIVE BACK RULE: never lose a download if daemon/host fails or ignores it.
  if (!reply.ok || reply.action !== "handled") {
    await giveBackToBrowser(downloadUrl, fileName);
  }
}

function settlePendingDownload(id, suggestedName) {
  const entry = pendingDownloads.get(id);
  if (!entry || entry.settled) return;
  entry.settled = true;
  if (entry.timer) {
    clearTimeout(entry.timer);
    entry.timer = null;
  }
  pendingDownloads.delete(id);
  const hint = suggestedName || suggestedFilenames.get(id) || "";
  suggestedFilenames.delete(id);
  void finalizeDownloadCapture(entry.item, hint);
}

function handleDownloadCreated(item) {
  if (!item || typeof item.id !== "number") return;
  item._extCreatedMs = Date.now();
  const downloadUrl = String(item.finalUrl || item.url || "").trim();
  if (!downloadUrl) return;

  if (reissuedUrls.has(downloadUrl) || (item.url && reissuedUrls.has(item.url))) {
    reissuedUrls.delete(downloadUrl);
    if (item.url) reissuedUrls.delete(item.url);
    return;
  }

  // Firefox has no onDeterminingFilename: capture immediately (0 ms) and rely
  // on the daemon's real HTTP probe.
  if (!hasDeterminingFilename) {
    void finalizeDownloadCapture(item, String(item.filename || ""));
    return;
  }

  // Chromium: if onDeterminingFilename already fired for this id, settle now.
  if (suggestedFilenames.has(item.id)) {
    const known = suggestedFilenames.get(item.id) || "";
    suggestedFilenames.delete(item.id);
    void finalizeDownloadCapture(item, known);
    return;
  }

  const entry = {
    item,
    settled: false,
    timer: setTimeout(() => {
      settlePendingDownload(item.id, "");
    }, DETERMINING_WAIT_MS),
  };
  pendingDownloads.set(item.id, entry);
}

if (hasDeterminingFilename) {
  ext.downloads.onDeterminingFilename.addListener((item, suggest) => {
    // Always invoke suggest() synchronously BEFORE scheduling cancel() so
    // Chrome never throws "Unchecked runtime.lastError: Download must be in progress".
    try {
      suggest();
    } catch (_) {}

    if (item && typeof item.id === "number") {
      const rawName = String(item.filename || "");
      suggestedFilenames.set(item.id, rawName);
      setTimeout(() => suggestedFilenames.delete(item.id), 10_000);
      const entry = pendingDownloads.get(item.id);
      if (entry && !entry.settled) {
        entry.item = {
          ...entry.item,
          ...item,
          filename: rawName || entry.item.filename,
        };
        setTimeout(() => settlePendingDownload(item.id, rawName), 0);
      }
    }
  });
}

function registerContextMenus() {
  ext.contextMenus
    .removeAll()
    .catch(() => {})
    .finally(() => {
      ext.contextMenus.create({
        id: MENU_DOWNLOAD_ONE,
        title: "Download with NovaDrop",
        contexts: ["link", "video", "audio", "image"],
      });
      ext.contextMenus.create({
        id: MENU_DOWNLOAD_ALL,
        title: "Download all links on this page",
        contexts: ["page"],
      });
      ext.contextMenus.create({
        id: MENU_DOWNLOAD_SELECTED,
        title: "Download selected links",
        contexts: ["selection"],
      });
    });
}

async function collectLinksFromTab(tabId, selectionOnly) {
  const results = await ext.scripting.executeScript({
    target: { tabId },
    args: [selectionOnly],
    func: (onlySelected) => {
      const seen = new Set();
      const out = [];

      function addUrl(raw, label) {
        if (!raw) return;
        let abs;
        try {
          abs = new URL(raw, document.baseURI).href;
        } catch (_) {
          return;
        }
        if (!abs.startsWith("http://") && !abs.startsWith("https://")) return;
        if (seen.has(abs)) return;
        seen.add(abs);
        let name = "";
        try {
          const u = new URL(abs);
          const segs = u.pathname.split("/").filter(Boolean);
          name = decodeURIComponent(segs[segs.length - 1] || "");
        } catch (_) {}
        out.push({
          url: abs,
          fileName: name,
          label: (label || name || abs).trim().slice(0, 140),
          referer: location.href,
        });
      }

      if (onlySelected) {
        const sel = window.getSelection();
        if (sel && sel.rangeCount > 0) {
          for (let i = 0; i < sel.rangeCount; i++) {
            const frag = sel.getRangeAt(i).cloneContents();
            frag.querySelectorAll("a[href]").forEach((a) => addUrl(a.getAttribute("href"), a.textContent));
            frag.querySelectorAll("video[src], audio[src], source[src], img[src]").forEach((el) =>
              addUrl(el.getAttribute("src"), el.getAttribute("alt") || ""),
            );
          }
          // Also scan plain-text URLs inside selection.
          const textMatches = sel.toString().match(/https?:\/\/[^\s"'<>]+/g) || [];
          for (const m of textMatches) addUrl(m, m);
        }
      } else {
        document.querySelectorAll("a[href]").forEach((a) => addUrl(a.href, a.textContent));
        document
          .querySelectorAll("video[src], audio[src], source[src]")
          .forEach((el) => addUrl(el.src, el.getAttribute("title") || ""));
      }
      return out;
    },
  });
  return Array.isArray(results) && results[0]?.result ? results[0].result : [];
}

async function handleContextMenuClick(info, tab) {
  if (info.menuItemId === MENU_DOWNLOAD_ONE) {
    const targetUrl = info.linkUrl || info.srcUrl || "";
    if (!targetUrl) return;
    const cookies = await collectCookieHeader(targetUrl);
    const referer = String(info.pageUrl || tab?.url || "");
    const headers = { "User-Agent": navigator.userAgent };
    if (referer) headers.Referer = referer;
    if (cookies) headers.Cookie = cookies;

    const reply = await sendCaptureToDaemon({
      url: targetUrl,
      headers,
      fileName: "",
      size: -1,
      mime: "",
      referer,
      cookies,
    });
    if (!reply.ok) {
      await giveBackToBrowser(targetUrl, "");
    }
    return;
  }

  if (
    (info.menuItemId === MENU_DOWNLOAD_ALL ||
      info.menuItemId === MENU_DOWNLOAD_SELECTED) &&
    tab?.id != null
  ) {
    const links = await collectLinksFromTab(
      tab.id,
      info.menuItemId === MENU_DOWNLOAD_SELECTED,
    );
    await ext.storage.localSet({ [PICKER_LINKS_KEY]: links });
    await ext.tabs.create({ url: ext.runtime.getURL("picker.html") });
  }
}

async function appendDebugLog(entry) {
  try {
    const res = await ext.storage.localGet(DEBUG_LOG_KEY);
    const list = Array.isArray(res?.[DEBUG_LOG_KEY]) ? res[DEBUG_LOG_KEY] : [];
    list.unshift({
      ts: Date.now(),
      action: String(entry.action || ""),
      pageUrl: String(entry.pageUrl || ""),
      ok: Boolean(entry.ok),
      kind: String(entry.kind || ""),
      message: String(entry.message || ""),
      rawError: String(entry.rawError || ""),
    });
    if (list.length > 50) list.length = 50;
    await ext.storage.localSet({ [DEBUG_LOG_KEY]: list });
  } catch (_) {}
}

function sendNativeMessageWithTimeout(payload, timeoutMs) {
  return new Promise((resolve, reject) => {
    let settled = false;
    const timer = setTimeout(() => {
      if (settled) return;
      settled = true;
      reject(new Error("request_timeout: native messaging timed out after 15 s"));
    }, timeoutMs);

    Promise.resolve(ext.runtime.sendNativeMessage(NATIVE_HOST, payload)).then(
      (res) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        resolve(res);
      },
      (err) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        reject(err);
      },
    );
  });
}

async function handleRuntimeMessage(msg) {
  if (!msg || typeof msg !== "object") return { ok: false };

  switch (msg.type) {
    case "alt_state":
      altHeld = Boolean(msg.altKey);
      if (altHeld) lastAltTimestamp = Date.now();
      return { ok: true };

    case "open_debug_page":
      try {
        await ext.tabs.create({ url: ext.runtime.getURL("debug.html") });
      } catch (_) {}
      return { ok: true };

    case "video_analyze": {
      const pageUrl = String(msg.pageUrl || "");
      const title = String(msg.title || "");
      const browserName = detectBrowserName();
      const cookies = await collectCookieHeader(pageUrl);
      const headers = {
        "User-Agent": navigator.userAgent,
      };
      if (pageUrl) {
        headers.Referer = pageUrl;
      }

      try {
        const reply = await sendNativeMessageWithTimeout(
          {
            type: "video_analyze",
            pageUrl,
            title,
            browser: browserName,
            cookies,
            headers,
          },
          VIDEO_MSG_TIMEOUT_MS,
        );
        if (reply && reply.ok) {
          daemonConnected = true;
          await appendDebugLog({
            action: "video_detected",
            pageUrl,
            ok: true,
            kind: "ok",
            message: "Opening in NovaDrop...",
            rawError: `requestId=${reply.requestId || ""}`,
          });
          return {
            ok: true,
            requestId: reply.requestId || "",
            deduplicated: Boolean(reply.deduplicated),
          };
        }
        const mapped = mapVideoActionError(reply);
        if (mapped.kind === "daemon_unreachable" || mapped.kind === "host_missing") {
          daemonConnected = false;
        }
        await appendDebugLog({
          action: "video_detected",
          pageUrl,
          ok: false,
          kind: mapped.kind,
          message: mapped.message,
          rawError: mapped.rawError,
        });
        return { ok: false, ...mapped };
      } catch (err) {
        const mapped = mapVideoActionError(err);
        if (mapped.kind === "daemon_unreachable" || mapped.kind === "host_missing") {
          daemonConnected = false;
        }
        await appendDebugLog({
          action: "video_detected",
          pageUrl,
          ok: false,
          kind: mapped.kind,
          message: mapped.message,
          rawError: mapped.rawError,
        });
        return { ok: false, ...mapped };
      }
    }

    case "video_formats": {
      const pageUrl = String(msg.pageUrl || "").trim();
      if (!pageUrl) {
        return { ok: false, error: "missing_url", message: "No video URL found" };
      }
      const cached = videoFormatsCache.get(pageUrl);
      if (cached && Date.now() - cached.ts < VIDEO_FORMATS_CACHE_TTL_MS && !msg.forceRefresh) {
        return { ok: true, ...cached.data, cached: true };
      }
      const cookies = await collectCookieHeader(pageUrl);
      const headers = { "User-Agent": navigator.userAgent };
      if (pageUrl) headers.Referer = pageUrl;

      try {
        const reply = await sendNativeMessageWithTimeout(
          {
            type: "video_formats",
            pageUrl,
            referer: pageUrl,
            cookies,
            headers,
          },
          VIDEO_FORMATS_TIMEOUT_MS,
        );
        if (reply && reply.ok && Array.isArray(reply.formats)) {
          daemonConnected = true;
          const data = {
            title: String(reply.title || msg.title || ""),
            thumbnail: String(reply.thumbnail || ""),
            pageUrl: String(reply.pageUrl || pageUrl),
            formats: reply.formats,
          };
          videoFormatsCache.set(pageUrl, { ts: Date.now(), data });
          if (videoFormatsCache.size > 30) {
            const oldestKey = videoFormatsCache.keys().next().value;
            if (oldestKey) videoFormatsCache.delete(oldestKey);
          }
          await appendDebugLog({
            action: "video_formats",
            pageUrl,
            ok: true,
            kind: "ok",
            message: `Loaded ${data.formats.length} formats`,
            rawError: "",
          });
          return { ok: true, ...data };
        }
        const mapped = mapVideoActionError(reply);
        if (mapped.kind === "daemon_unreachable" || mapped.kind === "host_missing") {
          daemonConnected = false;
        }
        await appendDebugLog({
          action: "video_formats",
          pageUrl,
          ok: false,
          kind: mapped.kind,
          message: mapped.message,
          rawError: mapped.rawError,
        });
        return { ok: false, ...mapped };
      } catch (err) {
        const mapped = mapVideoActionError(err);
        if (mapped.kind === "daemon_unreachable" || mapped.kind === "host_missing") {
          daemonConnected = false;
        }
        await appendDebugLog({
          action: "video_formats",
          pageUrl,
          ok: false,
          kind: mapped.kind,
          message: mapped.message,
          rawError: mapped.rawError,
        });
        return { ok: false, ...mapped };
      }
    }

    case "video_download": {
      const pageUrl = String(msg.pageUrl || "").trim();
      const formatId = String(msg.formatId || "").trim();
      const title = String(msg.title || "").trim();
      const cookies = await collectCookieHeader(pageUrl);
      const headers = { "User-Agent": navigator.userAgent };
      if (pageUrl) headers.Referer = pageUrl;

      try {
        const reply = await sendNativeMessageWithTimeout(
          {
            type: "video_download",
            pageUrl,
            formatId,
            title,
            referer: pageUrl,
            cookies,
            headers,
          },
          VIDEO_MSG_TIMEOUT_MS,
        );
        if (reply && reply.ok) {
          daemonConnected = true;
          await appendDebugLog({
            action: "video_download",
            pageUrl,
            ok: true,
            kind: "ok",
            message: `Started ${formatId}`,
            rawError: "",
          });
          return { ok: true, download: reply.download || null };
        }
        const mapped = mapVideoActionError(reply);
        if (mapped.kind === "daemon_unreachable" || mapped.kind === "host_missing") {
          daemonConnected = false;
        }
        await appendDebugLog({
          action: "video_download",
          pageUrl,
          ok: false,
          kind: mapped.kind,
          message: mapped.message,
          rawError: mapped.rawError,
        });
        return { ok: false, ...mapped };
      } catch (err) {
        const mapped = mapVideoActionError(err);
        if (mapped.kind === "daemon_unreachable" || mapped.kind === "host_missing") {
          daemonConnected = false;
        }
        await appendDebugLog({
          action: "video_download",
          pageUrl,
          ok: false,
          kind: mapped.kind,
          message: mapped.message,
          rawError: mapped.rawError,
        });
        return { ok: false, ...mapped };
      }
    }

    case "add_links": {
      const rawLinks = Array.isArray(msg.links) ? msg.links : [];
      const enriched = [];
      for (const item of rawLinks) {
        if (!item?.url) continue;
        const cookies = await collectCookieHeader(item.url);
        enriched.push({
          url: item.url,
          fileName: item.fileName || "",
          referer: item.referer || "",
          cookies,
          headers: { "User-Agent": navigator.userAgent },
        });
      }
      try {
        return await ext.runtime.sendNativeMessage(NATIVE_HOST, {
          type: "add_links",
          links: enriched,
          startNow: Boolean(msg.startNow),
        });
      } catch (err) {
        return { ok: false, error: err?.message || "daemon_unreachable" };
      }
    }

    case "get_status": {
      const hello = await sendHelloAndSyncSettings();
      return {
        ok: true,
        connected: hello.ok,
        version: daemonVersion,
        browser: hello.browser,
        settings: cachedSettings,
      };
    }

    case "update_settings": {
      await saveSettings({ ...cachedSettings, ...(msg.settings || {}) });
      return { ok: true, settings: cachedSettings };
    }

    default:
      return { ok: false, error: "unknown_message" };
  }
}

// Wire listeners at top level so MV3 service worker wakes reliably.
ext.runtime.onInstalled?.addListener((details) => {
  registerContextMenus();
  ensureHelloHeartbeat();
  void loadSettings().then(sendHelloAndSyncSettings);
  if (details && details.reason === "install") {
    void ext.tabs.create({ url: ext.runtime.getURL("installed.html") }).catch(() => {});
  }
});

ext.runtime.onStartup?.addListener(() => {
  registerContextMenus();
  ensureHelloHeartbeat();
  void loadSettings().then(sendHelloAndSyncSettings);
});

ext.alarms.onAlarm?.addListener((alarm) => {
  if (alarm?.name === HELLO_ALARM_NAME) {
    void sendHelloAndSyncSettings();
  }
});

// Send hello again every 60 seconds while the service worker stays alive.
setInterval(() => {
  void sendHelloAndSyncSettings();
}, HELLO_INTERVAL_MS);

ext.downloads.onCreated?.addListener((item) => {
  void handleDownloadCreated(item);
});

ext.contextMenus.onClicked?.addListener((info, tab) => {
  void handleContextMenuClick(info, tab);
});

ext.storage.onChanged?.addListener((changes, area) => {
  if (area === "sync" && changes[STORAGE_KEY]?.newValue) {
    cachedSettings = normalizeCaptureSettings(changes[STORAGE_KEY].newValue);
    void updateBadge();
  }
});

ext.runtime.onMessage?.addListener((msg, _sender, sendResponse) => {
  Promise.resolve(handleRuntimeMessage(msg))
    .then(sendResponse)
    .catch((err) => sendResponse({ ok: false, error: String(err) }));
  return true;
});

ensureHelloHeartbeat();
void loadSettings().then(sendHelloAndSyncSettings);

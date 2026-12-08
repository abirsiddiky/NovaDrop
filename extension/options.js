import { ext } from "./api_shim.js";
import { DEFAULT_CAPTURE_SETTINGS, normalizeCaptureSettings } from "./capture_rules.js";

const STORAGE_KEY = "novadrop_settings";
const HIDDEN_SITES_KEY = "novadrop_hidden_video_sites";

const form = document.getElementById("optionsForm");
const enabledEl = document.getElementById("enabled");
const captureAllEl = document.getElementById("captureAll");
const minSizeEl = document.getElementById("minSizeKB");
const extensionsEl = document.getElementById("extensions");
const excludedHostsEl = document.getElementById("excludedHosts");
const hiddenVideoEl = document.getElementById("hiddenVideoSites");
const syncBtn = document.getElementById("syncBtn");
const statusMsg = document.getElementById("statusMsg");

function setStatus(text, isError = false) {
  statusMsg.textContent = text;
  statusMsg.className = isError ? "msg err" : "msg ok";
}

function render(settings, hiddenSites) {
  enabledEl.checked = settings.enabled;
  captureAllEl.checked = settings.captureAll;
  minSizeEl.value = String(settings.minSizeKB);
  extensionsEl.value = settings.extensions.join(", ");
  excludedHostsEl.value = settings.excludedHosts.join("\n");
  hiddenVideoEl.value = (hiddenSites || []).join("\n");
}

async function load() {
  const [syncData, localData] = await Promise.all([
    ext.storage.syncGet(STORAGE_KEY).catch(() => ({})),
    ext.storage.localGet(HIDDEN_SITES_KEY).catch(() => ({})),
  ]);
  const settings = normalizeCaptureSettings(
    syncData?.[STORAGE_KEY] || DEFAULT_CAPTURE_SETTINGS,
  );
  const hiddenSites = Array.isArray(localData?.[HIDDEN_SITES_KEY])
    ? localData[HIDDEN_SITES_KEY]
    : [];
  render(settings, hiddenSites);
}

form.addEventListener("submit", async (e) => {
  e.preventDefault();
  const minKB = Number(minSizeEl.value);
  if (!Number.isFinite(minKB) || minKB < 0 || !Number.isInteger(minKB)) {
    setStatus("Minimum size must be a whole number >= 0", true);
    return;
  }

  const extensions = extensionsEl.value
    .split(/[\s,;]+/)
    .map((s) => s.trim().replace(/^\.+/, "").toLowerCase())
    .filter(Boolean);

  if (extensions.length === 0 && !captureAllEl.checked) {
    setStatus("Provide at least one extension or enable Capture all", true);
    return;
  }

  const excludedHosts = excludedHostsEl.value
    .split(/[\r\n,;]+/)
    .map((s) => s.trim().toLowerCase())
    .filter(Boolean);

  const hiddenVideoSites = hiddenVideoEl.value
    .split(/[\r\n,;]+/)
    .map((s) => s.trim().toLowerCase())
    .filter(Boolean);

  const nextSettings = normalizeCaptureSettings({
    enabled: enabledEl.checked,
    captureAll: captureAllEl.checked,
    minSizeKB: minKB,
    extensions: [...new Set(extensions)],
    excludedHosts: [...new Set(excludedHosts)],
  });

  await ext.runtime.sendMessage({
    type: "update_settings",
    settings: nextSettings,
  });
  await ext.storage.localSet({ [HIDDEN_SITES_KEY]: [...new Set(hiddenVideoSites)] });
  setStatus("Saved");
});

syncBtn.addEventListener("click", async () => {
  setStatus("Syncing...");
  const res = await ext.runtime.sendMessage({ type: "get_status" });
  if (res && res.connected && res.settings) {
    const localData = await ext.storage.localGet(HIDDEN_SITES_KEY).catch(() => ({}));
    render(normalizeCaptureSettings(res.settings), localData?.[HIDDEN_SITES_KEY] || []);
    setStatus("Synced with NovaDrop daemon");
  } else {
    setStatus("NovaDrop daemon is unreachable", true);
  }
});

void load();

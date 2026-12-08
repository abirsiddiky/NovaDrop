/**
 * Floating draggable "Download video" overlay with an in-browser quality
 * selector dropdown, injected into a closed Shadow DOM over visible <video>
 * elements (YouTube, Facebook Watch/Reels/Feed, Vimeo, Twitch, Dailymotion,
 * Bilibili, and generic HTML5 video players).
 */
(() => {
  if (window.__novadropVideoInjected) return;
  window.__novadropVideoInjected = true;

  const isFirefox = String(navigator?.userAgent || "").includes("Firefox/");
  const api = isFirefox && typeof browser !== "undefined" ? browser : chrome;
  const hostName = location.hostname.toLowerCase();
  const POS_STORAGE_KEY = "novadrop_video_btn_pos";
  const HIDDEN_SITES_KEY = "novadrop_hidden_video_sites";

  const KNOWN_WATCH_PATTERNS = [
    /^https?:\/\/(www\.|m\.|music\.)?youtube\.com\/(watch|shorts)/i,
    /^https?:\/\/((www|m|web)\.)?facebook\.com\/(watch|reel|videos|share\/[vr]|[^/]+\/videos\/|[^/]+\/posts\/)/i,
    /^https?:\/\/fb\.watch\//i,
    /^https?:\/\/(www\.)?vimeo\.com\/\d+/i,
    /^https?:\/\/(www\.)?dailymotion\.com\/video\//i,
    /^https?:\/\/(www\.)?twitch\.tv\/(videos\/|[^/]+\/clip\/)/i,
    /^https?:\/\/(www\.)?bilibili\.com\/video\//i,
  ];

  const FACEBOOK_HOST_RE = /(^|\.)(facebook\.com|fb\.watch)$/i;
  const FACEBOOK_VIDEO_LINK_RE =
    /\/(reel\/\d+|videos\/\d+|watch\/?\?.*v=\d+|share\/[vr]\/[^/?#]+|[^/]+\/videos\/[^/?#]+)/i;

  let hiddenOnSite = false;
  let savedOffset = null; // { left, top }
  let activeHostEl = null;
  let activeStatus = null;
  let trackedVideo = null;
  let scanTimer = null;
  let scrollScanTimer = null;
  let lastUrl = location.href;

  // Quality picker menu state
  let menuEl = null;
  let menuOpen = false;
  let menuTitleEl = null;
  let menuBodyEl = null;
  let menuOpenAppBtn = null;
  let lastLoadedUrl = "";
  let lastLoadedData = null;
  let loadingFormats = false;
  let showToastFn = null;

  function storageGet(keys) {
    return new Promise((resolve) => {
      try {
        if (isFirefox && typeof browser !== "undefined") {
          browser.storage.local.get(keys).then(resolve, () => resolve({}));
        } else {
          chrome.storage.local.get(keys, (res) => resolve(res || {}));
        }
      } catch (_) {
        resolve({});
      }
    });
  }

  function storageSet(obj) {
    return new Promise((resolve) => {
      try {
        if (isFirefox && typeof browser !== "undefined") {
          browser.storage.local.set(obj).then(resolve, resolve);
        } else {
          chrome.storage.local.set(obj, resolve);
        }
      } catch (_) {
        resolve();
      }
    });
  }

  function sendMessage(msg) {
    return new Promise((resolve) => {
      try {
        if (isFirefox && typeof browser !== "undefined") {
          browser.runtime.sendMessage(msg).then(resolve, () => resolve({ ok: false }));
        } else {
          chrome.runtime.sendMessage(msg, (res) => {
            void chrome.runtime.lastError;
            resolve(res || { ok: false });
          });
        }
      } catch (_) {
        resolve({ ok: false });
      }
    });
  }

  function formatBytesShort(bytes) {
    if (!bytes || bytes <= 0) return "";
    const units = ["B", "KB", "MB", "GB"];
    let val = bytes;
    let idx = 0;
    while (val >= 1024 && idx < units.length - 1) {
      val /= 1024;
      idx++;
    }
    return `~${val >= 100 ? val.toFixed(0) : val.toFixed(1)} ${units[idx]}`;
  }

  function isKnownWatchPage() {
    return KNOWN_WATCH_PATTERNS.some((re) => re.test(location.href));
  }

  function collectAllVideos(root, out) {
    if (!root) return;
    try {
      const direct = root.querySelectorAll("video");
      for (const v of direct) out.push(v);
      // Also inspect any open shadow roots (used by modern video players).
      const all = root.querySelectorAll("*");
      for (let i = 0; i < all.length && i < 600; i++) {
        if (all[i].shadowRoot) {
          collectAllVideos(all[i].shadowRoot, out);
        }
      }
    } catch (_) {}
  }

  function findBestVisibleVideo() {
    const videos = [];
    collectAllVideos(document, videos);

    const vw = window.innerWidth || 1280;
    const vh = window.innerHeight || 720;
    let best = null;
    let bestScore = -1;

    for (const v of videos) {
      const rect = v.getBoundingClientRect();
      if (rect.width < 160 || rect.height < 100) continue;

      const visLeft = Math.max(0, rect.left);
      const visTop = Math.max(0, rect.top);
      const visRight = Math.min(vw, rect.right);
      const visBottom = Math.min(vh, rect.bottom);
      const visW = Math.max(0, visRight - visLeft);
      const visH = Math.max(0, visBottom - visTop);
      const visArea = visW * visH;
      if (visArea < 120 * 80) continue;

      // Strongly prioritize actively playing videos in the viewport.
      const isPlaying = !v.paused && !v.ended && v.readyState >= 2;
      const score = visArea + (isPlaying ? 1e9 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = v;
      }
    }
    return best;
  }

  function resolveVideoPageUrl(videoEl) {
    const href = location.href;
    if (!FACEBOOK_HOST_RE.test(hostName)) {
      return href;
    }

    // If already on a specific Facebook Watch/Reel/Video permalink, keep it.
    if (KNOWN_WATCH_PATTERNS.some((re) => re.test(href))) {
      return href;
    }

    // On Facebook Home/Profile/Group feeds, find the video's post/reel permalink
    // inside its enclosing feed card so yt-dlp downloads the exact video.
    let node = videoEl;
    for (let depth = 0; node && depth < 16; depth++) {
      try {
        const links = node.querySelectorAll ? node.querySelectorAll("a[href]") : [];
        for (const a of links) {
          const rawHref = a.getAttribute("href") || a.href || "";
          if (!rawHref) continue;
          let abs = "";
          try {
            abs = new URL(rawHref, location.origin).href;
          } catch (_) {
            continue;
          }
          if (FACEBOOK_VIDEO_LINK_RE.test(abs)) {
            return abs;
          }
        }
      } catch (_) {}
      node = node.parentElement;
    }

    return href;
  }

  function closeMenu() {
    menuOpen = false;
    if (menuEl) {
      menuEl.hidden = true;
    }
  }

  function removeOverlay() {
    closeMenu();
    if (activeHostEl && activeHostEl.parentNode) {
      activeHostEl.parentNode.removeChild(activeHostEl);
    }
    activeHostEl = null;
    activeStatus = null;
    menuEl = null;
    menuTitleEl = null;
    menuBodyEl = null;
    menuOpenAppBtn = null;
    showToastFn = null;
    trackedVideo = null;
  }

  function positionOverlay() {
    if (!activeHostEl) return;
    let left = window.innerWidth - 196;
    let top = 76;

    if (trackedVideo && document.contains(trackedVideo)) {
      const rect = trackedVideo.getBoundingClientRect();
      if (
        rect.width >= 160 &&
        rect.height >= 100 &&
        rect.bottom > 40 &&
        rect.top < window.innerHeight - 40
      ) {
        left = Math.min(window.innerWidth - 190, Math.max(8, rect.right - 182));
        top = Math.min(window.innerHeight - 44, Math.max(8, rect.top + 10));
      }
    }

    if (
      savedOffset &&
      typeof savedOffset.left === "number" &&
      typeof savedOffset.top === "number"
    ) {
      left = Math.min(window.innerWidth - 180, Math.max(8, savedOffset.left));
      top = Math.min(window.innerHeight - 40, Math.max(8, savedOffset.top));
    }

    activeHostEl.style.left = `${Math.round(left)}px`;
    activeHostEl.style.top = `${Math.round(top)}px`;
  }

  async function startQualityDownload(pageUrl, title, fmt) {
    closeMenu();
    if (activeStatus) activeStatus.textContent = "Starting...";
    const res = await sendMessage({
      type: "video_download",
      pageUrl,
      formatId: fmt.id,
      title: title || document.title || "",
    });
    if (activeStatus) activeStatus.textContent = "Download video";
    if (res && res.ok) {
      showToastFn?.({
        ok: true,
        message: `Downloading ${fmt.label || "video"}`,
        hint: "Progress window opening in NovaDrop...",
      });
    } else {
      showToastFn?.({
        ok: false,
        message: (res && res.message) || "Failed to start video download",
        hint: (res && res.hint) || "Start NovaDrop and try again.",
      });
    }
  }

  async function openInDesktopApp(pageUrl, title) {
    closeMenu();
    if (activeStatus) activeStatus.textContent = "Opening...";
    const res = await sendMessage({
      type: "video_analyze",
      pageUrl,
      title: title || document.title || "",
    });
    if (activeStatus) activeStatus.textContent = "Download video";
    if (res && res.ok) {
      showToastFn?.({
        ok: true,
        message: "Opening in NovaDrop...",
        hint: "",
      });
    } else {
      showToastFn?.({
        ok: false,
        message: (res && res.message) || "NovaDrop app is not running",
        hint: (res && res.hint) || "Start NovaDrop and click the button again.",
      });
    }
  }

  function renderFormatsMenu(pageUrl, data) {
    if (!menuBodyEl || !menuTitleEl) return;
    menuTitleEl.textContent =
      (data && data.title) || document.title || "Select video quality";
    menuBodyEl.innerHTML = "";

    const formats = Array.isArray(data?.formats) ? data.formats : [];
    if (formats.length === 0) {
      const empty = document.createElement("div");
      empty.className = "menu-state";
      empty.textContent = "No downloadable formats found for this video.";
      menuBodyEl.appendChild(empty);
      return;
    }

    for (const fmt of formats) {
      const row = document.createElement("button");
      row.type = "button";
      row.className = "fmt-item";

      const left = document.createElement("span");
      left.className = "fmt-label";
      left.textContent = fmt.label || fmt.id;

      const right = document.createElement("span");
      right.className = "fmt-meta";
      const sizeStr = formatBytesShort(fmt.sizeApprox);
      right.textContent = sizeStr || (fmt.ext ? String(fmt.ext).toUpperCase() : "");

      row.appendChild(left);
      row.appendChild(right);
      row.addEventListener("click", () => {
        void startQualityDownload(pageUrl, data.title || document.title || "", fmt);
      });
      menuBodyEl.appendChild(row);
    }
  }

  async function toggleQualityMenu() {
    if (!menuEl || !menuBodyEl || !menuTitleEl) return;
    if (menuOpen) {
      closeMenu();
      return;
    }

    const pageUrl = resolveVideoPageUrl(trackedVideo);
    menuOpen = true;
    menuEl.hidden = false;

    if (menuOpenAppBtn) {
      menuOpenAppBtn.onclick = () =>
        void openInDesktopApp(pageUrl, lastLoadedData?.title || document.title || "");
    }

    if (lastLoadedUrl === pageUrl && lastLoadedData && !loadingFormats) {
      renderFormatsMenu(pageUrl, lastLoadedData);
      return;
    }

    loadingFormats = true;
    menuTitleEl.textContent = document.title || "Reading video qualities...";
    menuBodyEl.innerHTML =
      '<div class="menu-state"><span class="spinner"></span><span>Loading video qualities...</span></div>';

    const res = await sendMessage({
      type: "video_formats",
      pageUrl,
      title: document.title || "",
    });
    loadingFormats = false;

    if (!menuOpen) return;

    if (res && res.ok && Array.isArray(res.formats)) {
      lastLoadedUrl = pageUrl;
      lastLoadedData = res;
      renderFormatsMenu(pageUrl, res);
    } else {
      menuBodyEl.innerHTML = "";
      const errBox = document.createElement("div");
      errBox.className = "menu-err";
      const msg = document.createElement("div");
      msg.className = "menu-err-msg";
      msg.textContent = (res && res.message) || "Could not load video qualities";
      errBox.appendChild(msg);
      if (res && res.hint) {
        const hint = document.createElement("div");
        hint.className = "menu-err-hint";
        hint.textContent = res.hint;
        errBox.appendChild(hint);
      }
      const retryBtn = document.createElement("button");
      retryBtn.type = "button";
      retryBtn.className = "menu-retry";
      retryBtn.textContent = "Retry";
      retryBtn.addEventListener("click", () => {
        lastLoadedUrl = "";
        lastLoadedData = null;
        menuOpen = false;
        void toggleQualityMenu();
      });
      errBox.appendChild(retryBtn);
      menuBodyEl.appendChild(errBox);
    }
  }

  function ensureOverlay() {
    if (hiddenOnSite) {
      removeOverlay();
      return;
    }

    const video = findBestVisibleVideo();
    const watchPage = isKnownWatchPage();
    if (!video && !watchPage) {
      removeOverlay();
      return;
    }

    trackedVideo = video;

    if (!activeHostEl) {
      const host = document.createElement("div");
      host.setAttribute("data-novadrop-video-host", "1");
      host.style.cssText =
        "position:fixed;z-index:2147483647;top:76px;left:16px;pointer-events:auto;";

      // Closed Shadow DOM prevents page styles from breaking or colliding with the button.
      const shadow = host.attachShadow({ mode: "closed" });
      shadow.innerHTML = `
        <style>
          :host { all: initial; }
          .root {
            position: relative;
            font-family: "Segoe UI", system-ui, -apple-system, sans-serif;
            font-size: 12px;
            color: #EEF1F6;
          }
          .wrap {
            display: inline-flex;
            align-items: center;
            gap: 2px;
            background: #14171F;
            color: #EEF1F6;
            border: 1px solid rgba(255,255,255,0.16);
            border-radius: 6px;
            box-shadow: 0 4px 12px rgba(0,0,0,0.28);
            line-height: 1;
            user-select: none;
            overflow: hidden;
          }
          .drag {
            cursor: grab;
            padding: 7px 6px;
            color: #9CA3AF;
            display: inline-flex;
            align-items: center;
          }
          .drag:active { cursor: grabbing; }
          .action {
            all: unset;
            cursor: pointer;
            display: inline-flex;
            align-items: center;
            gap: 6px;
            padding: 7px 10px 7px 4px;
            font-weight: 500;
            color: #EEF1F6;
          }
          .action:hover { background: #1D5FD6; }
          .dot {
            width: 7px;
            height: 7px;
            border-radius: 99px;
            background: #5A95F8;
            flex: none;
          }
          .caret {
            font-size: 10px;
            opacity: 0.8;
            margin-left: 2px;
          }
          .hide {
            all: unset;
            cursor: pointer;
            padding: 7px 8px;
            color: #9CA3AF;
            border-left: 1px solid rgba(255,255,255,0.1);
          }
          .hide:hover { color: #FFFFFF; background: rgba(255,255,255,0.08); }
          .menu {
            margin-top: 6px;
            width: 270px;
            background: #14171F;
            color: #EEF1F6;
            border: 1px solid rgba(255,255,255,0.16);
            border-radius: 8px;
            box-shadow: 0 10px 28px rgba(0,0,0,0.42);
            overflow: hidden;
          }
          .menu-hdr {
            padding: 9px 11px;
            font-size: 11.5px;
            font-weight: 600;
            color: #D1D5DB;
            border-bottom: 1px solid rgba(255,255,255,0.1);
            white-space: nowrap;
            overflow: hidden;
            text-overflow: ellipsis;
          }
          .menu-body {
            max-height: 240px;
            overflow-y: auto;
            padding: 4px;
          }
          .fmt-item {
            all: unset;
            box-sizing: border-box;
            width: 100%;
            cursor: pointer;
            display: flex;
            align-items: center;
            justify-content: space-between;
            gap: 8px;
            padding: 7px 9px;
            border-radius: 5px;
            font-size: 12px;
            color: #EEF1F6;
          }
          .fmt-item:hover { background: #1D5FD6; color: #FFFFFF; }
          .fmt-label {
            font-weight: 500;
            white-space: nowrap;
            overflow: hidden;
            text-overflow: ellipsis;
          }
          .fmt-meta {
            font-size: 11px;
            color: #9CA3AF;
            flex: none;
          }
          .fmt-item:hover .fmt-meta { color: rgba(255,255,255,0.85); }
          .menu-state {
            display: flex;
            align-items: center;
            gap: 8px;
            padding: 12px 10px;
            color: #9CA3AF;
            font-size: 12px;
          }
          .spinner {
            width: 13px;
            height: 13px;
            border: 2px solid rgba(255,255,255,0.2);
            border-top-color: #5A95F8;
            border-radius: 50%;
            animation: ndspin 0.8s linear infinite;
            flex: none;
          }
          @keyframes ndspin { to { transform: rotate(360deg); } }
          .menu-err {
            padding: 10px;
            font-size: 11.5px;
          }
          .menu-err-msg { color: #FCA5A5; font-weight: 600; }
          .menu-err-hint { color: #9CA3AF; margin-top: 4px; line-height: 1.35; }
          .menu-retry {
            all: unset;
            cursor: pointer;
            margin-top: 8px;
            padding: 5px 10px;
            border-radius: 5px;
            background: rgba(255,255,255,0.1);
            color: #EEF1F6;
            font-size: 11.5px;
            font-weight: 500;
            display: inline-block;
          }
          .menu-retry:hover { background: rgba(255,255,255,0.18); }
          .menu-ftr {
            border-top: 1px solid rgba(255,255,255,0.1);
            padding: 4px;
          }
          .menu-open-app {
            all: unset;
            box-sizing: border-box;
            width: 100%;
            cursor: pointer;
            display: block;
            padding: 7px 9px;
            border-radius: 5px;
            font-size: 11.5px;
            color: #93C5FD;
            font-weight: 500;
            text-align: center;
          }
          .menu-open-app:hover { background: rgba(90,149,248,0.16); }
          .toast {
            margin-top: 6px;
            max-width: 310px;
            padding: 8px 10px;
            border-radius: 6px;
            background: #14171F;
            color: #EEF1F6;
            border: 1px solid rgba(255,255,255,0.16);
            box-shadow: 0 6px 16px rgba(0,0,0,0.34);
            font-size: 12px;
            line-height: 1.35;
          }
          .toast.ok { border-color: rgba(74, 222, 128, 0.45); }
          .toast.err { border-color: rgba(248, 113, 113, 0.55); }
          .toast-msg { font-weight: 600; }
          .toast-hint { color: #9CA3AF; font-size: 11px; margin-top: 3px; }
          .toast-details {
            all: unset;
            cursor: pointer;
            color: #5A95F8;
            font-size: 11px;
            margin-top: 4px;
            display: inline-block;
            text-decoration: underline;
          }
          .toast-details:hover { color: #93C5FD; }
        </style>
        <div class="root">
          <div class="wrap" part="wrap">
            <span class="drag" title="Drag to reposition" aria-hidden="true">&#8942;</span>
            <button type="button" class="action" aria-label="Download video with NovaDrop">
              <span class="dot"></span>
              <span class="label">Download video</span>
              <span class="caret" aria-hidden="true">&#9662;</span>
            </button>
            <button type="button" class="hide" title="Hide on this site" aria-label="Hide button on this site">&times;</button>
          </div>
          <div class="menu" hidden>
            <div class="menu-hdr">Select video quality</div>
            <div class="menu-body"></div>
            <div class="menu-ftr">
              <button type="button" class="menu-open-app">Open in NovaDrop...</button>
            </div>
          </div>
          <div class="toast" hidden>
            <div class="toast-msg"></div>
            <div class="toast-hint" hidden></div>
            <button type="button" class="toast-details" hidden>Details</button>
          </div>
        </div>
      `;

      const dragHandle = shadow.querySelector(".drag");
      const actionBtn = shadow.querySelector(".action");
      const labelEl = shadow.querySelector(".label");
      const hideBtn = shadow.querySelector(".hide");
      menuEl = shadow.querySelector(".menu");
      menuTitleEl = shadow.querySelector(".menu-hdr");
      menuBodyEl = shadow.querySelector(".menu-body");
      menuOpenAppBtn = shadow.querySelector(".menu-open-app");
      const toastEl = shadow.querySelector(".toast");
      const toastMsgEl = shadow.querySelector(".toast-msg");
      const toastHintEl = shadow.querySelector(".toast-hint");
      const toastDetailsBtn = shadow.querySelector(".toast-details");
      let toastTimer = null;

      showToastFn = ({ ok, message, hint }) => {
        if (toastTimer) {
          clearTimeout(toastTimer);
          toastTimer = null;
        }
        toastEl.className = `toast ${ok ? "ok" : "err"}`;
        toastMsgEl.textContent = message;
        if (hint) {
          toastHintEl.textContent = hint;
          toastHintEl.hidden = false;
        } else {
          toastHintEl.hidden = true;
        }
        toastDetailsBtn.hidden = ok;
        toastEl.hidden = false;
        toastTimer = setTimeout(() => {
          toastEl.hidden = true;
        }, ok ? 2500 : 7000);
      };

      toastDetailsBtn.addEventListener("click", () => {
        void sendMessage({ type: "open_debug_page" });
      });

      actionBtn.addEventListener("click", (e) => {
        e.stopPropagation();
        void toggleQualityMenu();
      });

      hideBtn.addEventListener("click", async (e) => {
        e.stopPropagation();
        hiddenOnSite = true;
        removeOverlay();
        const data = await storageGet(HIDDEN_SITES_KEY);
        const list = Array.isArray(data[HIDDEN_SITES_KEY])
          ? data[HIDDEN_SITES_KEY]
          : [];
        if (!list.includes(hostName)) {
          list.push(hostName);
          await storageSet({ [HIDDEN_SITES_KEY]: list });
        }
      });

      // Draggable repositioning persisted per hostname.
      let dragging = false;
      let startX = 0;
      let startY = 0;
      let origLeft = 0;
      let origTop = 0;

      dragHandle.addEventListener("pointerdown", (e) => {
        dragging = true;
        startX = e.clientX;
        startY = e.clientY;
        const rect = host.getBoundingClientRect();
        origLeft = rect.left;
        origTop = rect.top;
        dragHandle.setPointerCapture(e.pointerId);
        e.preventDefault();
      });

      dragHandle.addEventListener("pointermove", (e) => {
        if (!dragging) return;
        const nextLeft = Math.min(
          window.innerWidth - 180,
          Math.max(8, origLeft + (e.clientX - startX)),
        );
        const nextTop = Math.min(
          window.innerHeight - 40,
          Math.max(8, origTop + (e.clientY - startY)),
        );
        host.style.left = `${Math.round(nextLeft)}px`;
        host.style.top = `${Math.round(nextTop)}px`;
        savedOffset = { left: Math.round(nextLeft), top: Math.round(nextTop) };
      });

      dragHandle.addEventListener("pointerup", async (e) => {
        if (!dragging) return;
        dragging = false;
        try {
          dragHandle.releasePointerCapture(e.pointerId);
        } catch (_) {}
        if (savedOffset) {
          const data = await storageGet(POS_STORAGE_KEY);
          const map =
            data[POS_STORAGE_KEY] && typeof data[POS_STORAGE_KEY] === "object"
              ? data[POS_STORAGE_KEY]
              : {};
          map[hostName] = savedOffset;
          await storageSet({ [POS_STORAGE_KEY]: map });
        }
      });

      document.documentElement.appendChild(host);
      activeHostEl = host;
      activeStatus = labelEl;
    }

    positionOverlay();
  }

  function scheduleScan() {
    if (scanTimer) return;
    scanTimer = setTimeout(() => {
      scanTimer = null;
      if (location.href !== lastUrl) {
        lastUrl = location.href;
        lastLoadedUrl = "";
        lastLoadedData = null;
        closeMenu();
        if (activeStatus) activeStatus.textContent = "Download video";
      }
      ensureOverlay();
    }, 250);
  }

  function handleScroll() {
    positionOverlay();
    if (scrollScanTimer) return;
    scrollScanTimer = setTimeout(() => {
      scrollScanTimer = null;
      ensureOverlay();
    }, 180);
  }

  async function init() {
    const data = await storageGet([POS_STORAGE_KEY, HIDDEN_SITES_KEY]);
    const hiddenList = Array.isArray(data[HIDDEN_SITES_KEY])
      ? data[HIDDEN_SITES_KEY]
      : [];
    hiddenOnSite = hiddenList.includes(hostName);

    const posMap = data[POS_STORAGE_KEY];
    if (posMap && typeof posMap === "object" && posMap[hostName]) {
      savedOffset = posMap[hostName];
    }

    // Listen for hidden-site changes from popup/options.
    api?.storage?.onChanged?.addListener((changes, area) => {
      if (area !== "local" || !changes[HIDDEN_SITES_KEY]) return;
      const list = Array.isArray(changes[HIDDEN_SITES_KEY].newValue)
        ? changes[HIDDEN_SITES_KEY].newValue
        : [];
      hiddenOnSite = list.includes(hostName);
      scheduleScan();
    });

    // Close quality dropdown on outside click or Escape.
    document.addEventListener("click", (e) => {
      if (!menuOpen) return;
      if (activeHostEl && e.target !== activeHostEl) {
        closeMenu();
      }
    });
    document.addEventListener("keydown", (e) => {
      if (menuOpen && e.key === "Escape") {
        closeMenu();
      }
    });

    // Snap overlay immediately onto any newly playing video (Facebook Feed / Reels).
    document.addEventListener(
      "play",
      (e) => {
        if (e.target && e.target.tagName === "VIDEO") {
          scheduleScan();
        }
      },
      true,
    );

    // SPA navigation detection: wrap history methods + popstate + MutationObserver.
    for (const fnName of ["pushState", "replaceState"]) {
      const orig = history[fnName];
      if (typeof orig === "function") {
        history[fnName] = function (...args) {
          const ret = orig.apply(this, args);
          scheduleScan();
          return ret;
        };
      }
    }
    window.addEventListener("popstate", scheduleScan);
    window.addEventListener("resize", handleScroll, { passive: true });
    window.addEventListener("scroll", handleScroll, { passive: true });

    const observer = new MutationObserver(scheduleScan);
    observer.observe(document.documentElement, {
      childList: true,
      subtree: true,
    });

    ensureOverlay();
  }

  void init();
})();

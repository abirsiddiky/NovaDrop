/**
 * Tracks Alt modifier key presses and Alt+clicks on web pages so holding Alt
 * while clicking a download link lets the browser handle the download normally.
 */
(() => {
  const runtime = (typeof browser !== "undefined" ? browser : chrome)?.runtime;
  if (!runtime || typeof runtime.sendMessage !== "function") return;

  let lastReported = false;

  function report(altKey) {
    if (altKey === lastReported) return;
    lastReported = altKey;
    try {
      const p = runtime.sendMessage({ type: "alt_state", altKey });
      if (p && typeof p.catch === "function") p.catch(() => {});
    } catch (_) {}
  }

  window.addEventListener("keydown", (e) => {
    if (e.key === "Alt" || e.altKey) report(true);
  }, true);

  window.addEventListener("keyup", (e) => {
    if (e.key === "Alt" || !e.altKey) report(false);
  }, true);

  window.addEventListener("mousedown", (e) => {
    report(Boolean(e.altKey));
  }, true);

  window.addEventListener("blur", () => report(false));
})();

import { ext } from "./api_shim.js";

const PICKER_LINKS_KEY = "novadrop_picker_links";

const filterInput = document.getElementById("filterInput");
const selectAllBtn = document.getElementById("selectAllBtn");
const clearAllBtn = document.getElementById("clearAllBtn");
const listEl = document.getElementById("list");
const countLabel = document.getElementById("countLabel");
const resultMsg = document.getElementById("resultMsg");
const queueBtn = document.getElementById("queueBtn");
const startBtn = document.getElementById("startBtn");

let allLinks = [];
const selectedUrls = new Set();

function visibleLinks() {
  const q = filterInput.value.trim().toLowerCase();
  if (!q) return allLinks;
  return allLinks.filter(
    (item) =>
      item.url.toLowerCase().includes(q) ||
      (item.fileName || "").toLowerCase().includes(q) ||
      (item.label || "").toLowerCase().includes(q),
  );
}

function render() {
  const vis = visibleLinks();
  countLabel.textContent = `${selectedUrls.size} selected / ${vis.length} shown (${allLinks.length} total)`;
  listEl.innerHTML = "";

  if (vis.length === 0) {
    const empty = document.createElement("div");
    empty.className = "row";
    empty.textContent = "No matching links found.";
    listEl.appendChild(empty);
    return;
  }

  for (const item of vis) {
    const row = document.createElement("label");
    row.className = "row";

    const cb = document.createElement("input");
    cb.type = "checkbox";
    cb.checked = selectedUrls.has(item.url);
    cb.addEventListener("change", () => {
      if (cb.checked) selectedUrls.add(item.url);
      else selectedUrls.delete(item.url);
      countLabel.textContent = `${selectedUrls.size} selected / ${vis.length} shown (${allLinks.length} total)`;
    });

    const meta = document.createElement("div");
    meta.className = "meta";

    const name = document.createElement("div");
    name.className = "name";
    name.textContent = item.fileName || item.label || item.url;

    const urlEl = document.createElement("div");
    urlEl.className = "url";
    urlEl.textContent = item.url;

    meta.appendChild(name);
    meta.appendChild(urlEl);
    row.appendChild(cb);
    row.appendChild(meta);
    listEl.appendChild(row);
  }
}

async function submitSelected(startNow) {
  const chosen = allLinks.filter((l) => selectedUrls.has(l.url));
  if (chosen.length === 0) {
    resultMsg.textContent = "Select at least one link first.";
    return;
  }
  resultMsg.textContent = `Sending ${chosen.length} links to NovaDrop...`;
  const res = await ext.runtime.sendMessage({
    type: "add_links",
    links: chosen,
    startNow,
  });
  if (res && res.ok) {
    resultMsg.textContent = `Sent: ${res.added || 0} added, ${res.duplicates || 0} duplicates, ${res.errors || 0} errors.`;
  } else {
    resultMsg.textContent = `Failed: ${res?.error || "NovaDrop daemon unreachable"}`;
  }
}

filterInput.addEventListener("input", render);
selectAllBtn.addEventListener("click", () => {
  for (const item of visibleLinks()) selectedUrls.add(item.url);
  render();
});
clearAllBtn.addEventListener("click", () => {
  for (const item of visibleLinks()) selectedUrls.delete(item.url);
  render();
});
queueBtn.addEventListener("click", () => void submitSelected(false));
startBtn.addEventListener("click", () => void submitSelected(true));

async function init() {
  const data = await ext.storage.localGet(PICKER_LINKS_KEY);
  allLinks = Array.isArray(data?.[PICKER_LINKS_KEY]) ? data[PICKER_LINKS_KEY] : [];
  for (const item of allLinks) selectedUrls.add(item.url);
  render();
}

void init();

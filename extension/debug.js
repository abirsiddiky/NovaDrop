import { ext } from "./api_shim.js";

const DEBUG_LOG_KEY = "novadrop_debug_log";
const statusEl = document.getElementById("status-line");
const bodyEl = document.getElementById("log-body");
const emptyEl = document.getElementById("empty-note");
const btnTest = document.getElementById("btn-test");
const btnClear = document.getElementById("btn-clear");

async function renderLog() {
  const data = await ext.storage.localGet(DEBUG_LOG_KEY).catch(() => ({}));
  const entries = Array.isArray(data?.[DEBUG_LOG_KEY]) ? data[DEBUG_LOG_KEY] : [];
  bodyEl.innerHTML = "";
  if (entries.length === 0) {
    emptyEl.hidden = false;
    return;
  }
  emptyEl.hidden = true;
  for (const item of entries) {
    const tr = document.createElement("tr");
    const cells = [
      new Date(item.ts || Date.now()).toLocaleString(),
      String(item.action || ""),
      item.ok ? "OK" : String(item.kind || "ERROR"),
      String(item.message || ""),
      String(item.rawError || item.pageUrl || ""),
    ];
    cells.forEach((val, idx) => {
      const td = document.createElement("td");
      if (idx === 2) {
        td.className = item.ok ? "ok" : "err";
        td.textContent = val;
      } else if (idx === 4) {
        const code = document.createElement("code");
        code.textContent = val;
        td.appendChild(code);
      } else {
        td.textContent = val;
      }
      tr.appendChild(td);
    });
    bodyEl.appendChild(tr);
  }
}

async function testConnection() {
  statusEl.textContent = "Testing native host connection...";
  try {
    const reply = await ext.runtime.sendMessage({ type: "get_status" });
    if (reply && reply.daemonConnected) {
      statusEl.textContent = `Connected to NovaDrop daemon ${reply.daemonVersion || ""} (extension v${ext.runtime.getManifest()?.version || "0.4.0"})`;
    } else {
      statusEl.textContent = `Not connected: ${reply?.error || "NovaDrop daemon is not running or native host is missing."}`;
    }
  } catch (err) {
    statusEl.textContent = `Connection check failed: ${err?.message || String(err)}`;
  }
}

btnTest.addEventListener("click", async () => {
  await testConnection();
  await renderLog();
});

btnClear.addEventListener("click", async () => {
  await ext.storage.localSet({ [DEBUG_LOG_KEY]: [] });
  await renderLog();
});

void testConnection();
void renderLog();

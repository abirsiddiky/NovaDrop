import { ext } from "./api_shim.js";

const statusDot = document.getElementById("statusDot");
const statusText = document.getElementById("statusText");
const enabledToggle = document.getElementById("enabledToggle");
const captureAllToggle = document.getElementById("captureAllToggle");
const optionsBtn = document.getElementById("optionsBtn");
const syncBtn = document.getElementById("syncBtn");

async function refresh() {
  statusText.textContent = "Checking...";
  statusDot.className = "dot";

  const res = await ext.runtime.sendMessage({ type: "get_status" });
  if (res && res.connected) {
    statusDot.className = "dot ok";
    statusText.textContent = res.version ? `Connected (${res.version})` : "Connected";
  } else {
    statusDot.className = "dot err";
    statusText.textContent = "Not connected";
  }

  if (res && res.settings) {
    enabledToggle.checked = res.settings.enabled !== false;
    captureAllToggle.checked = res.settings.captureAll === true;
  }
}

enabledToggle.addEventListener("change", async () => {
  await ext.runtime.sendMessage({
    type: "update_settings",
    settings: { enabled: enabledToggle.checked },
  });
});

captureAllToggle.addEventListener("change", async () => {
  await ext.runtime.sendMessage({
    type: "update_settings",
    settings: { captureAll: captureAllToggle.checked },
  });
});

optionsBtn.addEventListener("click", () => {
  void ext.runtime.openOptionsPage();
});

syncBtn.addEventListener("click", () => {
  void refresh();
});

void refresh();

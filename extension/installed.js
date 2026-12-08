import { ext } from "./api_shim.js";

const statusBox = document.getElementById("statusBox");
const statusText = document.getElementById("statusText");
const offlineHelp = document.getElementById("offlineHelp");
const connectedHelp = document.getElementById("connectedHelp");
const checkBtn = document.getElementById("checkBtn");

async function checkConnection() {
  statusBox.className = "status-box";
  statusText.textContent = "Checking NovaDrop daemon...";
  offlineHelp.classList.add("hidden");
  connectedHelp.classList.add("hidden");
  checkBtn.disabled = true;

  try {
    const res = await ext.runtime.sendMessage({ type: "get_status" });
    if (res && res.connected) {
      statusBox.className = "status-box ok";
      statusText.textContent = res.version
        ? `Connected to NovaDrop (${res.version})`
        : "Connected to NovaDrop";
      connectedHelp.classList.remove("hidden");
    } else {
      statusBox.className = "status-box offline";
      statusText.textContent = "NovaDrop is not running or not reachable";
      offlineHelp.classList.remove("hidden");
    }
  } catch (_) {
    statusBox.className = "status-box offline";
    statusText.textContent = "NovaDrop is not running or not reachable";
    offlineHelp.classList.remove("hidden");
  } finally {
    checkBtn.disabled = false;
  }
}

checkBtn.addEventListener("click", () => {
  void checkConnection();
});

void checkConnection();

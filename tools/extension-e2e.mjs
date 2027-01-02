/**
 * End-to-end browser capture verification using puppeteer-core.
 *
 * Launches Chrome in headless=new mode with the NovaDrop MV3 extension loaded,
 * serves a test HTML page pointing to labserver (/file/2), clicks the download
 * link, and verifies that novadropd received the captured download via
 * GET /api/v1/downloads (with askBeforeStart disabled or WS capture listener).
 *
 * See docs/dev-browser-test.md for setup and environment variables.
 */

import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const extensionDir = path.join(repoRoot, "extension");

function resolveChromeExecutable() {
  if (process.env.CHROME_PATH && fs.existsSync(process.env.CHROME_PATH)) {
    return process.env.CHROME_PATH;
  }
  const candidates = [
    "C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe",
    "C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe",
    path.join(process.env.LOCALAPPDATA || "", "Google\\Chrome\\Application\\chrome.exe"),
    "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe",
    "C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe",
    "/usr/bin/google-chrome",
    "/usr/bin/chromium",
  ];
  for (const p of candidates) {
    if (p && fs.existsSync(p)) return p;
  }
  throw new Error("Chrome/Edge executable not found. Set CHROME_PATH environment variable.");
}

function resolveDaemonInfoPath() {
  if (process.env.NOVADROP_DATA_DIR) {
    return path.join(process.env.NOVADROP_DATA_DIR, "daemon.json");
  }
  if (process.platform === "win32" && process.env.APPDATA) {
    return path.join(process.env.APPDATA, "NovaDrop", "daemon.json");
  }
  if (process.platform === "linux") {
    const xdgRuntime = (process.env.XDG_RUNTIME_DIR || "").trim();
    if (xdgRuntime && path.isAbsolute(xdgRuntime)) {
      return path.join(xdgRuntime, "novadrop", "daemon.json");
    }
    const uid = typeof process.getuid === "function" ? process.getuid() : 1000;
    return path.join("/tmp", `novadrop-${uid}`, "daemon.json");
  }
  return path.join(os.homedir(), ".config", "NovaDrop", "daemon.json");
}

async function waitForDaemon(infoPath, timeoutMs = 8000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const raw = fs.readFileSync(infoPath, "utf8");
      const info = JSON.parse(raw);
      const resp = await fetch(`http://127.0.0.1:${info.port}/api/v1/health`, {
        headers: { "X-Auth-Token": info.token },
      });
      if (resp.ok) return info;
    } catch (_) {}
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error(`Timed out waiting for novadropd (${infoPath})`);
}

async function main() {
  let puppeteer;
  try {
    puppeteer = await import("puppeteer-core");
  } catch (err) {
    console.error("puppeteer-core is required. Install it with: npm install puppeteer-core");
    console.error("See docs/dev-browser-test.md for full instructions.");
    process.exit(1);
  }

  const chromePath = resolveChromeExecutable();
  const infoPath = resolveDaemonInfoPath();

  // Start labserver on an ephemeral port.
  const labPort = 18765;
  const labProc = spawn("go", ["run", "./cmd/labserver", "--port", String(labPort)], {
    cwd: repoRoot,
    stdio: "pipe",
  });

  // Serve a local HTML page with a link pointing to labserver's deterministic 2 MB file.
  const pageServer = http.createServer((req, res) => {
    if (req.url === "/test-2mb.zip") {
      res.writeHead(302, { Location: `http://127.0.0.1:${labPort}/file/2` });
      res.end();
      return;
    }
    res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
    res.end(`<!doctype html>
<html><body>
  <a id="dl-link" href="/test-2mb.zip" download="test-2mb.zip">Download 2 MB test file</a>
</body></html>`);
  });

  let browser;
  try {
    await new Promise((resolve) => pageServer.listen(0, "127.0.0.1", resolve));
    const pagePort = pageServer.address().port;

    // Wait briefly for labserver to listen.
    const labDeadline = Date.now() + 8000;
    while (Date.now() < labDeadline) {
      try {
        const r = await fetch(`http://127.0.0.1:${labPort}/file/1`, { method: "HEAD" });
        if (r.ok) break;
      } catch (_) {}
      await new Promise((r) => setTimeout(r, 200));
    }

    const daemon = await waitForDaemon(infoPath);
    console.log(`Connected to novadropd on port ${daemon.port}`);

    // Subscribe to daemon WebSocket so capture_request events are immediately confirmed
    // and can also trigger POST /api/v1/downloads if no Flutter UI is open.
    const ws = new WebSocket(
      `ws://127.0.0.1:${daemon.port}/api/v1/events?token=${encodeURIComponent(daemon.token)}`,
    );
    let capturedEvent = null;
    ws.addEventListener("message", async (ev) => {
      try {
        const msg = JSON.parse(String(ev.data));
        if (msg.type === "capture_request") {
          capturedEvent = msg.data;
          // Auto-confirm into POST /api/v1/downloads so GET /downloads reflects it.
          await fetch(`http://127.0.0.1:${daemon.port}/api/v1/downloads`, {
            method: "POST",
            headers: {
              "X-Auth-Token": daemon.token,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              url: msg.data.url,
              fileName: msg.data.fileName || "test-2mb.zip",
              startNow: false,
            }),
          });
        }
      } catch (_) {}
    });

    browser = await puppeteer.launch({
      executablePath: chromePath,
      headless: "new",
      args: [
        `--disable-extensions-except=${extensionDir}`,
        `--load-extension=${extensionDir}`,
        "--no-sandbox",
      ],
    });

    const page = await browser.newPage();
    await page.goto(`http://127.0.0.1:${pagePort}/`, { waitUntil: "networkidle0" });
    await page.click("#dl-link");

    // Poll GET /api/v1/downloads until the captured file appears.
    const pollDeadline = Date.now() + 15_000;
    let found = null;
    while (Date.now() < pollDeadline) {
      const resp = await fetch(`http://127.0.0.1:${daemon.port}/api/v1/downloads`, {
        headers: { "X-Auth-Token": daemon.token },
      });
      const list = await resp.json();
      found = list.find(
        (d) =>
          String(d.url || "").includes(`/file/2`) ||
          String(d.finalUrl || "").includes(`/file/2`) ||
          String(d.fileName || "").includes("test-2mb.zip"),
      );
      if (found) break;
      await new Promise((r) => setTimeout(r, 300));
    }

    ws.close();
    if (!found) {
      throw new Error(
        `Capture was not received by novadropd (wsEvent=${JSON.stringify(capturedEvent)}). ` +
          `Ensure tools/register-host.ps1 was run first.`,
      );
    }

    console.log(`E2E PASS: Daemon received captured download id=${found.id} file=${found.fileName}`);
  } finally {
    if (browser) await browser.close();
    pageServer.close();
    labProc.kill();
  }
}

main().catch((err) => {
  console.error("E2E FAIL:", err.message || err);
  process.exit(1);
});

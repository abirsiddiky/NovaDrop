# NovaDrop Architecture

NovaDrop separates background transfer management from user interfaces and browser integration into distinct processes communicating over a token-authenticated localhost API.

## Process Topology

```mermaid
flowchart LR
    EXT["Browser Extension (MV3 JS)\nChrome / Edge / Brave / Firefox"]
    NM["nmhost\n(Native Messaging Bridge)"]
    UI["novadrop_ui\n(Flutter Windows Desktop App)"]
    CLI["novadrop (CLI)\n& novadrop-mcp (MCP Server)"]
    DAEMON["novadropd\n(Go Background Daemon)"]
    DB[("SQLite WAL\nnovadrop.db")]
    TOOLS["External Video Tools\ntools/yt-dlp + ffmpeg"]
    DISK[("Download Folders\n& .part/.novadrop")]

    EXT <-->|"Native Messaging\n(4-byte LE + JSON stdin/stdout)"| NM
    NM <-->|"HTTP REST (127.0.0.1)\nX-Auth-Token"| DAEMON
    UI <-->|"HTTP REST + WebSocket\n/api/v1 & /api/v1/events"| DAEMON
    CLI <-->|"HTTP REST (127.0.0.1)\nX-Auth-Token"| DAEMON
    DAEMON <--> DB
    DAEMON --> TOOLS
    DAEMON --> DISK
```

## The Four Core Processes (Plus Automation Clients)

1. **`novadropd` (Go daemon — `cmd/novadropd`):**
   - Owns the multi-segment HTTP download engine (`internal/engine`), BitTorrent client (`internal/torrentsvc`), external video runner (`internal/video`), queue scheduler (`internal/manager`), and SQLite persistence (`internal/store` via pure-Go `modernc.org/sqlite` in WAL mode with a single writer connection).
   - Binds exclusively to `127.0.0.1` on an ephemeral OS-assigned port (`:0`) and writes `daemon.json` (`port`, `token`, `pid`) to `%APPDATA%\NovaDrop` (or `.\data` in portable mode when `portable.flag` sits beside the executable).
   - Enforces single-instance locking (`novadropd.lock`) and rotating logs (`logs/novadropd.log`, 10 files × 5 MB).

2. **`novadrop_ui` (Flutter Windows app — `app/`):**
   - Pure UI client built with Material 3 and Riverpod. Reads `daemon.json` (starting `novadropd.exe` automatically if needed), fetches state over REST, and subscribes to live events over `/api/v1/events`.
   - Enforces a single UI instance in `app/windows/runner/main.cpp` via a named Win32 mutex (`Local\NovaDrop_UI_SingleInstance`) and a registered `NovaDrop_UI_BringToFront` message so relaunching restores the existing window even when minimized to the system tray.

3. **`nmhost` (Native Messaging bridge — `cmd/nmhost`):**
   - Spawned by Chromium-based browsers and Firefox via standard Native Messaging (4-byte little-endian length prefix + UTF-8 JSON, capped at 1 MiB).
   - Forwards `ping`, `capture`, `video_analyze`, and `add_links` messages to `novadropd`. Attempts to start `novadropd.exe` once (waiting up to 3 seconds); if still unreachable, returns `{"ok":false,"error":"daemon_unreachable"}` so the browser extension cleanly hands the download back to the browser.
   - Manages browser host registration via `--register` and `--unregister`.

4. **`extension/` (Manifest V3 browser extension):**
   - Plain JavaScript (no bundler or framework) with a small `api_shim.js` bridging `chrome.*` and `browser.*`.
   - Intercepts qualifying downloads (respecting extension list, minimum size, excluded hosts, and Alt-key bypass), detects streaming media URLs for the popup/floating button, and provides a batch link-picker page (`picker.html`).

5. **CLI & MCP Clients (`cmd/novadrop`, `cmd/novadrop-mcp`):**
   - Both discover the running daemon through `daemon.json` and call the same `/api/v1` endpoints.

## Local API Contract (`/api/v1`)

All routes require `X-Auth-Token: <token>` (or `?token=<token>` for WebSocket upgrades). Requests carrying a web `Origin` header are rejected (`403`) unless the origin starts with `chrome-extension://` or `moz-extension://`.

| Area | Routes |
| :--- | :--- |
| Health & Probe | `GET /api/v1/health`, `POST /api/v1/probe` |
| Downloads | `GET /api/v1/downloads`, `POST /api/v1/downloads`, `GET /api/v1/downloads/{id}`, `PUT /api/v1/downloads/{id}`, `DELETE /api/v1/downloads/{id}` |
| Transfer Control | `POST /api/v1/downloads/{id}/pause`, `POST /api/v1/downloads/{id}/resume`, `POST /api/v1/downloads/{id}/cancel`, `POST /api/v1/downloads/stop-all`, `POST /api/v1/downloads/resume-all` |
| Queues & Scheduler | `GET /api/v1/queues`, `POST /api/v1/queues`, `PUT /api/v1/queues/{id}`, `DELETE /api/v1/queues/{id}`, `POST /api/v1/queues/{id}/start`, `POST /api/v1/queues/{id}/stop`, `POST /api/v1/queues/{id}/cancel-finish-action` |
| Settings & Capture | `GET /api/v1/settings`, `PUT /api/v1/settings`, `POST /api/v1/capture` |
| Video & Tools | `GET /api/v1/tools/status`, `POST /api/v1/tools/install`, `POST /api/v1/video/analyze`, `POST /api/v1/video/download` |
| BitTorrent | `POST /api/v1/torrents`, `POST /api/v1/torrents/{id}/start`, `GET /api/v1/torrents/{id}/details` |
| Events & Shutdown | `GET /api/v1/events` (WebSocket), `POST /shutdown` (and `POST /api/v1/shutdown`) |

## Storage & Crash Recovery

- **Metadata database:** `novadrop.db` (SQLite WAL) stores `downloads`, `queues`, `settings`, and `host_limits`.
- **In-flight downloads:** Written to `<filename>.part` alongside an atomically replaced `<filename>.novadrop` JSON sidecar (temp file + fsync + rename) storing segment offsets, `ETag`, `Last-Modified`, and `finalUrl`. On resume after a crash, NovaDrop validates `If-Range` / `ETag` before reusing bytes, and falls back cleanly to a fresh download if the remote file changed.

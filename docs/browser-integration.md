# Browser Integration

NovaDrop integrates with **Chrome**, **Edge**, **Brave**, and **Firefox** using a plain-JavaScript Manifest V3 extension (`extension/`) paired with a native messaging host (`nmhost.exe`).

## How It Works

1. When you click a qualifying download link in the browser, `extension/background.js` evaluates NovaDrop's capture rules (`extension/capture_rules.js`):
   - **Alt-key bypass:** Holding `Alt` while clicking skips capture and lets the browser download normally.
   - **Excluded hosts & extensions:** Hosts listed in Options -> File types and non-matching extensions are passed straight to the browser.
   - **Minimum size threshold:** Files smaller than the configured KB threshold stay in the browser.
2. For qualifying downloads, the extension pauses/cancels the browser download, extracts the URL, suggested file name, MIME type, referrer, and site cookies (for authenticated downloads), and sends a `capture` message to `nmhost.exe` over Native Messaging.
3. `nmhost.exe` forwards the request to `novadropd` (`/api/v1/capture`). If `novadropd` is not running yet, `nmhost.exe` attempts to launch it once (waiting up to 3 seconds).
4. **Automatic Give-Back:** If `novadropd` is still unreachable (e.g., NovaDrop is closed or uninstalled), `nmhost.exe` replies `{"ok":false,"error":"daemon_unreachable"}`. The extension records the URL in a short bypass map and restarts the download inside the browser so you never lose a download.

## Registering the Native Messaging Host

The Windows installer registers `nmhost.exe` automatically when **Register browser integration** is checked. To register or unregister manually (for example, in portable mode):

```powershell
# Register for Chrome, Edge, Brave, and Firefox (per-user HKCU registry keys)
.\nmhost.exe --register

# Remove host manifests and registry keys
.\nmhost.exe --unregister
```

## Loading the Extension (Developer / Unpacked Mode)

### Chrome, Edge, or Brave

1. Open `chrome://extensions` (or `edge://extensions` / `brave://extensions`).
2. Enable **Developer mode**.
3. Click **Load unpacked** and select the `extension\` folder inside your NovaDrop installation.
4. Because `extension/manifest.json` includes a pinned RSA public `"key"`, Chromium always assigns the deterministic extension ID `eebbegjifheedangafebkkcjfgfejmbc`, which matches the manifest written by `nmhost.exe --register`.

### Firefox

1. Open `about:debugging#/runtime/this-firefox`.
2. Click **Load Temporary Add-on...** and choose `extension/manifest.json`.
3. Firefox uses the add-on ID `novadrop@novadrop.local` from `browser_specific_settings.gecko.id`, which matches the Firefox host manifest registered by `nmhost.exe --register`.

## Extra Browser Features

- **Context menus:** Right-click any link for **Download with NovaDrop**, or right-click a page for **Download all links with NovaDrop** (opens the batch link picker `picker.html` with extension filters and substring search).
- **Video detection:** Detects playable `<video>` sources and HLS/DASH media requests, showing a **Download video** action in the toolbar popup and floating page badge that hands the page URL to NovaDrop's video analyzer.
- **Extension popup:** Displays live daemon connection status, a quick capture toggle, and detected videos on the active tab.

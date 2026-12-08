# Browser Integration & End-to-End Testing

NovaDrop integrates with Chrome, Edge, Brave, and Firefox using a Manifest V3
extension (`extension/`) and a Go native messaging host (`cmd/nmhost`).

## Fixed Extension Identifiers

- **Chromium (Chrome / Edge / Brave):** `eebbegjifheedangafebkkcjfgfejmbc`
  (computed deterministically from the RSA-2048 `"key"` field in `extension/manifest.json`)
- **Firefox:** `novadrop@novadrop.local`
- **Native Messaging Host Name:** `com.novadrop.host`

To rotate the extension key pair and compute a new ID:

```powershell
.\tools\gen-extension-key.ps1
```

## 1. Register the Native Messaging Host

Build and register `nmhost.exe` for Chrome, Edge, Brave, and Firefox (HKCU registry
entries plus JSON host manifests in `%APPDATA%\NovaDrop\nmhost\`):

```powershell
.\tools\register-host.ps1
```

To unregister later:

```powershell
.\tools\register-host.ps1 -Unregister
```

## 2. Load the Unpacked Extension

### Chrome, Edge, and Brave

1. Open `chrome://extensions` (or `edge://extensions` / `brave://extensions`).
2. Enable **Developer mode** in the top-right corner.
3. Click **Load unpacked**.
4. Select the repository's `extension/` folder.
5. Verify the loaded extension ID matches `eebbegjifheedangafebkkcjfgfejmbc`.

### Firefox

1. Open `about:debugging#/runtime/this-firefox`.
2. Click **Load Temporary Add-on...**.
3. Select `extension/manifest.json`.

## 3. Run Unit Tests (Plain Node, No Dependencies)

```powershell
node .\tools\extension-unit.test.mjs
```

## 4. Run the Puppeteer End-to-End Capture Test

Prerequisites:

1. Register the native messaging host (`.\tools\register-host.ps1`).
2. Start the daemon without UI auto-launch:
   ```powershell
   go run .\cmd\novadropd --no-ui-launch
   ```
3. Install `puppeteer-core` in a scratch/tooling directory or repo node_modules:
   ```powershell
   npm install puppeteer-core
   ```
4. Run the E2E script (optionally set `CHROME_PATH` if Chrome is in a custom folder):
   ```powershell
   node .\tools\extension-e2e.mjs
   ```

The script launches Chrome (`headless: "new"`) with `--load-extension=extension`,
serves a local test page linked to `labserver`'s `/file/2`, clicks the link,
and verifies via `GET /api/v1/downloads` that `novadropd` received the capture.

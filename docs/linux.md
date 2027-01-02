# NovaDrop on Linux

NovaDrop runs natively on Linux (`x86_64`) with a pure-Go background daemon (`novadropd`), CLI (`novadrop`), native messaging host (`nmhost`), MCP server (`novadrop-mcp`), and Material 3 Flutter GTK desktop interface (`novadrop_ui`).

## Installation

### Debian / Ubuntu (`.deb`)

```bash
sudo apt install ./novadrop_<version>_amd64.deb
```

- Installs binaries and Flutter runtime into `/opt/novadrop`
- Links `/usr/bin/novadrop` and `/usr/bin/novadrop-ui`
- Installs desktop launcher, hicolor icons, AppStream metainfo, and system-wide native messaging manifests for Chrome, Chromium, and Firefox
- Recommends `ffmpeg` (optional; NovaDrop can also install `yt-dlp`, `ffmpeg`, and `deno` per-user from the Download Video dialog)

### Portable / User Archive (`.tar.gz`)

```bash
tar -xzf novadrop-<version>-linux-amd64.tar.gz
cd novadrop-<version>-linux-amd64
./install.sh
```

- Installs per-user into `~/.local/opt/novadrop` with symlinks in `~/.local/bin/novadrop` and `~/.local/bin/novadrop-ui`
- Installs desktop entry and icons under `~/.local/share/`
- Registers per-user browser native messaging manifests via `nmhost --register`
- Uninstall with `./uninstall.sh` (or `./uninstall.sh --purge`)

### AppImage

```bash
chmod +x NovaDrop-<version>-x86_64.AppImage
./NovaDrop-<version>-x86_64.AppImage
```

- Sets `NOVADROP_APPIMAGE=1` via `AppRun`
- Because an AppImage FUSE mount disappears when the UI exits, NovaDrop copies `novadropd`, `nmhost`, `novadrop`, and `novadrop-mcp` into `~/.local/share/NovaDrop/bin/<version>/` on first run (and after updates), starts the background daemon from that persistent copy, and registers `nmhost` against it
- Offers to add a desktop menu entry on first launch

## XDG Directories & Portable Mode

Inspect your active paths at any time with `novadrop paths` (or `novadropd --print-paths` for JSON):

| Purpose | Default Linux Path | Environment Override |
| :--- | :--- | :--- |
| Config | `~/.config/NovaDrop` | `$XDG_CONFIG_HOME/NovaDrop` |
| Persistent Data (`novadrop.db`, `tools/`, `torrent-meta/`, `bin/`) | `~/.local/share/NovaDrop` | `$XDG_DATA_HOME/NovaDrop` |
| Logs (`novadropd.log`, `nmhost.log`, `timeline.log`) | `~/.local/state/NovaDrop/logs` | `$XDG_STATE_HOME/NovaDrop/logs` |
| Runtime (`daemon.json` `0600`, `novadropd.lock`, UI socket) | `$XDG_RUNTIME_DIR/novadrop` (`0700`) | Fallback: `/tmp/novadrop-<uid>` (`0700`, owner-verified) |
| Downloads | `XDG_DOWNLOAD_DIR/NovaDrop/<Category>` | From `~/.config/user-dirs.dirs`, `xdg-user-dir DOWNLOAD`, or `~/Downloads` |

Placing an empty `portable.flag` file beside the executable keeps all config, data, logs, runtime files, and downloads inside `./data`.

## System Tray & GNOME AppIndicator

NovaDrop uses the freedesktop StatusNotifierItem / AppIndicator protocol (`libayatana-appindicator3`) with light and dark PNG tray icons.

- **GNOME Shell** does not ship a built-in tray host by default. To enable the tray icon and minimize-to-tray on GNOME, install and enable the **AppIndicator and KStatusNotifierItem Support** extension:
  ```bash
  sudo apt install gnome-shell-extension-appindicator
  gnome-extensions enable ubuntu-appindicators@ubuntu.com
  ```
- When no tray host (`org.kde.StatusNotifierWatcher`) is active, NovaDrop continues to work normally: closing the window exits cleanly instead of hiding into an unreachable tray, and a one-time notice explains how to enable tray support.

## Wayland & X11 Behavior

NovaDrop detects the active session via `XDG_SESSION_TYPE` (`wayland` or `x11`):

- **Native GTK title bar by default:** Custom frameless window chrome is disabled by default on Linux. You can opt into the custom title bar under **Options → General → Use custom title bar**.
- **Wayland limitations:** Wayland compositors intentionally disallow client-driven global window positioning, forced always-on-top, and focus stealing. On Wayland, NovaDrop skips window-position cascading, always-on-top flags, and force-focus calls; detached progress windows open where the compositor places them.
- **X11:** Window centering, cascading progress windows, and temporary always-on-top focus work as on Windows.

## Browser Integration (Native Messaging)

Check registration status with:

```bash
nmhost --status
```

Register or unregister per-user manifests manually:

```bash
nmhost --register
nmhost --unregister
```

### Manifest Locations

| Browser | Per-User (`nmhost --register`) | System-Wide (`.deb`) |
| :--- | :--- | :--- |
| Google Chrome | `~/.config/google-chrome/NativeMessagingHosts/com.novadrop.host.json` | `/etc/opt/chrome/native-messaging-hosts/com.novadrop.host.json` |
| Chromium | `~/.config/chromium/NativeMessagingHosts/com.novadrop.host.json` | `/etc/chromium/native-messaging-hosts/com.novadrop.host.json` |
| Brave | `~/.config/BraveSoftware/Brave-Browser/NativeMessagingHosts/com.novadrop.host.json` | Uses Chrome/Chromium dirs |
| Microsoft Edge | `~/.config/microsoft-edge/NativeMessagingHosts/com.novadrop.host.json` | `/etc/opt/edge/native-messaging-hosts/com.novadrop.host.json` |
| Vivaldi | `~/.config/vivaldi/NativeMessagingHosts/com.novadrop.host.json` | Uses Chrome dir |
| Firefox / Firefox ESR | `~/.mozilla/native-messaging-hosts/com.novadrop.host.json` | `/usr/lib/mozilla/native-messaging-hosts/com.novadrop.host.json` |

### Snap and Flatpak Browser Limitations

Snap-packaged and Flatpak-packaged browsers run inside strict filesystem and process sandboxes that block executing host binaries such as `nmhost` (or require portal/sandbox workarounds not supported natively by all browsers). NovaDrop detects Snap (`/snap/bin/...`) and Flatpak browser installations and displays a warning in both `nmhost --status` and **Browser Setup**. Native `.deb` / distribution-packaged browsers (e.g. Debian `chromium`, `firefox-esr`, or official `google-chrome-stable` `.deb`) are recommended for reliable browser capture.

## Autostart & `magnet:` / `.torrent` Handlers

- **Autostart at login:** Toggle **Options → General → Start NovaDrop when I log in** to create or remove `~/.config/autostart/io.github.abirsiddiky.NovaDrop.desktop`.
- **Magnet & `.torrent` links:** Click **Associate magnet: links and .torrent files** in **Options → Connection** (runs `xdg-mime default io.github.abirsiddiky.NovaDrop.desktop x-scheme-handler/magnet application/x-bittorrent`), or pass `magnet:` URIs, `.torrent` file paths, or `http(s)://` URLs directly to `novadrop-ui`.

## External Video Tools (`yt-dlp`, `ffmpeg`, `deno`)

On Linux, NovaDrop checks your system `PATH` first and then `~/.local/share/NovaDrop/tools/`. System packages (e.g. `/usr/bin/ffmpeg` or `/usr/bin/yt-dlp`) work automatically. If missing, NovaDrop can download and SHA-256 verify the official upstream `yt-dlp_linux`, `yt-dlp/FFmpeg-Builds` Linux GPL archive, and `deno` Linux zip into `~/.local/share/NovaDrop/tools/`.

## Uninstalling & Purging User Data

### `.deb` Package

```bash
# Optionally remove per-user config, database, logs, runtime, autostart, and user manifests first
# (never deletes your Downloads folder):
novadrop purge-data

# Remove package
sudo apt remove novadrop
# Or purge package metadata
sudo apt purge novadrop
```

Package scripts never touch user home directories; removing the `.deb` cleanly stops running NovaDrop processes and removes `/opt/novadrop` while preserving user data unless `novadrop purge-data` is run.

### `.tar.gz` Install

```bash
./uninstall.sh
# Or non-interactively remove per-user data as well (never deletes Downloads):
./uninstall.sh --purge
```

## Known Limitations on Linux

- **Wayland window placement:** Global window coordinates, progress-window cascading, and forced always-on-top are not supported by Wayland compositors.
- **Credential persistence across restarts:** Unlike Windows DPAPI, Linux currently keeps sensitive download credentials (`Authorization` / `Cookie` headers and proxy passwords) strictly in daemon memory and never writes them to disk in plain text. Authenticated downloads paused across a daemon restart will ask to be re-added.
- **Snap / Flatpak browsers:** Sandboxed browsers cannot reliably reach native messaging hosts outside their sandbox.
- **Power actions (`shutdown` / `sleep` / `hibernate`):** Executed via `systemctl` (with `loginctl` fallback). If PolicyKit denies unattended power actions on your system, NovaDrop logs a clear permission error.

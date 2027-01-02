<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/logo-horizontal-dark.svg"><img alt="NovaDrop" src="docs/images/logo-horizontal-light.svg" width="360"></picture></p>

<p align="center"><strong>Fast. Free. Open source.</strong> — A multi-segment desktop download manager built with Go and Flutter.</p>

<p align="center">
  <a href="https://github.com/abirsiddiky/NovaDrop/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/abirsiddiky/NovaDrop/actions/workflows/ci.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-blue.svg"></a>
  <img alt="Platform: Windows & Linux" src="https://img.shields.io/badge/Platform-Windows%20%7C%20Linux%20x64-0078D6">
</p>

<p align="center">
  <img alt="Go" src="https://img.shields.io/badge/Go-Pure%20Go-00ADD8?logo=go&logoColor=white">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-Material%203-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-Desktop%20UI-0175C2?logo=dart&logoColor=white">
  <img alt="SQLite" src="https://img.shields.io/badge/SQLite-modernc-003B57?logo=sqlite&logoColor=white">
  <img alt="JavaScript" src="https://img.shields.io/badge/JavaScript-MV3%20Extension-F7DF1E?logo=javascript&logoColor=black">
  <img alt="Node.js" src="https://img.shields.io/badge/Node.js-22-339933?logo=nodedotjs&logoColor=white">
  <img alt="MCP" src="https://img.shields.io/badge/MCP-Server-111827">
  <img alt="Inno Setup" src="https://img.shields.io/badge/Inno%20Setup-6-4B5563">
</p>

**NovaDrop** is a free, open-source, multi-segment desktop download manager built from scratch with a pure-Go background daemon (`novadropd`) and a Material 3 Flutter Windows desktop interface (`novadrop_ui`).

## Highlights

- **High-speed segmented HTTP/HTTPS engine:** Splits range-capable downloads into parallel connections with dynamic work stealing, Windows NTFS sparse preallocation (no zero-fill stalls on multi-GB files), decoupled pooled disk writing, free-space and FAT32 4 GB prechecks, instant non-blocking pause/cancel, crash-safe resume (`.part` + `.novadrop` metadata), fast Windows session-end shutdown, and per-host concurrency backoff on HTTP 429/503.
- **Classic desktop workflow:** Resizable category/queue sidebar, virtualized download table, automatic detached per-download progress windows with multi-segment visualization, system tray controls, and keyboard shortcuts.
- **Browser capture with automatic give-back:** Plain-JavaScript Manifest V3 extension for Chrome, Edge, Brave, and Firefox communicating over Native Messaging (`nmhost`) with in-browser video quality selection and automatic extension detection. If NovaDrop is closed or unreachable, downloads are cleanly returned to the browser.
- **Scheduled queues & overnight downloads:** Multiple queues with start/stop windows, weekday masks, concurrency caps, and optional post-queue actions (exit, sleep, hibernate, shutdown with a 60-second cancellable warning).
- **Video & BitTorrent support:** Analyzes and downloads web videos via external `yt-dlp` and `ffmpeg` binaries stored in `tools/`, and handles `.torrent` files and `magnet:` links natively in pure Go (no CGO).
- **CLI & AI assistant integration:** Full command-line tool (`novadrop`, including legacy `/` switches) and a local MCP server (`novadrop-mcp`) for Claude Desktop, Cursor, and VS Code.
- **Multilingual & RTL-ready:** Ships with **English** (default), **Bangla** (with bundled Noto Sans Bengali), **Arabic (RTL)**, **Hindi**, and **Urdu (RTL)** in both the app and the Windows installer.

## Screenshots

### Main Window

![NovaDrop Main Window](docs/photo/main.png)

### Multi-Segment Progress

![NovaDrop Multi-Segment Progress Window](docs/photo/progress.png)

### Browser Capture Dialog

![NovaDrop Browser Capture Dialog](docs/photo/capture.png)

### Bangla Layout

![NovaDrop Bangla Interface](docs/photo/bangla.png)

## Quick Start

### End Users (Windows)

1. Download `novadrop-<version>-setup.exe` (or `novadrop-<version>-portable.zip`) from the Releases page.
2. Run the installer, choose your setup language (**English** is selected by default, with **Bangla**, **Arabic**, **Hindi**, and **Urdu** available), and optionally enable browser integration, startup in tray, and `magnet:`/`.torrent` associations.
3. Launch **NovaDrop** and pick your interface language on first start.

### End Users (Linux x86_64)

| Format | Artifact | Install Command |
| :--- | :--- | :--- |
| Debian / Ubuntu (`.deb`) | `novadrop_<version>_amd64.deb` | `sudo apt install ./novadrop_<version>_amd64.deb` |
| Portable Archive (`.tar.gz`) | `novadrop-<version>-linux-amd64.tar.gz` | `tar -xzf novadrop-<version>-linux-amd64.tar.gz && cd novadrop-<version>-linux-amd64 && ./install.sh` |
| AppImage | `NovaDrop-<version>-x86_64.AppImage` | `chmod +x NovaDrop-<version>-x86_64.AppImage && ./NovaDrop-<version>-x86_64.AppImage` |

See [Linux Guide](docs/linux.md) for XDG paths, GNOME AppIndicator tray setup, Wayland notes, browser native messaging paths, and uninstall/purge instructions.

### Building from Source

Prerequisites: **Go 1.23+**, **Flutter (stable)** with Windows desktop toolchain, **Node.js 20+** (for extension tests), and optionally **Inno Setup 6** (for the `.exe` installer).

```powershell
# Run Go backend tests (pure Go, no CGO)
$env:CGO_ENABLED = '0'
go test ./...

# Validate translations and run Flutter tests
dart run tools/i18n-check.dart
cd app
flutter pub get
flutter gen-l10n
flutter test
cd ..

# Build full release (binaries, Flutter release, portable zip, and installer)
.\tools\build-release.ps1
```

## Documentation

- [Architecture](docs/ARCHITECTURE.md) — Process model, local API contract, and storage layout
- [Linux Guide](docs/linux.md) — Linux packages (`.deb`, `.tar.gz`, AppImage), XDG paths, Wayland/X11, and GNOME tray setup
- [Command Line](docs/command-line.md) — Subcommands, flags, exit codes, and legacy `/` switches
- [Browser Integration](docs/browser-integration.md) — MV3 extension setup, native messaging, and give-back
- [Languages & RTL](docs/languages.md) — Bundled locales, Bangla font, and translator checks
- [AI Assistants (MCP)](docs/ai-assistants.md) — Configuring `novadrop-mcp` in Claude Desktop, Cursor, and VS Code
- [Contributing](CONTRIBUTING.md) | [Security Policy](SECURITY.md)

## License

NovaDrop is released under the [MIT License](LICENSE). Bundled **Noto Sans Bengali** fonts are licensed under the SIL Open Font License 1.1 (`app/assets/fonts/OFL.txt`).

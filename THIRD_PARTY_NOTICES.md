# Third-Party Notices

NovaDrop is released under the [MIT License](LICENSE).

This distribution includes or references the following third-party open-source components:

## Bundled Fonts

- **Inter** (`app/assets/fonts/Inter-*.ttf`) — SIL Open Font License 1.1 (`app/assets/fonts/OFL-Inter.txt`)
- **Noto Sans Bengali** (`app/assets/fonts/NotoSansBengali-*.ttf`) — SIL Open Font License 1.1 (`app/assets/fonts/OFL.txt`)

## Go & Flutter Dependencies

- **Go standard library and third-party Go modules** (see `go.mod` / `go.sum`), including `modernc.org/sqlite` (BSD-3-Clause), `github.com/anacrolix/torrent` (MPL-2.0), `github.com/gorilla/websocket` (BSD-2-Clause), `github.com/spf13/cobra` (Apache-2.0), `github.com/modelcontextprotocol/go-sdk` (MIT), and `golang.org/x/*` (BSD-3-Clause).
- **Flutter SDK & Dart packages** (see `app/pubspec.yaml` / `app/pubspec.lock`), including Flutter engine & framework (BSD-3-Clause), `flutter_riverpod` (MIT), `window_manager` (MIT), `tray_manager` (MIT), `desktop_drop` (MIT), `file_picker` (MIT), `material_symbols_icons` (Apache-2.0), `url_launcher` (BSD-3-Clause), `path_provider` (BSD-3-Clause), and `shared_preferences` (BSD-3-Clause).

## Optional External Video Helper Tools (Not Bundled)

Neither `yt-dlp`, `FFmpeg`, nor `Deno` is linked into or bundled with NovaDrop. If installed by the user from inside the app, they are downloaded separately into the user's NovaDrop data directory (`tools/`) and executed strictly as standalone subprocesses:

- **yt-dlp** — The Unlicense (<https://github.com/yt-dlp/yt-dlp>)
- **FFmpeg (yt-dlp FFmpeg-Builds)** — GNU GPL v3 (<https://github.com/yt-dlp/FFmpeg-Builds>, <https://ffmpeg.org/>)
- **Deno** — MIT License (<https://github.com/denoland/deno>)

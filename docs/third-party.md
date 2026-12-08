# Third-Party Tools & Licenses

NovaDrop itself is free, open-source software (see [`LICENSE`](../LICENSE)).  
To support optional video page analysis and adaptive stream merging, NovaDrop can optionally download and invoke the following external third-party programs.

> **Separation notice:** Neither `yt-dlp` nor `FFmpeg` is statically or dynamically linked into NovaDrop, and neither is bundled inside the NovaDrop installer. When installed by the user (either via the optional installer download step or from inside the app), both binaries are stored in the user's NovaDrop data directory (`%APPDATA%\NovaDrop\tools` or `.\data\tools` in portable mode) and executed strictly as separate standalone programs.

---

## yt-dlp

- **Purpose:** Video page metadata extraction and media stream downloading.
- **License:** [The Unlicense](https://github.com/yt-dlp/yt-dlp/blob/master/LICENSE) (public domain dedication).
- **Upstream Project & Source Code:** <https://github.com/yt-dlp/yt-dlp>
- **Download Source Used by NovaDrop (Windows x64):**
  - Binary: `https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe`
  - Checksums: `https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS`

---

## FFmpeg (yt-dlp FFmpeg-Builds)

- **Purpose:** Remuxing and merging separate video and audio streams downloaded by `yt-dlp` (`ffmpeg.exe` and `ffprobe.exe`).
- **License:** GNU General Public License (GPL) v3 / GNU Lesser General Public License (LGPL) — the Windows GPL builds distributed by `yt-dlp/FFmpeg-Builds` are licensed under **GPL v3**.
- **Build Repository & Build Scripts:** <https://github.com/yt-dlp/FFmpeg-Builds>
- **FFmpeg Upstream Source Code:** <https://ffmpeg.org/> (<https://git.ffmpeg.org/ffmpeg.git>)
- **Download Source Used by NovaDrop (Windows x64):**
  - Archive: `https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-win64-gpl.zip`
  - Checksums: `https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/checksums.sha256`

NovaDrop extracts only `bin/ffmpeg.exe` and `bin/ffprobe.exe` from the verified archive and invokes them solely as external child processes. Users may also supply their own `yt-dlp` or `ffmpeg` executable paths at any time via **Options → Video** or **Choose file manually...**.

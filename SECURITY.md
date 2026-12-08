# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in NovaDrop (including the local daemon API, native messaging host, MCP server, browser extension, or installer), please report it privately rather than opening a public issue:

- Open a **GitHub Security Advisory** (private vulnerability report) in the repository's **Security** tab, or contact the maintainers directly with reproduction steps and affected version.
- Please allow reasonable time to investigate and release a fix before public disclosure.

## Security Architecture Summary

NovaDrop enforces defense-in-depth across its local boundaries:

1. **Loopback-only API with per-session token:** `novadropd` binds exclusively to `127.0.0.1` on an ephemeral port and generates a fresh 256-bit cryptographically random token on every startup (`daemon.json` written with owner-only permissions). Every REST and WebSocket request is verified using constant-time comparison (`crypto/subtle.ConstantTimeCompare`).
2. **No CORS / strict `Origin` enforcement:** Requests carrying an `Origin` header are rejected (`403 Forbidden`) unless the origin is `chrome-extension://` or `moz-extension://`, blocking cross-site web pages from interacting with the local daemon.
3. **Browser native messaging size cap:** `nmhost` rejects any framed message larger than 1 MiB.
4. **MCP server least privilege:** `novadrop-mcp` cannot execute shell commands or read arbitrary files. `add_download` strictly permits only `http://`, `https://`, and `magnet:` URLs and verifies that any `saveDir` (including resolved symlinks) remains strictly within the user's home directory.
5. **Sensitive data scrubbing:** Log files never record URL query strings, cookies, authorization headers, or session tokens. Temporary cookie jars created for `yt-dlp` video analysis are deleted immediately after analysis completes.
6. **External tool verification:** Official `yt-dlp` and `ffmpeg` downloads performed by `/api/v1/tools/install` verify publisher-provided SHA-256 checksums before installation.

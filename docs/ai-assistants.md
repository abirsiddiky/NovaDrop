# AI Assistants (MCP Server)

NovaDrop ships a built-in [Model Context Protocol (MCP)](https://modelcontextprotocol.io) server binary, `novadrop-mcp.exe`, communicating over standard input/output (`stdio`). It lets MCP-compatible AI assistants inspect, queue, pause, resume, and remove downloads through NovaDrop's authenticated local daemon API.

## Available Tools

| Tool | Parameters | Description |
| :--- | :--- | :--- |
| `list_downloads` | `status?` (`downloading`, `paused`, `queued`, `completed`, `error`) | Lists downloads tracked by NovaDrop, optionally filtered by status. |
| `add_download` | `url` (required), `saveDir?`, `fileName?` | Starts a new `http://`, `https://`, or `magnet:` download. |
| `pause_download` | `id` (required) | Pauses an active or queued download. |
| `resume_download` | `id` (required) | Resumes a paused, queued, or errored download. |
| `remove_download` | `id` (required), `deleteFile?` (`boolean`) | Removes a download from the list and optionally deletes its file inside the download folder. |
| `get_status` | `id` (required) | Returns live progress percentage, byte counts, transfer speed, ETA, and status for one download. |

## Safety Model

`novadrop-mcp` is designed with strict least-privilege guardrails:
- **No shell execution and no arbitrary file access:** The server never runs shell commands or reads/writes files outside NovaDrop's download directories.
- **URL allowlist:** `add_download` strictly permits only `http://`, `https://`, and `magnet:` URIs (`file://`, `ftp://`, `javascript:`, etc. are rejected).
- **Home-directory confinement:** If `saveDir` is provided to `add_download`, the path (and any existing symlinks along its ancestor chain) must resolve strictly inside the current user's home directory.
- **Local-only authenticated channel:** `novadrop-mcp` reads `daemon.json` from `%APPDATA%\NovaDrop` (or `.\data` in portable mode) and sends requests only to `127.0.0.1` with the daemon's per-session `X-Auth-Token`.

## Prerequisites

Ensure NovaDrop (or `novadropd.exe`) is running so `daemon.json` is active.

Locate `novadrop-mcp.exe`:
- **Installed via Windows setup:** `C:\Users\<You>\AppData\Local\Programs\NovaDrop\novadrop-mcp.exe` (or `C:\Program Files\NovaDrop\novadrop-mcp.exe` if installed for all users)
- **Portable zip:** `<portable-folder>\novadrop-mcp.exe`

---

## Client Configuration

### Claude Desktop

Open **Settings -> Developer -> Edit Config** (`%APPDATA%\Claude\claude_desktop_config.json`) and add the `novadrop` server entry, then restart Claude Desktop:

```json
{
  "mcpServers": {
    "novadrop": {
      "command": "C:\\Users\\YOUR_USER\\AppData\\Local\\Programs\\NovaDrop\\novadrop-mcp.exe"
    }
  }
}
```

### Cursor

Add the server to `~/.cursor/mcp.json` (or via **Settings -> Tools & MCP -> Add Custom MCP**):

```json
{
  "mcpServers": {
    "novadrop": {
      "command": "C:\\Users\\YOUR_USER\\AppData\\Local\\Programs\\NovaDrop\\novadrop-mcp.exe"
    }
  }
}
```

### VS Code

Add the server to `.vscode/mcp.json` in your workspace (or run **MCP: Add Server** from the Command Palette):

```json
{
  "servers": {
    "novadrop": {
      "type": "stdio",
      "command": "C:\\Users\\YOUR_USER\\AppData\\Local\\Programs\\NovaDrop\\novadrop-mcp.exe"
    }
  }
}
```

> **Tip:** Replace `YOUR_USER` with your Windows username (or point `command` at your portable copy's `novadrop-mcp.exe`). In JSON strings, every Windows backslash must be escaped as `\\`. You can also pass `"args": ["--data-dir", "D:\\NovaDrop\\data"]` if you keep `daemon.json` in a custom directory.

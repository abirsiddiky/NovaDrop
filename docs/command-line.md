# Command-Line Reference (`novadrop`)

`novadrop.exe` is NovaDrop's command-line client. It discovers the running `novadropd` daemon via `daemon.json` and supports both modern subcommands and legacy IDM-style `/` switches for drop-in scripting compatibility.

## Exit Codes

| Code | Meaning |
| :---: | :--- |
| `0` | Success |
| `1` | Invalid arguments or daemon returned an error |
| `2` | Daemon is unreachable (`daemon.json` missing or connection refused) |

## Global Flags

- `--data-dir <path>` — Override the directory where `daemon.json` is located (useful in portable or test setups).
- `--version` — Print the `novadrop` CLI version and exit.

## Subcommands

### `novadrop add <url-or-torrent>`

Adds an HTTP(S) URL, `magnet:` link, or local `.torrent` file path.

```powershell
# Add and start immediately
novadrop add https://example.com/archive.zip

# Save to a specific folder and name with 8 connections and a 2 MB/s cap
novadrop add https://example.com/archive.zip --out D:\Archives --name release.zip --conns 8 --limit 2048

# Add with custom headers, queued without starting
novadrop add https://example.com/private.bin -H "Referer: https://example.com/" -H "Cookie: sid=abc" --no-start --queue main

# Add a magnet link or local .torrent file
novadrop add "magnet:?xt=urn:btih:..."
novadrop add C:\Users\You\Downloads\distro.torrent
```

Flags:
- `-o, --out <dir>` — Destination folder
- `-n, --name <filename>` — Override file name
- `-c, --conns <N>` — Maximum parallel connections (1–16)
- `-l, --limit <KB/s>` — Per-download speed limit in KB/s (`0` = unlimited)
- `-H, --header "Key: Value"` — Custom HTTP header (repeatable)
- `--no-start` — Queue the download without starting it immediately
- `--queue <id>` — Target queue ID (default: `main`)
- `--desc <text>` — Optional description

### `novadrop list`

Lists downloads as a formatted table (or JSON).

```powershell
novadrop list
novadrop list --status downloading
novadrop list --json
```

### `novadrop status <id>`

Prints detailed status, byte counts, progress, speed, and destination path for one download.

```powershell
novadrop status <download-id>
```

### `novadrop pause <id | --all>` / `novadrop resume <id | --all>`

Pauses or resumes a single download by ID, or all active/paused downloads with `--all`.

```powershell
novadrop pause <download-id>
novadrop pause --all
novadrop resume <download-id>
novadrop resume --all
```

### `novadrop rm <id>`

Removes a download entry from NovaDrop. Pass `--delete-file` to also delete the file from disk.

```powershell
novadrop rm <download-id>
novadrop rm <download-id> --delete-file
```

### `novadrop queue start|stop <queue-id>`

Starts or stops a download queue immediately.

```powershell
novadrop queue start main
novadrop queue stop main
```

### `novadrop settings get | set <key> <value>`

Reads all daemon settings or updates a single setting key.

```powershell
novadrop settings get
novadrop settings set globalSpeedLimit 1048576
novadrop settings set language bn
```

## Legacy `/` Switch Compatibility

When the first argument begins with `/`, `novadrop` parses classic download-manager switches:

| Switch | Equivalent |
| :--- | :--- |
| `/d <URL>` | Download URL |
| `/p <path>` | Output directory (`--out`) |
| `/f <filename>` | Output file name (`--name`) |
| `/a` | Add to queue without starting (`--no-start`) |
| `/q` | Quiet mode (accepted for compatibility) |
| `/n` | Skip confirmation dialog (accepted for compatibility) |
| `/s` | Start the main queue (`queue start main`) |

Example:

```powershell
novadrop /d https://example.com/setup.exe /p C:\Downloads /f setup.exe /a
novadrop /s
```

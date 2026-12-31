<#
.SYNOPSIS
Scans NovaDrop runtime files, SQLite database (+WAL/SHM), .novadrop sidecars,
logs, temp files, running process command lines, and live REST responses for
canary credential strings. Exits 0 iff zero plaintext hits are found.
#>
param(
    [string[]]$Canaries = @("CANARY-AUTH-7f3a", "CANARY-COOKIE-91bc", "CANARY-PROXYPW-5d2e"),
    [string]$DataDir = (Join-Path $env:APPDATA "NovaDrop"),
    [string]$DownloadsDir = (Join-Path $env:USERPROFILE "Downloads\NovaDrop"),
    [switch]$CheckLiveAPI
)

$ErrorActionPreference = "SilentlyContinue"
$hits = New-Object System.Collections.Generic.List[string]

function Scan-FileBytes {
    param([string]$Path, [string]$Label)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $latin1 = [System.Text.Encoding]::GetEncoding(28591).GetString($bytes)
        foreach ($c in $Canaries) {
            if ($latin1.IndexOf($c, [System.StringComparison]::Ordinal) -ge 0) {
                $hits.Add("FILE [$Label] $Path -> $c")
            }
        }
    } catch {
        # Best effort on locked files: copy via FileShare.ReadWrite
        try {
            $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            try {
                $ms = New-Object System.IO.MemoryStream
                $fs.CopyTo($ms)
                $latin1 = [System.Text.Encoding]::GetEncoding(28591).GetString($ms.ToArray())
                foreach ($c in $Canaries) {
                    if ($latin1.IndexOf($c, [System.StringComparison]::Ordinal) -ge 0) {
                        $hits.Add("FILE-SHARED [$Label] $Path -> $c")
                    }
                }
            } finally {
                $fs.Dispose()
            }
        } catch {}
    }
}

Write-Host "=== NovaDrop Canary Scan ==="
Write-Host "Canaries: $($Canaries -join ', ')"
Write-Host "DataDir:  $DataDir"
Write-Host "DlDir:    $DownloadsDir"

# 1. Scan all files in DataDir (novadrop.db, -wal, -shm, logs, daemon.json, etc.)
if (Test-Path -LiteralPath $DataDir) {
    Get-ChildItem -LiteralPath $DataDir -Recurse -File | ForEach-Object {
        Scan-FileBytes -Path $_.FullName -Label "data"
    }
}

# 2. Scan all .novadrop sidecar files in DownloadsDir
if (Test-Path -LiteralPath $DownloadsDir) {
    Get-ChildItem -LiteralPath $DownloadsDir -Recurse -File -Filter "*.novadrop" | ForEach-Object {
        Scan-FileBytes -Path $_.FullName -Label "sidecar"
    }
}

# 3. Scan temp folder for leftover novadrop-cookies-* files
Get-ChildItem -LiteralPath $env:TEMP -File -Filter "novadrop-cookies-*" | ForEach-Object {
    Scan-FileBytes -Path $_.FullName -Label "temp"
}

# 4. Scan running NovaDrop process command lines
Get-CimInstance Win32_Process | Where-Object {
    $_.Name -match 'novadrop|nmhost'
} | ForEach-Object {
    $cmd = [string]$_.CommandLine
    foreach ($c in $Canaries) {
        if ($cmd.IndexOf($c, [System.StringComparison]::Ordinal) -ge 0) {
            $hits.Add("PROC-CMDLINE pid=$($_.ProcessId) name=$($_.Name) -> $c")
        }
    }
}

# 5. Optionally query live REST API (/api/v1/settings and /api/v1/downloads)
if ($CheckLiveAPI) {
    $djPath = Join-Path $DataDir "daemon.json"
    if (Test-Path -LiteralPath $djPath) {
        try {
            $info = Get-Content -LiteralPath $djPath -Raw | ConvertFrom-Json
            $hdrs = @{ "X-Auth-Token" = $info.token }
            foreach ($ep in @("/api/v1/settings", "/api/v1/downloads")) {
                $resp = Invoke-WebRequest -UseBasicParsing -Uri ("http://127.0.0.1:$($info.port)$ep") -Headers $hdrs -TimeoutSec 5
                $body = [string]$resp.Content
                foreach ($c in $Canaries) {
                    if ($body.IndexOf($c, [System.StringComparison]::Ordinal) -ge 0) {
                        $hits.Add("API $ep -> $c")
                    }
                }
            }
        } catch {
            Write-Warning "Live API check skipped: $_"
        }
    }
}

if ($hits.Count -gt 0) {
    Write-Host "FAIL: Found $($hits.Count) canary leak(s):" -ForegroundColor Red
    foreach ($h in $hits) { Write-Host "  - $h" -ForegroundColor Red }
    exit 1
}

Write-Host "PASS: 0 canary hits found." -ForegroundColor Green
exit 0

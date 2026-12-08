<#
.SYNOPSIS
Builds nmhost.exe (if needed) and registers NovaDrop's native messaging host
for Chrome, Edge, Brave, and Firefox via `nmhost --register`.
#>
param(
    [switch]$Unregister,
    [string]$BinDir = ""
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

if ($BinDir -eq '') {
    $BinDir = Join-Path $repoRoot 'bin'
}
New-Item -ItemType Directory -Force -Path $BinDir | Out-Null

$nmhostExe = Join-Path $BinDir 'nmhost.exe'

Write-Host "==> Building nmhost.exe to $nmhostExe..."
Push-Location $repoRoot
try {
    $env:CGO_ENABLED = '0'
    go build -ldflags "-s -w" -o $nmhostExe ./cmd/nmhost
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}
finally {
    Pop-Location
}

if ($Unregister) {
    Write-Host "==> Running nmhost.exe --unregister..."
    & $nmhostExe --unregister
}
else {
    Write-Host "==> Running nmhost.exe --register..."
    & $nmhostExe --register
}

if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

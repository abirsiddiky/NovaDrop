<#
.SYNOPSIS
Builds NovaDrop's Go daemon (novadropd.exe) and Flutter Windows desktop UI
(novadrop_ui.exe), places novadropd.exe beside the built UI executable, and
starts the desktop application.
#>
param(
    [switch]$Release,
    [switch]$NoRun
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$appDir = Join-Path $repoRoot 'app'
$config = if ($Release) { 'Release' } else { 'Debug' }
$buildFlag = if ($Release) { '--release' } else { '--debug' }

Write-Host "==> Building Flutter Windows app ($config)..."
Push-Location $appDir
try {
    flutter build windows $buildFlag
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}
finally {
    Pop-Location
}

$runnerDir = Join-Path $appDir "build\windows\x64\runner\$config"
if (-not (Test-Path $runnerDir)) {
    throw "Expected Flutter runner output directory not found: $runnerDir"
}

$daemonOut = Join-Path $runnerDir 'novadropd.exe'
Write-Host "==> Building Go daemon to $daemonOut..."
Push-Location $repoRoot
try {
    $env:CGO_ENABLED = '0'
    go build -ldflags "-s -w" -o $daemonOut ./cmd/novadropd
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}
finally {
    Pop-Location
}

$uiExe = Join-Path $runnerDir 'novadrop_ui.exe'
if (-not (Test-Path $uiExe)) {
    throw "Expected Flutter UI executable not found: $uiExe"
}

Write-Host "==> Built:"
Write-Host "    UI:     $uiExe"
Write-Host "    Daemon: $daemonOut"

if (-not $NoRun) {
    Write-Host "==> Launching novadrop_ui.exe..."
    Start-Process -FilePath $uiExe -WorkingDirectory $runnerDir
}

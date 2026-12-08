<#
.SYNOPSIS
    Builds a complete NovaDrop Windows x64 release:
    - All Go binaries (novadropd, novadrop, nmhost, novadrop-mcp) with embedded VERSION
    - Flutter Windows desktop release (novadrop_ui.exe + DLLs + data/)
    - Staged directory in dist\novadrop-<version>\
    - Portable zip archive dist\novadrop-<version>-portable.zip (with portable.flag)
    - Inno Setup 6 installer dist\novadrop-<version>-setup.exe
#>
[CmdletBinding()]
param(
    [switch]$SkipInstaller
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$versionFile = Join-Path $repoRoot 'VERSION'
if (-not (Test-Path $versionFile)) {
    throw "VERSION file not found at $versionFile"
}
$version = (Get-Content -Raw $versionFile).Trim()
if ([string]::IsNullOrWhiteSpace($version)) {
    throw 'VERSION file is empty'
}

Write-Host "=== Building NovaDrop v$version ==="

$distDir = Join-Path $repoRoot 'dist'
$stageDir = Join-Path $distDir "novadrop-$version"
$portableStage = Join-Path $distDir "novadrop-$version-portable-staging"
$portableZip = Join-Path $distDir "novadrop-$version-portable.zip"
$installerOut = Join-Path $distDir "novadrop-$version-setup.exe"

New-Item -ItemType Directory -Force -Path $distDir | Out-Null
if (Test-Path $stageDir) { Remove-Item -Recurse -Force $stageDir }
if (Test-Path $portableStage) { Remove-Item -Recurse -Force $portableStage }
if (Test-Path $portableZip) { Remove-Item -Force $portableZip }
if (Test-Path $installerOut) { Remove-Item -Force $installerOut }

New-Item -ItemType Directory -Force -Path $stageDir | Out-Null

# 1. Embed Windows icons & version info via go-winres, then build all 4 Go binaries (CGO_ENABLED=0).
$gopath = (go env GOPATH).Trim()
if ($gopath) {
    $env:PATH = "$(Join-Path $gopath 'bin');$env:PATH"
}
$goWinres = Get-Command 'go-winres' -ErrorAction SilentlyContinue
if (-not $goWinres) {
    throw 'go-winres not found in PATH or %GOPATH%\bin. Install with: go install github.com/tc-hib/go-winres@latest'
}

Push-Location $repoRoot
try {
    $env:CGO_ENABLED = '0'
    $binaries = @(
        @{ Name = 'novadropd.exe';    Pkg = './cmd/novadropd';    Dir = 'cmd\novadropd';    Gui = $true },
        @{ Name = 'novadrop.exe';     Pkg = './cmd/novadrop';     Dir = 'cmd\novadrop';     Gui = $false },
        @{ Name = 'nmhost.exe';       Pkg = './cmd/nmhost';       Dir = 'cmd\nmhost';       Gui = $false },
        @{ Name = 'novadrop-mcp.exe'; Pkg = './cmd/novadrop-mcp'; Dir = 'cmd\novadrop-mcp'; Gui = $false }
    )
    foreach ($b in $binaries) {
        $cmdDir = Join-Path $repoRoot $b.Dir
        Push-Location $cmdDir
        try {
            Write-Host "Generating Windows resource (.syso) for $($b.Name)..."
            & $goWinres.Source make --product-version $version --file-version $version
            if ($LASTEXITCODE -ne 0) {
                throw "go-winres make failed in $cmdDir (exit $LASTEXITCODE)"
            }
        } finally {
            Pop-Location
        }

        $ldflags = if ($b.Gui) {
            "-s -w -H=windowsgui -X main.version=$version -X novadrop/internal/devdiag.DisableInRelease=true"
        } else {
            "-s -w -X main.version=$version -X novadrop/internal/devdiag.DisableInRelease=true"
        }
        $outPath = Join-Path $stageDir $b.Name
        Write-Host "Building $($b.Name) ($($b.Pkg))..."
        go build -trimpath -ldflags $ldflags -o $outPath $b.Pkg
        if ($LASTEXITCODE -ne 0) {
            throw "go build failed for $($b.Pkg) (exit $LASTEXITCODE)"
        }
    }
} finally {
    Pop-Location
}

# 2. Build Flutter Windows desktop release.
Push-Location (Join-Path $repoRoot 'app')
try {
    Write-Host 'Building Flutter Windows release...'
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build windows --release failed (exit $LASTEXITCODE)"
    }
} finally {
    Pop-Location
}

$flutterReleaseDir = Join-Path $repoRoot 'app\build\windows\x64\runner\Release'
if (-not (Test-Path (Join-Path $flutterReleaseDir 'novadrop_ui.exe'))) {
    throw "Flutter release output not found in $flutterReleaseDir"
}

Write-Host "Staging Flutter app, extension, and tools into $stageDir..."
Copy-Item -Recurse -Force (Join-Path $flutterReleaseDir '*') $stageDir

# Copy MV3 browser extension.
$extDst = Join-Path $stageDir 'extension'
Copy-Item -Recurse -Force (Join-Path $repoRoot 'extension') $extDst

# Create tools folder (for external yt-dlp.exe and ffmpeg.exe).
$toolsDst = Join-Path $stageDir 'tools'
New-Item -ItemType Directory -Force -Path $toolsDst | Out-Null
$toolsReadme = @"
NovaDrop External Video Tools
=============================

Place yt-dlp.exe and ffmpeg.exe in this folder, or install them automatically
from NovaDrop's Download Video dialog.
"@
Set-Content -Path (Join-Path $toolsDst 'README.txt') -Value $toolsReadme -Encoding UTF8

# Copy LICENSE and VERSION.
Copy-Item -Force (Join-Path $repoRoot 'LICENSE') $stageDir
Copy-Item -Force $versionFile $stageDir

# 3. Create portable zip with portable.flag inside.
Write-Host "Creating portable archive $portableZip..."
Copy-Item -Recurse -Force $stageDir $portableStage
Set-Content -Path (Join-Path $portableStage 'portable.flag') -Value 'portable' -Encoding ASCII
Compress-Archive -Path (Join-Path $portableStage '*') -DestinationPath $portableZip -CompressionLevel Optimal
Remove-Item -Recurse -Force $portableStage

# 4. Build Windows installer with Inno Setup 6.
if (-not $SkipInstaller) {
    $iscc = $null
    $cmd = Get-Command 'ISCC.exe' -ErrorAction SilentlyContinue
    if ($cmd) {
        $iscc = $cmd.Source
    } else {
        $candidates = @(
            'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
            'C:\Program Files\Inno Setup 6\ISCC.exe'
        )
        foreach ($c in $candidates) {
            if (Test-Path $c) {
                $iscc = $c
                break
            }
        }
    }

    if (-not $iscc) {
        throw 'Inno Setup 6 (ISCC.exe) not found. Install Inno Setup 6 or rerun with -SkipInstaller.'
    }

    $issPath = Join-Path $repoRoot 'tools\installer\novadrop.iss'
    Write-Host "Running Inno Setup ($iscc)..."
    & $iscc "/DMyAppVersion=$version" "/DStageDir=$stageDir" $issPath
    if ($LASTEXITCODE -ne 0) {
        throw "ISCC.exe failed with exit code $LASTEXITCODE"
    }
}

Write-Host '=== Release build complete ==='
Get-ChildItem $distDir -File | Select-Object Name, Length | Format-Table -AutoSize

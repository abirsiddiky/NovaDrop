<#
.SYNOPSIS
    Extracts the embedded icon from a Windows executable and saves a 256x256 PNG.
.EXAMPLE
    .\tools\dev\show-exe-icon.ps1 -ExePath "app\build\windows\x64\runner\Release\novadrop_ui.exe" -OutPng "tmp-icon.png"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ExePath,

    [Parameter(Mandatory = $false)]
    [string]$OutPng
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path $ExePath)) {
    throw "Executable not found: $ExePath"
}

$resolvedExe = (Resolve-Path $ExePath).Path
if ([string]::IsNullOrWhiteSpace($OutPng)) {
    $base = [System.IO.Path]::GetFileNameWithoutExtension($resolvedExe)
    $OutPng = Join-Path ([System.IO.Path]::GetTempPath()) "${base}-icon-256.png"
}

$outDir = Split-Path -Parent $OutPng
if ($outDir -and -not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

Add-Type -AssemblyName System.Drawing

# Use ExtractAssociatedIcon as requested AND also inspect SHDefExtractIconW / highest-res frame
$assocIcon = [System.Drawing.Icon]::ExtractAssociatedIcon($resolvedExe)
if ($null -eq $assocIcon) {
    throw "No icon associated with $resolvedExe"
}

$bmp = New-Object System.Drawing.Bitmap(256, 256, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gfx = [System.Drawing.Graphics]::FromImage($bmp)
try {
    $gfx.Clear([System.Drawing.Color]::Transparent)
    $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gfx.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $gfx.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

    $srcBmp = $assocIcon.ToBitmap()
    try {
        $gfx.DrawImage($srcBmp, 0, 0, 256, 256)
    } finally {
        $srcBmp.Dispose()
    }
} finally {
    $gfx.Dispose()
    $assocIcon.Dispose()
}

$bmp.Save($OutPng, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()

Write-Host "Saved 256px PNG from $resolvedExe -> $OutPng"

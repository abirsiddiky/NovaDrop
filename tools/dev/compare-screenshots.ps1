<#
.SYNOPSIS
Pixel-by-pixel exact PNG comparator for NovaDrop Design Guard verification.
Exits 0 only if every PNG in BeforeDir exists in AfterDir with identical
dimensions and 0.0000% pixel difference.
#>
param(
    [Parameter(Mandatory = $true)][string]$BeforeDir,
    [Parameter(Mandatory = $true)][string]$AfterDir
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

if (-not (Test-Path $BeforeDir)) { throw "BeforeDir not found: $BeforeDir" }
if (-not (Test-Path $AfterDir))  { throw "AfterDir not found: $AfterDir" }

$beforeFiles = Get-ChildItem -Path $BeforeDir -Filter '*.png' | Sort-Object Name
if ($beforeFiles.Count -eq 0) { throw "No PNGs found in $BeforeDir" }

$anyDiff = $false
Write-Output ("{0,-36} {1,12} {2,12} {3,10}" -f "Screenshot", "Pixels", "DiffPixels", "DiffPct")
Write-Output ("-" * 74)

foreach ($bf in $beforeFiles) {
    $af = Join-Path $AfterDir $bf.Name
    if (-not (Test-Path $af)) {
        Write-Output ("{0,-36} MISSING IN AFTER" -f $bf.Name)
        $anyDiff = $true
        continue
    }

    $bmpA = [System.Drawing.Bitmap]::FromFile($bf.FullName)
    $bmpB = [System.Drawing.Bitmap]::FromFile($af)
    try {
        if ($bmpA.Width -ne $bmpB.Width -or $bmpA.Height -ne $bmpB.Height) {
            Write-Output ("{0,-36} SIZE MISMATCH ({1}x{2} vs {3}x{4})" -f $bf.Name, $bmpA.Width, $bmpA.Height, $bmpB.Width, $bmpB.Height)
            $anyDiff = $true
            continue
        }

        $w = $bmpA.Width
        $h = $bmpA.Height
        $total = $w * $h
        $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
        $fmt = [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
        $dataA = $bmpA.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, $fmt)
        $dataB = $bmpB.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, $fmt)
        try {
            $byteCount = [Math]::Abs($dataA.Stride) * $h
            $bytesA = New-Object byte[] $byteCount
            $bytesB = New-Object byte[] $byteCount
            [System.Runtime.InteropServices.Marshal]::Copy($dataA.Scan0, $bytesA, 0, $byteCount)
            [System.Runtime.InteropServices.Marshal]::Copy($dataB.Scan0, $bytesB, 0, $byteCount)

            $diffPixels = 0
            for ($i = 0; $i -lt $byteCount; $i += 4) {
                if ($bytesA[$i] -ne $bytesB[$i] -or
                    $bytesA[$i + 1] -ne $bytesB[$i + 1] -or
                    $bytesA[$i + 2] -ne $bytesB[$i + 2] -or
                    $bytesA[$i + 3] -ne $bytesB[$i + 3]) {
                    $diffPixels++
                }
            }
        } finally {
            $bmpA.UnlockBits($dataA)
            $bmpB.UnlockBits($dataB)
        }

        $pct = if ($total -gt 0) { [Math]::Round(($diffPixels * 100.0) / $total, 6) } else { 0.0 }
        Write-Output ("{0,-36} {1,12} {2,12} {3,9:F4}%" -f $bf.Name, $total, $diffPixels, $pct)
        if ($diffPixels -gt 0) {
            $anyDiff = $true
        }
    } finally {
        $bmpA.Dispose()
        $bmpB.Dispose()
    }
}

if ($anyDiff) {
    Write-Output "DESIGN_GUARD_RESULT=FAIL"
    exit 1
}
Write-Output "DESIGN_GUARD_RESULT=PASS (0.0000% pixel diff across $($beforeFiles.Count) screenshots)"
exit 0

<#
.SYNOPSIS
Generates a 2048-bit RSA key pair for the NovaDrop Chromium extension and
prints its deterministic Extension ID and manifest.json "key" value.
#>
param(
    [string]$PrivateKeyPath = ""
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$goFile = Join-Path $PSScriptRoot 'gen_extension_key.go'

Push-Location $repoRoot
try {
    $argsList = @('run', $goFile)
    if ($PrivateKeyPath -ne '') {
        $argsList += @('-private-out', $PrivateKeyPath)
    }
    & go @argsList
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}
finally {
    Pop-Location
}

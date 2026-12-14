<#
.SYNOPSIS
Verifies STEP 3.3 regressions for NovaDrop progress window speedup:
  1. Re-measured E_ColdFirst without dual-VM standby contention
  2. Standby OFF (keepProgressStandby=false) direct launch timing & standby disposal
  3. Max windows limit (4 auto starts -> at most 3 visible progress windows)
  4. Resume-all / showProgress=false does NOT pop progress windows
  5. Hide keeps download running
  6. Instant pause/cancel (< 100 ms HTTP 202)
  7. Installer silent install -> wait for standby -> silent uninstall -> 0 processes at 0s, 30s, 90s
#>
param(
    [string]$StageDir = 'C:\Users\Abir Siddiky\Desktop\NovaDrop\dist\bench',
    [switch]$SkipInstaller,
    [switch]$SkipBuild,
    [switch]$OnlyReg4And5
)

$ErrorActionPreference = 'Stop'

Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class Win32RegVis {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

    public static List<IntPtr> VisibleWindowsForPid(int pid) {
        var res = new List<IntPtr>();
        EnumWindows((hwnd, _) => {
            uint p;
            GetWindowThreadProcessId(hwnd, out p);
            if ((int)p == pid && IsWindowVisible(hwnd)) {
                RECT r;
                if (GetWindowRect(hwnd, out r) && (r.Right - r.Left) > 50 && (r.Bottom - r.Top) > 50) {
                    res.Add(hwnd);
                }
            }
            return true;
        }, IntPtr.Zero);
        return res;
    }

    public static List<int> VisibleChildPids(int mainPid, int[] allPids) {
        var set = new HashSet<int>(allPids);
        set.Remove(mainPid);
        var res = new HashSet<int>();
        EnumWindows((hwnd, _) => {
            uint p;
            GetWindowThreadProcessId(hwnd, out p);
            if (set.Contains((int)p) && IsWindowVisible(hwnd)) {
                RECT r;
                if (GetWindowRect(hwnd, out r) && (r.Right - r.Left) > 50 && (r.Bottom - r.Top) > 50) {
                    res.Add((int)p);
                }
            }
            return true;
        }, IntPtr.Zero);
        return new List<int>(res);
    }
}
"@

$uiExe     = Join-Path $StageDir 'novadrop_ui.exe'
$daemonExe = Join-Path $StageDir 'novadropd.exe'
$labExe    = Join-Path $StageDir 'labserver.exe'
$appData   = Join-Path $env:APPDATA 'NovaDrop'
$daemonJson = Join-Path $appData 'daemon.json'
$timelineLog = Join-Path $appData 'logs\timeline.log'
$saveDir   = Join-Path $env:TEMP 'novadrop_regressions'
New-Item -ItemType Directory -Force -Path $saveDir | Out-Null
$env:NOVADROP_TRACE = '1'

function Now-Ms { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
function Stop-All {
    Get-Process -Name novadrop_ui,novadropd,nmhost,labserver -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 400
}
function Invoke-Api {
    param([string]$Method, [string]$Path, $Body = $null)
    $info = Get-Content $daemonJson -Raw | ConvertFrom-Json
    $uri = "http://127.0.0.1:$($info.port)$Path"
    $hdrs = @{ 'X-Auth-Token' = $info.token }
    if ($null -ne $Body) {
        $json = $Body | ConvertTo-Json -Depth 6 -Compress
        return Invoke-RestMethod -Method $Method -Uri $uri -Headers $hdrs -ContentType 'application/json' -Body $json -TimeoutSec 15
    }
    return Invoke-RestMethod -Method $Method -Uri $uri -Headers $hdrs -TimeoutSec 15
}
function Start-Daemon {
    Remove-Item -Force $daemonJson -ErrorAction SilentlyContinue
    $p = Start-Process -FilePath $daemonExe -ArgumentList '--no-ui-launch' -WindowStyle Hidden -PassThru
    $dl = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $dl) {
        if (Test-Path $daemonJson) {
            try { if ((Invoke-Api GET '/api/v1/health').ok) { return $p } } catch {}
        }
        Start-Sleep -Milliseconds 100
    }
    throw 'daemon unhealthy'
}
function Start-Main {
    $p = Start-Process -FilePath $uiExe -PassThru
    $dl = (Get-Date).AddSeconds(8)
    while ((Get-Date) -lt $dl) {
        if ([Win32RegVis]::VisibleWindowsForPid($p.Id).Count -gt 0) {
            Start-Sleep -Milliseconds 600
            return $p
        }
        Start-Sleep -Milliseconds 100
    }
    return $p
}

Stop-All
$labPort = 18944
$labProc = Start-Process -FilePath $labExe -ArgumentList '-port',"$labPort",'-bytes-per-sec','524288' -WindowStyle Hidden -PassThru
Start-Sleep -Milliseconds 500
$tag = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

try {
    if (-not $OnlyReg4And5) {
    # 1. Re-check E_ColdFirst (3 runs without dual-VM standby contention)
    Write-Output '=== REGRESSION 1: E_ColdFirst (post contention fix, 3 runs) ==='
    $coldTimes = @()
    for ($i = 1; $i -le 3; $i++) {
        Get-Process -Name novadrop_ui,novadropd -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 300
        if (Test-Path $timelineLog) { Remove-Item -Force $timelineLog -ErrorAction SilentlyContinue }
        $dProc = Start-Daemon
        $mainUI = Start-Main
        $t0 = Now-Ms
        $res = Invoke-Api POST '/api/v1/downloads' @{
            url = "http://127.0.0.1:$labPort/file/100/reg-cold-$tag-$i.bin"
            savePath = $saveDir; maxConns = 4; startNow = $true; allowDuplicate = $true; showProgress = $true
        }
        $shownMs = -1L
        $dl = (Get-Date).AddSeconds(15)
        while ((Get-Date) -lt $dl) {
            $allIds = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
            if ([Win32RegVis]::VisibleChildPids($mainUI.Id, $allIds).Count -gt 0) {
                $shownMs = (Now-Ms) - $t0
                break
            }
            Start-Sleep -Milliseconds 25
        }
        $coldTimes += $shownMs
        Write-Output "  ColdFirst Run ${i}: os_visible=${shownMs}ms"
        try { Invoke-Api POST "/api/v1/downloads/$($res.id)/cancel" | Out-Null } catch {}
        try { Invoke-Api DELETE "/api/v1/downloads/$($res.id)?deleteFile=true" | Out-Null } catch {}
    }

    # 2. Standby OFF test
    Write-Output '=== REGRESSION 2: Standby OFF (keepProgressStandby=false) ==='
    Get-Process -Name novadrop_ui,novadropd -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 300
    $dProc = Start-Daemon
    Invoke-Api PUT '/api/v1/settings' @{ keepProgressStandby = $false; showProgressWindow = $true; maxProgressWindows = 3 } | Out-Null
    $mainUI = Start-Main
    Start-Sleep -Seconds 4
    $othersBefore = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $mainUI.Id })
    Write-Output "  Standby processes while OFF: $($othersBefore.Count) (expect 0)"
    $t0 = Now-Ms
    $resOff = Invoke-Api POST '/api/v1/downloads' @{
        url = "http://127.0.0.1:$labPort/file/100/reg-off-$tag.bin"
        savePath = $saveDir; maxConns = 4; startNow = $true; allowDuplicate = $true; showProgress = $true
    }
    $offVisMs = -1L
    $dl = (Get-Date).AddSeconds(12)
    while ((Get-Date) -lt $dl) {
        $allIds = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
        if ([Win32RegVis]::VisibleChildPids($mainUI.Id, $allIds).Count -gt 0) {
            $offVisMs = (Now-Ms) - $t0
            break
        }
        Start-Sleep -Milliseconds 25
    }
    Write-Output "  Standby OFF window visible in: ${offVisMs}ms"

    # 3. Hide keeps download running + Instant Pause/Cancel
    Write-Output '=== REGRESSION 3: Hide keeps running + Instant Pause & Cancel (<100ms) ==='
    $allIds = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
    $visPids = [Win32RegVis]::VisibleChildPids($mainUI.Id, $allIds)
    foreach ($vp in $visPids) {
        $hwnds = [Win32RegVis]::VisibleWindowsForPid($vp)
        foreach ($h in $hwnds) { [Win32RegVis]::PostMessage($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null } # WM_CLOSE
    }
    Start-Sleep -Milliseconds 1200
    $dAfterHide1 = Invoke-Api GET "/api/v1/downloads/$($resOff.id)"
    Start-Sleep -Milliseconds 1000
    $dAfterHide2 = Invoke-Api GET "/api/v1/downloads/$($resOff.id)"
    Write-Output "  After Hide: status=$($dAfterHide2.status) downloaded1=$($dAfterHide1.downloaded) downloaded2=$($dAfterHide2.downloaded)"

    $swP = [Diagnostics.Stopwatch]::StartNew()
    $pResp = Invoke-Api POST "/api/v1/downloads/$($resOff.id)/pause"
    $swP.Stop()
    Write-Output "  Pause latency: $($swP.ElapsedMilliseconds)ms status=$($pResp.status)"
    Start-Sleep -Milliseconds 400
    $swC = [Diagnostics.Stopwatch]::StartNew()
    $cResp = Invoke-Api POST "/api/v1/downloads/$($resOff.id)/cancel"
    $swC.Stop()
    Write-Output "  Cancel latency: $($swC.ElapsedMilliseconds)ms status=$($cResp.status)"
    Invoke-Api DELETE "/api/v1/downloads/$($resOff.id)?deleteFile=true" | Out-Null
    } else {
        $dProc = Start-Daemon
        Invoke-Api PUT '/api/v1/settings' @{ keepProgressStandby = $true; showProgressWindow = $true; maxProgressWindows = 3 } | Out-Null
        $mainUI = Start-Main
        Start-Sleep -Seconds 6
    }

    # 4. Max windows limit (4 simultaneous -> only 3 open) + Double-click focus no duplicate
    Write-Output '=== REGRESSION 4: Max windows (4 starts -> 3 windows) & No-Pop on showProgress=false ==='
    # Re-enable standby for normal defaults
    Invoke-Api PUT '/api/v1/settings' @{ keepProgressStandby = $true; showProgressWindow = $true; maxProgressWindows = 3 } | Out-Null
    Start-Sleep -Milliseconds 600
    $ids4 = @()
    for ($k = 1; $k -le 4; $k++) {
        $r = Invoke-Api POST '/api/v1/downloads' @{
            url = "http://127.0.0.1:$labPort/file/100/reg-lim-$tag-$k.bin"
            savePath = $saveDir; maxConns = 2; startNow = $true; allowDuplicate = $true; showProgress = $true
        }
        $ids4 += $r.id
        Start-Sleep -Milliseconds 250
    }
    $dl4 = (Get-Date).AddSeconds(20)
    $vis4Count = 0
    while ((Get-Date) -lt $dl4) {
        $allIds = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
        $vis4Count = [Win32RegVis]::VisibleChildPids($mainUI.Id, $allIds).Count
        if ($vis4Count -ge 3) { break }
        Start-Sleep -Milliseconds 250
    }
    Start-Sleep -Seconds 2
    $allIds = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
    $vis4 = [Win32RegVis]::VisibleChildPids($mainUI.Id, $allIds)
    Write-Output "  Visible progress windows after 4 auto starts: $($vis4.Count) (expect 3)"

    # Send focus command for first download -> count must stay 3
    Invoke-Api POST '/api/v1/ui/command' @{ target = "progress:$($ids4[0])"; cmd = 'focus' } | Out-Null
    Start-Sleep -Seconds 1
    $allIds2 = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
    $visAfterFocus = [Win32RegVis]::VisibleChildPids($mainUI.Id, $allIds2)
    Write-Output "  Visible progress windows after focus ui_command: $($visAfterFocus.Count) (expect 3)"

    foreach ($id in $ids4) {
        try { Invoke-Api POST "/api/v1/downloads/$id/cancel" | Out-Null } catch {}
        try { Invoke-Api DELETE "/api/v1/downloads/$id?deleteFile=true" | Out-Null } catch {}
    }
    Start-Sleep -Seconds 1

    # No-pop check: showProgress=false (queue/resume-all path)
    $rNoPop = Invoke-Api POST '/api/v1/downloads' @{
        url = "http://127.0.0.1:$labPort/file/100/reg-nopop-$tag.bin"
        savePath = $saveDir; maxConns = 2; startNow = $true; allowDuplicate = $true; showProgress = $false
    }
    Start-Sleep -Seconds 4
    $allIdsNP = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
    $visNP = [Win32RegVis]::VisibleChildPids($mainUI.Id, $allIdsNP)
    Write-Output "  Visible progress windows after showProgress=false: $($visNP.Count) (expect 0)"
    try { Invoke-Api POST "/api/v1/downloads/$($rNoPop.id)/cancel" | Out-Null } catch {}
    try { Invoke-Api DELETE "/api/v1/downloads/$($rNoPop.id)?deleteFile=true" | Out-Null } catch {}
} finally {
    Stop-All
    Remove-Item -Recurse -Force $saveDir -ErrorAction SilentlyContinue
}

# 5. Uninstall leaves 0 NovaDrop processes (including standby!) after 0s, 30s, 90s
if (-not $SkipInstaller) {
    Write-Output '=== REGRESSION 5: Installer + Standby Running -> Silent Uninstall -> 0s / 30s / 90s ==='
    Set-Location 'C:\Users\Abir Siddiky\Desktop\NovaDrop'
    if (-not $SkipBuild) {
        powershell -NoProfile -ExecutionPolicy Bypass -File 'C:\Users\Abir Siddiky\Desktop\NovaDrop\tools\build-release.ps1'
        if ($LASTEXITCODE -ne 0) { throw "build-release.ps1 failed with $LASTEXITCODE" }
    }
    $setupExe = Get-ChildItem 'C:\Users\Abir Siddiky\Desktop\NovaDrop\dist\novadrop-*-setup.exe' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $setupExe) { throw 'No novadrop-*-setup.exe found' }
    Write-Output "  Installing $($setupExe.Name) silently..."
    $ip = Start-Process -FilePath $setupExe.FullName -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART' -Wait -PassThru
    Write-Output "  Install exit=$($ip.ExitCode)"
    $instDir = Join-Path $env:LOCALAPPDATA 'Programs\NovaDrop'
    $instUI = Join-Path $instDir 'novadrop_ui.exe'
    $uninst = Join-Path $instDir 'unins000.exe'
    Start-Process -FilePath $instUI | Out-Null
    Write-Output '  Waiting 8s for installed app + daemon + standby process to boot...'
    Start-Sleep -Seconds 8
    $runningBefore = @(Get-Process -Name novadropd,novadrop_ui,nmhost -ErrorAction SilentlyContinue)
    Write-Output "  Processes before uninstall: $($runningBefore.Count) ($($runningBefore.Name -join ', '))"
    $up = Start-Process -FilePath $uninst -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART' -Wait -PassThru
    Write-Output "  Uninstall exit=$($up.ExitCode)"
    foreach ($delaySec in @(0, 30, 60)) {
        if ($delaySec -gt 0) { Start-Sleep -Seconds $delaySec }
        $left = @(Get-Process -Name novadropd,novadrop_ui,nmhost -ErrorAction SilentlyContinue)
        $elapsed = if ($delaySec -eq 0) { 0 } elseif ($delaySec -eq 30) { 30 } else { 90 }
        Write-Output "  Processes at +${elapsed}s: $($left.Count)"
    }
}
Write-Output 'REGRESSION_SUITE_DONE'

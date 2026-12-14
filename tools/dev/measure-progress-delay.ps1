<#
.SYNOPSIS
Measures NovaDrop progress-window startup latency across isolated child launches
and end-to-end scenarios (A-F) using NOVADROP_TRACE=1 timeline.log + Win32
IsWindowVisible polling (25 ms resolution).
#>
param(
    [string]$StageDir = 'C:\Users\Abir Siddiky\Desktop\NovaDrop\dist\bench',
    [string]$Label = 'before',
    [int]$Runs = 5,
    [string]$OutDir = 'C:\Users\Abir Siddiky\Desktop\NovaDrop\docs\dev',
    [switch]$SkipInternet
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class Win32Vis {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

    public static bool HasVisibleWindow(int pid) {
        bool found = false;
        EnumWindows((hwnd, _) => {
            uint p;
            GetWindowThreadProcessId(hwnd, out p);
            if ((int)p == pid && IsWindowVisible(hwnd)) {
                RECT r;
                if (GetWindowRect(hwnd, out r) && (r.Right - r.Left) > 50 && (r.Bottom - r.Top) > 50) {
                    found = true;
                    return false;
                }
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static List<int> VisiblePidsFor(int[] pids) {
        var set = new HashSet<int>(pids);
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
$cliExe    = Join-Path $StageDir 'novadrop.exe'
$labExe    = Join-Path $StageDir 'labserver.exe'

foreach ($f in @($uiExe, $daemonExe, $cliExe, $labExe)) {
    if (-not (Test-Path $f)) { throw "Missing required binary: $f" }
}

$appData     = Join-Path $env:APPDATA 'NovaDrop'
$daemonJson  = Join-Path $appData 'daemon.json'
$timelineLog = Join-Path $appData 'logs\timeline.log'
$saveDir     = Join-Path $env:TEMP "novadrop_bench_$Label"
New-Item -ItemType Directory -Force -Path $saveDir | Out-Null

$env:NOVADROP_TRACE = '1'

function Now-UnixMs {
    return [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
}

function Stop-AllNovaDrop {
    Get-Process -Name novadrop_ui,novadropd,nmhost,labserver -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 400
}

function Clear-Timeline {
    if (Test-Path $timelineLog) { Remove-Item -Force $timelineLog -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Force -Path (Split-Path $timelineLog) | Out-Null
}

function Read-Timeline {
    if (-not (Test-Path $timelineLog)) { return @() }
    $out = @()
    foreach ($line in (Get-Content $timelineLog -ErrorAction SilentlyContinue)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try { $out += ($line | ConvertFrom-Json) } catch {}
    }
    return $out
}

function Get-DaemonInfo {
    $raw = Get-Content $daemonJson -Raw | ConvertFrom-Json
    return $raw
}

function Invoke-DaemonApi {
    param([string]$Method, [string]$Path, $Body = $null)
    $info = Get-DaemonInfo
    $uri = "http://127.0.0.1:$($info.port)$Path"
    $hdrs = @{ 'X-Auth-Token' = $info.token }
    if ($null -ne $Body) {
        $json = $Body | ConvertTo-Json -Depth 6 -Compress
        return Invoke-RestMethod -Method $Method -Uri $uri -Headers $hdrs -ContentType 'application/json' -Body $json -TimeoutSec 25
    }
    return Invoke-RestMethod -Method $Method -Uri $uri -Headers $hdrs -TimeoutSec 15
}

function Start-DaemonAndWait {
    Remove-Item -Force $daemonJson -ErrorAction SilentlyContinue
    $p = Start-Process -FilePath $daemonExe -ArgumentList '--no-ui-launch' -WindowStyle Hidden -PassThru
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path $daemonJson) {
            try {
                $h = Invoke-DaemonApi -Method GET -Path '/api/v1/health'
                if ($h.ok) { return $p }
            } catch {}
        }
        Start-Sleep -Milliseconds 100
    }
    throw "Daemon failed to become healthy"
}

function Wait-StandbyWarm {
    param([int]$MainUiPid, [int]$MaxWaitSec = 9)
    $deadline = (Get-Date).AddSeconds($MaxWaitSec)
    while ((Get-Date) -lt $deadline) {
        $others = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $MainUiPid })
        if ($others.Count -gt 0) {
            $evs = Read-Timeline | Where-Object { $_.stage -eq 'ws_connected' -and $_.extra -and $_.extra.standby -eq $true }
            if ($evs) {
                Start-Sleep -Milliseconds 200
                return $true
            }
        }
        Start-Sleep -Milliseconds 150
    }
    return $false
}

function Start-MainUI {
    param([switch]$Minimized)
    $argList = @()
    if ($Minimized) { $argList += '--minimized' }
    $p = if ($argList.Count -gt 0) {
        Start-Process -FilePath $uiExe -ArgumentList $argList -PassThru
    } else {
        Start-Process -FilePath $uiExe -PassThru
    }
    # Wait until main UI connects (or up to 6s)
    $deadline = (Get-Date).AddSeconds(6)
    while ((Get-Date) -lt $deadline) {
        if (-not $Minimized -and [Win32Vis]::HasVisibleWindow($p.Id)) {
            Start-Sleep -Milliseconds 600
            return $p
        }
        Start-Sleep -Milliseconds 100
    }
    Start-Sleep -Milliseconds 1000
    return $p
}

function Wait-ForWindowShown {
    param([string]$DownloadId, [int]$MainUiPid, [long]$SinceMs, [int]$TimeoutMs = 15000)
    $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
    $childPid = 0
    $osVisMs = 0L
    while ((Get-Date) -lt $deadline) {
        $ev = Read-Timeline | Where-Object { $_.tsMs -ge $SinceMs -and $_.id -eq $DownloadId }
        $shown = $ev | Where-Object { $_.stage -eq 'window_shown' } | Select-Object -First 1
        $spawnRet = $ev | Where-Object { $_.stage -eq 'spawn_returned' } | Select-Object -First 1
        if ($spawnRet -and $spawnRet.extra -and $spawnRet.extra.pid) {
            $childPid = [int]$spawnRet.extra.pid
        }
        if ($childPid -gt 0 -and $osVisMs -eq 0 -and [Win32Vis]::HasVisibleWindow($childPid)) {
            $osVisMs = Now-UnixMs
        }
        # Also detect standby reuse (any visible novadrop_ui other than MainUiPid)
        if ($osVisMs -eq 0) {
            $others = @(Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $MainUiPid } | Select-Object -ExpandProperty Id)
            if ($others.Count -gt 0) {
                $vis = [Win32Vis]::VisiblePidsFor($others)
                if ($vis.Count -gt 0) {
                    $childPid = $vis[0]
                    $osVisMs = Now-UnixMs
                }
            }
        }
        if ($shown) {
            Start-Sleep -Milliseconds 150
            return [pscustomobject]@{
                ShownMs  = [long]$shown.tsMs
                OsVisMs  = if ($osVisMs -gt 0) { $osVisMs } else { [long]$shown.tsMs }
                ChildPid = $childPid
                Events   = (Read-Timeline | Where-Object { $_.tsMs -ge $SinceMs })
            }
        }
        Start-Sleep -Milliseconds 25
    }
    return [pscustomobject]@{
        ShownMs  = 0L
        OsVisMs  = $osVisMs
        ChildPid = $childPid
        Events   = (Read-Timeline | Where-Object { $_.tsMs -ge $SinceMs })
    }
}

function Cleanup-Download {
    param([string]$DownloadId, [int]$MainUiPid)
    if (-not [string]::IsNullOrEmpty($DownloadId)) {
        try { Invoke-DaemonApi -Method POST -Path "/api/v1/downloads/$DownloadId/cancel" | Out-Null } catch {}
        Start-Sleep -Milliseconds 250
        try { Invoke-DaemonApi -Method DELETE -Path "/api/v1/downloads/$DownloadId?deleteFile=true" | Out-Null } catch {}
    }
    # Close any open progress child windows (keep main UI and standby if running)
    Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Where-Object {
        $_.Id -ne $MainUiPid -and [Win32Vis]::HasVisibleWindow($_.Id)
    } | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 300
}

function Get-Stats {
    param([double[]]$Values)
    $valid = @($Values | Where-Object { $_ -ge 0 } | Sort-Object)
    if ($valid.Count -eq 0) { return [pscustomobject]@{ Min = -1; Med = -1; Max = -1; Count = 0 } }
    $mid = [int][math]::Floor($valid.Count / 2)
    $med = if ($valid.Count % 2 -eq 1) { $valid[$mid] } else { ($valid[$mid - 1] + $valid[$mid]) / 2.0 }
    return [pscustomobject]@{
        Min   = [math]::Round($valid[0], 0)
        Med   = [math]::Round($med, 0)
        Max   = [math]::Round($valid[$valid.Count - 1], 0)
        Count = $valid.Count
    }
}

$allRows = New-Object System.Collections.Generic.List[object]

function Record-Row {
    param([string]$Scenario, [int]$RunIdx, [string]$Metric, [double]$Ms)
    $allRows.Add([pscustomobject]@{
        Label    = $Label
        Scenario = $Scenario
        Run      = $RunIdx
        Metric   = $Metric
        Ms       = [math]::Round($Ms, 1)
    }) | Out-Null
}

$runTag = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
# Start deterministic labserver on a free loopback port (2 MiB/s so downloads stay active during cancel)
Stop-AllNovaDrop
$labPort = 18942
$labProc = Start-Process -FilePath $labExe -ArgumentList "-port","$labPort","-bytes-per-sec","2097152" -WindowStyle Hidden -PassThru
Start-Sleep -Milliseconds 600

try {
    # =========================================================================
    # PART 1: Isolated child startup (--progress fake-id) x $Runs + --capture
    # =========================================================================
    Write-Output "=== PART 1: ISOLATED CHILD STARTUP (--progress fake-id) ==="
    $dProc = Start-DaemonAndWait
    for ($i = 1; $i -le $Runs; $i++) {
        Clear-Timeline
        $fakeId = "fake-bench-$i"
        $tCreate = Now-UnixMs
        $cp = Start-Process -FilePath $uiExe -ArgumentList '--progress', $fakeId, '--cascade', '0' -PassThru
        $osVisMs = 0L
        $deadline = (Get-Date).AddSeconds(15)
        while ((Get-Date) -lt $deadline) {
            if ($cp.HasExited) { break }
            if ([Win32Vis]::HasVisibleWindow($cp.Id)) {
                $osVisMs = Now-UnixMs
                break
            }
            Start-Sleep -Milliseconds 20
        }
        Start-Sleep -Milliseconds 300
        $rssMB = 0.0
        try {
            $cp.Refresh()
            $rssMB = [math]::Round($cp.WorkingSet64 / 1MB, 1)
        } catch {}
        $evs = Read-Timeline | Where-Object { $_.id -eq $fakeId }
        $tMain  = ($evs | Where-Object { $_.stage -eq 'main_entered' } | Select-Object -First 1).tsMs
        $tRun   = ($evs | Where-Object { $_.stage -eq 'run_app_called' } | Select-Object -First 1).tsMs
        $tFrame = ($evs | Where-Object { $_.stage -eq 'first_frame_rendered' } | Select-Object -First 1).tsMs
        $tShown = ($evs | Where-Object { $_.stage -eq 'window_shown' } | Select-Object -First 1).tsMs
        $tDJson = ($evs | Where-Object { $_.stage -eq 'daemon_json_read' } | Select-Object -First 1).tsMs

        if ($tMain)  { Record-Row 'ChildFakeID' $i 'create_to_main' ($tMain - $tCreate) }
        if ($tMain -and $tFrame) { Record-Row 'ChildFakeID' $i 'main_to_first_frame' ($tFrame - $tMain) }
        if ($tFrame -and $tShown) { Record-Row 'ChildFakeID' $i 'first_frame_to_window_shown' ($tShown - $tFrame) }
        if ($tShown) { Record-Row 'ChildFakeID' $i 'create_to_window_shown' ($tShown - $tCreate) }
        if ($osVisMs -gt 0) { Record-Row 'ChildFakeID' $i 'create_to_os_visible' ($osVisMs - $tCreate) }
        if ($tDJson) { Record-Row 'ChildFakeID' $i 'main_to_daemon_json' ($tDJson - $tMain) }
        Record-Row 'ChildFakeID' $i 'idle_rss_mb' $rssMB
        Write-Output ("  Run {0}: create->main={1}ms main->frame={2}ms frame->shown={3}ms total_shown={4}ms os_vis={5}ms rss={6}MB" -f `
            $i, ($tMain-$tCreate), ($tFrame-$tMain), ($tShown-$tFrame), ($tShown-$tCreate), ($osVisMs-$tCreate), $rssMB)
        Stop-Process -Id $cp.Id -Force -ErrorAction SilentlyContinue
        try { $null = $cp.WaitForExit(3000) } catch {}
        Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 500
    }

    Write-Output "=== PART 1B: COLD/WARM --capture UI STARTUP ==="
    for ($i = 1; $i -le $Runs; $i++) {
        Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 300
        Clear-Timeline
        $tCreate = Now-UnixMs
        $cp = Start-Process -FilePath $uiExe -ArgumentList '--capture' -PassThru
        $osVisMs = 0L
        $deadline = (Get-Date).AddSeconds(15)
        while ((Get-Date) -lt $deadline) {
            if ($cp.HasExited) { break }
            if ([Win32Vis]::HasVisibleWindow($cp.Id)) {
                $osVisMs = Now-UnixMs
                break
            }
            Start-Sleep -Milliseconds 20
        }
        Start-Sleep -Milliseconds 500
        $evs = Read-Timeline | Where-Object { $_.proc -eq 'capture_ui' }
        $tMain  = ($evs | Where-Object { $_.stage -eq 'main_entered' } | Select-Object -First 1).tsMs
        $tFrame = ($evs | Where-Object { $_.stage -eq 'first_frame_rendered' } | Select-Object -First 1).tsMs
        $tShown = ($evs | Where-Object { $_.stage -eq 'window_shown' } | Select-Object -First 1).tsMs
        if ($tMain) { Record-Row 'CaptureUI' $i 'create_to_main' ($tMain - $tCreate) }
        if ($tMain -and $tFrame) { Record-Row 'CaptureUI' $i 'main_to_first_frame' ($tFrame - $tMain) }
        if ($tFrame -and $tShown) { Record-Row 'CaptureUI' $i 'first_frame_to_window_shown' ($tShown - $tFrame) }
        if ($tShown) { Record-Row 'CaptureUI' $i 'create_to_window_shown' ($tShown - $tCreate) }
        if ($osVisMs -gt 0) { Record-Row 'CaptureUI' $i 'create_to_os_visible' ($osVisMs - $tCreate) }
        Write-Output ("  Run {0}: create->main={1}ms main->frame={2}ms total_shown={3}ms os_vis={4}ms" -f `
            $i, $(if ($tMain) { $tMain-$tCreate } else { -1 }), $(if ($tMain -and $tFrame) { $tFrame-$tMain } else { -1 }), $(if ($tShown) { $tShown-$tCreate } else { -1 }), $(if ($osVisMs -gt 0) { $osVisMs-$tCreate } else { -1 }))
        Stop-Process -Id $cp.Id -Force -ErrorAction SilentlyContinue
        try { $null = $cp.WaitForExit(3000) } catch {}
        Start-Sleep -Milliseconds 500
    }

    # =========================================================================
    # Start Main UI for Scenarios A, B, C, D
    # =========================================================================
    $mainUI = Start-MainUI
    if ($Label -ne 'before') {
        $warm = Wait-StandbyWarm -MainUiPid $mainUI.Id -MaxWaitSec 10
        Write-Output "  Standby warm after startup: $warm"
        # Measure idle RSS and idle CPU% of the hidden standby process over 10s
        $standbyProc = Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $mainUI.Id } | Select-Object -First 1
        if ($standbyProc) {
            $cpu0 = $standbyProc.TotalProcessorTime.TotalMilliseconds
            $t0 = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
            Start-Sleep -Seconds 10
            $standbyProc.Refresh()
            $cpu1 = $standbyProc.TotalProcessorTime.TotalMilliseconds
            $t1 = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
            $idleRssMB = [math]::Round($standbyProc.WorkingSet64 / 1MB, 1)
            $idleCpuPct = [math]::Round((($cpu1 - $cpu0) / [math]::Max(1, ($t1 - $t0))) * 100.0, 2)
            Record-Row 'StandbyIdle' 1 'idle_rss_mb' $idleRssMB
            Record-Row 'StandbyIdle' 1 'idle_cpu_pct' $idleCpuPct
            Write-Output ("  Standby Idle (10s): PID={0} RSS={1}MB CPU={2}%" -f $standbyProc.Id, $idleRssMB, $idleCpuPct)
        }
    } else {
        Start-Sleep -Seconds 4
    }

    # Helper to extract per-download stage metrics relative to $tStart
    function Record-DownloadTimeline {
        param([string]$Scenario, [int]$RunIdx, [long]$tStart, [string]$DownloadId, $WaitRes)
        $evs = $WaitRes.Events
        $byStage = @{}
        foreach ($e in $evs) {
            if ($e.id -eq $DownloadId -or [string]::IsNullOrEmpty($e.id)) {
                if (-not $byStage.ContainsKey($e.stage)) {
                    $byStage[$e.stage] = [long]$e.tsMs
                }
            }
        }
        $wantStages = @(
            'post_downloads_recv','probe_start','probe_done','record_created',
            'added_event_published','ws_event_received','main_table_row_added',
            'spawn_called','spawn_returned','main_entered','first_frame_rendered',
            'window_shown','first_data_rendered','first_segment_first_byte',
            'first_progress_event_published'
        )
        foreach ($st in $wantStages) {
            if ($byStage.ContainsKey($st)) {
                $delta = $byStage[$st] - $tStart
                if ($delta -ge 0) {
                    Record-Row $Scenario $RunIdx "start_to_$st" $delta
                }
            }
        }
        if ($WaitRes.OsVisMs -gt 0) {
            Record-Row $Scenario $RunIdx 'start_to_os_visible' ($WaitRes.OsVisMs - $tStart)
        }
        $shownDelta = if ($byStage.ContainsKey('window_shown')) { $byStage['window_shown'] - $tStart } else { -1 }
        $rowDelta   = if ($byStage.ContainsKey('main_table_row_added')) { $byStage['main_table_row_added'] - $tStart } else { -1 }
        $fbDelta    = if ($byStage.ContainsKey('first_segment_first_byte')) { $byStage['first_segment_first_byte'] - $tStart } else { -1 }
        if ($Scenario -eq 'A_Local300MB' -and $RunIdx -eq 1) {
            Write-Output "    [DETAIL A Run 1 timeline]:"
            foreach ($st in $wantStages) {
                if ($byStage.ContainsKey($st)) {
                    Write-Output ("      +{0,5}ms  {1}" -f ($byStage[$st] - $tStart), $st)
                }
            }
        }
    }

    # --- SCENARIO A: Localhost 300 MB (Add URL / POST /downloads showProgress=true) ---
    Write-Output "=== SCENARIO A: Localhost 300 MB (labserver) ==="
    for ($i = 1; $i -le $Runs; $i++) {
        Clear-Timeline
        $tStart = Now-UnixMs
        $res = Invoke-DaemonApi -Method POST -Path '/api/v1/downloads' -Body @{
            url            = "http://127.0.0.1:$labPort/file/300/scenA-$i.bin"
            savePath       = $saveDir
            maxConns       = 4
            startNow       = $true
            allowDuplicate = $true
            showProgress   = $true
        }
        $wait = Wait-ForWindowShown -DownloadId $res.id -MainUiPid $mainUI.Id -SinceMs $tStart
        Record-DownloadTimeline -Scenario 'A_Local300MB' -RunIdx $i -tStart $tStart -DownloadId $res.id -WaitRes $wait
        Cleanup-Download -DownloadId $res.id -MainUiPid $mainUI.Id
        if ($Label -ne 'before') { $null = Wait-StandbyWarm -MainUiPid $mainUI.Id -MaxWaitSec 9 } else { Start-Sleep -Seconds 3 }
    }

    # --- SCENARIO B: Real Internet Linux Mint ISO ---
    if (-not $SkipInternet) {
        Write-Output "=== SCENARIO B: Real Internet (Linux Mint 22.3 ISO) ==="
        $mintUrl = 'https://pub.linuxmint.io/stable/22.3/linuxmint-22.3-cinnamon-64bit.iso'
        for ($i = 1; $i -le $Runs; $i++) {
            Clear-Timeline
            $tStart = Now-UnixMs
            $res = Invoke-DaemonApi -Method POST -Path '/api/v1/downloads' -Body @{
                url            = $mintUrl
                savePath       = $saveDir
                maxConns       = 4
                startNow       = $true
                allowDuplicate = $true
                showProgress   = $true
            }
            $wait = Wait-ForWindowShown -DownloadId $res.id -MainUiPid $mainUI.Id -SinceMs $tStart -TimeoutMs 20000
            Record-DownloadTimeline -Scenario 'B_InternetISO' -RunIdx $i -tStart $tStart -DownloadId $res.id -WaitRes $wait
            Cleanup-Download -DownloadId $res.id -MainUiPid $mainUI.Id
            Get-ChildItem $saveDir -Filter 'linuxmint*' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
            if ($Label -ne 'before') { $null = Wait-StandbyWarm -MainUiPid $mainUI.Id -MaxWaitSec 9 } else { Start-Sleep -Seconds 3 }
        }
    }

    # --- SCENARIO C: Browser Capture flow (POST /capture -> UI capture dialog -> Start) ---
    Write-Output "=== SCENARIO C: Browser Capture Flow ==="
    for ($i = 1; $i -le $Runs; $i++) {
        Clear-Timeline
        $tCap = Now-UnixMs
        $capRes = Invoke-DaemonApi -Method POST -Path '/api/v1/capture' -Body @{
            url      = "http://127.0.0.1:$labPort/file/300/scenC-$i.zip"
            fileName = "scenC-$i.zip"
            size     = 314572800
            source   = 'browser'
        }
        # Wait for capture_dialog_shown
        $dlDead = (Get-Date).AddSeconds(6)
        $capShownMs = 0L
        while ((Get-Date) -lt $dlDead) {
            $e = Read-Timeline | Where-Object { $_.stage -eq 'capture_dialog_shown' } | Select-Object -First 1
            if ($e) { $capShownMs = [long]$e.tsMs; break }
            Start-Sleep -Milliseconds 25
        }
        if ($capShownMs -gt 0) { Record-Row 'C_BrowserCapture' $i 'capture_to_dialog_shown' ($capShownMs - $tCap) }
        # Simulate user clicking Start Download (POST /downloads with showProgress=true + close dialog via Escape)
        $tStart = Now-UnixMs
        $res = Invoke-DaemonApi -Method POST -Path '/api/v1/downloads' -Body @{
            url            = "http://127.0.0.1:$labPort/file/300/scenC-$i.zip"
            fileName       = "scenC-$i.zip"
            savePath       = $saveDir
            maxConns       = 4
            startNow       = $true
            allowDuplicate = $true
            showProgress   = $true
        }
        $wait = Wait-ForWindowShown -DownloadId $res.id -MainUiPid $mainUI.Id -SinceMs $tStart
        Record-DownloadTimeline -Scenario 'C_BrowserCapture' -RunIdx $i -tStart $tStart -DownloadId $res.id -WaitRes $wait
        Cleanup-Download -DownloadId $res.id -MainUiPid $mainUI.Id
        # Dismiss open capture dialog cleanly by restarting mainUI if needed
        Start-Sleep -Seconds 3
    }

    # Restart main UI cleanly after Scenario C dialogs
    Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
    Clear-Timeline
    $mainUI = Start-MainUI
    if ($Label -ne 'before') { $null = Wait-StandbyWarm -MainUiPid $mainUI.Id -MaxWaitSec 10 } else { Start-Sleep -Seconds 4 }

    # --- SCENARIO D: CLI novadrop add ---
    Write-Output "=== SCENARIO D: CLI novadrop add ==="
    for ($i = 1; $i -le $Runs; $i++) {
        Clear-Timeline
        $tStart = Now-UnixMs
        $cliOut = & $cliExe add "http://127.0.0.1:$labPort/file/300/scenD-$runTag-$i.bin" --out $saveDir 2>&1
        $evsNow = Read-Timeline | Where-Object { $_.tsMs -ge $tStart -and $_.stage -eq 'record_created' } | Select-Object -First 1
        $dlId = if ($evsNow) { $evsNow.id } else { '' }
        if (-not $dlId) {
            $list = Invoke-DaemonApi -Method GET -Path '/api/v1/downloads'
            $dlId = ($list | Sort-Object createdAt -Descending | Select-Object -First 1).id
        }
        $wait = Wait-ForWindowShown -DownloadId $dlId -MainUiPid $mainUI.Id -SinceMs $tStart
        Record-DownloadTimeline -Scenario 'D_CLIAdd' -RunIdx $i -tStart $tStart -DownloadId $dlId -WaitRes $wait
        Cleanup-Download -DownloadId $dlId -MainUiPid $mainUI.Id
        if ($Label -ne 'before') { $null = Wait-StandbyWarm -MainUiPid $mainUI.Id -MaxWaitSec 9 } else { Start-Sleep -Seconds 3 }
    }

    # --- SCENARIO E: Cold Start (fresh daemon + fresh main UI, 1st vs 2nd download) ---
    Write-Output "=== SCENARIO E: Cold App+Daemon First Download vs Warm Second ==="
    for ($i = 1; $i -le $Runs; $i++) {
        Stop-Process -Id $mainUI.Id -Force -ErrorAction SilentlyContinue
        Get-Process -Name novadrop_ui,novadropd -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 400
        $dProc = Start-DaemonAndWait
        $mainUI = Start-MainUI
        # Immediate first download right after cold start (no 4s idle wait!)
        Clear-Timeline
        $tStart1 = Now-UnixMs
        $res1 = Invoke-DaemonApi -Method POST -Path '/api/v1/downloads' -Body @{
            url            = "http://127.0.0.1:$labPort/file/300/scenE-cold-$i.bin"
            savePath       = $saveDir
            maxConns       = 4
            startNow       = $true
            allowDuplicate = $true
            showProgress   = $true
        }
        $wait1 = Wait-ForWindowShown -DownloadId $res1.id -MainUiPid $mainUI.Id -SinceMs $tStart1
        Record-DownloadTimeline -Scenario 'E_ColdFirst' -RunIdx $i -tStart $tStart1 -DownloadId $res1.id -WaitRes $wait1
        Cleanup-Download -DownloadId $res1.id -MainUiPid $mainUI.Id
        if ($Label -ne 'before') { $null = Wait-StandbyWarm -MainUiPid $mainUI.Id -MaxWaitSec 10 } else { Start-Sleep -Seconds 4 }

        Clear-Timeline
        $tStart2 = Now-UnixMs
        $res2 = Invoke-DaemonApi -Method POST -Path '/api/v1/downloads' -Body @{
            url            = "http://127.0.0.1:$labPort/file/300/scenE-warm-$i.bin"
            savePath       = $saveDir
            maxConns       = 4
            startNow       = $true
            allowDuplicate = $true
            showProgress   = $true
        }
        $wait2 = Wait-ForWindowShown -DownloadId $res2.id -MainUiPid $mainUI.Id -SinceMs $tStart2
        Record-DownloadTimeline -Scenario 'E_WarmSecond' -RunIdx $i -tStart $tStart2 -DownloadId $res2.id -WaitRes $wait2
        Cleanup-Download -DownloadId $res2.id -MainUiPid $mainUI.Id
    }

    # --- SCENARIO F: Main window minimized to tray ---
    Write-Output "=== SCENARIO F: Main Window Minimized to Tray ==="
    Get-Process -Name novadrop_ui -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 400
    Clear-Timeline
    $mainUI = Start-MainUI -Minimized
    if ($Label -ne 'before') { $null = Wait-StandbyWarm -MainUiPid $mainUI.Id -MaxWaitSec 10 } else { Start-Sleep -Seconds 4 }
    for ($i = 1; $i -le $Runs; $i++) {
        Clear-Timeline
        $tStart = Now-UnixMs
        $res = Invoke-DaemonApi -Method POST -Path '/api/v1/downloads' -Body @{
            url            = "http://127.0.0.1:$labPort/file/300/scenF-$i.bin"
            savePath       = $saveDir
            maxConns       = 4
            startNow       = $true
            allowDuplicate = $true
            showProgress   = $true
        }
        $wait = Wait-ForWindowShown -DownloadId $res.id -MainUiPid $mainUI.Id -SinceMs $tStart
        Record-DownloadTimeline -Scenario 'F_TrayMinimized' -RunIdx $i -tStart $tStart -DownloadId $res.id -WaitRes $wait
        Cleanup-Download -DownloadId $res.id -MainUiPid $mainUI.Id
        if ($Label -ne 'before') { $null = Wait-StandbyWarm -MainUiPid $mainUI.Id -MaxWaitSec 9 } else { Start-Sleep -Seconds 3 }
    }
} finally {
    Stop-AllNovaDrop
    Remove-Item -Recurse -Force $saveDir -ErrorAction SilentlyContinue
}

# Export CSV
$csvPath = Join-Path $OutDir "progress-delay-$Label.csv"
$allRows | Export-Csv -NoTypeInformation -Path $csvPath

# Summarize min / median / max per Scenario + Metric
$mdLines = New-Object System.Collections.Generic.List[string]
$mdLines.Add("# Progress Window Startup Latency ($Label)")
$mdLines.Add("")
$mdLines.Add("Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz') | Runs per scenario: $Runs")
$mdLines.Add("")
$mdLines.Add("| Scenario | Metric | Min (ms) | Median (ms) | Max (ms) | N |")
$mdLines.Add("| :--- | :--- | ---: | ---: | ---: | ---: |")

$groups = $allRows | Group-Object Scenario, Metric | Sort-Object Name
foreach ($g in $groups) {
    $parts = $g.Name -split ', '
    $vals = @($g.Group | ForEach-Object { [double]$_.Ms })
    $st = Get-Stats $vals
    $mdLines.Add(("| {0} | {1} | {2} | {3} | {4} | {5} |" -f $parts[0], $parts[1], $st.Min, $st.Med, $st.Max, $st.Count))
}

$mdPath = Join-Path $OutDir "progress-delay-$Label.md"
$mdLines | Out-File -FilePath $mdPath -Encoding utf8
Write-Output "=== SUMMARY WRITTEN TO $mdPath AND $csvPath ==="
$mdLines | ForEach-Object { Write-Output $_ }

# Startup timing harness (V1.0.3).
# Launches its own instance with its own -appdata, tracks that PID only,
# prints STARTUPTRACE marks and a per-run summary (with median).
#
# usage:
#   pwsh -File tests/v103/trace_startup.ps1 -Exe out\rel64\SumatraPDF-Plus.exe -Pdf testdata\cap-engineering\perf-500p.pdf -Runs 5 -Tag opt
#   pwsh -File tests/v103/trace_startup.ps1 -Exe out\rel64\SumatraPDF-Plus.exe -Pdf testdata\cap-engineering\perf-500p.pdf -Runs 5 -Tag base -KeepHomeTab
param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [string]$Pdf = '',
    [int]$Runs = 3,
    [string]$Tag = 'run',
    [int]$SettleMs = 5000,
    [switch]$KeepHomeTab,
    [switch]$EarlyFrame
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Exe = (Resolve-Path -LiteralPath $Exe).Path
$OutDir = Join-Path $Root 'build-logs'
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$env:SUMATRA_TEST_STARTUP_TRACE = '1'
$env:SUMATRA_TEST_LOG_RENDER = '1'
if ($KeepHomeTab) { $env:SUMATRA_TEST_KEEP_HOME_TAB = '1' } else { Remove-Item Env:SUMATRA_TEST_KEEP_HOME_TAB -ErrorAction SilentlyContinue }
if ($EarlyFrame) { $env:SUMATRA_TEST_FRAME_CHANGE_EARLY = '1' } else { Remove-Item Env:SUMATRA_TEST_FRAME_CHANGE_EARLY -ErrorAction SilentlyContinue }

$summary = @()

for ($i = 1; $i -le $Runs; $i++) {
    $ad = Join-Path $OutDir ("trace-" + $Tag + "-$i-appdata")
    # keep the automatic update check out of the test run (it steals focus / shows a window)
    Set-Content -LiteralPath (Join-Path $ad 'SumatraPDF-settings.txt') -Value 'CheckForUpdates = false' -Encoding utf8
    $log = Join-Path $OutDir ("trace-" + $Tag + "-$i.log")
    if (Test-Path $ad) { Remove-Item $ad -Recurse -Force }
    if (Test-Path $log) { Remove-Item $log -Force }
    $args = @('-appdata', $ad, '-log-to-file', $log)
    if ($Pdf) { $args += (Resolve-Path -LiteralPath $Pdf).Path }
    $p = Start-Process -FilePath $Exe -ArgumentList $args -PassThru
    $thePid = $p.Id
    Start-Sleep -Milliseconds $SettleMs
    # close only this instance
    $p = Get-Process -Id $thePid -ErrorAction SilentlyContinue
    if ($p) { $p.CloseMainWindow() | Out-Null; Start-Sleep -Milliseconds 800 }
    $p = Get-Process -Id $thePid -ErrorAction SilentlyContinue
    if ($p) { Stop-Process -Id $thePid -Force }
    Start-Sleep -Milliseconds 300

    $lines = Select-String -Path $log -Pattern 'STARTUPTRACE' | ForEach-Object { $_.Line }
    $marks = @{}
    foreach ($l in $lines) {
        if ($l -match 'STARTUPTRACE (\d+) ms (.*)') { $marks[$Matches[2].Trim()] = [int]$Matches[1] }
    }
    Write-Output ("=== {0} run {1} ===" -f $Tag, $i)
    foreach ($k in ($marks.Keys | Sort-Object { $marks[$_] })) { Write-Output ("  {0,6} ms  {1}" -f $marks[$k], $k) }
    $summary += [pscustomobject]@{
        run           = $i
        firstPaint    = $marks['first-viewport-paint']
        windowEnd     = $marks['window-create-end']
        toolbar       = $marks['create-toolbar-done']
        casmw         = $marks['casmw-toolbar-sidebar-done']
        homeTab       = $marks['casmw-home-tab-done']
        updateUi      = $marks['plt-update-ui-done']
        relayoutFrame = $marks['smw-relayout-frame-done']
        dpi           = $marks['smw-dpi-refresh-done']
        loadFinish    = $marks['load-finish']
        firstRender   = $marks['first-render-done']
    }
}

Write-Output ''
Write-Output ("--- summary {0} ---" -f $Tag)
$summary | Format-Table -Auto | Out-String | Write-Output

# median of every column that has values (single run repeats are not used)
$props = 'firstPaint','windowEnd','toolbar','casmw','homeTab','updateUi','loadFinish','firstRender','dpi','relayoutFrame'
Write-Output ("--- median {0} ({1} runs) ---" -f $Tag, $Runs)
foreach ($p in $props) {
    $vals = @($summary | ForEach-Object { $_.$p } | Where-Object { $_ } | Sort-Object)
    if ($vals.Count -lt 3) { continue }
    $med = $vals[[int][math]::Floor($vals.Count / 2)]
    Write-Output ("  {0,-14} median {1,6}   min {2,6}   max {3,6}   n {4}" -f $p, $med, $vals[0], $vals[$vals.Count - 1], $vals.Count)
}

param([string]$pdf = '', [string]$tag = 'run', [int]$runs = 3, [int]$settleMs = 4000, [string]$exe = '')
# V1.0.3: no hardcoded checkout path, no killing other instances.
# Every run gets its own -appdata dir and we only ever act on the PID we started.
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $exe) { $exe = Join-Path $root 'out\dbg64\SumatraPDF-Plus.exe' }
$exe = (Resolve-Path -LiteralPath $exe).Path
$outDir = Join-Path $root 'build-logs'
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

$env:SUMATRA_TEST_STARTUP_TRACE = '1'
$env:SUMATRA_TEST_LOG_RENDER = '1'

for ($i = 1; $i -le $runs; $i++) {
    $ad = Join-Path $env:TEMP ("t3-" + $tag + "-$i-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $ad -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $ad 'SumatraPDF-settings.txt') -Value 'CheckForUpdates = false' -Encoding utf8
    $log = Join-Path $outDir ("trace-" + $tag + "-$i.log")
    if (Test-Path $log) { Remove-Item $log -Force }

    $a = @('-appdata', $ad, '-log-to-file', $log)
    if ($pdf) { $a += (Resolve-Path -LiteralPath $pdf).Path }
    $p = Start-Process -FilePath $exe -ArgumentList $a -PassThru
    $thePid = $p.Id
    Start-Sleep -Milliseconds $settleMs
    $p = Get-Process -Id $thePid -ErrorAction SilentlyContinue
    if ($p) { $p.CloseMainWindow() | Out-Null; Start-Sleep -Milliseconds 800 }
    $p = Get-Process -Id $thePid -ErrorAction SilentlyContinue
    if ($p) { Stop-Process -Id $thePid -Force }
    Start-Sleep -Milliseconds 400

    Write-Output ("=== " + $tag + " run " + $i + " ===")
    if (Test-Path $log) {
        Select-String -Path $log -Pattern 'STARTUPTRACE|RenderPage took' | ForEach-Object { $_.Line }
    } else {
        Write-Output "  (no log produced)"
    }
}

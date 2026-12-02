param([string]$pdf = '', [string]$tag = 'run', [int]$runs = 3, [int]$settleMs = 4000)
$root = 'F:\AI\sumatrapdf-plus-dev'
$exe = Join-Path $root 'out\dbg64\SumatraPDF-Plus.exe'
$env:SUMATRA_TEST_STARTUP_TRACE = '1'
$env:SUMATRA_TEST_LOG_RENDER = '1'
for ($i = 1; $i -le $runs; $i++) {
    Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force -Confirm:$false
    Start-Sleep -Milliseconds 600
    $ad = Join-Path $root ("build-logs\t3-" + $tag + "-$i")
    $log = Join-Path $root ("build-logs\trace-" + $tag + "-$i.log")
    if (Test-Path $ad) { Remove-Item $ad -Recurse -Force -Confirm:$false }
    if (Test-Path $log) { Remove-Item $log -Force -Confirm:$false }
    $a = @('-appdata', $ad, '-log-to-file', $log)
    if ($pdf) { $a += $pdf }
    Start-Process $exe -ArgumentList $a
    Start-Sleep -Milliseconds $settleMs
    Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force -Confirm:$false
    Start-Sleep -Milliseconds 400
    Write-Output ("=== " + $tag + " run " + $i + " ===")
    Select-String -Path $log -Pattern 'STARTUPTRACE|RenderPage took' | ForEach-Object { $_.Line }
}
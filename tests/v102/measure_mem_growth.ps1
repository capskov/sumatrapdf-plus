param(
    [string]$exe = 'F:\AI\sumatrapdf-plus-dev\out\dbg64\SumatraPDF-Plus.exe',
    [string]$pdf = 'F:\AI\sumatrapdf-plus-dev\testdata\cap-engineering\perf-500p.pdf',
    [string]$tag = 'mem',
    [int[]]$batches = @(32, 32, 64, 128),
    [int]$idleSec = 6,
    [switch]$varyPages,
    [switch]$closeDocAtEnd
)
$root = 'F:\AI\sumatrapdf-plus-dev'
Add-Type -Namespace Win -Name Nat -MemberDefinition @'
[DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr h, uint flags);
'@
function Sample($p, $label) {
    $p.Refresh()
    if ($p.HasExited) { "$label EXITED"; return }
    $gdi = [Win.Nat]::GetGuiResources($p.Handle, 0)
    $user = [Win.Nat]::GetGuiResources($p.Handle, 1)
    $priv = [math]::Round($p.PrivateMemorySize64 / 1MB, 2)
    $ws = [math]::Round($p.WorkingSet64 / 1MB, 2)
    "$label priv_mb=$priv ws_mb=$ws handles=$($p.HandleCount) gdi=$gdi user=$user"
}
Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force -Confirm:$false
Start-Sleep -Milliseconds 600
$ad = Join-Path $root ("build-logs\mem-" + $tag)
$log = Join-Path $root ("build-logs\mem-" + $tag + ".log")
if (Test-Path $ad) { Remove-Item $ad -Recurse -Force -Confirm:$false }
if (Test-Path $log) { Remove-Item $log -Force -Confirm:$false }
$env:SUMATRA_TEST_MEM_TRACE = '1'
$p = Start-Process $exe -ArgumentList @('-appdata', $ad, '-log-to-file', $log, $pdf) -PassThru
Start-Sleep -Seconds 6
Sample $p 'baseline'
$total = 0
$page = 1
foreach ($b in $batches) {
    for ($i = 0; $i -lt $b; $i++) {
        & (Join-Path $root 'tests\v102\ui_smoke.ps1') -action cmd -cmd 511 | Out-Null
        Start-Sleep -Milliseconds 120
        if ($varyPages -and ($i % 8 -eq 7)) {
            $page += 1
            & (Join-Path $root 'tests\v102\ui_smoke.ps1') -action goto -arg "$page" | Out-Null
            Start-Sleep -Milliseconds 120
        }
    }
    $total += $b
    Start-Sleep -Milliseconds 800
    Sample $p ("after_edit_$total")
}
Start-Sleep -Seconds $idleSec
Sample $p ("idle_${idleSec}s")
if ($closeDocAtEnd) {
    & (Join-Path $root 'tests\v102\ui_smoke.ps1') -action cmd -cmd 203 | Out-Null  # CmdCloseFile
    Start-Sleep -Seconds 3
    Sample $p 'after_close_doc'
}
Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force -Confirm:$false
Start-Sleep -Milliseconds 400
"--- MEMTRACE ---"
Select-String -Path $log -Pattern 'MEMTRACE' | ForEach-Object { $_.Line } | Select-Object -First 6
"..."
Select-String -Path $log -Pattern 'MEMTRACE' | ForEach-Object { $_.Line } | Select-Object -Last 6
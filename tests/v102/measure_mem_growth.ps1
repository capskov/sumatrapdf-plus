param(
    [string]$exe = '',
    [string]$pdf = '',
    [string]$tag = 'mem',
    [int[]]$batches = @(32, 32, 64, 128),
    [int]$idleSec = 6,
    [switch]$varyPages,
    [switch]$closeDocAtEnd
)
# V1.0.3: no hardcoded checkout path, no "kill every SumatraPDF-Plus" sweep.
# The run owns its own -appdata dir and only ever touches the PID it started.
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $exe) { $exe = Join-Path $root 'out\rel64\SumatraPDF-Plus.exe' }
if ($pdf) { $pdf = (Resolve-Path -LiteralPath $pdf).Path } else { $pdf = Join-Path $root 'testdata\cap-engineering\stress-200.pdf' }
$exe = (Resolve-Path -LiteralPath $exe).Path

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

$ad = Join-Path $env:TEMP ("mem-" + $tag + "-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $ad -Force | Out-Null
Set-Content -LiteralPath (Join-Path $ad 'SumatraPDF-settings.txt') -Value 'CheckForUpdates = false' -Encoding utf8
$log = Join-Path $root ("build-logs\mem-" + $tag + ".log")
if (Test-Path $log) { Remove-Item $log -Force }
$env:SUMATRA_TEST_MEM_TRACE = '1'
$p = Start-Process -FilePath $exe -ArgumentList @('-appdata', $ad, '-log-to-file', $log, $pdf) -PassThru
$thePid = $p.Id
Start-Sleep -Seconds 6
Sample $p 'baseline'
$total = 0
$page = 1
foreach ($b in $batches) {
    for ($i = 0; $i -lt $b; $i++) {
        & (Join-Path $root 'tests\v102\ui_smoke.ps1') -action cmd -cmd 511 -procId $thePid | Out-Null
        Start-Sleep -Milliseconds 120
        if ($varyPages -and ($i % 8 -eq 7)) {
            $page += 1
            & (Join-Path $root 'tests\v102\ui_smoke.ps1') -action goto -arg "$page" -procId $thePid | Out-Null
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
    & (Join-Path $root 'tests\v102\ui_smoke.ps1') -action cmd -cmd 203 -procId $thePid | Out-Null  # CmdCloseFile
    Start-Sleep -Seconds 3
    Sample $p 'after_close_doc'
}
$p = Get-Process -Id $thePid -ErrorAction SilentlyContinue
if ($p) { Stop-Process -Id $thePid -Force }
Start-Sleep -Milliseconds 400
"--- MEMTRACE ---"
Select-String -Path $log -Pattern 'MEMTRACE' | ForEach-Object { $_.Line } | Select-Object -First 6
"..."
Select-String -Path $log -Pattern 'MEMTRACE' | ForEach-Object { $_.Line } | Select-Object -Last 6

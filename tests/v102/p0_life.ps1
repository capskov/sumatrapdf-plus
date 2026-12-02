$root = "F:\AI\sumatrapdf-plus-dev"
$exe = "$root\out\dbg64\SumatraPDF-Plus.exe"
$smoke = "$root\build-logs\ui_smoke.ps1"
$t = "$root\build-logs\t2"
function KillApp { Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Milliseconds 600 }
function DismissBox {
    $k = & $smoke -action msgboxes
    $b = ($k | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
    if ($b) { & $smoke -action clickmsg -arg ("|" + $b) | Out-Null; Start-Sleep -Milliseconds 400 }
    return ($k | Select-Object -First 1)
}
function Launch($pdf, $tag) {
    KillApp
    $ad = "$root\build-logs\appdata-v102-$tag"
    Remove-Item $ad -Recurse -Force -ErrorAction SilentlyContinue
    Start-Process $exe -ArgumentList ('-appdata "' + $ad + '" -new-window "' + $pdf + '"') -PassThru | Out-Null
    Start-Sleep -Seconds 4
}

# --- L1: close during a SUCCESSFUL commit (300ms delay) ---
$env:SUMATRA_TEST_PAGEEDIT_FAIL = ""
$env:SUMATRA_TEST_PAGEEDIT_DELAY_MS = "300"
$l1 = "$t\life-success-close.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $l1 -Force
Launch $l1 "l1"
& $smoke -action cmd -cmd 512 | Out-Null
Start-Sleep -Milliseconds 100
& $smoke -action closeframe | Out-Null
Start-Sleep -Seconds 3
$alive = [bool](Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue)
"L1_ALIVE_DURING=$alive"
if ($alive) {
    # close prompt should appear (unsaved insert). cancel it.
    $k = & $smoke -action msgboxes
    "L1_BOX: $($k | Select-Object -First 1)"
    $cancel = ($k | Where-Object { $_ -match '\|Button\|取消' } | Select-Object -First 1) -replace '.*\|Button\|', ''
    if ($cancel) { & $smoke -action clickmsg -arg ("|" + $cancel) | Out-Null }
    Start-Sleep -Milliseconds 800
    & $smoke -action capture -arg "$root\build-logs\v102-l1-after-cancel.png" | Out-Null
    # save then verify
    & $smoke -action cmd -cmd 272 | Out-Null; Start-Sleep 2
    DismissBox | Out-Null
    python "$root\build-logs\check_saved.py" $l1 2>&1 | Select-Object -First 2
    KillApp
}
$env:SUMATRA_TEST_PAGEEDIT_DELAY_MS = ""

# --- L2: rapid consecutive edits (10 rotations) ---
$l2 = "$t\life-rapid.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $l2 -Force
Launch $l2 "l2"
for ($i = 0; $i -lt 10; $i++) { & $smoke -action cmd -cmd 511 | Out-Null; Start-Sleep -Milliseconds 150 }
Start-Sleep -Seconds 3
& $smoke -action cmd -cmd 272 | Out-Null; Start-Sleep 2
DismissBox | Out-Null
python "$root\build-logs\check_saved.py" $l2 2>&1 | Select-Object -First 2
KillApp

# --- L3: forced kill during edit ---
$env:SUMATRA_TEST_PAGEEDIT_DELAY_MS = "3000"
$l3 = "$t\life-kill.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $l3 -Force
$sha0 = (Get-FileHash $l3 -Algorithm SHA256).Hash
Launch $l3 "l3"
& $smoke -action cmd -cmd 512 | Out-Null
Start-Sleep -Milliseconds 500
KillApp
Start-Sleep -Milliseconds 500
"L3_SHA_UNCHANGED=$((Get-FileHash $l3 -Algorithm SHA256).Hash -eq $sha0)"
$env:SUMATRA_TEST_PAGEEDIT_DELAY_MS = ""

# --- L4: external modification with unsaved edits ---
$l4 = "$t\life-external.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $l4 -Force
$sha0 = (Get-FileHash $l4 -Algorithm SHA256).Hash
Launch $l4 "l4"
& $smoke -action cmd -cmd 511 | Out-Null; Start-Sleep 2
# external change
Copy-Item "$root\testdata\cap-engineering\p0-source.pdf" $l4 -Force
Start-Sleep -Seconds 4
$k = & $smoke -action msgboxes
"L4_BOX: $($k | Select-Object -First 1)"
& $smoke -action capture -arg "$root\build-logs\v102-l4-external.png" | Out-Null
$b = ($k | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
if ($b) { & $smoke -action clickmsg -arg ("|" + $b) | Out-Null }
Start-Sleep 1
KillApp
"DONE"
$root = "F:\AI\sumatrapdf-plus-dev"
$exe = "$root\out\dbg64\SumatraPDF-Plus.exe"
$smoke = "$root\build-logs\ui_smoke.ps1"
$t = "$root\build-logs\t2"
function KillApp { Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Milliseconds 600 }
function Launch($pdf, $tag) {
    KillApp
    $ad = "$root\build-logs\appdata-v102-$tag"
    Remove-Item $ad -Recurse -Force -ErrorAction SilentlyContinue
    Start-Process $exe -ArgumentList ('-appdata "' + $ad + '" -new-window "' + $pdf + '"') -PassThru | Out-Null
    Start-Sleep -Seconds 4
}
$env:SUMATRA_TEST_PAGEEDIT_FAIL = ""

# --- L5: tab switch blocked during edit, correct after ---
$env:SUMATRA_TEST_PAGEEDIT_DELAY_MS = "2000"
$a = "$t\tab-a.pdf"; $b = "$t\tab-b.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $a -Force
Copy-Item "$root\testdata\cap-engineering\p0-source.pdf" $b -Force
Launch $a "l5"
# open second doc via Open dialog
& $smoke -action cmd -cmd 201 | Out-Null
Start-Sleep 1
& $smoke -action opendoc -arg $b | Out-Null
Start-Sleep 3
& $smoke -action windows | Select-String FRAME
# switch to tab a (prev tab)
& $smoke -action cmd -cmd 372 | Out-Null
Start-Sleep 1
& $smoke -action cmd -cmd 511 | Out-Null   # rotate on tab a
Start-Sleep -Milliseconds 300
& $smoke -action cmd -cmd 371 | Out-Null   # try switch during edit
Start-Sleep -Milliseconds 500
& $smoke -action capture -arg "$root\build-logs\v102-l5-during.png" | Out-Null
Start-Sleep -Seconds 3
& $smoke -action capture -arg "$root\build-logs\v102-l5-after.png" | Out-Null
& $smoke -action cmd -cmd 272 | Out-Null; Start-Sleep 2
python "$root\build-logs\check_saved.py" $a 2>&1 | Select-Object -First 2
KillApp
$env:SUMATRA_TEST_PAGEEDIT_DELAY_MS = ""

# --- L6: thumbnail drag reorder then save ---
$l6 = "$t\thumb-drag.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $l6 -Force
Launch $l6 "l6"
& $smoke -action resize -arg "1000x900" | Out-Null
Start-Sleep 1
& $smoke -action capture -arg "$root\build-logs\v102-l6-before.png" | Out-Null
& $smoke -action drag -arg "100,200,100,640" | Out-Null
Start-Sleep 2
& $smoke -action capture -arg "$root\build-logs\v102-l6-after.png" | Out-Null
& $smoke -action cmd -cmd 272 | Out-Null; Start-Sleep 2
$k = & $smoke -action msgboxes
$b = ($k | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
if ($b) { & $smoke -action clickmsg -arg ("|" + $b) | Out-Null }
python "$root\build-logs\check_saved.py" $l6 2>&1 | Select-Object -First 7
KillApp
"DONE"
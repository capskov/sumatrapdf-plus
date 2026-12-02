$root = "F:\AI\sumatrapdf-plus-dev"
$exe = "$root\out\dbg64\SumatraPDF-Plus.exe"
$smoke = "$root\build-logs\ui_smoke.ps1"
$t = "$root\build-logs\t2"
Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 500
$env:SUMATRA_TEST_PAGEEDIT_FAIL = ""

# --- case 1: cancel must not touch the signed file ---
$pdf = "$t\signed-cancel.pdf"
Copy-Item "$t\real-signed.pdf" $pdf -Force
$sha0 = (Get-FileHash $pdf -Algorithm SHA256).Hash
$p = Start-Process $exe -ArgumentList ('-appdata "' + $root + '\build-logs\appdata-v102-signed1" -new-window "' + $pdf + '"') -PassThru
Start-Sleep -Seconds 4
& $smoke -action cmd -cmd 511 | Out-Null
Start-Sleep -Seconds 2
$kids = & $smoke -action msgboxes
"CASE1_BOX: $($kids | Select-Object -First 1)"
$no = ($kids | Where-Object { $_ -match '\|Button\|否' } | Select-Object -First 1) -replace '.*\|Button\|', ''
if ($no) { & $smoke -action clickmsg -arg ("|" + $no) | Out-Null } else { "CASE1_NO_BUTTON_MISSING" }
Start-Sleep -Seconds 1
& $smoke -action closeframe | Out-Null
Start-Sleep -Seconds 2
Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force
"CASE1_SHA_UNCHANGED=$((Get-FileHash $pdf -Algorithm SHA256).Hash -eq $sha0)"

# --- case 2: proceed, edit, save; signature must become invalid but file readable ---
$pdf2 = "$t\signed-edit.pdf"
Copy-Item "$t\real-signed.pdf" $pdf2 -Force
$p = Start-Process $exe -ArgumentList ('-appdata "' + $root + '\build-logs\appdata-v102-signed2" -new-window "' + $pdf2 + '"') -PassThru
Start-Sleep -Seconds 4
& $smoke -action cmd -cmd 511 | Out-Null
Start-Sleep -Seconds 2
$kids = & $smoke -action msgboxes
$yes = ($kids | Where-Object { $_ -match '\|Button\|是' } | Select-Object -First 1) -replace '.*\|Button\|', ''
if ($yes) { & $smoke -action clickmsg -arg ("|" + $yes) | Out-Null } else { "CASE2_YES_BUTTON_MISSING"; $kids }
Start-Sleep -Seconds 2
& $smoke -action cmd -cmd 272 | Out-Null
Start-Sleep -Seconds 2
$kids2 = & $smoke -action msgboxes
"CASE2_SAVE_BOX: $($kids2 | Select-Object -First 1)"
$b2 = ($kids2 | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
if ($b2) { & $smoke -action clickmsg -arg ("|" + $b2) | Out-Null }
Start-Sleep -Seconds 1
& $smoke -action closeframe | Out-Null
Start-Sleep -Seconds 1
$kids3 = & $smoke -action msgboxes
$b3 = ($kids3 | Where-Object { $_ -match '\|Button\|否' } | Select-Object -First 1) -replace '.*\|Button\|', ''
if ($b3) { & $smoke -action clickmsg -arg ("|" + $b3) | Out-Null }
Start-Sleep -Seconds 2
Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force
"CASE2_SHA_CHANGED=$((Get-FileHash $pdf2 -Algorithm SHA256).Hash -ne $sha0)"
python "$root\build-logs\check_saved.py" $pdf2 2>&1 | Select-Object -First 4
"DONE"
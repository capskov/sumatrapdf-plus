$root = "F:\AI\sumatrapdf-plus-dev"
$exe = "$root\out\dbg64\SumatraPDF-Plus.exe"
$smoke = "$root\build-logs\ui_smoke.ps1"
$t = "$root\build-logs\t2"
Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 500
$pdf = "$t\rollback-ok-edit.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $pdf -Force
$sha0 = (Get-FileHash $pdf -Algorithm SHA256).Hash
$appdata = "$root\build-logs\appdata-v102-rok2"
Remove-Item $appdata -Recurse -Force -ErrorAction SilentlyContinue
$env:SUMATRA_TEST_PAGEEDIT_FAIL = "replace_before_commit"
$p = Start-Process -FilePath $exe -ArgumentList ('-appdata "' + $appdata + '" -new-window "' + $pdf + '"') -PassThru
Start-Sleep -Seconds 4
& $smoke -action openreplace | Out-Null
& $smoke -action fillreplace -arg ("2|" + $root + "\testdata\cap-engineering\p0-source.pdf|2") | Out-Null
Start-Sleep -Seconds 2
# dismiss failure box
$kids = & $smoke -action msgboxes
$btn = ($kids | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
if ($btn) { & $smoke -action clickmsg -arg ("|" + $btn) | Out-Null }
Start-Sleep -Milliseconds 500
# normal editing must still work: rotate page 1 then save
& $smoke -action cmd -cmd 511 | Out-Null
Start-Sleep -Seconds 2
& $smoke -action cmd -cmd 272 | Out-Null
Start-Sleep -Seconds 2
$sha1 = (Get-FileHash $pdf -Algorithm SHA256).Hash
"EDIT_AFTER_CLEAN_ROLLBACK_SAVE_CHANGED=$($sha0 -ne $sha1)"
python "$root\build-logs\check_saved.py" $pdf 2>&1 | Select-Object -First 4
& $smoke -action closeframe | Out-Null
Start-Sleep -Seconds 2
Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force
"DONE"
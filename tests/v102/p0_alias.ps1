$root = "F:\AI\sumatrapdf-plus-dev"
$exe = "$root\out\dbg64\SumatraPDF-Plus.exe"
$smoke = "$root\build-logs\ui_smoke.ps1"
$t = "$root\build-logs\t2"
Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 500
$pdf = "$t\alias-orig.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $pdf -Force
$sha0 = (Get-FileHash $pdf -Algorithm SHA256).Hash
$alias = "$t\alias-different-name.pdf"
Remove-Item $alias -Force -ErrorAction SilentlyContinue
New-Item -ItemType HardLink -Path $alias -Target $pdf | Out-Null
"ALIAS_SHA0=$((Get-FileHash $alias -Algorithm SHA256).Hash -eq $sha0)"
$appdata = "$root\build-logs\appdata-v102-alias"
Remove-Item $appdata -Recurse -Force -ErrorAction SilentlyContinue
$env:SUMATRA_TEST_PAGEEDIT_FAIL = "rotate_cache_refresh"
$p = Start-Process -FilePath $exe -ArgumentList ('-appdata "' + $appdata + '" -new-window "' + $pdf + '"') -PassThru
Start-Sleep -Seconds 4
& $smoke -action cmd -cmd 511 | Out-Null
Start-Sleep -Seconds 2
$kids = & $smoke -action msgboxes
$btn = ($kids | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
if ($btn) { & $smoke -action clickmsg -arg ("|" + $btn) | Out-Null }
Start-Sleep -Milliseconds 500
# try to save-as onto the hardlink alias (different base name)
& $smoke -action cmd -cmd 273 | Out-Null
Start-Sleep -Seconds 1
& $smoke -action fillsave -arg ("另存为|$alias") | Out-Null
Start-Sleep -Seconds 2
$kids2 = & $smoke -action msgboxes
"BOX_AFTER_ALIAS_SAVE: $($kids2 | Select-Object -First 1)"
$btn2 = ($kids2 | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
if ($btn2) { & $smoke -action clickmsg -arg ("|" + $btn2) | Out-Null }
Start-Sleep -Milliseconds 500
$shaA = (Get-FileHash $alias -Algorithm SHA256).Hash
$shaO = (Get-FileHash $pdf -Algorithm SHA256).Hash
"ALIAS_UNCHANGED=$($shaA -eq $sha0) ORIG_UNCHANGED=$($shaO -eq $sha0)"
# now save-as to a genuinely new path must succeed
$copy = "$t\alias-recovery-copy.pdf"
Remove-Item $copy -Force -ErrorAction SilentlyContinue
& $smoke -action cmd -cmd 273 | Out-Null
Start-Sleep -Seconds 1
& $smoke -action fillsave -arg ("另存为|$copy") | Out-Null
Start-Sleep -Seconds 2
"RECOVERY_COPY_EXISTS=$(Test-Path $copy)"
& $smoke -action closeframe | Out-Null
Start-Sleep -Seconds 2
Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force
Remove-Item $alias -Force -ErrorAction SilentlyContinue
"DONE"
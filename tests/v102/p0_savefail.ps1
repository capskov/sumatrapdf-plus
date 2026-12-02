$root = "F:\AI\sumatrapdf-plus-dev"
$exe = "$root\out\dbg64\SumatraPDF-Plus.exe"
$smoke = "$root\build-logs\ui_smoke.ps1"
$t = "$root\build-logs\t2"
$env:SUMATRA_TEST_PAGEEDIT_FAIL = ""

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

# --- 1. readonly ---
$ro = "$t\readonly-v102.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $ro -Force
Set-ItemProperty $ro -Name IsReadOnly -Value $true
$sha0 = (Get-FileHash $ro -Algorithm SHA256).Hash
Launch $ro "ro"
& $smoke -action cmd -cmd 511 | Out-Null; Start-Sleep 2
& $smoke -action cmd -cmd 272 | Out-Null; Start-Sleep 2
"RO_BOX: $(DismissBox)"
"RO_SHA_UNCHANGED=$((Get-FileHash $ro -Algorithm SHA256).Hash -eq $sha0)"
"RO_TMP_EXISTS=$(Test-Path "$ro.sumatra-tmp")"
KillApp
Set-ItemProperty $ro -Name IsReadOnly -Value $false

# --- 2. locked file ---
$lk = "$t\locked-v102.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $lk -Force
$sha0 = (Get-FileHash $lk -Algorithm SHA256).Hash
Launch $lk "lk"
& $smoke -action cmd -cmd 512 | Out-Null; Start-Sleep 2
$fs = [System.IO.File]::Open($lk, 'Open', 'ReadWrite', 'None')
& $smoke -action cmd -cmd 272 | Out-Null; Start-Sleep 2
"LK_BOX: $(DismissBox)"
"LK_SHA_UNCHANGED=$((Get-FileHash $lk -Algorithm SHA256).Hash -eq $sha0)"
$fs.Close()
# retry via save again after release
& $smoke -action cmd -cmd 272 | Out-Null; Start-Sleep 2
DismissBox | Out-Null
"LK_RETRY_CHANGED=$((Get-FileHash $lk -Algorithm SHA256).Hash -ne $sha0)"
python "$root\build-logs\check_saved.py" $lk 2>&1 | Select-Object -First 2
KillApp

# --- 3. ACL-denied directory save-as ---
$aclDir = "$t\acl-denied"
New-Item -ItemType Directory -Force $aclDir | Out-Null
icacls $aclDir /deny "$($env:USERNAME):(OI)(CI)(W)" | Out-Null
$ac = "$t\acl-src.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $ac -Force
$sha0 = (Get-FileHash $ac -Algorithm SHA256).Hash
Launch $ac "acl"
& $smoke -action cmd -cmd 511 | Out-Null; Start-Sleep 2
& $smoke -action cmd -cmd 273 | Out-Null; Start-Sleep 1
& $smoke -action fillsave -arg ("另存为|$aclDir\out.pdf") | Out-Null; Start-Sleep 2
"ACL_BOX: $(DismissBox)"
"ACL_TARGET_EXISTS=$(Test-Path "$aclDir\out.pdf")"
"ACL_SRC_UNCHANGED=$((Get-FileHash $ac -Algorithm SHA256).Hash -eq $sha0)"
KillApp
icacls $aclDir /remove:d "$env:USERNAME" | Out-Null

# --- 4. cross-volume save-as (C:) ---
$cv = "$t\crossvol-src.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $cv -Force
$dest = "$env:TEMP\sumatra-crossvol-v102.pdf"
Remove-Item $dest -Force -ErrorAction SilentlyContinue
Launch $cv "cv"
& $smoke -action cmd -cmd 511 | Out-Null; Start-Sleep 2
& $smoke -action cmd -cmd 273 | Out-Null; Start-Sleep 1
& $smoke -action fillsave -arg ("另存为|$dest") | Out-Null; Start-Sleep 2
DismissBox | Out-Null
"CROSSVOL_EXISTS=$(Test-Path $dest)"
if (Test-Path $dest) { python "$root\build-logs\check_saved.py" $dest 2>&1 | Select-Object -First 2 }
KillApp
Remove-Item $dest -Force -ErrorAction SilentlyContinue

# --- 5. encrypted (no modify permission) ---
$enc = "$t\encrypted.pdf"
$sha0 = (Get-FileHash $enc -Algorithm SHA256).Hash
Launch $enc "enc"
& $smoke -action cmd -cmd 511 | Out-Null; Start-Sleep 2
"ENC_BOX: $(DismissBox)"
& $smoke -action cmd -cmd 272 | Out-Null; Start-Sleep 2
DismissBox | Out-Null
"ENC_SHA_UNCHANGED=$((Get-FileHash $enc -Algorithm SHA256).Hash -eq $sha0)"
KillApp
"DONE"

param([string]$scenario = "rotate_cache")

$root = "F:\AI\sumatrapdf-plus-dev"
$exe = "$root\out\dbg64\SumatraPDF-Plus.exe"
$smoke = "$root\build-logs\ui_smoke.ps1"
$t = "$root\build-logs\t2"
New-Item -ItemType Directory -Force -Path $t | Out-Null

$inject = @{
    rotate_cache   = "rotate_cache_refresh"
    blank_cache    = "blank_cache_refresh"
    edit_cache     = "edit_cache_refresh"
    replace_cache  = "replace_cache_refresh"
    apply_cache    = "apply_cache_refresh"
    order_rollback = "edit_before_commit,order_rollback_fail"
    rollback_ok    = "replace_before_commit"
}
if (-not $inject.ContainsKey($scenario)) { throw "unknown scenario $scenario" }

Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 500

$pdf = "$t\$scenario.pdf"
Copy-Item "$root\testdata\cap-engineering\p0-target.pdf" $pdf -Force
$sha0 = (Get-FileHash $pdf -Algorithm SHA256).Hash
$appdata = "$root\build-logs\appdata-v102-$scenario"
Remove-Item $appdata -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $appdata | Out-Null

$env:SUMATRA_TEST_PAGEEDIT_FAIL = $inject[$scenario]
$log = "$root\build-logs\v102-$scenario.log"
Remove-Item $log -Force -ErrorAction SilentlyContinue
$p = Start-Process -FilePath $exe -ArgumentList ('-appdata "' + $appdata + '" -log-to-file "' + $log + '" -new-window "' + $pdf + '"') -PassThru
Start-Sleep -Seconds 4

function Smoke($action, $arg = "", $cmd = 0) {
    & $smoke -action $action -arg $arg -cmd $cmd
}

# trigger the edit
switch ($scenario) {
    "rotate_cache" { Smoke cmd -cmd 511 | Out-Null }
    "blank_cache"  { Smoke cmd -cmd 512 | Out-Null }
    "edit_cache"   {
        Smoke cmd -cmd 414 | Out-Null
        Start-Sleep -Seconds 1
        Smoke filldelete "2" | Out-Null
        Start-Sleep -Milliseconds 800
        Smoke yesdelete | Out-Null
    }
    "replace_cache" {
        Smoke openreplace | Out-Null
        Smoke fillreplace ("2|" + $root + "\testdata\cap-engineering\p0-source.pdf|2") | Out-Null
    }
    "apply_cache" {
        # first replace succeeds (inject only matches apply_cache_refresh), then undo hits it
        Smoke openreplace | Out-Null
        Smoke fillreplace ("2|" + $root + "\testdata\cap-engineering\p0-source.pdf|2") | Out-Null
        Start-Sleep -Seconds 2
        Smoke cmd -cmd 506 | Out-Null
    }
    "order_rollback" {
        Smoke cmd -cmd 414 | Out-Null
        Start-Sleep -Seconds 1
        Smoke filldelete "2" | Out-Null
        Start-Sleep -Milliseconds 800
        Smoke yesdelete | Out-Null
    }
    "rollback_ok" {
        Smoke openreplace | Out-Null
        Smoke fillreplace ("2|" + $root + "\testdata\cap-engineering\p0-source.pdf|2") | Out-Null
    }
}
Start-Sleep -Seconds 2

# dismiss any warning box
$boxes = Smoke msgboxes
"BOXES: $boxes"
if ($boxes[0] -match 'msgbox=(\d+)' -and $Matches[1] -ne '0') {
    $kids = Smoke msgboxes
    $btnText = ($kids | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
    if ($btnText) { Smoke clickmsg ("|" + $btnText) | Out-Null }
    Start-Sleep -Milliseconds 500
}

# attempt direct save (must not write in recovery scenarios)
Smoke cmd -cmd 272 | Out-Null
Start-Sleep -Seconds 2
$boxes2 = Smoke msgboxes
"BOXES2: $boxes2"
if ($boxes2[0] -match 'msgbox=(\d+)' -and $Matches[1] -ne '0') {
    $kids = Smoke msgboxes
    $btnText = ($kids | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
    if ($btnText) { Smoke clickmsg ("|" + $btnText) | Out-Null }
    Start-Sleep -Milliseconds 500
}
$sha1 = (Get-FileHash $pdf -Algorithm SHA256).Hash
"SHA_ORIG_UNCHANGED=$($sha0 -eq $sha1)"

# undo/redo after recovery must be inert
Smoke cmd -cmd 506 | Out-Null
Start-Sleep -Milliseconds 600
Smoke cmd -cmd 507 | Out-Null
Start-Sleep -Milliseconds 600

# save-as recovery copy
$copy = "$t\$scenario-copy.pdf"
Remove-Item $copy -Force -ErrorAction SilentlyContinue
Smoke cmd -cmd 273 | Out-Null
Start-Sleep -Seconds 1
Smoke windows
Smoke fillsave ("另存为|$copy") | Out-Null
Start-Sleep -Seconds 2
$boxes3 = Smoke msgboxes
"BOXES3: $boxes3"
if ($boxes3[0] -match 'msgbox=(\d+)' -and $Matches[1] -ne '0') {
    $kids = Smoke msgboxes
    $btnText = ($kids | Where-Object { $_ -match '\|Button\|' } | Select-Object -First 1) -replace '.*\|Button\|', ''
    if ($btnText) { Smoke clickmsg ("|" + $btnText) | Out-Null }
}
Start-Sleep -Milliseconds 500
"COPY_EXISTS=$(Test-Path $copy)"
if (Test-Path $copy) { python "$root\build-logs\check_saved.py" $copy 2>&1 | Select-Object -First 9 }

# close: discard unsaved changes
Smoke closeframe | Out-Null
Start-Sleep -Seconds 1
if (Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue) {
    $boxes4 = Smoke msgboxes
    "BOXES4: $boxes4"
    if ($boxes4[0] -match 'msgbox=(\d+)' -and $Matches[1] -ne '0') {
        $kids = Smoke msgboxes
        "CLOSE_KIDS: $kids"
        $no = ($kids | Where-Object { $_ -match '\|Button\|(否|不保存)' } | Select-Object -First 1) -replace '.*\|Button\|', ''
        if ($no) { Smoke clickmsg ("|" + $no) | Out-Null }
    }
    Start-Sleep -Seconds 2
}
$alive = Get-Process SumatraPDF-Plus -ErrorAction SilentlyContinue
"PROC_ALIVE=$([bool]$alive)"
if ($alive) { $alive | Stop-Process -Force }
$sha2 = (Get-FileHash $pdf -Algorithm SHA256).Hash
"SHA_FINAL_UNCHANGED=$($sha0 -eq $sha2)"
"SCENARIO_DONE=$scenario"


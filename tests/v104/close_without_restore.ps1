param([Parameter(Mandatory=$true)][string]$Exe)
$ErrorActionPreference = 'Stop'
$Exe = (Resolve-Path -LiteralPath $Exe).Path
Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class SessionTestWindows {
    delegate bool Callback(IntPtr hwnd, IntPtr arg);
    [DllImport("user32.dll")] static extern bool EnumWindows(Callback cb, IntPtr arg);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr hwnd, Callback cb, IntPtr arg);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint message, IntPtr w, IntPtr l);
    public static IntPtr[] Windows(uint own) {
        var found = new List<IntPtr>();
        EnumWindows((w, l) => { uint pid; GetWindowThreadProcessId(w, out pid); if (pid == own) found.Add(w); return true; }, IntPtr.Zero);
        return found.ToArray();
    }
    public static IntPtr[] Children(IntPtr hwnd) {
        var found = new List<IntPtr>();
        EnumChildWindows(hwnd, (w, l) => { found.Add(w); return true; }, IntPtr.Zero);
        return found.ToArray();
    }
    public static string ClassName(IntPtr hwnd) { var s = new StringBuilder(256); GetClassName(hwnd, s, s.Capacity); return s.ToString(); }
    public static string Title(IntPtr hwnd) { var s = new StringBuilder(1024); GetWindowText(hwnd, s, s.Capacity); return s.ToString(); }
}
"@
function Send-TestMessage([IntPtr]$Hwnd, [uint32]$Message, [int]$Param = 0) {
    if (![SessionTestWindows]::PostMessage($Hwnd, $Message, [IntPtr]$Param, [IntPtr]::Zero)) {
        throw ('PostMessage {0:X} failed' -f $Message)
    }
}
function Wait-For([scriptblock]$Probe, [string]$Label, [int]$Seconds=25) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    do {
        $value = & $Probe
        if ($value) { return $value }
        Start-Sleep -Milliseconds 150
    } while ((Get-Date) -lt $deadline)
    throw "Timed out: $Label (evidence: $testDir)"
}
function Find-Window([string]$ClassName, [string]$Title = '*') {
    [SessionTestWindows]::Windows($proc.Id) | Where-Object {
        [SessionTestWindows]::IsWindowVisible($_) -and
        [SessionTestWindows]::ClassName($_) -like $ClassName -and
        [SessionTestWindows]::Title($_) -like $Title
    } | Select-Object -First 1
}
function Set-TestSettings([string[]]$Lines) {
    [IO.File]::WriteAllLines($prefs, $Lines, [Text.UTF8Encoding]::new($false))
}
function New-TestPdf([string]$Path) {
    $objects = @(
        '<< /Type /Catalog /Pages 2 0 R >>',
        '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 72 72] /Contents 4 0 R >>',
        "<< /Length 0 >>`nstream`nendstream"
    )
    $pdf = "%PDF-1.4`n"
    $offsets = @(0)
    for ($i = 0; $i -lt $objects.Count; $i++) {
        $offsets += $pdf.Length
        $pdf += "$($i+1) 0 obj`n$($objects[$i])`nendobj`n"
    }
    $xref = $pdf.Length
    $pdf += "xref`n0 $($offsets.Count)`n0000000000 65535 f `n"
    foreach ($offset in $offsets[1..$objects.Count]) {
        $pdf += ("{0:d10} 00000 n `n" -f $offset)
    }
    $pdf += "trailer`n<< /Size $($offsets.Count) /Root 1 0 R >>`nstartxref`n$xref`n%%EOF`n"
    [IO.File]::WriteAllText($Path, $pdf, [Text.Encoding]::ASCII)
}
function Open-Isolated([string]$Run, [string[]]$Documents = @()) {
    $script:testLog = Join-Path $testDir "$Run.log"
    $argsList = @('-appdata', ('"{0}"' -f $ad), '-log-to-file', ('"{0}"' -f $testLog))
    $argsList += @($Documents | ForEach-Object { '"{0}"' -f $_ })
    $script:proc = Start-Process -FilePath $testExe -ArgumentList $argsList -WindowStyle Hidden -PassThru
}
function Wait-Loaded([string]$File) {
    $fileName = [IO.Path]::GetFileName($File)
    return Wait-For { Find-Window 'SUMATRA_PDF_FRAME' "*$fileName*" } "load $fileName"
}
function Close-AndWait([IntPtr]$Hwnd) {
    Send-TestMessage $Hwnd 0x10 # WM_CLOSE, same frame handler as the title-bar X.
    if (!$proc.WaitForExit(25000)) { throw 'Process stayed open after WM_CLOSE' }
}
function Assert-NoOldDocuments {
    $trace = [IO.File]::ReadAllText($testLog)
    foreach ($path in @($a,$b)) {
        if ($trace -match ("(?m)(RestoreTabOnStartup|AttachBackground|EnsurePages begin).*file='" + [regex]::Escape($path) + "'")) {
            throw "Old document was unexpectedly restored: $path (see $testLog)"
        }
    }
}
function Assert-NoSavedTabs([string]$Saved = ([IO.File]::ReadAllText($prefs))) {
    if ($saved -notmatch '(?mi)^RestoreSession = false[ \t]*(?:#[^\r\n]*)?\r?$') { throw 'RestoreSession was not reset' }
    if ($saved -match '(?m)^\s*TabStates\s*\[') { throw 'Saved settings still persist closed tabs' }
    foreach ($path in @($a,$b)) {
        if (!$saved.Contains($path)) { throw "Recent document history was lost: $path" }
    }
}

$testDir = Join-Path $env:TEMP ('SumatraPDF-session-' + [guid]::NewGuid().ToString('N'))
$ad = Join-Path $testDir 'appdata'
New-Item -ItemType Directory -Path $ad -Force | Out-Null
$testExe = Join-Path $testDir ([IO.Path]::GetFileName($Exe))
Copy-Item -LiteralPath $Exe -Destination $testExe
$prefs = Join-Path $ad 'SumatraPDF-settings.txt'
$a = Join-Path $testDir 'old-A.pdf'
$b = Join-Path $testDir 'old-B.pdf'
$c = Join-Path $testDir 'new-C.pdf'
foreach ($path in @($a,$b,$c)) { New-TestPdf $path }
$general = @('UiLanguage = en','CheckForUpdates = false','RememberOpenedFiles = true','ReuseInstance = false','RestoreSession = true','LazyLoading = true')
Set-TestSettings $general
$proc = $null
try {
    Open-Isolated '01-close-multiple' @($a,$b)
    $main = Wait-Loaded $b
    Send-TestMessage $main 0x111 510 # CmdPdfRotatePagesLeft, a document edit.
    [void](Wait-For { Select-String -LiteralPath $testLog -Pattern 'PageEditFinished: action=2 ok=1' } 'rotate loaded PDF')
    # Cancelling the unsaved dialog must return to the existing window.
    Send-TestMessage $main 0x10
    $prompt = Wait-For { Find-Window '*' 'Save PDF changes?' } 'unsaved page edit prompt'
    $cancel = [SessionTestWindows]::Children($prompt) |
        Where-Object { [SessionTestWindows]::Title($_) -match 'Cancel' } | Select-Object -First 1
    if (!$cancel) { throw 'No Cancel button in unsaved PDF dialog' }
    Send-TestMessage $cancel 0xF5
    $main = Wait-Loaded $b
    if ($proc.HasExited) { throw 'Cancelling the save prompt exited the program' }
    Send-TestMessage $main 0x10
    $prompt = Wait-For { Find-Window '*' 'Save PDF changes?' } 'unsaved page edit prompt after cancel'
    $discard = [SessionTestWindows]::Children($prompt) |
        Where-Object { [SessionTestWindows]::Title($_) -match 'Discard|Don.t Save' } | Select-Object -First 1
    if (!$discard) { throw 'No discard button in unsaved PDF dialog' }
    Send-TestMessage $discard 0xF5
    if (!$proc.WaitForExit(25000)) { throw 'Process stayed open after discarding edit' }
    $afterClose = [IO.File]::ReadAllText($prefs)

    # A profile from an older release may contain both the true setting and saved tabs.
    $history = [IO.File]::ReadAllLines($prefs) | Where-Object { $_ -notmatch '^RestoreSession\s*=' }
    $legacy = @($history) + @(
        'RestoreSession = true', 'SessionData [', '  [', '    TabStates [',
        '      [', "        FilePath = $a", '      ]',
        '      [', "        FilePath = $b", '      ]',
        '    ]', '    TabIndex = 2', '    WindowState = 1', '    WindowPos = 50 50 800 600', '  ]', ']'
    )
    Set-TestSettings $legacy
    Open-Isolated '02-legacy-no-args'
    $main = Wait-For { Find-Window 'SUMATRA_PDF_FRAME' } 'cold start with no explicit document'
    $title = [SessionTestWindows]::Title($main)
    if ($title -match 'old-[AB]\.pdf') { throw "Old document visible on cold start: $title" }
    Close-AndWait $main
    Assert-NoOldDocuments
    Assert-NoSavedTabs

    Set-TestSettings $legacy
    # A file argument is the normal executable entry point from Explorer's association.
    Open-Isolated '03-legacy-shell-file' @($c)
    $main = Wait-Loaded $c
    Close-AndWait $main
    Assert-NoOldDocuments
    Assert-NoSavedTabs
    Assert-NoSavedTabs $afterClose
    "PASS: frame close preserved cancel/discard, closed process, and kept history; no old tabs after cold launch or shell file. Evidence: $testDir"
} finally {
    if ($proc -and !$proc.HasExited) { Stop-Process -Id $proc.Id -ErrorAction SilentlyContinue }
}

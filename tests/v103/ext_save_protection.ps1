# V1.0.3 external-save-conflict end-to-end check.
#
# Rules (per NEXT-AGENT-V1.0.3.md):
#  - launches its OWN SumatraPDF-Plus instance with its OWN -appdata directory;
#  - only touches windows that belong to that PID; never Stop-Process by name;
#  - works on COPIES in a temp directory; no machine-specific repo path;
#  - strict assertions + non-zero exit code, transcript kept on disk.
#
# usage: pwsh -File tests/v103/ext_save_protection.ps1 -Exe <SumatraPDF-Plus.exe>
param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [int]$RotateWaitSec = 7
)

$ErrorActionPreference = 'Stop'
$script:Fail = 0
$script:Pass = 0

function Step([string]$name, [bool]$cond, [string]$detail = '') {
    if ($cond) { $script:Pass++; Write-Host ("PASS  {0} {1}" -f $name, $detail) }
    else { $script:Fail++; Write-Host ("FAIL  {0} {1}" -f $name, $detail) }
}

Add-Type @'
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class Ext103 {
 public delegate bool Cb(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(Cb c,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p,Cb c,IntPtr l);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,string l);
 [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte scan,uint f,uint e);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern int GetShortPathName(string lpath,StringBuilder spath,int size);

 static string Cls(IntPtr h){ var cb=new StringBuilder(64); GetClassName(h,cb,64); return cb.ToString(); }
 public static string Txt(IntPtr h){ var t=new StringBuilder(512); GetWindowText(h,t,512); return t.ToString(); }

 public static IntPtr Frame(uint pid){
   IntPtr f=IntPtr.Zero;
   EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && Cls(h)=="SUMATRA_PDF_FRAME") f=h; return true; },IntPtr.Zero);
   return f;
 }
 public static string FrameTitle(uint pid){ var f=Frame(pid); return f==IntPtr.Zero?"":Txt(f); }

 // exact title match
 public static IntPtr DlgExact(uint pid,string title){
   IntPtr f=IntPtr.Zero;
   EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && Cls(h)=="#32770" && Txt(h)==title) f=h; return true; },IntPtr.Zero);
   return f;
 }
 // title or any child static text contains the needle
 public static IntPtr DlgContains(uint pid,string needle){
   IntPtr found=IntPtr.Zero;
   EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && Cls(h)=="#32770"){
     bool hit = Txt(h).IndexOf(needle,StringComparison.Ordinal) >= 0;
     if(!hit){
       EnumChildWindows(h,(c,q)=>{ if(Cls(c)=="Static" && Txt(c).IndexOf(needle,StringComparison.Ordinal) >= 0) hit=true; return true; },IntPtr.Zero);
     }
     if(hit && found==IntPtr.Zero) found=h;
   } return true; },IntPtr.Zero);
   return found;
 }
 public static string ShortPath(string p){
   var sb=new StringBuilder(600);
   int n=GetShortPathName(p,sb,600);
   return n>0?sb.ToString():p;
 }
 public static string Kids(IntPtr p){
   var sb=new StringBuilder();
   EnumChildWindows(p,(h,l)=>{ sb.Append("   <"+Cls(h)+":"+Txt(h)+">\n"); return true; },IntPtr.Zero);
   return sb.ToString();
 }
 public static string AllDlgText(uint pid){
   var sb=new StringBuilder();
   EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && Cls(h)=="#32770"){ sb.Append("["+Txt(h)+"]"); EnumChildWindows(h,(c,q)=>{ sb.Append(Cls(c)+":"+Txt(c)+" "); return true; },IntPtr.Zero); } return true; },IntPtr.Zero);
   return sb.ToString();
 }
 // press the first button whose caption (with & removed) starts with the given prefix
 public static bool ClickButton(IntPtr dlg,string prefix){
   bool clicked=false;
   EnumChildWindows(dlg,(h,l)=>{
     if(Cls(h)=="Button"){
       string t=Txt(h).Replace("&","");
       if(t.StartsWith(prefix,StringComparison.Ordinal)){
         PostMessage(h,0x00F5,IntPtr.Zero,IntPtr.Zero);
         clicked=true;
         return false;   // stop enumeration
       }
     }
     return true; },IntPtr.Zero);
   return clicked;
 }
 public static IntPtr FirstEdit(IntPtr dlg){
   IntPtr found=IntPtr.Zero;
   EnumChildWindows(dlg,(h,l)=>{ if(Cls(h)=="Edit" && found==IntPtr.Zero){ found=h; } return true; },IntPtr.Zero);
   return found;
 }
 public static void Combo(byte mod,byte key){
   keybd_event(mod,0,0,0); keybd_event(key,0,0,0);
   System.Threading.Thread.Sleep(80);
   keybd_event(key,0,2,0); keybd_event(mod,0,2,0);
 }
}
'@

function New-Sha([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return 'MISSING' }
    return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
}

function Wait-Exact([int]$procId, [string]$title, [int]$ms = 15000) {
    $end = (Get-Date).AddMilliseconds($ms)
    while ((Get-Date) -lt $end) {
        if (-not (Get-Process -Id $procId -ErrorAction SilentlyContinue)) { return [IntPtr]::Zero }
        $d = [Ext103]::DlgExact([uint32]$procId, $title)
        if ($d -ne [IntPtr]::Zero) { return $d }
        Start-Sleep -Milliseconds 250
    }
    return [IntPtr]::Zero
}

function Wait-Contains([int]$procId, [string]$needle, [int]$ms = 15000) {
    $end = (Get-Date).AddMilliseconds($ms)
    while ((Get-Date) -lt $end) {
        if (-not (Get-Process -Id $procId -ErrorAction SilentlyContinue)) { return [IntPtr]::Zero }
        $d = [Ext103]::DlgContains([uint32]$procId, $needle)
        if ($d -ne [IntPtr]::Zero) { return $d }
        Start-Sleep -Milliseconds 250
    }
    return [IntPtr]::Zero
}

function Set-Edit([IntPtr]$dlg, [string]$text) {
    $h = [Ext103]::FirstEdit($dlg)
    if ($h -eq [IntPtr]::Zero) { return $false }
    [Ext103]::SendMessage($h, 0x000C, [IntPtr]0, $text) | Out-Null
    return $true
}

# Fill the Save-As dialog and press Save; returns a short reason string.
function Invoke-SaveAs([int]$procId, [string]$target) {
    $dlg = Wait-Exact $procId '另存为' 12000
    if ($dlg -eq [IntPtr]::Zero) { return 'no-save-as-dialog' }
    if (-not (Set-Edit $dlg $target)) { return 'no-edit' }
    Start-Sleep -Milliseconds 400
    if (-not [Ext103]::ClickButton($dlg, '保存')) { return 'no-save-button' }
    Start-Sleep -Milliseconds 2000
    $ow = [Ext103]::DlgExact([uint32]$procId, '确认另存为')
    if ($ow -ne [IntPtr]::Zero) {
        [Ext103]::ClickButton($ow, '是') | Out-Null
        Start-Sleep -Milliseconds 2500
        return 'overwrite-confirmed'
    }
    return 'no-overwrite-prompt'
}

# ------------------------------------------------------------------ setup
$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Exe = (Resolve-Path -LiteralPath $Exe).Path
$Tmp = Join-Path $env:TEMP ("spx103-extconflict-" + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Path $Tmp -Force | Out-Null
$Work = Join-Path $Tmp 'docs'; New-Item -ItemType Directory -Path $Work -Force | Out-Null
$AppData = Join-Path $Tmp 'appdata'; New-Item -ItemType Directory -Path $AppData -Force | Out-Null
# keep the automatic update check out of the test run (it steals focus)
Set-Content -LiteralPath (Join-Path $AppData 'SumatraPDF-settings.txt') -Value 'CheckForUpdates = false' -Encoding utf8
$Transcript = Join-Path $Tmp 'transcript.txt'
Start-Transcript -Path $Transcript -Force | Out-Null
Write-Host "exe=$Exe`nworkdir=$Work`nappdata=$AppData"

& python (Join-Path $Root 'tests\v103\gen_ab_pdfs.py') $Work | Out-Host
if ($LASTEXITCODE -ne 0) { Write-Host 'generator failed'; Stop-Transcript | Out-Null; exit 99 }

$A = Join-Path $Work 'A.pdf'
$B = Join-Path $Work 'B.pdf'
$Third = Join-Path $Work 'third.pdf'
$LinkA = Join-Path $Work 'link_A.pdf'
$NewCopy = Join-Path $Work 'recovery-new.pdf'
Copy-Item -LiteralPath $A -Destination (Join-Path $Work 'A.orig.pdf')

$shaB0 = New-Sha $B
$shaThird0 = New-Sha $Third
$shaA0 = New-Sha $A
Step 'setup: A/B/third distinct' (($shaA0 -ne 'MISSING') -and ($shaA0 -ne $shaB0) -and ($shaThird0 -ne 'MISSING'))
New-Item -ItemType HardLink -Path $LinkA -Target $A | Out-Null
Step 'setup: hardlink alias of A created' (Test-Path $LinkA)
$ShortA = [Ext103]::ShortPath($A)
Step 'setup: 8.3 short name differs from long name' ($ShortA -ne $A) $ShortA

$LogFile = Join-Path $Tmp 'run.log'
$proc = Start-Process -FilePath $Exe -ArgumentList @('-appdata', $AppData, '-log-to-file', $LogFile, $A) -PassThru
$procId = $proc.Id
Write-Host "pid=$procId"

$frame = [IntPtr]::Zero
for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Milliseconds 400; $frame = [Ext103]::Frame([uint32]$procId); if ($frame -ne [IntPtr]::Zero) { break } }
Step 'app: frame created' ($frame -ne [IntPtr]::Zero)
if ($frame -eq [IntPtr]::Zero) { Stop-Transcript | Out-Null; exit 1 }

$loaded = $false
for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Milliseconds 400; if ([Ext103]::FrameTitle([uint32]$procId) -match 'A\.pdf') { $loaded = $true; break } }
Step 'app: A.pdf loaded' $loaded ([Ext103]::FrameTitle([uint32]$procId))

# ------------------------------------------------------------------ unsaved edit
[Ext103]::PostMessage($frame, 0x111, [IntPtr]510, [IntPtr]0) | Out-Null   # CmdPdfRotatePagesLeft
Start-Sleep -Seconds $RotateWaitSec
Step 'edit: page rotation committed (no error dialog)' ([Ext103]::AllDlgText([uint32]$procId) -eq '')

# ------------------------------------------------------------------ external replace
Copy-Item -LiteralPath $B -Destination $A -Force
Write-Host "external replace; sha(A)=$(New-Sha $A)"

$dlg = Wait-Contains $procId '检测到文件已被外部修改' 20
if ($dlg -eq [IntPtr]::Zero) {
    # edits may not be committed yet: rotate again and retry once
    [Ext103]::PostMessage($frame, 0x111, [IntPtr]510, [IntPtr]0) | Out-Null
    Start-Sleep -Seconds $RotateWaitSec
    Copy-Item -LiteralPath $B -Destination $A -Force
    $dlg = Wait-Contains $procId '检测到文件已被外部修改' 20
}
Step 'watcher: external-change prompt shown' ($dlg -ne [IntPtr]::Zero) ([Ext103]::AllDlgText([uint32]$procId))
$dtext = [Ext103]::Kids($dlg)
Write-Host "prompt kids:`n$dtext"
Step 'watcher: clicked 否 (keep my edits)' ([Ext103]::ClickButton($dlg, '否'))
Start-Sleep -Milliseconds 2000

Step 'watcher: external B not modified by app' ((New-Sha $A) -eq $shaB0)

# ------------------------------------------------------------------ 1) in-place save (Ctrl+Shift+S)
# Invoke the exact accelerator command on the owned window without sending global keys.
[Ext103]::PostMessage($frame, 0x111, [IntPtr]272, [IntPtr]0) | Out-Null
Start-Sleep -Seconds 3
Step 'save-in-place: external B intact' ((New-Sha $A) -eq $shaB0)

# ------------------------------------------------------------------ 2) Save As -> same path
[Ext103]::PostMessage($frame, 0x111, [IntPtr]208, [IntPtr]0) | Out-Null
Start-Sleep -Milliseconds 800
$r = Invoke-SaveAs $procId $A
Write-Host "save-as same path -> $r"
Start-Sleep -Seconds 2
Step 'save-as-same-path: refused, external B intact' ((New-Sha $A) -eq $shaB0) $r
# dismiss any leftover dialog
$left = [Ext103]::DlgExact([uint32]$procId, '另存为')
if ($left -ne [IntPtr]::Zero) { [Ext103]::ClickButton($left,'取消') | Out-Null; Start-Sleep -Milliseconds 800 }

# ------------------------------------------------------------------ 3) Save As -> existing third file
[Ext103]::PostMessage($frame, 0x111, [IntPtr]208, [IntPtr]0) | Out-Null
Start-Sleep -Milliseconds 800
$r = Invoke-SaveAs $procId $Third
Write-Host "save-as third -> $r"
Start-Sleep -Seconds 2
Step 'save-as-existing-third: refused, third intact' ((New-Sha $Third) -eq $shaThird0) $r
$left = [Ext103]::DlgExact([uint32]$procId, '另存为')
if ($left -ne [IntPtr]::Zero) { [Ext103]::ClickButton($left,'取消') | Out-Null; Start-Sleep -Milliseconds 800 }

# ------------------------------------------------------------------ 4) Save As -> hardlink alias
[Ext103]::PostMessage($frame, 0x111, [IntPtr]208, [IntPtr]0) | Out-Null
Start-Sleep -Milliseconds 800
$r = Invoke-SaveAs $procId $LinkA
Write-Host "save-as hardlink -> $r"
Start-Sleep -Seconds 2
Step 'save-as-hardlink-alias: refused, external B intact' ((New-Sha $A) -eq $shaB0) $r
$left = [Ext103]::DlgExact([uint32]$procId, '另存为')
if ($left -ne [IntPtr]::Zero) { [Ext103]::ClickButton($left,'取消') | Out-Null; Start-Sleep -Milliseconds 800 }

# ------------------------------------------------------------------ 5) Save As -> 8.3 short path of A
[Ext103]::PostMessage($frame, 0x111, [IntPtr]208, [IntPtr]0) | Out-Null
Start-Sleep -Milliseconds 800
$r = Invoke-SaveAs $procId $ShortA
Write-Host "save-as 8.3 -> $r"
Start-Sleep -Seconds 2
Step 'save-as-short-name: refused, external B intact' ((New-Sha $A) -eq $shaB0) $r
$left = [Ext103]::DlgExact([uint32]$procId, '另存为')
if ($left -ne [IntPtr]::Zero) { [Ext103]::ClickButton($left,'取消') | Out-Null; Start-Sleep -Milliseconds 800 }

# ------------------------------------------------------------------ 6) close with save must refuse
# (must run BEFORE the successful re-save, which clears the dirty flag)
if ([Ext103]::IsWindow($frame)) {
    [Ext103]::PostMessage($frame, 0x0010, [IntPtr]0, [IntPtr]0) | Out-Null
    Start-Sleep -Milliseconds 1200
    $cd = Wait-Exact $procId '是否保存 PDF 更改？' 6000
    if ($cd -ne [IntPtr]::Zero) { Write-Host "close prompt kids:`n$([Ext103]::Kids($cd))" }
    Step 'close-with-save: save prompt shown' ($cd -ne [IntPtr]::Zero)
    if ($cd -ne [IntPtr]::Zero) {
        $clicked = [Ext103]::ClickButton($cd, '保存')
        Step 'close-with-save: clicked 保存' $clicked
        Start-Sleep -Seconds 3
        Step 'close-with-save: external B intact' ((New-Sha $A) -eq $shaB0)
        Step 'close-with-save: window still open (close aborted)' ([Ext103]::IsWindow($frame))
        $cd2 = [Ext103]::DlgExact([uint32]$procId, '是否保存 PDF 更改？')
        if ($cd2 -ne [IntPtr]::Zero) { [Ext103]::ClickButton($cd2, '取消') | Out-Null; Start-Sleep -Milliseconds 800 }
    }
}

# ------------------------------------------------------------------ 7) Save As -> brand new file (must succeed)
[Ext103]::PostMessage($frame, 0x111, [IntPtr]208, [IntPtr]0) | Out-Null
Start-Sleep -Milliseconds 800
$r = Invoke-SaveAs $procId $NewCopy
Write-Host "save-as new -> $r"
Start-Sleep -Seconds 3
Step 'save-as-new-file: recovery copy created' ((New-Sha $NewCopy) -ne 'MISSING') $r
Step 'save-as-new-file: external B still intact' ((New-Sha $A) -eq $shaB0)

# ------------------------------------------------------------------ evidence + teardown
Write-Host "--- save-refusal evidence in log ---"
Select-String -Path $LogFile -Pattern 'Save refused|SaveFileAs refused|Searchable PDF write refused' | ForEach-Object { $_.Line }

$p = Get-Process -Id $procId -ErrorAction SilentlyContinue
if ($p) { $p.CloseMainWindow() | Out-Null; Start-Sleep -Seconds 2 }
$p = Get-Process -Id $procId -ErrorAction SilentlyContinue
if ($p) { Stop-Process -Id $procId -Force }   # only the instance this script started

& python (Join-Path $Root 'tests\v103\inspect_pdf.py') $NewCopy | Out-Host
& python (Join-Path $Root 'tests\v103\inspect_pdf.py') (Join-Path $Work 'A.orig.pdf') | Out-Host

Stop-Transcript | Out-Null
Write-Host ""
Write-Host ("RESULT pass={0} fail={1}" -f $Pass, $Fail)
Write-Host "temp=$Tmp"
exit $Fail


# Normal-save regression after the V1.0.3 save-path changes:
# open a copy, rotate one page, save in place (Ctrl+Shift+S), verify the file
# really changed, then reopen and verify the rotation persisted.
param([Parameter(Mandatory = $true)][string]$Exe)

$ErrorActionPreference = 'Stop'
Add-Type @'
using System;using System.Text;using System.Runtime.InteropServices;
public class N1 {
 public delegate bool Cb(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(Cb c,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p,Cb c,IntPtr l);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte scan,uint f,uint e);
 static string Cls(IntPtr h){ var cb=new StringBuilder(64); GetClassName(h,cb,64); return cb.ToString(); }
 static string Txt(IntPtr h){ var t=new StringBuilder(512); GetWindowText(h,t,512); return t.ToString(); }
 public static IntPtr Frame(uint pid){ IntPtr f=IntPtr.Zero; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && Cls(h)=="SUMATRA_PDF_FRAME") f=h; return true; },IntPtr.Zero); return f; }
 public static string Title(uint pid){ var f=Frame(pid); return f==IntPtr.Zero?"":Txt(f); }
 public static string Dlgs(uint pid){ var sb=new StringBuilder(); EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && Cls(h)=="#32770"){ sb.Append("["+Txt(h)+"] "); } return true; },IntPtr.Zero); return sb.ToString(); }
 public static void Combo(byte mod,byte key){ keybd_event(mod,0,0,0); keybd_event(key,0,0,0); System.Threading.Thread.Sleep(80); keybd_event(key,0,2,0); keybd_event(mod,0,2,0); }
}
'@

$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Tmp = Join-Path $env:TEMP ("spx103-normalsave-" + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Path $Tmp -Force | Out-Null
$Work = Join-Path $Tmp 'docs'; New-Item -ItemType Directory -Path $Work -Force | Out-Null
$AppData = Join-Path $Tmp 'appdata'; New-Item -ItemType Directory -Path $AppData -Force | Out-Null
# keep the automatic update check out of the test run (it steals focus)
Set-Content -LiteralPath (Join-Path $AppData 'SumatraPDF-settings.txt') -Value 'CheckForUpdates = false' -Encoding utf8
& python (Join-Path $Root 'tests\v103\gen_ab_pdfs.py') $Work | Out-Host
$A = Join-Path $Work 'A.pdf'
$sha0 = (Get-FileHash $A -Algorithm SHA256).Hash

$p = Start-Process -FilePath $Exe -ArgumentList @('-appdata', $AppData, $A) -PassThru
$thePid = $p.Id
$f = [IntPtr]::Zero
for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Milliseconds 300; $f = [N1]::Frame([uint32]$thePid); if ($f -ne [IntPtr]::Zero) { break } }
for ($i = 0; $i -lt 40; $i++) { Start-Sleep -Milliseconds 300; if ([N1]::Title([uint32]$thePid) -match 'A\.pdf') { break } }
Start-Sleep -Seconds 4

[N1]::PostMessage($f, 0x111, [IntPtr]510, [IntPtr]0) | Out-Null
Start-Sleep -Seconds 7
"N1: after rotate dialogs=[$([N1]::Dlgs([uint32]$thePid))]"
[N1]::PostMessage($f, 0x111, [IntPtr]272, [IntPtr]0) | Out-Null
Start-Sleep -Seconds 4
"N1: after save cmd dialogs=[$([N1]::Dlgs([uint32]$thePid))]"
$sha1 = (Get-FileHash $A -Algorithm SHA256).Hash
"N1: sha changed = $($sha0 -ne $sha1)"
& python (Join-Path $Root 'tests\v103\inspect_pdf.py') $A | Out-Host
$pp = Get-Process -Id $thePid -ErrorAction SilentlyContinue
if ($pp) { $pp.CloseMainWindow() | Out-Null; Start-Sleep -Seconds 2 }
$pp = Get-Process -Id $thePid -ErrorAction SilentlyContinue
if ($pp) { Stop-Process -Id $thePid -Force }
"tmp=$Tmp"



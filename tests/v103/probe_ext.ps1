# Probe 3: unsaved rotation -> external replace of the open file -> what appears?
param([Parameter(Mandatory = $true)][string]$Exe)

$ErrorActionPreference = 'Stop'
Add-Type @'
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class P3 {
 public delegate bool Cb(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(Cb c,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p,Cb c,IntPtr l);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 static string Cls(IntPtr h){ var cb=new StringBuilder(64); GetClassName(h,cb,64); return cb.ToString(); }
 static string Txt(IntPtr h){ var t=new StringBuilder(512); GetWindowText(h,t,512); return t.ToString(); }
 public static IntPtr Frame(uint pid){ IntPtr f=IntPtr.Zero; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && Cls(h)=="SUMATRA_PDF_FRAME") f=h; return true; },IntPtr.Zero); return f; }
 public static string[] DlgList(uint pid){ var r=new List<string>(); EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && Cls(h)=="#32770") r.Add(h+"|"+Txt(h)); return true; },IntPtr.Zero); return r.ToArray(); }
 public static string Kids(IntPtr p){ var sb=new StringBuilder(); EnumChildWindows(p,(h,l)=>{ sb.Append("   <"+Cls(h)+" :"+Txt(h)+">\n"); return true; },IntPtr.Zero); return sb.ToString(); }
}
'@

$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Tmp = Join-Path $env:TEMP ("spx103-p3-" + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Path $Tmp -Force | Out-Null
$Work = Join-Path $Tmp 'docs'; New-Item -ItemType Directory -Path $Work -Force | Out-Null
$AppData = Join-Path $Tmp 'appdata'; New-Item -ItemType Directory -Path $AppData -Force | Out-Null
# keep the automatic update check out of the test run (it steals focus)
Set-Content -LiteralPath (Join-Path $AppData 'SumatraPDF-settings.txt') -Value 'CheckForUpdates = false' -Encoding utf8
& python (Join-Path $Root 'tests\v103\gen_ab_pdfs.py') $Work | Out-Host
$A = Join-Path $Work 'A.pdf'; $B = Join-Path $Work 'B.pdf'
Copy-Item -LiteralPath $A -Destination (Join-Path $Work 'A.orig.pdf')
$Log = Join-Path $Tmp 'run.log'

$p = Start-Process -FilePath $Exe -ArgumentList @('-appdata', $AppData, '-log-to-file', $Log, $A) -PassThru
$thePid = $p.Id
$f = [IntPtr]::Zero
for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Milliseconds 300; $f = [P3]::Frame([uint32]$thePid); if ($f -ne [IntPtr]::Zero) { break } }
Start-Sleep -Seconds 3
[P3]::PostMessage($f, 0x111, [IntPtr]510, [IntPtr]0) | Out-Null
Start-Sleep -Seconds 5
"after rotate: sha=$( (Get-FileHash $A -Algorithm SHA256).Hash )"
Copy-Item -LiteralPath $B -Destination $A -Force
"replaced externally; sha A now=$( (Get-FileHash $A -Algorithm SHA256).Hash )"
for ($t = 1; $t -le 25; $t++) {
    Start-Sleep -Seconds 1
    $d = [P3]::DlgList([uint32]$thePid)
    if ($d.Count -gt 0) { "t=${t}s dialog: $($d -join ' / ')"; $h=[IntPtr][int64](($d[0] -split '\|')[0]); [P3]::Kids($h); break }
    if ($t -eq 8) { [P3]::SetForegroundWindow($f) | Out-Null; "  (foregrounded at 8s)" }
}
"--- log tail ---"
Get-Content $Log -Tail 20 | Out-Host
$pp = Get-Process -Id $thePid -ErrorAction SilentlyContinue
if ($pp) { Stop-Process -Id $thePid -Force }
"tmp=$Tmp"

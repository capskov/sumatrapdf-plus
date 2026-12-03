# Capture the first SumatraPDF Plus window of a given process to a PNG.
# usage: pwsh -File tests/v103/capture_window.ps1 -Exe out\rel64\SumatraPDF-Plus.exe -Pdf sample.pdf -Out shot.png
param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [Parameter(Mandatory = $true)][string]$Pdf,
    [Parameter(Mandatory = $true)][string]$Out,
    [int]$SettleMs = 3500
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$OutDir = Join-Path $Root 'build-logs'
$ad = Join-Path $OutDir ('shot-appdata-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $ad -Force | Out-Null
Set-Content -LiteralPath (Join-Path $ad 'SumatraPDF-settings.txt') -Value 'CheckForUpdates = false' -Encoding utf8
$Exe = (Resolve-Path -LiteralPath $Exe).Path
$Pdf = (Resolve-Path -LiteralPath $Pdf).Path

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class W32Shot {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
}
"@

$p = Start-Process -FilePath $Exe -ArgumentList @('-appdata', $ad, $Pdf) -PassThru
Start-Sleep -Milliseconds $SettleMs
$p.Refresh()
$h = [IntPtr]$p.MainWindowHandle
if ($h -ne [IntPtr]::Zero) { [W32Shot]::SetForegroundWindow($h) | Out-Null }
Start-Sleep -Milliseconds 700
# GetWindowRect on this themed frame returned an empty rect, so capture the whole
# primary screen with the app in the foreground instead.
$bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$bmp = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($bounds.Left, $bounds.Top, 0, 0, $bmp.Size)
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose()
$bmp.Dispose()
Stop-Process -Id $p.Id -Force
Remove-Item $ad -Recurse -Force -ErrorAction SilentlyContinue
Write-Output "saved $Out ($($bounds.Width) x $($bounds.Height))"

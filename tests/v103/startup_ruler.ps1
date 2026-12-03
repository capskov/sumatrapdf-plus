# Generic startup ruler: time from process start until the PDF page content is actually
# visible on screen. Works for any build (official SumatraPDF included) because it does
# not rely on the fork's internal startup trace.
#
# Method: launch our own instance with its own -appdata, then poll every PollMs:
#   - find the process' top-level window
#   - grab the on-screen pixels of the client area (GDI, no WM_PRINT so we never force a paint)
#   - sample a grid of pixels inside the page area and count "ink" pixels (dark pixels)
#                                     ^ page content -> ink; blank window -> no ink
# The first poll that sees ink is the "first paint" timestamp.
#
# Never touches other instances: only this PID, own appdata, own PDF copy.

param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [Parameter(Mandatory = $true)][string]$Pdf,
    [int]$Runs = 3,
    [string]$Tag = 'ruler',
    [int]$PollMs = 40,
    [int]$TimeoutMs = 25000,
    [double]$InkThreshold = 0.004,
    [switch]$KeepInstance
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public class WinProbe {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lp);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hWnd, out RECT r);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hWnd, ref POINT p);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }

    public static IntPtr FindMainWindow(uint pid) {
        IntPtr found = IntPtr.Zero;
        EnumWindows((h, l) => {
            uint wp;
            GetWindowThreadProcessId(h, out wp);
            if (wp != pid) return true;
            if (!IsWindowVisible(h)) return true;
            if (GetParent(h) != IntPtr.Zero) return true;
            RECT r;
            if (!GetClientRect(h, out r)) return true;
            if ((r.Right - r.Left) < 300 || (r.Bottom - r.Top) < 200) return true;
            if (found == IntPtr.Zero) found = h;
            return true;
        }, IntPtr.Zero);
        return found;
    }
}
'@

$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

function Measure-Ink([IntPtr]$hwnd) {
    $rc = New-Object WinProbe+RECT
    if (-not [WinProbe]::GetClientRect($hwnd, [ref]$rc)) { return $null }
    $w = $rc.Right - $rc.Left; $h = $rc.Bottom - $rc.Top
    if ($w -lt 100 -or $h -lt 100) { return $null }
    # page area: skip the top chrome and sidebars, look at the middle of the client rect
    $pt = New-Object WinProbe+POINT
    $pt.X = [int]($w * 0.28); $pt.Y = [int]($h * 0.18)
    [void][WinProbe]::ClientToScreen($hwnd, [ref]$pt)
    $gw = [int]($w * 0.44); $gh = [int]($h * 0.64)
    $bmp = New-Object System.Drawing.Bitmap $gw, $gh
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen([int]$pt.X, [int]$pt.Y, 0, 0, (New-Object System.Drawing.Size ([int]$gw), ([int]$gh)))
    $g.Dispose()
    $ink = 0; $total = 0; $step = 4
    for ($y = 0; $y -lt $gh; $y += $step) {
        for ($x = 0; $x -lt $gw; $x += $step) {
            $c = $bmp.GetPixel($x, $y)
            $total++
            if (($c.R + $c.G + $c.B) -lt 330) { $ink++ }
        }
    }
    $bmp.Dispose()
    if ($total -eq 0) { return $null }
    return ($ink / $total)
}

$rows = @()
for ($i = 1; $i -le $Runs; $i++) {
    $tmp = Join-Path $env:TEMP ("ruler-" + $Tag + "-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    $ad = Join-Path $tmp 'appdata'; New-Item -ItemType Directory -Path $ad -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $ad 'SumatraPDF-settings.txt') -Value 'CheckForUpdates = false' -Encoding utf8
    $doc = Join-Path $tmp (Split-Path $Pdf -Leaf)
    Copy-Item -LiteralPath $Pdf -Destination $doc

    $exePath = (Resolve-Path -LiteralPath $Exe).Path
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $exePath -ArgumentList @('-appdata', $ad, $doc) -PassThru
    $firstScreen = $null
    $hwnd = [IntPtr]::Zero
    $justFound = 0
    while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
        if ($p.HasExited) { break }
        # The frame gets destroyed/recreated once during startup (custom title bar),
        # so re-resolve the window every poll instead of caching the first handle.
        $hwnd = [WinProbe]::FindMainWindow($p.Id)
        if ($hwnd -ne [IntPtr]::Zero) {
            if ($justFound -eq 0) { [void][WinProbe]::SetForegroundWindow($hwnd); $justFound = $sw.ElapsedMilliseconds }
            $ratio = Measure-Ink $hwnd
            if ($null -ne $ratio -and $ratio -ge $InkThreshold) {
                $firstScreen = $sw.ElapsedMilliseconds
                break
            }
        }
        Start-Sleep -Milliseconds $PollMs
    }
    $sw.Stop()
    $mem = 0
    $proc = Get-Process -Id $p.Id -ErrorAction SilentlyContinue
    if ($proc) { $mem = [math]::Round($proc.PrivateMemorySize64 / 1MB) }
    if (-not $KeepInstance) {
        if ($proc) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    }
    $rows += [pscustomobject]@{ run = $i; firstScreenMs = $firstScreen; privMB = $mem }
    Write-Output ("run {0}: first-screen={1} ms  priv={2} MB" -f $i, $firstScreen, $mem)
    Start-Sleep -Milliseconds 500
}

$ok = $rows | Where-Object { $null -ne $_.firstScreenMs }
if ($ok.Count -gt 0) {
    $sorted = ($ok | Sort-Object firstScreenMs).firstScreenMs
    $median = if ($sorted.Count % 2) { $sorted[[int]($sorted.Count / 2)] } else { [int](($sorted[$sorted.Count / 2 - 1] + $sorted[$sorted.Count / 2]) / 2) }
    Write-Output ""
    Write-Output ("SUMMARY {0}: n={1} median={2} ms  min={3}  max={4}" -f $Tag, $ok.Count, $median, $sorted[0], $sorted[-1])
} else {
    Write-Output ""
    Write-Output ("SUMMARY {0}: no successful first-screen detection" -f $Tag)
    exit 2
}

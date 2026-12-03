param([string]$action = "capture", [string]$arg = "", [int]$cmd = 0, [int]$procId = 0)

Add-Type @'
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class UiSmoke {
 public delegate bool Cb(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(Cb c,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p,Cb c,IntPtr l);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,string l);
 [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [StructLayout(LayoutKind.Sequential)] public struct R{public int l,t,r,b;}
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out R r);
 [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h,int x,int y,int w,int hgt,bool repaint);
 [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h,IntPtr dc,uint f);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,int dx,int dy,int d,uint e);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte scan,uint f,uint e);
 public static IntPtr Frame(uint pid){ IntPtr f=IntPtr.Zero; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid){ var cb=new StringBuilder(64); GetClassName(h,cb,64); if(cb.ToString()=="SUMATRA_PDF_FRAME") f=h; } return true; },IntPtr.Zero); return f; }
 public static IntPtr Dlg(uint pid){ IntPtr f=IntPtr.Zero; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid){ var cb=new StringBuilder(64); GetClassName(h,cb,64); if(cb.ToString()=="SUMATRA_PAGES_FROM_FILE") f=h; } return true; },IntPtr.Zero); return f; }
 public static IntPtr DeleteDlg(uint pid){ IntPtr f=IntPtr.Zero; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid){ var cb=new StringBuilder(64); GetClassName(h,cb,64); if(cb.ToString()=="SUMATRA_PDF_DELETE_PAGE") f=h; } return true; },IntPtr.Zero); return f; }
 public static IntPtr ConfirmDlg(uint pid){ IntPtr f=IntPtr.Zero; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid){ var cb=new StringBuilder(64); GetClassName(h,cb,64); var t=new StringBuilder(160); GetWindowText(h,t,160); if(cb.ToString()=="#32770" && t.ToString().Contains("删除")) f=h; } return true; },IntPtr.Zero); return f; }
 public static IntPtr MsgBox(uint pid,string titlePart){ IntPtr f=IntPtr.Zero; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid){ var cb=new StringBuilder(64); GetClassName(h,cb,64); var t=new StringBuilder(256); GetWindowText(h,t,256); if(cb.ToString()=="#32770" && (titlePart=="" || t.ToString().Contains(titlePart))) f=h; } return true; },IntPtr.Zero); return f; }
 public static string[] Kids(IntPtr p){ var r=new List<string>(); EnumChildWindows(p,(h,l)=>{ var c=new StringBuilder(64); GetClassName(h,c,64); var t=new StringBuilder(160); GetWindowText(h,t,160); r.Add(h+"|"+c+"|"+t); return true; },IntPtr.Zero); return r.ToArray(); }
}
'@

# V1.0.3: never guess. Use the PID the caller owns; only fall back to a single live
# instance, and refuse to act when several are running (we must not poke someone else's window).
if ($procId -eq 0) {
    $live = @(Get-Process -Name SumatraPDF-Plus -ErrorAction SilentlyContinue)
    if ($live.Count -ne 1) {
        Write-Output ("error: {0} SumatraPDF-Plus instances running, pass -procId <pid>" -f $live.Count)
        Write-Output ("pids: " + (($live | ForEach-Object { $_.Id }) -join ', '))
        exit 3
    }
    $procId = $live[0].Id
}
$frame = [UiSmoke]::Frame($procId)

if ($action -eq "resize") {
    $wh = $arg -split 'x'
    [UiSmoke]::MoveWindow($frame, 8, 8, [int]$wh[0], [int]$wh[1], $true) | Out-Null
    Start-Sleep -Seconds 1
    "resized to $arg"
    exit 0
}

if ($action -eq "capture") {
    Add-Type -AssemblyName System.Drawing
    $r = New-Object UiSmoke+R
    [UiSmoke]::GetWindowRect($frame, [ref]$r) | Out-Null
    $w = $r.r - $r.l
    $h = $r.b - $r.t
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $dc = $g.GetHdc()
    [UiSmoke]::PrintWindow($frame, $dc, 2) | Out-Null
    $g.ReleaseHdc($dc)
    $bmp.Save($arg)
    "captured $arg ${w}x${h}"
    exit 0
}

if ($action -eq "dlg") {
    "frame=$frame dlg=$([UiSmoke]::Dlg($procId))"
    exit 0
}

if ($action -eq "openreplace") {
    [UiSmoke]::PostMessage($frame, 0x111, [IntPtr]509, [IntPtr]0) | Out-Null
    Start-Sleep -Seconds 1
    "dlg=$([UiSmoke]::Dlg($procId))"
    exit 0
}

if ($action -eq "windows") {
    Add-Type @'
using System;using System.Text;using System.Runtime.InteropServices;
public class UiWinList {
 public delegate bool Cb(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(Cb c,IntPtr l);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 public static string[] List(uint pid){ var r=new System.Collections.Generic.List<string>(); EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid){ var c=new StringBuilder(64); GetClassName(h,c,64); var t=new StringBuilder(160); GetWindowText(h,t,160); r.Add(h+"|"+c+"|"+t); } return true; },IntPtr.Zero); return r.ToArray(); }
}
'@
    [UiWinList]::List($procId)
    exit 0
}

if ($action -eq "kidsdelete") {
    $dlg = [UiSmoke]::DeleteDlg($procId)
    "delete dlg=$dlg"
    if ($dlg -ne [IntPtr]::Zero) { [UiSmoke]::Kids($dlg) }
    exit 0
}

if ($action -eq "yesdelete") {
    $dlg = [UiSmoke]::ConfirmDlg($procId)
    if ($dlg -eq [IntPtr]::Zero) { throw "delete confirmation not found" }
    $yes = [IntPtr]::Zero
    foreach ($k in [UiSmoke]::Kids($dlg)) {
        $parts = $k -split '\|', 3
        if ($parts[1] -eq 'Button' -and $parts[2] -eq '是') { $yes = [IntPtr][int64]$parts[0] }
    }
    if ($yes -eq [IntPtr]::Zero) { throw "yes button missing" }
    [UiSmoke]::PostMessage($yes, 0x00F5, [IntPtr]0, [IntPtr]0) | Out-Null
    "delete confirmation accepted"
    exit 0
}

if ($action -eq "filldelete") {
    $dlg = [UiSmoke]::DeleteDlg($procId)
    if ($dlg -eq [IntPtr]::Zero) { throw "delete dialog not found" }
    $edit = [IntPtr]::Zero
    $ok = [IntPtr]::Zero
    foreach ($k in [UiSmoke]::Kids($dlg)) {
        $parts = $k -split '\|', 3
        if ($parts[1] -eq 'Edit') { $edit = [IntPtr][int64]$parts[0] }
        if ($parts[1] -eq 'Button' -and $parts[2] -match 'Delete|删除') { $ok = [IntPtr][int64]$parts[0] }
    }
    if ($edit -eq [IntPtr]::Zero -or $ok -eq [IntPtr]::Zero) { throw "delete controls missing" }
    [UiSmoke]::SendMessage($edit, 0x000C, [IntPtr]0, $arg) | Out-Null
    Start-Sleep -Milliseconds 300
    [UiSmoke]::PostMessage($ok, 0x00F5, [IntPtr]0, [IntPtr]0) | Out-Null
    "delete dialog confirmed: pages $arg"
    exit 0
}

if ($action -eq "cmd") {
    [UiSmoke]::PostMessage($frame, 0x111, [IntPtr]$cmd, [IntPtr]0) | Out-Null
    "cmd $cmd sent"
    exit 0
}

if ($action -eq "fillreplace") {
    $dlg = [UiSmoke]::Dlg($procId)
    if ($dlg -eq [IntPtr]::Zero) { throw "replace dialog not found" }
    $edits = @()
    $ok = [IntPtr]::Zero
    foreach ($k in [UiSmoke]::Kids($dlg)) {
        $parts = $k -split '\|', 3
        if ($parts[1] -eq 'Edit') { $edits += [IntPtr][int64]$parts[0] }
        if ($parts[1] -eq 'Button' -and $parts[2] -eq '确定') { $ok = [IntPtr][int64]$parts[0] }
    }
    if ($edits.Count -lt 3) { throw "edit controls missing" }
    $target, $path, $source = $arg -split '\|', 3
    [UiSmoke]::SendMessage($edits[0], 0x000C, [IntPtr]0, $target) | Out-Null
    [UiSmoke]::SendMessage($edits[1], 0x000C, [IntPtr]0, $path) | Out-Null
    [UiSmoke]::SendMessage($edits[2], 0x000C, [IntPtr]0, $source) | Out-Null
    Start-Sleep -Milliseconds 300
    [UiSmoke]::SendMessage($ok, 0x00F5, [IntPtr]0, [IntPtr]0) | Out-Null
    "replace dialog confirmed: $target <- $path : $source"
    exit 0
}

if ($action -eq "openinsert") {
    [UiSmoke]::PostMessage($frame, 0x111, [IntPtr]508, [IntPtr]0) | Out-Null
    Start-Sleep -Seconds 1
    "dlg=$([UiSmoke]::Dlg($procId))"
    exit 0
}

if ($action -eq "msgboxes") {
    $m = [UiSmoke]::MsgBox($procId, "")
    "msgbox=$m"
    if ($m -ne [IntPtr]::Zero) {
        [UiSmoke]::Kids($m)
    }
    exit 0
}

if ($action -eq "clickmsg") {
    $title, $text = $arg -split '\|', 2
    $m = [UiSmoke]::MsgBox($procId, $title)
    if ($m -eq [IntPtr]::Zero) { throw "message box '$title' not found" }
    $btn = [IntPtr]::Zero
    foreach ($k in [UiSmoke]::Kids($m)) {
        $parts = $k -split '\|', 3
        if ($parts[1] -eq 'Button' -and ($parts[2] -eq $text -or $parts[2] -match $text)) { $btn = [IntPtr][int64]$parts[0] }
    }
    if ($btn -eq [IntPtr]::Zero) { throw "button '$text' not found" }
    [UiSmoke]::PostMessage($btn, 0x00F5, [IntPtr]0, [IntPtr]0) | Out-Null
    "clicked $text on $title"
    exit 0
}

if ($action -eq "closeframe") {
    [UiSmoke]::PostMessage($frame, 0x0010, [IntPtr]0, [IntPtr]0) | Out-Null
    "WM_CLOSE sent"
    exit 0
}

if ($action -eq "clickrel") {
    $x, $y, $button = $arg -split ',', 3
    $r = New-Object UiSmoke+R
    [UiSmoke]::GetWindowRect($frame, [ref]$r) | Out-Null
    $sx = $r.l + [int]$x
    $sy = $r.t + [int]$y
    [UiSmoke]::SetForegroundWindow($frame) | Out-Null
    [UiSmoke]::SetCursorPos($sx, $sy) | Out-Null
    Start-Sleep -Milliseconds 200
    if ($button -eq 'right') {
        [UiSmoke]::mouse_event(0x0008, 0, 0, 0, 0)
        [UiSmoke]::mouse_event(0x0010, 0, 0, 0, 0)
    } else {
        [UiSmoke]::mouse_event(0x0002, 0, 0, 0, 0)
        [UiSmoke]::mouse_event(0x0004, 0, 0, 0, 0)
    }
    "clicked at $sx,$sy"
    exit 0
}

if ($action -eq "ctrlx") {
    [UiSmoke]::SetForegroundWindow($frame) | Out-Null
    Start-Sleep -Milliseconds 200
    [UiSmoke]::keybd_event(0x11, 0, 0, 0)
    [UiSmoke]::keybd_event(0x58, 0, 0, 0)
    Start-Sleep -Milliseconds 100
    [UiSmoke]::keybd_event(0x58, 0, 2, 0)
    [UiSmoke]::keybd_event(0x11, 0, 2, 0)
    "Ctrl+X sent"
    exit 0
}

if ($action -eq "opendoc") {
    $dlg = [UiSmoke]::MsgBox($procId, "打开")
    if ($dlg -eq [IntPtr]::Zero) { throw "open dialog not found" }
    $edit = [IntPtr]::Zero
    $ok = [IntPtr]::Zero
    foreach ($k in [UiSmoke]::Kids($dlg)) {
        $parts = $k -split '\|', 3
        if ($parts[1] -eq 'Edit' -and $edit -eq [IntPtr]::Zero) { $edit = [IntPtr][int64]$parts[0] }
        if ($parts[1] -eq 'Button' -and $parts[2] -match '打开') { $ok = [IntPtr][int64]$parts[0] }
    }
    if ($edit -eq [IntPtr]::Zero -or $ok -eq [IntPtr]::Zero) { throw "open dialog controls missing" }
    [UiSmoke]::SendMessage($edit, 0x000C, [IntPtr]0, $arg) | Out-Null
    Start-Sleep -Milliseconds 300
    [UiSmoke]::PostMessage($ok, 0x00F5, [IntPtr]0, [IntPtr]0) | Out-Null
    "opened $arg"
    exit 0
}

if ($action -eq "ctrltab") {
    [UiSmoke]::SetForegroundWindow($frame) | Out-Null
    Start-Sleep -Milliseconds 200
    [UiSmoke]::keybd_event(0x11, 0, 0, 0)
    [UiSmoke]::keybd_event(0x09, 0, 0, 0)
    Start-Sleep -Milliseconds 100
    [UiSmoke]::keybd_event(0x09, 0, 2, 0)
    [UiSmoke]::keybd_event(0x11, 0, 2, 0)
    "Ctrl+Tab sent"
    exit 0
}

if ($action -eq "goto") {
    [UiSmoke]::SetForegroundWindow($frame) | Out-Null
    Start-Sleep -Milliseconds 200
    [UiSmoke]::keybd_event(0x11, 0, 0, 0)
    [UiSmoke]::keybd_event(0x47, 0, 0, 0)
    Start-Sleep -Milliseconds 100
    [UiSmoke]::keybd_event(0x47, 0, 2, 0)
    [UiSmoke]::keybd_event(0x11, 0, 2, 0)
    Start-Sleep -Milliseconds 300
    foreach ($ch in $arg.ToCharArray()) {
        $vk = [int][char]$ch
        [UiSmoke]::keybd_event([byte]$vk, 0, 0, 0)
        [UiSmoke]::keybd_event([byte]$vk, 0, 2, 0)
        Start-Sleep -Milliseconds 40
    }
    [UiSmoke]::keybd_event(0x0D, 0, 0, 0)
    [UiSmoke]::keybd_event(0x0D, 0, 2, 0)
    "goto $arg sent"
    exit 0
}

if ($action -eq "wheel") {
    $x, $y, $delta = $arg -split ',', 3
    $r = New-Object UiSmoke+R
    [UiSmoke]::GetWindowRect($frame, [ref]$r) | Out-Null
    [UiSmoke]::SetForegroundWindow($frame) | Out-Null
    [UiSmoke]::SetCursorPos($r.l + [int]$x, $r.t + [int]$y) | Out-Null
    Start-Sleep -Milliseconds 200
    [UiSmoke]::mouse_event(0x0800, 0, 0, [int]$delta, 0)
    "wheel $delta at $x,$y sent"
    exit 0
}

if ($action -eq "fillsave") {
    $title, $path = $arg -split '\|', 2
    $dlg = [UiSmoke]::MsgBox($procId, $title)
    if ($dlg -eq [IntPtr]::Zero) { throw "save dialog '$title' not found" }
    $edit = [IntPtr]::Zero
    $ok = [IntPtr]::Zero
    foreach ($k in [UiSmoke]::Kids($dlg)) {
        $parts = $k -split '\|', 3
        if ($parts[1] -eq 'Edit' -and $edit -eq [IntPtr]::Zero) { $edit = [IntPtr][int64]$parts[0] }
        if ($parts[1] -eq 'Button' -and $parts[2] -match '保存|Save') { $ok = [IntPtr][int64]$parts[0] }
    }
    if ($edit -eq [IntPtr]::Zero -or $ok -eq [IntPtr]::Zero) { throw "save dialog controls missing" }
    [UiSmoke]::SendMessage($edit, 0x000C, [IntPtr]0, $path) | Out-Null
    Start-Sleep -Milliseconds 300
    [UiSmoke]::PostMessage($ok, 0x00F5, [IntPtr]0, [IntPtr]0) | Out-Null
    "save dialog filled: $path"
    exit 0
}

if ($action -eq "drag") {
    $x1, $y1, $x2, $y2 = $arg -split ',', 4
    $r = New-Object UiSmoke+R
    [UiSmoke]::GetWindowRect($frame, [ref]$r) | Out-Null
    [UiSmoke]::SetForegroundWindow($frame) | Out-Null
    [UiSmoke]::SetCursorPos($r.l + [int]$x1, $r.t + [int]$y1) | Out-Null
    Start-Sleep -Milliseconds 300
    [UiSmoke]::mouse_event(0x0002, 0, 0, 0, 0)
    Start-Sleep -Milliseconds 200
    $steps = 12
    for ($i = 1; $i -le $steps; $i++) {
        $xx = $r.l + [int]$x1 + ([int]$x2 - [int]$x1) * $i / $steps
        $yy = $r.t + [int]$y1 + ([int]$y2 - [int]$y1) * $i / $steps
        [UiSmoke]::SetCursorPos($xx, $yy) | Out-Null
        Start-Sleep -Milliseconds 40
    }
    Start-Sleep -Milliseconds 300
    [UiSmoke]::mouse_event(0x0004, 0, 0, 0, 0)
    "dragged $x1,$y1 -> $x2,$y2"
    exit 0
}

if ($action -eq "key") {
    $vk = [int]$arg
    [UiSmoke]::SetForegroundWindow($frame) | Out-Null
    Start-Sleep -Milliseconds 200
    [UiSmoke]::keybd_event([byte]$vk, 0, 0, 0)
    Start-Sleep -Milliseconds 100
    [UiSmoke]::keybd_event([byte]$vk, 0, 2, 0)
    "key $vk sent"
    exit 0
}

throw "unknown action $action"



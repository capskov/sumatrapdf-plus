# Dump every top-level window of a given PID (class, title, visibility, rect).
# usage: pwsh -File tests/v103/pw_list_windows.ps1 -Pid 1234
param([Parameter(Mandatory = $true)][int]$Pid)

Add-Type @'
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class WinDump103 {
 public delegate bool Cb(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(Cb c,IntPtr l);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
 public static string[] List(uint pid){
   var r=new List<string>();
   EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid){
      var c=new StringBuilder(64); GetClassName(h,c,64);
      var t=new StringBuilder(256); GetWindowText(h,t,256);
      r.Add(string.Format("{0}|{1}|{2}|visible={3} enabled={4}", h, c, t, IsWindowVisible(h), IsWindowEnabled(h)));
   } return true; },IntPtr.Zero);
   return r.ToArray();
 }
}
'@
[WinDump103]::List([uint32]$Pid)

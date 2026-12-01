# restore-fg-elevated.ps1 -- self-elevate, minimize the RDP client window
# owned by TwinSession.exe, then bring DeepSeek Harness to foreground.
# ASCII only (PS5.1 under elevated SYSTEM/GBK chain).
$log = Join-Path $PSScriptRoot "restore-fg.log"
function L([string]$s) { Add-Content -Path $log -Value ((Get-Date -Format "HH:mm:ss") + " " + $s) }

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
if (-not $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
  Start-Process -FilePath "powershell.exe" -ArgumentList $argLine -Verb RunAs
  L "ELEVATE REQ"
  exit 0
}
L "ADMIN branch"

$src = @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class RF {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  public static List<IntPtr> ByPid(uint want){
    var res=new List<IntPtr>();
    EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p);
      if(p==want && IsWindowVisible(h)) res.Add(h); return true; }, IntPtr.Zero);
    return res;
  }
  public static IntPtr FindHarness(){
    IntPtr found=IntPtr.Zero;
    EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p);
      if(!IsWindowVisible(h)) return true;
      var sb=new StringBuilder(512); GetWindowTextW(h,sb,512); string t=sb.ToString();
      if(t.IndexOf("DeepSeek Harness")>=0 && t.IndexOf("Harness")>=0){ found=h; return false; }
      return true; }, IntPtr.Zero);
    return found;
  }
  public static string Fg(){ var h=GetForegroundWindow(); var s=new StringBuilder(256); GetWindowTextW(h,s,256); uint p; GetWindowThreadProcessId(h,out p); return "hwnd="+h+" pid="+p+" title="+s; }
}
'@
try { Add-Type -TypeDefinition $src -ErrorAction Stop } catch { L "ADDTYPE_ERR $($_.Exception.Message)"; exit 1 }
L "BEFORE $([RF]::Fg())"

$twin = Get-Process TwinSession -ErrorAction SilentlyContinue
foreach ($t in $twin) {
  $wins = [RF]::ByPid([uint32]$t.Id)
  L "TWIN pid=$($t.Id) windows=$($wins.Count)"
  foreach ($w in $wins) {
    $ok = [RF]::ShowWindow($w, 6)   # SW_MINIMIZE
    L "MINIMIZE hwnd=$w ok=$ok"
  }
}
Start-Sleep -Milliseconds 600
$h = [RF]::FindHarness()
L "HARNESS hwnd=$h"
if ($h -ne [IntPtr]::Zero) { [RF]::SetForegroundWindow($h) | Out-Null }
Start-Sleep -Milliseconds 600
L "AFTER $([RF]::Fg())"
L "DONE"

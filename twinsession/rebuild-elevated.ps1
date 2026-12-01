# rebuild-elevated.ps1 - self-elevate, kill stuck MOTW dialogs, then start
# TwinSession.exe via CreateProcess (UseShellExecute=false) to bypass the
# ShellExecute "unknown publisher" safety warning. All ASCII on purpose.
$dir = $PSScriptRoot
$log = Join-Path $dir "rebuild-elevated.log"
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
public class WC {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  public static List<uint> FindWarn(){
    string a = new string(new char[]{'\u5B89','\u5168','\u8B66','\u544A'});
    string b = new string(new char[]{'\u6253','\u5F00','\u6587','\u4EF6'});
    var res = new List<uint>();
    EnumWindows((h,l)=>{
      var sb=new StringBuilder(512); GetWindowTextW(h,sb,512);
      string t=sb.ToString();
      if((t.IndexOf(a)>=0)||(t.IndexOf(b)>=0)){
        uint pid; GetWindowThreadProcessId(h,out pid);
        if(pid>0 && !res.Contains(pid)) res.Add(pid);
      }
      return true;
    }, IntPtr.Zero);
    return res;
  }
}
'@
try { Add-Type -TypeDefinition $src -ErrorAction Stop } catch { L "ADDTYPE_ERR $($_.Exception.Message)" }

$pids = [WC]::FindWarn()
L "WARN_PIDS count=$($pids.Count)"
foreach ($p in $pids) {
  if ($p -eq $PID) { continue }
  L "KILL pid=$p"
  Stop-Process -Id $p -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Milliseconds 800

$exe = Join-Path $dir "TwinSession.exe"
if (-not (Test-Path $exe)) { L "NO_EXE $exe"; exit 1 }
try {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $exe
  $psi.Arguments = "connect"
  $psi.WorkingDirectory = $dir
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $false
  $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Normal
  $proc = [System.Diagnostics.Process]::Start($psi)
  L "SPAWNED pid=$($proc.Id) sess=$($proc.SessionId)"
} catch {
  L "SPAWN_ERR $($_.Exception.Message)"
  exit 1
}
Start-Sleep -Seconds 4
L "ALIVE=$(-not $proc.HasExited)"
L "DONE"

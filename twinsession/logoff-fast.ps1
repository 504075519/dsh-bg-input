# logoff-fast.ps1 - log off all child sessions using WTSLogoffSession(wait=false),
# which does not hang on already-disconnected sessions. Self-elevates via UAC.
$log = Join-Path $PSScriptRoot "logoff-fast.log"
function L([string]$s) { Add-Content -Path $log -Value ((Get-Date -Format "HH:mm:ss") + " " + $s) }

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
if (-not $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  L "ELEVATE"
  $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
  Start-Process -FilePath "powershell.exe" -ArgumentList $argLine -Verb RunAs -Wait
  exit 0
}
L "ADMIN"

Add-Type @'
using System;
using System.Runtime.InteropServices;
public class LO {
  [DllImport("wtsapi32.dll", SetLastError=true)] public static extern bool WTSEnumerateSessionsW(IntPtr h,int r,int v,out IntPtr pp,out int c);
  [DllImport("wtsapi32.dll")] public static extern void WTSFreeMemory(IntPtr p);
  [DllImport("wtsapi32.dll", SetLastError=true)] public static extern bool WTSLogoffSession(IntPtr h,uint sid,bool wait);
  [StructLayout(LayoutKind.Sequential)] public struct SI { public int SessionId; public IntPtr name; public int State; }
}
'@
$pp=[IntPtr]::Zero; $c=0
[void][LO]::WTSEnumerateSessionsW([IntPtr]::Zero,0,1,[ref]$pp,[ref]$c)
$sz=[Runtime.InteropServices.Marshal]::SizeOf([type][LO+SI])
$targets=@()
for($i=0;$i -lt $c;$i++){
  $p=[IntPtr]::Add($pp,$i*$sz)
  $si=[Runtime.InteropServices.Marshal]::PtrToStructure($p,[type][LO+SI])
  L "SESS id=$($si.SessionId) state=$($si.State)"
  if($si.SessionId -gt 1 -and $si.State -ne 0){ $targets += [uint32]$si.SessionId }
}
[LO]::WTSFreeMemory($pp)
foreach($sid in $targets){
  $ok=[LO]::WTSLogoffSession([IntPtr]::Zero,$sid,$false)
  L "LOGOFF sid=$sid wait=false ok=$ok err=$([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
}
Start-Sleep -Seconds 2
L "DONE"

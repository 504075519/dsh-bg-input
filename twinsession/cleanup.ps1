# cleanup.ps1 - stop BetterGI and log off the existing child session, so
# TwinSession.connect can be tested from a clean state. Self-elevates via UAC.
$log = Join-Path $PSScriptRoot "cleanup.log"
function L([string]$s) {
  Add-Content -Path $log -Value ((Get-Date -Format "HH:mm:ss") + " " + $s)
}

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
$isAdmin = $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
L "START admin=$isAdmin sess=$((Get-Process -Id $PID).SessionId)"

if (-not $isAdmin) {
  $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
  Start-Process -FilePath "powershell.exe" -ArgumentList $argLine -Verb RunAs -Wait
  L "ELEVATED CHILD DONE"
  exit 0
}

L "ADMIN branch"
# Stop all BetterGI processes.
$bgi = Get-Process BetterGI -ErrorAction SilentlyContinue
foreach ($p in $bgi) {
  L "STOP BetterGI pid=$($p.Id) sess=$($p.SessionId)"
  Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Seconds 2

# Log off the child session via TwinSession.exe logoff.
$exe = Join-Path $PSScriptRoot "TwinSession.exe"
L "LOGOFF via $exe"
Start-Process -FilePath $exe -ArgumentList "logoff" -WorkingDirectory $PSScriptRoot -Wait
Start-Sleep -Seconds 2

# Enumerate sessions to confirm child session gone.
Add-Type @'
using System;
using System.Runtime.InteropServices;
public class CLW {
  [DllImport("wtsapi32.dll")] public static extern bool WTSEnumerateSessionsW(IntPtr h,int r,int v,out IntPtr pp,out int c);
  [DllImport("wtsapi32.dll")] public static extern void WTSFreeMemory(IntPtr p);
  [StructLayout(LayoutKind.Sequential)] public struct SI { public int SessionId; public IntPtr name; public int State; }
}
'@
$pp = [IntPtr]::Zero; $c = 0
$ok = [CLW]::WTSEnumerateSessionsW([IntPtr]::Zero,0,1,[ref]$pp,[ref]$c)
$sz = [Runtime.InteropServices.Marshal]::SizeOf([type][CLW+SI])
for ($i=0; $i -lt $c; $i++) {
  $p = [IntPtr]::Add($pp,$i*$sz)
  $si = [Runtime.InteropServices.Marshal]::PtrToStructure($p,[type][CLW+SI])
  $nm = [Runtime.InteropServices.Marshal]::PtrToStringUni($si.name)
  L "SESS id=$($si.SessionId) name=$nm state=$($si.State)"
}
[CLW]::WTSFreeMemory($pp)
L "DONE"

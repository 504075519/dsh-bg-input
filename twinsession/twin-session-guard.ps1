# twin-session-guard.ps1 - watchdog for the RDP host process (TwinSession.exe).
# Install with twin-install-session-guard.ps1 so it runs every 5 minutes in the
# logged-on user's session with a highest (admin) token - no UAC prompt, no
# foreground steal. If the host process died while the child desktop still
# exists, rebuild it and restore whatever window the user had in foreground.
# ASCII only on purpose: PS5.1 decodes BOM-less UTF-8 as GBK.
param([switch]$CheckOnly)

$dir = $PSScriptRoot
$log = Join-Path $dir "twin-session-guard.log"
function L([string]$s) { Add-Content -Path $log -Value ((Get-Date -Format "yyyy-MM-dd HH:mm:ss") + " " + $s) }

$id   = [Security.Principal.WindowsIdentity]::GetCurrent()
$adm  = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$sess = (Get-Process -Id $PID).SessionId
L "TICK pid=$PID adm=$adm sess=$sess checkOnly=$CheckOnly"

if (-not $adm) {
  L "NOT ADMIN, self-elevating (UAC prompt expected when run by hand)"
  $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
  if ($CheckOnly) { $argLine += " -CheckOnly" }
  Start-Process -FilePath "powershell.exe" -ArgumentList $argLine -Verb RunAs
  exit 0
}

$hosts = @(Get-Process -Name TwinSession -ErrorAction SilentlyContinue)
if ($hosts.Count -gt 0) {
  # Host alive - make sure its RDP window stays minimized so it never covers
  # whatever the user is doing.
  try {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class TGH {
  public delegate bool EP(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EP cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  public static int Minimize(uint want){
    int n=0;
    EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p);
      if(p==want && IsWindowVisible(h)){ ShowWindow(h,6); n++; } return true; }, IntPtr.Zero);
    return n;
  }
}
'@ -ErrorAction Stop
    foreach ($h in $hosts) { L "MINIMIZE pid=$($h.Id) wins=$([TGH]::Minimize([uint32]$h.Id))" }
  } catch { L "MINIMIZE_ERR $($_.Exception.Message)" }
  exit 0
}
L "HOST MISSING"
if ($CheckOnly) { L "CHECKONLY skip rebuild"; exit 0 }

$rb = Join-Path $dir "rebuild-elevated.ps1"
if (-not (Test-Path $rb)) { L "NO_REBUILD_SCRIPT $rb"; exit 1 }

# Remember the user's current foreground before any window pops up.
$before = [IntPtr]::Zero
try {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class TGF {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
}
'@ -ErrorAction Stop
  $before = [TGF]::GetForegroundWindow()
} catch { L "FG_GET_ERR $($_.Exception.Message)" }
L "FG_BEFORE hwnd=$before"

L "REBUILD invoke"
try { & $rb } catch { L "REBUILD_ERR $($_.Exception.Message)" }
Start-Sleep -Seconds 4
$after = @(Get-Process -Name TwinSession -ErrorAction SilentlyContinue)
L "REBUILD hostCount=$($after.Count)"

# RDP ActiveX calls Activate() on start - minimize its window and put the
# user's original foreground back. Never hardcode a specific app title.
foreach ($h in $after) {
  try { L "MINIMIZE pid=$($h.Id) wins=$([TGH]::Minimize([uint32]$h.Id))" } catch {}
}
if ($before -ne [IntPtr]::Zero) {
  try { [TGF]::SetForegroundWindow($before) | Out-Null; L "FG_RESTORED" } catch { L "FG_SET_ERR $($_.Exception.Message)" }
}
L "DONE"

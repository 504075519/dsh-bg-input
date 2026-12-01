# fix-now.ps1 - one-shot repair: elevate once, rebuild the RDP host if dead,
# install the 5-min host guard, then restore the window the user had in front.
# ASCII only on purpose: PS5.1 decodes BOM-less UTF-8 as GBK.
$dir = $PSScriptRoot
$log = Join-Path $dir "fix-now.log"
function L([string]$s) { Add-Content -Path $log -Value ((Get-Date -Format "yyyy-MM-dd HH:mm:ss") + " " + $s) }

$id  = [Security.Principal.WindowsIdentity]::GetCurrent()
$adm = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $adm) {
  $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
  Start-Process -FilePath "powershell.exe" -ArgumentList $argLine -Verb RunAs
  L "ELEVATE REQ"
  exit 0
}
L "ADMIN branch"

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class FX {
  public delegate bool EP(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EP cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public static int Min(uint want){ int n=0; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==want && IsWindowVisible(h)){ ShowWindow(h,6); n++; } return true; }, IntPtr.Zero); return n; }
}
'@
$before = [FX]::GetForegroundWindow()
L "FG_BEFORE hwnd=$before"

# 1. Rebuild host if missing.
$hosts = @(Get-Process -Name TwinSession -ErrorAction SilentlyContinue)
if ($hosts.Count -eq 0) {
  L "HOST MISSING -> rebuild"
  $rb = Join-Path $dir "rebuild-elevated.ps1"
  if (Test-Path $rb) { & $rb } else { L "NO_REBUILD_SCRIPT" }
  Start-Sleep -Seconds 5
  $after = @(Get-Process -Name TwinSession -ErrorAction SilentlyContinue)
  L "HOST_AFTER count=$($after.Count)"
  foreach ($h in $after) { L "MINIMIZE pid=$($h.Id) wins=$([FX]::Min([uint32]$h.Id))" }
} else {
  L "HOST ALIVE count=$($hosts.Count)"
  foreach ($h in $hosts) { L "MINIMIZE pid=$($h.Id) wins=$([FX]::Min([uint32]$h.Id))" }
}

# 2. Install the 5-min host guard task.
$inst = Join-Path $dir "twin-install-session-guard.ps1"
if (Test-Path $inst) { & $inst } else { L "NO_INSTALLER" }

# 3. Put the user's original foreground back.
Start-Sleep -Milliseconds 1000
if ($before -ne [IntPtr]::Zero) { [FX]::SetForegroundWindow($before) | Out-Null; L "FG_RESTORED hwnd=$before" }
L "DONE"

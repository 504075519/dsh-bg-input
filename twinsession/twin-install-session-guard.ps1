# twin-install-session-guard.ps1 - install/uninstall the RDP-host watchdog.
# Registers a scheduled task that runs every 5 minutes in the CURRENT
# interactive user's session with a highest (admin) token. /IT uses the
# interactive token (no stored password, runs only while the user is logged
# on); /RL HIGHEST gives the elevated token silently. So each tick can
# minimize/rebuild the RDP host WITHOUT a UAC prompt and WITHOUT stealing the
# foreground. Installation itself needs a one-time UAC elevation.
param([switch]$Uninstall)

$dir  = $PSScriptRoot
$log  = Join-Path $dir "twin-install-session-guard.log"
$name = 'TwinSessionGuard'
$guard = Join-Path $dir 'twin-session-guard.ps1'
function L([string]$s) { Add-Content -Path $log -Value ((Get-Date -Format "yyyy-MM-dd HH:mm:ss") + " " + $s) }

$id   = [Security.Principal.WindowsIdentity]::GetCurrent()
$adm  = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $adm) {
  $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
  if ($Uninstall) { $argLine += " -Uninstall" }
  Start-Process -FilePath "powershell.exe" -ArgumentList $argLine -Verb RunAs
  L "ELEVATE REQ"
  exit 0
}
$user = $id.Name
L "INSTALL admin=$adm user=$user uninstall=$Uninstall"

& schtasks /Delete /TN $name /F 2>&1 | Out-Null
if ($Uninstall) { L "REMOVED $name"; exit 0 }

if (-not (Test-Path $guard)) { L "NO_GUARD $guard"; exit 1 }

$tr = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -NonInteractive -WindowStyle Hidden -File "{0}"' -f $guard
# /IT = run with the interactive token of $user (no password needed);
# /RL HIGHEST = elevated token so the guard can touch an elevated RDP window.
$out = & schtasks /Create /TN $name /TR $tr /SC MINUTE /MO 5 /RU $user /IT /RL HIGHEST /F 2>&1 | Out-String
L "CREATE exit=$LASTEXITCODE : $out"

$q = & schtasks /Query /TN $name /FO LIST /V 2>&1 | Out-String
L "QUERY: $q"
L "DONE"

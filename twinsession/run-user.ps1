# run-user.ps1 - run TwinSession.exe in the interactive user session (session 1)
# with an elevated admin token. Self-elevates via UAC if not admin.
# Unlike run-system.ps1, this does NOT use a SYSTEM scheduled task (session 0),
# because WTS child-session queries and the RDP ActiveX require a real user session.
param(
  [string]$Cmd = "status",
  [switch]$NoWait
)

$exe = Join-Path $PSScriptRoot "TwinSession.exe"
$log = Join-Path $PSScriptRoot "run-user.log"
function L([string]$s) {
  Add-Content -Path $log -Value ((Get-Date -Format "HH:mm:ss") + " " + $s)
}

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
$isAdmin = $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
L "START admin=$isAdmin cmd=$Cmd sess=$((Get-Process -Id $PID).SessionId)"

if (-not $isAdmin) {
  $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`" -Cmd $Cmd"
  if ($NoWait) { $argLine += " -NoWait" }
  Start-Process -FilePath "powershell.exe" -ArgumentList $argLine -Verb RunAs -Wait
  L "ELEVATED CHILD DONE"
  exit 0
}

L "ADMIN branch exe=$exe exists=$(Test-Path $exe)"
if ($NoWait) {
  $p = Start-Process -FilePath $exe -ArgumentList $Cmd -WorkingDirectory $PSScriptRoot -PassThru
  L "SPAWNED pid=$($p.Id) sess=$($p.SessionId)"
} else {
  Start-Process -FilePath $exe -ArgumentList $Cmd -WorkingDirectory $PSScriptRoot -Wait
  L "WAIT DONE"
}

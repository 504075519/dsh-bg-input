# run-system.ps1 - run an exe as SYSTEM via one-shot scheduled task, silently.
# Self-elevates with UAC if not admin (operator pre-authorized).
param(
  [string]$Exe = "",
  [string]$ExeArgs = "",
  [string]$TaskName = "__twinsession_run__"
)

$log = Join-Path $PSScriptRoot "run-system.log"
function L([string]$s) {
  $t = Get-Date -Format "HH:mm:ss"
  Add-Content -Path $log -Value "$t $s"
}

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
$isAdmin = $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
L "START admin=$isAdmin exe=$Exe args=$ExeArgs"

if (-not $isAdmin) {
  $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`" -Exe `"$Exe`" -ExeArgs `"$ExeArgs`" -TaskName $TaskName"
  Start-Process -FilePath "powershell.exe" -ArgumentList $argLine -Verb RunAs -Wait
  L "ELEVATED PARENT DONE"
  exit 0
}

L "ADMIN branch"
# Build the task command line.
$tr = "`"$Exe`""
if ($ExeArgs -ne "") { $tr = "$tr $ExeArgs" }
L "TR=$tr"

# Remove stale task if any.
schtasks /delete /tn $TaskName /f 2>&1 | Out-Null
# Create one-shot SYSTEM task at highest run level.
$create = schtasks /create /tn $TaskName /tr $tr /sc once /st 00:00 /ru SYSTEM /rl highest /f 2>&1
L "CREATE: $($create -join ' ')"
$run = schtasks /run /tn $TaskName 2>&1
L "RUN: $($run -join ' ')"

# Poll until task is no longer running (max 30s).
$done = $false
for ($i = 0; $i -lt 30; $i++) {
  Start-Sleep -Seconds 1
  $q = schtasks /query /tn $TaskName /fo LIST 2>&1 | Out-String
  if ($q -match "Status:\s+Ready") { $done = $true; break }
}
L "DONE=$done polls=$i"

# Clean up task.
schtasks /delete /tn $TaskName /f 2>&1 | Out-Null
L "DELETED TASK"

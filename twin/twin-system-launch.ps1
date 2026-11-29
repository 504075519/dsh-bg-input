# 一键拉起子会话 agent：先自提权，再用 SYSTEM 计划任务跑 twin-system-agent.ps1。
param([string]$Probe = '')
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot '_common.ps1')
if (-not $Probe) { $Probe = Join-Path $ScriptDir 'twin-system-agent.ps1' }
$log = Join-Path $ScriptDir 'twin-system-launch-status.txt'
Remove-Item $log -Force -ErrorAction SilentlyContinue
function L($m) { Out-File -FilePath $log -Append -Encoding utf8 -InputObject $m }

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$adm = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
L "admin=$adm pid=$PID"
if (-not $adm) {
  L "self-elevating..."
  Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Probe `"$Probe`"" -Verb RunAs
  exit
}

$tn = '__twin_system_launch__'
$tr = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -NonInteractive -File "{0}"' -f $Probe
schtasks /Delete /TN $tn /F 2>&1 | Out-Null
$a = schtasks /Create /TN $tn /TR $tr /SC ONCE /ST 23:59 /RU SYSTEM /RL HIGHEST /F 2>&1
L "CREATE: $a"
$b = schtasks /Run /TN $tn 2>&1
L "RUN: $b"
Start-Sleep -Seconds 8
$base = [IO.Path]::GetFileNameWithoutExtension($Probe)
foreach ($candidate in @("$base-status.txt", "twin-system-agent-status.txt")) {
  $p = Join-Path (Split-Path $Probe) $candidate
  if (Test-Path $p) { L "=== $candidate ==="; L (Get-Content $p -Raw) }
}
schtasks /Delete /TN $tn /F 2>&1 | Out-Null
L "DONE"

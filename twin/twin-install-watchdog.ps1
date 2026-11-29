param([switch]$Uninstall)
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot '_common.ps1')
$log = Join-Path $ScriptDir 'twin-install-status.txt'
Remove-Item $log -Force -ErrorAction SilentlyContinue
function L($m) { Out-File -FilePath $log -Append -Encoding utf8 -InputObject $m }

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$adm = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $adm) {
  L "self-elevating..."
  $extra = ''
  if ($Uninstall) { $extra = ' -Uninstall' }
  Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"$extra" -Verb RunAs
  exit
}
L "admin=$adm pid=$PID uninstall=$Uninstall"

$wd = Join-Path $ScriptDir 'twin-watchdog.ps1'
$tr = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -NonInteractive -File "{0}"' -f $wd

schtasks /Delete /TN $TaskName /F 2>&1 | Out-Null
if ($Uninstall) { L "removed $TaskName"; exit }

$out = & schtasks /Create /TN $TaskName /TR $tr /SC MINUTE /MO 5 /RU SYSTEM /RL HIGHEST /F 2>&1 | Out-String
L "CREATE exit=$LASTEXITCODE out=$out"
$q = & schtasks /Query /TN $TaskName /FO LIST 2>&1 | Out-String
L "QUERY exit=$LASTEXITCODE out=$q"
$run = & schtasks /Run /TN $TaskName 2>&1 | Out-String
L "RUN exit=$LASTEXITCODE out=$run"
L "DONE"

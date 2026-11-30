# restart-term.ps1 - restart TermService to reset a stuck RDP server stack.
# Self-elevates via UAC. Console session is unaffected by an RDP service restart.
$log = Join-Path $PSScriptRoot "restart-term.log"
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
$svc = Get-Service TermService
L "BEFORE status=$($svc.Status)"
$sdl = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\TermService\Parameters" -Name ServiceDll).ServiceDll
L "ServiceDll=$sdl"
net stop termservice /y 2>&1 | ForEach-Object { L "STOP $_" }
Start-Sleep -Seconds 2
net start termservice 2>&1 | ForEach-Object { L "START $_" }
Start-Sleep -Seconds 3
L "AFTER status=$((Get-Service TermService).Status)"
L "DONE"

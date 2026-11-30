param(
  [switch]$Inject,
  [string]$NodeExe = '',
  [string]$Agent = '',
  [int]$SessionId = 0
)
$ErrorActionPreference = 'Continue'
$self = $PSCommandPath
$log = Join-Path $PSScriptRoot 'twin-launch2-status.txt'
function L($m){ try{ Add-Content -Path $log -Value ([string]$m) -Encoding UTF8 }catch{} }
Remove-Item $log -Force -ErrorAction SilentlyContinue

$agent = if ($Agent) { $Agent } else { Join-Path $PSScriptRoot 'twin-agent.mjs' }
$tn = '__twin_inject2__'
$argsFile = Join-Path $PSScriptRoot 'inject-args.txt'

# The SYSTEM branch reads paths from a plain-ASCII args file instead of the
# command line: node.exe's path may contain spaces ("DeepSeek Harness"), which
# schtasks /TR cannot carry through nested quotes reliably.
if ($Inject -and (Test-Path $argsFile)) {
  $lines = @(Get-Content $argsFile -ErrorAction SilentlyContinue)
  if ($lines.Count -ge 3) {
    $NodeExe = $lines[0]
    $agent = $lines[1]
    $SessionId = [int]$lines[2]
    L "ARGS_FROM_FILE node=$NodeExe agent=$agent sid=$SessionId"
  }
}

$id  = [Security.Principal.WindowsIdentity]::GetCurrent()
$adm = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if ($Inject) {
  # SYSTEM branch: never reads config.ps1 (GBK chain + $MyInvocation pitfalls).
  # All absolute paths arrive as parameters from the elevated parent.
  L "INJECT user=$($id.Name) admin=$adm session=$SessionId"
  if (-not $NodeExe -or -not (Test-Path $NodeExe)) { L "NODE_MISSING=$NodeExe"; exit 1 }
  if (-not (Test-Path $agent)) { L "AGENT_MISSING=$agent"; exit 1 }
  try {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class SYSA2 {
  [DllImport("wtsapi32.dll",SetLastError=true)] public static extern bool WTSQueryUserToken(uint session,out IntPtr tok);
  [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateProcessAsUserW")]
  public static extern bool CPAU(IntPtr tok,string app,string cmd,IntPtr pa,IntPtr ta,bool inh,uint flags,IntPtr env,string dir,IntPtr si,IntPtr pi);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  public static string Launch(uint session,string exe,string cmd){
    IntPtr tok;
    if(!WTSQueryUserToken(session,out tok)) return "WTS_FAIL_ERR="+Marshal.GetLastWin32Error();
    IntPtr si=Marshal.AllocHGlobal(104);
    for(int i=0;i<104;i++) Marshal.WriteByte(si,i,0);
    Marshal.WriteInt32(si,0,104);
    IntPtr pi=Marshal.AllocHGlobal(32);
    for(int i=0;i<32;i++) Marshal.WriteByte(pi,i,0);
    bool ok=CPAU(tok,exe,cmd,IntPtr.Zero,IntPtr.Zero,false,0x08000000,IntPtr.Zero,null,si,pi);
    int err=Marshal.GetLastWin32Error();
    int pid=Marshal.ReadInt32(pi,16);
    CloseHandle(tok);
    Marshal.FreeHGlobal(si); Marshal.FreeHGlobal(pi);
    return "CPAU ok="+ok+" pid="+pid+" err="+err;
  }
}
'@
  } catch { L "ADDTYPE_FAIL=$($_.Exception.Message)"; exit 1 }
  $env:TWIN_SESSION = "$SessionId"
  $env:TEMP = $env:WINDIR + '\Temp'; $env:TMP = $env:TEMP
  $cmd = "`"$NodeExe`" `"$agent`""
  L "LAUNCH_CMD=$cmd"
  L ([SYSA2]::Launch([uint32]$SessionId, $NodeExe, $cmd))
  Start-Sleep -Seconds 2
  exit 0
}

# Parent branch: read config.ps1 for NodeExe / ChildSession, then self-elevate.
$cfg = Join-Path $PSScriptRoot 'config.ps1'
$cfgNode = ''; $cfgSid = 0
if (Test-Path $cfg) {
  . $cfg
  if ($NodeExe) { $cfgNode = $NodeExe }
  if ($ChildSession) { $cfgSid = [int]$ChildSession }
}
if (-not $cfgNode) { L "CONFIG_MISSING_NODE - copy config.example.ps1 to config.ps1 and set NodeExe"; exit 1 }
if ($cfgSid -le 1) { L "CONFIG_MISSING_SESSION - set ChildSession to the child session id from TwinSession connect"; exit 1 }

if (-not $adm) {
  L "SELF_ELEVATING pid=$PID"
  # Self-elevate WITHOUT -Inject: the elevated admin process must re-enter the
  # parent branch to create the SYSTEM scheduled task. -Inject is only valid in
  # the SYSTEM task, which alone has SeTcbPrivilege for WTSQueryUserToken.
  $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -NodeExe "{1}" -Agent "{2}" -SessionId {3}' -f $self, $cfgNode, $agent, $cfgSid
  Start-Process powershell.exe -ArgumentList $argLine -Verb RunAs -Wait
  exit 0
}

L "ADMIN_CONTEXT user=$($id.Name)"
# Write the three paths into a plain-ASCII args file. The SYSTEM task only
# receives $self (no spaces) via schtasks /TR and reads the rest from this file.
$argsLines = @($cfgNode, $agent, [string]$cfgSid)
[System.IO.File]::WriteAllLines($argsFile, $argsLines, (New-Object System.Text.UTF8Encoding($false)))
schtasks /Delete /TN $tn /F 2>&1 | Out-Null
$tr = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -NonInteractive -File "{0}" -Inject' -f $self
$a = schtasks /Create /TN $tn /TR $tr /SC ONCE /ST 23:59 /RU SYSTEM /RL HIGHEST /F 2>&1
L "CREATE=$a"
$b = schtasks /Run /TN $tn 2>&1
L "RUN=$b"
Start-Sleep -Seconds 8
schtasks /Delete /TN $tn /F 2>&1 | Out-Null
L "DONE"

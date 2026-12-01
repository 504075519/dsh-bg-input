param(
  [switch]$Launch,
  [string]$Exe = '',
  [string]$AppArgs = '',
  [int]$SessionId = 4
)
$ErrorActionPreference = 'Continue'
$self = $PSCommandPath
$dir = Split-Path -Parent $self
$log = Join-Path $dir 'launch-app-status.txt'
$argsFile = Join-Path $dir 'launch-app-args.txt'
function L($m){ try{ Add-Content -Path $log -Value ([string]$m) -Encoding UTF8 }catch{} }
Remove-Item $log -Force -ErrorAction SilentlyContinue

if ($Launch) {
  # SYSTEM branch: read the app path from a plain-ASCII args file, then create
  # the process in the target session with that user's full environment block.
  $lines = @(Get-Content $argsFile -ErrorAction SilentlyContinue)
  if ($lines.Count -lt 2) { L "ARGS_BAD count=$($lines.Count)"; exit 1 }
  $exe = $lines[0]; $appArgs = $lines[1]; $sid = [int]$lines[2]
  L "LAUNCH exe=$exe args=$appArgs sid=$sid"
  try {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class APPLAUNCH {
  [DllImport("wtsapi32.dll",SetLastError=true)] public static extern bool WTSQueryUserToken(uint session,out IntPtr tok);
  [DllImport("userenv.dll",SetLastError=true)] public static extern bool CreateEnvironmentBlock(out IntPtr env,IntPtr tok,bool inherit);
  [DllImport("userenv.dll")] public static extern bool DestroyEnvironmentBlock(IntPtr env);
  [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateProcessAsUserW")]
  public static extern bool CPAU(IntPtr tok,string app,string cmd,IntPtr pa,IntPtr ta,bool inh,uint flags,IntPtr env,string dir,IntPtr si,IntPtr pi);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  public static string Launch(uint session,string exe,string appArgs){
    IntPtr tok;
    if(!WTSQueryUserToken(session,out tok)) return "WTS_FAIL="+Marshal.GetLastWin32Error();
    IntPtr env;
    if(!CreateEnvironmentBlock(out env,tok,false)){ int e=Marshal.GetLastWin32Error(); CloseHandle(tok); return "ENV_FAIL="+e; }
    IntPtr si=Marshal.AllocHGlobal(104);
    for(int i=0;i<104;i++) Marshal.WriteByte(si,i,0);
    Marshal.WriteInt32(si,0,104);
    IntPtr pi=Marshal.AllocHGlobal(32);
    for(int i=0;i<32;i++) Marshal.WriteByte(pi,i,0);
    string cmd = "\""+exe+"\""+(String.IsNullOrEmpty(appArgs)?"":" "+appArgs);
    uint flags = 0x00000400; // CREATE_UNICODE_ENVIRONMENT
    bool ok=CPAU(tok,exe,cmd,IntPtr.Zero,IntPtr.Zero,false,flags,env,null,si,pi);
    int err=Marshal.GetLastWin32Error();
    int pid=Marshal.ReadInt32(pi,16);
    CloseHandle(tok); DestroyEnvironmentBlock(env);
    Marshal.FreeHGlobal(si); Marshal.FreeHGlobal(pi);
    return "CPAU ok="+ok+" pid="+pid+" err="+err;
  }
}
'@
  } catch { L "ADDTYPE_FAIL=$($_.Exception.Message)"; exit 1 }
  L ([APPLAUNCH]::Launch([uint32]$sid, $exe, $appArgs))
  Start-Sleep -Seconds 2
  exit 0
}

$id  = [Security.Principal.WindowsIdentity]::GetCurrent()
$adm = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $Exe) { L "NO_EXE"; exit 1 }

if (-not $adm) {
  L "SELF_ELEVATING pid=$PID"
  $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Exe "{1}" -AppArgs "{2}" -SessionId {3}' -f $self, $Exe, $AppArgs, $SessionId
  Start-Process powershell.exe -ArgumentList $argLine -Verb RunAs -Wait
  exit 0
}

L "ADMIN_CONTEXT user=$($id.Name)"
[System.IO.File]::WriteAllLines($argsFile, @($Exe, $AppArgs, [string]$SessionId), (New-Object System.Text.UTF8Encoding($false)))
$tn = '__app_inject_session__'
schtasks /Delete /TN $tn /F 2>&1 | Out-Null
$tr = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -NonInteractive -File "{0}" -Launch' -f $self
$a = schtasks /Create /TN $tn /TR $tr /SC ONCE /ST 23:59 /RU SYSTEM /RL HIGHEST /F 2>&1
L "CREATE=$a"
$b = schtasks /Run /TN $tn 2>&1
L "RUN=$b"
Start-Sleep -Seconds 8
schtasks /Delete /TN $tn /F 2>&1 | Out-Null
L "DONE"

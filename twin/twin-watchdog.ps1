$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot '_common.ps1')
function Log($m) { Out-File -FilePath $StatusLog -Append -Encoding utf8 -InputObject $m }

try {
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class WD {
  [DllImport("wtsapi32.dll", SetLastError=true)] public static extern bool WTSQueryUserToken(uint session, out IntPtr tok);
  [DllImport("wtsapi32.dll")] public static extern int WTSGetChildSessionId();
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true, EntryPoint="CreateProcessAsUserW")]
  public static extern bool CPAU(IntPtr tok,string app,string cmd,IntPtr pa,IntPtr ta,bool inh,uint flags,IntPtr env,string dir,IntPtr si,IntPtr pi);
  public static string Launch(uint session,string exe,string cmd){
    IntPtr tok;
    if(!WTSQueryUserToken(session,out tok)) return "WTS fail err="+Marshal.GetLastWin32Error();
    IntPtr si=Marshal.AllocHGlobal(104);
    for(int i=0;i<104;i++) Marshal.WriteByte(si,i,0);
    Marshal.WriteInt32(si,0,104);                 // STARTUPINFO.cb
    IntPtr pi=Marshal.AllocHGlobal(32);
    for(int i=0;i<32;i++) Marshal.WriteByte(pi,i,0);
    bool ok=CPAU(tok,exe,cmd,IntPtr.Zero,IntPtr.Zero,false,0x08000000,IntPtr.Zero,null,si,pi); // CREATE_NO_WINDOW
    int err=Marshal.GetLastWin32Error();
    int pid=Marshal.ReadInt32(pi,16);
    Marshal.FreeHGlobal(si); Marshal.FreeHGlobal(pi);
    return "CPAU ok="+ok+" pid="+pid+" err="+err;
  }
}
'@
} catch { Log "ADDTYPE FAIL: $_"; exit 1 }

$child = [WD]::WTSGetChildSessionId()
if ($child -le 0) { Log "no child session (id=$child), skip"; exit 0 }

$listening = @(Get-NetTCPConnection -LocalPort $TwinPort -State Listen -ErrorAction SilentlyContinue).Count
if ($listening -gt 0) { Log "agent alive child=$child, skip"; exit 0 }

if (-not $NodeExe -or -not (Test-Path $NodeExe) -or -not (Test-Path $AgentJs)) { Log "node or agent missing, skip"; exit 1 }
$cmd = "`"$NodeExe`" `"$AgentJs`""
Log "child=$child launching: $([WD]::Launch([uint32]$child, $NodeExe, $cmd))"

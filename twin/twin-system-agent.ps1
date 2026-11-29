# 由 SYSTEM 计划任务执行：WTSQueryUserToken(child) → CreateProcessAsUserW 在子会话里拉起 twin-agent。
# 注意：WTSQueryUserToken 需要 SeTcbPrivilege，普通管理员也拿不到，必须是 SYSTEM。
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot '_common.ps1')
$st = Join-Path $ScriptDir 'twin-system-agent-status.txt'
Remove-Item $st -Force -ErrorAction SilentlyContinue
function Log($m) { Out-File -FilePath $st -Append -Encoding utf8 -InputObject $m }

try {
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class SYSA {
  [DllImport("wtsapi32.dll",SetLastError=true)] public static extern bool WTSQueryUserToken(uint session,out IntPtr tok);
  [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateProcessAsUserW")]
  public static extern bool CPAU(IntPtr tok,string app,string cmd,IntPtr pa,IntPtr ta,bool inh,uint flags,IntPtr env,string dir,IntPtr si,IntPtr pi);
  public static string Launch(uint session,string exe,string cmd){
    IntPtr tok;
    if(!WTSQueryUserToken(session,out tok)) return "WTS fail err="+Marshal.GetLastWin32Error();
    IntPtr si=Marshal.AllocHGlobal(104);
    for(int i=0;i<104;i++) Marshal.WriteByte(si,i,0);
    Marshal.WriteInt32(si,0,104);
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
} catch { Log "ADDTYPE FAIL: $_"; exit }

Log "USER=$([Security.Principal.WindowsIdentity]::GetCurrent().Name)"
if (-not $NodeExe -or -not (Test-Path $NodeExe)) { Log "node missing: $NodeExe"; exit 1 }

# 目标子会话 id：优先 config.ps1 里的 $ChildSession，其次 WTSGetChildSessionId()，最后环境变量
Add-Type -MemberDefinition '[DllImport("wtsapi32.dll")] public static extern int WTSGetChildSessionId();' -Name W -Namespace Q -ErrorAction SilentlyContinue
if ($ChildSession) { $target = [uint32]$ChildSession }
elseif ([Q.W]::WTSGetChildSessionId() -gt 0) { $target = [uint32][Q.W]::WTSGetChildSessionId() }
elseif ($env:TWIN_SESSION) { $target = [uint32]$env:TWIN_SESSION }
else { Log "no child session id, cannot launch"; exit 1 }

$env:TWIN_SESSION = "$target"
$cmd = "`"$NodeExe`" `"$AgentJs`""
Log "target session=$target"
Log ([SYSA]::Launch($target, $NodeExe, $cmd))
Start-Sleep -Seconds 3

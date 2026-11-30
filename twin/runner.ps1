param(
  [Parameter(Mandatory=$true)][string]$Action,
  [long]$Hwnd = 0,
  [int]$X = 0,
  [int]$Y = 0,
  [string]$Key = '',
  [string]$Text = '',
  [string]$Name = '',
  [string]$OutFile = ''
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
# Child-session agent is launched by SYSTEM via CreateProcessAsUser and inherits TEMP=C:\Windows\Temp.
# The user has no write access there, so Add-Type C# compilation (.cs temp files) fails.
# Resolve the real user profile and point TEMP/TMP at its AppData\Local\Temp.
$userProfile = [Environment]::GetFolderPath('UserProfile')
if(-not $userProfile){ $userProfile = $env:USERPROFILE }
$userTmp = Join-Path $userProfile 'AppData\Local\Temp'
if(-not (Test-Path $userTmp)){ New-Item -ItemType Directory -Force -Path $userTmp | Out-Null }
$env:TEMP = $userTmp; $env:TMP = $userTmp
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$CSharp = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Collections.Generic;
public class Bgi {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint f);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern short VkKeyScan(char c);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left,Top,Right,Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X,Y; public POINT(int x,int y){X=x;Y=y;} }
  public static List<string> Enumerate() {
    var list = new List<string>();
    EnumWindows((h,l)=>{
      if(!IsWindowVisible(h)) return true;
      int len=GetWindowTextLength(h); if(len==0) return true;
      var sb=new StringBuilder(len+1); GetWindowText(h,sb,sb.Capacity);
      uint pid; GetWindowThreadProcessId(h,out pid);
      RECT r; GetWindowRect(h,out r);
      string proc=""; try { proc=System.Diagnostics.Process.GetProcessById((int)pid).ProcessName; } catch {}
      list.Add(h.ToInt64()+"|"+proc+"|"+sb.ToString()+"|"+r.Left+","+r.Top+","+(r.Right-r.Left)+"x"+(r.Bottom-r.Top));
      return true;
    }, IntPtr.Zero);
    return list;
  }
}
'@
if(-not ('Bgi' -as [type])) { Add-Type -TypeDefinition $CSharp }

# Foreground guard: record the foreground before acting, restore it on every exit.
$origFg = [Bgi]::GetForegroundWindow()

function Restore-Fg {
  try {
    $now = [Bgi]::GetForegroundWindow()
    if($now -ne $origFg -and $origFg -ne [IntPtr]::Zero){
      [Bgi]::SetForegroundWindow($origFg) | Out-Null
    }
  } catch {}
}
function Finish($o){
  Restore-Fg
  $o | ConvertTo-Json -Depth 8 -Compress
  exit 0
}
function Out-Json($o){ $o | ConvertTo-Json -Depth 8 -Compress }
function Fail($msg){ Finish @{ ok=$false; action=$Action; error=$msg; restoredFg=$true } }

try {
  $h = [IntPtr]$Hwnd

  switch ($Action) {

    'windows' {
      $arr = @()
      foreach($line in [Bgi]::Enumerate()){
        $p = $line -split '\|',4
        if($p.Count -ge 4){
          $arr += @{ hwnd=[long]$p[0]; process=$p[1]; title=$p[2]; rect=$p[3] }
        }
      }
      Finish @{ ok=$true; action=$Action; windows=$arr; count=$arr.Count }
    }

    'fg' {
      $fh=[Bgi]::GetForegroundWindow()
      $sb=New-Object System.Text.StringBuilder 512
      [Bgi]::GetWindowText($fh,$sb,512)|Out-Null
      Finish @{ ok=$true; action=$Action; hwnd=$fh.ToInt64(); title=$sb.ToString() }
    }

    'shot' {
      if($Hwnd -eq 0){ Fail 'hwnd required' }
      if([Bgi]::IsIconic($h)){ Fail 'window is minimized (restore first with action=restore)' }
      $r=New-Object Bgi+RECT
      [Bgi]::GetWindowRect($h,[ref]$r)|Out-Null
      $w=$r.Right-$r.Left; $ht=$r.Bottom-$r.Top
      if($w -le 0 -or $ht -le 0){ Fail 'bad window rect' }
      $bmp=New-Object System.Drawing.Bitmap($w,$ht)
      $g=[System.Drawing.Graphics]::FromImage($bmp)
      $hdc=$g.GetHdc()
      $okFlag=[Bgi]::PrintWindow($h,$hdc,2)
      $g.ReleaseHdc($hdc)
      if(-not $OutFile){ $OutFile = Join-Path $env:TEMP 'bgi-shot.png' }
      $bmp.Save($OutFile,[System.Drawing.Imaging.ImageFormat]::Png)
      $g.Dispose(); $bmp.Dispose()
      if(-not $okFlag){ Fail 'PrintWindow returned false' }
      Finish @{ ok=$true; action=$Action; file=$OutFile; w=$w; h=$ht }
    }

    'click' {
      if($Hwnd -eq 0){ Fail 'hwnd required' }
      if([Bgi]::IsIconic($h)){ Fail 'window is minimized (restore first with action=restore)' }
      $wr=New-Object Bgi+RECT; [Bgi]::GetWindowRect($h,[ref]$wr)|Out-Null
      $pt=New-Object Bgi+POINT(0,0)
      [Bgi]::ClientToScreen($h,[ref]$pt)|Out-Null
      $cx = ($wr.Left + $X) - $pt.X
      $cy = ($wr.Top + $Y) - $pt.Y
      if($cx -lt 0 -or $cy -lt 0){ Fail 'coords map outside client area' }
      $lp=[IntPtr]((($cy -band 0xFFFF) -shl 16) -bor ($cx -band 0xFFFF))
      [Bgi]::PostMessage($h,0x0200,[IntPtr]::Zero,$lp)|Out-Null
      [Bgi]::PostMessage($h,0x0201,[IntPtr]1,$lp)|Out-Null
      Start-Sleep -Milliseconds 40
      [Bgi]::PostMessage($h,0x0202,[IntPtr]::Zero,$lp)|Out-Null
      Finish @{ ok=$true; action=$Action; clientX=$cx; clientY=$cy }
    }

    'key' {
      if($Hwnd -eq 0){ Fail 'hwnd required' }
      $map=@{
        'enter'=0x0D;'return'=0x0D;'tab'=0x09;'esc'=0x1B;'escape'=0x1B;
        'space'=0x20;'backspace'=0x08;'delete'=0x2E;'up'=0x26;'down'=0x28;
        'left'=0x25;'right'=0x27;'home'=0x24;'end'=0x23;'pgup'=0x21;'pgdn'=0x22;
        'ctrl'=0x11;'alt'=0x12;'shift'=0x10;'f1'=0x70;'f2'=0x71;'f3'=0x72;
        'f4'=0x73;'f5'=0x74;'f6'=0x75;'f7'=0x76;'f8'=0x77;'f9'=0x78;
        'f10'=0x79;'f11'=0x7A;'f12'=0x7B
      }
      $k=$Key.Trim().ToLower()
      $vk=0
      if($map.ContainsKey($k)){ $vk=[int]$map[$k] }
      elseif($k -match '^0x([0-9a-f]+)$'){ $vk=[Convert]::ToInt32($Matches[1],16) }
      elseif($k.Length -eq 1){ $vk=[int]([Bgi]::VkKeyScan([char]$k[0]) -band 0xFF) }
      if($vk -le 0){ Fail "unknown key: $Key" }
      [Bgi]::PostMessage($h,0x0100,[IntPtr]$vk,[IntPtr]0x00000001)|Out-Null
      Start-Sleep -Milliseconds 30
      [Bgi]::PostMessage($h,0x0101,[IntPtr]$vk,[IntPtr]0xC0000001)|Out-Null
      Finish @{ ok=$true; action=$Action; vk=$vk }
    }

    'text' {
      if($Hwnd -eq 0){ Fail 'hwnd required' }
      $n=0
      foreach($ch in $Text.ToCharArray()){
        [Bgi]::PostMessage($h,0x0102,[IntPtr][int]$ch,[IntPtr]1)|Out-Null
        $n++
      }
      Finish @{ ok=$true; action=$Action; chars=$n }
    }

    'minimize' {
      if($Hwnd -eq 0){ Fail 'hwnd required' }
      [Bgi]::ShowWindow($h,6)|Out-Null
      Finish @{ ok=$true; action=$Action }
    }

    'restore' {
      if($Hwnd -eq 0){ Fail 'hwnd required' }
      [Bgi]::ShowWindow($h,9)|Out-Null   # SW_RESTORE activates target; Restore-Fg gives focus back
      Start-Sleep -Milliseconds 150
      Finish @{ ok=$true; action=$Action }
    }

    'elements' {
      if($Hwnd -eq 0){ Fail 'hwnd required' }
      $root=[System.Windows.Automation.AutomationElement]::FromHandle($h)
      if(-not $root){ Fail 'cannot get UIA root (bad hwnd?)' }
      $all=$root.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
      $arr=@(); $n=0; $cap=300
      foreach($e in $all){
        if($n -ge $cap){ break }
        try{
          $nm=$e.Current.Name; $ct=$e.Current.ControlType.ProgrammaticName
          if(-not $nm){ continue }
          $inv=$false
          try{ $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)|Out-Null; $inv=$true }catch{}
          $val=''
          try{ $val=$e.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value }catch{}
          $arr += @{ name=$nm; type=$ct; invoke=$inv; value=$val }
          $n++
        }catch{}
      }
      Finish @{ ok=$true; action=$Action; elements=$arr; total=$all.Count; shown=$n }
    }

    'invoke' {
      if($Hwnd -eq 0){ Fail 'hwnd required' }
      if(-not $Name){ Fail 'name required' }
      $root=[System.Windows.Automation.AutomationElement]::FromHandle($h)
      if(-not $root){ Fail 'cannot get UIA root' }
      $all=$root.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
      $target=$null
      foreach($e in $all){
        try{ if($e.Current.Name -eq $Name -or $e.Current.Name -like "*$Name*"){
          try{ $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)|Out-Null; $target=$e; break }catch{}
        } }catch{}
      }
      if(-not $target){ Fail "no invokable element matching: $Name" }
      try{
        $target.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Start-Sleep -Milliseconds 100
        Finish @{ ok=$true; action=$Action; invoked=$target.Current.Name }
      }catch{ Fail "invoke failed: $_" }
    }

    default { Fail "unknown action: $Action" }
  }
} catch {
  Fail "exception: $($_.Exception.Message)"
}

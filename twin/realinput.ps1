param(
  [Parameter(Mandatory=$true)][string]$Action,
  [long]$Hwnd = 0,
  [int]$X = 0,
  [int]$Y = 0,
  [string]$Key = '',
  [string]$Text = '',
  [string]$CodePoints = ''
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$userProfile = [Environment]::GetFolderPath('UserProfile')
if(-not $userProfile){ $userProfile = $env:USERPROFILE }
$userTmp = Join-Path $userProfile 'AppData\Local\Temp'
if(-not (Test-Path $userTmp)){ New-Item -ItemType Directory -Force -Path $userTmp | Out-Null }
$env:TEMP = $userTmp; $env:TMP = $userTmp
Add-Type -AssemblyName System.Windows.Forms

$CSharp = @'
using System;
using System.Runtime.InteropServices;
public class RI {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int X,int Y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint dx,uint dy,uint d,UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte scan,uint f,UIntPtr e);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h,int n);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public const uint LEFTDOWN=0x0002, LEFTUP=0x0004, RIGHTDOWN=0x0008, RIGHTUP=0x0010;
  public const uint KEYUP=0x0002;
  public static string FgInfo(){
    IntPtr h=GetForegroundWindow(); uint pid; GetWindowThreadProcessId(h,out pid);
    string p=""; try{ p=System.Diagnostics.Process.GetProcessById((int)pid).ProcessName; }catch{}
    return "hwnd="+h.ToInt64()+" pid="+pid+" proc="+p;
  }
}
'@
if(-not ('RI' -as [type])){ Add-Type -TypeDefinition $CSharp }

$fgBefore = [RI]::FgInfo()
try {
  switch($Action){
    'focus' {
      if($Hwnd -le 0){ throw "hwnd required" }
      $h=[IntPtr]$Hwnd
      [RI]::ShowWindow($h,9) | Out-Null
      Start-Sleep -Milliseconds 100
      [RI]::SetForegroundWindow($h) | Out-Null
      Start-Sleep -Milliseconds 150
    }
    'click' {
      [RI]::SetCursorPos($X,$Y) | Out-Null
      Start-Sleep -Milliseconds 80
      [RI]::mouse_event([RI]::LEFTDOWN,0,0,0,[UIntPtr]::Zero)
      Start-Sleep -Milliseconds 60
      [RI]::mouse_event([RI]::LEFTUP,0,0,0,[UIntPtr]::Zero)
    }
    'dblclick' {
      [RI]::SetCursorPos($X,$Y) | Out-Null
      Start-Sleep -Milliseconds 80
      foreach($i in 1..2){
        [RI]::mouse_event([RI]::LEFTDOWN,0,0,0,[UIntPtr]::Zero)
        [RI]::mouse_event([RI]::LEFTUP,0,0,0,[UIntPtr]::Zero)
        Start-Sleep -Milliseconds 60
      }
    }
    'rclick' {
      [RI]::SetCursorPos($X,$Y) | Out-Null
      Start-Sleep -Milliseconds 80
      [RI]::mouse_event([RI]::RIGHTDOWN,0,0,0,[UIntPtr]::Zero)
      Start-Sleep -Milliseconds 60
      [RI]::mouse_event([RI]::RIGHTUP,0,0,0,[UIntPtr]::Zero)
    }
    'key' {
      $map=@{'enter'=0x0D;'tab'=0x09;'esc'=0x1B;'space'=0x20;'backspace'=0x08;
        'up'=0x26;'down'=0x28;'left'=0x25;'right'=0x27;'ctrl'=0x11;'alt'=0x12;'shift'=0x10}
      $k=$Key.Trim().ToLower(); $vk=0
      if($map.ContainsKey($k)){ $vk=[int]$map[$k] }
      elseif($k -match '^0x([0-9a-f]+)$'){ $vk=[Convert]::ToInt32($Matches[1],16) }
      elseif($k.Length -eq 1){ $vk=[int][char]$k.ToUpper()[0] }
      if($vk -le 0){ throw "unknown key: $Key" }
      [RI]::keybd_event([byte]$vk,0,0,[UIntPtr]::Zero)
      Start-Sleep -Milliseconds 40
      [RI]::keybd_event([byte]$vk,0,[RI]::KEYUP,[UIntPtr]::Zero)
    }
    'combo' {
      # e.g. ctrl+v via -Key ctrl+v
      $parts=$Key.ToLower().Split('+'); $vks=@()
      $map=@{'ctrl'=0x11;'alt'=0x12;'shift'=0x10}
      foreach($p in $parts){
        if($map.ContainsKey($p)){ $vks+=[int]$map[$p] }
        elseif($p.Length -eq 1){ $vks+=[int][char]$p.ToUpper()[0] }
        elseif($p -match '^0x([0-9a-f]+)$'){ $vks+=[Convert]::ToInt32($Matches[1],16) }
      }
      foreach($v in $vks){ [RI]::keybd_event([byte]$v,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 30 }
      [array]::Reverse($vks)
      foreach($v in $vks){ [RI]::keybd_event([byte]$v,0,[RI]::KEYUP,[UIntPtr]::Zero); Start-Sleep -Milliseconds 30 }
    }
    'text' {
      # Build text from code points when provided (avoids GBK mangling of unicode args).
      if($CodePoints){
        $sb=New-Object System.Text.StringBuilder
        foreach($cp in $CodePoints.Split(',')){ [void]$sb.Append([char][Convert]::ToInt32($cp,16)) }
        $Text=$sb.ToString()
      }
      # via clipboard + Ctrl+V so unicode / special chars work
      Set-Clipboard -Value $Text
      Start-Sleep -Milliseconds 120
      [RI]::keybd_event(0x11,0,0,[UIntPtr]::Zero)   # ctrl down
      Start-Sleep -Milliseconds 30
      [RI]::keybd_event(0x56,0,0,[UIntPtr]::Zero)   # v down
      Start-Sleep -Milliseconds 50
      [RI]::keybd_event(0x56,0,[RI]::KEYUP,[UIntPtr]::Zero)
      [RI]::keybd_event(0x11,0,[RI]::KEYUP,[UIntPtr]::Zero)
    }
    default { throw "unknown action: $Action" }
  }
  Start-Sleep -Milliseconds 100
  $fgAfter = [RI]::FgInfo()
  @{ ok=$true; action=$Action; x=$X; y=$Y; fgBefore=$fgBefore; fgAfter=$fgAfter; note='REAL_INPUT' } | ConvertTo-Json -Compress
} catch {
  @{ ok=$false; action=$Action; error=$_.Exception.Message; fgBefore=$fgBefore } | ConvertTo-Json -Compress
}

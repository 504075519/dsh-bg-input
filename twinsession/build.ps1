# build.ps1 - compile TwinSession.cs into TwinSession.exe using the .NET Framework csc.
# Uses the C# 5 compiler shipped with Windows (v4.0.30319). No Visual Studio / SDK needed.
# Source must stay in C# 5 syntax (no out-var, no ?., no nullable reference types).

$dir = $PSScriptRoot
$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$ref = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319"

if (-not (Test-Path $csc)) {
  Write-Error "csc not found: $csc"
  exit 1
}

& $csc /nologo /target:winexe `
  /win32manifest:"$dir\TwinSession.exe.manifest" `
  /r:"$ref\System.dll" `
  /r:"$ref\System.Core.dll" `
  /r:"$ref\System.Windows.Forms.dll" `
  /r:"$ref\System.Drawing.dll" `
  /out:"$dir\TwinSession.exe" `
  "$dir\TwinSession.cs"

if ($LASTEXITCODE -ne 0) {
  Write-Error "compile failed with exit code $LASTEXITCODE"
  exit $LASTEXITCODE
}

$exe = Get-Item "$dir\TwinSession.exe"
Write-Host "OK TwinSession.exe SIZE=$($exe.Length)"

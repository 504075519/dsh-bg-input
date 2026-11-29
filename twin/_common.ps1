# 各脚本共用的配置加载：优先读同目录 config.ps1，没有就用脚本所在目录 + 环境变量默认值。
# 这样别人 clone 后无需改代码，复制一份 config.example.ps1 → config.ps1 填路径即可。
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

$RepoDir  = $ScriptDir
$NodeExe  = $null
$TwinPort = 18765
$TaskName = '__twin_watchdog_loop__'

$cfg = Join-Path $ScriptDir 'config.ps1'
if (Test-Path $cfg) {
  . $cfg   # 载入用户配置（可覆盖上面所有默认值）
}

if (-not $NodeExe) {
  if ($env:TWIN_NODE) { $NodeExe = $env:TWIN_NODE }
  else {
    # 常见位置自动探测
    $cands = @(
      (Join-Path $env:LOCALAPPDATA 'Programs\DeepSeek Harness\resources\runtime\primary-runtime\dependencies\node\bin\node.exe'),
      (Join-Path $env:ProgramFiles 'nodejs\node.exe')
    )
    foreach ($c in $cands) { if (Test-Path $c) { $NodeExe = $c; break } }
  }
}

$AgentJs   = Join-Path $ScriptDir 'twin-agent.mjs'
$StatusLog = Join-Path $ScriptDir 'twin-watchdog-status.txt'

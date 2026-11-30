# 复制本文件为 config.ps1 并按本机情况修改。
# config.ps1 已被 .gitignore 排除，不会提交到仓库，可以放你自己的绝对路径。

# 本仓库 twin/ 目录在当前机器上的位置（脚本用它定位 twin-agent.mjs / runner.ps1 / 状态日志）
$RepoDir = 'C:\path\to\dsh-bg-input-publish\twin'

# Node 可执行文件。DSH 自带一个，也可以换成系统安装的 node.exe。
# SYSTEM 上下文探测不到用户的 LOCALAPPDATA，所以这里写死绝对路径最稳。
$NodeExe = 'C:\Users\<you>\AppData\Local\Programs\DeepSeek Harness\resources\runtime\primary-runtime\dependencies\node\bin\node.exe'

# twin-agent 监听端口（要和 plugin/index.js 的 TWIN_PORT 一致）
$TwinPort = 18765

# 计划任务名（SYSTEM 权限运行）
$TaskName = '__twin_watchdog_loop__'

# 目标子会话 id。用 TwinSession.exe connect 造出分身后，把返回的 childSid 填这里。
# 不填则由 twin-watchdog 用 WTSGetChildSessionId() 自动探测。
$ChildSession = 0

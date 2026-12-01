# 更新日志 (CHANGELOG)

版本号写在 `plugin/package.json` 的 `version` 字段。仓库按语义化版本：新增功能升 minor，修 bug 升 patch。

## v1.2.0 — 2026-12-01

本次更新。把实战里反复验证过的三个通用脚本收进发布包，并修正 README 里 TwinSession 命令的路径错误。

**新增（twinsession/）**
- `rebuild-elevated.ps1`：重造分身会话。自提权后先按窗口标题清掉卡住的「打开文件 / 安全警告」弹窗（exe 带网络来源标记时 ShellExecute 会弹，本进程无权关），再用 `CreateProcess`（`UseShellExecute=false`）启动 `TwinSession.exe connect` 绕过该弹窗。解决隔夜重启后分身起不来的问题。
- `restore-fg-elevated.ps1`：还原前台。最小化 `TwinSession.exe` 的 RDP 窗口，把 DeepSeek Harness 切回前台。RDP ActiveX 启动瞬间会 `Activate()` 抢一次前台，用它还回去，守住「不抢前台」。
- `run-system.ps1`：通用 SYSTEM 启动器。自提权后建一次性 SYSTEM 计划任务跑任意 exe，带 `-Exe` / `-ExeArgs` / `-TaskName` 参数，跑完删任务。
- `launch-app-session.ps1`：在指定子会话里以该会话用户的完整环境启动任意 exe。自提权 → SYSTEM 任务 → `WTSQueryUserToken` + `CreateEnvironmentBlock` + `CreateProcessAsUserW`。路径从同目录 `launch-app-args.txt`（3 行：exe / 参数 / session id）读，避开命令行空格被切断。配 `launch-app-args.example.txt` 模板。
- `launch-app-args.example.txt`：上面那个参数文件的模板。

**修正**
- README 里 TwinSession 命令的路径 `twin\build.ps1` / `twin\run-user.ps1` / `twin/restart-term.ps1` 改为 `twinsession\...`（实际文件在 twinsession/ 目录）。
- `.gitignore` 忽略编辑前的时间戳备份文件。

## v1.1.0 — 2026-11-30

- 脱离 BetterGI：新增独立造会话工具 `TwinSession`（`twinsession/`，WTSEnableChildSessions + RDP ActiveX `ConnectToChildSession`），不再依赖 BetterGI 桌面分身。
- `twin/realinput.ps1` 真输入通道：`mouse_event` / `keybd_event`，对微信等 Qt 自绘界面有效（合成消息无效）。`realtext` 支持 `codePoints` 绕 GBK 丢中文。
- `twin-agent.mjs` / `plugin/index.js` / `plugin/client.js` 增加 7 个 `real*` 动作和面板卡片。
- README 全文重写：去掉 BetterGI 依赖说法，改为讲 TwinSession。

## v1.0.0 — 2026-11-29

- 初始版本。后台键鼠（`PostMessage` 合成输入 + UIA）两个 DSH 面板；桌面分身执行器 `twin-agent`（`/ping` `/act` `/shot` `/run`），当时依赖 BetterGI 造子会话。
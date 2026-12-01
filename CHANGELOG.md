# 更新日志 (CHANGELOG)

版本号写在 `plugin/package.json` 的 `version` 字段。仓库按语义化版本：新增功能升 minor，修 bug 升 patch。

## v1.3.1 — 2026-12-01

加一个一键修复脚本，把这次现场修分身的整套动作固化下来。

**新增（twinsession/）**
- `fix-now.ps1`：一次 UAC 提权做完三件事——① `TwinSession.exe` 宿主要是死了就调 `rebuild-elevated.ps1` 重建；② 装/确认 5 分钟宿主守护任务；③ 重建前记下当前前台窗口、结束后还回去（不硬编码任何应用标题）。宿主在的时候只把它的 RDP 窗口最小化。分身黑屏、agent 却还 `/ping` 通的时候跑这个，不用等下一次守护巡检。

**文档**
- README 目录树补 `fix-now.ps1`；看门狗段落前面加一键修复的用法；版本更新到 v1.3.1。

## v1.3.0 — 2026-12-01

补上 RDP 宿主的看门狗。之前 agent 有 `twin-watchdog.ps1` 自动补拉，但造会话的 `TwinSession.exe` 宿主进程没有守护——宿主一旦被外部强杀/崩溃，子会话和 agent 还在、前台也没被抢，却没人渲染 RDP 画面，只能手工重建 connect。这次把这一层补上。

**新增（twinsession/）**
- `twin-session-guard.ps1`：RDP 宿主守护。每次运行先看 `TwinSession.exe` 在不在：在就把它的窗口保持最小化（不挡用户）；不在就调 `rebuild-elevated.ps1` 重连，并在重建前记住当前前台窗口、重建后还回去（不硬编码任何应用标题），守住「不抢前台」。`-CheckOnly` 只检查不重建。
- `twin-install-session-guard.ps1`：安装/卸载宿主守护的 5 分钟计划任务。安装需一次性 UAC 提权；任务用 `/IT`（交互令牌，免存密码）+ `/RL HIGHEST`（无需 UAC 的最高权限）在交互用户会话里静默运行，因为 WTS/RDP COM 要真实桌面、SYSTEM 会话跑不了。`-Uninstall` 卸载。

**文档**
- README 更新当前版本到 v1.3.0，目录树补两个新脚本，「看门狗」段落改成宿主守护 + agent 看门狗两层，说明各自管什么、前台如何归还。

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
# DSH 后台键鼠 + 桌面分身插件

两个 DeepSeek Harness（DSH）插件面板，配一套跨会话执行器和一个独立造会话工具：

- **后台键鼠**：用 `PostMessage` 把鼠标/键盘消息投进目标窗口，不抢前台、不抢焦点。对游戏、普通窗口有效；浏览器网页和 Qt 自绘界面（如微信）不认合成消息，分别走 UIA 面板和「真输入」。
- **桌面分身**：用 Windows 原生 child session 在独立桌面里跑程序，画面能截图、能喂图像识别，完全不碰当前屏幕和键鼠。自带 `TwinSession` 工具从零造会话并连接，**不依赖 BetterGI**。

> 本机自用工具的整理版。Windows 11、PowerShell 5.1、DSH 自带 Node 上验证通过。涉及 SYSTEM 计划任务、`CreateProcessAsUser`、RDP ActiveX，需要管理员权限（静默提权），只在自己的机器上用。
>
> 当前版本 **v1.3.1**（见 `plugin/package.json` 与 `CHANGELOG.md`）。

## 目录结构

```
.
├─ plugin/                      # DSH bundle：@local/bg-input
│  ├─ index.js                  # Host 半：webServer 路由 /bg-input，转发到 twin-agent
│  ├─ client.js                 # Client 半：两个 React 面板 + 左侧栏入口
│  ├─ runner.ps1                # 窗口枚举 / 后台点击 / 按键 / UIA（主会话用）
│  ├─ cordis.patch.yml
│  ├─ locale/{en,zh}.json
│  ├─ icon.svg
│  └─ package.json
├─ twinsession/                 # 独立造会话工具（不依赖 BetterGI）
│  ├─ TwinSession.cs            # 源码（C# 5 语法，csc 4.8 可编译）
│  ├─ TwinSession.exe.manifest  # requireAdministrator + Win10/11 supportedOS
│  ├─ TwinSession.exe           # 编译产物（可用 build.ps1 重建）
│  ├─ build.ps1                 # 用 .NET Framework csc 编译
│  ├─ run-user.ps1              # 在交互会话 session 1 的 admin 上下文运行
│  ├─ rebuild-elevated.ps1      # 重造分身：清 MOTW 弹窗 + 绕过它启动 connect
│  ├─ restore-fg-elevated.ps1   # 最小化 RDP 窗口 + 把 Harness 切回前台
│  ├─ run-system.ps1            # 通用 SYSTEM 启动器（一次性计划任务）
│  ├─ launch-app-session.ps1    # 在指定子会话用该用户完整环境启动任意 exe
│  ├─ launch-app-args.example.txt # 上面那个脚本的参数文件模板
│  ├─ fix-now.ps1               # 一键修复：重建宿主 + 装守护 + 还前台（弹一次 UAC）
│  ├─ twin-session-guard.ps1    # RDP 宿主守护：宿主掉了自动重连、窗口常驻最小化
│  ├─ twin-install-session-guard.ps1 # 安装/卸载宿主守护计划任务
│  ├─ logoff-fast.ps1           # 不挂起地注销残留子会话
│  ├─ restart-term.ps1          # 复位 TermService（连续开关卡住时用）
│  └─ cleanup.ps1               # 停进程 + 注销分身
└─ twin/                        # 子会话执行器（常驻）
   ├─ twin-agent.mjs            # session 内 HTTP agent（/ping /act /shot /run）
   ├─ runner.ps1                # 合成消息动作（PostMessage / UIA）
   ├─ realinput.ps1             # 真输入动作（mouse_event / keybd_event，中文走码点）
   ├─ twin-launch2.ps1          # 一键把 agent 注入指定子会话（自提权 + SYSTEM 任务）
   ├─ twin-shot.ps1             # 子会话整屏截图
   ├─ twin-watchdog.ps1         # 看门狗：分身出现且 agent 掉了就重拉
   ├─ twin-install-watchdog.ps1 # 安装/卸载 SYSTEM 计划任务
   ├─ twin-system-agent.ps1     # SYSTEM 下跨会话拉起 agent
   ├─ twin-system-launch.ps1    # 一键拉起（自提权）
   ├─ _common.ps1               # 共用配置加载
   ├─ config.example.ps1        # 配置模板 → 复制为 config.ps1
   └─ config.ps1                # 本机私有配置（.gitignore 排除，不提交）
```

## 工作原理

### 后台键鼠（主会话）

`client.js` → `fetch('/bg-input/run')` → Host `index.js` → `powershell.exe -File runner.ps1`。

`runner.ps1` 内联 C# P/Invoke `user32.dll`：

- `EnumWindows` 列窗口；`GetWindowRect` + `ClientToScreen` 把相对坐标换成客户区坐标。
- `PostMessage(WM_MOUSEMOVE / WM_LBUTTONDOWN / WM_LBUTTONUP)` 后台点击，`PostMessage(WM_KEYDOWN / WM_KEYUP / WM_CHAR)` 后台按键/输入。
- `PrintWindow` 抓窗口位图（最小化时抓到黑图，需先 restore）。
- UIA `AutomationElement` 枚举元素，`InvokePattern.Invoke()` 直接激活——浏览器网页按钮走这条路。
- **前台守护**：动作前记录 `GetForegroundWindow()`，所有出口 `SetForegroundWindow` 还回去。

> 微信这类 Qt 自绘界面既不认 `PostMessage`，也不向 UIA 暴露内部元素。对它们用下面的「真输入」。

### 独立造桌面分身（TwinSession）

核心就两步，照 Windows 原生 API 实现，不需要 BetterGI 跑起来：

1. `wtsapi32.dll` 的 `WTSEnableChildSessions(true)` 启用子会话。
2. RDP ActiveX（`MsRdpClient10`，CLSID `A0C63C30-F08D-4AB4-907C-34905D770C7D`）设 `Server=localhost`、桌面尺寸、`AdvancedSettings7`，再通过 `IMsRdpExtendedSettings.set_Property("ConnectToChildSession", ref true)` 调 `Connect()`，连进刚建的子会话。凭据走 `cmdkey` 缓存的 `TERMSRV/127.0.0.2` 自动登录。

`TwinSession.exe` 的 `status|enable|connect|logoff` 四个命令：

```powershell
# 编译（改过 .cs 后）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\build.ps1

# 查状态 / 造并连接分身（自提权，UAC 一次）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\run-user.ps1 -Cmd status
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\run-user.ps1 -Cmd connect -NoWait
```

机器重启后重建、或遇到「打开文件 / 安全警告」弹窗挡住 connect 时，改用：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\rebuild-elevated.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\restore-fg-elevated.ps1
```

`connect` 成功后日志（`twinsession/twinsession.log`）出现 `READY childSid=N connected=1`，N 就是子会话 id。connect 进程**必须常驻**——RDP 连接是进程内 COM 控件，进程退出连接就断、会话变 disconnected。启动瞬间 RDP 窗口会 `Activate()` 置前一次，这是 ActiveX 机制；随后把用户窗口切回即可，分身内键鼠不碰主桌面。

### 子会话执行器（twin-agent）

普通管理员进程没有生效的 `SeTcbPrivilege`，`WTSQueryUserToken(child)` 恒返回 1314；只有 **SYSTEM** 能在别人的会话里建进程。

- `twin-launch2.ps1` 自提权后建 SYSTEM 一次性任务，用 `WTSQueryUserToken(child)` → `CreateProcessAsUserW(..., CREATE_NO_WINDOW)` 在指定子会话拉起 `twin-agent.mjs`（比等 5 分钟看门狗快，也能指定非自动探测的会话 id）。
- `STARTUPINFO`/`PROCESS_INFORMATION` 必须在 C# 里用 `Marshal.AllocHGlobal` 手动分配（PowerShell 结构体按 ref 传会错，报 203/123/87）。

`twin-agent.mjs` 监听 `127.0.0.1:<port>`，只认 `x-twin-agent` 头，提供：

- `GET /ping` — agent 状态（含 `sessionId`）
- `POST /act` — 执行动作，见下表
- `GET /shot` — 子会话整屏截图，返回 base64 data URI
- `POST /run` — 在子会话里跑任意 exe

`/act` 的动作：

| 动作 | 实现 | 说明 |
| --- | --- | --- |
| `windows` `fg` `elements` `invoke` `minimize` `restore` | runner.ps1 | 列窗口 / 前台 / UIA 元素 / 激活 |
| `click` `key` `text` | runner.ps1 | `PostMessage` 合成消息，对游戏/普通窗口有效 |
| `realfocus` `realclick` `realdblclick` `realrclick` `realkey` `realcombo` `realtext` | realinput.ps1 | `mouse_event`/`keybd_event` 真输入，对微信等自绘界面有效 |

`realtext` 支持 `codePoints`（十六进制码点，逗号分隔）绕过 GBK 链路丢中文的问题；面板会自动把输入文字转成码点。真输入会短暂把目标窗口提到**分身内部**前台，不碰主桌面。

Host `index.js` 把 `/bg-input/twin/*` 透传给 agent；Client 的 `TwinPanel` 提供截图、列窗口、合成点击、真输入、发键、开程序的界面。

## 安装

### 1. 插件（DSH bundle）

用 DSH 的 `plugin_manager` 装 `plugin/` 目录：

```
plugin_manager(action=install_bundle, target=<绝对路径>/dsh-bg-input-publish/plugin)
```

左侧栏会出现「后台键鼠」和「桌面分身」两个入口。

> DSH 用 Junction 链接插件目录。改了 JS 后宿主仍跑旧模块，需要碰一下 `~/.dsh/profiles/<profile>/cordis.patch.yml`（追加一行注释）触发 HMR，或重启 DSH。

### 2. 造桌面分身

```powershell
# 先编译（仓库已带编译好的 exe，改过源码才需要重建）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\build.ps1

# 造会话并连接，拿到日志里的 childSid=N
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\run-user.ps1 -Cmd connect -NoWait
```

前置条件：TermService 的 `ServiceDll` 是原生的 `C:\Windows\System32\termsrv.dll`（若之前装过 RDP Wrapper 之类把它改成 `rdpwrap.dll`，先用 `restart-term.ps1` 或手动还原）；RDP 未被精简；当前账户有密码或有 `cmdkey` 缓存的 `TERMSRV/127.0.0.2` 凭据。

### 3. 把 agent 注入分身

先复制 `twin/config.example.ps1` 为 `twin/config.ps1`，按本机填路径、`$TwinPort`，并把 `$ChildSession` 改成上一步拿到的 `N`：

```powershell
$RepoDir  = 'C:\...\dsh-bg-input-publish\twin'
$NodeExe  = 'C:\...\node.exe'   # 写死绝对路径，SYSTEM 上下文探测不到用户 node
$TwinPort = 18765
$ChildSession = 4
```

注入 agent：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twin\twin-launch2.ps1
```

验证：`GET /bg-input/twin/ping` 返回 `ok:true` 且 `sessionId` 是 `N`。

要在分身里启动某个程序（带该会话用户的完整环境），复制 `twinsession/launch-app-args.example.txt` 为 `twinsession/launch-app-args.txt`，三行依次填 exe 全路径 / 参数 / 会话 id，然后：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\launch-app-session.ps1 -SessionId N
```

> 微信这类单实例程序若主桌面已开着，分身里直接启动会被转发过去。先确认主桌面那边没抢着实例，或先关掉再在分身里拉起。

分身坏了要马上修、不想等下一个 5 分钟巡检，先跑一键修复（宿主死了就重建、顺手把守护装上、再把你原来的前台还回去，全程只弹一次 UAC）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\fix-now.ps1
```

平时靠两个看门狗，装的都是 5 分钟计划任务，各管一层：

```powershell
# 宿主守护（推荐）：TwinSession.exe 掉了自动重连，RDP 窗口保持最小化，不抢前台
# 安装是一次性 UAC；之后每 5 分钟在交互用户的最高权限令牌下静默运行，无需密码
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\twin-install-session-guard.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twinsession\twin-install-session-guard.ps1 -Uninstall

# agent 看门狗：分身还在、但 twin-agent 掉了就重拉（只适用于自动探测得到的子会话）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twin\twin-install-watchdog.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twin\twin-install-watchdog.ps1 -Uninstall
```

> 宿主守护只补 RDP 宿主进程（`TwinSession.exe`）。它死后子会话和 agent 往往还活着，只是画面没宿主渲染；守护重连后会记下当时的前台窗口并还回去，不硬编码任何应用标题。若 TermService 栈坏了要先用 `restart-term.ps1` 复位。

## 自定义

- 端口 / 令牌：`plugin/index.js` 顶部 `TWIN_PORT` / `TWIN_KEY`，和 `twin-agent.mjs` 的环境变量保持一致。
- 子会话 id：`twin/config.ps1` 的 `$ChildSession`，或 agent 启动时继承的 `TWIN_SESSION`。
- 截图路径：`twin-shot.ps1` 的 `-Out` 参数或 `TWIN_SHOT_OUT` 环境变量。

## 已知限制 / 踩过的坑

- `PostMessage` 点击对微信等 Qt 自绘界面无效，UIA 也读不到内部元素——用 `real*` 真输入。
- `PrintWindow` 抓最小化窗口是黑图，先「恢复窗口」（焦点仍会还给你）。
- `TwinSession` 的 connect 进程必须常驻；退出即断连。
- 连续 connect/logoff 后 RDP 栈可能残留，卡在 `connected=2 childSid=none`（SSL 阶段断）——跑 `twinsession/restart-term.ps1` 复位 TermService 再连。
- `WTSLogoffSession(wait=true)` 对已断开会话会挂起；`logoff-fast.ps1` 用 `wait=false` 规避。
- 给 .NET Framework 的 `csc` 写 `.cs` 只能用 C# 5 语法（`out var` / `?.` / 可空引用类型都不认）；PowerShell 5.1 跑的无 BOM `.ps1` 里别写中文注释，会按 GBK 解码炸掉。
- 子会话 agent 必须 SYSTEM 启动；普通管理员 `WTSQueryUserToken` 会 1314。非管理员账户装不了 SYSTEM 计划任务。
- `TwinSession.exe` 若带网络来源标记（Zone.Identifier），提权后用 ShellExecute 启动会弹「打开文件 / 安全警告」，Medium 进程关不掉——`rebuild-elevated.ps1` 用 `CreateProcess`（`UseShellExecute=false`）绕过。
- 机器重启会丢掉子会话和常驻进程，整套要重建：`rebuild-elevated.ps1` → `restore-fg-elevated.ps1` → `twin-launch2.ps1` 注入 agent。
- 权限较大，仅在个人机器使用；别把 `x-twin-agent` 令牌暴露到公网。

## 许可

自用整理，随便改。涉及的系统 API 属微软；桌面分身的原生 API 组合参考了 BetterGI（GPL-3.0）的公开实现与文档思路，本仓库按其思路独立实现，未复制其源码。

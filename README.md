# DSH 后台键鼠 + 桌面分身插件

两个 DeepSeek Harness（DSH）插件面板，配合一套跨会话执行器：

- **后台键鼠**：用 `PostMessage` 把鼠标/键盘消息直接投进目标窗口，不抢前台、不抢焦点。对游戏、普通窗口有效；浏览器网页内的按钮通常不认合成消息，改用 UIA 元素激活。
- **桌面分身**：借助 Windows 子会话（child session）在独立桌面里跑程序，画面能截图、能喂给图像识别，完全不碰当前屏幕和键鼠。灵感来自 BetterGI 的“桌面分身”，这里把跨会话拉起 + agent 通信做成可复用组件。

> 这是本机自用工具的整理版。Windows 11、PowerShell 5.1、DSH 自带 Node 上验证通过。涉及 SYSTEM 计划任务和 `CreateProcessAsUser`，需要管理员权限（静默提权），请只在自己的机器上用。

## 目录结构

```
.
├─ plugin/                      # DSH bundle：@local/bg-input
│  ├─ index.js                  # Host 半：webServer 路由 /bg-input
│  ├─ client.js                 # Client 半：两个 React 面板 + 左侧栏入口
│  ├─ runner.ps1                # 窗口枚举 / 后台点击 / 按键 / UIA（主会话用）
│  ├─ cordis.patch.yml
│  ├─ locale/{en,zh}.json
│  ├─ icon.svg
│  └─ package.json
└─ twin/                        # 子会话执行器（常驻）
   ├─ twin-agent.mjs            # session 内 HTTP agent（/ping /act /shot /run）
   ├─ runner.ps1                # 子会话内的后台键鼠动作（同 plugin/runner.ps1）
   ├─ twin-shot.ps1             # 子会话整屏截图
   ├─ twin-watchdog.ps1         # 看门狗：分身出现且 agent 掉了就重拉
   ├─ twin-install-watchdog.ps1 # 安装/卸载 SYSTEM 计划任务
   ├─ twin-system-agent.ps1     # SYSTEM 下跨会话拉起 agent
   ├─ twin-system-launch.ps1    # 一键拉起（自提权）
   ├─ _common.ps1               # 共用配置加载
   ├─ config.example.ps1        # 配置模板 → 复制为 config.ps1
   └─ twin-watchdog-status.txt  # 运行日志（忽略）
```

## 工作原理

### 后台键鼠（主会话）

`client.js` → `fetch('/bg-input/run')` → Host `index.js` → `powershell.exe -File runner.ps1`。

`runner.ps1` 内联 C# P/Invoke `user32.dll`：

- `EnumWindows` 列窗口；`GetWindowRect` + `ClientToScreen` 把相对坐标换成客户区坐标。
- `PostMessage(WM_MOUSEMOVE / WM_LBUTTONDOWN / WM_LBUTTONUP)` 后台点击，`PostMessage(WM_KEYDOWN / WM_KEYUP / WM_CHAR)` 后台按键/输入。
- `PrintWindow` 抓窗口位图（最小化时抓到黑图，需先 restore）。
- UIA `AutomationElement` 枚举元素，`InvokePattern.Invoke()` 直接激活——浏览器网页按钮走这条路。
- **前台守护**：动作前记录 `GetForegroundWindow()`，所有出口 `SetForegroundWindow` 还回去，所以不会把目标弹到最前。

### 桌面分身（子会话）

难点是：普通管理员进程没有生效的 `SeTcbPrivilege`，`WTSQueryUserToken(child)` 恒返回 1314；只有 **SYSTEM** 能在别人的会话里建进程。所以分两步：

1. `twin-install-watchdog.ps1` 自提权后装一个 **SYSTEM 每 5 分钟** 的计划任务跑 `twin-watchdog.ps1`。
2. 看门狗用 `WTSGetChildSessionId()` 找到子会话；若 agent 端口没在听，就 `WTSQueryUserToken(child)` → `DuplicateToken` → `CreateProcessAsUserW(..., CREATE_NO_WINDOW)` 在子会话里拉起 `twin-agent.mjs`。

`CreateProcessAsUserW` 的 `STARTUPINFO`/`PROCESS_INFORMATION` 必须在 C# 里用 `Marshal.AllocHGlobal` 手动分配（PowerShell 结构体按 ref 传会错，报 203/123/87）。

子会话内的 `twin-agent.mjs` 监听 `127.0.0.1:<port>`，只认 `x-twin-agent` 头，提供：

- `GET /ping` — agent 状态
- `POST /act` — 在子会话里跑 runner.ps1 的某个动作
- `GET /shot` — 子会话整屏截图，返回 base64 data URI
- `POST /run` — 在子会话里跑任意 exe

Host `index.js` 把 `/bg-input/twin/*` 透传给这个 agent；Client 的 `TwinPanel` 提供截图、列窗口、点击、发键、开程序的界面。

## 安装

### 1. 插件（DSH bundle）

用 DSH 的 `plugin_manager` 装 `plugin/` 目录：

```
plugin_manager(action=install_bundle, target=<绝对路径>/dsh-bg-input-publish/plugin)
```

左侧栏会出现「后台键鼠」和「桌面分身」两个入口。

> DSH 用 Junction 链接插件目录。改了 JS 后宿主仍跑旧模块，需要碰一下 `~/.dsh/profiles/<profile>/cordis.patch.yml`（追加一行注释）触发 HMR，或重启 DSH。

### 2. 桌面分身常驻

先把 `twin/config.example.ps1` 复制成 `twin/config.ps1`，按本机填：

```powershell
$RepoDir  = 'C:\...\dsh-bg-input-publish\twin'
$NodeExe  = 'C:\...\node.exe'        # 留空则自动探测 DSH / Program Files 的 node
$TwinPort = 18765
$ChildSession = 0                     # 可选；不填则用 WTSGetChildSessionId()
```

安装看门狗（会弹一次 UAC，账户需在 Administrators）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twin\twin-install-watchdog.ps1
```

手动拉起一次 agent（可选，看门狗 5 分钟内也会拉）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twin\twin-system-launch.ps1
```

卸载看门狗：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File twin\twin-install-watchdog.ps1 -Uninstall
```

前提：桌面分身（子会话）已经由你自己的手段打开（比如 BetterGI 的桌面分身）。本仓库只负责“往已存在的子会话里塞执行器 + 保持它活着”，不负责创建子会话窗口。

## 自定义

- 端口 / 令牌：`plugin/index.js` 顶部 `TWIN_PORT` / `TWIN_KEY`，和 `twin-agent.mjs` 的 `TWIN_PORT` / `TWIN_KEY` 环境变量保持一致。
- 子会话 id：`config.ps1` 的 `$ChildSession`，或 `twin-agent` 启动时继承的 `TWIN_SESSION`。
- 截图路径：`twin-shot.ps1` 的 `-Out` 参数或 `TWIN_SHOT_OUT` 环境变量。

## 已知限制

- 后台 `PostMessage` 点击对浏览器网页基本无效——用 UIA 面板的“读取元素 → 点可激活项”。
- `PrintWindow` 抓最小化窗口是黑图，先“恢复窗口”（焦点仍会还给你）。
- 子会话 agent 必须 SYSTEM 启动；普通管理员 `WTSQueryUserToken` 会 1314。
- 非管理员账户无法装 SYSTEM 计划任务；UAC 静默提升取决于 `ConsentPromptBehaviorAdmin`。
- 权限较大，仅在个人机器使用；别把 `x-twin-agent` 令牌暴露到公网。

## 许可

自用整理，随便改。涉及的系统 API 属微软；BetterGI（GPL-3.0）是思路来源，本仓库未复制其代码。

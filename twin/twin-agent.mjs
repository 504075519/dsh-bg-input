// twin-agent.mjs — 在 Windows 子会话（桌面分身 / child session）内运行的本地执行器。
// 由 SYSTEM 计划任务通过 CreateProcessAsUser 拉起，监听 127.0.0.1，只接受本地带令牌的请求。
// 配套：twin-system-agent.ps1（跨会话拉起）、twin-watchdog.ps1（看门狗）、runner.ps1（动作实现）。
import http from 'node:http';
import os from 'node:os';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawn } from 'node:child_process';

// 可用环境变量覆盖：TWIN_PORT / TWIN_KEY
const PORT = Number(process.env.TWIN_PORT || 18765);
const KEY = process.env.TWIN_KEY || 'twin-local-1';
const START = Date.now();
const DIR = path.dirname(fileURLToPath(import.meta.url));
const PS = path.join(process.env.WINDIR || 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
const RUNNER = path.join(DIR, 'runner.ps1');
const REALINPUT = path.join(DIR, 'realinput.ps1');
const SHOT_PS = path.join(DIR, 'twin-shot.ps1');
const SHOT_PNG = path.join(DIR, 'twin-session3-shot.png');

// 合成消息（PostMessage）对微信 Qt 自绘等界面无效；real* 走 mouse_event/keybd_event 真输入。
const ACTIONS = new Set([
  'windows', 'fg', 'shot', 'click', 'key', 'text', 'minimize', 'restore', 'elements', 'invoke',
  'realfocus', 'realclick', 'realdblclick', 'realrclick', 'realkey', 'realcombo', 'realtext',
]);
// 这些动作交给 realinput.ps1，而不是 runner.ps1。
const REAL_ACTIONS = new Set(['realfocus', 'realclick', 'realdblclick', 'realrclick', 'realkey', 'realcombo', 'realtext']);

function json(res, obj, code = 200) {
  res.writeHead(code, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
  res.end(JSON.stringify(obj));
}

function readBody(req, limit = 1_000_000) {
  return new Promise((resolve, reject) => {
    let b = '';
    req.on('data', c => { b += c; if (b.length > limit) req.destroy(); });
    req.on('end', () => resolve(b));
    req.on('error', reject);
  });
}

// 在子会话内跑 PowerShell 脚本；windowsHide 让子进程不弹窗
function psFile(script, args = [], timeout = 30000) {
  return new Promise(resolve => {
    const argv = ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script, ...args];
    const p = spawn(PS, argv, { windowsHide: true, timeout, stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '', err = '';
    p.stdout.on('data', c => { out += c; if (out.length > 4_000_000) p.kill(); });
    p.stderr.on('data', c => { err += c; if (err.length > 200000) p.kill(); });
    p.on('error', e => resolve({ ok: false, error: String(e.message || e) }));
    p.on('close', code => resolve({ ok: true, code, stdout: out, stderr: err }));
  });
}

function runExe(exe, args, timeout) {
  return new Promise(resolve => {
    const p = spawn(exe, args, { windowsHide: true, timeout, stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '', err = '';
    p.stdout.on('data', c => { out += c; if (out.length > 200000) p.kill(); });
    p.stderr.on('data', c => { err += c; if (err.length > 200000) p.kill(); });
    p.on('error', e => resolve({ ok: false, error: String(e.message || e) }));
    p.on('close', code => resolve({ ok: true, code, stdout: out.slice(0, 200000), stderr: err.slice(0, 200000) }));
  });
}

// 把 /act 的参数映射成 runner.ps1 的命令行；过滤空值（空 -Key 会 MissingArgument）
function actArgs(action, b) {
  const argv = ['-Action', action];
  const add = (flag, v) => { if (v !== undefined && v !== null && v !== '') argv.push(flag, String(v)); };
  const hwnd = Number(b.hwnd) || 0;
  switch (action) {
    case 'click': add('-Hwnd', hwnd); add('-X', Number(b.x) || 0); add('-Y', Number(b.y) || 0); break;
    case 'key': add('-Hwnd', hwnd); add('-Key', b.key); break;
    case 'text': add('-Hwnd', hwnd); add('-Text', b.text); break;
    case 'invoke': add('-Hwnd', hwnd); add('-Name', b.name); break;
    case 'shot': case 'elements': case 'minimize': case 'restore': add('-Hwnd', hwnd); break;
    default: break; // windows / fg 无参
  }
  return argv;
}

// real* 动作 → realinput.ps1 参数。Action 去掉 real 前缀（realfocus→focus 等）。
const REAL_ACTION_NAME = {
  realfocus: 'focus', realclick: 'click', realdblclick: 'dblclick', realrclick: 'rclick',
  realkey: 'key', realcombo: 'combo', realtext: 'text',
};
function realArgs(action, b) {
  const argv = ['-Action', REAL_ACTION_NAME[action] || action];
  const add = (flag, v) => { if (v !== undefined && v !== null && v !== '') argv.push(flag, String(v)); };
  add('-Hwnd', Number(b.hwnd) || 0);
  add('-X', Number(b.x) || 0);
  add('-Y', Number(b.y) || 0);
  add('-Key', b.key);
  add('-Text', b.text);
  add('-CodePoints', b.codePoints); // 十六进制码点，逗号分隔，避免 GBK 丢中文
  return argv;
}

function parseRunner(out) {
  const t = (out || '').trim();
  try { return JSON.parse(t); } catch { return { ok: false, raw: t.slice(0, 500) }; }
}

const server = http.createServer(async (req, res) => {
  let u;
  try { u = new URL(req.url, 'http://127.0.0.1'); } catch { return json(res, { ok: false, error: 'bad url' }, 400); }
  if (req.headers['x-twin-agent'] !== KEY) return json(res, { ok: false, error: 'forbidden' }, 403);
  const p = u.pathname;

  try {
    if (p === '/ping') {
      // 会话 id 用启动方传入的 TWIN_SESSION；没传就不带这个字段，面板会显示"未知"
      const info = { ok: true, pid: process.pid, user: os.userInfo().username, uptimeMs: Date.now() - START };
      if (process.env.TWIN_SESSION) info.sessionId = Number(process.env.TWIN_SESSION) || 0;
      return json(res, info);
    }

    if (p === '/act' && req.method === 'POST') {
      let b;
      try { b = JSON.parse(await readBody(req) || '{}'); } catch { return json(res, { ok: false, error: 'bad json' }, 400); }
      const action = String(b.action || '');
      if (!ACTIONS.has(action)) return json(res, { ok: false, error: 'bad action: ' + action }, 400);
      const isReal = REAL_ACTIONS.has(action);
      const r = await psFile(isReal ? REALINPUT : RUNNER, isReal ? realArgs(action, b) : actArgs(action, b));
      if (!r.ok) return json(res, { ok: false, error: r.error || 'spawn failed' });
      return json(res, parseRunner(r.stdout));
    }

    // 子会话全屏截图（桌面分身画面，给图像识别用），返回 base64 data URI
    if (p === '/shot' && req.method === 'GET') {
      try { fs.unlinkSync(SHOT_PNG); } catch {}
      const r = await psFile(SHOT_PS, [], 20000);
      if (!r.ok) return json(res, { ok: false, error: r.error || 'spawn failed' });
      try {
        const buf = fs.readFileSync(SHOT_PNG);
        return json(res, { ok: true, bytes: buf.length, image: 'data:image/png;base64,' + buf.toString('base64') });
      } catch (e) {
        return json(res, { ok: false, error: 'shot failed: ' + String(e.message || e) + ' | ' + (r.stdout || '').trim().slice(0, 200) });
      }
    }

    if (p === '/run' && req.method === 'POST') {
      let b;
      try { b = JSON.parse(await readBody(req) || '{}'); } catch { return json(res, { ok: false, error: 'bad json' }, 400); }
      const exe = b.exe;
      const args = Array.isArray(b.args) ? b.args : [];
      if (typeof exe !== 'string' || !exe) return json(res, { ok: false, error: 'missing exe' }, 400);
      const timeout = Math.min(Math.max(Number(b.timeoutMs) || 30000, 100), 300000);
      return json(res, await runExe(exe, args, timeout));
    }

    return json(res, { ok: false, error: 'not found' }, 404);
  } catch (e) {
    return json(res, { ok: false, error: String((e && e.message) || e) }, 500);
  }
});

server.on('error', e => console.log('listen error: ' + e.message));
server.listen(PORT, '127.0.0.1', () => console.log(`twin-agent listening 127.0.0.1:${PORT} pid=${process.pid}`));

import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';

const execFileP = promisify(execFile);
const ROUTE = '/bg-input';
// 桌面分身 agent 的地址；可用环境变量覆盖（需与 twin-agent 的 TWIN_PORT/TWIN_KEY 一致）
const TWIN_PORT = Number(process.env.TWIN_PORT || 18765);
const TWIN_KEY = process.env.TWIN_KEY || 'twin-local-1';
const MODULE_DIR = path.dirname(fileURLToPath(import.meta.url));
const RUNNER = path.join(MODULE_DIR, 'runner.ps1');
const PS = path.join(process.env.WINDIR || 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
const SHOT_FILE = path.join(os.tmpdir(), 'bg-input-shot.png');

const ACTIONS = new Set([
  'windows', 'fg', 'shot', 'click', 'key', 'text', 'minimize', 'restore', 'elements', 'invoke',
  'realfocus', 'realclick', 'realdblclick', 'realrclick', 'realkey', 'realcombo', 'realtext',
]);

// 转发到 session3 的 twin-agent。GET 直接透传，POST 把 body 原样转过去。
function forwardTwin(req, res, targetPath) {
  const opts = {
    hostname: '127.0.0.1',
    port: TWIN_PORT,
    path: targetPath + (req.url.includes('?') ? req.url.slice(req.url.indexOf('?')) : ''),
    method: req.method,
    headers: { 'x-twin-agent': TWIN_KEY },
    timeout: 60000,
  };
  const upstream = http.request(opts, up => {
    let chunks = [];
    up.on('data', c => chunks.push(c));
    up.on('end', () => {
      const buf = Buffer.concat(chunks);
      res.statusCode = up.statusCode || 502;
      const ct = up.headers['content-type'];
      if (ct) res.setHeader('Content-Type', ct);
      res.setHeader('Cache-Control', 'no-store');
      res.end(buf);
    });
  });
  upstream.on('timeout', () => upstream.destroy(new Error('twin-agent timeout')));
  upstream.on('error', e => sendJson(res, 502, { ok: false, error: 'twin-agent unreachable: ' + String(e.message || e) }));
  req.on('data', c => upstream.write(c));
  req.on('end', () => upstream.end());
}

function sendJson(res, code, obj) {
  res.statusCode = code;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.end(JSON.stringify(obj));
}

function readBody(req, limit) {
  return new Promise((resolve, reject) => {
    let b = '';
    req.on('data', d => { b += d; if (b.length > limit) reject(new Error('body too large')); });
    req.on('end', () => resolve(b));
    req.on('error', reject);
  });
}

function num(v, def) {
  const n = Number(v);
  return Number.isFinite(n) ? n : def;
}

// 按动作白名单组装 runner.ps1 参数，避免把无关/空值传给 PowerShell（空 -Name 会 MissingArgument）
function buildArgs(action, b) {
  const hwnd = num(b.hwnd, 0);
  switch (action) {
    case 'click': return { Hwnd: hwnd, X: num(b.x, 0), Y: num(b.y, 0) };
    case 'key': return { Hwnd: hwnd, Key: String(b.key || '') };
    case 'text': return { Hwnd: hwnd, Text: String(b.text || '') };
    case 'shot': return { Hwnd: hwnd, OutFile: SHOT_FILE };
    case 'elements': return { Hwnd: hwnd };
    case 'invoke': return { Hwnd: hwnd, Name: String(b.name || '') };
    case 'minimize':
    case 'restore': return { Hwnd: hwnd };
    default: return {};
  }
}

function runPS(action, args) {
  const argv = ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', RUNNER, '-Action', action];
  for (const k of Object.keys(args)) {
    const v = args[k];
    if (v === undefined || v === null || v === '') continue;
    argv.push('-' + k, String(v));
  }
  return execFileP(PS, argv, {
    windowsHide: true,
    timeout: 30000,
    maxBuffer: 8 * 1024 * 1024,
    encoding: 'utf8',
  });
}

async function dispatch(req, res) {
  if (req.headers['x-bg-input'] !== '1') { sendJson(res, 403, { ok: false, error: 'forbidden' }); return; }
  let sub;
  try { sub = new URL(req.url, 'http://localhost').pathname.replace(/^\/bg-input/, '') || '/run'; }
  catch { sendJson(res, 400, { ok: false, error: 'bad url' }); return; }

  try {
    if (sub === '/run' && req.method === 'POST') {
      const b = JSON.parse(await readBody(req, 65536) || '{}');
      const action = String(b.action || '');
      if (!ACTIONS.has(action)) { sendJson(res, 400, { ok: false, error: 'bad action: ' + action }); return; }
      try {
        const r = await runPS(action, buildArgs(action, b));
        const out = (r.stdout || '').trim();
        let data;
        try { data = JSON.parse(out); } catch { data = { ok: false, raw: out.slice(0, 400) }; }
        if (action === 'shot' && data.ok) {
          try { data.image = 'data:image/png;base64,' + fs.readFileSync(SHOT_FILE).toString('base64'); }
          catch {}
        }
        sendJson(res, 200, data);
      } catch (e) {
        const detail = String((e && e.stdout) || (e && e.message) || e).slice(0, 400);
        sendJson(res, 200, { ok: false, action, error: detail });
      }
      return;
    }

    if (sub === '/image' && req.method === 'GET') {
      try {
        const buf = fs.readFileSync(SHOT_FILE);
        res.statusCode = 200;
        res.setHeader('Content-Type', 'image/png');
        res.setHeader('Cache-Control', 'no-store');
        res.end(buf);
      } catch {
        sendJson(res, 404, { ok: false, error: 'no screenshot yet' });
      }
      return;
    }

    // 桌面分身：转发到 session3 内的 twin-agent（127.0.0.1:18765）
    if (sub.startsWith('/twin/')) {
      const target = sub.slice('/twin'.length); // /ping /shot /act /run /windows ...
      return forwardTwin(req, res, target);
    }

    sendJson(res, 404, { ok: false, error: 'not found' });
  } catch (e) {
    sendJson(res, 500, { ok: false, error: String((e && e.message) || e) });
  }
}

export const name = 'bg-input';
export const inject = ['webServer'];

export function apply(ctx) {
  ctx.effect(() => ctx.webServer.register({
    kind: 'prefix',
    path: ROUTE,
    handler: (req, res) => { void dispatch(req, res); },
  }), 'bg-input: ' + ROUTE);
}

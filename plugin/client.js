window.__ModuleLoader__.load({
  id: '@local/bg-input',
  factory(require) {
    const React = require('react');
    const h = React.createElement;
    const { useState, useEffect, useRef } = React;
    const PANEL_ID = 'bg-input';

    const CSS = [
      '.bg-root{color:var(--dsw-alias-label-primary);font-size:13px;line-height:1.5;}',
      '.bg-wrap{max-width:760px;margin:0 auto;padding:28px 32px 60px;display:flex;flex-direction:column;gap:16px;}',
      '.bg-head{display:flex;align-items:center;gap:12px;flex-wrap:wrap;}',
      '.bg-title{font-size:20px;font-weight:600;margin:0;}',
      '.bg-badge{padding:4px 11px;border-radius:999px;font-size:12px;border:0.5px solid var(--dsw-alias-border-l3);background:var(--dsw-alias-bg-layer-1);color:var(--dsw-alias-state-business-primary);}',
      '.bg-card{border:0.5px solid var(--dsw-alias-border-l3);background:var(--dsw-alias-bg-base);border-radius:12px;padding:16px 18px;display:flex;flex-direction:column;gap:10px;}',
      '.bg-sec{font-size:14px;font-weight:600;margin:0;}',
      '.bg-muted{color:var(--dsw-alias-label-tertiary);font-size:12px;}',
      '.bg-btn{padding:8px 14px;border-radius:8px;border:0.5px solid var(--dsw-alias-border-l3);background:var(--dsw-alias-bg-layer-1);color:var(--dsw-alias-label-primary);cursor:pointer;font-size:13px;}',
      '.bg-btn:hover{background:var(--dsw-alias-interactive-bg-hover);}',
      '.bg-btn.primary{background:var(--dsw-alias-state-business-primary);color:#fff;border-color:transparent;}',
      '.bg-btn:disabled{opacity:.5;cursor:default;}',
      '.bg-row{display:flex;gap:8px;align-items:center;flex-wrap:wrap;}',
      '.bg-input{padding:8px 10px;border-radius:8px;border:0.5px solid var(--dsw-alias-border-l3);background:var(--dsw-alias-bg-base);color:var(--dsw-alias-label-primary);font-size:13px;}',
      '.bg-input.sm{width:76px;}',
      '.bg-input.grow{flex:1;min-width:120px;}',
      '.bg-wins{display:flex;flex-direction:column;gap:2px;max-height:260px;overflow:auto;}',
      '.bg-win{display:flex;gap:10px;align-items:center;padding:8px 10px;border-radius:8px;border:0;background:transparent;color:var(--dsw-alias-label-primary);cursor:pointer;text-align:left;font-size:13px;}',
      '.bg-win:hover{background:var(--dsw-alias-interactive-bg-hover);}',
      '.bg-win.cur{background:var(--dsw-alias-interactive-bg-hover);font-weight:600;}',
      '.bg-win-proc{color:var(--dsw-alias-label-tertiary);font-size:12px;min-width:88px;}',
      '.bg-win-title{flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;}',
      '.bg-target{padding:8px 10px;border-radius:8px;background:var(--dsw-alias-bg-layer-1);font-size:12px;color:var(--dsw-alias-label-secondary);}',
      '.bg-shot{max-width:100%;border-radius:8px;border:0.5px solid var(--dsw-alias-border-l3);display:block;}',
      '.bg-els{display:flex;flex-direction:column;gap:2px;max-height:300px;overflow:auto;}',
      '.bg-el{display:flex;gap:8px;align-items:center;padding:6px 10px;border-radius:7px;font-size:12px;}',
      '.bg-el.inv{cursor:pointer;}',
      '.bg-el.inv:hover{background:var(--dsw-alias-interactive-bg-hover);}',
      '.bg-el-type{color:var(--dsw-alias-label-tertiary);min-width:96px;}',
      '.bg-el-name{flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;}',
      '.bg-err{padding:9px 12px;border-radius:8px;background:var(--dsw-alias-bg-base);border:0.5px solid var(--dsw-alias-state-error-primary);color:var(--dsw-alias-state-error-primary);font-size:12px;}',
    ].join('\n');

    function runAction(body) {
      const headers = Object.assign({ 'content-type': 'application/json', 'x-bg-input': '1' });
      return fetch('/bg-input/run', {
        method: 'POST', headers, body: JSON.stringify(body),
      }).then(r => r.json());
    }

    function BgIcon(props) {
      const size = props && props.size ? props.size : 20;
      return h('svg', {
        viewBox: '0 0 24 24', width: size, height: size, fill: 'none',
        stroke: 'currentColor', strokeWidth: 1.7, strokeLinejoin: 'round', strokeLinecap: 'round',
        'aria-hidden': true, style: { display: 'block' },
      },
        h('path', { d: 'M5 3l5 18 2.3-6.7L19 12 5 3z' }),
        h('path', { d: 'M12.3 14.3 19 20' }),
      );
    }

    function twinApi(sub, opts) {
      return fetch('/bg-input/twin' + sub, opts || {}).then(r => r.json());
    }
    function twinPost(sub, body) {
      return twinApi(sub, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body || {}) });
    }
    // 中文走码点，避免 GBK 链路把 unicode 参数变成 ????
    function codePoints(s) {
      return Array.from(String(s || '')).map(c => c.codePointAt(0).toString(16)).join(',');
    }

    function TwinIcon(props) {
      const size = props && props.size ? props.size : 20;
      return h('svg', {
        viewBox: '0 0 24 24', width: size, height: size, fill: 'none',
        stroke: 'currentColor', strokeWidth: 1.7, strokeLinejoin: 'round', strokeLinecap: 'round',
        'aria-hidden': true, style: { display: 'block' },
      },
        h('rect', { x: 2.5, y: 4, width: 19, height: 14, rx: 2 }),
        h('path', { d: 'M8 21h8M12 18v3' }),
        h('path', { d: 'M7 9l3 2-3 2M13 13h4' }),
      );
    }

    function TwinPanel() {
      const [online, setOnline] = useState(false);
      const [sid, setSid] = useState('');
      const [info, setInfo] = useState('');
      const [realText, setRealText] = useState('');
      const [shot, setShot] = useState('');
      const [wins, setWins] = useState([]);
      const [hwnd, setHwnd] = useState('');
      const [x, setX] = useState('400');
      const [y, setY] = useState('300');
      const [key, setKey] = useState('tab');
      const [exe, setExe] = useState('');
      const [args, setArgs] = useState('');
      const [err, setErr] = useState('');
      const [busy, setBusy] = useState(false);

      const ping = async () => {
        try {
          const r = await twinApi('/ping');
          setOnline(!!r.ok);
          setSid(r.ok && r.sessionId ? String(r.sessionId) : '');
          setInfo(r.ok ? ('分身 session ' + r.sessionId + '，agent pid ' + r.pid) : '');
        } catch (e) { setOnline(false); }
      };
      useEffect(() => { ping(); const t = setInterval(ping, 8000); return () => clearInterval(t); }, []);

      const wrap = async (fn) => { setBusy(true); setErr(''); try { await fn(); } catch (e) { setErr('失败：' + String(e)); } setBusy(false); };

      const doShot = () => wrap(async () => {
        const r = await twinApi('/shot');
        if (r.ok) setShot(r.image); else setErr(r.error || '截图失败');
      });
      const doWins = () => wrap(async () => {
        const r = await twinPost('/act', { action: 'windows' });
        if (r.ok) { setWins(r.windows || []); setInfo('读到 ' + (r.windows || []).length + ' 个窗口'); }
        else setErr(r.error || '读窗口失败');
      });
      const doAct = (body, msg) => wrap(async () => {
        const r = await twinPost('/act', Object.assign({ hwnd: Number(hwnd) || 0 }, body));
        if (r.ok) setInfo(msg); else setErr(r.error || '操作失败');
      });
      const doRun = () => wrap(async () => {
        const a = args ? args.split(/\s+/) : [];
        const r = await twinPost('/run', { exe, args: a, timeoutMs: 20000 });
        if (r.ok) setInfo('退出码 ' + r.code + '：' + String(r.stdout || r.stderr || '').slice(0, 300));
        else setErr(r.error || '运行失败');
      });

      return h('div', { className: 'bg-root' },
        h('style', null, CSS),
        h('div', { className: 'bg-wrap' },
          h('div', { className: 'bg-head' },
            h('h1', { className: 'bg-title' }, '桌面分身'),
            h('span', { className: 'bg-badge' }, online ? ('● 已连接 session ' + (sid || '?')) : '○ 分身未就绪'),
          ),
          h('div', { className: 'bg-muted' },
            '软件在独立桌面会话里跑，画面能截、图像识别能用，完全不碰你现在的屏幕和键鼠。',
          ),
          err ? h('div', { className: 'bg-err' }, err) : null,
          info ? h('div', { className: 'bg-target' }, info) : null,

          h('div', { className: 'bg-card' },
            h('div', { className: 'bg-row' },
              h('h2', { className: 'bg-sec' }, '分身画面'),
              h('button', { className: 'bg-btn primary', disabled: busy, onClick: doShot }, '截图'),
            ),
            h('div', { className: 'bg-muted' }, '抓的是分身整屏像素，不是物理屏幕——原神的图像识别碰不到。'),
            shot ? h('img', { className: 'bg-shot', src: shot, alt: '分身截图' })
              : h('div', { className: 'bg-muted' }, '点截图看分身当前画面。'),
          ),

          h('div', { className: 'bg-card' },
            h('div', { className: 'bg-row' },
              h('h2', { className: 'bg-sec' }, '窗口与操作'),
              h('button', { className: 'bg-btn', disabled: busy, onClick: doWins }, '刷新窗口'),
            ),
            h('div', { className: 'bg-wins' }, wins.length
              ? wins.map(w => h('button', {
                  key: w.hwnd,
                  className: 'bg-win' + (hwnd && Number(hwnd) === w.hwnd ? ' cur' : ''),
                  onClick: () => setHwnd(String(w.hwnd)),
                },
                  h('span', { className: 'bg-win-proc' }, w.process),
                  h('span', { className: 'bg-win-title' }, w.title || '(无标题)'),
                ))
              : h('div', { className: 'bg-muted' }, '点刷新列出分身里的窗口'),
            ),
            h('div', { className: 'bg-row' },
              h('span', null, 'hwnd'),
              h('input', { className: 'bg-input grow', value: hwnd, onChange: e => setHwnd(e.target.value), placeholder: '点上面窗口自动填' }),
            ),
            h('div', { className: 'bg-row' },
              h('span', null, 'X'),
              h('input', { className: 'bg-input sm', value: x, onChange: e => setX(e.target.value) }),
              h('span', null, 'Y'),
              h('input', { className: 'bg-input sm', value: y, onChange: e => setY(e.target.value) }),
              h('button', { className: 'bg-btn', disabled: busy, onClick: () => doAct({ action: 'click', x: Number(x), y: Number(y) }, '已在分身内点击') }, '点击'),
            ),
            h('div', { className: 'bg-row' },
              h('input', { className: 'bg-input grow', value: key, onChange: e => setKey(e.target.value), placeholder: 'tab / enter / 0x0D' }),
              h('button', { className: 'bg-btn', disabled: busy, onClick: () => doAct({ action: 'key', key }, '已发按键 ' + key) }, '发按键'),
              h('button', { className: 'bg-btn', disabled: busy, onClick: () => doAct({ action: 'elements' }, '已读元素（见下方端口返回）') }, '读元素'),
            ),
          ),

          h('div', { className: 'bg-card' },
            h('div', { className: 'bg-row' },
              h('h2', { className: 'bg-sec' }, '真输入（对微信等自绘界面有效）'),
            ),
            h('div', { className: 'bg-muted' }, '合成消息对 Qt 自绘界面无效；真输入用 mouse_event / keybd_event。会短暂把目标窗口提到分身前台，不碰你主桌面。'),
            h('div', { className: 'bg-row' },
              h('button', { className: 'bg-btn', disabled: busy, onClick: () => doAct({ action: 'realfocus' }, '已聚焦目标窗口') }, '聚焦'),
              h('button', { className: 'bg-btn', disabled: busy, onClick: () => doAct({ action: 'realclick', x: Number(x), y: Number(y) }, '真点击 ' + x + ',' + y) }, '真点击'),
              h('button', { className: 'bg-btn', disabled: busy, onClick: () => doAct({ action: 'realdblclick', x: Number(x), y: Number(y) }, '真双击') }, '真双击'),
            ),
            h('div', { className: 'bg-row' },
              h('input', { className: 'bg-input grow', value: realText, onChange: e => setRealText(e.target.value), placeholder: '要输入的文字（含中文）' }),
              h('button', { className: 'bg-btn primary', disabled: busy, onClick: () => doAct({ action: 'realtext', codePoints: codePoints(realText) }, '已输入：' + realText) }, '输入文字'),
            ),
            h('div', { className: 'bg-row' },
              h('input', { className: 'bg-input grow', value: key, onChange: e => setKey(e.target.value), placeholder: 'enter / tab / ctrl+v' }),
              h('button', { className: 'bg-btn', disabled: busy, onClick: () => doAct({ action: 'realkey', key }, '真按键 ' + key) }, '真按键'),
              h('button', { className: 'bg-btn', disabled: busy, onClick: () => doAct({ action: 'realcombo', key }, '真组合键 ' + key) }, '组合键'),
            ),
          ),

          h('div', { className: 'bg-card' },
            h('h2', { className: 'bg-sec' }, '在分身里开程序'),
            h('div', { className: 'bg-muted' }, 'exe 用完整路径，参数空格分隔。跑起来的窗口只在分身里，不占你前台。'),
            h('div', { className: 'bg-row' },
              h('input', { className: 'bg-input grow', value: exe, onChange: e => setExe(e.target.value), placeholder: 'C:\\path\\to\\app.exe' }),
            ),
            h('div', { className: 'bg-row' },
              h('input', { className: 'bg-input grow', value: args, onChange: e => setArgs(e.target.value), placeholder: '参数（可选）' }),
              h('button', { className: 'bg-btn primary', disabled: busy || !exe, onClick: doRun }, '运行'),
            ),
          ),
        ),
      );
    }

    function BgPanel() {
      const [target, setTarget] = useState(null); // {hwnd, title, process}
      const [windows, setWindows] = useState([]);
      const [shot, setShot] = useState('');
      const [elements, setElements] = useState([]);
      const [status, setStatus] = useState('');
      const [err, setErr] = useState('');
      const [busy, setBusy] = useState(false);
      const [x, setX] = useState('400');
      const [y, setY] = useState('300');
      const [key, setKey] = useState('tab');
      const [text, setText] = useState('');
      const alive = useRef(true);

      useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);

      const refreshWindows = async () => {
        setBusy(true); setErr('');
        try {
          const r = await runAction({ action: 'windows' });
          if (r.ok) setWindows(r.windows || []);
          else setErr(r.error || '读取窗口失败');
        } catch (e) { setErr('读取窗口失败：' + String(e)); }
        setBusy(false);
      };

      useEffect(() => { refreshWindows(); }, []);

      const needTarget = (fn) => async () => {
        if (!target) { setErr('先在上面选一个窗口'); return; }
        await fn();
      };

      const doAct = async (body, okMsg) => {
        setBusy(true); setErr(''); setStatus('');
        try {
          const r = await runAction(Object.assign({ hwnd: target.hwnd }, body));
          if (r.ok) {
            if (okMsg) setStatus(okMsg);
            if (r.image) setShot(r.image);
          } else setErr(r.error || '操作失败');
        } catch (e) { setErr('操作失败：' + String(e)); }
        setBusy(false);
      };

      const doElements = needTarget(async () => {
        setBusy(true); setErr('');
        try {
          const r = await runAction({ action: 'elements', hwnd: target.hwnd });
          if (r.ok) { setElements(r.elements || []); setStatus('读到 ' + (r.elements || []).length + ' 个可访问元素（总 ' + r.total + '）'); }
          else setErr(r.error || '读取元素失败');
        } catch (e) { setErr('读取元素失败：' + String(e)); }
        setBusy(false);
      });

      return h('div', { className: 'bg-root' },
        h('style', null, CSS),
        h('div', { className: 'bg-wrap' },
          h('div', { className: 'bg-head' },
            h('h1', { className: 'bg-title' }, '后台键鼠'),
            h('span', { className: 'bg-badge' }, '● 不抢前台'),
          ),
          h('div', { className: 'bg-muted' },
            '消息直投目标窗口，操作前后自动把焦点还给你原来的窗口。点按钮不会把目标弹到最前面。',
          ),
          err ? h('div', { className: 'bg-err' }, err) : null,
          status ? h('div', { className: 'bg-target' }, status) : null,

          h('div', { className: 'bg-card' },
            h('div', { className: 'bg-row' },
              h('h2', { className: 'bg-sec' }, '目标窗口'),
              h('button', { className: 'bg-btn', disabled: busy, onClick: refreshWindows }, '刷新列表'),
            ),
            target
              ? h('div', { className: 'bg-target' }, '已选：' + target.process + ' — ' + target.title + '（hwnd ' + target.hwnd + '）')
              : h('div', { className: 'bg-muted' }, '还没选窗口'),
            h('div', { className: 'bg-wins' }, windows.length
              ? windows.map(w =>
                  h('button', {
                    key: w.hwnd,
                    className: 'bg-win' + (target && target.hwnd === w.hwnd ? ' cur' : ''),
                    onClick: () => { setTarget(w); setErr(''); },
                  },
                    h('span', { className: 'bg-win-proc' }, w.process),
                    h('span', { className: 'bg-win-title' }, w.title || '(无标题)'),
                  ),
                )
              : h('div', { className: 'bg-muted' }, '点刷新列出窗口'),
            ),
            h('div', { className: 'bg-row' },
              h('button', {
                className: 'bg-btn', disabled: busy || !target,
                onClick: needTarget(() => doAct({ action: 'restore' }, '已恢复（焦点仍还给你）')),
              }, '恢复窗口'),
              h('button', {
                className: 'bg-btn', disabled: busy || !target,
                onClick: needTarget(() => doAct({ action: 'minimize' }, '已最小化')),
              }, '最小化'),
            ),
          ),

          h('div', { className: 'bg-card' },
            h('h2', { className: 'bg-sec' }, '鼠标点击'),
            h('div', { className: 'bg-muted' }, '坐标相对窗口左上角。窗口最小化时不能点，先恢复。'),
            h('div', { className: 'bg-row' },
              h('span', null, 'X'),
              h('input', { className: 'bg-input sm', value: x, onChange: e => setX(e.target.value) }),
              h('span', null, 'Y'),
              h('input', { className: 'bg-input sm', value: y, onChange: e => setY(e.target.value) }),
              h('button', {
                className: 'bg-btn primary', disabled: busy || !target,
                onClick: needTarget(() => doAct({ action: 'click', x: Number(x), y: Number(y) }, '已点击 (' + x + ',' + y + ')')),
              }, '点击'),
            ),
          ),

          h('div', { className: 'bg-card' },
            h('h2', { className: 'bg-sec' }, '键盘'),
            h('div', { className: 'bg-row' },
              h('input', { className: 'bg-input grow', value: key, onChange: e => setKey(e.target.value), placeholder: 'tab / enter / 0x0D / 单字符' }),
              h('button', {
                className: 'bg-btn', disabled: busy || !target,
                onClick: needTarget(() => doAct({ action: 'key', key: key }, '已发送按键 ' + key)),
              }, '发按键'),
            ),
            h('div', { className: 'bg-row' },
              h('input', { className: 'bg-input grow', value: text, onChange: e => setText(e.target.value), placeholder: '要输入的文字' }),
              h('button', {
                className: 'bg-btn', disabled: busy || !target || !text,
                onClick: needTarget(() => doAct({ action: 'text', text: text }, '已输入文字')),
              }, '输入文字'),
            ),
          ),

          h('div', { className: 'bg-card' },
            h('div', { className: 'bg-row' },
              h('h2', { className: 'bg-sec' }, '窗口截图'),
              h('button', {
                className: 'bg-btn', disabled: busy || !target,
                onClick: needTarget(() => doAct({ action: 'shot' }, '已截图')),
              }, '截图'),
            ),
            shot ? h('img', { className: 'bg-shot', src: shot, alt: '窗口截图' })
              : h('div', { className: 'bg-muted' }, '窗口最小化时抓到的是黑图，先恢复再截。'),
          ),

          h('div', { className: 'bg-card' },
            h('div', { className: 'bg-row' },
              h('h2', { className: 'bg-sec' }, '可访问元素（UIA）'),
              h('button', { className: 'bg-btn', disabled: busy || !target, onClick: doElements }, '读取元素'),
            ),
            h('div', { className: 'bg-muted' }, '浏览器/普通窗口点按钮常无效，用这里直接触发元素的"激活"动作，同样不抢前台。'),
            h('div', { className: 'bg-els' }, elements.map((el, i) =>
              h('div', {
                key: i,
                className: 'bg-el' + (el.invoke ? ' inv' : ''),
                title: el.value || '',
                onClick: el.invoke ? () => doAct({ action: 'invoke', name: el.name }, '已激活：' + el.name) : undefined,
              },
                h('span', { className: 'bg-el-type' }, String(el.type || '').replace('ControlType.', '')),
                h('span', { className: 'bg-el-name' }, el.name),
                el.value ? h('span', { className: 'bg-muted' }, '↗') : null,
              ),
            )),
          ),
        ),
      );
    }

    return {
      inject: ['slots'],
      apply(ctx) {
        ctx.slots.inject('main', () => ctx.slots.register({
          name: 'main',
          key: PANEL_ID,
        }, BgPanel));
        ctx.slots.inject('sidebar.panellist', () => ctx.slots.register({
          name: 'sidebar.panellist',
          id: PANEL_ID,
          order: 21,
          label: '后台键鼠',
        }, BgIcon));
        // 桌面分身：独立入口 + 独立面板
        ctx.slots.inject('main', () => ctx.slots.register({
          name: 'main',
          key: 'twin-desktop',
        }, TwinPanel));
        ctx.slots.inject('sidebar.panellist', () => ctx.slots.register({
          name: 'sidebar.panellist',
          id: 'twin-desktop',
          order: 22,
          label: '桌面分身',
        }, TwinIcon));
      },
    };
  },
});

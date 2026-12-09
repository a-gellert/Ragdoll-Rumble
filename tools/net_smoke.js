// Two-tab online smoke over Poki Netlib (real signaling + WebRTC):
//   tab A  /?net=host            creates a lobby, starts versus, seat 2 is remote
//   tab B  /?net=join&code=XXXX  joins, streams player 1's keys to the host
// Checks: B gets seat 2, B receives snapshots, holding D in tab B moves
// puppet 2 in tab A. Prints a JSON summary; exit code 1 on failure.
//
// usage: node tools/net_smoke.js <bundle_dir> <out_dir>
// Needs internet access (wss://netlib.poki.io signaling, STUN/TURN).
const fs = require('fs');
const path = require('path');
const http = require('http');
const { spawn } = require('child_process');

const BUNDLE = process.argv[2];
const OUT = process.argv[3] || 'captures/net';
if (!BUNDLE) { console.error('usage: node tools/net_smoke.js <bundle_dir> <out_dir>'); process.exit(2); }
fs.mkdirSync(OUT, { recursive: true });

const CANDIDATES = [
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
  'C:/Program Files/Microsoft/Edge/Application/msedge.exe',
  'C:/Program Files/Google/Chrome/Application/chrome.exe',
];
const BROWSER = CANDIDATES.find(p => fs.existsSync(p));
if (!BROWSER) { console.error('No Edge/Chrome found'); process.exit(1); }
const PORT = 8900 + Math.floor(Math.random() * 80);
const DBG = 9900 + Math.floor(Math.random() * 80);
const MIME = { '.html': 'text/html', '.js': 'application/javascript', '.wasm': 'application/wasm', '.json': 'application/json' };

const srv = http.createServer((req, res) => {
  let url = decodeURIComponent(req.url.split('?')[0]);
  if (url === '/') url = '/index.html';
  const root = path.resolve(BUNDLE);
  const fp = path.resolve(path.join(root, url));
  if (fp.startsWith(root) && fs.existsSync(fp) && fs.statSync(fp).isFile()) {
    res.writeHead(200, { 'Content-Type': MIME[path.extname(fp)] || 'application/octet-stream' });
    fs.createReadStream(fp).pipe(res);
  } else { res.writeHead(404); res.end(); }
});

const sleep = ms => new Promise(r => setTimeout(r, ms));

function connect(wsUrl, name) {
  const ws = new WebSocket(wsUrl);
  let id = 0;
  const tab = { name, errors: 0, logs: [] };
  ws.addEventListener('message', ev => {
    const d = JSON.parse(ev.data);
    if (d.method === 'Runtime.consoleAPICalled') {
      const line = d.params.args.map(a => a.value !== undefined ? a.value : a.description).join(' ');
      if (/ERROR:SCRIPT|stack traceback|attempt to (index|call|perform|compare|concatenate)/.test(line)) {
        tab.errors++; console.log(`[${name} lua-err]`, line.trim());
      } else if (/net[: ]/.test(line)) { console.log(`[${name}]`, line.trim()); }
    } else if (d.method === 'Runtime.exceptionThrown') {
      tab.errors++; console.log(`[${name} js-err]`, d.params.exceptionDetails.text);
    }
  });
  tab.cdp = (method, params = {}) => new Promise(res => {
    const my = ++id;
    const on = ev => { const d = JSON.parse(ev.data); if (d.id === my) { ws.removeEventListener('message', on); res(d.result); } };
    ws.addEventListener('message', on);
    ws.send(JSON.stringify({ id: my, method, params }));
  });
  tab.eval = async expr => {
    const r = await tab.cdp('Runtime.evaluate', { expression: expr, returnByValue: true });
    return r && r.result ? r.result.value : undefined;
  };
  tab.info = async () => tab.eval('window.__rrnet || null');
  tab.key = (type, code, vk) => tab.cdp('Input.dispatchKeyEvent', { type, key: code.replace('Key', '').toLowerCase(), code, windowsVirtualKeyCode: vk, nativeVirtualKeyCode: vk });
  tab.shot = async file => {
    const s = await tab.cdp('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(path.join(OUT, file), Buffer.from(s.data, 'base64'));
  };
  tab.open = new Promise(r => ws.addEventListener('open', async () => {
    await tab.cdp('Runtime.enable'); await tab.cdp('Page.enable');
    await tab.cdp('Emulation.setDeviceMetricsOverride', { width: 1280, height: 720, deviceScaleFactor: 1, mobile: false });
    r();
  }));
  return tab;
}

async function waitFor(tab, pred, secs, what) {
  for (let i = 0; i < secs * 2; i++) {
    const info = await tab.info();
    if (info && pred(info)) return info;
    await sleep(500);
  }
  throw new Error(`${tab.name}: timeout waiting for ${what}: ${JSON.stringify(await tab.info())}`);
}

srv.listen(PORT, '127.0.0.1', async () => {
  const prof = path.resolve(OUT, '_prof_' + PORT);
  const base = `http://127.0.0.1:${PORT}/`;
  const proc = spawn(BROWSER, [
    '--headless=new', '--disable-gpu', '--use-angle=swiftshader', '--enable-unsafe-swiftshader',
    '--autoplay-policy=no-user-gesture-required', `--remote-debugging-port=${DBG}`, '--window-size=1280,720',
    '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows',
    `--user-data-dir=${prof}`, '--no-first-run', '--no-default-browser-check', base + '?net=host',
  ], { stdio: 'ignore' });
  const kill = () => { try { spawn('taskkill', ['/pid', String(proc.pid), '/T', '/F'], { stdio: 'ignore' }); } catch {} };
  const summary = { ok: false };
  let A, B;
  try {
    let pageA;
    for (let i = 0; i < 40 && !pageA; i++) {
      await sleep(250);
      try { pageA = (await (await fetch(`http://127.0.0.1:${DBG}/json`)).json()).find(t => t.type === 'page'); } catch {}
    }
    A = connect(pageA.webSocketDebuggerUrl, 'host');
    await A.open;
    const a1 = await waitFor(A, i => i.lobby, 60, 'lobby');
    summary.lobby = a1.lobby;
    console.log('host lobby', a1.lobby, 'id', a1.id);

    // a separate window, not a tab: a background tab stops rendering and the
    // host would freeze
    const ver = await (await fetch(`http://127.0.0.1:${DBG}/json/version`)).json();
    const br = connect(ver.webSocketDebuggerUrl, 'browser');
    await br.open;
    const created = await br.cdp('Target.createTarget', { url: base + '?net=join&code=' + a1.lobby, newWindow: true });
    let t;
    for (let i = 0; i < 20 && !t; i++) {
      await sleep(250);
      t = (await (await fetch(`http://127.0.0.1:${DBG}/json`)).json()).find(x => x.id === created.targetId);
    }
    B = connect(t.webSocketDebuggerUrl, 'join');
    await B.open;
    const b1 = await waitFor(B, i => i.seat !== undefined && i.seat !== null, 90, 'seat');
    summary.seat = b1.seat;
    console.log('client seat', b1.seat);

    const a2 = await waitFor(A, i => i.match_phase === 'fight' && i.p2x !== undefined, 90, 'fight');
    summary.p2_before = [a2.p2x, a2.p2z];
    await A.shot('host_before.png');
    await B.key('keyDown', 'KeyS', 83);
    await sleep(4000);
    await B.key('keyUp', 'KeyS', 83);
    await sleep(1500);
    const a3 = await A.info();
    const b3 = await B.info();
    summary.p2_after = [a3.p2x, a3.p2z];
    summary.moved = Math.hypot(a3.p2x - a2.p2x, a3.p2z - a2.p2z);
    summary.client_snap_tick = b3.snaps;
    summary.client_events = b3.events;
    summary.host_bytes = a3.bytes;
    summary.client_bytes = b3.bytes;
    summary.host_tick = a3.tick;
    summary.peers = [a3.peers, b3.peers];
    await A.shot('host_after.png');
    await B.shot('client.png');
    summary.errors = A.errors + B.errors;
    summary.ok = b1.seat === 2 && summary.moved > 0.8 && b3.snaps > 0 && summary.errors === 0;
  } catch (e) {
    summary.error = String(e.message || e);
    if (A) summary.host = await A.info().catch(() => null);
    if (B) summary.client = await B.info().catch(() => null);
  }
  console.log(JSON.stringify(summary, null, 1));
  kill();
  srv.close();
  setTimeout(() => process.exit(summary.ok ? 0 : 1), 500);
});

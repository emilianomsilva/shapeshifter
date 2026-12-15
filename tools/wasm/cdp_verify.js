// Committed Phase D verification harness (auditor E-L8): drives headless
// Chrome over CDP with REAL time waits, reports page status (cmds/fps),
// collects console/exceptions, and captures a PNG screenshot.
// Prereqs: serve running (nimble wasm_demo on :8080) and Chrome launched with
//   --remote-debugging-port=9223 --user-data-dir=<tmp> about:blank
// Usage: node tools/wasm/cdp_verify.js [baseUrl] [debugPort] [screenshotPath] [waitMs]
// Screenshot default: $SS_CDP_SCREENSHOT, else <os.tmpdir()>/shapeshifter_demo_cdp.png
'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

async function main() {
  const baseUrl = process.argv[2] || 'http://127.0.0.1:8080/';
  const debugPort = process.argv[3] || '9223';
  const defaultShot = process.env.SS_CDP_SCREENSHOT ||
    path.join(os.tmpdir(), 'shapeshifter_demo_cdp.png');
  const shotPath = process.argv[4] || defaultShot;
  const waitMs = Number(process.argv[5] || 9000);
  const listRes = await fetch('http://127.0.0.1:' + debugPort + '/json/list');
  const targets = await listRes.json();
  const page = targets.find((t) => t.type === 'page');
  if (!page) throw new Error('no page target: ' + JSON.stringify(targets));
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
  let nextId = 1;
  const pending = new Map();
  const consoleEvents = [];
  ws.onmessage = (ev) => {
    const msg = JSON.parse(ev.data);
    if (msg.id && pending.has(msg.id)) { pending.get(msg.id)(msg); pending.delete(msg.id); }
    if (msg.method === 'Runtime.consoleAPICalled') {
      consoleEvents.push('console.' + msg.params.type + ': ' + msg.params.args.map((a) => a.value ?? a.description ?? '').join(' '));
    }
    if (msg.method === 'Runtime.exceptionThrown') {
      consoleEvents.push('EXCEPTION: ' + JSON.stringify(msg.params.exceptionDetails.exception).slice(0, 500));
    }
  };
  const send = (method, params = {}) => new Promise((resolve) => {
    const id = nextId++;
    pending.set(id, resolve);
    ws.send(JSON.stringify({ id, method, params }));
  });
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 950, deviceScaleFactor: 1, mobile: false });
  await send('Page.navigate', { url: baseUrl });
  await new Promise((r) => setTimeout(r, waitMs));
  const evalRes = await send('Runtime.evaluate', {
    expression: `JSON.stringify({status: document.getElementById('status').textContent, fps: window.__ssFps || null, events: (window.__ssLastEvents || []).length})`,
    returnByValue: true,
  });
  console.log('EVAL:', evalRes.result?.result?.value ?? JSON.stringify(evalRes.result));
  for (const e of consoleEvents) console.log(e.slice(0, 300));
  const exceptions = consoleEvents.filter((e) => e.startsWith('EXCEPTION'));
  const shot = await send('Page.captureScreenshot', { format: 'png' });
  if (shot.result && shot.result.data) {
    fs.writeFileSync(shotPath, Buffer.from(shot.result.data, 'base64'));
    console.log('screenshot:', shotPath, fs.statSync(shotPath).size, 'bytes');
  }
  ws.close();
  if (exceptions.length > 0) process.exit(1);
}

main().catch((e) => { console.error(e); process.exit(1); });

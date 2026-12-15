// Node tests for the pure Canvas2D translator (ADR-010 Phase D): a mock 2D
// context records every call; no browser or wasm module required. Covers
// layer ops, radial gradients, full event fields, a11y readers, clipboard
// marshalling, and cap/error truncation paths.
'use strict';
const assert = require('node:assert');
const {
  ABI, DRAW_CMD_KIND, KEY_ACTION, GRADIENT_KIND, cssColor, cmdsToOps, renderCmds,
  sendText, sendClipboard, readEngineString, readEngineCmds, readEngineEvents,
  readEngineA11y,
} = require('./host.js');

function mockCtx(record) {
  const gradient = { addColorStop(off, color) { record.push(['addColorStop', off, color]); } };
  return {
    save() { record.push(['save']); },
    restore() { record.push(['restore']); },
    beginPath() { record.push(['beginPath']); },
    rect(x, y, w, h) { record.push(['rect', x, y, w, h]); },
    roundRect(x, y, w, h, r) { record.push(['roundRect', x, y, w, h, r]); },
    clip() { record.push(['clip']); },
    fill() { record.push(['fill']); },
    stroke() { record.push(['stroke']); },
    fillRect(x, y, w, h) { record.push(['fillRect', x, y, w, h]); },
    fillText(text, x, y) { record.push(['fillText', text, x, y]); },
    moveTo(x, y) { record.push(['moveTo', x, y]); },
    lineTo(x, y) { record.push(['lineTo', x, y]); },
    closePath() { record.push(['closePath']); },
    drawImage(img, x, y, w, h) { record.push(['drawImage', img.tag, x, y, w, h]); },
    createLinearGradient(...a) { record.push(['createLinearGradient', ...a]); return gradient; },
    createRadialGradient(...a) { record.push(['createRadialGradient', ...a]); return gradient; },
    set fillStyle(v) { record.push(['fillStyle', v]); },
    set strokeStyle(v) { record.push(['strokeStyle', v]); },
    set lineWidth(v) { record.push(['lineWidth', v]); },
    set globalCompositeOperation(v) { record.push(['gco', v]); },
    set globalAlpha(v) { record.push(['globalAlpha', v]); },
    set filter(v) { record.push(['filter', v]); },
    set font(v) { record.push(['font', v]); },
    set textBaseline(v) { record.push(['textBaseline', v]); },
    set shadowColor(v) { record.push(['shadowColor', v]); },
    set shadowBlur(v) { record.push(['shadowBlur', v]); },
    set shadowOffsetX(v) { record.push(['shadowOffsetX', v]); },
    set shadowOffsetY(v) { record.push(['shadowOffsetY', v]); },
  };
}

function f32(kind, fill) {
  const f = new Array(ABI.cmdFloats).fill(0);
  f[0] = kind;
  if (fill) Object.assign(f, fill);
  return f;
}

function flatRecord(record) {
  return record.map((r) => r.join(':')).join('|');
}

// ABI constants mirror contracts ordinals (native test guards drift).
assert.strictEqual(ABI.version, 2);
assert.ok(DRAW_CMD_KIND.cmdLayerPush >= 0);
assert.ok(KEY_ACTION.kaBackspace >= 0);
assert.ok(GRADIENT_KIND.gkRadial >= 0);
assert.strictEqual(cssColor([9, 1, 0.5, 0, 0.25], 1), 'rgba(255,128,0,0.25)');
assert.strictEqual(cssColor([1, 2], 1), 'rgba(0,0,0,0)');

// sendText/sendClipboard marshal through malloc (never pass a Uint8Array as
// the i32 pointer argument — Number(typedarray) coercion silently corrupts).
{
  const backing = new ArrayBuffer(64);
  const calls = [];
  const fakeEx = {
    memory: { buffer: backing },
    malloc(n) { calls.push(['malloc', n]); return 8; },
    free(p) { calls.push(['free', p]); },
    ss_text(ptr, len) { calls.push(['ss_text', ptr, len]); return 0; },
    ss_clipboard_set(ptr, len) { calls.push(['ss_clipboard_set', ptr, len]); return 0; },
  };
  const rc = sendText(fakeEx, new TextEncoder().encode('hé'));
  assert.strictEqual(rc, 0);
  assert.deepStrictEqual(calls, [['malloc', 3], ['ss_text', 8, 3], ['free', 8]]);
  assert.strictEqual(new TextDecoder().decode(new Uint8Array(backing).slice(8, 11)), 'hé');
  assert.strictEqual(sendText(fakeEx, new Uint8Array(0)), 0);
  calls.length = 0;
  assert.strictEqual(sendClipboard(fakeEx, new TextEncoder().encode('ação')), 0);
  assert.deepStrictEqual(calls, [['malloc', 6], ['ss_clipboard_set', 8, 6], ['free', 8]]);
  calls.length = 0;
  assert.strictEqual(sendClipboard(fakeEx, new Uint8Array(0)), 0);
  assert.deepStrictEqual(calls, [['ss_clipboard_set', 0, 0]]);
  const oomEx = {
    memory: { buffer: backing },
    malloc() { return 0; }, free() {},
    ss_text() { throw new Error('must not call'); },
    ss_clipboard_set() { throw new Error('must not call'); },
  };
  assert.strictEqual(sendText(oomEx, new Uint8Array([65])), -1);
  assert.strictEqual(sendClipboard(oomEx, new Uint8Array([65])), -1);
}

const cmds = [
  { f: f32(DRAW_CMD_KIND.cmdImage, { 7: 1 }), text: 'logo', points: [], grad: null },
  { f: f32(DRAW_CMD_KIND.cmdClipPush, { 1: 10, 2: 10, 3: 100, 4: 50, 34: 8 }), text: '', points: [], grad: null },
  { f: f32(DRAW_CMD_KIND.cmdRect, { 1: 12, 2: 12, 3: 80, 4: 40, 5: 1, 6: 0, 7: 0, 8: 1, 9: 6, 10: 2, 12: 2, 28: 0, 29: 1, 30: 0, 31: 1 }), text: '', points: [], grad: null },
  { f: f32(DRAW_CMD_KIND.cmdText, { 1: 16, 2: 20, 5: 1, 6: 1, 7: 1, 8: 1, 11: 14, 13: 20, 14: 600, 26: 1 }), text: 'Ação €100', points: [], grad: null },
  { f: f32(DRAW_CMD_KIND.cmdClipPop), text: '', points: [], grad: null },
  { f: f32(DRAW_CMD_KIND.cmdGradient, { 1: 0, 2: 0, 3: 50, 4: 50, 32: 12 }), text: '', points: [], grad: { kind: GRADIENT_KIND.gkLinear, angle: 90, cx: 0.5, cy: 0.5, stops: [{ offset: 0, color: 'rgba(255,0,0,1)' }, { offset: 1, color: 'rgba(0,0,255,1)' }] } },
  { f: f32(DRAW_CMD_KIND.cmdPath, { 5: 0, 8: 1, 15: 2, 20: 1, 22: 1 }), text: '', points: [0, 0, 10, 0, 10, 10], grad: null },
  { f: f32(DRAW_CMD_KIND.cmdShadow, { 1: 5, 2: 5, 3: 20, 4: 20, 5: 0, 6: 0, 7: 0, 8: 0.5, 9: 4, 16: 3, 17: 4, 18: 9 }), text: '', points: [], grad: null },
  { f: f32(99), text: '', points: [], grad: null },
];
cmds[0].f[1] = 200; cmds[0].f[2] = 30; cmds[0].f[3] = 64; cmds[0].f[4] = 64; cmds[0].f[8] = 0.75;

const ops = cmdsToOps(cmds);
assert.strictEqual(ops.length, 8, 'unknown kind 99 must be dropped');
assert.strictEqual(ops[0].op, 'image');
assert.strictEqual(ops[1].radius, 8);
assert.strictEqual(ops[2].border, 'rgba(0,255,0,1)');
assert.strictEqual(ops[5].radius, 12);
assert.strictEqual(ops[7].radius, 4);
assert.strictEqual(ops[2].blend, 'multiply');
assert.strictEqual(ops[3].italic, true);

const record = [];
const images = { logo: { width: 8, tag: 'logo-img' } };
renderCmds(mockCtx(record), cmds, images);
const flat = flatRecord(record);
assert.ok(flat.includes('drawImage:logo-img:200:30:64:64'), flat);
assert.ok(flat.includes('gco:multiply'), flat);
assert.ok(flat.includes('fillText:Ação €100:16:30'), flat);
assert.ok(flat.includes('font:italic 600 14px sans-serif'), flat);
assert.ok(flat.includes('createLinearGradient'), flat);
assert.ok(flat.includes('addColorStop:0:rgba(255,0,0,1)'), flat);
assert.ok(flat.includes('moveTo:0:0') && flat.includes('lineTo:10:10') && flat.includes('closePath'), flat);
assert.ok(flat.includes('strokeStyle:rgba(0,255,0,1)'), flat);
assert.ok(flat.includes('roundRect:10:10:100:50:8'), flat);
assert.ok(flat.includes('roundRect:0:0:50:50:12'), flat);
assert.ok(flat.includes('shadowBlur:9'), flat);
assert.ok(flat.includes('clip') && flat.includes('roundRect:10:10:100:50:8'), flat);
const saves = record.filter((r) => r[0] === 'save').length;
const restores = record.filter((r) => r[0] === 'restore').length;
assert.strictEqual(saves, restores, 'save/restore imbalance: ' + saves + ' vs ' + restores);

// Layer push/pop: group opacity + backdrop blur approximation via ctx.filter.
{
  const layerCmds = [
    { f: f32(DRAW_CMD_KIND.cmdLayerPush, { 1: 10, 2: 20, 3: 100, 4: 80, 9: 0.5, 18: 8 }), text: '', points: [], grad: null },
    { f: f32(DRAW_CMD_KIND.cmdRect, { 1: 12, 2: 22, 3: 20, 4: 20, 5: 1, 8: 1 }), text: '', points: [], grad: null },
    { f: f32(DRAW_CMD_KIND.cmdLayerPop), text: '', points: [], grad: null },
  ];
  const layerOps = cmdsToOps(layerCmds);
  assert.strictEqual(layerOps[0].op, 'layerPush');
  assert.strictEqual(layerOps[0].opacity, 0.5);
  assert.strictEqual(layerOps[0].blur, 8);
  assert.strictEqual(layerOps[2].op, 'layerPop');
  const rec = [];
  renderCmds(mockCtx(rec), layerCmds, {});
  const fl = flatRecord(rec);
  assert.ok(fl.includes('globalAlpha:0.5'), fl);
  assert.ok(fl.includes('filter:blur(8px)'), fl);
  const s = rec.filter((r) => r[0] === 'save').length;
  const r = rec.filter((r) => r[0] === 'restore').length;
  assert.strictEqual(s, r, 'layer save/restore imbalance: ' + s + ' vs ' + r);
  // Zero blur must not set ctx.filter.
  const recNoBlur = [];
  renderCmds(mockCtx(recNoBlur), [
    { f: f32(DRAW_CMD_KIND.cmdLayerPush, { 9: 1, 18: 0 }), text: '', points: [], grad: null },
    { f: f32(DRAW_CMD_KIND.cmdLayerPop), text: '', points: [], grad: null },
  ], {});
  assert.ok(!recNoBlur.some((x) => x[0] === 'filter'), 'blur=0 must not set filter');
}

// Radial gradient: kind 2 -> createRadialGradient centered at normalized cx/cy.
{
  const radial = {
    f: f32(DRAW_CMD_KIND.cmdGradient, { 1: 10, 2: 10, 3: 100, 4: 80, 32: 4 }),
    text: '', points: [],
    grad: {
      kind: GRADIENT_KIND.gkRadial, angle: 0, cx: 0.25, cy: 0.75,
      stops: [{ offset: 0, color: 'rgba(255,0,0,1)' }, { offset: 1, color: 'rgba(0,0,255,1)' }],
    },
  };
  const rec = [];
  renderCmds(mockCtx(rec), [radial], {});
  const fl = flatRecord(rec);
  assert.ok(fl.includes('createRadialGradient:35:70:0:35:70:50'), fl);
  assert.ok(fl.includes('addColorStop:1:rgba(0,0,255,1)'), fl);
  assert.ok(fl.includes('roundRect:10:10:100:80:4'), fl);
}

// readEngineString cap/error paths (need <= 0 must not allocate).
{
  const noMalloc = { malloc() { throw new Error('must not allocate'); } };
  assert.strictEqual(readEngineString(noMalloc, () => -5, 0), '');
  assert.strictEqual(readEngineString(noMalloc, () => 0, 0), '');
}

// Fake wasm exports object: exercise the pure readers end-to-end.
{
  const backing = new ArrayBuffer(16384);
  let bump = 1024;
  const cmdFloats = [
    f32(DRAW_CMD_KIND.cmdRect, { 1: 1, 2: 2, 3: 30, 4: 40, 5: 0.5, 8: 1, 9: 4 }),
    f32(DRAW_CMD_KIND.cmdGradient, { 1: 50, 2: 2, 3: 80, 4: 40 }),
    f32(DRAW_CMD_KIND.cmdPath, { 5: 0, 8: 1, 15: 2, 20: 1, 22: 1 }),
  ];
  const writeString = (s, ptr, cap) => {
    const bytes = new TextEncoder().encode(s);
    if (ptr) new Uint8Array(backing, ptr, Math.min(cap, bytes.length)).set(bytes.subarray(0, Math.min(cap, bytes.length)));
    return bytes.length;
  };
  let eventCapSeen = 0;
  const fake = {
    memory: { buffer: backing },
    malloc(n) { const p = bump; bump += n; return p; },
    free() {},
    ss_drawcmd_count() { return 3; },
    ss_drawcmd_at(i, ptr, cap) {
      const view = new Float32Array(backing, ptr, Math.min(cap, ABI.cmdFloats));
      view.set(cmdFloats[i].slice(0, view.length));
      return ABI.cmdFloats;
    },
    ss_drawcmd_text() { return 0; },
    ss_drawcmd_path(i, ptr, cap) {
      if (i !== 2) return -3;
      if (ptr) new Float32Array(backing, ptr, Math.min(cap, 6)).set([0, 0, 10, 0, 5, 8]);
      return 6;
    },
    ss_drawcmd_grad(i, ptr, cap) {
      if (i !== 1) return -3;
      const vals = [1, 90, 0.5, 0.5, 2, 0, 1, 0, 0, 1, 1, 0, 0, 1, 1];
      if (ptr) new Float32Array(backing, ptr, Math.min(cap, vals.length)).set(vals.slice(0, Math.min(cap, vals.length)));
      return vals.length;
    },
    ss_event_count() { return 1; },
    ss_event_at(i, ptr, cap) {
      eventCapSeen = cap;
      const vals = [3, -1, 12.5, 34.5, 0.25, -0.5, 1.5, 2, 1];
      if (ptr) new Float32Array(backing, ptr, Math.min(cap, vals.length)).set(vals.slice(0, Math.min(cap, vals.length)));
      return ABI.eventFloats;
    },
    ss_event_target(i, ptr, cap) { return writeString('btnOk', ptr, cap); },
    ss_event_payload(i, ptr, cap) { return writeString('pay', ptr, cap); },
    ss_a11y_count() { return 2; },
    ss_a11y_at(i, ptr, cap) {
      const vals = i === 0 ? [3, 1, 1, 0, 1, 0, 10, 20, 30, 40] : [4, 0, 0, 1, 0, 0, 0, 0, 5, 6];
      if (ptr) new Float32Array(backing, ptr, Math.min(cap, vals.length)).set(vals.slice(0, Math.min(cap, vals.length)));
      return ABI.a11yFloats;
    },
    ss_a11y_id(i, ptr, cap) { return writeString(i === 0 ? 'btnOk' : 'list1', ptr, cap); },
    ss_a11y_parent(i, ptr, cap) { return writeString(i === 0 ? 'root' : 'btnOk', ptr, cap); },
    ss_a11y_name(i, ptr, cap) { return writeString(i === 0 ? 'OK button' : 'Items', ptr, cap); },
    ss_a11y_value(i, ptr, cap) { return writeString(i === 0 ? '1' : '3', ptr, cap); },
    ss_a11y_hint(i, ptr, cap) { return writeString(i === 0 ? 'submit' : '', ptr, cap); },
  };
  const cmdsOut = readEngineCmds(fake);
  assert.strictEqual(cmdsOut.length, 3);
  assert.deepStrictEqual(cmdsOut[2].points, [0, 0, 10, 0, 5, 8]);
  assert.strictEqual(cmdsOut[1].grad.stops.length, 2);
  const rec2 = [];
  renderCmds(mockCtx(rec2), cmdsOut, {});
  const flat2 = flatRecord(rec2);
  assert.ok(flat2.includes('createLinearGradient'), flat2);
  assert.ok(flat2.includes('lineTo:5:8'), flat2);
  const events = readEngineEvents(fake);
  assert.strictEqual(eventCapSeen, ABI.eventFloats);
  assert.deepStrictEqual(events, [{
    kind: 3, rowIndex: -1, px: 12.5, py: 34.5, deltaX: 0.25, deltaY: -0.5,
    scaleFactor: 1.5, pointerId: 2, pointerKind: 1, target: 'btnOk', payload: 'pay',
  }]);
  const a11y = readEngineA11y(fake);
  assert.strictEqual(a11y.length, 2);
  assert.deepStrictEqual(a11y[0], {
    role: 3, focusable: true, focused: true, disabled: false, expanded: true,
    hidden: false, rect: { x: 10, y: 20, w: 30, h: 40 }, id: 'btnOk', parent: 'root',
    name: 'OK button', value: '1', hint: 'submit',
  });
  assert.strictEqual(a11y[1].disabled, true);
  assert.strictEqual(a11y[1].focusable, false);
  assert.strictEqual(a11y[1].name, 'Items');
}

// Reader error / cap paths: zero count, OOM, bad stride, truncated stops.
{
  assert.deepStrictEqual(readEngineCmds({ ss_drawcmd_count: () => 0 }), []);
  assert.deepStrictEqual(readEngineEvents({ ss_event_count: () => 0 }), []);
  assert.deepStrictEqual(readEngineA11y({ ss_a11y_count: () => 0 }), []);
  assert.deepStrictEqual(readEngineCmds({ ss_drawcmd_count: () => 1, malloc: () => 0 }), []);
  assert.deepStrictEqual(readEngineEvents({ ss_event_count: () => 1, malloc: () => 0 }), []);
  assert.deepStrictEqual(readEngineA11y({ ss_a11y_count: () => 1, malloc: () => 0 }), []);
  const backing = new ArrayBuffer(4096);
  const badStride = {
    memory: { buffer: backing },
    ss_drawcmd_count: () => 1,
    malloc: () => 64,
    free() {},
    ss_drawcmd_at: () => 16,
    ss_drawcmd_text: () => 0,
  };
  assert.deepStrictEqual(readEngineCmds(badStride), [], 'bad stride must skip command');
  const eventBad = {
    memory: { buffer: backing },
    ss_event_count: () => 1,
    malloc: () => 64,
    free() {},
    ss_event_at: () => 2,
  };
  assert.deepStrictEqual(readEngineEvents(eventBad), [], 'bad event stride must skip');
  const a11yBad = {
    memory: { buffer: backing },
    ss_a11y_count: () => 1,
    malloc: () => 64,
    free() {},
    ss_a11y_at: () => 2,
  };
  assert.deepStrictEqual(readEngineA11y(a11yBad), [], 'bad a11y stride must skip');
  const trunc = {
    memory: { buffer: backing },
    ss_drawcmd_count: () => 1,
    malloc: () => 64,
    free() {},
    ss_drawcmd_at(i, ptr, cap) {
      const f = f32(DRAW_CMD_KIND.cmdGradient);
      new Float32Array(backing, ptr, Math.min(cap, ABI.cmdFloats)).set(f.slice(0, Math.min(cap, ABI.cmdFloats)));
      return ABI.cmdFloats;
    },
    ss_drawcmd_text: () => 0,
    ss_drawcmd_grad(i, ptr, cap) {
      // stopCount claims 3 but only 2 stops (15 floats) fit in the payload.
      const vals = [1, 90, 0.5, 0.5, 3, 0, 1, 0, 0, 1, 1, 0, 0, 1, 1];
      if (ptr) new Float32Array(backing, ptr, Math.min(cap, vals.length)).set(vals);
      return vals.length;
    },
  };
  const tc = readEngineCmds(trunc);
  assert.strictEqual(tc.length, 1);
  assert.strictEqual(tc[0].grad.stops.length, 2, 'truncated stop list must clamp');
}

console.log('HOST TEST OK (' + record.length + ' mock calls)');

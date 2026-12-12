// Node tests for the pure Canvas2D translator (ADR-010 Phase D): a mock 2D
// context records every call; no browser or wasm module required.
'use strict';
const assert = require('node:assert');
const { cssColor, cmdsToOps, renderCmds } = require('./host.js');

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
    set font(v) { record.push(['font', v]); },
    set textBaseline(v) { record.push(['textBaseline', v]); },
    set shadowColor(v) { record.push(['shadowColor', v]); },
    set shadowBlur(v) { record.push(['shadowBlur', v]); },
    set shadowOffsetX(v) { record.push(['shadowOffsetX', v]); },
    set shadowOffsetY(v) { record.push(['shadowOffsetY', v]); },
  };
}

function f32(kind, fill) {
  const f = new Array(28).fill(0);
  f[0] = kind;
  if (fill) Object.assign(f, fill);
  return f;
}

assert.strictEqual(cssColor([9, 1, 0.5, 0, 0.25], 1), 'rgba(255,128,0,0.25)');

const cmds = [
  { f: f32(6, { 7: 1 }), text: 'logo', points: [], grad: null }, // image tint alpha slot 8 = 0 here; set below
  { f: f32(2, { 1: 10, 2: 10, 3: 100, 4: 50 }), text: '', points: [], grad: null },
  { f: f32(0, { 1: 12, 2: 12, 3: 80, 4: 40, 5: 1, 6: 0, 7: 0, 8: 1, 9: 6, 10: 2, 12: 2 }), text: '', points: [], grad: null },
  { f: f32(1, { 1: 16, 2: 20, 5: 1, 6: 1, 7: 1, 8: 1, 11: 14, 13: 20, 14: 600, 26: 1 }), text: 'Ação €100', points: [], grad: null },
  { f: f32(3), text: '', points: [], grad: null },
  { f: f32(5, { 1: 0, 2: 0, 3: 50, 4: 50 }), text: '', points: [], grad: { kind: 1, angle: 90, cx: 0.5, cy: 0.5, stops: [{ offset: 0, color: 'rgba(255,0,0,1)' }, { offset: 1, color: 'rgba(0,0,255,1)' }] } },
  { f: f32(7, { 5: 0, 8: 1, 15: 2, 20: 1, 22: 1 }), text: '', points: [0, 0, 10, 0, 10, 10], grad: null },
  { f: f32(4, { 1: 5, 2: 5, 3: 20, 4: 20, 5: 0, 6: 0, 7: 0, 8: 0.5, 16: 3, 17: 4, 18: 9 }), text: '', points: [], grad: null },
  { f: f32(99), text: '', points: [], grad: null },
];
cmds[0].f[1] = 200; cmds[0].f[2] = 30; cmds[0].f[3] = 64; cmds[0].f[4] = 64; cmds[0].f[8] = 0.75;

const ops = cmdsToOps(cmds);
assert.strictEqual(ops.length, 8, 'unknown kind 99 must be dropped');
assert.strictEqual(ops[0].op, 'image');
assert.strictEqual(ops[2].blend, 'multiply');
assert.strictEqual(ops[3].italic, true);

const record = [];
const images = { logo: { width: 8, tag: 'logo-img' } };
renderCmds(mockCtx(record), cmds, images);
const flat = record.map((r) => r.join(':')).join('|');
assert.ok(flat.includes('drawImage:logo-img:200:30:64:64'), flat);
assert.ok(flat.includes('gco:multiply'), flat);
assert.ok(flat.includes('fillText:Ação €100:16:30'), flat);
assert.ok(flat.includes('font:italic 600 14px sans-serif'), flat);
assert.ok(flat.includes('createLinearGradient'), flat);
assert.ok(flat.includes('addColorStop:0:rgba(255,0,0,1)'), flat);
assert.ok(flat.includes('moveTo:0:0') && flat.includes('lineTo:10:10') && flat.includes('closePath'), flat);
assert.ok(flat.includes('shadowBlur:9'), flat);
assert.ok(flat.includes('clip') && flat.includes('rect:10:10:100:50'), flat);
// save/restore balance must be exact for every op (clipPop pairs clipPush).
const saves = record.filter((r) => r[0] === 'save').length;
const restores = record.filter((r) => r[0] === 'restore').length;
assert.strictEqual(saves, restores, 'save/restore imbalance: ' + saves + ' vs ' + restores);
console.log('HOST TEST OK (' + record.length + ' mock calls)');

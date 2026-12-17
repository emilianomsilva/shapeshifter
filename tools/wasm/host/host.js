// shapeshifter WASM browser demo host (ADR-010 Phase D): Canvas2D renderer.
// The translator (cmdsToOps/renderOps) is pure and Node-testable with a mock
// 2D context; browser-only glue (WASI shim, engine reads, input, rAF loop)
// runs only when `document` exists. v2 limits: uniform corner radius (ABI
// slot 32), radial gradients circular-approximated, per-corner radii/edge
// borders approximated, layer backdrop blur approximated by blurring layer
// content via ctx.filter (group opacity via globalAlpha), image tint is
// alpha-only.
'use strict';

const ABI = Object.freeze({ version: 2, cmdFloats: 36, eventFloats: 9, a11yFloats: 10 });
const DRAW_CMD_KIND = Object.freeze({ cmdRect: 0, cmdText: 1, cmdClipPush: 2, cmdClipPop: 3, cmdShadow: 4, cmdGradient: 5, cmdImage: 6, cmdPath: 7, cmdLayerPush: 8, cmdLayerPop: 9 });
const KEY_ACTION = Object.freeze({ kaNone: 0, kaBackspace: 1, kaDelete: 2, kaLeft: 3, kaRight: 4, kaUp: 5, kaDown: 6, kaHome: 7, kaEnd: 8, kaEnter: 9, kaTab: 10, kaEscape: 11, kaCopy: 12, kaCut: 13, kaPaste: 14, kaSelectAll: 15, kaUndo: 16, kaRedo: 17, kaInsert: 18, kaPageUp: 19, kaPageDown: 20 });
const GRADIENT_KIND = Object.freeze({ gkNone: 0, gkLinear: 1, gkRadial: 2 });

const BLEND_MODES = ['source-over', 'lighter', 'multiply'];

function cssColor(f, off) {
  if (!f || off + 3 >= f.length) return 'rgba(0,0,0,0)';
  const r = Math.round(f[off] * 255);
  const g = Math.round(f[off + 1] * 255);
  const b = Math.round(f[off + 2] * 255);
  const a = Math.round(f[off + 3] * 1000) / 1000;
  return 'rgba(' + r + ',' + g + ',' + b + ',' + a + ')';
}

function blendMode(f) {
  const idx = Math.round(f[10]);
  return BLEND_MODES[idx] || 'source-over';
}

// cmd: {f: number[36], text: string, points: number[], grad: object|null}
function cmdToOp(cmd) {
  const f = cmd.f;
  const kind = Math.round(f[0]);
  switch (kind) {
    case DRAW_CMD_KIND.cmdRect: return { op: 'rect', x: f[1], y: f[2], w: f[3], h: f[4], fill: cssColor(f, 5), radius: f[9], blend: blendMode(f), borderWidth: f[12], border: cssColor(f, 28) };
    case DRAW_CMD_KIND.cmdText: return { op: 'text', text: cmd.text || '', x: f[1], y: f[2], lineHeight: f[13] || f[11], fontSize: f[11], fontWeight: Math.round(f[14]), italic: f[26] > 0.5, monospace: f[27] > 0.5, color: cssColor(f, 5) };
    case DRAW_CMD_KIND.cmdClipPush: return { op: 'clipPush', x: f[1], y: f[2], w: f[3], h: f[4], radius: f[34] || 0 };
    case DRAW_CMD_KIND.cmdClipPop: return { op: 'clipPop' };
    case DRAW_CMD_KIND.cmdShadow: return { op: 'shadow', x: f[1], y: f[2], w: f[3], h: f[4], color: cssColor(f, 5), blur: f[18], offsetX: f[16], offsetY: f[17], spread: f[19], inset: f[21] > 0.5, radius: f[9] || 0 };
    case DRAW_CMD_KIND.cmdGradient: return { op: 'gradient', x: f[1], y: f[2], w: f[3], h: f[4], grad: cmd.grad, radius: f[32] || 0 };
    case DRAW_CMD_KIND.cmdImage: return { op: 'image', id: cmd.text || '', x: f[1], y: f[2], w: f[3], h: f[4], alpha: f[8], blend: blendMode(f), radius: f[32] || 0 };
    case DRAW_CMD_KIND.cmdPath: return { op: 'path', points: cmd.points || [], closed: f[20] > 0.5, fill: cssColor(f, 5), stroke: cssColor(f, 22), strokeWidth: f[15], blend: blendMode(f) };
    case DRAW_CMD_KIND.cmdLayerPush: return { op: 'layerPush', x: f[1], y: f[2], w: f[3], h: f[4], opacity: f[9], blur: f[18] };
    case DRAW_CMD_KIND.cmdLayerPop: return { op: 'layerPop' };
    default: return null;
  }
}

function cmdsToOps(cmds) {
  const ops = [];
  for (const cmd of cmds) {
    const op = cmdToOp(cmd);
    if (op) ops.push(op);
  }
  return ops;
}

function traceRect(ctx, op) {
  ctx.beginPath();
  if (op.radius > 0 && typeof ctx.roundRect === 'function') {
    ctx.roundRect(op.x, op.y, op.w, op.h, op.radius);
  } else {
    ctx.rect(op.x, op.y, op.w, op.h);
  }
}

function renderOps(ctx, ops, images) {
  const imgs = images || {};
  for (const op of ops) {
    switch (op.op) {
      case 'rect': {
        ctx.save();
        ctx.globalCompositeOperation = op.blend;
        traceRect(ctx, op);
        ctx.fillStyle = op.fill;
        ctx.fill();
        if (op.borderWidth > 0) {
          ctx.lineWidth = op.borderWidth;
          ctx.strokeStyle = op.border || op.fill;
          ctx.stroke();
        }
        ctx.restore();
        break;
      }
      case 'text': {
        if (!op.text) break;
        ctx.save();
        const family = op.monospace ? 'monospace' : 'sans-serif';
        ctx.font = (op.italic ? 'italic ' : '') + op.fontWeight + ' ' + op.fontSize + 'px ' + family;
        ctx.textBaseline = 'middle';
        ctx.fillStyle = op.color;
        ctx.fillText(op.text, op.x, op.y + op.lineHeight / 2);
        ctx.restore();
        break;
      }
      case 'clipPush':
        ctx.save();
        traceRect(ctx, op);
        ctx.clip();
        break;
      case 'clipPop':
        ctx.restore();
        break;
      case 'shadow': {
        ctx.save();
        const sp = op.spread || 0;
        ctx.shadowColor = op.color;
        ctx.shadowBlur = op.blur;
        ctx.shadowOffsetX = op.offsetX;
        ctx.shadowOffsetY = op.offsetY;
        ctx.fillStyle = 'rgba(0,0,0,0)';
        if (op.inset) {
          ctx.beginPath();
          ctx.rect(op.x, op.y, op.w, op.h);
          ctx.clip();
          ctx.shadowOffsetX = -op.offsetX;
          ctx.shadowOffsetY = -op.offsetY;
          ctx.beginPath();
          if (op.radius > 0 && typeof ctx.roundRect === 'function') {
            ctx.roundRect(op.x - sp, op.y - sp, op.w + 2 * sp, op.h + 2 * sp, op.radius + sp);
          } else {
            ctx.rect(op.x - sp, op.y - sp, op.w + 2 * sp, op.h + 2 * sp);
          }
          ctx.fill();
        } else {
          ctx.beginPath();
          if (op.radius > 0 && typeof ctx.roundRect === 'function') {
            ctx.roundRect(op.x - sp, op.y - sp, op.w + 2 * sp, op.h + 2 * sp, Math.max(0, op.radius + sp));
          } else {
            ctx.rect(op.x - sp, op.y - sp, op.w + 2 * sp, op.h + 2 * sp);
          }
          ctx.fill();
        }
        ctx.restore();
        break;
      }
      case 'gradient': {
        if (!op.grad || op.w <= 0 || op.h <= 0) break;
        const g = op.grad;
        const cx = op.x + op.w / 2;
        const cy = op.y + op.h / 2;
        let gradient;
        if (g.kind === GRADIENT_KIND.gkRadial) {
          const radius = 0.5 * Math.max(op.w, op.h);
          gradient = ctx.createRadialGradient(op.x + g.cx * op.w, op.y + g.cy * op.h, 0, op.x + g.cx * op.w, op.y + g.cy * op.h, radius);
        } else {
          const ang = g.angle * Math.PI / 180;
          const dirX = Math.sin(ang);
          const dirY = -Math.cos(ang);
          const span = Math.max(1, Math.abs(dirX) * op.w + Math.abs(dirY) * op.h);
          gradient = ctx.createLinearGradient(cx - dirX * span / 2, cy - dirY * span / 2, cx + dirX * span / 2, cy + dirY * span / 2);
        }
        for (const stop of g.stops) gradient.addColorStop(stop.offset, stop.color);
        ctx.save();
        ctx.fillStyle = gradient;
        traceRect(ctx, op);
        ctx.fill();
        ctx.restore();
        break;
      }
      case 'image': {
        const img = imgs[op.id];
        if (!img || img.width === 0) break;
        ctx.save();
        ctx.globalCompositeOperation = op.blend;
        ctx.globalAlpha = op.alpha;
        traceRect(ctx, op);
        ctx.clip();
        ctx.drawImage(img, op.x, op.y, op.w, op.h);
        ctx.restore();
        break;
      }
      case 'layerPush':
        ctx.save();
        if (op.opacity !== undefined && op.opacity < 1) ctx.globalAlpha = Math.max(0, Math.min(1, op.opacity));
        if (op.blur > 0 && 'filter' in ctx) ctx.filter = 'blur(' + op.blur + 'px)';
        break;
      case 'layerPop':
        ctx.restore();
        break;
      case 'path': {
        if (op.points.length < 2) break;
        ctx.save();
        ctx.globalCompositeOperation = op.blend;
        ctx.beginPath();
        ctx.moveTo(op.points[0], op.points[1]);
        for (let i = 2; i + 1 < op.points.length; i += 2) ctx.lineTo(op.points[i], op.points[i + 1]);
        if (op.closed) ctx.closePath();
        if (op.closed) {
          ctx.fillStyle = op.fill;
          ctx.fill();
        }
        if (op.strokeWidth > 0) {
          ctx.lineWidth = op.strokeWidth;
          ctx.lineCap = 'round';
          ctx.lineJoin = 'round';
          ctx.strokeStyle = op.stroke;
          ctx.stroke();
        }
        ctx.restore();
        break;
      }
      default:
        break;
    }
  }
}


// Marshal UTF-8 bytes into wasm memory and queue them via ss_text. The ABI
// takes an i32 pointer, NOT a Uint8Array (JS Number() coercion of a typed
// array joins its elements: [104,105] -> NaN -> 0). Returns ss_text rc.
function sendText(ex, bytes) {
  if (!bytes || bytes.length === 0) return 0;
  const ptr = ex.malloc(bytes.length);
  if (!ptr) return -1;
  new Uint8Array(ex.memory.buffer).set(bytes, ptr);
  const rc = ex.ss_text(ptr, bytes.length);
  ex.free(ptr);
  return rc;
}

function sendClipboard(ex, bytes) {
  if (!bytes || bytes.length === 0) return ex.ss_clipboard_set(0, 0);
  const ptr = ex.malloc(bytes.length);
  if (!ptr) return -1;
  new Uint8Array(ex.memory.buffer).set(bytes, ptr);
  const rc = ex.ss_clipboard_set(ptr, bytes.length);
  ex.free(ptr);
  return rc;
}

function renderCmds(ctx, cmds, images) {
  renderOps(ctx, cmdsToOps(cmds), images);
}

function readEngineString(ex, fn, idx) {
  const need = fn(idx, 0, 0);
  if (need <= 0) return '';
  const ptr = ex.malloc(need);
  if (!ptr) return '';
  fn(idx, ptr, need);
  const s = new TextDecoder().decode(new Uint8Array(ex.memory.buffer).slice(ptr, ptr + need));
  ex.free(ptr);
  return s;
}

function readEngineCmds(ex) {
  const count = ex.ss_drawcmd_count();
  if (count <= 0) return [];
  const buf = ex.malloc(ABI.cmdFloats * 4);
  if (!buf) return [];
  const out = [];
  for (let i = 0; i < count; i++) {
    if (ex.ss_drawcmd_at(i, buf, ABI.cmdFloats) !== ABI.cmdFloats) continue;
    const f = Array.from(new Float32Array(ex.memory.buffer, buf, ABI.cmdFloats));
    const kind = Math.round(f[0]);
    const cmd = { f, text: '', points: [], grad: null };
    if (kind === DRAW_CMD_KIND.cmdText || kind === DRAW_CMD_KIND.cmdImage) {
      cmd.text = readEngineString(ex, ex.ss_drawcmd_text, i);
    }
    if (kind === DRAW_CMD_KIND.cmdPath) {
      const need = ex.ss_drawcmd_path(i, 0, 0);
      if (need > 0) {
        const ptr = ex.malloc(need * 4);
        if (ptr) {
          const rc = ex.ss_drawcmd_path(i, ptr, need);
          if (rc > 0) {
            const n = Math.min(need, rc);
            cmd.points = Array.from(new Float32Array(ex.memory.buffer, ptr, n));
          }
          ex.free(ptr);
        }
      }
    }
    if (kind === DRAW_CMD_KIND.cmdGradient) {
      const need = ex.ss_drawcmd_grad(i, 0, 0);
      if (need >= 5) {
        const ptr = ex.malloc(need * 4);
        if (ptr) {
          const rc = ex.ss_drawcmd_grad(i, ptr, need);
          if (rc >= 5) {
            const n = Math.min(need, rc);
            const vals = Array.from(new Float32Array(ex.memory.buffer, ptr, n));
            const stops = [];
            const stopCount = Math.max(0, Math.round(vals[4]));
            for (let k = 0; k < stopCount; k++) {
              const s = 5 + k * 5;
              if (s + 4 >= vals.length) break;
              stops.push({ offset: vals[s], color: cssColor(vals, s + 1) });
            }
            cmd.grad = { kind: Math.round(vals[0]), angle: vals[1], cx: vals[2], cy: vals[3], stops };
          }
          ex.free(ptr);
        }
      }
    }
    out.push(cmd);
  }
  ex.free(buf);
  return out;
}

function readEngineEvents(ex) {
  const count = ex.ss_event_count();
  const out = [];
  if (count <= 0) return out;
  const buf = ex.malloc(ABI.eventFloats * 4);
  if (!buf) return out;
  for (let i = 0; i < count; i++) {
    if (ex.ss_event_at(i, buf, ABI.eventFloats) !== ABI.eventFloats) continue;
    const vals = Array.from(new Float32Array(ex.memory.buffer, buf, ABI.eventFloats));
    out.push({
      kind: Math.round(vals[0]),
      rowIndex: Math.round(vals[1]),
      px: vals[2],
      py: vals[3],
      deltaX: vals[4],
      deltaY: vals[5],
      scaleFactor: vals[6],
      pointerId: Math.round(vals[7]),
      pointerKind: Math.round(vals[8]),
      target: readEngineString(ex, ex.ss_event_target, i),
      payload: readEngineString(ex, ex.ss_event_payload, i),
    });
  }
  ex.free(buf);
  return out;
}

function readEngineA11y(ex) {
  const count = ex.ss_a11y_count();
  const out = [];
  if (count <= 0) return out;
  const buf = ex.malloc(ABI.a11yFloats * 4);
  if (!buf) return out;
  for (let i = 0; i < count; i++) {
    if (ex.ss_a11y_at(i, buf, ABI.a11yFloats) !== ABI.a11yFloats) continue;
    const vals = Array.from(new Float32Array(ex.memory.buffer, buf, ABI.a11yFloats));
    out.push({
      role: Math.round(vals[0]),
      focusable: vals[1] > 0.5,
      focused: vals[2] > 0.5,
      disabled: vals[3] > 0.5,
      expanded: vals[4] > 0.5,
      hidden: vals[5] > 0.5,
      rect: { x: vals[6], y: vals[7], w: vals[8], h: vals[9] },
      id: readEngineString(ex, ex.ss_a11y_id, i),
      parent: readEngineString(ex, ex.ss_a11y_parent, i),
      name: readEngineString(ex, ex.ss_a11y_name, i),
      value: readEngineString(ex, ex.ss_a11y_value, i),
      hint: readEngineString(ex, ex.ss_a11y_hint, i),
    });
  }
  ex.free(buf);
  return out;
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = { ABI, DRAW_CMD_KIND, KEY_ACTION, GRADIENT_KIND, BLEND_MODES, cssColor, cmdToOp, cmdsToOps, renderOps, renderCmds, sendText, sendClipboard, readEngineString, readEngineCmds, readEngineEvents, readEngineA11y };
}

// ---------------- Browser-only glue ----------------
if (typeof document !== 'undefined') {
  const LOGICAL_W = 1200;
  const LOGICAL_H = 800;

  function makeWasiShim(getExports) {
    return {
      fd_write(fd, iovs, iovsLen, nwritten) {
        const ex = getExports();
        const mem = new Uint8Array(ex.memory.buffer);
        const dv = new DataView(ex.memory.buffer);
        let total = 0;
        let text = '';
        for (let i = 0; i < iovsLen; i++) {
          const ptr = dv.getUint32(iovs + i * 8, true);
          const len = dv.getUint32(iovs + i * 8 + 4, true);
          text += new TextDecoder().decode(mem.slice(ptr, ptr + len));
          total += len;
        }
        dv.setUint32(nwritten, total, true);
        if (text) console.log(text.replace(/\n$/, ''));
        return 0;
      },
      fd_close() { return 0; },
      fd_seek(fd, offset, whence, newOffset) {
        new DataView(getExports().memory.buffer).setBigUint64(newOffset, 0n, true);
        return 0;
      },
      proc_exit(code) { throw new Error('wasm proc_exit(' + code + ')'); },
    };
  }

  async function loadImages(ex) {
    const images = {};
    const count = ex.ss_asset_count();
    const jobs = [];
    for (let i = 0; i < count; i++) {
      const id = readEngineString(ex, ex.ss_asset_id, i);
      const mime = readEngineString(ex, ex.ss_asset_mime, i);
      const b64 = readEngineString(ex, ex.ss_asset_b64, i);
      jobs.push(new Promise((resolve) => {
        const img = new Image();
        img.onload = () => { images[id] = img; resolve(); };
        img.onerror = () => resolve();
        img.src = 'data:' + mime + ';base64,' + b64;
      }));
    }
    await Promise.all(jobs);
    return images;
  }

  async function main() {
    const canvas = document.getElementById('screen');
    const status = document.getElementById('status');
    const ctx = canvas.getContext('2d');
    const dpr = window.devicePixelRatio || 1;
    canvas.width = LOGICAL_W * dpr;
    canvas.height = LOGICAL_H * dpr;
    let ex = null;
    const wasiShim = makeWasiShim(() => ex);
    const wasmBytes = await (await fetch('shapeshifter.wasm')).arrayBuffer();
    const { instance } = await WebAssembly.instantiate(wasmBytes, { wasi_snapshot_preview1: wasiShim });
    ex = instance.exports;
    if (ex._initialize) ex._initialize();
    if (ex.ss_abi_version() !== ABI.version) throw new Error('ABI version mismatch: expected ' + ABI.version + ', got ' + ex.ss_abi_version());
    const irBytes = new Uint8Array(await (await fetch('main.ssir.json')).arrayBuffer());
    const irPtr = ex.malloc(irBytes.length);
    new Uint8Array(ex.memory.buffer).set(irBytes, irPtr);
    const loadCode = ex.ss_load_ir(irPtr, irBytes.length);
    ex.free(irPtr);
    if (loadCode !== 0) throw new Error('ss_load_ir failed: ' + loadCode);
    ex.ss_resize(LOGICAL_W, LOGICAL_H);
    const images = await loadImages(ex);

    const toLogical = (e) => {
      const r = canvas.getBoundingClientRect();
      return [(e.clientX - r.left) * (LOGICAL_W / r.width), (e.clientY - r.top) * (LOGICAL_H / r.height)];
    };
    let pointerDown = false;
    canvas.addEventListener('pointerdown', (e) => { pointerDown = true; const [x, y] = toLogical(e); ex.ss_pointer(x, y, 1); });
    canvas.addEventListener('pointermove', (e) => { if (pointerDown) { const [x, y] = toLogical(e); ex.ss_pointer(x, y, 1); } });
    window.addEventListener('pointerup', (e) => { pointerDown = false; const [x, y] = toLogical(e); ex.ss_pointer(x, y, 0); });
    canvas.addEventListener('wheel', (e) => { e.preventDefault(); ex.ss_wheel(e.deltaY / 100); }, { passive: false });

    const keyCodes = {
      Backspace: KEY_ACTION.kaBackspace, Delete: KEY_ACTION.kaDelete,
      ArrowLeft: KEY_ACTION.kaLeft, ArrowRight: KEY_ACTION.kaRight,
      ArrowUp: KEY_ACTION.kaUp, ArrowDown: KEY_ACTION.kaDown,
      Home: KEY_ACTION.kaHome, End: KEY_ACTION.kaEnd,
      Enter: KEY_ACTION.kaEnter, Tab: KEY_ACTION.kaTab, Escape: KEY_ACTION.kaEscape,
      Insert: KEY_ACTION.kaInsert, PageUp: KEY_ACTION.kaPageUp, PageDown: KEY_ACTION.kaPageDown,
    };
    const ctrlCodes = {
      c: KEY_ACTION.kaCopy, x: KEY_ACTION.kaCut, v: KEY_ACTION.kaPaste,
      a: KEY_ACTION.kaSelectAll, z: KEY_ACTION.kaUndo, y: KEY_ACTION.kaRedo,
    };
    window.addEventListener('keydown', (e) => {
      if (e.ctrlKey || e.metaKey) {
        const code = ctrlCodes[e.key.toLowerCase()];
        if (code) { e.preventDefault(); ex.ss_key(code, e.shiftKey ? 1 : 0, 1); }
        return;
      }
      if (keyCodes[e.key] !== undefined) { e.preventDefault(); ex.ss_key(keyCodes[e.key], e.shiftKey ? 1 : 0, 0); }
      else if ([...e.key].length === 1) sendText(ex, new TextEncoder().encode(e.key));
    });
    window.addEventListener('paste', (e) => {
      const text = e.clipboardData && e.clipboardData.getData('text');
      if (text) {
        const bytes = new TextEncoder().encode(text);
        sendClipboard(ex, bytes);
        sendText(ex, bytes);
      }
    });

    let last = performance.now();
    let frames = 0;
    let fpsWindowStart = last;
    const frame = (now) => {
      const dtMs = Math.min(100, Math.max(0, now - last));
      last = now;
      const count = ex.ss_frame(dtMs);
      const frameEvents = readEngineEvents(ex);
      window.__ssLastEvents = frameEvents;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, LOGICAL_W, LOGICAL_H);
      ctx.fillStyle = '#1e2430';
      ctx.fillRect(0, 0, LOGICAL_W, LOGICAL_H);
      renderCmds(ctx, readEngineCmds(ex), images);
      frames += 1;
      if (now - fpsWindowStart >= 500) {
        const fps = Math.round((frames * 1000) / (now - fpsWindowStart));
        window.__ssFps = fps;
        status.textContent = 'cmds=' + count + ' fps=' + fps + ' ev=' + frameEvents.length + ' (click a text field and type; Tab/arrows navigate)';
        frames = 0;
        fpsWindowStart = now;
      }
      requestAnimationFrame(frame);
    };
    status.textContent = 'engine running';
    requestAnimationFrame(frame);
  }

  main().catch((e) => {
    console.error(e);
    const status = document.getElementById('status');
    if (status) status.textContent = 'error: ' + e.message;
  });
}

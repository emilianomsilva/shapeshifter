// Phase C harness (ADR-010): instantiate shapeshifter.wasm under Node WASI,
// load a real .ssir.json, step one deterministic frame, and verify the full
// DrawCmd-stream hash (floats + text + path/gradient aux + asset bytes)
// against the native pin in tests/test_wasm_api.nim.
// Usage: node test_wasm.js <shapeshifter.wasm> <fixture.ssir.json>
//          [expectedHash] [width] [height] [rows]
//   rows mode: ss_set_rows("covList", "Alpha\nBé\nGamma") before the frame
//   (coverage fixture wasm_coverage.ssir.json).
'use strict';
const fs = require('node:fs');
const { WASI } = require('node:wasi');

const FNV_OFFSET = 14695981039346656037n;
const FNV_PRIME = 1099511628211n;
const MASK64 = (1n << 64n) - 1n;

function mixWord(hash, word) {
  for (const shift of [0n, 8n, 16n, 24n]) {
    hash ^= (BigInt(word) >> shift) & 0xffn;
    hash = (hash * FNV_PRIME) & MASK64;
  }
  return hash;
}

async function main() {
  const wasmPath = process.argv[2];
  const fixturePath = process.argv[3];
  const expectedHash = process.argv[4] || '12009685118247748963';
  const winW = Number(process.argv[5] || 1200);
  const winH = Number(process.argv[6] || 800);
  const rowsMode = process.argv[7] === 'rows';
  if (!wasmPath || !fixturePath) throw new Error('usage: node test_wasm.js <wasm> <ssir> [hash] [w] [h] [rows]');
  const wasi = new WASI({ version: 'preview1', args: [], env: {} });
  const { instance } = await WebAssembly.instantiate(fs.readFileSync(wasmPath), {
    wasi_snapshot_preview1: wasi.wasiImport,
  });
  const ex = instance.exports;
  if (ex._initialize) ex._initialize();
  const memU8 = () => new Uint8Array(ex.memory.buffer);
  const memF32 = (ptr, n) => new Float32Array(ex.memory.buffer, ptr, n);

  function writeBytes(bytes) {
    const ptr = ex.malloc(bytes.length);
    memU8().set(bytes, ptr);
    return ptr;
  }
  function readString(need, fill) {
    if (need <= 0) return '';
    const ptr = ex.malloc(need);
    fill(ptr, need);
    const s = new TextDecoder().decode(memU8().slice(ptr, ptr + need));
    ex.free(ptr);
    return s;
  }
  function readFloats(need, fill) {
    if (need <= 0) return [];
    const ptr = ex.malloc(need * 4);
    fill(ptr, need);
    const vals = Array.from(memF32(ptr, need));
    ex.free(ptr);
    return vals;
  }

  if (ex.ss_abi_version() !== 2) throw new Error('ABI version mismatch: expected 2, got ' + ex.ss_abi_version());
  const irBytes = fs.readFileSync(fixturePath);
  const irPtr = writeBytes(irBytes);
  const loadCode = ex.ss_load_ir(irPtr, irBytes.length);
  ex.free(irPtr);
  if (loadCode !== 0) throw new Error('ss_load_ir failed: ' + loadCode);
  ex.ss_resize(winW, winH);
  if (rowsMode) {
    const idBytes = new TextEncoder().encode('covList');
    const dataBytes = new TextEncoder().encode('Alpha\nBé\nGamma');
    const idPtr = writeBytes(idBytes);
    const dataPtr = writeBytes(dataBytes);
    const rowsRc = ex.ss_set_rows(idPtr, idBytes.length, dataPtr, dataBytes.length);
    ex.free(idPtr);
    ex.free(dataPtr);
    if (rowsRc !== 3) throw new Error('ss_set_rows returned ' + rowsRc);
  }
  const count = ex.ss_frame(16.0);
  if (!(count > 0)) throw new Error('ss_frame returned ' + count);
  if (ex.ss_drawcmd_count() !== count) throw new Error('cmd count mismatch');
  if (ex.ss_drawcmd_at(count, 0, 0) !== -3) throw new Error('oob cmd must return -3');
  console.log('assets:', ex.ss_asset_count(), 'cmds:', count, 'events:', ex.ss_event_count());

  let hash = FNV_OFFSET;
  const dv = new DataView(new ArrayBuffer(4));
  const mixFloats = (vals) => {
    for (const f of vals) {
      dv.setFloat32(0, f, true);
      hash = mixWord(hash, dv.getUint32(0, true));
    }
  };
  const mixBytes = (bytes) => {
    for (const b of bytes) hash = mixWord(hash, b);
  };
  const bufPtr = ex.malloc(36 * 4);
  for (let i = 0; i < count; i++) {
    if (ex.ss_drawcmd_at(i, bufPtr, 36) !== 36) throw new Error('bad stride at ' + i);
    const floats = Array.from(memF32(bufPtr, 36));
    mixFloats(floats);
    const kind = Math.round(floats[0]);
    const need = ex.ss_drawcmd_text(i, 0, 0);
    if (need > 0) {
      const text = readString(need, (ptr, cap) => ex.ss_drawcmd_text(i, ptr, cap));
      mixBytes(new TextEncoder().encode(text));
    }
    if (kind === 7) mixFloats(readFloats(ex.ss_drawcmd_path(i, 0, 0), (ptr, cap) => ex.ss_drawcmd_path(i, ptr, cap)));
    if (kind === 5) mixFloats(readFloats(ex.ss_drawcmd_grad(i, 0, 0), (ptr, cap) => ex.ss_drawcmd_grad(i, ptr, cap)));
  }
  ex.free(bufPtr);
  hash = mixWord(hash, ex.ss_asset_count());
  for (let a = 0; a < ex.ss_asset_count(); a++) {
    for (const fn of [ex.ss_asset_id, ex.ss_asset_mime, ex.ss_asset_b64]) {
      const s = readString(fn(a, 0, 0), (ptr, cap) => fn(a, ptr, cap));
      mixBytes(new TextEncoder().encode(s));
    }
  }
  console.log('SS_HASH=' + hash.toString());
  if (hash.toString() !== expectedHash) {
    throw new Error('SS_HASH mismatch: got ' + hash.toString() + ' want ' + expectedHash);
  }
  console.log('WASM ENGINE OK');
}

main().catch((e) => { console.error(e); process.exit(1); });

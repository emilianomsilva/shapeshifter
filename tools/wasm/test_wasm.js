// Phase C harness (ADR-010): instantiate shapeshifter.wasm under Node WASI,
// load a real .ssir.json, step one deterministic frame, and verify the
// DrawCmd stream hash matches the native pin in tests/test_wasm_api.nim.
// Usage: node test_wasm.js <shapeshifter.wasm> <fixture.ssir.json>
'use strict';
const fs = require('node:fs');
const { WASI } = require('node:wasi');

const EXPECTED_HASH = '4022278378363615973';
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
  if (!wasmPath || !fixturePath) throw new Error('usage: node test_wasm.js <wasm> <ssir>');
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

  if (ex.ss_abi_version() !== 1) throw new Error('ABI version mismatch');
  const irBytes = fs.readFileSync(fixturePath);
  const irPtr = writeBytes(irBytes);
  const loadCode = ex.ss_load_ir(irPtr, irBytes.length);
  ex.free(irPtr);
  if (loadCode !== 0) throw new Error('ss_load_ir failed: ' + loadCode);
  ex.ss_resize(1200.0, 800.0);
  const count = ex.ss_frame(16.0);
  if (!(count > 0)) throw new Error('ss_frame returned ' + count);
  if (ex.ss_drawcmd_count() !== count) throw new Error('cmd count mismatch');
  if (ex.ss_drawcmd_at(count, 0, 0) !== -3) throw new Error('oob cmd must return -3');
  console.log('assets:', ex.ss_asset_count(), 'cmds:', count);

  let hash = FNV_OFFSET;
  const dv = new DataView(new ArrayBuffer(4));
  const bufPtr = ex.malloc(28 * 4);
  for (let i = 0; i < count; i++) {
    if (ex.ss_drawcmd_at(i, bufPtr, 28) !== 28) throw new Error('bad stride at ' + i);
    const floats = Array.from(memF32(bufPtr, 28));
    for (const f of floats) {
      dv.setFloat32(0, f, true);
      hash = mixWord(hash, dv.getUint32(0, true));
    }
    const need = ex.ss_drawcmd_text(i, 0, 0);
    if (need > 0) {
      const text = readString(need, (ptr, cap) => ex.ss_drawcmd_text(i, ptr, cap));
      for (const b of new TextEncoder().encode(text)) hash = mixWord(hash, b);
    }
  }
  ex.free(bufPtr);
  console.log('SS_HASH=' + hash.toString());
  if (hash.toString() !== EXPECTED_HASH) {
    throw new Error('SS_HASH mismatch: got ' + hash.toString() + ' want ' + EXPECTED_HASH);
  }
  console.log('WASM ENGINE OK');
}

main().catch((e) => { console.error(e); process.exit(1); });

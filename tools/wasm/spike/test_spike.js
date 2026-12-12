// Phase B spike harness (ADR-010): instantiate the spike module under Node
// WASI and check every exported function. Usage: node test_spike.js <file.wasm>
'use strict';
const fs = require('node:fs');
const { WASI } = require('node:wasi');

async function main() {
  const path = process.argv[2];
  if (!path) throw new Error('usage: node test_spike.js <spike.wasm>');
  const bytes = fs.readFileSync(path);
  const wasi = new WASI({ version: 'preview1', args: [], env: {} });
  const { instance } = await WebAssembly.instantiate(bytes, {
    wasi_snapshot_preview1: wasi.wasiImport,
  });
  console.log('exports:', Object.keys(instance.exports).sort().join(','));
  if (instance.exports._initialize) instance.exports._initialize();
  const add = instance.exports.ssAdd(2, 3);
  const scaled = instance.exports.ssFscale(4.0);
  const sinSum = instance.exports.ssSinSum(0.0);
  console.log('ssAdd(2,3)=', add, 'ssFscale(4.0)=', scaled, 'ssSinSum(0)=', sinSum);
  if (add !== 5) throw new Error('ssAdd wrong: ' + add);
  if (Math.abs(scaled - 6.0) > 1e-6) throw new Error('ssFscale wrong: ' + scaled);
  if (Math.abs(sinSum) > 1e-6) throw new Error('ssSinSum wrong: ' + sinSum);
  console.log('SPIKE OK');
}

main().catch((e) => { console.error(e); process.exit(1); });

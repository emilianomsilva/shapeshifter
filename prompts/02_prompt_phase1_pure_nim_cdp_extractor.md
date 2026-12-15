# Prompt 02 - Phase 1: 100% Pure-Nim Chrome/Chromium CDP Extractor (Zero Node, Zero Python)

Copy and paste everything inside the block below into your AI coding agent:

```text
Read AGENTS.md, PROGRESS.md, docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md, spec/ir_schema_v1.json, spec/css_supported_subset.md, and templates/cdp_extractor_skeleton.nim completely before writing any code.

Task (Phase 1 - 100% Pure-Nim Chrome/Chromium CDP Extractor):
Build the complete build-time HTML/CSS layout extractor inside `tools/extractor/` using ONLY Nim 2.x standard library (ZERO Node.js, ZERO Python, ZERO Playwright, ZERO external Nimble packages, and ZERO import of deprecated `std/sha1`):

1. `tools/extractor/browser_detect.nim`:
   - Auto-detect Chrome, Chromium, Brave, or Edge across Linux, Windows, and macOS, honoring `--browser=<path>` and `SHAPESHIFTER_BROWSER`.
   - Emit a clear plain-English `IOError` if no browser binary is found.
2. `tools/extractor/sha1_pure.nim`:
   - Pure-Nim FIPS 180-4 SHA-1 (`sha1Digest`) and `computeWebSocketAccept` matching RFC 6455 Section 4.2.2 (see `templates/cdp_extractor_skeleton.nim`).
   - Add unit test asserting `computeWebSocketAccept("dGhlIHNhbXBsZSBub25jZQ==") == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="`.
3. `tools/extractor/ws_client.nim`:
   - Minimal, strict RFC 6455 client-only WebSocket over `std/net` + `std/base64` + `std/sysrand` + `sha1_pure`.
   - Restrict connections to loopback `127.0.0.1` / `localhost`.
   - Support client frame masking, 7-bit / 16-bit / 64-bit payload lengths, fragmented server frames (`FIN=0`, continuation `0x0`), automatic Pong replies to Ping (`0x9`), and clean Close (`0x8`) handling.
   - Add headless unit tests in `tests/test_ws_client.nim` testing frame encode/decode round-trips across 0B, 125B, 126B, 1KB, and 70KB (>64KB) payloads, fragmented frames, and Ping/Pong.
4. `tools/extractor/anchor_infer.nim`:
   - Exact 2-resolution linear anchor inference `(ax, ay, aw, ah)` with `0.002` tolerance snapping to `[0.0, 0.25, 0.333333, 0.5, 0.666667, 0.75, 1.0]`.
   - Add unit tests matching every inference case in `spec/conformance/test_anchor_solver_v1.json`.
5. `tools/extractor/cdp_session.nim` & `tools/extractor/extractor_main.nim`:
   - Launch Chrome/Chromium with `--headless=new --remote-debugging-port=0 --user-data-dir=<tempDir> --no-first-run --no-default-browser-check --disable-gpu --disable-extensions --allow-file-access-from-files` (plus `--no-sandbox` when `SHAPESHIFTER_CHROME_NO_SANDBOX=1`).
   - Discover the OS-assigned port from `<tempDir>/DevToolsActivePort` (or explicit `--port=<N>`), then poll `http://127.0.0.1:<port>/json/list` for `type == "page"`.
   - Guarantee child process termination and temporary profile removal inside `defer:`.
   - Wait for `document.readyState === "complete"` and `document.fonts.ready`; inject `* { transition: none !important; animation: none !important; }`.
   - Sample R1 (default `1000x700`): extract screen metadata, paint-ordered nodes (`data-panel`, `data-id`, `data-input`, `data-viewport`, plus the v2 kinds `data-textarea`, `data-rich`, `data-table`, `data-checkbox`, `data-radio`, `data-select`, `data-slider`, `data-scene2d`/`data-scene3d`), `parentClipId`, `baseRect`, text/placeholder (container panels emit `text: ""`), i18n keys, `overflowPolicy`, `--ss-*` custom tokens, `styleNormal`, and forced `:hover`, `["hover","active"]` (non-textInput), `["focus","focus-visible"]` styles via `CSS.forcePseudoState` (always clearing back to `[]`). Extract `letterSpacing`/`monospace`/outline fields, `readOnly`, all `box-shadow` layers, `a11yRole` full label set, and a11y hint/value fields per docs/04.
   - Sample R2 (default `1200x800`): compute anchors via `anchor_infer.nim` and write formatted `*.ssir.json`.
6. `tools/extractor/ir_validator.nim` (+ strict/widgets validators):
   - Enforce ALL validation rules in `docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md` Section 6 with clear plain-English error messages and unit tests for both valid and malformed IRs, including strict unknown-key/version checks and structured scene/theme validation.

Verification Gate:
- Every `.nim` file strictly under 350 LOC; 0 warnings, 0 errors under `nim.cfg` (NEVER pass `--hints:off`).
- Run `nimble audit`, `nim c -r tests/test_ws_client.nim`, and `nim c -r tests/test_extractor_cdp.nim` (extracting `ui/main.html` -> `build/main.ssir.json`, validating it, and asserting distinct `:hover`/`:active`/`:focus` styles and expected anchors).
- Confirm no zombie Chrome processes or leftover temp profile dirs remain.
- Update `PROGRESS.md` (< 80 lines) and summarize in plain English.
```

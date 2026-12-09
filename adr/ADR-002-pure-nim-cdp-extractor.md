# ADR-002: 100% Pure-Nim Chrome/Chromium CDP Extractor (Zero Node.js, Zero Python)

- **Status**: Accepted
- **Date**: 2026-12-09
- **Deciders**: shapeshifter architecture baseline

## Context

Build-time HTML/CSS extraction requires driving headless Chrome/Chromium via Chrome DevTools Protocol (CDP). The conventional shortcut is a Node.js or Python script using Playwright or Puppeteer. However, pulling Node.js/npm or Python/pip into a native Nim toolchain introduces:
- Multi-runtime install friction for non-programmer operators (`node`, `npm`, `npx playwright install`, `venv`).
- Hundreds of megabytes of duplicate headless browser downloads when the user already has Chrome, Chromium, Brave, or Microsoft Edge installed.
- Fragile dependency trees (`node_modules`, lockfile churn) that break long-term LLM maintenance.

## Decision

The build-time HTML/CSS extractor (`tools/extractor/`) MUST be implemented in **100% pure Nim 2.x** using **only the Nim standard library** (zero Python, zero Node.js, zero Playwright, zero Puppeteer, zero third-party Nimble packages):

1. Locate a locally installed Chromium-family browser (`chromium`, `google-chrome`, `brave-browser`, `msedge`) on Linux, Windows, and macOS, honoring `--browser=<path>` and `SHAPESHIFTER_BROWSER`.
2. Launch it with `--headless=new --remote-debugging-port=0 --user-data-dir=<tempDir>` and discover the OS-assigned loopback port from `<tempDir>/DevToolsActivePort` (preventing port collisions in parallel builds/CI).
3. Terminate the child browser process and delete `<tempDir>` inside `defer:` on every exit path.
4. Connect to `ws://127.0.0.1:<port>/devtools/page/...` using a minimal, strict pure-Nim RFC 6455 client (`tools/extractor/ws_client.nim`) over `std/net` + `std/base64` + a ~60-line pure-Nim FIPS 180-4 SHA-1 helper (`tools/extractor/sha1_pure.nim`, avoiding deprecated `std/sha1` so `--warningAsError:Deprecated:on` remains intact).
5. Speak JSON-RPC 2.0 CDP (`Page`, `DOM`, `CSS.forcePseudoState`, `Emulation.setDeviceMetricsOverride`, `Runtime.evaluate`) directly, infer 2-resolution anchors, validate against `spec/ir_schema_v1.json`, and emit `*.ssir.json`.

## Consequences

- **Positive**:
  - Single-language toolchain: installing Nim + any Chromium-family browser is sufficient to extract, test, and build.
  - `shapeshifter` CLI ships as one fast native executable (`build/bin/shapeshifter`).
  - Zero npm/pip/nimble dependency rot over multi-year maintenance.
- **Trade-offs**:
  - Initial Phase 1 implementation requires ~600-800 LOC of pure Nim across `browser_detect`, `sha1_pure`, `ws_client`, `cdp_session`, `anchor_infer`, `ir_validator`, and `extractor_main` (split cleanly under 350 LOC per file).
  - Extractor must handle Chrome readiness (`document.readyState === "complete"` and `document.fonts.ready`) and two animation frames explicitly.

## Verification Rule

`tools/audit/audit.nim` fails the build if any `package.json`, `*.mjs`, `*.cjs`, `*.py`, or `requirements.txt` file exists in the repository, or if `shapeshifter.nimble` adds third-party packages for MVP.

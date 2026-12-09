# ADR-001: Build-Time Baked Layout with Zero Runtime WebView

- **Status**: Accepted
- **Date**: 2026-12-09
- **Deciders**: shapeshifter architecture baseline

## Context

Desktop applications built with HTML/CSS/JS ergonomics typically pay one of three heavy taxes:
1. **Electron / CEF**: 60-150+ MB installer, 80-280 MB idle RAM, multi-process browser overhead.
2. **OS WebView wrappers (Tauri, Wails, Neutralino, nim-webview)**: smaller binaries (1-15 MB), but still spin up OS WebView2 / WebKitGTK / WKWebView at runtime (40-150 MB idle RAM, 150-800 ms cold startup, OS runtime mismatches across Linux/Windows/macOS).
3. **Writing a full W3C HTML/CSS/JS engine from scratch**: 30k-35M LOC, years of maintenance, and constant divergence from browser rendering.

Meanwhile, AI coding agents generate clean HTML/CSS layouts (CSS Grid, Flexbox, variables) on the first try, and real desktop utilities only need a bounded set of interactive UI primitives plus high-FPS dynamic viewports.

## Decision

`shapeshifter` separates **layout computation (build time)** from **UI execution (runtime)**:

1. At **build time**, a headless Chromium-family browser evaluates `ui/*.html` at two reference viewports (`1000x700` and `1200x800`), extracts exact bounding boxes, computed styles across normal/`:hover`/`:active`/`:focus` states, and linear resize anchor coefficients `(ax, ay, aw, ah)`, writing `*.ssir.json`.
2. At **runtime**, the compiled native binary embeds `*.ssir.json` and renders directly via a pure native 2D engine (`DrawCmd` -> GPU SDF shaders + glyph atlas).
3. **Zero browser runtime**: No Chromium, WebView2, WebKitGTK, WKWebView, CEF, QuickJS, or HTML/CSS cascade parser may ever be linked into or spawned by the runtime binary.
4. Dynamic high-volume regions (lists of 10,000+ rows, file trees, 2D canvases) are represented by baked `data-viewport` bounding boxes whose interior is drawn natively in real time (`VirtualList`).

## Consequences

- **Positive**:
  - Release binaries stay in the **0.8-2.0 MB** range (MVP) and **< 5 MB** even at full Phase 12 parity.
  - Idle RAM drops to **10-20 MB**, cold start **< 40 ms**, idle CPU **< 0.5%**.
  - End users need zero browser runtime installed.
  - Humans and LLMs design screens in standard HTML/CSS and preview them directly in Chrome.
- **Trade-offs**:
  - MVP layouts assume continuous linear scaling between reference viewports (non-linear `@media` breakpoints wait until Phase 10 hybrid runtime Flexbox/Grid).
  - Build machines require a Chromium-family browser (Chrome, Chromium, Brave, or Edge).

## Verification Rule

`tools/audit/audit.nim` and release binary inspection MUST verify zero WebView, CEF, QuickJS, or browser subprocess references inside `src/contracts/`, `src/core/`, `src/backends/`, and `src/app/`.

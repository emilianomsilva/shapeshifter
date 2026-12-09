# 11 - Testing Strategy & Universal Conformance Suite

Automated tests are the deterministic feedback loop that keeps AI-maintained code accurate across sessions and certifies exact parity across future language targets (`-nim`, `-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c`).

---

## 1. The 5-Layer Verification Pyramid

| Layer | Location / Command | Headless (No GPU)? | Speed Target | Purpose |
|---|---|---|---|---|
| **1. Static Audit** | `tools/audit/audit.nim` (`nimble audit`) | YES | < 0.5 s | Enforces Ship-of-Theseus import boundaries, zero Node/Python, file LOC limits, no bare `except:`, exhaustive core enum `case`, no `--hints:off`. |
| **2. Universal Conformance Suite** | `spec/conformance/*_v1.json` + `tests/test_conformance.nim` (`nimble conformance`) | YES | < 1.0 s | Proves exact mathematical and behavioral parity across `-nim` and every future clean-room target. |
| **3. Core & Extractor Unit Tests** | `tests/test_*.nim` (`nimble test`) | YES | < 1.0 s | Tests edge cases in `contracts`, `sha1_pure` (RFC 6455 vector), `ws_client` (0B..70KB framing + fragmentation + Ping/Pong), `anchor_infer`, `ir_validator`, `ir_loader`, `text_utf8`, `virtual_list`, `draw_builder`. |
| **4. Live Extractor Integration Test** | `tests/test_extractor_cdp.nim` (`nimble extract`) | YES (headless Chrome) | 2-5 s | Runs `shapeshifter extract ui/main.html` against real Chrome/Chromium and verifies valid IR schema, inferred anchors, `parentClipId`, and distinct `:hover`/`:active`/`:focus` styles. |
| **5. Visual / Interactive Smoke Test** | `nimble dev` & `nimble release` | Requires desktop GPU | Manual / Phase 7 `render_software` | Verifies SDF rounded borders, HiDPI scaling, live OS IME accents (`ação`), clipboard (`Ctrl+C`/`V`), 10k-row scroll smoothness, idle CPU < 0.5%, and binary < 2.0 MB. |

---

## 2. Deterministic Headless Mocks (`tests/mocks/mock_backends.nim`)

To verify text selection, horizontal scroll, click-to-caret, ellipsis truncation, `shrinkToFit`, clipboard, and `DrawCmd` generation with zero SDL2/OpenGL dependencies, every target language MUST implement these exact two mocks for conformance execution:

### 2.1 Conformance `TextMeasurer` (Exact Formula)
Every Unicode code point (rune) — regardless of UTF-8 byte length (`'a'`, `'ç'`, `'ã'`, `'€'`, `'日'`) and regardless of `fontWeight` — has exact logical advance width:

$$\text{width}(\text{text}, \text{fontSize}, \text{fontWeight}) = \text{float32}(\text{runeLen}(\text{text})) \times (\text{fontSize} \times 0.5)$$

At `fontSize = 16.0'f32`, every Unicode rune is exactly `8.0'f32` logical pixels wide.

### 2.2 Conformance `ClipboardOps`
Backed by an in-memory `var clipText: string = ""` string captured by closure (`getText` returns `clipText`, `setText` assigns `clipText`).

---

## 3. The 5 Golden Conformance Suites (`spec/conformance/`)

Every suite is generated deterministically from the normative mathematical model and validated against the formal JSON Schemas in `spec/`:

| File | Coverage |
|---|---|
| [test_anchor_solver_v1.json](../spec/conformance/test_anchor_solver_v1.json) | 7 anchor inference cases across `R1=1000x700` & `R2=1200x800` (pinned-left, pinned-right, centered with sub-pixel noise snapping at `0.002` tolerance, full stretch, 50/50 split, thirds, custom non-snapped ratio) + 17 runtime resize evaluation cases including `minWindowW`/`minWindowH` and per-node `minW`/`minH` clamping. |
| [test_interaction_v1.json](../spec/conformance/test_interaction_v1.json) | 14 sequential pointer steps testing panel transparency, disabled & hidden skipping, `parentClipId` outside/inside clipping, reverse Z-order overlap (modal beats background), `evMouseEnter`/`evMouseLeave`, valid click, drag-outside cancelled click, `evFocus`/`evBlur`, and `resolveStyle` priority (`active > hover > normal`, `focus > hover > normal`). |
| [test_utf8_text_editing_v1.json](../spec/conformance/test_utf8_text_editing_v1.json) | 20 sequential editing steps over multi-byte UTF-8 (`"ação"`, `"€100"`, `"日本語"`, `"über"`, `"coração"`): typing, single-rune Backspace/Delete without byte corruption, Left/Right/Home/End, Shift+Arrows selection, `Ctrl+C`/`Ctrl+X`/`Ctrl+A`/`Ctrl+V` (including `\r\n` and `\n` paste sanitization), replacing selection by typing, `Enter` -> `evSubmit` + 7 click-to-caret midpoint cases (including horizontal scroll offset). |
| [test_i18n_v1.json](../spec/conformance/test_i18n_v1.json) | 8 lookup/interpolation cases (exact active -> base lang `pt` -> fallback `en-US` -> HTML fallback -> raw key, `{{escaped}}` braces, single-pass non-double-substitution, missing param preservation) + 10 pluralization cases (`en-US` & `pt-BR` across `0, 1, -1, 2, 42`) + 6 overflow cases (`ellipsis`, too-narrow `ellipsis`, `clip`, `shrinkToFit` succeeding above `minFontSize`, `shrinkToFit` clamping at `minFontSize` then ellipsizing UTF-8 `"Configurações do Sistema"`). |
| [test_virtual_list_and_draw_v1.json](../spec/conformance/test_virtual_list_and_draw_v1.json) | 8 `VirtualList` geometry/scroll cases (empty, short no-scrollbar, exact fit, 1000-row top/scrolled/partial-row/clamped wheel, scrollbar thumb rect) + a full end-to-end `ScreenIR` -> `DrawFrame` scenario (valid against `ir_schema_v1.json` and `draw_cmd_schema_v1.json`) verifying exact painter's-order commands for a hovered button, a focused UTF-8 text input with selection + caret + clip, and a scrollable viewport with hovered/selected rows + scrollbar thumb. |

---

## 4. Floating-Point Comparison Policy

In `tests/test_conformance.nim` (and every future target's conformance runner), compare all `float32` coordinates, dimensions, font sizes, and anchor coefficients with tolerance:

```nim
abs(actual - expected) <= 0.01'f32
```

Exact equality (`==`) is required for integers (`int32`, `uint8` color channels), booleans, enum tags, event sequences, strings, and command list lengths.

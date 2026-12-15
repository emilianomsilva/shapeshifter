# 04 - 100% Pure-Nim Chrome/Chromium CDP Extractor Specification

`tools/extractor/` replaces Node.js, Python, Playwright, and Puppeteer completely with a **100% pure-Nim 2.x** build-time layout baker using **only the Nim standard library** (`std/[os, osproc, net, httpclient, json, base64, bitops, math, strutils, strformat, sysrand, times]`). It launches the user's locally installed Chrome, Chromium, Brave, or Microsoft Edge in headless mode and controls it directly over **Chrome DevTools Protocol (CDP)**.

Reference compiling starter code: [templates/cdp_extractor_skeleton.nim](../templates/cdp_extractor_skeleton.nim).

---

## 1. End-to-End Extraction Pipeline

```text
Input: ui/main.html
  Options: -o <out.ssir.json> [--theme-out=<file>] [--browser=<path>] [--w1=1000 --h1=700 --w2=1200 --h2=800] [--port=0] [--timeout=<ms>]
  |
  +-> 1. browser_detect.nim
  |      Locate Chrome / Chromium / Brave / Edge on Linux, Windows, or macOS.
  |
  +-> 2. Launch subprocess (guaranteed cleanup in `defer:`)
  |      --headless=new --remote-debugging-port=0 --user-data-dir=<tempDir>
  |      --no-first-run --no-default-browser-check --disable-gpu
  |      --disable-extensions --allow-file-access-from-files
  |      [--no-sandbox if SHAPESHIFTER_CHROME_NO_SANDBOX=1]
  |      file://<absHtmlPath>
  |
  +-> 3. Discover active loopback port & page WebSocket URL
  |      Read `<tempDir>/DevToolsActivePort` (when port=0), then poll
  |      GET http://127.0.0.1:<port>/json/list (timeout 8000 ms) for first
  |      entry where `type == "page"` and read `webSocketDebuggerUrl`.
  |
  +-> 4. ws_client.nim + sha1_pure.nim
  |      Open synchronous TCP socket to 127.0.0.1:<port>, execute RFC 6455
  |      HTTP/1.1 Upgrade handshake validated via pure-Nim FIPS 180-4 SHA-1.
  |
  +-> 5. cdp_session.nim (Initialize & Stabilize Page)
  |      Enable `Page`, `DOM`, `CSS`, `Runtime`.
  |      Await `document.readyState === "complete"` AND `document.fonts.ready`.
  |      Inject `<style id="__ss_freeze">* { transition: none !important; animation: none !important; }</style>`.
  |
  +-> 6. Sample Viewport R1 (default 1000x700)
  |      `Emulation.setDeviceMetricsOverride(w1, h1, deviceScaleFactor=1, mobile=false)`.
  |      Wait 2 `requestAnimationFrame` ticks for layout settle.
  |      Discover all tagged elements matching the v2 selector set:
  |      `data-panel`, `data-id`, `data-input`, `data-viewport`, `data-scene2d`,
  |      `data-scene3d`, `data-textarea`, `data-rich`, `data-table`,
  |      `data-checkbox`, `data-radio`, `data-select`, `data-slider`.
  |      Assign temporary `data-ss-idx="0".."N-1"` in stable z-order/DOM order.
  |      Reject duplicate IDs or multi-tag elements immediately; skip
  |      `display:none` interactive nodes with a warning.
  |      Capture screen metadata, `parentClipId`, `baseRect` (R1), text/placeholder,
  |      i18n keys, overflow policy, viewport `--ss-*` tokens, links/readOnly,
  |      table/form/rich/textarea/widgetHint/scene payloads, ARIA/a11y fields,
  |      themeTokens/lightThemeTokens, and `styleNormal` (incl. radii, edge
  |      borders, shadow(s), gradient, transform, letterSpacing, monospace,
  |      outline fields).
  |      For interactive nodes (`button`, `textInput`, `textArea`, `checkbox`,
  |      `radio`, `select`, `slider`), force `:hover`, `["hover","active"]`
  |      (non-textInput), and `["focus","focus-visible"]` via
  |      `CSS.forcePseudoState`, read computed styles, then clear to `[]`.
  |
  +-> 7. Sample Viewport R2 (default 1200x800)
  |      `Emulation.setDeviceMetricsOverride(w2, h2, deviceScaleFactor=1, mobile=false)`.
  |      Wait 2 `requestAnimationFrame` ticks.
  |      Capture `Rect_R2` for the exact same `[data-ss-idx]` indices.
  |
  +-> 8. anchor_infer.nim
  |      Compute linear anchor coefficients `(ax, ay, aw, ah)` + snap clean fractions.
  |
  +-> 9. ir_validator.nim + ir_validator_strict*.nim + ir_validator_widgets.nim
  |      Validate schema rules, strict unknown-key/version checks, scene/theme
  |      payloads, and semantic invariants for IR v1/v2 JSON.
  |
  +-> 10. Write formatted `*.ssir.json` (UTF-8, 2-space indent) and exit 0.
```

---

## 2. Cross-Platform Browser Discovery (`tools/extractor/browser_detect.nim`)

Discovery precedence (first existing file wins):
1. Explicit CLI flag `--browser=<path>` (if passed and missing, fail immediately with a plain-English error — do NOT fall through silently).
2. Environment variable `SHAPESHIFTER_BROWSER`.
3. **Linux**: `findExe` for `chromium`, `chromium-browser`, `google-chrome`, `google-chrome-stable`, `brave-browser`, `microsoft-edge`; then `/usr/bin/chromium`, `/usr/bin/google-chrome`, `/snap/bin/chromium`.
4. **Windows**:
   - `C:\Program Files\Google\Chrome\Application\chrome.exe`
   - `C:\Program Files (x86)\Google\Chrome\Application\chrome.exe`
   - `%LOCALAPPDATA%\Google\Chrome\Application\chrome.exe`
   - `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe`
   - `C:\Program Files\Microsoft\Edge\Application\msedge.exe`
   - `findExe("chrome.exe")`, `findExe("chromium.exe")`, `findExe("msedge.exe")`.
5. **macOS**:
   - `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome`
   - `/Applications/Chromium.app/Contents/MacOS/Chromium`
   - `/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge`
6. If none exists, raise `IOError` with an actionable plain-English message instructing the user to install Google Chrome/Chromium or pass `--browser=<path>`.

### Ephemeral Port & Process Cleanup Guarantees
- Default `--port=0` passes `--remote-debugging-port=0` so the OS allocates an unused loopback port, avoiding port collisions across parallel builds or CI jobs.
- Chrome writes `<port>\n<browserWsPath>` into `<profileDir>/DevToolsActivePort`. `waitForActivePort` polls this file every `25 ms` (up to `8000 ms`).
- If `--port=<N>` (`N > 0`) is explicitly provided, skip `DevToolsActivePort` and poll `http://127.0.0.1:<N>/json/list` directly.
- Cleanup MUST execute inside `defer:` immediately after `launchHeadlessBrowser`: call `process.terminate()`, `discard process.waitForExit(timeout = 3000)`, `process.close()`, and `removeDir(profileDir)`.

---

## 3. Minimal RFC 6455 WebSocket Client (`ws_client.nim` + `sha1_pure.nim`)

Because CDP listens on local loopback `ws://127.0.0.1:<port>` (plaintext TCP, no TLS), a synchronous client-only RFC 6455 module in pure Nim takes ~200 lines and eliminates all third-party package risk.

### 3.1 Pure-Nim SHA-1 (`tools/extractor/sha1_pure.nim`)
- **Do NOT import `std/sha1`**: it is deprecated in Nim 2.x and triggers `--warningAsError:Deprecated:on`.
- Implement FIPS 180-4 SHA-1 (`sha1Digest(data: string): array[20, uint8]`) and `computeWebSocketAccept(clientKey: string): string = encode(sha1Digest(clientKey & "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"))`.
- Mandatory unit test vector (RFC 6455 Section 4.2.2): `computeWebSocketAccept("dGhlIHNhbXBsZSBub25jZQ==") == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="`.

### 3.2 Handshake (`wsConnect`)
1. Parse `ws://127.0.0.1:<port><path>`. Reject non-loopback hosts for build-tool safety.
2. Open synchronous `std/net.Socket` with `timeout = 5000` ms.
3. Generate 16 random bytes via `std/sysrand.urandom(16)` -> `clientKey = base64.encode(rawBytes)`.
4. Send HTTP/1.1 Upgrade request:
   ```http
   GET <path> HTTP/1.1\r\n
   Host: 127.0.0.1:<port>\r\n
   Upgrade: websocket\r\n
   Connection: Upgrade\r\n
   Sec-WebSocket-Key: <clientKey>\r\n
   Sec-WebSocket-Version: 13\r\n\r\n
   ```
5. Read response headers line-by-line until `\r\n`, verify status line contains `101`, and verify case-insensitive `Sec-WebSocket-Accept` header equals `computeWebSocketAccept(clientKey)`.

### 3.3 RFC 6455 Framing (`sendText` / `recvText`)
- **Client -> Server (`sendText`)** (masking is MANDATORY per RFC 6455 Section 5.1):
  - Byte 0: `0x81` (`FIN=1`, `opcode=0x1` text).
  - Byte 1: `0x80` (`MASK=1`) OR length indicator:
    - `len <= 125`: 7-bit length in byte 1.
    - `126 <= len <= 65535`: byte 1 = `0x80 or 126`, followed by 2-byte big-endian `uint16`.
    - `len > 65535`: byte 1 = `0x80 or 127`, followed by 8-byte big-endian `uint64`.
  - 4-byte random mask key (`urandom(4)`), followed by payload bytes XORed with `mask[i and 3]`.
- **Server -> Client (`recvText`)**:
  - Must support all three length encodings (7-bit, 16-bit, 64-bit) because CDP DOM snapshots easily exceed 64 KB.
  - Loop across fragmented frames (`FIN=0`, continuation `opcode=0x0`) assembling into one string until `FIN=1`.
  - If server sends Ping (`opcode=0x9`), immediately reply with masked Pong (`0x8A`, echoing payload) and continue reading.
  - If server sends Close (`opcode=0x8`), send Close reply and raise `IOError("WebSocket closed by browser")`.
- Unit tests (`tests/test_ws_client.nim`) MUST test encode/decode round-trips for payloads of `0` bytes, `125` bytes, `126` bytes, `1024` bytes, `70000` bytes (64-bit length path), fragmented continuation frames, and Ping/Pong handling.

---

## 4. CDP Session & Extraction Details (`cdp_session.nim`)

### 4.1 Request/Response Correlation
- Maintain monotonic `nextId: int = 1`.
- Send `{"id": id, "method": methodName, "params": params}`.
- Read messages in a loop via `ws.recvText()`. Ignore unsolicited CDP event notifications (JSON objects without `"id"`). When `"id" == id`:
  - If object contains `"error"`, raise `IOError` including `methodName` and `msg["error"]["message"]`.
  - Otherwise return `msg["result"]`.

### 4.2 Paint Order, `parentClipId`, and Text Rules
1. Query all tagged elements in document order: `document.querySelectorAll('[data-panel],[data-id],[data-input],[data-viewport],[data-scene2d],[data-scene3d],[data-textarea],[data-rich],[data-table],[data-checkbox],[data-radio],[data-select],[data-slider]')`.
2. Verify each element has **at most one** structural tag; fail immediately if an element carries two or more.
3. Compute effective paint order: sort stable by resolved stacking context / numeric `z-index` (treating `auto` as `0`) preserving DOM tree order for ties, and assign consecutive integer `zOrder = 0, 1, 2, ...` and temporary `data-ss-idx="<idx>"`.
4. Compute `parentClipId`: walk `el.parentElement` upward to `document.body`; the first tagged ancestor whose computed `overflowX` or `overflowY` is in `{"hidden", "clip", "scroll", "auto"}` supplies `parentClipId` (otherwise `""`).
5. Text extraction:
   - `button`: `el.textContent.replace(/\s+/g, ' ').trim()`.
   - `panel`: if `el.querySelector('[data-panel],[data-id],[data-input],[data-viewport]')` is null, extract `el.textContent.replace(/\s+/g, ' ').trim()`; otherwise `""` (prevents container panels from duplicating child labels).
   - `textInput`: `text = el.value`, `placeholder = el.placeholder`.
   - `viewport`: `text = ""`.

### 4.3 Pseudo-State Style Baking
1. Call `DOM.getDocument({"depth": -1})` -> `rootNodeId`.
2. For each interactive node (`kind` in `{"button", "textInput", "textArea", "checkbox", "radio", "select", "slider"}`):
   - Call `DOM.querySelector({"nodeId": rootNodeId, "selector": "[data-ss-idx=\"" & $idx & "\"]"})` -> `nodeId`.
   - Capture `styleHover`: `CSS.forcePseudoState({"nodeId": nodeId, "forcedPseudoClasses": ["hover"]})` -> evaluate computed style.
   - If `kind != "textInput"`: capture `styleActive` with `forcedPseudoClasses: ["hover", "active"]` (real clicks also hover the element).
   - Capture `styleFocus` with `forcedPseudoClasses: ["focus", "focus-visible"]`.
   - **Always reset**: `CSS.forcePseudoState({"nodeId": nodeId, "forcedPseudoClasses": []})`.
   - Non-support note: `::before`/`::after` content is not extracted (reported as a warning). Pseudo-state styles for panels/tables/rich text/viewports are not captured.

### 4.4 CSS Property & Unit Normalization (Inside Browser `Runtime.evaluate`)
- **Colors**: parse `rgb(r, g, b)` and `rgba(r, g, b, a)` (and CSS Color 4 space syntax `rgb(r g b / a)`) into `{r, g, b, a}` integers `0..255` (`a = Math.round(alpha * 255)`). To normalize custom properties (`--ss-selection-color`, `--ss-row-hover`, `--ss-row-selected`, `--ss-scrollbar-thumb`), assign them briefly to an off-screen probe element's `color` property so Chrome itself resolves hex, `rgb()`, `rgba()`, and `var(...)` into canonical `rgb()`/`rgba()`!
- **Borders & radii**: inspect `borderTopWidth`, `borderRightWidth`, `borderBottomWidth`, `borderLeftWidth` (forcing width to `0` when corresponding `border*Style === "none"`). If all four sides have equal positive width and color, emit that `borderWidth` and `borderTopColor`; otherwise emit `borderWidth: 0.0` plus `edgeWidths`/`edgeColors` (per-edge borders). Asymmetric radii emit `radii` (`CornerRadii`) in addition to uniform `radius`.
- **Shadows, gradients, transforms**: all `box-shadow` layers emit `shadows[]` (first also mirrored to legacy `shadow` only when single); first `linear-gradient`/`radial-gradient` layer emits `gradient`; `translate`/`scale` transforms emit `transform`; rotation/skew is approximated as scale+translate with a warning. Multi-layer gradients report a warning (first layer only).
- **Line height**: if `cs.lineHeight === "normal"`, set `lineHeight = fontSize * 1.2`; else `parseFloat(cs.lineHeight)`.
- **Font weight**: parse integer `100..900` (`"normal"` -> `400`, `"bold"` -> `700`).
- **Letter spacing / monospace / outline**: non-zero `letter-spacing` emits `letterSpacing` px; monospace font stacks (`monospace`, Courier, Consolas, Menlo, DejaVu/Liberation Mono, JetBrains Mono, Fira Code, etc.) emit `monospace: true`; visible `outline` (`outline-style != none` with positive width) emits `outlineColor`, `outlineWidth`, `outlineOffset`.
- **Read-only / a11y**: `readonly`/`data-readonly="true"` emits `readOnly: true`; `role`/heading tag fallback maps into the full 14-value `A11yRole` label set; `aria-label`/`alt` -> `a11yLabel`, `aria-description`/`data-a11y-hint` -> `a11yHint`, `aria-valuetext`/`data-a11y-value` -> `a11yValue`.
- **Non-support warnings**: multiple shadows are now extracted; unsupported background-images, approximated rotations/skews, pseudo-element content, iframes, non-scene canvases, shadow DOM roots, skipped hidden interactive nodes, and SVG flattening limits (text/defs ignored, polylines lose true curves) are reported on stderr as `EXTRACT WARNING:` without failing extraction. Pseudo-element content, shadow DOM, iframes, and cross-document canvas/CSS SVG DOM remain explicit non-support.
- **Overflow policy**: read `data-overflow`: `"ellipsis"` -> `"ellipsis"`, `"clip"` -> `"clip"`, `"shrink"` or `"shrinkToFit"` -> `"shrinkToFit"`. Defaults: `"clip"` for `textInput`, `"ellipsis"` for `panel`/`button`/`viewport`.
- **Vertical alignment (`textVAlign`)**: read `data-valign` (`"top"` | `"center"`). Default: `"center"` for `button`, `textInput`, and flex-centered panels (`display.includes("flex") && alignItems === "center"`); `"top"` otherwise.
- **`minW` / `minH`**: parse `cs.minWidth` and `cs.minHeight` if numeric px (`> 0`), else `0.0`.
- **Screen `minWindowW` / `minWindowH`**: read from `body`'s computed `minWidth` / `minHeight` (default `320.0`, `240.0` if `"0px"` or `"auto"`).

---

## 5. Exact 2-Resolution Linear Anchor Math (`tools/extractor/anchor_infer.nim`)

Let reference viewport 1 be $(W_1, H_1)$ (default `1000.0 x 700.0`) and reference viewport 2 be $(W_2, H_2)$ (default `1200.0 x 800.0`), with $\Delta W = W_2 - W_1 \neq 0$ and $\Delta H = H_2 - H_1 \neq 0$.

For each node with measured bounding boxes $(x_1, y_1, w_1, h_1)$ at $R_1$ and $(x_2, y_2, w_2, h_2)$ at $R_2$:

$$a_x = \operatorname{snap}\!\left(\frac{x_2 - x_1}{\Delta W}\right), \quad a_y = \operatorname{snap}\!\left(\frac{y_2 - y_1}{\Delta H}\right)$$

$$a_w = \operatorname{snap}\!\left(\frac{w_2 - w_1}{\Delta W}\right), \quad a_h = \operatorname{snap}\!\left(\frac{h_2 - h_1}{\Delta H}\right)$$

Where $\operatorname{snap}(v)$ checks exact CSS layout fractions in order:
`[0.0, 0.25, 0.333333, 0.5, 0.666667, 0.75, 1.0]`
and returns the first fraction $t$ with $|v - t| \le 0.002$; otherwise returns $v$ unchanged.

### Runtime Evaluation Formula (`src/core/anchor_solver.nim` — Identical Across All Targets)

Given current logical window size $(W, H)$:

$$W_{\text{eff}} = \max(\text{minWindowW}, W), \quad H_{\text{eff}} = \max(\text{minWindowH}, H)$$

$$dW = W_{\text{eff}} - W_1, \quad dH = H_{\text{eff}} - H_1$$

$$x = x_1 + a_x \cdot dW, \quad y = y_1 + a_y \cdot dH$$

$$w = \max(\text{minW},\; w_1 + a_w \cdot dW), \quad h = \max(\text{minH},\; h_1 + a_h \cdot dH)$$

All math uses IEEE-754 `float32`. Conformance suite: [spec/conformance/test_anchor_solver_v1.json](../spec/conformance/test_anchor_solver_v1.json).

---

## 6. Build-Time Validation Rules (`tools/extractor/ir_validator*.nim`)

`shapeshifter validate <file.ssir.json>` (and the final step of `extract`) MUST exit `1` with an actionable plain-English error if ANY of these fail:

1. Invalid JSON syntax or root is not an object.
2. `schemaVersion` is neither `"1.0.0"` nor `"2.0.0"` (v1-labelled files may not use v2-only keys/kinds).
3. `screenId` is empty or does not match `^[A-Za-z_][A-Za-z0-9_.-]*$`.
4. `refW1 <= 0`, `refH1 <= 0`, `refW2 <= 0`, `refH2 <= 0`, `refW1 == refW2`, or `refH1 == refH2`.
5. `minWindowW < 1` or `minWindowH < 1`.
6. Any node has an empty `id`, invalid `id` pattern, or duplicate `id`.
7. Any node has unknown `kind` (15 kinds: `panel`, `button`, `textInput`, `viewport`, `textArea`, `richText`, `table`, `checkbox`, `radio`, `select`, `slider`, `switch`, `progress`, `icon`, `document`), `overflowPolicy`, `textAlign`, `textVAlign`, `cursor`, `a11yRole`, or other enum string outside the schema.
8. Any non-panel node has `baseRect.w <= 0` or `baseRect.h <= 0` (needs-positive check covers button/textInput/viewport/textArea/richText/table/checkbox/radio/select/slider/switch/progress/icon/document).
9. Any `viewport` node is missing the `viewport` object or has `viewport.rowHeight <= 0`.
10. Any `Color` channel (`r`, `g`, `b`, `a`) is outside integer range `0..255`.
11. Any `VisualStyle` has `fontSize <= 0`, `lineHeight <= 0`, `fontWeight` outside `100..900`, `opacity` outside `0.0..1.0`, `borderWidth < 0`, `radius < 0`, negative padding, bad shadows/outline/radii/edge fields, or unknown keys.
12. `nodes[i].zOrder < nodes[i - 1].zOrder` (must be monotonically non-decreasing).
13. Any non-empty `parentClipId` does not reference an earlier node's `id` (`index < i`).
14. Strict pass: unknown keys per object type, dangling `parentId`/`imageId`/animation-name references, duplicate image/animation names, non-finite numbers, empty `nodes`, invalid `widgetHint` enums (`widgetKind`, `variant`, `crossAlign`, `mainAlign`, `docBlocks.kind`), invalid `VectorPathOp`/`Transform2D`/`IconSpec` fields, invalid scene2d/scene3d objects or keys, and invalid/unknown theme-token keys.
15. `ir_validator_widgets.nim` validates `TableSpec`, `FormControlSpec`, theme token types/ranges, and structured 2D/3D scene payloads (including material metallic/roughness range, shadow flags, custom-mesh index bounds).

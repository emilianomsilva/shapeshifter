# `shapeshifter` Declarative Widget Library Specification (Flutter-Style Layer)

> **Document ID**: `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`  
> **Status**: Implemented (v2.0.0 — Pure Nim Layer 2.5 + 18/18 Conformance + Hybrid Dual-Authoring)  
> **Compatibility**: 100% Additive & Non-Destructive — Preserves ALL baked HTML/CSS (`*.ssir.json`), pure-Nim CDP extractor, strict compilation (per-warning `--warningAsError:<Name>:on` promotions in `nim.cfg`; the umbrella `--warningAsError:on` flag is invalid in Nim), i18n, UTF-8 rune editing, and Nim-only target per ADR-007 (superseding ADR-003; non-Nim targets exit 2).

---

## 1. Vision & Non-Destructive Design Guarantee

`shapeshifter` began with **Build-Time Baked HTML/CSS** (extracting layouts via pure-Nim Chrome/Chromium CDP into `*.ssir.json`). This specification adds a **Flutter-style Declarative Widget Layer** (`shapeshifter/widgets`) directly on top of the exact same `src/contracts/`, `src/core/`, and `src/backends/` engine.

### Core Coexistence Guarantees (Nothing Is Discarded)
1. **Dual-Authoring Freedom**: Every application may freely choose:
   - **100% Baked HTML/CSS** (`ui/*.html` -> `*.ssir.json`), OR
   - **100% Declarative Code Widgets** (`Scaffold`, `Row`, `Column`, `Button`, `TextInput`, `VirtualList`), OR
   - **Seamless Hybrid Composition** inside the same window:
     - **Widgets inside Baked HTML (`ViewportMount`)**: Design the outer app shell in HTML/CSS and mount a dynamic Flutter-style widget subtree inside any `data-viewport="id"` box.
     - **Baked HTML inside Widgets (`BakedView`)**: Embed any pre-baked `*.ssir.json` screen or component card inside a `Row`, `Column`, or `Scaffold` widget.
2. **Zero Backend Changes Required**: The widget layer compiles down to the exact same `seq[InteractiveNode]` and `seq[DrawCmd]` (`cmdRect`, `cmdText`, `cmdClipPush`, `cmdClipPop`, `cmdImage`). `src/backends/` (`platform_sdl.nim`, `render_gl.nim`, `font_stb.nim`, and future Win32/Wayland/Vulkan/HarfBuzz backends) remain 100% unchanged and agnostic to whether a screen originated from HTML or Widgets.
3. **Zero Browser / Zero WebView at Runtime**: Both authoring modes compile into the same ~1–3 MB stripped native executable with ~12–25 MB idle RAM and < 0.5% idle CPU.
4. **Zero-Bindings Multi-Language Parity**: Widget layout constraints, reconciliation rules, and theme tokens are specified mathematically and verified by language-agnostic JSON conformance vectors (`spec/conformance/test_widget_layout_v1.json` and `spec/conformance/test_widget_reconciler_v1.json`) so `-nim`, `-rust`, `-go`, `-odin`, `-zig`, and `-py` targets behave identically without FFI bindings.

---

## 2. Layered Architecture Integration

The widget library sits as **Layer 2.5 (`src/widgets/`)** strictly inside the pure, headless, zero-OS-import boundary:

```text
┌────────────────────────────────────────────────────────────────────────────┐
│  AUTHORING LAYER (Choose One or Mix Both in the Same App)                  │
│                                                                            │
│  [Mode A: Baked HTML/CSS]             [Mode B: Flutter-Style Widgets]      │
│  ui/*.html ──▶ Pure-Nim Chrome CDP    src/widgets/ (Column, Row, Button,   │
│            ──▶ build/*.ssir.json       TextInput, VirtualList, BakedView)  │
└───────────────────┬────────────────────────────────────┬───────────────────┘
                    │                                    │
                    ▼                                    ▼
┌────────────────────────────────────────────────────────────────────────────┐
│  Layer 2.5: Widget Engine (`src/widgets/` — PURE, HEADLESS, ZERO C FFI)    │
│  ├── widget_types.nim   (Immutable Widget description tree + Key/ID)       │
│  ├── constraints.nim    (Flutter BoxConstraints: minW/maxW/minH/maxH)      │
│  ├── flex_layout.nim    (Single-pass Constraints-Down / Sizes-Up solver)   │
│  ├── reconciler.nim     (Keyed diffing preserving focus/caret/scroll/anim) │
│  ├── theme.nim          (ThemeData — auto-extracted from CSS :root tokens) │
│  └── catalog.nim        (Scaffold, Row, Column, Expanded, Stack, Padding,  │
│                          Container, Text, Button, TextInput, VirtualList,  │
│                          BakedView, ViewportMount)                         │
└────────────────────────────────────┬───────────────────────────────────────┘
                                     │ Emits flat `seq[InteractiveNode]`
                                     ▼
┌────────────────────────────────────────────────────────────────────────────┐
│  Layer 2: Existing Pure Core (`src/core/` — UNCHANGED)                     │
│  anchor_solver | i18n | interaction | text_input | virtual_list | draw_cmd │
└────────────────────────────────────┬───────────────────────────────────────┘
                                     │ Emits flat `seq[DrawCmd]`
                                     ▼
┌────────────────────────────────────────────────────────────────────────────┐
│  Layer 3: Existing Swappable Backends (`src/backends/` — UNCHANGED)        │
│  platform_sdl | render_gl (SDF) | font_stb  [Future: Win32/Wayland/Vulkan] │
└────────────────────────────────────────────────────────────────────────────┘
```

### Strict Dependency Invariants (Enforced by `AGENTS.md` & `nim.cfg`)
- `src/widgets/` MAY import ONLY `src/contracts/`, `src/core/`, and pure Nim stdlib (`std/[math, tables, unicode, strutils, json]`).
- `src/widgets/` MUST NEVER import `src/backends/`, SDL2, OpenGL, OS APIs, or `importc`.
- Every module in `src/widgets/` MUST stay under **350 LOC** (hard max: 450 LOC) and compile with **0 warnings under the `nim.cfg` `--warningAsError:<Name>:on` promotions and `--mm:orc`**.
- All numeric fields use fixed-width primitives (`float32`, `int32`, `uint8`, `bool`) for cross-language numeric parity.

---

## 3. The Flutter Box-Constraint Layout Protocol

To achieve predictable O(N) single-pass layout across every target language without CSS reflow complexity, `src/widgets/constraints.nim` and `src/widgets/flex_layout.nim` implement Flutter's exact three-step rule:

> **1. Constraints go down. 2. Sizes go up. 3. Parent sets position.**

### 3.1 Core Layout Contracts (`src/widgets/constraints.nim`)

```nim
const
  Unbounded* = 1.0e9'f32  # Avoids NaN/Inf edge cases across Nim/Rust/Go/Odin/Py

type
  BoxConstraints* = object
    minW*: float32
    maxW*: float32
    minH*: float32
    maxH*: float32

  Size* = object
    w*: float32
    h*: float32

  MainAxisAlignment* = enum
    maaStart
    maaCenter
    maaEnd
    maaSpaceBetween
    maaSpaceAround
    maaSpaceEvenly

  CrossAxisAlignment* = enum
    caaStart
    caaCenter
    caaEnd
    caaStretch

func tight*(w, h: float32): BoxConstraints =
  BoxConstraints(minW: w, maxW: w, minH: h, maxH: h)

func loose*(maxW, maxH: float32): BoxConstraints =
  BoxConstraints(minW: 0.0'f32, maxW: maxW, minH: 0.0'f32, maxH: maxH)

func constrain*(c: BoxConstraints, s: Size): Size =
  Size(
    w: clamp(s.w, c.minW, c.maxW),
    h: clamp(s.h, c.minH, c.maxH)
  )
```

### 3.2 Flex (`Row` / `Column`) Layout Algorithm (Normative Spec)
For a `Row` (horizontal main axis) or `Column` (vertical main axis) with `gap: float32` and `children`:
1. **Pass 1 — Non-Flex Children (`flex == 0`)**:
   - Give each non-flex child unbounded main-axis constraints and either tight cross-axis constraints (if `caaStretch`) or loose cross-axis constraints (`0 .. parent.maxCross`).
   - Measure each child's resulting `Size`, accumulating `usedMain += child.main` and `maxCross = max(maxCross, child.cross)`.
2. **Remaining Space Calculation**:
   - `totalGaps = if children.len > 1: gap * float32(children.len - 1) else: 0.0'f32`
   - `freeMain = max(0.0'f32, parent.maxMain - usedMain - totalGaps)`
   - `totalFlex = sum(child.flex for child in children where child.flex > 0)`
3. **Pass 2 — Flex Children (`Expanded` / `Flexible`, `flex > 0`)**:
   - For each flex child, allocate `share = freeMain * (float32(child.flex) / float32(totalFlex))`.
   - Pass `minMain = share, maxMain = share` (for `Expanded`) or `minMain = 0.0, maxMain = share` (for `Flexible`).
   - Layout child and update `maxCross`.
4. **Pass 3 — Positioning**:
   - Compute starting offset `cursor` and inter-item spacing from `MainAxisAlignment`.
   - For each child, compute cross-axis offset (`0` for `caaStart`, `(containerCross - childCross) * 0.5` for `caaCenter`, `containerCross - childCross` for `caaEnd`).
   - Assign final absolute `Rect(x, y, w, h)` to each child recursively.

---

## 4. Widget Tree & Keyed Reconciliation Engine (`reconciler.nim`)

In a declarative UI, the user's `build(state): Widget` function returns a brand-new lightweight widget tree whenever application state changes. Without reconciliation, rebuilding the tree would destroy active text cursors, selections, scroll offsets, and hover transitions.

### 4.1 Immutable Widget Description vs. Retained Runtime State

```nim
type
  WidgetKind* = enum
    wkRow
    wkColumn
    wkStack
    wkExpanded
    wkFlexible
    wkPadding
    wkAlign
    wkSizedBox
    wkContainer
    wkScaffold
    wkDivider
    wkText
    wkButton
    wkTextInput
    wkCheckbox
    wkVirtualList
    wkBakedView       # Embeds a pre-baked ScreenIR (*.ssir.json)
    wkCustomViewport  # Exposes resolved Rect for custom 2D/CAD painters
    wkScene2D         # First-class 2D SceneGraph widget
    wkScene3D         # First-class 3D Scene widget
    wkTable           # Formatted sortable multi-column table (Phase 16)
    wkTextArea        # Multi-line text editing with line numbers/undo (Phase 16)
    wkRichText        # Inline rich spans: bold/italic/code/links (Phase 16)
    wkRadio           # Radio button, group-exclusive via radioGroup (Phase 16)
    wkSelect          # Dropdown select with popup options (Phase 16)
    wkSlider          # Value slider with step quantization (Phase 16)
    wkWrap            # Flow/wrap container: greedy lines along main axis (Phase 17)

  Widget* = object
    id*: string               # Stable key (REQUIRED for interactive widgets; auto-path for layout containers)
    kind*: WidgetKind
    flex*: int32              # > 0 when wrapped in Expanded/Flexible
    padding*: EdgeInsets
    gap*: float32
    mainAlign*: MainAxisAlignment
    crossAlign*: CrossAxisAlignment
    fixedW*: float32          # < 0 means unconstrained / intrinsic
    fixedH*: float32          # < 0 means unconstrained / intrinsic
    styleNormal*: VisualStyle
    styleHover*: VisualStyle
    styleActive*: VisualStyle
    styleFocus*: VisualStyle
    text*: string
    i18nKey*: string
    placeholder*: string
    placeholderI18nKey*: string
    overflowPolicy*: OverflowPolicy
    minFontSize*: float32
    disabled*: bool
    visible*: bool
    hasExplicitStyle*: bool
    cursor*: CursorKind
    i18nArgs*: Table[string, string]
    placeholderColor*: Color
    variant*: ButtonVariant   # wkButton
    # Widget-specific payloads
    checked*: bool            # wkCheckbox
    accentColor*: Color       # wkCheckbox / wkVirtualList scrollbar
    listItemCount*: int32     # wkVirtualList
    listRowHeight*: float32   # wkVirtualList
    bakedScreenId*: string    # wkBakedView (references loaded ScreenIR)
    scene2d*: Scene2D         # wkScene2D
    scene3d*: Scene3D         # wkScene3D
    clipChildren*: bool
    children*: seq[Widget]
```
(Field list abbreviated; `src/widgets/widget_types.nim` is canonical. `tools/audit/audit.nim` fails the gate if any `wk*` kind above is missing from this document.)

### 4.2 Ephemeral State Preservation Table (`RetainedStateStore`)
The reconciler maintains a persistent map `retained: Table[string, RetainedWidgetState]` indexed by stable `widget.id`:

```nim
type
  RetainedWidgetState* = object
    caretRuneIdx*: int32
    selectionAnchor*: int32
    scrollOffsetX*: float32
    scrollY*: float32
    selectedRow*: int32
    hoveredRow*: int32
    hoverT*: float32          # Smooth 0.0..1.0 transition progress
    seenInFrame*: bool        # Garbage-collection mark bit
```
(Additional retained fields for checkbox/select/slider/text-init tracking exist in `src/widgets/widget_types.nim`; snippet abbreviated.)

### 4.3 Exact Reconciliation Steps (Per Dirty Rebuild)
1. **Mark Phase**: Set `entry.seenInFrame = false` for all entries in `retained`.
2. **Layout Phase**: Run `layoutWidget(root, tight(winW, winH), measurer, i18nCtx)` producing resolved `Rect`s for every node in painter's order (`zOrder = 0, 1, 2, ...`).
3. **Emit & Reconcile Phase**: Traverse the laid-out widget tree pre-order (back-to-front) into the reusable `var nodes: seq[InteractiveNode]` buffer (`nodes.setLen(0)`):
   - If `widget.id` exists in `retained`: copy `caretRuneIdx`, `selectionAnchor`, `scrollOffsetX`, `hoverT` onto the emitted `InteractiveNode`, and set `seenInFrame = true`.
   - If `widget.id` is new and interactive: initialize default `RetainedWidgetState` with `seenInFrame = true`.
   - For `wkBakedView`: run `resolveAnchors(bakedScreen, widget.rect.w, widget.rect.h)` and offset every baked node by `(widget.rect.x, widget.rect.y)` into `nodes`!
4. **Sweep Phase**: Delete any `retained` entry where `seenInFrame == false`. If `inputState.focusedId` was swept away, emit `evBlur` and clear `focusedId = ""`.
5. **Sync Back Phase**: After `core/text_input.nim` and `core/virtual_list.nim` process frame events, copy updated `caretRuneIdx`, `selectionAnchor`, `scrollOffsetX`, and `scrollY` back into `retained[node.id]`.

---

## 5. Built-In Standard Widget Catalog (`src/widgets/catalog.nim`)

Every widget is exposed as a clean, ergonomic constructor function (with sensible defaults from `ThemeData`) so LLMs and humans write minimal, readable UI code:

| Category | Widgets | Core Capabilities Used |
| :--- | :--- | :--- |
| **Structure** | `Scaffold(topBar, sidebar, body, statusBar)`, `Row`, `Column`, `Stack`, `Expanded(flex, child)`, `Flexible(flex, child)`, `Spacer`, `Wrap(gap, children)` (Phase 17), `Padding`, `Center`, `Align`, `SizedBox` | `BoxConstraints` single-pass layout solver; `wkWrap` greedy flow (§5.2) |
| **Visual Surfaces** | `Container(bg, border, radius, padding, child)`, `Divider`, `Text(text, i18nKey, overflow)` | `cmdRect` (SDF rounded borders), `i18n.nim` + `opEllipsis`/`opShrinkToFit` |
| **Interactive** | `button(id, text, i18nKey, variant)`, `textInput(id, text, placeholder, placeholderI18nKey)`, `checkbox(id, checked, label)` | `interaction.nim` (`:hover`/`:active`/`:focus` + `Tab` navigation), `text_input.nim` (UTF-8 runes, selection, IME, clipboard) |
| **Dynamic Data** | `virtualList(id, itemCount, rowHeight)` | `virtual_list.nim` O(visible) clipped rows + proportional scrollbar (`listRows` keyed lookup) |
| **Hybrid Bridges** | `bakedView(id, bakedScreenId)` & `mountWidgetsInViewport(screen, viewportId, root, ...)` | Seamless bidirectional nesting between `.ssir.json` HTML layouts and Flutter-style widgets |
| **Scenes & Custom Paint** | `scene2dView(id, scene)`, `scene3dView(id, scene)`, `customViewport(id, ...)` | `wkScene2D`/`wkScene3D`/`wkCustomViewport` emit `nkViewport` nodes carrying `Scene2D`/`Scene3D`; rendered by `draw_builder.nim` dual overlay pass + `render_gl_3d.nim` / software rasterizer |
| **Tables & Rich Forms (Phase 16)** | `table(id, columns, rows, ...)`, `textArea(id, text, ...)`, `richText(id, spans)`, `radio(id, checked, label, group)`, `select(id, options, selectedIndex)`, `slider(id, min, max, step, value)` | Emit `nkTable`/`nkTextArea`/`nkRichText`/`nkRadio`/`nkSelect`/`nkSlider`; core behavior unchanged (`widgets_table.nim`, `widgets_forms.nim`, `multiline_text.nim`, `rich_text.nim`). Retained state across rebuilds: table rows/sort/scroll/selection, textarea text/caret/undo+redo stacks, radio checked, select index, slider value |

### 5.1 Phase 16 Leaf Intrinsic-Size Formulas (Normative)

All sizes are then clamped by the incoming `BoxConstraints` via `constrain(...)`; `pad = styleNormal.padding`, `fs = styleNormal.fontSize or 13`, `lh = styleNormal.lineHeight or fs * 1.25`, text widths via the injected `TextMeasurer`:

- `wkRadio`: identical to `wkCheckbox` — `w = 28 + measure(label) + pad.left + pad.right`, `h = max(24, lh + pad.top + pad.bottom)`.
- `wkSelect`: `w = max(120, maxOptionMeasure + pad.left + pad.right + 28)`, `h = fixedH if explicit else 34`. Emitted `node.text`/`displayText` = `options[selectedIndex]` when in range, else the widget `text`.
- `wkSlider`: `w = fixedW if explicit else 180`, `h = fixedH if explicit else 28`. Emitted value is clamped to `[sliderMin, sliderMax]` (with `sliderMax` lifted to at least `sliderMin + 0.0001`).
- `wkTextArea`: `w = bounded ? maxW : 280`, `h = fixedH if explicit else 120`.
- `wkRichText`: `w = sum(measure(resolvedSpanText)) + pad.left + pad.right`, `h = lh + pad.top + pad.bottom`. Span `i18nKey`s resolve through the same 5-step i18n fallback as labels.
- `wkTable`: `w = bounded ? maxW : sum(max(1, column.width))`, `h = headerHeight + rowCount * rowHeight` (then constraint-clamped). Rows come from `TableSpec.initialRows`; a changed rows prop replaces retained rows and resets sort, an unchanged prop preserves retained rows/sort/scroll/selection.

Golden vectors: `spec/conformance/test_widget_forms_v1.json` (layout rects + emitted node kinds/payloads).

### 5.2 `wkWrap` Flow Layout (Phase 17, Normative)

Golden vectors: `spec/conformance/test_widget_wrap_v1.json`. Children are laid out loose against the deflated inner constraints, then packed greedily into lines along the horizontal main axis: a child joins the current line when `lineMain + gap + childW <= innerMaxW` (bounded widths only; unbounded width never wraps). Line cross size is the max child height on the line; lines stack with `gap` between them. Container width is `min(innerMaxW, maxLineMain)` when bounded (constraint-clamped, so tight parents still stretch), else `maxLineMain`; height is the sum of line crosses plus inter-line gaps. `mainAlign` distributes per-line leftover exactly like flex (start/center/end/spaceBetween/spaceAround/spaceEvenly); `crossAlign` offsets children within their line (`caaStretch` behaves as start — children are not re-laid-out). `spacer()` is sugar for `expanded(flex = 1, child = sizedBox())`.

`wkText` with `wrapText = true` (Phase 17) word-wraps via `core/multiline_text.wrapTextLines` when its width is bounded: height becomes `lineCount * lineHeight + vertical padding` at full constrained width, and `draw_builder` emits one `cmdText` per wrapped line (gated by the runtime-only `InteractiveNode.wrappedText` flag). Unbounded or `wrapText = false` keeps the single-line intrinsic size and overflow-policy fitting. Baseline alignment remains deferred: `TextMeasurer` returns width only, so a baseline metric would first need a contracts extension.

### Ergonomic Usage Example (Pure Nim — NEP-1 `camelCase` constructors under `--styleCheck:error`)

```nim
proc buildApp(state: AppState; theme: ThemeData): Widget =
  scaffold(
    theme = theme,
    topBar = row(id = "topBar", gap = 8, padding = padXY(16, 8), children = @[
      text(id = "title", i18nKey = "app.title", text = "Shapeshifter Studio"),
      expanded(child = sizedBox()),
      button(id = "btnLangEn", text = "EN"),
      button(id = "btnLangPt", text = "PT-BR"),
      button(id = "btnExport", i18nKey = "toolbar.export", variant = bvPrimary)
    ]),
    sidebar = column(id = "sideBar", fixedW = 220, gap = 6, padding = padAll(12), children = @[
      button(id = "btnTabAll", i18nKey = "nav.allItems", variant = bvNav),
      button(id = "btnTabFav", i18nKey = "nav.favorites", variant = bvNav),
      button(id = "btnTabCfg", i18nKey = "nav.settings", variant = bvNav)
    ]),
    body = column(id = "mainArea", gap = 12, padding = padAll(16), children = @[
      row(id = "searchRow", gap = 10, children = @[
        expanded(child = textInput(
          id = "searchBox",
          text = state.query,
          placeholderI18nKey = "search.placeholder"
        )),
        button(id = "btnClearSearch", i18nKey = "search.clear")
      ]),
      expanded(child = virtualList(
        id = "itemList",
        itemCount = int32(state.filteredItems.len),
        rowHeight = 28.0'f32
      ))
    ]),
    statusBar = text(id = "statusLabel", text = state.statusText, overflow = opEllipsis)
  )
```

---

## 6. Shared Design Tokens (`ThemeData` from CSS `:root`)

To ensure **baked HTML screens** and **Flutter-style widgets** share an identical visual identity without duplicating hex codes:
1. Extend `tools/extractor/` (pure-Nim Chrome CDP) to optionally extract CSS custom properties from `:root` (`--bg-app`, `--bg-surface`, `--bg-elevated`, `--border`, `--text-main`, `--text-muted`, `--accent`, `--accent-hover`, `--accent-active`, `--ss-selection-color`) into a lightweight `theme.sstheme.json` file (or top-level `"themeTokens"` block inside `*.ssir.json`).
2. `src/widgets/theme.nim` loads `ThemeData` at compile time (`staticRead`) or provides a built-in dark/light default theme.
3. Switching dark/light themes updates `ThemeData` and triggers a single dirty rebuild (`needsRedraw = true`).

---

## 7. Unidirectional Reactive State Loop (Event-Driven, 0% Idle CPU)

```text
  OS / SDL2 Event (Click, Key, UTF-8 Text, Resize, Wheel)
       │
       ▼
  interaction.nim + text_input.nim + virtual_list.nim  ──▶  seq[UiEvent]
       │
       ▼
  Application `handleEvent(state, ev)`  ──▶  mutates `state`, sets `uiDirty = true`
       │
       ▼ (ONLY when `uiDirty == true` or window resized)
  rootWidget = buildApp(state, theme)
  reconcileAndLayout(rootWidget, winW, winH, retained, nodes)
       │
       ▼
  draw_builder.nim  ──▶  seq[DrawCmd]  ──▶  render_gl.nim (SDF + Glyph Atlas)
```

- **Widget Event Handling (ADR-008, implemented Phase 17)**: Two layers in `src/widgets/event_router.nim`. (1) Portable spec'd layer: `WidgetEventRouter` dispatching `UiEvent`s by `(widgetId, UiEventKind)` with kind wildcards — priority exact > per-id generic > kind wildcard, re-register replaces, unregister removes; semantics pinned by `spec/conformance/test_widget_events_v1.json` (runner `runWidgetEventsV1Suite`); apps registering nothing keep the switch-on-`UiEvent` behavior. (2) Nim sugar: `onEvent` (any kind for that id) and `onPress` (`wkButton` click) closure fields on `Widget`, set via `catalog.nim` constructors (`button(onPress = ..., onEvent = ...)`, `onEvent` on text/radio/select/slider/textarea constructors), collected into the same router by `collectWidgetClosures`/`rebuildWidgetClosures`; explicitly excluded from cross-language conformance parity. Closure fields live only in Layer 2.5 (`src/widgets/widget_types.nim`), never in `src/contracts/`. Interactive constructors enforce non-empty `id` via `requireWidgetId` (retained state is keyed by id).
- **Zero Rebuild When Idle**: Pointer hover and caret blinking do **not** require re-running `buildApp(state)`! They mutate `UiInputState` directly against the already-reconciled `nodes` array and only re-emit `DrawCmds`.
- `buildApp(state)` runs **only** when application state changes (`uiDirty == true`) or the window resizes.

---

## 8. Cross-Language Portability & Conformance Suite (Zero Bindings)

To guarantee identical Flutter-style widget behavior across `-nim`, `-rust`, `-go`, `-odin`, `-zig`, and `-py` without cross-language bindings, add two language-agnostic golden JSON suites to `spec/conformance/`:

1. **`spec/conformance/test_widget_layout_v1.json`**:
   - Tests `BoxConstraints` clamping, `Row`/`Column` with `gap`, `Expanded` flex ratios (`1:2:1`), `CrossAxisAlignment` (`start`, `center`, `end`, `stretch`), `MainAxisAlignment` (`spaceBetween`, `spaceEvenly`), `Padding`, `Stack` Z-ordering, intrinsic text sizing via the deterministic mock `TextMeasurer` (`runeLen * fontSize * 0.5`), and `BakedView` coordinate offsetting.
2. **`spec/conformance/test_widget_reconciler_v1.json`**:
   - Tests rebuilding a tree while a `TextInput` holds UTF-8 text `"ação"` with `caretRuneIdx = 3`, `selectionAnchor = 1`, and `VirtualList` at `scrollY = 420.0`: asserts all retained states survive rebuild intact when `id` matches, and are cleanly swept + blurred when a widget is removed from the tree.

### Idiomatic Target Mapping (Zero FFI)

| Concept | Nim (`-nim`) | Rust (`-rust`) | Odin (`-odin`) | Go (`-go`) | Python (`-py`) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Widget Tree | Value `object` + `seq[Widget]` | `enum Widget` + `Vec<Widget>` | `struct` + `[dynamic]Widget` | `Widget` struct + `[]Widget` | `@dataclass` + `list[Widget]` |
| Retained State | `Table[string, RetainedWidgetState]` | `HashMap<String, RetainedState>` | `map[string]RetainedState` | `map[string]*RetainedState` | `dict[str, RetainedState]` |
| Strict Check | per-warning `--warningAsError:<Name>:on` in `nim.cfg` | `#![deny(warnings)]` | `-vet -strict-style` | `go vet` + `staticcheck` | `mypy --strict` |

---

## 9. Incremental Implementation Roadmap & Acceptance Gates

| Step | Deliverables | Acceptance Gate |
| :--- | :--- | :--- |
| **W1: Constraints & Flex Solver** | `src/widgets/constraints.nim`, `src/widgets/widget_types.nim`, `src/widgets/flex_layout.nim` | 100% pass on `spec/conformance/test_widget_layout_v1.json`; 0 warnings; < 350 LOC/file |
| **W2: Keyed Reconciler & Hybrid Bridges** | `src/widgets/reconciler.nim` (`BakedView` + `ViewportMount` + state retention/sweep) | 100% pass on `spec/conformance/test_widget_reconciler_v1.json`; zero loss of UTF-8 caret/selection/scroll on rebuild |
| **W3: Theme & Standard Catalog** | `src/widgets/theme.nim`, `src/widgets/catalog.nim` (`Scaffold`, `Row`, `Column`, `Expanded`, `Button`, `TextInput`, `Checkbox`, `VirtualList`) | Headless unit tests confirm full i18n fallback, pluralization, and `opEllipsis`/`opShrinkToFit` parity |
| **W4: Hybrid Demo & Footprint Check** | Demo screen combining a baked `.ssir.json` shell with a live Flutter-style dynamic widget panel mounted in `data-viewport` | `nimble gate` 100% green, 0 warnings, stripped `-nim` release binary < 2.5 MB, idle RAM < 22 MB, idle CPU < 0.5% |

---

## 10. Theme Parity, 2D/3D Engine Parity & Current Limitations

### Implemented Extensions (Post-W4 Parity)
1. **Dual Light & Dark CSS Token Extraction & Runtime Reskinning**:
   - `tools/extractor/cdp_scripts_widgets.nim` extracts defined CSS custom properties cleanly (`--bg-app`/`--ss-bg-app`, `--bg-surface`/`--ss-bg-surface`, `--bg-elevated`/`--ss-bg-elevated`, `--border`/`--ss-border`, `--text-main`/`--ss-text-primary`, `--text-muted`/`--ss-text-muted`, `--accent`/`--ss-accent`, `--accent-hover`/`--ss-accent-hover`, `--accent-active`/`--ss-accent-active`, `--ss-selection-color`, typography, and radius) only for variables explicitly present in CSS so omitted `:root[data-theme="light"]` tokens inherit cleanly from `defaultLightTheme()` instead of leaking dark defaults.
   - `src/widgets/theme.nim` (`applyThemeToScreen`) re-skins outer baked HTML shells, embedded `BakedView` cards, `edgeColors`, neutral gradients, `nkViewport` scrollbars, `nkTable` colors, `nkTextArea` gutters, `nkSelect` dropdown popups, `nkRichText` code pills, and 3D viewport `clearColor` / `ambientColor` together when switching between Dark and Light modes.
2. **Equal 2D & 3D Capabilities Across Chrome CLI and Widget Engine**:
   - **Chrome CLI (`tools/extractor/`)**: Elements with `data-scene2d` / `<ss-sprite>` and `data-scene3d` / `<ss-camera>` / `<ss-light>` / `<ss-mesh>` (plus `customMesh` `customVerts`/`customIndices`) extract directly into `InteractiveNode.scene2d` and `InteractiveNode.scene3d` (`spec/ir_schema_v2.json`), parsed by `src/core/ir_loader_scene.nim`.
   - **Widget Engine (`src/widgets/catalog.nim`)**: `scene2dView` and `scene3dView` mount hierarchical `Scene2D` and `Scene3D` trees inside the Flutter-style widget tree with unified rendering via `draw_builder.nim`, `emitDualScene2DOverlayCmds`, `collectScene3DViewports`, `renderScene3DSoftware`, and `Gl3DRenderer`.
   - **Complex 3D Forms (`src/core/mesh3d_forms.nim`) & GPU/CPU Shading**: Supports `g3Box`, `g3Sphere`, `g3Plane`, `g3Cylinder`, `g3Cone`, `g3Torus`, `g3Icosphere`, `g3Helix`, and wave heightfields (`buildWaveTerrainMesh` via `g3CustomMesh`) with CCW outward winding, wireframe + Blinn-Phong specular + hemisphere bounce + rim lighting (`render_gl_3d.nim`).
   - **2D Pixel, Vector & Anime Graphics (`src/core/art2d.nim`)**: Pure-Nim zlib-stored RGBA8 PNG encoder (`encodeRgbaToPngBase64`), integer-scaled pixel art animation frames (`pixel_knight_0`/`pixel_knight_1`), Cubic Bezier vector compass (`sampleCubicBezier2D`, `buildVectorCompassSprites`), and cel-shaded anime character hierarchy with timed blink, scarf flutter, and aura pulse (`buildAnimeCharacterSprites`, `stepAnimeScene2D`).

3. **Phase 16 Widget Forms/Table Catalog**: `table`, `textArea`, `richText`, `radio`, `select`, and `slider` constructors now exist in `src/widgets/catalog.nim`, emitting `nkTable`/`nkTextArea`/`nkRichText`/`nkRadio`/`nkSelect`/`nkSlider` with intrinsic layout (`flex_leaf.nim`, §5.1 formulas) and retained state (table rows/sort/scroll/selection, textarea undo/redo stacks, radio checked, select index, slider value). Golden vectors: `spec/conformance/test_widget_forms_v1.json`; retention scenario: `testWidgetFormsCatalogRetention` in `tests/test_widgets.nim`. The Hybrid demo mounts a live forms panel (`wRadioNormal`/`wRadioUrgent`/`wPriority`/`wSlider`/`wNotes`).

### Current Limitations (Verified)
- **Image & Vector Formats**: Runtime image decoding (`src/src/vendor/stb_image.h`) supports **PNG, JPEG, and GIF (first frame)** — no PDF, WebP, animated GIF playback, or full CSS/SVG-XML DOM rendering at runtime. Baked assets are embedded in IR via Base64; GPU image textures use trilinear mipmaps (Phase 18.2; glyph atlases stay un-mipmapped). Chrome CLI `<ss-sprite kind="image" src="...">` inlines local-file and `data:` sources at bake time (Phase 18.4, `img_sprite_N` assets); remote http(s) sources are not fetched.
- **3D Engine Scope**: Supports directional lighting, Blinn-Phong specular with PBR metallic/roughness terms (Phase 20.4), hemisphere fill, rim highlight, hierarchical node transforms, wireframe, and depth testing. Directional shadow mapping with 3x3 PCF (Phase 20.3; opt-in `castShadow`/`receiveShadow` per mesh, wireframe casters skipped) and a 4x MSAA resolve in the GL renderer (Phase 20.1) are implemented. Still absent: glTF skeletal/morph animation and spatial audio (documented non-goals).
- **2D Polygon & Blend Limits**: Ear-clipping polygon triangulation expects simple non-self-intersecting contours. `Sprite2DNode.blend` is implemented (Phase 18.1): additive = `SRC_ALPHA/ONE`, multiply = `DST_COLOR/ZERO` (alpha-composited in the software rasterizer), carried by `DrawCmd.blend` and batch-switched in `render_gl.nim`.
- **Platform Backend Coverage**: Native Linux X11/GLX and Wayland/EGL backends are live-tested against real compositors; `platform_win32.nim` and `platform_cocoa.nim` are verified via ABI/compilation checks on Linux and have not yet been executed on Windows or macOS hardware (Phase 19.2 CI runs them non-blocking). Wayland clipboard (`wl_data_device` selection source/offer) and cursor shapes (`wp_cursor_shape_manager_v1`) are implemented since Phase 19.1 (`src/backends/wayland_clipboard.nim`, live-verified on the reference compositor; clipboard serving happens during the poll/dispatch loop). Per ADR-007 decision D2 (2026-12-11) Win32/Cocoa remain **unverified for now**; WebP decoding is deferred pending a vendoring/license review.
- **Visual Verification**: Automated gates verify CPU pixel framebuffers, `glGetError() == 0`, `glReadPixels`, and DOM/Widget geometry metrics, rather than an automated perceptual diff against live GPU composited desktop screenshots.

# `shapeshifter` Declarative Widget Library Specification (Flutter-Style Layer)

> **Document ID**: `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`  
> **Status**: Implemented in package baseline v0.5.1 (spec version v2.0.0 — Pure Nim Layer 2.5, 19/19 Conformance, Hybrid Dual-Authoring; post-v0.5.1 parity status tracked in §10)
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
2. **Zero Backend Changes Required**: The widget layer compiles down to the exact same `seq[InteractiveNode]` and `seq[DrawCmd]` (`cmdRect`, `cmdText`, `cmdClipPush`, `cmdClipPop`, `cmdShadow`, `cmdGradient`, `cmdImage`, `cmdPath`, `cmdLayerPush`, `cmdLayerPop`). `src/backends/` (`platform_native.nim` X11/GLX + Wayland/EGL and Win32/Cocoa adapters, legacy `platform_sdl.nim`, `render_gl.nim`, optional Vulkan subset, `font_stb.nim`/FreeType/HarfBuzz) remains agnostic to whether a screen originated from HTML or Widgets.
3. **Zero Browser / Zero WebView at Runtime**: Both authoring modes compile into the same native executable footprint (~1.22 MiB tiny / ~3.63 MiB full four-weight release; GUI showcase binaries ~3.6–4.2 MiB) with ~12–25 MB idle RAM and < 0.5% idle CPU.
4. **Zero-Bindings Frozen Conformance**: Widget layout constraints, reconciliation rules, and theme tokens are specified mathematically and verified by language-agnostic JSON conformance vectors (e.g. `spec/conformance/test_widget_layout_v1.json`, `test_widget_reconciler_v1.json`, `test_widget_events_v1.json`, `test_widget_forms_v1.json`, `test_widget_wrap_v1.json`). Nim is the only in-repo implementation per ADR-007 (non-Nim CLI targets exit 2); the vectors remain the frozen language-agnostic contract reference.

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
│  Layer 2.5: Widget Engine (`src/widgets/`, 35 modules — PURE, HEADLESS)    │
│  ├── widget_types.nim   (Immutable Widget description tree + Key/ID)       │
│  ├── constraints.nim    (Flutter BoxConstraints: minW/maxW/minH/maxH)      │
│  ├── flex_leaf.nim / flex_layout.nim / flex_layout_ext.nim (3-pass solver) │
│  ├── reconciler*.nim    (Keyed diffing preserving focus/caret/scroll/anim) │
│  ├── theme.nim/theme_ext.nim (ThemeData — CSS :root tokens + extensions)   │
│  ├── catalog*.nim       (layout, chrome, surfaces, media, icons)           │
│  ├── scroll_widgets.nim / gesture_dispatch.nim / animation.nim / navigator.nim │
│  ├── notifier.nim / semantics_widgets.nim / document_widget.nim / scope.nim│
│  └── ir_hydrate.nim     (Baked ScreenIR -> live Widget tree via widgetHint) │
└────────────────────────────────────┬───────────────────────────────────────┘
                                     │ Emits flat `seq[InteractiveNode]`
                                     ▼
┌────────────────────────────────────────────────────────────────────────────┐
│  Layer 2: Pure Core (`src/core/`, 55 modules)                              │
│  anchor_solver | i18n | interaction | text_input | virtual_list | draw_builder │
└────────────────────────────────────┬───────────────────────────────────────┘
                                     │ Emits flat `seq[DrawCmd]`
                                     ▼
┌────────────────────────────────────────────────────────────────────────────┐
│  Layer 3: Swappable Backends (`src/backends/`, 97 modules)                 │
│  platform_native (X11/Wayland/Win32/Cocoa) | platform_sdl (legacy) |       │
│  render_gl SDF/3D | render_software | render_backend + optional Vulkan 1.x |│
│  font_stb / FreeType / HarfBuzz (wired default)                            │
└────────────────────────────────────────────────────────────────────────────┘
```

### Strict Dependency Invariants (Enforced by `AGENTS.md` & `nim.cfg`)
- `src/widgets/` MAY import ONLY `src/contracts/`, `src/core/`, sibling widget modules, and pure Nim stdlib allowlists.
- `src/widgets/` MUST NEVER import `src/backends/`, SDL2, OpenGL, OS APIs, or `importc`.
- Every module in `src/widgets/` MUST stay within the **350 LOC** soft guideline (audit note above 350) and the **450 LOC** hard audit ceiling (raw or include-expanded; see `docs/03` §3) and compile with **0 warnings under the `nim.cfg` `--warningAsError:<Name>:on` promotions and `--mm:orc`**.
- All numeric fields use fixed-width primitives (`float32`, `int32`, `uint8`, `bool`) for cross-language numeric parity.

---

## 3. The Flutter Box-Constraint Layout Protocol

To achieve predictable O(N) single-pass layout across every target language without CSS reflow complexity, `src/widgets/constraints.nim` and `src/widgets/flex_layout.nim` implement Flutter's exact three-step rule:

> **1. Constraints go down. 2. Sizes go up. 3. Parent sets position.**

### 3.1 Core Layout Contracts (`src/widgets/constraints.nim`)

```nim
const
  Unbounded* = 1.0e9'f32  # Avoids NaN/Inf edge cases in fixed-width contracts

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
    wkBakedView
    wkCustomViewport
    wkScene2D
    wkScene3D
    wkTable
    wkTextArea
    wkRichText
    wkRadio
    wkSelect
    wkSlider
    wkWrap
    wkPositioned
    wkConstrainedBox
    wkAspectRatio
    wkFittedBox
    wkFractionallySized
    wkOverflowBox
    wkIntrinsicWidth
    wkIntrinsicHeight
    wkOffstage
    wkBaseline
    wkListView
    wkGridView
    wkPageView
    wkSingleChildScroll
    wkGestureDetector
    wkAbsorbPointer
    wkIgnorePointer
    wkMouseRegion
    wkFocusScope
    wkAnimatedBuilder
    wkAnimatedContainer
    wkAnimatedSwitcher
    wkNavigator
    wkDialog
    wkBottomSheet
    wkPopupMenu
    wkTooltip
    wkAppBar
    wkTabBar
    wkTabView
    wkSwitch
    wkChip
    wkProgress
    wkListTile
    wkCard
    wkExpansionTile
    wkAvatar
    wkBadge
    wkStepper
    wkDatePicker
    wkTimePicker
    wkSelectableText
    wkTextField
    wkImage
    wkSemantics
    wkSnapshot
    wkIcon
    wkDocument
    wkTerminal

  TabGroupStyle* = enum          # wkTabBar presets
    tgTabs      # tabBar (underline indicator)
    tgNavBar    # navigationBar
    tgNavRail   # navigationRail
    tgSegmented # segmented (joined corners)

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
    accentColor*: Color       # wkCheckbox / wkListView scrollbar
    listItemCount*: int32     # wkListView / wkGridView / wkPageView
    listRowHeight*: float32   # wkListView / wkGridView
    sliderMin*, sliderMax*, sliderStep*, sliderValue*: float32
    isRange*: bool            # wkSlider dual-thumb mode (rangeSlider)
    rangeLo*, rangeHi*: float32
    iconSpec*: IconSpec       # wkIcon / wkButton icon payload
    iconSize*: float32        # wkIcon size; wkButton icon-only size
    iconOnly*: bool           # wkButton square icon-only mode (iconButton)
    hasTabSel*: bool          # wkTabBar / wkTabView selected index present
    tabSel*: int32
    tabStyle*: TabGroupStyle  # wkTabBar visual/layout preset
    bakedScreenId*: string    # wkBakedView (references loaded ScreenIR)
    scene2d*: Scene2D         # wkScene2D
    scene3d*: Scene3D         # wkScene3D
    clipChildren*: bool
    children*: seq[Widget]
```
(Field list abbreviated; `src/widgets/widget_types.nim` is canonical. `tools/audit/audit.nim` fails the gate if any `wk*` kind above is missing from this document.)

**Canonical widget kinds and presets (2026-12-16 consolidation).** The enum above is the complete list of 75 canonical `WidgetKind` variants; duplicate kinds were folded into these canonical hosts and their constructors kept as thin presets:
- `wkTextInput` <- `searchBar(...)` (placeholder/text input preset).
- `wkSlider` <- `rangeSlider(...)` (`isRange = true`, dual-thumb mode; `form.isRange` at node level).
- `wkListView` <- `virtualList(...)` (vertical/clamping `listView` preset).
- `wkPageView` <- `carousel(...)` (horizontal/clamping `pageView` preset, no border surface).
- `wkButton` <- `iconButton(...)` / `fallbackIconButton(...)` (`iconOnly = true`, 48px intrinsic square, requires `semanticLabel`); `buttonWithIcon(...)` adds a leading vector icon.
- `wkTabBar` <- `navigationBar(...)` (`tgNavBar`), `navigationRail(...)` (`tgNavRail`), `segmented(...)` (`tgSegmented`); `tabBar(...)` uses `tgTabs` and the active underline. All four share role="tab" buttons, retained selection (`tabIndex`), and `:tab:`/`:opt:` targeting.
- `wkAnimatedContainer` <- `animatedOpacity(...)` (opacity-only alias of the container animation).
Supporting contract/parity enums: `bfFill`, `bfContain`, `bfCover`, `bfFitWidth`, `bfFitHeight`, `bfNoneFit`, `bfScaleDown`, `spClamping`, `spBouncing`, `spNeverScroll`, `axVertical`, `axHorizontal`, `arSlider`, `arSwitch`, `arProgress`, `arTab`, `arImage`, `caaBaseline`, `evTap`, `evDoubleTap`, `evLongPress`, `evPanStart`, `evPanUpdate`, `evPanEnd`, `evScaleUpdate`, `evPointerMove`, `evPointerCancel`, `nkSwitch`, `nkProgress`, `nkIcon`, `nkDocument`, `nkTerminal` (ADR-019). These kinds are layered on the same `InteractiveNode`/`DrawCmd` engine.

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
| **Interactive** | `button(id, text, i18nKey, variant)` (icon-only alias `iconButton(...)`), `textInput(id, text, placeholder, placeholderI18nKey)` (alias `searchBar(...)`), `checkbox(id, checked, label)` | `interaction.nim` (`:hover`/`:active`/`:focus` + `Tab` navigation), `text_input.nim` (UTF-8 runes, selection, IME, clipboard) |
| **Dynamic Data** | `listView(id, itemCount, rowHeight)` (alias `virtualList(...)`) | `virtual_list.nim` O(visible) clipped rows + proportional scrollbar (`listRows` keyed lookup) |
| **Hybrid Bridges** | `bakedView(id, bakedScreenId)` & `mountWidgetsInViewport(screen, viewportId, root, ...)` | Seamless bidirectional nesting between `.ssir.json` HTML layouts and Flutter-style widgets |
| **Scenes & Custom Paint** | `scene2dView(id, scene)`, `scene3dView(id, scene)`, `customViewport(id, ...)` | `wkScene2D`/`wkScene3D`/`wkCustomViewport` emit `nkViewport` nodes carrying `Scene2D`/`Scene3D`; rendered by `draw_builder.nim` dual overlay pass + `render_gl_3d.nim` / software rasterizer |
| **Tables & Rich Forms (Phase 16)** | `table(id, columns, rows, ...)`, `textArea(id, text, ...)`, `richText(id, spans)`, `radio(id, checked, label, group)`, `select(id, options, selectedIndex)`, `slider(id, min, max, step, value)` | Emit `nkTable`/`nkTextArea`/`nkRichText`/`nkRadio`/`nkSelect`/`nkSlider`; core behavior unchanged (`widgets_table.nim`, `widgets_forms.nim`, `multiline_text.nim`, `rich_text.nim`). Retained state across rebuilds: table rows/sort/scroll/selection, textarea text/caret/undo+redo stacks, radio checked, select index, slider value |

### 5.1 Phase 16 Leaf Intrinsic-Size Formulas (Normative)

All sizes are then clamped by the incoming `BoxConstraints` via `constrain(...)`; `pad = styleNormal.padding`, `fs = styleNormal.fontSize or 14`, `lh = styleNormal.lineHeight or fs * 1.25`, text widths via the injected `TextMeasurer`:

- `wkRadio`: identical to `wkCheckbox` — `w = 28 + measure(label) + pad.left + pad.right`, `h = max(24, lh + pad.top + pad.bottom)`.
- `wkSelect`: `w = max(120, maxOptionMeasure + pad.left + pad.right + 28)`, `h = fixedH if explicit else 34`. Emitted `node.text`/`displayText` = `options[selectedIndex]` when in range, else the widget `text`.
- `wkSlider`: `w = fixedW if explicit else (200 if isRange else 180)`, `h = fixedH if explicit else 28`. Emitted value is clamped to `[sliderMin, sliderMax]` (with `sliderMax` lifted to at least `sliderMin + 0.0001`); `rangeSlider(...)` sets `isRange = true` and uses `rangeLo`/`rangeHi`. `iconButton(...)` is a `wkButton` with `iconOnly = true` and intrinsic square size `max(48, iconSize)`; `wkTabBar` presets set `TabGroupStyle` and share one retained/restyle path.
- `wkTextArea`: `w = bounded ? maxW : 280`, `h = fixedH if explicit else 120`.
- `wkRichText`: `w = sum(measure(resolvedSpanText)) + pad.left + pad.right`, `h = lh + pad.top + pad.bottom`. Span `i18nKey`s resolve through the same 5-step i18n fallback as labels.
- `wkTable`: `w = bounded ? maxW : sum(max(1, column.width))`, `h = headerHeight + rowCount * rowHeight` (then constraint-clamped). Rows come from `TableSpec.initialRows`; a changed rows prop replaces retained rows and resets sort, an unchanged prop preserves retained rows/sort/scroll/selection.

Golden vectors: `spec/conformance/test_widget_forms_v1.json` (layout rects + emitted node kinds/payloads).

### 5.2 `wkWrap` Flow Layout (Phase 17, Normative)

Golden vectors: `spec/conformance/test_widget_wrap_v1.json`. Children are laid out loose against the deflated inner constraints, then packed greedily into lines along the horizontal main axis: a child joins the current line when `lineMain + gap + childW <= innerMaxW` (bounded widths only; unbounded width never wraps). Line cross size is the max child height on the line; lines stack with `gap` between them. Container width is `min(innerMaxW, maxLineMain)` when bounded (constraint-clamped, so tight parents still stretch), else `maxLineMain`; height is the sum of line crosses plus inter-line gaps. `mainAlign` distributes per-line leftover exactly like flex (start/center/end/spaceBetween/spaceAround/spaceEvenly); `crossAlign` offsets children within their line (`caaStretch` behaves as start — children are not re-laid-out). `spacer()` is sugar for `expanded(flex = 1, child = sizedBox())`.

`wkText` with `wrapText = true` (Phase 17) word-wraps via `core/multiline_text.wrapTextLines` when its width is bounded: height becomes `lineCount * lineHeight + vertical padding` at full constrained width, and `draw_builder` emits one `cmdText` per wrapped line (gated by the runtime-only `InteractiveNode.wrappedText` flag). Unbounded or `wrapText = false` keeps the single-line intrinsic size and overflow-policy fitting. Baseline alignment (ADR-016): `TextMetricsMeasurer` is threaded through `layoutWidgetTree(metrics=...)`, `reconcileAndLayout(metrics=...)`, and `mountWidgetsInViewport(metrics=...)`; when omitted `flex_leaf.baselineOf` uses deterministic Inter-like EM proportions. `wkBaseline` applies its padding consistently with `baselineOf` (AUDIT WF-12 fixed).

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

## 8. Frozen Conformance Suite (Zero Bindings; Nim-Only Repo Target)

shapeshifter is **Nim-only** (ADR-007, superseding ADR-003): no `-rust`/`-go`/`-odin`/`-zig`/`-py` targets exist or are planned in this repository. Widget layout constraints, reconciliation rules, and event routing are nevertheless specified mathematically and verified by language-agnostic golden JSON suites in `spec/conformance/` (retained as the frozen contract reference for any future external port):

1. **`spec/conformance/test_widget_layout_v1.json`**: `BoxConstraints` clamping, `Row`/`Column` with `gap`, `Expanded` flex ratios (`1:2:1`), `CrossAxisAlignment` (`start`, `center`, `end`, `stretch`), `MainAxisAlignment` (`spaceBetween`, `spaceEvenly`), `Padding`, `Stack` Z-ordering, intrinsic text sizing via the deterministic mock `TextMeasurer` (`runeLen * fontSize * 0.5`), and `BakedView` coordinate offsetting.
2. **`spec/conformance/test_widget_reconciler_v1.json`**: rebuilding a tree while a `TextInput` holds UTF-8 text `"ação"` with `caretRuneIdx = 3`, `selectionAnchor = 1`, and `VirtualList` at `scrollY = 420.0`: asserts retained state survives rebuild when `id` matches, and is cleanly swept + blurred when removed.
3. **`spec/conformance/test_widget_events_v1.json`** (ADR-008 router priority/wildcards), **`test_widget_forms_v1.json`** (forms/table intrinsic layout), **`test_widget_wrap_v1.json`** (`wkWrap` greedy flow), and 13 engine suites make up the 19 total suites (see `docs/11_TESTING_AND_CONFORMANCE.md`).

### Nim Idioms Used (Single Implementation)

| Concept | Nim implementation |
| :--- | :--- |
| Widget Tree | Value `object` + `seq[Widget]` (`src/widgets/widget_types.nim`) |
| Retained State | `Table[string, RetainedWidgetState]` (`reconcileAndLayout`) |
| Strict Check | per-warning `--warningAsError:<Name>:on` in `nim.cfg` |
| Conformance runner | `tests/test_conformance.nim` (`nimble conformance`, 19/19 suites) |

---

## 9. Incremental Implementation Roadmap & Acceptance Gates

| Step | Deliverables | Acceptance Gate |
| :--- | :--- | :--- |
| **W1: Constraints & Flex Solver** | `src/widgets/constraints.nim`, `src/widgets/widget_types.nim`, `src/widgets/flex_layout.nim` | 100% pass on `spec/conformance/test_widget_layout_v1.json`; 0 warnings; < 350 LOC/file |
| **W2: Keyed Reconciler & Hybrid Bridges** | `src/widgets/reconciler.nim` (`BakedView` + `ViewportMount` + state retention/sweep) | 100% pass on `spec/conformance/test_widget_reconciler_v1.json`; zero loss of UTF-8 caret/selection/scroll on rebuild |
| **W3: Theme & Standard Catalog** | `src/widgets/theme.nim`, `src/widgets/catalog.nim` (`Scaffold`, `Row`, `Column`, `Expanded`, `Button`, `TextInput`, `Checkbox`, `VirtualList`) | Headless unit tests confirm full i18n fallback, pluralization, and `opEllipsis`/`opShrinkToFit` parity |
| **W4: Hybrid Demo & Footprint Check** | Demo screen combining a baked `.ssir.json` shell with a live Flutter-style dynamic widget panel mounted in `data-viewport` | `nimble gate` 100% green, 0 warnings; stripped `-nim` tiny release `<= 2,000,000 B` (~1.22 MiB; `nimble check_size`), full four-weight `nimble release` `<= 4 MiB` (~3.63 MiB), idle RAM < 22 MB, idle CPU < 0.5% |

---

## 10. Theme Parity, 2D/3D Engine Parity & Current Limitations

### Implemented Extensions (Post-W4 Parity)
1. **Dual Light & Dark CSS Token Extraction & Runtime Reskinning**:
   - `tools/extractor/cdp_scripts_widgets.nim` extracts defined CSS custom properties cleanly (`--bg-app`/`--ss-bg-app`, `--bg-surface`/`--ss-bg-surface`, `--bg-elevated`/`--ss-bg-elevated`, `--border`/`--ss-border`, `--text-main`/`--ss-text-primary`, `--text-muted`/`--ss-text-muted`, `--accent`/`--ss-accent`, `--accent-hover`/`--ss-accent-hover`, `--accent-active`/`--ss-accent-active`, `--ss-selection-color`, typography, and radius) only for variables explicitly present in CSS so omitted `:root[data-theme="light"]` tokens inherit cleanly from `defaultLightTheme()` instead of leaking dark defaults.
   - `src/widgets/theme.nim` (`applyThemeToScreen`) re-skins outer baked HTML shells, embedded `BakedView` cards, `edgeColors`, neutral gradients, `nkViewport` scrollbars, `nkTable` colors, `nkTextArea` gutters, `nkSelect` dropdown popups, `nkCheckbox`/`nkRadio`/`nkSelect`/`nkSlider`/`nkSwitch`/`nkProgress` accents, rich-text span colors + code/explicit pills (`reskinSpans`), and document style/block colors (`reskinDocStyles`/`reskinDocBlocks`), plus 3D viewport `clearColor` / `ambientColor`, when switching between Dark and Light modes (AUDIT WF-10 fixed; tests in `test_widgets_parity_g.nim`).
2. **Equal 2D & 3D Capabilities Across Chrome CLI and Widget Engine**:
   - **Chrome CLI (`tools/extractor/`)**: Elements with `data-scene2d` / `<ss-sprite>` and `data-scene3d` / `<ss-camera>` / `<ss-light>` / `<ss-mesh>` (plus `customMesh` `customVerts`/`customIndices`) extract directly into `InteractiveNode.scene2d` and `InteractiveNode.scene3d` (`spec/ir_schema_v2.json`), parsed by `src/core/ir_loader_scene.nim`.
   - **Widget Engine (`src/widgets/catalog.nim`)**: `scene2dView` and `scene3dView` mount hierarchical `Scene2D` and `Scene3D` trees inside the Flutter-style widget tree with unified rendering via `draw_builder.nim`, `emitDualScene2DOverlayCmds`, `collectScene3DViewports`, `renderScene3DSoftware`, and `Gl3DRenderer`.
   - **Complex 3D Forms (`src/core/mesh3d_forms.nim`) & GPU/CPU Shading**: Supports `g3Box`, `g3Sphere`, `g3Plane`, `g3Cylinder`, `g3Cone`, `g3Torus`, `g3Icosphere`, `g3Helix`, and wave heightfields (`buildWaveTerrainMesh` via `g3CustomMesh`) with CCW outward winding, wireframe + Blinn-Phong specular + hemisphere bounce + rim lighting (`render_gl_3d.nim`).
   - **2D Pixel, Vector & Anime Graphics (`src/core/art2d.nim`)**: Pure-Nim zlib-stored RGBA8 PNG encoder (`encodeRgbaToPngBase64`), integer-scaled pixel art animation frames (`pixel_knight_0`/`pixel_knight_1`), Cubic Bezier vector compass (`sampleCubicBezier2D`, `buildVectorCompassSprites`), and cel-shaded anime character hierarchy with timed blink, scarf flutter, and aura pulse (`buildAnimeCharacterSprites`, `stepAnimeScene2D`).

3. **Phase 16 Widget Forms/Table Catalog**: `table`, `textArea`, `richText`, `radio`, `select`, and `slider` constructors now exist in `src/widgets/catalog.nim`, emitting `nkTable`/`nkTextArea`/`nkRichText`/`nkRadio`/`nkSelect`/`nkSlider` with intrinsic layout (`flex_leaf.nim`, §5.1 formulas) and retained state (table rows/sort/scroll/selection, textarea undo/redo stacks, radio checked, select index, slider value). Golden vectors: `spec/conformance/test_widget_forms_v1.json`; retention scenario: `testWidgetFormsCatalogRetention` in `tests/test_widgets.nim`. The Hybrid demo mounts a live forms panel (`wRadioNormal`/`wRadioUrgent`/`wPriority`/`wSlider`/`wNotes`).

4. **Monospace Slot & Measurer Extension (ADR-018)**: `TextMeasurer` carries a trailing `mono: bool = false`, `VisualStyle.monospace` flows through textarea caret/wrap/click math and every `cmdText` emission site (golden path, decorated segments, gutter digits, placeholder), code spans/document code blocks measure with `mono = true`, `TextAreaState.wrapCacheMono` separates wrap caches, and the `textArea()` catalog constructor applies `monospace` to all four states. Additive zero-default contract change with no schema/ABI change.

### Current Limitations (Verified)
- **Image & Vector Formats**: Runtime image decoding supports **PNG, JPEG, GIF (first frame)** (`src/vendor/stb_image.h`) and **WebP** (via dynamically loaded system libwebp, degrading cleanly when absent) — no PDF, animated GIF playback (the `core/gif` decoder produces frame data), or full CSS/SVG-XML DOM rendering at runtime. Baked assets are embedded in IR via Base64; GPU image textures use trilinear mipmaps (Phase 18.2; glyph atlases stay un-mipmapped). Chrome CLI `<ss-sprite kind="image" src="...">` inlines local-file and `data:` sources at bake time (Phase 18.4, `img_sprite_N` assets); remote http(s) sources are not fetched.
- **3D Engine Scope**: Supports directional lighting, Blinn-Phong specular with PBR metallic/roughness terms (Phase 20.4), hemisphere fill, rim highlight, hierarchical node transforms, wireframe, and depth testing. Directional shadow mapping with 3x3 PCF (Phase 20.3; opt-in `castShadow`/`receiveShadow` per mesh, wireframe casters skipped) and a 4x MSAA resolve in the GL renderer (Phase 20.1) are implemented. Still absent: glTF skeletal/morph animation and spatial audio (documented non-goals).
- **2D Polygon & Blend Limits**: Ear-clipping polygon triangulation expects simple non-self-intersecting contours. `Sprite2DNode.blend` is implemented (Phase 18.1): additive = `SRC_ALPHA/ONE`, multiply = `DST_COLOR/ZERO` (alpha-composited in the software rasterizer), carried by `DrawCmd.blend` and batch-switched in `render_gl.nim`.
- **Embedded Terminal (ADR-019)**: `wkTerminal` runs a real shell inside the window via a POSIX PTY (`forkpty`, Linux/macOS/BSD) or Windows ConPTY (`CreatePseudoConsole` resolved dynamically; pre-1809 Windows and WASM render the unavailable state), both behind the same injected `TerminalPtyOps` contract. The pure VT parser subset covers incremental UTF-8 (wide/combining runes), cursor/erase/insert/delete, scroll regions, SGR 16/256/RGB, alternate screen (47/1047/1049), DEC special graphics, and OSC 0/2 titles, pinned by `spec/conformance/test_terminal_v1.json`; mouse reporting, bracketed paste, focus reporting, and Alt-key sequences are out of scope in v1, resize does not reflow scrollback, and full-screen TUIs (vim/htop) are therefore partial. Spawn is lazy on first visible mount through the app-injected `TerminalPtyOps` (no ops = no spawn), argv-array exec only. Cell geometry is measured from the monospace face (`measure(..., mono = true)`), matching the fixed-width glyphs actually drawn.
- **Platform Backend Coverage**: Native Linux X11/GLX and Wayland/EGL backends are live-tested against real compositors; `platform_win32.nim` and `platform_cocoa.nim` (including both native popup modules) are verified via ABI/compilation checks on Linux (`nimble cross_check`) and have not yet been executed on Windows or macOS hardware (Phase 19.2 CI runs them non-blocking; ADR-007 decision D2 keeps Win32/Cocoa **unverified for now**). Wayland clipboard (`wl_data_device` selection source/offer with asynchronous non-blocking queues drained from `pollEvents`), cursor shapes (`wp_cursor_shape_manager_v1`), fractional scaling (`wp_fractional_scale_manager_v1`/`wp_viewporter`), key repeat (`wl_keyboard.repeat_info`), and full `text-input-v3` (`set_surrounding_text`, change cause, content hint/purpose, delete-surrounding-text, cursor rect, preedit/commit) are implemented; X11 honestly reports `canImeSync=false` (XIM preedit/spot unsupported). Per `docs/HARDWARE_VERIFICATION.md`, external inter-client clipboard/cursor-hover checks and physical Wayland/Windows/macOS items remain open. Accessibility is a deterministic `A11yTree` plus a Linux D-Bus `Event.Object.Announcement` bridge (`a11y_linux.nim`) and a Linux AT-SPI2 accessible-object exporter (`a11y_atspi*.nim`: projection, object dispatch, registry event registration over raw libdbus); the UIA projection (`a11y_uia.nim`) is a data model only (no COM provider) and a full UIA/NSAccessibility accessible tree remains open (AUDIT BE-09).
- **Visual Verification**: Automated gates verify CPU pixel framebuffers, `glGetError() == 0`, `glReadPixels`, and DOM/Widget geometry metrics, rather than an automated perceptual diff against live GPU composited desktop screenshots.

#### Parity matrix (Phases 0-12)

Roadmap authority: `adr/ADR-012-flutter-parity-roadmap.md` (tiers A/B/C; desktop-only per ADR-007, events per ADR-008, WASM per ADR-010). **Icons landed** in ADR-013 (`wkIcon`/`wkButton`/`icon`/`iconButton`/`fallbackIcon`, `nkIcon` draw) after the original ADR-012 deferral. Status key: **Foundation** = frozen contracts/types landed; **Landed** = behavior implemented + tested; **Partial** = foundation landed but the post-v0.5.1 audit found pending wiring (see `AUDIT.md` §3.1).

| Phase | Scope | Status |
| :--- | :--- | :--- |
| 0 | ADR-012 + this parity matrix | Landed |
| 1 | Framework core: `src/widgets/scope.nim` (`InheritedScope`: theme/direction/textScale/window/generation, `themeOf`, `effectiveFontSize`, `stateKey` for new code only), reconciler `scope` trailing parameter, mount/unmount lifecycle hooks (`onMountHook`/`onUnmountHook`, fired once per retained entry), focus-scope tagging/propagation (`focusGroup` -> retained `focusGroupR` + node focusGroup, `skipFocus` honored by traversals) | Landed (theme override, `textScale` typography/measurement scaling, and `direction` RTL row/align/text mirroring consumed by reconcile; window size remains informational; focus groups/skipFocus — WF-03/WF-17 fixed) |
| 2 | Layout completion: `intrinsicWidth`/`intrinsicHeight` exported from `flex_layout_ext.nim` (leaf formulas mirror `flex_leaf`; containers sum/max children); `wkIntrinsicWidth`/`wkIntrinsicHeight` tight-axis layout; `wkConstrainedBox` min clamp; `wkAspectRatio`; `wkFractionallySized`; `wkOverflowBox`; `wkOffstage` (true = min size, no child); `wkPositioned` stack offsets; `wkFittedBox` (natural-size layout; BoxFit applied at draw time); `wkBaseline` padding-aware baseline wrapper | Landed (layout kinds + BoxFit draw wiring — WF-01 fixed; `TextMetricsMeasurer` threaded through `layoutWidgetTree`/`reconcileAndLayout`/`mountWidgetsInViewport` with EM fallback, `wkBaseline` padding matches `baselineOf` — WF-12 fixed) |
| 3 | Scroll views: `wkListView` (with `virtualList` alias), `wkGridView`, `wkPageView` (with `carousel` alias), `wkSingleChildScroll`; `spClamping`/`spBouncing`/`spNeverScroll`; `axVertical`/`axHorizontal`; `VirtualListState.scrollX`/`axisHorizontal`/`pageIndex`/`crossCount` | Landed (retained `pageIdx` read/write + page geometry for `wkPageView` (carousel alias), horizontal swipe/drag page snapping syncing `VirtualListState.pageIndex`, `spBouncing` overscroll preserved across rebuilds with unified `BounceOverscroll` ±64px envelope — WF-07 fixed) |
| 4 | Gestures & pointer: `wkGestureDetector`, `wkAbsorbPointer`, `wkIgnorePointer`, `wkMouseRegion`, `wkFocusScope`; `evTap`, `evDoubleTap`, `evLongPress`, `evPanStart`, `evPanUpdate`, `evPanEnd`, `evScaleUpdate`, `evPointerMove`, `evPointerCancel`; `UiEvent.px/py/deltaX/deltaY/scaleFactor/pointerId/pointerKind`; `UiInputState.pointerKind/pointerCount/secondX/secondY/pointerCancelled/prevMouseX/prevMouseY` | Landed (external arena members persist across press resets; multi-pointer events carry primary/secondary `pointerId` 0/1 including dual cancel and pinch scale — WF-14 fixed) |
| 5 | Animation: `wkAnimatedBuilder`, `wkAnimatedContainer` (with `animatedOpacity` alias), `wkAnimatedSwitcher`; retained `animFrom/animTo/animElapsed/animDurationR/animActive`; explicit-`dt` stepping (no wall-clock reads) | Landed (`wkAnimatedBuilder` retains controller + builder closure, re-runs the builder each reconcile with the retained curved value and steps via explicit `dt` in `syncRetainedState`; external controller snapshot changes still win — WF-05 fixed) |
| 6 | Navigation & overlays: `wkNavigator`, `wkDialog`, `wkBottomSheet`, `wkPopupMenu`, `wkTooltip`; retained `routeStack`/`routeResult` | Landed (reconciler retains overlay open ownership so dismissed overlays stay closed across rebuilds; open/close events sync retained/app state; retained `popRoute` overload sets `routeResult` separate from `AnimatedSwitcher`'s `switcherChildId` — WF-08 fixed) |
| 7 | Material/desktop catalog: `wkAppBar`, `wkTabBar` (with `navigationBar`/`navigationRail`/`segmented` presets), `wkTabView`, `wkSwitch` (`nkSwitch` drawn + toggled in core), `wkChip`, `wkProgress` (`nkProgress` drawn in core), `wkListTile`, `wkCard`, `wkExpansionTile` (retained `expanded` + clickable header/chevron), `wkAvatar`, `wkTextInput` (with `searchBar` alias), `wkSlider` (with `rangeSlider` alias), `wkBadge`, `wkStepper` (= column), `wkPageView` (with `carousel` alias), `wkDatePicker`, `wkTimePicker` | Landed (ExpansionTile retained/clickable; tabBar/tabView/navigationBar/navigationRail/segmented retain click selection and wire callbacks; write-only picker props removed — WF-06/WF-16 fixed) |
| 8 | Text & media: `wkSelectableText`, `wkTextField`, `wkImage` (`imgId`, `fit` BoxFit applied to draw rect + UV `srcRect` for all 7 modes using baked dimensions) | Landed (`catalog_media.nim`: photos keep true colors, `wkSelectableText` readOnly, textField danger errors; `wkImage.fit` applied in `draw_builder`; Vulkan 1.x subset also honors `srcRect` crops/mirroring — see `docs/06` §7) |
| 9 | Snapshot states: `wkSnapshot` (`snapKind` 0=loading, 1=data, 2=error) | Landed (`ValueNotifier` tracks dirty/generation, `SnapshotBinding` listener updates snapshot + dirty for frame loops; loading label uses i18n key `state.loading` — WF-15 fixed) |
| 10 | Data-surface completion: grid/page/carousel behaviors, `crossCount`/`crossSpacing`/`childAspect` geometry, form-surface hardening | Landed (grid payload + selection; page/carousel retained paging, horizontal geometry, swipe/drag snapping and bounce retention — WF-07 fixed) |
| 11 | Semantics & accessibility: `wkSemantics` (`semLabel/semHint/semValue` -> `a11yLabel/a11yHint/a11yValue`); roles `arSlider`, `arSwitch`, `arProgress`, `arTab`, `arImage` | Landed (`semantics_widgets.nim` + `A11yNode.hint` + all 14 explicit roles parse; `wkImage` -> `arImage`; tab role emission; raw-`wkSemantics` propagation; layout-neutral `excludeSemantics`; `expanded` fixed; a11y activation/focus-group/skipFocus traversal wired into `frame_step`; single range-slider keyboard path with low-thumb selection — WF-02/03/09/19 fixed) |
| 12 | Parity hardening: per-phase conformance suites (spec-first), docs refresh, audit drift, `nimble gate` | Landed (`tests/widget_tester.nim` `WidgetTester` harness + `describeScreenTree` inspector dump; spot conformance suites landed per phase) |

Deferred/partial notes (verified limitations, not silent gaps):

- **Baseline metrics complete (ADR-016)**: `TextMetricsMeasurer` (width/ascent/descent/capHeight/…) is threaded through `layoutWidgetTree(metrics=...)`, `reconcileAndLayout(metrics=...)`, and `mountWidgetsInViewport(metrics=...)`; `caaBaseline` rows/wraps and `wkBaseline` use `flex_leaf.baselineOf`, falling back to Inter-like EM proportions when no metrics measurer is supplied. `wkBaseline` padding is applied in layout and matches `baselineOf` (WF-12 fixed).
- **DocumentView host pipeline (WF-13)**: `widgets/document_widget.stepDocumentWidgets` bundles `updateDocumentWidget` + `collectDocumentHosts` for app frame loops; the audit showcase stores the returned `docHosts` side table and passes it to `buildFrameDrawCmds`. Retained hosts key off `docBlocksVersion`/`docStyleKey` (no per-reconcile deep seq compare), and the layout pass reuses retained `DocViewHost.view` layout instead of a throwaway `DocViewState`. Rich-text oversized-token splitting respects the enclosing `dir` (WF-18 fixed).
- **ADR-015 headless producers (WF-20) are contract-only**: `cmdLayerPush`/`cmdLayerPop`, `backdropBlurRadius`, `cmdPath.dashArray`, and `cmdPath.fillRule` are backend-ready additive contracts covered by direct `DrawCmd` vectors/tests (`test_audit_fixes.nim`, `test_vulkan_smoke.nim`); core/widget emission has no source fields for these yet, so no synthetic producers are emitted (rounded `cmdClipPush` is produced by the select popup). Treat them as backend-ready contract extensions until IR/style fields land.
- **`BoxFit` draw wiring landed (WF-01)**: `InteractiveNode.fit` (schema/loader/validator, default `fill`) flows from widget `fit` into `draw_builder`, which computes the draw rect and UV `srcRect` for all 7 `BoxFit` modes from baked `ImageAsset` dimensions (`width`/`height` or PNG/GIF/JPEG header sniff). `cmdImage.srcRect` (UV crop, negative-width mirror) is implemented in GL, software, and the Vulkan 1.x subset renderer (exact Vulkan limits in `docs/06` §7).
- **`InheritedScope` consumption**: theme override, `textScale` (widget typography/line-height/measurement scaling), and `direction` (RTL row/segmented child mirroring, `wkAlign`/`wkPositioned` x-mirroring, text alignment flip) are applied during reconcile; `winW`/`winH` remain recorded informational fields. Draw-level bidi/RTL stays driven by `ScreenIR.direction`.
- **Retained keys**: `stateKey(kindTag, id)` (`"kind/id"`) is for new code only; existing plain-id keys (e.g. `retained["inFilter"]`) remain compatible.
- Wave A tests: `tests/test_widgets_parity_a.nim` (intrinsic sizes, parity layout kinds, scope units + theme-override emission, lifecycle hooks, UTF-8 `ação`/`日本語`/`€100` intrinsics).

**Appearance overhaul (ADR-013, waves T/I/P/S/Wiring):** system-first fonts
(`backends/font_system.nim` registry + embedded Inter weights, CJK TTC via
FreeType metrics) with embedded Inter fallback; semantic icons resolved
OS-first (`backends/icon_system.nim`) with embedded vector fallback
(`core/icon_fallback.nim`, `icon`/`iconButton` in `widgets/catalog_icons.nim`,
building on the ADR-014 button icon slot; both emit the `wkIcon` / `wkButton`
widget kinds, which are additive parity kinds alongside `wkImage` and the
`nkIcon` node kind); one blue tonal token palette with
radius/type scales, focus rings, elevation shadows and WCAG contrast asserts
(`widgets/theme.nim`); all 7 `ui/*.html` showcases re-skinned geometry-preserving
with regenerated fixtures. Known limit: `letterSpacing` is honored by the GL and
software renderers and now forwarded on every core emission path (panel, text
input, textarea, rich text, forms, tables); the WASM Canvas2D host ignores it
(no ABI slot, default 0).

**Visual elegance pass (historical 2026-12-13 audit; ADR-015/016/017):** Tier-0 defects
fixed (EM-unified font scaling + TTC offsets + HiDPI advance fix, clamped
shadow integral with inset/cutout/per-corner radii, premultiplied borders,
scaled button-icon strokes, `:focus-visible` rings on all controls, AA theme
tokens with 6px desktop radii, animated indeterminate progress, theme-derived
select popup, textarea gutter clip + overflow scrollbars, datePicker cells,
hybrid idle-sleep + live animator). Tier-1 contracts landed additively:
rounded-rect clip masks, `cmdLayerPush/Pop` group opacity + backdrop blur
(GL FBO pool / software snapshots), multi-shadow + exterior outlines, Bezier
path ops with caps/joins/dashes (flattened in core), rotation transforms,
`cmdImage.srcRect`, `cmdText.fontRole`, extended cursors, pure-Nim SVG icon
parser with freedesktop theme resolution (symbolic SVGs included), light
FreeType hinting + stem darkening, banded atlas eviction, id-keyed animator
tracks, widget transitions, smooth wheel targets. Items originally listed here
as deferred (runtime HarfBuzz shaping, LCD subpixel rendering, color-emoji/
variable-font/true-italic faces, native popup windows, `wl_surface.frame` and
Wayland IME) were subsequently landed; see the text-rendering section below and
`docs/06` for current status. **Completed post-v0.5.1 audit wiring**:
BoxFit draw-time layout (WF-01), baseline metrics threading and `wkBaseline`
padding (WF-12), DocumentView host pipeline (WF-13), live
AnimatedBuilder/ExpansionTile/PageView/Carousel paging (WF-05..07),
overlay/navigator, tab/navigation, snapshot/notifier, gesture arena, and
`InheritedScope` behavior (WF-08, WF-14..17), rich-text RTL split (WF-18),
accessibility roles/activation/semantics (WF-02/03/09/19), theme reskinning of
switches/progress/rich-text spans/document styles (WF-10), Wayland
text-input-v3/key-repeat/fractional scaling/async clipboard, and X11
`canImeSync=false` honesty (BE-08/BE-10/BE-12). **Current real
deferrals/limits**: full UIA/NSAccessibility accessible trees (Linux has a
partial AT-SPI2 exporter — BE-09; UIA projection is a data model only),
Win32/Cocoa physical hardware verification (ADR-007 D2), the explicitly scoped
Vulkan 1.x subset (D32 depth buffer for 3D, but no directional shadow map,
MSAA, backface culling, or offscreen group isolation/backdrop blur; per-vertex
3D shading; hard-edged polygon rounded clips; `frEvenOdd` falls back to nonzero
— see `docs/06` §7), animated GIF playback, and dirty-rect damage tracking.
Regression coverage: `tests/test_audit_fixes.nim`.

**Text-rendering phases 1–5 (2026-12-13, closing the deferred items above):**
(1) LCD subpixel rendering — `FT_LOAD_TARGET_LCD` with RGBA coverage atlas,
dual-source GL blending when `GL_EXT_blend_func_extended` is present
(queried via `glGetStringi`; grayscale fallback otherwise), per-channel
software blending; auto-disabled above 1.5× scale. (2) HarfBuzz shaping
wired into the text measurer and both render loops (GPOS advances/offsets
when shaped glyph count equals rune count; ligature/cluster merges and
RTL-script runs keep the per-rune stb path). (3) Linear-light blending —
software renderer blends through the exact sRGB EOTF (opaque pixels
round-trip exactly; golden hashes repinned); GL fragment shaders convert
sRGB inputs to linear behind a `uLinear` uniform with `GL_SRGB8_ALPHA8`
image/layer textures, rendering into an sRGB surface FBO plus an
encode-blit final pass where the platform default framebuffer is not
sRGB-capable (e.g. Mesa Wayland), with automatic legacy fallback if FBO
allocation fails; `SHAPESHIFTER_LINEAR=0` restores the encoded pipeline.
(4) System font-render settings (`backends/font_config.nim`): fontconfig
XML (user + `/etc/fonts` base snippets) and `SHAPESHIFTER_*` env overrides
drive hint target (full/light/none), antialias, rgba order (LCD auto-on
for rgb/bgr), display gamma (scales the text coverage exponent in both
renderers), LCD filter, and stem darkening. (5) Stem darkening is set on
the FreeType modules that actually expose it (`cff`/`autofit`/`type1`/
`t1cid` — not `truetype`) and verified empirically by
`probeStemDarkening` (coverage delta at 12px; CFF/OTF faces gain ink,
TrueType native hinting legitimately reports 0, same as Cairo).
Regression coverage: `tests/test_text_phases.nim` plus LCD/HarfBuzz tests
in `tests/test_audit_fixes.nim`. Golden-pixel determinism:
`tests/conformance_golden.nim` (`spec/conformance/test_golden_pixels_v1.json`)
pins render settings (`SHAPESHIFTER_HINTING=slight`, `SHAPESHIFTER_AA=1`,
`SHAPESHIFTER_LCD=none`, `SHAPESHIFTER_GAMMA=1.0`,
`SHAPESHIFTER_LCD_FILTER=default`, `SHAPESHIFTER_STEM_DARKENING=1`) and
renders the embedded `Inter-Regular.ttf` text case through
`initFontEngine(..., useFreeType = false)` (stb_truetype fallback), keeping
`embedded_text_render` hashes independent of host FreeType/fontconfig; update
hashes only with `nimble golden_update -- --confirm` on a clean tree. Native OS
popup surfaces (`NativePopupSpec`: `xdg_popup` / `override_redirect` /
`WS_POPUP` / `NSPanel`; both popup modules are cross-checked and
runtime-unverified on physical Windows/macOS hardware — ADR-007 D2) are
implemented in `src/backends/native_popup.nim` and automatically promoted for
`select`, `popupMenu`, and `toolTip` via `src/app/native_popup_host.nim`. Full HarfBuzz
glyph-ID shaping (including ligatures/clusters and RTL runs), `FT_LOAD_COLOR`
BGRA color emoji rendering, `FT_Set_Var_Design_Coordinates` variable-font
axis support (`wght`/`ital`/`slnt`), and true italic face selection (`isItalic`)
are wired across `font_ft_hinter.nim`, `font_stb.nim`, `render_gl_text_inc.nim`,
and `render_software.nim`. Remaining residuals: Win32/Cocoa sRGB
default-framebuffer requests (linear path uses the surface-FBO route there).

---

## 11. Gesture Arena Arbitration & Architectural Lessons

1. **Deterministic Gesture Arena (`src/core/gesture_arena.nim` + `gesture_recognizers.nim`)**:
   - Competing pointer recognizers join a pointer-keyed arena in registration order; `GestureTracker` arbitrates `tap`, `longPress`, and `pan` (plus external candidates via `registerArenaMember`) through `GestureArena`.
   - `resolve(gdAccepted)` wins immediately and rejects all other members; `resolve(gdRejected)` removes the member and auto-accepts the last remaining member when the arena is closed and unheld.
   - `hold` / `release` postpone `sweep` (e.g., double-tap waiting for a second tap) while keeping arbitration 100% deterministic in headless tests.
2. **Design Principles Distilled from Flutter & egui**:
   - **Single-pass `BoxConstraints` layout** (`constraints.nim`, `flex_layout.nim`): constraints go down, sizes come up, positions are set by the parent — zero multi-pass oscillation.
   - **Retained-state keyed reconciliation** (`reconciler.nim`): immutable `Widget` trees rebuild freely while cursors, selections, scroll offsets, and animations survive across frames.
   - **Explicit `dt` & zero steady-state allocations** (`AGENTS.md` Invariant 8): `src/core/` and `src/widgets/` never read wall-clock time and reuse per-frame `DrawCmd` / `UiEvent` buffers.

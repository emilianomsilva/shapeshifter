# Supported HTML & CSS Subset (MVP v1.0.0)

This file is the **normative contract** for UI authoring (`ui/*.html`) and build-time extraction (`tools/extractor/`). Chrome/Chromium evaluates any valid CSS you use to compute layout (including CSS Grid, Flexbox, CSS variables, `calc()`, Tailwind, or utility classes), then the extractor bakes **only the computed properties listed below** into `*.ssir.json`.

Any property outside this MVP subset is ignored by the v1 extractor (or deferred to post-MVP Phases 7-12; see `docs/09_WEBVIEW_PARITY_VISION.md`).

---

## 1. Required Screen & Node Tagging Attributes

Only elements carrying one of the four structural `data-*` attributes are emitted into `nodes[]`. Untagged wrapper elements (`<div class="app-shell">`, `<div class="search-row">`, etc.) participate in Chrome's CSS Grid/Flexbox layout calculation and are stripped from the baked IR.

| HTML Attribute | IR `NodeKind` | Purpose | Interactive? |
|---|---|---|---|
| `data-panel="<id>"` | `"panel"` | Static boxes, backgrounds, headers, sidebars, status bars, static text labels | No (transparent to pointer hit-testing) |
| `data-id="<id>"` | `"button"` | Clickable buttons, tabs, toolbar actions, toggle triggers | Yes (`:hover`, `:active`, `:focus`, `evClick`) |
| `data-input="<id>"` | `"textInput"` | Single-line UTF-8 editable text field (`<input type="text">`) | Yes (`:hover`, `:focus`, caret, selection, clipboard, `evChange`, `evSubmit`) |
| `data-viewport="<id>"` | `"viewport"` | Dynamic scrollable region owned by the app (`VirtualList`, 2D canvas, tree) | Yes (wheel scroll, row click `evListSelect`, scrollbar) |

### Screen-Level Metadata Attributes

| Element & Attribute | IR Field | Fallback if Omitted |
|---|---|---|
| `<body data-screen="main">` | `screenId` | Input HTML filename stem (e.g., `main`) |
| `<html dir="ltr" \| "rtl">` | `direction` | `"ltr"` |
| `<title>...</title>` | `title` | `""` |
| `<title data-i18n="app.title">` | `titleI18nKey` | `""` |
| `body { min-width; min-height; }` | `minWindowW`, `minWindowH` | `320`, `240` |

### Node-Level Modifier Attributes

| Attribute | Applies To | IR Field | Valid Values & Default |
|---|---|---|---|
| `data-i18n="<key>"` | `panel`, `button` | `i18nKey` | Key from `locales/*.json`; default `""` |
| `data-i18n-placeholder="<key>"` | `textInput` | `placeholderI18nKey` | Key from `locales/*.json`; default `""` |
| `data-overflow="..."` | `panel`, `button`, `textInput` | `overflowPolicy` | `"ellipsis"`, `"clip"`, `"shrink"` (normalized to `"shrinkToFit"`). Defaults: `"ellipsis"` for `panel`/`button`, `"clip"` for `textInput`. |
| `data-min-font-size="<px>"` | `panel`, `button` | `minFontSize` | Positive float in logical px; default `10.0`. |
| `data-valign="..."` | `panel`, `button`, `textInput` | `textVAlign` | `"top"`, `"center"`. Defaults: `"center"` for `button`/`textInput` and flex-centered panels; `"top"` for block panels. |
| `disabled` (standard HTML attr) | `button`, `textInput` | `disabled` | `true` if attribute present, else `false`. |
| `hidden` or `display: none` or `visibility: hidden` | All | `visible` | `false` if hidden, else `true`. |

### ID Naming Rules

- Every node ID MUST be non-empty and match `^[A-Za-z_][A-Za-z0-9_.-]*$`.
- Every node ID MUST be unique within a screen. Duplicate IDs fail `shapeshifter validate` with exit code 1.
- Never place two structural tags (e.g., both `data-panel` and `data-id`) on the same HTML element; the extractor rejects ambiguous elements with an explicit error.

---

## 2. Supported CSS Properties (1:1 Mapped to IR v1)

### 2.1 Layout Properties (Evaluated by Chrome at Build Time)

Chrome computes exact `getBoundingClientRect()` geometry at `R1` (default `1000x700`) and `R2` (default `1200x800`), then `anchor_infer.nim` infers linear anchors `(ax, ay, aw, ah)`. Therefore, **any standard CSS layout system** works during authoring as long as geometry scales linearly with window width and height:

- `display: grid`, `grid-template-columns`, `grid-template-rows`, `grid-column`, `grid-row`, `gap`
- `display: flex`, `flex-direction`, `flex`, `flex-grow`, `flex-shrink`, `justify-content`, `align-items`, `gap`
- `position: relative | absolute | fixed`, `top`, `right`, `bottom`, `left`
- `width`, `height`, `min-width`, `min-height`, `margin`, `box-sizing: border-box`
- CSS custom properties (`:root { --accent: #3b82f6; }`) and `calc(...)`
- `overflow: hidden | clip | scroll | auto` (sets `parentClipId` on tagged descendants)

**Important layout rule**: Avoid `@media` breakpoint jumps between `R1` (`1000x700`) and `R2` (`1200x800`), because linear anchor inference assumes continuous linear scaling between `R1` and `R2`. Breakpoint reflow is a Phase 10 feature.

### 2.2 Visual & Typography Properties (Extracted Per State)

| CSS Property | IR `VisualStyle` Field | Extraction & Normalization Rule |
|---|---|---|
| `background-color` | `bgColor` | Computed `rgb()`/`rgba()` parsed to `{r,g,b,a}` in `0..255`. `transparent` -> `{0,0,0,0}`. |
| `border-top-color` | `borderColor` | Uniform border color for MVP (`border: Wpx solid C`). |
| `border-top-width` | `borderWidth` | Parsed float in logical px (`>= 0`). If `border-top-style == "none"`, forced to `0.0`. |
| `border-top-left-radius` | `radius` | Uniform corner radius in logical px (`>= 0`). |
| `color` | `textColor` | Computed `rgb()`/`rgba()`. |
| `font-size` | `fontSize` | Computed px float (`> 0`). |
| `line-height` | `lineHeight` | Computed px float. If Chrome returns `"normal"`, normalized to `fontSize * 1.2`. |
| `font-weight` | `fontWeight` | Parsed integer `100..900` (`normal` -> `400`, `bold` -> `700`). MVP font atlas maps `< 600` to Regular and `>= 600` to Bold. |
| `opacity` | `opacity` | Float clamped to `0.0 .. 1.0`. Multiplies fill, border, and text alpha during draw emission. |
| `padding-top`, `padding-right`, `padding-bottom`, `padding-left` | `padding` | Parsed `EdgeInsets` in logical px (`>= 0`). |
| `text-align` | `textAlign` | `left`/`start` -> `"left"`, `center` -> `"center"`, `right`/`end` -> `"right"`. |
| `cursor` | `node.cursor` | `"pointer"` -> `"pointer"`, `"text"` -> `"text"`, everything else -> `"default"`. |
| `::placeholder { color }` | `node.placeholderColor` | Extracted on `textInput` via `getComputedStyle(el, "::placeholder").color`; defaults to `{140, 153, 176, 255}`. |

### 2.3 Custom CSS Properties (`--ss-*`) for Native Widget Styling

Standard CSS does not expose reliable `getComputedStyle` values for native selection tint or `VirtualList` rows. `shapeshifter` defines six explicit CSS custom properties (inheritable from `:root` or overridden per element):

| Custom Property | Applies To | IR Field | Default Value |
|---|---|---|---|
| `--ss-selection-color` | `textInput` | `styleFocus.selectionColor` | `rgba(51, 122, 255, 0.43)` (`{51,122,255,110}`) |
| `--ss-row-height` | `viewport` | `viewport.rowHeight` | `32.0` (px) |
| `--ss-row-padding-x` | `viewport` | `viewport.rowPaddingX` | `12.0` (px) |
| `--ss-row-hover` | `viewport` | `viewport.rowHoverColor` | `rgba(30, 38, 54, 1.0)` (`{30,38,54,255}`) |
| `--ss-row-selected` | `viewport` | `viewport.rowSelectedColor` | `rgba(36, 52, 82, 1.0)` (`{36,52,82,255}`) |
| `--ss-scrollbar-thumb` | `viewport` | `viewport.scrollbarThumbColor` | `rgba(140, 153, 176, 0.45)` (`{140,153,176,115}`) |

---

## 3. Supported Pseudo-Classes

Pseudo-class rules MUST be written directly on the tagged element (e.g., `.btn:hover`, `.text-input:focus`), not on an untagged child `<span>`.

| Pseudo-State | CDP `CSS.forcePseudoState` Argument | Extracted On | Target IR Field |
|---|---|---|---|
| Normal | `[]` | All nodes | `styleNormal` |
| Hover | `["hover"]` | `button`, `textInput` | `styleHover` |
| Active | `["hover", "active"]` | `button` | `styleActive` |
| Focus | `["focus"]` | `textInput`, `button` | `styleFocus` |

Note: Active forces `["hover", "active"]` together because a real desktop pointer press always hovers the target simultaneously.

---

## 4. Text Extraction Rules

- For `panel` and `button`: the extractor extracts **direct text** of the element (whitespace-collapsed via `textContent.trim()` only if the element has no tagged descendant elements; container panels that wrap child tagged nodes emit `text: ""` so child labels are not duplicated onto the parent panel!).
- For `textInput`: `text` is read from `el.value`, and `placeholder` is read from `el.placeholder`.
- For `viewport`: `text` is always `""` (rows are supplied dynamically at runtime by the application).

---

## 5. Phase 7 Rich Visuals & Media (IR v2.0.0) & Post-Phase-7 Roadmap

Phase 7 extends the extractor (`2.0.0`, while staying 100% backward-compatible with `1.0.0`) with:

- **Per-side borders & per-corner radii**: `border-top/right/bottom/left-width`, `border-top/right/bottom/left-color`, and `border-*-radius` extract directly into `edgeWidths`, `edgeColors`, and `radii`.
- **Drop shadows**: Single/first `box-shadow` layer extracts into `VisualStyle.shadow` (`offsetX`, `offsetY`, `blurRadius`, `spreadRadius`, `color`, `inset`) rendered via analytical Gaussian SDF `cmdShadow`.
- **Gradients**: `background-image: linear-gradient(...)` and `radial-gradient(...)` extract into `VisualStyle.gradient` (`kind`, `angleDeg`, `cx`, `cy`, `stops[]`) rendered via `cmdGradient`.
- **Images**: `<img data-panel="...">` or `background-image: url(...)` (PNG/JPEG/WebP, data URI, or local relative file) extracts into `ScreenIR.images[]` as base64 PNG/JPEG decoded via `vendor/stb_image.h` and emitted as `cmdImage`.
- **Baked vector `<svg>`**: Inline `<svg>` shapes (`<path>`, `<circle>`, `<rect>`, `<line>`, `<polygon>`, `<polyline>`, `<ellipse>`) inside a tagged element are flattened at build time into `InteractiveNode.svgPaths[]` (emitted as `cmdPath`, scaled smoothly with node bounds).
- **Custom scrollbars**: `--ss-scrollbar-track`, `--ss-scrollbar-width`, `--ss-scrollbar-radius` customize `VirtualList` tracks and thumbs.

## 6. Phase 8 CSS Transitions, Keyframes, 2D Transforms & Overlays (IR v2.0.0)

Phase 8 extends IR v2.0.0 backward-compatibly with deterministic motion and z-layer overlay management:

- **CSS Transitions (`transitions[]`)**: `transition-property` (`all`, `background-color`, `border-color`, `color`, `opacity`, `transform`, `border-radius`, `box-shadow`), `transition-duration`, `transition-delay`, and `transition-timing-function` (`ease`, `linear`, `ease-in`, `ease-out`, `ease-in-out`, `cubic-bezier(x1,y1,x2,y2)`) interpolate smoothly per `dt` tick with mid-flight retargeting.
- **Keyframe Animations (`animations[]`, `node.animation`)**: `@keyframes` rules (`from`/`to`/percentage stops for `background-color`, `border-color`, `color`, `opacity`, `transform`, `border-radius`) alongside `animation-duration`, `animation-delay`, `animation-iteration-count` (`infinite` baked as `-1.0`), `animation-direction`, `animation-fill-mode`, `animation-timing-function`, and `animation-play-state`.
- **2D Transforms (`VisualStyle.transform`)**: `transform: translate(...)`, `translateX(...)`, `translateY(...)`, `scale(...)`, `scaleX(...)`, `scaleY(...)` bake into `Transform2D` (`translateX`, `translateY`, `scaleX`, `scaleY`) and cascade cleanly to `parentId` descendants.
- **Overlays (`data-overlay` & `node.overlay`)**:
  - `data-overlay="modal" | "drawer" | "popover" | "tooltip"` creates z-layered overlay groups encompassing all `parentId` descendants.
  - `data-overlay-open="false"` starts the overlay closed at runtime while letting Chrome lay out its open reference geometry.
  - `[data-overlay-state="closed"]` CSS rule (or automatic edge/scale defaults) defines the closed transition target (`closedTransform`, opacity `0`).
  - Optional `--ss-backdrop-color`, `data-overlay-trigger="<id>"`, `data-close-outside="true|false"`, `data-close-esc="true|false"`, `data-trap-focus="true|false"`.
  - Clicking outside a blocking overlay/popover closes it and consumes the click; `Escape` closes the top overlay and restores focus; `Tab`/`Shift+Tab` is trapped inside active `trapFocus` overlays.

## 7. Phase 9 Rich Typography, Multi-Line Text & Full BiDi/i18n (IR v2.0.0)

Phase 9 extends IR v2.0.0 backward-compatibly with:

- **Multi-Line Text Editor (`<textarea>`, `kind: "textArea"`)**: Supports soft word-wrap (`data-word-wrap="true|false"`), line numbers (`data-line-numbers="true|false"`), vertical & horizontal scrolling, `--ss-gutter-width`, `--ss-gutter-bg`, `--ss-gutter-color`, Undo/Redo (`Ctrl+Z`, `Ctrl+Y`/`Ctrl+Shift+Z`), `Up`/`Down`/`Ctrl+Left`/`Right`, and double/triple-click word/line selection.
- **Rich Inline Spans (`data-rich`, `kind: "richText"`)**: Extracts inline `<b>`/`<strong>`, `<i>`/`<em>`, `<code>`, and `<a href="...">` spans (`spans[]`) with computed colors, backgrounds, wrapping, and clickable `evLinkClick` hit regions.
- **UAX #29 Grapheme Clusters & UAX #9 BiDi / RTL Mirroring**: Caret navigation respects combining diacritics, ZWJ emoji sequences, and regional indicators; UAX #9 reorders mixed LTR/RTL runs & mirrors directional brackets; runtime switching to an `rtl` locale catalog automatically mirrors anchors horizontally.
- **CLDR Cardinal Plurals**: Runtime `locales/*.json` catalogs support full CLDR `zero`, `one`, `two`, `few`, `many`, `other` plural keys.

## 8. Phase 10 Hybrid Dynamic Layout Engine: Runtime Flexbox, Grid & Breakpoints (IR v2.0.0)

Phase 10 extends IR v2.0.0 so UI containers marked with `data-layout="flex"` or `data-layout="grid"` perform true runtime CSS reflow inside the pure-Nim binary whenever children show/hide, expand/collapse (accordions), wrap (dynamic tag chips), or cross `@media` viewport breakpoints:

- **Runtime Flexbox (`layout.mode: "flex"`)**: `flex-direction` (`row`, `row-reverse`, `column`, `column-reverse`), `flex-wrap` (`nowrap`, `wrap`), `justify-content`, `align-items`, `row-gap`/`column-gap`, `flex-grow`, `flex-shrink`, `flex-basis`, `order`, `min-width`/`min-height`/`max-width`/`max-height`, and content-driven `autoHeight` expansion pushing downstream siblings.
- **Runtime CSS Grid (`layout.mode: "grid"`)**: `grid-template-columns` / `grid-template-rows` supporting `px`, `fr`, `auto`, and `%` tracks, explicit `colSpan`/`rowSpan`, and `gap`.
- **Responsive `@media` Viewport Breakpoints (`breakpoints[]`)**: `(min-width)`, `(max-width)`, `(min-height)`, and `(max-height)` CSS rules automatically override `visible`, `flexDirection`, `flexWrap`, `gridCols`, `rowGap`/`columnGap`, `basis`, and `grow` on live window resize without invoking Chrome.

### Still Deferred to Phases 11–12

| Feature | Status | Target Phase |
|---|---|---|
| Native OS file dialogs / tray / accessibility / zero-DLL backends | SDL2 + OpenGL | Phase 11 |
| Native `<select>`, `<input type="date">`, `<table>`, `data-bind` | Build via `button` + `viewport` | Phase 12 |

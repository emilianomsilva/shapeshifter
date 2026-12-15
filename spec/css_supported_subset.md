# Supported HTML & CSS Subset (IR v1 + v2)

This file is the **normative authoring contract** for UI screens (`ui/*.html`) and build-time extraction (`tools/extractor/`). Chrome/Chromium evaluates any valid CSS you use to compute layout (including CSS Grid, Flexbox, CSS variables, `calc()`, Tailwind, or utility classes), then the extractor bakes **the computed properties listed below** into `*.ssir.json` (schema v2.0.0, backward-compatible with v1.0.0).

Properties outside this subset are either ignored with an `EXTRACT WARNING:` on stderr or documented as explicit non-support at the end of this file.

---

## 1. Required Screen & Node Tagging Attributes

Only elements carrying one of the structural `data-*` attributes (or scene tags) are emitted into `nodes[]`. Untagged wrappers participate in Chrome layout and are stripped from the baked IR.

| HTML Attribute | IR `NodeKind` | Purpose | Interactive? |
|---|---|---|---|
| `data-panel="<id>"` | `"panel"` (auto-promoted to `"richText"` when it contains `b/strong/i/em/code/a` and no tagged descendants) | Static boxes, backgrounds, headers, sidebars, status bars, static text | No (transparent to pointer hit-testing) |
| `data-id="<id>"` | `"button"` | Clickable buttons, tabs, toolbar actions, toggle triggers | Yes (`:hover`, `:active`, `:focus`, `evClick`) |
| `data-input="<id>"` | `"textInput"` (or `"textArea"` on `<textarea>`) | Single-line UTF-8 editable text field (`<input type="text">`) | Yes (`:hover`, `:focus`, caret, selection, clipboard, `evChange`, `evSubmit`) |
| `data-textarea="<id>"` | `"textArea"` | Multi-line editor with optional line numbers/gutter/undo-redo | Yes |
| `data-rich="<id>"` | `"richText"` | Inline rich spans (`<b>`, `<i>`, `<code>`, `<a href>`) | Links emit `evLinkClick` |
| `data-table="<id>"` | `"table"` | Formatted sortable table (`<thead>/<tbody>`, columns, rows) | Yes (sort/select/scroll) |
| `data-checkbox="<id>"` | `"checkbox"` | Checkbox (label via `data-label`/text, `checked`) | Yes |
| `data-radio="<id>"` | `"radio"` | Radio button (group via `name`/`data-group`) | Yes |
| `data-select="<id>"` | `"select"` | Dropdown select with `<option>` list | Yes (popup) |
| `data-slider="<id>"` | `"slider"` | Range slider (`min`, `max`, `step`, `value`) | Yes |
| `data-viewport="<id>"` | `"viewport"` | Dynamic scrollable region (`VirtualList`, custom canvas/tree) | Yes (wheel scroll, row click `evListSelect`, scrollbar) |
| `data-scene2d="<id>"` / `<ss-sprite>` children | `"viewport"` + `scene2d` | Declarative 2D scene graph (PixiJS-style) | Canvas/hit-test per scene |
| `data-scene3d` / `<ss-camera>`, `<ss-light>`, `<ss-mesh>` | `"viewport"` + `scene3d` | Declarative 3D scene graph (Three.js-style) | Canvas/3D viewport |

Headless/declarative node kinds `switch`, `progress`, `icon`, `document` (plus all the above) exist in the IR schema and widget layer (`docs/13`); HTML extraction reaches `progress`/`document` through `widgetHint` (e.g. `data-widget="document"`, `<progress>`/`role="progressbar"` with a tagged element) and hydrates them via `hydrateWidgetTree`.

### Screen-Level Metadata Attributes

| Element & Attribute | IR Field | Fallback if Omitted |
|---|---|---|
| `<body data-screen="main">` | `screenId` | Input HTML filename stem |
| `<html dir="ltr" \| "rtl">` | `direction` | `"ltr"` |
| `<title>...</title>` | `title` | `""` |
| `<title data-i18n="app.title">` | `titleI18nKey` | `""` |
| `body { min-width; min-height; }` | `minWindowW`, `minWindowH` | `320`, `240` |
| `:root { --bg-app / --ss-bg-app / ... }` | `themeTokens` | none |
| `:root[data-theme="light"] { ... }` | `lightThemeTokens` | none (sparse tokens inherit `defaultLightTheme()`) |

### Node-Level Modifier Attributes

| Attribute | Applies To | IR Field | Valid Values & Default |
|---|---|---|---|
| `data-i18n="<key>"` | panels, buttons, labels | `i18nKey` | Key from `locales/*.json`; default `""` |
| `data-i18n-placeholder="<key>"` | textInput, textArea | `placeholderI18nKey` | Key from `locales/*.json`; default `""` |
| `data-overflow="..."` | panel, button, textInput, textArea | `overflowPolicy` | `"ellipsis"`, `"clip"`, `"shrink"` (normalized to `"shrinkToFit"`). Defaults: `"ellipsis"` for panel/button, `"clip"` for textInput/textArea. |
| `data-min-font-size="<px>"` | panel, button | `minFontSize` | Positive float in logical px; default `10.0`. |
| `data-valign="..."` | panel, button, textInput, textArea | `textVAlign` | `"top"`, `"center"`. Defaults: `"center"` for button/textInput and flex-centered panels; `"top"` otherwise. |
| `data-label="..."` | checkbox, radio, buttons | `text` | Optional explicit label (falls back to textContent for button/checkbox/radio). |
| `disabled` / `hidden` | interactive / all | `disabled` / `visible` | Standard booleans (`hidden`, `display:none`, `visibility:hidden` -> `visible=false`). |
| `readonly` or `data-readonly="true"` | textInput, textArea, selectable text | `readOnly` | Selectable/copyable but non-editable. |
| `data-line-numbers`, `data-word-wrap` | textArea | `textArea.*` | `"true"`/`"false"` (defaults: line numbers on, word wrap from `white-space`). |
| `data-word-wrap`, `--ss-gutter-*` | textArea | `textArea.*` | Gutter width/colors (`--ss-gutter-width`, `--ss-gutter-bg`, `--ss-gutter-color`). |
| `data-action="<action>"` | any tagged node | `widgetHint.action` | Action key bound by `hydrateWidgetTree(screen, actions)`; identifier string. |
| `data-variant="..."` or `.btn-primary/.btn-danger/.btn-ghost/.btn-nav` | button | `widgetHint.variant` | `"default"`, `"primary"`, `"nav"`, `"ghost"`, `"danger"`. |
| `data-widget="..."` | panels/any | `widgetHint.widgetKind` | `"row"`, `"column"`, `"wrap"`, `"progress"`, `"document"` (or inferred from flex layout/`<article>`). |
| `role` / `aria-label` / `alt` | all | `a11yRole`, `a11yLabel` | Full A11yRole label set (`window`, `group`, `button`, `textbox`, `list`, `listitem`, `dialog`, `link`, `heading`, `slider`, `switch`, `progressbar`, `tab`, `image`); `H1..H6` auto-map to `heading`. |
| `aria-description` / `data-a11y-hint` | all | `a11yHint` | Semantics hint text. |
| `aria-valuetext` / `data-a11y-value` | all | `a11yValue` | Explicit accessible value text (overrides form-derived values). |
| `data-overlay="modal" \| "drawer" \| "popover" \| "tooltip"`, `data-overlay-open`, `data-overlay-trigger`, `data-close-outside`, `data-close-esc`, `data-trap-focus` | panels | `overlay`, `overlayInitialOpen` | Overlay groups + transition semantics (Phase 8). |
| `data-layout="flex" \| "grid"`, CSS `flex-*`/`grid-*`/gaps, `@media` breakpoints | panels | `layout`, `breakpoints`, `flexItem` | Runtime Flexbox/Grid reflow (Phase 10). |
| `data-bind="<key>"`, `data-bind-attr="text\|value\|visible\|disabled"` | any | `bindKey`, `bindAttr` | Reactive binding metadata. |
| `data-classes="a,b"`, `data-active-classes="a,b"` | any | `classDeltas`, `activeClasses` | Pre-baked style deltas sampled from CSS classes. |
| `data-dock`, `data-dock-title`, `data-split-ratio` | panels | `dockZone`, `dockTitle`, `splitRatio` | Multi-window split-docking metadata. |

### ID Naming Rules

- Every node ID MUST be non-empty and match `^[A-Za-z_][A-Za-z0-9_.-]*$`.
- Every node ID MUST be unique within a screen. Duplicate IDs fail `shapeshifter validate` with exit code 1.
- Never place two structural tags (e.g., both `data-panel` and `data-id`) on the same HTML element; the extractor rejects ambiguous elements with an explicit error.

---

## 2. Supported CSS Properties

### 2.1 Layout Properties (Evaluated by Chrome at Build Time)

Chrome computes exact `getBoundingClientRect()` geometry at `R1` (default `1000x700`) and `R2` (default `1200x800`), then `anchor_infer.nim` infers linear anchors `(ax, ay, aw, ah)`. Standard CSS layout works when geometry scales linearly between `R1` and `R2`:

- `display: grid`, `grid-template-columns`, `grid-template-rows`, `grid-column`, `grid-row`, `gap`
- `display: flex`, `flex-direction`, `flex`, `flex-grow`, `flex-shrink`, `justify-content`, `align-items`, `gap`
- `position: relative | absolute | fixed`, `top`, `right`, `bottom`, `left`
- `width`, `height`, `min-width`, `min-height`, `margin`, `box-sizing: border-box`
- CSS custom properties (`:root { --accent: #3b82f6; }`) and `calc(...)`
- `overflow: hidden | clip | scroll | auto` (sets `parentClipId` on tagged descendants)

**Layout note**: avoid `@media` breakpoint jumps between `R1` and `R2` for baked linear layout; runtime breakpoint overrides (`breakpoints[]`, applied on window resize or via `data-layout`) are supported as a Phase 10 feature.

### 2.2 Visual & Typography Properties (Extracted Per State)

| CSS Property | IR `VisualStyle` Field | Extraction & Normalization Rule |
|---|---|---|
| `background-color` | `bgColor` | Computed `rgb()`/`rgba()` parsed to `{r,g,b,a}` in `0..255`. `transparent` -> `{0,0,0,0}`. |
| `background-image: linear-gradient(...)` / `radial-gradient(...)` | `gradient` | First gradient layer -> `GradientSpec` (`kind`, `angleDeg`, `cx`, `cy`, `stops[]`). Additional layers warn. |
| `border-top/right/bottom/left-*` | `borderColor`, `borderWidth`, `edgeColors`, `edgeWidths` | Uniform border uses `borderColor`/`borderWidth`; differing widths/colors (or single edges) use `edgeColors`/`edgeWidths`. Style `none` forces width `0`. |
| `border-*-radius` | `radius`, `radii` | Uniform radius plus asymmetric `radii` (`CornerRadii`) when corners differ. |
| `box-shadow` | `shadows[]` (+ legacy `shadow` for single) | All top-level comma-separated layers (`offsetX`, `offsetY`, `blurRadius`, `spreadRadius`, `color`, `inset`). |
| `color` | `textColor` | Computed `rgb()`/`rgba()`. |
| `font-size` | `fontSize` | Computed px float (`> 0`). |
| `line-height` | `lineHeight` | Computed px float; `"normal"` normalized to `fontSize * 1.2`. |
| `font-weight` | `fontWeight` | Integer `100..900` (`normal` -> `400`, `bold` -> `700`). |
| `font-family` | `monospace` | Monospace stacks emit `monospace: true` (engine selects mono face). |
| `letter-spacing` | `letterSpacing` | Non-zero px value emitted (extra px after each glyph). |
| `outline-color`, `outline-width`, `outline-offset` | `outlineColor`, `outlineWidth`, `outlineOffset` | Captured in forced focus state when `outline-style != none` and width > 0 (exterior focus ring). |
| `opacity` | `opacity` | Float clamped to `0.0..1.0`; multiplies fill, border, and text alpha during draw emission. |
| `padding-*` | `padding` | Parsed `EdgeInsets` in logical px (`>= 0`). |
| `text-align` | `textAlign` | `left`/`start` -> `"left"`, `center` -> `"center"`, `right`/`end` -> `"right"`. |
| `cursor` | `node.cursor` | Canonical `CursorKind`: pointer/text + `resizeEW/NS/NWSE/NESW`, `grab`, `grabbing`, `notAllowed`, `wait`, `crosshair`, `move`; else default. |
| `transform` | `transform` | `translate`/`scale` matrices -> `Transform2D` (`translateX/Y`, `scaleX/Y`, `rotationRad`, `originX/Y` in IR); rotation/skew approximation warns. |
| `::placeholder { color }` | `node.placeholderColor` | Extracted on textInput/textArea via `getComputedStyle(el, "::placeholder").color`; default `{140,153,176,255}`. |

### 2.3 Custom CSS Properties (`--ss-*`)

| Custom Property | Applies To | IR Field | Default Value |
|---|---|---|---|
| `--ss-selection-color` | textInput/textArea | `styleFocus.selectionColor` | `rgba(51, 122, 255, 0.43)` (`{51,122,255,110}`) |
| `--ss-row-height` | viewport | `viewport.rowHeight` | `32.0` (px) |
| `--ss-row-padding-x` | viewport | `viewport.rowPaddingX` | `12.0` (px) |
| `--ss-row-hover` | viewport/table | `viewport.rowHoverColor` / `table.rowHoverColor` | `rgba(30, 38, 54, 1.0)` |
| `--ss-row-selected` | viewport/table | `viewport.rowSelectedColor` / `table.rowSelectedColor` | `rgba(36, 52, 82, 1.0)` |
| `--ss-scrollbar-thumb`, `--ss-scrollbar-track`, `--ss-scrollbar-width`, `--ss-scrollbar-radius` | viewport/table | `scrollbar*` fields | themed defaults |
| `--ss-gutter-width`, `--ss-gutter-bg`, `--ss-gutter-color` | textArea | `textArea.gutterWidth`, `lineNumberBgColor`, `lineNumberColor` | `36`, themed defaults |
| `--ss-header-bg`, `--ss-header-color`, `--ss-header-height`, `--ss-cell-padding-x`, `--ss-row-even`, `--ss-row-odd`, `--ss-grid-line` | table | `table.*` color/metric fields | themed defaults |
| `--ss-backdrop-color` | overlay | `overlay.backdropColor` | themed default |

---

## 3. Supported Pseudo-Classes

Pseudo-class rules MUST be written directly on the tagged element (e.g., `.btn:hover`, `.text-input:focus`), not on an untagged child.

| Pseudo-State | CDP `CSS.forcePseudoState` Argument | Extracted On | Target IR Field |
|---|---|---|---|
| Normal | `[]` | All nodes | `styleNormal` |
| Hover | `["hover"]` | `button`, `textInput`, `textArea`, `checkbox`, `radio`, `select`, `slider` | `styleHover` |
| Active | `["hover", "active"]` | all interactive kinds except `textInput` | `styleActive` |
| Focus | `["focus", "focus-visible"]` | all interactive kinds | `styleFocus` |

Notes: active forces `["hover", "active"]` together because a real desktop pointer press always hovers the target simultaneously. Pseudo-state styles for panels, tables, rich text, and viewports are not captured. `::before`/`::after` content is not extracted (stderr warning).

---

## 4. Text Extraction Rules

- For `panel`/`button`/`checkbox`/`radio`: direct text (checkbox/radio use `data-label` or textContent; buttons collapse whitespace); container panels that wrap tagged descendants emit `text: ""` so child labels are not duplicated.
- For `textInput`/`textArea`: `text` is read from `el.value` and `placeholder` from `el.placeholder`.
- For `select`: `text` is the selected `<option>` label; full option list extracts into `form.options`.
- For `viewport`: `text` is always `""` (rows/scenes are supplied at runtime).
- For `richText`: inline spans extract into `spans[]` (`bold`, `italic`, `code`, `underline`, `href`, colors).

---

## 5. Rich Visuals & Media (Phase 7, IR v2.0.0)

- **Per-side borders & per-corner radii**: `edgeWidths`, `edgeColors`, `radii` extracted from computed borders.
- **Drop shadows**: every `box-shadow` layer extracts into `shadows[]` (and `shadow` for the legacy single-field consumers); rendered via analytical Gaussian SDF `cmdShadow`.
- **Gradients**: first `linear-gradient(...)`/`radial-gradient(...)` extracts into `gradient` rendered via `cmdGradient` (multi-layer gradients keep first layer with warning).
- **Images**: `<img data-panel="...">` extracts into `ScreenIR.images[]` as base64 PNG via browser canvas decode, emitted as `cmdImage`; IR images are decoded at runtime by `src/vendor/stb_image.h` supporting PNG/JPEG/GIF first frame (WebP deferred per ADR-007 D2).
- **Baked vector `<svg>`**: inline SVG shapes inside a tagged element flatten at build time into `svgPaths[]` (normalized polylines, emitted as `cmdPath`, scaled with node bounds). Lossy limits (text/defs/true curves/dashes/asymmetric caps) warn; IR v2 `VectorPathOp` supports `opKind` curve ops and stroke caps/joins/fill-rule metadata.
- **Custom scrollbars**: `--ss-scrollbar-*` customize `VirtualList`/table tracks and thumbs.

## 6. CSS Transitions, Keyframes, 2D Transforms & Overlays (Phase 8)

- **CSS Transitions (`transitions[]`)**: `transition-property` (`all`, `background-color`, `border-color`, `color`, `opacity`, `transform`, `border-radius`, `box-shadow`), duration, delay, timing (`ease`, `linear`, `ease-in`, `ease-out`, `ease-in-out`, `cubic-bezier(...)`) interpolate per explicit `dt` with mid-flight retargeting.
- **Keyframe Animations (`animations[]`, `node.animation`)**: `@keyframes` stops for color/opacity/transform/radius plus duration, delay, iteration count (`infinite` = `-1.0`), direction, fill-mode, timing, play-state.
- **2D Transforms (`VisualStyle.transform`)**: `translate*`/`scale*` bake into `Transform2D` and cascade to `parentId` descendants; rotation/skew is not faithfully extracted yet (warning).
- **Overlays (`data-overlay` & `node.overlay`)**: `modal`/`drawer`/`popover`/`tooltip` groups, `data-overlay-open="false"`, `[data-overlay-state="closed"]`, `--ss-backdrop-color`, `data-overlay-trigger`, `data-close-outside`, `data-close-esc`, `data-trap-focus`. Clicking outside/Escape closes overlays; Tab is trapped in focus-trapping overlays.

## 7. Rich Typography, Multi-Line Text & Full BiDi/i18n (Phase 9)

- **Multi-Line Text Editor (`<textarea>`, `kind: "textArea"`)**: soft word-wrap (`data-word-wrap`), line numbers (`data-line-numbers`), `--ss-gutter-*`, vertical/horizontal scroll, Undo/Redo, caret navigation, double/triple-click selection.
- **Rich Inline Spans (`data-rich`, `kind: "richText"`)**: inline `<b>/<strong>`, `<i>/<em>`, `<code>`, `<a href>` spans with computed colors/backgrounds/wrapping and `evLinkClick` regions.
- **UAX #29 Grapheme Clusters & UAX #9 BiDi / RTL Mirroring**: grapheme-aware caret navigation and bidi reordering/mirroring; switching to an `rtl` locale (`locales/ar-SA.json`) mirrors anchors and flips alignment automatically.
- **CLDR Cardinal Plurals**: `locales/*.json` catalogs support `zero`, `one`, `two`, `few`, `many`, `other` plural keys.

## 8. Runtime Layout, Tables, Forms, WidgetHint & Scenes (Phases 10, 14, 16–17)

- **Runtime Flexbox/Grid (`data-layout` or `layout` fields)**: flex direction/wrap/justify/align/gap/grow/shrink/basis/order/min/max/autoHeight, grid `px`/`fr`/`auto`/`%` tracks and spans, responsive `@media` breakpoint overrides.
- **Tables (`data-table`)**: `<thead> th` columns (`--ss-*` styling), `<tbody> tr/td` initial rows; runtime sorting/selection/scroll.
- **Forms (`data-checkbox`, `data-radio`, `data-select`, `data-slider`)**: checked/group, options/selected index, min/max/step/value, accent color.
- **WidgetHint & hydration**: `data-widget`/`data-action`/`data-variant`/flex inference and `data-widget="document"` with heading/paragraph/blockquote/code/list/task/hr blocks extract into `node.widgetHint`; `src/widgets/ir_hydrate.nim` (`hydrateWidgetTree`) turns a `.ssir.json` ScreenIR into a live declarative Widget tree.
- **Scenes & sprite inlining**: `data-scene2d` / `<ss-sprite>` (container/rect/circle/image/polygon/lineStrip, blend modes, camera) and `data-scene3d` / `<ss-mesh>` / `<ss-camera>` / `<ss-light>` extract structured `scene2d`/`scene3d` payloads; `<ss-sprite kind="image" src="...">` local-file or `data:` sources inline as baked `ImageAsset`s at bake time (remote http(s) URLs are not fetched; warning).
- **Dual Light/Dark theme tokens**: `:root` (`--bg-*`/`--ss-bg-*`, text/accent/selection, `--font-size-base`, `--font-size-title`, `--radius-*`, `--spacing-md`, `--font-family`) and sparse `:root[data-theme="light"]` tokens extract into `themeTokens`/`lightThemeTokens` for runtime reskinning.
- **Reactive/class/docking hooks**: `data-bind`/`data-bind-attr`, `data-classes`/`data-active-classes` -> `classDeltas`, `data-dock`/`data-split-ratio`.

## 9. Explicit Non-Support & Known Limits

| Feature | Status | Notes / Warning |
|---|---|---|
| `background-image: url(...)`, multiple gradient layers | Not extracted (except first gradient) | stderr warning; no silent fallback beyond first layer |
| CSS `transform: rotate()/skew()` | Approximated as scale+translate | stderr warning; IR Transform2D has rotation fields but CSS extraction doesn't map them yet |
| `::before` / `::after` content | Ignored | stderr warning |
| Shadow DOM, iframes, non-scene `<canvas>` bitmaps | Ignored | stderr warning |
| SVG `<text>`, `<defs>`, exact curves/dashes/caps | Flattened polylines up to 48 steps | stderr warning; `svgPaths` are polyline approximations |
| WebP, animated GIF playback, PDF, runtime SVG XML DOM | Deferred (ADR-007 D2) | PNG/JPEG/GIF first frame only |
| Remote `<ss-sprite kind="image" src="http...">` | Not fetched | Bake-time local/data URI only |
| Pseudo-states on panels/tables/rich text/viewports | Not extracted | Interactive kinds only (§3) |
| `shapeshifter init` | Not implemented | Use repository templates (`templates/`) |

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

## 5. Explicitly Unsupported in MVP (Planned Post-MVP)

| Feature | Status | Target Phase |
|---|---|---|
| `box-shadow`, `linear-gradient`, `radial-gradient` | Ignored in v1 | Phase 7 (IR v2) |
| `<img>`, `background-image`, inline `<svg>` | Ignored in v1 | Phase 7 (IR v2) |
| Non-uniform borders (`border-bottom` only) or per-corner radii | Uses `border-top-*` / `border-top-left-radius` in v1 (see note below) | Phase 7 (IR v2) |
| `transition`, `@keyframes`, `transform` | Disabled during v1 baking (`transition: none !important`) | Phase 8 |
| `<textarea>`, multi-line wrapping, inline `<b>`/`<i>`, RTL/BiDi | Single-line LTR in v1 | Phase 9 |
| Runtime `@media` breakpoints, dynamic Flexbox/Grid reflow | Linear 2-res anchors in v1 | Phase 10 |
| Native HTML `<select>`, `<input type="date">`, `<table>` | Build via `button` + `viewport` in v1 | Phase 12 |

**Single-edge border note (MVP v1)**: If a panel uses only `border-bottom: 1px solid ...` (like `.topbar`) or `border-right: 1px solid ...` (like `.sidebar`), MVP v1 checks `borderTopWidth`, `borderRightWidth`, `borderBottomWidth`, `borderLeftWidth`: if all four are equal, it emits that uniform `borderWidth` and `borderColor`; if only one edge is non-zero, MVP v1 sets `borderWidth: 0` on the panel (or the author can add a dedicated 1 px divider `data-panel` if a hairline edge is required) until Phase 7 adds per-side `EdgeBorder` widths in IR v2.

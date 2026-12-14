# Widget Quick Reference (AI-Agent & Developer Guide)

> Fast lookup before reading `src/widgets/*.nim`. Run `shapeshifter widgets --json` for the machine-readable catalog (`spec/widgets_catalog.json`).

## 1. Which Import / Approach Should I Use?

| Goal | Recommended Path | Notes |
|---|---|---|
| Minimal binary (`~1.2 MB`) | `import widgets/widgets_core` + `-d:shapeshifterTiny` | Excludes media/chrome/doc/Vulkan/3D extras |
| Full widget suite (forms, docs, 2D/3D, overlays) | `import widgets/widgets` (or `import shapeshifter`) | OpenGL 3.3 Core default; Vulkan opt-in via `SHAPESHIFTER_BACKEND=vulkan` |
| HTML/CSS -> Live Widgets immediately | `parseScreenIr` + `hydrateWidgetTree(screen, actions, th)` | Auto-maps `display:flex`, `overflow-y:auto`, `data-action`, `data-variant`, `data-widget="document"` |
| Long scrollable page | `singleChildScroll(id, child = column(...), theme = th)` | Supports wheel glide + thumb drag |
| 1,000+ uniform rows | `listView` / `virtualList` | O(visible) layout & draw |
| Rich formatted text + code + tasks + tables | `documentView(id, blocks, fixedH = ..., theme = th)` | Virtualized `DocBlock` flow |

---

## 2. Complete `WidgetKind` Catalog

### Layout & Constraints (`widgets/catalog`)
| `WidgetKind` | Nim Constructor | HTML / CSS Hint |
|---|---|---|
| `wkRow` | `row(id, gap, padding, mainAlign, crossAlign, children)` | `display:flex; flex-direction:row` |
| `wkColumn` | `column(id, gap, padding, mainAlign, crossAlign, children)` | `display:flex; flex-direction:column` |
| `wkStack` | `stack(id, padding, alignX, alignY, children)` | `position:relative` parent |
| `wkWrap` | `wrap(id, gap, padding, mainAlign, crossAlign, children)` | `display:flex; flex-wrap:wrap` |
| `wkExpanded` | `expanded(flex, child, id)` | `flex-grow: 1` |
| `wkFlexible` | `flexible(flex, child, id)` | `flex: 0 1 auto` |
| `wkPadding` | `paddingBox(padding, child, id)` | `padding` |
| `wkAlign` | `align(alignX, alignY, child, id)` | `align-self` |
| `wkSizedBox` | `sizedBox(w, h, child, id)` / `spacer()` | `width` / `height` |
| `wkContainer` | `container(id, bg, border, borderWidth, radius, padding, child)` | `div[data-panel]` |
| `wkPositioned` | `Widget(kind: wkPositioned, posL, posT, posR, posB, children)` | `position:absolute` |
| `wkConstrainedBox` | `constrainedBox(minW, maxW, minH, maxH, child, id)` | `min-width` / `max-width` |
| `wkAspectRatio` | `aspectRatio(ratio, child, id)` | `aspect-ratio` |
| `wkFittedBox` | `fittedBox(fit, child, id)` | `object-fit` |
| `wkFractionallySized` | `fractionallySized(wFactor, hFactor, child, id)` | `%` sizing |
| `wkOverflowBox` | `overflowBox(maxW, maxH, child, id)` | `overflow:visible` |
| `wkIntrinsicWidth` | `intrinsicWidth(child, id)` | `width:fit-content` |
| `wkIntrinsicHeight` | `intrinsicHeight(child, id)` | `height:fit-content` |
| `wkOffstage` | `offstage(offstage, child, id)` | `visibility:hidden` |
| `wkBaseline` | `baselineBox(child, id)` | `align-items:baseline` |
| `wkDivider` | `divider(id, thickness, color, theme)` | `<hr>` |

### Text, Documents, Icons & Scenes
| `WidgetKind` | Nim Constructor | HTML / CSS Hint |
|---|---|---|
| `wkText` | `text(id, text, i18nKey, fontSize, fontWeight, color, wrapText, theme)` | `span` / `p[data-panel]` |
| `wkRichText` | `richText(id, spans, wrapText, theme)` | `p[data-rich]` |
| `wkSelectableText` | `selectableText(id, text, theme)` | `user-select:text` |
| `wkDocument` | `documentView(id, blocks, styles, fixedH, theme)` | `<article>` / `data-widget="document"` |
| `wkImage` | `imageBox(id, imageId, fit, fixedW, fixedH, theme)` | `<img>` |
| `wkIcon` | `icon(id, spec, size, theme)` / `fallbackIcon(...)` | `<svg data-panel>` |
| `wkBakedView` | `bakedView(id, screenId, fixedW, fixedH)` | Embedded `.ssir.json` |
| `wkCustomViewport` | `customViewport(id, fixedW, fixedH, theme)` | Custom GL/2D rect |
| `wkScene2D` | `scene2dView(id, scene, fixedW, fixedH, theme)` | `data-scene2d` |
| `wkScene3D` | `scene3dView(id, scene, fixedW, fixedH, theme)` | `data-scene3d` |

### Buttons & Forms
| `WidgetKind` | Nim Constructor | HTML / CSS Hint |
|---|---|---|
| `wkButton` | `button(id, text, variant, disabled, onPress, theme)` | `button[data-id]` + `data-action` / `data-variant` |
| `wkIconButton` | `iconButton(id, spec, semanticLabel, onPress, theme)` | `button[aria-label]` |
| `wkTextInput` | `textInput(id, text, placeholder, onEvent, theme)` | `input[data-input]` |
| `wkTextField` | `textField(id, label, placeholder, helper, errorText, theme)` | Labeled input (set inner `wkTextInput.text` if prefilling) |
| `wkTextArea` | `textArea(id, text, placeholder, lineNumbers, fixedH, theme)` | `textarea[data-textarea]` |
| `wkCheckbox` | `checkbox(id, checked, label, onEvent, theme)` | `input[data-checkbox]` |
| `wkRadio` | `radio(id, checked, label, group, onEvent, theme)` | `input[data-radio]` |
| `wkSwitch` | `switchCtl(id, on, label, onEvent, theme)` | `role="switch"` |
| `wkSelect` | `select(id, options, selectedIndex, onEvent, theme)` | `select[data-select]` |
| `wkSlider` | `slider(id, minValue, maxValue, step, value, onEvent, theme)` | `input[data-slider]` |
| `wkRangeSlider` | `rangeSlider(id, minValue, maxValue, lo, hi, theme)` | Dual-thumb slider |
| `wkProgress` | `progressLinear(id, value, indeterminate, theme)` / `progressCircular` | `<progress>` / `role="progressbar"` |
| `wkSearchBar` | `searchBar(id, placeholder, theme)` | `input[type="search"]` |
| `wkSegmented` | `segmented(id, labels, selectedIndex, theme)` | Segmented button bar |
| `wkTable` | `table(id, columns, rows, fixedH, theme)` | `table[data-table]` |

### Scroll, Chrome, Navigation, Overlays, Gestures, Animation & Semantics
- **Scroll:** `wkSingleChildScroll` (`singleChildScroll`), `wkVirtualList` (`virtualList`), `wkListView` (`listView`), `wkGridView` (`gridView`), `wkPageView` (`pageView`), `wkCarousel` (`carousel`).
- **Chrome & Surfaces:** `wkScaffold` (`scaffold`), `wkAppBar` (`appBar`), `wkNavigationBar` (`navigationBar`), `wkNavigationRail` (`navigationRail`), `wkTabBar` (`tabBar`), `wkTabView` (`tabView`), `wkCard` (`card`), `wkListTile` (`listTile`), `wkChip` (`chip`), `wkBadge` (`badgeOn`), `wkAvatar` (`avatar`), `wkExpansionTile` (`expansionTile`), `wkStepper` (`stepper`), `wkNavigator` (`navigator`).
- **Overlays & Pickers:** `wkDialog` (`dialog`), `wkBottomSheet` (`bottomSheet`), `wkPopupMenu` (`popupMenu`), `wkTooltip` (`tooltip`), `wkDatePicker` (`datePicker`), `wkTimePicker` (`timePicker`).
- **Gestures, Animation & Semantics:** `wkGestureDetector` (`gestureDetector`), `wkAbsorbPointer` (`absorbPointer`), `wkIgnorePointer` (`ignorePointer`), `wkMouseRegion` (`mouseRegion`), `wkFocusScope` (`focusScope`), `wkAnimatedBuilder` (`animatedBuilder`), `wkAnimatedContainer` (`animatedContainer`), `wkAnimatedOpacity` (`animatedOpacity`), `wkAnimatedSwitcher` (`animatedSwitcher`), `wkSemantics` (`semantics`), `wkSnapshot` (`snapshotHost`).

---

## 3. Common Pitfalls
1. **No implicit float/int mixing:** write `0.0'f32`, `1'i32`, `float32(x)`.
2. **Unique widget `id`:** every interactive widget requires a non-empty `id`.
3. **`textField` vs `textInput`:** `textField` wraps a label/helper around an inner `wkTextInput` child; pass `placeholder`/`label`, or use `textInput` for raw single-line input.
4. **Exhaustive enums:** never use `else:` on `NodeKind`, `DrawCmdKind`, `UiEventKind`, etc.

# Widget Quick Reference (AI-Agent & Developer Guide)

> Fast lookup before reading `src/widgets/*.nim`. Run `shapeshifter widgets --json` for the machine-readable catalog (`spec/widgets_catalog.json`).

## 1. Which Import / Approach Should I Use?

| Goal | Recommended Path | Notes |
|---|---|---|
| Minimal binary (`~1.2 MB`) | `import widgets/widgets_core` + `-d:shapeshifterTiny` | Excludes media/chrome/doc conformance extras |
| Full widget suite (forms, docs, 2D/3D, overlays) | `import widgets/widgets` (or `import shapeshifter`) | OpenGL 3.3 Core default; Vulkan 1.x opt-in via `SHAPESHIFTER_BACKEND=vulkan` in `render_backend` apps (showcase/vault; GL fallback; partial subset, see `docs/06` §7) |
| HTML/CSS -> Live Widgets immediately | `parseScreenIr` + `hydrateWidgetTree(screen, actions, th)` | Auto-maps flex/`widgetHint`, `data-action`, `data-variant`, `data-widget="document"` |
| Long scrollable page | `singleChildScroll(id, child = column(...), theme = th)` | Supports wheel glide + thumb drag |
| 1,000+ uniform rows | `listView` / `virtualList` | O(visible) layout & draw |
| Rich formatted text + code + tasks + tables | `documentView(id, blocks, fixedH = ..., theme = th)` | Virtualized `DocBlock` flow |

## 2. Complete `WidgetKind` Catalog

### Layout & Constraints (`widgets/catalog`)
| `WidgetKind` | Nim Constructor | HTML / CSS Hint |
|---|---|---|
| `wkRow` | `row(id, gap, padding, mainAlign, crossAlign, fixedW, fixedH, children, visible)` | `display:flex; flex-direction:row` |
| `wkColumn` | `column(id, gap, padding, mainAlign, crossAlign, fixedW, fixedH, children, visible)` | `display:flex; flex-direction:column` |
| `wkStack` | `stack(id, padding, alignX, alignY, fixedW, fixedH, children, visible)` | `position:relative` parent |
| `wkWrap` | `wrap(id, gap, padding, mainAlign, crossAlign, fixedW, fixedH, children, visible)` | `display:flex; flex-wrap:wrap` |
| `wkExpanded` | `expanded(flex, child, id)` | `flex-grow: 1` |
| `wkFlexible` | `flexible(flex, child, id)` | `flex: 0 1 auto` |
| `wkPadding` | `padding(pad, child, id)` / `paddingBox(pad, child, id)` | `padding` |
| `wkAlign` | `align(alignX, alignY, child, id, fixedW, fixedH)` | `align-self` |
| `wkSizedBox` | `sizedBox(w, h, child, id)` / `spacer(id)` | `width` / `height` |
| `wkContainer` | `container(id, bg, border, borderWidth, radius, padding, fixedW, fixedH, clipChildren, theme, child)` | `div[data-panel]` |
| `wkPositioned` | `positioned(posL, posT, posR, posB, child, id)` | `position:absolute` |
| `wkConstrainedBox` | `constrainedBox(minW, maxW, minH, maxH, child, id)` | `min-width` / `max-width` / `min-height` / `max-height` |
| `wkAspectRatio` | `aspectRatio(ratio, child, id)` | `aspect-ratio` |
| `wkFittedBox` | `fittedBox(fit, child, id)` | `object-fit` (BoxFit applied at draw time; `fill`/`contain`/`cover`/fit-width/fit-height/none/scale-down) |
| `wkFractionallySized` | `fractionallySized(wFactor, hFactor, child, id)` | `%` sizing |
| `wkOverflowBox` | `overflowBox(maxW, maxH, child, id)` | `overflow:visible` |
| `wkIntrinsicWidth` | `intrinsicWidthBox(child, id)` | `width:fit-content` |
| `wkIntrinsicHeight` | `intrinsicHeightBox(child, id)` | `height:fit-content` |
| `wkOffstage` | `offstage(offstage, child, id)` | laid out, not painted/hit |
| `wkBaseline` | `baselineBox(child, id)` | `align-items:baseline` |
| `wkDivider` | `divider(id, thickness, color, theme)` | `<hr>` |

### Text, Documents, Icons & Scenes
| `WidgetKind` | Nim Constructor | HTML / CSS Hint |
|---|---|---|
| `wkText` | `text(id, text, i18nKey, i18nArgs, fontSize, fontWeight, color, overflow, minFontSize, align, fixedW, fixedH, wrapText, theme)` | `span` / `p[data-panel]` |
| `wkRichText` | `richText(id, spans, fixedW, fixedH, theme)` | `p[data-rich]` |
| `wkSelectableText` | `selectableText(id, text, i18nKey, fixedW, fixedH, theme)` | `user-select:text` |
| `wkDocument` | `documentView(id, blocks, styles, blocksVersion, styleKey, fixedW, fixedH, disabled, onEvent, theme)` | `<article>` / `data-widget="document"` |
| `wkTerminal` | `terminalView(id, shellArgv, cwd, fontSize, fixedW, fixedH, disabled, theme)` | `<div data-widget="terminal">` (T4) |
| `wkImage` | `imageWidget(id, imgId, w, h, fit, semanticLabel, theme)` / `imageBox(id, imageId, fit, fixedW, fixedH, semanticLabel, theme)` | `<img>` |
| `wkIcon` | `icon(id, spec, size, semanticLabel, theme)` / `fallbackIcon(id, kind, size, semanticLabel, theme)` | `<svg data-panel>` |
| `wkBakedView` | `bakedView(id, bakedScreenId, fixedW, fixedH)` | Embedded `.ssir.json` |
| `wkCustomViewport` | `customViewport(id, fixedW, fixedH, bg, border, radius, theme)` | Custom GL/2D rect |
| `wkScene2D` | `scene2dView(id, scene, fixedW, fixedH, border, radius, theme)` | `data-scene2d` |
| `wkScene3D` | `scene3dView(id, scene, fixedW, fixedH, border, radius, theme)` | `data-scene3d` |

### Buttons & Forms
| `WidgetKind` | Nim Constructor | HTML / CSS Hint |
|---|---|---|
| `wkButton` | `button(id, text, i18nKey, variant, disabled, fixedW, fixedH, onPress, onEvent, theme, icon)` | `button[data-id]` + `data-action` / `data-variant` |
| `wkIconButton` | `iconButton(id, spec, semanticLabel, tooltip, onPress, onEvent, disabled, iconSize, theme)` / `fallbackIconButton(...)` | `button[aria-label]` |
| `wkTextInput` | `textInput(id, text, placeholder, placeholderI18nKey, fixedW, fixedH, disabled, onEvent, theme)` | `input[data-input]` |
| `wkTextField` | `textField(id, label, placeholder, helper, errorText, leading, trailing, fixedW, fixedH, disabled, onEvent, theme)` | Labeled input (set inner `wkTextInput.text` if prefilling) |
| `wkTextArea` | `textArea(id, text, placeholder, placeholderI18nKey, showLineNumbers, wordWrap, fixedW, fixedH, disabled, monospace, onEvent, theme, currentLineHighlight)` | `textarea[data-textarea]` |
| `wkCheckbox` | `checkbox(id, checked, label, i18nKey, disabled, fixedW, fixedH, onEvent, theme)` | `input[data-checkbox]` |
| `wkRadio` | `radio(id, checked, label, i18nKey, group, disabled, fixedW, fixedH, onEvent, theme)` | `input[data-radio]` |
| `wkSwitch` | `switchCtl(id, on, label, disabled, onEvent, theme)` | `role="switch"` |
| `wkSelect` | `select(id, options, selectedIndex, disabled, fixedW, fixedH, onEvent, theme)` | `select[data-select]` |
| `wkSlider` | `slider(id, minValue, maxValue, step, value, disabled, fixedW, fixedH, onEvent, theme)` | `input[data-slider]` |
| `wkRangeSlider` | `rangeSlider(id, minValue, maxValue, lo, hi, step, disabled, onEvent, theme)` | Dual-thumb slider |
| `wkProgress` | `progressLinear(id, value, indeterminate, fixedW, theme)` / `progressCircular(id, value, indeterminate, size, theme)` | `<progress>` / `role="progressbar"` |
| `wkSearchBar` | `searchBar(id, hint, onEvent, theme)` | `input[type="search"]` |
| `wkSegmented` | `segmented(id, options, selectedIndex, onEvent, theme)` | Segmented button bar |
| `wkTable` | `table(id, columns, rows, headerHeight, rowHeight, cellPaddingX, fixedW, fixedH, theme)` | `table[data-table]` |

### Scroll, Chrome, Navigation, Overlays, Gestures, Animation & Semantics
- **Scroll:** `singleChildScroll(id, child, axis, physics, fixedW, fixedH, theme)` (`wkSingleChildScroll`), `virtualList(id, itemCount, rowHeight, fixedW, fixedH, theme)` (`wkVirtualList`), `listView(id, itemCount, rowHeight, axis, physics, fixedW, fixedH, theme)` (`wkListView`), `gridView(id, itemCount, crossCount, childAspect, spacing, axis, physics, fixedW, fixedH, theme)` (`wkGridView`), `pageView(id, pageIndex, pages, axis, fixedW, fixedH, theme)` (`wkPageView`), `carousel(id, pageIndex, pages, fixedW, fixedH)` (`wkCarousel`).
- **Chrome & Surfaces:** `scaffold(id, theme, topBar, sidebar, body, statusBar)` (`wkScaffold`), `appBar(id, title, leading, actions, bottom, theme)` (`wkAppBar`), `navigationBar(id, labels, selectedIndex, theme)` (`wkNavigationBar`), `navigationRail(id, labels, selectedIndex, fixedW, theme)` (`wkNavigationRail`), `tabBar(id, labels, selectedIndex, onEvent, theme)` (`wkTabBar`), `tabView(id, selectedIndex, pages)` (`wkTabView`), `card(id, child, theme)` (`wkCard`), `listTile(id, title, subtitle, leading, trailing, theme, onPress, onEvent)` (`wkListTile`), `chip(id, label, selected, onEvent, theme)` (`wkChip`), `badgeOn(id, child, label, theme)` / `badge(id, label, theme)` (`wkBadge`), `avatar(id, imgId, initials, radius, theme)` (`wkAvatar`), `expansionTile(id, header, body, initiallyExpanded, theme)` (`wkExpansionTile`), `stepper(id, stepTitles, currentStep, theme)` (`wkStepper`), `navigator(id, initialRoute, pages)` (`wkNavigator`).
- **Overlays & Pickers:** `dialog(id, child, title, theme, open, triggerId)` (`wkDialog`), `bottomSheet(id, child, theme, open, triggerId)` (`wkBottomSheet`), `popupMenu(id, items, theme, open, triggerId)` (`wkPopupMenu`), `toolTip(id, child, text, triggerId, open)` (`wkTooltip`; `toolTip` is the canonical spelling — Nim identifiers are case-insensitive so a `tooltip` alias would collide), `datePicker(id, year, month, day, theme, onEvent)` (`wkDatePicker`), `timePicker(id, hour, minute, theme, onEvent)` (`wkTimePicker`).
- **Gestures, Animation & Semantics:** `gestureDetector(id, child, onGesture, onTap)` (`wkGestureDetector`), `absorbPointer(id, child)` (`wkAbsorbPointer`), `ignorePointer(id, child)` (`wkIgnorePointer`), `mouseRegion(id, child, cursor)` (`wkMouseRegion`), `focusScope(id, child, group)` (`wkFocusScope`), `animatedBuilder(id, controller, builder)` (`wkAnimatedBuilder`), `animatedContainer(id, child, opacity, duration)` (`wkAnimatedContainer`), `animatedOpacity(id, child, opacity, duration)` (`wkAnimatedOpacity`), `animatedSwitcher(id, child, duration)` (`wkAnimatedSwitcher`), `semantics(id, child, label, hint, value)` / `mergeSemantics(id, label, children)` / `excludeSemantics(child)` (`wkSemantics`), `snapshotHost(id, kind, loading, content, error)` / `snapshotString(id, snap, theme)` (`wkSnapshot`; kind 0=loading, 1=data, 2=error).

---

## 3. Common Pitfalls
1. **No implicit float/int mixing:** write `0.0'f32`, `1'i32`, `float32(x)`.
2. **Unique widget `id`:** every interactive widget requires a non-empty `id` (enforced by `requireWidgetId`).
3. **`textField` vs `textInput`:** `textField` wraps a label/helper around an inner `wkTextInput` child; pass `placeholder`/`label`, or use `textInput` for raw single-line input.
4. **Exhaustive enums:** never use `else:` on `NodeKind`, `DrawCmdKind`, `UiEventKind`, etc.
5. **Intrinsic layout procs vs constructors:** `intrinsicWidth(w, measure, store)` / `intrinsicHeight(...)` in `flex_layout_ext.nim` measure a widget; use `intrinsicWidthBox(child, id)` / `intrinsicHeightBox(child, id)` to build `wkIntrinsicWidth`/`wkIntrinsicHeight` containers.

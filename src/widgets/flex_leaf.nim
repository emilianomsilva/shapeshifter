## Leaf Widget Layout (intrinsic sizing for non-container kinds).
## Layer 2.5 (widgets): imports contracts/*, core/[i18n], ./[constraints, theme, widget_types] ONLY.
## Extracted from flex_layout.nim in Phase 16 so new leaf forms/table widgets
## stay under the 350-line file cap.

import std/[math, tables]
import contracts/[geometry, i18n_types, nodes, style, widget_types]
import core/[i18n, multiline_text]
import ./[constraints, theme, widget_types]

type
  LaidOutNode* = object
    autoId*: string
    widget*: Widget
    rect*: Rect
    resolvedText*: string
    resolvedPlaceholder*: string
    children*: seq[LaidOutNode]

func mapArgs(t: Table[string, string]): seq[(string, string)] =
  for k, v in t.pairs: result.add((k, v))

proc resolveWidgetLabel*(w: Widget; store: I18nStore): string =
  if w.i18nKey.len > 0 and store.catalogs.len > 0:
    return store.resolveText(w.i18nKey, mapArgs(w.i18nArgs), w.text)
  w.text

proc resolveWidgetPlaceholder*(w: Widget; store: I18nStore): string =
  if w.placeholderI18nKey.len > 0 and store.catalogs.len > 0:
    return store.resolveText(w.placeholderI18nKey, mapArgs(w.i18nArgs), w.placeholder)
  w.placeholder

proc layoutLeaf*(w: Widget; path: string; aid: string; ec: BoxConstraints; measure: TextMeasurer;
                 store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  ## Intrinsic-size layout for leaf kinds (no child recursion). Caller handles
  ## container kinds and visibility; `ec` is already explicit-size clamped.
  case w.kind
  of wkDivider:
    let dw = if ec.isBoundedW(): ec.maxW else: 120.0'f32
    let sz = constrain(ec, Size(w: dw, h: max(1.0'f32, w.fixedH)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkText, wkButton:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 13.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    if w.kind == wkText and w.wrapText and ec.isBoundedW() and txt.len > 0:
      let padH = st.padding.left + st.padding.right
      let availW = max(8.0'f32, ec.maxW - padH)
      let lines = wrapTextLines(txt, availW, fs, st.fontWeight, true, measure)
      let natH = float32(max(1, lines.len)) * lh + st.padding.top + st.padding.bottom
      let sz = constrain(ec, Size(w: ec.maxW, h: natH))
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let sz = constrain(ec, Size(w: tw + st.padding.left + st.padding.right, h: lh + st.padding.top + st.padding.bottom))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkTextInput:
    let ph = resolveWidgetPlaceholder(w, store)
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 180.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 34.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: w.text, resolvedPlaceholder: ph)
  of wkCheckbox:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 13.0'f32
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    let sz = constrain(ec, Size(w: 28.0'f32 + tw + st.padding.left + st.padding.right,
                                h: max(24.0'f32, lh + st.padding.top + st.padding.bottom)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkVirtualList:
    let rh = max(16.0'f32, w.listRowHeight)
    let natW = if ec.isBoundedW(): ec.maxW else: 280.0'f32
    let natH = if ec.isBoundedH(): ec.maxH else: float32(max(1'i32, w.listItemCount)) * rh
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkBakedView:
    var natW = 300.0'f32; var natH = 200.0'f32
    if w.bakedScreenId in bakedScreens:
      let bs = bakedScreens[w.bakedScreenId]
      natW = bs.refW1; natH = bs.refH1
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkCustomViewport, wkScene2D, wkScene3D:
    let natW = if ec.isBoundedW(): ec.maxW else: 320.0'f32
    let natH = if ec.isBoundedH(): ec.maxH else: 220.0'f32
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkRadio:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 13.0'f32
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    let sz = constrain(ec, Size(w: 28.0'f32 + tw + st.padding.left + st.padding.right,
                                h: max(24.0'f32, lh + st.padding.top + st.padding.bottom)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkSelect:
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 13.0'f32
    var maxOpt = 0.0'f32
    for opt in w.options:
      maxOpt = max(maxOpt, measure(opt, fs, st.fontWeight))
    let natW = max(120.0'f32, maxOpt + st.padding.left + st.padding.right + 28.0'f32)
    let sz = constrain(ec, Size(w: natW,
                                h: if w.hasExplicitHeight(): w.fixedH else: 34.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkSlider:
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 180.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 28.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkTextArea:
    let ph = resolveWidgetPlaceholder(w, store)
    let natW = if ec.isBoundedW(): ec.maxW else: 280.0'f32
    let sz = constrain(ec, Size(w: natW,
                                h: if w.hasExplicitHeight(): w.fixedH else: 120.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: w.text, resolvedPlaceholder: ph)
  of wkRichText:
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 13.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    var tw = 0.0'f32
    for span in w.spans:
      let stxt = if span.i18nKey.len > 0 and store.catalogs.len > 0:
                   store.resolveText(span.i18nKey, [], span.text)
                 else: span.text
      let wt = if span.bold: 700'i32 else: st.fontWeight
      tw += measure(stxt, fs, wt)
    let sz = constrain(ec, Size(w: tw + st.padding.left + st.padding.right,
                                h: lh + st.padding.top + st.padding.bottom))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: w.text)
  of wkTable:
    var sumW = 0.0'f32
    for col in w.tableSpec.columns:
      sumW += max(1.0'f32, col.width)
    let hdrH = if w.tableSpec.headerHeight > 0.0'f32: w.tableSpec.headerHeight else: 30.0'f32
    let rh = max(16.0'f32, if w.tableSpec.rowHeight > 0.0'f32: w.tableSpec.rowHeight else: 24.0'f32)
    let natW = if ec.isBoundedW(): ec.maxW else: (if sumW > 0.0'f32: sumW else: 280.0'f32)
    let natH = hdrH + float32(w.tableSpec.initialRows.len) * rh
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkRow, wkColumn, wkStack, wkExpanded, wkFlexible, wkPadding, wkAlign,
     wkSizedBox, wkContainer, wkScaffold, wkWrap:
    # Container kinds are laid out by flex_layout.layoutRel, never here.
    let sz = constrain(ec, Size())
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))

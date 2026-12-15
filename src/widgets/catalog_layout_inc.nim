proc row*(id = ""; gap = 0.0'f32; padding = EdgeInsets();
          mainAlign = maaStart; crossAlign = caaCenter;
          fixedW = -1.0'f32; fixedH = -1.0'f32;
          children: seq[Widget] = @[]; visible = true): Widget =
  Widget(id: id, kind: wkRow, gap: gap, padding: padding, mainAlign: mainAlign, crossAlign: crossAlign,
         fixedW: fixedW, fixedH: fixedH, visible: visible, children: children)

proc column*(id = ""; gap = 0.0'f32; padding = EdgeInsets();
             mainAlign = maaStart; crossAlign = caaStretch;
             fixedW = -1.0'f32; fixedH = -1.0'f32;
             children: seq[Widget] = @[]; visible = true): Widget =
  Widget(id: id, kind: wkColumn, gap: gap, padding: padding, mainAlign: mainAlign, crossAlign: crossAlign,
         fixedW: fixedW, fixedH: fixedH, visible: visible, children: children)

proc wrap*(id = ""; gap = 0.0'f32; padding = EdgeInsets();
           mainAlign = maaStart; crossAlign = caaStart;
           fixedW = -1.0'f32; fixedH = -1.0'f32;
           children: seq[Widget] = @[]; visible = true): Widget =
  Widget(id: id, kind: wkWrap, gap: gap, padding: padding, mainAlign: mainAlign, crossAlign: crossAlign,
         fixedW: fixedW, fixedH: fixedH, visible: visible, children: children)

proc stack*(id = ""; padding = EdgeInsets(); alignX = 0.0'f32; alignY = 0.0'f32;
            fixedW = -1.0'f32; fixedH = -1.0'f32;
            children: seq[Widget] = @[]; visible = true): Widget =
  Widget(id: id, kind: wkStack, padding: padding, alignX: alignX, alignY: alignY,
         fixedW: fixedW, fixedH: fixedH, visible: visible, children: children)

proc expanded*(flex = 1'i32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkExpanded, flex: max(1'i32, flex), fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc flexible*(flex = 1'i32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkFlexible, flex: max(1'i32, flex), fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc padding*(pad: EdgeInsets; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkPadding, padding: pad, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc paddingBox*(pad: EdgeInsets; child: Widget; id = ""): Widget =
  ## Alias for `padding(pad, child, id)` (matches documented widget catalog name).
  padding(pad, child, id)

proc positioned*(posL = -1.0'f32; posT = -1.0'f32; posR = -1.0'f32; posB = -1.0'f32;
                child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkPositioned, posL: posL, posT: posT, posR: posR, posB: posB,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc constrainedBox*(minW = 0.0'f32; maxW = -1.0'f32; minH = 0.0'f32;
                     maxH = -1.0'f32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkConstrainedBox,
         minW: (if minW > 0.0'f32: minW else: 0.0'f32),
         maxW: (if maxW > 0.0'f32: maxW else: 0.0'f32),
         minH: (if minH > 0.0'f32: minH else: 0.0'f32),
         maxH: (if maxH > 0.0'f32: maxH else: 0.0'f32),
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc aspectRatio*(ratio = 1.0'f32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkAspectRatio, aspect: ratio,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc fittedBox*(fit = bfContain; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkFittedBox, fit: fit,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc fractionallySized*(wFactor = -1.0'f32; hFactor = -1.0'f32;
                        child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkFractionallySized, fracW: wFactor, fracH: hFactor,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc overflowBox*(maxW = -1.0'f32; maxH = -1.0'f32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkOverflowBox,
         maxW: (if maxW > 0.0'f32: maxW else: 0.0'f32),
         maxH: (if maxH > 0.0'f32: maxH else: 0.0'f32),
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc intrinsicWidthBox*(child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkIntrinsicWidth, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc intrinsicHeightBox*(child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkIntrinsicHeight, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc offstage*(offstage = true; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkOffstage, offstage: offstage,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc baselineBox*(child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkBaseline, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc align*(alignX = 0.5'f32; alignY = 0.5'f32; child: Widget; id = "";
            fixedW = -1.0'f32; fixedH = -1.0'f32): Widget =
  Widget(id: id, kind: wkAlign, alignX: alignX, alignY: alignY, fixedW: fixedW, fixedH: fixedH,
         visible: true, children: @[child])

proc center*(child: Widget; id = ""): Widget =
  align(0.5'f32, 0.5'f32, child, id = id)

proc sizedBox*(w = -1.0'f32; h = -1.0'f32; child: Widget = Widget(visible: false); id = ""): Widget =
  let ch = if child.visible or child.id.len > 0 or child.children.len > 0: @[child] else: @[]
  Widget(id: id, kind: wkSizedBox, fixedW: w, fixedH: h, visible: true, children: ch)

proc spacer*(id = ""): Widget =
  ## Expanding empty space: `expanded(child = sizedBox())` sugar (Phase 17).
  expanded(flex = 1'i32, child = sizedBox(), id = id)

proc container*(id = ""; bg = Color(); border = Color(); borderWidth = 0.0'f32; radius = 0.0'f32;
                padding = EdgeInsets(); fixedW = -1.0'f32; fixedH = -1.0'f32;
                clipChildren = false; theme = defaultDarkTheme();
                child: Widget = Widget(visible: false)): Widget =
  let sty = baseVisualStyle(theme, bg, border, theme.textMain, 500'i32, 0.0'f32, borderWidth, radius, EdgeInsets())
  let ch = if child.visible or child.id.len > 0 or child.children.len > 0: @[child] else: @[]
  Widget(id: id, kind: wkContainer, padding: padding, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, clipChildren: clipChildren, visible: true, children: ch)

proc divider*(id = ""; thickness = 1.0'f32; color = Color(); theme = defaultDarkTheme()): Widget =
  let c = if color.a > 0'u8: color else: theme.border
  let sty = baseVisualStyle(theme, c, Color(), theme.textMain, 400'i32, 12.0'f32, 0.0'f32, 0.0'f32)
  Widget(id: id, kind: wkDivider, fixedW: -1.0'f32, fixedH: max(1.0'f32, thickness),
         styleNormal: sty, hasExplicitStyle: true, visible: true)


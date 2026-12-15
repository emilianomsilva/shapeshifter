## Wave A (Phases 0-2) headless tests: intrinsic sizes, parity layout kinds,
## InheritedScope theme override, and retained lifecycle hooks.
## Mock measurer: runeLen(text) * fontSize * 0.5 (see tests/mocks/mock_backends).

import std/[tables, unicode]
import contracts/[events, geometry, nodes, style]
import core/[i18n, interaction]
import widgets/widgets
import ./mocks/mock_backends

type
  HitCounter = ref object
    count: int

proc parityWidget(id: string; kind: WidgetKind; child: Widget): Widget =
  ## Direct construction for parity kinds without catalog constructors.
  ## NOTE: fixedW/fixedH must be -1 (unset) and posL/posT/fracH -1 = unset.
  Widget(id: id, kind: kind, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc testIntrinsicSizes() =
  let meas = makeMockTextMeasurer()
  let store = initI18nStore()
  # Leaf text: 5 runes * 14 * 0.5 = 35 wide, one 17.5 line, no padding.
  let tHello = text(id = "tHello", text = "Hello")
  doAssert abs(intrinsicWidth(tHello, meas, store) - 35.0'f32) < 0.01'f32
  doAssert abs(intrinsicHeight(tHello, meas, store) - 17.5'f32) < 0.01'f32
  # Button: label 2 runes = 14 + style padding 16+16; height 17.5 + 8+8.
  let bOk = button(id = "bOk", text = "OK")
  doAssert abs(intrinsicWidth(bOk, meas, store) - 46.0'f32) < 0.01'f32
  doAssert abs(intrinsicHeight(bOk, meas, store) - 33.5'f32) < 0.01'f32
  # Row: sum widths + gap + padding; height = max child + padding.
  let r1 = row(id = "rIntr", gap = 10.0'f32, padding = padAll(10.0'f32), children = @[
    text(id = "tAA", text = "AA"), text(id = "tBBB", text = "BBB")])
  doAssert abs(intrinsicWidth(r1, meas, store) - 65.0'f32) < 0.01'f32
  doAssert abs(intrinsicHeight(r1, meas, store) - 37.5'f32) < 0.01'f32
  # Column: width = max child + padding; height = sum + gap + padding.
  let c1 = column(id = "cIntr", gap = 5.0'f32, padding = padAll(4.0'f32), children = @[
    text(id = "tAA2", text = "AA"), text(id = "tBBB2", text = "BBB")])
  doAssert abs(intrinsicWidth(c1, meas, store) - 29.0'f32) < 0.01'f32
  doAssert abs(intrinsicHeight(c1, meas, store) - 48.0'f32) < 0.01'f32
  # Padding: child + padding on both axes.
  let p1 = padding(padAll(10.0'f32), child = text(id = "tAA3", text = "AA"))
  doAssert abs(intrinsicWidth(p1, meas, store) - 34.0'f32) < 0.01'f32
  doAssert abs(intrinsicHeight(p1, meas, store) - 37.5'f32) < 0.01'f32
  # Stack: max child + padding.
  let s1 = stack(id = "sIntr", padding = padAll(2.0'f32), children = @[
    text(id = "tAA4", text = "AA"), text(id = "tBBBB", text = "BBBB")])
  doAssert abs(intrinsicWidth(s1, meas, store) - 32.0'f32) < 0.01'f32
  doAssert abs(intrinsicHeight(s1, meas, store) - 21.5'f32) < 0.01'f32

proc testParityLayoutKinds() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()

  # wkIntrinsicWidth: tight width from child intrinsic inside a loose Row.
  let iwTree = row(id = "iwRow", children = @[
    parityWidget("iwBox", wkIntrinsicWidth, text(id = "iwTxt", text = "AA"))])
  reconcileAndLayout(iwTree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["iwBox"].w - 14.0'f32) < 0.01'f32
  doAssert abs(rects["iwTxt"].w - 14.0'f32) < 0.01'f32

  # wkIntrinsicHeight: tight height from child intrinsic inside a Column.
  let ihTree = column(id = "ihCol", crossAlign = caaStart, children = @[
    parityWidget("ihBox", wkIntrinsicHeight, text(id = "ihTxt", text = "AA"))])
  reconcileAndLayout(ihTree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["ihBox"].h - 17.5'f32) < 0.01'f32
  doAssert abs(rects["ihTxt"].h - 17.5'f32) < 0.01'f32

  # wkConstrainedBox: minW/minH clamp the child up to 150x90.
  var cb = parityWidget("cbBox", wkConstrainedBox, text(id = "cbTxt", text = "AA"))
  cb.minW = 150.0'f32; cb.minH = 90.0'f32
  let cbTree = row(id = "cbRow", children = @[cb])
  reconcileAndLayout(cbTree, 500.0'f32, 200.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["cbBox"].w - 150.0'f32) < 0.01'f32
  doAssert abs(rects["cbBox"].h - 90.0'f32) < 0.01'f32

  # wkAspectRatio 2.0 in a bounded 400-wide column: 400x200.
  var ar = parityWidget("arBox", wkAspectRatio, text(id = "arTxt", text = "AA"))
  ar.aspect = 2.0'f32
  let arTree = column(id = "arCol", crossAlign = caaStart, children = @[ar])
  reconcileAndLayout(arTree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["arBox"].w - 400.0'f32) < 0.01'f32
  doAssert abs(rects["arBox"].h - 200.0'f32) < 0.01'f32

  # wkFractionallySized 0.5 of bounded width 400: tight 200 wide (-1 = unset H).
  var fr = parityWidget("frBox", wkFractionallySized, text(id = "frTxt", text = "AA"))
  fr.fracW = 0.5'f32; fr.fracH = -1.0'f32
  let frTree = column(id = "frCol", crossAlign = caaStart, children = @[fr])
  reconcileAndLayout(frTree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["frBox"].w - 200.0'f32) < 0.01'f32
  doAssert abs(rects["frTxt"].w - 200.0'f32) < 0.01'f32

  # wkOffstage: true -> min size and no child laid out; false -> passthrough.
  var offOn = parityWidget("offOn", wkOffstage, text(id = "offTxtOn", text = "AA"))
  offOn.offstage = true
  var offOff = parityWidget("offOff", wkOffstage, text(id = "offTxtOff", text = "AA"))
  offOff.offstage = false
  let offTree = column(id = "offCol", crossAlign = caaStart, children = @[offOn, offOff])
  reconcileAndLayout(offTree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["offOn"].w) < 0.01'f32 and abs(rects["offOn"].h) < 0.01'f32
  doAssert "offTxtOn" notin rects
  doAssert abs(rects["offTxtOff"].w - 14.0'f32) < 0.01'f32

  # wkPositioned in wkStack: right/bottom offsets place the 50x20 child at
  # (200-10-50, 100-5-20) = (140, 75).
  var pos = parityWidget("posBox", wkPositioned, sizedBox(w = 50.0'f32, h = 20.0'f32, id = "posChild"))
  pos.posL = -1.0'f32; pos.posT = -1.0'f32; pos.posR = 10.0'f32; pos.posB = 5.0'f32
  let stackTree = stack(id = "posStack", fixedW = 200.0'f32, fixedH = 100.0'f32, children = @[
    sizedBox(w = 200.0'f32, h = 100.0'f32, id = "bgBox"), pos])
  reconcileAndLayout(stackTree, 200.0'f32, 100.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["posBox"].w - 50.0'f32) < 0.01'f32
  doAssert abs(rects["posBox"].x - 140.0'f32) < 0.01'f32
  doAssert abs(rects["posBox"].y - 75.0'f32) < 0.01'f32

proc testCatalogConstructors() =
  let meas = makeMockTextMeasurer()
  let store = initI18nStore()
  let pad = paddingBox(padAll(4.0'f32), child = text(id = "pboxTxt", text = "AA"),
                       id = "pbox")
  doAssert pad.kind == wkPadding and pad.id == "pbox" and pad.padding.left == 4.0'f32
  let cb = constrainedBox(minW = 100.0'f32, maxW = 120.0'f32, minH = 80.0'f32,
                          maxH = 90.0'f32,
                          child = sizedBox(w = 200.0'f32, h = 200.0'f32, id = "cbKid"),
                          id = "cbBox2")
  doAssert cb.kind == wkConstrainedBox and cb.minW == 100.0'f32 and cb.maxW == 120.0'f32
  doAssert abs(intrinsicWidth(cb, meas, store) - 120.0'f32) < 0.01'f32
  doAssert abs(intrinsicHeight(cb, meas, store) - 90.0'f32) < 0.01'f32
  let ar = aspectRatio(ratio = 2.0'f32, child = text(id = "arKid2", text = "AA"), id = "arBox2")
  doAssert ar.kind == wkAspectRatio and ar.aspect == 2.0'f32
  let fb = fittedBox(fit = bfCover, child = text(id = "fbKid2", text = "AA"), id = "fbBox2")
  doAssert fb.kind == wkFittedBox and fb.fit == bfCover
  let fr = fractionallySized(wFactor = 0.5'f32, hFactor = -1.0'f32,
                             child = text(id = "frKid2", text = "AA"), id = "frBox2")
  doAssert fr.kind == wkFractionallySized and fr.fracW == 0.5'f32 and fr.fracH == -1.0'f32
  let ob = overflowBox(maxW = 180.0'f32, maxH = 60.0'f32,
                       child = sizedBox(w = 300.0'f32, h = 200.0'f32, id = "obKid2"),
                       id = "obBox2")
  doAssert ob.kind == wkOverflowBox and ob.maxW == 180.0'f32 and ob.maxH == 60.0'f32
  let iw = intrinsicWidthBox(child = text(id = "iwKid2", text = "AA"), id = "iwBox2")
  doAssert iw.kind == wkIntrinsicWidth
  let ih = intrinsicHeightBox(child = text(id = "ihKid2", text = "AA"), id = "ihBox2")
  doAssert ih.kind == wkIntrinsicHeight
  let off = offstage(offstage = true, child = text(id = "offKid2", text = "AA"), id = "offBox2")
  doAssert off.kind == wkOffstage and off.offstage
  let bl = baselineBox(child = text(id = "blKid2", text = "AA"), id = "blBox2")
  doAssert bl.kind == wkBaseline
  let pos = positioned(posL = 10.0'f32, posT = 20.0'f32,
                       child = sizedBox(w = 30.0'f32, h = 15.0'f32, id = "posKid2"),
                       id = "posBox2")
  doAssert pos.kind == wkPositioned and pos.posL == 10.0'f32 and pos.posT == 20.0'f32
  let img = imageBox(id = "imgBox2", imageId = "asset", fit = bfCover,
                     fixedW = 100.0'f32, fixedH = 50.0'f32)
  doAssert img.kind == wkImage and img.imgId == "asset" and img.fit == bfCover
  doAssert img.fixedW == 100.0'f32 and img.fixedH == 50.0'f32
  let tipA = toolTip(id = "tipA", child = text(id = "tipKidA", text = "AA"), text = "HintA",
                     triggerId = "tipKidA", open = true)
  doAssert tipA.kind == wkTooltip and tipA.text == "HintA" and tipA.children.len == 1
  doAssert tipA.triggerId == "tipKidA" and tipA.overlayOpen

  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()
  let tree = column(id = "catCol", crossAlign = caaStart, children = @[
    constrainedBox(minW = 100.0'f32, maxW = 120.0'f32, minH = 80.0'f32, maxH = 90.0'f32,
                   child = sizedBox(w = 200.0'f32, h = 200.0'f32, id = "cbKidLay"),
                   id = "cbLay"),
    aspectRatio(ratio = 2.0'f32, child = text(id = "arKidLay", text = "AA"), id = "arLay"),
    fittedBox(fit = bfContain, child = text(id = "fbKidLay", text = "AA"), id = "fbLay"),
    fractionallySized(wFactor = 0.5'f32, hFactor = -1.0'f32,
                      child = text(id = "frKidLay", text = "AA"), id = "frLay"),
    overflowBox(maxW = 180.0'f32, maxH = 60.0'f32,
                child = sizedBox(w = 300.0'f32, h = 200.0'f32, id = "obKidLay"),
                id = "obLay"),
    intrinsicWidthBox(child = text(id = "iwKidLay", text = "AA"), id = "iwLay"),
    offstage(offstage = true, child = text(id = "offKidLay", text = "AA"), id = "offLay"),
    baselineBox(child = text(id = "blKidLay", text = "AA"), id = "blLay")])
  reconcileAndLayout(tree, 400.0'f32, 600.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["cbLay"].w - 120.0'f32) < 0.01'f32
  doAssert abs(rects["cbLay"].h - 90.0'f32) < 0.01'f32
  doAssert abs(rects["arLay"].w - 400.0'f32) < 0.01'f32
  doAssert abs(rects["arLay"].h - 200.0'f32) < 0.01'f32
  doAssert abs(rects["fbLay"].w - 14.0'f32) < 0.01'f32
  doAssert abs(rects["frLay"].w - 200.0'f32) < 0.01'f32
  doAssert abs(rects["obLay"].w - 180.0'f32) < 0.01'f32
  doAssert abs(rects["obLay"].h - 60.0'f32) < 0.01'f32
  doAssert abs(rects["iwLay"].w - 14.0'f32) < 0.01'f32
  doAssert "offKidLay" notin rects
  let posStack = stack(id = "posCatStack", fixedW = 200.0'f32, fixedH = 100.0'f32,
                       children = @[positioned(posL = 10.0'f32, posT = 20.0'f32,
                         child = sizedBox(w = 30.0'f32, h = 15.0'f32, id = "posKidLay"),
                         id = "posLay")])
  reconcileAndLayout(posStack, 200.0'f32, 100.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["posLay"].x - 10.0'f32) < 0.01'f32
  doAssert abs(rects["posLay"].y - 20.0'f32) < 0.01'f32

proc testScopeUnits() =
  let dark = defaultDarkTheme()
  let light = defaultLightTheme()
  let s0 = defaultScope()
  doAssert abs(s0.textScale - 1.0'f32) < 0.001'f32
  doAssert s0.direction == ldLtr and s0.generation == 0'i32
  doAssert not s0.hasTheme and not s0.hasDirection
  let s1 = scopeWithTheme(s0, light)
  doAssert s1.hasTheme and s1.generation == 1'i32
  doAssert s1.theme.bgApp == light.bgApp
  doAssert themeOf(s0, light).bgApp == light.bgApp # fallback when unset
  doAssert themeOf(s1, dark).bgApp == light.bgApp  # scope wins over param
  var s2 = s0
  s2.textScale = 2.0'f32
  doAssert abs(effectiveFontSize(s2, 13.0'f32) - 26.0'f32) < 0.01'f32
  doAssert abs(effectiveFontSize(s0, 0.4'f32) - 1.0'f32) < 0.001'f32 # floored
  let s3 = scopeWithWindow(s0, 800.0'f32, 600.0'f32)
  doAssert abs(s3.winW - 800.0'f32) < 0.01'f32 and abs(s3.winH - 600.0'f32) < 0.01'f32
  let s4 = scopeWithDirection(s0, ldRtl)
  doAssert s4.hasDirection and s4.direction == ldRtl
  doAssert stateKey("button", "b1") == "button/b1"

proc testScopeThemeEmission() =
  let meas = makeMockTextMeasurer()
  let dark = defaultDarkTheme()
  let light = defaultLightTheme()
  proc buildScopeTree(): Widget =
    var btn = Widget(id: "scopeBtn", kind: wkButton, fixedW: -1.0'f32, fixedH: -1.0'f32,
                     visible: true, text: "Scope")
    var vl = Widget(id: "scopeList", kind: wkVirtualList, fixedW: -1.0'f32, fixedH: -1.0'f32,
                    visible: true, listItemCount: 3'i32, listRowHeight: 28.0'f32)
    column(id = "scopeRoot", crossAlign = caaStart, children = @[btn, vl])
  # Non-explicit styles take textColor from the effective theme; viewport
  # colors come straight from it. NOTE: styleNormal.bgColor is transparent
  # for non-explicit widgets by design, so textColor/viewport prove effTheme.
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  let lightScope = scopeWithTheme(defaultScope(), light)
  reconcileAndLayout(buildScopeTree(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas,
                     theme = dark, scope = lightScope)
  let btnIdx = findNodeIndex(nodes, "scopeBtn")
  let vlIdx = findNodeIndex(nodes, "scopeList")
  doAssert btnIdx >= 0 and nodes[btnIdx].styleNormal.textColor == light.textMain
  doAssert vlIdx >= 0 and nodes[vlIdx].viewport.rowHoverColor == light.bgElevated
  # Default scope: no override, the theme parameter (dark) is used.
  var retained2 = initRetainedStore()
  var nodes2: seq[InteractiveNode] = @[]
  var input2 = UiInputState()
  var evs2: seq[UiEvent] = @[]
  reconcileAndLayout(buildScopeTree(), 400.0'f32, 300.0'f32, retained2, nodes2, input2, evs2, meas,
                     theme = dark)
  let btnIdx2 = findNodeIndex(nodes2, "scopeBtn")
  doAssert btnIdx2 >= 0 and nodes2[btnIdx2].styleNormal.textColor == dark.textMain

proc testLifecycleHooks() =
  let meas = makeMockTextMeasurer()
  let mounts = HitCounter(count: 0)
  let unmounts = HitCounter(count: 0)
  proc buildLifeTree(show: bool): Widget =
    var ch: seq[Widget] = @[]
    if show:
      var b = button(id = "lifeBtn", text = "Life")
      b.onMountHook = proc () {.closure.} = inc mounts.count
      b.onUnmountHook = proc () {.closure.} = inc unmounts.count
      b.focusGroup = "grpA"
      ch.add(b)
    column(id = "lifeCol", children = ch)
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(buildLifeTree(true), 400.0'f32, 200.0'f32, retained, nodes, input, evs, meas)
  doAssert mounts.count == 1
  doAssert "lifeBtn" in retained and retained["lifeBtn"].focusGroupR == "grpA"
  # Rebuild with the same id: entry exists, mount does not fire again.
  reconcileAndLayout(buildLifeTree(true), 400.0'f32, 200.0'f32, retained, nodes, input, evs, meas)
  doAssert mounts.count == 1 and unmounts.count == 0
  # Removal sweeps the entry and fires unmount exactly once.
  reconcileAndLayout(buildLifeTree(false), 400.0'f32, 200.0'f32, retained, nodes, input, evs, meas)
  doAssert unmounts.count == 1 and "lifeBtn" notin retained
  reconcileAndLayout(buildLifeTree(false), 400.0'f32, 200.0'f32, retained, nodes, input, evs, meas)
  doAssert unmounts.count == 1

proc testUtf8Intrinsic() =
  let meas = makeMockTextMeasurer()
  let store = initI18nStore()
  doAssert "ação".runeLen == 4 and "日本語".runeLen == 3 and "€100".runeLen == 4
  doAssert abs(intrinsicWidth(text(id = "uA", text = "ação"), meas, store) - 28.0'f32) < 0.01'f32
  doAssert abs(intrinsicWidth(text(id = "uJ", text = "日本語"), meas, store) - 21.0'f32) < 0.01'f32
  doAssert abs(intrinsicWidth(text(id = "uE", text = "€100"), meas, store) - 28.0'f32) < 0.01'f32
  doAssert abs(intrinsicWidth(text(id = "uU", text = "über"), meas, store) - 28.0'f32) < 0.01'f32

proc testScopeTextScaleAndDirection() =
  let meas = makeMockTextMeasurer()
  let th = defaultDarkTheme()
  proc buildScope(): Widget =
    column(id = "scopeTSRoot", crossAlign = caaStart, children = @[
      row(id = "scopeRtlRow", gap = 0.0'f32, children = @[
        sizedBox(w = 50.0'f32, h = 20.0'f32, id = "sBoxA"),
        sizedBox(w = 50.0'f32, h = 20.0'f32, id = "sBoxB")]),
      text(id = "scopeTsTxt", text = "Hello", theme = th)])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()
  reconcileAndLayout(buildScope(), 400.0'f32, 300.0'f32, retained, nodes, input,
                     evs, meas, theme = th, layoutRects = addr rects)
  doAssert abs(rects["sBoxA"].x) < 0.01'f32 and abs(rects["sBoxB"].x - 50.0'f32) < 0.01'f32
  let ltrTxt = nodes[findNodeIndex(nodes, "scopeTsTxt")]
  doAssert abs(ltrTxt.styleNormal.fontSize - 14.0'f32) < 0.01'f32
  doAssert ltrTxt.styleNormal.textAlign == taLeft
  var scaleScope = defaultScope()
  scaleScope.textScale = 2.0'f32
  var retainedS = initRetainedStore()
  var nodesS: seq[InteractiveNode] = @[]
  reconcileAndLayout(buildScope(), 400.0'f32, 300.0'f32, retainedS, nodesS, input,
                     evs, meas, theme = th, scope = scaleScope)
  let sTxt = nodesS[findNodeIndex(nodesS, "scopeTsTxt")]
  doAssert abs(sTxt.styleNormal.fontSize - 28.0'f32) < 0.01'f32
  doAssert abs(sTxt.styleNormal.lineHeight - 35.0'f32) < 0.01'f32
  doAssert abs(sTxt.rect.w - 70.0'f32) < 0.01'f32
  doAssert abs(sTxt.rect.h - 35.0'f32) < 0.01'f32
  let rtlScope = scopeWithDirection(defaultScope(), ldRtl)
  var retainedR = initRetainedStore()
  var nodesR: seq[InteractiveNode] = @[]
  var rectsR = initTable[string, Rect]()
  reconcileAndLayout(buildScope(), 400.0'f32, 300.0'f32, retainedR, nodesR, input,
                     evs, meas, theme = th, scope = rtlScope, layoutRects = addr rectsR)
  doAssert abs(rectsR["sBoxB"].x) < 0.01'f32 and abs(rectsR["sBoxA"].x - 50.0'f32) < 0.01'f32
  doAssert nodesR[findNodeIndex(nodesR, "scopeTsTxt")].styleNormal.textAlign == taRight

proc runWidgetsParityATests*() =
  testIntrinsicSizes()
  testParityLayoutKinds()
  testCatalogConstructors()
  testScopeUnits()
  testScopeThemeEmission()
  testScopeTextScaleAndDirection()
  testLifecycleHooks()
  testUtf8Intrinsic()
  echo "test_widgets_parity_a.nim passed (intrinsic sizes/layout, parity kinds, catalog constructors, InheritedScope + theme/textScale/direction, lifecycle hooks, UTF-8 intrinsics)."

when isMainModule:
  runWidgetsParityATests()

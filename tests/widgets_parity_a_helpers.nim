## Tail helpers for tests/test_widgets_parity_a.nim (UTF-8 intrinsics and scoped text scale/direction).

import std/[tables, unicode]
import contracts/[events, geometry, nodes, style]
import core/[i18n, interaction]
import widgets/widgets
import ./mocks/mock_backends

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

proc runWidgetsParityATail*() =
  testUtf8Intrinsic()
  testScopeTextScaleAndDirection()

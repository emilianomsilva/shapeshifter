## Shared helpers and animation/notifier coverage for tests/test_direct_coverage_widgets.nim.

import std/[tables, unicode]
import contracts/[geometry, i18n_types, style]
import core/[draw_builder, i18n]
import widgets/[animation, notifier, widgets_core]


const
  Ink* = Color(r: 10'u8, g: 20'u8, b: 30'u8, a: 255'u8)
  Paper* = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc near*(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.02'f32

proc testAnimationAndNotifier() =
  doAssert curveValue(0'i32, 0.25'f32) == 0.25'f32 and curveValue(1'i32, 0.5'f32) == 0.25'f32 and
           curveValue(2'i32, 0.5'f32) == 0.75'f32 and curveValue(3'i32, 0.5'f32) == 0.5'f32 and
           curveValue(99'i32, 2.0'f32) == 1.0'f32 and curveValue(0'i32, -1.0'f32) == 0.0'f32
  var ctl = initAnimationController(1.0'f32)
  doAssert not ctl.playing and near(ctl.duration, 1.0'f32)
  startController(ctl, 2'i32)
  doAssert ctl.playing and ctl.curve == 2'i32 and ctl.value == 0.0'f32
  doAssert stepController(ctl, 0.5'f32) and near(ctl.value, 0.5'f32) and
           near(controllerValue(ctl), 0.75'f32)
  doAssert not stepController(ctl, 0.5'f32) and ctl.value == 1.0'f32 and not ctl.playing
  doAssert not stepController(ctl, 0.1'f32)
  startController(ctl)
  stopController(ctl)
  doAssert not ctl.playing
  doAssert tweenFloat(-10.0'f32, 10.0'f32, 2.0'f32) == 10.0'f32
  let tc = tweenColor(Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8),
                     Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), 0.5'f32)
  doAssert abs(int(tc.r) - 128) <= 1 and tc.a == 255'u8
  var st = RetainedWidgetState(animFrom: 0.0'f32, animTo: 1.0'f32,
    animElapsed: 0.5'f32, animDurationR: 1.0'f32, animActive: true)
  doAssert near(currentAnimValue(st), 0.75'f32) and near(animProgressEased(st), 0.75'f32)
  stepAnimState(st, 0.5'f32)
  doAssert not st.animActive and near(st.animElapsed, 1.0'f32)
  let instant = RetainedWidgetState(animFrom: 0.0'f32, animTo: 0.4'f32, animDurationR: 0.0'f32)
  doAssert currentAnimValue(instant) == 0.4'f32 and animProgressEased(instant) == 1.0'f32
  var ret = initRetainedStore()
  doAssert touchAnimState(ret, "a1", "", 0.0'f32, 1.0'f32) == 0.0'f32
  doAssert touchAnimState(ret, "a1", "", 1.0'f32, 1.0'f32) == 0.0'f32
  var sa = ret["a1"]
  sa.animElapsed = 0.5'f32
  sa.animActive = true
  ret["a1"] = sa
  doAssert near(touchAnimState(ret, "a1", "", 1.0'f32, 1.0'f32), 0.75'f32)
  var zeroRet = initRetainedStore()
  discard touchAnimState(zeroRet, "z", "", 0.0'f32, 0.0'f32)
  doAssert touchAnimState(zeroRet, "z", "", 1.0'f32, 0.0'f32) == 1.0'f32
  var retC = initRetainedStore()
  let c0 = touchAnimStateContainer(retC, "box", "", 0.5'f32, 10.0'f32, 20.0'f32, Ink, 1.0'f32)
  doAssert near(c0.opacity, 0.5'f32) and near(c0.w, 10.0'f32) and near(c0.h, 20.0'f32) and
           c0.bg == Ink
  let c1 = touchAnimStateContainer(retC, "box", "", 1.0'f32, 20.0'f32, 40.0'f32, Paper, 1.0'f32)
  doAssert near(c1.opacity, 0.5'f32) and near(c1.w, 10.0'f32) and c1.bg == Ink
  var sb = retC["box"]
  sb.animElapsed = 0.5'f32
  retC["box"] = sb
  let c2 = touchAnimStateContainer(retC, "box", "", 1.0'f32, 20.0'f32, 40.0'f32, Paper, 1.0'f32)
  doAssert near(c2.opacity, 0.875'f32) and near(c2.w, 17.5'f32) and near(c2.h, 35.0'f32) and
           c2.bg.r > Ink.r and c2.bg.r < Paper.r
  var swRet = initRetainedStore()
  doAssert switcherOpacity(swRet, "sw", "", "childA", 1.0'f32) == 1.0'f32
  doAssert switcherOpacity(swRet, "sw", "", "childB", 1.0'f32) == 0.0'f32
  var sws = swRet["sw"]
  sws.animElapsed = 0.5'f32
  swRet["sw"] = sws
  doAssert near(switcherOpacity(swRet, "sw", "", "childB", 1.0'f32), 0.75'f32)
  var built = -1.0'f32
  startController(ctl)
  discard stepController(ctl, 0.5'f32)
  let ab = animatedBuilder("ab", ctl, proc (v: float32): Widget {.closure.} =
    built = v
    text(id = "inner", text = "x"))
  doAssert ab.kind == wkAnimatedBuilder and ab.children.len == 1 and
           near(built, controllerValue(ctl))
  let ao = animatedOpacity("ao", text(id = "c", text = "C"), 2.0'f32, duration = -1.0'f32)
  doAssert ao.kind == wkAnimatedContainer and ao.progValue == 1.0'f32 and ao.animDuration == 0.0'f32
  let ac = animatedContainer("ac", text(id = "c", text = "C"), -1.0'f32)
  doAssert ac.kind == wkAnimatedContainer and ac.progValue == 0.0'f32
  doAssert animatedSwitcher("as", text(id = "c", text = "C")).kind == wkAnimatedSwitcher
  let th = defaultDarkTheme()
  var n = newValueNotifier(1)
  var seen: seq[int] = @[]
  n.addListener(proc (v: int) {.closure.} = seen.add(v))
  n.addListener(nil)
  doAssert n.listenerCount() == 1 and n.getValue() == 1
  n.setValue(1)
  n.updateValue(proc (v: int): int {.closure.} = v * 3)
  doAssert seen == @[1, 3] and n.getValue() == 3
  n.updateValue(nil)
  n.clearListeners()
  n.setValue(9)
  doAssert seen.len == 2 and n.getValue() == 9
  var nilN: ValueNotifier[string]
  doAssert nilN.getValue() == "" and nilN.listenerCount() == 0
  nilN.setValue("x")
  nilN.clearListeners()
  nilN.addListener(nil)
  nilN.updateValue(nil)
  doAssert loadingSnapshot[int]().kind == skLoading
  let ds = dataSnapshot("coração")
  doAssert ds.kind == skData and ds.data == "coração"
  let es = errorSnapshot[string]("falha")
  doAssert es.kind == skError and es.error == "falha"
  let lw = text(id = "l", text = "L")
  let cw = text(id = "c", text = "C")
  let ew = text(id = "e", text = "E")
  doAssert snapshotHost("s1", 1'i32, lw, cw, ew).children[0].id == "c"
  doAssert snapshotHost("s2", 2'i32, lw, cw, ew).children[0].id == "e"
  doAssert snapshotHost("s3", 7'i32, lw, cw, ew).children[0].id == "l"
  let hsData = snapshotString("sd", ds, theme = th)
  doAssert hsData.kind == wkSnapshot and hsData.snapKind == 1'i32 and
           hsData.children[0].id == "sd:data" and hsData.children[0].text == "coração"
  let hsErr = snapshotString("se", es, theme = th)
  doAssert hsErr.snapKind == 2'i32 and hsErr.children[0].id == "se:error" and
           hsErr.children[0].styleNormal.textColor == th.danger
  let hsLoad = snapshotString("sl", loadingSnapshot[string](), theme = th)
  doAssert hsLoad.snapKind == 0'i32 and hsLoad.children[0].kind == wkRow and
           hsLoad.children[0].children.len == 2 and
           hsLoad.children[0].children[0].kind == wkProgress and
           hsLoad.children[0].children[0].progIndeterminate



proc testMonoTextMetricsAndFitCache() =
  ## Regression: monospace style width must use the mono face (leafTextInfo),
  ## and fitTextToWidthCached must key on mono + letterSpacing and report the
  ## spacing-aware fitted width.
  let dualMeas: TextMeasurer = proc (text: string; fontSize: float32;
                                     fontWeight: int32; mono: bool): float32 =
    discard fontSize; discard fontWeight
    float32(text.runeLen) * (if mono: 10.0'f32 else: 6.0'f32)
  let store = initI18nStore()
  var monoText = text(id = "monoW", text = "AB")
  monoText.styleNormal.monospace = true
  doAssert abs(intrinsicWidth(monoText, dualMeas, store) - 20.0'f32) < 0.01'f32
  var propText = text(id = "propW", text = "AB")
  doAssert abs(intrinsicWidth(propText, dualMeas, store) - 12.0'f32) < 0.01'f32
  let propFit = fitTextToWidthCached("Ação", 100.0'f32, 14.0'f32, 400'i32,
                                     opEllipsis, 10.0'f32, dualMeas, 0.0'f32, false)
  let monoFit = fitTextToWidthCached("Ação", 100.0'f32, 14.0'f32, 400'i32,
                                     opEllipsis, 10.0'f32, dualMeas, 0.0'f32, true)
  doAssert propFit.fittedText == "Ação" and abs(propFit.fittedWidth - 24.0'f32) < 0.01'f32
  doAssert monoFit.fittedText == "Ação" and abs(monoFit.fittedWidth - 40.0'f32) < 0.01'f32
  let spaced = fitTextToWidthCached("AB", 200.0'f32, 14.0'f32, 400'i32,
                                    opEllipsis, 10.0'f32, dualMeas, 2.0'f32, true)
  doAssert abs(spaced.fittedWidth - 22.0'f32) < 0.01'f32
  let tightMono = fitTextToWidthCached("Ação", 30.0'f32, 14.0'f32, 400'i32,
                                       opEllipsis, 10.0'f32, dualMeas, 0.0'f32, true)
  doAssert tightMono.fittedText != "Ação" and tightMono.fittedWidth <= 30.5'f32

proc runDirectCoverageWidgetsTail*() =
  testAnimationAndNotifier()
  testMonoTextMetricsAndFitCache()

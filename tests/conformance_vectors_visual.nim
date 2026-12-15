## Conformance vector extensions for ADR-015 (visuals/draw) and ADR-016 (text).
## Pure deterministic core checks driven by JSON vectors; no OS/GPU imports.

import std/[json, tables, unicode]
import contracts/[draw_cmd, events, geometry, nodes, style]
import core/[animator, draw_builder, i18n, text_input, widgets_forms]
import ./mocks/mock_backends
import ./conformance_vectors_common
import ./conformance_vectors_events
import ./conformance_vectors_views

proc capName(c: StrokeCapKind): string =
  case c
  of scButt: "butt"
  of scRound: "round"
  of scSquare: "square"

proc joinName(j: StrokeJoinKind): string =
  case j
  of sjMiter: "miter"
  of sjRound: "round"
  of sjBevel: "bevel"

proc parsePolicy(s: string): OverflowPolicy =
  case s
  of "ellipsis": opEllipsis
  of "clip": opClip
  of "shrinkToFit": opShrinkToFit
  else: raise newException(ValueError, "Unknown policy: " & s)

proc toImages(arr: JsonNode): seq[ImageAsset] =
  if arr != nil and arr.kind == JArray:
    for im in arr:
      result.add(ImageAsset(id: im["id"].getStr(), mimeType: im["mimeType"].getStr(),
        dataBase64: im["dataBase64"].getStr(),
        width: int32(im["width"].getInt()), height: int32(im["height"].getInt())))

proc runPhase7Adr015Vectors*(suite: JsonNode) =
  let a = suite["adr015"]
  let measure = makeMockTextMeasurer()

  for c in a["flattenCases"]:
    var pts: seq[float32] = @[]
    for v in c["points"]: pts.add(jF(v))
    let got = flattenVectorOp(int32(c["opKind"].getInt()), pts, c["closed"].getBool())
    let nm = c["name"].getStr()
    doAssert got.len == c["expectedCount"].getInt(), nm & " count " & $got.len
    if got.len >= 2:
      doAssert near(got[0], jF(c["first"][0])) and near(got[1], jF(c["first"][1])), nm & " first"
      doAssert near(got[^2], jF(c["last"][0])) and near(got[^1], jF(c["last"][1])), nm & " last"
    if c.hasKey("midIndex"):
      let mi = c["midIndex"].getInt()
      doAssert near(got[mi], jF(c["mid"][0])) and near(got[mi + 1], jF(c["mid"][1])), nm & " mid"

  for c in a["capJoinCases"]:
    let input = int32(c["input"].getInt())
    let got = if c["kind"].getStr() == "cap": capName(strokeCapOf(input))
              else: joinName(strokeJoinOf(input))
    doAssert got == c["expected"].getStr(), "cap/join mismatch"

  let pc = a["pathContract"]
  var dash: seq[float32] = @[]
  for v in pc["dashArray"]: dash.add(jF(v))
  let pathCmd = DrawCmd(kind: cmdPath, fillRule: frEvenOdd, strokeCap: scRound,
                        strokeJoin: sjBevel, dashArray: dash)
  let pv = pathView(pathCmd)
  doAssert ord(pv.fillRule) == pc["fillRuleOrdinal"].getInt()
  doAssert ord(pv.strokeCap) == pc["strokeCapOrdinal"].getInt()
  doAssert ord(pv.strokeJoin) == pc["strokeJoinOrdinal"].getInt()
  doAssert pv.dashArray.len == dash.len and pv.dashArray[0] == dash[0]
  let dpv = pathView(DrawCmd(kind: cmdPath))
  doAssert dpv.fillRule == frNonZero and dpv.strokeCap == scButt and
    dpv.strokeJoin == sjMiter and dpv.dashArray.len == 0

  let lc = a["layerContract"]
  let push = DrawCmd(kind: cmdLayerPush, layerRect: jRect(lc["rect"]),
                     layerOpacity: jF(lc["opacity"]),
                     backdropBlurRadius: jF(lc["backdropBlur"]),
                     layerRadii: jRadii(lc["radii"]), hasLayerRadii: true)
  let pop = DrawCmd(kind: cmdLayerPop)
  doAssert push.kind == cmdLayerPush and pop.kind == cmdLayerPop
  let lv = layerView(push)
  assertRectNear(lv.layerRect, jRect(lc["rect"]), "layer rect")
  doAssert near(lv.layerOpacity, jF(lc["opacity"]))
  doAssert near(lv.backdropBlurRadius, jF(lc["backdropBlur"]))
  doAssert lv.hasLayerRadii and near(lv.layerRadii.topRight, 8.0'f32)
  let dlv = layerView(DrawCmd(kind: cmdLayerPush))
  doAssert dlv.layerOpacity == 0.0'f32 and dlv.backdropBlurRadius == 0.0'f32 and
    not dlv.hasLayerRadii

  for c in a["styleEmissionCases"]:
    let nm = c["name"].getStr()
    var nodes: seq[InteractiveNode] = @[]
    for jn in c["nodes"]: nodes.add(jNode(jn))
    var scr = buildScreen(nodes, toImages(c.getOrDefault("images")))
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](), measure, cmds)
    assertCmdTags(cmds, c["expectedCommands"], nm)

    if c.hasKey("expectedShadows"):
      for es in c["expectedShadows"]:
        let cmd = cmds[es["index"].getInt()]
        doAssert cmd.kind == cmdShadow
        let sv = shadowView(cmd)
        assertRectNear(sv.shadowRect, jRect(es["rect"]), nm & " shadow rect")
        doAssert near(sv.offsetX, jF(es["offsetX"])) and near(sv.offsetY, jF(es["offsetY"]))
        doAssert near(sv.blurRadius, jF(es["blurRadius"])) and
          near(sv.spreadRadius, jF(es["spreadRadius"]))
        doAssert sv.shadowColor.a == uint8(es["alpha"].getInt())
    if c.hasKey("expectedOutline"):
      let eo = c["expectedOutline"]
      let cmd = cmds[eo["index"].getInt()]
      doAssert cmd.kind == cmdRect
      let rv = rectView(cmd)
      assertRectNear(rv.rect, jRect(eo["rect"]), nm & " outline rect")
      doAssert near(rv.borderWidth, jF(eo["borderWidth"]))
      doAssert near(rv.radius, jF(eo["radius"]))
      doAssert rv.radii.topLeft == jF(eo["radii"]["topLeft"]) and
        rv.radii.bottomLeft == jF(eo["radii"]["bottomLeft"])
      doAssert rv.borderColor == jColor(eo["color"])
      doAssert rv.fillColor.a == 0'u8
      doAssert rv.hasRadii == eo["hasRadii"].getBool()
      doAssert rv.hasEdgeBorders == eo["hasEdgeBorders"].getBool()
    if c.hasKey("expectedRects"):
      for er in c["expectedRects"]:
        let cmd = cmds[er["index"].getInt()]
        doAssert cmd.kind == cmdRect
        let rv = rectView(cmd)
        assertRectNear(rv.rect, jRect(er["rect"]), nm & " rect")
        doAssert rv.fillColor == jColor(er["fillColor"]), nm & " fill"
        doAssert near(rv.borderWidth, jF(er["borderWidth"]))
        doAssert near(rv.radius, jF(er["radius"]))
        doAssert rv.hasRadii == er["hasRadii"].getBool()
    if c.hasKey("expectedTexts"):
      for et in c["expectedTexts"]:
        let cmd = cmds[et["index"].getInt()]
        doAssert cmd.kind == cmdText
        let tv = textView(cmd)
        doAssert tv.text == et["text"].getStr(), nm & " text=" & tv.text
        doAssert near(tv.x, jF(et["x"])) and near(tv.y, jF(et["y"])), nm & " xy"
        doAssert near(tv.lineHeight, jF(et["lineHeight"]))
        doAssert near(tv.fontSize, jF(et["fontSize"]))
        doAssert tv.fontWeight == int32(et["fontWeight"].getInt())
        doAssert near(tv.letterSpacing, jF(et["letterSpacing"]))
        doAssert tv.fontRole == int32(et["fontRole"].getInt())
        doAssert tv.monospace == et["monospace"].getBool()
        doAssert tv.color == jColor(et["color"])
    if c.hasKey("expectedPaths"):
      for ep in c["expectedPaths"]:
        let cmd = cmds[ep["index"].getInt()]
        doAssert cmd.kind == cmdPath
        let pv = pathView(cmd)
        doAssert pv.points.len == ep["pointsLen"].getInt(), nm & " path len"
        doAssert near(pv.points[0], jF(ep["first"][0])) and
          near(pv.points[1], jF(ep["first"][1])), nm & " path first"
        if ep.hasKey("midIndex"):
          let mi = ep["midIndex"].getInt()
          doAssert near(pv.points[mi], jF(ep["mid"][0])) and
            near(pv.points[mi + 1], jF(ep["mid"][1])), nm & " path mid"
        doAssert pv.closed == ep["closed"].getBool()
        doAssert near(pv.strokeWidth, jF(ep["strokeWidth"]))
        doAssert capName(pv.strokeCap) == ep["cap"].getStr()
        doAssert joinName(pv.strokeJoin) == ep["join"].getStr()
        doAssert pv.strokeColor == jColor(ep["strokeColor"])
    if c.hasKey("expectedImages"):
      for ei in c["expectedImages"]:
        let cmd = cmds[ei["index"].getInt()]
        doAssert cmd.kind == cmdImage
        let iv = imageView(cmd)
        doAssert iv.imageId == ei["imageId"].getStr()
        assertRectNear(iv.imageRect, jRect(ei["rect"]), nm & " image rect")
        doAssert iv.hasSrcRect == ei["hasSrcRect"].getBool()
        assertRectNear(iv.srcRect, jRect(ei["srcRect"]), nm & " srcRect")
        if ei.hasKey("tintWhite") and ei["tintWhite"].getBool():
          doAssert iv.tint == Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

  for c in a["imageFitCases"]:
    let nm = c["name"].getStr()
    let got = fitImageRect(jRect(c["dst"]), int32(c["srcW"].getInt()),
                           int32(c["srcH"].getInt()), parseBoxFit(c["fit"].getStr()))
    assertRectNear(got.rect, jRect(c["expectedRect"]), nm & " fit rect")
    doAssert got.hasSrcRect == c["expectedHasSrcRect"].getBool(), nm & " hasSrcRect"
    assertRectNear(got.srcRect, jRect(c["expectedSrcRect"]), nm & " srcRect")

  for c in a["rotationCases"]:
    let got = applyTransformToRect(jRect(c["rect"]), jTransform(c["transform"]))
    assertRectNear(got, jRect(c["expectedRect"]), c["name"].getStr())

  for c in a["composeCases"]:
    let nm = c["name"].getStr()
    let got = composeTransform(jTransform(c["outer"]), jTransform(c["inner"]))
    doAssert near(got.translateX, jF(c["expectedTranslateX"])), nm & " tx"
    doAssert near(got.translateY, jF(c["expectedTranslateY"])), nm & " ty"
    doAssert near(got.scaleX, jF(c["expectedScaleX"])), nm & " sx"
    doAssert near(got.scaleY, jF(c["expectedScaleY"])), nm & " sy"
    doAssert near(got.rotationRad, jF(c["expectedRotationRad"])), nm & " rot"

  let sp = a["selectPopup"]
  let sel = jNode(sp["node"])
  var popCmds: seq[DrawCmd] = @[]
  emitSelectPopupDrawCmds(sel, sel.styleNormal, UiInputState(), 1.0'f32, measure,
                          jF(sp["maxWinH"]), popCmds)
  doAssert popCmds.len >= 6
  doAssert popCmds[0].kind == cmdShadow
  doAssert popCmds[1].kind == cmdRect
  assertRectNear(rectView(popCmds[1]).rect, jRect(sp["expectedPopupRect"]), "popup rect")
  doAssert popCmds[2].kind == cmdClipPush
  let cv = clipView(popCmds[2])
  doAssert cv.hasClipRadii
  assertRectNear(cv.clipRect, jRect(sp["expectedPopupRect"]), "popup clip")
  let rr = jF(sp["expectedClipRadius"])
  doAssert near(cv.clipRadii.topLeft, rr) and near(cv.clipRadii.bottomRight, rr)
  doAssert popCmds[^1].kind == cmdClipPop
  var texts: seq[string] = @[]
  for c in popCmds:
    if c.kind == cmdText: texts.add(textView(c).text)
  for expText in sp["expectedTexts"]:
    doAssert expText.getStr() in texts, "popup missing text " & expText.getStr()
  echo "  phase7 adr015 vectors passed"

proc runPhase9Adr016Vectors*(suite: JsonNode) =
  let a = suite["adr016"]
  let measure = makeMockTextMeasurer()

  for c in a["fitCases"]:
    let nm = c["name"].getStr()
    let (ft, fsz, clip) = fitTextToWidth(c["text"].getStr(), jF(c["maxWidth"]),
      jF(c["fontSize"]), int32(c["fontWeight"].getInt()), parsePolicy(c["policy"].getStr()),
      jF(c["minFontSize"]), measure, jF(c["letterSpacing"]))
    let exp = c["expected"]
    doAssert ft == exp["fittedText"].getStr(), nm & " fitted=" & ft
    doAssert near(fsz, jF(exp["fittedFontSize"])), nm & " size=" & $fsz
    doAssert clip == exp["needsClip"].getBool(), nm & " clip"

  for c in a["runeIndexCases"]:
    var field = InteractiveNode(id: "probe", kind: nkTextInput,
      rect: Rect(x: jF(c["rectX"]), y: 0.0'f32, w: 300.0'f32, h: 36.0'f32),
      text: c["text"].getStr(), scrollOffsetX: jF(c["scrollOffsetX"]), visible: true)
    field.styleNormal.fontSize = jF(c["fontSize"])
    field.styleNormal.fontWeight = int32(c["fontWeight"].getInt())
    field.styleNormal.letterSpacing = jF(c["letterSpacing"])
    field.styleNormal.monospace = c["monospace"].getBool()
    let idx = runeIndexAtX(field, jF(c["mouseX"]), jF(c["paddingLeft"]), measure)
    doAssert idx == int32(c["expectedRuneIdx"].getInt()), c["name"].getStr() & " idx=" & $idx

  let bandExp = a["textareaExpectedBand"]
  let bandFill = jColor(bandExp["fillColor"])
  for sc in a["textareaScenarios"]:
    let nm = sc["name"].getStr()
    var nodes: seq[InteractiveNode] = @[]
    for jn in a["textareaNodes"]: nodes.add(jNode(jn))
    var scr = buildScreen(nodes)
    let st = UiInputState(focusedId: sc["focusedId"].getStr(), caretVisible: true)
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, st, initTable[string, seq[string]](), measure, cmds)
    var bands = 0
    for c in cmds:
      if c.kind == cmdRect:
        let rv = rectView(c)
        if rv.fillColor == bandFill:
          inc bands
          assertRectNear(rv.rect, jRect(bandExp["rect"]), nm & " band")
    doAssert bands == sc["expectedBands"].getInt(), nm & " bands=" & $bands

  var nodes: seq[InteractiveNode] = @[]
  for jn in a["textareaNodes"]: nodes.add(jNode(jn))
  var scr = buildScreen(nodes)
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(scr, UiInputState(focusedId: "hlTa", caretVisible: true),
                     initTable[string, seq[string]](), measure, cmds)
  for styleCase in a["textareaTextStyles"]:
    for want in styleCase["texts"]:
      let text = want.getStr()
      var found = false
      for c in cmds:
        if c.kind == cmdText:
          let tv = textView(c)
          if tv.text == text:
            found = true
            doAssert tv.monospace == styleCase["monospace"].getBool(), "mono " & text
            doAssert near(tv.letterSpacing, jF(styleCase["letterSpacing"])), "spacing " & text
      doAssert found, "missing cmdText " & text

  for c in a["readOnlyCases"]:
    let initText = c["initialText"].getStr()
    let runes = int32(initText.runeLen)
    var ro = InteractiveNode(id: "ro", kind: nkTextInput,
      rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 220.0'f32, h: 32.0'f32),
      text: initText, caretRuneIdx: runes, selectionAnchor: runes,
      visible: true, readOnly: true)
    ro.styleNormal = VisualStyle(fontSize: 14.0'f32, lineHeight: 18.0'f32,
      fontWeight: 400'i32, opacity: 1.0'f32, padding: EdgeInsets(top: 6.0'f32,
      right: 10.0'f32, bottom: 6.0'f32, left: 10.0'f32))
    var rNodes = @[ro]
    var state = UiInputState(focusedId: "ro", caretVisible: true)
    let (clipOps, clipState) = makeMockClipboard()
    for step in c["steps"]:
      let nm = c["name"].getStr() & "." & step["name"].getStr()
      let ev = TextInputEvent(textInput: step["textInput"].getStr(),
        keyAction: parseKeyAction(step["keyAction"].getStr()))
      let evs = processTextInput(rNodes, state, ev, clipOps, 0.016'f32)
      doAssert rNodes[0].text == step["expectedText"].getStr(), nm & " text"
      doAssert rNodes[0].caretRuneIdx == int32(step["expectedCaretRuneIdx"].getInt()), nm & " caret"
      doAssert rNodes[0].selectionAnchor == int32(step["expectedSelectionAnchor"].getInt()), nm & " anchor"
      doAssert clipState.text == step["expectedClipboard"].getStr(), nm & " clipboard"
      assertUiEvents(evs, step["expectedEvents"], nm)
  echo "  phase9 adr016 vectors passed"

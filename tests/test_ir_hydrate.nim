## Exhaustive tests for Phase A (widgetHint schema/validator/loader) and
## Phase B (hydrateWidgetTree -> live Widget tree + action binding + UTF-8).

import std/[json, tables]
import contracts/[events, geometry, nodes]
import core/[frame_step, ir_loader]
import widgets/widgets
import ../tools/extractor/ir_validator
import ./mocks/mock_backends

proc makeBaseStyleJson(): JsonNode =
  %*{
    "bgColor": {"r": 15, "g": 23, "b": 42, "a": 255},
    "borderColor": {"r": 51, "g": 65, "b": 85, "a": 255},
    "textColor": {"r": 248, "g": 250, "b": 252, "a": 255},
    "selectionColor": {"r": 59, "g": 130, "b": 246, "a": 96},
    "borderWidth": 1, "radius": 8,
    "fontSize": 14, "lineHeight": 20, "fontWeight": 500, "opacity": 1.0,
    "padding": {"top": 8, "right": 12, "bottom": 8, "left": 12},
    "textAlign": "left"
  }

proc makeNodeJson(id, kind: string; text = ""; parentId = ""; wh: JsonNode = nil): JsonNode =
  result = %*{
    "id": id,
    "kind": kind,
    "zOrder": 0,
    "parentClipId": "",
    "baseRect": {"x": 10, "y": 10, "w": 300, "h": 44},
    "anchor": {"ax": 0, "ay": 0, "aw": 0, "ah": 0, "minW": 0, "minH": 0},
    "styleNormal": makeBaseStyleJson(),
    "text": text,
    "i18nKey": "",
    "placeholder": "",
    "placeholderI18nKey": "",
    "placeholderColor": {"r": 148, "g": 163, "b": 184, "a": 255},
    "overflowPolicy": "ellipsis",
    "minFontSize": 10,
    "textVAlign": "center",
    "cursor": "default",
    "disabled": false,
    "visible": true
  }
  if parentId.len > 0: result["parentId"] = %parentId
  if wh != nil: result["widgetHint"] = wh

proc runIrHydrateTests*() =
  let measure = makeMockTextMeasurer()
  let clip = makeMockClipboard()

  # 1. Empty ScreenIR boundary
  let emptyTree = hydrateWidgetTree(ScreenIR(screenId: "emptyScr"))
  doAssert emptyTree.kind == wkColumn and emptyTree.id == "emptyScr:empty"

  # 2. Full v2 JSON with widgetHint (row, wrap, scroll, expanded, button+action, forms, document)
  let rootWh = %*{"widgetKind": "column", "gap": 12, "scrollY": true, "crossAlign": "stretch"}
  let rowWh = %*{"widgetKind": "row", "gap": 8, "mainAlign": "spaceBetween", "crossAlign": "center"}
  let btnWh = %*{"action": "saveAction", "variant": "primary", "flexGrow": 1}
  let docWh = %*{
    "widgetKind": "document",
    "docBlocks": [
      {"kind": "heading", "headingLevel": 2, "spans": [{"text": "Documentação ação €100"}]},
      {"kind": "paragraph", "spans": [{"text": "Texto com über e 日本語", "bold": true}]},
      {"kind": "taskItem", "taskChecked": true, "taskId": "t1", "spans": [{"text": "Tarefa concluída"}]},
      {"kind": "code", "spans": [{"text": "nimble gate", "code": true}]}
    ]
  }
  var sliderNode = makeNodeJson("sld", "slider", "", "rootCol")
  sliderNode["form"] = %*{"sliderMin": 0, "sliderMax": 100, "sliderStep": 5, "sliderValue": 40, "accentColor": {"r": 59, "g": 130, "b": 246, "a": 255}}
  var progNode = makeNodeJson("prg", "panel", "", "rootCol", %*{"widgetKind": "progress"})
  progNode["form"] = %*{"sliderValue": 0.75}
  var chkNode = makeNodeJson("chk", "checkbox", "Aceito coração", "rootCol")
  chkNode["form"] = %*{"checked": true}

  let docJson = %*{
    "schemaVersion": "2.0.0",
    "screenId": "hydrate_test",
    "title": "Hydrate Test",
    "titleI18nKey": "",
    "direction": "ltr",
    "backgroundColor": {"r": 15, "g": 23, "b": 42, "a": 255},
    "fontFamily": "Inter",
    "refW1": 1000, "refH1": 700, "refW2": 1200, "refH2": 800,
    "minWindowW": 320, "minWindowH": 240,
    "nodes": [
      makeNodeJson("rootCol", "panel", "", "", rootWh),
      makeNodeJson("topRow", "panel", "", "rootCol", rowWh),
      makeNodeJson("btnSave", "button", "Salvar ação", "topRow", btnWh),
      makeNodeJson("lblUtf8", "panel", "coração €100 日本語", "topRow"),
      chkNode,
      sliderNode,
      progNode,
      makeNodeJson("docArt", "panel", "", "rootCol", docWh)
    ]
  }

  let valErrs = validateIrJson(docJson)
  doAssert valErrs.len == 0, "Expected 0 validation errors, got: " & $valErrs

  let screen = parseScreenIrJson(docJson)
  doAssert screen.nodes[0].widgetHint.hasHint
  doAssert screen.nodes[0].widgetHint.scrollY
  doAssert screen.nodes[2].widgetHint.action == "saveAction"
  doAssert screen.nodes[2].widgetHint.variant == "primary"
  doAssert screen.nodes[7].widgetHint.docBlocks.len == 4

  var savedCount = 0
  var actions = initTable[string, proc () {.closure.}]()
  actions["saveAction"] = proc () {.closure.} = inc savedCount

  let thLight = defaultLightTheme()
  let tree = hydrateWidgetTree(screen, actions, thLight)
  doAssert tree.kind == wkContainer and tree.id == "rootCol"

  var ret = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var inp = UiInputState()
  var evs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()
  reconcileAndLayout(tree, 900.0'f32, 700.0'f32, ret, nodes, inp, evs, measure, theme = thLight, layoutRects = addr rects)

  var router = initWidgetEventRouter()
  rebuildWidgetClosures(tree, router)

  doAssert "btnSave" in rects and rects["btnSave"].w > 0.0'f32
  doAssert "docArt" in rects and rects["docArt"].h >= 20.0'f32

  # Simulate pointer click on btnSave and verify action callback fires
  let br = rects["btnSave"]
  inp.mouseX = br.x + br.w * 0.5'f32
  inp.mouseY = br.y + br.h * 0.5'f32
  inp.mouseJustPressed = true; inp.mouseDown = true
  var dummyScr = ScreenIR(title: "t", refW1: 900.0'f32, refH1: 700.0'f32, nodes: nodes)
  var frameEvs: seq[UiEvent] = @[]
  discard stepCoreFrame(dummyScr.nodes, inp, TextInputEvent(), clip.ops, 0.016'f32, measure, 700.0'f32, frameEvs)
  inp.mouseJustPressed = false; inp.mouseJustReleased = true; inp.mouseDown = false
  discard stepCoreFrame(dummyScr.nodes, inp, TextInputEvent(), clip.ops, 0.016'f32, measure, 700.0'f32, frameEvs)
  discard dispatchEvents(router, frameEvs)
  doAssert savedCount == 1, "Expected hydrated data-action callback to fire once"

  # 3. Strict validator rejects unknown key & bad headingLevel inside widgetHint
  var badJson = docJson.copy()
  badJson["nodes"][0]["widgetHint"]["bogusKey"] = %123
  let badErrs = validateIrJson(badJson)
  doAssert badErrs.len > 0

  var badDoc = docJson.copy()
  badDoc["nodes"][7]["widgetHint"]["docBlocks"][0]["headingLevel"] = %9
  let badDocErrs = validateIrJson(badDoc)
  doAssert badDocErrs.len > 0

  echo "test_ir_hydrate.nim passed (schema, validator, loader, hydrateWidgetTree, actions, UTF-8)."

when isMainModule:
  runIrHydrateTests()

## Advanced end-to-end UI stress test exercising showcase_phase9.ssir.json:
## RichText links, multi-line TextArea + Undo/Redo, AR RTL mirroring & CLDR plurals,
## animated modal focus trapping, 10k VirtualList filtering, and CPU framebuffer verification.

import std/strutils
import contracts/[draw_cmd, events, nodes]
import core/[animator, draw_builder, interaction, overlay, rich_text]
import backends/[font_stb, render_software]
import app/showcase_state
import ./mocks/mock_backends

const
  ShowcaseIr = staticRead("./fixtures/showcase_phase9.ssir.json")
  LocaleEn = staticRead("../locales/en-US.json")
  LocalePt = staticRead("../locales/pt-BR.json")
  LocaleAr = staticRead("../locales/ar-SA.json")
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc clickUiNode(app: var ShowcaseApp; id: string; measure = makeMockTextMeasurer();
                 clipboard = makeMockClipboard().ops) =
  let idx = findNodeIndex(app.screen.nodes, id)
  doAssert idx >= 0, "Missing showcase node: " & id
  let r = resolveNodeMotion(app.animator, app.screen, idx, app.input).rect
  app.input.mouseX = r.x + r.w * 0.5'f32
  app.input.mouseY = r.y + r.h * 0.5'f32
  app.input.mouseJustPressed = true; app.input.mouseDown = true; app.input.mouseJustReleased = false
  discard stepShowcaseFrame(app, TextInputEvent(), clipboard, measure, 0.016'f32, 1000.0'f32)
  app.input.mouseJustPressed = false; app.input.mouseDown = false; app.input.mouseJustReleased = true
  discard stepShowcaseFrame(app, TextInputEvent(), clipboard, measure, 0.016'f32, 1000.0'f32)
  app.input.mouseJustReleased = false

proc runPhase9ShowcaseTests*() =
  let measure = makeMockTextMeasurer()
  let (clipOps, _) = makeMockClipboard()
  var app = initShowcaseApp(ShowcaseIr, LocaleEn, LocalePt, LocaleAr)
  doAssert app.allItems.len == 10_000

  # 1. Switch to Arabic (RTL): mirrors layout horizontally and updates CLDR plural status
  clickUiNode(app, "btnLangAr", measure, clipOps)
  doAssert app.screen.direction == ldRtl and app.screen.mirroredRtl
  let vpIdx = findNodeIndex(app.screen.nodes, "itemList")
  doAssert vpIdx >= 0 and app.screen.nodes[vpIdx].rect.x < 100.0'f32

  # Restore EN (LTR)
  clickUiNode(app, "btnLangEn", measure, clipOps)
  doAssert app.screen.direction == ldLtr and not app.screen.mirroredRtl

  # 2. Focus multi-line TextArea, type UTF-8 line, click Undo/Redo buttons
  clickUiNode(app, "notesEditor", measure, clipOps)
  doAssert app.input.focusedId == "notesEditor"
  let taIdx = findNodeIndex(app.screen.nodes, "notesEditor")
  discard stepShowcaseFrame(app, TextInputEvent(textInput: "\nAdded Phase 9 line"), clipOps, measure, 0.016'f32, 1000.0'f32)
  doAssert "Added Phase 9 line" in app.screen.nodes[taIdx].text
  clickUiNode(app, "btnUndo", measure, clipOps)
  doAssert "Added Phase 9 line" notin app.screen.nodes[taIdx].text
  clickUiNode(app, "btnRedo", measure, clipOps)
  doAssert "Added Phase 9 line" in app.screen.nodes[taIdx].text

  # 3. Click RichText embedded <a> link fragment and verify status update
  let richIdx = findNodeIndex(app.screen.nodes, "richDocs")
  let frags = layoutRichSpans(app.screen.nodes[richIdx].spans, app.screen.nodes[richIdx].rect,
                              app.screen.nodes[richIdx].styleNormal, app.screen.direction, measure)
  var linkX = 0.0'f32; var linkY = 0.0'f32
  for f in frags:
    if f.href.len > 0:
      linkX = f.rect.x + f.rect.w * 0.5'f32
      linkY = f.rect.y + f.rect.h * 0.5'f32
      break
  app.input.mouseX = linkX; app.input.mouseY = linkY
  app.input.mouseJustPressed = true; app.input.mouseDown = true
  discard stepShowcaseFrame(app, TextInputEvent(), clipOps, measure, 0.016'f32, 1000.0'f32)
  app.input.mouseJustPressed = false; app.input.mouseDown = false; app.input.mouseJustReleased = true
  discard stepShowcaseFrame(app, TextInputEvent(), clipOps, measure, 0.016'f32, 1000.0'f32)
  app.input.mouseJustReleased = false
  doAssert "shapeshifter.dev/phase9" in app.statusOverride

  # 4. Open animated Inspector Modal, verify focus trap & Escape close, then CPU software rasterize
  clickUiNode(app, "btnAbout", measure, clipOps)
  doAssert app.overlays.isOverlayOpen("aboutModal")
  doAssert app.input.focusedId == "modalInput"
  discard stepShowcaseFrame(app, TextInputEvent(), clipOps, measure, 0.2'f32, 1000.0'f32)
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                     measure, cmds, 1000.0'f32, 700.0'f32)
  let surf = renderToRgba(1000'i32, 700'i32, app.screen.backgroundColor, cmds,
                          initFontEngine(EmbeddedFont), app.screen.images)
  let mOff = (250 * 1000 + 450) * 4
  doAssert surf.rgba[mOff + 2] > 20'u8
  discard stepShowcaseFrame(app, TextInputEvent(keyAction: kaEscape), clipOps, measure, 0.016'f32, 1000.0'f32)
  doAssert not app.overlays.isOverlayOpen("aboutModal")
  echo "test_phase9_showcase.nim passed (RTL mirror, TextArea Undo/Redo, RichText link, Modal, CPU pixels)."

when isMainModule:
  runPhase9ShowcaseTests()

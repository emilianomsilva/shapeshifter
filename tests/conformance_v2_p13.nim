## Universal conformance sub-runner for Formatted Tables & Form Controls (12/12).
## Executes strictly against spec/conformance/test_phase13_tables_forms_v2.json with zero OS deps.

import std/[json, tables]
import contracts/[draw_cmd, events, nodes]
import core/[draw_builder, interaction, ir_loader, widgets_forms, widgets_table]
import ./mocks/mock_backends

proc clickAt(nodes: var seq[InteractiveNode]; px, py: float32; evs: var seq[UiEvent]) =
  var inp = UiInputState(mouseX: px, mouseY: py, mouseDown: true, mouseJustPressed: true)
  evs.setLen(0)
  updateInteraction(nodes, inp, evs)
  discard updateFormWidgets(nodes, inp, TextInputEvent(), evs)
  updateTable(nodes[0], inp, evs)
  inp.mouseJustPressed = false; inp.mouseDown = false; inp.mouseJustReleased = true
  evs.setLen(0)
  updateInteraction(nodes, inp, evs)
  discard updateFormWidgets(nodes, inp, TextInputEvent(), evs)
  updateTable(nodes[0], inp, evs)

proc runPhase13TablesFormsV2Suite*() =
  let suite = parseJson(readFile("spec/conformance/test_phase13_tables_forms_v2.json"))
  var scr = parseScreenIrJson(suite["screen"])
  var evs: seq[UiEvent] = @[]

  # 1. Table numeric column header click sorts Price ascending -> Bitcoin/Acao/Solana -> Solana first
  doAssert scr.nodes[0].tableState.rows.len == 3
  clickAt(scr.nodes, 300.0'f32, 30.0'f32, evs) # column 1 "Price"
  doAssert scr.nodes[0].tableState.sortCol == 1'i32
  doAssert not scr.nodes[0].tableState.sortDescending
  doAssert scr.nodes[0].tableState.rows[0][0] == "Solana"
  clickAt(scr.nodes, 300.0'f32, 30.0'f32, evs) # toggle descending -> Bitcoin first
  doAssert scr.nodes[0].tableState.sortDescending
  doAssert scr.nodes[0].tableState.rows[0][0] == "Bitcoin"

  # 2. Body row click selects row 1
  evs.setLen(0)
  clickAt(scr.nodes, 120.0'f32, 85.0'f32, evs)
  doAssert scr.nodes[0].tableState.selectedRow == 1'i32

  # 3. Checkbox & exclusive Radio group
  clickAt(scr.nodes, 40.0'f32, 315.0'f32, evs)
  doAssert scr.nodes[1].form.checked
  clickAt(scr.nodes, 210.0'f32, 360.0'f32, evs)
  doAssert not scr.nodes[2].form.checked and scr.nodes[3].form.checked

  # 4. Select popup open & option choice
  clickAt(scr.nodes, 60.0'f32, 408.0'f32, evs)
  doAssert scr.nodes[4].form.open
  clickAt(scr.nodes, 60.0'f32, 470.0'f32, evs) # option idx 1 ("CME Futures")
  doAssert not scr.nodes[4].form.open
  doAssert scr.nodes[4].form.selectedIndex == 1'i32
  doAssert scr.nodes[4].text == "CME Futures"

  # 5. Slider drag quantization (rect.x=20, w=220, track padX=10 => 30..230; x=130 => 50)
  var inp = UiInputState(mouseX: 130.0'f32, mouseY: 454.0'f32, mouseDown: true, mouseJustPressed: true)
  discard updateFormWidgets(scr.nodes, inp, TextInputEvent(), evs)
  doAssert abs(scr.nodes[5].form.sliderValue - 50.0'f32) < 0.01'f32

  # 6. DrawCmd emission for table & forms
  var cmds: seq[DrawCmd] = @[]
  let listRows = initTable[string, seq[string]]()
  buildFrameDrawCmds(scr, UiInputState(), listRows, makeMockTextMeasurer(), cmds)
  doAssert cmds.len == 44 # exact: table+forms frame emission count (+1 vector sort chevron, AUDIT §5.1)
  echo "  phase13_tables_forms_v2 passed"

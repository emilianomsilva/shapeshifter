## Shared fixtures and tail regression tests for tests/test_audit_fixes.nim.

import std/[math, tables, times]
import contracts/[animation_types, draw_cmd, events, geometry, nodes, os_types, style]
import core/[animator, draw_builder]
when defined(linux) or defined(bsd):
  import backends/[platform_x11, x11_clipboard_dnd]
when not defined(windows) and not defined(macosx):
  import backends/os_services
import ./mocks/mock_backends

const
  InkCol* = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  PaperCol* = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  BlueCol* = Color(r: 37'u8, g: 99'u8, b: 235'u8, a: 255'u8)
  RedCol* = Color(r: 220'u8, g: 38'u8, b: 38'u8, a: 255'u8)

proc plainStyle*(bg, fg: Color; fs = 14.0'f32): VisualStyle =
  VisualStyle(bgColor: bg, borderColor: Color(r: 100'u8, g: 116'u8, b: 139'u8, a: 255'u8),
              textColor: fg, borderWidth: 1.0'f32, radius: 6.0'f32, fontSize: fs,
              lineHeight: fs * 1.25'f32, fontWeight: 500'i32, opacity: 1.0'f32,
              padding: EdgeInsets(top: 4.0'f32, right: 12.0'f32, bottom: 4.0'f32, left: 12.0'f32))

proc simpleNode*(id: string; kind: NodeKind; rect: Rect; style: VisualStyle;
                text = ""): InteractiveNode =
  InteractiveNode(id: id, kind: kind, visible: true, baseVisible: true,
                  rect: rect, baseRect: rect, styleNormal: style,
                  text: text, displayText: text, textVAlign: tvCenter,
                  overflowPolicy: opEllipsis, minFontSize: 10.0'f32,
                  cursor: ckPointer)

proc testAnimatorIdKeyingAndOpacity() =
  ## AUDIT §6.1: tracks survive tree-size changes (id-keyed); ancestor
  ## opacity cascades even without an animator (widget-only apps).
  let trans = @[TransitionSpec(property: tpAll, durationSec: 0.16'f32, delaySec: 0.0'f32,
                                timing: BezierEaseOut)]
  var n1 = simpleNode("a1", nkButton, Rect(x: 0.0'f32, y: 0.0'f32, w: 80.0'f32, h: 30.0'f32),
                      plainStyle(PaperCol, InkCol), "A")
  n1.transitions = trans
  var n2 = simpleNode("b1", nkButton, Rect(x: 0.0'f32, y: 40.0'f32, w: 80.0'f32, h: 30.0'f32),
                      plainStyle(PaperCol, InkCol), "B")
  n2.transitions = trans
  var scr = ScreenIR(schemaVersion: "1.0.0", screenId: "t", refW1: 200.0'f32,
                     refH1: 200.0'f32, backgroundColor: PaperCol, nodes: @[n1, n2])
  var anim = initAnimator(scr)
  stepAnimations(anim, scr, UiInputState(), @[], 0.016'f32)
  doAssert anim.elapsed > 0.0'f32
  scr.nodes.delete(0)
  stepAnimations(anim, scr, UiInputState(), @[], 0.016'f32)
  doAssert findMotionTrackIdx(anim, "b1") >= 0
  doAssert anim.elapsed > 0.03'f32

  var parent = simpleNode("p1", nkPanel, Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 100.0'f32),
                          plainStyle(PaperCol, InkCol))
  parent.styleNormal.opacity = 0.5'f32
  var child = simpleNode("c1", nkButton, Rect(x: 10.0'f32, y: 10.0'f32, w: 100.0'f32, h: 30.0'f32),
                         plainStyle(PaperCol, InkCol), "Kid")
  child.parentId = "p1"
  var scr2 = ScreenIR(schemaVersion: "1.0.0", screenId: "t", refW1: 200.0'f32,
                      refH1: 200.0'f32, backgroundColor: PaperCol, nodes: @[parent, child])
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(scr2, UiInputState(), initTable[string, seq[string]](),
                     makeMockTextMeasurer(), cmds)
  var sawKid = false
  for c in cmds:
    case c.kind
    of cmdText:
      if c.text == "Kid":
        sawKid = true
        doAssert int(c.color.a) < 200, "ancestor opacity not cascaded: " & $int(c.color.a)
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawKid

proc testPlatformResourceHardening() =
  when defined(linux) or defined(bsd):
    ## X11 cursor mapping/cache helper and bounded clipboard poll slice.
    doAssert x11CursorGlyph(ckDefault) == 0'u32
    doAssert x11CursorGlyph(ckPointer) == 0'u32 and x11CursorGlyph(ckText) == 0'u32
    doAssert x11CursorGlyph(ckResizeEW) == 108'u32
    doAssert x11CursorGlyph(ckResizeNS) == 116'u32
    doAssert x11CursorGlyph(ckResizeNWSE) == 134'u32
    doAssert x11CursorGlyph(ckResizeNESW) == 136'u32
    doAssert x11CursorGlyph(ckGrab) == 52'u32 and x11CursorGlyph(ckMove) == 52'u32
    doAssert x11CursorGlyph(ckNotAllowed) == 92'u32
    doAssert x11CursorGlyph(ckWait) == 150'u32 and x11CursorGlyph(ckCrosshair) == 34'u32
    doAssert x11CursorFor(nil, ckDefault) == 0'u64
    doAssert x11ClipboardWaitMs(0.0) == 0'i32
    doAssert x11ClipboardWaitMs(-1.0) == 0'i32
    doAssert x11ClipboardWaitMs(0.001) == 1'i32
    doAssert x11ClipboardWaitMs(0.5) == 20'i32
  when not defined(windows) and not defined(macosx):
    var app = OsAppearance(darkMode: false, accentColor: Color(), hasAccent: false,
                           fontScale: 1.0'f32, fontFamily: "", reducedMotion: false,
                           highContrast: false)
    var darkKnown = false
    applyGsInterfaceOutput(app,
      "org.gnome.desktop.interface color-scheme 'prefer-dark'\n" &
      "org.gnome.desktop.interface gtk-theme 'Yaru'\n" &
      "org.gnome.desktop.interface text-scaling-factor 1.25\n" &
      "org.gnome.desktop.interface enable-animations false\n" &
      "org.gnome.desktop.interface font-name 'Noto Sans 12'\n", darkKnown)
    doAssert darkKnown and app.darkMode and app.reducedMotion
    doAssert app.fontScale == 1.25'f32 and app.fontFamily == "Noto Sans"
    var app2 = OsAppearance(darkMode: true, accentColor: Color(), hasAccent: false,
                            fontScale: 1.0'f32, fontFamily: "", reducedMotion: false,
                            highContrast: false)
    var darkKnown2 = false
    applyGsInterfaceOutput(app2,
      "org.gnome.desktop.interface color-scheme 'default'\n" &
      "org.gnome.desktop.interface gtk-theme 'Adwaita-dark'\n", darkKnown2)
    doAssert darkKnown2 and not app2.darkMode
    ## runCmdCapture drains large stdout (no pipe-full deadlock), bounds
    ## timeouts, and closes its Process handle.
    let big = runCmdCapture("sh", @["-c", "head -c 200000 /dev/zero"], 2000)
    doAssert big.len == 200000, "expected drained 200000 bytes, got " & $big.len
    let t0 = epochTime()
    let timed = runCmdCapture("sleep", @["5"], 150)
    doAssert timed.len == 0 and epochTime() - t0 < 1.5
    clearOsAppearanceCache()
    let a1 = queryOsAppearance()
    let a2 = queryOsAppearance()
    doAssert a1.darkMode == a2.darkMode and a1.fontFamily == a2.fontFamily
    doAssert a1.fontScale == a2.fontScale and a1.reducedMotion == a2.reducedMotion

proc runAuditFixesTail*() =
  testAnimatorIdKeyingAndOpacity()
  testPlatformResourceHardening()

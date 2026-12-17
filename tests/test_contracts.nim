## Phase 0 unit tests: pure contract verification + static audit negative/positive fixtures.

import std/tables
import contracts/[animation_types, geometry, layout_ext_types, layout_types, os_types,
                  reactive_types, scene_types, style, nodes, events, draw_cmd, i18n_types,
                  target_types, typography_types]
import ./test_package_umbrella
import ./audit_fixtures

proc testFixedWidthNumerics() =
  doAssert sizeof(float32) == 4
  doAssert sizeof(int32) == 4
  doAssert sizeof(uint8) == 1
  doAssert sizeof(uint32) == 4
  doAssert sizeof(bool) == 1
  doAssert IrSchemaVersion == "1.0.0"
  doAssert DrawCmdSchemaVersion == "1.0.0"
  doAssert I18nSchemaVersion == "1.0.0"
  doAssert CaretBlinkPeriod == 0.53'f32
  doAssert NoRow == -1'i32
  doAssert DrawCmdSchemaVersionV2 == "2.0.0"
  doAssert abs(BezierEase.x1 - 0.25'f32) < 0.001'f32 and abs(BezierEase.y1 - 0.1'f32) < 0.001'f32
  doAssert abs(BezierEaseOut.x1 - 0.0'f32) < 0.001'f32 and abs(BezierEaseOut.y2 - 1.0'f32) < 0.001'f32

proc testNamedConstructionAndVariants() =
  let r = Rect(x: 10.0'f32, y: 20.0'f32, w: 120.0'f32, h: 36.0'f32)
  let c = Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 255'u8)
  let ins = EdgeInsets(top: 0.0'f32, right: 12.0'f32, bottom: 0.0'f32, left: 12.0'f32)
  let anc = AnchorSpec(ax: 0.0'f32, ay: 0.0'f32, aw: 1.0'f32, ah: 0.0'f32,
                       minW: 96.0'f32, minH: 34.0'f32)
  let st = VisualStyle(
    bgColor: c, borderColor: c, textColor: c, selectionColor: c,
    borderWidth: 1.0'f32, radius: 6.0'f32, fontSize: 14.0'f32,
    lineHeight: 20.0'f32, fontWeight: 500'i32, opacity: 1.0'f32,
    padding: ins, textAlign: taCenter
  )
  let vp = ViewportSpec(
    rowHeight: 36.0'f32, rowPaddingX: 12.0'f32,
    rowHoverColor: c, rowSelectedColor: c, scrollbarThumbColor: c
  )
  let vl = VirtualListState(
    itemCount: 100'i32, scrollY: 0.0'f32,
    selectedIndex: NoRow, hoveredIndex: NoRow
  )
  let node = InteractiveNode(
    id: "btnSave", kind: nkButton, zOrder: 0'i32, parentClipId: "",
    baseRect: r, anchor: anc, styleNormal: st, styleHover: st,
    styleActive: st, styleFocus: st, text: "Save", i18nKey: "nav.save",
    placeholder: "", placeholderI18nKey: "", placeholderColor: c,
    overflowPolicy: opEllipsis, minFontSize: 10.0'f32, textVAlign: tvCenter,
    cursor: ckPointer, disabled: false, visible: true, viewport: vp,
    rect: r, displayText: "Save", displayPlaceholder: "",
    caretRuneIdx: 0'i32, selectionAnchor: 0'i32, scrollOffsetX: 0.0'f32,
    list: vl
  )
  let screen = ScreenIR(
    schemaVersion: IrSchemaVersion, screenId: "main", title: "App",
    titleI18nKey: "app.title", direction: ldLtr, backgroundColor: c,
    fontFamily: "Inter", refW1: 1000.0'f32, refH1: 700.0'f32,
    refW2: 1200.0'f32, refH2: 800.0'f32, minWindowW: 640.0'f32,
    minWindowH: 480.0'f32, nodes: @[node]
  )
  doAssert screen.nodes.len == 1
  doAssert screen.nodes[0].id == "btnSave"

  let ev = UiEvent(kind: evListSelect, targetId: "itemList", rowIndex: 3'i32)
  let kev = TextInputEvent(textInput: "ação", keyAction: kaNone,
                           shiftDown: false, ctrlDown: false)
  let inp = UiInputState(
    mouseX: 15.0'f32, mouseY: 25.0'f32, wheelDeltaY: 0.0'f32,
    mouseDown: false, mouseJustPressed: false, mouseJustReleased: false,
    hoveredId: "btnSave", activeId: "", focusedId: "",
    caretBlinkTimer: 0.0'f32, caretVisible: false
  )
  doAssert ev.rowIndex == 3'i32
  doAssert kev.textInput == "ação"
  doAssert inp.hoveredId == "btnSave"

  let cmds = [
    DrawCmd(kind: cmdRect, rect: r, fillColor: c, borderColor: c,
            borderWidth: 1.0'f32, radius: 4.0'f32),
    DrawCmd(kind: cmdText, x: 10.0'f32, y: 20.0'f32, lineHeight: 20.0'f32,
            text: "ação", fontSize: 14.0'f32, fontWeight: 400'i32, color: c),
    DrawCmd(kind: cmdClipPush, clipRect: r),
    DrawCmd(kind: cmdClipPop)
  ]
  doAssert cmds.len == 4

  var msgTable = initTable[string, Message]()
  msgTable["save"] = Message(kind: mkText, text: "Salvar")
  msgTable["items"] = Message(kind: mkPlural, zero: "0", one: "1",
                              other: "{count}", hasZero: true, hasOne: true)
  let cat = LocaleCatalog(
    schemaVersion: I18nSchemaVersion, locale: "pt-BR",
    displayName: "Português", direction: ldLtr, messages: msgTable
  )
  var clipBuf = ""
  let clip = ClipboardOps(
    getText: proc (): string = clipBuf,
    setText: proc (t: string) = clipBuf = t
  )
  let measurer: TextMeasurer = proc (text: string; fontSize: float32;
                                     fontWeight: int32; mono: bool): float32 =
    discard fontWeight
    discard mono
    float32(text.len) * fontSize * 0.5'f32
  clip.setText("coração")
  doAssert clip.getText() == "coração"
  doAssert measurer("abc", 16.0'f32, 400'i32) == 24.0'f32
  doAssert cat.messages.len == 2

proc testExhaustiveEnums() =
  var seen = 0
  for v in TextAlign:
    case v
    of taLeft, taCenter, taRight: inc seen
  for v in TextVAlign:
    case v
    of tvTop, tvCenter: inc seen
  for v in OverflowPolicy:
    case v
    of opEllipsis, opClip, opShrinkToFit: inc seen
  for v in CursorKind:
    case v
    of ckDefault, ckPointer, ckText, ckResizeEW, ckResizeNS, ckResizeNWSE,
       ckResizeNESW, ckGrab, ckGrabbing, ckNotAllowed, ckWait, ckCrosshair, ckMove: inc seen
  for v in NodeKind:
    case v
    of nkPanel, nkButton, nkTextInput, nkViewport, nkTextArea, nkRichText,
       nkTable, nkCheckbox, nkRadio, nkSelect, nkSlider, nkSwitch, nkProgress, nkDocument, nkIcon, nkTerminal: inc seen
  for v in LayoutDirection:
    case v
    of ldLtr, ldRtl: inc seen
  for v in UiEventKind:
    case v
    of evClick, evMouseEnter, evMouseLeave, evFocus, evBlur, evChange, evSubmit,
       evListSelect, evOverlayOpen, evOverlayClose, evLinkClick, evTap, evDoubleTap,
       evLongPress, evPanStart, evPanUpdate, evPanEnd, evScaleUpdate, evPointerMove,
       evPointerCancel:
      inc seen
  for v in KeyAction:
    case v
    of kaNone, kaBackspace, kaDelete, kaLeft, kaRight, kaUp, kaDown, kaHome, kaEnd,
       kaEnter, kaTab, kaEscape, kaCopy, kaCut, kaPaste, kaSelectAll, kaUndo, kaRedo,
       kaInsert, kaPageUp, kaPageDown:
      inc seen
  for v in TransitionProperty:
    case v
    of tpAll, tpBackgroundColor, tpBorderColor, tpColor,
       tpOpacity, tpTransform, tpBorderRadius, tpBoxShadow: inc seen
  for v in AnimationDirection:
    case v
    of adNormal, adReverse, adAlternate, adAlternateReverse: inc seen
  for v in AnimationFillMode:
    case v
    of afNone, afForwards, afBackwards, afBoth: inc seen
  for v in OverlayKind:
    case v
    of okNone, okModal, okDrawer, okPopover, okTooltip: inc seen
  for v in GradientKind:
    case v
    of gkNone, gkLinear, gkRadial: inc seen
  for v in DrawCmdKind:
    case v
    of cmdRect, cmdText, cmdClipPush, cmdClipPop,
       cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: inc seen
  for v in MessageKind:
    case v
    of mkText, mkPlural: inc seen
  for v in TargetLang:
    case v
    of tlNim, tlRust, tlPy, tlGo, tlOdin, tlZig, tlC: inc seen
  for v in LayoutMode:
    case v
    of lmNone, lmFlex, lmGrid: inc seen
  for v in FlexDirection:
    case v
    of fdRow, fdRowReverse, fdColumn, fdColumnReverse: inc seen
  for v in FlexWrap:
    case v
    of fwNowrap, fwWrap: inc seen
  for v in JustifyContent:
    case v
    of jcFlexStart, jcFlexEnd, jcCenter, jcSpaceBetween, jcSpaceAround, jcSpaceEvenly: inc seen
  for v in AlignItems:
    case v
    of aiStretch, aiFlexStart, aiFlexEnd, aiCenter: inc seen
  for v in GridTrackKind:
    case v
    of gtkPx, gtkFr, gtkAuto, gtkPercent: inc seen
  for v in A11yRole:
    case v
    of arWindow, arGroup, arButton, arTextBox, arList, arListItem, arDialog, arLink, arHeading, arSlider, arSwitch, arProgress, arTab, arImage: inc seen
  for v in FileDialogKind:
    case v
    of fdOpenFile, fdOpenMultiple, fdSaveFile, fdSelectFolder: inc seen
  for v in MenuItemKind:
    case v
    of mkAction, mkSeparator, mkCheckbox, mkSubmenu: inc seen
  for v in BindTarget:
    case v
    of btText, btValue, btVisible, btDisabled: inc seen
  for v in DockZone:
    case v
    of dzNone, dzLeft, dzRight, dzTop, dzBottom, dzCenter, dzFloating: inc seen
  for v in Blend2DMode:
    case v
    of bmNormal, bmAdditive, bmMultiply: inc seen
  for v in Sprite2DKind:
    case v
    of s2Container, s2Rect, s2Circle, s2Image, s2Polygon, s2LineStrip: inc seen
  for v in Geometry3DKind:
    case v
    of g3Box, g3Sphere, g3Plane, g3Cylinder, g3Cone, g3Torus, g3Icosphere, g3Helix, g3CustomMesh: inc seen
  for v in IconKind:
    case v
    of ikNone, ikSettings, ikSearch, ikHome, ikArrowLeft, ikArrowRight, ikArrowUp,
       ikArrowDown, ikChevronLeft, ikChevronRight, ikChevronDown, ikChevronUp, ikCheck,
       ikClose, ikAdd, ikRemove, ikDelete, ikEdit, ikMenu, ikStar, ikStarOutline,
       ikPerson, ikWarning, ikInfo, ikError, ikFavorite, ikFavoriteOutline, ikLock,
       ikUnlock, ikVisibility, ikVisibilityOff, ikRefresh, ikDownload, ikUpload,
       ikFolder, ikFolderOpen, ikFile, ikImage, ikCamera, ikMic, ikVolumeOn, ikVolumeOff,
       ikPlay, ikPause, ikStop, ikMoreVertical, ikMoreHorizontal, ikSort, ikFilter,
       ikCalendar, ikClock, ikMail, ikPhone: inc seen
  for v in IconSourceKind:
    case v
    of iksVector, iksGlyph, iksImage: inc seen
  for v in VectorOpKind:
    case v
    of voPolyline, voQuad, voCubic, voArc: inc seen
  for v in StrokeCapKind:
    case v
    of scButt, scRound, scSquare: inc seen
  for v in StrokeJoinKind:
    case v
    of sjMiter, sjRound, sjBevel: inc seen
  for v in FillRuleKind:
    case v
    of frNonZero, frEvenOdd: inc seen
  for v in UnderlineKind:
    case v
    of ukNone, ukSolid, ukSquiggly: inc seen
  for v in BoxFit:
    case v
    of bfFill, bfContain, bfCover, bfFitWidth, bfFitHeight, bfNoneFit, bfScaleDown: inc seen
  for v in ScrollPhysics:
    case v
    of spClamping, spBouncing, spNeverScroll: inc seen
  for v in AxisKind:
    case v
    of axVertical, axHorizontal: inc seen
  ## CursorKind grew 3 -> 13 and DrawCmdKind 8 -> 10 (ADR-015, AUDIT Tier 1/3).
  ## KeyAction grew 18 -> 21 (Insert/PageUp/PageDown, 2026-12-16 input pass).
  ## The icon/vector/stroke/fit enums joined the exhaustive set with the
  ## AUDIT deep pass (IMP-04): 53 + 3 + 4 + 3 + 3 + 2 + 3 + 7 + 3 + 2.
  doAssert seen == 3 + 2 + 3 + 13 + 16 + 2 + 20 + 21 + 10 + 4 + 4 + 5 + 3 + 8 + 2 + 7 + 3 + 4 + 2 + 6 + 4 + 4 + 14 + 4 + 4 + 4 + 7 + 3 + 6 + 9 +
    53 + 3 + 4 + 3 + 3 + 2 + 3 + 7 + 3 + 2

proc runContractTests*() =
  testFixedWidthNumerics()
  testNamedConstructionAndVariants()
  testExhaustiveEnums()
  runAuditGateFixtures()
  runPackageUmbrellaTests()
  echo "test_contracts.nim passed (all contract & audit tests green)."

when isMainModule:
  runContractTests()

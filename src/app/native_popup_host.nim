## Unified Native OS Popup Host for select, popupMenu, and toolTip widgets (Layer 4 app).
## Automatically promotes open nkSelect, okPopover, and okTooltip nodes to native OS
## popup surfaces (xdg_popup / override_redirect / WS_POPUP / NSPanel) when supported.

import std/tables
import contracts/[animation_types, draw_cmd, events, geometry, i18n_types, nodes]
import core/[animator, draw_builder, overlay]
import backends/[platform_native, render_backend, render_gl]
import widgets/widgets

type
  NativePopupHost* = object
    pop*: NativePopup
    activeId*: string
    activeKind*: string
    lastW*, lastH*: int32

proc closeNativePopupHost*(host: var NativePopupHost) =
  if host.pop != nil:
    closePopup(host.pop)
    host.pop = nil
  host.activeId = ""
  host.activeKind = ""
  host.lastW = 0'i32
  host.lastH = 0'i32

proc buildPopupWidgetTree(kind: string; targetNode: InteractiveNode;
                          nodes: openArray[InteractiveNode]; th: ThemeData): Widget =
  var items: seq[Widget] = @[]
  if kind == "select":
    for i, opt in targetNode.form.options:
      let isSel = int32(i) == targetNode.form.selectedIndex
      let bg = if isSel: th.accent else: th.bgElevated
      let fg = if isSel: th.onAccent else: th.textMain
      items.add(container(id = "npOpt_" & $i, bg = bg, radius = th.radiusSm,
        padding = padXY(8.0'f32, 5.0'f32), theme = th,
        child = text(id = "npOptTxt_" & $i, text = opt, color = fg, theme = th)))
  elif kind == "popover":
    for ch in nodes:
      if ch.parentId == targetNode.id and ch.text.len > 0:
        items.add(container(id = "npItem_" & ch.id, bg = th.bgElevated, radius = th.radiusSm,
          padding = padXY(8.0'f32, 5.0'f32), theme = th,
          child = text(id = "npItemTxt_" & ch.id, text = ch.text, color = th.textMain, theme = th)))
    if items.len == 0:
      items.add(text(id = "npEmpty", text = "Popup Menu", theme = th))
  else:
    let tipTxt = if targetNode.text.len > 0: targetNode.text else: "Tooltip"
    items.add(text(id = "npTipTxt", text = tipTxt, color = th.textMain, theme = th))
  container(id = "npHostRoot", bg = th.bgElevated, border = th.accent,
    borderWidth = 1.0'f32, radius = th.radiusMd, padding = padAll(8.0'f32), theme = th,
    child = column(id = "npHostCol", gap = 4.0'f32, children = items))

proc syncWidgetNativePopups*(host: var NativePopupHost; plat: NativePlatform;
                             nodes: openArray[InteractiveNode]; overlays: OverlayState;
                             rb: RenderBackend; measure: TextMeasurer; th: ThemeData) =
  ## Syncs open select/popupMenu/toolTip widgets to a native OS popup surface.
  if plat == nil or not plat.capabilities().canNativePopup:
    return
  if rb == nil or rb.activeKind == gbVulkan or rb.gl == nil:
    return
  if host.activeKind == "manual":
    return

  var foundIdx = -1
  var foundKind = ""
  for i in 0 .. nodes.high:
    let n = nodes[i]
    if not n.visible: continue
    if n.kind == nkSelect and n.form.open and n.form.options.len > 0:
      foundIdx = i; foundKind = "select"; break
    elif n.overlay.kind == okPopover and overlays.isOverlayOpen(n.id):
      foundIdx = i; foundKind = "popover"; break
    elif n.overlay.kind == okTooltip and overlays.isOverlayOpen(n.id):
      foundIdx = i; foundKind = "tooltip"; break

  if foundIdx < 0:
    if host.pop != nil:
      closeNativePopupHost(host)
    return

  let target = nodes[foundIdx]
  let wantW =
    if foundKind == "select": max(160'i32, int32(target.rect.w))
    elif foundKind == "popover": max(160'i32, int32(target.rect.w))
    else: clamp(int32(target.text.len) * 8'i32 + 24'i32, 120'i32, 320'i32)
  let wantH =
    if foundKind == "select": clamp(int32(target.form.options.len) * 30'i32 + 16'i32, 44'i32, 260'i32)
    elif foundKind == "popover": max(80'i32, int32(target.rect.h))
    else: 36'i32

  if host.pop == nil or host.activeId != target.id or host.activeKind != foundKind:
    closeNativePopupHost(host)
    var anc = target.rect
    if anc.w <= 0.0'f32: anc = Rect(x: 40.0'f32, y: 120.0'f32, w: 140.0'f32, h: 32.0'f32)
    host.pop = plat.openPopup(NativePopupSpec(
      anchorRect: anc, width: wantW, height: wantH,
      anchor: paBottomLeft, offsetY: 4'i32, grab: false
    ))
    host.activeId = target.id
    host.activeKind = foundKind
    host.lastW = wantW
    host.lastH = wantH

  if host.pop == nil: return
  if isPopupDismissed(host.pop):
    closeNativePopupHost(host)
    return

  let ps = getPopupSizes(host.pop)
  if makeCurrentPopup(host.pop):
    var ret = initRetainedStore()
    var pNodes: seq[InteractiveNode] = @[]
    var inp = UiInputState()
    var evs: seq[UiEvent] = @[]
    var rects = initTable[string, Rect]()
    let tree = buildPopupWidgetTree(foundKind, target, nodes, th)
    reconcileAndLayout(tree, float32(ps.logicalW), float32(ps.logicalH),
                       ret, pNodes, inp, evs, measure, theme = th, layoutRects = addr rects)
    var scr = ScreenIR(title: "widgetNativePopup", refW1: float32(ps.logicalW), refH1: float32(ps.logicalH),
                       backgroundColor: th.bgElevated, nodes: pNodes)
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, inp, initTable[string, seq[string]](),
                       initAnimator(scr, @[]), initOverlays(scr), measure, cmds,
                       float32(ps.logicalW), float32(ps.logicalH))
    rb.gl.renderFrame(ps.logicalW, ps.logicalH, ps.drawableW, ps.drawableH, th.bgElevated, cmds)
    swapPopupBuffers(host.pop)
    discard makeCurrentParent(host.pop)

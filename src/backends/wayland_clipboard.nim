## Wayland wl_data_device Clipboard (selection source/offer) + wp_cursor_shape.
## Layer 3 (backends): imports wayland_abi (platform type + wlM), contracts/style, std/* ONLY.
##
## Clipboard ownership follows the protocol: setText creates a wl_data_source,
## offers text/plain, and calls set_selection; the compositor later asks this
## client to serve bytes through the source `send` event (handled during the
## normal poll/dispatch loop in pollEvents). getText receives the current
## selection offer's preferred text mime over a pipe. When no data device was
## advertised, behavior falls back to the in-process clipText cache.
## Cursor shapes use wp_cursor_shape_manager_v1 when advertised.

import std/[os, posix, times]
import contracts/[i18n_types, os_types, style]
import ./[wayland_abi, wayland_descriptors]

proc ensureWlDataDevice*(wp: WaylandPlatform)
proc startOfferRead(wp: WaylandPlatform; offer: pointer; mime: string; forDrop: bool): bool
proc cancelOfferRead(wp: WaylandPlatform)

proc wlBindDataManager*(wp: WaylandPlatform; name, ver: uint32) =
  let v = min(ver, 3'u32)
  var args = [wlArgU(name), wlArgS(wp.libs.wl.ifaceDataDeviceManager.name), wlArgU(v), wlArgP(nil)]
  wp.dataManager = wp.wlMarshal(wp.reg, WlRegistryBind, wp.libs.wl.ifaceDataDeviceManager, v, 0'u32, addr args[0])
  ensureWlDataDevice(wp)

proc wlBindCursorManager*(wp: WaylandPlatform; name, ver: uint32) =
  let v = min(ver, 1'u32)
  var args = [wlArgU(name), wlArgS(wp.libs.cursor.ifaceCursorManager.name), wlArgU(v), wlArgP(nil)]
  wp.cursorManager = wp.wlMarshal(wp.reg, WlRegistryBind, wp.libs.cursor.ifaceCursorManager, v, 0'u32, addr args[0])
  ensureWlDataDevice(wp)

proc onWlDataOffer(data, dev, offer: pointer) {.cdecl.} =
  discard dev
  let wp = cast[WaylandPlatform](data)
  if wp == nil or offer == nil: return
  wp.pendingOffer = offer
  wp.pendingMimes.setLen(0)
  wp.dataOfferL = WlDataOfferListener(
    offer: proc (d, o: pointer; mime: cstring) {.cdecl.} =
      let w2 = cast[WaylandPlatform](d)
      if w2 == nil: return
      if o == w2.pendingOffer: w2.pendingMimes.add($mime)
      elif o == w2.selectionOffer: w2.offeredMimes.add($mime)
      elif o == w2.dndOffer: w2.dndMimes.add($mime),
    sourceActions: proc (d, o: pointer; actions: uint32) {.cdecl.} = discard (d, o, actions),
    action: proc (d, o: pointer; act: uint32) {.cdecl.} = discard (d, o, act))
  discard wp.libs.wl.wlAddListener(offer, addr wp.dataOfferL, cast[pointer](wp))

proc onWlDataSelection(data, dev, offer: pointer) {.cdecl.} =
  discard dev
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  let oldOffer = wp.selectionOffer
  wp.selectionOffer = offer
  if offer == wp.pendingOffer and offer != nil:
    wp.offeredMimes = wp.pendingMimes
    wp.pendingMimes.setLen(0)
    wp.pendingOffer = nil
  else:
    wp.offeredMimes.setLen(0)
  if oldOffer != nil and oldOffer != offer:
    wp.libs.wl.wlProxyDestroy(oldOffer)
  if oldOffer != offer:
    wp.clipFetchedOffer = nil
    if wp.offerReadActive and not wp.offerReadForDrop:
      cancelOfferRead(wp)
  if offer != nil:
    let mime = pickWlClipboardMime(wp.offeredMimes)
    if mime.len > 0: discard startOfferRead(wp, offer, mime, false)

const
  WlClipMaxBytes* = 16 * 1024 * 1024
  WlOfferReadTimeoutMs = 2000

proc setNonBlocking(fd: cint) =
  discard fcntl(fd, F_SETFL, O_NONBLOCK)

proc startOfferRead(wp: WaylandPlatform; offer: pointer; mime: string; forDrop: bool): bool =
  ## Initiates an asynchronous wl_data_offer.receive into a non-blocking pipe.
  ## Never blocks or dispatches; pollEvents/pumpWlClipboard drains the pipe.
  if wp == nil or offer == nil or mime.len == 0 or wp.offerReadActive: return false
  if wp.dpy == nil or wp.libs == nil or wp.libs.wl.ifaceDataOffer == nil: return false
  var fds: array[2, cint]
  if pipe(fds) != 0: return false
  setNonBlocking(fds[0])
  var args = [wlArgS(mime.cstring), WlArgument(raw: uint64(fds[1]))]
  discard wp.wlMarshal(offer, WlDataOfferReceive,
                 wp.libs.wl.ifaceDataOffer, wp.libs.wl.wlProxyVersion(offer), 0'u32, addr args[0])
  discard close(fds[1])
  discard wp.libs.wl.wlFlush(wp.dpy)
  wp.offerReadActive = true
  wp.offerReadFd = fds[0]
  wp.offerReadData = ""
  wp.offerReadForDrop = forDrop
  wp.offerReadOffer = offer
  wp.offerReadDeadlineMs = int64(epochTime() * 1000.0) + WlOfferReadTimeoutMs
  result = true

proc cancelOfferRead(wp: WaylandPlatform) =
  if wp == nil or not wp.offerReadActive: return
  discard close(wp.offerReadFd)
  wp.offerReadActive = false
  wp.offerReadData = ""
  wp.offerReadForDrop = false
  wp.offerReadOffer = nil

proc finishDndOffer(wp: WaylandPlatform; offer: pointer) =
  if offer == nil: return
  if wp.libs.wl.wlProxyVersion(offer) >= 3'u32:
    discard wp.wlMarshal(offer, WlDataOfferFinish, wp.libs.wl.ifaceDataOffer,
                   wp.libs.wl.wlProxyVersion(offer), 0'u32, nil)
  if offer != wp.selectionOffer:
    wp.libs.wl.wlProxyDestroy(offer)

proc finishOfferRead(wp: WaylandPlatform) =
  let forDrop = wp.offerReadForDrop
  let raw = wp.offerReadData
  let offer = wp.offerReadOffer
  let dropOffer = wp.pendingDropOffer
  discard close(wp.offerReadFd)
  wp.offerReadActive = false
  wp.offerReadData = ""
  wp.offerReadForDrop = false
  wp.offerReadOffer = nil
  wp.pendingDropOffer = nil
  if forDrop:
    if raw.len > 0:
      let paths = parseUriList(raw)
      if paths.len > 0:
        wp.pendingDrops.add(DropFileEvent(paths: paths, mouseX: wp.pendingDropX, mouseY: wp.pendingDropY))
    finishDndOffer(wp, dropOffer)
    wp.dndMimes.setLen(0)
  else:
    wp.clipText = raw
    if offer != nil and offer == wp.selectionOffer:
      wp.clipFetchedOffer = offer
  wp.redrawn = true

proc pumpOfferRead(wp: WaylandPlatform) =
  if wp == nil or not wp.offerReadActive: return
  var done = wp.offerReadData.len >= WlClipMaxBytes
  if not done:
    var buf = newString(4096)
    while true:
      let n = read(wp.offerReadFd, addr buf[0], 4096)
      if n > 0:
        let room = WlClipMaxBytes - wp.offerReadData.len
        wp.offerReadData.add(buf[0 ..< min(n, room)])
        if wp.offerReadData.len >= WlClipMaxBytes:
          done = true
          break
      elif n == 0:
        done = true
        break
      else:
        let e = int(osLastError())
        if e == int(EINTR): continue
        if e == int(EAGAIN) or e == int(EWOULDBLOCK): break
        done = true
        break
  if not done and int64(epochTime() * 1000.0) >= wp.offerReadDeadlineMs:
    done = true
  if done: finishOfferRead(wp)

proc flushPendingSends(wp: WaylandPlatform) =
  if wp == nil or wp.pendingSends.len == 0: return
  var i = 0
  while i < wp.pendingSends.len:
    var keep = false
    while wp.pendingSends[i].off < wp.pendingSends[i].data.len:
      let fd = wp.pendingSends[i].fd
      let off = wp.pendingSends[i].off
      let n = write(fd, unsafeAddr wp.pendingSends[i].data[off],
                    wp.pendingSends[i].data.len - off)
      if n > 0:
        wp.pendingSends[i].off += n
      elif n == 0:
        keep = false
        break
      else:
        let e = int(osLastError())
        if e == int(EINTR): continue
        if e == int(EAGAIN) or e == int(EWOULDBLOCK):
          keep = true
          break
        keep = false
        break
    if wp.pendingSends[i].off >= wp.pendingSends[i].data.len: keep = false
    if keep:
      inc i
    else:
      discard close(wp.pendingSends[i].fd)
      wp.pendingSends.delete(i)

proc queueWlSourceSend*(wp: WaylandPlatform; fd: cint; data: string) =
  ## Queues a clipboard source write without blocking the event thread.
  setNonBlocking(fd)
  wp.pendingSends.add(WlPipeSend(fd: fd, data: data, off: 0))
  flushPendingSends(wp)

proc pumpWlClipboard*(wp: WaylandPlatform) =
  ## Non-blocking progress step called from pollEvents (never from callbacks):
  ## drains an in-flight offer pipe read and flushes queued source-send pipes.
  if wp == nil: return
  pumpOfferRead(wp)
  flushPendingSends(wp)

proc wlClipboardHasPendingWork*(wp: WaylandPlatform): bool =
  wp != nil and (wp.offerReadActive or wp.pendingSends.len > 0)

proc shutdownWlClipboard*(wp: WaylandPlatform) =
  ## Closes any pending transfer fds during platform teardown.
  if wp == nil: return
  if wp.offerReadActive:
    discard close(wp.offerReadFd)
    wp.offerReadActive = false
    wp.offerReadData = ""
    wp.offerReadForDrop = false
    wp.offerReadOffer = nil
    wp.pendingDropOffer = nil
  for ps in wp.pendingSends:
    discard close(ps.fd)
  wp.pendingSends.setLen(0)

proc acceptDndOffer(wp: WaylandPlatform) {.gcsafe, raises: [].} =
  if wp == nil or wp.dndOffer == nil: return
  let mime = pickWlDndMime(wp.dndMimes)
  let mimePtr = if mime.len > 0: mime.cstring else: nil
  var args = [wlArgU(wp.dndSerial), WlArgument(raw: cast[uint64](mimePtr))]
  discard wp.wlMarshal(wp.dndOffer, WlDataOfferAccept,
                 wp.libs.wl.ifaceDataOffer, wp.libs.wl.wlProxyVersion(wp.dndOffer), 0'u32, addr args[0])
  if mime.len > 0 and wp.libs.wl.wlProxyVersion(wp.dndOffer) >= 3'u32:
    var actArgs = [wlArgU(3'u32), wlArgU(1'u32)] ## copy|move, preferred=copy
    discard wp.wlMarshal(wp.dndOffer, WlDataOfferSetActions,
                   wp.libs.wl.ifaceDataOffer, wp.libs.wl.wlProxyVersion(wp.dndOffer), 0'u32, addr actArgs[0])

proc onWlDndEnter(data, dev: pointer; ser: uint32; surf: pointer; x, y: int32; offer: pointer) {.cdecl.} =
  discard (dev, surf)
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  if wp.dndOffer != nil and wp.dndOffer != offer and wp.dndOffer != wp.selectionOffer:
    wp.libs.wl.wlProxyDestroy(wp.dndOffer)
  wp.dndOffer = offer
  wp.dndSerial = ser
  wp.dndX = float32(x) / 256.0'f32
  wp.dndY = float32(y) / 256.0'f32
  if offer == wp.pendingOffer and offer != nil:
    wp.dndMimes = wp.pendingMimes
    wp.pendingMimes.setLen(0)
    wp.pendingOffer = nil
  else:
    wp.dndMimes.setLen(0)
  acceptDndOffer(wp)

proc onWlDndMotion(data, dev: pointer; tm: uint32; x, y: int32) {.cdecl.} =
  discard (dev, tm)
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  wp.dndX = float32(x) / 256.0'f32
  wp.dndY = float32(y) / 256.0'f32
  acceptDndOffer(wp)

proc onWlDndLeave(data, dev: pointer) {.cdecl.} =
  discard dev
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  if wp.dndOffer != nil and wp.dndOffer != wp.selectionOffer:
    wp.libs.wl.wlProxyDestroy(wp.dndOffer)
  wp.dndOffer = nil
  wp.dndMimes.setLen(0)

proc onWlDndDrop(data, dev: pointer) {.cdecl.} =
  discard dev
  let wp = cast[WaylandPlatform](data)
  if wp == nil or wp.dndOffer == nil: return
  let offer = wp.dndOffer
  let mime = pickWlDndMime(wp.dndMimes)
  wp.dndOffer = nil
  if mime.len > 0 and startOfferRead(wp, offer, mime, true):
    wp.pendingDropOffer = offer
    wp.pendingDropX = wp.dndX
    wp.pendingDropY = wp.dndY
    return
  finishDndOffer(wp, offer)
  wp.dndMimes.setLen(0)

proc onWlSourceSend(data, source: pointer; mime: cstring; fd: cint) {.cdecl.} =
  discard source; discard mime
  let wp = cast[WaylandPlatform](data)
  if wp == nil:
    discard close(fd)
    return
  ## Non-blocking: queue the write; pollEvents flushes EAGAIN remainders.
  queueWlSourceSend(wp, fd, wp.clipText)

proc onWlSourceCancelled(data, source: pointer) {.cdecl.} =
  let wp = cast[WaylandPlatform](data)
  if wp != nil and wp.clipSource == source:
    wp.clipSource = nil

proc ensureWlDataDevice*(wp: WaylandPlatform) =
  if wp.dataManager != nil and wp.dataDevice == nil and wp.seat != nil:
    wp.dataDevL = WlDataDeviceListener(
      dataOffer: onWlDataOffer,
      enter: onWlDndEnter,
      leave: onWlDndLeave,
      motion: onWlDndMotion,
      drop: onWlDndDrop,
      selection: onWlDataSelection)
    var args = [wlArgP(nil), wlArgP(wp.seat)] # signature "on": new_id placeholder first
    wp.dataDevice = wp.wlMarshal(wp.dataManager, WlDataDeviceManagerGetDataDevice,
                           wp.libs.wl.ifaceDataDevice, wp.libs.wl.wlProxyVersion(wp.dataManager), 0'u32, addr args[0])
    if wp.dataDevice != nil:
      discard wp.libs.wl.wlAddListener(wp.dataDevice, addr wp.dataDevL, cast[pointer](wp))
  if wp.cursorManager != nil and wp.cursorDevice == nil and wp.pointerObj != nil:
    var args = [wlArgP(nil), wlArgP(wp.pointerObj)] # signature "no": new_id placeholder first
    wp.cursorDevice = wp.wlMarshal(wp.cursorManager, WpCursorShapeManagerGetPointer,
                             wp.libs.cursor.ifaceCursorDevice, wp.libs.wl.wlProxyVersion(wp.cursorManager), 0'u32, addr args[0])

proc syncWaylandCursor*(wp: WaylandPlatform; kind: CursorKind) =
  ## Sets the wp_cursor_shape_device_v1 shape when the hover kind changes.
  ## Window-edge hover overrides with the matching resize cursor (AUDIT T3).
  if wp == nil or wp.cursorDevice == nil or wp.enterSerial == 0'u32: return
  var effKind = kind
  if not wp.mouseDown and wp.winW > 0'i32 and wp.winH > 0'i32:
    let m = 8.0'f32
    let atTop = wp.lastY <= m
    let atBottom = wp.lastY >= float32(wp.winH) - m
    let atLeft = wp.lastX <= m
    let atRight = wp.lastX >= float32(wp.winW) - m
    if atTop and atLeft: effKind = ckResizeNWSE
    elif atTop and atRight: effKind = ckResizeNESW
    elif atBottom and atLeft: effKind = ckResizeNESW
    elif atBottom and atRight: effKind = ckResizeNWSE
    elif atLeft or atRight: effKind = ckResizeEW
    elif atTop or atBottom: effKind = ckResizeNS
  let shape =
    case effKind
    of ckText: WpCursorShapeText
    of ckPointer: WpCursorShapePointer
    of ckDefault: WpCursorShapeDefault
    of ckResizeEW: WpCursorShapeEwResize
    of ckResizeNS: WpCursorShapeNsResize
    of ckResizeNWSE: WpCursorShapeNwseResize
    of ckResizeNESW: WpCursorShapeNeswResize
    of ckGrab: WpCursorShapeGrab
    of ckGrabbing: WpCursorShapeGrabbing
    of ckNotAllowed: WpCursorShapeNotAllowed
    of ckWait: WpCursorShapeWait
    of ckCrosshair: WpCursorShapeCrosshair
    of ckMove: WpCursorShapeMove
  if shape == wp.lastCursorShape: return
  var args = [wlArgU(wp.enterSerial), wlArgU(shape)] # cursor-shape needs latest wl_pointer.enter serial
  discard wp.wlMarshal(wp.cursorDevice, WpCursorShapeDeviceSetShape,
                 wp.libs.cursor.ifaceCursorDevice, wp.libs.wl.wlProxyVersion(wp.cursorDevice), 0'u32, addr args[0])
  wp.lastCursorShape = shape
  discard wp.libs.wl.wlFlush(wp.dpy)

proc wlClipGetFor(wp: WaylandPlatform): string {.gcsafe, raises: [].} =
  ## Non-blocking clipboard read: returns the latest cached text, progressing
  ## any in-flight async receive without dispatching/re-entering callbacks.
  if wp == nil: return ""
  pumpWlClipboard(wp)
  if wp.selectionOffer != nil and wp.dataDevice != nil:
    let mime = pickWlClipboardMime(wp.offeredMimes)
    if mime.len > 0 and not wp.offerReadActive and
       wp.clipFetchedOffer != wp.selectionOffer:
      if startOfferRead(wp, wp.selectionOffer, mime, false):
        pumpWlClipboard(wp)
  result = wp.clipText

proc wlClipSetFor(wp: WaylandPlatform; t: string) {.gcsafe, raises: [].} =
  wp.clipText = t
  if wp.dataManager == nil or wp.dataDevice == nil: return
  if wp.clipSource != nil:
    wp.libs.wl.wlProxyDestroy(wp.clipSource)
    wp.clipSource = nil
  var createArgs = [wlArgP(nil)] # signature "n": new_id placeholder
  let source = wp.wlMarshal(wp.dataManager, WlDataDeviceManagerCreateDataSource,
                      wp.libs.wl.ifaceDataSource, wp.libs.wl.wlProxyVersion(wp.dataManager), 0'u32, addr createArgs[0])
  if source == nil: return
  wp.dataSrcL = WlDataSourceListener(
    target: proc (d, s: pointer; mime: cstring) {.cdecl.} = discard (d, s, mime),
    send: onWlSourceSend,
    cancelled: onWlSourceCancelled,
    dndDropPerformed: proc (d, s: pointer) {.cdecl.} = discard (d, s),
    dndFinished: proc (d, s: pointer) {.cdecl.} = discard (d, s),
    action: proc (d, s: pointer; act: uint32) {.cdecl.} = discard (d, s, act))
  discard wp.libs.wl.wlAddListener(source, addr wp.dataSrcL, cast[pointer](wp))
  var offerArgs = [wlArgS("text/plain;charset=utf-8".cstring)]
  discard wp.wlMarshal(source, WlDataSourceOffer, wp.libs.wl.ifaceDataSource,
                 wp.libs.wl.wlProxyVersion(source), 0'u32, addr offerArgs[0])
  var offerArgs2 = [wlArgS("text/plain".cstring)]
  discard wp.wlMarshal(source, WlDataSourceOffer, wp.libs.wl.ifaceDataSource,
                 wp.libs.wl.wlProxyVersion(source), 0'u32, addr offerArgs2[0])
  var selArgs = [wlArgP(source), wlArgU(wp.lastSerial)]
  discard wp.wlMarshal(wp.dataDevice, WlDataDeviceSetSelection,
                 wp.libs.wl.ifaceDataDevice, wp.libs.wl.wlProxyVersion(wp.dataDevice), 0'u32, addr selArgs[0])
  wp.clipSource = source
  discard wp.libs.wl.wlFlush(wp.dpy)

proc popDroppedFiles*(wp: WaylandPlatform): seq[DropFileEvent] =
  if wp == nil: return @[]
  result = wp.pendingDrops
  wp.pendingDrops.setLen(0)

proc makeWaylandClipboardOps*(wp: WaylandPlatform): ClipboardOps =
  ## Closures capture this platform instance (no threadvar): multiple
  ## WaylandPlatform instances per thread keep independent clipboards.
  let plat = wp
  result = ClipboardOps(
    getText: proc (): string {.gcsafe, raises: [].} =
      wlClipGetFor(plat),
    setText: proc (text: string) {.gcsafe, raises: [].} =
      wlClipSetFor(plat, text))

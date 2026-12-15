## Wayland clipboard/DnD non-blocking pipe transfer machinery (split from
## wayland_clipboard). Layer 3 (backends): imports contracts/*, wayland_abi,
## wayland_descriptors and std/* ONLY.

import std/[os, posix, times]
import contracts/os_types
import ./[wayland_abi, wayland_descriptors]

const
  WlClipMaxBytes* = 16 * 1024 * 1024
  WlOfferReadTimeoutMs = 2000

proc setNonBlocking(fd: cint) =
  discard fcntl(fd, F_SETFL, O_NONBLOCK)

proc startOfferRead*(wp: WaylandPlatform; offer: pointer; mime: string; forDrop: bool): bool =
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

proc cancelOfferRead*(wp: WaylandPlatform) =
  if wp == nil or not wp.offerReadActive: return
  discard close(wp.offerReadFd)
  wp.offerReadActive = false
  wp.offerReadData = ""
  wp.offerReadForDrop = false
  wp.offerReadOffer = nil

proc finishDndOffer*(wp: WaylandPlatform; offer: pointer) =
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

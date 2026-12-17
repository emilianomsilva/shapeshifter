## Vulkan Stage 2: WSI Surface, Swapchain, ImageViews, RenderPass, Framebuffers & Present.
## Layer 3 (backends): imports contracts/geometry, ./vulkan_abi, ./vulkan_device ONLY.

import contracts/geometry
import ./[visual_math, vulkan_abi, vulkan_abi_pipe, vulkan_device]
export visual_math.srgbByteToLinear, visual_math.colorToLinearF4

const
  MaxFramesInFlight* = 2

type
  VulkanSwapchain* = ref object
    ctx*: VulkanDeviceContext
    surface*, swapchain*, renderPass*: VkHandle
    format*, renderPassFmt*: int32
    extent*: VkExtent2D
    images*, views*, framebuffers*: seq[VkHandle]
    depthImage*, depthMem*, depthView*: VkHandle
    pp*: VkPipeProcs
    cmdBufs*: array[MaxFramesInFlight, VkPtr]
    imgAvailSems*, renDoneSems*, inFlightFences*: array[MaxFramesInFlight, VkHandle]
    fencePending: array[MaxFramesInFlight, bool]
    outOfDate*: bool
    curFrame*: int

proc createWaylandSurface*(ctx: VulkanDeviceContext; dpy, wlSurf: pointer): VkHandle =
  if ctx == nil or ctx.vl == nil or ctx.vl.createWlSurf == nil: return 0'u64
  var info = VkWaylandSurfaceCreateInfoKHR(
    sType: VkStructureTypeWaylandSurfaceCreateKhr, display: dpy, surface: wlSurf
  )
  discard ctx.vl.createWlSurf(ctx.inst, addr info, nil, addr result)

proc createXlibSurface*(ctx: VulkanDeviceContext; dpy: pointer; win: uint64): VkHandle =
  if ctx == nil or ctx.vl == nil or ctx.vl.createXlibSurf == nil: return 0'u64
  var info = VkXlibSurfaceCreateInfoKHR(
    sType: VkStructureTypeXlibSurfaceCreateKhr, dpy: dpy, window: win
  )
  discard ctx.vl.createXlibSurf(ctx.inst, addr info, nil, addr result)

proc createWin32Surface*(ctx: VulkanDeviceContext; hinst, hwnd: pointer): VkHandle =
  if ctx == nil or ctx.vl == nil or ctx.vl.createWin32Surf == nil: return 0'u64
  var info = VkWin32SurfaceCreateInfoKHR(
    sType: VkStructureTypeWin32SurfaceCreateKhr, hinstance: hinst, hwnd: hwnd
  )
  discard ctx.vl.createWin32Surf(ctx.inst, addr info, nil, addr result)

proc destroySurface*(ctx: VulkanDeviceContext; surf: VkHandle) =
  if ctx != nil and ctx.vl != nil and ctx.vl.destroySurface != nil and surf != 0'u64:
    ctx.vl.destroySurface(ctx.inst, surf, nil)

proc pickSurfaceFormat(ctx: VulkanDeviceContext; surface: VkHandle): tuple[fmt, cs: int32] =
  result = (VkFormatB8G8R8A8Srgb, VkColorSpaceSrgbNonlinearKhr)
  if ctx.vl.getSurfFmts == nil: return
  var cnt = 0'u32
  discard ctx.vl.getSurfFmts(ctx.physDev, surface, addr cnt, nil)
  if cnt == 0'u32: return
  var fmts = newSeq[VkSurfaceFormatKHR](int(cnt))
  discard ctx.vl.getSurfFmts(ctx.physDev, surface, addr cnt, addr fmts[0])
  for f in fmts:
    if f.format == VkFormatB8G8R8A8Srgb and f.colorSpace == VkColorSpaceSrgbNonlinearKhr:
      return (f.format, f.colorSpace)
  for f in fmts:
    if f.format == VkFormatB8G8R8A8Unorm and f.colorSpace == VkColorSpaceSrgbNonlinearKhr:
      return (f.format, f.colorSpace)
  result = (fmts[0].format, fmts[0].colorSpace)

proc createRenderPass(ctx: VulkanDeviceContext; fmt: int32): VkHandle =
  var atts = [
    VkAttachmentDescription(
      format: fmt, samples: 1'i32,
      loadOp: VkAttachmentLoadOpClear, storeOp: VkAttachmentStoreOpStore,
      stencilLoadOp: VkAttachmentLoadOpDontCare, stencilStoreOp: VkAttachmentStoreOpDontCare,
      initialLayout: VkImageLayoutUndefined, finalLayout: VkImageLayoutPresentSrcKhr),
    VkAttachmentDescription(
      format: VkFormatD32Sfloat, samples: 1'i32,
      loadOp: VkAttachmentLoadOpClear, storeOp: VkAttachmentStoreOpDontCare,
      stencilLoadOp: VkAttachmentLoadOpDontCare, stencilStoreOp: VkAttachmentStoreOpDontCare,
      initialLayout: VkImageLayoutUndefined, finalLayout: VkImageLayoutDepthStencilAttachmentOpt)
  ]
  var ref0 = VkAttachmentReference(attachment: 0'u32, layout: VkImageLayoutColorAttachmentOpt)
  var dref = VkAttachmentReference(attachment: 1'u32, layout: VkImageLayoutDepthStencilAttachmentOpt)
  var sub = VkSubpassDescription(
    pipelineBindPoint: VkPipelineBindPointGraphics,
    colorAttachmentCount: 1'u32, pColorAttachments: addr ref0,
    pDepthStencilAttachment: addr dref
  )
  var dep = VkSubpassDependency(
    srcSubpass: VkSubpassExternal, dstSubpass: 0'u32,
    srcStageMask: VkPipelineStageColorAttachmentOutBit or VkPipelineStageEarlyFragmentTestsBit,
    dstStageMask: VkPipelineStageColorAttachmentOutBit or VkPipelineStageEarlyFragmentTestsBit,
    srcAccessMask: 0'u32,
    dstAccessMask: VkAccessColorAttachmentWriteBit or VkAccessDepthStencilAttachmentWriteBit
  )
  var rpInfo = VkRenderPassCreateInfo(
    sType: VkStructureTypeRenderPassCreate,
    attachmentCount: 2'u32, pAttachments: addr atts[0],
    subpassCount: 1'u32, pSubpasses: addr sub,
    dependencyCount: 1'u32, pDependencies: addr dep
  )
  discard ctx.vl.createRp(ctx.dev, addr rpInfo, nil, addr result)

proc destroySwapchainResources(sw: VulkanSwapchain) =
  let vl = sw.ctx.vl; let dev = sw.ctx.dev
  if dev == nil or vl == nil: return
  for fb in sw.framebuffers:
    if fb != 0'u64: vl.destroyFb(dev, fb, nil)
  sw.framebuffers.setLen(0)
  for v in sw.views:
    if v != 0'u64: vl.destroyImgView(dev, v, nil)
  sw.views.setLen(0)
  if sw.depthView != 0'u64:
    vl.destroyImgView(dev, sw.depthView, nil); sw.depthView = 0'u64
  if sw.depthImage != 0'u64 and sw.pp != nil:
    sw.pp.destroyImg(dev, sw.depthImage, nil); sw.depthImage = 0'u64
  if sw.depthMem != 0'u64:
    vl.freeMem(dev, sw.depthMem, nil); sw.depthMem = 0'u64
  if sw.swapchain != 0'u64 and vl.destroySwapchain != nil:
    vl.destroySwapchain(dev, sw.swapchain, nil)
    sw.swapchain = 0'u64

proc createDepthResources(sw: VulkanSwapchain; ext: VkExtent2D): bool =
  ## Depth attachment backing the depth-tested 3D pipeline (2D stays off).
  let ctx = sw.ctx
  if ctx == nil or ctx.dev == nil or ext.width == 0'u32 or ext.height == 0'u32: return false
  if sw.pp == nil: sw.pp = loadVkPipeProcs(ctx.vl, ctx.dev)
  let pp = sw.pp
  if pp == nil or pp.createImg == nil: return false
  var imgInfo = VkImageCreateInfo(sType: VkStructureTypeImageCreate, imageType: 1'i32,
    format: VkFormatD32Sfloat,
    extent: VkExtent3D(width: ext.width, height: ext.height, depth: 1'u32),
    mipLevels: 1'u32, arrayLayers: 1'u32, samples: 1'i32, tiling: 0'i32,
    usage: VkImageUsageDepthStencilAttachmentBit,
    sharingMode: VkSharingModeExclusive, initialLayout: VkImageLayoutUndefined)
  if pp.createImg(ctx.dev, addr imgInfo, nil, addr sw.depthImage) != VkSuccess: return false
  var req = VkMemoryRequirements()
  pp.getImgMemReq(ctx.dev, sw.depthImage, addr req)
  let mt = ctx.findMemoryType(req.memoryTypeBits, VkMemoryPropertyDeviceLocalBit)
  if mt < 0'i32: return false
  var aInfo = VkMemoryAllocateInfo(sType: VkStructureTypeMemoryAllocate,
    allocationSize: req.size, memoryTypeIndex: uint32(mt))
  if ctx.vl.allocMem(ctx.dev, addr aInfo, nil, addr sw.depthMem) != VkSuccess or
     pp.bindImgMem(ctx.dev, sw.depthImage, sw.depthMem, 0'u64) != VkSuccess:
    return false
  var ivInfo = VkImageViewCreateInfo(sType: VkStructureTypeImageViewCreate,
    image: sw.depthImage, viewType: 1'i32, format: VkFormatD32Sfloat,
    subresourceRange: VkImageSubresourceRange(aspectMask: VkImageAspectDepthBit,
                                             levelCount: 1'u32, layerCount: 1'u32))
  ctx.vl.createImgView(ctx.dev, addr ivInfo, nil, addr sw.depthView) == VkSuccess

proc buildSwapchain(sw: VulkanSwapchain; width, height: int32): bool =
  let ctx = sw.ctx; let vl = ctx.vl
  if vl.getSurfCaps == nil or vl.createSwapchain == nil or vl.getSwapImgs == nil: return false
  var caps = VkSurfaceCapabilitiesKHR()
  if vl.getSurfCaps(ctx.physDev, sw.surface, addr caps) != VkSuccess: return false
  var ext = caps.currentExtent
  if ext.width == 0xFFFFFFFF'u32:
    ext = VkExtent2D(
      width: clamp(uint32(max(1'i32, width)), caps.minImageExtent.width, caps.maxImageExtent.width),
      height: clamp(uint32(max(1'i32, height)), caps.minImageExtent.height, caps.maxImageExtent.height)
    )
  if ext.width == 0'u32 or ext.height == 0'u32: return false
  sw.extent = ext
  var imgCount = caps.minImageCount + 1'u32
  if caps.maxImageCount > 0'u32 and imgCount > caps.maxImageCount:
    imgCount = caps.maxImageCount
  let (fmt, cs) = pickSurfaceFormat(ctx, sw.surface)
  var scInfo = VkSwapchainCreateInfoKHR(
    sType: VkStructureTypeSwapchainCreateKhr, surface: sw.surface,
    minImageCount: imgCount, imageFormat: fmt, imageColorSpace: cs,
    imageExtent: ext, imageArrayLayers: 1'u32, imageUsage: VkImageUsageColorAttachmentBit,
    imageSharingMode: VkSharingModeExclusive,
    preTransform: caps.currentTransform, compositeAlpha: 1'u32, # OPAQUE
    presentMode: VkPresentModeFifoKhr, clipped: 1'u32, oldSwapchain: 0'u64
  )
  if vl.createSwapchain(ctx.dev, addr scInfo, nil, addr sw.swapchain) != VkSuccess: return false
  var cnt = 0'u32
  discard vl.getSwapImgs(ctx.dev, sw.swapchain, addr cnt, nil)
  sw.images.setLen(int(cnt))
  discard vl.getSwapImgs(ctx.dev, sw.swapchain, addr cnt, addr sw.images[0])
  if sw.renderPass != 0'u64 and sw.renderPassFmt != fmt:
    vl.destroyRp(ctx.dev, sw.renderPass, nil)
    sw.renderPass = 0'u64
  if sw.renderPass == 0'u64:
    sw.renderPass = createRenderPass(ctx, fmt)
    if sw.renderPass == 0'u64: return false
  sw.format = fmt
  sw.renderPassFmt = fmt
  if not sw.createDepthResources(ext): return false
  sw.views.setLen(int(cnt))
  sw.framebuffers.setLen(int(cnt))
  for i in 0 ..< int(cnt):
    var ivInfo = VkImageViewCreateInfo(
      sType: VkStructureTypeImageViewCreate, image: sw.images[i],
      viewType: 1'i32, format: fmt, # 2D
      subresourceRange: VkImageSubresourceRange(aspectMask: VkImageAspectColorBit, levelCount: 1'u32, layerCount: 1'u32)
    )
    if vl.createImgView(ctx.dev, addr ivInfo, nil, addr sw.views[i]) != VkSuccess: return false
    var fbAtts = [sw.views[i], sw.depthView]
    var fbInfo = VkFramebufferCreateInfo(
      sType: VkStructureTypeFramebufferCreate, renderPass: sw.renderPass,
      attachmentCount: 2'u32, pAttachments: addr fbAtts[0],
      width: ext.width, height: ext.height, layers: 1'u32
    )
    if vl.createFb(ctx.dev, addr fbInfo, nil, addr sw.framebuffers[i]) != VkSuccess: return false
  true

proc destroy*(sw: VulkanSwapchain) =
  if sw == nil or sw.ctx == nil or sw.ctx.dev == nil: return
  let vl = sw.ctx.vl; let dev = sw.ctx.dev
  discard vl.devWaitIdle(dev)
  destroySwapchainResources(sw)
  if sw.cmdBufs[0] != nil and vl.freeCmdBufs != nil:
    vl.freeCmdBufs(dev, sw.ctx.cmdPool, uint32(MaxFramesInFlight), addr sw.cmdBufs[0])
    for i in 0 ..< MaxFramesInFlight: sw.cmdBufs[i] = nil
  for i in 0 ..< MaxFramesInFlight:
    if sw.imgAvailSems[i] != 0'u64:
      vl.destroySem(dev, sw.imgAvailSems[i], nil); sw.imgAvailSems[i] = 0'u64
    if sw.renDoneSems[i] != 0'u64:
      vl.destroySem(dev, sw.renDoneSems[i], nil); sw.renDoneSems[i] = 0'u64
    if sw.inFlightFences[i] != 0'u64:
      vl.destroyFence(dev, sw.inFlightFences[i], nil); sw.inFlightFences[i] = 0'u64
    sw.fencePending[i] = false
  if sw.renderPass != 0'u64: vl.destroyRp(dev, sw.renderPass, nil); sw.renderPass = 0'u64
  sw.renderPassFmt = 0'i32
  sw.outOfDate = false

proc initVulkanSwapchain*(ctx: VulkanDeviceContext; surface: VkHandle; width, height: int32): VulkanSwapchain =
  if ctx == nil or ctx.dev == nil or surface == 0'u64: return nil
  var sup = 0'u32
  if ctx.vl.getSurfSupport != nil:
    discard ctx.vl.getSurfSupport(ctx.physDev, ctx.graphicsFam, surface, addr sup)
    if sup == 0'u32: return nil
  let sw = VulkanSwapchain(ctx: ctx, surface: surface)
  if not buildSwapchain(sw, width, height):
    sw.destroy(); return nil
  var allocInfo = VkCommandBufferAllocateInfo(
    sType: VkStructureTypeCommandBufferAlloc, commandPool: ctx.cmdPool,
    level: VkCommandBufferLevelPrimary, commandBufferCount: uint32(MaxFramesInFlight)
  )
  if ctx.vl.allocCmdBufs(ctx.dev, addr allocInfo, addr sw.cmdBufs[0]) != VkSuccess:
    sw.destroy(); return nil
  var semInfo = VkSemaphoreCreateInfo(sType: VkStructureTypeSemaphoreCreate)
  var fenInfo = VkFenceCreateInfo(sType: VkStructureTypeFenceCreate, flags: VkFenceCreateSignaledBit)
  for i in 0 ..< MaxFramesInFlight:
    if ctx.vl.createSem(ctx.dev, addr semInfo, nil, addr sw.imgAvailSems[i]) != VkSuccess or
       ctx.vl.createSem(ctx.dev, addr semInfo, nil, addr sw.renDoneSems[i]) != VkSuccess or
       ctx.vl.createFence(ctx.dev, addr fenInfo, nil, addr sw.inFlightFences[i]) != VkSuccess:
      sw.destroy(); return nil
  result = sw

proc recreate*(sw: VulkanSwapchain; width, height: int32): bool =
  if sw == nil or sw.ctx == nil or sw.ctx.dev == nil: return false
  discard sw.ctx.vl.devWaitIdle(sw.ctx.dev)
  destroySwapchainResources(sw)
  result = buildSwapchain(sw, width, height)
  if result: sw.outOfDate = false

proc waitFrame*(sw: VulkanSwapchain): bool =
  ## Waits for the fence guarding `curFrame` when that slot has a submission in flight.
  if sw == nil or sw.ctx == nil or sw.ctx.dev == nil or sw.ctx.vl == nil: return false
  let fi = sw.curFrame
  if not sw.fencePending[fi]: return true
  sw.ctx.vl.waitFences(sw.ctx.dev, 1'u32, addr sw.inFlightFences[fi],
                       1'u32, high(uint64)) == VkSuccess

proc waitAllFrames*(sw: VulkanSwapchain): bool =
  ## Waits for every frame-in-flight fence (required before shared atlas/VBO rewrites).
  if sw == nil or sw.ctx == nil or sw.ctx.dev == nil or sw.ctx.vl == nil: return false
  for i in 0 ..< MaxFramesInFlight:
    if sw.fencePending[i] and
       sw.ctx.vl.waitFences(sw.ctx.dev, 1'u32, addr sw.inFlightFences[i],
                            1'u32, high(uint64)) != VkSuccess:
      return false
  true

proc beginFrame*(sw: VulkanSwapchain; clearColor: Color; imgIdx: var uint32; cmd: var VkPtr): bool =
  if sw == nil or sw.swapchain == 0'u64: return false
  let vl = sw.ctx.vl; let dev = sw.ctx.dev; let fi = sw.curFrame
  if not sw.waitFrame(): return false
  let acq = vl.acquireNextImg(dev, sw.swapchain, high(uint64), sw.imgAvailSems[fi], 0'u64, addr imgIdx)
  if acq == VkErrorOutOfDateKhr:
    sw.outOfDate = true
    return false
  if acq != VkSuccess and acq != VkSuboptimalKhr: return false
  if vl.resetFences(dev, 1'u32, addr sw.inFlightFences[fi]) != VkSuccess: return false
  sw.fencePending[fi] = false
  cmd = sw.cmdBufs[fi]
  if vl.resetCmdBuf(cmd, 0'u32) != VkSuccess: return false
  var bInfo = VkCommandBufferBeginInfo(sType: VkStructureTypeCommandBufferBegin, flags: VkCmdBufUsageOneTimeSubmitBit)
  if vl.beginCmdBuf(cmd, addr bInfo) != VkSuccess: return false
  sw.outOfDate = false
  let isSrgb = sw.format == VkFormatB8G8R8A8Srgb
  var cvs = [VkClearValue(color: VkClearColorValue(float32: colorToLinearF4(clearColor, isSrgb))),
             VkClearValue(depthStencil: VkClearDepthStencilValue(depth: 1.0'f32, stencil: 0'u32))]
  var rpBegin = VkRenderPassBeginInfo(
    sType: VkStructureTypeRenderPassBegin, renderPass: sw.renderPass,
    framebuffer: sw.framebuffers[int(imgIdx)],
    renderArea: VkRect2D(offset: VkOffset2D(), extent: sw.extent),
    clearValueCount: 2'u32, pClearValues: addr cvs[0]
  )
  vl.cmdBeginRp(cmd, addr rpBegin, VkSubpassContentsInline)
  result = true

proc endAndPresent*(sw: VulkanSwapchain; imgIdx: uint32; cmd: VkPtr): bool =
  if sw == nil or cmd == nil: return false
  let vl = sw.ctx.vl; let fi = sw.curFrame
  vl.cmdEndRp(cmd)
  if vl.endCmdBuf(cmd) != VkSuccess: return false
  var waitStage = VkPipelineStageColorAttachmentOutBit
  var cbuf = cmd
  var sub = VkSubmitInfo(
    sType: VkStructureTypeSubmitInfo,
    waitSemaphoreCount: 1'u32, pWaitSemaphores: addr sw.imgAvailSems[fi],
    pWaitDstStageMask: addr waitStage,
    commandBufferCount: 1'u32, pCommandBuffers: addr cbuf,
    signalSemaphoreCount: 1'u32, pSignalSemaphores: addr sw.renDoneSems[fi]
  )
  if vl.queueSubmit(sw.ctx.graphicsQueue, 1'u32, addr sub, sw.inFlightFences[fi]) != VkSuccess:
    return false
  sw.fencePending[fi] = true
  var idx = imgIdx
  var pres = VkPresentInfoKHR(
    sType: VkStructureTypePresentInfoKhr,
    waitSemaphoreCount: 1'u32, pWaitSemaphores: addr sw.renDoneSems[fi],
    swapchainCount: 1'u32, pSwapchains: addr sw.swapchain,
    pImageIndices: addr idx
  )
  let rc = vl.queuePresent(sw.ctx.graphicsQueue, addr pres)
  sw.curFrame = (fi + 1) mod MaxFramesInFlight
  if rc == VkErrorOutOfDateKhr:
    sw.outOfDate = true
    return false
  result = rc == VkSuccess or rc == VkSuboptimalKhr

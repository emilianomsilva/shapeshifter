## Vulkan 1.x Stage 1: Instance, Physical/Logical Device, Queue, CommandPool & Buffer Allocator.
## Layer 3 (backends): imports ./vulkan_abi ONLY.

import ./vulkan_abi

type
  VulkanDeviceContext* = ref object
    vl*: VulkanLib
    inst*, physDev*, dev*, graphicsQueue*: VkPtr
    cmdPool*: VkHandle
    graphicsFam*: uint32
    gpuName*: string
    memProps*: VkPhysicalDeviceMemoryProperties

proc loadInstProcs(vl: VulkanLib; inst: VkPtr): bool =
  template ld(f: untyped; n: string) =
    vl.f = cast[typeof(vl.f)](vl.getInstProc(inst, n.cstring))
    if vl.f == nil: return false
  template ldOpt(f: untyped; n: string) =
    vl.f = cast[typeof(vl.f)](vl.getInstProc(inst, n.cstring))
  ld(destroyInst, "vkDestroyInstance")
  ld(enumPhys, "vkEnumeratePhysicalDevices")
  ld(getPhysProps, "vkGetPhysicalDeviceProperties")
  ld(getPhysQFams, "vkGetPhysicalDeviceQueueFamilyProperties")
  ld(getPhysMem, "vkGetPhysicalDeviceMemoryProperties")
  ld(createDev, "vkCreateDevice")
  ld(getDevProc, "vkGetDeviceProcAddr")
  ldOpt(destroySurface, "vkDestroySurfaceKHR")
  ldOpt(getSurfSupport, "vkGetPhysicalDeviceSurfaceSupportKHR")
  ldOpt(getSurfCaps, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR")
  ldOpt(getSurfFmts, "vkGetPhysicalDeviceSurfaceFormatsKHR")
  ldOpt(createWlSurf, "vkCreateWaylandSurfaceKHR")
  ldOpt(createXlibSurf, "vkCreateXlibSurfaceKHR")
  ldOpt(createWin32Surf, "vkCreateWin32SurfaceKHR")
  true

proc loadDevProcs(vl: VulkanLib; dev: VkPtr): bool =
  template ld(f: untyped; n: string) =
    vl.f = cast[typeof(vl.f)](vl.getDevProc(dev, n.cstring))
    if vl.f == nil: return false
  template ldOpt(f: untyped; n: string) =
    vl.f = cast[typeof(vl.f)](vl.getDevProc(dev, n.cstring))
  ld(destroyDev, "vkDestroyDevice")
  ld(getDevQueue, "vkGetDeviceQueue")
  ld(devWaitIdle, "vkDeviceWaitIdle")
  ld(createCmdPool, "vkCreateCommandPool")
  ld(destroyCmdPool, "vkDestroyCommandPool")
  ld(createBuf, "vkCreateBuffer")
  ld(destroyBuf, "vkDestroyBuffer")
  ld(getBufMemReq, "vkGetBufferMemoryRequirements")
  ld(allocMem, "vkAllocateMemory")
  ld(freeMem, "vkFreeMemory")
  ld(bindBufMem, "vkBindBufferMemory")
  ld(mapMem, "vkMapMemory")
  ld(unmapMem, "vkUnmapMemory")
  ld(createImgView, "vkCreateImageView")
  ld(destroyImgView, "vkDestroyImageView")
  ld(createRp, "vkCreateRenderPass")
  ld(destroyRp, "vkDestroyRenderPass")
  ld(createFb, "vkCreateFramebuffer")
  ld(destroyFb, "vkDestroyFramebuffer")
  ld(allocCmdBufs, "vkAllocateCommandBuffers")
  ld(freeCmdBufs, "vkFreeCommandBuffers")
  ld(beginCmdBuf, "vkBeginCommandBuffer")
  ld(endCmdBuf, "vkEndCommandBuffer")
  ld(resetCmdBuf, "vkResetCommandBuffer")
  ld(cmdBeginRp, "vkCmdBeginRenderPass")
  ld(cmdEndRp, "vkCmdEndRenderPass")
  ld(queueSubmit, "vkQueueSubmit")
  ld(createSem, "vkCreateSemaphore")
  ld(destroySem, "vkDestroySemaphore")
  ld(createFence, "vkCreateFence")
  ld(destroyFence, "vkDestroyFence")
  ld(waitFences, "vkWaitForFences")
  ld(resetFences, "vkResetFences")
  ldOpt(createSwapchain, "vkCreateSwapchainKHR")
  ldOpt(destroySwapchain, "vkDestroySwapchainKHR")
  ldOpt(getSwapImgs, "vkGetSwapchainImagesKHR")
  ldOpt(acquireNextImg, "vkAcquireNextImageKHR")
  ldOpt(queuePresent, "vkQueuePresentKHR")
  true

proc destroy*(ctx: VulkanDeviceContext) =
  if ctx == nil: return
  let vl = ctx.vl
  if vl != nil and ctx.dev != nil:
    if vl.devWaitIdle != nil: discard vl.devWaitIdle(ctx.dev)
    if ctx.cmdPool != 0'u64 and vl.destroyCmdPool != nil:
      vl.destroyCmdPool(ctx.dev, ctx.cmdPool, nil)
      ctx.cmdPool = 0'u64
    if vl.destroyDev != nil: vl.destroyDev(ctx.dev, nil)
    ctx.dev = nil
  if vl != nil and ctx.inst != nil and vl.destroyInst != nil:
    vl.destroyInst(ctx.inst, nil)
    ctx.inst = nil
  unloadVulkanLib(vl)
  ctx.vl = nil

proc pickGraphicsQueueFam(vl: VulkanLib; phys: VkPtr): int32 =
  var cnt = 0'u32
  vl.getPhysQFams(phys, addr cnt, nil)
  if cnt == 0'u32: return -1'i32
  var fams = newSeq[VkQueueFamilyProperties](int(cnt))
  vl.getPhysQFams(phys, addr cnt, addr fams[0])
  for i in 0 ..< int(cnt):
    if (fams[i].queueFlags and VkQueueGraphicsBit) != 0'u32 and fams[i].queueCount > 0'u32:
      return int32(i)
  result = -1'i32

proc probeVulkanDeviceInfo*(apiMajor, apiMinor: var uint32;
                            primaryName: var string): int32 =
  ## Probes the Vulkan loader/instance without creating a logical device.
  ## Returns the physical-device count (0 when unavailable).
  let vl = loadVulkanLib()
  if vl == nil: return 0
  defer: unloadVulkanLib(vl)
  var rawVer = makeVkVersion(1, 0, 0)
  if vl.enumVer != nil:
    discard vl.enumVer(addr rawVer)
  apiMajor = (rawVer shr 22) and 0x7F'u32
  apiMinor = (rawVer shr 12) and 0x3FF'u32
  if vl.createInst == nil: return 0
  var appInfo = VkApplicationInfo(
    sType: 0'u32, pApplicationName: "shapeshifter".cstring,
    applicationVersion: 1'u32, pEngineName: "shapeshifter".cstring,
    engineVersion: 1'u32, apiVersion: makeVkVersion(1, 0, 0)
  )
  var instInfo = VkInstanceCreateInfo(sType: 1'u32, pApplicationInfo: addr appInfo)
  var inst: VkPtr = nil
  if vl.createInst(addr instInfo, nil, addr inst) != VkSuccess or inst == nil:
    return 0
  if not loadInstProcs(vl, inst):
    if vl.destroyInst != nil: vl.destroyInst(inst, nil)
    return 0
  defer:
    if vl.destroyInst != nil: vl.destroyInst(inst, nil)
  var cnt = 0'u32
  discard vl.enumPhys(inst, addr cnt, nil)
  result = int32(cnt)
  if cnt > 0'u32 and vl.getPhysProps != nil:
    var devs = newSeq[VkPtr](int(cnt))
    let rc = vl.enumPhys(inst, addr cnt, addr devs[0])
    if rc == VkSuccess or rc == 5'i32:
      var bestName = ""
      for i in 0 ..< int(cnt):
        var props = VkPhysicalDeviceProperties()
        vl.getPhysProps(devs[i], addr props)
        var nameStr = ""
        for ch in props.deviceName:
          if ch == '\0': break
          nameStr.add(ch)
        if bestName.len == 0 or props.deviceType == 2'u32:
          bestName = nameStr
          if props.deviceType == 2'u32: break
      primaryName = bestName

proc initVulkanDevice*(exts: openArray[string] = []; enableSwapchain = false): VulkanDeviceContext =
  ## Initializes Vulkan instance, best physical GPU, logical device, graphics queue, and command pool.
  let vl = loadVulkanLib()
  if vl == nil: return nil
  var appInfo = VkApplicationInfo(
    sType: VkStructureTypeAppInfo, pApplicationName: "shapeshifter".cstring,
    applicationVersion: 1'u32, pEngineName: "shapeshifter".cstring,
    engineVersion: 1'u32, apiVersion: makeVkVersion(1, 0, 0)
  )
  var extPtrs: seq[cstring] = @[]
  for e in exts: extPtrs.add(e.cstring)
  var instInfo = VkInstanceCreateInfo(
    sType: VkStructureTypeInstanceCreate, pApplicationInfo: addr appInfo,
    enabledExtensionCount: uint32(extPtrs.len),
    ppEnabledExtensionNames: (if extPtrs.len > 0: addr extPtrs[0] else: nil)
  )
  var inst: VkPtr = nil
  if vl.createInst(addr instInfo, nil, addr inst) != VkSuccess or inst == nil:
    unloadVulkanLib(vl); return nil
  let ctx = VulkanDeviceContext(vl: vl, inst: inst)
  if not loadInstProcs(vl, inst):
    ctx.destroy(); return nil

  var devCnt = 0'u32
  discard vl.enumPhys(inst, addr devCnt, nil)
  if devCnt == 0'u32:
    ctx.destroy(); return nil
  var devs = newSeq[VkPtr](int(devCnt))
  discard vl.enumPhys(inst, addr devCnt, addr devs[0])

  var bestDev: VkPtr = nil
  var bestFam = -1'i32
  var bestScore = -1'i32
  var bestName = ""
  for d in devs:
    let fam = pickGraphicsQueueFam(vl, d)
    if fam < 0'i32: continue
    var props = VkPhysicalDeviceProperties()
    vl.getPhysProps(d, addr props)
    let score = case props.deviceType
      of 2'u32: 4'i32 # discrete GPU
      of 1'u32: 3'i32 # integrated GPU
      of 3'u32: 2'i32 # virtual GPU
      else: 1'i32     # CPU / llvmpipe / other
    if score > bestScore:
      bestScore = score; bestDev = d; bestFam = fam
      bestName = ""
      for ch in props.deviceName:
        if ch == '\0': break
        bestName.add(ch)
  if bestDev == nil or bestFam < 0'i32:
    ctx.destroy(); return nil
  ctx.physDev = bestDev; ctx.graphicsFam = uint32(bestFam); ctx.gpuName = bestName
  vl.getPhysMem(bestDev, addr ctx.memProps)

  var prio = 1.0'f32
  var qInfo = VkDeviceQueueCreateInfo(
    sType: VkStructureTypeDeviceQueueCreate,
    queueFamilyIndex: ctx.graphicsFam, queueCount: 1'u32, pQueuePriorities: addr prio
  )
  var swapExt = "VK_KHR_swapchain".cstring
  var devInfo = VkDeviceCreateInfo(
    sType: VkStructureTypeDeviceCreate,
    queueCreateInfoCount: 1'u32, pQueueCreateInfos: addr qInfo,
    enabledExtensionCount: (if enableSwapchain: 1'u32 else: 0'u32),
    ppEnabledExtensionNames: (if enableSwapchain: addr swapExt else: nil)
  )
  if vl.createDev(bestDev, addr devInfo, nil, addr ctx.dev) != VkSuccess or ctx.dev == nil:
    ctx.destroy(); return nil
  if not loadDevProcs(vl, ctx.dev):
    ctx.destroy(); return nil
  vl.getDevQueue(ctx.dev, ctx.graphicsFam, 0'u32, addr ctx.graphicsQueue)

  var cpInfo = VkCommandPoolCreateInfo(
    sType: VkStructureTypeCommandPoolCreate,
    flags: 0x00000002'u32, ## VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT
    queueFamilyIndex: ctx.graphicsFam
  )
  if vl.createCmdPool(ctx.dev, addr cpInfo, nil, addr ctx.cmdPool) != VkSuccess:
    ctx.destroy(); return nil
  result = ctx

proc findMemoryType*(ctx: VulkanDeviceContext; typeFilter, propFlags: uint32): int32 =
  if ctx == nil: return -1'i32
  for i in 0 ..< int(ctx.memProps.memoryTypeCount):
    if (typeFilter and (1'u32 shl uint32(i))) != 0'u32 and
       (ctx.memProps.memoryTypes[i].propertyFlags and propFlags) == propFlags:
      return int32(i)
  result = -1'i32

proc createBuffer*(ctx: VulkanDeviceContext; size: uint64; usage, memProps: uint32;
                   buf, mem: var VkHandle): bool =
  if ctx == nil or ctx.dev == nil or size == 0'u64: return false
  var bInfo = VkBufferCreateInfo(
    sType: VkStructureTypeBufferCreate, size: size,
    usage: usage, sharingMode: VkSharingModeExclusive
  )
  if ctx.vl.createBuf(ctx.dev, addr bInfo, nil, addr buf) != VkSuccess:
    return false
  var req = VkMemoryRequirements()
  ctx.vl.getBufMemReq(ctx.dev, buf, addr req)
  let mt = ctx.findMemoryType(req.memoryTypeBits, memProps)
  if mt < 0'i32:
    ctx.vl.destroyBuf(ctx.dev, buf, nil); buf = 0'u64; return false
  var aInfo = VkMemoryAllocateInfo(
    sType: VkStructureTypeMemoryAllocate,
    allocationSize: req.size, memoryTypeIndex: uint32(mt)
  )
  if ctx.vl.allocMem(ctx.dev, addr aInfo, nil, addr mem) != VkSuccess:
    ctx.vl.destroyBuf(ctx.dev, buf, nil); buf = 0'u64; return false
  if ctx.vl.bindBufMem(ctx.dev, buf, mem, 0'u64) != VkSuccess:
    ctx.vl.freeMem(ctx.dev, mem, nil); mem = 0'u64
    ctx.vl.destroyBuf(ctx.dev, buf, nil); buf = 0'u64
    return false
  result = true

proc uploadBufferData*(ctx: VulkanDeviceContext; mem: VkHandle; size: uint64; data: pointer): bool =
  if ctx == nil or ctx.dev == nil or mem == 0'u64 or data == nil or size == 0'u64: return false
  var mapped: pointer = nil
  if ctx.vl.mapMem(ctx.dev, mem, 0'u64, size, 0'u32, addr mapped) != VkSuccess or mapped == nil:
    return false
  copyMem(mapped, data, int(size))
  ctx.vl.unmapMem(ctx.dev, mem)
  result = true

proc destroyVulkanBuffer*(ctx: VulkanDeviceContext; buf, mem: VkHandle) =
  if ctx == nil or ctx.dev == nil: return
  if buf != 0'u64: ctx.vl.destroyBuf(ctx.dev, buf, nil)
  if mem != 0'u64: ctx.vl.freeMem(ctx.dev, mem, nil)

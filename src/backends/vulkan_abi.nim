## Pure-Nim Vulkan 1.x Dynamic ABI & Proc Loader (ZERO -dev headers, ZERO SDL2).
## Layer 3 (backends): imports std/dynlib ONLY.

import std/dynlib
import ./vulkan_abi_wsi

export vulkan_abi_wsi

const
  VkSuccess* = 0'i32
  VkSuboptimalKhr* = 1000001003'i32
  VkErrorOutOfDateKhr* = -1000001004'i32
  VkMaxPhysName* = 256
  VkQueueGraphicsBit* = 0x00000001'u32
  VkBufferUsageVertexBit* = 0x00000080'u32
  VkBufferUsageIndexBit* = 0x00000040'u32
  VkBufferUsageUniformBit* = 0x00000010'u32
  VkBufferUsageTransferSrcBit* = 0x00000001'u32
  VkMemoryPropertyHostVisibleBit* = 0x00000002'u32
  VkMemoryPropertyHostCoherentBit* = 0x00000004'u32
  VkSharingModeExclusive* = 0'i32
  VkCommandBufferLevelPrimary* = 0'i32
  VkStructureTypeAppInfo* = 0'u32
  VkStructureTypeInstanceCreate* = 1'u32
  VkStructureTypeDeviceQueueCreate* = 2'u32
  VkStructureTypeDeviceCreate* = 3'u32
  VkStructureTypeMemoryAllocate* = 5'u32
  VkStructureTypeFenceCreate* = 8'u32
  VkStructureTypeSemaphoreCreate* = 9'u32
  VkStructureTypeBufferCreate* = 12'u32
  VkStructureTypeCommandPoolCreate* = 39'u32
  VkStructureTypeCommandBufferAlloc* = 40'u32
  VkFormatB8G8R8A8Srgb* = 50'i32
  VkFormatB8G8R8A8Unorm* = 44'i32
  VkFormatR32Sfloat* = 100'i32  ## vertex depth attribute
  VkFormatD32Sfloat* = 126'i32  ## depth attachment
  VkColorSpaceSrgbNonlinearKhr* = 0'i32
  VkPresentModeFifoKhr* = 2'i32
  VkPresentModeMailboxKhr* = 1'i32
  VkImageUsageColorAttachmentBit* = 0x00000010'u32
  VkImageUsageDepthStencilAttachmentBit* = 0x00000020'u32
  VkImageAspectColorBit* = 0x00000001'u32
  VkImageAspectDepthBit* = 0x00000002'u32
  VkImageLayoutUndefined* = 0'i32
  VkImageLayoutColorAttachmentOpt* = 2'i32
  VkImageLayoutDepthStencilAttachmentOpt* = 3'i32
  VkImageLayoutPresentSrcKhr* = 1000001002'i32
  VkAttachmentLoadOpClear* = 1'i32
  VkAttachmentStoreOpStore* = 0'i32
  VkAttachmentLoadOpDontCare* = 2'i32
  VkAttachmentStoreOpDontCare* = 1'i32
  VkPipelineBindPointGraphics* = 0'i32
  VkSubpassContentsInline* = 0'i32
  VkPipelineStageColorAttachmentOutBit* = 0x00000400'u32
  VkPipelineStageEarlyFragmentTestsBit* = 0x00000100'u32
  VkAccessColorAttachmentWriteBit* = 0x00000100'u32
  VkAccessDepthStencilAttachmentWriteBit* = 0x00000400'u32
  VkFenceCreateSignaledBit* = 0x00000001'u32
  VkCmdBufUsageOneTimeSubmitBit* = 0x00000001'u32
  VkSubpassExternal* = 0xFFFFFFFF'u32
  VkStructureTypeImageViewCreate* = 15'u32
  VkStructureTypeFramebufferCreate* = 37'u32
  VkStructureTypeRenderPassCreate* = 38'u32
  VkStructureTypeCommandBufferBegin* = 42'u32
  VkStructureTypeRenderPassBegin* = 43'u32
  VkStructureTypeSubmitInfo* = 4'u32
  VkStructureTypeSwapchainCreateKhr* = 1000001000'u32
  VkStructureTypePresentInfoKhr* = 1000001001'u32
  VkStructureTypeWaylandSurfaceCreateKhr* = 1000006000'u32
  VkStructureTypeXlibSurfaceCreateKhr* = 1000004000'u32
  VkStructureTypeWin32SurfaceCreateKhr* = 1000009000'u32

type

  VkApplicationInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    pApplicationName*: cstring
    applicationVersion*: uint32
    pEngineName*: cstring
    engineVersion*: uint32
    apiVersion*: uint32

  VkInstanceCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    pApplicationInfo*: ptr VkApplicationInfo
    enabledLayerCount*: uint32
    ppEnabledLayerNames*: ptr cstring
    enabledExtensionCount*: uint32
    ppEnabledExtensionNames*: ptr cstring

  VkPhysicalDeviceProperties* {.bycopy.} = object
    apiVersion*, driverVersion*, vendorID*, deviceID*, deviceType*: uint32
    deviceName*: array[VkMaxPhysName, char]
    pipelineCacheUUID*: array[16, uint8]
    padding*: array[1024, uint8]

  VkExtent3D* {.bycopy.} = object
    width*, height*, depth*: uint32

  VkQueueFamilyProperties* {.bycopy.} = object
    queueFlags*: uint32
    queueCount*: uint32
    timestampValidBits*: uint32
    minImageTransferGranularity*: VkExtent3D

  VkMemoryType* {.bycopy.} = object
    propertyFlags*: uint32
    heapIndex*: uint32

  VkMemoryHeap* {.bycopy.} = object
    size*: uint64
    flags*: uint32

  VkPhysicalDeviceMemoryProperties* {.bycopy.} = object
    memoryTypeCount*: uint32
    memoryTypes*: array[32, VkMemoryType]
    memoryHeapCount*: uint32
    memoryHeaps*: array[16, VkMemoryHeap]

  VkDeviceQueueCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    queueFamilyIndex*: uint32
    queueCount*: uint32
    pQueuePriorities*: ptr float32

  VkDeviceCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    queueCreateInfoCount*: uint32
    pQueueCreateInfos*: ptr VkDeviceQueueCreateInfo
    enabledLayerCount*: uint32
    ppEnabledLayerNames*: ptr cstring
    enabledExtensionCount*: uint32
    ppEnabledExtensionNames*: ptr cstring
    pEnabledFeatures*: pointer

  VkCommandPoolCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    queueFamilyIndex*: uint32

  VkCommandBufferAllocateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    commandPool*: VkHandle
    level*: int32
    commandBufferCount*: uint32

  VkBufferCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    size*: uint64
    usage*: uint32
    sharingMode*: int32
    queueFamilyIndexCount*: uint32
    pQueueFamilyIndices*: ptr uint32

  VkMemoryRequirements* {.bycopy.} = object
    size*, alignment*: uint64
    memoryTypeBits*: uint32

  VkMemoryAllocateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    allocationSize*: uint64
    memoryTypeIndex*: uint32

  VkSemaphoreCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32

  VkFenceCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32

  VkGetInstProcAddr* = proc (inst: VkPtr; name: cstring): pointer {.cdecl.}
  VkGetDevProcAddr* = proc (dev: VkPtr; name: cstring): pointer {.cdecl.}
  VkEnumVerProc* = proc (pApiVer: ptr uint32): int32 {.cdecl.}
  VkCreateInstProc* = proc (pInfo: ptr VkInstanceCreateInfo; pAlloc: pointer; pInst: ptr VkPtr): int32 {.cdecl.}
  VkDestroyInstProc* = proc (inst: VkPtr; pAlloc: pointer) {.cdecl.}
  VkEnumPhysProc* = proc (inst: VkPtr; pCnt: ptr uint32; pDevs: ptr VkPtr): int32 {.cdecl.}
  VkGetPhysPropsProc* = proc (dev: VkPtr; pProps: ptr VkPhysicalDeviceProperties) {.cdecl.}
  VkGetPhysQFamProc* = proc (dev: VkPtr; pCnt: ptr uint32; pProps: ptr VkQueueFamilyProperties) {.cdecl.}
  VkGetPhysMemProc* = proc (dev: VkPtr; pProps: ptr VkPhysicalDeviceMemoryProperties) {.cdecl.}
  VkCreateDevProc* = proc (phys: VkPtr; pInfo: ptr VkDeviceCreateInfo; pAlloc: pointer; pDev: ptr VkPtr): int32 {.cdecl.}
  VkDestroyDevProc* = proc (dev: VkPtr; pAlloc: pointer) {.cdecl.}
  VkGetDevQueueProc* = proc (dev: VkPtr; qFam, qIdx: uint32; pQ: ptr VkPtr) {.cdecl.}
  VkDevWaitIdleProc* = proc (dev: VkPtr): int32 {.cdecl.}
  VkCreateCmdPoolProc* = proc (dev: VkPtr; pInfo: ptr VkCommandPoolCreateInfo; pAlloc: pointer; pPool: ptr VkHandle): int32 {.cdecl.}
  VkDestroyCmdPoolProc* = proc (dev: VkPtr; pool: VkHandle; pAlloc: pointer) {.cdecl.}
  VkCreateBufProc* = proc (dev: VkPtr; pInfo: ptr VkBufferCreateInfo; pAlloc: pointer; pBuf: ptr VkHandle): int32 {.cdecl.}
  VkDestroyBufProc* = proc (dev: VkPtr; buf: VkHandle; pAlloc: pointer) {.cdecl.}
  VkGetBufMemReqProc* = proc (dev: VkPtr; buf: VkHandle; pReq: ptr VkMemoryRequirements) {.cdecl.}
  VkAllocMemProc* = proc (dev: VkPtr; pInfo: ptr VkMemoryAllocateInfo; pAlloc: pointer; pMem: ptr VkHandle): int32 {.cdecl.}
  VkFreeMemProc* = proc (dev: VkPtr; mem: VkHandle; pAlloc: pointer) {.cdecl.}
  VkBindBufMemProc* = proc (dev: VkPtr; buf, mem: VkHandle; offset: uint64): int32 {.cdecl.}
  VkMapMemProc* = proc (dev: VkPtr; mem: VkHandle; offset, size: uint64; flags: uint32; ppData: ptr pointer): int32 {.cdecl.}
  VkUnmapMemProc* = proc (dev: VkPtr; mem: VkHandle) {.cdecl.}
  VkAllocCmdBufsProc* = proc (dev: VkPtr; pInfo: ptr VkCommandBufferAllocateInfo; pBufs: ptr VkPtr): int32 {.cdecl.}
  VkFreeCmdBufsProc* = proc (dev: VkPtr; pool: VkHandle; cnt: uint32; pBufs: ptr VkPtr) {.cdecl.}
  VkCreateSemProc* = proc (dev: VkPtr; pInfo: ptr VkSemaphoreCreateInfo; pAlloc: pointer; pSem: ptr VkHandle): int32 {.cdecl.}
  VkCreateFenceProc* = proc (dev: VkPtr; pInfo: ptr VkFenceCreateInfo; pAlloc: pointer; pFence: ptr VkHandle): int32 {.cdecl.}

  VulkanLib* = ref object
    handle*: LibHandle
    getInstProc*: VkGetInstProcAddr
    getDevProc*: VkGetDevProcAddr
    enumVer*: VkEnumVerProc
    createInst*: VkCreateInstProc
    destroyInst*: VkDestroyInstProc
    enumPhys*: VkEnumPhysProc
    getPhysProps*: VkGetPhysPropsProc
    getPhysQFams*: VkGetPhysQFamProc
    getPhysMem*: VkGetPhysMemProc
    createDev*: VkCreateDevProc
    destroyDev*: VkDestroyDevProc
    getDevQueue*: VkGetDevQueueProc
    devWaitIdle*: VkDevWaitIdleProc
    createCmdPool*: VkCreateCmdPoolProc
    destroyCmdPool*: VkDestroyCmdPoolProc
    createBuf*: VkCreateBufProc
    destroyBuf*: VkDestroyBufProc
    getBufMemReq*: VkGetBufMemReqProc
    allocMem*: VkAllocMemProc
    freeMem*: VkFreeMemProc
    bindBufMem*: VkBindBufMemProc
    mapMem*: VkMapMemProc
    unmapMem*: VkUnmapMemProc
    destroySurface*: VkDestroySurfaceKhrProc
    getSurfSupport*: VkGetSurfSupportProc
    getSurfCaps*: VkGetSurfCapsProc
    getSurfFmts*: VkGetSurfFmtsProc
    createWlSurf*: VkCreateWlSurfProc
    createXlibSurf*: VkCreateXlibSurfProc
    createWin32Surf*: VkCreateWin32SurfProc
    createSwapchain*: VkCreateSwapchainProc
    destroySwapchain*: VkDestroySwapchainProc
    getSwapImgs*: VkGetSwapImgsProc
    acquireNextImg*: VkAcquireNextImgProc
    queuePresent*: VkQueuePresentProc
    createImgView*: VkCreateImgViewProc
    destroyImgView*: VkDestroyImgViewProc
    createRp*: VkCreateRpProc
    destroyRp*: VkDestroyRpProc
    createFb*: VkCreateFbProc
    destroyFb*: VkDestroyFbProc
    allocCmdBufs*: VkAllocCmdBufsProc
    freeCmdBufs*: VkFreeCmdBufsProc
    beginCmdBuf*: VkBeginCmdBufProc
    endCmdBuf*: VkEndCmdBufProc
    resetCmdBuf*: VkResetCmdBufProc
    cmdBeginRp*: VkCmdBeginRpProc
    cmdEndRp*: VkCmdEndRpProc
    queueSubmit*: VkQueueSubmitProc
    createSem*: VkCreateSemProc
    destroySem*: VkDestroySemProc
    createFence*: VkCreateFenceProc
    destroyFence*: VkDestroyFenceProc
    waitFences*: VkWaitFencesProc
    resetFences*: VkResetFencesProc

proc makeVkVersion*(major, minor, patch: uint32): uint32 {.inline.} =
  (major shl 22) or (minor shl 12) or patch

proc loadVulkanLib*(): VulkanLib =
  const LibName =
    when defined(windows): "vulkan-1.dll"
    elif defined(macosx): "libvulkan.1.dylib"
    else: "libvulkan.so.1"
  let lib = loadLib(LibName)
  if lib == nil: return nil
  let gip = cast[VkGetInstProcAddr](lib.symAddr("vkGetInstanceProcAddr"))
  if gip == nil:
    unloadLib(lib); return nil
  let ci = cast[VkCreateInstProc](gip(nil, "vkCreateInstance"))
  if ci == nil:
    unloadLib(lib); return nil
  result = VulkanLib(
    handle: lib,
    getInstProc: gip,
    enumVer: cast[VkEnumVerProc](gip(nil, "vkEnumerateInstanceVersion")),
    createInst: ci
  )

proc unloadVulkanLib*(vl: VulkanLib) =
  if vl != nil and vl.handle != nil:
    unloadLib(vl.handle)
    vl.handle = nil

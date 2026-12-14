## Pure-Nim Vulkan WSI, Swapchain, RenderPass, Framebuffer & Sync ABI types (Layer 3 backends).

type
  VkHandle* = uint64
  VkPtr* = pointer

  VkExtent2D* {.bycopy.} = object
    width*, height*: uint32

  VkOffset2D* {.bycopy.} = object
    x*, y*: int32

  VkRect2D* {.bycopy.} = object
    offset*: VkOffset2D
    extent*: VkExtent2D

  VkViewport* {.bycopy.} = object
    x*, y*, width*, height*, minDepth*, maxDepth*: float32

  VkClearColorValue* {.bycopy.} = object
    float32*: array[4, float32]

  VkClearDepthStencilValue* {.bycopy.} = object
    depth*: float32
    stencil*: uint32

  VkClearValue* {.bycopy, union.} = object
    color*: VkClearColorValue
    depthStencil*: VkClearDepthStencilValue

  VkSurfaceCapabilitiesKHR* {.bycopy.} = object
    minImageCount*, maxImageCount*: uint32
    currentExtent*, minImageExtent*, maxImageExtent*: VkExtent2D
    maxImageArrayLayers*, supportedTransforms*, currentTransform*: uint32
    supportedCompositeAlpha*, supportedUsageFlags*: uint32

  VkSurfaceFormatKHR* {.bycopy.} = object
    format*, colorSpace*: int32

  VkSwapchainCreateInfoKHR* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    surface*: VkHandle
    minImageCount*: uint32
    imageFormat*, imageColorSpace*: int32
    imageExtent*: VkExtent2D
    imageArrayLayers*, imageUsage*: uint32
    imageSharingMode*: int32
    queueFamilyIndexCount*: uint32
    pQueueFamilyIndices*: ptr uint32
    preTransform*, compositeAlpha*: uint32
    presentMode*: int32
    clipped*: uint32
    oldSwapchain*: VkHandle

  VkPresentInfoKHR* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    waitSemaphoreCount*: uint32
    pWaitSemaphores*: ptr VkHandle
    swapchainCount*: uint32
    pSwapchains*: ptr VkHandle
    pImageIndices*: ptr uint32
    pResults*: ptr int32

  VkComponentMapping* {.bycopy.} = object
    r*, g*, b*, a*: int32

  VkImageSubresourceRange* {.bycopy.} = object
    aspectMask*, baseMipLevel*, levelCount*, baseArrayLayer*, layerCount*: uint32

  VkImageViewCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    image*: VkHandle
    viewType*, format*: int32
    components*: VkComponentMapping
    subresourceRange*: VkImageSubresourceRange

  VkAttachmentDescription* {.bycopy.} = object
    flags*: uint32
    format*, samples*, loadOp*, storeOp*, stencilLoadOp*, stencilStoreOp*: int32
    initialLayout*, finalLayout*: int32

  VkAttachmentReference* {.bycopy.} = object
    attachment*: uint32
    layout*: int32

  VkSubpassDescription* {.bycopy.} = object
    flags*: uint32
    pipelineBindPoint*: int32
    inputAttachmentCount*: uint32
    pInputAttachments*: pointer
    colorAttachmentCount*: uint32
    pColorAttachments*: ptr VkAttachmentReference
    pResolveAttachments*, pDepthStencilAttachment*: pointer
    preserveAttachmentCount*: uint32
    pPreserveAttachments*: pointer

  VkSubpassDependency* {.bycopy.} = object
    srcSubpass*, dstSubpass*, srcStageMask*, dstStageMask*, srcAccessMask*, dstAccessMask*, dependencyFlags*: uint32

  VkRenderPassCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, attachmentCount*: uint32
    pAttachments*: ptr VkAttachmentDescription
    subpassCount*: uint32
    pSubpasses*: ptr VkSubpassDescription
    dependencyCount*: uint32
    pDependencies*: ptr VkSubpassDependency

  VkFramebufferCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    renderPass*: VkHandle
    attachmentCount*: uint32
    pAttachments*: ptr VkHandle
    width*, height*, layers*: uint32

  VkCommandBufferBeginInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    pInheritanceInfo*: pointer

  VkRenderPassBeginInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    renderPass*, framebuffer*: VkHandle
    renderArea*: VkRect2D
    clearValueCount*: uint32
    pClearValues*: ptr VkClearValue

  VkSubmitInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    waitSemaphoreCount*: uint32
    pWaitSemaphores*: ptr VkHandle
    pWaitDstStageMask*: ptr uint32
    commandBufferCount*: uint32
    pCommandBuffers*: ptr VkPtr
    signalSemaphoreCount*: uint32
    pSignalSemaphores*: ptr VkHandle

  VkWaylandSurfaceCreateInfoKHR* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    display*, surface*: pointer

  VkXlibSurfaceCreateInfoKHR* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    dpy*: pointer
    window*: uint64

  VkWin32SurfaceCreateInfoKHR* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    hinstance*, hwnd*: pointer

  VkDestroySurfaceKhrProc* = proc (inst: VkPtr; surf: VkHandle; pAlloc: pointer) {.cdecl.}
  VkGetSurfSupportProc* = proc (phys: VkPtr; qFam: uint32; surf: VkHandle; pSup: ptr uint32): int32 {.cdecl.}
  VkGetSurfCapsProc* = proc (phys: VkPtr; surf: VkHandle; pCaps: ptr VkSurfaceCapabilitiesKHR): int32 {.cdecl.}
  VkGetSurfFmtsProc* = proc (phys: VkPtr; surf: VkHandle; pCnt: ptr uint32; pFmts: ptr VkSurfaceFormatKHR): int32 {.cdecl.}
  VkCreateWlSurfProc* = proc (inst: VkPtr; pInfo: ptr VkWaylandSurfaceCreateInfoKHR; pAlloc: pointer; pSurf: ptr VkHandle): int32 {.cdecl.}
  VkCreateXlibSurfProc* = proc (inst: VkPtr; pInfo: ptr VkXlibSurfaceCreateInfoKHR; pAlloc: pointer; pSurf: ptr VkHandle): int32 {.cdecl.}
  VkCreateWin32SurfProc* = proc (inst: VkPtr; pInfo: ptr VkWin32SurfaceCreateInfoKHR; pAlloc: pointer; pSurf: ptr VkHandle): int32 {.cdecl.}
  VkCreateSwapchainProc* = proc (dev: VkPtr; pInfo: ptr VkSwapchainCreateInfoKHR; pAlloc: pointer; pSw: ptr VkHandle): int32 {.cdecl.}
  VkDestroySwapchainProc* = proc (dev: VkPtr; sw: VkHandle; pAlloc: pointer) {.cdecl.}
  VkGetSwapImgsProc* = proc (dev: VkPtr; sw: VkHandle; pCnt: ptr uint32; pImgs: ptr VkHandle): int32 {.cdecl.}
  VkAcquireNextImgProc* = proc (dev: VkPtr; sw: VkHandle; timeout: uint64; sem, fence: VkHandle; pIdx: ptr uint32): int32 {.cdecl.}
  VkQueuePresentProc* = proc (q: VkPtr; pInfo: ptr VkPresentInfoKHR): int32 {.cdecl.}
  VkCreateImgViewProc* = proc (dev: VkPtr; pInfo: ptr VkImageViewCreateInfo; pAlloc: pointer; pView: ptr VkHandle): int32 {.cdecl.}
  VkDestroyImgViewProc* = proc (dev: VkPtr; view: VkHandle; pAlloc: pointer) {.cdecl.}
  VkCreateRpProc* = proc (dev: VkPtr; pInfo: ptr VkRenderPassCreateInfo; pAlloc: pointer; pRp: ptr VkHandle): int32 {.cdecl.}
  VkDestroyRpProc* = proc (dev: VkPtr; rp: VkHandle; pAlloc: pointer) {.cdecl.}
  VkCreateFbProc* = proc (dev: VkPtr; pInfo: ptr VkFramebufferCreateInfo; pAlloc: pointer; pFb: ptr VkHandle): int32 {.cdecl.}
  VkDestroyFbProc* = proc (dev: VkPtr; fb: VkHandle; pAlloc: pointer) {.cdecl.}
  VkBeginCmdBufProc* = proc (cmd: VkPtr; pInfo: ptr VkCommandBufferBeginInfo): int32 {.cdecl.}
  VkEndCmdBufProc* = proc (cmd: VkPtr): int32 {.cdecl.}
  VkResetCmdBufProc* = proc (cmd: VkPtr; flags: uint32): int32 {.cdecl.}
  VkCmdBeginRpProc* = proc (cmd: VkPtr; pInfo: ptr VkRenderPassBeginInfo; contents: int32) {.cdecl.}
  VkCmdEndRpProc* = proc (cmd: VkPtr) {.cdecl.}
  VkQueueSubmitProc* = proc (q: VkPtr; cnt: uint32; pSubmits: ptr VkSubmitInfo; fence: VkHandle): int32 {.cdecl.}
  VkDestroySemProc* = proc (dev: VkPtr; sem: VkHandle; pAlloc: pointer) {.cdecl.}
  VkDestroyFenceProc* = proc (dev: VkPtr; fence: VkHandle; pAlloc: pointer) {.cdecl.}
  VkWaitFencesProc* = proc (dev: VkPtr; cnt: uint32; pFences: ptr VkHandle; waitAll: uint32; timeout: uint64): int32 {.cdecl.}
  VkResetFencesProc* = proc (dev: VkPtr; cnt: uint32; pFences: ptr VkHandle): int32 {.cdecl.}

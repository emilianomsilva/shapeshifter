## Vulkan Stage 3b: Persistent Staging Buffer & Partial Texture Region Uploads.
## Layer 3 (backends): imports ./[vulkan_abi, vulkan_abi_pipe, vulkan_device, vulkan_pipeline] ONLY.

import ./[vulkan_abi, vulkan_abi_pipe, vulkan_device, vulkan_pipeline]

type
  VulkanTextureUpload* = object
    dirtyRects*: seq[VkRect2D]
    stagingBuf*, stagingMem*: VkHandle
    stagingCap*: uint64
    stagingMapped*: pointer ## persistent host mapping of the staging buffer
    copies: seq[VkBufferImageCopy]

proc addDirtyRect*(up: var VulkanTextureUpload; x, y, w, h, texW, texH: int32) =
  ## Records a clamped dirty sub-rectangle, merging any overlapping rects.
  let x0 = max(0'i32, x)
  let y0 = max(0'i32, y)
  let x1 = min(texW, x + w)
  let y1 = min(texH, y + h)
  if x1 <= x0 or y1 <= y0: return
  var rx0 = x0
  var ry0 = y0
  var rx1 = x1
  var ry1 = y1
  var i = 0
  while i < up.dirtyRects.len:
    let o = up.dirtyRects[i]
    let ox0 = o.offset.x
    let oy0 = o.offset.y
    let ox1 = ox0 + int32(o.extent.width)
    let oy1 = oy0 + int32(o.extent.height)
    if rx0 < ox1 and rx1 > ox0 and ry0 < oy1 and ry1 > oy0:
      rx0 = min(rx0, ox0)
      ry0 = min(ry0, oy0)
      rx1 = max(rx1, ox1)
      ry1 = max(ry1, oy1)
      up.dirtyRects.delete(i)
      i = 0
    else:
      inc i
  up.dirtyRects.add(VkRect2D(offset: VkOffset2D(x: rx0, y: ry0),
    extent: VkExtent2D(width: uint32(rx1 - rx0), height: uint32(ry1 - ry0))))

proc clearDirty*(up: var VulkanTextureUpload) =
  up.dirtyRects.setLen(0)
  up.copies.setLen(0)

proc stage*(ctx: VulkanDeviceContext; up: var VulkanTextureUpload;
            pixels: openArray[uint8]; texW, texH: int32): bool =
  ## Packs dirty region pixels into the persistent staging buffer and rebuilds copy records.
  ## Caller must ensure no in-flight frame still reads the staging buffer.
  up.copies.setLen(0)
  if up.dirtyRects.len == 0: return true
  if ctx == nil or ctx.dev == nil or pixels.len < int(texW) * int(texH) * 4: return false
  var total = 0'u64
  for r in up.dirtyRects:
    total += uint64(r.extent.width) * uint64(r.extent.height) * 4'u64
  if total == 0'u64: return false
  if up.stagingBuf == 0'u64 or total > up.stagingCap:
    if up.stagingMapped != nil:
      ctx.vl.unmapMem(ctx.dev, up.stagingMem)
      up.stagingMapped = nil
    ctx.destroyVulkanBuffer(up.stagingBuf, up.stagingMem)
    up.stagingBuf = 0'u64
    up.stagingMem = 0'u64
    up.stagingCap = 0'u64
    let cap = max(65536'u64, total)
    if not ctx.createBuffer(cap, VkBufferUsageTransferSrcBit,
        VkMemoryPropertyHostVisibleBit or VkMemoryPropertyHostCoherentBit,
        up.stagingBuf, up.stagingMem):
      return false
    up.stagingCap = cap
    if ctx.vl.mapMem(ctx.dev, up.stagingMem, 0'u64, cap, 0'u32, addr up.stagingMapped) != VkSuccess or
       up.stagingMapped == nil:
      up.stagingMapped = nil
      ctx.destroyVulkanBuffer(up.stagingBuf, up.stagingMem)
      up.stagingBuf = 0'u64; up.stagingMem = 0'u64; up.stagingCap = 0'u64
      return false
  let dst = cast[ptr UncheckedArray[uint8]](up.stagingMapped)
  if dst == nil: return false
  up.copies.setLen(up.dirtyRects.len)
  var off = 0'u64
  for i in 0 ..< up.dirtyRects.len:
    let r = up.dirtyRects[i]
    let rx = int(r.offset.x)
    let ry = int(r.offset.y)
    let rw = int(r.extent.width)
    let rh = int(r.extent.height)
    let rowBytes = rw * 4
    for row in 0 ..< rh:
      let src = ((ry + row) * int(texW) + rx) * 4
      copyMem(addr dst[int(off) + row * rowBytes], unsafeAddr pixels[src], rowBytes)
    up.copies[i] = VkBufferImageCopy(
      bufferOffset: off,
      bufferRowLength: 0'u32,
      bufferImageHeight: 0'u32,
      imageSubresource: VkImageSubresourceLayers(aspectMask: VkImageAspectColorBit,
        mipLevel: 0'u32, baseArrayLayer: 0'u32, layerCount: 1'u32),
      imageOffset: VkOffset3D(x: int32(rx), y: int32(ry), z: 0'i32),
      imageExtent: VkExtent3D(width: uint32(rw), height: uint32(rh), depth: 1'u32))
    off += uint64(rowBytes * rh)
  result = true

proc submit*(ctx: VulkanDeviceContext; pp: VkPipeProcs; tex: VulkanTexture;
             up: var VulkanTextureUpload): bool =
  ## Copies staged regions into the persistent texture via vkCmdCopyBufferToImage.
  if up.copies.len == 0: return true
  if ctx == nil or ctx.dev == nil or pp == nil or tex == nil or tex.image == 0'u64:
    return false
  var cmd: VkPtr = nil
  var allocCmd = VkCommandBufferAllocateInfo(sType: VkStructureTypeCommandBufferAlloc,
    commandPool: ctx.cmdPool, level: VkCommandBufferLevelPrimary, commandBufferCount: 1'u32)
  if ctx.vl.allocCmdBufs(ctx.dev, addr allocCmd, addr cmd) != VkSuccess:
    return false
  defer: ctx.vl.freeCmdBufs(ctx.dev, ctx.cmdPool, 1'u32, addr cmd)
  var bInfo = VkCommandBufferBeginInfo(sType: VkStructureTypeCommandBufferBegin,
    flags: VkCmdBufUsageOneTimeSubmitBit)
  if ctx.vl.beginCmdBuf(cmd, addr bInfo) != VkSuccess:
    return false
  let rng = VkImageSubresourceRange(aspectMask: VkImageAspectColorBit, baseMipLevel: 0'u32,
    levelCount: 1'u32, baseArrayLayer: 0'u32, layerCount: 1'u32)
  var bar1 = VkImageMemoryBarrier(sType: VkStructureTypeImageMemoryBarrier,
    srcAccessMask: VkAccessShaderReadBit, dstAccessMask: VkAccessTransferWriteBit,
    oldLayout: VkImageLayoutShaderReadOnlyOpt, newLayout: VkImageLayoutTransferDstOpt,
    srcQueueFamilyIndex: VkSubpassExternal, dstQueueFamilyIndex: VkSubpassExternal,
    image: tex.image, subresourceRange: rng)
  pp.cmdPipeBarrier(cmd, VkPipelineStageFragmentShaderBit, VkPipelineStageTransferBit,
    0'u32, 0'u32, nil, 0'u32, nil, 1'u32, addr bar1)
  pp.cmdCopyBufToImg(cmd, up.stagingBuf, tex.image, VkImageLayoutTransferDstOpt,
    uint32(up.copies.len), addr up.copies[0])
  var bar2 = VkImageMemoryBarrier(sType: VkStructureTypeImageMemoryBarrier,
    srcAccessMask: VkAccessTransferWriteBit, dstAccessMask: VkAccessShaderReadBit,
    oldLayout: VkImageLayoutTransferDstOpt, newLayout: VkImageLayoutShaderReadOnlyOpt,
    srcQueueFamilyIndex: VkSubpassExternal, dstQueueFamilyIndex: VkSubpassExternal,
    image: tex.image, subresourceRange: rng)
  pp.cmdPipeBarrier(cmd, VkPipelineStageTransferBit, VkPipelineStageFragmentShaderBit,
    0'u32, 0'u32, nil, 0'u32, nil, 1'u32, addr bar2)
  if ctx.vl.endCmdBuf(cmd) != VkSuccess:
    return false
  var sub = VkSubmitInfo(sType: VkStructureTypeSubmitInfo,
    commandBufferCount: 1'u32, pCommandBuffers: addr cmd)
  if ctx.vl.queueSubmit(ctx.graphicsQueue, 1'u32, addr sub, 0'u64) != VkSuccess:
    return false
  result = pp.queueWaitIdle(ctx.graphicsQueue) == VkSuccess

proc destroyUpload*(up: var VulkanTextureUpload; ctx: VulkanDeviceContext) =
  if ctx != nil and ctx.dev != nil:
    if up.stagingMapped != nil and up.stagingMem != 0'u64:
      ctx.vl.unmapMem(ctx.dev, up.stagingMem)
    ctx.destroyVulkanBuffer(up.stagingBuf, up.stagingMem)
  up.stagingMapped = nil
  up.stagingBuf = 0'u64
  up.stagingMem = 0'u64
  up.stagingCap = 0'u64
  up.dirtyRects.setLen(0)
  up.copies.setLen(0)

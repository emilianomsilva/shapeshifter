## Vulkan Stage 3: Graphics Pipelines, Descriptor Sets & GPU Textures.
## Layer 3 (backends): imports ./[vulkan_abi, vulkan_abi_pipe, vulkan_device, vulkan_spirv] ONLY.

import ./[vulkan_abi, vulkan_abi_pipe, vulkan_device, vulkan_spirv]

type
  VulkanPipelines* = ref object
    descLayout*, descPool*, pipeLayout*, sampler*: VkHandle
    vertMod*, solidFragMod*, texFragMod*: VkHandle
    solidPipes*, texPipes*: array[3, VkHandle] ## 0 normal, 1 additive, 2 multiply
    solidDepthPipes*, texDepthPipes*: array[3, VkHandle] ## 3D: depth test + write
    renderPass*: VkHandle
    pp: VkPipeProcs

  VulkanTexture* = ref object
    image*, mem*, view*, descSet*, descPool*: VkHandle
    w*, h*: int32

proc createShaderMod(ctx: VulkanDeviceContext; pp: VkPipeProcs; words: seq[uint32]): VkHandle =
  if words.len == 0: return 0'u64
  var info = VkShaderModuleCreateInfo(
    sType: VkStructureTypeShaderModuleCreate,
    codeSize: csize_t(words.len * 4),
    pCode: unsafeAddr words[0]
  )
  discard pp.createShaderMod(ctx.dev, addr info, nil, addr result)

proc buildPipe(ctx: VulkanDeviceContext; pp: VkPipeProcs; rp, layout, vertMod, fragMod: VkHandle;
               blendMode: int32; depth = false): VkHandle =
  var stages = [
    VkPipelineShaderStageCreateInfo(sType: VkStructureTypePipelineShaderStageCreate,
      stage: VkShaderStageVertexBit, module: vertMod, pName: "main".cstring),
    VkPipelineShaderStageCreateInfo(sType: VkStructureTypePipelineShaderStageCreate,
      stage: VkShaderStageFragmentBit, module: fragMod, pName: "main".cstring)
  ]
  var bindDesc = VkVertexInputBindingDescription(binding: 0'u32, stride: 36'u32, inputRate: 0'u32)
  var attrs = [
    VkVertexInputAttributeDescription(location: 0'u32, binding: 0'u32, format: VkFormatR32G32Sfloat, offset: 0'u32),
    VkVertexInputAttributeDescription(location: 1'u32, binding: 0'u32, format: VkFormatR32G32Sfloat, offset: 8'u32),
    VkVertexInputAttributeDescription(location: 2'u32, binding: 0'u32, format: VkFormatR32G32B32A32Sfloat, offset: 16'u32),
    VkVertexInputAttributeDescription(location: 3'u32, binding: 0'u32, format: VkFormatR32Sfloat, offset: 32'u32)
  ]
  var vInput = VkPipelineVertexInputStateCreateInfo(
    sType: VkStructureTypePipelineVertexInputCreate,
    vertexBindingDescriptionCount: 1'u32, pVertexBindingDescriptions: addr bindDesc,
    vertexAttributeDescriptionCount: 4'u32, pVertexAttributeDescriptions: addr attrs[0]
  )
  var asmInfo = VkPipelineInputAssemblyStateCreateInfo(
    sType: VkStructureTypePipelineInputAsmCreate, topology: 3'i32 # TRIANGLE_LIST
  )
  var vpState = VkPipelineViewportStateCreateInfo(
    sType: VkStructureTypePipelineViewportCreate, viewportCount: 1'u32, scissorCount: 1'u32
  )
  var raster = VkPipelineRasterizationStateCreateInfo(
    sType: VkStructureTypePipelineRasterCreate, polygonMode: 0'i32, cullMode: 0'i32,
    frontFace: 0'i32, lineWidth: 1.0'f32
  )
  var msaa = VkPipelineMultisampleStateCreateInfo(
    sType: VkStructureTypePipelineMsaaCreate, rasterizationSamples: 1'i32
  )
  var blendAtt = VkPipelineColorBlendAttachmentState(
    blendEnable: 1'u32, colorBlendOp: 0'i32, alphaBlendOp: 0'i32, colorWriteMask: 0xF'u32
  )
  ## Vulkan blend factors: 0 ZERO, 1 ONE, 4 DST_COLOR, 6 SRC_ALPHA, 7 ONE_MINUS_SRC_ALPHA.
  if blendMode == 1'i32: # additive: SRC_ALPHA / ONE
    blendAtt.srcColorBlendFactor = 6'i32
    blendAtt.dstColorBlendFactor = 1'i32
    blendAtt.srcAlphaBlendFactor = 1'i32
    blendAtt.dstAlphaBlendFactor = 1'i32
  elif blendMode == 2'i32: # multiply: DST_COLOR / ZERO (dst alpha preserved)
    blendAtt.srcColorBlendFactor = 4'i32
    blendAtt.dstColorBlendFactor = 0'i32
    blendAtt.srcAlphaBlendFactor = 0'i32
    blendAtt.dstAlphaBlendFactor = 1'i32
  else: # normal: SRC_ALPHA / ONE_MINUS_SRC_ALPHA
    blendAtt.srcColorBlendFactor = 6'i32
    blendAtt.dstColorBlendFactor = 7'i32
    blendAtt.srcAlphaBlendFactor = 1'i32
    blendAtt.dstAlphaBlendFactor = 7'i32
  var blend = VkPipelineColorBlendStateCreateInfo(
    sType: VkStructureTypePipelineColorBlendCreate,
    attachmentCount: 1'u32, pAttachments: addr blendAtt
  )
  var dynStates = [0'i32, 1'i32] # VIEWPORT, SCISSOR
  var dyn = VkPipelineDynamicStateCreateInfo(
    sType: VkStructureTypePipelineDynamicCreate,
    dynamicStateCount: 2'u32, pDynamicStates: addr dynStates[0]
  )
  ## Depth is enabled only for the 3D stream: 2D keeps painter order intact
  ## (no depth writes), and overlays drawn after 3D always stay on top.
  var ds = VkPipelineDepthStencilStateCreateInfo(
    sType: VkStructureTypePipelineDepthStencilCreate,
    depthTestEnable: (if depth: 1'u32 else: 0'u32),
    depthWriteEnable: (if depth: 1'u32 else: 0'u32),
    depthCompareOp: 3'i32, # LESS_OR_EQUAL
    minDepthBounds: 0.0'f32, maxDepthBounds: 1.0'f32
  )
  var gpInfo = VkGraphicsPipelineCreateInfo(
    sType: VkStructureTypeGraphicsPipelineCreate,
    stageCount: 2'u32, pStages: addr stages[0],
    pVertexInputState: addr vInput, pInputAssemblyState: addr asmInfo,
    pViewportState: addr vpState, pRasterizationState: addr raster,
    pMultisampleState: addr msaa, pDepthStencilState: addr ds,
    pColorBlendState: addr blend, pDynamicState: addr dyn, layout: layout, renderPass: rp
  )
  discard pp.createGraphicsPipes(ctx.dev, 0'u64, 1'u32, addr gpInfo, nil, addr result)

proc destroyPipelines(pipes: VulkanPipelines; ctx: VulkanDeviceContext) =
  let dev = ctx.dev
  for mode in 0 .. 2:
    if pipes.solidPipes[mode] != 0'u64:
      pipes.pp.destroyPipe(dev, pipes.solidPipes[mode], nil)
      pipes.solidPipes[mode] = 0'u64
    if pipes.texPipes[mode] != 0'u64:
      pipes.pp.destroyPipe(dev, pipes.texPipes[mode], nil)
      pipes.texPipes[mode] = 0'u64
    if pipes.solidDepthPipes[mode] != 0'u64:
      pipes.pp.destroyPipe(dev, pipes.solidDepthPipes[mode], nil)
      pipes.solidDepthPipes[mode] = 0'u64
    if pipes.texDepthPipes[mode] != 0'u64:
      pipes.pp.destroyPipe(dev, pipes.texDepthPipes[mode], nil)
      pipes.texDepthPipes[mode] = 0'u64

proc createAllPipes(pipes: VulkanPipelines; ctx: VulkanDeviceContext;
                    rp: VkHandle): bool =
  for mode in 0 .. 2:
    pipes.solidPipes[mode] = buildPipe(ctx, pipes.pp, rp, pipes.pipeLayout,
                                       pipes.vertMod, pipes.solidFragMod, int32(mode))
    pipes.texPipes[mode] = buildPipe(ctx, pipes.pp, rp, pipes.pipeLayout,
                                     pipes.vertMod, pipes.texFragMod, int32(mode))
    pipes.solidDepthPipes[mode] = buildPipe(ctx, pipes.pp, rp, pipes.pipeLayout,
                                           pipes.vertMod, pipes.solidFragMod, int32(mode), depth = true)
    pipes.texDepthPipes[mode] = buildPipe(ctx, pipes.pp, rp, pipes.pipeLayout,
                                         pipes.vertMod, pipes.texFragMod, int32(mode), depth = true)
    if pipes.solidPipes[mode] == 0'u64 or pipes.texPipes[mode] == 0'u64 or
       pipes.solidDepthPipes[mode] == 0'u64 or pipes.texDepthPipes[mode] == 0'u64:
      destroyPipelines(pipes, ctx)
      return false
  result = true

proc pipelineFor*(pipes: VulkanPipelines; textured: bool; blend: int32;
                  depth = false): VkHandle =
  if pipes == nil: return 0'u64
  let mode = clamp(int(blend), 0, 2)
  if depth:
    if textured: pipes.texDepthPipes[mode] else: pipes.solidDepthPipes[mode]
  else:
    if textured: pipes.texPipes[mode] else: pipes.solidPipes[mode]

proc destroy*(pipes: VulkanPipelines; ctx: VulkanDeviceContext; pp: VkPipeProcs) =
  if pipes == nil or ctx == nil or ctx.dev == nil or pp == nil: return
  if pipes.pp != nil: destroyPipelines(pipes, ctx)
  let dev = ctx.dev
  if pipes.pipeLayout != 0'u64: pp.destroyPipeLayout(dev, pipes.pipeLayout, nil)
  if pipes.descPool != 0'u64: pp.destroyDescPool(dev, pipes.descPool, nil)
  if pipes.descLayout != 0'u64: pp.destroyDescLayout(dev, pipes.descLayout, nil)
  if pipes.sampler != 0'u64: pp.destroySampler(dev, pipes.sampler, nil)
  if pipes.vertMod != 0'u64: pp.destroyShaderMod(dev, pipes.vertMod, nil)
  if pipes.solidFragMod != 0'u64: pp.destroyShaderMod(dev, pipes.solidFragMod, nil)
  if pipes.texFragMod != 0'u64: pp.destroyShaderMod(dev, pipes.texFragMod, nil)
  pipes.pipeLayout = 0'u64; pipes.descPool = 0'u64; pipes.descLayout = 0'u64
  pipes.sampler = 0'u64; pipes.renderPass = 0'u64; pipes.pp = nil
  pipes.vertMod = 0'u64; pipes.solidFragMod = 0'u64; pipes.texFragMod = 0'u64

proc retargetRenderPass*(pipes: VulkanPipelines; ctx: VulkanDeviceContext;
                         pp: VkPipeProcs; renderPass: VkHandle): bool =
  ## Rebuilds only the graphics pipelines after a swapchain render-pass change.
  if pipes == nil or ctx == nil or ctx.dev == nil or pp == nil or renderPass == 0'u64:
    return false
  var allOk = pipes.renderPass == renderPass
  if allOk:
    for mode in 0 .. 2:
      if pipes.solidPipes[mode] == 0'u64 or pipes.texPipes[mode] == 0'u64 or
         pipes.solidDepthPipes[mode] == 0'u64 or pipes.texDepthPipes[mode] == 0'u64:
        allOk = false
        break
  if allOk: return true
  if pipes.pp != nil: destroyPipelines(pipes, ctx)
  pipes.pp = pp
  if not createAllPipes(pipes, ctx, renderPass):
    pipes.renderPass = 0'u64
    return false
  pipes.renderPass = renderPass
  result = true

proc initVulkanPipelines*(ctx: VulkanDeviceContext; pp: VkPipeProcs; renderPass: VkHandle): VulkanPipelines =
  if ctx == nil or pp == nil or renderPass == 0'u64: return nil
  let pipes = VulkanPipelines(pp: pp)
  var b0 = VkDescriptorSetLayoutBinding(
    binding: 0'u32, descriptorType: VkDescriptorTypeCombinedImageSampler,
    descriptorCount: 1'u32, stageFlags: VkShaderStageFragmentBit
  )
  var dslInfo = VkDescriptorSetLayoutCreateInfo(
    sType: VkStructureTypeDescSetLayoutCreate, bindingCount: 1'u32, pBindings: addr b0
  )
  if pp.createDescLayout(ctx.dev, addr dslInfo, nil, addr pipes.descLayout) != VkSuccess:
    pipes.destroy(ctx, pp); return nil
  var pSize = VkDescriptorPoolSize(kind: VkDescriptorTypeCombinedImageSampler, descriptorCount: 128'u32)
  var dpInfo = VkDescriptorPoolCreateInfo(
    sType: VkStructureTypeDescPoolCreate, flags: 1'u32, # FREE_DESCRIPTOR_SET_BIT
    maxSets: 128'u32, poolSizeCount: 1'u32, pPoolSizes: addr pSize
  )
  if pp.createDescPool(ctx.dev, addr dpInfo, nil, addr pipes.descPool) != VkSuccess:
    pipes.destroy(ctx, pp); return nil
  var pcRange = VkPushConstantRange(stageFlags: VkShaderStageVertexBit, offset: 0'u32, size: 8'u32)
  var plInfo = VkPipelineLayoutCreateInfo(
    sType: VkStructureTypePipelineLayoutCreate,
    setLayoutCount: 1'u32, pSetLayouts: addr pipes.descLayout,
    pushConstantRangeCount: 1'u32, pPushConstantRanges: addr pcRange
  )
  if pp.createPipeLayout(ctx.dev, addr plInfo, nil, addr pipes.pipeLayout) != VkSuccess:
    pipes.destroy(ctx, pp); return nil
  var sampInfo = VkSamplerCreateInfo(
    sType: VkStructureTypeSamplerCreate, magFilter: 1'i32, minFilter: 1'i32, # LINEAR
    addressModeU: 2'i32, addressModeV: 2'i32, addressModeW: 2'i32 # CLAMP_TO_EDGE
  )
  if pp.createSampler(ctx.dev, addr sampInfo, nil, addr pipes.sampler) != VkSuccess:
    pipes.destroy(ctx, pp); return nil
  pipes.vertMod = createShaderMod(ctx, pp, build2DVertSpirv())
  pipes.solidFragMod = createShaderMod(ctx, pp, buildSolidFragSpirv())
  pipes.texFragMod = createShaderMod(ctx, pp, buildTexturedFragSpirv())
  if pipes.vertMod == 0'u64 or pipes.solidFragMod == 0'u64 or pipes.texFragMod == 0'u64:
    pipes.destroy(ctx, pp); return nil
  if not createAllPipes(pipes, ctx, renderPass):
    pipes.destroy(ctx, pp); return nil
  pipes.renderPass = renderPass
  result = pipes

proc destroy*(tex: VulkanTexture; ctx: VulkanDeviceContext; pp: VkPipeProcs) =
  if tex == nil or ctx == nil or ctx.dev == nil or pp == nil: return
  if tex.descSet != 0'u64 and tex.descPool != 0'u64 and pp.freeDescSets != nil:
    discard pp.freeDescSets(ctx.dev, tex.descPool, 1'u32, addr tex.descSet)
  tex.descSet = 0'u64; tex.descPool = 0'u64
  if tex.view != 0'u64:
    ctx.vl.destroyImgView(ctx.dev, tex.view, nil); tex.view = 0'u64
  if tex.image != 0'u64:
    pp.destroyImg(ctx.dev, tex.image, nil); tex.image = 0'u64
  if tex.mem != 0'u64:
    ctx.vl.freeMem(ctx.dev, tex.mem, nil); tex.mem = 0'u64

proc createVulkanTexture*(ctx: VulkanDeviceContext; pp: VkPipeProcs; pipes: VulkanPipelines;
                          w, h: int32; rgba: openArray[uint8]; srgb = false): VulkanTexture =
  if ctx == nil or pp == nil or pipes == nil or w <= 0'i32 or h <= 0'i32 or rgba.len < int(w * h * 4):
    return nil
  var stBuf, stMem: VkHandle = 0'u64
  let byteSz = uint64(w * h * 4)
  if not ctx.createBuffer(byteSz, VkBufferUsageTransferSrcBit,
      VkMemoryPropertyHostVisibleBit or VkMemoryPropertyHostCoherentBit, stBuf, stMem):
    return nil
  defer: ctx.destroyVulkanBuffer(stBuf, stMem)
  if not ctx.uploadBufferData(stMem, byteSz, unsafeAddr rgba[0]): return nil

  let fmt = if srgb: VkFormatR8G8B8A8Srgb else: VkFormatR8G8B8A8Unorm
  let tex = VulkanTexture(w: w, h: h, descPool: pipes.descPool)
  var imgInfo = VkImageCreateInfo(
    sType: VkStructureTypeImageCreate, imageType: 1'i32, format: fmt,
    extent: VkExtent3D(width: uint32(w), height: uint32(h), depth: 1'u32),
    mipLevels: 1'u32, arrayLayers: 1'u32, samples: 1'i32, tiling: 0'i32,
    usage: VkImageUsageTransferDstBit or VkImageUsageSampledBit,
    sharingMode: VkSharingModeExclusive, initialLayout: VkImageLayoutUndefined
  )
  if pp.createImg(ctx.dev, addr imgInfo, nil, addr tex.image) != VkSuccess: return nil
  var req = VkMemoryRequirements()
  pp.getImgMemReq(ctx.dev, tex.image, addr req)
  let mt = ctx.findMemoryType(req.memoryTypeBits, VkMemoryPropertyDeviceLocalBit)
  if mt < 0'i32: tex.destroy(ctx, pp); return nil
  var aInfo = VkMemoryAllocateInfo(sType: VkStructureTypeMemoryAllocate, allocationSize: req.size, memoryTypeIndex: uint32(mt))
  if ctx.vl.allocMem(ctx.dev, addr aInfo, nil, addr tex.mem) != VkSuccess or
     pp.bindImgMem(ctx.dev, tex.image, tex.mem, 0'u64) != VkSuccess:
    tex.destroy(ctx, pp); return nil

  var cmd: VkPtr = nil
  var allocCmd = VkCommandBufferAllocateInfo(sType: VkStructureTypeCommandBufferAlloc,
    commandPool: ctx.cmdPool, level: VkCommandBufferLevelPrimary, commandBufferCount: 1'u32)
  if ctx.vl.allocCmdBufs(ctx.dev, addr allocCmd, addr cmd) != VkSuccess:
    tex.destroy(ctx, pp); return nil
  defer: ctx.vl.freeCmdBufs(ctx.dev, ctx.cmdPool, 1'u32, addr cmd)
  var bInfo = VkCommandBufferBeginInfo(sType: VkStructureTypeCommandBufferBegin, flags: VkCmdBufUsageOneTimeSubmitBit)
  if ctx.vl.beginCmdBuf(cmd, addr bInfo) != VkSuccess:
    tex.destroy(ctx, pp); return nil
  let rng = VkImageSubresourceRange(aspectMask: VkImageAspectColorBit, levelCount: 1'u32, layerCount: 1'u32)
  var bar1 = VkImageMemoryBarrier(sType: VkStructureTypeImageMemoryBarrier,
    srcAccessMask: 0'u32, dstAccessMask: 0x1000'u32, oldLayout: VkImageLayoutUndefined,
    newLayout: VkImageLayoutTransferDstOpt, srcQueueFamilyIndex: VkSubpassExternal,
    dstQueueFamilyIndex: VkSubpassExternal, image: tex.image, subresourceRange: rng)
  pp.cmdPipeBarrier(cmd, 1'u32, 0x1000'u32, 0'u32, 0'u32, nil, 0'u32, nil, 1'u32, addr bar1)
  var copyReg = VkBufferImageCopy(
    imageSubresource: VkImageSubresourceLayers(aspectMask: VkImageAspectColorBit, layerCount: 1'u32),
    imageExtent: VkExtent3D(width: uint32(w), height: uint32(h), depth: 1'u32)
  )
  pp.cmdCopyBufToImg(cmd, stBuf, tex.image, VkImageLayoutTransferDstOpt, 1'u32, addr copyReg)
  var bar2 = VkImageMemoryBarrier(sType: VkStructureTypeImageMemoryBarrier,
    srcAccessMask: 0x1000'u32, dstAccessMask: 0x20'u32, oldLayout: VkImageLayoutTransferDstOpt,
    newLayout: VkImageLayoutShaderReadOnlyOpt, srcQueueFamilyIndex: VkSubpassExternal,
    dstQueueFamilyIndex: VkSubpassExternal, image: tex.image, subresourceRange: rng)
  pp.cmdPipeBarrier(cmd, 0x1000'u32, 0x80'u32, 0'u32, 0'u32, nil, 0'u32, nil, 1'u32, addr bar2)
  if ctx.vl.endCmdBuf(cmd) != VkSuccess:
    tex.destroy(ctx, pp); return nil
  var sub = VkSubmitInfo(sType: VkStructureTypeSubmitInfo, commandBufferCount: 1'u32, pCommandBuffers: addr cmd)
  if ctx.vl.queueSubmit(ctx.graphicsQueue, 1'u32, addr sub, 0'u64) != VkSuccess or
     pp.queueWaitIdle(ctx.graphicsQueue) != VkSuccess:
    tex.destroy(ctx, pp); return nil

  var ivInfo = VkImageViewCreateInfo(sType: VkStructureTypeImageViewCreate, image: tex.image,
    viewType: 1'i32, format: fmt, subresourceRange: rng)
  if ctx.vl.createImgView(ctx.dev, addr ivInfo, nil, addr tex.view) != VkSuccess:
    tex.destroy(ctx, pp); return nil
  var dsAlloc = VkDescriptorSetAllocateInfo(sType: VkStructureTypeDescSetAlloc,
    descriptorPool: pipes.descPool, descriptorSetCount: 1'u32, pSetLayouts: addr pipes.descLayout)
  if pp.allocDescSets(ctx.dev, addr dsAlloc, addr tex.descSet) != VkSuccess:
    tex.destroy(ctx, pp); return nil
  var di = VkDescriptorImageInfo(sampler: pipes.sampler, imageView: tex.view, imageLayout: VkImageLayoutShaderReadOnlyOpt)
  var wds = VkWriteDescriptorSet(sType: VkStructureTypeWriteDescSet, dstSet: tex.descSet,
    descriptorCount: 1'u32, descriptorType: VkDescriptorTypeCombinedImageSampler, pImageInfo: addr di)
  pp.updateDescSets(ctx.dev, 1'u32, addr wds, 0'u32, nil)
  result = tex

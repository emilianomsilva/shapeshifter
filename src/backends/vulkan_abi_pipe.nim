## Pure-Nim Vulkan Graphics Pipeline, Descriptor, Image & Draw Command ABI (Layer 3 backends).

import ./vulkan_abi

const
  VkStructureTypeShaderModuleCreate* = 16'u32
  VkStructureTypePipelineShaderStageCreate* = 18'u32
  VkStructureTypePipelineVertexInputCreate* = 19'u32
  VkStructureTypePipelineInputAsmCreate* = 20'u32
  VkStructureTypePipelineViewportCreate* = 22'u32
  VkStructureTypePipelineRasterCreate* = 23'u32
  VkStructureTypePipelineMsaaCreate* = 24'u32
  VkStructureTypePipelineColorBlendCreate* = 26'u32
  VkStructureTypePipelineDynamicCreate* = 27'u32
  VkStructureTypeGraphicsPipelineCreate* = 28'u32
  VkStructureTypePipelineLayoutCreate* = 30'u32
  VkStructureTypeSamplerCreate* = 31'u32
  VkStructureTypeDescSetLayoutCreate* = 32'u32
  VkStructureTypeDescPoolCreate* = 33'u32
  VkStructureTypeDescSetAlloc* = 34'u32
  VkStructureTypeWriteDescSet* = 35'u32
  VkStructureTypeImageCreate* = 14'u32
  VkStructureTypePipelineDepthStencilCreate* = 27'u32
  VkStructureTypeImageMemoryBarrier* = 45'u32
  VkShaderStageVertexBit* = 0x00000001'u32
  VkShaderStageFragmentBit* = 0x00000010'u32
  VkFormatR8G8B8A8Unorm* = 37'i32
  VkFormatR8G8B8A8Srgb* = 43'i32
  VkFormatR32G32Sfloat* = 103'i32
  VkFormatR32G32B32A32Sfloat* = 109'i32
  VkImageUsageTransferDstBit* = 0x00000002'u32
  VkImageUsageSampledBit* = 0x00000004'u32
  VkImageLayoutTransferDstOpt* = 7'i32
  VkImageLayoutShaderReadOnlyOpt* = 5'i32
  VkDescriptorTypeCombinedImageSampler* = 1'i32
  VkMemoryPropertyDeviceLocalBit* = 0x00000001'u32
  VkPipelineStageFragmentShaderBit* = 0x00000080'u32
  VkPipelineStageTransferBit* = 0x00001000'u32
  VkAccessShaderReadBit* = 0x00000020'u32
  VkAccessTransferWriteBit* = 0x00001000'u32

type
  VkShaderModuleCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    codeSize*: csize_t
    pCode*: ptr uint32

  VkPipelineShaderStageCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, stage*: uint32
    module*: VkHandle
    pName*: cstring
    pSpecializationInfo*: pointer

  VkVertexInputBindingDescription* {.bycopy.} = object
    binding*, stride*, inputRate*: uint32

  VkVertexInputAttributeDescription* {.bycopy.} = object
    location*, binding*: uint32
    format*: int32
    offset*: uint32

  VkPipelineVertexInputStateCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, vertexBindingDescriptionCount*: uint32
    pVertexBindingDescriptions*: ptr VkVertexInputBindingDescription
    vertexAttributeDescriptionCount*: uint32
    pVertexAttributeDescriptions*: ptr VkVertexInputAttributeDescription

  VkPipelineInputAssemblyStateCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    topology*: int32
    primitiveRestartEnable*: uint32

  VkPipelineViewportStateCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, viewportCount*: uint32
    pViewports*: ptr VkViewport
    scissorCount*: uint32
    pScissors*: ptr VkRect2D

  VkPipelineRasterizationStateCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, depthClampEnable*, rasterizerDiscardEnable*: uint32
    polygonMode*, cullMode*, frontFace*: int32
    depthBiasEnable*: uint32
    depthBiasConstantFactor*, depthBiasClamp*, depthBiasSlopeFactor*, lineWidth*: float32

  VkPipelineMultisampleStateCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    rasterizationSamples*: int32
    sampleShadingEnable*: uint32
    minSampleShading*: float32
    pSampleMask*: pointer
    alphaToCoverageEnable*, alphaToOneEnable*: uint32

  VkPipelineColorBlendAttachmentState* {.bycopy.} = object
    blendEnable*: uint32
    srcColorBlendFactor*, dstColorBlendFactor*, colorBlendOp*: int32
    srcAlphaBlendFactor*, dstAlphaBlendFactor*, alphaBlendOp*: int32
    colorWriteMask*: uint32

  VkPipelineColorBlendStateCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, logicOpEnable*: uint32
    logicOp*: int32
    attachmentCount*: uint32
    pAttachments*: ptr VkPipelineColorBlendAttachmentState
    blendConstants*: array[4, float32]

  VkStencilOpState* {.bycopy.} = object
    failOp*, passOp*, depthFailOp*, compareOp*: int32
    compareMask*, writeMask*, reference*: uint32

  VkPipelineDepthStencilStateCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, depthTestEnable*, depthWriteEnable*: uint32
    depthCompareOp*: int32
    depthBoundsTestEnable*, stencilTestEnable*: uint32
    front*, back*: VkStencilOpState
    minDepthBounds*, maxDepthBounds*: float32

  VkPipelineDynamicStateCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, dynamicStateCount*: uint32
    pDynamicStates*: ptr int32

  VkPushConstantRange* {.bycopy.} = object
    stageFlags*, offset*, size*: uint32

  VkPipelineLayoutCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, setLayoutCount*: uint32
    pSetLayouts*: ptr VkHandle
    pushConstantRangeCount*: uint32
    pPushConstantRanges*: ptr VkPushConstantRange

  VkGraphicsPipelineCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, stageCount*: uint32
    pStages*: ptr VkPipelineShaderStageCreateInfo
    pVertexInputState*: ptr VkPipelineVertexInputStateCreateInfo
    pInputAssemblyState*: ptr VkPipelineInputAssemblyStateCreateInfo
    pTessellationState*: pointer
    pViewportState*: ptr VkPipelineViewportStateCreateInfo
    pRasterizationState*: ptr VkPipelineRasterizationStateCreateInfo
    pMultisampleState*: ptr VkPipelineMultisampleStateCreateInfo
    pDepthStencilState*: pointer
    pColorBlendState*: ptr VkPipelineColorBlendStateCreateInfo
    pDynamicState*: ptr VkPipelineDynamicStateCreateInfo
    layout*, renderPass*: VkHandle
    subpass*: uint32
    basePipelineHandle*: VkHandle
    basePipelineIndex*: int32

  VkDescriptorSetLayoutBinding* {.bycopy.} = object
    binding*: uint32
    descriptorType*: int32
    descriptorCount*, stageFlags*: uint32
    pImmutableSamplers*: pointer

  VkDescriptorSetLayoutCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, bindingCount*: uint32
    pBindings*: ptr VkDescriptorSetLayoutBinding

  VkDescriptorPoolSize* {.bycopy.} = object
    kind*: int32
    descriptorCount*: uint32

  VkDescriptorPoolCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*, maxSets*, poolSizeCount*: uint32
    pPoolSizes*: ptr VkDescriptorPoolSize

  VkDescriptorSetAllocateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    descriptorPool*: VkHandle
    descriptorSetCount*: uint32
    pSetLayouts*: ptr VkHandle

  VkDescriptorImageInfo* {.bycopy.} = object
    sampler*, imageView*: VkHandle
    imageLayout*: int32

  VkWriteDescriptorSet* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    dstSet*: VkHandle
    dstBinding*, dstArrayElement*, descriptorCount*: uint32
    descriptorType*: int32
    pImageInfo*: ptr VkDescriptorImageInfo
    pBufferInfo*, pTexelBufferView*: pointer

  VkSamplerCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    magFilter*, minFilter*, mipmapMode*, addressModeU*, addressModeV*, addressModeW*: int32
    mipLodBias*: float32
    anisotropyEnable*: uint32
    maxAnisotropy*: float32
    compareEnable*: uint32
    compareOp*: int32
    minLod*, maxLod*: float32
    borderColor*: int32
    unnormalizedCoordinates*: uint32

  VkImageCreateInfo* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    flags*: uint32
    imageType*, format*: int32
    extent*: VkExtent3D
    mipLevels*, arrayLayers*: uint32
    samples*, tiling*: int32
    usage*: uint32
    sharingMode*: int32
    queueFamilyIndexCount*: uint32
    pQueueFamilyIndices*: ptr uint32
    initialLayout*: int32

  VkImageSubresourceLayers* {.bycopy.} = object
    aspectMask*, mipLevel*, baseArrayLayer*, layerCount*: uint32

  VkBufferImageCopy* {.bycopy.} = object
    bufferOffset*: uint64
    bufferRowLength*, bufferImageHeight*: uint32
    imageSubresource*: VkImageSubresourceLayers
    imageOffset*: VkOffset3D
    imageExtent*: VkExtent3D

  VkOffset3D* {.bycopy.} = object
    x*, y*, z*: int32

  VkImageMemoryBarrier* {.bycopy.} = object
    sType*: uint32
    pNext*: pointer
    srcAccessMask*, dstAccessMask*: uint32
    oldLayout*, newLayout*: int32
    srcQueueFamilyIndex*, dstQueueFamilyIndex*: uint32
    image*: VkHandle
    subresourceRange*: VkImageSubresourceRange

  VkPipeProcs* = ref object
    createShaderMod*: proc (dev: VkPtr; pInfo: ptr VkShaderModuleCreateInfo; pAlloc: pointer; pMod: ptr VkHandle): int32 {.cdecl.}
    destroyShaderMod*: proc (dev: VkPtr; m: VkHandle; pAlloc: pointer) {.cdecl.}
    createDescLayout*: proc (dev: VkPtr; pInfo: ptr VkDescriptorSetLayoutCreateInfo; pAlloc: pointer; pL: ptr VkHandle): int32 {.cdecl.}
    destroyDescLayout*: proc (dev: VkPtr; l: VkHandle; pAlloc: pointer) {.cdecl.}
    createDescPool*: proc (dev: VkPtr; pInfo: ptr VkDescriptorPoolCreateInfo; pAlloc: pointer; pP: ptr VkHandle): int32 {.cdecl.}
    destroyDescPool*: proc (dev: VkPtr; p: VkHandle; pAlloc: pointer) {.cdecl.}
    allocDescSets*: proc (dev: VkPtr; pInfo: ptr VkDescriptorSetAllocInfoPtr; pSets: ptr VkHandle): int32 {.cdecl.}
    freeDescSets*: proc (dev: VkPtr; pool: VkHandle; cnt: uint32; pSets: ptr VkHandle): int32 {.cdecl.}
    updateDescSets*: proc (dev: VkPtr; wCnt: uint32; pW: ptr VkWriteDescriptorSet; cCnt: uint32; pC: pointer) {.cdecl.}
    createPipeLayout*: proc (dev: VkPtr; pInfo: ptr VkPipelineLayoutCreateInfo; pAlloc: pointer; pL: ptr VkHandle): int32 {.cdecl.}
    destroyPipeLayout*: proc (dev: VkPtr; l: VkHandle; pAlloc: pointer) {.cdecl.}
    createGraphicsPipes*: proc (dev: VkPtr; cache: VkHandle; cnt: uint32; pInfos: ptr VkGraphicsPipelineCreateInfo; pAlloc: pointer; pPipes: ptr VkHandle): int32 {.cdecl.}
    destroyPipe*: proc (dev: VkPtr; p: VkHandle; pAlloc: pointer) {.cdecl.}
    createSampler*: proc (dev: VkPtr; pInfo: ptr VkSamplerCreateInfo; pAlloc: pointer; pS: ptr VkHandle): int32 {.cdecl.}
    destroySampler*: proc (dev: VkPtr; s: VkHandle; pAlloc: pointer) {.cdecl.}
    createImg*: proc (dev: VkPtr; pInfo: ptr VkImageCreateInfo; pAlloc: pointer; pImg: ptr VkHandle): int32 {.cdecl.}
    destroyImg*: proc (dev: VkPtr; img: VkHandle; pAlloc: pointer) {.cdecl.}
    getImgMemReq*: proc (dev: VkPtr; img: VkHandle; pReq: ptr VkMemoryRequirements) {.cdecl.}
    bindImgMem*: proc (dev: VkPtr; img, mem: VkHandle; off: uint64): int32 {.cdecl.}
    cmdBindPipe*: proc (cmd: VkPtr; bindPt: int32; pipe: VkHandle) {.cdecl.}
    cmdSetViewport*: proc (cmd: VkPtr; first, cnt: uint32; pVp: ptr VkViewport) {.cdecl.}
    cmdSetScissor*: proc (cmd: VkPtr; first, cnt: uint32; pSc: ptr VkRect2D) {.cdecl.}
    cmdBindVertBufs*: proc (cmd: VkPtr; first, cnt: uint32; pBufs: ptr VkHandle; pOffs: ptr uint64) {.cdecl.}
    cmdBindDescSets*: proc (cmd: VkPtr; bindPt: int32; layout: VkHandle; first, cnt: uint32; pSets: ptr VkHandle; dynCnt: uint32; pDyn: ptr uint32) {.cdecl.}
    cmdPushConstants*: proc (cmd: VkPtr; layout: VkHandle; stages, off, sz: uint32; pVals: pointer) {.cdecl.}
    cmdDraw*: proc (cmd: VkPtr; vCnt, iCnt, firstV, firstI: uint32) {.cdecl.}
    cmdPipeBarrier*: proc (cmd: VkPtr; srcStage, dstStage, depFlags, mCnt: uint32; pM: pointer; bCnt: uint32; pB: pointer; iCnt: uint32; pI: ptr VkImageMemoryBarrier) {.cdecl.}
    cmdCopyBufToImg*: proc (cmd: VkPtr; srcBuf: VkHandle; dstImg: VkHandle; layout: int32; regCnt: uint32; pRegs: ptr VkBufferImageCopy) {.cdecl.}
    queueWaitIdle*: proc (q: VkPtr): int32 {.cdecl.}

  VkDescriptorSetAllocInfoPtr* = VkDescriptorSetAllocateInfo

proc loadVkPipeProcs*(vl: VulkanLib; dev: VkPtr): VkPipeProcs =
  if vl == nil or dev == nil or vl.getDevProc == nil: return nil
  let p = VkPipeProcs()
  template ld(f: untyped; n: string) =
    p.f = cast[typeof(p.f)](vl.getDevProc(dev, n.cstring))
    if p.f == nil: return nil
  ld(createShaderMod, "vkCreateShaderModule"); ld(destroyShaderMod, "vkDestroyShaderModule")
  ld(createDescLayout, "vkCreateDescriptorSetLayout"); ld(destroyDescLayout, "vkDestroyDescriptorSetLayout")
  ld(createDescPool, "vkCreateDescriptorPool"); ld(destroyDescPool, "vkDestroyDescriptorPool")
  ld(allocDescSets, "vkAllocateDescriptorSets"); ld(freeDescSets, "vkFreeDescriptorSets")
  ld(updateDescSets, "vkUpdateDescriptorSets")
  ld(createPipeLayout, "vkCreatePipelineLayout"); ld(destroyPipeLayout, "vkDestroyPipelineLayout")
  ld(createGraphicsPipes, "vkCreateGraphicsPipelines"); ld(destroyPipe, "vkDestroyPipeline")
  ld(createSampler, "vkCreateSampler"); ld(destroySampler, "vkDestroySampler")
  ld(createImg, "vkCreateImage"); ld(destroyImg, "vkDestroyImage")
  ld(getImgMemReq, "vkGetImageMemoryRequirements"); ld(bindImgMem, "vkBindImageMemory")
  ld(cmdBindPipe, "vkCmdBindPipeline"); ld(cmdSetViewport, "vkCmdSetViewport")
  ld(cmdSetScissor, "vkCmdSetScissor"); ld(cmdBindVertBufs, "vkCmdBindVertexBuffers")
  ld(cmdBindDescSets, "vkCmdBindDescriptorSets"); ld(cmdPushConstants, "vkCmdPushConstants")
  ld(cmdDraw, "vkCmdDraw"); ld(cmdPipeBarrier, "vkCmdPipelineBarrier")
  ld(cmdCopyBufToImg, "vkCmdCopyBufferToImage"); ld(queueWaitIdle, "vkQueueWaitIdle")
  result = p

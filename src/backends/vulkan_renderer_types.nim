## Vulkan 2D renderer state types (split from vulkan_renderer).
## Layer 3 (backends): imports contracts/* and sibling Vulkan modules ONLY.

import std/tables
import contracts/geometry
import ./[font_stb, vulkan_abi, vulkan_abi_pipe, vulkan_device, vulkan_pipeline,
          vulkan_shapes, vulkan_swapchain, vulkan_upload]

type
  VkBatch* = object
    textured*: bool
    descSet*: VkHandle
    firstVert*, vertCount*: uint32
    scissor*: VkRect2D
    blend*: int32 ## 0 normal, 1 additive, 2 multiply
    depth*: bool ## 3D stream: depth-tested pipeline

  VkClipState* = object
    rect*: Rect
    poly*: seq[VkPt]

  VulkanRenderer* = ref object
    ctx*: VulkanDeviceContext
    pp*: VkPipeProcs
    pipes*: VulkanPipelines
    font*: FontEngine
    atlasTex*: VulkanTexture
    atlasPixels*: seq[uint8]
    atlasUpload*: VulkanTextureUpload
    images*: Table[string, VulkanTexture]
    vbo*, vboMem*: array[MaxFramesInFlight, VkHandle]
    vboCapBytes*: array[MaxFramesInFlight, uint64]
    vboMapped*: array[MaxFramesInFlight, pointer]
    verts*: seq[float32]
    batches*: seq[VkBatch]
    curScissor*: VkRect2D
    layerAlpha*: float32
    alphaStack*: seq[float32]
    srgbOut*: bool
    curBlend*: int32
    in3d*: bool
    dpiX*, dpiY*: float32
    logicalW*, logicalH*: float32
    drawableW*, drawableH*: int32
    geomTris*: seq[VkTri]
    geomStroke*: seq[float32]
    curClip*: VkClipState
    clipStack*: seq[VkClipState]

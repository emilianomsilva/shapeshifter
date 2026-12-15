## Vulkan 2D renderer construction, image registration, and teardown.
## Layer 3 (backends): imports contracts/*, sibling Vulkan/font modules and std/*.

import std/tables
import contracts/nodes
import ./[font_stb, image_stb, vulkan_abi, vulkan_abi_pipe, vulkan_device,
          vulkan_pipeline, vulkan_renderer_types, vulkan_swapchain, vulkan_upload]

proc destroy*(vr: VulkanRenderer) =
  if vr == nil or vr.ctx == nil or vr.pp == nil: return
  discard vr.ctx.vl.devWaitIdle(vr.ctx.dev)
  for _, t in vr.images.pairs: t.destroy(vr.ctx, vr.pp)
  vr.images.clear()
  if vr.atlasTex != nil: vr.atlasTex.destroy(vr.ctx, vr.pp); vr.atlasTex = nil
  vr.atlasUpload.destroyUpload(vr.ctx)
  for i in 0 ..< MaxFramesInFlight:
    if vr.vboMapped[i] != nil and vr.vboMem[i] != 0'u64:
      vr.ctx.vl.unmapMem(vr.ctx.dev, vr.vboMem[i])
    vr.ctx.destroyVulkanBuffer(vr.vbo[i], vr.vboMem[i])
    vr.vbo[i] = 0'u64; vr.vboMem[i] = 0'u64; vr.vboCapBytes[i] = 0'u64
    vr.vboMapped[i] = nil
  vr.pipes.destroy(vr.ctx, vr.pp)

proc initVulkanRenderer*(ctx: VulkanDeviceContext; renderPass: VkHandle; font: FontEngine): VulkanRenderer =
  if ctx == nil or renderPass == 0'u64: return nil
  let pp = loadVkPipeProcs(ctx.vl, ctx.dev)
  if pp == nil: return nil
  let pipes = initVulkanPipelines(ctx, pp, renderPass)
  if pipes == nil: return nil
  let vr = VulkanRenderer(ctx: ctx, pp: pp, pipes: pipes, font: font,
                          images: initTable[string, VulkanTexture]())
  if font != nil:
    vr.atlasPixels = newSeq[uint8](int(AtlasSize * AtlasSize * 4))
    font.setAtlasCallbacks(
      onUpload = proc (ax, ay, aw, ah: int32; px: openArray[uint8]) {.gcsafe, raises: [].} =
        let bpp = if font.lcdMode: 4 else: 1
        for row in 0 ..< int(ah):
          for colIdx in 0 ..< int(aw):
            let dst = ((int(ay) + row) * int(AtlasSize) + (int(ax) + colIdx)) * 4
            if bpp == 4:
              let s = (row * int(aw) + colIdx) * 4
              vr.atlasPixels[dst + 0] = 255'u8; vr.atlasPixels[dst + 1] = 255'u8
              vr.atlasPixels[dst + 2] = 255'u8
              vr.atlasPixels[dst + 3] = uint8((int(px[s + 0]) + int(px[s + 1]) + int(px[s + 2])) div 3)
            else:
              let v = px[row * int(aw) + colIdx]
              vr.atlasPixels[dst + 0] = 255'u8; vr.atlasPixels[dst + 1] = 255'u8
              vr.atlasPixels[dst + 2] = 255'u8; vr.atlasPixels[dst + 3] = v
        vr.atlasUpload.addDirtyRect(ax, ay, aw, ah, AtlasSize, AtlasSize),
      onClear = proc (ay, ah: int32) {.gcsafe, raises: [].} =
        for i in int(ay * AtlasSize * 4) ..< min(vr.atlasPixels.len, int((ay + ah) * AtlasSize * 4)):
          vr.atlasPixels[i] = 0'u8
        vr.atlasUpload.addDirtyRect(0'i32, ay, AtlasSize, ah, AtlasSize, AtlasSize))
    vr.atlasTex = createVulkanTexture(ctx, pp, pipes, AtlasSize, AtlasSize, vr.atlasPixels, false)
    if vr.atlasTex == nil:
      vr.destroy()
      return nil
  result = vr

proc registerImages*(vr: VulkanRenderer; assets: openArray[ImageAsset]) =
  if vr == nil: return
  for a in assets:
    if a.id.len == 0 or a.dataBase64.len == 0: continue
    let dec = decodeAssetImage(a)
    if dec.width > 0 and dec.height > 0:
      let old = vr.images.getOrDefault(a.id, nil)
      if old != nil:
        discard vr.ctx.vl.devWaitIdle(vr.ctx.dev)
        old.destroy(vr.ctx, vr.pp)
        vr.images.del(a.id)
      let tex = createVulkanTexture(vr.ctx, vr.pp, vr.pipes, dec.width, dec.height, dec.rgba, true)
      if tex != nil: vr.images[a.id] = tex

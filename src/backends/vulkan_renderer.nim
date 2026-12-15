## Vulkan Stage 3: 2D DrawCmd Stream Renderer (Rects, Shadows, Gradients, Paths, Text, Images, Clipping).
## Layer 3 (backends): imports contracts/*, sibling backend modules, std/* ONLY.

import std/[base64, math, tables, unicode]
import contracts/[draw_cmd, geometry, nodes]
import ./[font_stb, image_stb, visual_math, vulkan_abi, vulkan_abi_pipe, vulkan_device, vulkan_pipeline, vulkan_swapchain, vulkan_upload]

type
  VkBatch = object
    textured: bool
    descSet: VkHandle
    firstVert*, vertCount*: uint32
    scissor*: VkRect2D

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
    verts*: seq[float32]
    batches*: seq[VkBatch]
    curScissor*: VkRect2D
    clipStack*: seq[VkRect2D]
    layerAlpha*: float32
    alphaStack*: seq[float32]
    srgbOut*: bool

proc colF4(vr: VulkanRenderer; c: Color): array[4, float32] {.inline.} =
  colorToLinearF4(c, vr.srgbOut)

proc addTri*(vr: VulkanRenderer; x0, y0, u0, v0, x1, y1, u1, v1, x2, y2, u2, v2: float32;
             col: array[4, float32]; textured: bool; descSet: VkHandle) =
  var c = col
  if vr.layerAlpha < 0.999'f32: c[3] *= vr.layerAlpha
  let firstV = uint32(vr.verts.len div 8)
  for v in [(x0, y0, u0, v0), (x1, y1, u1, v1), (x2, y2, u2, v2)]:
    vr.verts.add([v[0], v[1], v[2], v[3], c[0], c[1], c[2], c[3]])
  if vr.batches.len > 0 and vr.batches[^1].textured == textured and
     vr.batches[^1].descSet == descSet and vr.batches[^1].scissor == vr.curScissor:
    vr.batches[^1].vertCount += 3'u32
  else:
    vr.batches.add(VkBatch(textured: textured, descSet: descSet, firstVert: firstV, vertCount: 3'u32, scissor: vr.curScissor))

proc addQuad(vr: VulkanRenderer; x, y, w, h, u0, v0, u1, v1: float32;
             col: array[4, float32]; textured: bool; descSet: VkHandle) =
  vr.addTri(x, y, u0, v0, x + w, y, u1, v0, x + w, y + h, u1, v1, col, textured, descSet)
  vr.addTri(x, y, u0, v0, x + w, y + h, u1, v1, x, y + h, u0, v1, col, textured, descSet)

const
  CornerSegs = 6

proc clampRadii(rc: Rect; r: float32; rad: CornerRadii; hasRad: bool): CornerRadii {.inline.} =
  let mr = min(rc.w, rc.h) * 0.5'f32
  if hasRad:
    CornerRadii(topLeft: clamp(rad.topLeft, 0.0'f32, mr),
                topRight: clamp(rad.topRight, 0.0'f32, mr),
                bottomRight: clamp(rad.bottomRight, 0.0'f32, mr),
                bottomLeft: clamp(rad.bottomLeft, 0.0'f32, mr))
  else:
    let cr = clamp(r, 0.0'f32, mr)
    CornerRadii(topLeft: cr, topRight: cr, bottomRight: cr, bottomLeft: cr)

proc buildRoundedRing(rc: Rect; rad: CornerRadii; pts: var array[32, tuple[x, y: float32]]): int =
  let corners = [
    (rc.x + rc.w - rad.topRight, rc.y + rad.topRight, rad.topRight, -PI.float32 * 0.5'f32),
    (rc.x + rc.w - rad.bottomRight, rc.y + rc.h - rad.bottomRight, rad.bottomRight, 0.0'f32),
    (rc.x + rad.bottomLeft, rc.y + rc.h - rad.bottomLeft, rad.bottomLeft, PI.float32 * 0.5'f32),
    (rc.x + rad.topLeft, rc.y + rad.topLeft, rad.topLeft, PI.float32)
  ]
  var n = 0
  for c in corners:
    for s in 0 .. CornerSegs:
      let a = c[3] + (PI.float32 * 0.5'f32) * (float32(s) / float32(CornerSegs))
      pts[n] = (c[0] + cos(a) * c[2], c[1] + sin(a) * c[2])
      inc n
  n

proc emitVkRect(vr: VulkanRenderer; rc: Rect; fill: Color; brdCol: Color; brdW: float32;
                r = 0.0'f32; rad = CornerRadii(); hasRad = false) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  let cr = clampRadii(rc, r, rad, hasRad)
  let isRound = cr.topLeft > 0.5'f32 or cr.topRight > 0.5'f32 or
                cr.bottomRight > 0.5'f32 or cr.bottomLeft > 0.5'f32
  if fill.a > 0'u8:
    let fc = vr.colF4(fill)
    if not isRound:
      vr.addQuad(rc.x, rc.y, rc.w, rc.h, 0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32, fc, false, 0'u64)
    else:
      var pts: array[32, tuple[x, y: float32]]
      let n = buildRoundedRing(rc, cr, pts)
      let cx = rc.x + rc.w * 0.5'f32; let cy = rc.y + rc.h * 0.5'f32
      for i in 0 ..< n:
        let j = (i + 1) mod n
        vr.addTri(cx, cy, 0'f32, 0'f32, pts[i].x, pts[i].y, 0'f32, 0'f32, pts[j].x, pts[j].y, 0'f32, 0'f32, fc, false, 0'u64)
  if brdW > 0.0'f32 and brdCol.a > 0'u8:
    let bc = vr.colF4(brdCol)
    let bw = min(brdW, min(rc.w, rc.h) * 0.5'f32)
    if not isRound:
      vr.addQuad(rc.x, rc.y, rc.w, bw, 0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32, bc, false, 0'u64)
      vr.addQuad(rc.x, rc.y + rc.h - bw, rc.w, bw, 0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32, bc, false, 0'u64)
      vr.addQuad(rc.x, rc.y + bw, bw, rc.h - bw * 2.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32, bc, false, 0'u64)
      vr.addQuad(rc.x + rc.w - bw, rc.y + bw, bw, rc.h - bw * 2.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32, bc, false, 0'u64)
    else:
      let inRc = Rect(x: rc.x + bw, y: rc.y + bw, w: max(0.0'f32, rc.w - bw * 2.0'f32), h: max(0.0'f32, rc.h - bw * 2.0'f32))
      let inCr = CornerRadii(topLeft: max(0.0'f32, cr.topLeft - bw), topRight: max(0.0'f32, cr.topRight - bw),
                             bottomRight: max(0.0'f32, cr.bottomRight - bw), bottomLeft: max(0.0'f32, cr.bottomLeft - bw))
      var oPts, iPts: array[32, tuple[x, y: float32]]
      let n = buildRoundedRing(rc, cr, oPts)
      discard buildRoundedRing(inRc, inCr, iPts)
      for i in 0 ..< n:
        let j = (i + 1) mod n
        vr.addTri(oPts[i].x, oPts[i].y, 0'f32, 0'f32, oPts[j].x, oPts[j].y, 0'f32, 0'f32, iPts[j].x, iPts[j].y, 0'f32, 0'f32, bc, false, 0'u64)
        vr.addTri(oPts[i].x, oPts[i].y, 0'f32, 0'f32, iPts[j].x, iPts[j].y, 0'f32, 0'f32, iPts[i].x, iPts[i].y, 0'f32, 0'f32, bc, false, 0'u64)

proc emitVkText(vr: VulkanRenderer; x, y, lh: float32; txt: string; fsz: float32;
                fw: int32; color: Color; italic, mono: bool; ls, dpi: float32) =
  if vr.font == nil or txt.len == 0: return
  let (asc, desc) = vr.font.getVerticalMetrics(fsz, fw, mono)
  let baseY = round((y + (lh - (asc - desc)) * 0.5'f32 + asc) * dpi) / dpi
  let col = vr.colF4(color)
  let shaped = vr.font.shapeRun(txt, fsz, fw, mono, italic)
  var penX = x
  if shaped.len > 0:
    for sg in shaped:
      let gPen = penX + sg.xOffset
      let phase = clamp(int32(floor((gPen * dpi - floor(gPen * dpi)) * 4.0'f32)), 0'i32, 3'i32)
      let g = vr.font.ensureShapedGlyph(sg.glyphId, fsz, fw, dpi, italic, mono, phase, int32(sg.faceIdx))
      if g.bmpW > 0'i32 and g.bmpH > 0'i32:
        let gx = floor(gPen * dpi) / dpi + float32(g.offX) / dpi
        let gy = baseY + float32(g.offY) / dpi - sg.yOffset
        let gw = float32(g.bmpW) / dpi; let gh = float32(g.bmpH) / dpi
        if g.isColor and g.colorPixels.len >= int(g.bmpW * g.bmpH * 4):
          let key = "__vk_emoji:" & $sg.faceIdx & ":" & $sg.glyphId & ":" & $g.bmpW & "x" & $g.bmpH
          if key notin vr.images:
            let tex = createVulkanTexture(vr.ctx, vr.pp, vr.pipes, g.bmpW, g.bmpH, g.colorPixels, true)
            if tex != nil: vr.images[key] = tex
          if key in vr.images:
            vr.addQuad(gx, gy, gw, gh, 0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32, [1.0'f32, 1.0'f32, 1.0'f32, col[3]], true, vr.images[key].descSet)
        elif vr.atlasTex != nil:
          vr.addQuad(gx, gy, gw, gh, g.u0, g.v0, g.u1, g.v1, col, true, vr.atlasTex.descSet)
      penX += sg.xAdvance + ls
    return
  for r in runes(txt):
    let cp = int32(r)
    let phase = clamp(int32(floor((penX * dpi - floor(penX * dpi)) * 4.0'f32)), 0'i32, 3'i32)
    let g = vr.font.ensureGlyph(cp, fsz, fw, dpi, italic, mono, phase)
    if g.bmpW > 0'i32 and g.bmpH > 0'i32 and vr.atlasTex != nil:
      let gx = floor(penX * dpi) / dpi + float32(g.offX) / dpi
      let gy = baseY + float32(g.offY) / dpi
      vr.addQuad(gx, gy, float32(g.bmpW) / dpi, float32(g.bmpH) / dpi, g.u0, g.v0, g.u1, g.v1, col, true, vr.atlasTex.descSet)
    penX += g.advanceLogical + ls

proc destroy*(vr: VulkanRenderer) =
  if vr == nil or vr.ctx == nil or vr.pp == nil: return
  discard vr.ctx.vl.devWaitIdle(vr.ctx.dev)
  for _, t in vr.images.pairs: t.destroy(vr.ctx, vr.pp)
  vr.images.clear()
  if vr.atlasTex != nil: vr.atlasTex.destroy(vr.ctx, vr.pp); vr.atlasTex = nil
  vr.atlasUpload.destroyUpload(vr.ctx)
  for i in 0 ..< MaxFramesInFlight:
    vr.ctx.destroyVulkanBuffer(vr.vbo[i], vr.vboMem[i])
    vr.vbo[i] = 0'u64; vr.vboMem[i] = 0'u64; vr.vboCapBytes[i] = 0'u64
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
    try:
      let dec = decodeImageBytes(decode(a.dataBase64))
      if dec.width > 0 and dec.height > 0:
        let old = vr.images.getOrDefault(a.id, nil)
        if old != nil:
          discard vr.ctx.vl.devWaitIdle(vr.ctx.dev)
          old.destroy(vr.ctx, vr.pp)
          vr.images.del(a.id)
        let tex = createVulkanTexture(vr.ctx, vr.pp, vr.pipes, dec.width, dec.height, dec.rgba, true)
        if tex != nil: vr.images[a.id] = tex
    except CatchableError: discard

proc renderFrame*(vr: VulkanRenderer; sw: VulkanSwapchain; logicalW, logicalH, drawableW, drawableH: int32;
                  clearColor: Color; cmds: openArray[DrawCmd];
                  preDrawCb: proc (vr: VulkanRenderer) {.closure.} = nil): bool =
  if vr == nil or sw == nil or logicalW <= 0'i32 or logicalH <= 0'i32: return false
  if sw.outOfDate:
    if not sw.recreate(drawableW, drawableH): return false
  if vr.pipes.renderPass != sw.renderPass:
    if not sw.waitAllFrames(): return false
    if not vr.pipes.retargetRenderPass(vr.ctx, vr.pp, sw.renderPass): return false
  vr.srgbOut = sw.format == VkFormatB8G8R8A8Srgb
  let dpi = float32(drawableW) / float32(logicalW)
  let fullSc = VkRect2D(offset: VkOffset2D(), extent: VkExtent2D(width: uint32(drawableW), height: uint32(drawableH)))
  vr.curScissor = fullSc; vr.clipStack.setLen(0)
  vr.layerAlpha = 1.0'f32; vr.alphaStack.setLen(0)
  vr.verts.setLen(0); vr.batches.setLen(0)
  for cmd in cmds:
    case cmd.kind
    of cmdRect: vr.emitVkRect(cmd.rect, cmd.fillColor, cmd.borderColor, cmd.borderWidth, cmd.radius, cmd.radii, cmd.hasRadii)
    of cmdShadow:
      let sr = Rect(x: cmd.shadowRect.x + cmd.offsetX, y: cmd.shadowRect.y + cmd.offsetY, w: cmd.shadowRect.w, h: cmd.shadowRect.h)
      vr.emitVkRect(sr, cmd.shadowColor, Color(), 0.0'f32, 0.0'f32, cmd.shadowRadii, true)
    of cmdGradient:
      let gc = if cmd.gradient.stops.len > 0: cmd.gradient.stops[0].color else: Color()
      vr.emitVkRect(cmd.gradRect, gc, Color(), 0.0'f32, 0.0'f32, cmd.gradRadii, true)
    of cmdText: vr.emitVkText(cmd.x, cmd.y, cmd.lineHeight, cmd.text, cmd.fontSize, cmd.fontWeight, cmd.color, cmd.italic, cmd.monospace, cmd.letterSpacing, dpi)
    of cmdPath:
      if cmd.closed and cmd.pathFillColor.a > 0'u8:
        let tris = triangulatePolygon(cmd.points)
        var i = 0; let fc = vr.colF4(cmd.pathFillColor)
        while i + 5 < tris.len:
          vr.addTri(tris[i], tris[i+1], 0'f32, 0'f32, tris[i+2], tris[i+3], 0'f32, 0'f32, tris[i+4], tris[i+5], 0'f32, 0'f32, fc, false, 0'u64)
          i += 6
      if cmd.strokeWidth > 0.0'f32 and cmd.strokeColor.a > 0'u8:
        let tris = buildStrokeQuads(cmd.points, cmd.closed, cmd.strokeWidth, int32(ord(cmd.strokeCap)), int32(ord(cmd.strokeJoin)), cmd.dashArray)
        var i = 0; let sc = vr.colF4(cmd.strokeColor)
        while i + 5 < tris.len:
          vr.addTri(tris[i], tris[i+1], 0'f32, 0'f32, tris[i+2], tris[i+3], 0'f32, 0'f32, tris[i+4], tris[i+5], 0'f32, 0'f32, sc, false, 0'u64)
          i += 6
    of cmdImage:
      if cmd.imageId in vr.images:
        vr.addQuad(cmd.imageRect.x, cmd.imageRect.y, cmd.imageRect.w, cmd.imageRect.h, 0'f32, 0'f32, 1'f32, 1'f32, vr.colF4(cmd.tint), true, vr.images[cmd.imageId].descSet)
    of cmdClipPush:
      vr.clipStack.add(vr.curScissor)
      let nx0 = max(vr.curScissor.offset.x, int32(floor(cmd.clipRect.x * dpi)))
      let ny0 = max(vr.curScissor.offset.y, int32(floor(cmd.clipRect.y * dpi)))
      let nx1 = min(vr.curScissor.offset.x + int32(vr.curScissor.extent.width), int32(ceil((cmd.clipRect.x + cmd.clipRect.w) * dpi)))
      let ny1 = min(vr.curScissor.offset.y + int32(vr.curScissor.extent.height), int32(ceil((cmd.clipRect.y + cmd.clipRect.h) * dpi)))
      vr.curScissor = VkRect2D(offset: VkOffset2D(x: nx0, y: ny0),
        extent: VkExtent2D(width: uint32(max(0'i32, nx1 - nx0)), height: uint32(max(0'i32, ny1 - ny0))))
    of cmdClipPop:
      if vr.clipStack.len > 0:
        vr.curScissor = vr.clipStack.pop()
    of cmdLayerPush:
      vr.alphaStack.add(vr.layerAlpha)
      vr.layerAlpha *= clamp(cmd.layerOpacity, 0.0'f32, 1.0'f32)
    of cmdLayerPop:
      if vr.alphaStack.len > 0:
        vr.layerAlpha = vr.alphaStack.pop()
  if preDrawCb != nil: preDrawCb(vr)

  let hasAtlasUpload = vr.atlasTex != nil and vr.atlasUpload.dirtyRects.len > 0
  if hasAtlasUpload:
    if not sw.waitAllFrames(): return false
    if not stage(vr.ctx, vr.atlasUpload, vr.atlasPixels, AtlasSize, AtlasSize): return false
    if not submit(vr.ctx, vr.pp, vr.atlasTex, vr.atlasUpload): return false
    vr.atlasUpload.clearDirty()
  if not sw.waitFrame(): return false

  let slot = sw.curFrame
  let needBytes = uint64(max(1, vr.verts.len) * 4)
  if vr.vbo[slot] == 0'u64 or needBytes > vr.vboCapBytes[slot]:
    vr.ctx.destroyVulkanBuffer(vr.vbo[slot], vr.vboMem[slot])
    vr.vbo[slot] = 0'u64; vr.vboMem[slot] = 0'u64; vr.vboCapBytes[slot] = 0'u64
    let allocCap = max(65536'u64, needBytes * 2'u64)
    if vr.ctx.createBuffer(allocCap, VkBufferUsageVertexBit, VkMemoryPropertyHostVisibleBit or VkMemoryPropertyHostCoherentBit, vr.vbo[slot], vr.vboMem[slot]):
      vr.vboCapBytes[slot] = allocCap
  if vr.verts.len > 0 and vr.vboMem[slot] != 0'u64:
    if not vr.ctx.uploadBufferData(vr.vboMem[slot], uint64(vr.verts.len * 4), addr vr.verts[0]):
      return false

  var imgIdx: uint32 = 0'u32; var cmd: VkPtr = nil
  var began = sw.beginFrame(clearColor, imgIdx, cmd)
  if not began and sw.outOfDate:
    if not sw.recreate(drawableW, drawableH): return false
    if vr.pipes.renderPass != sw.renderPass:
      if not vr.pipes.retargetRenderPass(vr.ctx, vr.pp, sw.renderPass): return false
    began = sw.beginFrame(clearColor, imgIdx, cmd)
  if not began: return false
  var vp = VkViewport(x: 0'f32, y: 0'f32, width: float32(drawableW), height: float32(drawableH), minDepth: 0'f32, maxDepth: 1'f32)
  var sc = VkRect2D(offset: VkOffset2D(), extent: VkExtent2D(width: uint32(drawableW), height: uint32(drawableH)))
  vr.pp.cmdSetViewport(cmd, 0'u32, 1'u32, addr vp)
  vr.pp.cmdSetScissor(cmd, 0'u32, 1'u32, addr sc)
  if vr.verts.len > 0 and vr.vbo[slot] != 0'u64:
    var pc = [float32(logicalW), float32(logicalH)]
    vr.pp.cmdPushConstants(cmd, vr.pipes.pipeLayout, VkShaderStageVertexBit, 0'u32, 8'u32, addr pc[0])
    var vb = vr.vbo[slot]; var off = 0'u64
    vr.pp.cmdBindVertBufs(cmd, 0'u32, 1'u32, addr vb, addr off)
    for b in vr.batches:
      var bSc = b.scissor
      vr.pp.cmdSetScissor(cmd, 0'u32, 1'u32, addr bSc)
      if b.textured and b.descSet != 0'u64:
        vr.pp.cmdBindPipe(cmd, VkPipelineBindPointGraphics, vr.pipes.texPipe)
        var ds = b.descSet
        vr.pp.cmdBindDescSets(cmd, VkPipelineBindPointGraphics, vr.pipes.pipeLayout, 0'u32, 1'u32, addr ds, 0'u32, nil)
      else:
        vr.pp.cmdBindPipe(cmd, VkPipelineBindPointGraphics, vr.pipes.solidPipe)
      vr.pp.cmdDraw(cmd, b.vertCount, 1'u32, b.firstVert, 0'u32)
  result = sw.endAndPresent(imgIdx, cmd)

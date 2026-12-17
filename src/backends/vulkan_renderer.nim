## Vulkan Stage 3: 2D DrawCmd Stream Renderer (Rects, Shadows, Gradients, Paths, Text, Images, Clipping).
## Layer 3 (backends): imports contracts/*, sibling backend modules, std/* ONLY.

import std/[math, tables, unicode]
import contracts/[draw_cmd, geometry]
import ./[font_stb, visual_math, vulkan_abi, vulkan_abi_pipe, vulkan_device,
          vulkan_pipeline, vulkan_renderer_init, vulkan_renderer_types, vulkan_swapchain,
          vulkan_upload, vulkan_shapes, vulkan_draw2d]
export vulkan_renderer_types, vulkan_renderer_init

proc colF4(vr: VulkanRenderer; c: Color): array[4, float32] {.inline.} =
  vkColorF4(c, vr.srgbOut)

proc intersectRect(a, b: Rect): Rect =
  let x0 = max(a.x, b.x)
  let y0 = max(a.y, b.y)
  let x1 = min(a.x + a.w, b.x + b.w)
  let y1 = min(a.y + a.h, b.y + b.h)
  Rect(x: x0, y: y0, w: max(0.0'f32, x1 - x0), h: max(0.0'f32, y1 - y0))

proc rectToScissor(vr: VulkanRenderer; rc: Rect): VkRect2D =
  let x0 = clamp(int32(floor(rc.x * vr.dpiX)), 0'i32, vr.drawableW)
  let y0 = clamp(int32(floor(rc.y * vr.dpiY)), 0'i32, vr.drawableH)
  let x1 = clamp(int32(ceil((rc.x + rc.w) * vr.dpiX)), 0'i32, vr.drawableW)
  let y1 = clamp(int32(ceil((rc.y + rc.h) * vr.dpiY)), 0'i32, vr.drawableH)
  result = VkRect2D(offset: VkOffset2D(x: x0, y: y0),
    extent: VkExtent2D(width: uint32(max(0'i32, x1 - x0)), height: uint32(max(0'i32, y1 - y0))))

proc resetClip(vr: VulkanRenderer) =
  vr.clipStack.setLen(0)
  vr.curClip = VkClipState(rect: Rect(x: 0.0'f32, y: 0.0'f32,
    w: vr.logicalW, h: vr.logicalH))
  vr.curScissor = VkRect2D(offset: VkOffset2D(),
    extent: VkExtent2D(width: uint32(max(0'i32, vr.drawableW)),
                       height: uint32(max(0'i32, vr.drawableH))))

proc pushClip(vr: VulkanRenderer; clipRect: Rect; hasClipRadii: bool;
              clipRadii: CornerRadii) =
  let eff = intersectRect(vr.curClip.rect, clipRect)
  var st = VkClipState(rect: eff)
  if hasClipRadii and isRounded(clipRadii):
    st.poly = roundedLoop(eff, clipRadii, 0.0'f32, CornerSegs)
  vr.clipStack.add(vr.curClip)
  vr.curClip = st
  vr.curScissor = vr.rectToScissor(eff)

proc popClip(vr: VulkanRenderer) =
  if vr.clipStack.len == 0: return
  vr.curClip = vr.clipStack.pop()
  vr.curScissor = vr.rectToScissor(vr.curClip.rect)

proc appendTri(vr: VulkanRenderer; tri: VkTri; textured: bool; descSet: VkHandle) =
  let firstV = uint32(vr.verts.len div 9)
  for v in tri:
    var a = v.col[3]
    if vr.layerAlpha < 0.999'f32: a *= vr.layerAlpha
    vr.verts.add([v.x, v.y, v.u, v.v, v.col[0], v.col[1], v.col[2], a, v.z])
  if vr.batches.len > 0 and vr.batches[^1].textured == textured and
     vr.batches[^1].descSet == descSet and vr.batches[^1].scissor == vr.curScissor and
     vr.batches[^1].blend == vr.curBlend and vr.batches[^1].depth == vr.in3d:
    vr.batches[^1].vertCount += 3'u32
  else:
    vr.batches.add(VkBatch(textured: textured, descSet: descSet, firstVert: firstV,
      vertCount: 3'u32, scissor: vr.curScissor, blend: vr.curBlend, depth: vr.in3d))

proc addVkTri*(vr: VulkanRenderer; tri: VkTri; textured: bool; descSet: VkHandle) =
  if vr == nil: return
  if vr.curClip.poly.len >= 3:
    let clipped = clipTriangle(tri, vr.curClip.poly)
    for t in clipped: vr.appendTri(t, textured, descSet)
  else:
    vr.appendTri(tri, textured, descSet)

proc addTri*(vr: VulkanRenderer; x0, y0, u0, v0, x1, y1, u1, v1, x2, y2, u2, v2: float32;
             col: array[4, float32]; textured: bool; descSet: VkHandle;
             z = 0.0'f32) =
  let tri: VkTri = [
    VkVertex(x: x0, y: y0, u: u0, v: v0, col: col, z: z),
    VkVertex(x: x1, y: y1, u: u1, v: v1, col: col, z: z),
    VkVertex(x: x2, y: y2, u: u2, v: v2, col: col, z: z)]
  vr.addVkTri(tri, textured, descSet)

proc addQuad(vr: VulkanRenderer; x, y, w, h, u0, v0, u1, v1: float32;
             col: array[4, float32]; textured: bool; descSet: VkHandle) =
  vr.addTri(x, y, u0, v0, x + w, y, u1, v0, x + w, y + h, u1, v1, col, textured, descSet)
  vr.addTri(x, y, u0, v0, x + w, y + h, u1, v1, x, y + h, u0, v1, col, textured, descSet)

proc emitGeom(vr: VulkanRenderer; textured: bool; descSet: VkHandle) =
  for t in vr.geomTris:
    vr.addVkTri(t, textured, descSet)

proc ensureColorGlyphTexture(vr: VulkanRenderer; key: string; g: GlyphEntry) =
  if key notin vr.images:
    let tex = createVulkanTexture(vr.ctx, vr.pp, vr.pipes, g.bmpW, g.bmpH, g.colorPixels, true)
    if tex != nil: vr.images[key] = tex

proc emitColorGlyphQuad(vr: VulkanRenderer; gx, gy, gw, gh: float32;
                        g: GlyphEntry; key: string; alpha: float32) =
  if g.colorPixels.len < int(g.bmpW * g.bmpH * 4): return
  vr.ensureColorGlyphTexture(key, g)
  if key in vr.images:
    vr.addQuad(gx, gy, gw, gh, 0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32,
               [1.0'f32, 1.0'f32, 1.0'f32, alpha], true, vr.images[key].descSet)

proc emitVkText(vr: VulkanRenderer; x, y, lh: float32; txt: string; fsz: float32;
                fw: int32; color: Color; italic, mono: bool; ls, dpi: float32) =
  if vr.font == nil or txt.len == 0: return
  let (asc, desc) = vr.font.getVerticalMetrics(fsz, fw, mono)
  let baseY = round((y + (lh - (asc - desc)) * 0.5'f32 + asc) * dpi) / dpi
  let col = vr.colF4(color)
  let shaped = vr.font.shapeRunCached(txt, fsz, fw, mono, italic)
  var penX = x
  if shaped != nil and shaped[].len > 0:
    for sg in shaped[]:
      let gPen = penX + sg.xOffset
      let phase = clamp(int32(floor((gPen * dpi - floor(gPen * dpi)) * 4.0'f32)), 0'i32, 3'i32)
      let g = vr.font.ensureShapedGlyph(sg.glyphId, fsz, fw, dpi, italic, mono, phase, int32(sg.faceIdx))
      if g.bmpW > 0'i32 and g.bmpH > 0'i32:
        let gx = floor(gPen * dpi) / dpi + float32(g.offX) / dpi
        let gy = baseY + float32(g.offY) / dpi - sg.yOffset
        let gw = float32(g.bmpW) / dpi
        let gh = float32(g.bmpH) / dpi
        if g.isColor:
          let key = "__vk_emoji:" & $sg.faceIdx & ":" & $sg.glyphId & ":" & $g.bmpW & "x" & $g.bmpH
          vr.emitColorGlyphQuad(gx, gy, gw, gh, g, key, col[3])
        elif vr.atlasTex != nil:
          vr.addQuad(gx, gy, gw, gh, g.u0, g.v0, g.u1, g.v1, col, true, vr.atlasTex.descSet)
      penX += sg.xAdvance + ls
    return
  for r in runes(txt):
    let cp = int32(r)
    let phase = clamp(int32(floor((penX * dpi - floor(penX * dpi)) * 4.0'f32)), 0'i32, 3'i32)
    let g = vr.font.ensureGlyph(cp, fsz, fw, dpi, italic, mono, phase)
    if g.bmpW > 0'i32 and g.bmpH > 0'i32:
      let gx = floor(penX * dpi) / dpi + float32(g.offX) / dpi
      let gy = baseY + float32(g.offY) / dpi
      let gw = float32(g.bmpW) / dpi
      let gh = float32(g.bmpH) / dpi
      if g.isColor:
        ## BE-14: non-shaped fallback must upload/sample color glyph pixels.
        let key = "__vk_emoji_cp:" & $cp & ":" & $g.bmpW & "x" & $g.bmpH
        vr.emitColorGlyphQuad(gx, gy, gw, gh, g, key, col[3])
      elif vr.atlasTex != nil:
        vr.addQuad(gx, gy, gw, gh, g.u0, g.v0, g.u1, g.v1, col, true, vr.atlasTex.descSet)
    penX += g.advanceLogical + ls

proc emitVkPath(vr: VulkanRenderer; points: openArray[float32]; closed: bool;
                fillColor, strokeColor: Color; strokeWidth: float32;
                capKind, joinKind: int32; dashArray: openArray[float32]) =
  ## GPU paths mirror the GL path: nonzero fill for closed polygons (frEvenOdd
  ## is a documented GL/Vulkan subset vs software), caps/joins/dashes supported.
  if points.len < 4: return
  if closed and fillColor.a > 0'u8:
    let tris = triangulatePolygon(points)
    let fc = vr.colF4(fillColor)
    var i = 0
    while i + 5 < tris.len:
      vr.addTri(tris[i], tris[i + 1], 0.0'f32, 0.0'f32, tris[i + 2], tris[i + 3], 0.0'f32, 0.0'f32,
                tris[i + 4], tris[i + 5], 0.0'f32, 0.0'f32, fc, false, 0'u64)
      i += 6
  if strokeWidth > 0.0'f32 and strokeColor.a > 0'u8:
    buildStrokeQuadsInto(vr.geomStroke, points, closed, strokeWidth, capKind, joinKind, dashArray)
    let sc = vr.colF4(strokeColor)
    var i = 0
    while i + 5 < vr.geomStroke.len:
      vr.addTri(vr.geomStroke[i], vr.geomStroke[i + 1], 0.0'f32, 0.0'f32,
                vr.geomStroke[i + 2], vr.geomStroke[i + 3], 0.0'f32, 0.0'f32,
                vr.geomStroke[i + 4], vr.geomStroke[i + 5], 0.0'f32, 0.0'f32,
                sc, false, 0'u64)
      i += 6

proc clampBlend(b: int32): int32 {.inline.} =
  clamp(b, 0'i32, 2'i32)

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
  vr.dpiX = dpi
  vr.dpiY = float32(drawableH) / float32(logicalH)
  vr.logicalW = float32(logicalW)
  vr.logicalH = float32(logicalH)
  vr.drawableW = max(1'i32, drawableW)
  vr.drawableH = max(1'i32, drawableH)
  vr.layerAlpha = 1.0'f32; vr.alphaStack.setLen(0)
  vr.verts.setLen(0); vr.batches.setLen(0)
  vr.curBlend = 0
  vr.in3d = false
  vr.resetClip()
  for cmd in cmds:
    vr.curBlend = 0
    case cmd.kind
    of cmdRect:
      vr.curBlend = clampBlend(cmd.blend)
      let rad = if cmd.hasRadii: cmd.radii
                else: CornerRadii(topLeft: cmd.radius, topRight: cmd.radius,
                                  bottomRight: cmd.radius, bottomLeft: cmd.radius)
      let ew = if cmd.hasEdgeBorders: cmd.edgeWidths
               else: EdgeInsets(top: cmd.borderWidth, right: cmd.borderWidth,
                                bottom: cmd.borderWidth, left: cmd.borderWidth)
      let ec = if cmd.hasEdgeBorders: cmd.edgeColors
               else: EdgeColors(top: cmd.borderColor, right: cmd.borderColor,
                                bottom: cmd.borderColor, left: cmd.borderColor)
      vr.geomTris.setLen(0)
      emitRoundedRect(vr.geomTris, cmd.rect, rad, ew, ec, cmd.fillColor, vr.srgbOut)
      vr.emitGeom(false, 0'u64)
    of cmdShadow:
      vr.geomTris.setLen(0)
      emitShadow(vr.geomTris, cmd.shadowRect, cmd.shadowRadii, cmd.offsetX, cmd.offsetY,
                 cmd.blurRadius, cmd.spreadRadius, cmd.shadowColor, cmd.inset, vr.srgbOut)
      vr.emitGeom(false, 0'u64)
    of cmdGradient:
      vr.geomTris.setLen(0)
      emitGradient(vr.geomTris, cmd.gradRect, cmd.gradRadii, cmd.gradient,
                   cmd.gradEdgeWidths, cmd.gradEdgeColors, vr.srgbOut)
      vr.emitGeom(false, 0'u64)
    of cmdText:
      vr.emitVkText(cmd.x, cmd.y, cmd.lineHeight, cmd.text, cmd.fontSize, cmd.fontWeight,
                    cmd.color, cmd.italic, cmd.monospace, cmd.letterSpacing, dpi)
    of cmdPath:
      vr.curBlend = clampBlend(cmd.blend)
      vr.emitVkPath(cmd.points, cmd.closed, cmd.pathFillColor, cmd.strokeColor,
                    cmd.strokeWidth, int32(ord(cmd.strokeCap)), int32(ord(cmd.strokeJoin)),
                    cmd.dashArray)
    of cmdImage:
      vr.curBlend = clampBlend(cmd.blend)
      if cmd.imageId in vr.images:
        vr.geomTris.setLen(0)
        emitImageGeom(vr.geomTris, cmd.imageRect, cmd.imageRadii, cmd.srcRect,
                      cmd.hasSrcRect, cmd.tint, vr.srgbOut)
        vr.emitGeom(true, vr.images[cmd.imageId].descSet)
    of cmdClipPush: vr.pushClip(cmd.clipRect, cmd.hasClipRadii, cmd.clipRadii)
    of cmdClipPop: vr.popClip()
    of cmdLayerPush:
      vr.alphaStack.add(vr.layerAlpha)
      vr.layerAlpha *= clamp(cmd.layerOpacity, 0.0'f32, 1.0'f32)
    of cmdLayerPop:
      if vr.alphaStack.len > 0:
        vr.layerAlpha = vr.alphaStack.pop()
  vr.curBlend = 0
  vr.resetClip()
  vr.in3d = true ## 3D stream: depth-tested pipeline (2D keeps painter order)
  if preDrawCb != nil: preDrawCb(vr)
  vr.in3d = false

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
    if vr.vboMapped[slot] != nil and vr.vboMem[slot] != 0'u64:
      vr.ctx.vl.unmapMem(vr.ctx.dev, vr.vboMem[slot])
      vr.vboMapped[slot] = nil
    vr.ctx.destroyVulkanBuffer(vr.vbo[slot], vr.vboMem[slot])
    vr.vbo[slot] = 0'u64; vr.vboMem[slot] = 0'u64; vr.vboCapBytes[slot] = 0'u64
    let allocCap = max(65536'u64, needBytes * 2'u64)
    if vr.ctx.createBuffer(allocCap, VkBufferUsageVertexBit,
        VkMemoryPropertyHostVisibleBit or VkMemoryPropertyHostCoherentBit,
        vr.vbo[slot], vr.vboMem[slot]):
      vr.vboCapBytes[slot] = allocCap
      if vr.ctx.vl.mapMem(vr.ctx.dev, vr.vboMem[slot], 0'u64, allocCap, 0'u32,
                          addr vr.vboMapped[slot]) != VkSuccess:
        vr.vboMapped[slot] = nil
  if vr.verts.len > 0 and vr.vboMem[slot] != 0'u64:
    let bytes = uint64(vr.verts.len * 4)
    if vr.vboMapped[slot] != nil:
      copyMem(vr.vboMapped[slot], addr vr.verts[0], int(bytes))
    elif not vr.ctx.uploadBufferData(vr.vboMem[slot], bytes, addr vr.verts[0]):
      return false

  var imgIdx: uint32 = 0'u32
  var cmd: VkPtr = nil
  var began = sw.beginFrame(clearColor, imgIdx, cmd)
  if not began and sw.outOfDate:
    if not sw.recreate(drawableW, drawableH): return false
    if vr.pipes.renderPass != sw.renderPass:
      if not vr.pipes.retargetRenderPass(vr.ctx, vr.pp, sw.renderPass): return false
    began = sw.beginFrame(clearColor, imgIdx, cmd)
  if not began: return false
  var vp = VkViewport(x: 0.0'f32, y: 0.0'f32, width: float32(drawableW), height: float32(drawableH),
                      minDepth: 0.0'f32, maxDepth: 1.0'f32)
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
      let useTex = b.textured and b.descSet != 0'u64
      let pipe = vr.pipes.pipelineFor(useTex, b.blend, b.depth)
      if pipe == 0'u64: continue
      vr.pp.cmdBindPipe(cmd, VkPipelineBindPointGraphics, pipe)
      if useTex:
        var ds = b.descSet
        vr.pp.cmdBindDescSets(cmd, VkPipelineBindPointGraphics, vr.pipes.pipeLayout, 0'u32, 1'u32, addr ds, 0'u32, nil)
      vr.pp.cmdDraw(cmd, b.vertCount, 1'u32, b.firstVert, 0'u32)
  result = sw.endAndPresent(imgIdx, cmd)

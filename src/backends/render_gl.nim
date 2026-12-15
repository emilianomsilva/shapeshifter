## OpenGL 3.3 Core batched renderer for Phase 7 rich visuals, media, and glyphs.
## Layer 3 (backends): imports contracts/* and sibling backend modules ONLY.

import std/[math, os, strutils, tables, unicode]
import contracts/[draw_cmd, geometry, nodes, style]
import ./[font_stb, gl_loader, gl_shaders, render_gl_images, render_gl_layer, render_gl_types, visual_math]
export render_gl_types.GlRenderer, render_gl_types.intersectRect

proc setupVao(gl: GlProcs; vao, vbo: var GlUint; totalFloats: int; comps: openArray[int]) =
  gl.genVertexArrays(1, addr vao); gl.genBuffers(1, addr vbo)
  gl.bindVertexArray(vao); gl.bindBuffer(GlArrayBuffer, vbo)
  let strideBytes = GlSizei(totalFloats * sizeof(float32))
  var off = 0
  for idx, c in comps:
    gl.enableVertexAttribArray(GlUint(idx))
    # OpenGL vertexAttribPointer encodes VBO byte offset as void* pointer.
    gl.vertexAttribPointer(GlUint(idx), GlInt(c), GlFloatType, GlFalse, strideBytes, cast[pointer](off * sizeof(float32)))
    off += c

proc registerImages*(r: GlRenderer; assets: openArray[ImageAsset]) =
  ## Startup path: replaces the whole texture set with the baked assets.
  replaceAllImages(r.gl, r.images, assets, r.linearOn)

proc registerImageRgba*(r: GlRenderer; id: string; w, h: int32; rgba: openArray[uint8]) =
  ## Incremental upload (icons, thumbnails, frames): creates the texture or
  ## updates it in place when the size is unchanged. Invalid input ignored.
  uploadRgbaImage(r.gl, r.images, id, w, h, rgba, r.linearOn)

proc removeImage*(r: GlRenderer; id: string) =
  ## Deletes one registered texture (e.g. an evicted thumbnail).
  deleteGlImage(r.gl, r.images, id)

proc hasImage*(r: GlRenderer; id: string): bool =
  id in r.images

include ./render_gl_init_inc

proc pushRect(r: GlRenderer; rect: Rect; radii: CornerRadii; edges: EdgeInsets; fillColor: Color; ec: EdgeColors) =
  if rect.w <= 0.0'f32 or rect.h <= 0.0'f32: return
  r.flushBuf(r.shadowProg, r.shadowVao, r.shadowVbo, r.uShadowVp, r.shadowVerts, ShadowFloats)
  r.flushBuf(r.pathProg, r.pathVao, r.pathVbo, r.uPathVp, r.pathVerts, PathFloats); r.flushText()
  let (sx, sy, sw, sh) = r.snappedEdges(rect)
  if sw <= 0.0'f32 or sh <= 0.0'f32: return
  let hw = sw * 0.5'f32; let hh = sh * 0.5'f32; const p = 1.0'f32
  let x0 = sx - p; let y0 = sy - p; let x1 = sx + sw + p; let y1 = sy + sh + p
  let lx0 = -hw - p; let lx1 = hw + p; let ly0 = -hh - p; let ly1 = hh + p
  let fc = colorF4(fillColor); let et = colorF4(ec.top); let er = colorF4(ec.right)
  let eb = colorF4(ec.bottom); let el = colorF4(ec.left)
  for xy in [(x0, y0, lx0, ly0), (x1, y0, lx1, ly0), (x1, y1, lx1, ly1),
             (x0, y0, lx0, ly0), (x1, y1, lx1, ly1), (x0, y1, lx0, ly1)]:
    r.rectVerts.add([xy[0], xy[1], xy[2], xy[3], hw, hh, radii.topLeft, radii.topRight, radii.bottomRight, radii.bottomLeft,
      edges.top, edges.right, edges.bottom, edges.left, fc[0], fc[1], fc[2], fc[3], et[0], et[1], et[2], et[3],
      er[0], er[1], er[2], er[3], eb[0], eb[1], eb[2], eb[3], el[0], el[1], el[2], el[3]])

proc emitShadow(r: GlRenderer; rc: Rect; rad: CornerRadii; offX, offY, blur, spread: float32;
                col: Color; inset = false) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  r.flushBuf(r.rectProg, r.rectVao, r.rectVbo, r.uRectVp, r.rectVerts, RectFloats)
  r.flushBuf(r.pathProg, r.pathVao, r.pathVbo, r.uPathVp, r.pathVerts, PathFloats); r.flushText()
  let hw = max(1.0'f32, rc.w + spread * 2.0'f32) * 0.5'f32
  let hh = max(1.0'f32, rc.h + spread * 2.0'f32) * 0.5'f32
  let pad = ceil(max(1.5'f32, blur * 1.6'f32))
  let cx = rc.x + rc.w * 0.5'f32 + offX; let cy = rc.y + rc.h * 0.5'f32 + offY
  let lx0 = -hw - pad; let lx1 = hw + pad; let ly0 = -hh - pad; let ly1 = hh + pad
  let sc = colorF4(col)
  let insetF = if inset: 1.0'f32 else: 0.0'f32
  for xy in [(cx + lx0, cy + ly0, lx0, ly0), (cx + lx1, cy + ly0, lx1, ly0), (cx + lx1, cy + ly1, lx1, ly1),
             (cx + lx0, cy + ly0, lx0, ly0), (cx + lx1, cy + ly1, lx1, ly1), (cx + lx0, cy + ly1, lx0, ly1)]:
    r.shadowVerts.add([xy[0], xy[1], xy[2], xy[3], hw, hh,
      rad.topLeft, rad.topRight, rad.bottomRight, rad.bottomLeft,
      blur, insetF, offX, offY, sc[0], sc[1], sc[2], sc[3]])

proc emitGradient(r: GlRenderer; rc: Rect; rad: CornerRadii; g: GradientSpec; ew: EdgeInsets; ec: EdgeColors) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  r.flushAll()
  let (sx, sy, sw, sh) = r.snappedEdges(rc)
  let hw = sw * 0.5'f32; let hh = sh * 0.5'f32; const p = 1.0'f32
  var offs: array[8, float32]; var cols: array[32, float32]
  let cnt = min(8, g.stops.len)
  for i in 0 ..< cnt:
    offs[i] = g.stops[i].offset
    let cf = colorF4(g.stops[i].color)
    cols[i * 4 + 0] = cf[0]; cols[i * 4 + 1] = cf[1]; cols[i * 4 + 2] = cf[2]; cols[i * 4 + 3] = cf[3]
  let x0 = sx - p; let y0 = sy - p; let x1 = sx + sw + p; let y1 = sy + sh + p
  let lx0 = -hw - p; let lx1 = hw + p; let ly0 = -hh - p; let ly1 = hh + p
  var verts = [x0, y0, lx0, ly0, x1, y0, lx1, ly0, x1, y1, lx1, ly1,
               x0, y0, lx0, ly0, x1, y1, lx1, ly1, x0, y1, lx0, ly1]
  r.gl.useProgram(r.gradProg); r.gl.uniform2f(r.uGradVp, r.logicalW, r.logicalH)
  r.setClipUniforms(r.gradProg)
  r.gl.uniform2f(r.uGradHalf, hw, hh); r.gl.uniform4f(r.uGradRadii, rad.topLeft, rad.topRight, rad.bottomRight, rad.bottomLeft)
  r.gl.uniform1i(r.uGradKind, if g.kind == gkLinear: 1 else: 2)
  r.gl.uniform1f(r.uGradAngle, g.angleDeg * PI / 180.0'f32); r.gl.uniform2f(r.uGradCenter, g.cx, g.cy)
  r.gl.uniform1i(r.uGradCount, GlInt(cnt)); r.gl.uniform1fv(r.uGradOffsets, 8, addr offs[0])
  r.gl.uniform4fv(r.uGradColors, 8, addr cols[0])
  r.gl.bindVertexArray(r.gradVao); r.gl.bindBuffer(GlArrayBuffer, r.gradVbo)
  r.uploadVerts(GlArrayBuffer, addr verts[0], verts.len * sizeof(float32))
  r.gl.drawArrays(GlTriangles, 0, 6)
  if ew.top > 0.0'f32 or ew.right > 0.0'f32 or ew.bottom > 0.0'f32 or ew.left > 0.0'f32:
    r.pushRect(rc, rad, ew, Color(), ec)

proc emitImageTex(r: GlRenderer; rc: Rect; rad: CornerRadii; texId: GlUint; tint: Color;
                  srcRect: Rect = Rect(); hasSrcRect = false) =
  if texId == 0'u32 or rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  r.flushAll()
  let (sx, sy, sw, sh) = r.snappedEdges(rc)
  let hw = sw * 0.5'f32; let hh = sh * 0.5'f32; let tc = colorF4(tint); const p = 1.0'f32
  let x0 = sx - p; let y0 = sy - p; let x1 = sx + sw + p; let y1 = sy + sh + p
  let lx0 = -hw - p; let lx1 = hw + p; let ly0 = -hh - p; let ly1 = hh + p
  ## ADR-015 BoxFit: UV window from srcRect (negative w mirrors, see icon_draw).
  let su0 = if hasSrcRect: srcRect.x else: 0.0'f32
  let sv0 = if hasSrcRect: srcRect.y else: 0.0'f32
  let su1 = su0 + (if hasSrcRect: srcRect.w else: 1.0'f32)
  let sv1 = sv0 + (if hasSrcRect: srcRect.h else: 1.0'f32)
  let eu0 = su0 - (su1 - su0) * p / sw; let eu1 = su1 + (su1 - su0) * p / sw
  let ev0 = sv0 - (sv1 - sv0) * p / sh; let ev1 = sv1 + (sv1 - sv0) * p / sh
  var verts: array[6 * ImageFloats, float32]
  var o = 0
  for xy in [(x0, y0, eu0, ev0, lx0, ly0), (x1, y0, eu1, ev0, lx1, ly0),
             (x1, y1, eu1, ev1, lx1, ly1), (x0, y0, eu0, ev0, lx0, ly0),
             (x1, y1, eu1, ev1, lx1, ly1), (x0, y1, eu0, ev1, lx0, ly1)]:
    verts[o] = xy[0]; verts[o+1] = xy[1]; verts[o+2] = xy[2]; verts[o+3] = xy[3]
    verts[o+4] = xy[4]; verts[o+5] = xy[5]; verts[o+6] = hw; verts[o+7] = hh
    verts[o+8] = rad.topLeft; verts[o+9] = rad.topRight
    verts[o+10] = rad.bottomRight; verts[o+11] = rad.bottomLeft
    verts[o+12] = tc[0]; verts[o+13] = tc[1]; verts[o+14] = tc[2]; verts[o+15] = tc[3]
    o += ImageFloats
  r.gl.useProgram(r.imageProg); r.gl.uniform1i(r.uImageTex, 0)
  r.gl.activeTexture(GlTexture0); r.gl.bindTexture(GlTexture2D, texId)
  r.flushVerts(r.imageProg, r.imageVao, r.imageVbo, r.uImageVp, addr verts[0], verts.len, ImageFloats)

proc emitImage(r: GlRenderer; rc: Rect; rad: CornerRadii; id: string; tint: Color;
               srcRect: Rect = Rect(); hasSrcRect = false) =
  if id notin r.images: return
  r.emitImageTex(rc, rad, r.images[id].texId, tint, srcRect, hasSrcRect)

proc emitPath(r: GlRenderer; pts: openArray[float32]; closed: bool; fillCol, strokeCol: Color;
              strokeW: float32; capKind: int32 = 0'i32; joinKind: int32 = 0'i32;
              dashArray: openArray[float32] = []; fillRule: int32 = 0'i32) =
  if pts.len < 4: return
  r.flushBuf(r.shadowProg, r.shadowVao, r.shadowVbo, r.uShadowVp, r.shadowVerts, ShadowFloats)
  r.flushBuf(r.rectProg, r.rectVao, r.rectVbo, r.uRectVp, r.rectVerts, RectFloats); r.flushText()
  if closed and fillCol.a > 0'u8:
    ## frEvenOdd on the GPU path falls back to nonzero triangulation (software
    ## renderer implements true parity); documented in ADR-015.
    discard fillRule
    let fc = colorF4(fillCol); let tris = triangulatePolygon(pts); var i = 0
    while i + 1 < tris.len: r.pathVerts.add([tris[i], tris[i + 1], fc[0], fc[1], fc[2], fc[3]]); i += 2
  if strokeW > 0.0'f32 and strokeCol.a > 0'u8:
    let sc = colorF4(strokeCol)
    let tris = buildStrokeQuads(pts, closed, strokeW, capKind, joinKind, dashArray); var i = 0
    while i + 1 < tris.len: r.pathVerts.add([tris[i], tris[i + 1], sc[0], sc[1], sc[2], sc[3]]); i += 2

include ./render_gl_text_inc

proc beginPassSetup(r: GlRenderer; logicalW, logicalH, drawableW, drawableH: int32) =
  r.logicalW = max(1.0'f32, float32(logicalW)); r.logicalH = max(1.0'f32, float32(logicalH))
  r.dpiScale = max(0.5'f32, float32(drawableW) / r.logicalW)
  r.dpiScaleY = max(0.5'f32, float32(drawableH) / r.logicalH)
  r.drawableW = max(1'i32, drawableW); r.drawableH = max(1'i32, drawableH)
  for st in r.layerStack:
    r.releaseFbo(st.layer)
  r.clipStack.setLen(0); r.layerStack.setLen(0)
  r.boundFbo = 0'u32
  r.gl.bindFramebuffer(GlFramebuffer, 0'u32)
  r.gl.viewport(0, 0, drawableW, drawableH); r.gl.disable(GlScissorTest)

proc applyBlendMode(r: GlRenderer; mode: int32) =
  ## Phase 18.1: DrawCmd.blend (0 normal / 1 additive / 2 multiply) triples.
  case mode
  of 1'i32: r.gl.blendFunc(GlSrcAlpha, GlOne)
  of 2'i32: r.gl.blendFunc(GlDstColor, GlZero)
  else: r.gl.blendFunc(GlSrcAlpha, GlOneMinusSrcAlpha)

# render_gl_layer is now an explicit import (IMP-20).
proc dispatchCmds(r: GlRenderer; cmds: openArray[DrawCmd]) =
  r.gl.enable(GlBlend); r.gl.blendFunc(GlSrcAlpha, GlOneMinusSrcAlpha)
  var curBlend = 0'i32
  for cmd in cmds:
    let wantBlend =
      case cmd.kind
      of cmdRect, cmdImage, cmdPath: cmd.blend
      of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdLayerPush, cmdLayerPop: 0'i32
    if wantBlend != curBlend:
      r.flushAll()
      r.applyBlendMode(wantBlend)
      curBlend = wantBlend
    case cmd.kind
    of cmdRect:
      let rad = if cmd.hasRadii: cmd.radii else: CornerRadii(topLeft: cmd.radius, topRight: cmd.radius, bottomRight: cmd.radius, bottomLeft: cmd.radius)
      let ew = if cmd.hasEdgeBorders: cmd.edgeWidths else: EdgeInsets(top: cmd.borderWidth, right: cmd.borderWidth, bottom: cmd.borderWidth, left: cmd.borderWidth)
      let ec = if cmd.hasEdgeBorders: cmd.edgeColors else: EdgeColors(top: cmd.borderColor, right: cmd.borderColor, bottom: cmd.borderColor, left: cmd.borderColor)
      r.pushRect(cmd.rect, rad, ew, cmd.fillColor, ec)
    of cmdText: r.emitTextCmd(cmd.x, cmd.y, cmd.lineHeight, cmd.text, cmd.fontSize, cmd.fontWeight, cmd.color, cmd.italic, cmd.monospace, cmd.letterSpacing)
    of cmdClipPush:
      r.flushAll()
      let eff = if r.clipStack.len == 0: cmd.clipRect else: intersectRect(r.clipStack[^1].rect, cmd.clipRect)
      let radii = if cmd.hasClipRadii: cmd.clipRadii else: CornerRadii()
      r.clipStack.add(GlClip(rect: eff, radii: radii, hasRadii: cmd.hasClipRadii)); r.applyScissor(eff)
    of cmdClipPop:
      r.flushAll()
      if r.clipStack.len > 0: discard r.clipStack.pop()
      if r.clipStack.len == 0: r.gl.disable(GlScissorTest) else: r.applyScissor(r.clipStack[^1].rect)
    of cmdShadow: r.emitShadow(cmd.shadowRect, cmd.shadowRadii, cmd.offsetX, cmd.offsetY, cmd.blurRadius, cmd.spreadRadius, cmd.shadowColor, cmd.inset)
    of cmdGradient: r.emitGradient(cmd.gradRect, cmd.gradRadii, cmd.gradient, cmd.gradEdgeWidths, cmd.gradEdgeColors)
    of cmdImage: r.emitImage(cmd.imageRect, cmd.imageRadii, cmd.imageId, cmd.tint, cmd.srcRect, cmd.hasSrcRect)
    of cmdPath: r.emitPath(cmd.points, cmd.closed, cmd.pathFillColor, cmd.strokeColor, cmd.strokeWidth,
                           int32(cmd.strokeCap), int32(cmd.strokeJoin), cmd.dashArray, int32(cmd.fillRule))
    of cmdLayerPush: r.pushLayer(cmd.layerRect, cmd.layerRadii, cmd.hasLayerRadii, cmd.layerOpacity, cmd.backdropBlurRadius)
    of cmdLayerPop: r.popLayer()
  r.flushAll()
  if r.clipStack.len > 0: r.clipStack.setLen(0); r.gl.disable(GlScissorTest)

proc clearColorF4(r: GlRenderer; c: Color): array[4, float32] =
  ## Phase 3: glClearColor into an sRGB target expects LINEAR values (the
  ## hardware encodes on write); convert the encoded clear color first.
  if r.linearOn: linearColorF4(c) else: colorF4(c)

proc renderTargetFbo*(r: GlRenderer): GlUint =
  ## Render-order contract (BE-05/BE-06): 2D main pass -> 3D scenes -> 2D
  ## overlay pass -> single final encode blit. All frame passes share one target:
  ## the persistent linear sRGB surface FBO when encodeFinal is active, else the
  ## default framebuffer (direct-sRGB or legacy encoded pipeline). Valid after
  ## beginFrame (which may allocate/choose the surface target).
  if r.encodeFinal and r.surfaceFbo.fbo != 0'u32: r.surfaceFbo.fbo else: 0'u32

proc beginFrame*(r: GlRenderer; logicalW, logicalH, drawableW, drawableH: int32; clearColor: Color) =
  ## Starts a frame in the shared target (clears it) for the 2D main pass;
  ## callers interleave 3D (renderTargetFbo) and renderOverlayPass, then MUST
  ## call finishFrame exactly once so 3D is composited before the encode blit.
  r.beginPassSetup(logicalW, logicalH, drawableW, drawableH)
  r.maybeSwitchToDirectSrgb()
  if r.encodeFinal:
    discard r.ensureSurfaceFbo(r.drawableW, r.drawableH)
  let cc = r.clearColorF4(clearColor)
  r.gl.clearColor(cc[0], cc[1], cc[2], cc[3]); r.gl.clear(GlColorBufferBit)

proc submitFrameCmds*(r: GlRenderer; cmds: openArray[DrawCmd]) =
  r.dispatchCmds(cmds)

proc finishFrame*(r: GlRenderer) =
  ## Final pass of the frame contract: single linear->sRGB encode blit of the
  ## surface FBO (when encodeFinal) after 2D main, 3D, and 2D overlay are in it.
  r.drawEncodeBlit()
  if r.dumpFrameEnv and r.dumpFrameCount < 2:
    ## Diagnostics: also dump in direct-sRGB mode (blit path never runs).
    inc r.dumpFrameCount
    r.dumpGlPpm(getTempDir() / "shapeshifter_default.ppm", r.drawableW, r.drawableH)

proc renderFrame*(r: GlRenderer; logicalW, logicalH, drawableW, drawableH: int32; clearColor: Color; cmds: openArray[DrawCmd]) =
  ## Self-contained 2D-only frame (back-compat for apps without 3D/overlays).
  r.beginFrame(logicalW, logicalH, drawableW, drawableH, clearColor)
  r.submitFrameCmds(cmds)
  r.finishFrame()

proc renderOverlayPass*(r: GlRenderer; logicalW, logicalH, drawableW, drawableH: int32; cmds: openArray[DrawCmd]) =
  ## Renders transparent 2D HUD / PixiJS stage / inspector pass into the frame
  ## target without clearing and WITHOUT encode-blitting: the caller must call
  ## finishFrame after this pass. On encodeFinal the overlay lands in the same
  ## surface FBO as 2D main + 3D so the final blit preserves all of them.
  if cmds.len == 0: return
  r.beginPassSetup(logicalW, logicalH, drawableW, drawableH)
  ## AUDIT IMP-09d: the default-framebuffer probe draws a full-screen quad and
  ## this pass has no clear, so probing here overwrote the already-rendered
  ## main pass. The probe runs once from beginFrame/renderFrame only.
  if r.encodeFinal:
    discard r.ensureSurfaceFbo(r.drawableW, r.drawableH) ## content preserved
  r.dispatchCmds(cmds)

proc destroy*(r: GlRenderer) =
  if r == nil: return
  for st in r.layerStack:
    if st.layer.fbo != 0'u32:
      var fb = st.layer.fbo; var tx = st.layer.tex
      r.gl.deleteTextures(1, addr tx); r.gl.deleteFramebuffers(1, addr fb)
  r.layerStack.setLen(0)
  for f in r.fboPool:
    var fb = f.fbo; var tx = f.tex
    r.gl.deleteTextures(1, addr tx); r.gl.deleteFramebuffers(1, addr fb)
  r.fboPool.setLen(0)
  if r.surfaceFbo.fbo != 0'u32:
    var fb = r.surfaceFbo.fbo; var tx = r.surfaceFbo.tex
    r.gl.deleteTextures(1, addr tx); r.gl.deleteFramebuffers(1, addr fb)
    r.surfaceFbo = GlFbo()
  for _, info in r.images: (var tid = info.texId; r.gl.deleteTextures(1, addr tid))
  for _, info in r.emojiTex: (var tid = info.texId; r.gl.deleteTextures(1, addr tid))
  r.images.clear(); r.emojiTex.clear(); r.emojiOrder.setLen(0)
  r.clipUniformIdx.clear(); r.bandClearBuf.setLen(0)
  r.gl.deleteTextures(1, addr r.atlasTex); r.atlasTex = 0'u32
  for f in [addr r.rectVbo, addr r.shadowVbo, addr r.gradVbo, addr r.imageVbo, addr r.textVbo, addr r.pathVbo]:
    var vb = f[]; r.gl.deleteBuffers(1, addr vb); f[] = 0'u32
  for f in [addr r.rectVao, addr r.shadowVao, addr r.gradVao, addr r.imageVao, addr r.textVao, addr r.pathVao]:
    var va = f[]; r.gl.deleteVertexArrays(1, addr va); f[] = 0'u32
  for f in [addr r.rectProg, addr r.shadowProg, addr r.gradProg, addr r.imageProg, addr r.textProg, addr r.textLcdProg, addr r.pathProg, addr r.blurProg, addr r.copyProg]:
    r.gl.deleteProgram(f[]); f[] = 0'u32

## Offscreen layer (saveLayer) FBO pool + backdrop-blur passes for render_gl (ADR-015).
## Layer 3 (backends): standalone module imported by render_gl.nim.

import std/os
import contracts/geometry
import ./[gl_loader, render_gl_srgb_probe, render_gl_types, visual_math]
export render_gl_srgb_probe

proc acquireFbo*(r: GlRenderer; w, h: int32): GlFbo =
  ## Pooled RGBA8 FBO for cmdLayerPush groups (ADR-015); zero on failure.
  for i in countdown(r.fboPool.high, 0):
    if r.fboPool[i].w == w and r.fboPool[i].h == h:
      result = r.fboPool[i]; r.fboPool.delete(i); return result
  if r.gl.genFramebuffers == nil or r.gl.genTextures == nil: return GlFbo()
  var tex: GlUint = 0'u32; var fbo: GlUint = 0'u32
  r.gl.genTextures(1, addr tex); r.gl.bindTexture(GlTexture2D, tex)
  r.gl.texParameteri(GlTexture2D, GlTextureMinFilter, GlLinear)
  r.gl.texParameteri(GlTexture2D, GlTextureMagFilter, GlLinear)
  r.gl.texParameteri(GlTexture2D, GlTextureWrapS, GlClampToEdge)
  r.gl.texParameteri(GlTexture2D, GlTextureWrapT, GlClampToEdge)
  ## Phase 3: sRGB layer FBOs decode/encode around linear shader values.
  let layerFmt: GlInt = if r.linearOn: GlSrgb8Alpha8 else: GlRgba8
  r.gl.texImage2D(GlTexture2D, 0, layerFmt, w, h, 0, GlRgba, GlUnsignedByte, cast[pointer](nil))
  r.gl.genFramebuffers(1, addr fbo)
  r.gl.bindFramebuffer(GlFramebuffer, fbo)
  r.gl.framebufferTexture2D(GlFramebuffer, GlColorAttachment0, GlTexture2D, tex, 0)
  let ok = r.gl.checkFramebufferStatus(GlFramebuffer) == GlFramebufferComplete
  r.gl.bindFramebuffer(GlFramebuffer, r.boundFbo)
  if not ok:
    r.gl.deleteTextures(1, addr tex); r.gl.deleteFramebuffers(1, addr fbo)
    return GlFbo()
  result = GlFbo(fbo: fbo, tex: tex, w: w, h: h)

proc releaseFbo*(r: GlRenderer; f: GlFbo) =
  if f.fbo != 0'u32:
    if r.fboPool.len < 16:
      r.fboPool.add(f)
    else:
      var tex = f.tex; var fbo = f.fbo
      r.gl.deleteFramebuffers(1, addr fbo)
      r.gl.deleteTextures(1, addr tex)

proc drawBlurQuad(r: GlRenderer; srcTex: GlUint; dst: GlFbo;
                  dirX, dirY, radius: float32) =
  ## One separable blur pass (direction = (1,0) or (0,1)) into `dst`.
  let dw = float32(dst.w); let dh = float32(dst.h)
  r.gl.bindFramebuffer(GlFramebuffer, dst.fbo); r.boundFbo = dst.fbo
  r.gl.viewport(0, 0, dst.w, dst.h)
  r.gl.disable(GlBlend)
  r.gl.useProgram(r.blurProg)
  r.gl.uniform2f(r.uBlurVp, dw, dh)
  r.gl.uniform1i(r.uBlurTex, 0)
  r.gl.uniform2f(r.uBlurDir, dirX, dirY)
  r.gl.uniform1f(r.uBlurRadius, radius)
  r.gl.activeTexture(GlTexture0); r.gl.bindTexture(GlTexture2D, srcTex)
  r.setClipUniforms(r.blurProg)
  var verts: array[6 * ImageFloats, float32]
  var o = 0
  for xy in [(0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32), (dw, 0.0'f32, 1.0'f32, 0.0'f32),
             (dw, dh, 1.0'f32, 1.0'f32), (0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32),
             (dw, dh, 1.0'f32, 1.0'f32), (0.0'f32, dh, 0.0'f32, 1.0'f32)]:
    verts[o] = xy[0]; verts[o+1] = xy[1]; verts[o+2] = xy[2]; verts[o+3] = xy[3]
    verts[o+4] = xy[0] - dw * 0.5'f32; verts[o+5] = xy[1] - dh * 0.5'f32
    verts[o+6] = dw * 0.5'f32; verts[o+7] = dh * 0.5'f32
    verts[o+8] = 0.0'f32; verts[o+9] = 0.0'f32; verts[o+10] = 0.0'f32; verts[o+11] = 0.0'f32
    verts[o+12] = 1.0'f32; verts[o+13] = 1.0'f32; verts[o+14] = 1.0'f32; verts[o+15] = 1.0'f32
    o += ImageFloats
  r.gl.bindVertexArray(r.imageVao); r.gl.bindBuffer(GlArrayBuffer, r.imageVbo)
  r.uploadVerts(GlArrayBuffer, addr verts[0], verts.len * sizeof(float32))
  r.gl.drawArrays(GlTriangles, 0, GlSizei(verts.len div ImageFloats))
  r.gl.enable(GlBlend)

proc pushLayer*(r: GlRenderer; layerRect: Rect; layerRadii: CornerRadii; hasLayerRadii: bool;
               layerOpacity, backdropBlurRadius: float32) =
  ## ADR-015 saveLayer: children render into a pooled FBO; pop composites once
  ## (true group opacity). Backdrop blur snapshots+blurs the current target
  ## into the layer first (frosted glass). Falls back to direct drawing when
  ## no FBO is available (fake-GL/unit contexts).
  r.flushAll()
  let dw = max(1'i32, r.drawableW); let dh = max(1'i32, r.drawableH)
  var layer = r.acquireFbo(dw, dh)
  let prev = r.boundFbo
  var fallback = layer.fbo == 0'u32
  if fallback:
    r.layerStack.add(GlLayerState(layer: layer, prevFbo: prev, rect: layerRect,
                                  radii: layerRadii, hasRadii: hasLayerRadii,
                                  opacity: layerOpacity, fallback: true))
    return
  var blurred = false
  if backdropBlurRadius > 0.0'f32:
    var tmp = r.acquireFbo(dw, dh)
    var scr = r.acquireFbo(dw, dh)
    if tmp.fbo != 0'u32 and scr.fbo != 0'u32:
      r.gl.bindFramebuffer(GlReadFramebuffer, prev)
      r.gl.bindFramebuffer(GlDrawFramebuffer, tmp.fbo)
      r.gl.blitFramebuffer(0, 0, dw, dh, 0, 0, dw, dh, GlColorBufferBit, GlEnum(GlNearest))
      r.drawBlurQuad(tmp.tex, scr, 1.0'f32, 0.0'f32, backdropBlurRadius)
      r.drawBlurQuad(scr.tex, layer, 0.0'f32, 1.0'f32, backdropBlurRadius)
      blurred = true
    r.releaseFbo(tmp); r.releaseFbo(scr)
    r.gl.bindFramebuffer(GlFramebuffer, prev); r.boundFbo = prev
  r.gl.bindFramebuffer(GlFramebuffer, layer.fbo); r.boundFbo = layer.fbo
  r.gl.viewport(0, 0, dw, dh)
  ## AUDIT IMP-09c: the vertical blur pass already filled `layer` with the
  ## blurred backdrop; clearing it here erased the effect (two wasted passes).
  if not blurred:
    let cc = colorF4(Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8))
    r.gl.clearColor(cc[0], cc[1], cc[2], cc[3]); r.gl.clear(GlColorBufferBit)
  if layerRect.w > 0.0'f32 and layerRect.h > 0.0'f32:
    r.applyScissor(layerRect)
  r.layerStack.add(GlLayerState(layer: layer, prevFbo: prev, rect: layerRect,
                                radii: layerRadii, hasRadii: hasLayerRadii,
                                opacity: layerOpacity, fallback: false))

proc popLayer*(r: GlRenderer) =
  r.flushAll()
  if r.layerStack.len == 0: return
  let st = r.layerStack.pop()
  if st.fallback: return
  r.gl.bindFramebuffer(GlFramebuffer, st.prevFbo); r.boundFbo = st.prevFbo
  r.gl.viewport(0, 0, r.drawableW, r.drawableH)
  if r.clipStack.len == 0: r.gl.disable(GlScissorTest)
  else: r.applyScissor(r.clipStack[^1].rect)
  let rect = if st.rect.w > 0.0'f32: st.rect
             else: Rect(x: 0.0'f32, y: 0.0'f32, w: r.logicalW, h: r.logicalH)
  let rad = if st.hasRadii: st.radii else: CornerRadii()
  let (sx, sy, sw, sh) = r.snappedEdges(rect)
  let hw = sw * 0.5'f32; let hh = sh * 0.5'f32; const p = 1.0'f32
  let x0 = sx - p; let y0 = sy - p; let x1 = sx + sw + p; let y1 = sy + sh + p
  let lx0 = -hw - p; let lx1 = hw + p; let ly0 = -hh - p; let ly1 = hh + p
  let opA = clamp(st.opacity, 0.0'f32, 1.0'f32)
  var verts: array[6 * ImageFloats, float32]
  var o = 0
  ## FBO textures are bottom-origin (v=1 is the app-top row), unlike uploaded
  ## images (v=0 top): flip V so layer content is not upside down.
  for xy in [(x0, y0, 0.0'f32, 1.0'f32, lx0, ly0), (x1, y0, 1.0'f32, 1.0'f32, lx1, ly0),
             (x1, y1, 1.0'f32, 0.0'f32, lx1, ly1), (x0, y0, 0.0'f32, 1.0'f32, lx0, ly0),
             (x1, y1, 1.0'f32, 0.0'f32, lx1, ly1), (x0, y1, 0.0'f32, 0.0'f32, lx0, ly1)]:
    verts[o] = xy[0]; verts[o+1] = xy[1]; verts[o+2] = xy[2]; verts[o+3] = xy[3]
    verts[o+4] = xy[4]; verts[o+5] = xy[5]; verts[o+6] = hw; verts[o+7] = hh
    verts[o+8] = rad.topLeft; verts[o+9] = rad.topRight
    verts[o+10] = rad.bottomRight; verts[o+11] = rad.bottomLeft
    verts[o+12] = 1.0'f32; verts[o+13] = 1.0'f32; verts[o+14] = 1.0'f32; verts[o+15] = opA
    o += ImageFloats
  r.gl.useProgram(r.imageProg); r.gl.uniform1i(r.uImageTex, 0)
  r.gl.activeTexture(GlTexture0); r.gl.bindTexture(GlTexture2D, st.layer.tex)
  r.flushVerts(r.imageProg, r.imageVao, r.imageVbo, r.uImageVp, addr verts[0], verts.len, ImageFloats)
  r.releaseFbo(st.layer)

proc ensureSurfaceFbo*(r: GlRenderer; w, h: int32): bool =
  ## Phase 3: binds the persistent sRGB surface target (content preserved
  ## across renderFrame + overlay passes). Returns false (and permanently
  ## falls back to the legacy encoded pipeline: uLinear=0 everywhere) when
  ## no sRGB FBO can be allocated on this driver.
  if r.surfaceFbo.fbo != 0'u32 and r.surfaceFbo.w == w and r.surfaceFbo.h == h:
    r.gl.bindFramebuffer(GlFramebuffer, r.surfaceFbo.fbo); r.boundFbo = r.surfaceFbo.fbo
    r.gl.viewport(0, 0, w, h)
    return true
  if r.surfaceFbo.fbo != 0'u32:
    var fb = r.surfaceFbo.fbo; var tx = r.surfaceFbo.tex
    r.gl.deleteTextures(1, addr tx); r.gl.deleteFramebuffers(1, addr fb)
    r.surfaceFbo = GlFbo()
  let f = r.acquireFbo(w, h)
  if f.fbo == 0'u32:
    r.encodeFinal = false
    r.linearOn = false
    for entry in r.clipUniforms:
      if entry.u.linearLoc >= 0'i32 and r.gl.uniform1f != nil:
        r.gl.useProgram(entry.prog)
        r.gl.uniform1f(entry.u.linearLoc, 0.0'f32)
    if r.gl.disable != nil:
      r.gl.disable(GlFramebufferSrgb)
    r.gl.bindFramebuffer(GlFramebuffer, 0'u32); r.boundFbo = 0'u32
    r.gl.viewport(0, 0, w, h)
    return false
  r.surfaceFbo = f
  r.gl.bindFramebuffer(GlFramebuffer, f.fbo); r.boundFbo = f.fbo
  r.gl.viewport(0, 0, w, h)
  result = true

proc maybeSwitchToDirectSrgb*(r: GlRenderer) =
  ## Phase 3: one-time probe; on sRGB-capable default framebuffers the
  ## surface-FBO detour is disabled (direct MSAA rendering, hardware
  ## encodes linear shader output). Plain framebuffers keep encodeFinal.
  if not r.encodeFinal or r.srgbProbed: return
  r.srgbProbed = true
  if r.probeDefaultFramebuffer():
    r.encodeFinal = false
    r.gl.bindFramebuffer(GlFramebuffer, 0'u32); r.boundFbo = 0'u32
    r.gl.viewport(0, 0, r.drawableW, r.drawableH)

proc drawEncodeBlit*(r: GlRenderer) =
  ## Phase 3 final pass: copies the sRGB surface FBO to the default
  ## framebuffer, encoding linear->sRGB in the copy shader (the surface
  ## texture samples back as linear; the default FB stores encoded bytes).
  ## Contract: called once by finishFrame AFTER 2D main, 3D, and 2D overlays
  ## have all rendered into surfaceFbo; never between those passes.
  if not r.encodeFinal or r.surfaceFbo.fbo == 0'u32: return
  r.flushAll()
  if r.dumpFrameCount < 2 and r.dumpFrameEnv:
    inc r.dumpFrameCount
    r.gl.bindFramebuffer(GlFramebuffer, r.surfaceFbo.fbo)
    r.dumpGlPpm(getTempDir() / "shapeshifter_surface.ppm", r.surfaceFbo.w, r.surfaceFbo.h)
    if r.srgbProbeEnv:
      r.probeSrgbDecode()
  let dw = float32(max(1'i32, r.drawableW)); let dh = float32(max(1'i32, r.drawableH))
  r.gl.bindFramebuffer(GlFramebuffer, 0'u32); r.boundFbo = 0'u32
  r.gl.viewport(0, 0, r.drawableW, r.drawableH)
  r.gl.disable(GlScissorTest)
  r.gl.disable(GlBlend)
  r.gl.useProgram(r.copyProg)
  if r.uCopyVp >= 0'i32: r.gl.uniform2f(r.uCopyVp, dw, dh)
  if r.uCopyTex >= 0'i32: r.gl.uniform1i(r.uCopyTex, 0)
  if r.uCopyEncode >= 0'i32: r.gl.uniform1f(r.uCopyEncode, 1.0'f32)
  r.gl.activeTexture(GlTexture0); r.gl.bindTexture(GlTexture2D, r.surfaceFbo.tex)
  var verts: array[6 * ImageFloats, float32]
  var o = 0
  ## Flip V: the sRGB surface texture is bottom-origin (v=1 at app top),
  ## while the default framebuffer is presented top-origin here.
  for xy in [(0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32), (dw, 0.0'f32, 1.0'f32, 1.0'f32),
             (dw, dh, 1.0'f32, 0.0'f32), (0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32),
             (dw, dh, 1.0'f32, 0.0'f32), (0.0'f32, dh, 0.0'f32, 0.0'f32)]:
    verts[o] = xy[0]; verts[o+1] = xy[1]; verts[o+2] = xy[2]; verts[o+3] = xy[3]
    verts[o+4] = xy[0] - dw * 0.5'f32; verts[o+5] = xy[1] - dh * 0.5'f32
    verts[o+6] = dw * 0.5'f32; verts[o+7] = dh * 0.5'f32
    verts[o+8] = 0.0'f32; verts[o+9] = 0.0'f32; verts[o+10] = 0.0'f32; verts[o+11] = 0.0'f32
    verts[o+12] = 1.0'f32; verts[o+13] = 1.0'f32; verts[o+14] = 1.0'f32; verts[o+15] = 1.0'f32
    o += ImageFloats
  r.gl.bindVertexArray(r.imageVao); r.gl.bindBuffer(GlArrayBuffer, r.imageVbo)
  r.uploadVerts(GlArrayBuffer, addr verts[0], verts.len * sizeof(float32))
  r.gl.drawArrays(GlTriangles, 0, GlSizei(verts.len div ImageFloats))
  if r.dumpFrameCount == 1 and r.dumpFrameEnv:
    r.dumpGlPpm(getTempDir() / "shapeshifter_default.ppm", r.drawableW, r.drawableH)
  r.gl.enable(GlBlend)
  r.gl.blendFunc(GlSrcAlpha, GlOneMinusSrcAlpha)


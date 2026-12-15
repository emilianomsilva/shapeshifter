## GL sRGB surface/decode diagnostics and default-framebuffer probes.
## Layer 3 (backends): imports contracts/* and sibling backend modules ONLY.

import ./[gl_loader, render_gl_types]

proc dumpGlPpm*(r: GlRenderer; path: string; w, h: int32) =
  ## Env-gated diagnostics: reads the currently bound target into a PPM
  ## (rows flipped so the file views top-down like the screen).
  if r == nil or r.gl.readPixels == nil or path.len == 0 or w <= 0'i32 or h <= 0'i32: return
  let pixelCount = int64(w) * int64(h)
  if pixelCount <= 0 or pixelCount > int64(high(int)) div 4'i64: return
  var px = newSeq[uint8](int(pixelCount) * 4)
  r.gl.readPixels(0'i32, 0'i32, GlSizei(w), GlSizei(h), GlRgba, GlUnsignedByte, addr px[0])
  var f: File
  if not open(f, path, fmWrite): return
  try:
    f.write("P6\n" & $w & " " & $h & "\n255\n")
    var row = newString(int(w) * 3)
    for yy in countdown(int(h) - 1, 0):
      for xx in 0 ..< int(w):
        let o = (yy * int(w) + xx) * 4
        row[xx * 3 + 0] = char(px[o]); row[xx * 3 + 1] = char(px[o + 1]); row[xx * 3 + 2] = char(px[o + 2])
      f.write(row)
  except CatchableError:
    discard
  finally:
    try: f.close()
    except CatchableError: discard

proc probeSrgbDecode*(r: GlRenderer) =
  ## One-shot diagnostic (env SHAPESHIFTER_SRGB_PROBE): uploads a 1x1
  ## SRGB8_ALPHA8 texel (27,36,51), draws it through copyProg (uEncode 0/1)
  ## into a scratch RGBA8 FBO and reads pixels back. Decoded-linear sampling
  ## gives ~(2,5,8) at uEncode=0 and ~(27,36,51) at uEncode=1; raw sampling
  ## gives (27,36,51) at uEncode=0.
  if r.gl.genTextures == nil or r.gl.readPixels == nil: return
  var tex: GlUint = 0'u32; var scrTex: GlUint = 0'u32; var fbo: GlUint = 0'u32
  r.gl.genTextures(1, addr tex); r.gl.bindTexture(GlTexture2D, tex)
  r.gl.texParameteri(GlTexture2D, GlTextureMinFilter, GlLinear)
  r.gl.texParameteri(GlTexture2D, GlTextureMagFilter, GlLinear)
  r.gl.texParameteri(GlTexture2D, GlTextureWrapS, GlClampToEdge)
  r.gl.texParameteri(GlTexture2D, GlTextureWrapT, GlClampToEdge)
  var data = [27'u8, 36'u8, 51'u8, 255'u8]
  r.gl.texImage2D(GlTexture2D, 0, GlSrgb8Alpha8, 1, 1, 0, GlRgba, GlUnsignedByte, addr data[0])
  r.gl.genTextures(1, addr scrTex); r.gl.bindTexture(GlTexture2D, scrTex)
  r.gl.texImage2D(GlTexture2D, 0, GlRgba8, 1, 1, 0, GlRgba, GlUnsignedByte, cast[pointer](nil))
  r.gl.genFramebuffers(1, addr fbo)
  r.gl.bindFramebuffer(GlFramebuffer, fbo)
  r.gl.framebufferTexture2D(GlFramebuffer, GlColorAttachment0, GlTexture2D, scrTex, 0)
  r.gl.viewport(0, 0, 1, 1); r.gl.disable(GlBlend); r.gl.disable(GlScissorTest)
  r.gl.useProgram(r.copyProg)
  if r.uCopyVp >= 0'i32: r.gl.uniform2f(r.uCopyVp, 1.0'f32, 1.0'f32)
  if r.uCopyTex >= 0'i32: r.gl.uniform1i(r.uCopyTex, 0)
  var verts: array[6 * ImageFloats, float32]
  var o = 0
  for xy in [(0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32), (1.0'f32, 0.0'f32, 1.0'f32, 1.0'f32),
             (1.0'f32, 1.0'f32, 1.0'f32, 0.0'f32), (0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32),
             (1.0'f32, 1.0'f32, 1.0'f32, 0.0'f32), (0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32)]:
    verts[o] = xy[0]; verts[o+1] = xy[1]; verts[o+2] = xy[2]; verts[o+3] = xy[3]
    verts[o+4] = xy[0] - 0.5'f32; verts[o+5] = xy[1] - 0.5'f32
    verts[o+6] = 0.5'f32; verts[o+7] = 0.5'f32
    verts[o+8] = 0.0'f32; verts[o+9] = 0.0'f32; verts[o+10] = 0.0'f32; verts[o+11] = 0.0'f32
    verts[o+12] = 1.0'f32; verts[o+13] = 1.0'f32; verts[o+14] = 1.0'f32; verts[o+15] = 1.0'f32
    o += ImageFloats
  r.gl.activeTexture(GlTexture0); r.gl.bindTexture(GlTexture2D, tex)
  r.gl.bindVertexArray(r.imageVao); r.gl.bindBuffer(GlArrayBuffer, r.imageVbo)
  r.uploadVerts(GlArrayBuffer, addr verts[0], verts.len * sizeof(float32))
  var outPx = [0'u8, 0'u8, 0'u8, 0'u8]
  for enc in [0.0'f32, 1.0'f32]:
    if r.uCopyEncode >= 0'i32: r.gl.uniform1f(r.uCopyEncode, enc)
    r.gl.drawArrays(GlTriangles, 0, GlSizei(verts.len div ImageFloats))
    r.gl.readPixels(0'i32, 0'i32, 1, 1, GlRgba, GlUnsignedByte, addr outPx[0])
    echo "[srgbprobe] uEncode=", enc, " -> ", int(outPx[0]), ",", int(outPx[1]), ",", int(outPx[2])
  ## Stage 2: render the uploaded texel through copyProg(uEncode=0) into an
  ## SRGB8_ALPHA8 FBO (stored should be encoded (27,36,51)), read it back
  ## directly (ReadPixels semantics), then sample that FBO texture into the
  ## RGBA scratch (decode-on-sample for FBO attachments?).
  var fboTex: GlUint = 0'u32; var fboSrgb: GlUint = 0'u32
  r.gl.genTextures(1, addr fboTex); r.gl.bindTexture(GlTexture2D, fboTex)
  r.gl.texImage2D(GlTexture2D, 0, GlSrgb8Alpha8, 1, 1, 0, GlRgba, GlUnsignedByte, cast[pointer](nil))
  r.gl.genFramebuffers(1, addr fboSrgb)
  r.gl.bindFramebuffer(GlFramebuffer, fboSrgb)
  r.gl.framebufferTexture2D(GlFramebuffer, GlColorAttachment0, GlTexture2D, fboTex, 0)
  r.gl.bindTexture(GlTexture2D, tex)
  if r.uCopyEncode >= 0'i32: r.gl.uniform1f(r.uCopyEncode, 0.0'f32)
  r.gl.drawArrays(GlTriangles, 0, GlSizei(verts.len div ImageFloats))
  r.gl.readPixels(0'i32, 0'i32, 1, 1, GlRgba, GlUnsignedByte, addr outPx[0])
  echo "[srgbprobe] stage2 sRGB-FBO readPixels = ", int(outPx[0]), ",", int(outPx[1]), ",", int(outPx[2])
  r.gl.bindFramebuffer(GlFramebuffer, fbo)
  r.gl.bindTexture(GlTexture2D, fboTex)
  r.gl.drawArrays(GlTriangles, 0, GlSizei(verts.len div ImageFloats))
  r.gl.readPixels(0'i32, 0'i32, 1, 1, GlRgba, GlUnsignedByte, addr outPx[0])
  echo "[srgbprobe] stage2 sampled-FBO-tex raw = ", int(outPx[0]), ",", int(outPx[1]), ",", int(outPx[2])
  ## Stage 3: sample the ACTUAL surface texture near its top-left texel
  ## (app-bar area) with uEncode=0: decoded-linear ~(3,4,8) means the surface
  ## texel is sRGB(27,36,51) stored; raw (27,36,51) means the surface texel
  ## is stored encoded in a non-decoding (RGBA8) texture; ~(11,14,20) would
  ## mean stored sRGB(91,105,123) decoded.
  r.gl.bindFramebuffer(GlFramebuffer, fbo)
  r.gl.bindTexture(GlTexture2D, r.surfaceFbo.tex)
  var sverts: array[6 * ImageFloats, float32]
  let suv = (0.005'f32, 0.993'f32)
  var so = 0
  for xy in [(0.0'f32, 0.0'f32), (1.0'f32, 0.0'f32), (1.0'f32, 1.0'f32),
             (0.0'f32, 0.0'f32), (1.0'f32, 1.0'f32), (0.0'f32, 1.0'f32)]:
    sverts[so] = xy[0]; sverts[so+1] = xy[1]; sverts[so+2] = suv[0]; sverts[so+3] = suv[1]
    sverts[so+4] = xy[0] - 0.5'f32; sverts[so+5] = xy[1] - 0.5'f32
    sverts[so+6] = 0.5'f32; sverts[so+7] = 0.5'f32
    sverts[so+8] = 0.0'f32; sverts[so+9] = 0.0'f32; sverts[so+10] = 0.0'f32; sverts[so+11] = 0.0'f32
    sverts[so+12] = 1.0'f32; sverts[so+13] = 1.0'f32; sverts[so+14] = 1.0'f32; sverts[so+15] = 1.0'f32
    so += ImageFloats
  r.gl.bindBuffer(GlArrayBuffer, r.imageVbo)
  r.uploadVerts(GlArrayBuffer, addr sverts[0], sverts.len * sizeof(float32))
  if r.uCopyEncode >= 0'i32: r.gl.uniform1f(r.uCopyEncode, 0.0'f32)
  r.gl.drawArrays(GlTriangles, 0, GlSizei(sverts.len div ImageFloats))
  r.gl.readPixels(0'i32, 0'i32, 1, 1, GlRgba, GlUnsignedByte, addr outPx[0])
  echo "[srgbprobe] stage3 surface-tex sample raw = ", int(outPx[0]), ",", int(outPx[1]), ",", int(outPx[2])
  r.gl.deleteTextures(1, addr fboTex); r.gl.deleteFramebuffers(1, addr fboSrgb)
  r.gl.deleteTextures(1, addr tex); r.gl.deleteTextures(1, addr scrTex)
  r.gl.deleteFramebuffers(1, addr fbo)
  r.gl.bindFramebuffer(GlFramebuffer, 0'u32); r.boundFbo = 0'u32
  r.gl.enable(GlBlend)

proc probeDefaultFramebuffer*(r: GlRenderer): bool =
  ## Phase 3 detection: some drivers (Mesa Wayland EGL) reject the
  ## EGL_GL_COLORSPACE config attribute yet still hand out an sRGB default
  ## framebuffer, where GL_FRAMEBUFFER_SRGB encodes shader output in
  ## hardware. Drawing a known texel (sRGB 27 -> shader-encoded 27) there
  ## and reading it back distinguishes the cases: ~27 = plain FB (surface
  ## FBO + shader encode blit needed), ~91 = sRGB FB (hardware encodes, so
  ## draw direct and keep MSAA). Returns true for an sRGB default FB.
  ## Runs once at the first frame; the probe fill is fully overwritten by
  ## the clear + dispatch that follow in the same frame.
  if r.gl.genTextures == nil or r.gl.readPixels == nil or r.copyProg == 0'u32:
    return false
  let dw = float32(max(1'i32, r.drawableW)); let dh = float32(max(1'i32, r.drawableH))
  var tex: GlUint = 0'u32
  r.gl.genTextures(1, addr tex); r.gl.bindTexture(GlTexture2D, tex)
  r.gl.texParameteri(GlTexture2D, GlTextureMinFilter, GlLinear)
  r.gl.texParameteri(GlTexture2D, GlTextureMagFilter, GlLinear)
  r.gl.texParameteri(GlTexture2D, GlTextureWrapS, GlClampToEdge)
  r.gl.texParameteri(GlTexture2D, GlTextureWrapT, GlClampToEdge)
  var data = [27'u8, 36'u8, 51'u8, 255'u8]
  r.gl.texImage2D(GlTexture2D, 0, GlSrgb8Alpha8, 1, 1, 0, GlRgba, GlUnsignedByte, addr data[0])
  r.gl.bindFramebuffer(GlFramebuffer, 0'u32); r.boundFbo = 0'u32
  r.gl.viewport(0, 0, r.drawableW, r.drawableH)
  r.gl.disable(GlScissorTest); r.gl.disable(GlBlend)
  r.gl.useProgram(r.copyProg)
  if r.uCopyVp >= 0'i32: r.gl.uniform2f(r.uCopyVp, dw, dh)
  if r.uCopyTex >= 0'i32: r.gl.uniform1i(r.uCopyTex, 0)
  if r.uCopyEncode >= 0'i32: r.gl.uniform1f(r.uCopyEncode, 1.0'f32)
  r.gl.activeTexture(GlTexture0); r.gl.bindTexture(GlTexture2D, tex)
  var verts: array[6 * ImageFloats, float32]
  var o = 0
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
  var outPx = [0'u8, 0'u8, 0'u8, 0'u8]
  r.gl.readPixels(GlInt(r.drawableW div 2), GlInt(r.drawableH div 2), 1, 1,
                  GlRgba, GlUnsignedByte, addr outPx[0])
  result = int(outPx[0]) > 60
  ## AUDIT IMP-09d: diagnostics are opt-in (SHAPESHIFTER_SRGB_PROBE); the probe
  ## used to print on the first frame of every run.
  if r.srgbProbeEnv:
    echo "[srgbprobe] defaultFB byte0=", int(outPx[0]), " -> directSrgb=", result
  r.gl.deleteTextures(1, addr tex)
  r.gl.enable(GlBlend)

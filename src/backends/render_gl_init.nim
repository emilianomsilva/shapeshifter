## GL renderer construction (standalone module imported by render_gl.nim).
## Layer 3 (backends): imports contracts/*, sibling backend modules and std/*.

import std/[os, strutils, tables]
import ./[font_stb, gl_loader, gl_shaders, render_gl_images, render_gl_types]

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

proc initGlRenderer*(getProc: GlGetProc; font: FontEngine): GlRenderer =
  # Batch-link with cleanup on partial failure (gl_loader.linkPrograms).
  let progs = loadGlProcs(getProc).linkPrograms([(RectVertSrc, RectFragSrc), (ShadowVertSrc, ShadowFragSrc),
                               (GradVertSrc, GradFragSrc), (ImageVertSrc, ImageFragSrc),
                               (TextVertSrc, TextFragGraySrc), (PathVertSrc, PathFragSrc),
                               (ImageVertSrc, BlurFragSrc), (TextVertSrc, TextFragLcdSrc),
                               (ImageVertSrc, CopyFragSrc)])
  let rectP = progs[0]; let shadowP = progs[1]; let gradP = progs[2]
  let imageP = progs[3]; let textP = progs[4]; let pathP = progs[5]; let blurP = progs[6]
  let textLcdP = progs[7]
  let copyP = progs[8]
  let r = GlRenderer(
    gl: loadGlProcs(getProc), font: font,
    rectProg: rectP, shadowProg: shadowP,
    gradProg: gradP, imageProg: imageP,
    textProg: textP, textLcdProg: textLcdP, copyProg: copyP, lcdDual: false,
    encodeFinal: false, surfaceFbo: GlFbo(), uCopyVp: -1'i32, uCopyTex: -1'i32, uCopyEncode: -1'i32,
    srgbProbed: false,
    pathProg: pathP, blurProg: blurP,
    images: initTable[string, GlImageTex](),
    emojiTex: initTable[EmojiTexKey, GlImageTex](), emojiOrder: @[],
    dumpFrameEnv: getEnv("SHAPESHIFTER_DUMP_FRAME").len > 0,
    srgbProbeEnv: getEnv("SHAPESHIFTER_SRGB_PROBE").len > 0,
    rectVerts: newSeqOfCap[float32](1024), shadowVerts: newSeqOfCap[float32](256),
    textVerts: newSeqOfCap[float32](2048), pathVerts: newSeqOfCap[float32](512), clipStack: @[],
    clipUniforms: @[], clipUniformIdx: initTable[GlUint, int](), bandClearBuf: @[],
    fboPool: @[], layerStack: @[],
    boundFbo: 0'u32, drawableW: 0'i32, drawableH: 0'i32,
    logicalW: 1000.0'f32, logicalH: 700.0'f32, dpiScale: 1.0'f32, dpiScaleY: 1.0'f32
  )
  ## LCD dual-source blending needs GL_EXT_blend_func_extended; without it
  ## the engine falls back to grayscale before any glyph is rasterized.
  ## Phase 1 fix: query via glGetStringi (GL_EXTENSIONS is NULL in core).
  ## AUDIT IMP-12: desktop GL 3.3 core commonly exposes the ARB spelling only,
  ## which silently disabled LCD text on those drivers.
  if font != nil and font.lcdMode:
    if hasGlExtension(r.gl, "GL_EXT_blend_func_extended") or
       hasGlExtension(r.gl, "GL_ARB_blend_func_extended"):
      r.lcdDual = true
      r.textProg = textLcdP
    else:
      font.lcdMode = false
  ## Phase 3: linear-light blending is ON by default. When the platform's
  ## default framebuffer is sRGB-capable (EGL_KHR_gl_colorspace / GLX sRGB /
  ## SDL sRGB) shaders draw straight into it; otherwise (e.g. Mesa Wayland,
  ## which exposes no sRGB default FB) the frame renders into an sRGB
  ## surface FBO and a final copy pass encodes linear->sRGB for display
  ## (encodeFinal). SHAPESHIFTER_LINEAR=0 forces the legacy pipeline;
  ## =1 forces linear even where the probe would prefer legacy.
  let linearEnv = getEnv("SHAPESHIFTER_LINEAR").toLowerAscii()
  r.linearOn = linearEnv notin ["0", "false", "off"]
  r.encodeFinal = r.linearOn and not defaultFramebufferSrgbCapable
  if r.linearOn and r.gl.enable != nil:
    r.gl.enable(GlFramebufferSrgb)
  for p in [rectP, shadowP, gradP, imageP, textP, pathP, blurP, textLcdP, copyP]:
    let linearLoc = r.gl.getUniformLocation(p, "uLinear".cstring)
    r.clipUniforms.add((prog: p, u: GlClipUniforms(
      rectLoc: r.gl.getUniformLocation(p, "uClipRect".cstring),
      radiiLoc: r.gl.getUniformLocation(p, "uClipRadii".cstring),
      onLoc: r.gl.getUniformLocation(p, "uClipOn".cstring),
      scaleLoc: r.gl.getUniformLocation(p, "uClipScale".cstring),
      vpLoc: r.gl.getUniformLocation(p, "uViewportSize".cstring),
      linearLoc: linearLoc)))
    r.clipUniformIdx[p] = r.clipUniforms.high
    if linearLoc >= 0'i32 and r.gl.uniform1f != nil:
      r.gl.useProgram(p)
      r.gl.uniform1f(linearLoc, if r.linearOn: 1.0'f32 else: 0.0'f32)
  r.uTextGamma = r.gl.getUniformLocation(textP, "uGamma".cstring)
  r.uTextLcdGamma = r.gl.getUniformLocation(textLcdP, "uGamma".cstring)
  r.uCopyVp = r.gl.getUniformLocation(copyP, "uViewportSize".cstring)
  r.uCopyTex = r.gl.getUniformLocation(copyP, "uImage".cstring)
  r.uCopyEncode = r.gl.getUniformLocation(copyP, "uEncode".cstring)
  r.uBlurVp = r.gl.getUniformLocation(blurP, "uViewportSize".cstring)
  r.uBlurTex = r.gl.getUniformLocation(blurP, "uImage".cstring)
  r.uBlurDir = r.gl.getUniformLocation(blurP, "uBlurDir".cstring)
  r.uBlurRadius = r.gl.getUniformLocation(blurP, "uBlurRadius".cstring)
  r.uRectVp = r.gl.getUniformLocation(r.rectProg, "uViewportSize".cstring); r.uShadowVp = r.gl.getUniformLocation(r.shadowProg, "uViewportSize".cstring)
  r.uTextVp = r.gl.getUniformLocation(r.textProg, "uViewportSize".cstring)
  r.uTextAtlas = r.gl.getUniformLocation(r.textProg, "uAtlas".cstring)
  r.uImageVp = r.gl.getUniformLocation(r.imageProg, "uViewportSize".cstring)
  r.uImageTex = r.gl.getUniformLocation(r.imageProg, "uImage".cstring)
  r.uPathVp = r.gl.getUniformLocation(r.pathProg, "uViewportSize".cstring)
  r.uGradVp = r.gl.getUniformLocation(r.gradProg, "uViewportSize".cstring); r.uGradHalf = r.gl.getUniformLocation(r.gradProg, "uHalfSize".cstring)
  r.uGradRadii = r.gl.getUniformLocation(r.gradProg, "uRadii".cstring); r.uGradKind = r.gl.getUniformLocation(r.gradProg, "uKind".cstring)
  r.uGradAngle = r.gl.getUniformLocation(r.gradProg, "uAngleRad".cstring); r.uGradCenter = r.gl.getUniformLocation(r.gradProg, "uCenter".cstring)
  r.uGradCount = r.gl.getUniformLocation(r.gradProg, "uStopCount".cstring); r.uGradOffsets = r.gl.getUniformLocation(r.gradProg, "uOffsets[0]".cstring)
  r.uGradColors = r.gl.getUniformLocation(r.gradProg, "uStopColors[0]".cstring)

  setupVao(r.gl, r.rectVao, r.rectVbo, RectFloats, [2, 2, 2, 4, 4, 4, 4, 4, 4, 4])
  setupVao(r.gl, r.shadowVao, r.shadowVbo, ShadowFloats, [2, 2, 2, 4, 4, 4])
  setupVao(r.gl, r.gradVao, r.gradVbo, GradFloats, [2, 2])
  setupVao(r.gl, r.imageVao, r.imageVbo, ImageFloats, [2, 2, 2, 2, 4, 4])
  setupVao(r.gl, r.textVao, r.textVbo, TextFloats, [2, 2, 4])
  setupVao(r.gl, r.pathVao, r.pathVbo, PathFloats, [2, 4])

  r.gl.genTextures(1, addr r.atlasTex); r.gl.bindTexture(GlTexture2D, r.atlasTex)
  r.gl.pixelStorei(GlUnpackAlignment, 1)
  ## AUDIT §1.3: LINEAR sampling supports quarter-pixel subpixel positioning.
  r.gl.texParameteri(GlTexture2D, GlTextureMinFilter, GlLinear); r.gl.texParameteri(GlTexture2D, GlTextureMagFilter, GlLinear)
  r.gl.texParameteri(GlTexture2D, GlTextureWrapS, GlClampToEdge); r.gl.texParameteri(GlTexture2D, GlTextureWrapT, GlClampToEdge)
  let atlasBpp = if font != nil and font.lcdMode: 4 else: 1
  var zeroTex = newSeq[uint8](int(AtlasSize * AtlasSize) * atlasBpp)
  if atlasBpp == 4:
    r.gl.texImage2D(GlTexture2D, 0, GlRgba8, AtlasSize, AtlasSize, 0, GlRgba, GlUnsignedByte, addr zeroTex[0])
  else:
    r.gl.texImage2D(GlTexture2D, 0, GlR8, AtlasSize, AtlasSize, 0, GlRed, GlUnsignedByte, addr zeroTex[0])

  r.font.setAtlasCallbacks(
    proc (x, y, w, h: int32; pixels: openArray[uint8]) {.gcsafe, raises: [].} =
      if pixels.len > 0:
        r.gl.bindTexture(GlTexture2D, r.atlasTex); r.gl.pixelStorei(GlUnpackAlignment, 1)
        let fmt: GlEnum = if pixels.len == int(w) * int(h) * 4: GlRgba else: GlRed
        r.gl.texSubImage2D(GlTexture2D, 0, x, y, w, h, fmt, GlUnsignedByte, unsafeAddr pixels[0]),
    proc (y, h: int32) {.gcsafe, raises: [].} =
      r.flushText()
      if h <= 0'i32: return
      let bppNow = if font != nil and font.lcdMode: 4 else: 1
      let need = int(AtlasSize * h) * bppNow
      if r.bandClearBuf.len < need:
        r.bandClearBuf.setLen(need)
        zeroMem(addr r.bandClearBuf[0], need)
      r.gl.bindTexture(GlTexture2D, r.atlasTex)
      r.gl.pixelStorei(GlUnpackAlignment, 1)
      let fmtNow: GlEnum = if bppNow == 4: GlRgba else: GlRed
      r.gl.texSubImage2D(GlTexture2D, 0, 0, y, AtlasSize, h, fmtNow, GlUnsignedByte,
                         addr r.bandClearBuf[0])
  )
  result = r

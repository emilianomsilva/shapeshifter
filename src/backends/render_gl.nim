## OpenGL 3.3 Core batched SDF rounded-rect & glyph quad renderer.
## Layer 3 (backends): imports contracts/*, gl_loader, and font_stb ONLY.

import std/[math, unicode]
import contracts/[draw_cmd, geometry]
import ./[font_stb, gl_loader]

const
  RectFloatsPerVert = 16
  TextFloatsPerVert = 8

type
  GlRenderer* = ref object
    gl: GlProcs
    font: FontEngine
    rectProg, textProg: GlUint
    rectVao, rectVbo: GlUint
    textVao, textVbo: GlUint
    atlasTex: GlUint
    uRectViewport, uTextViewport, uTextAtlas: GlInt
    rectVerts: seq[float32]
    textVerts: seq[float32]
    clipStack: seq[Rect]
    logicalW, logicalH: float32
    dpiScale: float32

func intersectRect*(a, b: Rect): Rect =
  let x0 = max(a.x, b.x)
  let y0 = max(a.y, b.y)
  let x1 = min(a.x + a.w, b.x + b.w)
  let y1 = min(a.y + a.h, b.y + b.h)
  result = Rect(x: x0, y: y0, w: max(0.0'f32, x1 - x0), h: max(0.0'f32, y1 - y0))

proc compileShader(gl: GlProcs; kind: GlEnum; src: string): GlUint =
  let s = gl.createShader(kind)
  var cSrc = src.cstring
  var lenVal = GlInt(src.len)
  gl.shaderSource(s, 1, addr cSrc, addr lenVal)
  gl.compileShader(s)
  var status: GlInt = 0
  gl.getShaderiv(s, GlCompileStatus, addr status)
  if status == 0:
    var buf = newString(1024)
    var logLen: GlSizei = 0
    gl.getShaderInfoLog(s, 1024, addr logLen, buf.cstring)
    gl.deleteShader(s)
    raise newException(IOError, "GLSL compile error: " & buf[0 ..< int(logLen)])
  result = s

proc linkProgram(gl: GlProcs; vsSrc, fsSrc: string): GlUint =
  let vs = compileShader(gl, GlVertexShader, vsSrc)
  let fs = compileShader(gl, GlFragmentShader, fsSrc)
  let prog = gl.createProgram()
  gl.attachShader(prog, vs)
  gl.attachShader(prog, fs)
  gl.linkProgram(prog)
  gl.deleteShader(vs)
  gl.deleteShader(fs)
  var status: GlInt = 0
  gl.getProgramiv(prog, GlLinkStatus, addr status)
  if status == 0:
    var buf = newString(1024)
    var logLen: GlSizei = 0
    gl.getProgramInfoLog(prog, 1024, addr logLen, buf.cstring)
    gl.deleteProgram(prog)
    raise newException(IOError, "GLSL link error: " & buf[0 ..< int(logLen)])
  result = prog

proc setupAttrib(gl: GlProcs; idx: GlUint; comps, strideFloats, offsetFloats: int) =
  gl.enableVertexAttribArray(idx)
  let strideBytes = GlSizei(strideFloats * sizeof(float32))
  let byteOffset = offsetFloats * sizeof(float32)
  # OpenGL API encodes byte offset into VBO as void* pointer argument.
  gl.vertexAttribPointer(idx, GlInt(comps), GlFloatType, GlFalse, strideBytes,
                         cast[pointer](byteOffset))

proc flushRects(r: GlRenderer) =
  if r.rectVerts.len == 0:
    return
  r.gl.useProgram(r.rectProg)
  r.gl.uniform2f(r.uRectViewport, r.logicalW, r.logicalH)
  r.gl.bindVertexArray(r.rectVao)
  r.gl.bindBuffer(GlArrayBuffer, r.rectVbo)
  r.gl.bufferData(GlArrayBuffer, r.rectVerts.len * sizeof(float32),
                  addr r.rectVerts[0], GlDynamicDraw)
  r.gl.drawArrays(GlTriangles, 0, GlSizei(r.rectVerts.len div RectFloatsPerVert))
  r.rectVerts.setLen(0)

proc flushText(r: GlRenderer) =
  if r.textVerts.len == 0:
    return
  r.gl.useProgram(r.textProg)
  r.gl.uniform2f(r.uTextViewport, r.logicalW, r.logicalH)
  r.gl.uniform1i(r.uTextAtlas, 0)
  r.gl.activeTexture(GlTexture0)
  r.gl.bindTexture(GlTexture2D, r.atlasTex)
  r.gl.bindVertexArray(r.textVao)
  r.gl.bindBuffer(GlArrayBuffer, r.textVbo)
  r.gl.bufferData(GlArrayBuffer, r.textVerts.len * sizeof(float32),
                  addr r.textVerts[0], GlDynamicDraw)
  r.gl.drawArrays(GlTriangles, 0, GlSizei(r.textVerts.len div TextFloatsPerVert))
  r.textVerts.setLen(0)

proc flushAll(r: GlRenderer) {.inline.} =
  r.flushRects()
  r.flushText()

proc applyScissor(r: GlRenderer; rect: Rect) =
  let sx = GlInt(floor(rect.x * r.dpiScale))
  let sy = GlInt(floor((r.logicalH - (rect.y + rect.h)) * r.dpiScale))
  let sw = GlSizei(max(0.0'f32, ceil(rect.w * r.dpiScale)))
  let sh = GlSizei(max(0.0'f32, ceil(rect.h * r.dpiScale)))
  r.gl.enable(GlScissorTest)
  r.gl.scissor(sx, sy, sw, sh)

proc initGlRenderer*(getProc: GlGetProc; font: FontEngine): GlRenderer =
  ## Initializes OpenGL 3.3 Core shaders, dynamic VAOs/VBOs, and R8 glyph atlas.
  let gl = loadGlProcs(getProc)
  let r = GlRenderer(
    gl: gl, font: font,
    rectProg: linkProgram(gl, RectVertSrc, RectFragSrc),
    textProg: linkProgram(gl, TextVertSrc, TextFragSrc),
    rectVerts: newSeqOfCap[float32](1024),
    textVerts: newSeqOfCap[float32](2048),
    clipStack: @[],
    logicalW: 1000.0'f32, logicalH: 700.0'f32, dpiScale: 1.0'f32
  )
  r.uRectViewport = gl.getUniformLocation(r.rectProg, "uViewportSize".cstring)
  r.uTextViewport = gl.getUniformLocation(r.textProg, "uViewportSize".cstring)
  r.uTextAtlas = gl.getUniformLocation(r.textProg, "uAtlas".cstring)

  gl.genVertexArrays(1, addr r.rectVao)
  gl.genBuffers(1, addr r.rectVbo)
  gl.bindVertexArray(r.rectVao)
  gl.bindBuffer(GlArrayBuffer, r.rectVbo)
  setupAttrib(gl, 0, 2, RectFloatsPerVert, 0)
  setupAttrib(gl, 1, 2, RectFloatsPerVert, 2)
  setupAttrib(gl, 2, 2, RectFloatsPerVert, 4)
  setupAttrib(gl, 3, 2, RectFloatsPerVert, 6)
  setupAttrib(gl, 4, 4, RectFloatsPerVert, 8)
  setupAttrib(gl, 5, 4, RectFloatsPerVert, 12)

  gl.genVertexArrays(1, addr r.textVao)
  gl.genBuffers(1, addr r.textVbo)
  gl.bindVertexArray(r.textVao)
  gl.bindBuffer(GlArrayBuffer, r.textVbo)
  setupAttrib(gl, 0, 2, TextFloatsPerVert, 0)
  setupAttrib(gl, 1, 2, TextFloatsPerVert, 2)
  setupAttrib(gl, 2, 4, TextFloatsPerVert, 4)

  gl.genTextures(1, addr r.atlasTex)
  gl.bindTexture(GlTexture2D, r.atlasTex)
  gl.pixelStorei(GlUnpackAlignment, 1)
  gl.texParameteri(GlTexture2D, GlTextureMinFilter, GlLinear)
  gl.texParameteri(GlTexture2D, GlTextureMagFilter, GlLinear)
  gl.texParameteri(GlTexture2D, GlTextureWrapS, GlClampToEdge)
  gl.texParameteri(GlTexture2D, GlTextureWrapT, GlClampToEdge)
  var zeroTex = newSeq[uint8](int(AtlasSize * AtlasSize))
  gl.texImage2D(GlTexture2D, 0, GlR8, AtlasSize, AtlasSize, 0,
                GlRed, GlUnsignedByte, addr zeroTex[0])

  let uploadCb: GlyphUploadProc = proc (x, y, w, h: int32;
                                        pixels: openArray[uint8]) {.gcsafe, raises: [].} =
    if pixels.len > 0:
      r.gl.bindTexture(GlTexture2D, r.atlasTex)
      r.gl.pixelStorei(GlUnpackAlignment, 1)
      r.gl.texSubImage2D(GlTexture2D, 0, x, y, w, h, GlRed, GlUnsignedByte,
                         unsafeAddr pixels[0])
  let clearCb: AtlasClearProc = proc () {.gcsafe, raises: [].} =
    r.flushText()
    var blank = newSeq[uint8](int(AtlasSize * AtlasSize))
    r.gl.bindTexture(GlTexture2D, r.atlasTex)
    r.gl.texImage2D(GlTexture2D, 0, GlR8, AtlasSize, AtlasSize, 0,
                    GlRed, GlUnsignedByte, addr blank[0])
  r.font.setAtlasCallbacks(uploadCb, clearCb)
  result = r

proc pushRectVert(r: GlRenderer; px, py, lx, ly, hw, hh, rad, bw: float32;
                  fc, bc: array[4, float32]) {.inline.} =
  r.rectVerts.add([px, py, lx, ly, hw, hh, rad, bw,
                   fc[0], fc[1], fc[2], fc[3], bc[0], bc[1], bc[2], bc[3]])

proc emitRectCmd(r: GlRenderer; rect: Rect; fillColor, borderColor: Color;
                 borderWidth, radius: float32) =
  if rect.w <= 0.0'f32 or rect.h <= 0.0'f32:
    return
  r.flushText()
  let hw = rect.w * 0.5'f32
  let hh = rect.h * 0.5'f32
  const pad = 1.0'f32
  let x0 = rect.x - pad; let y0 = rect.y - pad
  let x1 = rect.x + rect.w + pad; let y1 = rect.y + rect.h + pad
  let lx0 = -hw - pad; let lx1 = hw + pad
  let ly0 = -hh - pad; let ly1 = hh + pad
  let fc = [float32(fillColor.r) / 255.0'f32, float32(fillColor.g) / 255.0'f32,
            float32(fillColor.b) / 255.0'f32, float32(fillColor.a) / 255.0'f32]
  let bc = [float32(borderColor.r) / 255.0'f32, float32(borderColor.g) / 255.0'f32,
            float32(borderColor.b) / 255.0'f32, float32(borderColor.a) / 255.0'f32]
  r.pushRectVert(x0, y0, lx0, ly0, hw, hh, radius, borderWidth, fc, bc)
  r.pushRectVert(x1, y0, lx1, ly0, hw, hh, radius, borderWidth, fc, bc)
  r.pushRectVert(x1, y1, lx1, ly1, hw, hh, radius, borderWidth, fc, bc)
  r.pushRectVert(x0, y0, lx0, ly0, hw, hh, radius, borderWidth, fc, bc)
  r.pushRectVert(x1, y1, lx1, ly1, hw, hh, radius, borderWidth, fc, bc)
  r.pushRectVert(x0, y1, lx0, ly1, hw, hh, radius, borderWidth, fc, bc)

proc pushTextVert(r: GlRenderer; px, py, u, v: float32; col: array[4, float32]) {.inline.} =
  r.textVerts.add([px, py, u, v, col[0], col[1], col[2], col[3]])

proc emitTextCmd(r: GlRenderer; x, y, lineHeight: float32; text: string;
                 fontSize: float32; fontWeight: int32; color: Color) =
  if text.len == 0:
    return
  r.flushRects()
  let (asc, desc) = r.font.getVerticalMetrics(fontSize, fontWeight)
  let baselineY = y + (lineHeight - (asc - desc)) * 0.5'f32 + asc
  let col = [float32(color.r) / 255.0'f32, float32(color.g) / 255.0'f32,
             float32(color.b) / 255.0'f32, float32(color.a) / 255.0'f32]
  var penX = x
  var prevCp = 0'i32
  var hasPrev = false
  for rune in runes(text):
    let cp = int32(rune)
    if hasPrev:
      penX += r.font.getKernLogical(prevCp, cp, fontSize, fontWeight)
    let g = r.font.ensureGlyph(cp, fontSize, fontWeight, r.dpiScale)
    if g.bmpW > 0'i32 and g.bmpH > 0'i32:
      let gx = penX + float32(g.offX) / r.dpiScale
      let gy = baselineY + float32(g.offY) / r.dpiScale
      let gw = float32(g.bmpW) / r.dpiScale
      let gh = float32(g.bmpH) / r.dpiScale
      r.pushTextVert(gx, gy, g.u0, g.v0, col)
      r.pushTextVert(gx + gw, gy, g.u1, g.v0, col)
      r.pushTextVert(gx + gw, gy + gh, g.u1, g.v1, col)
      r.pushTextVert(gx, gy, g.u0, g.v0, col)
      r.pushTextVert(gx + gw, gy + gh, g.u1, g.v1, col)
      r.pushTextVert(gx, gy + gh, g.u0, g.v1, col)
    penX += g.advanceLogical
    prevCp = cp
    hasPrev = true

proc renderFrame*(r: GlRenderer; logicalW, logicalH, drawableW, drawableH: int32;
                  clearColor: Color; cmds: openArray[DrawCmd]) =
  ## Renders one complete painter's-order frame via OpenGL 3.3 Core.
  r.logicalW = max(1.0'f32, float32(logicalW))
  r.logicalH = max(1.0'f32, float32(logicalH))
  r.dpiScale = max(0.5'f32, float32(drawableW) / r.logicalW)
  r.clipStack.setLen(0)

  r.gl.viewport(0, 0, drawableW, drawableH)
  r.gl.disable(GlScissorTest)
  r.gl.clearColor(float32(clearColor.r) / 255.0'f32,
                  float32(clearColor.g) / 255.0'f32,
                  float32(clearColor.b) / 255.0'f32,
                  float32(clearColor.a) / 255.0'f32)
  r.gl.clear(GlColorBufferBit)
  r.gl.enable(GlBlend)
  r.gl.blendFunc(GlSrcAlpha, GlOneMinusSrcAlpha)

  for cmd in cmds:
    case cmd.kind
    of cmdRect:
      r.emitRectCmd(cmd.rect, cmd.fillColor, cmd.borderColor,
                    cmd.borderWidth, cmd.radius)
    of cmdText:
      r.emitTextCmd(cmd.x, cmd.y, cmd.lineHeight, cmd.text,
                    cmd.fontSize, cmd.fontWeight, cmd.color)
    of cmdClipPush:
      r.flushAll()
      let eff = if r.clipStack.len == 0: cmd.clipRect
                else: intersectRect(r.clipStack[^1], cmd.clipRect)
      r.clipStack.add(eff)
      r.applyScissor(eff)
    of cmdClipPop:
      r.flushAll()
      if r.clipStack.len > 0:
        discard r.clipStack.pop()
      if r.clipStack.len == 0:
        r.gl.disable(GlScissorTest)
      else:
        r.applyScissor(r.clipStack[^1])

  r.flushAll()
  if r.clipStack.len > 0:
    r.clipStack.setLen(0)
    r.gl.disable(GlScissorTest)

proc destroy*(r: GlRenderer) =
  if r == nil:
    return
  r.gl.deleteTextures(1, addr r.atlasTex)
  r.gl.deleteBuffers(1, addr r.rectVbo)
  r.gl.deleteVertexArrays(1, addr r.rectVao)
  r.gl.deleteBuffers(1, addr r.textVbo)
  r.gl.deleteVertexArrays(1, addr r.textVao)
  r.gl.deleteProgram(r.rectProg)
  r.gl.deleteProgram(r.textProg)

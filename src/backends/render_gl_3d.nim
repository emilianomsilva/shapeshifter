## OpenGL 3.3 Core 3D Renderer: Blinn-Phong + PBR terms, directional shadow
## mapping (depth FBO + 3x3 PCF), and 4x MSAA offscreen resolve (Phase 20).
## Layer 3 (backends): imports contracts/* and sibling backend modules ONLY
## (zero src/core/ imports). BE-06: optional shared target FBO + linear-light
## pipeline (uLinear) let 3D composite in the same sRGB frame as 2D (no
## double-encoding; see renderScene3D).
## Light-space matrix math is duplicated locally (ortho/lookAt) because the
## audit forbids backends importing src/core; keep formulas in sync with
## src/core/math3d.nim + scene3d.lightViewProjMatrix.

import std/math
import contracts/[geometry, scene_types]
import ./[gl_loader, gl_shaders3d, render_gl_types, visual_math]

const
  ShadowMapSize = 1024
  MsaaSamples = 4

type
  Gl3DRenderer* = ref object
    gl*: GlProcs
    prog*, vao*, vbo*, ebo*: GlUint
    depthProg*: GlUint
    shadowFbo*, shadowTex*: GlUint
    shadowOk*: bool
    msaaFbo*, msaaColorRbo*, msaaDepthRbo*: GlUint
    msaaW*, msaaH*: int32
    msaaFailW*, msaaFailH*: int32
    msaaSrgb*: bool
    uMvp, uModel, uLightDir, uCamPos, uBaseCol, uSpecCol, uLightCol, uAmbCol: GlInt
    uAmb, uDiff, uSpec, uShine, uMetallic, uRoughness, uReceive, uShadowEnabled: GlInt
    uLinear: GlInt
    uLightVP, uShadowMap: GlInt
    uDepthLightVP, uDepthModel: GlInt
    idxOffsets: seq[int]
    vertStaging: seq[Vertex3D]
    idxStaging: seq[uint32]


proc initGl3DRenderer*(getProc: GlGetProc): Gl3DRenderer =
  let gl = loadGlProcs(getProc)
  let prog = linkGlProgram(gl, Vert3DSrc, Frag3DSrc)
  var depthProg: GlUint = 0
  try:
    depthProg = linkGlProgram(gl, DepthVertSrc, DepthFragSrc)
  except CatchableError as e:
    gl.deletePrograms([prog])
    raise e

  var vao, vbo, ebo: GlUint = 0
  gl.genVertexArrays(1, addr vao); gl.genBuffers(1, addr vbo); gl.genBuffers(1, addr ebo)
  gl.bindVertexArray(vao); gl.bindBuffer(GlArrayBuffer, vbo)
  let stride = GlSizei(sizeof(Vertex3D))
  gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, GlFloatType, GlFalse, stride, nil)
  gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 3, GlFloatType, GlFalse, stride, cast[pointer](3 * sizeof(float32)))
  gl.enableVertexAttribArray(2); gl.vertexAttribPointer(2, 2, GlFloatType, GlFalse, stride, cast[pointer](6 * sizeof(float32)))

  # Shadow depth texture + FBO (1024x1024, depth attachment only).
  var shadowTex, shadowFbo: GlUint = 0
  gl.genTextures(1, addr shadowTex); gl.bindTexture(GlTexture2D, shadowTex)
  gl.texImage2D(GlTexture2D, 0, GlDepthComponent24, ShadowMapSize, ShadowMapSize, 0,
                GlDepthComponent, GlFloatType, nil)
  gl.texParameteri(GlTexture2D, GlTextureMinFilter, GlNearest)
  gl.texParameteri(GlTexture2D, GlTextureMagFilter, GlNearest)
  gl.texParameteri(GlTexture2D, GlTextureWrapS, GlClampToEdge)
  gl.texParameteri(GlTexture2D, GlTextureWrapT, GlClampToEdge)
  gl.genFramebuffers(1, addr shadowFbo); gl.bindFramebuffer(GlFramebuffer, shadowFbo)
  gl.framebufferTexture2D(GlFramebuffer, GlDepthAttachment, GlTexture2D, shadowTex, 0)
  gl.drawBuffer(GlNone); gl.readBuffer(GlNone)
  let shadowOk = gl.checkFramebufferStatus(GlFramebuffer) == GlFramebufferComplete
  gl.bindFramebuffer(GlFramebuffer, 0)

  result = Gl3DRenderer(
    gl: gl, prog: prog, vao: vao, vbo: vbo, ebo: ebo,
    depthProg: depthProg, shadowFbo: shadowFbo, shadowTex: shadowTex, shadowOk: shadowOk,
    uMvp: gl.getUniformLocation(prog, "uMvp".cstring),
    uModel: gl.getUniformLocation(prog, "uModel".cstring),
    uLightDir: gl.getUniformLocation(prog, "uLightDir".cstring),
    uCamPos: gl.getUniformLocation(prog, "uCamPos".cstring),
    uBaseCol: gl.getUniformLocation(prog, "uBaseCol".cstring),
    uSpecCol: gl.getUniformLocation(prog, "uSpecCol".cstring),
    uLightCol: gl.getUniformLocation(prog, "uLightCol".cstring),
    uAmbCol: gl.getUniformLocation(prog, "uAmbCol".cstring),
    uAmb: gl.getUniformLocation(prog, "uAmb".cstring),
    uDiff: gl.getUniformLocation(prog, "uDiff".cstring),
    uSpec: gl.getUniformLocation(prog, "uSpec".cstring),
    uShine: gl.getUniformLocation(prog, "uShine".cstring),
    uMetallic: gl.getUniformLocation(prog, "uMetallic".cstring),
    uRoughness: gl.getUniformLocation(prog, "uRoughness".cstring),
    uReceive: gl.getUniformLocation(prog, "uReceive".cstring),
    uShadowEnabled: gl.getUniformLocation(prog, "uShadowEnabled".cstring),
    uLinear: gl.getUniformLocation(prog, "uLinear".cstring),
    uLightVP: gl.getUniformLocation(prog, "uLightVP".cstring),
    uShadowMap: gl.getUniformLocation(prog, "uShadowMap".cstring),
    uDepthLightVP: gl.getUniformLocation(depthProg, "uLightVP".cstring),
    uDepthModel: gl.getUniformLocation(depthProg, "uModel".cstring)
  )

proc packAndUploadFrame(r: Gl3DRenderer; frame: Scene3DFrame) =
  ## Packs all mesh draws into one shared VBO/EBO upload per frame; shadow and
  ## main passes then draw index sub-ranges without re-uploading geometry.
  r.vertStaging.setLen(0)
  r.idxStaging.setLen(0)
  r.idxOffsets.setLen(frame.draws.len)
  for di, d in frame.draws:
    r.idxOffsets[di] = r.idxStaging.len
    if d.verts.len == 0 or d.indices.len == 0: continue
    let base = uint32(r.vertStaging.len)
    r.vertStaging.add(d.verts)
    for idx in d.indices: r.idxStaging.add(idx + base)
  if r.vertStaging.len == 0 or r.idxStaging.len == 0: return
  r.gl.bindVertexArray(r.vao)
  r.gl.bindBuffer(GlArrayBuffer, r.vbo)
  let vBytes = r.vertStaging.len * sizeof(Vertex3D)
  if r.gl.bufferSubData != nil:
    r.gl.bufferData(GlArrayBuffer, vBytes, nil, GlDynamicDraw)
    r.gl.bufferSubData(GlArrayBuffer, 0, vBytes, addr r.vertStaging[0])
  else:
    r.gl.bufferData(GlArrayBuffer, vBytes, addr r.vertStaging[0], GlDynamicDraw)
  r.gl.bindBuffer(GlElementArrayBuffer, r.ebo)
  let iBytes = r.idxStaging.len * sizeof(uint32)
  if r.gl.bufferSubData != nil:
    r.gl.bufferData(GlElementArrayBuffer, iBytes, nil, GlDynamicDraw)
    r.gl.bufferSubData(GlElementArrayBuffer, 0, iBytes, addr r.idxStaging[0])
  else:
    r.gl.bufferData(GlElementArrayBuffer, iBytes, addr r.idxStaging[0], GlDynamicDraw)

proc renderShadowDepth(r: Gl3DRenderer; frame: Scene3DFrame; targetFbo: GlUint) =
  if not r.shadowOk: return
  r.gl.bindFramebuffer(GlFramebuffer, r.shadowFbo)
  r.gl.drawBuffer(GlNone); r.gl.readBuffer(GlNone)
  r.gl.disable(GlScissorTest)
  r.gl.polygonMode(GlFrontAndBack, GlFillMode)
  r.gl.viewport(0, 0, ShadowMapSize, ShadowMapSize)
  r.gl.clear(GlDepthBufferBit)
  r.gl.enable(GlDepthTest)
  r.gl.useProgram(r.depthProg)
  var lvp = frame.lightVP
  r.gl.uniformMatrix4fv(r.uDepthLightVP, 1, GlFalse, addr lvp.m[0])
  r.gl.bindVertexArray(r.vao)
  for di, d in frame.draws:
    if d.verts.len == 0 or d.indices.len == 0 or not d.castShadow: continue
    if d.material.wireframe: continue # wireframe casters skipped (documented)
    var mdl = d.model
    r.gl.uniformMatrix4fv(r.uDepthModel, 1, GlFalse, addr mdl.m[0])
    let offBytes = cast[pointer](r.idxOffsets[di] * sizeof(uint32))
    r.gl.drawElements(GlTriangles, GlSizei(d.indices.len), GlUnsignedInt, offBytes)
  r.gl.bindFramebuffer(GlFramebuffer, targetFbo)

proc ensureMsaa(r: Gl3DRenderer; w, h: int32; linearOn: bool): bool =
  ## Lazily (re)creates the 4x multisample FBO at the viewport pixel size.
  ## Linear pipeline uses an sRGB renderbuffer so hardware encodes shader
  ## linear output on write and the resolve copies sRGB->sRGB into the target.
  if w <= 0 or h <= 0: return false
  if r.msaaFbo != 0'u32 and r.msaaW == w and r.msaaH == h and r.msaaSrgb == linearOn:
    return true
  if r.msaaFailW == w and r.msaaFailH == h: return false # don't churn failed sizes per frame
  if r.msaaFbo != 0'u32: r.gl.deleteFramebuffers(1, addr r.msaaFbo)
  if r.msaaColorRbo != 0'u32: r.gl.deleteRenderbuffers(1, addr r.msaaColorRbo)
  if r.msaaDepthRbo != 0'u32: r.gl.deleteRenderbuffers(1, addr r.msaaDepthRbo)
  r.msaaFbo = 0; r.msaaColorRbo = 0; r.msaaDepthRbo = 0; r.msaaW = 0; r.msaaH = 0
  var fbo, crbo, drbo: GlUint = 0
  r.gl.genFramebuffers(1, addr fbo); r.gl.bindFramebuffer(GlFramebuffer, fbo)
  r.gl.genRenderbuffers(1, addr crbo); r.gl.bindRenderbuffer(GlRenderbuffer, crbo)
  let colorFmt: GlInt = if linearOn: GlSrgb8Alpha8 else: GlRgba8
  r.gl.renderbufferStorageMultisample(GlRenderbuffer, MsaaSamples, colorFmt, w, h)
  r.gl.framebufferRenderbuffer(GlFramebuffer, GlColorAttachment0, GlRenderbuffer, crbo)
  r.gl.genRenderbuffers(1, addr drbo); r.gl.bindRenderbuffer(GlRenderbuffer, drbo)
  r.gl.renderbufferStorageMultisample(GlRenderbuffer, MsaaSamples, GlDepthComponent24, w, h)
  r.gl.framebufferRenderbuffer(GlFramebuffer, GlDepthAttachment, GlRenderbuffer, drbo)
  let complete = r.gl.checkFramebufferStatus(GlFramebuffer) == GlFramebufferComplete
  r.gl.bindFramebuffer(GlFramebuffer, 0)
  if complete:
    r.msaaFbo = fbo; r.msaaColorRbo = crbo; r.msaaDepthRbo = drbo
    r.msaaW = w; r.msaaH = h; r.msaaSrgb = linearOn
    result = true
  else:
    r.msaaFailW = w; r.msaaFailH = h
    r.gl.deleteFramebuffers(1, addr fbo)
    r.gl.deleteRenderbuffers(1, addr crbo)
    r.gl.deleteRenderbuffers(1, addr drbo)

proc renderScene3D*(r: Gl3DRenderer; frame: Scene3DFrame; logicalW, logicalH, drawableW, drawableH: int32;
                    vpRect: Rect; targetFbo: GlUint = 0'u32; linearOn = false) =
  ## Renders a Three.js-style 3D Scene inside vpRect using hardware GL depth testing,
  ## directional shadow mapping, and a 4x MSAA resolve when the FBO is complete.
  ## BE-05/BE-06 render target: integrated callers pass the GlRenderer frame target
  ## (renderTargetFbo: the sRGB surface FBO under encodeFinal) and linearOn matching
  ## the 2D pipeline, so 3D composites into the same linear frame before the single
  ## final encode blit and colors are linearized exactly once (no double-encoding).
  if r == nil or vpRect.w <= 1.0'f32 or vpRect.h <= 1.0'f32: return
  let sx = max(1.0'f32, float32(drawableW) / max(1.0'f32, float32(logicalW)))
  let sy = max(1.0'f32, float32(drawableH) / max(1.0'f32, float32(logicalH)))
  let gx = GlInt(floor(vpRect.x * sx))
  let gy = GlInt(floor((float32(logicalH) - (vpRect.y + vpRect.h)) * sy))
  let gw = GlSizei(max(1'i32, int32(ceil(vpRect.w * sx))))
  let gh = GlSizei(max(1'i32, int32(ceil(vpRect.h * sy))))

  r.packAndUploadFrame(frame)
  if frame.hasShadow and r.shadowOk:
    r.renderShadowDepth(frame, targetFbo)

  let useMsaa = r.ensureMsaa(int32(gw), int32(gh), linearOn)
  if useMsaa:
    r.gl.bindFramebuffer(GlFramebuffer, r.msaaFbo)
    r.gl.enable(GlScissorTest); r.gl.scissor(0, 0, gw, gh)
    r.gl.viewport(0, 0, gw, gh)
  else:
    r.gl.bindFramebuffer(GlFramebuffer, targetFbo)
    r.gl.enable(GlScissorTest); r.gl.scissor(gx, gy, gw, gh)
    r.gl.viewport(gx, gy, gw, gh)
  let cc = if linearOn: linearColorF4(frame.clearColor) else: colorF4(frame.clearColor)
  r.gl.clearColor(cc[0], cc[1], cc[2], cc[3])
  r.gl.clear(GlColorBufferBit or GlDepthBufferBit)
  r.gl.enable(GlDepthTest)
  r.gl.disable(GlBlend) # opaque 3D pass: never inherit 2D blend state (audit fix)

  r.gl.useProgram(r.prog)
  r.gl.uniform1f(r.uLinear, if linearOn: 1.0'f32 else: 0.0'f32)
  r.gl.uniform3f(r.uLightDir, frame.light.dx, frame.light.dy, frame.light.dz)
  r.gl.uniform3f(r.uCamPos, frame.camPos.x, frame.camPos.y, frame.camPos.z)
  var lvp = frame.lightVP
  r.gl.uniformMatrix4fv(r.uLightVP, 1, GlFalse, addr lvp.m[0])
  r.gl.uniform1f(r.uShadowEnabled, if frame.hasShadow and r.shadowOk: 1.0'f32 else: 0.0'f32)
  r.gl.activeTexture(GlTexture1); r.gl.bindTexture(GlTexture2D, r.shadowTex)
  r.gl.uniform1i(r.uShadowMap, 1)
  let lc = colorF4(if frame.light.color.a > 0'u8: frame.light.color else: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))
  let ac = colorF4(if frame.ambientColor.a > 0'u8: frame.ambientColor else: frame.clearColor)
  r.gl.uniform4f(r.uLightCol, lc[0], lc[1], lc[2], lc[3])
  r.gl.uniform4f(r.uAmbCol, ac[0], ac[1], ac[2], ac[3])
  r.gl.bindVertexArray(r.vao)
  for di, d in frame.draws:
    if d.verts.len == 0 or d.indices.len == 0: continue
    var mvp = d.mvp; var mdl = d.model
    r.gl.uniformMatrix4fv(r.uMvp, 1, GlFalse, addr mvp.m[0])
    r.gl.uniformMatrix4fv(r.uModel, 1, GlFalse, addr mdl.m[0])
    let bc = colorF4(d.material.baseColor); let sc = colorF4(d.material.specularColor)
    r.gl.uniform4f(r.uBaseCol, bc[0], bc[1], bc[2], bc[3])
    r.gl.uniform4f(r.uSpecCol, sc[0], sc[1], sc[2], sc[3])
    r.gl.uniform1f(r.uAmb, d.material.ambientStrength)
    r.gl.uniform1f(r.uDiff, d.material.diffuseStrength * max(0.0'f32, frame.light.intensity))
    r.gl.uniform1f(r.uSpec, d.material.specularStrength)
    r.gl.uniform1f(r.uShine, d.material.shininess)
    r.gl.uniform1f(r.uMetallic, d.material.metallic)
    r.gl.uniform1f(r.uRoughness, d.material.roughness)
    r.gl.uniform1f(r.uReceive, if d.receiveShadow: 1.0'f32 else: 0.0'f32)
    r.gl.polygonMode(GlFrontAndBack, if d.material.wireframe: GlLineMode else: GlFillMode)
    let offBytes = cast[pointer](r.idxOffsets[di] * sizeof(uint32))
    r.gl.drawElements(GlTriangles, GlSizei(d.indices.len), GlUnsignedInt, offBytes)

  r.gl.polygonMode(GlFrontAndBack, GlFillMode)
  r.gl.disable(GlDepthTest)
  r.gl.disable(GlScissorTest)
  if useMsaa:
    r.gl.bindFramebuffer(GlReadFramebuffer, r.msaaFbo)
    r.gl.bindFramebuffer(GlDrawFramebuffer, targetFbo)
    r.gl.blitFramebuffer(GlInt(0), GlInt(0), GlInt(gw), GlInt(gh), gx, gy,
                         GlInt(int32(gx) + int32(gw)), GlInt(int32(gy) + int32(gh)),
                         GlColorBufferBit, GlEnum(GlNearest))
  r.gl.bindFramebuffer(GlFramebuffer, targetFbo)
  r.gl.viewport(0, 0, drawableW, drawableH)

proc destroy*(r: Gl3DRenderer) =
  if r == nil: return
  if r.msaaFbo != 0'u32: r.gl.deleteFramebuffers(1, addr r.msaaFbo)
  if r.msaaColorRbo != 0'u32: r.gl.deleteRenderbuffers(1, addr r.msaaColorRbo)
  if r.msaaDepthRbo != 0'u32: r.gl.deleteRenderbuffers(1, addr r.msaaDepthRbo)
  if r.shadowFbo != 0'u32: r.gl.deleteFramebuffers(1, addr r.shadowFbo)
  if r.shadowTex != 0'u32: r.gl.deleteTextures(1, addr r.shadowTex)
  if r.ebo != 0'u32: r.gl.deleteBuffers(1, addr r.ebo)
  if r.vbo != 0'u32: r.gl.deleteBuffers(1, addr r.vbo)
  if r.vao != 0'u32: r.gl.deleteVertexArrays(1, addr r.vao)
  if r.prog != 0'u32: r.gl.deleteProgram(r.prog)
  if r.depthProg != 0'u32: r.gl.deleteProgram(r.depthProg)
  r.msaaFbo = 0'u32; r.msaaColorRbo = 0'u32; r.msaaDepthRbo = 0'u32
  r.shadowFbo = 0'u32; r.shadowTex = 0'u32
  r.ebo = 0'u32; r.vbo = 0'u32; r.vao = 0'u32
  r.prog = 0'u32; r.depthProg = 0'u32

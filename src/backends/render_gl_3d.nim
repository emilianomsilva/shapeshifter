## OpenGL 3.3 Core 3D Renderer: Blinn-Phong + PBR terms, directional shadow
## mapping (depth FBO + 3x3 PCF), and 4x MSAA offscreen resolve (Phase 20).
## Layer 3 (backends): imports contracts/* and gl_loader ONLY (zero src/core/ imports).
## Light-space matrix math is duplicated locally (ortho/lookAt) because the
## audit forbids backends importing src/core; keep formulas in sync with
## src/core/math3d.nim + scene3d.lightViewProjMatrix.

import std/math
import contracts/[geometry, scene_types]
import ./[gl_loader, visual_math]

const
  Vert3DSrc = """
#version 330 core
layout(location = 0) in vec3 aPos;
layout(location = 1) in vec3 aNormal;
layout(location = 2) in vec2 aUv;
uniform mat4 uMvp;
uniform mat4 uModel;
uniform mat4 uLightVP;
out vec3 vWorldPos;
out vec3 vWorldNorm;
out vec2 vUv;
out vec4 vLightPos;
void main() {
  vec4 wp = uModel * vec4(aPos, 1.0);
  vWorldPos = wp.xyz;
  vWorldNorm = normalize(transpose(inverse(mat3(uModel))) * aNormal);
  vUv = aUv;
  vLightPos = uLightVP * wp;
  gl_Position = uMvp * vec4(aPos, 1.0);
}
"""

  Frag3DSrc = """
#version 330 core
in vec3 vWorldPos;
in vec3 vWorldNorm;
in vec2 vUv;
in vec4 vLightPos;
uniform vec3 uLightDir;
uniform vec3 uCamPos;
uniform vec4 uBaseCol;
uniform vec4 uSpecCol;
uniform vec4 uLightCol;
uniform vec4 uAmbCol;
uniform float uAmb;
uniform float uDiff;
uniform float uSpec;
uniform float uShine;
uniform float uMetallic;
uniform float uRoughness;
uniform float uReceive;
uniform float uShadowEnabled;
uniform sampler2D uShadowMap;
out vec4 FragColor;
float shadowFactor(vec3 proj) {
  vec2 uv = proj.xy * 0.5 + 0.5;
  float depth = proj.z * 0.5 + 0.5;
  if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0 || depth > 1.0) return 1.0;
  vec2 texel = 1.0 / vec2(textureSize(uShadowMap, 0));
  float sum = 0.0;
  for (int x = -1; x <= 1; x++) {
    for (int y = -1; y <= 1; y++) {
      float sd = texture(uShadowMap, uv + vec2(float(x), float(y)) * texel).r;
      sum += (depth - 0.003 <= sd) ? 1.0 : 0.0;
    }
  }
  return sum / 9.0;
}
void main() {
  vec3 n = normalize(vWorldNorm);
  vec3 l = normalize(-uLightDir);
  vec3 v = normalize(uCamPos - vWorldPos);
  vec3 h = normalize(l + v);
  float metal = clamp(uMetallic, 0.0, 1.0);
  float rough = clamp(uRoughness, 0.0, 1.0);
  float shadow = 1.0;
  if (uShadowEnabled > 0.5 && uReceive > 0.5) {
    vec3 proj = vLightPos.xyz / max(vLightPos.w, 0.00001);
    shadow = shadowFactor(proj);
  }
  float diff = max(dot(n, l), 0.0) * uDiff * (1.0 - metal * 0.75) * shadow;
  float hemi = max(0.0, n.y * 0.5 + 0.5) * 0.14;
  float rim = pow(1.0 - max(dot(n, v), 0.0), 3.0) * 0.22 * clamp(1.0 - max(uAmbCol.r, 0.25), 0.15, 1.0);
  float shine = max(uShine * (1.0 - rough * 0.85) + rough * 2.0, 1.0);
  float spec = pow(max(dot(n, h), 0.0), shine) * uSpec * (1.0 - rough * 0.6) * shadow;
  vec3 specCol = mix(uSpecCol.rgb, uBaseCol.rgb, metal);
  vec3 ambTint = mix(vec3(1.0), uAmbCol.rgb, 0.35);
  vec3 rgb = uBaseCol.rgb * (uAmb * ambTint + diff * uLightCol.rgb + hemi) + specCol * uLightCol.rgb * (spec + rim * 0.35);
  FragColor = vec4(clamp(rgb, 0.0, 1.0), uBaseCol.a);
}
"""

  DepthVertSrc = """
#version 330 core
layout(location = 0) in vec3 aPos;
uniform mat4 uLightVP;
uniform mat4 uModel;
void main() {
  gl_Position = uLightVP * uModel * vec4(aPos, 1.0);
}
"""

  DepthFragSrc = """
#version 330 core
layout(location = 0) out float o;
void main() { o = 1.0; }
"""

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
    uMvp, uModel, uLightDir, uCamPos, uBaseCol, uSpecCol, uLightCol, uAmbCol: GlInt
    uAmb, uDiff, uSpec, uShine, uMetallic, uRoughness, uReceive, uShadowEnabled: GlInt
    uLightVP, uShadowMap: GlInt
    uDepthLightVP, uDepthModel: GlInt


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
    uLightVP: gl.getUniformLocation(prog, "uLightVP".cstring),
    uShadowMap: gl.getUniformLocation(prog, "uShadowMap".cstring),
    uDepthLightVP: gl.getUniformLocation(depthProg, "uLightVP".cstring),
    uDepthModel: gl.getUniformLocation(depthProg, "uModel".cstring)
  )

proc uploadDraw(r: Gl3DRenderer; d: MeshDrawCmd3D) =
  r.gl.bindBuffer(GlArrayBuffer, r.vbo)
  r.gl.bufferData(GlArrayBuffer, d.verts.len * sizeof(Vertex3D), unsafeAddr d.verts[0], GlDynamicDraw)
  r.gl.bindBuffer(GlElementArrayBuffer, r.ebo)
  r.gl.bufferData(GlElementArrayBuffer, d.indices.len * sizeof(uint32), unsafeAddr d.indices[0], GlDynamicDraw)

proc renderShadowDepth(r: Gl3DRenderer; frame: Scene3DFrame) =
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
  for d in frame.draws:
    if d.verts.len == 0 or d.indices.len == 0 or not d.castShadow: continue
    if d.material.wireframe: continue # wireframe casters skipped (documented)
    var mdl = d.model
    r.gl.uniformMatrix4fv(r.uDepthModel, 1, GlFalse, addr mdl.m[0])
    r.uploadDraw(d)
    r.gl.drawElements(GlTriangles, GlSizei(d.indices.len), GlUnsignedInt, nil)
  r.gl.bindFramebuffer(GlFramebuffer, 0)

proc ensureMsaa(r: Gl3DRenderer; w, h: int32): bool =
  ## Lazily (re)creates the 4x multisample FBO at the viewport pixel size.
  if w <= 0 or h <= 0: return false
  if r.msaaFbo != 0'u32 and r.msaaW == w and r.msaaH == h: return true
  if r.msaaFailW == w and r.msaaFailH == h: return false # don't churn failed sizes per frame
  if r.msaaFbo != 0'u32: r.gl.deleteFramebuffers(1, addr r.msaaFbo)
  if r.msaaColorRbo != 0'u32: r.gl.deleteRenderbuffers(1, addr r.msaaColorRbo)
  if r.msaaDepthRbo != 0'u32: r.gl.deleteRenderbuffers(1, addr r.msaaDepthRbo)
  r.msaaFbo = 0; r.msaaColorRbo = 0; r.msaaDepthRbo = 0; r.msaaW = 0; r.msaaH = 0
  var fbo, crbo, drbo: GlUint = 0
  r.gl.genFramebuffers(1, addr fbo); r.gl.bindFramebuffer(GlFramebuffer, fbo)
  r.gl.genRenderbuffers(1, addr crbo); r.gl.bindRenderbuffer(GlRenderbuffer, crbo)
  r.gl.renderbufferStorageMultisample(GlRenderbuffer, MsaaSamples, GlRgba8, w, h)
  r.gl.framebufferRenderbuffer(GlFramebuffer, GlColorAttachment0, GlRenderbuffer, crbo)
  r.gl.genRenderbuffers(1, addr drbo); r.gl.bindRenderbuffer(GlRenderbuffer, drbo)
  r.gl.renderbufferStorageMultisample(GlRenderbuffer, MsaaSamples, GlDepthComponent24, w, h)
  r.gl.framebufferRenderbuffer(GlFramebuffer, GlDepthAttachment, GlRenderbuffer, drbo)
  let complete = r.gl.checkFramebufferStatus(GlFramebuffer) == GlFramebufferComplete
  r.gl.bindFramebuffer(GlFramebuffer, 0)
  if complete:
    r.msaaFbo = fbo; r.msaaColorRbo = crbo; r.msaaDepthRbo = drbo
    r.msaaW = w; r.msaaH = h
    result = true
  else:
    r.msaaFailW = w; r.msaaFailH = h
    r.gl.deleteFramebuffers(1, addr fbo)
    r.gl.deleteRenderbuffers(1, addr crbo)
    r.gl.deleteRenderbuffers(1, addr drbo)

proc renderScene3D*(r: Gl3DRenderer; frame: Scene3DFrame; logicalW, logicalH, drawableW, drawableH: int32;
                    vpRect: Rect) =
  ## Renders a Three.js-style 3D Scene inside vpRect using hardware GL depth testing,
  ## directional shadow mapping, and a 4x MSAA resolve when the FBO is complete.
  if r == nil or vpRect.w <= 1.0'f32 or vpRect.h <= 1.0'f32: return
  let sx = max(1.0'f32, float32(drawableW) / max(1.0'f32, float32(logicalW)))
  let sy = max(1.0'f32, float32(drawableH) / max(1.0'f32, float32(logicalH)))
  let gx = GlInt(floor(vpRect.x * sx))
  let gy = GlInt(floor((float32(logicalH) - (vpRect.y + vpRect.h)) * sy))
  let gw = GlSizei(max(1'i32, int32(ceil(vpRect.w * sx))))
  let gh = GlSizei(max(1'i32, int32(ceil(vpRect.h * sy))))

  if frame.hasShadow and r.shadowOk:
    r.renderShadowDepth(frame)

  let useMsaa = r.ensureMsaa(int32(gw), int32(gh))
  if useMsaa:
    r.gl.bindFramebuffer(GlFramebuffer, r.msaaFbo)
    r.gl.enable(GlScissorTest); r.gl.scissor(0, 0, gw, gh)
    r.gl.viewport(0, 0, gw, gh)
  else:
    r.gl.enable(GlScissorTest); r.gl.scissor(gx, gy, gw, gh)
    r.gl.viewport(gx, gy, gw, gh)
  let cc = colorF4(frame.clearColor)
  r.gl.clearColor(cc[0], cc[1], cc[2], cc[3])
  r.gl.clear(GlColorBufferBit or GlDepthBufferBit)
  r.gl.enable(GlDepthTest)
  r.gl.disable(GlBlend) # opaque 3D pass: never inherit 2D blend state (audit fix)

  r.gl.useProgram(r.prog)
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
  for d in frame.draws:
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
    r.uploadDraw(d)
    r.gl.drawElements(GlTriangles, GlSizei(d.indices.len), GlUnsignedInt, nil)

  r.gl.polygonMode(GlFrontAndBack, GlFillMode)
  r.gl.disable(GlDepthTest)
  r.gl.disable(GlScissorTest)
  if useMsaa:
    r.gl.bindFramebuffer(GlReadFramebuffer, r.msaaFbo)
    r.gl.bindFramebuffer(GlDrawFramebuffer, 0)
    r.gl.blitFramebuffer(GlInt(0), GlInt(0), GlInt(gw), GlInt(gh), gx, gy,
                         GlInt(int32(gx) + int32(gw)), GlInt(int32(gy) + int32(gh)),
                         GlColorBufferBit, GlEnum(GlNearest))
    r.gl.bindFramebuffer(GlFramebuffer, 0)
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

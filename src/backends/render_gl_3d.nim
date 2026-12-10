## OpenGL 3.3 Core 3D Blinn-Phong Hardware Mesh Renderer (Three.js-style Pipeline).
## Layer 3 (backends): imports contracts/* and gl_loader ONLY (zero src/core/ imports).

import std/math
import contracts/[geometry, scene_types]
import ./gl_loader

const
  Vert3DSrc = """
#version 330 core
layout(location = 0) in vec3 aPos;
layout(location = 1) in vec3 aNormal;
layout(location = 2) in vec2 aUv;
uniform mat4 uMvp;
uniform mat4 uModel;
out vec3 vWorldPos;
out vec3 vWorldNorm;
out vec2 vUv;
void main() {
  vec4 wp = uModel * vec4(aPos, 1.0);
  vWorldPos = wp.xyz;
  vWorldNorm = normalize(transpose(inverse(mat3(uModel))) * aNormal);
  vUv = aUv;
  gl_Position = uMvp * vec4(aPos, 1.0);
}
"""

  Frag3DSrc = """
#version 330 core
in vec3 vWorldPos;
in vec3 vWorldNorm;
in vec2 vUv;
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
out vec4 FragColor;
void main() {
  vec3 n = normalize(vWorldNorm);
  vec3 l = normalize(-uLightDir);
  vec3 v = normalize(uCamPos - vWorldPos);
  vec3 h = normalize(l + v);
  float diff = max(dot(n, l), 0.0) * uDiff;
  float hemi = max(0.0, n.y * 0.5 + 0.5) * 0.14;
  float rim = pow(1.0 - max(dot(n, v), 0.0), 3.0) * 0.22 * clamp(1.0 - max(uAmbCol.r, 0.25), 0.15, 1.0);
  float spec = pow(max(dot(n, h), 0.0), max(uShine, 1.0)) * uSpec;
  vec3 ambTint = mix(vec3(1.0), uAmbCol.rgb, 0.35);
  vec3 rgb = uBaseCol.rgb * (uAmb * ambTint + diff * uLightCol.rgb + hemi) + uSpecCol.rgb * uLightCol.rgb * (spec + rim * 0.35);
  FragColor = vec4(clamp(rgb, 0.0, 1.0), uBaseCol.a);
}
"""

type
  Gl3DRenderer* = ref object
    gl*: GlProcs
    prog*, vao*, vbo*, ebo*: GlUint
    uMvp, uModel, uLightDir, uCamPos, uBaseCol, uSpecCol, uLightCol, uAmbCol, uAmb, uDiff, uSpec, uShine: GlInt

proc initGl3DRenderer*(getProc: GlGetProc): Gl3DRenderer =
  let gl = loadGlProcs(getProc)
  let prog = linkGlProgram(gl, Vert3DSrc, Frag3DSrc)

  var vao, vbo, ebo: GlUint = 0
  gl.genVertexArrays(1, addr vao); gl.genBuffers(1, addr vbo); gl.genBuffers(1, addr ebo)
  gl.bindVertexArray(vao); gl.bindBuffer(GlArrayBuffer, vbo)
  let stride = GlSizei(sizeof(Vertex3D))
  gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, GlFloatType, GlFalse, stride, nil)
  gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 3, GlFloatType, GlFalse, stride, cast[pointer](3 * sizeof(float32)))
  gl.enableVertexAttribArray(2); gl.vertexAttribPointer(2, 2, GlFloatType, GlFalse, stride, cast[pointer](6 * sizeof(float32)))

  result = Gl3DRenderer(
    gl: gl, prog: prog, vao: vao, vbo: vbo, ebo: ebo,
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
    uShine: gl.getUniformLocation(prog, "uShine".cstring)
  )

proc colF4(c: Color): array[4, float32] {.inline.} =
  [float32(c.r) / 255.0'f32, float32(c.g) / 255.0'f32, float32(c.b) / 255.0'f32, float32(c.a) / 255.0'f32]

proc renderScene3D*(r: Gl3DRenderer; frame: Scene3DFrame; logicalW, logicalH, drawableW, drawableH: int32;
                    vpRect: Rect) =
  ## Renders a Three.js-style 3D Scene inside vpRect using hardware GL depth testing.
  if r == nil or vpRect.w <= 1.0'f32 or vpRect.h <= 1.0'f32: return
  let sx = max(1.0'f32, float32(drawableW) / max(1.0'f32, float32(logicalW)))
  let sy = max(1.0'f32, float32(drawableH) / max(1.0'f32, float32(logicalH)))
  let gx = GlInt(floor(vpRect.x * sx))
  let gy = GlInt(floor((float32(logicalH) - (vpRect.y + vpRect.h)) * sy))
  let gw = GlSizei(max(1'i32, int32(ceil(vpRect.w * sx))))
  let gh = GlSizei(max(1'i32, int32(ceil(vpRect.h * sy))))

  r.gl.enable(GlScissorTest); r.gl.scissor(gx, gy, gw, gh)
  r.gl.viewport(gx, gy, gw, gh)
  let cc = colF4(frame.clearColor)
  r.gl.clearColor(cc[0], cc[1], cc[2], cc[3])
  r.gl.clear(GlColorBufferBit or GlDepthBufferBit)
  r.gl.enable(GlDepthTest)

  r.gl.useProgram(r.prog)
  r.gl.uniform3f(r.uLightDir, frame.light.dx, frame.light.dy, frame.light.dz)
  r.gl.uniform3f(r.uCamPos, frame.camPos.x, frame.camPos.y, frame.camPos.z)
  let lc = colF4(if frame.light.color.a > 0'u8: frame.light.color else: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))
  let ac = colF4(if frame.ambientColor.a > 0'u8: frame.ambientColor else: frame.clearColor)
  r.gl.uniform4f(r.uLightCol, lc[0], lc[1], lc[2], lc[3])
  r.gl.uniform4f(r.uAmbCol, ac[0], ac[1], ac[2], ac[3])
  r.gl.bindVertexArray(r.vao)
  for d in frame.draws:
    if d.verts.len == 0 or d.indices.len == 0: continue
    var mvp = d.mvp; var mdl = d.model
    r.gl.uniformMatrix4fv(r.uMvp, 1, GlFalse, addr mvp.m[0])
    r.gl.uniformMatrix4fv(r.uModel, 1, GlFalse, addr mdl.m[0])
    let bc = colF4(d.material.baseColor); let sc = colF4(d.material.specularColor)
    r.gl.uniform4f(r.uBaseCol, bc[0], bc[1], bc[2], bc[3])
    r.gl.uniform4f(r.uSpecCol, sc[0], sc[1], sc[2], sc[3])
    r.gl.uniform1f(r.uAmb, d.material.ambientStrength)
    r.gl.uniform1f(r.uDiff, d.material.diffuseStrength * max(0.0'f32, frame.light.intensity))
    r.gl.uniform1f(r.uSpec, d.material.specularStrength)
    r.gl.uniform1f(r.uShine, d.material.shininess)
    r.gl.polygonMode(GlFrontAndBack, if d.material.wireframe: GlLineMode else: GlFillMode)
    r.gl.bindBuffer(GlArrayBuffer, r.vbo)
    r.gl.bufferData(GlArrayBuffer, d.verts.len * sizeof(Vertex3D), unsafeAddr d.verts[0], GlDynamicDraw)
    r.gl.bindBuffer(GlElementArrayBuffer, r.ebo)
    r.gl.bufferData(GlElementArrayBuffer, d.indices.len * sizeof(uint32), unsafeAddr d.indices[0], GlDynamicDraw)
    r.gl.drawElements(GlTriangles, GlSizei(d.indices.len), GlUnsignedInt, nil)

  r.gl.polygonMode(GlFrontAndBack, GlFillMode)
  r.gl.disable(GlDepthTest)
  r.gl.disable(GlScissorTest)
  r.gl.viewport(0, 0, drawableW, drawableH)

proc destroy*(r: Gl3DRenderer) =
  if r == nil: return
  if r.ebo != 0'u32: r.gl.deleteBuffers(1, addr r.ebo)
  if r.vbo != 0'u32: r.gl.deleteBuffers(1, addr r.vbo)
  if r.vao != 0'u32: r.gl.deleteVertexArrays(1, addr r.vao)
  if r.prog != 0'u32: r.gl.deleteProgram(r.prog)

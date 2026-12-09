## Minimal OpenGL 3.3 Core dynamic symbol loader and GLSL 330 shader sources.
## Layer 3 (backends): zero imports of src/core/ or OS dev headers required.

type
  GlEnum* = uint32
  GlInt* = int32
  GlSizei* = int32
  GlUint* = uint32
  GlFloat* = float32
  GlBool* = uint8
  GlBitfield* = uint32
  GlSizeiPtr* = int
  GlGetProc* = proc (name: cstring): pointer {.cdecl.}

const
  GlColorBufferBit* = 0x00004000'u32
  GlTriangles* = 0x0004'u32
  GlBlend* = 0x0BE2'u32
  GlScissorTest* = 0x0C11'u32
  GlSrcAlpha* = 0x0302'u32
  GlOneMinusSrcAlpha* = 0x0303'u32
  GlTexture2D* = 0x0DE1'u32
  GlTexture0* = 0x84C0'u32
  GlTextureMagFilter* = 0x2800'u32
  GlTextureMinFilter* = 0x2801'u32
  GlTextureWrapS* = 0x2802'u32
  GlTextureWrapT* = 0x2803'u32
  GlLinear* = 0x2601'i32
  GlClampToEdge* = 0x812F'i32
  GlUnpackAlignment* = 0x0CF5'u32
  GlRed* = 0x1903'u32
  GlR8* = 0x8229'i32
  GlUnsignedByte* = 0x1401'u32
  GlFloatType* = 0x1406'u32
  GlArrayBuffer* = 0x8892'u32
  GlDynamicDraw* = 0x88E8'u32
  GlFragmentShader* = 0x8B30'u32
  GlVertexShader* = 0x8B31'u32
  GlCompileStatus* = 0x8B81'u32
  GlLinkStatus* = 0x8B82'u32
  GlFalse* = 0'u8

  RectVertSrc* = """
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aLocalPos;
layout(location = 2) in vec2 aHalfSize;
layout(location = 3) in vec2 aParams;
layout(location = 4) in vec4 aFillColor;
layout(location = 5) in vec4 aBorderColor;
uniform vec2 uViewportSize;
out vec2 vLocalPos;
flat out vec2 vHalfSize;
flat out float vRadius;
flat out float vBorderWidth;
flat out vec4 vFillColor;
flat out vec4 vBorderColor;
void main() {
  vec2 ndc = (aPos / uViewportSize) * 2.0 - 1.0;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  vLocalPos = aLocalPos;
  vHalfSize = aHalfSize;
  vRadius = aParams.x;
  vBorderWidth = aParams.y;
  vFillColor = aFillColor;
  vBorderColor = aBorderColor;
}
"""

  RectFragSrc* = """
#version 330 core
in vec2 vLocalPos;
flat in vec2 vHalfSize;
flat in float vRadius;
flat in float vBorderWidth;
flat in vec4 vFillColor;
flat in vec4 vBorderColor;
out vec4 FragColor;
float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
void main() {
  float r = min(vRadius, min(vHalfSize.x, vHalfSize.y));
  float d = sdRoundedBox(vLocalPos, vHalfSize, r);
  float aa = max(fwidth(d), 0.5);
  float outerAlpha = 1.0 - smoothstep(-aa, aa, d);
  if (outerAlpha <= 0.001) discard;
  vec4 color = vFillColor;
  if (vBorderWidth > 0.0) {
    float innerMask = 1.0 - smoothstep(-aa, aa, d + vBorderWidth);
    color = mix(vBorderColor, vFillColor, innerMask);
  }
  FragColor = vec4(color.rgb, color.a * outerAlpha);
}
"""

  TextVertSrc* = """
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aUv;
layout(location = 2) in vec4 aColor;
uniform vec2 uViewportSize;
out vec2 vUv;
out vec4 vColor;
void main() {
  vec2 ndc = (aPos / uViewportSize) * 2.0 - 1.0;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  vUv = aUv;
  vColor = aColor;
}
"""

  TextFragSrc* = """
#version 330 core
in vec2 vUv;
in vec4 vColor;
uniform sampler2D uAtlas;
out vec4 FragColor;
void main() {
  float coverage = texture(uAtlas, vUv).r;
  if (coverage <= 0.001) discard;
  FragColor = vec4(vColor.rgb, vColor.a * coverage);
}
"""

type
  GlProcs* = object
    viewport*: proc (x, y: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].}
    scissor*: proc (x, y: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].}
    enable*: proc (cap: GlEnum) {.cdecl, gcsafe, raises: [].}
    disable*: proc (cap: GlEnum) {.cdecl, gcsafe, raises: [].}
    blendFunc*: proc (sfactor, dfactor: GlEnum) {.cdecl, gcsafe, raises: [].}
    clearColor*: proc (r, g, b, a: GlFloat) {.cdecl, gcsafe, raises: [].}
    clear*: proc (mask: GlBitfield) {.cdecl, gcsafe, raises: [].}
    pixelStorei*: proc (pname: GlEnum; param: GlInt) {.cdecl, gcsafe, raises: [].}
    genTextures*: proc (n: GlSizei; textures: ptr GlUint) {.cdecl, gcsafe, raises: [].}
    deleteTextures*: proc (n: GlSizei; textures: ptr GlUint) {.cdecl, gcsafe, raises: [].}
    activeTexture*: proc (texture: GlEnum) {.cdecl, gcsafe, raises: [].}
    bindTexture*: proc (target: GlEnum; texture: GlUint) {.cdecl, gcsafe, raises: [].}
    texImage2D*: proc (target: GlEnum; level, internalFormat: GlInt;
                       w, h: GlSizei; border: GlInt; format, kind: GlEnum;
                       pixels: pointer) {.cdecl, gcsafe, raises: [].}
    texSubImage2D*: proc (target: GlEnum; level, xoff, yoff: GlInt;
                          w, h: GlSizei; format, kind: GlEnum;
                          pixels: pointer) {.cdecl, gcsafe, raises: [].}
    texParameteri*: proc (target, pname: GlEnum; param: GlInt) {.cdecl, gcsafe, raises: [].}
    createShader*: proc (kind: GlEnum): GlUint {.cdecl, gcsafe, raises: [].}
    deleteShader*: proc (shader: GlUint) {.cdecl, gcsafe, raises: [].}
    shaderSource*: proc (shader: GlUint; count: GlSizei;
                         strings: ptr cstring; lengths: ptr GlInt) {.cdecl, gcsafe, raises: [].}
    compileShader*: proc (shader: GlUint) {.cdecl, gcsafe, raises: [].}
    getShaderiv*: proc (shader: GlUint; pname: GlEnum; params: ptr GlInt) {.cdecl, gcsafe, raises: [].}
    getShaderInfoLog*: proc (shader: GlUint; maxLen: GlSizei;
                             length: ptr GlSizei; log: cstring) {.cdecl, gcsafe, raises: [].}
    createProgram*: proc (): GlUint {.cdecl, gcsafe, raises: [].}
    deleteProgram*: proc (prog: GlUint) {.cdecl, gcsafe, raises: [].}
    attachShader*: proc (prog, shader: GlUint) {.cdecl, gcsafe, raises: [].}
    linkProgram*: proc (prog: GlUint) {.cdecl, gcsafe, raises: [].}
    getProgramiv*: proc (prog: GlUint; pname: GlEnum; params: ptr GlInt) {.cdecl, gcsafe, raises: [].}
    getProgramInfoLog*: proc (prog: GlUint; maxLen: GlSizei;
                              length: ptr GlSizei; log: cstring) {.cdecl, gcsafe, raises: [].}
    useProgram*: proc (prog: GlUint) {.cdecl, gcsafe, raises: [].}
    getUniformLocation*: proc (prog: GlUint; name: cstring): GlInt {.cdecl, gcsafe, raises: [].}
    uniform2f*: proc (loc: GlInt; v0, v1: GlFloat) {.cdecl, gcsafe, raises: [].}
    uniform1i*: proc (loc: GlInt; v0: GlInt) {.cdecl, gcsafe, raises: [].}
    genVertexArrays*: proc (n: GlSizei; arrays: ptr GlUint) {.cdecl, gcsafe, raises: [].}
    deleteVertexArrays*: proc (n: GlSizei; arrays: ptr GlUint) {.cdecl, gcsafe, raises: [].}
    bindVertexArray*: proc (arr: GlUint) {.cdecl, gcsafe, raises: [].}
    genBuffers*: proc (n: GlSizei; buffers: ptr GlUint) {.cdecl, gcsafe, raises: [].}
    deleteBuffers*: proc (n: GlSizei; buffers: ptr GlUint) {.cdecl, gcsafe, raises: [].}
    bindBuffer*: proc (target: GlEnum; buffer: GlUint) {.cdecl, gcsafe, raises: [].}
    bufferData*: proc (target: GlEnum; size: GlSizeiPtr;
                       data: pointer; usage: GlEnum) {.cdecl, gcsafe, raises: [].}
    enableVertexAttribArray*: proc (index: GlUint) {.cdecl, gcsafe, raises: [].}
    vertexAttribPointer*: proc (index: GlUint; size: GlInt; kind: GlEnum;
                                normalized: GlBool; stride: GlSizei;
                                offset: pointer) {.cdecl, gcsafe, raises: [].}
    drawArrays*: proc (mode: GlEnum; first: GlInt; count: GlSizei) {.cdecl, gcsafe, raises: [].}

proc loadSym[T](getProc: GlGetProc; symName: string; dst: var T) =
  let raw = getProc(symName.cstring)
  if raw == nil:
    raise newException(IOError, "Missing OpenGL 3.3 Core symbol: " & symName)
  # C GetProcAddress returns void* by ABI contract; cast converts to exact cdecl signature.
  dst = cast[T](raw)

proc loadGlProcs*(getProc: GlGetProc): GlProcs =
  ## Loads every OpenGL 3.3 Core symbol needed by render_gl.nim.
  if getProc == nil:
    raise newException(ValueError, "GlGetProc loader callback must not be nil.")
  result = default(GlProcs)
  loadSym(getProc, "glViewport", result.viewport)
  loadSym(getProc, "glScissor", result.scissor)
  loadSym(getProc, "glEnable", result.enable)
  loadSym(getProc, "glDisable", result.disable)
  loadSym(getProc, "glBlendFunc", result.blendFunc)
  loadSym(getProc, "glClearColor", result.clearColor)
  loadSym(getProc, "glClear", result.clear)
  loadSym(getProc, "glPixelStorei", result.pixelStorei)
  loadSym(getProc, "glGenTextures", result.genTextures)
  loadSym(getProc, "glDeleteTextures", result.deleteTextures)
  loadSym(getProc, "glActiveTexture", result.activeTexture)
  loadSym(getProc, "glBindTexture", result.bindTexture)
  loadSym(getProc, "glTexImage2D", result.texImage2D)
  loadSym(getProc, "glTexSubImage2D", result.texSubImage2D)
  loadSym(getProc, "glTexParameteri", result.texParameteri)
  loadSym(getProc, "glCreateShader", result.createShader)
  loadSym(getProc, "glDeleteShader", result.deleteShader)
  loadSym(getProc, "glShaderSource", result.shaderSource)
  loadSym(getProc, "glCompileShader", result.compileShader)
  loadSym(getProc, "glGetShaderiv", result.getShaderiv)
  loadSym(getProc, "glGetShaderInfoLog", result.getShaderInfoLog)
  loadSym(getProc, "glCreateProgram", result.createProgram)
  loadSym(getProc, "glDeleteProgram", result.deleteProgram)
  loadSym(getProc, "glAttachShader", result.attachShader)
  loadSym(getProc, "glLinkProgram", result.linkProgram)
  loadSym(getProc, "glGetProgramiv", result.getProgramiv)
  loadSym(getProc, "glGetProgramInfoLog", result.getProgramInfoLog)
  loadSym(getProc, "glUseProgram", result.useProgram)
  loadSym(getProc, "glGetUniformLocation", result.getUniformLocation)
  loadSym(getProc, "glUniform2f", result.uniform2f)
  loadSym(getProc, "glUniform1i", result.uniform1i)
  loadSym(getProc, "glGenVertexArrays", result.genVertexArrays)
  loadSym(getProc, "glDeleteVertexArrays", result.deleteVertexArrays)
  loadSym(getProc, "glBindVertexArray", result.bindVertexArray)
  loadSym(getProc, "glGenBuffers", result.genBuffers)
  loadSym(getProc, "glDeleteBuffers", result.deleteBuffers)
  loadSym(getProc, "glBindBuffer", result.bindBuffer)
  loadSym(getProc, "glBufferData", result.bufferData)
  loadSym(getProc, "glEnableVertexAttribArray", result.enableVertexAttribArray)
  loadSym(getProc, "glVertexAttribPointer", result.vertexAttribPointer)
  loadSym(getProc, "glDrawArrays", result.drawArrays)

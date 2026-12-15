## GLSL 330 Core shaders for the hardware 3D renderer (split from
## render_gl_3d for the audit line cap).
## Layer 3 (backends): zero imports.

const
  Vert3DSrc* = """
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

  Frag3DSrc* = """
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
uniform float uLinear;
uniform sampler2D uShadowMap;
out vec4 FragColor;
vec3 srgbToLinear3(vec3 c) {
  if (uLinear < 0.5) return c;
  vec3 lo = c / 12.92;
  vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
  return mix(lo, hi, step(vec3(0.04045), c));
}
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
  vec4 baseCol = vec4(srgbToLinear3(uBaseCol.rgb), uBaseCol.a);
  vec4 specColU = vec4(srgbToLinear3(uSpecCol.rgb), uSpecCol.a);
  vec4 lightCol = vec4(srgbToLinear3(uLightCol.rgb), uLightCol.a);
  vec4 ambCol = vec4(srgbToLinear3(uAmbCol.rgb), uAmbCol.a);
  float metal = clamp(uMetallic, 0.0, 1.0);
  float rough = clamp(uRoughness, 0.0, 1.0);
  float shadow = 1.0;
  if (uShadowEnabled > 0.5 && uReceive > 0.5) {
    vec3 proj = vLightPos.xyz / max(vLightPos.w, 0.00001);
    shadow = shadowFactor(proj);
  }
  float diff = max(dot(n, l), 0.0) * uDiff * (1.0 - metal * 0.75) * shadow;
  float hemi = max(0.0, n.y * 0.5 + 0.5) * 0.14;
  float rim = pow(1.0 - max(dot(n, v), 0.0), 3.0) * 0.22 * clamp(1.0 - max(ambCol.r, 0.25), 0.15, 1.0);
  float shine = max(uShine * (1.0 - rough * 0.85) + rough * 2.0, 1.0);
  float spec = pow(max(dot(n, h), 0.0), shine) * uSpec * (1.0 - rough * 0.6) * shadow;
  vec3 specCol = mix(specColU.rgb, baseCol.rgb, metal);
  vec3 ambTint = mix(vec3(1.0), ambCol.rgb, 0.35);
  vec3 rgb = baseCol.rgb * (uAmb * ambTint + diff * lightCol.rgb + hemi) + specCol * lightCol.rgb * (spec + rim * 0.35);
  FragColor = vec4(clamp(rgb, 0.0, 1.0), baseCol.a);
}
"""

  DepthVertSrc* = """
#version 330 core
layout(location = 0) in vec3 aPos;
uniform mat4 uLightVP;
uniform mat4 uModel;
void main() {
  gl_Position = uLightVP * uModel * vec4(aPos, 1.0);
}
"""

  DepthFragSrc* = """
#version 330 core
layout(location = 0) out float o;
void main() { o = 1.0; }
"""

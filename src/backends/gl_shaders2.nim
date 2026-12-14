## GLSL 330 Core shaders, part 2: image/text/path/blur (split from gl_shaders for the 450-line audit cap).
## Layer 3 (backends): zero imports.

const
  ImageVertSrc* = """
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aUv;
layout(location = 2) in vec2 aLocalPos;
layout(location = 3) in vec2 aHalfSize;
layout(location = 4) in vec4 aRadii;
layout(location = 5) in vec4 aTint;
uniform vec2 uViewportSize;
out vec2 vUv;
out vec2 vLocalPos;
flat out vec2 vHalfSize;
flat out vec4 vRadii;
flat out vec4 vTint;
void main() {
  vec2 ndc = (aPos / uViewportSize) * 2.0 - 1.0;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  vUv = aUv; vLocalPos = aLocalPos; vHalfSize = aHalfSize; vRadii = aRadii; vTint = aTint;
}
"""

  ImageFragSrc* = """
#version 330 core
in vec2 vUv;
in vec2 vLocalPos;
flat in vec2 vHalfSize;
flat in vec4 vRadii;
flat in vec4 vTint;
uniform sampler2D uImage;
out vec4 FragColor;
uniform vec4 uClipRect;
uniform vec4 uClipRadii;
uniform float uClipOn;
uniform vec2 uClipScale;
uniform vec2 uViewportSize;
uniform float uLinear;
vec3 srgbToLinear3(vec3 c) {
  if (uLinear < 0.5) return c;
  vec3 lo = c / 12.92;
  vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
  return mix(lo, hi, step(vec3(0.04045), c));
}
vec4 srgbToLinear4(vec4 c) { return vec4(srgbToLinear3(c.rgb), c.a); }
float sdBox4(vec2 p, vec2 b, vec4 rtltrbrbl) {
  vec4 r4 = vec4(rtltrbrbl.z, rtltrbrbl.y, rtltrbrbl.w, rtltrbrbl.x);
  r4.xy = (p.x > 0.0) ? r4.xy : r4.zw;
  float r = (p.y > 0.0) ? r4.x : r4.y;
  r = min(r, min(b.x, b.y));
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
float clipMaskFn() {
  if (uClipOn < 0.5) return 1.0;
  vec2 sp = vec2(gl_FragCoord.x / uClipScale.x, uViewportSize.y - gl_FragCoord.y / uClipScale.y);
  vec2 ctr = uClipRect.xy + uClipRect.zw * 0.5;
  float d = sdBox4(sp - ctr, uClipRect.zw * 0.5, uClipRadii);
  float aa = clamp(fwidth(d) * 0.45, 0.08, 0.50);
  return 1.0 - smoothstep(-aa, aa, d);
}
void main() {
  float d = sdBox4(vLocalPos, vHalfSize, vRadii);
  float aa = clamp(fwidth(d) * 0.45, 0.08, 0.50);
  float mask = 1.0 - smoothstep(-aa, aa, d);
  mask *= clipMaskFn();
  // Images upload as SRGB8_ALPHA8 when linear is on (hardware decodes to
  // linear on sample); the tint uniform is sRGB and converts here.
  vec4 tex = texture(uImage, vUv);
  vec4 tintL = srgbToLinear4(vTint);
  vec4 col = vec4(tex.rgb * tintL.rgb, tex.a * tintL.a);
  if (col.a * mask <= 0.001) discard;
  FragColor = vec4(col.rgb, col.a * mask);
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
  vUv = aUv; vColor = aColor;
}
"""

  TextFragGraySrc* = """
#version 330 core
in vec2 vUv;
in vec4 vColor;
uniform sampler2D uAtlas;
out vec4 FragColor;
uniform vec4 uClipRect;
uniform vec4 uClipRadii;
uniform float uClipOn;
uniform vec2 uClipScale;
uniform vec2 uViewportSize;
uniform float uLinear;
uniform float uGamma;
vec3 srgbToLinear3(vec3 c) {
  if (uLinear < 0.5) return c;
  vec3 lo = c / 12.92;
  vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
  return mix(lo, hi, step(vec3(0.04045), c));
}
float sdBox4(vec2 p, vec2 b, vec4 rtltrbrbl) {
  vec4 r4 = vec4(rtltrbrbl.z, rtltrbrbl.y, rtltrbrbl.w, rtltrbrbl.x);
  r4.xy = (p.x > 0.0) ? r4.xy : r4.zw;
  float r = (p.y > 0.0) ? r4.x : r4.y;
  r = min(r, min(b.x, b.y));
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
void main() {
  float rawCov = texture(uAtlas, vUv).r;
  if (rawCov <= 0.002) discard;
  // AUDIT §1.3 luminance-aware gamma: dark-on-light text gets a bolder
  // stroke (exponent < 1), light-on-dark a lighter one (exponent > 1),
  // instead of the old fixed pow(cov, 0.96) that muddied dark themes.
  float lum = dot(vColor.rgb, vec3(0.2126, 0.7152, 0.0722));
  float expo = mix(0.82, 1.08, clamp(lum, 0.0, 1.0)) * uGamma;
  float coverage = pow(rawCov, expo);
  if (uClipOn > 0.5) {
    vec2 sp = vec2(gl_FragCoord.x / uClipScale.x, uViewportSize.y - gl_FragCoord.y / uClipScale.y);
    vec2 ctr = uClipRect.xy + uClipRect.zw * 0.5;
    float d = sdBox4(sp - ctr, uClipRect.zw * 0.5, uClipRadii);
    float aa = clamp(fwidth(d) * 0.45, 0.08, 0.50);
    coverage *= 1.0 - smoothstep(-aa, aa, d);
  }
  if (coverage <= 0.002) discard;
  FragColor = vec4(srgbToLinear3(vColor.rgb), vColor.a * coverage);
}
"""

  TextFragLcdSrc* = """
#version 330 core
in vec2 vUv;
in vec4 vColor;
uniform sampler2D uAtlas;
layout(location = 0, index = 0) out vec4 outFg;
layout(location = 0, index = 1) out vec4 outCov;
uniform vec4 uClipRect;
uniform vec4 uClipRadii;
uniform float uClipOn;
uniform vec2 uClipScale;
uniform vec2 uViewportSize;
uniform float uLinear;
uniform float uGamma;
vec3 srgbToLinear3(vec3 c) {
  if (uLinear < 0.5) return c;
  vec3 lo = c / 12.92;
  vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
  return mix(lo, hi, step(vec3(0.04045), c));
}
float sdBox4(vec2 p, vec2 b, vec4 rtltrbrbl) {
  vec4 r4 = vec4(rtltrbrbl.z, rtltrbrbl.y, rtltrbrbl.w, rtltrbrbl.x);
  r4.xy = (p.x > 0.0) ? r4.xy : r4.zw;
  float r = (p.y > 0.0) ? r4.x : r4.y;
  r = min(r, min(b.x, b.y));
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
void main() {
  // LCD subpixel text (Phase 1): per-channel coverage from the RGBA atlas,
  // blended with dual-source factors (SRC1_COLOR / ONE_MINUS_SRC1_COLOR):
  // result_c = fg_c * cov_c + dst_c * (1 - cov_c) per channel.
  vec3 cov = texture(uAtlas, vUv).rgb;
  float lum = dot(vColor.rgb, vec3(0.2126, 0.7152, 0.0722));
  float expo = mix(0.82, 1.08, clamp(lum, 0.0, 1.0)) * uGamma;
  cov = pow(cov, vec3(expo)) * vColor.a;
  if (uClipOn > 0.5) {
    vec2 sp = vec2(gl_FragCoord.x / uClipScale.x, uViewportSize.y - gl_FragCoord.y / uClipScale.y);
    vec2 ctr = uClipRect.xy + uClipRect.zw * 0.5;
    float d = sdBox4(sp - ctr, uClipRect.zw * 0.5, uClipRadii);
    float aa = clamp(fwidth(d) * 0.45, 0.08, 0.50);
    cov *= 1.0 - smoothstep(-aa, aa, d);
  }
  if (max(max(cov.r, cov.g), cov.b) <= 0.002) discard;
  outFg = vec4(srgbToLinear3(vColor.rgb), 1.0);
  outCov = vec4(cov, 1.0);
}
"""

  PathVertSrc* = """
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec4 aColor;
uniform vec2 uViewportSize;
out vec4 vColor;
void main() {
  vec2 ndc = (aPos / uViewportSize) * 2.0 - 1.0;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  vColor = aColor;
}
"""

  PathFragSrc* = """
#version 330 core
in vec4 vColor;
out vec4 FragColor;
uniform vec4 uClipRect;
uniform vec4 uClipRadii;
uniform float uClipOn;
uniform vec2 uClipScale;
uniform vec2 uViewportSize;
uniform float uLinear;
vec3 srgbToLinear3(vec3 c) {
  if (uLinear < 0.5) return c;
  vec3 lo = c / 12.92;
  vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
  return mix(lo, hi, step(vec3(0.04045), c));
}
float sdBox4(vec2 p, vec2 b, vec4 rtltrbrbl) {
  vec4 r4 = vec4(rtltrbrbl.z, rtltrbrbl.y, rtltrbrbl.w, rtltrbrbl.x);
  r4.xy = (p.x > 0.0) ? r4.xy : r4.zw;
  float r = (p.y > 0.0) ? r4.x : r4.y;
  r = min(r, min(b.x, b.y));
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
void main() {
  if (vColor.a <= 0.001) discard;
  vec4 col = vColor;
  if (uClipOn > 0.5) {
    vec2 sp = vec2(gl_FragCoord.x / uClipScale.x, uViewportSize.y - gl_FragCoord.y / uClipScale.y);
    vec2 ctr = uClipRect.xy + uClipRect.zw * 0.5;
    float d = sdBox4(sp - ctr, uClipRect.zw * 0.5, uClipRadii);
    float aa = clamp(fwidth(d) * 0.45, 0.08, 0.50);
    col.a *= 1.0 - smoothstep(-aa, aa, d);
    if (col.a <= 0.001) discard;
  }
  FragColor = vec4(srgbToLinear3(col.rgb), col.a);
}
"""

  CopyFragSrc* = """
#version 330 core
in vec2 vUv;
uniform sampler2D uImage;
uniform float uEncode;
out vec4 FragColor;
vec3 linToSrgb3(vec3 c) {
  if (uEncode < 0.5) return c;
  vec3 lo = c * 12.92;
  vec3 hi = pow(max(c, vec3(0.0)), vec3(0.4166667)) * 1.055 - 0.055;
  return mix(lo, hi, step(vec3(0.0031308), c));
}
void main() {
  vec4 t = texture(uImage, vUv);
  FragColor = vec4(linToSrgb3(t.rgb), t.a);
}
"""

  BlurFragSrc* = """
#version 330 core
in vec2 vUv;
in vec2 vLocalPos;
flat in vec2 vHalfSize;
flat in vec4 vRadii;
flat in vec4 vTint;
uniform sampler2D uImage;
uniform vec2 uBlurDir;
uniform float uBlurRadius;
out vec4 FragColor;
void main() {
  vec2 texel = uBlurDir * uBlurRadius / max(vec2(1.0), vHalfSize * 2.0);
  vec4 acc = texture(uImage, vUv) * 0.227027;
  acc += texture(uImage, vUv + texel * 1.3846154) * 0.3162162;
  acc += texture(uImage, vUv - texel * 1.3846154) * 0.3162162;
  acc += texture(uImage, vUv + texel * 3.2307692) * 0.0702703;
  acc += texture(uImage, vUv - texel * 3.2307692) * 0.0702703;
  FragColor = acc;
}
"""

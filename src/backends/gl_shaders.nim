## GLSL 330 Core shaders for shapeshifter Phase 7 rich visuals & media.
## Layer 3 (backends): imports ./gl_shaders2 only (re-exported).

import ./gl_shaders2
export gl_shaders2

const
  RectVertSrc* = """
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aLocalPos;
layout(location = 2) in vec2 aHalfSize;
layout(location = 3) in vec4 aRadii;
layout(location = 4) in vec4 aEdges;
layout(location = 5) in vec4 aFillColor;
layout(location = 6) in vec4 aEdgeTop;
layout(location = 7) in vec4 aEdgeRight;
layout(location = 8) in vec4 aEdgeBottom;
layout(location = 9) in vec4 aEdgeLeft;
uniform vec2 uViewportSize;
out vec2 vLocalPos;
flat out vec2 vHalfSize;
flat out vec4 vRadii;
flat out vec4 vEdges;
flat out vec4 vFillColor;
flat out vec4 vEdgeTop;
flat out vec4 vEdgeRight;
flat out vec4 vEdgeBottom;
flat out vec4 vEdgeLeft;
void main() {
  vec2 ndc = (aPos / uViewportSize) * 2.0 - 1.0;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  vLocalPos = aLocalPos;
  vHalfSize = aHalfSize;
  vRadii = aRadii;
  vEdges = aEdges;
  vFillColor = aFillColor;
  vEdgeTop = aEdgeTop;
  vEdgeRight = aEdgeRight;
  vEdgeBottom = aEdgeBottom;
  vEdgeLeft = aEdgeLeft;
}
"""

  RectFragSrc* = """
#version 330 core
in vec2 vLocalPos;
flat in vec2 vHalfSize;
flat in vec4 vRadii;
flat in vec4 vEdges;
flat in vec4 vFillColor;
flat in vec4 vEdgeTop;
flat in vec4 vEdgeRight;
flat in vec4 vEdgeBottom;
flat in vec4 vEdgeLeft;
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

vec4 pickEdgeCol(vec2 p, vec2 b, vec4 ew) {
  float bestD = 1e9;
  vec4 bestC = vEdgeTop;
  if (ew.x > 0.0) { float d = (p.y + b.y) / ew.x; if (d < bestD) { bestD = d; bestC = vEdgeTop; } }
  if (ew.y > 0.0) { float d = (b.x - p.x) / ew.y; if (d < bestD) { bestD = d; bestC = vEdgeRight; } }
  if (ew.z > 0.0) { float d = (b.y - p.y) / ew.z; if (d < bestD) { bestD = d; bestC = vEdgeBottom; } }
  if (ew.w > 0.0) { float d = (p.x + b.x) / ew.w; if (d < bestD) { bestD = d; bestC = vEdgeLeft; } }
  return bestC;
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
  float outerAlpha = 1.0 - smoothstep(-aa, aa, d);
  if (outerAlpha <= 0.001) discard;
  vec4 color = srgbToLinear4(vFillColor);
  if (max(max(vEdges.x, vEdges.y), max(vEdges.z, vEdges.w)) > 0.0) {
    vec2 innerHalf = max(vHalfSize - vec2((vEdges.w + vEdges.y) * 0.5, (vEdges.x + vEdges.z) * 0.5), vec2(0.0));
    vec2 innerShift = vec2((vEdges.w - vEdges.y) * 0.5, (vEdges.x - vEdges.z) * 0.5);
    // AUDIT §2.2: per-corner inner radii from each corner's two adjacent edges.
    vec4 innerRad = vec4(
      max(vRadii.x - max(vEdges.x, vEdges.w), 0.0),
      max(vRadii.y - max(vEdges.x, vEdges.y), 0.0),
      max(vRadii.z - max(vEdges.y, vEdges.z), 0.0),
      max(vRadii.w - max(vEdges.z, vEdges.w), 0.0));
    float dIn = sdBox4(vLocalPos - innerShift, innerHalf, innerRad);
    float innerMask = 1.0 - smoothstep(-aa, aa, dIn);
    vec4 bCol = srgbToLinear4(pickEdgeCol(vLocalPos, vHalfSize, vEdges));
    // AUDIT §2.2: composite border OVER fill in premultiplied alpha (the old
    // straight mix() haloed transparent fills black and punched holes for
    // translucent hairlines).
    float bMask = 1.0 - innerMask;
    float outA = bCol.a * bMask + color.a * innerMask;
    vec3 prem = bCol.rgb * bCol.a * bMask + color.rgb * color.a * innerMask;
    color = vec4(outA > 0.0001 ? prem / outA : vec3(0.0), outA);
  }
  float cm = clipMaskFn();
  if (color.a * outerAlpha * cm <= 0.001) discard;
  FragColor = vec4(color.rgb, color.a * outerAlpha * cm);
}
"""

  ShadowVertSrc* = """
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aLocalPos;
layout(location = 2) in vec2 aHalfSize;
layout(location = 3) in vec4 aRadii;
layout(location = 4) in vec4 aParams;
layout(location = 5) in vec4 aColor;
uniform vec2 uViewportSize;
out vec2 vLocalPos;
flat out vec2 vHalfSize;
flat out vec4 vRadii;
flat out vec4 vParams;
flat out vec4 vColor;
void main() {
  vec2 ndc = (aPos / uViewportSize) * 2.0 - 1.0;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  vLocalPos = aLocalPos;
  vHalfSize = aHalfSize;
  vRadii = aRadii;
  vParams = aParams;
  vColor = aColor;
}
"""

  ShadowFragSrc* = """
#version 330 core
in vec2 vLocalPos;
flat in vec2 vHalfSize;
flat in vec4 vRadii;
flat in vec4 vParams;
flat in vec4 vColor;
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

float pickRadius(vec2 p, vec4 rtltrbrbl) {
  vec4 r4 = vec4(rtltrbrbl.z, rtltrbrbl.y, rtltrbrbl.w, rtltrbrbl.x);
  r4.xy = (p.x > 0.0) ? r4.xy : r4.zw;
  return (p.y > 0.0) ? r4.x : r4.y;
}

float clipMaskFn() {
  if (uClipOn < 0.5) return 1.0;
  vec2 sp = vec2(gl_FragCoord.x / uClipScale.x, uViewportSize.y - gl_FragCoord.y / uClipScale.y);
  vec2 ctr = uClipRect.xy + uClipRect.zw * 0.5;
  float d = sdBox4(sp - ctr, uClipRect.zw * 0.5, uClipRadii);
  float aa = clamp(fwidth(d) * 0.45, 0.08, 0.50);
  return 1.0 - smoothstep(-aa, aa, d);
}

vec2 erfApprox(vec2 x) {
  vec2 s = sign(x);
  vec2 a = abs(x);
  vec2 t = 1.0 + (0.278393 + (0.230389 + 0.078108 * (a * a)) * a) * a;
  t *= t;
  return s - s / (t * t);
}

float boxShadowX(float x, float y, float sigma, float corner, vec2 halfS) {
  float delta = min(halfS.y - corner - abs(y), 0.0);
  float curved = halfS.x - corner + sqrt(max(0.0, corner * corner - delta * delta));
  vec2 integral = 0.5 + 0.5 * erfApprox((x + vec2(-curved, curved)) * (0.70710678 / sigma));
  return integral.y - integral.x;
}

void main() {
  // vParams = (blurRadius, inset01, offX, offY). The quad is centered at
  // rectCenter+offset, so the casting box center in local coords is -offset.
  float sigma = max(0.5, vParams.x * 0.5);
  vec2 off = vParams.zw;
  vec2 boxP = vLocalPos + off;
  float low = max(-vHalfSize.y - off.y, vLocalPos.y - 3.0 * sigma);
  float high = min(vHalfSize.y - off.y, vLocalPos.y + 3.0 * sigma);
  float acc = 0.0;
  if (high > low) {
    // AUDIT bug #3: integrate only across the local 6-sigma window clamped
    // to the box (8 taps over ~6sigma, never over the whole box height).
    float stepY = (high - low) / 8.0;
    for (int i = 0; i < 8; i++) {
      float sampleY = low + (float(i) + 0.5) * stepY;
      float dy = vLocalPos.y - sampleY;
      float weight = exp(-0.5 * (dy * dy) / (sigma * sigma)) / (2.506628 * sigma);
      float syRel = sampleY + off.y;
      float corner = min(pickRadius(vec2(boxP.x, syRel), vRadii), min(vHalfSize.x, vHalfSize.y));
      acc += boxShadowX(boxP.x, syRel, sigma, corner, vHalfSize) * weight * stepY;
    }
  }
  float dBox = sdBox4(boxP, vHalfSize, vRadii);
  float aa = clamp(fwidth(dBox) * 0.45, 0.08, 0.50);
  float inside = 1.0 - smoothstep(-aa, aa, dBox);
  float cov = acc;
  if (vParams.y > 0.5) {
    cov = inside * (1.0 - clamp(acc, 0.0, 1.0)); // inset: AUDIT bug #8
  } else {
    cov *= 1.0 - inside; // outset cutout: never darken the casting interior
  }
  float cm = clipMaskFn();
  cov *= cm;
  if (cov <= 0.002) discard;
  FragColor = vec4(srgbToLinear3(vColor.rgb), vColor.a * clamp(cov, 0.0, 1.0));
}
"""

  GradVertSrc* = """
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aLocalPos;
uniform vec2 uViewportSize;
out vec2 vLocalPos;
void main() {
  vec2 ndc = (aPos / uViewportSize) * 2.0 - 1.0;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  vLocalPos = aLocalPos;
}
"""

  GradFragSrc* = """
#version 330 core
in vec2 vLocalPos;
uniform vec2 uHalfSize;
uniform vec4 uRadii;
uniform int uKind;
uniform float uAngleRad;
uniform vec2 uCenter;
uniform int uStopCount;
uniform float uOffsets[8];
uniform vec4 uStopColors[8];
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
  float d = sdBox4(vLocalPos, uHalfSize, uRadii);
  float aa = clamp(fwidth(d) * 0.45, 0.08, 0.50);
  float alpha = 1.0 - smoothstep(-aa, aa, d);
  if (alpha <= 0.001) discard;
  alpha *= clipMaskFn();
  if (alpha <= 0.001) discard;
  float t = 0.0;
  if (uKind == 1) {
    vec2 dir = vec2(sin(uAngleRad), -cos(uAngleRad));
    float span = abs(dir.x) * (uHalfSize.x * 2.0) + abs(dir.y) * (uHalfSize.y * 2.0);
    t = clamp(dot(vLocalPos, dir) / max(1.0, span) + 0.5, 0.0, 1.0);
  } else {
    vec2 uv = (vLocalPos / max(uHalfSize * 2.0, vec2(1.0))) + vec2(0.5);
    t = clamp(length((uv - uCenter) * 2.0), 0.0, 1.0);
  }
  vec4 col = srgbToLinear4(uStopColors[0]);
  for (int i = 1; i < 8; i++) {
    if (i >= uStopCount) break;
    if (t >= uOffsets[i - 1]) {
      float frac = clamp((t - uOffsets[i - 1]) / max(0.0001, uOffsets[i] - uOffsets[i - 1]), 0.0, 1.0);
      col = mix(srgbToLinear4(uStopColors[i - 1]), srgbToLinear4(uStopColors[i]), frac);
    }
  }
  // AUDIT §2.5: triangular-ish dither kills 8-bit banding on dark surfaces.
  float dith = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
  col.rgb = clamp(col.rgb + dith / 255.0, 0.0, 1.0);
  FragColor = vec4(col.rgb, col.a * alpha);
}
"""


## Shared GLSL fragment prelude for the 2D and 3D OpenGL 330 Core shaders.
## Layer 3 (backends): zero imports.

const
  GlslSrgbToLinear3* = """vec3 srgbToLinear3(vec3 c) {
  if (uLinear < 0.5) return c;
  vec3 lo = c / 12.92;
  vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
  return mix(lo, hi, step(vec3(0.04045), c));
}
"""

  GlslSrgbToLinear4* = """vec4 srgbToLinear4(vec4 c) { return vec4(srgbToLinear3(c.rgb), c.a); }
"""

  GlslSdBox4* = """float sdBox4(vec2 p, vec2 b, vec4 rtltrbrbl) {
  vec4 r4 = vec4(rtltrbrbl.z, rtltrbrbl.y, rtltrbrbl.w, rtltrbrbl.x);
  r4.xy = (p.x > 0.0) ? r4.xy : r4.zw;
  float r = (p.y > 0.0) ? r4.x : r4.y;
  r = min(r, min(b.x, b.y));
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
"""

  GlslClipMaskFn* = """float clipMaskFn() {
  if (uClipOn < 0.5) return 1.0;
  vec2 sp = vec2(gl_FragCoord.x / uClipScale.x, uViewportSize.y - gl_FragCoord.y / uClipScale.y);
  vec2 ctr = uClipRect.xy + uClipRect.zw * 0.5;
  float d = sdBox4(sp - ctr, uClipRect.zw * 0.5, uClipRadii);
  float aa = clamp(fwidth(d) * 0.45, 0.08, 0.50);
  return 1.0 - smoothstep(-aa, aa, d);
}
"""

  GlslFragPrelude* = GlslSrgbToLinear3 & GlslSrgbToLinear4 & GlslSdBox4 & GlslClipMaskFn

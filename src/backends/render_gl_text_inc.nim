## GL text-run emission (split from render_gl for the audit line cap).
## Textually included by render_gl.nim; shares its private scope.

proc emitTextCmd(r: GlRenderer; x, y, lineHeight: float32; text: string; fontSize: float32;
                 fontWeight: int32; color: Color; italic, monospace: bool;
                 letterSpacing = 0.0'f32) =
  if text.len == 0: return
  r.flushBuf(r.shadowProg, r.shadowVao, r.shadowVbo, r.uShadowVp, r.shadowVerts, ShadowFloats)
  r.flushBuf(r.rectProg, r.rectVao, r.rectVbo, r.uRectVp, r.rectVerts, RectFloats)
  r.flushBuf(r.pathProg, r.pathVao, r.pathVbo, r.uPathVp, r.pathVerts, PathFloats)
  let (asc, desc) = r.font.getVerticalMetrics(fontSize, fontWeight, monospace)
  let rawBaseline = y + (lineHeight - (asc - desc)) * 0.5'f32 + asc
  let baselineY = round(rawBaseline * r.dpiScaleY) / r.dpiScaleY
  let col = colorF4(color)
  ## Phase 2 / IMP-11: HarfBuzz shaped glyph IDs (GPOS kerning, ligatures,
  ## and Arabic/RTL joining) when shaping is active; else per-rune fallback.
  let shaped = r.font.shapeRunCached(text, fontSize, fontWeight, monospace, italic)
  var penX = x
  if shaped != nil and shaped[].len > 0:
    for sg in shaped[]:
      let glyphPenX = penX + sg.xOffset
      let physPen = glyphPenX * r.dpiScale
      let fractPart = physPen - floor(physPen)
      let phase = clamp(int32(floor(fractPart * 4.0'f32)), 0'i32, 3'i32)
      let g = r.font.ensureShapedGlyph(sg.glyphId, fontSize, fontWeight, r.dpiScale,
                                       italic, monospace, phase, int32(sg.faceIdx))
      if g.bmpW > 0'i32 and g.bmpH > 0'i32:
        let snapPen = floor(physPen) / r.dpiScale
        let gx = snapPen + float32(g.offX) / r.dpiScale
        let gy = baselineY + float32(g.offY) / r.dpiScaleY - sg.yOffset
        let gw = float32(g.bmpW) / r.dpiScale; let gh = float32(g.bmpH) / r.dpiScaleY
        if g.isColor and g.colorPixels.len >= int(g.bmpW * g.bmpH * 4):
          let key = EmojiTexKey(faceIdx: int32(sg.faceIdx), glyphId: sg.glyphId,
                                w: g.bmpW, h: g.bmpH)
          let tex = r.emojiTextureFor(key, g)
          if tex.texId != 0'u32:
            r.emitImageTex(Rect(x: gx, y: gy, w: gw, h: gh), CornerRadii(), tex.texId,
                           Color(r: 255'u8, g: 255'u8, b: 255'u8, a: color.a))
        else:
          for v in [(gx, gy, g.u0, g.v0), (gx + gw, gy, g.u1, g.v0), (gx + gw, gy + gh, g.u1, g.v1),
                    (gx, gy, g.u0, g.v0), (gx + gw, gy + gh, g.u1, g.v1), (gx, gy + gh, g.u0, g.v1)]:
            r.textVerts.add([v[0], v[1], v[2], v[3], col[0], col[1], col[2], col[3]])
      penX += sg.xAdvance + letterSpacing
    return

  var prevCp = 0'i32; var hasPrev = false
  for rune in runes(text):
    let cp = int32(rune)
    if hasPrev:
      penX += r.font.getKernLogical(prevCp, cp, fontSize, fontWeight, monospace)
    let physPen = penX * r.dpiScale
    let fractPart = physPen - floor(physPen)
    let phase = clamp(int32(floor(fractPart * 4.0'f32)), 0'i32, 3'i32)
    let g = r.font.ensureGlyph(cp, fontSize, fontWeight, r.dpiScale, italic, monospace, phase)
    if g.bmpW > 0'i32 and g.bmpH > 0'i32:
      let snapPen = floor(physPen) / r.dpiScale
      let gx = snapPen + float32(g.offX) / r.dpiScale
      let gy = baselineY + float32(g.offY) / r.dpiScaleY
      let gw = float32(g.bmpW) / r.dpiScale; let gh = float32(g.bmpH) / r.dpiScaleY
      if g.isColor and g.colorPixels.len >= int(g.bmpW * g.bmpH * 4):
        let key = EmojiTexKey(faceIdx: -1'i32, glyphId: uint32(cp),
                              w: g.bmpW, h: g.bmpH)
        let tex = r.emojiTextureFor(key, g)
        if tex.texId != 0'u32:
          r.emitImageTex(Rect(x: gx, y: gy, w: gw, h: gh), CornerRadii(), tex.texId,
                         Color(r: 255'u8, g: 255'u8, b: 255'u8, a: color.a))
      else:
        for v in [(gx, gy, g.u0, g.v0), (gx + gw, gy, g.u1, g.v0), (gx + gw, gy + gh, g.u1, g.v1),
                  (gx, gy, g.u0, g.v0), (gx + gw, gy + gh, g.u1, g.v1), (gx, gy + gh, g.u0, g.v1)]:
          r.textVerts.add([v[0], v[1], v[2], v[3], col[0], col[1], col[2], col[3]])
    penX += g.advanceLogical + letterSpacing
    prevCp = cp; hasPrev = true

## Headless CPU RGBA8 framebuffer renderer for Phase 7 deterministic golden-pixel CI.
## Layer 3 (backends): shares math with render_gl via visual_math; zero GPU/GL required.

import std/tables
import contracts/[draw_cmd, geometry, nodes]
import ./[font_stb, image_stb, render_software_cache, render_software_layer,
          render_software_raster, render_software_text, visual_math]
export render_software_layer

proc renderToRgba*(logicalW, logicalH: int32; clearColor: Color; cmds: openArray[DrawCmd];
                   font: FontEngine = nil;
                   assets: openArray[ImageAsset] = []): SoftwareSurface =
  ## Renders a complete DrawCmd stream headlessly on CPU into an RGBA8 buffer.
  var surf = SoftwareSurface(width: logicalW, height: logicalH, rgba: newSeq[uint8](int(logicalW * logicalH) * 4))
  var p = 0
  while p < surf.rgba.len:
    surf.rgba[p] = clearColor.r; surf.rgba[p + 1] = clearColor.g
    surf.rgba[p + 2] = clearColor.b; surf.rgba[p + 3] = clearColor.a
    p += 4

  var images = initTable[string, ref DecodedImage]()
  for a in assets:
    if a.dataBase64.len > 0:
      let img = decodedAssetCached(a.id, a.dataBase64)
      if img != nil: images[a.id] = img

  var savedAtlas: SwAtlasSnapshot
  if font != nil:
    savedAtlas = font.beginSwAtlas()
  defer:
    if font != nil:
      font.endSwAtlas(savedAtlas)

  let fullClip = SoftClip(rect: Rect(x: 0.0'f32, y: 0.0'f32, w: float32(logicalW), h: float32(logicalH)),
                          radii: CornerRadii(), hasRadii: false)
  var clipStack: seq[SoftClip] = @[]
  var layerStack: seq[SoftLayer] = @[]

  for cmd in cmds:
    let curClip = if clipStack.len == 0: fullClip else: clipStack[^1]
    case cmd.kind
    of cmdRect:
      let rad = if cmd.hasRadii: cmd.radii else: CornerRadii(topLeft: cmd.radius, topRight: cmd.radius, bottomRight: cmd.radius, bottomLeft: cmd.radius)
      let ew = if cmd.hasEdgeBorders: cmd.edgeWidths else: EdgeInsets(top: cmd.borderWidth, right: cmd.borderWidth, bottom: cmd.borderWidth, left: cmd.borderWidth)
      let ec = if cmd.hasEdgeBorders: cmd.edgeColors else: EdgeColors(top: cmd.borderColor, right: cmd.borderColor, bottom: cmd.borderColor, left: cmd.borderColor)
      surf.rasterRect(curClip, cmd.rect, rad, ew, cmd.fillColor, ec, cmd.blend)
    of cmdShadow: surf.rasterShadow(curClip, cmd.shadowRect, cmd.shadowRadii, cmd.offsetX, cmd.offsetY, cmd.blurRadius, cmd.spreadRadius, cmd.shadowColor, cmd.inset)
    of cmdGradient: surf.rasterGradient(curClip, cmd.gradRect, cmd.gradRadii, cmd.gradient, cmd.gradEdgeWidths, cmd.gradEdgeColors)
    of cmdImage: surf.rasterImage(curClip, cmd.imageRect, cmd.imageRadii, cmd.imageId, cmd.tint, images, cmd.blend, cmd.srcRect, cmd.hasSrcRect)
    of cmdPath:
      if cmd.closed and cmd.pathFillColor.a > 0'u8:
        if cmd.fillRule == frEvenOdd:
          surf.rasterPathEvenOdd(curClip, cmd.points, cmd.pathFillColor, cmd.blend)
        else:
          surf.rasterTris(curClip, triangulatePolygon(cmd.points), cmd.pathFillColor, cmd.blend)
      if cmd.strokeWidth > 0.0'f32 and cmd.strokeColor.a > 0'u8:
        surf.rasterTris(curClip, buildStrokeQuads(cmd.points, cmd.closed, cmd.strokeWidth,
                                                  int32(cmd.strokeCap), int32(cmd.strokeJoin),
                                                  cmd.dashArray), cmd.strokeColor, cmd.blend)
    of cmdText: surf.rasterText(curClip, font, cmd.x, cmd.y, cmd.lineHeight, cmd.text, cmd.fontSize, cmd.fontWeight, cmd.color, cmd.italic, cmd.monospace, cmd.letterSpacing)
    of cmdClipPush:
      let base = if clipStack.len == 0: fullClip else: clipStack[^1]
      let ix0 = max(base.rect.x, cmd.clipRect.x); let iy0 = max(base.rect.y, cmd.clipRect.y)
      let ix1 = min(base.rect.x + base.rect.w, cmd.clipRect.x + cmd.clipRect.w)
      let iy1 = min(base.rect.y + base.rect.h, cmd.clipRect.y + cmd.clipRect.h)
      var rnd = base.rounded
      if cmd.hasClipRadii:
        rnd.add((cmd.clipRect, cmd.clipRadii))
      clipStack.add(SoftClip(rect: Rect(x: ix0, y: iy0, w: max(0.0'f32, ix1 - ix0), h: max(0.0'f32, iy1 - iy0)),
                             radii: (if cmd.hasClipRadii: cmd.clipRadii else: CornerRadii()),
                             hasRadii: rnd.len > 0, rounded: rnd))
    of cmdClipPop:
      if clipStack.len > 0: discard clipStack.pop()
    of cmdLayerPush:
      layerStack.add(SoftLayer(savedRgba: surf.rgba, rect: cmd.layerRect, radii: cmd.layerRadii,
                               hasRadii: cmd.hasLayerRadii, opacity: cmd.layerOpacity,
                               blurRadius: cmd.backdropBlurRadius))
      let base = if clipStack.len == 0: fullClip else: clipStack[^1]
      let lr = if cmd.layerRect.w > 0.0'f32 and cmd.layerRect.h > 0.0'f32: cmd.layerRect else: base.rect
      let ix0 = max(base.rect.x, lr.x); let iy0 = max(base.rect.y, lr.y)
      let ix1 = min(base.rect.x + base.rect.w, lr.x + lr.w)
      let iy1 = min(base.rect.y + base.rect.h, lr.y + lr.h)
      var rnd = base.rounded
      if cmd.hasLayerRadii:
        rnd.add((lr, cmd.layerRadii))
      clipStack.add(SoftClip(rect: Rect(x: ix0, y: iy0, w: max(0.0'f32, ix1 - ix0), h: max(0.0'f32, iy1 - iy0)),
                             radii: (if cmd.hasLayerRadii: cmd.layerRadii else: CornerRadii()),
                             hasRadii: rnd.len > 0, rounded: rnd))
    of cmdLayerPop:
      popOneSoftwareLayer(surf, layerStack, clipStack, logicalW, logicalH)
  while layerStack.len > 0:
    popOneSoftwareLayer(surf, layerStack, clipStack, logicalW, logicalH)
  result = surf

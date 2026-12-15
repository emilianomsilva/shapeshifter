## Variant-safe DrawCmd field views (ProveField needs a discriminant case).

import contracts/[draw_cmd, geometry]

# Variant-safe field views (ProveField requires a case on the discriminant).
type
  RectView* = object
    rect*: Rect
    fillColor*, borderColor*: Color
    borderWidth*, radius*: float32
    radii*: CornerRadii
    hasRadii*: bool
    edgeWidths*: EdgeInsets
    edgeColors*: EdgeColors
    hasEdgeBorders*: bool
  ShadowView* = object
    shadowRect*: Rect
    shadowRadii*: CornerRadii
    offsetX*, offsetY*, blurRadius*, spreadRadius*: float32
    shadowColor*: Color
    inset*: bool
  TextView* = object
    x*, y*, lineHeight*, fontSize*, letterSpacing*: float32
    text*: string
    fontWeight*, fontRole*: int32
    color*: Color
    italic*, monospace*: bool
  PathView* = object
    points*: seq[float32]
    closed*: bool
    pathFillColor*, strokeColor*: Color
    strokeWidth*: float32
    strokeCap*: StrokeCapKind
    strokeJoin*: StrokeJoinKind
    dashArray*: seq[float32]
    fillRule*: FillRuleKind
  ImageView* = object
    imageRect*: Rect
    imageRadii*: CornerRadii
    imageId*: string
    tint*: Color
    srcRect*: Rect
    hasSrcRect*: bool
  ClipView* = object
    clipRect*: Rect
    clipRadii*: CornerRadii
    hasClipRadii*: bool
  LayerView* = object
    layerRect*: Rect
    layerRadii*: CornerRadii
    hasLayerRadii*: bool
    layerOpacity*, backdropBlurRadius*: float32

proc rectView*(c: DrawCmd): RectView =
  case c.kind
  of cmdRect:
    RectView(rect: c.rect, fillColor: c.fillColor, borderColor: c.borderColor,
      borderWidth: c.borderWidth, radius: c.radius, radii: c.radii,
      hasRadii: c.hasRadii, edgeWidths: c.edgeWidths, edgeColors: c.edgeColors,
      hasEdgeBorders: c.hasEdgeBorders)
  else: raise newException(ValueError, "cmd is not rect")

proc shadowView*(c: DrawCmd): ShadowView =
  case c.kind
  of cmdShadow:
    ShadowView(shadowRect: c.shadowRect, shadowRadii: c.shadowRadii,
      offsetX: c.offsetX, offsetY: c.offsetY, blurRadius: c.blurRadius,
      spreadRadius: c.spreadRadius, shadowColor: c.shadowColor, inset: c.inset)
  else: raise newException(ValueError, "cmd is not shadow")

proc textView*(c: DrawCmd): TextView =
  case c.kind
  of cmdText:
    TextView(x: c.x, y: c.y, lineHeight: c.lineHeight, fontSize: c.fontSize,
      letterSpacing: c.letterSpacing, text: c.text, fontWeight: c.fontWeight,
      fontRole: c.fontRole, color: c.color, italic: c.italic, monospace: c.monospace)
  else: raise newException(ValueError, "cmd is not text")

proc pathView*(c: DrawCmd): PathView =
  case c.kind
  of cmdPath:
    PathView(points: c.points, closed: c.closed, pathFillColor: c.pathFillColor,
      strokeColor: c.strokeColor, strokeWidth: c.strokeWidth, strokeCap: c.strokeCap,
      strokeJoin: c.strokeJoin, dashArray: c.dashArray, fillRule: c.fillRule)
  else: raise newException(ValueError, "cmd is not path")

proc imageView*(c: DrawCmd): ImageView =
  case c.kind
  of cmdImage:
    ImageView(imageRect: c.imageRect, imageRadii: c.imageRadii, imageId: c.imageId,
      tint: c.tint, srcRect: c.srcRect, hasSrcRect: c.hasSrcRect)
  else: raise newException(ValueError, "cmd is not image")

proc clipView*(c: DrawCmd): ClipView =
  case c.kind
  of cmdClipPush:
    ClipView(clipRect: c.clipRect, clipRadii: c.clipRadii, hasClipRadii: c.hasClipRadii)
  else: raise newException(ValueError, "cmd is not clipPush")

proc layerView*(c: DrawCmd): LayerView =
  case c.kind
  of cmdLayerPush:
    LayerView(layerRect: c.layerRect, layerRadii: c.layerRadii,
      hasLayerRadii: c.hasLayerRadii, layerOpacity: c.layerOpacity,
      backdropBlurRadius: c.backdropBlurRadius)
  else: raise newException(ValueError, "cmd is not layerPush")

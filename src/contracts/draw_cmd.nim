## Pure 2D drawing command contracts mirroring spec/draw_cmd_schema_v1.json & v2.0.0.
## Layer 1 (contracts): imports geometry and style only.

import ./geometry
import ./style

const
  DrawCmdSchemaVersion* = "1.0.0"   ## spec/draw_cmd_schema_v1.json
  DrawCmdSchemaVersionV2* = "2.0.0" ## spec/draw_cmd_schema_v2.json

type
  DrawCmdKind* = enum
    cmdRect
    cmdText
    cmdClipPush
    cmdClipPop
    cmdShadow
    cmdGradient
    cmdImage
    cmdPath
    cmdLayerPush ## ADR-015: offscreen group layer (true group opacity/blur)
    cmdLayerPop ## ADR-015: ends the matching cmdLayerPush

  StrokeCapKind* = enum
    scButt
    scRound
    scSquare

  StrokeJoinKind* = enum
    sjMiter
    sjRound
    sjBevel

  FillRuleKind* = enum
    frNonZero
    frEvenOdd

  DrawCmd* = object
    ## `blend`: 0=normal alpha-over SRC_ALPHA/ONE_MINUS_SRC_ALPHA,
    ## 1=additive SRC_ALPHA/ONE, 2=multiply DST_COLOR/ZERO. Meaningful for
    ## cmdRect/cmdImage/cmdPath; carried from Sprite2DNode.blend by the
    ## Scene2D compiler (Phase 18.1). Common field (variant branches cannot
    ## redeclare the same name in Nim).
    blend*: int32
    case kind*: DrawCmdKind
    of cmdRect:
      rect*: Rect
      fillColor*: Color
      borderColor*: Color
      borderWidth*: float32
      radius*: float32
      radii*: CornerRadii
      hasRadii*: bool
      edgeWidths*: EdgeInsets
      edgeColors*: EdgeColors
      hasEdgeBorders*: bool
    of cmdText:
      x*: float32          ## left edge of the line box, logical px
      y*: float32          ## top edge of the line box, logical px
      lineHeight*: float32 ## glyphs are vertically centered in the line box
      text*: string
      fontSize*: float32
      fontWeight*: int32
      color*: Color
      italic*: bool
      monospace*: bool
      letterSpacing*: float32 ## extra px after each glyph (0 = normal)
      fontRole*: int32 ## ADR-015: 0=primary family, 1=icon-font face (glyph icons)
    of cmdClipPush:
      clipRect*: Rect
      clipRadii*: CornerRadii ## ADR-015 rounded-rect clip; zero radii = square clip
      hasClipRadii*: bool
    of cmdClipPop:
      discard
    of cmdShadow:
      shadowRect*: Rect
      shadowRadii*: CornerRadii
      offsetX*: float32
      offsetY*: float32
      blurRadius*: float32
      spreadRadius*: float32
      shadowColor*: Color
      inset*: bool
    of cmdGradient:
      gradRect*: Rect
      gradRadii*: CornerRadii
      gradient*: GradientSpec
      gradEdgeWidths*: EdgeInsets
      gradEdgeColors*: EdgeColors
    of cmdImage:
      imageRect*: Rect
      imageRadii*: CornerRadii
      imageId*: string
      tint*: Color
      srcRect*: Rect ## ADR-015 BoxFit source crop in UV-normalized coords (0..1)
      hasSrcRect*: bool ## false = whole image (legacy behavior)
    of cmdLayerPush:
      layerRect*: Rect
      layerRadii*: CornerRadii
      hasLayerRadii*: bool
      layerOpacity*: float32 ## group opacity applied once at layer composite
      backdropBlurRadius*: float32 ## 0 = plain group opacity, >0 = frosted backdrop
    of cmdLayerPop:
      discard
    of cmdPath:
      points*: seq[float32] ## alternating x, y in logical px (flattened Beziers)
      closed*: bool
      pathFillColor*: Color
      strokeColor*: Color
      strokeWidth*: float32
      strokeCap*: StrokeCapKind ## ADR-015
      strokeJoin*: StrokeJoinKind ## ADR-015
      dashArray*: seq[float32] ## ADR-015 dash lengths (empty = solid)
      fillRule*: FillRuleKind ## ADR-015

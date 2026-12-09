## Pure visual styling contracts mirroring spec/ir_schema_v1.json.
## Layer 1 (contracts): imports geometry only.

import ./geometry

type
  TextAlign* = enum
    taLeft
    taCenter
    taRight

  TextVAlign* = enum
    tvTop
    tvCenter

  OverflowPolicy* = enum
    opEllipsis
    opClip
    opShrinkToFit

  CursorKind* = enum
    ckDefault
    ckPointer
    ckText

  VisualStyle* = object
    bgColor*: Color
    borderColor*: Color
    textColor*: Color
    selectionColor*: Color
    borderWidth*: float32 ## uniform border width, logical px
    radius*: float32      ## uniform corner radius, logical px
    fontSize*: float32    ## logical px
    lineHeight*: float32  ## logical px (CSS "normal" is baked as 1.2 * fontSize)
    fontWeight*: int32    ## CSS weight 100..900; MVP renders >= 600 as Bold
    opacity*: float32     ## 0.0 .. 1.0, multiplies every color alpha
    padding*: EdgeInsets
    textAlign*: TextAlign

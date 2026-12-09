## Pure 2D drawing command contracts mirroring spec/draw_cmd_schema_v1.json.
## Layer 1 (contracts): imports geometry only.

import ./geometry

const
  DrawCmdSchemaVersion* = "1.0.0" ## spec/draw_cmd_schema_v1.json

type
  DrawCmdKind* = enum
    cmdRect
    cmdText
    cmdClipPush
    cmdClipPop

  DrawCmd* = object
    case kind*: DrawCmdKind
    of cmdRect:
      rect*: Rect
      fillColor*: Color
      borderColor*: Color
      borderWidth*: float32
      radius*: float32
    of cmdText:
      x*: float32          ## left edge of the line box, logical px
      y*: float32          ## top edge of the line box, logical px
      lineHeight*: float32 ## glyphs are vertically centered in the line box
      text*: string
      fontSize*: float32
      fontWeight*: int32
      color*: Color
    of cmdClipPush:
      clipRect*: Rect
    of cmdClipPop:
      discard

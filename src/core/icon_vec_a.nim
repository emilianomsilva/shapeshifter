## Embedded-vector icon path builders, half A (core/navigation/actions).
## Layer 2 (core): imports contracts/[geometry, nodes] ONLY.
## Coordinates are in a 24-unit viewBox (divided by 24 at construction);
## stroke paths use strokeWidth 1.8/24 = 0.075 as a fraction of viewBox.
## Placeholder colors are white (draw recolors via useCurrentColor).

import std/math
import contracts/[geometry, nodes]

const
  IconStrokeFraction = 0.075'f32 ## 1.8/24
  IconWhite = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  IconClear = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)

func ni(v: float32): float32 {.inline.} =
  v / 24.0'f32

proc iconLine*(x1, y1, x2, y2: float32; stroke = true): VectorPathOp =
  ## Open 2-point polyline in 24-unit coordinates.
  let fill = if stroke: IconClear else: IconWhite
  let lineCol = if stroke: IconWhite else: IconClear
  let w = if stroke: IconStrokeFraction else: 0.0'f32
  VectorPathOp(points: @[ni(x1), ni(y1), ni(x2), ni(y2)], closed: false,
               fillColor: fill, strokeColor: lineCol, strokeWidth: w,
               strokeCap: 1'i32, strokeJoin: 1'i32)

proc iconPoly*(points: seq[float32]; closed: bool; filled: bool): VectorPathOp =
  ## Polyline/polygon from flat 24-unit (x, y) pairs.
  var norm = newSeqOfCap[float32](points.len)
  for v in points:
    norm.add(ni(v))
  let fill = if filled: IconWhite else: IconClear
  let lineCol = if filled: IconClear else: IconWhite
  let w = if filled: 0.0'f32 else: IconStrokeFraction
  VectorPathOp(points: norm, closed: closed, fillColor: fill,
               strokeColor: lineCol, strokeWidth: w,
               strokeCap: 1'i32, strokeJoin: 1'i32)

proc iconCircle*(cx, cy, r: float32; steps = 24; filled = true): VectorPathOp =
  ## Closed polygon approximating a circle, 24-unit center/radius.
  var pts = newSeqOfCap[float32](max(1, steps) * 2)
  for i in 0 ..< max(1, steps):
    let ang = 6.283185307179586'f32 * float32(i) / float32(max(1, steps))
    pts.add(cx + r * cos(ang))
    pts.add(cy + r * sin(ang))
  iconPoly(pts, true, filled)

proc iconRect*(x, y, w, h: float32; filled: bool): VectorPathOp =
  ## Closed rectangle polygon in 24-unit coordinates.
  iconPoly(@[x, y, x + w, y, x + w, y + h, x, y + h], true, filled)

proc iconPathsA*(kind: IconKind): seq[VectorPathOp] =
  ## Vector paths for half-A kinds; @[] for kinds in half B and ikNone.
  case kind
  of ikNone: discard
  of ikSettings:
    ## Gear approximation: outer ring + filled hub + 8 teeth spokes.
    result.add(iconCircle(12.0'f32, 12.0'f32, 8.5'f32, 24, false))
    result.add(iconCircle(12.0'f32, 12.0'f32, 3.0'f32, 24, true))
    result.add(iconLine(12.0'f32, 1.2'f32, 12.0'f32, 3.5'f32))
    result.add(iconLine(12.0'f32, 20.5'f32, 12.0'f32, 22.8'f32))
    result.add(iconLine(1.2'f32, 12.0'f32, 3.5'f32, 12.0'f32))
    result.add(iconLine(20.5'f32, 12.0'f32, 22.8'f32, 12.0'f32))
    result.add(iconLine(4.6'f32, 4.6'f32, 6.0'f32, 6.0'f32))
    result.add(iconLine(19.4'f32, 4.6'f32, 18.0'f32, 6.0'f32))
    result.add(iconLine(4.6'f32, 19.4'f32, 6.0'f32, 18.0'f32))
    result.add(iconLine(19.4'f32, 19.4'f32, 18.0'f32, 18.0'f32))
  of ikSearch:
    result.add(iconCircle(10.0'f32, 10.0'f32, 6.5'f32, 24, false))
    result.add(iconLine(14.6'f32, 14.6'f32, 20.0'f32, 20.0'f32))
  of ikHome:
    result.add(iconPoly(@[3.0'f32, 11.0'f32, 12.0'f32, 3.0'f32, 21.0'f32, 11.0'f32], false, false))
    result.add(iconRect(6.0'f32, 11.0'f32, 12.0'f32, 9.0'f32, false))
  of ikArrowLeft:
    result.add(iconLine(20.0'f32, 12.0'f32, 4.0'f32, 12.0'f32))
    result.add(iconPoly(@[10.0'f32, 6.0'f32, 4.0'f32, 12.0'f32, 10.0'f32, 18.0'f32], false, false))
  of ikArrowRight:
    result.add(iconLine(4.0'f32, 12.0'f32, 20.0'f32, 12.0'f32))
    result.add(iconPoly(@[14.0'f32, 6.0'f32, 20.0'f32, 12.0'f32, 14.0'f32, 18.0'f32], false, false))
  of ikArrowUp:
    result.add(iconLine(12.0'f32, 20.0'f32, 12.0'f32, 4.0'f32))
    result.add(iconPoly(@[6.0'f32, 10.0'f32, 12.0'f32, 4.0'f32, 18.0'f32, 10.0'f32], false, false))
  of ikArrowDown:
    result.add(iconLine(12.0'f32, 4.0'f32, 12.0'f32, 20.0'f32))
    result.add(iconPoly(@[6.0'f32, 14.0'f32, 12.0'f32, 20.0'f32, 18.0'f32, 14.0'f32], false, false))
  of ikChevronLeft:
    result.add(iconPoly(@[16.0'f32, 5.0'f32, 8.0'f32, 12.0'f32, 16.0'f32, 19.0'f32], false, false))
  of ikChevronRight:
    result.add(iconPoly(@[8.0'f32, 5.0'f32, 16.0'f32, 12.0'f32, 8.0'f32, 19.0'f32], false, false))
  of ikChevronDown:
    result.add(iconPoly(@[5.0'f32, 8.0'f32, 12.0'f32, 16.0'f32, 19.0'f32, 8.0'f32], false, false))
  of ikChevronUp:
    result.add(iconPoly(@[5.0'f32, 16.0'f32, 12.0'f32, 8.0'f32, 19.0'f32, 16.0'f32], false, false))
  of ikCheck:
    result.add(iconPoly(@[4.0'f32, 13.0'f32, 9.5'f32, 18.5'f32, 20.0'f32, 6.0'f32], false, false))
  of ikClose:
    result.add(iconLine(6.0'f32, 6.0'f32, 18.0'f32, 18.0'f32))
    result.add(iconLine(18.0'f32, 6.0'f32, 6.0'f32, 18.0'f32))
  of ikAdd:
    result.add(iconLine(12.0'f32, 5.0'f32, 12.0'f32, 19.0'f32))
    result.add(iconLine(5.0'f32, 12.0'f32, 19.0'f32, 12.0'f32))
  of ikRemove:
    result.add(iconLine(5.0'f32, 12.0'f32, 19.0'f32, 12.0'f32))
  of ikDelete:
    result.add(iconLine(4.0'f32, 6.0'f32, 20.0'f32, 6.0'f32))
    result.add(iconPoly(@[10.0'f32, 6.0'f32, 10.0'f32, 4.5'f32, 14.0'f32, 4.5'f32, 14.0'f32, 6.0'f32], false, false))
    result.add(iconPoly(@[6.0'f32, 6.0'f32, 18.0'f32, 6.0'f32, 17.0'f32, 20.0'f32, 7.0'f32, 20.0'f32], true, false))
    result.add(iconLine(10.0'f32, 10.0'f32, 10.0'f32, 17.0'f32))
    result.add(iconLine(12.0'f32, 10.0'f32, 12.0'f32, 17.0'f32))
    result.add(iconLine(14.0'f32, 10.0'f32, 14.0'f32, 17.0'f32))
  of ikEdit:
    ## Pencil approximation: diagonal body polygon + tip separating line.
    result.add(iconPoly(@[4.0'f32, 20.0'f32, 5.0'f32, 15.0'f32, 16.0'f32, 4.0'f32,
                         20.0'f32, 8.0'f32, 9.0'f32, 19.0'f32], true, false))
    result.add(iconLine(5.0'f32, 15.0'f32, 9.0'f32, 19.0'f32))
  of ikMenu, ikStar, ikStarOutline, ikPerson, ikWarning, ikInfo, ikError,
     ikFavorite, ikFavoriteOutline, ikLock, ikUnlock, ikVisibility,
     ikVisibilityOff, ikRefresh, ikDownload, ikUpload, ikFolder,
     ikFolderOpen, ikFile, ikImage, ikCamera, ikMic, ikVolumeOn,
     ikVolumeOff, ikPlay, ikPause, ikStop, ikMoreVertical,
     ikMoreHorizontal, ikSort, ikFilter, ikCalendar, ikClock, ikMail,
     ikPhone:
    discard

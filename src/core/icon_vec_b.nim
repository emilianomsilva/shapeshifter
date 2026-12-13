## Embedded-vector icon path builders, half B (media/misc + remaining kinds).
## Layer 2 (core): imports contracts/nodes, std/math,
## and ./icon_vec_a (shared path helpers) ONLY. Coordinates 24-unit viewBox.
## Approximations (documented): ikPhone handset = diagonal outline polygon;
## gear/live details live in icon_vec_a. Deprecated nothing; colors white.

import std/math
import contracts/nodes
import ./icon_vec_a

proc arcPts(cx, cy, r, a0Deg, a1Deg: float32; steps: int): seq[float32] =
  ## Flat 24-unit points along an arc (0 deg = east, clockwise in y-down).
  let n = max(1, steps)
  result = newSeqOfCap[float32](n * 2)
  for i in 0 .. n:
    let ang = (a0Deg + (a1Deg - a0Deg) * float32(i) / float32(n)) * 0.01745329252'f32
    result.add(cx + r * cos(ang))
    result.add(cy + r * sin(ang))

proc starPts(cx, cy, rOuter, rInner: float32): seq[float32] =
  ## 10-point star outline from -90 deg, alternating outer/inner radii.
  result = newSeqOfCap[float32](20)
  for i in 0 ..< 10:
    let r = if i mod 2 == 0: rOuter else: rInner
    let ang = (-90.0'f32 + float32(i) * 36.0'f32) * 0.01745329252'f32
    result.add(cx + r * cos(ang))
    result.add(cy + r * sin(ang))

proc heartPts(): seq[float32] =
  ## Classic heart outline (24-unit): bottom tip, symmetric lobes.
  @[12.0'f32, 21.0'f32, 4.0'f32, 14.5'f32, 3.0'f32, 10.0'f32, 5.0'f32, 6.0'f32,
    8.0'f32, 5.0'f32, 11.0'f32, 7.0'f32, 12.0'f32, 9.5'f32, 13.0'f32, 7.0'f32,
    16.0'f32, 5.0'f32, 19.0'f32, 6.0'f32, 21.0'f32, 10.0'f32, 20.0'f32, 14.5'f32]

proc eyePts(): seq[float32] =
  @[3.0'f32, 12.0'f32, 7.0'f32, 6.0'f32, 12.0'f32, 5.0'f32, 17.0'f32, 6.0'f32,
    21.0'f32, 12.0'f32, 17.0'f32, 18.0'f32, 12.0'f32, 19.0'f32, 7.0'f32, 18.0'f32]

proc iconPathsB*(kind: IconKind): seq[VectorPathOp] =
  ## Vector paths for half-B kinds; @[] for kinds in half A and ikNone.
  case kind
  of ikNone, ikSettings, ikSearch, ikHome, ikArrowLeft, ikArrowRight,
     ikArrowUp, ikArrowDown, ikChevronLeft, ikChevronRight, ikChevronDown,
     ikChevronUp, ikCheck, ikClose, ikAdd, ikRemove, ikDelete, ikEdit:
    discard
  of ikMenu:
    result.add(iconLine(4.0'f32, 6.0'f32, 20.0'f32, 6.0'f32))
    result.add(iconLine(4.0'f32, 12.0'f32, 20.0'f32, 12.0'f32))
    result.add(iconLine(4.0'f32, 18.0'f32, 20.0'f32, 18.0'f32))
  of ikStar:
    result.add(iconPoly(starPts(12.0'f32, 12.0'f32, 10.0'f32, 4.2'f32), true, true))
  of ikStarOutline:
    result.add(iconPoly(starPts(12.0'f32, 12.0'f32, 10.0'f32, 4.2'f32), true, false))
  of ikFavorite:
    ## AUDIT #14: a heart, not a duplicate star.
    result.add(iconPoly(heartPts(), true, true))
  of ikFavoriteOutline:
    result.add(iconPoly(heartPts(), true, false))
  of ikPerson:
    result.add(iconCircle(12.0'f32, 8.0'f32, 4.0'f32, 24, true))
    result.add(iconPoly(arcPts(12.0'f32, 20.0'f32, 7.0'f32, 180.0'f32, 360.0'f32, 12), true, true))
  of ikWarning:
    result.add(iconPoly(@[12.0'f32, 4.0'f32, 21.0'f32, 20.0'f32, 3.0'f32, 20.0'f32], true, false))
    result.add(iconLine(12.0'f32, 10.0'f32, 12.0'f32, 15.0'f32))
    result.add(iconCircle(12.0'f32, 17.5'f32, 1.1'f32, 12, true))
  of ikInfo:
    result.add(iconCircle(12.0'f32, 12.0'f32, 9.0'f32, 24, false))
    result.add(iconLine(12.0'f32, 11.0'f32, 12.0'f32, 17.0'f32))
    result.add(iconCircle(12.0'f32, 7.5'f32, 1.1'f32, 12, true))
  of ikError:
    result.add(iconCircle(12.0'f32, 12.0'f32, 9.0'f32, 24, false))
    result.add(iconLine(9.0'f32, 9.0'f32, 15.0'f32, 15.0'f32))
    result.add(iconLine(15.0'f32, 9.0'f32, 9.0'f32, 15.0'f32))
  of ikLock:
    result.add(iconRect(5.0'f32, 11.0'f32, 14.0'f32, 9.0'f32, true))
    result.add(iconPoly(arcPts(12.0'f32, 11.0'f32, 5.0'f32, 180.0'f32, 360.0'f32, 12), false, false))
  of ikUnlock:
    result.add(iconRect(5.0'f32, 12.0'f32, 14.0'f32, 8.0'f32, true))
    ## AUDIT #14: shackle stays inside the body width (was centered at x=16
    ## with r=5, sticking 2px past the right edge at x=21).
    result.add(iconPoly(arcPts(14.0'f32, 12.0'f32, 4.5'f32, 180.0'f32, 360.0'f32, 12), false, false))
  of ikVisibility:
    result.add(iconPoly(eyePts(), true, false))
    result.add(iconCircle(12.0'f32, 12.0'f32, 3.2'f32, 20, true))
  of ikVisibilityOff:
    result.add(iconPoly(eyePts(), true, false))
    result.add(iconCircle(12.0'f32, 12.0'f32, 3.2'f32, 20, true))
    result.add(iconLine(4.0'f32, 20.0'f32, 20.0'f32, 4.0'f32))
  of ikRefresh:
    result.add(iconPoly(arcPts(12.0'f32, 12.0'f32, 8.0'f32, -90.0'f32, 180.0'f32, 20), false, false))
    ## AUDIT #14: arrowhead tip lands exactly on the arc end (4,12).
    result.add(iconPoly(@[2.0'f32, 9.0'f32, 4.0'f32, 12.0'f32, 6.8'f32, 11.0'f32], false, false))
  of ikDownload:
    result.add(iconLine(12.0'f32, 4.0'f32, 12.0'f32, 15.0'f32))
    result.add(iconPoly(@[6.0'f32, 10.0'f32, 12.0'f32, 16.0'f32, 18.0'f32, 10.0'f32], false, false))
    result.add(iconPoly(@[4.0'f32, 15.0'f32, 4.0'f32, 20.0'f32, 20.0'f32, 20.0'f32, 20.0'f32, 15.0'f32], false, false))
  of ikUpload:
    ## AUDIT #14: stem stops at the tray rim instead of crossing its floor.
    result.add(iconLine(12.0'f32, 16.0'f32, 12.0'f32, 9.0'f32))
    result.add(iconPoly(@[6.0'f32, 14.0'f32, 12.0'f32, 8.0'f32, 18.0'f32, 14.0'f32], false, false))
    result.add(iconPoly(@[4.0'f32, 15.0'f32, 4.0'f32, 20.0'f32, 20.0'f32, 20.0'f32, 20.0'f32, 15.0'f32], false, false))
  of ikFolder:
    result.add(iconPoly(@[3.0'f32, 6.0'f32, 10.0'f32, 6.0'f32, 12.0'f32, 9.0'f32,
                         21.0'f32, 9.0'f32, 21.0'f32, 19.0'f32, 3.0'f32, 19.0'f32], true, false))
  of ikFolderOpen:
    result.add(iconPoly(@[3.0'f32, 6.0'f32, 10.0'f32, 6.0'f32, 12.5'f32, 9.5'f32,
                         21.0'f32, 9.5'f32, 21.0'f32, 12.0'f32, 3.0'f32, 12.0'f32], true, false))
    result.add(iconPoly(@[3.0'f32, 13.0'f32, 21.0'f32, 13.0'f32, 19.0'f32, 20.0'f32, 5.0'f32, 20.0'f32], true, false))
  of ikFile:
    result.add(iconPoly(@[7.0'f32, 3.0'f32, 16.0'f32, 3.0'f32, 19.0'f32, 6.0'f32,
                         19.0'f32, 21.0'f32, 7.0'f32, 21.0'f32], true, false))
    result.add(iconPoly(@[16.0'f32, 3.0'f32, 16.0'f32, 6.0'f32, 19.0'f32, 6.0'f32], false, false))
  of ikImage:
    result.add(iconRect(4.0'f32, 5.0'f32, 16.0'f32, 14.0'f32, false))
    result.add(iconCircle(8.5'f32, 9.0'f32, 1.8'f32, 16, true))
    result.add(iconPoly(@[5.0'f32, 18.0'f32, 10.0'f32, 12.0'f32, 13.0'f32, 15.0'f32,
                         16.0'f32, 11.0'f32, 19.0'f32, 18.0'f32], false, false))
  of ikCamera:
    result.add(iconRect(3.0'f32, 8.0'f32, 18.0'f32, 12.0'f32, false))
    result.add(iconPoly(@[9.0'f32, 8.0'f32, 10.0'f32, 5.0'f32, 14.0'f32, 5.0'f32, 15.0'f32, 8.0'f32], false, false))
    result.add(iconCircle(12.0'f32, 14.0'f32, 3.8'f32, 20, false))
    result.add(iconCircle(18.0'f32, 10.5'f32, 1.0'f32, 12, true))
  of ikMic:
    result.add(iconPoly(@[9.0'f32, 7.0'f32, 9.0'f32, 5.0'f32, 10.0'f32, 3.0'f32,
                         14.0'f32, 3.0'f32, 15.0'f32, 5.0'f32, 15.0'f32, 7.0'f32,
                         15.0'f32, 11.0'f32, 14.0'f32, 13.0'f32, 10.0'f32, 13.0'f32,
                         9.0'f32, 11.0'f32], true, true))
    result.add(iconPoly(arcPts(12.0'f32, 13.0'f32, 6.0'f32, 0.0'f32, 180.0'f32, 12), false, false))
    result.add(iconLine(12.0'f32, 19.0'f32, 12.0'f32, 21.5'f32))
    result.add(iconLine(8.0'f32, 21.5'f32, 16.0'f32, 21.5'f32))
  of ikVolumeOn:
    result.add(iconPoly(@[4.0'f32, 10.0'f32, 8.0'f32, 10.0'f32, 13.0'f32, 6.0'f32,
                         13.0'f32, 18.0'f32, 8.0'f32, 14.0'f32, 4.0'f32, 14.0'f32], true, true))
    result.add(iconPoly(arcPts(15.0'f32, 12.0'f32, 3.5'f32, -50.0'f32, 50.0'f32, 8), false, false))
    result.add(iconPoly(arcPts(15.0'f32, 12.0'f32, 6.5'f32, -50.0'f32, 50.0'f32, 8), false, false))
  of ikVolumeOff:
    result.add(iconPoly(@[4.0'f32, 10.0'f32, 8.0'f32, 10.0'f32, 13.0'f32, 6.0'f32,
                         13.0'f32, 18.0'f32, 8.0'f32, 14.0'f32, 4.0'f32, 14.0'f32], true, true))
    result.add(iconLine(16.0'f32, 9.0'f32, 21.0'f32, 15.0'f32))
    result.add(iconLine(21.0'f32, 9.0'f32, 16.0'f32, 15.0'f32))
  of ikPlay:
    result.add(iconPoly(@[8.0'f32, 5.0'f32, 19.0'f32, 12.0'f32, 8.0'f32, 19.0'f32], true, true))
  of ikPause:
    result.add(iconRect(7.0'f32, 5.0'f32, 3.5'f32, 14.0'f32, true))
    result.add(iconRect(13.5'f32, 5.0'f32, 3.5'f32, 14.0'f32, true))
  of ikStop:
    result.add(iconRect(6.0'f32, 6.0'f32, 12.0'f32, 12.0'f32, true))
  of ikMoreVertical:
    result.add(iconCircle(12.0'f32, 6.0'f32, 1.6'f32, 16, true))
    result.add(iconCircle(12.0'f32, 12.0'f32, 1.6'f32, 16, true))
    result.add(iconCircle(12.0'f32, 18.0'f32, 1.6'f32, 16, true))
  of ikMoreHorizontal:
    result.add(iconCircle(6.0'f32, 12.0'f32, 1.6'f32, 16, true))
    result.add(iconCircle(12.0'f32, 12.0'f32, 1.6'f32, 16, true))
    result.add(iconCircle(18.0'f32, 12.0'f32, 1.6'f32, 16, true))
  of ikSort:
    result.add(iconLine(9.0'f32, 20.0'f32, 9.0'f32, 5.0'f32))
    result.add(iconPoly(@[5.0'f32, 9.0'f32, 9.0'f32, 4.0'f32, 13.0'f32, 9.0'f32], false, false))
    result.add(iconLine(15.0'f32, 4.0'f32, 15.0'f32, 19.0'f32))
    result.add(iconPoly(@[11.0'f32, 15.0'f32, 15.0'f32, 20.0'f32, 19.0'f32, 15.0'f32], false, false))
  of ikFilter:
    result.add(iconPoly(@[4.0'f32, 5.0'f32, 20.0'f32, 5.0'f32, 14.0'f32, 12.0'f32,
                         14.0'f32, 19.0'f32, 10.0'f32, 19.0'f32, 10.0'f32, 12.0'f32], true, false))
  of ikCalendar:
    result.add(iconRect(4.0'f32, 6.0'f32, 16.0'f32, 14.0'f32, false))
    result.add(iconLine(4.0'f32, 10.0'f32, 20.0'f32, 10.0'f32))
    result.add(iconLine(8.0'f32, 4.0'f32, 8.0'f32, 8.0'f32))
    result.add(iconLine(16.0'f32, 4.0'f32, 16.0'f32, 8.0'f32))
  of ikClock:
    result.add(iconCircle(12.0'f32, 12.0'f32, 9.0'f32, 24, false))
    result.add(iconLine(12.0'f32, 12.0'f32, 12.0'f32, 7.0'f32))
    result.add(iconLine(12.0'f32, 12.0'f32, 15.5'f32, 13.5'f32))
  of ikMail:
    result.add(iconRect(3.0'f32, 6.0'f32, 18.0'f32, 12.0'f32, false))
    result.add(iconPoly(@[3.0'f32, 7.0'f32, 12.0'f32, 14.0'f32, 21.0'f32, 7.0'f32], false, false))
  of ikPhone:
    ## AUDIT #14: diagonal handset outline (was a filled crescent arch).
    result.add(iconPoly(@[5.0'f32, 4.0'f32, 8.5'f32, 4.0'f32, 9.5'f32, 7.5'f32,
                         7.5'f32, 9.5'f32, 10.5'f32, 12.5'f32, 13.5'f32, 15.5'f32,
                         15.5'f32, 13.0'f32, 18.0'f32, 14.0'f32, 18.0'f32, 17.5'f32,
                         15.0'f32, 20.0'f32, 10.0'f32, 17.0'f32, 6.0'f32, 13.0'f32,
                         4.0'f32, 8.0'f32], true, false))

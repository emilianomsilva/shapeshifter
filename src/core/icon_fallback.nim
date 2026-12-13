## Embedded-vector fallback specs for every IconKind (ADR-013).
## Layer 2 (core): imports contracts/nodes and ./[icon_vec_a, icon_vec_b] ONLY.

import contracts/nodes
import ./[icon_vec_a, icon_vec_b]

proc fallbackIconSpec*(kind: IconKind): IconSpec =
  ## Vector fallback spec: 24x24 viewBox, currentColor, RTL-mirrored arrows.
  var paths: seq[VectorPathOp] = @[]
  var mirror = false
  case kind
  of ikNone:
    discard
  of ikSettings, ikSearch, ikHome, ikArrowUp, ikArrowDown, ikChevronDown,
     ikChevronUp, ikCheck, ikClose, ikAdd, ikRemove, ikDelete, ikEdit:
    paths = iconPathsA(kind)
  of ikArrowLeft, ikArrowRight, ikChevronLeft, ikChevronRight:
    paths = iconPathsA(kind)
    mirror = true
  of ikMenu, ikStar, ikStarOutline, ikPerson, ikWarning, ikInfo, ikError,
     ikFavorite, ikFavoriteOutline, ikLock, ikUnlock, ikVisibility,
     ikVisibilityOff, ikRefresh, ikDownload, ikUpload, ikFolder,
     ikFolderOpen, ikFile, ikImage, ikCamera, ikMic, ikVolumeOn,
     ikVolumeOff, ikPlay, ikPause, ikStop, ikMoreVertical,
     ikMoreHorizontal, ikSort, ikFilter, ikCalendar, ikClock, ikMail,
     ikPhone:
    paths = iconPathsB(kind)
  IconSpec(kind: kind, source: iksVector, codepoint: 0'i32, fontRole: 0'i32,
           paths: paths, viewBoxW: 24.0'f32, viewBoxH: 24.0'f32,
           imageId: "", useCurrentColor: true, mirrorRtl: mirror)

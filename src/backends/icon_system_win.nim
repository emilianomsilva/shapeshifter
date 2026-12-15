## Windows Segoe MDL2 / Fluent icon codepoint table.
## Layer 3 (backends): imports contracts/nodes ONLY.

import contracts/nodes

proc windowsIconCodepoint*(kind: IconKind): int32 =
  ## Segoe MDL2 Assets / Fluent codepoints (high-confidence subset).
  ## Non-Windows builds always return 0 (no glyph source).
  result = 0'i32
  when defined(windows):
    case kind
    of ikMenu: result = 0xE700'i32
    of ikSettings: result = 0xE713'i32
    of ikSearch: result = 0xE721'i32
    of ikAdd: result = 0xE710'i32
    of ikRemove: result = 0xE738'i32
    of ikArrowLeft: result = 0xE72B'i32
    of ikArrowRight: result = 0xE72A'i32
    of ikArrowUp: result = 0xE74A'i32
    of ikArrowDown: result = 0xE74B'i32
    of ikChevronLeft: result = 0xE76B'i32
    of ikChevronRight: result = 0xE76C'i32
    of ikChevronUp: result = 0xE70E'i32
    of ikChevronDown: result = 0xE70D'i32
    of ikCheck: result = 0xE73E'i32
    of ikClose: result = 0xE8BB'i32
    of ikDelete: result = 0xE74D'i32
    of ikEdit: result = 0xE70F'i32
    of ikHome: result = 0xE80F'i32
    of ikStar: result = 0xE734'i32
    of ikRefresh: result = 0xE72C'i32
    of ikDownload: result = 0xE896'i32
    of ikUpload: result = 0xE898'i32
    of ikWarning: result = 0xE7BA'i32
    of ikInfo: result = 0xE946'i32
    of ikPerson: result = 0xE77B'i32
    of ikLock: result = 0xE72E'i32
    # AUDIT §3.1: extended Fluent/MDL2 subset (verified common assignments;
    # kinds without a confident codepoint stay on the vector fallback).
    of ikPlay: result = 0xE768'i32
    of ikPause: result = 0xE769'i32
    of ikStop: result = 0xE71A'i32
    of ikMic: result = 0xE720'i32
    of ikCamera: result = 0xE722'i32
    of ikFolder: result = 0xE8B7'i32
    of ikFile: result = 0xE8B5'i32
    of ikImage: result = 0xE8B9'i32
    of ikMail: result = 0xE715'i32
    of ikPhone: result = 0xE717'i32
    of ikCalendar: result = 0xE787'i32
    of ikClock: result = 0xE917'i32
    of ikFilter: result = 0xE71C'i32
    of ikMoreVertical: result = 0xE712'i32
    of ikMoreHorizontal: result = 0xE711'i32
    of ikStarOutline: result = 0xE735'i32
    of ikNone, ikFavorite, ikFavoriteOutline, ikError,
       ikUnlock, ikVisibility, ikVisibilityOff, ikFolderOpen,
       ikVolumeOn, ikVolumeOff, ikSort:
      discard
  else:
    discard kind

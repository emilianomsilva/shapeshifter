## System-first icon resolution (ADR-013): Windows Segoe Fluent/Media glyph
## codepoints, freedesktop Linux theme PNG/SVG lookup, macOS SF Symbols.
## Layer 3 (backends): imports contracts/nodes, ./font_stb, ./svg_path (Linux), stdlib ONLY.
## Misses fall back to embedded vectors (core/icon_fallback) in app layer.

import std/[base64, os, strutils, tables]
import contracts/nodes
import ./[font_stb, icon_system_win]
when defined(macosx):
  import ./icon_system_mac
export icon_system_win.windowsIconCodepoint
when not defined(windows) and not defined(macosx):
  import ./svg_path ## Linux theme SVG parsing (unused on Windows/macOS)

proc linuxIconThemeName*(kind: IconKind): string =
  ## Freedesktop icon theme name for a kind; "" when no plausible name.
  case kind
  of ikNone: result = ""
  of ikSettings: result = "preferences-system"
  of ikSearch: result = "system-search"
  of ikHome: result = "user-home"
  of ikArrowLeft: result = "go-previous"
  of ikArrowRight: result = "go-next"
  of ikArrowUp: result = "go-up"
  of ikArrowDown: result = "go-down"
  of ikChevronLeft: result = "go-previous"
  of ikChevronRight: result = "go-next"
  of ikChevronUp: result = "go-up"
  of ikChevronDown: result = "go-down"
  of ikCheck: result = "dialog-ok-apply"
  of ikClose: result = "window-close"
  of ikAdd: result = "list-add"
  of ikRemove: result = "list-remove"
  of ikDelete: result = "edit-delete"
  of ikEdit: result = "document-edit"
  of ikMenu: result = "open-menu"
  of ikStar: result = "starred"
  of ikStarOutline: result = "starred"
  of ikFavorite: result = "emblem-favorite"
  of ikFavoriteOutline: result = "emblem-favorite"
  of ikPerson: result = "user-info"
  of ikWarning: result = "dialog-warning"
  of ikInfo: result = "dialog-information"
  of ikError: result = "dialog-error"
  of ikLock: result = "system-lock-screen"
  of ikUnlock: result = "system-unlock"
  of ikVisibility: result = "eye-open"
  of ikVisibilityOff: result = "eye-closed"
  of ikRefresh: result = "view-refresh"
  of ikDownload: result = "browser-download"
  of ikUpload: result = "go-up"
  of ikFolder: result = "folder"
  of ikFolderOpen: result = "folder-open"
  of ikFile: result = "text-x-generic"
  of ikImage: result = "image-x-generic"
  of ikCamera: result = "camera-photo"
  of ikMic: result = "audio-input-microphone"
  of ikVolumeOn: result = "audio-volume-high"
  of ikVolumeOff: result = "audio-volume-muted"
  of ikPlay: result = "media-playback-start"
  of ikPause: result = "media-playback-pause"
  of ikStop: result = "media-playback-stop"
  of ikMoreVertical: result = "view-more-vertical"
  of ikMoreHorizontal: result = "view-more-horizontal"
  of ikSort: result = "view-sort-ascending"
  of ikFilter: result = "view-filter"
  of ikCalendar: result = "x-office-calendar"
  of ikClock: result = "clock"
  of ikMail: result = "mail-send"
  of ikPhone: result = "phone"

proc linuxIconThemeDirs(): seq[string] =
  ## Active freedesktop theme dirs (AUDIT §3.1): gtk-4.0 settings.ini theme
  ## first, then its Inherits= chain from index.theme, then hicolor — across
  ## ~/.local/share/icons, $XDG_DATA_DIRS, /usr/share/icons.
  var bases: seq[string] = @[getHomeDir() / ".local/share/icons"]
  let xdg = getEnv("XDG_DATA_DIRS")
  if xdg.len > 0:
    for part in xdg.split(':'):
      if part.len > 0: bases.add(part & "/icons")
  bases.add("/usr/local/share/icons")
  bases.add("/usr/share/icons")
  var themeName = ""
  let cfgPath = getHomeDir() / ".config/gtk-4.0/settings.ini"
  if fileExists(cfgPath):
    try:
      for line in readFile(cfgPath).splitLines():
        let t = line.strip()
        if t.startsWith("gtk-icon-theme-name"):
          let parts = t.split('=', 1)
          if parts.len == 2:
            themeName = parts[1].strip()
    except CatchableError:
      discard
  var queue: seq[string] = @[]
  if themeName.len > 0: queue.add(themeName)
  queue.add("hicolor")
  var seen: seq[string] = @[]
  var qi = 0
  while qi < queue.len:
    let th = queue[qi]; inc qi
    if th in seen: continue
    seen.add(th)
    for base in bases:
      let dir = base & "/" & th
      if dirExists(dir) and dir notin result:
        result.add(dir)
      let idxFile = dir & "/index.theme"
      if fileExists(idxFile):
        try:
          for line in readFile(idxFile).splitLines():
            let t = line.strip()
            if t.startsWith("Inherits="):
              for inh in t[9 .. ^1].split(','):
                let inhT = inh.strip()
                if inhT.len > 0 and inhT notin seen and inhT notin queue:
                  queue.add(inhT)
        except CatchableError:
          discard

var linuxIconCache {.threadvar.}: Table[string, string]

when not defined(windows) and not defined(macosx):
  type SvgIconCacheEntry = ref object
    ops: seq[VectorPathOp]
    currentColor: bool
  var svgIconCache {.threadvar.}: Table[string, SvgIconCacheEntry]
  const SvgIconCacheMax = 128

proc findLinuxIconFile*(name: string): string =
  ## First existing icon for a freedesktop name across the active theme
  ## chain (AUDIT §3.1: SVGs included — Adwaita/Breeze ship symbolic SVGs).
  if name.len == 0:
    return ""
  if name in linuxIconCache:
    return linuxIconCache[name]
  const SIZES = ["scalable", "256x256", "48x48", "32x32", "24x24", "16x16"]
  const CTXS = ["actions", "apps", "status", "places", "categories",
                "devices", "emblems", "mimetypes", "ui", "legacy"]
  let dirs = linuxIconThemeDirs()
  for base in dirs:
    for sz in SIZES:
      for ctx in CTXS:
        for ext in ["svg", "png"]:
          let cand = base & "/" & sz & "/" & ctx & "/" & name & "." & ext
          if fileExists(cand):
            linuxIconCache[name] = cand
            return cand
  for base in dirs:
    for ext in ["svg", "png"]:
      let cand = base & "/" & name & "." & ext
      if fileExists(cand):
        linuxIconCache[name] = cand
        return cand
  let pix = "/usr/share/pixmaps/" & name & ".png"
  if fileExists(pix):
    linuxIconCache[name] = pix
    return pix
  linuxIconCache[name] = ""
  ""

proc sfSymbolName*(kind: IconKind): string =
  ## SF Symbols system image name (macOS). "" when no plausible symbol.
  case kind
  of ikSettings: result = "gearshape"
  of ikSearch: result = "magnifyingglass"
  of ikHome: result = "house"
  of ikArrowLeft: result = "arrow.left"
  of ikArrowRight: result = "arrow.right"
  of ikArrowUp: result = "arrow.up"
  of ikArrowDown: result = "arrow.down"
  of ikChevronLeft: result = "chevron.left"
  of ikChevronRight: result = "chevron.right"
  of ikChevronUp: result = "chevron.up"
  of ikChevronDown: result = "chevron.down"
  of ikCheck: result = "checkmark"
  of ikClose: result = "xmark"
  of ikAdd: result = "plus"
  of ikRemove: result = "minus"
  of ikDelete: result = "trash"
  of ikEdit: result = "pencil"
  of ikMenu: result = "line.3.horizontal"
  of ikStar: result = "star.fill"
  of ikStarOutline: result = "star"
  of ikPerson: result = "person.fill"
  of ikWarning: result = "exclamationmark.triangle"
  of ikInfo: result = "info.circle"
  of ikError: result = "xmark.circle"
  of ikFavorite: result = "heart.fill"
  of ikFavoriteOutline: result = "heart"
  of ikLock: result = "lock.fill"
  of ikUnlock: result = "lock.open.fill"
  of ikVisibility: result = "eye"
  of ikVisibilityOff: result = "eye.slash"
  of ikRefresh: result = "arrow.clockwise"
  of ikDownload: result = "arrow.down.to.line"
  of ikUpload: result = "arrow.up.to.line"
  of ikFolder: result = "folder.fill"
  of ikFolderOpen: result = "folder"
  of ikFile: result = "doc"
  of ikImage: result = "photo"
  of ikCamera: result = "camera"
  of ikMic: result = "mic.fill"
  of ikVolumeOn: result = "speaker.wave.2.fill"
  of ikVolumeOff: result = "speaker.slash.fill"
  of ikPlay: result = "play.fill"
  of ikPause: result = "pause.fill"
  of ikStop: result = "stop.fill"
  of ikMoreVertical: result = "ellipsis.vertical"
  of ikMoreHorizontal: result = "ellipsis"
  of ikSort: result = "arrow.up.arrow.down"
  of ikFilter: result = "line.3.horizontal.decrease"
  of ikCalendar: result = "calendar"
  of ikClock: result = "clock"
  of ikMail: result = "envelope.fill"
  of ikPhone: result = "phone.fill"
  of ikNone: result = ""

proc resolveSystemIcon*(kind: IconKind): tuple[found: bool, spec: IconSpec] =
  ## Best available system icon: Windows Fluent glyph, macOS SF Symbol
  ## rendered via NSImage, Linux freedesktop theme SVG (parsed to vectors)
  ## or PNG. Misses fall back to embedded vectors in the app layer.
  result = (false, IconSpec(kind: ikNone, source: iksVector,
    codepoint: 0'i32, fontRole: 0'i32, paths: @[], viewBoxW: 0.0'f32,
    viewBoxH: 0.0'f32, imageId: "", useCurrentColor: false, mirrorRtl: false))
  when defined(windows):
    let cp = windowsIconCodepoint(kind)
    if cp > 0'i32:
      result = (true, IconSpec(kind: kind, source: iksGlyph, codepoint: cp,
        fontRole: 1'i32, paths: @[], viewBoxW: 24.0'f32, viewBoxH: 24.0'f32,
        imageId: "", useCurrentColor: true, mirrorRtl: false))
  elif defined(macosx):
    let symName = sfSymbolName(kind)
    if symName.len > 0:
      let pngB64 = macSymbolPngBase64(symName)
      if pngB64.len > 0:
        result = (true, IconSpec(kind: kind, source: iksImage,
          codepoint: 0'i32, fontRole: 0'i32, paths: @[], viewBoxW: 24.0'f32,
          viewBoxH: 24.0'f32, imageId: "sf:" & symName & ":" & pngB64,
          useCurrentColor: false, mirrorRtl: false))
  else:
    let themeName = linuxIconThemeName(kind)
    if themeName.len > 0:
      let path = findLinuxIconFile(themeName)
      if path.len > 0:
        let mirror = kind in {ikArrowLeft, ikArrowRight, ikChevronLeft, ikChevronRight}
        if path.endsWith(".svg"):
          var entry: SvgIconCacheEntry = nil
          if path in svgIconCache:
            entry = svgIconCache.getOrDefault(path)
          else:
            var svgText = ""
            try: svgText = readFile(path)
            except CatchableError: discard
            if svgText.len > 0:
              let parsed = parseSvgIcon(svgText)
              if parsed.ops.len > 0:
                entry = SvgIconCacheEntry(ops: parsed.ops,
                  currentColor: path.contains("symbolic") or svgHasCurrentColor(svgText))
                if svgIconCache.len >= SvgIconCacheMax: svgIconCache.clear()
                svgIconCache[path] = entry
          if entry != nil:
            result = (true, IconSpec(kind: kind, source: iksVector,
              codepoint: 0'i32, fontRole: 0'i32, paths: entry.ops,
              viewBoxW: 24.0'f32, viewBoxH: 24.0'f32, imageId: "",
              useCurrentColor: entry.currentColor, mirrorRtl: mirror))
        else:
          result = (true, IconSpec(kind: kind, source: iksImage,
            codepoint: 0'i32, fontRole: 0'i32, paths: @[], viewBoxW: 24.0'f32,
            viewBoxH: 24.0'f32, imageId: "sysicon:" & path,
            useCurrentColor: false, mirrorRtl: mirror))

proc systemIconAsset*(spec: IconSpec): tuple[ok: bool, asset: ImageAsset] =
  ## Loads a "sysicon:<path>" image spec into a base64 ImageAsset.
  result = (false, ImageAsset(id: "", mimeType: "", dataBase64: ""))
  if spec.source != iksImage:
    return result
  if spec.imageId.startsWith("sf:"):
    ## macOS SF Symbol already rendered to PNG base64 by resolveSystemIcon.
    let sep = spec.imageId.find(':', 3)
    if sep > 3:
      result = (true, ImageAsset(id: spec.imageId, mimeType: "image/png",
                                 dataBase64: spec.imageId[sep + 1 .. ^1]))
    return result
  if not spec.imageId.startsWith("sysicon:"):
    return result
  let path = spec.imageId[8 .. ^1]
  if not fileExists(path):
    return result
  var bytes = ""
  try:
    bytes = readFile(path)
  except CatchableError:
    return result
  let mime =
    if path.endsWith(".png"): "image/png"
    elif path.endsWith(".jpg") or path.endsWith(".jpeg"): "image/jpeg"
    elif path.endsWith(".gif"): "image/gif"
    else: ""
  if mime.len == 0:
    return result
  result = (true, ImageAsset(id: spec.imageId, mimeType: mime,
                             dataBase64: encode(bytes)))

proc registerSystemIconFont*(eng: FontEngine): bool =
  ## Registers the OS icon font (Windows Fluent/MDL2, macOS SFNS) as a
  ## fallback face so glyph specs (fontRole 1) can rasterize. Linux: false.
  if eng == nil:
    return false
  when defined(windows) or defined(macosx):
    var path = ""
    when defined(windows):
      for cand in @["C:/Windows/Fonts/SegFluentIcons.ttf", "C:/Windows/Fonts/segoeMDL2.ttf"]:
        if fileExists(cand):
          path = cand
          break
    else:
      if fileExists("/System/Library/Fonts/SFNS.ttf"):
        path = "/System/Library/Fonts/SFNS.ttf"
    if path.len == 0:
      return false
    try:
      eng.registerFallbackFontBytes(readFile(path))
    except CatchableError:
      return false
    result = true
  else:
    false

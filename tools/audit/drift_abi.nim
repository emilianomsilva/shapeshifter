## C ABI drift guard: `include/shapeshifter_abi.h` must declare every
## `{.exportc.}` proc in `tools/wasm/shapeshifter_wasm.nim` plus only the
## documented runtime helpers (NimMain, NimDestroyGlobals) and WASI allocator
## exports, and keep `#define`/enum ordinals in sync with Nim contracts and host.js.
import std/[os, strutils, tables, sets]
import ./drift_checks
const
  HeaderPath = "include/shapeshifter_abi.h"
  WasmPath = "tools/wasm/shapeshifter_wasm.nim"
  SerializePath = "tools/wasm/wasm_serialize.nim"
  HostJsPath = "tools/wasm/host/host.js"
  RuntimePrototypes = ["malloc", "free", "NimMain", "NimDestroyGlobals"]
  EnumSpecs = [
    (path: "src/contracts/draw_cmd.nim", nimEnum: "DrawCmdKind", nimPrefix: "cmd", tag: "ss_drawcmd_kind", cPrefix: "SS_DRAWCMD_"),
    (path: "src/contracts/events.nim", nimEnum: "UiEventKind", nimPrefix: "ev", tag: "ss_event_kind", cPrefix: "SS_EVENT_"),
    (path: "src/contracts/events.nim", nimEnum: "KeyAction", nimPrefix: "ka", tag: "ss_key_action", cPrefix: "SS_KEY_"),
    (path: "src/contracts/style.nim", nimEnum: "GradientKind", nimPrefix: "gk", tag: "ss_gradient_kind", cPrefix: "SS_GRADIENT_"),
    (path: "src/contracts/os_types.nim", nimEnum: "A11yRole", nimPrefix: "ar", tag: "ss_a11y_role", cPrefix: "SS_A11Y_ROLE_")]
type
  EnumMember = tuple[name: string; value: int]
  HeaderEnum = object
    tag, alias: string
    members: seq[EnumMember]
  HeaderDefine = object
    name: string
    value: int
    valid: bool
func isIdent(s: string): bool =
  if s.len == 0 or s[0] notin {'a'..'z', 'A'..'Z', '_'}: return false
  for ch in s:
    if ch notin {'a'..'z', 'A'..'Z', '0'..'9', '_'}: return false
  result = true
func parseSignedInt(s: string; ok: var bool): int =
  let t = s.strip()
  ok = t.len > 0
  var i = 0
  var neg = false
  if ok and t[0] in {'-', '+'}:
    neg = t[0] == '-'; i = 1
  if i >= t.len: ok = false
  while ok and i < t.len:
    if t[i] notin Digits: ok = false; break
    result = result * 10 + ord(t[i]) - ord('0'); inc i
  if neg: result = -result
func stripCComments(text: string): string =
  var i = 0
  while i < text.len:
    if text[i] == '/' and i + 1 < text.len and text[i + 1] == '*':
      i += 2
      while i + 1 < text.len and not (text[i] == '*' and text[i + 1] == '/'): inc i
      i = min(i + 2, text.len); result.add(' ')
    elif text[i] == '/' and i + 1 < text.len and text[i + 1] == '/':
      while i < text.len and text[i] != '\n': inc i
    else:
      result.add(text[i]); inc i
func stripCPreprocessor(text: string): string =
  for line in text.splitLines():
    if not line.strip().startsWith("#"): result.add(line & "\n")
proc parseHeaderPrototypes(text: string): seq[string] =
  for stmt in stripCPreprocessor(stripCComments(text)).split(';'):
    let s = stmt.strip()
    let paren = s.find('(')
    if paren < 0 or s.find(')', paren) < 0: continue
    var j = paren - 1
    while j >= 0 and s[j] in {' ', '\t', '\r', '\n'}: dec j
    let endIdx = j
    while j >= 0 and s[j] in {'a'..'z', 'A'..'Z', '0'..'9', '_'}: dec j
    if endIdx > j: result.add(s[j + 1 .. endIdx])
proc parseHeaderEnums(text: string): seq[HeaderEnum] =
  let clean = stripCPreprocessor(stripCComments(text))
  var pos = 0
  while true:
    let hit = clean.find("typedef enum", pos)
    if hit < 0: break
    let brace = clean.find('{', hit)
    let close = if brace >= 0: clean.find('}', brace) else: -1
    let semi = if close >= 0: clean.find(';', close) else: -1
    if brace < 0 or close < 0 or semi < 0: break
    let tag = clean[hit + "typedef enum".len ..< brace].strip()
    let alias = clean[close + 1 ..< semi].strip()
    var members: seq[EnumMember] = @[]
    for part in clean[brace + 1 ..< close].split(','):
      let raw = part.strip()
      if raw.len == 0: continue
      let eq = raw.find('=')
      if eq < 0:
        if isIdent(raw):
          let nextVal = if members.len == 0: 0 else: members[^1].value + 1
          members.add((name: raw, value: nextVal))
      else:
        var ok = false
        let val = parseSignedInt(raw[eq + 1 .. ^1], ok)
        if ok: members.add((name: raw[0 ..< eq].strip(), value: val))
    result.add(HeaderEnum(tag: tag, alias: alias, members: members))
    pos = semi + 1
proc parseHeaderDefines(text: string): seq[HeaderDefine] =
  for line in text.splitLines():
    let s = line.strip()
    if not s.startsWith("#define"): continue
    let parts = s["#define".len .. ^1].strip().splitWhitespace()
    if parts.len < 2 or not parts[0].startsWith("SS_"): continue
    var ok = false
    let val = parseSignedInt(parts[1].replace("(", "").replace(")", ""), ok)
    result.add(HeaderDefine(name: parts[0], value: val, valid: ok))
proc parseExportcNames(path: string): seq[string] =
  if not fileExists(path): return @[]
  var pending = ""
  var inBlock = false
  for rawLine in splitLines(readFile(path)):
    let line = stripCommentAndStrings(rawLine, inBlock, false).strip()
    if line.len == 0: continue
    if line.startsWith("proc "): pending = line
    elif pending.len > 0: pending.add(" " & line)
    else: continue
    if "{.exportc" notin pending:
      if "=" in line: pending = ""
      continue
    var name = ""
    for ch in pending[5 .. ^1]:
      if ch in {'(', '*', ':', ' ', '\t', '['}: break
      name.add(ch)
    if name.len > 0 and name notin result: result.add(name)
    pending = ""
proc parseNimEnum(path, enumName: string): seq[string] =
  if not fileExists(path): return @[]
  var inEnum = false
  var enumIndent = 0
  for rawLine in readFile(path).splitLines():
    let stripped = rawLine.split("##")[0].split('#')[0].strip()
    if not inEnum:
      if stripped.startsWith(enumName) and "= enum" in stripped:
        inEnum = true
        enumIndent = rawLine.len - rawLine.strip(leading = true, trailing = false).len
        let after = stripped[(stripped.find("= enum") + 6) .. ^1].strip()
        for part in after.split(','):
          let tok = part.split('=')[0].strip()
          if tok.len > 0 and tok != "enum" and isIdent(tok): result.add(tok)
      continue
    if stripped.len == 0: continue
    if rawLine.len - rawLine.strip(leading = true, trailing = false).len <= enumIndent:
      inEnum = false
      continue
    for part in stripped.split(','):
      let tok = part.split('=')[0].strip()
      if tok.len > 0 and isIdent(tok): result.add(tok)
proc collectNimIntConsts(path: string): Table[string, int] =
  result = initTable[string, int]()
  if not fileExists(path): return
  for rawLine in readFile(path).splitLines():
    let line = rawLine.split("##")[0].split('#')[0].strip()
    let eq = line.find('=')
    if eq < 0: continue
    var name = line[0 ..< eq].strip()
    if name.endsWith("*"): name = name[0 ..< name.len - 1].strip()
    var val = line[eq + 1 .. ^1].strip()
    let quote = val.find('\'')
    if quote >= 0: val = val[0 ..< quote].strip()
    var ok = false
    let num = parseSignedInt(val, ok)
    if isIdent(name) and ok: result[name] = num
proc nimInt(consts: Table[string, int]; name, path: string; errors: var seq[string]): int =
  if consts.hasKey(name): return consts[name]
  errors.add(path & ": missing integer const `" & name & "`")
func upperSnake(s: string): string =
  for i, ch in s:
    if ch in {'A'..'Z'}:
      if i > 0 and s[i - 1] in {'a'..'z', '0'..'9'}: result.add('_')
      result.add(ch)
    else: result.add(ch.toUpperAscii())
func nimEnumMembers(variants: seq[string]; nimPrefix, cPrefix: string): seq[EnumMember] =
  for i, variant in variants:
    let suffix = if variant.startsWith(nimPrefix): variant[nimPrefix.len .. ^1] else: variant
    result.add((name: cPrefix & upperSnake(suffix), value: i))
proc parseJsObjectInts(text, constName: string): seq[EnumMember] =
  let start = text.find("const " & constName & " =")
  if start < 0: return @[]
  let openBrace = text.find('{', start)
  let closeBrace = if openBrace >= 0: text.find('}', openBrace) else: -1
  if openBrace < 0 or closeBrace < 0: return @[]
  for part in text[openBrace + 1 ..< closeBrace].split(','):
    let colon = part.find(':')
    if colon < 0: continue
    let key = part[0 ..< colon].strip().replace("\"", "").replace("'", "")
    var ok = false
    let val = parseSignedInt(part[colon + 1 .. ^1].strip(), ok)
    if ok and key.len > 0: result.add((name: key, value: val))
proc parseJsArrayCount(text, constName: string): int =
  let start = text.find("const " & constName & " =")
  if start < 0: return 0
  let openBracket = text.find('[', start)
  let closeBracket = if openBracket >= 0: text.find(']', openBracket) else: -1
  if openBracket < 0 or closeBracket < 0: return 0
  for part in text[openBracket + 1 ..< closeBracket].split(','):
    if part.strip().len > 0: inc result
proc checkMembers(path, label: string; actual, expected: seq[EnumMember];
                  source: string; errors: var seq[string]; qualify: bool) =
  var actualByName = initTable[string, int]()
  for m in actual:
    if actualByName.hasKey(m.name): errors.add(path & ": duplicate `" & m.name & "` in " & label)
    actualByName[m.name] = m.value
  var expectedNames = initHashSet[string]()
  for e in expected:
    expectedNames.incl(e.name)
    let shown = if qualify: label & "." & e.name else: e.name
    if not actualByName.hasKey(e.name):
      errors.add(path & ": " & label & " missing `" & e.name & "` = " & $e.value & " (" & source & ")")
    elif actualByName[e.name] != e.value:
      errors.add(path & ": " & shown & " = " & $actualByName[e.name] & ", expected " & $e.value & " (" & source & ")")
  for m in actual:
    if m.name notin expectedNames:
      errors.add(path & ": " & label & " stale `" & m.name & "` = " & $m.value & " (no match in " & source & ")")
proc checkHeaderEnum(enums: Table[string, HeaderEnum]; tag: string;
                     expected: seq[EnumMember]; source: string; errors: var seq[string]) =
  if not enums.hasKey(tag):
    errors.add(HeaderPath & ": missing typedef enum `" & tag & "` (expected from " & source & ")")
    return
  checkMembers(HeaderPath, tag, enums[tag].members, expected, source, errors, false)
proc pointerKindMembers(eventsPath: string; errors: var seq[string]): seq[EnumMember] =
  let text = if fileExists(eventsPath): readFile(eventsPath) else: ""
  for line in text.splitLines():
    if "pointerKind*: int32" notin line: continue
    let hash = line.find("##")
    if hash < 0: break
    for part in line[hash + 2 .. ^1].split(','):
      let eq = part.find('=')
      if eq < 0: continue
      var ok = false
      let val = parseSignedInt(part[0 ..< eq], ok)
      let label = part[eq + 1 .. ^1].strip().toLowerAscii()
      if ok and label.len > 0:
        result.add((name: "SS_POINTER_KIND_" & label.toUpperAscii(), value: val))
    break
  if result.len == 0:
    errors.add("src/contracts/events.nim: missing pointerKind ordinal comment `0=mouse, 1=touch, 2=pen` (ABI drift guard)")
proc checkJsNimEnum(rootDir, hostText, relPath, nimEnum, jsConst: string; errors: var seq[string]) =
  let variants = parseNimEnum(rootDir / relPath, nimEnum)
  if variants.len == 0: return
  let actual = parseJsObjectInts(hostText, jsConst)
  if actual.len == 0:
    errors.add(HostJsPath & ": missing or empty object `" & jsConst & "`")
    return
  var expected: seq[EnumMember] = @[]
  for i, v in variants: expected.add((name: v, value: i))
  checkMembers(HostJsPath, jsConst, actual, expected, relPath & " " & nimEnum, errors, true)
proc auditAbiGuards*(rootDir: string; errors: var seq[string]) =
  let headerPath = rootDir / HeaderPath
  let serializePath = rootDir / SerializePath
  if not fileExists(headerPath) and not fileExists(serializePath): return
  if not fileExists(headerPath):
    errors.add(HeaderPath & ": missing (needed for C ABI drift guard)"); return
  let wasmPath = rootDir / WasmPath
  if not fileExists(wasmPath):
    errors.add(WasmPath & ": missing (needed for C ABI drift guard)"); return
  let headerText = readFile(headerPath)
  let protos = parseHeaderPrototypes(headerText)
  let exports = parseExportcNames(wasmPath)
  if exports.len == 0:
    errors.add(WasmPath & ": no {.exportc.} procs found (C ABI drift guard)")
  else:
    for name in exports:
      if name notin protos:
        errors.add(WasmPath & ": {.exportc.} proc `" & name & "` has no prototype in " & HeaderPath)
    for name in protos:
      if name notin exports and name notin RuntimePrototypes:
        errors.add(HeaderPath & ": stale prototype `" & name & "` (no {.exportc.} proc in " & WasmPath & ")")
  let nimWasm = collectNimIntConsts(wasmPath)
  let nimSer = collectNimIntConsts(serializePath)
  let vAbi = nimInt(nimWasm, "SsAbiVersion", WasmPath, errors)
  let vNoScreen = nimInt(nimWasm, "SsErrNoScreen", WasmPath, errors)
  let vEngine = nimInt(nimWasm, "SsErrEngine", WasmPath, errors)
  let vBadArg = nimInt(nimWasm, "SsErrBadArg", WasmPath, errors)
  let vCmdFloats = nimInt(nimSer, "SsCmdFloats", SerializePath, errors)
  let vEventFloats = nimInt(nimSer, "SsEventFloats", SerializePath, errors)
  let vA11yFloats = nimInt(nimSer, "SsA11yFloats", SerializePath, errors)
  let expectedDefines = [
    (name: "SS_ABI_VERSION", value: vAbi, source: WasmPath & " SsAbiVersion"),
    (name: "SS_OK", value: 0, source: "ABI v2 success status"),
    (name: "SS_ERR_NO_SCREEN", value: vNoScreen, source: WasmPath & " SsErrNoScreen"),
    (name: "SS_ERR_ENGINE", value: vEngine, source: WasmPath & " SsErrEngine"),
    (name: "SS_ERR_BAD_ARG", value: vBadArg, source: WasmPath & " SsErrBadArg"),
    (name: "SS_CMD_FLOATS", value: vCmdFloats, source: SerializePath & " SsCmdFloats"),
    (name: "SS_EVENT_FLOATS", value: vEventFloats, source: SerializePath & " SsEventFloats"),
    (name: "SS_A11Y_FLOATS", value: vA11yFloats, source: SerializePath & " SsA11yFloats")]
  let defines = parseHeaderDefines(headerText)
  var defineByName = initTable[string, HeaderDefine]()
  for d in defines:
    if defineByName.hasKey(d.name): errors.add(HeaderPath & ": duplicate #define `" & d.name & "`")
    defineByName[d.name] = d
  var expectedDefineNames = initHashSet[string]()
  for e in expectedDefines:
    expectedDefineNames.incl(e.name)
    if not defineByName.hasKey(e.name):
      errors.add(HeaderPath & ": missing #define " & e.name & " = " & $e.value & " (" & e.source & ")")
    else:
      let d = defineByName[e.name]
      if not d.valid: errors.add(HeaderPath & ": #define " & e.name & " has non-integer value")
      elif d.value != e.value:
        errors.add(HeaderPath & ": " & e.name & " = " & $d.value & ", expected " & $e.value & " (" & e.source & ")")
  for d in defines:
    if d.name notin expectedDefineNames: errors.add(HeaderPath & ": stale #define " & d.name)
  let parsedEnums = parseHeaderEnums(headerText)
  var headerEnums = initTable[string, HeaderEnum]()
  for e in parsedEnums:
    if headerEnums.hasKey(e.tag): errors.add(HeaderPath & ": duplicate typedef enum `" & e.tag & "`")
    if e.alias != e.tag:
      errors.add(HeaderPath & ": typedef enum `" & e.tag & "` alias `" & e.alias & "` must match tag")
    headerEnums[e.tag] = e
  var expectedTags = initHashSet[string]()
  for spec in EnumSpecs:
    expectedTags.incl(spec.tag)
    let variants = parseNimEnum(rootDir / spec.path, spec.nimEnum)
    if variants.len == 0:
      errors.add(spec.path & ": missing or empty enum `" & spec.nimEnum & "` (ABI drift guard)")
    else:
      checkHeaderEnum(headerEnums, spec.tag, nimEnumMembers(variants, spec.nimPrefix, spec.cPrefix), spec.path & " " & spec.nimEnum, errors)
  let blendExpected: seq[EnumMember] = @[
    (name: "SS_BLEND_NORMAL", value: 0), (name: "SS_BLEND_ADDITIVE", value: 1), (name: "SS_BLEND_MULTIPLY", value: 2)]
  expectedTags.incl("ss_blend_mode")
  checkHeaderEnum(headerEnums, "ss_blend_mode", blendExpected, "src/contracts/draw_cmd.nim DrawCmd.blend", errors)
  let pointerExpected = pointerKindMembers(rootDir / "src/contracts/events.nim", errors)
  expectedTags.incl("ss_pointer_kind")
  if pointerExpected.len > 0:
    checkHeaderEnum(headerEnums, "ss_pointer_kind", pointerExpected, "src/contracts/events.nim UiEvent.pointerKind", errors)
  for e in parsedEnums:
    if e.tag notin expectedTags: errors.add(HeaderPath & ": stale typedef enum `" & e.tag & "`")
  let hostPath = rootDir / HostJsPath
  if not fileExists(hostPath):
    errors.add(HostJsPath & ": missing (needed for ABI constant cross-check)"); return
  let hostText = readFile(hostPath)
  let abiExpected = [
    (name: "version", value: vAbi, source: WasmPath & " SsAbiVersion"),
    (name: "cmdFloats", value: vCmdFloats, source: SerializePath & " SsCmdFloats"),
    (name: "eventFloats", value: vEventFloats, source: SerializePath & " SsEventFloats"),
    (name: "a11yFloats", value: vA11yFloats, source: SerializePath & " SsA11yFloats")]
  let abiActual = parseJsObjectInts(hostText, "ABI")
  if abiActual.len == 0: errors.add(HostJsPath & ": missing or empty object `ABI`")
  else:
    var abiMap = initTable[string, int]()
    for m in abiActual: abiMap[m.name] = m.value
    for e in abiExpected:
      if not abiMap.hasKey(e.name): errors.add(HostJsPath & ": ABI missing `" & e.name & "` (" & e.source & ")")
      elif abiMap[e.name] != e.value:
        errors.add(HostJsPath & ": ABI." & e.name & " = " & $abiMap[e.name] & ", expected " & $e.value & " (" & e.source & ")")
  checkJsNimEnum(rootDir, hostText, "src/contracts/draw_cmd.nim", "DrawCmdKind", "DRAW_CMD_KIND", errors)
  checkJsNimEnum(rootDir, hostText, "src/contracts/events.nim", "KeyAction", "KEY_ACTION", errors)
  checkJsNimEnum(rootDir, hostText, "src/contracts/style.nim", "GradientKind", "GRADIENT_KIND", errors)
  let blendCount = parseJsArrayCount(hostText, "BLEND_MODES")
  if blendCount != blendExpected.len:
    errors.add(HostJsPath & ": BLEND_MODES has " & $blendCount & " entries, expected " & $blendExpected.len & " (ss_blend_mode)")

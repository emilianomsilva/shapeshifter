## nim.cfg strictness guard (AUDIT IMP-03).
## The compiler policy in nim.cfg is load-bearing for every quality gate, but
## nothing asserted it: deleting a promotion line silently weakens all builds
## while `nimble audit` stays green. This module pins the required token set
## and forbids warning/hint demotions in every config-like file.

import std/[os, strutils]
import ./drift_checks

const
  RequiredCfgTokens* = [
    "--mm:orc", "--panics:on", "--experimental:strictFuncs", "--styleCheck:error",
    "--warnings:on", "--hints:on",
    "--hintAsError:ConvFromXtoItselfNotNeeded:on",
    "--hintAsError:ConvToBaseNotNeeded:on",
    "--hintAsError:DuplicateModuleImport:on",
    "--hintAsError:ExprAlwaysX:on",
    "--hintAsError:XDeclaredButNotUsed:on",
    "--warningAsError:AboveMaxSizeSet:on",
    "--warningAsError:AnyEnumConv:on",
    "--warningAsError:BareExcept:on",
    "--warningAsError:CannotOpenFile:on",
    "--warningAsError:CannotOpen:on",
    "--warningAsError:CaseTransition:on",
    "--warningAsError:CastSizes:on",
    "--warningAsError:ConfigDeprecated:on",
    "--warningAsError:CStringConv:on",
    "--warningAsError:CycleCreated:on",
    "--warningAsError:Deprecated:on",
    "--warningAsError:Destructor:on",
    "--warningAsError:DotLikeOps:on",
    "--warningAsError:EachIdentIsTuple:on",
    "--warningAsError:Effect:on",
    "--warningAsError:EnumConv:on",
    "--warningAsError:GcMem:on",
    "--warningAsError:GcUnsafe2:on",
    "--warningAsError:GlobalVarConstructorTemporary:on",
    "--warningAsError:HoleEnumConv:on",
    "--warningAsError:IgnoredSymbolInjection:on",
    "--warningAsError:ImplicitCyclicImport:on",
    "--warningAsError:ImplicitDefaultValue:on",
    "--warningAsError:ImplicitRangeConversion:on",
    "--warningAsError:ImplicitTemplateRedefinition:on",
    "--warningAsError:IndexCheck:on",
    "--warningAsError:InheritFromException:on",
    "--warningAsError:InvalidCmpOp:on",
    "--warningAsError:LockLevel:on",
    "--warningAsError:LongLiterals:on",
    "--warningAsError:ObservableStores:on",
    "--warningAsError:OctalEscape:on",
    "--warningAsError:ProveField:on",
    "--warningAsError:ProveInit:on",
    "--warningAsError:PtrToCstringConv:on",
    "--warningAsError:ResultShadowed:on",
    "--warningAsError:SmallLshouldNotBeUsed:on",
    "--warningAsError:Spacing:on",
    "--warningAsError:StdPrefix:on",
    "--warningAsError:StmtListLambda:on",
    "--warningAsError:StrictNotNil:on",
    "--warningAsError:TypelessParam:on",
    "--warningAsError:Uninit:on",
    "--warningAsError:UnknownNotes:on",
    "--warningAsError:UnnamedBreak:on",
    "--warningAsError:UnreachableCode:on",
    "--warningAsError:UnreachableElse:on",
    "--warningAsError:UnsafeDefault:on",
    "--warningAsError:UnsafeSetLen:on",
    "--warningAsError:UnusedImport:on",
    "--warningAsError:UseBase:on",
    "--warningAsError:User:on",
    "--warningAsError:XIsNeverRead:on",
    "--warningAsError:XmightNotBeenInit:on"
  ]
  DemotionPrefixes* = ["--warningAsError:", "--hintAsError:", "--warning:"]
  CfgLikeNames* = ["nim.cfg", "nim_wasm.cfg", "shapeshifter.nimble"]

proc demotionInLine(line: string): string =
  ## Returns the offending flag when a warning promotion/diagnostic is turned off.
  for prefix in DemotionPrefixes:
    var pos = 0
    while true:
      let hit = line.find(prefix, pos)
      if hit < 0: break
      var endIdx = hit
      while endIdx < line.len and line[endIdx] notin {' ', '\t', '\r', '\n', '"', '\''}:
        inc endIdx
      let flag = line[hit ..< endIdx]
      if flag.endsWith(":off") or flag.endsWith(": off"): return flag
      pos = endIdx
  result = ""

proc stripCfgComments(text: string): string =
  ## Remove `#`/`#[ ]#` comments line-by-line while preserving literal text.
  var inBlock = false
  for line in splitLines(text):
    result.add(stripCommentAndStrings(line, inBlock, stripStrings = false))
    result.add('\n')

proc auditCfgStrictness*(rootDir: string; errors: var seq[string]) =
  let cfgPath = rootDir / "nim.cfg"
  if not fileExists(cfgPath):
    errors.add("nim.cfg: missing (the strict compiler policy is mandatory)")
    return
  let cfgCode = stripCfgComments(readFile(cfgPath))
  for tok in RequiredCfgTokens:
    if tok notin cfgCode:
      errors.add("nim.cfg: anti-drift: missing required strictness token `" & tok & "`")
  for fullPath in walkDirRec(rootDir, yieldFilter = {pcFile}):
    let rel = relativePath(fullPath, rootDir).replace("\\", "/")
    if rel.startsWith(".git/") or rel.startsWith(".codegraph/") or
       rel.startsWith("build/") or rel.startsWith("nimcache/") or
       rel.startsWith("assets/"):
      continue
    let (_, name, ext) = splitFile(rel)
    if (name & ext) notin CfgLikeNames and ext != ".nims":
      continue
    let cfgLines = splitLines(readFile(fullPath))
    var inBlock = false
    for lineIdx, rawLine in cfgLines:
      let stripped = stripCommentAndStrings(rawLine, inBlock, stripStrings = false).strip()
      if stripped.len == 0: continue
      let bad = demotionInLine(stripped)
      if bad.len > 0:
        errors.add(rel & ":" & $(lineIdx + 1) &
          ": warning/hint demotion `" & bad & "` is forbidden (strict policy)")
      if rel == "shapeshifter.nimble" and stripped.startsWith("requires"):
        let rhs = stripped[8 .. ^1].strip()
        for part in rhs.split(','):
          let p = part.strip()
          if p.len > 0 and not p.startsWith("\"nim ") and not p.startsWith("\"nim=") and p != "\"nim\"":
            errors.add(rel & ":" & $(lineIdx + 1) &
              ": third-party nimble `requires` is forbidden (Invariant 2): " & p)

## End-to-end HTML/CSS -> *.ssir.json orchestrator (pure Nim + headless Chrome CDP).

import std/[json, os, strutils]
import ./[browser_detect, cdp_session, extract_options, ir_validator]
export extract_options

proc extractHtmlToIr*(opts: ExtractOptions): JsonNode =
  ## Runs headless browser extraction and validates the resulting ScreenIR JSON.
  validateExtractOptions(opts)
  let bin = detectBrowser(opts.browserPath)
  let cfg = BrowserConfig(
    browserBin: bin,
    port: opts.port,
    w1: opts.w1,
    h1: opts.h1,
    w2: opts.w2,
    h2: opts.h2,
    timeoutMs: opts.timeoutMs
  )
  let ir = extractScreenIr(cfg, opts.inputHtml)
  let errs = validateIrJson(ir)
  if errs.len > 0:
    raise newException(
      ValueError,
      "Extracted IR failed validation:\n  - " & errs.join("\n  - ")
    )
  result = ir

proc writeThemeOutput*(themeOut: string; ir: JsonNode): bool =
  ## Writes standalone theme JSON when themeTokens exist; warns loudly otherwise.
  if themeOut.len == 0:
    return false
  if not ir.hasKey("themeTokens") or ir["themeTokens"].kind != JObject:
    stderr.writeLine(
      "EXTRACT WARNING: --theme-out requested but extracted IR has no themeTokens; " &
      "no theme file written: " & themeOut
    )
    return false
  let tDir = parentDir(themeOut)
  if tDir.len > 0 and not dirExists(tDir):
    createDir(tDir)
  let doc = %*{"schemaVersion": "2.0.0", "themeTokens": ir["themeTokens"]}
  writeFile(themeOut, pretty(doc, indent = 2) & "\n")
  result = true

proc runExtract*(opts: ExtractOptions) =
  ## Extracts opts.inputHtml, validates, and writes formatted JSON to opts.outputIr.
  if opts.outputIr.len == 0:
    raise newException(ValueError, "Output IR path must not be empty.")
  let ir = extractHtmlToIr(opts)
  let outDir = parentDir(opts.outputIr)
  if outDir.len > 0 and not dirExists(outDir):
    createDir(outDir)
  writeFile(opts.outputIr, pretty(ir, indent = 2) & "\n")
  if opts.themeOut.len > 0:
    discard writeThemeOutput(opts.themeOut, ir)

when isMainModule:
  import std/strformat
  let parsed = parseExtractArgs(commandLineParams())
  if parsed.help:
    echo "Usage: extractor_main <input.html> [-o <out.ssir.json>] [--theme-out <file>] [--browser <path>] [--w1=1000 --h1=700 --w2=1200 --h2=800] [--port=0] [--timeout=8000]"
    quit(0)
  if not parsed.ok:
    stderr.writeLine("EXTRACT ERROR: " & parsed.error)
    stderr.writeLine("Usage: extractor_main <input.html> [-o:<out.ssir.json>] [--browser=<path>]")
    quit(1)
  try:
    runExtract(parsed.opts)
    echo fmt"Extracted and validated {parsed.opts.outputIr} ({parsed.opts.w1}x{parsed.opts.h1} & {parsed.opts.w2}x{parsed.opts.h2})."
  except CatchableError as e:
    stderr.writeLine("EXTRACT ERROR: " & e.msg)
    quit(1)

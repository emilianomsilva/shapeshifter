## Shared extractor option model, validation, and CLI argument parser.
## Used by both tools/extractor/extractor_main.nim and src/cli/shapeshifter_cli.nim.

import std/[strformat, strutils]

type
  ExtractOptions* = object
    inputHtml*: string
    outputIr*: string
    themeOut*: string
    browserPath*: string
    w1*: int
    h1*: int
    w2*: int
    h2*: int
    port*: int
    timeoutMs*: int

  ExtractParseResult* = object
    ok*: bool
    help*: bool
    error*: string
    opts*: ExtractOptions

const
  ExtractValueOptions = [
    "-o", "--out", "--theme-out", "--browser",
    "--w1", "--h1", "--w2", "--h2", "--port", "--timeout"
  ]

proc defaultExtractOptions*(inputHtml, outputIr: string): ExtractOptions =
  result = ExtractOptions(
    inputHtml: inputHtml,
    outputIr: outputIr,
    themeOut: "",
    browserPath: "",
    w1: 1000,
    h1: 700,
    w2: 1200,
    h2: 800,
    port: 0,
    timeoutMs: 8000
  )

proc validateExtractOptions*(opts: ExtractOptions) =
  ## Validates ranges before any browser is launched.
  if opts.inputHtml.len == 0:
    raise newException(ValueError, "Input HTML path must not be empty.")
  if opts.w1 <= 0 or opts.h1 <= 0 or opts.w2 <= 0 or opts.h2 <= 0:
    raise newException(ValueError, "Reference viewport dimensions must be positive.")
  if opts.w1 == opts.w2 or opts.h1 == opts.h2:
    raise newException(ValueError, "Reference viewports R1 and R2 must differ in both width and height.")
  if opts.port < 0 or opts.port > 65535:
    raise newException(
      ValueError,
      fmt"Port must be in 0..65535 (0 = OS-assigned ephemeral), got {opts.port}."
    )
  if opts.timeoutMs <= 0:
    raise newException(
      ValueError,
      fmt"Timeout must be positive milliseconds, got {opts.timeoutMs}."
    )

proc splitLongOption(arg: string): tuple[key, val: string, hasVal: bool] =
  var sep = arg.find('=')
  if sep < 0:
    sep = arg.find(':')
  if sep > 2:
    result = (arg[0 ..< sep], arg[sep + 1 .. ^1], true)
  else:
    result = (arg, "", false)

proc parseExtractArgs*(args: openArray[string];
                       defaultOut = "build/main.ssir.json"): ExtractParseResult =
  ## Parses unified extractor flags for both standalone extractor and CLI:
  ## `-o <path>`, `-o:<path>`, `--out=<path>`, `--theme-out <path>`,
  ## `--browser <path>`, numeric `--w1=1000` or `--w1 1000`, and --help.
  var opts = defaultExtractOptions("", defaultOut)
  var err = ""
  var help = false
  var i = 0
  while i < args.len and err.len == 0 and not help:
    let arg = args[i]
    if arg == "-h" or arg == "--help":
      help = true
      break
    var key = ""
    var val = ""
    var hasVal = false
    if arg in ExtractValueOptions:
      if i + 1 >= args.len:
        err = fmt"Option {arg} requires a value."
        break
      key = arg
      inc i
      val = args[i]
      hasVal = true
    elif arg.startsWith("--"):
      let optSplit = splitLongOption(arg)
      key = optSplit.key
      val = optSplit.val
      hasVal = optSplit.hasVal
    elif arg.startsWith("-o:") or arg.startsWith("-o="):
      key = "-o"
      val = arg[3 .. ^1]
      hasVal = true
    elif arg.startsWith("-"):
      err = fmt"Unknown extract option: {arg}"
      break
    else:
      if opts.inputHtml.len > 0:
        err = fmt"Unexpected positional argument: {arg}"
        break
      opts.inputHtml = arg
      inc i
      continue

    if not hasVal:
      err = fmt"Unknown extract option: {key}"
      break
    case key
    of "-o", "--out":
      if val.len == 0:
        err = fmt"Option {key} requires a non-empty output file path."
      else:
        opts.outputIr = val
    of "--theme-out":
      if val.len == 0:
        err = fmt"Option {key} requires a non-empty theme output path."
      else:
        opts.themeOut = val
    of "--browser":
      if val.len == 0:
        err = fmt"Option {key} requires a non-empty browser executable path."
      else:
        opts.browserPath = val
    of "--w1", "--h1", "--w2", "--h2", "--port", "--timeout":
      var parsed = 0
      try:
        parsed = parseInt(val)
      except ValueError:
        err = fmt"Invalid integer for {key}: '{val}'"
        break
      case key
      of "--w1": opts.w1 = parsed
      of "--h1": opts.h1 = parsed
      of "--w2": opts.w2 = parsed
      of "--h2": opts.h2 = parsed
      of "--port": opts.port = parsed
      of "--timeout": opts.timeoutMs = parsed
      else: discard
    else:
      err = fmt"Unknown extract option: {key}"
    inc i

  if err.len == 0 and not help:
    if opts.inputHtml.len == 0:
      err = "Missing input HTML path."
    elif opts.outputIr.len == 0:
      err = "Output IR path must not be empty."
    else:
      try:
        validateExtractOptions(opts)
      except ValueError as e:
        err = e.msg
  result = ExtractParseResult(ok: err.len == 0 and not help, help: help,
                              error: err, opts: opts)

## Host-portable build profiles and quality-gate command lists for the CLI.
## Build flags mirror scripts/showcase.nim; `gateCommands` is the core gate
## sequence matching docs/02_ARCHITECTURE.md (`nimble gate` additionally runs
## test_watchdog, test_abi_stress, and test_so).

import std/os

const
  AppNames* = ["main", "showcase_main", "pipeline_main", "vault_main",
               "studio_main", "desk_main", "hybrid_main", "audit_showcase_main"]

proc appBinaryRelPath*(osName: string): string =
  ## Windows builds emit `.exe` (`ExeExt` on the host); other OSes have none.
  if osName == hostOS: "build/bin/shapeshifter_app" & ExeExt
  elif osName == "windows": "build/bin/shapeshifter_app.exe"
  else: "build/bin/shapeshifter_app"

proc buildLinkFlags*(osName: string): seq[string] =
  ## macOS ld64 uses -dead_strip; GNU ld (Linux/BSD, MinGW GCC on Windows)
  ## uses section GC. Both strip symbols at link time.
  if osName == "macosx":
    @["--passL:-Wl,-dead_strip", "--passL:-s"]
  else:
    @["--passC:-ffunction-sections", "--passC:-fdata-sections",
      "--passL:-Wl,--gc-sections", "--passL:-s"]

proc buildNimArgs*(releaseMode, tinyMode: bool; osName: string): seq[string] =
  ## Mirrors the release/tiny flags in scripts/showcase.nim.
  result = @["c"]
  if releaseMode:
    result.add(["-d:release", "-d:shapeshifterGui"])
  if tinyMode:
    result.add(["-d:shapeshifterTiny", "--opt:size"])
    result.add(buildLinkFlags(osName))
  result.add("-o:" & appBinaryRelPath(osName))
  result.add("src/app/main.nim")

proc gateCommands*(): seq[seq[string]] =
  ## Core gate argv sequence for `shapeshifter check -nim` (docs/02_ARCHITECTURE.md):
  ## audit, unit tests, conformance, WASM ABI, templates/showcase, 8 app `nim check`s,
  ## Node mock-canvas host tests, and the loopback server regression.
  result = @[
    @["nim", "c", "-r", "tools/audit/audit.nim"],
    @["nim", "c", "-r", "tests/test_all.nim"],
    @["nim", "c", "-r", "tests/test_conformance.nim"],
    @["nim", "c", "-r", "tests/test_wasm_api.nim"],
    @["nim", "check", "templates/contracts_reference.nim"],
    @["nim", "check", "templates/cdp_extractor_skeleton.nim"],
    @["nim", "check", "scripts/showcase.nim"]
  ]
  for app in AppNames:
    result.add(@["nim", "check", "src/app/" & app & ".nim"])
  result.add(@["node", "tools/wasm/host/test_host.js"])
  result.add(@["nim", "c", "-r", "tests/test_serve.nim"])

## Layer allowlists for the static audit (AUDIT IMP-02).

import std/strutils
## Every repo module an audited file may name must match one of its layer's
## allowed prefixes (startsWith semantics; entries without a trailing "/" are
## module-name prefixes such as `src/core/ir_loader`, which also covers
## `src/core/ir_loader_v2`). Stdlib imports are governed separately by the
## per-layer std rules in audit.nim / drift_checks.nim.

const
  ContractsAllowed* = ["src/contracts/"]
  CoreAllowed* = ["src/contracts/", "src/core/"]
  WidgetsAllowed* = ["src/contracts/", "src/core/", "src/widgets/"]
  BackendsAllowed* = ["src/contracts/", "src/backends/"]
  AppAllowed* = ["src/contracts/", "src/core/", "src/widgets/", "src/backends/", "src/app/",
               "pkgs/shapeshifter-lucide-icons/src/"] ## app may import the Lucide companion package
  CliAllowed* = ["src/contracts/", "src/core/ir_loader", "src/cli/", "tools/extractor/"]
  ExtractorAllowed* = ["src/contracts/", "tools/extractor/"]
  UmbrellaAllowed* = ["src/contracts/", "src/core/", "src/widgets/"]
  WasmEngineAllowed* = ["src/contracts/", "src/core/", "src/widgets/", "tools/wasm/wasm_serialize"]
  WasmSerializeAllowed* = ["src/contracts/"]
  AuditToolAllowed* = ["tools/audit/"]
  GoldenLibAllowed* = ["src/contracts/", "tools/golden_lib"]
  GoldenUpdateAllowed* = ["src/contracts/", "src/backends/", "tools/golden_lib"]
  ToolsDefaultAllowed* = ["src/contracts/", "tools/"]

type
  LayerKind* = enum
    lkNone, lkContracts, lkCore, lkWidgets, lkBackends, lkCli, lkApp,
    lkExtractor, lkUmbrella, lkWasmEngine, lkWasmSerialize, lkAuditTool,
    lkGoldenLib, lkGoldenUpdate, lkTools

func layerOf*(relPath: string): LayerKind =
  if relPath.startsWith("src/contracts/"): lkContracts
  elif relPath.startsWith("src/core/"): lkCore
  elif relPath.startsWith("src/widgets/"): lkWidgets
  elif relPath.startsWith("src/backends/"): lkBackends
  elif relPath.startsWith("src/cli/"): lkCli
  elif relPath.startsWith("src/app/"): lkApp
  elif relPath == "src/shapeshifter.nim": lkUmbrella
  elif relPath.startsWith("tools/extractor/"): lkExtractor
  elif relPath == "tools/wasm/shapeshifter_wasm.nim": lkWasmEngine
  elif relPath == "tools/wasm/wasm_serialize.nim": lkWasmSerialize
  elif relPath.startsWith("tools/audit/"): lkAuditTool
  elif relPath == "tools/golden_lib.nim": lkGoldenLib
  elif relPath == "tools/golden_update.nim": lkGoldenUpdate
  elif relPath.startsWith("tools/"): lkTools
  else: lkNone

func allowedPrefixes*(layer: LayerKind): seq[string] =
  case layer
  of lkContracts: @ContractsAllowed
  of lkCore: @CoreAllowed
  of lkWidgets: @WidgetsAllowed
  of lkBackends: @BackendsAllowed
  of lkCli: @CliAllowed
  of lkApp: @AppAllowed
  of lkExtractor: @ExtractorAllowed
  of lkUmbrella: @UmbrellaAllowed
  of lkWasmEngine: @WasmEngineAllowed
  of lkWasmSerialize: @WasmSerializeAllowed
  of lkAuditTool: @AuditToolAllowed
  of lkGoldenLib: @GoldenLibAllowed
  of lkGoldenUpdate: @GoldenUpdateAllowed
  of lkTools: @ToolsDefaultAllowed
  of lkNone: @[]

func layerLabel*(layer: LayerKind): string =
  case layer
  of lkContracts: "src/contracts/"
  of lkCore: "src/core/"
  of lkWidgets: "src/widgets/"
  of lkBackends: "src/backends/"
  of lkCli: "src/cli/"
  of lkApp: "src/app/"
  of lkExtractor: "tools/extractor/"
  of lkUmbrella: "umbrella module src/shapeshifter.nim"
  of lkWasmEngine: "WASM engine tools/wasm/shapeshifter_wasm.nim"
  of lkWasmSerialize: "WASM serialize tools/wasm/wasm_serialize.nim"
  of lkAuditTool: "tools/audit/"
  of lkGoldenLib: "tools/golden_lib.nim"
  of lkGoldenUpdate: "tools/golden_update.nim"
  of lkTools: "tools/"
  of lkNone: ""

func isAllowedModule*(layer: LayerKind; resolved: string): bool =
  for prefix in allowedPrefixes(layer):
    if resolved.startsWith(prefix): return true
  result = false

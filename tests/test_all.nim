## Headless unit test aggregator executed by `nimble test` and `nimble check`.
## Runs pure unit tests (no Chrome/GPU required); live CDP tests are in test_extractor_cdp.nim.

import ./[test_contracts, test_ws_client, test_ir_and_anchor,
          test_core_unit, test_backends_unit, test_app_and_cli, test_app_manager]

proc main() =
  runContractTests()
  runWsClientTests()
  runIrAndAnchorTests()
  runCoreUnitTests()
  runBackendsUnitTests()
  runAppAndCliTests()
  runAppManagerTests()
  echo "test_all.nim passed (100% headless unit tests green)."

when isMainModule:
  main()

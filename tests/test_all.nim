## Headless unit test aggregator executed by `nimble test` and `nimble check`.
## Phase 0 runs contract & audit tests; subsequent phases add extractor and core tests here.

import ./test_contracts

proc main() =
  runContractTests()
  echo "test_all.nim passed (100% headless unit tests green)."

when isMainModule:
  main()

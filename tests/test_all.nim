## Headless unit test aggregator executed by `nimble test` and `nimble check`.
## Runs pure unit tests (no Chrome/GPU required); live CDP tests are in test_extractor_cdp.nim.

import ./[test_contracts, test_ws_client, test_ir_and_anchor,
          test_core_unit, test_motion_and_overlays, test_phase9_typography_bidi,
          test_phase9_showcase, test_flex_solver, test_native_os_p11,
          test_phase12_reactive, test_tables_and_forms, test_scene_2d_3d,
          test_widgets, test_backends_unit, test_software_render, test_app_and_cli]

proc main() =
  runContractTests()
  runWsClientTests()
  runIrAndAnchorTests()
  runCoreUnitTests()
  runMotionAndOverlayTests()
  runPhase9TypographyBidiTests()
  runPhase9ShowcaseTests()
  runFlexSolverTests()
  runNativeOsP11Tests()
  runPhase12ReactiveTests()
  runTablesAndFormsTests()
  runScene2DAnd3DTests()
  runWidgetsTests()
  runBackendsUnitTests()
  runSoftwareRenderTests()
  runAppAndCliTests()
  echo "test_all.nim passed (100% headless unit tests green)."

when isMainModule:
  main()

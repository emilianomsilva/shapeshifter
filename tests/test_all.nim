## Headless unit test aggregator executed by `nimble test` and `nimble gate`.
## Runs pure unit tests (no Chrome/GPU required); live CDP tests are in test_extractor_cdp.nim.

import ./repo_root_helper
import ./suite_watchdog
import ./[test_contracts, test_ws_client, test_ir_and_anchor, test_ir_validator_strict,
          test_core_unit, test_motion_and_overlays, test_phase9_typography_bidi,
          test_phase9_showcase, test_flex_solver, test_native_os_p11,
          test_phase12_reactive, test_tables_and_forms, test_scene_2d_3d,
          test_widgets, test_widgets_parity_a, test_widgets_parity_b, test_widgets_parity_c, test_widgets_parity_d, test_widgets_parity_e, test_widgets_parity_f, test_backends_unit, test_software_render,
          test_app_and_cli, test_textarea_decorations, test_document_view, test_document_widget,
          test_monospace_plumbing, test_current_line_highlight, test_button_icons,
          test_font_system, test_widgets_parity_g, test_widgets_parity_h,
          test_audit_fixes, test_audit_scroll, test_text_phases, test_retained_state,
          test_ir_hydrate, test_direct_coverage, test_direct_coverage_core_b,
          test_direct_coverage_widgets, test_direct_coverage_widgets_b,
          test_direct_coverage_backends, test_media_loaders]

proc main() =
  ensureRepoRoot()
  watchdogInit()
  defer: watchdogShutdown()
  withSuiteWatchdog("contracts"):
    runContractTests()
  withSuiteWatchdog("ws_client"):
    runWsClientTests()
  withSuiteWatchdog("ir_and_anchor"):
    runIrAndAnchorTests()
  withSuiteWatchdog("ir_validator_strict"):
    runIrValidatorStrictTests()
  withSuiteWatchdog("core_unit"):
    runCoreUnitTests()
  withSuiteWatchdog("motion_and_overlays"):
    runMotionAndOverlayTests()
  withSuiteWatchdog("phase9_typography_bidi"):
    runPhase9TypographyBidiTests()
  withSuiteWatchdog("phase9_showcase"):
    runPhase9ShowcaseTests()
  withSuiteWatchdog("flex_solver"):
    runFlexSolverTests()
  withSuiteWatchdog("native_os_p11"):
    runNativeOsP11Tests()
  withSuiteWatchdog("phase12_reactive"):
    runPhase12ReactiveTests()
  withSuiteWatchdog("tables_and_forms"):
    runTablesAndFormsTests()
  withSuiteWatchdog("scene_2d_3d"):
    runScene2DAnd3DTests()
  withSuiteWatchdog("widgets"):
    runWidgetsTests()
  withSuiteWatchdog("widgets_parity_a"):
    runWidgetsParityATests()
  withSuiteWatchdog("widgets_parity_b"):
    runWidgetsParityBTests()
  withSuiteWatchdog("widgets_parity_c"):
    runWidgetsParityCTests()
  withSuiteWatchdog("widgets_parity_d"):
    runWidgetsParityDTests()
  withSuiteWatchdog("widgets_parity_e"):
    runWidgetsParityETests()
  withSuiteWatchdog("widgets_parity_f"):
    runWidgetsParityFTests()
  withSuiteWatchdog("backends_unit"):
    runBackendsUnitTests()
  withSuiteWatchdog("software_render"):
    runSoftwareRenderTests()
  withSuiteWatchdog("app_and_cli"):
    runAppAndCliTests()
  withSuiteWatchdog("textarea_decorations"):
    runTextareaDecorationTests()
  withSuiteWatchdog("document_view"):
    runDocumentViewTests()
  withSuiteWatchdog("document_widget"):
    runDocumentWidgetTests()
  withSuiteWatchdog("monospace_plumbing"):
    runMonospacePlumbingTests()
  withSuiteWatchdog("current_line_highlight"):
    runCurrentLineHighlightTests()
  withSuiteWatchdog("button_icons"):
    runButtonIconTests()
  withSuiteWatchdog("font_system"):
    runFontSystemTests()
  withSuiteWatchdog("widgets_parity_g"):
    runWidgetsParityGTests()
  withSuiteWatchdog("widgets_parity_h"):
    runWidgetsParityHTests()
  withSuiteWatchdog("audit_fixes"):
    runAuditFixTests()
  withSuiteWatchdog("audit_scroll"):
    runAuditScrollTests()
  withSuiteWatchdog("text_phases"):
    runTextPhaseTests()
  withSuiteWatchdog("retained_state"):
    runRetainedStateTests()
  withSuiteWatchdog("ir_hydrate"):
    runIrHydrateTests()
  withSuiteWatchdog("direct_coverage"):
    runDirectCoverageTests()
  withSuiteWatchdog("direct_coverage_core_b"):
    runDirectCoverageCoreBTests()
  withSuiteWatchdog("direct_coverage_widgets"):
    runDirectCoverageWidgetsTests()
  withSuiteWatchdog("direct_coverage_widgets_b"):
    runDirectCoverageWidgetsBTests()
  withSuiteWatchdog("direct_coverage_backends"):
    runDirectCoverageBackendsTests()
  withSuiteWatchdog("media_loaders"):
    runMediaLoaderTests()
  watchdogShutdown()
  echo "test_all.nim passed (100% headless unit tests green)."

when isMainModule:
  main()

## Headless unit test aggregator executed by `nimble test` and `nimble gate`.
## Runs pure unit tests (no Chrome/GPU required); live CDP tests are in test_extractor_cdp.nim.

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
          test_direct_coverage_backends]

proc runDirectCoverage() =
  runDirectCoverageTests()
  runDirectCoverageCoreBTests()
  runDirectCoverageWidgetsTests()
  runDirectCoverageWidgetsBTests()
  runDirectCoverageBackendsTests()

proc main() =
  runContractTests()
  runWsClientTests()
  runIrAndAnchorTests()
  runIrValidatorStrictTests()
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
  runWidgetsParityATests()
  runWidgetsParityBTests()
  runWidgetsParityCTests()
  runWidgetsParityDTests()
  runWidgetsParityETests()
  runWidgetsParityFTests()
  runBackendsUnitTests()
  runSoftwareRenderTests()
  runAppAndCliTests()
  runTextareaDecorationTests()
  runDocumentViewTests()
  runDocumentWidgetTests()
  runMonospacePlumbingTests()
  runCurrentLineHighlightTests()
  runButtonIconTests()
  runFontSystemTests()
  runWidgetsParityGTests()
  runWidgetsParityHTests()
  runAuditFixTests()
  runAuditScrollTests()
  runTextPhaseTests()
  runRetainedStateTests()
  runIrHydrateTests()
  runDirectCoverage()
  echo "test_all.nim passed (100% headless unit tests green)."

when isMainModule:
  main()

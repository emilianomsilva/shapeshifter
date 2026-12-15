# AUDIT.md — Post-v0.5.1 Deep Codebase Audit & Continuity Playbook

- **Audit date**: 2026-12-15
- **Baseline**: `346f9ee` (`v0.5.1` tag, branch `main`, clean tree) — all line references in this document are against this commit unless noted.
- **Compiler baseline**: Nim 2.4.2 (Linux amd64).
- **Audit scope**: every layer (`src/contracts`, `src/core`, `src/widgets`, `src/backends`, `src/app`, `src/cli`, `tools/extractor`, `tools/audit`, `tools/wasm`, `tests`, `spec`, `docs`, `adr`, `prompts`, `templates`, `ui`, `scripts`, `.github/workflows`, build tasks).
- **Method**: 5 parallel static audit passes (core/widgets, backends, extractor/CLI/WASM/tests, docs/spec/roadmap, build/CI/gate) + manual verification of critical findings. No source file was modified during the audit.
- **Legacy note**: ADR-015, ADR-016, ADR-017 and ADR-009 cite sections of the older `AUDIT.md` from 2026-12-13 (the retired `IMP-01..34` backlog). Those citations are historical. This document is the fresh post-v0.5.1 audit and continuity playbook for the next development waves.

---

## 0. How to Use This Document

1. Read `AGENTS.md` (the 12 architecture invariants + mandatory execution loop) and `CONTRIBUTING_LLM.md` before editing anything.
2. Work **one step at a time** from Section 4 (Execution Playbook). Each step is a vertical slice that must leave `nimble gate` green.
3. Before implementing any step, check the linked finding(s) in Section 3 and re-read the exact files at the cited lines — line numbers drift as code changes.
4. Follow the hierarchy of truth: `adr/ADR-*.md` → `spec/*.json` + `spec/conformance/*.json` → `docs/*.md` → `src/` + `tools/`. Behavior changes are **spec-first** (Invariant 5).
5. After every edit run the quality gate and update `PROGRESS.md` (must remain under 80 lines). Never leave `TODO`, stubs, placeholder returns, or half-wired code.
6. **Definition of Done** for every step:
   - Behavior/spec/docs updated in the required order.
   - Regression tests added (headless unit/conformance where possible; live tests when the behavior is browser/GPU/OS dependent).
   - `nimble gate` exits 0 with **0 warnings, 0 errors, 100% tests and 18/18 conformance**.
   - No `.nim` file exceeds the 350-line soft cap (450 hard cap, including include-expanded units).
   - `PROGRESS.md` updated with the completed step and the single next atomic task.
   - No new `TODO`, dead code, write-only fields, or warnings suppressions.

### Status legend

- **P0** — correctness, data-loss, compile/runtime breakage, or gate integrity. Do first.
- **P1** — specification/claim drift, missing validation, partial behavior advertised as landed.
- **P2** — performance, robustness, deduplication, file-size hygiene, developer experience.
- **P3** — optional polish or owner-gated deferred features.

All findings in this document are **OPEN** at baseline `346f9ee`.

---

## 1. Verified Baseline & Commands

### 1.1 Repository state

- Branch `main`, clean working tree at `346f9ee` (`v0.5.1`).
- Nimble package version `0.5.1` (`shapeshifter.nimble:2`); CLI version string `0.5.1` (`src/cli/shapeshifter_cli.nim:10`); no drift guard ties them together.
- 393 tracked files; no committed binaries; largest tracked files are embedded fonts (~2.3 MB total) and vendored stb headers (~487 KB).
- No `.codegraph/` index present; CodeGraph does not parse Nim (see `CONTRIBUTING_LLM.md` §5).

### 1.2 Commands

Run from the repository root (`/home/emiliano/Documents/software-engineering/shapeshifter`):

```bash
nimble gate               # audit + test + conformance + test_wasm_api + template checks + check_apps_compile
nimble audit              # tools/audit/audit.nim
nimble test               # tests/test_all.nim (37 unit suites, single process)
nimble conformance        # tests/test_conformance.nim (18 JSON suites)
nimble check_apps_compile # compiles 8 demo app mains against fixtures in build/
nimble extract            # builds CLI + extracts/validates 7 ui/*.html into build/*.ssir.json
nimble test_live          # live Chrome CDP extraction tests (needs Chrome)
nimble test_package       # downstream umbrella import smoke (also runs inside nimble test)
nimble test_install       # isolated NIMBLE_DIR install + vendor hash + consumer
nimble cross_check        # nim check for Windows/macOS backend branches
nimble wasm_spike         # wasm toolchain spike + Node harness
nimble wasm_test          # native WASM ABI test + wasm build + Node determinism harness
nimble wasm_host_test     # Node Canvas2D host translator tests
nimble test_serve         # pure-Nim static server regression test
nimble golden_update      # golden hash diff tool (writes only with -- --confirm)
nimble release            # release build (see CI-03: stripping claim)
nimble release_tiny       # size-optimized release binary
```

### 1.3 What `nimble gate` actually runs

From `shapeshifter.nimble:119-126`:

1. `nimble audit` — static architecture gate (`tools/audit/`).
2. `nimble test` — `tests/test_all.nim` imports and calls 37 test modules (`tests/test_all.nim:4-52`); it also pulls in `tests/test_package_umbrella.nim` via `tests/test_contracts.nim:7,262`.
3. `nimble conformance` — 18 suites in `spec/conformance/` (`tests/test_conformance.nim:362-383`).
4. `nim c -r tests/test_wasm_api.nim` — native compilation of the WASM engine ABI logic (not wasm32, not Node).
5. `nim check templates/contracts_reference.nim`.
6. `nim check templates/cdp_extractor_skeleton.nim`.
7. `nimble check_apps_compile` — 8 full `nim c` compiles of demo mains (`shapeshifter.nimble:74-80`).

### 1.4 What CI adds beyond `nimble gate`

`.github/workflows/ci.yml`:

- `gate` job on Ubuntu (blocking), Windows/macOS (non-blocking `experimental: true`).
- Extra duplicate Linux `check_apps_compile` step after `gate` (`ci.yml:47-57`).
- `wasm` job: `nimble wasm_spike`, `wasm_test`, `wasm_host_test`, `test_serve` (`ci.yml:88-91`).
- `cross_check` job: Windows/macOS `nim check` (`ci.yml:107-109`).
- `live` job (manual dispatch / weekly schedule only): `nimble extract`, `nimble audit`, `nimble test_live`, Xvfb GL smokes (`ci.yml:134-144`).

**Not run anywhere automatically**: `nimble test_install`, `tests/test_vulkan_smoke.nim` (orphan), `scripts/showcase.nim` compile/audit, template JSON/HTML validation, `tests/fixtures/` hash guard for non-showcase fixtures.

### 1.5 Mandatory architecture constraints (reminder)

- Layer isolation is audit-enforced (`src/contracts` pure values; `src/core` + `src/widgets` pure headless; `src/backends` only FFI layer; `src/cli` top layer; `src/app` glue; `src/shapeshifter.nim` umbrella exports contracts/core/widgets only).
- No Python/Node/package.json/shell files anywhere; JS only under `tools/wasm/`; extractor is pure Nim CDP.
- Warnings/hints are hard errors via `nim.cfg`; never pass `--hints:off`; no unsuppressed pragmas; bare `except:` forbidden; no `else:` on core enum `case`.
- UTF-8 rune safety everywhere; deterministic core (no wall-clock reads); fixed-width numerics in contracts; i18n-first labels.
- File size target 120–300 lines, soft cap 350, hard cap 450 (include-expanded units currently only noted, not failed — see TA-07/CI-05).
- `nimble gate` green after every edit; `PROGRESS.md` rewritten under 80 lines at session end.

---

## 2. Current Implementation Inventory

### 2.1 Verified implemented and working (baseline)

| Area | Verified evidence |
|---|---|
| MVP Phases 0–6: contracts, extractor, CLI, SDL/GL demo, v1 conformance | Commits through `96f035a`; `tests/test_all.nim`, `tests/test_conformance.nim`, `src/cli/shapeshifter_cli.nim:299-303` |
| WebView parity Phases 7–12 (`docs/09`): rich visuals, transitions/overlays, typography/BiDi, flex/grid runtime reflow, native OS backends, reactive/class deltas/inspector | `docs/09:48`; tests `test_motion_and_overlays`, `test_phase9_typography_bidi`, `test_flex_solver`, `test_native_os_p11`, `test_phase12_reactive`, `test_tables_and_forms`, `test_scene_2d_3d` |
| Flutter-parity Phases 0–12 contract foundation and broad catalog | 83 `WidgetKind` variants (`src/widgets/widget_types.nim:13-96`); layouts `constraints.nim`, `flex_layout.nim`, `flex_layout_ext.nim`, `flex_leaf.nim`; reconciler + retained state; parity tests `tests/test_widgets_parity_a..h.nim`; parity matrix `docs/13:414-426` (but several rows are materially overstated — see Section 3.1) |
| Core interaction/engine | `core/interaction.nim` reverse hit-test/pointer state; `core/text_utf8.nim`, `core/text_input.nim` rune editing/undo/IME; `core/multiline_text.nim`, `core/rich_text.nim`, `core/bidi.nim`, `core/document_view.nim`; `core/virtual_list.nim`, `core/widgets_table.nim`, `core/widgets_forms.nim`; `core/overlay.nim`; `core/animator.nim`; `core/gesture_*`; `core/a11y_tree.nim`; `core/i18n.nim`; `core/draw_builder.nim` |
| Text stack | FreeType dynlib hinter (`font_ft_hinter.nim`), HarfBuzz shaping (`font_harfbuzz.nim` wired through `font_metrics_inc.nim:74`, enabled by default in `app/bootstrap.nim:36-37` unless `SHAPESHIFTER_HARFBUZZ=0`), color emoji, variable font axes, true italic, LCD subpixel, linear-light pipeline, banded 2048 atlas (`font_stb.nim:11-13,237-252`) |
| Hybrid dual authoring | `BakedView`, `mountWidgetsInViewport`, `hydrateWidgetTree` (`src/widgets/ir_hydrate.nim:177-199`), `widgetHint` extraction/validation/hydration (commit `346f9ee`) |
| Renderers | OpenGL 3.3 Core SDF/2D + 3D with shadow map, PBR terms, 4x MSAA (`render_gl*`); CPU RGBA rasterizer for goldens (`render_software*`); opt-in Vulkan 1.x stages 1–5 (`vulkan_*.nim`, many feature gaps — see Section 3.2) |
| Platforms | Linux native Wayland/EGL + X11/GLX via `platform_native.nim`; Win32/Cocoa adapters compile-checked only (unverified on hardware); legacy SDL2 path still used by `main`/`showcase_main`/`pipeline_main`; native popups (Win32 popup does not compile — BE-01) |
| Wayland protocols | Frame pacing, DnD receive, clipboard (`wl_data_device`), cursor shapes, text-input-v3 basic preedit/commit; gaps in BE-08/BE-10/BE-12/BE-15 |
| Icons & appearance | System-first icon resolver (`icon_system.nim`), SVG fallback vectors, embedded Inter weights, system font registry, OS appearance query (startup probe cost — BE-17) |
| WASM | wasm32-wasi reactor ABI v2 + Canvas2D host + static server (`tools/wasm/`); native↔wasm hash pinned; lags native features (Section 3.4) |
| Tests | 37 headless unit suites in `test_all`, 18 JSON conformance suites, plus live/manual tests (Section 2.3) |

### 2.2 Test inventory

**In `nimble gate`** (`tests/test_all.nim:4-52`, 37 modules): `test_contracts` (+ `test_package_umbrella`), `test_ws_client`, `test_ir_and_anchor`, `test_ir_validator_strict`, `test_core_unit`, `test_motion_and_overlays`, `test_phase9_typography_bidi`, `test_phase9_showcase`, `test_flex_solver`, `test_native_os_p11`, `test_phase12_reactive`, `test_tables_and_forms`, `test_scene_2d_3d`, `test_widgets`, `test_widgets_parity_a..h` (8), `test_backends_unit`, `test_software_render`, `test_app_and_cli`, `test_textarea_decorations`, `test_document_view`, `test_document_widget`, `test_monospace_plumbing`, `test_current_line_highlight`, `test_button_icons`, `test_font_system`, `test_audit_fixes`, `test_audit_scroll`, `test_text_phases`, `test_retained_state`, `test_ir_hydrate`; plus `tests/test_wasm_api.nim`.

**Manual / non-gate**:

| Test | Runner | Notes |
|---|---|---|
| `tests/test_extractor_cdp.nim` | `nimble test_live`, CI `live` job | Covers most ui screens but never extracts `ui/studio_3d_table_p13.html` (TA-05); `--theme-out` flag untested |
| `tests/test_gpu_smoke.nim`, `tests/test_native_gl_smoke.nim` | CI `live` job under xvfb | No nimble task |
| `tests/test_vulkan_smoke.nim` | **Nowhere** | Orphaned test (TA-02) |
| `tests/test_serve.nim` | `nimble test_serve`, CI `wasm` job | Not in local gate; no socket/process timeouts (CI-08) |
| `tests/test_wasm_api.nim` | gate (native) and `nimble wasm_test` | Duplicate compile path |
| `tests/package_consumer.nim` | `nimble test_install` | Hardcoded `/tmp/opencode` path (CI-02); not in CI |

### 2.3 Enforced static audit rules (and known loopholes)

Enforced by `tools/audit/`: forbidden repo extensions (`package.json`, Python/Node/shell/TS), JS confined to `tools/wasm/`, canonical module-index import/export/include layer allowlists, pure-layer stdlib allowlists and forbidden FFI/OS tokens, umbrella forbidden prefixes, pragma suppression containment + justification comment, bare `except:` ban, exhaustive-enum `else:` ban (derived variants + hardcoded list), LOC soft 350 / hard 450, strict `nim.cfg` required tokens and no `:off` demotions, no third-party `requires`, no `--hints:off`, widget-kind token presence in `docs/13`/`WIDGET_QUICKREF`/`widgets_catalog.json`, README conformance fractions, fixture MANIFEST FNV hashes + build-vs-fixture equality (conditional), ADR range substring, AGENTS `src/core` file count, suite counts in docs/03 + CONTRIBUTING, `nim_wasm.cfg` token check, conformance runner `Suite()` call count vs JSON count.

Loopholes (details in TA-07): commented cfg tokens pass; include-expanded LOC over 450 is a note only; `scripts/` and `templates/` bypass audit; `.codegraph/` not skipped; unresolved `include` silently ignored; duplicate hardcoded `CoreEnumVariants` list; constructor/signature drift not checked; unit-suite counts unguarded; fixture drift vacuous on clean checkout; one-way widget-kind doc check.

---

## 3. Detailed Findings

### 3.1 Core / Contracts / Widgets

#### Correctness and partial parity (WF)

**WF-01 [P0] `BoxFit` / `wkImage.fit` / `wkFittedBox` is not applied at draw time (docs claim Landed)**
- Evidence: `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md:422` says fit is applied at draw time; `:431` admits wiring is pending. `src/widgets/flex_layout_ext.nim:316-325` lays out `wkFittedBox` at natural size with only a comment; `src/widgets/catalog_media.nim:56-65` stores `fit` on the widget; `src/widgets/reconciler.nim` never reads `w.fit`; `src/contracts/nodes.nim` has no fit field; `src/core/draw_builder.nim:37-44` emits `cmdImage` without `srcRect`; `cmdImage.srcRect` exists (`src/contracts/draw_cmd.nim:95-96`) and is implemented in GL (`render_gl.nim:102-113`) and software (`render_software.nim:148-158`) but ignored in Vulkan (`vulkan_renderer.nim:249-251`).
- Impact: `imageWidget(fit = bfContain/bfCover/bfScaleDown)` visibly stretches; `fittedBox` is a no-op; docs/spec drifted.
- Fix: spec-first add fit metadata to `InteractiveNode` (or equivalent contract field) + schema/validator/loader; reconciler copies `w.fit`; `draw_builder` computes draw rect and `srcRect` per `bfFill/bfContain/bfCover/bfFitWidth/bfFitHeight/bfNoneFit/bfScaleDown`; implement Vulkan `srcRect`; update docs/13; add unit + conformance/golden tests (including RTL/mirror interaction with `icon_draw.nim:69-83`).

**WF-02 [P0] Accessibility roles and keyboard activation are partially unreachable**
- Evidence: `src/core/a11y_tree.nim:25-34` `parseExplicitRole` accepts only `group, button, textbox, list, dialog, link, heading`. `reconciler.nim:197` sets `a11yRole = "image"` for `wkImage`, which `parseExplicitRole` rejects and `inferA11yRole` falls back to `nkPanel` → `arGroup` (not `arImage`). `arTab` is never inferred; `"tab"`, `"slider"`, `"switch"`, `"progressbar"`, `"image"` are not parseable explicit roles. `spec/ir_schema_v2.json:608` role enum omits them. `handleA11yKeyActivation` / `focusNextA11yNode` (`a11y_tree.nim:176-275`) have only one caller in `src/app/vault_state.nim:158-165`; `src/core/frame_step.nim:51-97` has no a11y activation hook. `inferA11yRole` maps `nkSlider/nkSwitch/nkProgress/nkIcon` correctly (`a11y_tree.nim:38-62`), so only explicit roles and widget-path activation are missing.
- Impact: `wkImage` mis-announced as group; tab widgets emit `nkButton`; widget apps have no keyboard activation/traversal through the shared frame step.
- Fix: extend `parseExplicitRole` to all `A11yRole` labels; align schema role enum; reconcile tab roles (emit `a11yRole = "tab"` for tab items); wire activation/focus traversal into `stepCoreFrameWithOverlays` (avoid double slider adjustment with `widgets_forms.nim:137-149`); add tests and conformance vectors where spec applies.

**WF-03 [P1] Focus-scope grouping and `skipFocus` are dead behavior**
- Evidence: `src/widgets/scope.nim:63-69` `tagFocusGroup` only updates an existing retained entry; `wkFocusScope` emits no panel and is skipped by `reconcileTextAndCheckProps` (`reconciler.nim:163-166,289-294`); tag calls at `reconciler.nim:297,350`; `focusGroupR` is write-only. `stepFocusNavigation` (`core/interaction.nim:158-188`) and `focusNextA11yNode` (`core/a11y_tree.nim:176-209`) cycle all focusable nodes and ignore groups and `skipFocus`. `Widget.skipFocus` (`widgets/widget_types.nim:196`) has no readers.
- Fix: create/propagate retained focus-group membership during reconcile; make focus traversal honor `focusGroup`/`skipFocus` and overlay focus traps; tests.

**WF-04 [P1] Slider / range-slider focus ring is never emitted**
- Evidence: constructors set `styleFocus.outlineColor/Width/Offset` (`widgets/catalog.nim:293-296`, `catalog_chrome.nim:242-247`); `emitFormWidgetDrawCmds` (`core/widgets_forms.nim:210-380`) never calls `emitStyleShadowAndOutline`; only `draw_builder.nim:28,166` and `multiline_text.nim:354` call it. Table/viewport/document/rich-text emitters also bypass multi-shadow/outline support (`draw_primitives.nim:110-141`).
- Fix: emit shared style shadow/outline before fills in form/table/viewport/document/rich-text emit paths; add golden/unit test for `:focus` on slider/checkbox/select/switch.

**WF-05 [P1] `wkAnimatedBuilder` runs its builder only at construction**
- Evidence: `widgets/animation.nim:208-213` calls `builder(controllerValue(controller))` once; `Widget` has no builder field; reconciler treats it as a no-panel wrapper (`reconciler.nim:154-166`); `tests/test_widgets_parity_c.nim:128-150` confirms construction-only.
- Fix: either implement retained controller/builder ticking through explicit `dt` stepping and rebuild emission, or explicitly mark construction-only in docs/API and remove "Landed" claim for live rebuilds. Prefer implementation: add closure + controller retained state, step in frame/animate path, unit test with explicit `dt`.

**WF-06 [P1] `wkExpansionTile` retained state is write-only; tile is not self-interactive**
- Evidence: layout reads prop `w.expandedInit` (`flex_layout_ext.nim:353-361`); `reconciler_state.nim:262-268` writes `stE.expanded` never read elsewhere; constructor emits plain header/body (`catalog_surfaces.nim:65-73`); chevron node is `nkPanel` which hit-testing skips (`interaction.nim:50`); showcase flips prop manually (`audit_showcase_main.nim:180-182`).
- Fix: read retained expanded state, make header/chevron clickable/toggleable, preserve state across rebuilds; test.

**WF-07 [P1] `wkCarousel` / `wkPageView` paging behavior is static; bounce state lost on rebuild**
- Evidence: `catalog_surfaces.nim:93-100` carousel selects one page at construction without setting `axis = axHorizontal` or page-view flag; `scroll_widgets.nim:34-47` pageView defaults horizontal and preselects child; `reconciler.nim:241-247` sets `isPageView` only for `wkPageView` and axis from `w.axis`; `RetainedWidgetState.pageIdx` (`widget_types.nim:250`) never read/written; no swipe/drag paging in `gesture_dispatch.nim`; `clampVirtualListState` clamps `scrollY` every rebuild (`reconciler_state.nim:18-24,110-111`), discarding `spBouncing` overscroll; bounce envelope ±48 in wheel path (`virtual_list.nim:139,152`) vs ±64 constant (`:238`).
- Fix: retained page index + horizontal page geometry/snapping, swipe/drag page change, sync `VirtualListState.pageIndex`; preserve bounce state across rebuilds.

**WF-08 [P1] Overlay/navigator state split between widget props and core `OverlayState`**
- Evidence: `reconciler.nim:309-341` emits `overlayInitialOpen` every rebuild; `core/overlay.nim:62-71` `initOverlays` re-adds all initially open overlays from current screen; `evOverlayClose` ignored by showcase (`audit_showcase_main.nim:332`); app booleans not updated on Esc/outside click (`overlay.nim:271-300` only emits events); `popRoute` never sets `routeResult`, which is repurposed by `AnimatedSwitcher` (`widgets/animation.nim:165-197`). No tests for overlay state across rebuilds.
- Fix: define ownership (reconciler-retained vs app prop), prevent rebuild reopening dismissed overlays, wire close events into retained/app state, set `routeResult` on popRoute or stop claiming it; tests.

**WF-09 [P1] `wkSemantics` wrapper loses fields; `excludeSemantics` changes layout; `expanded` flag wrong**
- Evidence: `wkSemantics` is no-panel (`reconciler.nim:163-166`) so the a11y copy block at `reconciler.nim:193-195` is skipped for raw `Widget(kind: wkSemantics, ...)`; `semantics()` works only because constructor stamps fields onto the child (`semantics_widgets.nim:9-18`). `excludeSemantics` sets `visible = false` (`semantics_widgets.nim:27-31`), removing it from layout/hit-testing (Flutter keeps layout). `buildA11yTree` sets `expanded = n.visible and overlay.kind != okNone` (`a11y_tree.nim:142`), marking every visible overlay-capable node as expanded. `mergeSemantics` mutates label but does not merge child names/values.
- Fix: handle `wkSemantics` prop copy in reconciler; add layout-neutral semantics-excluded flag; fix `expanded`; tests.

**WF-10 [P1] Theme reskin claims exceed implementation**
- Evidence: `applyThemeToScreen` handles checkbox/radio/select/slider accents only (`widgets/theme.nim:323-324`), omits `nkSwitch`/`nkProgress`; docs claim rich-text code pills are reskinned (`docs/13:392`) but pill colors are hardcoded from text luminance (`core/rich_text.nim:86-90,176-180`) and spans are never touched; `nkDocument` styles untouched. Heuristic color-class remapping (`theme.nim:269-303`) is brittle.
- Fix: reskin all node kinds/spans/doc styles and add tests, or narrow docs.

**WF-11 [P1] IR loader drops contract/schema fields**
- Evidence: `VisualStyle.letterSpacing` exists in schema (`spec/ir_schema_v2.json:259`) and contract (`contracts/style.nim:71`) but `parseVisualStyle` never reads it (`core/ir_loader.nim:161-189`), extractor never emits it, and strict validator `StyleKeys` omits it (`tools/extractor/ir_validator_strict.nim:35-40`). `parseTransform2D` parses only translate/scale (`core/ir_loader_v2.nim:24-32`), dropping `rotationRad/originX/originY` from `contracts/animation_types.nim:7-14` (schema also lacks them). `parseTextAreaSpec` ignores `currentLineHighlight` (`ir_loader_v2.nim:156-165`) despite contract (`contracts/typography_types.nim:26`) and widget catalog (`catalog.nim:213,224`). `parseSvgPaths` ignores `opKind/strokeCap/strokeJoin` (`ir_loader.nim:143-159` vs `contracts/nodes.nim:123-132`). Strict validator `NodeKeys` omits `readOnly/icon/a11yHint/a11yValue` (`ir_validator_strict.nim:20-30`).
- Fix: decide each field's source of truth spec-first: parse in loaders, extract in extractor, validate in strict validator, document in schema, add round-trip tests; or remove unused fields from contracts/schema with an ADR-level note.

**WF-12 [P1] Baseline metrics not threaded through default/widget paths; stale comments**
- Evidence: `baselineOf` works when metrics supplied (`flex_leaf.nim:37-53`; `layoutWidgetTree(metrics=...)` `flex_layout.nim:393-399`), but `reconcileAndLayout` defaults `metrics = nil` (`reconciler.nim:413`) and `mountWidgetsInViewport` has no metrics parameter (`reconciler_mount.nim:19-43`). Only `audit_showcase_main.nim:401` passes real metrics. `baselineOf` adds `w.padding.top` for `wkBaseline` (`flex_leaf.nim:42-43`) but `wkBaseline` layout does not apply padding (`flex_layout_ext.nim:296-305`). `flex_layout_ext.nim:3-6,297` says baseline deferred while `docs/13:282` says deferred and `docs/13:430` says landed.
- Fix: thread `TextMetricsMeasurer` through widget mount/reconcile APIs with EM fallback; fix padding/baseline mismatch; reconcile docs/comments; tests.

**WF-13 [P1] `documentView` host pipeline unwired in shared frame step; double layout and deep compare**
- Evidence: `collectDocumentHosts`, `updateDocumentWidget`, `scrollDocumentToAnchor` (`widgets/document_widget.nim:74-163`) have no callers in `src/app/`; `draw_builder` only renders `nkDocument` when `docHosts` table supplied (`draw_builder.nim:292-315,334`); showcase constructs `documentView` (`showcase_3d_ext.nim:307`) without calling collector/updater. `adoptDocumentProps` deep-compares `w.docBlocks != st.docHost.blocks` every reconcile (`document_widget.nim:61`) despite `blocksVersion`; `flex_leaf.nim:144-158` and `flex_layout_ext.nim:124-131` create throwaway `DocViewState` and run full layout, duplicating retained host layout (`document_widget.nim:31-36`).
- Fix: integrate host collection/update into `frame_step`/app loops, use version/style keys instead of deep compare, reuse retained doc layout in intrinsic/layout passes, tests.

**WF-14 [P1] Gesture arena external members and multi-pointer identity incomplete**
- Evidence: `registerArenaMember` unused (`core/gesture_recognizers.nim:42-46`); `updateGestures` resets arena every press (`:105`), discarding pre-registered members; `makeGestureEvent` hardcodes `pointerId: 0'i32` (`:51-56`); `UInputState.pointerCount/secondX/secondY` only drive pinch; `resetGestureTracker` no callers.
- Fix: implement multi-pointer tracking/pointer ids and external member registration or remove APIs/docs claims; tests.

**WF-15 [P1] Snapshot/ValueNotifier hosts are static at construction; hardcoded English loading label**
- Evidence: `notifier.nim:65-99`; reconciler ignores `snapKind`; `ValueNotifier` listeners never connected to frame/rebuild loop; `Loading...` hardcoded (`notifier.nim:87`) instead of i18n key.
- Fix: reactive snapshot state or explicit documented limitation; i18n loading label; tests.

**WF-16 [P1] Tab/navigation selection app-driven; picker props write-only**
- Evidence: `wkTabBar` retained `tabIndex` initialized once and only updated if app mutates retained state directly (`reconciler.nim:363-370`, `audit_showcase_main.nim:310-323`); `wkTabView`/`wkNavigationBar`/`wkNavigationRail`/`wkSegmented` set `hasTabSel/tabSel` (`catalog_chrome.nim:58,72,96,230`) but reconciler ignores them (only `wkTabBar` at `reconciler.nim:370,273`); navigation bar/rail tab buttons have no callbacks (`catalog_chrome.nim:50-53,64-67`); `dateY/dateM/dateD/hour/minute` set by pickers (`catalog_surfaces.nim:181,236`) never read (`widget_types.nim:190-194`).
- Fix: make tab containers/nav bars interactive with retained selection and callbacks; wire picker props or remove dead fields; tests.

**WF-17 [P1] `InheritedScope` direction/window/textScale not consumed**
- Evidence: `widgets/scope.nim:4-6,16-20`; `reconciler.nim:415-416` documents v1 consumes theme only (used `:428`); `effectiveFontSize` only referenced by `tests/test_widgets_parity_a.nim:140-142`; `docs/13:432` acknowledges.
- Fix: apply textScale to typography/measurement and direction to RTL mirroring, or narrow public surface and docs.

**WF-18 [P2] Rich-text RTL split path uses LTR direction**
- Evidence: `core/rich_text.nim:93,105,112` `appendTokenOrSplit` calls `pushRichChunk(..., ldLtr, ...)` for oversized tokens even when layout is RTL; regular tokens use `dir` at `:181-184`.
- Fix: pass enclosing direction; regression test with Arabic/UTF-8 tokens.

**WF-19 [P2] A11y range slider thumb and double-adjust risk**
- Evidence: `a11y_tree.nim:248-272` for `isRange` left/right always adjusts `rangeMax` and clamps against `rangeMin`; `widgets_forms.nim:137-149` also handles focused slider arrow keys, so calling both in one app loop can double-adjust.
- Fix: support low/high thumb selection, single authoritative keyboard handler; tests.

**WF-20 [P2] ADR-015 headless producers incomplete**
- Evidence: `cmdLayerPush/cmdLayerPop`, `backdropBlurRadius`, `dashArray`, `fillRule` have contract/backend support (`contracts/draw_cmd.nim:21-22,96-113`) but no producer in `src/core`/`src/widgets`; rounded `cmdClipPush` only produced by select popup (`core/widgets_forms.nim:416`).
- Fix: document as backend-ready contract or add producers where features exist; conformance vectors.

#### Duplication, dead code, oversized files (CL)

**CL-01 [P2] Leaf sizing formulas duplicated and already divergent**
- `flex_leaf.nim:55-276` `layoutLeaf` vs `flex_layout_ext.nim:52-207` `intrinsicSize` encode sizing for ~25 widget kinds independently. Example divergence: `wkProgress` intrinsic always 180 unless explicit width vs leaf bounded width (`flex_leaf.nim:215-218`); list/view branch order differs.
- Fix: extract shared natural-size function/table.

**CL-02 [P2] Rich-text style normalization and `emitTaRect` duplicated**
- `core/rich_text.nim:262-307` duplicates `draw_primitives.nim:21-47,110-141` and diverges (no multi-shadow/outline). `multiline_text.nim:260-262` `emitTaRect` duplicates `draw_primitives.nim:49-51` `emitFlatRect`.
- Fix: use shared primitives.

**CL-03 [P2] Duplicated select popup click logic, empty `IconSpec` literals, default style constructors**
- `core/widgets_forms.nim:20-43` vs `:92-105`; empty `IconSpec` literal repeated at `reconciler_state.nim:258-260,288-290,303-305,334-336` and `reconciler.nim:357-359`; `visW`/`selVariant` duplicated across `catalog_chrome.nim:7-14`, `catalog_surfaces.nim:10-14`, `catalog_media.nim:7-8`.

**CL-04 [P2] Write-only/dead fields and APIs**
- `Widget.skipFocus` (`widgets/widget_types.nim:196`), `RetainedWidgetState.pageIdx` (`:250`), `progVal` (`:258`), `expanded` write-only (`reconciler_state.nim:264`), `focusGroupR` write-only (`scope.nim:68`), `hasExpandedInit` (`:184`), `routeResult` misuse (`:260`), picker props `dateY..minute` (`:190-194`), `hasTabSel/tabSel` on non-tab kinds, `registerArenaMember`/`resetGestureTracker` (`gesture_recognizers.nim:42-49`), inert nav bar/rail buttons (`catalog_chrome.nim:50-53,64-67`).
- Fix: wire each into behavior or remove with docs/tests update (respect frozen ADR-012 field list: superseding ADR needed to rename/remove frozen identifiers).

**CL-05 [P2] Oversized core/widget files**
- `widgets/reconciler.nim` 443; `core/widgets_forms.nim` 438; `core/document_view.nim` 434; `core/multiline_text.nim` 432 (+36 include `text_area_scrollbars_inc.nim` = 468 expanded, exceeding 450 hard cap but audit treats include-expanded overflow as note only); `widgets/flex_layout.nim` 400; `core/draw_builder.nim` 381; `widgets/flex_layout_ext.nim` 375; `core/ir_loader_v2.nim` 374; `core/ir_loader.nim` 357; `core/rich_text.nim` 351.
- Fix: split along existing data boundaries and make include-expanded LOC an audit error (TA-07).

**CL-06 [P1] Documented widget constructors do not match implementation**
- `spec/widgets_catalog.json:18,23-31,40,43,59,118` and `docs/WIDGET_QUICKREF.md:29-42,49,52,66,82` advertise:
  - `paddingBox` — actual `padding` (`widgets/catalog.nim:58`)
  - missing `constrainedBox`, `aspectRatio`, `fittedBox`, `fractionallySized`, `overflowBox`, `offstage`, `baselineBox`
  - `intrinsicWidth(child,id)` / `intrinsicHeight(child,id)` — actual layout procs `intrinsicWidth(w, measure, store)` / `intrinsicHeight(...)` in `flex_layout_ext.nim:209,213`
  - `imageBox` — actual `imageWidget` (`catalog_media.nim:56-62`)
  - `snapshotHost(id,state,...)` — actual `snapshotHost(id; kind:int32; loading; content; error)` (`notifier.nim:65-66`)
  - `tooltip` vs `toolTip`, `richText(...wrapText...)`, `textArea(...lineNumbers...)` vs `showLineNumbers`.
- `shapeshifter widgets --json` embeds the catalog via `staticRead("../../spec/widgets_catalog.json")` (`src/cli/shapeshifter_cli.nim:11`), so it prints inaccurate constructors. Phase 2 layout kinds have no catalog constructors; tests construct raw widgets (`tests/test_widgets_parity_a.nim:15-19`). Drift check only asserts token presence (`tools/audit/drift_checks.nim:216-222`).

#### Efficiency hotspots (PF-C)

- **PF-C1 [P1] O(n²) linear ID lookups in frame paths**: `findNodeIndex` linear scan (`core/interaction.nim:12-16`), 33 call sites. Hot: `animator.nim:131-136` `findMotionTrackIdx` per node/per ancestor (`:218,244`), called from `draw_builder.emitSingleNode` (`draw_builder.nim:248,257,264`) and hit-testing (`overlay.nim:224,237,305`); `draw_builder.nim:339-365` `rootOverlayForNode` per node + all-nodes-per-overlay; `emitSingleNode` allocates `clipIds` per node (`:251`); `overlay.nim:171-242` focus trap + `hitTestWithOverlays` nested linear scans every frame via `frame_step.nim:88`; `a11y_tree.nim:84-148` tree build; `virtual_list.nim:191-236` scans all nodes per viewport per frame; `animator.nim:138-152` `rebuildTracksById` O(n×tracks); `flex_solver.nim:205-263` `directChildrenOf` + nested root detection.
- **PF-C2 [P1] Quadratic text measurement/hashing**: `text_wrap.nim:42-67` measures growing prefix per grapheme; `ensureTextAreaWrap` hashes entire text before cache check (`text_wrap.nim:108-137`), called each frame/draw (`multiline_text.nim:361`, `:127`, `:170,251`); `text_input.nim:41-65` `runeIndexAtX` prefix measure; `multiline_text.nim:27-45` `caretAtLineX`; `core/i18n.nim:290-298` `opShrinkToFit` linear 0.5px decrement rather than binary search.
- **PF-C3 [P1] Rich-text cache key copies/hashes spans on every call** (`rich_text.nim:131-149`), single table cleared wholesale at 256 entries (`:235-237`), fresh `RichFragment` seq each call; called per frame and per document table cell (`document_view.nim:209,307`).
- **PF-C4 [P2] Table/viewport per-frame churn**: `widgets_table.nim:77-88` comparator re-parses numeric cells + `toLower` per comparison; col bounds seq per header click/draw (`:38-51`); `fitTextToWidth` per cell/frame (`:223,266`); `draw_viewport.nim:54-56,83-85,102-104,116-118` fit per visible row/cell each frame.
- **PF-C5 [P2] Per-frame allocations in emit paths**: `draw_primitives.nim:118-119` allocates `@[style.shadow]` per panel/text; `draw_builder.nim:12` gradient stops, `:94` path pts, `:251` `clipIds`, `:278` rows; `widgets_forms.nim:177,238,300-301,334,434` point/click seqs + `arcPts` trig per 6°; `multiline_text.nim:275-292,306-307`; `draw_builder.nim:175-237` text input display/caret string allocs; `overlay.nim:174`, `interaction.nim:162`, `reconciler_state.nim:178-184`, `reconciler.nim:417-437`.
- **PF-C6 [P1] Legacy draw overload resets animator/overlay state every call**: `draw_builder.nim:373-381` constructs `AnimatorState()` and `initOverlays(screen)` per call; used by `studio_state.nim:219`, `desk_state.nim:340,346` → CSS transitions and overlay state do not persist and nodes are rescanned every frame.
- **PF-C7 [P2] Document double layout / deep compare** (also WF-13): `document_widget.nim:61`, `flex_leaf.nim:144-158`, `flex_layout_ext.nim:124-131`, `document_view.nim:179-215`.
- **PF-C8 [P2] Per-frame scans in apps**: `reactive.syncBindings` every frame in `desk_state.nim:58-59`, `studio_state.nim:108` (no generation early-out); `theme.applyThemeToScreen` per reconcile per BakedView (`reconciler.nim:89`) and hybrid screen (`hybrid_state.nim:110`); `a11y_tree.buildA11yTree` every vault frame/event (`vault_state.nim:76`).

---

### 3.2 Backends / Renderers / Platform

#### Module inventory and wiring

- **Native platform facade** `platform_native.nim:277` (Wayland/X11/Win32/Cocoa dispatch, popups, capabilities) — used by `audit_showcase_main`, `vault_main`, `desk_main`, `hybrid_main`, `studio_main`, `native_popup_host`, `showcase_3d_ext`; tests `test_native_os_p11`, `test_native_gl_smoke`, `test_vulkan_smoke`.
- **X11 family** (`platform_x11.nim` 383, `platform_x11_multi.nim` 133, `platform_x11_win.nim` 43, `platform_x11_popup.nim` 67, `x11_clipboard_dnd.nim` 75, `x11_gl_abi.nim` 276) — via `platform_native`; multi used by desk.
- **Wayland family** (`platform_wayland.nim` 446, `platform_wayland_win.nim` 164, `wayland_abi.nim` 385, `wayland_load.nim` 88, `wayland_probe.nim` 31, `wayland_descriptors.nim` 232, `wayland_clipboard.nim` 292, `wayland_text_input.nim` 194, `wayland_popup.nim` 185) — via `platform_native`; probe in live smoke.
- **Win32/Cocoa** (`platform_win32.nim` 342, `win32_abi.nim` 211, `platform_win32_popup.nim` 78; `platform_cocoa.nim` 190, `cocoa_abi.nim` 69, `platform_cocoa_popup.nim` 71) — compile-checked cross-OS only; popup modules not even in `cross_check`.
- **Legacy SDL2** (`platform_sdl.nim` 367, `sdl_abi.nim` 209) — still imported by `main.nim:6`, `showcase_main.nim:7`, `pipeline_main.nim:6`; loads `libSDL2-2.0.so.0` via dynlib at runtime (`sdl_abi.nim:4-9`), contradicting README:14 "zero libSDL2 required" for those binaries.
- **OpenGL** (`render_gl.nim` 261, `render_gl_types.nim` 143, `render_gl_layer.nim` 372, `render_gl_text_inc.nim` 70, `render_gl_init_inc.nim` 123, `gl_loader.nim` 316, `gl_shaders.nim` 342, `gl_shaders2.nim` 281, `render_gl_images.nim` 71, `render_gl_3d.nim` 333) — used by nearly all apps/tests.
- **Software** (`render_software.nim` 402, `render_software_layer.nim` 215, `visual_math.nim` 229) — tests/goldens only.
- **Backend selector** `render_backend.nim` 162 — only `audit_showcase_main`, `native_popup_host`, `showcase_3d_ext`, `test_vulkan_smoke`; other apps bypass it.
- **Vulkan** (`render_vulkan.nim` 72, `vulkan_abi.nim` 289, `vulkan_abi_wsi.nim` 195, `vulkan_abi_pipe.nim` 297, `vulkan_device.nim` 237, `vulkan_swapchain.nim` 253, `vulkan_pipeline.nim` 215, `vulkan_spirv.nim` 269, `vulkan_renderer.nim` 307, `vulkan_3d.nim` 60) — opt-in, showcase only, not feature-complete.
- **Fonts** (`font_stb.nim` 445 + `font_metrics_inc.nim` 418 + `font_faces_inc.nim` 48; `font_ft_hinter.nim` 447, `font_ft_color.nim` 55, `font_harfbuzz.nim` 311, `font_config.nim` 147, `font_system.nim` 187) — HarfBuzz wired default via `app/bootstrap.nim:28-38` unless disabled.
- **Other** `image_stb.nim` 65, `icon_system.nim` 400, `svg_path.nim` 288 + `svg_path_inc.nim` 263, `os_services.nim` 344, `a11y_linux.nim` 99 (used only by `vault_main.nim:69-76,127` and `test_native_os_p11`), `native_popup.nim` 88, `popup_math.nim` 20.

#### Findings (BE)

**BE-01 [P0] Windows native popup does not compile / cannot work**
- Evidence: `src/backends/platform_win32_popup.nim:44` uses `PfdTypeRgba` undefined in `win32_abi.nim:98-100`; `:48,76` call `winReleaseDC` while ABI defines `winReleaseDc` (`win32_abi.nim:180`); `:31` registers class `"ShapeshifterWin32"` while `platform_win32.nim:215,219` registers `"ShapeshifterWin32Class"` and `CreateWindowExW` (`:35`) has no registered class/WndProc; `toWideStr` (`:16-19`) is ASCII-only, not UTF-8→UTF-16. `shapeshifter.nimble:82-89` cross-check omits popup modules.
- Fix: define/use `PfdTypeRgba`, fix `winReleaseDc`, align class registration + WndProc, proper UTF-8 conversion; add `platform_win32_popup`, `platform_cocoa_popup`, `native_popup`, `platform_native`, `render_backend`, `render_gl_3d` to `cross_check`; add compile-only checks in gate where possible.

**BE-02 [P0] macOS SF Symbol icon path calls wrong Objective-C class/selectors**
- Evidence: `src/backends/icon_system.nim:274-277` allocates `NSImage` and sends `initWithCString:` (NSImage doesn't implement it); `:279` sends `imageWithSystemSymbolName:defaultAction:` while AppKit selector is `imageWithSystemSymbolName:accessibilityDescription:` (or `...variableValue:`). Stale comments `icon_system.nim:2` ("macOS deferred") though SF Symbols implemented `:212-320`; no-op `:176`.
- Fix: allocate `NSString` properly (`NSString alloc` + `initWithUTF8String:`), correct selectors, memory management; guard with macOS compile/runtime test; update comments.

**BE-03 [P0] Vulkan atlas/descriptor lifecycle bugs and pool exhaustion**
- Evidence: `vulkan_pipeline.nim:106-110` descriptor pool `maxSets: 128` with FREE flag, but `VkPipeProcs` (`vulkan_abi_pipe.nim:245-275`) loads no `vkFreeDescriptorSets`; `VulkanTexture.destroy` (`vulkan_pipeline.nim:138-142`) never frees/reuses `descSet`. Every glyph upload marks `atlasDirty` (`vulkan_renderer.nim:183-201`); `renderFrame` destroys/recreates whole 2048² atlas texture after batches already built with old descriptor set (`vulkan_renderer.nim:271-274`), causing use-after-destroy and after 128 atlas rebuilds pool exhaustion. `createVulkanTexture` allocates a command buffer per texture with no free (`vulkan_pipeline.nim:175-179`) and calls `vkQueueWaitIdle` per texture creation (`:201`); `registerImages` overwrites IDs without destroying old textures (`vulkan_renderer.nim:205-214`).
- Fix: persistent atlas image updated via partial `vkCmdCopyBufferToImage`/staging (or reuse descriptor set + free old via `vkFreeDescriptorSets`), defer destruction until fence, free command buffers, destroy old image textures on overwrite, remove/reuse unused `whiteTex` (`vulkan_renderer.nim:20,165,179`).

**BE-04 [P0] Vulkan VBO/atlas race across frames in flight**
- Evidence: `MaxFramesInFlight = 2` (`vulkan_swapchain.nim:9`); `beginFrame` waits only current `curFrame` fence (`:207-208`); `renderFrame` uploads vertices into single host-visible `vboMem` (`vulkan_renderer.nim:276-284`) **before** `sw.beginFrame` (`:287`), so frame N+1 can overwrite frame N's in-flight buffer; atlas destroy/recreate at `:271-274` also precedes fence wait.
- Fix: double-buffer VBO/atlas per frame-in-flight or move uploads after fence wait; add synchronization test/validation layer smoke if available.

**BE-05 [P0] GL 3D scene erased by overlay encode pass when `encodeFinal` active**
- Evidence: `render_gl_layer.nim:334-338` `drawEncodeBlit` copies `surfaceFbo` to default framebuffer; `render_gl.nim:227-237` `renderOverlayPass` binds `surfaceFbo` when `encodeFinal` and calls `drawEncodeBlit` again. Apps draw 2D (`renderFrame` blits `surfaceFbo`), then 3D directly to default FB (`hybrid_main.nim:51-53`, `studio_main.nim:50-54`), then overlay pass; final blit copies 2D-only `surfaceFbo` over default FB, erasing 3D. Triggers when default FB is not sRGB-capable (`render_gl_init_inc.nim:50-52`, `render_gl_layer.nim:323-332`).
- Fix: render 3D into `surfaceFbo` before encode blit, or order blit/3D/overlay explicitly; unify with `render_backend.nim:137-145`; test with sRGB probe mock/wayland.

**BE-06 [P0] GL 3D sRGB and 2D/3D ordering inconsistencies**
- Evidence: `render_gl_3d.nim:268-270` clears with raw `colorF4(frame.clearColor)`; `Frag3DSrc` (`:71-92`) outputs sRGB-scaled `baseColor` without linearization while `GL_FRAMEBUFFER_SRGB` enabled at init (`render_gl_init_inc.nim:50-54`); 3D always renders to FB0 after `drawEncodeBlit` (`render_backend.nim:137-142`), bypassing linear surface FBO/MSAA pipeline. `render_backend` draws 2D then 3D, so HUD in 2D `cmds` inside 3D viewport is overdrawn by 3D, unlike hybrid/studio apps which draw overlay after 3D.
- Fix: render 3D into same linear FBO/target, linearize materials/clear consistently, define and test painter order contract for 2D/3D/overlay.

**BE-07 [P1] Vulkan feature set far below GL/software, docs overclaim**
- Evidence: `vulkan_renderer.nim:229-231` shadow = flat unblurred rect (ignores blur/spread/inset); `:232-234` gradient = flat rect with first stop only; `emitVkRect` ignores edge borders/colors (`:228`, `:55-119`) and has no AA; `:249-251` `cmdImage` ignores `srcRect`, image radii, rounded clipping; `:252-259` clip ignores `clipRadii`; `:263-268` layer opacity multiplies vertex alpha without offscreen isolation (wrong for overlapping children); blend modes ignored (pipeline fixed SRC_ALPHA/ONE_MINUS_SRC_ALPHA `vulkan_pipeline.nim:56-61`). `vulkan_3d.nim:19-60` flat directional Lambert with averaged model-space normals (`:50-53`), painter sort by average z (`:58`), no depth buffer, no clip scissor, no shadows/PBR/rim/hemisphere/wireframe. `render_vulkan.nim` vs `vulkan_device.nim` duplicate loader/device setup (`render_vulkan.nim:18-47` vs `vulkan_device.nim:111-124`). `test_vulkan_smoke.nim` not in any task/CI.
- Fix: implement parity items or explicitly scope Vulkan as subset and correct docs/06:199-207, PROGRESS.md:24-29; wire smoke into live CI.

**BE-08 [P1] Wayland text-input-v3 partial vs docs claim**
- Evidence: `docs/06:187` claims surrounding text managed; `wayland_text_input.nim:8-14` has no `TiSetSurroundingText` opcode; `syncWaylandIme` (`:159-194`) sends only enable/content-type(0,0)/cursor rect/commit; `delete_surrounding_text` no-op (`:103-104`); no `set_text_change_cause`; content purpose/hint always 0/0. Basic preedit/commit works (`:106-132`).
- Fix: implement surrounding text/change cause/delete/content purpose/hint or narrow docs; tests.

**BE-09 [P1] `a11y_linux` is an announcement signal, not an AT-SPI2 tree**
- Evidence: `a11y_linux.nim:38-64` loads libdbus/libatspi and calls `atspi_init()` only as probe; `publishA11ySnapshot` (`:66-90`) emits a D-Bus Announcement signal on hardcoded path; no accessible registry/roles/children/actions; no Windows UIA / macOS NSAccessibility; only `vault_main` uses it. Docs/09 Phase 11 matrix and docs/06:173 claim native accessibility trees.
- Fix: implement real AT-SPI tree or rename/limit bridge + narrow docs; decide owner scope for UIA/NSAccessibility.

**BE-10 [P1] X11 IME advertised (`canImeSync: true`) but sync is a no-op**
- Evidence: `platform_native.nim:111`; `platform_x11.nim:365-366` `syncIme` discards args; XIC created with `XimStyleNothing` (`:160-161`); no preedit/spot location.
- Fix: implement or set `canImeSync: false` for X11 and update docs.

**BE-11 [P1] Win32/Cocoa platform parity gaps**
- Evidence: Linux-only window ops (`platform_native.nim:116-168` `setWindowMaximized`, `setWindowFullscreen`, `minimizeWindow`, `startWindowMove/Resize`, `showWindowMenu`, `moveResizeWindow` are `else: discard`); `audit_showcase_main.nim:438-439` calls minimize/maximize unconditionally (silent no-ops Win/Cocoa). Cocoa `pollEvents` (`platform_cocoa.nim:96-156`) handles limited mouse downs, `rightMouseDown` never cleared (`:125`), no drag events, no right/middle up; hidden-window false close (`:150-152`). Cocoa OpenGL pixel format attr `ColorSize=8` (`platform_cocoa.nim:45`, `platform_cocoa_popup.nim:36`) suspicious (needs 24/32). macOS drop unsupported and reported honestly (`platform_native.nim:206-210`).
- Fix: implement missing window ops or gate by capability; fix Cocoa event loop/pixel format; add hardware checklist items.

**BE-12 [P1] Wayland key repeat missing**
- Evidence: `platform_wayland.nim:167` `onKbdRepeat` empty no-op; no repeat timer in `pollEvents` (`:399-422`); holding Backspace/arrows does nothing.
- Fix: implement repeat timer/rate from seat/keyboard or document limitation; test.

**BE-13 [P1] Vulkan opt-in only wired into showcase apps; docs overclaim**
- Evidence: only `audit_showcase_main`, `native_popup_host`/`showcase_3d_ext` use `render_backend.nim`; `vault_main.nim:65-75` probes Vulkan and shows badge while rendering GL (`:82`); desk/hybrid/studio/main/showcase/pipeline hardcode GL or SDL; README:97-99 / docs/06:207 / WIDGET_QUICKREF.md:10 imply general selector.
- Fix: route all apps through `render_backend` or narrow docs/README/quickref.

**BE-14 [P2] Vulkan color emoji missing in non-HarfBuzz fallback**
- Evidence: shaped path handles `g.isColor` (`vulkan_renderer.nim:138-144`); non-shaped fallback (`:149-157`) ignores `g.isColor`/`colorPixels` → color glyphs vanish when HarfBuzz disabled/unavailable.
- Fix: implement color glyph path or match GL fallback behavior.

**BE-15 [P1] Resource leaks, blocking calls, unchecked returns, portability risks**
- Wayland `readOfferPipe` (`wayland_clipboard.nim:62-90`) re-enters `wlDispatchPending` from callbacks and polls 50×50 ms (up to 2.5 s) synchronously; called from `ClipboardOps` closure (`:237-247`); `onWlSourceSend` (`:160-172`) blocks event thread writing full clipboard text into pipe.
- X11 clipboard busy-poll up to 80 ms (`x11_clipboard_dnd.nim:30-45` called from `platform_x11.nim:41-48`).
- `platform_x11_multi.syncDetachedCursor` leaks an X cursor on every cursor-kind change (`platform_x11_multi.nim:73-84`).
- `os_services.runCmdCapture` leaks `Process` handle (`os_services.nim:201,209,211`) and polls without draining stdout (deadlock risk if pipe buffer fills, `:204-215`); `queryOsAppearance` invokes 5–7 subprocesses sequentially at every startup with 600 ms timeout each (`:232-343`).
- `platform_wayland.initWaylandPlatform` failure path leaks bound proxies/libs (`platform_wayland.nim:286-288`); `destroy()` teardown order `eglTerminate` before `eglWinDestroy` (`:424-446`).
- `render_gl_images.uploadRgbaImage` same-size update path sets `MinFilter=GlLinear` and never regenerates mipmaps (`render_gl_images.nim:30-35`), ignores `srgb` changes (`:42-49`).
- `font_harfbuzz.nim` hard-codes Linux x86_64 FreeType struct offsets (`:23-31,260-291`); on arm64/macOS/Windows `rasterizeHbGlyph` returns empty and `tests/test_phase9_typography_bidi.nim:127` asserts `bmp.w > 0` → gate fails on arm64 Linux. `shapeWithFace` doesn't check `hbBufferCreate` nil (`:221-250`).
- `font_ft_hinter.nim` calls `FT_Set_Pixel_Sizes` per glyph (`:255-256,383-384`) and `FT_Get_MM_Var`/alloc/free per glyph miss (`:210-238`).
- `render_gl.nim:222-225` debug frame dump hardcodes `/tmp/opencode/default.ppm`; `dumpGlPpm` opens without try (`render_gl_layer.nim:171-185`).
- Unchecked returns: Vulkan `renderFrame` result ignored (`render_backend.nim:124,130,132`); `vulkan_swapchain.beginFrame` ignores `waitFences` result (`:208`), `endAndPresent` failure leaves fence state, recreate on format change doesn't rebuild renderPass (`:199-203,144-146`); Wayland `onKbdKeymap` ignores negative fd (`:97-110`); `a11y_linux.publishA11ySnapshot` increments `emittedSignals` even on send failure (`:86-89`) and unrefs shared D-Bus connection (`:92-99` questionable); `platform_sdl` discards drop events (`platform_sdl.nim:240-243`) and queued-event `hadInput` may be false (`:265-272`); `icon_system.resolveSystemIcon` does file I/O + SVG parse on every call (`:322-343`, path-only cache).
- Shared mutable state/threading assumptions: `font_stb.nim:342-344` & `font_metrics_inc.nim:235-237` toggle `ftHinter.wantShear`; `font_config.nim:102-103` global cache; `gl_loader.nim:291` global sRGB probe; `platform_native.nim:37` threadvar `gNativeUseWayland`; single GL context/single-window assumptions.
- Dead/unreferenced backend code: `DetachedWin32Window` (`platform_win32.nim:27-32`), `syncWin32TitleBarDark` (`:207-210`), `platform_sdl` unused helpers (`:81-131,349-367`), `visual_math.boxShadowCoverage` (`:68-88`), `vulkan_renderer.whiteTex` (`:20,165,179`), `platform_sdl` drop handler (`:240-243`).
- Stale comments: `icon_system.nim:2,176`, `render_gl_3d.nim:4-6`, `svg_path.nim:1-5` (claims core layer though it is backends and truncated doc sentence).

**BE-16 [P2] Duplication**
- GLSL helper blocks (`srgbToLinear*`, `sdBox4`, `clipMaskFn`, gamma pow) copy-pasted in `gl_shaders.nim:63-97,170-200,286-310` and `gl_shaders2.nim:41-63,107-136,156-184,214-238`; software duplicates gamma/LCD logic (`render_software.nim:238-246,294-317`).
- sRGB↔linear conversions implemented 6 ways: GLSL copies, `render_gl.nim:203-211`, `render_software_layer.nim:29-57`, `vulkan_swapchain.nim:22-31`, `visual_math.nim:7-9`.
- Glyph raster/pack duplicated: `font_stb.nim:296-441` `ensureGlyph` vs `font_metrics_inc.nim:205-306` `ensureShapedGlyph`; advance/bold math `font_stb.nim:323,331` vs `font_metrics_inc.nim:364-375`; vertical metrics `font_metrics_inc.nim:308-319,380-410`.
- Two URI list parsers: `os_services.nim:39-62` vs `wayland_descriptors.nim:20-57` (both tested `test_native_os_p11.nim:32,225-229`).
- Two FreeType bindings/libraries/face sets: `font_ft_hinter.nim` vs `font_harfbuzz.nim:7-18,76-102`; `bootstrap.nim` + `font_stb.nim:181-200` + `enableHarfBuzz` (`font_metrics_inc.nim:86`) load same font bytes into duplicate engines/memory copies (`font_harfbuzz.nim:118-145`).
- `pickEdgeColor` (`render_software.nim:9-23`) mirrors GLSL `pickEdgeCol` (`gl_shaders.nim:80-88`); software dither (`:136-137`) differs from GLSL (`gl_shaders.nim:337`).
- Keyboard shortcut mapping duplicated across `platform_wayland.nim:128-137`, `platform_x11.nim:197-206`, `platform_sdl.nim:160-181`; cursor-kind mapping duplicated `platform_x11.nim:348-361`, `platform_x11_multi.nim:73-84`, `platform_sdl.nim:289-302`, `platform_win32.nim:52-65`, `platform_cocoa.nim:163-176`; hovered-node loop duplicated `platform_native.nim:233-236`, `platform_x11.nim:341-345`, `platform_win32.nim:322-324`, `platform_cocoa.nim:158-160`, `platform_sdl.nim:280-286`, `platform_x11_multi.nim:65-70`.
- Wayland positioner opcodes duplicated `wayland_popup.nim:8-19` vs `wayland_abi.nim:16`; Vulkan image decode path `vulkan_renderer.nim:205-214` vs `render_gl_images.nim:57-61`; `render_vulkan.nim:18-47` vs `vulkan_device.nim:111-124`.

**BE-17 [P1] Efficiency hotspots**
- Per-frame HarfBuzz shaping with allocations: `font_metrics_inc.nim:144-203` called for every `cmdText` by GL (`render_gl_text_inc.nim:17`), Vulkan (`vulkan_renderer.nim:127`), software (`render_software.nim:244`), measurer (`font_metrics_inc.nim:349-355`). `shapeRun` allocates runs + per-rune `$r` strings (`:153,180`); `shapeWithFace` allocates `hbBufferCreate`/destroy + new seq per run (`font_harfbuzz.nim:221-250`); no shape cache keyed by text/font/dpi. Default HarfBuzz enabled (`bootstrap.nim:36-37`).
- Per-text metrics/glyph lookups: `getVerticalMetrics` (`render_gl_text_inc.nim:11`, `vulkan_renderer.nim:124`, `render_software.nim:234`); `getKernLogical` per rune (`render_gl_text_inc.nim:49`); `faceForRequest` scans all named faces (`font_faces_inc.nim:18-48`).
- GL batch thrash: `pushRect` flushes shadow/path/text (`render_gl.nim:40-41`), `emitTextCmd` flushes shadow/rect/path (`render_gl_text_inc.nim:8-10`), `emitShadow` flushes rect/path/text (`render_gl.nim:58-59`), `emitGradient`/`emitImage` call `flushAll` (`:75,104`); `flushBuf` re-uploads via `glBufferData` every flush (`render_gl_types.nim:98-107`); `setClipUniforms` linear scans clip uniforms (`:75-96`).
- Per-command allocations: `render_gl.nim:116` image verts seq; `render_gl_layer.nim:56,127,211,254,302,356` vertex seqs; GL text emoji key string concat per glyph occurrence per frame + unbounded `r.images` (`render_gl_text_inc.nim:33,60`); `render_software.rasterImage` copies decoded image (`:150`), `rasterText` allocates `runeSeq` per cmd (`:248-250`), `renderToRgba` re-decodes base64 assets every call (`:331-334`).
- Glyph atlas work: GL init zero-alloc 4–16 MB (`render_gl_init_inc.nim:100-105`); band clear allocates 1–4 MB per eviction (`:113-121`); eviction scans table (`font_stb.nim:237-252`); software swaps glyph tables + copies 4–16 MB atlas every `renderToRgba` (`font_metrics_inc.nim:4-38`); Vulkan copies 16 MB `atlasPixels` + full texture recreate + `vkQueueWaitIdle` per new glyph (`vulkan_renderer.nim:180-202,271-274`, `vulkan_pipeline.nim:144-215`); color glyph `colorPixels` retained in RAM (`font_stb.nim:95,350`).
- Startup font loading: `registerSystemFonts` reads full files (up to 4 weights per preferred family + 7 script fallbacks incl CJK TTC + emoji) into strings + FT faces (`font_system.nim:129-166`, `font_metrics_inc.nim:54-62`).
- OS appearance probe spawns 5–7 subprocesses sequentially at startup (`os_services.nim:232-343`).
- GL 3D re-uploads mesh VBO/EBO twice per frame (`render_gl_3d.nim:188-192` shadow `:212`, main `:303`); shadow map fixed 1024²; MSAA FBO recreated on viewport resize (`:216-243`).
- Vulkan frame build: `render_backend.nim:123` deep-copies `scenes3d` (`@scenes3d`) + closure; `vulkan_3d.nim:27-58` allocates/sorts `seq[Tri3D]` per frame; full vertex buffer upload per frame (`vulkan_renderer.nim:276-284`); `uploadBufferData` maps/unmaps each call (`vulkan_device.nim:225-232`).
- Platform loops: `keyQueue.delete(0)` O(n) per key event (`platform_wayland.nim:418`, `platform_x11.nim:329`, `platform_win32.nim:316`, `platform_cocoa.nim:149`); per-frame `epochTime()` (`:420/:331/:318/:154`); O(n²) dragRegion ancestor scan (`platform_wayland_win.nim:139-161`); O(n) hoveredId loop each cursor sync.
- GL per-frame `getEnv` calls (`render_gl.nim:222`, `render_gl_layer.nim:340,344,368`).
- `visual_math.triangulatePolygon` ear clipping O(n²) with `delete` inside scan (`:100-150`), `buildStrokeQuads` (`:171-229`), re-run per path per frame in all renderers (`render_gl.nim:136`, `render_software.nim:364`, `vulkan_renderer.nim:238`).

---

### 3.3 Extractor / CLI / Validator

**EX-01 [P0] Extractor silently drops motion/overlay data when a hidden interactive node exists**
- Evidence: `ExtractMotionJs` (`tools/extractor/cdp_scripts.nim:145-171`) iterates all selector matches without the hidden-interactive filter; `DiscoverR1Js` (`:176-214`) skips `ssIsInteractiveKind` nodes with `display:none`/zero client rects (`:208-211`), so `byIdx.len != nodes.len`; `cdp_session.nim:242-250` then silently skips the entire merge, losing transitions/animations/overlays for the whole screen (no warning).
- Fix: make both scripts use identical selection/filter/sort (or merge via stable element marker such as `data-ss-idx` assigned by discovery); make mismatch raise/error loudly; add fixture + live CDP regression test with a `display:none` interactive node.

**EX-02 [P1] Extractor coverage gaps**
- Pseudo-states only for button/textInput/textArea and only `:hover`/`:active` (button only)/`:focus` (`cdp_session.nim:100-124`); no panel/table/form/viewport states.
- Never extracts `letter-spacing`, `monospace`, outline fields, or `readOnly` (no hits in `tools/extractor/`), while schema/contracts include some of them (`spec/ir_schema_v2.json:259`, `contracts/style.nim:71-79`, `ir_schema_v2.json` `readOnly`) and strict validator rejects them (`ir_validator_strict.nim:17-41`).
- JS extraction lossy with warnings only: multiple box-shadows first only, unsupported background-image, rotation/skew approximated, pseudo-elements ignored, iframe/shadow DOM/canvas ignored, oversized img re-encoded (`cdp_scripts_p12.nim:86-129`); gradients first layer only and radial center fixed 0.5 (`cdp_scripts_v2.nim:43-98`); SVG flattened to polylines up to 48 steps losing caps/joins/fill-rule/text/defs (`cdp_scripts_v2.nim:117-154`); remote/oversized sprite images dropped silently (`cdp_session.nim:139-181`).
- Anchor inference: third-sample nonlinearity warning only (`cdp_session.nim:290-305`); midpoint check skipped when midpoint equals endpoint (`:293`); requires both width and height deltas (`:36-37`, `anchor_infer.nim:30-31`).

**EX-03 [P1] Validator drift vs contracts/schema**
- `ir_validator.nim:114-116` accepted NodeKind list only 11 kinds, omits `switch/progress/icon/document` (`contracts/nodes.nim:12-26`); `needsPositive` list omits them (`:135-136`); a11y role list only 7 (`:172-174`) vs 14 `A11yRole` values (`contracts/os_types.nim`, tested `tests/test_contracts.nim:190-192`); extraction role list only 7 (`cdp_scripts_p12.nim:44-49`).
- `widgetHint` enum fields (`widgetKind/action/variant/crossAlign/mainAlign`) only type-checked as string, not validated against allowed enums (`ir_validator_strict_nodes.nim:254-281`); unknown values silently ignored by `ir_hydrate.nim:73-156`.
- `scene2d`/`scene3d` payloads largely unvalidated (unknown keys not rejected; `ir_validator_widgets.nim:6-66`, raw JSON from `cdp_scripts_scene.nim:13-27`); theme token typo/extra keys unchecked (`ir_validator_widgets.nim:102-126`).
- Strict validator allowlists missing ADR-015/012 fields: `StyleKeys` omits `letterSpacing`/`monospace` (`ir_validator_strict.nim:35-40`); `NodeKeys` omits `readOnly`, `icon`, `a11yHint`, `a11yValue` (`:17-27`); `VectorOpKeys`/`TransformKeys` omit `opKind`, `rotationRad`, `originX/Y` (`:81-82`); `WidgetHintKeys`/`DocBlockHintKeys` lists.

**EX-04 [P1] Schema drift (`spec/ir_schema_v2.json`, `spec/draw_cmd_schema_v2.json`)**
- `InteractiveNode.kind` enum (`spec/ir_schema_v2.json:562`) only 11 kinds; missing `switch`, `progress`, `icon`, `document`; `InteractiveNode` (`:537-630`, `additionalProperties:false`) lacks `icon`, `a11yHint`, `a11yValue`; `VisualStyle` (`:229-266`) lacks ADR-015 `shadows`, `outlineColor/outlineWidth/outlineOffset`, and contract `monospace`; `Transform2D` (`:268-277`) lacks `rotationRad/originX/originY`; `VectorPathOp` lacks `opKind`; `scene2d`/`scene3d` untyped objects (`:618-619`).
- `spec/draw_cmd_schema_v2.json`: `cmdText` (`:127-139`) lacks `letterSpacing`, `fontRole`; `cmdClipPush` (`:144-148`) lacks `clipRadii/hasClipRadii`; `cmdImage` (`:190-198`) lacks `srcRect/hasSrcRect`; `cmdPath` (`:203-215`) lacks `strokeCap/strokeJoin/dashArray/fillRule`; `cmdRect` (`:110-122`) lacks `hasRadii/hasEdgeBorders`; title/description still "Phase 7".
- No code validates IR or DrawCmds against the JSON schemas; validators use hardcoded allowlists; drift is silent.

**EX-05 [P1] CLI inconsistencies**
- `cmdBuild` uses CWD-relative paths (`build/main.ssir.json`, `ui/main.html`, `src/app/main.nim`) and never calls `resolveRepoHome()` unlike `cmdCheck` (`shapeshifter_cli.nim:233-260` vs `:216-225`).
- `shapeshifter check -nim` skips `test_wasm_api`, template checks, `check_apps_compile` (`:220-225` vs `shapeshifter.nimble:119-126`).
- Negative/zero `--timeout`/`--port` not rejected; viewport dims validated (`extractor_main.nim:34-37`, `shapeshifter_cli.nim:119-130,147-149`); `--theme-out` only `=`/`:` forms and untested; version duplicated (`shapeshifter_cli.nim:10` vs `shapeshifter.nimble:2`); embedded catalog requires repo layout; `shapeshifter init` documented (`docs/02_ARCHITECTURE.md:74`) but absent (`shapeshifter_cli.nim:299-303`).
- Two divergent extractor argument parsers: `tools/extractor/extractor_main.nim:71-108` (accepts only `-o:<file>`/`--long=<val>`; `--w1 5` triggers `parseInt("")` outside try/except; `--browser <path>` unsupported) vs CLI parser (`shapeshifter_cli.nim:90-149`); standalone `runExtract` silently ignores `themeOut` when no theme tokens (`extractor_main.nim:65-69`); CLI success line prints option dims not defaults (`shapeshifter_cli.nim:145`).

**EX-06 [P1] Browser/CDP/WebSocket robustness**
- `browser_detect.nim:218-229` launches only `--headless=new` (no old-headless fallback); `startProcess(..., {poUsePath})` without `poParentStreams` leaves stdout/stderr pipes undrained (`:236`, potential Chrome hang); process-group kill only when `getpgid(pid)==pid` (`:168-180`, child renderers may survive); profile-dir removal retries ~2 s then silently gives up (`:184-192`); `waitForActivePort` accepts any parseable port without range check (`:93-116`).
- `cdp_session.nim:20-30` `waitForPageWsUrl` busy-polls with no sleep; `sendCdp` discards CDP events and loops up to 10k frames with per-frame timeouts (`:36-58`).
- `ws_client.nim` caps: 64 MiB payload/assembly, 16 KB header, 100k frames (`:7-9,236-240`); loopback-only by design (`:24-41`).

---

### 3.4 WASM Engine, ABI & Toolchain

**WM-01 [P1] WASM engine surface lags native core**
- Evidence: `tools/wasm/shapeshifter_wasm.nim:59-62` imports only contracts + `core/[draw_builder, frame_step, interaction, ir_loader]` + `wasm_serialize`; no `src/widgets/` (no reconciler/flex/ir_hydrate/catalog), no `core/a11y_tree`, no `core/i18n` locale loading, no animator/overlay stepping; `ss_frame` uses backward-compatible `buildFrameDrawCmds` overload which creates fresh `AnimatorState`/overlays (`draw_builder.nim:373-381`); no scene2d/scene3d rendering ABI; `ss_event_at` returns only `[kind,rowIndex]` (`shapeshifter_wasm.nim:288-296`), losing gesture/pointer fields; built-in measurer ignores weight/mono (`:175-179`); empty clipboard (`:180-182`).
- Fix: decide scope (documented subset vs parity): add widgets/i18n/animator/overlay stepping/event payload exports or explicitly document ABI v2 subset; update host/tests.

**WM-02 [P1] ABI doc/implementation inconsistencies**
- Header says `ss_load_ir` returns `-1 null/empty | -2 parse error` (`shapeshifter_wasm.nim:9`) but impl returns `-3` bad arg and `-2` parse error (`:86-87,100-101`).
- Header says `backdropBlurRadius` dropped (`:35-38`), but `wasm_serialize.nim:80-85` serializes it to slot 18 and `host.js:47` reads `f[18]` while `host.js:6` says blur skipped.
- `tests/test_wasm_api.nim:20` comment says "28-float layout" but stride 36 (`shapeshifter_wasm.nim:40-41,66`).
- `keyActionFromCode` hardcodes integer code chain (`wasm_serialize.nim:110-128`) instead of contract ordinals; test checks only code 1 (`tests/test_wasm_api.nim:193`); JS/native tests hardcode `DrawCmdKind` ordinals 5/6/7 (`tools/wasm/test_wasm.js:109-110`, `tests/test_wasm_api.nim:36-44,101-106`, `host.js:36-47`).
- Hash pins duplicated with no generator (`tests/test_wasm_api.nim:128,177`, `tools/wasm/test_wasm.js:28`, `shapeshifter.nimble:69`).
- Export list manually maintained in `shapeshifter.nimble:63` vs `{.exportc.}` procs (`shapeshifter_wasm.nim:82-306`) — no drift check.

**WM-03 [P1] WASM toolchain builder bugs**
- `wasm_build.nim:170-176` calls `assembleDebianSysroot(clangVersionStamp(clang))` with default `"clang"` before reading `SS_WASM_CLANG` → env override ignored for sysroot stamp.
- `findResourceDir` shells out unquoted (`execCmdEx(clang & " -print-resource-dir")`, `:122`).
- Output/nimcache paths relative to CWD despite `findRepoRoot` (`:191-218`); PATH separator hardcoded `:` (`:115,179`); hardcoded Debian/Ubuntu paths (`:49-51,67-68`).
- `tools/wasm/nim_wasm.cfg` claims to be substituted by builder (`:1-5`) but is never read; audit only asserts 3 tokens (`drift_checks.nim:330-338`).
- No timeouts around `execCmdEx`/`execProcess`/`startProcess().waitForExit()` (`:59,122,221`).

**WM-04 [P1] Gate/CI WASM coverage gaps**
- Local gate only runs native `tests/test_wasm_api.nim`; wasm32 build + Node determinism + host tests only in CI `wasm` job (`ci.yml:85-91`).
- Host tests limited to mock-canvas translator + minimal engine readers; no layer ops, radial gradient, gesture event fields, error/cap truncation (`tools/wasm/host/test_host.js:62-230`).
- `nimble wasm_test` recompiles `test_wasm_api.nim` again (already compiled in gate).
- Gate has no check that export list matches `{.exportc.}` procs.

---

### 3.5 Tests & Audit Tooling

**TA-01 [P0] Gate secretly requires Chrome**
- Evidence: `tests/test_ir_and_anchor.nim:57-58` `testBrowserDetectGuards` calls `detectBrowser()` and asserts `fileExists(found)`, executed inside `nimble test` via `test_all.nim`; contradicts `tests/test_all.nim:2` "no Chrome/GPU required" and `shapeshifter.nimble:46`.
- Fix: move positive browser detection to `tests/test_extractor_cdp.nim`/live suite; keep only negative/env-override guard in unit test; optional audit/test check that gate closure has no browser-positive assertions.

**TA-02 [P1] Test registration footguns and orphan tests**
- Adding a unit suite requires two manual edits in `tests/test_all.nim:4-13` + `:16-52`; adding a conformance suite requires JSON + import/helper + `inc suiteCount; runXSuite()` (`tests/test_conformance.nim:362-383`); drift guard only counts `Suite()` calls vs JSON file count (`drift_checks.nim:339-358`), not `inc suiteCount` consistency.
- No guard that every `tests/test_*.nim` is registered or allowlisted as standalone. Orphans: `tests/test_vulkan_smoke.nim` (nowhere); manual-only: `test_gpu_smoke`, `test_native_gl_smoke`, `test_serve`, `test_wasm_api`.
- `docs/11_TESTING_AND_CONFORMANCE.md:39-58` suite table hand-maintained.

**TA-03 [P1] Test CWD/fixture assumptions and size ceilings**
- Tests assume repo root CWD (`tests/test_app_and_cli.nim:11-13`, `tests/test_ir_and_anchor.nim:14,76`, many others read `fixtures/`, `locales/`, `spec/` relatively).
- `tests/test_widgets.nim` 447 lines near 450 hard cap; `test_extractor_cdp.nim` 440, `test_document_view.nim` 405, `test_audit_fixes.nim` 390, `test_conformance.nim` 386, `test_textarea_decorations.nim` 375 — little headroom before audit failure; split before adding.
- `tests/test_ir_validator_strict.nim:13-20` intentionally pins `tests/fixtures/wasm_coverage.ssir.json` as having 2 known validation errors (undocumented in docs/spec).

**TA-04 [P1] Live extractor test gaps**
- `tests/test_extractor_cdp.nim:421-436` never extracts `ui/studio_3d_table_p13.html` although `nimble extract` and fixture manifest include it.
- `--theme-out` CLI flag untested; live tests only cover one filter state; live fixture equality is sensitive to Chrome version.

**TA-05 [P1] Fixture drift guard vacuous on clean checkout**
- `drift_checks.nim:276-282` compares `build/*.ssir.json` to committed fixtures only when `build/` files already exist; CI gate has no `build/`, and later `check_apps_compile` copies committed fixtures into `build/` to itself. Fresh extraction vs fixtures only runs in manual/weekly `live` job (`ci.yml:137-138`).
- `tests/fixtures/MANIFEST.txt` covers only 7 showcase screens; committed fixtures `rich_visuals_v2`, `phase8_motion_overlays`, `scenes_2d_3d`, `table_and_forms`, `sprite_inlining`, `wasm_coverage`, and 6 fixture HTML files have no hash guard. Screen lists duplicated in `drift_checks.nim:271-278`.

**TA-06 [P1] Audit loopholes**
- `cfg_checks.nim:96-99` RequiredCfgTokens uses raw substring match → commenting out a strictness token with `#` still passes; fixtures only test deletion/addition (`tests/audit_fixtures.nim:196-212`).
- `audit.nim:211-224` include-expanded LOC over 450 only adds a `note`, not an error: `multiline_text.nim` 468, `font_stb.nim` 911, `svg_path.nim` 551, `render_gl.nim` 454.
- `audit.nim:204` audits only `src/`, `tools/`, `tests/` `.nim` files; `scripts/showcase.nim` and `templates/*.nim` bypass layer/LOC/pragma rules; templates only `nim check`.
- `.codegraph/` gitignored (`.gitignore:29`) not skipped in `audit.nim:186`/`cfg_checks.nim:102`; a local CodeGraph index with `.js/.ts` would fail audit.
- `.sh` is in `ForbiddenRepoExts` (`audit.nim:18`) so scanning `.sh` for `--hints:off` (`audit.nim:196`, `cfg_checks.nim:105`) is unreachable dead code.
- Unresolved `include` targets silently skipped in `checkModuleTarget`; layer rules prefix-based (`CliAllowed` allows all `src/core/ir_loader*`).
- `CoreEnumVariants` hardcodes 289 literal names (`drift_checks.nim:7-127`) duplicating derived `enum_variants.collectEnumVariants`; still includes retired multi-target variants (`tlRust`, `tlPy`, `tlGo`, `tlOdin`, `tlZig`, `tlC` at `:19-20`); `tests/audit_fixtures.nim:69-92` also embeds manual widget-kind list.
- Drift guards one-way: `wk*` tokens must appear in docs/13, quickref, widgets_catalog, but nothing rejects retired tokens in docs/catalog or validates catalog constructor names/signatures; README conformance fraction parser only inspects lines containing "conformance"/"suite" (`:225-231`); ADR guard only substring range (`:283-299`); AGENTS only core file count (`:300-317`); suite counts only docs/03 + CONTRIBUTING (`:318-329`).

**TA-07 [P2] Test runner isolation/timeouts**
- `test_all.nim` and `test_conformance.nim` run sequentially single-process; `doAssert` under `--panics:on` aborts without unwinding, so per-suite cleanup/defer may not run; no per-suite timeout.
- `tests/test_serve.nim:9-25` sockets lack timeout; `serverProc.waitForExit()` no timeout (`:69`); POSIX symlink dependency (`:59`).
- `test_install` hardcodes `/tmp/opencode/nimble-test` + `rm -rf` with no guard/cleanup (`shapeshifter.nimble:101-108`).

**TA-08 [P2] Thin direct behavioral coverage**
- Core: 34/46 modules directly imported by gate tests; never directly imported by gate tests: `breakpoint_solver`, `easing`, `grid_solver`, `icon_draw`, `icon_vec_a`, `icon_vec_b`, `ir_loader_scene`, `ir_loader_v2`, `ir_loader_widgets`, `mesh_builders`, `text_area_scrollbars_inc`, `text_wrap` (most reached transitively).
- Widgets: only 4/27 directly imported by gate tests (`catalog`, `theme`, `widget_types`, `widgets`); 23 only via barrels; `applyThemeExt` has no test hit; no targeted tests for `catalog_*`, `event_router`, `flex_layout`, `reconciler_mount`, `reconciler_state`, `semantics_widgets`, `ir_hydrate` direct API.
- Backends: `platform_sdl`, `sdl_abi` not in gate closure; `render_gl_3d`/`render_vulkan` compiled via `render_backend` but runtime only smoke/manual; `platform_win32_popup`/`platform_cocoa_popup` not even cross-checked.

---

### 3.6 Docs, Spec, Roadmap Consistency

**DOC-01 [P1] Stale unit-suite counts**: `README.md:90` "16 unit suites"; `docs/09_WEBVIEW_PARITY_VISION.md:48` "16/16"; `AGENTS.md:91` "18 suites"; actual 37 (`tests/test_all.nim:4-52`). No drift guard.

**DOC-02 [P1] Stale baseline/status/governance numbers**: `README.md:61` claims re-verified 2026-12-11 (Phases 15.1 + 16); `PROGRESS.md:4-6,42-46` v0.5.1 2026-12-14; `PROGRESS.md:31` records local build `0.4.0`; `AGENTS.md:60` claims "ADR-001..018" (no ADR-018 exists); `README.md:220` says `ADR-001..ADR-011`; `AGENTS.md:76,81,83,85,91` stale module counts (extractor 15→17, contracts 14→15, widgets 10→27, backends ~30→64, tests 18→37); `AGENTS.md:87` HarfBuzz "library-only, not wired into demos" stale (it is wired via bootstrap); `CONTRIBUTING_LLM.md:78` CodeGraph counts historical.

**DOC-03 [P1] Nimble registry status contradiction**: `README.md:126-129` says "not yet submitted" while commit `f8fac2d` recorded submission PR #3653 awaiting maintainer merge. Update wording (or clarify withdrawn).

**DOC-04 [P1] Duplicate ADR numbering + broken range guard**: two `adr/ADR-013-*.md` files; actual files ADR-001..017 (18 files). `drift_checks.nim:283-299` only checks substring; README backtick-formatted range bypasses check. Renumber duplicate ADR-013→ADR-018 (or record exception in a superseding note) and update all references; make drift check validate contiguous numbering.

**DOC-05 [P1] Undocumented Phases 13–20**: README references Phases 18.1/18.2/18.3/18.4/19.1/20.1/20.3/20.4 and docs/09:17 mentions Phase 18.3, but `docs/08` stops at 6, `docs/09` title says Phases 7–12 (only line 48 says Phases 7–20), ADR-012 stops at 12. Either add a concise phase ledger doc or renumber/reference features by name.

**DOC-06 [P1] `docs/09:21` says Vulkan "probe-only (`render_vulkan.nim`)"**, contradicted by `docs/06:199-207`, `README.md:26,99`, `PROGRESS.md:24-29`, commit `01acec0`.

**DOC-07 [P1] `docs/13` internal contradictions**:
- baseline deferred `:282` vs landed `:430`;
- BoxFit applied `:416,422` vs wiring pending `:431` (code confirms pending);
- icons deferred `:410` vs ADR-013 icons landed `:436-449`;
- multi-language targets `:22,368-372` contradict ADR-007 Nim-only;
- backend diagram/history `:20,61` presents SDL2-only/future backends;
- residual list `:464-470` lists landed items (HarfBuzz, LCD subpixel, emoji/variable fonts, native popups, Wayland frame/IME, Vulkan) as deferred;
- kinds list `:220` omits `wkIcon`/`wkIconButton`;
- section numbering jumps §10 (`:387`) to §12 (`:510`), no §11;
- header spec v2.0.0 vs package v0.5.1; `:472-506` text-phase claims conflicting with older residual list; docs/13:468 lists baseline/key-repeat/etc stale status.

**DOC-08 [P1] Stale paths/facts in docs**:
- `src/src/vendor/stb_truetype.h`, `src/src/vendor/stb_truetype.LICENSE`, `assets/fonts/` in `docs/06:112-113`, `docs/09:17`, `docs/08:24,53`, `docs/01:16`, `prompts/04:13`, `prompts/05:19` — actual `src/vendor/...`, `src/vendor/fonts/`.
- `docs/06:117-123` describes 1024×1024 atlas with clear-on-full; actual 2048×2048 banded eviction (`font_stb.nim:11-13,237-252`, docs/10:71 says 2048).
- `docs/06:143` typo/stale pfd text; docs/06:115 says Inter-Bold optional.
- `docs/10:26` says 14/14 suites and lists 14 (actual 18); `docs/10:51-67` module counts contracts 14/core 29/widgets 7 (actual 15/46/27); `:75-79` future port target checklist despite Nim-only header; `:71` claims full X+Y autohinting while default hint target is light (`font_ft_hinter.nim:167-171`).
- `docs/00:19` Nim 2.0.0+ (actual 2.4.0/2.4.2); `docs/00:21-26` lists SDL2 dev lib mandatory; `docs/12:87,92` describes SDL2 shipping in MVP and multi-target port unchanged (contradicts ADR-007); `docs/02:56` only 4 DrawCmd kinds (actual 10), `:28,80` SDL2 active platform/loop, `:66` TargetLang all targets, `:74` documents absent `shapeshifter init`; `docs/03:48-59` outdated audit rules (8 rules, ≤250 LOC), `:91-96` lists `nimble extract`/`release` as mandatory gate (gate does not run them); `docs/08:25-26` references deleted `PROGRESS.md.template`/nonexistent `shapeshifter.nimble.template`, `:13,50` lists `nimble check` (deliberately absent `shapeshifter.nimble:128-129`) and 5/5 suites, `:60` says non-Nim stubs print roadmap guidance (CLI exits 2 citing ADR-007); `docs/08` "7 pure contract modules" (actual 15).

**DOC-09 [P1] Stale prompts/templates**:
- `prompts/07_prompt_port_new_language_target.md` contradicts ADR-007 and audit (tells agents to build `targets/<lang>/`, exempts `targets/py/` from Python ban, references ADR-003, 5 conformance suites); `prompts/PROMPT_PLAYBOOK.md:32` lists it as future.
- Stale "5/5 suites"/"all 5 JSON files"/font paths in `prompts/03:6,31`, `prompts/05:26`, `PROMPT_PLAYBOOK:28,32`; `prompts/06:6,18` ignores `ar-SA` locale; `templates/locales_en_US.json`/`pt_BR.json` missing `lang.ar`; `templates/ui_starter_main.html` diverged from `ui/main.html`; `templates/contracts_reference.nim:3-11` claims v1 7 modules.

**DOC-10 [P1] Hardware verification claims mismatch**: `docs/HARDWARE_VERIFICATION.md:37-48` still unchecked for external Wayland clipboard, >200 KB paste, cursor shape hover; `README.md:200`/docs/13:405 say live-verified on this compositor; Win32/Cocoa acceptance recorded unverified 2026-12-12 per ADR-007 D2.

**DOC-11 [P1] WASM docs drift**: `README.md:188-190` says "v1 limits" while ABI v2; `adr/ADR-010-wasm-target.md:44-66` Decision describes v1 ABI without v2 update; `docs/09:46` says Phases B–D while commit `853ad80` says Phases B–E; PROGRESS:11 says ABI v2.

**DOC-12 [P1] Binary size claims drift**: README:14 says 1.1–1.4 MB while table lists 1.02 MiB app / 0.75 MiB CLI, PROGRESS tiny measurements 1.7 MB / 1.2 MB; `nim.cfg:130` `--define:strip` does not strip (`nim --fullhelp` has no `--strip`; `-d:strip` only defines a symbol); `task release` (`shapeshifter.nimble:141`) never passes `--passL:-s`; only `release_tiny` (`:148`) and `scripts/showcase.nim:45` do. `-flto=auto`/`--gc-sections` GCC/GNU-ld assumptions (`nim.cfg:122-139` only macOS branched); `requires "nim >= 2.4.0"` vs verified/pinned 2.4.2.

**DOC-13 [P1] Spec gaps**:
- `spec/css_supported_subset.md` stops at Phase 10, title "MVP v1.0.0", says native select/date/table/data-bind deferred (`:155-175`) though implemented; omits scenes, widgetHint/document, theme light extraction, tables/forms, overlays etc.
- `spec/widgets_catalog.json` + `docs/WIDGET_QUICKREF.md` constructor/signature mismatches (CL-06); `shapeshifter widgets --json` prints them.
- `spec/ir_schema_v2.json` and `spec/draw_cmd_schema_v2.json` missing ADR-015/012 fields (EX-04); no schema-vs-contract parity test; `spec/conformance` has no vectors for ADR-015/016/017, icons, documentView, widgetHint hydration, WASM ABI, parity phases 1–12 beyond spot suites (layout/reconciler/forms/events/wrap), blend/mipmaps/shadows/PBR, etc.
- ADR-015/016/017/009 cite retired `AUDIT.md` sections (historical; note new AUDIT.md).

---

### 3.7 Build, CI, Scripts, Repo Hygiene

**CI-01 [P0] Windows/macOS CI structurally broken, hidden by `continue-on-error`**
- `.github/workflows/ci.yml:18-30` marks Win/macOS experimental non-blocking; workload uses POSIX shell in Nimble tasks: `cp tests/fixtures/*.ssir.json build/` (`shapeshifter.nimble:78,139,146`), `mkdir`, `test -f`, `sha256sum -c`, `cd /tmp/... &&`, env-prefix `NIMBLE_DIR=...` (`:101-108`). Windows `cmd.exe` has no `cp`/`test`; tasks fail permanently; flipping experimental false impossible without portable rewrite.

**CI-02 [P0] `test_install` uses hardcoded `/tmp/opencode` + unguarded `rm -rf`**
- `shapeshifter.nimble:101-108`; outside repo, no cleanup on success/failure, not portable, destructive risk if path reused. Rewrite with `getTempDir()` + unique dir + cleanup `defer`/trap; or pure-Nim helper script (lives under `tools/`, audited) invoked by nimble; never invoke unguarded `rm -rf` on fixed path.

**CI-03 [P0] Release stripping/flags/version**
- See DOC-12 for details: `nim.cfg:130` `--define:strip` no-op; add `--passL:-s` (or platform equivalent) to release/release_tiny/script or correct docs/task descriptions; gate LTO/GC flags by compiler/OS; pin Nim `>= 2.4.2` (and CI single source); `release` task description says extract/fallback but body never calls `extract`, only checks `build/main.ssir.json` exists (`:136-141`).

**CI-04 [P1] CI/build speed waste**
- Nim toolchain choosenim install copy-pasted 4× (`ci.yml:33-40,70-77,99-106,120-127`), no cache for choosenim/nimble/nimcache; curl script without checksum.
- Duplicate Ubuntu `check_apps_compile` after `gate` already runs it (`ci.yml:47-57`, `shapeshifter.nimble:126`); `check_apps_compile` does 8 full `nim c -o:` builds though advertised compile-only (`:74-80`); switching to `nim check` or shared nimcache saves the dominant cost.
- Gate invokes ~13–14 separate Nim compilations (audit, test_all, conformance, test_wasm_api, 2 template checks, 8 apps); `test_wasm_api` compiled again in `wasm_test`; `test_package_umbrella` already covered in `test_all` yet `test_package` duplicates compile path.
- WASM job apt-installs clang/lld/wasi-libc before running `wasm_host_test`/`test_serve` which don't need them (`ci.yml:81-82,88-91`); separate spike/engine nimcaches (`shapeshifter.nimble:59,63`).
- `release` and `release_tiny` each run full gate (`:140,147`); `dev` runs extract then gate.

**CI-05 [P1] Gate/CI coverage gaps**
- CI has jobs beyond local gate (wasm/cross_check/live) so local green ≠ CI green; AGENTS.md:15/CONTRIBUTING_LLM.md:51-62 describe gate as audit/test/conformance only (stale).
- `test_install` never CI; `test_vulkan_smoke` never anywhere; `scripts/showcase.nim` never compiled/audited; templates only 2 `nim check`; template locales/HTML unvalidated; fresh extraction vs fixtures only live job; test registration unguarded; `test_serve` only in CI wasm job.
- No release binary size assertion despite budget claims (`docs/03:97`).

**CI-06 [P1] `scripts/showcase.nim` stale/portable issues**
- `needsBuild` (`scripts/showcase.nim:32-35`) checks only `audit_showcase_main.nim` and `showcase_3d_ext.nim`; changes in core/widgets/backends do not trigger rebuild → stale binary.
- `--tiny` (`:43-47`) sets `shapeshifterMinimalFonts`/`shapeshifterNoVulkan` but not `shapeshifterTiny`, unlike `shapeshifter.nimble:148` and `render_backend.nim:5-7` (so 3D remains enabled).
- Unconditional GNU ld flags (`--passL:-Wl,--gc-sections --passL:-Wl,-s`, `:44-46`) fail macOS; `#!/usr/bin/env -S` portability; `execCmd` compile/launch no timeout; not in audit.

**CI-07 [P1] Repo/governance hygiene**
- Duplicate ADR-013 files; `.gitignore` missing compiled `/tools/golden_update` and `/scripts/showcase`; audit skip `.codegraph`; font bloat ~2.3 MB (embedded Inter OTF/TTF weights — acceptable, note optional subsetting); fixtures ~660 KB; no committed binaries (good).

**CI-08 [P1] Missing timeouts/unsafe shell construction**
- `tests/test_serve.nim:9-25,69`; `tools/wasm/wasm_build.nim:59,122,221`; `scripts/showcase.nim:44,47,54`; `tests/test_serve.nim` doAssert abort can leak server proc/temp dir; `wasm_build.nim:122` unquoted shell command.
- `tools/wasm/serve.nim` request read deadlines exist (`:81-92`) but `sendAll` has no write timeout (`:46-52`).

**CI-09 [P2] CI workflow quality**
- Job-level timeouts only (25/30/15/30), no step-level; unpinned `ubuntu-latest`/apt; ambient `node` without setup-node; `live` relies on runner Chrome presence; scheduled run executes all jobs including full gate/wasm/cross_check not just live.
- CUDA/one-time `rm -rf` only in `test_install`.

**CI-10 [P2] Done/dead items already noted elsewhere**
- `templates/` stale vs real (DOC-09), `prompts/07` obsolete, `docs/08` references deleted templates, duplicate `CoreEnumVariants` (TA-06), dead `.sh` scan contradiction.

---

## 4. Execution Playbook

Work strictly in order within each wave unless noted. After every step run `nimble gate`; update `PROGRESS.md` and commit atomically. Line numbers below refer to baseline `346f9ee`; re-verify before editing.

### Wave 0 — Stop correctness/gate failures (P0)

#### STEP-01 — Remove Chrome dependency from `nimble gate` (TA-01)
- **Files**: `tests/test_ir_and_anchor.nim`, `tests/test_extractor_cdp.nim`, optionally `tools/audit/drift_checks.nim`.
- **Steps**:
  1. In `tests/test_ir_and_anchor.nim` `testBrowserDetectGuards`, remove the positive `let found = detectBrowser(); doAssert fileExists(found)` block (`:56-58`). Keep missing-path and invalid-env error assertions and URL encoding checks.
  2. Add positive browser detection test (explicit path, env override, missing error) into `tests/test_extractor_cdp.nim` under the live suite.
  3. Add a lightweight audit/drift guard (or test) asserting unit test closure does not fail without Chrome — simplest is a comment/check verified by running `nimble test` with `PATH` lacking browsers; or scan `tests/test_all` imports for `detectBrowser()` calls if feasible.
- **Tests/acceptance**: `nimble test` passes on a machine with no Chrome on PATH; `nimble test_live` still passes with Chrome; 0 warnings.
- **Verify**: `nim c -r tests/test_all.nim` and `nimble gate`.

#### STEP-02 — Fix extractor motion/overlay silent data loss (EX-01)
- **Files**: `tools/extractor/cdp_scripts.nim`, `tools/extractor/cdp_session.nim`, `tests/test_extractor_cdp.nim`, `tests/fixtures/` (new fixture HTML + optional ssir).
- **Steps**:
  1. In `ExtractMotionJs` (`cdp_scripts.nim:145-171`) use the same `SEL` selector list, same `ssIsInteractiveKind` hidden filter (`display:none` / zero client rects), and same z/domIdx sort order as `DiscoverR1Js` (`:176-214`). Alternatively, assign stable `data-ss-idx` during discovery and read motion metadata by that index.
  2. In `cdp_session.nim:242-250`, if `byIdx.len != nodes.len`, raise `ValueError`/emit explicit `EXTRACT WARNING` and never silently drop; better: key merge by node id or `domIdx` so a length mismatch cannot happen.
  3. Add fixture HTML containing a `display:none` interactive node plus an animated/overlay node; add live test extracting it and asserting transitions/animation/overlay survive on the visible nodes and hidden node is skipped with warning.
- **Tests/acceptance**: live test passes; extraction warnings visible; existing fixtures unchanged (manifest check in live job).
- **Verify**: `nimble build_cli`, extract fixture, `build/bin/shapeshifter validate ...`, `nimble test_live` (if Chrome available).

#### STEP-03 — Fix Windows popup compile/runtime + expand cross_check (BE-01)
- **Files**: `src/backends/platform_win32_popup.nim`, `src/backends/win32_abi.nim`, `src/backends/platform_win32.nim`, `shapeshifter.nimble`.
- **Steps**:
  1. Add/use `PfdTypeRgba` (define in `win32_abi.nim` or use existing correct constant) at `platform_win32_popup.nim:44`.
  2. Replace `winReleaseDC` with `winReleaseDc` (`:48,76`).
  3. Register popup window class with the same registered class name/WndProc as `platform_win32.nim:215,219` (or register its own class with a WndProc before `CreateWindowExW`).
  4. Replace ASCII-only `toWideStr` (`:16-19`) with UTF-8→UTF-16 conversion usable by window title/paths.
  5. Extend `nimble cross_check` (`shapeshifter.nimble:82-89`) to include `platform_win32_popup`, `platform_cocoa_popup`, `native_popup`, `platform_native`, `render_backend`, `render_gl_3d` (`nim check --os:windows --cpu:amd64` / `--os:macosx --cpu:arm64`).
- **Tests/acceptance**: `nimble cross_check` exits 0 including new modules; add unit assertions for popup math if applicable.
- **Verify**: `nimble cross_check` and `nimble audit`.

#### STEP-04 — Fix macOS SF Symbol Objective-C calls (BE-02)
- **Files**: `src/backends/icon_system.nim`, maybe `tests/test_widgets_parity_f.nim`/`test_native_os_p11.nim`.
- **Steps**:
  1. At `icon_system.nim:274-280` allocate `NSString` (`objcGetClass("NSString")`, `alloc`, `initWithUTF8String:`) instead of `NSImage` + `initWithCString:`.
  2. Use correct selector `imageWithSystemSymbolName:accessibilityDescription:` (or documented variant) and pass nil/description as required; release/autorelease created objects properly.
  3. Clean stale comments at `icon_system.nim:2` and no-op `:176`; ensure fallback to embedded vector icons when symbol unavailable.
- **Tests/acceptance**: cross-check compiles for macOS; document that runtime behavior still requires physical macOS verification in `docs/HARDWARE_VERIFICATION.md`; no Linux test regression.
- **Verify**: `nimble cross_check`, `nimble gate`.

#### STEP-05 — Fix GL 3D erased by overlay encode pass + sRGB consistency (BE-05, BE-06)
- **Files**: `src/backends/render_gl.nim`, `src/backends/render_gl_layer.nim`, `src/backends/render_gl_3d.nim`, `src/backends/render_backend.nim`, `src/app/hybrid_main.nim`, `src/app/studio_main.nim`, tests.
- **Steps**:
  1. Decide single render-order contract: 2D main pass → 2D overlay pass → 3D scenes, or 2D → 3D → overlay; document it. Ensure when `encodeFinal` is true, 3D is rendered into the same surface FBO before the final encode blit so the blit cannot overwrite 3D.
  2. Adjust `renderOverlayPass`/`drawEncodeBlit` so it does not recopy stale `surfaceFbo` over 3D; either render overlays into `surfaceFbo` before blit or render 3D after final 2D blit directly without a final full-surface overwrite.
  3. Make 3D clear/material/light colors linearized when `linearOn`/`GL_FRAMEBUFFER_SRGB` active; verify against 2D linear pipeline.
  4. Align `render_backend.renderFrame` and direct app loops (`hybrid_main`, `studio_main`, `audit_showcase_main`) to the same ordering.
- **Tests/acceptance**: add unit/headless test of ordering where feasible (mock GL call order) and document Wayland/X11 live verification; `nimble gate` green.
- **Verify**: `nimble gate`, plus `xvfb-run -a nim c -r tests/test_native_gl_smoke.nim` if environment supports GL; test Wayland encode path manually.

#### STEP-06 — Fix Vulkan critical resource lifecycle and frame sync (BE-03, BE-04)
- **Files**: `src/backends/vulkan_pipeline.nim`, `vulkan_abi_pipe.nim`, `vulkan_renderer.nim`, `vulkan_swapchain.nim`, `vulkan_device.nim`, `render_backend.nim`, `tests/test_vulkan_smoke.nim`, `shapeshifter.nimble`.
- **Steps**:
  1. Load `vkFreeDescriptorSets` in `VkPipeProcs` (`vulkan_abi_pipe.nim:245-275`) and free/reuse descriptor sets in `VulkanTexture.destroy` (`vulkan_pipeline.nim:138-142`) or reuse a persistent atlas descriptor set.
  2. Stop destroying/recreating the entire atlas texture per glyph: either update subregions via `vkCmdCopyBufferToImage` on a persistent image (atlas upload path already maps staging buffer; write partial regions), or ensure old descriptor sets are not referenced by in-flight batches; never destroy while in flight.
  3. Move VBO upload/staging after the frame fence wait, or double-buffer VBO per frame-in-flight (`MaxFramesInFlight = 2`, `vulkan_swapchain.nim:9`); wait fence before atlas mutation.
  4. Free one-time command buffers allocated in `createVulkanTexture` (`vulkan_pipeline.nim:175-179`), destroy replaced textures in `registerImages` (`vulkan_renderer.nim:205-214`), handle `VK_ERROR_OUT_OF_DATE_KHR` by recreating swapchain (`render_backend.nim`), rebuild renderPass on format change, remove/use `whiteTex`.
  5. Use `ss_vulkan` validation if available or add unit test on pipeline code paths; add `nimble test_vulkan` task and run in CI `live` (xvfb) so it is not orphaned.
- **Tests/acceptance**: `nimble gate`; `tests/test_vulkan_smoke.nim` compiles and passes under available Vulkan/GL fallback; document hardware verification requirements.
- **Verify**: `nimble test_vulkan` (new task), `nimble cross_check`.

#### STEP-07 — Fix audit loopholes (TA-06)
- **Files**: `tools/audit/cfg_checks.nim`, `tools/audit/audit.nim`, `tools/audit/drift_checks.nim`, `tools/audit/module_index.nim`, `tests/audit_fixtures.nim`, `tools/audit/layer_rules.nim`.
- **Steps**:
  1. `cfg_checks.nim`: strip comments before matching `RequiredCfgTokens` and add fixture test where a required token is commented out must fail; also validate `--threads:on`/opt-in warning lines if intended.
  2. `audit.nim`: make include-expanded LOC > 450 an error (or first split files, then flip to error); skip `.codegraph/`; include `scripts/*.nim` and `templates/*.nim` in audit (with appropriate layer rules — likely `lkNone` or dedicated rules); resolve unresolved `include` targets as errors in `checkModuleTarget`; remove dead `.sh` scan or remove `.sh` from forbidden? (Keep forbidden and delete unreachable scan branch).
  3. `drift_checks.nim`: derive enum docs token list from `enum_variants` only (retire hardcoded 289-name list or reduce to explicit allowlist with validation); add unit-suite count guard (derive count from `test_all.nim` imports/calls); add module count guards for contracts/core/widgets/backends/extractor or simplify docs to avoid brittle counts; add ADR numbering contiguous check; extend widget kind check two-way and verify every `widgets_catalog.json` constructor name exists in `src/widgets` exports (or match a generated manifest); tighten README fraction parser and suite count guard to docs/11 too.
  4. Add audit fixture tests for each new rule.
- **Tests/acceptance**: `nimble audit` passes on repo; fixture tests cover new failures.
- **Verify**: `nimble audit` and `nim c -r tests/test_all.nim` (and `nimble gate` after follow-up splits).

#### STEP-08 — Make `test_install` portable and non-destructive (CI-02, CI-08)
- **Files**: `shapeshifter.nimble`, optional new audited helper `tools/install_smoke.nim` (pure Nim, uses `getTempDir()` + unique dir + cleanup).
- **Steps**:
  1. Remove hardcoded `/tmp/opencode/nimble-test` and `rm -rf` from `shapeshifter.nimble:100-108`.
  2. Implement a pure-Nim (or audited Script) helper that creates a unique temp dir under `getTempDir()`, runs `nimble install -y` with `NIMBLE_DIR` set, verifies vendor files + MANIFEST sha256 + consumer compile/run, and cleans up in `defer:`; add timeouts to child process waits where available.
  3. Keep nimble task invoking that helper; add it to CI (new job or gate step).
  4. Avoid POSIX-only inline shell in tasks where possible (start with install task; broader CI-01 portability in STEP-28/31).
- **Tests/acceptance**: `nimble test_install` exits 0 and leaves no temp directories; works from repo root.
- **Verify**: `nimble test_install`.

---

### Wave 1 — Documentation truth, drift guards, spec/schema/catalog reconciliation

#### STEP-09 — Fix stale docs/claims (DOC-01..DOC-13)
- **Files**: `README.md`, `AGENTS.md`, `PROGRESS.md`, `docs/00..13`, `CONTRIBUTING_LLM.md`, `prompts/*`, `templates/*`, `adr/*` (only ADR-013 numbering decision), `docs/HARDWARE_VERIFICATION.md`.
- **Steps**:
  1. Update claims to actual baseline: 37 unit suites, 18 conformance suites, counts (contracts 15, core 46, widgets 27, backends 64, extractor 17, ADRs 001..017 with duplicate 013 to be renumbered)), version/date, Nimble submission status, Vulkan status, HarfBuzz wired, baseline alignment status (until WF-12 fixed, document as partial), icons landed, atlas 2048 banded, font paths `src/vendor/fonts`, test command `nimble gate`, retired AUDIT references note.
  2. Fix `docs/13` contradictions and renumber section §12→§11; remove/replace multi-target table; refresh residual list to only real deferrals; update parity matrix rows after each corresponding implementation step rather than claiming more than code does (in Wave 3 mark rows accurately).
  3. Fix docs paths (`src/src/vendor` → `src/vendor`; `assets/fonts` → `src/vendor/fonts`), Nim version minimum, SDL2/zero-SDL2 clarity, `docs/02` DrawCmd kinds + `shapeshifter init` removal/addition, `docs/08` removed template references + `nimble check` + 5/5 + target stubs, `docs/03` audit rules and gate description, `docs/10` suite/module counts + historical port checklist label, `docs/00`/`docs/12` outdated SDL2/multi-target guidance.
  4. Rewrite/retire `prompts/07` to redirect to ADR-007; fix stale counts/paths/prompt 06 locale instruction; refresh `templates/locales_*.json` (add `lang.ar`) and document/regenerate `templates/ui_starter_main.html`; update `templates/contracts_reference.nim` header.
  5. Add phase ledger documenting Phases 13–20 features (or replace phase numbers with feature names) referencing real code; note README binary size discrepancy and fix after measuring; update `docs/06` atlas/Vulkan/HarfBuzz claims; update `docs/09` Vulkan + suite count + WASM phases; ADR-010 v2 ABI update; WIDGET_QUICKREF after STEP-13.
  6. Update `AGENTS.md:15`/`CONTRIBUTING_LLM.md:51-62` checklists to match actual `nimble gate` (or update gate in Wave 5 and then docs).
- **Acceptance**: `nimble audit` drift checks pass; manual cross-check doc claims vs code; no stale links.
- **Verify**: `nimble audit`.

#### STEP-10 — Strengthen drift guards and fixture coverage (TA-05, TA-06, DOC-04)
- **Files**: `tools/audit/drift_checks.nim`, `tests/audit_fixtures.nim`, `tests/fixtures/MANIFEST.txt`, `.gitignore`, `adr/` (rename duplicate), `docs/` references.
- **Steps**:
  1. Renumber duplicate `adr/ADR-013-appearance-and-icons.md` or `ADR-013-monospace-slot-and-measurer-extension.md` to `ADR-018-...` (prefer keeping appearance ADR as 013 and renaming monospace one to 018, or reverse per references; update all docs/prompts/audit tokens). Update `AGENTS.md:60`, `README.md:220`, drift range check to contiguous numbering.
  2. Extend fixture MANIFEST/hash guard to all committed fixtures relevant in gate (or document why not); make clean-checkout verification meaningful without Chrome (hash committed fixtures; fresh extraction drift stays in live job).
  3. Add unit-suite count guard, ADR range regex supporting backtick formatting, module count guards or reduce hardcoded counts, conformance `suiteCount` consistency guard, test registration guard (all `tests/test_*.nim` either in `test_all.nim` or explicitly allowlisted standalone + document list).
  4. Fix `.gitignore` additions (`/tools/golden_update`, `/scripts/showcase`); skip `.codegraph/` in audit/cfg (if not done STEP-07).
- **Acceptance**: audit fixture tests cover new guards; `nimble gate` green.
- **Verify**: `nimble gate`.

#### STEP-11 — Reconcile schemas, validators, extractor fields (EX-02..EX-04, WF-11)
- **Files**: `spec/ir_schema_v2.json`, `spec/draw_cmd_schema_v2.json`, `docs/10`, `spec/css_supported_subset.md`, `tools/extractor/ir_validator*.nim`, `tools/extractor/cdp_scripts*.nim`, `tools/extractor/cdp_session.nim`, `src/core/ir_loader*.nim`, tests.
- **Steps**:
  1. Spec-first: update `spec/ir_schema_v2.json` to mirror `src/contracts/nodes.nim`, `style.nim`, `animation_types.nim`, `os_types.nim` (node kinds switch/progress/icon/document; icon/a11yHint/a11yValue/readOnly; shadows/outline*/monospace/letterSpacing; Transform2D rotation/origin; VectorPathOp opKind; a11yRole full enum; structured scene2d/scene3d fields or explicit additionalProperties policy). Update `draw_cmd_schema_v2.json` for ADR-015 fields and doc `docs/10` DrawCmd list; decide whether to bump schema title/version per ADR-015 note.
  2. Update strict validators allowlists to match schema/contracts; add enum validation for `widgetHint` fields; reject unknown scene/theme keys; align `ir_validator.nim` NodeKind list and a11y role lists with contracts (`os_types.nim`, `nodes.nim`). Update extraction (pseudo-states, role extraction, letter-spacing/monospace/outline/readOnly) where features are intended; otherwise document explicit non-support and warnings.
  3. Implement loader parsing for dropped fields (`letterSpacing`, `rotationRad/originX/Y`, `currentLineHighlight`, path op fields) or remove fields with docs update; add round-trip tests with multi-byte text.
  4. Add missing negative/positive validator tests; update/extend `tools/extractor` JS lossy warnings documentation; add schema-vs-contract key parity test (Nim pure JSON reading: compare JSON schema property keys to contract derivation lists or maintain explicit manifest test).
  5. Update `spec/css_supported_subset.md` through current features (scenes, widgetHint/document, theme light, tables/forms, overlays, sprite inlining, etc.).
- **Acceptance**: `nimble gate`; `nimble test_live` extracts fixtures and strict validator accepts generated IR; 0 schema drift tests failing.
- **Verify**: `nimble gate`, `nimble test_live`.

#### STEP-12 — Fix catalog constructors and quickref accuracy (CL-06)
- **Files**: `src/widgets/catalog*.nim`, `src/widgets/notifier.nim`, `spec/widgets_catalog.json`, `docs/WIDGET_QUICKREF.md`, `src/cli/shapeshifter_cli.nim`, `tools/audit/drift_checks.nim`, tests.
- **Steps**:
  1. Add missing ergonomic constructors (preferred, improves parity API): `constrainedBox`, `aspectRatio`, `fittedBox`, `fractionallySized`, `overflowBox`, `offstage`, `baselineBox`, `paddingBox` alias, `imageBox` alias or rename to `imageWidget` consistently, `snapshotHost` explicit `kind` naming, `tooltip` vs `toolTip` alias; ensure all validate IDs via `requireWidgetId` and pass parity props.
  2. Fix catalog/quickref signatures for `padding`, `richText` (remove nonexistent `wrapText` param), `textArea` (`showLineNumbers`), `snapshotHost`, constructor arg lists in JSON.
  3. Add drift check verifying every constructor advertised in `spec/widgets_catalog.json` exists as an exported proc in `src/widgets/` (or has explicit manual mapping), so `shapeshifter widgets --json` can't lie; add CLI test for widgets output.
  4. Add unit tests constructing each parity kind via its catalog constructor (replace raw `Widget(kind: ...)` in `tests/test_widgets_parity_a.nim:15-19` where applicable).
- **Acceptance**: `shapeshifter widgets --json` matches actual API; new drift check passes; tests.
- **Verify**: `nimble gate`.

---

### Wave 2 — Widget parity & core correctness closeout

#### STEP-13 — Wire BoxFit end-to-end (WF-01)
- **Files**: `src/contracts/nodes.nim` (add fit field if chosen), `spec/ir_schema_v2.json`, `src/core/ir_loader*.nim`, `src/widgets/reconciler.nim`, `src/core/draw_builder.nim`, `src/backends/vulkan_renderer.nim` (`srcRect` support; coordinate with STEP-20 Vulkan), docs/13, tests.
- **Steps**:
  1. Spec-first: add fit metadata to IR schema/validator/loader corresponding to `BoxFit` (`layout_ext_types.nim:5-13`), preserving backward compatibility default.
  2. Reconciler copies widget `fit` onto `InteractiveNode` for `wkImage`; `wkFittedBox` child fit handling; `draw_builder` computes `srcRect` and output rect for `bfFill/bfContain/bfCover/bfFitWidth/bfFitHeight/bfNoneFit/bfScaleDown` using image natural dimensions from `ScreenIR.images`/registered assets (handle missing dimensions fallback).
  3. Update `render_vulkan` to honor `srcRect` in textured quads (or hold until Vulkan step, but no regression).
  4. Add unit tests for rect/srcRect math for all 7 `BoxFit` modes including odd aspect ratios; golden pixel/conformance vector; update docs/13 row 2/8 and deferred note `:431`.
- **Acceptance**: rendered image fit is visually correct in GL/software; `nimble gate` green.
- **Verify**: `nimble gate`, `test_software_render` golden if updated via `nimble golden_update -- --confirm` per tool protocol.

#### STEP-14 — Accessibility roles, activation, focus groups, semantics (WF-02, WF-03, WF-09, WF-19)
- **Files**: `src/core/a11y_tree.nim`, `src/core/interaction.nim`, `src/core/frame_step.nim`, `src/widgets/reconciler*.nim`, `src/widgets/scope.nim`, `src/widgets/semantics_widgets.nim`, `src/widgets/catalog_chrome.nim`, `spec/ir_schema_v2.json`, tests/conformance.
- **Steps**:
  1. Extend `parseExplicitRole` to all `A11yRole` labels (`window`, `button`, `textbox`, `list`, `listitem`, `dialog`, `link`, `heading`, `slider`, `switch`, `progressbar`, `tab`, `image`); align schema role enum; ensure `wkImage` resolves `arImage`; emit tab role for tab buttons.
  2. Wire `handleA11yKeyActivation`/`focusNextA11yNode` into `stepCoreFrameWithOverlays` (or document single shared path), de-duplicate slider arrow-key path with `widgets_forms.nim:137-149`; add focus-group/skipFocus awareness to `stepFocusNavigation` and `focusNextA11yNode`; make focusScope create/propagate retained group entries.
  3. Fix `wkSemantics` field propagation in reconciler; make `excludeSemantics` layout-neutral with explicit flag; fix `buildA11yTree` `expanded` computation; merge semantics child values if claimed.
  4. Fix range slider a11y low thumb handling and tests with UTF-8 labels (`ação`, `日本語`).
  5. Add conformance/unit vectors for a11y roles/activation where spec covers.
- **Acceptance**: new tests; `nimble gate`; docs/13 Phase 1/11 rows accurate.
- **Verify**: `nimble gate`.

#### STEP-15 — Form/table/document outline + shadow emission; style dedup (WF-04, CL-02, CL-03)
- **Files**: `src/core/widgets_forms.nim`, `core/widgets_table.nim`, `core/draw_viewport.nim`, `core/document_view.nim`, `core/rich_text.nim`, `core/draw_primitives.nim`, `core/multiline_text.nim`, tests.
- **Steps**:
  1. Ensure every box-like emitter (forms: checkbox/radio/select/slider/rangeSlider/switch/progress/input/textarea; table, viewport, document, rich text spans) calls shared `emitStyleShadowAndOutline`/`emitBoxRect` with proper opacity/radii; remove duplicated style normalization in `rich_text.nim:262-307`.
  2. Replace `emitTaRect` with `emitFlatRect`; dedupe select popup click logic; add helpers for empty `IconSpec` and shared default style construction.
  3. Add golden/unit test for focus outline on slider/rangeSlider/checkbox/switch/select; check multi-shadow rendering path.
- **Acceptance**: `nimble gate`; visual golden updated only if intentional per protocol.

#### STEP-16 — Animation, ExpansionTile, Carousel/PageView behavior (WF-05, WF-06, WF-07)
- **Files**: `src/widgets/animation.nim`, `widget_types.nim`, `reconciler*.nim`, `flex_layout_ext.nim`, `catalog_surfaces.nim`, `scroll_widgets.nim`, `gesture_dispatch.nim`, `core/virtual_list.nim`, tests.
- **Steps**:
  1. `wkAnimatedBuilder`: add retained builder/controller state or explicit documented construction-only behavior; if implementing, step with explicit `dt` in widget animate path, preserve keyed child, test values over multiple frames.
  2. `wkExpansionTile`: use retained `expanded` for layout/body visibility, make header/chevron interactive (`nkButton` or hit-testable node) toggling retained state; test click across rebuilds.
  3. `wkCarousel`/`wkPageView`: set horizontal axis/page geometry; retained `pageIdx` read/write; emit page-view viewport payload for carousel; support swipe drag page change; sync `VirtualListState.pageIndex`; preserve `spBouncing` overscroll across rebuilds (fix clamp; unify bounce ±48/±64 constants).
  4. Update docs/13 rows 3/5/7/10 accurately.
- **Tests/acceptance**: tests in `test_widgets_parity_c/d` or new suite (split if nearing 450 lines); `nimble gate`.
- **Verify**: `nimble gate`.

#### STEP-17 — Overlay/navigator sync, tabs/nav, snapshots, gestures, scope (WF-08, WF-14..WF-17)
- **Files**: `src/core/overlay.nim`, `src/widgets/reconciler*.nim`, `navigator.nim`, `animation.nim`, `catalog_chrome.nim`, `catalog_surfaces.nim`, `notifier.nim`, `scope.nim`, `core/gesture_recognizers.nim`, `core/gesture_arena.nim`, `src/app/*`, tests.
- **Steps**:
  1. Overlay state ownership: don't re-open dismissed overlays on rebuild; handle close events to update app/retained state; set `routeResult` on `popRoute` (separate from AnimatedSwitcher); tests for Esc/outside click/rebuild.
  2. Tabs/nav: retained selection updates on click for tabBar/tabView/navigationBar/navigationRail/segmented; wire callbacks/events; handle/remove dead picker props (`dateY..minute`).
  3. Snapshot/notifier: add i18n key for loading label; connect notifier listener to dirty/rebuild path or explicitly document manual; tests.
  4. Gesture arena: implement multi-pointer ids/state, external member registration without reset loss; remove unused APIs if not supported; tests multi-touch pan/pinch/cancel.
  5. InheritedScope: apply `textScale` to font sizes/measurement and direction to RTL mirroring in layout/draw, or document/narrow; tests.
  6. Update docs/13 rows.
- **Acceptance**: `nimble gate`.

#### STEP-18 — DocumentView pipeline, metrics threading, remaining core fixes (WF-12, WF-13, WF-18, WF-20)
- **Files**: `src/core/frame_step.nim`, `src/widgets/document_widget.nim`, `reconciler_mount.nim`, `reconciler.nim`, `src/app/*state.nim`/`showcase_3d_ext.nim`, `core/rich_text.nim`, `core/a11y_tree.nim`, contracts/draw_cmd producers, tests.
- **Steps**:
  1. Integrate `collectDocumentHosts`/`updateDocumentWidget` into shared frame step/demo state loops so `documentView` renders in apps; use `docBlocksVersion`/`docStyleKey` instead of deep seq compare; reuse retained doc layout/intrinsic sizing (avoid double layout); test documentView end-to-end headless draw count.
  2. Thread `TextMetricsMeasurer` through `reconcileAndLayout`/`mountWidgetsInViewport` and default app paths with EM fallback; fix `wkBaseline` padding mismatch; update stale comments/docs.
  3. Fix rich-text RTL split `ldLtr` bug + test; fix range slider a11y if not done; decide/implement ADR-015 producers (layer push/pop/backdrop blur/dash/fill rule) or document contract-only status.
- **Acceptance**: `nimble gate`.

---

### Wave 3 — Performance hardening (after correctness changes stabilize)

#### STEP-19 — Index node lookups & remove O(n²) frame scans (PF-C1, PF-C6, PF-C8)
- **Files**: `src/core/interaction.nim`, `overlay.nim`, `animator.nim`, `draw_builder.nim`, `a11y_tree.nim`, `virtual_list.nim`, `flex_solver.nim`, `reconciler*.nim`, `widgets_table.nim`, `src/app/studio_state.nim`, `desk_state.nim`, tests/bench.
- **Steps**:
  1. Build per-frame `id -> index` table (or node index map passed through frame steps) and replace linear `findNodeIndex` hot paths: `resolveNodeMotion`, ancestor walks, `rootOverlayForNode`, `belongsToOverlay`, `isAncestorTreeVisible`, `isMotionClipVisible`, hit-testing, a11y build, virtual-list viewport scans. Keep deterministic semantics identical; add equivalence tests.
  2. Index animator tracks by id (`Table[string,int]`) instead of O(n²) rebuild; reuse buffers across frames.
  3. Migrate `studio_state`/`desk_state` off legacy `buildFrameDrawCmds` overload (`draw_builder.nim:373-381`) to persistent `AnimatorState`/overlay state or cache state in overload; add regression test for animation/overlay persistence.
  4. Add generation early-outs for reactive sync and theme reskin; precompute flex container child lists.
- **Acceptance**: existing tests/goldens unchanged; add micro-benchmark/timing assertions if practical; `nimble gate`.

#### STEP-20 — Text/Rich/Table/Document performance (PF-C2..PF-C5, PF-C7)
- **Files**: `src/core/text_wrap.nim`, `text_input.nim`, `multiline_text.nim`, `rich_text.nim`, `document_view.nim`, `widgets_table.nim`, `draw_viewport.nim`, `i18n.nim`, `draw_primitives.nim`, `draw_builder.nim`, `widgets_forms.nim`, tests.
- **Steps**:
  1. Incremental/text-wrap measurement and cached wrap keyed by text/width/font; avoid full-text hash before validity (use length/version/dirty flag); binary search in `opShrinkToFit` and `runeIndexAtX`/`caretAtLineX` using advances.
  2. Rich-text cache key avoid copying spans on every call (hash/version structure, stable key), avoid wholesale clear thrash; reduce allocations.
  3. Table: precompute sort keys/key functions once per sort, reuse column bounds, cache fitted cell text where invalidated; viewport reuse row fit results.
  4. Eliminate per-frame seq allocations in `emitStyleShadowAndOutline` (branch instead of `@[style.shadow]`), `scaleGradient`, path/world points, `clipIds`, rows; reuse scratch seqs in emit funcs; docs/forms arc point caching.
  5. Document layout reuse (from STEP-18) + table cell rich layout caching.
- **Acceptance**: golden hashes unchanged unless behavior intentionally fixed; tests; `nimble gate`.

#### STEP-21 — Backend rendering & platform performance (BE-17)
- **Files**: `src/backends/font_metrics_inc.nim`, `font_harfbuzz.nim`, `font_stb.nim`, `font_faces_inc.nim`, `render_gl*.nim`, `render_software*.nim`, `vulkan_*.nim`, `os_services.nim`, `platform_*.nim`, `visual_math.nim`, tests.
- **Steps**:
  1. Add HarfBuzz shape cache keyed by (text, font size/weight/italic/mono, face index, dpi) with bounded size, reuse `hb_buffer`, avoid `$rune` allocations; cache vertical metrics and face-for-codepoint lookup; cache `FT_Set_Pixel_Sizes`/variable-font state per face.
  2. GL: batch order-aware merging where safe, persistent/ring VBO instead of `glBufferData` per flush, cache clip uniform program lookups, stack/pool vertex buffers, cache `getEnv` flags, cache emoji textures with eviction.
  3. Software: avoid table swaps/atlas copies per `renderToRgba`, reuse decode cache for base64 assets, reuse rune buffers.
  4. Vulkan: reuse vertex buffers/batches, avoid deep copy `sc3d`, cache sorted static triangles if possible, avoid map/unmap per upload (persistent mapping), implement atlas partial uploads (ties to STEP-06).
  5. GL 3D: cache mesh VBO/EBO by mesh, avoid uploading twice per frame (shadow+main), reuse shadow/MSAA FBOs.
  6. Startup: lazy/optional system font loading, cache font files/engines, make OS appearance probe async/cached/parallel or avoid spawning 5–7 subprocesses sequentially (and fix Process handle leak from BE-15); cache parsed SVG icon ops.
  7. Platform: head-index instead of `keyQueue.delete(0)`, cache wall time once per frame or avoid (note core determinism rule does not apply to backends but reduce calls), precompute drag-region ancestors, cursor cache.
  8. Cache tessellated paths/stroke quads by command/asset where feasible.
- **Acceptance**: tests/goldens stable; `nimble gate`; live GPU smokes.

---

### Wave 4 — Backend/platform/WASM completeness & hardening

#### STEP-22 — Vulkan feature parity or explicit scoping (BE-07, BE-13, BE-14, WM-04)
- **Files**: `src/backends/vulkan_renderer.nim`, `vulkan_3d.nim`, `vulkan_pipeline.nim`, `vulkan_swapchain.nim`, `render_backend.nim`, `src/app/*main.nim`, `tests/test_vulkan_smoke.nim`, `shapeshifter.nimble`, `.github/workflows/ci.yml`, docs/06, docs/13, README, PROGRESS.
- **Steps**:
  1. Implement remaining draw features in Vulkan (real shadow blur/inset/spread, multi-stop gradient, per-edge borders, rounded clip/image radii/srcRect, blend modes, AA; 3D depth buffer/shadow map/PBR/MSAA/wireframe as feasible) or explicitly narrow support matrix in docs and remove overclaims.
  2. Route all demo apps through `render_backend` (or remove Vulkan claims from quickref); ensure `vault_main` badge matches active backend.
  3. Fix emoji fallback (BE-14).
  4. Add `nimble test_vulkan` task and include in CI `live` (xvfb) + hardware verification doc; keep GL fallback reliable.
- **Acceptance**: `nimble gate`, smoke passes where Vulkan available; docs accurate.

#### STEP-23 — Wayland/X11/OS services resource & protocol hardening (BE-08, BE-10..BE-12, BE-15)
- **Files**: `src/backends/wayland_text_input.nim`, `wayland_clipboard.nim`, `platform_wayland.nim`, `platform_x11.nim`, `platform_x11_multi.nim`, `x11_clipboard_dnd.nim`, `platform_cocoa.nim`, `platform_cocoa_popup.nim`, `platform_native.nim`, `os_services.nim`, `render_gl_images.nim`, `render_gl_layer.nim`, `render_gl.nim`, `a11y_linux.nim`, tests.
- **Steps**:
  1. Wayland text-input: implement `set_surrounding_text`, `set_text_change_cause`, `delete_surrounding_text`, content purpose/hint; or narrow docs. X11 IME: implement preedit/spot or set `canImeSync: false`.
  2. Wayland key repeat timer; clipboard non-blocking read/write (avoid re-entrant dispatch and event-thread blocking); X11 clipboard timeout/non-blocking; free X cursor on change; fix `runCmdCapture` Process close/drain and make appearance probe bounded/async; Wayland init failure cleanup + teardown order; close `Process` handles.
  3. Cocoa event loop right/middle up/drag, hidden-window close detection, pixel format attrs; Win32 WndProc/UTF-16/drop; guard Linux-only window ops by capability.
  4. Fix `render_gl_images` mipmap/srgb update; guard `dumpGlPpm` path/I/O and use `getTempDir()`; fix `platform_sdl` drop/hadInput or migrate remaining SDL apps to native.
  5. Fix `a11y_linux` (real AT-SPI tree or rename to announcement bridge + docs/09/06 correction); decide UIA/NSAccessibility with owner scope.
  6. Add tests (unit/headless where possible; document hardware checklist entries for physical sign-off).
- **Acceptance**: `nimble gate`, `nimble cross_check`, live smokes; update HARDWARE_VERIFICATION.

#### STEP-24 — WASM ABI/doc/toolchain/gate fixes (WM-01..WM-04)
- **Files**: `tools/wasm/shapeshifter_wasm.nim`, `wasm_serialize.nim`, `wasm_build.nim`, `nim_wasm.cfg`, `tools/wasm/host/*.js`, `tools/wasm/test_wasm.js`, `tests/test_wasm_api.nim`, `shapeshifter.nimble`, `adr/ADR-010`, README, docs/09/13, `.github/workflows/ci.yml`.
- **Steps**:
  1. Fix header return-code docs, backdrop blur contradiction (either serialize consistently or remove), stride comment, key mapping via contract ordinals, export-list drift check (compare `{.exportc.}` procs in `shapeshifter_wasm.nim` to `shapeshifter.nimble:63` export argument), hash pin generator/audit.
  2. Decide scope of widgets/i18n/animator/overlay/event fields in WASM; implement exports & host support or document ABI v2 subset clearly in README/ADR-010/PROGRESS (`v1`→`v2`).
  3. Fix `wasm_build.nim`: resolve clang env before sysroot assembly, quote shell commands or use process args, resolve output/nimcache relative to repo root, platform PATH separator, add subprocess timeouts, either consume `nim_wasm.cfg` or delete the unused mirror and audit rule.
  4. Add wasm build/hash/host checks to gate or document CI-only; extend host tests (layer ops, radial gradients, event fields, cap/error paths); avoid duplicate `test_wasm_api` compile if practical.
- **Acceptance**: `nimble wasm_spike`, `nimble wasm_test`, `nimble wasm_host_test`, `nimble gate`, `nimble test_serve` all green.

#### STEP-25 — Hardware verification & CI portability decisions (CI-01, CI-05, DOC-10)
- **Files**: `shapeshifter.nimble`, `.github/workflows/ci.yml`, `docs/HARDWARE_VERIFICATION.md`.
- **Steps**:
  1. Rewrite Nimble tasks to avoid POSIX-only inline shell where possible (use pure-Nim helper tools for copy/hash/temp-dir operations) so Windows/macOS gate can run; until then drop or clearly document non-Linux experimental status.
  2. Execute `docs/HARDWARE_VERIFICATION.md` checklists on physical Windows/macOS/Wayland hardware; record results; only then flip `experimental: false` per OS.
  3. Add `test_install`, `test_vulkan_smoke`, `scripts/showcase.nim` compile check to CI/gate as appropriate.
- **Acceptance**: CI matrix honest; docs reflect verification status.

---

### Wave 5 — Deduplication, file splits, CI/build efficiency, cleanup

#### STEP-26 — Core/backend deduplication & dead code removal (CL-01, CL-03, CL-04, BE-16, BE-15 dead items)
- **Steps**:
  1. Shared leaf sizing between `flex_leaf.nim` and `flex_layout_ext.nim` (CL-01); unify style helper use; replace `emitTaRect`; dedupe select popup click; add empty `IconSpec` helper.
  2. Backends: extract shared GLSL prelude for `gl_shaders.nim`/`gl_shaders2.nim`/3D (BE-16); consolidate CPU sRGB conversions; merge glyph raster/pack paths (`font_stb.nim`/`font_metrics_inc.nim`); unify URI parsers; consolidate FreeType bindings if feasible (at least share faces/buffers); dedupe shortcut/cursor/hover logic; centralize Wayland positioner opcodes; reuse image decode helpers; remove dup Vulkan loader; delete dead code listed in BE-15 (`visual_math.boxShadowCoverage`, `whiteTex`, `DetachedWin32Window`, unused SDL helpers, `platform_sdl` dead paths).
  3. Wire or remove dead fields from CL-04 respecting ADR-012 frozen identifiers (superseding ADR if renaming/removing).
- **Acceptance**: `nimble gate`; no behavior regressions (goldens unchanged unless justified).

#### STEP-27 — Split oversized files and make include-expanded LOC fatal (CL-05, TA-06)
- **Steps**:
  1. Split `reconciler.nim` (443), `widgets_forms.nim` (438), `document_view.nim` (434), `multiline_text.nim` (432 + include 36), `flex_layout.nim` (400), `draw_builder.nim` (381), `flex_layout_ext.nim` (375), `ir_loader_v2.nim` (374), `ir_loader.nim` (357), `rich_text.nim` (351) along data boundaries; split backend files near cap (`font_ft_hinter.nim` 447, `platform_wayland.nim` 446, `font_stb.nim` 445, `render_software.nim` 402, `icon_system.nim` 400, etc.) and reduce include-expanded units (`font_stb.nim` 911, `svg_path.nim` 551, `render_gl.nim` 454).
  2. After splits, switch audit include-expanded >450 to hard error; update docs counts via guards.
- **Acceptance**: `nimble audit` 0 violations; `nimble gate`.

#### STEP-28 — CI/build speed, scripts, templates, prompts, governance finish (CI-03..CI-09, DOC-09)
- **Files**: `.github/workflows/ci.yml`, `shapeshifter.nimble`, `nim.cfg`, `scripts/showcase.nim`, `templates/*`, `prompts/*`, `docs/*`, `.gitignore`.
- **Steps**:
  1. CI: cache Nim/choosenim/nimble/nimcache; remove duplicate `check_apps_compile` step or switch to `nim check`/shared nimcache; single Nim version source (`2.4.2`), pin `requires "nim >= 2.4.2"`; split WASM job so apt only runs where needed; add step-level timeouts; schedule only live job or document.
  2. Fix release stripping (`--passL:-s` or equivalent) and platform-gate LTO/gc-sections; make `release` description match behavior (call extract or fix wording); avoid double full gate in release tasks if acceptable.
  3. `scripts/showcase.nim`: rebuild when any source/fixture changed (delegate to Nim incremental build or track dependency mtimes), pass `-d:shapeshifterTiny` for `--tiny`, cross-platform link flags, timeouts, add to audit/compile check.
  4. Templates: regenerate/update locale JSON (lang.ar) and starter HTML; validate template JSON/HTML in gate; refresh contracts reference header.
  5. Prompts/docs governance: finish DOC fixes not covered in STEP-09; retire obsolete prompts or mark historical.
  6. `.gitignore`: add generated tool binaries; verify clean tree hygiene.
- **Acceptance**: `nimble gate`, local CI-like tasks; `nimble release` and `nimble release_tiny` succeed and strip correctly; binary size measured/asserted if budget remains a guarantee.
- **Verify**: `nimble gate`, `nimble release`, `nimble release_tiny`, `nimble test_install`, `nimble test_serve`, `nimble wasm_test`.

---

## 5. Cross-Cutting Protocols & Pitfalls

### 5.1 Spec-first change protocol (Invariant 5)
For any behavior/spec change: update `spec/*.json` (or add a new `v2`/`v3` schema per ADR-015 policy) and `spec/conformance/*.json` vectors first, then `docs/*.md`, then contracts/core/widgets/extractor/backends. Never weaken conformance vectors to make code pass. `tools/audit/drift_checks.nim:339-358` enforces the conformance suite count matches JSON files; remember to update `tests/test_conformance.nim` `inc suiteCount; runXSuite()` consistently.

### 5.2 Frozen identifiers (ADR-012)
`src/contracts/layout_ext_types.nim` (`BoxFit`, `ScrollPhysics`, `AxisKind`), appended `UiEventKind` values and `UiEvent` fields, `NodeKind` `nkSwitch/nkProgress` + `InteractiveNode` `a11yHint/a11yValue`, `VirtualListState` fields, `FormControlSpec` parity fields, `A11yRole` appended values, 54 parity `WidgetKind`s and their `Widget`/`RetainedWidgetState` fields, `CrossAxisAlignment.caaBaseline` are frozen. Do not rename/remove them without a superseding ADR. Adding new fields/kinds is additive and allowed per spec-first process.

### 5.3 File hygiene
- Target 120–300 lines; soft 350; hard 450 (including include-expanded units once STEP-07/27 lands).
- Split along data boundaries; avoid god files. Tests also have a 450 hard cap; `tests/test_widgets.nim` at 447 is nearly full.
- Match existing naming/style: `std/` prefixes, NEP-1 casing, explicit fixed-width casts, named-field construction, exhaustive enums (no `else:` on core enum case), half-open UTF-8 slices, free C strings.

### 5.4 Test hygiene
- Every bug fix ships with a regression test that would have caught it.
- Headless unit tests must not require Chrome/GPU/display (`TA-01` fixes the current violation); live tests belong in `test_extractor_cdp.nim` / GPU smoke files.
- New tests must be registered in `tests/test_all.nim` (import + call) or in `tests/test_conformance.nim` + `spec/conformance/` (and update `suiteCount`); once STEP-10 audit guard exists, missing registration fails audit.
- Use multi-byte UTF-8 strings (`"ação"`, `"coração"`, `"über"`, `"€100"`, `"日本語"`, Arabic for RTL) in text/a11y/i18n tests.
- Golden pixel hash changes require the documented `nimble golden_update -- --confirm` workflow on a clean tree; do not hand-edit hashes.

### 5.5 Audit/CI rules to remember
- Never weaken `nim.cfg`; never pass `--hints:off`; no new warning-suppression pragmas outside `src/backends/` (only narrow `{.push warning[SpecificName]: off.}` + justification comment in backends).
- No new third-party Nimble `requires`; no JS outside `tools/wasm/`; no `.py`/`.sh`/package files anywhere in repo.
- After adding/removing widget kinds: update `spec/widgets_catalog.json`, `docs/WIDGET_QUICKREF.md`, `docs/13` tokens (currently drift-checked one-way by `tools/audit/drift_checks.nim:216-222`), any hardcoded enum lists/fixtures, and tests.
- After adding/changing docs counts: drift checks guard some numbers (`docs/03`, `CONTRIBUTING_LLM.md`, README conformance fraction, `AGENTS.md` core count); prefer deriving or avoid brittle manual counts until STEP-10 extends guards.
- Commit atomically with clear scope; update `PROGRESS.md` under 80 lines and keep `PR`/CHANGELOG notes if needed.

### 5.6 Environment notes
- Working directory: `/home/emiliano/Documents/software-engineering/shapeshifter`.
- Temporary directory approved for external artifacts: `/tmp/opencode`.
- Do not commit generated binaries or `build/` artifacts (`.gitignore` covers most; see CI-07 for missing tool ignores).
- Chrome is required only for `nimble extract`/`test_live`; use committed fixtures for headless gate/app compile checks.

---

## 6. Owner-Gated / Deferred Features (Do Not Start Without Explicit Request)

Recorded in docs/ADR and `docs/HARDWARE_VERIFICATION.md:50-57`:

- **WebP decode**: deferred by ADR-007 D2 (vendoring/license review); revisit only for specific asset need + license-reviewed decoder vendored.
- **Animated GIF playback**: deferred; requires frame timing + loop policy spec'd in `docs/13` §10 first.
- **glTF skeletal/morph animation, spatial audio**: documented non-goals; require new ADR and major feature request.
- **Shadow-casting wireframe meshes**: documented limitation (`scene3d.nim:57` skips wireframe casters).
- **MSAA in software/Vulkan**: GL-only currently; Vulkan parity scope decision in STEP-22.
- **Metal/D3D11 backends**: future docs only; no code. Only if cross-platform scope changes (new ADR).
- **`shapeshifter init` CLI command**: either implement or remove from `docs/02_ARCHITECTURE.md:74` (decide in STEP-09).
- **Physical Win32/Cocoa hardware verification and flipping CI blocking**: requires hardware sign-off per `docs/HARDWARE_VERIFICATION.md` and ADR-007 D2.

---

## 7. Quick Reference: Finding → Step Map

| Finding IDs | Priority | Playbook step(s) |
|---|---|---|
| TA-01 | P0 | STEP-01 |
| EX-01 | P0 | STEP-02 |
| BE-01 | P0 | STEP-03 |
| BE-02 | P0 | STEP-04 |
| BE-05, BE-06 | P0 | STEP-05 |
| BE-03, BE-04 | P0 | STEP-06 |
| TA-06 (audit loopholes) | P0/P1 | STEP-07, STEP-27 |
| CI-01, CI-02, CI-08 | P0/P1 | STEP-08, STEP-25, STEP-28 |
| CI-03, DOC-12 | P0/P1 | STEP-09, STEP-28 |
| DOC-01..DOC-13 | P1 | STEP-09, STEP-10 |
| TA-02..TA-05, CL-06 | P1 | STEP-10, STEP-12 |
| EX-02..EX-04, WF-11 | P1 | STEP-11 |
| WF-01 | P0 | STEP-13 |
| WF-02, WF-03, WF-09, WF-19 | P0/P1 | STEP-14 |
| WF-04, CL-02, CL-03 | P1/P2 | STEP-15 |
| WF-05, WF-06, WF-07 | P1 | STEP-16 |
| WF-08, WF-14..WF-17 | P1 | STEP-17 |
| WF-12, WF-13, WF-18, WF-20 | P1/P2 | STEP-18 |
| PF-C1, PF-C6, PF-C8 | P1 | STEP-19 |
| PF-C2..PF-C5, PF-C7 | P1/P2 | STEP-20 |
| BE-17 | P1 | STEP-21 |
| BE-07, BE-13, BE-14 | P1/P2 | STEP-22 |
| BE-08, BE-10..BE-12, BE-15 | P1/P2 | STEP-23 |
| WM-01..WM-04 | P1 | STEP-24 |
| CI-05, DOC-10 | P1 | STEP-25 |
| CL-01, CL-04, BE-16 | P2 | STEP-26 |
| CL-05 | P2 | STEP-27 |
| CI-04, CI-06, CI-07, CI-09, DOC-09 | P1/P2 | STEP-28 |

---

## 8. First Actions for the Next Session

1. Read `AGENTS.md`, `CONTRIBUTING_LLM.md`, this document's Section 0, 1, and the target step.
2. Start with **STEP-01** (remove hidden Chrome dependency from gate — smallest P0, unblocks trustworthy verification).
3. Then **STEP-02** (extractor silent motion/overlay data loss) and **STEP-03/04** (Win32 popup/Cocoa SF Symbols compile/runtime fixes).
4. Keep each step atomic; run `nimble gate` after every step; update `PROGRESS.md` with the single next atomic task.
5. When a step touches frozen ADR-012 identifiers or settled ADRs, stop and ask the owner before proceeding (new ADR required).

# Shapeshifter Deep Audit — 5-Auditor Pass (2026-12-13)

- **Date**: 2026-12-13
- **Method**: 5 parallel read-only auditors (no edits, no `nimble gate` runs during the audit — gate re-run after this file was written, result in `PROGRESS.md`). Each finding cites verified `file:line` evidence; items marked *(suspected)* need a live/cross-platform probe.
- **Tree audited**: the uncommitted working tree (195 `git status` entries: 118 `M`, 2 `MM`, 75 `??`; `git diff --stat` vs HEAD `f8fac2d` = 120 files, +8685/−4735), **not** committed HEAD.
- **Predecessor**: the visual-elegance audit that preceded this one is preserved verbatim in the Appendix (§A). Its Tier 0–3 + text-rendering Phase 1–5 fixes were re-verified claim-by-claim in this pass (§3) — most are real in code; several are only *partially* wired into shipped apps.
- **Purpose of this file**: the single improvement backlog. Work the P0 list top-down, one atomic step (≤3–5 files) at a time, `nimble gate` green after each, per `AGENTS.md` §5.

### Implementation status (updated 2026-12-13, all IMP-01..34 items complete)

| Item | State | Evidence |
|---|---|---|
| IMP-01 | **PARTIAL** (`.gitignore` + font dedup committed in `a73d452`; final slice commit awaits owner) | `.gitignore`, `src/vendor/fonts/` |
| IMP-02..09, 12 | **DONE** | `tools/audit/`, `tools/extractor/ir_validator_strict*.nim`, `src/core/`, `src/backends/` |
| IMP-10, 11 | **DONE** | `src/app/bootstrap.nim`, all 8 mains, `src/backends/font_harfbuzz.nim`, `font_stb.nim` |
| IMP-13, 14 | **DONE** | `tools/extractor/cdp_session.nim`, `ws_client.nim`, `browser_detect.nim`, `anchor_infer.nim` |
| IMP-15, 17 | **DONE** | `src/core/frame_step.nim`, `overlay.nim`, `tests/fixtures/MANIFEST.txt`, `tools/golden_lib.nim` |
| IMP-18..23 | **DONE** | `.github/workflows/ci.yml`, `shapeshifter.nimble`, `tools/audit/`, `render_gl*.nim`, `render_software*.nim` |
| IMP-24..29 | **DONE** | `src/core/virtual_list.nim`, `tools/wasm/`, `src/core/text_utf8.nim`, `i18n.nim`, `bidi.nim`, `rich_text.nim`, `spec/conformance/`, `src/backends/platform_*.nim`, `locales/` |
| IMP-30..34, 16 | **DONE** | `src/vendor/MANIFEST`, `src/cli/shapeshifter_cli.nim`, `src/core/physics.nim`, `split_dock.nim`, `widgets_table.nim`, `tests/test_core_unit.nim`, `README.md`, `docs/13`, `PROGRESS.md` |

Every item above landed with `nimble gate` green (audit 0 violations, unit tests green, conformance **18/18**, 8/8 apps compiled, WASM ABI + host + serve tests green).

## 1. Verdicts

| Auditor | Scope | Score | One-line verdict |
|---|---|---:|---|
| 1 | Architecture, layers, invariants, audit gate | **7/10** | Layering as written is genuinely clean — zero active violations — but the static gate has spelling/`export`/`include` bypasses, an unguarded `nim.cfg`, and an incomplete enum list, so it cannot be trusted to *keep* it clean. |
| 2 | Core engine + widgets | **6/10** | Baked core (anchor/flex/text/overlay) ≈7.5/10 and well tested; the widget retained-state seam is weak — drag/glide/undo state dies on rebuild, modal overlays are bypassed in widget apps, `ScrollPhysics` is dead. |
| 3 | Backends (platform/render/font) | **6/10** | SDL/X11/Wayland + software paths are solid and Phase 1–5 fixes are mostly real, but macOS `pollEvents` hangs after the first event, GL backdrop blur is erased by its own clear, and HarfBuzz init double-frees. |
| 4 | Extractor, CLI, WASM, CI, schemas | **6/10** | Well-built pure-Nim toolchain (loopback-only WS client, ephemeral CDP ports, defer cleanup), but trust boundaries are weaker than claimed: validator ≪ schemas, extractor silently omits content classes, WASM ABI version was not bumped for its stride change. |
| 5 | Apps, docs/spec drift, tests, UX | **6/10** | Prior visual fixes verified TRUE in code and locale parity is perfect, but shipped apps don't actually run HarfBuzz/OS-appearance/metrics, README/docs metrics are stale, and the whole pass sits uncommitted. |

**Overall: 6.2/10.** No confirmed P0 in the intended Linux trusted-local workflow except the Cocoa hang (Auditor 3 F1) and the uncommitted-tree risk itself. The dominant risks are *silent* ones: a gate that can false-pass, features claimed landed that are unwired, and extraction failures with no diagnostics.

## 2. Cross-cutting themes (read this first)

1. **The gate is weaker than the code it guards.** Layer imports are only checked on `import`/`from` lines — `export`, `include`, bare tools modules (`extractor/…`, `wasm/…`, `golden_lib`) and spelling variants resolve around every denylist (`tools/audit/audit.nim:157-214`); `nim.cfg` strictness tokens are never asserted; the `else:`-on-enum detector has no nesting stack and its hand-maintained variant list is already missing 80+ members. The pure layers are clean *today* (verified), but nothing stops tomorrow's leak. → IMP-02, IMP-03, IMP-04.
2. **Widget retained-state is the recurring bug class.** Transient drag/scrollbar/glide state, single-line undo history, range seeding, controlled props, and hidden-subtree sweep all lose data on rebuild (`reconciler_state.nim`, `widget_types.nim:208-256`). Several `PROGRESS.md` "fixed" claims hold only under a sync-between-reconciles ritual. → IMP-06, IMP-07, IMP-08.
3. **"Landed" ≠ "wired into shipped apps."** HarfBuzz shaping no-ops for virtually all real text (named-face guard + env opt-in, only the showcase enables it); `queryOsAppearance()` and `makeTextMetricsMeasurer()` have zero shipped-app callers; LCD checks only `GL_EXT_blend_func_extended`; widget `rotationRad` is never rendered by backends; `wkImage.fit` has zero reads. Arabic/RTL — the flagship i18n promise — is unshaped in the ar-SA showcase. → IMP-10, IMP-11, IMP-12.
4. **Silent failure at the trust boundary.** The IR validator accepts unknown keys, dangling `parentId`/`imageId` refs, non-finite anchors, empty node lists, and v1-labelled files containing v2 kinds; `usesV2` mislabels table/form-only screens as `1.0.0`; the extractor silently skips shadow DOM, iframes, `::before/::after`, canvas bitmaps, and hidden interactives with no warnings. For a non-programmer owner this is the worst failure mode. → IMP-05, IMP-13, IMP-14.
5. **Three backend ship-blockers.** Cocoa `pollEvents` blocks forever after the first event (`platform_cocoa.nim:96-105`); GL backdrop blur is cleared away right after rendering (`render_gl_layer.nim:75-89`); HarfBuzz init double-frees the FreeType library on the malformed-font path (`font_harfbuzz.nim:156-162`). Plus slow leaks: cursors per hover change, layer FBOs on reset/resize. → IMP-09.
6. **Docs drift is now the loudest inconsistency.** `README.md` claims "≤349 LOC / 0 notes / 16/16 suites / v0.3.1 / ADR-001..011" — all false (20 files >350 LOC, 34 test procs, v0.4.0 submitted, 18 ADR files with a duplicate ADR-013). `docs/13` §10 contradicts itself within one section on LCD/HarfBuzz/BoxFit/fractional scaling. `prompts/07` still presents multi-language ports as roadmap, contradicting ADR-007. → IMP-01 (with commit), IMP-16.
7. **Nothing is committed.** 120 changed files + 75 untracked (including `AUDIT.md`, ADR-011…017, `audit_showcase_main.nim`). Gate-green describes a tree a reviewer cannot check out. → IMP-01.

## 3. Claim verification — prior AUDIT.md / PROGRESS.md vs code reality

Verified by Auditors 2, 3, 5 this pass (spot-checked `file:line`, not re-run live unless noted).

**TRUE (fixed in code):** EM-unified font scaling (`font_stb.nim:32-33`); HiDPI `.ttc` advance `/safeDpi` (`font_stb.nim:324`); clamped 6σ shadow integral + inset + cutout (`gl_shaders.nim:217-252`, `visual_math.nim:35-63`); premultiplied border-over-fill (`gl_shaders.nim:117-123`); `:focus-visible` on buttons/forms/viewport/table/document (`interaction.nim:78,119,128,178`); Light `accentFg` + AA tokens (`theme.nim:65,79-87` — exact ratios not recomputed); 6px control radii; animated indeterminate progress; theme-derived select popup with shadow/clip/checkmark (`widgets_forms.nim:360-430`); textarea gutter clip + scrollbars; datePicker padding + weekday header (`catalog_surfaces.nim:141-167`); stepper glyphs; timePicker full grid; hybrid adaptive poll + wired animator; grapheme cursor + textarea wrap cache; animator id-keyed tracks (`animator.nim:136-150`); baked overlay stack completeness (`overlay.nim`, 307 lines); locale key parity en-US/pt-BR (11 keys each) and all `ui/*.html` `data-i18n*` keys present; committed `.ssir.json` fixtures (7 screens) enabling clean-checkout compile.

**PARTIAL / misleading:**
- **HarfBuzz runtime shaping** — render loops call `shapeRun` (`render_gl_text_inc.nim:17`, `render_software.nim:244`) but it returns `@[]` for RTL runs *and* any run resolving to a named face (`font_metrics_inc.nim:67,72,85`); `hbOn` requires env `SHAPESHIFTER_HARFBUZZ=1` (`font_stb.nim:158`) and only `audit_showcase_main.nim:367` enables it. Effectively off in shipped apps; Arabic joining/ligatures/GPOS do not render.
- **LCD subpixel** — gate checks only `GL_EXT_blend_func_extended` (`render_gl_init_inc.nim:35`); desktop GL 3.3 commonly exposes `GL_ARB_blend_func_extended` → silent grayscale fallback *(driver-dependent, suspected)*.
- **Linear-light blending** — `uLinear` shader path + default-FB probe exist (`render_gl_layer.nim`); not live-verified this pass; goldens repinned (hash-churn risk, see IMP-17).
- **Single-line undo/redo** — history lives in `node.taState` (`text_input.nim:205-248`) but reconciler copies `taUndo/taRedo` only for `nkTextArea` (`reconciler_state.nim:42-46,117-118,193-195`); lost on every widget rebuild.
- **Dialog/sheet/popup/tooltip "overlay wiring"** — visuals/chrome wired (`reconciler.nim:260-301`), but tooltip has no trigger semantics (`triggerId` never set, `overlay.nim:229` requires it) and modal blocking is bypassed in the widget frame path (`frame_step.nim:17` calls plain `updateInteraction`).
- **gridView / scroll physics** — columns render; aspect/spacing/horizontal-grid ignored (`reconciler.nim:200`, `draw_viewport.nim:36`); `ScrollPhysics` props are stored but never copied to nodes — `spNeverScroll` scrolls anyway (`scroll_widgets.nim:16,29,46,58` vs `virtual_list.nim:126-159`).
- **`queryOsAppearance()` / metrics measurer / baseline** — defined (`os_services.nim:232`, `flex_leaf.nim:37-53`) but only `audit_showcase_main.nim:367-374` uses them; all 7 shipped apps use width-only `makeTextMeasurer`, so `caaBaseline` falls back to EM proportions in shipped apps.
- **Widget rotation** — `rotationRad` composed in core (`easing.nim:86,113`) but backends never read it for DrawCmd quads and reconciler hardcodes `0.0` (`reconciler.nim:267-300`).
- **Button-icon stroke heuristic** — `draw_builder.nim:98-100` rescales any `0 < strokeWidth ≤ 0.5`, so a genuine thin custom stroke is also rescaled.
- **Wayland fractional scaling** — implemented (`platform_wayland.nim:235-316`) but `PROGRESS.md:24` and `docs/13:466` still list it as deferred (stale docs, code is ahead).

**FALSE / still missing:** native popup windows (0 hits for `xdg_popup|WS_POPUP|NSPanel|override_redirect` in `src/backends/`); IME everywhere (no `text-input-v3`, no `imm32`, no `NSTextInputClient`, and no composing state even in the core contract, `contracts/events.nim:66-70`); Wayland `wl_surface.frame` pacing, key repeat (discarded, `platform_wayland.nim:171`), DnD receive; real AT-SPI2/UIA/NSAccessibility tree (announcement-only, `a11y_linux.nim:66-90` — yet `vault_main.nim:77` labels it "AT-SPI2 Live Bridge (DBus Active)"); `wkImage.fit`→`srcRect` (zero reads of `.fit` in `src/`; `docs/13:422` contradicts `:431`); select/slider/table arrow-key navigation (`text_input.nim:230` no-ops `kaUp/kaDown`); `split_dock` visual chrome/drag; README metrics/version/ADR-range (see §2.6); `prompts/07` multi-target roadmap (contradicts ADR-007).

**Deferred residuals judged acceptable:** Vulkan/Metal renderers (probe-only is honest), variable-font axes, true italics (bitmap shear fallback), color-emoji atlas, Win/Cocoa sRGB FB requests (FBO route covers). **Not acceptable silently:** popups, IME, AT-SPI tree, select keyboard nav, `wkImage.fit` — everyday-UX gaps that contradict demo-facing claims.

## 4. Improvement roadmap — the backlog (work top-down)

Effort: S ≤1d · M 2–5d · L 1–3wk. Every item: land with its named verification, `nimble gate` green.

### P0 — before any new feature

- **IMP-01 · Commit the tree in reviewed slices; fix `.gitignore`; de-duplicate fonts.** 120 files changed + 75 untracked; new test binaries are not ignored (`git check-ignore tests/test_audit_fixes` fails); Inter fonts duplicated ~1.9MB ×2 (`assets/fonts/` ≡ `src/vendor/fonts/`, vendor missing Regular). Slice: Tier-0 fixes → Tier-1 → tests/docs. Replace the manual `.gitignore` test list with `/tests/test_*`. Single font source in `src/vendor/fonts/` incl. Regular+OFL. *Verify:* clean `git status`; fresh-clone `nimble gate` green. Effort M (owner decision first).
  - **Status 2026-12-13: PARTIAL (non-commit parts DONE).** `.gitignore` is now pattern-based (`/tests/test_*` + `!/tests/*.nim`; `git check-ignore tests/test_audit_fixes` → ignored, `tests/test_all.nim` → visible); fonts de-duplicated to a single source `src/vendor/fonts/` (Regular/Medium/SemiBold/Bold + `Inter-OFL.txt`), `assets/` removed, all 23 `staticRead` call sites + `nimble test_install` + `AGENTS.md` repo map updated. **Still open:** the commit itself (120+ files) — the tree stays uncommitted per the standing owner instruction.
- **IMP-02 · Make the audit gate spelling-proof (allowlists + canonical module index).** Build stem→path index from `src/+tools/+tests/` mirroring `nim.cfg` `--path`s; convert core/widgets/backends/extractor/cli to allowlists; apply uniformly to `import`/`from`/`export`/`include`; cover bare tools modules (`extractor/…`, `wasm/…`, `golden_lib`, `golden_update`). Evidence: replay of audit logic shows `import extractor/extractor_main` from `src/core/` → `caughtBy=None` (`audit.nim:55-78,157-214`); `export backends/[…]` in umbrella would pass. *Verify:* new fixtures in `tests/test_contracts.nim` for each bypass class now flagged. Effort M.
  - **Status 2026-12-13: DONE.** New `tools/audit/module_index.nim` (canonical stem→path index over `src/ tools/ tests/`, multi-line `import/from/export/include` directive parser) + `tools/audit/layer_rules.nim` (per-layer allowlists); `audit.nim` now checks every directive kind against the allowlist and reports unresolved modules. Bypass fixtures in `tests/audit_fixtures.nim` (spelling `extractor/…`, bare `golden_lib`, `include ../backends/…`, multi-line `export`, umbrella `export backends/…`, typo import) all flagged; real tree passes with 0 violations.
- **IMP-03 · Guard `nim.cfg` strictness; explicit flags in WASM build.** Drift-check all 52 `--warningAsError` + 5 `--hintAsError` tokens + `--panics:on --mm:orc --styleCheck:error` in `nim.cfg:20-112` (today only `--hints:off` substring is scanned, `audit.nim:242-247`); pass load-bearing flags explicitly in `tools/wasm/wasm_build.nim:169-173` instead of relying on ambient config discovery. *Verify:* deleting one promotion line fails `nimble audit`. Effort S.
  - **Status 2026-12-13: DONE.** New `tools/audit/cfg_checks.nim` pins all 59 `--warningAsError`/`--hintAsError` tokens + `--mm:orc --panics:on --experimental:strictFuncs --styleCheck:error --warnings:on --hints:on` in `nim.cfg` and forbids `…:off` demotions in every cfg/nimble/`.nims`/`.sh`; `tools/wasm/wasm_build.nim` now passes those flags (and `--path:` roots) explicitly from the located `nim.cfg` and fails loudly when the repo root cannot be found. Fixtures: removed promotion → gate error; demotion → gate error.
- **IMP-04 · Fix enum-`else` detection.** Derive variant sets by parsing enum declarations in `contracts/` + `widget_types.nim` (hand list in `drift_checks.nim:7-127` already misses `wkIcon/wkIconButton`, `nkIcon`, `cmdLayerPush/Pop`, 10 resize cursors, all 53 `IconKind`, `vo*/sc*/sj*/fr*/uk*/iks*`); make case tracking a stack (`audit.nim:104-106,132-144` single-state clobbers on nesting). Add missing enums to `testExhaustiveEnums`. *Verify:* fixture with nested case + outer `else:` on `IconKind` is flagged. Effort M.
  - **Status 2026-12-13: DONE.** New `tools/audit/enum_variants.nim` derives 378 variants from the enum declarations in `src/contracts/` + `src/widgets/` (static list had 289) and tracks `case` frames on a stack; the `docs/13` drift check now uses the derived `wk*` set (docs/13 gained the missing `wkIcon`/`wkIconButton` mentions). `testExhaustiveEnums` covers IconKind/IconSourceKind/VectorOpKind/StrokeCap/StrokeJoin/FillRule/Underline/BoxFit/ScrollPhysics/AxisKind. Fixtures: nested case with outer `else:` (was invisible) and a declaration-only enum are both flagged.
- **IMP-05 · Harden the IR validator to match the schemas.** Allow-list keys per object (no `additionalProperties` check exists: `ir_validator.nim:259-322,96-257,52-82`); cross-check `parentId`/`imageId`/animation-name refs (only `parentClipId` checked, `:126-132`); finite+range checks on anchors/rects/gradients (`1e400` passes today); reject empty `nodes`; reject v1-labelled files with v2-only kinds; check `shadow/edgeWidths/edgeColors`, viewport/table/form ranges (`ir_validator_widgets.nim:68-100`). Add a gate test pinning schema↔validator parity over `tests/fixtures/*.ssir.json`. *Verify:* each previously-accepted invalid IR now yields a named error; all fixtures still pass. Effort M.
  - **Status 2026-12-13: DONE.** New `tools/extractor/ir_validator_strict.nim` + `ir_validator_strict_nodes.nim` wired into `validateIrJson`: unknown-key rejection per object type (schema v1∪v2 property sets), cross-references (`parentId`, `imageId`, `animation.name`, duplicate image/keyframe ids), non-finite numbers, empty `nodes`, v1-label consistency (v2-only kinds/fields), plus range checks for shadow/edgeWidths/edgeColors/radii/gradient/table/form/viewport/scrollbar fields. New gate test `tests/test_ir_validator_strict.nim` pins all 7 screen fixtures clean (and `wasm_coverage`'s 2 known errors) plus 20+ negative cases.
- **IMP-09 · Backend ship-blockers (do early — small, surgical).** (a) Cocoa poll timeout: re-arm `until` per iteration or drain-with-0-interval (`platform_cocoa.nim:96-105`) — *verify:* `pollEvents(16)` returns ≤~16ms with 0 and ≥1 events on macOS. (b) HarfBuzz double-free: `eng.ftLib = nil` before manual done/raise (`font_harfbuzz.nim:156-162`) — *verify:* corrupt-TTF init under ASan exits clean. (c) GL backdrop blur: skip the clear when blur succeeded (`render_gl_layer.nim:75-89`) — *verify:* PPM dump shows blurred backdrop. (d) `probeDefaultFramebuffer` stdout spam + overlay overwrite: gate echo on env, probe only in `renderFrame` (`render_gl_layer.nim:280-302`). (e) HarfBuzz measurer guard parity (`font_metrics_inc.nim:137-143` vs renderers' `len==runeLen`) + FT advance hint flags (`font_ft_hinter.nim:300-301` pass `h.hintLoad`). Effort S each.
  - **Status 2026-12-13: DONE.** (a) Cocoa `pollEvents` drains queued events with a zero-interval date instead of `untilDate: nil` (which blocked forever); (b) HarfBuzz init clears `eng.ftLib` before the manual `FT_Done_FreeType` (no double free on the malformed-font path); (c) GL layer no longer clears away its own backdrop blur; (d) sRGB probe echo is env-gated and the probe no longer runs from the overlay pass (it used to overwrite the rendered main pass); (e) measurer uses the same glyph-count guard as the renderers and FT advances load with `h.hintLoad`. `nim check --os:macosx --cpu:arm64 src/backends/platform_cocoa.nim` clean.

### P1 — correctness of shipped behaviour

- **IMP-06 · Retain transient drag/glide state across rebuilds.** Add `draggingSlider`, `draggingScrollbar` (list+table), `dragGrabOffsetY`, `scrollTargetX/Y`, `hasScrollTarget` to `RetainedWidgetState` (`widget_types.nim:208-256`); copy both directions like `selectOpen` (`reconciler_state.nim:172-203`). Affected owners: `widgets_forms.nim:124-136`, `virtual_list.nim:88-102,143-157`, `widgets_table.nim:135-143`. *Verify (first test):* press slider → pump/rebuild → drag-move → value followed pointer. Effort M.
  - **Status 2026-12-13: DONE.** `RetainedWidgetState` gained `draggingSlider`, `draggingListScrollbar`, `listGrabOffsetY`, `listScrollTargetX/Y`, `listHasScrollTarget`, `draggingTableScrollbar`, `tableGrabOffsetY`; `reconciler_state.nim` copies them both ways. New `tests/test_retained_state.nim`: slider press → rebuild → drag follows the pointer; list/table scrollbar drag + wheel glide survive a rebuild.
- **IMP-07 · Stop the reconciler sweep eating hidden/offstage/navigator state.** Sweep deletes any id not `seenInFrame` (`reconciler.nim:380-385`); one frame of `visible=false`/`wkOffstage`/route-push permanently deletes text/caret/undo/scroll. Mark retained seen for laid-out-but-hidden subtrees; sweep only ids absent from the widget tree. *Verify:* hide a textInput one reconcile → show → text/caret intact; navigator push/pop round-trip intact. Effort M.
  - **Status 2026-12-13: DONE.** `reconciler.nim` marks every widget-tree id as live before the sweep (`markTreeRetainedSeen`, layout path convention incl. scaffold slots and `host__node` baked-view children), so only ids that left the tree are collected. Tests: hidden-for-one-frame text input keeps text/caret; navigator push→pop keeps the first page's field.
- **IMP-08 · Rebuild-proof text editing.** Copy `taUndo/taRedo` for `nkTextInput` (not just textarea) in all three reconciler sites; mirror the `editable` guard in `processTextAreaInput` (readOnly textarea currently mutates on insert/backspace/paste/undo, `multiline_text.nim:162-249` vs `text_input.nim:102,151,165,177,207`); grapheme-step `runeIndexAtX` (`text_input.nim:41-57`) and treat Extend/ZWJ as word-continuation (`text_utf8.nim:27-31`); honor `shiftDown` in `kaTab` (`text_input.nim:190-204`). *Verify:* type→pump→undo; click right-half of `e`+U+0301 lands after cluster; readOnly textarea ignores edits. Effort S–M.
  - **Status 2026-12-13: DONE.** Undo/redo retention extended to `nkTextInput` (all three reconciler sites); `processTextAreaInput` honours `readOnly` (no mutation, no undo snapshots; navigation/selection/copy still work); `runeIndexAtX` steps grapheme clusters; word boundaries treat Extend/ZWJ as continuations (`isWordContinuation`); Shift+Tab cycles backwards. Covered by `tests/test_retained_state.nim`.
- **IMP-10 · Wire the shipped apps honestly (bootstrap extraction).** Create `src/app/bootstrap.nim` (font engine + embedded Inter + system fonts + measurer) used by all 8 mains (today duplicated verbatim ×8, drift already visible); wire `queryOsAppearance()` (dark/accent/reduced-motion/high-contrast → theme + animator gate), `makeTextMetricsMeasurer()`, `icon_setup` into all apps; add `audit_showcase_main` (447L, untracked, only app exercising HB/metrics) to `check_apps_compile` or delete it; migrate SDL mains (`main/pipeline/showcase`) to `platform_native` or document the split. *Verify:* `nimble gate` compiles all 8 mains (fold `check_apps_compile` into `gate`). Effort M–L.
- **IMP-11 · Make HarfBuzz actually shape, incl. RTL.** Shape against the rasterizer's resolved face instead of refusing named faces (`font_metrics_inc.nim:67-93`); add BiDi reorder before shaping for RTL runs; enable by default in shipped apps (keep `SHAPESHIFTER_HARFBUZZ=0` kill-switch); fix measurer/renderer count-guard divergence (IMP-09e). *Verify:* Arabic sample shapes joined in showcase + ar-SA locale; "fi" measured width == rendered pen. Effort L.
- **IMP-12 · Small honesty fixes in rendering.** Check `GL_ARB_blend_func_extended` alongside EXT for LCD (`render_gl_init_inc.nim:35`); fix `composeTransform` rotation math (outer scale must not scale inner rotation, `easing.nim:96-102`); re-derive `animRunning` each step instead of latching (`animator.nim:125-126,183` — currently pause→play never resumes, play→pause redraws forever); rotate ancestor motion rects (`animator.nim:240-250`). *Verify:* pause toggle both directions; compose scale2∘rot45∘translate vs hand matrix. Effort S–M.
  - **Status 2026-12-13: DONE.** LCD enablement checks `GL_ARB_blend_func_extended` as well as the EXT spelling; `composeTransform` is a real 2D affine compose+decompose (outer scale no longer scales the inner rotation; outer rotation now rotates the inner translation; origins folded into translation); `animRunning` is re-derived every step (pause→play resumes, play→pause stops redrawing, finite animations stop in the step that crosses their end — conformance `phase8` still green); ancestor rotation now rotates the child rect and expands it to the rotated AABB.
- **IMP-13 · Extractor version labelling + fail-loud extraction.** Emit `2.0.0` whenever kind ∉ v1 set or any v2-only key present — simplest: always `2.0.0` (loader accepts both, `ir_loader.nim:209-211`); today `usesV2` omits `form`/`table` (`cdp_session.nim:295-319`) so table/checkbox-only screens are mislabelled `1.0.0`. Warn (named, to stderr) on shadow roots, iframes, `::before/::after` content, canvas bitmaps, `display:none` interactives (skip-and-warn, not fail), empty extraction; add 3rd-sample residual check in `anchor_infer.nim:25-39`. *Verify:* shadow-root fixture warns and names the skipped id; table-only fixture asserts `2.0.0`. Effort S (label) / M (warnings).
- **IMP-14 · Browser/WS lifecycle hardening.** `sendAll` loops (partial sends discarded at `ws_client.nim:172,200,217,222`); absolute deadlines instead of per-chunk timeout resets (`:80-103` — trickling peer hangs forever); reject RSV≠0/masked server frames/oversized control frames, validate UTF-8 text frames; bound `sendCdp` wait loop (`cdp_session.nim:45-53`); FIPS SHA-1 vectors (`""`, `"abc"`, 56-byte boundary, 10⁶×`a`). Browser: exclusive random profile dir (today predictable `pid_ms`, `browser_detect.nim:134-136`), percent-encode file URL (`:129-132` — `#`/`?` in path breaks), SIGINT/SIGTERM cleanup (defer-only today), error on bad `SHAPESHIFTER_BROWSER`, Brave/PATH/`~/Applications` detection on macOS, process-group kill. *Verify:* extract from path with `#`+spaces; Ctrl-C leaves no `shapeshifter_cdp_*` dirs (extend leak test `test_extractor_cdp.nim:421`). Effort M.
- **IMP-15 · Widget-app frame path completeness.** Overlay-aware frame step for widget apps (modal blocking, `frame_step.nim:17`); `open`/`triggerId` props on dialog/sheet/popup/tooltip, tooltip `overlayInitialOpen=false` (`navigator.nim:37-90`, `reconciler.nim:292-301`); unify focus-trap predicate (`overlay.nim:40-46` excludes checkbox/select/slider/switch inside dialogs); cascade-close nested overlays (`overlay.nim:110-138` orphans children); select keyboard nav + popup pre-hit at top of `stepCoreFrame` (`widgets_forms.nim:20-43,137-149`); nkTable branch in `frame_step.nim:32-45`; range-aware a11y slider keys (`a11y_tree.nim:248-268`). *Verify:* dialog open → click-through blocked; tooltip only after 350ms hover; focus select → Enter/↓/Enter selects. Effort M.
- **IMP-17 · Golden/fixture integrity.** Drift check only fires `if fileExists(built)` (`drift_checks.nim:229-235`) over a hard-coded 7-screen list — gate-green can mean stale fixtures; `golden_update` overwrites all hashes whenever `--confirm` appears anywhere and `nimble golden_update` passes it automatically. Fix: CI `live` job extracts + diffs vs fixtures (or hash manifest in gate); `golden_update` requires clean git tree + prints per-case pixel-diff counts; add shadow/path/clip/text golden cases (only 4 exist). *Verify:* deliberately stale a fixture → linux gate fails. Effort M.

### P2 — parity depth and platform completeness

- **IMP-18 · Fixture/gate compile coverage.** Fold `check_apps_compile` into `nimble gate`; add cross-OS `nim check --os:windows/--os:macosx` compile-only CI job for `when defined(...)` branches (today manual-only, Win/mac jobs `continue-on-error`); scheduled weekly live CI (Chrome CDP + GPU smokes) so gate-excluded suites can't rot. Effort S–M.
- **IMP-19 · Audit-gate closure (second ring).** Pure-layer stdlib allowlist replacing denylists (`std/random/asyncdispatch/nativesockets/syncio/threadpool` all pass today, `drift_checks.nim:128-141`) — determinism hole, currently unused; app-layer FFI token ban (`importc/passC/passL/emit` in `src/app/` passes today, `audit.nim:212-216`); forbid stray `.sh/.bat/.cmd/.ts/.tsx` (invariant-2 bypass via shell script); scan cfgs/tasks for `:off` demotions and `requires` additions; add `tools/golden_*` layer rule; compile `templates/*.nim` in gate (skeleton has real lifecycle bugs the shipped extractor fixed, `templates/cdp_extractor_skeleton.nim:182,250-269`). Effort M.
- **IMP-20 · Include-expanded LOC accounting + split the big units.** Audit counts physical files only; `render_gl.nim` includes → ~912-line compilation unit, `font_stb` 678, `svg_path` 548, `multiline_text` 459. Count include-expanded lines per root; convert `render_gl_layer` include to a real import; split render_gl units. Effort M (audit) / L (splits).
- **IMP-21 · Backend correctness round 2.** Layer/FBO lifecycle: release on `beginPassSetup` reset + cap pool (`render_gl.nim:285`, `render_gl_layer.nim:4-31`); cursor caches for all 11 kinds, freed at destroy (`platform_sdl.nim:288-295`, `platform_x11.nim:344-356`); context-creation failures raise like SDL (`platform_x11.nim:152` discards `glXMakeCurrent`, Win32 silently falls back to legacy context `platform_win32.nim:166-176`, Cocoa zero nil checks); FT-only face → stb call guard (`font_stb.nim:339-343`, suspected crash); `antialias=false` honored or documented (`font_config.nim:139-147` parsed, only gates LCD); SVG hex-parse guard + `black`≠white (`svg_path.nim:27-38`); alpha-out Porter-Duff equation (`render_software_layer.nim:58` stores a² — double-dimmed groups); gradient linear-stop interpolation in software + GL even-odd (`render_gl.nim:267-272` discards `fillRule`); nested rounded-clip radii attached to own rect. Effort M.
- **IMP-22 · Software renderer performance.** Per-pixel transcendentals: 6×`pow(x,2.4)`/px, shadow 8×(`exp`+`erf`)/px, gradient `sin` hash/px, blur O(n·r) with `pow` per tap (`render_software_layer.nim:51-126`, `visual_math.nim:47-58`, `render_software.nim:136`); fresh 4–16MB atlas per `renderToRgba` + double cache clear on SW↔GL interleave. Fix: sRGB LUTs, shadow LUT/erf-lite, persistent atlas buffer + glyph-table save/restore. *Verify:* 1200×800 shadow+text bench ≥3×; zero glyph re-uploads on interleave. Effort M.
- **IMP-23 · GL streaming cost.** Every gradient/image flushes + draws immediately (`render_gl.nim:208-259`); every layer allocates a full-drawable FBO regardless of rect; 3D re-uploads meshes twice/frame (`render_gl_3d.nim:212,303`); same-size image updates regen mipmaps/frame. Batch where DrawCmd order allows; size layer FBOs to layer rects (clipped). Effort M.
- **IMP-24 · Scroll/grid/page geometry truth.** Wire `ScrollPhysics` into `VirtualListState` (consult in wheel/drag/clamp) or retract the props+claim; grid `cellH = cellW/childAspect` + spacing, horizontal grids honor `crossCount` (`reconciler.nim:200`, `draw_viewport.nim:36,57`); horizontal SingleChildScroll shifts X (`reconciler.nim:333-343` is Y-only); PageView page-width items + snap + child offset, or restrict to preselected-page passthrough and say so; unbounded-flex `Expanded` falls back to intrinsic instead of 1e9 (`flex_layout.nim:77-82`); intrinsic==laid sizes for `wkBakedView/wkDocument`/pickers (`flex_layout_ext.nim:124-146`, `flex_leaf.nim:249-256`); date/time picker cells wired to retained selection + `evChange` (today inert buttons, `catalog_surfaces.nim:145-191`). Effort M.
- **IMP-25 · WASM ABI v2 + host parity.** Bump `SsAbiVersion` 1→2 for stride 36 (`shapeshifter_wasm.nim:59-60`; host check `host.js:361` is decorative today); serialize shadow corner radii (host reads slot 9 = blur, `host.js:35` vs `wasm_serialize.nim:64-72`); update `test_host.js` fixtures from 28→36 floats and assert border/grad-radius/clip-radius translation; document dropped fields (per-corner radii, letterSpacing, srcRect, cap/join/dash, fillRule, backdrop blur) or add slots. Serve: Windows symlink resolution (non-POSIX returns path itself, `serve.nim:68-78` — traversal protection is POSIX-only), per-connection deadline, ephemeral-port tests. Effort S (version+slot) / L (full parity).
- **IMP-26 · Text/i18n depth.** Complete UAX #29 grapheme ranges (ZWNJ GB9, Prepend GB9b, full SpacingMark GB9a, Hangul GB6–8; gate ZWJ-join on Extended_Pictographic GB11, `text_utf8.nim:37-46,140-155`); measure `letterSpacing` everywhere it's painted (measurer has no spacing param — fit/wrap/caret all ignore it, `i18n_types.nim:39-40`); pluralize with the *found catalog's* locale, walk BCP47 subtags fully (`zh-Hant-TW`→`zh-Hant`), add pl/cs/sk/ja/zh/ko CLDR rules (`i18n.nim:117-123,146-167,180`); BiDi: cover Syriac/Thaana/Nko/Samaritan/Adlam etc., proper N1/N2 neutrals, cache rich-text layout (`bidi.nim:22-92`, O(n²) per emit); grapheme-break long rich-text tokens (`rich_text.nim:36-78`); IME composition contract (`composingText`/replace-range on `TextInputEvent`, preedit path that doesn't touch undo — currently impossible to express). Effort M–L.
- **IMP-27 · Conformance suite expansion (spec-first, Invariant 5).** Add: undo/redo + readOnly steps to `test_utf8_text_editing_v1.json`; letterSpacing fit case; multi-frame reconciler cases (slider drag / select open / range / scrollbar retention across rebuild — suite has **1 case** today); exact-order BiDi strings + pl/ja/fallback-catalog plurals; grapheme cases (Hangul, ZWNJ, Thai spacing mark, keycap, skin tone); baseline/grid/page-scroll geometry + `spNeverScroll`; animator pause/compose; nested overlays/focus-trap; document view; decorations. Add `letterSpacing`/`readOnly`/undo to `spec/*.json` schemas (absent today). Effort M (incremental).
- **IMP-28 · Platform capability honesty + gaps.** Per-backend capability reporting instead of silent no-ops in `platform_native.nim:87-214` (maximize/fullscreen Linux-only, `syncIme` no-op everywhere despite live XIM); Win32 `WM_PAINT`/IME-composition + sRGB/MSAA pixel format; Cocoa hidden-window-as-closed (`platform_cocoa.nim:138-139`); X11 multi-window `auxWin` overwrite leak (`platform_x11_multi.nim:40`); SDL `SDL_DROPFILE`/keypad keys dropped (`platform_sdl.nim:195-240`); Wayland libxkbcommon-optional → keyboard silently dead (`wayland_load.nim:66-75`); blocking clipboard reads on UI thread (X11 ≤80ms spin, Wayland ≤2.5s poll). Then, in order: Wayland `text-input-v3` IME + client key-repeat + DnD receive; native popups (`xdg_popup` first); `wl_surface.frame` pacing. Effort L.
- **IMP-29 · A11y truthfulness.** Relabel vault badge honestly ("announcement bridge") or implement the AT-SPI2 tree; publish a11y snapshots from all apps (only vault wires `a11y_linux`); honor `reducedMotion`/`highContrast` from `queryOsAppearance` in animator/theme (fields populated `os_services.nim:263-320`, consumed nowhere); add `lang.ar` to en/pt locales (ar-SA has 12 keys, en/pt 11). Effort M (honesty) / L (tree).

### P3 — polish, supply chain, hygiene

- **IMP-16 · Docs single-source-of-truth rewrite.** Regenerate README metrics from an actual gate run (suites, LOC, version); fix ADR range/layer counts (contracts 15 not 14, widgets 25 not 10, backends 45 not ~30); renumber duplicate ADR-013 (→ADR-018) and correct `AGENTS.md` "ADR-001..018"; rewrite `docs/13` §10 limitations once (delete the self-contradicting paragraphs at `:422,431,463-498`); scrub present-tense multi-target prose (`docs/13:22,359,368`, `docs/02:66`, `docs/08:60`, `spec/ir_schema_v1.json:5`, `draw_cmd_schema_v1.json:5`, `i18n_catalog_schema_v1.json:5`) to frozen-reference wording per ADR-007; banner `prompts/01-07` historical (07 contradicts ADR-007 directly); fix `src/src/vendor` typo (`README.md:191`, `docs/13:402`); document the fixture-copy one-liner in README Quick Start (today only in `ci.yml:45-52`) and make `nimble release` fall back to committed fixtures when Chrome is absent; extend drift guards to cover all of the above. Effort M.
- **IMP-30 · Supply-chain pinning.** SHA-pin `actions/checkout@v4` (`ci.yml:30,64,93`), checksum the `choosenim | sh` installer (`:34,68,97`), pin apt/clang versions (`:73-74`); key WASM sysroot caches on `clang --version` hash (`wasm_build.nim:41-43,97-100` early-return freshness); `src/vendor/MANIFEST` with sha256+upstream per header, verified in `test_install` (today presence-only, `shapeshifter.nimble:92-93`); add missing `stb_image` LICENSE file. Effort S–M.
- **IMP-31 · CLI ergonomics.** Repo-relative paths in `check/build` break when the installed binary runs from another cwd (`shapeshifter_cli.nim:183-213`) — resolve via `SHAPESHIFTER_HOME`/exe-relative with plain-English errors; unify/document exit codes (2 = unsupported target, `:171-175`); add `--version`; accept space-form `--browser <path>` or say so in the error; validate extra args instead of ignoring them. Untrusted-HTML posture: document "only extract HTML you trust" in help (extraction runs page JS with `--allow-file-access-from-files`, `browser_detect.nim:138-152`); consider `--disable-javascript`; resolve symlinks before sprite containment (`cdp_session.nim:153-167` lexical only); cap `data:` URI payloads; warn when `--no-sandbox` engaged. Effort S–M.
- **IMP-32 · JS parser warnings (extractor).** Collect warnings to stderr when: rotation/skew/`transform-origin≠center` (`cdp_scripts_p8.nim:43-63` assumes scale+translate about centre), >1 shadow (`cdp_scripts_v2.nim:26` first-only), unsupported gradient fn or ambiguous radial first stop (`:71-76` — `radial-gradient(red,blue)` loses the gradient), SVG strokeWidth unit mismatch (`:142-147`), oversized images re-encoded full-res (`:100-115`). Fix radial preamble detection (only skip position/size keywords). Effort M.
- **IMP-33 · Small verified defects.** Umbrella: export `layout_ext_types` (`src/shapeshifter.nim:24-33` exports 14/15 contracts); stale headers (`nodes.nim:2`, `style.nim:2`, `render_gl_3d.nim:4-6`); document `render_vulkan` as probe-only in repo map; `fitTextToWidth` min-size edge + per-frame `runeSlice` allocs (`i18n.nim:243-270`); table sort selection by row equality breaks on duplicates (`widgets_table.nim:87-91`); `decayFriction`≠`ballisticPosition` (`physics.nim:37-53`, clamp friction ≥0); `split_dock` multiple-center overlap + inconsistent `bounds.w`/`rem.h` (`split_dock.nim:77-106`); rich-text per-emit relayout (cache, see IMP-26); draw-path scratch buffers (`draw_builder.nim:11-17,87-95,222` — header claims zero steady-state allocs); icon theme resolution uncached FS IO per call (`icon_system.nim:128-201` — memoize); hardcoded `/tmp/opencode/*.ppm` diagnostics (`render_gl_layer.nim:326,352`); draw-cmd v2 schema missing `layerPush/layerPop` variants (`draw_cmd_schema_v2.json:105-218`), `scene2d/scene3d` bare `object` (`ir_schema_v2.json:617-618`), `splitRatio` min mismatch (schema 0 vs validator >0). Effort S–M total.
- **IMP-34 · Test-depth backfill.** Unit tests for pure-but-untested modules (`event_router`, `gesture_dispatch` — 45/144 non-`_inc` modules named in no test); mock measurer weight/mono fidelity (`mock_backends.nim:11-15` discards both; real measurer adds kerning/synthetic-bold/HarfBuzz — add divergence test); negative tests: empty HTML extraction, missing locale file, missing font file, truncated IR JSON; split near-cap test files (`test_widgets.nim` 447L) proactively. Effort M.

## 5. Detailed findings by auditor

### Auditor 1 — Architecture & invariants (7/10)

Strengths verified: contracts pure (`std/tables` + siblings only, 15 files); zero `epochTime/importc/dynlib` in pure layers; backends import census = contracts 54 + siblings 62 + std 72, zero core/widgets; CLI imports exactly the sanctioned set, non-Nim targets exit 2 (tested); extractor `--headless=new --remote-debugging-port=0` + temp profile + terminate cleanup; 52+5 warning/hint promotions, zero `{.push warning off}`, zero bare `except:`, zero `std/sha1`; fixed-width census (`float32`×203, `int32`×46, zero bare `float`/`int` fields), 0 positional-first constructions in a 512-sample; exhaustive-case practice verified (`flex_solver.nim:175-182`).

| Sev | Finding | Evidence |
|---|---|---|
| High (latent) | Audit import check spelling-dependent; `export`/`include` unchecked; bare tools modules uncovered | `audit.nim:55-78,157-214`; replay: `extractor/extractor_main`, `wasm/serve`, `golden_lib`, `std/random` from core → uncaught |
| High (latent) | `nim.cfg` strictness unguarded; WASM build relies on ambient discovery | `audit.nim:242-247` (only `--hints:off`); `wasm_build.nim:169-173` no strict flags |
| High (latent) | Enum-`else` detector: no nesting stack; variant list already incomplete (80+ missing) | `audit.nim:104-144`; `drift_checks.nim:7-127` vs declarations |
| Med (active) | LOC cap evaded by `include` fragments (~912-line render_gl unit); 20 files >350; README "≤349" false | `render_gl.nim:165,278,297`; `audit.nim:93-97` |
| Med (active) | `nimble gate` compiles neither 8 app mains nor 9 backend modules; Win/Cocoa branches compiled nowhere automated | `shapeshifter.nimble` gate task; `ci.yml` continue-on-error |
| Med (latent) | Pure-layer stdlib denylist misses `random/asyncdispatch/threadpool/nativesockets/selectors/syncio/ioproc/locks` | `drift_checks.nim:128-141` |
| Med (latent) | App layer has no FFI/token check — raw `importc` in `src/app/` passes | `audit.nim:212-216` |
| Med (active) | Doc/ADR/count drift cluster, mostly unguarded (duplicate ADR-013, stale counts, multi-target present tense) | `AGENTS.md:57,78,80,82`; `README.md:66,90,213`; `docs/13:22,359,368` |
| Low | Umbrella omits `layout_ext_types`; stale header comments | `shapeshifter.nim:24-33`; `nodes.nim:2`; `style.nim:2` |
| Low | `render_vulkan` is a probe; stale duplication comment in `render_gl_3d` | `render_vulkan.nim:55-111`; `render_gl_3d.nim:4-6` |
| Process | 195-entry uncommitted tree; largest file untracked + outside compile checks | `git status`; `audit_showcase_main.nim` 447L `??` |

Gate blind spots beyond the findings: no scan for bare `float`/`int` contract fields or positional constructions (`testFixedWidthNumerics` asserts only `sizeof`); invariant 1 (no browser spawning) has no token check outside pure layers; spec-first ordering (Invariant 5) is unverifiable by the gate.

### Auditor 2 — Core + widgets (6/10)

Strengths verified: determinism clean (zero `epochTime/now/random/times` in core+widgets, explicit `dt` everywhere); grapheme cursor equivalence-tested vs `nextGraphemeBoundary` over combining/ZWJ/RI/CRLF (`test_phase9_typography_bidi.nim:139-150`); 19k-line textarea wrap perf guard; animator id-keyed track rebuild (`animator.nim:136-150`); select-open persistence regression-tested; complete baked overlay stack; scroll subtree shifting + ancestor wheel routing tested.

| Sev | Finding | Evidence |
|---|---|---|
| P1 | Transient drag state (slider/scrollbar/glide/table-scroll) lost on every rebuild | `widget_types.nim:208-256` no drag fields; `reconciler_state.nim:172-203`; owners `widgets_forms.nim:124-136`, `virtual_list.nim:88-157` |
| P1 | Modal overlays bypassed in widget apps; tooltip trigger never fires | `frame_step.nim:17` plain `updateInteraction`; `navigator.nim:87-90` no trigger prop; `reconciler.nim:292-301` never sets `triggerId` |
| P1 | Single-line undo/redo lost on rebuild (PROGRESS half-true) | `text_input.nim:205-248` vs `reconciler_state.nim` textarea-only copies |
| P1 | Reconciler sweep destroys hidden/offstage/navigator-pushed state after 1 frame | `reconciler.nim:32,76-84,380-385`; `flex_layout_ext.nim:306-309` |
| P1 | `ScrollPhysics` dead — bouncing/never-scroll never reach engine | `scroll_widgets.nim:16,29,46,58`; `reconciler.nim:185-200` never copies; `virtual_list.nim:126-159` always clamps |
| P1 | No conformance coverage: undo/redo/readOnly/IME/letterSpacing/decorations absent from `spec/`; reconciler suite = 1 case | `test_utf8_text_editing_v1.json` (20 steps, no undo); `test_widget_reconciler_v1.json` |
| P2 | Focus trap excludes checkbox/radio/select/slider/switch in dialogs; nested-overlay close orphans children | `overlay.nim:40-46,110-138` |
| P2 | Select mouse-only; popup clicks leak (pre-hit only called by studio app, and after `updateInteraction`) | `widgets_forms.nim:20-43,137-149`; `frame_step.nim:17,27` |
| P2 | `nkTable` dead in widget frame path; a11y slider keys corrupt range sliders | `frame_step.nim:32-45`; `a11y_tree.nim:248-268` |
| P2 | Animator pause toggle latched/broken; `composeTransform` rotation math wrong | `animator.nim:125-126,183`; `easing.nim:96-102` |
| P2 | Click-to-caret/word boundaries land mid-grapheme; partial UAX #29 (no ZWNJ/Prepend/full SpacingMark/Hangul; ZWJ over-merges) | `text_input.nim:41-57`; `text_utf8.nim:27-46,140-155` |
| P2 | No IME composition state in core contract (committed-text-only event forces undo spam) | `contracts/events.nim:66-70`; `text_input.nim:243-248` |
| P2 | Textarea ignores `readOnly`; `letterSpacing` painted but never measured; absent from schemas | `multiline_text.nim:162-249`; `i18n_types.nim:39-40`; `draw_primitives.nim:55-58` |
| P2 | i18n plural uses active locale for fallback catalog; CLDR stub list; BCP47 single-dash truncation | `i18n.nim:117-167,180` |
| P2 | BiDi misses Syriac/Thaana/Nko/Adlam etc.; simplified neutrals; O(n²) rich-text relayout per emit | `bidi.nim:22-92`; `rich_text.nim:86-204` |
| P2 | Controlled slider/select/range props ignored after first mount; range never seeded at creation | `reconciler_state.nim:68-119` |
| P2 | `Expanded` in unbounded axis = 1e9px; intrinsic ≠ laid size (`wkBakedView`, `wkDocument`, pickers) | `flex_layout.nim:77-82`; `flex_layout_ext.nim:124-146` |
| P2 | Grid aspect/spacing ignored; horizontal SingleChildScroll never scrolls; PageView incoherent; picker cells inert | `reconciler.nim:200,333-343`; `catalog_surfaces.nim:145-191` |
| P3 | Ancestor rotation ignored in motion rect; table sort restores selection by row equality; `decayFriction`≠`ballisticPosition`; Shift+Tab direction; `fitTextToWidth` min-size edge; rich-text long words never break; `split_dock` center overlap; per-frame draw-path allocs despite header claim | `animator.nim:240-250`; `widgets_table.nim:87-91`; `physics.nim:37-53`; `text_input.nim:190-204`; `i18n.nim:243-270`; `rich_text.nim:36-78`; `split_dock.nim:77-106`; `draw_builder.nim:1,11-17,222` |

### Auditor 3 — Backends (6/10)

Strengths verified: dynlib loaders nil-check every symbol and fail whole-load (`wayland_load.nim:7-79`, `gl_loader.nim:158-289` with shader logs); EM scaling, light hinting default, stem-darkening scoping + empirical probe, premultiplied borders in both renderers, clamped shadow integral mirrored GLSL/Nim, exact sRGB EOTF in software; SDL clipboard `sdlFree`, Win32 lock-failure frees, image decode 64Mpx cap + `defer` free; glyph band eviction flushes before zeroing.

| Sev | Finding | Evidence |
|---|---|---|
| P0 | Cocoa `pollEvents` hangs after first event (`until=nil` = no timeout) | `platform_cocoa.nim:96-105,140` |
| P1 | HarfBuzz init double-frees FreeType lib on malformed font | `font_harfbuzz.nim:137-162` |
| P1 | GL layer FBOs leak on reset; pool retains every resize size forever | `render_gl.nim:285,375-383`; `render_gl_layer.nim:4-31` |
| P1 | Cursor OS-resource leak per hover-kind change (SDL+X11) | `platform_sdl.nim:288-330`; `platform_x11.nim:344-365` |
| P1 | Context-creation failures swallowed (X11 discards `glXMakeCurrent`; Win32 legacy fallback; Cocoa zero nil checks) | `platform_x11.nim:152`; `platform_win32.nim:166-176`; `platform_cocoa.nim:33-55` |
| P1 | GL backdrop blur erased by following clear; software kernel differs (box vs Gaussian) | `render_gl_layer.nim:75-89`; `render_software_layer.nim:96-126` |
| P1 | sRGB probe: unconditional stdout echo + overwrites already-drawn main pass on first overlay frame | `render_gl_layer.nim:280-302`; `render_gl.nim:363-371` |
| P1 | HarfBuzz measurer/renderer divergence on ligatures (count guard in renderers only) | `font_metrics_inc.nim:137-143` vs `render_gl_text_inc.nim:17-18` |
| P1 | Wayland: no IME, no key repeat (handler discards), no DnD receive; keyboard silently dead without libxkbcommon | `platform_wayland.nim:171`; `wayland_clipboard.nim:79-82`; `wayland_load.nim:66-75` |
| P1 | Software renderer per-pixel transcendentals + 4–16MB atlas alloc/frame + SW↔GL cache-clear thrash | `render_software_layer.nim:51-126`; `render_software.nim:312-335` |
| P2 | FT-only faces can fall into stb calls on failed `stbtt_fontinfo` (suspected crash) | `font_stb.nim:267-270,339-343` |
| P2 | Hand-mirrored `FT_FaceRec`/`FT_GlyphSlotRec`; HarfBuzz LP64 offsets (gated linux/amd64, no callers) | `font_ft_hinter.nim:41-64`; `font_harfbuzz.nim:25-29,225-241` |
| P2 | FT advance loads full-hinting while raster uses light hinting → advance drift | `font_ft_hinter.nim:217,300-301` |
| P2 | Alpha-out equation not Porter-Duff (a² stored in layers → double-dimmed groups) | `render_software_layer.nim:58`; `render_gl.nim:290-295` |
| P2 | Gradient space divergence (GL linear vs SW sRGB stops); GL discards `fillRule`; nested clip radii misapplied to intersected rect | `gl_shaders.nim:328-334`; `render_software.nim:102-106`; `render_gl.nim:267-272,319-324` |
| P2 | Linear-fallback corrupts image decode; LCD dual-source on single-attachment FBO (suspected, needs probe) | `render_gl_layer.nim:139-151,17-22`; `render_gl_images.nim:46-48` |
| P2 | WASM host: shadow radius = blur (slot 9); per-corner radii/borders, letterSpacing/srcRect/tint/caps/joins/fillRule dropped; DPR captured once | `host.js:35,73-175,352,408`; `wasm_serialize.nim:37-108` |
| P2 | Fontconfig `antialias=false` parsed, never honored; settings cached forever | `font_config.nim:139-147`; `font_stb.nim:154` |
| P2 | SVG parser raises on bad hex; `black` maps to white | `svg_path.nim:27-38`; `icon_system.nim:318-329` |
| P2 | Native facade no-ops diverge by OS; Win32 no paint/IME handling; Cocoa hidden=closed; X11 `auxWin` overwrite leak; SDL drops DROPFILE/keypad | `platform_native.nim:87-214`; `platform_win32.nim:67-151`; `platform_cocoa.nim:138-139`; `platform_x11_multi.nim:40`; `platform_sdl.nim:195-240` |
| P2 | Hardcoded distro font paths/sonames; 32-bit LP64 struct assumptions in X11 ABI (suspected) | `font_system.nim:14-154`; `x11_gl_abi.nim:89-219` |
| P2 | Small leaks: Wayland failed-init libs, `runCmdCapture` process never closed, macOS icon allocs | `platform_wayland.nim:288-290`; `os_services.nim:197-215`; `icon_system.nim:265-271` |
| P3 | Icon theme resolution: uncached FS IO per call; blocking clipboard reads on UI thread (X11 ≤80ms, Wayland ≤2.5s) | `icon_system.nim:128-201`; `x11_clipboard_dnd.nim:34-45`; `wayland_clipboard.nim:149-164` |

### Auditor 4 — Extractor / CLI / WASM / CI (6/10)

Strengths verified: WS client loopback-only, `Sec-WebSocket-Accept` validation, fragmentation + interleaved ping/pong/close, 16KB/64MiB caps, CSPRNG masking, 0B–70KB round-trip tests; SHA-1 inspected correct vs FIPS 180-4 (single test vector only); ephemeral CDP port + isolated profile + defer cleanup + terminate→kill escalation + leak test; sprite inlining containment + 16MB cap + magic sniffing; audit self-tests incl. bypass regressions; golden independent pixel samples; `serve.nim` loopback-only + symlink resolution (POSIX) + traversal tests; CI honest about non-blocking Win/mac.

| Sev | Finding | Evidence |
|---|---|---|
| P1 | Validator ≪ schemas: no unknown-key check, shallow node/style/animation/image checks, no `parentId`/`imageId` cross-refs, no finite checks, empty `nodes` passes; schemas never machine-checked | `ir_validator.nim:52-322`; `ir_validator_widgets.nim:68-100` |
| P1 | `usesV2` mislabels table/form-only screens `1.0.0` (key list omits `form`/`table`) | `cdp_session.nim:295-319`; `cdp_scripts.nim:287-291` |
| P1 | WS sends ignore partial-send; timeouts per-chunk not deadlines; RFC leniency (RSV, masked server frames, binary-as-text, no UTF-8 validation) | `ws_client.nim:80-245` |
| P1 | Extractor silently omits shadow DOM, iframes, `::before/::after/::selection`, canvas bitmaps; hidden interactives fail validation wholesale; no empty-extraction warning; 2-point anchors unchecked | `cdp_scripts.nim:148,179,207-210,248`; `cdp_scripts_v2.nim:100-115`; `anchor_infer.nim:25-39` |
| P1 | Browser lifecycle: predictable profile dir, unencoded file URL (`#`/`?` break), no signal cleanup (Ctrl-C orphans Chrome), env-override silent fallthrough, macOS/Windows detection gaps, no process-group kill | `browser_detect.nim:23-167` |
| P1 | Fixture drift invisible on clean checkout (check only `if fileExists`); `golden_update` re-pins everything on any `--confirm`, auto-passed by nimble task, rewrites file minified | `drift_checks.nim:229-235`; `golden_update.nim:17,26,30`; `shapeshifter.nimble:71-72`; `ci.yml:45-52` |
| P1 | WASM ABI stride 28→36 without version bump (`SsAbiVersion=1`); host slot-9 shadow bug; host tests still 28-float | `shapeshifter_wasm.nim:22,35-60`; `host.js:35,361`; `test_host.js:40-45` |
| P2 | CDP session: positional motion join silently skipped on mismatch; unchecked JSON indexing → raw `KeyError`/possible uncatchable defect under `--panics:on`; pseudo-states only for button/text inputs | `cdp_session.nim:45-336`; `shapeshifter_cli.nim:118-120` |
| P2 | Silent JS approximations: transform-origin/rotation ignored, `matrix3d` diagonal-only, first-shadow-only, radial first-stop loss, repeating/conic null, SVG strokeWidth units, full-res image re-encode, whole-sheet abort on one bad selector | `cdp_scripts_p8.nim:43-63`; `cdp_scripts_v2.nim:26,71-147`; `cdp_scripts_p10.nim:32,151` |
| P2 | Serve: Windows symlink escape (non-POSIX returns path itself), hardcoded `/` prefixes, single-threaded slow-client stall, no `SO_REUSEADDR`, fixed-port test without `waitForExit` | `serve.nim:46-151`; `test_serve.nim:9,54-73` |
| P2 | Audit edges: `.sh` allowed anywhere (invariant-2 bypass), forbidden-ext gaps, cfg `:off` unscanned, `tools/golden_*` escapes layers, `templates/` excluded | `audit.nim:11-15,236-250`; `golden_update.nim:12` |
| P2 | Templates diverged from real extractor ( missing process-death check, leak path, terminate-only close); contracts reference is v1-only | `templates/cdp_extractor_skeleton.nim:182,250-269`; `templates/contracts_reference.nim:88-242` |
| P2 | CLI: cwd-coupled `check/build` paths, undocumented exit 2, no `--version`, ignored extra args, space-form `--browser` rejected | `shapeshifter_cli.nim:122-240`; `extractor_main.nim:77-79` |
| P2 | Untrusted-HTML posture: JS on + `--allow-file-access-from-files`, lexical-only sprite containment (symlink escape), uncapped `data:` URIs, silent `--no-sandbox` | `browser_detect.nim:138-152`; `cdp_session.nim:148-167` |
| P2 | Supply chain: unpinned choosenim `curl|sh`, floating `actions/checkout@v4`, unpinned apt/clang, sysroot cache early-return staleness, shell-interpolated clang probe, no vendor hash manifest, `stb_image` LICENSE missing | `ci.yml:30-97`; `wasm_build.nim:41-100`; `shapeshifter.nimble:92-93` |
| P3 | Schema drift: multi-target descriptions vs ADR-007; draw-v2 schema lacks layerPush/layerPop; scene2d/3d bare `object`; `splitRatio` min mismatch | `ir_schema_v1.json:5`; `draw_cmd_schema_v2.json:105-218`; `ir_schema_v2.json:614-618` |

### Auditor 5 — Apps / docs / tests / UX (6/10)

Strengths verified: Tier-0 visual defects genuinely fixed in code (see §3 TRUE list); perfect locale key parity; committed fixtures for clean-checkout compile; plain-language CLI errors incl. `FutureTargetGuide` (`shapeshifter_cli.nim:78-174`); negative IR tests exist (`test_ir_and_anchor.nim:110-134`).

| Sev | Finding | Evidence |
|---|---|---|
| High | `audit_showcase_main` (447L) orphaned: not in nimble tasks/README/CI, never compile-checked; the only app exercising HarfBuzz/metrics diagnostics | `audit_showcase_main.nim:367-438`; `shapeshifter.nimble` check list (7 apps) |
| High | SDL vs native split: 3 mains import `platform_sdl`, others `platform_native` — "zero SDL2" README claim false for 3 of 7 | `main.nim:6`, `pipeline_main.nim`, `showcase_main.nim` vs hybrid/studio/desk/vault |
| High | Keyboard-only operation incomplete (no arrows for select/slider/list/table) | `interaction.nim:161,183`; `text_input.nim:230` |
| High | Reduced-motion/high-contrast/OS-dark detected but never applied (0 app callers) | `os_types.nim:51-52`; `os_services.nim:263-320` |
| High | Live suites excluded from gate (CDP separate `test_live`; GPU smokes manual-dispatch only) — regressions ship green | `shapeshifter.nimble` gate task; `ci.yml` live job |
| Med | Per-app bootstrap boilerplate ×8 verbatim — fixes must be edited in 8 places | every `*_main.nim` init sequence |
| Med | Locale coverage varies silently (only showcase embeds ar-SA; desk/studio embed none) | `showcase_main.nim:12-14` |
| Med | Coverage blind spots: 45/144 modules named in no test (pure `event_router`/`gesture_dispatch` among them); mock measurer discards weight/mono (diverges from real) | `mock_backends.nim:11-15` vs `font_metrics_inc.nim:130-165` |
| Med | Golden single-FB FNV hash brittleness (every blend change = blind repin risk; samples mitigate) | `conformance_golden.nim:22-32` |
| Med | Missing negative tests: empty HTML, missing locale, missing font, truncated IR (grep-absent) | — |
| Med | Fresh-clone app compile fails cryptically (`staticRead` fixture path documented only in CI); `nimble release` requires Chrome despite fixtures | all `*_main.nim`; `ci.yml:45-52` |
| Med | A11y announcement-only, vault-only; label overstates ("AT-SPI2 Live Bridge") | `a11y_linux.nim:80-89`; `vault_main.nim:77` |
| Med | `.gitignore` manual test list misses new binaries (ELF committable via `git add -A`) | `git check-ignore tests/test_audit_fixes` → NOT ignored |
| Med | Duplicated Inter fonts ×2 dirs (~1.9MB), vendor missing Regular | `assets/fonts/` ≡ `src/vendor/fonts/` (md5-verified) |
| Low | `studio/desk` read wall-clock in app layer (FPS inspector — acceptable, inconsistent); hardcoded Debian font paths in showcase; `lang.ar` asymmetry in locales; near-cap test files (447L) | `studio_main.nim:50,59`; `showcase_main.nim:20-21` |


---

# Appendix A — Previous Visual-Elegance Audit (preserved verbatim, 2026-12-13 earlier pass)

> Superseded by the deep audit above. Its Tier 0–3 defects were implemented per `PROGRESS.md`; §3 of the deep audit records which claims verified TRUE/PARTIAL/FALSE against current code. Kept for history — do not work items from here without re-verifying against §3.

# Shapeshifter Visual Elegance Audit — Closing the Gap to GTK4 & Qt6

- **Date**: 2026-12-13
- **Scope**: End-to-end visual audit across `src/contracts/`, `src/core/`, `src/widgets/`, `src/backends/`, `src/app/`, `ui/`, `tools/wasm/host/`, and `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`
- **Benchmarks**: **GTK4 / libadwaita** (GSK NGL/Vulkan, Pango, HarfBuzz, FreeType, Fontconfig, Adwaita Symbolic SVGs, Wayland/portal integration) and **Qt6** (QRhi/QPainter, HarfBuzz-NG, FreeType/DirectWrite/CoreText, QPA, Fusion/Breeze/Fluent/macOS native styles)
- **Constraint Baseline**: All recommendations respect `AGENTS.md`'s 12 architecture invariants (Nim-only per ADR-007, zero runtime browser/WebView, 100% pure-Nim build toolchain, strict Layer 1–4 isolation, deterministic headless core, `nimble gate` green).

---

## Executive Summary

### What Shapeshifter Already Does Well
Shapeshifter has an unusually clean architectural foundation for a pure-Nim UI engine:
- **Zero-WebView Ship-of-Theseus isolation** (`src/contracts/` → `src/core/` → `src/widgets/` → `src/backends/`): upgrades to shaders, font rasterization, and OS windowing can be made without touching business logic or breaking headless tests.
- **Single-quad SDF rounded rectangles** with per-corner radii and per-side borders already exist in `gl_shaders.nim` and `render_software.nim`.
- **Recent Appearance Overhaul (ADR-013 / ADR-014)** introduced embedded Inter weight files (`Regular`, `Medium`, `SemiBold`, `Bold`), a 53-variant `IconKind` taxonomy, a light/dark blue tonal palette, and WCAG contrast helpers.
- **Deterministic headless conformance** (18 conformance suites + 18 unit suites) makes it safe to evolve visual primitives with golden pixel and command verification.

### Why It Still Does Not Look as Elegant as GTK4 or Qt6
Despite ADR-013, **Shapeshifter's rendered output looks noticeably rougher, flatter, and less native than GTK4 or Qt6** for **8 structural reasons**:

1. **Typography looks crowded, uneven, and fuzzy on desktop displays**: A **21%–36% scale-unit mismatch** between `stb_truetype` advances (`ascent - descent`) and FreeType rasterization (`unitsPerEm`), aggressive full X+Y autohinting instead of light hinting, grayscale-only `GL_R8` text without subpixel LCD rendering or luminance-aware gamma/stem darkening, `GL_NEAREST` integer pixel snapping, fake jagged bitmap-sheared italics, and unwired HarfBuzz (breaking OpenType GPOS kerning, ligatures, and Arabic/complex shaping).
2. **Broken & incomplete 2D shaders and compositing**: The analytic box-shadow shader integrates across the full box height in only 8 taps (causing Venetian-blind banding and **vanishing shadows on tall cards/dialogs**), inset shadows are silently ignored, straight-alpha border/fill mixing creates dark inner halos and breaks translucent hairline borders, `cmdPath` has **zero anti-aliasing** and no caps/joins/Beziers (jaggy icons/checkmarks/arcs), and **no rounded-rect clipping, group opacity (`saveLayer`), or backdrop blur** exist.
3. **Zero smooth motion in declarative widgets**: Every hover, press, focus change, switch toggle, tab change, overlay open, and wheel scroll in `src/widgets/` **hard-snaps in 1 frame** (`reconciler.nim` never populates `InteractiveNode.transitions`, computes `hoverT` every frame without reading it, and `core/physics.nim` scroll physics has zero runtime call sites).
4. **Dead focus indicators & WCAG contrast failures**: `interaction.nim` ignores `styleFocus` for all buttons and form controls; Light Mode `accentFg` is white-on-white (`1.00:1`); `wkImage` turns color photos near-black in Light Mode; primary/danger hover states fail WCAG AA (`2.54:1`–`3.76:1`).
5. **Broken/stubbed visual polish across the widget catalog**: Indeterminate progress bars and spinners are **frozen static**; `<select>` popups still use hardcoded **legacy emerald green** with no shadow and sharp corners bleeding past rounded borders; `datePicker` buttons have **4px** of text space; `timePicker` only allows 4 hours/4 minutes; `stepper` prints ASCII `"done: "`/`"now: "`/`"todo: "`; tables use ASCII `" v"`/`" ^"` sort indicators; `textArea` has no scrollbar and scrolls text over its line-number gutter; `dialog`/`toolTip`/`bottomSheet`/`singleChildScroll`/`gridView`/`expansionTile`/`searchBar`/`selectableText` are visually broken or unwired.
6. **Icons are un-antialiased polylines and OS icon resolution barely works**: Every stroked icon inside `iconButton()`/`buttonWithIcon()` is emitted with **`strokeWidth = 0.075px`** (unscaled fraction bug in `draw_builder.nim:73`); Linux icon lookup skips all `.svg` icons (missing Adwaita/Breeze completely); macOS SF Symbols are unimplemented; Windows covers only 26/53 icons; and `src/app/icon_setup.nim` has **0 callers**.
7. **Unaligned geometry & missing baseline alignment**: `caaBaseline`/`wkBaseline` are unimplemented; toolbar controls mix heights from `25.5px` (`radio`) to `48px` (`iconButton`); `radiusMd = 12px` makes desktop controls look overly bubbly; independent `round(x)`/`round(w)` snapping causes 1px seams.
8. **Missing native desktop integration**: Zero OS dark-mode / accent-color / font-scale / reduced-motion detection; Wayland lacks `wl_output`/fractional scaling, server-side decorations, `xdg_popup`, IME, key repeat, and `wl_surface.frame` pacing; Win32 lacks DWM dark titlebars/Mica and freezes during resize; Cocoa lacks VSync and `NSTextInputClient`; **zero backends support native popup windows** (menus/tooltips clip at window edges) or right-click/middle-click/resize cursors.

---

### Top 15 Concrete Bugs Actively Degrading Visuals Today

Before adding a single new rendering feature, these **15 verified defects in existing code** actively hurt visual quality right now:

| # | Severity | Location | Exact Visual Defect |
|---|---|---|---|
| 1 | **Critical** | `src/backends/font_stb.nim:267,302-306` vs `src/backends/font_ft_hinter.nim:142` | **21%–36% font scale mismatch**: `stb_truetype` scales advances by `px / (ascent - descent)` while FreeType rasterizes at `px / unitsPerEm`. Inter (~1.21×) and Noto Sans (~1.36×) bitmaps are wider/taller than their measured advances, causing glyph crowding and box overflow. |
| 2 | **Critical** | `src/backends/font_stb.nim:308` & `font_ft_hinter.nim:185-201` | **2× HiDPI text gap bug on `.ttc` fonts**: Non-stb faces (`NotoSansCJK-Regular.ttc`, macOS `HelveticaNeue.ttc`/`Menlo.ttc`) assign physical-pixel `ftAdvanceLogical(..., pxHeight)` without dividing by `safeDpi`. |
| 3 | **Critical** | `src/backends/gl_shaders.nim:142-153` & `visual_math.nim:33-48` | **Broken 8-tap shadow integral**: Integrates `[-halfSize.y - 3σ, +halfSize.y + 3σ]` in 8 fixed steps instead of clamping to `[vLocalPos.y - 3σ, vLocalPos.y + 3σ]`. On cards/dialogs taller than ~80px, shadows band into horizontal stripes or disappear completely (`acc < 0.002`). |
| 4 | **Critical** | `src/core/draw_builder.nim:63-73` & `src/widgets/catalog_icons.nim:67,93` | **`0.075px` hair-thin button icons**: `icon_vec_a.nim:11` stores normalized `strokeWidth = 0.075` (`1.8/24`), and `draw_builder.nim:73` emits it **unscaled** (unlike `icon_draw.nim:47` which multiplies by `s`), making every stroked icon inside `iconButton()` / `buttonWithIcon()` vanish or turn sub-pixel faint. |
| 5 | **Critical** | `src/core/interaction.nim:97-129` | **Focus rings dead on all non-text widgets**: `resolveStyle` only checks `state.focusedId` for `nkTextInput`/`nkTextArea`. All `styleFocus` styles on `nkButton`, `nkCheckbox`, `nkRadio`, `nkSelect`, `nkSlider`, `nkSwitch`, `nkViewport`, `nkTable`, `nkDocument` are ignored. |
| 6 | **Critical** | `src/widgets/theme.nim:70,219,255` & `src/core/draw_builder.nim:43` | **Broken Light Theme (`1.00:1` text + near-black images)**: `defaultLightTheme().accentFg` is pure white (`#fff`) yielding invisible white-on-white `bvNav` active text; `wkImage` sets `a11yRole = "image"`, making `draw_builder.nim:43` multiply photo RGB by dark `style.textColor` (`#0f172a`). |
| 7 | **High** | `src/backends/gl_shaders.nim:88-90` & `render_software.nim:98-102` | **Dark inner border fringe & broken translucent hairlines**: `mix(bCol, vFillColor, innerMask)` in straight RGBA blends transparent fills toward `(0,0,0)` (black halo on outlined buttons/gradient borders) and punches transparent holes when borders are translucent (`rgba(255,255,255,0.12)`). |
| 8 | **High** | `src/backends/render_gl.nim:312` & `render_software.nim:294` | **Inset shadows silently dropped**: `cmdShadow.inset` is never forwarded to `emitShadow`/`rasterShadow`, rendering inset shadows as outset shadows. |
| 9 | **High** | `src/backends/font_system.nim:151` & `font_stb.nim:224,240-247` | **Tofu on bold CJK/Arabic/Symbols + accidental mixed font families**: Script fallbacks register only at weight `400`, and `findNamedFace` filters strictly on `face.weight == bucket` → weight 500/600/700 CJK/Arabic renders tofu. Meanwhile, if system Noto Sans lacks 500/600, weight 500/600 silently switches mid-screen to Inter! |
| 10 | **High** | `src/core/widgets_forms.nim:291,307,324-326` | **Frozen progress indicators & hardcoded emerald `<select>`**: Indeterminate progress stays frozen at 40% (linear) / 270° (circular); `<select>` popups hardcode legacy emerald selection (`#d1fae5` / `#064e3b`) and slate bg with zero shadow. |
| 11 | **High** | `src/core/draw_builder.nim:140-148,172-174` & `multiline_text.nim:350-405` | **Clipped text-input caret & textarea gutter overlap**: Scrolling a text input puts the `1.5px` caret outside `clipRect` (`w: contentW`); `textArea` has no scrollbar and horizontal scroll draws text right over its line-number gutter. |
| 12 | **High** | `src/core/draw_builder.nim:54-60,79-81,107-111` & `catalog_icons.nim:93` | **Misaligned & low-contrast `buttonWithIcon`**: `taCenter` adds `buttonLabelShift` *after* centering against full `contentW` (pushing text off-center right), `taRight` overlaps the icon, and icons use `theme.textMain` even on `bvPrimary`/`bvDanger` (`2.66:1` in Light Mode). |
| 13 | **High** | `src/widgets/catalog_surfaces.nim:120` & `flex_layout_ext.nim:129-131` | **4px `datePicker` buttons & `320×16` icon sizing**: Calendar cells are `36×28` with `16px` left+right button padding → `4px` text area (every day clips); `intrinsicSize()` groups `wkIcon`/`wkIconButton` with `wkListView` and returns `320×16`. |
| 14 | **Medium** | `src/core/icon_vec_a.nim:63,65`, `icon_vec_b.nim:48-51,81-88,165-169`, `icon_draw.nim:48-62` | **Broken vector icons & glyph/image icon rendering**: `ikSettings` right gear teeth use `17.4` instead of `19.4` (crooked); `ikFavorite` is a star (not a heart); `ikPhone` is a crescent arch; `iksGlyph` drops `fontRole` and left-aligns; `iksImage` tints multi-color PNGs and stretches non-square rects. |
| 15 | **Medium** | `src/app/hybrid_main.nim:62` & `hybrid_state.nim:248,253` | **60 Hz busy-spin & disabled animations in flagship hybrid app**: Unconditional `result = true` + 16ms timeout prevents idle sleep, and the 5-arg `buildFrameDrawCmds` call passes an empty `AnimatorState` (disabling all CSS transitions, overlays, and ancestor opacity propagation). |

---

## Side-by-Side Benchmark: Shapeshifter vs GTK4 (libadwaita) & Qt6

| Visual Dimension | GTK4 / libadwaita | Qt6 (Fusion / Breeze / Fluent / macOS) | Shapeshifter (Current) |
|---|---|---|---|
| **Text Shaping & BiDi** | Pango + HarfBuzz + FriBidi (GPOS kerning, ligatures, Arabic joining, Indic, combining marks) | HarfBuzz-NG + QTextLayout (full OpenType shaping, UAX #9 BiDi) | Codepoint-by-codepoint loop (`render_gl.nim:257`); `font_harfbuzz.nim` unwired & Linux-x64-only |
| **Glyph AA, Hinting & Gamma** | Light hinting (`FT_LOAD_TARGET_LIGHT`), LCD subpixel AA or grayscale + stem darkening, linear/gamma-correct blending, 4-phase subpixel X positioning | ClearType / CoreText / FreeType Light + LCD subpixel + gamma correction, subpixel positioning | Forced full X+Y autohint (`FT_LOAD_FORCE_AUTOHINT`), 8-bit `GL_R8` grayscale only, fixed `pow(cov, 0.96)`, `GL_NEAREST` integer-pixel snap, 21–36% stb/FT scale mismatch |
| **Fonts, Italics & Emoji** | Fontconfig / DirectWrite / CoreText, variable fonts, real italic faces, COLR/CBDT/SBIX color emoji | Native OS font discovery & fallback chains, variable fonts, true italics, color emoji | Hardcoded Debian/Win/Mac paths, 4 weight buckets, fake bitmap-shear italic (`0.22` row shift), 400-only fallback bug, zero color emoji |
| **2D Compositor & Effects** | GSK NGL/Vulkan: `GskRoundedClipNode`, `GskOpacityNode` (FBO), `GskBlurNode` (backdrop/layer blur), multi-shadow with cutout & inset, dithered gradients | QRhi / QPainter: rounded/path clipping, offscreen FBO layers, `MultiEffect` blur, multi-shadow, dithered gradients | Scissor-rect clip only, 0 2D FBOs, 0 `saveLayer`, 0 backdrop blur, single broken 8-tap shadow (no inset/cutout), undithered 8-stop sRGB gradients |
| **Vector Graphics & Icons** | Full anti-aliased Bezier paths (caps/joins/dashes/fill rules), active freedesktop SVG icon theme + symbolic recoloring + `@2x` | Anti-aliased QPainter/RHI MSAA paths, `QIcon::fromTheme` SVG + recoloring + native OS icons | Un-antialiased polyline triangles (no caps/joins/Beziers, no 2D MSAA), Linux `hicolor` PNG-only (skips SVGs), macOS none, Win 26/53, `0.075px` button stroke bug |
| **Design System & Color** | Libadwaita CSS tokens, tonal surfaces, dark/light/high-contrast, 1px specular highlights, 6px/12px desktop radii, WCAG-checked contrast, live OS accent | `QPalette` + native platform styles (Fluent/macOS/Breeze/Fusion), OS dark/accent/high-contrast | Single blue palette (dead `surfaceLow..Highest` tokens), 12px bubbly radii, broken Light `accentFg` (1.00:1), several AA hover failures, zero OS appearance sync |
| **Control Polish & Motion** | 150–200ms eased state transitions, animated switches/tabs/scrollbars/popovers, `:focus-visible` exterior ring, auto-hiding overlay scrollbars | Smooth hover/press/focus animations, native scrollbars, rich pickers/menus/spinners/splitters | Declarative widgets hard-snap in 1 frame (`hoverT` unused), dead `styleFocus` on forms/buttons, frozen indeterminate progress, crude stub pickers/stepper/scroll views |
| **Layout & Optical Precision** | Baseline alignment (`GtkBaselinePosition`), unified 34px control heights, device-pixel edge snapping | Baseline alignment, unified `QStyle::pixelMetric` heights, crisp 1px HiDPI hairlines | `caaBaseline` unimplemented, control heights vary 25.5px–48px, independent `round(x)`/`round(w)` 1px seams, `320×16` icon bug |
| **Windowing, HiDPI & Popups** | Full Wayland (`wp_fractional_scale_v1`, `zxdg_decoration`, `xdg_popup`, `text-input-v3`, `wl_surface.frame`), CSD headerbars, native popups, DWM dark/Mica, Cocoa Metal/vibrancy | Full QPA parity across Wayland/X11/Win32/Cocoa, native popups, IME, system dialogs, full cursor set, AT-SPI2/UIA/NSAccessibility | Wayland env-only integer scale (no SSD/popup/IME/frame-cb/repeat/DnD), Win32 bright titlebar + resize freeze, deprecated Cocoa GL (no vsync), zero native popups, 3 cursors, left-click only |

---

## 1. Typography & Text Rendering Pipeline

Typography is the single highest-signal visual differentiator of GTK4 and Qt6. Even a minimal layout looks refined when text has crisp stems, harmonious rhythm, accurate kerning, and native font fallback; conversely, no amount of palette polish hides crowded or muddy text.

### 1.1 Scale-Unit Mismatch Between `stb_truetype` and FreeType (21%–36% Distortion)
- **Evidence**:
  - `src/backends/font_stb.nim:267, 277, 302-306, 402` computes scaling via `stbttScaleForPixelHeight(info, px)`, which in `src/vendor/stb_truetype.h:2767-2771` divides by `(hhea.ascent - hhea.descent)`.
  - `src/backends/font_ft_hinter.nim:142` calls `FT_Set_Pixel_Sizes(face, 0, pxHeight)`, which scales by `pxHeight / unitsPerEm`.
- **Visual impact**: Because `(ascent - descent) / unitsPerEm` is ~1.21 for Inter and ~1.36 for Noto Sans, FreeType rasterizes bitmaps **21%–36% larger** than the advance widths and vertical metrics `stb_truetype` returns. Glyphs crowd horizontally, collide on tight tracking, and visually overflow fitted text boxes whenever `libfreetype.so.6` is present — then suddenly shrink by 18%–27% if FreeType is unavailable.
- **What is needed**: Unify on CSS `font-size` = EM height everywhere (`stbtt_ScaleForMappingEmToPixels` + FreeType `FT_Set_Pixel_Sizes`, or derive advances/metrics consistently from FreeType when FreeType is active).

### 1.2 HiDPI Double-Advance Bug on `.ttc` Font Collections
- **Evidence**: `font_stb.nim:158, 175` passes `offset = 0` to `stbttInitFont` (never calling `stbtt_GetFontOffsetForIndex`), so `.ttc` collections (`NotoSansCJK-Regular.ttc`, macOS `HelveticaNeue.ttc`, `Menlo.ttc`) get `stbOk = false`. At `font_stb.nim:308`, `ensureGlyph` then computes `advLogical += ftAdvanceLogical(eng.ftHinter, req.ftIdx, codepoint, pxHeight)` where `pxHeight = round(fontSize * safeDpi)` — **never dividing by `safeDpi`**! Meanwhile `makeTextMeasurer` (`font_stb.nim:409-410`) uses `round(fontSize)` (1×).
- **Visual impact**: On 2× HiDPI displays, CJK and macOS `.ttc` text renders with 2× wide gaps between characters while selection/caret widths stay at 1×.

### 1.3 Grayscale-Only Atlas, Forced Full Autohinting & Incorrect Gamma Blending
- **Evidence**:
  - Atlas is single-channel `GL_R8` with `GL_NEAREST` (`render_gl.nim:132, 135`). `font_ft_hinter.nim:160` rejects everything except `FT_PIXEL_MODE_GRAY`.
  - Despite the header comment claiming `"light auto-hinted"` (`font_ft_hinter.nim:1`), lines `:8-9, 145, 154` pass `FtLoadRender or FtLoadForceAutohint` (`0x24`) **without `FT_LOAD_TARGET_LIGHT` (`0x10000`)**.
  - `gl_shaders.nim:292` and `render_software.nim:245` apply a fixed `pow(rawCov, 0.96)` regardless of text color or background luminance, blended in gamma-encoded sRGB.
  - `render_gl.nim:262` snaps every glyph `penX` to integer physical pixels (`round(penX * dpiScale) / dpiScale`).
- **Why GTK4 / Qt6 look noticeably sharper**:
  1. **Light hinting (`FT_LOAD_TARGET_LIGHT`) + CFF stem darkening**: Preserves horizontal letterform proportions (matching unhinted/HarfBuzz advances) while crisping vertical baselines/x-heights, and stops bypassing FreeType's native Adobe CFF hinter on `.otf` weights.
  2. **Subpixel positioning (4-phase horizontal bins: `0.0, 0.25, 0.5, 0.75` px)**: Eliminates uneven inter-letter "jumping" at 11–16px UI sizes (requires `GL_LINEAR` or phase-keyed atlas entries).
  3. **Subpixel LCD rendering (RGB/BGR) on 1× displays** via `FT_LOAD_TARGET_LCD` + `FT_Library_SetLcdFilter` + OpenGL dual-source blending (`GL_SRC1_COLOR` / `GL_ONE_MINUS_SRC1_COLOR`), automatically switching to grayscale+subpixel positioning at ≥1.5×–2× HiDPI.
  4. **Luminance-aware gamma-correct blending (or stem darkening)**: Blending coverage in non-linear sRGB makes dark text on light surfaces look too heavy/muddy and light text on dark surfaces look thin/eroded. Proper linear-space blending (or Skia/GTK-style foreground-luminance contrast curve + CFF `no-stem-darkening=0`) delivers uniform stroke weight across both Light and Dark themes.

### 1.4 Unwired HarfBuzz Shaping, Missing Fontconfig & Fallback Bugs
- **Evidence**:
  - `src/backends/font_harfbuzz.nim` is **never imported anywhere in `src/`** (unit-tested only). Its `rasterizeHbGlyph` (`:218-223`) hardcodes Linux x86_64 FreeType 2.13 struct offsets (`:25-29`) and returns empty bitmaps on all other platforms/architectures; `pickFaceForText` (`:164-177`) picks one face for an entire string without multi-script itemization.
  - `render_gl.nim:257-269` iterates raw runes (`for rune in runes(text)`) with `stbttGetCodepointKernAdvance`. Modern OpenType GPOS kerning, ligatures (`fi`, `fl`), combining diacritics, Arabic cursive joining (broken in `showcase_main.nim`), and Indic shaping do not work at runtime.
  - `font_system.nim:14-109, 146-152` probes hardcoded Debian/Ubuntu paths instead of **Fontconfig (`libfontconfig.so.1`)**, **DirectWrite**, or **CoreText**. Fedora, Arch, NixOS, Flatpak, and custom user fonts are missed.
  - **Weight-400 fallback tofu bug**: `font_system.nim:151` registers CJK, Arabic, and Symbols fallbacks at `weight = 400` only, while `font_stb.nim:224` skips any face where `face.weight != bucket`. Any heading/button (`weight 500/600/700`) containing CJK, Arabic, or symbols renders missing-glyph tofu!
  - **Accidental mixed-family bug**: `font_stb.nim:240-247` falls back from `primaryOnly` to any family matching the weight bucket. On Linux systems with Noto Sans 400/700 only, `weight 500/600` silently switches to embedded **Inter** while `400/700` stays **Noto Sans**.

### 1.5 Italics, Variable Fonts, Color Emoji, Dead `letterSpacing` & Atlas Eviction
- **Fake jagged italics**: `NamedFace` (`font_stb.nim:56-63`) has no `isItalic` field and `font_system.nim` loads zero italic faces. Italic is synthesized by shifting bitmap rows by `int(round((bh - 1 - r) * 0.22))` (`font_stb.nim:323, 357`) without adjusting `offX` or `advanceLogical` — creating stair-stepped edges and right-side collisions.
- **No variable font axis support**: `FT_Set_Var_Design_Coordinates` is never called (critical for macOS `SFNS.ttf` and modern variable Inter/Noto/Segoe UI).
- **Zero Color Emoji**: No emoji font discovery, `GL_R8` atlas only, and `font_ft_hinter.nim:160` rejects `FT_PIXEL_MODE_BGRA` (COLR/CBDT/SBIX).
- **Dead `letterSpacing` pipeline**: `VisualStyle.letterSpacing` (`contracts/style.nim:61`) and `DrawCmd.letterSpacing` (`contracts/draw_cmd.nim:51`) are honored by renderers (`render_gl.nim:269`), **but `draw_primitives.nim:53-57` (`emitTextLine`), `ir_loader.nim:157-179`, and all core control emitters never copy `style.letterSpacing` onto `DrawCmd`**.
- **Nuclear atlas eviction**: Filling the single `2048×2048` atlas triggers a full clear (`font_stb.nim:335-337`) allocating and uploading a **4 MB zeroed buffer** (`render_gl.nim:142-146`), causing frame hitches in CJK/multi-size screens.
- **Missing vertical metrics**: Only `(ascent, descent)` are exposed (`font_stb.nim:263-270`); `capHeight`, `xHeight`, `lineGap`, `underlinePosition`, `underlineThickness`, and `strikethroughPosition` are unavailable to core layout and rendering.

---

## 2. 2D GPU & Software Rendering Pipeline, Shaders & Compositing

GTK4's GSK renderer and Qt6's SceneGraph achieve crisp, calm visual depth through mathematically sound shadows, rounded clipping, smooth anti-aliased paths, offscreen layers, and color-accurate blending. Shapeshifter's 2D pipeline currently has critical gaps in every one of these areas.

### 2.1 Broken Box-Shadow Shader & Missing Shadow Primitives
- **Broken 8-tap vertical integral (`gl_shaders.nim:142-153`, `visual_math.nim:33-48`)**:
  ```glsl
  float low = -vHalfSize.y - 3.0 * sigma;
  float high = vHalfSize.y + 3.0 * sigma;
  float stepY = (high - low) / 8.0;
  ```
  Evan Wallace's fast analytic shadow requires clamping the vertical integration window to the local Gaussian support `[max(-halfSize.y, vLocalPos.y - 3*sigma), min(halfSize.y, vLocalPos.y + 3*sigma)]` (typically 4–8 taps across *6σ*, not across the entire box height). Spanning the whole box height means on a 200px tall card with `blur = 10px` (`sigma = 5`), `stepY = 28.75px` (`5.75σ`), producing horizontal Venetian-blind stripes and completely dropping the top/bottom edge shadow (`acc < 0.002` discard).
- **Inset shadows ignored**: `cmdShadow.inset` (`contracts/draw_cmd.nim:64`) is never passed to `emitShadow` (`render_gl.nim:312`) or `rasterShadow` (`render_software.nim:294`).
- **Uniform corner radius only**: `emitShadow` (`render_gl.nim:182`) passes only `rad.topLeft`, ignoring `topRight`, `bottomRight`, `bottomLeft`.
- **No interior cutout**: Outset shadows paint behind the entire casting box, darkening semi-transparent widgets/cards from underneath (GTK4 `GskOutsetShadowNode` masks out the interior rounded rect).
- **Single shadow limit (`contracts/style.nim:72`)**: `VisualStyle.shadow` holds a single `BoxShadow` instead of `seq[BoxShadow]`. Modern libadwaita/Material/Fluent elevation layers at least 2 shadows (tight contact shadow + soft ambient shadow) plus a subtle 1px edge highlight.
- **Unshadowed core controls**: Only `nkPanel`, `nkButton`, and `nkRichText` emit `cmdShadow` (`draw_builder.nim:26`, `rich_text.nim:177`); `nkSelect` popups, `nkTextInput`, `nkTable`, `nkViewport`, and switches/sliders never emit shadows.

### 2.2 SDF Rounded Rects & Border Shader Defects
- **Straight-alpha border/fill mixing bug (`gl_shaders.nim:88-90`, `render_software.nim:98-102`)**:
  - `color = mix(bCol, vFillColor, innerMask);` operates on non-premultiplied RGBA. When `vFillColor` is transparent (`Color()`, e.g. outlined ghost buttons, focus rings, and every gradient border pass at `render_gl.nim:212`), RGB interpolates toward black `(0,0,0)`, creating a **dark inner fringe**.
  - When `bCol` is semi-transparent (e.g. `rgba(255,255,255,0.12)` — the signature subtle top/edge specular hairline on dark GTK4/macOS surfaces!), `mix` *replaces* the opaque card fill with a 12%-alpha pixel instead of alpha-compositing `bCol` **over** `vFillColor`, punching a translucent hole through the card edge!
- **Asymmetric inner-corner distortion (`gl_shaders.nim:83-84`, `render_software.nim:73-80`)**: Uses `maxB = max(top, right, bottom, left)` uniformly for all 4 `innerRad` corners instead of per-corner edge pairs `(top/left, top/right, bottom/right, bottom/left)`.
- **Hard-switched corner border color seams (`gl_shaders.nim:64-72`)**: `pickEdgeCol` switches abruptly without anti-aliasing along diagonal joins.
- **Hairline crispness at fractional DPI**: `vEdges` widths are never snapped to physical pixel multiples (`render_gl.nim:167`), causing 1px borders to blur unevenly at 1.25×/1.5× scale.
- **No CSS proportional radius normalization** (`tl + tr > w`) and no continuous squircle/superellipse option.
- **No border styles or exterior outlines**: Solid inner `border-box` only — no dashed/dotted/double borders, no `outlineWidth`/`outlineOffset` (essential for non-layout-shifting focus rings).

### 2.3 Missing Rounded Clipping (`cmdClipPush` Is Scissor-Only)
- **Evidence**: `cmdClipPush` (`contracts/draw_cmd.nim:52-53`) carries only an axis-aligned `clipRect: Rect`; `render_gl.nim:70-75` maps it strictly to `glScissor`.
- **Visual impact**: Any child drawn inside a rounded card, list, table, textarea, or dropdown popup paints sharp 90° corners right over the rounded border — directly visible on `widgets_forms.nim:336` (select popup hover/selection rows), `draw_viewport.nim:34` (virtual list row highlights), `widgets_table.nim:205` (table header), and `multiline_text.nim:352` (textarea gutter).
- **What GTK4 / Qt6 do**: Analytic rounded-rect SDF clip mask passed via uniform stack (up to N nested rounded clips) or stencil-buffer rounded clip (`GskRoundedClipNode`), guaranteeing pixel-perfect rounded containment for arbitrary children, images, and scrolled content.

### 2.4 Un-Antialiased Vector Paths & Missing Curve/Stroke Primitives
- **Evidence**:
  - `contracts/draw_cmd.nim:76-81` (`cmdPath`) and `nodes.nim:117-123` (`VectorPathOp`) support only flat polyline vertices (`points: seq[float32]`). Zero quadratic/cubic Bezier curves (`quadTo`/`cubicTo`/`arcTo`), zero stroke caps (`butt`/`round`/`square`), zero stroke joins (`miter`/`round`/`bevel`), zero dashes, and zero multi-subpath holes / `evenodd` fill rule.
  - `visual_math.nim:112-133` emits disconnected per-segment quads whose corners crack open on outside bends and double-blend on inside bends.
  - `gl_shaders.nim:310-318` (`PathFragSrc`) has **zero shader AA** (`FragColor = vColor;`), and **no platform backend enables 2D MSAA** on the default framebuffer (`platform_x11.nim:96-98`, `platform_wayland.nim:241`, `platform_win32.nim:134`, `platform_cocoa.nim:43`, `platform_sdl.nim:27`).
- **Visual impact**: Every checkmark, dropdown chevron, vector icon, circular spinner, sparkline, and squiggly underline renders with harsh 1px stair-stepped aliasing and blunt cracked strokes.

### 2.5 Missing Offscreen Layers (`saveLayer`), Backdrop Blur, Dithering & Linear Color Space
- **Zero 2D FBOs / `saveLayer` / group opacity**: `DrawCmdKind` has no `cmdLayerPush`/`cmdLayerPop`. Instead, `animator.nim:203, 218` multiplies every child's individual color alpha (`scaleAlpha`), causing **X-ray double-blending artifacts** (borders bleed through fills, nested buttons bleed through cards, disabled containers turn muddy instead of uniformly translucent).
- **Zero backdrop blur / layer blur**: No frosted glass / acrylic / popover vibrancy (`OverlaySpec.backdropColor` is a flat RGBA wash only).
- **Undithered sRGB gradients (`gl_shaders.nim:172-218`)**: Capped at 8 stops (uncapped in software renderer — GPU/CPU divergence), interpolated in straight sRGB (darkening fades to transparent), zero blue-noise/triangular dithering (causing visible 8-bit banding on dark surfaces), stretched 50% radial ellipse only (no focal point/circle/conic/repeating), and unbatched (flushes entire pipeline per gradient at `render_gl.nim:186`).
- **Color space & blend defects**: No `GL_FRAMEBUFFER_SRGB` / linear-light blending; `glBlendFunc(GlSrcAlpha, GlOneMinusSrcAlpha)` without `glBlendFuncSeparate` corrupts framebuffer alpha; `blend = 2` (`GlDstColor, GlZero` at `render_gl.nim:282`) ignores source alpha, turning transparent pixels black; mipmaps are generated in sRGB straight-alpha space (`render_gl_images.nim:44-46`), darkening and black-fringing downscaled icons/photos.
- **2D transforms lack rotation & origin (`animation_types.nim:7-11`)**: `Transform2D` has only `translateX/Y` and `scaleX/Y` (no `rotationRad`, no `skew`, no `transformOrigin`). Cannot smoothly rotate a spinner or flip a disclosure chevron, and `scaleStyleByTransform` (`easing.nim:108-124`) mutates `fontSize` every frame instead of using a GPU transform matrix.
- **Vulkan & WASM parity**: `src/backends/render_vulkan.nim` is a **111-line probe-only stub** (0 rendering code); `tools/wasm/host/host.js` has concrete visual bugs (`strokeStyle = op.fill` at `:71`, shadows ignoring radius/spread and painting solid color boxes at `:97-107`, gradients/images ignoring radii at `:127,137`, open paths calling `ctx.fill()` at `:150`).

---

## 3. Vector Icons & Image Rendering

### 3.1 Icon Pipeline Bugs & Quality Deficits
- **Button icon `0.075px` stroke bug (`draw_builder.nim:63-73`)**: `icon_vec_a.nim:11` defines `IconStrokeFraction = 0.075'f32` (`1.8 / 24`). While `icon_draw.nim:47` scales `strokeWidth: op.strokeWidth * s`, `emitPanelOrButton` (`draw_builder.nim:73`) emits `strokeWidth: op.strokeWidth` **unscaled**. Because `catalog_icons.nim:67, 93` copies those paths into `iconPaths`, **every stroked icon in `iconButton()` and `buttonWithIcon()` renders at 0.075 logical pixels**.
- **`node.icon` ignored on `nkButton`**: `nodes.nim:206` documents `icon: IconSpec` as also serving leading button icons, yet `draw_builder.nim` only inspects `svgPaths`, dropping `useCurrentColor`, `mirrorRtl`, `iksGlyph`, and `iksImage` on buttons.
- **`icon_draw.nim:48-62` defects**:
  - `iksGlyph` drops `spec.fontRole` (no font-family field on `cmdText`, so Windows Fluent/MDL2 codepoints cannot reliably select the icon font) and left-aligns instead of horizontally centering (`x: node.rect.x`).
  - `iksImage` ignores `spec.useCurrentColor: false` (multiplying full-color PNGs by `style.textColor`), ignores `mirrorRtl`, and stretches non-square rects.
- **Embedded vector icon geometry (`icon_vec_a.nim`, `icon_vec_b.nim`)**:
  - 52 icons on a 24×24 grid built strictly from sharp polylines and 12–24 segment polygons (no Beziers, no round caps/joins, no even-odd compound holes).
  - Concrete bugs: `ikSettings` (`icon_vec_a.nim:62-65`) has crooked right diagonal teeth (`x=17.4` instead of `19.4`) and a solid hub; `ikFavorite`/`ikFavoriteOutline` (`icon_vec_b.nim:48-51`) duplicate `ikStar` instead of drawing a heart; `ikPhone` (`:165-169`) is a thick crescent arch; `ikUpload` (`:88`) stem collides with its tray; `ikRefresh` (`:81-82`) arrowhead detaches from its arc; `ikUnlock` (`:71-72`) shackle sticks past its body.
  - Visual style mixes solid filled silhouettes (`ikPerson`, `ikLock`, `ikMic`, `ikPlay`) with thin 1.8px outlines (`ikHome`, `ikFolder`, `ikFile`, `ikMail`), lacking the optical consistency of **Adwaita Symbolic** (16×16 pixel-snapped silhouettes), **Lucide** (uniform 2px round-cap/join strokes), or **Qt Breeze**.
- **System icon discovery (`icon_system.nim`) & dead wiring (`src/app/icon_setup.nim`)**:
  - `src/app/icon_setup.nim` has **zero callers across `src/app/`** — even `hybrid_state.nim:44-45` bypasses it with `fallbackIconButton`.
  - On **Linux** (`icon_system.nim:108-127`), `findLinuxIconFile` searches ONLY `/usr/share/icons/hicolor/{48x48,32x32}/.../*.png` and `/usr/share/pixmaps/*.png`, **skipping all `.svg` icons** and ignoring the active icon theme (`Adwaita`, `breeze`, `Yaru`, `Papirus`), `index.theme` inheritance, `$XDG_DATA_DIRS`, symbolic recoloring, and `@2x` variants. Several mappings are semantically wrong (`ikVisibility` → `"view-fullscreen"`, all 4 star/favorite kinds → `"starred"`).
  - On **macOS** (`icon_system.nim:142-143`), SF Symbols are completely unimplemented.
  - On **Windows** (`icon_system.nim:15-47`), 27 of 53 `IconKind` variants are unmapped.

### 3.2 Image Rendering Gaps
- **`wkImage` broken in Light Mode (`reconciler.nim:268` + `draw_builder.nim:43`)**: `wkImage` sets `a11yRole = "image"`, which triggers `imgTint = scaleAlpha(style.textColor, effOpacity)`. In Light Mode (`textColor = (15,23,42)`), `ImageFragSrc` multiplies every photo pixel by `(0.06, 0.09, 0.16)`, turning color images near-black!
- **`BoxFit` completely dead**: `layout_ext_types.nim:5-12` defines `bfFill..bfScaleDown`, and `docs/13:422, 431` claims draw-time scaling landed, **but `w.fit` has zero reads anywhere in `src/`**, and `cmdImage` (`draw_cmd.nim:71-75`) has no `srcRect` UV crop. Every image stretches to `BoxFit.fill`.
- **Format & filtering limits (`image_stb.nim`, `render_gl_images.nim`, `render_software.nim`)**: PNG/JPEG/first-frame GIF only — **no SVG, WebP, AVIF, ICO, EXIF orientation, or ICC color profiles**. Software renderer uses nearest-neighbor only (`render_software.nim:178-193`); GL has no anisotropic filtering and generates mipmaps in sRGB non-premultiplied space.

---

## 4. Design System, Color Science & Theme Architecture

GTK4/libadwaita and Qt6 look cohesive because they pair **perceptually balanced tonal elevation**, **verified contrast across every state**, **restrained desktop geometry**, and **subtle surface separation** (hairline highlights in dark mode, soft shadows in light mode).

### 4.1 Token Architecture & Dead Tokens (`src/widgets/theme.nim`, `theme_ext.nim`)
- **Dead tonal elevation tokens**: `surfaceLow`, `surfaceBase`, `surfaceHigh`, `surfaceHighest` (`theme.nim:29-32, 57-58, 74-75`) are **never read anywhere in widgets or apps** and are **not parsed in `parseThemeTokensNode`** (`:91-125`). Widgets fall back to 3 flat tiers (`bgApp`, `bgSurface`, `bgElevated`).
- **Other dead tokens**: `spacingMd`, `fontSizeTitle`, `defaultTextTheme()`, and `colorSchemeFromSeed()` (`theme_ext.nim`) have **zero callers in `src/`**. `ThemeData.fontFamily` is never propagated to `VisualStyle` or `FontEngine`.
- **Missing roles**: No `onSuccess`/`onWarning`/`onInfo`/`onDanger`, no `*Container` tonal fills, no `focusRing` color/width/offset tokens, no motion duration/easing tokens, no spacing/density presets (compact / comfortable / touch), and **no High-Contrast theme**.
- **Non-perceptual seed derivation (`theme_ext.nim:26-58`)**: `colorSchemeFromSeed` uses raw RGB `mixToward` instead of perceptual **OKLCH / HCT**, producing washed-out or muddy derived roles across hues; `applyColorScheme` (`:69`) sets `bgElevated = cs.primaryContainer`, heavily tinting every elevated surface.

### 4.2 Exact WCAG Contrast Failures & State-Color Bugs
Computed directly from `theme.nim:48-80`:

| Pair / Control State | Theme | Ratio | WCAG 2.1 Requirement | Result |
| :--- | :--- | :--- | :--- | :--- |
| `bvNav` active (`accentFg` `#fff` on `bgSurface` `#fff`) (`theme.nim:70,219`) | Light | **1.00:1** | 4.5:1 (AA text) | **INVISIBLE** |
| `remapStyleForTheme` transparent hover (`theme.nim:255`) | Light | **1.00–1.05:1** | 4.5:1 (AA text) | **INVISIBLE** |
| `buttonWithIcon` icon on `bvPrimary` (`#0f172a` on `#1d4ed8`) (`catalog_icons.nim:93`) | Light | **2.66:1** | 3.0:1 (UI icon) / 4.5:1 | **FAIL** |
| `bvPrimary` hover (`#fff` on `accentHover` `#60a5fa`) (`theme.nim:52,214`) | Dark | **2.54:1** | 4.5:1 (AA) / 3.0:1 (Large) | **FAIL** |
| `bvDanger` hover (`#fff` on `dangerHover` `#f87171`) (`theme.nim:54,227`) | Dark | **2.77:1** | 4.5:1 (AA) / 3.0:1 (Large) | **FAIL** |
| `chip` selected / `accent` fill (`#fff` on `#3b82f6`) | Dark / Light | **3.68:1** | 4.5:1 (AA text) | **FAIL** |
| `bvDanger` / `badge` (`#fff` on `#ef4444`) | Dark | **3.76:1** | 4.5:1 (AA text) | **FAIL** |
| `border` on `bgSurface` / `bgElevated` / `bgApp` | Dark & Light | **1.36–1.77:1** | 3.0:1 (WCAG 1.4.11 UI) | **FAIL** (inputs/checkboxes look faint) |
| Status fills (`#fff` on `success`/`warning`) | Dark | **1.67–1.92:1** | 4.5:1 (AA text) | **FAIL** (no `on*` token) |

Additional button/state-layer design flaws:
- **`bvPrimary` (`theme.nim:213-215`)** and **`bvDanger` (`:226-228`)**: Normal and Active states use the **identical fill color** (zero press-depth feedback).
- **`bvDefault` hover (`:209`)**: Repurposes `t.border` as a solid fill instead of an alpha state layer.
- **`stateLayer()` (`theme.nim:189-198`)**: Called only twice (`catalog_icons.nim:51-52`), hardcoding `theme.bgApp` as the blend base — creating visibly mismatched hover boxes inside `bgElevated` toolbars.
- **Fragile baked-HTML reskinning (`applyThemeToScreen`, `theme.nim:230-298`)**: Channel-difference heuristics (`isSaturatedBrandFill`) overwrite green/amber/cyan status badges to `th.accent` and collapse all neutral tiers (`bgApp`/`bgSurface`/`bgElevated`) into one flat `th.bgSurface`.

### 4.3 Desktop Proportion & Aesthetic Discipline
- **Overly bubbly radii**: `radiusMd = 12px` (`theme.nim:56`) is applied to every button, text input, select, table, and calendar day cell. For comparison: **GTK4/libadwaita** uses `6px` for standard controls and `12px` for cards/windows; **Qt6 Fusion** uses `3–4px`; **Win11 Fluent** uses `4px` controls / `8px` cards; **macOS** uses `5–6px` controls.
- **Missing dark-mode surface polish**: `shadowForElevation` (`theme.nim:152-166`) uses identical black alpha shadows in dark and light mode. On dark backgrounds (`#090c12`), black drop shadows are barely legible; GTK4/libadwaita and Fluent separate dark elevated surfaces with **tonal surface steps + subtle 1px translucent top/edge highlights (`rgba(255,255,255,0.06..0.10)`) + deeper ambient contact shadows**.
- **Baked-HTML vs Widget divergence**: `ui/main.html` uses 34px buttons (13px font, `140ms` transitions), 36px inputs, and shadowed viewports, while widgets use 33.5px buttons (14px font, `0ms` snaps), 40px inputs, and 48px `iconButton`s — creating jarring seam clashes in `hybrid_main`.

---

## 5. Control Craftsmanship & Widget Catalog Fidelity

Even with perfect shaders and fonts, a toolkit looks amateur if individual widgets feel stubbed, inconsistent, or lack desktop ergonomics.

### 5.1 Core Controls (`src/core/draw_builder.nim`, `widgets_forms.nim`, `widgets_table.nim`, `multiline_text.nim`, `rich_text.nim`, `document_view.nim`, `draw_viewport.nim`, `split_dock.nim`)
- **Focus rings**: Completely absent on `nkButton`, `nkCheckbox`, `nkRadio`, `nkSelect`, `nkSlider`, `nkSwitch`, `nkViewport`, `nkTable`, `nkDocument` (`interaction.nim:97-129`). Text inputs swap interior border width `1px → 2px` instead of rendering a GTK4/Qt exterior focus ring (`outlineOffset`), and there is no `:focus-visible` distinction (keyboard vs mouse focus).
- **Checkboxes, Radios & Switches (`widgets_forms.nim:191-216, 266-285`)**:
  - Hardcoded sizes (`18×18` box, `52×28` switch), hardcoded legacy emerald fallback (`#10b981` at `:186`), hardcoded white checkmark/knob without contrast check.
  - Missing indeterminate (`[-]`) checkbox state, missing switch knob drop shadow & hover halo, `nkSwitch` ignores `style.padding.left` (`:269`).
- **Sliders & Range Sliders (`widgets_forms.nim:66-87, 217-247`)**:
  - `fillW = max(4.0, trackW * r)` (`:241`) leaves a 4px colored stub at 0%.
  - Missing thumb drop shadow, hover/drag halo, tick marks, and value bubble.
  - `updateRangeThumb` (`:77-87`) re-picks the closest thumb *every frame* instead of locking the grabbed thumb on press; keyboard only adjusts `rangeMax`.
- **Progress Bars (`widgets_forms.nim:286-311`)**:
  - Indeterminate linear is **frozen at 40%** (`:307`); indeterminate circular is **frozen at a 270° jagged 10°-step polyline arc** (`:291-300`) with no background ring track and blunt flat caps.
- **Select / Dropdown (`widgets_forms.nim:248-265, 315-342`)**:
  - Chevron never flips upward when open and ignores `padding.right`/RTL.
  - Popup hardcodes `#0f172a`/`#ffffff` background and **emerald `#064e3b`/`#d1fae5` selected row** (`:324-326`), has **no shadow**, bleeds square row highlights over rounded corners (`:329, 336`), has no selected checkmark, no scroll for long lists, and no keyboard navigation (Up/Down/Enter/Esc/type-ahead).
- **Text Inputs (`draw_builder.nim:130-176`, `text_input.nim`)**:
  - Right-scrolled caret draws at `[contentX + contentW, +1.5]`, **clipped completely invisible** (`:140-148, 172-174`).
  - Selection/caret vertical heights hardcode `node.rect.h - 10` / `- 12` instead of `lineHeight` metrics.
  - Caret & selection measurement ignores `style.monospace` (`draw_builder.nim:139,153-154`, `text_input.nim:51`).
  - Missing double/triple-click word/line select, undo/redo (`text_input.nim:190` discards `kaUndo`/`kaRedo`), password masking, clear button, and IME preedit underline.
- **Text Areas (`multiline_text.nim:337-407`)**:
  - **Zero scrollbars** (vertical or horizontal).
  - Single `cmdClipPush` covers the whole box (`:350`) so horizontally scrolled text/caret/selection **overlaps the line-number gutter**; gutter rect paints sharp corners over rounded borders and has no divider hairline.
  - Multi-line selection (`:382-388`) leaves 4px vertical gaps between lines and skips empty lines.
  - `DecorationRun` emission works (`:285-336`), but `decorations` is never populated anywhere, not preserved across widget rebuilds (`reconciler.nim:438-442`), and not adjusted on edits.
- **Rich Text & Document View (`rich_text.nim`, `document_view.nim`, `draw_builder.nim:227-252`)**:
  - `tokenizeSpans` splits on spaces, producing **disconnected pill boxes around every individual word** in `<code>foo bar</code>` and **broken underlines with gaps at every space** in `<a href>` links (`rich_text.nim:36-54, 206-225`).
  - `document_view.nim`: no link hover visual despite tracking `hover: DocLinkHit`; `dbCode` blocks have no background box/border/horizontal scroll and shift multi-span text `+3px` into neighbors (`:168, 339`); `dbTaskItem` uses text `"\u2713"` instead of a vector check; `dbBlockQuote` ignores `styles.quote.borderColor`; `dbTable` doubles interior grid lines to 2px; `dbImage` ignores `effOpacity`; scrollbar (`draw_builder.nim:240-252`) is non-interactive and vertically misaligned when `pad.top > 0`.
- **Tables & Virtual Lists (`widgets_table.nim`, `draw_viewport.nim`)**:
  - Table sort indicator appends literal ASCII `" v"` / `" ^"` (`widgets_table.nim:216`) instead of a vector chevron; no header hover, no column resize handles, no horizontal scroll, no multi-select, no keyboard navigation.
  - Virtual list supports plain single-line strings only, ignores `axisHorizontal`/`crossCount`/`scrollX`/`pageIndex`, draws row highlights behind the scrollbar and over rounded container corners, and lacks overlay auto-hiding scrollbars.
- **Split / Dock (`split_dock.nim`)**: Pure math splitter emitting **zero visual chrome** (no divider line, no drag grip, no hover highlight, no dock tabs/titlebar, no resize cursor or interaction).

### 5.2 Declarative Widget Catalog Gaps & `docs/13` §10 Matrix Drift (`src/widgets/catalog*.nim`, `navigator.nim`, `reconciler.nim`)
Several parity widgets marked landed in `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md` §10 are currently stubs or broken visually:

- **Broken / Non-functional visuals**:
  - `datePicker` (`catalog_surfaces.nim:120`): `36×28` day buttons with `16px` left+right padding leave `4px` for day labels; no weekday header row, no month navigation, no today indicator.
  - `timePicker` (`catalog_surfaces.nim:137-157`): Hardcodes only 4 hour buttons (`0, 6, 12, 18`) and 4 minute buttons (`0, 15, 30, 45`).
  - `textField` (`catalog_media.nim:20-42`, `reconciler.nim:207`): Emits a nested `nkTextInput` inside an unstyled outer `nkTextInput`, renders `errorText` in normal `textMain` instead of `theme.danger`, and loses state on rebuild.
  - `searchBar` (`catalog_chrome.nim:152-164`): Plain box with no search icon/clear button, omitted from `reconcileTextAndCheckProps` (`reconciler.nim:338-340` → wipes typed query on rebuild!).
  - `selectableText` (`catalog_media.nim:10-18`): Editable `nkTextInput` with blinking caret and no `readOnly` flag.
  - `rangeSlider` (`catalog_chrome.nim:179-195`): Omitted from `reconcileTextAndCheckProps` (loses dragged values on rebuild).
  - `singleChildScroll` (`scroll_widgets.nim`, `flex_layout_ext.nim:334`): Clamps child to parent height with `clipChildren = false`, `listItemCount = 0` → cannot scroll or clip.
  - `gridView` (`scroll_widgets.nim`): `draw_viewport.nim` never reads `crossCount` → renders a 1-column vertical string list.
  - `expansionTile` (`catalog_surfaces.nim:43-51`): No disclosure chevron, no click toggle, `retained.expanded` has 0 reads/writes in `src/`.
  - `dialog` / `bottomSheet` / `popupMenu` / `toolTip` (`navigator.nim:37-69`): None wire `OverlaySpec` (`core/overlay.nim`). `dialog` draws its title **behind** its child at `(0,0)` with no scrim or centering; `toolTip` renders text permanently behind its child; `bottomSheet` has no bottom anchoring or drag handle; `popupMenu` is a stack of bulky rounded pill buttons with no positioning, shortcuts, icons, or dismiss.
  - `wkMouseRegion` / `wkFocusScope`: `emitPanel = false` (`reconciler.nim:236-240`) drops `w.cursor` and skips `tagFocusGroup` (`:346`).
- **Crude / Unstyled widgets**:
  - `stepper` (`catalog_surfaces.nim:58-60`): Literal ASCII `"done: "` / `"now: "` / `"todo: "` text prefixes — no numbered circles, checkmarks, or vertical connectors.
  - `listTile` (`catalog_surfaces.nim:16-33`): Title and subtitle have identical font size/weight/color; emitted as non-interactive `nkPanel` (no click/hover).
  - `chip` (`catalog_chrome.nim:100-112`): Identical style across normal/hover/active/focus (0 interactive feedback), no icon or close `×`.
  - `badge` (`catalog_chrome.nim:133-140`): Standalone red pill; cannot attach/overlay onto an icon or button.
  - `appBar` (`catalog_chrome.nim:16-34`): 14px title (ignores `fontSizeTitle`), 4-sided border instead of bottom hairline, no elevation.
  - `tabBar` / `navigationBar` / `navigationRail` (`catalog_chrome.nim:36-78`): Plain rows/columns of standard buttons — no sliding active underline indicator, no icon+label stacked layout or pill selection indicator.
  - `segmented` (`catalog_chrome.nim:166-177`): Independent 12px-radius buttons placed side by side with doubled interior borders instead of joined inner edges (GTK4 `.linked`).
  - `snapshotString` (`notifier.nim:77-93`): Plain `"Loading..."` text instead of animated spinner/skeleton; error text not colored `theme.danger`.

---

## 6. Motion, Micro-Interactions & Smoothness

In GTK4/libadwaita and Qt6 (Fluent/macOS/Breeze), motion is subtle, fast (120–250ms ease-out / spring), and continuous — making controls feel physical rather than binary bitmaps.

### 6.1 Declarative Widgets Hard-Snap in 1 Frame
- `reconciler.nim:246-350` **never populates `InteractiveNode.transitions`, `animation`, or `overlay`**.
- `reconciler.nim:445-447` computes an exponential `st.hoverT` every frame on every interactive widget — **and zero code in the repository reads `hoverT`**.
- `src/widgets/animation.nim:69-74` (`currentAnimValue`) calls raw linear `tweenFloat` instead of `curveValue` (ignoring easing curves!), and `wkAnimatedContainer` (`:171`) only animates opacity (not geometry, colors, padding, radius, or shadow).
- **Ancestor opacity propagation is broken in widget apps**: `animator.nim:201-203` only cascades `ancOp` when `aIdx < animator.tracks.len`, which is empty in any app calling the 5-arg `buildFrameDrawCmds` (including `hybrid_main`).
- **Dynamic-tree track wipe**: `animator.nim:126` resets the entire `AnimatorState` whenever `screen.nodes.len` changes, killing in-flight transitions whenever a panel/item mounts or unmounts.

### 6.2 Missing Micro-Interactions & Smooth Scrolling
- **Controls that hard-snap**: Switch thumb sliding, checkbox check fill/stroke draw-in, radio dot scale, slider hover halo, tab indicator glide, overlay fade+scale entrance/exit, tooltip hover delay (350ms) + fade, and focus-ring fade-in.
- **Unwired scroll physics**: `src/core/physics.nim` and `virtual_list.nim:139-168` (`decayOverscroll`, `applyWheelScroll`) have **zero runtime call sites**. Every mouse wheel tick snaps scroll offset instantaneously in `virtual_list.nim:119`, `widgets_table.nim:117`, and `multiline_text.nim:129` — no smooth wheel interpolation, no touchpad inertial momentum, no rubber-band overscroll.
- **`animator.nim` limitations**: Lerps colors in raw sRGB uint8 space (muddy midpoints vs OKLab/linear), ignores per-corner `radii` and per-side `edgeColors`, cannot animate `borderWidth`/`gradient`, and copies/sorts `@keyframes` stops every frame (`easing.nim:156-157`).
- **Missing OS reduced-motion respect**: Zero `prefers-reduced-motion` detection across platforms.

---

## 7. Layout Geometry & Optical Alignment

Visual calm in GTK4/Qt6 comes heavily from strict optical alignment and crisp pixel grid discipline.

- **Zero baseline alignment (`caaBaseline` / `wkBaseline`)**: Both `flex_layout.nim:132, 245` and `flex_layout_ext.nim:283-290` silently fall back to `0.0` (top alignment) because `TextMeasurer` is width-only (`contracts/i18n_types.nim:39-40`). Mixed-size text, badges, icons, and buttons in a horizontal row cannot share a baseline.
- **Cap-height vs full-line-box vertical centering**: `draw_builder.nim:116` and `render_gl.nim:253` center text using `(ascent - descent)`, which visually pushes uppercase/short labels downward by ~1–2px on buttons, chips, and badges compared to cap-height centering.
- **Chaotic toolbar heights**: Across `catalog*.nim` and `flex_leaf.nim`, resting control heights are unaligned: `radio` **25.5px**, `switchCtl`/`slider` **28px**, `checkbox` **32px**, `button` **33.5px**, `select`/`textField` **34px**, `textInput`/`searchBar` **40px**, `iconButton` **48px**. Compare GTK4's unified 34px control height or Qt6's `QStyle::pixelMetric` consistency.
- **1px layout seams from independent rounding**: `flex_layout.nim` emits raw fractional floats (`33.5px`, `availMain * fw / totalFlex`), and `render_gl.nim:154-157` rounds `x` and `w` **independently** instead of snapping edges `x0 = round(x*s)/s`, `x1 = round((x+w)*s)/s` — causing 1px hairline cracks or overlaps between adjacent panels, dividers, and table cells.
- **Layout bugs directly visible on screen**:
  - `flex_layout_ext.nim:129-131`: `intrinsicSize()` returns **`320×16`** for `wkIcon` and `wkIconButton`.
  - `flex_layout_ext.nim:66-68`: `intrinsicSize()` for `wkButton` forgets the leading icon width (`iconBox + 6.0`).
  - `flex_layout.nim:322-348`: `wkStack` indexes `w.children[j]` by the filtered visible child index `j`, misplacing `wkPositioned` siblings whenever an earlier sibling has `visible == false`.
  - `flex_leaf.nim:137-150`: `wkRichText` measures single-line height only (multi-line rich text overflows/clips).
  - `flex_leaf.nim:45,69,...`: Fallback font size is `13.0px`, diverging from `ThemeData.fontSizeBase = 14.0px`.

---

## 8. Platform, Windowing, HiDPI & Native OS Integration

A widget toolkit cannot feel as elegant as GTK4 or Qt6 if its window frame, scaling, popups, IME, cursors, and dark-mode integration fight the host desktop.

### 8.1 HiDPI & Fractional Scaling Gaps
- **Wayland (`platform_wayland.nim:152, 163, 187-192, 215-218, 256`)**: Only reads env vars (`SHAPESHIFTER_SCALE`, `GDK_SCALE`, `QT_SCALE_FACTOR`), defaults to `1.0`, and crushes scale to an integer via `int32(round(scale))` on `wl_surface_set_buffer_scale`. **Never binds `wl_output` (`scale`), `wp_fractional_scale_manager_v1`, or `wp_viewporter`**, and ignores compositor `preferred_buffer_scale` (compositor bound capped at v4). On modern 125%/150%/175% Wayland laptops (GNOME/KDE), windows render either blurry upscaled 1× or oversized 2×.
- **X11 (`platform_x11.nim:62-78`)**: Reads `Xft.dpi` once at startup; zero dynamic multi-monitor DPI updates.
- **Win32 (`platform_win32.nim:33-49, 171, 180`)**: Good `PER_MONITOR_AWARE_V2` + `WM_DPICHANGED`, though uses legacy `AdjustWindowRect` instead of `AdjustWindowRectExForDpi`.

### 8.2 Zero Native Popup Windows (All 5 Backends)
- Menus, `<select>` dropdowns, context menus, popovers, and tooltips **cannot extend outside the main window rectangle** on any OS:
  - **Wayland**: `xdg_positioner` has `methodCount: 0` (`wayland_abi.nim:303`); `get_popup` unused.
  - **X11**: No `override_redirect` / `_NET_WM_WINDOW_TYPE_POPUP_MENU` / `XGrabPointer`.
  - **Win32**: `DetachedWin32Window` (`platform_win32.nim:26-31`) is unused; zero `WS_POPUP`/`WS_EX_TOOLWINDOW`.
  - **Cocoa / SDL2**: Single window only; no child `NSPanel`/`NSWindow`.

### 8.3 Window Chrome, CSD, Translucency & Smooth Resizing
- **Wayland**: No `zxdg_decoration_manager_v1` (no SSD titlebar on KDE/Sway; bare unframed box on GNOME without CSD), `xdg_surface.set_window_geometry` never called, `onToplevelCfg` (`platform_wayland.nim:147`) discards `states` (cannot adapt corners/shadows/dimming for maximized/tiled/inactive windows), no `wl_surface.frame` pacing (`eglSwapInterval(1)` stalls when occluded!).
- **Win32**: Zero `dwmapi.dll` integration — **bright white titlebar on dark apps** (no `DWMWA_USE_IMMERSIVE_DARK_MODE`), no Mica/Acrylic (`DWMWA_SYSTEMBACKDROP_TYPE`), no `DWMWA_WINDOW_CORNER_PREFERENCE`, no custom `WM_NCCALCSIZE` titlebar/snap layouts, **modal resize freeze** (no redraw during `DefWindowProc` resize loop at `platform_win32.nim:59-62`), and window control helpers in `platform_native.nim:87-146` are no-ops.
- **Cocoa**: Deprecated `NSOpenGLContext` with **VSync never enabled** (no `NSOpenGLCPSwapInterval` or `CVDisplayLink`), no `NSVisualEffectView` vibrancy, no dark-mode `NSAppearance` titlebar sync, no full-size content view / transparent titlebar, no live `windowDidResize:` repaint, and no native `NSMenu` bar.
- **X11**: No `_NET_WM_SYNC_REQUEST` (black flicker during resize), no ARGB visual selection (`fbs[0]` at `platform_x11.nim:103`), no `_GTK_FRAME_EXTENTS` / CSD support; `minimizeWindowX11` (`platform_x11_win.nim:33-35`) uses `_NET_WM_STATE_HIDDEN` instead of `XIconifyWindow`.
- **Dirty rects / power efficiency**: Zero partial damage tracking; every mouse-move pixel sets `redrawn = true` (`platform_wayland.nim:27`, `platform_x11.nim:242`, `platform_win32.nim:78`), forcing full-window `glClear` + redraws even when hover state did not change.

### 8.4 Missing System Preferences, IME, Cursors, Input & Native Services
- **Zero OS appearance / preference detection**: Never queries `org.freedesktop.portal.Settings`, `gsettings`, Windows Registry/`UISettings`/`SystemParametersInfo`, or Cocoa `NSAppearance`/`controlAccentColor`/`NSFont`. Cannot match the user's dark mode, accent color, font family/scale, reduced motion, high contrast, cursor blink rate, or double-click interval.
- **Broken/missing IME**: Zero IME on Wayland (`zwp_text_input_v3`), Win32 (`imm32.dll`), and Cocoa (`NSTextInputClient`); X11 never calls `XFilterEvent` (`platform_x11.nim:295-297`) and `syncIme` is a stub (`:323-324`); SDL2 never handles `SDL_TEXTEDITING` (`platform_sdl.nim:135-170`), so inline composition/preedit text is invisible everywhere.
- **Cursors & Mouse/Keyboard input**:
  - Only **3 cursor shapes** exist (`ckDefault`, `ckPointer`, `ckText`) — missing resize (`ew`/`ns`/`nwse`/`nesw`), `grab`/`grabbing`, `not-allowed`, `wait`, `crosshair`, `move`. Wayland `wayland_clipboard.nim:94-107` lacks a `wl_cursor_theme` fallback when `wp_cursor_shape_v1` is absent.
  - **Left mouse button only** across all 5 backends (no right-click context menus, no middle-click paste/close, no horizontal scroll wheel).
  - Wayland lacks key repeat (`platform_wayland.nim:118` discards `onKbdRepeat`) and Drag-and-Drop (`wayland_clipboard.nim:79-82`).
- **Native dialogs, menus, tray & accessibility**:
  - `os_services.nim` spawns `zenity`/`kdialog` (no XDG Desktop Portal `FileChooser`), `powershell` WinForms (no Win32 `IFileOpenDialog`), and `osascript` (no `NSOpenPanel`); menu bar & tray specs have zero OS backends.
  - `a11y_linux.nim` uses the D-Bus session bus (`dbus_bus_get(0)`) instead of AT-SPI2 and emits a custom `Announcement` signal only (no inspectable AT-SPI2/UIA/NSAccessibility tree).

---

## Prioritized Roadmap to GTK4 / Qt6 Visual Elegance

Every tier below is ordered by **visual impact per engineering cost**, keeping `nimble gate` green at every step and respecting all 12 `AGENTS.md` invariants.

### Tier 0 — Immediate Defect Fixes ("Stop the Bleeding")
*Estimated scope: small, surgical fixes; zero new ADRs required; immediate dramatic improvement on all existing apps.*

1. **Fix FreeType vs `stb_truetype` scale mismatch** (`font_stb.nim`, `font_ft_hinter.nim`): Use `stbtt_ScaleForMappingEmToPixels` (or FreeType metrics consistently when FreeType is active) AND divide `ftAdvanceLogical(..., pxHeight)` by `safeDpi` on HiDPI displays.
2. **Fix the 8-tap box-shadow vertical integral & wire `inset`** (`gl_shaders.nim`, `visual_math.nim`, `render_gl.nim`, `render_software.nim`): Clamp vertical integration strictly to `[max(-halfSize.y, vLocalPos.y - 3σ), min(halfSize.y, vLocalPos.y + 3σ)]`, pass all 4 corner radii, mask out the casting interior for outset shadows, and implement `cmd.inset`.
3. **Fix straight-alpha border/fill mixing & per-corner inner radii** (`gl_shaders.nim`, `render_software.nim`): Composite `bCol` **over** `vFillColor` in premultiplied alpha so outlined boxes lose black halos and translucent 1px dark-mode hairlines work properly; compute per-corner inner radii from each corner's two adjacent edges instead of `maxB`.
4. **Fix `0.075px` button icon strokes & `buttonWithIcon` layout/contrast** (`draw_builder.nim`, `catalog_icons.nim`, `icon_draw.nim`): Scale button `op.strokeWidth * buttonIconBox`, center the `[icon + gap + label]` unit on `taCenter`, reserve icon space on `taRight`, recolor `buttonWithIcon` using the variant's foreground color (`fg`) instead of `theme.textMain`, and stop `iksImage` from tinting when `useCurrentColor == false`.
5. **Fix Light Theme `accentFg` & `wkImage` black-tint bugs** (`theme.nim`, `draw_builder.nim`, `reconciler.nim`): Separate `onAccent` (text *on* accent fill) from `accentText` (accent-colored text on neutral surfaces, ≥4.5:1); stop tying `cmdImage` tint to `a11yRole == "image"`.
6. **Fix WCAG AA contrast failures & button active states** (`theme.nim`): Darken dark-mode `accent`/`accentHover`/`danger`/`dangerHover` (or switch `onAccent` to dark where appropriate), strengthen `border` contrast on inputs/checkboxes, and give `bvPrimary`/`bvDanger` distinct normal/hover/active fills.
7. **Restore focus rings on all focusable controls** (`interaction.nim`): Check `state.focusedId == node.id` for `nkButton`, `nkCheckbox`, `nkRadio`, `nkSelect`, `nkSlider`, `nkSwitch`, `nkViewport`, `nkTable`, `nkDocument`.
8. **Fix high-visibility control bugs**:
   - Remove hardcoded emerald select popup colors (`widgets_forms.nim:324-326`), derive from theme + add elevation shadow.
   - Fix `font_system.nim`/`font_stb.nim` weight-400 fallback tofu bug (script fallbacks match any weight) and prevent cross-family substitution between Noto Sans and Inter.
   - Fix `textInput` right-edge caret clipping (`draw_builder.nim:140-148`) + forward `style.monospace` to `measure`.
   - Fix `textArea` gutter overlap clipping (`multiline_text.nim:350`) and add vertical/horizontal scrollbars.
   - Wire `style.letterSpacing` into `emitTextLine` (`draw_primitives.nim:53-57`) and `ir_loader.nim`.
   - Fix `datePicker` cell padding (`catalog_surfaces.nim:120`), `wkIcon`/`wkIconButton` `320×16` intrinsic size (`flex_layout_ext.nim:129-131`), `wkStack` hidden-sibling index bug (`flex_layout.nim:340`), crooked `ikSettings` teeth (`icon_vec_a.nim:63,65`), and `hybrid_main` 60 Hz spin + empty animator (`hybrid_state.nim:248,253`).

### Tier 1 — Core Rendering & Typography Engine Upgrades (The "Night-and-Day" Jump)
*Requires targeted ADRs extending `DrawCmd` v3, `VisualStyle`, and `TextMeasurer` while preserving deterministic headless tests (golden tests stay pinned to embedded Inter).*

1. **Desktop-Grade Typography Engine**:
   - Switch FreeType to **light hinting (`FT_LOAD_TARGET_LIGHT`)** + enable native **Adobe CFF stem darkening** (`FT_Property_Set`).
   - Add **4-phase horizontal subpixel positioning** (and `GL_LINEAR` or phase-binned `GL_R8`) + **RGB/BGR LCD subpixel rendering** (`FT_LOAD_TARGET_LCD` + `GL_SRC1_COLOR` dual-source blending) on 1× monitors.
   - Implement **luminance-aware linear-space text blending** (consistent stroke weight on dark and light themes).
   - **Wire HarfBuzz (`font_harfbuzz.nim` refactored without hardcoded LP64 offsets) + FriBidi/UAX #9 BiDi** into the active text pipeline with per-run multi-script itemization, GPOS kerning, and ligatures.
   - Add **native OS font discovery & fallback** (`libfontconfig.so.1` on Linux, DirectWrite on Windows, CoreText on macOS), **true italic face loading** (`FT_Set_Transform` outline slant only as fallback), **variable font weight axes**, and a secondary **`GL_RGBA8` Color Emoji atlas** (`FT_PIXEL_MODE_BGRA` for COLR/CBDT/SBIX).
   - Extend `TextMeasurer` (additive contract) to return `(width, ascent, descent, capHeight, underlinePos, underlineThickness)` so layout can do true **baseline alignment** and **cap-height vertical centering**.
   - Replace nuclear full-atlas clear with **multi-page or shelf-LRU eviction**.
2. **Modern 2D Compositor (`DrawCmd` v3 + GL/Software parity)**:
   - **Rounded-rect clipping (`clipRadii` on `cmdClipPush`)**: Analytic SDF rounded clip stack in fragment shaders (or stencil clip) so scroll views, cards, tables, avatars, and popups never bleed sharp corners.
   - **Offscreen layer stack (`cmdLayerPush`/`cmdLayerPop`)**: Pooled FBOs enabling true **group opacity** (zero X-ray bleed on disabled/fading containers) and **2-pass Kawase/Gaussian backdrop blur** (frosted glass popovers, sheets, headerbars).
   - **Multi-shadow & exterior focus outline**: `shadows: seq[BoxShadow]` on `VisualStyle` + dedicated `outlineWidth`/`outlineColor`/`outlineOffset` (clean GTK4/Qt exterior focus rings without layout shift).
   - **Anti-aliased Bezier Vector Path Renderer**: Add `quadTo`/`cubicTo`/`arcTo`, `strokeCap` (`round`/`square`/`butt`), `strokeJoin` (`round`/`bevel`/`miter`), `dashArray`, and `evenodd` fill-rule to `cmdPath`; render with **4× MSAA** (or analytic distance-to-segment/curve AA in shader) so every icon, checkmark, chevron, and spinner is razor-smooth.
   - **Linear-space premultiplied compositing & dithered gradients**: Premultiplied RGBA pipeline, triangular blue-noise dithering in `GradFragSrc` (eliminating dark-mode banding), >8 stops (texture/UBO ramp), conic/focal radial gradients, and `GL_SRGB8_ALPHA8` linear-light mipmaps.
   - **2D matrix transforms & `BoxFit` image cropping**: Add `rotationRad` + `originX/Y` to `Transform2D` (spinners, flipping chevrons) and `srcRect` to `cmdImage` so `wkImage` actually implements `bfContain`/`bfCover`/`bfScaleDown`.
3. **Pure-Nim SVG Symbolic Icon Engine**:
   - Write a compact pure-Nim SVG path/shape parser (`<path d="...">`, `<circle>`, `<rect>`, `<line>`, `<polyline>`) compiling directly into Bezier `VectorPathOp`s.
   - On **Linux**: parse active icon theme from `index.theme` (`Adwaita`/`breeze`/`Yaru`) + `$XDG_DATA_DIRS`, load `-symbolic.svg` icons, and tint cleanly via `currentColor`.
   - On **macOS**: render SF Symbols via `NSImage +imageWithSystemSymbolName:` into RGBA textures (or template-tinted alpha).
   - On **Windows**: map all 53 `IconKind` variants to Segoe Fluent Icons (`SegFluentIcons.ttf`) with proper `fontRole` selection.
   - Upgrade the 52 embedded fallback icons (`icon_vec_a/b.nim`) to cohesive Lucide/Adwaita-grade round-cap/join Bezier vectors (fixing `ikSettings`, `ikFavorite`, `ikPhone`, `ikUpload`, `ikRefresh`, `ikUnlock`) and wire `src/app/icon_setup.nim` into all apps.

### Tier 2 — Design System, Widget Polish & Fluid Motion (The "Libadwaita / Qt" Feel)
1. **Desktop Design System Upgrade (`theme.nim`, `theme_ext.nim`)**:
   - Replace RGB `mixToward` with **OKLCH perceptual tonal derivation**; add **High-Contrast Dark & Light** themes; complete `onSuccess`/`onWarning`/`onInfo`/`*Container` roles.
   - Wire `surfaceLow` → `surfaceHighest` tonal elevation across cards, sidebars, toolbars, and inputs; add dark-mode **1px translucent top/edge highlights** and dual-layer elevation shadows (contact + ambient).
   - Refine desktop geometry tokens: **control radius `6px`**, **card/popover radius `10–12px`**, **dialog radius `14–16px`**, unified **32–34px desktop toolbar control height** (with `compact`/`comfortable`/`touch` density modes), full `TextTheme` ramp with size-appropriate line-heights (`1.12` display → `1.45` body) and optical `letterSpacing`.
   - Replace fragile RGB-heuristic `applyThemeToScreen` with explicit CSS custom-property token mapping so baked HTML and declarative widgets render pixel-identically.
2. **Fluid Micro-Interactions & Smooth Scrolling**:
   - Wire default **150–200ms cubic-bezier / critically-damped spring transitions** onto declarative widget nodes in `reconciler.nim` (hover/press/focus color & shadow transitions, switch thumb glide, checkbox draw-in, tab underline glide, overlay fade+scale).
   - Fix `animator.nim` to key tracks by stable `node.id` (instead of wiping all tracks when `nodes.len` changes), interpolate colors in premultiplied/OKLab space, support per-corner `radii` & `edgeColors`, and animate `nkProgress` indeterminate linear shimmer & rotating circular arc via `dt`.
   - Upgrade `wkAnimatedContainer` to interpolate size, color, padding, radius, and shadow using `curveValue`; fix ancestor opacity propagation for widget-only apps.
   - Wire `core/physics.nim` smooth wheel interpolation, touchpad inertial momentum, and overscroll into `virtual_list`, `widgets_table`, `multiline_text`, and `document_view`.
3. **Complete & Polish Every Desktop Widget**:
   - **Focus rings**: Add `:focus-visible` (show ring on keyboard Tab navigation, hide on mouse click) rendered as a smooth 2px exterior halo with 2px offset.
   - **Scrollbars**: Sleek 6px pill overlay scrollbars that expand to 10px on hover and fade smoothly when idle across `virtualList`, `table`, `textArea`, `documentView`, and `singleChildScroll`.
   - **Fix every broken/stubbed catalog widget**:
     - Wire `wkDialog`, `wkBottomSheet`, `wkPopupMenu`, `wkTooltip` through `core/overlay.nim` (backdrop scrim/blur, viewport-edge clamping/flipping, hover delay + grace period, Esc/outside-click dismiss, modal focus trap covering *all* form controls).
     - Fix `wkSingleChildScroll`, `wkGridView` (`crossCount`), horizontal `wkListView`, `wkExpansionTile` (interactive + rotating vector chevron + slide reveal), `wkTextField` (single input + red `errorText` + leading/trailing icons), `wkSearchBar` (search icon + clear button + retained state), `wkSelectableText` (`readOnly` text selection), `wkRangeSlider` (retained state + locked thumb drag).
     - Upgrade `wkStepper` (numbered circles + checkmarks + connector lines), `wkDatePicker` (weekday headers, month/year nav, today ring, crisp cell padding), `wkTimePicker` (full hour/minute spinner or clock/input), `wkSegmented` (`.linked` joined inner corners without doubled borders), `wkTabBar` (sliding bottom indicator), `wkListTile` (title/muted-subtitle hierarchy + hover/click), `wkChip` (hover/press states + icon + dismiss `×`), `wkBadge` (anchored corner overlay), `wkTable` (vector sort chevrons, column resize handles, horizontal scroll, keyboard nav), `split_dock` (1px hairline divider + hover grip + resize cursor + drag), `richText`/`documentView` (contiguous code spans, smooth link underlines, hover highlight, code-block cards).
   - **Layout optical precision**: Wire `caaBaseline`/`wkBaseline`, switch GL snapping to edge-based `(x0, x1)` device-pixel snapping, and center button/chip labels on font `capHeight`.

### Tier 3 — Native Desktop Integration ("Feels Native on Linux, Windows & macOS")
1. **Live System Preferences (`os_services` / platform backends)**:
   - **Linux**: `org.freedesktop.portal.Settings` (`org.freedesktop.appearance`: `color-scheme`, `accent-color`, `contrast`) + GTK/Qt font & text-scale settings + `prefers-reduced-motion`.
   - **Windows**: `AppsUseLightTheme`, `DwmGetColorizationColor`, `SPI_GETCLIENTAREAANIMATION`, `SPI_GETHIGHCONTRAST`, `SPI_GETNONCLIENTMETRICS` (system UI font).
   - **macOS**: `NSApp.effectiveAppearance`, `NSColor.controlAccentColor`, `NSWorkspace.accessibilityDisplayShouldReduceMotion`, `NSFont.systemFontOfSize:`.
2. **Native Popup Windows (Menus, Comboboxes, Popovers, Tooltips)**:
   - Wayland `xdg_popup` + `xdg_positioner` (with compositor constraint adjustment/flipping); X11 `override_redirect` + `_NET_WM_WINDOW_TYPE_POPUP_MENU`; Win32 `WS_POPUP | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE`; Cocoa child `NSPanel`. Allows dropdowns, menus, and tooltips to overflow window bounds cleanly like GTK4/Qt6.
3. **Wayland First-Class Parity (`platform_wayland*.nim`)**:
   - Bind `wl_output` (`scale`), `wp_fractional_scale_manager_v1` + `wp_viewporter` (crisp 125%/150%/175% HiDPI!), `zxdg_decoration_manager_v1` (SSD on KDE/Sway + optional libadwaita-style CSD HeaderBar widget on GNOME with `xdg_surface.set_window_geometry` + `states` tracking), `wl_surface.frame` pacing (replacing blocking `eglSwapInterval(1)`), `zwp_text_input_manager_v3` IME, `wl_keyboard.repeat_info` key repeat, `wl_data_device` Drag-and-Drop, and `wl_cursor_theme` fallback.
4. **Win32, macOS & X11 Native Chrome & Smoothness**:
   - **Win32**: `dwmapi.dll` (`DWMWA_USE_IMMERSIVE_DARK_MODE`, `DWMWA_WINDOW_CORNER_PREFERENCE`, `DWMWA_SYSTEMBACKDROP_TYPE` Mica/Acrylic), live redraw during `WM_SIZE`/`WM_SIZING` modal resize loop, `imm32.dll` IME candidate positioning, `AdjustWindowRectExForDpi`, `IFileOpenDialog`, implement `platform_native.nim` window maximize/minimize/fullscreen/move/resize.
   - **macOS**: Enable VSync (`NSOpenGLCPSwapInterval` / `CVDisplayLink`), live `windowDidResize:` repaint, `NSAppearance` dark titlebar sync, `NSVisualEffectView` vibrancy, `NSTextInputClient` IME + dead-key accent popup, native `NSMenu` top menu bar, `NSOpenPanel` sheets.
   - **X11**: `_NET_WM_SYNC_REQUEST` tear-free resize, `XFilterEvent` + `XNSpotLocation` IME, 32-bit ARGB visual support, `XIconifyWindow` fix.
5. **Input, Cursors & Accessibility**:
   - Expand `CursorKind` to full desktop set (~12 cursors: default, pointer, text, resize EW/NS/NWSE/NESW, grab, grabbing, not-allowed, wait, crosshair).
   - Add right-click, middle-click, and horizontal scroll wheel across all 5 backends (unlocking context menus and horizontal trackpad scrolling).
   - Replace `zenity`/`kdialog` with `org.freedesktop.portal.FileChooser`; upgrade `a11y_linux.nim` to expose a real AT-SPI2 object tree on the accessibility bus (plus Win32 UIA / macOS NSAccessibility).

### Tier 4 — Modern GPU RHI & Efficiency (Long-Term Parity)
- Replace probe-only `src/backends/render_vulkan.nim` with a real Vulkan 2D/3D backend (and Metal on macOS, eliminating deprecated `NSOpenGLContext`), sharing one `DrawCmd` v3 contract.
- Add **dirty-rect partial damage tracking** (skip full redraws on unchanged mouse motion, use `EGL_KHR_swap_buffers_with_damage` / `wl_surface.damage_buffer`) so apps match GTK4/Qt6's near-zero idle GPU/battery footprint.

---

## Architectural & Governance Notes (AGENTS.md Compliance)

- **Layer isolation preserved**: Fontconfig, HarfBuzz, FreeType LCD/stem-darkening, DWM/Wayland protocols, SVG/PNG OS icon discovery, and OpenGL FBO/shader upgrades live strictly inside `src/backends/`. Pure layout, animation, widget styling, and SVG path tessellation stay in `src/core/` and `src/widgets/`.
- **Determinism preserved**: Per ADR-013, all headless unit/conformance/golden tests remain pinned to embedded Inter + deterministic fallback icon vectors (no host font/theme/DPI dependence).
- **ADRs required before Tier 1+ contract changes** (per Invariant 12):
  - **ADR-015**: `DrawCmd` v3 & `VisualStyle` v3 extensions (`clipRadii`, `cmdLayerPush`/`cmdLayerPop` + backdrop blur, Bezier `cmdPath` + stroke caps/joins, multi-shadow `seq[BoxShadow]`, exterior `outline`, `Transform2D.rotationRad`, `cmdImage.srcRect` for `BoxFit`, `cmdText.fontRole`).
  - **ADR-016**: Extended `TextMeasurer` vertical metrics (`ascent`/`descent`/`capHeight`) + runtime HarfBuzz/FreeType Light/LCD/Emoji pipeline & Fontconfig/DirectWrite/CoreText wiring.
  - **ADR-017**: Native popup windows (`xdg_popup`/`WS_POPUP`/`NSPanel`) & live OS appearance preferences (`org.freedesktop.portal.Settings` / DWM / `NSAppearance`).
- **Pre-existing codebase housekeeping noted during audit**:
  - `src/widgets/reconciler.nim` is at `449` lines (1 line under the 450-line hard audit limit) and should be split before Tier 1/2 widget work.
  - Two files currently share the `ADR-013` number (`adr/ADR-013-monospace-slot-and-measurer-extension.md` and `adr/ADR-013-appearance-and-icons.md`).
  - `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md` §10 should be reconciled with the actual unwired/stubbed behaviors listed in §5.2 above.

---

# Re-Audit — 2026-12-13 (after the fix pass)

**Method and limits.** The three parallel re-audit subagents hit a quota limit and returned nothing. This section comes from my own targeted spot-checks of the code, not from `PROGRESS.md`. I did not re-read every file, so anything marked "unverified" still needs a closer look. `nimble gate` passes: audit 0 violations, unit tests green, conformance 18/18, WASM ABI green.

## Verified fixed (checked in code)

| Original finding | Evidence |
|---|---|
| stb/FreeType scale mismatch | `font_stb.nim:33` now imports `stbtt_ScaleForMappingEmToPixels`. The Nim name is still `stbttScaleForPixelHeight`, which is misleading and should be renamed. |
| HiDPI double advance on non-stb (`.ttc`) faces | `font_stb.nim:324` divides by `safeDpi`. |
| Forced full autohint | `font_ft_hinter.nim:13-15,145-147,217` use `FT_LOAD_TARGET_LIGHT`, with configurable normal or LCD targets. |
| Broken 8-tap shadow integral and ignored inset | `gl_shaders.nim:223-244` clamps to a 6σ window around the pixel and handles inset. |
| Straight-alpha border halo | `gl_shaders.nim:117` composites the border over the fill in premultiplied alpha. |
| Dead focus rings | `interaction.nim:78,119,128,178` implement `:focus-visible`. Mouse focus hides the ring and Tab shows it. |
| `0.075px` button icon strokes | `draw_builder.nim:98-100` scales the stroke. It uses a heuristic (`strokeWidth <= 0.5`), so a genuinely thin custom stroke would be rescaled too. |
| Light-theme `accentFg` 1.00:1, weak `border`, danger/accent AA failures | `theme.nim` has new token values (`onAccent`, `onDanger`, `onSuccess/Warning/Info`, `focusRing`, `dangerActive`, `border` 100,116,139 in dark). Tonal surface tokens are still defined. I did not recompute every ratio. |
| Bubbly radii | `radiusMd` 6, `radiusSm` 4, `radiusLg` 10, `radiusXl` 16. |
| No transitions on declarative widgets | `reconciler.nim:259` and `reconciler_state.nim:206-211` give every widget a 160 ms transition set. |
| Frozen indeterminate progress | `widgets_forms.nim:300-335` animates from elapsed time. |
| ASCII sort indicators | `widgets_table.nim:218` reserves room for a vector chevron. |
| `hybrid_main` 60 Hz busy-spin | `hybrid_main.nim:64-66` polls at 16 ms only while active, otherwise 250 ms. |
| Wayland integer-only scale | `platform_wayland.nim:235-309` binds `wp_fractional_scale_manager_v1`, `wp_viewporter` and `zxdg_decoration_manager_v1`. I did not test it live. |
| `queryOsAppearance()` | Exists at `os_services.nim:232` (see "Defined but not wired" below). |

## Partial or doubtful fixes

1. **LCD text.**
   - `render_gl_init_inc.nim:35` only checks `GL_EXT_blend_func_extended`.
   - Desktop GL 3.3 core usually exposes `GL_ARB_blend_func_extended` instead. Check both extensions, or the LCD path may silently fall back to grayscale.
   - I did not confirm which one a real Mesa/NVIDIA context exposes.
2. **HarfBuzz is almost never used.**
   - `font_metrics_inc.nim:72-93`: `shapeRun` returns nothing for RTL text. That includes Arabic, which was the main motivation.
   - It also returns nothing if any rune resolves to a named face.
   - Every app registers embedded Inter weights and system fonts, so almost all primary text resolves to named faces.
   - `enableHarfBuzz` is called only from `audit_showcase_main.nim`. The other apps default to off (`font_stb.nim:158`, `SHAPESHIFTER_HARFBUZZ == "1"`).
   - Net effect: ligatures, kerning from GPOS and Arabic shaping still don't show up in real apps.
   - `font_harfbuzz.nim:26-29` still hardcodes LP64 FreeType struct offsets, guarded to Linux amd64.
3. **Linear-light blending.** The FBO-plus-encode path depends on a one-time default-framebuffer probe. I did not verify the MSAA, Y-flip or nested-layer behaviour.
4. **`wkImage.fit` → `srcRect`.** Still not wired. A grep of `draw_builder.nim` and the reconciler finds no `.fit` or `srcRect` use. `PROGRESS.md` admits this.
5. **Color blending.** `easing.nim:76-78` still lerps colors in raw sRGB bytes.

## Defined but not wired into the shipped apps

- `queryOsAppearance()` has no caller in `src/app/`. Dark mode and accent are not followed.
- `makeTextMetricsMeasurer` and `enableHarfBuzz` appear only in `audit_showcase_main.nim`.
- `icon_setup.nim` is now used by several `*_state.nim` files, but `main`, `studio` and `desk` don't wire it. I did not confirm this fully.
- `core/physics.nim` smooth scrolling is referenced only from `virtual_list.nim`.

## Still missing (unchanged from the original audit)

- **Native popup windows.** A grep for `xdg_popup`, `WS_POPUP`, `NSPanel` and `override_redirect` returns nothing. Menus and tooltips remain in-window overlays.
- **IME.** No `imm32`, `NSTextInputClient`, `XFilterEvent` or `SDL_TEXTEDITING` handling, and no Wayland text-input.
- **Wayland.** No `wl_surface.frame` pacing, no `repeat_info` key repeat, no DnD.
- **Select dropdown keyboard navigation.** No Up/Down handling in `widgets_forms.nim`.
- **Missing text features.** No color emoji, no variable-font axes, no true italic faces (bitmap shear remains), no Fontconfig library discovery (hand-parsed config only).
- **Missing render features.** No Vulkan or Metal backend, no dirty-rect damage tracking.
- **Rotation.** `rotationRad` is only handled in `animator.nim:36` as an equality check. I did not confirm that backends apply it.
- **`datePicker`.** Day cells are still `36×28` (`catalog_surfaces.nim:146`). I did not check whether the padding fix leaves usable text width.

## New concerns from the fix pass

- **File sizes near the 450-line hard cap:** `platform_wayland.nim` (444), `document_view.nim` (434), `font_stb.nim` (427), `multiline_text.nim` (423), `widgets_forms.nim` (412).
- **ADR numbering.** Two files still share the number ADR-013.
- **Documentation drift risk.** ADR-016 says HarfBuzz is "opt-in" and LCD is "deferred". `PROGRESS.md` says both landed. Reconcile them.
- **Test-pinned renderer.** Goldens were repinned for linear blending, so any later blend change shows up as hash churn.

## Suggested next steps, by impact

1. Make HarfBuzz actually run:
   - Teach the guard to shape against the named face, or extend HarfBuzz to the named/system faces.
   - Add an RTL path.
2. Check `GL_ARB_blend_func_extended` as well as the EXT variant for LCD text.
3. Wire `queryOsAppearance()` and `makeTextMetricsMeasurer` into the shipped apps.
4. Wire `wkImage.fit` to `srcRect`.
5. Add keyboard navigation to the select dropdown.
6. Add IME on Wayland, Win32 and macOS.
7. Add native popup windows.
8. Split the files near the 450-line cap before adding features.

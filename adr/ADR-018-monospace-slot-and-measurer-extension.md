# ADR-018: Monospace Slot, Measurer Extension, and Style Flag

- **Status**: Accepted
- **Date**: 2026-12-12
- **Deciders**: foundation lane for multi-face text in one window (proportional
  UI plus a monospace editor surface; generic capability work)

## Context

The render plumbing for a second face already existed: `cmdText` carries a
`monospace: bool`, the stb engine loads an optional mono face beside the
regular/bold faces into one shared atlas keyed by `isMono`, and both
renderers forward the flag into glyph lookup. What was missing was the
measurement half: `TextMeasurer` took only size and weight, `VisualStyle`
had no mono flag, and the text-area path never set `monospace` on its
emitted commands. So caret, wrap, and click math always measured the
proportional face, and the rich/code paths measured code runs
proportionally while emitting them as monospace — a mismatch that is
invisible only while no mono face is loaded.

## Decision

1. **Contracts (additive, zero-default).** `TextMeasurer` gains a trailing
   `mono: bool = false` parameter (`src/contracts/i18n_types.nim`);
   `VisualStyle` gains `monospace: bool` (`src/contracts/style.nim`);
   `TextAreaState` gains a runtime-only `wrapCacheMono: bool`
   (`src/contracts/typography_types.nim`, beside the ADR-011 cache fields).
2. **Measurer producers thread the flag.** The stb measurer passes it to
   `facePtr`/`faceForCodepoint` (falling back to the regular face when no
   mono bytes are loaded) and suppresses the synthetic-bold extra for mono
   runs, mirroring `ensureGlyph`. The shaping measurer forwards it to its
   mono-aware shape entry point. Uniform-advance producers (headless mock,
   WASM host) accept and ignore it — correct there, since their advance is
   already face-independent. No other call site changes: existing
   three-argument calls compile unchanged via the default.
3. **Text-area core.** `style.monospace` is threaded through wrap (with the
   new cache-key bit), caret/prefix widths, click-to-caret, keyboard
   caret motion, and all four `cmdText` emission sites (golden path,
   decorated segments, gutter digits, placeholder). Gutter digits follow
   the same flag so a monospace editor keeps a stable right-aligned line
   column. `emitTextLine` forwards `style.monospace` for rendering;
   measurement sites outside the text-area path are unchanged follow-ups.
4. **Rich and document code.** Inline layout measures code tokens with
   `mono = span.code`, matching the existing `monospace: fragment.code`
   emission, and no-wrap document code blocks measure with `mono = true`,
   matching their block-level monospace emission.
5. **Widgets.** `baseVisualStyle` gains a trailing `monospace = false`
   parameter, and the `textArea()` catalog constructor applies it to all
   four styles (normal/hover/active/focus) so state changes never flip
   the face.
6. **No schema, ABI, or atlas change.** The DrawCmd field and its wire
   slot already exist; the shared atlas already keys mono glyphs.

## Consequences

- Compatibility: a defaulted proc parameter, an additive zero-default
  style field, and a runtime-only cache bit. With the default `false`
  everywhere, emitted DrawCmds are byte-identical to before — zero golden
  churn (verified by the unchanged golden suites under `nimble gate`).
- External measurer producers gain one ignored trailing bool; callers of
  `wrapTextLines`/`ensureTextAreaWrap` gain one defaulted trailing bool.
- Known limits, unchanged from the backend: bold+mono renders as the mono
  regular face, and mono glyphs share the single atlas (overflow clears
  and lazily re-rasterizes all faces). Wrapped document code blocks
  delegate to inline layout, so their spans should carry the code flag
  for mono measurement to match their block-level mono emission.

## Verification Rule

`nimble gate` green, including new headless coverage: the stb measurer's
mono fallback with no mono bytes (and synth-bold suppression), text-area
emission carrying `monospace=true` at every site with wrap-cache
separation between mono and proportional, click-to-caret through mono
advances, rich code-span measure/emit consistency, document no-wrap code
measurement, and the widget constructor setting all four styles.

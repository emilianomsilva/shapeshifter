# ADR-005: UTF-8 Rune-Indexed Text Engine and Runtime-First i18n

- **Status**: Accepted
- **Date**: 2026-12-09
- **Deciders**: shapeshifter architecture baseline

## Context

Desktop software used internationally (Portuguese, Spanish, French, German, Japanese, Arabic, etc.) fails catastrophically when text engines treat UTF-8 byte indices as character positions: Backspace slices a 2-byte character (`ç`, `ã`) in half, producing invalid UTF-8 and crashes. Similarly, baking English labels directly into compiled layouts causes severe text clipping when translated into longer languages (`"Save"` -> `"Salvar"` -> `"Speichern"`).

## Decision

1. **Rune-Indexed UTF-8 Everywhere**:
   - All text cursor indices (`caretRuneIdx`), selection anchors (`selectionAnchor`), click-to-caret indices, word boundaries, and ellipsis truncation operate exclusively on **Unicode code points (runes)** via `std/unicode` (never raw byte offsets).
   - Byte offsets are computed only at the exact string slice/insert/delete call site via `runeByteOffset(s, targetRune)`, using half-open deletion slices `s.delete(sByte ..< eByte)`.
   - All text unit tests and golden conformance vectors MUST include multi-byte strings (`"ação"`, `"coração"`, `"über"`, `"€100"`, `"日本語"`).
2. **Runtime Localization Catalogs (`locales/<bcp47>.json`)**:
   - Every visible label and placeholder supports `data-i18n` / `data-i18n-placeholder` resolved at runtime against `spec/i18n_catalog_schema_v1.json` catalogs, enabling instant live language switching without re-extracting HTML or restarting the app.
   - Deterministic 5-step lookup fallback: `activeLocale -> baseLanguage -> fallbackLocale -> htmlFallback -> rawKey`.
   - Single-pass `{param}` interpolation with `{{` / `}}` literal brace escaping (no double-substitution) and `zero` / `one` / `other` pluralization.
3. **Runtime Overflow Protection**:
   - Baked rects cannot reflow statically in MVP, so every drawn label obeys an explicit `OverflowPolicy`: `opEllipsis` (default for buttons/panels), `opClip` (default for text inputs), or `opShrinkToFit` (steps down by `0.5` px to `minFontSize`, then falls back to `opEllipsis`).
4. **Forward Compatibility for RTL & Complex Scripts**:
   - `ScreenIR` and `LocaleCatalog` include `"direction": "ltr" | "rtl"` from v1.0.0. MVP delivers full LTR UTF-8 (Latin, Latin Extended, Cyrillic, Greek) via `stb_truetype`; Phase 9 swaps `font_stb.nim` for `font_harfbuzz.nim` + Unicode UAX #9 BiDi and horizontal anchor mirroring (`x_rtl = windowWidth - (x + w)`).

## Consequences

- **Positive**:
  - Zero UTF-8 corruption bugs across Latin accents, currency symbols, and CJK characters.
  - Instant live language switching with deterministic overflow safety.
  - Clean upgrade path to Arabic/Hebrew/Devanagari without changing `src/core/` APIs.
- **Trade-offs**:
  - MVP treats each Unicode code point (rune) as one cursor step; full Unicode UAX #29 extended grapheme cluster stepping (for combined emoji ZWJ sequences) is deferred to Phase 9.

## Verification Rule

`spec/conformance/test_utf8_text_editing_v1.json` and `spec/conformance/test_i18n_v1.json` MUST pass 100% headlessly on every build.

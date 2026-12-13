# ADR-011: Single-Pass Text Wrap, Runtime Wrap Cache, and Decoration Runs

- **Status**: Accepted
- **Date**: 2026-12-12
- **Deciders**: foundation lane for text-area performance and styled-range decorations (generic capability work; no external reference implementation)

## Context

Multi-line text wrapping was quadratic in document size. The UTF-8 helpers
were absolute-from-byte-0 (`runeByteOffset`/`runeAtIndex`/`runeSlice` each
rescan the string), and the wrap loop called them per rune plus per grapheme
cluster (each cluster step itself rescanning several times). Layout was
recomputed from scratch on every frame, mouse event, and input batch, so a
~19k-line / ~470k-rune document took minutes to wrap once — orders of
magnitude over a frame budget — even though drawing only emits visible lines.
Separately, there was no contract surface for styled rune ranges
(decorations) on a text area, and `VisualLine` lived in `core/` while the
runtime state that would cache it (`TextAreaState`) lives in `contracts/`.

## Decision

1. **Single-pass grapheme cursor (`src/core/text_utf8.nim`).** A value
   cursor (byte index, rune index, regional-indicator run length) steps one
   UAX #29 cluster at a time decoding forward from its own position only.
   `nextGraphemeBoundary`, `prevGraphemeBoundary`, and `graphemeCount` are
   reimplemented on the cursor with identical boundaries (CRLF pairs,
   regional-indicator pairing by preceding run parity, Extend/ZWJ
   absorption). The absolute helpers (`runeByteOffset`, `runeAtIndex`,
   `runeSlice`) and the word-boundary helpers are unchanged; the latter
   operate on word-length spans, outside the wrap path.
2. **Single-pass `wrapTextLines` (`src/core/text_wrap.nim`, re-exported by
   `multiline_text` after a file-size split).** One
   forward scan finds logical line ends; each wrapped line steps a grapheme
   cursor from the line start, checkpointing cursor state at every segment
   boundary so no segment rescans. Semantics are preserved exactly: the
   whole-line fast path, per-cluster growth against `maxWidth`, backoff to
   the last space, at-least-one-cluster progress, and grapheme clusters
   that cross a logical line end (e.g. CRLF). Candidate strings passed to
   the measurer are byte slices of the current segment only.
3. **Cache in runtime state.** `VisualLine` moves to
   `src/contracts/typography_types.nim` (pure value type; `multiline_text`
   re-exports that module so existing imports keep working) and gains an
   `riRunBefore` field carrying the pairing state at the line start.
   `TextAreaState` gains a runtime-only wrap cache: the `VisualLine` seq
   keyed by (text byte length, 64-bit FNV-1a hash stored as two `uint32`
   halves, content width, font size, font weight, word-wrap flag).
   `ensureTextAreaWrap` recomputes only on a key mismatch, so every text
   mutation path is detected without a version counter on each edit site.
   The emitter, mouse, and input paths read the cache. This requires
   `emitTextAreaDrawCmds` to take `node: var InteractiveNode` (it mutates
   only the cache); emitted `DrawCmd`s are unchanged.
4. **Decoration runs (contracts only).** `DecorationRun` (half-open rune
   range, presence-flagged fg/bg colors, `UnderlineKind` + underline color)
   and a runtime-only `TextAreaState.decorations` field are added. Nothing
   is serialized: zero IR schema change. Segmentation/emission of decorated
   ranges is future work in a later wave; until then ranges are plain
   document rune coordinates owned by the caller, who must shift/clamp them
   on edits (the core does not rewrite them on edit/undo).

## Consequences

- Wrap is O(document) with a small constant (measured: ~19k lines in
  single-digit milliseconds in a release build locally; the debug-profile
  perf-guard test asserts < 2 s with wide margin). Steady-state frames pay
  one byte-wise hash of the text per ensure call plus cached line reads.
- Memory: the cache holds one extra copy of the wrapped line texts plus
  per-line metadata while valid; it is replaced wholesale on invalidation.
- Hash-keyed invalidation: a stale hit requires a 64-bit FNV-1a collision
  at equal byte length — negligible, and width/font key changes still force
  a rewrap. Exact string comparison was rejected to avoid retaining a
  second full copy of the document text.
- `emitTextAreaDrawCmds` signature change: in-repo callers pass lvalue
  nodes; downstream callers passing temporaries must bind to a `var` first.
- The widget reconciler's retained state does not yet carry the wrap cache
  or decorations (it already retains scroll/undo); widget-hosted text areas
  rebuild the cache on mount but still benefit from the single-pass wrap.
  Carrying them is a follow-up.
- `logicalLineSpan` now byte-scans for `'\n'`, which cannot occur inside a
  multi-byte rune in valid UTF-8; text handling throughout already assumes
  valid UTF-8.

## Verification Rule

`nimble gate` green, including the Phase 9 suite's wrap perf guard
(~19k-line generated document), grapheme-cursor equivalence checks against
`nextGraphemeBoundary`, cache hit/reuse and invalidation assertions, and
the decoration-run contract assertions. Wrap output equivalence for
existing fixtures/goldens must be unchanged (no golden regeneration).

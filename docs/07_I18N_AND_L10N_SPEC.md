# 07 - Internationalization (i18n) & Localization (l10n) Specification

`shapeshifter` treats localization as a Day-1 runtime primitive in `src/core/i18n.nim`, verified headlessly by [spec/conformance/test_i18n_v1.json](../spec/conformance/test_i18n_v1.json) and formally validated by [spec/i18n_catalog_schema_v1.json](../spec/i18n_catalog_schema_v1.json).

---

## 1. Runtime Catalog Architecture

UI screens (`ui/*.html`) declare semantic message keys (`data-i18n="nav.allItems"`, `data-i18n-placeholder="search.placeholder"`). Translation files live in `locales/<bcp47>.json` (`locales/en-US.json`, `locales/pt-BR.json`, `locales/ar-SA.json` RTL) and are embedded via `staticRead` (or loaded dynamically from disk for user-provided language packs).

Switching language at runtime sets `i18nStore.activeLocale` and calls `applyLocale(screen, i18nStore)`, which updates `node.displayText` and `node.displayPlaceholder` across all nodes in $O(N)$ microseconds and toggles RTL mirroring when the catalog direction is `rtl`; the application sets `needsRedraw = true` — **no re-extraction, no restart, no layout rebuild**.

### Catalog JSON Format (`spec/i18n_catalog_schema_v1.json`)
```json
{
  "schemaVersion": "1.0.0",
  "locale": "pt-BR",
  "displayName": "Português (Brasil)",
  "direction": "ltr",
  "messages": {
    "nav.save": "Salvar",
    "greeting": "Olá, {name}! Chaves {{literais}}.",
    "files.selected": {
      "zero": "Nenhum item selecionado",
      "one": "{count} item selecionado",
      "other": "{count} itens selecionados"
    }
  }
}
```

---

## 2. Deterministic 5-Step Resolution Chain

When resolving `key` for `(activeLocale, fallbackLocale, htmlFallback)`:

1. **Active locale exact match**: look up `key` in `catalogs[activeLocale]` (e.g., `"pt-BR"`).
2. **Base language match**: if `activeLocale` contains `"-"` (e.g., `"pt-BR"` -> `"pt"`), look up `key` in `catalogs["pt"]`.
3. **Fallback locale match**: look up `key` in `catalogs[fallbackLocale]` (typically `"en-US"`).
4. **Embedded HTML fallback**: if `htmlFallback.len > 0` (text extracted from `ui/main.html`), return `htmlFallback`.
5. **Raw key**: return `key` verbatim (never crash and never silently render an empty button).

---

## 3. Single-Pass Interpolation & Pluralization

### 3.1 `{param}` Interpolation (`interpolate`)
Scan the resolved template string strictly **left-to-right in a single pass**:
- `{{` emits literal `{`.
- `}}` emits literal `}`.
- `{name}` substitutes `params[name]` if `name` exists in `params`; otherwise preserves `{name}` verbatim.
- Because the scan is single-pass, a parameter value containing `{other}` is NEVER re-expanded (prevents template injection and unintended double-substitution).

### 3.2 Pluralization (`resolvePlural`)
Given `count: int32` and a `mkPlural` message entry:
1. If `count == 0` and `entry.hasZero` -> choose `entry.zero`.
2. Elif `abs(count) == 1` and `entry.hasOne` -> choose `entry.one`.
3. Else -> choose `entry.other`.
4. Automatically inject `("count", $count)` into `params` (if the caller did not already provide `"count"`) and run `interpolate`.

*(Phase 9 extended `Message` with optional CLDR `zero`/`one`/`two`/`few`/`many`/`other` forms (`hasZero`..`hasMany` flags) for Slavic/Arabic plural rules while keeping `zero`/`one`/`other` 100% backward-compatible. Parsing reads all six keys from `locales/*.json`.)*

---

## 4. Solving Baked-Layout Text Expansion (`OverflowPolicy`)

English strings are unusually short (`"Save"` = 4 chars, Portuguese `"Salvar"` = 6 chars, German `"Speichern"` = 9 chars, Portuguese `"Settings"` -> `"Configurações"` = 13 chars). Because MVP layouts bake button dimensions at build time, `src/core/i18n.nim` enforces three explicit runtime overflow policies via `fitTextToWidth(text, maxWidth, fontSize, fontWeight, policy, minFontSize, measure) -> (fittedText, fittedFontSize, needsClip)`:

| `OverflowPolicy` | HTML `data-overflow` | Default For | Exact Algorithm |
|---|---|---|---|
| `opEllipsis` | `"ellipsis"` | `nkButton`, `nkPanel` | If `maxWidth <= 0`: return `("", fontSize, true)`. If `measure(text, fontSize, weight) <= maxWidth`: return `(text, fontSize, false)`. If `measure("...", fontSize, weight) > maxWidth`: return `("", fontSize, true)`. Otherwise binary-search the largest UTF-8 **rune** prefix `k` in `0 .. runeLen(text)` such that `measure(prefix(k) & "...", fontSize, weight) <= maxWidth`, and return `(prefix(k) & "...", fontSize, false)`. |
| `opClip` | `"clip"` | `nkTextInput` | Return `(text, fontSize, true)`. `draw_builder` wraps `cmdText` in `cmdClipPush(contentRect)` ... `cmdClipPop`. |
| `opShrinkToFit` | `"shrink"` or `"shrinkToFit"` | Opt-in | If text fits at `fontSize`, return it unchanged. Let `floorSize = min(fontSize, minFontSize)`; if text still does not fit at `floorSize`, fall back to `opEllipsis` at `floorSize`. Otherwise binary-search the fewest 0.5px descending steps (from `fontSize` to `floorSize`) that fit and return `(text, fittedSize, false)`. |

### Authoring Rule for Translators & Non-Coders
Give buttons ~30% extra horizontal breathing room in `ui/main.html` (e.g., `padding: 0 16px; min-width: 110px;`) so Portuguese, Spanish, German, and French labels fit cleanly without triggering truncation or shrinking.

---

## 5. Bidirectional (RTL) & Complex Script Support

- **Text engine**: UTF-8 rune safety with UAX #29 grapheme clusters (`src/core/text_utf8.nim`), UAX #9 BiDi reordering and RTL bracket mirroring (`src/core/bidi.nim`, `multiline_text.nim`, `rich_text.nim`), CLDR plural categories, and runtime RTL locale switching (`locales/ar-SA.json`).
- **Fonts/shaping**: `src/backends/font_harfbuzz.nim` (HarfBuzz + FreeType) is wired through `font_metrics.nim` / `font_shape_cache.nim` (loaded via `font_stb.nim`) and `app/bootstrap.nim` (disable with `SHAPESHIFTER_HARFBUZZ=0`) with CJK/emoji fallback and variable-font/italic support; `font_stb.nim` remains the no-FreeType fallback. The WASM built-in measurer stays uniform and font-independent.
- **Runtime RTL mirroring**: when `i18nStore.activeLocale` direction is `ldRtl` and `screen.direction == ldLtr`, `applyLocale`/`resolveAnchors` mirror horizontal rects (`x_rtl = effWinW - (x + w)`) and `draw_builder` flips `taLeft <-> taRight` and mirrors directional icons without requiring separate RTL HTML templates. Screen authoring can also set `<html dir="rtl">` directly.

# shapeshifter-lucide-icons

[Lucide](https://lucide.dev) icons as native shapeshifter `IconSpec`s:
real vector paths (24×24 viewBox, stroke style) instead of shapeshifter's
built-in geometric fallback approximations.

## Install

```bash
nimble install shapeshifter
nimble install shapeshifter-lucide-icons   # once submitted to the registry;
# from this repo instead: cd pkgs/shapeshifter-lucide-icons && nimble install
```

Requires `nim >= 2.4.2` and `shapeshifter >= 0.5.3`.

## Use

```nim
import shapeshifter_lucide_icons

initLucideIcons()  # once at startup: framework fallbacks now render Lucide

let spec = lucideIconSpec("search")          # by Lucide name (60 bundled)
let gear = lucideIconForKind(ikSettings)     # by framework IconKind
for name in LucideIconNames: discard name    # full bundled name list
```

`initLucideIcons()` registers this package as shapeshifter's icon fallback
provider (`core/icon_fallback.fallbackIconProvider`), so every existing
`fallbackIcon(...)` / `fallbackIconButton(...)` widget — and any app icon
resolved through `fallbackIconSpec` — renders the Lucide path. Unmapped or
unknown names fall back to shapeshifter's built-in vectors unchanged.

## Regenerating the icon data

The SVGs in `assets/lucide/` are the source of truth (vendored from
`lucide-static`). To add, remove, or swap icons:

1. Drop/replace/remove `.svg` files in `assets/lucide/` (Lucide names,
   e.g. `arrow-right.svg`). Edit `assets/lucide/kind_map.txt` for the
   `IconKind -> Lucide name` mapping.
2. Regenerate (pure Nim, deterministic, sorted output):

   ```bash
   nim c -r tools/import_lucide.nim -- --src assets/lucide \
     --out src/lucide_data.nim --kinds assets/lucide/kind_map.txt
   ```

3. Run the package test (from the shapeshifter repo root):
   `nimble test_lucide_icons`.

Path data is preserved as `voPolyline`/`voQuad`/`voCubic` ops (arcs and
shapes flattened at import time); coordinates are normalized to `[0..1]`
and stroke width is stored as a viewBox fraction, matching shapeshifter's
built-in icon conventions (`useCurrentColor` recolors at draw time).

## License

Icons: **ISC** (Lucide) with Feather-derived icons under **MIT** — see
[`LICENSE`](LICENSE) at this package root (full upstream texts). The Nim
code in this package (resolver glue + importer tool) is MIT, see the
shapeshifter [`LICENSE`](../../LICENSE). Bundled SVGs keep their upstream
per-file license comment (`<!-- @license lucide-static ... - ISC -->`).

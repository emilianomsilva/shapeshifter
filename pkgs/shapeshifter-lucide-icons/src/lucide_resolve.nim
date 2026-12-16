## Lucide resolution + framework fallback wiring (ADR-019).
## `initLucideIcons` registers this package as shapeshifter's vector-icon
## fallback provider: every `fallbackIconSpec(kind)` (and therefore every
## `fallbackIcon` / `fallbackIconButton` widget) then renders the real
## Lucide path instead of the built-in geometric approximation. Call it once
## at app startup; harmless to call repeatedly. Without it (or without this
## package), shapeshifter's embedded fallbacks keep working unchanged.

import core/icon_fallback
import ./lucide_data

export lucide_data

proc initLucideIcons*() =
  ## Register Lucide specs as the framework icon fallback provider.
  fallbackIconProvider = lucideIconForKind

## Pure i18n catalog and backend callback contracts mirroring spec/i18n_catalog_schema_v1.json.
## Layer 1 (contracts): imports std/tables and nodes (for LayoutDirection) only.

import std/tables
import ./nodes

const
  I18nSchemaVersion* = "1.0.0" ## spec/i18n_catalog_schema_v1.json

type
  MessageKind* = enum
    mkText
    mkPlural

  Message* = object
    case kind*: MessageKind
    of mkText:
      text*: string
    of mkPlural:
      zero*: string
      one*: string
      two*: string
      few*: string
      many*: string
      other*: string
      hasZero*: bool
      hasOne*: bool
      hasTwo*: bool
      hasFew*: bool
      hasMany*: bool

  LocaleCatalog* = object
    schemaVersion*: string
    locale*: string ## BCP 47 tag, e.g. "en-US"
    displayName*: string
    direction*: LayoutDirection
    messages*: Table[string, Message]

  TextMeasurer* = proc (text: string; fontSize: float32;
                        fontWeight: int32; mono: bool = false): float32 {.closure, gcsafe, raises: [].}
    ## Returns the advance width in logical px of a single line of UTF-8 text.
    ## `mono` selects the monospace face when the measurer's engine has one;
    ## defaulted so existing 3-argument call sites keep compiling.

  TextMetrics* = object
    ## ADR-016 vertical metrics (logical px) for baseline alignment and
    ## cap-height centering; zero fields mean "unavailable" (fall back).
    width*: float32
    ascent*: float32
    descent*: float32
    capHeight*: float32
    xHeight*: float32
    lineGap*: float32
    underlinePosition*: float32
    underlineThickness*: float32

  TextMetricsMeasurer* = proc (text: string; fontSize: float32;
                              fontWeight: int32; mono: bool = false): TextMetrics {.closure, gcsafe, raises: [].}

  ClipboardOps* = object
    getText*: proc (): string {.closure, gcsafe, raises: [].}
    setText*: proc (text: string) {.closure, gcsafe, raises: [].}

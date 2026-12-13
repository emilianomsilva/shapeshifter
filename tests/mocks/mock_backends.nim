## Deterministic headless mocks for unit and cross-language conformance testing.
## Exact TextMeasurer formula: runeLen(text) * (fontSize * 0.5).

import std/unicode
import contracts/i18n_types

type
  MockClipboard* = ref object
    text*: string

proc makeMockTextMeasurer*(): TextMeasurer =
  result = proc (text: string; fontSize: float32; fontWeight: int32; mono: bool): float32 =
    discard fontWeight
    discard mono ## uniform advance already: mono and proportional agree
    result = float32(text.runeLen) * (fontSize * 0.5'f32)

proc makeMockClipboard*(initial = ""): tuple[ops: ClipboardOps, state: MockClipboard] =
  let st = MockClipboard(text: initial)
  let ops = ClipboardOps(
    getText: proc (): string = st.text,
    setText: proc (text: string) = st.text = text
  )
  result = (ops: ops, state: st)

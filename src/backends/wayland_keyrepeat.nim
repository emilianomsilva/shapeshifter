## Wayland wl_keyboard.repeat_info state machine (pure, headless-testable).
## Layer 3 (backends): std/system only.
##
## wl_keyboard.repeat_info(rate, delay) reports the compositor's preferred
## key-repeat rate in Hz (<= 0 disables repeat) and initial delay in ms.
## The platform drives this state from its poll loop.

const
  MinRepeatRateHz* = 1'i32
  MaxRepeatRateHz* = 100'i32
  MaxRepeatDelayMs* = 2000'i32

type
  WlKeyRepeatState* = object
    active*: bool
    rateHz*: int32
    delayMs*: int32
    keyCode*: uint32
    nextNs*: int64

proc repeatIntervalNs*(rateHz: int32): int64 {.inline.} =
  if rateHz <= 0: return 0
  max(1'i64, 1_000_000_000'i64 div int64(rateHz))

proc setRepeatInfo*(s: var WlKeyRepeatState; rateHz, delayMs: int32) =
  ## Records compositor repeat preferences; non-positive rate disables repeat.
  if rateHz <= 0:
    s.active = false
    s.rateHz = 0
    s.delayMs = 0
    return
  s.rateHz = clamp(rateHz, MinRepeatRateHz, MaxRepeatRateHz)
  s.delayMs = clamp(delayMs, 0'i32, MaxRepeatDelayMs)

proc startRepeat*(s: var WlKeyRepeatState; keyCode: uint32; nowNs: int64) =
  ## Starts the initial repeat delay for a held key press.
  if s.rateHz <= 0:
    s.active = false
    return
  s.active = true
  s.keyCode = keyCode
  s.nextNs = nowNs + int64(s.delayMs) * 1_000_000'i64

proc stopRepeat*(s: var WlKeyRepeatState; keyCode: uint32) =
  ## Stops repeat when the repeated key is released (0 = stop any key).
  if s.active and (keyCode == 0'u32 or s.keyCode == keyCode):
    s.active = false

proc stopAnyRepeat*(s: var WlKeyRepeatState) =
  s.active = false

proc repeatDue*(s: WlKeyRepeatState; nowNs: int64): bool {.inline.} =
  s.active and nowNs >= s.nextNs

proc advanceRepeat*(s: var WlKeyRepeatState; nowNs: int64) =
  ## Schedules the next repeat at the configured rate (skips missed ticks).
  if not s.active: return
  let interval = repeatIntervalNs(s.rateHz)
  if interval <= 0:
    s.active = false
    return
  var next = s.nextNs + interval
  if next <= nowNs: next = nowNs + interval
  s.nextNs = next

proc repeatTimeoutMs*(s: WlKeyRepeatState; nowNs: int64): int32 =
  ## Milliseconds until the next repeat; 0 if due now, -1 when inactive.
  if not s.active: return -1'i32
  let delta = s.nextNs - nowNs
  if delta <= 0: return 0'i32
  let ms = (delta + 999_999'i64) div 1_000_000'i64
  int32(min(ms, 1_000_000'i64))

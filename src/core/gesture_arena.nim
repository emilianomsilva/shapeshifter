## Deterministic Gesture Arena for competing pointer recognizers.
## Layer 2 (core): imports std/tables ONLY; fixed-width int32 pointer IDs.
##
## Arbitration rules:
## - Members join a pointer's arena in hit-test/registration order.
## - Accepting wins immediately and rejects all other members.
## - Rejecting removes the member; if closed, unheld, and 1 remains, it wins.
## - Closing + sweeping resolves undecided arenas in favor of the first member.
## - `hold` postpones sweep (e.g. double-tap waiting for a second tap); `release` sweeps.

import std/tables

type
  GestureDisposition* = enum
    gdRejected
    gdAccepted

  GestureArenaMember* = ref object
    id*: string
    onAccept*: proc (pointerId: int32) {.closure.}
    onReject*: proc (pointerId: int32) {.closure.}

  GestureArena* = ref object
    pointerId*: int32
    members*: seq[GestureArenaMember]
    isClosed*: bool
    isHeld*: bool
    hasWinner*: bool
    sweepPending*: bool

  GestureArenaEntry* = object
    arena: GestureArena
    pointerId: int32
    member: GestureArenaMember

  GestureArenaManager* = ref object
    arenas*: Table[int32, GestureArena]

proc initGestureArenaManager*(): GestureArenaManager =
  GestureArenaManager(arenas: initTable[int32, GestureArena]())

proc arenaFor(m: GestureArenaManager; pointerId: int32): GestureArena =
  if not m.arenas.hasKey(pointerId):
    m.arenas[pointerId] = GestureArena(pointerId: pointerId)
  m.arenas[pointerId]

proc add*(m: GestureArenaManager; pointerId: int32; member: GestureArenaMember): GestureArenaEntry =
  ## Registers `member` in `pointerId`'s arena.
  let arena = m.arenaFor(pointerId)
  arena.members.add(member)
  GestureArenaEntry(arena: arena, pointerId: pointerId, member: member)

proc acceptMember(m: GestureArenaMember; pointerId: int32) {.inline.} =
  if m != nil and m.onAccept != nil: m.onAccept(pointerId)

proc rejectMember(m: GestureArenaMember; pointerId: int32) {.inline.} =
  if m != nil and m.onReject != nil: m.onReject(pointerId)

proc resolve*(entry: GestureArenaEntry; disposition: GestureDisposition) =
  ## Resolves `entry` as accepted (wins immediately) or rejected (eliminated).
  let arena = entry.arena
  if arena == nil or arena.hasWinner: return
  case disposition
  of gdAccepted:
    arena.hasWinner = true
    for other in arena.members:
      if other == entry.member: acceptMember(other, arena.pointerId)
      else: rejectMember(other, arena.pointerId)
    arena.members.setLen(0)
  of gdRejected:
    for i in 0 ..< arena.members.len:
      if arena.members[i] == entry.member:
        arena.members.delete(i)
        rejectMember(entry.member, arena.pointerId)
        break
    if arena.isClosed and arena.members.len == 1 and not arena.isHeld:
      let winner = arena.members[0]
      arena.hasWinner = true
      arena.members.setLen(0)
      acceptMember(winner, arena.pointerId)

proc close*(m: GestureArenaManager; pointerId: int32) =
  ## Marks `pointerId`'s arena closed to new members after pointer-down routing.
  if m.arenas.hasKey(pointerId):
    m.arenas[pointerId].isClosed = true

proc sweep*(m: GestureArenaManager; pointerId: int32) =
  ## Resolves an unheld closed arena by accepting the first remaining member.
  if not m.arenas.hasKey(pointerId): return
  let arena = m.arenas[pointerId]
  if arena.hasWinner or not arena.isClosed: return
  if arena.isHeld:
    arena.sweepPending = true
    return
  if arena.members.len > 0:
    let winner = arena.members[0]
    arena.hasWinner = true
    for i in 1 ..< arena.members.len:
      rejectMember(arena.members[i], arena.pointerId)
    arena.members.setLen(0)
    acceptMember(winner, arena.pointerId)

proc hold*(m: GestureArenaManager; pointerId: int32) =
  ## Postpones sweep (for recognizers like double-tap).
  m.arenaFor(pointerId).isHeld = true

proc release*(m: GestureArenaManager; pointerId: int32) =
  ## Releases a hold and runs any pending sweep.
  if not m.arenas.hasKey(pointerId): return
  let arena = m.arenas[pointerId]
  arena.isHeld = false
  if arena.sweepPending:
    arena.sweepPending = false
    m.sweep(pointerId)

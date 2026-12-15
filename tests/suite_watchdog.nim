## Per-suite timeout watchdog for the sequential test runners.
## Tracks the active suite name and start time on a lightweight background
## thread; when a suite exceeds SS_SUITE_TIMEOUT_MS (default 120000, 0 disables)
## it prints a named SUITE TIMEOUT diagnostic to stderr and exits with code 124.
## Test-runner helper only: not used by the engine or shipped binaries.

import std/[locks, monotimes, os, strutils]

const
  DefaultSuiteTimeoutMs* = 120000
  WatchdogPollMs = 25
  NameCapacity = 256

type
  WatchdogThreadArg = object
  WatchdogSnapshot = tuple[running: bool; start: int64; limit: int64;
                           name: string]

var
  stateLock: Lock
  lockReady = false
  threadRunning = false
  stopRequested = false
  active = false
  startTick: int64 = 0
  limitNs: int64 = 0
  nameLen = 0
  nameBuf: array[NameCapacity, char]
  watchdogThread: Thread[WatchdogThreadArg]

proc envTimeoutMs(): int =
  result = DefaultSuiteTimeoutMs
  let raw = getEnv("SS_SUITE_TIMEOUT_MS").strip()
  if raw.len == 0:
    return
  try:
    let parsed = parseInt(raw)
    if parsed < 0:
      stderr.writeLine("SUITE WATCHDOG: negative SS_SUITE_TIMEOUT_MS='" & raw &
        "'; using default " & $DefaultSuiteTimeoutMs & "ms")
    else:
      result = parsed
  except ValueError:
    stderr.writeLine("SUITE WATCHDOG: invalid SS_SUITE_TIMEOUT_MS='" & raw &
      "'; using default " & $DefaultSuiteTimeoutMs & "ms")

proc timeoutMessage(name: string; timeoutNs, elapsedNs: int64): string =
  let shownName = if name.len > 0: name else: "<unnamed>"
  let timeoutMs = timeoutNs div 1_000_000
  let elapsedMs = (elapsedNs + 999_999) div 1_000_000
  "SUITE TIMEOUT: " & shownName & " exceeded " & $timeoutMs &
    "ms (elapsed " & $elapsedMs &
    "ms); raise SS_SUITE_TIMEOUT_MS or set 0 to disable"

proc emitTimeout(name: string; timeoutNs, elapsedNs: int64) {.noreturn.} =
  stderr.writeLine(timeoutMessage(name, timeoutNs, elapsedNs))
  stderr.flushFile()
  quit(124)

proc snapshotActive(): WatchdogSnapshot =
  acquire(stateLock)
  if active and limitNs > 0:
    result.running = true
    result.start = startTick
    result.limit = limitNs
    result.name = newString(nameLen)
    for i in 0 ..< nameLen:
      result.name[i] = nameBuf[i]
  release(stateLock)

proc snapshotIsCurrent(snap: WatchdogSnapshot): bool =
  ## Caller must hold stateLock. Guards against timing out a new suite after
  ## the snapshot was taken for the previous one.
  if not active or limitNs <= 0 or startTick != snap.start or
     limitNs != snap.limit or nameLen != snap.name.len:
    return false
  for i in 0 ..< nameLen:
    if nameBuf[i] != snap.name[i]:
      return false
  result = true

proc checkSnapshot(snap: WatchdogSnapshot) =
  if not snap.running:
    return
  let elapsed = ticks(getMonoTime()) - snap.start
  if elapsed > snap.limit:
    acquire(stateLock)
    let stillActive = snapshotIsCurrent(snap)
    if stillActive:
      active = false
    release(stateLock)
    if stillActive:
      emitTimeout(snap.name, snap.limit, elapsed)

proc watchdogWorker(arg: WatchdogThreadArg) {.thread.} =
  discard arg
  while true:
    sleep(WatchdogPollMs)
    acquire(stateLock)
    let stop = stopRequested
    release(stateLock)
    if stop:
      break
    checkSnapshot(snapshotActive())

proc watchdogInit*(timeoutMs: int = -1) =
  ## Start the watchdog thread if timeout > 0. An explicit non-negative
  ## timeoutMs overrides SS_SUITE_TIMEOUT_MS; 0 disables the watchdog.
  let ms = if timeoutMs >= 0: timeoutMs else: envTimeoutMs()
  if not lockReady:
    initLock(stateLock)
    lockReady = true
  var spawn = false
  acquire(stateLock)
  limitNs = if ms > 0: int64(ms) * 1_000_000 else: 0
  active = false
  stopRequested = false
  if ms > 0 and not threadRunning:
    spawn = true
  release(stateLock)
  if spawn:
    createThread(watchdogThread, watchdogWorker, WatchdogThreadArg())
    threadRunning = true

proc watchdogBegin*(suiteName: string) =
  ## Mark the start of a named suite; the watchdog measures from this point.
  if not lockReady:
    return
  acquire(stateLock)
  if limitNs <= 0:
    release(stateLock)
    return
  active = false
  nameLen = min(suiteName.len, NameCapacity - 1)
  for i in 0 ..< nameLen:
    nameBuf[i] = suiteName[i]
  startTick = ticks(getMonoTime())
  active = true
  release(stateLock)

proc watchdogEnd*() =
  ## Mark the current suite as finished so it cannot trip the watchdog.
  if not lockReady:
    return
  acquire(stateLock)
  active = false
  release(stateLock)

proc watchdogCheck*() =
  ## Synchronously check the active suite against the configured limit.
  if not lockReady:
    return
  checkSnapshot(snapshotActive())

proc watchdogShutdown*() =
  ## Request thread exit and join it; safe to call when no thread started.
  if not lockReady:
    return
  acquire(stateLock)
  stopRequested = true
  active = false
  release(stateLock)
  if threadRunning:
    joinThread(watchdogThread)
    threadRunning = false

template withSuiteWatchdog*(name: string, body: untyped) =
  ## Run `body` as a watchdog-tracked suite named `name`.
  watchdogBegin(name)
  try:
    body
  finally:
    watchdogEnd()

when isMainModule:
  import std/[osproc, streams]

  const
    SelfTestTimeoutMs = 50
    SelfTestSleepMs = 500

  proc runChild(mode, envTimeout: string): tuple[code: int; output: string] =
    if envTimeout.len > 0:
      putEnv("SS_SUITE_TIMEOUT_MS", envTimeout)
    else:
      delEnv("SS_SUITE_TIMEOUT_MS")
    var p = startProcess(getAppFilename(), args = @[mode],
                         options = {poStdErrToStdOut})
    try:
      let code = p.waitForExit(5000)
      result = (code, p.outputStream.readAll())
    finally:
      p.close()

  proc runSelfTest() =
    let byOverride = runChild("--self-test-child-timeout", "")
    echo "override timeout child: exit=", byOverride.code,
         " output=", byOverride.output.strip()
    doAssert byOverride.code == 124
    doAssert ("SUITE TIMEOUT: self_test_timeout exceeded " &
              $SelfTestTimeoutMs & "ms") in byOverride.output

    let byEnv = runChild("--self-test-child-env-timeout",
                         $SelfTestTimeoutMs)
    echo "env timeout child: exit=", byEnv.code,
         " output=", byEnv.output.strip()
    doAssert byEnv.code == 124
    doAssert ("SUITE TIMEOUT: self_test_env_timeout exceeded " &
              $SelfTestTimeoutMs & "ms") in byEnv.output

    let healthy = runChild("--self-test-child-healthy", "5000")
    echo "healthy child: exit=", healthy.code,
         " output=", healthy.output.strip()
    doAssert healthy.code == 0
    doAssert "healthy path ok" in healthy.output

    let disabled = runChild("--self-test-child-disabled", "0")
    echo "disabled child: exit=", disabled.code,
         " output=", disabled.output.strip()
    doAssert disabled.code == 0
    doAssert "disabled path ok" in disabled.output

    let stale = runChild("--self-test-child-stale-snapshot", "")
    echo "stale snapshot child: exit=", stale.code,
         " output=", stale.output.strip()
    doAssert stale.code == 0
    doAssert "stale snapshot ignored" in stale.output

    echo "suite_watchdog self-test passed."

  proc main() =
    var params = commandLineParams()
    if params.len > 0 and params[0] == "--":
      params.delete(0)
    if params.len == 0 or params[0] == "--self-test":
      runSelfTest()
    elif params[0] == "--self-test-child-timeout":
      delEnv("SS_SUITE_TIMEOUT_MS")
      watchdogInit(SelfTestTimeoutMs)
      watchdogBegin("self_test_timeout")
      sleep(SelfTestSleepMs)
      watchdogEnd()
      echo "ERROR: override timeout was not enforced"
      quit(1)
    elif params[0] == "--self-test-child-env-timeout":
      watchdogInit()
      watchdogBegin("self_test_env_timeout")
      sleep(SelfTestSleepMs)
      watchdogEnd()
      echo "ERROR: env timeout was not enforced"
      quit(1)
    elif params[0] == "--self-test-child-healthy":
      watchdogInit()
      withSuiteWatchdog("self_test_healthy"):
        watchdogCheck()
        sleep(20)
      watchdogShutdown()
      echo "healthy path ok"
    elif params[0] == "--self-test-child-disabled":
      watchdogInit()
      withSuiteWatchdog("self_test_disabled"):
        watchdogCheck()
        sleep(50)
      watchdogShutdown()
      echo "disabled path ok"
    elif params[0] == "--self-test-child-stale-snapshot":
      delEnv("SS_SUITE_TIMEOUT_MS")
      watchdogInit(60000)
      watchdogBegin("old_suite")
      var stale = snapshotActive()
      watchdogEnd()
      watchdogBegin("new_suite")
      stale.start = ticks(getMonoTime()) - 120_000_000_000'i64
      checkSnapshot(stale)
      watchdogEnd()
      watchdogShutdown()
      echo "stale snapshot ignored"
    else:
      stderr.writeLine("usage: suite_watchdog [--self-test]")
      quit(2)

  main()

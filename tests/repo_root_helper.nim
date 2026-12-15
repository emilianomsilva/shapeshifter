## Repository-root CWD helper for test runners and standalone test mains.
## Suites read fixtures/spec/locales via relative paths, so entry points
## normalize the process CWD before invoking any test code.

import std/os

const
  HelperSourcePath = currentSourcePath()
  SourceRepoRoot = parentDir(parentDir(HelperSourcePath))

proc findRepoRoot*(): string =
  ## Walk upward from the current directory looking for shapeshifter.nimble;
  ## fall back to the repository root derived from this module's source path.
  var dir = getCurrentDir()
  while dir.len > 0:
    if fileExists(dir / "shapeshifter.nimble"):
      return dir
    let parent = parentDir(dir)
    if parent == dir:
      break
    dir = parent
  if fileExists(SourceRepoRoot / "shapeshifter.nimble"):
    return SourceRepoRoot
  raise newException(IOError,
    "shapeshifter.nimble not found walking up from " & getCurrentDir() &
    " or from compiled source root " & SourceRepoRoot)

proc ensureRepoRoot*() =
  ## Switch the process CWD to the repository root.
  setCurrentDir(findRepoRoot())

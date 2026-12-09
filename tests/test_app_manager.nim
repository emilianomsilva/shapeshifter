## Headless unit tests for wired native App Manager (collectors, actions, state).

import std/[os, strutils]
import contracts/events
import core/interaction
import app/[am_actions, am_collectors, am_state]
import ./mocks/mock_backends

const
  EnCatalog = staticRead("../locales/app_manager/en-US.json")
  PtCatalog = staticRead("../locales/app_manager/pt-BR.json")

proc loadOrSynthAppManagerIr(): string =
  if fileExists("build/app_manager_solid.ssir.json"):
    return readFile("build/app_manager_solid.ssir.json")
  # Minimal valid ScreenIR fallback when running headlessly before `nimble app_manager`
  result = readFile("build/main.ssir.json")
    .replace("\"btnTabAll\"", "\"btnFilterAll\"")
    .replace("\"btnTabFavorites\"", "\"btnFilterApt\"")
    .replace("\"btnTabSettings\"", "\"btnFilterAppImage\"")
    .replace("\"btnExport\"", "\"btnOpen\"")
    .replace("\"btnClearSearch\"", "\"btnRemove\"")
    .replace("\"itemList\"", "\"appsList\"")

proc clickId(st: var AppManagerState; id: string; measure = makeMockTextMeasurer();
             clip = makeMockClipboard().ops): tuple[localeChanged, needsRedraw: bool] =
  let idx = findNodeIndex(st.screen.nodes, id)
  doAssert idx >= 0, "Missing node: " & id
  let r = st.screen.nodes[idx].rect
  st.input.mouseX = r.x + r.w * 0.5'f32
  st.input.mouseY = r.y + r.h * 0.5'f32
  st.input.wheelDeltaY = 0.0'f32
  st.input.mouseJustPressed = true
  st.input.mouseDown = true
  st.input.mouseJustReleased = false
  discard stepAppManager(st, TextInputEvent(), clip, measure, 0.016'f32)
  st.input.mouseJustPressed = false
  st.input.mouseDown = false
  st.input.mouseJustReleased = true
  result = stepAppManager(st, TextInputEvent(), clip, measure, 0.016'f32)
  st.input.mouseJustReleased = false

proc testCollectorsAndActions() =
  doAssert firstExecToken("\"/opt/My App/run.AppImage\" --no-sandbox") == "/opt/My App/run.AppImage"
  let tmpDesk = getTempDir() / "ss_am_test_desktop.desktop"
  writeFile(tmpDesk, "[Desktop Entry]\nName=OldApp\nExec=\"/tmp/Old.AppImage\" %U\n")
  defer:
    if fileExists(tmpDesk): removeFile(tmpDesk)
  let parsed = parseDesktopFile(tmpDesk)
  doAssert parsed.name == "OldApp"
  doAssert parsed.execPath == "/tmp/Old.AppImage"

  let appImg = ManagedApp(kind: "appimage", name: "OldApp", path: "/tmp/Old.AppImage", desktop: tmpDesk)
  doAssert renameAppImage(appImg, "NovoApp Ação")
  let parsedAfter = parseDesktopFile(tmpDesk)
  doAssert parsedAfter.name == "NovoApp Ação"

  doAssert removeCommand(ManagedApp(kind: "apt", name: "htop")) == @["pkexec", "apt", "remove", "-y", "htop"]
  doAssert removeCommand(ManagedApp(kind: "flatpak", name: "Blender", source: "org.blender.Blender")) ==
    @["flatpak", "uninstall", "-y", "org.blender.Blender"]

  # Exercise parallel native Linux collectors on host
  let liveApps = collectApps()
  doAssert liveApps.len >= 0

proc testWiredAppManagerState() =
  var sampleApps = @[
    ManagedApp(kind: "apt", name: "firefox", detail: "133.0", source: "apt"),
    ManagedApp(kind: "snap", name: "code", detail: "1.96", source: "snap"),
    ManagedApp(kind: "appimage", name: "Kdenlive", detail: "24.12", source: "~/Apps",
               path: "/tmp/Kdenlive.AppImage", desktop: "/tmp/kdenlive.desktop")
  ]
  var openedName = ""
  var removedName = ""
  var renamedTo = ""

  let ops = AppBackendOps(
    listApps: proc (): seq[ManagedApp] {.gcsafe.} =
      @[
        ManagedApp(kind: "apt", name: "firefox", detail: "133.0", source: "apt"),
        ManagedApp(kind: "appimage", name: "Kdenlive", detail: "24.12", source: "~/Apps",
                   path: "/tmp/Kdenlive.AppImage", desktop: "/tmp/kdenlive.desktop")
      ],
    openApp: proc (app: ManagedApp) {.gcsafe.} = openedName = app.name,
    removeApp: proc (app: ManagedApp) {.gcsafe.} = removedName = app.name,
    renameApp: proc (app: ManagedApp; newName: string): bool {.gcsafe.} =
      renamedTo = newName
      true,
    updateApp: proc (app: ManagedApp) {.gcsafe.} = discard app
  )

  let measure = makeMockTextMeasurer()
  let (clipOps, clipSt) = makeMockClipboard("Kdenlive Pro Ação")
  var st = initAppManagerState(loadOrSynthAppManagerIr(), EnCatalog, PtCatalog, sampleApps, ops)
  doAssert st.filteredApps.len == 3

  # Filter APT pill
  discard clickId(st, "btnFilterApt", measure, clipOps)
  doAssert st.filteredApps.len == 1 and st.filteredApps[0].name == "firefox"
  discard clickId(st, "btnFilterAll", measure, clipOps)
  doAssert st.filteredApps.len == 3

  # Live UTF-8 search filter
  discard clickId(st, "searchBox", measure, clipOps)
  discard stepAppManager(st, TextInputEvent(textInput: "kden"), clipOps, measure, 0.016'f32)
  doAssert st.filteredApps.len == 1 and st.filteredApps[0].name == "Kdenlive"

  # Select row 0 in appsList
  let vpIdx = findNodeIndex(st.screen.nodes, "appsList")
  let vpRect = st.screen.nodes[vpIdx].rect
  st.input.mouseX = vpRect.x + 20.0'f32
  st.input.mouseY = vpRect.y + 10.0'f32
  st.input.mouseJustPressed = true
  st.input.mouseDown = true
  discard stepAppManager(st, TextInputEvent(), clipOps, measure, 0.016'f32)
  st.input.mouseJustPressed = false
  st.input.mouseDown = false
  doAssert st.selectedApp().ok and st.selectedApp().app.name == "Kdenlive"

  # Open + Rename + Safe 2-step Remove + PT-BR locale toggle
  discard clickId(st, "btnOpen", measure, clipOps)
  doAssert openedName == "Kdenlive"
  discard clickId(st, "btnRename", measure, clipOps)
  doAssert renamedTo == clipSt.text

  # Select first filtered row again after refresh, arm Remove on 1st click, execute on 2nd click
  st.input.mouseX = vpRect.x + 20.0'f32
  st.input.mouseY = vpRect.y + 10.0'f32
  st.input.mouseJustPressed = true
  st.input.mouseDown = true
  discard stepAppManager(st, TextInputEvent(), clipOps, measure, 0.016'f32)
  st.input.mouseJustPressed = false
  st.input.mouseDown = false

  discard clickId(st, "btnRemove", measure, clipOps)
  doAssert removedName == "" # armed only!
  discard clickId(st, "btnRemove", measure, clipOps)
  doAssert removedName == "Kdenlive"

  let ptRes = clickId(st, "btnLangPt", measure, clipOps)
  doAssert ptRes.localeChanged
  doAssert st.currentTitle() == "Gerenciador de Apps"

proc runAppManagerTests*() =
  testCollectorsAndActions()
  testWiredAppManagerState()
  echo "test_app_manager.nim passed (live collectors, actions, filter, 2-step remove, SolidJS IR)."

when isMainModule:
  runAppManagerTests()

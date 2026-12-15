## Shared fixtures and software-render tail coverage for tests/test_scene_2d_3d.nim.

import std/math
import contracts/[animation_types, draw_cmd, events, geometry, nodes, scene_types, style]
import core/[animator, interaction, overlay, scene3d]
import backends/[image_stb]
import app/studio_state
import ./mocks/mock_backends

const StudioTestIr* = staticRead("./fixtures/studio_3d_table_p13.ssir.json")
proc testPbrAndShadowSoftware() =
  proc makeScene(metallic, roughness: float32; castShadow: bool): Scene3D =
    var cam = Camera3D(fovDeg: 46.0'f32, nearClip: 0.1'f32, farClip: 100.0'f32,
                       px: 0.0'f32, py: 3.0'f32, pz: 6.0'f32,
                       targetX: 0.0'f32, targetY: 0.0'f32, targetZ: 0.0'f32,
                       upX: 0.0'f32, upY: 1.0'f32, upZ: 0.0'f32)
    discard cam
    Scene3D(
      clearColor: Color(r: 9'u8, g: 13'u8, b: 22'u8, a: 255'u8),
      camera: cam,
      dirLight: Light3D(dx: -0.3'f32, dy: -1.0'f32, dz: -0.2'f32,
                        color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), intensity: 1.0'f32),
      ambientColor: Color(r: 90'u8, g: 100'u8, b: 120'u8, a: 255'u8),
      meshes: @[
        Mesh3DNode(id: "ground", visible: true, geometry: g3Plane, py: -1.0'f32,
                   sx: 7.0'f32, sy: 1.0'f32, sz: 7.0'f32, receiveShadow: true,
                   material: Material3D(baseColor: Color(r: 210'u8, g: 210'u8, b: 200'u8, a: 255'u8),
                                        specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                        ambientStrength: 0.25'f32, diffuseStrength: 0.78'f32,
                                        specularStrength: 0.1'f32, shininess: 16.0'f32)),
        Mesh3DNode(id: "blocker", visible: true, geometry: g3Box, py: 1.2'f32,
                   sx: 2.0'f32, sy: 2.0'f32, sz: 2.0'f32, castShadow: castShadow,
                   material: Material3D(baseColor: Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8),
                                        specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                        ambientStrength: 0.25'f32, diffuseStrength: 0.78'f32,
                                        specularStrength: 0.45'f32, shininess: 32.0'f32,
                                        metallic: metallic, roughness: roughness))
      ])
  proc render(scene: Scene3D): seq[uint8] =
    result = newSeq[uint8](320 * 240 * 4)
    renderScene3DSoftware(scene, result, 320'i32, 240'i32, Rect(x: 0.0'f32, y: 0.0'f32, w: 320.0'f32, h: 240.0'f32))
  proc centerLum(rgba: seq[uint8]): float32 =
    var sum = 0.0'f32; var n = 0
    for y in 100 .. 140:
      for x in 140 .. 180:
        let off = (y * 320 + x) * 4
        sum += float32(rgba[off]) + float32(rgba[off + 1]) + float32(rgba[off + 2])
        inc n
    result = sum / float32(n)
  # Metallic block reflects far less diffuse than the dielectric one.
  let diel = render(makeScene(0.0'f32, 0.0'f32, false))
  let metal = render(makeScene(1.0'f32, 0.0'f32, false))
  doAssert centerLum(metal) < centerLum(diel) * 0.9'f32,
    "metallic center lum " & $centerLum(metal) & " vs dielectric " & $centerLum(diel)
  # Shadow-casting blocker darkens a ground region vs the no-cast reference.
  let lit = render(makeScene(0.0'f32, 0.0'f32, false))
  let shadowed = render(makeScene(0.0'f32, 0.0'f32, true))
  var darkened = 0
  for i in countup(0, lit.len - 4, 4):
    let d = abs(int(shadowed[i]) - int(lit[i])) + abs(int(shadowed[i + 1]) - int(lit[i + 1])) +
            abs(int(shadowed[i + 2]) - int(lit[i + 2]))
    if d > 60: inc darkened
  doAssert darkened > 150, "expected shadowed ground pixels, got " & $darkened

proc testStudioPersistentAnimatorAndOverlay() =
  var app = initStudioApp(StudioTestIr)
  app.layoutStudio(1280.0'f32, 820.0'f32)
  let btnIdx = findNodeIndex(app.screen.nodes, "chkWireframe")
  doAssert btnIdx >= 0
  let targetId = app.screen.nodes[btnIdx].id
  app.screen.nodes[btnIdx].transitions = @[
    TransitionSpec(property: tpAll, durationSec: 0.2'f32, delaySec: 0.0'f32, timing: BezierLinear)]
  app.screen.nodes[btnIdx].styleHover.bgColor = Color(r: 240'u8, g: 120'u8, b: 40'u8, a: 255'u8)
  app.animator = initAnimator(app.screen, app.overlays.openIds)
  let r = app.screen.nodes[btnIdx].rect
  app.input.mouseX = r.x + r.w * 0.5'f32
  app.input.mouseY = r.y + r.h * 0.5'f32
  discard stepStudioFrame(app, TextInputEvent(), 0.05'f32)
  let tIdx = findMotionTrackIdx(app.animator, targetId)
  doAssert tIdx >= 0 and app.animator.tracks[tIdx].bg.active
  let midR = app.animator.tracks[tIdx].bg.curVal.r
  app.screen.nodes[btnIdx].overlay = OverlaySpec(kind: okModal, trapFocus: false,
    backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 111'u8),
    openTransform: IdentityTransform, closedTransform: IdentityTransform)
  var ovEvs: seq[UiEvent] = @[]
  openOverlay(app.overlays, app.screen.nodes, targetId, app.input, ovEvs)
  app.buildStudioDrawPasses(makeMockTextMeasurer())
  var sawBackdrop = false
  for c in app.cmds:
    case c.kind
    of cmdRect:
      if c.fillColor.a == 111'u8: sawBackdrop = true
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath,
       cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawBackdrop, "persistent overlay state must reach studio draw commands"
  doAssert app.animator.tracks.len == app.screen.nodes.len
  let afterIdx = findMotionTrackIdx(app.animator, targetId)
  doAssert afterIdx >= 0 and app.animator.tracks[afterIdx].bg.active
  doAssert app.animator.tracks[afterIdx].bg.curVal.r >= midR


proc runScene2DAnd3DTail*() =
  testPbrAndShadowSoftware()
  testStudioPersistentAnimatorAndOverlay()

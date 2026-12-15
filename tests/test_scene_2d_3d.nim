## Headless unit & CPU rendering tests for PixiJS-style 2D Scene Graph & Three.js-style 3D Engine.

import std/math
import contracts/[animation_types, draw_cmd, events, geometry, nodes, scene_types, style]
import core/[animator, art2d, interaction, math3d, mesh3d_forms, overlay, scene2d, scene3d]
import backends/[image_stb, render_software]
import app/studio_state
import ./mocks/mock_backends

const StudioTestIr = staticRead("./fixtures/studio_3d_table_p13.ssir.json")

proc testScene2DHierarchyAndHitTest() =
  var s = Scene2D(
    width: 400.0'f32, height: 300.0'f32,
    clearColor: Color(r: 8'u8, g: 12'u8, b: 20'u8, a: 255'u8),
    cameraX: 0.0'f32, cameraY: 0.0'f32, cameraZoom: 1.0'f32,
    root: Sprite2DNode(
      id: "stage", kind: s2Container, visible: true, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
      children: @[
        Sprite2DNode(
          id: "hero", kind: s2Rect, visible: true,
          x: 0.0'f32, y: 0.0'f32, scaleX: 1.0'f32, scaleY: 1.0'f32, rotationRad: PI.float32 * 0.25'f32,
          anchorX: 0.5'f32, anchorY: 0.5'f32, width: 80.0'f32, height: 80.0'f32, alpha: 1.0'f32,
          color: Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8),
          strokeColor: Color(r: 236'u8, g: 253'u8, b: 245'u8, a: 255'u8), strokeWidth: 2.0'f32,
          zIndex: 1'i32,
          children: @[
            Sprite2DNode(
              id: "badge", kind: s2Circle, visible: true,
              x: 40.0'f32, y: 40.0'f32, scaleX: 1.0'f32, scaleY: 1.0'f32,
              anchorX: 0.5'f32, anchorY: 0.5'f32, width: 24.0'f32, height: 24.0'f32, alpha: 0.9'f32,
              color: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8), zIndex: 2'i32
            )
          ]
        )
      ]
    )
  )
  let vp = Rect(x: 0.0'f32, y: 0.0'f32, w: 400.0'f32, h: 300.0'f32)
  # Center of rotated hero rect is (200, 150) -> badge is child at hero local center!
  doAssert hitTestScene2D(s, vp, 200.0'f32, 150.0'f32) == "badge"
  # Edge of diamond (rotated 45 deg 80x80 => half-diagonal ~56.5 along X) hits hero cleanly
  doAssert hitTestScene2D(s, vp, 242.0'f32, 150.0'f32) == "hero"
  doAssert hitTestScene2D(s, vp, 10.0'f32, 10.0'f32) == ""

  var particles = @[
    Sprite2DNode(id: "p1", kind: s2Circle, visible: true, life: 0.2'f32, vy: -10.0'f32, alpha: 1.0'f32),
    Sprite2DNode(id: "p2", kind: s2Circle, visible: true, life: 0.05'f32, alpha: 1.0'f32)
  ]
  stepParticles2D(particles, 0.1'f32)
  doAssert particles.len == 1 and particles[0].id == "p1"

  var cmds: seq[DrawCmd] = @[]
  compileScene2DToDrawCmds(s, vp, cmds)
  let surf = renderToRgba(400'i32, 300'i32, s.clearColor, cmds)
  var nonBg = 0
  for i in countup(0, surf.rgba.len - 4, 16):
    if surf.rgba[i] != s.clearColor.r or surf.rgba[i + 1] != s.clearColor.g:
      inc nonBg
  doAssert nonBg > 300

proc testScene3DMeshLightingAndDepthSoft() =
  let idm = mat4Identity()
  let prod = mat4Mul(idm, mat4Translate(2.0'f32, 3.0'f32, -4.0'f32))
  doAssert abs(prod.m[12] - 2.0'f32) < 0.001'f32

  var cam = Camera3D(fovDeg: 50.0'f32, nearClip: 0.1'f32, farClip: 100.0'f32)
  setOrbitCamera(cam, 0.6'f32, 0.45'f32, 4.5'f32)
  let scene = Scene3D(
    clearColor: Color(r: 10'u8, g: 14'u8, b: 24'u8, a: 255'u8),
    camera: cam,
    dirLight: Light3D(dx: -0.4'f32, dy: -0.8'f32, dz: -0.5'f32, color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), intensity: 1.0'f32),
    meshes: @[
      Mesh3DNode(
        id: "cube", visible: true, geometry: g3Box, sx: 1.2'f32, sy: 1.2'f32, sz: 1.2'f32,
        material: Material3D(
          baseColor: Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8),
          specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
          ambientStrength: 0.25'f32, diffuseStrength: 0.75'f32, specularStrength: 0.45'f32, shininess: 32.0'f32
        ),
        children: @[
          Mesh3DNode(
            id: "orb", visible: true, geometry: g3Sphere, px: 1.4'f32, sy: 0.7'f32, sx: 0.7'f32, sz: 0.7'f32,
            material: Material3D(
              baseColor: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8),
              specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
              ambientStrength: 0.25'f32, diffuseStrength: 0.75'f32, specularStrength: 0.5'f32, shininess: 24.0'f32
            )
          )
        ]
      )
    ]
  )
  let frame = compileScene3DFrame(scene, 4.0'f32 / 3.0'f32)
  doAssert frame.draws.len == 2
  doAssert frame.draws[0].verts.len == 24 and frame.draws[1].verts.len > 100
  # Verify OpenGL clip-space NDC Z is strictly inside [-1, 1] and non-uniform scale normals stay orthogonal
  let centerClip = transformVec4(frame.draws[0].mvp, Vec4(x: 0.0'f32, y: 0.0'f32, z: 0.0'f32, w: 1.0'f32))
  let ndcZ = centerClip.z / centerClip.w
  doAssert ndcZ > -1.0'f32 and ndcZ < 1.0'f32, "Expected 3D center NDC Z inside [-1, 1], got " & $ndcZ
  let nUp = transformNormal(mat4Scale(4.5'f32, 1.0'f32, 4.5'f32), vec3(0.0'f32, 1.0'f32, 0.0'f32))
  doAssert abs(nUp.y - 1.0'f32) < 0.001'f32

  var rgba = newSeq[uint8](320 * 240 * 4)
  renderScene3DSoftware(scene, rgba, 320'i32, 240'i32, Rect(x: 0.0'f32, y: 0.0'f32, w: 320.0'f32, h: 240.0'f32))
  var nonBg = 0
  for i in countup(0, rgba.len - 4, 16):
    if rgba[i] != scene.clearColor.r or rgba[i + 1] != scene.clearColor.g or rgba[i + 2] != scene.clearColor.b:
      inc nonBg
  doAssert nonBg > 800, "Expected 3D shaded pixels on CPU Z-buffer rasterizer, got " & $nonBg

proc testStudioShowcaseHeadless() =
  var app = initStudioApp(StudioTestIr)
  app.layoutStudio(1280.0'f32, 820.0'f32)
  let vp = app.viewportRect()
  doAssert vp.w > 400.0'f32 and vp.h > 200.0'f32

  let clickPt = proc(id: string) =
    let idx = findNodeIndex(app.screen.nodes, id)
    doAssert idx >= 0, "Missing studio node: " & id
    let r = app.screen.nodes[idx].rect
    app.input.mouseX = r.x + r.w * 0.5'f32
    app.input.mouseY = r.y + r.h * 0.5'f32
    app.input.mouseDown = true; app.input.mouseJustPressed = true; app.input.mouseJustReleased = false
    discard stepStudioFrame(app, TextInputEvent(), 0.016'f32)
    app.input.mouseDown = false; app.input.mouseJustPressed = false; app.input.mouseJustReleased = true
    discard stepStudioFrame(app, TextInputEvent(), 0.016'f32)
    app.input.mouseJustReleased = false

  clickPt("chkWireframe")
  clickPt("radSphereMesh")
  doAssert app.wireframe and app.useSphere

  # Click inside 3D/2D viewport to spawn PixiJS burst particles and orbit drag
  app.input.mouseX = vp.x + vp.w * 0.5'f32; app.input.mouseY = vp.y + vp.h * 0.5'f32
  app.input.mouseDown = true; app.input.mouseJustPressed = true
  discard stepStudioFrame(app, TextInputEvent(), 0.016'f32)
  doAssert app.particles.len == 6 and app.orbitingDrag
  app.input.mouseX += 24.0'f32; app.input.mouseJustPressed = false
  discard stepStudioFrame(app, TextInputEvent(), 0.016'f32)
  app.input.mouseDown = false; app.input.mouseJustReleased = true
  discard stepStudioFrame(app, TextInputEvent(), 0.016'f32)
  app.input.mouseJustReleased = false

  let meas = makeMockTextMeasurer()
  app.buildStudioDrawPasses(meas)
  doAssert app.cmds.len > 20 and app.overlayCmds.len > 5
  let f3d = app.compileStudio3DFrame()
  doAssert f3d.draws.len >= 3

proc testComplex3DFormsAndWireframeSoft() =
  var cam = Camera3D(fovDeg: 46.0'f32, nearClip: 0.1'f32, farClip: 100.0'f32)
  setOrbitCamera(cam, 0.7'f32, 0.42'f32, 4.6'f32)
  let terrain = buildWaveTerrainMesh(10'i32, 0.2'f32)
  doAssert terrain.verts.len == 121 and terrain.indices.len == 10 * 10 * 6
  let torusM = buildTorusMesh()
  let helixM = buildHelixMesh()
  for bm in [torusM, helixM]:
    let va = bm.verts[int(bm.indices[0])]; let vb = bm.verts[int(bm.indices[1])]; let vc = bm.verts[int(bm.indices[2])]
    let fn = cross3(sub3(vec3(vb.px, vb.py, vb.pz), vec3(va.px, va.py, va.pz)),
                    sub3(vec3(vc.px, vc.py, vc.pz), vec3(va.px, va.py, va.pz)))
    doAssert dot3(fn, vec3(va.nx, va.ny, va.nz)) > 0.0'f32, "Expected outward CCW winding on Torus/Helix!"
  let scene = Scene3D(
    clearColor: Color(r: 9'u8, g: 13'u8, b: 22'u8, a: 255'u8),
    camera: cam,
    dirLight: Light3D(dx: -0.45'f32, dy: -0.82'f32, dz: -0.38'f32,
                      color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), intensity: 1.05'f32),
    meshes: @[
      Mesh3DNode(id: "wave", visible: true, geometry: g3CustomMesh, customVerts: terrain.verts, customIndices: terrain.indices,
                 py: -0.9'f32, sx: 4.0'f32, sy: 1.0'f32, sz: 4.0'f32,
                 material: Material3D(baseColor: Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8),
                                      ambientStrength: 0.3'f32, diffuseStrength: 0.7'f32, wireframe: true)),
      Mesh3DNode(id: "torus", visible: true, geometry: g3Torus, px: -0.9'f32, py: 0.2'f32,
                 material: Material3D(baseColor: Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8),
                                      ambientStrength: 0.25'f32, diffuseStrength: 0.8'f32, specularStrength: 0.6'f32, shininess: 48.0'f32)),
      Mesh3DNode(id: "ico", visible: true, geometry: g3Icosphere, px: 0.0'f32, py: 0.3'f32, sx: 0.7'f32, sy: 0.7'f32, sz: 0.7'f32,
                 material: Material3D(baseColor: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8),
                                      ambientStrength: 0.25'f32, diffuseStrength: 0.8'f32)),
      Mesh3DNode(id: "helix", visible: true, geometry: g3Helix, px: 1.0'f32, py: 0.2'f32, sx: 0.8'f32, sy: 0.9'f32, sz: 0.8'f32,
                 material: Material3D(baseColor: Color(r: 167'u8, g: 139'u8, b: 250'u8, a: 255'u8),
                                      ambientStrength: 0.25'f32, diffuseStrength: 0.8'f32)),
      Mesh3DNode(id: "cone", visible: true, geometry: g3Cone, pz: -1.1'f32, sx: 0.6'f32, sy: 0.9'f32, sz: 0.6'f32,
                 material: Material3D(baseColor: Color(r: 244'u8, g: 114'u8, b: 182'u8, a: 255'u8),
                                      ambientStrength: 0.25'f32, diffuseStrength: 0.8'f32)),
      Mesh3DNode(id: "cyl", visible: true, geometry: g3Cylinder, pz: 1.1'f32, sx: 0.5'f32, sy: 0.7'f32, sz: 0.5'f32,
                 material: Material3D(baseColor: Color(r: 52'u8, g: 211'u8, b: 153'u8, a: 255'u8),
                                      ambientStrength: 0.25'f32, diffuseStrength: 0.8'f32))
    ]
  )
  let frame = compileScene3DFrame(scene, 400.0'f32 / 260.0'f32)
  doAssert frame.draws.len == 6
  for d in frame.draws:
    doAssert d.verts.len >= 12 and d.indices.len >= 12
  var rgba = newSeq[uint8](400 * 260 * 4)
  renderScene3DSoftware(scene, rgba, 400'i32, 260'i32, Rect(x: 0.0'f32, y: 0.0'f32, w: 400.0'f32, h: 260.0'f32))
  var nonBg = 0
  for i in countup(0, rgba.len - 4, 8):
    if rgba[i] != scene.clearColor.r or rgba[i + 1] != scene.clearColor.g or rgba[i + 2] != scene.clearColor.b:
      inc nonBg
  doAssert nonBg > 1500, "Expected complex 3D forms rendered in CPU Z-buffer, got " & $nonBg

proc testPixelVectorAndAnime2DEngine() =
  let assets = generateBuiltInPixelAndAnimeAssets(4'i32)
  doAssert assets.len == 2
  doAssert assets[0].id == "pixel_knight_0" and assets[1].id == "pixel_knight_1"
  let decodedPng = decodeBase64Image(assets[0].dataBase64)
  doAssert decodedPng.width == 64'i32 and decodedPng.height == 64'i32 and decodedPng.rgba.len == 64 * 64 * 4

  let bz = sampleCubicBezier2D(0.0'f32, 0.0'f32, 10.0'f32, 20.0'f32, 30.0'f32, 20.0'f32, 40.0'f32, 0.0'f32, 8'i32)
  doAssert bz.len == 18

  var root = Sprite2DNode(
    id: "artStage", kind: s2Container, visible: true, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
    children: @[
      Sprite2DNode(id: "pixelHeroSprite", kind: s2Image, visible: true, x: -120.0'f32, y: 0.0'f32,
                   scaleX: 1.0'f32, scaleY: 1.0'f32, anchorX: 0.5'f32, anchorY: 0.5'f32,
                   width: 64.0'f32, height: 64.0'f32, alpha: 1.0'f32, imageId: "pixel_knight_0", zIndex: 1'i32),
      buildVectorCompassSprites(0.0'f32, 0.0'f32),
      buildAnimeCharacterSprites(120.0'f32, 0.0'f32, 1.0'f32)
    ]
  )
  stepAnimeScene2D(root, 0.45'f32)
  doAssert root.children[0].imageId == "pixel_knight_1"
  var cmdsOpen: seq[DrawCmd] = @[]
  var sc = Scene2D(width: 440.0'f32, height: 180.0'f32, clearColor: Color(r: 12'u8, g: 18'u8, b: 30'u8, a: 255'u8),
                   cameraZoom: 1.0'f32, root: root)
  compileScene2DToDrawCmds(sc, Rect(x: 0.0'f32, y: 0.0'f32, w: 440.0'f32, h: 180.0'f32), cmdsOpen)
  stepAnimeScene2D(sc.root, 2.95'f32) # Triggers anime eye blink!
  var cmdsBlink: seq[DrawCmd] = @[]
  compileScene2DToDrawCmds(sc, Rect(x: 0.0'f32, y: 0.0'f32, w: 440.0'f32, h: 180.0'f32), cmdsBlink)
  let sumPathSpanY = proc(cmds: seq[DrawCmd]): float32 =
    for c in cmds:
      case c.kind
      of cmdPath:
        if c.points.len >= 4:
          var mnY = c.points[1]; var mxY = c.points[1]
          for k in countup(1, c.points.high, 2):
            mnY = min(mnY, c.points[k]); mxY = max(mxY, c.points[k])
          result += (mxY - mnY)
      of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop:
        discard
  doAssert cmdsOpen.len > 15 and sumPathSpanY(cmdsBlink) < sumPathSpanY(cmdsOpen) - 10.0'f32

  let surf = renderToRgba(440'i32, 180'i32, sc.clearColor, cmdsOpen, assets = assets)
  var knightPx = 0
  for py in 66 .. 114:
    for px in 76 .. 124:
      let off = (py * 440 + px) * 4
      if surf.rgba[off] != sc.clearColor.r or surf.rgba[off + 1] != sc.clearColor.g or surf.rgba[off + 2] != sc.clearColor.b:
        inc knightPx
  doAssert knightPx > 80, "Expected pixel_knight_0 sprite visible inside its sprite rect even without explicit color, got " & $knightPx
  var nonBg = 0
  for i in countup(0, surf.rgba.len - 4, 16):
    if surf.rgba[i] != sc.clearColor.r or surf.rgba[i + 1] != sc.clearColor.g:
      inc nonBg
  doAssert nonBg > 450, "Expected Pixel Knight + Vector Compass + Anime Girl CPU pixels, got " & $nonBg

## Phase 18.1: Sprite2DNode.blend reaches DrawCmds and the CPU renderer.
proc pxAt(surf: SoftwareSurface; x, y: int32): tuple[r, g, b, a: int] =
  let off = (int(y) * int(surf.width) + int(x)) * 4
  (int(surf.rgba[off]), int(surf.rgba[off + 1]), int(surf.rgba[off + 2]), int(surf.rgba[off + 3]))

proc testScene2DBlendModes() =
  let vp = Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 60.0'f32)
  proc rect(id: string; x, w: float32; col: Color; blend: Blend2DMode): Sprite2DNode =
    Sprite2DNode(id: id, kind: s2Rect, visible: true, x: x, scaleX: 1.0'f32, scaleY: 1.0'f32,
                 width: w, height: 60.0'f32, alpha: 1.0'f32, color: col, blend: blend)
  # Additive: src.rgb*src.a + dst.rgb (blue channel survives, unlike normal alpha-over).
  var addScene = Scene2D(
    width: 100.0'f32, height: 60.0'f32, cameraX: 50.0'f32, cameraY: 30.0'f32, cameraZoom: 1.0'f32,
    clearColor: Color(r: 0'u8, g: 0'u8, b: 100'u8, a: 255'u8),
    root: Sprite2DNode(id: "stage", kind: s2Container, visible: true, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
      children: @[
        rect("base", 0.0'f32, 100.0'f32, Color(r: 0'u8, g: 0'u8, b: 100'u8, a: 255'u8), bmNormal),
        rect("glow", 50.0'f32, 50.0'f32, Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 128'u8), bmAdditive)]))
  var addCmds: seq[DrawCmd] = @[]
  compileScene2DToDrawCmds(addScene, vp, addCmds)
  var sawAddBlend = false
  for c in addCmds:
    case c.kind
    of cmdRect:
      if c.blend == 1'i32: sawAddBlend = true
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawAddBlend
  let addSurf = renderToRgba(100'i32, 60'i32, addScene.clearColor, addCmds)
  let ap = pxAt(addSurf, 75'i32, 30'i32)
  ## Phase 3 linear: src.r=255 (lin 1.0) * a=0.502 -> encode(0.502) = 188.
  doAssert ap.r >= 182 and ap.r <= 194, "additive r: " & $ap.r
  doAssert ap.b >= 95, "additive b must keep dst (normal blending would halve it): " & $ap.b
  # Multiply: dst * src in linear space (alpha-composited); r ~= 99-100.
  var mulScene = Scene2D(
    width: 100.0'f32, height: 60.0'f32, cameraX: 50.0'f32, cameraY: 30.0'f32, cameraZoom: 1.0'f32,
    clearColor: Color(r: 200'u8, g: 200'u8, b: 200'u8, a: 255'u8),
    root: Sprite2DNode(id: "stage", kind: s2Container, visible: true, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
      children: @[
        rect("base", 0.0'f32, 100.0'f32, Color(r: 200'u8, g: 200'u8, b: 200'u8, a: 255'u8), bmNormal),
        rect("tint", 0.0'f32, 100.0'f32, Color(r: 128'u8, g: 0'u8, b: 255'u8, a: 255'u8), bmMultiply)]))
  var mulCmds: seq[DrawCmd] = @[]
  compileScene2DToDrawCmds(mulScene, vp, mulCmds)
  let mulSurf = renderToRgba(100'i32, 60'i32, mulScene.clearColor, mulCmds)
  let mp = pxAt(mulSurf, 50'i32, 30'i32)
  doAssert abs(mp.r - 100) <= 3 and mp.g <= 3 and abs(mp.b - 200) <= 3,
    "multiply pixel: " & $mp.r & "," & $mp.g & "," & $mp.b

## Phase 20.4/20.3: PBR metallic terms + software shadow mapping.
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

proc runScene2DAnd3DTests*() =
  testScene2DHierarchyAndHitTest()
  testScene2DBlendModes()
  testPbrAndShadowSoftware()
  testScene3DMeshLightingAndDepthSoft()
  testComplex3DFormsAndWireframeSoft()
  testPixelVectorAndAnime2DEngine()
  testStudioShowcaseHeadless()
  testStudioPersistentAnimatorAndOverlay()
  echo "test_scene_2d_3d.nim passed (PixiJS 2D, Pixel/Vector/Anime, Complex 3D & Studio showcase headless + persistent animator/overlay)."

when isMainModule:
  runScene2DAnd3DTests()

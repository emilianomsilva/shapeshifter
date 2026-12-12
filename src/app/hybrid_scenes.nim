## Hybrid demo scene builders (2D sprite stage + 3D forms), extracted from hybrid_state.nim.
## Layer 4 (app): scene construction only; state types live in hybrid_types.nim.

import contracts/[geometry, scene_types]
import core/[art2d, scene3d]
import ./hybrid_types

proc buildHybridScene2D*(app: HybridApp): Scene2D =
  let th = app.activeTheme()
  var rootSprite = Sprite2DNode(
    id: "hybrid2dRoot", kind: s2Container, visible: true, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
    children: @[
      Sprite2DNode(id: "pixelHeroSprite", kind: s2Image, visible: true, x: -125.0'f32, y: 0.0'f32,
                   scaleX: 1.0'f32, scaleY: 1.0'f32, anchorX: 0.5'f32, anchorY: 0.5'f32,
                   width: 72.0'f32, height: 72.0'f32, alpha: 1.0'f32,
                   color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                   imageId: "pixel_knight_0", zIndex: 2'i32),
      buildVectorCompassSprites(0.0'f32, 0.0'f32),
      buildAnimeCharacterSprites(125.0'f32, 0.0'f32, 0.92'f32)
    ]
  )
  stepAnimeScene2D(rootSprite, app.animSec)
  Scene2D(width: 480.0'f32, height: 148.0'f32, clearColor: th.bgElevated,
          cameraX: 0.0'f32, cameraY: 0.0'f32, cameraZoom: 1.0'f32, root: rootSprite)

proc buildHybridScene3D*(app: HybridApp): Scene3D =
  let th = app.activeTheme()
  var cam = Camera3D(fovDeg: 46.0'f32, nearClip: 0.1'f32, farClip: 100.0'f32)
  setOrbitCamera(cam, app.orbitYaw, 0.44'f32, 4.35'f32)
  Scene3D(
    clearColor: if app.useLight: Color(r: 226'u8, g: 232'u8, b: 240'u8, a: 255'u8) else: th.bgApp,
    camera: cam,
    dirLight: Light3D(dx: -0.45'f32, dy: -0.82'f32, dz: -0.38'f32,
                      color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), intensity: 1.05'f32),
    ambientColor: if app.useLight: th.bgSurface else: th.bgElevated,
    meshes: @[
      Mesh3DNode(id: "terrain", visible: true, geometry: g3CustomMesh, receiveShadow: true, customVerts: app.waveMesh.verts,
                 customIndices: app.waveMesh.indices, py: -0.95'f32, sx: 4.2'f32, sy: 1.0'f32, sz: 4.2'f32,
                 material: Material3D(baseColor: if app.useLight: th.textMuted else: th.border, specularColor: th.accent,
                                      ambientStrength: 0.35'f32, diffuseStrength: 0.65'f32, specularStrength: 0.3'f32,
                                      shininess: 16.0'f32, wireframe: true)),
      Mesh3DNode(id: "torusCore", visible: true, geometry: g3Torus, castShadow: true, receiveShadow: true, py: 0.2'f32, rx: app.orbitYaw * 0.8'f32,
                 ry: app.orbitYaw, sx: 1.45'f32, sy: 1.45'f32, sz: 1.45'f32,
                 material: Material3D(baseColor: th.accent, specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                      ambientStrength: 0.25'f32, diffuseStrength: 0.82'f32, specularStrength: 0.65'f32, shininess: 48.0'f32),
                 children: @[
                   Mesh3DNode(id: "icoSat", visible: true, geometry: g3Icosphere, px: 1.05'f32, sx: 0.42'f32, sy: 0.42'f32, sz: 0.42'f32,
                              material: Material3D(baseColor: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8),
                                                   specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                                   ambientStrength: 0.25'f32, diffuseStrength: 0.82'f32, specularStrength: 0.55'f32, shininess: 32.0'f32))
                 ]),
      Mesh3DNode(id: "helixCoil", visible: true, geometry: g3Helix, px: -1.35'f32, py: 0.1'f32, ry: -app.orbitYaw,
                 sx: 0.85'f32, sy: 1.1'f32, sz: 0.85'f32,
                 material: Material3D(baseColor: Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8),
                                      specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                      ambientStrength: 0.26'f32, diffuseStrength: 0.80'f32, specularStrength: 0.60'f32, shininess: 42.0'f32)),
      Mesh3DNode(id: "spireCone", visible: true, geometry: g3Cone, px: 1.35'f32, py: 0.35'f32, sx: 0.65'f32, sy: 0.9'f32, sz: 0.65'f32,
                 material: Material3D(baseColor: Color(r: 244'u8, g: 63'u8, b: 94'u8, a: 255'u8),
                                      specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                      ambientStrength: 0.24'f32, diffuseStrength: 0.78'f32, specularStrength: 0.50'f32, shininess: 28.0'f32))
    ]
  )

## Headless media loader tests: glTF/GLB meshes and scene graphs, animated GIF.
import std/[base64, math]
import core/[gif, gltf]

proc testGltfMeshLoader() =
  ## glTF/GLB static mesh loading: embedded buffer, indices, computed normals.
  var raw = newString(42)
  let ps = [0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32]
  for i, v in ps:
    let bits = cast[uint32](v)
    for b in 0 .. 3: raw[i * 4 + b] = char((bits shr (8 * b)) and 0xFF'u32)
  let ids = [0'u16, 1'u16, 2'u16]
  for i, v in ids:
    raw[36 + i * 2] = char(v and 0xFF'u16)
    raw[36 + i * 2 + 1] = char(v shr 8)
  let b64 = encode(raw)
  let head = """{"asset":{"version":"2.0"},"buffers":[{"byteLength":42"""
  let uriAttr = ",\"uri\":\"data:application/octet-stream;base64," & b64 & "\""
  let tail = """}],"bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36},{"buffer":0,"byteOffset":36,"byteLength":6}],"accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"},{"bufferView":1,"componentType":5123,"count":3,"type":"SCALAR"}],"meshes":[{"primitives":[{"attributes":{"POSITION":0},"indices":1}]}]}"""
  let mesh = loadGltfMesh(head & uriAttr & tail)
  doAssert mesh.verts.len == 3 and mesh.indices == @[0'u32, 1'u32, 2'u32]
  doAssert mesh.verts[1].px == 1.0'f32 and mesh.verts[2].py == 1.0'f32
  doAssert mesh.verts[0].nz > 0.9'f32, "smooth normal must face +Z"
  # GLB container: same JSON without uri, mesh data in the BIN chunk.
  proc pad4(s: string; c: char): string =
    result = s
    while result.len mod 4 != 0: result.add(c)
  proc putU32(s: var string; v: uint32) =
    for b in 0 .. 3: s.add(char((v shr (8 * b)) and 0xFF'u32))
  let jch = pad4(head & tail, ' ')
  let bch = pad4(raw, '\0')
  var glb = "glTF"
  putU32(glb, 2'u32)
  putU32(glb, uint32(12 + 8 + jch.len + 8 + bch.len))
  putU32(glb, uint32(jch.len)); putU32(glb, 0x4E4F534A'u32); glb.add(jch)
  putU32(glb, uint32(bch.len)); putU32(glb, 0x004E4942'u32); glb.add(bch)
  let mesh2 = loadGltfMesh(glb)
  doAssert mesh2.verts.len == 3 and mesh2.indices.len == 3
  doAssert mesh2.verts[0].nz > 0.9'f32

proc testGifFrames() =
  ## Animated GIF: LZW decode, delay and disposal compositing into RGBA/PNG.
  const Anim2 = "R0lGODlhAgACAPAAAP8AAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAAAgACAAACAoRRACH5BAAKAAAALAAAAAACAAIAgAAA/wAAAAIChFEAOw=="
  let frames = decodeGifFrames(decode(Anim2))
  doAssert frames.len == 2
  doAssert frames[0].width == 2 and frames[0].height == 2
  doAssert frames[0].delayMs == 100 and frames[1].delayMs == 100
  doAssert frames[0].rgba[0] == 255'u8 and frames[0].rgba[1] == 0'u8 and frames[0].rgba[2] == 0'u8
  doAssert frames[1].rgba[0] == 0'u8 and frames[1].rgba[2] == 255'u8
  doAssert frames[0].asset.mimeType == "image/png" and frames[0].asset.dataBase64.len > 0
  doAssert frames[0].asset.id == "gif0" and frames[1].asset.id == "gif1"

proc testGltfScene() =
  ## glTF scene graph: node TRS (quaternion -> Euler), children, materials.
  var raw = newString(36)
  let ps = [0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32]
  for i, v in ps:
    let bits = cast[uint32](v)
    for b in 0 .. 3: raw[i * 4 + b] = char((bits shr (8 * b)) and 0xFF'u32)
  let b64 = encode(raw)
  let js = """{"asset":{"version":"2.0"},"buffers":[{"byteLength":36""" &
    ",\"uri\":\"data:application/octet-stream;base64," & b64 & "\"" &
    """}],"bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36}],"accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"}],"materials":[{"pbrMetallicRoughness":{"baseColorFactor":[1.0,0.0,0.0,1.0]}}],"meshes":[{"primitives":[{"attributes":{"POSITION":0},"material":0}]}],"nodes":[{"mesh":0,"translation":[1.0,2.0,3.0]},{"mesh":0,"rotation":[0.0,0.7071068,0.0,0.7071068]}],"scenes":[{"nodes":[0,1]}],"scene":0}"""
  let scene = loadGltfScene(js)
  doAssert scene.len == 2
  doAssert scene[0].px == 1.0'f32 and scene[0].py == 2.0'f32 and scene[0].pz == 3.0'f32
  doAssert abs(scene[1].ry - PI.float32 * 0.5'f32) < 0.01'f32, "90deg Y quaternion -> ry"
  doAssert scene[0].material.baseColor.r == 255'u8 and scene[0].material.baseColor.g == 0'u8
  doAssert scene[0].customVerts.len == 3 and scene[0].customIndices.len == 3

proc runMediaLoaderTests*() =
  testGltfMeshLoader()
  testGltfScene()
  testGifFrames()
  echo "test_media_loaders.nim passed (glTF/GLB mesh + scene graph, animated GIF)."

when isMainModule:
  runMediaLoaderTests()

## Minimal glTF 2.0 static mesh loader: first mesh/primitive, POSITION/
## NORMAL/TEXCOORD_0/indices, embedded base64 buffers and GLB containers.
## Layer 2 (core): imports contracts/* and pure std ONLY; zero OS/GPU/FFI.

import std/[base64, json, math, strutils]
import contracts/[geometry, scene_types]
import ./mesh3d_forms

type
  GltfError* = object of CatchableError

  GltfDoc = object
    j: JsonNode
    buffers: seq[string]

proc u16le(buf: string; off: int): uint16 {.inline.} =
  uint16(buf[off].uint8) or (uint16(buf[off + 1].uint8) shl 8)

proc u32le(buf: string; off: int): uint32 {.inline.} =
  uint32(buf[off].uint8) or (uint32(buf[off + 1].uint8) shl 8) or
    (uint32(buf[off + 2].uint8) shl 16) or (uint32(buf[off + 3].uint8) shl 24)

proc f32le(buf: string; off: int): float32 {.inline.} =
  let bits = u32le(buf, off)
  cast[float32](bits)

proc jsonAndBin(data: string): tuple[js: string, bin: string] =
  ## Splits a GLB container into its JSON chunk and optional BIN chunk.
  if data.len < 20 or data[0 .. 3] != "glTF":
    raise newException(GltfError, "not a GLB container")
  var off = 12
  while off + 8 <= data.len:
    let chunkLen = int(u32le(data, off))
    let chunkType = u32le(data, off + 4)
    let start = off + 8
    if start + chunkLen > data.len:
      raise newException(GltfError, "truncated GLB chunk")
    if chunkType == 0x4E4F534A'u32 and result.js.len == 0: ## 'JSON'
      result.js = data[start ..< start + chunkLen]
    elif chunkType == 0x004E4942'u32: ## 'BIN\0'
      result.bin = data[start ..< start + chunkLen]
    off = start + chunkLen + ((4 - chunkLen mod 4) mod 4)

proc decodeDataUri(uri: string): string =
  ## Only embedded `data:...;base64,` buffers are supported (self-contained).
  let comma = uri.find(',')
  if not uri.startsWith("data:") or comma < 0 or "base64" notin uri[0 ..< comma]:
    raise newException(GltfError, "unsupported buffer uri (only base64 data: URIs)")
  try:
    result = decode(uri[comma + 1 .. ^1])
  except CatchableError:
    raise newException(GltfError, "invalid base64 buffer")

proc componentSize(ct: int): int =
  case ct
  of 5120, 5121: 1
  of 5122, 5123: 2
  of 5125, 5126: 4
  else: raise newException(GltfError, "unsupported componentType " & $ct)

proc componentValue(buf: string; off, ct: int): float32 =
  case ct
  of 5126: f32le(buf, off)
  of 5125: float32(u32le(buf, off))
  of 5123: float32(u16le(buf, off))
  of 5122: float32(cast[int16](u16le(buf, off)))
  of 5121: float32(buf[off].uint8)
  of 5120: float32(cast[int8](buf[off].uint8))
  else: 0.0'f32

proc typeComps(t: string): int =
  case t
  of "SCALAR": 1
  of "VEC2": 2
  of "VEC3": 3
  of "VEC4": 4
  else: raise newException(GltfError, "unsupported accessor type " & t)

proc readAccessor(doc: GltfDoc; idx: int; vals: var seq[float32]; comps: var int) =
  ## Flattens one accessor to floats (honouring byteStride).
  if idx < 0 or idx >= doc.j["accessors"].len:
    raise newException(GltfError, "accessor index out of range")
  let acc = doc.j["accessors"][idx]
  let ct = acc["componentType"].getInt
  comps = typeComps(acc["type"].getStr)
  let count = acc["count"].getInt
  if not acc.hasKey("bufferView"):
    vals.setLen(count * comps) ## sparse/zero accessor
    return
  let bv = doc.j["bufferViews"][acc["bufferView"].getInt]
  let bufIdx = bv["buffer"].getInt
  if bufIdx < 0 or bufIdx >= doc.buffers.len:
    raise newException(GltfError, "buffer index out of range")
  let buf = doc.buffers[bufIdx]
  let base = bv.getOrDefault("byteOffset").getInt + acc.getOrDefault("byteOffset").getInt
  let cs = componentSize(ct)
  let elemSize = comps * cs
  let stride = bv.getOrDefault("byteStride").getInt
  let effStride = if stride > 0: stride else: elemSize
  if count > 0 and base + (count - 1) * effStride + elemSize > buf.len:
    raise newException(GltfError, "accessor exceeds buffer")
  vals.setLen(count * comps)
  for i in 0 ..< count:
    let off = base + i * effStride
    for c in 0 ..< comps:
      vals[i * comps + c] = componentValue(buf, off + c * cs, ct)

proc computeSmoothNormals(verts: var seq[Vertex3D]; indices: openArray[uint32]) =
  ## Area-weighted vertex normals for primitives without a NORMAL accessor.
  for v in verts.mitems:
    v.nx = 0.0'f32; v.ny = 0.0'f32; v.nz = 0.0'f32
  var i = 0
  while i + 2 < indices.len:
    let a = int(indices[i]); let b = int(indices[i + 1]); let c = int(indices[i + 2])
    i += 3
    if a >= verts.len or b >= verts.len or c >= verts.len: continue
    let e1x = verts[b].px - verts[a].px; let e1y = verts[b].py - verts[a].py; let e1z = verts[b].pz - verts[a].pz
    let e2x = verts[c].px - verts[a].px; let e2y = verts[c].py - verts[a].py; let e2z = verts[c].pz - verts[a].pz
    let nx = e1y * e2z - e1z * e2y
    let ny = e1z * e2x - e1x * e2z
    let nz = e1x * e2y - e1y * e2x
    for vi in [a, b, c]:
      verts[vi].nx += nx; verts[vi].ny += ny; verts[vi].nz += nz
  for v in verts.mitems:
    let l = sqrt(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz)
    if l > 1.0e-8'f32:
      v.nx /= l; v.ny /= l; v.nz /= l

proc parseGltfDoc(data: string): GltfDoc =
  ## Parses a `.gltf` JSON document or `.glb` container and resolves buffers.
  if data.len == 0:
    raise newException(GltfError, "empty glTF data")
  var js = data
  var binChunk = ""
  if data.len >= 4 and data[0 .. 3] == "glTF":
    let split = jsonAndBin(data)
    js = split.js
    binChunk = split.bin
  let root = parseJson(js)
  var buffers: seq[string] = @[]
  if root.hasKey("buffers"):
    for b in root["buffers"]:
      if b.hasKey("uri"):
        buffers.add(decodeDataUri(b["uri"].getStr))
      else:
        buffers.add(binChunk) ## GLB binary chunk
  GltfDoc(j: root, buffers: buffers)

proc primitiveMesh(doc: GltfDoc; prim: JsonNode): BuiltMeshData =
  ## Converts one triangle-list primitive into vertices + indices.
  if prim.getOrDefault("mode").getInt(4) != 4:
    raise newException(GltfError, "only triangle-list primitives are supported")
  if not prim.hasKey("attributes") or not prim["attributes"].hasKey("POSITION"):
    raise newException(GltfError, "primitive has no POSITION attribute")
  var pos: seq[float32]
  var comps = 0
  readAccessor(doc, prim["attributes"]["POSITION"].getInt, pos, comps)
  if comps != 3: raise newException(GltfError, "POSITION must be VEC3")
  var nrm: seq[float32] = @[]
  if prim["attributes"].hasKey("NORMAL"):
    var nc = 0
    readAccessor(doc, prim["attributes"]["NORMAL"].getInt, nrm, nc)
    if nc != 3: nrm = @[]
  var uv: seq[float32] = @[]
  if prim["attributes"].hasKey("TEXCOORD_0"):
    var uc = 0
    readAccessor(doc, prim["attributes"]["TEXCOORD_0"].getInt, uv, uc)
    if uc != 2: uv = @[]
  var idxF: seq[float32] = @[]
  if prim.hasKey("indices"):
    var ic = 0
    readAccessor(doc, prim["indices"].getInt, idxF, ic)
  let vCount = pos.len div 3
  for i in 0 ..< vCount:
    result.verts.add(Vertex3D(
      px: pos[i * 3], py: pos[i * 3 + 1], pz: pos[i * 3 + 2],
      nx: (if nrm.len == vCount * 3: nrm[i * 3] else: 0.0'f32),
      ny: (if nrm.len == vCount * 3: nrm[i * 3 + 1] else: 0.0'f32),
      nz: (if nrm.len == vCount * 3: nrm[i * 3 + 2] else: 0.0'f32),
      u: (if uv.len == vCount * 2: uv[i * 2] else: 0.0'f32),
      v: (if uv.len == vCount * 2: uv[i * 2 + 1] else: 0.0'f32)))
  if idxF.len > 0:
    for v in idxF:
      if v >= 0.0'f32 and v < float32(vCount): result.indices.add(uint32(v))
  else:
    for i in 0 ..< vCount: result.indices.add(uint32(i))
  if nrm.len != vCount * 3:
    computeSmoothNormals(result.verts, result.indices)

proc loadGltfMesh*(data: string): BuiltMeshData =
  ## Loads the first triangle-list primitive of the first mesh. Accepts a
  ## `.gltf` JSON document or a `.glb` container, with embedded buffers.
  let doc = parseGltfDoc(data)
  if not doc.j.hasKey("meshes") or doc.j["meshes"].len == 0:
    raise newException(GltfError, "no meshes in glTF")
  primitiveMesh(doc, doc.j["meshes"][0]["primitives"][0])

type GltfXform = object
  px, py, pz, rx, ry, rz, sx, sy, sz: float32

func quatToEuler(x, y, z, w: float32): tuple[rx, ry, rz: float32] =
  ## Quaternion -> roll/pitch/yaw matching mat4Trs (Rz * Ry * Rx).
  let sp = clamp(2.0'f32 * (w * y - z * x), -1.0'f32, 1.0'f32)
  result.ry = arcsin(sp)
  if abs(sp) >= 0.9999'f32:
    result.rx = 2.0'f32 * arctan2(x, w)
    result.rz = 0.0'f32
  else:
    result.rx = arctan2(2.0'f32 * (w * x + y * z), 1.0'f32 - 2.0'f32 * (x * x + y * y))
    result.rz = arctan2(2.0'f32 * (w * z + x * y), 1.0'f32 - 2.0'f32 * (y * y + z * z))

template nodeXform(node: JsonNode): GltfXform =
  block:
    var r = GltfXform(sx: 1.0'f32, sy: 1.0'f32, sz: 1.0'f32)
    ## Decomposes a node's TRS (or 4x4 column-major matrix) into the engine's
    ## translation / Euler rotation / scale fields.
    if node.hasKey("matrix"):
      let m = node["matrix"]
      if m.len >= 16:
        r.px = m[12].getFloat; r.py = m[13].getFloat; r.pz = m[14].getFloat
        let cx = [m[0].getFloat, m[1].getFloat, m[2].getFloat]
        let cy = [m[4].getFloat, m[5].getFloat, m[6].getFloat]
        let cz = [m[8].getFloat, m[9].getFloat, m[10].getFloat]
        proc vlen(c: array[3, float]): float32 =
          sqrt(float32(c[0] * c[0] + c[1] * c[1] + c[2] * c[2]))
        r.sx = vlen(cx); r.sy = vlen(cy); r.sz = vlen(cz)
        let invX = if r.sx > 1.0e-8'f32: 1.0'f32 / r.sx else: 0.0'f32
        let invY = if r.sy > 1.0e-8'f32: 1.0'f32 / r.sy else: 0.0'f32
        let invZ = if r.sz > 1.0e-8'f32: 1.0'f32 / r.sz else: 0.0'f32
        let r00 = float32(cx[0]) * invX; let r10 = float32(cx[1]) * invX; let r20 = float32(cx[2]) * invX
        let r01 = float32(cy[0]) * invY; let r11 = float32(cy[1]) * invY; let r21 = float32(cy[2]) * invY
        let r02 = float32(cz[0]) * invZ; let r12 = float32(cz[1]) * invZ; let r22 = float32(cz[2]) * invZ
        let tr = r00 + r11 + r22
        var qx, qy, qz, qw: float32
        if tr > 0.0'f32:
          let s = sqrt(tr + 1.0'f32) * 2.0'f32
          qw = 0.25'f32 * s; qx = (r21 - r12) / s; qy = (r02 - r20) / s; qz = (r10 - r01) / s
        elif r00 > r11 and r00 > r22:
          let s = sqrt(1.0'f32 + r00 - r11 - r22) * 2.0'f32
          qw = (r21 - r12) / s; qx = 0.25'f32 * s; qy = (r01 + r10) / s; qz = (r02 + r20) / s
        elif r11 > r22:
          let s = sqrt(1.0'f32 + r11 - r00 - r22) * 2.0'f32
          qw = (r02 - r20) / s; qx = (r01 + r10) / s; qy = 0.25'f32 * s; qz = (r12 + r21) / s
        else:
          let s = sqrt(1.0'f32 + r22 - r00 - r11) * 2.0'f32
          qw = (r10 - r01) / s; qx = (r02 + r20) / s; qy = (r12 + r21) / s; qz = 0.25'f32 * s
        let e = quatToEuler(qx, qy, qz, qw)
        r.rx = e.rx; r.ry = e.ry; r.rz = e.rz
    else:
      if node.hasKey("translation"):
        let t = node["translation"]
        r.px = t[0].getFloat; r.py = t[1].getFloat; r.pz = t[2].getFloat
      if node.hasKey("scale"):
        let s = node["scale"]
        r.sx = s[0].getFloat; r.sy = s[1].getFloat; r.sz = s[2].getFloat
      if node.hasKey("rotation"):
        let q = node["rotation"]
        let e = quatToEuler(q[0].getFloat, q[1].getFloat, q[2].getFloat, q[3].getFloat)
        r.rx = e.rx; r.ry = e.ry; r.rz = e.rz

    r
proc materialOf(root: JsonNode; prim: JsonNode): Material3D =
  result = Material3D(baseColor: Color(r: 200'u8, g: 205'u8, b: 214'u8, a: 255'u8),
                      diffuseStrength: 0.8'f32, ambientStrength: 0.25'f32,
                      specularStrength: 0.4'f32, shininess: 24.0'f32)
  if not prim.hasKey("material") or not root.hasKey("materials"): return
  let mi = prim["material"].getInt
  if mi < 0 or mi >= root["materials"].len: return
  let mat = root["materials"][mi]
  if mat.hasKey("pbrMetallicRoughness"):
    let pbr = mat["pbrMetallicRoughness"]
    if pbr.hasKey("baseColorFactor"):
      let c = pbr["baseColorFactor"]
      if c.len >= 3:
        result.baseColor = Color(r: uint8(clamp(c[0].getFloat, 0.0, 1.0) * 255.0),
                                 g: uint8(clamp(c[1].getFloat, 0.0, 1.0) * 255.0),
                                 b: uint8(clamp(c[2].getFloat, 0.0, 1.0) * 255.0),
                                 a: (if c.len >= 4: uint8(clamp(c[3].getFloat, 0.0, 1.0) * 255.0) else: 255'u8))
    if pbr.hasKey("metallicFactor"): result.metallic = clamp(float32(pbr["metallicFactor"].getFloat), 0.0'f32, 1.0'f32)
    if pbr.hasKey("roughnessFactor"): result.roughness = clamp(float32(pbr["roughnessFactor"].getFloat), 0.0'f32, 1.0'f32)

proc loadGltfScene*(data: string; idPrefix = "gltf"): seq[Mesh3DNode] =
  ## Flattens the default scene into Mesh3DNodes: every mesh primitive of every
  ## reachable node becomes one node carrying the node's TRS and material.
  let doc = parseGltfDoc(data)
  let root = doc.j
  var roots: seq[int] = @[]
  if root.hasKey("scenes") and root["scenes"].len > 0:
    let sc = root["scenes"][clamp(root.getOrDefault("scene").getInt(0), 0, root["scenes"].len - 1)]
    if sc.hasKey("nodes"):
      for n in sc["nodes"]: roots.add(n.getInt)
  elif root.hasKey("nodes"):
    for i in 0 ..< root["nodes"].len: roots.add(i)
  var counter = 0
  var outNodes: seq[Mesh3DNode] = @[]
  var queue: seq[int] = roots
  var head = 0
  while head < queue.len:
    let nodeIdx = queue[head]
    inc head
    if nodeIdx < 0 or not root.hasKey("nodes") or nodeIdx >= root["nodes"].len: continue
    let node = root["nodes"][nodeIdx]
    var xf: GltfXform
    {.cast(noSideEffect).}: ## nodeXform only reads JSON; [] is conservatively impure
      xf = nodeXform(node)
    if node.hasKey("mesh"):
      let mi = node["mesh"].getInt
      if mi >= 0 and mi < root["meshes"].len:
        if not root["meshes"][mi].hasKey("primitives"): continue
        for prim in root["meshes"][mi]["primitives"]:
          if prim.getOrDefault("mode").getInt(4) != 4: continue
          let m = primitiveMesh(doc, prim)
          if m.verts.len == 0: continue
          outNodes.add(Mesh3DNode(id: idPrefix & $counter, visible: true,
            geometry: g3CustomMesh, customVerts: m.verts, customIndices: m.indices,
            px: xf.px, py: xf.py, pz: xf.pz, rx: xf.rx, ry: xf.ry, rz: xf.rz,
            sx: xf.sx, sy: xf.sy, sz: xf.sz, material: materialOf(root, prim)))
          inc counter
    if node.hasKey("children"):
      for c in node["children"]: queue.add(c.getInt)
  result = outNodes


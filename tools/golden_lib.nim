## Shared golden-case builders (moved out of tests/ so both the conformance
## runner and tools/golden_update.nim import one code path; auditor C9).

import std/json
import contracts/[draw_cmd, geometry, nodes, style]

proc jColorArr*(n: JsonNode): Color =
  Color(r: uint8(n[0].getInt()), g: uint8(n[1].getInt()),
        b: uint8(n[2].getInt()), a: uint8(n[3].getInt()))

proc fnv1a64*(data: openArray[uint8]): string =
  var h = 14695981039346656037'u64
  for b in data:
    h = h xor uint64(b)
    h *= 1099511628211'u64
  result = ""
  var shift = 60
  while shift >= 0:
    result.add("0123456789abcdef"[int((h shr shift) and 0xf'u64)])
    shift -= 4

proc buildGoldenCmds*(c: JsonNode): tuple[cmds: seq[DrawCmd], clear: Color, assets: seq[ImageAsset]] =
  ## Builds the DrawCmd stream + assets for one golden case (shared with
  ## tools/golden_update.nim so hashes are recomputed by the same code path).
  var cmds: seq[DrawCmd] = @[]
  var assets: seq[ImageAsset] = @[]
  if c.hasKey("rects"):
    for ri in 0 ..< c["rects"].len:
      let r = c["rects"][ri]
      cmds.add(DrawCmd(kind: cmdRect, blend: int32(r.getOrDefault("blend").getInt(0)),
        rect: Rect(x: float32(r["x"].getFloat()), y: float32(r["y"].getFloat()),
                   w: float32(r["w"].getFloat()), h: float32(r["h"].getFloat())),
        fillColor: jColorArr(r["fill"]), borderColor: Color(a: 0'u8),
        borderWidth: 0.0'f32, radius: float32(r.getOrDefault("radius").getFloat())))
  if c.hasKey("gradients"):
    for gi in 0 ..< c["gradients"].len:
      let g = c["gradients"][gi]
      var stops: seq[GradientStop] = @[]
      for si in 0 ..< g["stops"].len:
        stops.add(GradientStop(offset: float32(g["stops"][si]["offset"].getFloat()),
                               color: jColorArr(g["stops"][si]["color"])))
      let rad = float32(g.getOrDefault("radius").getFloat())
      cmds.add(DrawCmd(kind: cmdGradient,
        gradRect: Rect(x: float32(g["x"].getFloat()), y: float32(g["y"].getFloat()),
                       w: float32(g["w"].getFloat()), h: float32(g["h"].getFloat())),
        gradRadii: CornerRadii(topLeft: rad, topRight: rad, bottomRight: rad, bottomLeft: rad),
        gradient: GradientSpec(kind: gkLinear, angleDeg: float32(g.getOrDefault("angleDeg").getFloat()),
                               stops: stops),
        gradEdgeWidths: EdgeInsets(), gradEdgeColors: EdgeColors()))
  if c.hasKey("images"):
    for ii in 0 ..< c["images"].len:
      let im = c["images"][ii]
      let imgId = im["imageId"].getStr()
      let rad = float32(im.getOrDefault("radius").getFloat())
      assets.add(ImageAsset(id: imgId, mimeType: im.getOrDefault("mimeType").getStr("image/png"),
                            dataBase64: im["dataBase64"].getStr()))
      cmds.add(DrawCmd(kind: cmdImage, blend: int32(im.getOrDefault("blend").getInt(0)),
        imageRect: Rect(x: float32(im["x"].getFloat()), y: float32(im["y"].getFloat()),
                        w: float32(im["w"].getFloat()), h: float32(im["h"].getFloat())),
        imageRadii: CornerRadii(topLeft: rad, topRight: rad, bottomRight: rad, bottomLeft: rad),
        imageId: imgId,
        tint: if im.hasKey("tint"): jColorArr(im["tint"]) else: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)))
  result = (cmds, jColorArr(c["clear"]), assets)

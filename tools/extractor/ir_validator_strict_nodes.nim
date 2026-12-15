## Strict node/root IR validation (AUDIT IMP-05, second half): per-object
## unknown-key rejection, v2-only field/kind rejection in 1.0.0 files,
## cross-reference checks (parentId / imageId / animation names), empty node
## lists, and non-finite numbers. Types come from spec/ir_schema_v1.json + v2.

import std/[json, sets, strformat]
import ./ir_validator_strict

include ./ir_validator_strict_nodes_check_inc
proc checkRootStrict*(root: JsonNode; errs: var seq[string]) =
  ## Strict pass over a parsed ScreenIR: unknown keys, version consistency,
  ## cross-references, empty node lists and non-finite numbers.
  if root == nil or root.kind != JObject: return
  checkFiniteTree(root, "", errs)
  checkUnknownKeys(root, "root", RootKeys, errs)
  let sv = root.getOrDefault("schemaVersion")
  let isV1 = sv != nil and sv.kind == JString and sv.getStr() == "1.0.0"
  if isV1:
    for k in V2OnlyRootKeys:
      if root.hasKey(k):
        errs.add(fmt"root.{k}: v2-only field in a file labelled schemaVersion 1.0.0.")

  var imageIds = initHashSet[string]()
  let imgs = root.getOrDefault("images")
  if imgs != nil and imgs.kind == JArray:
    for i in 0 ..< imgs.len:
      let im = imgs[i]
      let ip = fmt"images[{i}]"
      if im.kind != JObject:
        errs.add(fmt"{ip}: expected ImageAsset object.")
        continue
      checkUnknownKeys(im, ip, ImageKeys, errs)
      strField(im, "id", ip, errs)
      strField(im, "mimeType", ip, errs)
      strField(im, "dataBase64", ip, errs)
      for dk in ["width", "height"]:
        let dn = im.getOrDefault(dk)
        if dn != nil and (dn.kind != JInt or dn.getInt() < 1):
          errs.add(fmt"{ip}.{dk}: expected integer >= 1.")
      let idNode = im.getOrDefault("id")
      if idNode != nil and idNode.kind == JString and idNode.getStr().len > 0:
        if idNode.getStr() in imageIds:
          errs.add(fmt"{ip}.id: duplicate image id '{idNode.getStr()}'.")
        imageIds.incl(idNode.getStr())

  var animNames = initHashSet[string]()
  let anims = root.getOrDefault("animations")
  if anims != nil and anims.kind == JArray:
    for i in 0 ..< anims.len:
      let kd = anims[i]
      let kp = fmt"animations[{i}]"
      if kd.kind != JObject:
        errs.add(fmt"{kp}: expected KeyframeDef object.")
        continue
      checkUnknownKeys(kd, kp, KeyframeDefKeys, errs)
      strField(kd, "name", kp, errs)
      let nameNode = kd.getOrDefault("name")
      if nameNode != nil and nameNode.kind == JString and nameNode.getStr().len > 0:
        if nameNode.getStr() in animNames:
          errs.add(fmt"{kp}.name: duplicate keyframe name '{nameNode.getStr()}'.")
        animNames.incl(nameNode.getStr())
      let stops = kd.getOrDefault("stops")
      if stops != nil and stops.kind == JArray:
        for si in 0 ..< stops.len:
          let st = stops[si]
          let sp = fmt"{kp}.stops[{si}]"
          if st.kind != JObject:
            errs.add(fmt"{sp}: expected KeyframeStop object.")
            continue
          checkUnknownKeys(st, sp, KeyframeStopKeys, errs)
          discard numField(st, "offset", sp, errs, 0.0, 1.0)
          discard numField(st, "opacity", sp, errs, 0.0, 1.0)
          discard numField(st, "radius", sp, errs, 0.0)
          for ck in ["bgColor", "borderColor", "textColor"]:
            if st.hasKey(ck): checkColorStrict(st[ck], sp & "." & ck, errs)
          if st.hasKey("transform"): checkTransformStrict(st["transform"], sp & ".transform", errs)

  let nodes = root.getOrDefault("nodes")
  if nodes == nil or nodes.kind != JArray: return
  if nodes.len == 0:
    errs.add("nodes: a screen must contain at least one node.")
    return
  var nodeIds = initHashSet[string]()
  for i in 0 ..< nodes.len:
    let idNode = nodes[i].getOrDefault("id")
    if idNode != nil and idNode.kind == JString and idNode.getStr().len > 0:
      nodeIds.incl(idNode.getStr())
  for i in 0 ..< nodes.len:
    let node = nodes[i]
    let p = fmt"nodes[{i}]"
    checkNodeStrict(node, p, isV1, errs)
    let pid = node.getOrDefault("parentId")
    if pid != nil and pid.kind == JString and pid.getStr().len > 0 and
       pid.getStr() notin nodeIds:
      errs.add(fmt"{p}.parentId: '{pid.getStr()}' does not reference any node id.")
    let iid = node.getOrDefault("imageId")
    if iid != nil and iid.kind == JString and iid.getStr().len > 0 and
       iid.getStr() notin imageIds:
      errs.add(fmt"{p}.imageId: '{iid.getStr()}' does not reference any images[].id.")
    let an = node.getOrDefault("animation")
    if an != nil and an.kind == JObject:
      let anName = an.getOrDefault("name")
      if anName != nil and anName.kind == JString and anName.getStr().len > 0 and
         anName.getStr() notin animNames:
        errs.add(fmt"{p}.animation.name: '{anName.getStr()}' does not reference any animations[].name.")

## Pure-Nim SPIR-V 1.0 Binary Builder for Vulkan 2D/3D Shaders (ZERO glslang/glslc).
## Layer 3 (backends): imports std/* ONLY.

const
  SpirvMagic* = 0x07230203'u32
  SpirvVer10* = 0x00010000'u32

  SpvOpCapability = 17'u32
  SpvOpMemoryModel = 14'u32
  SpvOpEntryPoint = 15'u32
  SpvOpExecutionMode = 16'u32
  SpvOpDecorate = 71'u32
  SpvOpMemberDecorate = 72'u32
  SpvOpTypeVoid = 19'u32
  SpvOpTypeFloat = 22'u32
  SpvOpTypeVector = 23'u32
  SpvOpTypeImage = 25'u32
  SpvOpTypeSampledImage = 27'u32
  SpvOpTypeStruct = 30'u32
  SpvOpTypePointer = 32'u32
  SpvOpTypeFunction = 33'u32
  SpvOpConstant = 43'u32
  SpvOpConstantComposite = 44'u32
  SpvOpFunction = 54'u32
  SpvOpFunctionEnd = 56'u32
  SpvOpVariable = 59'u32
  SpvOpLoad = 61'u32
  SpvOpStore = 62'u32
  SpvOpAccessChain = 65'u32
  SpvOpCompositeConstruct = 80'u32
  SpvOpCompositeExtract = 81'u32
  SpvOpImageSampleImplicitLod = 87'u32
  SpvOpFSub = 131'u32
  SpvOpFMul = 133'u32
  SpvOpFDiv = 136'u32
  SpvOpLabel = 248'u32
  SpvOpReturn = 253'u32

  SpvCapShader = 1'u32
  SpvAddrLogical = 0'u32
  SpvMemGlsl450 = 1'u32
  SpvExecVert = 0'u32
  SpvExecFrag = 4'u32
  SpvExecOriginUpperLeft = 7'u32
  SpvStoreUniformConstant = 0'u32
  SpvStoreInput = 1'u32
  SpvStoreOutput = 3'u32
  SpvStorePushConstant = 9'u32
  SpvDecBlock = 2'u32
  SpvDecBuiltIn = 11'u32
  SpvDecLocation = 30'u32
  SpvDecBinding = 33'u32
  SpvDecDescriptorSet = 34'u32
  SpvDecOffset = 35'u32
  SpvBuiltInPosition = 0'u32

type
  SpvBuilder = object
    words: seq[uint32]
    nextId: uint32

proc initSpv(): SpvBuilder =
  SpvBuilder(words: @[SpirvMagic, SpirvVer10, 0'u32, 0'u32, 0'u32], nextId: 1'u32)

proc allocId(b: var SpvBuilder): uint32 {.inline.} =
  result = b.nextId
  inc b.nextId

proc emit(b: var SpvBuilder; op: uint32; args: openArray[uint32]) =
  let wc = uint32(1 + args.len)
  b.words.add((wc shl 16) or op)
  for a in args: b.words.add(a)

proc emitStr(b: var SpvBuilder; op: uint32; pre: openArray[uint32]; s: string; post: openArray[uint32]) =
  let strWords = (s.len + 4) div 4
  let wc = uint32(1 + pre.len + strWords + post.len)
  b.words.add((wc shl 16) or op)
  for p in pre: b.words.add(p)
  for wi in 0 ..< strWords:
    var w = 0'u32
    for bi in 0 ..< 4:
      let idx = wi * 4 + bi
      if idx < s.len:
        w = w or (uint32(ord(s[idx])) shl uint32(bi * 8))
    b.words.add(w)
  for p in post: b.words.add(p)

proc finish(b: var SpvBuilder): seq[uint32] =
  b.words[3] = b.nextId
  result = b.words

proc build2DVertSpirv*(): seq[uint32] =
  ## Vertex shader: inputs (loc 0 vec2 pos, loc 1 vec2 uv, loc 2 vec4 col,
  ## loc 3 float depth), push constant vec2 viewportSize,
  ## outputs (gl_Position, loc 0 vUv, loc 1 vCol).
  var b = initSpv()
  let fnMain = b.allocId()
  let inPos = b.allocId(); let inUv = b.allocId(); let inCol = b.allocId(); let inZ = b.allocId()
  let outGlPos = b.allocId(); let outUv = b.allocId(); let outCol = b.allocId()
  let pcVar = b.allocId()

  b.emit(SpvOpCapability, [SpvCapShader])
  b.emit(SpvOpMemoryModel, [SpvAddrLogical, SpvMemGlsl450])
  b.emitStr(SpvOpEntryPoint, [SpvExecVert, fnMain], "main", [inPos, inUv, inCol, inZ, outGlPos, outUv, outCol, pcVar])

  b.emit(SpvOpDecorate, [inPos, SpvDecLocation, 0'u32])
  b.emit(SpvOpDecorate, [inUv, SpvDecLocation, 1'u32])
  b.emit(SpvOpDecorate, [inCol, SpvDecLocation, 2'u32])
  b.emit(SpvOpDecorate, [inZ, SpvDecLocation, 3'u32])
  b.emit(SpvOpDecorate, [outUv, SpvDecLocation, 0'u32])
  b.emit(SpvOpDecorate, [outCol, SpvDecLocation, 1'u32])
  b.emit(SpvOpDecorate, [outGlPos, SpvDecBuiltIn, SpvBuiltInPosition])

  let tVoid = b.allocId(); let tF32 = b.allocId(); let tVec2 = b.allocId(); let tVec4 = b.allocId()
  let tPcStruct = b.allocId()
  let tFn = b.allocId()
  let pInVec2 = b.allocId(); let pInVec4 = b.allocId(); let pInF32 = b.allocId()
  let pOutVec2 = b.allocId(); let pOutVec4 = b.allocId()
  let pPcStruct = b.allocId(); let pPcVec2 = b.allocId()

  b.emit(SpvOpDecorate, [tPcStruct, SpvDecBlock])
  b.emit(SpvOpMemberDecorate, [tPcStruct, 0'u32, SpvDecOffset, 0'u32])

  b.emit(SpvOpTypeVoid, [tVoid])
  b.emit(SpvOpTypeFloat, [tF32, 32'u32])
  b.emit(SpvOpTypeVector, [tVec2, tF32, 2'u32])
  b.emit(SpvOpTypeVector, [tVec4, tF32, 4'u32])
  b.emit(SpvOpTypeStruct, [tPcStruct, tVec2])
  b.emit(SpvOpTypeFunction, [tFn, tVoid])
  b.emit(SpvOpTypePointer, [pInVec2, SpvStoreInput, tVec2])
  b.emit(SpvOpTypePointer, [pInVec4, SpvStoreInput, tVec4])
  b.emit(SpvOpTypePointer, [pInF32, SpvStoreInput, tF32])
  b.emit(SpvOpTypePointer, [pOutVec2, SpvStoreOutput, tVec2])
  b.emit(SpvOpTypePointer, [pOutVec4, SpvStoreOutput, tVec4])
  b.emit(SpvOpTypePointer, [pPcStruct, SpvStorePushConstant, tPcStruct])
  b.emit(SpvOpTypePointer, [pPcVec2, SpvStorePushConstant, tVec2])

  let tI32 = b.allocId()
  b.emit(21'u32, [tI32, 32'u32, 1'u32]) # OpTypeInt 32 signed
  let cZeroI = b.allocId(); let cZeroF = b.allocId(); let cOneF = b.allocId(); let cTwoF = b.allocId()
  b.emit(SpvOpConstant, [tI32, cZeroI, 0'u32])
  b.emit(SpvOpConstant, [tF32, cZeroF, 0'u32])
  b.emit(SpvOpConstant, [tF32, cOneF, cast[uint32](1.0'f32)])
  b.emit(SpvOpConstant, [tF32, cTwoF, cast[uint32](2.0'f32)])
  let cOne2 = b.allocId(); let cTwo2 = b.allocId()
  b.emit(SpvOpConstantComposite, [tVec2, cOne2, cOneF, cOneF])
  b.emit(SpvOpConstantComposite, [tVec2, cTwo2, cTwoF, cTwoF])

  b.emit(SpvOpVariable, [pInVec2, inPos, SpvStoreInput])
  b.emit(SpvOpVariable, [pInVec2, inUv, SpvStoreInput])
  b.emit(SpvOpVariable, [pInVec4, inCol, SpvStoreInput])
  b.emit(SpvOpVariable, [pInF32, inZ, SpvStoreInput])
  b.emit(SpvOpVariable, [pOutVec4, outGlPos, SpvStoreOutput])
  b.emit(SpvOpVariable, [pOutVec2, outUv, SpvStoreOutput])
  b.emit(SpvOpVariable, [pOutVec4, outCol, SpvStoreOutput])
  b.emit(SpvOpVariable, [pPcStruct, pcVar, SpvStorePushConstant])

  let lbl = b.allocId()
  let vPos = b.allocId(); let vUv = b.allocId(); let vCol = b.allocId(); let vZ = b.allocId()
  let pVp = b.allocId(); let vVp = b.allocId()
  let vNorm = b.allocId(); let vScaled = b.allocId(); let vNdc = b.allocId()
  let ndcX = b.allocId(); let ndcY = b.allocId(); let vFinal = b.allocId()

  b.emit(SpvOpFunction, [tVoid, fnMain, 0'u32, tFn])
  b.emit(SpvOpLabel, [lbl])
  b.emit(SpvOpLoad, [tVec2, vPos, inPos])
  b.emit(SpvOpLoad, [tVec2, vUv, inUv])
  b.emit(SpvOpLoad, [tVec4, vCol, inCol])
  b.emit(SpvOpLoad, [tF32, vZ, inZ])
  b.emit(SpvOpStore, [outUv, vUv])
  b.emit(SpvOpStore, [outCol, vCol])
  b.emit(SpvOpAccessChain, [pPcVec2, pVp, pcVar, cZeroI])
  b.emit(SpvOpLoad, [tVec2, vVp, pVp])
  b.emit(SpvOpFDiv, [tVec2, vNorm, vPos, vVp])
  b.emit(SpvOpFMul, [tVec2, vScaled, vNorm, cTwo2])
  b.emit(SpvOpFSub, [tVec2, vNdc, vScaled, cOne2])
  b.emit(SpvOpCompositeExtract, [tF32, ndcX, vNdc, 0'u32])
  b.emit(SpvOpCompositeExtract, [tF32, ndcY, vNdc, 1'u32])
  b.emit(SpvOpCompositeConstruct, [tVec4, vFinal, ndcX, ndcY, vZ, cOneF])
  b.emit(SpvOpStore, [outGlPos, vFinal])
  b.emit(SpvOpReturn, [])
  b.emit(SpvOpFunctionEnd, [])
  b.finish()

proc buildSolidFragSpirv*(): seq[uint32] =
  ## Fragment shader: outputs vCol (loc 1) to fragColor (loc 0).
  var b = initSpv()
  let fnMain = b.allocId()
  let inUv = b.allocId(); let inCol = b.allocId(); let outColor = b.allocId()

  b.emit(SpvOpCapability, [SpvCapShader])
  b.emit(SpvOpMemoryModel, [SpvAddrLogical, SpvMemGlsl450])
  b.emitStr(SpvOpEntryPoint, [SpvExecFrag, fnMain], "main", [inUv, inCol, outColor])
  b.emit(SpvOpExecutionMode, [fnMain, SpvExecOriginUpperLeft])
  b.emit(SpvOpDecorate, [inUv, SpvDecLocation, 0'u32])
  b.emit(SpvOpDecorate, [inCol, SpvDecLocation, 1'u32])
  b.emit(SpvOpDecorate, [outColor, SpvDecLocation, 0'u32])

  let tVoid = b.allocId(); let tF32 = b.allocId(); let tVec2 = b.allocId(); let tVec4 = b.allocId()
  let tFn = b.allocId(); let pInVec2 = b.allocId(); let pInVec4 = b.allocId(); let pOutVec4 = b.allocId()
  b.emit(SpvOpTypeVoid, [tVoid])
  b.emit(SpvOpTypeFloat, [tF32, 32'u32])
  b.emit(SpvOpTypeVector, [tVec2, tF32, 2'u32])
  b.emit(SpvOpTypeVector, [tVec4, tF32, 4'u32])
  b.emit(SpvOpTypeFunction, [tFn, tVoid])
  b.emit(SpvOpTypePointer, [pInVec2, SpvStoreInput, tVec2])
  b.emit(SpvOpTypePointer, [pInVec4, SpvStoreInput, tVec4])
  b.emit(SpvOpTypePointer, [pOutVec4, SpvStoreOutput, tVec4])

  b.emit(SpvOpVariable, [pInVec2, inUv, SpvStoreInput])
  b.emit(SpvOpVariable, [pInVec4, inCol, SpvStoreInput])
  b.emit(SpvOpVariable, [pOutVec4, outColor, SpvStoreOutput])

  let lbl = b.allocId(); let vCol = b.allocId()
  b.emit(SpvOpFunction, [tVoid, fnMain, 0'u32, tFn])
  b.emit(SpvOpLabel, [lbl])
  b.emit(SpvOpLoad, [tVec4, vCol, inCol])
  b.emit(SpvOpStore, [outColor, vCol])
  b.emit(SpvOpReturn, [])
  b.emit(SpvOpFunctionEnd, [])
  b.finish()

proc buildTexturedFragSpirv*(): seq[uint32] =
  ## Fragment shader: samples sampler2D (set 0, binding 0) at vUv * vCol.
  var b = initSpv()
  let fnMain = b.allocId()
  let inUv = b.allocId(); let inCol = b.allocId(); let outColor = b.allocId(); let uTex = b.allocId()

  b.emit(SpvOpCapability, [SpvCapShader])
  b.emit(SpvOpMemoryModel, [SpvAddrLogical, SpvMemGlsl450])
  b.emitStr(SpvOpEntryPoint, [SpvExecFrag, fnMain], "main", [inUv, inCol, outColor, uTex])
  b.emit(SpvOpExecutionMode, [fnMain, SpvExecOriginUpperLeft])
  b.emit(SpvOpDecorate, [inUv, SpvDecLocation, 0'u32])
  b.emit(SpvOpDecorate, [inCol, SpvDecLocation, 1'u32])
  b.emit(SpvOpDecorate, [outColor, SpvDecLocation, 0'u32])
  b.emit(SpvOpDecorate, [uTex, SpvDecDescriptorSet, 0'u32])
  b.emit(SpvOpDecorate, [uTex, SpvDecBinding, 0'u32])

  let tVoid = b.allocId(); let tF32 = b.allocId(); let tVec2 = b.allocId(); let tVec4 = b.allocId()
  let tImg = b.allocId(); let tSampImg = b.allocId()
  let tFn = b.allocId(); let pInVec2 = b.allocId(); let pInVec4 = b.allocId()
  let pOutVec4 = b.allocId(); let pSampImg = b.allocId()

  b.emit(SpvOpTypeVoid, [tVoid])
  b.emit(SpvOpTypeFloat, [tF32, 32'u32])
  b.emit(SpvOpTypeVector, [tVec2, tF32, 2'u32])
  b.emit(SpvOpTypeVector, [tVec4, tF32, 4'u32])
  # OpTypeImage: sampled=1, Dim=2D(1), depth=0, arrayed=0, MS=0, sampled=1, format=Unknown(0)
  b.emit(SpvOpTypeImage, [tImg, tF32, 1'u32, 0'u32, 0'u32, 0'u32, 1'u32, 0'u32])
  b.emit(SpvOpTypeSampledImage, [tSampImg, tImg])
  b.emit(SpvOpTypeFunction, [tFn, tVoid])
  b.emit(SpvOpTypePointer, [pInVec2, SpvStoreInput, tVec2])
  b.emit(SpvOpTypePointer, [pInVec4, SpvStoreInput, tVec4])
  b.emit(SpvOpTypePointer, [pOutVec4, SpvStoreOutput, tVec4])
  b.emit(SpvOpTypePointer, [pSampImg, SpvStoreUniformConstant, tSampImg])

  b.emit(SpvOpVariable, [pInVec2, inUv, SpvStoreInput])
  b.emit(SpvOpVariable, [pInVec4, inCol, SpvStoreInput])
  b.emit(SpvOpVariable, [pOutVec4, outColor, SpvStoreOutput])
  b.emit(SpvOpVariable, [pSampImg, uTex, SpvStoreUniformConstant])

  let lbl = b.allocId(); let vUv = b.allocId(); let vCol = b.allocId()
  let vSamp = b.allocId(); let vTexel = b.allocId(); let vOut = b.allocId()
  b.emit(SpvOpFunction, [tVoid, fnMain, 0'u32, tFn])
  b.emit(SpvOpLabel, [lbl])
  b.emit(SpvOpLoad, [tVec2, vUv, inUv])
  b.emit(SpvOpLoad, [tVec4, vCol, inCol])
  b.emit(SpvOpLoad, [tSampImg, vSamp, uTex])
  b.emit(SpvOpImageSampleImplicitLod, [tVec4, vTexel, vSamp, vUv])
  b.emit(SpvOpFMul, [tVec4, vOut, vTexel, vCol])
  b.emit(SpvOpStore, [outColor, vOut])
  b.emit(SpvOpReturn, [])
  b.emit(SpvOpFunctionEnd, [])
  b.finish()

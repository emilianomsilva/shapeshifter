## macOS SF Symbol rasterization via NSImage/NSBitmapImageRep.
## Layer 3 (backends): imports cocoa_abi and std/base64 (macOS target only).

when defined(macosx):
  import std/base64
  import ./cocoa_abi

  proc macSymbolPngBase64*(name: string): string =
    ## Renders an SF Symbol via NSImage -> PNG bytes (base64). "" on failure.
    let poolCls = objcGetClass("NSAutoreleasePool".cstring)
    let pool = if poolCls != nil:
      objcMsg0(objcMsg0(poolCls, selRegisterName("alloc".cstring)),
                selRegisterName("init".cstring))
    else:
      nil
    defer:
      if pool != nil: discard objcMsg0(pool, selRegisterName("drain".cstring))
    let strCls = objcGetClass("NSString".cstring)
    let imgCls = objcGetClass("NSImage".cstring)
    if strCls == nil or imgCls == nil: return ""
    let strAlloc = objcMsg0(strCls, selRegisterName("alloc".cstring))
    if strAlloc == nil: return ""
    let nsName = objcMsg1Ptr(strAlloc, selRegisterName("initWithUTF8String:".cstring),
                             cast[pointer](name.cstring))
    if nsName == nil: return ""
    defer: discard objcMsg0(nsName, selRegisterName("release".cstring))
    let img = objcMsg2Ptr(imgCls,
      selRegisterName("imageWithSystemSymbolName:accessibilityDescription:".cstring),
      nsName, nil)
    if img == nil: return ""
    let tiff = objcMsg0(img, selRegisterName("TIFFRepresentation".cstring))
    if tiff == nil: return ""
    let repCls = objcGetClass("NSBitmapImageRep".cstring)
    if repCls == nil: return ""
    let rep = objcMsg1Ptr(repCls, selRegisterName("imageRepWithData:".cstring), tiff)
    if rep == nil: return ""
    let png = objcMsg2U64(rep, selRegisterName("representationUsingType:properties:".cstring),
                          4'u64, 0'u64) ## NSPNGFileType = 4, properties = nil
    if png == nil: return ""
    let n = int(objcMsgGetU64(png, selRegisterName("length".cstring)))
    if n <= 0: return ""
    let bytes = cast[ptr UncheckedArray[uint8]](objcMsg0(png, selRegisterName("bytes".cstring)))
    if bytes == nil: return ""
    var raw = newString(n)
    for i in 0 ..< n: raw[i] = char(bytes[i])
    result = encode(raw)
else:
  proc macSymbolPngBase64*(name: string): string = ""

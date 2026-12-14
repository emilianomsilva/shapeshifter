## Pure-Nim Vulkan 1.x Dynamic Loader & Physical GPU Device Probe (ZERO SDL2 / ZERO vulkan-sdk header dependency).
## Layer 3 (backends): imports std/* ONLY.

import std/dynlib
import ./[vulkan_3d, vulkan_abi, vulkan_abi_pipe, vulkan_device, vulkan_pipeline, vulkan_renderer, vulkan_spirv, vulkan_swapchain]

export vulkan_3d, vulkan_abi, vulkan_abi_pipe, vulkan_device, vulkan_pipeline, vulkan_renderer, vulkan_spirv, vulkan_swapchain

type
  VulkanProbe* = object
    available*: bool
    apiMajor*, apiMinor*: uint32
    deviceCount*: int32
    primaryGpuName*: string

proc probeVulkanSupport*(): VulkanProbe =
  ## Dynamically probes libvulkan.so.1 / vulkan-1.dll and enumerates GPU physical devices cleanly.
  const LibName =
    when defined(windows): "vulkan-1.dll"
    elif defined(macosx): "libvulkan.1.dylib"
    else: "libvulkan.so.1"
  let lib = loadLib(LibName)
  if lib == nil:
    return VulkanProbe(available: false)
  defer: unloadLib(lib)

  let enumVer = cast[VkEnumVerProc](lib.symAddr("vkEnumerateInstanceVersion"))
  var rawVer = makeVkVersion(1, 0, 0)
  if enumVer != nil:
    discard enumVer(addr rawVer)
  result.apiMajor = (rawVer shr 22) and 0x7F'u32
  result.apiMinor = (rawVer shr 12) and 0x3FF'u32

  let createInst = cast[VkCreateInstProc](lib.symAddr("vkCreateInstance"))
  let destroyInst = cast[VkDestroyInstProc](lib.symAddr("vkDestroyInstance"))
  let enumPhys = cast[VkEnumPhysProc](lib.symAddr("vkEnumeratePhysicalDevices"))
  let getProps = cast[VkGetPhysPropsProc](lib.symAddr("vkGetPhysicalDeviceProperties"))
  if createInst == nil or destroyInst == nil or enumPhys == nil:
    return

  const VkIncomplete = 5'i32
  var appInfo = VkApplicationInfo(
    sType: 0'u32, pApplicationName: "shapeshifter".cstring,
    applicationVersion: 1'u32, pEngineName: "shapeshifter".cstring,
    engineVersion: 1'u32, apiVersion: makeVkVersion(1, 0, 0)
  )
  var instInfo = VkInstanceCreateInfo(sType: 1'u32, pApplicationInfo: addr appInfo)
  var inst: pointer = nil
  if createInst(addr instInfo, nil, addr inst) != VkSuccess or inst == nil:
    return
  defer: destroyInst(inst, nil)

  var cnt = 0'u32
  discard enumPhys(inst, addr cnt, nil)
  result.deviceCount = int32(cnt)
  if cnt > 0'u32 and getProps != nil:
    var devs = newSeq[pointer](int(cnt))
    let rc = enumPhys(inst, addr cnt, addr devs[0])
    if rc == VkSuccess or rc == VkIncomplete:
      var bestName = ""
      for i in 0 ..< int(cnt):
        var props = VkPhysicalDeviceProperties()
        getProps(devs[i], addr props)
        var nameStr = ""
        for ch in props.deviceName:
          if ch == '\0': break
          nameStr.add(ch)
        if bestName.len == 0 or props.deviceType == 2'u32:
          bestName = nameStr
          if props.deviceType == 2'u32: break
      result.primaryGpuName = bestName
  result.available = result.deviceCount > 0'i32

## Pure-Nim Vulkan 1.x Dynamic Loader & Physical GPU Device Probe (ZERO SDL2 / ZERO vulkan-sdk header dependency).
## Layer 3 (backends): imports std/* ONLY.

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
  var apiMajor, apiMinor: uint32 = 0'u32
  var primaryName = ""
  let cnt = probeVulkanDeviceInfo(apiMajor, apiMinor, primaryName)
  result = VulkanProbe(available: cnt > 0'i32, apiMajor: apiMajor, apiMinor: apiMinor,
                       deviceCount: cnt, primaryGpuName: primaryName)

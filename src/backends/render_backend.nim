## Unified GPU Render Backend Selector: Vulkan 1.x with OpenGL 3.3 Core Fallback (Layer 3 backends).
## Controlled via SHAPESHIFTER_BACKEND=vulkan|gl|auto (default: gl/auto, transparent GL fallback).

const
  HasVulkanBackend* = not defined(shapeshifterNoVulkan) and not defined(shapeshifterTiny)
  Has3DBackend* = not defined(shapeshifterNo3D) and not defined(shapeshifterTiny)

import std/[os, strutils]
import contracts/[draw_cmd, geometry, nodes, scene_types]
import ./[font_stb, platform_native, render_gl]
when Has3DBackend:
  import ./render_gl_3d
when HasVulkanBackend:
  import ./render_vulkan

type
  GpuBackendKind* = enum
    gbAuto
    gbOpenGl
    gbVulkan

  RenderBackend* = ref object
    activeKind*: GpuBackendKind
    gl*: GlRenderer
    when Has3DBackend:
      gl3d*: Gl3DRenderer
    when HasVulkanBackend:
      vkCtx*: VulkanDeviceContext
      vkSurf*: VkHandle
      vkSw*: VulkanSwapchain
      vk*: VulkanRenderer
      vk3d*: Vulkan3DRenderer
    lastW*, lastH*: int32

proc parseGpuBackend*(envVal: string): GpuBackendKind =
  case envVal.strip().toLowerAscii()
  of "vulkan", "vk": gbVulkan
  of "gl", "opengl": gbOpenGl
  else: gbAuto

proc selectGpuBackend*(): GpuBackendKind =
  parseGpuBackend(getEnv("SHAPESHIFTER_BACKEND"))

when HasVulkanBackend:
  proc tryInitVulkanForPlatform(plat: NativePlatform; font: FontEngine): RenderBackend =
    if plat == nil or not probeVulkanSupport().available:
      return nil
    let sz = plat.getSizes()
    var ctx: VulkanDeviceContext = nil
    var surf: VkHandle = 0'u64
    when defined(linux) or defined(bsd):
      if plat.useWayland and plat.wl != nil and plat.wl.dpy != nil:
        ctx = initVulkanDevice(["VK_KHR_surface", "VK_KHR_wayland_surface"], enableSwapchain = true)
        if ctx != nil: surf = ctx.createWaylandSurface(plat.wl.dpy, plat.wl.wlSurf)
      elif not plat.useWayland and plat.x11 != nil and plat.x11.dpy != nil:
        ctx = initVulkanDevice(["VK_KHR_surface", "VK_KHR_xlib_surface"], enableSwapchain = true)
        if ctx != nil: surf = ctx.createXlibSurface(plat.x11.dpy, plat.x11.win)
    elif defined(windows):
      if plat.win32 != nil and plat.win32.hwnd != nil:
        ctx = initVulkanDevice(["VK_KHR_surface", "VK_KHR_win32_surface"], enableSwapchain = true)
        if ctx != nil: surf = ctx.createWin32Surface(nil, plat.win32.hwnd)
    if ctx == nil or surf == 0'u64:
      if ctx != nil: ctx.destroy()
      return nil
    let sw = initVulkanSwapchain(ctx, surf, sz.drawableW, sz.drawableH)
    if sw == nil:
      ctx.destroySurface(surf); ctx.destroy(); return nil
    let vr = initVulkanRenderer(ctx, sw.renderPass, font)
    if vr == nil:
      sw.destroy(); ctx.destroySurface(surf); ctx.destroy(); return nil
    when Has3DBackend:
      let v3d = initVulkan3DRenderer()
    else:
      let v3d: Vulkan3DRenderer = nil
    result = RenderBackend(
      activeKind: gbVulkan, vkCtx: ctx, vkSurf: surf, vkSw: sw,
      vk: vr, vk3d: v3d, lastW: sz.drawableW, lastH: sz.drawableH
    )

proc initRenderBackend*(plat: NativePlatform; font: FontEngine;
                        want = selectGpuBackend()): RenderBackend =
  ## Initializes Vulkan when requested (`SHAPESHIFTER_BACKEND=vulkan`),
  ## falling back transparently to OpenGL 3.3 Core on any failure.
  when HasVulkanBackend:
    if want == gbVulkan:
      let vkRb = tryInitVulkanForPlatform(plat, font)
      if vkRb != nil:
        return vkRb
  else:
    discard want
  let gl = initGlRenderer(nativeGlGetProcAddress, font)
  when Has3DBackend:
    let gl3d = initGl3DRenderer(nativeGlGetProcAddress)
    result = RenderBackend(activeKind: gbOpenGl, gl: gl, gl3d: gl3d)
  else:
    result = RenderBackend(activeKind: gbOpenGl, gl: gl)

proc registerImages*(rb: RenderBackend; assets: openArray[ImageAsset]) =
  if rb == nil: return
  case rb.activeKind
  of gbVulkan:
    when HasVulkanBackend:
      if rb.vk != nil: rb.vk.registerImages(assets)
    else:
      discard
  of gbOpenGl, gbAuto:
    if rb.gl != nil: rb.gl.registerImages(assets)

proc renderFrame*(rb: RenderBackend; plat: NativePlatform;
                  logicalW, logicalH, drawableW, drawableH: int32;
                  clearColor: Color; cmds: openArray[DrawCmd];
                  scenes3d: openArray[tuple[frame: Scene3DFrame, clipRect: Rect]] = []) =
  if rb == nil: return
  case rb.activeKind
  of gbVulkan:
    when HasVulkanBackend:
      if rb.vkSw == nil: return
      if drawableW != rb.lastW or drawableH != rb.lastH:
        if rb.vkSw.recreate(drawableW, drawableH):
          rb.lastW = drawableW; rb.lastH = drawableH
        else:
          return
      if rb.vk != nil:
        ## preDrawCb runs synchronously inside renderFrame; borrow the
        ## openArray via pointer instead of deep-copying every Scene3DFrame.
        ## Build it once and reuse it on the out-of-date retry so the second
        ## attempt keeps the 3D scenes instead of dropping the callback.
        var preDraw: proc (vr: VulkanRenderer) {.closure.} = nil
        when Has3DBackend:
          if scenes3d.len > 0 and rb.vk3d != nil:
            type SceneItem = tuple[frame: Scene3DFrame, clipRect: Rect]
            let p3d = cast[ptr UncheckedArray[SceneItem]](unsafeAddr scenes3d[0])
            let n3d = scenes3d.len
            preDraw = proc (vr: VulkanRenderer) {.closure.} =
              for i in 0 ..< n3d:
                if p3d[i].clipRect.w > 2.0'f32 and p3d[i].clipRect.h > 2.0'f32:
                  rb.vk3d.renderScene3D(vr, p3d[i].frame, p3d[i].clipRect)
        else:
          discard
        var ok = rb.vk.renderFrame(rb.vkSw, logicalW, logicalH, drawableW, drawableH,
                                   clearColor, cmds, preDraw)
        if not ok and rb.vkSw.outOfDate:
          if rb.vkSw.recreate(drawableW, drawableH):
            rb.lastW = drawableW; rb.lastH = drawableH
            ok = rb.vk.renderFrame(rb.vkSw, logicalW, logicalH, drawableW, drawableH,
                                   clearColor, cmds, preDraw)
        discard ok
    else:
      discard
  of gbOpenGl, gbAuto:
    if rb.gl != nil:
      ## GL render-order contract (BE-05/BE-06): 2D main pass -> 3D scenes ->
      ## 2D overlay pass -> single final encode blit (finishFrame). 3D targets
      ## the shared frame FBO and linear pipeline so encodeFinal never erases it.
      rb.gl.beginFrame(logicalW, logicalH, drawableW, drawableH, clearColor)
      rb.gl.submitFrameCmds(cmds)
      when Has3DBackend:
        if rb.gl3d != nil:
          let targetFbo = rb.gl.renderTargetFbo()
          for s in scenes3d:
            if s.clipRect.w > 2.0'f32 and s.clipRect.h > 2.0'f32:
              rb.gl3d.renderScene3D(s.frame, logicalW, logicalH, drawableW, drawableH,
                                    s.clipRect, targetFbo, rb.gl.linearOn)
      else:
        discard scenes3d
      rb.gl.finishFrame()
    else:
      discard scenes3d
    if plat != nil: plat.swapBuffers()

proc destroy*(rb: RenderBackend) =
  if rb == nil: return
  case rb.activeKind
  of gbVulkan:
    when HasVulkanBackend:
      if rb.vk != nil: rb.vk.destroy(); rb.vk = nil
      if rb.vkSw != nil: rb.vkSw.destroy(); rb.vkSw = nil
      if rb.vkCtx != nil:
        if rb.vkSurf != 0'u64: rb.vkCtx.destroySurface(rb.vkSurf); rb.vkSurf = 0'u64
        rb.vkCtx.destroy(); rb.vkCtx = nil
    else:
      discard
  of gbOpenGl, gbAuto:
    if rb.gl != nil: rb.gl.destroy(); rb.gl = nil
    when Has3DBackend:
      if rb.gl3d != nil: rb.gl3d.destroy(); rb.gl3d = nil

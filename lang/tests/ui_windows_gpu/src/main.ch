// Standalone Windows Vulkan/WSI tests for ui_gpu.
//
// Imports only ui_gpu + cstd/std/ui/window (not ui_debug/ui_host/ui_kit) so
// this suite is independent of the aggregate UI app compile state. Run with
// the LLVM compiler (Compiler.exe): on this host a TCC-compiled binary raises
// a structured exception inside vkCreateInstance even for a hand-written C
// caller, so TCC here is only useful for syntax/link checks.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using namespace ui_gpu;

public namespace win_gpu_tests {

func chk(name : *char, cond : bool) : bool {
    if(!cond) {
        unsafe { printf("win_gpu FAIL %s\n", name) }
        return false
    }
    return true
}

func print_color(tag : *char, c : Color) {
    unsafe { printf("  %s = %u,%u,%u,%u\n", tag, c.r as int, c.g as int, c.b as int, c.a as int) }
}

// ── probe ──────────────────────────────────────────────────────────────────

public func probe_tests() : bool {
    var ok = true
    ok = chk("probe-layout", ui_gpu::vulkan_probe_layout_ok()) && ok
    ok = chk("offscreen-layout", ui_gpu::vulkan_offscreen_layout_ok()) && ok
    ok = chk("swapchain-layout", ui_gpu::vulkan_swapchain_layout_ok()) && ok
    ok = chk("window-layout", ui_gpu::vulkan_window_layout_ok()) && ok
    ok = chk("pipeline-layout", ui_gpu::vulkan_pipeline_layout_ok()) && ok
    ok = chk("texture-layout", ui_gpu::vulkan_texture_layout_ok()) && ok
    ok = chk("rect-layout", ui_gpu::vulkan_rect_layout_ok()) && ok
    ok = chk("glyph-layout", ui_gpu::vulkan_glyph_layout_ok()) && ok
    ok = chk("image-layout", ui_gpu::vulkan_image_layout_ok()) && ok
    ok = chk("scene-layout", ui_gpu::vulkan_scene_layout_ok()) && ok
    ok = chk("win32-surface-size", sizeof(VkWin32SurfaceCreateInfoKHR) == 40) && ok
    ok = chk("win32-surface-offsets",
             offsetof(VkWin32SurfaceCreateInfoKHR, s_type) == 0 &&
             offsetof(VkWin32SurfaceCreateInfoKHR, p_next) == 8 &&
             offsetof(VkWin32SurfaceCreateInfoKHR, flags) == 16 &&
             offsetof(VkWin32SurfaceCreateInfoKHR, hinstance) == 24 &&
             offsetof(VkWin32SurfaceCreateInfoKHR, hwnd) == 32) && ok

    var dl = ui_gpu::vulkan_result_device_loss(VkResult.ErrorDeviceLost)
    ok = chk("device-loss-map-lost", dl is Option.Some) && ok
    if(dl is Option.Some) {
        var Some(reason) = dl else return ok
        ok = chk("device-loss-map-lost-reason", reason == DeviceLossReason.Unknown) && ok
    }
    var doom = ui_gpu::vulkan_result_device_loss(VkResult.ErrorOutOfDeviceMemory)
    ok = chk("device-loss-map-oom", doom is Option.Some) && ok
    if(doom is Option.Some) {
        var Some(reason) = doom else return ok
        ok = chk("device-loss-map-oom-reason", reason == DeviceLossReason.OutOfMemory) && ok
    }
    var dood = ui_gpu::vulkan_result_device_loss(VkResult.ErrorOutOfDate)
    ok = chk("device-loss-map-ood", dood is Option.Some) && ok
    if(dood is Option.Some) {
        var Some(reason) = dood else return ok
        ok = chk("device-loss-map-ood-reason", reason == DeviceLossReason.SwapchainOutOfDate) && ok
    }
    ok = chk("device-loss-map-none", ui_gpu::vulkan_result_device_loss(VkResult.Success) is Option.None) && ok
    ok = chk("device-loss-helpers",
             ui_gpu::vulkan_result_is_device_lost(VkResult.ErrorDeviceLost) &&
             !ui_gpu::vulkan_result_is_device_lost(VkResult.Success) &&
             ui_gpu::vulkan_result_is_out_of_memory(VkResult.ErrorOutOfHostMemory) &&
             ui_gpu::vulkan_result_is_out_of_memory(VkResult.ErrorOutOfDeviceMemory) &&
             ui_gpu::vulkan_result_is_out_of_memory(VkResult.ErrorOutOfMemory)) && ok

    var missing = ui_gpu::probe_with_loader("/nonexistent/chemical-win-gpu/vulkan-1.dll")
    ok = chk("probe-missing-loader-status", missing.status == GpuProbeStatus.LoaderUnavailable) && ok
    ok = chk("probe-missing-loader-no-device",
             missing.count() == 0u32 && missing.device_total == 0u32 &&
             missing.device_listed == 0u32) && ok
    ok = chk("probe-missing-loader-typed", missing.error is Option.Some) && ok
    if(missing.error is Option.Some) {
        unsafe { printf("win_gpu missing loader msg: %s\n", missing.error_message().data()) }
    }

    var p = ui_gpu::probe()
    unsafe {
        printf("win_gpu probe status=%d loader=%s api=%u.%u.%u devices=%u msg='%s'\n",
               p.status as int, p.loader_name.data(),
               p.loader_api_major as int, p.loader_api_minor as int,
               p.loader_api_patch as int, p.device_total as int,
               p.error_message().data())
        fflush(null)
    }
    if(p.status != GpuProbeStatus.Ok) {
        ok = chk("probe-not-unsupported-on-windows",
                 p.status != GpuProbeStatus.UnsupportedPlatform) && ok
        ok = chk("probe-failure-has-error", p.error is Option.Some) && ok
        if(p.status == GpuProbeStatus.NoDevice || p.status == GpuProbeStatus.LoaderUnavailable) {
            unsafe { printf("win_gpu BLOCKED probe status=%d\n", p.status as int) }
            return ok
        }
        return false
    }
    ok = chk("probe-loader-name", p.loader_name.size() > 0u) && ok
    ok = chk("probe-has-devices", p.count() > 0u32) && ok
    ok = chk("probe-not-renderer-implemented", !p.renderer_implemented) && ok

    var hardware = 0u32
    var i = 0u32
    while(i < p.count()) {
        var d = p.devices.get_ptr(i)
        if(d == null) { return chk("probe-null-device", false) }
        unsafe {
            printf("win_gpu device[%u] '%s' kind=%d api=%u.%u.%u driver=0x%x vendor=0x%x device=0x%x queues=%u gfx=%d local=%lluMB\n",
                   i as int, d.name.data(), d.kind as int,
                   d.api_major as int, d.api_minor as int, d.api_patch as int,
                   d.driver_version as int, d.vendor_id as int, d.device_id as int,
                   d.queue_family_count as int, d.graphics_queue_family as int,
                   d.device_local_memory / (1024u64 * 1024u64))
            if(d.name.size() == 0u) { ok = chk("probe-device-name", false) && ok }
            if(d.api_major < 1u32) { ok = chk("probe-device-api", false) && ok }
            if(d.graphics_queue_family < 0i32 || d.graphics_queues == 0u32) {
                ok = chk("probe-device-graphics-queue", false) && ok
            }
            if(!d.software) { hardware = hardware + 1u32 }
        }
        i = i + 1u32
    }
    unsafe { printf("win_gpu probe hardware_devices=%u\n", hardware as int) }
    ok = chk("probe-hardware-device", hardware > 0u32) && ok

    var missing_entry = ui_gpu::probe_missing_entrypoint("vkChemicalWinGpuMissingEntryPoint")
    ok = chk("probe-missing-entry", missing_entry is Option.Some) && ok
    if(missing_entry is Option.Some) {
        var typed = false
        var Some(load_err) = missing_entry else return ok
        switch(load_err) {
            MissingSymbol(symbol) => {
                typed = symbol.equals_with_len("vkChemicalWinGpuMissingEntryPoint", 33u)
            }
            default => { }
        }
        ok = chk("probe-missing-entry-typed", typed) && ok
    }
    return ok
}

// ── offscreen ──────────────────────────────────────────────────────────────

public func offscreen_tests() : bool {
    var ok = true
    var color = Color.rgba(64u8, 128u8, 192u8, 255u8)
    var desc = GpuOffscreenDesc.make(160u32, 100u32, color)
    desc.selection = GpuOffscreenSelection.Auto
    desc.allow_software = false
    var img = ui_gpu::offscreen_clear(&desc)
    unsafe {
        printf("win_gpu offscreen status=%d device='%s' software=%d format=%d %ux%u bytes=%u total=%lluus msg='%s'\n",
               img.status as int, img.device_name.data(), img.software as int,
               img.format as int, img.width as int, img.height as int,
               img.bytes as int, img.total_micros, img.message.data())
        fflush(null)
    }
    if(img.status == GpuOffscreenStatus.NoDevice) {
        unsafe { printf("win_gpu BLOCKED offscreen no device\n") }
        return ok
    }
    ok = chk("offscreen-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("offscreen-extent", img.width == 160u32 && img.height == 100u32) && ok
    ok = chk("offscreen-bytes", img.bytes == 160u32 * 100u32 * 4u32 &&
                                img.pixels.size() == (img.bytes as usize)) && ok
    ok = chk("offscreen-exact-color", img.all_pixels_equal(color)) && ok
    if(!img.all_pixels_equal(color)) {
        print_color("first", img.rgba_at(0u32, 0u32))
        print_color("center", img.rgba_at(80u32, 50u32))
    }
    ok = chk("offscreen-hardware", !img.software) && ok
    ok = chk("offscreen-device-name", img.device_name.size() > 0u) && ok

    // BGRA8 target must still read back RGBA bytes.
    var bgra_desc = GpuOffscreenDesc.make(37u32, 23u32, Color.rgba(0u8, 255u8, 0u8, 255u8))
    bgra_desc.format = GpuOffscreenFormat.Bgra8Unorm
    var bgra = ui_gpu::offscreen_clear(&bgra_desc)
    unsafe {
        printf("win_gpu offscreen bgra status=%d format=%d msg='%s'\n",
               bgra.status as int, bgra.format as int, bgra.message.data())
    }
    if(bgra.ok()) {
        ok = chk("offscreen-bgra-format", bgra.format == GpuOffscreenFormat.Bgra8Unorm) && ok
        ok = chk("offscreen-bgra-color", bgra.all_pixels_equal(Color.rgba(0u8, 255u8, 0u8, 255u8))) && ok
    } else {
        ok = chk("offscreen-bgra-ok", false) && ok
    }

    var zero = GpuOffscreenDesc.make(0u32, 8u32, color)
    var zimg = ui_gpu::offscreen_clear(&zero)
    ok = chk("offscreen-zero-size", zimg.status == GpuOffscreenStatus.InvalidArgument) && ok
    return ok
}

// ── headless swapchain ─────────────────────────────────────────────────────

public func swapchain_tests() : bool {
    var ok = true
    var color = Color.rgba(32u8, 200u8, 96u8, 255u8)
    var desc = GpuSwapchainDesc.make(64u32, 48u32, color)
    desc.readback = true
    var f = ui_gpu::swapchain_present(&desc)
    unsafe {
        printf("win_gpu swapchain status=%d device='%s' software=%d format=%d extent=%ux%u images=%u acquired=%u presented=%u readback=%d bytes=%u total=%lluus msg='%s'\n",
               f.status as int, f.device_name.data(), f.software as int,
               f.format as int, f.width as int, f.height as int,
               f.image_count as int, f.acquired_count as int,
               f.presented_count as int, f.readback_available as int,
               f.readback_bytes as int, f.total_micros, f.message.data())
        fflush(null)
    }
    if(f.status == GpuSwapchainStatus.ExtensionUnavailable ||
       f.status == GpuSwapchainStatus.NoDevice ||
       f.status == GpuSwapchainStatus.UnsupportedPlatform) {
        unsafe { printf("win_gpu BLOCKED headless swapchain status=%d msg='%s'\n", f.status as int, f.message.data()) }
    } else {
        ok = chk("swapchain-ok", f.ok()) && ok
        if(f.ok()) {
            ok = chk("swapchain-presented", f.presented_count == 1u32 &&
                                            f.acquired_count == 1u32) && ok
            ok = chk("swapchain-readback", f.readback_available &&
                                           f.pixels.size() == (f.bytes_expected() as usize)) && ok
            ok = chk("swapchain-color", f.all_pixels_equal(color)) && ok
            if(!f.all_pixels_equal(color)) { print_color("swapfirst", f.rgba_at(0u32, 0u32)) }
        }
    }

    var lost = GpuSwapchainDesc.make(64u32, 48u32, color)
    lost.inject_device_lost = true
    var lost_f = ui_gpu::swapchain_present(&lost)
    ok = chk("swapchain-device-lost-typed",
             lost_f.status == GpuSwapchainStatus.DeviceLost && !lost_f.presented()) && ok
    var bad = GpuSwapchainDesc.make(64u32, 48u32, color)
    bad.loader_path = string("/nonexistent/chemical-win-gpu/vulkan-1.dll")
    var bad_f = ui_gpu::swapchain_present(&bad)
    ok = chk("swapchain-bad-loader", bad_f.status == GpuSwapchainStatus.LoaderUnavailable) && ok
    var no_surface = GpuSwapchainDesc.make(64u32, 48u32, color)
    no_surface.skip_surface_ext = true
    var ns = ui_gpu::swapchain_present(&no_surface)
    ok = chk("swapchain-no-surface-ext", ns.status == GpuSwapchainStatus.ExtensionUnavailable) && ok
    var no_swap = GpuSwapchainDesc.make(64u32, 48u32, color)
    no_swap.skip_swapchain_ext = true
    var nsw = ui_gpu::swapchain_present(&no_swap)
    ok = chk("swapchain-no-swapchain-ext", nsw.status == GpuSwapchainStatus.ExtensionUnavailable) && ok
    return ok
}

// ── graphics pipeline ──────────────────────────────────────────────────────

public func pipeline_tests() : bool {
    var ok = true
    var clear = Color.rgba(16u8, 32u8, 48u8, 255u8)
    var desc = GpuPipelineDesc.make(48u32, 32u32, clear)
    desc.selection = GpuPipelineSelection.Auto
    var img = ui_gpu::pipeline_draw(&desc)
    unsafe {
        printf("win_gpu pipeline status=%d device='%s' software=%d format=%d %ux%u draws=%u verts=%u vert_spv=%u/%08x frag_spv=%u/%08x distinct=%u total=%lluus msg='%s'\n",
               img.status as int, img.device_name.data(), img.software as int,
               img.format as int, img.width as int, img.height as int,
               img.draw_calls as int, img.vertices_per_draw as int,
               img.vertex_shader_bytes as int, img.vertex_shader_hash,
               img.fragment_shader_bytes as int, img.fragment_shader_hash,
               img.distinct_color_count() as int, img.total_micros,
               img.message.data())
        fflush(null)
    }
    if(img.status == GpuPipelineStatus.NoDevice) {
        unsafe { printf("win_gpu BLOCKED pipeline no device\n") }
        return ok
    }
    ok = chk("pipeline-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("pipeline-extent", img.width == 48u32 && img.height == 32u32) && ok
    ok = chk("pipeline-shader-bytes", img.vertex_shader_bytes == ui_gpu::SPIRV_FULLSCREEN_VERT_BYTES &&
                                       img.fragment_shader_bytes == ui_gpu::SPIRV_FULLSCREEN_FRAG_BYTES) && ok
    ok = chk("pipeline-shader-hashes", img.vertex_shader_hash == ui_gpu::SPIRV_FULLSCREEN_VERT_FNV1A &&
                                       img.fragment_shader_hash == ui_gpu::SPIRV_FULLSCREEN_FRAG_FNV1A) && ok
    ok = chk("pipeline-draw", img.draw_calls == 1u32 && img.vertices_per_draw == 3u32) && ok
    ok = chk("pipeline-distinct", img.distinct_color_count() == 4u32) && ok
    var qx0 = 48u32 / 4u32
    var qx1 = (48u32 * 3u32) / 4u32
    var qy0 = 32u32 / 4u32
    var qy1 = (32u32 * 3u32) / 4u32
    ok = chk("pipeline-tl", img.pixel_matches(qx0, qy0, Color.rgba(255u8, 0u8, 0u8, 255u8))) && ok
    ok = chk("pipeline-tr", img.pixel_matches(qx1, qy0, Color.rgba(0u8, 255u8, 0u8, 255u8))) && ok
    ok = chk("pipeline-bl", img.pixel_matches(qx0, qy1, Color.rgba(0u8, 0u8, 255u8, 255u8))) && ok
    ok = chk("pipeline-br", img.pixel_matches(qx1, qy1, Color.rgba(255u8, 255u8, 255u8, 255u8))) && ok
    if(!ok) {
        print_color("tl", img.rgba_at(qx0, qy0))
        print_color("tr", img.rgba_at(qx1, qy0))
        print_color("bl", img.rgba_at(qx0, qy1))
        print_color("br", img.rgba_at(qx1, qy1))
    }

    var tint = GpuPipelineDesc.make(48u32, 32u32, clear)
    tint.tint = Color.rgba(0u8, 255u8, 255u8, 255u8)
    var ti = ui_gpu::pipeline_draw(&tint)
    ok = chk("pipeline-tint-ok", ti.ok()) && ok
    if(ti.ok()) {
        ok = chk("pipeline-tint-tl", ti.pixel_matches(qx0, qy0, Color.rgba(0u8, 0u8, 0u8, 255u8))) && ok
        ok = chk("pipeline-tint-tr", ti.pixel_matches(qx1, qy0, Color.rgba(0u8, 255u8, 0u8, 255u8))) && ok
    }
    var bad = GpuPipelineDesc.make(16u32, 16u32, clear)
    bad.inject_bad_shader = true
    var bi = ui_gpu::pipeline_draw(&bad)
    ok = chk("pipeline-bad-shader", (bi.status == GpuPipelineStatus.ShaderModuleFailed ||
                                     bi.status == GpuPipelineStatus.ShaderInvalid) &&
                                    bi.pixels.size() == 0u) && ok
    return ok
}

// ── texture ────────────────────────────────────────────────────────────────

func make_image_pattern(w : u32, h : u32, seed : u32) : vector<u8> {
    var v = vector<u8>()
    v.resize((w as usize) * (h as usize) * 4u32)
    var d = v.mutable_data()
    var y = 0u32
    while(y < h) {
        var x = 0u32
        while(x < w) {
            var i = ((y * w + x) * 4u32) as usize
            unsafe {
                d[i] = (((x * 17u32 + y * 31u32 + seed) & 255u32)) as u8
                d[i + 1u32] = (((x * 7u32 + y * 13u32 + seed * 3u32) & 255u32)) as u8
                d[i + 2u32] = (((x * 29u32 + y * 5u32 + seed * 7u32) & 255u32)) as u8
                d[i + 3u32] = 255u8
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    return v
}

public func texture_tests() : bool {
    var ok = true
    var w = 8u32
    var h = 8u32
    var pattern = make_image_pattern(w, h, 17u32)
    var desc = GpuTextureDesc.make(w, h)
    desc.target = GpuTextureTarget.Offscreen
    desc.readback = true
    var img = ui_gpu::texture_sample(&desc, pattern.as_span())
    unsafe {
        printf("win_gpu texture status=%d device='%s' format=%d target=%d draws=%u bindings=%u total=%lluus msg='%s'\n",
               img.status as int, img.device_name.data(),
               img.target_format as int, img.target as int,
               img.draw_calls as int, img.descriptor_bindings as int,
               img.total_micros, img.message.data())
        fflush(null)
    }
    if(img.status == GpuTextureStatus.NoDevice) {
        unsafe { printf("win_gpu BLOCKED texture no device\n") }
        return ok
    }
    ok = chk("texture-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("texture-extent", img.width == w && img.height == h) && ok
    ok = chk("texture-bytes", img.bytes == w * h * 4u32) && ok
    ok = chk("texture-exact", img.exact_match(pattern.as_span())) && ok
    ok = chk("texture-draw", img.draw_calls == 1u32 && img.vertices_per_draw == 3u32) && ok
    ok = chk("texture-descriptor", img.descriptor_bindings == 1u32 && img.sampler_nearest) && ok

    var bad = GpuTextureDesc.make(w, h)
    bad.inject_bad_shader = true
    var bi = ui_gpu::texture_sample(&bad, pattern.as_span())
    ok = chk("texture-bad-shader", (bi.status == GpuTextureStatus.ShaderModuleFailed ||
                                    bi.status == GpuTextureStatus.ShaderInvalid) &&
                                   bi.pixels.size() == 0u) && ok

    // Headless target. On Windows this uses the hidden Win32 surface fallback
    // when the ICD lacks VK_EXT_headless_surface.
    var hw2 = 37u32
    var hh2 = 23u32
    var hpattern = make_image_pattern(hw2, hh2, 29u32)
    var hdesc = GpuTextureDesc.make(hw2, hh2)
    hdesc.target = GpuTextureTarget.Headless
    hdesc.readback = true
    hdesc.frames = 1u32
    var himg = ui_gpu::texture_sample(&hdesc, hpattern.as_span())
    unsafe {
        printf("win_gpu texture headless status=%d device='%s' extent=%ux%u surface=%d presented=%d frames=%u/%u bytes=%u total=%lluus msg='%s'\n",
               himg.status as int, himg.device_name.data(),
               himg.width as int, himg.height as int, himg.surface_created as int,
               himg.presented as int, himg.frames_presented as int,
               himg.frames_requested as int, himg.bytes as int,
               himg.total_micros, himg.message.data())
        fflush(null)
    }
    if(himg.status == GpuTextureStatus.NoDevice ||
       himg.status == GpuTextureStatus.ExtensionUnavailable) {
        unsafe { printf("win_gpu BLOCKED texture headless status=%d\n", himg.status as int) }
    } else {
        ok = chk("texture-headless-ok", himg.ok()) && ok
        if(himg.ok()) {
            ok = chk("texture-headless-surface", himg.surface_created && himg.presented) && ok
            ok = chk("texture-headless-extent", himg.width == hw2 && himg.height == hh2) && ok
            ok = chk("texture-headless-exact", himg.exact_match(hpattern.as_span())) && ok
        }
    }
    return ok
}

// ── rect / glyph / image batches ───────────────────────────────────────────

public func rect_tests() : bool {
    var ok = true
    var desc = GpuRectBatchDesc.make(64u32, 32u32)
    desc.clear = Color.rgba(8u8, 16u8, 24u8, 255u8)
    var rects = vector<GpuRect>()
    rects.push(GpuRect.make(Rect.new(4.0f, 4.0f, 16.0f, 16.0f), Color.rgba(220u8, 60u8, 70u8, 255u8)))
    rects.push(GpuRect.make(Rect.new(24.0f, 4.0f, 16.0f, 16.0f), Color.rgba(40u8, 200u8, 120u8, 255u8)))
    var img = ui_gpu::rect_batch_draw(&desc, rects.as_span())
    unsafe {
        printf("win_gpu rect status=%d device='%s' format=%d rects=%u/%u draws=%u verts=%u indices=%u total=%lluus msg='%s'\n",
               img.status as int, img.device_name.data(), img.format as int,
               img.rects_submitted as int, img.rect_count as int,
               img.draw_calls as int, img.vertex_count as int, img.index_count as int,
               img.total_micros, img.message.data())
        fflush(null)
    }
    if(img.status == GpuRectStatus.NoDevice) { return ok }
    ok = chk("rect-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("rect-counts", img.rects_submitted == 2u32 && img.draw_calls == 1u32) && ok
    ok = chk("rect-red", img.pixel_matches(8u32, 8u32, Color.rgba(220u8, 60u8, 70u8, 255u8))) && ok
    ok = chk("rect-green", img.pixel_matches(28u32, 8u32, Color.rgba(40u8, 200u8, 120u8, 255u8))) && ok
    ok = chk("rect-clear", img.pixel_matches(60u32, 28u32, Color.rgba(8u8, 16u8, 24u8, 255u8))) && ok
    return ok
}

public func glyph_tests() : bool {
    var ok = true
    var desc = GpuGlyphBatchDesc.make(16u32, 16u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    desc.atlas_width = 2u32
    desc.atlas_height = 2u32
    desc.atlas_page = 0u32
    var page = vector<u8>()
    page.resize(4u)
    var pd = page.mutable_data()
    unsafe {
        pd[0] = 255u8; pd[1] = 255u8; pd[2] = 255u8; pd[3] = 255u8
    }
    var glyphs = vector<GpuGlyph>()
    glyphs.push(GpuGlyph.make(4.0f, 4.0f, 8.0f, 8.0f, Color.rgba(200u8, 80u8, 40u8, 255u8),
                              0.0f, 0.0f, 1.0f, 1.0f, 0u32, 1.0f))
    var img = ui_gpu::glyph_batch_draw(&desc, page.as_span(), glyphs.as_span())
    unsafe {
        printf("win_gpu glyph status=%d device='%s' format=%d glyphs=%u/%u draws=%u indices=%u atlas=%ux%u bindings=%u total=%lluus msg='%s'\n",
               img.status as int, img.device_name.data(), img.format as int,
               img.glyphs_submitted as int, img.glyph_count as int,
               img.draw_calls as int, img.index_count as int,
               img.atlas_width as int, img.atlas_height as int,
               img.descriptor_bindings as int, img.total_micros,
               img.message.data())
        fflush(null)
    }
    if(img.status == GpuGlyphStatus.NoDevice) { return ok }
    ok = chk("glyph-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("glyph-counts", img.glyphs_submitted == 1u32 && img.draw_calls == 1u32) && ok
    ok = chk("glyph-color", img.pixel_matches(8u32, 8u32, Color.rgba(200u8, 80u8, 40u8, 255u8))) && ok
    ok = chk("glyph-clear", img.pixel_matches(0u32, 0u32, Color.rgba(0u8, 0u8, 0u8, 255u8))) && ok
    return ok
}

public func image_tests() : bool {
    var ok = true
    var desc = GpuImageBatchDesc.make(24u32, 24u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    desc.source_width = 2u32
    desc.source_height = 2u32
    desc.source_channels = 4u32
    desc.source_id = 0u32
    var source = vector<u8>()
    source.resize(16u)
    var sd = source.mutable_data()
    var y = 0u32
    while(y < 2u32) {
        var x = 0u32
        while(x < 2u32) {
            var i = ((y * 2u32 + x) * 4u32) as usize
            unsafe {
                sd[i] = 50u8; sd[i + 1u32] = 100u8; sd[i + 2u32] = 150u8; sd[i + 3u32] = 255u8
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    var quads = vector<GpuImageQuad>()
    quads.push(GpuImageQuad.make(Rect.new(4.0f, 4.0f, 16.0f, 16.0f),
                                 Rect.new(0.0f, 0.0f, 2.0f, 2.0f), 1.0f,
                                 ImageFilter.Nearest, 0u32))
    var img = ui_gpu::image_batch_draw(&desc, source.as_span(), quads.as_span())
    unsafe {
        printf("win_gpu image status=%d device='%s' format=%d quads=%u/%u draws=%u bindings=%u total=%lluus msg='%s'\n",
               img.status as int, img.device_name.data(), img.format as int,
               img.quads_submitted as int, img.quad_count as int,
               img.draw_calls as int, img.sampler_bindings as int,
               img.total_micros, img.message.data())
        fflush(null)
    }
    if(img.status == GpuImageStatus.NoDevice) { return ok }
    ok = chk("image-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("image-counts", img.quads_submitted == 1u32 && img.draw_calls == 1u32) && ok
    ok = chk("image-color", img.pixel_matches(8u32, 8u32, Color.rgba(50u8, 100u8, 150u8, 255u8))) && ok
    ok = chk("image-clear", img.pixel_matches(0u32, 0u32, Color.rgba(0u8, 0u8, 0u8, 255u8))) && ok
    return ok
}

// ── scene compositor ───────────────────────────────────────────────────────

public func scene_tests() : bool {
    var ok = true
    var desc = GpuSceneDesc.make(32u32, 16u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    desc.atlas_page = 0u32
    desc.atlas_width = 2u32
    desc.atlas_height = 2u32
    desc.source_id = 0u32
    desc.source_width = 2u32
    desc.source_height = 2u32
    desc.source_channels = 4u32
    var atlas = vector<u8>()
    atlas.resize(4u)
    var ad = atlas.mutable_data()
    unsafe { ad[0] = 255u8; ad[1] = 255u8; ad[2] = 255u8; ad[3] = 255u8 }
    var source = vector<u8>()
    source.resize(16u)
    var sd = source.mutable_data()
    var k = 0u32
    while(k < 4u32) {
        unsafe {
            sd[k * 4u32] = 90u8
            sd[k * 4u32 + 1u32] = 180u8
            sd[k * 4u32 + 2u32] = 45u8
            sd[k * 4u32 + 3u32] = 255u8
        }
        k = k + 1u32
    }
    var ops = vector<GpuSceneOp>()
    ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 10.0f, 16.0f), Color.rgba(220u8, 40u8, 40u8, 255u8)))
    ops.push(GpuSceneOp.glyph(Rect.new(11.0f, 0.0f, 10.0f, 16.0f), Color.rgba(40u8, 200u8, 80u8, 255u8),
                              0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 0u32))
    ops.push(GpuSceneOp.image(Rect.new(22.0f, 0.0f, 10.0f, 16.0f),
                              Rect.new(0.0f, 0.0f, 2.0f, 2.0f), 1.0f,
                              ImageFilter.Nearest, 0u32))
    var img = ui_gpu::scene_draw(&desc, atlas.as_span(), source.as_span(), ops.as_span())
    unsafe {
        printf("win_gpu scene status=%d device='%s' ops=%u rect=%u glyph=%u image=%u draws=%u pipelines=%u total=%lluus msg='%s'\n",
               img.status as int, img.device_name.data(), img.ops_submitted as int,
               img.rect_submitted as int, img.glyph_submitted as int,
               img.image_submitted as int, img.draw_calls as int,
               img.pipeline_count as int, img.total_micros, img.message.data())
        fflush(null)
    }
    if(img.status == GpuSceneStatus.NoDevice) { return ok }
    ok = chk("scene-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("scene-ops", img.ops_submitted == 3u32 && img.rect_submitted == 1u32 &&
                           img.glyph_submitted == 1u32 && img.image_submitted == 1u32) && ok
    ok = chk("scene-pipelines", img.pipeline_count == 3u32 && img.draw_calls == 3u32) && ok
    ok = chk("scene-rect-px", img.pixel_matches(4u32, 8u32, Color.rgba(220u8, 40u8, 40u8, 255u8))) && ok
    ok = chk("scene-glyph-px", img.pixel_matches(15u32, 8u32, Color.rgba(40u8, 200u8, 80u8, 255u8))) && ok
    ok = chk("scene-image-px", img.pixel_matches(26u32, 8u32, Color.rgba(90u8, 180u8, 45u8, 255u8))) && ok
    if(!ok) {
        print_color("rect", img.rgba_at(4u32, 8u32))
        print_color("glyph", img.rgba_at(15u32, 8u32))
        print_color("image", img.rgba_at(26u32, 8u32))
    }
    return ok
}

// ── multi-page glyph atlas / multi-source image batches ────────────────────

func solid_page(n : u32, value : u8) : vector<u8> {
    var v = vector<u8>()
    v.resize((n as usize) * (n as usize))
    var d = v.mutable_data()
    var i : u32 = 0u32
    while(i < n * n) {
        unsafe { d[i as usize] = value }
        i = i + 1u32
    }
    return v
}

func solid_rgba_source(w : u32, h : u32, c : Color, channels : u32) : vector<u8> {
    var v = vector<u8>()
    v.resize((w as usize) * (h as usize) * (channels as usize))
    var d = v.mutable_data()
    var i : u32 = 0u32
    while(i < w * h) {
        var o = (i as usize) * (channels as usize)
        unsafe {
            if(channels == 1u32) {
                d[o] = c.r
            } else {
                d[o] = c.r; d[o + 1u32] = c.g; d[o + 2u32] = c.b
                if(channels == 4u32) { d[o + 3u32] = c.a }
            }
        }
        i = i + 1u32
    }
    return v
}

public func multi_glyph_tests() : bool {
    var ok = true
    var pg0 = solid_page(2u32, 255u8)
    var pg1 = solid_page(2u32, 255u8)
    var pages = vector<GpuGlyphPage>()
    pages.push(GpuGlyphPage.make(0u32, 2u32, 2u32, pg0.as_span()))
    pages.push(GpuGlyphPage.make(1u32, 2u32, 2u32, pg1.as_span()))
    var glyphs = vector<GpuGlyph>()
    // Interleave pages: page 1, page 0, page 1 => three contiguous runs.
    glyphs.push(GpuGlyph.make(2.0f, 2.0f, 6.0f, 6.0f, Color.rgba(220u8, 40u8, 40u8, 255u8),
                              0.0f, 0.0f, 1.0f, 1.0f, 1u32, 1.0f))
    glyphs.push(GpuGlyph.make(10.0f, 2.0f, 6.0f, 6.0f, Color.rgba(40u8, 220u8, 40u8, 255u8),
                              0.0f, 0.0f, 1.0f, 1.0f, 0u32, 1.0f))
    glyphs.push(GpuGlyph.make(18.0f, 2.0f, 6.0f, 6.0f, Color.rgba(40u8, 40u8, 220u8, 255u8),
                              0.0f, 0.0f, 1.0f, 1.0f, 1u32, 1.0f))
    var desc = GpuGlyphBatchDesc.make(26u32, 12u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    var img = ui_gpu::glyph_batch_draw_pages(&desc, pages.as_span(), glyphs.as_span())
    unsafe {
        printf("win_gpu glyph multi status=%d pages=%u draws=%u glyphs=%u/%u total=%lluus msg='%s'\n",
               img.status as int, img.atlas_pages as int, img.draw_calls as int,
               img.glyphs_submitted as int, img.glyph_count as int,
               img.total_micros, img.message.data())
        fflush(null)
    }
    if(img.status == GpuGlyphStatus.NoDevice) { return ok }
    ok = chk("glyph-multi-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("glyph-multi-pages", img.atlas_pages == 2u32 && img.glyphs_submitted == 3u32) && ok
    ok = chk("glyph-multi-draws", img.draw_calls == 3u32) && ok
    ok = chk("glyph-multi-p1a", img.pixel_matches(4u32, 4u32, Color.rgba(220u8, 40u8, 40u8, 255u8))) && ok
    ok = chk("glyph-multi-p0", img.pixel_matches(12u32, 4u32, Color.rgba(40u8, 220u8, 40u8, 255u8))) && ok
    ok = chk("glyph-multi-p1b", img.pixel_matches(20u32, 4u32, Color.rgba(40u8, 40u8, 220u8, 255u8))) && ok
    // Missing page typed failure.
    var missing = vector<GpuGlyph>()
    missing.push(GpuGlyph.make(0.0f, 0.0f, 4.0f, 4.0f, Color.rgba(255u8, 255u8, 255u8, 255u8),
                               0.0f, 0.0f, 1.0f, 1.0f, 7u32, 1.0f))
    var ponly = vector<GpuGlyphPage>()
    ponly.push(GpuGlyphPage.make(0u32, 2u32, 2u32, pg0.as_span()))
    var bad = ui_gpu::glyph_batch_draw_pages(&desc, ponly.as_span(), missing.as_span())
    ok = chk("glyph-multi-missing-page", bad.status == GpuGlyphStatus.PageMismatch) && ok
    return ok
}

public func multi_image_tests() : bool {
    var ok = true
    var s0_px = solid_rgba_source(2u32, 2u32, Color.rgba(50u8, 100u8, 150u8, 255u8), 4u32)
    var s1_px = solid_rgba_source(2u32, 2u32, Color.rgba(150u8, 100u8, 50u8, 255u8), 4u32)
    var s2_px = solid_rgba_source(2u32, 2u32, Color.rgba(200u8, 200u8, 200u8, 255u8), 1u32)
    var sources = vector<GpuImageSource>()
    sources.push(GpuImageSource.make(0u32, 2u32, 2u32, 4u32, s0_px.as_span()))
    sources.push(GpuImageSource.make(1u32, 2u32, 2u32, 4u32, s1_px.as_span()))
    sources.push(GpuImageSource.make(2u32, 2u32, 2u32, 1u32, s2_px.as_span()))
    var quads = vector<GpuImageQuad>()
    quads.push(GpuImageQuad.make(Rect.new(2.0f, 2.0f, 6.0f, 6.0f),
                                 Rect.new(0.0f, 0.0f, 2.0f, 2.0f), 1.0f,
                                 ImageFilter.Nearest, 1u32))
    quads.push(GpuImageQuad.make(Rect.new(10.0f, 2.0f, 6.0f, 6.0f),
                                 Rect.new(0.0f, 0.0f, 2.0f, 2.0f), 1.0f,
                                 ImageFilter.Nearest, 2u32))
    quads.push(GpuImageQuad.make(Rect.new(18.0f, 2.0f, 6.0f, 6.0f),
                                 Rect.new(0.0f, 0.0f, 2.0f, 2.0f), 1.0f,
                                 ImageFilter.Nearest, 0u32))
    var desc = GpuImageBatchDesc.make(26u32, 12u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    var img = ui_gpu::image_batch_draw_sources(&desc, sources.as_span(), quads.as_span())
    unsafe {
        printf("win_gpu image multi status=%d sources=%u draws=%u quads=%u/%u total=%lluus msg='%s'\n",
               img.status as int, img.source_count as int, img.draw_calls as int,
               img.quads_submitted as int, img.quad_count as int,
               img.total_micros, img.message.data())
        fflush(null)
    }
    if(img.status == GpuImageStatus.NoDevice) { return ok }
    ok = chk("image-multi-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("image-multi-counts", img.source_count == 3u32 && img.quads_submitted == 3u32 &&
                                   img.draw_calls == 3u32) && ok
    ok = chk("image-multi-s1", img.pixel_matches(4u32, 4u32, Color.rgba(150u8, 100u8, 50u8, 255u8))) && ok
    ok = chk("image-multi-s2", img.pixel_matches(12u32, 4u32, Color.rgba(200u8, 200u8, 200u8, 255u8))) && ok
    ok = chk("image-multi-s0", img.pixel_matches(20u32, 4u32, Color.rgba(50u8, 100u8, 150u8, 255u8))) && ok
    // Missing source typed failure.
    var missing = vector<GpuImageQuad>()
    missing.push(GpuImageQuad.make(Rect.new(0.0f, 0.0f, 4.0f, 4.0f),
                                   Rect.new(0.0f, 0.0f, 2.0f, 2.0f), 1.0f,
                                   ImageFilter.Nearest, 9u32))
    var bad = ui_gpu::image_batch_draw_sources(&desc, sources.as_span(), missing.as_span())
    ok = chk("image-multi-missing-source", bad.status == GpuImageStatus.SourceMismatch) && ok
    return ok
}

public func multi_scene_tests() : bool {
    var ok = true
    var p0 = solid_page(2u32, 255u8)
    var p1 = solid_page(2u32, 255u8)
    var pages = vector<GpuGlyphPage>()
    pages.push(GpuGlyphPage.make(0u32, 2u32, 2u32, p0.as_span()))
    pages.push(GpuGlyphPage.make(1u32, 2u32, 2u32, p1.as_span()))
    var s0_px = solid_rgba_source(2u32, 2u32, Color.rgba(90u8, 180u8, 45u8, 255u8), 4u32)
    var s1_px = solid_rgba_source(2u32, 2u32, Color.rgba(30u8, 60u8, 210u8, 255u8), 4u32)
    var sources = vector<GpuImageSource>()
    sources.push(GpuImageSource.make(0u32, 2u32, 2u32, 4u32, s0_px.as_span()))
    sources.push(GpuImageSource.make(1u32, 2u32, 2u32, 4u32, s1_px.as_span()))
    var ops = vector<GpuSceneOp>()
    ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 6.0f, 10.0f), Color.rgba(220u8, 40u8, 40u8, 255u8)))
    ops.push(GpuSceneOp.glyph(Rect.new(7.0f, 0.0f, 6.0f, 10.0f), Color.rgba(40u8, 200u8, 80u8, 255u8),
                              0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 1u32))
    ops.push(GpuSceneOp.glyph(Rect.new(14.0f, 0.0f, 6.0f, 10.0f), Color.rgba(200u8, 200u8, 40u8, 255u8),
                              0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 0u32))
    ops.push(GpuSceneOp.image(Rect.new(21.0f, 0.0f, 6.0f, 10.0f),
                              Rect.new(0.0f, 0.0f, 2.0f, 2.0f), 1.0f,
                              ImageFilter.Nearest, 1u32))
    ops.push(GpuSceneOp.image(Rect.new(28.0f, 0.0f, 6.0f, 10.0f),
                              Rect.new(0.0f, 0.0f, 2.0f, 2.0f), 1.0f,
                              ImageFilter.Nearest, 0u32))
    var desc = GpuSceneDesc.make(36u32, 12u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    var img = ui_gpu::scene_draw_pages(&desc, pages.as_span(), sources.as_span(), ops.as_span())
    unsafe {
        printf("win_gpu scene multi status=%d atlas_pages=%u sources=%u ops=%u descriptors=%u draws=%u total=%lluus msg='%s'\n",
               img.status as int, img.atlas_pages as int, img.source_count as int,
               img.ops_submitted as int, img.descriptor_sets as int,
               img.draw_calls as int, img.total_micros, img.message.data())
        fflush(null)
    }
    if(img.status == GpuSceneStatus.NoDevice) { return ok }
    ok = chk("scene-multi-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("scene-multi-counts", img.atlas_pages == 2u32 && img.source_count == 2u32 &&
                                   img.ops_submitted == 5u32 && img.pipeline_count == 3u32 &&
                                   img.descriptor_sets == 4u32 && img.draw_calls == 5u32) && ok
    ok = chk("scene-multi-rect", img.pixel_matches(3u32, 5u32, Color.rgba(220u8, 40u8, 40u8, 255u8))) && ok
    ok = chk("scene-multi-glyph-p1", img.pixel_matches(10u32, 5u32, Color.rgba(40u8, 200u8, 80u8, 255u8))) && ok
    ok = chk("scene-multi-glyph-p0", img.pixel_matches(17u32, 5u32, Color.rgba(200u8, 200u8, 40u8, 255u8))) && ok
    ok = chk("scene-multi-image-s1", img.pixel_matches(24u32, 5u32, Color.rgba(30u8, 60u8, 210u8, 255u8))) && ok
    ok = chk("scene-multi-image-s0", img.pixel_matches(31u32, 5u32, Color.rgba(90u8, 180u8, 45u8, 255u8))) && ok
    var bad_ops = vector<GpuSceneOp>()
    bad_ops.push(GpuSceneOp.glyph(Rect.new(0.0f, 0.0f, 4.0f, 4.0f), Color.rgba(255u8, 255u8, 255u8, 255u8),
                                  0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 9u32))
    var bad = ui_gpu::scene_draw_pages(&desc, pages.as_span(), sources.as_span(), bad_ops.as_span())
    ok = chk("scene-multi-missing-page", bad.status == GpuSceneStatus.PageMismatch) && ok
    return ok
}

// ── nine-slice decomposition + GPU image batch parity ───────────────────────

func nine_command(handle : ImageHandle, rect : Rect, filter : ImageFilter,
                  ns : NineSlice) : ui_internal::DisplayCommand {
    return ui_internal::DisplayCommand {
        kind : ui_internal::DisplayCommandKind.Image, rect : rect,
        p0 : Point.zero(), p1 : Point.zero(), radius : 0.0f, width : 0.0f,
        opacity : 1.0f, color : Color.rgba(255u8, 255u8, 255u8, 255u8),
        transform : Transform2D.identity(), clip : Rect.zero(), has_clip : false,
        text : "", text_style : TextStyle {
            family : FontFamily.Ui, family_name : "", size : 14.0f,
            weight : FontWeight.Regular, italic : false,
            line_height : 20.0f / 14.0f, letter_spacing : 0.0f,
            features : TextFeatures { ligatures : false, tabular_numbers : false,
                slashed_zero : false, stylistic_set : 0u8, raw_tags : zeroed<[0]u32>() },
            tab_size : 4u8
        },
        baseline : 0.0f, layer : 0u8, z : 0i32, path_index : 0u32,
        has_path_gradient : false, text_transformed : false,
        stroke_cap : 0u8, stroke_join : 0u8, gradient_index : 0u32,
        image : handle, image_fit : ImageFit.Fill, image_filter : filter,
        nine_slice : ns, icon : IconId.zero(), glyph_start : 0u32, glyph_count : 0u32
    }
}

func solid_rgba_grid4(colors : &[Color]) : vector<u8> {
    var v = vector<u8>()
    v.resize(16u32 * 4u32)
    var d = v.mutable_data()
    var i : u32 = 0u32
    while(i < 16u32) {
        var c = colors[i as usize]
        var o = (i as usize) * 4u32
        unsafe { d[o] = c.r; d[o + 1u32] = c.g; d[o + 2u32] = c.b; d[o + 3u32] = c.a }
        i = i + 1u32
    }
    return v
}

public func nine_slice_tests() : bool {
    var ok = true
    var info = ui_internal::ImageRasterInfo {
        pixels : null, width : 16u32, height : 16u32, channels : 4u32,
        opaque : true, valid : true
    }
    var handle = ImageHandle.zero()
    var box = Rect.new(4.0f, 4.0f, 20.0f, 20.0f)
    var ns = NineSlice.make(4.0f, 4.0f, 4.0f, 4.0f, 4.0f, 4.0f, 4.0f, 4.0f, false)
    var cmd = nine_command(handle, box, ImageFilter.Nearest, ns)
    // Existing helper keeps returning None for active nine-slice.
    ok = chk("nine-existing-none",
             GpuImageQuad.from_display_command(&cmd, info, 0u32) is Option.None) && ok
    var qopt = GpuImageQuad.from_display_command_quads(&cmd, info, 0u32)
    ok = chk("nine-quads-some", qopt is Option.Some) && ok
    if(qopt is Option.Some) {
        var Some(quads) = qopt else return false
        ok = chk("nine-quads-count", quads.size() == 9u) && ok
        if(quads.size() == 9u) {
            var corner = quads.get_ptr(0u)
            var center = quads.get_ptr(4u)
            if(corner == null || center == null) { return false }
            unsafe {
                ok = chk("nine-quads-corner",
                         corner.src.x == 0.0f && corner.src.y == 0.0f &&
                         corner.src.w == 4.0f && corner.src.h == 4.0f &&
                         corner.dst.x == 4.0f && corner.dst.y == 4.0f &&
                         corner.dst.w == 4.0f && corner.dst.h == 4.0f) && ok
                ok = chk("nine-quads-center",
                         center.src.x == 4.0f && center.src.y == 4.0f &&
                         center.src.w == 8.0f && center.src.h == 8.0f &&
                         center.dst.x == 8.0f && center.dst.y == 8.0f &&
                         center.dst.w == 12.0f && center.dst.h == 12.0f) && ok
            }
        }
    }
    // Tiled center expands into repeated source-tile quads.
    var nst = NineSlice.make(4.0f, 4.0f, 4.0f, 4.0f, 4.0f, 4.0f, 4.0f, 4.0f, true)
    var tile_cmd = nine_command(handle, box, ImageFilter.Nearest, nst)
    var tq = GpuImageQuad.from_display_command_quads(&tile_cmd, info, 0u32)
    ok = chk("nine-tile-some", tq is Option.Some) && ok
    if(tq is Option.Some) {
        var Some(tquads) = tq else return false
        // 8 fixed edge quads + center 12x12 tiled by 8x8 => 2x2=4 tiles => 12.
        ok = chk("nine-tile-count", tquads.size() == 12u) && ok
    }

    // GPU exact parity: 4x4 source with distinct corner/edge/center colors,
    // 3x3 nine-slice stretched into 20x20; opaque nearest texels stay exact.
    var colors = vector<Color>()
    colors.push(Color.rgba(220u8, 40u8, 40u8, 255u8))      // corner TL
    colors.push(Color.rgba(40u8, 220u8, 40u8, 255u8))      // top-middle
    colors.push(Color.rgba(40u8, 220u8, 40u8, 255u8))
    colors.push(Color.rgba(40u8, 40u8, 220u8, 255u8))      // corner TR
    colors.push(Color.rgba(200u8, 200u8, 40u8, 255u8))     // left-middle
    colors.push(Color.rgba(90u8, 90u8, 90u8, 255u8))       // center
    colors.push(Color.rgba(90u8, 90u8, 90u8, 255u8))
    colors.push(Color.rgba(200u8, 40u8, 200u8, 255u8))     // right-middle
    colors.push(Color.rgba(200u8, 200u8, 40u8, 255u8))
    colors.push(Color.rgba(90u8, 90u8, 90u8, 255u8))
    colors.push(Color.rgba(90u8, 90u8, 90u8, 255u8))
    colors.push(Color.rgba(200u8, 40u8, 200u8, 255u8))
    colors.push(Color.rgba(40u8, 200u8, 200u8, 255u8))     // corner BL
    colors.push(Color.rgba(40u8, 200u8, 200u8, 255u8))
    colors.push(Color.rgba(40u8, 200u8, 200u8, 255u8))
    colors.push(Color.rgba(240u8, 240u8, 240u8, 255u8))    // corner BR
    var src_px = solid_rgba_grid4(colors.as_span())
    var info2 = ui_internal::ImageRasterInfo {
        pixels : src_px.mutable_data(), width : 4u32, height : 4u32,
        channels : 4u32, opaque : true, valid : true
    }
    var ns4 = NineSlice.make(1.0f, 1.0f, 1.0f, 1.0f, 4.0f, 4.0f, 4.0f, 4.0f, false)
    var c2 = nine_command(handle, Rect.new(0.0f, 0.0f, 16.0f, 16.0f),
                          ImageFilter.Nearest, ns4)
    var q2 = GpuImageQuad.from_display_command_quads(&c2, info2, 0u32)
    if(q2 is Option.None) { return chk("nine-gpu-quads", false) && ok }
    var Some(nqs) = q2 else return false
    ok = chk("nine-gpu-quad-count", nqs.size() == 9u) && ok
    var desc = GpuImageBatchDesc.make(16u32, 16u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    desc.source_width = 4u32
    desc.source_height = 4u32
    desc.source_channels = 4u32
    var img = ui_gpu::image_batch_draw(&desc, src_px.as_span(), nqs.as_span())
    unsafe {
        printf("win_gpu nine-slice gpu status=%d quads=%u draws=%u total=%lluus msg='%s'\n",
               img.status as int, img.quads_submitted as int, img.draw_calls as int,
               img.total_micros, img.message.data())
        fflush(null)
    }
    if(img.status == GpuImageStatus.NoDevice) { return ok }
    ok = chk("nine-gpu-ok", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("nine-gpu-quads-submitted", img.quads_submitted == 9u32 && img.draw_calls == 1u32) && ok
    // Corners: 1x1 source corners stretched to 4x4 destination corners.
    ok = chk("nine-gpu-tl", img.pixel_matches(1u32, 1u32, Color.rgba(220u8, 40u8, 40u8, 255u8))) && ok
    ok = chk("nine-gpu-tr", img.pixel_matches(14u32, 1u32, Color.rgba(40u8, 40u8, 220u8, 255u8))) && ok
    ok = chk("nine-gpu-bl", img.pixel_matches(1u32, 14u32, Color.rgba(40u8, 200u8, 200u8, 255u8))) && ok
    ok = chk("nine-gpu-br", img.pixel_matches(14u32, 14u32, Color.rgba(240u8, 240u8, 240u8, 255u8))) && ok
    // Top-middle 2x1 source stretched over 8x4 destination.
    ok = chk("nine-gpu-top", img.pixel_matches(8u32, 1u32, Color.rgba(40u8, 220u8, 40u8, 255u8))) && ok
    // Center 2x2 source stretched to 8x8: left/right center columns take the
    // corresponding source columns' first texel colors at their interior.
    ok = chk("nine-gpu-center-left", img.pixel_matches(5u32, 8u32, Color.rgba(90u8, 90u8, 90u8, 255u8))) && ok
    ok = chk("nine-gpu-center-right", img.pixel_matches(10u32, 8u32, Color.rgba(90u8, 90u8, 90u8, 255u8))) && ok

    // Bilinear nine-slice: same quads with bilinear filter must produce the
    // same interior solid-center color and blended edge texels within tolerance
    // of the 8-bit GPU/CPU bilinear blend.
    var c3 = nine_command(handle, Rect.new(0.0f, 0.0f, 16.0f, 16.0f),
                          ImageFilter.Bilinear, ns4)
    var q3 = GpuImageQuad.from_display_command_quads(&c3, info2, 0u32)
    if(q3 is Option.None) { return chk("nine-bilinear-quads", false) && ok }
    var Some(bqs) = q3 else return false
    var bimg = ui_gpu::image_batch_draw(&desc, src_px.as_span(), bqs.as_span())
    unsafe {
        printf("win_gpu nine-slice bilinear status=%d quads=%u msg='%s'\n",
               bimg.status as int, bimg.quads_submitted as int,
               bimg.message.data())
        fflush(null)
    }
    if(bimg.status != GpuImageStatus.NoDevice) {
        ok = chk("nine-bilinear-ok", bimg.ok()) && ok
        if(bimg.ok()) {
            // Center interior away from texel transitions remains the center color.
            ok = chk("nine-bilinear-center", bimg.pixel_matches(8u32, 8u32, Color.rgba(90u8, 90u8, 90u8, 255u8))) && ok
            // At destination center (between source texels 1 and 2), bilinear
            // blends the two center columns/rows; check it is non-clear and
            // within the expected 50/50 blend tolerance of the distinct edges.
            // For this symmetric source the 2x2 center averages to the center
            // gray at midpoint, within one UNORM step.
            var mid = bimg.rgba_at(8u32, 8u32)
            ok = chk("nine-bilinear-mid-near-gray", mid.r >= 89u8 && mid.r <= 91u8 &&
                                                     mid.g >= 89u8 && mid.g <= 91u8 &&
                                                     mid.b >= 89u8 && mid.b <= 91u8) && ok
            // CPU bilinear reference over the same nine-slice quads: for each
            // pixel center find its quad, map into source texel space, sample
            // 4 texels with clamp-to-edge bilinear weights, and compare.
            var max_delta : i32 = 0i32
            var bad_channels : u32 = 0u32
            var qdata = bqs.data()
            var gpu_px = bimg.pixels.data()
            var sc = src_px.data()
            var py : u32 = 0u32
            while(py < 16u32) {
                var px : u32 = 0u32
                while(px < 16u32) {
                    var qidx : i32 = -1i32
                    var qi : usize = 0u
                    while(qi < bqs.size()) {
                        unsafe {
                            var d = qdata[qi].dst
                            if((px as float + 0.5f) >= d.x &&
                               (px as float + 0.5f) < d.x + d.w &&
                               (py as float + 0.5f) >= d.y &&
                               (py as float + 0.5f) < d.y + d.h) {
                                qidx = qi as i32
                                break
                            }
                        }
                        qi = qi + 1u
                    }
                    if(qidx >= 0i32) {
                        var q = unsafe(&qdata[qidx as usize])
                        var dx = unsafe(q.dst.x)
                        var dy = unsafe(q.dst.y)
                        var dw = unsafe(q.dst.w)
                        var dh = unsafe(q.dst.h)
                        var sxr = unsafe(q.src.x)
                        var syr = unsafe(q.src.y)
                        var swr = unsafe(q.src.w)
                        var shr = unsafe(q.src.h)
                        var tx = (sxr + ((px as float + 0.5f - dx) / dw) * swr) - 0.5f
                        var ty = (syr + ((py as float + 0.5f - dy) / dh) * shr) - 0.5f
                        if(tx < 0.0f) { tx = 0.0f }
                        if(ty < 0.0f) { ty = 0.0f }
                        if(tx > 3.0f) { tx = 3.0f }
                        if(ty > 3.0f) { ty = 3.0f }
                        var x0 = tx as i32
                        var y0 = ty as i32
                        var x1 = x0 + 1i32
                        if(x1 > 3i32) { x1 = 3i32 }
                        var y1 = y0 + 1i32
                        if(y1 > 3i32) { y1 = 3i32 }
                        var fx = tx - (x0 as float)
                        var fy = ty - (y0 as float)
                        var outi = ((py * 16u32 + px) * 4u32) as usize
                        var ch : u32 = 0u32
                        while(ch < 4u32) {
                            var i00 = ((y0 as u32 * 4u32 + x0 as u32) * 4u32 + ch) as usize
                            var i10 = ((y0 as u32 * 4u32 + x1 as u32) * 4u32 + ch) as usize
                            var i01 = ((y1 as u32 * 4u32 + x0 as u32) * 4u32 + ch) as usize
                            var i11 = ((y1 as u32 * 4u32 + x1 as u32) * 4u32 + ch) as usize
                            var c00 = unsafe(sc[i00]) as float
                            var c10 = unsafe(sc[i10]) as float
                            var c01 = unsafe(sc[i01]) as float
                            var c11 = unsafe(sc[i11]) as float
                            var top = c00 + (c10 - c00) * fx
                            var bot = c01 + (c11 - c01) * fx
                            var expect = top + (bot - top) * fy
                            var got = unsafe(gpu_px[outi + (ch as usize)]) as i32
                            var dlt = got - (expect + 0.5f) as i32
                            if(dlt < 0i32) { dlt = 0i32 - dlt }
                            if(dlt > max_delta) { max_delta = dlt }
                            if(dlt > 2i32) { bad_channels = bad_channels + 1u32 }
                            ch = ch + 1u32
                        }
                    }
                    px = px + 1u32
                }
                py = py + 1u32
            }
            unsafe {
                printf("win_gpu nine-slice bilinear cpu-parity max_delta=%d over2=%u\n",
                       max_delta, bad_channels as int)
            }
            ok = chk("nine-bilinear-cpu-parity", bad_channels == 0u32 && max_delta <= 2i32) && ok
        }
    }
    // Transform rejection preserved.
    var xf = nine_command(handle, Rect.new(0.0f, 0.0f, 16.0f, 16.0f),
                          ImageFilter.Nearest, ns4)
    xf.transform = Transform2D.scale(2.0f, 2.0f)
    ok = chk("nine-transform-none",
             GpuImageQuad.from_display_command_quads(&xf, info2, 0u32) is Option.None) && ok
    return ok
}

// ── GPU effect primitives vs CPU Rasterizer parity ─────────────────────────

func effect_text_style() : TextStyle {
    return TextStyle {
        family : FontFamily.Ui, family_name : "", size : 14.0f,
        weight : FontWeight.Regular, italic : false,
        line_height : 20.0f / 14.0f, letter_spacing : 0.0f,
        features : TextFeatures { ligatures : false, tabular_numbers : false,
            slashed_zero : false, stylistic_set : 0u8, raw_tags : zeroed<[0]u32>() },
        tab_size : 4u8
    }
}

func effect_base_cmd(kind : ui_internal::DisplayCommandKind) : ui_internal::DisplayCommand {
    return ui_internal::DisplayCommand {
        kind : kind, rect : Rect.zero(), p0 : Point.zero(), p1 : Point.zero(),
        radius : 0.0f, width : 0.0f, opacity : 1.0f,
        color : Color.rgba(255u8, 255u8, 255u8, 255u8),
        transform : Transform2D.identity(), clip : Rect.zero(), has_clip : false,
        text : "", text_style : effect_text_style(), baseline : 0.0f,
        layer : 0u8, z : 0i32, path_index : 0u32, has_path_gradient : false,
        text_transformed : false, stroke_cap : 0u8, stroke_join : 0u8,
        gradient_index : 0u32, image : ImageHandle.zero(), image_fit : ImageFit.Fill,
        image_filter : ImageFilter.Nearest, nine_slice : NineSlice.none(),
        icon : IconId.zero(), glyph_start : 0u32, glyph_count : 0u32
    }
}

func effect_cpu(list : &ui_internal::DisplayList, w : u32, h : u32, clear : Color) : vector<u8> {
    var buf = ui_internal::ColorBuffer.new(w, h)
    unsafe(ui_internal::raster_fill(&raw mut buf, clear))
    var raster = unsafe(ui_internal::Rasterizer.new(&raw mut buf))
    var _ = raster.render_tile(list, Rect.new(0.0f, 0.0f, w as float, h as float), false)
    var out = vector<u8>()
    out.resize(buf.pixels.size())
    var od = out.mutable_data()
    var bd = buf.pixels.data()
    var i : size_t = 0u
    while(i < buf.pixels.size()) {
        unsafe { od[i] = bd[i] }
        i = i + 1u
    }
    return out
}

func effect_cpu_atlas(list : &ui_internal::DisplayList, w : u32, h : u32,
                      clear : Color, atlas : *mut ui_internal::GlyphAtlas) : vector<u8> {
    var buf = ui_internal::ColorBuffer.new(w, h)
    unsafe(ui_internal::raster_fill(&raw mut buf, clear))
    var raster = unsafe(ui_internal::Rasterizer.new_with_atlas(&raw mut buf, atlas))
    var _ = raster.render_tile(list, Rect.new(0.0f, 0.0f, w as float, h as float), false)
    var out = vector<u8>()
    out.resize(buf.pixels.size())
    var od = out.mutable_data()
    var bd = buf.pixels.data()
    var i : size_t = 0u
    while(i < buf.pixels.size()) {
        unsafe { od[i] = bd[i] }
        i = i + 1u
    }
    return out
}

func effect_parity(name : *char, gpu : &GpuSceneResult, cpu : &vector<u8>, tol : u32) : bool {
    if(!gpu.ok()) {
        unsafe { printf("win_gpu effect %s status=%d msg='%s'\n", name, gpu.status as int,
                        gpu.message.data()) }
        return false
    }
    var over = gpu.channels_over_tolerance(cpu.as_span(), tol)
    var maxd = gpu.max_channel_delta(cpu.as_span())
    unsafe {
        printf("win_gpu effect %s status=%d ops=%u draws=%u max_delta=%u over%u=%u\n",
               name, gpu.status as int, gpu.ops_submitted as int,
               gpu.draw_calls as int, maxd, tol as int, over as int)
        if(over != 0u32) {
            var shown = 0u32
            var pi = 0u32
            var total = gpu.width * gpu.height
            var cdata = cpu.data()
            while(pi < total && shown < 4u32) {
                var o = (pi * 4u32) as usize
                var gr = unsafe(cdata[o]) as i32
                var gg = unsafe(cdata[o + 1u]) as i32
                var gb = unsafe(cdata[o + 2u]) as i32
                var ga = unsafe(cdata[o + 3u]) as i32
                var got = gpu.rgba_at(pi % gpu.width, pi / gpu.width)
                var dr = (got.r as i32) - gr
                if(dr < 0i32) { dr = 0i32 - dr }
                var dg = (got.g as i32) - gg
                if(dg < 0i32) { dg = 0i32 - dg }
                var db = (got.b as i32) - gb
                if(db < 0i32) { db = 0i32 - db }
                var da = (got.a as i32) - ga
                if(da < 0i32) { da = 0i32 - da }
                if(dr > (tol as i32) || dg > (tol as i32) ||
                   db > (tol as i32) || da > (tol as i32)) {
                    printf("  diff x=%u y=%u gpu=%u,%u,%u,%u cpu=%d,%d,%d,%d\n",
                           pi % gpu.width, pi / gpu.width,
                           got.r as int, got.g as int, got.b as int, got.a as int,
                           gr, gg, gb, ga)
                    shown = shown + 1u32
                }
                pi = pi + 1u32
            }
        }
        fflush(null)
    }
    return over == 0u32
}

func effect_desc(w : u32, h : u32, clear : Color) : GpuSceneDesc {
    var desc = GpuSceneDesc.make(w, h)
    desc.clear = clear
    desc.atlas_page = 0u32
    desc.atlas_width = 2u32
    desc.atlas_height = 2u32
    desc.source_id = 0u32
    desc.source_width = 2u32
    desc.source_height = 2u32
    desc.source_channels = 4u32
    return desc
}

public func effect_primitive_tests() : bool {
    var ok = true
    var dummy = vector<u8>()
    dummy.resize(4u32)
    var clear = Color.rgba(24u8, 28u8, 36u8, 255u8)

    // Rounded rectangle (analytic AA coverage matching cpu ui_round_cov).
    {
        var ds = ui_internal::DisplayState.new(8u32)
        var c = effect_base_cmd(ui_internal::DisplayCommandKind.RoundedRect)
        c.rect = Rect.new(8.0f, 8.0f, 40.0f, 28.0f)
        c.radius = 10.0f
        c.color = Color.rgba(220u8, 60u8, 80u8, 255u8)
        ds.list.commands.push(c)
        var cpu = effect_cpu(&ds.list, 64u32, 48u32, clear)
        var ops = vector<GpuSceneOp>()
        ops.push(GpuSceneOp.rounded_rect(c.rect, c.radius, c.color, c.opacity))
        var desc = effect_desc(64u32, 48u32, clear)
        var img = ui_gpu::scene_draw(&desc, dummy.as_span(), dummy.as_span(), ops.as_span())
        if(img.status != GpuSceneStatus.NoDevice) {
            ok = chk("effect-rounded-ok", img.ok()) && ok
            ok = chk("effect-rounded-counts", img.rounded_ops == 1u32 &&
                                              img.rounded_submitted == 1u32 &&
                                              img.draw_calls == 1u32 &&
                                              img.pipeline_count == 1u32) && ok
            ok = effect_parity("rounded", &img, &cpu, 1u32) && ok
        }
    }

    // Rounded border.
    {
        var ds = ui_internal::DisplayState.new(8u32)
        var c = effect_base_cmd(ui_internal::DisplayCommandKind.Border)
        c.rect = Rect.new(6.0f, 6.0f, 44.0f, 32.0f)
        c.radius = 8.0f
        c.width = 3.0f
        c.color = Color.rgba(60u8, 210u8, 120u8, 255u8)
        ds.list.commands.push(c)
        var cpu = effect_cpu(&ds.list, 64u32, 48u32, clear)
        var ops = vector<GpuSceneOp>()
        ops.push(GpuSceneOp.border(c.rect, c.radius, c.width, c.color, c.opacity))
        var desc = effect_desc(64u32, 48u32, clear)
        var img = ui_gpu::scene_draw(&desc, dummy.as_span(), dummy.as_span(), ops.as_span())
        if(img.status != GpuSceneStatus.NoDevice) {
            ok = chk("effect-border-ok", img.ok() && img.border_submitted == 1u32) && ok
            ok = effect_parity("border", &img, &cpu, 1u32) && ok
        }
    }

    // Straight lines. Endpoints are placed outside the target so cpu's round
    // caps (12-gon contours whose winding cancels the body overlap) and the
    // GPU capsule caps are not inside the compared frame: the visible stroke
    // body matches the cpu 4x4 supersampled stroke polygon. On-canvas round
    // caps are a documented cpu winding artifact and are not claimed as exact.
    {
        var ds = ui_internal::DisplayState.new(8u32)
        var c = effect_base_cmd(ui_internal::DisplayCommandKind.Line)
        c.p0 = Point.new(-10.0f, 14.0f)
        c.p1 = Point.new(80.0f, 14.0f)
        c.width = 4.0f
        c.color = Color.rgba(40u8, 180u8, 220u8, 255u8)
        ds.list.commands.push(c)
        var cpu = effect_cpu(&ds.list, 64u32, 32u32, clear)
        var ops = vector<GpuSceneOp>()
        ops.push(GpuSceneOp.line(c.p0, c.p1, c.width, c.color, c.opacity))
        var desc = effect_desc(64u32, 32u32, clear)
        var img = ui_gpu::scene_draw(&desc, dummy.as_span(), dummy.as_span(), ops.as_span())
        if(img.status != GpuSceneStatus.NoDevice) {
            ok = chk("effect-line-ok", img.ok() && img.line_submitted == 1u32) && ok
            ok = effect_parity("line-h", &img, &cpu, 1u32) && ok
        }
    }
    {
        var ds = ui_internal::DisplayState.new(8u32)
        var c = effect_base_cmd(ui_internal::DisplayCommandKind.Line)
        c.p0 = Point.new(-12.0f, 2.0f)
        c.p1 = Point.new(76.0f, 30.0f)
        c.width = 5.0f
        c.color = Color.rgba(230u8, 120u8, 40u8, 255u8)
        ds.list.commands.push(c)
        var cpu = effect_cpu(&ds.list, 64u32, 32u32, clear)
        var ops = vector<GpuSceneOp>()
        ops.push(GpuSceneOp.line(c.p0, c.p1, c.width, c.color, c.opacity))
        var desc = effect_desc(64u32, 32u32, clear)
        var img = ui_gpu::scene_draw(&desc, dummy.as_span(), dummy.as_span(), ops.as_span())
        if(img.status != GpuSceneStatus.NoDevice) {
            ok = chk("effect-line-diag-ok", img.ok() && img.line_submitted == 1u32) && ok
            ok = effect_parity("line-diag", &img, &cpu, 2u32) && ok
        }
    }

    // Linear gradient (2 stops) and three-stop radial gradient, plus rounded
    // gradient coverage using the same 4x4 supersampling as cpu draw_gradient.
    {
        var ds = ui_internal::DisplayState.new(8u32)
        var stops = vector<GradientStop>()
        stops.push(GradientStop { offset : 0.0f, color : Color.rgba(240u8, 40u8, 40u8, 255u8) })
        stops.push(GradientStop { offset : 1.0f, color : Color.rgba(40u8, 40u8, 240u8, 255u8) })
        var gi : u32 = 0u32
        unsafe {
            gi = ds.list.gradients.size() as u32
            ds.list.gradients.push(Gradient.Linear(Point.new(8.0f, 8.0f), Point.new(48.0f, 8.0f), stops))
        }
        var gc = effect_base_cmd(ui_internal::DisplayCommandKind.Gradient)
        gc.rect = Rect.new(8.0f, 8.0f, 40.0f, 20.0f)
        gc.gradient_index = gi
        ds.list.commands.push(gc)
        var cpu = effect_cpu(&ds.list, 64u32, 36u32, clear)
        var ops = vector<GpuSceneOp>()
        ops.push(GpuSceneOp.linear_gradient(gc.rect, Point.new(8.0f, 8.0f),
                                            Point.new(48.0f, 8.0f), stops.as_span()))
        var desc = effect_desc(64u32, 36u32, clear)
        var img = ui_gpu::scene_draw(&desc, dummy.as_span(), dummy.as_span(), ops.as_span())
        if(img.status != GpuSceneStatus.NoDevice) {
            ok = chk("effect-linear-ok", img.ok() && img.gradient_submitted == 1u32) && ok
            ok = effect_parity("gradient-linear", &img, &cpu, 1u32) && ok
        }
    }
    {
        var ds = ui_internal::DisplayState.new(8u32)
        var stops = vector<GradientStop>()
        stops.push(GradientStop { offset : 0.0f, color : Color.rgba(250u8, 220u8, 40u8, 255u8) })
        stops.push(GradientStop { offset : 0.5f, color : Color.rgba(40u8, 200u8, 120u8, 255u8) })
        stops.push(GradientStop { offset : 1.0f, color : Color.rgba(20u8, 40u8, 180u8, 255u8) })
        var gi : u32 = 0u32
        unsafe {
            gi = ds.list.gradients.size() as u32
            ds.list.gradients.push(Gradient.Radial(Point.new(32.0f, 22.0f), 22.0f, stops))
        }
        var gc = effect_base_cmd(ui_internal::DisplayCommandKind.Gradient)
        gc.rect = Rect.new(10.0f, 4.0f, 44.0f, 36.0f)
        gc.radius = 8.0f
        gc.gradient_index = gi
        ds.list.commands.push(gc)
        var cpu = effect_cpu(&ds.list, 64u32, 44u32, clear)
        var ops = vector<GpuSceneOp>()
        ops.push(GpuSceneOp.radial_gradient(gc.rect, Point.new(32.0f, 22.0f), 22.0f,
                                            stops.as_span(), 1.0f, 8.0f))
        var desc = effect_desc(64u32, 44u32, clear)
        var img = ui_gpu::scene_draw(&desc, dummy.as_span(), dummy.as_span(), ops.as_span())
        if(img.status != GpuSceneStatus.NoDevice) {
            ok = chk("effect-radial-ok", img.ok() && img.gradient_submitted == 1u32) && ok
            ok = effect_parity("gradient-radial-round", &img, &cpu, 1u32) && ok
        }
    }

    // Outer shadow (analytic erf coverage).
    {
        var ds = ui_internal::DisplayState.new(8u32)
        var c = effect_base_cmd(ui_internal::DisplayCommandKind.Shadow)
        c.rect = Rect.new(16.0f, 12.0f, 28.0f, 18.0f)
        c.radius = 6.0f
        c.color = Color.rgba(0u8, 0u8, 0u8, 200u8)
        c.p0 = Point.new(3.0f, 4.0f)
        c.p1 = Point.new(10.0f, 2.0f)
        ds.list.commands.push(c)
        var cpu = effect_cpu(&ds.list, 64u32, 48u32, clear)
        var ops = vector<GpuSceneOp>()
        ops.push(GpuSceneOp.shadow(c.rect, c.radius, c.p0, c.p1.x, c.p1.y, c.color, c.opacity))
        var desc = effect_desc(64u32, 48u32, clear)
        var img = ui_gpu::scene_draw(&desc, dummy.as_span(), dummy.as_span(), ops.as_span())
        if(img.status != GpuSceneStatus.NoDevice) {
            ok = chk("effect-shadow-ok", img.ok() && img.shadow_submitted == 1u32) && ok
            ok = effect_parity("shadow", &img, &cpu, 1u32) && ok
        }
    }
    return ok
}

// ── display-list -> scene-op conversion parity (real ui DisplayList) ───────

func tiny_png_bytes() : vector<u8> {
    var raw : [136]u8 = [
        137u8,80u8,78u8,71u8,13u8,10u8,26u8,10u8,0u8,0u8,0u8,13u8,73u8,72u8,68u8,82u8,
        0u8,0u8,0u8,4u8,0u8,0u8,0u8,4u8,8u8,6u8,0u8,0u8,0u8,169u8,241u8,158u8,
        126u8,0u8,0u8,0u8,79u8,73u8,68u8,65u8,84u8,120u8,1u8,1u8,68u8,0u8,187u8,255u8,
        0u8,255u8,0u8,0u8,255u8,0u8,255u8,0u8,255u8,0u8,0u8,255u8,255u8,255u8,255u8,0u8,
        255u8,0u8,255u8,0u8,255u8,255u8,0u8,255u8,255u8,255u8,128u8,128u8,128u8,255u8,255u8,255u8,
        255u8,255u8,0u8,200u8,40u8,40u8,255u8,40u8,200u8,40u8,255u8,40u8,40u8,200u8,255u8,200u8,
        200u8,40u8,255u8,0u8,200u8,40u8,200u8,255u8,40u8,200u8,200u8,255u8,90u8,90u8,90u8,255u8,
        220u8,220u8,220u8,255u8,76u8,196u8,41u8,119u8,206u8,234u8,235u8,147u8,0u8,0u8,0u8,0u8,
        73u8,69u8,78u8,68u8,174u8,66u8,96u8,130u8
    ]
    var out = vector<u8>()
    out.reserve(136u)
    var i : u32 = 0u32
    while(i < 136u32) {
        out.push(raw[i as usize])
        i = i + 1u32
    }
    return out
}

func display_convert_report(name : *char, conv : &GpuDisplayScene) {
    unsafe {
        printf("win_gpu display-convert %s cmds=%u converted=%u skipped=%u ignored=%u path=%u icon=%u xform=%u grad=%u image=%u glyphs/q=%u pages=%u sources=%u ops=%u\n",
               name, conv.stats.commands_total as int,
               conv.stats.commands_converted as int,
               conv.stats.commands_skipped as int,
               conv.stats.ignored_control as int,
               conv.stats.unsupported_path as int,
               conv.stats.unsupported_icon as int,
               conv.stats.unsupported_transform as int,
               conv.stats.unsupported_gradient as int,
               conv.stats.unsupported_image as int,
               conv.stats.glyph_quads as int,
               conv.stats.glyph_pages as int,
               conv.stats.image_sources as int,
               conv.ops.size() as int)
        fflush(null)
    }
}

public func display_scene_tests() : bool {
    var ok = true
    var clear = Color.rgba(18u8, 22u8, 30u8, 255u8)

    // Scene A: a production-shaped DisplayList built with the real Painter.
    {
        var ds = ui_internal::DisplayState.new(32u32)
        var theme = Theme.light()
        var p = unsafe(ui_internal::new_painter(&raw mut ds.list, &raw mut theme,
                                         Size.new(96.0f, 64.0f)))
        p.rounded_rect(Rect.new(5.0f, 5.0f, 36.0f, 22.0f), 7.0f,
                       Color.rgba(70u8, 130u8, 230u8, 255u8))
        p.border(Rect.new(46.0f, 5.0f, 42.0f, 22.0f), 6.0f, 2.0f,
                 Color.rgba(80u8, 210u8, 120u8, 255u8))
        var stops = vector<GradientStop>()
        stops.push(GradientStop { offset : 0.0f, color : Color.rgba(240u8, 70u8, 40u8, 255u8) })
        stops.push(GradientStop { offset : 1.0f, color : Color.rgba(60u8, 40u8, 220u8, 255u8) })
        p.gradient_rounded_rect(Rect.new(5.0f, 32.0f, 36.0f, 24.0f), 6.0f,
                                Gradient.Linear(Point.new(5.0f, 32.0f), Point.new(41.0f, 32.0f), stops))
        var png = tiny_png_bytes()
        var state = ui_internal::image_store_load_bytes(png.as_span(), 9151u64)
        var handle = ImageHandle.zero()
        if(state is ImageState.Ready) {
            var Ready(h) = state else return false
            handle = h
            p.image_ex(handle, Rect.new(46.0f, 33.0f, 20.0f, 20.0f),
                       ImageFit.Fill, ImageFilter.Nearest, NineSlice.none())
        } else {
            unsafe { printf("win_gpu display-convert A image decode failed\n") }
        }
        p.shadow(Rect.new(70.0f, 32.0f, 18.0f, 14.0f), 4.0f,
                 Shadow { x : 2.0f, y : 3.0f, blur : 5.0f, spread : 1.0f,
                          color : Color.rgba(0u8, 0u8, 0u8, 150u8) })
        p.line(Point.new(-10.0f, 28.0f), Point.new(106.0f, 28.0f), 2.0f,
               Color.rgba(230u8, 190u8, 60u8, 255u8))

        var conv = unsafe(ui_gpu::display_scene_convert(&ds.list, &raw mut ds.atlas, 1.0f))
        display_convert_report("painter", &conv)
        ok = chk("display-painter-counts",
                 conv.stats.commands_converted == 6u32 &&
                 conv.stats.commands_skipped == 0u32 &&
                 conv.stats.image_sources >= 1u32) && ok
        var cpu = effect_cpu(&ds.list, 96u32, 64u32, clear)
        var desc = effect_desc(96u32, 64u32, clear)
        var img = unsafe(ui_gpu::scene_draw_display_list(&desc, &ds.list,
                                                  &raw mut ds.atlas, 1.0f))
        if(img.status != GpuSceneStatus.NoDevice) {
            ok = chk("display-painter-ok", img.ok()) && ok
            ok = chk("display-painter-ops", img.rect_ops + img.rounded_ops +
                     img.border_ops + img.gradient_ops + img.shadow_ops +
                     img.line_ops + img.image_ops == 6u32) && ok
            ok = effect_parity("display-painter", &img, &cpu, 2u32) && ok
        }
    }

    // Scene B: manual real DisplayCommands with translation transform, clip,
    // layer opacity fold, nine-slice image and radial gradient.
    {
        var ds = ui_internal::DisplayState.new(16u32)
        var tr = Transform2D.translate(4.0f, 3.0f)
        var clip = Rect.new(2.0f, 2.0f, 56.0f, 44.0f)
        var c1 = effect_base_cmd(ui_internal::DisplayCommandKind.RoundedRect)
        c1.rect = Rect.new(4.0f, 4.0f, 28.0f, 18.0f)
        c1.radius = 5.0f
        c1.color = Color.rgba(220u8, 80u8, 90u8, 220u8)
        c1.opacity = 0.75f
        c1.transform = tr
        c1.clip = clip; c1.has_clip = true
        ds.list.commands.push(c1)
        var c2 = effect_base_cmd(ui_internal::DisplayCommandKind.Border)
        c2.rect = Rect.new(6.0f, 6.0f, 24.0f, 16.0f)
        c2.radius = 4.0f
        c2.width = 2.0f
        c2.color = Color.rgba(60u8, 200u8, 220u8, 255u8)
        c2.transform = tr
        c2.clip = clip; c2.has_clip = true
        ds.list.commands.push(c2)
        var stops = vector<GradientStop>()
        stops.push(GradientStop { offset : 0.0f, color : Color.rgba(240u8, 200u8, 60u8, 255u8) })
        stops.push(GradientStop { offset : 1.0f, color : Color.rgba(40u8, 80u8, 220u8, 255u8) })
        var gi : u32 = 0u32
        unsafe {
            gi = ds.list.gradients.size() as u32
            ds.list.gradients.push(Gradient.Radial(Point.new(16.0f, 18.0f), 16.0f, stops))
        }
        var gc = effect_base_cmd(ui_internal::DisplayCommandKind.Gradient)
        gc.rect = Rect.new(4.0f, 8.0f, 28.0f, 24.0f)
        gc.radius = 4.0f
        gc.gradient_index = gi
        gc.transform = tr
        gc.clip = clip; gc.has_clip = true
        ds.list.commands.push(gc)
        var png = tiny_png_bytes()
        var state = ui_internal::image_store_load_bytes(png.as_span(), 9152u64)
        var handle = ImageHandle.zero()
        if(state is ImageState.Ready) {
            var Ready(h) = state else return false
            handle = h
            var ic = effect_base_cmd(ui_internal::DisplayCommandKind.Image)
            ic.rect = Rect.new(2.0f, 2.0f, 24.0f, 24.0f)
            ic.image = handle
            ic.image_fit = ImageFit.Fill
            ic.image_filter = ImageFilter.Nearest
            ic.nine_slice = NineSlice.make(1.0f, 1.0f, 1.0f, 1.0f, 3.0f, 3.0f, 3.0f, 3.0f, false)
            ic.transform = tr
            ic.clip = clip; ic.has_clip = true
            ds.list.commands.push(ic)
        }
        var lp = effect_base_cmd(ui_internal::DisplayCommandKind.LayerPush)
        lp.opacity = 0.5f
        ds.list.commands.push(lp)
        var lr = effect_base_cmd(ui_internal::DisplayCommandKind.Rect)
        lr.rect = Rect.new(36.0f, 8.0f, 18.0f, 14.0f)
        lr.color = Color.rgba(250u8, 120u8, 30u8, 255u8)
        ds.list.commands.push(lr)
        ds.list.commands.push(effect_base_cmd(ui_internal::DisplayCommandKind.LayerPop))
        var c3 = effect_base_cmd(ui_internal::DisplayCommandKind.Border)
        c3.rect = Rect.new(38.0f, 30.0f, 20.0f, 14.0f)
        c3.radius = 3.0f
        c3.width = 2.0f
        c3.color = Color.rgba(180u8, 180u8, 255u8, 255u8)
        ds.list.commands.push(c3)

        var conv = unsafe(ui_gpu::display_scene_convert(&ds.list, &raw mut ds.atlas, 1.0f))
        display_convert_report("clip-layer", &conv)
        ok = chk("display-clip-layer-counts",
                 conv.stats.commands_total == 8u32 &&
                 conv.stats.commands_converted == 6u32 &&
                 conv.stats.ignored_control == 2u32 &&
                 conv.stats.commands_skipped == 0u32 &&
                 conv.ops.size() == 14u) && ok
        var cpu = effect_cpu(&ds.list, 80u32, 56u32, clear)
        var desc = effect_desc(80u32, 56u32, clear)
        var img = unsafe(ui_gpu::scene_draw_display_list(&desc, &ds.list,
                                                  &raw mut ds.atlas, 1.0f))
        if(img.status != GpuSceneStatus.NoDevice) {
            ok = chk("display-clip-layer-ok", img.ok()) && ok
            ok = effect_parity("display-clip-layer", &img, &cpu, 2u32) && ok
        }
    }

    // Scene C: unsupported path/icon/transformed command accounting.
    {
        var ds = ui_internal::DisplayState.new(8u32)
        var pc = effect_base_cmd(ui_internal::DisplayCommandKind.Path)
        pc.color = Color.rgba(255u8, 255u8, 255u8, 255u8)
        ds.list.commands.push(pc)
        var ic = effect_base_cmd(ui_internal::DisplayCommandKind.Icon)
        ic.icon = IconId.make(1u32)
        ds.list.commands.push(ic)
        var rc = effect_base_cmd(ui_internal::DisplayCommandKind.Rect)
        rc.rect = Rect.new(1.0f, 1.0f, 10.0f, 10.0f)
        rc.transform = Transform2D.rotate(0.5f)
        ds.list.commands.push(rc)
        var conv = unsafe(ui_gpu::display_scene_convert(&ds.list, &raw mut ds.atlas, 1.0f))
        display_convert_report("unsupported", &conv)
        ok = chk("display-unsupported-stats",
                 conv.stats.commands_skipped == 3u32 &&
                 conv.stats.unsupported_path == 1u32 &&
                 conv.stats.unsupported_icon == 1u32 &&
                 conv.stats.unsupported_transform == 1u32 &&
                 conv.ops.size() == 0u) && ok
    }

    // Scene D: real GlyphAtlas page + GlyphQuad Text command conversion.
    {
        var ds = ui_internal::DisplayState.new(8u32)
        var bg = effect_base_cmd(ui_internal::DisplayCommandKind.Rect)
        bg.rect = Rect.new(0.0f, 0.0f, 64.0f, 40.0f)
        bg.color = Color.rgba(24u8, 28u8, 36u8, 255u8)
        ds.list.commands.push(bg)
        var set = ui_internal::text_font_set_new()
        var added = unsafe(ui_internal::text_font_set_add_path(&raw mut set,
            "C:\\Windows\\Fonts\\segoeui.ttf"))
        if(!added) {
            added = unsafe(ui_internal::text_font_set_add_path(&raw mut set,
                "C:\\Windows\\Fonts\\arial.ttf"))
        }
        if(!added) {
            unsafe { printf("win_gpu display-convert text skipped (no system font)\n") }
        } else {
            var font_ptr = unsafe(ui_internal::text_font_set_primary(&raw mut set))
            if(font_ptr == null) {
                unsafe { printf("win_gpu display-convert text skipped (no primary font)\n") }
            } else {
                var er = unsafe(ui_internal::glyph_atlas_get(&raw mut ds.atlas,
                    unsafe(&*font_ptr), 0x51u64, 0u16, 22.0f, 0u8))
                if(er is Result.Ok) {
                    var Ok(en) = er else return false
                    var ps = ds.atlas.page_pixel_size() as float
                    ds.list.glyphs.push(ui_internal::GlyphQuad {
                        entry : en, x : 12.0f, y : 8.0f,
                        color : Color.rgba(240u8, 230u8, 120u8, 255u8),
                        opacity : 1.0f,
                        u0 : (en.x as float) / ps, v0 : (en.y as float) / ps,
                        u1 : ((en.x + en.width) as float) / ps,
                        v1 : ((en.y + en.height) as float) / ps,
                        outcome : 1u8, span : 0u32, link : string_view(""),
                        decoration : 0u8,
                        background : Color.rgba(0u8, 0u8, 0u8, 0u8),
                        baseline : 0.0f, line_top : 0.0f, line_height : 0.0f,
                        font_size : 0.0f, pen_x : 0.0f, advance : 0.0f
                    })
                    var tc = effect_base_cmd(ui_internal::DisplayCommandKind.Text)
                    tc.glyph_start = 0u32
                    tc.glyph_count = 1u32
                    tc.color = Color.rgba(240u8, 230u8, 120u8, 255u8)
                    tc.clip = Rect.new(4.0f, 4.0f, 56.0f, 32.0f)
                    tc.has_clip = true
                    ds.list.commands.push(tc)
                    var conv = unsafe(ui_gpu::display_scene_convert(&ds.list,
                        &raw mut ds.atlas, 1.0f))
                    display_convert_report("text-glyph", &conv)
                    ok = chk("display-text-convert",
                             conv.stats.commands_converted == 2u32 &&
                             conv.stats.glyph_quads == 1u32 &&
                             conv.stats.glyph_pages == 1u32 &&
                             conv.ops.size() == 2u32) && ok
                    var cpu = effect_cpu_atlas(&ds.list, 64u32, 40u32, clear,
                                               &raw mut ds.atlas)
                    var desc = effect_desc(64u32, 40u32, clear)
                    var img = unsafe(ui_gpu::scene_draw_display_list(&desc, &ds.list,
                                                              &raw mut ds.atlas, 1.0f))
                    if(img.status != GpuSceneStatus.NoDevice) {
                        ok = chk("display-text-ok", img.ok() &&
                                 img.glyph_submitted == 1u32) && ok
                        ok = effect_parity("display-text-glyph", &img, &cpu, 2u32) && ok
                    }
                } else {
                    unsafe { printf("win_gpu display-convert text skipped (atlas glyph failed)\n") }
                }
            }
        }
    }
    return ok
}

// ── bounded device-loss/OOM recovery + CPU fallback ────────────────────────

public func recovery_tests() : bool {
    var ok = true
    var clear = Color.rgba(22u8, 26u8, 34u8, 255u8)

    // Scene/display-list recovery: injected submit DeviceLost and fence OOM
    // recover on a fresh device/resource set; persistent injection exhausts the
    // bound and returns the exact CPU Rasterizer fallback pixels.
    {
        var ds = ui_internal::DisplayState.new(16u32)
        var rc = effect_base_cmd(ui_internal::DisplayCommandKind.RoundedRect)
        rc.rect = Rect.new(4.0f, 4.0f, 34.0f, 22.0f)
        rc.radius = 6.0f
        rc.color = Color.rgba(200u8, 70u8, 90u8, 255u8)
        ds.list.commands.push(rc)
        var stops = vector<GradientStop>()
        stops.push(GradientStop { offset : 0.0f, color : Color.rgba(240u8, 200u8, 50u8, 255u8) })
        stops.push(GradientStop { offset : 1.0f, color : Color.rgba(30u8, 70u8, 210u8, 255u8) })
        var gi : u32 = 0u32
        unsafe {
            gi = ds.list.gradients.size() as u32
            ds.list.gradients.push(Gradient.Linear(Point.new(4.0f, 30.0f),
                                                   Point.new(38.0f, 30.0f), stops))
        }
        var gc = effect_base_cmd(ui_internal::DisplayCommandKind.Gradient)
        gc.rect = Rect.new(4.0f, 30.0f, 34.0f, 14.0f)
        gc.radius = 4.0f
        gc.gradient_index = gi
        ds.list.commands.push(gc)
        var bc = effect_base_cmd(ui_internal::DisplayCommandKind.Rect)
        bc.rect = Rect.new(42.0f, 4.0f, 16.0f, 40.0f)
        bc.color = Color.rgba(60u8, 200u8, 140u8, 255u8)
        ds.list.commands.push(bc)
        var cpu = effect_cpu(&ds.list, 64u32, 48u32, clear)

        var d1 = effect_desc(64u32, 48u32, clear)
        d1.inject_device_lost_submit_count = 1u8
        var r1 = unsafe(ui_gpu::scene_draw_display_list_recovering(&d1, &ds.list,
                                                            &raw mut ds.atlas, 1.0f))
        unsafe {
            printf("win_gpu recovery scene-lost status=%d attempts=%u fallback=%d last=%d\n",
                   r1.status as int, r1.gpu_attempts as int, r1.cpu_fallback as int,
                   r1.gpu_last_status as int)
        }
        ok = chk("recovery-scene-lost-ok", r1.ok() && !r1.cpu_fallback &&
                 r1.gpu_attempts == 2u32 &&
                 r1.gpu_last_status == GpuSceneStatus.Ok) && ok
        if(r1.ok()) { ok = effect_parity("recovery-scene-lost", &r1, &cpu, 2u32) && ok }

        var d2 = effect_desc(64u32, 48u32, clear)
        d2.inject_out_of_memory_fence_count = 1u8
        var r2 = unsafe(ui_gpu::scene_draw_display_list_recovering(&d2, &ds.list,
                                                            &raw mut ds.atlas, 1.0f))
        ok = chk("recovery-scene-oom-ok", r2.ok() && !r2.cpu_fallback &&
                 r2.gpu_attempts == 2u32 &&
                 r2.gpu_last_status == GpuSceneStatus.Ok) && ok
        if(r2.ok()) { ok = effect_parity("recovery-scene-oom", &r2, &cpu, 2u32) && ok }

        // Mixed submit lost + fence OOM consumes two attempts then succeeds.
        var d3 = effect_desc(64u32, 48u32, clear)
        d3.inject_device_lost_submit_count = 1u8
        d3.inject_out_of_memory_fence_count = 1u8
        var r3 = unsafe(ui_gpu::scene_draw_display_list_recovering(&d3, &ds.list,
                                                            &raw mut ds.atlas, 1.0f))
        ok = chk("recovery-scene-mixed-ok", r3.ok() && !r3.cpu_fallback &&
                 r3.gpu_attempts == 3u32) && ok

        // Persistent failure > bound -> real CPU Rasterizer fallback.
        var d4 = effect_desc(64u32, 48u32, clear)
        d4.inject_device_lost_submit_count = 10u8
        var r4 = unsafe(ui_gpu::scene_draw_display_list_recovering(&d4, &ds.list,
                                                            &raw mut ds.atlas, 1.0f))
        unsafe {
            printf("win_gpu recovery scene-fallback status=%d attempts=%u fallback=%d last=%d\n",
                   r4.status as int, r4.gpu_attempts as int, r4.cpu_fallback as int,
                   r4.gpu_last_status as int)
        }
        ok = chk("recovery-scene-fallback-ok", r4.ok() && r4.cpu_fallback &&
                 r4.gpu_attempts == GPU_FALLBACK_MAX_ATTEMPTS &&
                 r4.gpu_last_status == GpuSceneStatus.DeviceLost &&
                 r4.pixels.size() == cpu.size()) && ok
        if(r4.ok()) {
            ok = chk("recovery-scene-fallback-exact",
                     r4.channels_over_tolerance(cpu.as_span(), 0u32) == 0u32) && ok
        }
    }

    // Texture recovery: injected acquire DeviceLost recovers; persistent
    // present OOM falls back to the RGBA8 CPU copy; a following normal call
    // still succeeds (clean cleanup after failed attempts).
    {
        var w = 24u32
        var h = 18u32
        var pattern = make_image_pattern(w, h, 77u32)
        var d1 = GpuTextureDesc.make(w, h)
        d1.target = GpuTextureTarget.Headless
        d1.readback = true
        d1.frames = 1u32
        d1.inject_device_lost_acquire_count = 1u8
        var t1 = ui_gpu::texture_sample_recovering(&d1, pattern.as_span())
        unsafe {
            printf("win_gpu recovery texture-lost status=%d attempts=%u fallback=%d exact=%d\n",
                   t1.status as int, t1.gpu_attempts as int, t1.cpu_fallback as int,
                   t1.exact_match(pattern.as_span()) as int)
        }
        ok = chk("recovery-texture-lost-ok", t1.ok() && !t1.cpu_fallback &&
                 t1.gpu_attempts == 2u32 &&
                 t1.exact_match(pattern.as_span())) && ok
        var d2 = GpuTextureDesc.make(w, h)
        d2.target = GpuTextureTarget.Headless
        d2.readback = true
        d2.frames = 1u32
        d2.inject_out_of_memory_present_count = 10u8
        var t2 = ui_gpu::texture_sample_recovering(&d2, pattern.as_span())
        unsafe {
            printf("win_gpu recovery texture-fallback status=%d attempts=%u fallback=%d last=%d exact=%d\n",
                   t2.status as int, t2.gpu_attempts as int, t2.cpu_fallback as int,
                   t2.gpu_last_status as int, t2.exact_match(pattern.as_span()) as int)
        }
        ok = chk("recovery-texture-fallback-ok", t2.ok() && t2.cpu_fallback &&
                 t2.gpu_attempts == GPU_FALLBACK_MAX_ATTEMPTS &&
                 t2.gpu_last_status == GpuTextureStatus.OutOfMemory &&
                 t2.exact_match(pattern.as_span())) && ok
        var d3 = GpuTextureDesc.make(w, h)
        d3.target = GpuTextureTarget.Headless
        d3.readback = true
        d3.frames = 1u32
        var t3 = ui_gpu::texture_sample(&d3, pattern.as_span())
        ok = chk("recovery-texture-normal-after-fallback",
                 t3.ok() && !t3.cpu_fallback &&
                 t3.exact_match(pattern.as_span())) && ok
    }

    // Swapchain recovery: injected acquire DeviceLost retries; persistent
    // present OOM falls back to a CPU clear buffer; a normal call afterwards
    // still works.
    {
        var c = Color.rgba(40u8, 90u8, 160u8, 255u8)
        var d1 = GpuSwapchainDesc.make(32u32, 20u32, c)
        d1.readback = true
        d1.inject_device_lost_present_count = 1u8
        var s1 = ui_gpu::swapchain_present_recovering(&d1)
        unsafe {
            printf("win_gpu recovery swapchain-lost status=%d attempts=%u fallback=%d presented=%u\n",
                   s1.status as int, s1.gpu_attempts as int, s1.cpu_fallback as int,
                   s1.presented_count as int)
        }
        ok = chk("recovery-swapchain-lost-ok", s1.ok() && !s1.cpu_fallback &&
                 s1.gpu_attempts == 2u32 && s1.presented() &&
                 s1.all_pixels_equal(c)) && ok
        var d2 = GpuSwapchainDesc.make(32u32, 20u32, c)
        d2.readback = true
        d2.inject_out_of_memory_present_count = 10u8
        var s2 = ui_gpu::swapchain_present_recovering(&d2)
        unsafe {
            printf("win_gpu recovery swapchain-fallback status=%d attempts=%u fallback=%d last=%d equal=%d\n",
                   s2.status as int, s2.gpu_attempts as int, s2.cpu_fallback as int,
                   s2.gpu_last_status as int, s2.all_pixels_equal(c) as int)
        }
        ok = chk("recovery-swapchain-fallback-ok", s2.ok() && s2.cpu_fallback &&
                 s2.gpu_attempts == GPU_FALLBACK_MAX_ATTEMPTS &&
                 s2.gpu_last_status == GpuSwapchainStatus.OutOfMemory &&
                 !s2.presented() && s2.all_pixels_equal(c)) && ok
        var d3 = GpuSwapchainDesc.make(32u32, 20u32, c)
        d3.readback = true
        var s3 = ui_gpu::swapchain_present(&d3)
        ok = chk("recovery-swapchain-normal-after-fallback",
                 s3.ok() && !s3.cpu_fallback && s3.all_pixels_equal(c)) && ok
    }
    return ok
}

// ── interactive Win32 WSI ──────────────────────────────────────────────────

public func win32_window_tests() : bool {
    var ok = true
    var zero = GpuWindowDesc.make(0u32, 16u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    var zf = ui_gpu::window_present(&zero)
    ok = chk("window-zero-size", zf.status == GpuSwapchainStatus.InvalidArgument) && ok

    var no_win32 = GpuWindowDesc.make(16u32, 16u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    no_win32.backend = GpuWindowSurfaceBackend.Win32
    var nw = ui_gpu::window_present(&no_win32)
    ok = chk("window-win32-missing-handles", nw.status == GpuSwapchainStatus.SurfaceFailed) && ok

    var created = window::Window.new("chemical-win32-gpu-wsi", 160, 100)
    if(created is Result.Err) {
        unsafe { printf("win_gpu BLOCKED window creation failed\n") }
        return chk("window-create", false) && ok
    }
    var Ok(win) = created else return false
    win.set_opacity(0.0)
    win.set_decorated(false)
    win.show()

    var hwnd : *mut void = null
    var hinstance : *mut void = null
    unsafe {
        hwnd = win.native_handle()
        hinstance = window::GetModuleHandleW(null) as *mut void
        printf("win_gpu win32 handles hinstance=%p hwnd=%p client=%dx%d\n",
               hinstance, hwnd, win.client_size().width, win.client_size().height)
        fflush(null)
    }
    ok = chk("window-hwnd", hwnd != null) && ok
    ok = chk("window-hinstance", hinstance != null) && ok
    if(hwnd == null || hinstance == null) {
        win.close()
        return false
    }

    var clear = Color.rgba(0u8, 0u8, 0u8, 0u8)
    var desc = GpuWindowDesc.make(160u32, 100u32, clear)
    desc.backend = GpuWindowSurfaceBackend.Win32
    desc.win32_hinstance = hinstance as u64
    desc.win32_hwnd = hwnd as u64
    desc.frames = 2u32
    desc.readback = true
    var f = ui_gpu::window_present(&desc)
    unsafe {
        printf("win_gpu window status=%d backend=%d device='%s' software=%d format=%d extent=%ux%u current=%ux%u images=%u acquired=%u presented=%u/%u readback=%d bytes=%u families=%u/%u queues=%u/%u ext_win32=%d ext_xlib=%d ext_wayland=%d last_present=%d total=%lluus msg='%s'\n",
               f.status as int, f.backend as int, f.device_name.data(),
               f.software as int, f.format as int, f.width as int, f.height as int,
               f.current_extent_width as int, f.current_extent_height as int,
               f.image_count as int, f.acquired_index as int,
               f.presented_count as int, f.frames_presented as int,
               f.readback_available as int, f.readback_bytes as int,
               f.graphics_queue_family as int, f.present_queue_family as int,
               f.graphics_queues as int, f.present_queues as int,
               f.win32_surface_extension as int, f.xlib_surface_extension as int,
               f.wayland_surface_extension as int, f.last_present_result as int,
               f.total_micros, f.message.data())
        fflush(null)
    }
    if(f.status == GpuSwapchainStatus.NoDevice || f.status == GpuSwapchainStatus.ExtensionUnavailable) {
        unsafe { printf("win_gpu BLOCKED win32 window status=%d msg='%s'\n", f.status as int, f.message.data()) }
    } else {
        ok = chk("window-ok", f.ok()) && ok
        if(!f.ok()) {
            unsafe { printf("win_gpu window failure msg='%s'\n", f.message.data()) }
        } else {
            ok = chk("window-backend-win32", f.backend == GpuWindowSurfaceBackend.Win32) && ok
            ok = chk("window-win32-ext", f.win32_surface_extension &&
                                           !f.wayland_surface_extension &&
                                           !f.xlib_surface_extension) && ok
            ok = chk("window-surface", f.surface_created && f.surface_supported) && ok
            ok = chk("window-extent", f.width > 0u32 && f.height > 0u32) && ok
            ok = chk("window-presented", f.presented_count == 2u32 &&
                                        f.frames_presented == 2u32 && f.presented()) && ok
            ok = chk("window-images", f.image_count >= 1u32 && f.acquired_index < f.image_count) && ok
            ok = chk("window-queues", f.graphics_queues > 0u32 && f.present_queues > 0u32) && ok
            ok = chk("window-readback", f.readback_available &&
                                       f.pixels.size() == (f.bytes_expected() as usize)) && ok
            ok = chk("window-color", f.all_pixels_equal(clear)) && ok
            if(!f.all_pixels_equal(clear)) { print_color("winfirst", f.rgba_at(0u32, 0u32)) }

            var auto_desc = GpuWindowDesc.make(160u32, 100u32, clear)
            auto_desc.backend = GpuWindowSurfaceBackend.Auto
            auto_desc.win32_hinstance = hinstance as u64
            auto_desc.win32_hwnd = hwnd as u64
            auto_desc.frames = 1u32
            var af = ui_gpu::window_present(&auto_desc)
            ok = chk("window-auto-ok", af.ok() && af.backend == GpuWindowSurfaceBackend.Win32) && ok

            // Texture sample + present through the same Win32 window surface.
            var tw = win.client_size().width as u32
            var th = win.client_size().height as u32
            var tpattern = make_image_pattern(tw, th, 43u32)
            var tdesc = GpuTextureDesc.make(tw, th)
            tdesc.target = GpuTextureTarget.Window
            tdesc.backend = GpuWindowSurfaceBackend.Win32
            tdesc.win32_hinstance = hinstance as u64
            tdesc.win32_hwnd = hwnd as u64
            tdesc.readback = true
            tdesc.frames = 1u32
            var timg = ui_gpu::texture_sample(&tdesc, tpattern.as_span())
            unsafe {
                printf("win_gpu texture window status=%d device='%s' extent=%ux%u surface=%d presented=%d frames=%u/%u readback=%d bytes=%u total=%lluus msg='%s'\n",
                       timg.status as int, timg.device_name.data(),
                       timg.width as int, timg.height as int, timg.surface_created as int,
                       timg.presented as int, timg.frames_presented as int,
                       timg.frames_requested as int, timg.readback_available as int,
                       timg.bytes as int, timg.total_micros, timg.message.data())
                fflush(null)
            }
            ok = chk("texture-window-ok", timg.ok()) && ok
            if(timg.ok()) {
                ok = chk("texture-window-surface", timg.surface_created && timg.presented &&
                                                  timg.frames_presented == 1u32) && ok
                ok = chk("texture-window-extent", timg.width == tw && timg.height == th) && ok
                ok = chk("texture-window-exact", timg.exact_match(tpattern.as_span())) && ok
            }

            // Texture window target: continuous OUT_OF_DATE recreates the
            // swapchain/framebuffers/readback instead of failing.
            var tood = GpuTextureDesc.make(tw, th)
            tood.target = GpuTextureTarget.Window
            tood.backend = GpuWindowSurfaceBackend.Win32
            tood.win32_hinstance = hinstance as u64
            tood.win32_hwnd = hwnd as u64
            tood.readback = true
            tood.frames = 3u32
            tood.inject_out_of_date_count = 2u8
            var toodimg = ui_gpu::texture_sample(&tood, tpattern.as_span())
            unsafe {
                printf("win_gpu texture ood-injected status=%d ood=%u recreated=%u presented=%u msg='%s'\n",
                       toodimg.status as int, toodimg.out_of_date_count as int,
                       toodimg.recreated_count as int, toodimg.frames_presented as int,
                       toodimg.message.data())
                fflush(null)
            }
            ok = chk("texture-window-ood-ok", toodimg.ok()) && ok
            if(toodimg.ok()) {
                ok = chk("texture-window-ood-recreated",
                         toodimg.recreated_count == 2u32 && toodimg.out_of_date_count >= 2u32) && ok
                ok = chk("texture-window-ood-exact",
                         toodimg.frames_presented == 3u32 &&
                         toodimg.exact_match(tpattern.as_span())) && ok
            }
            var tlost = GpuTextureDesc.make(tw, th)
            tlost.target = GpuTextureTarget.Window
            tlost.backend = GpuWindowSurfaceBackend.Win32
            tlost.win32_hinstance = hinstance as u64
            tlost.win32_hwnd = hwnd as u64
            tlost.readback = true
            tlost.frames = 1u32
            tlost.inject_device_lost = true
            var tlostimg = ui_gpu::texture_sample(&tlost, tpattern.as_span())
            unsafe {
                printf("win_gpu texture device-lost-injected status=%d presented=%d msg='%s'\n",
                       tlostimg.status as int, tlostimg.frames_presented as int,
                       tlostimg.message.data())
            }
            ok = chk("texture-window-device-lost-typed",
                     tlostimg.status == GpuTextureStatus.DeviceLost && !tlostimg.presented) && ok

            // Resize the native window and verify a fresh call recreates the
            // swapchain at the new actual client extent.
            win.set_size(220, 140)
            var rw = win.client_size().width as u32
            var rh = win.client_size().height as u32
            var rdesc = GpuWindowDesc.make(rw, rh, clear)
            rdesc.backend = GpuWindowSurfaceBackend.Win32
            rdesc.win32_hinstance = hinstance as u64
            rdesc.win32_hwnd = hwnd as u64
            rdesc.frames = 1u32
            var rf = ui_gpu::window_present(&rdesc)
            unsafe {
                printf("win_gpu window resized requested=%ux%u status=%d result=%ux%u images=%u presented=%u msg='%s'\n",
                       rw as int, rh as int, rf.status as int, rf.width as int,
                       rf.height as int, rf.image_count as int,
                       rf.frames_presented as int, rf.message.data())
                fflush(null)
            }
            ok = chk("window-resize-ok", rf.ok()) && ok
            if(rf.ok()) {
                ok = chk("window-resize-extent", rf.width == rw && rf.height == rh) && ok
                ok = chk("window-resize-readback", rf.readback_available &&
                                                   rf.all_pixels_equal(clear)) && ok
            }

            // Continuous OUT_OF_DATE supervision: two injected driver
            // OUT_OF_DATE results in one present call must recreate twice and
            // still present all requested frames.
            var ood = GpuWindowDesc.make(160u32, 100u32, clear)
            ood.backend = GpuWindowSurfaceBackend.Win32
            ood.win32_hinstance = hinstance as u64
            ood.win32_hwnd = hwnd as u64
            ood.frames = 3u32
            ood.inject_out_of_date_count = 2u8
            var oodf = ui_gpu::window_present(&ood)
            unsafe {
                printf("win_gpu window ood-injected status=%d recreated=%u ood=%u presented=%u/%u msg='%s'\n",
                       oodf.status as int, oodf.recreated_count as int,
                       oodf.out_of_date_count as int, oodf.presented_count as int,
                       oodf.frames_presented as int, oodf.message.data())
                fflush(null)
            }
            ok = chk("window-ood-ok", oodf.ok()) && ok
            if(oodf.ok()) {
                ok = chk("window-ood-recreated-twice", oodf.recreated_count == 2u32 &&
                                                      oodf.out_of_date_count >= 2u32) && ok
                ok = chk("window-ood-presented", oodf.presented_count == 3u32 &&
                                                 oodf.all_pixels_equal(clear)) && ok
            }

            // Explicitly injected driver VK_ERROR_DEVICE_LOST maps to the
            // typed DeviceLost status. This is result mapping only; no real
            // GPU device loss is claimed or simulated as hardware removal.
            var lost = GpuWindowDesc.make(160u32, 100u32, clear)
            lost.backend = GpuWindowSurfaceBackend.Win32
            lost.win32_hinstance = hinstance as u64
            lost.win32_hwnd = hwnd as u64
            lost.frames = 1u32
            lost.inject_device_lost = true
            var lostf = ui_gpu::window_present(&lost)
            unsafe {
                printf("win_gpu window device-lost-injected status=%d presented=%d msg='%s'\n",
                       lostf.status as int, lostf.frames_presented as int,
                       lostf.message.data())
            }
            ok = chk("window-device-lost-typed",
                     lostf.status == GpuSwapchainStatus.DeviceLost && !lostf.presented()) && ok

            // Resize a second time and verify the new extent again.
            win.set_size(180, 110)
            var rw2 = win.client_size().width as u32
            var rh2 = win.client_size().height as u32
            var rdesc2 = GpuWindowDesc.make(rw2, rh2, clear)
            rdesc2.backend = GpuWindowSurfaceBackend.Win32
            rdesc2.win32_hinstance = hinstance as u64
            rdesc2.win32_hwnd = hwnd as u64
            rdesc2.frames = 1u32
            var rf2 = ui_gpu::window_present(&rdesc2)
            ok = chk("window-resize2-ok", rf2.ok() && rf2.width == rw2 &&
                                          rf2.height == rh2 && rf2.all_pixels_equal(clear)) && ok

            // Bounded window WSI recovery: injected acquire DeviceLost and
            // present OOM retry on a fresh device/swapchain; persistent failure
            // falls back to a CPU clear buffer; a normal call afterwards works.
            var rlost = GpuWindowDesc.make(160u32, 100u32, clear)
            rlost.backend = GpuWindowSurfaceBackend.Win32
            rlost.win32_hinstance = hinstance as u64
            rlost.win32_hwnd = hwnd as u64
            rlost.frames = 1u32
            rlost.inject_device_lost_acquire_count = 1u8
            var rlostf = ui_gpu::window_present_recovering(&rlost)
            unsafe {
                printf("win_gpu recovery window-lost status=%d attempts=%u fallback=%d presented=%u\n",
                       rlostf.status as int, rlostf.gpu_attempts as int,
                       rlostf.cpu_fallback as int, rlostf.presented_count as int)
            }
            ok = chk("recovery-window-lost-ok", rlostf.ok() && !rlostf.cpu_fallback &&
                     rlostf.gpu_attempts == 2u32 && rlostf.presented() &&
                     rlostf.all_pixels_equal(clear)) && ok

            var room = GpuWindowDesc.make(160u32, 100u32, clear)
            room.backend = GpuWindowSurfaceBackend.Win32
            room.win32_hinstance = hinstance as u64
            room.win32_hwnd = hwnd as u64
            room.frames = 1u32
            room.inject_out_of_memory_present_count = 10u8
            var roomf = ui_gpu::window_present_recovering(&room)
            unsafe {
                printf("win_gpu recovery window-fallback status=%d attempts=%u fallback=%d last=%d equal=%d\n",
                       roomf.status as int, roomf.gpu_attempts as int,
                       roomf.cpu_fallback as int, roomf.gpu_last_status as int,
                       roomf.all_pixels_equal(clear) as int)
            }
            ok = chk("recovery-window-fallback-ok", roomf.ok() && roomf.cpu_fallback &&
                     roomf.gpu_attempts == GPU_FALLBACK_MAX_ATTEMPTS &&
                     roomf.gpu_last_status == GpuSwapchainStatus.OutOfMemory &&
                     !roomf.presented() && roomf.all_pixels_equal(clear)) && ok

            var rnorm = GpuWindowDesc.make(160u32, 100u32, clear)
            rnorm.backend = GpuWindowSurfaceBackend.Win32
            rnorm.win32_hinstance = hinstance as u64
            rnorm.win32_hwnd = hwnd as u64
            rnorm.frames = 1u32
            var rnormf = ui_gpu::window_present(&rnorm)
            ok = chk("recovery-window-normal-after-fallback",
                     rnormf.ok() && !rnormf.cpu_fallback &&
                     rnormf.all_pixels_equal(clear)) && ok

            var no_backend = GpuWindowDesc.make(160u32, 100u32, clear)
            no_backend.backend = GpuWindowSurfaceBackend.Win32
            no_backend.win32_hinstance = hinstance as u64
            no_backend.win32_hwnd = hwnd as u64
            no_backend.skip_backend_ext = true
            var nb = ui_gpu::window_present(&no_backend)
            ok = chk("window-no-backend-ext", nb.status == GpuSwapchainStatus.ExtensionUnavailable) && ok

            var bad_loader = GpuWindowDesc.make(160u32, 100u32, clear)
            bad_loader.backend = GpuWindowSurfaceBackend.Win32
            bad_loader.win32_hinstance = hinstance as u64
            bad_loader.win32_hwnd = hwnd as u64
            bad_loader.loader_path = string("/nonexistent/chemical-win-gpu/vulkan-1.dll")
            var bl = ui_gpu::window_present(&bad_loader)
            ok = chk("window-bad-loader", bl.status == GpuSwapchainStatus.LoaderUnavailable) && ok
        }
    }
    win.close()
    return ok
}

} // namespace win_gpu_tests

public unsafe func main() : int {
    var ok = true
    unsafe { printf("win_gpu start sizeof(ptr)=%d\n", sizeof(*void) as int) }
    ok = win_gpu_tests::probe_tests() && ok
    ok = win_gpu_tests::offscreen_tests() && ok
    ok = win_gpu_tests::swapchain_tests() && ok
    ok = win_gpu_tests::pipeline_tests() && ok
    ok = win_gpu_tests::texture_tests() && ok
    ok = win_gpu_tests::rect_tests() && ok
    ok = win_gpu_tests::glyph_tests() && ok
    ok = win_gpu_tests::image_tests() && ok
    ok = win_gpu_tests::scene_tests() && ok
    ok = win_gpu_tests::multi_glyph_tests() && ok
    ok = win_gpu_tests::multi_image_tests() && ok
    ok = win_gpu_tests::multi_scene_tests() && ok
    ok = win_gpu_tests::nine_slice_tests() && ok
    ok = win_gpu_tests::effect_primitive_tests() && ok
    ok = win_gpu_tests::display_scene_tests() && ok
    ok = win_gpu_tests::recovery_tests() && ok
    ok = win_gpu_tests::win32_window_tests() && ok
    unsafe {
        if(ok) {
            printf("win_gpu PASS\n")
        } else {
            printf("win_gpu FAILED\n")
        }
        fflush(null)
    }
    if(ok) { return 0 }
    return 1
}

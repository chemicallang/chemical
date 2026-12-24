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

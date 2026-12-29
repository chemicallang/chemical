// P3.10 GPU selection policy, real Vulkan probe, CPU-fallback tests, P3.11a
// offscreen clear/readback, P3.11b headless surface/swapchain/present, P3.11c
// native window WSI, and P3.11d SPIR-V graphics pipeline + fullscreen draw.
// There is no UI display-list frame or CPU/GPU golden parity yet; those remain
// P3.11/P3.11e.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using std::Unit;
using namespace ui_gpu;

public namespace gpu_tests {

func fail(name : *char) : bool {
    unsafe { printf("gpu FAIL %s\n", name) }
    return false
}
func chk(name : *char, cond : bool) : bool {
    if(!cond) { return fail(name) }
    return true
}
func vk_version(major : u32, minor : u32, patch : u32) : u32 {
    return (major << 22u) | (minor << 12u) | patch
}
func dev(index : u32, kind : GpuDeviceKind, name : string_view, software : bool, api : u32) : GpuDeviceInfo {
    return GpuDeviceInfo {
        index : index, kind : kind, name : string(name),
        api_version : api, api_major : api >> 22u, api_minor : (api >> 12u) & 0x3ffu,
        api_patch : api & 0xfffu, driver_version : 1u32, vendor_id : 0x10005u32,
        device_id : 0x1234u32, queue_family_count : 2u32,
        graphics_queue_family : 0i32, compute_queue_family : 1i32,
        transfer_queue_family : 0i32, graphics_queues : 1u32,
        compute_queues : 1u32, transfer_queues : 1u32, timestamp_valid_bits : 64u32,
        max_image_dimension_2d : 8192u32, max_framebuffer_width : 8192u32,
        max_framebuffer_height : 8192u32, max_color_attachments : 8u32,
        max_sampler_anisotropy : 16.0f, memory_heap_count : 1u32,
        total_memory : 8u64 * 1024u64 * 1024u64 * 1024u64,
        device_local_memory : 8u64 * 1024u64 * 1024u64 * 1024u64,
        software : software
    }
}
func probe_of(devices : vector<GpuDeviceInfo>, status : GpuProbeStatus, implemented : bool) : GpuProbe {
    var n = devices.size() as u32
    return GpuProbe {
        status : status, loader_name : string("test-loader"),
        loader_api_version : vk_version(1u32, 3u32, 0u32),
        loader_api_major : 1u32, loader_api_minor : 3u32, loader_api_patch : 0u32,
        instance_count : 1u32, device_listed : n, device_total : n,
        devices : devices, renderer_implemented : implemented,
        error : Option.None<GpuError>()
    }
}
func hw_devices() : vector<GpuDeviceInfo> {
    var v = vector<GpuDeviceInfo>()
    v.push(dev(0u32, GpuDeviceKind.Discrete, "Test Discrete GPU", false, vk_version(1u32, 3u32, 0u32)))
    return v
}
func int_devices() : vector<GpuDeviceInfo> {
    var v = vector<GpuDeviceInfo>()
    v.push(dev(0u32, GpuDeviceKind.Integrated, "Test Integrated GPU", false, vk_version(1u32, 2u32, 0u32)))
    return v
}
func soft_devices() : vector<GpuDeviceInfo> {
    var v = vector<GpuDeviceInfo>()
    v.push(dev(0u32, GpuDeviceKind.Software, "Test Software GPU", true, vk_version(1u32, 3u32, 0u32)))
    return v
}
func empty_devices() : vector<GpuDeviceInfo> { return vector<GpuDeviceInfo>() }

func err_is(sel : &GpuSelection, pred : (e : &GpuError) => bool) : bool {
    if(sel.error is Option.Some) {
        var Some(e) = sel.error else return false
        return pred(&e)
    }
    return false
}
func is_renderer_pending(e : &GpuError) : bool {
    switch(e) { RendererPending(_) => return true default => return false }
}
func is_loader_unavailable(e : &GpuError) : bool {
    switch(e) { LoaderUnavailable(_) => return true default => return false }
}
func is_software_disallowed(e : &GpuError) : bool {
    switch(e) { SoftwareDisallowed() => return true default => return false }
}
func is_backend_unsupported(e : &GpuError) : bool {
    switch(e) { BackendUnsupported(_) => return true default => return false }
}

func policy_matrix() : bool {
    var ok = true
    var auto_hw = probe_of(hw_devices(), GpuProbeStatus.Ok, true)

    var cpu = ui_gpu::select(Renderer.Cpu, GpuBackend.Auto, GpuPreference.Auto, false, false, 1280, 800, &auto_hw)
    ok = chk("cpu-request", cpu.renderer == Renderer.Cpu && cpu.status == GpuSelectionStatus.Cpu &&
             cpu.fallback == GpuFallbackReason.RequestedCpu && !cpu.warning && !cpu.accelerated) && ok

    var gpu = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Auto, false, false, 1280, 800, &auto_hw)
    ok = chk("gpu-request", gpu.renderer == Renderer.Gpu && gpu.backend == GpuBackend.Vulkan &&
             gpu.status == GpuSelectionStatus.Gpu && gpu.accelerated && !gpu.warning &&
             gpu.device.kind == GpuDeviceKind.Discrete) && ok

    var auto_large = ui_gpu::select(Renderer.Auto, GpuBackend.Auto, GpuPreference.Auto, false, false, 1280, 800, &auto_hw)
    ok = chk("auto-large-gpu", auto_large.renderer == Renderer.Gpu && auto_large.accelerated) && ok

    var auto_small = ui_gpu::select(Renderer.Auto, GpuBackend.Auto, GpuPreference.Auto, false, false, 800, 600, &auto_hw)
    ok = chk("auto-small-cpu", auto_small.renderer == Renderer.Cpu &&
             auto_small.fallback == GpuFallbackReason.SmallWindow && !auto_small.warning) && ok

    var auto_headless = ui_gpu::select(Renderer.Auto, GpuBackend.Auto, GpuPreference.Auto, false, true, 1280, 800, &auto_hw)
    ok = chk("auto-headless-cpu", auto_headless.renderer == Renderer.Cpu &&
             auto_headless.fallback == GpuFallbackReason.Headless && !auto_headless.warning) && ok

    var gpu_headless = ui_gpu::select(Renderer.Gpu, GpuBackend.Auto, GpuPreference.Auto, false, true, 1280, 800, &auto_hw)
    ok = chk("gpu-headless-warns", gpu_headless.renderer == Renderer.Cpu &&
             gpu_headless.fallback == GpuFallbackReason.Headless && gpu_headless.warning &&
             err_is(&gpu_headless, is_renderer_pending) == false) && ok

    var pending = probe_of(hw_devices(), GpuProbeStatus.Ok, false)
    var gpu_pending = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Auto, false, false, 1280, 800, &pending)
    ok = chk("gpu-pending-fallback", gpu_pending.renderer == Renderer.Cpu &&
             gpu_pending.fallback == GpuFallbackReason.RendererPending && gpu_pending.warning &&
             !gpu_pending.accelerated && gpu_pending.has_device &&
             err_is(&gpu_pending, is_renderer_pending)) && ok

    var auto_pending = ui_gpu::select(Renderer.Auto, GpuBackend.Auto, GpuPreference.Auto, false, false, 1280, 800, &pending)
    ok = chk("auto-pending-silent", auto_pending.renderer == Renderer.Cpu &&
             auto_pending.fallback == GpuFallbackReason.RendererPending && !auto_pending.warning &&
             !auto_pending.accelerated && auto_pending.has_device) && ok

    var loader = probe_of(empty_devices(), GpuProbeStatus.LoaderUnavailable, false)
    var gpu_loader = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Auto, false, false, 1280, 800, &loader)
    ok = chk("loader-fallback", gpu_loader.renderer == Renderer.Cpu &&
             gpu_loader.fallback == GpuFallbackReason.LoaderUnavailable && gpu_loader.warning &&
             err_is(&gpu_loader, is_loader_unavailable)) && ok
    var auto_loader = ui_gpu::select(Renderer.Auto, GpuBackend.Auto, GpuPreference.Auto, false, false, 1280, 800, &loader)
    ok = chk("loader-auto-silent", auto_loader.renderer == Renderer.Cpu && !auto_loader.warning) && ok

    var none = probe_of(empty_devices(), GpuProbeStatus.NoDevice, true)
    var gpu_none = ui_gpu::select(Renderer.Gpu, GpuBackend.Auto, GpuPreference.Auto, false, false, 1280, 800, &none)
    ok = chk("no-device-fallback", gpu_none.renderer == Renderer.Cpu &&
             gpu_none.fallback == GpuFallbackReason.NoDevice && gpu_none.warning) && ok

    var instance = probe_of(empty_devices(), GpuProbeStatus.InstanceFailed, false)
    var gpu_instance = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Auto, false, false, 1280, 800, &instance)
    ok = chk("instance-fallback", gpu_instance.renderer == Renderer.Cpu &&
             gpu_instance.fallback == GpuFallbackReason.InstanceFailed && gpu_instance.warning) && ok

    var unsupported = ui_gpu::select(Renderer.Gpu, GpuBackend.Metal, GpuPreference.Auto, false, false, 1280, 800, &auto_hw)
    ok = chk("backend-unsupported", unsupported.renderer == Renderer.Cpu &&
             unsupported.fallback == GpuFallbackReason.BackendUnsupported && unsupported.warning &&
             err_is(&unsupported, is_backend_unsupported)) && ok

    var int_probe = probe_of(int_devices(), GpuProbeStatus.Ok, true)
    var discrete_missing = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Discrete, false, false, 1280, 800, &int_probe)
    ok = chk("preference-missing", discrete_missing.renderer == Renderer.Cpu &&
             discrete_missing.fallback == GpuFallbackReason.PreferenceUnavailable && discrete_missing.warning) && ok
    var integrated = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Integrated, false, false, 1280, 800, &int_probe)
    ok = chk("preference-integrated", integrated.renderer == Renderer.Gpu &&
             integrated.device.kind == GpuDeviceKind.Integrated) && ok

    var soft_probe = probe_of(soft_devices(), GpuProbeStatus.Ok, true)
    var soft_disallowed = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Auto, false, false, 1280, 800, &soft_probe)
    ok = chk("software-disallowed", soft_disallowed.renderer == Renderer.Cpu &&
             soft_disallowed.fallback == GpuFallbackReason.SoftwareDisallowed &&
             err_is(&soft_disallowed, is_software_disallowed)) && ok
    var soft_allowed = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Auto, true, false, 1280, 800, &soft_probe)
    ok = chk("software-allowed", soft_allowed.renderer == Renderer.Gpu && soft_allowed.software &&
             !soft_allowed.accelerated && soft_allowed.warning) && ok
    var soft_pref = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Software, true, false, 1280, 800, &soft_probe)
    ok = chk("software-preference", soft_pref.renderer == Renderer.Gpu && soft_pref.software &&
             !soft_pref.accelerated) && ok
    return ok
}

func real_probe() : bool {
    var ok = true

    // The probe reads a large C ABI record. Fail loudly if this compiler's
    // layout no longer matches the exact Vulkan 1.0 layout.
    ok = chk("probe-layout", ui_gpu::vulkan_probe_layout_ok()) && ok

    // Injected missing loader path: typed failure, no device invented.
    var missing = ui_gpu::probe_with_loader("/nonexistent/chemical-ui-test/libvulkan.so.1")
    ok = chk("probe-missing-loader-status",
             missing.status == GpuProbeStatus.LoaderUnavailable) && ok
    ok = chk("probe-missing-loader-no-device",
             missing.count() == 0u32 && missing.device_total == 0u32 &&
             missing.device_listed == 0u32) && ok
    ok = chk("probe-missing-loader-typed",
             missing.error is Option.Some) && ok
    if(!ok) { return false }

    var p = ui_gpu::probe()
    if(p.status == GpuProbeStatus.LoaderUnavailable) {
        unsafe { printf("gpu BLOCKED loader unavailable: %s\n", p.error_message().data()) }
        return true
    }
    if(p.status == GpuProbeStatus.InstanceFailed || p.status == GpuProbeStatus.EnumerateFailed) {
        unsafe { printf("gpu BLOCKED vulkan instance/enumeration failed: %s\n", p.error_message().data()) }
        return true
    }
    if(p.status == GpuProbeStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED no Vulkan physical device (loader=%s)\n", p.loader_name.data()) }
        return true
    }
    if(p.status == GpuProbeStatus.UnsupportedPlatform) {
        unsafe { printf("gpu BLOCKED platform has no Vulkan probe\n") }
        return true
    }
    if(p.status != GpuProbeStatus.Ok) {
        unsafe { printf("gpu BLOCKED probe status=%d\n", p.status as int) }
        return true
    }

    unsafe {
        printf("gpu loader=%s api=%u.%u.%u devices=%u\n", p.loader_name.data(),
               p.loader_api_major as int, p.loader_api_minor as int,
               p.loader_api_patch as int, p.device_total as int)
    }
    var hardware = 0u32
    var i = 0u32
    while(i < p.count()) {
        var d = p.devices.get_ptr(i)
        if(d == null) { return fail("probe-null-device") }
        unsafe {
            var sw = 0
            if(d.software) { sw = 1 }
            printf("gpu device[%u] name='%s' kind=%d software=%d api=%u.%u.%u driver=0x%x vendor=0x%x device=0x%x queues=%u graphics_family=%d local=%lluMB total=%lluMB\n",
                   i as int, d.name.data(), d.kind as int, sw,
                   d.api_major as int, d.api_minor as int, d.api_patch as int,
                   d.driver_version as int, d.vendor_id as int, d.device_id as int,
                   d.queue_family_count as int, d.graphics_queue_family as int,
                   d.device_local_memory / (1024u64 * 1024u64),
                   d.total_memory / (1024u64 * 1024u64))
            if(d.name.size() == 0u) { ok = chk("probe-device-name", false) && ok }
            if(d.api_major < 1u32) { ok = chk("probe-api-version", false) && ok }
            if(d.software) {
                if(d.kind != GpuDeviceKind.Software) { ok = chk("probe-software-kind", false) && ok }
            } else {
                hardware = hardware + 1u32
            }
            if(d.has_graphics() && d.graphics_queue_family < 0i32) { ok = chk("probe-graphics-family", false) && ok }
        }
        i = i + 1u32
    }

    // A real loader plus a bogus entry point must produce a typed
    // MissingSymbol error, not a null function call or a fake device.
    var missing_entry = ui_gpu::probe_missing_entrypoint("vkChemicalProbeMissingEntryPoint")
    ok = chk("probe-missing-entry", missing_entry is Option.Some) && ok
    var missing_entry_typed = false
    if(missing_entry is Option.Some) {
        var Some(load_err) = missing_entry else return ok
        switch(load_err) {
            MissingSymbol(symbol) => {
                if(symbol.equals_with_len("vkChemicalProbeMissingEntryPoint", 32u)) { missing_entry_typed = true }
            }
            default => { }
        }
        ok = chk("probe-missing-entry-typed", missing_entry_typed) && ok
    }

    unsafe {
        printf("gpu probe layout=1 missing-loader=%d missing-entry-typed=%d\n",
               missing.status as int, missing_entry_typed as int)
        if(hardware == 0u32) {
            printf("gpu software-only: enumerated %u device(s); no hardware acceleration claimed\n", p.count() as int)
        } else {
            printf("gpu hardware devices=%u\n", hardware as int)
        }
    }
    return ok
}

func real_selection_fallback() : bool {
    var o = Options.make()
    o.renderer = Renderer.Gpu
    o.gpu_backend = GpuBackend.Vulkan
    o.width = 1280
    o.height = 800
    var sel = ui_gpu::resolve(&o)
    var ok = true
    ok = chk("real-gpu-not-claimed", sel.renderer == Renderer.Cpu && !sel.accelerated) && ok
    ok = chk("real-gpu-warns", sel.warning && (sel.error is Option.Some)) && ok
    var warn = ui_gpu::warning_message(&sel)
    ok = chk("real-gpu-warning-message", warn.size() > 0u) && ok
    if(sel.fallback == GpuFallbackReason.RendererPending) {
        ok = chk("real-gpu-pending", err_is(&sel, is_renderer_pending)) && ok
    } else if(sel.fallback == GpuFallbackReason.LoaderUnavailable) {
        ok = chk("real-gpu-loader", err_is(&sel, is_loader_unavailable)) && ok
    } else {
        ok = chk("real-gpu-fallback-known", sel.status == GpuSelectionStatus.CpuFallback) && ok
    }

    var a = Options.make()
    a.renderer = Renderer.Auto
    a.width = 1280
    a.height = 800
    var auto_sel = ui_gpu::resolve(&a)
    ok = chk("real-auto-cpu", auto_sel.renderer == Renderer.Cpu && !auto_sel.accelerated &&
             !auto_sel.warning) && ok
    var auto_warn = ui_gpu::warning_message(&auto_sel)
    ok = chk("real-auto-silent", auto_warn.size() == 0u) && ok

    var h = Options.make()
    h.renderer = Renderer.Gpu
    h.headless = true
    var headless_sel = ui_gpu::resolve(&h)
    ok = chk("real-headless-cpu", headless_sel.renderer == Renderer.Cpu &&
             headless_sel.fallback == GpuFallbackReason.Headless &&
             headless_sel.warning && !headless_sel.accelerated) && ok

    // A real GPU request must never turn into a GPU FrameInfo while P3.11's
    // renderer is absent.
    var frame = headless_make_frame(&o, Viewport { size : Size.new(1280.0f, 800.0f), safe_area : Insets.zero(), breakpoint : Breakpoint.Lg }, 1.0f, 0u64)
    ui_gpu::apply_to_frame(&sel, &mut frame)
    ok = chk("real-frame-cpu", frame.renderer == Renderer.Cpu && frame.gpu_backend == GpuBackend.Auto) && ok

    // Synthetic GPU selection still proves the host/frame plumbing that P3.11
    // will use.
    var hw = probe_of(hw_devices(), GpuProbeStatus.Ok, true)
    var gpu = ui_gpu::select(Renderer.Gpu, GpuBackend.Vulkan, GpuPreference.Auto, false, false, 1280, 800, &hw)
    ui_gpu::apply_to_frame(&gpu, &mut frame)
    ok = chk("frame-gpu-fields", frame.renderer == Renderer.Gpu && frame.gpu_backend == GpuBackend.Vulkan) && ok
    return ok
}

func temporary_cpu() : bool {
    // HeadlessOptions defaults are CPU even if someone asked for GPU: the frame
    // constructor is not allowed to invent acceleration.
    var o = Options.make()
    o.renderer = Renderer.Gpu
    var f = headless_make_frame(&o, Viewport { size : Size.new(960.0f, 640.0f), safe_area : Insets.zero(), breakpoint : Breakpoint.Md }, 1.0f, 0u64)
    var ok = chk("frame-default-cpu", f.renderer == Renderer.Cpu && f.gpu_backend == GpuBackend.Auto)
    var stats = headless_zero_stats()
    ok = chk("stats-default-cpu", stats.renderer == Renderer.Cpu && stats.gpu_backend == GpuBackend.Auto) && ok
    return ok
}

func resources() : bool {
    var d = DeviceDesc.make()
    var q = QueueDesc.make(GpuQueueKind.Graphics)
    var s = SwapchainDesc.make(1280u32, 800u32)
    var b = BufferDesc.make(4096u64, GpuBufferUsage.Vertex)
    var t = TextureDesc.make(256u32, 256u32, GpuFormat.Rgba8Srgb)
    var sm = SamplerDesc.make()
    var pl = PipelineDesc.make("quad.vert", "quad.frag")
    var f = FenceDesc.make()
    var loss = DeviceLossEvent { backend : GpuBackend.Vulkan, device_index : 0u32, reason : DeviceLossReason.Reset, recoverable : true }
    var cap = ui_gpu::capabilities(&GpuDeviceInfo.empty())
    var ok = true
    ok = chk("device-desc", d.frames_in_flight == 2u8 && d.backend == GpuBackend.Auto) && ok
    ok = chk("queue-desc", q.kind == GpuQueueKind.Graphics && q.family == -1i32) && ok
    ok = chk("swapchain-desc", s.width == 1280u32 && s.images == 3u8 && s.vsync) && ok
    ok = chk("buffer-desc", b.size == 4096u64 && b.usage == GpuBufferUsage.Vertex) && ok
    ok = chk("texture-desc", t.width == 256u32 && t.format == GpuFormat.Rgba8Srgb) && ok
    ok = chk("sampler-desc", sm.min_filter == GpuFilter.Linear && sm.anisotropy == 1u8) && ok
    ok = chk("pipeline-desc", pl.topology == GpuTopology.TriangleList && pl.blend == GpuBlend.Premultiplied) && ok
    ok = chk("fence-desc", f.timeout_ms == 16u32) && ok
    ok = chk("device-loss", loss.reason == DeviceLossReason.Reset && loss.recoverable) && ok
    ok = chk("empty-capabilities", !cap.graphics && !cap.renderer_available) && ok
    return ok
}

func print_offscreen(label : *char, img : &GpuOffscreenImage) {
    var sw : int = 0
    if(img.software) { sw = 1 } else { sw = 0 }
    unsafe {
        printf("gpu offscreen %s status=%d device='%s' software=%d format=%d queue_family=%u queues=%u/%u memtype=%u pixels=%u bytes=%u init=%lluus render=%lluus readback=%lluus total=%lluus msg='%s'\n",
               label, img.status as int, img.device_name.data(), sw,
               img.format as int, img.graphics_queue_family as int,
               img.graphics_queues as int, img.queue_family_count as int,
               img.memory_type_index as int,
               img.pixel_count() as int, img.bytes as int,
               img.init_micros, img.render_micros, img.readback_micros,
               img.total_micros, img.message.data())
    }
}

func offscreen_expect(name : *char, img : &GpuOffscreenImage, w : u32, h : u32,
                      color : Color) : bool {
    var ok = true
    ok = chk(name, img.ok()) && ok
    if(!img.ok()) { print_offscreen(name, img) return false }
    ok = chk("offscreen-width", img.width == w && img.height == h) && ok
    ok = chk("offscreen-bytes", img.bytes == w * h * 4u32) && ok
    ok = chk("offscreen-pixels", img.pixels.size() == (img.bytes as usize)) && ok
    ok = chk("offscreen-format", img.format == GpuOffscreenFormat.Rgba8Unorm ||
                                img.format == GpuOffscreenFormat.Bgra8Unorm) && ok
    ok = chk("offscreen-device-name", img.device_name.size() > 0u) && ok
    ok = chk("offscreen-queue", img.graphics_queues > 0u32 &&
                                img.graphics_queue_family < img.queue_family_count) && ok
    ok = chk("offscreen-timing", img.total_micros >= img.init_micros) && ok
    ok = chk("offscreen-all-pixels", img.all_pixels_equal(color)) && ok
    if(!img.all_pixels_equal(color)) {
        var first = img.rgba_at(0u32, 0u32)
        unsafe {
            printf("gpu offscreen first pixel=%u,%u,%u,%u expected=%u,%u,%u,%u\n",
                   first.r as int, first.g as int, first.b as int, first.a as int,
                   color.r as int, color.g as int, color.b as int, color.a as int)
        }
    }
    return ok
}

func offscreen_real() : bool {
    var ok = true
    var color = Color.rgba(64u8, 128u8, 192u8, 255u8)
    var layout_ok = ui_gpu::vulkan_offscreen_layout_ok()
    var layout_int : int = 0
    if(layout_ok) { layout_int = 1 }
    unsafe { printf("gpu offscreen layout=%d\n", layout_int) }
    ok = chk("offscreen-layout", layout_ok) && ok

    // Auto prefers hardware; skip honestly on a software-only machine.
    var auto_desc = GpuOffscreenDesc.make(320u32, 200u32, color)
    auto_desc.selection = GpuOffscreenSelection.Auto
    auto_desc.allow_software = false
    var hw = ui_gpu::offscreen_clear(&auto_desc)
    print_offscreen("auto", &hw)
    if(hw.status == GpuOffscreenStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED offscreen auto: no hardware Vulkan device (software disallowed)\n") }
    } else {
        ok = offscreen_expect("offscreen-auto-ok", &hw, 320u32, 200u32, color) && ok
        if(hw.ok()) {
            ok = chk("offscreen-auto-hardware", !hw.software) && ok
        }
    }

    // Explicit RGBA8 and BGRA8 image formats must read back the same RGBA bytes.
    var rgba_desc = GpuOffscreenDesc.make(37u32, 23u32, Color.rgba(0u8, 255u8, 0u8, 255u8))
    rgba_desc.selection = GpuOffscreenSelection.Hardware
    rgba_desc.format = GpuOffscreenFormat.Rgba8Unorm
    var rgba = ui_gpu::offscreen_clear(&rgba_desc)
    print_offscreen("rgba8", &rgba)
    if(rgba.status == GpuOffscreenStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED offscreen rgba8: no hardware Vulkan device\n") }
    } else {
        ok = offscreen_expect("offscreen-rgba8", &rgba, 37u32, 23u32,
                              Color.rgba(0u8, 255u8, 0u8, 255u8)) && ok
        if(rgba.ok()) {
            ok = chk("offscreen-rgba8-format", rgba.format == GpuOffscreenFormat.Rgba8Unorm) && ok
        }
    }

    var bgra_desc = GpuOffscreenDesc.make(31u32, 17u32, Color.rgba(255u8, 0u8, 255u8, 128u8))
    bgra_desc.selection = GpuOffscreenSelection.Hardware
    bgra_desc.format = GpuOffscreenFormat.Bgra8Unorm
    var bgra = ui_gpu::offscreen_clear(&bgra_desc)
    print_offscreen("bgra8", &bgra)
    if(bgra.status == GpuOffscreenStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED offscreen bgra8: no hardware Vulkan device\n") }
    } else {
        ok = offscreen_expect("offscreen-bgra8", &bgra, 31u32, 17u32,
                              Color.rgba(255u8, 0u8, 255u8, 128u8)) && ok
        if(bgra.ok()) {
            ok = chk("offscreen-bgra8-format", bgra.format == GpuOffscreenFormat.Bgra8Unorm) && ok
        }
    }

    // Explicit software device (llvmpipe/lavapipe) when the host exposes one.
    var soft_desc = GpuOffscreenDesc.make(16u32, 8u32, Color.rgba(1u8, 2u8, 3u8, 255u8))
    soft_desc.selection = GpuOffscreenSelection.Software
    soft_desc.allow_software = true
    var soft = ui_gpu::offscreen_clear(&soft_desc)
    print_offscreen("software", &soft)
    if(soft.status == GpuOffscreenStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED offscreen software: no software Vulkan device\n") }
    } else {
        ok = offscreen_expect("offscreen-software", &soft, 16u32, 8u32,
                              Color.rgba(1u8, 2u8, 3u8, 255u8)) && ok
        if(soft.ok()) {
            ok = chk("offscreen-software-kind", soft.software) && ok
        }
    }

    // Capability probe runs the same real 4x4 clear/readback but stays separate
    // from GpuProbe.renderer_implemented.
    var cap = ui_gpu::offscreen_capabilities(GpuOffscreenSelection.Auto, false)
    print_offscreen("capability", &cap)
    if(cap.status != GpuOffscreenStatus.NoDevice) {
        ok = offscreen_expect("offscreen-capability", &cap, 4u32, 4u32,
                              Color.rgba(0u8, 0u8, 0u8, 255u8)) && ok
    }
    if(cap.ok()) {
        ok = chk("offscreen-available",
                 ui_gpu::offscreen_available(GpuOffscreenSelection.Auto, false)) && ok
    }
    var probe = ui_gpu::probe()
    ok = chk("offscreen-not-renderer", !probe.renderer_implemented) && ok

    // Typed failure: an injected missing loader path must not fake a device.
    var bad_desc = GpuOffscreenDesc.make(4u32, 4u32, color)
    bad_desc.loader_path = string("/nonexistent/chemical-ui-test/libvulkan.so.1")
    var bad = ui_gpu::offscreen_clear(&bad_desc)
    print_offscreen("bad-loader", &bad)
    ok = chk("offscreen-bad-loader-status", bad.status == GpuOffscreenStatus.LoaderUnavailable) && ok
    ok = chk("offscreen-bad-loader-no-pixels", !bad.ok() && bad.pixels.size() == 0u) && ok

    // Typed device-selection failure: index past the enumerated devices.
    var missing_desc = GpuOffscreenDesc.make(4u32, 4u32, color)
    missing_desc.selection = GpuOffscreenSelection.Index
    missing_desc.device_index = 99u32
    var missing = ui_gpu::offscreen_clear(&missing_desc)
    ok = chk("offscreen-missing-device", missing.status == GpuOffscreenStatus.NoDevice &&
                                         !missing.ok() && missing.pixels.size() == 0u) && ok

    // Typed invalid-argument path (no Vulkan work is attempted).
    var zero_desc = GpuOffscreenDesc.make(0u32, 8u32, color)
    var zero = ui_gpu::offscreen_clear(&zero_desc)
    ok = chk("offscreen-zero-size", zero.status == GpuOffscreenStatus.InvalidArgument &&
                                     !zero.ok() && zero.pixels.size() == 0u) && ok

    // Typed bound: the primitive rejects images past its 16384x16384 limit
    // before any Vulkan object is created.
    var huge_desc = GpuOffscreenDesc.make(16385u32, 1u32, color)
    var huge = ui_gpu::offscreen_clear(&huge_desc)
    print_offscreen("oversize", &huge)
    ok = chk("offscreen-oversize", huge.status == GpuOffscreenStatus.InvalidArgument &&
                                    !huge.ok() && huge.pixels.size() == 0u) && ok
    return ok
}

func print_swapchain(label : *char, f : &GpuSwapchainFrame) {
    var sw : int = 0
    if(f.software) { sw = 1 } else { sw = 0 }
    unsafe {
        printf("gpu swapchain %s status=%d device='%s' software=%d format=%d color_space=%u present_mode=%d extent=%ux%u images=%u acquired=%u/%u presented=%u readback=%u/%u bytes=%u families=%u/%u queues=%u/%u init=%lluus acquire=%lluus submit=%lluus present=%lluus readback=%lluus total=%lluus msg='%s'\n",
               label, f.status as int, f.device_name.data(), sw,
               f.format as int, f.color_space as int, f.present_mode as int,
               f.width as int, f.height as int, f.image_count as int,
               f.acquired_index as int, f.acquired_count as int,
               f.presented_count as int,
               f.readback_available as int, f.readback_bytes as int,
               f.bytes_expected() as int,
               f.graphics_queue_family as int, f.present_queue_family as int,
               f.graphics_queues as int, f.present_queues as int,
               f.init_micros, f.acquire_micros, f.submit_micros,
               f.present_micros, f.readback_micros, f.total_micros,
               f.message.data())
    }
}

func swapchain_expect(name : *char, f : &GpuSwapchainFrame, w : u32, h : u32,
                      color : Color) : bool {
    var ok = true
    ok = chk(name, f.ok()) && ok
    if(!f.ok()) { print_swapchain(name, f) return false }
    print_swapchain(name, f)
    ok = chk("swapchain-width", f.width == w && f.height == h) && ok
    ok = chk("swapchain-format", f.format == GpuSwapchainFormat.Rgba8Unorm ||
                                 f.format == GpuSwapchainFormat.Bgra8Unorm ||
                                 f.format == GpuSwapchainFormat.Rgba8Srgb ||
                                 f.format == GpuSwapchainFormat.Bgra8Srgb) && ok
    ok = chk("swapchain-present-mode", f.present_mode == GpuSwapchainPresentMode.Fifo ||
                                       f.present_mode == GpuSwapchainPresentMode.Mailbox ||
                                       f.present_mode == GpuSwapchainPresentMode.Immediate ||
                                       f.present_mode == GpuSwapchainPresentMode.FifoRelaxed) && ok
    ok = chk("swapchain-images", f.image_count >= 1u32) && ok
    ok = chk("swapchain-acquired", f.acquired_count == 1u32 &&
                                    f.acquired_index < f.image_count) && ok
    ok = chk("swapchain-presented", f.presented_count == 1u32 && f.presented()) && ok
    ok = chk("swapchain-surface", f.surface_supported) && ok
    ok = chk("swapchain-device-name", f.device_name.size() > 0u) && ok
    ok = chk("swapchain-queue-families", f.graphics_queues > 0u32 &&
                                        f.present_queues > 0u32 &&
                                        f.graphics_queue_family < f.queue_family_count &&
                                        f.present_queue_family < f.queue_family_count) && ok
    ok = chk("swapchain-timing", f.total_micros >= f.init_micros) && ok
    ok = chk("swapchain-readback", f.readback_available && f.readback_bytes == w * h * 4u32 &&
                                   f.pixels.size() == (f.bytes_expected() as usize)) && ok
    ok = chk("swapchain-all-pixels", f.all_pixels_equal(color)) && ok
    if(!f.all_pixels_equal(color)) {
        var first = f.rgba_at(0u32, 0u32)
        unsafe {
            printf("gpu swapchain first pixel=%u,%u,%u,%u expected=%u,%u,%u,%u\n",
                   first.r as int, first.g as int, first.b as int, first.a as int,
                   color.r as int, color.g as int, color.b as int, color.a as int)
        }
    }
    return ok
}

func swapchain_real() : bool {
    var ok = true
    var color = Color.rgba(32u8, 96u8, 160u8, 255u8)

    var hw_desc = GpuSwapchainDesc.make(320u32, 200u32, color)
    hw_desc.selection = GpuSwapchainSelection.Hardware
    var hw = ui_gpu::swapchain_present(&hw_desc)
    if(hw.status == GpuSwapchainStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED swapchain hardware: no hardware Vulkan device\n") }
    } else {
        ok = swapchain_expect("hardware", &hw, 320u32, 200u32, color) && ok
        if(hw.ok()) { ok = chk("swapchain-hardware-device", !hw.software) && ok }
    }

    // Explicit RGBA8 exercises the non-swapped readback path (Auto above chose
    // BGRA8 because both formats are exposed).
    var rgba_color = Color.rgba(10u8, 20u8, 30u8, 255u8)
    var rgba_desc = GpuSwapchainDesc.make(8u32, 8u32, rgba_color)
    rgba_desc.selection = GpuSwapchainSelection.Hardware
    rgba_desc.format = GpuSwapchainFormat.Rgba8Unorm
    var rgba = ui_gpu::swapchain_present(&rgba_desc)
    if(rgba.status == GpuSwapchainStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED swapchain rgba8: no hardware Vulkan device\n") }
    } else {
        ok = swapchain_expect("explicit-rgba8", &rgba, 8u32, 8u32, rgba_color) && ok
        if(rgba.ok()) {
            ok = chk("swapchain-explicit-rgba8-format",
                     rgba.format == GpuSwapchainFormat.Rgba8Unorm) && ok
        }
    }

    var sw_desc = GpuSwapchainDesc.make(64u32, 48u32, Color.rgba(200u8, 40u8, 80u8, 255u8))
    sw_desc.selection = GpuSwapchainSelection.Software
    sw_desc.allow_software = true
    var sw = ui_gpu::swapchain_present(&sw_desc)
    if(sw.status == GpuSwapchainStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED swapchain software: no software Vulkan device\n") }
    } else {
        ok = swapchain_expect("software", &sw, 64u32, 48u32,
                              Color.rgba(200u8, 40u8, 80u8, 255u8)) && ok
        if(sw.ok()) { ok = chk("swapchain-software-device", sw.software) && ok }
    }

    var cap = ui_gpu::swapchain_capabilities(GpuSwapchainSelection.Auto, false)
    if(cap.status == GpuSwapchainStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED swapchain capability: no hardware Vulkan device\n") }
    } else {
        ok = swapchain_expect("capability", &cap, 4u32, 4u32,
                              Color.rgba(0u8, 0u8, 0u8, 255u8)) && ok
    }
    if(cap.ok()) {
        ok = chk("swapchain-available",
                 ui_gpu::swapchain_available(GpuSwapchainSelection.Auto, false)) && ok
    }

    // The probe stays renderer-neutral: a real swapchain/present primitive does
    // not claim the UI renderer or acceleration.
    var probe = ui_gpu::probe()
    ok = chk("swapchain-not-renderer", !probe.renderer_implemented) && ok

    // Typed extension failures (injected before any device work).
    var no_headless = GpuSwapchainDesc.make(8u32, 8u32, color)
    no_headless.skip_headless_ext = true
    var nh = ui_gpu::swapchain_present(&no_headless)
    print_swapchain("no-headless-ext", &nh)
    ok = chk("swapchain-no-headless-ext", nh.status == GpuSwapchainStatus.ExtensionUnavailable &&
                                           !nh.presented() && nh.pixels.size() == 0u) && ok

    var no_surface = GpuSwapchainDesc.make(8u32, 8u32, color)
    no_surface.skip_surface_ext = true
    var ns = ui_gpu::swapchain_present(&no_surface)
    ok = chk("swapchain-no-surface-ext", ns.status == GpuSwapchainStatus.ExtensionUnavailable &&
                                          !ns.presented()) && ok

    var no_swapchain = GpuSwapchainDesc.make(8u32, 8u32, color)
    no_swapchain.skip_swapchain_ext = true
    var nsc = ui_gpu::swapchain_present(&no_swapchain)
    print_swapchain("no-swapchain-ext", &nsc)
    ok = chk("swapchain-no-swapchain-ext", nsc.status == GpuSwapchainStatus.ExtensionUnavailable &&
                                           !nsc.presented()) && ok

    // Typed no-present failure: the injected surface-support check refuses the
    // queue family, so no image is acquired and vkQueuePresentKHR is not called.
    var no_present = GpuSwapchainDesc.make(8u32, 8u32, color)
    no_present.inject_no_present = true
    var np = ui_gpu::swapchain_present(&no_present)
    print_swapchain("no-present", &np)
    ok = chk("swapchain-no-present", np.status == GpuSwapchainStatus.PresentUnsupported &&
                                      np.acquired_count == 0u32 && !np.presented()) && ok

    // Typed loader/device/argument failures.
    var bad_desc = GpuSwapchainDesc.make(8u32, 8u32, color)
    bad_desc.loader_path = string("/nonexistent/chemical-ui-test/libvulkan.so.1")
    var bad = ui_gpu::swapchain_present(&bad_desc)
    ok = chk("swapchain-bad-loader", bad.status == GpuSwapchainStatus.LoaderUnavailable &&
                                     !bad.presented() && bad.pixels.size() == 0u) && ok

    var missing_desc = GpuSwapchainDesc.make(8u32, 8u32, color)
    missing_desc.selection = GpuSwapchainSelection.Index
    missing_desc.device_index = 99u32
    var missing = ui_gpu::swapchain_present(&missing_desc)
    ok = chk("swapchain-missing-device", missing.status == GpuSwapchainStatus.NoDevice &&
                                          !missing.presented()) && ok

    var zero_desc = GpuSwapchainDesc.make(0u32, 8u32, color)
    var zero = ui_gpu::swapchain_present(&zero_desc)
    ok = chk("swapchain-zero-size", zero.status == GpuSwapchainStatus.InvalidArgument &&
                                    !zero.presented()) && ok
    return ok
}

func window_wsi_has_display() : bool {
    var d = environment::get("DISPLAY")
    if(d.is_some()) { switch(d) { Some(v) => { if(v.size() > 0u) { return true } } None() => { } } }
    var w = environment::get("WAYLAND_DISPLAY")
    if(w.is_some()) { switch(w) { Some(v) => { if(v.size() > 0u) { return true } } None() => { } } }
    return false
}

func print_window(label : *char, f : &GpuWindowFrame) {
    var sw : int = 0
    if(f.software) { sw = 1 } else { sw = 0 }
    unsafe {
        printf("gpu window %s status=%d backend=%d device='%s' software=%d format=%d color_space=%u present_mode=%d composite=%u extent=%ux%u current_extent=%ux%u images=%u acquired_index=%u acquired_count=%u presented_count=%u frames=%u/%u out_of_date=%u suboptimal=%u recreated=%u readback=%u/%u bytes=%u families=%u/%u queues=%u/%u last_present=%d wayland_ext=%d xlib_ext=%d init=%lluus acquire=%lluus submit=%lluus present=%lluus readback=%lluus total=%lluus msg='%s'\n",
               label, f.status as int, f.backend as int, f.device_name.data(), sw,
               f.format as int, f.color_space as int, f.present_mode as int,
               f.composite_alpha as int,
               f.width as int, f.height as int,
               f.current_extent_width as int, f.current_extent_height as int,
               f.image_count as int, f.acquired_index as int,
               f.acquired_count as int, f.presented_count as int,
               f.frames_acquired as int, f.frames_presented as int,
               f.out_of_date_count as int, f.suboptimal_count as int, f.recreated_count as int,
               f.readback_available as int, f.readback_bytes as int,
               f.bytes_expected() as int,
               f.graphics_queue_family as int, f.present_queue_family as int,
               f.graphics_queues as int, f.present_queues as int,
               f.last_present_result as int,
               f.wayland_surface_extension as int, f.xlib_surface_extension as int,
               f.init_micros, f.acquire_micros, f.submit_micros,
               f.present_micros, f.readback_micros, f.total_micros,
               f.message.data())
        fflush(null)
    }
}

enum WsiBackend { Wayland, X11, Win32 }

func window_wsi_expect(name : *char, f : &GpuWindowFrame, w : u32, h : u32,
                       color : Color, backend : WsiBackend) : bool {
    var ok = true
    ok = chk(name, f.ok()) && ok
    if(!f.ok()) { print_window(name, f) return false }
    print_window(name, f)
    ok = chk("window-width", f.width > 0u32 && f.height > 0u32) && ok
    if(f.current_extent_width != 0xFFFFFFFFu32 && f.current_extent_width != 0u32) {
        // X11 (and some other surfaces) fix the extent to the native drawable.
        ok = chk("window-current-extent", f.width == f.current_extent_width &&
                                         f.height == f.current_extent_height) && ok
        ok = chk("window-extent-covers-window", f.width >= w && f.height >= h) && ok
    } else {
        // Wayland lets the application choose the swapchain extent.
        ok = chk("window-requested-extent", f.width == w && f.height == h) && ok
    }
    ok = chk("window-format", f.format == GpuSwapchainFormat.Rgba8Unorm ||
                              f.format == GpuSwapchainFormat.Bgra8Unorm ||
                              f.format == GpuSwapchainFormat.Rgba8Srgb ||
                              f.format == GpuSwapchainFormat.Bgra8Srgb) && ok
    ok = chk("window-present-mode", f.present_mode == GpuSwapchainPresentMode.Fifo ||
                                    f.present_mode == GpuSwapchainPresentMode.Mailbox ||
                                    f.present_mode == GpuSwapchainPresentMode.Immediate ||
                                    f.present_mode == GpuSwapchainPresentMode.FifoRelaxed) && ok
    ok = chk("window-composite-alpha", f.composite_alpha != 0u32) && ok
    ok = chk("window-images", f.image_count >= 1u32 && f.acquired_index < f.image_count) && ok
    ok = chk("window-acquired", f.acquired_count == f.frames_acquired &&
                                f.frames_acquired >= f.frames_requested) && ok
    ok = chk("window-presented", f.presented_count == f.frames_presented &&
                                 f.frames_presented == f.frames_requested &&
                                 f.presented()) && ok
    ok = chk("window-present-result", f.last_present_result == 0i32 ||
                                      f.last_present_result == 1000001003i32) && ok
    ok = chk("window-surface", f.surface_created && f.surface_supported) && ok
    ok = chk("window-device-name", f.device_name.size() > 0u) && ok
    ok = chk("window-queue-families", f.graphics_queues > 0u32 &&
                                      f.present_queues > 0u32 &&
                                      f.graphics_queue_family < f.queue_family_count &&
                                      f.present_queue_family < f.queue_family_count) && ok
    ok = chk("window-timing", f.total_micros >= f.init_micros) && ok
    if(backend == WsiBackend.Wayland) {
        ok = chk("window-wayland-backend", f.backend == GpuWindowSurfaceBackend.Wayland) && ok
        ok = chk("window-wayland-extension", f.wayland_surface_extension) && ok
    } else if(backend == WsiBackend.X11) {
        ok = chk("window-x11-backend", f.backend == GpuWindowSurfaceBackend.X11) && ok
        ok = chk("window-x11-extension", f.xlib_surface_extension) && ok
    } else if(backend == WsiBackend.Win32) {
        ok = chk("window-win32-backend", f.backend == GpuWindowSurfaceBackend.Win32) && ok
        ok = chk("window-win32-extension", f.win32_surface_extension &&
                                             !f.wayland_surface_extension &&
                                             !f.xlib_surface_extension) && ok
    }
    ok = chk("window-readback", f.readback_available &&
                                f.readback_bytes == f.bytes_expected() &&
                                f.pixels.size() == (f.bytes_expected() as usize)) && ok
    ok = chk("window-all-pixels", f.all_pixels_equal(color)) && ok
    if(f.all_pixels_equal(color)) {
        var p0 = f.rgba_at(0u32, 0u32)
        var pc = f.rgba_at(f.width / 2u32, f.height / 2u32)
        unsafe {
            printf("gpu window %s readback-exact=%d first=%u,%u,%u,%u center=%u,%u,%u,%u\n",
                   name, 1,
                   p0.r as int, p0.g as int, p0.b as int, p0.a as int,
                   pc.r as int, pc.g as int, pc.b as int, pc.a as int)
            fflush(null)
        }
    }
    if(!f.all_pixels_equal(color)) {
        var first = f.rgba_at(0u32, 0u32)
        unsafe {
            printf("gpu window first pixel=%u,%u,%u,%u expected=%u,%u,%u,%u\n",
                   first.r as int, first.g as int, first.b as int, first.a as int,
                   color.r as int, color.g as int, color.b as int, color.a as int)
        }
    }
    return ok
}

if(!def.windows) {
func window_wsi_real() : bool {
    if(!window_wsi_has_display()) {
        unsafe { printf("gpu window-wsi BLOCKED no DISPLAY/WAYLAND_DISPLAY\n") }
        return true
    }
    var ok = true
    ok = chk("window-abi-layout", ui_gpu::vulkan_window_layout_ok() &&
                                  ui_gpu::vulkan_swapchain_layout_ok()) && ok

    // Typed argument failures never touch a native handle.
    var zero_frames = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    zero_frames.frames = 0u32
    var zf = ui_gpu::window_present(&zero_frames)
    print_window("zero-frames", &zf)
    ok = chk("window-zero-frames", zf.status == GpuSwapchainStatus.InvalidArgument &&
                                   !zf.presented()) && ok

    var no_wayland = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    no_wayland.backend = GpuWindowSurfaceBackend.Wayland
    var nw = ui_gpu::window_present(&no_wayland)
    print_window("no-wayland-handles", &nw)
    ok = chk("window-missing-wayland-handles", nw.status == GpuSwapchainStatus.SurfaceFailed &&
                                               !nw.presented()) && ok

    var no_x11 = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    no_x11.backend = GpuWindowSurfaceBackend.X11
    var nx = ui_gpu::window_present(&no_x11)
    print_window("no-x11-handles", &nx)
    ok = chk("window-missing-x11-handles", nx.status == GpuSwapchainStatus.SurfaceFailed &&
                                           !nx.presented()) && ok

    var no_handles = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    var nh = ui_gpu::window_present(&no_handles)
    print_window("no-handles", &nh)
    ok = chk("window-missing-handles", nh.status == GpuSwapchainStatus.SurfaceFailed &&
                                       !nh.presented()) && ok

    var created = window::Window.new("chemical-gpu-wsi", 160, 100)
    if(created is Result.Err) {
        unsafe { printf("gpu window-wsi BLOCKED window creation failed\n") }
        return ok
    }
    var Ok(win) = created else return false
    // Never flash the desktop: zero opacity and undecorated even if the caller
    // did not set CHEMICAL_UI_TEST_HIDDEN.
    win.set_opacity(0.0)
    win.set_decorated(false)
    win.show()
    var widget = unsafe(win.native_handle())
    var handles = unsafe(ui_native::gtk_native_wait_mapped(widget, 5000u32))
    if(!handles.ok()) {
        unsafe {
            printf("gpu window-wsi BLOCKED no native handles (mapped=%d realized=%d w=%u h=%u)\n",
                   handles.mapped as int, handles.realized as int,
                   handles.width as int, handles.height as int)
        }
        win.close()
        return ok
    }
    unsafe {
        printf("gpu window-wsi handles backend=%d wl_display=0x%llx wl_surface=0x%llx x11_display=0x%llx x11_window=0x%llx size=%ux%u scale=%u mapped=%d realized=%d\n",
               handles.backend as int, handles.wl_display, handles.wl_surface,
               handles.x11_display, handles.x11_window, handles.width as int,
               handles.height as int, handles.scale as int,
               handles.mapped as int, handles.realized as int)
        fflush(null)
    }
    ok = chk("window-wsi-realized", handles.realized) && ok
    ok = chk("window-wsi-mapped", handles.mapped) && ok
    ok = chk("window-wsi-size", handles.width > 0u32 && handles.height > 0u32) && ok
    unsafe(ui_native::gtk_native_make_translucent(widget))

    // A transparent PRE_MULTIPLIED clear is used intentionally: a hidden test
    // window must not flash, and the readback still proves exact pixels.
    var color = Color.rgba(0u8, 0u8, 0u8, 0u8)
    // Test-only flash audit: present an opaque clear to prove the hidden
    // zero-opacity GTK window does not become visible during a real present.
    var opaque_env = unsafe(getenv("CHEMICAL_UI_GPU_WSI_OPAQUE\0" as *char))
    if(opaque_env != null && unsafe(opaque_env[0]) != '0' as char) {
        color = Color.rgba(32u8, 96u8, 160u8, 255u8)
    }
    unsafe {
        printf("gpu window-wsi no-flash opacity=0 decorated=0 opaque_audit=%d clear=%u,%u,%u,%u\n",
               (opaque_env != null && unsafe(opaque_env[0]) != '0' as char) as int,
               color.r as int, color.g as int, color.b as int, color.a as int)
        fflush(null)
    }
    var frames = 3u32
    var frames_env = unsafe(getenv("CHEMICAL_UI_GPU_WSI_FRAMES\0" as *char))
    if(frames_env != null) {
        var n = unsafe(atoi(frames_env))
        if(n > 0 && n <= 64) { frames = n as u32 }
    }
    var desc = GpuWindowDesc.make(handles.width, handles.height, color)
    desc.frames = frames
    desc.readback = true
    var expect_backend = WsiBackend.X11
    if(handles.backend == ui_native::GtkNativeBackend.Wayland) {
        desc.backend = GpuWindowSurfaceBackend.Wayland
        desc.wl_display = handles.wl_display
        desc.wl_surface = handles.wl_surface
        expect_backend = WsiBackend.Wayland
    } else {
        desc.backend = GpuWindowSurfaceBackend.X11
        desc.x11_display = handles.x11_display
        desc.x11_window = handles.x11_window
    }
    var f = ui_gpu::window_present(&desc)
    if(f.status == GpuSwapchainStatus.NoDevice) {
        unsafe { printf("gpu window-wsi BLOCKED no Vulkan device for the native window surface\n") }
    } else {
        ok = window_wsi_expect("native-window", &f, handles.width, handles.height,
                               color, expect_backend) && ok
        if(f.ok()) {
            ok = chk("window-wsi-frames", f.frames_presented == frames &&
                                           f.acquired_count >= frames) && ok
            ok = chk("window-wsi-not-renderer", !ui_gpu::probe().renderer_implemented) && ok
        }
    }

    // Typed extension failures against the real handles.
    var no_surface = clone_window_desc(&desc)
    no_surface.skip_surface_ext = true
    var ns = ui_gpu::window_present(&no_surface)
    print_window("no-surface-ext", &ns)
    ok = chk("window-no-surface-ext", ns.status == GpuSwapchainStatus.ExtensionUnavailable &&
                                       !ns.presented()) && ok

    var no_backend = clone_window_desc(&desc)
    no_backend.skip_backend_ext = true
    var nb = ui_gpu::window_present(&no_backend)
    print_window("no-backend-ext", &nb)
    ok = chk("window-no-backend-ext", nb.status == GpuSwapchainStatus.ExtensionUnavailable &&
                                       !nb.presented()) && ok

    var no_swapchain = clone_window_desc(&desc)
    no_swapchain.skip_swapchain_ext = true
    var nsc = ui_gpu::window_present(&no_swapchain)
    print_window("no-swapchain-ext", &nsc)
    ok = chk("window-no-swapchain-ext", nsc.status == GpuSwapchainStatus.ExtensionUnavailable &&
                                          !nsc.presented()) && ok

    var bad_loader = clone_window_desc(&desc)
    bad_loader.loader_path = string("/nonexistent/chemical-ui-test/libvulkan.so.1")
    var bl = ui_gpu::window_present(&bad_loader)
    print_window("bad-loader", &bl)
    ok = chk("window-bad-loader", bl.status == GpuSwapchainStatus.LoaderUnavailable &&
                                  !bl.presented()) && ok

    win.close()
    return ok
}
} else {
func window_wsi_real() : bool {
    var ok = true
    ok = chk("window-abi-layout", ui_gpu::vulkan_window_layout_ok() &&
                                  ui_gpu::vulkan_swapchain_layout_ok()) && ok

    // Typed argument failures never touch a native handle.
    var zero_frames = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    zero_frames.frames = 0u32
    var zf = ui_gpu::window_present(&zero_frames)
    print_window("zero-frames", &zf)
    ok = chk("window-zero-frames", zf.status == GpuSwapchainStatus.InvalidArgument &&
                                   !zf.presented()) && ok

    var no_wayland = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    no_wayland.backend = GpuWindowSurfaceBackend.Wayland
    var nw = ui_gpu::window_present(&no_wayland)
    print_window("no-wayland-handles", &nw)
    ok = chk("window-missing-wayland-handles", nw.status == GpuSwapchainStatus.SurfaceFailed &&
                                               !nw.presented()) && ok

    var no_x11 = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    no_x11.backend = GpuWindowSurfaceBackend.X11
    var nx = ui_gpu::window_present(&no_x11)
    print_window("no-x11-handles", &nx)
    ok = chk("window-missing-x11-handles", nx.status == GpuSwapchainStatus.SurfaceFailed &&
                                           !nx.presented()) && ok

    var no_win32 = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    no_win32.backend = GpuWindowSurfaceBackend.Win32
    var nw32 = ui_gpu::window_present(&no_win32)
    print_window("no-win32-handles", &nw32)
    ok = chk("window-missing-win32-handles", nw32.status == GpuSwapchainStatus.SurfaceFailed &&
                                             !nw32.presented()) && ok

    var no_handles = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    var nh = ui_gpu::window_present(&no_handles)
    print_window("no-handles", &nh)
    ok = chk("window-missing-handles", nh.status == GpuSwapchainStatus.SurfaceFailed &&
                                       !nh.presented()) && ok

    var created = window::Window.new("chemical-gpu-wsi", 160, 100)
    if(created is Result.Err) {
        unsafe { printf("gpu window-wsi BLOCKED window creation failed\n") }
        return ok
    }
    var Ok(win) = created else return false
    // Never flash the desktop: zero opacity and undecorated even if the caller
    // did not set CHEMICAL_UI_TEST_HIDDEN.
    win.set_opacity(0.0)
    win.set_decorated(false)
    win.show()
    var hwnd : *mut void = null
    var hinstance : *mut void = null
    unsafe {
        hwnd = win.native_handle()
        hinstance = window::GetModuleHandleW(null) as *mut void
        printf("gpu window-wsi win32 handles hinstance=%p hwnd=%p client=%dx%d\n",
               hinstance, hwnd, win.client_size().width, win.client_size().height)
        fflush(null)
    }
    if(hwnd == null || hinstance == null) {
        unsafe { printf("gpu window-wsi BLOCKED no native Win32 handles\n") }
        win.close()
        return ok
    }
    var w = win.client_size().width as u32
    var h = win.client_size().height as u32
    ok = chk("window-wsi-hwnd", hwnd != null) && ok
    ok = chk("window-wsi-hinstance", hinstance != null) && ok
    ok = chk("window-wsi-size", w > 0u32 && h > 0u32) && ok

    // A transparent PRE_MULTIPLIED clear is used intentionally: a hidden test
    // window must not flash, and the readback still proves exact pixels.
    var color = Color.rgba(0u8, 0u8, 0u8, 0u8)
    var opaque_env = unsafe(getenv("CHEMICAL_UI_GPU_WSI_OPAQUE\0" as *char))
    if(opaque_env != null && unsafe(opaque_env[0]) != '0' as char) {
        color = Color.rgba(32u8, 96u8, 160u8, 255u8)
    }
    unsafe {
        printf("gpu window-wsi no-flash opacity=0 decorated=0 opaque_audit=%d clear=%u,%u,%u,%u\n",
               (opaque_env != null && unsafe(opaque_env[0]) != '0' as char) as int,
               color.r as int, color.g as int, color.b as int, color.a as int)
        fflush(null)
    }
    var frames = 3u32
    var frames_env = unsafe(getenv("CHEMICAL_UI_GPU_WSI_FRAMES\0" as *char))
    if(frames_env != null) {
        var n = unsafe(atoi(frames_env))
        if(n > 0 && n <= 64) { frames = n as u32 }
    }
    var desc = GpuWindowDesc.make(w, h, color)
    desc.frames = frames
    desc.readback = true
    desc.backend = GpuWindowSurfaceBackend.Win32
    desc.win32_hinstance = hinstance as u64
    desc.win32_hwnd = hwnd as u64
    var f = ui_gpu::window_present(&desc)
    if(f.status == GpuSwapchainStatus.NoDevice || f.status == GpuSwapchainStatus.ExtensionUnavailable) {
        unsafe { printf("gpu window-wsi BLOCKED win32 window status=%d msg='%s'\n", f.status as int, f.message.data()) }
    } else {
        ok = window_wsi_expect("native-window", &f, w, h, color, WsiBackend.Win32) && ok
        if(f.ok()) {
            ok = chk("window-wsi-frames", f.frames_presented == frames &&
                                           f.acquired_count >= frames) && ok
            ok = chk("window-wsi-not-renderer", !ui_gpu::probe().renderer_implemented) && ok
        }
    }

    // Typed extension failures against the real handles.
    var no_surface = clone_window_desc(&desc)
    no_surface.skip_surface_ext = true
    var ns = ui_gpu::window_present(&no_surface)
    print_window("no-surface-ext", &ns)
    ok = chk("window-no-surface-ext", ns.status == GpuSwapchainStatus.ExtensionUnavailable &&
                                       !ns.presented()) && ok

    var no_backend = clone_window_desc(&desc)
    no_backend.skip_backend_ext = true
    var nb = ui_gpu::window_present(&no_backend)
    print_window("no-backend-ext", &nb)
    ok = chk("window-no-backend-ext", nb.status == GpuSwapchainStatus.ExtensionUnavailable &&
                                       !nb.presented()) && ok

    var no_swapchain = clone_window_desc(&desc)
    no_swapchain.skip_swapchain_ext = true
    var nsc = ui_gpu::window_present(&no_swapchain)
    print_window("no-swapchain-ext", &nsc)
    ok = chk("window-no-swapchain-ext", nsc.status == GpuSwapchainStatus.ExtensionUnavailable &&
                                          !nsc.presented()) && ok

    var bad_loader = clone_window_desc(&desc)
    bad_loader.loader_path = string("/nonexistent/chemical-ui-test/vulkan-1.dll")
    var bl = ui_gpu::window_present(&bad_loader)
    print_window("bad-loader", &bl)
    ok = chk("window-bad-loader", bl.status == GpuSwapchainStatus.LoaderUnavailable &&
                                  !bl.presented()) && ok

    win.close()
    return ok
}
}

func clone_window_desc(src : &GpuWindowDesc) : GpuWindowDesc {
    var d = GpuWindowDesc.make(src.width, src.height, src.clear)
    d.selection = src.selection
    d.device_index = src.device_index
    d.allow_software = src.allow_software
    d.format = src.format
    d.present_mode = src.present_mode
    d.readback = src.readback
    d.frames = src.frames
    d.backend = src.backend
    d.wl_display = src.wl_display
    d.wl_surface = src.wl_surface
    d.x11_display = src.x11_display
    d.x11_window = src.x11_window
    d.win32_hinstance = src.win32_hinstance
    d.win32_hwnd = src.win32_hwnd
    d.skip_surface_ext = src.skip_surface_ext
    d.skip_backend_ext = src.skip_backend_ext
    d.skip_swapchain_ext = src.skip_swapchain_ext
    d.loader_path = src.loader_path.copy()
    return d
}

// P3.11d graphics pipeline. Expected FNV-1a hashes of the committed SPIR-V
// (scripts/ui-gpu-shaders.sh --print-hashes) and the exact quadrant colors the
// fragment shader writes before the tint push constant is applied.
const PIPELINE_VERT_FNV : u32 = 0x931e1ed5u32
const PIPELINE_FRAG_FNV : u32 = 0xd3f263bcu32
const PIPELINE_VERT_BYTES : u32 = 916u32
const PIPELINE_FRAG_BYTES : u32 = 1108u32

func print_pipeline(label : *char, img : &GpuPipelineImage) {
    var sw : int = 0
    if(img.software) { sw = 1 } else { sw = 0 }
    unsafe {
        printf("gpu pipeline %s status=%d device='%s' software=%d format=%d extent=%ux%u bytes=%u vert_spv=%u/%08x frag_spv=%u/%08x draws=%u verts=%u push=%u distinct=%u init=%lluus draw=%lluus readback=%lluus total=%lluus msg='%s'\n",
               label, img.status as int, img.device_name.data(), sw,
               img.format as int, img.width as int, img.height as int,
               img.bytes as int,
               img.vertex_shader_bytes as int, img.vertex_shader_hash,
               img.fragment_shader_bytes as int, img.fragment_shader_hash,
               img.draw_calls as int, img.vertices_per_draw as int,
               img.pipeline_layout_push_bytes as int,
               img.distinct_color_count() as int,
               img.init_micros, img.draw_micros, img.readback_micros,
               img.total_micros, img.message.data())
        fflush(null)
    }
}

// Exact four-quadrant assertion. `tint` channels are 0 or 255 in the tests, so
// base(shader) * tint stays byte-exact.
func pipeline_expect_quadrants(name : *char, img : &GpuPipelineImage,
                               tint : Color) : bool {
    var ok = true
    if(!img.ok()) { print_pipeline(name, img) return false }
    var w = img.width
    var h = img.height
    var qx0 = w / 4u32
    var qx1 = (w * 3u32) / 4u32
    var qy0 = h / 4u32
    var qy1 = (h * 3u32) / 4u32
    var tl = Color.rgba(tint.r, 0u8, 0u8, tint.a)
    var tr = Color.rgba(0u8, tint.g, 0u8, tint.a)
    var bl = Color.rgba(0u8, 0u8, tint.b, tint.a)
    var br = Color.rgba(tint.r, tint.g, tint.b, tint.a)
    ok = chk("pipeline-top-left", img.pixel_matches(qx0, qy0, tl)) && ok
    ok = chk("pipeline-top-right", img.pixel_matches(qx1, qy0, tr)) && ok
    ok = chk("pipeline-bottom-left", img.pixel_matches(qx0, qy1, bl)) && ok
    ok = chk("pipeline-bottom-right", img.pixel_matches(qx1, qy1, br)) && ok
    if(!ok) {
        var a = img.rgba_at(qx0, qy0)
        var b = img.rgba_at(qx1, qy0)
        var c = img.rgba_at(qx0, qy1)
        var d = img.rgba_at(qx1, qy1)
        unsafe {
            printf("gpu pipeline %s got=%u,%u,%u,%u %u,%u,%u,%u %u,%u,%u,%u %u,%u,%u,%u\n",
                   name, a.r as int, a.g as int, a.b as int, a.a as int,
                   b.r as int, b.g as int, b.b as int, b.a as int,
                   c.r as int, c.g as int, c.b as int, c.a as int,
                   d.r as int, d.g as int, d.b as int, d.a as int)
        }
    }
    return ok
}

public func pipeline_real() : bool {
    var ok = true
    // P9.5a: the pipeline records have their exact LP64 layout and the shader
    // words are the committed SPIR-V (magic + word count + FNV-1a), not a
    // fabricated buffer.
    ok = chk("pipeline-abi-layout", ui_gpu::vulkan_pipeline_layout_ok()) && ok
    ok = chk("pipeline-shader-embed",
             ui_gpu::SPIRV_FULLSCREEN_VERT_BYTES == PIPELINE_VERT_BYTES &&
             ui_gpu::SPIRV_FULLSCREEN_FRAG_BYTES == PIPELINE_FRAG_BYTES &&
             ui_gpu::SPIRV_FULLSCREEN_VERT_WORD_COUNT == PIPELINE_VERT_BYTES / 4u32 &&
             ui_gpu::SPIRV_FULLSCREEN_FRAG_WORD_COUNT == PIPELINE_FRAG_BYTES / 4u32 &&
             ui_gpu::SPIRV_FULLSCREEN_VERT_FNV1A == PIPELINE_VERT_FNV &&
             ui_gpu::SPIRV_FULLSCREEN_FRAG_FNV1A == PIPELINE_FRAG_FNV &&
             ui_gpu::SPIRV_FULLSCREEN_VERT_WORDS[0] == 0x07230203u32 &&
             ui_gpu::SPIRV_FULLSCREEN_FRAG_WORDS[0] == 0x07230203u32) && ok
    var clear = Color.rgba(16u8, 32u8, 48u8, 255u8)
    var white = Color.rgba(255u8, 255u8, 255u8, 255u8)

    // Hardware (RADV): identity tint, exact shader quadrants.
    var hw_desc = GpuPipelineDesc.make(48u32, 32u32, clear)
    hw_desc.selection = GpuPipelineSelection.Hardware
    var hw = ui_gpu::pipeline_draw(&hw_desc)
    print_pipeline("hardware", &hw)
    if(hw.status == GpuPipelineStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED pipeline hardware: no hardware Vulkan device\n") }
    } else {
        ok = pipeline_expect_quadrants("pipeline-hardware", &hw, white) && ok
        if(hw.ok()) {
            ok = chk("pipeline-hardware-not-software", !hw.software) && ok
            ok = chk("pipeline-hardware-extent", hw.width == 48u32 && hw.height == 32u32) && ok
            ok = chk("pipeline-hardware-bytes", hw.bytes == 48u32 * 32u32 * 4u32 &&
                                               hw.pixels.size() == (hw.bytes as usize)) && ok
            ok = chk("pipeline-hardware-format", hw.format == GpuPipelineFormat.Rgba8Unorm ||
                                                 hw.format == GpuPipelineFormat.Bgra8Unorm) && ok
            ok = chk("pipeline-hardware-device", hw.device_name.size() > 0u &&
                                                  hw.graphics_queues > 0u32) && ok
            ok = chk("pipeline-hardware-shader-bytes",
                     hw.vertex_shader_bytes == PIPELINE_VERT_BYTES &&
                     hw.fragment_shader_bytes == PIPELINE_FRAG_BYTES) && ok
            ok = chk("pipeline-hardware-shader-hashes",
                     hw.vertex_shader_hash == PIPELINE_VERT_FNV &&
                     hw.fragment_shader_hash == PIPELINE_FRAG_FNV) && ok
            ok = chk("pipeline-hardware-draw", hw.draw_calls == 1u32 &&
                                               hw.vertices_per_draw == 3u32) && ok
            ok = chk("pipeline-hardware-push", hw.pipeline_layout_push_bytes == 16u32) && ok
            ok = chk("pipeline-hardware-distinct", hw.distinct_color_count() == 4u32) && ok
            ok = chk("pipeline-hardware-not-clear",
                     !hw.pixel_matches(hw.width / 2u32, hw.height / 2u32, clear)) && ok
            ok = chk("pipeline-hardware-timing", hw.total_micros >= hw.init_micros &&
                                                  hw.draw_micros > 0u64) && ok

            // Push-constant tint: zero the red channel only. Top-left red
            // becomes black while top-right green is unchanged, proving the
            // pipeline layout's pushed bytes reach the shader.
            var tint_desc = GpuPipelineDesc.make(48u32, 32u32, clear)
            tint_desc.selection = GpuPipelineSelection.Hardware
            tint_desc.tint = Color.rgba(0u8, 255u8, 255u8, 255u8)
            var tinted = ui_gpu::pipeline_draw(&tint_desc)
            print_pipeline("hardware-tint", &tinted)
            ok = pipeline_expect_quadrants("pipeline-hardware-tint", &tinted,
                                           tint_desc.tint) && ok
            if(tinted.ok()) {
                ok = chk("pipeline-tint-black-corner",
                         tinted.pixel_matches(6u32, 4u32,
                                              Color.rgba(0u8, 0u8, 0u8, 255u8))) && ok
                ok = chk("pipeline-tint-green-corner",
                         tinted.pixel_matches(30u32, 4u32,
                                              Color.rgba(0u8, 255u8, 0u8, 255u8))) && ok
            }
        }
    }

    // Software (llvmpipe): same shader, same exact pixels.
    var sw_desc = GpuPipelineDesc.make(24u32, 16u32, Color.rgba(255u8, 0u8, 0u8, 255u8))
    sw_desc.selection = GpuPipelineSelection.Software
    var sw = ui_gpu::pipeline_draw(&sw_desc)
    print_pipeline("software", &sw)
    if(sw.status == GpuPipelineStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED pipeline software: no software Vulkan device\n") }
    } else {
        ok = pipeline_expect_quadrants("pipeline-software", &sw, white) && ok
        if(sw.ok()) {
            ok = chk("pipeline-software-kind", sw.software) && ok
            ok = chk("pipeline-software-extent", sw.width == 24u32 && sw.height == 16u32) && ok
            ok = chk("pipeline-software-shader-hashes",
                     sw.vertex_shader_hash == PIPELINE_VERT_FNV &&
                     sw.fragment_shader_hash == PIPELINE_FRAG_FNV) && ok
            ok = chk("pipeline-software-draw", sw.draw_calls == 1u32 &&
                                               sw.vertices_per_draw == 3u32) && ok
            ok = chk("pipeline-software-distinct", sw.distinct_color_count() == 4u32) && ok
        }
    }

    // Explicit BGRA8 image format reads back byte-swapped to RGBA8.
    var bgra_desc = GpuPipelineDesc.make(16u32, 16u32, clear)
    bgra_desc.format = GpuPipelineFormat.Bgra8Unorm
    var bgra = ui_gpu::pipeline_draw(&bgra_desc)
    print_pipeline("bgra8", &bgra)
    if(bgra.status == GpuPipelineStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED pipeline bgra8: no Vulkan device\n") }
    } else {
        ok = pipeline_expect_quadrants("pipeline-bgra8", &bgra, white) && ok
        if(bgra.ok()) {
            ok = chk("pipeline-bgra8-format", bgra.format == GpuPipelineFormat.Bgra8Unorm) && ok
        }
    }

    // Real capability check through the same pipeline path.
    var cap = ui_gpu::pipeline_capabilities(GpuPipelineSelection.Auto, false)
    print_pipeline("capability", &cap)
    if(cap.status == GpuPipelineStatus.NoDevice) {
        unsafe { printf("gpu BLOCKED pipeline capability: no hardware Vulkan device\n") }
    } else {
        ok = pipeline_expect_quadrants("pipeline-capability", &cap, white) && ok
        if(cap.ok()) {
            ok = chk("pipeline-capability-extent", cap.width == 16u32 && cap.height == 16u32) && ok
            ok = chk("pipeline-capability-available",
                     ui_gpu::pipeline_available(GpuPipelineSelection.Auto, false)) && ok
        }
    }

    // Typed shader failure: corrupt SPIR-V must be rejected, not drawn.
    var bad_shader = GpuPipelineDesc.make(8u32, 8u32, clear)
    bad_shader.inject_bad_shader = true
    var bad = ui_gpu::pipeline_draw(&bad_shader)
    print_pipeline("bad-shader", &bad)
    ok = chk("pipeline-bad-shader-status",
             bad.status == GpuPipelineStatus.ShaderModuleFailed ||
             bad.status == GpuPipelineStatus.ShaderInvalid) && ok
    ok = chk("pipeline-bad-shader-no-pixels", !bad.ok() && bad.pixels.size() == 0u) && ok

    // Typed loader/device/argument failures.
    var bad_loader = GpuPipelineDesc.make(8u32, 8u32, clear)
    bad_loader.loader_path = string("/nonexistent/chemical-ui-test/libvulkan.so.1")
    var bl = ui_gpu::pipeline_draw(&bad_loader)
    ok = chk("pipeline-bad-loader", bl.status == GpuPipelineStatus.LoaderUnavailable &&
                                    !bl.ok() && bl.pixels.size() == 0u) && ok

    var missing = GpuPipelineDesc.make(8u32, 8u32, clear)
    missing.selection = GpuPipelineSelection.Index
    missing.device_index = 99u32
    var md = ui_gpu::pipeline_draw(&missing)
    ok = chk("pipeline-missing-device", md.status == GpuPipelineStatus.NoDevice &&
                                        !md.ok()) && ok

    var zero = GpuPipelineDesc.make(0u32, 8u32, clear)
    var z = ui_gpu::pipeline_draw(&zero)
    ok = chk("pipeline-zero-size", z.status == GpuPipelineStatus.InvalidArgument &&
                                   !z.ok()) && ok

    // The probe stays renderer-neutral: a real pipeline/draw primitive is not
    // the UI renderer.
    ok = chk("pipeline-not-renderer", !ui_gpu::probe().renderer_implemented) && ok
    return ok
}

// P3.11e texture upload + sample + readback/present.
const TEXTURE_VERT_FNV : u32 = 0x931e1ed5u32
const TEXTURE_FRAG_FNV : u32 = 0xb5d9dcd9u32
const TEXTURE_VERT_BYTES : u32 = 916u32
const TEXTURE_FRAG_BYTES : u32 = 476u32

func texture_pattern(w : u32, h : u32, seed : u32) : vector<u8> {
    var v = vector<u8>()
    v.resize((w as usize) * (h as usize) * 4u)
    var p = v.mutable_data()
    var y = 0u32
    while(y < h) {
        var x = 0u32
        while(x < w) {
            var i = (y * w + x) * 4u32
            unsafe {
                p[i] = ((x * 7u32 + y * 3u32 + seed) & 255u32) as u8
                p[i + 1u32] = ((x * 13u32 + y * 29u32 + seed * 3u32) & 255u32) as u8
                p[i + 2u32] = ((x * 31u32 + y * 11u32 + seed * 7u32) & 255u32) as u8
                var a = 255u32 - (((x + y + seed) & 7u32) * 23u32)
                p[i + 3u32] = a as u8
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    return v
}

func print_texture(label : *char, img : &GpuTextureImage, diff : u32) {
    var sw : int = 0
    if(img.software) { sw = 1 } else { sw = 0 }
    var presented : int = 0
    if(img.presented) { presented = 1 } else { presented = 0 }
    unsafe {
        printf("gpu texture %s status=%d target=%d device='%s' software=%d extent=%ux%u texfmt=%d tgtfmt=%d src=%u bytes=%u diff=%u draws=%u verts=%u desc=%u nearest=%d frames=%u acquired=%u presented=%d/%u init=%lluus upload=%lluus draw=%lluus readback=%lluus present=%lluus total=%lluus msg='%s'\n",
               label, img.status as int, img.target as int, img.device_name.data(), sw,
               img.width as int, img.height as int, img.texture_format as int,
               img.target_format as int, img.texture_bytes as int, img.bytes as int,
               diff as int, img.draw_calls as int, img.vertices_per_draw as int,
               img.descriptor_bindings as int, img.sampler_nearest as int,
               img.frames_requested as int, img.frames_acquired as int,
               presented, img.frames_presented as int,
               img.init_micros, img.upload_micros, img.draw_micros,
               img.readback_micros, img.present_micros, img.total_micros,
               img.message.data())
        fflush(null)
    }
}

func texture_expect(name : *char, w : u32, h : u32,
                    selection : GpuPipelineSelection,
                    texture_format : GpuTextureFormat,
                    target_format : GpuTextureFormat) : bool {
    var ok = true
    var pattern = texture_pattern(w, h, 17u32)
    var desc = GpuTextureDesc.make(w, h)
    desc.selection = selection
    desc.texture_format = texture_format
    desc.target_format = target_format
    desc.target = GpuTextureTarget.Offscreen
    desc.readback = true
    var img = texture_sample(&desc, pattern.as_span())
    var diff = img.differing_bytes(pattern.as_span())
    print_texture(name, &img, diff)
    if(img.status == GpuTextureStatus.NoDevice) {
        unsafe { printf("gpu texture %s BLOCKED no Vulkan device\n", name) }
        return true
    }
    ok = chk("texture-status", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("texture-extent", img.width == w && img.height == h) && ok
    ok = chk("texture-bytes", img.bytes == w * h * 4u32 &&
                             img.pixels.size() == (img.bytes as usize) &&
                             img.texture_bytes == w * h * 4u32) && ok
    ok = chk("texture-exact", diff == 0u32 && img.exact_match(pattern.as_span())) && ok
    if(w * h > 1u32) {
        ok = chk("texture-distinct", img.distinct_color_count() > 1u32) && ok
    }
    ok = chk("texture-draw", img.draw_calls == 1u32 &&
                             img.vertices_per_draw == 3u32) && ok
    ok = chk("texture-descriptor", img.descriptor_bindings == 1u32 &&
                                   img.sampler_nearest) && ok
    ok = chk("texture-shader-bytes", img.vertex_shader_bytes == TEXTURE_VERT_BYTES &&
                                     img.fragment_shader_bytes == TEXTURE_FRAG_BYTES) && ok
    ok = chk("texture-shader-hashes", img.vertex_shader_hash == TEXTURE_VERT_FNV &&
                                      img.fragment_shader_hash == TEXTURE_FRAG_FNV) && ok
    if(texture_format == GpuTextureFormat.Bgra8Unorm) {
        ok = chk("texture-texfmt-bgra", img.texture_format == GpuTextureFormat.Bgra8Unorm) && ok
    } else {
        ok = chk("texture-texfmt-rgba", img.texture_format == GpuTextureFormat.Rgba8Unorm) && ok
    }
    if(target_format == GpuTextureFormat.Bgra8Unorm) {
        ok = chk("texture-tgtfmt-bgra", img.target_format == GpuTextureFormat.Bgra8Unorm) && ok
    } else {
        ok = chk("texture-tgtfmt-rgba", img.target_format == GpuTextureFormat.Rgba8Unorm) && ok
    }
    ok = chk("texture-timing", img.total_micros >= img.init_micros &&
                               img.draw_micros > 0u64) && ok
    return ok
}

func texture_headless(name : *char, w : u32, h : u32,
                      selection : GpuPipelineSelection, frames : u32) : bool {
    var ok = true
    var pattern = texture_pattern(w, h, 41u32)
    var desc = GpuTextureDesc.make(w, h)
    desc.selection = selection
    desc.target = GpuTextureTarget.Headless
    desc.readback = true
    desc.frames = frames
    var img = texture_sample(&desc, pattern.as_span())
    var diff = img.differing_bytes(pattern.as_span())
    print_texture(name, &img, diff)
    if(img.status == GpuTextureStatus.NoDevice ||
       img.status == GpuTextureStatus.ExtensionUnavailable) {
        unsafe { printf("gpu texture %s BLOCKED no headless surface device\n", name) }
        return true
    }
    ok = chk("texture-headless-status", img.ok()) && ok
    if(!img.ok()) { return false }
    ok = chk("texture-headless-surface", img.surface_created && img.image_count > 0u32) && ok
    ok = chk("texture-headless-present", img.presented &&
                                          img.frames_presented == frames &&
                                          img.frames_acquired >= frames) && ok
    ok = chk("texture-headless-extent", img.width == w && img.height == h) && ok
    if(img.width == w && img.height == h) {
        ok = chk("texture-headless-exact", diff == 0u32 &&
                                           img.exact_match(pattern.as_span())) && ok
    }
    ok = chk("texture-headless-draws", img.draw_calls == frames &&
                                       img.vertices_per_draw == 3u32) && ok
    return ok
}

func texture_failure(name : *char, desc : &GpuTextureDesc, pattern : &[u8],
                     expected : GpuTextureStatus) : bool {
    var img = texture_sample(desc, pattern)
    print_texture(name, &img, 0xFFFFFFFFu32)
    var ok = chk("texture-failure-status", img.status == expected && !img.ok()) &&
             chk("texture-failure-no-pixels", img.pixels.size() == 0u)
    return ok
}

func texture_typed_failures() : bool {
    var ok = true
    var pattern = texture_pattern(4u32, 4u32, 7u32)
    var base = GpuTextureDesc.make(4u32, 4u32)

    var bad_sampler = GpuTextureDesc.make(4u32, 4u32)
    bad_sampler.inject_bad_sampler = true
    ok = texture_failure("bad-sampler", &bad_sampler, pattern.as_span(),
                         GpuTextureStatus.SamplerFailed) && ok

    var bad_descriptor = GpuTextureDesc.make(4u32, 4u32)
    bad_descriptor.inject_bad_descriptor = true
    ok = texture_failure("bad-descriptor", &bad_descriptor, pattern.as_span(),
                         GpuTextureStatus.DescriptorFailed) && ok

    var bad_pipeline = GpuTextureDesc.make(4u32, 4u32)
    bad_pipeline.inject_bad_pipeline = true
    ok = texture_failure("bad-pipeline", &bad_pipeline, pattern.as_span(),
                         GpuTextureStatus.PipelineFailed) && ok

    var bad_draw = GpuTextureDesc.make(4u32, 4u32)
    bad_draw.inject_bad_draw = true
    ok = texture_failure("bad-draw", &bad_draw, pattern.as_span(),
                         GpuTextureStatus.DrawFailed) && ok

    var bad_shader = GpuTextureDesc.make(4u32, 4u32)
    bad_shader.inject_bad_shader = true
    var bs = texture_sample(&bad_shader, pattern.as_span())
    print_texture("bad-shader", &bs, 0xFFFFFFFFu32)
    ok = chk("texture-bad-shader", (bs.status == GpuTextureStatus.ShaderModuleFailed ||
                                    bs.status == GpuTextureStatus.ShaderInvalid) &&
                                   bs.pixels.size() == 0u) && ok

    var zero = GpuTextureDesc.make(0u32, 4u32)
    ok = texture_failure("zero-width", &zero, pattern.as_span(),
                         GpuTextureStatus.InvalidArgument) && ok

    var huge = GpuTextureDesc.make(20000u32, 4u32)
    ok = texture_failure("huge", &huge, pattern.as_span(),
                         GpuTextureStatus.InvalidArgument) && ok

    var short_src = texture_sample(&base, unsafe(std::span<u8>(pattern.data(), 8u)))
    print_texture("short-source", &short_src, 0xFFFFFFFFu32)
    ok = chk("texture-short-source", short_src.status == GpuTextureStatus.UploadFailed &&
                                    short_src.pixels.size() == 0u) && ok

    var bad_loader = GpuTextureDesc.make(4u32, 4u32)
    bad_loader.loader_path = string("/nonexistent/chemical-ui-test/libvulkan.so.1")
    ok = texture_failure("bad-loader", &bad_loader, pattern.as_span(),
                         GpuTextureStatus.LoaderUnavailable) && ok

    var missing = GpuTextureDesc.make(4u32, 4u32)
    missing.selection = GpuPipelineSelection.Index
    missing.device_index = 99u32
    ok = texture_failure("missing-device", &missing, pattern.as_span(),
                         GpuTextureStatus.NoDevice) && ok

    var no_handles = GpuTextureDesc.make(4u32, 4u32)
    no_handles.target = GpuTextureTarget.Window
    ok = texture_failure("window-no-handles", &no_handles, pattern.as_span(),
                         GpuTextureStatus.SurfaceFailed) && ok

    var no_surface = GpuTextureDesc.make(4u32, 4u32)
    no_surface.target = GpuTextureTarget.Headless
    no_surface.skip_surface_ext = true
    ok = texture_failure("headless-no-surface-ext", &no_surface, pattern.as_span(),
                         GpuTextureStatus.ExtensionUnavailable) && ok

    var no_backend = GpuTextureDesc.make(4u32, 4u32)
    no_backend.target = GpuTextureTarget.Headless
    no_backend.skip_backend_ext = true
    ok = texture_failure("headless-no-backend-ext", &no_backend, pattern.as_span(),
                         GpuTextureStatus.ExtensionUnavailable) && ok

    var no_swapchain = GpuTextureDesc.make(4u32, 4u32)
    no_swapchain.target = GpuTextureTarget.Headless
    no_swapchain.skip_swapchain_ext = true
    ok = texture_failure("headless-no-swapchain-ext", &no_swapchain, pattern.as_span(),
                         GpuTextureStatus.ExtensionUnavailable) && ok

    var no_present = GpuTextureDesc.make(4u32, 4u32)
    no_present.target = GpuTextureTarget.Headless
    no_present.inject_no_present = true
    var np = texture_sample(&no_present, pattern.as_span())
    print_texture("headless-no-present", &np, 0xFFFFFFFFu32)
    ok = chk("texture-no-present", np.status == GpuTextureStatus.PresentUnsupported &&
                                   !np.presented) && ok
    return ok
}

// A real production UI scene used for the GPU frame parity check.
public struct TextureFrameApp {
    var dark : bool
}

impl Application for TextureFrameApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId, UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var page = b.column(key("p311e_page"), Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.LG).gap(Space.MD))
        b.child(root, page)
        var title = b.text(key("p311e_title"), "GPU frame parity",
                           Style.new().height(Dim.Px(32.0f)).text(TextRole.H2).foreground(ColorToken.OnSurface))
        b.child(page, title)
        var c = card(b, key("p311e_card"), CardProps.make("Texture upload"))
        b.style(c, Style.new().width(Dim.Fill()))
        b.child(page, c)
        var body = b.text(key("p311e_body"), "CPU raster -> Vulkan texture -> GPU readback",
                          Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap))
        b.child(c, body)
        var badges = b.row(key("p311e_badges"), Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))
        b.child(c, badges)
        b.child(badges, badge(b, key("p311e_b1"), BadgeProps.make("Exact parity", BadgeTone.Success)))
        b.child(badges, badge(b, key("p311e_b2"), BadgeProps.make("RADV", BadgeTone.Primary)))
        b.child(badges, badge(b, key("p311e_b3"), BadgeProps.make("llvmpipe", BadgeTone.Neutral)))
        var actions = b.row(key("p311e_actions"), Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))
        b.child(c, actions)
        b.child(actions, button(b, key("p311e_btn1"), ButtonProps.make("Upload", CommandId.make(9001u32), ButtonVariant.Primary)))
        b.child(actions, button(b, key("p311e_btn2"), ButtonProps.make("Sample", CommandId.make(9002u32), ButtonVariant.Secondary)))
        b.child(actions, checkbox(b, key("p311e_check"), CheckboxProps.make("GPU readback", CommandId.make(9003u32), true)))
        return Result.Ok<NodeId, UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        return CloseAction.Allow
    }
}

func texture_ui_frame() : bool {
    var ok = true
    var app = TextureFrameApp { dark : false }
    var opts = Options.make()
    opts.width = 220
    opts.height = 140
    opts.max_frames = 1u32
    opts.fixed_time = true
    opts.headless = true
    opts.theme = ThemeMode.Light
    opts.scale = 1.0f
    opts.font_file = "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"

    var build_dir = path::PathBuf.from("lang/tests/ui/build")
    var _mk = fs::create_dir_all(&build_dir.as_path())
    var cpu_png = path::PathBuf.from("lang/tests/ui/build/p3.11e-ui-frame.png")
    var shot = run_headless_shot(&mut app, opts, cpu_png.as_view())
    if(shot is Result.Err) {
        unsafe { printf("gpu texture ui-frame FAIL headless screenshot error\n") }
        return false
    }
    var Ok(shot_ok) = shot else return false
    if(shot_ok.width != 220u32 || shot_ok.height != 140u32) {
        unsafe { printf("gpu texture ui-frame FAIL screenshot extent %ux%u\n", shot_ok.width as int, shot_ok.height as int) }
        return false
    }
    var read = fs::read(&cpu_png.as_path())
    if(read is Result.Err) {
        unsafe { printf("gpu texture ui-frame FAIL png read\n") }
        return false
    }
    var Ok(png_bytes) = read else return false
    var decoded = image::Image.from_png(png_bytes.as_span())
    if(decoded is Result.Err) {
        unsafe { printf("gpu texture ui-frame FAIL png decode\n") }
        return false
    }
    var Ok(cpu_img) = decoded else return false
    if(cpu_img.width() != 220 || cpu_img.height() != 140 || cpu_img.channels() != 4) {
        unsafe { printf("gpu texture ui-frame FAIL decoded %dx%d ch=%d\n",
                        cpu_img.width(), cpu_img.height(), cpu_img.channels()) }
        return false
    }
    var cpu = cpu_img.pixels()
    var desc = GpuTextureDesc.make(220u32, 140u32)
    desc.target = GpuTextureTarget.Offscreen
    desc.readback = true
    var hw_desc = clone_texture_desc(&desc)
    hw_desc.selection = GpuPipelineSelection.Hardware
    var hw = texture_sample(&hw_desc, cpu)
    var hw_diff = hw.differing_bytes(cpu)
    print_texture("ui-frame-hardware", &hw, hw_diff)
    if(hw.status == GpuTextureStatus.NoDevice) {
        unsafe { printf("gpu texture ui-frame hardware BLOCKED no hardware device\n") }
    } else {
        ok = chk("texture-ui-frame-status", hw.ok()) && ok
        if(hw.ok()) {
            ok = chk("texture-ui-frame-extent", hw.width == 220u32 && hw.height == 140u32) && ok
            ok = chk("texture-ui-frame-exact", hw_diff == 0u32 && hw.exact_match(cpu)) && ok
            ok = chk("texture-ui-frame-distinct", hw.distinct_color_count() > 8u32) && ok
            ok = chk("texture-ui-frame-not-clear", hw.distinct_color_count() > 1u32) && ok
            save_texture_png(&hw, "lang/tests/ui/build/p3.11e-gpu-readback.png")
        }
    }

    var sw_desc = clone_texture_desc(&desc)
    sw_desc.selection = GpuPipelineSelection.Software
    var sw = texture_sample(&sw_desc, cpu)
    var sw_diff = sw.differing_bytes(cpu)
    print_texture("ui-frame-software", &sw, sw_diff)
    if(sw.status == GpuTextureStatus.NoDevice) {
        unsafe { printf("gpu texture ui-frame software BLOCKED no software device\n") }
    } else {
        ok = chk("texture-ui-frame-sw-status", sw.ok() && sw.software) && ok
        if(sw.ok()) {
            ok = chk("texture-ui-frame-sw-exact", sw_diff == 0u32 && sw.exact_match(cpu)) && ok
        }
    }
    return ok
}

// ── P3.11f real Vulkan solid-rectangle batch ───────────────────────────────

const QUAD_VERT_FNV : u32 = 0x14ecb52cu32
const QUAD_FRAG_FNV : u32 = 0xa7d9b0f9u32
const QUAD_VERT_BYTES : u32 = 1104u32
const QUAD_FRAG_BYTES : u32 = 312u32

func quad_default_text_style() : TextStyle {
    return TextStyle {
        family : FontFamily.Ui, family_name : "", size : 14.0f,
        weight : FontWeight.Regular, italic : false,
        line_height : 20.0f / 14.0f, letter_spacing : 0.0f,
        features : TextFeatures { ligatures : false, tabular_numbers : false,
            slashed_zero : false, stylistic_set : 0u8, raw_tags : zeroed<[0]u32>() },
        tab_size : 4u8
    }
}

// A DisplayCommand for one solid rectangle, with an explicit per-command
// opacity and device-space clip. Used to feed the real CPU Rasterizer with
// exactly the same rectangles the GPU batch receives.
func quad_rect_command(r : Rect, color : Color, opacity : float,
                       tr : Transform2D, clip : Rect, has_clip : bool) : ui_internal::DisplayCommand {
    return ui_internal::DisplayCommand {
        kind : ui_internal::DisplayCommandKind.Rect, rect : r,
        p0 : Point.zero(), p1 : Point.zero(), radius : 0.0f, width : 0.0f,
        opacity : opacity, color : color, transform : tr, clip : clip,
        has_clip : has_clip, text : "", text_style : quad_default_text_style(),
        baseline : 0.0f, layer : 0u8, z : 0i32, path_index : 0u32,
        has_path_gradient : false, text_transformed : false,
        stroke_cap : 0u8, stroke_join : 0u8, gradient_index : 0u32,
        image : ImageHandle.zero(), image_fit : ImageFit.Fill,
        image_filter : ImageFilter.Nearest, nine_slice : NineSlice.none(),
        icon : IconId.zero(), glyph_start : 0u32, glyph_count : 0u32
    }
}

// Real CPU reference: fill the buffer with the same clear color, then rasterize
// the same rectangles with the real Rasterizer/ColorBuffer. `render_tile(...,
// false)` preserves the clear color (render() would clear to zero).
func quad_cpu_reference(rects : &[GpuRect], w : u32, h : u32, scale : float,
                        clear : Color, clip : Rect, has_clip : bool) : ui_internal::ColorBuffer {
    var buf = ui_internal::ColorBuffer.new(w, h)
    unsafe(ui_internal::raster_fill(&raw mut buf, clear))
    var ds = ui_internal::DisplayState.new((rects.size() as u32) + 1u32)
    var tr = Transform2D.scale(scale, scale)
    var i : size_t = 0u
    while(i < rects.size()) {
        var rr = unsafe(rects.data()[i])
        ds.list.commands.push(quad_rect_command(rr.rect, rr.color, rr.opacity,
                                                tr, clip, has_clip))
        i = i + 1u
    }
    var raster = unsafe(ui_internal::Rasterizer.new(&raw mut buf))
    var _ = raster.render_tile(&ds.list,
        Rect.new(0.0f, 0.0f, w as float, h as float), false)
    return buf
}

func clone_quad_desc(src : &GpuRectBatchDesc) : GpuRectBatchDesc {
    var d = GpuRectBatchDesc.make(src.width, src.height)
    d.scale = src.scale
    d.clear = src.clear
    d.clip = src.clip
    d.has_clip = src.has_clip
    d.selection = src.selection
    d.device_index = src.device_index
    d.allow_software = src.allow_software
    d.format = src.format
    d.inject_bad_vertex_buffer = src.inject_bad_vertex_buffer
    d.inject_bad_index_buffer = src.inject_bad_index_buffer
    d.inject_bad_shader = src.inject_bad_shader
    d.inject_bad_pipeline = src.inject_bad_pipeline
    d.inject_bad_draw = src.inject_bad_draw
    d.inject_bad_readback = src.inject_bad_readback
    d.loader_path = src.loader_path.copy()
    return d
}

func quad_print(label : *char, img : &GpuRectBatch, diff : u32, chans : u32,
                over : u32, maxd : u32) {
    var sw : int = 0
    if(img.software) { sw = 1 }
    var clip : int = 0
    if(img.clip_applied) { clip = 1 }
    unsafe {
        printf("gpu quad %s status=%d device='%s' software=%d format=%d extent=%ux%u scale=%.2f clip=%d[%d,%d,%d,%d] rects=%u submitted=%u skipped=%u verts=%u idx=%u draws=%u spv=%u/%08x %u/%08x push=%u stride=%u init=%lluus draw=%lluus readback=%lluus total=%lluus diff=%u chans=%u over=%u max=%u msg='%s'\n",
               label, img.status as int, img.device_name.data(), sw,
               img.format as int, img.width as int, img.height as int,
               img.scale, clip, img.clip_x0 as int, img.clip_y0 as int,
               img.clip_x1 as int, img.clip_y1 as int,
               img.rect_count as int, img.rects_submitted as int,
               img.rects_skipped as int, img.vertex_count as int,
               img.index_count as int, img.draw_calls as int,
               img.vertex_shader_bytes as int, img.vertex_shader_hash,
               img.fragment_shader_bytes as int, img.fragment_shader_hash,
               img.pipeline_layout_push_bytes as int, img.vertex_stride as int,
               img.init_micros, img.draw_micros, img.readback_micros,
               img.total_micros, diff as int, chans as int, over as int,
               maxd as int, img.message.data())
        fflush(null)
    }
}

func quad_parity(name : *char, gpu : &GpuRectBatch,
                 cpu : &ui_internal::ColorBuffer, tolerance : u32,
                 exact : bool) : bool {
    var bytes = cpu.pixels.as_span()
    var diff = gpu.differing_bytes(bytes)
    var chans = gpu.differing_channels(bytes)
    var over = gpu.channels_over_tolerance(bytes, tolerance)
    var maxd = gpu.max_channel_delta(bytes)
    quad_print(name, gpu, diff, chans, over, maxd)
    if(diff != 0u32 && diff != 0xFFFFFFFFu32) {
        var gb = gpu.pixels.as_span()
        var cb = cpu.pixels.as_span()
        var n : size_t = 0u
        var lim = cb.size()
        if(gb.size() < lim) { lim = gb.size() }
        while(n < lim) {
            if(unsafe(gb.data()[n]) != unsafe(cb.data()[n])) { break }
            n = n + 1u
        }
        if(n < lim) {
            var px = (n / 4u) as u32
            var ch = (n % 4u) as u32
            var gx = px % cpu.width
            var gy = px / cpu.width
            var gc = gpu.rgba_at(gx, gy)
            var cc = ui_internal::raster_pixel(cpu, gx, gy)
            unsafe {
                printf("gpu quad %s first-diff byte=%u pixel=%u,%u ch=%u gpu=%u,%u,%u,%u cpu=%u,%u,%u,%u gpu00=%u,%u,%u,%u cpu00=%u,%u,%u,%u\n",
                       name, n as int, gx as int, gy as int, ch as int,
                       gc.r as int, gc.g as int, gc.b as int, gc.a as int,
                       cc.r as int, cc.g as int, cc.b as int, cc.a as int,
                       gpu.rgba_at(0u32, 0u32).r as int, gpu.rgba_at(0u32, 0u32).g as int,
                       gpu.rgba_at(0u32, 0u32).b as int, gpu.rgba_at(0u32, 0u32).a as int,
                       ui_internal::raster_pixel(cpu, 0u32, 0u32).r as int,
                       ui_internal::raster_pixel(cpu, 0u32, 0u32).g as int,
                       ui_internal::raster_pixel(cpu, 0u32, 0u32).b as int,
                       ui_internal::raster_pixel(cpu, 0u32, 0u32).a as int)
            }
        }
    }
    var ok = true
    ok = chk(name, gpu.ok()) && ok
    if(!gpu.ok()) { return false }
    ok = chk("quad-extent", gpu.width == cpu.width && gpu.height == cpu.height) && ok
    ok = chk("quad-bytes", gpu.bytes == cpu.width * cpu.height * 4u32 &&
                          gpu.pixels.size() == (gpu.bytes as usize)) && ok
    ok = chk("quad-shader-bytes", gpu.vertex_shader_bytes == QUAD_VERT_BYTES &&
                                  gpu.fragment_shader_bytes == QUAD_FRAG_BYTES) && ok
    ok = chk("quad-shader-hashes", gpu.vertex_shader_hash == QUAD_VERT_FNV &&
                                   gpu.fragment_shader_hash == QUAD_FRAG_FNV) && ok
    ok = chk("quad-layout", gpu.pipeline_layout_push_bytes == 16u32 &&
                            gpu.vertex_stride == 24u32) && ok
    ok = chk("quad-timing", gpu.total_micros >= gpu.init_micros) && ok
    if(exact) {
        ok = chk("quad-exact", diff == 0u32) && ok
    } else {
        ok = chk("quad-tolerance", tolerance <= 1u32 && over == 0u32 &&
                                   maxd <= tolerance) && ok
    }
    return ok
}

func quad_run_selection(label : *char, base : &GpuRectBatchDesc,
                        rects : &[GpuRect], cpu : &ui_internal::ColorBuffer,
                        selection : GpuPipelineSelection, tolerance : u32,
                        exact : bool) : bool {
    var desc = clone_quad_desc(base)
    desc.selection = selection
    var img = rect_batch_draw(&desc, rects)
    if(img.status == GpuRectStatus.NoDevice) {
        unsafe { printf("gpu quad %s BLOCKED no Vulkan device\n", label) }
        return true
    }
    return quad_parity(label, &img, cpu, tolerance, exact)
}

func quad_scene_opaque() : vector<GpuRect> {
    var v = vector<GpuRect>()
    v.push(GpuRect.make(Rect.new(0.0f, 0.0f, 16.0f, 16.0f), Color.rgba(220u8, 60u8, 70u8, 255u8)))
    v.push(GpuRect.make(Rect.new(16.0f, 0.0f, 16.0f, 16.0f), Color.rgba(40u8, 200u8, 120u8, 255u8)))
    v.push(GpuRect.make(Rect.new(32.0f, 0.0f, 16.0f, 16.0f), Color.rgba(40u8, 120u8, 220u8, 255u8)))
    v.push(GpuRect.make(Rect.new(48.0f, 0.0f, 16.0f, 16.0f), Color.rgba(240u8, 200u8, 60u8, 255u8)))
    v.push(GpuRect.make(Rect.new(0.0f, 16.0f, 32.0f, 16.0f), Color.rgba(220u8, 80u8, 220u8, 255u8)))
    v.push(GpuRect.make(Rect.new(32.0f, 16.0f, 16.0f, 16.0f), Color.rgba(40u8, 220u8, 220u8, 255u8)))
    v.push(GpuRect.make(Rect.new(48.0f, 16.0f, 16.0f, 16.0f), Color.rgba(240u8, 240u8, 240u8, 255u8)))
    return v
}

func quad_scene_alpha() : vector<GpuRect> {
    var v = vector<GpuRect>()
    // Opaque background + two overlapping alpha layers (alpha only). This
    // chain was selected so the CPU's integer div-255 and the GPU's float
    // blend agree within one UNORM step (the test asserts <=1 per channel).
    v.push(GpuRect.make(Rect.new(0.0f, 0.0f, 32.0f, 32.0f), Color.rgba(83u8, 193u8, 146u8, 255u8)))
    v.push(GpuRect.make(Rect.new(4.0f, 4.0f, 24.0f, 24.0f), Color.rgba(84u8, 84u8, 249u8, 32u8)))
    v.push(GpuRect.make(Rect.new(8.0f, 8.0f, 16.0f, 16.0f), Color.rgba(234u8, 43u8, 70u8, 96u8)))
    return v
}

func quad_scene_opacity() : vector<GpuRect> {
    var v = vector<GpuRect>()
    // Two non-overlapping per-rect opacity strips over an opaque background.
    v.push(GpuRect.make(Rect.new(0.0f, 0.0f, 32.0f, 32.0f), Color.rgba(76u8, 216u8, 93u8, 255u8)))
    v.push(GpuRect.make(Rect.new(2.0f, 2.0f, 12.0f, 12.0f), Color.rgba(70u8, 233u8, 126u8, 96u8), 0.25f))
    v.push(GpuRect.make(Rect.new(18.0f, 18.0f, 12.0f, 12.0f), Color.rgba(66u8, 61u8, 102u8, 160u8), 0.5f))
    return v
}

func quad_scene_clip() : vector<GpuRect> {
    var v = vector<GpuRect>()
    v.push(GpuRect.make(Rect.new(0.0f, 0.0f, 48.0f, 40.0f), Color.rgba(30u8, 40u8, 70u8, 255u8)))
    v.push(GpuRect.make(Rect.new(4.0f, 4.0f, 24.0f, 24.0f), Color.rgba(210u8, 70u8, 70u8, 255u8)))
    v.push(GpuRect.make(Rect.new(20.0f, 10.0f, 24.0f, 24.0f), Color.rgba(70u8, 200u8, 120u8, 255u8)))
    return v
}

func quad_scene_scale() : vector<GpuRect> {
    var v = vector<GpuRect>()
    v.push(GpuRect.make(Rect.new(0.0f, 0.0f, 40.0f, 30.0f), Color.rgba(28u8, 32u8, 44u8, 255u8)))
    v.push(GpuRect.make(Rect.new(4.0f, 4.0f, 16.0f, 10.0f), Color.rgba(220u8, 64u8, 72u8, 255u8)))
    v.push(GpuRect.make(Rect.new(22.0f, 6.0f, 12.0f, 18.0f), Color.rgba(64u8, 200u8, 120u8, 255u8)))
    v.push(GpuRect.make(Rect.new(6.0f, 18.0f, 26.0f, 8.0f), Color.rgba(64u8, 120u8, 220u8, 255u8)))
    return v
}

func quad_scene_large() : vector<GpuRect> {
    var v = vector<GpuRect>()
    v.reserve(4096u)
    var y = 0u32
    while(y < 64u32) {
        var x = 0u32
        while(x < 64u32) {
            var idx = y * 64u32 + x
            var r = ((idx * 7u32 + 13u32) & 255u32) as u8
            var g = ((idx * 13u32 + 29u32) & 255u32) as u8
            var b = ((idx * 29u32 + 71u32) & 255u32) as u8
            v.push(GpuRect.make(Rect.new(x as float * 2.0f, y as float * 2.0f,
                                         2.0f, 2.0f), Color.rgba(r, g, b, 255u8)))
            x = x + 1u32
        }
        y = y + 1u32
    }
    return v
}

// A small production-shaped DisplayList built by the real Painter. The GPU
// batch is derived from the emitted Rect commands, so the committed PNG is a
// display-list scene, not a hand-written GPU-only test pattern.
func quad_display_list_scene() : ui_internal::DisplayState {
    var ds = ui_internal::DisplayState.new(16u32)
    var theme = Theme.light()
    var p = unsafe(ui_internal::new_painter(&raw mut ds.list, &raw mut theme,
                                     Size.new(200.0f, 120.0f)))
    p.rect(Rect.new(0.0f, 0.0f, 200.0f, 120.0f), Color.rgba(30u8, 36u8, 48u8, 255u8))
    p.rect(Rect.new(12.0f, 12.0f, 176.0f, 40.0f), Color.rgba(60u8, 120u8, 220u8, 255u8))
    p.rect(Rect.new(12.0f, 60.0f, 80.0f, 48.0f), Color.rgba(220u8, 80u8, 90u8, 255u8))
    p.rect(Rect.new(100.0f, 60.0f, 88.0f, 22.0f), Color.rgba(80u8, 200u8, 140u8, 255u8))
    p.rect(Rect.new(100.0f, 88.0f, 88.0f, 20.0f), Color.rgba(240u8, 200u8, 60u8, 255u8))
    return ds
}

func quad_rects_from_display(ds : &ui_internal::DisplayState) : vector<GpuRect> {
    var out = vector<GpuRect>()
    var i : size_t = 0u
    unsafe {
        while(i < ds.list.commands.size()) {
            var c = ds.list.commands.get_ptr(i)[0]
            if(c.kind == ui_internal::DisplayCommandKind.Rect) {
                out.push(GpuRect.make(c.rect, c.color, c.opacity))
            }
            i = i + 1u
        }
    }
    return out
}

func save_quad_png(img : &GpuRectBatch, path_text : string_view) {
    if(!img.ok()) { return }
    var made = image::Image.new_rgba(img.width as int, img.height as int)
    if(made is Result.Err) { return }
    var Ok(im) = made else return
    var dst = im.pixels_mut()
    if(dst.size() < img.pixels.size()) { return }
    unsafe { memcpy(dst.data() as *mut void, img.pixels.data() as *mut void, img.pixels.size()) }
    var p = path::PathBuf.from(path_text)
    var _saved = im.save(&p.as_path())
}

func quad_display_scene() : bool {
    var ok = true
    var ds = quad_display_list_scene()
    var rects = quad_rects_from_display(&ds)
    if(rects.size() < 5u) {
        unsafe { printf("gpu quad display-scene FAIL extracted %u rects\n", rects.size() as int) }
        return false
    }
    var cpu = ui_internal::ColorBuffer.new(200u32, 120u32)
    var raster = unsafe(ui_internal::Rasterizer.new(&raw mut cpu))
    var _stats = raster.render(&ds.list)
    var build_dir = path::PathBuf.from("lang/tests/ui/build")
    var _mk = fs::create_dir_all(&build_dir.as_path())
    var cpu_png = path::PathBuf.from("lang/tests/ui/build/p3.11f-rect-scene-cpu.png")
    var saved = ui_internal::raster_save_png(&cpu, &cpu_png.as_path())
    ok = chk("quad-display-cpu-png", saved is Result.Ok) && ok
    var desc = GpuRectBatchDesc.make(200u32, 120u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 0u8)
    var hw = clone_quad_desc(&desc); hw.selection = GpuPipelineSelection.Hardware
    var hw_img = rect_batch_draw(&hw, rects.as_span())
    if(hw_img.status == GpuRectStatus.NoDevice) {
        unsafe { printf("gpu quad display-scene hardware BLOCKED no hardware device\n") }
    } else {
        ok = quad_parity("display-scene-hardware", &hw_img, &cpu, 0u32, true) && ok
        if(hw_img.ok()) {
            ok = chk("quad-display-distinct", hw_img.distinct_color_count() >= 5u32) && ok
            save_quad_png(&hw_img, "lang/tests/ui/build/p3.11f-rect-scene-gpu.png")
        }
    }
    var sw = clone_quad_desc(&desc); sw.selection = GpuPipelineSelection.Software
    var sw_img = rect_batch_draw(&sw, rects.as_span())
    if(sw_img.status == GpuRectStatus.NoDevice) {
        unsafe { printf("gpu quad display-scene software BLOCKED no software device\n") }
    } else {
        ok = quad_parity("display-scene-software", &sw_img, &cpu, 0u32, true) && ok
        if(sw_img.ok()) {
            ok = chk("quad-display-software-kind", sw_img.software) && ok
        }
    }
    return ok
}

func quad_typed_failures() : bool {
    var ok = true
    var one = vector<GpuRect>()
    one.push(GpuRect.make(Rect.new(0.0f, 0.0f, 8.0f, 8.0f), Color.rgba(255u8, 0u8, 0u8, 255u8)))
    var base = GpuRectBatchDesc.make(16u32, 16u32)

    var too_many = vector<GpuRect>()
    too_many.reserve((GPU_RECT_MAX_COUNT as usize) + 1u)
    var tmi = 0u32
    while(tmi <= GPU_RECT_MAX_COUNT) {
        too_many.push(GpuRect.make(Rect.new(0.0f, 0.0f, 1.0f, 1.0f),
                                   Color.rgba(255u8, 0u8, 0u8, 255u8)))
        tmi = tmi + 1u32
    }
    var tm = rect_batch_draw(&base, too_many.as_span())
    ok = chk("quad-count-too-large", tm.status == GpuRectStatus.CountTooLarge &&
                                     tm.pixels.size() == 0u) && ok

    var zero_w = GpuRectBatchDesc.make(0u32, 16u32)
    var zw = rect_batch_draw(&zero_w, one.as_span())
    ok = chk("quad-zero-width", zw.status == GpuRectStatus.InvalidArgument &&
                                zw.pixels.size() == 0u) && ok

    var huge = GpuRectBatchDesc.make(20000u32, 16u32)
    var hg = rect_batch_draw(&huge, one.as_span())
    ok = chk("quad-huge-target", hg.status == GpuRectStatus.InvalidArgument &&
                                 hg.pixels.size() == 0u) && ok

    var overflow = GpuRectBatchDesc.make(65536u32, 65536u32)
    var of = rect_batch_draw(&overflow, one.as_span())
    ok = chk("quad-overflow", of.status == GpuRectStatus.Overflow &&
                              of.pixels.size() == 0u) && ok

    var bad_loader = clone_quad_desc(&base)
    bad_loader.loader_path = string("/nonexistent/chemical-ui-test/libvulkan.so.1")
    var bl = rect_batch_draw(&bad_loader, one.as_span())
    ok = chk("quad-bad-loader", bl.status == GpuRectStatus.LoaderUnavailable &&
                                bl.pixels.size() == 0u) && ok

    var missing = clone_quad_desc(&base)
    missing.selection = GpuPipelineSelection.Index
    missing.device_index = 99u32
    var md = rect_batch_draw(&missing, one.as_span())
    ok = chk("quad-missing-device", md.status == GpuRectStatus.NoDevice &&
                                    md.pixels.size() == 0u) && ok

    var bad_vertex = clone_quad_desc(&base)
    bad_vertex.inject_bad_vertex_buffer = true
    var bv = rect_batch_draw(&bad_vertex, one.as_span())
    ok = chk("quad-bad-vertex-buffer", bv.status == GpuRectStatus.VertexBufferFailed &&
                                       bv.pixels.size() == 0u) && ok

    var bad_index = clone_quad_desc(&base)
    bad_index.inject_bad_index_buffer = true
    var bi = rect_batch_draw(&bad_index, one.as_span())
    ok = chk("quad-bad-index-buffer", bi.status == GpuRectStatus.IndexBufferFailed &&
                                      bi.pixels.size() == 0u) && ok

    var bad_shader = clone_quad_desc(&base)
    bad_shader.inject_bad_shader = true
    var bs = rect_batch_draw(&bad_shader, one.as_span())
    ok = chk("quad-bad-shader", (bs.status == GpuRectStatus.ShaderModuleFailed ||
                                 bs.status == GpuRectStatus.ShaderInvalid) &&
                                bs.pixels.size() == 0u) && ok

    var bad_pipeline = clone_quad_desc(&base)
    bad_pipeline.inject_bad_pipeline = true
    var bp = rect_batch_draw(&bad_pipeline, one.as_span())
    ok = chk("quad-bad-pipeline", bp.status == GpuRectStatus.PipelineFailed &&
                                  bp.pixels.size() == 0u) && ok

    var bad_draw = clone_quad_desc(&base)
    bad_draw.inject_bad_draw = true
    var bd = rect_batch_draw(&bad_draw, one.as_span())
    ok = chk("quad-bad-draw", bd.status == GpuRectStatus.DrawFailed &&
                              bd.pixels.size() == 0u) && ok

    var bad_readback = clone_quad_desc(&base)
    bad_readback.inject_bad_readback = true
    var br = rect_batch_draw(&bad_readback, one.as_span())
    ok = chk("quad-bad-readback", br.status == GpuRectStatus.ReadbackFailed &&
                                  br.pixels.size() == 0u) && ok
    return ok
}

public func quad_real() : bool {
    var ok = true
    ok = chk("quad-abi-layout", ui_gpu::vulkan_rect_layout_ok()) && ok

    // Opaque, non-overlapping rectangles: exact CPU/GPU parity on both devices.
    var opaque = quad_scene_opaque()
    var opaque_desc = GpuRectBatchDesc.make(64u32, 48u32)
    opaque_desc.clear = Color.rgba(10u8, 20u8, 30u8, 255u8)
    var opaque_cpu = quad_cpu_reference(opaque.as_span(), 64u32, 48u32, 1.0f,
                                        opaque_desc.clear, Rect.zero(), false)
    ok = quad_run_selection("opaque-hw", &opaque_desc, opaque.as_span(), &opaque_cpu,
                            GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = quad_run_selection("opaque-sw", &opaque_desc, opaque.as_span(), &opaque_cpu,
                            GpuPipelineSelection.Software, 0u32, true) && ok

    // Overlapping alpha + per-rect opacity: explicit <=1 per-channel tolerance.
    var alpha = quad_scene_alpha()
    var alpha_desc = GpuRectBatchDesc.make(32u32, 32u32)
    alpha_desc.clear = Color.rgba(0u8, 0u8, 0u8, 0u8)
    var alpha_cpu = quad_cpu_reference(alpha.as_span(), 32u32, 32u32, 1.0f,
                                       alpha_desc.clear, Rect.zero(), false)
    ok = quad_run_selection("alpha-hw", &alpha_desc, alpha.as_span(), &alpha_cpu,
                            GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = quad_run_selection("alpha-sw", &alpha_desc, alpha.as_span(), &alpha_cpu,
                            GpuPipelineSelection.Software, 1u32, false) && ok

    // Per-rect opacity (non-overlapping strips): <=1 per-channel tolerance.
    var opacity_scene = quad_scene_opacity()
    var opacity_desc = GpuRectBatchDesc.make(32u32, 32u32)
    opacity_desc.clear = Color.rgba(0u8, 0u8, 0u8, 0u8)
    var opacity_cpu = quad_cpu_reference(opacity_scene.as_span(), 32u32, 32u32, 1.0f,
                                         opacity_desc.clear, Rect.zero(), false)
    ok = quad_run_selection("opacity-hw", &opacity_desc, opacity_scene.as_span(),
                            &opacity_cpu, GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = quad_run_selection("opacity-sw", &opacity_desc, opacity_scene.as_span(),
                            &opacity_cpu, GpuPipelineSelection.Software, 1u32, false) && ok

    // One device-space clip rectangle (integer scissor bounds).
    var clip_scene = quad_scene_clip()
    var clip_rect = Rect.new(8.0f, 6.0f, 24.0f, 20.0f)
    var clip_desc = GpuRectBatchDesc.make(48u32, 40u32)
    clip_desc.clear = Color.rgba(5u8, 6u8, 7u8, 255u8)
    clip_desc.clip = clip_rect
    clip_desc.has_clip = true
    var clip_cpu = quad_cpu_reference(clip_scene.as_span(), 48u32, 40u32, 1.0f,
                                      clip_desc.clear, clip_rect, true)
    ok = quad_run_selection("clip-hw", &clip_desc, clip_scene.as_span(), &clip_cpu,
                            GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = quad_run_selection("clip-sw", &clip_desc, clip_scene.as_span(), &clip_cpu,
                            GpuPipelineSelection.Software, 0u32, true) && ok

    // An out-of-bounds clip produces the clear color with no draw.
    var empty_clip_desc = GpuRectBatchDesc.make(16u32, 16u32)
    empty_clip_desc.clear = Color.rgba(3u8, 4u8, 5u8, 255u8)
    empty_clip_desc.clip = Rect.new(20.0f, 20.0f, 8.0f, 8.0f)
    empty_clip_desc.has_clip = true
    var empty_rects = vector<GpuRect>()
    empty_rects.push(GpuRect.make(Rect.new(0.0f, 0.0f, 16.0f, 16.0f),
                                  Color.rgba(200u8, 0u8, 0u8, 255u8)))
    var empty_clip = rect_batch_draw(&empty_clip_desc, empty_rects.as_span())
    ok = chk("quad-empty-clip", empty_clip.ok() && empty_clip.draw_calls == 0u32 &&
                                empty_clip.all_pixels_equal(empty_clip_desc.clear)) && ok
    var empty_clip_sw_desc = clone_quad_desc(&empty_clip_desc)
    empty_clip_sw_desc.selection = GpuPipelineSelection.Software
    var empty_clip_sw = rect_batch_draw(&empty_clip_sw_desc, empty_rects.as_span())
    if(empty_clip_sw.status == GpuRectStatus.NoDevice) {
        unsafe { printf("gpu quad empty-clip-sw BLOCKED no software device\n") }
    } else {
        ok = chk("quad-empty-clip-sw", empty_clip_sw.ok() &&
                                       empty_clip_sw.draw_calls == 0u32 &&
                                       empty_clip_sw.all_pixels_equal(empty_clip_desc.clear)) && ok
    }

    // 1x and 2x device scale with arbitrary target extents.
    var scale_scene = quad_scene_scale()
    var s1_desc = GpuRectBatchDesc.make(40u32, 30u32)
    s1_desc.clear = Color.rgba(9u8, 10u8, 11u8, 255u8)
    s1_desc.scale = 1.0f
    var s1_cpu = quad_cpu_reference(scale_scene.as_span(), 40u32, 30u32, 1.0f,
                                    s1_desc.clear, Rect.zero(), false)
    ok = quad_run_selection("scale1-hw", &s1_desc, scale_scene.as_span(), &s1_cpu,
                            GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = quad_run_selection("scale1-sw", &s1_desc, scale_scene.as_span(), &s1_cpu,
                            GpuPipelineSelection.Software, 0u32, true) && ok
    var s2_desc = GpuRectBatchDesc.make(80u32, 60u32)
    s2_desc.clear = Color.rgba(9u8, 10u8, 11u8, 255u8)
    s2_desc.scale = 2.0f
    var s2_cpu = quad_cpu_reference(scale_scene.as_span(), 80u32, 60u32, 2.0f,
                                    s2_desc.clear, Rect.zero(), false)
    ok = quad_run_selection("scale2-hw", &s2_desc, scale_scene.as_span(), &s2_cpu,
                            GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = quad_run_selection("scale2-sw", &s2_desc, scale_scene.as_span(), &s2_cpu,
                            GpuPipelineSelection.Software, 0u32, true) && ok

    // 1x1 target.
    var one = vector<GpuRect>()
    one.push(GpuRect.make(Rect.new(0.0f, 0.0f, 1.0f, 1.0f), Color.rgba(123u8, 45u8, 67u8, 255u8)))
    var one_desc = GpuRectBatchDesc.make(1u32, 1u32)
    one_desc.clear = Color.rgba(9u8, 9u8, 9u8, 255u8)
    var one_cpu = quad_cpu_reference(one.as_span(), 1u32, 1u32, 1.0f,
                                     one_desc.clear, Rect.zero(), false)
    ok = quad_run_selection("one-hw", &one_desc, one.as_span(), &one_cpu,
                            GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = quad_run_selection("one-sw", &one_desc, one.as_span(), &one_cpu,
                            GpuPipelineSelection.Software, 0u32, true) && ok

    // Zero-rectangle batch (clear only) and zero-size rectangles (skipped).
    var none = vector<GpuRect>()
    var none_desc = GpuRectBatchDesc.make(16u32, 12u32)
    none_desc.clear = Color.rgba(17u8, 34u8, 51u8, 255u8)
    var none_img = rect_batch_draw(&none_desc, none.as_span())
    ok = chk("quad-zero-batch", none_img.ok() && none_img.rect_count == 0u32 &&
                                none_img.rects_submitted == 0u32 &&
                                none_img.rects_skipped == 0u32 &&
                                none_img.index_count == 0u32 &&
                                none_img.draw_calls == 0u32 &&
                                none_img.all_pixels_equal(none_desc.clear)) && ok
    var none_sw_desc = clone_quad_desc(&none_desc)
    none_sw_desc.selection = GpuPipelineSelection.Software
    var none_sw = rect_batch_draw(&none_sw_desc, none.as_span())
    if(none_sw.status == GpuRectStatus.NoDevice) {
        unsafe { printf("gpu quad zero-batch-sw BLOCKED no software device\n") }
    } else {
        ok = chk("quad-zero-batch-sw", none_sw.ok() && none_sw.rect_count == 0u32 &&
                                       none_sw.rects_submitted == 0u32 &&
                                       none_sw.rects_skipped == 0u32 &&
                                       none_sw.index_count == 0u32 &&
                                       none_sw.draw_calls == 0u32 &&
                                       none_sw.all_pixels_equal(none_desc.clear)) && ok
    }
    var mixed = vector<GpuRect>()
    mixed.push(GpuRect.make(Rect.new(2.0f, 2.0f, 0.0f, 8.0f), Color.rgba(255u8, 0u8, 0u8, 255u8)))
    mixed.push(GpuRect.make(Rect.new(2.0f, 2.0f, 8.0f, 0.0f), Color.rgba(0u8, 255u8, 0u8, 255u8)))
    mixed.push(GpuRect.make(Rect.new(4.0f, 4.0f, 8.0f, 8.0f), Color.rgba(0u8, 0u8, 255u8, 255u8)))
    var mixed_desc = GpuRectBatchDesc.make(16u32, 16u32)
    mixed_desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    var mixed_cpu = quad_cpu_reference(mixed.as_span(), 16u32, 16u32, 1.0f,
                                       mixed_desc.clear, Rect.zero(), false)
    var mixed_img = rect_batch_draw(&mixed_desc, mixed.as_span())
    ok = chk("quad-zero-size-skipped", mixed_img.ok() &&
                                        mixed_img.rects_submitted == 1u32 &&
                                        mixed_img.rects_skipped == 2u32 &&
                                        mixed_img.draw_calls == 1u32) && ok
    ok = quad_parity("zero-size-mixed", &mixed_img, &mixed_cpu, 0u32, true) && ok
    var mixed_sw_desc = clone_quad_desc(&mixed_desc)
    mixed_sw_desc.selection = GpuPipelineSelection.Software
    var mixed_sw = rect_batch_draw(&mixed_sw_desc, mixed.as_span())
    if(mixed_sw.status == GpuRectStatus.NoDevice) {
        unsafe { printf("gpu quad zero-size-mixed-sw BLOCKED no software device\n") }
    } else {
        ok = chk("quad-zero-size-skipped-sw", mixed_sw.ok() &&
                                               mixed_sw.rects_submitted == 1u32 &&
                                               mixed_sw.rects_skipped == 2u32 &&
                                               mixed_sw.draw_calls == 1u32) && ok
        ok = quad_parity("zero-size-mixed-sw", &mixed_sw, &mixed_cpu, 0u32, true) && ok
    }

    // Large-N opaque batch (4096 rectangles).
    var large = quad_scene_large()
    var large_desc = GpuRectBatchDesc.make(128u32, 128u32)
    large_desc.clear = Color.rgba(0u8, 0u8, 0u8, 0u8)
    var large_cpu = quad_cpu_reference(large.as_span(), 128u32, 128u32, 1.0f,
                                       large_desc.clear, Rect.zero(), false)
    var large_hw = clone_quad_desc(&large_desc); large_hw.selection = GpuPipelineSelection.Hardware
    var large_img = rect_batch_draw(&large_hw, large.as_span())
    if(large_img.status == GpuRectStatus.NoDevice) {
        unsafe { printf("gpu quad large BLOCKED no hardware device\n") }
    } else {
        ok = chk("quad-large-count", large_img.rect_count == 4096u32 &&
                                      large_img.rects_submitted == 4096u32 &&
                                      large_img.vertex_count == 16384u32 &&
                                      large_img.index_count == 24576u32 &&
                                      large_img.draw_calls == 1u32) && ok
        ok = quad_parity("large-hw", &large_img, &large_cpu, 0u32, true) && ok
    }
    var large_sw_desc = clone_quad_desc(&large_desc)
    large_sw_desc.selection = GpuPipelineSelection.Software
    var large_sw = rect_batch_draw(&large_sw_desc, large.as_span())
    if(large_sw.status == GpuRectStatus.NoDevice) {
        unsafe { printf("gpu quad large-sw BLOCKED no software device\n") }
    } else {
        ok = chk("quad-large-count-sw", large_sw.rect_count == 4096u32 &&
                                        large_sw.rects_submitted == 4096u32 &&
                                        large_sw.vertex_count == 16384u32 &&
                                        large_sw.index_count == 24576u32 &&
                                        large_sw.draw_calls == 1u32) && ok
        ok = quad_parity("large-sw", &large_sw, &large_cpu, 0u32, true) && ok
    }

    // Real Painter/DisplayList scene + committed PNG evidence.
    ok = quad_display_scene() && ok

    // Capability call through the same real path.
    var cap = rect_batch_capabilities(GpuPipelineSelection.Auto, false)
    if(cap.status == GpuRectStatus.NoDevice) {
        unsafe { printf("gpu quad capability BLOCKED no hardware device\n") }
    } else {
        ok = chk("quad-capability", cap.ok() && cap.width == 16u32 && cap.height == 16u32) && ok
        ok = chk("quad-capability-colors",
                 cap.pixel_matches(4u32, 8u32, Color.rgba(255u8, 0u8, 0u8, 255u8)) &&
                 cap.pixel_matches(12u32, 8u32, Color.rgba(0u8, 255u8, 0u8, 255u8))) && ok
        ok = chk("quad-available", rect_batch_available(GpuPipelineSelection.Auto, false)) && ok
    }

    ok = quad_typed_failures() && ok
    ok = chk("quad-not-renderer", !ui_gpu::probe().renderer_implemented) && ok
    return ok
}

// ── P3.11g real Vulkan glyph-atlas quad batch ──────────────────────────────

const GLYPH_VERT_FNV : u32 = 0x37ef99c1u32
const GLYPH_FRAG_FNV : u32 = 0xc07c58a9u32
const GLYPH_VERT_BYTES : u32 = 1336u32
const GLYPH_FRAG_BYTES : u32 = 960u32

func glyph_asset_font() : string_view {
    return string_view("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
}

func glyph_maxf(a : float, b : float) : float {
    if(a > b) { return a }
    return b
}
func glyph_minf(a : float, b : float) : float {
    if(a < b) { return a }
    return b
}

// One synthetic glyph case: a sub-rectangle of a caller-owned R8 page mapped
// to a quad at (x,y) with (ew,eh) size. Colors are straight RGBA.
@direct_init
struct GlyphCase {
    var ex : u32
    var ey : u32
    var ew : u32
    var eh : u32
    var x : float
    var y : float
    var color : Color
    var opacity : float
}

func glyph_case_make(ex : u32, ey : u32, ew : u32, eh : u32,
                     x : float, y : float, color : Color,
                     opacity : float = 1.0f) : GlyphCase {
    return GlyphCase {
        ex : ex, ey : ey, ew : ew, eh : eh, x : x, y : y,
        color : color, opacity : opacity
    }
}

// Deterministic synthetic R8 page: a solid block, a gradient block, a checker
// block and a diagonal block. No texel is generated by the GPU path itself; the
// same bytes are uploaded to Vulkan and given to the CPU alpha-mask blit.
func glyph_synth_page(w : u32, h : u32) : vector<u8> {
    var page = vector<u8>()
    page.resize((w as usize) * (h as usize))
    var dst = page.mutable_data()
    var y = 0u32
    while(y < h) {
        var x = 0u32
        while(x < w) {
            var v : u8 = 0u8
            if(x < w / 4u32) {
                v = 255u8
            } else if(x < w / 2u32) {
                v = (((x * 7u32 + y * 13u32) & 255u32)) as u8
            } else if(x < (w * 3u32) / 4u32) {
                if(((x / 2u32 + y / 2u32) & 1u32) == 0u32) { v = 220u8 }
                else { v = 40u8 }
            } else {
                v = (((x * 3u32 + y * 5u32 + 17u32) & 255u32)) as u8
            }
            unsafe { dst[(y as size_t) * (w as size_t) + (x as size_t)] = v }
            x = x + 1u32
        }
        y = y + 1u32
    }
    return page
}

func glyph_from_case(c : GlyphCase, page_w : u32, page_h : u32,
                     page : u32) : GpuGlyph {
    var pw = page_w as float
    var ph = page_h as float
    return GpuGlyph {
        x : c.x, y : c.y, width : c.ew as float, height : c.eh as float,
        color : c.color, opacity : c.opacity,
        u0 : (c.ex as float) / pw, v0 : (c.ey as float) / ph,
        u1 : ((c.ex + c.ew) as float) / pw, v1 : ((c.ey + c.eh) as float) / ph,
        page : page
    }
}

func glyph_scale_page_nearest(page : &[u8], pw : u32, ph : u32,
                              s : u32) : vector<u8> {
    var scale = s
    if(scale == 0u32) { scale = 1u32 }
    var ow = pw * scale
    var oh = ph * scale
    var out = vector<u8>()
    out.resize((ow as usize) * (oh as usize))
    var src = page.data()
    var dst = out.mutable_data()
    var y = 0u32
    while(y < oh) {
        var sy = y / scale
        var x = 0u32
        while(x < ow) {
            var sx = x / scale
            var v = unsafe(src[(sy as size_t) * (pw as size_t) + (sx as size_t)])
            unsafe { dst[(y as size_t) * (ow as size_t) + (x as size_t)] = v }
            x = x + 1u32
        }
        y = y + 1u32
    }
    return out
}

// CPU reference for synthetic cases: nearest page magnification (for 1x/2x),
// then the real alpha-mask blit used by glyph_atlas_blit_region. One optional
// integer device-space clip.
func glyph_cpu_from_cases(page : &[u8], pw : u32, ph : u32,
                          cases : &[GlyphCase], w : u32, h : u32,
                          clear : Color, scale : u32,
                          clip : Rect, has_clip : bool) : ui_internal::ColorBuffer {
    var s = scale
    if(s == 0u32) { s = 1u32 }
    var buf = ui_internal::ColorBuffer.new(w, h)
    unsafe(ui_internal::raster_fill(&raw mut buf, clear))
    var spw = pw * s
    var sph = ph * s
    var scaled = glyph_scale_page_nearest(page, pw, ph, s)
    var scaled_page = scaled.as_span()
    var i : size_t = 0u
    while(i < cases.size()) {
        var c = unsafe(cases.data()[i])
        var gx0 = c.x * (s as float)
        var gy0 = c.y * (s as float)
        var gx1 = gx0 + (c.ew as float) * (s as float)
        var gy1 = gy0 + (c.eh as float) * (s as float)
        var ix0 = gx0
        var iy0 = gy0
        var ix1 = gx1
        var iy1 = gy1
        if(has_clip) {
            ix0 = glyph_maxf(ix0, clip.x)
            iy0 = glyph_maxf(iy0, clip.y)
            ix1 = glyph_minf(ix1, clip.x2())
            iy1 = glyph_minf(iy1, clip.y2())
        }
        if(ix1 > ix0 && iy1 > iy0) {
            var sx0 = c.ex * s
            var sy0 = c.ey * s
            var sxoff = (ix0 - gx0) as u32
            var syoff = (iy0 - gy0) as u32
            var sw = (ix1 - ix0) as u32
            var sh = (iy1 - iy0) as u32
            unsafe(ui_internal::glyph_blit_page_region(scaled_page, spw, sph,
                sx0 + sxoff, sy0 + syoff, sw, sh,
                ix0 as i32, iy0 as i32, &raw mut buf, c.color, c.opacity))
        }
        i = i + 1u
    }
    return buf
}

func glyph_print(label : *char, img : &GpuGlyphBatch, diff : u32,
                 chans : u32, over : u32, maxd : u32) {
    var sw : int = 0
    if(img.software) { sw = 1 }
    var clip : int = 0
    if(img.clip_applied) { clip = 1 }
    var ink = 0u32
    var minx = 100000u32
    var miny = 100000u32
    var maxx = 0u32
    var maxy = 0u32
    if(img.ok()) {
        var yy = 0u32
        while(yy < img.height) {
            var xx = 0u32
            while(xx < img.width) {
                var c = img.rgba_at(xx, yy)
                if(c.a > 0u8 && (c.r > 0u8 || c.g > 0u8 || c.b > 0u8)) {
                    ink = ink + 1u32
                    if(xx < minx) { minx = xx }
                    if(yy < miny) { miny = yy }
                    if(xx > maxx) { maxx = xx }
                    if(yy > maxy) { maxy = yy }
                }
                xx = xx + 1u32
            }
            yy = yy + 1u32
        }
    }
    unsafe {
        printf("gpu glyph %s status=%d device='%s' software=%d format=%d extent=%ux%u scale=%.2f clip=%d[%d,%d,%d,%d] glyphs=%u submitted=%u skipped=%u verts=%u idx=%u draws=%u atlas=p%u %ux%u %uB sampler=%u desc=%u spv=%u/%08x %u/%08x push=%u stride=%u init=%lluus draw=%lluus readback=%lluus total=%lluus ink=%u bbox=%u,%u-%u,%u diff=%u chans=%u over=%u max=%u msg='%s'\n",
               label, img.status as int, img.device_name.data(), sw,
               img.format as int, img.width as int, img.height as int,
               img.scale, clip, img.clip_x0 as int, img.clip_y0 as int,
               img.clip_x1 as int, img.clip_y1 as int,
               img.glyph_count as int, img.glyphs_submitted as int,
               img.glyphs_skipped as int, img.vertex_count as int,
               img.index_count as int, img.draw_calls as int,
               img.atlas_page as int, img.atlas_width as int,
               img.atlas_height as int, img.atlas_bytes_uploaded as int,
               img.sampler_filter as int, img.descriptor_bindings as int,
               img.vertex_shader_bytes as int, img.vertex_shader_hash,
               img.fragment_shader_bytes as int, img.fragment_shader_hash,
               img.pipeline_layout_push_bytes as int, img.vertex_stride as int,
               img.init_micros, img.draw_micros, img.readback_micros,
               img.total_micros, ink as int, minx as int, miny as int,
               maxx as int, maxy as int, diff as int, chans as int, over as int,
               maxd as int, img.message.data())
        fflush(null)
    }
}

func glyph_parity(name : *char, gpu : &GpuGlyphBatch,
                  cpu : &ui_internal::ColorBuffer, tolerance : u32,
                  exact : bool) : bool {
    var bytes = cpu.pixels.as_span()
    var diff = gpu.differing_bytes(bytes)
    var chans = gpu.differing_channels(bytes)
    var over = gpu.channels_over_tolerance(bytes, tolerance)
    var maxd = gpu.max_channel_delta(bytes)
    glyph_print(name, gpu, diff, chans, over, maxd)
    if(diff != 0u32 && diff != 0xFFFFFFFFu32) {
        var gb = gpu.pixels.as_span()
        var cb = cpu.pixels.as_span()
        var n : size_t = 0u
        var lim = cb.size()
        if(gb.size() < lim) { lim = gb.size() }
        while(n < lim) {
            if(unsafe(gb.data()[n]) != unsafe(cb.data()[n])) { break }
            n = n + 1u
        }
        if(n < lim) {
            var px = (n / 4u) as u32
            var ch = (n % 4u) as u32
            var gx = px % cpu.width
            var gy = px / cpu.width
            var gc = gpu.rgba_at(gx, gy)
            var cc = ui_internal::raster_pixel(cpu, gx, gy)
            unsafe {
                printf("gpu glyph %s first-diff byte=%u pixel=%u,%u ch=%u gpu=%u,%u,%u,%u cpu=%u,%u,%u,%u\n",
                       name, n as int, gx as int, gy as int, ch as int,
                       gc.r as int, gc.g as int, gc.b as int, gc.a as int,
                       cc.r as int, cc.g as int, cc.b as int, cc.a as int)
            }
        }
    }
    var ok = true
    ok = chk(name, gpu.ok()) && ok
    if(!gpu.ok()) { return false }
    ok = chk("glyph-extent", gpu.width == cpu.width && gpu.height == cpu.height) && ok
    ok = chk("glyph-bytes", gpu.bytes == cpu.width * cpu.height * 4u32 &&
                            gpu.pixels.size() == (gpu.bytes as usize)) && ok
    ok = chk("glyph-shader-bytes", gpu.vertex_shader_bytes == GLYPH_VERT_BYTES &&
                                   gpu.fragment_shader_bytes == GLYPH_FRAG_BYTES) && ok
    ok = chk("glyph-shader-hashes", gpu.vertex_shader_hash == GLYPH_VERT_FNV &&
                                    gpu.fragment_shader_hash == GLYPH_FRAG_FNV) && ok
    ok = chk("glyph-layout", gpu.pipeline_layout_push_bytes == 16u32 &&
                             gpu.vertex_stride == 36u32 &&
                             gpu.sampler_filter == 0u32 &&
                             gpu.descriptor_bindings == 1u32) && ok
    ok = chk("glyph-timing", gpu.total_micros >= gpu.init_micros) && ok
    if(exact) {
        ok = chk("glyph-exact", diff == 0u32) && ok
    } else {
        ok = chk("glyph-tolerance", tolerance <= 1u32 && over == 0u32 &&
                                    maxd <= tolerance) && ok
    }
    return ok
}

func glyph_run_selection(label : *char, base : &GpuGlyphBatchDesc,
                         page : &[u8], glyphs : &[GpuGlyph],
                         cpu : &ui_internal::ColorBuffer,
                         selection : GpuPipelineSelection,
                         tolerance : u32, exact : bool) : bool {
    var desc = clone_glyph_desc(base)
    desc.selection = selection
    var img = glyph_batch_draw(&desc, page, glyphs)
    if(img.status == GpuGlyphStatus.NoDevice) {
        unsafe { printf("gpu glyph %s BLOCKED no Vulkan device\n", label) }
        return true
    }
    return glyph_parity(label, &img, cpu, tolerance, exact)
}

func clone_glyph_desc(src : &GpuGlyphBatchDesc) : GpuGlyphBatchDesc {
    var d = GpuGlyphBatchDesc.make(src.width, src.height)
    d.scale = src.scale
    d.clear = src.clear
    d.clip = src.clip
    d.has_clip = src.has_clip
    d.selection = src.selection
    d.device_index = src.device_index
    d.allow_software = src.allow_software
    d.format = src.format
    d.atlas_page = src.atlas_page
    d.atlas_width = src.atlas_width
    d.atlas_height = src.atlas_height
    d.inject_bad_vertex_buffer = src.inject_bad_vertex_buffer
    d.inject_bad_index_buffer = src.inject_bad_index_buffer
    d.inject_bad_shader = src.inject_bad_shader
    d.inject_bad_pipeline = src.inject_bad_pipeline
    d.inject_bad_draw = src.inject_bad_draw
    d.inject_bad_readback = src.inject_bad_readback
    d.inject_bad_sampler = src.inject_bad_sampler
    d.inject_bad_descriptor = src.inject_bad_descriptor
    d.loader_path = src.loader_path.copy()
    return d
}

func glyph_build_glyphs(cases : &[GlyphCase], pw : u32, ph : u32,
                        page : u32) : vector<GpuGlyph> {
    var out = vector<GpuGlyph>()
    out.reserve(cases.size())
    var i : size_t = 0u
    while(i < cases.size()) {
        out.push(glyph_from_case(unsafe(cases.data()[i]), pw, ph, page))
        i = i + 1u
    }
    return out
}

func glyph_scene_pattern() : vector<GlyphCase> {
    var v = vector<GlyphCase>()
    v.push(glyph_case_make(0u32, 0u32, 16u32, 16u32, 0.0f, 0.0f,
                           Color.rgba(255u8, 255u8, 255u8, 255u8)))
    v.push(glyph_case_make(16u32, 0u32, 16u32, 16u32, 16.0f, 0.0f,
                           Color.rgba(220u8, 90u8, 60u8, 255u8)))
    v.push(glyph_case_make(32u32, 0u32, 16u32, 16u32, 32.0f, 0.0f,
                           Color.rgba(40u8, 180u8, 230u8, 255u8)))
    v.push(glyph_case_make(48u32, 0u32, 16u32, 16u32, 48.0f, 0.0f,
                           Color.rgba(240u8, 210u8, 70u8, 255u8)))
    return v
}

func glyph_scene_alpha() : vector<GlyphCase> {
    var v = vector<GlyphCase>()
    v.push(glyph_case_make(0u32, 0u32, 16u32, 16u32, 0.0f, 0.0f,
                           Color.rgba(240u8, 70u8, 80u8, 255u8)))
    v.push(glyph_case_make(0u32, 0u32, 16u32, 16u32, 8.0f, 8.0f,
                           Color.rgba(70u8, 200u8, 120u8, 160u8), 0.5f))
    v.push(glyph_case_make(0u32, 0u32, 8u32, 8u32, 20.0f, 20.0f,
                           Color.rgba(80u8, 120u8, 240u8, 255u8), 0.25f))
    return v
}

func glyph_scene_large() : vector<GlyphCase> {
    var v = vector<GlyphCase>()
    v.reserve(4096u)
    var y = 0u32
    while(y < 64u32) {
        var x = 0u32
        while(x < 64u32) {
            var idx = y * 64u32 + x
            var r = ((idx * 7u32 + 13u32) & 255u32) as u8
            var g = ((idx * 13u32 + 29u32) & 255u32) as u8
            var b = ((idx * 29u32 + 71u32) & 255u32) as u8
            v.push(glyph_case_make(0u32, 0u32, 4u32, 4u32,
                                   x as float * 4.0f, y as float * 4.0f,
                                   Color.rgba(r, g, b, 255u8)))
            x = x + 1u32
        }
        y = y + 1u32
    }
    return v
}

// Real production-shaped DisplayList: the same ViewBuilder/layout/display
// pipeline as text_pipeline_tests, with a transparent root so the only drawing
// commands are the shaped Text runs.
func glyph_production_state() : ui_internal::DisplayState {
    var set = ui_internal::text_font_set_new()
    var _f = unsafe(ui_internal::text_font_set_add_path(&raw mut set, glyph_asset_font()))
    var ctx = unsafe(ui_internal::text_context_from_set(&raw mut set))
    var b = ui_internal::new_view_builder(64u32, 280.0f, 100.0f)
    var root = ui_internal::view_root(&b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()))
    var h = b.text(key("gpu-glyph-h"), "Vulkan glyphs", Style.new().text(TextRole.H1).foreground(ColorToken.OnSurface))
    b.child(root, h)
    var t = b.text(key("gpu-glyph-t"), "Alpha 0123", Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface))
    b.child(root, t)
    var lc = ui_internal::new_layout_context(ctx, 280.0f, 100.0f)
    var ls = ui_internal::new_layout_state(64u32)
    var _l = ui_internal::layout_run(&mut ls, &b, &lc, &Theme.light())
    var ds = ui_internal::DisplayState.new(64u32)
    var _n = ui_internal::display_build(&mut ds, &b, &ls, &Theme.light(), &lc.text, Size.new(280.0f, 100.0f))
    return ds
}

func glyph_collect_display(ds : &ui_internal::DisplayState) : vector<GpuGlyph> {
    var out = vector<GpuGlyph>()
    var ci : size_t = 0u
    unsafe {
        while(ci < ds.list.commands.size()) {
            var c = ds.list.commands.get_ptr(ci)[0]
            if(c.kind == ui_internal::DisplayCommandKind.Text) {
                var start = c.glyph_start
                var end = c.glyph_start + c.glyph_count
                if(end > ds.list.glyphs.size() as u32) { end = ds.list.glyphs.size() as u32 }
                var gi = start
                while(gi < end) {
                    var q = ds.list.glyphs.get_ptr(gi as size_t)[0]
                    out.push(GpuGlyph.from_quad_cpu_origin(&q))
                    gi = gi + 1u32
                }
            }
            ci = ci + 1u
        }
    }
    return out
}

func save_glyph_png(img : &GpuGlyphBatch, path_text : string_view) {
    if(!img.ok()) { return }
    var made = image::Image.new_rgba(img.width as int, img.height as int)
    if(made is Result.Err) { return }
    var Ok(im) = made else return
    var dst = im.pixels_mut()
    if(dst.size() < img.pixels.size()) { return }
    unsafe { memcpy(dst.data() as *mut void, img.pixels.data() as *mut void, img.pixels.size()) }
    var p = path::PathBuf.from(path_text)
    var _saved = im.save(&p.as_path())
}

func glyph_production_scene() : bool {
    var ok = true
    var ds = glyph_production_state()
    var glyphs = glyph_collect_display(&ds)
    if(glyphs.size() < 8u || ds.list.glyphs.size() < 8u) {
        unsafe { printf("gpu glyph production-scene FAIL glyphs=%u total=%u\n",
                        glyphs.size() as int, ds.list.glyphs.size() as int) }
        return false
    }
    // Every quads must name the one page we upload.
    var page_index = 0u32
    var saw_other = false
    var gi : size_t = 0u
    while(gi < ds.list.glyphs.size()) {
        var q = unsafe(ds.list.glyphs.get_ptr(gi)[0])
        if(q.entry.page != page_index) { saw_other = true }
        gi = gi + 1u
    }
    if(saw_other) {
        unsafe { printf("gpu glyph production-scene BLOCKED multi-page atlas\n") }
        return true
    }
    var page_size = ds.atlas.page_pixel_size()
    var pv = ds.atlas.page_view(page_index)
    if(pv is Option.None) {
        unsafe { printf("gpu glyph production-scene BLOCKED missing atlas page\n") }
        return true
    }
    var Some(page) = pv else return false

    var cpu = ui_internal::ColorBuffer.new(280u32, 100u32)
    var raster = unsafe(ui_internal::Rasterizer.new_with_atlas(&raw mut cpu, &raw mut ds.atlas))
    var stats = raster.render(&ds.list)
    if(stats.drawn == 0u32) {
        unsafe { printf("gpu glyph production-scene FAIL cpu drew=0\n") }
        return false
    }
    var build_dir = path::PathBuf.from("lang/tests/ui/build")
    var _mk = fs::create_dir_all(&build_dir.as_path())
    var cpu_png = path::PathBuf.from("lang/tests/ui/build/p3.11g-text-scene-cpu.png")
    var saved = ui_internal::raster_save_png(&cpu, &cpu_png.as_path())
    ok = chk("glyph-production-cpu-png", saved is Result.Ok) && ok

    var desc = GpuGlyphBatchDesc.make(280u32, 100u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 0u8)
    desc.atlas_page = page_index
    desc.atlas_width = page_size
    desc.atlas_height = page_size
    var hw = clone_glyph_desc(&desc)
    hw.selection = GpuPipelineSelection.Hardware
    var hw_img = glyph_batch_draw(&hw, page, glyphs.as_span())
    if(hw_img.status == GpuGlyphStatus.NoDevice) {
        unsafe { printf("gpu glyph production-scene hardware BLOCKED no hardware device\n") }
    } else {
        ok = glyph_parity("production-hw", &hw_img, &cpu, 1u32, false) && ok
        if(hw_img.ok()) {
            ok = chk("glyph-production-distinct", hw_img.distinct_color_count() >= 4u32) && ok
            save_glyph_png(&hw_img, "lang/tests/ui/build/p3.11g-text-scene-gpu.png")
        }
    }
    var sw = clone_glyph_desc(&desc)
    sw.selection = GpuPipelineSelection.Software
    var sw_img = glyph_batch_draw(&sw, page, glyphs.as_span())
    if(sw_img.status == GpuGlyphStatus.NoDevice) {
        unsafe { printf("gpu glyph production-scene software BLOCKED no software device\n") }
    } else {
        ok = glyph_parity("production-sw", &sw_img, &cpu, 1u32, false) && ok
        if(sw_img.ok()) { ok = chk("glyph-production-software-kind", sw_img.software) && ok }
    }
    return ok
}

func glyph_typed_failures() : bool {
    var ok = true
    var page = glyph_synth_page(32u32, 32u32)
    var cases = vector<GlyphCase>()
    cases.push(glyph_case_make(0u32, 0u32, 8u32, 8u32, 0.0f, 0.0f,
                               Color.rgba(255u8, 0u8, 0u8, 255u8)))
    var glyphs = glyph_build_glyphs(cases.as_span(), 32u32, 32u32, 0u32)
    var base = GpuGlyphBatchDesc.make(16u32, 16u32)
    base.atlas_page = 0u32
    base.atlas_width = 32u32
    base.atlas_height = 32u32

    var too_many = vector<GpuGlyph>()
    too_many.reserve((GPU_GLYPH_MAX_COUNT as usize) + 1u)
    var one_glyph = GpuGlyph.make(0.0f, 0.0f, 8.0f, 8.0f,
                                  Color.rgba(255u8, 0u8, 0u8, 255u8),
                                  0.0f, 0.0f, 0.125f, 0.125f)
    var tmi = 0u32
    while(tmi <= GPU_GLYPH_MAX_COUNT) {
        too_many.push(one_glyph)
        tmi = tmi + 1u32
    }
    var tm = glyph_batch_draw(&base, page.as_span(), too_many.as_span())
    ok = chk("glyph-count-too-large", tm.status == GpuGlyphStatus.CountTooLarge &&
                                      tm.pixels.size() == 0u) && ok

    var zero_w = GpuGlyphBatchDesc.make(0u32, 16u32)
    var zw = glyph_batch_draw(&zero_w, page.as_span(), glyphs.as_span())
    ok = chk("glyph-zero-width", zw.status == GpuGlyphStatus.InvalidArgument &&
                                 zw.pixels.size() == 0u) && ok

    var huge = GpuGlyphBatchDesc.make(20000u32, 16u32)
    var hg = glyph_batch_draw(&huge, page.as_span(), glyphs.as_span())
    ok = chk("glyph-huge-target", hg.status == GpuGlyphStatus.InvalidArgument &&
                                  hg.pixels.size() == 0u) && ok

    var overflow = GpuGlyphBatchDesc.make(65536u32, 65536u32)
    var of = glyph_batch_draw(&overflow, page.as_span(), glyphs.as_span())
    ok = chk("glyph-overflow", of.status == GpuGlyphStatus.Overflow &&
                               of.pixels.size() == 0u) && ok

    var bad_loader = clone_glyph_desc(&base)
    bad_loader.loader_path = string("/nonexistent/chemical-ui-test/libvulkan.so.1")
    var bl = glyph_batch_draw(&bad_loader, page.as_span(), glyphs.as_span())
    ok = chk("glyph-bad-loader", bl.status == GpuGlyphStatus.LoaderUnavailable &&
                                 bl.pixels.size() == 0u) && ok

    var missing = clone_glyph_desc(&base)
    missing.selection = GpuPipelineSelection.Index
    missing.device_index = 99u32
    var md = glyph_batch_draw(&missing, page.as_span(), glyphs.as_span())
    ok = chk("glyph-missing-device", md.status == GpuGlyphStatus.NoDevice &&
                                     md.pixels.size() == 0u) && ok

    var bad_vertex = clone_glyph_desc(&base)
    bad_vertex.inject_bad_vertex_buffer = true
    var bv = glyph_batch_draw(&bad_vertex, page.as_span(), glyphs.as_span())
    ok = chk("glyph-bad-vertex-buffer", bv.status == GpuGlyphStatus.VertexBufferFailed &&
                                        bv.pixels.size() == 0u) && ok

    var bad_index = clone_glyph_desc(&base)
    bad_index.inject_bad_index_buffer = true
    var bi = glyph_batch_draw(&bad_index, page.as_span(), glyphs.as_span())
    ok = chk("glyph-bad-index-buffer", bi.status == GpuGlyphStatus.IndexBufferFailed &&
                                       bi.pixels.size() == 0u) && ok

    var bad_shader = clone_glyph_desc(&base)
    bad_shader.inject_bad_shader = true
    var bs = glyph_batch_draw(&bad_shader, page.as_span(), glyphs.as_span())
    ok = chk("glyph-bad-shader", (bs.status == GpuGlyphStatus.ShaderModuleFailed ||
                                  bs.status == GpuGlyphStatus.ShaderInvalid) &&
                                 bs.pixels.size() == 0u) && ok

    var bad_sampler = clone_glyph_desc(&base)
    bad_sampler.inject_bad_sampler = true
    var bsa = glyph_batch_draw(&bad_sampler, page.as_span(), glyphs.as_span())
    ok = chk("glyph-bad-sampler", bsa.status == GpuGlyphStatus.SamplerFailed &&
                                  bsa.pixels.size() == 0u) && ok

    var bad_desc = clone_glyph_desc(&base)
    bad_desc.inject_bad_descriptor = true
    var bde = glyph_batch_draw(&bad_desc, page.as_span(), glyphs.as_span())
    ok = chk("glyph-bad-descriptor", bde.status == GpuGlyphStatus.DescriptorFailed &&
                                     bde.pixels.size() == 0u) && ok

    var bad_pipeline = clone_glyph_desc(&base)
    bad_pipeline.inject_bad_pipeline = true
    var bp = glyph_batch_draw(&bad_pipeline, page.as_span(), glyphs.as_span())
    ok = chk("glyph-bad-pipeline", bp.status == GpuGlyphStatus.PipelineFailed &&
                                   bp.pixels.size() == 0u) && ok

    var bad_draw = clone_glyph_desc(&base)
    bad_draw.inject_bad_draw = true
    var bd = glyph_batch_draw(&bad_draw, page.as_span(), glyphs.as_span())
    ok = chk("glyph-bad-draw", bd.status == GpuGlyphStatus.DrawFailed &&
                               bd.pixels.size() == 0u) && ok

    var bad_readback = clone_glyph_desc(&base)
    bad_readback.inject_bad_readback = true
    var br = glyph_batch_draw(&bad_readback, page.as_span(), glyphs.as_span())
    ok = chk("glyph-bad-readback", br.status == GpuGlyphStatus.ReadbackFailed &&
                                   br.pixels.size() == 0u) && ok

    // Page/atlas typed rejection.
    var mixed_cases = vector<GlyphCase>()
    mixed_cases.push(glyph_case_make(0u32, 0u32, 8u32, 8u32, 0.0f, 0.0f,
                                     Color.rgba(255u8, 0u8, 0u8, 255u8)))
    mixed_cases.push(glyph_case_make(8u32, 8u32, 8u32, 8u32, 8.0f, 8.0f,
                                     Color.rgba(0u8, 255u8, 0u8, 255u8)))
    var mixed = glyph_build_glyphs(mixed_cases.as_span(), 32u32, 32u32, 0u32)
    unsafe { mixed.get_ptr(1u)[0].page = 1u32 }
    var mm = glyph_batch_draw(&base, page.as_span(), mixed.as_span())
    ok = chk("glyph-page-mismatch", mm.status == GpuGlyphStatus.PageMismatch &&
                                    mm.pixels.size() == 0u) && ok

    var short_page = vector<u8>()
    short_page.resize(16u)
    var wrong_bytes = glyph_batch_draw(&base, short_page.as_span(), glyphs.as_span())
    ok = chk("glyph-atlas-size", wrong_bytes.status == GpuGlyphStatus.AtlasInvalid &&
                                 wrong_bytes.pixels.size() == 0u) && ok

    var no_page = vector<u8>()
    var np = glyph_batch_draw(&base, no_page.as_span(), glyphs.as_span())
    ok = chk("glyph-atlas-missing", np.status == GpuGlyphStatus.AtlasInvalid &&
                                    np.pixels.size() == 0u) && ok

    // Zero-size / fully transparent glyphs are skipped, not page-checked.
    var skip_cases = vector<GlyphCase>()
    skip_cases.push(glyph_case_make(0u32, 0u32, 0u32, 8u32, 2.0f, 2.0f,
                                    Color.rgba(255u8, 0u8, 0u8, 255u8)))
    skip_cases.push(glyph_case_make(0u32, 0u32, 8u32, 0u32, 2.0f, 2.0f,
                                    Color.rgba(0u8, 255u8, 0u8, 255u8)))
    skip_cases.push(glyph_case_make(0u32, 0u32, 8u32, 8u32, 4.0f, 4.0f,
                                    Color.rgba(0u8, 0u8, 255u8, 255u8)))
    var skip_glyphs = glyph_build_glyphs(skip_cases.as_span(), 32u32, 32u32, 0u32)
    unsafe { skip_glyphs.get_ptr(0u)[0].page = 7u32 }
    unsafe { skip_glyphs.get_ptr(1u)[0].page = 7u32 }
    var skip_cpu = glyph_cpu_from_cases(page.as_span(), 32u32, 32u32,
                                        skip_cases.as_span(), 16u32, 16u32,
                                        base.clear, 1u32, Rect.zero(), false)
    var skip_img = glyph_batch_draw(&base, page.as_span(), skip_glyphs.as_span())
    ok = chk("glyph-zero-size-skipped", skip_img.ok() &&
                                        skip_img.glyphs_submitted == 1u32 &&
                                        skip_img.glyphs_skipped == 2u32 &&
                                        skip_img.draw_calls == 1u32) && ok
    ok = glyph_parity("zero-size-mixed", &skip_img, &skip_cpu, 0u32, true) && ok
    return ok
}

public func glyph_real() : bool {
    var ok = true
    ok = chk("glyph-abi-layout", ui_gpu::vulkan_glyph_layout_ok()) && ok
    var page = glyph_synth_page(64u32, 64u32)
    var page_bytes = page.as_span()

    // 1x synthetic atlas: solid/gradient/checker/noise regions.
    var cases1 = glyph_scene_pattern()
    var glyphs1 = glyph_build_glyphs(cases1.as_span(), 64u32, 64u32, 0u32)
    var desc1 = GpuGlyphBatchDesc.make(64u32, 16u32)
    desc1.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    desc1.atlas_page = 0u32
    desc1.atlas_width = 64u32
    desc1.atlas_height = 64u32
    var cpu1 = glyph_cpu_from_cases(page_bytes, 64u32, 64u32, cases1.as_span(),
                                    64u32, 16u32, desc1.clear, 1u32, Rect.zero(), false)
    ok = glyph_run_selection("pattern-1x-hw", &desc1, page_bytes,
                             glyphs1.as_span(), &cpu1,
                             GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = glyph_run_selection("pattern-1x-sw", &desc1, page_bytes,
                             glyphs1.as_span(), &cpu1,
                             GpuPipelineSelection.Software, 1u32, false) && ok

    // 2x nearest magnification of the same page and quads.
    var desc2 = GpuGlyphBatchDesc.make(128u32, 32u32)
    desc2.scale = 2.0f
    desc2.clear = desc1.clear
    desc2.atlas_page = 0u32
    desc2.atlas_width = 64u32
    desc2.atlas_height = 64u32
    var cpu2 = glyph_cpu_from_cases(page_bytes, 64u32, 64u32, cases1.as_span(),
                                    128u32, 32u32, desc2.clear, 2u32, Rect.zero(), false)
    ok = glyph_run_selection("pattern-2x-hw", &desc2, page_bytes,
                             glyphs1.as_span(), &cpu2,
                             GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = glyph_run_selection("pattern-2x-sw", &desc2, page_bytes,
                             glyphs1.as_span(), &cpu2,
                             GpuPipelineSelection.Software, 1u32, false) && ok

    // Overlapping alpha + per-glyph opacity over an opaque clear.
    var casesa = glyph_scene_alpha()
    var glyphsa = glyph_build_glyphs(casesa.as_span(), 64u32, 64u32, 0u32)
    var desc_alpha = GpuGlyphBatchDesc.make(32u32, 32u32)
    desc_alpha.clear = Color.rgba(18u8, 24u8, 32u8, 255u8)
    desc_alpha.atlas_page = 0u32
    desc_alpha.atlas_width = 64u32
    desc_alpha.atlas_height = 64u32
    var cpua = glyph_cpu_from_cases(page_bytes, 64u32, 64u32, casesa.as_span(),
                                    32u32, 32u32, desc_alpha.clear, 1u32, Rect.zero(), false)
    ok = glyph_run_selection("alpha-hw", &desc_alpha, page_bytes,
                             glyphsa.as_span(), &cpua,
                             GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = glyph_run_selection("alpha-sw", &desc_alpha, page_bytes,
                             glyphsa.as_span(), &cpua,
                             GpuPipelineSelection.Software, 1u32, false) && ok

    // One device-space clip.
    var clip = Rect.new(6.0f, 3.0f, 20.0f, 10.0f)
    var descc = clone_glyph_desc(&desc1)
    descc.clip = clip
    descc.has_clip = true
    var cpuc = glyph_cpu_from_cases(page_bytes, 64u32, 64u32, cases1.as_span(),
                                    64u32, 16u32, desc1.clear, 1u32, clip, true)
    ok = glyph_run_selection("clip-hw", &descc, page_bytes,
                             glyphs1.as_span(), &cpuc,
                             GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = glyph_run_selection("clip-sw", &descc, page_bytes,
                             glyphs1.as_span(), &cpuc,
                             GpuPipelineSelection.Software, 1u32, false) && ok

    // Empty batch: clear only.
    var none = vector<GpuGlyph>()
    var none_desc = GpuGlyphBatchDesc.make(16u32, 12u32)
    none_desc.clear = Color.rgba(17u8, 34u8, 51u8, 255u8)
    var none_img = glyph_batch_draw(&none_desc, page_bytes, none.as_span())
    ok = chk("glyph-zero-batch", none_img.ok() &&
                                 none_img.glyph_count == 0u32 &&
                                 none_img.glyphs_submitted == 0u32 &&
                                 none_img.glyphs_skipped == 0u32 &&
                                 none_img.index_count == 0u32 &&
                                 none_img.draw_calls == 0u32 &&
                                 none_img.all_pixels_equal(none_desc.clear)) && ok

    // An out-of-bounds clip leaves only the clear color.
    var empty_clip_desc = clone_glyph_desc(&desc1)
    empty_clip_desc.clip = Rect.new(70.0f, 20.0f, 8.0f, 8.0f)
    empty_clip_desc.has_clip = true
    var empty_clip = glyph_batch_draw(&empty_clip_desc, page_bytes, glyphs1.as_span())
    ok = chk("glyph-empty-clip", empty_clip.ok() &&
                                 empty_clip.draw_calls == 0u32 &&
                                 empty_clip.all_pixels_equal(desc1.clear)) && ok

    // Large-N batch: 4096 glyphs cover a 256x256 target exactly.
    var casesl = glyph_scene_large()
    var glyphsl = glyph_build_glyphs(casesl.as_span(), 64u32, 64u32, 0u32)
    var descl = GpuGlyphBatchDesc.make(256u32, 256u32)
    descl.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    descl.atlas_page = 0u32
    descl.atlas_width = 64u32
    descl.atlas_height = 64u32
    var cpul = glyph_cpu_from_cases(page_bytes, 64u32, 64u32, casesl.as_span(),
                                    256u32, 256u32, descl.clear, 1u32, Rect.zero(), false)
    var large_hw = clone_glyph_desc(&descl)
    large_hw.selection = GpuPipelineSelection.Hardware
    var large_img = glyph_batch_draw(&large_hw, page_bytes, glyphsl.as_span())
    if(large_img.status == GpuGlyphStatus.NoDevice) {
        unsafe { printf("gpu glyph large BLOCKED no hardware device\n") }
    } else {
        ok = chk("glyph-large-count", large_img.glyph_count == 4096u32 &&
                                      large_img.glyphs_submitted == 4096u32 &&
                                      large_img.vertex_count == 16384u32 &&
                                      large_img.index_count == 24576u32 &&
                                      large_img.draw_calls == 1u32) && ok
        ok = glyph_parity("large-hw", &large_img, &cpul, 0u32, true) && ok
    }
    var large_sw = clone_glyph_desc(&descl)
    large_sw.selection = GpuPipelineSelection.Software
    var large_sw_img = glyph_batch_draw(&large_sw, page_bytes, glyphsl.as_span())
    if(large_sw_img.status == GpuGlyphStatus.NoDevice) {
        unsafe { printf("gpu glyph large-sw BLOCKED no software device\n") }
    } else {
        ok = glyph_parity("large-sw", &large_sw_img, &cpul, 0u32, true) && ok
    }

    // Real font atlas: non-trivial coverage from real glyph rasterization.
    var font_path = path::PathBuf.from(glyph_asset_font())
    var font_result = font::Font.from_path(&font_path.as_path())
    if(font_result is Result.Ok) {
        var Ok(font_value) = font_result else return false
        var atlas = ui_internal::GlyphAtlas.new(1u32, 1024u32)
        var entries = vector<ui_internal::GlyphAtlasEntry>()
        var chars = vector<u32>()
        chars.push(0x41u32); chars.push(0x67u32); chars.push(0x57u32); chars.push(0x23u32)
        var ci = 0u32
        while(ci < chars.size()) {
            var gid_result = font_value.glyph(chars.at(ci as size_t))
            if(gid_result is Result.Ok) {
                var Ok(gid) = gid_result else return false
                var er = unsafe(ui_internal::glyph_atlas_get(&raw mut atlas, &font_value,
                                                     0x51u64, gid, 32.0f, 0u8))
                if(er is Result.Ok) {
                    var Ok(en) = er else return false
                    entries.push(en)
                }
            }
            ci = ci + 1u32
        }
        if(entries.size() >= 4u) {
            var fcases = vector<GlyphCase>()
            var fx = 2.0f
            var fi : size_t = 0u
            while(fi < entries.size()) {
                var en = unsafe(entries.get_ptr(fi)[0])
                fcases.push(GlyphCase {
                    ex : en.x, ey : en.y, ew : en.width, eh : en.height,
                    x : fx, y : 4.0f, color : Color.rgba(24u8, 30u8, 44u8, 255u8),
                    opacity : 1.0f
                })
                fx = fx + (en.width as float) + 2.0f
                fi = fi + 1u
            }
            var fglyphs = glyph_build_glyphs(fcases.as_span(), 1024u32, 1024u32, 0u32)
            var fdesc = GpuGlyphBatchDesc.make(160u32, 48u32)
            fdesc.clear = Color.rgba(255u8, 255u8, 255u8, 255u8)
            fdesc.atlas_page = 0u32
            fdesc.atlas_width = 1024u32
            fdesc.atlas_height = 1024u32
            var fpage_opt = atlas.page_view(0u32)
            if(fpage_opt is Option.Some) {
                var Some(fpage) = fpage_opt else return false
                var fcpu = glyph_cpu_from_cases(fpage, 1024u32, 1024u32,
                                                fcases.as_span(), 160u32, 48u32,
                                                fdesc.clear, 1u32, Rect.zero(), false)
                ok = glyph_run_selection("font-1x-hw", &fdesc, fpage,
                                         fglyphs.as_span(), &fcpu,
                                         GpuPipelineSelection.Hardware, 1u32, false) && ok
                ok = glyph_run_selection("font-1x-sw", &fdesc, fpage,
                                         fglyphs.as_span(), &fcpu,
                                         GpuPipelineSelection.Software, 1u32, false) && ok
            }
        }
        atlas.close()
    } else {
        unsafe { printf("gpu glyph font BLOCKED missing LiberationSans\n") }
    }

    // Real production DisplayList text scene + committed PNGs.
    ok = glyph_production_scene() && ok

    // Capability call through the same real path.
    var cap = glyph_batch_capabilities(GpuPipelineSelection.Auto, false)
    if(cap.status == GpuGlyphStatus.NoDevice) {
        unsafe { printf("gpu glyph capability BLOCKED no device\n") }
    } else {
        ok = chk("glyph-capability", cap.ok() && cap.width == 16u32 &&
                                     cap.height == 16u32) && ok
        ok = chk("glyph-capability-colors",
                 cap.pixel_matches(4u32, 8u32, Color.rgba(255u8, 0u8, 0u8, 255u8)) &&
                 cap.pixel_matches(12u32, 8u32, Color.rgba(0u8, 255u8, 0u8, 255u8))) && ok
        ok = chk("glyph-available", glyph_batch_available(GpuPipelineSelection.Auto, false)) && ok
    }

    ok = glyph_typed_failures() && ok
    ok = chk("glyph-not-renderer", !ui_gpu::probe().renderer_implemented) && ok
    return ok
}

// ── P3.11h real Vulkan RGBA image-quad batch ───────────────────────────────

const IMAGE_VERT_FNV : u32 = 0x290c8ae1u32
const IMAGE_FRAG_FNV : u32 = 0xafdd1e22u32
const IMAGE_VERT_BYTES : u32 = 1324u32
const IMAGE_FRAG_BYTES : u32 = 1064u32

func image_hash_bytes(bytes : &[u8]) : u64 {
    var h : u64 = 0x9e3779b97f4a7c15u64
    var i : size_t = 0u
    while(i < bytes.size()) {
        h = (h ^ (unsafe(bytes.data()[i]) as u64)) * 1099511628211u64
        i = i + 1u
    }
    if(h == 0u64) { h = 1u64 }
    return h
}

// Register a real RGBA8 image in the ui_internal image store so the CPU
// Rasterizer draws exactly the same bytes the GPU uploads.
func image_register(pixels : &[u8], w : u32, h : u32) : Option<ImageHandle> {
    var made = image::Image.new_rgba(w as int, h as int)
    if(made is Result.Err) { return Option.None<ImageHandle>() }
    var Ok(im) = made else return Option.None<ImageHandle>()
    var dst = im.pixels_mut()
    if(dst.size() < pixels.size()) { return Option.None<ImageHandle>() }
    unsafe { memcpy(dst.data() as *mut void, pixels.data() as *mut void, pixels.size()) }
    var hash = image_hash_bytes(pixels)
    return unsafe { (*ui_internal::image_store_ptr()).put(im, hash, "p3.11h") }
}

func image_command(handle : ImageHandle, rect : Rect, fit : ImageFit,
                   filter : ImageFilter, opacity : float, clip : Rect,
                   has_clip : bool) : ui_internal::DisplayCommand {
    return ui_internal::DisplayCommand {
        kind : ui_internal::DisplayCommandKind.Image, rect : rect,
        p0 : Point.zero(), p1 : Point.zero(), radius : 0.0f, width : 0.0f,
        opacity : opacity, color : Color.rgba(255u8, 255u8, 255u8, 255u8),
        transform : Transform2D.identity(), clip : clip, has_clip : has_clip,
        text : "", text_style : quad_default_text_style(),
        baseline : 0.0f, layer : 0u8, z : 0i32, path_index : 0u32,
        has_path_gradient : false, text_transformed : false,
        stroke_cap : 0u8, stroke_join : 0u8, gradient_index : 0u32,
        image : handle, image_fit : fit, image_filter : filter,
        nine_slice : NineSlice.none(), icon : IconId.zero(),
        glyph_start : 0u32, glyph_count : 0u32
    }
}

// Deterministic RGBA pattern: solid block, gradient, checker and diagonal.
func image_synth_rgba(w : u32, h : u32, alpha : u8) : vector<u8> {
    var out = vector<u8>()
    out.resize((w as usize) * (h as usize) * 4u)
    var dst = out.mutable_data()
    var y = 0u32
    while(y < h) {
        var x = 0u32
        while(x < w) {
            var o = ((y * w + x) * 4u32) as size_t
            var r : u8 = 0u8
            var g : u8 = 0u8
            var b : u8 = 0u8
            if(x < w / 4u32) {
                r = 230u8; g = 40u8; b = 60u8
            } else if(x < w / 2u32) {
                r = (((x * 7u32 + y * 3u32) & 255u32)) as u8
                g = (((x * 11u32 + y * 5u32 + 17u32) & 255u32)) as u8
                b = (((x * 13u32 + y * 17u32 + 31u32) & 255u32)) as u8
            } else if(x < (w * 3u32) / 4u32) {
                if(((x / 2u32 + y / 2u32) & 1u32) == 0u32) {
                    r = 220u8; g = 220u8; b = 40u8
                } else {
                    r = 30u8; g = 40u8; b = 210u8
                }
            } else {
                r = (((x * 3u32 + y * 5u32 + 41u32) & 255u32)) as u8
                g = (((x * 5u32 + y * 3u32 + 71u32) & 255u32)) as u8
                b = (((x * 7u32 + y * 11u32 + 97u32) & 255u32)) as u8
            }
            unsafe {
                dst[o] = r; dst[o + 1u] = g; dst[o + 2u] = b
                dst[o + 3u] = alpha
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    return out
}

// Smooth opaque gradient for bilinear tolerance checks.
func image_smooth_rgba(w : u32, h : u32, alpha : u8) : vector<u8> {
    var out = vector<u8>()
    out.resize((w as usize) * (h as usize) * 4u)
    var dst = out.mutable_data()
    var y = 0u32
    while(y < h) {
        var x = 0u32
        while(x < w) {
            var o = ((y * w + x) * 4u32) as size_t
            var r = ((x * 255u32) / (w - 1u32)) as u8
            var g = ((y * 255u32) / (h - 1u32)) as u8
            var b = (((x + y) * 255u32) / (w + h - 2u32)) as u8
            unsafe {
                dst[o] = r; dst[o + 1u] = g; dst[o + 2u] = b; dst[o + 3u] = alpha
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    return out
}

// Extract a source-pixel rectangle into a new image. Used for the cp/GPU
// src-rect test: the GPU samples a sub-rect of the full upload while the CPU
// draws the identical cropped bytes 1:1.
func image_crop_rgba(src : &[u8], sw : u32, sx : u32, sy : u32,
                     cw : u32, ch : u32) : vector<u8> {
    var out = vector<u8>()
    out.resize((cw as usize) * (ch as usize) * 4u)
    var dst = out.mutable_data()
    var y = 0u32
    while(y < ch) {
        var x = 0u32
        while(x < cw) {
            var so = (((sy + y) * sw + (sx + x)) * 4u32) as size_t
            var do_ = ((y * cw + x) * 4u32) as size_t
            unsafe {
                dst[do_] = src.data()[so]
                dst[do_ + 1u] = src.data()[so + 1u]
                dst[do_ + 2u] = src.data()[so + 2u]
                dst[do_ + 3u] = src.data()[so + 3u]
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    return out
}

// CPU reference for synthetic quads: fill the same clear color, then draw the
// scaled destination rectangles through the real Rasterizer with ImageFit.Fill
// (source is full) and the same filter/opacity/clip.
func image_cpu_reference(handle : ImageHandle, w : u32, h : u32, scale : float,
                         clear : Color, quads : &[GpuImageQuad], clip : Rect,
                         has_clip : bool) : ui_internal::ColorBuffer {
    var buf = ui_internal::ColorBuffer.new(w, h)
    unsafe(ui_internal::raster_fill(&raw mut buf, clear))
    var ds = ui_internal::DisplayState.new((quads.size() as u32) + 1u32)
    var i : size_t = 0u
    while(i < quads.size()) {
        var q = unsafe(quads.data()[i])
        var dst = Rect.new(q.dst.x * scale, q.dst.y * scale,
                           q.dst.w * scale, q.dst.h * scale)
        ds.list.commands.push(image_command(handle, dst, ImageFit.Fill,
                                            q.filter, q.opacity, clip, has_clip))
        i = i + 1u
    }
    var raster = unsafe(ui_internal::Rasterizer.new(&raw mut buf))
    var _ = raster.render_tile(&ds.list,
        Rect.new(0.0f, 0.0f, w as float, h as float), false)
    return buf
}

func clone_image_desc(src : &GpuImageBatchDesc) : GpuImageBatchDesc {
    var d = GpuImageBatchDesc.make(src.width, src.height)
    d.scale = src.scale
    d.clear = src.clear
    d.clip = src.clip
    d.has_clip = src.has_clip
    d.selection = src.selection
    d.device_index = src.device_index
    d.allow_software = src.allow_software
    d.format = src.format
    d.source_id = src.source_id
    d.source_width = src.source_width
    d.source_height = src.source_height
    d.source_channels = src.source_channels
    d.inject_bad_vertex_buffer = src.inject_bad_vertex_buffer
    d.inject_bad_index_buffer = src.inject_bad_index_buffer
    d.inject_bad_shader = src.inject_bad_shader
    d.inject_bad_pipeline = src.inject_bad_pipeline
    d.inject_bad_draw = src.inject_bad_draw
    d.inject_bad_readback = src.inject_bad_readback
    d.inject_bad_sampler = src.inject_bad_sampler
    d.inject_bad_descriptor = src.inject_bad_descriptor
    d.inject_bad_source_upload = src.inject_bad_source_upload
    d.loader_path = src.loader_path.copy()
    return d
}

func image_print(label : *char, img : &GpuImageBatch, diff : u32, chans : u32,
                 over : u32, maxd : u32) {
    var sw : int = 0
    if(img.software) { sw = 1 }
    var clip : int = 0
    if(img.clip_applied) { clip = 1 }
    unsafe {
        printf("gpu image %s status=%d device='%s' software=%d format=%d extent=%ux%u scale=%.2f clip=%d[%d,%d,%d,%d] quads=%u submitted=%u skipped=%u near=%u lin=%u verts=%u idx=%u draws=%u src=%u/%ux%u/%uch in=%u up=%u bindings=%u spv=%u/%08x %u/%08x push=%u stride=%u init=%lluus draw=%lluus readback=%lluus total=%lluus diff=%u chans=%u over=%u max=%u msg='%s'\n",
               label, img.status as int, img.device_name.data(), sw,
               img.format as int, img.width as int, img.height as int,
               img.scale, clip, img.clip_x0 as int, img.clip_y0 as int,
               img.clip_x1 as int, img.clip_y1 as int,
               img.quad_count as int, img.quads_submitted as int,
               img.quads_skipped as int, img.nearest_quads as int,
               img.bilinear_quads as int, img.vertex_count as int,
               img.index_count as int, img.draw_calls as int,
               img.source_id as int, img.source_width as int,
               img.source_height as int, img.source_channels as int,
               img.source_bytes_input as int, img.source_bytes_uploaded as int,
               img.sampler_bindings as int,
               img.vertex_shader_bytes as int, img.vertex_shader_hash,
               img.fragment_shader_bytes as int, img.fragment_shader_hash,
               img.pipeline_layout_push_bytes as int, img.vertex_stride as int,
               img.init_micros, img.draw_micros, img.readback_micros,
               img.total_micros, diff as int, chans as int, over as int,
               maxd as int, img.message.data())
        fflush(null)
    }
}

func image_parity(name : *char, gpu : &GpuImageBatch,
                  cpu : &ui_internal::ColorBuffer, tolerance : u32,
                  exact : bool) : bool {
    var bytes = cpu.pixels.as_span()
    var diff = gpu.differing_bytes(bytes)
    var chans = gpu.differing_channels(bytes)
    var over = gpu.channels_over_tolerance(bytes, tolerance)
    var maxd = gpu.max_channel_delta(bytes)
    image_print(name, gpu, diff, chans, over, maxd)
    if(diff != 0u32 && diff != 0xFFFFFFFFu32) {
        var gb = gpu.pixels.as_span()
        var cb = cpu.pixels.as_span()
        var n : size_t = 0u
        var lim = cb.size()
        if(gb.size() < lim) { lim = gb.size() }
        while(n < lim) {
            if(unsafe(gb.data()[n]) != unsafe(cb.data()[n])) { break }
            n = n + 1u
        }
        if(n < lim) {
            var px = (n / 4u) as u32
            var ch = (n % 4u) as u32
            var gx = px % cpu.width
            var gy = px / cpu.width
            var gc = gpu.rgba_at(gx, gy)
            var cc = ui_internal::raster_pixel(cpu, gx, gy)
            unsafe {
                printf("gpu image %s first-diff byte=%u pixel=%u,%u ch=%u gpu=%u,%u,%u,%u cpu=%u,%u,%u,%u\n",
                       name, n as int, gx as int, gy as int, ch as int,
                       gc.r as int, gc.g as int, gc.b as int, gc.a as int,
                       cc.r as int, cc.g as int, cc.b as int, cc.a as int)
            }
        }
    }
    var ok = true
    ok = chk(name, gpu.ok()) && ok
    if(!gpu.ok()) { return false }
    ok = chk("image-extent", gpu.width == cpu.width && gpu.height == cpu.height) && ok
    ok = chk("image-bytes", gpu.bytes == cpu.width * cpu.height * 4u32 &&
                             gpu.pixels.size() == (gpu.bytes as usize)) && ok
    ok = chk("image-shader-bytes", gpu.vertex_shader_bytes == IMAGE_VERT_BYTES &&
                                    gpu.fragment_shader_bytes == IMAGE_FRAG_BYTES) && ok
    ok = chk("image-shader-hashes", gpu.vertex_shader_hash == IMAGE_VERT_FNV &&
                                     gpu.fragment_shader_hash == IMAGE_FRAG_FNV) && ok
    ok = chk("image-layout", gpu.pipeline_layout_push_bytes == 16u32 &&
                              gpu.vertex_stride == 24u32 &&
                              gpu.sampler_bindings == 2u32) && ok
    ok = chk("image-source-upload", gpu.source_bytes_uploaded ==
                                     gpu.source_width * gpu.source_height * 4u32) && ok
    ok = chk("image-timing", gpu.total_micros >= gpu.init_micros) && ok
    if(exact) {
        ok = chk("image-exact", diff == 0u32) && ok
    } else {
        ok = chk("image-tolerance", tolerance <= 1u32 && over == 0u32 &&
                                    maxd <= tolerance) && ok
    }
    return ok
}

func image_run_selection(label : *char, base : &GpuImageBatchDesc,
                         source : &[u8], quads : &[GpuImageQuad],
                         cpu : &ui_internal::ColorBuffer,
                         selection : GpuPipelineSelection, tolerance : u32,
                         exact : bool) : bool {
    var desc = clone_image_desc(base)
    desc.selection = selection
    var img = image_batch_draw(&desc, source, quads)
    if(img.status == GpuImageStatus.NoDevice) {
        unsafe { printf("gpu image %s BLOCKED no Vulkan device\n", label) }
        return true
    }
    return image_parity(label, &img, cpu, tolerance, exact)
}

func save_image_png(img : &GpuImageBatch, path_text : string_view) {
    if(!img.ok()) { return }
    var made = image::Image.new_rgba(img.width as int, img.height as int)
    if(made is Result.Err) { return }
    var Ok(im) = made else return
    var dst = im.pixels_mut()
    if(dst.size() < img.pixels.size()) { return }
    unsafe { memcpy(dst.data() as *mut void, img.pixels.data() as *mut void, img.pixels.size()) }
    var p = path::PathBuf.from(path_text)
    var _saved = im.save(&p.as_path())
}

func image_scene_full(w : u32, h : u32, alpha : u8) : vector<GpuImageQuad> {
    var v = vector<GpuImageQuad>()
    v.push(GpuImageQuad.make(Rect.new(0.0f, 0.0f, w as float, h as float),
                             Rect.new(0.0f, 0.0f, w as float, h as float),
                             1.0f, ImageFilter.Nearest, 0u32))
    return v
}

func image_scene_large() : vector<GpuImageQuad> {
    var v = vector<GpuImageQuad>()
    v.reserve(4096u)
    var y = 0u32
    while(y < 64u32) {
        var x = 0u32
        while(x < 64u32) {
            v.push(GpuImageQuad.make(Rect.new(x as float * 2.0f, y as float * 2.0f,
                                              2.0f, 2.0f),
                                     Rect.new(0.0f, 0.0f, 64.0f, 64.0f),
                                     1.0f, ImageFilter.Nearest, 0u32))
            x = x + 1u32
        }
        y = y + 1u32
    }
    return v
}

// Source conversion matrix: R8/RG8/RGB8 sources are expanded and premultiplied
// into the RGBA8 upload. The CPU reference uploads the identical expanded
// straight RGBA bytes, so nearest 1:1 draws compare the two paths directly.
func image_channel_conversion() : bool {
    var ok = true
    var w : u32 = 12u32
    var h : u32 = 12u32
    var channels : u32 = 1u32
    while(channels <= 3u32) {
        var src = vector<u8>()
        src.resize((w as usize) * (h as usize) * (channels as usize))
        var expanded = vector<u8>()
        expanded.resize((w as usize) * (h as usize) * 4u)
        var sp = src.mutable_data()
        var ep = expanded.mutable_data()
        var y = 0u32
        while(y < h) {
            var x = 0u32
            while(x < w) {
                var so = ((y * w + x) * channels) as size_t
                var eo = ((y * w + x) * 4u32) as size_t
                var v0 = ((x * 17u32 + y * 5u32 + 23u32) & 255u32) as u8
                var v1 = ((x * 7u32 + y * 13u32 + 41u32) & 255u32) as u8
                var r : u8 = v0
                var g : u8 = v0
                var b : u8 = v0
                var a : u8 = 255u8
                if(channels == 2u32) {
                    a = v1
                    unsafe { sp[so] = v0; sp[so + 1u] = a }
                } else if(channels == 3u32) {
                    g = v1
                    b = ((x * 3u32 + y * 11u32 + 67u32) & 255u32) as u8
                    unsafe { sp[so] = r; sp[so + 1u] = g; sp[so + 2u] = b }
                } else {
                    unsafe { sp[so] = v0 }
                }
                unsafe {
                    ep[eo] = r; ep[eo + 1u] = g; ep[eo + 2u] = b; ep[eo + 3u] = a
                }
                x = x + 1u32
            }
            y = y + 1u32
        }
        var ref_opt = image_register(expanded.as_span(), w, h)
        if(ref_opt is Option.None) { return false }
        var Some(ref_handle) = ref_opt else return false
        var quads = vector<GpuImageQuad>()
        quads.push(GpuImageQuad.make(Rect.new(0.0f, 0.0f, w as float, h as float),
                                     Rect.new(0.0f, 0.0f, w as float, h as float),
                                     1.0f, ImageFilter.Nearest, 0u32))
        var desc = GpuImageBatchDesc.make(w, h)
        desc.clear = Color.rgba(20u8, 30u8, 40u8, 255u8)
        desc.source_width = w
        desc.source_height = h
        desc.source_channels = channels
        var cpu = image_cpu_reference(ref_handle, w, h, 1.0f, desc.clear,
                                      quads.as_span(), Rect.zero(), false)
        var tol : u32 = 0u32
        if(channels == 2u32) { tol = 1u32 }
        var exact = channels != 2u32
        var label : *char = "ch-r8-hw"
        if(channels == 2u32) { label = "ch-rg8-hw" }
        if(channels == 3u32) { label = "ch-rgb8-hw" }
        ok = image_run_selection(label, &desc, src.as_span(), quads.as_span(),
                                 &cpu, GpuPipelineSelection.Hardware,
                                 tol, exact) && ok
        var label_sw : *char = "ch-r8-sw"
        if(channels == 2u32) { label_sw = "ch-rg8-sw" }
        if(channels == 3u32) { label_sw = "ch-rgb8-sw" }
        ok = image_run_selection(label_sw, &desc, src.as_span(), quads.as_span(),
                                 &cpu, GpuPipelineSelection.Software,
                                 tol, exact) && ok
        channels = channels + 1u32
    }
    return ok
}

func image_typed_failures() : bool {
    var ok = true
    var source = image_synth_rgba(16u32, 16u32, 255u8)
    var quads = image_scene_full(16u32, 16u32, 255u8)
    var base = GpuImageBatchDesc.make(16u32, 16u32)
    base.source_id = 0u32
    base.source_width = 16u32
    base.source_height = 16u32
    base.source_channels = 4u32

    var too_many = vector<GpuImageQuad>()
    too_many.reserve((GPU_IMAGE_MAX_COUNT as usize) + 1u)
    var one = GpuImageQuad.make(Rect.new(0.0f, 0.0f, 1.0f, 1.0f),
                                Rect.new(0.0f, 0.0f, 1.0f, 1.0f),
                                1.0f, ImageFilter.Nearest, 0u32)
    var tmi = 0u32
    while(tmi <= GPU_IMAGE_MAX_COUNT) {
        too_many.push(one)
        tmi = tmi + 1u32
    }
    var tm = image_batch_draw(&base, source.as_span(), too_many.as_span())
    ok = chk("image-count-too-large", tm.status == GpuImageStatus.CountTooLarge &&
                                       tm.pixels.size() == 0u) && ok

    var zero_w = GpuImageBatchDesc.make(0u32, 16u32)
    var zw = image_batch_draw(&zero_w, source.as_span(), quads.as_span())
    ok = chk("image-zero-width", zw.status == GpuImageStatus.InvalidArgument &&
                                  zw.pixels.size() == 0u) && ok

    var huge = GpuImageBatchDesc.make(20000u32, 16u32)
    var hg = image_batch_draw(&huge, source.as_span(), quads.as_span())
    ok = chk("image-huge-target", hg.status == GpuImageStatus.InvalidArgument &&
                                   hg.pixels.size() == 0u) && ok

    var overflow = GpuImageBatchDesc.make(65536u32, 65536u32)
    var of = image_batch_draw(&overflow, source.as_span(), quads.as_span())
    ok = chk("image-overflow", of.status == GpuImageStatus.Overflow &&
                                of.pixels.size() == 0u) && ok

    var bad_channels = clone_image_desc(&base)
    bad_channels.source_channels = 5u32
    var bc = image_batch_draw(&bad_channels, source.as_span(), quads.as_span())
    ok = chk("image-bad-channels", bc.status == GpuImageStatus.SourceInvalid &&
                                    bc.pixels.size() == 0u) && ok

    var bad_source = clone_image_desc(&base)
    bad_source.source_width = 8u32
    var bs = image_batch_draw(&bad_source, source.as_span(), quads.as_span())
    ok = chk("image-bad-source-bytes", bs.status == GpuImageStatus.SourceInvalid &&
                                        bs.pixels.size() == 0u) && ok

    var mismatch = clone_image_desc(&base)
    var mism = vector<GpuImageQuad>()
    mism.push(GpuImageQuad.make(Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                1.0f, ImageFilter.Nearest, 0u32))
    mism.push(GpuImageQuad.make(Rect.new(8.0f, 0.0f, 8.0f, 8.0f),
                                Rect.new(8.0f, 0.0f, 8.0f, 8.0f),
                                1.0f, ImageFilter.Nearest, 7u32))
    var mm = image_batch_draw(&mismatch, source.as_span(), mism.as_span())
    ok = chk("image-source-mismatch", mm.status == GpuImageStatus.SourceMismatch &&
                                       mm.pixels.size() == 0u) && ok

    var one_quad = vector<GpuImageQuad>()
    one_quad.push(one)

    var bad_loader = clone_image_desc(&base)
    bad_loader.loader_path = string("/nonexistent/chemical-ui-test/libvulkan.so.1")
    var bl = image_batch_draw(&bad_loader, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-loader", bl.status == GpuImageStatus.LoaderUnavailable &&
                                  bl.pixels.size() == 0u) && ok

    var missing = clone_image_desc(&base)
    missing.selection = GpuPipelineSelection.Index
    missing.device_index = 99u32
    var md = image_batch_draw(&missing, source.as_span(), one_quad.as_span())
    ok = chk("image-missing-device", md.status == GpuImageStatus.NoDevice &&
                                      md.pixels.size() == 0u) && ok

    var bad_vertex = clone_image_desc(&base)
    bad_vertex.inject_bad_vertex_buffer = true
    var bv = image_batch_draw(&bad_vertex, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-vertex-buffer", bv.status == GpuImageStatus.VertexBufferFailed &&
                                         bv.pixels.size() == 0u) && ok

    var bad_index = clone_image_desc(&base)
    bad_index.inject_bad_index_buffer = true
    var bi = image_batch_draw(&bad_index, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-index-buffer", bi.status == GpuImageStatus.IndexBufferFailed &&
                                        bi.pixels.size() == 0u) && ok

    var bad_shader = clone_image_desc(&base)
    bad_shader.inject_bad_shader = true
    var bsh = image_batch_draw(&bad_shader, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-shader", (bsh.status == GpuImageStatus.ShaderModuleFailed ||
                                  bsh.status == GpuImageStatus.ShaderInvalid) &&
                                 bsh.pixels.size() == 0u) && ok

    var bad_pipeline = clone_image_desc(&base)
    bad_pipeline.inject_bad_pipeline = true
    var bp = image_batch_draw(&bad_pipeline, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-pipeline", bp.status == GpuImageStatus.PipelineFailed &&
                                    bp.pixels.size() == 0u) && ok

    var bad_draw = clone_image_desc(&base)
    bad_draw.inject_bad_draw = true
    var bd = image_batch_draw(&bad_draw, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-draw", bd.status == GpuImageStatus.DrawFailed &&
                                bd.pixels.size() == 0u) && ok

    var bad_readback = clone_image_desc(&base)
    bad_readback.inject_bad_readback = true
    var br = image_batch_draw(&bad_readback, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-readback", br.status == GpuImageStatus.ReadbackFailed &&
                                    br.pixels.size() == 0u) && ok

    var bad_sampler = clone_image_desc(&base)
    bad_sampler.inject_bad_sampler = true
    var bsa = image_batch_draw(&bad_sampler, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-sampler", bsa.status == GpuImageStatus.SamplerFailed &&
                                   bsa.pixels.size() == 0u) && ok

    var bad_descriptor = clone_image_desc(&base)
    bad_descriptor.inject_bad_descriptor = true
    var bde = image_batch_draw(&bad_descriptor, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-descriptor", bde.status == GpuImageStatus.DescriptorFailed &&
                                      bde.pixels.size() == 0u) && ok

    var bad_upload = clone_image_desc(&base)
    bad_upload.inject_bad_source_upload = true
    var bu = image_batch_draw(&bad_upload, source.as_span(), one_quad.as_span())
    ok = chk("image-bad-upload", bu.status == GpuImageStatus.SourceUploadFailed &&
                                  bu.pixels.size() == 0u) && ok
    return ok
}

func image_rect_eq(a : Rect, b : Rect) : bool {
    return a.x == b.x && a.y == b.y && a.w == b.w && a.h == b.h
}

// Pure geometry check for GpuImageQuad.from_display_command: the helper must
// reproduce draw_image's ImageFit math without any rasterization.
func image_fit_helper() : bool {
    var ok = true
    var info = ui_internal::ImageRasterInfo {
        pixels : null, width : 100u32, height : 50u32, channels : 4u32,
        opaque : true, valid : true
    }
    var h = ImageHandle.zero()
    var box = Rect.new(10.0f, 20.0f, 200.0f, 50.0f)

    var fill = image_command(h, box, ImageFit.Fill, ImageFilter.Nearest, 1.0f,
                             Rect.zero(), false)
    var fill_q = GpuImageQuad.from_display_command(&fill, info, 3u32)
    if(fill_q is Option.None) { return false }
    var Some(fq) = fill_q else return false
    ok = chk("image-fit-fill", image_rect_eq(fq.dst, box) &&
                                image_rect_eq(fq.src, Rect.new(0.0f, 0.0f, 100.0f, 50.0f)) &&
                                fq.source == 3u32) && ok

    var contain = image_command(h, box, ImageFit.Contain, ImageFilter.Bilinear, 0.5f,
                                Rect.zero(), false)
    var contain_q = GpuImageQuad.from_display_command(&contain, info, 0u32)
    if(contain_q is Option.None) { return false }
    var Some(cq) = contain_q else return false
    ok = chk("image-fit-contain", image_rect_eq(cq.dst, Rect.new(60.0f, 20.0f, 100.0f, 50.0f)) &&
                                   image_rect_eq(cq.src, Rect.new(0.0f, 0.0f, 100.0f, 50.0f)) &&
                                   cq.filter == ImageFilter.Bilinear && cq.opacity == 0.5f) && ok

    var cover = image_command(h, box, ImageFit.Cover, ImageFilter.Nearest, 1.0f,
                              Rect.zero(), false)
    var cover_q = GpuImageQuad.from_display_command(&cover, info, 0u32)
    if(cover_q is Option.None) { return false }
    var Some(vq) = cover_q else return false
    ok = chk("image-fit-cover", image_rect_eq(vq.dst, box) &&
                                 image_rect_eq(vq.src, Rect.new(0.0f, 12.5f, 100.0f, 25.0f))) && ok

    var none = image_command(h, box, ImageFit.None, ImageFilter.Nearest, 1.0f,
                             Rect.zero(), false)
    var none_q = GpuImageQuad.from_display_command(&none, info, 0u32)
    if(none_q is Option.None) { return false }
    var Some(nq) = none_q else return false
    ok = chk("image-fit-none", image_rect_eq(nq.dst, Rect.new(60.0f, 20.0f, 100.0f, 50.0f))) && ok

    var scaledown = image_command(h, box, ImageFit.ScaleDown, ImageFilter.Nearest, 1.0f,
                                  Rect.zero(), false)
    var scaledown_q = GpuImageQuad.from_display_command(&scaledown, info, 0u32)
    if(scaledown_q is Option.None) { return false }
    var Some(sq) = scaledown_q else return false
    ok = chk("image-fit-scaledown", image_rect_eq(sq.dst, Rect.new(60.0f, 20.0f, 100.0f, 50.0f))) && ok

    var nine = image_command(h, box, ImageFit.Fill, ImageFilter.Nearest, 1.0f,
                             Rect.zero(), false)
    nine.nine_slice = NineSlice.make(1.0f, 1.0f, 1.0f, 1.0f, 4.0f, 4.0f, 4.0f, 4.0f, false)
    ok = chk("image-fit-nine-slice-none",
             GpuImageQuad.from_display_command(&nine, info, 0u32) is Option.None) && ok

    var xform = image_command(h, box, ImageFit.Fill, ImageFilter.Nearest, 1.0f,
                              Rect.zero(), false)
    xform.transform = Transform2D.scale(2.0f, 2.0f)
    ok = chk("image-fit-transform-none",
             GpuImageQuad.from_display_command(&xform, info, 0u32) is Option.None) && ok
    return ok
}

// Real production-shaped DisplayList: a solid background plus four copies of a
// committed real UI image at integer-aligned destinations (natural 1:1
// bilinear, contain-nearest, cover-nearest crop, and a stretched fill). The GPU
// batch receives the exact src/dst geometry derived from the emitted Image
// commands; the CPU reference is the real Rasterizer over the same DisplayList.
func image_production_scene() : bool {
    var ok = true
    var state = ui_images::image("lang/tests/ui/fixtures/images/images_light_1x.png")
    if(state is ImageState.Failed) {
        unsafe { printf("gpu image production FAIL load real image\n") }
        return false
    }
    var Ready(handle) = state else return false
    var info = ui_internal::image_store_info(handle)
    if(!info.valid || info.width != 600u32 || info.height != 80u32 ||
       info.channels != 4u32) {
        unsafe { printf("gpu image production FAIL image info %ux%u ch=%u\n",
                        info.width as int, info.height as int, info.channels as int) }
        return false
    }

    // Use a real 300x80 crop of the committed fixture as the single source.
    // Placements are 1:1 or exact 2x upscales (safe texel centers), so the
    // production DisplayList parity is exact rather than tolerance-based.
    var real = vector<u8>()
    real.resize((info.width as usize) * (info.height as usize) * (info.channels as usize))
    unsafe {
        memcpy(real.mutable_data() as *mut void, info.pixels as *mut void, real.size())
    }
    var crop = image_crop_rgba(real.as_span(), info.width, 0u32, 0u32, 300u32, 80u32)
    var crop_opt = image_register(crop.as_span(), 300u32, 80u32)
    if(crop_opt is Option.None) {
        unsafe { printf("gpu image production FAIL register real crop\n") }
        return false
    }
    var Some(crop_handle) = crop_opt else return false
    var crop_info = ui_internal::image_store_info(crop_handle)
    if(!crop_info.valid || crop_info.width != 300u32 || crop_info.height != 80u32) {
        unsafe { printf("gpu image production FAIL crop info\n") }
        return false
    }

    var ds = ui_internal::DisplayState.new(16u32)
    var theme = Theme.light()
    var p = unsafe(ui_internal::new_painter(&raw mut ds.list, &raw mut theme,
                                     Size.new(660.0f, 280.0f)))
    p.rect(Rect.new(0.0f, 0.0f, 660.0f, 280.0f),
           Color.rgba(24u8, 28u8, 36u8, 255u8))
    p.image_ex(crop_handle, Rect.new(20.0f, 10.0f, 300.0f, 80.0f),
               ImageFit.None, ImageFilter.Bilinear, NineSlice.none())
    p.image_ex(crop_handle, Rect.new(340.0f, 10.0f, 300.0f, 80.0f),
               ImageFit.Fill, ImageFilter.Nearest, NineSlice.none())
    p.image_ex(crop_handle, Rect.new(20.0f, 100.0f, 600.0f, 160.0f),
               ImageFit.Fill, ImageFilter.Nearest, NineSlice.none())
    p.image_ex(crop_handle, Rect.new(340.0f, 100.0f, 300.0f, 160.0f),
               ImageFit.Fill, ImageFilter.Nearest, NineSlice.none())

    var quads = vector<GpuImageQuad>()
    var image_commands = 0u32
    var i : size_t = 0u
    unsafe {
        while(i < ds.list.commands.size()) {
            var c = ds.list.commands.get_ptr(i)[0]
            if(c.kind == ui_internal::DisplayCommandKind.Image) {
                image_commands = image_commands + 1u32
                var q = GpuImageQuad.from_display_command(&c, crop_info, 0u32)
                if(q is Option.None) {
                    unsafe { printf("gpu image production FAIL unsupported Image command (nine-slice/transform)\n") }
                    return false
                }
                var Some(qq) = q else return false
                quads.push(qq)
            }
            i = i + 1u
        }
    }
    if(image_commands != 4u32 || quads.size() != 4u32) {
        unsafe { printf("gpu image production FAIL commands=%u quads=%u\n",
                        image_commands as int, quads.size() as int) }
        return false
    }

    var cpu = ui_internal::ColorBuffer.new(660u32, 280u32)
    var raster = unsafe(ui_internal::Rasterizer.new(&raw mut cpu))
    var stats = raster.render(&ds.list)
    if(stats.drawn == 0u32) {
        unsafe { printf("gpu image production FAIL cpu drew=0\n") }
        return false
    }
    var build_dir = path::PathBuf.from("lang/tests/ui/build")
    var _mk = fs::create_dir_all(&build_dir.as_path())
    var cpu_png = path::PathBuf.from("lang/tests/ui/build/p3.11h-image-scene-cpu.png")
    var saved = ui_internal::raster_save_png(&cpu, &cpu_png.as_path())
    ok = chk("image-production-cpu-png", saved is Result.Ok) && ok

    var desc = GpuImageBatchDesc.make(660u32, 280u32)
    desc.clear = Color.rgba(24u8, 28u8, 36u8, 255u8)
    desc.source_id = 0u32
    desc.source_width = crop_info.width
    desc.source_height = crop_info.height
    desc.source_channels = crop_info.channels
    var hw = clone_image_desc(&desc)
    hw.selection = GpuPipelineSelection.Hardware
    var hw_img = image_batch_draw(&hw, crop.as_span(), quads.as_span())
    if(hw_img.status == GpuImageStatus.NoDevice) {
        unsafe { printf("gpu image production hardware BLOCKED no hardware device\n") }
    } else {
        ok = image_parity("production-hw", &hw_img, &cpu, 1u32, false) && ok
        if(hw_img.ok()) {
            ok = chk("image-production-distinct", hw_img.distinct_color_count() >= 5u32) && ok
            ok = chk("image-production-quads", hw_img.quads_submitted == 4u32 &&
                                                 hw_img.nearest_quads == 3u32 &&
                                                 hw_img.bilinear_quads == 1u32) && ok
            save_image_png(&hw_img, "lang/tests/ui/build/p3.11h-image-scene-gpu.png")
        }
    }
    var sw = clone_image_desc(&desc)
    sw.selection = GpuPipelineSelection.Software
    var sw_img = image_batch_draw(&sw, crop.as_span(), quads.as_span())
    if(sw_img.status == GpuImageStatus.NoDevice) {
        unsafe { printf("gpu image production software BLOCKED no software device\n") }
    } else {
        ok = image_parity("production-sw", &sw_img, &cpu, 1u32, false) && ok
        if(sw_img.ok()) { ok = chk("image-production-software-kind", sw_img.software) && ok }
    }
    return ok
}

public func image_real() : bool {
    var ok = true
    ok = chk("image-abi-layout", ui_gpu::vulkan_image_layout_ok()) && ok

    // Opaque block pattern, 1:1 nearest: by design byte-exact.
    var blocks = image_synth_rgba(32u32, 32u32, 255u8)
    var blocks_opt = image_register(blocks.as_span(), 32u32, 32u32)
    if(blocks_opt is Option.None) {
        unsafe { printf("gpu image FAIL register blocks\n") }
        return false
    }
    var Some(blocks_handle) = blocks_opt else return false
    var blocks_quads = image_scene_full(32u32, 32u32, 255u8)
    var blocks_desc = GpuImageBatchDesc.make(32u32, 32u32)
    blocks_desc.clear = Color.rgba(11u8, 19u8, 27u8, 255u8)
    blocks_desc.source_width = 32u32
    blocks_desc.source_height = 32u32
    blocks_desc.source_channels = 4u32
    var blocks_cpu = image_cpu_reference(blocks_handle, 32u32, 32u32, 1.0f,
                                         blocks_desc.clear, blocks_quads.as_span(),
                                         Rect.zero(), false)
    ok = image_run_selection("blocks1-hw", &blocks_desc, blocks.as_span(),
                             blocks_quads.as_span(), &blocks_cpu,
                             GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = image_run_selection("blocks1-sw", &blocks_desc, blocks.as_span(),
                             blocks_quads.as_span(), &blocks_cpu,
                             GpuPipelineSelection.Software, 0u32, true) && ok

    // 1x/2x scale and a non-POT source. The CPU reference draws the doubled
    // destination rect with identity transform, so the texel mapping matches.
    var npot = image_synth_rgba(17u32, 13u32, 255u8)
    var npot_opt = image_register(npot.as_span(), 17u32, 13u32)
    if(npot_opt is Option.None) { return false }
    var Some(npot_handle) = npot_opt else return false
    var npot_quads = image_scene_full(17u32, 13u32, 255u8)
    var npot_desc = GpuImageBatchDesc.make(34u32, 26u32)
    npot_desc.scale = 2.0f
    npot_desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    npot_desc.source_width = 17u32
    npot_desc.source_height = 13u32
    npot_desc.source_channels = 4u32
    var npot_cpu = image_cpu_reference(npot_handle, 34u32, 26u32, 2.0f,
                                       npot_desc.clear, npot_quads.as_span(),
                                       Rect.zero(), false)
    ok = image_run_selection("npot2-hw", &npot_desc, npot.as_span(),
                             npot_quads.as_span(), &npot_cpu,
                             GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = image_run_selection("npot2-sw", &npot_desc, npot.as_span(),
                             npot_quads.as_span(), &npot_cpu,
                             GpuPipelineSelection.Software, 0u32, true) && ok

    // R8/RG8/RGB8 source expansion/premultiplication.
    ok = image_channel_conversion() && ok

    // Non-zero source rect: GPU samples (8,6,24,18) of a 40x30 upload; the CPU
    // draws the identical cropped bytes 1:1 at (4,4). This exercises per-quad
    // src/dst rectangles rather than a full-image blit.
    var crop_src = image_synth_rgba(40u32, 30u32, 255u8)
    var crop_opt = image_register(crop_src.as_span(), 40u32, 30u32)
    if(crop_opt is Option.None) { return false }
    var Some(crop_handle_full) = crop_opt else return false
    var crop_bytes = image_crop_rgba(crop_src.as_span(), 40u32, 8u32, 6u32, 24u32, 18u32)
    var crop_cpu_opt = image_register(crop_bytes.as_span(), 24u32, 18u32)
    if(crop_cpu_opt is Option.None) { return false }
    var Some(crop_handle) = crop_cpu_opt else return false
    var _ = crop_handle_full
    var crop_quads = vector<GpuImageQuad>()
    crop_quads.push(GpuImageQuad.make(Rect.new(4.0f, 4.0f, 24.0f, 18.0f),
                                      Rect.new(8.0f, 6.0f, 24.0f, 18.0f),
                                      1.0f, ImageFilter.Nearest, 0u32))
    var crop_desc = GpuImageBatchDesc.make(32u32, 26u32)
    crop_desc.clear = Color.rgba(5u8, 7u8, 9u8, 255u8)
    crop_desc.source_width = 40u32
    crop_desc.source_height = 30u32
    crop_desc.source_channels = 4u32
    var crop_cpu = image_cpu_reference(crop_handle, 32u32, 26u32, 1.0f,
                                       crop_desc.clear, crop_quads.as_span(),
                                       Rect.zero(), false)
    ok = image_run_selection("crop-hw", &crop_desc, crop_src.as_span(),
                             crop_quads.as_span(), &crop_cpu,
                             GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = image_run_selection("crop-sw", &crop_desc, crop_src.as_span(),
                             crop_quads.as_span(), &crop_cpu,
                             GpuPipelineSelection.Software, 0u32, true) && ok

    // One device-space clip.
    var clip_rect = Rect.new(6.0f, 4.0f, 18.0f, 12.0f)
    var clip_desc = clone_image_desc(&blocks_desc)
    clip_desc.clip = clip_rect
    clip_desc.has_clip = true
    var clip_cpu = image_cpu_reference(blocks_handle, 32u32, 32u32, 1.0f,
                                       blocks_desc.clear, blocks_quads.as_span(),
                                       clip_rect, true)
    ok = image_run_selection("clip-hw", &clip_desc, blocks.as_span(),
                             blocks_quads.as_span(), &clip_cpu,
                             GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = image_run_selection("clip-sw", &clip_desc, blocks.as_span(),
                             blocks_quads.as_span(), &clip_cpu,
                             GpuPipelineSelection.Software, 0u32, true) && ok

    // A clip entirely outside the target records no draw and clears only.
    var empty_clip_desc = clone_image_desc(&blocks_desc)
    empty_clip_desc.clip = Rect.new(40.0f, 40.0f, 8.0f, 8.0f)
    empty_clip_desc.has_clip = true
    var empty_clip_img = image_batch_draw(&empty_clip_desc, blocks.as_span(),
                                          blocks_quads.as_span())
    ok = chk("image-empty-clip", empty_clip_img.ok() &&
                                 empty_clip_img.draw_calls == 0u32 &&
                                 empty_clip_img.all_pixels_equal(blocks_desc.clear)) && ok
    var empty_clip_sw_desc = clone_image_desc(&empty_clip_desc)
    empty_clip_sw_desc.selection = GpuPipelineSelection.Software
    var empty_clip_sw = image_batch_draw(&empty_clip_sw_desc, blocks.as_span(),
                                         blocks_quads.as_span())
    if(empty_clip_sw.status == GpuImageStatus.NoDevice) {
        unsafe { printf("gpu image empty-clip-sw BLOCKED no software device\n") }
    } else {
        ok = chk("image-empty-clip-sw", empty_clip_sw.ok() &&
                                        empty_clip_sw.draw_calls == 0u32 &&
                                        empty_clip_sw.all_pixels_equal(blocks_desc.clear)) && ok
    }

    // Bilinear 2x on a smooth gradient: <=1 per-channel tolerance.
    var smooth = image_smooth_rgba(17u32, 13u32, 255u8)
    var smooth_opt = image_register(smooth.as_span(), 17u32, 13u32)
    if(smooth_opt is Option.None) { return false }
    var Some(smooth_handle) = smooth_opt else return false
    var smooth_quads = vector<GpuImageQuad>()
    smooth_quads.push(GpuImageQuad.make(Rect.new(0.0f, 0.0f, 17.0f, 13.0f),
                                        Rect.new(0.0f, 0.0f, 17.0f, 13.0f),
                                        1.0f, ImageFilter.Bilinear, 0u32))
    var smooth_desc = GpuImageBatchDesc.make(34u32, 26u32)
    smooth_desc.scale = 2.0f
    smooth_desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    smooth_desc.source_width = 17u32
    smooth_desc.source_height = 13u32
    smooth_desc.source_channels = 4u32
    var smooth_cpu = image_cpu_reference(smooth_handle, 34u32, 26u32, 2.0f,
                                         smooth_desc.clear, smooth_quads.as_span(),
                                         Rect.zero(), false)
    ok = image_run_selection("bilinear2-hw", &smooth_desc, smooth.as_span(),
                             smooth_quads.as_span(), &smooth_cpu,
                             GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = image_run_selection("bilinear2-sw", &smooth_desc, smooth.as_span(),
                             smooth_quads.as_span(), &smooth_cpu,
                             GpuPipelineSelection.Software, 1u32, false) && ok

    // Per-quad opacity over an opaque background: <=1 tolerance.
    var opacity_desc = GpuImageBatchDesc.make(40u32, 40u32)
    opacity_desc.clear = Color.rgba(40u8, 80u8, 120u8, 255u8)
    opacity_desc.source_width = 32u32
    opacity_desc.source_height = 32u32
    opacity_desc.source_channels = 4u32
    var opacity_quads = vector<GpuImageQuad>()
    opacity_quads.push(GpuImageQuad.make(Rect.new(4.0f, 4.0f, 32.0f, 32.0f),
                                         Rect.new(0.0f, 0.0f, 32.0f, 32.0f),
                                         0.5f, ImageFilter.Nearest, 0u32))
    var opacity_cpu = image_cpu_reference(blocks_handle, 40u32, 40u32, 1.0f,
                                          opacity_desc.clear, opacity_quads.as_span(),
                                          Rect.zero(), false)
    ok = image_run_selection("opacity-hw", &opacity_desc, blocks.as_span(),
                             opacity_quads.as_span(), &opacity_cpu,
                             GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = image_run_selection("opacity-sw", &opacity_desc, blocks.as_span(),
                             opacity_quads.as_span(), &opacity_cpu,
                             GpuPipelineSelection.Software, 1u32, false) && ok

    // Semi-transparent nearest: premultiplied upload + source-over blend.
    var alpha_src = image_synth_rgba(24u32, 20u32, 180u8)
    var alpha_opt = image_register(alpha_src.as_span(), 24u32, 20u32)
    if(alpha_opt is Option.None) { return false }
    var Some(alpha_handle) = alpha_opt else return false
    var alpha_quads = image_scene_full(24u32, 20u32, 180u8)
    var alpha_desc = GpuImageBatchDesc.make(24u32, 20u32)
    alpha_desc.clear = Color.rgba(70u8, 90u8, 110u8, 255u8)
    alpha_desc.source_width = 24u32
    alpha_desc.source_height = 20u32
    alpha_desc.source_channels = 4u32
    var alpha_cpu = image_cpu_reference(alpha_handle, 24u32, 20u32, 1.0f,
                                        alpha_desc.clear, alpha_quads.as_span(),
                                        Rect.zero(), false)
    ok = image_run_selection("alpha-hw", &alpha_desc, alpha_src.as_span(),
                             alpha_quads.as_span(), &alpha_cpu,
                             GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = image_run_selection("alpha-sw", &alpha_desc, alpha_src.as_span(),
                             alpha_quads.as_span(), &alpha_cpu,
                             GpuPipelineSelection.Software, 1u32, false) && ok

    // Empty and zero-size handling.
    var none = vector<GpuImageQuad>()
    var none_desc = GpuImageBatchDesc.make(16u32, 12u32)
    none_desc.clear = Color.rgba(17u8, 34u8, 51u8, 255u8)
    none_desc.source_width = 16u32
    none_desc.source_height = 16u32
    var none_img = image_batch_draw(&none_desc, blocks.as_span(), none.as_span())
    ok = chk("image-zero-batch", none_img.ok() && none_img.quad_count == 0u32 &&
                                  none_img.quads_submitted == 0u32 &&
                                  none_img.quads_skipped == 0u32 &&
                                  none_img.index_count == 0u32 &&
                                  none_img.draw_calls == 0u32 &&
                                  none_img.all_pixels_equal(none_desc.clear)) && ok
    var none_sw_desc = clone_image_desc(&none_desc)
    none_sw_desc.selection = GpuPipelineSelection.Software
    var none_sw = image_batch_draw(&none_sw_desc, blocks.as_span(), none.as_span())
    if(none_sw.status == GpuImageStatus.NoDevice) {
        unsafe { printf("gpu image zero-batch-sw BLOCKED no software device\n") }
    } else {
        ok = chk("image-zero-batch-sw", none_sw.ok() && none_sw.draw_calls == 0u32 &&
                                         none_sw.all_pixels_equal(none_desc.clear)) && ok
    }
    var mixed = vector<GpuImageQuad>()
    mixed.push(GpuImageQuad.make(Rect.new(2.0f, 2.0f, 0.0f, 8.0f),
                                 Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                 1.0f, ImageFilter.Nearest, 0u32))
    mixed.push(GpuImageQuad.make(Rect.new(2.0f, 2.0f, 8.0f, 0.0f),
                                 Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                 1.0f, ImageFilter.Nearest, 0u32))
    mixed.push(GpuImageQuad.make(Rect.new(4.0f, 4.0f, 8.0f, 8.0f),
                                 Rect.new(0.0f, 0.0f, 32.0f, 32.0f),
                                 1.0f, ImageFilter.Nearest, 0u32))
    var mixed_desc = GpuImageBatchDesc.make(16u32, 16u32)
    mixed_desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    mixed_desc.source_width = 32u32
    mixed_desc.source_height = 32u32
    var mixed_cpu = image_cpu_reference(blocks_handle, 16u32, 16u32, 1.0f,
                                        mixed_desc.clear, mixed.as_span(),
                                        Rect.zero(), false)
    var mixed_img = image_batch_draw(&mixed_desc, blocks.as_span(), mixed.as_span())
    ok = chk("image-zero-size-skipped", mixed_img.ok() &&
                                        mixed_img.quads_submitted == 1u32 &&
                                        mixed_img.quads_skipped == 2u32 &&
                                        mixed_img.draw_calls == 1u32) && ok
    ok = image_parity("zero-size-mixed", &mixed_img, &mixed_cpu, 0u32, true) && ok
    var mixed_sw_desc = clone_image_desc(&mixed_desc)
    mixed_sw_desc.selection = GpuPipelineSelection.Software
    var mixed_sw = image_batch_draw(&mixed_sw_desc, blocks.as_span(), mixed.as_span())
    if(mixed_sw.status == GpuImageStatus.NoDevice) {
        unsafe { printf("gpu image zero-size-mixed-sw BLOCKED no software device\n") }
    } else {
        ok = chk("image-zero-size-skipped-sw", mixed_sw.ok() &&
                                               mixed_sw.quads_submitted == 1u32 &&
                                               mixed_sw.quads_skipped == 2u32 &&
                                               mixed_sw.draw_calls == 1u32) && ok
        ok = image_parity("zero-size-mixed-sw", &mixed_sw, &mixed_cpu, 0u32, true) && ok
    }

    // 1x1 target.
    var one_src = image_synth_rgba(1u32, 1u32, 255u8)
    var one_opt = image_register(one_src.as_span(), 1u32, 1u32)
    if(one_opt is Option.None) { return false }
    var Some(one_handle) = one_opt else return false
    var one_quads = image_scene_full(1u32, 1u32, 255u8)
    var one_desc = GpuImageBatchDesc.make(1u32, 1u32)
    one_desc.clear = Color.rgba(9u8, 9u8, 9u8, 255u8)
    one_desc.source_width = 1u32
    one_desc.source_height = 1u32
    var one_cpu = image_cpu_reference(one_handle, 1u32, 1u32, 1.0f,
                                      one_desc.clear, one_quads.as_span(),
                                      Rect.zero(), false)
    ok = image_run_selection("one-hw", &one_desc, one_src.as_span(),
                             one_quads.as_span(), &one_cpu,
                             GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = image_run_selection("one-sw", &one_desc, one_src.as_span(),
                             one_quads.as_span(), &one_cpu,
                             GpuPipelineSelection.Software, 0u32, true) && ok

    // Large-N (4096) batch, one draw call.
    var large_src = image_synth_rgba(64u32, 64u32, 255u8)
    var large_opt = image_register(large_src.as_span(), 64u32, 64u32)
    if(large_opt is Option.None) { return false }
    var Some(large_handle) = large_opt else return false
    var large_quads = image_scene_large()
    var large_desc = GpuImageBatchDesc.make(128u32, 128u32)
    large_desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    large_desc.source_width = 64u32
    large_desc.source_height = 64u32
    var large_cpu = image_cpu_reference(large_handle, 128u32, 128u32, 1.0f,
                                        large_desc.clear, large_quads.as_span(),
                                        Rect.zero(), false)
    var large_hw = clone_image_desc(&large_desc)
    large_hw.selection = GpuPipelineSelection.Hardware
    var large_img = image_batch_draw(&large_hw, large_src.as_span(), large_quads.as_span())
    if(large_img.status == GpuImageStatus.NoDevice) {
        unsafe { printf("gpu image large BLOCKED no hardware device\n") }
    } else {
        ok = chk("image-large-count", large_img.quad_count == 4096u32 &&
                                       large_img.quads_submitted == 4096u32 &&
                                       large_img.vertex_count == 16384u32 &&
                                       large_img.index_count == 24576u32 &&
                                       large_img.draw_calls == 1u32) && ok
        ok = image_parity("large-hw", &large_img, &large_cpu, 0u32, true) && ok
    }
    var large_sw_desc = clone_image_desc(&large_desc)
    large_sw_desc.selection = GpuPipelineSelection.Software
    var large_sw = image_batch_draw(&large_sw_desc, large_src.as_span(), large_quads.as_span())
    if(large_sw.status == GpuImageStatus.NoDevice) {
        unsafe { printf("gpu image large-sw BLOCKED no software device\n") }
    } else {
        ok = chk("image-large-count-sw", large_sw.quad_count == 4096u32 &&
                                          large_sw.quads_submitted == 4096u32 &&
                                          large_sw.vertex_count == 16384u32 &&
                                          large_sw.index_count == 24576u32 &&
                                          large_sw.draw_calls == 1u32) && ok
        ok = image_parity("large-sw", &large_sw, &large_cpu, 0u32, true) && ok
    }

    // Pure ImageFit geometry helper (no rasterization).
    ok = image_fit_helper() && ok

    // Real production DisplayList scene + committed PNGs.
    ok = image_production_scene() && ok

    // Capability call through the same real path.
    var cap = image_batch_capabilities(GpuPipelineSelection.Auto, false)
    if(cap.status == GpuImageStatus.NoDevice) {
        unsafe { printf("gpu image capability BLOCKED no hardware device\n") }
    } else {
        ok = chk("image-capability", cap.ok() && cap.width == 16u32 &&
                                     cap.height == 16u32) && ok
        ok = chk("image-capability-colors",
                 cap.pixel_matches(4u32, 8u32, Color.rgba(255u8, 0u8, 0u8, 255u8)) &&
                 cap.pixel_matches(12u32, 8u32, Color.rgba(0u8, 255u8, 0u8, 255u8))) && ok
        ok = chk("image-available", image_batch_available(GpuPipelineSelection.Auto, false)) && ok
    }

    ok = image_typed_failures() && ok
    ok = chk("image-not-renderer", !ui_gpu::probe().renderer_implemented) && ok
    return ok
}

func clone_texture_desc(src : &GpuTextureDesc) : GpuTextureDesc {
    var d = GpuTextureDesc.make(src.width, src.height)
    d.texture_format = src.texture_format
    d.target_format = src.target_format
    d.target = src.target
    d.selection = src.selection
    d.device_index = src.device_index
    d.allow_software = src.allow_software
    d.present_mode = src.present_mode
    d.frames = src.frames
    d.readback = src.readback
    d.backend = src.backend
    d.wl_display = src.wl_display
    d.wl_surface = src.wl_surface
    d.x11_display = src.x11_display
    d.x11_window = src.x11_window
    d.skip_surface_ext = src.skip_surface_ext
    d.skip_backend_ext = src.skip_backend_ext
    d.skip_swapchain_ext = src.skip_swapchain_ext
    d.inject_bad_shader = src.inject_bad_shader
    d.inject_bad_sampler = src.inject_bad_sampler
    d.inject_bad_descriptor = src.inject_bad_descriptor
    d.inject_bad_pipeline = src.inject_bad_pipeline
    d.inject_bad_draw = src.inject_bad_draw
    d.inject_no_present = src.inject_no_present
    d.loader_path = src.loader_path.copy()
    return d
}

func save_texture_png(img : &GpuTextureImage, path_text : string_view) {
    if(!img.ok() || !img.readback_available) { return }
    var made = image::Image.new_rgba(img.width as int, img.height as int)
    if(made is Result.Err) { return }
    var Ok(im) = made else return
    var dst = im.pixels_mut()
    if(dst.size() < img.pixels.size()) { return }
    unsafe { memcpy(dst.data() as *mut void, img.pixels.data() as *mut void, img.pixels.size()) }
    var p = path::PathBuf.from(path_text)
    var _saved = im.save(&p.as_path())
}

// Optional transparent window present. Off by default so a hidden test window
// never flashes an opaque UI frame on a compositor that ignores window opacity.
if(!def.windows) {
func texture_window_opt_in() : bool {
    var opt = unsafe(getenv("CHEMICAL_UI_GPU_TEXTURE_WINDOW\0" as *char))
    if(opt == null || unsafe(opt[0]) == '0' as char) {
        unsafe { printf("gpu texture window BLOCKED opt-in (CHEMICAL_UI_GPU_TEXTURE_WINDOW=1)\n") }
        return true
    }
    var created = window::Window.new("chemical-gpu-texture", 160, 100)
    if(created is Result.Err) {
        unsafe { printf("gpu texture window BLOCKED window creation failed\n") }
        return true
    }
    var Ok(win) = created else return false
    win.set_opacity(0.0)
    win.set_decorated(false)
    win.show()
    var widget = unsafe(win.native_handle())
    var handles = unsafe(ui_native::gtk_native_wait_mapped(widget, 5000u32))
    if(!handles.ok()) {
        unsafe { printf("gpu texture window BLOCKED no native handles\n") }
        win.close()
        return true
    }
    unsafe(ui_native::gtk_native_make_translucent(widget))

    // Fully transparent frame: no visible pixels even if the compositor shows
    // the presented buffer.
    var w = handles.width
    var h = handles.height
    var pattern = vector<u8>()
    pattern.resize((w as usize) * (h as usize) * 4u)
    var desc = GpuTextureDesc.make(w, h)
    desc.target = GpuTextureTarget.Window
    desc.readback = true
    desc.frames = 2u32
    if(handles.backend == ui_native::GtkNativeBackend.Wayland) {
        desc.backend = GpuWindowSurfaceBackend.Wayland
        desc.wl_display = handles.wl_display
        desc.wl_surface = handles.wl_surface
    } else {
        desc.backend = GpuWindowSurfaceBackend.X11
        desc.x11_display = handles.x11_display
        desc.x11_window = handles.x11_window
    }
    var img = texture_sample(&desc, pattern.as_span())
    var diff = img.differing_bytes(pattern.as_span())
    print_texture("window-transparent", &img, diff)
    var ok = true
    if(img.status == GpuTextureStatus.NoDevice ||
       img.status == GpuTextureStatus.ExtensionUnavailable ||
       img.status == GpuTextureStatus.PresentUnsupported) {
        unsafe { printf("gpu texture window BLOCKED no window WSI device\n") }
    } else {
        ok = chk("texture-window-status", img.ok()) && ok
        if(img.ok()) {
            ok = chk("texture-window-present", img.presented &&
                                               img.frames_presented == 2u32 &&
                                               img.surface_created) && ok
            if(img.width == w && img.height == h) {
                ok = chk("texture-window-exact", diff == 0u32) && ok
            } else {
                // A HiDPI X11 surface can expose a larger actual extent than
                // the window's logical size; the texture is sampled scaled, so
                // this opt-in path asserts real readback/present, not exact
                // 1:1 parity. The offscreen UI-frame test owns exact parity.
                ok = chk("texture-window-scaled-readback",
                         img.readback_available && img.bytes > 0u32 &&
                         img.pixels.size() == (img.bytes as usize)) && ok
            }
        }
    }
    win.close()
    return ok
}
} else {
func texture_window_opt_in() : bool {
    var opt = unsafe(getenv("CHEMICAL_UI_GPU_TEXTURE_WINDOW\0" as *char))
    if(opt == null || unsafe(opt[0]) == '0' as char) {
        unsafe { printf("gpu texture window BLOCKED opt-in (CHEMICAL_UI_GPU_TEXTURE_WINDOW=1)\n") }
        return true
    }
    var created = window::Window.new("chemical-gpu-texture", 160, 100)
    if(created is Result.Err) {
        unsafe { printf("gpu texture window BLOCKED window creation failed\n") }
        return true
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
    }
    if(hwnd == null || hinstance == null) {
        unsafe { printf("gpu texture window BLOCKED no native Win32 handles\n") }
        win.close()
        return true
    }

    // Fully transparent frame: no visible pixels even if the compositor shows
    // the presented buffer.
    var w = win.client_size().width as u32
    var h = win.client_size().height as u32
    var pattern = vector<u8>()
    pattern.resize((w as usize) * (h as usize) * 4u)
    var desc = GpuTextureDesc.make(w, h)
    desc.target = GpuTextureTarget.Window
    desc.readback = true
    desc.frames = 2u32
    desc.backend = GpuWindowSurfaceBackend.Win32
    desc.win32_hinstance = hinstance as u64
    desc.win32_hwnd = hwnd as u64
    var img = texture_sample(&desc, pattern.as_span())
    var diff = img.differing_bytes(pattern.as_span())
    print_texture("window-transparent", &img, diff)
    var ok = true
    if(img.status == GpuTextureStatus.NoDevice ||
       img.status == GpuTextureStatus.ExtensionUnavailable ||
       img.status == GpuTextureStatus.PresentUnsupported) {
        unsafe { printf("gpu texture window BLOCKED no window WSI device\n") }
    } else {
        ok = chk("texture-window-status", img.ok()) && ok
        if(img.ok()) {
            ok = chk("texture-window-present", img.presented &&
                                               img.frames_presented == 2u32 &&
                                               img.surface_created) && ok
            ok = chk("texture-window-exact", diff == 0u32) && ok
        }
    }
    win.close()
    return ok
}
}

public func texture_real() : bool {
    var ok = true
    // P9.5b sampler/descriptor records: fail closed on a non-LP64/Vulkan ABI.
    ok = chk("texture-abi-layout", ui_gpu::vulkan_texture_layout_ok()) && ok
    // Synthetic pixel patterns -> upload -> sample -> readback, exact parity.
    ok = texture_expect("hw-1x1-rgba-rgba", 1u32, 1u32, GpuPipelineSelection.Hardware,
                        GpuTextureFormat.Rgba8Unorm, GpuTextureFormat.Rgba8Unorm) && ok
    ok = texture_expect("hw-17x13-rgba-rgba", 17u32, 13u32, GpuPipelineSelection.Hardware,
                        GpuTextureFormat.Rgba8Unorm, GpuTextureFormat.Rgba8Unorm) && ok
    ok = texture_expect("hw-64x37-rgba-rgba", 64u32, 37u32, GpuPipelineSelection.Hardware,
                        GpuTextureFormat.Rgba8Unorm, GpuTextureFormat.Rgba8Unorm) && ok
    ok = texture_expect("hw-33x7-bgra-rgba", 33u32, 7u32, GpuPipelineSelection.Hardware,
                        GpuTextureFormat.Bgra8Unorm, GpuTextureFormat.Rgba8Unorm) && ok
    ok = texture_expect("hw-19x11-rgba-bgra", 19u32, 11u32, GpuPipelineSelection.Hardware,
                        GpuTextureFormat.Rgba8Unorm, GpuTextureFormat.Bgra8Unorm) && ok
    ok = texture_expect("sw-1x1-rgba-rgba", 1u32, 1u32, GpuPipelineSelection.Software,
                        GpuTextureFormat.Rgba8Unorm, GpuTextureFormat.Rgba8Unorm) && ok
    ok = texture_expect("sw-17x13-rgba-rgba", 17u32, 13u32, GpuPipelineSelection.Software,
                        GpuTextureFormat.Rgba8Unorm, GpuTextureFormat.Rgba8Unorm) && ok
    ok = texture_expect("sw-33x7-bgra-rgba", 33u32, 7u32, GpuPipelineSelection.Software,
                        GpuTextureFormat.Bgra8Unorm, GpuTextureFormat.Rgba8Unorm) && ok
    ok = texture_expect("sw-19x11-rgba-bgra", 19u32, 11u32, GpuPipelineSelection.Software,
                        GpuTextureFormat.Rgba8Unorm, GpuTextureFormat.Bgra8Unorm) && ok

    // Real headless swapchain present of the sampled frame.
    ok = texture_headless("hw-headless-37x23", 37u32, 23u32,
                          GpuPipelineSelection.Hardware, 1u32) && ok
    ok = texture_headless("hw-headless-37x23-x3", 37u32, 23u32,
                          GpuPipelineSelection.Hardware, 3u32) && ok
    ok = texture_headless("sw-headless-37x23", 37u32, 23u32,
                          GpuPipelineSelection.Software, 1u32) && ok

    // Capability call uses the same real texture path at 16x16.
    var cap = texture_capabilities(GpuPipelineSelection.Auto, false)
    print_texture("capability", &cap, 0xFFFFFFFFu32)
    if(cap.status == GpuTextureStatus.NoDevice) {
        unsafe { printf("gpu texture capability BLOCKED no Vulkan device\n") }
    } else {
        ok = chk("texture-capability-ok", cap.ok() &&
                                         cap.width == 16u32 && cap.height == 16u32) && ok
        ok = chk("texture-available", texture_available(GpuPipelineSelection.Auto, false)) && ok
    }

    // Real production UI frame -> CPU RGBA8 -> Vulkan upload/sample/readback.
    ok = texture_ui_frame() && ok
    ok = texture_typed_failures() && ok
    ok = texture_window_opt_in() && ok

    ok = chk("texture-not-renderer", !ui_gpu::probe().renderer_implemented) && ok
    return ok
}

// ── P3.11i real Vulkan scene compositor ────────────────────────────────────

union SceneTestF32Bits {
    var f : float
    var u : u32
}

func scene_test_nan() : float {
    var b = zeroed:unsafe<SceneTestF32Bits>()
    unsafe { b.u = 0x7FC00000u32 }
    return unsafe(b.f)
}

func scene_test_rect_eq(a : Rect, b : Rect) : bool {
    return a.x == b.x && a.y == b.y && a.w == b.w && a.h == b.h
}

func scene_test_handle_nonzero(h : ImageHandle) : bool {
    return h.index() != 0u32 || h.generation() != 0u32
}

func scene_clone_desc(src : &GpuSceneDesc) : GpuSceneDesc {
    var d = GpuSceneDesc.make(src.width, src.height)
    d.scale = src.scale
    d.clear = src.clear
    d.selection = src.selection
    d.device_index = src.device_index
    d.allow_software = src.allow_software
    d.format = src.format
    d.atlas_page = src.atlas_page
    d.atlas_width = src.atlas_width
    d.atlas_height = src.atlas_height
    d.source_id = src.source_id
    d.source_width = src.source_width
    d.source_height = src.source_height
    d.source_channels = src.source_channels
    d.inject_bad_vertex_buffer = src.inject_bad_vertex_buffer
    d.inject_bad_index_buffer = src.inject_bad_index_buffer
    d.inject_bad_shader = src.inject_bad_shader
    d.inject_bad_pipeline = src.inject_bad_pipeline
    d.inject_bad_draw = src.inject_bad_draw
    d.inject_bad_readback = src.inject_bad_readback
    d.inject_bad_sampler = src.inject_bad_sampler
    d.inject_bad_descriptor = src.inject_bad_descriptor
    d.inject_bad_atlas_upload = src.inject_bad_atlas_upload
    d.inject_bad_source_upload = src.inject_bad_source_upload
    d.loader_path = src.loader_path.copy()
    return d
}

func scene_round_u32(v : float) : u32 {
    if(v <= 0.0f) { return 0u32 }
    return (v + 0.5f) as u32
}

func scene_entry_from_op(op : &GpuSceneOp, pw : u32, ph : u32) : ui_internal::GlyphAtlasEntry {
    var w = scene_round_u32((op.u1 - op.u0) * (pw as float))
    var h = scene_round_u32((op.v1 - op.v0) * (ph as float))
    var x = scene_round_u32(op.u0 * (pw as float))
    var y = scene_round_u32(op.v0 * (ph as float))
    return ui_internal::GlyphAtlasEntry {
        font_hash : 0u64, glyph_id : 0u16, size_q : 0u32, subpixel_q : 0u8,
        page : op.page, x : x, y : y, width : w, height : h,
        bearing_x : 0.0f, bearing_y : 0.0f, advance : 0.0f,
        placeholder : false, outline_kind : 1u8
    }
}

func scene_text_command(gs : u32, clip : Rect, has_clip : bool,
                        tr : Transform2D) : ui_internal::DisplayCommand {
    return ui_internal::DisplayCommand {
        kind : ui_internal::DisplayCommandKind.Text, rect : Rect.zero(),
        p0 : Point.zero(), p1 : Point.zero(), radius : 0.0f, width : 0.0f,
        opacity : 1.0f, color : Color.rgba(255u8, 255u8, 255u8, 255u8),
        transform : tr, clip : clip, has_clip : has_clip, text : "",
        text_style : quad_default_text_style(), baseline : 0.0f, layer : 0u8,
        z : 0i32, path_index : 0u32, has_path_gradient : false,
        text_transformed : true, stroke_cap : 0u8, stroke_join : 0u8,
        gradient_index : 0u32, image : ImageHandle.zero(),
        image_fit : ImageFit.Fill, image_filter : ImageFilter.Nearest,
        nine_slice : NineSlice.none(), icon : IconId.zero(),
        glyph_start : gs, glyph_count : 1u32
    }
}

// Real CPU reference: one DisplayList in scene order, rasterized by the real
// Rasterizer/ColorBuffer. Rects/images use scaled device-space commands;
// glyphs use the real atlas page and a Scale(scale) text transform so 1x/2x
// sampling matches the GPU vertex/UV mapping. `crop_handle` handles one image
// op whose src rect names a registered source-pixel crop.
func scene_cpu_reference(ops : &[GpuSceneOp], atlas : *mut ui_internal::GlyphAtlas,
                         image_handle : ImageHandle, crop_handle : ImageHandle,
                         crop_src : Rect, source_w : u32, source_h : u32,
                         pw : u32, ph : u32, w : u32, h : u32,
                         scale : float, clear : Color) : ui_internal::ColorBuffer {
    var buf = ui_internal::ColorBuffer.new(w, h)
    unsafe(ui_internal::raster_fill(&raw mut buf, clear))
    var ds = ui_internal::DisplayState.new((ops.size() as u32) + 8u32)
    var tr = Transform2D.scale(scale, scale)
    var i : size_t = 0u
    while(i < ops.size()) {
        var op = unsafe(ops.data()[i])
        if(op.kind == GpuSceneOpKind.Rect) {
            var dst = Rect.new(op.dst.x * scale, op.dst.y * scale,
                               op.dst.w * scale, op.dst.h * scale)
            ds.list.commands.push(quad_rect_command(dst, op.color, op.opacity,
                                                    Transform2D.identity(),
                                                    op.clip, op.has_clip))
        } else if(op.kind == GpuSceneOpKind.Image) {
            var handle = image_handle
            if(scene_test_handle_nonzero(crop_handle) &&
               scene_test_rect_eq(op.src, crop_src)) {
                handle = crop_handle
            }
            var dst = Rect.new(op.dst.x * scale, op.dst.y * scale,
                               op.dst.w * scale, op.dst.h * scale)
            ds.list.commands.push(image_command(handle, dst, ImageFit.Fill,
                                                op.filter, op.opacity,
                                                op.clip, op.has_clip))
        } else if(op.kind == GpuSceneOpKind.Glyph) {
            var entry = scene_entry_from_op(&op, pw, ph)
            var gs = ds.list.glyphs.size() as u32
            ds.list.glyphs.push(ui_internal::GlyphQuad {
                entry : entry, x : op.dst.x, y : op.dst.y, color : op.color,
                opacity : op.opacity, u0 : op.u0, v0 : op.v0, u1 : op.u1,
                v1 : op.v1, outcome : 1u8, span : 0u32, link : string_view(""),
                decoration : 0u8, background : Color.rgba(0u8, 0u8, 0u8, 0u8),
                baseline : 0.0f, line_top : 0.0f, line_height : 0.0f,
                font_size : 0.0f, pen_x : 0.0f, advance : 0.0f
            })
            ds.list.commands.push(scene_text_command(gs, op.clip, op.has_clip, tr))
        }
        i = i + 1u
    }
    var raster = unsafe(ui_internal::Rasterizer.new_with_atlas(&raw mut buf, atlas))
    var _stats = raster.render_tile(&ds.list,
        Rect.new(0.0f, 0.0f, w as float, h as float), false)
    return buf
}

func scene_print(label : *char, img : &GpuSceneResult, diff : u32, chans : u32,
                 over : u32, maxd : u32) {
    var sw : int = 0
    if(img.software) { sw = 1 }
    unsafe {
        printf("gpu scene %s status=%d device='%s' software=%d format=%d extent=%ux%u scale=%.2f ops=%u[r=%u,g=%u,i=%u] prep=%u sub=%u skip=%u clip=%u clipOps=%u rectDrawn=%u glyphDrawn=%u imageDrawn=%u verts=%u idx=%u draws=%u pipelines=%u descSets=%u bindings=%u atlas=%u/%ux%u/%uB src=%u/%ux%u/%uch in=%u up=%u spv=r%u/%08x+r%u/%08x g%u/%08x+g%u/%08x i%u/%08x+i%u/%08x push=%u init=%lluus draw=%lluus readback=%lluus total=%lluus diff=%u chans=%u over=%u max=%u msg='%s'\n",
               label, img.status as int, img.device_name.data(), sw,
               img.format as int, img.width as int, img.height as int,
               img.scale, img.ops_total as int, img.rect_ops as int,
               img.glyph_ops as int, img.image_ops as int,
               img.ops_prepared as int, img.ops_submitted as int,
               img.ops_skipped as int, img.ops_clipped as int,
               img.ops_with_clip as int, img.rect_submitted as int,
               img.glyph_submitted as int, img.image_submitted as int,
               img.vertex_count as int, img.index_count as int,
               img.draw_calls as int, img.pipeline_count as int,
               img.descriptor_sets as int, img.sampler_bindings as int,
               img.atlas_page as int, img.atlas_width as int,
               img.atlas_height as int, img.atlas_bytes_uploaded as int,
               img.source_id as int, img.source_width as int,
               img.source_height as int, img.source_channels as int,
               img.source_bytes_input as int, img.source_bytes_uploaded as int,
               img.rect_vert_bytes as int, img.rect_vert_hash,
               img.rect_frag_bytes as int, img.rect_frag_hash,
               img.glyph_vert_bytes as int, img.glyph_vert_hash,
               img.glyph_frag_bytes as int, img.glyph_frag_hash,
               img.image_vert_bytes as int, img.image_vert_hash,
               img.image_frag_bytes as int, img.image_frag_hash,
               img.pipeline_layout_push_bytes as int,
               img.init_micros, img.draw_micros, img.readback_micros,
               img.total_micros, diff as int, chans as int, over as int,
               maxd as int, img.message.data())
        fflush(null)
    }
}

func scene_parity(name : *char, gpu : &GpuSceneResult,
                  cpu : &ui_internal::ColorBuffer, tolerance : u32,
                  exact : bool) : bool {
    var bytes = cpu.pixels.as_span()
    var diff = gpu.differing_bytes(bytes)
    var chans = gpu.differing_channels(bytes)
    var over = gpu.channels_over_tolerance(bytes, tolerance)
    var maxd = gpu.max_channel_delta(bytes)
    scene_print(name, gpu, diff, chans, over, maxd)
    if(diff != 0u32 && diff != 0xFFFFFFFFu32) {
        var gb = gpu.pixels.as_span()
        var cb = cpu.pixels.as_span()
        var n : size_t = 0u
        var lim = cb.size()
        if(gb.size() < lim) { lim = gb.size() }
        while(n < lim) {
            if(unsafe(gb.data()[n]) != unsafe(cb.data()[n])) { break }
            n = n + 1u
        }
        if(n < lim) {
            var px = (n / 4u) as u32
            var ch = (n % 4u) as u32
            var gx = px % cpu.width
            var gy = px / cpu.width
            var gc = gpu.rgba_at(gx, gy)
            var cc = ui_internal::raster_pixel(cpu, gx, gy)
            unsafe {
                printf("gpu scene %s first-diff byte=%u pixel=%u,%u ch=%u gpu=%u,%u,%u,%u cpu=%u,%u,%u,%u\n",
                       name, n as int, gx as int, gy as int, ch as int,
                       gc.r as int, gc.g as int, gc.b as int, gc.a as int,
                       cc.r as int, cc.g as int, cc.b as int, cc.a as int)
            }
        }
        if(over > 0u32) {
            var best : u32 = 0u32
            var bx : u32 = 0u32
            var by : u32 = 0u32
            var bch : u32 = 0u32
            var yy = 0u32
            while(yy < cpu.height) {
                var xx = 0u32
                while(xx < cpu.width) {
                    var gp = gpu.rgba_at(xx, yy)
                    var cp = ui_internal::raster_pixel(cpu, xx, yy)
                    var vals_g = [gp.r, gp.g, gp.b, gp.a]
                    var vals_c = [cp.r, cp.g, cp.b, cp.a]
                    var k = 0u32
                    while(k < 4u32) {
                        var a = vals_g[k] as i32
                        var b = vals_c[k] as i32
                        var d = a - b
                        if(d < 0i32) { d = 0i32 - d }
                        var du = d as u32
                        if(du > best) { best = du; bx = xx; by = yy; bch = k }
                        k = k + 1u32
                    }
                    xx = xx + 1u32
                }
                yy = yy + 1u32
            }
            var gp = gpu.rgba_at(bx, by)
            var cp = ui_internal::raster_pixel(cpu, bx, by)
            unsafe {
                printf("gpu scene %s max-diff=%u pixel=%u,%u ch=%u gpu=%u,%u,%u,%u cpu=%u,%u,%u,%u\n",
                       name, best as int, bx as int, by as int, bch as int,
                       gp.r as int, gp.g as int, gp.b as int, gp.a as int,
                       cp.r as int, cp.g as int, cp.b as int, cp.a as int)
            }
        }
    }
    var ok = true
    ok = chk(name, gpu.ok()) && ok
    if(!gpu.ok()) { return false }
    ok = chk("scene-extent", gpu.width == cpu.width && gpu.height == cpu.height) && ok
    ok = chk("scene-bytes", gpu.bytes == cpu.width * cpu.height * 4u32 &&
                            gpu.pixels.size() == (gpu.bytes as usize)) && ok
    ok = chk("scene-rect-shader", gpu.rect_vert_bytes == QUAD_VERT_BYTES &&
                                   gpu.rect_frag_bytes == QUAD_FRAG_BYTES &&
                                   gpu.rect_vert_hash == QUAD_VERT_FNV &&
                                   gpu.rect_frag_hash == QUAD_FRAG_FNV) && ok
    ok = chk("scene-glyph-shader", gpu.glyph_vert_bytes == GLYPH_VERT_BYTES &&
                                    gpu.glyph_frag_bytes == GLYPH_FRAG_BYTES &&
                                    gpu.glyph_vert_hash == GLYPH_VERT_FNV &&
                                    gpu.glyph_frag_hash == GLYPH_FRAG_FNV) && ok
    ok = chk("scene-image-shader", gpu.image_vert_bytes == IMAGE_VERT_BYTES &&
                                    gpu.image_frag_bytes == IMAGE_FRAG_BYTES &&
                                    gpu.image_vert_hash == IMAGE_VERT_FNV &&
                                    gpu.image_frag_hash == IMAGE_FRAG_FNV) && ok
    ok = chk("scene-layout", gpu.pipeline_layout_push_bytes == 16u32) && ok
    ok = chk("scene-timing", gpu.total_micros >= gpu.init_micros) && ok
    if(exact) {
        ok = chk("scene-exact", diff == 0u32) && ok
    } else {
        ok = chk("scene-tolerance", tolerance <= 1u32 && over == 0u32 &&
                                     maxd <= tolerance) && ok
    }
    return ok
}

func scene_run_selection(label : *char, base : &GpuSceneDesc,
                         atlas_pixels : &[u8], source : &[u8],
                         ops : &[GpuSceneOp], cpu : &ui_internal::ColorBuffer,
                         selection : GpuPipelineSelection, tolerance : u32,
                         exact : bool) : bool {
    var desc = scene_clone_desc(base)
    desc.selection = selection
    var img = scene_draw(&desc, atlas_pixels, source, ops)
    if(img.status == GpuSceneStatus.NoDevice) {
        unsafe { printf("gpu scene %s BLOCKED no Vulkan device\n", label) }
        return true
    }
    return scene_parity(label, &img, cpu, tolerance, exact)
}

func scene_save_png(img : &GpuSceneResult, path_text : string_view) {
    if(!img.ok()) { return }
    var made = image::Image.new_rgba(img.width as int, img.height as int)
    if(made is Result.Err) { return }
    var Ok(im) = made else return
    var dst = im.pixels_mut()
    if(dst.size() < img.pixels.size()) { return }
    unsafe { memcpy(dst.data() as *mut void, img.pixels.data() as *mut void, img.pixels.size()) }
    var p = path::PathBuf.from(path_text)
    var _saved = im.save(&p.as_path())
}

func scene_glyph_op_entry(e : &ui_internal::GlyphAtlasEntry, x : float, y : float,
                          color : Color, opacity : float, pw : u32, ph : u32) : GpuSceneOp {
    var psw = pw as float
    var psh = ph as float
    return GpuSceneOp.glyph(
        Rect.new(x, y, e.width as float, e.height as float), color,
        (e.x as float) / psw, (e.y as float) / psh,
        ((e.x + e.width) as float) / psw,
        ((e.y + e.height) as float) / psh, opacity, e.page)
}

func scene_synthetic_matrix() : bool {
    var ok = true
    var font_result = font::Font.from_path(&path::PathBuf.from(glyph_asset_font()).as_path())
    if(font_result is Result.Err) {
        unsafe { printf("gpu scene synthetic BLOCKED missing LiberationSans\n") }
        return true
    }
    var Ok(font_value) = font_result else return false
    var atlas = ui_internal::GlyphAtlas.new(1u32, 1024u32)
    var gid_a = font_value.glyph(0x41u32)
    if(gid_a is Result.Err) { unsafe { printf("gpu scene synthetic FAIL glyph A\n") }; return false }
    var Ok(ga) = gid_a else return false
    var ea_res = unsafe(ui_internal::glyph_atlas_get(&raw mut atlas, &font_value, 0x51u64, ga, 32.0f, 0u8))
    if(ea_res is Result.Err) { unsafe { printf("gpu scene synthetic FAIL atlas A\n") }; return false }
    var Ok(entry_a) = ea_res else return false
    var gid_g = font_value.glyph(0x67u32)
    if(gid_g is Result.Err) { unsafe { printf("gpu scene synthetic FAIL glyph g\n") }; return false }
    var Ok(gg) = gid_g else return false
    var eg_res = unsafe(ui_internal::glyph_atlas_get(&raw mut atlas, &font_value, 0x51u64, gg, 24.0f, 0u8))
    if(eg_res is Result.Err) { unsafe { printf("gpu scene synthetic FAIL atlas g\n") }; return false }
    var Ok(entry_g) = eg_res else return false
    var page_size = atlas.page_pixel_size()
    var pv = atlas.page_view(0u32)
    if(pv is Option.None) { unsafe { printf("gpu scene synthetic FAIL no atlas page\n") }; return false }
    var Some(page) = pv else return false
    if(page_size < 64u32) { return false }

    // Main synthetic source (opaque RGBA).
    var source = image_synth_rgba(32u32, 24u32, 255u8)
    var handle_opt = image_register(source.as_span(), 32u32, 24u32)
    if(handle_opt is Option.None) { return false }
    var Some(handle) = handle_opt else return false

    // Ordered overlapping rect -> image -> glyph (and later swapped order).
    var ops = vector<GpuSceneOp>()
    ops.push(GpuSceneOp.rect(Rect.new(4.0f, 4.0f, 48.0f, 36.0f),
                             Color.rgba(52u8, 96u8, 168u8, 255u8)))
    ops.push(GpuSceneOp.image(Rect.new(14.0f, 8.0f, 32.0f, 24.0f),
                              Rect.new(0.0f, 0.0f, 32.0f, 24.0f),
                              1.0f, ImageFilter.Nearest, 0u32))
    ops.push(scene_glyph_op_entry(&entry_a, 34.0f, 20.0f,
                                  Color.rgba(250u8, 236u8, 120u8, 255u8),
                                  1.0f, page_size, page_size))

    var base = GpuSceneDesc.make(64u32, 48u32)
    base.clear = Color.rgba(18u8, 22u8, 30u8, 255u8)
    base.atlas_page = 0u32
    base.atlas_width = page_size
    base.atlas_height = page_size
    base.source_id = 0u32
    base.source_width = 32u32
    base.source_height = 24u32
    base.source_channels = 4u32

    var cpu = scene_cpu_reference(ops.as_span(), &raw mut atlas, handle,
                                  ImageHandle.zero(), Rect.zero(),
                                  32u32, 24u32, page_size, page_size,
                                  64u32, 48u32, 1.0f, base.clear)
    ok = scene_run_selection("synthetic-order-hw", &base, page, source.as_span(),
                             ops.as_span(), &cpu, GpuPipelineSelection.Hardware,
                             1u32, false) && ok
    ok = scene_run_selection("synthetic-order-sw", &base, page, source.as_span(),
                             ops.as_span(), &cpu, GpuPipelineSelection.Software,
                             1u32, false) && ok

    // Reversed order must match the reversed CPU sequence and differ from the
    // forward scene (proves draw order is preserved, not just set membership).
    var rev = vector<GpuSceneOp>()
    rev.push(unsafe(ops.get_ptr(2u)[0]))
    rev.push(unsafe(ops.get_ptr(1u)[0]))
    rev.push(unsafe(ops.get_ptr(0u)[0]))
    var rev_cpu = scene_cpu_reference(rev.as_span(), &raw mut atlas, handle,
                                      ImageHandle.zero(), Rect.zero(),
                                      32u32, 24u32, page_size, page_size,
                                      64u32, 48u32, 1.0f, base.clear)
    var rev_hw = scene_draw(&base, page, source.as_span(), rev.as_span())
    ok = scene_parity("synthetic-reversed", &rev_hw, &rev_cpu, 1u32, false) && ok
    var fwd_hw = scene_draw(&base, page, source.as_span(), ops.as_span())
    ok = chk("scene-order-matters", fwd_hw.ok() && rev_hw.ok() &&
                                    fwd_hw.differing_bytes(rev_hw.pixels.as_span()) != 0u32 &&
                                    fwd_hw.differing_bytes(rev_hw.pixels.as_span()) != 0xFFFFFFFFu32) && ok

    // Alpha/opacity + per-op clips on rect and glyph, BGRA8 target. Each
    // translucent op sits over the opaque background in its own region so the
    // CPU integer div-255 vs GPU float parity stays within one UNORM step.
    var alpha_ops = vector<GpuSceneOp>()
    alpha_ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 64.0f, 48.0f),
                                   Color.rgba(40u8, 54u8, 72u8, 255u8)))
    var clip_rect = Rect.new(8.0f, 6.0f, 14.0f, 10.0f)
    var r_clip = GpuSceneOp.rect(Rect.new(4.0f, 4.0f, 24.0f, 16.0f),
                                 Color.rgba(232u8, 84u8, 64u8, 160u8), 0.5f)
    r_clip.with_clip(clip_rect)
    alpha_ops.push(r_clip)
    var g_clip = scene_glyph_op_entry(&entry_g, 10.0f, 26.0f,
                                      Color.rgba(246u8, 226u8, 90u8, 255u8),
                                      1.0f, page_size, page_size)
    g_clip.with_clip(Rect.new(8.0f, 24.0f, 28.0f, 20.0f))
    alpha_ops.push(g_clip)
    alpha_ops.push(GpuSceneOp.image(Rect.new(32.0f, 0.0f, 32.0f, 24.0f),
                                    Rect.new(0.0f, 0.0f, 32.0f, 24.0f),
                                    0.5f, ImageFilter.Nearest, 0u32))
    var alpha_cpu = scene_cpu_reference(alpha_ops.as_span(), &raw mut atlas,
                                        handle, ImageHandle.zero(), Rect.zero(),
                                        32u32, 24u32, page_size, page_size,
                                        64u32, 48u32, 1.0f, base.clear)
    ok = scene_run_selection("synthetic-alpha-clip-hw", &base, page, source.as_span(),
                             alpha_ops.as_span(), &alpha_cpu,
                             GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = scene_run_selection("synthetic-alpha-clip-sw", &base, page, source.as_span(),
                             alpha_ops.as_span(), &alpha_cpu,
                             GpuPipelineSelection.Software, 1u32, false) && ok
    var bgra = scene_clone_desc(&base)
    bgra.format = GpuPipelineFormat.Bgra8Unorm
    var bgra_hw = scene_draw(&bgra, page, source.as_span(), alpha_ops.as_span())
    ok = scene_parity("synthetic-bgra8", &bgra_hw, &alpha_cpu, 1u32, false) && ok

    // 2x scale of the same logical scene: target doubles to 128x96.
    var scale2 = scene_clone_desc(&base)
    scale2.width = 128u32
    scale2.height = 96u32
    scale2.scale = 2.0f
    var s2_cpu = scene_cpu_reference(alpha_ops.as_span(), &raw mut atlas,
                                     handle, ImageHandle.zero(), Rect.zero(),
                                     32u32, 24u32, page_size, page_size,
                                     128u32, 96u32, 2.0f, base.clear)
    ok = scene_run_selection("synthetic-2x-hw", &scale2, page, source.as_span(),
                             alpha_ops.as_span(), &s2_cpu,
                             GpuPipelineSelection.Hardware, 1u32, false) && ok
    ok = scene_run_selection("synthetic-2x-sw", &scale2, page, source.as_span(),
                             alpha_ops.as_span(), &s2_cpu,
                             GpuPipelineSelection.Software, 1u32, false) && ok

    // Non-zero source-pixel UV rect: GPU samples (8,6,24,18) from a 40x30 source
    // while the CPU draws the identical cropped bytes from its own handle.
    var crop_src_bytes = image_synth_rgba(40u32, 30u32, 255u8)
    var crop_rect = Rect.new(8.0f, 6.0f, 24.0f, 18.0f)
    var crop_bytes = image_crop_rgba(crop_src_bytes.as_span(), 40u32, 8u32, 6u32, 24u32, 18u32)
    var crop_handle_opt = image_register(crop_bytes.as_span(), 24u32, 18u32)
    if(crop_handle_opt is Option.None) { return false }
    var Some(crop_handle) = crop_handle_opt else return false
    var crop_ops = vector<GpuSceneOp>()
    crop_ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 32.0f, 26.0f),
                                  Color.rgba(12u8, 16u8, 24u8, 255u8)))
    crop_ops.push(GpuSceneOp.image(Rect.new(4.0f, 4.0f, 24.0f, 18.0f),
                                   crop_rect, 1.0f, ImageFilter.Nearest, 0u32))
    var crop_desc = GpuSceneDesc.make(32u32, 26u32)
    crop_desc.clear = Color.rgba(12u8, 16u8, 24u8, 255u8)
    crop_desc.source_id = 0u32
    crop_desc.source_width = 40u32
    crop_desc.source_height = 30u32
    crop_desc.source_channels = 4u32
    var crop_cpu = scene_cpu_reference(crop_ops.as_span(), &raw mut atlas,
                                       handle, crop_handle, crop_rect,
                                       40u32, 30u32, page_size, page_size,
                                       32u32, 26u32, 1.0f, crop_desc.clear)
    ok = scene_run_selection("synthetic-uv-crop-hw", &crop_desc, page,
                             crop_src_bytes.as_span(), crop_ops.as_span(),
                             &crop_cpu, GpuPipelineSelection.Hardware,
                             0u32, true) && ok
    ok = scene_run_selection("synthetic-uv-crop-sw", &crop_desc, page,
                             crop_src_bytes.as_span(), crop_ops.as_span(),
                             &crop_cpu, GpuPipelineSelection.Software,
                             0u32, true) && ok

    // Bilinear opaque image+rect order (no glyph): exact same CPU image path
    // is tolerance <=1, not an exact claim.
    var smooth_src = image_smooth_rgba(17u32, 13u32, 255u8)
    var smooth_opt = image_register(smooth_src.as_span(), 17u32, 13u32)
    if(smooth_opt is Option.None) { return false }
    var Some(smooth_handle) = smooth_opt else return false
    var bilinear_ops = vector<GpuSceneOp>()
    bilinear_ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 34.0f, 26.0f),
                                      Color.rgba(20u8, 24u8, 32u8, 255u8)))
    bilinear_ops.push(GpuSceneOp.image(Rect.new(0.0f, 0.0f, 34.0f, 26.0f),
                                       Rect.new(0.0f, 0.0f, 17.0f, 13.0f),
                                       1.0f, ImageFilter.Bilinear, 0u32))
    var bilinear_desc = GpuSceneDesc.make(68u32, 52u32)
    bilinear_desc.clear = Color.rgba(20u8, 24u8, 32u8, 255u8)
    bilinear_desc.source_id = 0u32
    bilinear_desc.source_width = 17u32
    bilinear_desc.source_height = 13u32
    bilinear_desc.source_channels = 4u32
    bilinear_desc.scale = 2.0f
    var bilinear_cpu = scene_cpu_reference(bilinear_ops.as_span(), &raw mut atlas,
                                           smooth_handle, ImageHandle.zero(),
                                           Rect.zero(), 17u32, 13u32,
                                           page_size, page_size,
                                           68u32, 52u32, 2.0f, bilinear_desc.clear)
    ok = scene_run_selection("synthetic-bilinear-hw", &bilinear_desc, page,
                             smooth_src.as_span(), bilinear_ops.as_span(),
                             &bilinear_cpu, GpuPipelineSelection.Hardware,
                             1u32, false) && ok
    ok = scene_run_selection("synthetic-bilinear-sw", &bilinear_desc, page,
                             smooth_src.as_span(), bilinear_ops.as_span(),
                             &bilinear_cpu, GpuPipelineSelection.Software,
                             1u32, false) && ok

    // Rect-only opaque overlapping order is exact.
    var exact_ops = vector<GpuSceneOp>()
    exact_ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 32.0f, 24.0f),
                                   Color.rgba(30u8, 40u8, 50u8, 255u8)))
    exact_ops.push(GpuSceneOp.rect(Rect.new(6.0f, 4.0f, 18.0f, 14.0f),
                                   Color.rgba(210u8, 64u8, 72u8, 255u8)))
    exact_ops.push(GpuSceneOp.rect(Rect.new(14.0f, 10.0f, 14.0f, 10.0f),
                                   Color.rgba(64u8, 196u8, 110u8, 255u8)))
    var exact_desc = GpuSceneDesc.make(32u32, 24u32)
    exact_desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    var exact_cpu = scene_cpu_reference(exact_ops.as_span(), &raw mut atlas,
                                        ImageHandle.zero(), ImageHandle.zero(),
                                        Rect.zero(), 1u32, 1u32, page_size,
                                        page_size, 32u32, 24u32, 1.0f,
                                        exact_desc.clear)
    var empty_bytes = vector<u8>()
    ok = scene_run_selection("synthetic-opaque-rect-hw", &exact_desc,
                             empty_bytes.as_span(), empty_bytes.as_span(),
                             exact_ops.as_span(), &exact_cpu,
                             GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = scene_run_selection("synthetic-opaque-rect-sw", &exact_desc,
                             empty_bytes.as_span(), empty_bytes.as_span(),
                             exact_ops.as_span(), &exact_cpu,
                             GpuPipelineSelection.Software, 0u32, true) && ok
    return ok
}

func scene_save_production_png(cpu : &ui_internal::ColorBuffer,
                               gpu : &GpuSceneResult) {
    var build_dir = path::PathBuf.from("lang/tests/ui/build")
    var _mk = fs::create_dir_all(&build_dir.as_path())
    var cpu_png = path::PathBuf.from("lang/tests/ui/build/p3.11i-scene-cpu.png")
    var saved = ui_internal::raster_save_png(cpu, &cpu_png.as_path())
    var _ok_saved = saved
    scene_save_png(gpu, "lang/tests/ui/build/p3.11i-scene-gpu.png")
}

func scene_production_state(crop_handle : ImageHandle) : ui_internal::DisplayState {
    var set = ui_internal::text_font_set_new()
    var _f = unsafe(ui_internal::text_font_set_add_path(&raw mut set, glyph_asset_font()))
    var ctx = unsafe(ui_internal::text_context_from_set(&raw mut set))
    var b = ui_internal::new_view_builder(96u32, 420.0f, 220.0f)
    var root = ui_internal::view_root(&b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var page = b.column(key("p311i_page"), Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.MD).gap(Space.SM).background(ColorToken.Surface))
    b.child(root, page)
    var title = b.text(key("p311i_title"), "GPU scene compositor",
                       Style.new().height(Dim.Px(30.0f)).text(TextRole.H2).foreground(ColorToken.OnSurface))
    b.child(page, title)
    var body = b.text(key("p311i_body"), "One render pass: rects + glyphs + image",
                      Style.new().height(Dim.Px(20.0f)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted))
    b.child(page, body)
    var panel = b.row(key("p311i_panel"), Style.new().width(Dim.Fill()).height(Dim.Px(20.0f)).gap(Space.SM).background(ColorToken.SurfaceRaised))
    b.child(page, panel)
    var lc = ui_internal::new_layout_context(ctx, 420.0f, 220.0f)
    var ls = ui_internal::new_layout_state(96u32)
    var _l = ui_internal::layout_run(&mut ls, &b, &lc, &Theme.light())
    var ds = ui_internal::DisplayState.new(96u32)
    var _n = ui_internal::display_build(&mut ds, &b, &ls, &Theme.light(), &lc.text, Size.new(420.0f, 220.0f))
    var theme = Theme.light()
    var p = unsafe(ui_internal::new_painter(&raw mut ds.list, &raw mut theme, Size.new(420.0f, 220.0f)))
    p.image_ex(crop_handle, Rect.new(24.0f, 132.0f, 300.0f, 80.0f),
               ImageFit.Fill, ImageFilter.Nearest, NineSlice.none())
    return ds
}

func scene_production_scene() : bool {
    var ok = true
    var state = ui_images::image("lang/tests/ui/fixtures/images/images_light_1x.png")
    if(state is ImageState.Failed) {
        unsafe { printf("gpu scene production FAIL load real image\n") }
        return false
    }
    var Ready(handle) = state else return false
    var info = ui_internal::image_store_info(handle)
    if(!info.valid || info.width != 600u32 || info.height != 80u32 ||
       info.channels != 4u32) {
        unsafe { printf("gpu scene production FAIL image info %ux%u ch=%u\n",
                        info.width as int, info.height as int, info.channels as int) }
        return false
    }
    var real = vector<u8>()
    real.resize((info.width as usize) * (info.height as usize) * (info.channels as usize))
    unsafe { memcpy(real.mutable_data() as *mut void, info.pixels as *mut void, real.size()) }
    var crop = image_crop_rgba(real.as_span(), info.width, 0u32, 0u32, 300u32, 80u32)
    var crop_opt = image_register(crop.as_span(), 300u32, 80u32)
    if(crop_opt is Option.None) {
        unsafe { printf("gpu scene production FAIL register real crop\n") }
        return false
    }
    var Some(crop_handle) = crop_opt else return false
    var crop_info = ui_internal::image_store_info(crop_handle)
    if(!crop_info.valid || crop_info.width != 300u32 || crop_info.height != 80u32) {
        return false
    }

    var ds = scene_production_state(crop_handle)
    var page_index = 0u32
    var gi : size_t = 0u
    unsafe {
        while(gi < ds.list.glyphs.size()) {
            var q = ds.list.glyphs.get_ptr(gi)[0]
            if(q.entry.page != page_index) {
                unsafe { printf("gpu scene production BLOCKED multi-page atlas\n") }
                return true
            }
            gi = gi + 1u
        }
    }
    var page_size = ds.atlas.page_pixel_size()
    var pv = ds.atlas.page_view(page_index)
    if(pv is Option.None) {
        unsafe { printf("gpu scene production BLOCKED missing atlas page\n") }
        return true
    }
    var Some(page) = pv else return false

    var cpu = ui_internal::ColorBuffer.new(420u32, 220u32)
    var raster = unsafe(ui_internal::Rasterizer.new_with_atlas(&raw mut cpu, &raw mut ds.atlas))
    var stats = raster.render(&ds.list)
    if(stats.drawn == 0u32) {
        unsafe { printf("gpu scene production FAIL cpu drew=0\n") }
        return false
    }

    var ops = vector<GpuSceneOp>()
    var display_commands = 0u32
    var unsupported = 0u32
    var ci : size_t = 0u
    unsafe {
        while(ci < ds.list.commands.size()) {
            var c = ds.list.commands.get_ptr(ci)[0]
            display_commands = display_commands + 1u32
            if(c.kind == ui_internal::DisplayCommandKind.Rect) {
                var op = GpuSceneOp.rect(c.rect, c.color, c.opacity)
                if(c.has_clip) { op.with_clip(c.clip) }
                ops.push(op)
            } else if(c.kind == ui_internal::DisplayCommandKind.Image) {
                var q = GpuImageQuad.from_display_command(&c, crop_info, 0u32)
                if(q is Option.None) {
                    unsafe { printf("gpu scene production FAIL unsupported image cmd\n") }
                    return false
                }
                var Some(qq) = q else return false
                var op = GpuSceneOp.image_quad(&qq)
                if(c.has_clip) { op.with_clip(c.clip) }
                ops.push(op)
            } else if(c.kind == ui_internal::DisplayCommandKind.Text) {
                var start = c.glyph_start
                var end = c.glyph_start + c.glyph_count
                if(end > ds.list.glyphs.size() as u32) { end = ds.list.glyphs.size() as u32 }
                var gj = start
                while(gj < end) {
                    var q = ds.list.glyphs.get_ptr(gj as size_t)[0]
                    var op = GpuSceneOp.glyph_quad(&q)
                    if(c.has_clip) { op.with_clip(c.clip) }
                    ops.push(op)
                    gj = gj + 1u32
                }
            } else if(c.kind == ui_internal::DisplayCommandKind.ClipPush ||
                      c.kind == ui_internal::DisplayCommandKind.ClipPop) {
                // Structural clip brackets are ignored by Rasterizer.draw_command;
                // each drawable command already carries its own clip/has_clip.
            } else {
                unsupported = unsupported + 1u32
            }
            ci = ci + 1u
        }
    }
    if(unsupported != 0u32 || ops.size() == 0u) {
        unsafe { printf("gpu scene production FAIL unsupported=%u ops=%u cmds=%u\n",
                        unsupported as int, ops.size() as int, display_commands as int) }
        return false
    }

    var desc = GpuSceneDesc.make(420u32, 220u32)
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 0u8)
    desc.atlas_page = page_index
    desc.atlas_width = page_size
    desc.atlas_height = page_size
    desc.source_id = 0u32
    desc.source_width = crop_info.width
    desc.source_height = crop_info.height
    desc.source_channels = crop_info.channels

    var hw = scene_clone_desc(&desc)
    hw.selection = GpuPipelineSelection.Hardware
    var hw_img = scene_draw(&hw, page, crop.as_span(), ops.as_span())
    if(hw_img.status == GpuSceneStatus.NoDevice) {
        unsafe { printf("gpu scene production hardware BLOCKED no hardware device\n") }
    } else {
        ok = scene_parity("production-hw", &hw_img, &cpu, 1u32, false) && ok
        if(hw_img.ok()) {
            ok = chk("scene-production-distinct", hw_img.distinct_color_count() >= 8u32) && ok
            scene_save_production_png(&cpu, &hw_img)
        }
    }
    var sw = scene_clone_desc(&desc)
    sw.selection = GpuPipelineSelection.Software
    var sw_img = scene_draw(&sw, page, crop.as_span(), ops.as_span())
    if(sw_img.status == GpuSceneStatus.NoDevice) {
        unsafe { printf("gpu scene production software BLOCKED no software device\n") }
    } else {
        ok = scene_parity("production-sw", &sw_img, &cpu, 1u32, false) && ok
        if(sw_img.ok()) {
            var build_dir = path::PathBuf.from("lang/tests/ui/build")
            var _mk = fs::create_dir_all(&build_dir.as_path())
            scene_save_png(&sw_img, "lang/tests/ui/build/p3.11i-scene-gpu-sw.png")
        }
    }
    return ok
}

func scene_edge_cases() : bool {
    var ok = true

    // Empty scene: no ops, no atlas/source required, clear only, no pipelines.
    var empty_ops = vector<GpuSceneOp>()
    var empty_bytes = vector<u8>()
    var empty_desc = GpuSceneDesc.make(16u32, 12u32)
    empty_desc.clear = Color.rgba(17u8, 34u8, 51u8, 255u8)
    var empty_img = scene_draw(&empty_desc, empty_bytes.as_span(),
                               empty_bytes.as_span(), empty_ops.as_span())
    ok = chk("scene-empty-ok", empty_img.ok()) && ok
    ok = chk("scene-empty-counts", empty_img.ops_total == 0u32 &&
                                   empty_img.ops_prepared == 0u32 &&
                                   empty_img.draw_calls == 0u32 &&
                                   empty_img.pipeline_count == 0u32 &&
                                   empty_img.descriptor_sets == 0u32 &&
                                   empty_img.atlas_bytes_uploaded == 0u32 &&
                                   empty_img.source_bytes_uploaded == 0u32) && ok
    ok = chk("scene-empty-clear", empty_img.all_pixels_equal(empty_desc.clear)) && ok
    var empty_sw = scene_clone_desc(&empty_desc)
    empty_sw.selection = GpuPipelineSelection.Software
    var empty_sw_img = scene_draw(&empty_sw, empty_bytes.as_span(),
                                  empty_bytes.as_span(), empty_ops.as_span())
    if(empty_sw_img.status == GpuSceneStatus.NoDevice) {
        unsafe { printf("gpu scene empty-sw BLOCKED no software device\n") }
    } else {
        ok = chk("scene-empty-sw", empty_sw_img.ok() &&
                                   empty_sw_img.draw_calls == 0u32 &&
                                   empty_sw_img.all_pixels_equal(empty_desc.clear)) && ok
    }

    // 1x1 target with a single opaque rect.
    var one_ops = vector<GpuSceneOp>()
    one_ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 1.0f, 1.0f),
                                 Color.rgba(123u8, 45u8, 67u8, 255u8)))
    var one_desc = GpuSceneDesc.make(1u32, 1u32)
    one_desc.clear = Color.rgba(9u8, 9u8, 9u8, 255u8)
    var one_cpu = scene_cpu_reference(one_ops.as_span(), null,
                                      ImageHandle.zero(), ImageHandle.zero(),
                                      Rect.zero(), 1u32, 1u32, 1u32, 1u32,
                                      1u32, 1u32, 1.0f, one_desc.clear)
    ok = scene_run_selection("one-hw", &one_desc, empty_bytes.as_span(),
                             empty_bytes.as_span(), one_ops.as_span(),
                             &one_cpu, GpuPipelineSelection.Hardware, 0u32, true) && ok
    ok = scene_run_selection("one-sw", &one_desc, empty_bytes.as_span(),
                             empty_bytes.as_span(), one_ops.as_span(),
                             &one_cpu, GpuPipelineSelection.Software, 0u32, true) && ok

    // Zero-size/zero-opacity skipped; empty clip skips draw but stays Ok.
    var skip_ops = vector<GpuSceneOp>()
    skip_ops.push(GpuSceneOp.rect(Rect.new(2.0f, 2.0f, 0.0f, 8.0f),
                                  Color.rgba(255u8, 0u8, 0u8, 255u8)))
    skip_ops.push(GpuSceneOp.rect(Rect.new(2.0f, 2.0f, 8.0f, 8.0f),
                                  Color.rgba(0u8, 255u8, 0u8, 0u8)))
    var kept_clip = GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 16.0f, 16.0f),
                                    Color.rgba(0u8, 0u8, 255u8, 255u8))
    kept_clip.with_clip(Rect.new(40.0f, 40.0f, 8.0f, 8.0f))
    skip_ops.push(kept_clip)
    var skip_desc = GpuSceneDesc.make(16u32, 16u32)
    skip_desc.clear = Color.rgba(3u8, 4u8, 5u8, 255u8)
    var skip_img = scene_draw(&skip_desc, empty_bytes.as_span(),
                              empty_bytes.as_span(), skip_ops.as_span())
    ok = chk("scene-skip-ok", skip_img.ok()) && ok
    ok = chk("scene-skip-counts", skip_img.ops_total == 3u32 &&
                                  skip_img.ops_skipped == 2u32 &&
                                  skip_img.ops_prepared == 1u32 &&
                                  skip_img.ops_clipped == 1u32 &&
                                  skip_img.ops_submitted == 0u32 &&
                                  skip_img.draw_calls == 0u32 &&
                                  skip_img.all_pixels_equal(skip_desc.clear)) && ok

    // 4096-rect opaque scene in one render pass / one command buffer.
    var large = vector<GpuSceneOp>()
    large.reserve(4096u)
    var y = 0u32
    while(y < 64u32) {
        var x = 0u32
        while(x < 64u32) {
            var idx = y * 64u32 + x
            var r = ((idx * 7u32 + 13u32) & 255u32) as u8
            var g = ((idx * 13u32 + 29u32) & 255u32) as u8
            var b = ((idx * 29u32 + 71u32) & 255u32) as u8
            large.push(GpuSceneOp.rect(
                Rect.new(x as float * 2.0f, y as float * 2.0f, 2.0f, 2.0f),
                Color.rgba(r, g, b, 255u8)))
            x = x + 1u32
        }
        y = y + 1u32
    }
    var large_desc = GpuSceneDesc.make(128u32, 128u32)
    large_desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    var large_cpu = scene_cpu_reference(large.as_span(), null,
                                        ImageHandle.zero(), ImageHandle.zero(),
                                        Rect.zero(), 1u32, 1u32, 1u32, 1u32,
                                        128u32, 128u32, 1.0f, large_desc.clear)
    var large_hw_desc = scene_clone_desc(&large_desc)
    large_hw_desc.selection = GpuPipelineSelection.Hardware
    var large_hw = scene_draw(&large_hw_desc, empty_bytes.as_span(),
                              empty_bytes.as_span(), large.as_span())
    if(large_hw.status == GpuSceneStatus.NoDevice) {
        unsafe { printf("gpu scene large BLOCKED no hardware device\n") }
    } else {
        ok = chk("scene-large-one-pass", large_hw.ok() &&
                                         large_hw.ops_prepared == 4096u32 &&
                                         large_hw.draw_calls == 4096u32 &&
                                         large_hw.pipeline_count == 1u32 &&
                                         large_hw.vertex_count == 16384u32 &&
                                         large_hw.index_count == 24576u32) && ok
        ok = scene_parity("large-hw", &large_hw, &large_cpu, 0u32, true) && ok
    }
    var large_sw_desc = scene_clone_desc(&large_desc)
    large_sw_desc.selection = GpuPipelineSelection.Software
    var large_sw = scene_draw(&large_sw_desc, empty_bytes.as_span(),
                              empty_bytes.as_span(), large.as_span())
    if(large_sw.status == GpuSceneStatus.NoDevice) {
        unsafe { printf("gpu scene large-sw BLOCKED no software device\n") }
    } else {
        ok = scene_parity("large-sw", &large_sw, &large_cpu, 0u32, true) && ok
    }
    return ok
}

func scene_typed_failures() : bool {
    var ok = true
    var page = vector<u8>()
    page.resize(8u32 * 8u32)
    var pi : size_t = 0u
    while(pi < page.size()) { unsafe { page.get_ptr(pi)[0] = 255u8 }; pi = pi + 1u }
    var source = vector<u8>()
    source.resize(8u32 * 8u32 * 4u32)
    var si : size_t = 0u
    while(si < source.size()) {
        unsafe {
            source.get_ptr(si)[0] = 40u8
            source.get_ptr(si + 1u)[0] = 80u8
            source.get_ptr(si + 2u)[0] = 120u8
            source.get_ptr(si + 3u)[0] = 255u8
        }
        si = si + 4u
    }
    var base_desc = GpuSceneDesc.make(16u32, 16u32)
    base_desc.atlas_page = 0u32
    base_desc.atlas_width = 8u32
    base_desc.atlas_height = 8u32
    base_desc.source_id = 0u32
    base_desc.source_width = 8u32
    base_desc.source_height = 8u32
    base_desc.source_channels = 4u32
    var base_ops = vector<GpuSceneOp>()
    base_ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 16.0f, 16.0f),
                                  Color.rgba(30u8, 40u8, 50u8, 255u8)))
    base_ops.push(GpuSceneOp.glyph(Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                   Color.rgba(240u8, 220u8, 80u8, 255u8),
                                   0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 0u32))
    base_ops.push(GpuSceneOp.image(Rect.new(8.0f, 8.0f, 8.0f, 8.0f),
                                   Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                   1.0f, ImageFilter.Nearest, 0u32))

    var too_many_ops = vector<GpuSceneOp>()
    too_many_ops.reserve((GPU_SCENE_MAX_COUNT as usize) + 1u)
    var tmi = 0u32
    while(tmi <= GPU_SCENE_MAX_COUNT) {
        too_many_ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 1.0f, 1.0f),
                                          Color.rgba(255u8, 0u8, 0u8, 255u8)))
        tmi = tmi + 1u32
    }
    var tm = scene_draw(&base_desc, page.as_span(), source.as_span(),
                        too_many_ops.as_span())
    ok = chk("scene-count-too-large", tm.status == GpuSceneStatus.CountTooLarge &&
                                      tm.pixels.size() == 0u) && ok

    var zero_w = GpuSceneDesc.make(0u32, 16u32)
    var zw = scene_draw(&zero_w, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-zero-width", zw.status == GpuSceneStatus.InvalidArgument &&
                                zw.pixels.size() == 0u) && ok
    var huge = GpuSceneDesc.make(20000u32, 16u32)
    var hg = scene_draw(&huge, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-huge-target", hg.status == GpuSceneStatus.InvalidArgument &&
                                  hg.pixels.size() == 0u) && ok
    var overflow = GpuSceneDesc.make(65536u32, 65536u32)
    var of = scene_draw(&overflow, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-overflow", of.status == GpuSceneStatus.Overflow &&
                               of.pixels.size() == 0u) && ok

    // Invalid clip (NaN coordinate) is a typed failure.
    var clip_ops = vector<GpuSceneOp>()
    var bad_clip_op = GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                      Color.rgba(200u8, 30u8, 30u8, 255u8))
    bad_clip_op.clip = Rect { x : scene_test_nan(), y : 0.0f, w : 8.0f, h : 8.0f }
    bad_clip_op.has_clip = true
    clip_ops.push(bad_clip_op)
    var bad_clip = scene_draw(&base_desc, page.as_span(), source.as_span(),
                              clip_ops.as_span())
    ok = chk("scene-invalid-clip", bad_clip.status == GpuSceneStatus.InvalidClip &&
                                   bad_clip.pixels.size() == 0u) && ok

    // Page/source/atlas typed failures.
    var page_ops = vector<GpuSceneOp>()
    page_ops.push(GpuSceneOp.glyph(Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                   Color.rgba(255u8, 255u8, 255u8, 255u8),
                                   0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 1u32))
    var pm = scene_draw(&base_desc, page.as_span(), source.as_span(), page_ops.as_span())
    ok = chk("scene-page-mismatch", pm.status == GpuSceneStatus.PageMismatch &&
                                    pm.pixels.size() == 0u) && ok

    var bad_atlas_desc = scene_clone_desc(&base_desc)
    bad_atlas_desc.atlas_width = 0u32
    var ba = scene_draw(&bad_atlas_desc, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-atlas-invalid", ba.status == GpuSceneStatus.AtlasInvalid &&
                                    ba.pixels.size() == 0u) && ok
    var bad_atlas_bytes = vector<u8>()
    bad_atlas_bytes.resize(7u32)
    var bab = scene_draw(&base_desc, bad_atlas_bytes.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-atlas-bytes", bab.status == GpuSceneStatus.AtlasInvalid &&
                                  bab.pixels.size() == 0u) && ok

    var src_ops = vector<GpuSceneOp>()
    src_ops.push(GpuSceneOp.image(Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                  Rect.new(0.0f, 0.0f, 8.0f, 8.0f),
                                  1.0f, ImageFilter.Nearest, 1u32))
    var sm = scene_draw(&base_desc, page.as_span(), source.as_span(), src_ops.as_span())
    ok = chk("scene-source-mismatch", sm.status == GpuSceneStatus.SourceMismatch &&
                                      sm.pixels.size() == 0u) && ok
    var bad_src_desc = scene_clone_desc(&base_desc)
    bad_src_desc.source_channels = 5u32
    var bs = scene_draw(&bad_src_desc, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-source-channels", bs.status == GpuSceneStatus.SourceInvalid &&
                                      bs.pixels.size() == 0u) && ok
    var bad_src_bytes = vector<u8>()
    bad_src_bytes.resize(3u32)
    var bsb = scene_draw(&base_desc, page.as_span(), bad_src_bytes.as_span(), base_ops.as_span())
    ok = chk("scene-source-bytes", bsb.status == GpuSceneStatus.SourceInvalid &&
                                   bsb.pixels.size() == 0u) && ok

    // Injected loader/device/resource/pipeline failures.
    var bad_loader = scene_clone_desc(&base_desc)
    bad_loader.loader_path = string("/nonexistent/chemical-ui-test/libvulkan.so.1")
    var bl = scene_draw(&bad_loader, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-bad-loader", bl.status == GpuSceneStatus.LoaderUnavailable &&
                                 bl.pixels.size() == 0u) && ok
    var missing = scene_clone_desc(&base_desc)
    missing.selection = GpuPipelineSelection.Index
    missing.device_index = 99u32
    var md = scene_draw(&missing, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-missing-device", md.status == GpuSceneStatus.NoDevice &&
                                     md.pixels.size() == 0u) && ok

    var bad_atlas_up = scene_clone_desc(&base_desc)
    bad_atlas_up.inject_bad_atlas_upload = true
    var bau = scene_draw(&bad_atlas_up, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-atlas-upload", bau.status == GpuSceneStatus.AtlasUploadFailed &&
                                   bau.pixels.size() == 0u) && ok
    var bad_src_up = scene_clone_desc(&base_desc)
    bad_src_up.inject_bad_source_upload = true
    var bsu = scene_draw(&bad_src_up, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-source-upload", bsu.status == GpuSceneStatus.SourceUploadFailed &&
                                    bsu.pixels.size() == 0u) && ok

    var bad_vertex = scene_clone_desc(&base_desc)
    bad_vertex.inject_bad_vertex_buffer = true
    var bv = scene_draw(&bad_vertex, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-bad-vertex-buffer", bv.status == GpuSceneStatus.VertexBufferFailed &&
                                        bv.pixels.size() == 0u) && ok
    var bad_index = scene_clone_desc(&base_desc)
    bad_index.inject_bad_index_buffer = true
    var bi = scene_draw(&bad_index, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-bad-index-buffer", bi.status == GpuSceneStatus.IndexBufferFailed &&
                                       bi.pixels.size() == 0u) && ok
    var bad_shader = scene_clone_desc(&base_desc)
    bad_shader.inject_bad_shader = true
    var bsh = scene_draw(&bad_shader, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-bad-shader", (bsh.status == GpuSceneStatus.ShaderModuleFailed ||
                                  bsh.status == GpuSceneStatus.ShaderInvalid) &&
                                 bsh.pixels.size() == 0u) && ok
    var bad_pipeline = scene_clone_desc(&base_desc)
    bad_pipeline.inject_bad_pipeline = true
    var bp = scene_draw(&bad_pipeline, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-bad-pipeline", bp.status == GpuSceneStatus.PipelineFailed &&
                                   bp.pixels.size() == 0u) && ok
    var bad_draw = scene_clone_desc(&base_desc)
    bad_draw.inject_bad_draw = true
    var bd = scene_draw(&bad_draw, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-bad-draw", bd.status == GpuSceneStatus.DrawFailed &&
                               bd.pixels.size() == 0u) && ok
    var bad_readback = scene_clone_desc(&base_desc)
    bad_readback.inject_bad_readback = true
    var br = scene_draw(&bad_readback, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-bad-readback", br.status == GpuSceneStatus.ReadbackFailed &&
                                   br.pixels.size() == 0u) && ok
    var bad_sampler = scene_clone_desc(&base_desc)
    bad_sampler.inject_bad_sampler = true
    var bsa = scene_draw(&bad_sampler, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-bad-sampler", bsa.status == GpuSceneStatus.SamplerFailed &&
                                  bsa.pixels.size() == 0u) && ok
    var bad_descriptor = scene_clone_desc(&base_desc)
    bad_descriptor.inject_bad_descriptor = true
    var bde = scene_draw(&bad_descriptor, page.as_span(), source.as_span(), base_ops.as_span())
    ok = chk("scene-bad-descriptor", bde.status == GpuSceneStatus.DescriptorFailed &&
                                     bde.pixels.size() == 0u) && ok
    return ok
}

public func scene_real() : bool {
    var ok = true
    ok = chk("scene-abi-layout", ui_gpu::vulkan_scene_layout_ok()) && ok
    ok = scene_synthetic_matrix() && ok
    ok = scene_production_scene() && ok
    ok = scene_edge_cases() && ok
    var cap = scene_capabilities(GpuPipelineSelection.Auto, false)
    if(cap.status == GpuSceneStatus.NoDevice) {
        unsafe { printf("gpu scene capability BLOCKED no hardware device\n") }
    } else {
        ok = chk("scene-capability", cap.ok() && cap.width == 16u32 &&
                                     cap.height == 16u32 &&
                                     cap.pipeline_count == 3u32 &&
                                     cap.draw_calls == 3u32) && ok
        ok = chk("scene-capability-colors",
                 cap.pixel_matches(4u32, 8u32, Color.rgba(240u8, 20u8, 30u8, 255u8)) &&
                 cap.pixel_matches(12u32, 8u32, Color.rgba(40u8, 230u8, 70u8, 255u8))) && ok
        ok = chk("scene-available", scene_available(GpuPipelineSelection.Auto, false)) && ok
    }
    ok = scene_typed_failures() && ok
    ok = chk("scene-not-renderer", !ui_gpu::probe().renderer_implemented) && ok
    return ok
}

public func run() : bool {
    var ok = true
    ok = policy_matrix() && ok
    ok = real_probe() && ok
    ok = real_selection_fallback() && ok
    ok = temporary_cpu() && ok
    ok = resources() && ok
    ok = offscreen_real() && ok
    ok = swapchain_real() && ok
    ok = window_wsi_real() && ok
    ok = pipeline_real() && ok
    ok = texture_real() && ok
    ok = quad_real() && ok
    ok = glyph_real() && ok
    ok = image_real() && ok
    ok = scene_real() && ok
    return ok
}

} // namespace gpu_tests

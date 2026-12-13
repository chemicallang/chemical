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
    var ok = true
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
    unsafe {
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
        printf("gpu offscreen %s status=%d device='%s' software=%d format=%d queue_family=%u queues=%u/%u pixels=%u bytes=%u init=%lluus render=%lluus readback=%lluus total=%lluus msg='%s'\n",
               label, img.status as int, img.device_name.data(), sw,
               img.format as int, img.graphics_queue_family as int,
               img.graphics_queues as int, img.queue_family_count as int,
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

func window_wsi_expect(name : *char, f : &GpuWindowFrame, w : u32, h : u32,
                       color : Color, backend : ui_native::GtkNativeBackend) : bool {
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
    if(backend == ui_native::GtkNativeBackend.Wayland) {
        ok = chk("window-wayland-backend", f.backend == GpuWindowSurfaceBackend.Wayland) && ok
        ok = chk("window-wayland-extension", f.wayland_surface_extension) && ok
    } else if(backend == ui_native::GtkNativeBackend.X11) {
        ok = chk("window-x11-backend", f.backend == GpuWindowSurfaceBackend.X11) && ok
        ok = chk("window-x11-extension", f.xlib_surface_extension) && ok
    }
    ok = chk("window-readback", f.readback_available &&
                                f.readback_bytes == f.bytes_expected() &&
                                f.pixels.size() == (f.bytes_expected() as usize)) && ok
    ok = chk("window-all-pixels", f.all_pixels_equal(color)) && ok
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

func window_wsi_real() : bool {
    if(!window_wsi_has_display()) {
        unsafe { printf("gpu window-wsi BLOCKED no DISPLAY/WAYLAND_DISPLAY\n") }
        return true
    }
    var ok = true

    // Typed argument failures never touch a native handle.
    var zero_frames = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    zero_frames.frames = 0u32
    var zf = ui_gpu::window_present(&zero_frames)
    ok = chk("window-zero-frames", zf.status == GpuSwapchainStatus.InvalidArgument &&
                                   !zf.presented()) && ok

    var no_wayland = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    no_wayland.backend = GpuWindowSurfaceBackend.Wayland
    var nw = ui_gpu::window_present(&no_wayland)
    ok = chk("window-missing-wayland-handles", nw.status == GpuSwapchainStatus.SurfaceFailed &&
                                               !nw.presented()) && ok

    var no_x11 = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    no_x11.backend = GpuWindowSurfaceBackend.X11
    var nx = ui_gpu::window_present(&no_x11)
    ok = chk("window-missing-x11-handles", nx.status == GpuSwapchainStatus.SurfaceFailed &&
                                           !nx.presented()) && ok

    var no_handles = GpuWindowDesc.make(8u32, 8u32, Color.rgba(0u8, 0u8, 0u8, 0u8))
    var nh = ui_gpu::window_present(&no_handles)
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
    var frames = 3u32
    var frames_env = unsafe(getenv("CHEMICAL_UI_GPU_WSI_FRAMES\0" as *char))
    if(frames_env != null) {
        var n = unsafe(atoi(frames_env))
        if(n > 0 && n <= 64) { frames = n as u32 }
    }
    var desc = GpuWindowDesc.make(handles.width, handles.height, color)
    desc.frames = frames
    desc.readback = true
    if(handles.backend == ui_native::GtkNativeBackend.Wayland) {
        desc.backend = GpuWindowSurfaceBackend.Wayland
        desc.wl_display = handles.wl_display
        desc.wl_surface = handles.wl_surface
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
                               color, handles.backend) && ok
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
    ok = chk("window-bad-loader", bl.status == GpuSwapchainStatus.LoaderUnavailable &&
                                  !bl.presented()) && ok

    win.close()
    return ok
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
    return ok
}

} // namespace gpu_tests

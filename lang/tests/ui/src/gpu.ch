// P3.10 GPU selection policy, real Vulkan probe, and CPU-fallback tests.
// No GPU render/swapchain/pipeline test exists; those are P3.11.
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

public func run() : bool {
    var ok = true
    ok = policy_matrix() && ok
    ok = real_probe() && ok
    ok = real_selection_fallback() && ok
    ok = temporary_cpu() && ok
    ok = resources() && ok
    return ok
}

} // namespace gpu_tests

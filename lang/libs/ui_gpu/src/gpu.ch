// P3.10 GPU backend interface, selection policy, and resource descriptors.
//
// This packet is deliberately not a renderer. The only real backend work is a
// Chemical-only dlopen-based Vulkan loader/device probe (vulkan_dyn.ch +
// vulkan_probe.ch); selection is honest about that and never reports
// acceleration when a GPU renderer is not linked. P3.11 implements the Vulkan
// resource/render path.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

public enum GpuDeviceKind { Other, Integrated, Discrete, Virtual, Software }

public enum GpuProbeStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, NotProbed
}

public enum GpuSelectionStatus { Cpu, Gpu, CpuFallback }

public enum GpuFallbackReason {
    None, RequestedCpu, Headless, LoaderUnavailable, InstanceFailed,
    EnumerateFailed, NoDevice, PreferenceUnavailable, SoftwareDisallowed,
    BackendUnsupported, RendererPending, SmallWindow, AutoCpu
}

public enum DeviceLossReason { Unknown, Removed, Reset, OutOfMemory, SwapchainOutOfDate }

public variant GpuError {
    LoaderUnavailable(detail : string)
    InstanceFailed(detail : string)
    EnumerateFailed(detail : string)
    NoDevice()
    PreferenceUnavailable(preference : GpuPreference)
    SoftwareDisallowed()
    BackendUnsupported(backend : GpuBackend)
    RendererPending(backend : GpuBackend)
    HeadlessUnsupported()
    DeviceLost(reason : DeviceLossReason)
    OutOfMemory()
    InitFailed(code : i32)

    public func ui_error(&self) : UiError {
        switch(self) {
            LoaderUnavailable(_) => return UiError.make(ErrorCode.Unsupported, "GPU loader unavailable")
            InstanceFailed(_) => return UiError.make(ErrorCode.Platform, "GPU instance creation failed")
            EnumerateFailed(_) => return UiError.make(ErrorCode.Platform, "GPU device enumeration failed")
            NoDevice() => return UiError.make(ErrorCode.Unsupported, "no GPU device available")
            PreferenceUnavailable(_) => return UiError.make(ErrorCode.Unsupported, "requested GPU device class unavailable")
            SoftwareDisallowed() => return UiError.make(ErrorCode.Unsupported, "software GPU is not allowed")
            BackendUnsupported(_) => return UiError.make(ErrorCode.Unsupported, "GPU backend is not linked")
            RendererPending(_) => return UiError.make(ErrorCode.NotImplemented, "GPU renderer is not implemented (P3.11)")
            HeadlessUnsupported() => return UiError.make(ErrorCode.Unsupported, "GPU rendering is unavailable in headless mode")
            DeviceLost(_) => return UiError.make(ErrorCode.DeviceLost, "GPU device lost")
            OutOfMemory() => return UiError.make(ErrorCode.OutOfMemory, "GPU allocation failed")
            InitFailed(_) => return UiError.make(ErrorCode.Platform, "GPU backend initialization failed")
        }
    }
}

func probe_error(status : GpuProbeStatus, detail : string) : GpuError {
    switch(status) {
        GpuProbeStatus.LoaderUnavailable => return GpuError.LoaderUnavailable(detail)
        GpuProbeStatus.InstanceFailed => return GpuError.InstanceFailed(detail)
        GpuProbeStatus.EnumerateFailed => return GpuError.EnumerateFailed(detail)
        GpuProbeStatus.NoDevice => return GpuError.NoDevice()
        GpuProbeStatus.UnsupportedPlatform => return GpuError.BackendUnsupported(GpuBackend.Auto)
        default => return GpuError.InitFailed(status as i32)
    }
}

@direct_init
public struct GpuDeviceInfo {
    var index : u32
    var kind : GpuDeviceKind
    var name : string
    var api_version : u32
    var api_major : u32
    var api_minor : u32
    var api_patch : u32
    var driver_version : u32
    var vendor_id : u32
    var device_id : u32
    var queue_family_count : u32
    var graphics_queue_family : i32
    var compute_queue_family : i32
    var transfer_queue_family : i32
    var graphics_queues : u32
    var compute_queues : u32
    var transfer_queues : u32
    var timestamp_valid_bits : u32
    var max_image_dimension_2d : u32
    var max_framebuffer_width : u32
    var max_framebuffer_height : u32
    var max_color_attachments : u32
    var max_sampler_anisotropy : float
    var memory_heap_count : u32
    var total_memory : u64
    var device_local_memory : u64
    var software : bool

    @make
    public func empty() : GpuDeviceInfo {
        return GpuDeviceInfo {
            index : 0xFFFFFFFFu32, kind : GpuDeviceKind.Other, name : string(),
            api_version : 0u32, api_major : 0u32, api_minor : 0u32, api_patch : 0u32,
            driver_version : 0u32, vendor_id : 0u32, device_id : 0u32,
            queue_family_count : 0u32, graphics_queue_family : -1i32,
            compute_queue_family : -1i32, transfer_queue_family : -1i32,
            graphics_queues : 0u32, compute_queues : 0u32, transfer_queues : 0u32,
            timestamp_valid_bits : 0u32, max_image_dimension_2d : 0u32,
            max_framebuffer_width : 0u32, max_framebuffer_height : 0u32,
            max_color_attachments : 0u32, max_sampler_anisotropy : 0.0f,
            memory_heap_count : 0u32, total_memory : 0u64,
            device_local_memory : 0u64, software : false
        }
    }

    public func valid(&self) : bool { return self.index != 0xFFFFFFFFu32 }
    public func has_graphics(&self) : bool {
        return self.graphics_queue_family >= 0i32 && self.graphics_queues > 0u32
    }
    public func has_compute(&self) : bool {
        return self.compute_queue_family >= 0i32 && self.compute_queues > 0u32
    }
    public func has_transfer(&self) : bool {
        return self.transfer_queue_family >= 0i32 && self.transfer_queues > 0u32
    }
    public func name_view(&self) : string_view { return self.name.to_view() }
}

@direct_init
public struct GpuCapabilities {
    var graphics : bool
    var compute : bool
    var transfer : bool
    var timestamps : bool
    var anisotropic_filtering : bool
    var max_texture_2d : u32
    var max_framebuffer_width : u32
    var max_framebuffer_height : u32
    var max_color_attachments : u32
    var total_memory : u64
    var device_local_memory : u64
    var frames_in_flight : u8
    var renderer_available : bool
    var software : bool
}

@direct_init
public struct GpuProbe {
    var status : GpuProbeStatus
    var loader_name : string
    var loader_api_version : u32
    var loader_api_major : u32
    var loader_api_minor : u32
    var loader_api_patch : u32
    var instance_count : u32
    var device_listed : u32
    var device_total : u32
    var devices : vector<GpuDeviceInfo>
    var renderer_implemented : bool
    var error : Option<GpuError>

    @make
    public func empty() : GpuProbe {
        return GpuProbe {
            status : GpuProbeStatus.NotProbed, loader_name : string(),
            loader_api_version : 0u32, loader_api_major : 0u32,
            loader_api_minor : 0u32, loader_api_patch : 0u32,
            instance_count : 0u32, device_listed : 0u32, device_total : 0u32,
            devices : vector<GpuDeviceInfo>(), renderer_implemented : false,
            error : Option.None<GpuError>()
        }
    }

    public func count(&self) : u32 { return self.devices.size() as u32 }
    public func blocked(&self) : bool { return self.status != GpuProbeStatus.Ok }
    public func api_version(&self) : u32 { return self.loader_api_version }
    public func error_message(&self) : string {
        if(self.error is Option.Some) {
            var Some(e) = self.error else return string()
            switch(e) {
                LoaderUnavailable(detail) => return string(detail.to_view())
                InstanceFailed(detail) => return string(detail.to_view())
                EnumerateFailed(detail) => return string(detail.to_view())
                NoDevice() => return string("no GPU device")
                PreferenceUnavailable(_) => return string("preferred GPU class unavailable")
                SoftwareDisallowed() => return string("software GPU disallowed")
                BackendUnsupported(_) => return string("GPU backend unsupported")
                RendererPending(_) => return string("GPU renderer pending")
                HeadlessUnsupported() => return string("headless unsupported")
                DeviceLost(_) => return string("GPU device lost")
                OutOfMemory() => return string("GPU out of memory")
                InitFailed(_) => return string("GPU init failed")
            }
        }
        return string()
    }
}

@direct_init
public struct GpuSelection {
    var requested_renderer : Renderer
    var requested_backend : GpuBackend
    var preference : GpuPreference
    var status : GpuSelectionStatus
    var renderer : Renderer
    var backend : GpuBackend
    var fallback : GpuFallbackReason
    var accelerated : bool
    var software : bool
    var warning : bool
    var device : GpuDeviceInfo
    var has_device : bool
    var error : Option<GpuError>
    var probe_status : GpuProbeStatus
    var frames_in_flight : u8

    public func gpu_selected(&self) : bool { return self.status == GpuSelectionStatus.Gpu }
    public func ui_error(&self) : Option<UiError> {
        if(self.error is Option.Some) {
            var Some(err) = self.error else return Option.None<UiError>()
            return Option.Some<UiError>(err.ui_error())
        }
        return Option.None<UiError>()
    }
}

public func fallback_name(reason : GpuFallbackReason) : string_view {
    switch(reason) {
        GpuFallbackReason.None => return "none"
        GpuFallbackReason.RequestedCpu => return "requested_cpu"
        GpuFallbackReason.Headless => return "headless"
        GpuFallbackReason.LoaderUnavailable => return "loader_unavailable"
        GpuFallbackReason.InstanceFailed => return "instance_failed"
        GpuFallbackReason.EnumerateFailed => return "enumerate_failed"
        GpuFallbackReason.NoDevice => return "no_device"
        GpuFallbackReason.PreferenceUnavailable => return "preference_unavailable"
        GpuFallbackReason.SoftwareDisallowed => return "software_disallowed"
        GpuFallbackReason.BackendUnsupported => return "backend_unsupported"
        GpuFallbackReason.RendererPending => return "renderer_pending_p3_11"
        GpuFallbackReason.SmallWindow => return "small_window"
        GpuFallbackReason.AutoCpu => return "auto_cpu"
        default => return "unknown"
    }
}

public func warning_message(sel : &GpuSelection) : string {
    if(!sel.warning) { return string() }
    var msg = string("ui_gpu: requested renderer=")
    if(sel.requested_renderer == Renderer.Gpu) { msg.append_view("gpu") } else { msg.append_view("auto") }
    msg.append_view(" but using CPU (reason=")
    msg.append_view(fallback_name(sel.fallback))
    if(sel.has_device) {
        msg.append_view(", device=")
        msg.append_view(sel.device.name_view())
    }
    msg.append_view(")\n")
    return msg
}

func clone_device(src : &GpuDeviceInfo) : GpuDeviceInfo {
    var dst = GpuDeviceInfo.empty()
    dst.index = src.index
    dst.kind = src.kind
    dst.name = string(src.name.to_view())
    dst.api_version = src.api_version
    dst.api_major = src.api_major
    dst.api_minor = src.api_minor
    dst.api_patch = src.api_patch
    dst.driver_version = src.driver_version
    dst.vendor_id = src.vendor_id
    dst.device_id = src.device_id
    dst.queue_family_count = src.queue_family_count
    dst.graphics_queue_family = src.graphics_queue_family
    dst.compute_queue_family = src.compute_queue_family
    dst.transfer_queue_family = src.transfer_queue_family
    dst.graphics_queues = src.graphics_queues
    dst.compute_queues = src.compute_queues
    dst.transfer_queues = src.transfer_queues
    dst.timestamp_valid_bits = src.timestamp_valid_bits
    dst.max_image_dimension_2d = src.max_image_dimension_2d
    dst.max_framebuffer_width = src.max_framebuffer_width
    dst.max_framebuffer_height = src.max_framebuffer_height
    dst.max_color_attachments = src.max_color_attachments
    dst.max_sampler_anisotropy = src.max_sampler_anisotropy
    dst.memory_heap_count = src.memory_heap_count
    dst.total_memory = src.total_memory
    dst.device_local_memory = src.device_local_memory
    dst.software = src.software
    return dst
}

func kind_score(kind : GpuDeviceKind) : u32 {
    switch(kind) {
        GpuDeviceKind.Discrete => return 4u32
        GpuDeviceKind.Integrated => return 3u32
        GpuDeviceKind.Virtual => return 2u32
        GpuDeviceKind.Other => return 1u32
        GpuDeviceKind.Software => return 0u32
        default => return 0u32
    }
}

func empty_selection(renderer : Renderer, backend : GpuBackend, preference : GpuPreference,
                     probe_result : &GpuProbe) : GpuSelection {
    return GpuSelection {
        requested_renderer : renderer, requested_backend : backend,
        preference : preference, status : GpuSelectionStatus.Cpu,
        renderer : Renderer.Cpu, backend : GpuBackend.Auto,
        fallback : GpuFallbackReason.None, accelerated : false, software : false,
        warning : false, device : GpuDeviceInfo.empty(), has_device : false,
        error : Option.None<GpuError>(), probe_status : probe_result.status,
        frames_in_flight : 2u8
    }
}

func fallback_error(reason : GpuFallbackReason, requested_backend : GpuBackend,
                    preference : GpuPreference, probe_result : &GpuProbe) : GpuError {
    switch(reason) {
        GpuFallbackReason.LoaderUnavailable => return GpuError.LoaderUnavailable(string(probe_result.loader_name.to_view()))
        GpuFallbackReason.InstanceFailed => return GpuError.InstanceFailed(string("probe reported instance failure"))
        GpuFallbackReason.EnumerateFailed => return GpuError.EnumerateFailed(string("probe reported enumeration failure"))
        GpuFallbackReason.NoDevice => return GpuError.NoDevice()
        GpuFallbackReason.PreferenceUnavailable => return GpuError.PreferenceUnavailable(preference)
        GpuFallbackReason.SoftwareDisallowed => return GpuError.SoftwareDisallowed()
        GpuFallbackReason.BackendUnsupported => return GpuError.BackendUnsupported(requested_backend)
        GpuFallbackReason.RendererPending => return GpuError.RendererPending(GpuBackend.Vulkan)
        GpuFallbackReason.Headless => return GpuError.HeadlessUnsupported()
        default => return GpuError.InitFailed(0i32)
    }
}

func apply_fallback(out : &mut GpuSelection, reason : GpuFallbackReason, requested_backend : GpuBackend,
                    preference : GpuPreference, probe_result : &GpuProbe) {
    out.fallback = reason
    if(out.requested_renderer == Renderer.Gpu) {
        out.status = GpuSelectionStatus.CpuFallback
        out.warning = true
        out.error = Option.Some<GpuError>(fallback_error(reason, requested_backend, preference, probe_result))
    } else {
        out.status = GpuSelectionStatus.Cpu
    }
}

// Pure policy. `probe_result` may be synthetic in tests; the real probe sets
// renderer_implemented=false until P3.11 lands, so a real Gpu request cannot
// silently claim acceleration.
public func select(renderer : Renderer, backend : GpuBackend, preference : GpuPreference,
                   allow_software : bool, headless : bool, width : i32, height : i32,
                   probe_result : &GpuProbe) : GpuSelection {
    var out = empty_selection(renderer, backend, preference, probe_result)
    if(renderer == Renderer.Cpu) {
        out.fallback = GpuFallbackReason.RequestedCpu
        return out
    }
    if(headless) {
        apply_fallback(&mut out, GpuFallbackReason.Headless, backend, preference, probe_result)
        return out
    }
    if(backend != GpuBackend.Auto && backend != GpuBackend.Vulkan) {
        var reason = GpuFallbackReason.BackendUnsupported
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }

    if(probe_result.status == GpuProbeStatus.LoaderUnavailable) {
        var reason = GpuFallbackReason.LoaderUnavailable
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }
    if(probe_result.status == GpuProbeStatus.InstanceFailed) {
        var reason = GpuFallbackReason.InstanceFailed
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }
    if(probe_result.status == GpuProbeStatus.EnumerateFailed) {
        var reason = GpuFallbackReason.EnumerateFailed
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }
    if(probe_result.status == GpuProbeStatus.UnsupportedPlatform) {
        var reason = GpuFallbackReason.BackendUnsupported
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }
    if(probe_result.status == GpuProbeStatus.NoDevice || probe_result.count() == 0u32) {
        var reason = GpuFallbackReason.NoDevice
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }
    if(probe_result.status == GpuProbeStatus.InternalError) {
        var reason = GpuFallbackReason.InstanceFailed
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }

    if(preference == GpuPreference.Software && !allow_software) {
        var reason = GpuFallbackReason.SoftwareDisallowed
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }

    var best_index : i32 = -1i32
    var best_score : u32 = 0u32
    var saw_software : bool = false
    var saw_any : bool = false
    var i : u32 = 0u32
    while(i < probe_result.count()) {
        var dev = probe_result.devices.get_ptr(i)
        if(dev == null) { i = i + 1u32 }
        else {
            var dev_software = unsafe(dev.software)
            var dev_kind = unsafe(dev.kind)
            if(dev_software) { saw_software = true } else { saw_any = true }
            var eligible = false
            switch(preference) {
                GpuPreference.Software => { eligible = dev_software }
                GpuPreference.Discrete => { eligible = !dev_software && dev_kind == GpuDeviceKind.Discrete }
                GpuPreference.Integrated => { eligible = !dev_software && dev_kind == GpuDeviceKind.Integrated }
                GpuPreference.Auto => { eligible = !dev_software || allow_software }
            }
            if(eligible) {
                var score = kind_score(dev_kind)
                if(best_index < 0i32 || score > best_score) {
                    best_index = i as i32
                    best_score = score
                }
            }
            i = i + 1u32
        }
    }

    if(best_index < 0i32) {
        var reason = GpuFallbackReason.NoDevice
        if(preference == GpuPreference.Discrete || preference == GpuPreference.Integrated || preference == GpuPreference.Software) {
            reason = GpuFallbackReason.PreferenceUnavailable
        } else if(saw_software && !allow_software) {
            reason = GpuFallbackReason.SoftwareDisallowed
        } else if(saw_any) {
            reason = GpuFallbackReason.NoDevice
        }
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }

    var selected = probe_result.devices.get_ptr(best_index as u32)
    if(selected == null) {
        var reason = GpuFallbackReason.NoDevice
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }
    out.device = clone_device(unsafe(&*selected))
    out.has_device = true
    out.software = out.device.software

    if(!probe_result.renderer_implemented) {
        var reason = GpuFallbackReason.RendererPending
        apply_fallback(&mut out, reason, backend, preference, probe_result)
        return out
    }

    if(renderer == Renderer.Auto && (width < 1024 || height < 768)) {
        var reason = GpuFallbackReason.SmallWindow
        out.fallback = reason
        out.status = GpuSelectionStatus.Cpu
        return out
    }

    out.status = GpuSelectionStatus.Gpu
    out.renderer = Renderer.Gpu
    out.backend = GpuBackend.Vulkan
    out.fallback = GpuFallbackReason.None
    out.accelerated = !out.device.software
    out.warning = out.device.software
    out.error = Option.None<GpuError>()
    return out
}

public func probe() : GpuProbe {
    return probe_fresh()
}

@retained
public func resolve(options : &Options) : GpuSelection {
    if(options.renderer == Renderer.Cpu) {
        var empty = GpuProbe.empty()
        var cpu_sel = select(options.renderer, options.gpu_backend, options.gpu_prefer,
                             options.allow_software_gpu, options.headless,
                             options.width, options.height, &empty)
        cpu_sel.frames_in_flight = options.gpu_frames_in_flight
        if(cpu_sel.frames_in_flight == 0u8 || cpu_sel.frames_in_flight > 3u8) { cpu_sel.frames_in_flight = 2u8 }
        return cpu_sel
    }
    var p = probe()
    var sel = select(options.renderer, options.gpu_backend, options.gpu_prefer,
                     options.allow_software_gpu, options.headless,
                     options.width, options.height, &p)
    sel.frames_in_flight = options.gpu_frames_in_flight
    if(sel.frames_in_flight == 0u8 || sel.frames_in_flight > 3u8) { sel.frames_in_flight = 2u8 }
    return sel
}

public func apply_to_frame(sel : &GpuSelection, frame : &mut FrameInfo) {
    frame.renderer = sel.renderer
    frame.gpu_backend = sel.backend
}

public func capabilities(device : &GpuDeviceInfo) : GpuCapabilities {
    return GpuCapabilities {
        graphics : device.has_graphics(), compute : device.has_compute(),
        transfer : device.has_transfer(),
        timestamps : device.timestamp_valid_bits > 0u32,
        anisotropic_filtering : device.max_sampler_anisotropy > 1.0f,
        max_texture_2d : device.max_image_dimension_2d,
        max_framebuffer_width : device.max_framebuffer_width,
        max_framebuffer_height : device.max_framebuffer_height,
        max_color_attachments : device.max_color_attachments,
        total_memory : device.total_memory,
        device_local_memory : device.device_local_memory,
        frames_in_flight : 2u8,
        renderer_available : false,
        software : device.software
    }
}

// ── Resource-level contract (P3.11 implements; P3.10 only defines descriptors) ─

public type GpuDeviceId = u64
public type GpuQueueId = u64
public type GpuSwapchainId = u64
public type GpuBufferId = u64
public type GpuTextureId = u64
public type GpuSamplerId = u64
public type GpuPipelineId = u64
public type GpuFenceId = u64

public enum GpuQueueKind { Graphics, Compute, Transfer, Present }
public enum GpuFormat { Rgba8Unorm, Rgba8Srgb, Bgra8Unorm, Bgra8Srgb, R8Unorm, Rgba16Float, Depth32Float }
public enum GpuPresentMode { Fifo, Mailbox, Immediate }
public enum GpuMemoryKind { Auto, DeviceLocal, HostVisible, Upload }
public enum GpuBufferUsage { Vertex, Index, Uniform, Storage, TransferSrc, TransferDst }
public enum GpuTextureUsage { Sampled, RenderTarget, Storage, TransferSrc, TransferDst }
public enum GpuFilter { Nearest, Linear }
public enum GpuAddressMode { Repeat, ClampToEdge, Mirror }
public enum GpuTopology { TriangleList, TriangleStrip }
public enum GpuBlend { None, Alpha, Premultiplied }
public enum GpuShaderStage { Vertex, Fragment, Compute }

@direct_init
public struct DeviceDesc {
    var backend : GpuBackend
    var device_index : u32
    var frames_in_flight : u8
    var allow_software : bool
    var validation : bool
    @make public func make() : DeviceDesc {
        return DeviceDesc { backend : GpuBackend.Auto, device_index : 0u32,
            frames_in_flight : 2u8, allow_software : false, validation : false }
    }
}

@direct_init
public struct QueueDesc {
    var kind : GpuQueueKind
    var family : i32
    var index : u32
    var priority : float
    @make public func make(kind_ : GpuQueueKind) : QueueDesc {
        return QueueDesc { kind : kind_, family : -1i32, index : 0u32, priority : 1.0f }
    }
}

@direct_init
public struct SwapchainDesc {
    var width : u32
    var height : u32
    var format : GpuFormat
    var present_mode : GpuPresentMode
    var images : u8
    var vsync : bool
    var persistent_scene_texture : bool
    @make public func make(width_ : u32, height_ : u32) : SwapchainDesc {
        return SwapchainDesc { width : width_, height : height_, format : GpuFormat.Bgra8Srgb,
            present_mode : GpuPresentMode.Fifo, images : 3u8, vsync : true,
            persistent_scene_texture : true }
    }
}

@direct_init
public struct BufferDesc {
    var size : u64
    var usage : GpuBufferUsage
    var memory : GpuMemoryKind
    var stride : u32
    @make public func make(size_ : u64, usage_ : GpuBufferUsage) : BufferDesc {
        return BufferDesc { size : size_, usage : usage_, memory : GpuMemoryKind.Auto, stride : 0u32 }
    }
}

@direct_init
public struct TextureDesc {
    var width : u32
    var height : u32
    var depth : u32
    var mips : u32
    var layers : u32
    var format : GpuFormat
    var usage : GpuTextureUsage
    var samples : u8
    var srgb : bool
    @make public func make(width_ : u32, height_ : u32, format_ : GpuFormat) : TextureDesc {
        return TextureDesc { width : width_, height : height_, depth : 1u32, mips : 1u32,
            layers : 1u32, format : format_, usage : GpuTextureUsage.Sampled,
            samples : 1u8, srgb : false }
    }
}

@direct_init
public struct SamplerDesc {
    var min_filter : GpuFilter
    var mag_filter : GpuFilter
    var mip_filter : GpuFilter
    var address_u : GpuAddressMode
    var address_v : GpuAddressMode
    var anisotropy : u8
    var lod_bias : float
    @make public func make() : SamplerDesc {
        return SamplerDesc { min_filter : GpuFilter.Linear, mag_filter : GpuFilter.Linear,
            mip_filter : GpuFilter.Linear, address_u : GpuAddressMode.ClampToEdge,
            address_v : GpuAddressMode.ClampToEdge, anisotropy : 1u8, lod_bias : 0.0f }
    }
}

@direct_init
public struct PipelineDesc {
    var vertex_shader : string_view
    var fragment_shader : string_view
    var topology : GpuTopology
    var blend : GpuBlend
    var depth_test : bool
    var sample_count : u8
    @make public func make(vertex : string_view, fragment : string_view) : PipelineDesc {
        return PipelineDesc { vertex_shader : vertex, fragment_shader : fragment,
            topology : GpuTopology.TriangleList, blend : GpuBlend.Premultiplied,
            depth_test : false, sample_count : 1u8 }
    }
}

@direct_init
public struct FenceDesc {
    var signaled : bool
    var timeout_ms : u32
    @make public func make() : FenceDesc { return FenceDesc { signaled : false, timeout_ms : 16u32 } }
}

@direct_init
public struct DeviceLossEvent {
    var backend : GpuBackend
    var device_index : u32
    var reason : DeviceLossReason
    var recoverable : bool
}

public interface GpuBackendApi {
    func info(&self) : GpuProbe
    func capabilities(&self, device : GpuDeviceId) : GpuCapabilities
    func create_device(&mut self, desc : DeviceDesc) : Result<GpuDeviceId, GpuError>
    func create_queue(&mut self, device : GpuDeviceId, desc : QueueDesc) : Result<GpuQueueId, GpuError>
    func create_swapchain(&mut self, device : GpuDeviceId, desc : SwapchainDesc) : Result<GpuSwapchainId, GpuError>
    func create_buffer(&mut self, device : GpuDeviceId, desc : BufferDesc) : Result<GpuBufferId, GpuError>
    func create_texture(&mut self, device : GpuDeviceId, desc : TextureDesc) : Result<GpuTextureId, GpuError>
    func create_sampler(&mut self, device : GpuDeviceId, desc : SamplerDesc) : Result<GpuSamplerId, GpuError>
    func create_pipeline(&mut self, device : GpuDeviceId, desc : PipelineDesc) : Result<GpuPipelineId, GpuError>
    func create_fence(&mut self, device : GpuDeviceId, desc : FenceDesc) : Result<GpuFenceId, GpuError>
    func wait_fence(&mut self, fence : GpuFenceId, timeout_ms : u32) : Result<Unit, GpuError>
    func reset_fence(&mut self, fence : GpuFenceId) : Result<Unit, GpuError>
    func device_loss(&self) : Option<DeviceLossEvent>
    func destroy(&mut self, id : u64)
}

} // namespace ui_gpu

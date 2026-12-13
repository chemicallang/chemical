// P3.11a Vulkan offscreen clear + render + readback binding.
//
// This is a real device path, not the UI renderer: it creates a logical device
// and graphics queue, an RGBA8/BGRA8 image, a CLEAR-only render pass, submits
// and waits, then copies the image into a host-visible buffer and returns the
// pixels. There are no shaders, pipelines, swapchain or present path (P3.11b).
// The C shim never includes Vulkan headers; see src/vulkan_offscreen.c.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

// Mirrored by the UI_GPU_OFF_* status codes in vulkan_offscreen.c.
public enum GpuOffscreenStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument
}

// Typed device selection for the offscreen primitive. `Auto` prefers hardware
// but may use software only when `allow_software` is set; `Hardware` and
// `Software` are explicit; `Index` selects the enumerated device at
// `device_index`.
public enum GpuOffscreenSelection { Auto, Hardware, Software, Index }

public enum GpuOffscreenFormat { Auto, Rgba8Unorm, Bgra8Unorm }

// Keep this layout in lock-step with UiGpuVkOffscreenDesc in vulkan_offscreen.c.
@repr("C")
struct VkOffscreenDesc {
    var width : u32
    var height : u32
    var clear_r : float
    var clear_g : float
    var clear_b : float
    var clear_a : float
    var selection : i32
    var device_index : i32
    var allow_software : u32
    var format : i32
    var loader_path : [256]char
}

// Keep this layout in lock-step with UiGpuVkOffscreenResult in vulkan_offscreen.c.
@repr("C")
struct VkOffscreenResult {
    var status : i32
    var width : u32
    var height : u32
    var image_format : u32
    var readback_format : u32
    var device_index : u32
    var is_software : u32
    var graphics_queue_family : u32
    var graphics_queues : u32
    var queue_family_count : u32
    var memory_type_index : u32
    var bytes_required : u32
    var init_micros : u64
    var render_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var device_name : [256]char
    var message : [256]char
}

@extern @no_mangle
func ui_gpu_vk_offscreen_clear(desc : *mut VkOffscreenDesc, pixels : *mut u8,
                               capacity : u32, out : *mut VkOffscreenResult) : i32

func c_offscreen_status(status : i32) : GpuOffscreenStatus {
    if(status == 0) { return GpuOffscreenStatus.Ok }
    if(status == 1) { return GpuOffscreenStatus.LoaderUnavailable }
    if(status == 2) { return GpuOffscreenStatus.InstanceFailed }
    if(status == 3) { return GpuOffscreenStatus.EnumerateFailed }
    if(status == 4) { return GpuOffscreenStatus.NoDevice }
    if(status == 5) { return GpuOffscreenStatus.UnsupportedPlatform }
    if(status == 6) { return GpuOffscreenStatus.InternalError }
    if(status == 7) { return GpuOffscreenStatus.DeviceFailed }
    if(status == 8) { return GpuOffscreenStatus.QueueFailed }
    if(status == 9) { return GpuOffscreenStatus.MemoryFailed }
    if(status == 10) { return GpuOffscreenStatus.ImageFailed }
    if(status == 11) { return GpuOffscreenStatus.RenderPassFailed }
    if(status == 12) { return GpuOffscreenStatus.FramebufferFailed }
    if(status == 13) { return GpuOffscreenStatus.CommandFailed }
    if(status == 14) { return GpuOffscreenStatus.SubmitFailed }
    if(status == 15) { return GpuOffscreenStatus.FenceFailed }
    if(status == 16) { return GpuOffscreenStatus.ReadbackFailed }
    return GpuOffscreenStatus.InvalidArgument
}

func c_offscreen_format(format : u32) : GpuOffscreenFormat {
    if(format == 37u32) { return GpuOffscreenFormat.Rgba8Unorm }
    if(format == 44u32) { return GpuOffscreenFormat.Bgra8Unorm }
    return GpuOffscreenFormat.Auto
}

func c_offscreen_select(selection : GpuOffscreenSelection) : i32 {
    switch(selection) {
        GpuOffscreenSelection.Auto => return 0i32
        GpuOffscreenSelection.Hardware => return 1i32
        GpuOffscreenSelection.Software => return 2i32
        GpuOffscreenSelection.Index => return 3i32
        default => return 0i32
    }
}

func c_offscreen_request_format(format : GpuOffscreenFormat) : i32 {
    switch(format) {
        GpuOffscreenFormat.Auto => return 0i32
        GpuOffscreenFormat.Rgba8Unorm => return 1i32
        GpuOffscreenFormat.Bgra8Unorm => return 2i32
        default => return 0i32
    }
}

func copy_loader_path(dst : *mut char, src : string_view) {
    var n = src.size()
    if(n > 255u) { n = 255u }
    var sp = src.data()
    var i = 0u
    while(i < n) {
        unsafe { dst[i] = sp[i] }
        i = i + 1u
    }
    unsafe { dst[n] = 0 as char }
}

@direct_init
public struct GpuOffscreenDesc {
    var width : u32
    var height : u32
    var clear : Color
    var selection : GpuOffscreenSelection
    var device_index : u32
    var allow_software : bool
    var format : GpuOffscreenFormat
    var loader_path : string

    @make
    public func make(width_ : u32, height_ : u32, clear_ : Color) : GpuOffscreenDesc {
        return GpuOffscreenDesc {
            width : width_, height : height_, clear : clear_,
            selection : GpuOffscreenSelection.Auto,
            device_index : 0xFFFFFFFFu32, allow_software : false,
            format : GpuOffscreenFormat.Auto, loader_path : string()
        }
    }
}

@direct_init
public struct GpuOffscreenImage {
    var status : GpuOffscreenStatus
    var width : u32
    var height : u32
    var format : GpuOffscreenFormat
    var device_index : u32
    var device_name : string
    var software : bool
    var graphics_queue_family : u32
    var graphics_queues : u32
    var queue_family_count : u32
    var memory_type_index : u32
    var bytes : u32
    var init_micros : u64
    var render_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var pixels : vector<u8>
    var message : string

    @make
    public func empty() : GpuOffscreenImage {
        return GpuOffscreenImage {
            status : GpuOffscreenStatus.InternalError, width : 0u32, height : 0u32,
            format : GpuOffscreenFormat.Auto, device_index : 0xFFFFFFFFu32,
            device_name : string(), software : false,
            graphics_queue_family : 0u32, graphics_queues : 0u32,
            queue_family_count : 0u32, memory_type_index : 0u32, bytes : 0u32,
            init_micros : 0u64, render_micros : 0u64,
            readback_micros : 0u64, total_micros : 0u64,
            pixels : vector<u8>(), message : string()
        }
    }

    public func ok(&self) : bool { return self.status == GpuOffscreenStatus.Ok }
    public func pixel_count(&self) : u32 { return self.width * self.height }
    public func bytes_expected(&self) : u32 {
        return (self.width * self.height) * 4u32
    }
    public func rgba_at(&self, x : u32, y : u32) : Color {
        if(!self.ok() || x >= self.width || y >= self.height) {
            return Color.rgba(0u8, 0u8, 0u8, 0u8)
        }
        var i = (y * self.width + x) * 4u32
        var data = self.pixels.data()
        return Color.rgba(unsafe(data[i]), unsafe(data[i + 1u32]),
                          unsafe(data[i + 2u32]), unsafe(data[i + 3u32]))
    }
    public func all_pixels_equal(&self, expected : Color) : bool {
        if(!self.ok() || self.pixels.size() != (self.bytes_expected() as usize)) {
            return false
        }
        var data = self.pixels.data()
        var count = self.width * self.height
        var i = 0u32
        while(i < count) {
            if(unsafe(data[i * 4u32]) != expected.r ||
               unsafe(data[i * 4u32 + 1u32]) != expected.g ||
               unsafe(data[i * 4u32 + 2u32]) != expected.b ||
               unsafe(data[i * 4u32 + 3u32]) != expected.a) {
                return false
            }
            i = i + 1u32
        }
        return true
    }
    public func ui_error(&self) : Option<UiError> {
        if(self.ok()) { return Option.None<UiError>() }
        return Option.Some<UiError>(UiError.make(ErrorCode.Platform, self.message.to_view()))
    }
}

func build_raw_desc(desc : &GpuOffscreenDesc) : VkOffscreenDesc {
    var raw = zeroed<VkOffscreenDesc>()
    raw.width = desc.width
    raw.height = desc.height
    // Convert through u32: a direct u8 -> float cast sign-extends under the
    // LLVM backend, so Color.rgba(64,128,192,255) would reach Vulkan as
    // 0.25,-0.50,-0.25,-0.004.
    raw.clear_r = ((desc.clear.r as u32) as float) / 255.0f
    raw.clear_g = ((desc.clear.g as u32) as float) / 255.0f
    raw.clear_b = ((desc.clear.b as u32) as float) / 255.0f
    raw.clear_a = ((desc.clear.a as u32) as float) / 255.0f
    raw.selection = c_offscreen_select(desc.selection)
    raw.device_index = desc.device_index as i32
    raw.allow_software = 0u32
    if(desc.allow_software) { raw.allow_software = 1u32 } else { raw.allow_software = 0u32 }
    raw.format = c_offscreen_request_format(desc.format)
    copy_loader_path(&raw mut raw.loader_path[0], desc.loader_path.to_view())
    return raw
}

// Real offscreen render + readback. The image is created on the selected
// Vulkan physical device, cleared through a render pass with loadOp=CLEAR,
// submitted to its graphics queue, waited on with a fence, and copied into a
// host-visible buffer. On success `pixels` is tightly packed RGBA8 (BGRA8 image
// formats are byte-swapped on readback) and every pixel is the clear color.
// This is not UI acceleration and does not set GpuProbe.renderer_implemented.
public func offscreen_clear(desc : &GpuOffscreenDesc) : GpuOffscreenImage {
    var required = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32 || required > 0xFFFFFFFFu64) {
        var bad = GpuOffscreenImage.empty()
        bad.status = GpuOffscreenStatus.InvalidArgument
        bad.message = string("width and height must be non-zero and fit a 32-bit byte count")
        return bad
    }
    // Resize the result's pixel vector in place: assigning a separate vector
    // into the result would be a bitwise copy under the LLVM backend, after
    // which the local vector's destructor frees the buffer now owned by the
    // result. The C shim writes directly into this storage.
    var out = GpuOffscreenImage.empty()
    out.pixels.resize(required as usize)
    var raw = build_raw_desc(desc)
    var result = zeroed<VkOffscreenResult>()
    var status = unsafe(ui_gpu_vk_offscreen_clear(&raw mut raw,
                          out.pixels.data() as *mut u8, required as u32,
                          &raw mut result))
    out.status = c_offscreen_status(status)
    out.width = result.width
    out.height = result.height
    out.format = c_offscreen_format(result.image_format)
    out.device_index = result.device_index
    out.device_name = c_string(&raw mut result.device_name[0])
    out.software = result.is_software != 0u32
    out.graphics_queue_family = result.graphics_queue_family
    out.graphics_queues = result.graphics_queues
    out.queue_family_count = result.queue_family_count
    out.memory_type_index = result.memory_type_index
    out.bytes = result.bytes_required
    out.init_micros = result.init_micros
    out.render_micros = result.render_micros
    out.readback_micros = result.readback_micros
    out.total_micros = result.total_micros
    out.message = c_string(&raw mut result.message[0])
    if(!out.ok()) { out.pixels.clear() }
    return out
}

// Real capability check for the offscreen primitive: runs a 4x4 clear/readback
// on the requested device class and reports device/format/queue/timings. This
// is separate from GpuProbe so the P3.10 probe/selection stays renderer-neutral.
public func offscreen_capabilities(selection : GpuOffscreenSelection,
                                   allow_software : bool) : GpuOffscreenImage {
    var desc = GpuOffscreenDesc.make(4u32, 4u32, Color.rgba(0u8, 0u8, 0u8, 255u8))
    desc.selection = selection
    desc.allow_software = allow_software
    return offscreen_clear(&desc)
}

// Boolean convenience over the real 4x4 capability run. This is the offscreen
// primitive's availability, not the UI renderer's `renderer_implemented`.
public func offscreen_available(selection : GpuOffscreenSelection,
                                allow_software : bool) : bool {
    return offscreen_capabilities(selection, allow_software).ok()
}

} // namespace ui_gpu

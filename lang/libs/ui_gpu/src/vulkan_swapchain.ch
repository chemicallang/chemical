// P3.11b Vulkan headless surface + swapchain + present binding.
//
// This is a real headless-surface/swapchain path, not the UI renderer and not
// window/WSI integration. It creates VK_EXT_headless_surface, a VK_KHR_swapchain
// on a graphics+present queue family, acquires an image, clears it through a
// render pass, optionally reads it back, and calls vkQueuePresentKHR. The
// headless presentation engine is a no-op by specification, but the acquire,
// submit and present calls and their results are real. There are no shaders,
// pipelines or UI frames (P3.11 remains open).
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

// Mirrored by the UI_GPU_SC_* status codes in vulkan_swapchain.c.
public enum GpuSwapchainStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, SurfaceFailed,
    SwapchainFailed, ExtensionUnavailable, PresentUnsupported, AcquireFailed,
    PresentFailed, MemoryFailed, ImageFailed, RenderPassFailed,
    FramebufferFailed, CommandFailed, SubmitFailed, FenceFailed,
    ReadbackFailed, InvalidArgument, BufferTooSmall
}

public enum GpuSwapchainSelection { Auto, Hardware, Software, Index }

public enum GpuSwapchainFormat { Auto, Bgra8Unorm, Rgba8Unorm, Bgra8Srgb, Rgba8Srgb }

public enum GpuSwapchainPresentMode { Auto, Fifo, Mailbox, Immediate, FifoRelaxed }

// Keep this layout in lock-step with UiGpuVkSwapchainDesc in vulkan_swapchain.c.
@repr("C")
struct VkSwapchainDesc {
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
    var present_mode : i32
    var readback : u32
    var skip_surface_ext : u32
    var skip_headless_ext : u32
    var skip_swapchain_ext : u32
    var inject_no_present : u32
    var loader_path : [256]char
}

// Keep this layout in lock-step with UiGpuVkSwapchainResult in vulkan_swapchain.c.
@repr("C")
struct VkSwapchainResult {
    var status : i32
    var width : u32
    var height : u32
    var image_format : u32
    var color_space : u32
    var present_mode : u32
    var device_index : u32
    var is_software : u32
    var surface_supported : u32
    var graphics_queue_family : u32
    var present_queue_family : u32
    var graphics_queues : u32
    var present_queues : u32
    var queue_family_count : u32
    var image_count : u32
    var acquired_index : u32
    var acquired_count : u32
    var presented_count : u32
    var readback_available : u32
    var readback_bytes : u32
    var min_image_count : u32
    var max_image_count : u32
    var min_extent_width : u32
    var min_extent_height : u32
    var max_extent_width : u32
    var max_extent_height : u32
    var current_extent_width : u32
    var current_extent_height : u32
    var supported_usage : u32
    var memory_type_index : u32
    var init_micros : u64
    var acquire_micros : u64
    var submit_micros : u64
    var present_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var device_name : [256]char
    var message : [256]char
}

@extern @no_mangle
func ui_gpu_vk_swapchain_present(desc : *mut VkSwapchainDesc, pixels : *mut u8,
                                 capacity : u32, out : *mut VkSwapchainResult) : i32

func c_swapchain_status(status : i32) : GpuSwapchainStatus {
    if(status == 0) { return GpuSwapchainStatus.Ok }
    if(status == 1) { return GpuSwapchainStatus.LoaderUnavailable }
    if(status == 2) { return GpuSwapchainStatus.InstanceFailed }
    if(status == 3) { return GpuSwapchainStatus.EnumerateFailed }
    if(status == 4) { return GpuSwapchainStatus.NoDevice }
    if(status == 5) { return GpuSwapchainStatus.UnsupportedPlatform }
    if(status == 6) { return GpuSwapchainStatus.InternalError }
    if(status == 7) { return GpuSwapchainStatus.DeviceFailed }
    if(status == 8) { return GpuSwapchainStatus.SurfaceFailed }
    if(status == 9) { return GpuSwapchainStatus.SwapchainFailed }
    if(status == 10) { return GpuSwapchainStatus.ExtensionUnavailable }
    if(status == 11) { return GpuSwapchainStatus.PresentUnsupported }
    if(status == 12) { return GpuSwapchainStatus.AcquireFailed }
    if(status == 13) { return GpuSwapchainStatus.PresentFailed }
    if(status == 14) { return GpuSwapchainStatus.MemoryFailed }
    if(status == 15) { return GpuSwapchainStatus.ImageFailed }
    if(status == 16) { return GpuSwapchainStatus.RenderPassFailed }
    if(status == 17) { return GpuSwapchainStatus.FramebufferFailed }
    if(status == 18) { return GpuSwapchainStatus.CommandFailed }
    if(status == 19) { return GpuSwapchainStatus.SubmitFailed }
    if(status == 20) { return GpuSwapchainStatus.FenceFailed }
    if(status == 21) { return GpuSwapchainStatus.ReadbackFailed }
    if(status == 22) { return GpuSwapchainStatus.InvalidArgument }
    if(status == 23) { return GpuSwapchainStatus.BufferTooSmall }
    return GpuSwapchainStatus.InvalidArgument
}

func c_swapchain_format(format : u32) : GpuSwapchainFormat {
    if(format == 37u32) { return GpuSwapchainFormat.Rgba8Unorm }
    if(format == 44u32) { return GpuSwapchainFormat.Bgra8Unorm }
    if(format == 43u32) { return GpuSwapchainFormat.Rgba8Srgb }
    if(format == 50u32) { return GpuSwapchainFormat.Bgra8Srgb }
    return GpuSwapchainFormat.Auto
}

func c_swapchain_present_mode(mode : u32) : GpuSwapchainPresentMode {
    if(mode == 2u32) { return GpuSwapchainPresentMode.Fifo }
    if(mode == 1u32) { return GpuSwapchainPresentMode.Mailbox }
    if(mode == 0u32) { return GpuSwapchainPresentMode.Immediate }
    if(mode == 3u32) { return GpuSwapchainPresentMode.FifoRelaxed }
    return GpuSwapchainPresentMode.Auto
}

func c_swapchain_select(selection : GpuSwapchainSelection) : i32 {
    switch(selection) {
        GpuSwapchainSelection.Auto => return 0i32
        GpuSwapchainSelection.Hardware => return 1i32
        GpuSwapchainSelection.Software => return 2i32
        GpuSwapchainSelection.Index => return 3i32
        default => return 0i32
    }
}

func c_swapchain_request_format(format : GpuSwapchainFormat) : i32 {
    switch(format) {
        GpuSwapchainFormat.Auto => return 0i32
        GpuSwapchainFormat.Bgra8Unorm => return 1i32
        GpuSwapchainFormat.Rgba8Unorm => return 2i32
        GpuSwapchainFormat.Bgra8Srgb => return 3i32
        GpuSwapchainFormat.Rgba8Srgb => return 4i32
        default => return 0i32
    }
}

func c_swapchain_request_present_mode(mode : GpuSwapchainPresentMode) : i32 {
    switch(mode) {
        GpuSwapchainPresentMode.Auto => return 0i32
        GpuSwapchainPresentMode.Fifo => return 1i32
        GpuSwapchainPresentMode.Mailbox => return 2i32
        GpuSwapchainPresentMode.Immediate => return 3i32
        GpuSwapchainPresentMode.FifoRelaxed => return 4i32
        default => return 0i32
    }
}

@direct_init
public struct GpuSwapchainDesc {
    var width : u32
    var height : u32
    var clear : Color
    var selection : GpuSwapchainSelection
    var device_index : u32
    var allow_software : bool
    var format : GpuSwapchainFormat
    var present_mode : GpuSwapchainPresentMode
    var readback : bool
    var skip_surface_ext : bool
    var skip_headless_ext : bool
    var skip_swapchain_ext : bool
    var inject_no_present : bool
    var loader_path : string

    @make
    public func make(width_ : u32, height_ : u32, clear_ : Color) : GpuSwapchainDesc {
        return GpuSwapchainDesc {
            width : width_, height : height_, clear : clear_,
            selection : GpuSwapchainSelection.Auto,
            device_index : 0xFFFFFFFFu32, allow_software : false,
            format : GpuSwapchainFormat.Auto,
            present_mode : GpuSwapchainPresentMode.Auto,
            readback : true, skip_surface_ext : false,
            skip_headless_ext : false, skip_swapchain_ext : false,
            inject_no_present : false, loader_path : string()
        }
    }
}

@direct_init
public struct GpuSwapchainFrame {
    var status : GpuSwapchainStatus
    var width : u32
    var height : u32
    var format : GpuSwapchainFormat
    var color_space : u32
    var present_mode : GpuSwapchainPresentMode
    var device_index : u32
    var device_name : string
    var software : bool
    var surface_supported : bool
    var graphics_queue_family : u32
    var present_queue_family : u32
    var graphics_queues : u32
    var present_queues : u32
    var queue_family_count : u32
    var image_count : u32
    var acquired_index : u32
    var acquired_count : u32
    var presented_count : u32
    var readback_available : bool
    var readback_bytes : u32
    var min_image_count : u32
    var max_image_count : u32
    var min_extent_width : u32
    var min_extent_height : u32
    var max_extent_width : u32
    var max_extent_height : u32
    var current_extent_width : u32
    var current_extent_height : u32
    var supported_usage : u32
    var memory_type_index : u32
    var init_micros : u64
    var acquire_micros : u64
    var submit_micros : u64
    var present_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var pixels : vector<u8>
    var message : string

    @make
    public func empty() : GpuSwapchainFrame {
        return GpuSwapchainFrame {
            status : GpuSwapchainStatus.InternalError, width : 0u32,
            height : 0u32, format : GpuSwapchainFormat.Auto,
            color_space : 0u32, present_mode : GpuSwapchainPresentMode.Auto,
            device_index : 0xFFFFFFFFu32, device_name : string(),
            software : false, surface_supported : false,
            graphics_queue_family : 0u32, present_queue_family : 0u32,
            graphics_queues : 0u32, present_queues : 0u32,
            queue_family_count : 0u32, image_count : 0u32,
            acquired_index : 0u32, acquired_count : 0u32,
            presented_count : 0u32, readback_available : false,
            readback_bytes : 0u32, min_image_count : 0u32,
            max_image_count : 0u32, min_extent_width : 0u32,
            min_extent_height : 0u32, max_extent_width : 0u32,
            max_extent_height : 0u32, current_extent_width : 0u32,
            current_extent_height : 0u32, supported_usage : 0u32,
            memory_type_index : 0u32, init_micros : 0u64,
            acquire_micros : 0u64, submit_micros : 0u64,
            present_micros : 0u64, readback_micros : 0u64,
            total_micros : 0u64, pixels : vector<u8>(), message : string()
        }
    }

    public func ok(&self) : bool { return self.status == GpuSwapchainStatus.Ok }
    public func presented(&self) : bool { return self.presented_count > 0u32 }
    public func pixel_count(&self) : u32 { return self.width * self.height }
    public func bytes_expected(&self) : u32 {
        return (self.width * self.height) * 4u32
    }
    public func rgba_at(&self, x : u32, y : u32) : Color {
        if(!self.ok() || !self.readback_available ||
           x >= self.width || y >= self.height) {
            return Color.rgba(0u8, 0u8, 0u8, 0u8)
        }
        var i = (y * self.width + x) * 4u32
        var data = self.pixels.data()
        return Color.rgba(unsafe(data[i]), unsafe(data[i + 1u32]),
                          unsafe(data[i + 2u32]), unsafe(data[i + 3u32]))
    }
    public func all_pixels_equal(&self, expected : Color) : bool {
        if(!self.ok() || !self.readback_available ||
           self.pixels.size() != (self.readback_bytes as usize) ||
           self.readback_bytes != self.bytes_expected()) {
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

func build_raw_swapchain_desc(desc : &GpuSwapchainDesc) : VkSwapchainDesc {
    var raw = zeroed<VkSwapchainDesc>()
    raw.width = desc.width
    raw.height = desc.height
    // Convert through u32: direct u8 -> float casts were sign-extended under
    // the LLVM backend before the P3.11a compiler fix.
    raw.clear_r = ((desc.clear.r as u32) as float) / 255.0f
    raw.clear_g = ((desc.clear.g as u32) as float) / 255.0f
    raw.clear_b = ((desc.clear.b as u32) as float) / 255.0f
    raw.clear_a = ((desc.clear.a as u32) as float) / 255.0f
    raw.selection = c_swapchain_select(desc.selection)
    raw.device_index = desc.device_index as i32
    if(desc.allow_software) { raw.allow_software = 1u32 } else { raw.allow_software = 0u32 }
    raw.format = c_swapchain_request_format(desc.format)
    raw.present_mode = c_swapchain_request_present_mode(desc.present_mode)
    if(desc.readback) { raw.readback = 1u32 } else { raw.readback = 0u32 }
    if(desc.skip_surface_ext) { raw.skip_surface_ext = 1u32 } else { raw.skip_surface_ext = 0u32 }
    if(desc.skip_headless_ext) { raw.skip_headless_ext = 1u32 } else { raw.skip_headless_ext = 0u32 }
    if(desc.skip_swapchain_ext) { raw.skip_swapchain_ext = 1u32 } else { raw.skip_swapchain_ext = 0u32 }
    if(desc.inject_no_present) { raw.inject_no_present = 1u32 } else { raw.inject_no_present = 0u32 }
    copy_loader_path(&raw mut raw.loader_path[0], desc.loader_path.to_view())
    return raw
}

// Real headless surface + swapchain acquire, clear, optional readback, and
// vkQueuePresentKHR. This is not UI acceleration and does not set
// GpuProbe.renderer_implemented.
public func swapchain_present(desc : &GpuSwapchainDesc) : GpuSwapchainFrame {
    var required = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32 || required > 0xFFFFFFFFu64) {
        var bad = GpuSwapchainFrame.empty()
        bad.status = GpuSwapchainStatus.InvalidArgument
        bad.message = string("width and height must be non-zero and fit a 32-bit byte count")
        return bad
    }
    var out = GpuSwapchainFrame.empty()
    if(desc.readback) {
        // The C shim writes directly into this storage; assigning a separate
        // vector into the result would be a bitwise copy under the LLVM backend.
        out.pixels.resize(required as usize)
    }
    var raw = build_raw_swapchain_desc(desc)
    var result = zeroed<VkSwapchainResult>()
    var capacity = 0u32
    var pixel_ptr : *mut u8 = null
    if(desc.readback) {
        capacity = required as u32
        pixel_ptr = out.pixels.data() as *mut u8
    }
    var status = unsafe(ui_gpu_vk_swapchain_present(&raw mut raw, pixel_ptr,
                          capacity, &raw mut result))
    out.status = c_swapchain_status(status)
    out.width = result.width
    out.height = result.height
    out.format = c_swapchain_format(result.image_format)
    out.color_space = result.color_space
    out.present_mode = c_swapchain_present_mode(result.present_mode)
    out.device_index = result.device_index
    out.device_name = c_string(&raw mut result.device_name[0])
    out.software = result.is_software != 0u32
    out.surface_supported = result.surface_supported != 0u32
    out.graphics_queue_family = result.graphics_queue_family
    out.present_queue_family = result.present_queue_family
    out.graphics_queues = result.graphics_queues
    out.present_queues = result.present_queues
    out.queue_family_count = result.queue_family_count
    out.image_count = result.image_count
    out.acquired_index = result.acquired_index
    out.acquired_count = result.acquired_count
    out.presented_count = result.presented_count
    out.readback_available = result.readback_available != 0u32
    out.readback_bytes = result.readback_bytes
    out.min_image_count = result.min_image_count
    out.max_image_count = result.max_image_count
    out.min_extent_width = result.min_extent_width
    out.min_extent_height = result.min_extent_height
    out.max_extent_width = result.max_extent_width
    out.max_extent_height = result.max_extent_height
    out.current_extent_width = result.current_extent_width
    out.current_extent_height = result.current_extent_height
    out.supported_usage = result.supported_usage
    out.memory_type_index = result.memory_type_index
    out.init_micros = result.init_micros
    out.acquire_micros = result.acquire_micros
    out.submit_micros = result.submit_micros
    out.present_micros = result.present_micros
    out.readback_micros = result.readback_micros
    out.total_micros = result.total_micros
    out.message = c_string(&raw mut result.message[0])
    if(out.ok() && out.readback_available) {
        out.pixels.resize(out.readback_bytes as usize)
    } else {
        out.pixels.clear()
    }
    return out
}

// Runs the same real headless surface + swapchain + present path at 4x4 and
// reports the actual format/extent/present mode. This is the swapchain
// primitive's availability, not the UI renderer's `renderer_implemented`.
public func swapchain_capabilities(selection : GpuSwapchainSelection,
                                   allow_software : bool) : GpuSwapchainFrame {
    var desc = GpuSwapchainDesc.make(4u32, 4u32, Color.rgba(0u8, 0u8, 0u8, 255u8))
    desc.selection = selection
    desc.allow_software = allow_software
    return swapchain_present(&desc)
}

public func swapchain_available(selection : GpuSwapchainSelection,
                                allow_software : bool) : bool {
    return swapchain_capabilities(selection, allow_software).ok()
}

} // namespace ui_gpu

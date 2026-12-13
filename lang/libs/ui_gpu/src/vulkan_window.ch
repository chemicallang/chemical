// P3.11c real windowed Vulkan WSI surface + swapchain + present binding.
//
// Additive to the P3.11b headless primitive: the caller passes the native
// display/window handles owned by a live host window (GDK Wayland
// `wl_display`/`wl_surface` or GDK X11 `Display`/XID), and this binding creates
// a real VK_KHR_wayland_surface / VK_KHR_xlib_surface, swapchain, clears an
// acquired image, optionally reads it back, submits, and calls
// vkQueuePresentKHR on the real window. It does not render UI, has no shaders or
// pipelines, and never sets GpuProbe.renderer_implemented.
using std::Option;
using std::string;
using std::vector;

public namespace ui_gpu {

// Native window-system backend for the WSI surface. `Auto` picks Wayland when
// both Wayland handles are non-null, otherwise X11; it never invents a handle.
public enum GpuWindowSurfaceBackend { Auto, Wayland, X11 }

// Keep this layout in lock-step with UiGpuVkWindowDesc in vulkan_window.c.
@repr("C")
struct VkWindowDesc {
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
    var frames : u32
    var backend : i32
    var skip_surface_ext : u32
    var skip_backend_ext : u32
    var skip_swapchain_ext : u32
    var wl_display : u64
    var wl_surface : u64
    var x11_display : u64
    var x11_window : u64
    var loader_path : [256]char
}

// Keep this layout in lock-step with UiGpuVkWindowResult in vulkan_window.c.
@repr("C")
struct VkWindowResult {
    var status : i32
    var backend : u32
    var wayland_ext_present : u32
    var xlib_ext_present : u32
    var surface_created : u32
    var width : u32
    var height : u32
    var image_format : u32
    var color_space : u32
    var present_mode : u32
    var composite_alpha : u32
    var current_transform : u32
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
    var frames_requested : u32
    var frames_acquired : u32
    var frames_presented : u32
    var acquired_count : u32
    var presented_count : u32
    var out_of_date_count : u32
    var suboptimal_count : u32
    var recreated_count : u32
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
    var format_count : u32
    var present_mode_count : u32
    var memory_type_index : u32
    var last_present_result : i32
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
func ui_gpu_vk_window_present(desc : *mut VkWindowDesc, pixels : *mut u8,
                              capacity : u32, out : *mut VkWindowResult) : i32

@direct_init
public struct GpuWindowDesc {
    var width : u32
    var height : u32
    var clear : Color
    var selection : GpuSwapchainSelection
    var device_index : u32
    var allow_software : bool
    var format : GpuSwapchainFormat
    var present_mode : GpuSwapchainPresentMode
    var readback : bool
    var frames : u32
    var backend : GpuWindowSurfaceBackend
    var wl_display : u64
    var wl_surface : u64
    var x11_display : u64
    var x11_window : u64
    var skip_surface_ext : bool
    var skip_backend_ext : bool
    var skip_swapchain_ext : bool
    var loader_path : string

    @make
    public func make(width_ : u32, height_ : u32, clear_ : Color) : GpuWindowDesc {
        return GpuWindowDesc {
            width : width_, height : height_, clear : clear_,
            selection : GpuSwapchainSelection.Auto,
            device_index : 0xFFFFFFFFu32, allow_software : false,
            format : GpuSwapchainFormat.Auto,
            present_mode : GpuSwapchainPresentMode.Auto,
            readback : true, frames : 2u32,
            backend : GpuWindowSurfaceBackend.Auto,
            wl_display : 0u64, wl_surface : 0u64,
            x11_display : 0u64, x11_window : 0u64,
            skip_surface_ext : false, skip_backend_ext : false,
            skip_swapchain_ext : false, loader_path : string()
        }
    }
}

@direct_init
public struct GpuWindowFrame {
    var status : GpuSwapchainStatus
    var backend : GpuWindowSurfaceBackend
    var wayland_surface_extension : bool
    var xlib_surface_extension : bool
    var surface_created : bool
    var width : u32
    var height : u32
    var format : GpuSwapchainFormat
    var color_space : u32
    var present_mode : GpuSwapchainPresentMode
    var composite_alpha : u32
    var current_transform : u32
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
    var frames_requested : u32
    var frames_acquired : u32
    var frames_presented : u32
    var acquired_count : u32
    var presented_count : u32
    var out_of_date_count : u32
    var suboptimal_count : u32
    var recreated_count : u32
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
    var format_count : u32
    var present_mode_count : u32
    var memory_type_index : u32
    var last_present_result : i32
    var init_micros : u64
    var acquire_micros : u64
    var submit_micros : u64
    var present_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var pixels : vector<u8>
    var message : string

    @make
    public func empty() : GpuWindowFrame {
        return GpuWindowFrame {
            status : GpuSwapchainStatus.InternalError, backend : GpuWindowSurfaceBackend.Auto,
            wayland_surface_extension : false, xlib_surface_extension : false,
            surface_created : false, width : 0u32, height : 0u32,
            format : GpuSwapchainFormat.Auto, color_space : 0u32,
            present_mode : GpuSwapchainPresentMode.Auto,
            composite_alpha : 0u32, current_transform : 0u32,
            device_index : 0xFFFFFFFFu32, device_name : string(),
            software : false, surface_supported : false,
            graphics_queue_family : 0u32, present_queue_family : 0u32,
            graphics_queues : 0u32, present_queues : 0u32,
            queue_family_count : 0u32, image_count : 0u32,
            acquired_index : 0u32, frames_requested : 0u32,
            frames_acquired : 0u32, frames_presented : 0u32,
            acquired_count : 0u32, presented_count : 0u32,
            out_of_date_count : 0u32, suboptimal_count : 0u32,
            recreated_count : 0u32, readback_available : false,
            readback_bytes : 0u32, min_image_count : 0u32,
            max_image_count : 0u32, min_extent_width : 0u32,
            min_extent_height : 0u32, max_extent_width : 0u32,
            max_extent_height : 0u32, current_extent_width : 0u32,
            current_extent_height : 0u32, supported_usage : 0u32,
            format_count : 0u32, present_mode_count : 0u32,
            memory_type_index : 0u32, last_present_result : 0i32,
            init_micros : 0u64, acquire_micros : 0u64, submit_micros : 0u64,
            present_micros : 0u64, readback_micros : 0u64, total_micros : 0u64,
            pixels : vector<u8>(), message : string()
        }
    }

    public func ok(&self) : bool { return self.status == GpuSwapchainStatus.Ok }
    public func presented(&self) : bool { return self.frames_presented > 0u32 }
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

func c_window_backend(backend : GpuWindowSurfaceBackend) : i32 {
    switch(backend) {
        GpuWindowSurfaceBackend.Auto => return 0i32
        GpuWindowSurfaceBackend.Wayland => return 1i32
        GpuWindowSurfaceBackend.X11 => return 2i32
        default => return 0i32
    }
}

func c_window_backend_from(value : u32) : GpuWindowSurfaceBackend {
    if(value == 1u32) { return GpuWindowSurfaceBackend.Wayland }
    if(value == 2u32) { return GpuWindowSurfaceBackend.X11 }
    return GpuWindowSurfaceBackend.Auto
}

func build_raw_window_desc(desc : &GpuWindowDesc) : VkWindowDesc {
    var raw = zeroed<VkWindowDesc>()
    raw.width = desc.width
    raw.height = desc.height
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
    raw.frames = desc.frames
    raw.backend = c_window_backend(desc.backend)
    if(desc.skip_surface_ext) { raw.skip_surface_ext = 1u32 } else { raw.skip_surface_ext = 0u32 }
    if(desc.skip_backend_ext) { raw.skip_backend_ext = 1u32 } else { raw.skip_backend_ext = 0u32 }
    if(desc.skip_swapchain_ext) { raw.skip_swapchain_ext = 1u32 } else { raw.skip_swapchain_ext = 0u32 }
    raw.wl_display = desc.wl_display
    raw.wl_surface = desc.wl_surface
    raw.x11_display = desc.x11_display
    raw.x11_window = desc.x11_window
    copy_loader_path(&raw mut raw.loader_path[0], desc.loader_path.to_view())
    return raw
}

func fill_window_frame(out : &mut GpuWindowFrame, result : &mut VkWindowResult) {
    out.status = c_swapchain_status(result.status)
    out.backend = c_window_backend_from(result.backend)
    out.wayland_surface_extension = result.wayland_ext_present != 0u32
    out.xlib_surface_extension = result.xlib_ext_present != 0u32
    out.surface_created = result.surface_created != 0u32
    out.width = result.width
    out.height = result.height
    out.format = c_swapchain_format(result.image_format)
    out.color_space = result.color_space
    out.present_mode = c_swapchain_present_mode(result.present_mode)
    out.composite_alpha = result.composite_alpha
    out.current_transform = result.current_transform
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
    out.frames_requested = result.frames_requested
    out.frames_acquired = result.frames_acquired
    out.frames_presented = result.frames_presented
    out.acquired_count = result.acquired_count
    out.presented_count = result.presented_count
    out.out_of_date_count = result.out_of_date_count
    out.suboptimal_count = result.suboptimal_count
    out.recreated_count = result.recreated_count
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
    out.format_count = result.format_count
    out.present_mode_count = result.present_mode_count
    out.memory_type_index = result.memory_type_index
    out.last_present_result = result.last_present_result
    out.init_micros = result.init_micros
    out.acquire_micros = result.acquire_micros
    out.submit_micros = result.submit_micros
    out.present_micros = result.present_micros
    out.readback_micros = result.readback_micros
    out.total_micros = result.total_micros
    out.message = c_string(&raw mut result.message[0])
}

// Real native-window surface + swapchain acquire, clear, optional readback,
// submit and vkQueuePresentKHR. `desc` must carry the live host window's
// handles; nothing is fabricated. This does not set
// GpuProbe.renderer_implemented.
//
// A window surface may have a fixed `currentExtent` larger than the caller's
// logical size (e.g. a HiDPI X11 XID). The C shim reports BufferTooSmall with
// the actual extent before creating the device; this wrapper grows the pixel
// buffer once and retries the whole real present path at that extent.
public func window_present(desc : &GpuWindowDesc) : GpuWindowFrame {
    var required = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32 || required > 0xFFFFFFFFu64) {
        var bad = GpuWindowFrame.empty()
        bad.status = GpuSwapchainStatus.InvalidArgument
        bad.message = string("width and height must be non-zero and fit a 32-bit byte count")
        return bad
    }
    var out = GpuWindowFrame.empty()
    if(desc.readback) {
        // The C shim writes directly into this storage; assigning a separate
        // vector into the result would be a bitwise copy under the LLVM backend.
        out.pixels.resize(required as usize)
    }
    var raw = build_raw_window_desc(desc)
    var result = zeroed<VkWindowResult>()
    var capacity = 0u32
    var pixel_ptr : *mut u8 = null
    if(desc.readback) {
        capacity = required as u32
        pixel_ptr = out.pixels.data() as *mut u8
    }
    var status = unsafe(ui_gpu_vk_window_present(&raw mut raw, pixel_ptr,
                        capacity, &raw mut result))
    if(status == 23 && desc.readback && result.readback_bytes > 0u32) {
        out.pixels.resize(result.readback_bytes as usize)
        pixel_ptr = out.pixels.data() as *mut u8
        status = unsafe(ui_gpu_vk_window_present(&raw mut raw, pixel_ptr,
                            result.readback_bytes, &raw mut result))
    }
    fill_window_frame(&mut out, &mut result)
    if(out.ok() && out.readback_available) {
        out.pixels.resize(out.readback_bytes as usize)
    } else {
        out.pixels.clear()
    }
    return out
}

} // namespace ui_gpu

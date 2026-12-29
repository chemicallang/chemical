// P3.11b/P9.3 Vulkan headless surface + swapchain + present primitive.
//
// This is a real headless-surface/swapchain path, not the UI renderer and not
// window/WSI integration. It creates VK_EXT_headless_surface, a VK_KHR_swapchain
// on a graphics+present queue family, acquires an image, clears it through a
// render pass, optionally reads it back, and calls vkQueuePresentKHR. The
// headless presentation engine is a no-op by specification, but the acquire,
// submit and present calls and their results are real. There are no shaders,
// pipelines or UI frames (P3.11 remains open).
//
// The implementation is Chemical-only: the shared dynamic loader, Vulkan ABI
// subset, instance creation and logical-device entry-point table live in
// src/vulkan_dyn.ch. There is no C shim and no Vulkan development header
// dependency.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

public enum GpuSwapchainStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, SurfaceFailed,
    SwapchainFailed, ExtensionUnavailable, PresentUnsupported, AcquireFailed,
    PresentFailed, MemoryFailed, ImageFailed, RenderPassFailed,
    FramebufferFailed, CommandFailed, SubmitFailed, FenceFailed,
    ReadbackFailed, InvalidArgument, BufferTooSmall, DeviceLost, OutOfMemory
}

public enum GpuSwapchainSelection { Auto, Hardware, Software, Index }

public enum GpuSwapchainFormat { Auto, Bgra8Unorm, Rgba8Unorm, Bgra8Srgb, Rgba8Srgb }

public enum GpuSwapchainPresentMode { Auto, Fifo, Mailbox, Immediate, FifoRelaxed }

// ── small helpers ───────────────────────────────────────────────────────────

func swapchain_elapsed_micros(started : &std::chrono::Instant) : u64 {
    return started.elapsed().as_micros() as u64
}

func swapchain_fail(out : &mut GpuSwapchainFrame, status : GpuSwapchainStatus,
                    message : string_view, started : &std::chrono::Instant) {
    out.status = status
    out.message = string(message)
    out.total_micros = swapchain_elapsed_micros(started)
}

func swapchain_vk_message(base : string_view, vk : i32) : string {
    var msg = string(base)
    msg.append_view(" (vk=")
    msg.append_integer(vk as bigint)
    msg.append(')')
    return msg
}

func swapchain_note(buf : &mut string, text : string_view) {
    if(buf.size() > 0u) { buf.append_view(" ") }
    buf.append_view(&text)
}

func swapchain_format_enum(format : u32) : GpuSwapchainFormat {
    if(format == 37u32) { return GpuSwapchainFormat.Rgba8Unorm }
    if(format == 44u32) { return GpuSwapchainFormat.Bgra8Unorm }
    if(format == 43u32) { return GpuSwapchainFormat.Rgba8Srgb }
    if(format == 50u32) { return GpuSwapchainFormat.Bgra8Srgb }
    return GpuSwapchainFormat.Auto
}

func swapchain_present_mode_enum(mode : u32) : GpuSwapchainPresentMode {
    if(mode == 2u32) { return GpuSwapchainPresentMode.Fifo }
    if(mode == 1u32) { return GpuSwapchainPresentMode.Mailbox }
    if(mode == 0u32) { return GpuSwapchainPresentMode.Immediate }
    if(mode == 3u32) { return GpuSwapchainPresentMode.FifoRelaxed }
    return GpuSwapchainPresentMode.Auto
}

func swapchain_color_channel(value : u8) : float {
    // Convert through u32: a direct u8 -> float cast sign-extends under the
    // LLVM backend.
    return ((value as u32) as float) / 255.0f
}

// Status/selection/format/present-mode mappings shared with the other GPU
// primitives' Chemical wrappers (window WSI, texture). They describe the same
// P3.11b ABI the C shims used, so keeping them avoids duplicating the mapping.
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

func swapchain_apply_load_error(out : &mut GpuSwapchainFrame, err : &VkLoadError,
                                requested : bool, started : &std::chrono::Instant) {
    switch(err) {
        UnsupportedPlatform() => {
            swapchain_fail(out, GpuSwapchainStatus.UnsupportedPlatform,
                           "dlopen is unavailable on this platform", started)
        }
        LoaderUnavailable(detail) => {
            if(requested) {
                swapchain_fail(out, GpuSwapchainStatus.LoaderUnavailable,
                               "requested Vulkan loader path could not be loaded", started)
            } else {
                swapchain_fail(out, GpuSwapchainStatus.LoaderUnavailable, detail.to_view(), started)
            }
        }
        MissingSymbol(_) => {
            swapchain_fail(out, GpuSwapchainStatus.LoaderUnavailable,
                           "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", started)
        }
    }
}

// ── public descriptors (unchanged P3.11b API) ───────────────────────────────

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
    // Test/diagnostic hook: inject a driver VK_ERROR_DEVICE_LOST result.
    var inject_device_lost : bool
    var inject_device_lost_acquire_count : u8
    var inject_device_lost_present_count : u8
    var inject_out_of_memory_acquire_count : u8
    var inject_out_of_memory_present_count : u8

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
            inject_no_present : false, loader_path : string(),
            inject_device_lost : false,
            inject_device_lost_acquire_count : 0u8,
            inject_device_lost_present_count : 0u8,
            inject_out_of_memory_acquire_count : 0u8,
            inject_out_of_memory_present_count : 0u8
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
    var cpu_fallback : bool
    var gpu_attempts : u32
    var gpu_last_status : GpuSwapchainStatus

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
            total_micros : 0u64, pixels : vector<u8>(), message : string(),
            cpu_fallback : false, gpu_attempts : 0u32,
            gpu_last_status : GpuSwapchainStatus.Ok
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

// ── swapchain resources + cleanup ───────────────────────────────────────────
//
// One guard owns the surface, every device-level handle and the resolved entry
// points. Its destructor is the single cleanup path, so every early return
// releases exactly what was created (reverse creation order) and always
// destroys the device before the instance guard and loader locals.
struct VkSwapchainContext {
    var instance : *mut void
    var device : *mut void
    var surface : VkSurfaceKHR
    var swapchain : VkSwapchainKHR
    var view : *mut void
    var render_pass : *mut void
    var framebuffer : *mut void
    var pool : *mut void
    var cmd : *mut void
    var readback_buffer : *mut void
    var readback_memory : *mut void
    var fence : *mut void
    var image_available : VkSemaphore
    var render_finished : VkSemaphore
    var mapped : *mut void
    var swapchain_images : [16]*mut void
    var swapchain_image_count : u32
    var win32_window : *mut void

    var destroy_surface : PFN_vkDestroySurfaceKHR
    var fns : VkDeviceFunctions

    @delete
    func delete(&mut self) {
        if(self.mapped != null && self.fns.unmap_memory != null) {
            unsafe { self.fns.unmap_memory(self.device, self.readback_memory) }
            self.mapped = null
        }
        if(self.device != null) {
            unsafe {
                if(self.fns.device_wait_idle != null) {
                    var _ = self.fns.device_wait_idle(self.device)
                }
                if(self.fence != null && self.fns.destroy_fence != null) {
                    self.fns.destroy_fence(self.device, self.fence, null)
                }
                if(self.image_available != 0u64 && self.fns.destroy_semaphore != null) {
                    self.fns.destroy_semaphore(self.device, self.image_available, null)
                }
                if(self.render_finished != 0u64 && self.fns.destroy_semaphore != null) {
                    self.fns.destroy_semaphore(self.device, self.render_finished, null)
                }
                if(self.pool != null && self.fns.destroy_command_pool != null) {
                    self.fns.destroy_command_pool(self.device, self.pool, null)
                }
                if(self.readback_buffer != null && self.fns.destroy_buffer != null) {
                    self.fns.destroy_buffer(self.device, self.readback_buffer, null)
                }
                if(self.readback_memory != null && self.fns.free_memory != null) {
                    self.fns.free_memory(self.device, self.readback_memory, null)
                }
                if(self.framebuffer != null && self.fns.destroy_framebuffer != null) {
                    self.fns.destroy_framebuffer(self.device, self.framebuffer, null)
                }
                if(self.view != null && self.fns.destroy_image_view != null) {
                    self.fns.destroy_image_view(self.device, self.view, null)
                }
                if(self.render_pass != null && self.fns.destroy_render_pass != null) {
                    self.fns.destroy_render_pass(self.device, self.render_pass, null)
                }
                if(self.swapchain != 0u64 && self.fns.destroy_swapchain != null) {
                    self.fns.destroy_swapchain(self.device, self.swapchain, null)
                }
                if(self.fns.destroy_device != null) {
                    self.fns.destroy_device(self.device, null)
                }
            }
            self.device = null
        }
        if(self.surface != 0u64 && self.instance != null && self.destroy_surface != null) {
            unsafe { self.destroy_surface(self.instance, self.surface, null) }
            self.surface = 0u64
        }
        comptime if(def.windows) {
            if(self.win32_window != null) {
                unsafe(win32_headless_destroy(self.win32_window))
                self.win32_window = null
            }
        }
    }
}

func swapchain_image_barrier(fns : &VkDeviceFunctions, cmd : *mut void, image : *mut void,
                             old_layout : u32, new_layout : u32,
                             src_stage : VkPipelineStageFlags, dst_stage : VkPipelineStageFlags,
                             src_access : VkAccessFlags, dst_access : VkAccessFlags) {
    var barrier = zeroed<VkImageMemoryBarrier>()
    barrier.s_type = VkStructureType.ImageMemoryBarrier
    barrier.src_access_mask = src_access
    barrier.dst_access_mask = dst_access
    barrier.old_layout = old_layout
    barrier.new_layout = new_layout
    barrier.src_queue_family_index = VK_QUEUE_FAMILY_IGNORED
    barrier.dst_queue_family_index = VK_QUEUE_FAMILY_IGNORED
    barrier.image = image
    barrier.subresource_range.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
    barrier.subresource_range.base_mip_level = 0u32
    barrier.subresource_range.level_count = 1u32
    barrier.subresource_range.base_array_layer = 0u32
    barrier.subresource_range.layer_count = 1u32
    unsafe {
        fns.cmd_pipeline_barrier(cmd, src_stage, dst_stage, 0u32,
                                 0u32, null, 0u32, null, 1u32, &raw mut barrier)
    }
}

// ── real headless surface + swapchain + present ─────────────────────────────

// Create a real headless surface and swapchain, acquire one image, clear it
// through a render pass, optionally read it back into tightly packed RGBA8
// bytes (BGRA8 image formats are byte-swapped on readback), submit with fences
// and real semaphores, and call vkQueuePresentKHR. OUT_OF_DATE and SUBOPTIMAL
// are handled exactly as the former C path: SUBOPTIMAL succeeds, OUT_OF_DATE
// fails with a typed AcquireFailed/PresentFailed status (this primitive does
// not recreate on resize; the window WSI path does).
//
// This is not UI acceleration and does not set GpuProbe.renderer_implemented.
struct SwapchainInjectState {
    var acquire_lost : bool
    var acquire_oom : bool
    var present_lost : bool
    var present_oom : bool
}

func swapchain_present_impl(desc : &GpuSwapchainDesc,
                            inject : SwapchainInjectState) : GpuSwapchainFrame {
    var started = std::chrono::Instant.now()
    var out = GpuSwapchainFrame.empty()

    if(desc.width == 0u32 || desc.height == 0u32) {
        swapchain_fail(&mut out, GpuSwapchainStatus.InvalidArgument,
                       "width and height must be non-zero", &started)
        return out
    }
    if(desc.width > VK_SC_MAX_DIMENSION || desc.height > VK_SC_MAX_DIMENSION) {
        swapchain_fail(&mut out, GpuSwapchainStatus.InvalidArgument,
                       "swapchain exceeds the supported 16384x16384 bound", &started)
        return out
    }
    var required64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(required64 > 0xFFFFFFFFu64) {
        swapchain_fail(&mut out, GpuSwapchainStatus.InvalidArgument,
                       "swapchain byte count exceeds the 32-bit result bound", &started)
        return out
    }

    if(!vulkan_probe_layout_ok() || !vulkan_offscreen_layout_ok() ||
       !vulkan_swapchain_layout_ok()) {
        swapchain_fail(&mut out, GpuSwapchainStatus.InternalError,
                       "Vulkan ABI layout mismatch", &started)
        return out
    }
    if(!vulkan_dyn_supported()) {
        swapchain_fail(&mut out, GpuSwapchainStatus.UnsupportedPlatform,
                       "dlopen is unavailable on this platform", &started)
        return out
    }

    var requested_loader = desc.loader_path.size() > 0u
    var opened = open_vulkan_loader(desc.loader_path.to_view())
    if(opened.is_err()) {
        var Err(load_err) = opened else return out
        swapchain_apply_load_error(&mut out, &load_err, requested_loader, &started)
        return out
    }
    var Ok(loader) = opened else return out
    if(loader.get_device_proc == null) {
        swapchain_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable,
                       "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", &started)
        return out
    }

    // Instance extensions: the headless path needs both VK_KHR_surface and
    // VK_EXT_headless_surface.
    var enumerate_instance_ext_raw = instance_proc_or_null(&loader, null, "vkEnumerateInstanceExtensionProperties\0" as *char)
    if(enumerate_instance_ext_raw == null) {
        swapchain_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable,
                       "Vulkan loader is missing vkEnumerateInstanceExtensionProperties", &started)
        return out
    }
    var enumerate_instance_ext = enumerate_instance_ext_raw as PFN_vkEnumerateInstanceExtensionProperties
    var instance_exts = zeroed<[128]VkExtensionProperties>()
    var ext_count : u32 = 0u32
    var result = unsafe(enumerate_instance_ext(null, &raw mut ext_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkEnumerateInstanceExtensionProperties(count) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable, msg.to_view(), &started)
        return out
    }
    if(ext_count > VK_SC_MAX_EXTENSIONS) { ext_count = VK_SC_MAX_EXTENSIONS }
    if(ext_count != 0u32) {
        result = unsafe(enumerate_instance_ext(null, &raw mut ext_count, &raw mut instance_exts[0]))
        if(result != VkResult.Success && result != VkResult.Incomplete) {
            var msg = swapchain_vk_message("vkEnumerateInstanceExtensionProperties(list) failed", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable, msg.to_view(), &started)
            return out
        }
    }
    var have_surface = vk_extension_present(&raw mut instance_exts[0], ext_count, "VK_KHR_surface\0" as *char)
    var have_headless = vk_extension_present(&raw mut instance_exts[0], ext_count, "VK_EXT_headless_surface\0" as *char)
    var have_win32 = vk_extension_present(&raw mut instance_exts[0], ext_count, "VK_KHR_win32_surface\0" as *char)
    if(desc.skip_surface_ext) { have_surface = false }
    if(desc.skip_headless_ext) { have_headless = false }
    // Desktop Windows Vulkan ICDs do not expose VK_EXT_headless_surface. Fall
    // back to a real hidden Win32 popup window + VK_KHR_win32_surface when the
    // headless extension is genuinely absent (not explicitly skipped).
    var use_win32_surface = false
    comptime if(def.windows) {
        if(have_surface && have_win32 && !have_headless && !desc.skip_headless_ext) {
            use_win32_surface = true
        }
    }
    if(!use_win32_surface && (!have_surface || !have_headless)) {
        if(!have_surface && !have_headless) {
            if(desc.skip_headless_ext) {
                swapchain_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                               "VK_EXT_headless_surface is unavailable", &started)
            } else {
                swapchain_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                               "VK_KHR_surface and VK_EXT_headless_surface are unavailable", &started)
            }
        } else if(!have_surface) {
            swapchain_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                           "VK_KHR_surface is unavailable", &started)
        } else {
            swapchain_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                           "VK_EXT_headless_surface is unavailable", &started)
        }
        return out
    }

    var instance_ext_names = zeroed<[2]*char>()
    instance_ext_names[0] = "VK_KHR_surface\0" as *char
    instance_ext_names[1] = "VK_EXT_headless_surface\0" as *char
    if(use_win32_surface) {
        instance_ext_names[1] = "VK_KHR_win32_surface\0" as *char
    }
    var created = vk_create_instance(&loader, "Chemical UI headless swapchain\0" as *char,
                                     &raw mut instance_ext_names[0], 2u32)
    var instance_guard = VkInstanceGuard { instance : created.instance, destroy : created.destroy }
    if(!created.attempted) {
        swapchain_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable,
                       "Vulkan loader is missing vkCreateInstance", &started)
        return out
    }
    if(created.result != 0i32 || created.instance == null) {
        var msg = swapchain_vk_message("vkCreateInstance failed", created.result)
        swapchain_fail(&mut out, GpuSwapchainStatus.InstanceFailed, msg.to_view(), &started)
        return out
    }
    var instance = instance_guard.instance

    var enumerate_devices_raw = instance_proc_or_null(&loader, instance, "vkEnumeratePhysicalDevices\0" as *char)
    var props_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceProperties\0" as *char)
    var queues_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceQueueFamilyProperties\0" as *char)
    var memory_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceMemoryProperties\0" as *char)
    var surface_support_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceSurfaceSupportKHR\0" as *char)
    var surface_caps_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR\0" as *char)
    var surface_formats_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceSurfaceFormatsKHR\0" as *char)
    var present_modes_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceSurfacePresentModesKHR\0" as *char)
    var device_ext_raw = instance_proc_or_null(&loader, instance, "vkEnumerateDeviceExtensionProperties\0" as *char)
    var headless_surface_raw = instance_proc_or_null(&loader, instance, "vkCreateHeadlessSurfaceEXT\0" as *char)
    var win32_surface_raw : *mut void = null
    if(use_win32_surface) {
        win32_surface_raw = instance_proc_or_null(&loader, instance, "vkCreateWin32SurfaceKHR\0" as *char)
    }
    var destroy_surface_raw = instance_proc_or_null(&loader, instance, "vkDestroySurfaceKHR\0" as *char)
    if(destroy_surface_raw == null) {
        destroy_surface_raw = loader_symbol_or_null(&loader, "vkDestroySurfaceKHR\0" as *char)
    }
    var create_device_raw = instance_proc_or_null(&loader, instance, "vkCreateDevice\0" as *char)
    var surface_creator_missing = false
    if(use_win32_surface) {
        surface_creator_missing = win32_surface_raw == null
    } else {
        surface_creator_missing = headless_surface_raw == null
    }
    if(enumerate_devices_raw == null || props_raw == null || queues_raw == null ||
       memory_raw == null || surface_support_raw == null || surface_caps_raw == null ||
       surface_formats_raw == null || present_modes_raw == null ||
       device_ext_raw == null || surface_creator_missing ||
       destroy_surface_raw == null || create_device_raw == null) {
        swapchain_fail(&mut out, GpuSwapchainStatus.InstanceFailed,
                       "Vulkan instance is missing required entry points", &started)
        return out
    }
    var enumerate_devices = enumerate_devices_raw as PFN_vkEnumeratePhysicalDevices
    var get_props = props_raw as PFN_vkGetPhysicalDeviceProperties
    var get_queues = queues_raw as PFN_vkGetPhysicalDeviceQueueFamilyProperties
    var get_memory = memory_raw as PFN_vkGetPhysicalDeviceMemoryProperties
    var get_surface_support = surface_support_raw as PFN_vkGetPhysicalDeviceSurfaceSupportKHR
    var get_surface_caps = surface_caps_raw as PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
    var get_surface_formats = surface_formats_raw as PFN_vkGetPhysicalDeviceSurfaceFormatsKHR
    var get_present_modes = present_modes_raw as PFN_vkGetPhysicalDeviceSurfacePresentModesKHR
    var enumerate_device_ext = device_ext_raw as PFN_vkEnumerateDeviceExtensionProperties
    var create_headless_surface = headless_surface_raw as PFN_vkCreateHeadlessSurfaceEXT
    var create_win32_surface = win32_surface_raw as PFN_vkCreateWin32SurfaceKHR
    var destroy_surface = destroy_surface_raw as PFN_vkDestroySurfaceKHR
    var create_device = create_device_raw as PFN_vkCreateDevice

    // Declaration order is the cleanup order: surface/device guard first, then
    // the instance guard, then the loader.
    var ctx = zeroed:unsafe<VkSwapchainContext>()
    ctx.instance = instance
    ctx.destroy_surface = destroy_surface

    var surface : VkSurfaceKHR = 0u64
    if(use_win32_surface) {
        comptime if(def.windows) {
            var hwnd = win32_headless_create(desc.width, desc.height)
            if(hwnd != null) {
                ctx.win32_window = hwnd
                var hinst : *mut void = null
                unsafe { hinst = window::GetModuleHandleW(null) as *mut void }
                var win32_info = zeroed<VkWin32SurfaceCreateInfoKHR>()
                win32_info.s_type = VkStructureType.Win32SurfaceCreateInfoKhr
                win32_info.hinstance = hinst
                win32_info.hwnd = hwnd
                result = unsafe(create_win32_surface(instance, &raw mut win32_info, null,
                                                     &raw mut surface))
                if(result != VkResult.Success || surface == 0u64) {
                    var msg = swapchain_vk_message("vkCreateWin32SurfaceKHR failed", result as i32)
                    swapchain_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
                    return out
                }
            } else {
                swapchain_fail(&mut out, GpuSwapchainStatus.SurfaceFailed,
                               "could not create hidden Win32 window for headless swapchain", &started)
                return out
            }
        }
    } else {
        var surface_info = zeroed<VkHeadlessSurfaceCreateInfoEXT>()
        surface_info.s_type = VkStructureType.HeadlessSurfaceCreateInfoExt
        result = unsafe(create_headless_surface(instance, &raw mut surface_info, null, &raw mut surface))
        if(result != VkResult.Success || surface == 0u64) {
            var msg = swapchain_vk_message("vkCreateHeadlessSurfaceEXT failed", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
            return out
        }
    }
    ctx.surface = surface

    var physical = zeroed<[16]*mut void>()
    var physical_count : u32 = 0u32
    result = unsafe(enumerate_devices(instance, &raw mut physical_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkEnumeratePhysicalDevices(count) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(physical_count == 0u32) {
        swapchain_fail(&mut out, GpuSwapchainStatus.NoDevice,
                       "Vulkan loader/instance present but no physical device was enumerated", &started)
        return out
    }
    if(physical_count > VK_PROBE_MAX_PHYSICAL_DEVICES) {
        physical_count = VK_PROBE_MAX_PHYSICAL_DEVICES
    }
    result = unsafe(enumerate_devices(instance, &raw mut physical_count, &raw mut physical[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkEnumeratePhysicalDevices(devices) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(desc.skip_swapchain_ext) {
        swapchain_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                       "VK_KHR_swapchain is unavailable (injected skip)", &started)
        return out
    }
    out.queue_family_count = 0u32

    // Select a physical device that exposes VK_KHR_swapchain and a
    // graphics+present queue family. Auto prefers hardware unless software is
    // explicitly allowed; Index/Hardware/Software are honoured exactly.
    var chosen : *mut void = null
    var chosen_props = zeroed<VkPhysicalDeviceProperties>()
    var chosen_memory = zeroed<VkPhysicalDeviceMemoryProperties>()
    var chosen_index : u32 = 0u32
    var chosen_software : u32 = 0u32
    var chosen_queue_count : u32 = 0u32
    var graphics_family : u32 = 0u32
    var present_family : u32 = 0u32
    var graphics_queues : u32 = 0u32
    var present_queues : u32 = 0u32
    var best_score : i32 = -1i32
    var saw_swapchain_extension = false
    var saw_graphics_family = false
    var saw_present_family = false
    var i : u32 = 0u32
    while(i < physical_count) {
        var props = zeroed<VkPhysicalDeviceProperties>()
        var queues = zeroed<[32]VkQueueFamilyProperties>()
        var queue_count : u32 = VK_PROBE_MAX_QUEUE_FAMILIES
        var family : u32 = 0u32
        var family_queues : u32 = 0u32
        unsafe { get_props(physical[i as usize], &raw mut props) }
        var soft = (props.device_type == VkPhysicalDeviceType.Cpu) ||
                   name_is_software(&raw mut props.device_name[0])
        var eligible = true
        if(desc.selection == GpuSwapchainSelection.Index) {
            if(i != desc.device_index) { eligible = false }
        } else if(desc.selection == GpuSwapchainSelection.Hardware) {
            if(soft) { eligible = false }
        } else if(desc.selection == GpuSwapchainSelection.Software) {
            if(!soft) { eligible = false }
        } else if(soft && !desc.allow_software) {
            eligible = false
        }
        if(!eligible) {
            // Keep the saw_* diagnostics independent of selection: the C path
            // reported a missing extension or present family before NoDevice.
            var ignored = zeroed<[128]VkExtensionProperties>()
            var ignored_count : u32 = 0u32
            var e_result = unsafe(enumerate_device_ext(physical[i as usize], null as *char,
                                                       &raw mut ignored_count, null))
            if(e_result == VkResult.Success || e_result == VkResult.Incomplete) {
                if(ignored_count > VK_SC_MAX_EXTENSIONS) { ignored_count = VK_SC_MAX_EXTENSIONS }
                if(ignored_count != 0u32) {
                    e_result = unsafe(enumerate_device_ext(physical[i as usize], null as *char,
                                                           &raw mut ignored_count, &raw mut ignored[0]))
                    if(e_result != VkResult.Success && e_result != VkResult.Incomplete) {
                        ignored_count = 0u32
                    }
                }
                if(vk_extension_present(&raw mut ignored[0], ignored_count, "VK_KHR_swapchain\0" as *char)) {
                    saw_swapchain_extension = true
                }
            }
            i = i + 1u32
            continue
        }

        var device_exts = zeroed<[128]VkExtensionProperties>()
        var device_ext_count : u32 = 0u32
        var has_swapchain = false
        var ext_result = unsafe(enumerate_device_ext(physical[i as usize], null as *char,
                                                     &raw mut device_ext_count, null))
        if(ext_result == VkResult.Success || ext_result == VkResult.Incomplete) {
            if(device_ext_count > VK_SC_MAX_EXTENSIONS) { device_ext_count = VK_SC_MAX_EXTENSIONS }
            if(device_ext_count != 0u32) {
                ext_result = unsafe(enumerate_device_ext(physical[i as usize], null as *char,
                                                         &raw mut device_ext_count, &raw mut device_exts[0]))
                if(ext_result != VkResult.Success && ext_result != VkResult.Incomplete) {
                    device_ext_count = 0u32
                }
            }
            has_swapchain = vk_extension_present(&raw mut device_exts[0], device_ext_count,
                                                 "VK_KHR_swapchain\0" as *char)
        }
        if(has_swapchain) { saw_swapchain_extension = true }
        if(!has_swapchain) {
            i = i + 1u32
            continue
        }

        unsafe { get_queues(physical[i as usize], &raw mut queue_count, null) }
        if(queue_count > VK_PROBE_MAX_QUEUE_FAMILIES) {
            queue_count = VK_PROBE_MAX_QUEUE_FAMILIES
        }
        if(queue_count == 0u32) {
            i = i + 1u32
            continue
        }
        unsafe { get_queues(physical[i as usize], &raw mut queue_count, &raw mut queues[0]) }
        var has_graphics = false
        var j : u32 = 0u32
        while(j < queue_count) {
            if((queues[j as usize].queue_flags & VK_QUEUE_GRAPHICS_BIT) != 0u32) {
                family = j
                family_queues = queues[j as usize].queue_count
                has_graphics = true
                break
            }
            j = j + 1u32
        }
        if(has_graphics) { saw_graphics_family = true }
        if(!has_graphics) {
            i = i + 1u32
            continue
        }

        var has_present = false
        if(!desc.inject_no_present) {
            var support : VkBool32 = 0u32
            if(unsafe(get_surface_support(physical[i as usize], family, surface,
                                          &raw mut support)) == VkResult.Success && support != 0u32) {
                present_family = family
                present_queues = family_queues
                has_present = true
            }
            if(!has_present) {
                // A non-graphics family may be present-capable.
                j = 0u32
                while(j < queue_count) {
                    if(j != family) {
                        var other : VkBool32 = 0u32
                        if(unsafe(get_surface_support(physical[i as usize], j, surface,
                                                      &raw mut other)) == VkResult.Success && other != 0u32) {
                            present_family = j
                            present_queues = queues[j as usize].queue_count
                            has_present = true
                            break
                        }
                    }
                    j = j + 1u32
                }
            }
        }
        if(!has_present) {
            i = i + 1u32
            continue
        }
        saw_present_family = true

        var score : i32 = 1i32
        if(soft) { score = 0i32 }
        if(props.device_type == VkPhysicalDeviceType.IntegratedGpu) {
            if(soft) { score = 0i32 } else { score = 3i32 }
        }
        if(props.device_type == VkPhysicalDeviceType.DiscreteGpu) {
            if(soft) { score = 0i32 } else { score = 4i32 }
        }
        if(props.device_type == VkPhysicalDeviceType.VirtualGpu) {
            if(soft) { score = 0i32 } else { score = 2i32 }
        }
        if(desc.selection == GpuSwapchainSelection.Index) { score = 1000i32 }
        if(score > best_score) {
            best_score = score
            chosen = physical[i as usize]
            chosen_props = props
            chosen_index = i
            if(soft) { chosen_software = 1u32 } else { chosen_software = 0u32 }
            chosen_queue_count = queue_count
            graphics_family = family
            graphics_queues = family_queues
        }
        i = i + 1u32
    }
    if(chosen == null) {
        if(desc.selection == GpuSwapchainSelection.Index) {
            swapchain_fail(&mut out, GpuSwapchainStatus.NoDevice,
                           "requested Vulkan device index was not found (or lacks graphics/present/swapchain)", &started)
        } else if(!saw_swapchain_extension) {
            swapchain_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                           "no physical device exposes VK_KHR_swapchain", &started)
        } else if(saw_graphics_family && !saw_present_family) {
            swapchain_fail(&mut out, GpuSwapchainStatus.PresentUnsupported,
                           "no graphics queue family supports presentation to the headless surface", &started)
        } else if(desc.selection == GpuSwapchainSelection.Hardware) {
            swapchain_fail(&mut out, GpuSwapchainStatus.NoDevice,
                           "no hardware Vulkan device with a graphics/present queue is available", &started)
        } else if(desc.selection == GpuSwapchainSelection.Software) {
            swapchain_fail(&mut out, GpuSwapchainStatus.NoDevice,
                           "no software Vulkan device with a graphics/present queue is available", &started)
        } else {
            swapchain_fail(&mut out, GpuSwapchainStatus.NoDevice,
                           "no Vulkan device with a graphics/present queue is available (software may be disallowed)", &started)
        }
        return out
    }
    unsafe { get_memory(chosen, &raw mut chosen_memory) }
    out.device_index = chosen_index
    out.device_name = c_string(&raw mut chosen_props.device_name[0])
    out.software = chosen_software != 0u32
    out.graphics_queue_family = graphics_family
    out.present_queue_family = present_family
    out.graphics_queues = graphics_queues
    out.present_queues = present_queues
    out.queue_family_count = chosen_queue_count
    out.surface_supported = true

    var caps = zeroed<VkSurfaceCapabilitiesKHR>()
    result = unsafe(get_surface_caps(chosen, surface, &raw mut caps))
    if(result != VkResult.Success) {
        var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfaceCapabilitiesKHR failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
        return out
    }
    out.min_image_count = caps.min_image_count
    out.max_image_count = caps.max_image_count
    out.min_extent_width = caps.min_image_extent.width
    out.min_extent_height = caps.min_image_extent.height
    out.max_extent_width = caps.max_image_extent.width
    out.max_extent_height = caps.max_image_extent.height
    out.current_extent_width = caps.current_extent.width
    out.current_extent_height = caps.current_extent.height
    out.supported_usage = caps.supported_usage_flags

    var formats = zeroed<[64]VkSurfaceFormatKHR>()
    var format_count : u32 = 0u32
    result = unsafe(get_surface_formats(chosen, surface, &raw mut format_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfaceFormatsKHR(count) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
        return out
    }
    if(format_count == 0u32) {
        swapchain_fail(&mut out, GpuSwapchainStatus.UnsupportedPlatform,
                       "headless surface reports no swapchain formats", &started)
        return out
    }
    if(format_count > VK_SC_MAX_SURFACE_FORMATS) { format_count = VK_SC_MAX_SURFACE_FORMATS }
    result = unsafe(get_surface_formats(chosen, surface, &raw mut format_count, &raw mut formats[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfaceFormatsKHR(list) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
        return out
    }

    var requested_format : u32 = VK_FORMAT_R8G8B8A8_UNORM
    var explicit_format = false
    if(desc.format == GpuSwapchainFormat.Bgra8Unorm) {
        requested_format = VK_FORMAT_B8G8R8A8_UNORM
        explicit_format = true
    } else if(desc.format == GpuSwapchainFormat.Rgba8Unorm) {
        requested_format = VK_FORMAT_R8G8B8A8_UNORM
        explicit_format = true
    } else if(desc.format == GpuSwapchainFormat.Bgra8Srgb) {
        requested_format = VK_FORMAT_B8G8R8A8_SRGB
        explicit_format = true
    } else if(desc.format == GpuSwapchainFormat.Rgba8Srgb) {
        requested_format = VK_FORMAT_R8G8B8A8_SRGB
        explicit_format = true
    }
    var chosen_format = zeroed<VkSurfaceFormatKHR>()
    var found_format = false
    if(explicit_format) {
        var k : u32 = 0u32
        while(k < format_count) {
            if(formats[k as usize].format == requested_format) {
                chosen_format = formats[k as usize]
                found_format = true
                break
            }
            k = k + 1u32
        }
        if(!found_format) {
            swapchain_fail(&mut out, GpuSwapchainStatus.UnsupportedPlatform,
                           "requested swapchain format is not exposed by the headless surface", &started)
            return out
        }
    } else {
        // Prefer 8-bit UNORM for exact clear-color readback, then sRGB.
        var preferred = zeroed<[4]u32>()
        preferred[0] = VK_FORMAT_B8G8R8A8_UNORM
        preferred[1] = VK_FORMAT_R8G8B8A8_UNORM
        preferred[2] = VK_FORMAT_B8G8R8A8_SRGB
        preferred[3] = VK_FORMAT_R8G8B8A8_SRGB
        var p : u32 = 0u32
        while(p < 4u32 && !found_format) {
            var k : u32 = 0u32
            while(k < format_count) {
                if(formats[k as usize].format == preferred[p as usize]) {
                    chosen_format = formats[k as usize]
                    found_format = true
                    break
                }
                k = k + 1u32
            }
            p = p + 1u32
        }
        if(!found_format) {
            chosen_format = formats[0]
            found_format = true
        }
    }
    var image_format = chosen_format.format
    var color_space = chosen_format.color_space

    var present_modes = zeroed<[16]u32>()
    var present_mode_count : u32 = 0u32
    result = unsafe(get_present_modes(chosen, surface, &raw mut present_mode_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfacePresentModesKHR(count) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.PresentUnsupported, msg.to_view(), &started)
        return out
    }
    if(present_mode_count > VK_SC_MAX_PRESENT_MODES) {
        present_mode_count = VK_SC_MAX_PRESENT_MODES
    }
    if(present_mode_count != 0u32) {
        result = unsafe(get_present_modes(chosen, surface, &raw mut present_mode_count, &raw mut present_modes[0]))
        if(result != VkResult.Success && result != VkResult.Incomplete) {
            var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfacePresentModesKHR(list) failed", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.PresentUnsupported, msg.to_view(), &started)
            return out
        }
    }
    var requested_mode : u32 = VK_PRESENT_MODE_FIFO
    if(desc.present_mode == GpuSwapchainPresentMode.Fifo) {
        requested_mode = VK_PRESENT_MODE_FIFO
    } else if(desc.present_mode == GpuSwapchainPresentMode.Mailbox) {
        requested_mode = VK_PRESENT_MODE_MAILBOX
    } else if(desc.present_mode == GpuSwapchainPresentMode.Immediate) {
        requested_mode = VK_PRESENT_MODE_IMMEDIATE
    } else if(desc.present_mode == GpuSwapchainPresentMode.FifoRelaxed) {
        requested_mode = VK_PRESENT_MODE_FIFO_RELAXED
    }
    var present_mode_requested = desc.present_mode != GpuSwapchainPresentMode.Auto
    var requested_explicit = requested_mode
    var found_mode = false
    var k2 : u32 = 0u32
    while(k2 < present_mode_count) {
        if(present_modes[k2 as usize] == requested_mode) { found_mode = true; break }
        k2 = k2 + 1u32
    }
    if(!found_mode) {
        k2 = 0u32
        while(k2 < present_mode_count) {
            if(present_modes[k2 as usize] == VK_PRESENT_MODE_FIFO) {
                requested_mode = VK_PRESENT_MODE_FIFO
                found_mode = true
                break
            }
            k2 = k2 + 1u32
        }
    }
    if(!found_mode && present_mode_count != 0u32) {
        requested_mode = present_modes[0]
        found_mode = true
    }
    if(!found_mode) {
        swapchain_fail(&mut out, GpuSwapchainStatus.PresentUnsupported,
                       "headless surface reports no present modes", &started)
        return out
    }
    var chosen_present_mode = requested_mode
    var present_mode_fallback = present_mode_requested && requested_mode != requested_explicit

    var extent_width = desc.width
    var extent_height = desc.height
    if(caps.current_extent.width != 0xFFFFFFFFu32 && caps.current_extent.width != 0u32) {
        extent_width = caps.current_extent.width
    }
    if(caps.current_extent.height != 0xFFFFFFFFu32 && caps.current_extent.height != 0u32) {
        extent_height = caps.current_extent.height
    }
    if(extent_width < caps.min_image_extent.width) { extent_width = caps.min_image_extent.width }
    if(extent_width > caps.max_image_extent.width) { extent_width = caps.max_image_extent.width }
    if(extent_height < caps.min_image_extent.height) { extent_height = caps.min_image_extent.height }
    if(extent_height > caps.max_image_extent.height) { extent_height = caps.max_image_extent.height }
    if(extent_width == 0u32 || extent_height == 0u32) {
        swapchain_fail(&mut out, GpuSwapchainStatus.UnsupportedPlatform,
                       "headless surface produced a zero swapchain extent", &started)
        return out
    }

    var image_count = caps.min_image_count + 1u32
    if(caps.max_image_count != 0u32 && image_count > caps.max_image_count) {
        image_count = caps.max_image_count
    }
    if(image_count < 1u32) { image_count = 1u32 }

    var chosen_usage : VkFlags = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
    var readback_available = false
    if(desc.readback && (caps.supported_usage_flags & VK_IMAGE_USAGE_TRANSFER_SRC_BIT) != 0u32) {
        chosen_usage = chosen_usage | VK_IMAGE_USAGE_TRANSFER_SRC_BIT
        readback_available = true
    }
    var note = string()
    if(readback_available) {
        var actual_required = (extent_width as u64) * (extent_height as u64) * 4u64
        if(actual_required > 0xFFFFFFFFu64) {
            swapchain_fail(&mut out, GpuSwapchainStatus.InvalidArgument,
                           "actual swapchain byte count exceeds the 32-bit result bound", &started)
            return out
        }
        out.readback_bytes = actual_required as u32
    } else if(desc.readback) {
        swapchain_note(&mut note, "readback unavailable: swapchain usage lacks TRANSFER_SRC")
    }
    if(present_mode_fallback) {
        swapchain_note(&mut note, "requested present mode unavailable; using a supported mode")
    }

    var queue_priorities = zeroed<[2]float>()
    queue_priorities[0] = 1.0f
    queue_priorities[1] = 1.0f
    var queue_infos = zeroed<[2]VkDeviceQueueCreateInfo>()
    queue_infos[0].s_type = VkStructureType.DeviceQueueCreateInfo
    queue_infos[0].queue_family_index = graphics_family
    queue_infos[0].queue_count = 1u32
    queue_infos[0].p_queue_priorities = &raw mut queue_priorities[0]
    var queue_info_count : u32 = 1u32
    if(present_family != graphics_family) {
        queue_infos[1].s_type = VkStructureType.DeviceQueueCreateInfo
        queue_infos[1].queue_family_index = present_family
        queue_infos[1].queue_count = 1u32
        queue_infos[1].p_queue_priorities = &raw mut queue_priorities[1]
        queue_info_count = 2u32
    }
    var device_ext_names = zeroed<[1]*char>()
    device_ext_names[0] = "VK_KHR_swapchain\0" as *char
    var device_info = zeroed<VkDeviceCreateInfo>()
    device_info.s_type = VkStructureType.DeviceCreateInfo
    device_info.queue_create_info_count = queue_info_count
    device_info.p_queue_create_infos = &raw mut queue_infos[0]
    device_info.enabled_extension_count = 1u32
    device_info.pp_enabled_extension_names = &raw mut device_ext_names[0] as *void
    var device : *mut void = null
    result = unsafe(create_device(chosen, &raw mut device_info, null, &raw mut device))
    if(result != VkResult.Success || device == null) {
        var msg = swapchain_vk_message("vkCreateDevice failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.DeviceFailed, msg.to_view(), &started)
        return out
    }
    ctx.device = device
    vk_load_device_functions(&mut ctx.fns, &loader, device, instance)
    if(ctx.fns.get_device_queue == null || ctx.fns.device_wait_idle == null ||
       ctx.fns.destroy_device == null || ctx.fns.create_swapchain == null ||
       ctx.fns.destroy_swapchain == null || ctx.fns.get_swapchain_images == null ||
       ctx.fns.acquire_next_image == null || ctx.fns.queue_present == null ||
       ctx.fns.create_semaphore == null || ctx.fns.destroy_semaphore == null ||
       ctx.fns.create_image_view == null || ctx.fns.destroy_image_view == null ||
       ctx.fns.create_render_pass == null || ctx.fns.destroy_render_pass == null ||
       ctx.fns.create_framebuffer == null || ctx.fns.destroy_framebuffer == null ||
       ctx.fns.create_command_pool == null || ctx.fns.destroy_command_pool == null ||
       ctx.fns.allocate_command_buffers == null || ctx.fns.begin_command_buffer == null ||
       ctx.fns.end_command_buffer == null || ctx.fns.cmd_pipeline_barrier == null ||
       ctx.fns.cmd_begin_render_pass == null || ctx.fns.cmd_end_render_pass == null ||
       ctx.fns.create_buffer == null || ctx.fns.destroy_buffer == null ||
       ctx.fns.get_buffer_memory_requirements == null || ctx.fns.bind_buffer_memory == null ||
       ctx.fns.allocate_memory == null || ctx.fns.free_memory == null ||
       ctx.fns.create_fence == null || ctx.fns.destroy_fence == null ||
       ctx.fns.queue_submit == null || ctx.fns.wait_for_fences == null ||
       ctx.fns.map_memory == null || ctx.fns.unmap_memory == null ||
       ctx.fns.invalidate_mapped_memory_ranges == null) {
        swapchain_fail(&mut out, GpuSwapchainStatus.InternalError,
                       "logical device is missing required device-level entry points", &started)
        return out
    }
    if(readback_available && ctx.fns.cmd_copy_image_to_buffer == null) {
        swapchain_fail(&mut out, GpuSwapchainStatus.InternalError,
                       "logical device is missing vkCmdCopyImageToBuffer for readback", &started)
        return out
    }

    var graphics_queue : *mut void = null
    unsafe { ctx.fns.get_device_queue(device, graphics_family, 0u32, &raw mut graphics_queue) }
    if(graphics_queue == null) {
        swapchain_fail(&mut out, GpuSwapchainStatus.DeviceFailed,
                       "vkGetDeviceQueue returned no graphics queue", &started)
        return out
    }
    var present_queue = graphics_queue
    if(present_family != graphics_family) {
        present_queue = null
        unsafe { ctx.fns.get_device_queue(device, present_family, 0u32, &raw mut present_queue) }
        if(present_queue == null) {
            swapchain_fail(&mut out, GpuSwapchainStatus.DeviceFailed,
                           "vkGetDeviceQueue returned no present queue", &started)
            return out
        }
    }

    var queue_family_indices = zeroed<[2]u32>()
    var swapchain_info = zeroed<VkSwapchainCreateInfoKHR>()
    swapchain_info.s_type = VkStructureType.SwapchainCreateInfoKhr
    swapchain_info.surface = surface
    swapchain_info.min_image_count = image_count
    swapchain_info.image_format = image_format
    swapchain_info.image_color_space = color_space
    swapchain_info.image_extent.width = extent_width
    swapchain_info.image_extent.height = extent_height
    swapchain_info.image_array_layers = 1u32
    swapchain_info.image_usage = chosen_usage
    if(present_family == graphics_family) {
        swapchain_info.image_sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        swapchain_info.queue_family_index_count = 0u32
        swapchain_info.p_queue_family_indices = null
    } else {
        // Concurrent sharing avoids an ownership transfer before present.
        queue_family_indices[0] = graphics_family
        queue_family_indices[1] = present_family
        swapchain_info.image_sharing_mode = VK_SHARING_MODE_CONCURRENT
        swapchain_info.queue_family_index_count = 2u32
        swapchain_info.p_queue_family_indices = &raw mut queue_family_indices[0]
    }
    swapchain_info.pre_transform = caps.current_transform
    if((caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_OPAQUE_BIT) != 0u32) {
        swapchain_info.composite_alpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT
    } else if((caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT) != 0u32) {
        swapchain_info.composite_alpha = VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT
    } else if((caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT) != 0u32) {
        swapchain_info.composite_alpha = VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT
    } else {
        swapchain_info.composite_alpha = VK_COMPOSITE_ALPHA_INHERIT_BIT
    }
    swapchain_info.present_mode = chosen_present_mode
    swapchain_info.clipped = VK_TRUE
    swapchain_info.old_swapchain = 0u64
    var swapchain : VkSwapchainKHR = 0u64
    result = unsafe(ctx.fns.create_swapchain(device, &raw mut swapchain_info, null, &raw mut swapchain))
    if(result != VkResult.Success || swapchain == 0u64) {
        var msg = swapchain_vk_message("vkCreateSwapchainKHR failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.SwapchainFailed, msg.to_view(), &started)
        return out
    }
    ctx.swapchain = swapchain

    var swapchain_image_count : u32 = 0u32
    result = unsafe(ctx.fns.get_swapchain_images(device, swapchain, &raw mut swapchain_image_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkGetSwapchainImagesKHR(count) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.SwapchainFailed, msg.to_view(), &started)
        return out
    }
    if(swapchain_image_count == 0u32) {
        swapchain_fail(&mut out, GpuSwapchainStatus.SwapchainFailed,
                       "swapchain exposed zero images", &started)
        return out
    }
    if(swapchain_image_count > VK_SC_MAX_SWAPCHAIN_IMAGES) {
        swapchain_image_count = VK_SC_MAX_SWAPCHAIN_IMAGES
    }
    result = unsafe(ctx.fns.get_swapchain_images(device, swapchain, &raw mut swapchain_image_count,
                                                 &raw mut ctx.swapchain_images[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkGetSwapchainImagesKHR(list) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.SwapchainFailed, msg.to_view(), &started)
        return out
    }
    ctx.swapchain_image_count = swapchain_image_count
    out.image_count = swapchain_image_count
    out.width = extent_width
    out.height = extent_height
    out.format = swapchain_format_enum(image_format)
    out.color_space = color_space
    out.present_mode = swapchain_present_mode_enum(chosen_present_mode)
    out.readback_available = readback_available

    var semaphore_info = zeroed<VkSemaphoreCreateInfo>()
    semaphore_info.s_type = VkStructureType.SemaphoreCreateInfo
    var image_available : VkSemaphore = 0u64
    result = unsafe(ctx.fns.create_semaphore(device, &raw mut semaphore_info, null, &raw mut image_available))
    if(result != VkResult.Success || image_available == 0u64) {
        var msg = swapchain_vk_message("vkCreateSemaphore(image available) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.SwapchainFailed, msg.to_view(), &started)
        return out
    }
    ctx.image_available = image_available
    var render_finished : VkSemaphore = 0u64
    result = unsafe(ctx.fns.create_semaphore(device, &raw mut semaphore_info, null, &raw mut render_finished))
    if(result != VkResult.Success || render_finished == 0u64) {
        var msg = swapchain_vk_message("vkCreateSemaphore(render finished) failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.SwapchainFailed, msg.to_view(), &started)
        return out
    }
    ctx.render_finished = render_finished

    var fence_info = zeroed<VkFenceCreateInfo>()
    fence_info.s_type = VkStructureType.FenceCreateInfo
    var fence : *mut void = null
    result = unsafe(ctx.fns.create_fence(device, &raw mut fence_info, null, &raw mut fence))
    if(result != VkResult.Success || fence == null) {
        var msg = swapchain_vk_message("vkCreateFence failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.FenceFailed, msg.to_view(), &started)
        return out
    }
    ctx.fence = fence

    var pool_info = zeroed<VkCommandPoolCreateInfo>()
    pool_info.s_type = VkStructureType.CommandPoolCreateInfo
    pool_info.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT
    pool_info.queue_family_index = graphics_family
    var pool : *mut void = null
    result = unsafe(ctx.fns.create_command_pool(device, &raw mut pool_info, null, &raw mut pool))
    if(result != VkResult.Success || pool == null) {
        var msg = swapchain_vk_message("vkCreateCommandPool failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.CommandFailed, msg.to_view(), &started)
        return out
    }
    ctx.pool = pool

    var readback_coherent = false
    if(readback_available) {
        var buffer_info = zeroed<VkBufferCreateInfo>()
        buffer_info.s_type = VkStructureType.BufferCreateInfo
        buffer_info.size = out.readback_bytes as u64
        buffer_info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT
        buffer_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        var readback_buffer : *mut void = null
        result = unsafe(ctx.fns.create_buffer(device, &raw mut buffer_info, null, &raw mut readback_buffer))
        if(result != VkResult.Success || readback_buffer == null) {
            var msg = swapchain_vk_message("vkCreateBuffer(readback) failed", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
        ctx.readback_buffer = readback_buffer
        var buffer_req = zeroed<VkMemoryRequirements>()
        unsafe { ctx.fns.get_buffer_memory_requirements(device, readback_buffer, &raw mut buffer_req) }
        var memory_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
                                             VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
        if(memory_type < 0i32) {
            memory_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
                                             VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
        }
        if(memory_type < 0i32) {
            swapchain_fail(&mut out, GpuSwapchainStatus.MemoryFailed,
                           "no HOST_VISIBLE memory type satisfies the readback buffer", &started)
            return out
        }
        out.memory_type_index = memory_type as u32
        readback_coherent = (chosen_memory.memory_types[memory_type as usize].property_flags &
                             VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) != 0u32
        var alloc_info = zeroed<VkMemoryAllocateInfo>()
        alloc_info.s_type = VkStructureType.MemoryAllocateInfo
        alloc_info.allocation_size = buffer_req.size
        alloc_info.memory_type_index = memory_type as u32
        var readback_memory : *mut void = null
        result = unsafe(ctx.fns.allocate_memory(device, &raw mut alloc_info, null, &raw mut readback_memory))
        if(result != VkResult.Success || readback_memory == null) {
            var msg = swapchain_vk_message("vkAllocateMemory(readback) failed", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
        ctx.readback_memory = readback_memory
        result = unsafe(ctx.fns.bind_buffer_memory(device, readback_buffer, readback_memory, 0u64))
        if(result != VkResult.Success) {
            var msg = swapchain_vk_message("vkBindBufferMemory failed", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
    }

    out.init_micros = swapchain_elapsed_micros(&started)
    var mark = std::chrono::Instant.now()
    var acquired_index : u32 = 0u32
    result = unsafe(ctx.fns.acquire_next_image(device, swapchain, VK_ACQUIRE_TIMEOUT_NS,
                                               image_available, null, &raw mut acquired_index))
    if(inject.acquire_lost) { result = VkResult.ErrorDeviceLost }
    else if(inject.acquire_oom) { result = VkResult.ErrorOutOfDeviceMemory }
    if(result != VkResult.Success && result != VkResult.Suboptimal) {
        if(vulkan_result_is_device_lost(result)) {
            var msg = swapchain_vk_message("vkAcquireNextImageKHR reported VK_ERROR_DEVICE_LOST", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            var msg = swapchain_vk_message("vkAcquireNextImageKHR reported out-of-memory", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.OutOfMemory, msg.to_view(), &started)
        } else if(result == VkResult.ErrorOutOfDate) {
            var msg = swapchain_vk_message("vkAcquireNextImageKHR reported an out-of-date swapchain", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.AcquireFailed, msg.to_view(), &started)
        } else if(result == VkResult.Timeout || result == VkResult.NotReady) {
            var msg = swapchain_vk_message("vkAcquireNextImageKHR timed out (5s)", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.AcquireFailed, msg.to_view(), &started)
        } else {
            var msg = swapchain_vk_message("vkAcquireNextImageKHR failed", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.AcquireFailed, msg.to_view(), &started)
        }
        return out
    }
    out.acquire_micros = swapchain_elapsed_micros(&mark)
    out.acquired_count = 1u32
    out.acquired_index = acquired_index
    if(acquired_index >= ctx.swapchain_image_count) {
        swapchain_fail(&mut out, GpuSwapchainStatus.AcquireFailed,
                       "vkAcquireNextImageKHR returned an out-of-range image index", &started)
        return out
    }
    var acquired_image = ctx.swapchain_images[acquired_index as usize]

    var view_info = zeroed<VkImageViewCreateInfo>()
    view_info.s_type = VkStructureType.ImageViewCreateInfo
    view_info.image = acquired_image
    view_info.view_type = VK_IMAGE_VIEW_TYPE_2D
    view_info.format = image_format
    view_info.components.r = VK_COMPONENT_SWIZZLE_IDENTITY
    view_info.components.g = VK_COMPONENT_SWIZZLE_IDENTITY
    view_info.components.b = VK_COMPONENT_SWIZZLE_IDENTITY
    view_info.components.a = VK_COMPONENT_SWIZZLE_IDENTITY
    view_info.subresource_range.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
    view_info.subresource_range.base_mip_level = 0u32
    view_info.subresource_range.level_count = 1u32
    view_info.subresource_range.base_array_layer = 0u32
    view_info.subresource_range.layer_count = 1u32
    var view : *mut void = null
    result = unsafe(ctx.fns.create_image_view(device, &raw mut view_info, null, &raw mut view))
    if(result != VkResult.Success || view == null) {
        var msg = swapchain_vk_message("vkCreateImageView failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.ImageFailed, msg.to_view(), &started)
        return out
    }
    ctx.view = view

    var attachment = zeroed<VkAttachmentDescription>()
    attachment.flags = 0u32
    attachment.format = image_format
    attachment.samples = VK_SAMPLE_COUNT_1_BIT
    attachment.load_op = VK_ATTACHMENT_LOAD_OP_CLEAR
    attachment.store_op = VK_ATTACHMENT_STORE_OP_STORE
    attachment.stencil_load_op = VK_ATTACHMENT_LOAD_OP_DONT_CARE
    attachment.stencil_store_op = VK_ATTACHMENT_STORE_OP_DONT_CARE
    attachment.initial_layout = VK_IMAGE_LAYOUT_UNDEFINED
    if(readback_available) {
        attachment.final_layout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
    } else {
        attachment.final_layout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
    }
    var color_ref = zeroed<VkAttachmentReference>()
    color_ref.attachment = 0u32
    color_ref.layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
    var subpass = zeroed<VkSubpassDescription>()
    subpass.flags = 0u32
    subpass.pipeline_bind_point = VK_PIPELINE_BIND_POINT_GRAPHICS
    subpass.color_attachment_count = 1u32
    subpass.p_color_attachments = &raw mut color_ref
    var dependency = zeroed<VkSubpassDependency>()
    dependency.src_subpass = VK_SUBPASS_EXTERNAL
    dependency.dst_subpass = 0u32
    dependency.src_stage_mask = VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT
    dependency.dst_stage_mask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT
    dependency.src_access_mask = 0u32
    dependency.dst_access_mask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
    dependency.dependency_flags = VK_DEPENDENCY_BY_REGION_BIT
    var pass_info = zeroed<VkRenderPassCreateInfo>()
    pass_info.s_type = VkStructureType.RenderPassCreateInfo
    pass_info.attachment_count = 1u32
    pass_info.p_attachments = &raw mut attachment
    pass_info.subpass_count = 1u32
    pass_info.p_subpasses = &raw mut subpass
    pass_info.dependency_count = 1u32
    pass_info.p_dependencies = &raw mut dependency
    var render_pass : *mut void = null
    result = unsafe(ctx.fns.create_render_pass(device, &raw mut pass_info, null, &raw mut render_pass))
    if(result != VkResult.Success || render_pass == null) {
        var msg = swapchain_vk_message("vkCreateRenderPass failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.RenderPassFailed, msg.to_view(), &started)
        return out
    }
    ctx.render_pass = render_pass

    var fb_info = zeroed<VkFramebufferCreateInfo>()
    fb_info.s_type = VkStructureType.FramebufferCreateInfo
    fb_info.render_pass = render_pass
    fb_info.attachment_count = 1u32
    fb_info.p_attachments = &raw mut view
    fb_info.width = extent_width
    fb_info.height = extent_height
    fb_info.layers = 1u32
    var framebuffer : *mut void = null
    result = unsafe(ctx.fns.create_framebuffer(device, &raw mut fb_info, null, &raw mut framebuffer))
    if(result != VkResult.Success || framebuffer == null) {
        var msg = swapchain_vk_message("vkCreateFramebuffer failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.FramebufferFailed, msg.to_view(), &started)
        return out
    }
    ctx.framebuffer = framebuffer

    var cmd_alloc = zeroed<VkCommandBufferAllocateInfo>()
    cmd_alloc.s_type = VkStructureType.CommandBufferAllocateInfo
    cmd_alloc.command_pool = pool
    cmd_alloc.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY
    cmd_alloc.command_buffer_count = 1u32
    var cmd : *mut void = null
    result = unsafe(ctx.fns.allocate_command_buffers(device, &raw mut cmd_alloc, &raw mut cmd))
    if(result != VkResult.Success || cmd == null) {
        var msg = swapchain_vk_message("vkAllocateCommandBuffers failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.CommandFailed, msg.to_view(), &started)
        return out
    }
    ctx.cmd = cmd

    var begin_info = zeroed<VkCommandBufferBeginInfo>()
    begin_info.s_type = VkStructureType.CommandBufferBeginInfo
    begin_info.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
    result = unsafe(ctx.fns.begin_command_buffer(cmd, &raw mut begin_info))
    if(result != VkResult.Success) {
        var msg = swapchain_vk_message("vkBeginCommandBuffer failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    var clear_value = zeroed<VkClearValue>()
    unsafe {
        clear_value.color.float32[0] = swapchain_color_channel(desc.clear.r)
        clear_value.color.float32[1] = swapchain_color_channel(desc.clear.g)
        clear_value.color.float32[2] = swapchain_color_channel(desc.clear.b)
        clear_value.color.float32[3] = swapchain_color_channel(desc.clear.a)
    }
    var pass_begin = zeroed<VkRenderPassBeginInfo>()
    pass_begin.s_type = VkStructureType.RenderPassBeginInfo
    pass_begin.render_pass = render_pass
    pass_begin.framebuffer = framebuffer
    pass_begin.render_area.offset.x = 0i32
    pass_begin.render_area.offset.y = 0i32
    pass_begin.render_area.extent.width = extent_width
    pass_begin.render_area.extent.height = extent_height
    pass_begin.clear_value_count = 1u32
    pass_begin.p_clear_values = &raw mut clear_value
    unsafe {
        ctx.fns.cmd_begin_render_pass(cmd, &raw mut pass_begin, VK_SUBPASS_CONTENTS_INLINE)
        ctx.fns.cmd_end_render_pass(cmd)
    }

    if(readback_available) {
        // Per-row copy keeps the destination tightly packed even when the
        // driver's buffer row pitch would differ from the image extent.
        var row : u32 = 0u32
        while(row < extent_height) {
            var region = zeroed<VkBufferImageCopy>()
            region.buffer_offset = (row as u64) * (extent_width as u64) * 4u64
            region.image_subresource.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
            region.image_subresource.mip_level = 0u32
            region.image_subresource.base_array_layer = 0u32
            region.image_subresource.layer_count = 1u32
            region.image_offset.y = row as i32
            region.image_extent.width = extent_width
            region.image_extent.height = 1u32
            region.image_extent.depth = 1u32
            unsafe {
                ctx.fns.cmd_copy_image_to_buffer(cmd, acquired_image,
                                                 VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                                 ctx.readback_buffer, 1u32, &raw mut region)
            }
            row = row + 1u32
        }
        swapchain_image_barrier(&ctx.fns, cmd, acquired_image,
                                VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                                VK_PIPELINE_STAGE_TRANSFER_BIT,
                                VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                                0u32, 0u32)
    }

    result = unsafe(ctx.fns.end_command_buffer(cmd))
    if(result != VkResult.Success) {
        var msg = swapchain_vk_message("vkEndCommandBuffer failed", result as i32)
        swapchain_fail(&mut out, GpuSwapchainStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    var submit_mark = std::chrono::Instant.now()
    var wait_stage : VkPipelineStageFlags = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT
    var submit = zeroed<VkSubmitInfo>()
    submit.s_type = VkStructureType.SubmitInfo
    submit.wait_semaphore_count = 1u32
    submit.p_wait_semaphores = &raw mut image_available as *void
    submit.p_wait_dst_stage_mask = &raw mut wait_stage
    submit.command_buffer_count = 1u32
    submit.p_command_buffers = &raw mut cmd
    submit.signal_semaphore_count = 1u32
    submit.p_signal_semaphores = &raw mut render_finished as *void
    result = unsafe(ctx.fns.queue_submit(graphics_queue, 1u32, &raw mut submit, fence))
    if(result != VkResult.Success) {
        if(vulkan_result_is_device_lost(result)) {
            var msg = swapchain_vk_message("vkQueueSubmit reported VK_ERROR_DEVICE_LOST", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            var msg = swapchain_vk_message("vkQueueSubmit reported out-of-memory", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            var msg = swapchain_vk_message("vkQueueSubmit failed", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.SubmitFailed, msg.to_view(), &started)
        }
        return out
    }
    result = unsafe(ctx.fns.wait_for_fences(device, 1u32, &raw mut fence, VK_TRUE, VK_FENCE_TIMEOUT_NS))
    if(result != VkResult.Success) {
        // A timed-out submission may still touch the resources: idle before destroy.
        unsafe { var _ = ctx.fns.device_wait_idle(device) }
        if(vulkan_result_is_device_lost(result)) {
            var msg = swapchain_vk_message("vkWaitForFences reported VK_ERROR_DEVICE_LOST", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            var msg = swapchain_vk_message("vkWaitForFences reported out-of-memory", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            var msg = swapchain_vk_message("vkWaitForFences failed or timed out (5s)", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.FenceFailed, msg.to_view(), &started)
        }
        return out
    }
    out.submit_micros = swapchain_elapsed_micros(&submit_mark)

    if(readback_available) {
        var readback_mark = std::chrono::Instant.now()
        var mapped : *mut void = null
        result = unsafe(ctx.fns.map_memory(device, ctx.readback_memory, 0u64,
                                           out.readback_bytes as u64, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = swapchain_vk_message("vkMapMemory(readback) failed", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.ReadbackFailed, msg.to_view(), &started)
            return out
        }
        ctx.mapped = mapped
        if(!readback_coherent) {
            var range = zeroed<VkMappedMemoryRange>()
            range.s_type = VkStructureType.MappedMemoryRange
            range.memory = ctx.readback_memory
            range.offset = 0u64
            range.size = out.readback_bytes as u64
            result = unsafe(ctx.fns.invalidate_mapped_memory_ranges(device, 1u32, &raw mut range))
            if(result != VkResult.Success) {
                var msg = swapchain_vk_message("vkInvalidateMappedMemoryRanges failed", result as i32)
                swapchain_fail(&mut out, GpuSwapchainStatus.ReadbackFailed, msg.to_view(), &started)
                return out
            }
        }
        out.pixels.resize(out.readback_bytes as usize)
        var dst = out.pixels.data() as *mut u8
        var src = mapped as *u8
        if(image_format == VK_FORMAT_B8G8R8A8_UNORM || image_format == VK_FORMAT_B8G8R8A8_SRGB) {
            var count = extent_width * extent_height
            var j2 : u32 = 0u32
            while(j2 < count) {
                var k3 = j2 * 4u32
                unsafe {
                    dst[k3] = src[k3 + 2u32]
                    dst[k3 + 1u32] = src[k3 + 1u32]
                    dst[k3 + 2u32] = src[k3]
                    dst[k3 + 3u32] = src[k3 + 3u32]
                }
                j2 = j2 + 1u32
            }
        } else {
            unsafe { var _ = memcpy(dst as *mut void, src as *void, out.readback_bytes as usize) }
        }
        unsafe { ctx.fns.unmap_memory(device, ctx.readback_memory) }
        ctx.mapped = null
        out.readback_micros = swapchain_elapsed_micros(&readback_mark)
    }

    var present_mark = std::chrono::Instant.now()
    var present_result : i32 = 0i32
    var present_info = zeroed<VkPresentInfoKHR>()
    present_info.s_type = VkStructureType.PresentInfoKhr
    present_info.wait_semaphore_count = 1u32
    present_info.p_wait_semaphores = &raw mut render_finished
    present_info.swapchain_count = 1u32
    present_info.p_swapchains = &raw mut swapchain
    present_info.p_image_indices = &raw mut acquired_index
    present_info.p_results = &raw mut present_result
    result = unsafe(ctx.fns.queue_present(present_queue, &raw mut present_info))
    if(inject.present_lost) { result = VkResult.ErrorDeviceLost }
    else if(inject.present_oom) { result = VkResult.ErrorOutOfDeviceMemory }
    var suboptimal_result = VkResult.Suboptimal as i32
    if((result != VkResult.Success && result != VkResult.Suboptimal) ||
       (present_result != 0i32 && present_result != suboptimal_result)) {
        if(result == VkResult.ErrorDeviceLost || present_result == (VkResult.ErrorDeviceLost as i32)) {
            var msg = swapchain_vk_message("vkQueuePresentKHR reported VK_ERROR_DEVICE_LOST", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result) || vulkan_result_is_out_of_memory(present_result as VkResult)) {
            var msg = swapchain_vk_message("vkQueuePresentKHR reported out-of-memory", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.OutOfMemory, msg.to_view(), &started)
        } else if(result == VkResult.ErrorOutOfDate || present_result == (VkResult.ErrorOutOfDate as i32)) {
            var msg = swapchain_vk_message("vkQueuePresentKHR reported an out-of-date swapchain", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.PresentFailed, msg.to_view(), &started)
        } else if(result == VkResult.ErrorSurfaceLost) {
            var msg = swapchain_vk_message("vkQueuePresentKHR reported a lost surface", result as i32)
            swapchain_fail(&mut out, GpuSwapchainStatus.PresentFailed, msg.to_view(), &started)
        } else {
            var code = result as i32
            if(result == VkResult.Success) { code = present_result }
            var msg = swapchain_vk_message("vkQueuePresentKHR failed", code)
            swapchain_fail(&mut out, GpuSwapchainStatus.PresentFailed, msg.to_view(), &started)
        }
        return out
    }
    out.presented_count = 1u32
    if(ctx.fns.queue_wait_idle != null) {
        unsafe { var _ = ctx.fns.queue_wait_idle(present_queue) }
    }
    out.present_micros = swapchain_elapsed_micros(&present_mark)

    out.status = GpuSwapchainStatus.Ok
    out.total_micros = swapchain_elapsed_micros(&started)
    out.message = note
    return out
}

public func swapchain_present(desc : &GpuSwapchainDesc) : GpuSwapchainFrame {
    var inject = SwapchainInjectState {
        acquire_lost : desc.inject_device_lost ||
                       desc.inject_device_lost_acquire_count > 0u8,
        acquire_oom : desc.inject_out_of_memory_acquire_count > 0u8,
        present_lost : desc.inject_device_lost_present_count > 0u8,
        present_oom : desc.inject_out_of_memory_present_count > 0u8
    }
    var frame = swapchain_present_impl(desc, inject)
    frame.gpu_attempts = 1u32
    frame.gpu_last_status = frame.status
    return frame
}

func swapchain_cpu_fallback(desc : &GpuSwapchainDesc, attempts : u32,
                            last_status : GpuSwapchainStatus) : GpuSwapchainFrame {
    var out = GpuSwapchainFrame.empty()
    out.status = GpuSwapchainStatus.Ok
    out.width = desc.width
    out.height = desc.height
    out.format = GpuSwapchainFormat.Rgba8Unorm
    out.device_index = 0xFFFFFFFFu32
    out.device_name = string("CPU fallback")
    out.software = true
    out.readback_available = desc.readback
    out.cpu_fallback = true
    out.gpu_attempts = attempts
    out.gpu_last_status = last_status
    out.message = string("GPU device lost/out-of-memory: CPU fallback clear buffer produced without presentation")
    var n64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.readback && desc.width > 0u32 && desc.height > 0u32 &&
       n64 <= 0xFFFFFFFFu64) {
        var n = n64 as u32
        out.readback_bytes = n
        out.pixels.resize(n as usize)
        var d = out.pixels.mutable_data()
        var count = desc.width * desc.height
        var i : u32 = 0u32
        while(i < count) {
            var o = (i * 4u32) as usize
            unsafe {
                d[o] = desc.clear.r; d[o + 1u32] = desc.clear.g
                d[o + 2u32] = desc.clear.b; d[o + 3u32] = desc.clear.a
            }
            i = i + 1u32
        }
    }
    return out
}

public func swapchain_present_recovering(desc : &GpuSwapchainDesc) : GpuSwapchainFrame {
    var lost_acq = desc.inject_device_lost_acquire_count
    var lost_pres = desc.inject_device_lost_present_count
    var oom_acq = desc.inject_out_of_memory_acquire_count
    var oom_pres = desc.inject_out_of_memory_present_count
    var attempts : u32 = 0u32
    var last_status = GpuSwapchainStatus.Ok
    while(attempts < GPU_FALLBACK_MAX_ATTEMPTS) {
        attempts = attempts + 1u32
        var inj = SwapchainInjectState {
            acquire_lost : desc.inject_device_lost || lost_acq > 0u8,
            acquire_oom : oom_acq > 0u8,
            present_lost : lost_pres > 0u8,
            present_oom : oom_pres > 0u8
        }
        var frame = swapchain_present_impl(desc, inj)
        frame.gpu_attempts = attempts
        if(frame.ok()) {
            frame.gpu_last_status = GpuSwapchainStatus.Ok
            frame.cpu_fallback = false
            return frame
        }
        last_status = frame.status
        if(frame.status != GpuSwapchainStatus.DeviceLost &&
           frame.status != GpuSwapchainStatus.OutOfMemory) {
            frame.gpu_last_status = frame.status
            return frame
        }
        if(frame.status == GpuSwapchainStatus.DeviceLost) {
            if(lost_acq > 0u8) { lost_acq = lost_acq - 1u8 }
            else if(lost_pres > 0u8) { lost_pres = lost_pres - 1u8 }
        } else {
            if(oom_acq > 0u8) { oom_acq = oom_acq - 1u8 }
            else if(oom_pres > 0u8) { oom_pres = oom_pres - 1u8 }
        }
    }
    return swapchain_cpu_fallback(desc, attempts, last_status)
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

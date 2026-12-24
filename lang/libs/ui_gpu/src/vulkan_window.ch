// P3.11c/P9.4 real windowed Vulkan WSI surface + swapchain + present.
//
// Additive to the headless primitives: the caller passes the native
// display/window handles owned by a live host window (GDK Wayland
// `wl_display`/`wl_surface` or GDK X11 `Display`/XID), and this binding creates
// a real VK_KHR_wayland_surface / VK_KHR_xlib_surface, an actual-extent
// swapchain, acquires an image, clears it, optionally reads it back, submits,
// and calls vkQueuePresentKHR on the real window. It does not render UI, has no
// shaders or pipelines, and never sets GpuProbe.renderer_implemented.
//
// The implementation is Chemical-only: the dynamic loader, Vulkan ABI subset,
// instance/device helpers and shared device entry-point table live in
// src/vulkan_dyn.ch. There is no C shim and no Vulkan development header
// dependency.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

// Native window-system backend for the WSI surface. `Auto` picks Wayland when
// both Wayland handles are non-null, otherwise X11, otherwise Win32; it never
// invents a handle.
public enum GpuWindowSurfaceBackend { Auto, Wayland, X11, Win32 }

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
    var win32_hinstance : u64
    var win32_hwnd : u64
    var skip_surface_ext : bool
    var skip_backend_ext : bool
    var skip_swapchain_ext : bool
    var loader_path : string
    // Test/diagnostic hooks: simulate explicit driver results without
    // fabricating hardware loss. Normal callers leave both at 0/false.
    var inject_out_of_date_count : u8
    var inject_device_lost : bool
    var inject_device_lost_acquire_count : u8
    var inject_device_lost_present_count : u8
    var inject_out_of_memory_acquire_count : u8
    var inject_out_of_memory_present_count : u8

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
            win32_hinstance : 0u64, win32_hwnd : 0u64,
            skip_surface_ext : false, skip_backend_ext : false,
            skip_swapchain_ext : false, loader_path : string(),
            inject_out_of_date_count : 0u8, inject_device_lost : false,
            inject_device_lost_acquire_count : 0u8,
            inject_device_lost_present_count : 0u8,
            inject_out_of_memory_acquire_count : 0u8,
            inject_out_of_memory_present_count : 0u8
        }
    }
}

@direct_init
public struct GpuWindowFrame {
    var status : GpuSwapchainStatus
    var backend : GpuWindowSurfaceBackend
    var wayland_surface_extension : bool
    var xlib_surface_extension : bool
    var win32_surface_extension : bool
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
    var cpu_fallback : bool
    var gpu_attempts : u32
    var gpu_last_status : GpuSwapchainStatus

    @make
    public func empty() : GpuWindowFrame {
        return GpuWindowFrame {
            status : GpuSwapchainStatus.InternalError, backend : GpuWindowSurfaceBackend.Auto,
            wayland_surface_extension : false, xlib_surface_extension : false,
            win32_surface_extension : false,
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
            pixels : vector<u8>(), message : string(),
            cpu_fallback : false, gpu_attempts : 0u32,
            gpu_last_status : GpuSwapchainStatus.Ok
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

// ── small helpers ───────────────────────────────────────────────────────────

// The texture primitive's still-C shim uses the same backend enum mapping.
func c_window_backend(backend : GpuWindowSurfaceBackend) : i32 {
    switch(backend) {
        GpuWindowSurfaceBackend.Auto => return 0i32
        GpuWindowSurfaceBackend.Wayland => return 1i32
        GpuWindowSurfaceBackend.X11 => return 2i32
        GpuWindowSurfaceBackend.Win32 => return 3i32
        default => return 0i32
    }
}

func window_elapsed_micros(started : &std::chrono::Instant) : u64 {
    return started.elapsed().as_micros() as u64
}

func window_fail(out : &mut GpuWindowFrame, status : GpuSwapchainStatus,
                 message : string_view, started : &std::chrono::Instant) {
    out.status = status
    out.message = string(message)
    out.total_micros = window_elapsed_micros(started)
}

// A helper result for swapchain recreation so the acquire and present paths can
// keep their distinct typed messages.
struct WindowStep {
    var ok : bool
    var status : GpuSwapchainStatus
    var message : string
}

func window_phase_message(prefix : string_view, phase : string_view) : string {
    var msg = string(prefix)
    msg.append_view(&phase)
    return msg
}

func window_phase_vk_message(prefix : string_view, phase : string_view, vk : i32) : string {
    var msg = window_phase_message(prefix, phase)
    msg.append_view(" (vk=")
    msg.append_integer(vk as bigint)
    msg.append(')')
    return msg
}

func window_apply_load_error(out : &mut GpuWindowFrame, err : &VkLoadError,
                             requested : bool, started : &std::chrono::Instant) {
    switch(err) {
        UnsupportedPlatform() => {
            window_fail(out, GpuSwapchainStatus.UnsupportedPlatform,
                        "dlopen is unavailable on this platform", started)
        }
        LoaderUnavailable(detail) => {
            if(requested) {
                window_fail(out, GpuSwapchainStatus.LoaderUnavailable,
                            "requested Vulkan loader path could not be loaded", started)
            } else {
                window_fail(out, GpuSwapchainStatus.LoaderUnavailable, detail.to_view(), started)
            }
        }
        MissingSymbol(_) => {
            window_fail(out, GpuSwapchainStatus.LoaderUnavailable,
                        "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", started)
        }
    }
}

// ── context + cleanup ───────────────────────────────────────────────────────
//
// One guard owns the native surface, every device-level handle and the resolved
// entry points. Its destructor is the single cleanup path, so every early
// return releases exactly what was created (reverse creation order) and always
// destroys the device before the instance guard and loader locals.
struct VkWindowContext {
    var instance : *mut void
    var device : *mut void
    var physical : *mut void
    var surface : VkSurfaceKHR
    var swapchain : VkSwapchainKHR
    var graphics_family : u32
    var present_family : u32
    var graphics_queue : *mut void
    var present_queue : *mut void
    var image_format : u32
    var color_space : u32
    var present_mode : u32
    var composite_alpha : u32
    var current_transform : u32
    var extent_width : u32
    var extent_height : u32
    var image_count : u32
    var readback_available : bool
    var images : [16]*mut void
    var image_total : u32
    var render_pass : *mut void
    var view : *mut void
    var framebuffer : *mut void
    var pool : *mut void
    var cmd : *mut void
    var readback_buffer : *mut void
    var readback_memory : *mut void
    var fence : *mut void
    var image_available : VkSemaphore
    var render_finished : VkSemaphore
    var mapped : *mut void
    var readback_coherent : bool
    var memory_properties : VkPhysicalDeviceMemoryProperties
    var get_surface_caps : PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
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
    }
}

// Destroy the per-frame framebuffer/image view. Kept separate because the
// acquire and present OUT_OF_DATE recreations both need it before touching the
// swapchain.
func window_destroy_frame(ctx : &mut VkWindowContext) {
    if(ctx.framebuffer != null && ctx.fns.destroy_framebuffer != null) {
        unsafe { ctx.fns.destroy_framebuffer(ctx.device, ctx.framebuffer, null) }
    }
    ctx.framebuffer = null
    if(ctx.view != null && ctx.fns.destroy_image_view != null) {
        unsafe { ctx.fns.destroy_image_view(ctx.device, ctx.view, null) }
    }
    ctx.view = null
}

func window_create_render_pass(ctx : &mut VkWindowContext) : i32 {
    var attachment = zeroed<VkAttachmentDescription>()
    attachment.flags = 0u32
    attachment.format = ctx.image_format
    attachment.samples = VK_SAMPLE_COUNT_1_BIT
    attachment.load_op = VK_ATTACHMENT_LOAD_OP_CLEAR
    attachment.store_op = VK_ATTACHMENT_STORE_OP_STORE
    attachment.stencil_load_op = VK_ATTACHMENT_LOAD_OP_DONT_CARE
    attachment.stencil_store_op = VK_ATTACHMENT_STORE_OP_DONT_CARE
    attachment.initial_layout = VK_IMAGE_LAYOUT_UNDEFINED
    if(ctx.readback_available) {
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
    var pass : *mut void = null
    var result = unsafe(ctx.fns.create_render_pass(ctx.device, &raw mut pass_info, null, &raw mut pass))
    if(result != VkResult.Success) { return result as i32 }
    if(pass == null) { return -1i32 }
    ctx.render_pass = pass
    return 0i32
}

// Create (or recreate) the swapchain and render pass at the actual surface
// extent. The caller has already filled the immutable device/surface fields.
func window_create_swapchain(ctx : &mut VkWindowContext,
                             caps : &VkSurfaceCapabilitiesKHR) : i32 {
    var desired = caps.min_image_count + 1u32
    if(caps.max_image_count != 0u32 && desired > caps.max_image_count) {
        desired = caps.max_image_count
    }
    if(desired < 1u32) { desired = 1u32 }
    ctx.image_count = desired

    var queue_family_indices = zeroed<[2]u32>()
    var info = zeroed<VkSwapchainCreateInfoKHR>()
    info.s_type = VkStructureType.SwapchainCreateInfoKhr
    info.surface = ctx.surface
    info.min_image_count = desired
    info.image_format = ctx.image_format
    info.image_color_space = ctx.color_space
    info.image_extent.width = ctx.extent_width
    info.image_extent.height = ctx.extent_height
    info.image_array_layers = 1u32
    info.image_usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
    if(ctx.readback_available) {
        info.image_usage = info.image_usage | VK_IMAGE_USAGE_TRANSFER_SRC_BIT
    }
    if(ctx.present_family == ctx.graphics_family) {
        info.image_sharing_mode = VK_SHARING_MODE_EXCLUSIVE
    } else {
        queue_family_indices[0] = ctx.graphics_family
        queue_family_indices[1] = ctx.present_family
        info.image_sharing_mode = VK_SHARING_MODE_CONCURRENT
        info.queue_family_index_count = 2u32
        info.p_queue_family_indices = &raw mut queue_family_indices[0]
    }
    info.pre_transform = ctx.current_transform
    info.composite_alpha = ctx.composite_alpha
    info.present_mode = ctx.present_mode
    info.clipped = VK_TRUE
    info.old_swapchain = 0u64

    var result = unsafe(ctx.fns.create_swapchain(ctx.device, &raw mut info, null,
                                                 &raw mut ctx.swapchain))
    if(result != VkResult.Success || ctx.swapchain == 0u64) {
        ctx.swapchain = 0u64
        if(result != VkResult.Success) { return result as i32 }
        return -1i32
    }
    var image_total : u32 = 0u32
    result = unsafe(ctx.fns.get_swapchain_images(ctx.device, ctx.swapchain,
                                                 &raw mut image_total, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) { return result as i32 }
    if(image_total == 0u32) { return -1i32 }
    ctx.image_total = image_total
    if(ctx.image_total > VK_SC_MAX_SWAPCHAIN_IMAGES) {
        ctx.image_total = VK_SC_MAX_SWAPCHAIN_IMAGES
    }
    result = unsafe(ctx.fns.get_swapchain_images(ctx.device, ctx.swapchain,
                                                 &raw mut ctx.image_total,
                                                 &raw mut ctx.images[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) { return result as i32 }
    return window_create_render_pass(ctx)
}

// Apply a freshly queried surface caps extent to the context. Returns false
// only when the surface reports a zero/invalid extent.
func window_update_extent_from_caps(ctx : &mut VkWindowContext,
                                    caps : &VkSurfaceCapabilitiesKHR) : bool {
    var w = ctx.extent_width
    var h = ctx.extent_height
    if(caps.current_extent.width != 0xFFFFFFFFu32 && caps.current_extent.width != 0u32) {
        w = caps.current_extent.width
        h = caps.current_extent.height
    }
    if(w < caps.min_image_extent.width) { w = caps.min_image_extent.width }
    if(w > caps.max_image_extent.width) { w = caps.max_image_extent.width }
    if(h < caps.min_image_extent.height) { h = caps.min_image_extent.height }
    if(h > caps.max_image_extent.height) { h = caps.max_image_extent.height }
    if(w == 0u32 || h == 0u32) { return false }
    ctx.extent_width = w
    ctx.extent_height = h
    return true
}

// Recreate the swapchain after OUT_OF_DATE. Continuous resizes are supported:
// the caller may invoke this repeatedly (bounded by the frame loop). The failed
// acquire/present may still be using the old handles, so idle first, then
// destroy per-frame/swapchain objects, refresh the surface caps/extent, grow the
// readback allocation if needed, and recreate the semaphores.
func window_recreate_swapchain(ctx : &mut VkWindowContext,
                               caps : &VkSurfaceCapabilitiesKHR,
                               phase : string_view) : WindowStep {
    if(ctx.fns.device_wait_idle != null) {
        unsafe { var _ = ctx.fns.device_wait_idle(ctx.device) }
    }
    window_destroy_frame(ctx)
    if(ctx.render_pass != null && ctx.fns.destroy_render_pass != null) {
        unsafe { ctx.fns.destroy_render_pass(ctx.device, ctx.render_pass, null) }
    }
    ctx.render_pass = null
    if(ctx.swapchain != 0u64 && ctx.fns.destroy_swapchain != null) {
        unsafe { ctx.fns.destroy_swapchain(ctx.device, ctx.swapchain, null) }
    }
    ctx.swapchain = 0u64
    if(ctx.image_available != 0u64 && ctx.fns.destroy_semaphore != null) {
        unsafe { ctx.fns.destroy_semaphore(ctx.device, ctx.image_available, null) }
    }
    ctx.image_available = 0u64
    if(ctx.render_finished != 0u64 && ctx.fns.destroy_semaphore != null) {
        unsafe { ctx.fns.destroy_semaphore(ctx.device, ctx.render_finished, null) }
    }
    ctx.render_finished = 0u64

    var fresh_caps = zeroed<VkSurfaceCapabilitiesKHR>()
    var have_caps = false
    if(ctx.get_surface_caps != null && ctx.physical != null) {
        var cr = unsafe(ctx.get_surface_caps(ctx.physical, ctx.surface, &raw mut fresh_caps))
        if(cr == VkResult.Success) { have_caps = true }
    }
    if(have_caps) {
        if(!window_update_extent_from_caps(ctx, &fresh_caps)) {
            return WindowStep {
                ok : false, status : GpuSwapchainStatus.SurfaceFailed,
                message : window_phase_message("surface produced zero extent after ", phase)
            }
        }
    } else {
        if(!window_update_extent_from_caps(ctx, caps)) {
            return WindowStep {
                ok : false, status : GpuSwapchainStatus.SurfaceFailed,
                message : window_phase_message("surface produced zero extent after ", phase)
            }
        }
    }

    if(ctx.readback_available) {
        if(ctx.readback_buffer != null && ctx.fns.destroy_buffer != null) {
            unsafe { ctx.fns.destroy_buffer(ctx.device, ctx.readback_buffer, null) }
        }
        ctx.readback_buffer = null
        if(ctx.readback_memory != null && ctx.fns.free_memory != null) {
            unsafe { ctx.fns.free_memory(ctx.device, ctx.readback_memory, null) }
        }
        ctx.readback_memory = null
        var rb_info = zeroed<VkBufferCreateInfo>()
        rb_info.s_type = VkStructureType.BufferCreateInfo
        rb_info.size = (ctx.extent_width as u64) * (ctx.extent_height as u64) * 4u64
        rb_info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT
        rb_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        var rb_result = unsafe(ctx.fns.create_buffer(ctx.device, &raw mut rb_info, null,
                                                     &raw mut ctx.readback_buffer))
        if(rb_result != VkResult.Success || ctx.readback_buffer == null) {
            return WindowStep {
                ok : false, status : GpuSwapchainStatus.MemoryFailed,
                message : window_phase_message("readback buffer recreation failed after ", phase)
            }
        }
        var rb_req = zeroed<VkMemoryRequirements>()
        unsafe { ctx.fns.get_buffer_memory_requirements(ctx.device, ctx.readback_buffer,
                                                        &raw mut rb_req) }
        var rb_type = vulkan_memory_type(&ctx.memory_properties, rb_req.memory_type_bits,
                                         VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                         VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
        if(rb_type < 0i32) {
            rb_type = vulkan_memory_type(&ctx.memory_properties, rb_req.memory_type_bits,
                                         VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
        }
        if(rb_type < 0i32) {
            return WindowStep {
                ok : false, status : GpuSwapchainStatus.MemoryFailed,
                message : window_phase_message("no HOST_VISIBLE memory for resized readback after ", phase)
            }
        }
        ctx.readback_coherent = (ctx.memory_properties.memory_types[rb_type as usize].property_flags & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) != 0u32
        var rb_alloc = zeroed<VkMemoryAllocateInfo>()
        rb_alloc.s_type = VkStructureType.MemoryAllocateInfo
        rb_alloc.allocation_size = rb_req.size
        rb_alloc.memory_type_index = rb_type as u32
        rb_result = unsafe(ctx.fns.allocate_memory(ctx.device, &raw mut rb_alloc, null,
                                                   &raw mut ctx.readback_memory))
        if(rb_result != VkResult.Success || ctx.readback_memory == null) {
            return WindowStep {
                ok : false, status : GpuSwapchainStatus.MemoryFailed,
                message : window_phase_message("readback memory recreation failed after ", phase)
            }
        }
        rb_result = unsafe(ctx.fns.bind_buffer_memory(ctx.device, ctx.readback_buffer,
                                                      ctx.readback_memory, 0u64))
        if(rb_result != VkResult.Success) {
            return WindowStep {
                ok : false, status : GpuSwapchainStatus.MemoryFailed,
                message : window_phase_message("readback bind recreation failed after ", phase)
            }
        }
    }

    var semaphore_info = zeroed<VkSemaphoreCreateInfo>()
    semaphore_info.s_type = VkStructureType.SemaphoreCreateInfo
    var result = unsafe(ctx.fns.create_semaphore(ctx.device, &raw mut semaphore_info, null,
                                                 &raw mut ctx.image_available))
    if(result != VkResult.Success || ctx.image_available == 0u64) {
        return WindowStep {
            ok : false, status : GpuSwapchainStatus.SwapchainFailed,
            message : window_phase_message("semaphore recreation failed after ", phase)
        }
    }
    result = unsafe(ctx.fns.create_semaphore(ctx.device, &raw mut semaphore_info, null,
                                             &raw mut ctx.render_finished))
    if(result != VkResult.Success || ctx.render_finished == 0u64) {
        return WindowStep {
            ok : false, status : GpuSwapchainStatus.SwapchainFailed,
            message : window_phase_message("semaphore recreation failed after ", phase)
        }
    }
    var swap_result = 0i32
    if(have_caps) {
        swap_result = window_create_swapchain(ctx, &fresh_caps)
    } else {
        swap_result = window_create_swapchain(ctx, caps)
    }
    if(swap_result != 0i32) {
        return WindowStep {
            ok : false, status : GpuSwapchainStatus.SwapchainFailed,
            message : window_phase_vk_message("swapchain recreation after ", phase, swap_result)
        }
    }
    return WindowStep { ok : true, status : GpuSwapchainStatus.Ok, message : string() }
}

// Resolve the WSI backend, never fabricating a native handle.
func window_resolve_backend(desc : &GpuWindowDesc, out : &mut GpuWindowFrame) : bool {
    if(desc.backend == GpuWindowSurfaceBackend.Wayland) {
        out.backend = GpuWindowSurfaceBackend.Wayland
        if(desc.wl_display == 0u64 || desc.wl_surface == 0u64) {
            return false
        }
        return true
    }
    if(desc.backend == GpuWindowSurfaceBackend.X11) {
        out.backend = GpuWindowSurfaceBackend.X11
        if(desc.x11_display == 0u64 || desc.x11_window == 0u64) {
            return false
        }
        return true
    }
    if(desc.backend == GpuWindowSurfaceBackend.Win32) {
        out.backend = GpuWindowSurfaceBackend.Win32
        if(desc.win32_hinstance == 0u64 || desc.win32_hwnd == 0u64) {
            return false
        }
        return true
    }
    if(desc.wl_display != 0u64 && desc.wl_surface != 0u64) {
        out.backend = GpuWindowSurfaceBackend.Wayland
        return true
    }
    if(desc.x11_display != 0u64 && desc.x11_window != 0u64) {
        out.backend = GpuWindowSurfaceBackend.X11
        return true
    }
    if(desc.win32_hinstance != 0u64 && desc.win32_hwnd != 0u64) {
        out.backend = GpuWindowSurfaceBackend.Win32
        return true
    }
    return false
}

// ── real native-window surface + swapchain + present ────────────────────────

// Create a real Wayland or Xlib surface from live host handles, an actual-extent
// swapchain, acquire an image, clear it through a CLEAR render pass, optionally
// read it back into tightly packed RGBA8 bytes (BGRA8 image formats are
// byte-swapped), submit with a fence and real semaphores, and call
// vkQueuePresentKHR on the real window. OUT_OF_DATE is handled by one honest
// recreation, SUBOPTIMAL is accepted but counted, and every other failure is a
// typed status.
//
// A window surface may have a fixed `currentExtent` larger than the caller's
// logical size (e.g. a HiDPI X11 XID). This path allocates the exact actual
// extent before mapping, so the former C `BufferTooSmall` retry is unnecessary.
//
// This is not UI acceleration and does not set GpuProbe.renderer_implemented.
struct WindowInjectState {
    var acquire_lost : bool
    var acquire_oom : bool
    var present_lost : bool
    var present_oom : bool
}

func window_present_impl(desc : &GpuWindowDesc,
                         inject : WindowInjectState) : GpuWindowFrame {
    var started = std::chrono::Instant.now()
    var out = GpuWindowFrame.empty()

    if(desc.width == 0u32 || desc.height == 0u32) {
        window_fail(&mut out, GpuSwapchainStatus.InvalidArgument,
                    "width and height must be non-zero", &started)
        return out
    }
    if(desc.width > VK_SC_MAX_DIMENSION || desc.height > VK_SC_MAX_DIMENSION) {
        window_fail(&mut out, GpuSwapchainStatus.InvalidArgument,
                    "window exceeds the supported 16384x16384 bound", &started)
        return out
    }
    if(desc.frames == 0u32 || desc.frames > 64u32) {
        window_fail(&mut out, GpuSwapchainStatus.InvalidArgument,
                    "frames must be between 1 and 64", &started)
        return out
    }
    var required64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(required64 > 0xFFFFFFFFu64) {
        window_fail(&mut out, GpuSwapchainStatus.InvalidArgument,
                    "frame byte count exceeds the 32-bit result bound", &started)
        return out
    }
    out.frames_requested = desc.frames

    if(!window_resolve_backend(desc, &mut out)) {
        if(desc.backend == GpuWindowSurfaceBackend.Wayland) {
            window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed,
                        "Wayland backend selected but wl_display/wl_surface is null", &started)
        } else if(desc.backend == GpuWindowSurfaceBackend.X11) {
            window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed,
                        "X11 backend selected but Display/XID is null", &started)
        } else if(desc.backend == GpuWindowSurfaceBackend.Win32) {
            window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed,
                        "Win32 backend selected but HINSTANCE/HWND is null", &started)
        } else {
            window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed,
                        "no native display/window handles (Wayland wl_display/wl_surface, X11 Display/XID, or Win32 HINSTANCE/HWND)", &started)
        }
        return out
    }

    if(!vulkan_probe_layout_ok() || !vulkan_offscreen_layout_ok() ||
       !vulkan_swapchain_layout_ok() || !vulkan_window_layout_ok()) {
        window_fail(&mut out, GpuSwapchainStatus.InternalError,
                    "Vulkan ABI layout mismatch", &started)
        return out
    }
    if(!vulkan_dyn_supported()) {
        window_fail(&mut out, GpuSwapchainStatus.UnsupportedPlatform,
                    "dlopen is unavailable on this platform", &started)
        return out
    }

    var requested_loader = desc.loader_path.size() > 0u
    var opened = open_vulkan_loader(desc.loader_path.to_view())
    if(opened.is_err()) {
        var Err(load_err) = opened else return out
        window_apply_load_error(&mut out, &load_err, requested_loader, &started)
        return out
    }
    var Ok(loader) = opened else return out
    if(loader.get_device_proc == null) {
        window_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable,
                    "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", &started)
        return out
    }

    var wayland_backend = out.backend == GpuWindowSurfaceBackend.Wayland
    var win32_backend = out.backend == GpuWindowSurfaceBackend.Win32
    var backend_ext : *char = "VK_KHR_xlib_surface\0" as *char
    if(wayland_backend) { backend_ext = "VK_KHR_wayland_surface\0" as *char }
    if(win32_backend) { backend_ext = "VK_KHR_win32_surface\0" as *char }

    // Enumerate instance extensions and require VK_KHR_surface + the active
    // backend surface extension. Injected skip flags simulate a missing
    // extension without touching a native handle.
    var enumerate_instance_ext_raw = instance_proc_or_null(&loader, null, "vkEnumerateInstanceExtensionProperties\0" as *char)
    if(enumerate_instance_ext_raw == null) {
        window_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable,
                    "Vulkan loader is missing vkEnumerateInstanceExtensionProperties", &started)
        return out
    }
    var enumerate_instance_ext = enumerate_instance_ext_raw as PFN_vkEnumerateInstanceExtensionProperties
    var instance_exts = zeroed<[128]VkExtensionProperties>()
    var ext_count : u32 = 0u32
    var result = unsafe(enumerate_instance_ext(null, &raw mut ext_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkEnumerateInstanceExtensionProperties(count) failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable, msg.to_view(), &started)
        return out
    }
    if(ext_count > VK_SC_MAX_EXTENSIONS) { ext_count = VK_SC_MAX_EXTENSIONS }
    if(ext_count != 0u32) {
        result = unsafe(enumerate_instance_ext(null, &raw mut ext_count, &raw mut instance_exts[0]))
        if(result != VkResult.Success && result != VkResult.Incomplete) {
            var msg = swapchain_vk_message("vkEnumerateInstanceExtensionProperties(list) failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable, msg.to_view(), &started)
            return out
        }
    }
    var have_surface = vk_extension_present(&raw mut instance_exts[0], ext_count, "VK_KHR_surface\0" as *char)
    var have_wayland = vk_extension_present(&raw mut instance_exts[0], ext_count, "VK_KHR_wayland_surface\0" as *char)
    var have_xlib = vk_extension_present(&raw mut instance_exts[0], ext_count, "VK_KHR_xlib_surface\0" as *char)
    var have_win32 = vk_extension_present(&raw mut instance_exts[0], ext_count, "VK_KHR_win32_surface\0" as *char)
    out.wayland_surface_extension = have_wayland
    out.xlib_surface_extension = have_xlib
    out.win32_surface_extension = have_win32
    if(desc.skip_surface_ext) { have_surface = false }
    if(desc.skip_backend_ext) {
        if(wayland_backend) { have_wayland = false }
        else if(win32_backend) { have_win32 = false }
        else { have_xlib = false }
    }
    var have_backend = have_xlib
    if(wayland_backend) { have_backend = have_wayland }
    if(win32_backend) { have_backend = have_win32 }
    if(!have_surface || !have_backend) {
        if(!have_surface) {
            window_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                        "VK_KHR_surface is unavailable", &started)
        } else if(wayland_backend) {
            window_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                        "VK_KHR_wayland_surface is unavailable", &started)
        } else if(win32_backend) {
            window_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                        "VK_KHR_win32_surface is unavailable", &started)
        } else {
            window_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                        "VK_KHR_xlib_surface is unavailable", &started)
        }
        return out
    }

    var instance_ext_names = zeroed<[2]*char>()
    instance_ext_names[0] = "VK_KHR_surface\0" as *char
    instance_ext_names[1] = backend_ext
    var created = vk_create_instance(&loader, "Chemical UI window swapchain\0" as *char,
                                     &raw mut instance_ext_names[0], 2u32)
    var instance_guard = VkInstanceGuard { instance : created.instance, destroy : created.destroy }
    if(!created.attempted) {
        window_fail(&mut out, GpuSwapchainStatus.LoaderUnavailable,
                    "Vulkan loader is missing vkCreateInstance", &started)
        return out
    }
    if(created.result != 0i32 || created.instance == null) {
        var msg = swapchain_vk_message("vkCreateInstance failed", created.result)
        window_fail(&mut out, GpuSwapchainStatus.InstanceFailed, msg.to_view(), &started)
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
    var destroy_surface_raw = instance_proc_or_null(&loader, instance, "vkDestroySurfaceKHR\0" as *char)
    if(destroy_surface_raw == null) {
        destroy_surface_raw = loader_symbol_or_null(&loader, "vkDestroySurfaceKHR\0" as *char)
    }
    var create_device_raw = instance_proc_or_null(&loader, instance, "vkCreateDevice\0" as *char)
    var create_wayland_raw : *mut void = null
    var create_xlib_raw : *mut void = null
    var create_win32_raw : *mut void = null
    if(wayland_backend) {
        create_wayland_raw = instance_proc_or_null(&loader, instance, "vkCreateWaylandSurfaceKHR\0" as *char)
    } else if(win32_backend) {
        create_win32_raw = instance_proc_or_null(&loader, instance, "vkCreateWin32SurfaceKHR\0" as *char)
    } else {
        create_xlib_raw = instance_proc_or_null(&loader, instance, "vkCreateXlibSurfaceKHR\0" as *char)
    }
    var surface_entry_missing = create_xlib_raw == null
    if(wayland_backend) { surface_entry_missing = create_wayland_raw == null }
    if(win32_backend) { surface_entry_missing = create_win32_raw == null }
    if(enumerate_devices_raw == null || props_raw == null || queues_raw == null ||
       memory_raw == null || surface_support_raw == null || surface_caps_raw == null ||
       surface_formats_raw == null || present_modes_raw == null ||
       device_ext_raw == null || destroy_surface_raw == null || create_device_raw == null ||
       surface_entry_missing) {
        window_fail(&mut out, GpuSwapchainStatus.InstanceFailed,
                    "Vulkan instance is missing required WSI entry points", &started)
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
    var destroy_surface = destroy_surface_raw as PFN_vkDestroySurfaceKHR
    var create_device = create_device_raw as PFN_vkCreateDevice
    var create_wayland_surface = create_wayland_raw as PFN_vkCreateWaylandSurfaceKHR
    var create_xlib_surface = create_xlib_raw as PFN_vkCreateXlibSurfaceKHR
    var create_win32_surface = create_win32_raw as PFN_vkCreateWin32SurfaceKHR

    // Declaration order is the cleanup order: surface/device guard first, then
    // the instance guard, then the loader.
    var ctx = zeroed:unsafe<VkWindowContext>()
    ctx.instance = instance
    ctx.destroy_surface = destroy_surface

    if(wayland_backend) {
        var surface_info = zeroed<VkWaylandSurfaceCreateInfoKHR>()
        surface_info.s_type = VkStructureType.WaylandSurfaceCreateInfoKhr
        surface_info.p_display = desc.wl_display as *mut void
        surface_info.p_surface = desc.wl_surface as *mut void
        result = unsafe(create_wayland_surface(instance, &raw mut surface_info, null,
                                               &raw mut ctx.surface))
        if(result != VkResult.Success || ctx.surface == 0u64) {
            var msg = swapchain_vk_message("vkCreateWaylandSurfaceKHR failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
            return out
        }
    } else if(win32_backend) {
        var surface_info = zeroed<VkWin32SurfaceCreateInfoKHR>()
        surface_info.s_type = VkStructureType.Win32SurfaceCreateInfoKhr
        surface_info.hinstance = desc.win32_hinstance as *mut void
        surface_info.hwnd = desc.win32_hwnd as *mut void
        result = unsafe(create_win32_surface(instance, &raw mut surface_info, null,
                                             &raw mut ctx.surface))
        if(result != VkResult.Success || ctx.surface == 0u64) {
            var msg = swapchain_vk_message("vkCreateWin32SurfaceKHR failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
            return out
        }
    } else {
        var surface_info = zeroed<VkXlibSurfaceCreateInfoKHR>()
        surface_info.s_type = VkStructureType.XlibSurfaceCreateInfoKhr
        surface_info.dpy = desc.x11_display as *mut void
        surface_info.window = desc.x11_window
        result = unsafe(create_xlib_surface(instance, &raw mut surface_info, null,
                                            &raw mut ctx.surface))
        if(result != VkResult.Success || ctx.surface == 0u64) {
            var msg = swapchain_vk_message("vkCreateXlibSurfaceKHR failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
            return out
        }
    }
    out.surface_created = true

    var physical = zeroed<[16]*mut void>()
    var physical_count : u32 = 0u32
    result = unsafe(enumerate_devices(instance, &raw mut physical_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkEnumeratePhysicalDevices(count) failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(physical_count == 0u32) {
        window_fail(&mut out, GpuSwapchainStatus.NoDevice,
                    "Vulkan loader/instance present but no physical device was enumerated", &started)
        return out
    }
    if(physical_count > VK_PROBE_MAX_PHYSICAL_DEVICES) {
        physical_count = VK_PROBE_MAX_PHYSICAL_DEVICES
    }
    result = unsafe(enumerate_devices(instance, &raw mut physical_count, &raw mut physical[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkEnumeratePhysicalDevices(devices) failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(desc.skip_swapchain_ext) {
        window_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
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
        unsafe { get_props(physical[i as usize], &raw mut props) }
        var soft = (props.device_type == VkPhysicalDeviceType.Cpu) ||
                   name_is_software(&raw mut props.device_name[0])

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
        if(!has_swapchain) {
            i = i + 1u32
            continue
        }
        saw_swapchain_extension = true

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
            i = i + 1u32
            continue
        }

        var queues = zeroed<[32]VkQueueFamilyProperties>()
        var queue_count : u32 = VK_PROBE_MAX_QUEUE_FAMILIES
        unsafe { get_queues(physical[i as usize], &raw mut queue_count, null) }
        if(queue_count > VK_PROBE_MAX_QUEUE_FAMILIES) {
            queue_count = VK_PROBE_MAX_QUEUE_FAMILIES
        }
        if(queue_count == 0u32) {
            i = i + 1u32
            continue
        }
        unsafe { get_queues(physical[i as usize], &raw mut queue_count, &raw mut queues[0]) }

        var family : u32 = 0u32
        var family_queues : u32 = 0u32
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
        if(!has_graphics) {
            i = i + 1u32
            continue
        }
        saw_graphics_family = true

        var has_present = false
        var support : VkBool32 = 0u32
        if(unsafe(get_surface_support(physical[i as usize], family, ctx.surface,
                                      &raw mut support)) == VkResult.Success && support != 0u32) {
            present_family = family
            present_queues = family_queues
            has_present = true
        }
        if(!has_present) {
            j = 0u32
            while(j < queue_count) {
                if(j != family) {
                    var other : VkBool32 = 0u32
                    if(unsafe(get_surface_support(physical[i as usize], j, ctx.surface,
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
            window_fail(&mut out, GpuSwapchainStatus.NoDevice,
                        "requested Vulkan device index was not found (or lacks graphics/present/swapchain)", &started)
        } else if(!saw_swapchain_extension) {
            window_fail(&mut out, GpuSwapchainStatus.ExtensionUnavailable,
                        "no physical device exposes VK_KHR_swapchain", &started)
        } else if(saw_graphics_family && !saw_present_family) {
            window_fail(&mut out, GpuSwapchainStatus.PresentUnsupported,
                        "no graphics queue family supports presentation to the native window surface", &started)
        } else if(desc.selection == GpuSwapchainSelection.Hardware) {
            window_fail(&mut out, GpuSwapchainStatus.NoDevice,
                        "no hardware Vulkan device with a graphics/present queue is available", &started)
        } else if(desc.selection == GpuSwapchainSelection.Software) {
            window_fail(&mut out, GpuSwapchainStatus.NoDevice,
                        "no software Vulkan device with a graphics/present queue is available", &started)
        } else if(desc.selection == GpuSwapchainSelection.Auto) {
            window_fail(&mut out, GpuSwapchainStatus.NoDevice,
                        "no Vulkan device with a graphics/present queue is available (software may be disallowed)", &started)
        } else {
            window_fail(&mut out, GpuSwapchainStatus.NoDevice,
                        "no Vulkan physical device exposes a graphics/present queue", &started)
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
    result = unsafe(get_surface_caps(chosen, ctx.surface, &raw mut caps))
    if(result != VkResult.Success) {
        var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfaceCapabilitiesKHR failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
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
    out.current_transform = caps.current_transform

    var formats = zeroed<[64]VkSurfaceFormatKHR>()
    var format_count : u32 = 0u32
    result = unsafe(get_surface_formats(chosen, ctx.surface, &raw mut format_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfaceFormatsKHR(count) failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
        return out
    }
    if(format_count == 0u32) {
        window_fail(&mut out, GpuSwapchainStatus.UnsupportedPlatform,
                    "native window surface reports no swapchain formats", &started)
        return out
    }
    out.format_count = format_count
    if(format_count > VK_SC_MAX_SURFACE_FORMATS) { format_count = VK_SC_MAX_SURFACE_FORMATS }
    result = unsafe(get_surface_formats(chosen, ctx.surface, &raw mut format_count, &raw mut formats[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfaceFormatsKHR(list) failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.SurfaceFailed, msg.to_view(), &started)
        return out
    }

    var requested_format : u32 = VK_FORMAT_B8G8R8A8_UNORM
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
            window_fail(&mut out, GpuSwapchainStatus.UnsupportedPlatform,
                        "requested swapchain format is not exposed by the native window surface", &started)
            return out
        }
    } else {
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
    result = unsafe(get_present_modes(chosen, ctx.surface, &raw mut present_mode_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfacePresentModesKHR(count) failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.PresentUnsupported, msg.to_view(), &started)
        return out
    }
    out.present_mode_count = present_mode_count
    if(present_mode_count > VK_SC_MAX_PRESENT_MODES) {
        present_mode_count = VK_SC_MAX_PRESENT_MODES
    }
    if(present_mode_count != 0u32) {
        result = unsafe(get_present_modes(chosen, ctx.surface, &raw mut present_mode_count, &raw mut present_modes[0]))
        if(result != VkResult.Success && result != VkResult.Incomplete) {
            var msg = swapchain_vk_message("vkGetPhysicalDeviceSurfacePresentModesKHR(list) failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.PresentUnsupported, msg.to_view(), &started)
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
        window_fail(&mut out, GpuSwapchainStatus.PresentUnsupported,
                    "native window surface reports no present modes", &started)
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
        window_fail(&mut out, GpuSwapchainStatus.UnsupportedPlatform,
                    "native window surface produced a zero swapchain extent", &started)
        return out
    }

    var readback_available = false
    if(desc.readback && (caps.supported_usage_flags & VK_IMAGE_USAGE_TRANSFER_SRC_BIT) != 0u32) {
        readback_available = true
    }
    var actual_required : u64 = 0u64
    if(readback_available) {
        actual_required = (extent_width as u64) * (extent_height as u64) * 4u64
        if(actual_required > 0xFFFFFFFFu64) {
            window_fail(&mut out, GpuSwapchainStatus.InvalidArgument,
                        "actual window swapchain byte count exceeds the 32-bit result bound", &started)
            return out
        }
        out.readback_bytes = actual_required as u32
        out.pixels.resize(actual_required as usize)
    }
    var note = string()
    if(!readback_available && desc.readback) {
        swapchain_note(&mut note, "readback unavailable: window swapchain usage lacks TRANSFER_SRC")
    }
    if(present_mode_fallback) {
        swapchain_note(&mut note, "requested present mode unavailable; using a supported mode")
    }

    // Prefer PRE_MULTIPLIED (alpha-honouring hidden windows), then OPAQUE. The
    // test default is a fully transparent clear, so this ordering keeps a hidden
    // window invisible instead of flashing the desktop.
    var composite_alpha : VkFlags = VK_COMPOSITE_ALPHA_INHERIT_BIT
    if((caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT) != 0u32) {
        composite_alpha = VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT
    } else if((caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_OPAQUE_BIT) != 0u32) {
        composite_alpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT
    } else if((caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT) != 0u32) {
        composite_alpha = VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT
    }

    ctx.image_format = image_format
    ctx.color_space = color_space
    ctx.present_mode = chosen_present_mode
    ctx.composite_alpha = composite_alpha
    ctx.current_transform = caps.current_transform
    ctx.extent_width = extent_width
    ctx.extent_height = extent_height
    ctx.graphics_family = graphics_family
    ctx.present_family = present_family
    ctx.readback_available = readback_available
    ctx.physical = chosen
    ctx.get_surface_caps = get_surface_caps
    ctx.memory_properties = chosen_memory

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
    result = unsafe(create_device(chosen, &raw mut device_info, null, &raw mut ctx.device))
    if(result != VkResult.Success || ctx.device == null) {
        var msg = swapchain_vk_message("vkCreateDevice failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.DeviceFailed, msg.to_view(), &started)
        return out
    }

    vk_load_device_functions(&mut ctx.fns, &loader, ctx.device, instance)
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
       ctx.fns.reset_fences == null || ctx.fns.queue_submit == null ||
       ctx.fns.wait_for_fences == null || ctx.fns.queue_wait_idle == null ||
       ctx.fns.map_memory == null || ctx.fns.unmap_memory == null ||
       ctx.fns.invalidate_mapped_memory_ranges == null) {
        window_fail(&mut out, GpuSwapchainStatus.InternalError,
                    "logical device is missing required device-level entry points", &started)
        return out
    }
    if(readback_available && ctx.fns.cmd_copy_image_to_buffer == null) {
        window_fail(&mut out, GpuSwapchainStatus.InternalError,
                    "logical device is missing vkCmdCopyImageToBuffer for readback", &started)
        return out
    }

    var graphics_queue : *mut void = null
    unsafe { ctx.fns.get_device_queue(ctx.device, graphics_family, 0u32, &raw mut graphics_queue) }
    if(graphics_queue == null) {
        window_fail(&mut out, GpuSwapchainStatus.DeviceFailed,
                    "vkGetDeviceQueue returned no graphics queue", &started)
        return out
    }
    var present_queue = graphics_queue
    if(present_family != graphics_family) {
        present_queue = null
        unsafe { ctx.fns.get_device_queue(ctx.device, present_family, 0u32, &raw mut present_queue) }
        if(present_queue == null) {
            window_fail(&mut out, GpuSwapchainStatus.DeviceFailed,
                        "vkGetDeviceQueue returned no present queue", &started)
            return out
        }
    }
    ctx.graphics_queue = graphics_queue
    ctx.present_queue = present_queue

    var swap_result = window_create_swapchain(&mut ctx, &caps)
    if(swap_result != 0i32) {
        var msg = swapchain_vk_message("vkCreateSwapchainKHR failed for the native window surface", swap_result)
        window_fail(&mut out, GpuSwapchainStatus.SwapchainFailed, msg.to_view(), &started)
        return out
    }
    out.width = ctx.extent_width
    out.height = ctx.extent_height
    out.format = c_swapchain_format(ctx.image_format)
    out.color_space = ctx.color_space
    out.present_mode = c_swapchain_present_mode(ctx.present_mode)
    out.composite_alpha = ctx.composite_alpha
    out.image_count = ctx.image_total
    out.readback_available = readback_available
    if(readback_available) {
        out.readback_bytes = ctx.extent_width * ctx.extent_height * 4u32
    }

    var semaphore_info = zeroed<VkSemaphoreCreateInfo>()
    semaphore_info.s_type = VkStructureType.SemaphoreCreateInfo
    result = unsafe(ctx.fns.create_semaphore(ctx.device, &raw mut semaphore_info, null,
                                             &raw mut ctx.image_available))
    if(result != VkResult.Success || ctx.image_available == 0u64) {
        var msg = swapchain_vk_message("vkCreateSemaphore(image available) failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.SwapchainFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.fns.create_semaphore(ctx.device, &raw mut semaphore_info, null,
                                             &raw mut ctx.render_finished))
    if(result != VkResult.Success || ctx.render_finished == 0u64) {
        var msg = swapchain_vk_message("vkCreateSemaphore(render finished) failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.SwapchainFailed, msg.to_view(), &started)
        return out
    }

    var fence_info = zeroed<VkFenceCreateInfo>()
    fence_info.s_type = VkStructureType.FenceCreateInfo
    result = unsafe(ctx.fns.create_fence(ctx.device, &raw mut fence_info, null, &raw mut ctx.fence))
    if(result != VkResult.Success || ctx.fence == null) {
        var msg = swapchain_vk_message("vkCreateFence failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.FenceFailed, msg.to_view(), &started)
        return out
    }

    var pool_info = zeroed<VkCommandPoolCreateInfo>()
    pool_info.s_type = VkStructureType.CommandPoolCreateInfo
    pool_info.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT
    pool_info.queue_family_index = graphics_family
    result = unsafe(ctx.fns.create_command_pool(ctx.device, &raw mut pool_info, null,
                                                &raw mut ctx.pool))
    if(result != VkResult.Success || ctx.pool == null) {
        var msg = swapchain_vk_message("vkCreateCommandPool failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    var cmd_alloc = zeroed<VkCommandBufferAllocateInfo>()
    cmd_alloc.s_type = VkStructureType.CommandBufferAllocateInfo
    cmd_alloc.command_pool = ctx.pool
    cmd_alloc.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY
    cmd_alloc.command_buffer_count = 1u32
    result = unsafe(ctx.fns.allocate_command_buffers(ctx.device, &raw mut cmd_alloc, &raw mut ctx.cmd))
    if(result != VkResult.Success || ctx.cmd == null) {
        var msg = swapchain_vk_message("vkAllocateCommandBuffers failed", result as i32)
        window_fail(&mut out, GpuSwapchainStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    var readback_coherent = false
    if(readback_available) {
        var buffer_info = zeroed<VkBufferCreateInfo>()
        buffer_info.s_type = VkStructureType.BufferCreateInfo
        buffer_info.size = out.readback_bytes as u64
        buffer_info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT
        buffer_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        result = unsafe(ctx.fns.create_buffer(ctx.device, &raw mut buffer_info, null,
                                              &raw mut ctx.readback_buffer))
        if(result != VkResult.Success || ctx.readback_buffer == null) {
            var msg = swapchain_vk_message("vkCreateBuffer(readback) failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
        var buffer_req = zeroed<VkMemoryRequirements>()
        unsafe { ctx.fns.get_buffer_memory_requirements(ctx.device, ctx.readback_buffer, &raw mut buffer_req) }
        var memory_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
                                             VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
        if(memory_type < 0i32) {
            memory_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
                                             VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
        }
        if(memory_type < 0i32) {
            window_fail(&mut out, GpuSwapchainStatus.MemoryFailed,
                        "no HOST_VISIBLE memory type satisfies the readback buffer", &started)
            return out
        }
        out.memory_type_index = memory_type as u32
        readback_coherent = (chosen_memory.memory_types[memory_type as usize].property_flags &
                             VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) != 0u32
        ctx.readback_coherent = readback_coherent
        var alloc_info = zeroed<VkMemoryAllocateInfo>()
        alloc_info.s_type = VkStructureType.MemoryAllocateInfo
        alloc_info.allocation_size = buffer_req.size
        alloc_info.memory_type_index = memory_type as u32
        result = unsafe(ctx.fns.allocate_memory(ctx.device, &raw mut alloc_info, null,
                                                &raw mut ctx.readback_memory))
        if(result != VkResult.Success || ctx.readback_memory == null) {
            var msg = swapchain_vk_message("vkAllocateMemory(readback) failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
        result = unsafe(ctx.fns.bind_buffer_memory(ctx.device, ctx.readback_buffer,
                                                   ctx.readback_memory, 0u64))
        if(result != VkResult.Success) {
            var msg = swapchain_vk_message("vkBindBufferMemory failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
    }

    out.init_micros = window_elapsed_micros(&started)
    if(readback_available) {
        out.readback_bytes = ctx.extent_width * ctx.extent_height * 4u32
    } else {
        out.readback_bytes = 0u32
    }

    // Real frame loop: acquire -> clear -> optional readback -> submit ->
    // vkQueuePresentKHR, with continuous (bounded) OUT_OF_DATE recreation.
    const WINDOW_MAX_RECREATIONS : u32 = 8u32
    var frame : u32 = 0u32
    var recreations : u32 = 0u32
    var injected_ood : u32 = 0u32
    while(frame < desc.frames) {
        var acquire_mark = std::chrono::Instant.now()
        var acquired_index : u32 = 0u32
        var frame_result = unsafe(ctx.fns.acquire_next_image(ctx.device, ctx.swapchain,
                                                             VK_ACQUIRE_TIMEOUT_NS,
                                                             ctx.image_available, null,
                                                             &raw mut acquired_index))
        if(inject.acquire_lost) {
            frame_result = VkResult.ErrorDeviceLost
        } else if(inject.acquire_oom) {
            frame_result = VkResult.ErrorOutOfDeviceMemory
        } else if(injected_ood < (desc.inject_out_of_date_count as u32)) {
            injected_ood = injected_ood + 1u32
            frame_result = VkResult.ErrorOutOfDate
        }
        if(frame_result == VkResult.ErrorOutOfDate) {
            out.out_of_date_count = out.out_of_date_count + 1u32
            if(recreations >= WINDOW_MAX_RECREATIONS) {
                var msg = swapchain_vk_message("vkAcquireNextImageKHR reported persistent OUT_OF_DATE",
                                               frame_result as i32)
                window_fail(&mut out, GpuSwapchainStatus.AcquireFailed, msg.to_view(), &started)
                return out
            }
            var rec = window_recreate_swapchain(&mut ctx, &caps, "OUT_OF_DATE")
            if(!rec.ok) {
                window_fail(&mut out, rec.status, rec.message.to_view(), &started)
                return out
            }
            recreations = recreations + 1u32
            out.recreated_count = recreations
            out.image_count = ctx.image_total
            out.width = ctx.extent_width
            out.height = ctx.extent_height
            out.format = c_swapchain_format(ctx.image_format)
            if(readback_available) {
                out.readback_bytes = ctx.extent_width * ctx.extent_height * 4u32
            }
            continue
        }
        if(vulkan_result_is_device_lost(frame_result)) {
            var msg = swapchain_vk_message("vkAcquireNextImageKHR reported VK_ERROR_DEVICE_LOST",
                                           frame_result as i32)
            window_fail(&mut out, GpuSwapchainStatus.DeviceLost, msg.to_view(), &started)
            return out
        }
        if(vulkan_result_is_out_of_memory(frame_result)) {
            var msg = swapchain_vk_message("vkAcquireNextImageKHR reported out-of-memory",
                                           frame_result as i32)
            window_fail(&mut out, GpuSwapchainStatus.OutOfMemory, msg.to_view(), &started)
            return out
        }
        if(frame_result == VkResult.Suboptimal) {
            out.suboptimal_count = out.suboptimal_count + 1u32
        } else if(frame_result == VkResult.Timeout || frame_result == VkResult.NotReady) {
            var msg = swapchain_vk_message("vkAcquireNextImageKHR timed out (5s)", frame_result as i32)
            window_fail(&mut out, GpuSwapchainStatus.AcquireFailed, msg.to_view(), &started)
            return out
        } else if(frame_result != VkResult.Success) {
            var msg = swapchain_vk_message("vkAcquireNextImageKHR failed", frame_result as i32)
            window_fail(&mut out, GpuSwapchainStatus.AcquireFailed, msg.to_view(), &started)
            return out
        }
        out.acquire_micros = out.acquire_micros + window_elapsed_micros(&acquire_mark)
        out.acquired_count = out.acquired_count + 1u32
        out.frames_acquired = out.frames_acquired + 1u32
        if(acquired_index >= ctx.image_total) {
            window_fail(&mut out, GpuSwapchainStatus.AcquireFailed,
                        "vkAcquireNextImageKHR returned an out-of-range image index", &started)
            return out
        }
        out.acquired_index = acquired_index
        var acquired_image = ctx.images[acquired_index as usize]

        var view_info = zeroed<VkImageViewCreateInfo>()
        view_info.s_type = VkStructureType.ImageViewCreateInfo
        view_info.image = acquired_image
        view_info.view_type = VK_IMAGE_VIEW_TYPE_2D
        view_info.format = ctx.image_format
        view_info.components.r = VK_COMPONENT_SWIZZLE_IDENTITY
        view_info.components.g = VK_COMPONENT_SWIZZLE_IDENTITY
        view_info.components.b = VK_COMPONENT_SWIZZLE_IDENTITY
        view_info.components.a = VK_COMPONENT_SWIZZLE_IDENTITY
        view_info.subresource_range.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
        view_info.subresource_range.base_mip_level = 0u32
        view_info.subresource_range.level_count = 1u32
        view_info.subresource_range.base_array_layer = 0u32
        view_info.subresource_range.layer_count = 1u32
        result = unsafe(ctx.fns.create_image_view(ctx.device, &raw mut view_info, null,
                                                  &raw mut ctx.view))
        if(result != VkResult.Success || ctx.view == null) {
            var msg = swapchain_vk_message("vkCreateImageView failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.ImageFailed, msg.to_view(), &started)
            return out
        }

        var fb_info = zeroed<VkFramebufferCreateInfo>()
        fb_info.s_type = VkStructureType.FramebufferCreateInfo
        fb_info.render_pass = ctx.render_pass
        fb_info.attachment_count = 1u32
        fb_info.p_attachments = &raw mut ctx.view
        fb_info.width = ctx.extent_width
        fb_info.height = ctx.extent_height
        fb_info.layers = 1u32
        result = unsafe(ctx.fns.create_framebuffer(ctx.device, &raw mut fb_info, null,
                                                   &raw mut ctx.framebuffer))
        if(result != VkResult.Success || ctx.framebuffer == null) {
            var msg = swapchain_vk_message("vkCreateFramebuffer failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.FramebufferFailed, msg.to_view(), &started)
            return out
        }

        var begin_info = zeroed<VkCommandBufferBeginInfo>()
        begin_info.s_type = VkStructureType.CommandBufferBeginInfo
        begin_info.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
        result = unsafe(ctx.fns.begin_command_buffer(ctx.cmd, &raw mut begin_info))
        if(result != VkResult.Success) {
            var msg = swapchain_vk_message("vkBeginCommandBuffer failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.CommandFailed, msg.to_view(), &started)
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
        pass_begin.render_pass = ctx.render_pass
        pass_begin.framebuffer = ctx.framebuffer
        pass_begin.render_area.offset.x = 0i32
        pass_begin.render_area.offset.y = 0i32
        pass_begin.render_area.extent.width = ctx.extent_width
        pass_begin.render_area.extent.height = ctx.extent_height
        pass_begin.clear_value_count = 1u32
        pass_begin.p_clear_values = &raw mut clear_value
        unsafe {
            ctx.fns.cmd_begin_render_pass(ctx.cmd, &raw mut pass_begin, VK_SUBPASS_CONTENTS_INLINE)
            ctx.fns.cmd_end_render_pass(ctx.cmd)
        }

        if(readback_available) {
            // Per-row copy keeps the destination tightly packed even when the
            // driver's buffer row pitch would differ from the image extent.
            var row : u32 = 0u32
            while(row < ctx.extent_height) {
                var region = zeroed<VkBufferImageCopy>()
                region.buffer_offset = (row as u64) * (ctx.extent_width as u64) * 4u64
                region.image_subresource.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
                region.image_subresource.mip_level = 0u32
                region.image_subresource.base_array_layer = 0u32
                region.image_subresource.layer_count = 1u32
                region.image_offset.y = row as i32
                region.image_extent.width = ctx.extent_width
                region.image_extent.height = 1u32
                region.image_extent.depth = 1u32
                unsafe {
                    ctx.fns.cmd_copy_image_to_buffer(ctx.cmd, acquired_image,
                                                     VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                                     ctx.readback_buffer, 1u32, &raw mut region)
                }
                row = row + 1u32
            }
            swapchain_image_barrier(&ctx.fns, ctx.cmd, acquired_image,
                                    VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                    VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                                    VK_PIPELINE_STAGE_TRANSFER_BIT,
                                    VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                                    0u32, 0u32)
        }

        result = unsafe(ctx.fns.end_command_buffer(ctx.cmd))
        if(result != VkResult.Success) {
            var msg = swapchain_vk_message("vkEndCommandBuffer failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.CommandFailed, msg.to_view(), &started)
            return out
        }

        var submit_mark = std::chrono::Instant.now()
        result = unsafe(ctx.fns.reset_fences(ctx.device, 1u32, &raw mut ctx.fence))
        if(result != VkResult.Success) {
            var msg = swapchain_vk_message("vkResetFences failed", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.FenceFailed, msg.to_view(), &started)
            return out
        }
        var wait_stage : VkPipelineStageFlags = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT
        var submit = zeroed<VkSubmitInfo>()
        submit.s_type = VkStructureType.SubmitInfo
        submit.wait_semaphore_count = 1u32
        submit.p_wait_semaphores = &raw mut ctx.image_available as *void
        submit.p_wait_dst_stage_mask = &raw mut wait_stage
        submit.command_buffer_count = 1u32
        submit.p_command_buffers = &raw mut ctx.cmd
        submit.signal_semaphore_count = 1u32
        submit.p_signal_semaphores = &raw mut ctx.render_finished as *void
        result = unsafe(ctx.fns.queue_submit(ctx.graphics_queue, 1u32, &raw mut submit, ctx.fence))
        if(result != VkResult.Success) {
            if(vulkan_result_is_device_lost(result)) {
                var msg = swapchain_vk_message("vkQueueSubmit reported VK_ERROR_DEVICE_LOST", result as i32)
                window_fail(&mut out, GpuSwapchainStatus.DeviceLost, msg.to_view(), &started)
            } else if(vulkan_result_is_out_of_memory(result)) {
                var msg = swapchain_vk_message("vkQueueSubmit reported out-of-memory", result as i32)
                window_fail(&mut out, GpuSwapchainStatus.OutOfMemory, msg.to_view(), &started)
            } else {
                var msg = swapchain_vk_message("vkQueueSubmit failed", result as i32)
                window_fail(&mut out, GpuSwapchainStatus.SubmitFailed, msg.to_view(), &started)
            }
            return out
        }
        result = unsafe(ctx.fns.wait_for_fences(ctx.device, 1u32, &raw mut ctx.fence,
                                                VK_TRUE, VK_FENCE_TIMEOUT_NS))
        if(result != VkResult.Success) {
            // A timed-out submission may still touch the resources: idle first.
            unsafe { var _ = ctx.fns.device_wait_idle(ctx.device) }
            if(vulkan_result_is_device_lost(result)) {
                var msg = swapchain_vk_message("vkWaitForFences reported VK_ERROR_DEVICE_LOST", result as i32)
                window_fail(&mut out, GpuSwapchainStatus.DeviceLost, msg.to_view(), &started)
            } else if(vulkan_result_is_out_of_memory(result)) {
                var msg = swapchain_vk_message("vkWaitForFences reported out-of-memory", result as i32)
                window_fail(&mut out, GpuSwapchainStatus.OutOfMemory, msg.to_view(), &started)
            } else {
                var msg = swapchain_vk_message("vkWaitForFences failed or timed out (5s)", result as i32)
                window_fail(&mut out, GpuSwapchainStatus.FenceFailed, msg.to_view(), &started)
            }
            return out
        }
        out.submit_micros = out.submit_micros + window_elapsed_micros(&submit_mark)

        if(readback_available) {
            var readback_mark = std::chrono::Instant.now()
            var mapped : *mut void = null
            result = unsafe(ctx.fns.map_memory(ctx.device, ctx.readback_memory, 0u64,
                                               out.readback_bytes as u64, 0u32, &raw mut mapped))
            if(result != VkResult.Success || mapped == null) {
                var msg = swapchain_vk_message("vkMapMemory(readback) failed", result as i32)
                window_fail(&mut out, GpuSwapchainStatus.ReadbackFailed, msg.to_view(), &started)
                return out
            }
            ctx.mapped = mapped
            if(!ctx.readback_coherent) {
                var range = zeroed<VkMappedMemoryRange>()
                range.s_type = VkStructureType.MappedMemoryRange
                range.memory = ctx.readback_memory
                range.offset = 0u64
                range.size = out.readback_bytes as u64
                result = unsafe(ctx.fns.invalidate_mapped_memory_ranges(ctx.device, 1u32, &raw mut range))
                if(result != VkResult.Success) {
                    var msg = swapchain_vk_message("vkInvalidateMappedMemoryRanges failed", result as i32)
                    window_fail(&mut out, GpuSwapchainStatus.ReadbackFailed, msg.to_view(), &started)
                    return out
                }
            }
            out.pixels.resize(out.readback_bytes as usize)
            var dst = out.pixels.data() as *mut u8
            var src = mapped as *u8
            if(ctx.image_format == VK_FORMAT_B8G8R8A8_UNORM || ctx.image_format == VK_FORMAT_B8G8R8A8_SRGB) {
                var count = ctx.extent_width * ctx.extent_height
                var pixel : u32 = 0u32
                while(pixel < count) {
                    var k3 = pixel * 4u32
                    unsafe {
                        dst[k3] = src[k3 + 2u32]
                        dst[k3 + 1u32] = src[k3 + 1u32]
                        dst[k3 + 2u32] = src[k3]
                        dst[k3 + 3u32] = src[k3 + 3u32]
                    }
                    pixel = pixel + 1u32
                }
            } else {
                unsafe { var _ = memcpy(dst as *mut void, src as *void, out.readback_bytes as usize) }
            }
            unsafe { ctx.fns.unmap_memory(ctx.device, ctx.readback_memory) }
            ctx.mapped = null
            out.readback_micros = out.readback_micros + window_elapsed_micros(&readback_mark)
        }

        var present_mark = std::chrono::Instant.now()
        var present_result : i32 = 0i32
        var present_info = zeroed<VkPresentInfoKHR>()
        present_info.s_type = VkStructureType.PresentInfoKhr
        present_info.wait_semaphore_count = 1u32
        present_info.p_wait_semaphores = &raw mut ctx.render_finished
        present_info.swapchain_count = 1u32
        present_info.p_swapchains = &raw mut ctx.swapchain
        present_info.p_image_indices = &raw mut acquired_index
        present_info.p_results = &raw mut present_result
        result = unsafe(ctx.fns.queue_present(ctx.present_queue, &raw mut present_info))
        if(inject.present_lost) { result = VkResult.ErrorDeviceLost }
        else if(inject.present_oom) { result = VkResult.ErrorOutOfDeviceMemory }
        out.last_present_result = present_result
        if(result != VkResult.Success && present_result == 0i32) {
            out.last_present_result = result as i32
        }
        if(result == VkResult.ErrorOutOfDate || present_result == (VkResult.ErrorOutOfDate as i32)) {
            out.out_of_date_count = out.out_of_date_count + 1u32
            if(recreations >= WINDOW_MAX_RECREATIONS) {
                var msg = swapchain_vk_message("vkQueuePresentKHR reported persistent OUT_OF_DATE",
                                               result as i32)
                window_fail(&mut out, GpuSwapchainStatus.PresentFailed, msg.to_view(), &started)
                return out
            }
            var rec = window_recreate_swapchain(&mut ctx, &caps, "present OUT_OF_DATE")
            if(!rec.ok) {
                window_fail(&mut out, rec.status, rec.message.to_view(), &started)
                return out
            }
            recreations = recreations + 1u32
            out.recreated_count = recreations
            out.image_count = ctx.image_total
            out.width = ctx.extent_width
            out.height = ctx.extent_height
            out.format = c_swapchain_format(ctx.image_format)
            if(readback_available) {
                out.readback_bytes = ctx.extent_width * ctx.extent_height * 4u32
            }
            continue
        }
        if(result == VkResult.ErrorDeviceLost || present_result == (VkResult.ErrorDeviceLost as i32)) {
            var msg = swapchain_vk_message("vkQueuePresentKHR reported VK_ERROR_DEVICE_LOST", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.DeviceLost, msg.to_view(), &started)
            return out
        }
        if(vulkan_result_is_out_of_memory(result) || vulkan_result_is_out_of_memory(present_result as VkResult)) {
            var msg = swapchain_vk_message("vkQueuePresentKHR reported out-of-memory", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.OutOfMemory, msg.to_view(), &started)
            return out
        }
        if(result == VkResult.ErrorSurfaceLost || present_result == (VkResult.ErrorSurfaceLost as i32)) {
            var msg = swapchain_vk_message("vkQueuePresentKHR reported a lost surface", result as i32)
            window_fail(&mut out, GpuSwapchainStatus.PresentFailed, msg.to_view(), &started)
            return out
        }
        var suboptimal_i32 = VkResult.Suboptimal as i32
        if((result != VkResult.Success && result != VkResult.Suboptimal) ||
           (present_result != 0i32 && present_result != suboptimal_i32)) {
            var code = result as i32
            if(result == VkResult.Success) { code = present_result }
            var msg = swapchain_vk_message("vkQueuePresentKHR failed", code)
            window_fail(&mut out, GpuSwapchainStatus.PresentFailed, msg.to_view(), &started)
            return out
        }
        if(result == VkResult.Suboptimal || present_result == suboptimal_i32) {
            out.suboptimal_count = out.suboptimal_count + 1u32
        }
        out.present_micros = out.present_micros + window_elapsed_micros(&present_mark)
        out.presented_count = out.presented_count + 1u32
        out.frames_presented = out.frames_presented + 1u32
        if(ctx.fns.queue_wait_idle != null) {
            unsafe { var _ = ctx.fns.queue_wait_idle(ctx.present_queue) }
        }
        window_destroy_frame(&mut ctx)
        frame = frame + 1u32
    }

    out.status = GpuSwapchainStatus.Ok
    out.surface_created = true
    out.width = ctx.extent_width
    out.height = ctx.extent_height
    out.format = c_swapchain_format(ctx.image_format)
    out.color_space = ctx.color_space
    out.present_mode = c_swapchain_present_mode(ctx.present_mode)
    out.composite_alpha = ctx.composite_alpha
    out.image_count = ctx.image_total
    out.readback_available = readback_available
    if(readback_available) {
        out.readback_bytes = ctx.extent_width * ctx.extent_height * 4u32
    }
    out.total_micros = window_elapsed_micros(&started)
    out.message = note
    return out
}

// Public entry point. A failed frame never exposes a partially filled readback
// buffer; the C wrapper cleared it on every non-Ok path and that behavior is
// preserved here.
public func window_present(desc : &GpuWindowDesc) : GpuWindowFrame {
    var inject = WindowInjectState {
        acquire_lost : desc.inject_device_lost ||
                       desc.inject_device_lost_acquire_count > 0u8,
        acquire_oom : desc.inject_out_of_memory_acquire_count > 0u8,
        present_lost : desc.inject_device_lost_present_count > 0u8,
        present_oom : desc.inject_out_of_memory_present_count > 0u8
    }
    var frame = window_present_impl(desc, inject)
    frame.gpu_attempts = 1u32
    frame.gpu_last_status = frame.status
    if(!frame.ok()) { frame.pixels.clear() }
    return frame
}

func window_cpu_fallback(desc : &GpuWindowDesc, attempts : u32,
                         last_status : GpuSwapchainStatus) : GpuWindowFrame {
    var frame = GpuWindowFrame.empty()
    frame.status = GpuSwapchainStatus.Ok
    frame.width = desc.width
    frame.height = desc.height
    frame.format = GpuSwapchainFormat.Rgba8Unorm
    frame.frames_requested = desc.frames
    frame.readback_available = desc.readback
    frame.software = true
    frame.device_name = string("CPU fallback")
    frame.cpu_fallback = true
    frame.gpu_attempts = attempts
    frame.gpu_last_status = last_status
    frame.message = string("GPU device lost/out-of-memory: CPU fallback clear buffer produced without an OS present")
    if(desc.readback && desc.width > 0u32 && desc.height > 0u32) {
        var n64 = (desc.width as u64) * (desc.height as u64) * 4u64
        if(n64 <= 0xFFFFFFFFu64) {
            var n = n64 as u32
            frame.readback_bytes = n
            frame.pixels.resize(n as usize)
            var d = frame.pixels.mutable_data()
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
    }
    return frame
}

// Bounded device-recreation retry for window WSI, then CPU fallback frame.
// Each attempt builds a fresh instance/device/swapchain (window_present_impl);
// injected count hooks model transient driver results so tests can force
// acquire/present device-lost/OOM and prove retry and fallback cleanup.
public func window_present_recovering(desc : &GpuWindowDesc) : GpuWindowFrame {
    var lost_acq = desc.inject_device_lost_acquire_count
    var lost_pres = desc.inject_device_lost_present_count
    var oom_acq = desc.inject_out_of_memory_acquire_count
    var oom_pres = desc.inject_out_of_memory_present_count
    var attempts : u32 = 0u32
    var last_status = GpuSwapchainStatus.Ok
    while(attempts < GPU_FALLBACK_MAX_ATTEMPTS) {
        attempts = attempts + 1u32
        var inj = WindowInjectState {
            acquire_lost : desc.inject_device_lost || lost_acq > 0u8,
            acquire_oom : oom_acq > 0u8,
            present_lost : lost_pres > 0u8,
            present_oom : oom_pres > 0u8
        }
        var frame = window_present_impl(desc, inj)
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
            frame.pixels.clear()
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
    return window_cpu_fallback(desc, attempts, last_status)
}

} // namespace ui_gpu

// P3.11a/P9.2 Vulkan offscreen clear + render + readback primitive.
//
// This is a real device path, not the UI renderer: it creates a logical device
// and graphics queue, an RGBA8/BGRA8 image, a CLEAR-only render pass, submits
// and waits, then copies the image into a host-visible buffer and returns the
// pixels. There are no shaders, pipelines, swapchain or present path (P3.11b).
//
// The implementation is Chemical-only: the shared dynamic loader and Vulkan ABI
// subset live in src/vulkan_dyn.ch, and every entry point is an `unsafe`
// function pointer resolved with dlopen/dlsym. There is no C shim and no Vulkan
// development header dependency.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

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

const OFFSCREEN_MAX_DIMENSION : u32 = 16384u32

// ── small helpers ───────────────────────────────────────────────────────────

func offscreen_elapsed_micros(started : &std::chrono::Instant) : u64 {
    return started.elapsed().as_micros() as u64
}

func offscreen_fail(out : &mut GpuOffscreenImage, status : GpuOffscreenStatus,
                    message : string_view, started : &std::chrono::Instant) {
    out.status = status
    out.message = string(message)
    out.total_micros = offscreen_elapsed_micros(started)
}

func offscreen_vk_message(base : string_view, vk : i32) : string {
    var msg = string(base)
    msg.append_view(" (vk=")
    msg.append_integer(vk as bigint)
    msg.append(')')
    return msg
}

func offscreen_format_enum(format : u32) : GpuOffscreenFormat {
    if(format == VK_FORMAT_R8G8B8A8_UNORM) { return GpuOffscreenFormat.Rgba8Unorm }
    if(format == VK_FORMAT_B8G8R8A8_UNORM) { return GpuOffscreenFormat.Bgra8Unorm }
    return GpuOffscreenFormat.Auto
}

func offscreen_color_channel(value : u8) : float {
    // Convert through u32: a direct u8 -> float cast sign-extends under the
    // LLVM backend, so Color.rgba(64,128,192,255) would reach Vulkan as
    // 0.25,-0.50,-0.25,-0.004.
    return ((value as u32) as float) / 255.0f
}

func offscreen_graphics_family(queues : *VkQueueFamilyProperties, queue_count : u32,
                               out_family : *mut u32, out_queues : *mut u32) : bool {
    var i : u32 = 0u32
    while(i < queue_count) {
        var q = unsafe(queues[i as usize])
        if((q.queue_flags & VK_QUEUE_GRAPHICS_BIT) != 0u32) {
            unsafe {
                *out_family = i
                *out_queues = q.queue_count
            }
            return true
        }
        i = i + 1u32
    }
    return false
}

func offscreen_apply_load_error(out : &mut GpuOffscreenImage, err : &VkLoadError,
                                requested : bool, started : &std::chrono::Instant) {
    switch(err) {
        UnsupportedPlatform() => { offscreen_fail(out, GpuOffscreenStatus.UnsupportedPlatform,
            "dlopen is unavailable on this platform", started) }
        LoaderUnavailable(detail) => {
            if(requested) {
                offscreen_fail(out, GpuOffscreenStatus.LoaderUnavailable,
                    "requested Vulkan loader path could not be loaded", started)
            } else {
                offscreen_fail(out, GpuOffscreenStatus.LoaderUnavailable, detail.to_view(), started)
            }
        }
        MissingSymbol(_) => { offscreen_fail(out, GpuOffscreenStatus.LoaderUnavailable,
            "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", started) }
    }
}

// ── device resources + cleanup ──────────────────────────────────────────────
//
// One guard owns every device-level handle plus the resolved entry points. Its
// destructor is the single cleanup path, so every early return below releases
// exactly what was created (reverse creation order), and the device is always
// destroyed before the instance guard and loader locals.
struct VkOffscreenContext {
    var device : *mut void
    var queue : *mut void
    var image : *mut void
    var image_memory : *mut void
    var view : *mut void
    var render_pass : *mut void
    var framebuffer : *mut void
    var pool : *mut void
    var cmd : *mut void
    var readback_buffer : *mut void
    var readback_memory : *mut void
    var fence : *mut void
    var mapped : *mut void

    var destroy_device : PFN_vkDestroyDevice
    var get_device_queue : PFN_vkGetDeviceQueue
    var device_wait_idle : PFN_vkDeviceWaitIdle
    var create_image : PFN_vkCreateImage
    var destroy_image : PFN_vkDestroyImage
    var get_image_memory_requirements : PFN_vkGetImageMemoryRequirements
    var allocate_memory : PFN_vkAllocateMemory
    var free_memory : PFN_vkFreeMemory
    var bind_image_memory : PFN_vkBindImageMemory
    var create_image_view : PFN_vkCreateImageView
    var destroy_image_view : PFN_vkDestroyImageView
    var create_render_pass : PFN_vkCreateRenderPass
    var destroy_render_pass : PFN_vkDestroyRenderPass
    var create_framebuffer : PFN_vkCreateFramebuffer
    var destroy_framebuffer : PFN_vkDestroyFramebuffer
    var create_command_pool : PFN_vkCreateCommandPool
    var destroy_command_pool : PFN_vkDestroyCommandPool
    var allocate_command_buffers : PFN_vkAllocateCommandBuffers
    var begin_command_buffer : PFN_vkBeginCommandBuffer
    var end_command_buffer : PFN_vkEndCommandBuffer
    var cmd_pipeline_barrier : PFN_vkCmdPipelineBarrier
    var cmd_begin_render_pass : PFN_vkCmdBeginRenderPass
    var cmd_end_render_pass : PFN_vkCmdEndRenderPass
    var cmd_copy_image_to_buffer : PFN_vkCmdCopyImageToBuffer
    var create_buffer : PFN_vkCreateBuffer
    var destroy_buffer : PFN_vkDestroyBuffer
    var get_buffer_memory_requirements : PFN_vkGetBufferMemoryRequirements
    var bind_buffer_memory : PFN_vkBindBufferMemory
    var create_fence : PFN_vkCreateFence
    var destroy_fence : PFN_vkDestroyFence
    var queue_submit : PFN_vkQueueSubmit
    var wait_for_fences : PFN_vkWaitForFences
    var map_memory : PFN_vkMapMemory
    var unmap_memory : PFN_vkUnmapMemory
    var invalidate_mapped_memory_ranges : PFN_vkInvalidateMappedMemoryRanges

    @delete
    func delete(&mut self) {
        if(self.device == null) { return }
        unsafe {
            if(self.mapped != null && self.unmap_memory != null) {
                self.unmap_memory(self.device, self.readback_memory)
                self.mapped = null
            }
            if(self.destroy_fence != null && self.fence != null) {
                self.destroy_fence(self.device, self.fence, null)
            }
            if(self.destroy_command_pool != null && self.pool != null) {
                self.destroy_command_pool(self.device, self.pool, null)
            }
            if(self.destroy_buffer != null && self.readback_buffer != null) {
                self.destroy_buffer(self.device, self.readback_buffer, null)
            }
            if(self.free_memory != null && self.readback_memory != null) {
                self.free_memory(self.device, self.readback_memory, null)
            }
            if(self.destroy_framebuffer != null && self.framebuffer != null) {
                self.destroy_framebuffer(self.device, self.framebuffer, null)
            }
            if(self.destroy_image_view != null && self.view != null) {
                self.destroy_image_view(self.device, self.view, null)
            }
            if(self.destroy_render_pass != null && self.render_pass != null) {
                self.destroy_render_pass(self.device, self.render_pass, null)
            }
            if(self.destroy_image != null && self.image != null) {
                self.destroy_image(self.device, self.image, null)
            }
            if(self.free_memory != null && self.image_memory != null) {
                self.free_memory(self.device, self.image_memory, null)
            }
            if(self.destroy_device != null) {
                self.destroy_device(self.device, null)
            }
        }
    }
}

func offscreen_load_device_functions(ctx : &mut VkOffscreenContext, loader : &VkLoader,
                                     instance : *mut void) : bool {
    ctx.destroy_device = device_proc_or_null(loader, ctx.device, "vkDestroyDevice\0" as *char) as PFN_vkDestroyDevice
    // Core teardown fallback: get the device destructor from the instance or
    // loader if vkGetDeviceProcAddr does not provide it, so cleanup still runs.
    if(ctx.destroy_device == null) {
        var from_instance = instance_proc_or_null(loader, instance, "vkDestroyDevice\0" as *char)
        if(from_instance != null) {
            ctx.destroy_device = from_instance as PFN_vkDestroyDevice
        } else {
            var from_loader = loader_symbol_or_null(loader, "vkDestroyDevice\0" as *char)
            if(from_loader != null) { ctx.destroy_device = from_loader as PFN_vkDestroyDevice }
        }
    }

    ctx.get_device_queue = device_proc_or_null(loader, ctx.device, "vkGetDeviceQueue\0" as *char) as PFN_vkGetDeviceQueue
    ctx.device_wait_idle = device_proc_or_null(loader, ctx.device, "vkDeviceWaitIdle\0" as *char) as PFN_vkDeviceWaitIdle
    ctx.create_image = device_proc_or_null(loader, ctx.device, "vkCreateImage\0" as *char) as PFN_vkCreateImage
    ctx.destroy_image = device_proc_or_null(loader, ctx.device, "vkDestroyImage\0" as *char) as PFN_vkDestroyImage
    ctx.get_image_memory_requirements = device_proc_or_null(loader, ctx.device, "vkGetImageMemoryRequirements\0" as *char) as PFN_vkGetImageMemoryRequirements
    ctx.allocate_memory = device_proc_or_null(loader, ctx.device, "vkAllocateMemory\0" as *char) as PFN_vkAllocateMemory
    ctx.free_memory = device_proc_or_null(loader, ctx.device, "vkFreeMemory\0" as *char) as PFN_vkFreeMemory
    ctx.bind_image_memory = device_proc_or_null(loader, ctx.device, "vkBindImageMemory\0" as *char) as PFN_vkBindImageMemory
    ctx.create_image_view = device_proc_or_null(loader, ctx.device, "vkCreateImageView\0" as *char) as PFN_vkCreateImageView
    ctx.destroy_image_view = device_proc_or_null(loader, ctx.device, "vkDestroyImageView\0" as *char) as PFN_vkDestroyImageView
    ctx.create_render_pass = device_proc_or_null(loader, ctx.device, "vkCreateRenderPass\0" as *char) as PFN_vkCreateRenderPass
    ctx.destroy_render_pass = device_proc_or_null(loader, ctx.device, "vkDestroyRenderPass\0" as *char) as PFN_vkDestroyRenderPass
    ctx.create_framebuffer = device_proc_or_null(loader, ctx.device, "vkCreateFramebuffer\0" as *char) as PFN_vkCreateFramebuffer
    ctx.destroy_framebuffer = device_proc_or_null(loader, ctx.device, "vkDestroyFramebuffer\0" as *char) as PFN_vkDestroyFramebuffer
    ctx.create_command_pool = device_proc_or_null(loader, ctx.device, "vkCreateCommandPool\0" as *char) as PFN_vkCreateCommandPool
    ctx.destroy_command_pool = device_proc_or_null(loader, ctx.device, "vkDestroyCommandPool\0" as *char) as PFN_vkDestroyCommandPool
    ctx.allocate_command_buffers = device_proc_or_null(loader, ctx.device, "vkAllocateCommandBuffers\0" as *char) as PFN_vkAllocateCommandBuffers
    ctx.begin_command_buffer = device_proc_or_null(loader, ctx.device, "vkBeginCommandBuffer\0" as *char) as PFN_vkBeginCommandBuffer
    ctx.end_command_buffer = device_proc_or_null(loader, ctx.device, "vkEndCommandBuffer\0" as *char) as PFN_vkEndCommandBuffer
    ctx.cmd_pipeline_barrier = device_proc_or_null(loader, ctx.device, "vkCmdPipelineBarrier\0" as *char) as PFN_vkCmdPipelineBarrier
    ctx.cmd_begin_render_pass = device_proc_or_null(loader, ctx.device, "vkCmdBeginRenderPass\0" as *char) as PFN_vkCmdBeginRenderPass
    ctx.cmd_end_render_pass = device_proc_or_null(loader, ctx.device, "vkCmdEndRenderPass\0" as *char) as PFN_vkCmdEndRenderPass
    ctx.cmd_copy_image_to_buffer = device_proc_or_null(loader, ctx.device, "vkCmdCopyImageToBuffer\0" as *char) as PFN_vkCmdCopyImageToBuffer
    ctx.create_buffer = device_proc_or_null(loader, ctx.device, "vkCreateBuffer\0" as *char) as PFN_vkCreateBuffer
    ctx.destroy_buffer = device_proc_or_null(loader, ctx.device, "vkDestroyBuffer\0" as *char) as PFN_vkDestroyBuffer
    ctx.get_buffer_memory_requirements = device_proc_or_null(loader, ctx.device, "vkGetBufferMemoryRequirements\0" as *char) as PFN_vkGetBufferMemoryRequirements
    ctx.bind_buffer_memory = device_proc_or_null(loader, ctx.device, "vkBindBufferMemory\0" as *char) as PFN_vkBindBufferMemory
    ctx.create_fence = device_proc_or_null(loader, ctx.device, "vkCreateFence\0" as *char) as PFN_vkCreateFence
    ctx.destroy_fence = device_proc_or_null(loader, ctx.device, "vkDestroyFence\0" as *char) as PFN_vkDestroyFence
    ctx.queue_submit = device_proc_or_null(loader, ctx.device, "vkQueueSubmit\0" as *char) as PFN_vkQueueSubmit
    ctx.wait_for_fences = device_proc_or_null(loader, ctx.device, "vkWaitForFences\0" as *char) as PFN_vkWaitForFences
    ctx.map_memory = device_proc_or_null(loader, ctx.device, "vkMapMemory\0" as *char) as PFN_vkMapMemory
    ctx.unmap_memory = device_proc_or_null(loader, ctx.device, "vkUnmapMemory\0" as *char) as PFN_vkUnmapMemory
    ctx.invalidate_mapped_memory_ranges = device_proc_or_null(loader, ctx.device, "vkInvalidateMappedMemoryRanges\0" as *char) as PFN_vkInvalidateMappedMemoryRanges

    return ctx.destroy_device != null && ctx.get_device_queue != null &&
           ctx.device_wait_idle != null && ctx.create_image != null &&
           ctx.destroy_image != null && ctx.get_image_memory_requirements != null &&
           ctx.allocate_memory != null && ctx.free_memory != null &&
           ctx.bind_image_memory != null && ctx.create_image_view != null &&
           ctx.destroy_image_view != null && ctx.create_render_pass != null &&
           ctx.destroy_render_pass != null && ctx.create_framebuffer != null &&
           ctx.destroy_framebuffer != null && ctx.create_command_pool != null &&
           ctx.destroy_command_pool != null && ctx.allocate_command_buffers != null &&
           ctx.begin_command_buffer != null && ctx.end_command_buffer != null &&
           ctx.cmd_pipeline_barrier != null && ctx.cmd_begin_render_pass != null &&
           ctx.cmd_end_render_pass != null && ctx.cmd_copy_image_to_buffer != null &&
           ctx.create_buffer != null && ctx.destroy_buffer != null &&
           ctx.get_buffer_memory_requirements != null && ctx.bind_buffer_memory != null &&
           ctx.create_fence != null && ctx.destroy_fence != null &&
           ctx.queue_submit != null && ctx.wait_for_fences != null &&
           ctx.map_memory != null && ctx.unmap_memory != null &&
           ctx.invalidate_mapped_memory_ranges != null
}

func offscreen_image_barrier(ctx : &VkOffscreenContext, cmd : *mut void, image : *mut void,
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
        ctx.cmd_pipeline_barrier(cmd, src_stage, dst_stage, 0u32,
                                 0u32, null, 0u32, null, 1u32, &raw mut barrier)
    }
}

// ── public descriptors ──────────────────────────────────────────────────────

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

// ── real offscreen render + readback ────────────────────────────────────────

// Create a real instance/device/queue/image/render pass/framebuffer, clear the
// image to `desc.clear`, copy it into a host-visible buffer, and return tightly
// packed RGBA8 bytes (BGRA8 image formats are byte-swapped on readback). On
// failure the typed status/message are set and `pixels` stays empty.
//
// This is not UI acceleration and does not set GpuProbe.renderer_implemented.
public func offscreen_clear(desc : &GpuOffscreenDesc) : GpuOffscreenImage {
    var started = std::chrono::Instant.now()
    var out = GpuOffscreenImage.empty()

    var required64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32) {
        offscreen_fail(&mut out, GpuOffscreenStatus.InvalidArgument,
                       "width and height must be non-zero", &started)
        return out
    }
    if(desc.width > OFFSCREEN_MAX_DIMENSION || desc.height > OFFSCREEN_MAX_DIMENSION) {
        offscreen_fail(&mut out, GpuOffscreenStatus.InvalidArgument,
                       "image exceeds the supported 16384x16384 bound", &started)
        return out
    }
    if(required64 > 0xFFFFFFFFu64) {
        offscreen_fail(&mut out, GpuOffscreenStatus.InvalidArgument,
                       "image byte count exceeds the 32-bit result bound", &started)
        return out
    }
    out.bytes = required64 as u32

    if(!vulkan_probe_layout_ok() || !vulkan_offscreen_layout_ok()) {
        offscreen_fail(&mut out, GpuOffscreenStatus.InternalError,
                       "Vulkan ABI layout mismatch", &started)
        return out
    }
    if(!vulkan_dyn_supported()) {
        offscreen_fail(&mut out, GpuOffscreenStatus.UnsupportedPlatform,
                       "dlopen is unavailable on this platform", &started)
        return out
    }

    var requested_loader = desc.loader_path.size() > 0u
    var opened = open_vulkan_loader(desc.loader_path.to_view())
    if(opened.is_err()) {
        var Err(load_err) = opened else return out
        offscreen_apply_load_error(&mut out, &load_err, requested_loader, &started)
        return out
    }
    var Ok(loader) = opened else return out
    if(loader.get_device_proc == null) {
        offscreen_fail(&mut out, GpuOffscreenStatus.LoaderUnavailable,
                       "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", &started)
        return out
    }

    // vkEnumerateInstanceVersion is optional (Vulkan 1.1); without it the
    // loader's 1.0.0 default is kept.
    var loader_api = vk_version(1u32, 0u32, 0u32)
    var version_raw = instance_proc_or_null(&loader, null, "vkEnumerateInstanceVersion\0" as *char)
    if(version_raw != null) {
        var enumerate_version = version_raw as PFN_vkEnumerateInstanceVersion
        var reported : u32 = 0u32
        if(unsafe(enumerate_version(&raw mut reported)) == VkResult.Success && reported != 0u32) {
            loader_api = reported
        }
    }
    var instance_api = vk_version(1u32, 1u32, 0u32)
    if(loader_api < instance_api) { instance_api = loader_api }
    var min_api = vk_version(1u32, 0u32, 0u32)
    if(instance_api < min_api) { instance_api = min_api }

    var create_raw = instance_proc_or_null(&loader, null, "vkCreateInstance\0" as *char)
    if(create_raw == null) {
        offscreen_fail(&mut out, GpuOffscreenStatus.LoaderUnavailable,
                       "Vulkan loader is missing vkCreateInstance", &started)
        return out
    }
    var create_instance = create_raw as PFN_vkCreateInstance

    var app_info = zeroed<VkApplicationInfo>()
    app_info.s_type = VkStructureType.ApplicationInfo
    app_info.p_application_name = "Chemical UI offscreen clear\0" as *char
    app_info.application_version = 1u32
    app_info.p_engine_name = "Chemical\0" as *char
    app_info.engine_version = 1u32
    app_info.api_version = instance_api

    var instance_create_info = zeroed<VkInstanceCreateInfo>()
    instance_create_info.s_type = VkStructureType.InstanceCreateInfo
    instance_create_info.p_application_info = &raw mut app_info

    var instance : *mut void = null
    var create_result = unsafe(create_instance(&raw mut instance_create_info, null, &raw mut instance))

    // Destroy the instance on every return path, even if creation reported a
    // failure but still handed back a handle.
    var destroy_raw : *mut void = null
    if(instance != null) {
        destroy_raw = instance_proc_or_null(&loader, instance, "vkDestroyInstance\0" as *char)
        if(destroy_raw == null) {
            destroy_raw = loader_symbol_or_null(&loader, "vkDestroyInstance\0" as *char)
        }
    }
    var destroy_instance = destroy_raw as PFN_vkDestroyInstance
    var instance_guard = VkInstanceGuard { instance : instance, destroy : destroy_instance }

    if(create_result != VkResult.Success || instance == null) {
        var msg = offscreen_vk_message("vkCreateInstance failed", create_result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.InstanceFailed, msg.to_view(), &started)
        return out
    }

    var enumerate_raw = instance_proc_or_null(&loader, instance_guard.instance, "vkEnumeratePhysicalDevices\0" as *char)
    var props_raw = instance_proc_or_null(&loader, instance_guard.instance, "vkGetPhysicalDeviceProperties\0" as *char)
    var queues_raw = instance_proc_or_null(&loader, instance_guard.instance, "vkGetPhysicalDeviceQueueFamilyProperties\0" as *char)
    var memory_raw = instance_proc_or_null(&loader, instance_guard.instance, "vkGetPhysicalDeviceMemoryProperties\0" as *char)
    var format_raw = instance_proc_or_null(&loader, instance_guard.instance, "vkGetPhysicalDeviceFormatProperties\0" as *char)
    var create_device_raw = instance_proc_or_null(&loader, instance_guard.instance, "vkCreateDevice\0" as *char)
    if(enumerate_raw == null || props_raw == null || queues_raw == null ||
       memory_raw == null || format_raw == null || create_device_raw == null ||
       destroy_instance == null) {
        offscreen_fail(&mut out, GpuOffscreenStatus.InstanceFailed,
                       "Vulkan instance is missing required entry points", &started)
        return out
    }
    var enumerate_devices = enumerate_raw as PFN_vkEnumeratePhysicalDevices
    var get_props = props_raw as PFN_vkGetPhysicalDeviceProperties
    var get_queues = queues_raw as PFN_vkGetPhysicalDeviceQueueFamilyProperties
    var get_memory = memory_raw as PFN_vkGetPhysicalDeviceMemoryProperties
    var get_format = format_raw as PFN_vkGetPhysicalDeviceFormatProperties
    var create_device = create_device_raw as PFN_vkCreateDevice

    var physical_count : u32 = 0u32
    var result = unsafe(enumerate_devices(instance_guard.instance, &raw mut physical_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = offscreen_vk_message("vkEnumeratePhysicalDevices(count) failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(physical_count == 0u32) {
        offscreen_fail(&mut out, GpuOffscreenStatus.NoDevice,
                       "Vulkan loader/instance present but no physical device was enumerated", &started)
        return out
    }
    if(physical_count > VK_PROBE_MAX_PHYSICAL_DEVICES) { physical_count = VK_PROBE_MAX_PHYSICAL_DEVICES }
    var physical = zeroed<[16]*mut void>()
    result = unsafe(enumerate_devices(instance_guard.instance, &raw mut physical_count, &raw mut physical[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = offscreen_vk_message("vkEnumeratePhysicalDevices(devices) failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    out.queue_family_count = 0u32

    // Typed selection: auto prefers hardware, explicit software/index is honoured.
    var chosen : *mut void = null
    var chosen_props = zeroed<VkPhysicalDeviceProperties>()
    var chosen_memory = zeroed<VkPhysicalDeviceMemoryProperties>()
    var chosen_queue_count : u32 = 0u32
    var chosen_index : u32 = 0u32
    var chosen_software : u32 = 0u32
    var graphics_family : u32 = 0u32
    var graphics_queues : u32 = 0u32
    var best_score : i32 = -1i32
    var i : u32 = 0u32
    while(i < physical_count) {
        var props = zeroed<VkPhysicalDeviceProperties>()
        var queues = zeroed<[32]VkQueueFamilyProperties>()
        var queue_count : u32 = VK_PROBE_MAX_QUEUE_FAMILIES
        var family : u32 = 0u32
        var family_queues : u32 = 0u32
        unsafe { get_props(physical[i as usize], &raw mut props) }
        var software = (props.device_type == VkPhysicalDeviceType.Cpu) ||
                       name_is_software(&raw mut props.device_name[0])
        var eligible = true
        if(desc.selection == GpuOffscreenSelection.Index) {
            if(i != desc.device_index) { eligible = false }
        } else if(desc.selection == GpuOffscreenSelection.Hardware) {
            if(software) { eligible = false }
        } else if(desc.selection == GpuOffscreenSelection.Software) {
            if(!software) { eligible = false }
        } else if(software && !desc.allow_software) {
            eligible = false
        }
        if(eligible) {
            unsafe { get_queues(physical[i as usize], &raw mut queue_count, null) }
            if(queue_count > VK_PROBE_MAX_QUEUE_FAMILIES) { queue_count = VK_PROBE_MAX_QUEUE_FAMILIES }
            if(queue_count == 0u32) {
                eligible = false
            } else {
                unsafe { get_queues(physical[i as usize], &raw mut queue_count, &raw mut queues[0]) }
                if(!offscreen_graphics_family(&raw mut queues[0], queue_count,
                                              &raw mut family, &raw mut family_queues)) {
                    eligible = false
                }
            }
        }
        if(eligible) {
            var score : i32
            if(software) { score = 0i32 } else { score = 1i32 }
            if(props.device_type == VkPhysicalDeviceType.IntegratedGpu) {
                if(software) { score = 0i32 } else { score = 3i32 }
            }
            if(props.device_type == VkPhysicalDeviceType.DiscreteGpu) {
                if(software) { score = 0i32 } else { score = 4i32 }
            }
            if(props.device_type == VkPhysicalDeviceType.VirtualGpu) {
                if(software) { score = 0i32 } else { score = 2i32 }
            }
            if(desc.selection == GpuOffscreenSelection.Index) { score = 1000i32 }
            if(score > best_score) {
                best_score = score
                chosen = physical[i as usize]
                chosen_props = props
                chosen_index = i
                chosen_software = 0u32
                if(software) { chosen_software = 1u32 }
                chosen_queue_count = queue_count
                graphics_family = family
                graphics_queues = family_queues
            }
        }
        i = i + 1u32
    }
    if(chosen == null) {
        var why = string("no Vulkan physical device exposes a graphics queue")
        if(desc.selection == GpuOffscreenSelection.Hardware) {
            why = string("no hardware Vulkan device with a graphics queue is available")
        } else if(desc.selection == GpuOffscreenSelection.Software) {
            why = string("no software Vulkan device with a graphics queue is available")
        } else if(desc.selection == GpuOffscreenSelection.Auto) {
            why = string("no Vulkan physical device with a graphics queue is available (software may be disallowed)")
        }
        offscreen_fail(&mut out, GpuOffscreenStatus.NoDevice, why.to_view(), &started)
        return out
    }
    unsafe { get_memory(chosen, &raw mut chosen_memory) }
    out.device_index = chosen_index
    out.device_name = c_string(&raw mut chosen_props.device_name[0])
    out.software = chosen_software != 0u32
    out.graphics_queue_family = graphics_family
    out.graphics_queues = graphics_queues
    out.queue_family_count = chosen_queue_count

    var requested_format : u32 = VK_FORMAT_R8G8B8A8_UNORM
    if(desc.format == GpuOffscreenFormat.Bgra8Unorm) {
        requested_format = VK_FORMAT_B8G8R8A8_UNORM
    } else {
        requested_format = VK_FORMAT_R8G8B8A8_UNORM
    }
    var format_props = zeroed<VkFormatProperties>()
    unsafe { get_format(chosen, requested_format, &raw mut format_props) }
    if(!vulkan_format_supported(&format_props) && desc.format == GpuOffscreenFormat.Auto) {
        requested_format = VK_FORMAT_B8G8R8A8_UNORM
        format_props = zeroed<VkFormatProperties>()
        unsafe { get_format(chosen, requested_format, &raw mut format_props) }
    }
    if(!vulkan_format_supported(&format_props)) {
        offscreen_fail(&mut out, GpuOffscreenStatus.UnsupportedPlatform,
            "physical device does not support the requested RGBA8/BGRA8 color-attachment + transfer-src format",
            &started)
        return out
    }
    var image_format = requested_format

    var queue_priority : float = 1.0f
    var queue_info = zeroed<VkDeviceQueueCreateInfo>()
    queue_info.s_type = VkStructureType.DeviceQueueCreateInfo
    queue_info.queue_family_index = graphics_family
    queue_info.queue_count = 1u32
    queue_info.p_queue_priorities = &raw mut queue_priority

    var device_info = zeroed<VkDeviceCreateInfo>()
    device_info.s_type = VkStructureType.DeviceCreateInfo
    device_info.queue_create_info_count = 1u32
    device_info.p_queue_create_infos = &raw mut queue_info

    var device : *mut void = null
    var device_result = unsafe(create_device(chosen, &raw mut device_info, null, &raw mut device))
    if(device_result != VkResult.Success || device == null) {
        var msg = offscreen_vk_message("vkCreateDevice failed", device_result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.DeviceFailed, msg.to_view(), &started)
        return out
    }

    var ctx = zeroed:unsafe<VkOffscreenContext>()
    ctx.device = device
    if(!offscreen_load_device_functions(&mut ctx, &loader, instance_guard.instance)) {
        offscreen_fail(&mut out, GpuOffscreenStatus.InternalError,
                       "logical device is missing required device-level entry points", &started)
        return out
    }

    var queue : *mut void = null
    unsafe { ctx.get_device_queue(device, graphics_family, 0u32, &raw mut queue) }
    if(queue == null) {
        offscreen_fail(&mut out, GpuOffscreenStatus.QueueFailed,
                       "vkGetDeviceQueue returned no graphics queue", &started)
        return out
    }
    ctx.queue = queue

    var image_info = zeroed<VkImageCreateInfo>()
    image_info.s_type = VkStructureType.ImageCreateInfo
    image_info.image_type = VK_IMAGE_TYPE_2D
    image_info.format = image_format
    image_info.extent.width = desc.width
    image_info.extent.height = desc.height
    image_info.extent.depth = 1u32
    image_info.mip_levels = 1u32
    image_info.array_layers = 1u32
    image_info.samples = VK_SAMPLE_COUNT_1_BIT
    image_info.tiling = VK_IMAGE_TILING_OPTIMAL
    image_info.usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT
    image_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
    image_info.initial_layout = VK_IMAGE_LAYOUT_UNDEFINED

    var image : *mut void = null
    result = unsafe(ctx.create_image(device, &raw mut image_info, null, &raw mut image))
    if(result != VkResult.Success || image == null) {
        var msg = offscreen_vk_message("vkCreateImage failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.ImageFailed, msg.to_view(), &started)
        return out
    }
    ctx.image = image

    var image_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.get_image_memory_requirements(device, image, &raw mut image_req) }
    var image_type = vulkan_memory_type(&chosen_memory, image_req.memory_type_bits,
                                        VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
    if(image_type < 0i32) {
        offscreen_fail(&mut out, GpuOffscreenStatus.MemoryFailed,
                       "no DEVICE_LOCAL memory type satisfies the image requirements", &started)
        return out
    }
    out.memory_type_index = image_type as u32

    var alloc_info = zeroed<VkMemoryAllocateInfo>()
    alloc_info.s_type = VkStructureType.MemoryAllocateInfo
    alloc_info.allocation_size = image_req.size
    alloc_info.memory_type_index = image_type as u32
    var image_memory : *mut void = null
    result = unsafe(ctx.allocate_memory(device, &raw mut alloc_info, null, &raw mut image_memory))
    if(result != VkResult.Success || image_memory == null) {
        var msg = offscreen_vk_message("vkAllocateMemory(image) failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    ctx.image_memory = image_memory
    result = unsafe(ctx.bind_image_memory(device, image, image_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = offscreen_vk_message("vkBindImageMemory failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }

    var view_info = zeroed<VkImageViewCreateInfo>()
    view_info.s_type = VkStructureType.ImageViewCreateInfo
    view_info.image = image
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
    result = unsafe(ctx.create_image_view(device, &raw mut view_info, null, &raw mut view))
    if(result != VkResult.Success || view == null) {
        var msg = offscreen_vk_message("vkCreateImageView failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.ImageFailed, msg.to_view(), &started)
        return out
    }
    ctx.view = view

    var attachment = zeroed<VkAttachmentDescription>()
    attachment.format = image_format
    attachment.samples = VK_SAMPLE_COUNT_1_BIT
    attachment.load_op = VK_ATTACHMENT_LOAD_OP_CLEAR
    attachment.store_op = VK_ATTACHMENT_STORE_OP_STORE
    attachment.stencil_load_op = VK_ATTACHMENT_LOAD_OP_DONT_CARE
    attachment.stencil_store_op = VK_ATTACHMENT_STORE_OP_DONT_CARE
    attachment.initial_layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
    attachment.final_layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL

    var color_ref = zeroed<VkAttachmentReference>()
    color_ref.attachment = 0u32
    color_ref.layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL

    var subpass = zeroed<VkSubpassDescription>()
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
    result = unsafe(ctx.create_render_pass(device, &raw mut pass_info, null, &raw mut render_pass))
    if(result != VkResult.Success || render_pass == null) {
        var msg = offscreen_vk_message("vkCreateRenderPass failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.RenderPassFailed, msg.to_view(), &started)
        return out
    }
    ctx.render_pass = render_pass

    var fb_info = zeroed<VkFramebufferCreateInfo>()
    fb_info.s_type = VkStructureType.FramebufferCreateInfo
    fb_info.render_pass = render_pass
    fb_info.attachment_count = 1u32
    fb_info.p_attachments = &raw mut view
    fb_info.width = desc.width
    fb_info.height = desc.height
    fb_info.layers = 1u32

    var framebuffer : *mut void = null
    result = unsafe(ctx.create_framebuffer(device, &raw mut fb_info, null, &raw mut framebuffer))
    if(result != VkResult.Success || framebuffer == null) {
        var msg = offscreen_vk_message("vkCreateFramebuffer failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.FramebufferFailed, msg.to_view(), &started)
        return out
    }
    ctx.framebuffer = framebuffer

    var pool_info = zeroed<VkCommandPoolCreateInfo>()
    pool_info.s_type = VkStructureType.CommandPoolCreateInfo
    pool_info.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT
    pool_info.queue_family_index = graphics_family

    var pool : *mut void = null
    result = unsafe(ctx.create_command_pool(device, &raw mut pool_info, null, &raw mut pool))
    if(result != VkResult.Success || pool == null) {
        var msg = offscreen_vk_message("vkCreateCommandPool failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.CommandFailed, msg.to_view(), &started)
        return out
    }
    ctx.pool = pool

    var cmd_alloc = zeroed<VkCommandBufferAllocateInfo>()
    cmd_alloc.s_type = VkStructureType.CommandBufferAllocateInfo
    cmd_alloc.command_pool = pool
    cmd_alloc.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY
    cmd_alloc.command_buffer_count = 1u32

    var cmd : *mut void = null
    result = unsafe(ctx.allocate_command_buffers(device, &raw mut cmd_alloc, &raw mut cmd))
    if(result != VkResult.Success || cmd == null) {
        var msg = offscreen_vk_message("vkAllocateCommandBuffers failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.CommandFailed, msg.to_view(), &started)
        return out
    }
    ctx.cmd = cmd

    var buffer_info = zeroed<VkBufferCreateInfo>()
    buffer_info.s_type = VkStructureType.BufferCreateInfo
    buffer_info.size = required64
    buffer_info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT
    buffer_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE

    var readback_buffer : *mut void = null
    result = unsafe(ctx.create_buffer(device, &raw mut buffer_info, null, &raw mut readback_buffer))
    if(result != VkResult.Success || readback_buffer == null) {
        var msg = offscreen_vk_message("vkCreateBuffer(readback) failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    ctx.readback_buffer = readback_buffer

    var buffer_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.get_buffer_memory_requirements(device, readback_buffer, &raw mut buffer_req) }
    var readback_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
                                           VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
    if(readback_type < 0i32) {
        readback_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
                                           VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
    }
    if(readback_type < 0i32) {
        offscreen_fail(&mut out, GpuOffscreenStatus.MemoryFailed,
                       "no HOST_VISIBLE memory type satisfies the readback buffer requirements", &started)
        return out
    }

    var readback_alloc = zeroed<VkMemoryAllocateInfo>()
    readback_alloc.s_type = VkStructureType.MemoryAllocateInfo
    readback_alloc.allocation_size = buffer_req.size
    readback_alloc.memory_type_index = readback_type as u32
    var readback_memory : *mut void = null
    result = unsafe(ctx.allocate_memory(device, &raw mut readback_alloc, null, &raw mut readback_memory))
    if(result != VkResult.Success || readback_memory == null) {
        var msg = offscreen_vk_message("vkAllocateMemory(readback) failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    ctx.readback_memory = readback_memory
    result = unsafe(ctx.bind_buffer_memory(device, readback_buffer, readback_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = offscreen_vk_message("vkBindBufferMemory failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }

    var begin_info = zeroed<VkCommandBufferBeginInfo>()
    begin_info.s_type = VkStructureType.CommandBufferBeginInfo
    begin_info.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
    result = unsafe(ctx.begin_command_buffer(cmd, &raw mut begin_info))
    if(result != VkResult.Success) {
        var msg = offscreen_vk_message("vkBeginCommandBuffer failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.CommandFailed, msg.to_view(), &started)
        return out
    }
    offscreen_image_barrier(&ctx, cmd, image,
                            VK_IMAGE_LAYOUT_UNDEFINED,
                            VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                            VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                            VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                            0u32,
                            VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT)

    var clear_value = zeroed<VkClearValue>()
    unsafe {
        clear_value.color.float32[0] = offscreen_color_channel(desc.clear.r)
        clear_value.color.float32[1] = offscreen_color_channel(desc.clear.g)
        clear_value.color.float32[2] = offscreen_color_channel(desc.clear.b)
        clear_value.color.float32[3] = offscreen_color_channel(desc.clear.a)
    }

    var pass_begin = zeroed<VkRenderPassBeginInfo>()
    pass_begin.s_type = VkStructureType.RenderPassBeginInfo
    pass_begin.render_pass = render_pass
    pass_begin.framebuffer = framebuffer
    pass_begin.render_area.offset.x = 0i32
    pass_begin.render_area.offset.y = 0i32
    pass_begin.render_area.extent.width = desc.width
    pass_begin.render_area.extent.height = desc.height
    pass_begin.clear_value_count = 1u32
    pass_begin.p_clear_values = &raw mut clear_value
    unsafe {
        ctx.cmd_begin_render_pass(cmd, &raw mut pass_begin, VK_SUBPASS_CONTENTS_INLINE)
        ctx.cmd_end_render_pass(cmd)
    }

    offscreen_image_barrier(&ctx, cmd, image,
                            VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                            VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                            VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                            VK_PIPELINE_STAGE_TRANSFER_BIT,
                            VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
                            VK_ACCESS_TRANSFER_READ_BIT)

    // Copy the whole image in one tightly packed region. The image is
    // VK_IMAGE_TYPE_2D (1); a 1D image type made RADV transfer only row 0.
    var region = zeroed<VkBufferImageCopy>()
    region.image_subresource.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
    region.image_subresource.mip_level = 0u32
    region.image_subresource.base_array_layer = 0u32
    region.image_subresource.layer_count = 1u32
    region.image_extent.width = desc.width
    region.image_extent.height = desc.height
    region.image_extent.depth = 1u32
    unsafe {
        ctx.cmd_copy_image_to_buffer(cmd, image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                     readback_buffer, 1u32, &raw mut region)
    }

    result = unsafe(ctx.end_command_buffer(cmd))
    if(result != VkResult.Success) {
        var msg = offscreen_vk_message("vkEndCommandBuffer failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    var fence_info = zeroed<VkFenceCreateInfo>()
    fence_info.s_type = VkStructureType.FenceCreateInfo
    var fence : *mut void = null
    result = unsafe(ctx.create_fence(device, &raw mut fence_info, null, &raw mut fence))
    if(result != VkResult.Success || fence == null) {
        var msg = offscreen_vk_message("vkCreateFence failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.FenceFailed, msg.to_view(), &started)
        return out
    }
    ctx.fence = fence

    out.init_micros = offscreen_elapsed_micros(&started)
    var render_started = std::chrono::Instant.now()

    var submit = zeroed<VkSubmitInfo>()
    submit.s_type = VkStructureType.SubmitInfo
    submit.command_buffer_count = 1u32
    submit.p_command_buffers = &raw mut cmd
    result = unsafe(ctx.queue_submit(queue, 1u32, &raw mut submit, fence))
    if(result != VkResult.Success) {
        var msg = offscreen_vk_message("vkQueueSubmit failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.SubmitFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.wait_for_fences(device, 1u32, &raw mut fence, VK_TRUE, VK_FENCE_TIMEOUT_NS))
    if(result != VkResult.Success) {
        // A timed-out submission may still touch the resources: idle before destroy.
        unsafe { var _ = ctx.device_wait_idle(device) }
        var msg = offscreen_vk_message("vkWaitForFences failed or timed out (5s)", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.FenceFailed, msg.to_view(), &started)
        return out
    }
    out.render_micros = offscreen_elapsed_micros(&render_started)

    var readback_started = std::chrono::Instant.now()
    var mapped : *mut void = null
    result = unsafe(ctx.map_memory(device, readback_memory, 0u64, buffer_req.size, 0u32, &raw mut mapped))
    if(result != VkResult.Success || mapped == null) {
        var msg = offscreen_vk_message("vkMapMemory(readback) failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.ReadbackFailed, msg.to_view(), &started)
        return out
    }
    ctx.mapped = mapped

    var range = zeroed<VkMappedMemoryRange>()
    range.s_type = VkStructureType.MappedMemoryRange
    range.memory = readback_memory
    range.size = buffer_req.size
    result = unsafe(ctx.invalidate_mapped_memory_ranges(device, 1u32, &raw mut range))
    if(result != VkResult.Success) {
        var msg = offscreen_vk_message("vkInvalidateMappedMemoryRanges failed", result as i32)
        offscreen_fail(&mut out, GpuOffscreenStatus.ReadbackFailed, msg.to_view(), &started)
        return out
    }

    out.pixels.resize(required64 as usize)
    var dst = out.pixels.data() as *mut u8
    var src = mapped as *u8
    if(image_format == VK_FORMAT_B8G8R8A8_UNORM) {
        var count = desc.width * desc.height
        var j : u32 = 0u32
        while(j < count) {
            var k = j * 4u32
            unsafe {
                dst[k] = src[k + 2u32]
                dst[k + 1u32] = src[k + 1u32]
                dst[k + 2u32] = src[k]
                dst[k + 3u32] = src[k + 3u32]
            }
            j = j + 1u32
        }
    } else {
        unsafe { var _ = memcpy(dst as *mut void, src as *void, required64 as usize) }
    }
    unsafe { ctx.unmap_memory(device, readback_memory) }
    ctx.mapped = null
    out.readback_micros = offscreen_elapsed_micros(&readback_started)

    out.status = GpuOffscreenStatus.Ok
    out.width = desc.width
    out.height = desc.height
    out.format = offscreen_format_enum(image_format)
    out.message = string()
    out.total_micros = offscreen_elapsed_micros(&started)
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

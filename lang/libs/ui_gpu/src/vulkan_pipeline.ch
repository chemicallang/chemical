// P3.11d/P9.5a real Vulkan graphics pipeline: committed SPIR-V shader modules,
// a pipeline layout with a 16-byte push-constant tint, a fullscreen-triangle
// graphics pipeline, a real draw, submit/fence and exact image->buffer readback.
//
// This is additive to the offscreen clear primitive: it does not use a CLEAR as
// its output (the clear color is only the attachment loadOp). Every returned
// pixel comes from the GPU after vkCmdDraw(3). It is still not the UI renderer
// and never sets GpuProbe.renderer_implemented.
//
// The implementation is Chemical-only. The shader words live in the generated
// src/spirv_embed.ch module (scripts/ui-gpu-shaders.sh); the loader, Vulkan ABI
// subset, instance/device creation and device entry-point table are shared with
// the offscreen/swapchain/window primitives in src/vulkan_dyn.ch. There is no C
// shim and no Vulkan development header dependency.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

public enum GpuPipelineStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument,
    ShaderModuleFailed, PipelineLayoutFailed, PipelineFailed, DrawFailed,
    ShaderInvalid, DeviceLost, OutOfMemory
}

public enum GpuPipelineSelection { Auto, Hardware, Software, Index }

public enum GpuPipelineFormat { Auto, Rgba8Unorm, Bgra8Unorm }

const PIPELINE_MAX_DIMENSION : u32 = 16384u32
const PIPELINE_FENCE_TIMEOUT_NS : u64 = 5000000000u64
const PIPELINE_PUSH_BYTES : u32 = 16u32

// ── small helpers ───────────────────────────────────────────────────────────

func pipeline_elapsed_micros(started : &std::chrono::Instant) : u64 {
    return started.elapsed().as_micros() as u64
}

func pipeline_fail(out : &mut GpuPipelineImage, status : GpuPipelineStatus,
                   message : string_view, started : &std::chrono::Instant) {
    out.status = status
    out.message = string(message)
    out.total_micros = pipeline_elapsed_micros(started)
}

func pipeline_vk_message(base : string_view, vk : i32) : string {
    var msg = string(base)
    msg.append_view(" (vk=")
    msg.append_integer(vk as bigint)
    msg.append(')')
    return msg
}

func pipeline_format_enum(format : u32) : GpuPipelineFormat {
    if(format == VK_FORMAT_R8G8B8A8_UNORM) { return GpuPipelineFormat.Rgba8Unorm }
    if(format == VK_FORMAT_B8G8R8A8_UNORM) { return GpuPipelineFormat.Bgra8Unorm }
    return GpuPipelineFormat.Auto
}

func pipeline_color_channel(value : u8) : float {
    // Convert through u32: a direct u8 -> float cast sign-extends under the
    // LLVM backend (see vulkan_offscreen.ch).
    return ((value as u32) as float) / 255.0f
}

func pipeline_selection_code(selection : GpuPipelineSelection) : i32 {
    switch(selection) {
        GpuPipelineSelection.Auto => return VK_SELECT_AUTO
        GpuPipelineSelection.Hardware => return VK_SELECT_HARDWARE
        GpuPipelineSelection.Software => return VK_SELECT_SOFTWARE
        GpuPipelineSelection.Index => return VK_SELECT_INDEX
        default => return VK_SELECT_AUTO
    }
}

func pipeline_apply_load_error(out : &mut GpuPipelineImage, err : &VkLoadError,
                               requested : bool, started : &std::chrono::Instant) {
    switch(err) {
        UnsupportedPlatform() => { pipeline_fail(out, GpuPipelineStatus.UnsupportedPlatform,
            "dlopen is unavailable on this platform", started) }
        LoaderUnavailable(detail) => {
            if(requested) {
                pipeline_fail(out, GpuPipelineStatus.LoaderUnavailable,
                    "requested Vulkan loader path could not be loaded", started)
            } else {
                pipeline_fail(out, GpuPipelineStatus.LoaderUnavailable, detail.to_view(), started)
            }
        }
        MissingSymbol(_) => { pipeline_fail(out, GpuPipelineStatus.LoaderUnavailable,
            "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", started) }
    }
}

// ── device resources + cleanup ──────────────────────────────────────────────
//
// One guard owns every pipeline/device handle plus the resolved entry points.
// Its destructor is the single cleanup path, so every early return releases
// exactly what was created (reverse creation order) and the device is always
// idle/destroyed before the instance guard and loader locals.
struct VkPipelineContext {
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
    var vert_module : *mut void
    var frag_module : *mut void
    var pipeline_layout : *mut void
    var pipeline : *mut void
    var fns : VkDeviceFunctions

    @delete
    func delete(&mut self) {
        if(self.device == null) { return }
        unsafe {
            if(self.mapped != null && self.fns.unmap_memory != null) {
                self.fns.unmap_memory(self.device, self.readback_memory)
                self.mapped = null
            }
            if(self.fns.device_wait_idle != null) {
                var _ = self.fns.device_wait_idle(self.device)
            }
            if(self.fns.destroy_pipeline != null && self.pipeline != null) {
                self.fns.destroy_pipeline(self.device, self.pipeline, null)
            }
            if(self.fns.destroy_pipeline_layout != null && self.pipeline_layout != null) {
                self.fns.destroy_pipeline_layout(self.device, self.pipeline_layout, null)
            }
            if(self.fns.destroy_shader_module != null && self.frag_module != null) {
                self.fns.destroy_shader_module(self.device, self.frag_module, null)
            }
            if(self.fns.destroy_shader_module != null && self.vert_module != null) {
                self.fns.destroy_shader_module(self.device, self.vert_module, null)
            }
            if(self.fns.destroy_fence != null && self.fence != null) {
                self.fns.destroy_fence(self.device, self.fence, null)
            }
            if(self.fns.destroy_command_pool != null && self.pool != null) {
                self.fns.destroy_command_pool(self.device, self.pool, null)
            }
            if(self.fns.destroy_buffer != null && self.readback_buffer != null) {
                self.fns.destroy_buffer(self.device, self.readback_buffer, null)
            }
            if(self.fns.free_memory != null && self.readback_memory != null) {
                self.fns.free_memory(self.device, self.readback_memory, null)
            }
            if(self.fns.destroy_framebuffer != null && self.framebuffer != null) {
                self.fns.destroy_framebuffer(self.device, self.framebuffer, null)
            }
            if(self.fns.destroy_image_view != null && self.view != null) {
                self.fns.destroy_image_view(self.device, self.view, null)
            }
            if(self.fns.destroy_render_pass != null && self.render_pass != null) {
                self.fns.destroy_render_pass(self.device, self.render_pass, null)
            }
            if(self.fns.destroy_image != null && self.image != null) {
                self.fns.destroy_image(self.device, self.image, null)
            }
            if(self.fns.free_memory != null && self.image_memory != null) {
                self.fns.free_memory(self.device, self.image_memory, null)
            }
            if(self.fns.destroy_device != null) {
                self.fns.destroy_device(self.device, null)
            }
        }
    }
}

func pipeline_load_functions(ctx : &mut VkPipelineContext, loader : &VkLoader,
                             instance : *mut void) : bool {
    // Resolve the shared device-entry-point table once, then keep the whole
    // table in the context that owns teardown.
    vk_load_device_functions(&mut ctx.fns, loader, ctx.device, instance)
    return ctx.fns.destroy_device != null && ctx.fns.get_device_queue != null &&
           ctx.fns.device_wait_idle != null && ctx.fns.create_image != null &&
           ctx.fns.destroy_image != null && ctx.fns.get_image_memory_requirements != null &&
           ctx.fns.allocate_memory != null && ctx.fns.free_memory != null &&
           ctx.fns.bind_image_memory != null && ctx.fns.create_image_view != null &&
           ctx.fns.destroy_image_view != null && ctx.fns.create_render_pass != null &&
           ctx.fns.destroy_render_pass != null && ctx.fns.create_framebuffer != null &&
           ctx.fns.destroy_framebuffer != null && ctx.fns.create_command_pool != null &&
           ctx.fns.destroy_command_pool != null && ctx.fns.allocate_command_buffers != null &&
           ctx.fns.begin_command_buffer != null && ctx.fns.end_command_buffer != null &&
           ctx.fns.cmd_pipeline_barrier != null && ctx.fns.cmd_begin_render_pass != null &&
           ctx.fns.cmd_end_render_pass != null && ctx.fns.cmd_copy_image_to_buffer != null &&
           ctx.fns.create_buffer != null && ctx.fns.destroy_buffer != null &&
           ctx.fns.get_buffer_memory_requirements != null && ctx.fns.bind_buffer_memory != null &&
           ctx.fns.create_fence != null && ctx.fns.destroy_fence != null &&
           ctx.fns.queue_submit != null && ctx.fns.wait_for_fences != null &&
           ctx.fns.map_memory != null && ctx.fns.unmap_memory != null &&
           ctx.fns.invalidate_mapped_memory_ranges != null &&
           ctx.fns.create_shader_module != null && ctx.fns.destroy_shader_module != null &&
           ctx.fns.create_pipeline_layout != null && ctx.fns.destroy_pipeline_layout != null &&
           ctx.fns.create_graphics_pipelines != null && ctx.fns.destroy_pipeline != null &&
           ctx.fns.cmd_bind_pipeline != null && ctx.fns.cmd_push_constants != null
}

func pipeline_image_barrier(ctx : &VkPipelineContext, cmd : *mut void, image : *mut void,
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
        ctx.fns.cmd_pipeline_barrier(cmd, src_stage, dst_stage, 0u32,
                                     0u32, null, 0u32, null, 1u32, &raw mut barrier)
    }
}

// ── public descriptors ──────────────────────────────────────────────────────

@direct_init
public struct GpuPipelineDesc {
    var width : u32
    var height : u32
    var clear : Color
    var tint : Color
    var selection : GpuPipelineSelection
    var device_index : u32
    var allow_software : bool
    var format : GpuPipelineFormat
    var inject_bad_shader : bool
    var loader_path : string

    @make
    public func make(width_ : u32, height_ : u32, clear_ : Color) : GpuPipelineDesc {
        return GpuPipelineDesc {
            width : width_, height : height_, clear : clear_,
            tint : Color.rgba(255u8, 255u8, 255u8, 255u8),
            selection : GpuPipelineSelection.Auto,
            device_index : 0xFFFFFFFFu32, allow_software : false,
            format : GpuPipelineFormat.Auto, inject_bad_shader : false,
            loader_path : string()
        }
    }
}

@direct_init
public struct GpuPipelineImage {
    var status : GpuPipelineStatus
    var width : u32
    var height : u32
    var format : GpuPipelineFormat
    var device_index : u32
    var device_name : string
    var software : bool
    var graphics_queue_family : u32
    var graphics_queues : u32
    var queue_family_count : u32
    var memory_type_index : u32
    var bytes : u32
    var vertex_shader_bytes : u32
    var fragment_shader_bytes : u32
    var vertex_shader_hash : u32
    var fragment_shader_hash : u32
    var draw_calls : u32
    var vertices_per_draw : u32
    var pipeline_layout_push_bytes : u32
    var init_micros : u64
    var draw_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var pixels : vector<u8>
    var message : string

    @make
    public func empty() : GpuPipelineImage {
        return GpuPipelineImage {
            status : GpuPipelineStatus.InternalError, width : 0u32, height : 0u32,
            format : GpuPipelineFormat.Auto, device_index : 0xFFFFFFFFu32,
            device_name : string(), software : false,
            graphics_queue_family : 0u32, graphics_queues : 0u32,
            queue_family_count : 0u32, memory_type_index : 0u32, bytes : 0u32,
            vertex_shader_bytes : 0u32, fragment_shader_bytes : 0u32,
            vertex_shader_hash : 0u32, fragment_shader_hash : 0u32,
            draw_calls : 0u32, vertices_per_draw : 0u32,
            pipeline_layout_push_bytes : 0u32,
            init_micros : 0u64, draw_micros : 0u64,
            readback_micros : 0u64, total_micros : 0u64,
            pixels : vector<u8>(), message : string()
        }
    }

    public func ok(&self) : bool { return self.status == GpuPipelineStatus.Ok }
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
    public func pixel_matches(&self, x : u32, y : u32, expected : Color) : bool {
        var px = self.rgba_at(x, y)
        return px.r == expected.r && px.g == expected.g &&
               px.b == expected.b && px.a == expected.a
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
    // Counts distinct RGBA8 values. Used by the test to prove the result is not
    // a single CLEAR color.
    public func distinct_color_count(&self) : u32 {
        if(!self.ok()) { return 0u32 }
        var data = self.pixels.data()
        var count = self.width * self.height
        var seen = vector<u32>()
        var i = 0u32
        while(i < count) {
            var idx = i * 4u32
            var value : u32 = (unsafe(data[idx]) as u32) |
                              ((unsafe(data[idx + 1u32]) as u32) << 8u32) |
                              ((unsafe(data[idx + 2u32]) as u32) << 16u32) |
                              ((unsafe(data[idx + 3u32]) as u32) << 24u32)
            var known = false
            var k : usize = 0u
            var n : usize = seen.size()
            while(k < n) {
                if(seen.at(k) == value) { known = true }
                k = k + 1u
            }
            if(!known && n < 64u) {
                seen.push(value)
            }
            i = i + 1u32
        }
        return seen.size() as u32
    }
    public func ui_error(&self) : Option<UiError> {
        if(self.ok()) { return Option.None<UiError>() }
        return Option.Some<UiError>(UiError.make(ErrorCode.Platform, self.message.to_view()))
    }
}

// ── real graphics-pipeline draw + readback ─────────────────────────────────

// Real graphics-pipeline draw + readback. The committed fullscreen vertex and
// fragment SPIR-V words are loaded through vkCreateShaderModule, a pipeline
// layout with a 16-byte fragment push constant is created, a graphics pipeline
// is built for a 1-sample RGBA8/BGRA8 color attachment, one fullscreen triangle
// is drawn with vkCmdDraw(3), and the image is copied to a host-visible buffer.
// On success `pixels` is tightly packed RGBA8 (BGRA8 is byte-swapped). The
// fragment shader emits exact top-left red / top-right green / bottom-left blue
// / bottom-right white quadrants multiplied by the tint push constant.
public func pipeline_draw(desc : &GpuPipelineDesc) : GpuPipelineImage {
    var started = std::chrono::Instant.now()
    var out = GpuPipelineImage.empty()

    // Keep the previous public wrapper's early validation message/order: zero
    // dimensions or a byte count that does not fit the result bound are the
    // same InvalidArgument shape the C-backed API returned.
    var required64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32 || required64 > 0xFFFFFFFFu64) {
        pipeline_fail(&mut out, GpuPipelineStatus.InvalidArgument,
                      "width and height must be non-zero and fit a 32-bit byte count",
                      &started)
        return out
    }
    if(desc.width > PIPELINE_MAX_DIMENSION || desc.height > PIPELINE_MAX_DIMENSION) {
        pipeline_fail(&mut out, GpuPipelineStatus.InvalidArgument,
                      "image exceeds the supported 16384x16384 bound", &started)
        return out
    }
    out.bytes = required64 as u32
    out.vertex_shader_bytes = SPIRV_FULLSCREEN_VERT_BYTES
    out.fragment_shader_bytes = SPIRV_FULLSCREEN_FRAG_BYTES
    out.vertex_shader_hash = SPIRV_FULLSCREEN_VERT_FNV1A
    out.fragment_shader_hash = SPIRV_FULLSCREEN_FRAG_FNV1A
    out.pipeline_layout_push_bytes = PIPELINE_PUSH_BYTES
    out.pixels.resize(required64 as usize)

    if(!vulkan_probe_layout_ok() || !vulkan_offscreen_layout_ok() ||
       !vulkan_pipeline_layout_ok()) {
        pipeline_fail(&mut out, GpuPipelineStatus.InternalError,
                      "Vulkan ABI layout mismatch", &started)
        out.pixels.clear()
        return out
    }
    if(!vulkan_dyn_supported()) {
        pipeline_fail(&mut out, GpuPipelineStatus.UnsupportedPlatform,
                      "dlopen is unavailable on this platform", &started)
        out.pixels.clear()
        return out
    }

    var requested_loader = desc.loader_path.size() > 0u
    var opened = open_vulkan_loader(desc.loader_path.to_view())
    if(opened.is_err()) {
        var Err(load_err) = opened else return out
        pipeline_apply_load_error(&mut out, &load_err, requested_loader, &started)
        out.pixels.clear()
        return out
    }
    var Ok(loader) = opened else return out
    if(loader.get_device_proc == null) {
        pipeline_fail(&mut out, GpuPipelineStatus.LoaderUnavailable,
                      "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr",
                      &started)
        out.pixels.clear()
        return out
    }

    var created = vk_create_instance(&loader, "Chemical UI pipeline draw\0" as *char, null, 0u32)
    var instance_guard = VkInstanceGuard { instance : created.instance, destroy : created.destroy }
    if(!created.attempted) {
        pipeline_fail(&mut out, GpuPipelineStatus.LoaderUnavailable,
                      "Vulkan loader is missing vkCreateInstance", &started)
        out.pixels.clear()
        return out
    }
    if(created.result != 0i32 || created.instance == null) {
        var msg = pipeline_vk_message("vkCreateInstance failed", created.result)
        pipeline_fail(&mut out, GpuPipelineStatus.InstanceFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    var destroy_instance = created.destroy
    var instance = instance_guard.instance

    var enumerate_raw = instance_proc_or_null(&loader, instance, "vkEnumeratePhysicalDevices\0" as *char)
    var props_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceProperties\0" as *char)
    var queues_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceQueueFamilyProperties\0" as *char)
    var memory_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceMemoryProperties\0" as *char)
    var format_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceFormatProperties\0" as *char)
    var create_device_raw = instance_proc_or_null(&loader, instance, "vkCreateDevice\0" as *char)
    if(enumerate_raw == null || props_raw == null || queues_raw == null ||
       memory_raw == null || format_raw == null || create_device_raw == null ||
       destroy_instance == null) {
        pipeline_fail(&mut out, GpuPipelineStatus.InstanceFailed,
                      "Vulkan instance is missing required entry points", &started)
        out.pixels.clear()
        return out
    }
    var enumerate_devices = enumerate_raw as PFN_vkEnumeratePhysicalDevices
    var get_props = props_raw as PFN_vkGetPhysicalDeviceProperties
    var get_queues = queues_raw as PFN_vkGetPhysicalDeviceQueueFamilyProperties
    var get_memory = memory_raw as PFN_vkGetPhysicalDeviceMemoryProperties
    var get_format = format_raw as PFN_vkGetPhysicalDeviceFormatProperties
    var create_device = create_device_raw as PFN_vkCreateDevice

    var physical_count : u32 = 0u32
    var result = unsafe(enumerate_devices(instance, &raw mut physical_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = pipeline_vk_message("vkEnumeratePhysicalDevices(count) failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.EnumerateFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    if(physical_count == 0u32) {
        pipeline_fail(&mut out, GpuPipelineStatus.NoDevice,
                      "Vulkan loader/instance present but no physical device was enumerated",
                      &started)
        out.pixels.clear()
        return out
    }
    if(physical_count > VK_PROBE_MAX_PHYSICAL_DEVICES) {
        physical_count = VK_PROBE_MAX_PHYSICAL_DEVICES
    }
    var physical = zeroed<[16]*mut void>()
    result = unsafe(enumerate_devices(instance, &raw mut physical_count, &raw mut physical[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = pipeline_vk_message("vkEnumeratePhysicalDevices(devices) failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.EnumerateFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    out.queue_family_count = 0u32

    var selection = vulkan_select_physical_device(&raw mut physical[0], physical_count,
                                                  get_props, get_queues, get_memory,
                                                  pipeline_selection_code(desc.selection),
                                                  desc.device_index, desc.allow_software)
    if(selection.chosen == null) {
        var why = string("no Vulkan physical device exposes a graphics queue")
        if(desc.selection == GpuPipelineSelection.Hardware) {
            why = string("no hardware Vulkan device with a graphics queue is available")
        } else if(desc.selection == GpuPipelineSelection.Software) {
            why = string("no software Vulkan device with a graphics queue is available")
        } else if(desc.selection == GpuPipelineSelection.Auto) {
            why = string("no Vulkan physical device with a graphics queue is available (software may be disallowed)")
        }
        pipeline_fail(&mut out, GpuPipelineStatus.NoDevice, why.to_view(), &started)
        out.pixels.clear()
        return out
    }
    var chosen = selection.chosen
    var chosen_memory = selection.memory
    var graphics_family = selection.graphics_family
    var graphics_queues = selection.graphics_queues
    out.device_index = selection.index
    out.device_name = c_string(&raw mut selection.properties.device_name[0])
    out.software = selection.software
    out.graphics_queue_family = graphics_family
    out.graphics_queues = graphics_queues
    out.queue_family_count = selection.queue_count

    var requested_format : u32 = VK_FORMAT_R8G8B8A8_UNORM
    if(desc.format == GpuPipelineFormat.Bgra8Unorm) {
        requested_format = VK_FORMAT_B8G8R8A8_UNORM
    } else {
        requested_format = VK_FORMAT_R8G8B8A8_UNORM
    }
    var format_props = zeroed<VkFormatProperties>()
    unsafe { get_format(chosen, requested_format, &raw mut format_props) }
    if(!vulkan_format_supported(&format_props) && desc.format == GpuPipelineFormat.Auto) {
        requested_format = VK_FORMAT_B8G8R8A8_UNORM
        format_props = zeroed<VkFormatProperties>()
        unsafe { get_format(chosen, requested_format, &raw mut format_props) }
    }
    if(!vulkan_format_supported(&format_props)) {
        pipeline_fail(&mut out, GpuPipelineStatus.UnsupportedPlatform,
            "physical device does not support the requested RGBA8/BGRA8 color-attachment + transfer-src format",
            &started)
        out.pixels.clear()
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
        var msg = pipeline_vk_message("vkCreateDevice failed", device_result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.DeviceFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }

    var ctx = zeroed:unsafe<VkPipelineContext>()
    ctx.device = device
    if(!pipeline_load_functions(&mut ctx, &loader, instance)) {
        pipeline_fail(&mut out, GpuPipelineStatus.InternalError,
                      "logical device is missing required device-level entry points", &started)
        out.pixels.clear()
        return out
    }
    if(ctx.fns.cmd_draw == null) {
        pipeline_fail(&mut out, GpuPipelineStatus.DrawFailed,
                      "logical device is missing vkCmdDraw", &started)
        out.pixels.clear()
        return out
    }

    var queue : *mut void = null
    unsafe { ctx.fns.get_device_queue(device, graphics_family, 0u32, &raw mut queue) }
    if(queue == null) {
        pipeline_fail(&mut out, GpuPipelineStatus.QueueFailed,
                      "vkGetDeviceQueue returned no graphics queue", &started)
        out.pixels.clear()
        return out
    }
    ctx.queue = queue

    // Real committed SPIR-V, optionally corrupted for the typed-failure test.
    var bad_spirv_word : u32 = 0xdeadbeefu32
    var sm_info = zeroed<VkShaderModuleCreateInfo>()
    sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
    sm_info.code_size = SPIRV_FULLSCREEN_VERT_BYTES as usize
    sm_info.p_code = &raw SPIRV_FULLSCREEN_VERT_WORDS[0]
    if(desc.inject_bad_shader) {
        sm_info.code_size = 4u
        sm_info.p_code = &raw mut bad_spirv_word
    }
    var vert_module : *mut void = null
    result = unsafe(ctx.fns.create_shader_module(device, &raw mut sm_info, null,
                                                 &raw mut vert_module))
    if(result != VkResult.Success || vert_module == null) {
        var msg = pipeline_vk_message("vkCreateShaderModule(vertex) rejected the SPIR-V",
                                      result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.ShaderModuleFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.vert_module = vert_module
    if(desc.inject_bad_shader) {
        pipeline_fail(&mut out, GpuPipelineStatus.ShaderInvalid,
                      "injected invalid SPIR-V was unexpectedly accepted by the driver", &started)
        out.pixels.clear()
        return out
    }

    sm_info = zeroed<VkShaderModuleCreateInfo>()
    sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
    sm_info.code_size = SPIRV_FULLSCREEN_FRAG_BYTES as usize
    sm_info.p_code = &raw SPIRV_FULLSCREEN_FRAG_WORDS[0]
    var frag_module : *mut void = null
    result = unsafe(ctx.fns.create_shader_module(device, &raw mut sm_info, null,
                                                 &raw mut frag_module))
    if(result != VkResult.Success || frag_module == null) {
        var msg = pipeline_vk_message("vkCreateShaderModule(fragment) rejected the SPIR-V",
                                      result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.ShaderModuleFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.frag_module = frag_module

    var push_range = zeroed<VkPushConstantRange>()
    push_range.stage_flags = VK_SHADER_STAGE_FRAGMENT_BIT
    push_range.offset = 0u32
    push_range.size = PIPELINE_PUSH_BYTES
    var layout_info = zeroed<VkPipelineLayoutCreateInfo>()
    layout_info.s_type = VkStructureType.PipelineLayoutCreateInfo
    layout_info.push_constant_range_count = 1u32
    layout_info.p_push_constant_ranges = &raw mut push_range
    var pipeline_layout : *mut void = null
    result = unsafe(ctx.fns.create_pipeline_layout(device, &raw mut layout_info, null,
                                                   &raw mut pipeline_layout))
    if(result != VkResult.Success || pipeline_layout == null) {
        var msg = pipeline_vk_message("vkCreatePipelineLayout failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.PipelineLayoutFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.pipeline_layout = pipeline_layout

    var stages = zeroed<[2]VkPipelineShaderStageCreateInfo>()
    stages[0].s_type = VkStructureType.PipelineShaderStageCreateInfo
    stages[0].stage = VK_SHADER_STAGE_VERTEX_BIT
    stages[0].module = vert_module
    stages[0].p_name = "main\0" as *char
    stages[1].s_type = VkStructureType.PipelineShaderStageCreateInfo
    stages[1].stage = VK_SHADER_STAGE_FRAGMENT_BIT
    stages[1].module = frag_module
    stages[1].p_name = "main\0" as *char

    var vertex_input = zeroed<VkPipelineVertexInputStateCreateInfo>()
    vertex_input.s_type = VkStructureType.PipelineVertexInputStateCreateInfo

    var input_assembly = zeroed<VkPipelineInputAssemblyStateCreateInfo>()
    input_assembly.s_type = VkStructureType.PipelineInputAssemblyStateCreateInfo
    input_assembly.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
    input_assembly.primitive_restart_enable = 0u32

    var viewport = zeroed<VkViewport>()
    viewport.x = 0.0f
    viewport.y = 0.0f
    viewport.width = desc.width as float
    viewport.height = desc.height as float
    viewport.min_depth = 0.0f
    viewport.max_depth = 1.0f
    var scissor = zeroed<VkRect2D>()
    scissor.offset.x = 0i32
    scissor.offset.y = 0i32
    scissor.extent.width = desc.width
    scissor.extent.height = desc.height
    var viewport_state = zeroed<VkPipelineViewportStateCreateInfo>()
    viewport_state.s_type = VkStructureType.PipelineViewportStateCreateInfo
    viewport_state.viewport_count = 1u32
    viewport_state.p_viewports = &raw mut viewport
    viewport_state.scissor_count = 1u32
    viewport_state.p_scissors = &raw mut scissor

    var raster_state = zeroed<VkPipelineRasterizationStateCreateInfo>()
    raster_state.s_type = VkStructureType.PipelineRasterizationStateCreateInfo
    raster_state.polygon_mode = VK_POLYGON_MODE_FILL
    raster_state.cull_mode = VK_CULL_MODE_NONE
    raster_state.front_face = VK_FRONT_FACE_COUNTER_CLOCKWISE
    raster_state.line_width = 1.0f

    var multisample_state = zeroed<VkPipelineMultisampleStateCreateInfo>()
    multisample_state.s_type = VkStructureType.PipelineMultisampleStateCreateInfo
    multisample_state.rasterization_samples = VK_SAMPLE_COUNT_1_BIT

    var depth_state = zeroed<VkPipelineDepthStencilStateCreateInfo>()
    depth_state.s_type = VkStructureType.PipelineDepthStencilStateCreateInfo

    var blend_attachment = zeroed<VkPipelineColorBlendAttachmentState>()
    blend_attachment.color_write_mask = VK_COLOR_COMPONENT_R_BIT |
                                        VK_COLOR_COMPONENT_G_BIT |
                                        VK_COLOR_COMPONENT_B_BIT |
                                        VK_COLOR_COMPONENT_A_BIT
    var blend_state = zeroed<VkPipelineColorBlendStateCreateInfo>()
    blend_state.s_type = VkStructureType.PipelineColorBlendStateCreateInfo
    blend_state.attachment_count = 1u32
    blend_state.p_attachments = &raw mut blend_attachment

    var pipeline_info = zeroed<VkGraphicsPipelineCreateInfo>()
    pipeline_info.s_type = VkStructureType.GraphicsPipelineCreateInfo
    pipeline_info.stage_count = 2u32
    pipeline_info.p_stages = &raw mut stages[0]
    pipeline_info.p_vertex_input_state = &raw mut vertex_input
    pipeline_info.p_input_assembly_state = &raw mut input_assembly
    pipeline_info.p_viewport_state = &raw mut viewport_state
    pipeline_info.p_rasterization_state = &raw mut raster_state
    pipeline_info.p_multisample_state = &raw mut multisample_state
    pipeline_info.p_depth_stencil_state = &raw mut depth_state
    pipeline_info.p_color_blend_state = &raw mut blend_state
    pipeline_info.layout = pipeline_layout
    pipeline_info.subpass = 0u32
    pipeline_info.base_pipeline_handle = null
    pipeline_info.base_pipeline_index = -1i32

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
    result = unsafe(ctx.fns.create_image(device, &raw mut image_info, null, &raw mut image))
    if(result != VkResult.Success || image == null) {
        var msg = pipeline_vk_message("vkCreateImage failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.ImageFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.image = image

    var image_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.fns.get_image_memory_requirements(device, image, &raw mut image_req) }
    var image_type = vulkan_memory_type(&chosen_memory, image_req.memory_type_bits,
                                        VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
    if(image_type < 0i32) {
        pipeline_fail(&mut out, GpuPipelineStatus.MemoryFailed,
                      "no DEVICE_LOCAL memory type satisfies the image requirements", &started)
        out.pixels.clear()
        return out
    }
    out.memory_type_index = image_type as u32

    var alloc_info = zeroed<VkMemoryAllocateInfo>()
    alloc_info.s_type = VkStructureType.MemoryAllocateInfo
    alloc_info.allocation_size = image_req.size
    alloc_info.memory_type_index = image_type as u32
    var image_memory : *mut void = null
    result = unsafe(ctx.fns.allocate_memory(device, &raw mut alloc_info, null,
                                            &raw mut image_memory))
    if(result != VkResult.Success || image_memory == null) {
        var msg = pipeline_vk_message("vkAllocateMemory(image) failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.MemoryFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.image_memory = image_memory
    result = unsafe(ctx.fns.bind_image_memory(device, image, image_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = pipeline_vk_message("vkBindImageMemory failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.MemoryFailed, msg.to_view(), &started)
        out.pixels.clear()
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
    result = unsafe(ctx.fns.create_image_view(device, &raw mut view_info, null, &raw mut view))
    if(result != VkResult.Success || view == null) {
        var msg = pipeline_vk_message("vkCreateImageView failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.ImageFailed, msg.to_view(), &started)
        out.pixels.clear()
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
    result = unsafe(ctx.fns.create_render_pass(device, &raw mut pass_info, null,
                                              &raw mut render_pass))
    if(result != VkResult.Success || render_pass == null) {
        var msg = pipeline_vk_message("vkCreateRenderPass failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.RenderPassFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.render_pass = render_pass

    pipeline_info.render_pass = render_pass
    var pipeline : *mut void = null
    result = unsafe(ctx.fns.create_graphics_pipelines(device, null, 1u32,
                                                      &raw mut pipeline_info, null,
                                                      &raw mut pipeline))
    if(result != VkResult.Success || pipeline == null) {
        var msg = pipeline_vk_message("vkCreateGraphicsPipelines failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.PipelineFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.pipeline = pipeline

    var fb_info = zeroed<VkFramebufferCreateInfo>()
    fb_info.s_type = VkStructureType.FramebufferCreateInfo
    fb_info.render_pass = render_pass
    fb_info.attachment_count = 1u32
    fb_info.p_attachments = &raw mut view
    fb_info.width = desc.width
    fb_info.height = desc.height
    fb_info.layers = 1u32
    var framebuffer : *mut void = null
    result = unsafe(ctx.fns.create_framebuffer(device, &raw mut fb_info, null,
                                              &raw mut framebuffer))
    if(result != VkResult.Success || framebuffer == null) {
        var msg = pipeline_vk_message("vkCreateFramebuffer failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.FramebufferFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.framebuffer = framebuffer

    var pool_info = zeroed<VkCommandPoolCreateInfo>()
    pool_info.s_type = VkStructureType.CommandPoolCreateInfo
    pool_info.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT
    pool_info.queue_family_index = graphics_family
    var pool : *mut void = null
    result = unsafe(ctx.fns.create_command_pool(device, &raw mut pool_info, null, &raw mut pool))
    if(result != VkResult.Success || pool == null) {
        var msg = pipeline_vk_message("vkCreateCommandPool failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.CommandFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.pool = pool

    var cmd_alloc = zeroed<VkCommandBufferAllocateInfo>()
    cmd_alloc.s_type = VkStructureType.CommandBufferAllocateInfo
    cmd_alloc.command_pool = pool
    cmd_alloc.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY
    cmd_alloc.command_buffer_count = 1u32
    var cmd : *mut void = null
    result = unsafe(ctx.fns.allocate_command_buffers(device, &raw mut cmd_alloc, &raw mut cmd))
    if(result != VkResult.Success || cmd == null) {
        var msg = pipeline_vk_message("vkAllocateCommandBuffers failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.CommandFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.cmd = cmd

    var buffer_info = zeroed<VkBufferCreateInfo>()
    buffer_info.s_type = VkStructureType.BufferCreateInfo
    buffer_info.size = required64
    buffer_info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT
    buffer_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
    var readback_buffer : *mut void = null
    result = unsafe(ctx.fns.create_buffer(device, &raw mut buffer_info, null,
                                         &raw mut readback_buffer))
    if(result != VkResult.Success || readback_buffer == null) {
        var msg = pipeline_vk_message("vkCreateBuffer(readback) failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.MemoryFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.readback_buffer = readback_buffer

    var buffer_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.fns.get_buffer_memory_requirements(device, readback_buffer, &raw mut buffer_req) }
    var readback_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
                                           VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                           VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
    if(readback_type < 0i32) {
        readback_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
                                           VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
    }
    if(readback_type < 0i32) {
        pipeline_fail(&mut out, GpuPipelineStatus.MemoryFailed,
                      "no HOST_VISIBLE memory type satisfies the readback buffer requirements",
                      &started)
        out.pixels.clear()
        return out
    }
    var readback_alloc = zeroed<VkMemoryAllocateInfo>()
    readback_alloc.s_type = VkStructureType.MemoryAllocateInfo
    readback_alloc.allocation_size = buffer_req.size
    readback_alloc.memory_type_index = readback_type as u32
    var readback_memory : *mut void = null
    result = unsafe(ctx.fns.allocate_memory(device, &raw mut readback_alloc, null,
                                            &raw mut readback_memory))
    if(result != VkResult.Success || readback_memory == null) {
        var msg = pipeline_vk_message("vkAllocateMemory(readback) failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.MemoryFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.readback_memory = readback_memory
    result = unsafe(ctx.fns.bind_buffer_memory(device, readback_buffer, readback_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = pipeline_vk_message("vkBindBufferMemory failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.MemoryFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }

    var begin_info = zeroed<VkCommandBufferBeginInfo>()
    begin_info.s_type = VkStructureType.CommandBufferBeginInfo
    begin_info.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
    result = unsafe(ctx.fns.begin_command_buffer(cmd, &raw mut begin_info))
    if(result != VkResult.Success) {
        var msg = pipeline_vk_message("vkBeginCommandBuffer failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.CommandFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    pipeline_image_barrier(&ctx, cmd, image,
                           VK_IMAGE_LAYOUT_UNDEFINED,
                           VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                           VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                           VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                           0u32,
                           VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT)

    var clear_value = zeroed<VkClearValue>()
    unsafe {
        clear_value.color.float32[0] = pipeline_color_channel(desc.clear.r)
        clear_value.color.float32[1] = pipeline_color_channel(desc.clear.g)
        clear_value.color.float32[2] = pipeline_color_channel(desc.clear.b)
        clear_value.color.float32[3] = pipeline_color_channel(desc.clear.a)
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
    var tint = zeroed<[4]float>()
    tint[0] = pipeline_color_channel(desc.tint.r)
    tint[1] = pipeline_color_channel(desc.tint.g)
    tint[2] = pipeline_color_channel(desc.tint.b)
    tint[3] = pipeline_color_channel(desc.tint.a)
    unsafe {
        ctx.fns.cmd_begin_render_pass(cmd, &raw mut pass_begin, VK_SUBPASS_CONTENTS_INLINE)
        ctx.fns.cmd_bind_pipeline(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline)
        ctx.fns.cmd_push_constants(cmd, pipeline_layout, VK_SHADER_STAGE_FRAGMENT_BIT,
                                   0u32, PIPELINE_PUSH_BYTES, &raw mut tint[0])
        ctx.fns.cmd_draw(cmd, 3u32, 1u32, 0u32, 0u32)
        ctx.fns.cmd_end_render_pass(cmd)
    }
    out.draw_calls = 1u32
    out.vertices_per_draw = 3u32

    pipeline_image_barrier(&ctx, cmd, image,
                           VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                           VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                           VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                           VK_PIPELINE_STAGE_TRANSFER_BIT,
                           VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
                           VK_ACCESS_TRANSFER_READ_BIT)
    var region = zeroed<VkBufferImageCopy>()
    region.image_subresource.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
    region.image_subresource.mip_level = 0u32
    region.image_subresource.base_array_layer = 0u32
    region.image_subresource.layer_count = 1u32
    region.image_extent.width = desc.width
    region.image_extent.height = desc.height
    region.image_extent.depth = 1u32
    unsafe {
        ctx.fns.cmd_copy_image_to_buffer(cmd, image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                         readback_buffer, 1u32, &raw mut region)
    }

    result = unsafe(ctx.fns.end_command_buffer(cmd))
    if(result != VkResult.Success) {
        var msg = pipeline_vk_message("vkEndCommandBuffer failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.CommandFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }

    var fence_info = zeroed<VkFenceCreateInfo>()
    fence_info.s_type = VkStructureType.FenceCreateInfo
    var fence : *mut void = null
    result = unsafe(ctx.fns.create_fence(device, &raw mut fence_info, null, &raw mut fence))
    if(result != VkResult.Success || fence == null) {
        var msg = pipeline_vk_message("vkCreateFence failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.FenceFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.fence = fence

    out.init_micros = pipeline_elapsed_micros(&started)
    var draw_started = std::chrono::Instant.now()
    var submit = zeroed<VkSubmitInfo>()
    submit.s_type = VkStructureType.SubmitInfo
    submit.command_buffer_count = 1u32
    submit.p_command_buffers = &raw mut cmd
    result = unsafe(ctx.fns.queue_submit(queue, 1u32, &raw mut submit, fence))
    if(result != VkResult.Success) {
        var msg = pipeline_vk_message("vkQueueSubmit failed", result as i32)
        if(vulkan_result_is_device_lost(result)) {
            pipeline_fail(&mut out, GpuPipelineStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            pipeline_fail(&mut out, GpuPipelineStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            pipeline_fail(&mut out, GpuPipelineStatus.SubmitFailed, msg.to_view(), &started)
        }
        out.pixels.clear()
        return out
    }
    result = unsafe(ctx.fns.wait_for_fences(device, 1u32, &raw mut fence, VK_TRUE,
                                            PIPELINE_FENCE_TIMEOUT_NS))
    if(result != VkResult.Success) {
        // A timed-out submission may still touch the resources: idle before destroy.
        unsafe { var _ = ctx.fns.device_wait_idle(device) }
        var msg = pipeline_vk_message("vkWaitForFences failed or timed out (5s)", result as i32)
        if(vulkan_result_is_device_lost(result)) {
            pipeline_fail(&mut out, GpuPipelineStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            pipeline_fail(&mut out, GpuPipelineStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            pipeline_fail(&mut out, GpuPipelineStatus.FenceFailed, msg.to_view(), &started)
        }
        out.pixels.clear()
        return out
    }
    out.draw_micros = pipeline_elapsed_micros(&draw_started)

    var readback_started = std::chrono::Instant.now()
    var mapped : *mut void = null
    result = unsafe(ctx.fns.map_memory(device, readback_memory, 0u64, buffer_req.size,
                                       0u32, &raw mut mapped))
    if(result != VkResult.Success || mapped == null) {
        var msg = pipeline_vk_message("vkMapMemory(readback) failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.ReadbackFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }
    ctx.mapped = mapped

    var range = zeroed<VkMappedMemoryRange>()
    range.s_type = VkStructureType.MappedMemoryRange
    range.memory = readback_memory
    range.size = buffer_req.size
    result = unsafe(ctx.fns.invalidate_mapped_memory_ranges(device, 1u32, &raw mut range))
    if(result != VkResult.Success) {
        var msg = pipeline_vk_message("vkInvalidateMappedMemoryRanges failed", result as i32)
        pipeline_fail(&mut out, GpuPipelineStatus.ReadbackFailed, msg.to_view(), &started)
        out.pixels.clear()
        return out
    }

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
    unsafe { ctx.fns.unmap_memory(device, readback_memory) }
    ctx.mapped = null
    out.readback_micros = pipeline_elapsed_micros(&readback_started)

    out.status = GpuPipelineStatus.Ok
    out.width = desc.width
    out.height = desc.height
    out.format = pipeline_format_enum(image_format)
    out.message = string()
    out.total_micros = pipeline_elapsed_micros(&started)
    return out
}

// Real pipeline capability check: draws the shader pattern into a 16x16 image
// on the requested device class and reports device/format/queue/shader/draw
// data. This is the pipeline primitive's availability, not the UI renderer's
// `renderer_implemented`.
public func pipeline_capabilities(selection : GpuPipelineSelection,
                                  allow_software : bool) : GpuPipelineImage {
    var desc = GpuPipelineDesc.make(16u32, 16u32, Color.rgba(0u8, 0u8, 0u8, 255u8))
    desc.selection = selection
    desc.allow_software = allow_software
    return pipeline_draw(&desc)
}

public func pipeline_available(selection : GpuPipelineSelection,
                               allow_software : bool) : bool {
    return pipeline_capabilities(selection, allow_software).ok()
}

} // namespace ui_gpu

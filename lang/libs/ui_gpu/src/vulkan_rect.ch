// P3.11f/P9.6a real Vulkan solid-rectangle batch renderer (Chemical-only).
//
// Additive to the P3.11a-e primitives. The caller supplies a batch of
// axis-aligned rectangles in logical coordinates, a 1x/2x device scale, an
// optional device-space clip rectangle, and a target extent. This path builds a
// vertex buffer (4 vertices per rectangle: position + premultiplied RGBA) and an
// index buffer, draws them with vkCmdDrawIndexed through a committed-SPIR-V
// graphics pipeline, sets the clip with vkCmdSetScissor, and reads the rendered
// offscreen RGBA8/BGRA8 image back from the GPU.
//
// Every returned pixel comes from the Vulkan render target. There is no CPU
// fallback and no fabricated draw and it never sets
// GpuProbe.renderer_implemented.
//
// The implementation is Chemical-only. The shared dynamic loader, Vulkan ABI
// subset, instance/device creation, memory/format helpers and device
// entry-point table live in src/vulkan_dyn.ch; the committed rect shader words
// come from the generated src/spirv_embed.ch module. There is no C shim and no
// Vulkan development header dependency. This is still a rectangle primitive,
// not the UI display-list renderer: it does not rasterize rounded rects,
// borders, lines, paths, glyphs or images.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

public enum GpuRectStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument,
    ShaderModuleFailed, PipelineLayoutFailed, PipelineFailed, DrawFailed,
    ShaderInvalid, VertexBufferFailed, IndexBufferFailed, CountTooLarge,
    Overflow, DeviceLost, OutOfMemory
}

const RECT_MAX_DIMENSION : u32 = 16384u32
const RECT_PUSH_BYTES : u32 = 16u32
const RECT_VERTEX_STRIDE : u32 = 24u32
const RECT_FENCE_TIMEOUT_NS : u64 = 5000000000u64

// Largest batch accepted by this path. The vertex buffer at this bound is
// 16384*4*24 = 1.5 MiB and the index buffer 16384*6*4 = 384 KiB.
public const GPU_RECT_MAX_COUNT : u32 = 16384u32

// ── small helpers ───────────────────────────────────────────────────────────

func rect_elapsed_micros(started : &std::chrono::Instant) : u64 {
    return started.elapsed().as_micros() as u64
}

func rect_fail(out : &mut GpuRectBatch, status : GpuRectStatus,
               message : string_view, started : &std::chrono::Instant) {
    out.status = status
    out.message = string(message)
    out.total_micros = rect_elapsed_micros(started)
    out.pixels.clear()
}

func rect_vk_message(base : string_view, vk : i32) : string {
    var msg = string(base)
    msg.append_view(" (vk=")
    msg.append_integer(vk as bigint)
    msg.append(')')
    return msg
}

func rect_format_enum(format : u32) : GpuPipelineFormat {
    if(format == VK_FORMAT_R8G8B8A8_UNORM) { return GpuPipelineFormat.Rgba8Unorm }
    if(format == VK_FORMAT_B8G8R8A8_UNORM) { return GpuPipelineFormat.Bgra8Unorm }
    return GpuPipelineFormat.Auto
}

func rect_color_channel(value : u8) : float {
    // Convert through u32: a direct u8 -> float cast sign-extends under the
    // LLVM backend (see vulkan_offscreen.ch).
    return ((value as u32) as float) / 255.0f
}

func rect_selection_code(selection : GpuPipelineSelection) : i32 {
    switch(selection) {
        GpuPipelineSelection.Auto => return VK_SELECT_AUTO
        GpuPipelineSelection.Hardware => return VK_SELECT_HARDWARE
        GpuPipelineSelection.Software => return VK_SELECT_SOFTWARE
        GpuPipelineSelection.Index => return VK_SELECT_INDEX
        default => return VK_SELECT_AUTO
    }
}

func rect_apply_load_error(out : &mut GpuRectBatch, err : &VkLoadError,
                           requested : bool, started : &std::chrono::Instant) {
    switch(err) {
        UnsupportedPlatform() => { rect_fail(out, GpuRectStatus.UnsupportedPlatform,
            "dlopen is unavailable on this platform", started) }
        LoaderUnavailable(detail) => {
            if(requested) {
                rect_fail(out, GpuRectStatus.LoaderUnavailable,
                    "requested Vulkan loader path could not be loaded", started)
            } else {
                rect_fail(out, GpuRectStatus.LoaderUnavailable, detail.to_view(), started)
            }
        }
        MissingSymbol(_) => { rect_fail(out, GpuRectStatus.LoaderUnavailable,
            "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr",
            started) }
    }
}

func rect_clamp_unit(v : float) : float {
    if(v != v) { return 0.0f }
    if(v < 0.0f) { return 0.0f }
    if(v > 1.0f) { return 1.0f }
    return v
}

// The C shim used isfinite(); inspect the exponent bits so NaN and the two
// infinities are rejected without depending on a math library.
union RectF32Bits {
    var f : float
    var u : u32
}

func rect_is_finite(v : float) : bool {
    var b = zeroed:unsafe<RectF32Bits>()
    unsafe { b.f = v }
    var bits = unsafe(b.u)
    return (bits & 0x7F800000u32) != 0x7F800000u32
}

func rect_floor(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) > v) { t = t - 1i32 }
    return t
}

func rect_ceil(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) < v) { t = t + 1i32 }
    return t
}

// A rectangle is submitted only when its alpha*opacity is positive, its logical
// geometry is finite and non-degenerate, and its scaled device geometry is
// finite. The CPU reference skips exactly the same rectangles.
func rect_kept(r : GpuRect, scale : float) : bool {
    var a = rect_color_channel(r.color.a) * rect_clamp_unit(r.opacity)
    if(a <= 0.0f) { return false }
    if(!rect_is_finite(r.rect.x) || !rect_is_finite(r.rect.y) ||
       !rect_is_finite(r.rect.w) || !rect_is_finite(r.rect.h)) {
        return false
    }
    if(r.rect.w <= 0.0f || r.rect.h <= 0.0f) { return false }
    var x0 = r.rect.x * scale
    var y0 = r.rect.y * scale
    var x1 = (r.rect.x + r.rect.w) * scale
    var y1 = (r.rect.y + r.rect.h) * scale
    return rect_is_finite(x0) && rect_is_finite(y0) &&
           rect_is_finite(x1) && rect_is_finite(y1)
}

func rect_count_kept(rects : &[GpuRect], scale : float) : u32 {
    var kept : u32 = 0u32
    var i : size_t = 0u
    while(i < rects.size()) {
        if(rect_kept(unsafe(rects.data()[i]), scale)) {
            kept = kept + 1u32
        }
        i = i + 1u
    }
    return kept
}

// ── public descriptors (unchanged P3.11f API) ───────────────────────────────

// One rectangle in the public API. `rect` is in logical coordinates and is
// scaled by GpuRectBatchDesc.scale; `opacity` multiplies the straight color's
// alpha. The CPU comparison draws the identical straight color + opacity.
@direct_init
public struct GpuRect {
    var rect : Rect
    var color : Color
    var opacity : float

    @make
    public func make(rect_ : Rect, color_ : Color, opacity_ : float = 1.0f) : GpuRect {
        return GpuRect { rect : rect_, color : color_, opacity : opacity_ }
    }
}

@direct_init
public struct GpuRectBatchDesc {
    var width : u32
    var height : u32
    var scale : float
    var clear : Color
    var clip : Rect          // device-space; converted to integer scissor bounds
    var has_clip : bool
    var selection : GpuPipelineSelection
    var device_index : u32
    var allow_software : bool
    var format : GpuPipelineFormat
    var inject_bad_vertex_buffer : bool
    var inject_bad_index_buffer : bool
    var inject_bad_shader : bool
    var inject_bad_pipeline : bool
    var inject_bad_draw : bool
    var inject_bad_readback : bool
    var loader_path : string

    @make
    public func make(width_ : u32, height_ : u32) : GpuRectBatchDesc {
        return GpuRectBatchDesc {
            width : width_, height : height_, scale : 1.0f,
            clear : Color.rgba(0u8, 0u8, 0u8, 0u8),
            clip : Rect.new(0.0f, 0.0f, 0.0f, 0.0f), has_clip : false,
            selection : GpuPipelineSelection.Auto,
            device_index : 0xFFFFFFFFu32, allow_software : false,
            format : GpuPipelineFormat.Auto,
            inject_bad_vertex_buffer : false, inject_bad_index_buffer : false,
            inject_bad_shader : false, inject_bad_pipeline : false,
            inject_bad_draw : false, inject_bad_readback : false,
            loader_path : string()
        }
    }
}

@direct_init
public struct GpuRectBatch {
    var status : GpuRectStatus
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
    var rect_count : u32
    var rects_submitted : u32
    var rects_skipped : u32
    var vertex_count : u32
    var index_count : u32
    var draw_calls : u32
    var clip_applied : bool
    var clip_x0 : i32
    var clip_y0 : i32
    var clip_x1 : i32
    var clip_y1 : i32
    var pipeline_layout_push_bytes : u32
    var vertex_stride : u32
    var scale : float
    var init_micros : u64
    var draw_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var pixels : vector<u8>
    var message : string

    @make
    public func empty() : GpuRectBatch {
        return GpuRectBatch {
            status : GpuRectStatus.InternalError, width : 0u32, height : 0u32,
            format : GpuPipelineFormat.Auto, device_index : 0xFFFFFFFFu32,
            device_name : string(), software : false,
            graphics_queue_family : 0u32, graphics_queues : 0u32,
            queue_family_count : 0u32, memory_type_index : 0u32, bytes : 0u32,
            vertex_shader_bytes : 0u32, fragment_shader_bytes : 0u32,
            vertex_shader_hash : 0u32, fragment_shader_hash : 0u32,
            rect_count : 0u32, rects_submitted : 0u32, rects_skipped : 0u32,
            vertex_count : 0u32, index_count : 0u32, draw_calls : 0u32,
            clip_applied : false, clip_x0 : 0i32, clip_y0 : 0i32,
            clip_x1 : 0i32, clip_y1 : 0i32,
            pipeline_layout_push_bytes : 0u32, vertex_stride : 0u32,
            scale : 0.0f, init_micros : 0u64, draw_micros : 0u64,
            readback_micros : 0u64, total_micros : 0u64,
            pixels : vector<u8>(), message : string()
        }
    }

    public func ok(&self) : bool { return self.status == GpuRectStatus.Ok }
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
    // Byte-exact comparison against a CPU ColorBuffer span (0 == exact).
    // 0xFFFFFFFF means the sizes or status differ so a mismatch is never
    // mistaken for a pass.
    public func differing_bytes(&self, expected : &[u8]) : u32 {
        if(!self.ok() || self.pixels.size() != expected.size()) {
            return 0xFFFFFFFFu32
        }
        var got = self.pixels.data()
        var want = expected.data()
        var n : size_t = 0u
        var diff : u32 = 0u32
        while(n < expected.size()) {
            if(unsafe(got[n]) != unsafe(want[n])) { diff = diff + 1u32 }
            n = n + 1u
        }
        return diff
    }
    public func exact_match(&self, expected : &[u8]) : bool {
        return self.differing_bytes(expected) == 0u32
    }
    // Number of per-channel (RGBA) values that differ at all.
    public func differing_channels(&self, expected : &[u8]) : u32 {
        if(!self.ok() || self.pixels.size() != expected.size()) {
            return 0xFFFFFFFFu32
        }
        var got = self.pixels.data()
        var want = expected.data()
        var n : size_t = 0u
        var diff : u32 = 0u32
        while(n < expected.size()) {
            if(unsafe(got[n]) != unsafe(want[n])) { diff = diff + 1u32 }
            n = n + 1u
        }
        return diff
    }
    // Number of per-channel values whose absolute delta exceeds `tolerance`.
    public func channels_over_tolerance(&self, expected : &[u8], tolerance : u32) : u32 {
        if(!self.ok() || self.pixels.size() != expected.size()) {
            return 0xFFFFFFFFu32
        }
        var got = self.pixels.data()
        var want = expected.data()
        var n : size_t = 0u
        var over : u32 = 0u32
        while(n < expected.size()) {
            var a = unsafe(got[n]) as i32
            var b = unsafe(want[n]) as i32
            var d = a - b
            if(d < 0i32) { d = 0i32 - d }
            if(d > (tolerance as i32)) { over = over + 1u32 }
            n = n + 1u
        }
        return over
    }
    // Maximum absolute per-channel delta against a CPU span.
    public func max_channel_delta(&self, expected : &[u8]) : u32 {
        if(!self.ok() || self.pixels.size() != expected.size()) {
            return 0xFFFFFFFFu32
        }
        var got = self.pixels.data()
        var want = expected.data()
        var n : size_t = 0u
        var best : u32 = 0u32
        while(n < expected.size()) {
            var a = unsafe(got[n]) as i32
            var b = unsafe(want[n]) as i32
            var d = a - b
            if(d < 0i32) { d = 0i32 - d }
            var du = d as u32
            if(du > best) { best = du }
            n = n + 1u
        }
        return best
    }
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
            if(!known && n < 128u) { seen.push(value) }
            i = i + 1u32
        }
        return seen.size() as u32
    }
    public func ui_error(&self) : Option<UiError> {
        if(self.ok()) { return Option.None<UiError>() }
        return Option.Some<UiError>(UiError.make(ErrorCode.Platform, self.message.to_view()))
    }
}

// ── resource guard + exact ABI layout guard ─────────────────────────────────

struct VkRectContext {
    var device : *mut void
    var queue : *mut void
    var image : *mut void
    var image_memory : *mut void
    var view : *mut void
    var render_pass : *mut void
    var framebuffer : *mut void
    var pool : *mut void
    var cmd : *mut void
    var vertex_buffer : *mut void
    var vertex_memory : *mut void
    var index_buffer : *mut void
    var index_memory : *mut void
    var readback_buffer : *mut void
    var readback_memory : *mut void
    var fence : *mut void
    var mapped : *mut void
    var mapped_memory : *mut void
    var vert_module : *mut void
    var frag_module : *mut void
    var pipeline_layout : *mut void
    var pipeline : *mut void
    var fns : VkDeviceFunctions

    @delete
    func delete(&mut self) {
        if(self.mapped != null && self.mapped_memory != null &&
           self.fns.unmap_memory != null) {
            unsafe { self.fns.unmap_memory(self.device, self.mapped_memory) }
            self.mapped = null
            self.mapped_memory = null
        }
        if(self.device == null) { return }
        unsafe {
            if(self.fns.device_wait_idle != null) {
                var _ = self.fns.device_wait_idle(self.device)
            }
            if(self.pipeline != null && self.fns.destroy_pipeline != null) {
                self.fns.destroy_pipeline(self.device, self.pipeline, null)
            }
            if(self.pipeline_layout != null && self.fns.destroy_pipeline_layout != null) {
                self.fns.destroy_pipeline_layout(self.device, self.pipeline_layout, null)
            }
            if(self.frag_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.frag_module, null)
            }
            if(self.vert_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.vert_module, null)
            }
            if(self.fence != null && self.fns.destroy_fence != null) {
                self.fns.destroy_fence(self.device, self.fence, null)
            }
            if(self.pool != null && self.fns.destroy_command_pool != null) {
                self.fns.destroy_command_pool(self.device, self.pool, null)
            }
            if(self.vertex_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.vertex_buffer, null)
            }
            if(self.vertex_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.vertex_memory, null)
            }
            if(self.index_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.index_buffer, null)
            }
            if(self.index_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.index_memory, null)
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
            if(self.image != null && self.fns.destroy_image != null) {
                self.fns.destroy_image(self.device, self.image, null)
            }
            if(self.image_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.image_memory, null)
            }
            if(self.fns.destroy_device != null) {
                self.fns.destroy_device(self.device, null)
            }
        }
        self.device = null
    }
}

// Layout guard for the index/vertex and dynamic-state records used here. Every
// record is laid out for 64-bit System V / LP64 (Linux/BSD); a mismatch fails
// closed rather than handing a guessed record to the loader.
public func vulkan_rect_layout_ok() : bool {
    if(sizeof(*void) != 8) { return false }
    if(sizeof(VkVertexInputBindingDescription) != 12) { return false }
    if(sizeof(VkVertexInputAttributeDescription) != 16) { return false }
    if(sizeof(VkPipelineDynamicStateCreateInfo) != 32) { return false }
    if(offsetof(VkVertexInputBindingDescription, binding) != 0) { return false }
    if(offsetof(VkVertexInputBindingDescription, stride) != 4) { return false }
    if(offsetof(VkVertexInputBindingDescription, input_rate) != 8) { return false }
    if(offsetof(VkVertexInputAttributeDescription, location) != 0) { return false }
    if(offsetof(VkVertexInputAttributeDescription, binding) != 4) { return false }
    if(offsetof(VkVertexInputAttributeDescription, format) != 8) { return false }
    if(offsetof(VkVertexInputAttributeDescription, offset) != 12) { return false }
    if(offsetof(VkPipelineDynamicStateCreateInfo, p_next) != 8) { return false }
    if(offsetof(VkPipelineDynamicStateCreateInfo, dynamic_state_count) != 20) { return false }
    if(offsetof(VkPipelineDynamicStateCreateInfo, p_dynamic_states) != 24) { return false }
    return true
}

func rect_image_barrier(ctx : &VkRectContext, cmd : *mut void, image : *mut void,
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

func rect_device_functions_ok(fns : &VkDeviceFunctions) : bool {
    return fns.destroy_device != null && fns.get_device_queue != null &&
           fns.device_wait_idle != null && fns.create_image != null &&
           fns.destroy_image != null && fns.get_image_memory_requirements != null &&
           fns.allocate_memory != null && fns.free_memory != null &&
           fns.bind_image_memory != null && fns.create_image_view != null &&
           fns.destroy_image_view != null && fns.create_render_pass != null &&
           fns.destroy_render_pass != null && fns.create_framebuffer != null &&
           fns.destroy_framebuffer != null && fns.create_command_pool != null &&
           fns.destroy_command_pool != null && fns.allocate_command_buffers != null &&
           fns.begin_command_buffer != null && fns.end_command_buffer != null &&
           fns.cmd_pipeline_barrier != null && fns.cmd_begin_render_pass != null &&
           fns.cmd_end_render_pass != null && fns.cmd_copy_image_to_buffer != null &&
           fns.create_buffer != null && fns.destroy_buffer != null &&
           fns.get_buffer_memory_requirements != null && fns.bind_buffer_memory != null &&
           fns.create_fence != null && fns.destroy_fence != null &&
           fns.queue_submit != null && fns.wait_for_fences != null &&
           fns.map_memory != null && fns.unmap_memory != null &&
           fns.flush_mapped_memory_ranges != null &&
           fns.invalidate_mapped_memory_ranges != null &&
           fns.create_shader_module != null && fns.destroy_shader_module != null &&
           fns.create_pipeline_layout != null && fns.destroy_pipeline_layout != null &&
           fns.create_graphics_pipelines != null && fns.destroy_pipeline != null &&
           fns.cmd_bind_pipeline != null && fns.cmd_push_constants != null &&
           fns.cmd_bind_vertex_buffers != null && fns.cmd_bind_index_buffer != null &&
           fns.cmd_draw_indexed != null && fns.cmd_set_scissor != null
}

// Create a host-visible buffer and bind memory. Returns 0 on success or a
// positive stage code (1=create, 2=requirements/type, 3=allocate, 4=bind).
func rect_make_buffer(ctx : &VkRectContext,
                      memory : &VkPhysicalDeviceMemoryProperties,
                      size : u64, usage : VkFlags,
                      out_buffer : *mut *mut void,
                      out_memory : *mut *mut void) : i32 {
    var info = zeroed<VkBufferCreateInfo>()
    info.s_type = VkStructureType.BufferCreateInfo
    info.size = size
    info.usage = usage
    info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
    var result = unsafe(ctx.fns.create_buffer(ctx.device, &raw mut info, null, out_buffer))
    if(result != VkResult.Success || unsafe(out_buffer[0]) == null) { return 1i32 }
    var req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.fns.get_buffer_memory_requirements(ctx.device, unsafe(out_buffer[0]),
                                                    &raw mut req) }
    if(req.size == 0u64) { return 2i32 }
    var alloc = zeroed<VkMemoryAllocateInfo>()
    alloc.s_type = VkStructureType.MemoryAllocateInfo
    alloc.allocation_size = req.size
    var mem_type = vulkan_memory_type(memory, req.memory_type_bits,
                                      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                      VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
    if(mem_type < 0i32) {
        mem_type = vulkan_memory_type(memory, req.memory_type_bits,
                                      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
    }
    if(mem_type < 0i32) { return 2i32 }
    alloc.memory_type_index = mem_type as u32
    result = unsafe(ctx.fns.allocate_memory(ctx.device, &raw mut alloc, null, out_memory))
    if(result != VkResult.Success || unsafe(out_memory[0]) == null) { return 3i32 }
    result = unsafe(ctx.fns.bind_buffer_memory(ctx.device, unsafe(out_buffer[0]),
                                               unsafe(out_memory[0]), 0u64))
    if(result != VkResult.Success) { return 4i32 }
    return 0i32
}

// ── real solid-rectangle batch draw + readback ──────────────────────────────

// Real solid-rectangle batch draw + readback.
//
// `rects` are logical-coordinate rectangles; `desc.scale` (1x/2x) multiplies
// them into device pixels. `desc.clip`, when set, is device-space and becomes
// an integer vkCmdSetScissor rectangle. The target is an offscreen RGBA8/BGRA8
// image; `pixels` receives the tightly packed RGBA8 readback (BGRA8 is
// byte-swapped). On any typed failure the pixel buffer is empty.
//
// Blend convention: each rectangle's straight color is premultiplied by its
// alpha * opacity and the pipeline uses (ONE, ONE_MINUS_SRC_ALPHA), matching
// the CPU Rasterizer's source-over convention. Opaque, fully covered rectangles
// are byte-exact against the CPU; alpha rectangles are expected within one
// UNORM step because the CPU uses integer div-255 while the GPU blends in
// floating point.
public func rect_batch_draw(desc : &GpuRectBatchDesc, rects : &[GpuRect]) : GpuRectBatch {
    var started = std::chrono::Instant.now()
    var out = GpuRectBatch.empty()

    var required64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32) {
        rect_fail(&mut out, GpuRectStatus.InvalidArgument,
                  "width and height must be non-zero", &started)
        return out
    }
    if(required64 > 0xFFFFFFFFu64) {
        rect_fail(&mut out, GpuRectStatus.Overflow,
                  "target byte count exceeds the 32-bit result bound", &started)
        return out
    }
    if(desc.width > RECT_MAX_DIMENSION || desc.height > RECT_MAX_DIMENSION) {
        rect_fail(&mut out, GpuRectStatus.InvalidArgument,
                  "target exceeds the supported 16384x16384 bound", &started)
        return out
    }
    if(rects.size() > (GPU_RECT_MAX_COUNT as usize)) {
        rect_fail(&mut out, GpuRectStatus.CountTooLarge,
                  "rectangle count exceeds GPU_RECT_MAX_COUNT", &started)
        return out
    }

    var required = required64 as u32
    out.bytes = required
    out.rect_count = rects.size() as u32
    out.scale = desc.scale
    out.vertex_shader_bytes = SPIRV_RECT_VERT_BYTES
    out.fragment_shader_bytes = SPIRV_RECT_FRAG_BYTES
    out.vertex_shader_hash = SPIRV_RECT_VERT_FNV1A
    out.fragment_shader_hash = SPIRV_RECT_FRAG_FNV1A
    out.pipeline_layout_push_bytes = RECT_PUSH_BYTES
    out.vertex_stride = RECT_VERTEX_STRIDE
    out.pixels.resize(required64 as usize)

    var scale = desc.scale
    if(!rect_is_finite(scale) || scale <= 0.0f) { scale = 1.0f }
    var kept = rect_count_kept(rects, scale)
    out.rects_submitted = kept
    out.rects_skipped = (rects.size() as u32) - kept
    var index_count = kept * 6u32
    out.index_count = index_count
    out.vertex_count = kept * 4u32

    if(!vulkan_probe_layout_ok() || !vulkan_offscreen_layout_ok() ||
       !vulkan_rect_layout_ok()) {
        rect_fail(&mut out, GpuRectStatus.InternalError,
                  "Vulkan ABI layout mismatch", &started)
        return out
    }
    if(!vulkan_dyn_supported()) {
        rect_fail(&mut out, GpuRectStatus.UnsupportedPlatform,
                  "dlopen is unavailable on this platform", &started)
        return out
    }

    var requested_loader = desc.loader_path.size() > 0u
    var opened = open_vulkan_loader(desc.loader_path.to_view())
    if(opened.is_err()) {
        var Err(load_err) = opened else return out
        rect_apply_load_error(&mut out, &load_err, requested_loader, &started)
        return out
    }
    var Ok(loader) = opened else return out
    if(loader.get_device_proc == null) {
        rect_fail(&mut out, GpuRectStatus.LoaderUnavailable,
                  "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr",
                  &started)
        return out
    }

    var created = vk_create_instance(&loader, "Chemical UI rect batch\0" as *char, null, 0u32)
    var instance_guard = VkInstanceGuard { instance : created.instance, destroy : created.destroy }
    if(!created.attempted) {
        rect_fail(&mut out, GpuRectStatus.LoaderUnavailable,
                  "Vulkan loader is missing vkCreateInstance", &started)
        return out
    }
    if(created.result != 0i32 || created.instance == null) {
        var msg = rect_vk_message("vkCreateInstance failed", created.result)
        rect_fail(&mut out, GpuRectStatus.InstanceFailed, msg.to_view(), &started)
        return out
    }
    var instance = instance_guard.instance
    var destroy_instance = created.destroy

    var enumerate_raw = instance_proc_or_null(&loader, instance, "vkEnumeratePhysicalDevices\0" as *char)
    var props_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceProperties\0" as *char)
    var queues_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceQueueFamilyProperties\0" as *char)
    var memory_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceMemoryProperties\0" as *char)
    var format_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceFormatProperties\0" as *char)
    var create_device_raw = instance_proc_or_null(&loader, instance, "vkCreateDevice\0" as *char)
    if(enumerate_raw == null || props_raw == null || queues_raw == null ||
       memory_raw == null || format_raw == null || create_device_raw == null ||
       destroy_instance == null) {
        rect_fail(&mut out, GpuRectStatus.InstanceFailed,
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
    var result = unsafe(enumerate_devices(instance, &raw mut physical_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = rect_vk_message("vkEnumeratePhysicalDevices(count) failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(physical_count == 0u32) {
        rect_fail(&mut out, GpuRectStatus.NoDevice,
                  "Vulkan loader/instance present but no physical device was enumerated",
                  &started)
        return out
    }
    if(physical_count > VK_PROBE_MAX_PHYSICAL_DEVICES) {
        physical_count = VK_PROBE_MAX_PHYSICAL_DEVICES
    }
    var physical = zeroed<[16]*mut void>()
    result = unsafe(enumerate_devices(instance, &raw mut physical_count, &raw mut physical[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = rect_vk_message("vkEnumeratePhysicalDevices(devices) failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }

    var selection = vulkan_select_physical_device(&raw mut physical[0], physical_count,
                                                  get_props, get_queues, get_memory,
                                                  rect_selection_code(desc.selection),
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
        rect_fail(&mut out, GpuRectStatus.NoDevice, why.to_view(), &started)
        return out
    }
    out.device_index = selection.index
    out.device_name = c_string(&raw mut selection.properties.device_name[0])
    out.software = selection.software
    out.graphics_queue_family = selection.graphics_family
    out.graphics_queues = selection.graphics_queues
    out.queue_family_count = selection.queue_count

    // Format: explicit RGBA8/BGRA8, otherwise RGBA8 then BGRA8.
    var image_format : u32 = VK_FORMAT_R8G8B8A8_UNORM
    var format_explicit = false
    if(desc.format == GpuPipelineFormat.Bgra8Unorm) {
        image_format = VK_FORMAT_B8G8R8A8_UNORM
        format_explicit = true
    } else if(desc.format == GpuPipelineFormat.Rgba8Unorm) {
        image_format = VK_FORMAT_R8G8B8A8_UNORM
        format_explicit = true
    }
    var format_props = zeroed<VkFormatProperties>()
    unsafe { get_format(selection.chosen, image_format, &raw mut format_props) }
    if(!vulkan_format_supported(&format_props) && !format_explicit) {
        image_format = VK_FORMAT_B8G8R8A8_UNORM
        format_props = zeroed<VkFormatProperties>()
        unsafe { get_format(selection.chosen, image_format, &raw mut format_props) }
    }
    if(!vulkan_format_supported(&format_props)) {
        rect_fail(&mut out, GpuRectStatus.UnsupportedPlatform,
            "physical device does not support the requested RGBA8/BGRA8 color-attachment + transfer-src format",
            &started)
        return out
    }

    var queue_priority : float = 1.0f
    var queue_info = zeroed<VkDeviceQueueCreateInfo>()
    queue_info.s_type = VkStructureType.DeviceQueueCreateInfo
    queue_info.queue_family_index = selection.graphics_family
    queue_info.queue_count = 1u32
    queue_info.p_queue_priorities = &raw mut queue_priority
    var device_info = zeroed<VkDeviceCreateInfo>()
    device_info.s_type = VkStructureType.DeviceCreateInfo
    device_info.queue_create_info_count = 1u32
    device_info.p_queue_create_infos = &raw mut queue_info
    var device : *mut void = null
    result = unsafe(create_device(selection.chosen, &raw mut device_info, null,
                                  &raw mut device))
    if(result != VkResult.Success || device == null) {
        var msg = rect_vk_message("vkCreateDevice failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.DeviceFailed, msg.to_view(), &started)
        return out
    }

    var ctx = zeroed:unsafe<VkRectContext>()
    ctx.device = device
    vk_load_device_functions(&mut ctx.fns, &loader, device, instance)
    if(!rect_device_functions_ok(&ctx.fns)) {
        rect_fail(&mut out, GpuRectStatus.InternalError,
                  "logical device is missing required device-level entry points",
                  &started)
        return out
    }

    var queue : *mut void = null
    unsafe { ctx.fns.get_device_queue(device, selection.graphics_family, 0u32, &raw mut queue) }
    if(queue == null) {
        rect_fail(&mut out, GpuRectStatus.QueueFailed,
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
    image_info.usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT |
                       VK_IMAGE_USAGE_TRANSFER_SRC_BIT
    image_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
    image_info.initial_layout = VK_IMAGE_LAYOUT_UNDEFINED
    result = unsafe(ctx.fns.create_image(device, &raw mut image_info, null,
                                         &raw mut ctx.image))
    if(result != VkResult.Success || ctx.image == null) {
        var msg = rect_vk_message("vkCreateImage failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.ImageFailed, msg.to_view(), &started)
        return out
    }
    var image_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.fns.get_image_memory_requirements(device, ctx.image,
                                                   &raw mut image_req) }
    var image_type = vulkan_memory_type(&selection.memory, image_req.memory_type_bits,
                                        VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
    if(image_type < 0i32) {
        rect_fail(&mut out, GpuRectStatus.MemoryFailed,
                  "no DEVICE_LOCAL memory type satisfies the image requirements",
                  &started)
        return out
    }
    out.memory_type_index = image_type as u32
    var alloc_info = zeroed<VkMemoryAllocateInfo>()
    alloc_info.s_type = VkStructureType.MemoryAllocateInfo
    alloc_info.allocation_size = image_req.size
    alloc_info.memory_type_index = image_type as u32
    result = unsafe(ctx.fns.allocate_memory(device, &raw mut alloc_info, null,
                                            &raw mut ctx.image_memory))
    if(result != VkResult.Success || ctx.image_memory == null) {
        var msg = rect_vk_message("vkAllocateMemory(image) failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.fns.bind_image_memory(device, ctx.image, ctx.image_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = rect_vk_message("vkBindImageMemory failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }

    var view_info = zeroed<VkImageViewCreateInfo>()
    view_info.s_type = VkStructureType.ImageViewCreateInfo
    view_info.image = ctx.image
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
    result = unsafe(ctx.fns.create_image_view(device, &raw mut view_info, null,
                                             &raw mut ctx.view))
    if(result != VkResult.Success || ctx.view == null) {
        var msg = rect_vk_message("vkCreateImageView failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.ImageFailed, msg.to_view(), &started)
        return out
    }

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
    result = unsafe(ctx.fns.create_render_pass(device, &raw mut pass_info, null,
                                              &raw mut ctx.render_pass))
    if(result != VkResult.Success || ctx.render_pass == null) {
        var msg = rect_vk_message("vkCreateRenderPass failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.RenderPassFailed, msg.to_view(), &started)
        return out
    }

    // Shader modules, pipeline layout and the rect graphics pipeline. An empty
    // batch still clears and reads back, so it skips pipeline creation.
    if(kept > 0u32) {
        var bad_spirv_word : u32 = 0xdeadbeefu32
        var sm_info = zeroed<VkShaderModuleCreateInfo>()
        sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
        sm_info.code_size = SPIRV_RECT_VERT_BYTES as usize
        sm_info.p_code = &raw SPIRV_RECT_VERT_WORDS[0]
        if(desc.inject_bad_shader) {
            sm_info.code_size = 4u
            sm_info.p_code = &raw mut bad_spirv_word
        }
        result = unsafe(ctx.fns.create_shader_module(device, &raw mut sm_info, null,
                                                    &raw mut ctx.vert_module))
        if(result != VkResult.Success || ctx.vert_module == null) {
            var msg = rect_vk_message("vkCreateShaderModule(vertex) rejected the SPIR-V",
                                      result as i32)
            rect_fail(&mut out, GpuRectStatus.ShaderModuleFailed, msg.to_view(), &started)
            return out
        }
        if(desc.inject_bad_shader) {
            rect_fail(&mut out, GpuRectStatus.ShaderInvalid,
                      "injected invalid SPIR-V was unexpectedly accepted by the driver",
                      &started)
            return out
        }
        sm_info = zeroed<VkShaderModuleCreateInfo>()
        sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
        sm_info.code_size = SPIRV_RECT_FRAG_BYTES as usize
        sm_info.p_code = &raw SPIRV_RECT_FRAG_WORDS[0]
        result = unsafe(ctx.fns.create_shader_module(device, &raw mut sm_info, null,
                                                    &raw mut ctx.frag_module))
        if(result != VkResult.Success || ctx.frag_module == null) {
            var msg = rect_vk_message("vkCreateShaderModule(fragment) rejected the SPIR-V",
                                      result as i32)
            rect_fail(&mut out, GpuRectStatus.ShaderModuleFailed, msg.to_view(), &started)
            return out
        }

        var push_range = zeroed<VkPushConstantRange>()
        push_range.stage_flags = VK_SHADER_STAGE_VERTEX_BIT
        push_range.offset = 0u32
        push_range.size = RECT_PUSH_BYTES
        var layout_info = zeroed<VkPipelineLayoutCreateInfo>()
        layout_info.s_type = VkStructureType.PipelineLayoutCreateInfo
        layout_info.push_constant_range_count = 1u32
        layout_info.p_push_constant_ranges = &raw mut push_range
        result = unsafe(ctx.fns.create_pipeline_layout(device, &raw mut layout_info, null,
                                                      &raw mut ctx.pipeline_layout))
        if(result != VkResult.Success || ctx.pipeline_layout == null) {
            var msg = rect_vk_message("vkCreatePipelineLayout failed", result as i32)
            rect_fail(&mut out, GpuRectStatus.PipelineLayoutFailed, msg.to_view(), &started)
            return out
        }

        var stages = zeroed<[2]VkPipelineShaderStageCreateInfo>()
        stages[0].s_type = VkStructureType.PipelineShaderStageCreateInfo
        stages[0].stage = VK_SHADER_STAGE_VERTEX_BIT
        stages[0].module = ctx.vert_module
        stages[0].p_name = "main\0" as *char
        stages[1].s_type = VkStructureType.PipelineShaderStageCreateInfo
        stages[1].stage = VK_SHADER_STAGE_FRAGMENT_BIT
        stages[1].module = ctx.frag_module
        stages[1].p_name = "main\0" as *char

        var binding = zeroed<VkVertexInputBindingDescription>()
        binding.binding = 0u32
        binding.stride = RECT_VERTEX_STRIDE
        binding.input_rate = VK_VERTEX_INPUT_RATE_VERTEX
        var attributes = zeroed<[2]VkVertexInputAttributeDescription>()
        attributes[0].location = 0u32
        attributes[0].binding = 0u32
        attributes[0].format = VK_FORMAT_R32G32_SFLOAT
        attributes[0].offset = 0u32
        attributes[1].location = 1u32
        attributes[1].binding = 0u32
        attributes[1].format = VK_FORMAT_R32G32B32A32_SFLOAT
        attributes[1].offset = 8u32
        var vertex_input = zeroed<VkPipelineVertexInputStateCreateInfo>()
        vertex_input.s_type = VkStructureType.PipelineVertexInputStateCreateInfo
        vertex_input.vertex_binding_description_count = 1u32
        vertex_input.p_vertex_binding_descriptions = &raw mut binding as *void
        vertex_input.vertex_attribute_description_count = 2u32
        vertex_input.p_vertex_attribute_descriptions = &raw mut attributes[0] as *void

        var input_assembly = zeroed<VkPipelineInputAssemblyStateCreateInfo>()
        input_assembly.s_type = VkStructureType.PipelineInputAssemblyStateCreateInfo
        input_assembly.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
        if(desc.inject_bad_pipeline) { input_assembly.topology = 0xFFFFFFFFu32 }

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
        blend_attachment.blend_enable = VK_TRUE
        blend_attachment.src_color_blend_factor = VK_BLEND_FACTOR_ONE
        blend_attachment.dst_color_blend_factor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
        blend_attachment.color_blend_op = VK_BLEND_OP_ADD
        blend_attachment.src_alpha_blend_factor = VK_BLEND_FACTOR_ONE
        blend_attachment.dst_alpha_blend_factor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
        blend_attachment.alpha_blend_op = VK_BLEND_OP_ADD
        blend_attachment.color_write_mask = VK_COLOR_COMPONENT_R_BIT |
                                            VK_COLOR_COMPONENT_G_BIT |
                                            VK_COLOR_COMPONENT_B_BIT |
                                            VK_COLOR_COMPONENT_A_BIT
        var blend_state = zeroed<VkPipelineColorBlendStateCreateInfo>()
        blend_state.s_type = VkStructureType.PipelineColorBlendStateCreateInfo
        blend_state.attachment_count = 1u32
        blend_state.p_attachments = &raw mut blend_attachment

        var dynamic_state = VK_DYNAMIC_STATE_SCISSOR
        var dynamic_state_info = zeroed<VkPipelineDynamicStateCreateInfo>()
        dynamic_state_info.s_type = VkStructureType.PipelineDynamicStateCreateInfo
        dynamic_state_info.dynamic_state_count = 1u32
        dynamic_state_info.p_dynamic_states = &raw mut dynamic_state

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
        pipeline_info.p_dynamic_state = &raw mut dynamic_state_info as *void
        pipeline_info.layout = ctx.pipeline_layout
        pipeline_info.render_pass = ctx.render_pass
        pipeline_info.subpass = 0u32
        pipeline_info.base_pipeline_handle = null
        pipeline_info.base_pipeline_index = -1i32
        result = unsafe(ctx.fns.create_graphics_pipelines(device, null, 1u32,
                                                          &raw mut pipeline_info, null,
                                                          &raw mut ctx.pipeline))
        if(result != VkResult.Success || ctx.pipeline == null) {
            var msg = rect_vk_message("vkCreateGraphicsPipelines failed", result as i32)
            rect_fail(&mut out, GpuRectStatus.PipelineFailed, msg.to_view(), &started)
            return out
        }
        if(desc.inject_bad_pipeline) {
            rect_fail(&mut out, GpuRectStatus.PipelineFailed,
                      "injected invalid pipeline was unexpectedly accepted by the driver",
                      &started)
            return out
        }
    }

    var fb_info = zeroed<VkFramebufferCreateInfo>()
    fb_info.s_type = VkStructureType.FramebufferCreateInfo
    fb_info.render_pass = ctx.render_pass
    fb_info.attachment_count = 1u32
    fb_info.p_attachments = &raw mut ctx.view
    fb_info.width = desc.width
    fb_info.height = desc.height
    fb_info.layers = 1u32
    result = unsafe(ctx.fns.create_framebuffer(device, &raw mut fb_info, null,
                                              &raw mut ctx.framebuffer))
    if(result != VkResult.Success || ctx.framebuffer == null) {
        var msg = rect_vk_message("vkCreateFramebuffer failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.FramebufferFailed, msg.to_view(), &started)
        return out
    }

    var pool_info = zeroed<VkCommandPoolCreateInfo>()
    pool_info.s_type = VkStructureType.CommandPoolCreateInfo
    pool_info.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT
    pool_info.queue_family_index = selection.graphics_family
    result = unsafe(ctx.fns.create_command_pool(device, &raw mut pool_info, null,
                                               &raw mut ctx.pool))
    if(result != VkResult.Success || ctx.pool == null) {
        var msg = rect_vk_message("vkCreateCommandPool failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.CommandFailed, msg.to_view(), &started)
        return out
    }
    var cmd_alloc = zeroed<VkCommandBufferAllocateInfo>()
    cmd_alloc.s_type = VkStructureType.CommandBufferAllocateInfo
    cmd_alloc.command_pool = ctx.pool
    cmd_alloc.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY
    cmd_alloc.command_buffer_count = 1u32
    result = unsafe(ctx.fns.allocate_command_buffers(device, &raw mut cmd_alloc,
                                                    &raw mut ctx.cmd))
    if(result != VkResult.Success || ctx.cmd == null) {
        var msg = rect_vk_message("vkAllocateCommandBuffers failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    if(kept > 0u32) {
        if(desc.inject_bad_vertex_buffer) {
            rect_fail(&mut out, GpuRectStatus.VertexBufferFailed,
                      "injected vertex buffer failure", &started)
            return out
        }
        if(desc.inject_bad_index_buffer) {
            rect_fail(&mut out, GpuRectStatus.IndexBufferFailed,
                      "injected index buffer failure", &started)
            return out
        }
        var vertex_bytes = (kept as u64) * 4u64 * RECT_VERTEX_STRIDE as u64
        var index_bytes = (kept as u64) * 6u64 * 4u64
        var buf_status = rect_make_buffer(&ctx, &selection.memory, vertex_bytes,
                                          VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
                                          &raw mut ctx.vertex_buffer,
                                          &raw mut ctx.vertex_memory)
        if(buf_status != 0i32) {
            var msg = string("vkBindBufferMemory(vertex) failed")
            if(buf_status == 1i32) {
                msg = string("vkCreateBuffer(vertex) failed")
            } else if(buf_status == 2i32) {
                msg = string("no HOST_VISIBLE memory type for the vertex buffer")
            } else if(buf_status == 3i32) {
                msg = string("vkAllocateMemory(vertex) failed")
            }
            rect_fail(&mut out, GpuRectStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        buf_status = rect_make_buffer(&ctx, &selection.memory, index_bytes,
                                      VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
                                      &raw mut ctx.index_buffer,
                                      &raw mut ctx.index_memory)
        if(buf_status != 0i32) {
            var msg = string("vkBindBufferMemory(index) failed")
            if(buf_status == 1i32) {
                msg = string("vkCreateBuffer(index) failed")
            } else if(buf_status == 2i32) {
                msg = string("no HOST_VISIBLE memory type for the index buffer")
            } else if(buf_status == 3i32) {
                msg = string("vkAllocateMemory(index) failed")
            }
            rect_fail(&mut out, GpuRectStatus.IndexBufferFailed, msg.to_view(), &started)
            return out
        }

        var mapped : *mut void = null
        result = unsafe(ctx.fns.map_memory(device, ctx.vertex_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = rect_vk_message("vkMapMemory(vertex) failed", result as i32)
            rect_fail(&mut out, GpuRectStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        var vertex_write = mapped as *mut float
        var written : u32 = 0u32
        var source : u32 = 0u32
        while(source < (rects.size() as u32)) {
            var r = unsafe(rects.data()[source as usize])
            if(rect_kept(r, scale)) {
                var a = rect_color_channel(r.color.a) * rect_clamp_unit(r.opacity)
                var x0 = r.rect.x * scale
                var y0 = r.rect.y * scale
                var x1 = (r.rect.x + r.rect.w) * scale
                var y1 = (r.rect.y + r.rect.h) * scale
                var sr = rect_color_channel(r.color.r) * a
                var sg = rect_color_channel(r.color.g) * a
                var sb = rect_color_channel(r.color.b) * a
                var base : size_t = (written as size_t) * 24u
                unsafe {
                    vertex_write[base + 0u] = x0
                    vertex_write[base + 1u] = y0
                    vertex_write[base + 2u] = sr
                    vertex_write[base + 3u] = sg
                    vertex_write[base + 4u] = sb
                    vertex_write[base + 5u] = a
                    vertex_write[base + 6u] = x1
                    vertex_write[base + 7u] = y0
                    vertex_write[base + 8u] = sr
                    vertex_write[base + 9u] = sg
                    vertex_write[base + 10u] = sb
                    vertex_write[base + 11u] = a
                    vertex_write[base + 12u] = x1
                    vertex_write[base + 13u] = y1
                    vertex_write[base + 14u] = sr
                    vertex_write[base + 15u] = sg
                    vertex_write[base + 16u] = sb
                    vertex_write[base + 17u] = a
                    vertex_write[base + 18u] = x0
                    vertex_write[base + 19u] = y1
                    vertex_write[base + 20u] = sr
                    vertex_write[base + 21u] = sg
                    vertex_write[base + 22u] = sb
                    vertex_write[base + 23u] = a
                }
                written = written + 1u32
            }
            source = source + 1u32
        }
        var range = zeroed<VkMappedMemoryRange>()
        range.s_type = VkStructureType.MappedMemoryRange
        range.memory = ctx.vertex_memory
        range.offset = 0u64
        range.size = VK_WHOLE_SIZE
        unsafe { var _flush_vertex = ctx.fns.flush_mapped_memory_ranges(device, 1u32, &raw mut range) }
        unsafe { ctx.fns.unmap_memory(device, ctx.vertex_memory) }

        result = unsafe(ctx.fns.map_memory(device, ctx.index_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = rect_vk_message("vkMapMemory(index) failed", result as i32)
            rect_fail(&mut out, GpuRectStatus.IndexBufferFailed, msg.to_view(), &started)
            return out
        }
        var index_write = mapped as *mut u32
        var j : u32 = 0u32
        while(j < kept) {
            var base = j * 4u32
            var o : size_t = (j as size_t) * 6u
            unsafe {
                index_write[o + 0u] = base + 0u32
                index_write[o + 1u] = base + 1u32
                index_write[o + 2u] = base + 2u32
                index_write[o + 3u] = base + 2u32
                index_write[o + 4u] = base + 3u32
                index_write[o + 5u] = base + 0u32
            }
            j = j + 1u32
        }
        range = zeroed<VkMappedMemoryRange>()
        range.s_type = VkStructureType.MappedMemoryRange
        range.memory = ctx.index_memory
        range.offset = 0u64
        range.size = VK_WHOLE_SIZE
        unsafe { var _flush_index = ctx.fns.flush_mapped_memory_ranges(device, 1u32, &raw mut range) }
        unsafe { ctx.fns.unmap_memory(device, ctx.index_memory) }
    }

    var readback_info = zeroed<VkBufferCreateInfo>()
    readback_info.s_type = VkStructureType.BufferCreateInfo
    readback_info.size = required as u64
    readback_info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT
    readback_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
    result = unsafe(ctx.fns.create_buffer(device, &raw mut readback_info, null,
                                         &raw mut ctx.readback_buffer))
    if(result != VkResult.Success || ctx.readback_buffer == null) {
        var msg = rect_vk_message("vkCreateBuffer(readback) failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    var readback_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.fns.get_buffer_memory_requirements(device, ctx.readback_buffer,
                                                    &raw mut readback_req) }
    var readback_type = vulkan_memory_type(&selection.memory, readback_req.memory_type_bits,
                                           VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                           VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
    if(readback_type < 0i32) {
        readback_type = vulkan_memory_type(&selection.memory, readback_req.memory_type_bits,
                                           VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
    }
    if(readback_type < 0i32) {
        rect_fail(&mut out, GpuRectStatus.MemoryFailed,
                  "no HOST_VISIBLE memory type satisfies the readback buffer requirements",
                  &started)
        return out
    }
    var readback_alloc = zeroed<VkMemoryAllocateInfo>()
    readback_alloc.s_type = VkStructureType.MemoryAllocateInfo
    readback_alloc.allocation_size = readback_req.size
    readback_alloc.memory_type_index = readback_type as u32
    result = unsafe(ctx.fns.allocate_memory(device, &raw mut readback_alloc, null,
                                            &raw mut ctx.readback_memory))
    if(result != VkResult.Success || ctx.readback_memory == null) {
        var msg = rect_vk_message("vkAllocateMemory(readback) failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.fns.bind_buffer_memory(device, ctx.readback_buffer,
                                              ctx.readback_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = rect_vk_message("vkBindBufferMemory(readback) failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }

    var begin_info = zeroed<VkCommandBufferBeginInfo>()
    begin_info.s_type = VkStructureType.CommandBufferBeginInfo
    begin_info.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
    result = unsafe(ctx.fns.begin_command_buffer(ctx.cmd, &raw mut begin_info))
    if(result != VkResult.Success) {
        var msg = rect_vk_message("vkBeginCommandBuffer failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.CommandFailed, msg.to_view(), &started)
        return out
    }
    rect_image_barrier(&ctx, ctx.cmd, ctx.image,
                       VK_IMAGE_LAYOUT_UNDEFINED,
                       VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                       VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                       VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                       0u32,
                       VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT)

    var clear_value = zeroed<VkClearValue>()
    unsafe {
        clear_value.color.float32[0] = rect_color_channel(desc.clear.r)
        clear_value.color.float32[1] = rect_color_channel(desc.clear.g)
        clear_value.color.float32[2] = rect_color_channel(desc.clear.b)
        clear_value.color.float32[3] = rect_color_channel(desc.clear.a)
    }
    var pass_begin = zeroed<VkRenderPassBeginInfo>()
    pass_begin.s_type = VkStructureType.RenderPassBeginInfo
    pass_begin.render_pass = ctx.render_pass
    pass_begin.framebuffer = ctx.framebuffer
    pass_begin.render_area.offset.x = 0i32
    pass_begin.render_area.offset.y = 0i32
    pass_begin.render_area.extent.width = desc.width
    pass_begin.render_area.extent.height = desc.height
    pass_begin.clear_value_count = 1u32
    pass_begin.p_clear_values = &raw mut clear_value
    unsafe {
        ctx.fns.cmd_begin_render_pass(ctx.cmd, &raw mut pass_begin, VK_SUBPASS_CONTENTS_INLINE)
    }

    if(kept > 0u32 && index_count > 0u32) {
        var cx0 = 0i32
        var cy0 = 0i32
        var cx1 = desc.width as i32
        var cy1 = desc.height as i32
        if(desc.has_clip) {
            cx0 = rect_floor(desc.clip.x)
            cy0 = rect_floor(desc.clip.y)
            cx1 = rect_ceil(desc.clip.x2())
            cy1 = rect_ceil(desc.clip.y2())
        }
        if(cx0 < 0i32) { cx0 = 0i32 }
        if(cy0 < 0i32) { cy0 = 0i32 }
        if(cx1 > (desc.width as i32)) { cx1 = desc.width as i32 }
        if(cy1 > (desc.height as i32)) { cy1 = desc.height as i32 }
        out.clip_x0 = cx0
        out.clip_y0 = cy0
        out.clip_x1 = cx1
        out.clip_y1 = cy1
        out.clip_applied = desc.has_clip
        if(cx1 > cx0 && cy1 > cy0) {
            var draw_scissor = zeroed<VkRect2D>()
            draw_scissor.offset.x = cx0
            draw_scissor.offset.y = cy0
            draw_scissor.extent.width = (cx1 - cx0) as u32
            draw_scissor.extent.height = (cy1 - cy0) as u32
            var vertex_offset : u64 = 0u64
            var target_push = zeroed<[4]float>()
            target_push[0] = desc.width as float
            target_push[1] = desc.height as float
            target_push[2] = 0.0f
            target_push[3] = 0.0f
            unsafe {
                ctx.fns.cmd_bind_pipeline(ctx.cmd, VK_PIPELINE_BIND_POINT_GRAPHICS,
                                          ctx.pipeline)
                ctx.fns.cmd_set_scissor(ctx.cmd, 0u32, 1u32, &raw mut draw_scissor)
                ctx.fns.cmd_bind_vertex_buffers(ctx.cmd, 0u32, 1u32,
                                                &raw mut ctx.vertex_buffer,
                                                &raw mut vertex_offset)
                ctx.fns.cmd_bind_index_buffer(ctx.cmd, ctx.index_buffer, 0u64,
                                              VK_INDEX_TYPE_UINT32)
                ctx.fns.cmd_push_constants(ctx.cmd, ctx.pipeline_layout,
                                           VK_SHADER_STAGE_VERTEX_BIT, 0u32,
                                           RECT_PUSH_BYTES, &raw mut target_push[0])
            }
            if(desc.inject_bad_draw) {
                out.draw_calls = 0u32
            } else {
                unsafe {
                    ctx.fns.cmd_draw_indexed(ctx.cmd, index_count, 1u32, 0u32, 0i32, 0u32)
                }
                out.draw_calls = 1u32
            }
        }
    }
    unsafe { ctx.fns.cmd_end_render_pass(ctx.cmd) }

    if(desc.inject_bad_draw) {
        unsafe { var _ = ctx.fns.end_command_buffer(ctx.cmd) }
        rect_fail(&mut out, GpuRectStatus.DrawFailed,
                  "injected draw did not record any vertices", &started)
        return out
    }

    rect_image_barrier(&ctx, ctx.cmd, ctx.image,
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
        ctx.fns.cmd_copy_image_to_buffer(ctx.cmd, ctx.image,
                                         VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                         ctx.readback_buffer, 1u32, &raw mut region)
    }
    result = unsafe(ctx.fns.end_command_buffer(ctx.cmd))
    if(result != VkResult.Success) {
        var msg = rect_vk_message("vkEndCommandBuffer failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    var fence_info = zeroed<VkFenceCreateInfo>()
    fence_info.s_type = VkStructureType.FenceCreateInfo
    result = unsafe(ctx.fns.create_fence(device, &raw mut fence_info, null,
                                        &raw mut ctx.fence))
    if(result != VkResult.Success || ctx.fence == null) {
        var msg = rect_vk_message("vkCreateFence failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.FenceFailed, msg.to_view(), &started)
        return out
    }

    out.init_micros = rect_elapsed_micros(&started)
    var draw_started = std::chrono::Instant.now()
    var submit = zeroed<VkSubmitInfo>()
    submit.s_type = VkStructureType.SubmitInfo
    submit.command_buffer_count = 1u32
    submit.p_command_buffers = &raw mut ctx.cmd
    result = unsafe(ctx.fns.queue_submit(queue, 1u32, &raw mut submit, ctx.fence))
    if(result != VkResult.Success) {
        var msg = rect_vk_message("vkQueueSubmit failed", result as i32)
        if(vulkan_result_is_device_lost(result)) {
            rect_fail(&mut out, GpuRectStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            rect_fail(&mut out, GpuRectStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            rect_fail(&mut out, GpuRectStatus.SubmitFailed, msg.to_view(), &started)
        }
        return out
    }
    result = unsafe(ctx.fns.wait_for_fences(device, 1u32, &raw mut ctx.fence, VK_TRUE,
                                            RECT_FENCE_TIMEOUT_NS))
    if(result != VkResult.Success) {
        unsafe { var _ = ctx.fns.device_wait_idle(device) }
        var msg = rect_vk_message("vkWaitForFences failed or timed out (5s)", result as i32)
        if(vulkan_result_is_device_lost(result)) {
            rect_fail(&mut out, GpuRectStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            rect_fail(&mut out, GpuRectStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            rect_fail(&mut out, GpuRectStatus.FenceFailed, msg.to_view(), &started)
        }
        return out
    }
    out.draw_micros = rect_elapsed_micros(&draw_started)

    var readback_started = std::chrono::Instant.now()
    if(desc.inject_bad_readback) {
        rect_fail(&mut out, GpuRectStatus.ReadbackFailed,
                  "injected readback failure", &started)
        return out
    }
    var mapped_readback : *mut void = null
    result = unsafe(ctx.fns.map_memory(device, ctx.readback_memory, 0u64,
                                       VK_WHOLE_SIZE, 0u32, &raw mut mapped_readback))
    if(result != VkResult.Success || mapped_readback == null) {
        var msg = rect_vk_message("vkMapMemory(readback) failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.ReadbackFailed, msg.to_view(), &started)
        return out
    }
    ctx.mapped = mapped_readback
    ctx.mapped_memory = ctx.readback_memory
    var range = zeroed<VkMappedMemoryRange>()
    range.s_type = VkStructureType.MappedMemoryRange
    range.memory = ctx.readback_memory
    range.offset = 0u64
    range.size = VK_WHOLE_SIZE
    result = unsafe(ctx.fns.invalidate_mapped_memory_ranges(device, 1u32, &raw mut range))
    if(result != VkResult.Success) {
        var msg = rect_vk_message("vkInvalidateMappedMemoryRanges failed", result as i32)
        rect_fail(&mut out, GpuRectStatus.ReadbackFailed, msg.to_view(), &started)
        return out
    }

    var dst = out.pixels.data() as *mut u8
    var src = mapped_readback as *u8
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
        unsafe { var _ = memcpy(dst as *mut void, src as *void, required as usize) }
    }
    unsafe { ctx.fns.unmap_memory(device, ctx.readback_memory) }
    ctx.mapped = null
    ctx.mapped_memory = null
    out.readback_micros = rect_elapsed_micros(&readback_started)

    out.status = GpuRectStatus.Ok
    out.width = desc.width
    out.height = desc.height
    out.format = rect_format_enum(image_format)
    out.message = string()
    out.total_micros = rect_elapsed_micros(&started)
    return out
}

// Real capability check: draws a deterministic 2-rectangle batch at 16x16 on
// the requested device class. Availability of the rectangle primitive, not the
// UI renderer.
public func rect_batch_capabilities(selection : GpuPipelineSelection,
                                    allow_software : bool) : GpuRectBatch {
    var desc = GpuRectBatchDesc.make(16u32, 16u32)
    desc.selection = selection
    desc.allow_software = allow_software
    var batch = vector<GpuRect>()
    batch.push(GpuRect.make(Rect.new(0.0f, 0.0f, 8.0f, 16.0f),
                            Color.rgba(255u8, 0u8, 0u8, 255u8)))
    batch.push(GpuRect.make(Rect.new(8.0f, 0.0f, 8.0f, 16.0f),
                            Color.rgba(0u8, 255u8, 0u8, 255u8)))
    return rect_batch_draw(&desc, batch.as_span())
}

public func rect_batch_available(selection : GpuPipelineSelection,
                                 allow_software : bool) : bool {
    return rect_batch_capabilities(selection, allow_software).ok()
}

} // namespace ui_gpu

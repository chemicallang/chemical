// P3.11f real Vulkan solid-rectangle batch renderer.
//
// Additive to the P3.11a-e primitives. The caller supplies a batch of
// axis-aligned rectangles in logical coordinates, a 1x/2x device scale, an
// optional device-space clip rectangle, and a target extent. The shim builds a
// vertex buffer (4 vertices per rectangle: position + premultiplied RGBA) and
// an index buffer, draws them with vkCmdDrawIndexed through a committed-SPIR-V
// graphics pipeline, sets the clip with vkCmdSetScissor, and reads the rendered
// offscreen RGBA8/BGRA8 image back from the GPU.
//
// Every returned pixel comes from the Vulkan render target. There is no CPU
// fallback and no fabricated draw. This is still a rectangle primitive, not the
// UI display-list renderer: it does not rasterize rounded rects, borders,
// lines, paths, glyphs or images, and it never sets
// GpuProbe.renderer_implemented.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

// Mirrored by the UI_GPU_RECT_* status codes in vulkan_rect.c.
public enum GpuRectStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument,
    ShaderModuleFailed, PipelineLayoutFailed, PipelineFailed, DrawFailed,
    ShaderInvalid, VertexBufferFailed, IndexBufferFailed, CountTooLarge,
    Overflow
}

// Keep this layout in lock-step with UiGpuRect in vulkan_rect.c. Coordinates
// are logical; the shim multiplies by `scale`. Colors are straight 0..1 RGBA
// plus a separate opacity, and the shim premultiplies before building vertices.
@repr("C")
public struct VkRect {
    var x : float
    var y : float
    var w : float
    var h : float
    var r : float
    var g : float
    var b : float
    var a : float
    var opacity : float
    var reserved : u32
}

// Keep this layout in lock-step with UiGpuVkRectDesc in vulkan_rect.c.
@repr("C")
struct VkRectDesc {
    var width : u32
    var height : u32
    var scale : float
    var clear_r : float
    var clear_g : float
    var clear_b : float
    var clear_a : float
    var has_clip : u32
    var clip_x0 : i32
    var clip_y0 : i32
    var clip_x1 : i32
    var clip_y1 : i32
    var selection : i32
    var device_index : i32
    var allow_software : u32
    var format : i32
    var inject_bad_vertex_buffer : u32
    var inject_bad_index_buffer : u32
    var inject_bad_shader : u32
    var inject_bad_pipeline : u32
    var inject_bad_draw : u32
    var inject_bad_readback : u32
    var reserved0 : u32
    var rect_count : u32
    var rects : u64
    var loader_path : [256]char
}

// Keep this layout in lock-step with UiGpuVkRectResult in vulkan_rect.c.
@repr("C")
struct VkRectResult {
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
    var clip_applied : u32
    var pipeline_layout_push_bytes : u32
    var vertex_stride : u32
    var scale : float
    var clip_x0 : i32
    var clip_y0 : i32
    var clip_x1 : i32
    var clip_y1 : i32
    var init_micros : u64
    var draw_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var device_name : [256]char
    var message : [256]char
}

@extern @no_mangle
func ui_gpu_vk_rect_batch(desc : *mut VkRectDesc, rects : *VkRect,
                          rect_count : u32, pixels : *mut u8, capacity : u32,
                          out : *mut VkRectResult) : i32

// Largest batch accepted by the shim. The vertex buffer at this bound is
// 16384*4*24 = 1.5 MiB and the index buffer 16384*6*4 = 384 KiB.
public const GPU_RECT_MAX_COUNT : u32 = 16384u32

func c_rect_status(status : i32) : GpuRectStatus {
    if(status == 0i32) { return GpuRectStatus.Ok }
    if(status == 1i32) { return GpuRectStatus.LoaderUnavailable }
    if(status == 2i32) { return GpuRectStatus.InstanceFailed }
    if(status == 3i32) { return GpuRectStatus.EnumerateFailed }
    if(status == 4i32) { return GpuRectStatus.NoDevice }
    if(status == 5i32) { return GpuRectStatus.UnsupportedPlatform }
    if(status == 6i32) { return GpuRectStatus.InternalError }
    if(status == 7i32) { return GpuRectStatus.DeviceFailed }
    if(status == 8i32) { return GpuRectStatus.QueueFailed }
    if(status == 9i32) { return GpuRectStatus.MemoryFailed }
    if(status == 10i32) { return GpuRectStatus.ImageFailed }
    if(status == 11i32) { return GpuRectStatus.RenderPassFailed }
    if(status == 12i32) { return GpuRectStatus.FramebufferFailed }
    if(status == 13i32) { return GpuRectStatus.CommandFailed }
    if(status == 14i32) { return GpuRectStatus.SubmitFailed }
    if(status == 15i32) { return GpuRectStatus.FenceFailed }
    if(status == 16i32) { return GpuRectStatus.ReadbackFailed }
    if(status == 17i32) { return GpuRectStatus.InvalidArgument }
    if(status == 18i32) { return GpuRectStatus.ShaderModuleFailed }
    if(status == 19i32) { return GpuRectStatus.PipelineLayoutFailed }
    if(status == 20i32) { return GpuRectStatus.PipelineFailed }
    if(status == 21i32) { return GpuRectStatus.DrawFailed }
    if(status == 22i32) { return GpuRectStatus.ShaderInvalid }
    if(status == 23i32) { return GpuRectStatus.VertexBufferFailed }
    if(status == 24i32) { return GpuRectStatus.IndexBufferFailed }
    if(status == 25i32) { return GpuRectStatus.CountTooLarge }
    if(status == 26i32) { return GpuRectStatus.Overflow }
    return GpuRectStatus.InternalError
}

func c_rect_format(format : u32) : GpuPipelineFormat {
    if(format == 37u32) { return GpuPipelineFormat.Rgba8Unorm }
    if(format == 44u32) { return GpuPipelineFormat.Bgra8Unorm }
    return GpuPipelineFormat.Auto
}

func c_rect_floor(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) > v) { t = t - 1i32 }
    return t
}

func c_rect_ceil(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) < v) { t = t + 1i32 }
    return t
}

func clamp_unit(v : float) : float {
    if(v != v) { return 0.0f }
    if(v < 0.0f) { return 0.0f }
    if(v > 1.0f) { return 1.0f }
    return v
}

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

func copy_rect_loader_path(dst : *mut char, src : string_view) {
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

func build_rect_raw_rects(rects : &[GpuRect]) : vector<VkRect> {
    var out = vector<VkRect>()
    out.resize(rects.size())
    var dst = out.mutable_data()
    var i : size_t = 0u
    while(i < rects.size()) {
        var s = unsafe(rects.data()[i])
        var rr = VkRect {
            x : s.rect.x, y : s.rect.y, w : s.rect.w, h : s.rect.h,
            r : ((s.color.r as u32) as float) / 255.0f,
            g : ((s.color.g as u32) as float) / 255.0f,
            b : ((s.color.b as u32) as float) / 255.0f,
            a : ((s.color.a as u32) as float) / 255.0f,
            opacity : s.opacity, reserved : 0u32
        }
        unsafe { dst[i] = rr }
        i = i + 1u
    }
    return out
}

func build_rect_raw_desc(desc : &GpuRectBatchDesc) : VkRectDesc {
    var raw = zeroed<VkRectDesc>()
    raw.width = desc.width
    raw.height = desc.height
    var scale = desc.scale
    if(scale != scale || scale <= 0.0f) { scale = 1.0f }
    raw.scale = scale
    raw.clear_r = ((desc.clear.r as u32) as float) / 255.0f
    raw.clear_g = ((desc.clear.g as u32) as float) / 255.0f
    raw.clear_b = ((desc.clear.b as u32) as float) / 255.0f
    raw.clear_a = ((desc.clear.a as u32) as float) / 255.0f
    if(desc.has_clip) {
        raw.has_clip = 1u32
        raw.clip_x0 = c_rect_floor(desc.clip.x)
        raw.clip_y0 = c_rect_floor(desc.clip.y)
        raw.clip_x1 = c_rect_ceil(desc.clip.x2())
        raw.clip_y1 = c_rect_ceil(desc.clip.y2())
    } else {
        raw.has_clip = 0u32
        raw.clip_x0 = 0i32
        raw.clip_y0 = 0i32
        raw.clip_x1 = desc.width as i32
        raw.clip_y1 = desc.height as i32
    }
    switch(desc.selection) {
        GpuPipelineSelection.Auto => { raw.selection = 0i32 }
        GpuPipelineSelection.Hardware => { raw.selection = 1i32 }
        GpuPipelineSelection.Software => { raw.selection = 2i32 }
        GpuPipelineSelection.Index => { raw.selection = 3i32 }
        default => { raw.selection = 0i32 }
    }
    raw.device_index = desc.device_index as i32
    if(desc.allow_software) { raw.allow_software = 1u32 } else { raw.allow_software = 0u32 }
    switch(desc.format) {
        GpuPipelineFormat.Auto => { raw.format = 0i32 }
        GpuPipelineFormat.Rgba8Unorm => { raw.format = 1i32 }
        GpuPipelineFormat.Bgra8Unorm => { raw.format = 2i32 }
        default => { raw.format = 0i32 }
    }
    if(desc.inject_bad_vertex_buffer) { raw.inject_bad_vertex_buffer = 1u32 } else { raw.inject_bad_vertex_buffer = 0u32 }
    if(desc.inject_bad_index_buffer) { raw.inject_bad_index_buffer = 1u32 } else { raw.inject_bad_index_buffer = 0u32 }
    if(desc.inject_bad_shader) { raw.inject_bad_shader = 1u32 } else { raw.inject_bad_shader = 0u32 }
    if(desc.inject_bad_pipeline) { raw.inject_bad_pipeline = 1u32 } else { raw.inject_bad_pipeline = 0u32 }
    if(desc.inject_bad_draw) { raw.inject_bad_draw = 1u32 } else { raw.inject_bad_draw = 0u32 }
    if(desc.inject_bad_readback) { raw.inject_bad_readback = 1u32 } else { raw.inject_bad_readback = 0u32 }
    copy_rect_loader_path(&raw mut raw.loader_path[0], desc.loader_path.to_view())
    return raw
}

func fill_rect_result(out : &mut GpuRectBatch, result : &mut VkRectResult) {
    out.status = c_rect_status(result.status)
    out.width = result.width
    out.height = result.height
    out.format = c_rect_format(result.image_format)
    out.device_index = result.device_index
    out.device_name = c_string(&raw mut result.device_name[0])
    out.software = result.is_software != 0u32
    out.graphics_queue_family = result.graphics_queue_family
    out.graphics_queues = result.graphics_queues
    out.queue_family_count = result.queue_family_count
    out.memory_type_index = result.memory_type_index
    out.bytes = result.bytes_required
    out.vertex_shader_bytes = result.vertex_shader_bytes
    out.fragment_shader_bytes = result.fragment_shader_bytes
    out.vertex_shader_hash = result.vertex_shader_hash
    out.fragment_shader_hash = result.fragment_shader_hash
    out.rect_count = result.rect_count
    out.rects_submitted = result.rects_submitted
    out.rects_skipped = result.rects_skipped
    out.vertex_count = result.vertex_count
    out.index_count = result.index_count
    out.draw_calls = result.draw_calls
    out.clip_applied = result.clip_applied != 0u32
    out.clip_x0 = result.clip_x0
    out.clip_y0 = result.clip_y0
    out.clip_x1 = result.clip_x1
    out.clip_y1 = result.clip_y1
    out.pipeline_layout_push_bytes = result.pipeline_layout_push_bytes
    out.vertex_stride = result.vertex_stride
    out.scale = result.scale
    out.init_micros = result.init_micros
    out.draw_micros = result.draw_micros
    out.readback_micros = result.readback_micros
    out.total_micros = result.total_micros
    out.message = c_string(&raw mut result.message[0])
}

// Real solid-rectangle batch draw + readback.
//
// `rects` are logical-coordinate rectangles; `desc.scale` (1x/2x) multiplies
// them into device pixels. `desc.clip`, when set, is device-space and becomes
// an integer vkCmdSetScissor rectangle. The target is an offscreen RGBA8/BGRA8
// image; `pixels` receives the tightly packed RGBA8 readback (BGRA8 is
// byte-swapped). On any typed failure the pixel buffer is empty.
//
// Blend convention: the shim premultiplies each rectangle's straight color by
// its alpha * opacity and the pipeline uses (ONE, ONE_MINUS_SRC_ALPHA), matching
// the CPU Rasterizer's source-over convention. Opaque, fully covered rectangles
// are byte-exact against the CPU; alpha rectangles are expected within one
// UNORM step because the CPU uses integer div-255 while the GPU blends in
// floating point.
public func rect_batch_draw(desc : &GpuRectBatchDesc, rects : &[GpuRect]) : GpuRectBatch {
    var required = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32) {
        var bad = GpuRectBatch.empty()
        bad.status = GpuRectStatus.InvalidArgument
        bad.message = string("width and height must be non-zero")
        return bad
    }
    if(required > 0xFFFFFFFFu64) {
        var bad = GpuRectBatch.empty()
        bad.status = GpuRectStatus.Overflow
        bad.message = string("target byte count exceeds the 32-bit result bound")
        return bad
    }
    if(desc.width > 16384u32 || desc.height > 16384u32) {
        var bad = GpuRectBatch.empty()
        bad.status = GpuRectStatus.InvalidArgument
        bad.message = string("target exceeds the supported 16384x16384 bound")
        return bad
    }
    if(rects.size() > (GPU_RECT_MAX_COUNT as usize)) {
        var bad = GpuRectBatch.empty()
        bad.status = GpuRectStatus.CountTooLarge
        bad.message = string("rectangle count exceeds GPU_RECT_MAX_COUNT")
        return bad
    }
    var out = GpuRectBatch.empty()
    out.pixels.resize(required as usize)
    var raw_rects = build_rect_raw_rects(rects)
    var raw = build_rect_raw_desc(desc)
    raw.rect_count = raw_rects.size() as u32
    raw.rects = raw_rects.data() as u64
    var result = zeroed<VkRectResult>()
    var status = unsafe(ui_gpu_vk_rect_batch(&raw mut raw,
                          raw_rects.data(), raw.rect_count,
                          out.pixels.data() as *mut u8, required as u32,
                          &raw mut result))
    fill_rect_result(&mut out, &mut result)
    if(!out.ok()) { out.pixels.clear() }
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

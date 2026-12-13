// P3.11g real Vulkan R8 glyph-atlas quad batch renderer.
//
// Additive to the P3.11a-f primitives. The caller supplies already-shaped glyph
// quads (position, UV rectangle, straight RGBA, opacity and the atlas page
// index), one R8 atlas page's bytes, a 1x/2x device scale, an optional
// device-space clip and a target extent. The shim uploads the page into a
// device-local sampled image, builds a vertex buffer (4 vertices per glyph:
// device-space position + UV + straight RGBA + opacity) and an index buffer,
// samples the atlas with a nearest/clamp sampler through a committed-SPIR-V
// graphics pipeline, draws with one vkCmdDrawIndexed, applies the clip with
// vkCmdSetScissor, and reads the rendered offscreen RGBA8/BGRA8 image back from
// the GPU.
//
// This consumes already-shaped glyph quads; it does not shape text, break
// lines, or claim full UI text layout. Only one atlas page is uploaded; a batch
// whose quads reference multiple pages is rejected with PageMismatch rather
// than silently sampling the wrong page. Every returned pixel comes from the
// Vulkan render target: there is no CPU fallback and no fabricated draw. It
// never sets GpuProbe.renderer_implemented.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

// Mirrored by the UI_GPU_GLYPH_* status codes in vulkan_glyph.c.
public enum GpuGlyphStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument,
    ShaderModuleFailed, PipelineLayoutFailed, PipelineFailed, DrawFailed,
    ShaderInvalid, VertexBufferFailed, IndexBufferFailed, CountTooLarge,
    Overflow, PageMismatch, AtlasInvalid, SamplerFailed, DescriptorFailed,
    AtlasUploadFailed
}

// Keep this layout in lock-step with UiGpuGlyph in vulkan_glyph.c. Coordinates
// and extents are logical; the shim multiplies them by `scale`. UVs are
// normalized page coordinates (0..1). Colors are straight RGBA. `page` names
// the atlas page this quad belongs to.
@repr("C")
public struct VkGlyph {
    var x : float
    var y : float
    var w : float
    var h : float
    var u0 : float
    var v0 : float
    var u1 : float
    var v1 : float
    var r : float
    var g : float
    var b : float
    var a : float
    var opacity : float
    var page : u32
    var reserved : u32
}

// Keep this layout in lock-step with UiGpuVkGlyphDesc in vulkan_glyph.c.
@repr("C")
struct VkGlyphDesc {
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
    var atlas_page : u32
    var atlas_width : u32
    var atlas_height : u32
    var atlas_bytes : u32
    var inject_bad_vertex_buffer : u32
    var inject_bad_index_buffer : u32
    var inject_bad_shader : u32
    var inject_bad_pipeline : u32
    var inject_bad_draw : u32
    var inject_bad_readback : u32
    var inject_bad_sampler : u32
    var inject_bad_descriptor : u32
    var glyph_count : u32
    var reserved0 : u32
    var atlas_pixels : u64
    var glyphs : u64
    var loader_path : [256]char
}

// Keep this layout in lock-step with UiGpuVkGlyphResult in vulkan_glyph.c.
@repr("C")
struct VkGlyphResult {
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
    var glyph_count : u32
    var glyphs_submitted : u32
    var glyphs_skipped : u32
    var vertex_count : u32
    var index_count : u32
    var draw_calls : u32
    var clip_applied : u32
    var atlas_page : u32
    var atlas_width : u32
    var atlas_height : u32
    var atlas_bytes_uploaded : u32
    var sampler_filter : u32
    var descriptor_bindings : u32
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
func ui_gpu_vk_glyph_batch(desc : *mut VkGlyphDesc, glyphs : *VkGlyph,
                           glyph_count : u32, atlas_pixels : *u8,
                           pixels : *mut u8, capacity : u32,
                           out : *mut VkGlyphResult) : i32

// Largest batch accepted by the shim. At this bound the vertex buffer is
// 16384*4*36 = 2.25 MiB and the index buffer 16384*6*4 = 384 KiB.
public const GPU_GLYPH_MAX_COUNT : u32 = 16384u32
public const GPU_GLYPH_VERTEX_STRIDE : u32 = 36u32
public const GPU_GLYPH_SAMPLER_NEAREST : u32 = 0u32

func c_glyph_status(status : i32) : GpuGlyphStatus {
    if(status == 0i32) { return GpuGlyphStatus.Ok }
    if(status == 1i32) { return GpuGlyphStatus.LoaderUnavailable }
    if(status == 2i32) { return GpuGlyphStatus.InstanceFailed }
    if(status == 3i32) { return GpuGlyphStatus.EnumerateFailed }
    if(status == 4i32) { return GpuGlyphStatus.NoDevice }
    if(status == 5i32) { return GpuGlyphStatus.UnsupportedPlatform }
    if(status == 6i32) { return GpuGlyphStatus.InternalError }
    if(status == 7i32) { return GpuGlyphStatus.DeviceFailed }
    if(status == 8i32) { return GpuGlyphStatus.QueueFailed }
    if(status == 9i32) { return GpuGlyphStatus.MemoryFailed }
    if(status == 10i32) { return GpuGlyphStatus.ImageFailed }
    if(status == 11i32) { return GpuGlyphStatus.RenderPassFailed }
    if(status == 12i32) { return GpuGlyphStatus.FramebufferFailed }
    if(status == 13i32) { return GpuGlyphStatus.CommandFailed }
    if(status == 14i32) { return GpuGlyphStatus.SubmitFailed }
    if(status == 15i32) { return GpuGlyphStatus.FenceFailed }
    if(status == 16i32) { return GpuGlyphStatus.ReadbackFailed }
    if(status == 17i32) { return GpuGlyphStatus.InvalidArgument }
    if(status == 18i32) { return GpuGlyphStatus.ShaderModuleFailed }
    if(status == 19i32) { return GpuGlyphStatus.PipelineLayoutFailed }
    if(status == 20i32) { return GpuGlyphStatus.PipelineFailed }
    if(status == 21i32) { return GpuGlyphStatus.DrawFailed }
    if(status == 22i32) { return GpuGlyphStatus.ShaderInvalid }
    if(status == 23i32) { return GpuGlyphStatus.VertexBufferFailed }
    if(status == 24i32) { return GpuGlyphStatus.IndexBufferFailed }
    if(status == 25i32) { return GpuGlyphStatus.CountTooLarge }
    if(status == 26i32) { return GpuGlyphStatus.Overflow }
    if(status == 27i32) { return GpuGlyphStatus.PageMismatch }
    if(status == 28i32) { return GpuGlyphStatus.AtlasInvalid }
    if(status == 29i32) { return GpuGlyphStatus.SamplerFailed }
    if(status == 30i32) { return GpuGlyphStatus.DescriptorFailed }
    if(status == 31i32) { return GpuGlyphStatus.AtlasUploadFailed }
    return GpuGlyphStatus.InternalError
}

func c_glyph_format(format : u32) : GpuPipelineFormat {
    if(format == 37u32) { return GpuPipelineFormat.Rgba8Unorm }
    if(format == 44u32) { return GpuPipelineFormat.Bgra8Unorm }
    return GpuPipelineFormat.Auto
}

func c_glyph_floor(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) > v) { t = t - 1i32 }
    return t
}

func c_glyph_ceil(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) < v) { t = t + 1i32 }
    return t
}

// One already-shaped glyph quad. `x`, `y`, `width`, `height` are in logical
// coordinates and are scaled by GpuGlyphBatchDesc.scale. `u0..v1` are the
// normalized atlas-page UV rectangle. `page` must equal the uploaded page.
@direct_init
public struct GpuGlyph {
    var x : float
    var y : float
    var width : float
    var height : float
    var color : Color
    var opacity : float
    var u0 : float
    var v0 : float
    var u1 : float
    var v1 : float
    var page : u32

    @make
    public func make(x_ : float, y_ : float, width_ : float, height_ : float,
                     color_ : Color, u0_ : float, v0_ : float, u1_ : float,
                     v1_ : float, page_ : u32 = 0u32,
                     opacity_ : float = 1.0f) : GpuGlyph {
        return GpuGlyph {
            x : x_, y : y_, width : width_, height : height_, color : color_,
            opacity : opacity_, u0 : u0_, v0 : v0_, u1 : u1_, v1 : v1_,
            page : page_
        }
    }

    // Adapt a real ui_internal::GlyphQuad. The quad's `u0..v1` are already
    // normalized by the atlas page size and `entry.page` is preserved. The
    // caller still supplies the matching page bytes to glyph_batch_draw.
    public func from_quad(q : &ui_internal::GlyphQuad) : GpuGlyph {
        return GpuGlyph {
            x : q.x, y : q.y,
            width : q.entry.width as float, height : q.entry.height as float,
            color : q.color, opacity : q.opacity,
            u0 : q.u0, v0 : q.v0, u1 : q.u1, v1 : q.v1,
            page : q.entry.page
        }
    }

    // CPU text placement truncates the glyph origin to an integer device pixel
    // (`ix0 as i32`). This helper applies the same floor/truncation to produce
    // a quad whose GPU rasterization matches that CPU destination origin; it
    // does not change the UV rectangle or the glyph size.
    public func from_quad_cpu_origin(q : &ui_internal::GlyphQuad) : GpuGlyph {
        var g = GpuGlyph.from_quad(q)
        g.x = c_glyph_floor(q.x) as float
        g.y = c_glyph_floor(q.y) as float
        return g
    }
}

@direct_init
public struct GpuGlyphBatchDesc {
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
    var atlas_page : u32
    var atlas_width : u32
    var atlas_height : u32
    var inject_bad_vertex_buffer : bool
    var inject_bad_index_buffer : bool
    var inject_bad_shader : bool
    var inject_bad_pipeline : bool
    var inject_bad_draw : bool
    var inject_bad_readback : bool
    var inject_bad_sampler : bool
    var inject_bad_descriptor : bool
    var loader_path : string

    @make
    public func make(width_ : u32, height_ : u32) : GpuGlyphBatchDesc {
        return GpuGlyphBatchDesc {
            width : width_, height : height_, scale : 1.0f,
            clear : Color.rgba(0u8, 0u8, 0u8, 0u8),
            clip : Rect.new(0.0f, 0.0f, 0.0f, 0.0f), has_clip : false,
            selection : GpuPipelineSelection.Auto,
            device_index : 0xFFFFFFFFu32, allow_software : false,
            format : GpuPipelineFormat.Auto,
            atlas_page : 0u32, atlas_width : 0u32, atlas_height : 0u32,
            inject_bad_vertex_buffer : false, inject_bad_index_buffer : false,
            inject_bad_shader : false, inject_bad_pipeline : false,
            inject_bad_draw : false, inject_bad_readback : false,
            inject_bad_sampler : false, inject_bad_descriptor : false,
            loader_path : string()
        }
    }
}

@direct_init
public struct GpuGlyphBatch {
    var status : GpuGlyphStatus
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
    var glyph_count : u32
    var glyphs_submitted : u32
    var glyphs_skipped : u32
    var vertex_count : u32
    var index_count : u32
    var draw_calls : u32
    var clip_applied : bool
    var atlas_page : u32
    var atlas_width : u32
    var atlas_height : u32
    var atlas_bytes_uploaded : u32
    var sampler_filter : u32
    var descriptor_bindings : u32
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
    public func empty() : GpuGlyphBatch {
        return GpuGlyphBatch {
            status : GpuGlyphStatus.InternalError, width : 0u32, height : 0u32,
            format : GpuPipelineFormat.Auto, device_index : 0xFFFFFFFFu32,
            device_name : string(), software : false,
            graphics_queue_family : 0u32, graphics_queues : 0u32,
            queue_family_count : 0u32, memory_type_index : 0u32, bytes : 0u32,
            vertex_shader_bytes : 0u32, fragment_shader_bytes : 0u32,
            vertex_shader_hash : 0u32, fragment_shader_hash : 0u32,
            glyph_count : 0u32, glyphs_submitted : 0u32, glyphs_skipped : 0u32,
            vertex_count : 0u32, index_count : 0u32, draw_calls : 0u32,
            clip_applied : false, atlas_page : 0u32, atlas_width : 0u32,
            atlas_height : 0u32, atlas_bytes_uploaded : 0u32,
            sampler_filter : 0u32, descriptor_bindings : 0u32,
            clip_x0 : 0i32, clip_y0 : 0i32, clip_x1 : 0i32, clip_y1 : 0i32,
            pipeline_layout_push_bytes : 0u32, vertex_stride : 0u32,
            scale : 0.0f, init_micros : 0u64, draw_micros : 0u64,
            readback_micros : 0u64, total_micros : 0u64,
            pixels : vector<u8>(), message : string()
        }
    }

    public func ok(&self) : bool { return self.status == GpuGlyphStatus.Ok }
    public func pixel_count(&self) : u32 { return self.width * self.height }
    public func bytes_expected(&self) : u32 { return (self.width * self.height) * 4u32 }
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
    public func differing_channels(&self, expected : &[u8]) : u32 {
        return self.differing_bytes(expected)
    }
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

func copy_glyph_loader_path(dst : *mut char, src : string_view) {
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

func build_glyph_raw_glyphs(glyphs : &[GpuGlyph]) : vector<VkGlyph> {
    var out = vector<VkGlyph>()
    out.resize(glyphs.size())
    var dst = out.mutable_data()
    var i : size_t = 0u
    while(i < glyphs.size()) {
        var s = unsafe(glyphs.data()[i])
        var rr = VkGlyph {
            x : s.x, y : s.y, w : s.width, h : s.height,
            u0 : s.u0, v0 : s.v0, u1 : s.u1, v1 : s.v1,
            r : ((s.color.r as u32) as float) / 255.0f,
            g : ((s.color.g as u32) as float) / 255.0f,
            b : ((s.color.b as u32) as float) / 255.0f,
            a : ((s.color.a as u32) as float) / 255.0f,
            opacity : s.opacity, page : s.page, reserved : 0u32
        }
        unsafe { dst[i] = rr }
        i = i + 1u
    }
    return out
}

func build_glyph_raw_desc(desc : &GpuGlyphBatchDesc, atlas_bytes : u32) : VkGlyphDesc {
    var raw = zeroed<VkGlyphDesc>()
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
        raw.clip_x0 = c_glyph_floor(desc.clip.x)
        raw.clip_y0 = c_glyph_floor(desc.clip.y)
        raw.clip_x1 = c_glyph_ceil(desc.clip.x2())
        raw.clip_y1 = c_glyph_ceil(desc.clip.y2())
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
    raw.atlas_page = desc.atlas_page
    raw.atlas_width = desc.atlas_width
    raw.atlas_height = desc.atlas_height
    raw.atlas_bytes = atlas_bytes
    if(desc.inject_bad_vertex_buffer) { raw.inject_bad_vertex_buffer = 1u32 }
    if(desc.inject_bad_index_buffer) { raw.inject_bad_index_buffer = 1u32 }
    if(desc.inject_bad_shader) { raw.inject_bad_shader = 1u32 }
    if(desc.inject_bad_pipeline) { raw.inject_bad_pipeline = 1u32 }
    if(desc.inject_bad_draw) { raw.inject_bad_draw = 1u32 }
    if(desc.inject_bad_readback) { raw.inject_bad_readback = 1u32 }
    if(desc.inject_bad_sampler) { raw.inject_bad_sampler = 1u32 }
    if(desc.inject_bad_descriptor) { raw.inject_bad_descriptor = 1u32 }
    copy_glyph_loader_path(&raw mut raw.loader_path[0], desc.loader_path.to_view())
    return raw
}

func fill_glyph_result(out : &mut GpuGlyphBatch, result : &mut VkGlyphResult) {
    out.status = c_glyph_status(result.status)
    out.width = result.width
    out.height = result.height
    out.format = c_glyph_format(result.image_format)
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
    out.glyph_count = result.glyph_count
    out.glyphs_submitted = result.glyphs_submitted
    out.glyphs_skipped = result.glyphs_skipped
    out.vertex_count = result.vertex_count
    out.index_count = result.index_count
    out.draw_calls = result.draw_calls
    out.clip_applied = result.clip_applied != 0u32
    out.atlas_page = result.atlas_page
    out.atlas_width = result.atlas_width
    out.atlas_height = result.atlas_height
    out.atlas_bytes_uploaded = result.atlas_bytes_uploaded
    out.sampler_filter = result.sampler_filter
    out.descriptor_bindings = result.descriptor_bindings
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

// Real glyph-atlas quad batch draw + readback.
//
// `glyphs` are already-shaped quads (see GpuGlyph.from_quad). `atlas_pixels`
// is exactly one R8 atlas page whose dimensions are
// `desc.atlas_width * desc.atlas_height`; quads naming another page fail with
// PageMismatch. `desc.scale` (1x/2x) multiplies each quad's origin and size.
// `desc.clip`, when set, is device-space and becomes an integer
// vkCmdSetScissor rectangle. On any typed failure the pixel buffer is empty.
//
// Blend convention: the fragment shader samples the R8 coverage and emits
// (tint * alpha, alpha) with alpha = color.a * opacity * coverage; the pipeline
// blends with (ONE, ONE_MINUS_SRC_ALPHA), matching the CPU glyph blit's
// source-over convention. Fully covered opaque glyph pixels are byte-exact;
// partial coverage is expected within one UNORM step because the CPU uses
// integer div-255 while the GPU blends in floating point.
public func glyph_batch_draw(desc : &GpuGlyphBatchDesc, atlas_pixels : &[u8],
                             glyphs : &[GpuGlyph]) : GpuGlyphBatch {
    var required = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32) {
        var bad = GpuGlyphBatch.empty()
        bad.status = GpuGlyphStatus.InvalidArgument
        bad.message = string("width and height must be non-zero")
        return bad
    }
    if(required > 0xFFFFFFFFu64) {
        var bad = GpuGlyphBatch.empty()
        bad.status = GpuGlyphStatus.Overflow
        bad.message = string("target byte count exceeds the 32-bit result bound")
        return bad
    }
    if(desc.width > 16384u32 || desc.height > 16384u32) {
        var bad = GpuGlyphBatch.empty()
        bad.status = GpuGlyphStatus.InvalidArgument
        bad.message = string("target exceeds the supported 16384x16384 bound")
        return bad
    }
    if(glyphs.size() > (GPU_GLYPH_MAX_COUNT as usize)) {
        var bad = GpuGlyphBatch.empty()
        bad.status = GpuGlyphStatus.CountTooLarge
        bad.message = string("glyph count exceeds GPU_GLYPH_MAX_COUNT")
        return bad
    }
    if(atlas_pixels.size() > 0xFFFFFFFFu) {
        var bad = GpuGlyphBatch.empty()
        bad.status = GpuGlyphStatus.AtlasInvalid
        bad.message = string("atlas page exceeds the 32-bit byte bound")
        return bad
    }
    var out = GpuGlyphBatch.empty()
    out.pixels.resize(required as usize)
    var raw_glyphs = build_glyph_raw_glyphs(glyphs)
    var raw = build_glyph_raw_desc(desc, atlas_pixels.size() as u32)
    raw.glyph_count = raw_glyphs.size() as u32
    raw.glyphs = raw_glyphs.data() as u64
    raw.atlas_pixels = atlas_pixels.data() as u64
    var result = zeroed<VkGlyphResult>()
    var status = unsafe(ui_gpu_vk_glyph_batch(&raw mut raw,
                          raw_glyphs.data(), raw.glyph_count,
                          atlas_pixels.data() as *mut u8,
                          out.pixels.data() as *mut u8, required as u32,
                          &raw mut result))
    fill_glyph_result(&mut out, &mut result)
    if(!out.ok()) { out.pixels.clear() }
    return out
}

// Real capability check: uploads a deterministic 16x16 R8 page and draws two
// 8x16 glyph quads at 16x16. Availability of the glyph primitive, not the UI
// renderer.
public func glyph_batch_capabilities(selection : GpuPipelineSelection,
                                     allow_software : bool) : GpuGlyphBatch {
    var desc = GpuGlyphBatchDesc.make(16u32, 16u32)
    desc.selection = selection
    desc.allow_software = allow_software
    desc.atlas_page = 0u32
    desc.atlas_width = 16u32
    desc.atlas_height = 16u32
    var page = vector<u8>()
    page.resize(16u32 * 16u32)
    var i : size_t = 0u
    while(i < page.size()) { unsafe { page.get_ptr(i)[0] = 255u8 }; i = i + 1u }
    var batch = vector<GpuGlyph>()
    batch.push(GpuGlyph.make(0.0f, 0.0f, 8.0f, 16.0f,
                             Color.rgba(255u8, 0u8, 0u8, 255u8),
                             0.0f, 0.0f, 0.5f, 1.0f, 0u32))
    batch.push(GpuGlyph.make(8.0f, 0.0f, 8.0f, 16.0f,
                             Color.rgba(0u8, 255u8, 0u8, 255u8),
                             0.5f, 0.0f, 1.0f, 1.0f, 0u32))
    return glyph_batch_draw(&desc, page.as_span(), batch.as_span())
}

public func glyph_batch_available(selection : GpuPipelineSelection,
                                  allow_software : bool) : bool {
    return glyph_batch_capabilities(selection, allow_software).ok()
}

} // namespace ui_gpu

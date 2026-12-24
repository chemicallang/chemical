// P3.11i real Vulkan scene compositor (Chemical-only).
//
// Additive to the P3.11a-h primitives. A caller supplies an ordered scene of
// solid-rectangle, glyph-atlas and image operations plus one caller-owned R8
// atlas page and one caller-owned source image. This path creates ONE logical
// device/queue, ONE offscreen target image, ONE CLEAR render pass and ONE
// command buffer. It uploads the atlas page and image source once, builds the
// existing rect/glyph/image committed-SPIR-V pipelines on the shared
// vulkan_dyn.ch core, appends vertices/indices per operation, records each
// drawable operation as an ordered vkCmdDrawIndexed into that same render pass
// with its own dynamic vkCmdSetScissor clip, submits once, and reads the target
// back once (BGRA8 swapped to RGBA8).
//
// All vertices/indices are generated from the caller's operations; every
// returned pixel comes from the single Vulkan render target. There is no CPU
// fallback, no CPU compositing of GPU primitives and no fabricated draw. It
// never sets GpuProbe.renderer_implemented. This is a compositor for the
// explicit rect/glyph/image op set only: rounded rects, borders, lines, paths,
// gradients, shadows, nine-slice and multi-page/multi-source batches are not
// supported here and are not fabricated.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

public enum GpuSceneStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument,
    ShaderModuleFailed, PipelineLayoutFailed, PipelineFailed, DrawFailed,
    ShaderInvalid, VertexBufferFailed, IndexBufferFailed, CountTooLarge,
    Overflow, PageMismatch, AtlasInvalid, SamplerFailed, DescriptorFailed,
    AtlasUploadFailed, SourceMismatch, SourceInvalid, SourceUploadFailed,
    InvalidClip, DeviceLost, OutOfMemory
}

// Largest scene accepted by this path. Each drawable operation contributes four
// vertices and six 32-bit indices. The bound matches the individual batches so
// a single scene type may hold a full 16384-op batch and mixed scenes stay
// bounded at the same total.
public const GPU_SCENE_MAX_COUNT : u32 = 16384u32
public const GPU_SCENE_RECT_VERTEX_STRIDE : u32 = 24u32
public const GPU_SCENE_GLYPH_VERTEX_STRIDE : u32 = 36u32
public const GPU_SCENE_IMAGE_VERTEX_STRIDE : u32 = 24u32
public const GPU_SCENE_PUSH_BYTES : u32 = 16u32

const SCENE_MAX_DIMENSION : u32 = 16384u32
const SCENE_FENCE_TIMEOUT_NS : u64 = 5000000000u64

// ── small helpers ───────────────────────────────────────────────────────────

func scene_elapsed_micros(started : &std::chrono::Instant) : u64 {
    return started.elapsed().as_micros() as u64
}

func scene_fail(out : &mut GpuSceneResult, status : GpuSceneStatus,
                message : string_view, started : &std::chrono::Instant) {
    out.status = status
    out.message = string(message)
    out.total_micros = scene_elapsed_micros(started)
    out.pixels.clear()
}

func scene_vk_message(base : string_view, vk : i32) : string {
    var msg = string(base)
    msg.append_view(" (vk=")
    msg.append_integer(vk as bigint)
    msg.append(')')
    return msg
}

func scene_format_enum(format : u32) : GpuPipelineFormat {
    if(format == VK_FORMAT_R8G8B8A8_UNORM) { return GpuPipelineFormat.Rgba8Unorm }
    if(format == VK_FORMAT_B8G8R8A8_UNORM) { return GpuPipelineFormat.Bgra8Unorm }
    return GpuPipelineFormat.Auto
}

func scene_color_channel(value : u8) : float {
    return ((value as u32) as float) / 255.0f
}

func scene_selection_code(selection : GpuPipelineSelection) : i32 {
    switch(selection) {
        GpuPipelineSelection.Auto => return VK_SELECT_AUTO
        GpuPipelineSelection.Hardware => return VK_SELECT_HARDWARE
        GpuPipelineSelection.Software => return VK_SELECT_SOFTWARE
        GpuPipelineSelection.Index => return VK_SELECT_INDEX
        default => return VK_SELECT_AUTO
    }
}

func scene_apply_load_error(out : &mut GpuSceneResult, err : &VkLoadError,
                            requested : bool, started : &std::chrono::Instant) {
    switch(err) {
        UnsupportedPlatform() => { scene_fail(out, GpuSceneStatus.UnsupportedPlatform,
            "dlopen is unavailable on this platform", started) }
        LoaderUnavailable(detail) => {
            if(requested) {
                scene_fail(out, GpuSceneStatus.LoaderUnavailable,
                    "requested Vulkan loader path could not be loaded", started)
            } else {
                scene_fail(out, GpuSceneStatus.LoaderUnavailable, detail.to_view(), started)
            }
        }
        MissingSymbol(_) => { scene_fail(out, GpuSceneStatus.LoaderUnavailable,
            "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr",
            started) }
    }
}

func scene_clamp_unit(v : float) : float {
    if(v != v) { return 0.0f }
    if(v < 0.0f) { return 0.0f }
    if(v > 1.0f) { return 1.0f }
    return v
}

union SceneF32Bits {
    var f : float
    var u : u32
}

func scene_is_finite(v : float) : bool {
    var b = zeroed:unsafe<SceneF32Bits>()
    unsafe { b.f = v }
    var bits = unsafe(b.u)
    return (bits & 0x7F800000u32) != 0x7F800000u32
}

func scene_floor(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) > v) { t = t - 1i32 }
    return t
}

func scene_ceil(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) < v) { t = t + 1i32 }
    return t
}

func scene_rect_finite(r : Rect) : bool {
    return scene_is_finite(r.x) && scene_is_finite(r.y) &&
           scene_is_finite(r.w) && scene_is_finite(r.h)
}

func scene_set_msg(msg : &mut string, value : string) {
    msg.clear()
    msg.append_string(&value)
}

// ── public scene API ────────────────────────────────────────────────────────

public enum GpuSceneOpKind { Rect, Glyph, Image }

// One ordered scene operation. `dst` is in logical coordinates and is scaled by
// GpuSceneDesc.scale. Rect uses `color` + `opacity`. Glyph uses `dst`, the
// normalized atlas UV rectangle `u0..v1`, `color`, `opacity`, and `page`.
// Image uses `dst`, source-pixel `src`, `opacity`, `filter`, and `source`.
// Optional `clip` is device-space (default: full target). The caller builds ops
// with the typed helpers below and may mutate fields before submission.
@direct_init
public struct GpuSceneOp {
    var kind : GpuSceneOpKind
    var dst : Rect
    var src : Rect
    var color : Color
    var opacity : float
    var u0 : float
    var v0 : float
    var u1 : float
    var v1 : float
    var filter : ImageFilter
    var page : u32
    var source : u32
    var clip : Rect
    var has_clip : bool

    public func rect(dst_ : Rect, color_ : Color, opacity_ : float = 1.0f) : GpuSceneOp {
        return GpuSceneOp {
            kind : GpuSceneOpKind.Rect, dst : dst_, src : Rect.zero(),
            color : color_, opacity : opacity_, u0 : 0.0f, v0 : 0.0f,
            u1 : 0.0f, v1 : 0.0f, filter : ImageFilter.Nearest,
            page : 0u32, source : 0u32, clip : Rect.zero(), has_clip : false
        }
    }

    public func glyph(dst_ : Rect, color_ : Color,
                      u0_ : float, v0_ : float, u1_ : float, v1_ : float,
                      opacity_ : float = 1.0f, page_ : u32 = 0u32) : GpuSceneOp {
        return GpuSceneOp {
            kind : GpuSceneOpKind.Glyph, dst : dst_, src : Rect.zero(),
            color : color_, opacity : opacity_, u0 : u0_, v0 : v0_,
            u1 : u1_, v1 : v1_, filter : ImageFilter.Nearest,
            page : page_, source : 0u32, clip : Rect.zero(), has_clip : false
        }
    }

    // Adapt a real ui_internal::GlyphQuad (CPU-origin truncated like the
    // existing glyph batch production path).
    public func glyph_quad(q : &ui_internal::GlyphQuad) : GpuSceneOp {
        var g = GpuGlyph.from_quad_cpu_origin(q)
        return GpuSceneOp {
            kind : GpuSceneOpKind.Glyph,
            dst : Rect.new(g.x, g.y, g.width, g.height), src : Rect.zero(),
            color : g.color, opacity : g.opacity,
            u0 : g.u0, v0 : g.v0, u1 : g.u1, v1 : g.v1,
            filter : ImageFilter.Nearest, page : g.page, source : 0u32,
            clip : Rect.zero(), has_clip : false
        }
    }

    public func image(dst_ : Rect, src_ : Rect, opacity_ : float = 1.0f,
                      filter_ : ImageFilter = ImageFilter.Nearest,
                      source_ : u32 = 0u32) : GpuSceneOp {
        return GpuSceneOp {
            kind : GpuSceneOpKind.Image, dst : dst_, src : src_,
            color : Color.rgba(255u8, 255u8, 255u8, 255u8),
            opacity : opacity_, u0 : 0.0f, v0 : 0.0f, u1 : 0.0f, v1 : 0.0f,
            filter : filter_, page : 0u32, source : source_,
            clip : Rect.zero(), has_clip : false
        }
    }

    public func image_quad(q : &GpuImageQuad) : GpuSceneOp {
        return GpuSceneOp.image(q.dst, q.src, q.opacity, q.filter, q.source)
    }

    public func with_clip(&mut self, clip_ : Rect) {
        self.clip = clip_
        self.has_clip = true
    }
}

@direct_init
public struct GpuSceneDesc {
    var width : u32
    var height : u32
    var scale : float
    var clear : Color
    var selection : GpuPipelineSelection
    var device_index : u32
    var allow_software : bool
    var format : GpuPipelineFormat
    var atlas_page : u32
    var atlas_width : u32
    var atlas_height : u32
    var source_id : u32
    var source_width : u32
    var source_height : u32
    var source_channels : u32
    var inject_bad_vertex_buffer : bool
    var inject_bad_index_buffer : bool
    var inject_bad_shader : bool
    var inject_bad_pipeline : bool
    var inject_bad_draw : bool
    var inject_bad_readback : bool
    var inject_bad_sampler : bool
    var inject_bad_descriptor : bool
    var inject_bad_atlas_upload : bool
    var inject_bad_source_upload : bool
    var loader_path : string

    @make
    public func make(width_ : u32, height_ : u32) : GpuSceneDesc {
        return GpuSceneDesc {
            width : width_, height : height_, scale : 1.0f,
            clear : Color.rgba(0u8, 0u8, 0u8, 0u8),
            selection : GpuPipelineSelection.Auto,
            device_index : 0xFFFFFFFFu32, allow_software : false,
            format : GpuPipelineFormat.Auto,
            atlas_page : 0u32, atlas_width : 0u32, atlas_height : 0u32,
            source_id : 0u32, source_width : 0u32, source_height : 0u32,
            source_channels : 4u32,
            inject_bad_vertex_buffer : false, inject_bad_index_buffer : false,
            inject_bad_shader : false, inject_bad_pipeline : false,
            inject_bad_draw : false, inject_bad_readback : false,
            inject_bad_sampler : false, inject_bad_descriptor : false,
            inject_bad_atlas_upload : false, inject_bad_source_upload : false,
            loader_path : string()
        }
    }
}

@direct_init
public struct GpuSceneResult {
    var status : GpuSceneStatus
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
    var rect_vert_bytes : u32
    var rect_frag_bytes : u32
    var rect_vert_hash : u32
    var rect_frag_hash : u32
    var glyph_vert_bytes : u32
    var glyph_frag_bytes : u32
    var glyph_vert_hash : u32
    var glyph_frag_hash : u32
    var image_vert_bytes : u32
    var image_frag_bytes : u32
    var image_vert_hash : u32
    var image_frag_hash : u32
    var pipeline_layout_push_bytes : u32
    var vertex_stride : u32
    var ops_total : u32
    var rect_ops : u32
    var glyph_ops : u32
    var image_ops : u32
    var ops_prepared : u32
    var ops_submitted : u32
    var ops_skipped : u32
    var ops_clipped : u32
    var ops_with_clip : u32
    var rect_submitted : u32
    var glyph_submitted : u32
    var image_submitted : u32
    var vertex_count : u32
    var index_count : u32
    var draw_calls : u32
    var pipeline_count : u32
    var descriptor_sets : u32
    var sampler_bindings : u32
    var atlas_page : u32
    var atlas_width : u32
    var atlas_height : u32
    var atlas_pages : u32
    var atlas_bytes_uploaded : u32
    var source_id : u32
    var source_width : u32
    var source_height : u32
    var source_channels : u32
    var source_count : u32
    var source_bytes_input : u32
    var source_bytes_uploaded : u32
    var scale : float
    var init_micros : u64
    var draw_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var pixels : vector<u8>
    var message : string

    @make
    public func empty() : GpuSceneResult {
        return GpuSceneResult {
            status : GpuSceneStatus.InternalError, width : 0u32, height : 0u32,
            format : GpuPipelineFormat.Auto, device_index : 0xFFFFFFFFu32,
            device_name : string(), software : false,
            graphics_queue_family : 0u32, graphics_queues : 0u32,
            queue_family_count : 0u32, memory_type_index : 0u32, bytes : 0u32,
            rect_vert_bytes : SPIRV_RECT_VERT_BYTES,
            rect_frag_bytes : SPIRV_RECT_FRAG_BYTES,
            rect_vert_hash : SPIRV_RECT_VERT_FNV1A,
            rect_frag_hash : SPIRV_RECT_FRAG_FNV1A,
            glyph_vert_bytes : SPIRV_GLYPH_VERT_BYTES,
            glyph_frag_bytes : SPIRV_GLYPH_FRAG_BYTES,
            glyph_vert_hash : SPIRV_GLYPH_VERT_FNV1A,
            glyph_frag_hash : SPIRV_GLYPH_FRAG_FNV1A,
            image_vert_bytes : SPIRV_IMAGE_VERT_BYTES,
            image_frag_bytes : SPIRV_IMAGE_FRAG_BYTES,
            image_vert_hash : SPIRV_IMAGE_VERT_FNV1A,
            image_frag_hash : SPIRV_IMAGE_FRAG_FNV1A,
            pipeline_layout_push_bytes : GPU_SCENE_PUSH_BYTES,
            vertex_stride : GPU_SCENE_RECT_VERTEX_STRIDE,
            ops_total : 0u32, rect_ops : 0u32, glyph_ops : 0u32,
            image_ops : 0u32, ops_prepared : 0u32, ops_submitted : 0u32,
            ops_skipped : 0u32, ops_clipped : 0u32, ops_with_clip : 0u32,
            rect_submitted : 0u32, glyph_submitted : 0u32,
            image_submitted : 0u32, vertex_count : 0u32, index_count : 0u32,
            draw_calls : 0u32, pipeline_count : 0u32, descriptor_sets : 0u32,
            sampler_bindings : 0u32, atlas_page : 0u32, atlas_width : 0u32,
            atlas_height : 0u32, atlas_pages : 0u32, atlas_bytes_uploaded : 0u32,
            source_id : 0u32, source_width : 0u32, source_height : 0u32,
            source_channels : 0u32, source_count : 0u32, source_bytes_input : 0u32,
            source_bytes_uploaded : 0u32, scale : 0.0f,
            init_micros : 0u64, draw_micros : 0u64, readback_micros : 0u64,
            total_micros : 0u64, pixels : vector<u8>(), message : string()
        }
    }

    public func ok(&self) : bool { return self.status == GpuSceneStatus.Ok }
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

// ── resource guard + ABI layout guard ───────────────────────────────────────

struct VkSceneContext {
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
    var mapped_memory : *mut void
    var rect_vert_module : *mut void
    var rect_frag_module : *mut void
    var rect_pipeline_layout : *mut void
    var rect_pipeline : *mut void
    var rect_vertex_buffer : *mut void
    var rect_vertex_memory : *mut void
    var rect_index_buffer : *mut void
    var rect_index_memory : *mut void
    var glyph_vert_module : *mut void
    var glyph_frag_module : *mut void
    var glyph_pipeline_layout : *mut void
    var glyph_pipeline : *mut void
    var glyph_vertex_buffer : *mut void
    var glyph_vertex_memory : *mut void
    var glyph_index_buffer : *mut void
    var glyph_index_memory : *mut void
    var glyph_staging_buffer : *mut void
    var glyph_staging_memory : *mut void
    var atlas_images : [16]*mut void
    var atlas_memories : [16]*mut void
    var atlas_views : [16]*mut void
    var glyph_descriptor_sets : [16]*mut void
    var atlas_page_count : u32
    var glyph_sampler : *mut void
    var glyph_descriptor_layout : *mut void
    var glyph_descriptor_pool : *mut void
    var image_vert_module : *mut void
    var image_frag_module : *mut void
    var image_pipeline_layout : *mut void
    var image_pipeline : *mut void
    var image_vertex_buffer : *mut void
    var image_vertex_memory : *mut void
    var image_index_buffer : *mut void
    var image_index_memory : *mut void
    var image_staging_buffer : *mut void
    var image_staging_memory : *mut void
    var source_images : [16]*mut void
    var source_memories : [16]*mut void
    var source_views : [16]*mut void
    var image_descriptor_sets : [16]*mut void
    var source_count : u32
    var near_sampler : *mut void
    var linear_sampler : *mut void
    var image_descriptor_layout : *mut void
    var image_descriptor_pool : *mut void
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
            if(self.rect_pipeline != null && self.fns.destroy_pipeline != null) {
                self.fns.destroy_pipeline(self.device, self.rect_pipeline, null)
            }
            if(self.glyph_pipeline != null && self.fns.destroy_pipeline != null) {
                self.fns.destroy_pipeline(self.device, self.glyph_pipeline, null)
            }
            if(self.image_pipeline != null && self.fns.destroy_pipeline != null) {
                self.fns.destroy_pipeline(self.device, self.image_pipeline, null)
            }
            if(self.rect_pipeline_layout != null &&
               self.fns.destroy_pipeline_layout != null) {
                self.fns.destroy_pipeline_layout(self.device, self.rect_pipeline_layout, null)
            }
            if(self.glyph_pipeline_layout != null &&
               self.fns.destroy_pipeline_layout != null) {
                self.fns.destroy_pipeline_layout(self.device, self.glyph_pipeline_layout, null)
            }
            if(self.image_pipeline_layout != null &&
               self.fns.destroy_pipeline_layout != null) {
                self.fns.destroy_pipeline_layout(self.device, self.image_pipeline_layout, null)
            }
            if(self.rect_frag_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.rect_frag_module, null)
            }
            if(self.rect_vert_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.rect_vert_module, null)
            }
            if(self.glyph_frag_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.glyph_frag_module, null)
            }
            if(self.glyph_vert_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.glyph_vert_module, null)
            }
            if(self.image_frag_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.image_frag_module, null)
            }
            if(self.image_vert_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.image_vert_module, null)
            }
            if(self.glyph_descriptor_pool != null &&
               self.fns.destroy_descriptor_pool != null) {
                self.fns.destroy_descriptor_pool(self.device, self.glyph_descriptor_pool, null)
            }
            if(self.image_descriptor_pool != null &&
               self.fns.destroy_descriptor_pool != null) {
                self.fns.destroy_descriptor_pool(self.device, self.image_descriptor_pool, null)
            }
            if(self.glyph_descriptor_layout != null &&
               self.fns.destroy_descriptor_set_layout != null) {
                self.fns.destroy_descriptor_set_layout(self.device, self.glyph_descriptor_layout, null)
            }
            if(self.image_descriptor_layout != null &&
               self.fns.destroy_descriptor_set_layout != null) {
                self.fns.destroy_descriptor_set_layout(self.device, self.image_descriptor_layout, null)
            }
            if(self.glyph_sampler != null && self.fns.destroy_sampler != null) {
                self.fns.destroy_sampler(self.device, self.glyph_sampler, null)
            }
            if(self.near_sampler != null && self.fns.destroy_sampler != null) {
                self.fns.destroy_sampler(self.device, self.near_sampler, null)
            }
            if(self.linear_sampler != null && self.fns.destroy_sampler != null) {
                self.fns.destroy_sampler(self.device, self.linear_sampler, null)
            }
            if(self.fence != null && self.fns.destroy_fence != null) {
                self.fns.destroy_fence(self.device, self.fence, null)
            }
            if(self.pool != null && self.fns.destroy_command_pool != null) {
                self.fns.destroy_command_pool(self.device, self.pool, null)
            }
            if(self.rect_vertex_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.rect_vertex_buffer, null)
            }
            if(self.rect_vertex_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.rect_vertex_memory, null)
            }
            if(self.rect_index_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.rect_index_buffer, null)
            }
            if(self.rect_index_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.rect_index_memory, null)
            }
            if(self.glyph_vertex_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.glyph_vertex_buffer, null)
            }
            if(self.glyph_vertex_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.glyph_vertex_memory, null)
            }
            if(self.glyph_index_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.glyph_index_buffer, null)
            }
            if(self.glyph_index_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.glyph_index_memory, null)
            }
            if(self.glyph_staging_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.glyph_staging_buffer, null)
            }
            if(self.glyph_staging_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.glyph_staging_memory, null)
            }
            if(self.image_vertex_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.image_vertex_buffer, null)
            }
            if(self.image_vertex_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.image_vertex_memory, null)
            }
            if(self.image_index_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.image_index_buffer, null)
            }
            if(self.image_index_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.image_index_memory, null)
            }
            if(self.image_staging_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.image_staging_buffer, null)
            }
            if(self.image_staging_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.image_staging_memory, null)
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
            var ai : u32 = 0u32
            while(ai < self.atlas_page_count) {
                if(self.atlas_views[ai as usize] != null && self.fns.destroy_image_view != null) {
                    self.fns.destroy_image_view(self.device, self.atlas_views[ai as usize], null)
                }
                ai = ai + 1u32
            }
            var si : u32 = 0u32
            while(si < self.source_count) {
                if(self.source_views[si as usize] != null && self.fns.destroy_image_view != null) {
                    self.fns.destroy_image_view(self.device, self.source_views[si as usize], null)
                }
                si = si + 1u32
            }
            if(self.view != null && self.fns.destroy_image_view != null) {
                self.fns.destroy_image_view(self.device, self.view, null)
            }
            if(self.render_pass != null && self.fns.destroy_render_pass != null) {
                self.fns.destroy_render_pass(self.device, self.render_pass, null)
            }
            var aj : u32 = 0u32
            while(aj < self.atlas_page_count) {
                if(self.atlas_images[aj as usize] != null && self.fns.destroy_image != null) {
                    self.fns.destroy_image(self.device, self.atlas_images[aj as usize], null)
                }
                if(self.atlas_memories[aj as usize] != null && self.fns.free_memory != null) {
                    self.fns.free_memory(self.device, self.atlas_memories[aj as usize], null)
                }
                aj = aj + 1u32
            }
            var sj : u32 = 0u32
            while(sj < self.source_count) {
                if(self.source_images[sj as usize] != null && self.fns.destroy_image != null) {
                    self.fns.destroy_image(self.device, self.source_images[sj as usize], null)
                }
                if(self.source_memories[sj as usize] != null && self.fns.free_memory != null) {
                    self.fns.free_memory(self.device, self.source_memories[sj as usize], null)
                }
                sj = sj + 1u32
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

public func vulkan_scene_layout_ok() : bool {
    return vulkan_probe_layout_ok() && vulkan_offscreen_layout_ok() &&
           vulkan_pipeline_layout_ok() && vulkan_texture_layout_ok() &&
           vulkan_rect_layout_ok() && vulkan_glyph_layout_ok() &&
           vulkan_image_layout_ok()
}

func scene_image_barrier(ctx : &VkSceneContext, cmd : *mut void, image : *mut void,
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

func scene_device_functions_ok(fns : &VkDeviceFunctions) : bool {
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
           fns.cmd_copy_buffer_to_image != null && fns.create_buffer != null &&
           fns.destroy_buffer != null && fns.get_buffer_memory_requirements != null &&
           fns.bind_buffer_memory != null && fns.create_fence != null &&
           fns.destroy_fence != null && fns.queue_submit != null &&
           fns.wait_for_fences != null && fns.map_memory != null &&
           fns.unmap_memory != null && fns.flush_mapped_memory_ranges != null &&
           fns.invalidate_mapped_memory_ranges != null &&
           fns.create_shader_module != null && fns.destroy_shader_module != null &&
           fns.create_sampler != null && fns.destroy_sampler != null &&
           fns.create_descriptor_set_layout != null &&
           fns.destroy_descriptor_set_layout != null &&
           fns.create_descriptor_pool != null && fns.destroy_descriptor_pool != null &&
           fns.allocate_descriptor_sets != null && fns.update_descriptor_sets != null &&
           fns.create_pipeline_layout != null && fns.destroy_pipeline_layout != null &&
           fns.create_graphics_pipelines != null && fns.destroy_pipeline != null &&
           fns.cmd_bind_pipeline != null && fns.cmd_push_constants != null &&
           fns.cmd_bind_vertex_buffers != null && fns.cmd_bind_index_buffer != null &&
           fns.cmd_draw_indexed != null && fns.cmd_set_scissor != null &&
           fns.cmd_bind_descriptor_sets != null
}

// Create a host-visible buffer and bind memory. Returns 0 on success or a
// positive stage code (1=create, 2=requirements/type, 3=allocate, 4=bind).
func scene_make_buffer(ctx : &VkSceneContext,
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

func scene_buffer_error(what : string_view, code : i32) : string {
    var msg = string(what)
    if(code == 1i32) {
        msg.append_view(": vkCreateBuffer failed")
    } else if(code == 2i32) {
        msg.append_view(": no HOST_VISIBLE/COHERENT memory type")
    } else if(code == 3i32) {
        msg.append_view(": vkAllocateMemory failed")
    } else {
        msg.append_view(": vkBindBufferMemory failed")
    }
    return msg
}

// ── shader/pipeline setup helpers ───────────────────────────────────────────

func scene_make_shader_pair(ctx : &mut VkSceneContext,
                            vert_bytes : u32, vert_words : *u32,
                            frag_bytes : u32, frag_words : *u32,
                            inject_bad_shader : bool,
                            out_vert : *mut *mut void, out_frag : *mut *mut void,
                            msg : &mut string) : GpuSceneStatus {
    var bad_spirv_word : u32 = 0xdeadbeefu32
    var sm_info = zeroed<VkShaderModuleCreateInfo>()
    sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
    sm_info.code_size = vert_bytes as usize
    sm_info.p_code = vert_words
    if(inject_bad_shader) {
        sm_info.code_size = 4u
        sm_info.p_code = &raw mut bad_spirv_word
    }
    var result = unsafe(ctx.fns.create_shader_module(ctx.device, &raw mut sm_info,
                                                     null, out_vert))
    if(result != VkResult.Success || unsafe(out_vert[0]) == null) {
        scene_set_msg(msg, scene_vk_message("vkCreateShaderModule(vertex) rejected the SPIR-V",
                               result as i32))
        return GpuSceneStatus.ShaderModuleFailed
    }
    if(inject_bad_shader) {
        scene_set_msg(msg, string("injected invalid SPIR-V was unexpectedly accepted by the driver"))
        return GpuSceneStatus.ShaderInvalid
    }
    sm_info = zeroed<VkShaderModuleCreateInfo>()
    sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
    sm_info.code_size = frag_bytes as usize
    sm_info.p_code = frag_words
    result = unsafe(ctx.fns.create_shader_module(ctx.device, &raw mut sm_info,
                                                 null, out_frag))
    if(result != VkResult.Success || unsafe(out_frag[0]) == null) {
        scene_set_msg(msg, scene_vk_message("vkCreateShaderModule(fragment) rejected the SPIR-V",
                               result as i32))
        return GpuSceneStatus.ShaderModuleFailed
    }
    return GpuSceneStatus.Ok
}

func scene_make_pipeline_layout(ctx : &mut VkSceneContext,
                                descriptor_layout : *mut void,
                                use_descriptor : bool,
                                out_layout : *mut *mut void,
                                msg : &mut string) : GpuSceneStatus {
    var push_range = zeroed<VkPushConstantRange>()
    push_range.stage_flags = VK_SHADER_STAGE_VERTEX_BIT
    push_range.offset = 0u32
    push_range.size = GPU_SCENE_PUSH_BYTES
    var layout_info = zeroed<VkPipelineLayoutCreateInfo>()
    layout_info.s_type = VkStructureType.PipelineLayoutCreateInfo
    if(use_descriptor) {
        layout_info.set_layout_count = 1u32
        layout_info.p_set_layouts = &raw mut descriptor_layout as *void
    }
    layout_info.push_constant_range_count = 1u32
    layout_info.p_push_constant_ranges = &raw mut push_range
    var result = unsafe(ctx.fns.create_pipeline_layout(ctx.device, &raw mut layout_info,
                                                       null, out_layout))
    if(result != VkResult.Success || unsafe(out_layout[0]) == null) {
        scene_set_msg(msg, scene_vk_message("vkCreatePipelineLayout failed", result as i32))
        return GpuSceneStatus.PipelineLayoutFailed
    }
    return GpuSceneStatus.Ok
}

func scene_make_graphics_pipeline(ctx : &mut VkSceneContext,
                                  width : u32, height : u32,
                                  vert_module : *mut void, frag_module : *mut void,
                                  pipeline_layout : *mut void,
                                  vertex_stride : u32,
                                  attributes : *VkVertexInputAttributeDescription,
                                  attribute_count : u32,
                                  inject_bad_pipeline : bool,
                                  out_pipeline : *mut *mut void,
                                  msg : &mut string) : GpuSceneStatus {
    var stages = zeroed<[2]VkPipelineShaderStageCreateInfo>()
    stages[0].s_type = VkStructureType.PipelineShaderStageCreateInfo
    stages[0].stage = VK_SHADER_STAGE_VERTEX_BIT
    stages[0].module = vert_module
    stages[0].p_name = "main\0" as *char
    stages[1].s_type = VkStructureType.PipelineShaderStageCreateInfo
    stages[1].stage = VK_SHADER_STAGE_FRAGMENT_BIT
    stages[1].module = frag_module
    stages[1].p_name = "main\0" as *char

    var binding = zeroed<VkVertexInputBindingDescription>()
    binding.binding = 0u32
    binding.stride = vertex_stride
    binding.input_rate = VK_VERTEX_INPUT_RATE_VERTEX
    var vertex_input = zeroed<VkPipelineVertexInputStateCreateInfo>()
    vertex_input.s_type = VkStructureType.PipelineVertexInputStateCreateInfo
    vertex_input.vertex_binding_description_count = 1u32
    vertex_input.p_vertex_binding_descriptions = &raw mut binding as *void
    vertex_input.vertex_attribute_description_count = attribute_count
    vertex_input.p_vertex_attribute_descriptions = attributes as *void

    var input_assembly = zeroed<VkPipelineInputAssemblyStateCreateInfo>()
    input_assembly.s_type = VkStructureType.PipelineInputAssemblyStateCreateInfo
    input_assembly.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
    if(inject_bad_pipeline) { input_assembly.topology = 0xFFFFFFFFu32 }

    var viewport = zeroed<VkViewport>()
    viewport.x = 0.0f
    viewport.y = 0.0f
    viewport.width = width as float
    viewport.height = height as float
    viewport.min_depth = 0.0f
    viewport.max_depth = 1.0f
    var scissor = zeroed<VkRect2D>()
    scissor.offset.x = 0i32
    scissor.offset.y = 0i32
    scissor.extent.width = width
    scissor.extent.height = height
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
    pipeline_info.layout = pipeline_layout
    pipeline_info.render_pass = ctx.render_pass
    pipeline_info.subpass = 0u32
    pipeline_info.base_pipeline_handle = null
    pipeline_info.base_pipeline_index = -1i32
    var result = unsafe(ctx.fns.create_graphics_pipelines(ctx.device, null, 1u32,
                                                          &raw mut pipeline_info, null,
                                                          out_pipeline))
    if(result != VkResult.Success || unsafe(out_pipeline[0]) == null) {
        scene_set_msg(msg, scene_vk_message("vkCreateGraphicsPipelines failed", result as i32))
        return GpuSceneStatus.PipelineFailed
    }
    if(inject_bad_pipeline) {
        scene_set_msg(msg, string("injected invalid pipeline was unexpectedly accepted by the driver"))
        return GpuSceneStatus.PipelineFailed
    }
    return GpuSceneStatus.Ok
}

func scene_setup_rect_pipeline(ctx : &mut VkSceneContext, width : u32, height : u32,
                               desc : &GpuSceneDesc, msg : &mut string) : GpuSceneStatus {
    var status = scene_make_shader_pair(ctx,
        SPIRV_RECT_VERT_BYTES, &raw SPIRV_RECT_VERT_WORDS[0],
        SPIRV_RECT_FRAG_BYTES, &raw SPIRV_RECT_FRAG_WORDS[0],
        desc.inject_bad_shader, &raw mut ctx.rect_vert_module,
        &raw mut ctx.rect_frag_module, msg)
    if(status != GpuSceneStatus.Ok) { return status }
    status = scene_make_pipeline_layout(ctx, null, false,
                                       &raw mut ctx.rect_pipeline_layout, msg)
    if(status != GpuSceneStatus.Ok) { return status }

    var attributes = zeroed<[2]VkVertexInputAttributeDescription>()
    attributes[0].location = 0u32
    attributes[0].binding = 0u32
    attributes[0].format = VK_FORMAT_R32G32_SFLOAT
    attributes[0].offset = 0u32
    attributes[1].location = 1u32
    attributes[1].binding = 0u32
    attributes[1].format = VK_FORMAT_R32G32B32A32_SFLOAT
    attributes[1].offset = 8u32
    return scene_make_graphics_pipeline(ctx, width, height,
        ctx.rect_vert_module, ctx.rect_frag_module, ctx.rect_pipeline_layout,
        GPU_SCENE_RECT_VERTEX_STRIDE, &raw mut attributes[0], 2u32,
        desc.inject_bad_pipeline, &raw mut ctx.rect_pipeline, msg)
}

func scene_setup_glyph_pipeline(ctx : &mut VkSceneContext, width : u32, height : u32,
                                desc : &GpuSceneDesc, msg : &mut string) : GpuSceneStatus {
    var status = scene_make_shader_pair(ctx,
        SPIRV_GLYPH_VERT_BYTES, &raw SPIRV_GLYPH_VERT_WORDS[0],
        SPIRV_GLYPH_FRAG_BYTES, &raw SPIRV_GLYPH_FRAG_WORDS[0],
        desc.inject_bad_shader, &raw mut ctx.glyph_vert_module,
        &raw mut ctx.glyph_frag_module, msg)
    if(status != GpuSceneStatus.Ok) { return status }
    status = scene_make_pipeline_layout(ctx, ctx.glyph_descriptor_layout, true,
                                       &raw mut ctx.glyph_pipeline_layout, msg)
    if(status != GpuSceneStatus.Ok) { return status }

    var attributes = zeroed<[4]VkVertexInputAttributeDescription>()
    attributes[0].location = 0u32
    attributes[0].binding = 0u32
    attributes[0].format = VK_FORMAT_R32G32_SFLOAT
    attributes[0].offset = 0u32
    attributes[1].location = 1u32
    attributes[1].binding = 0u32
    attributes[1].format = VK_FORMAT_R32G32_SFLOAT
    attributes[1].offset = 8u32
    attributes[2].location = 2u32
    attributes[2].binding = 0u32
    attributes[2].format = VK_FORMAT_R32G32B32A32_SFLOAT
    attributes[2].offset = 16u32
    attributes[3].location = 3u32
    attributes[3].binding = 0u32
    attributes[3].format = VK_FORMAT_R32_SFLOAT
    attributes[3].offset = 32u32
    return scene_make_graphics_pipeline(ctx, width, height,
        ctx.glyph_vert_module, ctx.glyph_frag_module, ctx.glyph_pipeline_layout,
        GPU_SCENE_GLYPH_VERTEX_STRIDE, &raw mut attributes[0], 4u32,
        desc.inject_bad_pipeline, &raw mut ctx.glyph_pipeline, msg)
}

func scene_setup_image_pipeline(ctx : &mut VkSceneContext, width : u32, height : u32,
                                desc : &GpuSceneDesc, msg : &mut string) : GpuSceneStatus {
    var status = scene_make_shader_pair(ctx,
        SPIRV_IMAGE_VERT_BYTES, &raw SPIRV_IMAGE_VERT_WORDS[0],
        SPIRV_IMAGE_FRAG_BYTES, &raw SPIRV_IMAGE_FRAG_WORDS[0],
        desc.inject_bad_shader, &raw mut ctx.image_vert_module,
        &raw mut ctx.image_frag_module, msg)
    if(status != GpuSceneStatus.Ok) { return status }
    status = scene_make_pipeline_layout(ctx, ctx.image_descriptor_layout, true,
                                       &raw mut ctx.image_pipeline_layout, msg)
    if(status != GpuSceneStatus.Ok) { return status }

    var attributes = zeroed<[3]VkVertexInputAttributeDescription>()
    attributes[0].location = 0u32
    attributes[0].binding = 0u32
    attributes[0].format = VK_FORMAT_R32G32_SFLOAT
    attributes[0].offset = 0u32
    attributes[1].location = 1u32
    attributes[1].binding = 0u32
    attributes[1].format = VK_FORMAT_R32G32_SFLOAT
    attributes[1].offset = 8u32
    attributes[2].location = 2u32
    attributes[2].binding = 0u32
    attributes[2].format = VK_FORMAT_R32G32_SFLOAT
    attributes[2].offset = 16u32
    return scene_make_graphics_pipeline(ctx, width, height,
        ctx.image_vert_module, ctx.image_frag_module, ctx.image_pipeline_layout,
        GPU_SCENE_IMAGE_VERTEX_STRIDE, &raw mut attributes[0], 3u32,
        desc.inject_bad_pipeline, &raw mut ctx.image_pipeline, msg)
}

// ── upload + descriptor setup helpers ───────────────────────────────────────

func scene_make_sampler(ctx : &mut VkSceneContext, filter : u32,
                        out_sampler : *mut *mut void, msg : &mut string) : GpuSceneStatus {
    var sampler_info = zeroed<VkSamplerCreateInfo>()
    sampler_info.s_type = VkStructureType.SamplerCreateInfo
    sampler_info.mag_filter = filter
    sampler_info.min_filter = filter
    sampler_info.mipmap_mode = VK_SAMPLER_MIPMAP_MODE_NEAREST
    sampler_info.address_mode_u = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
    sampler_info.address_mode_v = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
    sampler_info.address_mode_w = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
    sampler_info.max_anisotropy = 1.0f
    sampler_info.border_color = VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK
    var result = unsafe(ctx.fns.create_sampler(ctx.device, &raw mut sampler_info,
                                              null, out_sampler))
    if(result != VkResult.Success || unsafe(out_sampler[0]) == null) {
        scene_set_msg(msg, scene_vk_message("vkCreateSampler failed", result as i32))
        return GpuSceneStatus.SamplerFailed
    }
    return GpuSceneStatus.Ok
}

func scene_upload_atlas(ctx : &mut VkSceneContext,
                        memory : &VkPhysicalDeviceMemoryProperties,
                        desc : &GpuSceneDesc,
                        pages : *GpuGlyphPage, order : *u32,
                        used_count : u32, total_bytes : u64,
                        msg : &mut string) : GpuSceneStatus {
    ctx.atlas_page_count = used_count
    var code = scene_make_buffer(ctx, memory, total_bytes,
                                 VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
                                 &raw mut ctx.glyph_staging_buffer,
                                 &raw mut ctx.glyph_staging_memory)
    if(code != 0i32) {
        scene_set_msg(msg, scene_buffer_error("atlas staging buffer", code))
        return GpuSceneStatus.AtlasUploadFailed
    }
    var staging_map : *mut void = null
    var result = unsafe(ctx.fns.map_memory(ctx.device, ctx.glyph_staging_memory,
                                           0u64, VK_WHOLE_SIZE, 0u32,
                                           &raw mut staging_map))
    if(result != VkResult.Success || staging_map == null) {
        scene_set_msg(msg, scene_vk_message("vkMapMemory(atlas staging) failed", result as i32))
        return GpuSceneStatus.AtlasUploadFailed
    }
    ctx.mapped = staging_map
    ctx.mapped_memory = ctx.glyph_staging_memory
    if(desc.inject_bad_atlas_upload) {
        scene_set_msg(msg, string("injected atlas upload failure"))
        return GpuSceneStatus.AtlasUploadFailed
    }
    var offset : u64 = 0u64
    var sp : u32 = 0u32
    while(sp < used_count) {
        var slot = unsafe(order[sp as usize])
        var pg = unsafe(pages[slot as usize])
        unsafe {
            var _copy = memcpy((staging_map as *mut u8) + (offset as usize),
                               pg.pixels.data() as *void, pg.pixels.size())
        }
        offset = offset + (pg.pixels.size() as u64)
        sp = sp + 1u32
    }
    var srange = zeroed<VkMappedMemoryRange>()
    srange.s_type = VkStructureType.MappedMemoryRange
    srange.memory = ctx.glyph_staging_memory
    srange.offset = 0u64
    srange.size = VK_WHOLE_SIZE
    unsafe { var _flush_atlas = ctx.fns.flush_mapped_memory_ranges(ctx.device, 1u32,
                                                             &raw mut srange) }
    unsafe { ctx.fns.unmap_memory(ctx.device, ctx.glyph_staging_memory) }
    ctx.mapped = null
    ctx.mapped_memory = null

    var pi : u32 = 0u32
    while(pi < used_count) {
        var slot = unsafe(order[pi as usize])
        var pg = unsafe(pages[slot as usize])
        var image_info = zeroed<VkImageCreateInfo>()
        image_info.s_type = VkStructureType.ImageCreateInfo
        image_info.image_type = VK_IMAGE_TYPE_2D
        image_info.format = VK_FORMAT_R8_UNORM
        image_info.extent.width = pg.width
        image_info.extent.height = pg.height
        image_info.extent.depth = 1u32
        image_info.mip_levels = 1u32
        image_info.array_layers = 1u32
        image_info.samples = VK_SAMPLE_COUNT_1_BIT
        image_info.tiling = VK_IMAGE_TILING_OPTIMAL
        image_info.usage = VK_IMAGE_USAGE_SAMPLED_BIT |
                           VK_IMAGE_USAGE_TRANSFER_DST_BIT
        image_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        image_info.initial_layout = VK_IMAGE_LAYOUT_UNDEFINED
        result = unsafe(ctx.fns.create_image(ctx.device, &raw mut image_info, null,
                                             &raw mut ctx.atlas_images[pi as usize]))
        if(result != VkResult.Success || ctx.atlas_images[pi as usize] == null) {
            scene_set_msg(msg, scene_vk_message("vkCreateImage(atlas) failed", result as i32))
            return GpuSceneStatus.ImageFailed
        }
        var req = zeroed<VkMemoryRequirements>()
        unsafe { ctx.fns.get_image_memory_requirements(ctx.device, ctx.atlas_images[pi as usize],
                                                       &raw mut req) }
        var mem_type = vulkan_memory_type(memory, req.memory_type_bits,
                                          VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
        if(mem_type < 0i32) {
            scene_set_msg(msg, string("no DEVICE_LOCAL memory type satisfies the atlas image"))
            return GpuSceneStatus.MemoryFailed
        }
        var alloc = zeroed<VkMemoryAllocateInfo>()
        alloc.s_type = VkStructureType.MemoryAllocateInfo
        alloc.allocation_size = req.size
        alloc.memory_type_index = mem_type as u32
        result = unsafe(ctx.fns.allocate_memory(ctx.device, &raw mut alloc, null,
                                                &raw mut ctx.atlas_memories[pi as usize]))
        if(result != VkResult.Success || ctx.atlas_memories[pi as usize] == null) {
            scene_set_msg(msg, scene_vk_message("vkAllocateMemory(atlas) failed", result as i32))
            return GpuSceneStatus.MemoryFailed
        }
        result = unsafe(ctx.fns.bind_image_memory(ctx.device, ctx.atlas_images[pi as usize],
                                                  ctx.atlas_memories[pi as usize], 0u64))
        if(result != VkResult.Success) {
            scene_set_msg(msg, scene_vk_message("vkBindImageMemory(atlas) failed", result as i32))
            return GpuSceneStatus.MemoryFailed
        }
        var view_info = zeroed<VkImageViewCreateInfo>()
        view_info.s_type = VkStructureType.ImageViewCreateInfo
        view_info.image = ctx.atlas_images[pi as usize]
        view_info.view_type = VK_IMAGE_VIEW_TYPE_2D
        view_info.format = VK_FORMAT_R8_UNORM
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
                                                  &raw mut ctx.atlas_views[pi as usize]))
        if(result != VkResult.Success || ctx.atlas_views[pi as usize] == null) {
            scene_set_msg(msg, scene_vk_message("vkCreateImageView(atlas) failed", result as i32))
            return GpuSceneStatus.ImageFailed
        }
        pi = pi + 1u32
    }
    return GpuSceneStatus.Ok
}

func scene_setup_glyph_descriptor(ctx : &mut VkSceneContext, desc : &GpuSceneDesc,
                                  used_count : u32,
                                  msg : &mut string) : GpuSceneStatus {
    if(desc.inject_bad_sampler) {
        var bad = zeroed<VkSamplerCreateInfo>()
        bad.s_type = VkStructureType.SamplerCreateInfo
        bad.mag_filter = 99u32
        bad.min_filter = 99u32
        bad.mipmap_mode = 99u32
        bad.address_mode_u = 99u32
        bad.address_mode_v = 99u32
        bad.address_mode_w = 99u32
        var r = unsafe(ctx.fns.create_sampler(ctx.device, &raw mut bad, null,
                                             &raw mut ctx.glyph_sampler))
        if(r != VkResult.Success || ctx.glyph_sampler == null) {
            scene_set_msg(msg, scene_vk_message("vkCreateSampler(glyph) failed", r as i32))
            return GpuSceneStatus.SamplerFailed
        }
        scene_set_msg(msg, string("injected invalid sampler was unexpectedly accepted by the driver"))
        return GpuSceneStatus.SamplerFailed
    }
    var status = scene_make_sampler(ctx, VK_FILTER_NEAREST,
                                    &raw mut ctx.glyph_sampler, msg)
    if(status != GpuSceneStatus.Ok) { return status }

    var binding = zeroed<VkDescriptorSetLayoutBinding>()
    binding.binding = 0u32
    binding.descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    if(desc.inject_bad_descriptor) {
        binding.descriptor_type = 0xFFFFFFFFu32
    }
    binding.descriptor_count = 1u32
    binding.stage_flags = VK_SHADER_STAGE_FRAGMENT_BIT
    var layout_info = zeroed<VkDescriptorSetLayoutCreateInfo>()
    layout_info.s_type = VkStructureType.DescriptorSetLayoutCreateInfo
    layout_info.binding_count = 1u32
    layout_info.p_bindings = &raw mut binding
    var result = unsafe(ctx.fns.create_descriptor_set_layout(ctx.device,
        &raw mut layout_info, null, &raw mut ctx.glyph_descriptor_layout))
    if(result != VkResult.Success || ctx.glyph_descriptor_layout == null) {
        scene_set_msg(msg, scene_vk_message("vkCreateDescriptorSetLayout(glyph) failed", result as i32))
        return GpuSceneStatus.DescriptorFailed
    }
    if(desc.inject_bad_descriptor) {
        scene_set_msg(msg, string("injected invalid descriptor was unexpectedly accepted by the driver"))
        return GpuSceneStatus.DescriptorFailed
    }
    var pool_size = zeroed<VkDescriptorPoolSize>()
    pool_size.type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    pool_size.descriptor_count = used_count
    var pool_info = zeroed<VkDescriptorPoolCreateInfo>()
    pool_info.s_type = VkStructureType.DescriptorPoolCreateInfo
    pool_info.max_sets = used_count
    pool_info.pool_size_count = 1u32
    pool_info.p_pool_sizes = &raw mut pool_size
    result = unsafe(ctx.fns.create_descriptor_pool(ctx.device, &raw mut pool_info,
                                                   null, &raw mut ctx.glyph_descriptor_pool))
    if(result != VkResult.Success || ctx.glyph_descriptor_pool == null) {
        scene_set_msg(msg, scene_vk_message("vkCreateDescriptorPool(glyph) failed", result as i32))
        return GpuSceneStatus.DescriptorFailed
    }
    var set_layouts = zeroed<[16]*mut void>()
    var sl : u32 = 0u32
    while(sl < used_count) {
        set_layouts[sl as usize] = ctx.glyph_descriptor_layout
        sl = sl + 1u32
    }
    var alloc_info = zeroed<VkDescriptorSetAllocateInfo>()
    alloc_info.s_type = VkStructureType.DescriptorSetAllocateInfo
    alloc_info.descriptor_pool = ctx.glyph_descriptor_pool
    alloc_info.descriptor_set_count = used_count
    alloc_info.p_set_layouts = &raw mut set_layouts[0]
    result = unsafe(ctx.fns.allocate_descriptor_sets(ctx.device, &raw mut alloc_info,
                                                     &raw mut ctx.glyph_descriptor_sets[0]))
    if(result != VkResult.Success || ctx.glyph_descriptor_sets[0] == null) {
        scene_set_msg(msg, scene_vk_message("vkAllocateDescriptorSets(glyph) failed", result as i32))
        return GpuSceneStatus.DescriptorFailed
    }
    var dt : u32 = 0u32
    while(dt < used_count) {
        var image_info = zeroed<VkDescriptorImageInfo>()
        image_info.sampler = ctx.glyph_sampler
        image_info.image_view = ctx.atlas_views[dt as usize]
        image_info.image_layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
        var write = zeroed<VkWriteDescriptorSet>()
        write.s_type = VkStructureType.WriteDescriptorSet
        write.dst_set = ctx.glyph_descriptor_sets[dt as usize]
        write.dst_binding = 0u32
        write.descriptor_count = 1u32
        write.descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
        write.p_image_info = &raw mut image_info
        unsafe { ctx.fns.update_descriptor_sets(ctx.device, 1u32, &raw mut write, 0u32, null) }
        dt = dt + 1u32
    }
    return GpuSceneStatus.Ok
}

func scene_upload_sources(ctx : &mut VkSceneContext,
                          memory : &VkPhysicalDeviceMemoryProperties,
                          desc : &GpuSceneDesc,
                          sources : *GpuImageSource, order : *u32,
                          used_count : u32, total_bytes : u64,
                          msg : &mut string) : GpuSceneStatus {
    ctx.source_count = used_count
    var code = scene_make_buffer(ctx, memory, total_bytes,
                                 VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
                                 &raw mut ctx.image_staging_buffer,
                                 &raw mut ctx.image_staging_memory)
    if(code != 0i32) {
        scene_set_msg(msg, scene_buffer_error("source staging buffer", code))
        return GpuSceneStatus.SourceUploadFailed
    }
    var staging_map : *mut void = null
    var result = unsafe(ctx.fns.map_memory(ctx.device, ctx.image_staging_memory,
                                           0u64, VK_WHOLE_SIZE, 0u32,
                                           &raw mut staging_map))
    if(result != VkResult.Success || staging_map == null) {
        scene_set_msg(msg, scene_vk_message("vkMapMemory(source staging) failed", result as i32))
        return GpuSceneStatus.SourceUploadFailed
    }
    ctx.mapped = staging_map
    ctx.mapped_memory = ctx.image_staging_memory
    if(desc.inject_bad_source_upload) {
        scene_set_msg(msg, string("injected source upload failure"))
        return GpuSceneStatus.SourceUploadFailed
    }
    var offset : u64 = 0u64
    var sp : u32 = 0u32
    while(sp < used_count) {
        var slot = unsafe(order[sp as usize])
        var src_e = unsafe(sources[slot as usize])
        var dst : *mut u8 = null
        unsafe { dst = (staging_map as *mut u8) + (offset as usize) }
        var src = src_e.pixels.data()
        var ch = src_e.channels
        var count = src_e.width * src_e.height
        var p : u32 = 0u32
        while(p < count) {
            var si = (p as size_t) * (ch as size_t)
            var r : u32 = 0u32
            var g : u32 = 0u32
            var b : u32 = 0u32
            var a : u32 = 0u32
            if(ch == 1u32) {
                var s0 = unsafe(src[si] as u32)
                r = s0; g = s0; b = s0; a = 255u32
            } else if(ch == 2u32) {
                var s0 = unsafe(src[si] as u32)
                var s1 = unsafe(src[si + 1u] as u32)
                r = s0; g = s0; b = s0; a = s1
            } else if(ch == 3u32) {
                var s0 = unsafe(src[si] as u32)
                var s1 = unsafe(src[si + 1u] as u32)
                var s2 = unsafe(src[si + 2u] as u32)
                r = s0; g = s1; b = s2; a = 255u32
            } else {
                var s0 = unsafe(src[si] as u32)
                var s1 = unsafe(src[si + 1u] as u32)
                var s2 = unsafe(src[si + 2u] as u32)
                var s3 = unsafe(src[si + 3u] as u32)
                r = s0; g = s1; b = s2; a = s3
            }
            var o = (p as size_t) * 4u
            unsafe {
                dst[o] = ((r * a) / 255u32) as u8
                dst[o + 1u] = ((g * a) / 255u32) as u8
                dst[o + 2u] = ((b * a) / 255u32) as u8
                dst[o + 3u] = a as u8
            }
            p = p + 1u32
        }
        offset = offset + ((src_e.width as u64) * (src_e.height as u64) * 4u64)
        sp = sp + 1u32
    }
    var srange = zeroed<VkMappedMemoryRange>()
    srange.s_type = VkStructureType.MappedMemoryRange
    srange.memory = ctx.image_staging_memory
    srange.offset = 0u64
    srange.size = VK_WHOLE_SIZE
    unsafe { var _flush_source = ctx.fns.flush_mapped_memory_ranges(ctx.device, 1u32,
                                                             &raw mut srange) }
    unsafe { ctx.fns.unmap_memory(ctx.device, ctx.image_staging_memory) }
    ctx.mapped = null
    ctx.mapped_memory = null

    var pi : u32 = 0u32
    while(pi < used_count) {
        var slot = unsafe(order[pi as usize])
        var src_e = unsafe(sources[slot as usize])
        var image_info = zeroed<VkImageCreateInfo>()
        image_info.s_type = VkStructureType.ImageCreateInfo
        image_info.image_type = VK_IMAGE_TYPE_2D
        image_info.format = VK_FORMAT_R8G8B8A8_UNORM
        image_info.extent.width = src_e.width
        image_info.extent.height = src_e.height
        image_info.extent.depth = 1u32
        image_info.mip_levels = 1u32
        image_info.array_layers = 1u32
        image_info.samples = VK_SAMPLE_COUNT_1_BIT
        image_info.tiling = VK_IMAGE_TILING_OPTIMAL
        image_info.usage = VK_IMAGE_USAGE_SAMPLED_BIT |
                           VK_IMAGE_USAGE_TRANSFER_DST_BIT
        image_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        image_info.initial_layout = VK_IMAGE_LAYOUT_UNDEFINED
        result = unsafe(ctx.fns.create_image(ctx.device, &raw mut image_info, null,
                                             &raw mut ctx.source_images[pi as usize]))
        if(result != VkResult.Success || ctx.source_images[pi as usize] == null) {
            scene_set_msg(msg, scene_vk_message("vkCreateImage(source) failed", result as i32))
            return GpuSceneStatus.ImageFailed
        }
        var req = zeroed<VkMemoryRequirements>()
        unsafe { ctx.fns.get_image_memory_requirements(ctx.device, ctx.source_images[pi as usize],
                                                       &raw mut req) }
        var mem_type = vulkan_memory_type(memory, req.memory_type_bits,
                                          VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
        if(mem_type < 0i32) {
            scene_set_msg(msg, string("no DEVICE_LOCAL memory type satisfies the source image"))
            return GpuSceneStatus.MemoryFailed
        }
        var alloc = zeroed<VkMemoryAllocateInfo>()
        alloc.s_type = VkStructureType.MemoryAllocateInfo
        alloc.allocation_size = req.size
        alloc.memory_type_index = mem_type as u32
        result = unsafe(ctx.fns.allocate_memory(ctx.device, &raw mut alloc, null,
                                                &raw mut ctx.source_memories[pi as usize]))
        if(result != VkResult.Success || ctx.source_memories[pi as usize] == null) {
            scene_set_msg(msg, scene_vk_message("vkAllocateMemory(source) failed", result as i32))
            return GpuSceneStatus.MemoryFailed
        }
        result = unsafe(ctx.fns.bind_image_memory(ctx.device, ctx.source_images[pi as usize],
                                                  ctx.source_memories[pi as usize], 0u64))
        if(result != VkResult.Success) {
            scene_set_msg(msg, scene_vk_message("vkBindImageMemory(source) failed", result as i32))
            return GpuSceneStatus.MemoryFailed
        }
        var view_info = zeroed<VkImageViewCreateInfo>()
        view_info.s_type = VkStructureType.ImageViewCreateInfo
        view_info.image = ctx.source_images[pi as usize]
        view_info.view_type = VK_IMAGE_VIEW_TYPE_2D
        view_info.format = VK_FORMAT_R8G8B8A8_UNORM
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
                                                  &raw mut ctx.source_views[pi as usize]))
        if(result != VkResult.Success || ctx.source_views[pi as usize] == null) {
            scene_set_msg(msg, scene_vk_message("vkCreateImageView(source) failed", result as i32))
            return GpuSceneStatus.ImageFailed
        }
        pi = pi + 1u32
    }
    return GpuSceneStatus.Ok
}

func scene_setup_image_descriptor(ctx : &mut VkSceneContext, desc : &GpuSceneDesc,
                                  used_count : u32,
                                  msg : &mut string) : GpuSceneStatus {
    if(desc.inject_bad_sampler) {
        var bad = zeroed<VkSamplerCreateInfo>()
        bad.s_type = VkStructureType.SamplerCreateInfo
        bad.mag_filter = 99u32
        bad.min_filter = 99u32
        bad.mipmap_mode = 99u32
        bad.address_mode_u = 99u32
        bad.address_mode_v = 99u32
        bad.address_mode_w = 99u32
        var r = unsafe(ctx.fns.create_sampler(ctx.device, &raw mut bad, null,
                                             &raw mut ctx.near_sampler))
        if(r != VkResult.Success || ctx.near_sampler == null) {
            scene_set_msg(msg, scene_vk_message("vkCreateSampler(nearest) failed", r as i32))
            return GpuSceneStatus.SamplerFailed
        }
        scene_set_msg(msg, string("injected invalid sampler was unexpectedly accepted by the driver"))
        return GpuSceneStatus.SamplerFailed
    }
    var status = scene_make_sampler(ctx, VK_FILTER_NEAREST,
                                    &raw mut ctx.near_sampler, msg)
    if(status != GpuSceneStatus.Ok) { return status }
    status = scene_make_sampler(ctx, VK_FILTER_LINEAR,
                                &raw mut ctx.linear_sampler, msg)
    if(status != GpuSceneStatus.Ok) { return status }

    var bindings = zeroed<[2]VkDescriptorSetLayoutBinding>()
    bindings[0].binding = 0u32
    bindings[0].descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    if(desc.inject_bad_descriptor) {
        bindings[0].descriptor_type = 0xFFFFFFFFu32
    }
    bindings[0].descriptor_count = 1u32
    bindings[0].stage_flags = VK_SHADER_STAGE_FRAGMENT_BIT
    bindings[1].binding = 1u32
    bindings[1].descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    if(desc.inject_bad_descriptor) {
        bindings[1].descriptor_type = 0xFFFFFFFFu32
    }
    bindings[1].descriptor_count = 1u32
    bindings[1].stage_flags = VK_SHADER_STAGE_FRAGMENT_BIT
    var layout_info = zeroed<VkDescriptorSetLayoutCreateInfo>()
    layout_info.s_type = VkStructureType.DescriptorSetLayoutCreateInfo
    layout_info.binding_count = 2u32
    layout_info.p_bindings = &raw mut bindings[0]
    var result = unsafe(ctx.fns.create_descriptor_set_layout(ctx.device,
        &raw mut layout_info, null, &raw mut ctx.image_descriptor_layout))
    if(result != VkResult.Success || ctx.image_descriptor_layout == null) {
        scene_set_msg(msg, scene_vk_message("vkCreateDescriptorSetLayout(image) failed", result as i32))
        return GpuSceneStatus.DescriptorFailed
    }
    if(desc.inject_bad_descriptor) {
        scene_set_msg(msg, string("injected invalid descriptor was unexpectedly accepted by the driver"))
        return GpuSceneStatus.DescriptorFailed
    }
    var pool_size = zeroed<VkDescriptorPoolSize>()
    pool_size.type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    pool_size.descriptor_count = used_count * 2u32
    var pool_info = zeroed<VkDescriptorPoolCreateInfo>()
    pool_info.s_type = VkStructureType.DescriptorPoolCreateInfo
    pool_info.max_sets = used_count
    pool_info.pool_size_count = 1u32
    pool_info.p_pool_sizes = &raw mut pool_size
    result = unsafe(ctx.fns.create_descriptor_pool(ctx.device, &raw mut pool_info,
                                                   null, &raw mut ctx.image_descriptor_pool))
    if(result != VkResult.Success || ctx.image_descriptor_pool == null) {
        scene_set_msg(msg, scene_vk_message("vkCreateDescriptorPool(image) failed", result as i32))
        return GpuSceneStatus.DescriptorFailed
    }
    var set_layouts = zeroed<[16]*mut void>()
    var sl : u32 = 0u32
    while(sl < used_count) {
        set_layouts[sl as usize] = ctx.image_descriptor_layout
        sl = sl + 1u32
    }
    var alloc_info = zeroed<VkDescriptorSetAllocateInfo>()
    alloc_info.s_type = VkStructureType.DescriptorSetAllocateInfo
    alloc_info.descriptor_pool = ctx.image_descriptor_pool
    alloc_info.descriptor_set_count = used_count
    alloc_info.p_set_layouts = &raw mut set_layouts[0]
    result = unsafe(ctx.fns.allocate_descriptor_sets(ctx.device, &raw mut alloc_info,
                                                     &raw mut ctx.image_descriptor_sets[0]))
    if(result != VkResult.Success || ctx.image_descriptor_sets[0] == null) {
        scene_set_msg(msg, scene_vk_message("vkAllocateDescriptorSets(image) failed", result as i32))
        return GpuSceneStatus.DescriptorFailed
    }
    var dt : u32 = 0u32
    while(dt < used_count) {
        var images = zeroed<[2]VkDescriptorImageInfo>()
        images[0].sampler = ctx.near_sampler
        images[0].image_view = ctx.source_views[dt as usize]
        images[0].image_layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
        images[1].sampler = ctx.linear_sampler
        images[1].image_view = ctx.source_views[dt as usize]
        images[1].image_layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
        var writes = zeroed<[2]VkWriteDescriptorSet>()
        writes[0].s_type = VkStructureType.WriteDescriptorSet
        writes[0].dst_set = ctx.image_descriptor_sets[dt as usize]
        writes[0].dst_binding = 0u32
        writes[0].descriptor_count = 1u32
        writes[0].descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
        writes[0].p_image_info = &raw mut images[0]
        writes[1].s_type = VkStructureType.WriteDescriptorSet
        writes[1].dst_set = ctx.image_descriptor_sets[dt as usize]
        writes[1].dst_binding = 1u32
        writes[1].descriptor_count = 1u32
        writes[1].descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
        writes[1].p_image_info = &raw mut images[1]
        unsafe { ctx.fns.update_descriptor_sets(ctx.device, 2u32, &raw mut writes[0],
                                                0u32, null) }
        dt = dt + 1u32
    }
    return GpuSceneStatus.Ok
}

// ── scene op validation helpers ─────────────────────────────────────────────

func scene_op_scalable(op : &GpuSceneOp, scale : float) : bool {
    var dst = op.dst
    if(!scene_rect_finite(dst) || dst.w <= 0.0f || dst.h <= 0.0f) {
        return false
    }
    var x0 = dst.x * scale
    var y0 = dst.y * scale
    var x1 = (dst.x + dst.w) * scale
    var y1 = (dst.y + dst.h) * scale
    return scene_is_finite(x0) && scene_is_finite(y0) &&
           scene_is_finite(x1) && scene_is_finite(y1)
}

func scene_op_drawable(op : &GpuSceneOp, scale : float) : bool {
    switch(op.kind) {
        GpuSceneOpKind.Rect => {
            var a = scene_color_channel(op.color.a) * scene_clamp_unit(op.opacity)
            if(a <= 0.0f) { return false }
            return scene_op_scalable(op, scale)
        }
        GpuSceneOpKind.Glyph => {
            var a = scene_color_channel(op.color.a) * scene_clamp_unit(op.opacity)
            if(a <= 0.0f) { return false }
            if(!scene_is_finite(op.u0) || !scene_is_finite(op.v0) ||
               !scene_is_finite(op.u1) || !scene_is_finite(op.v1)) {
                return false
            }
            return scene_op_scalable(op, scale)
        }
        GpuSceneOpKind.Image => {
            if(scene_clamp_unit(op.opacity) <= 0.0f) { return false }
            if(!scene_rect_finite(op.src) || op.src.w <= 0.0f || op.src.h <= 0.0f) {
                return false
            }
            if(op.filter != ImageFilter.Nearest && op.filter != ImageFilter.Bilinear) {
                return false
            }
            return scene_op_scalable(op, scale)
        }
        default => return false
    }
}

func scene_glyph_format_supported(props : &VkFormatProperties) : bool {
    var required = VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT |
                   VK_FORMAT_FEATURE_TRANSFER_DST_BIT
    return (props.optimal_tiling_features & required) == required
}

func scene_image_format_supported(props : &VkFormatProperties) : bool {
    var required = VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT |
                   VK_FORMAT_FEATURE_TRANSFER_DST_BIT
    return (props.optimal_tiling_features & required) == required
}

// Compute the clamped integer device scissor for one operation. Returns a
// zero rect for an empty clip); the caller skips the draw but still consumes
// the prepared vertex/index slot.
func scene_op_scissor(op : &GpuSceneOp, width : u32, height : u32) : Rect {
    var x0 = 0i32
    var y0 = 0i32
    var x1 = width as i32
    var y1 = height as i32
    if(op.has_clip) {
        x0 = scene_floor(op.clip.x)
        y0 = scene_floor(op.clip.y)
        x1 = scene_ceil(op.clip.x + op.clip.w)
        y1 = scene_ceil(op.clip.y + op.clip.h)
        if(x0 < 0i32) { x0 = 0i32 }
        if(y0 < 0i32) { y0 = 0i32 }
        if(x1 > (width as i32)) { x1 = width as i32 }
        if(y1 > (height as i32)) { y1 = height as i32 }
    }
    if(x1 <= x0 || y1 <= y0) { return Rect.zero() }
    return Rect.new(x0 as float, y0 as float, (x1 - x0) as float, (y1 - y0) as float)
}

// ── real scene compositor ───────────────────────────────────────────────────

// Real ordered rect -> glyph/image compositor into one offscreen target.
//
// `atlas_pixels` is the single R8 atlas page (needed only when a drawable glyph
// op exists); `image_source` is the single straight source image (needed only
// when a drawable image op exists). All drawable ops are composited in vector
// order into one CLEAR render pass/one command buffer; each op uses the
// existing rect/glyph/image SPIR-V pipeline and its own integer scissor clip.
// On any typed failure the pixel buffer is empty.
// Multi-page / multi-source scene entry point. `atlas_pages` and
// `image_sources` are additive page/source tables; ops reference entries by id.
// Existing single-page/single-source callers keep using scene_draw below.
public func scene_draw_pages(desc : &GpuSceneDesc,
                             atlas_pages : &[GpuGlyphPage],
                             image_sources : &[GpuImageSource],
                             ops : &[GpuSceneOp]) : GpuSceneResult {
    return scene_draw_impl(desc, atlas_pages.data(), atlas_pages.size() as u32,
                           image_sources.data(), image_sources.size() as u32, ops)
}

// Existing single-page/single-source scene entry point (unchanged API).
public func scene_draw(desc : &GpuSceneDesc, atlas_pixels : &[u8],
                       image_source : &[u8], ops : &[GpuSceneOp]) : GpuSceneResult {
    var one_page = GpuGlyphPage {
        page : desc.atlas_page, width : desc.atlas_width, height : desc.atlas_height,
        pixels : atlas_pixels
    }
    var one_source = GpuImageSource {
        source : desc.source_id, width : desc.source_width,
        height : desc.source_height, channels : desc.source_channels,
        pixels : image_source
    }
    return scene_draw_impl(desc, &raw mut one_page, 1u32, &raw mut one_source, 1u32, ops)
}

func scene_draw_impl(desc : &GpuSceneDesc,
                     atlas_pages : *GpuGlyphPage, atlas_page_count : u32,
                     image_sources : *GpuImageSource, source_count : u32,
                     ops : &[GpuSceneOp]) : GpuSceneResult {
    var started = std::chrono::Instant.now()
    var out = GpuSceneResult.empty()

    var required64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32) {
        scene_fail(&mut out, GpuSceneStatus.InvalidArgument,
                   "width and height must be non-zero", &started)
        return out
    }
    if(required64 > 0xFFFFFFFFu64) {
        scene_fail(&mut out, GpuSceneStatus.Overflow,
                   "target byte count exceeds the 32-bit result bound", &started)
        return out
    }
    if(desc.width > SCENE_MAX_DIMENSION || desc.height > SCENE_MAX_DIMENSION) {
        scene_fail(&mut out, GpuSceneStatus.InvalidArgument,
                   "target exceeds the supported 16384x16384 bound", &started)
        return out
    }
    if(ops.size() > (GPU_SCENE_MAX_COUNT as usize)) {
        scene_fail(&mut out, GpuSceneStatus.CountTooLarge,
                   "scene op count exceeds GPU_SCENE_MAX_COUNT", &started)
        return out
    }
    if(atlas_page_count > GPU_GLYPH_MAX_PAGES || source_count > GPU_IMAGE_MAX_SOURCES) {
        scene_fail(&mut out, GpuSceneStatus.CountTooLarge,
                   "scene atlas/source table exceeds supported capacity", &started)
        return out
    }

    var scale = desc.scale
    if(!scene_is_finite(scale) || scale <= 0.0f) { scale = 1.0f }

    var required = required64 as u32
    out.bytes = required
    out.ops_total = ops.size() as u32
    out.scale = scale
    out.atlas_page = desc.atlas_page
    out.atlas_width = desc.atlas_width
    out.atlas_height = desc.atlas_height
    out.source_id = desc.source_id
    out.source_width = desc.source_width
    out.source_height = desc.source_height
    out.source_channels = desc.source_channels
    out.pixels.resize(required64 as usize)

    var atlas_used = zeroed<[16]bool>()
    var atlas_order = zeroed<[16]u32>()
    var atlas_desc_of_slot = zeroed<[16]i32>()
    var atlas_offsets = zeroed<[16]u64>()
    var used_atlas : u32 = 0u32
    var total_atlas_bytes : u64 = 0u64
    var source_used = zeroed<[16]bool>()
    var source_order = zeroed<[16]u32>()
    var source_desc_of_slot = zeroed<[16]i32>()
    var source_offsets = zeroed<[16]u64>()
    var used_sources : u32 = 0u32
    var total_source_upload : u64 = 0u64

    // Validate ops, clips, page/source ids and drawability before touching the
    // loader/device. This mirrors the individual batches' skip semantics.
    var rect_kept : u32 = 0u32
    var glyph_kept : u32 = 0u32
    var image_kept : u32 = 0u32
    var skipped : u32 = 0u32
    var with_clip : u32 = 0u32
    var need_atlas = false
    var need_source = false
    var i : size_t = 0u
    while(i < ops.size()) {
        var op = unsafe(ops.data()[i])
        switch(op.kind) {
            GpuSceneOpKind.Rect => { out.rect_ops = out.rect_ops + 1u32 }
            GpuSceneOpKind.Glyph => { out.glyph_ops = out.glyph_ops + 1u32 }
            GpuSceneOpKind.Image => { out.image_ops = out.image_ops + 1u32 }
            default => { }
        }
        if(op.has_clip) {
            if(!scene_rect_finite(op.clip) || op.clip.w < 0.0f || op.clip.h < 0.0f) {
                scene_fail(&mut out, GpuSceneStatus.InvalidClip,
                           "scene op clip rectangle is not finite/valid", &started)
                return out
            }
        }
        if(!scene_op_drawable(&op, scale)) {
            skipped = skipped + 1u32
        } else {
            if(op.has_clip) { with_clip = with_clip + 1u32 }
            switch(op.kind) {
                GpuSceneOpKind.Rect => { rect_kept = rect_kept + 1u32 }
                GpuSceneOpKind.Glyph => {
                    var slot : i32 = -1i32
                    var matches : u32 = 0u32
                    var aj : u32 = 0u32
                    while(aj < atlas_page_count) {
                        var pg = unsafe(atlas_pages[aj as usize])
                        if(pg.page == op.page) {
                            if(matches == 0u32) { slot = aj as i32 }
                            matches = matches + 1u32
                        }
                        aj = aj + 1u32
                    }
                    if(slot < 0i32) {
                        scene_fail(&mut out, GpuSceneStatus.PageMismatch,
                            "glyph op references an atlas page that was not supplied",
                            &started)
                        return out
                    }
                    if(matches > 1u32) {
                        scene_fail(&mut out, GpuSceneStatus.AtlasInvalid,
                            "duplicate atlas page id in scene atlas table", &started)
                        return out
                    }
                    atlas_used[slot as usize] = true
                    glyph_kept = glyph_kept + 1u32
                    need_atlas = true
                }
                GpuSceneOpKind.Image => {
                    var slot : i32 = -1i32
                    var matches : u32 = 0u32
                    var sj : u32 = 0u32
                    while(sj < source_count) {
                        var src_e = unsafe(image_sources[sj as usize])
                        if(src_e.source == op.source) {
                            if(matches == 0u32) { slot = sj as i32 }
                            matches = matches + 1u32
                        }
                        sj = sj + 1u32
                    }
                    if(slot < 0i32) {
                        scene_fail(&mut out, GpuSceneStatus.SourceMismatch,
                            "image op references a source that was not supplied", &started)
                        return out
                    }
                    if(matches > 1u32) {
                        scene_fail(&mut out, GpuSceneStatus.SourceInvalid,
                            "duplicate source id in scene source table", &started)
                        return out
                    }
                    source_used[slot as usize] = true
                    image_kept = image_kept + 1u32
                    need_source = true
                }
                default => { }
            }
        }
        i = i + 1u
    }
    out.ops_skipped = skipped
    out.ops_with_clip = with_clip
    out.ops_prepared = rect_kept + glyph_kept + image_kept
    out.vertex_count = out.ops_prepared * 4u32
    out.index_count = out.ops_prepared * 6u32

    if(need_atlas) {
        var aj : u32 = 0u32
        while(aj < atlas_page_count) {
            if(atlas_used[aj as usize]) {
                var pg = unsafe(atlas_pages[aj as usize])
                if(pg.pixels.size() > 0xFFFFFFFFu) {
                    scene_fail(&mut out, GpuSceneStatus.AtlasInvalid,
                        "atlas page exceeds the 32-bit byte bound", &started)
                    return out
                }
                var atlas_required = (pg.width as u64) * (pg.height as u64)
                if(pg.width == 0u32 || pg.height == 0u32 ||
                   pg.width > SCENE_MAX_DIMENSION || pg.height > SCENE_MAX_DIMENSION) {
                    scene_fail(&mut out, GpuSceneStatus.AtlasInvalid,
                        "uploaded atlas page extent must be non-zero and within 16384x16384",
                        &started)
                    return out
                }
                if(atlas_required == 0u64 || atlas_required > 0xFFFFFFFFu64 ||
                   (atlas_required as u32) != (pg.pixels.size() as u32)) {
                    scene_fail(&mut out, GpuSceneStatus.AtlasInvalid,
                        "atlas_bytes must equal atlas_width*atlas_height for an R8 page",
                        &started)
                    return out
                }
                if(pg.pixels.data() == null) {
                    scene_fail(&mut out, GpuSceneStatus.AtlasInvalid,
                        "glyph scene needs a non-null R8 atlas page", &started)
                    return out
                }
                atlas_desc_of_slot[aj as usize] = used_atlas as i32
                atlas_order[used_atlas as usize] = aj
                atlas_offsets[used_atlas as usize] = total_atlas_bytes
                total_atlas_bytes = total_atlas_bytes + (pg.pixels.size() as u64)
                if(total_atlas_bytes > 0xFFFFFFFFu64) {
                    scene_fail(&mut out, GpuSceneStatus.AtlasInvalid,
                        "total atlas upload exceeds the 32-bit byte bound", &started)
                    return out
                }
                used_atlas = used_atlas + 1u32
            }
            aj = aj + 1u32
        }
        out.atlas_pages = used_atlas
        if(used_atlas > 0u32) {
            var first_pg = unsafe(atlas_pages[atlas_order[0] as usize])
            out.atlas_page = first_pg.page
            out.atlas_width = first_pg.width
            out.atlas_height = first_pg.height
        }
        out.atlas_bytes_uploaded = total_atlas_bytes as u32
    }
    if(need_source) {
        var sj : u32 = 0u32
        while(sj < source_count) {
            if(source_used[sj as usize]) {
                var src_e = unsafe(image_sources[sj as usize])
                if(src_e.pixels.size() > 0xFFFFFFFFu32) {
                    scene_fail(&mut out, GpuSceneStatus.SourceInvalid,
                        "source image exceeds the 32-bit byte bound", &started)
                    return out
                }
                if(src_e.channels < 1u32 || src_e.channels > 4u32) {
                    scene_fail(&mut out, GpuSceneStatus.SourceInvalid,
                        "source_channels must be 1..4 (R8/RG8/RGB8/RGBA8)", &started)
                    return out
                }
                var upload_bytes = (src_e.width as u64) * (src_e.height as u64) * 4u64
                if(upload_bytes > 0xFFFFFFFFu64) {
                    scene_fail(&mut out, GpuSceneStatus.Overflow,
                        "premultiplied RGBA8 source upload exceeds the 32-bit byte bound",
                        &started)
                    return out
                }
                if(src_e.width == 0u32 || src_e.height == 0u32 ||
                   src_e.width > SCENE_MAX_DIMENSION || src_e.height > SCENE_MAX_DIMENSION) {
                    scene_fail(&mut out, GpuSceneStatus.SourceInvalid,
                        "source image extent must be non-zero and within 16384x16384",
                        &started)
                    return out
                }
                var source_required = (src_e.width as u64) * (src_e.height as u64) *
                                      (src_e.channels as u64)
                if(source_required == 0u64 || source_required > 0xFFFFFFFFu64 ||
                   (source_required as u32) != (src_e.pixels.size() as u32)) {
                    scene_fail(&mut out, GpuSceneStatus.SourceInvalid,
                        "source_bytes must equal source_width*source_height*source_channels",
                        &started)
                    return out
                }
                if(src_e.pixels.data() == null) {
                    scene_fail(&mut out, GpuSceneStatus.SourceInvalid,
                        "image scene needs a non-null source image", &started)
                    return out
                }
                source_desc_of_slot[sj as usize] = used_sources as i32
                source_order[used_sources as usize] = sj
                source_offsets[used_sources as usize] = total_source_upload
                total_source_upload = total_source_upload + upload_bytes
                if(total_source_upload > 0xFFFFFFFFu64) {
                    scene_fail(&mut out, GpuSceneStatus.Overflow,
                        "combined premultiplied source upload exceeds the 32-bit byte bound",
                        &started)
                    return out
                }
                out.source_bytes_input = out.source_bytes_input + (src_e.pixels.size() as u32)
                used_sources = used_sources + 1u32
            }
            sj = sj + 1u32
        }
        out.source_count = used_sources
        if(used_sources > 0u32) {
            var first_src = unsafe(image_sources[source_order[0] as usize])
            out.source_id = first_src.source
            out.source_width = first_src.width
            out.source_height = first_src.height
            out.source_channels = first_src.channels
        }
        out.source_bytes_uploaded = total_source_upload as u32
    }

    if(!vulkan_scene_layout_ok()) {
        scene_fail(&mut out, GpuSceneStatus.InternalError,
                   "Vulkan ABI layout mismatch", &started)
        return out
    }
    if(!vulkan_dyn_supported()) {
        scene_fail(&mut out, GpuSceneStatus.UnsupportedPlatform,
                   "dlopen is unavailable on this platform", &started)
        return out
    }

    var requested_loader = desc.loader_path.size() > 0u
    var opened = open_vulkan_loader(desc.loader_path.to_view())
    if(opened.is_err()) {
        var Err(load_err) = opened else return out
        scene_apply_load_error(&mut out, &load_err, requested_loader, &started)
        return out
    }
    var Ok(loader) = opened else return out
    if(loader.get_instance_proc == null || loader.get_device_proc == null) {
        scene_fail(&mut out, GpuSceneStatus.LoaderUnavailable,
            "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr",
            &started)
        return out
    }

    var created = vk_create_instance(&loader, "Chemical UI scene\0" as *char, null, 0u32)
    var instance_guard = VkInstanceGuard { instance : created.instance,
                                           destroy : created.destroy }
    if(!created.attempted) {
        scene_fail(&mut out, GpuSceneStatus.LoaderUnavailable,
                   "Vulkan loader is missing vkCreateInstance", &started)
        return out
    }
    if(created.result != 0i32 || created.instance == null) {
        var msg = scene_vk_message("vkCreateInstance failed", created.result)
        scene_fail(&mut out, GpuSceneStatus.InstanceFailed, msg.to_view(), &started)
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
        scene_fail(&mut out, GpuSceneStatus.InstanceFailed,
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
        var msg = scene_vk_message("vkEnumeratePhysicalDevices(count) failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(physical_count == 0u32) {
        scene_fail(&mut out, GpuSceneStatus.NoDevice,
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
        var msg = scene_vk_message("vkEnumeratePhysicalDevices(devices) failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }

    var selection = vulkan_select_physical_device(&raw mut physical[0], physical_count,
                                                  get_props, get_queues, get_memory,
                                                  scene_selection_code(desc.selection),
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
        scene_fail(&mut out, GpuSceneStatus.NoDevice, why.to_view(), &started)
        return out
    }
    out.device_index = selection.index
    out.device_name = c_string(&raw mut selection.properties.device_name[0])
    out.software = selection.software
    out.graphics_queue_family = selection.graphics_family
    out.graphics_queues = selection.graphics_queues
    out.queue_family_count = selection.queue_count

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
        scene_fail(&mut out, GpuSceneStatus.UnsupportedPlatform,
            "physical device does not support the requested RGBA8/BGRA8 color-attachment + transfer-src format",
            &started)
        return out
    }
    if(need_atlas) {
        var atlas_props = zeroed<VkFormatProperties>()
        unsafe { get_format(selection.chosen, VK_FORMAT_R8_UNORM, &raw mut atlas_props) }
        if(!scene_glyph_format_supported(&atlas_props)) {
            scene_fail(&mut out, GpuSceneStatus.UnsupportedPlatform,
                "physical device does not support R8_UNORM sampled-image + transfer-dst for the glyph atlas",
                &started)
            return out
        }
    }
    if(need_source) {
        var source_props = zeroed<VkFormatProperties>()
        unsafe { get_format(selection.chosen, VK_FORMAT_R8G8B8A8_UNORM,
                            &raw mut source_props) }
        if(!scene_image_format_supported(&source_props)) {
            scene_fail(&mut out, GpuSceneStatus.UnsupportedPlatform,
                "physical device does not support RGBA8 sampled-image + transfer-dst for the image source",
                &started)
            return out
        }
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
        var msg = scene_vk_message("vkCreateDevice failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.DeviceFailed, msg.to_view(), &started)
        return out
    }

    var ctx = zeroed:unsafe<VkSceneContext>()
    ctx.device = device
    vk_load_device_functions(&mut ctx.fns, &loader, device, instance)
    if(!scene_device_functions_ok(&ctx.fns)) {
        scene_fail(&mut out, GpuSceneStatus.InternalError,
                   "logical device is missing required device-level entry points",
                   &started)
        return out
    }

    var queue : *mut void = null
    unsafe { ctx.fns.get_device_queue(device, selection.graphics_family, 0u32,
                                      &raw mut queue) }
    if(queue == null) {
        scene_fail(&mut out, GpuSceneStatus.QueueFailed,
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
        var msg = scene_vk_message("vkCreateImage failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.ImageFailed, msg.to_view(), &started)
        return out
    }
    var image_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.fns.get_image_memory_requirements(device, ctx.image,
                                                   &raw mut image_req) }
    var image_type = vulkan_memory_type(&selection.memory, image_req.memory_type_bits,
                                        VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
    if(image_type < 0i32) {
        scene_fail(&mut out, GpuSceneStatus.MemoryFailed,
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
        var msg = scene_vk_message("vkAllocateMemory(image) failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.fns.bind_image_memory(device, ctx.image, ctx.image_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = scene_vk_message("vkBindImageMemory failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.MemoryFailed, msg.to_view(), &started)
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
        var msg = scene_vk_message("vkCreateImageView failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.ImageFailed, msg.to_view(), &started)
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
        var msg = scene_vk_message("vkCreateRenderPass failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.RenderPassFailed, msg.to_view(), &started)
        return out
    }

    // Upload used atlas pages / source images once, then their shared
    // descriptor sets and pipelines, only when this scene actually draws them.
    if(need_atlas) {
        var msg = string()
        var st = scene_upload_atlas(&mut ctx, &selection.memory, desc,
                                    atlas_pages, &raw mut atlas_order[0],
                                    used_atlas, total_atlas_bytes, &mut msg)
        if(st != GpuSceneStatus.Ok) {
            scene_fail(&mut out, st, msg.to_view(), &started)
            return out
        }
        st = scene_setup_glyph_descriptor(&mut ctx, desc, used_atlas, &mut msg)
        if(st != GpuSceneStatus.Ok) {
            scene_fail(&mut out, st, msg.to_view(), &started)
            return out
        }
        st = scene_setup_glyph_pipeline(&mut ctx, desc.width, desc.height, desc, &mut msg)
        if(st != GpuSceneStatus.Ok) {
            scene_fail(&mut out, st, msg.to_view(), &started)
            return out
        }
        out.descriptor_sets = out.descriptor_sets + used_atlas
        out.sampler_bindings = out.sampler_bindings + used_atlas
        out.pipeline_count = out.pipeline_count + 1u32
    }
    if(need_source) {
        var msg = string()
        var st = scene_upload_sources(&mut ctx, &selection.memory, desc,
                                      image_sources, &raw mut source_order[0],
                                      used_sources, total_source_upload, &mut msg)
        if(st != GpuSceneStatus.Ok) {
            scene_fail(&mut out, st, msg.to_view(), &started)
            return out
        }
        st = scene_setup_image_descriptor(&mut ctx, desc, used_sources, &mut msg)
        if(st != GpuSceneStatus.Ok) {
            scene_fail(&mut out, st, msg.to_view(), &started)
            return out
        }
        st = scene_setup_image_pipeline(&mut ctx, desc.width, desc.height, desc, &mut msg)
        if(st != GpuSceneStatus.Ok) {
            scene_fail(&mut out, st, msg.to_view(), &started)
            return out
        }
        out.descriptor_sets = out.descriptor_sets + used_sources
        out.sampler_bindings = out.sampler_bindings + used_sources * 2u32
        out.pipeline_count = out.pipeline_count + 1u32
    }
    if(rect_kept > 0u32) {
        var msg = string()
        var st = scene_setup_rect_pipeline(&mut ctx, desc.width, desc.height, desc, &mut msg)
        if(st != GpuSceneStatus.Ok) {
            scene_fail(&mut out, st, msg.to_view(), &started)
            return out
        }
        out.pipeline_count = out.pipeline_count + 1u32
    }

    // Framebuffer + one command pool/buffer for the single render pass.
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
        var msg = scene_vk_message("vkCreateFramebuffer failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.FramebufferFailed, msg.to_view(), &started)
        return out
    }

    var pool_info = zeroed<VkCommandPoolCreateInfo>()
    pool_info.s_type = VkStructureType.CommandPoolCreateInfo
    pool_info.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT
    pool_info.queue_family_index = selection.graphics_family
    result = unsafe(ctx.fns.create_command_pool(device, &raw mut pool_info, null,
                                               &raw mut ctx.pool))
    if(result != VkResult.Success || ctx.pool == null) {
        var msg = scene_vk_message("vkCreateCommandPool failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.CommandFailed, msg.to_view(), &started)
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
        var msg = scene_vk_message("vkAllocateCommandBuffers failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    // Vertex + index buffers per pipeline, in scene order within each type.
    if(rect_kept > 0u32) {
        if(desc.inject_bad_vertex_buffer) {
            scene_fail(&mut out, GpuSceneStatus.VertexBufferFailed,
                       "injected vertex buffer failure", &started)
            return out
        }
        if(desc.inject_bad_index_buffer) {
            scene_fail(&mut out, GpuSceneStatus.IndexBufferFailed,
                       "injected index buffer failure", &started)
            return out
        }
        var vertex_bytes = (rect_kept as u64) * 4u64 * GPU_SCENE_RECT_VERTEX_STRIDE as u64
        var index_bytes = (rect_kept as u64) * 6u64 * 4u64
        var code = scene_make_buffer(&ctx, &selection.memory, vertex_bytes,
                                     VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
                                     &raw mut ctx.rect_vertex_buffer,
                                     &raw mut ctx.rect_vertex_memory)
        if(code != 0i32) {
            var msg = scene_buffer_error("rect vertex buffer", code)
            scene_fail(&mut out, GpuSceneStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        code = scene_make_buffer(&ctx, &selection.memory, index_bytes,
                                 VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
                                 &raw mut ctx.rect_index_buffer,
                                 &raw mut ctx.rect_index_memory)
        if(code != 0i32) {
            var msg = scene_buffer_error("rect index buffer", code)
            scene_fail(&mut out, GpuSceneStatus.IndexBufferFailed, msg.to_view(), &started)
            return out
        }
        var mapped : *mut void = null
        result = unsafe(ctx.fns.map_memory(device, ctx.rect_vertex_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = scene_vk_message("vkMapMemory(rect vertex) failed", result as i32)
            scene_fail(&mut out, GpuSceneStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        var vw = mapped as *mut float
        var slot : u32 = 0u32
        var oi : size_t = 0u
        while(oi < ops.size()) {
            var op = unsafe(ops.data()[oi])
            if(op.kind == GpuSceneOpKind.Rect && scene_op_drawable(&op, scale)) {
                var a = scene_color_channel(op.color.a) * scene_clamp_unit(op.opacity)
                var x0 = op.dst.x * scale
                var y0 = op.dst.y * scale
                var x1 = (op.dst.x + op.dst.w) * scale
                var y1 = (op.dst.y + op.dst.h) * scale
                var sr = scene_color_channel(op.color.r) * a
                var sg = scene_color_channel(op.color.g) * a
                var sb = scene_color_channel(op.color.b) * a
                var base : size_t = (slot as size_t) * 24u
                unsafe {
                    vw[base + 0u] = x0
                    vw[base + 1u] = y0
                    vw[base + 2u] = sr
                    vw[base + 3u] = sg
                    vw[base + 4u] = sb
                    vw[base + 5u] = a
                    vw[base + 6u] = x1
                    vw[base + 7u] = y0
                    vw[base + 8u] = sr
                    vw[base + 9u] = sg
                    vw[base + 10u] = sb
                    vw[base + 11u] = a
                    vw[base + 12u] = x1
                    vw[base + 13u] = y1
                    vw[base + 14u] = sr
                    vw[base + 15u] = sg
                    vw[base + 16u] = sb
                    vw[base + 17u] = a
                    vw[base + 18u] = x0
                    vw[base + 19u] = y1
                    vw[base + 20u] = sr
                    vw[base + 21u] = sg
                    vw[base + 22u] = sb
                    vw[base + 23u] = a
                }
                slot = slot + 1u32
            }
            oi = oi + 1u
        }
        var range = zeroed<VkMappedMemoryRange>()
        range.s_type = VkStructureType.MappedMemoryRange
        range.memory = ctx.rect_vertex_memory
        range.offset = 0u64
        range.size = VK_WHOLE_SIZE
        unsafe { var _flush_rect_v = ctx.fns.flush_mapped_memory_ranges(device, 1u32,
                                                                 &raw mut range) }
        unsafe { ctx.fns.unmap_memory(device, ctx.rect_vertex_memory) }

        mapped = null
        result = unsafe(ctx.fns.map_memory(device, ctx.rect_index_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = scene_vk_message("vkMapMemory(rect index) failed", result as i32)
            scene_fail(&mut out, GpuSceneStatus.IndexBufferFailed, msg.to_view(), &started)
            return out
        }
        var iw = mapped as *mut u32
        var j : u32 = 0u32
        while(j < rect_kept) {
            var base = j * 4u32
            var o : size_t = (j as size_t) * 6u
            unsafe {
                iw[o + 0u] = base + 0u32
                iw[o + 1u] = base + 1u32
                iw[o + 2u] = base + 2u32
                iw[o + 3u] = base + 2u32
                iw[o + 4u] = base + 3u32
                iw[o + 5u] = base + 0u32
            }
            j = j + 1u32
        }
        range = zeroed<VkMappedMemoryRange>()
        range.s_type = VkStructureType.MappedMemoryRange
        range.memory = ctx.rect_index_memory
        range.offset = 0u64
        range.size = VK_WHOLE_SIZE
        unsafe { var _flush_rect_i = ctx.fns.flush_mapped_memory_ranges(device, 1u32,
                                                                 &raw mut range) }
        unsafe { ctx.fns.unmap_memory(device, ctx.rect_index_memory) }
    }

    if(glyph_kept > 0u32) {
        if(desc.inject_bad_vertex_buffer) {
            scene_fail(&mut out, GpuSceneStatus.VertexBufferFailed,
                       "injected vertex buffer failure", &started)
            return out
        }
        if(desc.inject_bad_index_buffer) {
            scene_fail(&mut out, GpuSceneStatus.IndexBufferFailed,
                       "injected index buffer failure", &started)
            return out
        }
        var vertex_bytes = (glyph_kept as u64) * 4u64 * GPU_SCENE_GLYPH_VERTEX_STRIDE as u64
        var index_bytes = (glyph_kept as u64) * 6u64 * 4u64
        var code = scene_make_buffer(&ctx, &selection.memory, vertex_bytes,
                                     VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
                                     &raw mut ctx.glyph_vertex_buffer,
                                     &raw mut ctx.glyph_vertex_memory)
        if(code != 0i32) {
            var msg = scene_buffer_error("glyph vertex buffer", code)
            scene_fail(&mut out, GpuSceneStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        code = scene_make_buffer(&ctx, &selection.memory, index_bytes,
                                 VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
                                 &raw mut ctx.glyph_index_buffer,
                                 &raw mut ctx.glyph_index_memory)
        if(code != 0i32) {
            var msg = scene_buffer_error("glyph index buffer", code)
            scene_fail(&mut out, GpuSceneStatus.IndexBufferFailed, msg.to_view(), &started)
            return out
        }
        var mapped : *mut void = null
        result = unsafe(ctx.fns.map_memory(device, ctx.glyph_vertex_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = scene_vk_message("vkMapMemory(glyph vertex) failed", result as i32)
            scene_fail(&mut out, GpuSceneStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        var vw = mapped as *mut float
        var slot : u32 = 0u32
        var oi : size_t = 0u
        while(oi < ops.size()) {
            var op = unsafe(ops.data()[oi])
            if(op.kind == GpuSceneOpKind.Glyph && scene_op_drawable(&op, scale)) {
                var x0 = op.dst.x * scale
                var y0 = op.dst.y * scale
                var x1 = (op.dst.x + op.dst.w) * scale
                var y1 = (op.dst.y + op.dst.h) * scale
                var cr = scene_color_channel(op.color.r)
                var cg = scene_color_channel(op.color.g)
                var cb = scene_color_channel(op.color.b)
                var ca = scene_color_channel(op.color.a)
                var opa = scene_clamp_unit(op.opacity)
                var base : size_t = (slot as size_t) * 36u
                unsafe {
                    vw[base + 0u] = x0
                    vw[base + 1u] = y0
                    vw[base + 2u] = op.u0
                    vw[base + 3u] = op.v0
                    vw[base + 4u] = cr
                    vw[base + 5u] = cg
                    vw[base + 6u] = cb
                    vw[base + 7u] = ca
                    vw[base + 8u] = opa
                    vw[base + 9u] = x1
                    vw[base + 10u] = y0
                    vw[base + 11u] = op.u1
                    vw[base + 12u] = op.v0
                    vw[base + 13u] = cr
                    vw[base + 14u] = cg
                    vw[base + 15u] = cb
                    vw[base + 16u] = ca
                    vw[base + 17u] = opa
                    vw[base + 18u] = x1
                    vw[base + 19u] = y1
                    vw[base + 20u] = op.u1
                    vw[base + 21u] = op.v1
                    vw[base + 22u] = cr
                    vw[base + 23u] = cg
                    vw[base + 24u] = cb
                    vw[base + 25u] = ca
                    vw[base + 26u] = opa
                    vw[base + 27u] = x0
                    vw[base + 28u] = y1
                    vw[base + 29u] = op.u0
                    vw[base + 30u] = op.v1
                    vw[base + 31u] = cr
                    vw[base + 32u] = cg
                    vw[base + 33u] = cb
                    vw[base + 34u] = ca
                    vw[base + 35u] = opa
                }
                slot = slot + 1u32
            }
            oi = oi + 1u
        }
        var range = zeroed<VkMappedMemoryRange>()
        range.s_type = VkStructureType.MappedMemoryRange
        range.memory = ctx.glyph_vertex_memory
        range.offset = 0u64
        range.size = VK_WHOLE_SIZE
        unsafe { var _flush_glyph_v = ctx.fns.flush_mapped_memory_ranges(device, 1u32,
                                                                 &raw mut range) }
        unsafe { ctx.fns.unmap_memory(device, ctx.glyph_vertex_memory) }

        mapped = null
        result = unsafe(ctx.fns.map_memory(device, ctx.glyph_index_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = scene_vk_message("vkMapMemory(glyph index) failed", result as i32)
            scene_fail(&mut out, GpuSceneStatus.IndexBufferFailed, msg.to_view(), &started)
            return out
        }
        var iw = mapped as *mut u32
        var j : u32 = 0u32
        while(j < glyph_kept) {
            var base = j * 4u32
            var o : size_t = (j as size_t) * 6u
            unsafe {
                iw[o + 0u] = base + 0u32
                iw[o + 1u] = base + 1u32
                iw[o + 2u] = base + 2u32
                iw[o + 3u] = base + 2u32
                iw[o + 4u] = base + 3u32
                iw[o + 5u] = base + 0u32
            }
            j = j + 1u32
        }
        range = zeroed<VkMappedMemoryRange>()
        range.s_type = VkStructureType.MappedMemoryRange
        range.memory = ctx.glyph_index_memory
        range.offset = 0u64
        range.size = VK_WHOLE_SIZE
        unsafe { var _flush_glyph_i = ctx.fns.flush_mapped_memory_ranges(device, 1u32,
                                                                 &raw mut range) }
        unsafe { ctx.fns.unmap_memory(device, ctx.glyph_index_memory) }
    }

    if(image_kept > 0u32) {
        if(desc.inject_bad_vertex_buffer) {
            scene_fail(&mut out, GpuSceneStatus.VertexBufferFailed,
                       "injected vertex buffer failure", &started)
            return out
        }
        if(desc.inject_bad_index_buffer) {
            scene_fail(&mut out, GpuSceneStatus.IndexBufferFailed,
                       "injected index buffer failure", &started)
            return out
        }
        var vertex_bytes = (image_kept as u64) * 4u64 * GPU_SCENE_IMAGE_VERTEX_STRIDE as u64
        var index_bytes = (image_kept as u64) * 6u64 * 4u64
        var code = scene_make_buffer(&ctx, &selection.memory, vertex_bytes,
                                     VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
                                     &raw mut ctx.image_vertex_buffer,
                                     &raw mut ctx.image_vertex_memory)
        if(code != 0i32) {
            var msg = scene_buffer_error("image vertex buffer", code)
            scene_fail(&mut out, GpuSceneStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        code = scene_make_buffer(&ctx, &selection.memory, index_bytes,
                                 VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
                                 &raw mut ctx.image_index_buffer,
                                 &raw mut ctx.image_index_memory)
        if(code != 0i32) {
            var msg = scene_buffer_error("image index buffer", code)
            scene_fail(&mut out, GpuSceneStatus.IndexBufferFailed, msg.to_view(), &started)
            return out
        }
        var mapped : *mut void = null
        result = unsafe(ctx.fns.map_memory(device, ctx.image_vertex_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = scene_vk_message("vkMapMemory(image vertex) failed", result as i32)
            scene_fail(&mut out, GpuSceneStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        var vw = mapped as *mut float
        var slot : u32 = 0u32
        var oi : size_t = 0u
        while(oi < ops.size()) {
            var op = unsafe(ops.data()[oi])
            if(op.kind == GpuSceneOpKind.Image && scene_op_drawable(&op, scale)) {
                var sw = 1.0f
                var sh = 1.0f
                var ssj : u32 = 0u32
                while(ssj < source_count) {
                    var s_ent = unsafe(image_sources[ssj as usize])
                    if(s_ent.source == op.source) {
                        sw = s_ent.width as float
                        sh = s_ent.height as float
                        break
                    }
                    ssj = ssj + 1u32
                }
                var x0 = op.dst.x * scale
                var y0 = op.dst.y * scale
                var x1 = (op.dst.x + op.dst.w) * scale
                var y1 = (op.dst.y + op.dst.h) * scale
                var u0 = op.src.x / sw
                var v0 = op.src.y / sh
                var u1 = (op.src.x + op.src.w) / sw
                var v1 = (op.src.y + op.src.h) / sh
                var opa = scene_clamp_unit(op.opacity)
                var lin : float = 0.0f
                if(op.filter == ImageFilter.Bilinear) { lin = 1.0f }
                var base : size_t = (slot as size_t) * 24u
                unsafe {
                    vw[base + 0u] = x0
                    vw[base + 1u] = y0
                    vw[base + 2u] = u0
                    vw[base + 3u] = v0
                    vw[base + 4u] = opa
                    vw[base + 5u] = lin
                    vw[base + 6u] = x1
                    vw[base + 7u] = y0
                    vw[base + 8u] = u1
                    vw[base + 9u] = v0
                    vw[base + 10u] = opa
                    vw[base + 11u] = lin
                    vw[base + 12u] = x1
                    vw[base + 13u] = y1
                    vw[base + 14u] = u1
                    vw[base + 15u] = v1
                    vw[base + 16u] = opa
                    vw[base + 17u] = lin
                    vw[base + 18u] = x0
                    vw[base + 19u] = y1
                    vw[base + 20u] = u0
                    vw[base + 21u] = v1
                    vw[base + 22u] = opa
                    vw[base + 23u] = lin
                }
                slot = slot + 1u32
            }
            oi = oi + 1u
        }
        var range = zeroed<VkMappedMemoryRange>()
        range.s_type = VkStructureType.MappedMemoryRange
        range.memory = ctx.image_vertex_memory
        range.offset = 0u64
        range.size = VK_WHOLE_SIZE
        unsafe { var _flush_image_v = ctx.fns.flush_mapped_memory_ranges(device, 1u32,
                                                                 &raw mut range) }
        unsafe { ctx.fns.unmap_memory(device, ctx.image_vertex_memory) }

        mapped = null
        result = unsafe(ctx.fns.map_memory(device, ctx.image_index_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = scene_vk_message("vkMapMemory(image index) failed", result as i32)
            scene_fail(&mut out, GpuSceneStatus.IndexBufferFailed, msg.to_view(), &started)
            return out
        }
        var iw = mapped as *mut u32
        var j : u32 = 0u32
        while(j < image_kept) {
            var base = j * 4u32
            var o : size_t = (j as size_t) * 6u
            unsafe {
                iw[o + 0u] = base + 0u32
                iw[o + 1u] = base + 1u32
                iw[o + 2u] = base + 2u32
                iw[o + 3u] = base + 2u32
                iw[o + 4u] = base + 3u32
                iw[o + 5u] = base + 0u32
            }
            j = j + 1u32
        }
        range = zeroed<VkMappedMemoryRange>()
        range.s_type = VkStructureType.MappedMemoryRange
        range.memory = ctx.image_index_memory
        range.offset = 0u64
        range.size = VK_WHOLE_SIZE
        unsafe { var _flush_image_i = ctx.fns.flush_mapped_memory_ranges(device, 1u32,
                                                                 &raw mut range) }
        unsafe { ctx.fns.unmap_memory(device, ctx.image_index_memory) }
    }

    // Readback buffer.
    var readback_info = zeroed<VkBufferCreateInfo>()
    readback_info.s_type = VkStructureType.BufferCreateInfo
    readback_info.size = required as u64
    readback_info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT
    readback_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
    result = unsafe(ctx.fns.create_buffer(device, &raw mut readback_info, null,
                                         &raw mut ctx.readback_buffer))
    if(result != VkResult.Success || ctx.readback_buffer == null) {
        var msg = scene_vk_message("vkCreateBuffer(readback) failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.MemoryFailed, msg.to_view(), &started)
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
        scene_fail(&mut out, GpuSceneStatus.MemoryFailed,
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
        var msg = scene_vk_message("vkAllocateMemory(readback) failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.fns.bind_buffer_memory(device, ctx.readback_buffer,
                                              ctx.readback_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = scene_vk_message("vkBindBufferMemory(readback) failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }

    // Record ONE command buffer: texture uploads, one render pass with all
    // ordered draws, then one image->buffer copy.
    var begin_info = zeroed<VkCommandBufferBeginInfo>()
    begin_info.s_type = VkStructureType.CommandBufferBeginInfo
    begin_info.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
    result = unsafe(ctx.fns.begin_command_buffer(ctx.cmd, &raw mut begin_info))
    if(result != VkResult.Success) {
        var msg = scene_vk_message("vkBeginCommandBuffer failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    if(need_atlas) {
        var cp : u32 = 0u32
        while(cp < used_atlas) {
            var slot = atlas_order[cp as usize]
            var pg = unsafe(atlas_pages[slot as usize])
            scene_image_barrier(&ctx, ctx.cmd, ctx.atlas_images[cp as usize],
                                VK_IMAGE_LAYOUT_UNDEFINED,
                                VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                                VK_PIPELINE_STAGE_TRANSFER_BIT,
                                0u32,
                                VK_ACCESS_TRANSFER_WRITE_BIT)
            var atlas_copy = zeroed<VkBufferImageCopy>()
            atlas_copy.buffer_offset = atlas_offsets[cp as usize]
            atlas_copy.buffer_row_length = 0u32
            atlas_copy.buffer_image_height = 0u32
            atlas_copy.image_subresource.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
            atlas_copy.image_subresource.mip_level = 0u32
            atlas_copy.image_subresource.base_array_layer = 0u32
            atlas_copy.image_subresource.layer_count = 1u32
            atlas_copy.image_offset.x = 0i32
            atlas_copy.image_offset.y = 0i32
            atlas_copy.image_offset.z = 0i32
            atlas_copy.image_extent.width = pg.width
            atlas_copy.image_extent.height = pg.height
            atlas_copy.image_extent.depth = 1u32
            unsafe {
                ctx.fns.cmd_copy_buffer_to_image(ctx.cmd, ctx.glyph_staging_buffer,
                                                 ctx.atlas_images[cp as usize],
                                                 VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                                 1u32, &raw mut atlas_copy)
            }
            scene_image_barrier(&ctx, ctx.cmd, ctx.atlas_images[cp as usize],
                                VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                                VK_PIPELINE_STAGE_TRANSFER_BIT,
                                VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                                VK_ACCESS_TRANSFER_WRITE_BIT,
                                VK_ACCESS_SHADER_READ_BIT)
            cp = cp + 1u32
        }
    }
    if(need_source) {
        var cp : u32 = 0u32
        while(cp < used_sources) {
            var slot = source_order[cp as usize]
            var src_e = unsafe(image_sources[slot as usize])
            scene_image_barrier(&ctx, ctx.cmd, ctx.source_images[cp as usize],
                                VK_IMAGE_LAYOUT_UNDEFINED,
                                VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                                VK_PIPELINE_STAGE_TRANSFER_BIT,
                                0u32,
                                VK_ACCESS_TRANSFER_WRITE_BIT)
            var source_copy = zeroed<VkBufferImageCopy>()
            source_copy.buffer_offset = source_offsets[cp as usize]
            source_copy.buffer_row_length = 0u32
            source_copy.buffer_image_height = 0u32
            source_copy.image_subresource.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
            source_copy.image_subresource.mip_level = 0u32
            source_copy.image_subresource.base_array_layer = 0u32
            source_copy.image_subresource.layer_count = 1u32
            source_copy.image_offset.x = 0i32
            source_copy.image_offset.y = 0i32
            source_copy.image_offset.z = 0i32
            source_copy.image_extent.width = src_e.width
            source_copy.image_extent.height = src_e.height
            source_copy.image_extent.depth = 1u32
            unsafe {
                ctx.fns.cmd_copy_buffer_to_image(ctx.cmd, ctx.image_staging_buffer,
                                                 ctx.source_images[cp as usize],
                                                 VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                                 1u32, &raw mut source_copy)
            }
            scene_image_barrier(&ctx, ctx.cmd, ctx.source_images[cp as usize],
                                VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                                VK_PIPELINE_STAGE_TRANSFER_BIT,
                                VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                                VK_ACCESS_TRANSFER_WRITE_BIT,
                                VK_ACCESS_SHADER_READ_BIT)
            cp = cp + 1u32
        }
    }
    scene_image_barrier(&ctx, ctx.cmd, ctx.image,
                        VK_IMAGE_LAYOUT_UNDEFINED,
                        VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                        VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                        VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                        0u32,
                        VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT)

    var clear_value = zeroed<VkClearValue>()
    unsafe {
        clear_value.color.float32[0] = scene_color_channel(desc.clear.r)
        clear_value.color.float32[1] = scene_color_channel(desc.clear.g)
        clear_value.color.float32[2] = scene_color_channel(desc.clear.b)
        clear_value.color.float32[3] = scene_color_channel(desc.clear.a)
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
        ctx.fns.cmd_begin_render_pass(ctx.cmd, &raw mut pass_begin,
                                      VK_SUBPASS_CONTENTS_INLINE)
    }

    var target_push = zeroed<[4]float>()
    target_push[0] = desc.width as float
    target_push[1] = desc.height as float
    target_push[2] = 0.0f
    target_push[3] = 0.0f
    var vertex_offset : u64 = 0u64
    var rect_slot : u32 = 0u32
    var glyph_slot : u32 = 0u32
    var image_slot : u32 = 0u32
    var bound_kind : i32 = -1i32
    var bound_desc : i32 = -1i32
    var drawable_seen : u32 = 0u32
    var drawn : u32 = 0u32
    var clipped : u32 = 0u32
    var rect_drawn : u32 = 0u32
    var glyph_drawn : u32 = 0u32
    var image_drawn : u32 = 0u32
    var bad_draw = false
    if(desc.inject_bad_draw) {
        // Inject a missing draw only when at least one drawable op exists.
        if(out.ops_prepared > 0u32) { bad_draw = true }
    }

    var oi : size_t = 0u
    while(oi < ops.size()) {
        var op = unsafe(ops.data()[oi])
        if(scene_op_drawable(&op, scale)) {
            drawable_seen = drawable_seen + 1u32
            var slot = rect_slot
            if(op.kind == GpuSceneOpKind.Glyph) { slot = glyph_slot }
            else if(op.kind == GpuSceneOpKind.Image) { slot = image_slot }
            var sc = scene_op_scissor(&op, desc.width, desc.height)
            if(sc.w <= 0.0f || sc.h <= 0.0f) {
                clipped = clipped + 1u32
            } else if(!bad_draw) {
                var kind_code : i32 = 0i32
                if(op.kind == GpuSceneOpKind.Glyph) { kind_code = 1i32 }
                else if(op.kind == GpuSceneOpKind.Image) { kind_code = 2i32 }
                if(kind_code != bound_kind) {
                    if(kind_code == 0i32) {
                        unsafe {
                            ctx.fns.cmd_bind_pipeline(ctx.cmd,
                                VK_PIPELINE_BIND_POINT_GRAPHICS, ctx.rect_pipeline)
                            ctx.fns.cmd_bind_vertex_buffers(ctx.cmd, 0u32, 1u32,
                                &raw mut ctx.rect_vertex_buffer, &raw mut vertex_offset)
                            ctx.fns.cmd_bind_index_buffer(ctx.cmd,
                                ctx.rect_index_buffer, 0u64, VK_INDEX_TYPE_UINT32)
                            ctx.fns.cmd_push_constants(ctx.cmd,
                                ctx.rect_pipeline_layout,
                                VK_SHADER_STAGE_VERTEX_BIT, 0u32,
                                GPU_SCENE_PUSH_BYTES, &raw mut target_push[0])
                        }
                    } else if(kind_code == 1i32) {
                        unsafe {
                            ctx.fns.cmd_bind_pipeline(ctx.cmd,
                                VK_PIPELINE_BIND_POINT_GRAPHICS, ctx.glyph_pipeline)
                            ctx.fns.cmd_bind_vertex_buffers(ctx.cmd, 0u32, 1u32,
                                &raw mut ctx.glyph_vertex_buffer, &raw mut vertex_offset)
                            ctx.fns.cmd_bind_index_buffer(ctx.cmd,
                                ctx.glyph_index_buffer, 0u64, VK_INDEX_TYPE_UINT32)
                            ctx.fns.cmd_push_constants(ctx.cmd,
                                ctx.glyph_pipeline_layout,
                                VK_SHADER_STAGE_VERTEX_BIT, 0u32,
                                GPU_SCENE_PUSH_BYTES, &raw mut target_push[0])
                        }
                    } else {
                        unsafe {
                            ctx.fns.cmd_bind_pipeline(ctx.cmd,
                                VK_PIPELINE_BIND_POINT_GRAPHICS, ctx.image_pipeline)
                            ctx.fns.cmd_bind_vertex_buffers(ctx.cmd, 0u32, 1u32,
                                &raw mut ctx.image_vertex_buffer, &raw mut vertex_offset)
                            ctx.fns.cmd_bind_index_buffer(ctx.cmd,
                                ctx.image_index_buffer, 0u64, VK_INDEX_TYPE_UINT32)
                            ctx.fns.cmd_push_constants(ctx.cmd,
                                ctx.image_pipeline_layout,
                                VK_SHADER_STAGE_VERTEX_BIT, 0u32,
                                GPU_SCENE_PUSH_BYTES, &raw mut target_push[0])
                        }
                    }
                    bound_kind = kind_code
                    bound_desc = -1i32
                }
                if(kind_code == 1i32) {
                    var slot_i : i32 = -1i32
                    var pj : u32 = 0u32
                    while(pj < atlas_page_count) {
                        var pgx = unsafe(atlas_pages[pj as usize])
                        if(pgx.page == op.page) { slot_i = pj as i32; break }
                        pj = pj + 1u32
                    }
                    var gd = -1i32
                    if(slot_i >= 0i32) { gd = atlas_desc_of_slot[slot_i as usize] }
                    if(gd >= 0i32 && gd != bound_desc) {
                        var gseth = ctx.glyph_descriptor_sets[gd as usize]
                        unsafe {
                            ctx.fns.cmd_bind_descriptor_sets(ctx.cmd,
                                VK_PIPELINE_BIND_POINT_GRAPHICS,
                                ctx.glyph_pipeline_layout, 0u32, 1u32,
                                &raw mut gseth, 0u32, null)
                        }
                        bound_desc = gd
                    }
                } else if(kind_code == 2i32) {
                    var slot_i : i32 = -1i32
                    var sjx : u32 = 0u32
                    while(sjx < source_count) {
                        var srcx = unsafe(image_sources[sjx as usize])
                        if(srcx.source == op.source) { slot_i = sjx as i32; break }
                        sjx = sjx + 1u32
                    }
                    var id = -1i32
                    if(slot_i >= 0i32) { id = source_desc_of_slot[slot_i as usize] }
                    if(id >= 0i32 && id != bound_desc) {
                        var iseth = ctx.image_descriptor_sets[id as usize]
                        unsafe {
                            ctx.fns.cmd_bind_descriptor_sets(ctx.cmd,
                                VK_PIPELINE_BIND_POINT_GRAPHICS,
                                ctx.image_pipeline_layout, 0u32, 1u32,
                                &raw mut iseth, 0u32, null)
                        }
                        bound_desc = id
                    }
                }
                var draw_scissor = zeroed<VkRect2D>()
                draw_scissor.offset.x = sc.x as i32
                draw_scissor.offset.y = sc.y as i32
                draw_scissor.extent.width = sc.w as u32
                draw_scissor.extent.height = sc.h as u32
                unsafe {
                    ctx.fns.cmd_set_scissor(ctx.cmd, 0u32, 1u32,
                                            &raw mut draw_scissor)
                    ctx.fns.cmd_draw_indexed(ctx.cmd, 6u32, 1u32,
                                             slot * 6u32, 0i32, 0u32)
                }
                drawn = drawn + 1u32
                if(op.kind == GpuSceneOpKind.Rect) { rect_drawn = rect_drawn + 1u32 }
                else if(op.kind == GpuSceneOpKind.Glyph) { glyph_drawn = glyph_drawn + 1u32 }
                else if(op.kind == GpuSceneOpKind.Image) { image_drawn = image_drawn + 1u32 }
            }
            if(op.kind == GpuSceneOpKind.Rect) { rect_slot = rect_slot + 1u32 }
            else if(op.kind == GpuSceneOpKind.Glyph) { glyph_slot = glyph_slot + 1u32 }
            else if(op.kind == GpuSceneOpKind.Image) { image_slot = image_slot + 1u32 }
        }
        oi = oi + 1u
    }
    unsafe { ctx.fns.cmd_end_render_pass(ctx.cmd) }

    if(bad_draw) {
        unsafe { var _ = ctx.fns.end_command_buffer(ctx.cmd) }
        scene_fail(&mut out, GpuSceneStatus.DrawFailed,
                   "injected draw did not record any vertices", &started)
        return out
    }

    out.ops_submitted = drawn
    out.ops_clipped = clipped
    out.draw_calls = drawn
    out.rect_submitted = rect_drawn
    out.glyph_submitted = glyph_drawn
    out.image_submitted = image_drawn

    scene_image_barrier(&ctx, ctx.cmd, ctx.image,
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
        var msg = scene_vk_message("vkEndCommandBuffer failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    var fence_info = zeroed<VkFenceCreateInfo>()
    fence_info.s_type = VkStructureType.FenceCreateInfo
    result = unsafe(ctx.fns.create_fence(device, &raw mut fence_info, null,
                                        &raw mut ctx.fence))
    if(result != VkResult.Success || ctx.fence == null) {
        var msg = scene_vk_message("vkCreateFence failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.FenceFailed, msg.to_view(), &started)
        return out
    }

    out.init_micros = scene_elapsed_micros(&started)
    var draw_started = std::chrono::Instant.now()
    var submit = zeroed<VkSubmitInfo>()
    submit.s_type = VkStructureType.SubmitInfo
    submit.command_buffer_count = 1u32
    submit.p_command_buffers = &raw mut ctx.cmd
    result = unsafe(ctx.fns.queue_submit(ctx.queue, 1u32, &raw mut submit, ctx.fence))
    if(result != VkResult.Success) {
        var msg = scene_vk_message("vkQueueSubmit failed", result as i32)
        if(vulkan_result_is_device_lost(result)) {
            scene_fail(&mut out, GpuSceneStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            scene_fail(&mut out, GpuSceneStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            scene_fail(&mut out, GpuSceneStatus.SubmitFailed, msg.to_view(), &started)
        }
        return out
    }
    result = unsafe(ctx.fns.wait_for_fences(device, 1u32, &raw mut ctx.fence, VK_TRUE,
                                            SCENE_FENCE_TIMEOUT_NS))
    if(result != VkResult.Success) {
        unsafe { var _ = ctx.fns.device_wait_idle(device) }
        var msg = scene_vk_message("vkWaitForFences failed or timed out (5s)", result as i32)
        if(vulkan_result_is_device_lost(result)) {
            scene_fail(&mut out, GpuSceneStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            scene_fail(&mut out, GpuSceneStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            scene_fail(&mut out, GpuSceneStatus.FenceFailed, msg.to_view(), &started)
        }
        return out
    }
    out.draw_micros = scene_elapsed_micros(&draw_started)

    var readback_started = std::chrono::Instant.now()
    if(desc.inject_bad_readback) {
        scene_fail(&mut out, GpuSceneStatus.ReadbackFailed,
                   "injected readback failure", &started)
        return out
    }
    var mapped_readback : *mut void = null
    result = unsafe(ctx.fns.map_memory(device, ctx.readback_memory, 0u64,
                                       VK_WHOLE_SIZE, 0u32, &raw mut mapped_readback))
    if(result != VkResult.Success || mapped_readback == null) {
        var msg = scene_vk_message("vkMapMemory(readback) failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.ReadbackFailed, msg.to_view(), &started)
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
        var msg = scene_vk_message("vkInvalidateMappedMemoryRanges failed", result as i32)
        scene_fail(&mut out, GpuSceneStatus.ReadbackFailed, msg.to_view(), &started)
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
        unsafe { var _copy = memcpy(dst as *mut void, src as *void, required as usize) }
    }
    unsafe { ctx.fns.unmap_memory(device, ctx.readback_memory) }
    ctx.mapped = null
    ctx.mapped_memory = null
    out.readback_micros = scene_elapsed_micros(&readback_started)

    out.status = GpuSceneStatus.Ok
    out.width = desc.width
    out.height = desc.height
    out.format = scene_format_enum(image_format)
    out.message = string()
    out.total_micros = scene_elapsed_micros(&started)
    return out
}

// Real capability check: composites a deterministic 16x16 scene with a rect, a
// glyph-atlas quad and an image quad through the same single-pass path.
public func scene_capabilities(selection : GpuPipelineSelection,
                               allow_software : bool) : GpuSceneResult {
    var desc = GpuSceneDesc.make(16u32, 16u32)
    desc.selection = selection
    desc.allow_software = allow_software
    desc.clear = Color.rgba(0u8, 0u8, 0u8, 255u8)
    desc.atlas_page = 0u32
    desc.atlas_width = 8u32
    desc.atlas_height = 16u32
    desc.source_id = 0u32
    desc.source_width = 8u32
    desc.source_height = 16u32
    desc.source_channels = 4u32
    var page = vector<u8>()
    page.resize(8u32 * 16u32)
    var i : size_t = 0u
    while(i < page.size()) { unsafe { page.get_ptr(i)[0] = 255u8 }; i = i + 1u }
    var source = vector<u8>()
    source.resize(8u32 * 16u32 * 4u32)
    var k : size_t = 0u
    while(k < source.size()) {
        unsafe {
            source.get_ptr(k)[0] = 240u8
            source.get_ptr(k + 1u)[0] = 20u8
            source.get_ptr(k + 2u)[0] = 30u8
            source.get_ptr(k + 3u)[0] = 255u8
        }
        k = k + 4u
    }
    var ops = vector<GpuSceneOp>()
    ops.push(GpuSceneOp.rect(Rect.new(0.0f, 0.0f, 16.0f, 16.0f),
                             Color.rgba(0u8, 0u8, 255u8, 255u8)))
    ops.push(GpuSceneOp.image(Rect.new(0.0f, 0.0f, 8.0f, 16.0f),
                              Rect.new(0.0f, 0.0f, 8.0f, 16.0f),
                              1.0f, ImageFilter.Nearest, 0u32))
    ops.push(GpuSceneOp.glyph(Rect.new(8.0f, 0.0f, 8.0f, 16.0f),
                              Color.rgba(40u8, 230u8, 70u8, 255u8),
                              0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 0u32))
    return scene_draw(&desc, page.as_span(), source.as_span(), ops.as_span())
}

public func scene_available(selection : GpuPipelineSelection,
                            allow_software : bool) : bool {
    return scene_capabilities(selection, allow_software).ok()
}

} // namespace ui_gpu

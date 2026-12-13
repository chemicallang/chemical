// P3.11h real Vulkan RGBA image-quad batch renderer.
//
// Additive to the P3.11a-g primitives. The caller supplies a batch of image
// quads (a logical destination rectangle, a source-pixel rectangle, per-quad
// opacity/filter and a source id) plus exactly one source image as straight
// RGBA8/RGB8/R8/RG8 bytes. The shim premultiplies the source into an RGBA8
// upload so nearest and bilinear sampling match the CPU image path's
// premultiplied interpolation, uploads it into a device-local sampled image,
// builds a vertex buffer (4 vertices per quad: device-space position + UV +
// opacity + filter selector) and an index buffer, binds a nearest and a linear
// clamp sampler on the same view, draws with one vkCmdDrawIndexed through
// committed-SPIR-V, applies one integer vkCmdSetScissor clip, and reads the
// offscreen RGBA8/BGRA8 image back from the GPU.
//
// This is an image-quad primitive, not the UI display-list renderer: it does
// not composite other command kinds, nine-slice, glyphs, paths or arbitrary
// display lists. Only one source image is uploaded; a drawable quad naming a
// different source is rejected with typed SourceMismatch. Every returned pixel
// comes from the Vulkan render target: there is no CPU fallback and no
// fabricated draw. It never sets GpuProbe.renderer_implemented.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

// Mirrored by the UI_GPU_IMAGE_* status codes in vulkan_image.c.
public enum GpuImageStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument,
    ShaderModuleFailed, PipelineLayoutFailed, PipelineFailed, DrawFailed,
    ShaderInvalid, VertexBufferFailed, IndexBufferFailed, CountTooLarge,
    Overflow, SourceMismatch, SourceInvalid, SamplerFailed, DescriptorFailed,
    SourceUploadFailed
}

// Keep this layout in lock-step with UiGpuImageQuad in vulkan_image.c.
// `dst` is in logical device coordinates and is multiplied by `scale`; `src` is
// in source-image pixels. `opacity` multiplies the sampled premultiplied alpha.
// `filter` is 0 = nearest, 1 = bilinear. `source` names the uploaded source.
@repr("C")
public struct VkImageQuad {
    var dst_x : float
    var dst_y : float
    var dst_w : float
    var dst_h : float
    var src_x : float
    var src_y : float
    var src_w : float
    var src_h : float
    var opacity : float
    var filter : u32
    var source : u32
    var reserved : u32
}

// Keep this layout in lock-step with UiGpuVkImageDesc in vulkan_image.c.
@repr("C")
struct VkImageDesc {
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
    var source_id : u32
    var source_width : u32
    var source_height : u32
    var source_channels : u32
    var source_bytes : u32
    var inject_bad_vertex_buffer : u32
    var inject_bad_index_buffer : u32
    var inject_bad_shader : u32
    var inject_bad_pipeline : u32
    var inject_bad_draw : u32
    var inject_bad_readback : u32
    var inject_bad_sampler : u32
    var inject_bad_descriptor : u32
    var inject_bad_source_upload : u32
    var quad_count : u32
    var reserved0 : u32
    var source_pixels : u64
    var quads : u64
    var loader_path : [256]char
}

// Keep this layout in lock-step with UiGpuVkImageResult in vulkan_image.c.
@repr("C")
struct VkImageResult {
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
    var quad_count : u32
    var quads_submitted : u32
    var quads_skipped : u32
    var vertex_count : u32
    var index_count : u32
    var draw_calls : u32
    var nearest_quads : u32
    var bilinear_quads : u32
    var clip_applied : u32
    var source_id : u32
    var source_width : u32
    var source_height : u32
    var source_channels : u32
    var source_bytes_input : u32
    var source_bytes_uploaded : u32
    var sampler_bindings : u32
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
func ui_gpu_vk_image_batch(desc : *mut VkImageDesc, quads : *VkImageQuad,
                           quad_count : u32, source_pixels : *u8,
                           pixels : *mut u8, capacity : u32,
                           out : *mut VkImageResult) : i32

// Largest batch accepted by the shim. At this bound the vertex buffer is
// 16384*4*24 = 1.5 MiB and the index buffer 16384*6*4 = 384 KiB.
public const GPU_IMAGE_MAX_COUNT : u32 = 16384u32
public const GPU_IMAGE_VERTEX_STRIDE : u32 = 24u32
public const GPU_IMAGE_SAMPLER_BINDINGS : u32 = 2u32

func c_image_status(status : i32) : GpuImageStatus {
    if(status == 0i32) { return GpuImageStatus.Ok }
    if(status == 1i32) { return GpuImageStatus.LoaderUnavailable }
    if(status == 2i32) { return GpuImageStatus.InstanceFailed }
    if(status == 3i32) { return GpuImageStatus.EnumerateFailed }
    if(status == 4i32) { return GpuImageStatus.NoDevice }
    if(status == 5i32) { return GpuImageStatus.UnsupportedPlatform }
    if(status == 6i32) { return GpuImageStatus.InternalError }
    if(status == 7i32) { return GpuImageStatus.DeviceFailed }
    if(status == 8i32) { return GpuImageStatus.QueueFailed }
    if(status == 9i32) { return GpuImageStatus.MemoryFailed }
    if(status == 10i32) { return GpuImageStatus.ImageFailed }
    if(status == 11i32) { return GpuImageStatus.RenderPassFailed }
    if(status == 12i32) { return GpuImageStatus.FramebufferFailed }
    if(status == 13i32) { return GpuImageStatus.CommandFailed }
    if(status == 14i32) { return GpuImageStatus.SubmitFailed }
    if(status == 15i32) { return GpuImageStatus.FenceFailed }
    if(status == 16i32) { return GpuImageStatus.ReadbackFailed }
    if(status == 17i32) { return GpuImageStatus.InvalidArgument }
    if(status == 18i32) { return GpuImageStatus.ShaderModuleFailed }
    if(status == 19i32) { return GpuImageStatus.PipelineLayoutFailed }
    if(status == 20i32) { return GpuImageStatus.PipelineFailed }
    if(status == 21i32) { return GpuImageStatus.DrawFailed }
    if(status == 22i32) { return GpuImageStatus.ShaderInvalid }
    if(status == 23i32) { return GpuImageStatus.VertexBufferFailed }
    if(status == 24i32) { return GpuImageStatus.IndexBufferFailed }
    if(status == 25i32) { return GpuImageStatus.CountTooLarge }
    if(status == 26i32) { return GpuImageStatus.Overflow }
    if(status == 27i32) { return GpuImageStatus.SourceMismatch }
    if(status == 28i32) { return GpuImageStatus.SourceInvalid }
    if(status == 29i32) { return GpuImageStatus.SamplerFailed }
    if(status == 30i32) { return GpuImageStatus.DescriptorFailed }
    if(status == 31i32) { return GpuImageStatus.SourceUploadFailed }
    return GpuImageStatus.InternalError
}

func c_image_format(format : u32) : GpuPipelineFormat {
    if(format == 37u32) { return GpuPipelineFormat.Rgba8Unorm }
    if(format == 44u32) { return GpuPipelineFormat.Bgra8Unorm }
    return GpuPipelineFormat.Auto
}

func c_image_floor(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) > v) { t = t - 1i32 }
    return t
}

func c_image_ceil(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) < v) { t = t + 1i32 }
    return t
}

// One image quad. `dst` is logical (scaled by GpuImageBatchDesc.scale); `src`
// is in source-image pixels. `opacity` multiplies the source alpha; `filter`
// selects nearest or bilinear sampling; `source` must match the batch source.
@direct_init
public struct GpuImageQuad {
    var dst : Rect
    var src : Rect
    var opacity : float
    var filter : ImageFilter
    var source : u32

    @make
    public func make(dst_ : Rect, src_ : Rect, opacity_ : float = 1.0f,
                     filter_ : ImageFilter = ImageFilter.Nearest,
                     source_ : u32 = 0u32) : GpuImageQuad {
        return GpuImageQuad {
            dst : dst_, src : src_, opacity : opacity_, filter : filter_,
            source : source_
        }
    }

    // Pure helper: derive the final src/dst quad from a real
    // ui_internal::DisplayCommand Image command, exactly as the CPU
    // Rasterizer.draw_image computes it. Covers ImageFit.Fill/Contain/Cover/
    // None/ScaleDown and identity transforms. Returns None for a non-Image
    // command, an invalid image, an active nine-slice, or a non-identity
    // transform. Per-command clips are not representable here; use the batch's
    // single device-space clip instead.
    public func from_display_command(c : &ui_internal::DisplayCommand,
                                     info : ui_internal::ImageRasterInfo,
                                     source_id : u32 = 0u32) : Option<GpuImageQuad> {
        if(c.kind != ui_internal::DisplayCommandKind.Image) {
            return Option.None<GpuImageQuad>()
        }
        if(!info.valid || info.width == 0u32 || info.height == 0u32) {
            return Option.None<GpuImageQuad>()
        }
        if(c.nine_slice.src_left > 0.0f || c.nine_slice.src_top > 0.0f ||
           c.nine_slice.src_right > 0.0f || c.nine_slice.src_bottom > 0.0f) {
            return Option.None<GpuImageQuad>()
        }
        if(c.transform.m[0] != 1.0f || c.transform.m[1] != 0.0f ||
           c.transform.m[2] != 0.0f || c.transform.m[3] != 1.0f ||
           c.transform.m[4] != 0.0f || c.transform.m[5] != 0.0f) {
            return Option.None<GpuImageQuad>()
        }
        var iw = info.width as float
        var ih = info.height as float
        var box = c.rect
        var dst = box
        var src = Rect.new(0.0f, 0.0f, iw, ih)
        var fit = c.image_fit
        if(fit == ImageFit.Contain || fit == ImageFit.ScaleDown || fit == ImageFit.Cover) {
            var sx = box.w / iw
            var sy = box.h / ih
            var s = sx
            if(sy < sx) { s = sy }
            if(fit == ImageFit.Cover) {
                if(sx > sy) { s = sx } else { s = sy }
            }
            if(fit == ImageFit.ScaleDown && (iw <= box.w && ih <= box.h)) {
                s = 1.0f
                dst = Rect.new(box.x + (box.w - iw) * 0.5f,
                               box.y + (box.h - ih) * 0.5f, iw, ih)
                src = Rect.new(0.0f, 0.0f, iw, ih)
            } else if(fit == ImageFit.Cover) {
                dst = box
                var cw = box.w / s
                var ch = box.h / s
                src = Rect.new((iw - cw) * 0.5f, (ih - ch) * 0.5f, cw, ch)
            } else {
                var dw = iw * s
                var dh = ih * s
                dst = Rect.new(box.x + (box.w - dw) * 0.5f,
                               box.y + (box.h - dh) * 0.5f, dw, dh)
                src = Rect.new(0.0f, 0.0f, iw, ih)
            }
        } else if(fit == ImageFit.None) {
            dst = Rect.new(box.x + (box.w - iw) * 0.5f,
                           box.y + (box.h - ih) * 0.5f, iw, ih)
            src = Rect.new(0.0f, 0.0f, iw, ih)
        }
        if(dst.w <= 0.0f || dst.h <= 0.0f || src.w <= 0.0f || src.h <= 0.0f) {
            return Option.None<GpuImageQuad>()
        }
        return Option.Some<GpuImageQuad>(GpuImageQuad {
            dst : dst, src : src, opacity : c.opacity, filter : c.image_filter,
            source : source_id
        })
    }
}

@direct_init
public struct GpuImageBatchDesc {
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
    var inject_bad_source_upload : bool
    var loader_path : string

    @make
    public func make(width_ : u32, height_ : u32) : GpuImageBatchDesc {
        return GpuImageBatchDesc {
            width : width_, height : height_, scale : 1.0f,
            clear : Color.rgba(0u8, 0u8, 0u8, 0u8),
            clip : Rect.new(0.0f, 0.0f, 0.0f, 0.0f), has_clip : false,
            selection : GpuPipelineSelection.Auto,
            device_index : 0xFFFFFFFFu32, allow_software : false,
            format : GpuPipelineFormat.Auto,
            source_id : 0u32, source_width : 0u32, source_height : 0u32,
            source_channels : 4u32,
            inject_bad_vertex_buffer : false, inject_bad_index_buffer : false,
            inject_bad_shader : false, inject_bad_pipeline : false,
            inject_bad_draw : false, inject_bad_readback : false,
            inject_bad_sampler : false, inject_bad_descriptor : false,
            inject_bad_source_upload : false, loader_path : string()
        }
    }
}

@direct_init
public struct GpuImageBatch {
    var status : GpuImageStatus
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
    var quad_count : u32
    var quads_submitted : u32
    var quads_skipped : u32
    var vertex_count : u32
    var index_count : u32
    var draw_calls : u32
    var nearest_quads : u32
    var bilinear_quads : u32
    var clip_applied : bool
    var source_id : u32
    var source_width : u32
    var source_height : u32
    var source_channels : u32
    var source_bytes_input : u32
    var source_bytes_uploaded : u32
    var sampler_bindings : u32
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
    public func empty() : GpuImageBatch {
        return GpuImageBatch {
            status : GpuImageStatus.InternalError, width : 0u32, height : 0u32,
            format : GpuPipelineFormat.Auto, device_index : 0xFFFFFFFFu32,
            device_name : string(), software : false,
            graphics_queue_family : 0u32, graphics_queues : 0u32,
            queue_family_count : 0u32, memory_type_index : 0u32, bytes : 0u32,
            vertex_shader_bytes : 0u32, fragment_shader_bytes : 0u32,
            vertex_shader_hash : 0u32, fragment_shader_hash : 0u32,
            quad_count : 0u32, quads_submitted : 0u32, quads_skipped : 0u32,
            vertex_count : 0u32, index_count : 0u32, draw_calls : 0u32,
            nearest_quads : 0u32, bilinear_quads : 0u32, clip_applied : false,
            source_id : 0u32, source_width : 0u32, source_height : 0u32,
            source_channels : 0u32, source_bytes_input : 0u32,
            source_bytes_uploaded : 0u32, sampler_bindings : 0u32,
            clip_x0 : 0i32, clip_y0 : 0i32, clip_x1 : 0i32, clip_y1 : 0i32,
            pipeline_layout_push_bytes : 0u32, vertex_stride : 0u32,
            scale : 0.0f, init_micros : 0u64, draw_micros : 0u64,
            readback_micros : 0u64, total_micros : 0u64,
            pixels : vector<u8>(), message : string()
        }
    }

    public func ok(&self) : bool { return self.status == GpuImageStatus.Ok }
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

func copy_image_loader_path(dst : *mut char, src : string_view) {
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

func build_image_raw_quads(quads : &[GpuImageQuad]) : vector<VkImageQuad> {
    var out = vector<VkImageQuad>()
    out.resize(quads.size())
    var dst = out.mutable_data()
    var i : size_t = 0u
    while(i < quads.size()) {
        var s = unsafe(quads.data()[i])
        var rr = VkImageQuad {
            dst_x : s.dst.x, dst_y : s.dst.y, dst_w : s.dst.w, dst_h : s.dst.h,
            src_x : s.src.x, src_y : s.src.y, src_w : s.src.w, src_h : s.src.h,
            opacity : s.opacity,
            filter : 0u32, source : s.source, reserved : 0u32
        }
        if(s.filter == ImageFilter.Bilinear) { rr.filter = 1u32 }
        unsafe { dst[i] = rr }
        i = i + 1u
    }
    return out
}

func build_image_raw_desc(desc : &GpuImageBatchDesc, source_bytes : u32) : VkImageDesc {
    var raw = zeroed<VkImageDesc>()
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
        raw.clip_x0 = c_image_floor(desc.clip.x)
        raw.clip_y0 = c_image_floor(desc.clip.y)
        raw.clip_x1 = c_image_ceil(desc.clip.x2())
        raw.clip_y1 = c_image_ceil(desc.clip.y2())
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
    raw.source_id = desc.source_id
    raw.source_width = desc.source_width
    raw.source_height = desc.source_height
    raw.source_channels = desc.source_channels
    raw.source_bytes = source_bytes
    if(desc.inject_bad_vertex_buffer) { raw.inject_bad_vertex_buffer = 1u32 }
    if(desc.inject_bad_index_buffer) { raw.inject_bad_index_buffer = 1u32 }
    if(desc.inject_bad_shader) { raw.inject_bad_shader = 1u32 }
    if(desc.inject_bad_pipeline) { raw.inject_bad_pipeline = 1u32 }
    if(desc.inject_bad_draw) { raw.inject_bad_draw = 1u32 }
    if(desc.inject_bad_readback) { raw.inject_bad_readback = 1u32 }
    if(desc.inject_bad_sampler) { raw.inject_bad_sampler = 1u32 }
    if(desc.inject_bad_descriptor) { raw.inject_bad_descriptor = 1u32 }
    if(desc.inject_bad_source_upload) { raw.inject_bad_source_upload = 1u32 }
    copy_image_loader_path(&raw mut raw.loader_path[0], desc.loader_path.to_view())
    return raw
}

func fill_image_result(out : &mut GpuImageBatch, result : &mut VkImageResult) {
    out.status = c_image_status(result.status)
    out.width = result.width
    out.height = result.height
    out.format = c_image_format(result.image_format)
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
    out.quad_count = result.quad_count
    out.quads_submitted = result.quads_submitted
    out.quads_skipped = result.quads_skipped
    out.vertex_count = result.vertex_count
    out.index_count = result.index_count
    out.draw_calls = result.draw_calls
    out.nearest_quads = result.nearest_quads
    out.bilinear_quads = result.bilinear_quads
    out.clip_applied = result.clip_applied != 0u32
    out.source_id = result.source_id
    out.source_width = result.source_width
    out.source_height = result.source_height
    out.source_channels = result.source_channels
    out.source_bytes_input = result.source_bytes_input
    out.source_bytes_uploaded = result.source_bytes_uploaded
    out.sampler_bindings = result.sampler_bindings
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

// Real image-quad batch draw + readback.
//
// `source` is exactly one caller-owned straight source image whose dimensions
// are `desc.source_width * desc.source_height` and whose channel count is
// `desc.source_channels` (1=R8, 2=RG8, 3=RGB8, 4=RGBA8). RGB/R/RG are expanded
// and every source is premultiplied into the RGBA8 upload (exactly
// `r*a/255` per texel), matching the CPU image path's premultiplied filtering.
// `quads` are logical destination rects plus source-pixel rects; quads naming
// another source fail with SourceMismatch. `desc.scale` (1x/2x) multiplies each
// destination rect. `desc.clip`, when set, is device-space and becomes an
// integer vkCmdSetScissor rectangle. On any typed failure the pixel buffer is
// empty.
//
// Blend convention: the fragment shader samples premultiplied RGBA and emits
// (rgb*opacity, alpha*opacity) with a (ONE, ONE_MINUS_SRC_ALPHA) pipeline,
// matching the CPU Rasterizer's source-over image blend. Opaque, integer-aligned
// nearest quads are byte-exact; bilinear and partial-alpha cases are expected
// within one UNORM step because the CPU uses fixed-point weights and integer
// div-255 while the GPU filters in floating point.
public func image_batch_draw(desc : &GpuImageBatchDesc, source : &[u8],
                             quads : &[GpuImageQuad]) : GpuImageBatch {
    var required = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.InvalidArgument
        bad.message = string("width and height must be non-zero")
        return bad
    }
    if(required > 0xFFFFFFFFu64) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.Overflow
        bad.message = string("target byte count exceeds the 32-bit result bound")
        return bad
    }
    if(desc.width > 16384u32 || desc.height > 16384u32) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.InvalidArgument
        bad.message = string("target exceeds the supported 16384x16384 bound")
        return bad
    }
    if(quads.size() > (GPU_IMAGE_MAX_COUNT as usize)) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.CountTooLarge
        bad.message = string("quad count exceeds GPU_IMAGE_MAX_COUNT")
        return bad
    }
    if(source.size() > 0xFFFFFFFFu) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.SourceInvalid
        bad.message = string("source image exceeds the 32-bit byte bound")
        return bad
    }
    if(desc.source_channels < 1u32 || desc.source_channels > 4u32) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.SourceInvalid
        bad.message = string("source_channels must be 1..4 (R8/RG8/RGB8/RGBA8)")
        return bad
    }
    var upload_bytes = (desc.source_width as u64) * (desc.source_height as u64) * 4u64
    if(upload_bytes > 0xFFFFFFFFu64) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.Overflow
        bad.message = string("premultiplied RGBA8 source upload exceeds the 32-bit byte bound")
        return bad
    }
    var out = GpuImageBatch.empty()
    out.pixels.resize(required as usize)
    var raw_quads = build_image_raw_quads(quads)
    var raw = build_image_raw_desc(desc, source.size() as u32)
    raw.quad_count = raw_quads.size() as u32
    raw.quads = raw_quads.data() as u64
    raw.source_pixels = source.data() as u64
    var result = zeroed<VkImageResult>()
    var status = unsafe(ui_gpu_vk_image_batch(&raw mut raw,
                          raw_quads.data(), raw.quad_count,
                          source.data() as *mut u8,
                          out.pixels.data() as *mut u8, required as u32,
                          &raw mut result))
    fill_image_result(&mut out, &mut result)
    if(!out.ok()) { out.pixels.clear() }
    return out
}

// Real capability check: uploads a deterministic 16x16 RGBA source and draws
// two 8x16 nearest quads at 16x16. Availability of the image primitive, not the
// UI renderer.
public func image_batch_capabilities(selection : GpuPipelineSelection,
                                     allow_software : bool) : GpuImageBatch {
    var desc = GpuImageBatchDesc.make(16u32, 16u32)
    desc.selection = selection
    desc.allow_software = allow_software
    desc.source_id = 0u32
    desc.source_width = 16u32
    desc.source_height = 16u32
    desc.source_channels = 4u32
    var source = vector<u8>()
    source.resize(16u32 * 16u32 * 4u32)
    var data = source.mutable_data()
    var y = 0u32
    while(y < 16u32) {
        var x = 0u32
        while(x < 16u32) {
            var o = ((y * 16u32 + x) * 4u32) as size_t
            if(x < 8u32) {
                unsafe { data[o] = 255u8; data[o + 1u] = 0u8; data[o + 2u] = 0u8; data[o + 3u] = 255u8 }
            } else {
                unsafe { data[o] = 0u8; data[o + 1u] = 255u8; data[o + 2u] = 0u8; data[o + 3u] = 255u8 }
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    var batch = vector<GpuImageQuad>()
    batch.push(GpuImageQuad.make(Rect.new(0.0f, 0.0f, 8.0f, 16.0f),
                                 Rect.new(0.0f, 0.0f, 8.0f, 16.0f),
                                 1.0f, ImageFilter.Nearest, 0u32))
    batch.push(GpuImageQuad.make(Rect.new(8.0f, 0.0f, 8.0f, 16.0f),
                                 Rect.new(8.0f, 0.0f, 8.0f, 16.0f),
                                 1.0f, ImageFilter.Nearest, 0u32))
    return image_batch_draw(&desc, source.as_span(), batch.as_span())
}

public func image_batch_available(selection : GpuPipelineSelection,
                                  allow_software : bool) : bool {
    return image_batch_capabilities(selection, allow_software).ok()
}

} // namespace ui_gpu

// P3.11h/P9.6c real Vulkan RGBA image-quad batch renderer (Chemical-only).
//
// Additive to the P3.11a-g primitives. The caller supplies a batch of image
// quads (a logical destination rectangle, a source-pixel rectangle, per-quad
// opacity/filter and a source id) plus exactly one source image as straight
// RGBA8/RGB8/R8/RG8 bytes. This path premultiplies the source into an RGBA8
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
//
// The implementation is Chemical-only. The shared dynamic loader, Vulkan ABI
// subset, instance/device creation, memory/format helpers and device
// entry-point table live in src/vulkan_dyn.ch; the committed image shader words
// come from the generated src/spirv_embed.ch module. There is no C shim and no
// Vulkan development header dependency.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

public enum GpuImageStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument,
    ShaderModuleFailed, PipelineLayoutFailed, PipelineFailed, DrawFailed,
    ShaderInvalid, VertexBufferFailed, IndexBufferFailed, CountTooLarge,
    Overflow, SourceMismatch, SourceInvalid, SamplerFailed, DescriptorFailed,
    SourceUploadFailed, DeviceLost, OutOfMemory
}


// Largest batch accepted by this path. At this bound the vertex buffer is
// 16384*4*24 = 1.5 MiB and the index buffer 16384*6*4 = 384 KiB.
public const GPU_IMAGE_MAX_COUNT : u32 = 16384u32
public const GPU_IMAGE_MAX_SOURCES : u32 = 16u32
public const GPU_IMAGE_VERTEX_STRIDE : u32 = 24u32
public const GPU_IMAGE_SAMPLER_BINDINGS : u32 = 2u32

// One caller-owned source image. `source` is the id quads reference; width,
// height and channels describe tightly packed source bytes (1..4 channels).
@direct_init
public struct GpuImageSource {
    var source : u32
    var width : u32
    var height : u32
    var channels : u32
    var pixels : &[u8]

    public func make(source_ : u32, width_ : u32, height_ : u32, channels_ : u32,
                     pixels_ : &[u8]) : GpuImageSource {
        return GpuImageSource {
            source : source_, width : width_, height : height_,
            channels : channels_, pixels : pixels_
        }
    }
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

    // Pure nine-slice / image-fit decomposition for DisplayCommand conversion.
    // Active NineSlice commands decompose into the same 3x3 (or tiled center)
    // source/destination quad grid that the CPU Rasterizer.draw_image uses.
    // Non-sliced commands delegate to from_display_command (one quad). Returns
    // None for non-image/invalid commands, non-identity transforms, or when
    // tiled output would exceed GPU_IMAGE_MAX_COUNT.
    public func from_display_command_quads(c : &ui_internal::DisplayCommand,
                                           info : ui_internal::ImageRasterInfo,
                                           source_id : u32 = 0u32) : Option<vector<GpuImageQuad>> {
        if(c.kind != ui_internal::DisplayCommandKind.Image) {
            return Option.None<vector<GpuImageQuad>>()
        }
        if(!info.valid || info.width == 0u32 || info.height == 0u32) {
            return Option.None<vector<GpuImageQuad>>()
        }
        if(c.transform.m[0] != 1.0f || c.transform.m[1] != 0.0f ||
           c.transform.m[2] != 0.0f || c.transform.m[3] != 1.0f ||
           c.transform.m[4] != 0.0f || c.transform.m[5] != 0.0f) {
            return Option.None<vector<GpuImageQuad>>()
        }
        var active_slice = c.nine_slice.src_left > 0.0f || c.nine_slice.src_top > 0.0f ||
                           c.nine_slice.src_right > 0.0f || c.nine_slice.src_bottom > 0.0f
        if(!active_slice) {
            var single = GpuImageQuad.from_display_command(c, info, source_id)
            if(single is Option.None) { return Option.None<vector<GpuImageQuad>>() }
            var Some(q) = single else return Option.None<vector<GpuImageQuad>>()
            var v = vector<GpuImageQuad>()
            v.push(q)
            return Option.Some<vector<GpuImageQuad>>(v)
        }
        var iw = info.width as float
        var ih = info.height as float
        var box = c.rect
        if(box.w <= 0.0f || box.h <= 0.0f) {
            return Option.None<vector<GpuImageQuad>>()
        }
        var sl = c.nine_slice.src_left
        if(sl > iw) { sl = iw }
        var st = c.nine_slice.src_top
        if(st > ih) { st = ih }
        var sr = c.nine_slice.src_right
        if(sr > iw) { sr = iw }
        var sb = c.nine_slice.src_bottom
        if(sb > ih) { sb = ih }
        var dl = c.nine_slice.dst_left
        if(dl < 0.0f) { dl = 0.0f }
        var dt = c.nine_slice.dst_top
        if(dt < 0.0f) { dt = 0.0f }
        var dr = c.nine_slice.dst_right
        if(dr < 0.0f) { dr = 0.0f }
        var db = c.nine_slice.dst_bottom
        if(db < 0.0f) { db = 0.0f }
        var xs = zeroed<[4]float>()
        xs[0] = 0.0f; xs[1] = dl; xs[2] = box.w - dr; xs[3] = box.w
        var ys = zeroed<[4]float>()
        ys[0] = 0.0f; ys[1] = dt; ys[2] = box.h - db; ys[3] = box.h
        var sxs = zeroed<[4]float>()
        sxs[0] = 0.0f; sxs[1] = sl; sxs[2] = iw - sr; sxs[3] = iw
        var sys = zeroed<[4]float>()
        sys[0] = 0.0f; sys[1] = st; sys[2] = ih - sb; sys[3] = ih
        var quads = vector<GpuImageQuad>()
        var ry : u32 = 0u32
        while(ry < 3u32) {
            var rx : u32 = 0u32
            while(rx < 3u32) {
                var dx0 = image_minf(xs[rx as usize], xs[(rx + 1u32) as usize])
                var dx1 = image_maxf(xs[rx as usize], xs[(rx + 1u32) as usize])
                var dy0 = image_minf(ys[ry as usize], ys[(ry + 1u32) as usize])
                var dy1 = image_maxf(ys[ry as usize], ys[(ry + 1u32) as usize])
                var sx0 = image_minf(sxs[rx as usize], sxs[(rx + 1u32) as usize])
                var sx1 = image_maxf(sxs[rx as usize], sxs[(rx + 1u32) as usize])
                var sy0 = image_minf(sys[ry as usize], sys[(ry + 1u32) as usize])
                var sy1 = image_maxf(sys[ry as usize], sys[(ry + 1u32) as usize])
                if(rx == 1u32 && ry == 1u32 && c.nine_slice.tile_center &&
                   sx1 > sx0 && sy1 > sy0) {
                    var tw = sx1 - sx0
                    var th = sy1 - sy0
                    var ty = box.y + dy0
                    while(ty < box.y + dy1) {
                        var tx = box.x + dx0
                        while(tx < box.x + dx1) {
                            var w = tw
                            var h = th
                            if(tx + w > box.x + dx1) { w = box.x + dx1 - tx }
                            if(ty + h > box.y + dy1) { h = box.y + dy1 - ty }
                            if(w > 0.0f && h > 0.0f) {
                                if(quads.size() >= (GPU_IMAGE_MAX_COUNT as usize)) {
                                    return Option.None<vector<GpuImageQuad>>()
                                }
                                quads.push(GpuImageQuad.make(
                                    Rect.new(tx, ty, w, h), Rect.new(sx0, sy0, w, h),
                                    c.opacity, c.image_filter, source_id))
                            }
                            tx = tx + tw
                        }
                        ty = ty + th
                    }
                } else {
                    if(dx1 > dx0 && dy1 > dy0 && sx1 > sx0 && sy1 > sy0) {
                        quads.push(GpuImageQuad.make(
                            Rect.new(box.x + dx0, box.y + dy0, dx1 - dx0, dy1 - dy0),
                            Rect.new(sx0, sy0, sx1 - sx0, sy1 - sy0),
                            c.opacity, c.image_filter, source_id))
                    }
                }
                rx = rx + 1u32
            }
            ry = ry + 1u32
        }
        return Option.Some<vector<GpuImageQuad>>(quads)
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
    var source_count : u32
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
            source_channels : 0u32, source_count : 0u32,
            source_bytes_input : 0u32,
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

// ── small helpers ───────────────────────────────────────────────────────────

const IMAGE_MAX_DIMENSION : u32 = 16384u32
const IMAGE_PUSH_BYTES : u32 = 16u32
const IMAGE_VERTEX_STRIDE : u32 = 24u32
const IMAGE_FENCE_TIMEOUT_NS : u64 = 5000000000u64

func image_elapsed_micros(started : &std::chrono::Instant) : u64 {
    return started.elapsed().as_micros() as u64
}

func image_fail(out : &mut GpuImageBatch, status : GpuImageStatus,
                message : string_view, started : &std::chrono::Instant) {
    out.status = status
    out.message = string(message)
    out.total_micros = image_elapsed_micros(started)
    out.pixels.clear()
}

func image_vk_message(base : string_view, vk : i32) : string {
    var msg = string(base)
    msg.append_view(" (vk=")
    msg.append_integer(vk as bigint)
    msg.append(')')
    return msg
}

func image_format_enum(format : u32) : GpuPipelineFormat {
    if(format == VK_FORMAT_R8G8B8A8_UNORM) { return GpuPipelineFormat.Rgba8Unorm }
    if(format == VK_FORMAT_B8G8R8A8_UNORM) { return GpuPipelineFormat.Bgra8Unorm }
    return GpuPipelineFormat.Auto
}

func image_color_channel(value : u8) : float {
    // Convert through u32: a direct u8 -> float cast sign-extends under the
    // LLVM backend (see vulkan_offscreen.ch).
    return ((value as u32) as float) / 255.0f
}

func image_selection_code(selection : GpuPipelineSelection) : i32 {
    switch(selection) {
        GpuPipelineSelection.Auto => return VK_SELECT_AUTO
        GpuPipelineSelection.Hardware => return VK_SELECT_HARDWARE
        GpuPipelineSelection.Software => return VK_SELECT_SOFTWARE
        GpuPipelineSelection.Index => return VK_SELECT_INDEX
        default => return VK_SELECT_AUTO
    }
}

func image_apply_load_error(out : &mut GpuImageBatch, err : &VkLoadError,
                            requested : bool, started : &std::chrono::Instant) {
    switch(err) {
        UnsupportedPlatform() => { image_fail(out, GpuImageStatus.UnsupportedPlatform,
            "dlopen is unavailable on this platform", started) }
        LoaderUnavailable(detail) => {
            if(requested) {
                image_fail(out, GpuImageStatus.LoaderUnavailable,
                    "requested Vulkan loader path could not be loaded", started)
            } else {
                image_fail(out, GpuImageStatus.LoaderUnavailable, detail.to_view(), started)
            }
        }
        MissingSymbol(_) => { image_fail(out, GpuImageStatus.LoaderUnavailable,
            "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr",
            started) }
    }
}

func image_clamp_unit(v : float) : float {
    if(v != v) { return 0.0f }
    if(v < 0.0f) { return 0.0f }
    if(v > 1.0f) { return 1.0f }
    return v
}

// The C shim used isfinite(); inspect the exponent bits so NaN and the two
// infinities are rejected without depending on a math library.
union ImageF32Bits {
    var f : float
    var u : u32
}

func image_is_finite(v : float) : bool {
    var b = zeroed:unsafe<ImageF32Bits>()
    unsafe { b.f = v }
    var bits = unsafe(b.u)
    return (bits & 0x7F800000u32) != 0x7F800000u32
}

func image_floor(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) > v) { t = t - 1i32 }
    return t
}

func image_ceil(v : float) : i32 {
    if(v != v) { return 0i32 }
    if(v > 1000000000.0f) { return 1000000000i32 }
    if(v < -1000000000.0f) { return -1000000000i32 }
    var t = v as i32
    if((t as float) < v) { t = t + 1i32 }
    return t
}

func image_minf(a : float, b : float) : float {
    if(a < b) { return a }
    return b
}

func image_maxf(a : float, b : float) : float {
    if(a > b) { return a }
    return b
}

func image_is_drawable(g : GpuImageQuad) : bool {
    if(image_clamp_unit(g.opacity) <= 0.0f) { return false }
    if(!image_is_finite(g.dst.x) || !image_is_finite(g.dst.y) ||
       !image_is_finite(g.dst.w) || !image_is_finite(g.dst.h)) {
        return false
    }
    if(g.dst.w <= 0.0f || g.dst.h <= 0.0f) { return false }
    if(!image_is_finite(g.src.x) || !image_is_finite(g.src.y) ||
       !image_is_finite(g.src.w) || !image_is_finite(g.src.h)) {
        return false
    }
    if(g.src.w <= 0.0f || g.src.h <= 0.0f) { return false }
    if(g.filter != ImageFilter.Nearest && g.filter != ImageFilter.Bilinear) {
        return false
    }
    return true
}

func image_source_format_supported(props : &VkFormatProperties) : bool {
    var required = VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT |
                   VK_FORMAT_FEATURE_TRANSFER_DST_BIT
    return (props.optimal_tiling_features & required) == required
}

// ── resource guard + exact ABI layout guard ─────────────────────────────────

struct VkImageContext {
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
    var staging_buffer : *mut void
    var staging_memory : *mut void
    var readback_buffer : *mut void
    var readback_memory : *mut void
    var source_images : [16]*mut void
    var source_memories : [16]*mut void
    var source_views : [16]*mut void
    var descriptor_sets : [16]*mut void
    var source_count : u32
    var sampler : *mut void
    var linear_sampler : *mut void
    var descriptor_layout : *mut void
    var descriptor_pool : *mut void
    var fence : *mut void
    var vert_module : *mut void
    var frag_module : *mut void
    var pipeline_layout : *mut void
    var pipeline : *mut void
    var mapped : *mut void
    var mapped_memory : *mut void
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
            if(self.pipeline_layout != null &&
               self.fns.destroy_pipeline_layout != null) {
                self.fns.destroy_pipeline_layout(self.device, self.pipeline_layout, null)
            }
            if(self.frag_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.frag_module, null)
            }
            if(self.vert_module != null && self.fns.destroy_shader_module != null) {
                self.fns.destroy_shader_module(self.device, self.vert_module, null)
            }
            if(self.descriptor_pool != null && self.fns.destroy_descriptor_pool != null) {
                self.fns.destroy_descriptor_pool(self.device, self.descriptor_pool, null)
            }
            if(self.descriptor_layout != null &&
               self.fns.destroy_descriptor_set_layout != null) {
                self.fns.destroy_descriptor_set_layout(self.device, self.descriptor_layout, null)
            }
            if(self.linear_sampler != null && self.fns.destroy_sampler != null) {
                self.fns.destroy_sampler(self.device, self.linear_sampler, null)
            }
            if(self.sampler != null && self.fns.destroy_sampler != null) {
                self.fns.destroy_sampler(self.device, self.sampler, null)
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
            if(self.staging_buffer != null && self.fns.destroy_buffer != null) {
                self.fns.destroy_buffer(self.device, self.staging_buffer, null)
            }
            if(self.staging_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.staging_memory, null)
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

// Layout guard for the records the image batch hands to the loader. Every
// record is laid out for 64-bit System V / LP64 (Linux/BSD); a mismatch fails
// closed rather than handing a guessed record to the loader.
public func vulkan_image_layout_ok() : bool {
    if(sizeof(*void) != 8) { return false }
    if(sizeof(VkExtent3D) != 12) { return false }
    if(sizeof(VkRect2D) != 16) { return false }
    if(sizeof(VkImageCreateInfo) != 88) { return false }
    if(sizeof(VkBufferImageCopy) != 56) { return false }
    if(sizeof(VkSamplerCreateInfo) != 80) { return false }
    if(sizeof(VkDescriptorSetLayoutBinding) != 24) { return false }
    if(sizeof(VkDescriptorSetLayoutCreateInfo) != 32) { return false }
    if(sizeof(VkDescriptorPoolSize) != 8) { return false }
    if(sizeof(VkDescriptorPoolCreateInfo) != 40) { return false }
    if(sizeof(VkDescriptorSetAllocateInfo) != 40) { return false }
    if(sizeof(VkDescriptorImageInfo) != 24) { return false }
    if(sizeof(VkWriteDescriptorSet) != 64) { return false }
    if(sizeof(VkVertexInputBindingDescription) != 12) { return false }
    if(sizeof(VkVertexInputAttributeDescription) != 16) { return false }
    if(sizeof(VkPipelineDynamicStateCreateInfo) != 32) { return false }
    if(offsetof(VkImageCreateInfo, format) != 24) { return false }
    if(offsetof(VkImageCreateInfo, extent) != 28) { return false }
    if(offsetof(VkImageCreateInfo, usage) != 56) { return false }
    if(offsetof(VkImageCreateInfo, initial_layout) != 80) { return false }
    if(offsetof(VkBufferImageCopy, image_subresource) != 16) { return false }
    if(offsetof(VkBufferImageCopy, image_extent) != 44) { return false }
    if(offsetof(VkSamplerCreateInfo, p_next) != 8) { return false }
    if(offsetof(VkSamplerCreateInfo, mag_filter) != 20) { return false }
    if(offsetof(VkSamplerCreateInfo, address_mode_w) != 40) { return false }
    if(offsetof(VkSamplerCreateInfo, border_color) != 72) { return false }
    if(offsetof(VkDescriptorSetLayoutBinding, descriptor_type) != 4) { return false }
    if(offsetof(VkDescriptorSetLayoutBinding, stage_flags) != 12) { return false }
    if(offsetof(VkDescriptorSetLayoutCreateInfo, p_bindings) != 24) { return false }
    if(offsetof(VkDescriptorPoolCreateInfo, p_pool_sizes) != 32) { return false }
    if(offsetof(VkDescriptorSetAllocateInfo, p_set_layouts) != 32) { return false }
    if(offsetof(VkDescriptorImageInfo, image_view) != 8) { return false }
    if(offsetof(VkDescriptorImageInfo, image_layout) != 16) { return false }
    if(offsetof(VkWriteDescriptorSet, dst_set) != 16) { return false }
    if(offsetof(VkWriteDescriptorSet, descriptor_count) != 32) { return false }
    if(offsetof(VkWriteDescriptorSet, p_image_info) != 40) { return false }
    if(offsetof(VkVertexInputBindingDescription, stride) != 4) { return false }
    if(offsetof(VkVertexInputBindingDescription, input_rate) != 8) { return false }
    if(offsetof(VkVertexInputAttributeDescription, location) != 0) { return false }
    if(offsetof(VkVertexInputAttributeDescription, binding) != 4) { return false }
    if(offsetof(VkVertexInputAttributeDescription, format) != 8) { return false }
    if(offsetof(VkVertexInputAttributeDescription, offset) != 12) { return false }
    if(offsetof(VkPipelineDynamicStateCreateInfo, dynamic_state_count) != 20) { return false }
    if(offsetof(VkPipelineDynamicStateCreateInfo, p_dynamic_states) != 24) { return false }
    return true
}

func image_barrier(ctx : &VkImageContext, cmd : *mut void, image : *mut void,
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

func image_device_functions_ok(fns : &VkDeviceFunctions) : bool {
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
func image_make_buffer(ctx : &VkImageContext,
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

// ── real image-quad batch draw + readback ───────────────────────────────────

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
// Multi-source entry point: `sources` supplies every image referenced by
// drawable quads (unique source ids, up to GPU_IMAGE_MAX_SOURCES). One image
// and descriptor set (nearest + linear sampler bindings) is created per source
// and draws are emitted in quad order, rebinding on contiguous source runs.
public func image_batch_draw_sources(desc : &GpuImageBatchDesc,
                                     sources : &[GpuImageSource],
                                     quads : &[GpuImageQuad]) : GpuImageBatch {
    return image_batch_draw_impl(desc, sources.data(), sources.size() as u32, quads)
}

// Existing single-source entry point (unchanged behavior/API).
public func image_batch_draw(desc : &GpuImageBatchDesc, source : &[u8],
                             quads : &[GpuImageQuad]) : GpuImageBatch {
    var one = GpuImageSource {
        source : desc.source_id, width : desc.source_width,
        height : desc.source_height, channels : desc.source_channels,
        pixels : source
    }
    return image_batch_draw_impl(desc, &raw mut one, 1u32, quads)
}

func image_batch_draw_impl(desc : &GpuImageBatchDesc,
                           sources : *GpuImageSource, source_count : u32,
                           quads : &[GpuImageQuad]) : GpuImageBatch {
    var started = std::chrono::Instant.now()
    var required64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.InvalidArgument
        bad.message = string("width and height must be non-zero")
        return bad
    }
    if(required64 > 0xFFFFFFFFu64) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.Overflow
        bad.message = string("target byte count exceeds the 32-bit result bound")
        return bad
    }
    if(desc.width > IMAGE_MAX_DIMENSION || desc.height > IMAGE_MAX_DIMENSION) {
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
    if(source_count > GPU_IMAGE_MAX_SOURCES) {
        var bad = GpuImageBatch.empty()
        bad.status = GpuImageStatus.SourceInvalid
        bad.message = string("source image count exceeds GPU_IMAGE_MAX_SOURCES")
        return bad
    }

    var required = required64 as u32
    var out = GpuImageBatch.empty()
    out.pixels.resize(required64 as usize)
    out.bytes = required
    out.quad_count = quads.size() as u32
    out.source_id = desc.source_id
    out.source_width = desc.source_width
    out.source_height = desc.source_height
    out.source_channels = desc.source_channels
    out.source_count = 0u32
    out.vertex_shader_bytes = SPIRV_IMAGE_VERT_BYTES
    out.fragment_shader_bytes = SPIRV_IMAGE_FRAG_BYTES
    out.vertex_shader_hash = SPIRV_IMAGE_VERT_FNV1A
    out.fragment_shader_hash = SPIRV_IMAGE_FRAG_FNV1A
    out.pipeline_layout_push_bytes = IMAGE_PUSH_BYTES
    out.vertex_stride = IMAGE_VERTEX_STRIDE
    out.sampler_bindings = GPU_IMAGE_SAMPLER_BINDINGS

    var scale = desc.scale
    if(!image_is_finite(scale) || scale <= 0.0f) { scale = 1.0f }
    out.scale = scale

    var source_used = zeroed<[16]bool>()
    var source_order = zeroed<[16]u32>()
    var desc_of_slot = zeroed<[16]i32>()
    var source_offsets = zeroed<[16]u64>()
    var used_sources : u32 = 0u32
    var total_upload_bytes : u64 = 0u64

    var kept : u32 = 0u32
    var i : size_t = 0u
    while(i < quads.size()) {
        var g = unsafe(quads.data()[i])
        if(!image_is_drawable(g)) {
            out.quads_skipped = out.quads_skipped + 1u32
        } else {
            var slot : i32 = -1i32
            var matches : u32 = 0u32
            var sj : u32 = 0u32
            while(sj < source_count) {
                var src_e = unsafe(sources[sj as usize])
                if(src_e.source == g.source) {
                    if(matches == 0u32) { slot = sj as i32 }
                    matches = matches + 1u32
                }
                sj = sj + 1u32
            }
            if(slot < 0i32) {
                image_fail(&mut out, GpuImageStatus.SourceMismatch,
                    "image quad references a source that was not supplied", &started)
                return out
            }
            if(matches > 1u32) {
                image_fail(&mut out, GpuImageStatus.SourceInvalid,
                    "duplicate source id in image batch sources", &started)
                return out
            }
            source_used[slot as usize] = true
            if(g.filter == ImageFilter.Bilinear) {
                out.bilinear_quads = out.bilinear_quads + 1u32
            } else {
                out.nearest_quads = out.nearest_quads + 1u32
            }
            out.quads_submitted = out.quads_submitted + 1u32
            kept = kept + 1u32
        }
        i = i + 1u
    }

    if(kept > 0u32) {
        var s : u32 = 0u32
        while(s < source_count) {
            if(source_used[s as usize]) {
                var src_e = unsafe(sources[s as usize])
                if(src_e.pixels.size() > 0xFFFFFFFFu) {
                    image_fail(&mut out, GpuImageStatus.SourceInvalid,
                        "source image exceeds the 32-bit byte bound", &started)
                    return out
                }
                if(src_e.width == 0u32 || src_e.height == 0u32 ||
                   src_e.width > IMAGE_MAX_DIMENSION || src_e.height > IMAGE_MAX_DIMENSION) {
                    image_fail(&mut out, GpuImageStatus.SourceInvalid,
                        "source image extent must be non-zero and within 16384x16384",
                        &started)
                    return out
                }
                if(src_e.channels < 1u32 || src_e.channels > 4u32) {
                    image_fail(&mut out, GpuImageStatus.SourceInvalid,
                        "source image must have 1..4 channels (R8/RG8/RGB8/RGBA8)",
                        &started)
                    return out
                }
                var source_pixels_required = (src_e.width as u64) * (src_e.height as u64) * (src_e.channels as u64)
                if(source_pixels_required == 0u64 ||
                   source_pixels_required > 0xFFFFFFFFu64 ||
                   (source_pixels_required as u32) != (src_e.pixels.size() as u32)) {
                    image_fail(&mut out, GpuImageStatus.SourceInvalid,
                        "source_bytes must equal source_width*source_height*source_channels",
                        &started)
                    return out
                }
                var upload_bytes = (src_e.width as u64) * (src_e.height as u64) * 4u64
                if(upload_bytes > 0xFFFFFFFFu64) {
                    image_fail(&mut out, GpuImageStatus.Overflow,
                        "premultiplied RGBA8 source upload exceeds the 32-bit byte bound",
                        &started)
                    return out
                }
                if(src_e.pixels.data() == null) {
                    image_fail(&mut out, GpuImageStatus.SourceInvalid,
                        "image batch needs a non-null source image", &started)
                    return out
                }
                desc_of_slot[s as usize] = used_sources as i32
                source_order[used_sources as usize] = s
                source_offsets[used_sources as usize] = total_upload_bytes
                total_upload_bytes = total_upload_bytes + upload_bytes
                if(total_upload_bytes > 0xFFFFFFFFu64) {
                    image_fail(&mut out, GpuImageStatus.Overflow,
                        "combined premultiplied source upload exceeds the 32-bit byte bound",
                        &started)
                    return out
                }
                out.source_bytes_input = out.source_bytes_input + (src_e.pixels.size() as u32)
                used_sources = used_sources + 1u32
            }
            s = s + 1u32
        }
        out.source_count = used_sources
        if(used_sources > 0u32) {
            var first_src = unsafe(sources[source_order[0] as usize])
            out.source_id = first_src.source
            out.source_width = first_src.width
            out.source_height = first_src.height
            out.source_channels = first_src.channels
        }
    }

    var index_count = kept * 6u32
    out.index_count = index_count
    out.vertex_count = kept * 4u32

    if(!vulkan_probe_layout_ok() || !vulkan_offscreen_layout_ok() ||
       !vulkan_pipeline_layout_ok() || !vulkan_texture_layout_ok() ||
       !vulkan_rect_layout_ok() || !vulkan_image_layout_ok()) {
        image_fail(&mut out, GpuImageStatus.InternalError,
                   "Vulkan ABI layout mismatch", &started)
        return out
    }
    if(!vulkan_dyn_supported()) {
        image_fail(&mut out, GpuImageStatus.UnsupportedPlatform,
                   "dlopen is unavailable on this platform", &started)
        return out
    }

    var requested_loader = desc.loader_path.size() > 0u
    var opened = open_vulkan_loader(desc.loader_path.to_view())
    if(opened.is_err()) {
        var Err(load_err) = opened else return out
        image_apply_load_error(&mut out, &load_err, requested_loader, &started)
        return out
    }
    var Ok(loader) = opened else return out
    if(loader.get_instance_proc == null || loader.get_device_proc == null) {
        image_fail(&mut out, GpuImageStatus.LoaderUnavailable,
            "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr",
            &started)
        return out
    }

    var created = vk_create_instance(&loader, "Chemical UI image batch\0" as *char,
                                     null, 0u32)
    var instance_guard = VkInstanceGuard { instance : created.instance,
                                           destroy : created.destroy }
    if(!created.attempted) {
        image_fail(&mut out, GpuImageStatus.LoaderUnavailable,
                   "Vulkan loader is missing vkCreateInstance", &started)
        return out
    }
    if(created.result != 0i32 || created.instance == null) {
        var msg = image_vk_message("vkCreateInstance failed", created.result)
        image_fail(&mut out, GpuImageStatus.InstanceFailed, msg.to_view(), &started)
        return out
    }
    var instance = instance_guard.instance
    var destroy_instance = created.destroy

    var enumerate_raw = instance_proc_or_null(&loader, instance,
                                              "vkEnumeratePhysicalDevices\0" as *char)
    var props_raw = instance_proc_or_null(&loader, instance,
                                          "vkGetPhysicalDeviceProperties\0" as *char)
    var queues_raw = instance_proc_or_null(&loader, instance,
                                           "vkGetPhysicalDeviceQueueFamilyProperties\0" as *char)
    var memory_raw = instance_proc_or_null(&loader, instance,
                                           "vkGetPhysicalDeviceMemoryProperties\0" as *char)
    var format_raw = instance_proc_or_null(&loader, instance,
                                           "vkGetPhysicalDeviceFormatProperties\0" as *char)
    var create_device_raw = instance_proc_or_null(&loader, instance,
                                                  "vkCreateDevice\0" as *char)
    if(enumerate_raw == null || props_raw == null || queues_raw == null ||
       memory_raw == null || format_raw == null || create_device_raw == null ||
       destroy_instance == null) {
        image_fail(&mut out, GpuImageStatus.InstanceFailed,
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
        var msg = image_vk_message("vkEnumeratePhysicalDevices(count) failed",
                                   result as i32)
        image_fail(&mut out, GpuImageStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(physical_count == 0u32) {
        image_fail(&mut out, GpuImageStatus.NoDevice,
            "Vulkan loader/instance present but no physical device was enumerated",
            &started)
        return out
    }
    if(physical_count > VK_PROBE_MAX_PHYSICAL_DEVICES) {
        physical_count = VK_PROBE_MAX_PHYSICAL_DEVICES
    }
    var physical = zeroed<[16]*mut void>()
    result = unsafe(enumerate_devices(instance, &raw mut physical_count,
                                      &raw mut physical[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = image_vk_message("vkEnumeratePhysicalDevices(devices) failed",
                                   result as i32)
        image_fail(&mut out, GpuImageStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }

    var selection = vulkan_select_physical_device(&raw mut physical[0], physical_count,
                                                  get_props, get_queues, get_memory,
                                                  image_selection_code(desc.selection),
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
        image_fail(&mut out, GpuImageStatus.NoDevice, why.to_view(), &started)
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
        image_fail(&mut out, GpuImageStatus.UnsupportedPlatform,
            "physical device does not support the requested RGBA8/BGRA8 color-attachment + transfer-src format",
            &started)
        return out
    }

    if(kept > 0u32) {
        var source_props = zeroed<VkFormatProperties>()
        unsafe { get_format(selection.chosen, VK_FORMAT_R8G8B8A8_UNORM,
                            &raw mut source_props) }
        if(!image_source_format_supported(&source_props)) {
            image_fail(&mut out, GpuImageStatus.UnsupportedPlatform,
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
        var msg = image_vk_message("vkCreateDevice failed", result as i32)
        image_fail(&mut out, GpuImageStatus.DeviceFailed, msg.to_view(), &started)
        return out
    }

    var ctx = zeroed:unsafe<VkImageContext>()
    ctx.device = device
    vk_load_device_functions(&mut ctx.fns, &loader, device, instance)
    if(!image_device_functions_ok(&ctx.fns)) {
        image_fail(&mut out, GpuImageStatus.InternalError,
                   "logical device is missing required device-level entry points",
                   &started)
        return out
    }

    var queue : *mut void = null
    unsafe { ctx.fns.get_device_queue(device, selection.graphics_family, 0u32,
                                      &raw mut queue) }
    if(queue == null) {
        image_fail(&mut out, GpuImageStatus.QueueFailed,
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
        var msg = image_vk_message("vkCreateImage failed", result as i32)
        image_fail(&mut out, GpuImageStatus.ImageFailed, msg.to_view(), &started)
        return out
    }
    var image_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.fns.get_image_memory_requirements(device, ctx.image,
                                                   &raw mut image_req) }
    var image_type = vulkan_memory_type(&selection.memory, image_req.memory_type_bits,
                                        VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
    if(image_type < 0i32) {
        image_fail(&mut out, GpuImageStatus.MemoryFailed,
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
        var msg = image_vk_message("vkAllocateMemory(image) failed", result as i32)
        image_fail(&mut out, GpuImageStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.fns.bind_image_memory(device, ctx.image, ctx.image_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = image_vk_message("vkBindImageMemory failed", result as i32)
        image_fail(&mut out, GpuImageStatus.MemoryFailed, msg.to_view(), &started)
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
        var msg = image_vk_message("vkCreateImageView failed", result as i32)
        image_fail(&mut out, GpuImageStatus.ImageFailed, msg.to_view(), &started)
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
        var msg = image_vk_message("vkCreateRenderPass failed", result as i32)
        image_fail(&mut out, GpuImageStatus.RenderPassFailed, msg.to_view(), &started)
        return out
    }

    if(kept > 0u32) {
        // Upload every used caller-owned source image, premultiplied into
        // RGBA8, into one staging buffer and one device-local image per source.
        ctx.source_count = used_sources
        var ast = image_make_buffer(&ctx, &selection.memory, total_upload_bytes,
                                    VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
                                    &raw mut ctx.staging_buffer,
                                    &raw mut ctx.staging_memory)
        if(ast != 0i32) {
            var msg = string("vkBindBufferMemory(source staging) failed")
            if(ast == 1i32) {
                msg = string("vkCreateBuffer(source staging) failed")
            } else if(ast == 2i32) {
                msg = string("no HOST_VISIBLE memory type for the source staging buffer")
            } else if(ast == 3i32) {
                msg = string("vkAllocateMemory(source staging) failed")
            }
            image_fail(&mut out, GpuImageStatus.SourceUploadFailed, msg.to_view(), &started)
            return out
        }
        var staging_map : *mut void = null
        result = unsafe(ctx.fns.map_memory(device, ctx.staging_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut staging_map))
        if(result != VkResult.Success || staging_map == null) {
            var msg = image_vk_message("vkMapMemory(source staging) failed", result as i32)
            image_fail(&mut out, GpuImageStatus.SourceUploadFailed, msg.to_view(), &started)
            return out
        }
        ctx.mapped = staging_map
        ctx.mapped_memory = ctx.staging_memory
        if(desc.inject_bad_source_upload) {
            image_fail(&mut out, GpuImageStatus.SourceUploadFailed,
                       "injected source upload failure", &started)
            return out
        }
        var up : u32 = 0u32
        while(up < used_sources) {
            var src_e = unsafe(sources[source_order[up as usize] as usize])
            var dst : *mut u8 = null
            unsafe { dst = (staging_map as *mut u8) + (source_offsets[up as usize] as usize) }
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
            up = up + 1u32
        }
        var srange = zeroed<VkMappedMemoryRange>()
        srange.s_type = VkStructureType.MappedMemoryRange
        srange.memory = ctx.staging_memory
        srange.offset = 0u64
        srange.size = VK_WHOLE_SIZE
        unsafe { var _flush_staging = ctx.fns.flush_mapped_memory_ranges(
                    device, 1u32, &raw mut srange) }
        unsafe { ctx.fns.unmap_memory(device, ctx.staging_memory) }
        ctx.mapped = null
        ctx.mapped_memory = null

        var ip : u32 = 0u32
        while(ip < used_sources) {
            var src_e = unsafe(sources[source_order[ip as usize] as usize])
            image_info = zeroed<VkImageCreateInfo>()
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
            result = unsafe(ctx.fns.create_image(device, &raw mut image_info, null,
                                                 &raw mut ctx.source_images[ip as usize]))
            if(result != VkResult.Success || ctx.source_images[ip as usize] == null) {
                var msg = image_vk_message("vkCreateImage(source) failed", result as i32)
                image_fail(&mut out, GpuImageStatus.ImageFailed, msg.to_view(), &started)
                return out
            }
            var source_req = zeroed<VkMemoryRequirements>()
            unsafe { ctx.fns.get_image_memory_requirements(device, ctx.source_images[ip as usize],
                                                           &raw mut source_req) }
            var source_type = vulkan_memory_type(&selection.memory, source_req.memory_type_bits,
                                                 VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
            if(source_type < 0i32) {
                image_fail(&mut out, GpuImageStatus.MemoryFailed,
                           "no DEVICE_LOCAL memory type satisfies the source image",
                           &started)
                return out
            }
            var source_alloc = zeroed<VkMemoryAllocateInfo>()
            source_alloc.s_type = VkStructureType.MemoryAllocateInfo
            source_alloc.allocation_size = source_req.size
            source_alloc.memory_type_index = source_type as u32
            result = unsafe(ctx.fns.allocate_memory(device, &raw mut source_alloc, null,
                                                    &raw mut ctx.source_memories[ip as usize]))
            if(result != VkResult.Success || ctx.source_memories[ip as usize] == null) {
                var msg = image_vk_message("vkAllocateMemory(source) failed", result as i32)
                image_fail(&mut out, GpuImageStatus.MemoryFailed, msg.to_view(), &started)
                return out
            }
            result = unsafe(ctx.fns.bind_image_memory(device, ctx.source_images[ip as usize],
                                                      ctx.source_memories[ip as usize], 0u64))
            if(result != VkResult.Success) {
                var msg = image_vk_message("vkBindImageMemory(source) failed", result as i32)
                image_fail(&mut out, GpuImageStatus.MemoryFailed, msg.to_view(), &started)
                return out
            }
            view_info = zeroed<VkImageViewCreateInfo>()
            view_info.s_type = VkStructureType.ImageViewCreateInfo
            view_info.image = ctx.source_images[ip as usize]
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
            result = unsafe(ctx.fns.create_image_view(device, &raw mut view_info, null,
                                                      &raw mut ctx.source_views[ip as usize]))
            if(result != VkResult.Success || ctx.source_views[ip as usize] == null) {
                var msg = image_vk_message("vkCreateImageView(source) failed", result as i32)
                image_fail(&mut out, GpuImageStatus.ImageFailed, msg.to_view(), &started)
                return out
            }
            ip = ip + 1u32
        }

        var sampler_info = zeroed<VkSamplerCreateInfo>()
        sampler_info.s_type = VkStructureType.SamplerCreateInfo
        sampler_info.mag_filter = VK_FILTER_NEAREST
        sampler_info.min_filter = VK_FILTER_NEAREST
        sampler_info.mipmap_mode = VK_SAMPLER_MIPMAP_MODE_NEAREST
        sampler_info.address_mode_u = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
        sampler_info.address_mode_v = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
        sampler_info.address_mode_w = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
        sampler_info.max_anisotropy = 1.0f
        sampler_info.border_color = VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK
        if(desc.inject_bad_sampler) {
            sampler_info.mipmap_mode = 99u32
            sampler_info.address_mode_u = 99u32
            sampler_info.address_mode_v = 99u32
            sampler_info.address_mode_w = 99u32
        }
        result = unsafe(ctx.fns.create_sampler(device, &raw mut sampler_info, null,
                                              &raw mut ctx.sampler))
        if(result != VkResult.Success || ctx.sampler == null) {
            var msg = image_vk_message("vkCreateSampler(nearest) failed", result as i32)
            image_fail(&mut out, GpuImageStatus.SamplerFailed, msg.to_view(), &started)
            return out
        }
        if(desc.inject_bad_sampler) {
            image_fail(&mut out, GpuImageStatus.SamplerFailed,
                "injected invalid sampler was unexpectedly accepted by the driver",
                &started)
            return out
        }
        sampler_info = zeroed<VkSamplerCreateInfo>()
        sampler_info.s_type = VkStructureType.SamplerCreateInfo
        sampler_info.mag_filter = VK_FILTER_LINEAR
        sampler_info.min_filter = VK_FILTER_LINEAR
        sampler_info.mipmap_mode = VK_SAMPLER_MIPMAP_MODE_NEAREST
        sampler_info.address_mode_u = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
        sampler_info.address_mode_v = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
        sampler_info.address_mode_w = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
        sampler_info.max_anisotropy = 1.0f
        sampler_info.border_color = VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK
        result = unsafe(ctx.fns.create_sampler(device, &raw mut sampler_info, null,
                                              &raw mut ctx.linear_sampler))
        if(result != VkResult.Success || ctx.linear_sampler == null) {
            var msg = image_vk_message("vkCreateSampler(linear) failed", result as i32)
            image_fail(&mut out, GpuImageStatus.SamplerFailed, msg.to_view(), &started)
            return out
        }

        var descriptor_bindings = zeroed<[2]VkDescriptorSetLayoutBinding>()
        descriptor_bindings[0].binding = 0u32
        descriptor_bindings[0].descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
        if(desc.inject_bad_descriptor) {
            descriptor_bindings[0].descriptor_type = 0xFFFFFFFFu32
        }
        descriptor_bindings[0].descriptor_count = 1u32
        descriptor_bindings[0].stage_flags = VK_SHADER_STAGE_FRAGMENT_BIT
        descriptor_bindings[1].binding = 1u32
        descriptor_bindings[1].descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
        if(desc.inject_bad_descriptor) {
            descriptor_bindings[1].descriptor_type = 0xFFFFFFFFu32
        }
        descriptor_bindings[1].descriptor_count = 1u32
        descriptor_bindings[1].stage_flags = VK_SHADER_STAGE_FRAGMENT_BIT
        var descriptor_layout_info = zeroed<VkDescriptorSetLayoutCreateInfo>()
        descriptor_layout_info.s_type = VkStructureType.DescriptorSetLayoutCreateInfo
        descriptor_layout_info.binding_count = 2u32
        descriptor_layout_info.p_bindings = &raw mut descriptor_bindings[0]
        result = unsafe(ctx.fns.create_descriptor_set_layout(device,
                        &raw mut descriptor_layout_info, null,
                        &raw mut ctx.descriptor_layout))
        if(result != VkResult.Success || ctx.descriptor_layout == null) {
            var msg = image_vk_message("vkCreateDescriptorSetLayout failed", result as i32)
            image_fail(&mut out, GpuImageStatus.DescriptorFailed, msg.to_view(), &started)
            return out
        }
        if(desc.inject_bad_descriptor) {
            image_fail(&mut out, GpuImageStatus.DescriptorFailed,
                "injected invalid descriptor was unexpectedly accepted by the driver",
                &started)
            return out
        }
        var descriptor_pool_size = zeroed<VkDescriptorPoolSize>()
        descriptor_pool_size.type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
        descriptor_pool_size.descriptor_count = used_sources * 2u32
        var descriptor_pool_info = zeroed<VkDescriptorPoolCreateInfo>()
        descriptor_pool_info.s_type = VkStructureType.DescriptorPoolCreateInfo
        descriptor_pool_info.max_sets = used_sources
        descriptor_pool_info.pool_size_count = 1u32
        descriptor_pool_info.p_pool_sizes = &raw mut descriptor_pool_size
        result = unsafe(ctx.fns.create_descriptor_pool(device,
                        &raw mut descriptor_pool_info, null,
                        &raw mut ctx.descriptor_pool))
        if(result != VkResult.Success || ctx.descriptor_pool == null) {
            var msg = image_vk_message("vkCreateDescriptorPool failed", result as i32)
            image_fail(&mut out, GpuImageStatus.DescriptorFailed, msg.to_view(), &started)
            return out
        }
        var set_layouts = zeroed<[16]*mut void>()
        var sl : u32 = 0u32
        while(sl < used_sources) {
            set_layouts[sl as usize] = ctx.descriptor_layout
            sl = sl + 1u32
        }
        var descriptor_alloc = zeroed<VkDescriptorSetAllocateInfo>()
        descriptor_alloc.s_type = VkStructureType.DescriptorSetAllocateInfo
        descriptor_alloc.descriptor_pool = ctx.descriptor_pool
        descriptor_alloc.descriptor_set_count = used_sources
        descriptor_alloc.p_set_layouts = &raw mut set_layouts[0]
        result = unsafe(ctx.fns.allocate_descriptor_sets(device, &raw mut descriptor_alloc,
                                                         &raw mut ctx.descriptor_sets[0]))
        if(result != VkResult.Success || ctx.descriptor_sets[0] == null) {
            var msg = image_vk_message("vkAllocateDescriptorSets failed", result as i32)
            image_fail(&mut out, GpuImageStatus.DescriptorFailed, msg.to_view(), &started)
            return out
        }
        var ds : u32 = 0u32
        while(ds < used_sources) {
            var descriptor_images = zeroed<[2]VkDescriptorImageInfo>()
            descriptor_images[0].sampler = ctx.sampler
            descriptor_images[0].image_view = ctx.source_views[ds as usize]
            descriptor_images[0].image_layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
            descriptor_images[1].sampler = ctx.linear_sampler
            descriptor_images[1].image_view = ctx.source_views[ds as usize]
            descriptor_images[1].image_layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
            var descriptor_writes = zeroed<[2]VkWriteDescriptorSet>()
            descriptor_writes[0].s_type = VkStructureType.WriteDescriptorSet
            descriptor_writes[0].dst_set = ctx.descriptor_sets[ds as usize]
            descriptor_writes[0].dst_binding = 0u32
            descriptor_writes[0].descriptor_count = 1u32
            descriptor_writes[0].descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
            descriptor_writes[0].p_image_info = &raw mut descriptor_images[0]
            descriptor_writes[1].s_type = VkStructureType.WriteDescriptorSet
            descriptor_writes[1].dst_set = ctx.descriptor_sets[ds as usize]
            descriptor_writes[1].dst_binding = 1u32
            descriptor_writes[1].descriptor_count = 1u32
            descriptor_writes[1].descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
            descriptor_writes[1].p_image_info = &raw mut descriptor_images[1]
            unsafe { ctx.fns.update_descriptor_sets(device, 2u32,
                                                    &raw mut descriptor_writes[0], 0u32, null) }
            ds = ds + 1u32
        }
        out.source_bytes_uploaded = total_upload_bytes as u32

        var bad_spirv_word : u32 = 0xdeadbeefu32
        var sm_info = zeroed<VkShaderModuleCreateInfo>()
        sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
        sm_info.code_size = SPIRV_IMAGE_VERT_BYTES as usize
        sm_info.p_code = &raw SPIRV_IMAGE_VERT_WORDS[0]
        if(desc.inject_bad_shader) {
            sm_info.code_size = 4u
            sm_info.p_code = &raw mut bad_spirv_word
        }
        result = unsafe(ctx.fns.create_shader_module(device, &raw mut sm_info, null,
                                                     &raw mut ctx.vert_module))
        if(result != VkResult.Success || ctx.vert_module == null) {
            var msg = image_vk_message("vkCreateShaderModule(vertex) rejected the SPIR-V",
                                       result as i32)
            image_fail(&mut out, GpuImageStatus.ShaderModuleFailed, msg.to_view(), &started)
            return out
        }
        if(desc.inject_bad_shader) {
            image_fail(&mut out, GpuImageStatus.ShaderInvalid,
                "injected invalid SPIR-V was unexpectedly accepted by the driver",
                &started)
            return out
        }
        sm_info = zeroed<VkShaderModuleCreateInfo>()
        sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
        sm_info.code_size = SPIRV_IMAGE_FRAG_BYTES as usize
        sm_info.p_code = &raw SPIRV_IMAGE_FRAG_WORDS[0]
        result = unsafe(ctx.fns.create_shader_module(device, &raw mut sm_info, null,
                                                     &raw mut ctx.frag_module))
        if(result != VkResult.Success || ctx.frag_module == null) {
            var msg = image_vk_message("vkCreateShaderModule(fragment) rejected the SPIR-V",
                                       result as i32)
            image_fail(&mut out, GpuImageStatus.ShaderModuleFailed, msg.to_view(), &started)
            return out
        }

        var push_range = zeroed<VkPushConstantRange>()
        push_range.stage_flags = VK_SHADER_STAGE_VERTEX_BIT
        push_range.offset = 0u32
        push_range.size = IMAGE_PUSH_BYTES
        var layout_info = zeroed<VkPipelineLayoutCreateInfo>()
        layout_info.s_type = VkStructureType.PipelineLayoutCreateInfo
        layout_info.set_layout_count = 1u32
        layout_info.p_set_layouts = &raw mut ctx.descriptor_layout as *void
        layout_info.push_constant_range_count = 1u32
        layout_info.p_push_constant_ranges = &raw mut push_range
        result = unsafe(ctx.fns.create_pipeline_layout(device, &raw mut layout_info, null,
                                                       &raw mut ctx.pipeline_layout))
        if(result != VkResult.Success || ctx.pipeline_layout == null) {
            var msg = image_vk_message("vkCreatePipelineLayout failed", result as i32)
            image_fail(&mut out, GpuImageStatus.PipelineLayoutFailed, msg.to_view(), &started)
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
        binding.stride = IMAGE_VERTEX_STRIDE
        binding.input_rate = VK_VERTEX_INPUT_RATE_VERTEX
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
        var vertex_input = zeroed<VkPipelineVertexInputStateCreateInfo>()
        vertex_input.s_type = VkStructureType.PipelineVertexInputStateCreateInfo
        vertex_input.vertex_binding_description_count = 1u32
        vertex_input.p_vertex_binding_descriptions = &raw mut binding as *void
        vertex_input.vertex_attribute_description_count = 3u32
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
            var msg = image_vk_message("vkCreateGraphicsPipelines failed", result as i32)
            image_fail(&mut out, GpuImageStatus.PipelineFailed, msg.to_view(), &started)
            return out
        }
        if(desc.inject_bad_pipeline) {
            image_fail(&mut out, GpuImageStatus.PipelineFailed,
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
        var msg = image_vk_message("vkCreateFramebuffer failed", result as i32)
        image_fail(&mut out, GpuImageStatus.FramebufferFailed, msg.to_view(), &started)
        return out
    }

    var pool_info = zeroed<VkCommandPoolCreateInfo>()
    pool_info.s_type = VkStructureType.CommandPoolCreateInfo
    pool_info.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT
    pool_info.queue_family_index = selection.graphics_family
    result = unsafe(ctx.fns.create_command_pool(device, &raw mut pool_info, null,
                                               &raw mut ctx.pool))
    if(result != VkResult.Success || ctx.pool == null) {
        var msg = image_vk_message("vkCreateCommandPool failed", result as i32)
        image_fail(&mut out, GpuImageStatus.CommandFailed, msg.to_view(), &started)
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
        var msg = image_vk_message("vkAllocateCommandBuffers failed", result as i32)
        image_fail(&mut out, GpuImageStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    if(kept > 0u32) {
        if(desc.inject_bad_vertex_buffer) {
            image_fail(&mut out, GpuImageStatus.VertexBufferFailed,
                       "injected vertex buffer failure", &started)
            return out
        }
        if(desc.inject_bad_index_buffer) {
            image_fail(&mut out, GpuImageStatus.IndexBufferFailed,
                       "injected index buffer failure", &started)
            return out
        }
        var vertex_bytes = (kept as u64) * 4u64 * IMAGE_VERTEX_STRIDE as u64
        var index_bytes = (kept as u64) * 6u64 * 4u64
        var buf_status = image_make_buffer(&ctx, &selection.memory, vertex_bytes,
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
            image_fail(&mut out, GpuImageStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        buf_status = image_make_buffer(&ctx, &selection.memory, index_bytes,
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
            image_fail(&mut out, GpuImageStatus.IndexBufferFailed, msg.to_view(), &started)
            return out
        }

        var mapped : *mut void = null
        result = unsafe(ctx.fns.map_memory(device, ctx.vertex_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = image_vk_message("vkMapMemory(vertex) failed", result as i32)
            image_fail(&mut out, GpuImageStatus.VertexBufferFailed, msg.to_view(), &started)
            return out
        }
        var vertex_write = mapped as *mut float
        var written : u32 = 0u32
        var source_idx : u32 = 0u32
        while(source_idx < (quads.size() as u32)) {
            var g = unsafe(quads.data()[source_idx as usize])
            if(image_is_drawable(g)) {
                var sw = 1.0f
                var sh = 1.0f
                var ls : u32 = 0u32
                while(ls < source_count) {
                    var s_ent = unsafe(sources[ls as usize])
                    if(s_ent.source == g.source) {
                        sw = s_ent.width as float
                        sh = s_ent.height as float
                        break
                    }
                    ls = ls + 1u32
                }
                var x0 = g.dst.x * scale
                var y0 = g.dst.y * scale
                var x1 = (g.dst.x + g.dst.w) * scale
                var y1 = (g.dst.y + g.dst.h) * scale
                if(image_is_finite(x0) && image_is_finite(y0) &&
                   image_is_finite(x1) && image_is_finite(y1)) {
                    var u0 = g.src.x / sw
                    var v0 = g.src.y / sh
                    var u1 = (g.src.x + g.src.w) / sw
                    var v1 = (g.src.y + g.src.h) / sh
                    var op = image_clamp_unit(g.opacity)
                    var lin = 0.0f
                    if(g.filter == ImageFilter.Bilinear) { lin = 1.0f }
                    var base : size_t = (written as size_t) * 24u
                    unsafe {
                        vertex_write[base + 0u] = x0
                        vertex_write[base + 1u] = y0
                        vertex_write[base + 2u] = u0
                        vertex_write[base + 3u] = v0
                        vertex_write[base + 4u] = op
                        vertex_write[base + 5u] = lin
                        vertex_write[base + 6u] = x1
                        vertex_write[base + 7u] = y0
                        vertex_write[base + 8u] = u1
                        vertex_write[base + 9u] = v0
                        vertex_write[base + 10u] = op
                        vertex_write[base + 11u] = lin
                        vertex_write[base + 12u] = x1
                        vertex_write[base + 13u] = y1
                        vertex_write[base + 14u] = u1
                        vertex_write[base + 15u] = v1
                        vertex_write[base + 16u] = op
                        vertex_write[base + 17u] = lin
                        vertex_write[base + 18u] = x0
                        vertex_write[base + 19u] = y1
                        vertex_write[base + 20u] = u0
                        vertex_write[base + 21u] = v1
                        vertex_write[base + 22u] = op
                        vertex_write[base + 23u] = lin
                    }
                    written = written + 1u32
                }
            }
            source_idx = source_idx + 1u32
        }
        var range = zeroed<VkMappedMemoryRange>()
        range.s_type = VkStructureType.MappedMemoryRange
        range.memory = ctx.vertex_memory
        range.offset = 0u64
        range.size = VK_WHOLE_SIZE
        unsafe { var _flush_v = ctx.fns.flush_mapped_memory_ranges(device, 1u32,
                                                                   &raw mut range) }
        unsafe { ctx.fns.unmap_memory(device, ctx.vertex_memory) }

        mapped = null
        result = unsafe(ctx.fns.map_memory(device, ctx.index_memory, 0u64,
                                           VK_WHOLE_SIZE, 0u32, &raw mut mapped))
        if(result != VkResult.Success || mapped == null) {
            var msg = image_vk_message("vkMapMemory(index) failed", result as i32)
            image_fail(&mut out, GpuImageStatus.IndexBufferFailed, msg.to_view(), &started)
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
        unsafe { var _flush_i = ctx.fns.flush_mapped_memory_ranges(device, 1u32,
                                                                   &raw mut range) }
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
        var msg = image_vk_message("vkCreateBuffer(readback) failed", result as i32)
        image_fail(&mut out, GpuImageStatus.MemoryFailed, msg.to_view(), &started)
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
        image_fail(&mut out, GpuImageStatus.MemoryFailed,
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
        var msg = image_vk_message("vkAllocateMemory(readback) failed", result as i32)
        image_fail(&mut out, GpuImageStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.fns.bind_buffer_memory(device, ctx.readback_buffer,
                                              ctx.readback_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = image_vk_message("vkBindBufferMemory(readback) failed", result as i32)
        image_fail(&mut out, GpuImageStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }

    var begin_info = zeroed<VkCommandBufferBeginInfo>()
    begin_info.s_type = VkStructureType.CommandBufferBeginInfo
    begin_info.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
    result = unsafe(ctx.fns.begin_command_buffer(ctx.cmd, &raw mut begin_info))
    if(result != VkResult.Success) {
        var msg = image_vk_message("vkBeginCommandBuffer failed", result as i32)
        image_fail(&mut out, GpuImageStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    if(kept > 0u32) {
        var cp : u32 = 0u32
        while(cp < used_sources) {
            var src_e = unsafe(sources[source_order[cp as usize] as usize])
            image_barrier(&ctx, ctx.cmd, ctx.source_images[cp as usize],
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
                ctx.fns.cmd_copy_buffer_to_image(ctx.cmd, ctx.staging_buffer,
                                                 ctx.source_images[cp as usize],
                                                 VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                                 1u32, &raw mut source_copy)
            }
            image_barrier(&ctx, ctx.cmd, ctx.source_images[cp as usize],
                          VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                          VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                          VK_PIPELINE_STAGE_TRANSFER_BIT,
                          VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                          VK_ACCESS_TRANSFER_WRITE_BIT,
                          VK_ACCESS_SHADER_READ_BIT)
            cp = cp + 1u32
        }
    }
    image_barrier(&ctx, ctx.cmd, ctx.image,
                  VK_IMAGE_LAYOUT_UNDEFINED,
                  VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                  VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                  VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                  0u32,
                  VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT)

    var clear_value = zeroed<VkClearValue>()
    unsafe {
        clear_value.color.float32[0] = image_color_channel(desc.clear.r)
        clear_value.color.float32[1] = image_color_channel(desc.clear.g)
        clear_value.color.float32[2] = image_color_channel(desc.clear.b)
        clear_value.color.float32[3] = image_color_channel(desc.clear.a)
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

    if(kept > 0u32 && index_count > 0u32) {
        var cx0 = 0i32
        var cy0 = 0i32
        var cx1 = desc.width as i32
        var cy1 = desc.height as i32
        if(desc.has_clip) {
            cx0 = image_floor(desc.clip.x)
            cy0 = image_floor(desc.clip.y)
            cx1 = image_ceil(desc.clip.x2())
            cy1 = image_ceil(desc.clip.y2())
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
                                           IMAGE_PUSH_BYTES, &raw mut target_push[0])
            }
            if(desc.inject_bad_draw) {
                out.draw_calls = 0u32
            } else {
                // One draw per contiguous run of quads using the same source,
                // preserving original quad order.
                var has_run = false
                var active_desc : i32 = -1i32
                var run_first_quad : u32 = 0u32
                var run_quads : u32 = 0u32
                var emitted_quad : u32 = 0u32
                var draws : u32 = 0u32
                var qi : u32 = 0u32
                while(qi < (quads.size() as u32)) {
                    var q = unsafe(quads.data()[qi as usize])
                    if(image_is_drawable(q)) {
                        var slot_i : i32 = -1i32
                        var sj2 : u32 = 0u32
                        while(sj2 < source_count) {
                            var s_ent2 = unsafe(sources[sj2 as usize])
                            if(s_ent2.source == q.source) { slot_i = sj2 as i32; break }
                            sj2 = sj2 + 1u32
                        }
                        var didx = -1i32
                        if(slot_i >= 0i32) { didx = desc_of_slot[slot_i as usize] }
                        if(didx >= 0i32) {
                            if(!has_run) {
                                has_run = true
                                active_desc = didx
                                run_first_quad = emitted_quad
                                run_quads = 0u32
                                var seth = ctx.descriptor_sets[didx as usize]
                                unsafe {
                                    ctx.fns.cmd_bind_descriptor_sets(ctx.cmd,
                                        VK_PIPELINE_BIND_POINT_GRAPHICS, ctx.pipeline_layout,
                                        0u32, 1u32, &raw mut seth, 0u32, null)
                                }
                            } else if(didx != active_desc) {
                                unsafe {
                                    ctx.fns.cmd_draw_indexed(ctx.cmd, run_quads * 6u32,
                                        1u32, run_first_quad * 6u32, 0i32, 0u32)
                                }
                                draws = draws + 1u32
                                active_desc = didx
                                run_first_quad = emitted_quad
                                run_quads = 0u32
                                var seth2 = ctx.descriptor_sets[didx as usize]
                                unsafe {
                                    ctx.fns.cmd_bind_descriptor_sets(ctx.cmd,
                                        VK_PIPELINE_BIND_POINT_GRAPHICS, ctx.pipeline_layout,
                                        0u32, 1u32, &raw mut seth2, 0u32, null)
                                }
                            }
                            run_quads = run_quads + 1u32
                            emitted_quad = emitted_quad + 1u32
                        }
                    }
                    qi = qi + 1u32
                }
                if(has_run && run_quads > 0u32) {
                    unsafe {
                        ctx.fns.cmd_draw_indexed(ctx.cmd, run_quads * 6u32, 1u32,
                                                 run_first_quad * 6u32, 0i32, 0u32)
                    }
                    draws = draws + 1u32
                }
                out.draw_calls = draws
            }
        }
    }
    unsafe { ctx.fns.cmd_end_render_pass(ctx.cmd) }

    if(desc.inject_bad_draw) {
        unsafe { var _end_cmd = ctx.fns.end_command_buffer(ctx.cmd) }
        image_fail(&mut out, GpuImageStatus.DrawFailed,
                   "injected draw did not record any vertices", &started)
        return out
    }

    image_barrier(&ctx, ctx.cmd, ctx.image,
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
        var msg = image_vk_message("vkEndCommandBuffer failed", result as i32)
        image_fail(&mut out, GpuImageStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    var fence_info = zeroed<VkFenceCreateInfo>()
    fence_info.s_type = VkStructureType.FenceCreateInfo
    result = unsafe(ctx.fns.create_fence(device, &raw mut fence_info, null,
                                        &raw mut ctx.fence))
    if(result != VkResult.Success || ctx.fence == null) {
        var msg = image_vk_message("vkCreateFence failed", result as i32)
        image_fail(&mut out, GpuImageStatus.FenceFailed, msg.to_view(), &started)
        return out
    }

    out.init_micros = image_elapsed_micros(&started)
    var draw_started = std::chrono::Instant.now()
    var submit = zeroed<VkSubmitInfo>()
    submit.s_type = VkStructureType.SubmitInfo
    submit.command_buffer_count = 1u32
    submit.p_command_buffers = &raw mut ctx.cmd
    result = unsafe(ctx.fns.queue_submit(ctx.queue, 1u32, &raw mut submit, ctx.fence))
    if(result != VkResult.Success) {
        var msg = image_vk_message("vkQueueSubmit failed", result as i32)
        if(vulkan_result_is_device_lost(result)) {
            image_fail(&mut out, GpuImageStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            image_fail(&mut out, GpuImageStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            image_fail(&mut out, GpuImageStatus.SubmitFailed, msg.to_view(), &started)
        }
        return out
    }
    result = unsafe(ctx.fns.wait_for_fences(device, 1u32, &raw mut ctx.fence, VK_TRUE,
                                            IMAGE_FENCE_TIMEOUT_NS))
    if(result != VkResult.Success) {
        unsafe { var _idle = ctx.fns.device_wait_idle(device) }
        var msg = image_vk_message("vkWaitForFences failed or timed out (5s)",
                                   result as i32)
        if(vulkan_result_is_device_lost(result)) {
            image_fail(&mut out, GpuImageStatus.DeviceLost, msg.to_view(), &started)
        } else if(vulkan_result_is_out_of_memory(result)) {
            image_fail(&mut out, GpuImageStatus.OutOfMemory, msg.to_view(), &started)
        } else {
            image_fail(&mut out, GpuImageStatus.FenceFailed, msg.to_view(), &started)
        }
        return out
    }
    out.draw_micros = image_elapsed_micros(&draw_started)

    var readback_started = std::chrono::Instant.now()
    if(desc.inject_bad_readback) {
        image_fail(&mut out, GpuImageStatus.ReadbackFailed,
                   "injected readback failure", &started)
        return out
    }
    var mapped_readback : *mut void = null
    result = unsafe(ctx.fns.map_memory(device, ctx.readback_memory, 0u64,
                                       VK_WHOLE_SIZE, 0u32, &raw mut mapped_readback))
    if(result != VkResult.Success || mapped_readback == null) {
        var msg = image_vk_message("vkMapMemory(readback) failed", result as i32)
        image_fail(&mut out, GpuImageStatus.ReadbackFailed, msg.to_view(), &started)
        return out
    }
    ctx.mapped = mapped_readback
    ctx.mapped_memory = ctx.readback_memory
    var range = zeroed<VkMappedMemoryRange>()
    range.s_type = VkStructureType.MappedMemoryRange
    range.memory = ctx.readback_memory
    range.offset = 0u64
    range.size = VK_WHOLE_SIZE
    result = unsafe(ctx.fns.invalidate_mapped_memory_ranges(device, 1u32,
                                                            &raw mut range))
    if(result != VkResult.Success) {
        var msg = image_vk_message("vkInvalidateMappedMemoryRanges failed",
                                   result as i32)
        image_fail(&mut out, GpuImageStatus.ReadbackFailed, msg.to_view(), &started)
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
        unsafe { var _readback_copy = memcpy(dst as *mut void, src as *void,
                                             required as usize) }
    }
    unsafe { ctx.fns.unmap_memory(device, ctx.readback_memory) }
    ctx.mapped = null
    ctx.mapped_memory = null
    out.readback_micros = image_elapsed_micros(&readback_started)

    out.status = GpuImageStatus.Ok
    out.width = desc.width
    out.height = desc.height
    out.format = image_format_enum(image_format)
    out.message = string()
    out.total_micros = image_elapsed_micros(&started)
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

// P3.11d real Vulkan graphics pipeline: embedded SPIR-V shader modules, a
// pipeline layout with a push-constant tint, a fullscreen-triangle graphics
// pipeline, a real draw, submit/fence and exact image->buffer readback.
//
// This is additive to the P3.11a offscreen clear primitive: it does not use a
// CLEAR as its output (the clear color is only the attachment loadOp). Every
// returned pixel comes from the GPU after vkCmdDraw(3). It is still not the UI
// renderer and never sets GpuProbe.renderer_implemented.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

// Mirrored by the UI_GPU_PIPE_* status codes in vulkan_pipeline.c.
public enum GpuPipelineStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument,
    ShaderModuleFailed, PipelineLayoutFailed, PipelineFailed, DrawFailed,
    ShaderInvalid
}

public enum GpuPipelineSelection { Auto, Hardware, Software, Index }

public enum GpuPipelineFormat { Auto, Rgba8Unorm, Bgra8Unorm }

// Keep this layout in lock-step with UiGpuVkPipelineDesc in vulkan_pipeline.c.
@repr("C")
struct VkPipelineDesc {
    var width : u32
    var height : u32
    var clear_r : float
    var clear_g : float
    var clear_b : float
    var clear_a : float
    var tint_r : float
    var tint_g : float
    var tint_b : float
    var tint_a : float
    var selection : i32
    var device_index : i32
    var allow_software : u32
    var format : i32
    var inject_bad_shader : u32
    var loader_path : [256]char
}

// Keep this layout in lock-step with UiGpuVkPipelineResult in vulkan_pipeline.c.
@repr("C")
struct VkPipelineResult {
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
    var draw_calls : u32
    var vertices_per_draw : u32
    var pipeline_layout_push_bytes : u32
    var init_micros : u64
    var draw_micros : u64
    var readback_micros : u64
    var total_micros : u64
    var device_name : [256]char
    var message : [256]char
}

@extern @no_mangle
func ui_gpu_vk_pipeline_draw(desc : *mut VkPipelineDesc, pixels : *mut u8,
                             capacity : u32, out : *mut VkPipelineResult) : i32

func c_pipeline_status(status : i32) : GpuPipelineStatus {
    if(status == 0) { return GpuPipelineStatus.Ok }
    if(status == 1) { return GpuPipelineStatus.LoaderUnavailable }
    if(status == 2) { return GpuPipelineStatus.InstanceFailed }
    if(status == 3) { return GpuPipelineStatus.EnumerateFailed }
    if(status == 4) { return GpuPipelineStatus.NoDevice }
    if(status == 5) { return GpuPipelineStatus.UnsupportedPlatform }
    if(status == 6) { return GpuPipelineStatus.InternalError }
    if(status == 7) { return GpuPipelineStatus.DeviceFailed }
    if(status == 8) { return GpuPipelineStatus.QueueFailed }
    if(status == 9) { return GpuPipelineStatus.MemoryFailed }
    if(status == 10) { return GpuPipelineStatus.ImageFailed }
    if(status == 11) { return GpuPipelineStatus.RenderPassFailed }
    if(status == 12) { return GpuPipelineStatus.FramebufferFailed }
    if(status == 13) { return GpuPipelineStatus.CommandFailed }
    if(status == 14) { return GpuPipelineStatus.SubmitFailed }
    if(status == 15) { return GpuPipelineStatus.FenceFailed }
    if(status == 16) { return GpuPipelineStatus.ReadbackFailed }
    if(status == 18) { return GpuPipelineStatus.ShaderModuleFailed }
    if(status == 19) { return GpuPipelineStatus.PipelineLayoutFailed }
    if(status == 20) { return GpuPipelineStatus.PipelineFailed }
    if(status == 21) { return GpuPipelineStatus.DrawFailed }
    if(status == 22) { return GpuPipelineStatus.ShaderInvalid }
    return GpuPipelineStatus.InvalidArgument
}

func c_pipeline_format(format : u32) : GpuPipelineFormat {
    if(format == 37u32) { return GpuPipelineFormat.Rgba8Unorm }
    if(format == 44u32) { return GpuPipelineFormat.Bgra8Unorm }
    return GpuPipelineFormat.Auto
}

func c_pipeline_select(selection : GpuPipelineSelection) : i32 {
    switch(selection) {
        GpuPipelineSelection.Auto => return 0i32
        GpuPipelineSelection.Hardware => return 1i32
        GpuPipelineSelection.Software => return 2i32
        GpuPipelineSelection.Index => return 3i32
        default => return 0i32
    }
}

func c_pipeline_request_format(format : GpuPipelineFormat) : i32 {
    switch(format) {
        GpuPipelineFormat.Auto => return 0i32
        GpuPipelineFormat.Rgba8Unorm => return 1i32
        GpuPipelineFormat.Bgra8Unorm => return 2i32
        default => return 0i32
    }
}

func copy_pipeline_loader_path(dst : *mut char, src : string_view) {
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

func build_pipeline_raw_desc(desc : &GpuPipelineDesc) : VkPipelineDesc {
    var raw = zeroed<VkPipelineDesc>()
    raw.width = desc.width
    raw.height = desc.height
    // Convert through u32: a direct u8 -> float cast sign-extends under the
    // LLVM backend (see vulkan_offscreen.ch).
    raw.clear_r = ((desc.clear.r as u32) as float) / 255.0f
    raw.clear_g = ((desc.clear.g as u32) as float) / 255.0f
    raw.clear_b = ((desc.clear.b as u32) as float) / 255.0f
    raw.clear_a = ((desc.clear.a as u32) as float) / 255.0f
    raw.tint_r = ((desc.tint.r as u32) as float) / 255.0f
    raw.tint_g = ((desc.tint.g as u32) as float) / 255.0f
    raw.tint_b = ((desc.tint.b as u32) as float) / 255.0f
    raw.tint_a = ((desc.tint.a as u32) as float) / 255.0f
    raw.selection = c_pipeline_select(desc.selection)
    raw.device_index = desc.device_index as i32
    raw.allow_software = 0u32
    if(desc.allow_software) { raw.allow_software = 1u32 } else { raw.allow_software = 0u32 }
    raw.format = c_pipeline_request_format(desc.format)
    raw.inject_bad_shader = 0u32
    if(desc.inject_bad_shader) { raw.inject_bad_shader = 1u32 } else { raw.inject_bad_shader = 0u32 }
    copy_pipeline_loader_path(&raw mut raw.loader_path[0], desc.loader_path.to_view())
    return raw
}

// Real graphics-pipeline draw + readback. The embedded fullscreen vertex and
// fragment SPIR-V modules are loaded through vkCreateShaderModule, a pipeline
// layout with a 16-byte fragment push constant is created, a graphics pipeline
// is built for a 1-sample RGBA8/BGRA8 color attachment, one fullscreen triangle
// is drawn with vkCmdDraw(3), and the image is copied to a host-visible buffer.
// On success `pixels` is tightly packed RGBA8 (BGRA8 is byte-swapped). The
// fragment shader emits exact top-left red / top-right green / bottom-left blue
// / bottom-right white quadrants multiplied by the tint push constant.
public func pipeline_draw(desc : &GpuPipelineDesc) : GpuPipelineImage {
    var required = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32 || required > 0xFFFFFFFFu64) {
        var bad = GpuPipelineImage.empty()
        bad.status = GpuPipelineStatus.InvalidArgument
        bad.message = string("width and height must be non-zero and fit a 32-bit byte count")
        return bad
    }
    // Resize the result's pixel vector in place: the C shim writes directly into
    // this storage (see the offscreen wrapper's ownership note).
    var out = GpuPipelineImage.empty()
    out.pixels.resize(required as usize)
    var raw = build_pipeline_raw_desc(desc)
    var result = zeroed<VkPipelineResult>()
    var status = unsafe(ui_gpu_vk_pipeline_draw(&raw mut raw,
                          out.pixels.data() as *mut u8, required as u32,
                          &raw mut result))
    out.status = c_pipeline_status(status)
    out.width = result.width
    out.height = result.height
    out.format = c_pipeline_format(result.image_format)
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
    out.draw_calls = result.draw_calls
    out.vertices_per_draw = result.vertices_per_draw
    out.pipeline_layout_push_bytes = result.pipeline_layout_push_bytes
    out.init_micros = result.init_micros
    out.draw_micros = result.draw_micros
    out.readback_micros = result.readback_micros
    out.total_micros = result.total_micros
    out.message = c_string(&raw mut result.message[0])
    if(!out.ok()) { out.pixels.clear() }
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

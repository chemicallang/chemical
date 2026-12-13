// P3.11e real Vulkan UI-frame texture upload + sample + readback/present.
//
// Additive to the P3.11a-d primitives. The caller hands in an exact CPU RGBA8
// frame; the shim uploads it into a device-local Vulkan texture through a
// staging buffer, samples it with a nearest/clamp combined-image-sampler and a
// fullscreen textured graphics pipeline, then reads the rendered pixels back
// from the GPU or presents the real swapchain image.
//
// The target may be offscreen (readback), a VK_EXT_headless_surface swapchain,
// or a live Wayland/X11 window surface. It never fabricates a Vulkan pixel or a
// CPU readback, and it never sets GpuProbe.renderer_implemented: this is a
// texture/sampling primitive, not the UI display-list renderer.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

// Mirrored by the UI_GPU_TEX_* status codes in vulkan_texture.c.
public enum GpuTextureStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, SamplerFailed, DescriptorFailed,
    PipelineLayoutFailed, PipelineFailed, ShaderModuleFailed,
    RenderPassFailed, FramebufferFailed, CommandFailed, SubmitFailed,
    FenceFailed, ReadbackFailed, InvalidArgument, UploadFailed, SurfaceFailed,
    SwapchainFailed, ExtensionUnavailable, PresentUnsupported, AcquireFailed,
    PresentFailed, DrawFailed, ShaderInvalid, BufferTooSmall
}

public enum GpuTextureFormat { Auto, Rgba8Unorm, Bgra8Unorm }

public enum GpuTextureTarget { Offscreen, Headless, Window }

// Keep this layout in lock-step with UiGpuVkTextureDesc in vulkan_texture.c.
@repr("C")
struct VkTextureDesc {
    var width : u32
    var height : u32
    var texture_format : i32
    var target_format : i32
    var target : i32
    var selection : i32
    var device_index : i32
    var allow_software : u32
    var present_mode : i32
    var frames : u32
    var readback : u32
    var backend : i32
    var skip_surface_ext : u32
    var skip_backend_ext : u32
    var skip_swapchain_ext : u32
    var inject_bad_shader : u32
    var inject_bad_sampler : u32
    var inject_bad_descriptor : u32
    var inject_bad_pipeline : u32
    var inject_bad_draw : u32
    var inject_no_present : u32
    var reserved0 : u32
    var wl_display : u64
    var wl_surface : u64
    var x11_display : u64
    var x11_window : u64
    var loader_path : [256]char
}

// Keep this layout in lock-step with UiGpuVkTextureResult in vulkan_texture.c.
@repr("C")
struct VkTextureResult {
    var status : i32
    var target : u32
    var width : u32
    var height : u32
    var texture_format : u32
    var target_format : u32
    var device_index : u32
    var is_software : u32
    var texture_bytes : u32
    var upload_bytes : u32
    var bytes_required : u32
    var vertex_shader_bytes : u32
    var fragment_shader_bytes : u32
    var vertex_shader_hash : u32
    var fragment_shader_hash : u32
    var draw_calls : u32
    var vertices_per_draw : u32
    var descriptor_bindings : u32
    var sampler_filter : u32
    var image_count : u32
    var acquired_index : u32
    var frames_requested : u32
    var frames_acquired : u32
    var frames_presented : u32
    var surface_created : u32
    var presented : u32
    var readback_available : u32
    var present_mode : u32
    var composite_alpha : u32
    var last_present_result : i32
    var upload_micros : u64
    var init_micros : u64
    var draw_micros : u64
    var readback_micros : u64
    var present_micros : u64
    var total_micros : u64
    var device_name : [256]char
    var message : [256]char
}

@extern @no_mangle
func ui_gpu_vk_texture_sample(desc : *mut VkTextureDesc, src : *u8,
                              src_len : u32, pixels : *mut u8, capacity : u32,
                              out : *mut VkTextureResult) : i32

func c_texture_status(status : i32) : GpuTextureStatus {
    if(status == 0i32) { return GpuTextureStatus.Ok }
    if(status == 1i32) { return GpuTextureStatus.LoaderUnavailable }
    if(status == 2i32) { return GpuTextureStatus.InstanceFailed }
    if(status == 3i32) { return GpuTextureStatus.EnumerateFailed }
    if(status == 4i32) { return GpuTextureStatus.NoDevice }
    if(status == 5i32) { return GpuTextureStatus.UnsupportedPlatform }
    if(status == 6i32) { return GpuTextureStatus.InternalError }
    if(status == 7i32) { return GpuTextureStatus.DeviceFailed }
    if(status == 8i32) { return GpuTextureStatus.QueueFailed }
    if(status == 9i32) { return GpuTextureStatus.MemoryFailed }
    if(status == 10i32) { return GpuTextureStatus.ImageFailed }
    if(status == 11i32) { return GpuTextureStatus.SamplerFailed }
    if(status == 12i32) { return GpuTextureStatus.DescriptorFailed }
    if(status == 13i32) { return GpuTextureStatus.PipelineLayoutFailed }
    if(status == 14i32) { return GpuTextureStatus.PipelineFailed }
    if(status == 15i32) { return GpuTextureStatus.ShaderModuleFailed }
    if(status == 16i32) { return GpuTextureStatus.RenderPassFailed }
    if(status == 17i32) { return GpuTextureStatus.FramebufferFailed }
    if(status == 18i32) { return GpuTextureStatus.CommandFailed }
    if(status == 19i32) { return GpuTextureStatus.SubmitFailed }
    if(status == 20i32) { return GpuTextureStatus.FenceFailed }
    if(status == 21i32) { return GpuTextureStatus.ReadbackFailed }
    if(status == 22i32) { return GpuTextureStatus.InvalidArgument }
    if(status == 23i32) { return GpuTextureStatus.UploadFailed }
    if(status == 24i32) { return GpuTextureStatus.SurfaceFailed }
    if(status == 25i32) { return GpuTextureStatus.SwapchainFailed }
    if(status == 26i32) { return GpuTextureStatus.ExtensionUnavailable }
    if(status == 27i32) { return GpuTextureStatus.PresentUnsupported }
    if(status == 28i32) { return GpuTextureStatus.AcquireFailed }
    if(status == 29i32) { return GpuTextureStatus.PresentFailed }
    if(status == 30i32) { return GpuTextureStatus.DrawFailed }
    if(status == 31i32) { return GpuTextureStatus.ShaderInvalid }
    if(status == 32i32) { return GpuTextureStatus.BufferTooSmall }
    return GpuTextureStatus.InternalError
}

func c_texture_format(format : u32) : GpuTextureFormat {
    if(format == 37u32) { return GpuTextureFormat.Rgba8Unorm }
    if(format == 44u32) { return GpuTextureFormat.Bgra8Unorm }
    return GpuTextureFormat.Auto
}

func c_texture_target(target : GpuTextureTarget) : i32 {
    switch(target) {
        GpuTextureTarget.Offscreen => return 0i32
        GpuTextureTarget.Headless => return 1i32
        GpuTextureTarget.Window => return 2i32
        default => return 0i32
    }
}

func c_texture_select(selection : GpuPipelineSelection) : i32 {
    switch(selection) {
        GpuPipelineSelection.Auto => return 0i32
        GpuPipelineSelection.Hardware => return 1i32
        GpuPipelineSelection.Software => return 2i32
        GpuPipelineSelection.Index => return 3i32
        default => return 0i32
    }
}

func c_texture_request_format(format : GpuTextureFormat) : i32 {
    switch(format) {
        GpuTextureFormat.Auto => return 0i32
        GpuTextureFormat.Rgba8Unorm => return 1i32
        GpuTextureFormat.Bgra8Unorm => return 2i32
        default => return 0i32
    }
}

@direct_init
public struct GpuTextureDesc {
    var width : u32
    var height : u32
    var texture_format : GpuTextureFormat
    var target_format : GpuTextureFormat
    var target : GpuTextureTarget
    var selection : GpuPipelineSelection
    var device_index : u32
    var allow_software : bool
    var present_mode : GpuSwapchainPresentMode
    var frames : u32
    var readback : bool
    var backend : GpuWindowSurfaceBackend
    var wl_display : u64
    var wl_surface : u64
    var x11_display : u64
    var x11_window : u64
    var skip_surface_ext : bool
    var skip_backend_ext : bool
    var skip_swapchain_ext : bool
    var inject_bad_shader : bool
    var inject_bad_sampler : bool
    var inject_bad_descriptor : bool
    var inject_bad_pipeline : bool
    var inject_bad_draw : bool
    var inject_no_present : bool
    var loader_path : string

    @make
    public func make(width_ : u32, height_ : u32) : GpuTextureDesc {
        return GpuTextureDesc {
            width : width_, height : height_,
            texture_format : GpuTextureFormat.Auto,
            target_format : GpuTextureFormat.Auto,
            target : GpuTextureTarget.Offscreen,
            selection : GpuPipelineSelection.Auto,
            device_index : 0xFFFFFFFFu32, allow_software : false,
            present_mode : GpuSwapchainPresentMode.Auto,
            frames : 1u32, readback : true,
            backend : GpuWindowSurfaceBackend.Auto,
            wl_display : 0u64, wl_surface : 0u64,
            x11_display : 0u64, x11_window : 0u64,
            skip_surface_ext : false, skip_backend_ext : false,
            skip_swapchain_ext : false,
            inject_bad_shader : false, inject_bad_sampler : false,
            inject_bad_descriptor : false, inject_bad_pipeline : false,
            inject_bad_draw : false, inject_no_present : false,
            loader_path : string()
        }
    }
}

@direct_init
public struct GpuTextureImage {
    var status : GpuTextureStatus
    var target : GpuTextureTarget
    var width : u32
    var height : u32
    var texture_format : GpuTextureFormat
    var target_format : GpuTextureFormat
    var device_index : u32
    var device_name : string
    var software : bool
    var texture_bytes : u32
    var upload_bytes : u32
    var bytes : u32
    var vertex_shader_bytes : u32
    var fragment_shader_bytes : u32
    var vertex_shader_hash : u32
    var fragment_shader_hash : u32
    var draw_calls : u32
    var vertices_per_draw : u32
    var descriptor_bindings : u32
    var sampler_nearest : bool
    var image_count : u32
    var acquired_index : u32
    var frames_requested : u32
    var frames_acquired : u32
    var frames_presented : u32
    var surface_created : bool
    var presented : bool
    var readback_available : bool
    var present_mode : GpuSwapchainPresentMode
    var composite_alpha : u32
    var last_present_result : i32
    var upload_micros : u64
    var init_micros : u64
    var draw_micros : u64
    var readback_micros : u64
    var present_micros : u64
    var total_micros : u64
    var pixels : vector<u8>
    var message : string

    @make
    public func empty() : GpuTextureImage {
        return GpuTextureImage {
            status : GpuTextureStatus.InternalError,
            target : GpuTextureTarget.Offscreen, width : 0u32, height : 0u32,
            texture_format : GpuTextureFormat.Auto,
            target_format : GpuTextureFormat.Auto,
            device_index : 0xFFFFFFFFu32, device_name : string(),
            software : false, texture_bytes : 0u32, upload_bytes : 0u32,
            bytes : 0u32, vertex_shader_bytes : 0u32,
            fragment_shader_bytes : 0u32, vertex_shader_hash : 0u32,
            fragment_shader_hash : 0u32, draw_calls : 0u32,
            vertices_per_draw : 0u32, descriptor_bindings : 0u32,
            sampler_nearest : false, image_count : 0u32,
            acquired_index : 0u32, frames_requested : 0u32,
            frames_acquired : 0u32, frames_presented : 0u32,
            surface_created : false, presented : false,
            readback_available : false,
            present_mode : GpuSwapchainPresentMode.Auto,
            composite_alpha : 0u32, last_present_result : 0i32,
            upload_micros : 0u64, init_micros : 0u64, draw_micros : 0u64,
            readback_micros : 0u64, present_micros : 0u64,
            total_micros : 0u64, pixels : vector<u8>(), message : string()
        }
    }

    public func ok(&self) : bool { return self.status == GpuTextureStatus.Ok }
    public func pixel_count(&self) : u32 { return self.width * self.height }
    public func bytes_expected(&self) : u32 { return (self.width * self.height) * 4u32 }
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
    // Number of bytes that differ from `expected` (0 == exact parity). Returns
    // 0xFFFFFFFF when the sizes differ so a mismatch is never mistaken for a
    // pass.
    public func differing_bytes(&self, expected : &[u8]) : u32 {
        if(!self.ok() || !self.readback_available) { return 0xFFFFFFFFu32 }
        if(self.pixels.size() != expected.size()) { return 0xFFFFFFFFu32 }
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
    public func all_pixels_equal(&self, expected : Color) : bool {
        if(!self.ok() || !self.readback_available ||
           self.pixels.size() != (self.bytes as usize)) { return false }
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
    public func distinct_color_count(&self) : u32 {
        if(!self.ok() || !self.readback_available) { return 0u32 }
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

func build_texture_raw_desc(desc : &GpuTextureDesc) : VkTextureDesc {
    var raw = zeroed<VkTextureDesc>()
    raw.width = desc.width
    raw.height = desc.height
    raw.texture_format = c_texture_request_format(desc.texture_format)
    raw.target_format = c_texture_request_format(desc.target_format)
    raw.target = c_texture_target(desc.target)
    raw.selection = c_texture_select(desc.selection)
    raw.device_index = desc.device_index as i32
    if(desc.allow_software) { raw.allow_software = 1u32 } else { raw.allow_software = 0u32 }
    raw.present_mode = c_swapchain_request_present_mode(desc.present_mode)
    raw.frames = desc.frames
    if(desc.readback) { raw.readback = 1u32 } else { raw.readback = 0u32 }
    raw.backend = c_window_backend(desc.backend)
    if(desc.skip_surface_ext) { raw.skip_surface_ext = 1u32 } else { raw.skip_surface_ext = 0u32 }
    if(desc.skip_backend_ext) { raw.skip_backend_ext = 1u32 } else { raw.skip_backend_ext = 0u32 }
    if(desc.skip_swapchain_ext) { raw.skip_swapchain_ext = 1u32 } else { raw.skip_swapchain_ext = 0u32 }
    if(desc.inject_bad_shader) { raw.inject_bad_shader = 1u32 } else { raw.inject_bad_shader = 0u32 }
    if(desc.inject_bad_sampler) { raw.inject_bad_sampler = 1u32 } else { raw.inject_bad_sampler = 0u32 }
    if(desc.inject_bad_descriptor) { raw.inject_bad_descriptor = 1u32 } else { raw.inject_bad_descriptor = 0u32 }
    if(desc.inject_bad_pipeline) { raw.inject_bad_pipeline = 1u32 } else { raw.inject_bad_pipeline = 0u32 }
    if(desc.inject_bad_draw) { raw.inject_bad_draw = 1u32 } else { raw.inject_bad_draw = 0u32 }
    if(desc.inject_no_present) { raw.inject_no_present = 1u32 } else { raw.inject_no_present = 0u32 }
    raw.wl_display = desc.wl_display
    raw.wl_surface = desc.wl_surface
    raw.x11_display = desc.x11_display
    raw.x11_window = desc.x11_window
    copy_loader_path(&raw mut raw.loader_path[0], desc.loader_path.to_view())
    return raw
}

func fill_texture_image(out : &mut GpuTextureImage, result : &mut VkTextureResult) {
    out.status = c_texture_status(result.status)
    switch(result.target) {
        1u32 => { out.target = GpuTextureTarget.Headless }
        2u32 => { out.target = GpuTextureTarget.Window }
        default => { out.target = GpuTextureTarget.Offscreen }
    }
    out.width = result.width
    out.height = result.height
    out.texture_format = c_texture_format(result.texture_format)
    out.target_format = c_texture_format(result.target_format)
    out.device_index = result.device_index
    out.device_name = c_string(&raw mut result.device_name[0])
    out.software = result.is_software != 0u32
    out.texture_bytes = result.texture_bytes
    out.upload_bytes = result.upload_bytes
    out.bytes = result.bytes_required
    out.vertex_shader_bytes = result.vertex_shader_bytes
    out.fragment_shader_bytes = result.fragment_shader_bytes
    out.vertex_shader_hash = result.vertex_shader_hash
    out.fragment_shader_hash = result.fragment_shader_hash
    out.draw_calls = result.draw_calls
    out.vertices_per_draw = result.vertices_per_draw
    out.descriptor_bindings = result.descriptor_bindings
    out.sampler_nearest = result.sampler_filter == 0u32
    out.image_count = result.image_count
    out.acquired_index = result.acquired_index
    out.frames_requested = result.frames_requested
    out.frames_acquired = result.frames_acquired
    out.frames_presented = result.frames_presented
    out.surface_created = result.surface_created != 0u32
    out.presented = result.presented != 0u32
    out.readback_available = result.readback_available != 0u32
    out.present_mode = c_swapchain_present_mode(result.present_mode)
    out.composite_alpha = result.composite_alpha
    out.last_present_result = result.last_present_result
    out.upload_micros = result.upload_micros
    out.init_micros = result.init_micros
    out.draw_micros = result.draw_micros
    out.readback_micros = result.readback_micros
    out.present_micros = result.present_micros
    out.total_micros = result.total_micros
    out.message = c_string(&raw mut result.message[0])
}

// Real texture upload + sample + GPU readback/present.
//
// `pixels` is the caller's tightly packed RGBA8 frame (`width*height*4`). The
// shim writes the exact upload bytes into a device-local texture, samples them
// with a nearest/clamp sampler and the committed textured SPIR-V pipeline, and
// returns the GPU-owned result. `pixels` is never used as the readback source.
//
// Offscreen targets require readback and return the target-extent RGBA8 bytes.
// Headless/window targets present the rendered swapchain image; when readback
// is requested they also return the pre-present pixels (BGRA8 is byte-swapped
// to RGBA8). A fixed-extent surface larger than the logical size returns
// BufferTooSmall with the actual extent, and this wrapper grows the buffer and
// retries once.
public func texture_sample(desc : &GpuTextureDesc, pixels : &[u8]) : GpuTextureImage {
    var required = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32 || required > 0xFFFFFFFFu64) {
        var bad = GpuTextureImage.empty()
        bad.status = GpuTextureStatus.InvalidArgument
        bad.message = string("width and height must be non-zero and fit a 32-bit byte count")
        return bad
    }
    if(desc.width > 16384u32 || desc.height > 16384u32) {
        var bad = GpuTextureImage.empty()
        bad.status = GpuTextureStatus.InvalidArgument
        bad.message = string("frame exceeds the supported 16384x16384 bound")
        return bad
    }
    if(pixels.size() < (required as usize)) {
        var bad = GpuTextureImage.empty()
        bad.status = GpuTextureStatus.UploadFailed
        bad.message = string("source buffer is smaller than width*height*4 bytes")
        return bad
    }
    var out = GpuTextureImage.empty()
    if(desc.readback) {
        // The C shim writes directly into this storage.
        out.pixels.resize(required as usize)
    }
    var raw = build_texture_raw_desc(desc)
    var result = zeroed<VkTextureResult>()
    var capacity = 0u32
    var dst : *mut u8 = null
    if(desc.readback) {
        capacity = required as u32
        dst = out.pixels.data() as *mut u8
    }
    var status = unsafe(ui_gpu_vk_texture_sample(&raw mut raw,
                        pixels.data() as *u8, pixels.size() as u32,
                        dst, capacity, &raw mut result))
    if(status == 32 && desc.readback && result.bytes_required > 0u32 &&
       result.bytes_required != capacity) {
        // Actual surface extent differs from the logical frame size.
        out.pixels.resize(result.bytes_required as usize)
        dst = out.pixels.data() as *mut u8
        status = unsafe(ui_gpu_vk_texture_sample(&raw mut raw,
                            pixels.data() as *u8, pixels.size() as u32,
                            dst, result.bytes_required, &raw mut result))
    }
    fill_texture_image(&mut out, &mut result)
    if(out.ok() && out.readback_available && out.bytes > 0u32) {
        out.pixels.resize(out.bytes as usize)
    } else {
        out.pixels.clear()
    }
    return out
}

// Runs the real texture path at 16x16 with a deterministic RGBA8 gradient and
// offscreen readback. This is availability of the sampling primitive, not the
// UI renderer.
public func texture_capabilities(selection : GpuPipelineSelection,
                                 allow_software : bool) : GpuTextureImage {
    var pattern = vector<u8>()
    pattern.resize(16u * 16u * 4u)
    var p = pattern.mutable_data()
    var y = 0u32
    while(y < 16u32) {
        var x = 0u32
        while(x < 16u32) {
            var i = (y * 16u32 + x) * 4u32
            unsafe {
                p[i] = (x * 16u32) as u8
                p[i + 1u32] = (y * 16u32) as u8
                p[i + 2u32] = ((x + y) * 8u32) as u8
                p[i + 3u32] = 255u8
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    var desc = GpuTextureDesc.make(16u32, 16u32)
    desc.selection = selection
    desc.allow_software = allow_software
    desc.target = GpuTextureTarget.Offscreen
    desc.readback = true
    return texture_sample(&desc, pattern.as_span())
}

public func texture_available(selection : GpuPipelineSelection,
                              allow_software : bool) : bool {
    return texture_capabilities(selection, allow_software).ok()
}

} // namespace ui_gpu

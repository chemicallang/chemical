// P3.11e/P9.5b real Vulkan UI-frame texture upload + sample + readback/present.
//
// The caller hands in an exact CPU RGBA8 frame; this path uploads it into a
// device-local Vulkan texture through a host-visible staging buffer, samples it
// with a nearest/clamp combined-image-sampler and a fullscreen textured graphics
// pipeline, then reads the rendered pixels back from the GPU or presents the
// real swapchain image.
//
// The target may be offscreen (readback), a VK_EXT_headless_surface swapchain,
// or a live Wayland/X11 window surface. It never fabricates a Vulkan pixel or a
// CPU readback, and it never sets GpuProbe.renderer_implemented: this is a
// texture/sampling primitive, not the UI display-list renderer.
//
// The implementation is Chemical-only. The shared dynamic loader, Vulkan ABI
// subset, instance/device creation, command/render-pass helpers and device
// entry-point table live in src/vulkan_dyn.ch; the committed textured shader
// words come from the generated src/spirv_embed.ch module. There is no C shim
// and no Vulkan development header dependency.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

public enum GpuTextureStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, SamplerFailed, DescriptorFailed,
    PipelineLayoutFailed, PipelineFailed, ShaderModuleFailed,
    RenderPassFailed, FramebufferFailed, CommandFailed, SubmitFailed,
    FenceFailed, ReadbackFailed, InvalidArgument, UploadFailed, SurfaceFailed,
    SwapchainFailed, ExtensionUnavailable, PresentUnsupported, AcquireFailed,
    PresentFailed, DrawFailed, ShaderInvalid, BufferTooSmall, DeviceLost, OutOfMemory
}

public enum GpuTextureFormat { Auto, Rgba8Unorm, Bgra8Unorm }

public enum GpuTextureTarget { Offscreen, Headless, Window }

const TEXTURE_MAX_DIMENSION : u32 = 16384u32
const TEXTURE_MAX_FRAMES : u32 = 64u32

// ── small helpers ───────────────────────────────────────────────────────────

func texture_elapsed_micros(started : &std::chrono::Instant) : u64 {
    return started.elapsed().as_micros() as u64
}

func texture_fail(out : &mut GpuTextureImage, status : GpuTextureStatus,
                  message : string_view, started : &std::chrono::Instant) {
    out.status = status
    out.message = string(message)
    out.total_micros = texture_elapsed_micros(started)
    out.pixels.clear()
}

func texture_vk_message(base : string_view, vk : i32) : string {
    var msg = string(base)
    msg.append_view(" (vk=")
    msg.append_integer(vk as bigint)
    msg.append(')')
    return msg
}

func texture_format_enum(format : u32) : GpuTextureFormat {
    if(format == VK_FORMAT_R8G8B8A8_UNORM) { return GpuTextureFormat.Rgba8Unorm }
    if(format == VK_FORMAT_B8G8R8A8_UNORM) { return GpuTextureFormat.Bgra8Unorm }
    return GpuTextureFormat.Auto
}

func texture_format_is_bgra(format : u32) : bool {
    return format == VK_FORMAT_B8G8R8A8_UNORM || format == VK_FORMAT_B8G8R8A8_SRGB
}

func texture_selection_code(selection : GpuPipelineSelection) : i32 {
    switch(selection) {
        GpuPipelineSelection.Auto => return VK_SELECT_AUTO
        GpuPipelineSelection.Hardware => return VK_SELECT_HARDWARE
        GpuPipelineSelection.Software => return VK_SELECT_SOFTWARE
        GpuPipelineSelection.Index => return VK_SELECT_INDEX
        default => return VK_SELECT_AUTO
    }
}

func texture_present_mode(desc : &GpuTextureDesc) : u32 {
    switch(desc.present_mode) {
        GpuSwapchainPresentMode.Fifo => return VK_PRESENT_MODE_FIFO
        GpuSwapchainPresentMode.Mailbox => return VK_PRESENT_MODE_MAILBOX
        GpuSwapchainPresentMode.Immediate => return VK_PRESENT_MODE_IMMEDIATE
        GpuSwapchainPresentMode.FifoRelaxed => return VK_PRESENT_MODE_FIFO_RELAXED
        default => return VK_PRESENT_MODE_FIFO
    }
}

func texture_present_mode_enum(mode : u32) : GpuSwapchainPresentMode {
    if(mode == VK_PRESENT_MODE_FIFO) { return GpuSwapchainPresentMode.Fifo }
    if(mode == VK_PRESENT_MODE_MAILBOX) { return GpuSwapchainPresentMode.Mailbox }
    if(mode == VK_PRESENT_MODE_IMMEDIATE) { return GpuSwapchainPresentMode.Immediate }
    if(mode == VK_PRESENT_MODE_FIFO_RELAXED) { return GpuSwapchainPresentMode.FifoRelaxed }
    return GpuSwapchainPresentMode.Auto
}

func texture_apply_load_error(out : &mut GpuTextureImage, err : &VkLoadError,
                              requested : bool, started : &std::chrono::Instant) {
    switch(err) {
        UnsupportedPlatform() => { texture_fail(out, GpuTextureStatus.UnsupportedPlatform,
            "dlopen is unavailable on this platform", started) }
        LoaderUnavailable(detail) => {
            if(requested) {
                texture_fail(out, GpuTextureStatus.LoaderUnavailable,
                    "requested Vulkan loader path could not be loaded", started)
            } else {
                texture_fail(out, GpuTextureStatus.LoaderUnavailable, detail.to_view(), started)
            }
        }
        MissingSymbol(_) => { texture_fail(out, GpuTextureStatus.LoaderUnavailable,
            "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", started) }
    }
}

func texture_sample_format_supported(props : &VkFormatProperties) : bool {
    var required = VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT | VK_FORMAT_FEATURE_TRANSFER_DST_BIT
    return (props.optimal_tiling_features & required) == required
}

func texture_target_format_supported(props : &VkFormatProperties) : bool {
    var required = VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT | VK_FORMAT_FEATURE_TRANSFER_SRC_BIT
    return (props.optimal_tiling_features & required) == required
}

// ── public descriptors (unchanged P3.11e API) ───────────────────────────────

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
    var win32_hinstance : u64
    var win32_hwnd : u64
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
    // Test/diagnostic hooks: injected driver result codes, never hardware loss.
    var inject_out_of_date_count : u8
    var inject_device_lost : bool
    var inject_device_lost_acquire_count : u8
    var inject_device_lost_present_count : u8
    var inject_out_of_memory_acquire_count : u8
    var inject_out_of_memory_present_count : u8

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
            win32_hinstance : 0u64, win32_hwnd : 0u64,
            skip_surface_ext : false, skip_backend_ext : false,
            skip_swapchain_ext : false,
            inject_bad_shader : false, inject_bad_sampler : false,
            inject_bad_descriptor : false, inject_bad_pipeline : false,
            inject_bad_draw : false, inject_no_present : false,
            loader_path : string(), inject_out_of_date_count : 0u8,
            inject_device_lost : false,
            inject_device_lost_acquire_count : 0u8,
            inject_device_lost_present_count : 0u8,
            inject_out_of_memory_acquire_count : 0u8,
            inject_out_of_memory_present_count : 0u8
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
    var out_of_date_count : u32
    var recreated_count : u32
    var upload_micros : u64
    var init_micros : u64
    var draw_micros : u64
    var readback_micros : u64
    var present_micros : u64
    var total_micros : u64
    var pixels : vector<u8>
    var message : string
    var cpu_fallback : bool
    var gpu_attempts : u32
    var gpu_last_status : GpuTextureStatus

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
            out_of_date_count : 0u32, recreated_count : 0u32,
            upload_micros : 0u64, init_micros : 0u64, draw_micros : 0u64,
            readback_micros : 0u64, present_micros : 0u64,
            total_micros : 0u64, pixels : vector<u8>(), message : string(),
            cpu_fallback : false, gpu_attempts : 0u32,
            gpu_last_status : GpuTextureStatus.Ok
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

// ── resource guard + exact ABI layout guard ─────────────────────────────────

struct VkTextureContext {
    var instance : *mut void
    var device : *mut void
    var surface : VkSurfaceKHR
    var swapchain : VkSwapchainKHR
    var swapchain_images : [16]*mut void
    var swapchain_layouts : [16]u32
    var swapchain_views : [16]*mut void
    var swapchain_framebuffers : [16]*mut void
    var image_count : u32

    var texture_image : *mut void
    var texture_memory : *mut void
    var texture_view : *mut void
    var sampler : *mut void
    var descriptor_layout : *mut void
    var descriptor_pool : *mut void
    var descriptor_set : *mut void
    var vert_module : *mut void
    var frag_module : *mut void
    var pipeline_layout : *mut void
    var pipeline : *mut void
    var render_pass : *mut void

    var target_image : *mut void
    var target_memory : *mut void
    var target_view : *mut void
    var target_framebuffer : *mut void

    var staging_buffer : *mut void
    var staging_memory : *mut void
    var readback_buffer : *mut void
    var readback_memory : *mut void

    var command_pool : *mut void
    var cmd : *mut void
    var fence : *mut void
    var image_available : VkSemaphore
    var render_finished : VkSemaphore
    var mapped : *mut void
    var mapped_memory : *mut void
    var win32_window : *mut void

    // Surface/swapchain supervision state (stored for resize/OOD recreation).
    var physical : *mut void
    var get_surface_caps : PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
    var memory_properties : VkPhysicalDeviceMemoryProperties
    var image_format : u32
    var color_space : u32
    var present_mode : u32
    var composite_alpha : u32
    var current_transform : u32
    var graphics_family : u32
    var present_family : u32
    var extent_width : u32
    var extent_height : u32
    var swapchain_usage : VkFlags
    var readback_available : bool
    var readback_bytes : u32

    var destroy_surface : PFN_vkDestroySurfaceKHR
    var fns : VkDeviceFunctions

    @delete
    func delete(&mut self) {
        if(self.mapped != null && self.mapped_memory != null &&
           self.fns.unmap_memory != null) {
            unsafe { self.fns.unmap_memory(self.device, self.mapped_memory) }
            self.mapped = null
            self.mapped_memory = null
        }
        if(self.device == null) {
            if(self.surface != 0u64 && self.instance != null && self.destroy_surface != null) {
                unsafe { self.destroy_surface(self.instance, self.surface, null) }
                self.surface = 0u64
            }
            comptime if(def.windows) {
                if(self.win32_window != null) {
                    unsafe(win32_headless_destroy(self.win32_window))
                    self.win32_window = null
                }
            }
            return
        }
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
            if(self.descriptor_pool != null && self.fns.destroy_descriptor_pool != null) {
                self.fns.destroy_descriptor_pool(self.device, self.descriptor_pool, null)
            }
            if(self.descriptor_layout != null && self.fns.destroy_descriptor_set_layout != null) {
                self.fns.destroy_descriptor_set_layout(self.device, self.descriptor_layout, null)
            }
            if(self.sampler != null && self.fns.destroy_sampler != null) {
                self.fns.destroy_sampler(self.device, self.sampler, null)
            }
            if(self.texture_view != null && self.fns.destroy_image_view != null) {
                self.fns.destroy_image_view(self.device, self.texture_view, null)
            }
            if(self.texture_image != null && self.fns.destroy_image != null) {
                self.fns.destroy_image(self.device, self.texture_image, null)
            }
            if(self.texture_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.texture_memory, null)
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
            if(self.target_framebuffer != null && self.fns.destroy_framebuffer != null) {
                self.fns.destroy_framebuffer(self.device, self.target_framebuffer, null)
            }
            if(self.target_view != null && self.fns.destroy_image_view != null) {
                self.fns.destroy_image_view(self.device, self.target_view, null)
            }
            if(self.target_image != null && self.fns.destroy_image != null) {
                self.fns.destroy_image(self.device, self.target_image, null)
            }
            if(self.target_memory != null && self.fns.free_memory != null) {
                self.fns.free_memory(self.device, self.target_memory, null)
            }
            var k : u32 = 0u32
            while(k < self.image_count) {
                if(self.swapchain_framebuffers[k as usize] != null &&
                   self.fns.destroy_framebuffer != null) {
                    self.fns.destroy_framebuffer(self.device,
                        self.swapchain_framebuffers[k as usize], null)
                }
                if(self.swapchain_views[k as usize] != null &&
                   self.fns.destroy_image_view != null) {
                    self.fns.destroy_image_view(self.device,
                        self.swapchain_views[k as usize], null)
                }
                k = k + 1u32
            }
            if(self.render_pass != null && self.fns.destroy_render_pass != null) {
                self.fns.destroy_render_pass(self.device, self.render_pass, null)
            }
            if(self.render_finished != 0u64 && self.fns.destroy_semaphore != null) {
                self.fns.destroy_semaphore(self.device, self.render_finished, null)
            }
            if(self.image_available != 0u64 && self.fns.destroy_semaphore != null) {
                self.fns.destroy_semaphore(self.device, self.image_available, null)
            }
            if(self.fence != null && self.fns.destroy_fence != null) {
                self.fns.destroy_fence(self.device, self.fence, null)
            }
            if(self.command_pool != null && self.fns.destroy_command_pool != null) {
                self.fns.destroy_command_pool(self.device, self.command_pool, null)
            }
            if(self.swapchain != 0u64 && self.fns.destroy_swapchain != null) {
                self.fns.destroy_swapchain(self.device, self.swapchain, null)
            }
            if(self.fns.destroy_device != null) {
                self.fns.destroy_device(self.device, null)
            }
        }
        self.device = null
        if(self.surface != 0u64 && self.instance != null && self.destroy_surface != null) {
            unsafe { self.destroy_surface(self.instance, self.surface, null) }
            self.surface = 0u64
        }
        comptime if(def.windows) {
            if(self.win32_window != null) {
                unsafe(win32_headless_destroy(self.win32_window))
                self.win32_window = null
            }
        }
    }
}

// Layout guard for the P9.5b sampler/descriptor records. Every record is laid
// out for 64-bit System V / LP64 (Linux/BSD); a mismatch fails closed rather
// than handing a guessed record to the loader.
public func vulkan_texture_layout_ok() : bool {
    if(sizeof(*void) != 8) { return false }
    if(sizeof(VkSamplerCreateInfo) != 80) { return false }
    if(sizeof(VkDescriptorSetLayoutBinding) != 24) { return false }
    if(sizeof(VkDescriptorSetLayoutCreateInfo) != 32) { return false }
    if(sizeof(VkDescriptorPoolSize) != 8) { return false }
    if(sizeof(VkDescriptorPoolCreateInfo) != 40) { return false }
    if(sizeof(VkDescriptorSetAllocateInfo) != 40) { return false }
    if(sizeof(VkDescriptorImageInfo) != 24) { return false }
    if(sizeof(VkWriteDescriptorSet) != 64) { return false }

    if(offsetof(VkSamplerCreateInfo, p_next) != 8) { return false }
    if(offsetof(VkSamplerCreateInfo, mag_filter) != 20) { return false }
    if(offsetof(VkSamplerCreateInfo, address_mode_w) != 40) { return false }
    if(offsetof(VkSamplerCreateInfo, max_lod) != 68) { return false }
    if(offsetof(VkSamplerCreateInfo, border_color) != 72) { return false }
    if(offsetof(VkSamplerCreateInfo, unnormalized_coordinates) != 76) { return false }
    if(offsetof(VkDescriptorSetLayoutBinding, descriptor_type) != 4) { return false }
    if(offsetof(VkDescriptorSetLayoutBinding, descriptor_count) != 8) { return false }
    if(offsetof(VkDescriptorSetLayoutBinding, stage_flags) != 12) { return false }
    if(offsetof(VkDescriptorSetLayoutBinding, p_immutable_samplers) != 16) { return false }
    if(offsetof(VkDescriptorSetLayoutCreateInfo, binding_count) != 20) { return false }
    if(offsetof(VkDescriptorSetLayoutCreateInfo, p_bindings) != 24) { return false }
    if(offsetof(VkDescriptorPoolCreateInfo, max_sets) != 20) { return false }
    if(offsetof(VkDescriptorPoolCreateInfo, pool_size_count) != 24) { return false }
    if(offsetof(VkDescriptorPoolCreateInfo, p_pool_sizes) != 32) { return false }
    if(offsetof(VkDescriptorSetAllocateInfo, descriptor_pool) != 16) { return false }
    if(offsetof(VkDescriptorSetAllocateInfo, descriptor_set_count) != 24) { return false }
    if(offsetof(VkDescriptorSetAllocateInfo, p_set_layouts) != 32) { return false }
    if(offsetof(VkDescriptorImageInfo, image_view) != 8) { return false }
    if(offsetof(VkDescriptorImageInfo, image_layout) != 16) { return false }
    if(offsetof(VkWriteDescriptorSet, dst_set) != 16) { return false }
    if(offsetof(VkWriteDescriptorSet, dst_binding) != 24) { return false }
    if(offsetof(VkWriteDescriptorSet, dst_array_element) != 28) { return false }
    if(offsetof(VkWriteDescriptorSet, descriptor_count) != 32) { return false }
    if(offsetof(VkWriteDescriptorSet, descriptor_type) != 36) { return false }
    if(offsetof(VkWriteDescriptorSet, p_image_info) != 40) { return false }
    if(offsetof(VkWriteDescriptorSet, p_buffer_info) != 48) { return false }
    if(offsetof(VkWriteDescriptorSet, p_texel_buffer_view) != 56) { return false }
    return true
}

func texture_image_barrier(ctx : &VkTextureContext, cmd : *mut void, image : *mut void,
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

func texture_set_msg(msg : &mut string, value : string) {
    msg.clear()
    msg.append_string(&value)
}

func texture_destroy_swapchain_frames(ctx : &mut VkTextureContext) {
    var k : u32 = 0u32
    while(k < ctx.image_count) {
        if(ctx.swapchain_framebuffers[k as usize] != null &&
           ctx.fns.destroy_framebuffer != null) {
            unsafe {
                ctx.fns.destroy_framebuffer(ctx.device,
                    ctx.swapchain_framebuffers[k as usize], null)
            }
        }
        ctx.swapchain_framebuffers[k as usize] = null
        if(ctx.swapchain_views[k as usize] != null &&
           ctx.fns.destroy_image_view != null) {
            unsafe {
                ctx.fns.destroy_image_view(ctx.device,
                    ctx.swapchain_views[k as usize], null)
            }
        }
        ctx.swapchain_views[k as usize] = null
        k = k + 1u32
    }
    ctx.image_count = 0u32
}

func texture_destroy_readback_buffer(ctx : &mut VkTextureContext) {
    if(ctx.readback_buffer != null && ctx.fns.destroy_buffer != null) {
        unsafe { ctx.fns.destroy_buffer(ctx.device, ctx.readback_buffer, null) }
    }
    ctx.readback_buffer = null
    if(ctx.readback_memory != null && ctx.fns.free_memory != null) {
        unsafe { ctx.fns.free_memory(ctx.device, ctx.readback_memory, null) }
    }
    ctx.readback_memory = null
}

// Recreate the swapchain, image views/framebuffers and readback buffer after
// OUT_OF_DATE or a window resize. Queries fresh surface capabilities so the new
// extent tracks the actual window size. Caller must have idled the device.
func texture_recreate_swapchain(ctx : &mut VkTextureContext,
                                msg : &mut string) : GpuTextureStatus {
    if(ctx.get_surface_caps == null || ctx.physical == null || ctx.surface == 0u64) {
        texture_set_msg(msg, string("texture swapchain recreation needs a live surface"))
        return GpuTextureStatus.SurfaceFailed
    }
    var caps = zeroed<VkSurfaceCapabilitiesKHR>()
    var result = unsafe(ctx.get_surface_caps(ctx.physical, ctx.surface, &raw mut caps))
    if(result != VkResult.Success) {
        texture_set_msg(msg, texture_vk_message("vkGetPhysicalDeviceSurfaceCapabilitiesKHR failed during recreation", result as i32))
        return GpuTextureStatus.SurfaceFailed
    }
    var nw = ctx.extent_width
    var nh = ctx.extent_height
    if(caps.current_extent.width != 0xFFFFFFFFu32 && caps.current_extent.width != 0u32) {
        nw = caps.current_extent.width
        nh = caps.current_extent.height
    }
    if(nw < caps.min_image_extent.width) { nw = caps.min_image_extent.width }
    if(nw > caps.max_image_extent.width) { nw = caps.max_image_extent.width }
    if(nh < caps.min_image_extent.height) { nh = caps.min_image_extent.height }
    if(nh > caps.max_image_extent.height) { nh = caps.max_image_extent.height }
    if(nw == 0u32 || nh == 0u32) {
        texture_set_msg(msg, string("target surface produced a zero swapchain extent during recreation"))
        return GpuTextureStatus.SurfaceFailed
    }
    ctx.extent_width = nw
    ctx.extent_height = nh

    texture_destroy_swapchain_frames(ctx)
    if(ctx.swapchain != 0u64 && ctx.fns.destroy_swapchain != null) {
        unsafe { ctx.fns.destroy_swapchain(ctx.device, ctx.swapchain, null) }
    }
    ctx.swapchain = 0u64
    // The caller idled the device before recreation. Recreate the binary
    // semaphores too: an OUT_OF_DATE acquire/present wait may leave them in
    // an indeterminate signaled state (same reason as window_recreate_swapchain).
    if(ctx.image_available != 0u64 && ctx.fns.destroy_semaphore != null) {
        unsafe { ctx.fns.destroy_semaphore(ctx.device, ctx.image_available, null) }
    }
    ctx.image_available = 0u64
    if(ctx.render_finished != 0u64 && ctx.fns.destroy_semaphore != null) {
        unsafe { ctx.fns.destroy_semaphore(ctx.device, ctx.render_finished, null) }
    }
    ctx.render_finished = 0u64

    var image_count = caps.min_image_count + 1u32
    if(caps.max_image_count != 0u32 && image_count > caps.max_image_count) {
        image_count = caps.max_image_count
    }
    if(image_count < 1u32) { image_count = 1u32 }
    var family_indices = zeroed<[2]u32>()
    var swapchain_info = zeroed<VkSwapchainCreateInfoKHR>()
    swapchain_info.s_type = VkStructureType.SwapchainCreateInfoKhr
    swapchain_info.surface = ctx.surface
    swapchain_info.min_image_count = image_count
    swapchain_info.image_format = ctx.image_format
    swapchain_info.image_color_space = ctx.color_space
    swapchain_info.image_extent.width = nw
    swapchain_info.image_extent.height = nh
    swapchain_info.image_array_layers = 1u32
    swapchain_info.image_usage = ctx.swapchain_usage
    if(ctx.present_family == ctx.graphics_family) {
        swapchain_info.image_sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        swapchain_info.queue_family_index_count = 0u32
        swapchain_info.p_queue_family_indices = null
    } else {
        family_indices[0] = ctx.graphics_family
        family_indices[1] = ctx.present_family
        swapchain_info.image_sharing_mode = VK_SHARING_MODE_CONCURRENT
        swapchain_info.queue_family_index_count = 2u32
        swapchain_info.p_queue_family_indices = &raw mut family_indices[0]
    }
    swapchain_info.pre_transform = ctx.current_transform
    swapchain_info.composite_alpha = ctx.composite_alpha
    swapchain_info.present_mode = ctx.present_mode
    swapchain_info.clipped = VK_TRUE
    swapchain_info.old_swapchain = 0u64
    result = unsafe(ctx.fns.create_swapchain(ctx.device, &raw mut swapchain_info, null,
                                             &raw mut ctx.swapchain))
    if(result != VkResult.Success || ctx.swapchain == 0u64) {
        ctx.swapchain = 0u64
        texture_set_msg(msg, texture_vk_message("vkCreateSwapchainKHR failed during recreation", result as i32))
        return GpuTextureStatus.SwapchainFailed
    }
    var image_total : u32 = 0u32
    result = unsafe(ctx.fns.get_swapchain_images(ctx.device, ctx.swapchain,
                                                 &raw mut image_total, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        texture_set_msg(msg, texture_vk_message("vkGetSwapchainImagesKHR(count) failed during recreation", result as i32))
        return GpuTextureStatus.SwapchainFailed
    }
    if(image_total == 0u32) {
        texture_set_msg(msg, string("swapchain exposed zero images during recreation"))
        return GpuTextureStatus.SwapchainFailed
    }
    if(image_total > VK_SC_MAX_SWAPCHAIN_IMAGES) { image_total = VK_SC_MAX_SWAPCHAIN_IMAGES }
    result = unsafe(ctx.fns.get_swapchain_images(ctx.device, ctx.swapchain,
                                                 &raw mut image_total,
                                                 &raw mut ctx.swapchain_images[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        texture_set_msg(msg, texture_vk_message("vkGetSwapchainImagesKHR(list) failed during recreation", result as i32))
        return GpuTextureStatus.SwapchainFailed
    }
    ctx.image_count = image_total
    var k : u32 = 0u32
    while(k < image_total) {
        ctx.swapchain_layouts[k as usize] = VK_IMAGE_LAYOUT_UNDEFINED
        var view_info = zeroed<VkImageViewCreateInfo>()
        view_info.s_type = VkStructureType.ImageViewCreateInfo
        view_info.image = ctx.swapchain_images[k as usize]
        view_info.view_type = VK_IMAGE_VIEW_TYPE_2D
        view_info.format = ctx.image_format
        view_info.components.r = VK_COMPONENT_SWIZZLE_IDENTITY
        view_info.components.g = VK_COMPONENT_SWIZZLE_IDENTITY
        view_info.components.b = VK_COMPONENT_SWIZZLE_IDENTITY
        view_info.components.a = VK_COMPONENT_SWIZZLE_IDENTITY
        view_info.subresource_range.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
        view_info.subresource_range.level_count = 1u32
        view_info.subresource_range.layer_count = 1u32
        result = unsafe(ctx.fns.create_image_view(ctx.device, &raw mut view_info, null,
                                                  &raw mut ctx.swapchain_views[k as usize]))
        if(result != VkResult.Success || ctx.swapchain_views[k as usize] == null) {
            texture_set_msg(msg, texture_vk_message("vkCreateImageView(swapchain) failed during recreation", result as i32))
            return GpuTextureStatus.ImageFailed
        }
        var fb_info = zeroed<VkFramebufferCreateInfo>()
        fb_info.s_type = VkStructureType.FramebufferCreateInfo
        fb_info.render_pass = ctx.render_pass
        fb_info.attachment_count = 1u32
        fb_info.p_attachments = &raw mut ctx.swapchain_views[k as usize]
        fb_info.width = nw
        fb_info.height = nh
        fb_info.layers = 1u32
        result = unsafe(ctx.fns.create_framebuffer(ctx.device, &raw mut fb_info, null,
                                                   &raw mut ctx.swapchain_framebuffers[k as usize]))
        if(result != VkResult.Success || ctx.swapchain_framebuffers[k as usize] == null) {
            texture_set_msg(msg, texture_vk_message("vkCreateFramebuffer(swapchain) failed during recreation", result as i32))
            return GpuTextureStatus.FramebufferFailed
        }
        k = k + 1u32
    }

    if(ctx.readback_available) {
        texture_destroy_readback_buffer(ctx)
        var rb_bytes64 = (nw as u64) * (nh as u64) * 4u64
        if(rb_bytes64 > 0xFFFFFFFFu64) {
            texture_set_msg(msg, string("resized swapchain byte count exceeds the 32-bit bound"))
            return GpuTextureStatus.InvalidArgument
        }
        var rb_info = zeroed<VkBufferCreateInfo>()
        rb_info.s_type = VkStructureType.BufferCreateInfo
        rb_info.size = rb_bytes64
        rb_info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT
        rb_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        result = unsafe(ctx.fns.create_buffer(ctx.device, &raw mut rb_info, null,
                                              &raw mut ctx.readback_buffer))
        if(result != VkResult.Success || ctx.readback_buffer == null) {
            texture_set_msg(msg, texture_vk_message("vkCreateBuffer(readback) failed during recreation", result as i32))
            return GpuTextureStatus.MemoryFailed
        }
        var rb_req = zeroed<VkMemoryRequirements>()
        unsafe { ctx.fns.get_buffer_memory_requirements(ctx.device, ctx.readback_buffer,
                                                        &raw mut rb_req) }
        var rb_type = vulkan_memory_type(&ctx.memory_properties, rb_req.memory_type_bits,
                                         VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                         VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
        if(rb_type < 0i32) {
            rb_type = vulkan_memory_type(&ctx.memory_properties, rb_req.memory_type_bits,
                                         VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
        }
        if(rb_type < 0i32) {
            texture_set_msg(msg, string("no HOST_VISIBLE memory type satisfies the resized readback buffer"))
            return GpuTextureStatus.MemoryFailed
        }
        var rb_alloc = zeroed<VkMemoryAllocateInfo>()
        rb_alloc.s_type = VkStructureType.MemoryAllocateInfo
        rb_alloc.allocation_size = rb_req.size
        rb_alloc.memory_type_index = rb_type as u32
        result = unsafe(ctx.fns.allocate_memory(ctx.device, &raw mut rb_alloc, null,
                                                &raw mut ctx.readback_memory))
        if(result != VkResult.Success || ctx.readback_memory == null) {
            texture_set_msg(msg, texture_vk_message("vkAllocateMemory(readback) failed during recreation", result as i32))
            return GpuTextureStatus.MemoryFailed
        }
        result = unsafe(ctx.fns.bind_buffer_memory(ctx.device, ctx.readback_buffer,
                                                   ctx.readback_memory, 0u64))
        if(result != VkResult.Success) {
            texture_set_msg(msg, texture_vk_message("vkBindBufferMemory(readback) failed during recreation", result as i32))
            return GpuTextureStatus.MemoryFailed
        }
        ctx.readback_bytes = rb_bytes64 as u32
    }
    var semaphore_info = zeroed<VkSemaphoreCreateInfo>()
    semaphore_info.s_type = VkStructureType.SemaphoreCreateInfo
    result = unsafe(ctx.fns.create_semaphore(ctx.device, &raw mut semaphore_info, null,
                                              &raw mut ctx.image_available))
    if(result != VkResult.Success || ctx.image_available == 0u64) {
        texture_set_msg(msg, texture_vk_message("vkCreateSemaphore(image available) failed during recreation", result as i32))
        return GpuTextureStatus.SwapchainFailed
    }
    result = unsafe(ctx.fns.create_semaphore(ctx.device, &raw mut semaphore_info, null,
                                              &raw mut ctx.render_finished))
    if(result != VkResult.Success || ctx.render_finished == 0u64) {
        texture_set_msg(msg, texture_vk_message("vkCreateSemaphore(render finished) failed during recreation", result as i32))
        return GpuTextureStatus.SwapchainFailed
    }
    return GpuTextureStatus.Ok
}

func texture_device_functions_ok(fns : &VkDeviceFunctions) : bool {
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
           fns.unmap_memory != null && fns.invalidate_mapped_memory_ranges != null &&
           fns.create_shader_module != null && fns.destroy_shader_module != null &&
           fns.create_sampler != null && fns.destroy_sampler != null &&
           fns.create_descriptor_set_layout != null &&
           fns.destroy_descriptor_set_layout != null &&
           fns.create_descriptor_pool != null && fns.destroy_descriptor_pool != null &&
           fns.allocate_descriptor_sets != null && fns.update_descriptor_sets != null &&
           fns.create_pipeline_layout != null && fns.destroy_pipeline_layout != null &&
           fns.create_graphics_pipelines != null && fns.destroy_pipeline != null &&
           fns.cmd_bind_pipeline != null && fns.cmd_bind_descriptor_sets != null &&
           fns.cmd_draw != null && fns.cmd_set_viewport != null &&
           fns.cmd_set_scissor != null
}

// ── real texture upload + sample + writeback/present ────────────────────────

// Real texture upload + sample + GPU readback/present.
//
// `source` is the caller's tightly packed RGBA8 frame (`width*height*4`). The
// shader writes the exact upload bytes into a device-local texture, samples them
// with a nearest/clamp sampler and the committed textured SPIR-V pipeline, and
// returns the GPU-owned result. `source` is never used as the readback source.
//
// Offscreen targets require readback and return the target-extent RGBA8 bytes.
// Headless/window targets present the rendered swapchain image; when readback
// is requested they also return the pre-present pixels (BGRA8 is byte-swapped
// to RGBA8). A fixed-extent surface larger than the logical size allocates the
// exact actual extent before mapping (no BufferTooSmall retry).
struct TextureInjectState {
    var acquire_lost : bool
    var acquire_oom : bool
    var present_lost : bool
    var present_oom : bool
}

func texture_sample_impl(desc : &GpuTextureDesc, source : &[u8],
                         inject : TextureInjectState) : GpuTextureImage {
    var started = std::chrono::Instant.now()
    var out = GpuTextureImage.empty()

    var required64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32 || required64 > 0xFFFFFFFFu64) {
        texture_fail(&mut out, GpuTextureStatus.InvalidArgument,
                     "width and height must be non-zero and fit a 32-bit byte count", &started)
        return out
    }
    if(desc.width > TEXTURE_MAX_DIMENSION || desc.height > TEXTURE_MAX_DIMENSION) {
        texture_fail(&mut out, GpuTextureStatus.InvalidArgument,
                     "frame exceeds the supported 16384x16384 bound", &started)
        return out
    }
    if(desc.frames == 0u32 || desc.frames > TEXTURE_MAX_FRAMES) {
        texture_fail(&mut out, GpuTextureStatus.InvalidArgument,
                     "frames must be between 1 and 64", &started)
        return out
    }
    var logical_bytes = required64 as u32
    out.texture_bytes = logical_bytes
    out.upload_bytes = logical_bytes
    out.bytes = logical_bytes
    out.frames_requested = desc.frames
    out.target = desc.target
    out.vertex_shader_bytes = SPIRV_TEXTURED_VERT_BYTES
    out.fragment_shader_bytes = SPIRV_TEXTURED_FRAG_BYTES
    out.vertex_shader_hash = SPIRV_TEXTURED_VERT_FNV1A
    out.fragment_shader_hash = SPIRV_TEXTURED_FRAG_FNV1A
    out.descriptor_bindings = 1u32
    out.sampler_nearest = true

    if(source.size() < (required64 as usize)) {
        texture_fail(&mut out, GpuTextureStatus.UploadFailed,
                     "source buffer is smaller than width*height*4 bytes", &started)
        return out
    }

    var wants_surface = desc.target != GpuTextureTarget.Offscreen
    var wants_headless = desc.target == GpuTextureTarget.Headless
    var wants_window = desc.target == GpuTextureTarget.Window
    if(desc.target != GpuTextureTarget.Offscreen && !wants_headless && !wants_window) {
        texture_fail(&mut out, GpuTextureStatus.InvalidArgument, "unknown target kind", &started)
        return out
    }
    if(desc.target == GpuTextureTarget.Offscreen && !desc.readback) {
        texture_fail(&mut out, GpuTextureStatus.InvalidArgument,
                     "offscreen target requires readback", &started)
        return out
    }

    // Resolve the native backend before creating an instance so the correct
    // instance extensions are enabled.
    var backend = GpuWindowSurfaceBackend.Auto
    if(wants_window) {
        if(desc.backend == GpuWindowSurfaceBackend.Wayland) {
            if(desc.wl_display == 0u64 || desc.wl_surface == 0u64) {
                texture_fail(&mut out, GpuTextureStatus.SurfaceFailed,
                    "Wayland backend selected but wl_display/wl_surface is null", &started)
                return out
            }
            backend = GpuWindowSurfaceBackend.Wayland
        } else if(desc.backend == GpuWindowSurfaceBackend.X11) {
            if(desc.x11_display == 0u64 || desc.x11_window == 0u64) {
                texture_fail(&mut out, GpuTextureStatus.SurfaceFailed,
                    "X11 backend selected but Display/XID is null", &started)
                return out
            }
            backend = GpuWindowSurfaceBackend.X11
        } else if(desc.backend == GpuWindowSurfaceBackend.Win32) {
            if(desc.win32_hinstance == 0u64 || desc.win32_hwnd == 0u64) {
                texture_fail(&mut out, GpuTextureStatus.SurfaceFailed,
                    "Win32 backend selected but HINSTANCE/HWND is null", &started)
                return out
            }
            backend = GpuWindowSurfaceBackend.Win32
        } else if(desc.wl_display != 0u64 && desc.wl_surface != 0u64) {
            backend = GpuWindowSurfaceBackend.Wayland
        } else if(desc.x11_display != 0u64 && desc.x11_window != 0u64) {
            backend = GpuWindowSurfaceBackend.X11
        } else if(desc.win32_hinstance != 0u64 && desc.win32_hwnd != 0u64) {
            backend = GpuWindowSurfaceBackend.Win32
        } else {
            texture_fail(&mut out, GpuTextureStatus.SurfaceFailed,
                "no native display/window handles (Wayland wl_display/wl_surface, X11 Display/XID, or Win32 HINSTANCE/HWND)",
                &started)
            return out
        }
    }

    if(!vulkan_probe_layout_ok() || !vulkan_offscreen_layout_ok() ||
       !vulkan_swapchain_layout_ok() || !vulkan_window_layout_ok() ||
       !vulkan_pipeline_layout_ok() || !vulkan_texture_layout_ok()) {
        texture_fail(&mut out, GpuTextureStatus.InternalError,
                     "Vulkan ABI layout mismatch", &started)
        return out
    }
    if(!vulkan_dyn_supported()) {
        texture_fail(&mut out, GpuTextureStatus.UnsupportedPlatform,
                     "dlopen is unavailable on this platform", &started)
        return out
    }

    var requested_loader = desc.loader_path.size() > 0u
    var opened = open_vulkan_loader(desc.loader_path.to_view())
    if(opened.is_err()) {
        var Err(load_err) = opened else return out
        texture_apply_load_error(&mut out, &load_err, requested_loader, &started)
        return out
    }
    var Ok(loader) = opened else return out
    if(loader.get_device_proc == null) {
        texture_fail(&mut out, GpuTextureStatus.LoaderUnavailable,
                     "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr",
                     &started)
        return out
    }

    var backend_ext : *char = "VK_EXT_headless_surface\0" as *char
    var use_win32_headless = false
    if(wants_window) {
        if(backend == GpuWindowSurfaceBackend.Wayland) {
            backend_ext = "VK_KHR_wayland_surface\0" as *char
        } else if(backend == GpuWindowSurfaceBackend.Win32) {
            backend_ext = "VK_KHR_win32_surface\0" as *char
        } else {
            backend_ext = "VK_KHR_xlib_surface\0" as *char
        }
    }

    // Require VK_KHR_surface + the active target extension before creating an
    // instance. Injected skip flags simulate a missing extension.
    if(wants_surface) {
        var enumerate_instance_ext_raw = instance_proc_or_null(&loader, null,
            "vkEnumerateInstanceExtensionProperties\0" as *char)
        if(enumerate_instance_ext_raw == null) {
            texture_fail(&mut out, GpuTextureStatus.LoaderUnavailable,
                "Vulkan loader is missing vkEnumerateInstanceExtensionProperties", &started)
            return out
        }
        var enumerate_instance_ext = enumerate_instance_ext_raw as PFN_vkEnumerateInstanceExtensionProperties
        var instance_exts = zeroed<[128]VkExtensionProperties>()
        var ext_count : u32 = 0u32
        var ext_result = unsafe(enumerate_instance_ext(null, &raw mut ext_count, null))
        if(ext_result != VkResult.Success && ext_result != VkResult.Incomplete) {
            var msg = texture_vk_message("vkEnumerateInstanceExtensionProperties(count) failed",
                                         ext_result as i32)
            texture_fail(&mut out, GpuTextureStatus.LoaderUnavailable, msg.to_view(), &started)
            return out
        }
        if(ext_count > VK_SC_MAX_EXTENSIONS) { ext_count = VK_SC_MAX_EXTENSIONS }
        if(ext_count != 0u32) {
            ext_result = unsafe(enumerate_instance_ext(null, &raw mut ext_count,
                                                      &raw mut instance_exts[0]))
            if(ext_result != VkResult.Success && ext_result != VkResult.Incomplete) {
                var msg = texture_vk_message("vkEnumerateInstanceExtensionProperties(list) failed",
                                             ext_result as i32)
                texture_fail(&mut out, GpuTextureStatus.LoaderUnavailable, msg.to_view(), &started)
                return out
            }
        }
        var have_surface = vk_extension_present(&raw mut instance_exts[0], ext_count,
                                                "VK_KHR_surface\0" as *char)
        var have_headless = vk_extension_present(&raw mut instance_exts[0], ext_count,
                                                 "VK_EXT_headless_surface\0" as *char)
        var have_wayland = vk_extension_present(&raw mut instance_exts[0], ext_count,
                                                "VK_KHR_wayland_surface\0" as *char)
        var have_xlib = vk_extension_present(&raw mut instance_exts[0], ext_count,
                                             "VK_KHR_xlib_surface\0" as *char)
        var have_win32 = vk_extension_present(&raw mut instance_exts[0], ext_count,
                                              "VK_KHR_win32_surface\0" as *char)
        if(desc.skip_surface_ext) { have_surface = false }
        if(desc.skip_backend_ext) {
            if(wants_headless) {
                have_headless = false
            } else if(backend == GpuWindowSurfaceBackend.Wayland) {
                have_wayland = false
            } else if(backend == GpuWindowSurfaceBackend.Win32) {
                have_win32 = false
            } else {
                have_xlib = false
            }
        }
        // Desktop Windows drivers do not expose VK_EXT_headless_surface: use
        // a never-shown Win32 popup window + VK_KHR_win32_surface instead
        // unless the caller injected a missing-extension failure.
        comptime if(def.windows) {
            if(wants_headless && !desc.skip_surface_ext && !desc.skip_backend_ext &&
               have_surface && have_win32 && !have_headless) {
                use_win32_headless = true
                backend_ext = "VK_KHR_win32_surface\0" as *char
            }
        }
        var have_backend = have_headless
        if(use_win32_headless) { have_backend = have_win32 }
        if(wants_window) {
            if(backend == GpuWindowSurfaceBackend.Wayland) {
                have_backend = have_wayland
            } else if(backend == GpuWindowSurfaceBackend.Win32) {
                have_backend = have_win32
            } else {
                have_backend = have_xlib
            }
        }
        if(!have_surface || !have_backend) {
            if(!have_surface) {
                texture_fail(&mut out, GpuTextureStatus.ExtensionUnavailable,
                             "VK_KHR_surface is unavailable", &started)
            } else if(wants_headless) {
                texture_fail(&mut out, GpuTextureStatus.ExtensionUnavailable,
                             "VK_EXT_headless_surface is unavailable", &started)
            } else if(backend == GpuWindowSurfaceBackend.Wayland) {
                texture_fail(&mut out, GpuTextureStatus.ExtensionUnavailable,
                             "VK_KHR_wayland_surface is unavailable", &started)
            } else if(backend == GpuWindowSurfaceBackend.Win32) {
                texture_fail(&mut out, GpuTextureStatus.ExtensionUnavailable,
                             "VK_KHR_win32_surface is unavailable", &started)
            } else {
                texture_fail(&mut out, GpuTextureStatus.ExtensionUnavailable,
                             "VK_KHR_xlib_surface is unavailable", &started)
            }
            return out
        }
    }

    var instance_ext_names = zeroed<[2]*char>()
    var instance_ext_count : u32 = 0u32
    if(wants_surface) {
        instance_ext_names[0] = "VK_KHR_surface\0" as *char
        instance_ext_names[1] = backend_ext
        instance_ext_count = 2u32
    }
    var created = vk_create_instance(&loader, "Chemical UI frame texture\0" as *char,
                                     &raw mut instance_ext_names[0], instance_ext_count)
    var instance_guard = VkInstanceGuard { instance : created.instance, destroy : created.destroy }
    if(!created.attempted) {
        texture_fail(&mut out, GpuTextureStatus.LoaderUnavailable,
                     "Vulkan loader is missing vkCreateInstance", &started)
        return out
    }
    if(created.result != 0i32 || created.instance == null) {
        var msg = texture_vk_message("vkCreateInstance failed", created.result)
        texture_fail(&mut out, GpuTextureStatus.InstanceFailed, msg.to_view(), &started)
        return out
    }
    var instance = instance_guard.instance
    var destroy_instance = created.destroy

    var enumerate_devices_raw = instance_proc_or_null(&loader, instance, "vkEnumeratePhysicalDevices\0" as *char)
    var props_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceProperties\0" as *char)
    var queues_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceQueueFamilyProperties\0" as *char)
    var memory_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceMemoryProperties\0" as *char)
    var format_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceFormatProperties\0" as *char)
    var create_device_raw = instance_proc_or_null(&loader, instance, "vkCreateDevice\0" as *char)
    var device_ext_raw : *mut void = null
    var surface_support_raw : *mut void = null
    var surface_caps_raw : *mut void = null
    var surface_formats_raw : *mut void = null
    var present_modes_raw : *mut void = null
    var destroy_surface_raw : *mut void = null
    var create_headless_raw : *mut void = null
    var create_wayland_raw : *mut void = null
    var create_xlib_raw : *mut void = null
    var create_win32_raw : *mut void = null
    if(wants_surface) {
        device_ext_raw = instance_proc_or_null(&loader, instance, "vkEnumerateDeviceExtensionProperties\0" as *char)
        surface_support_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceSurfaceSupportKHR\0" as *char)
        surface_caps_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR\0" as *char)
        surface_formats_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceSurfaceFormatsKHR\0" as *char)
        present_modes_raw = instance_proc_or_null(&loader, instance, "vkGetPhysicalDeviceSurfacePresentModesKHR\0" as *char)
        destroy_surface_raw = instance_proc_or_null(&loader, instance, "vkDestroySurfaceKHR\0" as *char)
        if(destroy_surface_raw == null) {
            destroy_surface_raw = loader_symbol_or_null(&loader, "vkDestroySurfaceKHR\0" as *char)
        }
        if(wants_headless) {
            if(use_win32_headless) {
                create_win32_raw = instance_proc_or_null(&loader, instance, "vkCreateWin32SurfaceKHR\0" as *char)
            } else {
                create_headless_raw = instance_proc_or_null(&loader, instance, "vkCreateHeadlessSurfaceEXT\0" as *char)
            }
        } else if(backend == GpuWindowSurfaceBackend.Wayland) {
            create_wayland_raw = instance_proc_or_null(&loader, instance, "vkCreateWaylandSurfaceKHR\0" as *char)
        } else if(backend == GpuWindowSurfaceBackend.Win32) {
            create_win32_raw = instance_proc_or_null(&loader, instance, "vkCreateWin32SurfaceKHR\0" as *char)
        } else {
            create_xlib_raw = instance_proc_or_null(&loader, instance, "vkCreateXlibSurfaceKHR\0" as *char)
        }
    }
    if(enumerate_devices_raw == null || props_raw == null || queues_raw == null ||
       memory_raw == null || format_raw == null || create_device_raw == null ||
       destroy_instance == null) {
        texture_fail(&mut out, GpuTextureStatus.InstanceFailed,
                     "Vulkan instance is missing required entry points", &started)
        return out
    }
    if(wants_surface) {
        var surface_entry_missing = create_headless_raw == null
        if(use_win32_headless) {
            surface_entry_missing = create_win32_raw == null
        }
        if(wants_window) {
            if(backend == GpuWindowSurfaceBackend.Wayland) {
                surface_entry_missing = create_wayland_raw == null
            } else if(backend == GpuWindowSurfaceBackend.Win32) {
                surface_entry_missing = create_win32_raw == null
            } else {
                surface_entry_missing = create_xlib_raw == null
            }
        }
        if(device_ext_raw == null || surface_support_raw == null ||
           surface_caps_raw == null || surface_formats_raw == null ||
           present_modes_raw == null || destroy_surface_raw == null ||
           surface_entry_missing) {
            texture_fail(&mut out, GpuTextureStatus.InstanceFailed,
                         "Vulkan instance is missing required WSI entry points", &started)
            return out
        }
    }

    var enumerate_devices = enumerate_devices_raw as PFN_vkEnumeratePhysicalDevices
    var get_props = props_raw as PFN_vkGetPhysicalDeviceProperties
    var get_queues = queues_raw as PFN_vkGetPhysicalDeviceQueueFamilyProperties
    var get_memory = memory_raw as PFN_vkGetPhysicalDeviceMemoryProperties
    var get_format = format_raw as PFN_vkGetPhysicalDeviceFormatProperties
    var create_device = create_device_raw as PFN_vkCreateDevice

    var ctx = zeroed:unsafe<VkTextureContext>()
    ctx.instance = instance
    if(wants_surface) {
        ctx.destroy_surface = destroy_surface_raw as PFN_vkDestroySurfaceKHR
    }

    // Create the target surface from live host handles (or a headless surface).
    if(wants_surface) {
        var surface_result : VkResult = VkResult.Success
        if(wants_headless && use_win32_headless) {
            comptime if(def.windows) {
                var hwnd = win32_headless_create(desc.width, desc.height)
                if(hwnd == null) {
                    texture_fail(&mut out, GpuTextureStatus.SurfaceFailed,
                        "could not create hidden Win32 window for headless texture target", &started)
                    return out
                }
                ctx.win32_window = hwnd
                var hinst : *mut void = null
                unsafe { hinst = window::GetModuleHandleW(null) as *mut void }
                var surface_info = zeroed<VkWin32SurfaceCreateInfoKHR>()
                surface_info.s_type = VkStructureType.Win32SurfaceCreateInfoKhr
                surface_info.hinstance = hinst
                surface_info.hwnd = hwnd
                var create_win32 = create_win32_raw as PFN_vkCreateWin32SurfaceKHR
                surface_result = unsafe(create_win32(instance, &raw mut surface_info, null,
                                                     &raw mut ctx.surface))
                if(surface_result != VkResult.Success || ctx.surface == 0u64) {
                    ctx.surface = 0u64
                    var msg = texture_vk_message("vkCreateWin32SurfaceKHR failed", surface_result as i32)
                    texture_fail(&mut out, GpuTextureStatus.SurfaceFailed, msg.to_view(), &started)
                    return out
                }
            }
        } else if(wants_headless) {
            var surface_info = zeroed<VkHeadlessSurfaceCreateInfoEXT>()
            surface_info.s_type = VkStructureType.HeadlessSurfaceCreateInfoExt
            var create_headless = create_headless_raw as PFN_vkCreateHeadlessSurfaceEXT
            surface_result = unsafe(create_headless(instance, &raw mut surface_info, null,
                                                    &raw mut ctx.surface))
            if(surface_result != VkResult.Success || ctx.surface == 0u64) {
                ctx.surface = 0u64
                var msg = texture_vk_message("vkCreateHeadlessSurfaceEXT failed", surface_result as i32)
                texture_fail(&mut out, GpuTextureStatus.SurfaceFailed, msg.to_view(), &started)
                return out
            }
        } else if(backend == GpuWindowSurfaceBackend.Wayland) {
            var surface_info = zeroed<VkWaylandSurfaceCreateInfoKHR>()
            surface_info.s_type = VkStructureType.WaylandSurfaceCreateInfoKhr
            surface_info.p_display = desc.wl_display as *mut void
            surface_info.p_surface = desc.wl_surface as *mut void
            var create_wayland = create_wayland_raw as PFN_vkCreateWaylandSurfaceKHR
            surface_result = unsafe(create_wayland(instance, &raw mut surface_info, null,
                                                   &raw mut ctx.surface))
            if(surface_result != VkResult.Success || ctx.surface == 0u64) {
                ctx.surface = 0u64
                var msg = texture_vk_message("vkCreateWaylandSurfaceKHR failed", surface_result as i32)
                texture_fail(&mut out, GpuTextureStatus.SurfaceFailed, msg.to_view(), &started)
                return out
            }
        } else if(backend == GpuWindowSurfaceBackend.Win32) {
            var surface_info = zeroed<VkWin32SurfaceCreateInfoKHR>()
            surface_info.s_type = VkStructureType.Win32SurfaceCreateInfoKhr
            surface_info.hinstance = desc.win32_hinstance as *mut void
            surface_info.hwnd = desc.win32_hwnd as *mut void
            var create_win32 = create_win32_raw as PFN_vkCreateWin32SurfaceKHR
            surface_result = unsafe(create_win32(instance, &raw mut surface_info, null,
                                                 &raw mut ctx.surface))
            if(surface_result != VkResult.Success || ctx.surface == 0u64) {
                ctx.surface = 0u64
                var msg = texture_vk_message("vkCreateWin32SurfaceKHR failed", surface_result as i32)
                texture_fail(&mut out, GpuTextureStatus.SurfaceFailed, msg.to_view(), &started)
                return out
            }
        } else {
            var surface_info = zeroed<VkXlibSurfaceCreateInfoKHR>()
            surface_info.s_type = VkStructureType.XlibSurfaceCreateInfoKhr
            surface_info.dpy = desc.x11_display as *mut void
            surface_info.window = desc.x11_window
            var create_xlib = create_xlib_raw as PFN_vkCreateXlibSurfaceKHR
            surface_result = unsafe(create_xlib(instance, &raw mut surface_info, null,
                                                &raw mut ctx.surface))
            if(surface_result != VkResult.Success || ctx.surface == 0u64) {
                ctx.surface = 0u64
                var msg = texture_vk_message("vkCreateXlibSurfaceKHR failed", surface_result as i32)
                texture_fail(&mut out, GpuTextureStatus.SurfaceFailed, msg.to_view(), &started)
                return out
            }
        }
        out.surface_created = true
    }

    var physical = zeroed<[16]*mut void>()
    var physical_count : u32 = 0u32
    var result = unsafe(enumerate_devices(instance, &raw mut physical_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = texture_vk_message("vkEnumeratePhysicalDevices(count) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(physical_count == 0u32) {
        texture_fail(&mut out, GpuTextureStatus.NoDevice,
                     "Vulkan loader/instance present but no physical device was enumerated", &started)
        return out
    }
    if(physical_count > VK_PROBE_MAX_PHYSICAL_DEVICES) {
        physical_count = VK_PROBE_MAX_PHYSICAL_DEVICES
    }
    result = unsafe(enumerate_devices(instance, &raw mut physical_count, &raw mut physical[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        var msg = texture_vk_message("vkEnumeratePhysicalDevices(devices) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.EnumerateFailed, msg.to_view(), &started)
        return out
    }
    if(wants_surface && desc.skip_swapchain_ext) {
        texture_fail(&mut out, GpuTextureStatus.ExtensionUnavailable,
                     "VK_KHR_swapchain is unavailable (injected skip)", &started)
        return out
    }

    var chosen : *mut void = null
    var chosen_props = zeroed<VkPhysicalDeviceProperties>()
    var chosen_memory = zeroed<VkPhysicalDeviceMemoryProperties>()
    var chosen_index : u32 = 0u32
    var chosen_software : u32 = 0u32
    var chosen_queue_count : u32 = 0u32
    var graphics_family : u32 = 0u32
    var present_family : u32 = 0u32
    var graphics_queues : u32 = 0u32
    var present_queues : u32 = 0u32

    if(!wants_surface) {
        // Offscreen uses the shared device-selection policy.
        var selection = vulkan_select_physical_device(&raw mut physical[0], physical_count,
                                                      get_props, get_queues, get_memory,
                                                      texture_selection_code(desc.selection),
                                                      desc.device_index, desc.allow_software)
        chosen = selection.chosen
        chosen_props = selection.properties
        chosen_memory = selection.memory
        chosen_index = selection.index
        chosen_queue_count = selection.queue_count
        graphics_family = selection.graphics_family
        graphics_queues = selection.graphics_queues
        present_family = graphics_family
        present_queues = graphics_queues
        if(selection.software) { chosen_software = 1u32 } else { chosen_software = 0u32 }
        if(chosen == null) {
            if(desc.selection == GpuPipelineSelection.Index) {
                texture_fail(&mut out, GpuTextureStatus.NoDevice,
                    "requested Vulkan device index was not found (or lacks graphics/present support)",
                    &started)
            } else {
                texture_fail(&mut out, GpuTextureStatus.NoDevice,
                    "no Vulkan physical device exposes a usable graphics queue", &started)
            }
            return out
        }
    } else {
        // Surface targets require VK_KHR_swapchain plus a graphics family that
        // can present to the target surface. Auto prefers hardware unless
        // software is explicitly allowed; Index/Hardware/Software are honoured.
        var get_surface_support = surface_support_raw as PFN_vkGetPhysicalDeviceSurfaceSupportKHR
        var enumerate_device_ext = device_ext_raw as PFN_vkEnumerateDeviceExtensionProperties
        var best_score : i32 = -1i32
        var saw_swapchain_extension = false
        var saw_graphics_family = false
        var saw_present_family = false
        var i : u32 = 0u32
        while(i < physical_count) {
            var props = zeroed<VkPhysicalDeviceProperties>()
            var queues = zeroed<[32]VkQueueFamilyProperties>()
            var queue_count : u32 = VK_PROBE_MAX_QUEUE_FAMILIES
            var family : u32 = 0u32
            var family_queues : u32 = 0u32
            unsafe { get_props(physical[i as usize], &raw mut props) }
            var soft = (props.device_type == VkPhysicalDeviceType.Cpu) ||
                       name_is_software(&raw mut props.device_name[0])
            var eligible = true
            if(desc.selection == GpuPipelineSelection.Index) {
                if(i != desc.device_index) { eligible = false }
            } else if(desc.selection == GpuPipelineSelection.Hardware) {
                if(soft) { eligible = false }
            } else if(desc.selection == GpuPipelineSelection.Software) {
                if(!soft) { eligible = false }
            } else if(soft && !desc.allow_software) {
                eligible = false
            }
            if(eligible) {
                var device_exts = zeroed<[128]VkExtensionProperties>()
                var device_ext_count : u32 = 0u32
                var has_swapchain = false
                var ext_result = unsafe(enumerate_device_ext(physical[i as usize], null,
                                                             &raw mut device_ext_count, null))
                if(ext_result == VkResult.Success || ext_result == VkResult.Incomplete) {
                    if(device_ext_count > VK_SC_MAX_EXTENSIONS) {
                        device_ext_count = VK_SC_MAX_EXTENSIONS
                    }
                    if(device_ext_count != 0u32) {
                        ext_result = unsafe(enumerate_device_ext(physical[i as usize], null,
                                                                 &raw mut device_ext_count,
                                                                 &raw mut device_exts[0]))
                        if(ext_result != VkResult.Success && ext_result != VkResult.Incomplete) {
                            device_ext_count = 0u32
                        }
                    }
                    has_swapchain = vk_extension_present(&raw mut device_exts[0],
                                                         device_ext_count,
                                                         "VK_KHR_swapchain\0" as *char)
                }
                if(has_swapchain) { saw_swapchain_extension = true }
                if(!has_swapchain) {
                    eligible = false
                }
            }
            if(eligible) {
                unsafe { get_queues(physical[i as usize], &raw mut queue_count, null) }
                if(queue_count > VK_PROBE_MAX_QUEUE_FAMILIES) {
                    queue_count = VK_PROBE_MAX_QUEUE_FAMILIES
                }
                if(queue_count == 0u32) {
                    eligible = false
                } else {
                    unsafe { get_queues(physical[i as usize], &raw mut queue_count,
                                        &raw mut queues[0]) }
                    var has_graphics = false
                    var j : u32 = 0u32
                    while(j < queue_count) {
                        if((queues[j as usize].queue_flags & VK_QUEUE_GRAPHICS_BIT) != 0u32) {
                            family = j
                            family_queues = queues[j as usize].queue_count
                            has_graphics = true
                            break
                        }
                        j = j + 1u32
                    }
                    if(has_graphics) { saw_graphics_family = true }
                    if(!has_graphics) { eligible = false }
                }
            }
            if(eligible) {
                var has_present = false
                var support : VkBool32 = 0u32
                if(unsafe(get_surface_support(physical[i as usize], family, ctx.surface,
                                              &raw mut support)) == VkResult.Success &&
                   support != 0u32) {
                    present_family = family
                    present_queues = family_queues
                    has_present = true
                }
                if(!has_present) {
                    var j : u32 = 0u32
                    while(j < queue_count) {
                        if(j != family) {
                            var other : VkBool32 = 0u32
                            if(unsafe(get_surface_support(physical[i as usize], j, ctx.surface,
                                                          &raw mut other)) == VkResult.Success &&
                               other != 0u32) {
                                present_family = j
                                present_queues = queues[j as usize].queue_count
                                has_present = true
                                break
                            }
                        }
                        j = j + 1u32
                    }
                }
                if(has_present) {
                    saw_present_family = true
                } else {
                    eligible = false
                }
            }
            if(eligible) {
                var score : i32 = 1i32
                if(soft) { score = 0i32 }
                if(props.device_type == VkPhysicalDeviceType.IntegratedGpu) {
                    if(soft) { score = 0i32 } else { score = 3i32 }
                }
                if(props.device_type == VkPhysicalDeviceType.DiscreteGpu) {
                    if(soft) { score = 0i32 } else { score = 4i32 }
                }
                if(props.device_type == VkPhysicalDeviceType.VirtualGpu) {
                    if(soft) { score = 0i32 } else { score = 2i32 }
                }
                if(desc.selection == GpuPipelineSelection.Index) { score = 1000i32 }
                if(score > best_score) {
                    best_score = score
                    chosen = physical[i as usize]
                    chosen_props = props
                    chosen_index = i
                    if(soft) { chosen_software = 1u32 } else { chosen_software = 0u32 }
                    chosen_queue_count = queue_count
                    graphics_family = family
                    graphics_queues = family_queues
                }
            }
            i = i + 1u32
        }
        if(chosen == null) {
            if(desc.selection == GpuPipelineSelection.Index) {
                texture_fail(&mut out, GpuTextureStatus.NoDevice,
                    "requested Vulkan device index was not found (or lacks graphics/present support)",
                    &started)
            } else if(!saw_swapchain_extension) {
                texture_fail(&mut out, GpuTextureStatus.ExtensionUnavailable,
                             "no physical device exposes VK_KHR_swapchain", &started)
            } else if(saw_graphics_family && !saw_present_family) {
                texture_fail(&mut out, GpuTextureStatus.PresentUnsupported,
                             "no graphics queue family supports presentation to the target surface",
                             &started)
            } else {
                texture_fail(&mut out, GpuTextureStatus.NoDevice,
                             "no Vulkan physical device exposes a usable graphics queue", &started)
            }
            return out
        }
        unsafe { get_memory(chosen, &raw mut chosen_memory) }
    }

    out.device_index = chosen_index
    out.device_name = c_string(&raw mut chosen_props.device_name[0])
    out.software = chosen_software != 0u32

    // Texture format: explicit RGBA8/BGRA8, otherwise RGBA8 then BGRA8.
    var texture_format : u32 = VK_FORMAT_R8G8B8A8_UNORM
    var texture_format_explicit = false
    if(desc.texture_format == GpuTextureFormat.Bgra8Unorm) {
        texture_format = VK_FORMAT_B8G8R8A8_UNORM
        texture_format_explicit = true
    } else if(desc.texture_format == GpuTextureFormat.Rgba8Unorm) {
        texture_format = VK_FORMAT_R8G8B8A8_UNORM
        texture_format_explicit = true
    }
    var format_props = zeroed<VkFormatProperties>()
    unsafe { get_format(chosen, texture_format, &raw mut format_props) }
    if(!texture_sample_format_supported(&format_props) && !texture_format_explicit) {
        texture_format = VK_FORMAT_B8G8R8A8_UNORM
        format_props = zeroed<VkFormatProperties>()
        unsafe { get_format(chosen, texture_format, &raw mut format_props) }
    }
    if(!texture_sample_format_supported(&format_props)) {
        texture_fail(&mut out, GpuTextureStatus.UnsupportedPlatform,
            "physical device does not support the requested sampled RGBA8/BGRA8 texture format",
            &started)
        return out
    }

    var image_format : u32 = VK_FORMAT_R8G8B8A8_UNORM
    var color_space : u32 = 0u32
    var extent_width : u32 = desc.width
    var extent_height : u32 = desc.height
    var readback = desc.readback
    var readback_available = false
    var composite_alpha : u32 = 0u32
    var current_transform : u32 = 0u32
    var chosen_present_mode : u32 = VK_PRESENT_MODE_IMMEDIATE
    var caps = zeroed<VkSurfaceCapabilitiesKHR>()

    if(wants_surface) {
        var get_surface_caps = surface_caps_raw as PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
        var get_surface_formats = surface_formats_raw as PFN_vkGetPhysicalDeviceSurfaceFormatsKHR
        var get_present_modes = present_modes_raw as PFN_vkGetPhysicalDeviceSurfacePresentModesKHR
        result = unsafe(get_surface_caps(chosen, ctx.surface, &raw mut caps))
        if(result != VkResult.Success) {
            var msg = texture_vk_message("vkGetPhysicalDeviceSurfaceCapabilitiesKHR failed",
                                         result as i32)
            texture_fail(&mut out, GpuTextureStatus.SurfaceFailed, msg.to_view(), &started)
            return out
        }
        var formats = zeroed<[64]VkSurfaceFormatKHR>()
        var format_count : u32 = 0u32
        result = unsafe(get_surface_formats(chosen, ctx.surface, &raw mut format_count, null))
        if(result != VkResult.Success && result != VkResult.Incomplete) {
            var msg = texture_vk_message("vkGetPhysicalDeviceSurfaceFormatsKHR(count) failed",
                                         result as i32)
            texture_fail(&mut out, GpuTextureStatus.SurfaceFailed, msg.to_view(), &started)
            return out
        }
        if(format_count == 0u32) {
            texture_fail(&mut out, GpuTextureStatus.UnsupportedPlatform,
                         "target surface reports no swapchain formats", &started)
            return out
        }
        if(format_count > VK_SC_MAX_SURFACE_FORMATS) { format_count = VK_SC_MAX_SURFACE_FORMATS }
        result = unsafe(get_surface_formats(chosen, ctx.surface, &raw mut format_count,
                                            &raw mut formats[0]))
        if(result != VkResult.Success && result != VkResult.Incomplete) {
            var msg = texture_vk_message("vkGetPhysicalDeviceSurfaceFormatsKHR(list) failed",
                                         result as i32)
            texture_fail(&mut out, GpuTextureStatus.SurfaceFailed, msg.to_view(), &started)
            return out
        }
        var chosen_format = zeroed<VkSurfaceFormatKHR>()
        var found_format = false
        if(desc.target_format == GpuTextureFormat.Bgra8Unorm ||
           desc.target_format == GpuTextureFormat.Rgba8Unorm) {
            var want : u32 = VK_FORMAT_B8G8R8A8_UNORM
            if(desc.target_format == GpuTextureFormat.Rgba8Unorm) {
                want = VK_FORMAT_R8G8B8A8_UNORM
            }
            var k : u32 = 0u32
            while(k < format_count) {
                if(formats[k as usize].format == want) {
                    chosen_format = formats[k as usize]
                    found_format = true
                    break
                }
                k = k + 1u32
            }
            if(!found_format) {
                texture_fail(&mut out, GpuTextureStatus.UnsupportedPlatform,
                             "requested target format is not exposed by the surface", &started)
                return out
            }
        } else {
            var preferred = zeroed<[4]u32>()
            preferred[0] = VK_FORMAT_B8G8R8A8_UNORM
            preferred[1] = VK_FORMAT_R8G8B8A8_UNORM
            preferred[2] = VK_FORMAT_B8G8R8A8_SRGB
            preferred[3] = VK_FORMAT_R8G8B8A8_SRGB
            var p : u32 = 0u32
            while(p < 4u32 && !found_format) {
                var k : u32 = 0u32
                while(k < format_count) {
                    if(formats[k as usize].format == preferred[p as usize]) {
                        chosen_format = formats[k as usize]
                        found_format = true
                        break
                    }
                    k = k + 1u32
                }
                p = p + 1u32
            }
            if(!found_format) {
                chosen_format = formats[0]
                found_format = true
            }
        }
        image_format = chosen_format.format
        color_space = chosen_format.color_space

        var present_modes = zeroed<[16]u32>()
        var present_mode_count : u32 = 0u32
        result = unsafe(get_present_modes(chosen, ctx.surface, &raw mut present_mode_count, null))
        if(result != VkResult.Success && result != VkResult.Incomplete) {
            var msg = texture_vk_message("vkGetPhysicalDeviceSurfacePresentModesKHR(count) failed",
                                         result as i32)
            texture_fail(&mut out, GpuTextureStatus.PresentUnsupported, msg.to_view(), &started)
            return out
        }
        if(present_mode_count > VK_SC_MAX_PRESENT_MODES) {
            present_mode_count = VK_SC_MAX_PRESENT_MODES
        }
        if(present_mode_count != 0u32) {
            result = unsafe(get_present_modes(chosen, ctx.surface, &raw mut present_mode_count,
                                              &raw mut present_modes[0]))
            if(result != VkResult.Success && result != VkResult.Incomplete) {
                var msg = texture_vk_message("vkGetPhysicalDeviceSurfacePresentModesKHR(list) failed",
                                             result as i32)
                texture_fail(&mut out, GpuTextureStatus.PresentUnsupported, msg.to_view(), &started)
                return out
            }
        }
        var requested_mode = texture_present_mode(desc)
        var found_mode = false
        var k2 : u32 = 0u32
        while(k2 < present_mode_count) {
            if(present_modes[k2 as usize] == requested_mode) { found_mode = true; break }
            k2 = k2 + 1u32
        }
        if(!found_mode) {
            k2 = 0u32
            while(k2 < present_mode_count) {
                if(present_modes[k2 as usize] == VK_PRESENT_MODE_FIFO) {
                    requested_mode = VK_PRESENT_MODE_FIFO
                    found_mode = true
                    break
                }
                k2 = k2 + 1u32
            }
        }
        if(!found_mode && present_mode_count != 0u32) {
            requested_mode = present_modes[0]
            found_mode = true
        }
        if(!found_mode) {
            texture_fail(&mut out, GpuTextureStatus.PresentUnsupported,
                         "target surface reports no present modes", &started)
            return out
        }
        chosen_present_mode = requested_mode

        if(caps.current_extent.width != 0xFFFFFFFFu32 && caps.current_extent.width != 0u32) {
            extent_width = caps.current_extent.width
        }
        if(caps.current_extent.height != 0xFFFFFFFFu32 && caps.current_extent.height != 0u32) {
            extent_height = caps.current_extent.height
        }
        if(extent_width < caps.min_image_extent.width) { extent_width = caps.min_image_extent.width }
        if(extent_width > caps.max_image_extent.width) { extent_width = caps.max_image_extent.width }
        if(extent_height < caps.min_image_extent.height) { extent_height = caps.min_image_extent.height }
        if(extent_height > caps.max_image_extent.height) { extent_height = caps.max_image_extent.height }
        if(extent_width == 0u32 || extent_height == 0u32) {
            texture_fail(&mut out, GpuTextureStatus.UnsupportedPlatform,
                         "target surface produced a zero swapchain extent", &started)
            return out
        }
        readback_available = readback &&
            (caps.supported_usage_flags & VK_IMAGE_USAGE_TRANSFER_SRC_BIT) != 0u32
        if(readback && !readback_available) {
            texture_fail(&mut out, GpuTextureStatus.UnsupportedPlatform,
                         "target swapchain usage lacks TRANSFER_SRC for readback", &started)
            return out
        }
        // Preserve P3.11e's composite-alpha preference: premultiplied first so a
        // transparent frame does not flash on a compositor.
        if((caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT) != 0u32) {
            composite_alpha = VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT
        } else if((caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_OPAQUE_BIT) != 0u32) {
            composite_alpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT
        } else if((caps.supported_composite_alpha & VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT) != 0u32) {
            composite_alpha = VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT
        } else {
            composite_alpha = VK_COMPOSITE_ALPHA_INHERIT_BIT
        }
        current_transform = caps.current_transform
    } else {
        var requested_target_format : u32 = VK_FORMAT_R8G8B8A8_UNORM
        var target_format_explicit = false
        if(desc.target_format == GpuTextureFormat.Bgra8Unorm) {
            requested_target_format = VK_FORMAT_B8G8R8A8_UNORM
            target_format_explicit = true
        } else if(desc.target_format == GpuTextureFormat.Rgba8Unorm) {
            requested_target_format = VK_FORMAT_R8G8B8A8_UNORM
            target_format_explicit = true
        }
        format_props = zeroed<VkFormatProperties>()
        unsafe { get_format(chosen, requested_target_format, &raw mut format_props) }
        if(!texture_target_format_supported(&format_props) && !target_format_explicit) {
            requested_target_format = VK_FORMAT_B8G8R8A8_UNORM
            format_props = zeroed<VkFormatProperties>()
            unsafe { get_format(chosen, requested_target_format, &raw mut format_props) }
        }
        if(!texture_target_format_supported(&format_props)) {
            texture_fail(&mut out, GpuTextureStatus.UnsupportedPlatform,
                "physical device does not support the requested target color-attachment + transfer-src format",
                &started)
            return out
        }
        image_format = requested_target_format
        readback_available = readback
    }

    var actual_bytes64 = (extent_width as u64) * (extent_height as u64) * 4u64
    if(actual_bytes64 > 0xFFFFFFFFu64) {
        texture_fail(&mut out, GpuTextureStatus.InvalidArgument,
                     "target byte count exceeds the 32-bit result bound", &started)
        return out
    }
    var actual_bytes = actual_bytes64 as u32
    out.width = extent_width
    out.height = extent_height
    out.texture_format = texture_format_enum(texture_format)
    out.target_format = texture_format_enum(image_format)
    out.bytes = actual_bytes
    out.readback_available = readback_available
    out.image_count = 1u32
    if(wants_surface) { out.image_count = 0u32 }
    out.present_mode = texture_present_mode_enum(chosen_present_mode)
    out.composite_alpha = composite_alpha
    if(readback_available) {
        out.pixels.resize(actual_bytes as usize)
    }

    // Queue + logical device.
    var queue_priorities = zeroed<[2]float>()
    queue_priorities[0] = 1.0f
    queue_priorities[1] = 1.0f
    var queue_infos = zeroed<[2]VkDeviceQueueCreateInfo>()
    queue_infos[0].s_type = VkStructureType.DeviceQueueCreateInfo
    queue_infos[0].queue_family_index = graphics_family
    queue_infos[0].queue_count = 1u32
    queue_infos[0].p_queue_priorities = &raw mut queue_priorities[0]
    var queue_info_count : u32 = 1u32
    if(wants_surface && present_family != graphics_family) {
        queue_infos[1].s_type = VkStructureType.DeviceQueueCreateInfo
        queue_infos[1].queue_family_index = present_family
        queue_infos[1].queue_count = 1u32
        queue_infos[1].p_queue_priorities = &raw mut queue_priorities[1]
        queue_info_count = 2u32
    }
    var device_ext_names = zeroed<[1]*char>()
    device_ext_names[0] = "VK_KHR_swapchain\0" as *char
    var device_info = zeroed<VkDeviceCreateInfo>()
    device_info.s_type = VkStructureType.DeviceCreateInfo
    device_info.queue_create_info_count = queue_info_count
    device_info.p_queue_create_infos = &raw mut queue_infos[0]
    if(wants_surface) {
        device_info.enabled_extension_count = 1u32
        device_info.pp_enabled_extension_names = &raw mut device_ext_names[0] as *void
    }
    var device : *mut void = null
    result = unsafe(create_device(chosen, &raw mut device_info, null, &raw mut device))
    if(result != VkResult.Success || device == null) {
        var msg = texture_vk_message("vkCreateDevice failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.DeviceFailed, msg.to_view(), &started)
        return out
    }
    ctx.device = device
    vk_load_device_functions(&mut ctx.fns, &loader, device, instance)
    if(!texture_device_functions_ok(&ctx.fns)) {
        texture_fail(&mut out, GpuTextureStatus.InternalError,
                     "logical device is missing required device-level entry points", &started)
        return out
    }
    if(wants_surface) {
        if(ctx.fns.create_swapchain == null || ctx.fns.destroy_swapchain == null ||
           ctx.fns.get_swapchain_images == null || ctx.fns.acquire_next_image == null ||
           ctx.fns.queue_present == null || ctx.fns.create_semaphore == null ||
           ctx.fns.destroy_semaphore == null || ctx.fns.reset_fences == null ||
           ctx.fns.queue_wait_idle == null) {
            texture_fail(&mut out, GpuTextureStatus.InternalError,
                         "logical device is missing required swapchain entry points", &started)
            return out
        }
    }

    var graphics_queue : *mut void = null
    unsafe { ctx.fns.get_device_queue(device, graphics_family, 0u32, &raw mut graphics_queue) }
    if(graphics_queue == null) {
        texture_fail(&mut out, GpuTextureStatus.QueueFailed,
                     "vkGetDeviceQueue returned no graphics queue", &started)
        return out
    }
    var present_queue = graphics_queue
    if(wants_surface && present_family != graphics_family) {
        present_queue = null
        unsafe { ctx.fns.get_device_queue(device, present_family, 0u32, &raw mut present_queue) }
        if(present_queue == null) {
            texture_fail(&mut out, GpuTextureStatus.QueueFailed,
                         "vkGetDeviceQueue returned no present queue", &started)
            return out
        }
    }

    // Swapchain (surface targets). Created before the command pool so the
    // actual image count is known.
    if(wants_surface) {
        var image_count = caps.min_image_count + 1u32
        if(caps.max_image_count != 0u32 && image_count > caps.max_image_count) {
            image_count = caps.max_image_count
        }
        if(image_count < 1u32) { image_count = 1u32 }
        var usage : VkFlags = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
        if(readback_available) { usage = usage | VK_IMAGE_USAGE_TRANSFER_SRC_BIT }
        var family_indices = zeroed<[2]u32>()
        var swapchain_info = zeroed<VkSwapchainCreateInfoKHR>()
        swapchain_info.s_type = VkStructureType.SwapchainCreateInfoKhr
        swapchain_info.surface = ctx.surface
        swapchain_info.min_image_count = image_count
        swapchain_info.image_format = image_format
        swapchain_info.image_color_space = color_space
        swapchain_info.image_extent.width = extent_width
        swapchain_info.image_extent.height = extent_height
        swapchain_info.image_array_layers = 1u32
        swapchain_info.image_usage = usage
        if(present_family == graphics_family) {
            swapchain_info.image_sharing_mode = VK_SHARING_MODE_EXCLUSIVE
            swapchain_info.queue_family_index_count = 0u32
            swapchain_info.p_queue_family_indices = null
        } else {
            family_indices[0] = graphics_family
            family_indices[1] = present_family
            swapchain_info.image_sharing_mode = VK_SHARING_MODE_CONCURRENT
            swapchain_info.queue_family_index_count = 2u32
            swapchain_info.p_queue_family_indices = &raw mut family_indices[0]
        }
        swapchain_info.pre_transform = current_transform
        swapchain_info.composite_alpha = composite_alpha
        swapchain_info.present_mode = chosen_present_mode
        swapchain_info.clipped = VK_TRUE
        swapchain_info.old_swapchain = 0u64
        result = unsafe(ctx.fns.create_swapchain(device, &raw mut swapchain_info, null,
                                                &raw mut ctx.swapchain))
        if(result != VkResult.Success || ctx.swapchain == 0u64) {
            ctx.swapchain = 0u64
            var msg = texture_vk_message("vkCreateSwapchainKHR failed for the texture target",
                                         result as i32)
            texture_fail(&mut out, GpuTextureStatus.SwapchainFailed, msg.to_view(), &started)
            return out
        }
        var image_total : u32 = 0u32
        result = unsafe(ctx.fns.get_swapchain_images(device, ctx.swapchain, &raw mut image_total, null))
        if(result != VkResult.Success && result != VkResult.Incomplete) {
            var msg = texture_vk_message("vkGetSwapchainImagesKHR(count) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.SwapchainFailed, msg.to_view(), &started)
            return out
        }
        if(image_total == 0u32) {
            texture_fail(&mut out, GpuTextureStatus.SwapchainFailed,
                         "swapchain exposed zero images", &started)
            return out
        }
        if(image_total > VK_SC_MAX_SWAPCHAIN_IMAGES) {
            image_total = VK_SC_MAX_SWAPCHAIN_IMAGES
        }
        result = unsafe(ctx.fns.get_swapchain_images(device, ctx.swapchain, &raw mut image_total,
                                                    &raw mut ctx.swapchain_images[0]))
        if(result != VkResult.Success && result != VkResult.Incomplete) {
            var msg = texture_vk_message("vkGetSwapchainImagesKHR(list) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.SwapchainFailed, msg.to_view(), &started)
            return out
        }
        ctx.image_count = image_total
        out.image_count = image_total
        var k : u32 = 0u32
        while(k < image_total) {
            ctx.swapchain_layouts[k as usize] = VK_IMAGE_LAYOUT_UNDEFINED
            k = k + 1u32
        }
    }

    // Command pool + buffer.
    var pool_info = zeroed<VkCommandPoolCreateInfo>()
    pool_info.s_type = VkStructureType.CommandPoolCreateInfo
    pool_info.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT
    pool_info.queue_family_index = graphics_family
    result = unsafe(ctx.fns.create_command_pool(device, &raw mut pool_info, null,
                                               &raw mut ctx.command_pool))
    if(result != VkResult.Success || ctx.command_pool == null) {
        var msg = texture_vk_message("vkCreateCommandPool failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.CommandFailed, msg.to_view(), &started)
        return out
    }
    var cmd_alloc = zeroed<VkCommandBufferAllocateInfo>()
    cmd_alloc.s_type = VkStructureType.CommandBufferAllocateInfo
    cmd_alloc.command_pool = ctx.command_pool
    cmd_alloc.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY
    cmd_alloc.command_buffer_count = 1u32
    result = unsafe(ctx.fns.allocate_command_buffers(device, &raw mut cmd_alloc,
                                                    &raw mut ctx.cmd))
    if(result != VkResult.Success || ctx.cmd == null) {
        var msg = texture_vk_message("vkAllocateCommandBuffers failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.CommandFailed, msg.to_view(), &started)
        return out
    }

    // Staging buffer: exact RGBA8 bytes, byte-swapped for a BGRA8 texture image
    // so sampling still returns the caller's logical RGBA.
    var buffer_info = zeroed<VkBufferCreateInfo>()
    buffer_info.s_type = VkStructureType.BufferCreateInfo
    buffer_info.size = logical_bytes as u64
    buffer_info.usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT
    buffer_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
    result = unsafe(ctx.fns.create_buffer(device, &raw mut buffer_info, null,
                                         &raw mut ctx.staging_buffer))
    if(result != VkResult.Success || ctx.staging_buffer == null) {
        var msg = texture_vk_message("vkCreateBuffer(staging) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.UploadFailed, msg.to_view(), &started)
        return out
    }
    var buffer_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.fns.get_buffer_memory_requirements(device, ctx.staging_buffer,
                                                    &raw mut buffer_req) }
    var staging_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
        VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
    if(staging_type < 0i32) {
        staging_type = vulkan_memory_type(&chosen_memory, buffer_req.memory_type_bits,
                                          VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
    }
    if(staging_type < 0i32) {
        texture_fail(&mut out, GpuTextureStatus.MemoryFailed,
                     "no HOST_VISIBLE memory type satisfies the staging buffer", &started)
        return out
    }
    var alloc_info = zeroed<VkMemoryAllocateInfo>()
    alloc_info.s_type = VkStructureType.MemoryAllocateInfo
    alloc_info.allocation_size = buffer_req.size
    alloc_info.memory_type_index = staging_type as u32
    result = unsafe(ctx.fns.allocate_memory(device, &raw mut alloc_info, null,
                                           &raw mut ctx.staging_memory))
    if(result != VkResult.Success || ctx.staging_memory == null) {
        var msg = texture_vk_message("vkAllocateMemory(staging) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.fns.bind_buffer_memory(device, ctx.staging_buffer,
                                              ctx.staging_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = texture_vk_message("vkBindBufferMemory(staging) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    var upload_started = std::chrono::Instant.now()
    var mapped : *mut void = null
    result = unsafe(ctx.fns.map_memory(device, ctx.staging_memory, 0u64,
                                       0xFFFFFFFFFFFFFFFFu64, 0u32, &raw mut mapped))
    if(result != VkResult.Success || mapped == null) {
        var msg = texture_vk_message("vkMapMemory(staging) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.UploadFailed, msg.to_view(), &started)
        return out
    }
    var upload_dst = mapped as *mut u8
    if(texture_format == VK_FORMAT_B8G8R8A8_UNORM) {
        var count = desc.width * desc.height
        var src = source.data()
        var j : u32 = 0u32
        while(j < count) {
            var k : u32 = j * 4u32
            unsafe {
                upload_dst[k] = src[k + 2u32]
                upload_dst[k + 1u32] = src[k + 1u32]
                upload_dst[k + 2u32] = src[k]
                upload_dst[k + 3u32] = src[k + 3u32]
            }
            j = j + 1u32
        }
    } else {
        unsafe {
            var copied = memcpy(upload_dst as *mut void, source.data() as *void,
                                logical_bytes as usize)
        }
    }
    unsafe { ctx.fns.unmap_memory(device, ctx.staging_memory) }
    out.upload_micros = texture_elapsed_micros(&upload_started)

    // Device-local sampled texture.
    var image_info = zeroed<VkImageCreateInfo>()
    image_info.s_type = VkStructureType.ImageCreateInfo
    image_info.image_type = VK_IMAGE_TYPE_2D
    image_info.format = texture_format
    image_info.extent.width = desc.width
    image_info.extent.height = desc.height
    image_info.extent.depth = 1u32
    image_info.mip_levels = 1u32
    image_info.array_layers = 1u32
    image_info.samples = VK_SAMPLE_COUNT_1_BIT
    image_info.tiling = VK_IMAGE_TILING_OPTIMAL
    image_info.usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT
    image_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
    image_info.initial_layout = VK_IMAGE_LAYOUT_UNDEFINED
    result = unsafe(ctx.fns.create_image(device, &raw mut image_info, null,
                                        &raw mut ctx.texture_image))
    if(result != VkResult.Success || ctx.texture_image == null) {
        var msg = texture_vk_message("vkCreateImage(texture) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.ImageFailed, msg.to_view(), &started)
        return out
    }
    var image_req = zeroed<VkMemoryRequirements>()
    unsafe { ctx.fns.get_image_memory_requirements(device, ctx.texture_image,
                                                   &raw mut image_req) }
    var texture_type = vulkan_memory_type(&chosen_memory, image_req.memory_type_bits,
                                          VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
    if(texture_type < 0i32) {
        texture_fail(&mut out, GpuTextureStatus.MemoryFailed,
                     "no DEVICE_LOCAL memory type satisfies the texture image", &started)
        return out
    }
    alloc_info = zeroed<VkMemoryAllocateInfo>()
    alloc_info.s_type = VkStructureType.MemoryAllocateInfo
    alloc_info.allocation_size = image_req.size
    alloc_info.memory_type_index = texture_type as u32
    result = unsafe(ctx.fns.allocate_memory(device, &raw mut alloc_info, null,
                                           &raw mut ctx.texture_memory))
    if(result != VkResult.Success || ctx.texture_memory == null) {
        var msg = texture_vk_message("vkAllocateMemory(texture) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    result = unsafe(ctx.fns.bind_image_memory(device, ctx.texture_image,
                                             ctx.texture_memory, 0u64))
    if(result != VkResult.Success) {
        var msg = texture_vk_message("vkBindImageMemory(texture) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.MemoryFailed, msg.to_view(), &started)
        return out
    }
    var view_info = zeroed<VkImageViewCreateInfo>()
    view_info.s_type = VkStructureType.ImageViewCreateInfo
    view_info.image = ctx.texture_image
    view_info.view_type = VK_IMAGE_VIEW_TYPE_2D
    view_info.format = texture_format
    view_info.components.r = VK_COMPONENT_SWIZZLE_IDENTITY
    view_info.components.g = VK_COMPONENT_SWIZZLE_IDENTITY
    view_info.components.b = VK_COMPONENT_SWIZZLE_IDENTITY
    view_info.components.a = VK_COMPONENT_SWIZZLE_IDENTITY
    view_info.subresource_range.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
    view_info.subresource_range.level_count = 1u32
    view_info.subresource_range.layer_count = 1u32
    result = unsafe(ctx.fns.create_image_view(device, &raw mut view_info, null,
                                             &raw mut ctx.texture_view))
    if(result != VkResult.Success || ctx.texture_view == null) {
        var msg = texture_vk_message("vkCreateImageView(texture) failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.ImageFailed, msg.to_view(), &started)
        return out
    }

    // Nearest + clamp: `texture()` lands on exact texels for a 1:1 target and
    // cannot blend or wrap at the edges.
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
        var msg = texture_vk_message("vkCreateSampler failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.SamplerFailed, msg.to_view(), &started)
        return out
    }
    if(desc.inject_bad_sampler) {
        texture_fail(&mut out, GpuTextureStatus.SamplerFailed,
                     "injected invalid sampler was unexpectedly accepted by the driver", &started)
        return out
    }

    // Combined-image-sampler descriptor set.
    var descriptor_binding = zeroed<VkDescriptorSetLayoutBinding>()
    descriptor_binding.binding = 0u32
    descriptor_binding.descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    if(desc.inject_bad_descriptor) {
        descriptor_binding.descriptor_type = 0xFFFFFFFFu32
    }
    descriptor_binding.descriptor_count = 1u32
    descriptor_binding.stage_flags = VK_SHADER_STAGE_FRAGMENT_BIT
    var descriptor_layout_info = zeroed<VkDescriptorSetLayoutCreateInfo>()
    descriptor_layout_info.s_type = VkStructureType.DescriptorSetLayoutCreateInfo
    descriptor_layout_info.binding_count = 1u32
    descriptor_layout_info.p_bindings = &raw mut descriptor_binding
    result = unsafe(ctx.fns.create_descriptor_set_layout(device, &raw mut descriptor_layout_info,
                                                        null, &raw mut ctx.descriptor_layout))
    if(result != VkResult.Success || ctx.descriptor_layout == null) {
        var msg = texture_vk_message("vkCreateDescriptorSetLayout failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.DescriptorFailed, msg.to_view(), &started)
        return out
    }
    if(desc.inject_bad_descriptor) {
        texture_fail(&mut out, GpuTextureStatus.DescriptorFailed,
                     "injected invalid descriptor was unexpectedly accepted by the driver", &started)
        return out
    }
    var descriptor_pool_size = zeroed<VkDescriptorPoolSize>()
    descriptor_pool_size.type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    descriptor_pool_size.descriptor_count = 1u32
    var descriptor_pool_info = zeroed<VkDescriptorPoolCreateInfo>()
    descriptor_pool_info.s_type = VkStructureType.DescriptorPoolCreateInfo
    descriptor_pool_info.max_sets = 1u32
    descriptor_pool_info.pool_size_count = 1u32
    descriptor_pool_info.p_pool_sizes = &raw mut descriptor_pool_size
    result = unsafe(ctx.fns.create_descriptor_pool(device, &raw mut descriptor_pool_info, null,
                                                  &raw mut ctx.descriptor_pool))
    if(result != VkResult.Success || ctx.descriptor_pool == null) {
        var msg = texture_vk_message("vkCreateDescriptorPool failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.DescriptorFailed, msg.to_view(), &started)
        return out
    }
    var descriptor_alloc = zeroed<VkDescriptorSetAllocateInfo>()
    descriptor_alloc.s_type = VkStructureType.DescriptorSetAllocateInfo
    descriptor_alloc.descriptor_pool = ctx.descriptor_pool
    descriptor_alloc.descriptor_set_count = 1u32
    descriptor_alloc.p_set_layouts = &raw mut ctx.descriptor_layout
    result = unsafe(ctx.fns.allocate_descriptor_sets(device, &raw mut descriptor_alloc,
                                                     &raw mut ctx.descriptor_set))
    if(result != VkResult.Success || ctx.descriptor_set == null) {
        var msg = texture_vk_message("vkAllocateDescriptorSets failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.DescriptorFailed, msg.to_view(), &started)
        return out
    }
    var descriptor_image = zeroed<VkDescriptorImageInfo>()
    descriptor_image.sampler = ctx.sampler
    descriptor_image.image_view = ctx.texture_view
    descriptor_image.image_layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
    var descriptor_write = zeroed<VkWriteDescriptorSet>()
    descriptor_write.s_type = VkStructureType.WriteDescriptorSet
    descriptor_write.dst_set = ctx.descriptor_set
    descriptor_write.dst_binding = 0u32
    descriptor_write.descriptor_count = 1u32
    descriptor_write.descriptor_type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    descriptor_write.p_image_info = &raw mut descriptor_image
    unsafe { ctx.fns.update_descriptor_sets(device, 1u32, &raw mut descriptor_write, 0u32, null) }

    // Shader modules + textured pipeline.
    var bad_spirv_word : u32 = 0xdeadbeefu32
    var sm_info = zeroed<VkShaderModuleCreateInfo>()
    sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
    sm_info.code_size = SPIRV_TEXTURED_VERT_BYTES as usize
    sm_info.p_code = &raw SPIRV_TEXTURED_VERT_WORDS[0]
    if(desc.inject_bad_shader) {
        sm_info.code_size = 4u
        sm_info.p_code = &raw mut bad_spirv_word
    }
    result = unsafe(ctx.fns.create_shader_module(device, &raw mut sm_info, null,
                                                &raw mut ctx.vert_module))
    if(result != VkResult.Success || ctx.vert_module == null) {
        var msg = texture_vk_message("vkCreateShaderModule(textured vertex) rejected the SPIR-V",
                                     result as i32)
        texture_fail(&mut out, GpuTextureStatus.ShaderModuleFailed, msg.to_view(), &started)
        return out
    }
    if(desc.inject_bad_shader) {
        texture_fail(&mut out, GpuTextureStatus.ShaderInvalid,
                     "injected invalid SPIR-V was unexpectedly accepted by the driver", &started)
        return out
    }
    sm_info = zeroed<VkShaderModuleCreateInfo>()
    sm_info.s_type = VkStructureType.ShaderModuleCreateInfo
    sm_info.code_size = SPIRV_TEXTURED_FRAG_BYTES as usize
    sm_info.p_code = &raw SPIRV_TEXTURED_FRAG_WORDS[0]
    result = unsafe(ctx.fns.create_shader_module(device, &raw mut sm_info, null,
                                                &raw mut ctx.frag_module))
    if(result != VkResult.Success || ctx.frag_module == null) {
        var msg = texture_vk_message("vkCreateShaderModule(textured fragment) rejected the SPIR-V",
                                     result as i32)
        texture_fail(&mut out, GpuTextureStatus.ShaderModuleFailed, msg.to_view(), &started)
        return out
    }

    // Pipeline layout with the texture descriptor set.
    var pipeline_layout_info = zeroed<VkPipelineLayoutCreateInfo>()
    pipeline_layout_info.s_type = VkStructureType.PipelineLayoutCreateInfo
    pipeline_layout_info.set_layout_count = 1u32
    pipeline_layout_info.p_set_layouts = &raw mut ctx.descriptor_layout as *void
    result = unsafe(ctx.fns.create_pipeline_layout(device, &raw mut pipeline_layout_info, null,
                                                   &raw mut ctx.pipeline_layout))
    if(result != VkResult.Success || ctx.pipeline_layout == null) {
        var msg = texture_vk_message("vkCreatePipelineLayout failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.PipelineLayoutFailed, msg.to_view(), &started)
        return out
    }

    // Render pass for the target format.
    {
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
            var msg = texture_vk_message("vkCreateRenderPass failed for the texture target",
                                         result as i32)
            texture_fail(&mut out, GpuTextureStatus.RenderPassFailed, msg.to_view(), &started)
            return out
        }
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
    var vertex_input = zeroed<VkPipelineVertexInputStateCreateInfo>()
    vertex_input.s_type = VkStructureType.PipelineVertexInputStateCreateInfo
    var input_assembly = zeroed<VkPipelineInputAssemblyStateCreateInfo>()
    input_assembly.s_type = VkStructureType.PipelineInputAssemblyStateCreateInfo
    input_assembly.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
    if(desc.inject_bad_pipeline) { input_assembly.topology = 0xFFFFFFFFu32 }
    var viewport = zeroed<VkViewport>()
    viewport.x = 0.0f
    viewport.y = 0.0f
    viewport.width = extent_width as float
    viewport.height = extent_height as float
    viewport.min_depth = 0.0f
    viewport.max_depth = 1.0f
    var scissor = zeroed<VkRect2D>()
    scissor.offset.x = 0i32
    scissor.offset.y = 0i32
    scissor.extent.width = extent_width
    scissor.extent.height = extent_height
    var viewport_state = zeroed<VkPipelineViewportStateCreateInfo>()
    viewport_state.s_type = VkStructureType.PipelineViewportStateCreateInfo
    viewport_state.viewport_count = 1u32
    viewport_state.p_viewports = &raw mut viewport
    viewport_state.scissor_count = 1u32
    viewport_state.p_scissors = &raw mut scissor
    // Viewport/scissor are dynamic so a swapchain resize/OUT_OF_DATE
    // recreation can render at the new extent without rebuilding the pipeline.
    var dyn_states = zeroed<[2]u32>()
    dyn_states[0] = VK_DYNAMIC_STATE_VIEWPORT
    dyn_states[1] = VK_DYNAMIC_STATE_SCISSOR
    var dyn_info = zeroed<VkPipelineDynamicStateCreateInfo>()
    dyn_info.s_type = VkStructureType.PipelineDynamicStateCreateInfo
    dyn_info.dynamic_state_count = 2u32
    dyn_info.p_dynamic_states = &raw mut dyn_states[0]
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
    pipeline_info.p_dynamic_state = &raw mut dyn_info as *void
    pipeline_info.layout = ctx.pipeline_layout
    pipeline_info.render_pass = ctx.render_pass
    pipeline_info.subpass = 0u32
    pipeline_info.base_pipeline_index = -1i32
    result = unsafe(ctx.fns.create_graphics_pipelines(device, null, 1u32,
                                                      &raw mut pipeline_info, null,
                                                      &raw mut ctx.pipeline))
    if(result != VkResult.Success || ctx.pipeline == null) {
        var msg = texture_vk_message("vkCreateGraphicsPipelines failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.PipelineFailed, msg.to_view(), &started)
        return out
    }
    if(desc.inject_bad_pipeline) {
        texture_fail(&mut out, GpuTextureStatus.PipelineFailed,
                     "injected invalid pipeline was unexpectedly accepted by the driver", &started)
        return out
    }

    // Target image/view/framebuffer (offscreen) or swapchain views/framebuffers.
    if(wants_surface) {
        var k : u32 = 0u32
        while(k < ctx.image_count) {
            var swap_view_info = zeroed<VkImageViewCreateInfo>()
            swap_view_info.s_type = VkStructureType.ImageViewCreateInfo
            swap_view_info.image = ctx.swapchain_images[k as usize]
            swap_view_info.view_type = VK_IMAGE_VIEW_TYPE_2D
            swap_view_info.format = image_format
            swap_view_info.components.r = VK_COMPONENT_SWIZZLE_IDENTITY
            swap_view_info.components.g = VK_COMPONENT_SWIZZLE_IDENTITY
            swap_view_info.components.b = VK_COMPONENT_SWIZZLE_IDENTITY
            swap_view_info.components.a = VK_COMPONENT_SWIZZLE_IDENTITY
            swap_view_info.subresource_range.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
            swap_view_info.subresource_range.level_count = 1u32
            swap_view_info.subresource_range.layer_count = 1u32
            result = unsafe(ctx.fns.create_image_view(device, &raw mut swap_view_info, null,
                                                      &raw mut ctx.swapchain_views[k as usize]))
            if(result != VkResult.Success || ctx.swapchain_views[k as usize] == null) {
                var msg = texture_vk_message("vkCreateImageView(swapchain) failed", result as i32)
                texture_fail(&mut out, GpuTextureStatus.ImageFailed, msg.to_view(), &started)
                return out
            }
            var fb_info = zeroed<VkFramebufferCreateInfo>()
            fb_info.s_type = VkStructureType.FramebufferCreateInfo
            fb_info.render_pass = ctx.render_pass
            fb_info.attachment_count = 1u32
            fb_info.p_attachments = &raw mut ctx.swapchain_views[k as usize]
            fb_info.width = extent_width
            fb_info.height = extent_height
            fb_info.layers = 1u32
            result = unsafe(ctx.fns.create_framebuffer(device, &raw mut fb_info, null,
                                        &raw mut ctx.swapchain_framebuffers[k as usize]))
            if(result != VkResult.Success || ctx.swapchain_framebuffers[k as usize] == null) {
                var msg = texture_vk_message("vkCreateFramebuffer(swapchain) failed", result as i32)
                texture_fail(&mut out, GpuTextureStatus.FramebufferFailed, msg.to_view(), &started)
                return out
            }
            k = k + 1u32
        }
    } else {
        image_info = zeroed<VkImageCreateInfo>()
        image_info.s_type = VkStructureType.ImageCreateInfo
        image_info.image_type = VK_IMAGE_TYPE_2D
        image_info.format = image_format
        image_info.extent.width = extent_width
        image_info.extent.height = extent_height
        image_info.extent.depth = 1u32
        image_info.mip_levels = 1u32
        image_info.array_layers = 1u32
        image_info.samples = VK_SAMPLE_COUNT_1_BIT
        image_info.tiling = VK_IMAGE_TILING_OPTIMAL
        image_info.usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT
        image_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        image_info.initial_layout = VK_IMAGE_LAYOUT_UNDEFINED
        result = unsafe(ctx.fns.create_image(device, &raw mut image_info, null,
                                            &raw mut ctx.target_image))
        if(result != VkResult.Success || ctx.target_image == null) {
            var msg = texture_vk_message("vkCreateImage(target) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.ImageFailed, msg.to_view(), &started)
            return out
        }
        var target_req = zeroed<VkMemoryRequirements>()
        unsafe { ctx.fns.get_image_memory_requirements(device, ctx.target_image,
                                                       &raw mut target_req) }
        var target_type = vulkan_memory_type(&chosen_memory, target_req.memory_type_bits,
                                             VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
        if(target_type < 0i32) {
            texture_fail(&mut out, GpuTextureStatus.MemoryFailed,
                         "no DEVICE_LOCAL memory type satisfies the target image", &started)
            return out
        }
        var target_alloc = zeroed<VkMemoryAllocateInfo>()
        target_alloc.s_type = VkStructureType.MemoryAllocateInfo
        target_alloc.allocation_size = target_req.size
        target_alloc.memory_type_index = target_type as u32
        result = unsafe(ctx.fns.allocate_memory(device, &raw mut target_alloc, null,
                                               &raw mut ctx.target_memory))
        if(result != VkResult.Success || ctx.target_memory == null) {
            var msg = texture_vk_message("vkAllocateMemory(target) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
        result = unsafe(ctx.fns.bind_image_memory(device, ctx.target_image,
                                                 ctx.target_memory, 0u64))
        if(result != VkResult.Success) {
            var msg = texture_vk_message("vkBindImageMemory(target) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
        var target_view_info = zeroed<VkImageViewCreateInfo>()
        target_view_info.s_type = VkStructureType.ImageViewCreateInfo
        target_view_info.image = ctx.target_image
        target_view_info.view_type = VK_IMAGE_VIEW_TYPE_2D
        target_view_info.format = image_format
        target_view_info.components.r = VK_COMPONENT_SWIZZLE_IDENTITY
        target_view_info.components.g = VK_COMPONENT_SWIZZLE_IDENTITY
        target_view_info.components.b = VK_COMPONENT_SWIZZLE_IDENTITY
        target_view_info.components.a = VK_COMPONENT_SWIZZLE_IDENTITY
        target_view_info.subresource_range.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
        target_view_info.subresource_range.level_count = 1u32
        target_view_info.subresource_range.layer_count = 1u32
        result = unsafe(ctx.fns.create_image_view(device, &raw mut target_view_info, null,
                                                 &raw mut ctx.target_view))
        if(result != VkResult.Success || ctx.target_view == null) {
            var msg = texture_vk_message("vkCreateImageView(target) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.ImageFailed, msg.to_view(), &started)
            return out
        }
        var fb_info = zeroed<VkFramebufferCreateInfo>()
        fb_info.s_type = VkStructureType.FramebufferCreateInfo
        fb_info.render_pass = ctx.render_pass
        fb_info.attachment_count = 1u32
        fb_info.p_attachments = &raw mut ctx.target_view
        fb_info.width = extent_width
        fb_info.height = extent_height
        fb_info.layers = 1u32
        result = unsafe(ctx.fns.create_framebuffer(device, &raw mut fb_info, null,
                                                  &raw mut ctx.target_framebuffer))
        if(result != VkResult.Success || ctx.target_framebuffer == null) {
            var msg = texture_vk_message("vkCreateFramebuffer(target) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.FramebufferFailed, msg.to_view(), &started)
            return out
        }
    }

    // Readback buffer sized to the actual target extent.
    if(readback_available) {
        var readback_info = zeroed<VkBufferCreateInfo>()
        readback_info.s_type = VkStructureType.BufferCreateInfo
        readback_info.size = actual_bytes as u64
        readback_info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT
        readback_info.sharing_mode = VK_SHARING_MODE_EXCLUSIVE
        result = unsafe(ctx.fns.create_buffer(device, &raw mut readback_info, null,
                                             &raw mut ctx.readback_buffer))
        if(result != VkResult.Success || ctx.readback_buffer == null) {
            var msg = texture_vk_message("vkCreateBuffer(readback) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
        var readback_req = zeroed<VkMemoryRequirements>()
        unsafe { ctx.fns.get_buffer_memory_requirements(device, ctx.readback_buffer,
                                                        &raw mut readback_req) }
        var readback_type = vulkan_memory_type(&chosen_memory, readback_req.memory_type_bits,
            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
        if(readback_type < 0i32) {
            readback_type = vulkan_memory_type(&chosen_memory, readback_req.memory_type_bits,
                                               VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
        }
        if(readback_type < 0i32) {
            texture_fail(&mut out, GpuTextureStatus.MemoryFailed,
                         "no HOST_VISIBLE memory type satisfies the readback buffer", &started)
            return out
        }
        var readback_alloc = zeroed<VkMemoryAllocateInfo>()
        readback_alloc.s_type = VkStructureType.MemoryAllocateInfo
        readback_alloc.allocation_size = readback_req.size
        readback_alloc.memory_type_index = readback_type as u32
        result = unsafe(ctx.fns.allocate_memory(device, &raw mut readback_alloc, null,
                                               &raw mut ctx.readback_memory))
        if(result != VkResult.Success || ctx.readback_memory == null) {
            var msg = texture_vk_message("vkAllocateMemory(readback) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
        result = unsafe(ctx.fns.bind_buffer_memory(device, ctx.readback_buffer,
                                                  ctx.readback_memory, 0u64))
        if(result != VkResult.Success) {
            var msg = texture_vk_message("vkBindBufferMemory(readback) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.MemoryFailed, msg.to_view(), &started)
            return out
        }
    }

    var semaphore_info = zeroed<VkSemaphoreCreateInfo>()
    semaphore_info.s_type = VkStructureType.SemaphoreCreateInfo
    if(wants_surface) {
        result = unsafe(ctx.fns.create_semaphore(device, &raw mut semaphore_info, null,
                                                &raw mut ctx.image_available))
        if(result != VkResult.Success || ctx.image_available == 0u64) {
            var msg = texture_vk_message("vkCreateSemaphore(image available) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.SwapchainFailed, msg.to_view(), &started)
            return out
        }
        result = unsafe(ctx.fns.create_semaphore(device, &raw mut semaphore_info, null,
                                                &raw mut ctx.render_finished))
        if(result != VkResult.Success || ctx.render_finished == 0u64) {
            var msg = texture_vk_message("vkCreateSemaphore(render finished) failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.SwapchainFailed, msg.to_view(), &started)
            return out
        }
    }
    var fence_info = zeroed<VkFenceCreateInfo>()
    fence_info.s_type = VkStructureType.FenceCreateInfo
    result = unsafe(ctx.fns.create_fence(device, &raw mut fence_info, null,
                                        &raw mut ctx.fence))
    if(result != VkResult.Success || ctx.fence == null) {
        var msg = texture_vk_message("vkCreateFence failed", result as i32)
        texture_fail(&mut out, GpuTextureStatus.FenceFailed, msg.to_view(), &started)
        return out
    }

    ctx.physical = chosen
    ctx.get_surface_caps = surface_caps_raw as PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
    ctx.memory_properties = chosen_memory
    ctx.image_format = image_format
    ctx.color_space = color_space
    ctx.present_mode = chosen_present_mode
    ctx.composite_alpha = composite_alpha
    ctx.current_transform = current_transform
    ctx.graphics_family = graphics_family
    ctx.present_family = present_family
    ctx.extent_width = extent_width
    ctx.extent_height = extent_height
    ctx.swapchain_usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
    if(readback_available) {
        ctx.swapchain_usage = ctx.swapchain_usage | VK_IMAGE_USAGE_TRANSFER_SRC_BIT
    }
    ctx.readback_available = readback_available
    ctx.readback_bytes = actual_bytes

    var target_layout : u32 = VK_IMAGE_LAYOUT_UNDEFINED
    var draw_started = std::chrono::Instant.now()
    out.init_micros = texture_elapsed_micros(&started)

    const TEXTURE_MAX_RECREATIONS : u32 = 8u32
    var recreations : u32 = 0u32
    var injected_ood : u32 = 0u32
    var frame : u32 = 0u32
    while(frame < desc.frames) {
        var image_index : u32 = 0u32
        var frame_image : *mut void = null
        var frame_framebuffer : *mut void = null
        var frame_layout : u32 = target_layout
        if(wants_surface) {
            var acquire_result = unsafe(ctx.fns.acquire_next_image(device, ctx.swapchain,
                                                       VK_ACQUIRE_TIMEOUT_NS,
                                                       ctx.image_available, null,
                                                       &raw mut image_index))
            if(inject.acquire_lost) {
                acquire_result = VkResult.ErrorDeviceLost
            } else if(inject.acquire_oom) {
                acquire_result = VkResult.ErrorOutOfDeviceMemory
            } else if(injected_ood < (desc.inject_out_of_date_count as u32)) {
                injected_ood = injected_ood + 1u32
                acquire_result = VkResult.ErrorOutOfDate
            }
            result = acquire_result
            if(result == VkResult.ErrorOutOfDate) {
                out.out_of_date_count = out.out_of_date_count + 1u32
                if(recreations >= TEXTURE_MAX_RECREATIONS) {
                    var msg = texture_vk_message("vkAcquireNextImageKHR reported persistent OUT_OF_DATE",
                                                 result as i32)
                    texture_fail(&mut out, GpuTextureStatus.SwapchainFailed, msg.to_view(), &started)
                    return out
                }
                unsafe { var idle = ctx.fns.device_wait_idle(device) }
                var rec_msg = string()
                var rec_status = texture_recreate_swapchain(&mut ctx, &mut rec_msg)
                if(rec_status != GpuTextureStatus.Ok) {
                    texture_fail(&mut out, rec_status, rec_msg.to_view(), &started)
                    return out
                }
                recreations = recreations + 1u32
                out.recreated_count = recreations
                out.image_count = ctx.image_count
                out.width = ctx.extent_width
                out.height = ctx.extent_height
                out.bytes = ctx.readback_bytes
                if(readback_available) {
                    out.pixels.resize(ctx.readback_bytes as usize)
                }
                continue
            }
            if(vulkan_result_is_device_lost(result)) {
                var msg = texture_vk_message("vkAcquireNextImageKHR reported VK_ERROR_DEVICE_LOST",
                                             result as i32)
                texture_fail(&mut out, GpuTextureStatus.DeviceLost, msg.to_view(), &started)
                return out
            }
            if(vulkan_result_is_out_of_memory(result)) {
                var msg = texture_vk_message("vkAcquireNextImageKHR reported out-of-memory",
                                             result as i32)
                texture_fail(&mut out, GpuTextureStatus.OutOfMemory, msg.to_view(), &started)
                return out
            }
            if(result != VkResult.Success && result != VkResult.Suboptimal) {
                var msg = texture_vk_message("vkAcquireNextImageKHR failed", result as i32)
                texture_fail(&mut out, GpuTextureStatus.AcquireFailed, msg.to_view(), &started)
                return out
            }
            if(image_index >= ctx.image_count) {
                texture_fail(&mut out, GpuTextureStatus.AcquireFailed,
                             "vkAcquireNextImageKHR returned an out-of-range image index", &started)
                return out
            }
            frame_image = ctx.swapchain_images[image_index as usize]
            frame_framebuffer = ctx.swapchain_framebuffers[image_index as usize]
            frame_layout = ctx.swapchain_layouts[image_index as usize]
            out.acquired_index = image_index
            out.frames_acquired = out.frames_acquired + 1u32
        } else {
            frame_image = ctx.target_image
            frame_framebuffer = ctx.target_framebuffer
        }

        var begin_info = zeroed<VkCommandBufferBeginInfo>()
        begin_info.s_type = VkStructureType.CommandBufferBeginInfo
        begin_info.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
        result = unsafe(ctx.fns.begin_command_buffer(ctx.cmd, &raw mut begin_info))
        if(result != VkResult.Success) {
            var msg = texture_vk_message("vkBeginCommandBuffer failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.CommandFailed, msg.to_view(), &started)
            return out
        }

        if(frame == 0u32) {
            texture_image_barrier(&ctx, ctx.cmd, ctx.texture_image,
                                  VK_IMAGE_LAYOUT_UNDEFINED,
                                  VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                  VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                                  VK_PIPELINE_STAGE_TRANSFER_BIT,
                                  0u32, VK_ACCESS_TRANSFER_WRITE_BIT)
            var upload_region = zeroed<VkBufferImageCopy>()
            upload_region.image_subresource.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
            upload_region.image_subresource.layer_count = 1u32
            upload_region.image_extent.width = desc.width
            upload_region.image_extent.height = desc.height
            upload_region.image_extent.depth = 1u32
            unsafe {
                ctx.fns.cmd_copy_buffer_to_image(ctx.cmd, ctx.staging_buffer,
                                                 ctx.texture_image,
                                                 VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                                 1u32, &raw mut upload_region)
            }
            texture_image_barrier(&ctx, ctx.cmd, ctx.texture_image,
                                  VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                  VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                                  VK_PIPELINE_STAGE_TRANSFER_BIT,
                                  VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                                  VK_ACCESS_TRANSFER_WRITE_BIT,
                                  VK_ACCESS_SHADER_READ_BIT)
        }

        texture_image_barrier(&ctx, ctx.cmd, frame_image, frame_layout,
                              VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                              VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                              VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                              0u32, VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT)

        var clear_value = zeroed<VkClearValue>()
        var pass_begin = zeroed<VkRenderPassBeginInfo>()
        pass_begin.s_type = VkStructureType.RenderPassBeginInfo
        pass_begin.render_pass = ctx.render_pass
        pass_begin.framebuffer = frame_framebuffer
        pass_begin.render_area.extent.width = ctx.extent_width
        pass_begin.render_area.extent.height = ctx.extent_height
        pass_begin.clear_value_count = 1u32
        pass_begin.p_clear_values = &raw mut clear_value
        var draw_vp = zeroed<VkViewport>()
        draw_vp.x = 0.0f
        draw_vp.y = 0.0f
        draw_vp.width = ctx.extent_width as float
        draw_vp.height = ctx.extent_height as float
        draw_vp.min_depth = 0.0f
        draw_vp.max_depth = 1.0f
        var draw_sc = zeroed<VkRect2D>()
        draw_sc.offset.x = 0i32
        draw_sc.offset.y = 0i32
        draw_sc.extent.width = ctx.extent_width
        draw_sc.extent.height = ctx.extent_height
        unsafe {
            ctx.fns.cmd_begin_render_pass(ctx.cmd, &raw mut pass_begin,
                                          VK_SUBPASS_CONTENTS_INLINE)
            ctx.fns.cmd_set_viewport(ctx.cmd, 0u32, 1u32, &raw mut draw_vp)
            ctx.fns.cmd_set_scissor(ctx.cmd, 0u32, 1u32, &raw mut draw_sc)
            ctx.fns.cmd_bind_pipeline(ctx.cmd, VK_PIPELINE_BIND_POINT_GRAPHICS,
                                      ctx.pipeline)
            ctx.fns.cmd_bind_descriptor_sets(ctx.cmd, VK_PIPELINE_BIND_POINT_GRAPHICS,
                                             ctx.pipeline_layout, 0u32, 1u32,
                                             &raw mut ctx.descriptor_set, 0u32, null)
        }
        if(desc.inject_bad_draw) {
            out.vertices_per_draw = 0u32
        } else {
            unsafe { ctx.fns.cmd_draw(ctx.cmd, 3u32, 1u32, 0u32, 0u32) }
            out.draw_calls = out.draw_calls + 1u32
            out.vertices_per_draw = 3u32
        }
        unsafe { ctx.fns.cmd_end_render_pass(ctx.cmd) }

        if(desc.inject_bad_draw) {
            unsafe { var ended = ctx.fns.end_command_buffer(ctx.cmd) }
            texture_fail(&mut out, GpuTextureStatus.DrawFailed,
                         "injected draw did not record any vertices", &started)
            return out
        }

        if(readback_available) {
            texture_image_barrier(&ctx, ctx.cmd, frame_image,
                                  VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                                  VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                  VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                                  VK_PIPELINE_STAGE_TRANSFER_BIT,
                                  VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
                                  VK_ACCESS_TRANSFER_READ_BIT)
            var readback_region = zeroed<VkBufferImageCopy>()
            readback_region.image_subresource.aspect_mask = VK_IMAGE_ASPECT_COLOR_BIT
            readback_region.image_subresource.layer_count = 1u32
            readback_region.image_extent.width = ctx.extent_width
            readback_region.image_extent.height = ctx.extent_height
            readback_region.image_extent.depth = 1u32
            unsafe {
                ctx.fns.cmd_copy_image_to_buffer(ctx.cmd, frame_image,
                                                 VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                                 ctx.readback_buffer, 1u32,
                                                 &raw mut readback_region)
            }
            if(wants_surface) {
                texture_image_barrier(&ctx, ctx.cmd, frame_image,
                                      VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                      VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                                      VK_PIPELINE_STAGE_TRANSFER_BIT,
                                      VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                                      VK_ACCESS_TRANSFER_READ_BIT, 0u32)
                frame_layout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
            } else {
                frame_layout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
            }
        } else {
            texture_image_barrier(&ctx, ctx.cmd, frame_image,
                                  VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                                  VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                                  VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                                  VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                                  VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, 0u32)
            frame_layout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
        }

        result = unsafe(ctx.fns.end_command_buffer(ctx.cmd))
        if(result != VkResult.Success) {
            var msg = texture_vk_message("vkEndCommandBuffer failed", result as i32)
            texture_fail(&mut out, GpuTextureStatus.CommandFailed, msg.to_view(), &started)
            return out
        }

        unsafe { var reset = ctx.fns.reset_fences(device, 1u32, &raw mut ctx.fence) }
        var wait_stage : VkPipelineStageFlags = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT
        var submit = zeroed<VkSubmitInfo>()
        submit.s_type = VkStructureType.SubmitInfo
        if(wants_surface) {
            submit.wait_semaphore_count = 1u32
            submit.p_wait_semaphores = &raw mut ctx.image_available as *void
            submit.p_wait_dst_stage_mask = &raw mut wait_stage
        }
        submit.command_buffer_count = 1u32
        submit.p_command_buffers = &raw mut ctx.cmd
        if(wants_surface) {
            submit.signal_semaphore_count = 1u32
            submit.p_signal_semaphores = &raw mut ctx.render_finished as *void
        }
        result = unsafe(ctx.fns.queue_submit(graphics_queue, 1u32, &raw mut submit, ctx.fence))
        if(result != VkResult.Success) {
            if(vulkan_result_is_device_lost(result)) {
                var msg = texture_vk_message("vkQueueSubmit reported VK_ERROR_DEVICE_LOST", result as i32)
                texture_fail(&mut out, GpuTextureStatus.DeviceLost, msg.to_view(), &started)
            } else if(vulkan_result_is_out_of_memory(result)) {
                var msg = texture_vk_message("vkQueueSubmit reported out-of-memory", result as i32)
                texture_fail(&mut out, GpuTextureStatus.OutOfMemory, msg.to_view(), &started)
            } else {
                var msg = texture_vk_message("vkQueueSubmit failed", result as i32)
                texture_fail(&mut out, GpuTextureStatus.SubmitFailed, msg.to_view(), &started)
            }
            return out
        }
        result = unsafe(ctx.fns.wait_for_fences(device, 1u32, &raw mut ctx.fence,
                                                VK_TRUE, VK_FENCE_TIMEOUT_NS))
        if(result != VkResult.Success) {
            unsafe { var idled = ctx.fns.device_wait_idle(device) }
            if(vulkan_result_is_device_lost(result)) {
                var msg = texture_vk_message("vkWaitForFences reported VK_ERROR_DEVICE_LOST", result as i32)
                texture_fail(&mut out, GpuTextureStatus.DeviceLost, msg.to_view(), &started)
            } else if(vulkan_result_is_out_of_memory(result)) {
                var msg = texture_vk_message("vkWaitForFences reported out-of-memory", result as i32)
                texture_fail(&mut out, GpuTextureStatus.OutOfMemory, msg.to_view(), &started)
            } else {
                var msg = texture_vk_message("vkWaitForFences failed or timed out (5s)", result as i32)
                texture_fail(&mut out, GpuTextureStatus.FenceFailed, msg.to_view(), &started)
            }
            return out
        }
        if(wants_surface) {
            ctx.swapchain_layouts[image_index as usize] = frame_layout
        } else {
            target_layout = frame_layout
        }

        if(readback_available) {
            var readback_started = std::chrono::Instant.now()
            var readback_mapped : *mut void = null
            result = unsafe(ctx.fns.map_memory(device, ctx.readback_memory, 0u64,
                                               0xFFFFFFFFFFFFFFFFu64, 0u32,
                                               &raw mut readback_mapped))
            if(result != VkResult.Success || readback_mapped == null) {
                var msg = texture_vk_message("vkMapMemory(readback) failed", result as i32)
                texture_fail(&mut out, GpuTextureStatus.ReadbackFailed, msg.to_view(), &started)
                return out
            }
            ctx.mapped = readback_mapped
            ctx.mapped_memory = ctx.readback_memory
            var range = zeroed<VkMappedMemoryRange>()
            range.s_type = VkStructureType.MappedMemoryRange
            range.memory = ctx.readback_memory
            range.size = 0xFFFFFFFFFFFFFFFFu64
            result = unsafe(ctx.fns.invalidate_mapped_memory_ranges(device, 1u32,
                                                                   &raw mut range))
            if(result != VkResult.Success) {
                var msg = texture_vk_message("vkInvalidateMappedMemoryRanges failed", result as i32)
                texture_fail(&mut out, GpuTextureStatus.ReadbackFailed, msg.to_view(), &started)
                return out
            }
            var dst = out.pixels.data() as *mut u8
            var src = readback_mapped as *u8
            if(texture_format_is_bgra(image_format)) {
                var count = ctx.extent_width * ctx.extent_height
                var j : u32 = 0u32
                while(j < count) {
                    var k : u32 = j * 4u32
                    unsafe {
                        dst[k] = src[k + 2u32]
                        dst[k + 1u32] = src[k + 1u32]
                        dst[k + 2u32] = src[k]
                        dst[k + 3u32] = src[k + 3u32]
                    }
                    j = j + 1u32
                }
            } else {
                unsafe {
                    var copied_readback = memcpy(dst as *mut void, src as *void,
                                                 ctx.readback_bytes as usize)
                }
            }
            unsafe { ctx.fns.unmap_memory(device, ctx.readback_memory) }
            ctx.mapped = null
            ctx.mapped_memory = null
            out.readback_micros = texture_elapsed_micros(&readback_started)
        }

        if(wants_surface) {
            if(desc.inject_no_present) {
                texture_fail(&mut out, GpuTextureStatus.PresentUnsupported,
                    "present was injected off; the frame was rendered but not presented", &started)
                return out
            }
            var present_info = zeroed<VkPresentInfoKHR>()
            present_info.s_type = VkStructureType.PresentInfoKhr
            present_info.wait_semaphore_count = 1u32
            present_info.p_wait_semaphores = &raw mut ctx.render_finished
            present_info.swapchain_count = 1u32
            present_info.p_swapchains = &raw mut ctx.swapchain
            present_info.p_image_indices = &raw mut image_index
            var present_result : i32 = 0i32
            present_info.p_results = &raw mut present_result
            var present_started = std::chrono::Instant.now()
            result = unsafe(ctx.fns.queue_present(present_queue, &raw mut present_info))
            if(inject.present_lost) { result = VkResult.ErrorDeviceLost }
            else if(inject.present_oom) { result = VkResult.ErrorOutOfDeviceMemory }
            out.present_micros = texture_elapsed_micros(&present_started)
            out.last_present_result = present_result
            if(result != VkResult.Success && present_result == 0i32) {
                out.last_present_result = result as i32
            }
            if(result == VkResult.ErrorOutOfDate ||
               present_result == (VkResult.ErrorOutOfDate as i32)) {
                out.out_of_date_count = out.out_of_date_count + 1u32
                if(recreations >= TEXTURE_MAX_RECREATIONS) {
                    var msg = texture_vk_message("vkQueuePresentKHR reported persistent OUT_OF_DATE",
                                                 result as i32)
                    texture_fail(&mut out, GpuTextureStatus.SwapchainFailed, msg.to_view(), &started)
                    return out
                }
                unsafe { var idle = ctx.fns.device_wait_idle(device) }
                var rec_msg = string()
                var rec_status = texture_recreate_swapchain(&mut ctx, &mut rec_msg)
                if(rec_status != GpuTextureStatus.Ok) {
                    texture_fail(&mut out, rec_status, rec_msg.to_view(), &started)
                    return out
                }
                recreations = recreations + 1u32
                out.recreated_count = recreations
                out.image_count = ctx.image_count
                out.width = ctx.extent_width
                out.height = ctx.extent_height
                out.bytes = ctx.readback_bytes
                if(readback_available) {
                    out.pixels.resize(ctx.readback_bytes as usize)
                }
                continue
            }
            if(vulkan_result_is_device_lost(result) ||
               vulkan_result_is_device_lost(present_result as VkResult)) {
                var fail_code = result as i32
                if(result == VkResult.Success) { fail_code = present_result }
                var msg = texture_vk_message("vkQueuePresentKHR reported VK_ERROR_DEVICE_LOST",
                                             fail_code)
                texture_fail(&mut out, GpuTextureStatus.DeviceLost, msg.to_view(), &started)
                return out
            }
            if(vulkan_result_is_out_of_memory(result) ||
               vulkan_result_is_out_of_memory(present_result as VkResult)) {
                var fail_code = result as i32
                if(result == VkResult.Success) { fail_code = present_result }
                var msg = texture_vk_message("vkQueuePresentKHR reported out-of-memory",
                                             fail_code)
                texture_fail(&mut out, GpuTextureStatus.OutOfMemory, msg.to_view(), &started)
                return out
            }
            var suboptimal_result_i32 = VkResult.Suboptimal as i32
            if((result != VkResult.Success && result != VkResult.Suboptimal) ||
               (present_result != 0i32 && present_result != suboptimal_result_i32)) {
                var fail_code = result as i32
                if(result == VkResult.Success) { fail_code = present_result }
                var msg = texture_vk_message("vkQueuePresentKHR failed", fail_code)
                texture_fail(&mut out, GpuTextureStatus.PresentFailed, msg.to_view(), &started)
                return out
            }
            out.frames_presented = out.frames_presented + 1u32
            out.presented = true
        }
        frame = frame + 1u32
    }

    out.draw_micros = draw_started.elapsed().as_micros() as u64
    out.total_micros = texture_elapsed_micros(&started)
    out.status = GpuTextureStatus.Ok
    out.message = string()
    if(!readback_available) { out.pixels.clear() }
    return out
}

public func texture_sample(desc : &GpuTextureDesc, source : &[u8]) : GpuTextureImage {
    var inject = TextureInjectState {
        acquire_lost : desc.inject_device_lost ||
                       desc.inject_device_lost_acquire_count > 0u8,
        acquire_oom : desc.inject_out_of_memory_acquire_count > 0u8,
        present_lost : desc.inject_device_lost_present_count > 0u8,
        present_oom : desc.inject_out_of_memory_present_count > 0u8
    }
    var out = texture_sample_impl(desc, source, inject)
    out.gpu_attempts = 1u32
    out.gpu_last_status = out.status
    return out
}

func texture_cpu_fallback(desc : &GpuTextureDesc, source : &[u8],
                          attempts : u32, last_status : GpuTextureStatus) : GpuTextureImage {
    var out = GpuTextureImage.empty()
    out.status = GpuTextureStatus.Ok
    out.target = desc.target
    out.width = desc.width
    out.height = desc.height
    out.texture_format = GpuTextureFormat.Auto
    out.target_format = GpuTextureFormat.Auto
    out.device_index = 0xFFFFFFFFu32
    out.device_name = string("CPU fallback")
    out.software = true
    out.readback_available = desc.readback
    out.frames_requested = desc.frames
    out.cpu_fallback = true
    out.gpu_attempts = attempts
    out.gpu_last_status = last_status
    out.message = string("GPU device lost/out-of-memory: CPU fallback copied the RGBA8 input")
    var n64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.readback && desc.width > 0u32 && desc.height > 0u32 &&
       n64 <= 0xFFFFFFFFu64) {
        var need = n64 as u32
        out.bytes = need
        out.texture_bytes = need
        out.pixels.resize(need as usize)
        var dst = out.pixels.mutable_data()
        var src = source.data()
        var i : size_t = 0u
        while(i < (need as usize)) {
            if(i < source.size()) {
                unsafe { dst[i] = src[i] }
            } else {
                unsafe { dst[i] = 0u8 }
            }
            i = i + 1u
        }
    }
    return out
}

public func texture_sample_recovering(desc : &GpuTextureDesc,
                                      source : &[u8]) : GpuTextureImage {
    var lost_acq = desc.inject_device_lost_acquire_count
    var lost_pres = desc.inject_device_lost_present_count
    var oom_acq = desc.inject_out_of_memory_acquire_count
    var oom_pres = desc.inject_out_of_memory_present_count
    var attempts : u32 = 0u32
    var last_status = GpuTextureStatus.Ok
    while(attempts < GPU_FALLBACK_MAX_ATTEMPTS) {
        attempts = attempts + 1u32
        var inj = TextureInjectState {
            acquire_lost : desc.inject_device_lost || lost_acq > 0u8,
            acquire_oom : oom_acq > 0u8,
            present_lost : lost_pres > 0u8,
            present_oom : oom_pres > 0u8
        }
        var img = texture_sample_impl(desc, source, inj)
        img.gpu_attempts = attempts
        if(img.ok()) {
            img.gpu_last_status = GpuTextureStatus.Ok
            img.cpu_fallback = false
            return img
        }
        last_status = img.status
        if(img.status != GpuTextureStatus.DeviceLost &&
           img.status != GpuTextureStatus.OutOfMemory) {
            img.gpu_last_status = img.status
            return img
        }
        if(img.status == GpuTextureStatus.DeviceLost) {
            if(lost_acq > 0u8) { lost_acq = lost_acq - 1u8 }
            else if(lost_pres > 0u8) { lost_pres = lost_pres - 1u8 }
        } else {
            if(oom_acq > 0u8) { oom_acq = oom_acq - 1u8 }
            else if(oom_pres > 0u8) { oom_pres = oom_pres - 1u8 }
        }
    }
    return texture_cpu_fallback(desc, source, attempts, last_status)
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

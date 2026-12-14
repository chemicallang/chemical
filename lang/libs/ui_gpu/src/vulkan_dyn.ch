// P9.1 Chemical-only Vulkan dynamic loader + ABI subset.
//
// This file replaces the former `vulkan_probe.c`. It never includes Vulkan
// headers and never links a C helper: `libvulkan.so.1`/`libvulkan.so` are
// resolved with `dlopen`/`dlsym` and every entry point is called through a
// Chemical `unsafe (...) => ...` function pointer.
//
// Only the ABI subset the P3.10 loader/device probe reads is declared here.
// Later P9 packets extend this core instead of adding more C shims.
using std::Option;
using std::Result;
using std::string;
using std::string_view;

public namespace ui_gpu {

// ── loader errors ───────────────────────────────────────────────────────────
//
// The loader reports missing libraries and missing symbols as typed errors; the
// probe maps them onto the existing public `GpuProbeStatus` surface.
public variant VkLoadError {
    UnsupportedPlatform()
    LoaderUnavailable(detail : string)
    MissingSymbol(symbol : string)

    public func message(&self) : string {
        switch(self) {
            UnsupportedPlatform() => return string("dlopen is unavailable on this platform")
            LoaderUnavailable(detail) => return string(detail.to_view())
            MissingSymbol(symbol) => {
                var msg = string("missing Vulkan symbol: ")
                msg.append_string(&symbol)
                return msg
            }
        }
    }
}

// ── libc dynamic-loader ABI (Linux/BSD) ─────────────────────────────────────
//
// RTLD_LAZY = 0x1, RTLD_LOCAL = 0x0. Local visibility keeps a caller's
// injected loader from changing global symbol resolution for the process.
const RTLD_LAZY : int = 1
const RTLD_LOCAL : int = 0

@extern @no_mangle
unsafe func dlopen(filename : *char, flag : int) : *mut void

@extern @no_mangle
unsafe func dlsym(handle : *mut void, symbol : *char) : *mut void

@extern @no_mangle
unsafe func dlclose(handle : *mut void) : int

@extern @no_mangle
unsafe func dlerror() : *char

func vulkan_dyn_supported() : bool {
    comptime if(def.linux || def.freebsd) {
        return true
    } else {
        return false
    }
}

// ── Vulkan scalar ABI ───────────────────────────────────────────────────────
//
// These are the exact Vulkan scalar types used by the probe. Enums are real
// Chemical enums with the Vulkan underlying width so a `@repr("C")` record has
// the same layout as the C header.
public type VkFlags = u32
public type VkBool32 = u32
public type VkDeviceSize = u64

public enum VkResult : i32 {
    Success = 0,
    Incomplete = 5
}

public enum VkStructureType : u32 {
    ApplicationInfo = 0,
    InstanceCreateInfo = 1
}

public enum VkPhysicalDeviceType : u32 {
    Other = 0,
    IntegratedGpu = 1,
    DiscreteGpu = 2,
    VirtualGpu = 3,
    Cpu = 4
}

const VK_QUEUE_GRAPHICS_BIT : VkFlags = 0x00000001u32
const VK_QUEUE_COMPUTE_BIT : VkFlags = 0x00000002u32
const VK_QUEUE_TRANSFER_BIT : VkFlags = 0x00000004u32
const VK_MEMORY_HEAP_DEVICE_LOCAL_BIT : VkFlags = 0x00000001u32

// Bounded probe limits mirror src/vulkan_probe.c (P3.10).
const VK_PROBE_MAX_PHYSICAL_DEVICES : u32 = 16u32
const VK_PROBE_MAX_QUEUE_FAMILIES : u32 = 32u32
const VK_PROBE_MAX_MEMORY_TYPES : u32 = 32u32
const VK_PROBE_MAX_MEMORY_HEAPS : u32 = 16u32
const VK_PROBE_DEVICE_NAME_MAX : u32 = 256u32
const VK_PROBE_UUID_MAX : u32 = 16u32
const VK_LOADER_NAME_MAX : u32 = 128u32

const VK_INVALID_QUEUE_FAMILY : u32 = 0xFFFFFFFFu32

func vk_version(major : u32, minor : u32, patch : u32) : u32 {
    return (major << 22u32) | (minor << 12u32) | patch
}

// ── Vulkan structures (only what the probe reads) ───────────────────────────

@repr("C")
public struct VkApplicationInfo {
    var s_type : VkStructureType
    var p_next : *void
    var p_application_name : *char
    var application_version : u32
    var p_engine_name : *char
    var engine_version : u32
    var api_version : u32
}

@repr("C")
public struct VkInstanceCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var p_application_info : *VkApplicationInfo
    var enabled_layer_count : u32
    var pp_enabled_layer_names : *void
    var enabled_extension_count : u32
    var pp_enabled_extension_names : *void
}

@repr("C")
public struct VkExtent3D {
    var width : u32
    var height : u32
    var depth : u32
}

// Exact field order/width of VkPhysicalDeviceLimits (Vulkan 1.0). The probe
// only reads the tail of this record, so the whole prefix must be present.
@repr("C")
public struct VkPhysicalDeviceLimits {
    var max_image_dimension_1d : u32
    var max_image_dimension_2d : u32
    var max_image_dimension_3d : u32
    var max_image_dimension_cube : u32
    var max_image_array_layers : u32
    var max_texel_buffer_elements : u32
    var max_uniform_buffer_range : u32
    var max_storage_buffer_range : u32
    var max_push_constants_size : u32
    var max_memory_allocation_count : u32
    var max_sampler_allocation_count : u32
    var buffer_image_granularity : VkDeviceSize
    var sparse_address_space_size : VkDeviceSize
    var max_bound_descriptor_sets : u32
    var max_per_stage_descriptor_samplers : u32
    var max_per_stage_descriptor_uniform_buffers : u32
    var max_per_stage_descriptor_storage_buffers : u32
    var max_per_stage_descriptor_sampled_images : u32
    var max_per_stage_descriptor_storage_images : u32
    var max_per_stage_descriptor_input_attachments : u32
    var max_per_stage_resources : u32
    var max_descriptor_set_samplers : u32
    var max_descriptor_set_uniform_buffers : u32
    var max_descriptor_set_uniform_buffers_dynamic : u32
    var max_descriptor_set_storage_buffers : u32
    var max_descriptor_set_storage_buffers_dynamic : u32
    var max_descriptor_set_sampled_images : u32
    var max_descriptor_set_storage_images : u32
    var max_descriptor_set_input_attachments : u32
    var max_vertex_input_attributes : u32
    var max_vertex_input_bindings : u32
    var max_vertex_input_attribute_offset : u32
    var max_vertex_input_binding_stride : u32
    var max_vertex_output_components : u32
    var max_tessellation_generation_level : u32
    var max_tessellation_patch_size : u32
    var max_tessellation_control_per_vertex_input_components : u32
    var max_tessellation_control_per_vertex_output_components : u32
    var max_tessellation_control_per_patch_output_components : u32
    var max_tessellation_control_total_output_components : u32
    var max_tessellation_evaluation_input_components : u32
    var max_tessellation_evaluation_output_components : u32
    var max_geometry_shader_invocations : u32
    var max_geometry_input_components : u32
    var max_geometry_output_components : u32
    var max_geometry_output_vertices : u32
    var max_geometry_total_output_components : u32
    var max_fragment_input_components : u32
    var max_fragment_output_attachments : u32
    var max_fragment_dual_src_attachments : u32
    var max_fragment_combined_output_resources : u32
    var max_compute_shared_memory_size : u32
    var max_compute_work_group_count : [3]u32
    var max_compute_work_group_invocations : u32
    var max_compute_work_group_size : [3]u32
    var sub_pixel_precision_bits : u32
    var sub_texel_precision_bits : u32
    var mipmap_precision_bits : u32
    var max_draw_indexed_index_value : u32
    var max_draw_indirect_count : u32
    var max_sampler_lod_bias : float
    var max_sampler_anisotropy : float
    var max_viewports : u32
    var max_viewport_dimensions : [2]u32
    var viewport_bounds_range : [2]float
    var viewport_sub_pixel_bits : u32
    var min_memory_map_alignment : usize
    var min_texel_buffer_offset_alignment : VkDeviceSize
    var min_uniform_buffer_offset_alignment : VkDeviceSize
    var min_storage_buffer_offset_alignment : VkDeviceSize
    var min_texel_offset : i32
    var max_texel_offset : u32
    var min_texel_gather_offset : i32
    var max_texel_gather_offset : u32
    var min_interpolation_offset : float
    var max_interpolation_offset : float
    var sub_pixel_interpolation_offset_bits : u32
    var max_framebuffer_width : u32
    var max_framebuffer_height : u32
    var max_framebuffer_layers : u32
    var framebuffer_color_sample_counts : VkFlags
    var framebuffer_depth_sample_counts : VkFlags
    var framebuffer_stencil_sample_counts : VkFlags
    var framebuffer_no_attachments_sample_counts : VkFlags
    var max_color_attachments : u32
    var sampled_image_color_sample_counts : VkFlags
    var sampled_image_integer_sample_counts : VkFlags
    var sampled_image_depth_sample_counts : VkFlags
    var sampled_image_stencil_sample_counts : VkFlags
    var storage_image_sample_counts : VkFlags
    var max_sample_mask_words : u32
    var timestamp_compute_and_graphics : VkBool32
    var timestamp_period : float
    var max_clip_distances : u32
    var max_cull_distances : u32
    var max_combined_clip_and_cull_distances : u32
    var discrete_queue_priorities : u32
    var point_size_range : [2]float
    var line_width_range : [2]float
    var point_size_granularity : float
    var line_width_granularity : float
    var strict_lines : VkBool32
    var standard_sample_locations : VkBool32
    var optimal_buffer_copy_offset_alignment : VkDeviceSize
    var optimal_buffer_copy_row_pitch_alignment : VkDeviceSize
    var non_coherent_atom_size : VkDeviceSize
}

@repr("C")
public struct VkPhysicalDeviceSparseProperties {
    var residency_standard_2d_block_shape : VkBool32
    var residency_standard_2d_multisample_block_shape : VkBool32
    var residency_standard_3d_block_shape : VkBool32
    var residency_aligned_mip_size : VkBool32
    var residency_non_resident_strict : VkBool32
}

@repr("C")
public struct VkPhysicalDeviceProperties {
    var api_version : u32
    var driver_version : u32
    var vendor_id : u32
    var device_id : u32
    var device_type : VkPhysicalDeviceType
    var device_name : [256]char
    var pipeline_cache_uuid : [16]u8
    var limits : VkPhysicalDeviceLimits
    var sparse_properties : VkPhysicalDeviceSparseProperties
}

@repr("C")
public struct VkQueueFamilyProperties {
    var queue_flags : VkFlags
    var queue_count : u32
    var timestamp_valid_bits : u32
    var min_image_transfer_granularity : VkExtent3D
}

@repr("C")
public struct VkMemoryType {
    var property_flags : VkFlags
    var heap_index : u32
}

@repr("C")
public struct VkMemoryHeap {
    var size : VkDeviceSize
    var flags : VkFlags
}

@repr("C")
public struct VkPhysicalDeviceMemoryProperties {
    var memory_type_count : u32
    var memory_types : [32]VkMemoryType
    var memory_heap_count : u32
    var memory_heaps : [16]VkMemoryHeap
}

// ── Vulkan entry points ─────────────────────────────────────────────────────

public type PFN_vkVoidFunction = unsafe () => void
public type PFN_vkGetInstanceProcAddr = unsafe (instance : *mut void, name : *char) => PFN_vkVoidFunction
public type PFN_vkGetDeviceProcAddr = unsafe (device : *mut void, name : *char) => PFN_vkVoidFunction
public type PFN_vkEnumerateInstanceVersion = unsafe (api_version : *mut u32) => VkResult
public type PFN_vkCreateInstance = unsafe (create_info : *VkInstanceCreateInfo, allocator : *void,
                                           instance : *mut *mut void) => VkResult
public type PFN_vkDestroyInstance = unsafe (instance : *mut void, allocator : *void) => void
public type PFN_vkEnumeratePhysicalDevices = unsafe (instance : *mut void, count : *mut u32,
                                                     devices : *mut *mut void) => VkResult
public type PFN_vkGetPhysicalDeviceProperties = unsafe (device : *mut void,
                                                        properties : *mut VkPhysicalDeviceProperties) => void
public type PFN_vkGetPhysicalDeviceQueueFamilyProperties = unsafe (device : *mut void, count : *mut u32,
                                                                   properties : *mut VkQueueFamilyProperties) => void
public type PFN_vkGetPhysicalDeviceMemoryProperties = unsafe (device : *mut void,
                                                              properties : *mut VkPhysicalDeviceMemoryProperties) => void

// ── loader/dispatch object ──────────────────────────────────────────────────

struct VkLoader {
    var handle : *mut void
    var loader_name : [128]char
    var get_instance_proc : PFN_vkGetInstanceProcAddr
    var get_device_proc : PFN_vkGetDeviceProcAddr

    @delete
    func delete(&mut self) {
        if(self.handle != null) {
            comptime if(def.linux || def.freebsd) {
                unsafe { var _ = dlclose(self.handle) }
            }
            self.handle = null
        }
    }
}

// A created VkInstance plus its destroy entry point. The destructor makes every
// probe exit path destroy the instance before the loader is closed (locals are
// destroyed in reverse declaration order).
struct VkInstanceGuard {
    var instance : *mut void
    var destroy : PFN_vkDestroyInstance

    @delete
    func delete(&mut self) {
        if(self.instance != null) {
            unsafe {
                if(self.destroy != null) { self.destroy(self.instance, null) }
            }
            self.instance = null
        }
    }
}

func copy_cstr(dst : *mut char, cap : u32, src : *char) {
    if(cap == 0u32) { return }
    var i : u32 = 0u32
    if(src != null) {
        while(i + 1u32 < cap && unsafe(src[i]) != '\0') {
            unsafe { dst[i] = src[i] }
            i = i + 1u32
        }
    }
    unsafe { dst[i] = '\0' }
}

func c_string(buf : *char) : string {
    return unsafe(string.make_no_len(buf))
}

// Opens a Vulkan loader. An empty path tries the system loader names in order;
// a non-empty path is used verbatim (test/diagnostic injection).
func open_vulkan_loader(loader_path : string_view) : Result<VkLoader, VkLoadError> {
    if(!vulkan_dyn_supported()) {
        return Result.Err<VkLoader, VkLoadError>(VkLoadError.UnsupportedPlatform())
    }
    var requested = string(loader_path)
    var loader = zeroed:unsafe<VkLoader>()
    unsafe {
        var handle : *mut void = null
        var used : *char = ""
        if(requested.size() > 0u) {
            handle = dlopen(requested.data(), RTLD_LAZY | RTLD_LOCAL)
            used = requested.data()
        } else {
            handle = dlopen("libvulkan.so.1\0" as *char, RTLD_LAZY | RTLD_LOCAL)
            used = "libvulkan.so.1\0" as *char
            if(handle == null) {
                handle = dlopen("libvulkan.so\0" as *char, RTLD_LAZY | RTLD_LOCAL)
                used = "libvulkan.so\0" as *char
            }
        }
        if(handle == null) {
            var detail = string("libvulkan.so.1/libvulkan.so could not be loaded (no loader or ICD)")
            var why = dlerror()
            if(why != null) {
                var why_text = c_string(why)
                detail.append_view(": ")
                detail.append_view(why_text.to_view())
            }
            return Result.Err<VkLoader, VkLoadError>(VkLoadError.LoaderUnavailable(detail))
        }
        loader.handle = handle
        copy_cstr(&raw mut loader.loader_name[0], VK_LOADER_NAME_MAX, used)

        var get_instance = dlsym(handle, "vkGetInstanceProcAddr\0" as *char)
        if(get_instance == null) {
            return Result.Err<VkLoader, VkLoadError>(VkLoadError.MissingSymbol(string("vkGetInstanceProcAddr")))
        }
        loader.get_instance_proc = get_instance as PFN_vkGetInstanceProcAddr

        var get_device = dlsym(handle, "vkGetDeviceProcAddr\0" as *char)
        if(get_device != null) {
            loader.get_device_proc = get_device as PFN_vkGetDeviceProcAddr
        }
    }
    return Result.Ok<VkLoader, VkLoadError>(loader)
}

func resolve_instance_proc(loader : &VkLoader, instance : *mut void,
                           name : *char) : Result<*mut void, VkLoadError> {
    var raw : *mut void = null
    unsafe { raw = loader.get_instance_proc(instance, name) as *mut void }
    if(raw == null) {
        return Result.Err<*mut void, VkLoadError>(VkLoadError.MissingSymbol(c_string(name)))
    }
    return Result.Ok<*mut void, VkLoadError>(raw)
}

// ── ABI layout guard ────────────────────────────────────────────────────────
//
// The probe reads a large C record. These checks are the 64-bit System V / LP64
// layout used by Linux and BSD; on a non-64-bit target the probe declines
// rather than reading a guessed layout.
public func vulkan_probe_layout_ok() : bool {
    if(sizeof(*void) != 8) { return false }
    if(sizeof(VkApplicationInfo) != 48) { return false }
    if(sizeof(VkInstanceCreateInfo) != 64) { return false }
    if(sizeof(VkPhysicalDeviceLimits) != 504) { return false }
    if(sizeof(VkPhysicalDeviceSparseProperties) != 20) { return false }
    if(sizeof(VkPhysicalDeviceProperties) != 824) { return false }
    if(sizeof(VkExtent3D) != 12) { return false }
    if(sizeof(VkQueueFamilyProperties) != 24) { return false }
    if(sizeof(VkMemoryType) != 8) { return false }
    if(sizeof(VkMemoryHeap) != 16) { return false }
    if(sizeof(VkPhysicalDeviceMemoryProperties) != 520) { return false }

    if(offsetof(VkApplicationInfo, p_next) != 8) { return false }
    if(offsetof(VkApplicationInfo, api_version) != 44) { return false }
    if(offsetof(VkInstanceCreateInfo, p_application_info) != 24) { return false }
    if(offsetof(VkInstanceCreateInfo, pp_enabled_extension_names) != 56) { return false }
    if(offsetof(VkPhysicalDeviceLimits, max_sampler_anisotropy) != 272) { return false }
    if(offsetof(VkPhysicalDeviceLimits, min_memory_map_alignment) != 304) { return false }
    if(offsetof(VkPhysicalDeviceLimits, max_framebuffer_width) != 364) { return false }
    if(offsetof(VkPhysicalDeviceLimits, max_framebuffer_height) != 368) { return false }
    if(offsetof(VkPhysicalDeviceLimits, max_color_attachments) != 392) { return false }
    if(offsetof(VkPhysicalDeviceProperties, device_name) != 20) { return false }
    if(offsetof(VkPhysicalDeviceProperties, pipeline_cache_uuid) != 276) { return false }
    if(offsetof(VkPhysicalDeviceProperties, limits) != 296) { return false }
    if(offsetof(VkPhysicalDeviceProperties, sparse_properties) != 800) { return false }
    if(offsetof(VkQueueFamilyProperties, min_image_transfer_granularity) != 12) { return false }
    if(offsetof(VkPhysicalDeviceMemoryProperties, memory_types) != 4) { return false }
    if(offsetof(VkPhysicalDeviceMemoryProperties, memory_heap_count) != 260) { return false }
    if(offsetof(VkPhysicalDeviceMemoryProperties, memory_heaps) != 264) { return false }
    return true
}

} // namespace ui_gpu

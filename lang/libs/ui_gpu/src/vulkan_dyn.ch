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
            UnsupportedPlatform() => return string("dynamic loader is unavailable on this platform")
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
    comptime if(def.linux || def.freebsd || def.windows) {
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
    NotReady = 1,
    Timeout = 2,
    Incomplete = 5,
    Suboptimal = 1000001003,
    ErrorOutOfHostMemory = -1,
    ErrorOutOfDeviceMemory = -2,
    ErrorOutOfMemory = -2,
    ErrorInitializationFailed = -3,
    ErrorDeviceLost = -4,
    ErrorOutOfDate = -1000001004,
    ErrorSurfaceLost = -1000000000
}

public enum VkStructureType : u32 {
    ApplicationInfo = 0,
    InstanceCreateInfo = 1,
    DeviceQueueCreateInfo = 2,
    DeviceCreateInfo = 3,
    SubmitInfo = 4,
    MemoryAllocateInfo = 5,
    MappedMemoryRange = 6,
    FenceCreateInfo = 8,
    SemaphoreCreateInfo = 9,
    BufferCreateInfo = 12,
    ImageCreateInfo = 14,
    ImageViewCreateInfo = 15,
    ShaderModuleCreateInfo = 16,
    PipelineShaderStageCreateInfo = 18,
    PipelineVertexInputStateCreateInfo = 19,
    PipelineInputAssemblyStateCreateInfo = 20,
    PipelineViewportStateCreateInfo = 22,
    PipelineRasterizationStateCreateInfo = 23,
    PipelineMultisampleStateCreateInfo = 24,
    PipelineDepthStencilStateCreateInfo = 25,
    PipelineColorBlendStateCreateInfo = 26,
    PipelineDynamicStateCreateInfo = 27,
    GraphicsPipelineCreateInfo = 28,
    PipelineLayoutCreateInfo = 30,
    SamplerCreateInfo = 31,
    DescriptorSetLayoutCreateInfo = 32,
    DescriptorPoolCreateInfo = 33,
    DescriptorSetAllocateInfo = 34,
    WriteDescriptorSet = 35,
    FramebufferCreateInfo = 37,
    RenderPassCreateInfo = 38,
    CommandPoolCreateInfo = 39,
    CommandBufferAllocateInfo = 40,
    CommandBufferBeginInfo = 42,
    RenderPassBeginInfo = 43,
    ImageMemoryBarrier = 45,
    XlibSurfaceCreateInfoKhr = 1000004000,
    WaylandSurfaceCreateInfoKhr = 1000006000,
    Win32SurfaceCreateInfoKhr = 1000009000,
    SwapchainCreateInfoKhr = 1000001000,
    PresentInfoKhr = 1000001002,
    HeadlessSurfaceCreateInfoExt = 1000256000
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

// ── shared device/image/command constants (P9.2 offscreen core) ─────────────

public type VkPipelineStageFlags = u32
public type VkAccessFlags = u32

const VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT : VkFlags = 0x00000001u32
const VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT : VkFlags = 0x00000002u32
const VK_MEMORY_PROPERTY_HOST_COHERENT_BIT : VkFlags = 0x00000004u32

const VK_FORMAT_R8_UNORM : u32 = 9u32
const VK_FORMAT_R8G8B8A8_UNORM : u32 = 37u32
const VK_FORMAT_B8G8R8A8_UNORM : u32 = 44u32
const VK_FORMAT_R8G8B8A8_SRGB : u32 = 43u32
const VK_FORMAT_B8G8R8A8_SRGB : u32 = 50u32
const VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT : VkFlags = 0x00000080u32
const VK_FORMAT_FEATURE_TRANSFER_SRC_BIT : VkFlags = 0x00004000u32

const VK_IMAGE_TYPE_2D : u32 = 1u32
const VK_IMAGE_TILING_OPTIMAL : u32 = 0u32
const VK_IMAGE_USAGE_TRANSFER_SRC_BIT : VkFlags = 0x00000001u32
const VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT : VkFlags = 0x00000010u32
const VK_SHARING_MODE_EXCLUSIVE : u32 = 0u32
const VK_IMAGE_LAYOUT_UNDEFINED : u32 = 0u32
const VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : u32 = 2u32
const VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL : u32 = 6u32
const VK_IMAGE_ASPECT_COLOR_BIT : VkFlags = 0x00000001u32
const VK_IMAGE_VIEW_TYPE_2D : u32 = 1u32
const VK_COMPONENT_SWIZZLE_IDENTITY : u32 = 0u32

const VK_SAMPLE_COUNT_1_BIT : u32 = 1u32
const VK_ATTACHMENT_LOAD_OP_CLEAR : u32 = 1u32
const VK_ATTACHMENT_STORE_OP_STORE : u32 = 0u32
const VK_ATTACHMENT_LOAD_OP_DONT_CARE : u32 = 2u32
const VK_ATTACHMENT_STORE_OP_DONT_CARE : u32 = 1u32
const VK_PIPELINE_BIND_POINT_GRAPHICS : u32 = 0u32
const VK_SUBPASS_EXTERNAL : u32 = 0xFFFFFFFFu32
const VK_SUBPASS_CONTENTS_INLINE : u32 = 0u32

const VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT : VkPipelineStageFlags = 0x00000001u32
const VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT : VkPipelineStageFlags = 0x00000400u32
const VK_PIPELINE_STAGE_TRANSFER_BIT : VkPipelineStageFlags = 0x00001000u32
const VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT : VkPipelineStageFlags = 0x00002000u32
const VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT : VkAccessFlags = 0x00000400u32
const VK_ACCESS_TRANSFER_READ_BIT : VkAccessFlags = 0x00000800u32
const VK_ACCESS_TRANSFER_WRITE_BIT : VkAccessFlags = 0x00001000u32

const VK_BUFFER_USAGE_TRANSFER_SRC_BIT : VkFlags = 0x00000001u32
const VK_BUFFER_USAGE_TRANSFER_DST_BIT : VkFlags = 0x00000002u32
const VK_COMMAND_POOL_CREATE_TRANSIENT_BIT : VkFlags = 0x00000001u32
const VK_COMMAND_BUFFER_LEVEL_PRIMARY : u32 = 0u32
const VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT : VkFlags = 0x00000001u32
const VK_FENCE_CREATE_SIGNALED_BIT : VkFlags = 0x00000001u32
const VK_DEPENDENCY_BY_REGION_BIT : VkFlags = 0x00000001u32

// ── graphics-pipeline constants (P9.5a) ─────────────────────────────────────

const VK_SHADER_STAGE_VERTEX_BIT : VkFlags = 0x00000001u32
const VK_SHADER_STAGE_FRAGMENT_BIT : VkFlags = 0x00000010u32
const VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST : u32 = 3u32
const VK_POLYGON_MODE_FILL : u32 = 0u32
const VK_CULL_MODE_NONE : VkFlags = 0u32
const VK_FRONT_FACE_COUNTER_CLOCKWISE : u32 = 0u32
const VK_COLOR_COMPONENT_R_BIT : VkFlags = 0x00000001u32
const VK_COLOR_COMPONENT_G_BIT : VkFlags = 0x00000002u32
const VK_COLOR_COMPONENT_B_BIT : VkFlags = 0x00000004u32
const VK_COLOR_COMPONENT_A_BIT : VkFlags = 0x00000008u32

// ── texture/sampler/descriptor constants (P9.5b) ────────────────────────────

const VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT : VkFlags = 0x00000002u32
const VK_FORMAT_FEATURE_TRANSFER_DST_BIT : VkFlags = 0x00000800u32
const VK_IMAGE_USAGE_SAMPLED_BIT : VkFlags = 0x00000004u32
const VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL : u32 = 5u32
const VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL : u32 = 7u32
const VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT : VkPipelineStageFlags = 0x00000010u32
const VK_ACCESS_SHADER_READ_BIT : VkAccessFlags = 0x00000020u32
const VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : u32 = 1u32
const VK_FILTER_NEAREST : u32 = 0u32
const VK_FILTER_LINEAR : u32 = 1u32
const VK_SAMPLER_MIPMAP_MODE_NEAREST : u32 = 0u32
const VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : u32 = 2u32
const VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK : u32 = 0u32

// ── vertex/index batch constants (P9.6a) ────────────────────────────────────

const VK_BUFFER_USAGE_VERTEX_BUFFER_BIT : VkFlags = 0x00000080u32
const VK_BUFFER_USAGE_INDEX_BUFFER_BIT : VkFlags = 0x00000040u32
const VK_INDEX_TYPE_UINT32 : u32 = 1u32
const VK_VERTEX_INPUT_RATE_VERTEX : u32 = 0u32
const VK_FORMAT_R32_SFLOAT : u32 = 100u32
const VK_FORMAT_R32G32_SFLOAT : u32 = 103u32
const VK_FORMAT_R32G32B32A32_SFLOAT : u32 = 109u32
const VK_BLEND_FACTOR_ONE : u32 = 1u32
const VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA : u32 = 7u32
const VK_BLEND_OP_ADD : u32 = 0u32
const VK_DYNAMIC_STATE_VIEWPORT : u32 = 0u32
const VK_DYNAMIC_STATE_SCISSOR : u32 = 1u32
const VK_WHOLE_SIZE : u64 = 0xFFFFFFFFFFFFFFFFu64

const VK_QUEUE_FAMILY_IGNORED : u32 = 0xFFFFFFFFu32
const VK_FENCE_TIMEOUT_NS : u64 = 5000000000u64
const VK_ACQUIRE_TIMEOUT_NS : u64 = 5000000000u64
const VK_TRUE : VkBool32 = 1u32

// ── surface/swapchain constants (P9.3 headless swapchain core) ──────────────

const VK_IMAGE_LAYOUT_PRESENT_SRC_KHR : u32 = 1000001002u32
const VK_IMAGE_USAGE_TRANSFER_DST_BIT : VkFlags = 0x00000002u32

const VK_COMPOSITE_ALPHA_OPAQUE_BIT : VkFlags = 0x00000001u32
const VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT : VkFlags = 0x00000002u32
const VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT : VkFlags = 0x00000004u32
const VK_COMPOSITE_ALPHA_INHERIT_BIT : VkFlags = 0x00000008u32

const VK_PRESENT_MODE_IMMEDIATE : u32 = 0u32
const VK_PRESENT_MODE_MAILBOX : u32 = 1u32
const VK_PRESENT_MODE_FIFO : u32 = 2u32
const VK_PRESENT_MODE_FIFO_RELAXED : u32 = 3u32

const VK_SHARING_MODE_CONCURRENT : u32 = 1u32

const VK_SC_MAX_EXTENSIONS : u32 = 128u32
const VK_SC_MAX_SURFACE_FORMATS : u32 = 64u32
const VK_SC_MAX_PRESENT_MODES : u32 = 16u32
const VK_SC_MAX_SWAPCHAIN_IMAGES : u32 = 16u32
const VK_SC_MAX_DIMENSION : u32 = 16384u32

// Non-dispatchable Vulkan handles are pointer-sized on LP64; these named
// aliases keep the swapchain records/entry points readable.
public type VkSurfaceKHR = u64
public type VkSwapchainKHR = u64
public type VkSemaphore = u64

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

// Map the Vulkan result codes that represent device loss / OOM to the public
// device-loss reason surface. This is a pure classification helper: callers
// only report what the driver actually returned; no path fabricates a loss.
public func vulkan_result_device_loss(result : VkResult) : Option<DeviceLossReason> {
    if(result == VkResult.ErrorDeviceLost) {
        return Option.Some<DeviceLossReason>(DeviceLossReason.Unknown)
    }
    if(result == VkResult.ErrorOutOfHostMemory || result == VkResult.ErrorOutOfDeviceMemory ||
       result == VkResult.ErrorOutOfMemory) {
        return Option.Some<DeviceLossReason>(DeviceLossReason.OutOfMemory)
    }
    if(result == VkResult.ErrorOutOfDate) {
        return Option.Some<DeviceLossReason>(DeviceLossReason.SwapchainOutOfDate)
    }
    if(result == VkResult.ErrorSurfaceLost) {
        return Option.Some<DeviceLossReason>(DeviceLossReason.Removed)
    }
    return Option.None<DeviceLossReason>()
}

public func vulkan_result_is_device_lost(result : VkResult) : bool {
    return result == VkResult.ErrorDeviceLost
}

public func vulkan_result_is_out_of_memory(result : VkResult) : bool {
    return result == VkResult.ErrorOutOfHostMemory ||
           result == VkResult.ErrorOutOfDeviceMemory ||
           result == VkResult.ErrorOutOfMemory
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

// ── device/image/command records (P9.2 offscreen core) ──────────────────────
//
// Every record below mirrors the 64-bit System V / LP64 Vulkan 1.0 layout. The
// offscreen path never guesses a field offset: `vulkan_offscreen_layout_ok()`
// checks all of these before any record is handed to the loader.

@repr("C")
public struct VkExtent2D {
    var width : u32
    var height : u32
}

@repr("C")
public struct VkOffset2D {
    var x : i32
    var y : i32
}

@repr("C")
public struct VkOffset3D {
    var x : i32
    var y : i32
    var z : i32
}

@repr("C")
public struct VkRect2D {
    var offset : VkOffset2D
    var extent : VkExtent2D
}

@repr("C")
public struct VkFormatProperties {
    var linear_tiling_features : VkFlags
    var optimal_tiling_features : VkFlags
    var buffer_features : VkFlags
}

@repr("C")
public struct VkDeviceQueueCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var queue_family_index : u32
    var queue_count : u32
    var p_queue_priorities : *float
}

@repr("C")
public struct VkDeviceCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var queue_create_info_count : u32
    var p_queue_create_infos : *VkDeviceQueueCreateInfo
    var enabled_layer_count : u32
    var pp_enabled_layer_names : *void
    var enabled_extension_count : u32
    var pp_enabled_extension_names : *void
    var p_enabled_features : *void
}

@repr("C")
public struct VkComponentMapping {
    var r : u32
    var g : u32
    var b : u32
    var a : u32
}

@repr("C")
public struct VkImageSubresourceRange {
    var aspect_mask : VkFlags
    var base_mip_level : u32
    var level_count : u32
    var base_array_layer : u32
    var layer_count : u32
}

@repr("C")
public struct VkImageSubresourceLayers {
    var aspect_mask : VkFlags
    var mip_level : u32
    var base_array_layer : u32
    var layer_count : u32
}

@repr("C")
public struct VkImageCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var image_type : u32
    var format : u32
    var extent : VkExtent3D
    var mip_levels : u32
    var array_layers : u32
    var samples : u32
    var tiling : u32
    var usage : VkFlags
    var sharing_mode : u32
    var queue_family_index_count : u32
    var p_queue_family_indices : *u32
    var initial_layout : u32
}

@repr("C")
public struct VkImageViewCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var image : *mut void
    var view_type : u32
    var format : u32
    var components : VkComponentMapping
    var subresource_range : VkImageSubresourceRange
}

@repr("C")
public struct VkAttachmentDescription {
    var flags : VkFlags
    var format : u32
    var samples : u32
    var load_op : u32
    var store_op : u32
    var stencil_load_op : u32
    var stencil_store_op : u32
    var initial_layout : u32
    var final_layout : u32
}

@repr("C")
public struct VkAttachmentReference {
    var attachment : u32
    var layout : u32
}

@repr("C")
public struct VkSubpassDescription {
    var flags : VkFlags
    var pipeline_bind_point : u32
    var input_attachment_count : u32
    var p_input_attachments : *VkAttachmentReference
    var color_attachment_count : u32
    var p_color_attachments : *VkAttachmentReference
    var p_resolve_attachments : *VkAttachmentReference
    var p_depth_stencil_attachment : *VkAttachmentReference
    var preserve_attachment_count : u32
    var p_preserve_attachments : *u32
}

@repr("C")
public struct VkSubpassDependency {
    var src_subpass : u32
    var dst_subpass : u32
    var src_stage_mask : VkPipelineStageFlags
    var dst_stage_mask : VkPipelineStageFlags
    var src_access_mask : VkAccessFlags
    var dst_access_mask : VkAccessFlags
    var dependency_flags : VkFlags
}

@repr("C")
public struct VkRenderPassCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var attachment_count : u32
    var p_attachments : *VkAttachmentDescription
    var subpass_count : u32
    var p_subpasses : *VkSubpassDescription
    var dependency_count : u32
    var p_dependencies : *VkSubpassDependency
}

@repr("C")
public struct VkFramebufferCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var render_pass : *mut void
    var attachment_count : u32
    var p_attachments : *mut *mut void
    var width : u32
    var height : u32
    var layers : u32
}

@repr("C")
public struct VkCommandPoolCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var queue_family_index : u32
}

@repr("C")
public struct VkCommandBufferAllocateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var command_pool : *mut void
    var level : u32
    var command_buffer_count : u32
}

@repr("C")
public struct VkCommandBufferBeginInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var p_inheritance_info : *void
}

@repr("C")
public struct VkBufferCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var size : VkDeviceSize
    var usage : VkFlags
    var sharing_mode : u32
    var queue_family_index_count : u32
    var p_queue_family_indices : *u32
}

@repr("C")
public struct VkMemoryRequirements {
    var size : VkDeviceSize
    var alignment : VkDeviceSize
    var memory_type_bits : u32
}

@repr("C")
public struct VkMemoryAllocateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var allocation_size : VkDeviceSize
    var memory_type_index : u32
}

@repr("C")
public struct VkFenceCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
}

@repr("C")
public struct VkSubmitInfo {
    var s_type : VkStructureType
    var p_next : *void
    var wait_semaphore_count : u32
    var p_wait_semaphores : *void
    var p_wait_dst_stage_mask : *VkPipelineStageFlags
    var command_buffer_count : u32
    var p_command_buffers : *mut *mut void
    var signal_semaphore_count : u32
    var p_signal_semaphores : *void
}

@repr("C")
public struct VkImageMemoryBarrier {
    var s_type : VkStructureType
    var p_next : *void
    var src_access_mask : VkAccessFlags
    var dst_access_mask : VkAccessFlags
    var old_layout : u32
    var new_layout : u32
    var src_queue_family_index : u32
    var dst_queue_family_index : u32
    var image : *mut void
    var subresource_range : VkImageSubresourceRange
}

@repr("C")
public struct VkBufferImageCopy {
    var buffer_offset : VkDeviceSize
    var buffer_row_length : u32
    var buffer_image_height : u32
    var image_subresource : VkImageSubresourceLayers
    var image_offset : VkOffset3D
    var image_extent : VkExtent3D
}

@repr("C")
public struct VkMappedMemoryRange {
    var s_type : VkStructureType
    var p_next : *void
    var memory : *mut void
    var offset : VkDeviceSize
    var size : VkDeviceSize
}

@repr("C")
public union VkClearColorValue {
    var float32 : [4]float
    var int32 : [4]i32
    var uint32 : [4]u32
}

@repr("C")
public struct VkClearDepthStencilValue {
    var depth : float
    var stencil : u32
}

@repr("C")
public union VkClearValue {
    var color : VkClearColorValue
    var depth_stencil : VkClearDepthStencilValue
}

@repr("C")
public struct VkRenderPassBeginInfo {
    var s_type : VkStructureType
    var p_next : *void
    var render_pass : *mut void
    var framebuffer : *mut void
    var render_area : VkRect2D
    var clear_value_count : u32
    var p_clear_values : *VkClearValue
}

// ── graphics-pipeline records (P9.5a) ───────────────────────────────────────
//
// These are the exact LP64 Vulkan 1.0 records used by the fullscreen
// shader-module/graphics-pipeline path. `vulkan_pipeline_layout_ok()` checks
// every size/offset before any record is handed to the loader, so a wrong ABI
// fails closed instead of reading guessed memory.

@repr("C")
public struct VkShaderModuleCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var code_size : usize
    var p_code : *u32
}

@repr("C")
public struct VkPipelineShaderStageCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var stage : u32
    var module : *mut void
    var p_name : *char
    var p_specialization_info : *void
}

@repr("C")
public struct VkPipelineVertexInputStateCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var vertex_binding_description_count : u32
    var p_vertex_binding_descriptions : *void
    var vertex_attribute_description_count : u32
    var p_vertex_attribute_descriptions : *void
}

@repr("C")
public struct VkPipelineInputAssemblyStateCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var topology : u32
    var primitive_restart_enable : VkBool32
}

@repr("C")
public struct VkViewport {
    var x : float
    var y : float
    var width : float
    var height : float
    var min_depth : float
    var max_depth : float
}

@repr("C")
public struct VkPipelineViewportStateCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var viewport_count : u32
    var p_viewports : *VkViewport
    var scissor_count : u32
    var p_scissors : *VkRect2D
}

@repr("C")
public struct VkPipelineRasterizationStateCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var depth_clamp_enable : VkBool32
    var rasterizer_discard_enable : VkBool32
    var polygon_mode : u32
    var cull_mode : VkFlags
    var front_face : u32
    var depth_bias_enable : VkBool32
    var depth_bias_constant_factor : float
    var depth_bias_clamp : float
    var depth_bias_slope_factor : float
    var line_width : float
}

@repr("C")
public struct VkPipelineMultisampleStateCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var rasterization_samples : u32
    var sample_shading_enable : VkBool32
    var min_sample_shading : float
    var p_sample_mask : *void
    var alpha_to_coverage_enable : VkBool32
    var alpha_to_one_enable : VkBool32
}

@repr("C")
public struct VkPipelineDepthStencilStateCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var depth_test_enable : VkBool32
    var depth_write_enable : VkBool32
    var depth_compare_op : u32
    var depth_bounds_test_enable : VkBool32
    var stencil_test_enable : VkBool32
    var front_fail_op : u32
    var front_pass_op : u32
    var front_depth_fail_op : u32
    var front_compare_op : u32
    var front_compare_mask : u32
    var front_write_mask : u32
    var front_reference : u32
    var back_fail_op : u32
    var back_pass_op : u32
    var back_depth_fail_op : u32
    var back_compare_op : u32
    var back_compare_mask : u32
    var back_write_mask : u32
    var back_reference : u32
    var min_depth_bounds : float
    var max_depth_bounds : float
}

@repr("C")
public struct VkPipelineColorBlendAttachmentState {
    var blend_enable : VkBool32
    var src_color_blend_factor : u32
    var dst_color_blend_factor : u32
    var color_blend_op : u32
    var src_alpha_blend_factor : u32
    var dst_alpha_blend_factor : u32
    var alpha_blend_op : u32
    var color_write_mask : VkFlags
}

@repr("C")
public struct VkPipelineColorBlendStateCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var logic_op_enable : VkBool32
    var logic_op : u32
    var attachment_count : u32
    var p_attachments : *VkPipelineColorBlendAttachmentState
    var blend_constants : [4]float
}

@repr("C")
public struct VkPushConstantRange {
    var stage_flags : VkFlags
    var offset : u32
    var size : u32
}

@repr("C")
public struct VkPipelineLayoutCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var set_layout_count : u32
    var p_set_layouts : *void
    var push_constant_range_count : u32
    var p_push_constant_ranges : *VkPushConstantRange
}

@repr("C")
public struct VkGraphicsPipelineCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var stage_count : u32
    var p_stages : *VkPipelineShaderStageCreateInfo
    var p_vertex_input_state : *VkPipelineVertexInputStateCreateInfo
    var p_input_assembly_state : *VkPipelineInputAssemblyStateCreateInfo
    var p_tessellation_state : *void
    var p_viewport_state : *VkPipelineViewportStateCreateInfo
    var p_rasterization_state : *VkPipelineRasterizationStateCreateInfo
    var p_multisample_state : *VkPipelineMultisampleStateCreateInfo
    var p_depth_stencil_state : *VkPipelineDepthStencilStateCreateInfo
    var p_color_blend_state : *VkPipelineColorBlendStateCreateInfo
    var p_dynamic_state : *void
    var layout : *mut void
    var render_pass : *mut void
    var subpass : u32
    var base_pipeline_handle : *mut void
    var base_pipeline_index : i32
}

// ── sampler/descriptor records (P9.5b) ──────────────────────────────────────

@repr("C")
public struct VkSamplerCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var mag_filter : u32
    var min_filter : u32
    var mipmap_mode : u32
    var address_mode_u : u32
    var address_mode_v : u32
    var address_mode_w : u32
    var mip_lod_bias : float
    var anisotropy_enable : VkBool32
    var max_anisotropy : float
    var compare_enable : VkBool32
    var compare_op : u32
    var min_lod : float
    var max_lod : float
    var border_color : u32
    var unnormalized_coordinates : VkBool32
}

@repr("C")
public struct VkDescriptorSetLayoutBinding {
    var binding : u32
    var descriptor_type : u32
    var descriptor_count : u32
    var stage_flags : VkFlags
    var p_immutable_samplers : *mut void
}

@repr("C")
public struct VkDescriptorSetLayoutCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var binding_count : u32
    var p_bindings : *VkDescriptorSetLayoutBinding
}

@repr("C")
public struct VkDescriptorPoolSize {
    var type : u32
    var descriptor_count : u32
}

@repr("C")
public struct VkDescriptorPoolCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var max_sets : u32
    var pool_size_count : u32
    var p_pool_sizes : *VkDescriptorPoolSize
}

@repr("C")
public struct VkDescriptorSetAllocateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var descriptor_pool : *mut void
    var descriptor_set_count : u32
    var p_set_layouts : *mut *mut void
}

@repr("C")
public struct VkDescriptorImageInfo {
    var sampler : *mut void
    var image_view : *mut void
    var image_layout : u32
}

@repr("C")
public struct VkWriteDescriptorSet {
    var s_type : VkStructureType
    var p_next : *void
    var dst_set : *mut void
    var dst_binding : u32
    var dst_array_element : u32
    var descriptor_count : u32
    var descriptor_type : u32
    var p_image_info : *VkDescriptorImageInfo
    var p_buffer_info : *void
    var p_texel_buffer_view : *void
}

// ── vertex-input / dynamic-state records (P9.6a) ────────────────────────────

@repr("C")
public struct VkVertexInputBindingDescription {
    var binding : u32
    var stride : u32
    var input_rate : u32
}

@repr("C")
public struct VkVertexInputAttributeDescription {
    var location : u32
    var binding : u32
    var format : u32
    var offset : u32
}

@repr("C")
public struct VkPipelineDynamicStateCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var dynamic_state_count : u32
    var p_dynamic_states : *u32
}

// ── surface/swapchain records (P9.3) ────────────────────────────────────────

@repr("C")
public struct VkExtensionProperties {
    var extension_name : [256]char
    var spec_version : u32
}

@repr("C")
public struct VkSurfaceCapabilitiesKHR {
    var min_image_count : u32
    var max_image_count : u32
    var current_extent : VkExtent2D
    var min_image_extent : VkExtent2D
    var max_image_extent : VkExtent2D
    var max_image_array_layers : u32
    var supported_transforms : VkFlags
    var current_transform : VkFlags
    var supported_composite_alpha : VkFlags
    var supported_usage_flags : VkFlags
}

@repr("C")
public struct VkSurfaceFormatKHR {
    var format : u32
    var color_space : u32
}

@repr("C")
public struct VkSwapchainCreateInfoKHR {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var surface : VkSurfaceKHR
    var min_image_count : u32
    var image_format : u32
    var image_color_space : u32
    var image_extent : VkExtent2D
    var image_array_layers : u32
    var image_usage : VkFlags
    var image_sharing_mode : u32
    var queue_family_index_count : u32
    var p_queue_family_indices : *u32
    var pre_transform : VkFlags
    var composite_alpha : VkFlags
    var present_mode : u32
    var clipped : VkBool32
    var old_swapchain : VkSwapchainKHR
}

@repr("C")
public struct VkPresentInfoKHR {
    var s_type : VkStructureType
    var p_next : *void
    var wait_semaphore_count : u32
    var p_wait_semaphores : *VkSemaphore
    var swapchain_count : u32
    var p_swapchains : *VkSwapchainKHR
    var p_image_indices : *u32
    var p_results : *mut i32
}

@repr("C")
public struct VkHeadlessSurfaceCreateInfoEXT {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
}

@repr("C")
public struct VkSemaphoreCreateInfo {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
}

// ── native window surface records (P9.4) ───────────────────────────────────
//
// The host hands in the display/window handles it already owns (a live
// GTK/GDK `wl_display`/`wl_surface` pair, or an X11 `Display*`/XID). These are
// header-free LP64 Vulkan 1.0 records; `vulkan_window_layout_ok()` checks their
// exact size and offsets before either is handed to the loader.

@repr("C")
public struct VkWaylandSurfaceCreateInfoKHR {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var p_display : *mut void
    var p_surface : *mut void
}

@repr("C")
public struct VkXlibSurfaceCreateInfoKHR {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var dpy : *mut void
    var window : u64
}

// Win32: HINSTANCE/HWND are pointer-sized. On 64-bit Windows (the only
// layout accepted by the LP64 guard below) the struct is 40 bytes:
// sType 0, pNext 8, flags 16, hinstance 24, hwnd 32. (32-bit would be 20.)
@repr("C")
public struct VkWin32SurfaceCreateInfoKHR {
    var s_type : VkStructureType
    var p_next : *void
    var flags : VkFlags
    var hinstance : *mut void
    var hwnd : *mut void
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
public type PFN_vkGetPhysicalDeviceFormatProperties = unsafe (device : *mut void, format : u32,
                                                              properties : *mut VkFormatProperties) => void

public type PFN_vkCreateDevice = unsafe (physical_device : *mut void, create_info : *VkDeviceCreateInfo,
                                         allocator : *void, device : *mut *mut void) => VkResult
public type PFN_vkDestroyDevice = unsafe (device : *mut void, allocator : *void) => void
public type PFN_vkGetDeviceQueue = unsafe (device : *mut void, queue_family_index : u32, queue_index : u32,
                                           queue : *mut *mut void) => void
public type PFN_vkDeviceWaitIdle = unsafe (device : *mut void) => VkResult

public type PFN_vkCreateImage = unsafe (device : *mut void, create_info : *VkImageCreateInfo,
                                        allocator : *void, image : *mut *mut void) => VkResult
public type PFN_vkDestroyImage = unsafe (device : *mut void, image : *mut void, allocator : *void) => void
public type PFN_vkGetImageMemoryRequirements = unsafe (device : *mut void, image : *mut void,
                                                       requirements : *mut VkMemoryRequirements) => void
public type PFN_vkAllocateMemory = unsafe (device : *mut void, allocate_info : *VkMemoryAllocateInfo,
                                           allocator : *void, memory : *mut *mut void) => VkResult
public type PFN_vkFreeMemory = unsafe (device : *mut void, memory : *mut void, allocator : *void) => void
public type PFN_vkBindImageMemory = unsafe (device : *mut void, image : *mut void, memory : *mut void,
                                            offset : VkDeviceSize) => VkResult
public type PFN_vkCreateImageView = unsafe (device : *mut void, create_info : *VkImageViewCreateInfo,
                                            allocator : *void, view : *mut *mut void) => VkResult
public type PFN_vkDestroyImageView = unsafe (device : *mut void, view : *mut void, allocator : *void) => void

public type PFN_vkCreateRenderPass = unsafe (device : *mut void, create_info : *VkRenderPassCreateInfo,
                                             allocator : *void, render_pass : *mut *mut void) => VkResult
public type PFN_vkDestroyRenderPass = unsafe (device : *mut void, render_pass : *mut void,
                                              allocator : *void) => void
public type PFN_vkCreateFramebuffer = unsafe (device : *mut void, create_info : *VkFramebufferCreateInfo,
                                              allocator : *void, framebuffer : *mut *mut void) => VkResult
public type PFN_vkDestroyFramebuffer = unsafe (device : *mut void, framebuffer : *mut void,
                                               allocator : *void) => void

public type PFN_vkCreateCommandPool = unsafe (device : *mut void, create_info : *VkCommandPoolCreateInfo,
                                              allocator : *void, pool : *mut *mut void) => VkResult
public type PFN_vkDestroyCommandPool = unsafe (device : *mut void, pool : *mut void,
                                               allocator : *void) => void
public type PFN_vkAllocateCommandBuffers = unsafe (device : *mut void, allocate_info : *VkCommandBufferAllocateInfo,
                                                   command_buffers : *mut *mut void) => VkResult
public type PFN_vkBeginCommandBuffer = unsafe (command_buffer : *mut void,
                                               begin_info : *VkCommandBufferBeginInfo) => VkResult
public type PFN_vkEndCommandBuffer = unsafe (command_buffer : *mut void) => VkResult
public type PFN_vkCmdPipelineBarrier = unsafe (command_buffer : *mut void, src_stage_mask : VkPipelineStageFlags,
                                               dst_stage_mask : VkPipelineStageFlags, dependency_flags : VkFlags,
                                               memory_barrier_count : u32, p_memory_barriers : *void,
                                               buffer_memory_barrier_count : u32, p_buffer_memory_barriers : *void,
                                               image_memory_barrier_count : u32,
                                               p_image_memory_barriers : *VkImageMemoryBarrier) => void
public type PFN_vkCmdBeginRenderPass = unsafe (command_buffer : *mut void,
                                               render_pass_begin : *VkRenderPassBeginInfo,
                                               contents : u32) => void
public type PFN_vkCmdEndRenderPass = unsafe (command_buffer : *mut void) => void
public type PFN_vkCmdCopyImageToBuffer = unsafe (command_buffer : *mut void, src_image : *mut void,
                                                 src_image_layout : u32, dst_buffer : *mut void,
                                                 region_count : u32, p_regions : *VkBufferImageCopy) => void

public type PFN_vkCreateBuffer = unsafe (device : *mut void, create_info : *VkBufferCreateInfo,
                                         allocator : *void, buffer : *mut *mut void) => VkResult
public type PFN_vkDestroyBuffer = unsafe (device : *mut void, buffer : *mut void, allocator : *void) => void
public type PFN_vkGetBufferMemoryRequirements = unsafe (device : *mut void, buffer : *mut void,
                                                        requirements : *mut VkMemoryRequirements) => void
public type PFN_vkBindBufferMemory = unsafe (device : *mut void, buffer : *mut void, memory : *mut void,
                                             offset : VkDeviceSize) => VkResult

public type PFN_vkCreateFence = unsafe (device : *mut void, create_info : *VkFenceCreateInfo,
                                        allocator : *void, fence : *mut *mut void) => VkResult
public type PFN_vkDestroyFence = unsafe (device : *mut void, fence : *mut void, allocator : *void) => void
public type PFN_vkResetFences = unsafe (device : *mut void, fence_count : u32,
                                        p_fences : *mut *mut void) => VkResult
public type PFN_vkQueueSubmit = unsafe (queue : *mut void, submit_count : u32, p_submits : *VkSubmitInfo,
                                        fence : *mut void) => VkResult
public type PFN_vkWaitForFences = unsafe (device : *mut void, fence_count : u32,
                                          p_fences : *mut *mut void, wait_all : VkBool32,
                                          timeout : u64) => VkResult
public type PFN_vkMapMemory = unsafe (device : *mut void, memory : *mut void, offset : VkDeviceSize,
                                      size : VkDeviceSize, flags : VkFlags,
                                      data : *mut *mut void) => VkResult
public type PFN_vkUnmapMemory = unsafe (device : *mut void, memory : *mut void) => void
public type PFN_vkInvalidateMappedMemoryRanges = unsafe (device : *mut void, memory_range_count : u32,
                                                         p_memory_ranges : *VkMappedMemoryRange) => VkResult

// ── graphics-pipeline entry points (P9.5a) ──────────────────────────────────

public type PFN_vkCreateShaderModule = unsafe (device : *mut void,
                                               create_info : *VkShaderModuleCreateInfo,
                                               allocator : *void,
                                               shader_module : *mut *mut void) => VkResult
public type PFN_vkDestroyShaderModule = unsafe (device : *mut void, shader_module : *mut void,
                                                allocator : *void) => void
public type PFN_vkCreatePipelineLayout = unsafe (device : *mut void,
                                                 create_info : *VkPipelineLayoutCreateInfo,
                                                 allocator : *void,
                                                 pipeline_layout : *mut *mut void) => VkResult
public type PFN_vkDestroyPipelineLayout = unsafe (device : *mut void, pipeline_layout : *mut void,
                                                  allocator : *void) => void
public type PFN_vkCreateGraphicsPipelines = unsafe (device : *mut void, pipeline_cache : *mut void,
                                                    create_info_count : u32,
                                                    p_create_infos : *VkGraphicsPipelineCreateInfo,
                                                    allocator : *void,
                                                    p_pipelines : *mut *mut void) => VkResult
public type PFN_vkDestroyPipeline = unsafe (device : *mut void, pipeline : *mut void,
                                            allocator : *void) => void
public type PFN_vkCmdBindPipeline = unsafe (command_buffer : *mut void, pipeline_bind_point : u32,
                                            pipeline : *mut void) => void
public type PFN_vkCmdPushConstants = unsafe (command_buffer : *mut void, layout : *mut void,
                                             stage_flags : VkFlags, offset : u32, size : u32,
                                             p_values : *void) => void
public type PFN_vkCmdDraw = unsafe (command_buffer : *mut void, vertex_count : u32,
                                    instance_count : u32, first_vertex : u32,
                                    first_instance : u32) => void

// ── vertex/index batch entry points (P9.6a) ─────────────────────────────────

public type PFN_vkCmdBindVertexBuffers = unsafe (command_buffer : *mut void,
                                                 first_binding : u32, binding_count : u32,
                                                 p_buffers : *mut *mut void,
                                                 p_offsets : *VkDeviceSize) => void
public type PFN_vkCmdBindIndexBuffer = unsafe (command_buffer : *mut void, buffer : *mut void,
                                               offset : VkDeviceSize, index_type : u32) => void
public type PFN_vkCmdDrawIndexed = unsafe (command_buffer : *mut void, index_count : u32,
                                           instance_count : u32, first_index : u32,
                                           vertex_offset : i32, first_instance : u32) => void
public type PFN_vkCmdSetViewport = unsafe (command_buffer : *mut void, first_viewport : u32,
                                           viewport_count : u32, p_viewports : *VkViewport) => void
public type PFN_vkCmdSetScissor = unsafe (command_buffer : *mut void, first_scissor : u32,
                                          scissor_count : u32, p_scissors : *VkRect2D) => void
public type PFN_vkFlushMappedMemoryRanges = unsafe (device : *mut void,
                                                    memory_range_count : u32,
                                                    p_memory_ranges : *VkMappedMemoryRange) => VkResult

// ── sampler/descriptor entry points (P9.5b) ─────────────────────────────────

public type PFN_vkCreateSampler = unsafe (device : *mut void, create_info : *VkSamplerCreateInfo,
                                          allocator : *void, sampler : *mut *mut void) => VkResult
public type PFN_vkDestroySampler = unsafe (device : *mut void, sampler : *mut void,
                                           allocator : *void) => void
public type PFN_vkCreateDescriptorSetLayout = unsafe (device : *mut void,
                                                      create_info : *VkDescriptorSetLayoutCreateInfo,
                                                      allocator : *void,
                                                      set_layout : *mut *mut void) => VkResult
public type PFN_vkDestroyDescriptorSetLayout = unsafe (device : *mut void, set_layout : *mut void,
                                                       allocator : *void) => void
public type PFN_vkCreateDescriptorPool = unsafe (device : *mut void,
                                                 create_info : *VkDescriptorPoolCreateInfo,
                                                 allocator : *void,
                                                 pool : *mut *mut void) => VkResult
public type PFN_vkDestroyDescriptorPool = unsafe (device : *mut void, pool : *mut void,
                                                  allocator : *void) => void
public type PFN_vkAllocateDescriptorSets = unsafe (device : *mut void,
                                                   allocate_info : *VkDescriptorSetAllocateInfo,
                                                   descriptor_sets : *mut *mut void) => VkResult
public type PFN_vkUpdateDescriptorSets = unsafe (device : *mut void, write_count : u32,
                                                 p_writes : *VkWriteDescriptorSet,
                                                 copy_count : u32, p_copies : *void) => void
public type PFN_vkCmdBindDescriptorSets = unsafe (command_buffer : *mut void,
                                                  pipeline_bind_point : u32, layout : *mut void,
                                                  first_set : u32, descriptor_set_count : u32,
                                                  p_descriptor_sets : *mut *mut void,
                                                  dynamic_offset_count : u32,
                                                  p_dynamic_offsets : *u32) => void
public type PFN_vkCmdCopyBufferToImage = unsafe (command_buffer : *mut void, src_buffer : *mut void,
                                                 dst_image : *mut void, dst_image_layout : u32,
                                                 region_count : u32,
                                                 p_regions : *VkBufferImageCopy) => void

// ── surface/swapchain entry points (P9.3) ───────────────────────────────────

public type PFN_vkEnumerateInstanceExtensionProperties = unsafe (layer_name : *char, count : *mut u32,
                                                                props : *VkExtensionProperties) => VkResult
public type PFN_vkEnumerateDeviceExtensionProperties = unsafe (device : *mut void, layer_name : *char,
                                                               count : *mut u32,
                                                               props : *VkExtensionProperties) => VkResult
public type PFN_vkGetPhysicalDeviceSurfaceSupportKHR = unsafe (device : *mut void, family : u32,
                                                               surface : VkSurfaceKHR,
                                                               supported : *mut VkBool32) => VkResult
public type PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR = unsafe (device : *mut void,
                                                                    surface : VkSurfaceKHR,
                                                                    caps : *VkSurfaceCapabilitiesKHR) => VkResult
public type PFN_vkGetPhysicalDeviceSurfaceFormatsKHR = unsafe (device : *mut void, surface : VkSurfaceKHR,
                                                               count : *mut u32,
                                                               formats : *VkSurfaceFormatKHR) => VkResult
public type PFN_vkGetPhysicalDeviceSurfacePresentModesKHR = unsafe (device : *mut void,
                                                                    surface : VkSurfaceKHR, count : *mut u32,
                                                                    modes : *mut u32) => VkResult
public type PFN_vkCreateHeadlessSurfaceEXT = unsafe (instance : *mut void,
                                                     create_info : *VkHeadlessSurfaceCreateInfoEXT,
                                                     allocator : *void, surface : *mut VkSurfaceKHR) => VkResult
public type PFN_vkCreateWaylandSurfaceKHR = unsafe (instance : *mut void,
                                                    create_info : *VkWaylandSurfaceCreateInfoKHR,
                                                    allocator : *void, surface : *mut VkSurfaceKHR) => VkResult
public type PFN_vkCreateXlibSurfaceKHR = unsafe (instance : *mut void,
                                                 create_info : *VkXlibSurfaceCreateInfoKHR,
                                                 allocator : *void, surface : *mut VkSurfaceKHR) => VkResult
public type PFN_vkCreateWin32SurfaceKHR = unsafe (instance : *mut void,
                                                  create_info : *VkWin32SurfaceCreateInfoKHR,
                                                  allocator : *void, surface : *mut VkSurfaceKHR) => VkResult
public type PFN_vkDestroySurfaceKHR = unsafe (instance : *mut void, surface : VkSurfaceKHR,
                                              allocator : *void) => void
public type PFN_vkCreateSwapchainKHR = unsafe (device : *mut void,
                                               create_info : *VkSwapchainCreateInfoKHR,
                                               allocator : *void, swapchain : *mut VkSwapchainKHR) => VkResult
public type PFN_vkDestroySwapchainKHR = unsafe (device : *mut void, swapchain : VkSwapchainKHR,
                                                allocator : *void) => void
public type PFN_vkGetSwapchainImagesKHR = unsafe (device : *mut void, swapchain : VkSwapchainKHR,
                                                  count : *mut u32, images : *mut *mut void) => VkResult
public type PFN_vkAcquireNextImageKHR = unsafe (device : *mut void, swapchain : VkSwapchainKHR,
                                                timeout : u64, semaphore : VkSemaphore, fence : *mut void,
                                                image_index : *mut u32) => VkResult
public type PFN_vkQueuePresentKHR = unsafe (queue : *mut void, present_info : *VkPresentInfoKHR) => VkResult
public type PFN_vkCreateSemaphore = unsafe (device : *mut void, create_info : *VkSemaphoreCreateInfo,
                                            allocator : *void, semaphore : *mut VkSemaphore) => VkResult
public type PFN_vkDestroySemaphore = unsafe (device : *mut void, semaphore : VkSemaphore,
                                             allocator : *void) => void
public type PFN_vkQueueWaitIdle = unsafe (queue : *mut void) => VkResult

// ── loader/dispatch object ──────────────────────────────────────────────────

struct VkLoader {
    var handle : *mut void
    var loader_name : [128]char
    var get_instance_proc : PFN_vkGetInstanceProcAddr
    var get_device_proc : PFN_vkGetDeviceProcAddr

    @delete
    func delete(&mut self) {
        if(self.handle != null) {
            comptime if(def.windows) {
                unsafe { var _ = FreeLibrary(self.handle as HMODULE) }
            } else {
                comptime if(def.linux || def.freebsd) {
                    unsafe { var _ = dlclose(self.handle) }
                }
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

// Copy a bounded C string from a string_view into a fixed-size loader-path
// buffer. Shared by every primitive descriptor that accepts a diagnostic
// loader path.
func copy_loader_path(dst : *mut char, src : string_view) {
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
        var detail = string()
        comptime if(def.windows) {
            if(requested.size() > 0u) {
                handle = LoadLibraryA(requested.data()) as *mut void
                used = requested.data()
            } else {
                handle = LoadLibraryA("vulkan-1.dll\0" as *char) as *mut void
                used = "vulkan-1.dll\0" as *char
            }
            if(handle == null) {
                var win_err = GetLastError()
                detail = string("vulkan-1.dll could not be loaded (no loader or ICD)")
                detail.append_view(": Windows error ")
                detail.append_integer(win_err as bigint)
            }
        } else {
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
                detail = string("libvulkan.so.1/libvulkan.so could not be loaded (no loader or ICD)")
                var why = dlerror()
                if(why != null) {
                    var why_text = c_string(why)
                    detail.append_view(": ")
                    detail.append_view(why_text.to_view())
                }
            }
        }
        if(handle == null) {
            return Result.Err<VkLoader, VkLoadError>(VkLoadError.LoaderUnavailable(detail))
        }
        loader.handle = handle
        copy_cstr(&raw mut loader.loader_name[0], VK_LOADER_NAME_MAX, used)

        var get_instance : *mut void = null
        var get_device : *mut void = null
        comptime if(def.windows) {
            get_instance = GetProcAddress(handle as HMODULE, "vkGetInstanceProcAddr\0" as *char) as *mut void
            get_device = GetProcAddress(handle as HMODULE, "vkGetDeviceProcAddr\0" as *char) as *mut void
        } else {
            get_instance = dlsym(handle, "vkGetInstanceProcAddr\0" as *char)
            get_device = dlsym(handle, "vkGetDeviceProcAddr\0" as *char)
        }
        if(get_instance == null) {
            return Result.Err<VkLoader, VkLoadError>(VkLoadError.MissingSymbol(string("vkGetInstanceProcAddr")))
        }
        loader.get_instance_proc = get_instance as PFN_vkGetInstanceProcAddr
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

func resolve_loader_symbol(loader : &VkLoader, name : *char) : Result<*mut void, VkLoadError> {
    var raw : *mut void = null
    comptime if(def.windows) {
        unsafe { raw = GetProcAddress(loader.handle as HMODULE, name) as *mut void }
    } else {
        comptime if(def.linux || def.freebsd) {
            unsafe { raw = dlsym(loader.handle, name) }
        }
    }
    if(raw == null) {
        return Result.Err<*mut void, VkLoadError>(VkLoadError.MissingSymbol(c_string(name)))
    }
    return Result.Ok<*mut void, VkLoadError>(raw)
}

func resolve_device_proc(loader : &VkLoader, device : *mut void,
                         name : *char) : Result<*mut void, VkLoadError> {
    if(loader.get_device_proc == null) {
        return Result.Err<*mut void, VkLoadError>(VkLoadError.MissingSymbol(c_string(name)))
    }
    var raw : *mut void = null
    unsafe { raw = loader.get_device_proc(device, name) as *mut void }
    if(raw == null) {
        return Result.Err<*mut void, VkLoadError>(VkLoadError.MissingSymbol(c_string(name)))
    }
    return Result.Ok<*mut void, VkLoadError>(raw)
}

func instance_proc_or_null(loader : &VkLoader, instance : *mut void, name : *char) : *mut void {
    var resolved = resolve_instance_proc(loader, instance, name)
    if(resolved.is_err()) { return null }
    var Ok(raw) = resolved else return null
    return raw
}

func device_proc_or_null(loader : &VkLoader, device : *mut void, name : *char) : *mut void {
    var resolved = resolve_device_proc(loader, device, name)
    if(resolved.is_err()) { return null }
    var Ok(raw) = resolved else return null
    return raw
}

func loader_symbol_or_null(loader : &VkLoader, name : *char) : *mut void {
    var resolved = resolve_loader_symbol(loader, name)
    if(resolved.is_err()) { return null }
    var Ok(raw) = resolved else return null
    return raw
}

// Device format support test shared by the offscreen and swapchain cores: a
// color image must be usable as a color attachment and as a transfer source.
func vulkan_format_supported(props : &VkFormatProperties) : bool {
    var required = VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT | VK_FORMAT_FEATURE_TRANSFER_SRC_BIT
    return (props.optimal_tiling_features & required) == required
}

// First memory type index that satisfies `type_bits` and every required flag.
// Returns -1 when the device exposes no suitable type.
func vulkan_memory_type(memory : &VkPhysicalDeviceMemoryProperties,
                        type_bits : u32, required : VkFlags) : i32 {
    var i : u32 = 0u32
    var limit = memory.memory_type_count
    if(limit > VK_PROBE_MAX_MEMORY_TYPES) { limit = VK_PROBE_MAX_MEMORY_TYPES }
    while(i < limit) {
        if((type_bits & (1u32 << i)) != 0u32 &&
           (memory.memory_types[i as usize].property_flags & required) == required) {
            return i as i32
        }
        i = i + 1u32
    }
    return -1i32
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

// Layout guard for the records the P9.2 offscreen core hands to Vulkan. As
// with the probe, a mismatch fails closed instead of reading guessed memory.
public func vulkan_offscreen_layout_ok() : bool {
    if(sizeof(*void) != 8) { return false }
    if(sizeof(VkExtent2D) != 8) { return false }
    if(sizeof(VkOffset2D) != 8) { return false }
    if(sizeof(VkOffset3D) != 12) { return false }
    if(sizeof(VkRect2D) != 16) { return false }
    if(sizeof(VkFormatProperties) != 12) { return false }
    if(sizeof(VkDeviceQueueCreateInfo) != 40) { return false }
    if(sizeof(VkDeviceCreateInfo) != 72) { return false }
    if(sizeof(VkComponentMapping) != 16) { return false }
    if(sizeof(VkImageSubresourceRange) != 20) { return false }
    if(sizeof(VkImageSubresourceLayers) != 16) { return false }
    if(sizeof(VkImageCreateInfo) != 88) { return false }
    if(sizeof(VkImageViewCreateInfo) != 80) { return false }
    if(sizeof(VkAttachmentDescription) != 36) { return false }
    if(sizeof(VkAttachmentReference) != 8) { return false }
    if(sizeof(VkSubpassDescription) != 72) { return false }
    if(sizeof(VkSubpassDependency) != 28) { return false }
    if(sizeof(VkRenderPassCreateInfo) != 64) { return false }
    if(sizeof(VkFramebufferCreateInfo) != 64) { return false }
    if(sizeof(VkCommandPoolCreateInfo) != 24) { return false }
    if(sizeof(VkCommandBufferAllocateInfo) != 32) { return false }
    if(sizeof(VkCommandBufferBeginInfo) != 32) { return false }
    if(sizeof(VkBufferCreateInfo) != 56) { return false }
    if(sizeof(VkMemoryRequirements) != 24) { return false }
    if(sizeof(VkMemoryAllocateInfo) != 32) { return false }
    if(sizeof(VkFenceCreateInfo) != 24) { return false }
    if(sizeof(VkSubmitInfo) != 72) { return false }
    if(sizeof(VkImageMemoryBarrier) != 72) { return false }
    if(sizeof(VkBufferImageCopy) != 56) { return false }
    if(sizeof(VkMappedMemoryRange) != 40) { return false }
    if(sizeof(VkClearColorValue) != 16) { return false }
    if(sizeof(VkClearDepthStencilValue) != 8) { return false }
    if(sizeof(VkClearValue) != 16) { return false }
    if(sizeof(VkRenderPassBeginInfo) != 64) { return false }

    if(offsetof(VkDeviceQueueCreateInfo, queue_family_index) != 20) { return false }
    if(offsetof(VkDeviceQueueCreateInfo, p_queue_priorities) != 32) { return false }
    if(offsetof(VkDeviceCreateInfo, p_queue_create_infos) != 24) { return false }
    if(offsetof(VkDeviceCreateInfo, p_enabled_features) != 64) { return false }
    if(offsetof(VkImageCreateInfo, format) != 24) { return false }
    if(offsetof(VkImageCreateInfo, extent) != 28) { return false }
    if(offsetof(VkImageCreateInfo, usage) != 56) { return false }
    if(offsetof(VkImageCreateInfo, initial_layout) != 80) { return false }
    if(offsetof(VkImageViewCreateInfo, image) != 24) { return false }
    if(offsetof(VkImageViewCreateInfo, format) != 36) { return false }
    if(offsetof(VkImageViewCreateInfo, components) != 40) { return false }
    if(offsetof(VkImageViewCreateInfo, subresource_range) != 56) { return false }
    if(offsetof(VkSubpassDescription, p_color_attachments) != 32) { return false }
    if(offsetof(VkSubpassDescription, p_resolve_attachments) != 40) { return false }
    if(offsetof(VkSubpassDescription, p_depth_stencil_attachment) != 48) { return false }
    if(offsetof(VkRenderPassCreateInfo, p_attachments) != 24) { return false }
    if(offsetof(VkRenderPassCreateInfo, p_subpasses) != 40) { return false }
    if(offsetof(VkRenderPassCreateInfo, p_dependencies) != 56) { return false }
    if(offsetof(VkFramebufferCreateInfo, render_pass) != 24) { return false }
    if(offsetof(VkFramebufferCreateInfo, p_attachments) != 40) { return false }
    if(offsetof(VkFramebufferCreateInfo, layers) != 56) { return false }
    if(offsetof(VkSubmitInfo, p_command_buffers) != 48) { return false }
    if(offsetof(VkSubmitInfo, p_signal_semaphores) != 64) { return false }
    if(offsetof(VkImageMemoryBarrier, src_access_mask) != 16) { return false }
    if(offsetof(VkImageMemoryBarrier, old_layout) != 24) { return false }
    if(offsetof(VkImageMemoryBarrier, image) != 40) { return false }
    if(offsetof(VkImageMemoryBarrier, subresource_range) != 48) { return false }
    if(offsetof(VkBufferImageCopy, buffer_offset) != 0) { return false }
    if(offsetof(VkBufferImageCopy, image_subresource) != 16) { return false }
    if(offsetof(VkBufferImageCopy, image_offset) != 32) { return false }
    if(offsetof(VkBufferImageCopy, image_extent) != 44) { return false }
    if(offsetof(VkMappedMemoryRange, memory) != 16) { return false }
    if(offsetof(VkMappedMemoryRange, size) != 32) { return false }
    if(offsetof(VkRenderPassBeginInfo, render_pass) != 16) { return false }
    if(offsetof(VkRenderPassBeginInfo, render_area) != 32) { return false }
    if(offsetof(VkRenderPassBeginInfo, p_clear_values) != 56) { return false }
    if(offsetof(VkFormatProperties, optimal_tiling_features) != 4) { return false }
    if(offsetof(VkMemoryRequirements, memory_type_bits) != 16) { return false }
    return true
}

// ── shared instance/device creation helpers (P9.3) ─────────────────────────
//
// The offscreen and swapchain primitives create the same loader-backed Vulkan
// 1.0 instance and resolve the same logical-device entry points. These helpers
// keep that code in one place; each primitive still owns its device selection,
// handles and cleanup.

struct VkInstanceCreation {
    var instance : *mut void
    var destroy : PFN_vkDestroyInstance
    var api_version : u32
    var result : i32
    var attempted : bool
}

// Create a Vulkan instance with an optional extension list. The caller wraps the
// returned instance in VkInstanceGuard so it is destroyed on every path; the
// optional destroy declaration is resolved here so the guard is always valid.
func vk_create_instance(loader : &VkLoader, app_name : *char,
                        extensions : *mut *char, extension_count : u32) : VkInstanceCreation {
    var out = zeroed:unsafe<VkInstanceCreation>()
    var loader_api = vk_version(1u32, 0u32, 0u32)
    var version_raw = instance_proc_or_null(loader, null, "vkEnumerateInstanceVersion\0" as *char)
    if(version_raw != null) {
        var enumerate_version = version_raw as PFN_vkEnumerateInstanceVersion
        var reported : u32 = 0u32
        if(unsafe(enumerate_version(&raw mut reported)) == VkResult.Success && reported != 0u32) {
            loader_api = reported
        }
    }
    var instance_api = vk_version(1u32, 1u32, 0u32)
    if(loader_api < instance_api) { instance_api = loader_api }
    var min_api = vk_version(1u32, 0u32, 0u32)
    if(instance_api < min_api) { instance_api = min_api }
    out.api_version = instance_api

    var create_raw = instance_proc_or_null(loader, null, "vkCreateInstance\0" as *char)
    if(create_raw == null) { return out }
    var create_instance = create_raw as PFN_vkCreateInstance

    var app_info = zeroed<VkApplicationInfo>()
    app_info.s_type = VkStructureType.ApplicationInfo
    app_info.p_application_name = app_name
    app_info.application_version = 1u32
    app_info.p_engine_name = "Chemical\0" as *char
    app_info.engine_version = 1u32
    app_info.api_version = instance_api

    var create_info = zeroed<VkInstanceCreateInfo>()
    create_info.s_type = VkStructureType.InstanceCreateInfo
    create_info.p_application_info = &raw mut app_info
    create_info.enabled_extension_count = extension_count
    create_info.pp_enabled_extension_names = extensions as *void

    var instance : *mut void = null
    out.result = unsafe(create_instance(&raw mut create_info, null, &raw mut instance)) as i32
    out.attempted = true
    out.instance = instance
    if(instance != null) {
        var destroy_raw = instance_proc_or_null(loader, instance, "vkDestroyInstance\0" as *char)
        if(destroy_raw == null) {
            destroy_raw = loader_symbol_or_null(loader, "vkDestroyInstance\0" as *char)
        }
        out.destroy = destroy_raw as PFN_vkDestroyInstance
    }
    return out
}

// Resolved logical-device entry points shared by the offscreen and swapchain
// primitives. Loading is one list so a new primitive cannot drift from the
// others; each caller still checks the subset it uses.
struct VkDeviceFunctions {
    var destroy_device : PFN_vkDestroyDevice
    var get_device_queue : PFN_vkGetDeviceQueue
    var device_wait_idle : PFN_vkDeviceWaitIdle
    var queue_wait_idle : PFN_vkQueueWaitIdle
    var create_image : PFN_vkCreateImage
    var destroy_image : PFN_vkDestroyImage
    var get_image_memory_requirements : PFN_vkGetImageMemoryRequirements
    var allocate_memory : PFN_vkAllocateMemory
    var free_memory : PFN_vkFreeMemory
    var bind_image_memory : PFN_vkBindImageMemory
    var create_image_view : PFN_vkCreateImageView
    var destroy_image_view : PFN_vkDestroyImageView
    var create_render_pass : PFN_vkCreateRenderPass
    var destroy_render_pass : PFN_vkDestroyRenderPass
    var create_framebuffer : PFN_vkCreateFramebuffer
    var destroy_framebuffer : PFN_vkDestroyFramebuffer
    var create_command_pool : PFN_vkCreateCommandPool
    var destroy_command_pool : PFN_vkDestroyCommandPool
    var allocate_command_buffers : PFN_vkAllocateCommandBuffers
    var begin_command_buffer : PFN_vkBeginCommandBuffer
    var end_command_buffer : PFN_vkEndCommandBuffer
    var cmd_pipeline_barrier : PFN_vkCmdPipelineBarrier
    var cmd_begin_render_pass : PFN_vkCmdBeginRenderPass
    var cmd_end_render_pass : PFN_vkCmdEndRenderPass
    var cmd_copy_image_to_buffer : PFN_vkCmdCopyImageToBuffer
    var create_buffer : PFN_vkCreateBuffer
    var destroy_buffer : PFN_vkDestroyBuffer
    var get_buffer_memory_requirements : PFN_vkGetBufferMemoryRequirements
    var bind_buffer_memory : PFN_vkBindBufferMemory
    var create_fence : PFN_vkCreateFence
    var destroy_fence : PFN_vkDestroyFence
    var reset_fences : PFN_vkResetFences
    var queue_submit : PFN_vkQueueSubmit
    var wait_for_fences : PFN_vkWaitForFences
    var map_memory : PFN_vkMapMemory
    var unmap_memory : PFN_vkUnmapMemory
    var invalidate_mapped_memory_ranges : PFN_vkInvalidateMappedMemoryRanges
    var create_shader_module : PFN_vkCreateShaderModule
    var destroy_shader_module : PFN_vkDestroyShaderModule
    var create_pipeline_layout : PFN_vkCreatePipelineLayout
    var destroy_pipeline_layout : PFN_vkDestroyPipelineLayout
    var create_graphics_pipelines : PFN_vkCreateGraphicsPipelines
    var destroy_pipeline : PFN_vkDestroyPipeline
    var cmd_bind_pipeline : PFN_vkCmdBindPipeline
    var cmd_push_constants : PFN_vkCmdPushConstants
    var cmd_draw : PFN_vkCmdDraw
    var cmd_bind_vertex_buffers : PFN_vkCmdBindVertexBuffers
    var cmd_bind_index_buffer : PFN_vkCmdBindIndexBuffer
    var cmd_draw_indexed : PFN_vkCmdDrawIndexed
    var cmd_set_viewport : PFN_vkCmdSetViewport
    var cmd_set_scissor : PFN_vkCmdSetScissor
    var flush_mapped_memory_ranges : PFN_vkFlushMappedMemoryRanges
    var create_sampler : PFN_vkCreateSampler
    var destroy_sampler : PFN_vkDestroySampler
    var create_descriptor_set_layout : PFN_vkCreateDescriptorSetLayout
    var destroy_descriptor_set_layout : PFN_vkDestroyDescriptorSetLayout
    var create_descriptor_pool : PFN_vkCreateDescriptorPool
    var destroy_descriptor_pool : PFN_vkDestroyDescriptorPool
    var allocate_descriptor_sets : PFN_vkAllocateDescriptorSets
    var update_descriptor_sets : PFN_vkUpdateDescriptorSets
    var cmd_bind_descriptor_sets : PFN_vkCmdBindDescriptorSets
    var cmd_copy_buffer_to_image : PFN_vkCmdCopyBufferToImage
    var create_swapchain : PFN_vkCreateSwapchainKHR
    var destroy_swapchain : PFN_vkDestroySwapchainKHR
    var get_swapchain_images : PFN_vkGetSwapchainImagesKHR
    var acquire_next_image : PFN_vkAcquireNextImageKHR
    var queue_present : PFN_vkQueuePresentKHR
    var create_semaphore : PFN_vkCreateSemaphore
    var destroy_semaphore : PFN_vkDestroySemaphore
}

func vk_load_device_functions(out : &mut VkDeviceFunctions, loader : &VkLoader,
                              device : *mut void, instance : *mut void) {
    out.destroy_device = device_proc_or_null(loader, device, "vkDestroyDevice\0" as *char) as PFN_vkDestroyDevice
    // Core teardown fallback: get the device destructor from the instance or
    // loader if vkGetDeviceProcAddr does not provide it.
    if(out.destroy_device == null) {
        var from_instance = instance_proc_or_null(loader, instance, "vkDestroyDevice\0" as *char)
        if(from_instance != null) {
            out.destroy_device = from_instance as PFN_vkDestroyDevice
        } else {
            var from_loader = loader_symbol_or_null(loader, "vkDestroyDevice\0" as *char)
            if(from_loader != null) { out.destroy_device = from_loader as PFN_vkDestroyDevice }
        }
    }
    out.get_device_queue = device_proc_or_null(loader, device, "vkGetDeviceQueue\0" as *char) as PFN_vkGetDeviceQueue
    out.device_wait_idle = device_proc_or_null(loader, device, "vkDeviceWaitIdle\0" as *char) as PFN_vkDeviceWaitIdle
    if(out.device_wait_idle == null) {
        var from_instance = instance_proc_or_null(loader, instance, "vkDeviceWaitIdle\0" as *char)
        if(from_instance != null) {
            out.device_wait_idle = from_instance as PFN_vkDeviceWaitIdle
        } else {
            var from_loader = loader_symbol_or_null(loader, "vkDeviceWaitIdle\0" as *char)
            if(from_loader != null) { out.device_wait_idle = from_loader as PFN_vkDeviceWaitIdle }
        }
    }
    out.queue_wait_idle = device_proc_or_null(loader, device, "vkQueueWaitIdle\0" as *char) as PFN_vkQueueWaitIdle
    out.create_image = device_proc_or_null(loader, device, "vkCreateImage\0" as *char) as PFN_vkCreateImage
    out.destroy_image = device_proc_or_null(loader, device, "vkDestroyImage\0" as *char) as PFN_vkDestroyImage
    out.get_image_memory_requirements = device_proc_or_null(loader, device, "vkGetImageMemoryRequirements\0" as *char) as PFN_vkGetImageMemoryRequirements
    out.allocate_memory = device_proc_or_null(loader, device, "vkAllocateMemory\0" as *char) as PFN_vkAllocateMemory
    out.free_memory = device_proc_or_null(loader, device, "vkFreeMemory\0" as *char) as PFN_vkFreeMemory
    out.bind_image_memory = device_proc_or_null(loader, device, "vkBindImageMemory\0" as *char) as PFN_vkBindImageMemory
    out.create_image_view = device_proc_or_null(loader, device, "vkCreateImageView\0" as *char) as PFN_vkCreateImageView
    out.destroy_image_view = device_proc_or_null(loader, device, "vkDestroyImageView\0" as *char) as PFN_vkDestroyImageView
    out.create_render_pass = device_proc_or_null(loader, device, "vkCreateRenderPass\0" as *char) as PFN_vkCreateRenderPass
    out.destroy_render_pass = device_proc_or_null(loader, device, "vkDestroyRenderPass\0" as *char) as PFN_vkDestroyRenderPass
    out.create_framebuffer = device_proc_or_null(loader, device, "vkCreateFramebuffer\0" as *char) as PFN_vkCreateFramebuffer
    out.destroy_framebuffer = device_proc_or_null(loader, device, "vkDestroyFramebuffer\0" as *char) as PFN_vkDestroyFramebuffer
    out.create_command_pool = device_proc_or_null(loader, device, "vkCreateCommandPool\0" as *char) as PFN_vkCreateCommandPool
    out.destroy_command_pool = device_proc_or_null(loader, device, "vkDestroyCommandPool\0" as *char) as PFN_vkDestroyCommandPool
    out.allocate_command_buffers = device_proc_or_null(loader, device, "vkAllocateCommandBuffers\0" as *char) as PFN_vkAllocateCommandBuffers
    out.begin_command_buffer = device_proc_or_null(loader, device, "vkBeginCommandBuffer\0" as *char) as PFN_vkBeginCommandBuffer
    out.end_command_buffer = device_proc_or_null(loader, device, "vkEndCommandBuffer\0" as *char) as PFN_vkEndCommandBuffer
    out.cmd_pipeline_barrier = device_proc_or_null(loader, device, "vkCmdPipelineBarrier\0" as *char) as PFN_vkCmdPipelineBarrier
    out.cmd_begin_render_pass = device_proc_or_null(loader, device, "vkCmdBeginRenderPass\0" as *char) as PFN_vkCmdBeginRenderPass
    out.cmd_end_render_pass = device_proc_or_null(loader, device, "vkCmdEndRenderPass\0" as *char) as PFN_vkCmdEndRenderPass
    out.cmd_copy_image_to_buffer = device_proc_or_null(loader, device, "vkCmdCopyImageToBuffer\0" as *char) as PFN_vkCmdCopyImageToBuffer
    out.create_buffer = device_proc_or_null(loader, device, "vkCreateBuffer\0" as *char) as PFN_vkCreateBuffer
    out.destroy_buffer = device_proc_or_null(loader, device, "vkDestroyBuffer\0" as *char) as PFN_vkDestroyBuffer
    out.get_buffer_memory_requirements = device_proc_or_null(loader, device, "vkGetBufferMemoryRequirements\0" as *char) as PFN_vkGetBufferMemoryRequirements
    out.bind_buffer_memory = device_proc_or_null(loader, device, "vkBindBufferMemory\0" as *char) as PFN_vkBindBufferMemory
    out.create_fence = device_proc_or_null(loader, device, "vkCreateFence\0" as *char) as PFN_vkCreateFence
    out.destroy_fence = device_proc_or_null(loader, device, "vkDestroyFence\0" as *char) as PFN_vkDestroyFence
    out.reset_fences = device_proc_or_null(loader, device, "vkResetFences\0" as *char) as PFN_vkResetFences
    out.queue_submit = device_proc_or_null(loader, device, "vkQueueSubmit\0" as *char) as PFN_vkQueueSubmit
    out.wait_for_fences = device_proc_or_null(loader, device, "vkWaitForFences\0" as *char) as PFN_vkWaitForFences
    out.map_memory = device_proc_or_null(loader, device, "vkMapMemory\0" as *char) as PFN_vkMapMemory
    out.unmap_memory = device_proc_or_null(loader, device, "vkUnmapMemory\0" as *char) as PFN_vkUnmapMemory
    out.invalidate_mapped_memory_ranges = device_proc_or_null(loader, device, "vkInvalidateMappedMemoryRanges\0" as *char) as PFN_vkInvalidateMappedMemoryRanges
    out.create_shader_module = device_proc_or_null(loader, device, "vkCreateShaderModule\0" as *char) as PFN_vkCreateShaderModule
    out.destroy_shader_module = device_proc_or_null(loader, device, "vkDestroyShaderModule\0" as *char) as PFN_vkDestroyShaderModule
    out.create_pipeline_layout = device_proc_or_null(loader, device, "vkCreatePipelineLayout\0" as *char) as PFN_vkCreatePipelineLayout
    out.destroy_pipeline_layout = device_proc_or_null(loader, device, "vkDestroyPipelineLayout\0" as *char) as PFN_vkDestroyPipelineLayout
    out.create_graphics_pipelines = device_proc_or_null(loader, device, "vkCreateGraphicsPipelines\0" as *char) as PFN_vkCreateGraphicsPipelines
    out.destroy_pipeline = device_proc_or_null(loader, device, "vkDestroyPipeline\0" as *char) as PFN_vkDestroyPipeline
    out.cmd_bind_pipeline = device_proc_or_null(loader, device, "vkCmdBindPipeline\0" as *char) as PFN_vkCmdBindPipeline
    out.cmd_push_constants = device_proc_or_null(loader, device, "vkCmdPushConstants\0" as *char) as PFN_vkCmdPushConstants
    out.cmd_draw = device_proc_or_null(loader, device, "vkCmdDraw\0" as *char) as PFN_vkCmdDraw
    out.cmd_bind_vertex_buffers = device_proc_or_null(loader, device, "vkCmdBindVertexBuffers\0" as *char) as PFN_vkCmdBindVertexBuffers
    out.cmd_bind_index_buffer = device_proc_or_null(loader, device, "vkCmdBindIndexBuffer\0" as *char) as PFN_vkCmdBindIndexBuffer
    out.cmd_draw_indexed = device_proc_or_null(loader, device, "vkCmdDrawIndexed\0" as *char) as PFN_vkCmdDrawIndexed
    out.cmd_set_viewport = device_proc_or_null(loader, device, "vkCmdSetViewport\0" as *char) as PFN_vkCmdSetViewport
    out.cmd_set_scissor = device_proc_or_null(loader, device, "vkCmdSetScissor\0" as *char) as PFN_vkCmdSetScissor
    out.flush_mapped_memory_ranges = device_proc_or_null(loader, device, "vkFlushMappedMemoryRanges\0" as *char) as PFN_vkFlushMappedMemoryRanges
    out.create_sampler = device_proc_or_null(loader, device, "vkCreateSampler\0" as *char) as PFN_vkCreateSampler
    out.destroy_sampler = device_proc_or_null(loader, device, "vkDestroySampler\0" as *char) as PFN_vkDestroySampler
    out.create_descriptor_set_layout = device_proc_or_null(loader, device, "vkCreateDescriptorSetLayout\0" as *char) as PFN_vkCreateDescriptorSetLayout
    out.destroy_descriptor_set_layout = device_proc_or_null(loader, device, "vkDestroyDescriptorSetLayout\0" as *char) as PFN_vkDestroyDescriptorSetLayout
    out.create_descriptor_pool = device_proc_or_null(loader, device, "vkCreateDescriptorPool\0" as *char) as PFN_vkCreateDescriptorPool
    out.destroy_descriptor_pool = device_proc_or_null(loader, device, "vkDestroyDescriptorPool\0" as *char) as PFN_vkDestroyDescriptorPool
    out.allocate_descriptor_sets = device_proc_or_null(loader, device, "vkAllocateDescriptorSets\0" as *char) as PFN_vkAllocateDescriptorSets
    out.update_descriptor_sets = device_proc_or_null(loader, device, "vkUpdateDescriptorSets\0" as *char) as PFN_vkUpdateDescriptorSets
    out.cmd_bind_descriptor_sets = device_proc_or_null(loader, device, "vkCmdBindDescriptorSets\0" as *char) as PFN_vkCmdBindDescriptorSets
    out.cmd_copy_buffer_to_image = device_proc_or_null(loader, device, "vkCmdCopyBufferToImage\0" as *char) as PFN_vkCmdCopyBufferToImage
    out.create_swapchain = device_proc_or_null(loader, device, "vkCreateSwapchainKHR\0" as *char) as PFN_vkCreateSwapchainKHR
    out.destroy_swapchain = device_proc_or_null(loader, device, "vkDestroySwapchainKHR\0" as *char) as PFN_vkDestroySwapchainKHR
    out.get_swapchain_images = device_proc_or_null(loader, device, "vkGetSwapchainImagesKHR\0" as *char) as PFN_vkGetSwapchainImagesKHR
    out.acquire_next_image = device_proc_or_null(loader, device, "vkAcquireNextImageKHR\0" as *char) as PFN_vkAcquireNextImageKHR
    out.queue_present = device_proc_or_null(loader, device, "vkQueuePresentKHR\0" as *char) as PFN_vkQueuePresentKHR
    out.create_semaphore = device_proc_or_null(loader, device, "vkCreateSemaphore\0" as *char) as PFN_vkCreateSemaphore
    out.destroy_semaphore = device_proc_or_null(loader, device, "vkDestroySemaphore\0" as *char) as PFN_vkDestroySemaphore
}

// Exact case-sensitive extension-name match over an enumerated list.
func vk_extension_present(props : *VkExtensionProperties, count : u32, name : *char) : bool {
    var i : u32 = 0u32
    while(i < count) {
        var j : size_t = 0u
        while(true) {
            var a = unsafe(props[i as usize].extension_name[j as usize])
            var b = unsafe(name[j])
            if(a != b) { break }
            if(a == 0 as char) { return true }
            j = j + 1u
        }
        i = i + 1u32
    }
    return false
}

// Layout guard for the P9.3 surface/swapchain records. As with the probe and
// offscreen guards, a mismatch fails closed instead of handing guessed memory
// to the loader.
public func vulkan_swapchain_layout_ok() : bool {
    if(sizeof(*void) != 8) { return false }
    if(sizeof(VkExtensionProperties) != 260) { return false }
    if(sizeof(VkSurfaceCapabilitiesKHR) != 52) { return false }
    if(sizeof(VkSurfaceFormatKHR) != 8) { return false }
    if(sizeof(VkSwapchainCreateInfoKHR) != 104) { return false }
    if(sizeof(VkPresentInfoKHR) != 64) { return false }
    if(sizeof(VkHeadlessSurfaceCreateInfoEXT) != 24) { return false }
    if(sizeof(VkSemaphoreCreateInfo) != 24) { return false }
    if(offsetof(VkExtensionProperties, spec_version) != 256) { return false }
    if(offsetof(VkSurfaceCapabilitiesKHR, current_extent) != 8) { return false }
    if(offsetof(VkSurfaceCapabilitiesKHR, min_image_extent) != 16) { return false }
    if(offsetof(VkSurfaceCapabilitiesKHR, max_image_extent) != 24) { return false }
    if(offsetof(VkSurfaceCapabilitiesKHR, max_image_array_layers) != 32) { return false }
    if(offsetof(VkSurfaceCapabilitiesKHR, supported_transforms) != 36) { return false }
    if(offsetof(VkSurfaceCapabilitiesKHR, current_transform) != 40) { return false }
    if(offsetof(VkSurfaceCapabilitiesKHR, supported_composite_alpha) != 44) { return false }
    if(offsetof(VkSurfaceCapabilitiesKHR, supported_usage_flags) != 48) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, surface) != 24) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, image_extent) != 44) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, image_usage) != 56) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, queue_family_index_count) != 64) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, p_queue_family_indices) != 72) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, pre_transform) != 80) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, composite_alpha) != 84) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, present_mode) != 88) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, clipped) != 92) { return false }
    if(offsetof(VkSwapchainCreateInfoKHR, old_swapchain) != 96) { return false }
    if(offsetof(VkPresentInfoKHR, p_wait_semaphores) != 24) { return false }
    if(offsetof(VkPresentInfoKHR, swapchain_count) != 32) { return false }
    if(offsetof(VkPresentInfoKHR, p_swapchains) != 40) { return false }
    if(offsetof(VkPresentInfoKHR, p_image_indices) != 48) { return false }
    if(offsetof(VkPresentInfoKHR, p_results) != 56) { return false }
    return true
}

// Layout guard for the P9.4 native-window surface records. Both create-info
// structs are 40 bytes on LP64: u32 sType, pad, pointer pNext, u32 flags, pad,
// then two pointer-sized handle fields. A mismatch fails closed rather than
// handing a guessed display/surface record to the loader.
public func vulkan_window_layout_ok() : bool {
    if(sizeof(*void) != 8) { return false }
    if(sizeof(VkWaylandSurfaceCreateInfoKHR) != 40) { return false }
    if(sizeof(VkXlibSurfaceCreateInfoKHR) != 40) { return false }
    if(sizeof(VkWin32SurfaceCreateInfoKHR) != 40) { return false }
    if(offsetof(VkWaylandSurfaceCreateInfoKHR, p_next) != 8) { return false }
    if(offsetof(VkWaylandSurfaceCreateInfoKHR, flags) != 16) { return false }
    if(offsetof(VkWaylandSurfaceCreateInfoKHR, p_display) != 24) { return false }
    if(offsetof(VkWaylandSurfaceCreateInfoKHR, p_surface) != 32) { return false }
    if(offsetof(VkXlibSurfaceCreateInfoKHR, p_next) != 8) { return false }
    if(offsetof(VkXlibSurfaceCreateInfoKHR, flags) != 16) { return false }
    if(offsetof(VkXlibSurfaceCreateInfoKHR, dpy) != 24) { return false }
    if(offsetof(VkXlibSurfaceCreateInfoKHR, window) != 32) { return false }
    if(offsetof(VkWin32SurfaceCreateInfoKHR, p_next) != 8) { return false }
    if(offsetof(VkWin32SurfaceCreateInfoKHR, flags) != 16) { return false }
    if(offsetof(VkWin32SurfaceCreateInfoKHR, hinstance) != 24) { return false }
    if(offsetof(VkWin32SurfaceCreateInfoKHR, hwnd) != 32) { return false }
    return true
}

// Layout guard for the P9.5a graphics-pipeline records. Every struct is laid
// out for 64-bit System V / LP64 (Linux/BSD); a mismatch fails closed rather
// than handing a guessed shader-module/pipeline record to the loader.
public func vulkan_pipeline_layout_ok() : bool {
    if(sizeof(*void) != 8) { return false }
    if(sizeof(VkShaderModuleCreateInfo) != 40) { return false }
    if(sizeof(VkPipelineShaderStageCreateInfo) != 48) { return false }
    if(sizeof(VkPipelineVertexInputStateCreateInfo) != 48) { return false }
    if(sizeof(VkPipelineInputAssemblyStateCreateInfo) != 32) { return false }
    if(sizeof(VkViewport) != 24) { return false }
    if(sizeof(VkRect2D) != 16) { return false }
    if(sizeof(VkPipelineViewportStateCreateInfo) != 48) { return false }
    if(sizeof(VkPipelineRasterizationStateCreateInfo) != 64) { return false }
    if(sizeof(VkPipelineMultisampleStateCreateInfo) != 48) { return false }
    if(sizeof(VkPipelineDepthStencilStateCreateInfo) != 104) { return false }
    if(sizeof(VkPipelineColorBlendAttachmentState) != 32) { return false }
    if(sizeof(VkPipelineColorBlendStateCreateInfo) != 56) { return false }
    if(sizeof(VkPushConstantRange) != 12) { return false }
    if(sizeof(VkPipelineLayoutCreateInfo) != 48) { return false }
    if(sizeof(VkGraphicsPipelineCreateInfo) != 144) { return false }

    if(offsetof(VkShaderModuleCreateInfo, p_next) != 8) { return false }
    if(offsetof(VkShaderModuleCreateInfo, flags) != 16) { return false }
    if(offsetof(VkShaderModuleCreateInfo, code_size) != 24) { return false }
    if(offsetof(VkShaderModuleCreateInfo, p_code) != 32) { return false }
    if(offsetof(VkPipelineShaderStageCreateInfo, stage) != 20) { return false }
    if(offsetof(VkPipelineShaderStageCreateInfo, module) != 24) { return false }
    if(offsetof(VkPipelineShaderStageCreateInfo, p_name) != 32) { return false }
    if(offsetof(VkPipelineShaderStageCreateInfo, p_specialization_info) != 40) { return false }
    if(offsetof(VkPipelineVertexInputStateCreateInfo, vertex_binding_description_count) != 20) { return false }
    if(offsetof(VkPipelineVertexInputStateCreateInfo, p_vertex_binding_descriptions) != 24) { return false }
    if(offsetof(VkPipelineVertexInputStateCreateInfo, vertex_attribute_description_count) != 32) { return false }
    if(offsetof(VkPipelineVertexInputStateCreateInfo, p_vertex_attribute_descriptions) != 40) { return false }
    if(offsetof(VkPipelineInputAssemblyStateCreateInfo, topology) != 20) { return false }
    if(offsetof(VkPipelineInputAssemblyStateCreateInfo, primitive_restart_enable) != 24) { return false }
    if(offsetof(VkPipelineViewportStateCreateInfo, viewport_count) != 20) { return false }
    if(offsetof(VkPipelineViewportStateCreateInfo, p_viewports) != 24) { return false }
    if(offsetof(VkPipelineViewportStateCreateInfo, scissor_count) != 32) { return false }
    if(offsetof(VkPipelineViewportStateCreateInfo, p_scissors) != 40) { return false }
    if(offsetof(VkPipelineRasterizationStateCreateInfo, polygon_mode) != 28) { return false }
    if(offsetof(VkPipelineRasterizationStateCreateInfo, cull_mode) != 32) { return false }
    if(offsetof(VkPipelineRasterizationStateCreateInfo, front_face) != 36) { return false }
    if(offsetof(VkPipelineRasterizationStateCreateInfo, line_width) != 56) { return false }
    if(offsetof(VkPipelineMultisampleStateCreateInfo, rasterization_samples) != 20) { return false }
    if(offsetof(VkPipelineMultisampleStateCreateInfo, sample_shading_enable) != 24) { return false }
    if(offsetof(VkPipelineDepthStencilStateCreateInfo, depth_test_enable) != 20) { return false }
    if(offsetof(VkPipelineDepthStencilStateCreateInfo, depth_compare_op) != 28) { return false }
    if(offsetof(VkPipelineColorBlendAttachmentState, color_write_mask) != 28) { return false }
    if(offsetof(VkPipelineColorBlendStateCreateInfo, attachment_count) != 28) { return false }
    if(offsetof(VkPipelineColorBlendStateCreateInfo, p_attachments) != 32) { return false }
    if(offsetof(VkPipelineColorBlendStateCreateInfo, blend_constants) != 40) { return false }
    if(offsetof(VkPushConstantRange, size) != 8) { return false }
    if(offsetof(VkPipelineLayoutCreateInfo, set_layout_count) != 20) { return false }
    if(offsetof(VkPipelineLayoutCreateInfo, p_set_layouts) != 24) { return false }
    if(offsetof(VkPipelineLayoutCreateInfo, push_constant_range_count) != 32) { return false }
    if(offsetof(VkPipelineLayoutCreateInfo, p_push_constant_ranges) != 40) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, stage_count) != 20) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_stages) != 24) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_vertex_input_state) != 32) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_input_assembly_state) != 40) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_tessellation_state) != 48) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_viewport_state) != 56) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_rasterization_state) != 64) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_multisample_state) != 72) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_depth_stencil_state) != 80) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_color_blend_state) != 88) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, p_dynamic_state) != 96) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, layout) != 104) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, render_pass) != 112) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, subpass) != 120) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, base_pipeline_handle) != 128) { return false }
    if(offsetof(VkGraphicsPipelineCreateInfo, base_pipeline_index) != 136) { return false }
    return true
}

// ── shared physical-device selection (P9.5a) ────────────────────────────────

const VK_SELECT_AUTO : i32 = 0i32
const VK_SELECT_HARDWARE : i32 = 1i32
const VK_SELECT_SOFTWARE : i32 = 2i32
const VK_SELECT_INDEX : i32 = 3i32

// A selected physical device plus the facts the primitives report. The
// selection policy is shared so the pipeline cannot drift from the offscreen
// path: auto prefers hardware but may use software only when allowed, explicit
// hardware/software filter by kind, and index selects the enumerated device.
struct VkPhysicalDeviceSelection {
    var chosen : *mut void
    var index : u32
    var properties : VkPhysicalDeviceProperties
    var memory : VkPhysicalDeviceMemoryProperties
    var queue_count : u32
    var graphics_family : u32
    var graphics_queues : u32
    var software : bool
}

func vulkan_select_physical_device(devices : *mut *mut void, device_count : u32,
                                   get_props : PFN_vkGetPhysicalDeviceProperties,
                                   get_queues : PFN_vkGetPhysicalDeviceQueueFamilyProperties,
                                   get_memory : PFN_vkGetPhysicalDeviceMemoryProperties,
                                   selection : i32, device_index : u32,
                                   allow_software : bool) : VkPhysicalDeviceSelection {
    var out = zeroed<VkPhysicalDeviceSelection>()
    var best_score : i32 = -1i32
    var i : u32 = 0u32
    while(i < device_count) {
        var props = zeroed<VkPhysicalDeviceProperties>()
        var queues = zeroed<[32]VkQueueFamilyProperties>()
        var queue_count : u32 = VK_PROBE_MAX_QUEUE_FAMILIES
        var family : u32 = 0u32
        var family_queues : u32 = 0u32
        var device = unsafe(devices[i as usize])
        unsafe { get_props(device, &raw mut props) }
        var software = (props.device_type == VkPhysicalDeviceType.Cpu) ||
                       name_is_software(&raw mut props.device_name[0])
        var eligible = true
        if(selection == VK_SELECT_INDEX) {
            if(i != device_index) { eligible = false }
        } else if(selection == VK_SELECT_HARDWARE) {
            if(software) { eligible = false }
        } else if(selection == VK_SELECT_SOFTWARE) {
            if(!software) { eligible = false }
        } else if(software && !allow_software) {
            eligible = false
        }
        if(eligible) {
            unsafe { get_queues(device, &raw mut queue_count, null) }
            if(queue_count > VK_PROBE_MAX_QUEUE_FAMILIES) { queue_count = VK_PROBE_MAX_QUEUE_FAMILIES }
            if(queue_count == 0u32) {
                eligible = false
            } else {
                unsafe { get_queues(device, &raw mut queue_count, &raw mut queues[0]) }
                var q : u32 = 0u32
                var found = false
                while(q < queue_count) {
                    var qf = unsafe(queues[q as usize])
                    if((qf.queue_flags & VK_QUEUE_GRAPHICS_BIT) != 0u32) {
                        family = q
                        family_queues = qf.queue_count
                        found = true
                        q = queue_count
                    } else {
                        q = q + 1u32
                    }
                }
                if(!found) { eligible = false }
            }
        }
        if(eligible) {
            var score : i32
            if(software) { score = 0i32 } else { score = 1i32 }
            if(props.device_type == VkPhysicalDeviceType.IntegratedGpu) {
                if(software) { score = 0i32 } else { score = 3i32 }
            }
            if(props.device_type == VkPhysicalDeviceType.DiscreteGpu) {
                if(software) { score = 0i32 } else { score = 4i32 }
            }
            if(props.device_type == VkPhysicalDeviceType.VirtualGpu) {
                if(software) { score = 0i32 } else { score = 2i32 }
            }
            if(selection == VK_SELECT_INDEX) { score = 1000i32 }
            if(score > best_score) {
                best_score = score
                out.chosen = device
                out.index = i
                out.properties = props
                out.queue_count = queue_count
                out.graphics_family = family
                out.graphics_queues = family_queues
                out.software = software
            }
        }
        i = i + 1u32
    }
    if(out.chosen != null) {
        unsafe { get_memory(out.chosen, &raw mut out.memory) }
    }
    return out
}

} // namespace ui_gpu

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
    InstanceCreateInfo = 1,
    DeviceQueueCreateInfo = 2,
    DeviceCreateInfo = 3,
    SubmitInfo = 4,
    MemoryAllocateInfo = 5,
    MappedMemoryRange = 6,
    FenceCreateInfo = 8,
    BufferCreateInfo = 12,
    ImageCreateInfo = 14,
    ImageViewCreateInfo = 15,
    FramebufferCreateInfo = 37,
    RenderPassCreateInfo = 38,
    CommandPoolCreateInfo = 39,
    CommandBufferAllocateInfo = 40,
    CommandBufferBeginInfo = 42,
    RenderPassBeginInfo = 43,
    ImageMemoryBarrier = 45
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

const VK_FORMAT_R8G8B8A8_UNORM : u32 = 37u32
const VK_FORMAT_B8G8R8A8_UNORM : u32 = 44u32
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
const VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT : VkAccessFlags = 0x00000400u32
const VK_ACCESS_TRANSFER_READ_BIT : VkAccessFlags = 0x00000800u32
const VK_ACCESS_TRANSFER_WRITE_BIT : VkAccessFlags = 0x00001000u32

const VK_BUFFER_USAGE_TRANSFER_DST_BIT : VkFlags = 0x00000002u32
const VK_COMMAND_POOL_CREATE_TRANSIENT_BIT : VkFlags = 0x00000001u32
const VK_COMMAND_BUFFER_LEVEL_PRIMARY : u32 = 0u32
const VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT : VkFlags = 0x00000001u32
const VK_FENCE_CREATE_SIGNALED_BIT : VkFlags = 0x00000001u32
const VK_DEPENDENCY_BY_REGION_BIT : VkFlags = 0x00000001u32

const VK_QUEUE_FAMILY_IGNORED : u32 = 0xFFFFFFFFu32
const VK_FENCE_TIMEOUT_NS : u64 = 5000000000u64
const VK_TRUE : VkBool32 = 1u32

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

func resolve_loader_symbol(loader : &VkLoader, name : *char) : Result<*mut void, VkLoadError> {
    var raw : *mut void = null
    comptime if(def.linux || def.freebsd) {
        unsafe { raw = dlsym(loader.handle, name) }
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

} // namespace ui_gpu

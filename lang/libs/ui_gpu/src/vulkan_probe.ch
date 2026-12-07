// P3.10 Vulkan loader probe binding. The C shim never includes Vulkan headers
// and only dlopen()s the loader; see src/vulkan_probe.c for the contract.
using std::Option;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

// Keep this layout in lock-step with UiGpuVkDevice in vulkan_probe.c.
@repr("C")
struct VkProbeDevice {
    var device_index : u32
    var device_type : u32
    var api_version : u32
    var driver_version : u32
    var vendor_id : u32
    var device_id : u32
    var queue_family_count : u32
    var graphics_queue_family : i32
    var compute_queue_family : i32
    var transfer_queue_family : i32
    var graphics_queues : u32
    var compute_queues : u32
    var transfer_queues : u32
    var timestamp_valid_bits : u32
    var max_image_dimension_2d : u32
    var max_framebuffer_width : u32
    var max_framebuffer_height : u32
    var max_color_attachments : u32
    var max_sampler_anisotropy : float
    var memory_heap_count : u32
    var total_memory : u64
    var device_local_memory : u64
    var is_software : u32
    var device_name : [256]char
}

// Keep this layout in lock-step with UiGpuVkProbe in vulkan_probe.c.
@repr("C")
struct VkProbeResult {
    var status : i32
    var loader_api_version : u32
    var instance_count : u32
    var device_count : u32
    var device_total : u32
    var loader_name : [128]char
    var message : [256]char
}

@extern @no_mangle
func ui_gpu_vk_probe(out : *mut VkProbeResult, devices : *mut VkProbeDevice, max_devices : u32) : i32

const VK_PROBE_MAX_DEVICES : u32 = 8u32
const VK_STATUS_OK : i32 = 0
const VK_STATUS_LOADER_UNAVAILABLE : i32 = 1
const VK_STATUS_INSTANCE_FAILED : i32 = 2
const VK_STATUS_ENUMERATE_FAILED : i32 = 3
const VK_STATUS_NO_DEVICE : i32 = 4
const VK_STATUS_UNSUPPORTED : i32 = 5
const VK_STATUS_INTERNAL : i32 = 6

func c_string(buf : *mut char) : string {
    return unsafe(string.make_no_len(buf))
}

func c_status(status : i32) : GpuProbeStatus {
    if(status == VK_STATUS_OK) { return GpuProbeStatus.Ok }
    if(status == VK_STATUS_LOADER_UNAVAILABLE) { return GpuProbeStatus.LoaderUnavailable }
    if(status == VK_STATUS_INSTANCE_FAILED) { return GpuProbeStatus.InstanceFailed }
    if(status == VK_STATUS_ENUMERATE_FAILED) { return GpuProbeStatus.EnumerateFailed }
    if(status == VK_STATUS_NO_DEVICE) { return GpuProbeStatus.NoDevice }
    if(status == VK_STATUS_UNSUPPORTED) { return GpuProbeStatus.UnsupportedPlatform }
    return GpuProbeStatus.InternalError
}

func c_device_kind(type : u32, is_software : bool) : GpuDeviceKind {
    if(is_software || type == 4u32) { return GpuDeviceKind.Software }
    if(type == 1u32) { return GpuDeviceKind.Integrated }
    if(type == 2u32) { return GpuDeviceKind.Discrete }
    if(type == 3u32) { return GpuDeviceKind.Virtual }
    return GpuDeviceKind.Other
}

func c_api_major(version : u32) : u32 { return version >> 22u }
func c_api_minor(version : u32) : u32 { return (version >> 12u) & 0x3ffu }
func c_api_patch(version : u32) : u32 { return version & 0xfffu }

func map_device(src : &VkProbeDevice) : GpuDeviceInfo {
    var software = src.is_software != 0u32
    return GpuDeviceInfo {
        index : src.device_index,
        kind : c_device_kind(src.device_type, software),
        name : c_string(&raw mut src.device_name[0]),
        api_version : src.api_version,
        api_major : c_api_major(src.api_version),
        api_minor : c_api_minor(src.api_version),
        api_patch : c_api_patch(src.api_version),
        driver_version : src.driver_version,
        vendor_id : src.vendor_id,
        device_id : src.device_id,
        queue_family_count : src.queue_family_count,
        graphics_queue_family : src.graphics_queue_family,
        compute_queue_family : src.compute_queue_family,
        transfer_queue_family : src.transfer_queue_family,
        graphics_queues : src.graphics_queues,
        compute_queues : src.compute_queues,
        transfer_queues : src.transfer_queues,
        timestamp_valid_bits : src.timestamp_valid_bits,
        max_image_dimension_2d : src.max_image_dimension_2d,
        max_framebuffer_width : src.max_framebuffer_width,
        max_framebuffer_height : src.max_framebuffer_height,
        max_color_attachments : src.max_color_attachments,
        max_sampler_anisotropy : src.max_sampler_anisotropy,
        memory_heap_count : src.memory_heap_count,
        total_memory : src.total_memory,
        device_local_memory : src.device_local_memory,
        software : software
    }
}

// Run the real loader/ICD probe. It never creates a device or renders; on a
// loader-less machine it returns a typed LoaderUnavailable result.
func probe_fresh() : GpuProbe {
    var raw = zeroed<VkProbeResult>()
    var devices = zeroed<[8]VkProbeDevice>()
    var status = unsafe(ui_gpu_vk_probe(&raw mut raw, &raw mut devices[0], VK_PROBE_MAX_DEVICES))
    var out = GpuProbe.empty()
    out.status = c_status(status)
    out.loader_name = c_string(&raw mut raw.loader_name[0])
    out.loader_api_version = raw.loader_api_version
    out.loader_api_major = c_api_major(raw.loader_api_version)
    out.loader_api_minor = c_api_minor(raw.loader_api_version)
    out.loader_api_patch = c_api_patch(raw.loader_api_version)
    out.instance_count = raw.instance_count
    out.device_total = raw.device_total
    out.device_listed = raw.device_count
    var message = c_string(&raw mut raw.message[0])
    if(out.status != GpuProbeStatus.Ok && out.status != GpuProbeStatus.NoDevice) {
        out.error = Option.Some<GpuError>(probe_error(out.status, message))
    }
    var i = 0u32
    while(i < raw.device_count && i < VK_PROBE_MAX_DEVICES) {
        out.devices.push(map_device(&devices[i]))
        i = i + 1u32
    }
    // P3.11 owns device/swapchain/pipeline creation. Until then the probe is a
    // capability report only, and selection must not claim GPU rendering.
    out.renderer_implemented = false
    return out
}

} // namespace ui_gpu

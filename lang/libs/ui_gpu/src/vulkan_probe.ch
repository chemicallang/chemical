// P3.10/P9.1 Chemical-only Vulkan loader/device probe.
//
// The probe no longer calls a C shim: it uses the shared Chemical dynamic
// loader and Vulkan ABI subset in src/vulkan_dyn.ch. It never creates a device,
// swapchain, image or pipeline. Device type CPU/software (for example Mesa
// lavapipe) is reported as software; callers must not call that hardware
// acceleration.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

const VK_PROBE_MAX_DEVICES : u32 = 8u32

// ── small C-string helpers ──────────────────────────────────────────────────

func contains_ci(haystack : *char, needle : *char) : bool {
    if(haystack == null || needle == null) { return false }
    var h = haystack
    while(unsafe(h[0]) != '\0') {
        var i : size_t = 0u
        var matched = true
        while(unsafe(needle[i]) != '\0') {
            var a : u8 = unsafe(h[i]) as u8
            var b : u8 = unsafe(needle[i]) as u8
            if(a >= 'A' as u8 && a <= 'Z' as u8) { a = (a - ('A' as u8)) + ('a' as u8) }
            if(b >= 'A' as u8 && b <= 'Z' as u8) { b = (b - ('A' as u8)) + ('a' as u8) }
            if(a != b) { matched = false }
            if(!matched) { break }
            i = i + 1u
        }
        if(matched) { return true }
        unsafe { h = h + 1 }
    }
    return false
}

func name_is_software(name : *char) : bool {
    return contains_ci(name, "lavapipe\0" as *char) ||
           contains_ci(name, "llvmpipe\0" as *char) ||
           contains_ci(name, "swiftshader\0" as *char) ||
           contains_ci(name, "softpipe\0" as *char) ||
           contains_ci(name, "software\0" as *char)
}

func device_kind(type : VkPhysicalDeviceType, is_software : bool) : GpuDeviceKind {
    if(is_software || type == VkPhysicalDeviceType.Cpu) { return GpuDeviceKind.Software }
    if(type == VkPhysicalDeviceType.IntegratedGpu) { return GpuDeviceKind.Integrated }
    if(type == VkPhysicalDeviceType.DiscreteGpu) { return GpuDeviceKind.Discrete }
    if(type == VkPhysicalDeviceType.VirtualGpu) { return GpuDeviceKind.Virtual }
    return GpuDeviceKind.Other
}

func c_api_major(version : u32) : u32 { return version >> 22u32 }
func c_api_minor(version : u32) : u32 { return (version >> 12u32) & 0x3ffu32 }
func c_api_patch(version : u32) : u32 { return version & 0xfffu32 }

// ── device mapping ──────────────────────────────────────────────────────────

func map_device(index : u32, props : &VkPhysicalDeviceProperties,
                mem : &VkPhysicalDeviceMemoryProperties,
                queues : *VkQueueFamilyProperties, queue_count : u32) : GpuDeviceInfo {
    var graphics_family : u32 = VK_INVALID_QUEUE_FAMILY
    var compute_family : u32 = VK_INVALID_QUEUE_FAMILY
    var transfer_family : u32 = VK_INVALID_QUEUE_FAMILY
    var graphics_count : u32 = 0u32
    var compute_count : u32 = 0u32
    var transfer_count : u32 = 0u32
    var timestamp_bits : u32 = 0u32

    var i : u32 = 0u32
    while(i < queue_count) {
        var q = unsafe(queues[i as usize])
        if((q.queue_flags & VK_QUEUE_GRAPHICS_BIT) != 0u32) {
            if(graphics_family == VK_INVALID_QUEUE_FAMILY) {
                graphics_family = i
                graphics_count = q.queue_count
                timestamp_bits = q.timestamp_valid_bits
            }
        }
        if((q.queue_flags & VK_QUEUE_COMPUTE_BIT) != 0u32) {
            if(compute_family == VK_INVALID_QUEUE_FAMILY) {
                compute_family = i
                compute_count = q.queue_count
            }
        }
        if((q.queue_flags & VK_QUEUE_TRANSFER_BIT) != 0u32) {
            if(transfer_family == VK_INVALID_QUEUE_FAMILY) {
                transfer_family = i
                transfer_count = q.queue_count
            }
        }
        i = i + 1u32
    }
    if(graphics_family == VK_INVALID_QUEUE_FAMILY && queue_count > 0u32) {
        graphics_family = 0u32
        unsafe {
            graphics_count = queues[0].queue_count
            timestamp_bits = queues[0].timestamp_valid_bits
        }
    }
    if(compute_family == VK_INVALID_QUEUE_FAMILY && graphics_family != VK_INVALID_QUEUE_FAMILY) {
        compute_family = graphics_family
        compute_count = graphics_count
    }
    if(transfer_family == VK_INVALID_QUEUE_FAMILY && graphics_family != VK_INVALID_QUEUE_FAMILY) {
        transfer_family = graphics_family
        transfer_count = graphics_count
    }

    var total : u64 = 0u64
    var local : u64 = 0u64
    var heaps = mem.memory_heap_count
    if(heaps > VK_PROBE_MAX_MEMORY_HEAPS) { heaps = VK_PROBE_MAX_MEMORY_HEAPS }
    i = 0u32
    while(i < heaps) {
        var heap = mem.memory_heaps[i as usize]
        total = total + heap.size
        if((heap.flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) != 0u32) {
            local = local + heap.size
        }
        i = i + 1u32
    }

    var graphics_family_out : i32 = -1i32
    var compute_family_out : i32 = -1i32
    var transfer_family_out : i32 = -1i32
    if(graphics_family != VK_INVALID_QUEUE_FAMILY) { graphics_family_out = graphics_family as i32 }
    if(compute_family != VK_INVALID_QUEUE_FAMILY) { compute_family_out = compute_family as i32 }
    if(transfer_family != VK_INVALID_QUEUE_FAMILY) { transfer_family_out = transfer_family as i32 }

    var software = (props.device_type == VkPhysicalDeviceType.Cpu) ||
                   name_is_software(&raw props.device_name[0])
    var name = c_string(&raw props.device_name[0])
    return GpuDeviceInfo {
        index : index,
        kind : device_kind(props.device_type, software),
        name : name,
        api_version : props.api_version,
        api_major : c_api_major(props.api_version),
        api_minor : c_api_minor(props.api_version),
        api_patch : c_api_patch(props.api_version),
        driver_version : props.driver_version,
        vendor_id : props.vendor_id,
        device_id : props.device_id,
        queue_family_count : queue_count,
        graphics_queue_family : graphics_family_out,
        compute_queue_family : compute_family_out,
        transfer_queue_family : transfer_family_out,
        graphics_queues : graphics_count,
        compute_queues : compute_count,
        transfer_queues : transfer_count,
        timestamp_valid_bits : timestamp_bits,
        max_image_dimension_2d : props.limits.max_image_dimension_2d,
        max_framebuffer_width : props.limits.max_framebuffer_width,
        max_framebuffer_height : props.limits.max_framebuffer_height,
        max_color_attachments : props.limits.max_color_attachments,
        max_sampler_anisotropy : props.limits.max_sampler_anisotropy,
        memory_heap_count : mem.memory_heap_count,
        total_memory : total,
        device_local_memory : local,
        software : software
    }
}

func loader_detail(err : &VkLoadError) : string {
    switch(err) {
        UnsupportedPlatform() => return string("dlopen is unavailable on this platform")
        LoaderUnavailable(detail) => return string(detail.to_view())
        MissingSymbol(symbol) => {
            var msg = string("missing Vulkan symbol: ")
            msg.append_string(&symbol)
            return msg
        }
    }
}

func apply_load_error(out : &mut GpuProbe, err : &VkLoadError) {
    switch(err) {
        UnsupportedPlatform() => {
            out.status = GpuProbeStatus.UnsupportedPlatform
            out.error = Option.Some<GpuError>(GpuError.BackendUnsupported(GpuBackend.Auto))
        }
        LoaderUnavailable(_) => {
            var detail = loader_detail(err)
            out.status = GpuProbeStatus.LoaderUnavailable
            out.error = Option.Some<GpuError>(GpuError.LoaderUnavailable(detail))
        }
        MissingSymbol(_) => {
            var detail = loader_detail(err)
            out.status = GpuProbeStatus.LoaderUnavailable
            out.error = Option.Some<GpuError>(GpuError.LoaderUnavailable(detail))
        }
    }
}

func probe_impl(loader_path : string_view) : GpuProbe {
    var out = GpuProbe.empty()
    out.renderer_implemented = false

    if(!vulkan_probe_layout_ok()) {
        out.status = GpuProbeStatus.InternalError
        out.error = Option.Some<GpuError>(GpuError.InitFailed(-1i32))
        return out
    }
    if(!vulkan_dyn_supported()) {
        out.status = GpuProbeStatus.UnsupportedPlatform
        out.error = Option.Some<GpuError>(GpuError.BackendUnsupported(GpuBackend.Auto))
        return out
    }

    var opened = open_vulkan_loader(loader_path)
    if(opened.is_err()) {
        var Err(load_err) = opened else return out
        apply_load_error(&mut out, &load_err)
        return out
    }
    var Ok(loader) = opened else return out
    out.loader_name = c_string(&raw loader.loader_name[0])

    // The loader may expose vkEnumerateInstanceVersion (Vulkan 1.1). If it
    // does not, the C shim's 1.0.0 default is kept.
    var loader_api = vk_version(1u32, 0u32, 0u32)
    var version_res = resolve_instance_proc(&loader, null, "vkEnumerateInstanceVersion\0" as *char)
    if(version_res.is_ok()) {
        var Ok(version_raw) = version_res else return out
        var enumerate_version = version_raw as PFN_vkEnumerateInstanceVersion
        var reported : u32 = 0u32
        if(unsafe(enumerate_version(&raw mut reported)) == VkResult.Success && reported != 0u32) {
            loader_api = reported
        }
    }
    out.loader_api_version = loader_api
    out.loader_api_major = c_api_major(loader_api)
    out.loader_api_minor = c_api_minor(loader_api)
    out.loader_api_patch = c_api_patch(loader_api)
    var instance_api = vk_version(1u32, 1u32, 0u32)
    if(loader_api < instance_api) { instance_api = loader_api }
    var min_api = vk_version(1u32, 0u32, 0u32)
    if(instance_api < min_api) { instance_api = min_api }

    var create_res = resolve_instance_proc(&loader, null, "vkCreateInstance\0" as *char)
    if(create_res.is_err()) {
        out.status = GpuProbeStatus.LoaderUnavailable
        out.error = Option.Some<GpuError>(GpuError.LoaderUnavailable(
            string("libvulkan loaded but vkCreateInstance is missing")))
        return out
    }
    var Ok(create_raw) = create_res else return out
    var create_instance = create_raw as PFN_vkCreateInstance

    var app_info = zeroed<VkApplicationInfo>()
    app_info.s_type = VkStructureType.ApplicationInfo
    app_info.p_application_name = "Chemical UI GPU probe\0" as *char
    app_info.application_version = 1u32
    app_info.p_engine_name = "Chemical\0" as *char
    app_info.engine_version = 1u32
    app_info.api_version = instance_api

    var create_info = zeroed<VkInstanceCreateInfo>()
    create_info.s_type = VkStructureType.InstanceCreateInfo
    create_info.p_application_info = &raw mut app_info

    var instance : *mut void = null
    var create_result = unsafe(create_instance(&raw mut create_info, null, &raw mut instance))
    if(create_result != VkResult.Success || instance == null) {
        var message = string("vkCreateInstance failed (")
        message.append_integer(create_result as bigint)
        message.append(')')
        out.status = GpuProbeStatus.InstanceFailed
        out.error = Option.Some<GpuError>(GpuError.InstanceFailed(message))
        return out
    }
    out.instance_count = 1u32

    var destroy_res = resolve_instance_proc(&loader, instance, "vkDestroyInstance\0" as *char)
    var enumerate_res = resolve_instance_proc(&loader, instance, "vkEnumeratePhysicalDevices\0" as *char)
    var props_res = resolve_instance_proc(&loader, instance, "vkGetPhysicalDeviceProperties\0" as *char)
    var queues_res = resolve_instance_proc(&loader, instance, "vkGetPhysicalDeviceQueueFamilyProperties\0" as *char)
    var memory_res = resolve_instance_proc(&loader, instance, "vkGetPhysicalDeviceMemoryProperties\0" as *char)

    if(destroy_res.is_err() || enumerate_res.is_err() || props_res.is_err() ||
       queues_res.is_err() || memory_res.is_err()) {
        out.status = GpuProbeStatus.InstanceFailed
        out.error = Option.Some<GpuError>(GpuError.InstanceFailed(
            string("Vulkan instance is present but required entry points are missing")))
        if(destroy_res.is_ok()) {
            var Ok(destroy_raw) = destroy_res else return out
            var destroy = destroy_raw as PFN_vkDestroyInstance
            unsafe(destroy(instance, null))
        }
        return out
    }

    var Ok(destroy_raw) = destroy_res else return out
    var Ok(enumerate_raw) = enumerate_res else return out
    var Ok(props_raw) = props_res else return out
    var Ok(queues_raw) = queues_res else return out
    var Ok(memory_raw) = memory_res else return out
    var destroy_instance = destroy_raw as PFN_vkDestroyInstance
    var enumerate_devices = enumerate_raw as PFN_vkEnumeratePhysicalDevices
    var get_props = props_raw as PFN_vkGetPhysicalDeviceProperties
    var get_queues = queues_raw as PFN_vkGetPhysicalDeviceQueueFamilyProperties
    var get_memory = memory_raw as PFN_vkGetPhysicalDeviceMemoryProperties

    // The guard destroys the instance on every remaining return path; it is
    // declared after the loader, so it runs before the loader is closed.
    var guard = VkInstanceGuard { instance : instance, destroy : destroy_instance }

    var device_count : u32 = 0u32
    var result = unsafe(enumerate_devices(guard.instance, &raw mut device_count, null))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        out.status = GpuProbeStatus.EnumerateFailed
        out.error = Option.Some<GpuError>(GpuError.EnumerateFailed(
            string("vkEnumeratePhysicalDevices(count) failed")))
        return out
    }
    out.device_total = device_count
    if(device_count == 0u32) {
        out.status = GpuProbeStatus.NoDevice
        return out
    }
    var requested = device_count
    if(requested > VK_PROBE_MAX_PHYSICAL_DEVICES) { requested = VK_PROBE_MAX_PHYSICAL_DEVICES }
    var physical = zeroed<[16]*mut void>()
    result = unsafe(enumerate_devices(guard.instance, &raw mut requested, &raw mut physical[0]))
    if(result != VkResult.Success && result != VkResult.Incomplete) {
        out.status = GpuProbeStatus.EnumerateFailed
        out.error = Option.Some<GpuError>(GpuError.EnumerateFailed(
            string("vkEnumeratePhysicalDevices(devices) failed")))
        return out
    }

    var i : u32 = 0u32
    while(i < requested && i < VK_PROBE_MAX_DEVICES) {
        var props = zeroed<VkPhysicalDeviceProperties>()
        var memory = zeroed<VkPhysicalDeviceMemoryProperties>()
        var queues = zeroed<[32]VkQueueFamilyProperties>()
        var queue_count : u32 = VK_PROBE_MAX_QUEUE_FAMILIES
        unsafe {
            get_props(physical[i as usize], &raw mut props)
            get_memory(physical[i as usize], &raw mut memory)
            get_queues(physical[i as usize], &raw mut queue_count, null)
        }
        if(queue_count > VK_PROBE_MAX_QUEUE_FAMILIES) { queue_count = VK_PROBE_MAX_QUEUE_FAMILIES }
        if(queue_count > 0u32) {
            unsafe { get_queues(physical[i as usize], &raw mut queue_count, &raw mut queues[0]) }
        }
        out.devices.push(map_device(i, &props, &memory, &raw mut queues[0], queue_count))
        i = i + 1u32
    }

    out.status = GpuProbeStatus.Ok
    out.device_listed = out.devices.size() as u32
    return out
}

// Run the real loader/ICD probe. It never creates a device or renders; on a
// loader-less machine it returns a typed LoaderUnavailable result.
func probe_fresh() : GpuProbe {
    return probe_impl("")
}

// Diagnostic/test hook: probe a specific loader path. An empty path uses the
// normal system libvulkan.so.1 -> libvulkan.so search. A missing path returns a
// typed LoaderUnavailable result and never fakes a device.
public func probe_with_loader(loader_path : string_view) : GpuProbe {
    return probe_impl(loader_path)
}

// Diagnostic/test hook: ask the system loader for an entry point and return the
// typed loader error when it is absent. The normal probe uses the same
// `VkLoadError.MissingSymbol` path for every required entry point.
public func probe_missing_entrypoint(name : string_view) : Option<VkLoadError> {
    var opened = open_vulkan_loader("")
    if(opened.is_err()) {
        var Err(load_err) = opened else return Option.None<VkLoadError>()
        return Option.Some<VkLoadError>(load_err)
    }
    var Ok(loader) = opened else return Option.None<VkLoadError>()
    var symbol = string(name)
    var resolved = resolve_instance_proc(&loader, null, symbol.data())
    if(resolved.is_err()) {
        var Err(load_err) = resolved else return Option.None<VkLoadError>()
        return Option.Some<VkLoadError>(load_err)
    }
    return Option.None<VkLoadError>()
}

} // namespace ui_gpu

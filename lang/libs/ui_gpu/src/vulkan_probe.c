/*
 * P3.10 Vulkan loader/device probe.
 *
 * This file is deliberately header-free with respect to Vulkan: it declares
 * only the small ABI subset it reads and resolves `libvulkan.so.1` with
 * dlopen/dlsym. A machine therefore needs the Vulkan loader/ICD at runtime but
 * no Vulkan development package to compile the UI.
 *
 * It never creates a device, swapchain, image or pipeline. P3.11 owns those.
 * Device type CPU/software (for example Mesa lavapipe) is reported as software;
 * callers must not call that hardware acceleration.
 */
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#if defined(__unix__) || defined(__APPLE__)
#include <dlfcn.h>
#define UI_GPU_HAVE_DLFCN 1
#else
#define UI_GPU_HAVE_DLFCN 0
#endif

#define UI_GPU_NAME_MAX 256
#define UI_GPU_LOADER_MAX 128
#define UI_GPU_MESSAGE_MAX 256

#define UI_GPU_STATUS_OK 0
#define UI_GPU_STATUS_LOADER_UNAVAILABLE 1
#define UI_GPU_STATUS_INSTANCE_FAILED 2
#define UI_GPU_STATUS_ENUMERATE_FAILED 3
#define UI_GPU_STATUS_NO_DEVICE 4
#define UI_GPU_STATUS_UNSUPPORTED 5
#define UI_GPU_STATUS_INTERNAL 6

#define UI_GPU_VK_STRUCTURE_TYPE_APPLICATION_INFO 0u
#define UI_GPU_VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO 1u
#define UI_GPU_VK_SUCCESS 0
#define UI_GPU_VK_INCOMPLETE 5
#define UI_GPU_VK_QUEUE_GRAPHICS_BIT 0x00000001u
#define UI_GPU_VK_QUEUE_COMPUTE_BIT 0x00000002u
#define UI_GPU_VK_QUEUE_TRANSFER_BIT 0x00000004u
#define UI_GPU_VK_MEMORY_HEAP_DEVICE_LOCAL_BIT 0x00000001u
#define UI_GPU_VK_PHYSICAL_DEVICE_TYPE_CPU 4u
#define UI_GPU_MAX_QUEUE_FAMILIES 32u
#define UI_GPU_MAX_MEMORY_TYPES 32u
#define UI_GPU_MAX_MEMORY_HEAPS 16u
#define UI_GPU_MAX_PHYSICAL_DEVICES 16u
#define UI_GPU_MAX_PHYSICAL_DEVICE_NAME 256u
#define UI_GPU_MAX_UUID 16u

typedef int32_t VkResult;
typedef uint32_t VkBool32;
typedef uint32_t VkFlags;
typedef uint64_t VkDeviceSize;
typedef struct VkInstance_T *VkInstance;
typedef struct VkPhysicalDevice_T *VkPhysicalDevice;

typedef struct VkApplicationInfo {
    uint32_t sType;
    const void *pNext;
    const char *pApplicationName;
    uint32_t applicationVersion;
    const char *pEngineName;
    uint32_t engineVersion;
    uint32_t apiVersion;
} VkApplicationInfo;

typedef struct VkInstanceCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    const VkApplicationInfo *pApplicationInfo;
    uint32_t enabledLayerCount;
    const char *const *ppEnabledLayerNames;
    uint32_t enabledExtensionCount;
    const char *const *ppEnabledExtensionNames;
} VkInstanceCreateInfo;

typedef struct VkExtent3D {
    uint32_t width;
    uint32_t height;
    uint32_t depth;
} VkExtent3D;

typedef struct VkPhysicalDeviceLimits {
    uint32_t maxImageDimension1D;
    uint32_t maxImageDimension2D;
    uint32_t maxImageDimension3D;
    uint32_t maxImageDimensionCube;
    uint32_t maxImageArrayLayers;
    uint32_t maxTexelBufferElements;
    uint32_t maxUniformBufferRange;
    uint32_t maxStorageBufferRange;
    uint32_t maxPushConstantsSize;
    uint32_t maxMemoryAllocationCount;
    uint32_t maxSamplerAllocationCount;
    VkDeviceSize bufferImageGranularity;
    VkDeviceSize sparseAddressSpaceSize;
    uint32_t maxBoundDescriptorSets;
    uint32_t maxPerStageDescriptorSamplers;
    uint32_t maxPerStageDescriptorUniformBuffers;
    uint32_t maxPerStageDescriptorStorageBuffers;
    uint32_t maxPerStageDescriptorSampledImages;
    uint32_t maxPerStageDescriptorStorageImages;
    uint32_t maxPerStageDescriptorInputAttachments;
    uint32_t maxPerStageResources;
    uint32_t maxDescriptorSetSamplers;
    uint32_t maxDescriptorSetUniformBuffers;
    uint32_t maxDescriptorSetUniformBuffersDynamic;
    uint32_t maxDescriptorSetStorageBuffers;
    uint32_t maxDescriptorSetStorageBuffersDynamic;
    uint32_t maxDescriptorSetSampledImages;
    uint32_t maxDescriptorSetStorageImages;
    uint32_t maxDescriptorSetInputAttachments;
    uint32_t maxVertexInputAttributes;
    uint32_t maxVertexInputBindings;
    uint32_t maxVertexInputAttributeOffset;
    uint32_t maxVertexInputBindingStride;
    uint32_t maxVertexOutputComponents;
    uint32_t maxTessellationGenerationLevel;
    uint32_t maxTessellationPatchSize;
    uint32_t maxTessellationControlPerVertexInputComponents;
    uint32_t maxTessellationControlPerVertexOutputComponents;
    uint32_t maxTessellationControlPerPatchOutputComponents;
    uint32_t maxTessellationControlTotalOutputComponents;
    uint32_t maxTessellationEvaluationInputComponents;
    uint32_t maxTessellationEvaluationOutputComponents;
    uint32_t maxGeometryShaderInvocations;
    uint32_t maxGeometryInputComponents;
    uint32_t maxGeometryOutputComponents;
    uint32_t maxGeometryOutputVertices;
    uint32_t maxGeometryTotalOutputComponents;
    uint32_t maxFragmentInputComponents;
    uint32_t maxFragmentOutputAttachments;
    uint32_t maxFragmentDualSrcAttachments;
    uint32_t maxFragmentCombinedOutputResources;
    uint32_t maxComputeSharedMemorySize;
    uint32_t maxComputeWorkGroupCount[3];
    uint32_t maxComputeWorkGroupInvocations;
    uint32_t maxComputeWorkGroupSize[3];
    uint32_t subPixelPrecisionBits;
    uint32_t subTexelPrecisionBits;
    uint32_t mipmapPrecisionBits;
    uint32_t maxDrawIndexedIndexValue;
    uint32_t maxDrawIndirectCount;
    float maxSamplerLodBias;
    float maxSamplerAnisotropy;
    uint32_t maxViewports;
    uint32_t maxViewportDimensions[2];
    float viewportBoundsRange[2];
    uint32_t viewportSubPixelBits;
    size_t minMemoryMapAlignment;
    VkDeviceSize minTexelBufferOffsetAlignment;
    VkDeviceSize minUniformBufferOffsetAlignment;
    VkDeviceSize minStorageBufferOffsetAlignment;
    int32_t minTexelOffset;
    uint32_t maxTexelOffset;
    int32_t minTexelGatherOffset;
    uint32_t maxTexelGatherOffset;
    float minInterpolationOffset;
    float maxInterpolationOffset;
    uint32_t subPixelInterpolationOffsetBits;
    uint32_t maxFramebufferWidth;
    uint32_t maxFramebufferHeight;
    uint32_t maxFramebufferLayers;
    VkFlags framebufferColorSampleCounts;
    VkFlags framebufferDepthSampleCounts;
    VkFlags framebufferStencilSampleCounts;
    VkFlags framebufferNoAttachmentsSampleCounts;
    uint32_t maxColorAttachments;
    VkFlags sampledImageColorSampleCounts;
    VkFlags sampledImageIntegerSampleCounts;
    VkFlags sampledImageDepthSampleCounts;
    VkFlags sampledImageStencilSampleCounts;
    VkFlags storageImageSampleCounts;
    uint32_t maxSampleMaskWords;
    VkBool32 timestampComputeAndGraphics;
    float timestampPeriod;
    uint32_t maxClipDistances;
    uint32_t maxCullDistances;
    uint32_t maxCombinedClipAndCullDistances;
    uint32_t discreteQueuePriorities;
    float pointSizeRange[2];
    float lineWidthRange[2];
    float pointSizeGranularity;
    float lineWidthGranularity;
    VkBool32 strictLines;
    VkBool32 standardSampleLocations;
    VkDeviceSize optimalBufferCopyOffsetAlignment;
    VkDeviceSize optimalBufferCopyRowPitchAlignment;
    VkDeviceSize nonCoherentAtomSize;
} VkPhysicalDeviceLimits;

typedef struct VkPhysicalDeviceSparseProperties {
    VkBool32 residencyStandard2DBlockShape;
    VkBool32 residencyStandard2DMultisampleBlockShape;
    VkBool32 residencyStandard3DBlockShape;
    VkBool32 residencyAlignedMipSize;
    VkBool32 residencyNonResidentStrict;
} VkPhysicalDeviceSparseProperties;

typedef struct VkPhysicalDeviceProperties {
    uint32_t apiVersion;
    uint32_t driverVersion;
    uint32_t vendorID;
    uint32_t deviceID;
    uint32_t deviceType;
    char deviceName[UI_GPU_MAX_PHYSICAL_DEVICE_NAME];
    uint8_t pipelineCacheUUID[UI_GPU_MAX_UUID];
    VkPhysicalDeviceLimits limits;
    VkPhysicalDeviceSparseProperties sparseProperties;
} VkPhysicalDeviceProperties;

typedef struct VkQueueFamilyProperties {
    VkFlags queueFlags;
    uint32_t queueCount;
    uint32_t timestampValidBits;
    VkExtent3D minImageTransferGranularity;
} VkQueueFamilyProperties;

typedef struct VkMemoryType {
    VkFlags propertyFlags;
    uint32_t heapIndex;
} VkMemoryType;

typedef struct VkMemoryHeap {
    VkDeviceSize size;
    VkFlags flags;
} VkMemoryHeap;

typedef struct VkPhysicalDeviceMemoryProperties {
    uint32_t memoryTypeCount;
    VkMemoryType memoryTypes[UI_GPU_MAX_MEMORY_TYPES];
    uint32_t memoryHeapCount;
    VkMemoryHeap memoryHeaps[UI_GPU_MAX_MEMORY_HEAPS];
} VkPhysicalDeviceMemoryProperties;

typedef void (*PFN_vkVoidFunction)(void);
typedef PFN_vkVoidFunction (*PFN_vkGetInstanceProcAddr)(VkInstance, const char *);
typedef VkResult (*PFN_vkEnumerateInstanceVersion)(uint32_t *);
typedef VkResult (*PFN_vkCreateInstance)(const VkInstanceCreateInfo *, const void *, VkInstance *);
typedef void (*PFN_vkDestroyInstance)(VkInstance, const void *);
typedef VkResult (*PFN_vkEnumeratePhysicalDevices)(VkInstance, uint32_t *, VkPhysicalDevice *);
typedef void (*PFN_vkGetPhysicalDeviceProperties)(VkPhysicalDevice, VkPhysicalDeviceProperties *);
typedef void (*PFN_vkGetPhysicalDeviceQueueFamilyProperties)(VkPhysicalDevice, uint32_t *, VkQueueFamilyProperties *);
typedef void (*PFN_vkGetPhysicalDeviceMemoryProperties)(VkPhysicalDevice, VkPhysicalDeviceMemoryProperties *);

/* Output ABI mirrored by lang/libs/ui_gpu/src/vulkan_probe.ch. */
typedef struct UiGpuVkDevice {
    uint32_t device_index;
    uint32_t device_type;
    uint32_t api_version;
    uint32_t driver_version;
    uint32_t vendor_id;
    uint32_t device_id;
    uint32_t queue_family_count;
    int32_t graphics_queue_family;
    int32_t compute_queue_family;
    int32_t transfer_queue_family;
    uint32_t graphics_queues;
    uint32_t compute_queues;
    uint32_t transfer_queues;
    uint32_t timestamp_valid_bits;
    uint32_t max_image_dimension_2d;
    uint32_t max_framebuffer_width;
    uint32_t max_framebuffer_height;
    uint32_t max_color_attachments;
    float max_sampler_anisotropy;
    uint32_t memory_heap_count;
    uint64_t total_memory;
    uint64_t device_local_memory;
    uint32_t is_software;
    char device_name[UI_GPU_NAME_MAX];
} UiGpuVkDevice;

typedef struct UiGpuVkProbe {
    int32_t status;
    uint32_t loader_api_version;
    uint32_t instance_count;
    uint32_t device_count;
    uint32_t device_total;
    char loader_name[UI_GPU_LOADER_MAX];
    char message[UI_GPU_MESSAGE_MAX];
} UiGpuVkProbe;

static uint32_t ui_gpu_vk_version(uint32_t major, uint32_t minor, uint32_t patch) {
    return (major << 22u) | (minor << 12u) | patch;
}

static void ui_gpu_copy(char *dst, size_t cap, const char *src) {
    size_t i = 0u;
    if (cap == 0u) return;
    if (src) {
        for (; i + 1u < cap && src[i] != '\0'; i++) dst[i] = src[i];
    }
    dst[i] = '\0';
}

static int ui_gpu_contains_ci(const char *haystack, const char *needle) {
    size_t i;
    if (!haystack || !needle) return 0;
    for (; *haystack; haystack++) {
        for (i = 0u; needle[i] != '\0'; i++) {
            char a = haystack[i];
            char b = needle[i];
            if (a >= 'A' && a <= 'Z') a = (char)(a - 'A' + 'a');
            if (b >= 'A' && b <= 'Z') b = (char)(b - 'A' + 'a');
            if (a != b) break;
        }
        if (needle[i] == '\0') return 1;
    }
    return 0;
}

static int ui_gpu_name_is_software(const char *name) {
    return ui_gpu_contains_ci(name, "lavapipe") ||
           ui_gpu_contains_ci(name, "llvmpipe") ||
           ui_gpu_contains_ci(name, "swiftshader") ||
           ui_gpu_contains_ci(name, "softpipe") ||
           ui_gpu_contains_ci(name, "software");
}

static void ui_gpu_fill_device(UiGpuVkDevice *out, uint32_t index,
                               const VkPhysicalDeviceProperties *props,
                               const VkPhysicalDeviceMemoryProperties *mem,
                               const VkQueueFamilyProperties *queues,
                               uint32_t queue_count) {
    uint32_t i;
    uint32_t graphics_family = 0xffffffffu;
    uint32_t compute_family = 0xffffffffu;
    uint32_t transfer_family = 0xffffffffu;
    uint32_t graphics_count = 0u;
    uint32_t compute_count = 0u;
    uint32_t transfer_count = 0u;
    uint32_t timestamp_bits = 0u;
    uint64_t total = 0u;
    uint64_t local = 0u;

    memset(out, 0, sizeof(*out));
    out->device_index = index;
    out->device_type = props->deviceType;
    out->api_version = props->apiVersion;
    out->driver_version = props->driverVersion;
    out->vendor_id = props->vendorID;
    out->device_id = props->deviceID;
    out->queue_family_count = queue_count;
    out->graphics_queue_family = -1;
    out->compute_queue_family = -1;
    out->transfer_queue_family = -1;
    out->max_image_dimension_2d = props->limits.maxImageDimension2D;
    out->max_framebuffer_width = props->limits.maxFramebufferWidth;
    out->max_framebuffer_height = props->limits.maxFramebufferHeight;
    out->max_color_attachments = props->limits.maxColorAttachments;
    out->max_sampler_anisotropy = props->limits.maxSamplerAnisotropy;
    out->memory_heap_count = mem->memoryHeapCount;
    out->is_software = (props->deviceType == UI_GPU_VK_PHYSICAL_DEVICE_TYPE_CPU) ||
                       ui_gpu_name_is_software(props->deviceName);
    ui_gpu_copy(out->device_name, sizeof(out->device_name), props->deviceName);

    for (i = 0u; i < queue_count; i++) {
        if ((queues[i].queueFlags & UI_GPU_VK_QUEUE_GRAPHICS_BIT) != 0u) {
            if (graphics_family == 0xffffffffu) {
                graphics_family = i;
                graphics_count = queues[i].queueCount;
                timestamp_bits = queues[i].timestampValidBits;
            }
        }
        if ((queues[i].queueFlags & UI_GPU_VK_QUEUE_COMPUTE_BIT) != 0u) {
            if (compute_family == 0xffffffffu) {
                compute_family = i;
                compute_count = queues[i].queueCount;
            }
        }
        if ((queues[i].queueFlags & UI_GPU_VK_QUEUE_TRANSFER_BIT) != 0u) {
            if (transfer_family == 0xffffffffu) {
                transfer_family = i;
                transfer_count = queues[i].queueCount;
            }
        }
    }
    if (graphics_family == 0xffffffffu && queue_count > 0u) {
        graphics_family = 0u;
        graphics_count = queues[0].queueCount;
        timestamp_bits = queues[0].timestampValidBits;
    }
    if (compute_family == 0xffffffffu && graphics_family != 0xffffffffu) {
        compute_family = graphics_family;
        compute_count = graphics_count;
    }
    if (transfer_family == 0xffffffffu && graphics_family != 0xffffffffu) {
        transfer_family = graphics_family;
        transfer_count = graphics_count;
    }

    out->graphics_queue_family = graphics_family == 0xffffffffu ? -1 : (int32_t)graphics_family;
    out->compute_queue_family = compute_family == 0xffffffffu ? -1 : (int32_t)compute_family;
    out->transfer_queue_family = transfer_family == 0xffffffffu ? -1 : (int32_t)transfer_family;
    out->graphics_queues = graphics_count;
    out->compute_queues = compute_count;
    out->transfer_queues = transfer_count;
    out->timestamp_valid_bits = timestamp_bits;

    for (i = 0u; i < mem->memoryHeapCount; i++) {
        total += mem->memoryHeaps[i].size;
        if ((mem->memoryHeaps[i].flags & UI_GPU_VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) != 0u) {
            local += mem->memoryHeaps[i].size;
        }
    }
    out->total_memory = total;
    out->device_local_memory = local;
}

int32_t ui_gpu_vk_probe(UiGpuVkProbe *out, UiGpuVkDevice *devices, uint32_t max_devices) {
    if (!out) return UI_GPU_STATUS_INTERNAL;
    memset(out, 0, sizeof(*out));
    out->status = UI_GPU_STATUS_INTERNAL;
    ui_gpu_copy(out->message, sizeof(out->message), "probe not started");
#if !UI_GPU_HAVE_DLFCN
    out->status = UI_GPU_STATUS_UNSUPPORTED;
    ui_gpu_copy(out->message, sizeof(out->message), "dlopen is unavailable on this platform");
    return out->status;
#else
    {
        void *loader = NULL;
        const char *loader_name = NULL;
        PFN_vkGetInstanceProcAddr get_proc = NULL;
        PFN_vkEnumerateInstanceVersion enumerate_version = NULL;
        PFN_vkCreateInstance create_instance = NULL;
        PFN_vkDestroyInstance destroy_instance = NULL;
        PFN_vkEnumeratePhysicalDevices enumerate_devices = NULL;
        PFN_vkGetPhysicalDeviceProperties get_props = NULL;
        PFN_vkGetPhysicalDeviceQueueFamilyProperties get_queues = NULL;
        PFN_vkGetPhysicalDeviceMemoryProperties get_memory = NULL;
        VkApplicationInfo app_info;
        VkInstanceCreateInfo create_info;
        VkInstance instance = NULL;
        VkPhysicalDevice physical[UI_GPU_MAX_PHYSICAL_DEVICES];
        uint32_t device_count = 0u;
        uint32_t written = 0u;
        uint32_t loader_api = ui_gpu_vk_version(1u, 0u, 0u);
        uint32_t instance_api = ui_gpu_vk_version(1u, 1u, 0u);
        VkResult result;

        loader = dlopen("libvulkan.so.1", RTLD_LAZY | RTLD_LOCAL);
        if (!loader) loader = dlopen("libvulkan.so", RTLD_LAZY | RTLD_LOCAL);
        if (!loader) {
            out->status = UI_GPU_STATUS_LOADER_UNAVAILABLE;
            ui_gpu_copy(out->message, sizeof(out->message),
                        "libvulkan.so.1/libvulkan.so could not be loaded (no loader or ICD)");
            return out->status;
        }
        loader_name = "libvulkan.so.1";
        ui_gpu_copy(out->loader_name, sizeof(out->loader_name), loader_name);

        get_proc = (PFN_vkGetInstanceProcAddr)dlsym(loader, "vkGetInstanceProcAddr");
        if (!get_proc) {
            out->status = UI_GPU_STATUS_LOADER_UNAVAILABLE;
            ui_gpu_copy(out->message, sizeof(out->message),
                        "libvulkan loaded but does not export vkGetInstanceProcAddr");
            dlclose(loader);
            return out->status;
        }
        enumerate_version = (PFN_vkEnumerateInstanceVersion)get_proc(NULL, "vkEnumerateInstanceVersion");
        if (enumerate_version) {
            uint32_t reported = 0u;
            if (enumerate_version(&reported) == UI_GPU_VK_SUCCESS && reported != 0u) loader_api = reported;
        }
        out->loader_api_version = loader_api;
        instance_api = loader_api < ui_gpu_vk_version(1u, 1u, 0u)
                           ? loader_api
                           : ui_gpu_vk_version(1u, 1u, 0u);
        if (instance_api < ui_gpu_vk_version(1u, 0u, 0u)) instance_api = ui_gpu_vk_version(1u, 0u, 0u);

        create_instance = (PFN_vkCreateInstance)get_proc(NULL, "vkCreateInstance");
        if (!create_instance) {
            out->status = UI_GPU_STATUS_LOADER_UNAVAILABLE;
            ui_gpu_copy(out->message, sizeof(out->message),
                        "libvulkan loaded but vkCreateInstance is missing");
            dlclose(loader);
            return out->status;
        }

        memset(&app_info, 0, sizeof(app_info));
        app_info.sType = UI_GPU_VK_STRUCTURE_TYPE_APPLICATION_INFO;
        app_info.pApplicationName = "Chemical UI GPU probe";
        app_info.applicationVersion = 1u;
        app_info.pEngineName = "Chemical";
        app_info.engineVersion = 1u;
        app_info.apiVersion = instance_api;
        memset(&create_info, 0, sizeof(create_info));
        create_info.sType = UI_GPU_VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
        create_info.pApplicationInfo = &app_info;

        result = create_instance(&create_info, NULL, &instance);
        if (result != UI_GPU_VK_SUCCESS || instance == NULL) {
            out->status = UI_GPU_STATUS_INSTANCE_FAILED;
            out->message[0] = '\0';
            {
                char suffix[64];
                size_t n = 0u;
                const char *prefix = "vkCreateInstance failed (";
                while (prefix[n] != '\0' && n + 1u < sizeof(suffix)) {
                    suffix[n] = prefix[n];
                    n++;
                }
                suffix[n] = '\0';
                {
                    char number[24];
                    int neg = result < 0;
                    uint32_t value = neg ? (uint32_t)(-(int64_t)result) : (uint32_t)result;
                    int pos = 23;
                    number[pos] = '\0';
                    if (value == 0u) number[--pos] = '0';
                    while (value > 0u && pos > 0) {
                        number[--pos] = (char)('0' + (value % 10u));
                        value /= 10u;
                    }
                    if (neg && pos > 0) number[--pos] = '-';
                    ui_gpu_copy(out->message, sizeof(out->message), suffix);
                    {
                        size_t used = strlen(out->message);
                        size_t j = 0u;
                        while (number[pos + j] != '\0' && used + j + 2u < sizeof(out->message)) {
                            out->message[used + j] = number[pos + j];
                            j++;
                        }
                        out->message[used + j] = '\0';
                        if (used + j + 2u < sizeof(out->message)) {
                            out->message[used + j] = ')';
                            out->message[used + j + 1u] = '\0';
                        }
                    }
                }
            }
            dlclose(loader);
            return out->status;
        }
        out->instance_count = 1u;

        destroy_instance = (PFN_vkDestroyInstance)get_proc(instance, "vkDestroyInstance");
        enumerate_devices = (PFN_vkEnumeratePhysicalDevices)get_proc(instance, "vkEnumeratePhysicalDevices");
        get_props = (PFN_vkGetPhysicalDeviceProperties)get_proc(instance, "vkGetPhysicalDeviceProperties");
        get_queues = (PFN_vkGetPhysicalDeviceQueueFamilyProperties)get_proc(instance, "vkGetPhysicalDeviceQueueFamilyProperties");
        get_memory = (PFN_vkGetPhysicalDeviceMemoryProperties)get_proc(instance, "vkGetPhysicalDeviceMemoryProperties");
        if (!destroy_instance || !enumerate_devices || !get_props || !get_queues || !get_memory) {
            out->status = UI_GPU_STATUS_INSTANCE_FAILED;
            ui_gpu_copy(out->message, sizeof(out->message),
                        "Vulkan instance is present but required entry points are missing");
            if (destroy_instance) destroy_instance(instance, NULL);
            dlclose(loader);
            return out->status;
        }

        result = enumerate_devices(instance, &device_count, NULL);
        if (result != UI_GPU_VK_SUCCESS && result != UI_GPU_VK_INCOMPLETE) {
            out->status = UI_GPU_STATUS_ENUMERATE_FAILED;
            ui_gpu_copy(out->message, sizeof(out->message),
                        "vkEnumeratePhysicalDevices(count) failed");
            destroy_instance(instance, NULL);
            dlclose(loader);
            return out->status;
        }
        out->device_total = device_count;
        if (device_count == 0u) {
            out->status = UI_GPU_STATUS_NO_DEVICE;
            ui_gpu_copy(out->message, sizeof(out->message),
                        "Vulkan loader and instance are present but no physical device was enumerated");
            destroy_instance(instance, NULL);
            dlclose(loader);
            return out->status;
        }
        if (device_count > UI_GPU_MAX_PHYSICAL_DEVICES) {
            device_count = UI_GPU_MAX_PHYSICAL_DEVICES;
        }
        result = enumerate_devices(instance, &device_count, physical);
        if (result != UI_GPU_VK_SUCCESS && result != UI_GPU_VK_INCOMPLETE) {
            out->status = UI_GPU_STATUS_ENUMERATE_FAILED;
            ui_gpu_copy(out->message, sizeof(out->message),
                        "vkEnumeratePhysicalDevices(devices) failed");
            destroy_instance(instance, NULL);
            dlclose(loader);
            return out->status;
        }

        for (written = 0u; written < device_count && written < max_devices; written++) {
            VkPhysicalDeviceProperties props;
            VkPhysicalDeviceMemoryProperties memory;
            VkQueueFamilyProperties queues[UI_GPU_MAX_QUEUE_FAMILIES];
            uint32_t queue_count = UI_GPU_MAX_QUEUE_FAMILIES;
            memset(&props, 0, sizeof(props));
            memset(&memory, 0, sizeof(memory));
            memset(queues, 0, sizeof(queues));
            get_props(physical[written], &props);
            get_memory(physical[written], &memory);
            get_queues(physical[written], &queue_count, NULL);
            if (queue_count > UI_GPU_MAX_QUEUE_FAMILIES) queue_count = UI_GPU_MAX_QUEUE_FAMILIES;
            if (queue_count > 0u) get_queues(physical[written], &queue_count, queues);
            ui_gpu_fill_device(&devices[written], written, &props, &memory, queues, queue_count);
        }

        out->status = UI_GPU_STATUS_OK;
        ui_gpu_copy(out->message, sizeof(out->message), "");
        out->device_count = written;
        destroy_instance(instance, NULL);
        dlclose(loader);
        return out->status;
    }
#endif
}

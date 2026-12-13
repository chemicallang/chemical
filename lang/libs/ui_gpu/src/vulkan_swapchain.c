/*
 * P3.11b Vulkan headless surface + swapchain + present primitive.
 *
 * Like vulkan_probe.c and vulkan_offscreen.c this file is deliberately
 * header-free with respect to Vulkan: it declares only the ABI subset it uses
 * and resolves the loader with dlopen/dlsym. A machine therefore needs the
 * Vulkan loader/ICD at runtime but no Vulkan development package to build the
 * UI.
 *
 * This is NOT the UI renderer and it is not window/WSI integration. It creates
 * a real VK_EXT_headless_surface surface, a real VK_KHR_swapchain, acquires an
 * image, clears it through a real render pass, optionally reads it back into a
 * host-visible buffer, and calls vkQueuePresentKHR on a present-capable queue.
 * The headless presentation engine is a no-op by specification, but the
 * acquire/render/submit/present calls and their results are real. There are no
 * shaders, pipelines, display-list frames, window-system surfaces or
 * acceleration claims; those remain outside this packet.
 *
 * Verified constants against the running loader (libvulkan.so.1.4.341):
 *   VK_STRUCTURE_TYPE_HEADLESS_SURFACE_CREATE_INFO_EXT = 1000256000
 * (the draft packet note said 1000258000; the loader rejected that value).
 */
#define _POSIX_C_SOURCE 200809L

#if defined(__unix__) || defined(__APPLE__)
#include <dlfcn.h>
#define UI_GPU_SC_HAVE_DLFCN 1
#else
#define UI_GPU_SC_HAVE_DLFCN 0
#endif

#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <time.h>

#define UI_GPU_SC_NAME_MAX 256
#define UI_GPU_SC_LOADER_MAX 256
#define UI_GPU_SC_MESSAGE_MAX 256

/* Status codes, mirrored by GpuSwapchainStatus in vulkan_swapchain.ch. */
#define UI_GPU_SC_OK 0
#define UI_GPU_SC_LOADER_UNAVAILABLE 1
#define UI_GPU_SC_INSTANCE_FAILED 2
#define UI_GPU_SC_ENUMERATE_FAILED 3
#define UI_GPU_SC_NO_DEVICE 4
#define UI_GPU_SC_UNSUPPORTED 5
#define UI_GPU_SC_INTERNAL 6
#define UI_GPU_SC_DEVICE_FAILED 7
#define UI_GPU_SC_SURFACE_FAILED 8
#define UI_GPU_SC_SWAPCHAIN_FAILED 9
#define UI_GPU_SC_EXTENSION_UNAVAILABLE 10
#define UI_GPU_SC_PRESENT_UNSUPPORTED 11
#define UI_GPU_SC_ACQUIRE_FAILED 12
#define UI_GPU_SC_PRESENT_FAILED 13
#define UI_GPU_SC_MEMORY_FAILED 14
#define UI_GPU_SC_IMAGE_FAILED 15
#define UI_GPU_SC_RENDER_PASS_FAILED 16
#define UI_GPU_SC_FRAMEBUFFER_FAILED 17
#define UI_GPU_SC_COMMAND_FAILED 18
#define UI_GPU_SC_SUBMIT_FAILED 19
#define UI_GPU_SC_FENCE_FAILED 20
#define UI_GPU_SC_READBACK_FAILED 21
#define UI_GPU_SC_INVALID_ARGUMENT 22

/* Selection modes, mirrored by vulkan_swapchain.ch. */
#define UI_GPU_SC_SELECT_AUTO 0
#define UI_GPU_SC_SELECT_HARDWARE 1
#define UI_GPU_SC_SELECT_SOFTWARE 2
#define UI_GPU_SC_SELECT_INDEX 3

/* Requested format, mirrored by vulkan_swapchain.ch. */
#define UI_GPU_SC_FORMAT_AUTO 0
#define UI_GPU_SC_FORMAT_BGRA8_UNORM 1
#define UI_GPU_SC_FORMAT_RGBA8_UNORM 2
#define UI_GPU_SC_FORMAT_BGRA8_SRGB 3
#define UI_GPU_SC_FORMAT_RGBA8_SRGB 4

/* Requested present mode, mirrored by vulkan_swapchain.ch. */
#define UI_GPU_SC_MODE_AUTO 0
#define UI_GPU_SC_MODE_FIFO 1
#define UI_GPU_SC_MODE_MAILBOX 2
#define UI_GPU_SC_MODE_IMMEDIATE 3
#define UI_GPU_SC_MODE_FIFO_RELAXED 4

#define UI_GPU_SC_MAX_QUEUE_FAMILIES 32u
#define UI_GPU_SC_MAX_MEMORY_TYPES 32u
#define UI_GPU_SC_MAX_MEMORY_HEAPS 16u
#define UI_GPU_SC_MAX_PHYSICAL_DEVICES 16u
#define UI_GPU_SC_MAX_EXTENSIONS 128u
#define UI_GPU_SC_MAX_SURFACE_FORMATS 64u
#define UI_GPU_SC_MAX_PRESENT_MODES 16u
#define UI_GPU_SC_MAX_SWAPCHAIN_IMAGES 16u
#define UI_GPU_SC_MAX_PHYSICAL_DEVICE_NAME 256u
#define UI_GPU_SC_MAX_UUID 16u

typedef int32_t VkResult;
typedef uint32_t VkBool32;
typedef uint32_t VkFlags;
typedef uint32_t VkPipelineStageFlags;
typedef uint32_t VkAccessFlags;
typedef uint64_t VkDeviceSize;
typedef uint64_t VkSurfaceKHR;
typedef uint64_t VkSwapchainKHR;
typedef uint64_t VkSemaphore;
typedef struct VkInstance_T *VkInstance;
typedef struct VkPhysicalDevice_T *VkPhysicalDevice;
typedef struct VkDevice_T *VkDevice;
typedef struct VkQueue_T *VkQueue;
typedef struct VkImage_T *VkImage;
typedef struct VkDeviceMemory_T *VkDeviceMemory;
typedef struct VkImageView_T *VkImageView;
typedef struct VkRenderPass_T *VkRenderPass;
typedef struct VkFramebuffer_T *VkFramebuffer;
typedef struct VkCommandPool_T *VkCommandPool;
typedef struct VkCommandBuffer_T *VkCommandBuffer;
typedef struct VkBuffer_T *VkBuffer;
typedef struct VkFence_T *VkFence;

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

typedef struct VkExtensionProperties {
    char extensionName[UI_GPU_SC_NAME_MAX];
    uint32_t specVersion;
} VkExtensionProperties;

typedef struct VkExtent2D {
    uint32_t width;
    uint32_t height;
} VkExtent2D;

typedef struct VkExtent3D {
    uint32_t width;
    uint32_t height;
    uint32_t depth;
} VkExtent3D;

typedef struct VkOffset2D {
    int32_t x;
    int32_t y;
} VkOffset2D;

typedef struct VkOffset3D {
    int32_t x;
    int32_t y;
    int32_t z;
} VkOffset3D;

typedef struct VkRect2D {
    VkOffset2D offset;
    VkExtent2D extent;
} VkRect2D;

/*
 * Only the prefix of VkPhysicalDeviceProperties used by this primitive is
 * declared. The driver still writes the whole structure, so the local buffer
 * below is larger than the Vulkan structure.
 */
typedef struct UiGpuScPhysicalDeviceProperties {
    uint32_t apiVersion;
    uint32_t driverVersion;
    uint32_t vendorID;
    uint32_t deviceID;
    uint32_t deviceType;
    char deviceName[UI_GPU_SC_MAX_PHYSICAL_DEVICE_NAME];
    uint8_t reserved[1024];
} UiGpuScPhysicalDeviceProperties;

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
    VkMemoryType memoryTypes[UI_GPU_SC_MAX_MEMORY_TYPES];
    uint32_t memoryHeapCount;
    VkMemoryHeap memoryHeaps[UI_GPU_SC_MAX_MEMORY_HEAPS];
} VkPhysicalDeviceMemoryProperties;

typedef struct VkDeviceQueueCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t queueFamilyIndex;
    uint32_t queueCount;
    const float *pQueuePriorities;
} VkDeviceQueueCreateInfo;

typedef struct VkDeviceCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t queueCreateInfoCount;
    const VkDeviceQueueCreateInfo *pQueueCreateInfos;
    uint32_t enabledLayerCount;
    const char *const *ppEnabledLayerNames;
    uint32_t enabledExtensionCount;
    const char *const *ppEnabledExtensionNames;
    const void *pEnabledFeatures;
} VkDeviceCreateInfo;

typedef struct VkSurfaceCapabilitiesKHR {
    uint32_t minImageCount;
    uint32_t maxImageCount;
    VkExtent2D currentExtent;
    VkExtent2D minImageExtent;
    VkExtent2D maxImageExtent;
    uint32_t maxImageArrayLayers;
    VkFlags supportedTransforms;
    VkFlags currentTransform;
    VkFlags supportedCompositeAlpha;
    VkFlags supportedUsageFlags;
} VkSurfaceCapabilitiesKHR;

typedef struct VkSurfaceFormatKHR {
    uint32_t format;
    uint32_t colorSpace;
} VkSurfaceFormatKHR;

typedef struct VkSwapchainCreateInfoKHR {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    VkSurfaceKHR surface;
    uint32_t minImageCount;
    uint32_t imageFormat;
    uint32_t imageColorSpace;
    VkExtent2D imageExtent;
    uint32_t imageArrayLayers;
    VkFlags imageUsage;
    uint32_t imageSharingMode;
    uint32_t queueFamilyIndexCount;
    const uint32_t *pQueueFamilyIndices;
    VkFlags preTransform;
    VkFlags compositeAlpha;
    uint32_t presentMode;
    VkBool32 clipped;
    VkSwapchainKHR oldSwapchain;
} VkSwapchainCreateInfoKHR;

typedef struct VkComponentMapping {
    uint32_t r;
    uint32_t g;
    uint32_t b;
    uint32_t a;
} VkComponentMapping;

typedef struct VkImageSubresourceRange {
    VkFlags aspectMask;
    uint32_t baseMipLevel;
    uint32_t levelCount;
    uint32_t baseArrayLayer;
    uint32_t layerCount;
} VkImageSubresourceRange;

typedef struct VkImageSubresourceLayers {
    VkFlags aspectMask;
    uint32_t mipLevel;
    uint32_t baseArrayLayer;
    uint32_t layerCount;
} VkImageSubresourceLayers;

typedef struct VkImageViewCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    VkImage image;
    uint32_t viewType;
    uint32_t format;
    VkComponentMapping components;
    VkImageSubresourceRange subresourceRange;
} VkImageViewCreateInfo;

typedef struct VkAttachmentDescription {
    VkFlags flags;
    uint32_t format;
    uint32_t samples;
    uint32_t loadOp;
    uint32_t storeOp;
    uint32_t stencilLoadOp;
    uint32_t stencilStoreOp;
    uint32_t initialLayout;
    uint32_t finalLayout;
} VkAttachmentDescription;

typedef struct VkAttachmentReference {
    uint32_t attachment;
    uint32_t layout;
} VkAttachmentReference;

typedef struct VkSubpassDescription {
    VkFlags flags;
    uint32_t pipelineBindPoint;
    uint32_t inputAttachmentCount;
    const VkAttachmentReference *pInputAttachments;
    uint32_t colorAttachmentCount;
    const VkAttachmentReference *pColorAttachments;
    const VkAttachmentReference *pResolveAttachments;
    const VkAttachmentReference *pDepthStencilAttachment;
    uint32_t preserveAttachmentCount;
    const uint32_t *pPreserveAttachments;
} VkSubpassDescription;

typedef struct VkSubpassDependency {
    uint32_t srcSubpass;
    uint32_t dstSubpass;
    VkPipelineStageFlags srcStageMask;
    VkPipelineStageFlags dstStageMask;
    VkAccessFlags srcAccessMask;
    VkAccessFlags dstAccessMask;
    VkFlags dependencyFlags;
} VkSubpassDependency;

typedef struct VkRenderPassCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t attachmentCount;
    const VkAttachmentDescription *pAttachments;
    uint32_t subpassCount;
    const VkSubpassDescription *pSubpasses;
    uint32_t dependencyCount;
    const VkSubpassDependency *pDependencies;
} VkRenderPassCreateInfo;

typedef struct VkFramebufferCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    VkRenderPass renderPass;
    uint32_t attachmentCount;
    const VkImageView *pAttachments;
    uint32_t width;
    uint32_t height;
    uint32_t layers;
} VkFramebufferCreateInfo;

typedef struct VkCommandPoolCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t queueFamilyIndex;
} VkCommandPoolCreateInfo;

typedef struct VkCommandBufferAllocateInfo {
    uint32_t sType;
    const void *pNext;
    VkCommandPool commandPool;
    uint32_t level;
    uint32_t commandBufferCount;
} VkCommandBufferAllocateInfo;

typedef struct VkCommandBufferBeginInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    const void *pInheritanceInfo;
} VkCommandBufferBeginInfo;

typedef struct VkBufferCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    VkDeviceSize size;
    VkFlags usage;
    uint32_t sharingMode;
    uint32_t queueFamilyIndexCount;
    const uint32_t *pQueueFamilyIndices;
} VkBufferCreateInfo;

typedef struct VkMemoryRequirements {
    VkDeviceSize size;
    VkDeviceSize alignment;
    uint32_t memoryTypeBits;
} VkMemoryRequirements;

typedef struct VkMemoryAllocateInfo {
    uint32_t sType;
    const void *pNext;
    VkDeviceSize allocationSize;
    uint32_t memoryTypeIndex;
} VkMemoryAllocateInfo;

typedef struct VkFenceCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
} VkFenceCreateInfo;

typedef struct VkSemaphoreCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
} VkSemaphoreCreateInfo;

typedef struct VkSubmitInfo {
    uint32_t sType;
    const void *pNext;
    uint32_t waitSemaphoreCount;
    const VkSemaphore *pWaitSemaphores;
    const VkPipelineStageFlags *pWaitDstStageMask;
    uint32_t commandBufferCount;
    const VkCommandBuffer *pCommandBuffers;
    uint32_t signalSemaphoreCount;
    const VkSemaphore *pSignalSemaphores;
} VkSubmitInfo;

typedef struct VkImageMemoryBarrier {
    uint32_t sType;
    const void *pNext;
    VkAccessFlags srcAccessMask;
    VkAccessFlags dstAccessMask;
    uint32_t oldLayout;
    uint32_t newLayout;
    uint32_t srcQueueFamilyIndex;
    uint32_t dstQueueFamilyIndex;
    VkImage image;
    VkImageSubresourceRange subresourceRange;
} VkImageMemoryBarrier;

typedef struct VkBufferImageCopy {
    VkDeviceSize bufferOffset;
    uint32_t bufferRowLength;
    uint32_t bufferImageHeight;
    VkImageSubresourceLayers imageSubresource;
    VkOffset3D imageOffset;
    VkExtent3D imageExtent;
} VkBufferImageCopy;

typedef struct VkMappedMemoryRange {
    uint32_t sType;
    const void *pNext;
    VkDeviceMemory memory;
    VkDeviceSize offset;
    VkDeviceSize size;
} VkMappedMemoryRange;

typedef union VkClearColorValue {
    float float32[4];
    int32_t int32[4];
    uint32_t uint32[4];
} VkClearColorValue;

typedef struct VkClearDepthStencilValue {
    float depth;
    uint32_t stencil;
} VkClearDepthStencilValue;

typedef union VkClearValue {
    VkClearColorValue color;
    VkClearDepthStencilValue depthStencil;
} VkClearValue;

typedef struct VkRenderPassBeginInfo {
    uint32_t sType;
    const void *pNext;
    VkRenderPass renderPass;
    VkFramebuffer framebuffer;
    VkRect2D renderArea;
    uint32_t clearValueCount;
    const VkClearValue *pClearValues;
} VkRenderPassBeginInfo;

typedef struct VkPresentInfoKHR {
    uint32_t sType;
    const void *pNext;
    uint32_t waitSemaphoreCount;
    const VkSemaphore *pWaitSemaphores;
    uint32_t swapchainCount;
    const VkSwapchainKHR *pSwapchains;
    const uint32_t *pImageIndices;
    VkResult *pResults;
} VkPresentInfoKHR;

typedef struct VkHeadlessSurfaceCreateInfoEXT {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
} VkHeadlessSurfaceCreateInfoEXT;

/* Constants used by this primitive (only the subset required). */
#define UI_GPU_SC_STRUCTURE_TYPE_APPLICATION_INFO 0u
#define UI_GPU_SC_STRUCTURE_TYPE_INSTANCE_CREATE_INFO 1u
#define UI_GPU_SC_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO 2u
#define UI_GPU_SC_STRUCTURE_TYPE_DEVICE_CREATE_INFO 3u
#define UI_GPU_SC_STRUCTURE_TYPE_SUBMIT_INFO 4u
#define UI_GPU_SC_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO 5u
#define UI_GPU_SC_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE 6u
#define UI_GPU_SC_STRUCTURE_TYPE_FENCE_CREATE_INFO 8u
#define UI_GPU_SC_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO 9u
#define UI_GPU_SC_STRUCTURE_TYPE_BUFFER_CREATE_INFO 12u
#define UI_GPU_SC_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO 15u
#define UI_GPU_SC_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO 37u
#define UI_GPU_SC_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO 38u
#define UI_GPU_SC_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO 39u
#define UI_GPU_SC_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO 40u
#define UI_GPU_SC_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO 42u
#define UI_GPU_SC_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO 43u
#define UI_GPU_SC_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER 45u
/* Verified against libvulkan.so.1.4.341 (VK_EXT_headless_surface). */
#define UI_GPU_SC_STRUCTURE_TYPE_HEADLESS_SURFACE_CREATE_INFO_EXT 1000256000u
#define UI_GPU_SC_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR 1000001000u
#define UI_GPU_SC_STRUCTURE_TYPE_PRESENT_INFO_KHR 1000001002u

#define UI_GPU_SC_SUCCESS 0
#define UI_GPU_SC_NOT_READY 1
#define UI_GPU_SC_TIMEOUT 2
#define UI_GPU_SC_INCOMPLETE 5
#define UI_GPU_SC_SUBOPTIMAL 1000001003
#define UI_GPU_SC_ERROR_OUT_OF_DATE (-1000001004)
#define UI_GPU_SC_ERROR_SURFACE_LOST (-1000000000)
#define UI_GPU_SC_ERROR_DEVICE_LOST (-4)
#define UI_GPU_SC_TRUE 1u

#define UI_GPU_SC_QUEUE_GRAPHICS_BIT 0x00000001u
#define UI_GPU_SC_QUEUE_COMPUTE_BIT 0x00000002u
#define UI_GPU_SC_QUEUE_TRANSFER_BIT 0x00000004u

#define UI_GPU_SC_MEMORY_PROPERTY_DEVICE_LOCAL_BIT 0x00000001u
#define UI_GPU_SC_MEMORY_PROPERTY_HOST_VISIBLE_BIT 0x00000002u
#define UI_GPU_SC_MEMORY_PROPERTY_HOST_COHERENT_BIT 0x00000004u

#define UI_GPU_SC_PHYSICAL_DEVICE_TYPE_CPU 4u

#define UI_GPU_SC_FORMAT_R8G8B8A8_UNORM 37u
#define UI_GPU_SC_FORMAT_R8G8B8A8_SRGB 43u
#define UI_GPU_SC_FORMAT_B8G8R8A8_UNORM 44u
#define UI_GPU_SC_FORMAT_B8G8R8A8_SRGB 50u

#define UI_GPU_SC_IMAGE_USAGE_TRANSFER_SRC_BIT 0x00000001u
#define UI_GPU_SC_IMAGE_USAGE_TRANSFER_DST_BIT 0x00000002u
#define UI_GPU_SC_IMAGE_USAGE_COLOR_ATTACHMENT_BIT 0x00000010u

#define UI_GPU_SC_IMAGE_LAYOUT_UNDEFINED 0u
#define UI_GPU_SC_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL 2u
#define UI_GPU_SC_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL 6u
#define UI_GPU_SC_IMAGE_LAYOUT_PRESENT_SRC_KHR 1000001002u
#define UI_GPU_SC_IMAGE_ASPECT_COLOR_BIT 0x00000001u
#define UI_GPU_SC_IMAGE_VIEW_TYPE_2D 1u
#define UI_GPU_SC_COMPONENT_SWIZZLE_IDENTITY 0u

#define UI_GPU_SC_SAMPLE_COUNT_1_BIT 1u
#define UI_GPU_SC_ATTACHMENT_LOAD_OP_CLEAR 1u
#define UI_GPU_SC_ATTACHMENT_STORE_OP_STORE 0u
#define UI_GPU_SC_ATTACHMENT_LOAD_OP_DONT_CARE 2u
#define UI_GPU_SC_ATTACHMENT_STORE_OP_DONT_CARE 1u
#define UI_GPU_SC_PIPELINE_BIND_POINT_GRAPHICS 0u
#define UI_GPU_SC_SUBPASS_EXTERNAL 0xFFFFFFFFu
#define UI_GPU_SC_SUBPASS_CONTENTS_INLINE 0u

#define UI_GPU_SC_PIPELINE_STAGE_TOP_OF_PIPE_BIT 0x00000001u
#define UI_GPU_SC_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT 0x00000400u
#define UI_GPU_SC_PIPELINE_STAGE_TRANSFER_BIT 0x00001000u
#define UI_GPU_SC_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT 0x00002000u
#define UI_GPU_SC_ACCESS_COLOR_ATTACHMENT_WRITE_BIT 0x00000400u
#define UI_GPU_SC_ACCESS_TRANSFER_READ_BIT 0x00000800u
#define UI_GPU_SC_ACCESS_TRANSFER_WRITE_BIT 0x00001000u

#define UI_GPU_SC_BUFFER_USAGE_TRANSFER_DST_BIT 0x00000002u
#define UI_GPU_SC_COMMAND_POOL_CREATE_TRANSIENT_BIT 0x00000001u
#define UI_GPU_SC_COMMAND_BUFFER_LEVEL_PRIMARY 0u
#define UI_GPU_SC_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT 0x00000001u
#define UI_GPU_SC_FENCE_CREATE_SIGNALED_BIT 0x00000001u
#define UI_GPU_SC_DEPENDENCY_BY_REGION_BIT 0x00000001u
#define UI_GPU_SC_WHOLE_SIZE (~(VkDeviceSize)0u)
#define UI_GPU_SC_FENCE_TIMEOUT_NS 5000000000ull
#define UI_GPU_SC_ACQUIRE_TIMEOUT_NS 5000000000ull

#define UI_GPU_SC_COMPOSITE_ALPHA_OPAQUE_BIT 0x00000001u
#define UI_GPU_SC_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT 0x00000002u
#define UI_GPU_SC_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT 0x00000004u
#define UI_GPU_SC_COMPOSITE_ALPHA_INHERIT_BIT 0x00000008u

#define UI_GPU_SC_PRESENT_MODE_IMMEDIATE 0u
#define UI_GPU_SC_PRESENT_MODE_MAILBOX 1u
#define UI_GPU_SC_PRESENT_MODE_FIFO 2u
#define UI_GPU_SC_PRESENT_MODE_FIFO_RELAXED 3u

#define UI_GPU_SC_SHARING_MODE_EXCLUSIVE 0u
#define UI_GPU_SC_SHARING_MODE_CONCURRENT 1u

typedef void (*PFN_vkVoidFunction)(void);
typedef PFN_vkVoidFunction (*PFN_vkGetInstanceProcAddr)(VkInstance, const char *);
typedef PFN_vkVoidFunction (*PFN_vkGetDeviceProcAddr)(VkDevice, const char *);
typedef VkResult (*PFN_vkEnumerateInstanceVersion)(uint32_t *);
typedef VkResult (*PFN_vkEnumerateInstanceExtensionProperties)(const char *, uint32_t *, VkExtensionProperties *);
typedef VkResult (*PFN_vkEnumerateDeviceExtensionProperties)(VkPhysicalDevice, const char *, uint32_t *, VkExtensionProperties *);
typedef VkResult (*PFN_vkCreateInstance)(const VkInstanceCreateInfo *, const void *, VkInstance *);
typedef void (*PFN_vkDestroyInstance)(VkInstance, const void *);
typedef VkResult (*PFN_vkEnumeratePhysicalDevices)(VkInstance, uint32_t *, VkPhysicalDevice *);
typedef void (*PFN_vkGetPhysicalDeviceProperties)(VkPhysicalDevice, void *);
typedef void (*PFN_vkGetPhysicalDeviceQueueFamilyProperties)(VkPhysicalDevice, uint32_t *, VkQueueFamilyProperties *);
typedef void (*PFN_vkGetPhysicalDeviceMemoryProperties)(VkPhysicalDevice, VkPhysicalDeviceMemoryProperties *);
typedef VkResult (*PFN_vkGetPhysicalDeviceSurfaceSupportKHR)(VkPhysicalDevice, uint32_t, VkSurfaceKHR, VkBool32 *);
typedef VkResult (*PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR)(VkPhysicalDevice, VkSurfaceKHR, VkSurfaceCapabilitiesKHR *);
typedef VkResult (*PFN_vkGetPhysicalDeviceSurfaceFormatsKHR)(VkPhysicalDevice, VkSurfaceKHR, uint32_t *, VkSurfaceFormatKHR *);
typedef VkResult (*PFN_vkGetPhysicalDeviceSurfacePresentModesKHR)(VkPhysicalDevice, VkSurfaceKHR, uint32_t *, uint32_t *);
typedef VkResult (*PFN_vkCreateHeadlessSurfaceEXT)(VkInstance, const VkHeadlessSurfaceCreateInfoEXT *, const void *, VkSurfaceKHR *);
typedef void (*PFN_vkDestroySurfaceKHR)(VkInstance, VkSurfaceKHR, const void *);
typedef VkResult (*PFN_vkCreateDevice)(VkPhysicalDevice, const VkDeviceCreateInfo *, const void *, VkDevice *);
typedef void (*PFN_vkDestroyDevice)(VkDevice, const void *);
typedef void (*PFN_vkGetDeviceQueue)(VkDevice, uint32_t, uint32_t, VkQueue *);
typedef VkResult (*PFN_vkDeviceWaitIdle)(VkDevice);
typedef VkResult (*PFN_vkQueueWaitIdle)(VkQueue);
typedef VkResult (*PFN_vkCreateSwapchainKHR)(VkDevice, const VkSwapchainCreateInfoKHR *, const void *, VkSwapchainKHR *);
typedef void (*PFN_vkDestroySwapchainKHR)(VkDevice, VkSwapchainKHR, const void *);
typedef VkResult (*PFN_vkGetSwapchainImagesKHR)(VkDevice, VkSwapchainKHR, uint32_t *, VkImage *);
typedef VkResult (*PFN_vkAcquireNextImageKHR)(VkDevice, VkSwapchainKHR, uint64_t, VkSemaphore, VkFence, uint32_t *);
typedef VkResult (*PFN_vkQueuePresentKHR)(VkQueue, const VkPresentInfoKHR *);
typedef VkResult (*PFN_vkCreateSemaphore)(VkDevice, const VkSemaphoreCreateInfo *, const void *, VkSemaphore *);
typedef void (*PFN_vkDestroySemaphore)(VkDevice, VkSemaphore, const void *);
typedef VkResult (*PFN_vkCreateImageView)(VkDevice, const VkImageViewCreateInfo *, const void *, VkImageView *);
typedef void (*PFN_vkDestroyImageView)(VkDevice, VkImageView, const void *);
typedef VkResult (*PFN_vkCreateRenderPass)(VkDevice, const VkRenderPassCreateInfo *, const void *, VkRenderPass *);
typedef void (*PFN_vkDestroyRenderPass)(VkDevice, VkRenderPass, const void *);
typedef VkResult (*PFN_vkCreateFramebuffer)(VkDevice, const VkFramebufferCreateInfo *, const void *, VkFramebuffer *);
typedef void (*PFN_vkDestroyFramebuffer)(VkDevice, VkFramebuffer, const void *);
typedef VkResult (*PFN_vkCreateCommandPool)(VkDevice, const VkCommandPoolCreateInfo *, const void *, VkCommandPool *);
typedef void (*PFN_vkDestroyCommandPool)(VkDevice, VkCommandPool, const void *);
typedef VkResult (*PFN_vkAllocateCommandBuffers)(VkDevice, const VkCommandBufferAllocateInfo *, VkCommandBuffer *);
typedef VkResult (*PFN_vkBeginCommandBuffer)(VkCommandBuffer, const VkCommandBufferBeginInfo *);
typedef VkResult (*PFN_vkEndCommandBuffer)(VkCommandBuffer);
typedef void (*PFN_vkCmdPipelineBarrier)(VkCommandBuffer, VkPipelineStageFlags, VkPipelineStageFlags, VkFlags, uint32_t, const void *, uint32_t, const void *, uint32_t, const VkImageMemoryBarrier *);
typedef void (*PFN_vkCmdBeginRenderPass)(VkCommandBuffer, const VkRenderPassBeginInfo *, uint32_t);
typedef void (*PFN_vkCmdEndRenderPass)(VkCommandBuffer);
typedef void (*PFN_vkCmdCopyImageToBuffer)(VkCommandBuffer, VkImage, uint32_t, VkBuffer, uint32_t, const VkBufferImageCopy *);
typedef VkResult (*PFN_vkCreateBuffer)(VkDevice, const VkBufferCreateInfo *, const void *, VkBuffer *);
typedef void (*PFN_vkDestroyBuffer)(VkDevice, VkBuffer, const void *);
typedef void (*PFN_vkGetBufferMemoryRequirements)(VkDevice, VkBuffer, VkMemoryRequirements *);
typedef VkResult (*PFN_vkBindBufferMemory)(VkDevice, VkBuffer, VkDeviceMemory, VkDeviceSize);
typedef VkResult (*PFN_vkAllocateMemory)(VkDevice, const VkMemoryAllocateInfo *, const void *, VkDeviceMemory *);
typedef void (*PFN_vkFreeMemory)(VkDevice, VkDeviceMemory, const void *);
typedef VkResult (*PFN_vkCreateFence)(VkDevice, const VkFenceCreateInfo *, const void *, VkFence *);
typedef void (*PFN_vkDestroyFence)(VkDevice, VkFence, const void *);
typedef VkResult (*PFN_vkQueueSubmit)(VkQueue, uint32_t, const VkSubmitInfo *, VkFence);
typedef VkResult (*PFN_vkWaitForFences)(VkDevice, uint32_t, const VkFence *, VkBool32, uint64_t);
typedef VkResult (*PFN_vkMapMemory)(VkDevice, VkDeviceMemory, VkDeviceSize, VkDeviceSize, VkFlags, void **);
typedef void (*PFN_vkUnmapMemory)(VkDevice, VkDeviceMemory);
typedef VkResult (*PFN_vkInvalidateMappedMemoryRanges)(VkDevice, uint32_t, const VkMappedMemoryRange *);

/* Input ABI mirrored by VkSwapchainDesc in vulkan_swapchain.ch. */
typedef struct UiGpuVkSwapchainDesc {
    uint32_t width;
    uint32_t height;
    float clear_r;
    float clear_g;
    float clear_b;
    float clear_a;
    int32_t selection;
    int32_t device_index;
    uint32_t allow_software;
    int32_t format;
    int32_t present_mode;
    uint32_t readback;
    uint32_t skip_surface_ext;
    uint32_t skip_headless_ext;
    uint32_t skip_swapchain_ext;
    uint32_t inject_no_present;
    char loader_path[UI_GPU_SC_LOADER_MAX];
} UiGpuVkSwapchainDesc;

/* Output ABI mirrored by VkSwapchainResult in vulkan_swapchain.ch. */
typedef struct UiGpuVkSwapchainResult {
    int32_t status;
    uint32_t width;
    uint32_t height;
    uint32_t image_format;
    uint32_t color_space;
    uint32_t present_mode;
    uint32_t device_index;
    uint32_t is_software;
    uint32_t surface_supported;
    uint32_t graphics_queue_family;
    uint32_t present_queue_family;
    uint32_t graphics_queues;
    uint32_t present_queues;
    uint32_t queue_family_count;
    uint32_t image_count;
    uint32_t acquired_index;
    uint32_t acquired_count;
    uint32_t presented_count;
    uint32_t readback_available;
    uint32_t readback_bytes;
    uint32_t min_image_count;
    uint32_t max_image_count;
    uint32_t min_extent_width;
    uint32_t min_extent_height;
    uint32_t max_extent_width;
    uint32_t max_extent_height;
    uint32_t current_extent_width;
    uint32_t current_extent_height;
    uint32_t supported_usage;
    uint32_t memory_type_index;
    uint64_t init_micros;
    uint64_t acquire_micros;
    uint64_t submit_micros;
    uint64_t present_micros;
    uint64_t readback_micros;
    uint64_t total_micros;
    char device_name[UI_GPU_SC_NAME_MAX];
    char message[UI_GPU_SC_MESSAGE_MAX];
} UiGpuVkSwapchainResult;

typedef struct UiGpuVkSwapchainFunctions {
    PFN_vkDestroySurfaceKHR destroy_surface;
    PFN_vkDestroyDevice destroy_device;
    PFN_vkGetDeviceQueue get_device_queue;
    PFN_vkDeviceWaitIdle device_wait_idle;
    PFN_vkQueueWaitIdle queue_wait_idle;
    PFN_vkCreateSwapchainKHR create_swapchain;
    PFN_vkDestroySwapchainKHR destroy_swapchain;
    PFN_vkGetSwapchainImagesKHR get_swapchain_images;
    PFN_vkAcquireNextImageKHR acquire_next_image;
    PFN_vkQueuePresentKHR queue_present;
    PFN_vkCreateSemaphore create_semaphore;
    PFN_vkDestroySemaphore destroy_semaphore;
    PFN_vkCreateImageView create_image_view;
    PFN_vkDestroyImageView destroy_image_view;
    PFN_vkCreateRenderPass create_render_pass;
    PFN_vkDestroyRenderPass destroy_render_pass;
    PFN_vkCreateFramebuffer create_framebuffer;
    PFN_vkDestroyFramebuffer destroy_framebuffer;
    PFN_vkCreateCommandPool create_command_pool;
    PFN_vkDestroyCommandPool destroy_command_pool;
    PFN_vkAllocateCommandBuffers allocate_command_buffers;
    PFN_vkBeginCommandBuffer begin_command_buffer;
    PFN_vkEndCommandBuffer end_command_buffer;
    PFN_vkCmdPipelineBarrier cmd_pipeline_barrier;
    PFN_vkCmdBeginRenderPass cmd_begin_render_pass;
    PFN_vkCmdEndRenderPass cmd_end_render_pass;
    PFN_vkCmdCopyImageToBuffer cmd_copy_image_to_buffer;
    PFN_vkCreateBuffer create_buffer;
    PFN_vkDestroyBuffer destroy_buffer;
    PFN_vkGetBufferMemoryRequirements get_buffer_memory_requirements;
    PFN_vkBindBufferMemory bind_buffer_memory;
    PFN_vkAllocateMemory allocate_memory;
    PFN_vkFreeMemory free_memory;
    PFN_vkCreateFence create_fence;
    PFN_vkDestroyFence destroy_fence;
    PFN_vkQueueSubmit queue_submit;
    PFN_vkWaitForFences wait_for_fences;
    PFN_vkMapMemory map_memory;
    PFN_vkUnmapMemory unmap_memory;
    PFN_vkInvalidateMappedMemoryRanges invalidate_mapped_memory_ranges;
} UiGpuVkSwapchainFunctions;

static void ui_gpu_sc_copy(char *dst, size_t cap, const char *src) {
    size_t i = 0u;
    if (cap == 0u) return;
    if (src) {
        for (; i + 1u < cap && src[i] != '\0'; i++) dst[i] = src[i];
    }
    dst[i] = '\0';
}

static void ui_gpu_sc_append(char *buf, size_t cap, const char *text) {
    size_t used;
    if (!text || cap == 0u) return;
    used = strlen(buf);
    if (used != 0u && used + 2u < cap) {
        buf[used++] = ' ';
        buf[used] = '\0';
    }
    ui_gpu_sc_copy(buf + used, cap - used, text);
}

static void ui_gpu_sc_append_int(char *buf, size_t cap, int32_t value) {
    size_t used = strlen(buf);
    char number[24];
    int pos = 23;
    int neg = value < 0;
    uint32_t v = neg ? (uint32_t)(-(int64_t)value) : (uint32_t)value;
    number[pos] = '\0';
    if (v == 0u) number[--pos] = '0';
    while (v > 0u && pos > 0) {
        number[--pos] = (char)('0' + (v % 10u));
        v /= 10u;
    }
    if (neg && pos > 0) number[--pos] = '-';
    while (number[pos] != '\0' && used + 1u < cap) buf[used++] = number[pos++];
    buf[used < cap ? used : cap - 1u] = '\0';
}

static int32_t ui_gpu_sc_fail(UiGpuVkSwapchainResult *out, int32_t status,
                              const char *message, VkResult vk_result) {
    out->status = status;
    ui_gpu_sc_copy(out->message, sizeof(out->message), message);
    if (vk_result != 0 && vk_result != UI_GPU_SC_SUCCESS) {
        size_t used = strlen(out->message);
        if (used + 8u < sizeof(out->message)) {
            out->message[used++] = ' ';
            out->message[used++] = '(';
            out->message[used++] = 'v';
            out->message[used++] = 'k';
            out->message[used++] = '=';
            out->message[used] = '\0';
            ui_gpu_sc_append_int(out->message, sizeof(out->message), vk_result);
            used = strlen(out->message);
            if (used + 2u < sizeof(out->message)) {
                out->message[used++] = ')';
                out->message[used] = '\0';
            }
        }
    }
    return status;
}

#if UI_GPU_SC_HAVE_DLFCN
static uint64_t ui_gpu_sc_now_micros(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0u;
    return (uint64_t)ts.tv_sec * 1000000ull + (uint64_t)(ts.tv_nsec / 1000);
}

static uint32_t ui_gpu_sc_version(uint32_t major, uint32_t minor, uint32_t patch) {
    return (major << 22u) | (minor << 12u) | patch;
}

static int ui_gpu_sc_contains_ci(const char *haystack, const char *needle) {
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

static int ui_gpu_sc_name_is_software(const char *name) {
    return ui_gpu_sc_contains_ci(name, "lavapipe") ||
           ui_gpu_sc_contains_ci(name, "llvmpipe") ||
           ui_gpu_sc_contains_ci(name, "swiftshader") ||
           ui_gpu_sc_contains_ci(name, "softpipe") ||
           ui_gpu_sc_contains_ci(name, "software");
}

static int ui_gpu_sc_extension_present(const VkExtensionProperties *props,
                                       uint32_t count, const char *name) {
    uint32_t i;
    for (i = 0u; i < count; i++) {
        size_t j = 0u;
        const char *a = props[i].extensionName;
        const char *b = name;
        while (a[j] != '\0' && b[j] != '\0' && a[j] == b[j]) j++;
        if (a[j] == '\0' && b[j] == '\0') return 1;
    }
    return 0;
}

static int32_t ui_gpu_sc_memory_type(const VkPhysicalDeviceMemoryProperties *memory,
                                     uint32_t type_bits, VkFlags required) {
    uint32_t i;
    for (i = 0u; i < memory->memoryTypeCount && i < UI_GPU_SC_MAX_MEMORY_TYPES; i++) {
        if ((type_bits & (1u << i)) != 0u &&
            (memory->memoryTypes[i].propertyFlags & required) == required) {
            return (int32_t)i;
        }
    }
    return -1;
}

static void ui_gpu_sc_image_barrier(VkCommandBuffer cmd,
                                    const UiGpuVkSwapchainFunctions *fn,
                                    VkImage image,
                                    uint32_t old_layout, uint32_t new_layout,
                                    VkPipelineStageFlags src_stage,
                                    VkPipelineStageFlags dst_stage,
                                    VkAccessFlags src_access,
                                    VkAccessFlags dst_access) {
    VkImageMemoryBarrier barrier;
    memset(&barrier, 0, sizeof(barrier));
    barrier.sType = UI_GPU_SC_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
    barrier.srcAccessMask = src_access;
    barrier.dstAccessMask = dst_access;
    barrier.oldLayout = old_layout;
    barrier.newLayout = new_layout;
    barrier.srcQueueFamilyIndex = 0xFFFFFFFFu;
    barrier.dstQueueFamilyIndex = 0xFFFFFFFFu;
    barrier.image = image;
    barrier.subresourceRange.aspectMask = UI_GPU_SC_IMAGE_ASPECT_COLOR_BIT;
    barrier.subresourceRange.baseMipLevel = 0u;
    barrier.subresourceRange.levelCount = 1u;
    barrier.subresourceRange.baseArrayLayer = 0u;
    barrier.subresourceRange.layerCount = 1u;
    fn->cmd_pipeline_barrier(cmd, src_stage, dst_stage, 0u,
                             0u, NULL, 0u, NULL, 1u, &barrier);
}
#endif

/*
 * Create a real headless surface and swapchain, acquire one image, clear it
 * through a render pass, optionally read it back, and present it on a
 * present-capable queue. `pixels` is optional; it is only written when
 * `desc->readback` is non-zero and the swapchain usage supports TRANSFER_SRC.
 */
int32_t ui_gpu_vk_swapchain_present(const UiGpuVkSwapchainDesc *desc,
                                    uint8_t *pixels, uint32_t capacity,
                                    UiGpuVkSwapchainResult *out) {
    if (!out) return UI_GPU_SC_INTERNAL;
    memset(out, 0, sizeof(*out));
    out->status = UI_GPU_SC_INTERNAL;
    ui_gpu_sc_copy(out->message, sizeof(out->message), "swapchain present not started");
    if (!desc) return ui_gpu_sc_fail(out, UI_GPU_SC_INVALID_ARGUMENT, "null descriptor", 0);
    if (desc->width == 0u || desc->height == 0u) {
        return ui_gpu_sc_fail(out, UI_GPU_SC_INVALID_ARGUMENT, "width and height must be non-zero", 0);
    }
    if (desc->width > 16384u || desc->height > 16384u) {
        return ui_gpu_sc_fail(out, UI_GPU_SC_INVALID_ARGUMENT, "swapchain exceeds the supported 16384x16384 bound", 0);
    }
    {
        uint64_t required = (uint64_t)desc->width * (uint64_t)desc->height * 4u;
        if (required > 0xFFFFFFFFull) {
            return ui_gpu_sc_fail(out, UI_GPU_SC_INVALID_ARGUMENT, "swapchain byte count exceeds the 32-bit result bound", 0);
        }
    }
    if (desc->readback != 0u && !pixels) {
        return ui_gpu_sc_fail(out, UI_GPU_SC_INVALID_ARGUMENT, "readback requested but pixel buffer is missing", 0);
    }
#if !UI_GPU_SC_HAVE_DLFCN
    return ui_gpu_sc_fail(out, UI_GPU_SC_UNSUPPORTED, "dlopen is unavailable on this platform", 0);
#else
    {
        const char *requested_loader = desc->loader_path[0] != '\0' ? desc->loader_path : NULL;
        void *loader = NULL;
        PFN_vkGetInstanceProcAddr get_instance_proc = NULL;
        PFN_vkGetDeviceProcAddr get_device_proc = NULL;
        PFN_vkEnumerateInstanceVersion enumerate_version = NULL;
        PFN_vkEnumerateInstanceExtensionProperties enumerate_instance_ext = NULL;
        PFN_vkEnumerateDeviceExtensionProperties enumerate_device_ext = NULL;
        PFN_vkCreateInstance create_instance = NULL;
        PFN_vkDestroyInstance destroy_instance = NULL;
        PFN_vkEnumeratePhysicalDevices enumerate_devices = NULL;
        PFN_vkGetPhysicalDeviceProperties get_props = NULL;
        PFN_vkGetPhysicalDeviceQueueFamilyProperties get_queues = NULL;
        PFN_vkGetPhysicalDeviceMemoryProperties get_memory = NULL;
        PFN_vkGetPhysicalDeviceSurfaceSupportKHR get_surface_support = NULL;
        PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR get_surface_caps = NULL;
        PFN_vkGetPhysicalDeviceSurfaceFormatsKHR get_surface_formats = NULL;
        PFN_vkGetPhysicalDeviceSurfacePresentModesKHR get_present_modes = NULL;
        PFN_vkCreateHeadlessSurfaceEXT create_headless_surface = NULL;
        PFN_vkCreateDevice create_device = NULL;
        UiGpuVkSwapchainFunctions fn;
        VkApplicationInfo app_info;
        VkInstanceCreateInfo create_info;
        const char *instance_extensions[2];
        const char *device_extensions[1];
        VkInstance instance = NULL;
        VkSurfaceKHR surface = 0u;
        VkPhysicalDevice physical[UI_GPU_SC_MAX_PHYSICAL_DEVICES];
        uint32_t physical_count = 0u;
        VkPhysicalDevice chosen = NULL;
        UiGpuScPhysicalDeviceProperties chosen_props;
        VkPhysicalDeviceMemoryProperties chosen_memory;
        VkQueueFamilyProperties chosen_queues[UI_GPU_SC_MAX_QUEUE_FAMILIES];
        uint32_t chosen_queue_count = 0u;
        uint32_t graphics_family = 0u;
        uint32_t present_family = 0u;
        uint32_t graphics_queues = 0u;
        uint32_t present_queues = 0u;
        uint32_t chosen_index = 0u;
        uint32_t chosen_software = 0u;
        int32_t best_score = -1;
        int saw_swapchain_extension = 0;
        int saw_graphics_family = 0;
        int saw_present_family = 0;
        uint32_t i;
        uint32_t loader_api;
        uint32_t instance_api;
        VkResult result;
        VkSurfaceCapabilitiesKHR caps;
        VkSurfaceFormatKHR formats[UI_GPU_SC_MAX_SURFACE_FORMATS];
        VkSurfaceFormatKHR chosen_format;
        uint32_t format_count = 0u;
        uint32_t present_modes[UI_GPU_SC_MAX_PRESENT_MODES];
        uint32_t present_mode_count = 0u;
        uint32_t chosen_present_mode = UI_GPU_SC_PRESENT_MODE_FIFO;
        uint32_t chosen_usage = UI_GPU_SC_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
        uint32_t readback_available = 0u;
        uint32_t extent_width = desc->width;
        uint32_t extent_height = desc->height;
        uint32_t image_count = 0u;
        uint32_t queue_family_indices[2];
        VkSwapchainCreateInfoKHR swapchain_info;
        VkSwapchainKHR swapchain = 0u;
        VkImage swapchain_images[UI_GPU_SC_MAX_SWAPCHAIN_IMAGES];
        uint32_t swapchain_image_count = 0u;
        uint32_t acquired_index = 0u;
        VkDeviceQueueCreateInfo queue_infos[2];
        VkDeviceCreateInfo device_info;
        float queue_priorities[2];
        VkDevice device = NULL;
        VkQueue graphics_queue = NULL;
        VkQueue present_queue = NULL;
        VkImageView view = NULL;
        VkAttachmentDescription attachment;
        VkAttachmentReference color_ref;
        VkSubpassDescription subpass;
        VkSubpassDependency dependency;
        VkRenderPassCreateInfo pass_info;
        VkRenderPass render_pass = NULL;
        VkFramebufferCreateInfo fb_info;
        VkFramebuffer framebuffer = NULL;
        VkCommandPoolCreateInfo pool_info;
        VkCommandPool pool = NULL;
        VkCommandBufferAllocateInfo cmd_alloc;
        VkCommandBuffer cmd = NULL;
        VkCommandBufferBeginInfo begin_info;
        VkClearValue clear_value;
        VkRenderPassBeginInfo pass_begin;
        VkBufferCreateInfo buffer_info;
        VkBuffer readback_buffer = NULL;
        VkDeviceMemory readback_memory = NULL;
        VkMemoryRequirements buffer_req;
        VkMemoryAllocateInfo alloc_info;
        VkSemaphore image_available = 0u;
        VkSemaphore render_finished = 0u;
        VkSemaphoreCreateInfo semaphore_info;
        VkFenceCreateInfo fence_info;
        VkFence fence = NULL;
        VkSubmitInfo submit;
        VkPresentInfoKHR present_info;
        VkResult present_result = 0;
        VkPipelineStageFlags wait_stage = UI_GPU_SC_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        void *mapped = NULL;
        int mapped_ok = 0;
        uint64_t t_start;
        uint64_t t_mark;
        int32_t saved_status = UI_GPU_SC_OK;
        uint32_t image_format = UI_GPU_SC_FORMAT_R8G8B8A8_UNORM;
        uint32_t color_space = 0u;
        uint32_t readback_coherent = 0u;
        char note[UI_GPU_SC_MESSAGE_MAX];
        int present_mode_requested = 0;
        int present_mode_fallback = 0;

        memset(&fn, 0, sizeof(fn));
        memset(&chosen_props, 0, sizeof(chosen_props));
        memset(&chosen_memory, 0, sizeof(chosen_memory));
        memset(&chosen_queues, 0, sizeof(chosen_queues));
        memset(&caps, 0, sizeof(caps));
        memset(formats, 0, sizeof(formats));
        memset(present_modes, 0, sizeof(present_modes));
        memset(&chosen_format, 0, sizeof(chosen_format));
        memset(&swapchain_info, 0, sizeof(swapchain_info));
        memset(swapchain_images, 0, sizeof(swapchain_images));
        memset(&device_info, 0, sizeof(device_info));
        memset(queue_infos, 0, sizeof(queue_infos));
        memset(&attachment, 0, sizeof(attachment));
        memset(&color_ref, 0, sizeof(color_ref));
        memset(&subpass, 0, sizeof(subpass));
        memset(&dependency, 0, sizeof(dependency));
        memset(&pass_info, 0, sizeof(pass_info));
        memset(&fb_info, 0, sizeof(fb_info));
        memset(&pool_info, 0, sizeof(pool_info));
        memset(&cmd_alloc, 0, sizeof(cmd_alloc));
        memset(&begin_info, 0, sizeof(begin_info));
        memset(&clear_value, 0, sizeof(clear_value));
        memset(&pass_begin, 0, sizeof(pass_begin));
        memset(&buffer_info, 0, sizeof(buffer_info));
        memset(&buffer_req, 0, sizeof(buffer_req));
        memset(&alloc_info, 0, sizeof(alloc_info));
        memset(&semaphore_info, 0, sizeof(semaphore_info));
        memset(&fence_info, 0, sizeof(fence_info));
        memset(&submit, 0, sizeof(submit));
        memset(&present_info, 0, sizeof(present_info));
        memset(&app_info, 0, sizeof(app_info));
        memset(&create_info, 0, sizeof(create_info));
        note[0] = '\0';

        t_start = ui_gpu_sc_now_micros();

        loader = requested_loader ? dlopen(requested_loader, RTLD_LAZY | RTLD_LOCAL)
                                  : dlopen("libvulkan.so.1", RTLD_LAZY | RTLD_LOCAL);
        if (!loader && !requested_loader) {
            loader = dlopen("libvulkan.so", RTLD_LAZY | RTLD_LOCAL);
        }
        if (!loader) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_LOADER_UNAVAILABLE,
                requested_loader ? "requested Vulkan loader path could not be loaded"
                                 : "libvulkan.so.1/libvulkan.so could not be loaded (no loader or ICD)", 0);
            goto cleanup;
        }

        get_instance_proc = (PFN_vkGetInstanceProcAddr)dlsym(loader, "vkGetInstanceProcAddr");
        get_device_proc = (PFN_vkGetDeviceProcAddr)dlsym(loader, "vkGetDeviceProcAddr");
        if (!get_instance_proc || !get_device_proc) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_LOADER_UNAVAILABLE,
                "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", 0);
            goto cleanup;
        }
        enumerate_version = (PFN_vkEnumerateInstanceVersion)get_instance_proc(NULL, "vkEnumerateInstanceVersion");
        loader_api = ui_gpu_sc_version(1u, 0u, 0u);
        if (enumerate_version) {
            uint32_t reported = 0u;
            if (enumerate_version(&reported) == UI_GPU_SC_SUCCESS && reported != 0u) loader_api = reported;
        }
        instance_api = loader_api < ui_gpu_sc_version(1u, 1u, 0u)
                           ? loader_api : ui_gpu_sc_version(1u, 1u, 0u);
        if (instance_api < ui_gpu_sc_version(1u, 0u, 0u)) instance_api = ui_gpu_sc_version(1u, 0u, 0u);

        enumerate_instance_ext = (PFN_vkEnumerateInstanceExtensionProperties)
            get_instance_proc(NULL, "vkEnumerateInstanceExtensionProperties");
        if (!enumerate_instance_ext) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_LOADER_UNAVAILABLE,
                "Vulkan loader is missing vkEnumerateInstanceExtensionProperties", 0);
            goto cleanup;
        }
        {
            VkExtensionProperties extensions[UI_GPU_SC_MAX_EXTENSIONS];
            uint32_t ext_count = 0u;
            int have_surface;
            int have_headless;
            memset(extensions, 0, sizeof(extensions));
            result = enumerate_instance_ext(NULL, &ext_count, NULL);
            if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_LOADER_UNAVAILABLE,
                    "vkEnumerateInstanceExtensionProperties(count) failed", result);
                goto cleanup;
            }
            if (ext_count > UI_GPU_SC_MAX_EXTENSIONS) ext_count = UI_GPU_SC_MAX_EXTENSIONS;
            if (ext_count != 0u) {
                result = enumerate_instance_ext(NULL, &ext_count, extensions);
                if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
                    saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_LOADER_UNAVAILABLE,
                        "vkEnumerateInstanceExtensionProperties(list) failed", result);
                    goto cleanup;
                }
            }
            have_surface = ui_gpu_sc_extension_present(extensions, ext_count, "VK_KHR_surface");
            have_headless = ui_gpu_sc_extension_present(extensions, ext_count, "VK_EXT_headless_surface");
            if (desc->skip_surface_ext != 0u) have_surface = 0;
            if (desc->skip_headless_ext != 0u) have_headless = 0;
            if (!have_surface || !have_headless) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_EXTENSION_UNAVAILABLE,
                    !have_surface && !have_headless
                        ? "VK_KHR_surface and VK_EXT_headless_surface are unavailable"
                        : (!have_surface ? "VK_KHR_surface is unavailable"
                                         : "VK_EXT_headless_surface is unavailable"), 0);
                goto cleanup;
            }
        }

        create_instance = (PFN_vkCreateInstance)get_instance_proc(NULL, "vkCreateInstance");
        if (!create_instance) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_LOADER_UNAVAILABLE,
                "Vulkan loader is missing vkCreateInstance", 0);
            goto cleanup;
        }
        instance_extensions[0] = "VK_KHR_surface";
        instance_extensions[1] = "VK_EXT_headless_surface";
        app_info.sType = UI_GPU_SC_STRUCTURE_TYPE_APPLICATION_INFO;
        app_info.pApplicationName = "Chemical UI headless swapchain";
        app_info.applicationVersion = 1u;
        app_info.pEngineName = "Chemical";
        app_info.engineVersion = 1u;
        app_info.apiVersion = instance_api;
        create_info.sType = UI_GPU_SC_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
        create_info.pApplicationInfo = &app_info;
        create_info.enabledExtensionCount = 2u;
        create_info.ppEnabledExtensionNames = instance_extensions;
        result = create_instance(&create_info, NULL, &instance);
        if (result != UI_GPU_SC_SUCCESS || instance == NULL) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_INSTANCE_FAILED, "vkCreateInstance failed", result);
            goto cleanup;
        }
        destroy_instance = (PFN_vkDestroyInstance)get_instance_proc(instance, "vkDestroyInstance");
        if (!destroy_instance) destroy_instance = (PFN_vkDestroyInstance)dlsym(loader, "vkDestroyInstance");
        enumerate_devices = (PFN_vkEnumeratePhysicalDevices)get_instance_proc(instance, "vkEnumeratePhysicalDevices");
        get_props = (PFN_vkGetPhysicalDeviceProperties)get_instance_proc(instance, "vkGetPhysicalDeviceProperties");
        get_queues = (PFN_vkGetPhysicalDeviceQueueFamilyProperties)get_instance_proc(instance, "vkGetPhysicalDeviceQueueFamilyProperties");
        get_memory = (PFN_vkGetPhysicalDeviceMemoryProperties)get_instance_proc(instance, "vkGetPhysicalDeviceMemoryProperties");
        get_surface_support = (PFN_vkGetPhysicalDeviceSurfaceSupportKHR)
            get_instance_proc(instance, "vkGetPhysicalDeviceSurfaceSupportKHR");
        get_surface_caps = (PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR)
            get_instance_proc(instance, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR");
        get_surface_formats = (PFN_vkGetPhysicalDeviceSurfaceFormatsKHR)
            get_instance_proc(instance, "vkGetPhysicalDeviceSurfaceFormatsKHR");
        get_present_modes = (PFN_vkGetPhysicalDeviceSurfacePresentModesKHR)
            get_instance_proc(instance, "vkGetPhysicalDeviceSurfacePresentModesKHR");
        enumerate_device_ext = (PFN_vkEnumerateDeviceExtensionProperties)
            get_instance_proc(instance, "vkEnumerateDeviceExtensionProperties");
        create_headless_surface = (PFN_vkCreateHeadlessSurfaceEXT)
            get_instance_proc(instance, "vkCreateHeadlessSurfaceEXT");
        fn.destroy_surface = (PFN_vkDestroySurfaceKHR)
            get_instance_proc(instance, "vkDestroySurfaceKHR");
        if (!fn.destroy_surface) fn.destroy_surface = (PFN_vkDestroySurfaceKHR)dlsym(loader, "vkDestroySurfaceKHR");
        create_device = (PFN_vkCreateDevice)get_instance_proc(instance, "vkCreateDevice");
        if (!destroy_instance || !enumerate_devices || !get_props || !get_queues ||
            !get_memory || !get_surface_support || !get_surface_caps ||
            !get_surface_formats || !get_present_modes || !enumerate_device_ext ||
            !create_headless_surface || !create_device) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_INSTANCE_FAILED,
                "Vulkan instance is missing required entry points", 0);
            goto cleanup;
        }
        {
            VkHeadlessSurfaceCreateInfoEXT surface_info;
            memset(&surface_info, 0, sizeof(surface_info));
            surface_info.sType = UI_GPU_SC_STRUCTURE_TYPE_HEADLESS_SURFACE_CREATE_INFO_EXT;
            result = create_headless_surface(instance, &surface_info, NULL, &surface);
            if (result != UI_GPU_SC_SUCCESS || surface == 0u) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SURFACE_FAILED,
                    "vkCreateHeadlessSurfaceEXT failed", result);
                goto cleanup;
            }
        }

        result = enumerate_devices(instance, &physical_count, NULL);
        if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_ENUMERATE_FAILED,
                "vkEnumeratePhysicalDevices(count) failed", result);
            goto cleanup;
        }
        if (physical_count == 0u) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_NO_DEVICE,
                "Vulkan loader/instance present but no physical device was enumerated", 0);
            goto cleanup;
        }
        if (physical_count > UI_GPU_SC_MAX_PHYSICAL_DEVICES) physical_count = UI_GPU_SC_MAX_PHYSICAL_DEVICES;
        result = enumerate_devices(instance, &physical_count, physical);
        if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_ENUMERATE_FAILED,
                "vkEnumeratePhysicalDevices(devices) failed", result);
            goto cleanup;
        }
        if (desc->skip_swapchain_ext != 0u) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_EXTENSION_UNAVAILABLE,
                "VK_KHR_swapchain is unavailable (injected skip)", 0);
            goto cleanup;
        }
        out->queue_family_count = 0u;

        for (i = 0u; i < physical_count; i++) {
            UiGpuScPhysicalDeviceProperties props;
            VkQueueFamilyProperties queues[UI_GPU_SC_MAX_QUEUE_FAMILIES];
            uint32_t queue_count = UI_GPU_SC_MAX_QUEUE_FAMILIES;
            uint32_t family = 0u;
            uint32_t family_queues = 0u;
            uint32_t soft;
            uint32_t j;
            int32_t score;
            int has_graphics = 0;
            int has_present = 0;
            int has_swapchain_ext = 0;
            memset(&props, 0, sizeof(props));
            memset(queues, 0, sizeof(queues));
            get_props(physical[i], &props);
            soft = (props.deviceType == UI_GPU_SC_PHYSICAL_DEVICE_TYPE_CPU) ||
                   ui_gpu_sc_name_is_software(props.deviceName);
            {
                VkExtensionProperties extensions[UI_GPU_SC_MAX_EXTENSIONS];
                uint32_t ext_count = 0u;
                memset(extensions, 0, sizeof(extensions));
                result = enumerate_device_ext(physical[i], NULL, &ext_count, NULL);
                if (result == UI_GPU_SC_SUCCESS || result == UI_GPU_SC_INCOMPLETE) {
                    if (ext_count > UI_GPU_SC_MAX_EXTENSIONS) ext_count = UI_GPU_SC_MAX_EXTENSIONS;
                    if (ext_count != 0u) {
                        result = enumerate_device_ext(physical[i], NULL, &ext_count, extensions);
                        if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) ext_count = 0u;
                    }
                    has_swapchain_ext = ui_gpu_sc_extension_present(extensions, ext_count, "VK_KHR_swapchain");
                }
            }
            if (!has_swapchain_ext) continue;
            saw_swapchain_extension = 1;
            if (desc->selection == UI_GPU_SC_SELECT_INDEX) {
                if ((int32_t)i != desc->device_index) continue;
            } else if (desc->selection == UI_GPU_SC_SELECT_HARDWARE) {
                if (soft) continue;
            } else if (desc->selection == UI_GPU_SC_SELECT_SOFTWARE) {
                if (!soft) continue;
            } else if (soft && desc->allow_software == 0u) {
                continue;
            }
            get_queues(physical[i], &queue_count, NULL);
            if (queue_count > UI_GPU_SC_MAX_QUEUE_FAMILIES) queue_count = UI_GPU_SC_MAX_QUEUE_FAMILIES;
            if (queue_count == 0u) continue;
            get_queues(physical[i], &queue_count, queues);
            for (j = 0u; j < queue_count; j++) {
                if ((queues[j].queueFlags & UI_GPU_SC_QUEUE_GRAPHICS_BIT) != 0u) {
                    if (!has_graphics) {
                        family = j;
                        family_queues = queues[j].queueCount;
                        has_graphics = 1;
                        break;
                    }
                }
            }
            if (!has_graphics) continue;
            saw_graphics_family = 1;
            {
                VkBool32 support = 0u;
                if (desc->inject_no_present == 0u &&
                    get_surface_support(physical[i], family, surface, &support) == UI_GPU_SC_SUCCESS &&
                    support != 0u) {
                    present_family = family;
                    present_queues = family_queues;
                    has_present = 1;
                }
            }
            if (!has_present) {
                /* Try a non-graphics present-capable family. */
                for (j = 0u; j < queue_count; j++) {
                    VkBool32 support = 0u;
                    if (j == family) continue;
                    if (desc->inject_no_present == 0u &&
                        get_surface_support(physical[i], j, surface, &support) == UI_GPU_SC_SUCCESS &&
                        support != 0u) {
                        present_family = j;
                        present_queues = queues[j].queueCount;
                        has_present = 1;
                        break;
                    }
                }
            }
            if (!has_present) continue;
            saw_present_family = 1;
            score = soft ? 0 : 1;
            if (props.deviceType == 1u) score = soft ? 0 : 3;      /* integrated */
            if (props.deviceType == 2u) score = soft ? 0 : 4;      /* discrete */
            if (props.deviceType == 3u) score = soft ? 0 : 2;      /* virtual */
            if (desc->selection == UI_GPU_SC_SELECT_INDEX) score = 1000;
            if (score > best_score) {
                best_score = score;
                chosen = physical[i];
                chosen_props = props;
                chosen_index = i;
                chosen_software = soft ? 1u : 0u;
                chosen_queue_count = queue_count;
                graphics_family = family;
                graphics_queues = family_queues;
                memcpy(chosen_queues, queues, sizeof(queues));
            }
        }
        if (!chosen) {
            if (desc->selection == UI_GPU_SC_SELECT_INDEX) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_NO_DEVICE,
                    "requested Vulkan device index was not found (or lacks graphics/present/swapchain)", 0);
                goto cleanup;
            }
            if (!saw_swapchain_extension) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_EXTENSION_UNAVAILABLE,
                    "no physical device exposes VK_KHR_swapchain", 0);
            } else if (saw_graphics_family && !saw_present_family) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_PRESENT_UNSUPPORTED,
                    "no graphics queue family supports presentation to the headless surface", 0);
            } else {
                const char *why = "no Vulkan physical device exposes a graphics/present queue";
                if (desc->selection == UI_GPU_SC_SELECT_HARDWARE) {
                    why = "no hardware Vulkan device with a graphics/present queue is available";
                } else if (desc->selection == UI_GPU_SC_SELECT_SOFTWARE) {
                    why = "no software Vulkan device with a graphics/present queue is available";
                } else if (desc->selection == UI_GPU_SC_SELECT_AUTO) {
                    why = "no Vulkan device with a graphics/present queue is available (software may be disallowed)";
                }
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_NO_DEVICE, why, 0);
            }
            goto cleanup;
        }
        get_memory(chosen, &chosen_memory);
        out->device_index = chosen_index;
        ui_gpu_sc_copy(out->device_name, sizeof(out->device_name), chosen_props.deviceName);
        out->is_software = chosen_software;
        out->graphics_queue_family = graphics_family;
        out->present_queue_family = present_family;
        out->graphics_queues = graphics_queues;
        out->present_queues = present_queues;
        out->queue_family_count = chosen_queue_count;
        out->surface_supported = 1u;

        result = get_surface_caps(chosen, surface, &caps);
        if (result != UI_GPU_SC_SUCCESS) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SURFACE_FAILED,
                "vkGetPhysicalDeviceSurfaceCapabilitiesKHR failed", result);
            goto cleanup;
        }
        out->min_image_count = caps.minImageCount;
        out->max_image_count = caps.maxImageCount;
        out->min_extent_width = caps.minImageExtent.width;
        out->min_extent_height = caps.minImageExtent.height;
        out->max_extent_width = caps.maxImageExtent.width;
        out->max_extent_height = caps.maxImageExtent.height;
        out->current_extent_width = caps.currentExtent.width;
        out->current_extent_height = caps.currentExtent.height;
        out->supported_usage = caps.supportedUsageFlags;

        format_count = 0u;
        result = get_surface_formats(chosen, surface, &format_count, NULL);
        if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SURFACE_FAILED,
                "vkGetPhysicalDeviceSurfaceFormatsKHR(count) failed", result);
            goto cleanup;
        }
        if (format_count == 0u) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_UNSUPPORTED,
                "headless surface reports no swapchain formats", 0);
            goto cleanup;
        }
        if (format_count > UI_GPU_SC_MAX_SURFACE_FORMATS) format_count = UI_GPU_SC_MAX_SURFACE_FORMATS;
        result = get_surface_formats(chosen, surface, &format_count, formats);
        if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SURFACE_FAILED,
                "vkGetPhysicalDeviceSurfaceFormatsKHR(list) failed", result);
            goto cleanup;
        }
        {
            int explicit_format = 0;
            int found = 0;
            uint32_t k;
            switch (desc->format) {
                case UI_GPU_SC_FORMAT_BGRA8_UNORM: image_format = UI_GPU_SC_FORMAT_B8G8R8A8_UNORM; explicit_format = 1; break;
                case UI_GPU_SC_FORMAT_RGBA8_UNORM: image_format = UI_GPU_SC_FORMAT_R8G8B8A8_UNORM; explicit_format = 1; break;
                case UI_GPU_SC_FORMAT_BGRA8_SRGB: image_format = UI_GPU_SC_FORMAT_B8G8R8A8_SRGB; explicit_format = 1; break;
                case UI_GPU_SC_FORMAT_RGBA8_SRGB: image_format = UI_GPU_SC_FORMAT_R8G8B8A8_SRGB; explicit_format = 1; break;
                default: explicit_format = 0; break;
            }
            if (explicit_format) {
                for (k = 0u; k < format_count; k++) {
                    if (formats[k].format == image_format) {
                        chosen_format = formats[k];
                        found = 1;
                        break;
                    }
                }
                if (!found) {
                    saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_UNSUPPORTED,
                        "requested swapchain format is not exposed by the headless surface", 0);
                    goto cleanup;
                }
            } else {
                /* Prefer 8-bit UNORM for exact clear-color readback, then sRGB. */
                static const uint32_t preferred[] = {
                    UI_GPU_SC_FORMAT_B8G8R8A8_UNORM,
                    UI_GPU_SC_FORMAT_R8G8B8A8_UNORM,
                    UI_GPU_SC_FORMAT_B8G8R8A8_SRGB,
                    UI_GPU_SC_FORMAT_R8G8B8A8_SRGB
                };
                uint32_t p;
                for (p = 0u; p < (uint32_t)(sizeof(preferred) / sizeof(preferred[0])) && !found; p++) {
                    for (k = 0u; k < format_count; k++) {
                        if (formats[k].format == preferred[p]) {
                            chosen_format = formats[k];
                            found = 1;
                            break;
                        }
                    }
                }
                if (!found) {
                    chosen_format = formats[0];
                    found = 1;
                }
            }
            image_format = chosen_format.format;
            color_space = chosen_format.colorSpace;
        }

        present_mode_count = 0u;
        result = get_present_modes(chosen, surface, &present_mode_count, NULL);
        if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_PRESENT_UNSUPPORTED,
                "vkGetPhysicalDeviceSurfacePresentModesKHR(count) failed", result);
            goto cleanup;
        }
        if (present_mode_count > UI_GPU_SC_MAX_PRESENT_MODES) present_mode_count = UI_GPU_SC_MAX_PRESENT_MODES;
        if (present_mode_count != 0u) {
            result = get_present_modes(chosen, surface, &present_mode_count, present_modes);
            if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_PRESENT_UNSUPPORTED,
                    "vkGetPhysicalDeviceSurfacePresentModesKHR(list) failed", result);
                goto cleanup;
            }
        }
        {
            uint32_t requested = UI_GPU_SC_PRESENT_MODE_FIFO;
            uint32_t requested_explicit = requested;
            uint32_t k;
            int found = 0;
            present_mode_requested = desc->present_mode != UI_GPU_SC_MODE_AUTO ? 1 : 0;
            switch (desc->present_mode) {
                case UI_GPU_SC_MODE_FIFO: requested = UI_GPU_SC_PRESENT_MODE_FIFO; break;
                case UI_GPU_SC_MODE_MAILBOX: requested = UI_GPU_SC_PRESENT_MODE_MAILBOX; break;
                case UI_GPU_SC_MODE_IMMEDIATE: requested = UI_GPU_SC_PRESENT_MODE_IMMEDIATE; break;
                case UI_GPU_SC_MODE_FIFO_RELAXED: requested = UI_GPU_SC_PRESENT_MODE_FIFO_RELAXED; break;
                default: requested = UI_GPU_SC_PRESENT_MODE_FIFO; break;
            }
            requested_explicit = requested;
            for (k = 0u; k < present_mode_count; k++) {
                if (present_modes[k] == requested) { found = 1; break; }
            }
            if (!found) {
                for (k = 0u; k < present_mode_count; k++) {
                    if (present_modes[k] == UI_GPU_SC_PRESENT_MODE_FIFO) { requested = UI_GPU_SC_PRESENT_MODE_FIFO; found = 1; break; }
                }
            }
            if (!found && present_mode_count != 0u) {
                requested = present_modes[0];
                found = 1;
            }
            if (!found) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_PRESENT_UNSUPPORTED,
                    "headless surface reports no present modes", 0);
                goto cleanup;
            }
            chosen_present_mode = requested;
            present_mode_fallback = present_mode_requested && requested != requested_explicit;
        }

        if (caps.currentExtent.width != 0xFFFFFFFFu && caps.currentExtent.width != 0u) {
            extent_width = caps.currentExtent.width;
        } else {
            extent_width = desc->width;
        }
        if (caps.currentExtent.height != 0xFFFFFFFFu && caps.currentExtent.height != 0u) {
            extent_height = caps.currentExtent.height;
        } else {
            extent_height = desc->height;
        }
        if (extent_width < caps.minImageExtent.width) extent_width = caps.minImageExtent.width;
        if (extent_width > caps.maxImageExtent.width) extent_width = caps.maxImageExtent.width;
        if (extent_height < caps.minImageExtent.height) extent_height = caps.minImageExtent.height;
        if (extent_height > caps.maxImageExtent.height) extent_height = caps.maxImageExtent.height;
        if (extent_width == 0u || extent_height == 0u) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_UNSUPPORTED,
                "headless surface produced a zero swapchain extent", 0);
            goto cleanup;
        }

        image_count = caps.minImageCount + 1u;
        if (caps.maxImageCount != 0u && image_count > caps.maxImageCount) image_count = caps.maxImageCount;
        if (image_count < 1u) image_count = 1u;
        chosen_usage = UI_GPU_SC_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
        if (desc->readback != 0u &&
            (caps.supportedUsageFlags & UI_GPU_SC_IMAGE_USAGE_TRANSFER_SRC_BIT) != 0u) {
            chosen_usage |= UI_GPU_SC_IMAGE_USAGE_TRANSFER_SRC_BIT;
            readback_available = 1u;
        }
        if (readback_available) {
            uint64_t actual_required = (uint64_t)extent_width * (uint64_t)extent_height * 4u;
            if (actual_required > 0xFFFFFFFFull) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_INVALID_ARGUMENT,
                    "actual swapchain byte count exceeds the 32-bit result bound", 0);
                goto cleanup;
            }
            if (capacity < (uint32_t)actual_required) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_INVALID_ARGUMENT,
                    "pixel buffer is too small for the actual swapchain extent", 0);
                goto cleanup;
            }
            out->readback_bytes = (uint32_t)actual_required;
        } else {
            out->readback_bytes = 0u;
            if (desc->readback != 0u) {
                ui_gpu_sc_append(note, sizeof(note),
                    "readback unavailable: swapchain usage lacks TRANSFER_SRC");
            }
        }
        if (present_mode_fallback) {
            ui_gpu_sc_append(note, sizeof(note),
                "requested present mode unavailable; using a supported mode");
        }

        queue_priorities[0] = 1.0f;
        queue_priorities[1] = 1.0f;
        queue_infos[0].sType = UI_GPU_SC_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
        queue_infos[0].queueFamilyIndex = graphics_family;
        queue_infos[0].queueCount = 1u;
        queue_infos[0].pQueuePriorities = &queue_priorities[0];
        if (present_family == graphics_family) {
            device_info.queueCreateInfoCount = 1u;
        } else {
            queue_infos[1].sType = UI_GPU_SC_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
            queue_infos[1].queueFamilyIndex = present_family;
            queue_infos[1].queueCount = 1u;
            queue_infos[1].pQueuePriorities = &queue_priorities[1];
            device_info.queueCreateInfoCount = 2u;
        }
        device_extensions[0] = "VK_KHR_swapchain";
        device_info.sType = UI_GPU_SC_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
        device_info.pQueueCreateInfos = queue_infos;
        device_info.enabledExtensionCount = 1u;
        device_info.ppEnabledExtensionNames = device_extensions;
        result = create_device(chosen, &device_info, NULL, &device);
        if (result != UI_GPU_SC_SUCCESS || device == NULL) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_DEVICE_FAILED, "vkCreateDevice failed", result);
            goto cleanup;
        }

#define UI_GPU_SC_LOAD_DEVICE_FN(field, name) \
        fn.field = (void *)get_device_proc(device, name)
        UI_GPU_SC_LOAD_DEVICE_FN(destroy_device, "vkDestroyDevice");
        UI_GPU_SC_LOAD_DEVICE_FN(get_device_queue, "vkGetDeviceQueue");
        UI_GPU_SC_LOAD_DEVICE_FN(device_wait_idle, "vkDeviceWaitIdle");
        UI_GPU_SC_LOAD_DEVICE_FN(queue_wait_idle, "vkQueueWaitIdle");
        UI_GPU_SC_LOAD_DEVICE_FN(create_swapchain, "vkCreateSwapchainKHR");
        UI_GPU_SC_LOAD_DEVICE_FN(destroy_swapchain, "vkDestroySwapchainKHR");
        UI_GPU_SC_LOAD_DEVICE_FN(get_swapchain_images, "vkGetSwapchainImagesKHR");
        UI_GPU_SC_LOAD_DEVICE_FN(acquire_next_image, "vkAcquireNextImageKHR");
        UI_GPU_SC_LOAD_DEVICE_FN(queue_present, "vkQueuePresentKHR");
        UI_GPU_SC_LOAD_DEVICE_FN(create_semaphore, "vkCreateSemaphore");
        UI_GPU_SC_LOAD_DEVICE_FN(destroy_semaphore, "vkDestroySemaphore");
        UI_GPU_SC_LOAD_DEVICE_FN(create_image_view, "vkCreateImageView");
        UI_GPU_SC_LOAD_DEVICE_FN(destroy_image_view, "vkDestroyImageView");
        UI_GPU_SC_LOAD_DEVICE_FN(create_render_pass, "vkCreateRenderPass");
        UI_GPU_SC_LOAD_DEVICE_FN(destroy_render_pass, "vkDestroyRenderPass");
        UI_GPU_SC_LOAD_DEVICE_FN(create_framebuffer, "vkCreateFramebuffer");
        UI_GPU_SC_LOAD_DEVICE_FN(destroy_framebuffer, "vkDestroyFramebuffer");
        UI_GPU_SC_LOAD_DEVICE_FN(create_command_pool, "vkCreateCommandPool");
        UI_GPU_SC_LOAD_DEVICE_FN(destroy_command_pool, "vkDestroyCommandPool");
        UI_GPU_SC_LOAD_DEVICE_FN(allocate_command_buffers, "vkAllocateCommandBuffers");
        UI_GPU_SC_LOAD_DEVICE_FN(begin_command_buffer, "vkBeginCommandBuffer");
        UI_GPU_SC_LOAD_DEVICE_FN(end_command_buffer, "vkEndCommandBuffer");
        UI_GPU_SC_LOAD_DEVICE_FN(cmd_pipeline_barrier, "vkCmdPipelineBarrier");
        UI_GPU_SC_LOAD_DEVICE_FN(cmd_begin_render_pass, "vkCmdBeginRenderPass");
        UI_GPU_SC_LOAD_DEVICE_FN(cmd_end_render_pass, "vkCmdEndRenderPass");
        UI_GPU_SC_LOAD_DEVICE_FN(cmd_copy_image_to_buffer, "vkCmdCopyImageToBuffer");
        UI_GPU_SC_LOAD_DEVICE_FN(create_buffer, "vkCreateBuffer");
        UI_GPU_SC_LOAD_DEVICE_FN(destroy_buffer, "vkDestroyBuffer");
        UI_GPU_SC_LOAD_DEVICE_FN(get_buffer_memory_requirements, "vkGetBufferMemoryRequirements");
        UI_GPU_SC_LOAD_DEVICE_FN(bind_buffer_memory, "vkBindBufferMemory");
        UI_GPU_SC_LOAD_DEVICE_FN(allocate_memory, "vkAllocateMemory");
        UI_GPU_SC_LOAD_DEVICE_FN(free_memory, "vkFreeMemory");
        UI_GPU_SC_LOAD_DEVICE_FN(create_fence, "vkCreateFence");
        UI_GPU_SC_LOAD_DEVICE_FN(destroy_fence, "vkDestroyFence");
        UI_GPU_SC_LOAD_DEVICE_FN(queue_submit, "vkQueueSubmit");
        UI_GPU_SC_LOAD_DEVICE_FN(wait_for_fences, "vkWaitForFences");
        UI_GPU_SC_LOAD_DEVICE_FN(map_memory, "vkMapMemory");
        UI_GPU_SC_LOAD_DEVICE_FN(unmap_memory, "vkUnmapMemory");
        UI_GPU_SC_LOAD_DEVICE_FN(invalidate_mapped_memory_ranges, "vkInvalidateMappedMemoryRanges");
#undef UI_GPU_SC_LOAD_DEVICE_FN
        if (!fn.destroy_device) {
            fn.destroy_device = (PFN_vkDestroyDevice)get_instance_proc(instance, "vkDestroyDevice");
            if (!fn.destroy_device) fn.destroy_device = (PFN_vkDestroyDevice)dlsym(loader, "vkDestroyDevice");
        }
        if (!fn.device_wait_idle) {
            fn.device_wait_idle = (PFN_vkDeviceWaitIdle)get_instance_proc(instance, "vkDeviceWaitIdle");
            if (!fn.device_wait_idle) fn.device_wait_idle = (PFN_vkDeviceWaitIdle)dlsym(loader, "vkDeviceWaitIdle");
        }
        if (!fn.get_device_queue || !fn.device_wait_idle || !fn.create_swapchain ||
            !fn.destroy_swapchain || !fn.get_swapchain_images || !fn.acquire_next_image ||
            !fn.queue_present || !fn.create_semaphore || !fn.destroy_semaphore ||
            !fn.create_image_view || !fn.destroy_image_view || !fn.create_render_pass ||
            !fn.destroy_render_pass || !fn.create_framebuffer || !fn.destroy_framebuffer ||
            !fn.create_command_pool || !fn.destroy_command_pool || !fn.allocate_command_buffers ||
            !fn.begin_command_buffer || !fn.end_command_buffer || !fn.cmd_pipeline_barrier ||
            !fn.cmd_begin_render_pass || !fn.cmd_end_render_pass || !fn.create_buffer ||
            !fn.destroy_buffer || !fn.get_buffer_memory_requirements || !fn.bind_buffer_memory ||
            !fn.allocate_memory || !fn.free_memory || !fn.create_fence || !fn.destroy_fence ||
            !fn.queue_submit || !fn.wait_for_fences || !fn.map_memory || !fn.unmap_memory ||
            !fn.invalidate_mapped_memory_ranges) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_INTERNAL,
                "logical device is missing required device-level entry points", 0);
            goto cleanup;
        }
        if (readback_available && !fn.cmd_copy_image_to_buffer) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_INTERNAL,
                "logical device is missing vkCmdCopyImageToBuffer for readback", 0);
            goto cleanup;
        }

        fn.get_device_queue(device, graphics_family, 0u, &graphics_queue);
        if (!graphics_queue) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_DEVICE_FAILED,
                "vkGetDeviceQueue returned no graphics queue", 0);
            goto cleanup;
        }
        if (present_family == graphics_family) {
            present_queue = graphics_queue;
        } else {
            fn.get_device_queue(device, present_family, 0u, &present_queue);
            if (!present_queue) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_DEVICE_FAILED,
                    "vkGetDeviceQueue returned no present queue", 0);
                goto cleanup;
            }
        }

        swapchain_info.sType = UI_GPU_SC_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR;
        swapchain_info.surface = surface;
        swapchain_info.minImageCount = image_count;
        swapchain_info.imageFormat = image_format;
        swapchain_info.imageColorSpace = color_space;
        swapchain_info.imageExtent.width = extent_width;
        swapchain_info.imageExtent.height = extent_height;
        swapchain_info.imageArrayLayers = 1u;
        swapchain_info.imageUsage = chosen_usage;
        if (present_family == graphics_family) {
            swapchain_info.imageSharingMode = UI_GPU_SC_SHARING_MODE_EXCLUSIVE;
            swapchain_info.queueFamilyIndexCount = 0u;
            swapchain_info.pQueueFamilyIndices = NULL;
        } else {
            /* Concurrent sharing avoids an ownership transfer before present. */
            queue_family_indices[0] = graphics_family;
            queue_family_indices[1] = present_family;
            swapchain_info.imageSharingMode = UI_GPU_SC_SHARING_MODE_CONCURRENT;
            swapchain_info.queueFamilyIndexCount = 2u;
            swapchain_info.pQueueFamilyIndices = queue_family_indices;
        }
        swapchain_info.preTransform = caps.currentTransform;
        if ((caps.supportedCompositeAlpha & UI_GPU_SC_COMPOSITE_ALPHA_OPAQUE_BIT) != 0u) {
            swapchain_info.compositeAlpha = UI_GPU_SC_COMPOSITE_ALPHA_OPAQUE_BIT;
        } else if ((caps.supportedCompositeAlpha & UI_GPU_SC_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT) != 0u) {
            swapchain_info.compositeAlpha = UI_GPU_SC_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT;
        } else if ((caps.supportedCompositeAlpha & UI_GPU_SC_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT) != 0u) {
            swapchain_info.compositeAlpha = UI_GPU_SC_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT;
        } else {
            swapchain_info.compositeAlpha = UI_GPU_SC_COMPOSITE_ALPHA_INHERIT_BIT;
        }
        swapchain_info.presentMode = chosen_present_mode;
        swapchain_info.clipped = UI_GPU_SC_TRUE;
        swapchain_info.oldSwapchain = 0u;
        result = fn.create_swapchain(device, &swapchain_info, NULL, &swapchain);
        if (result != UI_GPU_SC_SUCCESS || swapchain == 0u) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SWAPCHAIN_FAILED, "vkCreateSwapchainKHR failed", result);
            goto cleanup;
        }
        swapchain_image_count = 0u;
        result = fn.get_swapchain_images(device, swapchain, &swapchain_image_count, NULL);
        if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SWAPCHAIN_FAILED,
                "vkGetSwapchainImagesKHR(count) failed", result);
            goto cleanup;
        }
        if (swapchain_image_count == 0u) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SWAPCHAIN_FAILED,
                "swapchain exposed zero images", 0);
            goto cleanup;
        }
        if (swapchain_image_count > UI_GPU_SC_MAX_SWAPCHAIN_IMAGES) {
            swapchain_image_count = UI_GPU_SC_MAX_SWAPCHAIN_IMAGES;
        }
        result = fn.get_swapchain_images(device, swapchain, &swapchain_image_count, swapchain_images);
        if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_INCOMPLETE) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SWAPCHAIN_FAILED,
                "vkGetSwapchainImagesKHR(list) failed", result);
            goto cleanup;
        }
        out->image_count = swapchain_image_count;
        out->width = extent_width;
        out->height = extent_height;
        out->image_format = image_format;
        out->color_space = color_space;
        out->present_mode = chosen_present_mode;
        out->readback_available = readback_available;

        semaphore_info.sType = UI_GPU_SC_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO;
        result = fn.create_semaphore(device, &semaphore_info, NULL, &image_available);
        if (result != UI_GPU_SC_SUCCESS || image_available == 0u) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SWAPCHAIN_FAILED,
                "vkCreateSemaphore(image available) failed", result);
            goto cleanup;
        }
        result = fn.create_semaphore(device, &semaphore_info, NULL, &render_finished);
        if (result != UI_GPU_SC_SUCCESS || render_finished == 0u) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SWAPCHAIN_FAILED,
                "vkCreateSemaphore(render finished) failed", result);
            goto cleanup;
        }
        fence_info.sType = UI_GPU_SC_STRUCTURE_TYPE_FENCE_CREATE_INFO;
        fence_info.flags = 0u;
        result = fn.create_fence(device, &fence_info, NULL, &fence);
        if (result != UI_GPU_SC_SUCCESS || fence == NULL) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_FENCE_FAILED, "vkCreateFence failed", result);
            goto cleanup;
        }
        pool_info.sType = UI_GPU_SC_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
        pool_info.flags = UI_GPU_SC_COMMAND_POOL_CREATE_TRANSIENT_BIT;
        pool_info.queueFamilyIndex = graphics_family;
        result = fn.create_command_pool(device, &pool_info, NULL, &pool);
        if (result != UI_GPU_SC_SUCCESS || pool == NULL) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_COMMAND_FAILED, "vkCreateCommandPool failed", result);
            goto cleanup;
        }

        if (readback_available) {
            buffer_info.sType = UI_GPU_SC_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
            buffer_info.size = out->readback_bytes;
            buffer_info.usage = UI_GPU_SC_BUFFER_USAGE_TRANSFER_DST_BIT;
            buffer_info.sharingMode = UI_GPU_SC_SHARING_MODE_EXCLUSIVE;
            result = fn.create_buffer(device, &buffer_info, NULL, &readback_buffer);
            if (result != UI_GPU_SC_SUCCESS || readback_buffer == NULL) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_MEMORY_FAILED,
                    "vkCreateBuffer(readback) failed", result);
                goto cleanup;
            }
            fn.get_buffer_memory_requirements(device, readback_buffer, &buffer_req);
            memset(&alloc_info, 0, sizeof(alloc_info));
            alloc_info.sType = UI_GPU_SC_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
            alloc_info.allocationSize = buffer_req.size;
            {
                int32_t type = ui_gpu_sc_memory_type(&chosen_memory, buffer_req.memoryTypeBits,
                                                     UI_GPU_SC_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                                     UI_GPU_SC_MEMORY_PROPERTY_HOST_COHERENT_BIT);
                if (type < 0) {
                    type = ui_gpu_sc_memory_type(&chosen_memory, buffer_req.memoryTypeBits,
                                                 UI_GPU_SC_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
                }
                if (type < 0) {
                    saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_MEMORY_FAILED,
                        "no HOST_VISIBLE memory type satisfies the readback buffer", 0);
                    goto cleanup;
                }
                alloc_info.memoryTypeIndex = (uint32_t)type;
                out->memory_type_index = (uint32_t)type;
                readback_coherent =
                    (chosen_memory.memoryTypes[type].propertyFlags &
                     UI_GPU_SC_MEMORY_PROPERTY_HOST_COHERENT_BIT) != 0u ? 1u : 0u;
            }
            result = fn.allocate_memory(device, &alloc_info, NULL, &readback_memory);
            if (result != UI_GPU_SC_SUCCESS || readback_memory == NULL) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_MEMORY_FAILED,
                    "vkAllocateMemory(readback) failed", result);
                goto cleanup;
            }
            result = fn.bind_buffer_memory(device, readback_buffer, readback_memory, 0u);
            if (result != UI_GPU_SC_SUCCESS) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_MEMORY_FAILED,
                    "vkBindBufferMemory failed", result);
                goto cleanup;
            }
        }

        out->init_micros = ui_gpu_sc_now_micros() - t_start;
        t_mark = ui_gpu_sc_now_micros();
        result = fn.acquire_next_image(device, swapchain, UI_GPU_SC_ACQUIRE_TIMEOUT_NS,
                                       image_available, NULL, &acquired_index);
        if (result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_SUBOPTIMAL) {
            if (result == UI_GPU_SC_ERROR_OUT_OF_DATE) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_ACQUIRE_FAILED,
                    "vkAcquireNextImageKHR reported an out-of-date swapchain", result);
            } else if (result == UI_GPU_SC_TIMEOUT || result == UI_GPU_SC_NOT_READY) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_ACQUIRE_FAILED,
                    "vkAcquireNextImageKHR timed out (5s)", result);
            } else {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_ACQUIRE_FAILED,
                    "vkAcquireNextImageKHR failed", result);
            }
            goto cleanup;
        }
        out->acquire_micros = ui_gpu_sc_now_micros() - t_mark;
        out->acquired_count = 1u;
        out->acquired_index = acquired_index;
        if (acquired_index >= swapchain_image_count) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_ACQUIRE_FAILED,
                "vkAcquireNextImageKHR returned an out-of-range image index", 0);
            goto cleanup;
        }

        {
            VkImageViewCreateInfo view_info;
            memset(&view_info, 0, sizeof(view_info));
            view_info.sType = UI_GPU_SC_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
            view_info.image = swapchain_images[acquired_index];
            view_info.viewType = UI_GPU_SC_IMAGE_VIEW_TYPE_2D;
            view_info.format = image_format;
            view_info.components.r = UI_GPU_SC_COMPONENT_SWIZZLE_IDENTITY;
            view_info.components.g = UI_GPU_SC_COMPONENT_SWIZZLE_IDENTITY;
            view_info.components.b = UI_GPU_SC_COMPONENT_SWIZZLE_IDENTITY;
            view_info.components.a = UI_GPU_SC_COMPONENT_SWIZZLE_IDENTITY;
            view_info.subresourceRange.aspectMask = UI_GPU_SC_IMAGE_ASPECT_COLOR_BIT;
            view_info.subresourceRange.baseMipLevel = 0u;
            view_info.subresourceRange.levelCount = 1u;
            view_info.subresourceRange.baseArrayLayer = 0u;
            view_info.subresourceRange.layerCount = 1u;
            result = fn.create_image_view(device, &view_info, NULL, &view);
            if (result != UI_GPU_SC_SUCCESS || view == NULL) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_IMAGE_FAILED, "vkCreateImageView failed", result);
                goto cleanup;
            }
        }

        attachment.flags = 0u;
        attachment.format = image_format;
        attachment.samples = UI_GPU_SC_SAMPLE_COUNT_1_BIT;
        attachment.loadOp = UI_GPU_SC_ATTACHMENT_LOAD_OP_CLEAR;
        attachment.storeOp = UI_GPU_SC_ATTACHMENT_STORE_OP_STORE;
        attachment.stencilLoadOp = UI_GPU_SC_ATTACHMENT_LOAD_OP_DONT_CARE;
        attachment.stencilStoreOp = UI_GPU_SC_ATTACHMENT_STORE_OP_DONT_CARE;
        attachment.initialLayout = UI_GPU_SC_IMAGE_LAYOUT_UNDEFINED;
        attachment.finalLayout = readback_available
                                     ? UI_GPU_SC_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                                     : UI_GPU_SC_IMAGE_LAYOUT_PRESENT_SRC_KHR;
        color_ref.attachment = 0u;
        color_ref.layout = UI_GPU_SC_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        subpass.flags = 0u;
        subpass.pipelineBindPoint = UI_GPU_SC_PIPELINE_BIND_POINT_GRAPHICS;
        subpass.colorAttachmentCount = 1u;
        subpass.pColorAttachments = &color_ref;
        dependency.srcSubpass = UI_GPU_SC_SUBPASS_EXTERNAL;
        dependency.dstSubpass = 0u;
        dependency.srcStageMask = UI_GPU_SC_PIPELINE_STAGE_TOP_OF_PIPE_BIT;
        dependency.dstStageMask = UI_GPU_SC_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        dependency.srcAccessMask = 0u;
        dependency.dstAccessMask = UI_GPU_SC_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
        dependency.dependencyFlags = UI_GPU_SC_DEPENDENCY_BY_REGION_BIT;
        pass_info.sType = UI_GPU_SC_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO;
        pass_info.attachmentCount = 1u;
        pass_info.pAttachments = &attachment;
        pass_info.subpassCount = 1u;
        pass_info.pSubpasses = &subpass;
        pass_info.dependencyCount = 1u;
        pass_info.pDependencies = &dependency;
        result = fn.create_render_pass(device, &pass_info, NULL, &render_pass);
        if (result != UI_GPU_SC_SUCCESS || render_pass == NULL) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_RENDER_PASS_FAILED, "vkCreateRenderPass failed", result);
            goto cleanup;
        }

        fb_info.sType = UI_GPU_SC_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO;
        fb_info.renderPass = render_pass;
        fb_info.attachmentCount = 1u;
        fb_info.pAttachments = &view;
        fb_info.width = extent_width;
        fb_info.height = extent_height;
        fb_info.layers = 1u;
        result = fn.create_framebuffer(device, &fb_info, NULL, &framebuffer);
        if (result != UI_GPU_SC_SUCCESS || framebuffer == NULL) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_FRAMEBUFFER_FAILED, "vkCreateFramebuffer failed", result);
            goto cleanup;
        }

        cmd_alloc.sType = UI_GPU_SC_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
        cmd_alloc.commandPool = pool;
        cmd_alloc.level = UI_GPU_SC_COMMAND_BUFFER_LEVEL_PRIMARY;
        cmd_alloc.commandBufferCount = 1u;
        result = fn.allocate_command_buffers(device, &cmd_alloc, &cmd);
        if (result != UI_GPU_SC_SUCCESS || cmd == NULL) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_COMMAND_FAILED,
                "vkAllocateCommandBuffers failed", result);
            goto cleanup;
        }

        begin_info.sType = UI_GPU_SC_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
        begin_info.flags = UI_GPU_SC_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        result = fn.begin_command_buffer(cmd, &begin_info);
        if (result != UI_GPU_SC_SUCCESS) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_COMMAND_FAILED,
                "vkBeginCommandBuffer failed", result);
            goto cleanup;
        }
        clear_value.color.float32[0] = desc->clear_r;
        clear_value.color.float32[1] = desc->clear_g;
        clear_value.color.float32[2] = desc->clear_b;
        clear_value.color.float32[3] = desc->clear_a;
        pass_begin.sType = UI_GPU_SC_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO;
        pass_begin.renderPass = render_pass;
        pass_begin.framebuffer = framebuffer;
        pass_begin.renderArea.offset.x = 0;
        pass_begin.renderArea.offset.y = 0;
        pass_begin.renderArea.extent.width = extent_width;
        pass_begin.renderArea.extent.height = extent_height;
        pass_begin.clearValueCount = 1u;
        pass_begin.pClearValues = &clear_value;
        fn.cmd_begin_render_pass(cmd, &pass_begin, UI_GPU_SC_SUBPASS_CONTENTS_INLINE);
        fn.cmd_end_render_pass(cmd);

        if (readback_available) {
            uint32_t row;
            for (row = 0u; row < extent_height; row++) {
                VkBufferImageCopy region;
                memset(&region, 0, sizeof(region));
                region.bufferOffset = (VkDeviceSize)row * (VkDeviceSize)extent_width * 4u;
                region.imageSubresource.aspectMask = UI_GPU_SC_IMAGE_ASPECT_COLOR_BIT;
                region.imageSubresource.mipLevel = 0u;
                region.imageSubresource.baseArrayLayer = 0u;
                region.imageSubresource.layerCount = 1u;
                region.imageOffset.y = (int32_t)row;
                region.imageExtent.width = extent_width;
                region.imageExtent.height = 1u;
                region.imageExtent.depth = 1u;
                fn.cmd_copy_image_to_buffer(cmd, swapchain_images[acquired_index],
                                            UI_GPU_SC_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                            readback_buffer, 1u, &region);
            }
            ui_gpu_sc_image_barrier(cmd, &fn, swapchain_images[acquired_index],
                                    UI_GPU_SC_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                    UI_GPU_SC_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                                    UI_GPU_SC_PIPELINE_STAGE_TRANSFER_BIT,
                                    UI_GPU_SC_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                                    0u, 0u);
        }
        result = fn.end_command_buffer(cmd);
        if (result != UI_GPU_SC_SUCCESS) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_COMMAND_FAILED,
                "vkEndCommandBuffer failed", result);
            goto cleanup;
        }

        t_mark = ui_gpu_sc_now_micros();
        submit.sType = UI_GPU_SC_STRUCTURE_TYPE_SUBMIT_INFO;
        submit.waitSemaphoreCount = 1u;
        submit.pWaitSemaphores = &image_available;
        submit.pWaitDstStageMask = &wait_stage;
        submit.commandBufferCount = 1u;
        submit.pCommandBuffers = &cmd;
        submit.signalSemaphoreCount = 1u;
        submit.pSignalSemaphores = &render_finished;
        result = fn.queue_submit(graphics_queue, 1u, &submit, fence);
        if (result != UI_GPU_SC_SUCCESS) {
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_SUBMIT_FAILED, "vkQueueSubmit failed", result);
            goto cleanup;
        }
        result = fn.wait_for_fences(device, 1u, &fence, UI_GPU_SC_TRUE, UI_GPU_SC_FENCE_TIMEOUT_NS);
        if (result != UI_GPU_SC_SUCCESS) {
            (void)fn.device_wait_idle(device);
            saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_FENCE_FAILED,
                "vkWaitForFences failed or timed out (5s)", result);
            goto cleanup;
        }
        out->submit_micros = ui_gpu_sc_now_micros() - t_mark;

        if (readback_available) {
            t_mark = ui_gpu_sc_now_micros();
            result = fn.map_memory(device, readback_memory, 0u, UI_GPU_SC_WHOLE_SIZE, 0u, &mapped);
            if (result != UI_GPU_SC_SUCCESS || mapped == NULL) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_READBACK_FAILED,
                    "vkMapMemory(readback) failed", result);
                goto cleanup;
            }
            mapped_ok = 1;
            if (!readback_coherent) {
                VkMappedMemoryRange range;
                memset(&range, 0, sizeof(range));
                range.sType = UI_GPU_SC_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE;
                range.memory = readback_memory;
                range.offset = 0u;
                range.size = UI_GPU_SC_WHOLE_SIZE;
                result = fn.invalidate_mapped_memory_ranges(device, 1u, &range);
                if (result != UI_GPU_SC_SUCCESS) {
                    saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_READBACK_FAILED,
                        "vkInvalidateMappedMemoryRanges failed", result);
                    goto cleanup;
                }
            }
            {
                const uint8_t *src = (const uint8_t *)mapped;
                uint32_t count = extent_width * extent_height;
                uint32_t j;
                if (image_format == UI_GPU_SC_FORMAT_B8G8R8A8_UNORM ||
                    image_format == UI_GPU_SC_FORMAT_B8G8R8A8_SRGB) {
                    for (j = 0u; j < count; j++) {
                        pixels[j * 4u + 0u] = src[j * 4u + 2u];
                        pixels[j * 4u + 1u] = src[j * 4u + 1u];
                        pixels[j * 4u + 2u] = src[j * 4u + 0u];
                        pixels[j * 4u + 3u] = src[j * 4u + 3u];
                    }
                } else {
                    memcpy(pixels, src, (size_t)out->readback_bytes);
                }
            }
            fn.unmap_memory(device, readback_memory);
            mapped_ok = 0;
            out->readback_micros = ui_gpu_sc_now_micros() - t_mark;
        }

        t_mark = ui_gpu_sc_now_micros();
        present_info.sType = UI_GPU_SC_STRUCTURE_TYPE_PRESENT_INFO_KHR;
        present_info.waitSemaphoreCount = 1u;
        present_info.pWaitSemaphores = &render_finished;
        present_info.swapchainCount = 1u;
        present_info.pSwapchains = &swapchain;
        present_info.pImageIndices = &acquired_index;
        present_info.pResults = &present_result;
        result = fn.queue_present(present_queue, &present_info);
        if ((result != UI_GPU_SC_SUCCESS && result != UI_GPU_SC_SUBOPTIMAL) ||
            (present_result != UI_GPU_SC_SUCCESS && present_result != UI_GPU_SC_SUBOPTIMAL)) {
            if (result == UI_GPU_SC_ERROR_OUT_OF_DATE || present_result == UI_GPU_SC_ERROR_OUT_OF_DATE) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_PRESENT_FAILED,
                    "vkQueuePresentKHR reported an out-of-date swapchain", result);
            } else if (result == UI_GPU_SC_ERROR_SURFACE_LOST) {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_PRESENT_FAILED,
                    "vkQueuePresentKHR reported a lost surface", result);
            } else {
                saved_status = ui_gpu_sc_fail(out, UI_GPU_SC_PRESENT_FAILED,
                    "vkQueuePresentKHR failed",
                    result != UI_GPU_SC_SUCCESS ? result : present_result);
            }
            goto cleanup;
        }
        out->presented_count = 1u;
        (void)fn.queue_wait_idle(present_queue);
        out->present_micros = ui_gpu_sc_now_micros() - t_mark;

        out->status = UI_GPU_SC_OK;
        out->readback_available = readback_available;
        out->total_micros = ui_gpu_sc_now_micros() - t_start;
        ui_gpu_sc_copy(out->message, sizeof(out->message), note);
        saved_status = UI_GPU_SC_OK;

cleanup:
        if (mapped_ok && mapped && device && fn.unmap_memory) {
            fn.unmap_memory(device, readback_memory);
            mapped_ok = 0;
        }
        if (device && fn.device_wait_idle) (void)fn.device_wait_idle(device);
        if (device && fn.destroy_fence && fence) fn.destroy_fence(device, fence, NULL);
        if (device && fn.destroy_semaphore && image_available) fn.destroy_semaphore(device, image_available, NULL);
        if (device && fn.destroy_semaphore && render_finished) fn.destroy_semaphore(device, render_finished, NULL);
        if (device && fn.destroy_command_pool && pool) fn.destroy_command_pool(device, pool, NULL);
        if (device && fn.destroy_buffer && readback_buffer) fn.destroy_buffer(device, readback_buffer, NULL);
        if (device && fn.free_memory && readback_memory) fn.free_memory(device, readback_memory, NULL);
        if (device && fn.destroy_framebuffer && framebuffer) fn.destroy_framebuffer(device, framebuffer, NULL);
        if (device && fn.destroy_image_view && view) fn.destroy_image_view(device, view, NULL);
        if (device && fn.destroy_render_pass && render_pass) fn.destroy_render_pass(device, render_pass, NULL);
        if (device && fn.destroy_swapchain && swapchain) fn.destroy_swapchain(device, swapchain, NULL);
        if (device && fn.destroy_device) fn.destroy_device(device, NULL);
        if (instance && surface && fn.destroy_surface) fn.destroy_surface(instance, surface, NULL);
        if (instance && destroy_instance) destroy_instance(instance, NULL);
        if (loader) dlclose(loader);
        if (saved_status != UI_GPU_SC_OK) {
            out->total_micros = ui_gpu_sc_now_micros() - t_start;
            return saved_status;
        }
        return UI_GPU_SC_OK;
    }
#endif
}

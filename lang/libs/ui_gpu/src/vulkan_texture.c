/*
 * P3.11e real Vulkan UI-frame texture upload + sample + readback/present.
 *
 * Additive to the P3.11a-d primitives. This shim uploads an exact CPU RGBA8
 * buffer into a device-local Vulkan texture through a host-visible staging
 * buffer, creates a nearest/clamp sampler and a combined-image-sampler
 * descriptor set, builds a fullscreen textured graphics pipeline from the
 * committed SPIR-V modules, draws into an offscreen image, a headless
 * swapchain image or a real window swapchain image, and reads the rendered
 * result back from the GPU (or presents it through vkQueuePresentKHR).
 *
 * It is intentionally header-free with respect to Vulkan: the manual ABI subset
 * below plus dlopen/dlsym. Nothing here fabricates a pixel, substitutes a CPU
 * copy for the GPU readback, or skips sampling. This is still NOT the UI
 * renderer (no display-list rasterization) and never sets
 * GpuProbe.renderer_implemented.
 */
#define _POSIX_C_SOURCE 200809L

#if defined(__unix__) || defined(__APPLE__)
#include <dlfcn.h>
#define UI_GPU_TEX_HAVE_DLFCN 1
#else
#define UI_GPU_TEX_HAVE_DLFCN 0
#endif

#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <time.h>

#include "../shaders/fullscreen_spv.h"

#define UI_GPU_TEX_NAME_MAX 256
#define UI_GPU_TEX_MESSAGE_MAX 256
#define UI_GPU_TEX_LOADER_MAX 256

/* Status codes, mirrored by GpuTextureStatus in vulkan_texture.ch. */
#define UI_GPU_TEX_OK 0
#define UI_GPU_TEX_LOADER_UNAVAILABLE 1
#define UI_GPU_TEX_INSTANCE_FAILED 2
#define UI_GPU_TEX_ENUMERATE_FAILED 3
#define UI_GPU_TEX_NO_DEVICE 4
#define UI_GPU_TEX_UNSUPPORTED 5
#define UI_GPU_TEX_INTERNAL 6
#define UI_GPU_TEX_DEVICE_FAILED 7
#define UI_GPU_TEX_QUEUE_FAILED 8
#define UI_GPU_TEX_MEMORY_FAILED 9
#define UI_GPU_TEX_IMAGE_FAILED 10
#define UI_GPU_TEX_SAMPLER_FAILED 11
#define UI_GPU_TEX_DESCRIPTOR_FAILED 12
#define UI_GPU_TEX_PIPELINE_LAYOUT_FAILED 13
#define UI_GPU_TEX_PIPELINE_FAILED 14
#define UI_GPU_TEX_SHADER_MODULE_FAILED 15
#define UI_GPU_TEX_RENDER_PASS_FAILED 16
#define UI_GPU_TEX_FRAMEBUFFER_FAILED 17
#define UI_GPU_TEX_COMMAND_FAILED 18
#define UI_GPU_TEX_SUBMIT_FAILED 19
#define UI_GPU_TEX_FENCE_FAILED 20
#define UI_GPU_TEX_READBACK_FAILED 21
#define UI_GPU_TEX_INVALID_ARGUMENT 22
#define UI_GPU_TEX_UPLOAD_FAILED 23
#define UI_GPU_TEX_SURFACE_FAILED 24
#define UI_GPU_TEX_SWAPCHAIN_FAILED 25
#define UI_GPU_TEX_EXTENSION_UNAVAILABLE 26
#define UI_GPU_TEX_PRESENT_UNSUPPORTED 27
#define UI_GPU_TEX_ACQUIRE_FAILED 28
#define UI_GPU_TEX_PRESENT_FAILED 29
#define UI_GPU_TEX_DRAW_FAILED 30
#define UI_GPU_TEX_SHADER_INVALID 31
#define UI_GPU_TEX_BUFFER_TOO_SMALL 32

/* Selection modes, shared with the other ui_gpu shims. */
#define UI_GPU_TEX_SELECT_AUTO 0
#define UI_GPU_TEX_SELECT_HARDWARE 1
#define UI_GPU_TEX_SELECT_SOFTWARE 2
#define UI_GPU_TEX_SELECT_INDEX 3

/* Requested texture/target image formats. */
#define UI_GPU_TEX_FORMAT_AUTO 0
#define UI_GPU_TEX_FORMAT_RGBA8 1
#define UI_GPU_TEX_FORMAT_BGRA8 2

/* Target kinds. */
#define UI_GPU_TEX_TARGET_OFFSCREEN 0
#define UI_GPU_TEX_TARGET_HEADLESS 1
#define UI_GPU_TEX_TARGET_WINDOW 2

/* Present modes, shared with the window shim. */
#define UI_GPU_TEX_MODE_AUTO 0
#define UI_GPU_TEX_MODE_FIFO 1
#define UI_GPU_TEX_MODE_MAILBOX 2
#define UI_GPU_TEX_MODE_IMMEDIATE 3
#define UI_GPU_TEX_MODE_FIFO_RELAXED 4

/* Native backends. */
#define UI_GPU_TEX_BACKEND_AUTO 0
#define UI_GPU_TEX_BACKEND_WAYLAND 1
#define UI_GPU_TEX_BACKEND_X11 2

#define UI_GPU_TEX_MAX_QUEUE_FAMILIES 32u
#define UI_GPU_TEX_MAX_MEMORY_TYPES 32u
#define UI_GPU_TEX_MAX_MEMORY_HEAPS 16u
#define UI_GPU_TEX_MAX_PHYSICAL_DEVICES 16u
#define UI_GPU_TEX_MAX_EXTENSIONS 128u
#define UI_GPU_TEX_MAX_SURFACE_FORMATS 64u
#define UI_GPU_TEX_MAX_PRESENT_MODES 16u
#define UI_GPU_TEX_MAX_SWAPCHAIN_IMAGES 16u
#define UI_GPU_TEX_MAX_PHYSICAL_DEVICE_NAME 256u
#define UI_GPU_TEX_MAX_FRAMES 64u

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
typedef struct VkShaderModule_T *VkShaderModule;
typedef struct VkPipelineLayout_T *VkPipelineLayout;
typedef struct VkPipeline_T *VkPipeline;
typedef struct VkSampler_T *VkSampler;
typedef struct VkDescriptorSetLayout_T *VkDescriptorSetLayout;
typedef struct VkDescriptorPool_T *VkDescriptorPool;
typedef struct VkDescriptorSet_T *VkDescriptorSet;
typedef struct VkPipelineCache_T *VkPipelineCache;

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
    char extensionName[UI_GPU_TEX_NAME_MAX];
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
    char deviceName[UI_GPU_TEX_MAX_PHYSICAL_DEVICE_NAME];
    uint8_t pipelineCacheUUID[16];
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
    VkMemoryType memoryTypes[UI_GPU_TEX_MAX_MEMORY_TYPES];
    uint32_t memoryHeapCount;
    VkMemoryHeap memoryHeaps[UI_GPU_TEX_MAX_MEMORY_HEAPS];
} VkPhysicalDeviceMemoryProperties;

typedef struct VkFormatProperties {
    VkFlags linearTilingFeatures;
    VkFlags optimalTilingFeatures;
    VkFlags bufferFeatures;
} VkFormatProperties;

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

typedef struct VkImageCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t imageType;
    uint32_t format;
    VkExtent3D extent;
    uint32_t mipLevels;
    uint32_t arrayLayers;
    uint32_t samples;
    uint32_t tiling;
    VkFlags usage;
    uint32_t sharingMode;
    uint32_t queueFamilyIndexCount;
    const uint32_t *pQueueFamilyIndices;
    uint32_t initialLayout;
} VkImageCreateInfo;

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

typedef struct VkWaylandSurfaceCreateInfoKHR {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    void *pDisplay;
    void *pSurface;
} VkWaylandSurfaceCreateInfoKHR;

typedef struct VkXlibSurfaceCreateInfoKHR {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    void *dpy;
    unsigned long window;
} VkXlibSurfaceCreateInfoKHR;

typedef struct VkHeadlessSurfaceCreateInfoEXT {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
} VkHeadlessSurfaceCreateInfoEXT;

typedef struct VkSamplerCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t magFilter;
    uint32_t minFilter;
    uint32_t mipmapMode;
    uint32_t addressModeU;
    uint32_t addressModeV;
    uint32_t addressModeW;
    float mipLodBias;
    VkBool32 anisotropyEnable;
    float maxAnisotropy;
    VkBool32 compareEnable;
    uint32_t compareOp;
    float minLod;
    float maxLod;
    uint32_t borderColor;
    VkBool32 unnormalizedCoordinates;
} VkSamplerCreateInfo;

typedef struct VkDescriptorSetLayoutBinding {
    uint32_t binding;
    uint32_t descriptorType;
    uint32_t descriptorCount;
    VkFlags stageFlags;
    const VkSampler *pImmutableSamplers;
} VkDescriptorSetLayoutBinding;

typedef struct VkDescriptorSetLayoutCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t bindingCount;
    const VkDescriptorSetLayoutBinding *pBindings;
} VkDescriptorSetLayoutCreateInfo;

typedef struct VkDescriptorPoolSize {
    uint32_t type;
    uint32_t descriptorCount;
} VkDescriptorPoolSize;

typedef struct VkDescriptorPoolCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t maxSets;
    uint32_t poolSizeCount;
    const VkDescriptorPoolSize *pPoolSizes;
} VkDescriptorPoolCreateInfo;

typedef struct VkDescriptorSetAllocateInfo {
    uint32_t sType;
    const void *pNext;
    VkDescriptorPool descriptorPool;
    uint32_t descriptorSetCount;
    const VkDescriptorSetLayout *pSetLayouts;
} VkDescriptorSetAllocateInfo;

typedef struct VkDescriptorImageInfo {
    VkSampler sampler;
    VkImageView imageView;
    uint32_t imageLayout;
} VkDescriptorImageInfo;

typedef struct VkWriteDescriptorSet {
    uint32_t sType;
    const void *pNext;
    VkDescriptorSet dstSet;
    uint32_t dstBinding;
    uint32_t dstArrayElement;
    uint32_t descriptorCount;
    uint32_t descriptorType;
    const VkDescriptorImageInfo *pImageInfo;
    const void *pBufferInfo;
    const void *pTexelBufferView;
} VkWriteDescriptorSet;

typedef struct VkShaderModuleCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    size_t codeSize;
    const uint32_t *pCode;
} VkShaderModuleCreateInfo;

typedef struct VkPipelineShaderStageCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t stage;
    VkShaderModule module;
    const char *pName;
    const void *pSpecializationInfo;
} VkPipelineShaderStageCreateInfo;

typedef struct VkPipelineVertexInputStateCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t vertexBindingDescriptionCount;
    const void *pVertexBindingDescriptions;
    uint32_t vertexAttributeDescriptionCount;
    const void *pVertexAttributeDescriptions;
} VkPipelineVertexInputStateCreateInfo;

typedef struct VkPipelineInputAssemblyStateCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t topology;
    VkBool32 primitiveRestartEnable;
} VkPipelineInputAssemblyStateCreateInfo;

typedef struct VkViewport {
    float x;
    float y;
    float width;
    float height;
    float minDepth;
    float maxDepth;
} VkViewport;

typedef struct VkPipelineViewportStateCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t viewportCount;
    const VkViewport *pViewports;
    uint32_t scissorCount;
    const VkRect2D *pScissors;
} VkPipelineViewportStateCreateInfo;

typedef struct VkPipelineRasterizationStateCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    VkBool32 depthClampEnable;
    VkBool32 rasterizerDiscardEnable;
    uint32_t polygonMode;
    VkFlags cullMode;
    uint32_t frontFace;
    VkBool32 depthBiasEnable;
    float depthBiasConstantFactor;
    float depthBiasClamp;
    float depthBiasSlopeFactor;
    float lineWidth;
} VkPipelineRasterizationStateCreateInfo;

typedef struct VkPipelineMultisampleStateCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t rasterizationSamples;
    VkBool32 sampleShadingEnable;
    float minSampleShading;
    const void *pSampleMask;
    VkBool32 alphaToCoverageEnable;
    VkBool32 alphaToOneEnable;
} VkPipelineMultisampleStateCreateInfo;

typedef struct VkPipelineDepthStencilStateCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    VkBool32 depthTestEnable;
    VkBool32 depthWriteEnable;
    uint32_t depthCompareOp;
    VkBool32 depthBoundsTestEnable;
    VkBool32 stencilTestEnable;
    uint32_t frontFailOp;
    uint32_t frontPassOp;
    uint32_t frontDepthFailOp;
    uint32_t frontCompareOp;
    uint32_t frontCompareMask;
    uint32_t frontWriteMask;
    uint32_t frontReference;
    uint32_t backFailOp;
    uint32_t backPassOp;
    uint32_t backDepthFailOp;
    uint32_t backCompareOp;
    uint32_t backCompareMask;
    uint32_t backWriteMask;
    uint32_t backReference;
    float minDepthBounds;
    float maxDepthBounds;
} VkPipelineDepthStencilStateCreateInfo;

typedef struct VkPipelineColorBlendAttachmentState {
    VkBool32 blendEnable;
    uint32_t srcColorBlendFactor;
    uint32_t dstColorBlendFactor;
    uint32_t colorBlendOp;
    uint32_t srcAlphaBlendFactor;
    uint32_t dstAlphaBlendFactor;
    uint32_t alphaBlendOp;
    VkFlags colorWriteMask;
} VkPipelineColorBlendAttachmentState;

typedef struct VkPipelineColorBlendStateCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    VkBool32 logicOpEnable;
    uint32_t logicOp;
    uint32_t attachmentCount;
    const VkPipelineColorBlendAttachmentState *pAttachments;
    float blendConstants[4];
} VkPipelineColorBlendStateCreateInfo;

typedef struct VkPipelineLayoutCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t setLayoutCount;
    const VkDescriptorSetLayout *pSetLayouts;
    uint32_t pushConstantRangeCount;
    const void *pPushConstantRanges;
} VkPipelineLayoutCreateInfo;

typedef struct VkGraphicsPipelineCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t stageCount;
    const VkPipelineShaderStageCreateInfo *pStages;
    const VkPipelineVertexInputStateCreateInfo *pVertexInputState;
    const VkPipelineInputAssemblyStateCreateInfo *pInputAssemblyState;
    const void *pTessellationState;
    const VkPipelineViewportStateCreateInfo *pViewportState;
    const VkPipelineRasterizationStateCreateInfo *pRasterizationState;
    const VkPipelineMultisampleStateCreateInfo *pMultisampleState;
    const VkPipelineDepthStencilStateCreateInfo *pDepthStencilState;
    const VkPipelineColorBlendStateCreateInfo *pColorBlendState;
    const void *pDynamicState;
    VkPipelineLayout layout;
    VkRenderPass renderPass;
    uint32_t subpass;
    VkPipeline basePipelineHandle;
    int32_t basePipelineIndex;
} VkGraphicsPipelineCreateInfo;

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
typedef void (*PFN_vkGetPhysicalDeviceFormatProperties)(VkPhysicalDevice, uint32_t, VkFormatProperties *);
typedef VkResult (*PFN_vkGetPhysicalDeviceSurfaceSupportKHR)(VkPhysicalDevice, uint32_t, VkSurfaceKHR, VkBool32 *);
typedef VkResult (*PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR)(VkPhysicalDevice, VkSurfaceKHR, VkSurfaceCapabilitiesKHR *);
typedef VkResult (*PFN_vkGetPhysicalDeviceSurfaceFormatsKHR)(VkPhysicalDevice, VkSurfaceKHR, uint32_t *, VkSurfaceFormatKHR *);
typedef VkResult (*PFN_vkGetPhysicalDeviceSurfacePresentModesKHR)(VkPhysicalDevice, VkSurfaceKHR, uint32_t *, uint32_t *);
typedef VkResult (*PFN_vkCreateWaylandSurfaceKHR)(VkInstance, const VkWaylandSurfaceCreateInfoKHR *, const void *, VkSurfaceKHR *);
typedef VkResult (*PFN_vkCreateXlibSurfaceKHR)(VkInstance, const VkXlibSurfaceCreateInfoKHR *, const void *, VkSurfaceKHR *);
typedef VkResult (*PFN_vkCreateHeadlessSurfaceEXT)(VkInstance, const VkHeadlessSurfaceCreateInfoEXT *, const void *, VkSurfaceKHR *);
typedef VkResult (*PFN_vkCreateDevice)(VkPhysicalDevice, const VkDeviceCreateInfo *, const void *, VkDevice *);
typedef void (*PFN_vkDestroyDevice)(VkDevice, const void *);
typedef VkResult (*PFN_vkDeviceWaitIdle)(VkDevice);
typedef VkResult (*PFN_vkQueueWaitIdle)(VkQueue);
typedef void (*PFN_vkDestroySurfaceKHR)(VkInstance, VkSurfaceKHR, const void *);

/* Vulkan structure types and enum values used here. */
#define UI_GPU_TEX_ST_APPLICATION_INFO 0u
#define UI_GPU_TEX_ST_INSTANCE_CREATE_INFO 1u
#define UI_GPU_TEX_ST_DEVICE_QUEUE_CREATE_INFO 2u
#define UI_GPU_TEX_ST_DEVICE_CREATE_INFO 3u
#define UI_GPU_TEX_ST_SUBMIT_INFO 4u
#define UI_GPU_TEX_ST_MEMORY_ALLOCATE_INFO 5u
#define UI_GPU_TEX_ST_MAPPED_MEMORY_RANGE 6u
#define UI_GPU_TEX_ST_FENCE_CREATE_INFO 8u
#define UI_GPU_TEX_ST_SEMAPHORE_CREATE_INFO 9u
#define UI_GPU_TEX_ST_BUFFER_CREATE_INFO 12u
#define UI_GPU_TEX_ST_IMAGE_CREATE_INFO 14u
#define UI_GPU_TEX_ST_IMAGE_VIEW_CREATE_INFO 15u
#define UI_GPU_TEX_ST_SHADER_MODULE_CREATE_INFO 16u
#define UI_GPU_TEX_ST_PIPELINE_SHADER_STAGE_CREATE_INFO 18u
#define UI_GPU_TEX_ST_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO 19u
#define UI_GPU_TEX_ST_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO 20u
#define UI_GPU_TEX_ST_PIPELINE_VIEWPORT_STATE_CREATE_INFO 22u
#define UI_GPU_TEX_ST_PIPELINE_RASTERIZATION_STATE_CREATE_INFO 23u
#define UI_GPU_TEX_ST_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO 24u
#define UI_GPU_TEX_ST_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO 25u
#define UI_GPU_TEX_ST_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO 26u
#define UI_GPU_TEX_ST_GRAPHICS_PIPELINE_CREATE_INFO 28u
#define UI_GPU_TEX_ST_PIPELINE_LAYOUT_CREATE_INFO 30u
#define UI_GPU_TEX_ST_SAMPLER_CREATE_INFO 31u
#define UI_GPU_TEX_ST_DESCRIPTOR_SET_LAYOUT_CREATE_INFO 32u
#define UI_GPU_TEX_ST_DESCRIPTOR_POOL_CREATE_INFO 33u
#define UI_GPU_TEX_ST_DESCRIPTOR_SET_ALLOCATE_INFO 34u
#define UI_GPU_TEX_ST_WRITE_DESCRIPTOR_SET 35u
#define UI_GPU_TEX_ST_FRAMEBUFFER_CREATE_INFO 37u
#define UI_GPU_TEX_ST_RENDER_PASS_CREATE_INFO 38u
#define UI_GPU_TEX_ST_COMMAND_POOL_CREATE_INFO 39u
#define UI_GPU_TEX_ST_COMMAND_BUFFER_ALLOCATE_INFO 40u
#define UI_GPU_TEX_ST_COMMAND_BUFFER_BEGIN_INFO 42u
#define UI_GPU_TEX_ST_RENDER_PASS_BEGIN_INFO 43u
#define UI_GPU_TEX_ST_IMAGE_MEMORY_BARRIER 45u
#define UI_GPU_TEX_ST_XLIB_SURFACE_CREATE_INFO_KHR 1000004000u
#define UI_GPU_TEX_ST_WAYLAND_SURFACE_CREATE_INFO_KHR 1000006000u
#define UI_GPU_TEX_ST_SWAPCHAIN_CREATE_INFO_KHR 1000001000u
#define UI_GPU_TEX_ST_PRESENT_INFO_KHR 1000001002u
#define UI_GPU_TEX_ST_HEADLESS_SURFACE_CREATE_INFO_EXT 1000256000u

#define UI_GPU_TEX_SUCCESS 0
#define UI_GPU_TEX_NOT_READY 1
#define UI_GPU_TEX_TIMEOUT 2
#define UI_GPU_TEX_INCOMPLETE 5
#define UI_GPU_TEX_SUBOPTIMAL 1000001003
#define UI_GPU_TEX_ERROR_OUT_OF_DATE (-1000001004)
#define UI_GPU_TEX_TRUE 1u
#define UI_GPU_TEX_FALSE 0u

#define UI_GPU_TEX_QUEUE_GRAPHICS_BIT 0x00000001u

#define UI_GPU_TEX_MEMORY_PROPERTY_DEVICE_LOCAL_BIT 0x00000001u
#define UI_GPU_TEX_MEMORY_PROPERTY_HOST_VISIBLE_BIT 0x00000002u
#define UI_GPU_TEX_MEMORY_PROPERTY_HOST_COHERENT_BIT 0x00000004u

#define UI_GPU_TEX_PHYSICAL_DEVICE_TYPE_CPU 4u

#define UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM 37u
#define UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM 44u
#define UI_GPU_TEX_FORMAT_R8G8B8A8_SRGB 43u
#define UI_GPU_TEX_FORMAT_B8G8R8A8_SRGB 50u

#define UI_GPU_TEX_FORMAT_FEATURE_SAMPLED_IMAGE_BIT 0x00000002u
#define UI_GPU_TEX_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT 0x00000080u
#define UI_GPU_TEX_FORMAT_FEATURE_TRANSFER_DST_BIT 0x00000800u
#define UI_GPU_TEX_FORMAT_FEATURE_TRANSFER_SRC_BIT 0x00004000u

#define UI_GPU_TEX_IMAGE_TYPE_2D 1u
#define UI_GPU_TEX_IMAGE_TILING_OPTIMAL 0u
#define UI_GPU_TEX_IMAGE_USAGE_TRANSFER_SRC_BIT 0x00000001u
#define UI_GPU_TEX_IMAGE_USAGE_TRANSFER_DST_BIT 0x00000002u
#define UI_GPU_TEX_IMAGE_USAGE_SAMPLED_BIT 0x00000004u
#define UI_GPU_TEX_IMAGE_USAGE_COLOR_ATTACHMENT_BIT 0x00000010u
#define UI_GPU_TEX_SHARING_MODE_EXCLUSIVE 0u
#define UI_GPU_TEX_IMAGE_LAYOUT_UNDEFINED 0u
#define UI_GPU_TEX_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL 2u
#define UI_GPU_TEX_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL 5u
#define UI_GPU_TEX_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL 6u
#define UI_GPU_TEX_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL 7u
#define UI_GPU_TEX_IMAGE_LAYOUT_PRESENT_SRC_KHR 1000001002u
#define UI_GPU_TEX_IMAGE_ASPECT_COLOR_BIT 0x00000001u
#define UI_GPU_TEX_IMAGE_VIEW_TYPE_2D 1u
#define UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY 0u

#define UI_GPU_TEX_SAMPLE_COUNT_1_BIT 1u
#define UI_GPU_TEX_ATTACHMENT_LOAD_OP_CLEAR 1u
#define UI_GPU_TEX_ATTACHMENT_STORE_OP_STORE 0u
#define UI_GPU_TEX_ATTACHMENT_LOAD_OP_DONT_CARE 2u
#define UI_GPU_TEX_ATTACHMENT_STORE_OP_DONT_CARE 1u
#define UI_GPU_TEX_PIPELINE_BIND_POINT_GRAPHICS 0u
#define UI_GPU_TEX_SUBPASS_EXTERNAL 0xFFFFFFFFu
#define UI_GPU_TEX_SUBPASS_CONTENTS_INLINE 0u

#define UI_GPU_TEX_SHADER_STAGE_VERTEX_BIT 0x00000001u
#define UI_GPU_TEX_SHADER_STAGE_FRAGMENT_BIT 0x00000010u
#define UI_GPU_TEX_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST 3u
#define UI_GPU_TEX_POLYGON_MODE_FILL 0u
#define UI_GPU_TEX_CULL_MODE_NONE 0u
#define UI_GPU_TEX_FRONT_FACE_COUNTER_CLOCKWISE 0u
#define UI_GPU_TEX_COLOR_COMPONENT_R_BIT 0x00000001u
#define UI_GPU_TEX_COLOR_COMPONENT_G_BIT 0x00000002u
#define UI_GPU_TEX_COLOR_COMPONENT_B_BIT 0x00000004u
#define UI_GPU_TEX_COLOR_COMPONENT_A_BIT 0x00000008u

#define UI_GPU_TEX_PIPELINE_STAGE_TOP_OF_PIPE_BIT 0x00000001u
#define UI_GPU_TEX_PIPELINE_STAGE_FRAGMENT_SHADER_BIT 0x00000010u
#define UI_GPU_TEX_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT 0x00000400u
#define UI_GPU_TEX_PIPELINE_STAGE_TRANSFER_BIT 0x00001000u
#define UI_GPU_TEX_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT 0x00002000u
#define UI_GPU_TEX_ACCESS_COLOR_ATTACHMENT_WRITE_BIT 0x00000400u
#define UI_GPU_TEX_ACCESS_SHADER_READ_BIT 0x00000020u
#define UI_GPU_TEX_ACCESS_TRANSFER_READ_BIT 0x00000800u
#define UI_GPU_TEX_ACCESS_TRANSFER_WRITE_BIT 0x00001000u

#define UI_GPU_TEX_BUFFER_USAGE_TRANSFER_SRC_BIT 0x00000001u
#define UI_GPU_TEX_BUFFER_USAGE_TRANSFER_DST_BIT 0x00000002u
#define UI_GPU_TEX_COMMAND_POOL_CREATE_TRANSIENT_BIT 0x00000001u
#define UI_GPU_TEX_COMMAND_BUFFER_LEVEL_PRIMARY 0u
#define UI_GPU_TEX_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT 0x00000001u
#define UI_GPU_TEX_FENCE_CREATE_SIGNALED_BIT 0x00000001u
#define UI_GPU_TEX_DEPENDENCY_BY_REGION_BIT 0x00000001u
#define UI_GPU_TEX_WHOLE_SIZE (~(VkDeviceSize)0u)
#define UI_GPU_TEX_FENCE_TIMEOUT_NS 5000000000ull
#define UI_GPU_TEX_ACQUIRE_TIMEOUT_NS 5000000000ull

#define UI_GPU_TEX_FILTER_NEAREST 0u
#define UI_GPU_TEX_SAMPLER_MIPMAP_MODE_NEAREST 0u
#define UI_GPU_TEX_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE 2u
#define UI_GPU_TEX_BORDER_COLOR_FLOAT_OPAQUE_BLACK 0u
#define UI_GPU_TEX_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER 1u

#define UI_GPU_TEX_COMPOSITE_ALPHA_OPAQUE_BIT 0x00000001u
#define UI_GPU_TEX_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT 0x00000002u
#define UI_GPU_TEX_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT 0x00000004u
#define UI_GPU_TEX_COMPOSITE_ALPHA_INHERIT_BIT 0x00000008u

#define UI_GPU_TEX_PRESENT_MODE_IMMEDIATE 0u
#define UI_GPU_TEX_PRESENT_MODE_MAILBOX 1u
#define UI_GPU_TEX_PRESENT_MODE_FIFO 2u
#define UI_GPU_TEX_PRESENT_MODE_FIFO_RELAXED 3u

/* Input ABI mirrored by VkTextureDesc in vulkan_texture.ch. */
typedef struct UiGpuVkTextureDesc {
    uint32_t width;
    uint32_t height;
    int32_t texture_format;
    int32_t target_format;
    int32_t target;
    int32_t selection;
    int32_t device_index;
    uint32_t allow_software;
    int32_t present_mode;
    uint32_t frames;
    uint32_t readback;
    int32_t backend;
    uint32_t skip_surface_ext;
    uint32_t skip_backend_ext;
    uint32_t skip_swapchain_ext;
    uint32_t inject_bad_shader;
    uint32_t inject_bad_sampler;
    uint32_t inject_bad_descriptor;
    uint32_t inject_bad_pipeline;
    uint32_t inject_bad_draw;
    uint32_t inject_no_present;
    uint32_t reserved0;
    uint64_t wl_display;
    uint64_t wl_surface;
    uint64_t x11_display;
    uint64_t x11_window;
    char loader_path[UI_GPU_TEX_LOADER_MAX];
} UiGpuVkTextureDesc;

/* Output ABI mirrored by VkTextureResult in vulkan_texture.ch. */
typedef struct UiGpuVkTextureResult {
    int32_t status;
    uint32_t target;
    uint32_t width;
    uint32_t height;
    uint32_t texture_format;
    uint32_t target_format;
    uint32_t device_index;
    uint32_t is_software;
    uint32_t texture_bytes;
    uint32_t upload_bytes;
    uint32_t bytes_required;
    uint32_t vertex_shader_bytes;
    uint32_t fragment_shader_bytes;
    uint32_t vertex_shader_hash;
    uint32_t fragment_shader_hash;
    uint32_t draw_calls;
    uint32_t vertices_per_draw;
    uint32_t descriptor_bindings;
    uint32_t sampler_filter;
    uint32_t image_count;
    uint32_t acquired_index;
    uint32_t frames_requested;
    uint32_t frames_acquired;
    uint32_t frames_presented;
    uint32_t surface_created;
    uint32_t presented;
    uint32_t readback_available;
    uint32_t present_mode;
    uint32_t composite_alpha;
    int32_t last_present_result;
    uint64_t upload_micros;
    uint64_t init_micros;
    uint64_t draw_micros;
    uint64_t readback_micros;
    uint64_t present_micros;
    uint64_t total_micros;
    char device_name[UI_GPU_TEX_NAME_MAX];
    char message[UI_GPU_TEX_MESSAGE_MAX];
} UiGpuVkTextureResult;

typedef struct UiGpuTexFunctions {
    /* instance */
    void (*destroy_surface)(VkInstance, VkSurfaceKHR, const void *);
    /* device */
    void (*destroy_device)(VkDevice, const void *);
    void (*get_device_queue)(VkDevice, uint32_t, uint32_t, VkQueue *);
    VkResult (*device_wait_idle)(VkDevice);
    VkResult (*queue_wait_idle)(VkQueue);
    VkResult (*create_swapchain)(VkDevice, const VkSwapchainCreateInfoKHR *, const void *, VkSwapchainKHR *);
    void (*destroy_swapchain)(VkDevice, VkSwapchainKHR, const void *);
    VkResult (*get_swapchain_images)(VkDevice, VkSwapchainKHR, uint32_t *, VkImage *);
    VkResult (*acquire_next_image)(VkDevice, VkSwapchainKHR, uint64_t, VkSemaphore, VkFence, uint32_t *);
    VkResult (*queue_present)(VkQueue, const VkPresentInfoKHR *);
    VkResult (*create_semaphore)(VkDevice, const VkSemaphoreCreateInfo *, const void *, VkSemaphore *);
    void (*destroy_semaphore)(VkDevice, VkSemaphore, const void *);
    VkResult (*create_image)(VkDevice, const VkImageCreateInfo *, const void *, VkImage *);
    void (*destroy_image)(VkDevice, VkImage, const void *);
    void (*get_image_memory_requirements)(VkDevice, VkImage, VkMemoryRequirements *);
    VkResult (*bind_image_memory)(VkDevice, VkImage, VkDeviceMemory, VkDeviceSize);
    VkResult (*create_image_view)(VkDevice, const VkImageViewCreateInfo *, const void *, VkImageView *);
    void (*destroy_image_view)(VkDevice, VkImageView, const void *);
    VkResult (*create_render_pass)(VkDevice, const VkRenderPassCreateInfo *, const void *, VkRenderPass *);
    void (*destroy_render_pass)(VkDevice, VkRenderPass, const void *);
    VkResult (*create_framebuffer)(VkDevice, const VkFramebufferCreateInfo *, const void *, VkFramebuffer *);
    void (*destroy_framebuffer)(VkDevice, VkFramebuffer, const void *);
    VkResult (*create_command_pool)(VkDevice, const VkCommandPoolCreateInfo *, const void *, VkCommandPool *);
    void (*destroy_command_pool)(VkDevice, VkCommandPool, const void *);
    VkResult (*allocate_command_buffers)(VkDevice, const VkCommandBufferAllocateInfo *, VkCommandBuffer *);
    VkResult (*begin_command_buffer)(VkCommandBuffer, const VkCommandBufferBeginInfo *);
    VkResult (*end_command_buffer)(VkCommandBuffer);
    void (*cmd_pipeline_barrier)(VkCommandBuffer, VkPipelineStageFlags, VkPipelineStageFlags, VkFlags, uint32_t, const void *, uint32_t, const void *, uint32_t, const VkImageMemoryBarrier *);
    void (*cmd_begin_render_pass)(VkCommandBuffer, const VkRenderPassBeginInfo *, uint32_t);
    void (*cmd_end_render_pass)(VkCommandBuffer);
    void (*cmd_bind_pipeline)(VkCommandBuffer, uint32_t, VkPipeline);
    void (*cmd_bind_descriptor_sets)(VkCommandBuffer, uint32_t, VkPipelineLayout, uint32_t, uint32_t, const VkDescriptorSet *, uint32_t, const uint32_t *);
    void (*cmd_draw)(VkCommandBuffer, uint32_t, uint32_t, uint32_t, uint32_t);
    void (*cmd_copy_buffer_to_image)(VkCommandBuffer, VkBuffer, VkImage, uint32_t, uint32_t, const VkBufferImageCopy *);
    void (*cmd_copy_image_to_buffer)(VkCommandBuffer, VkImage, uint32_t, VkBuffer, uint32_t, const VkBufferImageCopy *);
    VkResult (*create_buffer)(VkDevice, const VkBufferCreateInfo *, const void *, VkBuffer *);
    void (*destroy_buffer)(VkDevice, VkBuffer, const void *);
    void (*get_buffer_memory_requirements)(VkDevice, VkBuffer, VkMemoryRequirements *);
    VkResult (*bind_buffer_memory)(VkDevice, VkBuffer, VkDeviceMemory, VkDeviceSize);
    VkResult (*allocate_memory)(VkDevice, const VkMemoryAllocateInfo *, const void *, VkDeviceMemory *);
    void (*free_memory)(VkDevice, VkDeviceMemory, const void *);
    VkResult (*create_fence)(VkDevice, const VkFenceCreateInfo *, const void *, VkFence *);
    void (*destroy_fence)(VkDevice, VkFence, const void *);
    VkResult (*reset_fences)(VkDevice, uint32_t, const VkFence *);
    VkResult (*queue_submit)(VkQueue, uint32_t, const VkSubmitInfo *, VkFence);
    VkResult (*wait_for_fences)(VkDevice, uint32_t, const VkFence *, VkBool32, uint64_t);
    VkResult (*map_memory)(VkDevice, VkDeviceMemory, VkDeviceSize, VkDeviceSize, VkFlags, void **);
    void (*unmap_memory)(VkDevice, VkDeviceMemory);
    VkResult (*invalidate_mapped_memory_ranges)(VkDevice, uint32_t, const VkMappedMemoryRange *);
    VkResult (*create_shader_module)(VkDevice, const VkShaderModuleCreateInfo *, const void *, VkShaderModule *);
    void (*destroy_shader_module)(VkDevice, VkShaderModule, const void *);
    VkResult (*create_sampler)(VkDevice, const VkSamplerCreateInfo *, const void *, VkSampler *);
    void (*destroy_sampler)(VkDevice, VkSampler, const void *);
    VkResult (*create_descriptor_set_layout)(VkDevice, const VkDescriptorSetLayoutCreateInfo *, const void *, VkDescriptorSetLayout *);
    void (*destroy_descriptor_set_layout)(VkDevice, VkDescriptorSetLayout, const void *);
    VkResult (*create_descriptor_pool)(VkDevice, const VkDescriptorPoolCreateInfo *, const void *, VkDescriptorPool *);
    void (*destroy_descriptor_pool)(VkDevice, VkDescriptorPool, const void *);
    VkResult (*allocate_descriptor_sets)(VkDevice, const VkDescriptorSetAllocateInfo *, VkDescriptorSet *);
    void (*update_descriptor_sets)(VkDevice, uint32_t, const VkWriteDescriptorSet *, uint32_t, const void *);
    VkResult (*create_pipeline_layout)(VkDevice, const VkPipelineLayoutCreateInfo *, const void *, VkPipelineLayout *);
    void (*destroy_pipeline_layout)(VkDevice, VkPipelineLayout, const void *);
    VkResult (*create_graphics_pipelines)(VkDevice, VkPipelineCache, uint32_t, const VkGraphicsPipelineCreateInfo *, const void *, VkPipeline *);
    void (*destroy_pipeline)(VkDevice, VkPipeline, const void *);
} UiGpuTexFunctions;

typedef struct UiGpuTexState {
    VkSurfaceKHR surface;
    VkSwapchainKHR swapchain;
    VkImage swapchain_images[UI_GPU_TEX_MAX_SWAPCHAIN_IMAGES];
    uint32_t swapchain_image_layout[UI_GPU_TEX_MAX_SWAPCHAIN_IMAGES];
    VkImageView swapchain_views[UI_GPU_TEX_MAX_SWAPCHAIN_IMAGES];
    VkFramebuffer swapchain_framebuffers[UI_GPU_TEX_MAX_SWAPCHAIN_IMAGES];
    uint32_t image_total;
    uint32_t image_format;
    uint32_t color_space;
    uint32_t present_mode;
    uint32_t composite_alpha;
    uint32_t current_transform;
    uint32_t extent_width;
    uint32_t extent_height;
    uint32_t readback_available;
    VkDevice device;
    VkPhysicalDevice physical;
    VkQueue graphics_queue;
    VkQueue present_queue;
    uint32_t graphics_family;
    uint32_t present_family;
} UiGpuTexState;

/* ------------------------------------------------------------------------- */
/* Small helpers                                                             */
/* ------------------------------------------------------------------------- */

static void ui_gpu_tex_copy(char *dst, size_t cap, const char *src) {
    size_t i = 0u;
    if (!dst || cap == 0u) return;
    if (src) {
        while (src[i] != '\0' && i + 1u < cap) {
            dst[i] = src[i];
            i++;
        }
    }
    dst[i] = '\0';
}

static void ui_gpu_tex_append(char *buf, size_t cap, const char *text) {
    size_t len;
    if (!buf || !text || cap == 0u) return;
    len = strlen(buf);
    if (len + 1u >= cap) return;
    ui_gpu_tex_copy(buf + len, cap - len, text);
}

static int ui_gpu_tex_contains_ci(const char *haystack, const char *needle) {
    size_t nlen;
    size_t i;
    if (!haystack || !needle) return 0;
    nlen = strlen(needle);
    if (nlen == 0u) return 1;
    for (i = 0u; haystack[i] != '\0'; i++) {
        size_t j;
        for (j = 0u; j < nlen; j++) {
            char a = haystack[i + j];
            char b = needle[j];
            if (a >= 'A' && a <= 'Z') a = (char)(a - 'A' + 'a');
            if (b >= 'A' && b <= 'Z') b = (char)(b - 'A' + 'a');
            if (a == '\0' || a != b) break;
        }
        if (j == nlen) return 1;
    }
    return 0;
}

static int ui_gpu_tex_name_is_software(const char *name) {
    return ui_gpu_tex_contains_ci(name, "llvmpipe") ||
           ui_gpu_tex_contains_ci(name, "lavapipe") ||
           ui_gpu_tex_contains_ci(name, "swiftshader") ||
           ui_gpu_tex_contains_ci(name, "softpipe") ||
           ui_gpu_tex_contains_ci(name, "software");
}

static uint64_t ui_gpu_tex_now_micros(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0u;
    return (uint64_t)ts.tv_sec * 1000000ull + (uint64_t)(ts.tv_nsec / 1000);
}

static uint32_t ui_gpu_tex_version(uint32_t major, uint32_t minor, uint32_t patch) {
    return (major << 22u) | (minor << 12u) | patch;
}

static int32_t ui_gpu_tex_fail(UiGpuVkTextureResult *out, int32_t status,
                               const char *message, VkResult result) {
    char suffix[64];
    ui_gpu_tex_copy(out->message, sizeof(out->message), message);
    if (result != 0) {
        int value = (int)result;
        int pos = 0;
        int neg = value < 0;
        char digits[16];
        int n = 0;
        if (neg) value = -value;
        do {
            digits[n++] = (char)('0' + (value % 10));
            value /= 10;
        } while (value > 0 && n < 15);
        suffix[pos++] = ' ';
        suffix[pos++] = '(';
        suffix[pos++] = 'V';
        suffix[pos++] = 'k';
        suffix[pos++] = 'R';
        suffix[pos++] = 'e';
        suffix[pos++] = 's';
        suffix[pos++] = 'u';
        suffix[pos++] = 'l';
        suffix[pos++] = 't';
        suffix[pos++] = ' ';
        if (neg) suffix[pos++] = '-';
        {
            int d;
            for (d = n - 1; d >= 0; d--) suffix[pos++] = digits[d];
        }
        suffix[pos++] = ')';
        suffix[pos] = '\0';
        ui_gpu_tex_append(out->message, sizeof(out->message), suffix);
    }
    out->status = status;
    return status;
}

static int ui_gpu_tex_extension_present(const VkExtensionProperties *props,
                                        uint32_t count, const char *name) {
    uint32_t i;
    for (i = 0u; i < count; i++) {
        if (strcmp(props[i].extensionName, name) == 0) return 1;
    }
    return 0;
}

static int32_t ui_gpu_tex_memory_type(const VkPhysicalDeviceMemoryProperties *memory,
                                      uint32_t bits, VkFlags required) {
    uint32_t i;
    for (i = 0u; i < memory->memoryTypeCount && i < UI_GPU_TEX_MAX_MEMORY_TYPES; i++) {
        if ((bits & (1u << i)) != 0u &&
            (memory->memoryTypes[i].propertyFlags & required) == required) {
            return (int32_t)i;
        }
    }
    return -1;
}

static uint32_t ui_gpu_tex_fnv1a(const uint8_t *data, size_t size) {
    uint32_t hash = 0x811C9DC5u;
    size_t i;
    for (i = 0u; i < size; i++) {
        hash ^= (uint32_t)data[i];
        hash *= 0x01000193u;
    }
    return hash;
}

static void ui_gpu_tex_image_barrier(VkCommandBuffer cmd, const UiGpuTexFunctions *fn,
                                     VkImage image, uint32_t old_layout, uint32_t new_layout,
                                     VkPipelineStageFlags src_stage, VkPipelineStageFlags dst_stage,
                                     VkAccessFlags src_access, VkAccessFlags dst_access) {
    VkImageMemoryBarrier barrier;
    memset(&barrier, 0, sizeof(barrier));
    barrier.sType = UI_GPU_TEX_ST_IMAGE_MEMORY_BARRIER;
    barrier.srcAccessMask = src_access;
    barrier.dstAccessMask = dst_access;
    barrier.oldLayout = old_layout;
    barrier.newLayout = new_layout;
    barrier.srcQueueFamilyIndex = 0xFFFFFFFFu;
    barrier.dstQueueFamilyIndex = 0xFFFFFFFFu;
    barrier.image = image;
    barrier.subresourceRange.aspectMask = UI_GPU_TEX_IMAGE_ASPECT_COLOR_BIT;
    barrier.subresourceRange.baseMipLevel = 0u;
    barrier.subresourceRange.levelCount = 1u;
    barrier.subresourceRange.baseArrayLayer = 0u;
    barrier.subresourceRange.layerCount = 1u;
    fn->cmd_pipeline_barrier(cmd, src_stage, dst_stage, 0u,
                             0u, NULL, 0u, NULL, 1u, &barrier);
}

static int ui_gpu_tex_target_format_supported(const VkFormatProperties *props) {
    return (props->optimalTilingFeatures & UI_GPU_TEX_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT) != 0u &&
           (props->optimalTilingFeatures & UI_GPU_TEX_FORMAT_FEATURE_TRANSFER_SRC_BIT) != 0u;
}

static int ui_gpu_tex_texture_format_supported(const VkFormatProperties *props) {
    return (props->optimalTilingFeatures & UI_GPU_TEX_FORMAT_FEATURE_SAMPLED_IMAGE_BIT) != 0u &&
           (props->optimalTilingFeatures & UI_GPU_TEX_FORMAT_FEATURE_TRANSFER_DST_BIT) != 0u;
}

static int32_t ui_gpu_tex_create_render_pass(UiGpuTexState *st, const UiGpuTexFunctions *fn,
                                             uint32_t format, VkRenderPass *out_pass) {
    VkAttachmentDescription attachment;
    VkAttachmentReference color_ref;
    VkSubpassDescription subpass;
    VkSubpassDependency dependency;
    VkRenderPassCreateInfo info;
    VkResult result;
    memset(&attachment, 0, sizeof(attachment));
    memset(&color_ref, 0, sizeof(color_ref));
    memset(&subpass, 0, sizeof(subpass));
    memset(&dependency, 0, sizeof(dependency));
    memset(&info, 0, sizeof(info));
    attachment.format = format;
    attachment.samples = UI_GPU_TEX_SAMPLE_COUNT_1_BIT;
    attachment.loadOp = UI_GPU_TEX_ATTACHMENT_LOAD_OP_CLEAR;
    attachment.storeOp = UI_GPU_TEX_ATTACHMENT_STORE_OP_STORE;
    attachment.stencilLoadOp = UI_GPU_TEX_ATTACHMENT_LOAD_OP_DONT_CARE;
    attachment.stencilStoreOp = UI_GPU_TEX_ATTACHMENT_STORE_OP_DONT_CARE;
    attachment.initialLayout = UI_GPU_TEX_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
    attachment.finalLayout = UI_GPU_TEX_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
    color_ref.attachment = 0u;
    color_ref.layout = UI_GPU_TEX_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
    subpass.pipelineBindPoint = UI_GPU_TEX_PIPELINE_BIND_POINT_GRAPHICS;
    subpass.colorAttachmentCount = 1u;
    subpass.pColorAttachments = &color_ref;
    dependency.srcSubpass = UI_GPU_TEX_SUBPASS_EXTERNAL;
    dependency.dstSubpass = 0u;
    dependency.srcStageMask = UI_GPU_TEX_PIPELINE_STAGE_TOP_OF_PIPE_BIT;
    dependency.dstStageMask = UI_GPU_TEX_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    dependency.srcAccessMask = 0u;
    dependency.dstAccessMask = UI_GPU_TEX_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
    dependency.dependencyFlags = UI_GPU_TEX_DEPENDENCY_BY_REGION_BIT;
    info.sType = UI_GPU_TEX_ST_RENDER_PASS_CREATE_INFO;
    info.attachmentCount = 1u;
    info.pAttachments = &attachment;
    info.subpassCount = 1u;
    info.pSubpasses = &subpass;
    info.dependencyCount = 1u;
    info.pDependencies = &dependency;
    result = fn->create_render_pass(st->device, &info, NULL, out_pass);
    if (result != UI_GPU_TEX_SUCCESS || *out_pass == NULL) return UI_GPU_TEX_RENDER_PASS_FAILED;
    return UI_GPU_TEX_OK;
}

static int32_t ui_gpu_tex_create_swapchain(UiGpuTexState *st, const UiGpuTexFunctions *fn,
                                           const VkSurfaceCapabilitiesKHR *caps) {
    VkSwapchainCreateInfoKHR info;
    VkResult result;
    memset(&info, 0, sizeof(info));
    info.sType = UI_GPU_TEX_ST_SWAPCHAIN_CREATE_INFO_KHR;
    info.surface = st->surface;
    info.minImageCount = caps->minImageCount + 1u;
    if (caps->maxImageCount != 0u && info.minImageCount > caps->maxImageCount) {
        info.minImageCount = caps->maxImageCount;
    }
    if (info.minImageCount == 0u) info.minImageCount = 1u;
    info.imageFormat = st->image_format;
    info.imageColorSpace = st->color_space;
    info.imageExtent.width = st->extent_width;
    info.imageExtent.height = st->extent_height;
    info.imageArrayLayers = 1u;
    info.imageUsage = UI_GPU_TEX_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    if (st->readback_available) info.imageUsage |= UI_GPU_TEX_IMAGE_USAGE_TRANSFER_SRC_BIT;
    if (st->graphics_family == st->present_family) {
        info.imageSharingMode = UI_GPU_TEX_SHARING_MODE_EXCLUSIVE;
        info.queueFamilyIndexCount = 0u;
        info.pQueueFamilyIndices = NULL;
    } else {
        info.imageSharingMode = 1u; /* CONCURRENT */
        info.queueFamilyIndexCount = 2u;
    }
    info.preTransform = caps->currentTransform;
    info.compositeAlpha = st->composite_alpha;
    info.presentMode = st->present_mode;
    info.clipped = UI_GPU_TEX_TRUE;
    info.oldSwapchain = 0u;
    if (st->graphics_family != st->present_family) {
        uint32_t indices[2];
        indices[0] = st->graphics_family;
        indices[1] = st->present_family;
        info.pQueueFamilyIndices = indices;
        result = fn->create_swapchain(st->device, &info, NULL, &st->swapchain);
    } else {
        result = fn->create_swapchain(st->device, &info, NULL, &st->swapchain);
    }
    if (result != UI_GPU_TEX_SUCCESS || st->swapchain == 0u) {
        st->swapchain = 0u;
        return UI_GPU_TEX_SWAPCHAIN_FAILED;
    }
    {
        uint32_t count = 0u;
        result = fn->get_swapchain_images(st->device, st->swapchain, &count, NULL);
        if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
            return UI_GPU_TEX_SWAPCHAIN_FAILED;
        }
        if (count == 0u) return UI_GPU_TEX_SWAPCHAIN_FAILED;
        if (count > UI_GPU_TEX_MAX_SWAPCHAIN_IMAGES) count = UI_GPU_TEX_MAX_SWAPCHAIN_IMAGES;
        result = fn->get_swapchain_images(st->device, st->swapchain, &count, st->swapchain_images);
        if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
            return UI_GPU_TEX_SWAPCHAIN_FAILED;
        }
        st->image_total = count;
    }
    return UI_GPU_TEX_OK;
}

/* ------------------------------------------------------------------------- */
/* Main entry                                                                */
/* ------------------------------------------------------------------------- */

int32_t ui_gpu_vk_texture_sample(const UiGpuVkTextureDesc *desc,
                                 const uint8_t *src, uint32_t src_len,
                                 uint8_t *pixels, uint32_t capacity,
                                 UiGpuVkTextureResult *out) {
    if (!out) return UI_GPU_TEX_INTERNAL;
    memset(out, 0, sizeof(*out));
    out->status = UI_GPU_TEX_INTERNAL;
    ui_gpu_tex_copy(out->message, sizeof(out->message), "texture sample not started");
    if (!desc) return ui_gpu_tex_fail(out, UI_GPU_TEX_INVALID_ARGUMENT, "null descriptor", 0);
    if (desc->width == 0u || desc->height == 0u) {
        return ui_gpu_tex_fail(out, UI_GPU_TEX_INVALID_ARGUMENT, "width and height must be non-zero", 0);
    }
    if (desc->width > 16384u || desc->height > 16384u) {
        return ui_gpu_tex_fail(out, UI_GPU_TEX_INVALID_ARGUMENT,
            "frame exceeds the supported 16384x16384 bound", 0);
    }
    if (desc->frames == 0u || desc->frames > UI_GPU_TEX_MAX_FRAMES) {
        return ui_gpu_tex_fail(out, UI_GPU_TEX_INVALID_ARGUMENT,
            "frames must be between 1 and 64", 0);
    }
    {
        uint64_t required = (uint64_t)desc->width * (uint64_t)desc->height * 4u;
        if (required > 0xFFFFFFFFull) {
            return ui_gpu_tex_fail(out, UI_GPU_TEX_INVALID_ARGUMENT,
                "frame byte count exceeds the 32-bit result bound", 0);
        }
        out->texture_bytes = (uint32_t)required;
        out->bytes_required = (uint32_t)required;
        out->upload_bytes = (uint32_t)required;
    }
    if (!src) {
        return ui_gpu_tex_fail(out, UI_GPU_TEX_UPLOAD_FAILED, "null source pixel buffer", 0);
    }
    if (src_len < out->texture_bytes) {
        return ui_gpu_tex_fail(out, UI_GPU_TEX_UPLOAD_FAILED,
            "source buffer is smaller than width*height*4 bytes", 0);
    }
    if (desc->readback != 0u && !pixels) {
        return ui_gpu_tex_fail(out, UI_GPU_TEX_INVALID_ARGUMENT,
            "readback requested but pixel buffer is missing", 0);
    }
    if (desc->target == UI_GPU_TEX_TARGET_OFFSCREEN) {
        if (desc->readback == 0u) {
            return ui_gpu_tex_fail(out, UI_GPU_TEX_INVALID_ARGUMENT,
                "offscreen target requires readback", 0);
        }
        if (capacity < out->bytes_required) {
            return ui_gpu_tex_fail(out, UI_GPU_TEX_BUFFER_TOO_SMALL,
                "pixel buffer is too small for width*height*4 bytes", 0);
        }
    }
    out->frames_requested = desc->frames;
    out->target = (uint32_t)desc->target;
    out->vertex_shader_bytes = UI_GPU_TEXTURED_VERT_SPV_BYTES;
    out->fragment_shader_bytes = UI_GPU_TEXTURED_FRAG_SPV_BYTES;
    out->vertex_shader_hash = UI_GPU_TEXTURED_VERT_SPV_FNV1A;
    out->fragment_shader_hash = UI_GPU_TEXTURED_FRAG_SPV_FNV1A;
    out->descriptor_bindings = 1u;
    out->sampler_filter = UI_GPU_TEX_FILTER_NEAREST;

    /* Resolve the target backend before creating an instance so the correct
     * instance extensions are enabled. */
    if (desc->target == UI_GPU_TEX_TARGET_HEADLESS) {
        /* no native handles */
    } else if (desc->target == UI_GPU_TEX_TARGET_WINDOW) {
        if (desc->backend == UI_GPU_TEX_BACKEND_WAYLAND) {
            if (desc->wl_display == 0u || desc->wl_surface == 0u) {
                return ui_gpu_tex_fail(out, UI_GPU_TEX_SURFACE_FAILED,
                    "Wayland backend selected but wl_display/wl_surface is null", 0);
            }
        } else if (desc->backend == UI_GPU_TEX_BACKEND_X11) {
            if (desc->x11_display == 0u || desc->x11_window == 0u) {
                return ui_gpu_tex_fail(out, UI_GPU_TEX_SURFACE_FAILED,
                    "X11 backend selected but Display/XID is null", 0);
            }
        } else if (desc->wl_display != 0u && desc->wl_surface != 0u) {
            /* Wayland auto */
        } else if (desc->x11_display != 0u && desc->x11_window != 0u) {
            /* X11 auto */
        } else {
            return ui_gpu_tex_fail(out, UI_GPU_TEX_SURFACE_FAILED,
                "no native display/window handles (Wayland wl_display/wl_surface or X11 Display/XID)", 0);
        }
    } else if (desc->target != UI_GPU_TEX_TARGET_OFFSCREEN) {
        return ui_gpu_tex_fail(out, UI_GPU_TEX_INVALID_ARGUMENT, "unknown target kind", 0);
    }

#if !UI_GPU_TEX_HAVE_DLFCN
    return ui_gpu_tex_fail(out, UI_GPU_TEX_UNSUPPORTED, "dlopen is unavailable on this platform", 0);
#else
    {
        int wants_surface = desc->target != UI_GPU_TEX_TARGET_OFFSCREEN;
        int wants_headless = desc->target == UI_GPU_TEX_TARGET_HEADLESS;
        int wants_window = desc->target == UI_GPU_TEX_TARGET_WINDOW;
        int backend = UI_GPU_TEX_BACKEND_AUTO;
        const char *backend_ext = NULL;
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
        PFN_vkGetPhysicalDeviceFormatProperties get_format = NULL;
        PFN_vkGetPhysicalDeviceSurfaceSupportKHR get_surface_support = NULL;
        PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR get_surface_caps = NULL;
        PFN_vkGetPhysicalDeviceSurfaceFormatsKHR get_surface_formats = NULL;
        PFN_vkGetPhysicalDeviceSurfacePresentModesKHR get_present_modes = NULL;
        PFN_vkCreateWaylandSurfaceKHR create_wayland_surface = NULL;
        PFN_vkCreateXlibSurfaceKHR create_xlib_surface = NULL;
        PFN_vkCreateHeadlessSurfaceEXT create_headless_surface = NULL;
        PFN_vkCreateDevice create_device = NULL;
        UiGpuTexFunctions fn;
        UiGpuTexState st;
        VkApplicationInfo app_info;
        VkInstanceCreateInfo create_info;
        const char *instance_extensions[2];
        const char *device_extensions[1];
        VkInstance instance = NULL;
        VkPhysicalDevice physical[UI_GPU_TEX_MAX_PHYSICAL_DEVICES];
        uint32_t physical_count = 0u;
        VkPhysicalDevice chosen = NULL;
        VkPhysicalDeviceProperties chosen_props;
        VkPhysicalDeviceMemoryProperties chosen_memory;
        VkQueueFamilyProperties chosen_queues[UI_GPU_TEX_MAX_QUEUE_FAMILIES];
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
        VkSurfaceFormatKHR formats[UI_GPU_TEX_MAX_SURFACE_FORMATS];
        VkSurfaceFormatKHR chosen_format;
        uint32_t format_count = 0u;
        uint32_t present_modes[UI_GPU_TEX_MAX_PRESENT_MODES];
        uint32_t present_mode_count = 0u;
        uint32_t chosen_present_mode = UI_GPU_TEX_PRESENT_MODE_FIFO;
        uint32_t extent_width = desc->width;
        uint32_t extent_height = desc->height;
        VkDeviceQueueCreateInfo queue_infos[2];
        VkDeviceCreateInfo device_info;
        float queue_priorities[2];
        VkDevice device = NULL;
        VkQueue graphics_queue = NULL;
        VkQueue present_queue = NULL;
        VkSemaphore image_available = 0u;
        VkSemaphore render_finished = 0u;
        VkSemaphoreCreateInfo semaphore_info;
        VkFenceCreateInfo fence_info;
        VkFence fence = NULL;
        VkCommandPoolCreateInfo pool_info;
        VkCommandPool pool = NULL;
        VkCommandBufferAllocateInfo cmd_alloc;
        VkCommandBuffer cmd = NULL;
        VkBufferCreateInfo buffer_info;
        VkBuffer staging_buffer = NULL;
        VkDeviceMemory staging_memory = NULL;
        VkBuffer readback_buffer = NULL;
        VkDeviceMemory readback_memory = NULL;
        VkMemoryRequirements buffer_req;
        VkMemoryAllocateInfo alloc_info;
        void *mapped = NULL;
        int mapped_ok = 0;
        uint32_t image_format = UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM;
        uint32_t texture_format = UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM;
        uint32_t requested_target_format = UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM;
        int target_format_explicit = 0;
        int texture_format_explicit = 0;
        int readback = desc->readback != 0u;
        VkImageCreateInfo image_info;
        VkImage target_image = NULL;
        VkDeviceMemory target_memory = NULL;
        VkMemoryRequirements image_req;
        VkImageView target_view = NULL;
        VkFramebuffer target_framebuffer = NULL;
        VkImage texture_image = NULL;
        VkDeviceMemory texture_memory = NULL;
        VkImageView texture_view = NULL;
        VkSampler sampler = NULL;
        VkSamplerCreateInfo sampler_info;
        VkDescriptorSetLayout descriptor_layout = NULL;
        VkDescriptorSetLayoutCreateInfo descriptor_layout_info;
        VkDescriptorSetLayoutBinding descriptor_binding;
        VkDescriptorPool descriptor_pool = NULL;
        VkDescriptorPoolCreateInfo descriptor_pool_info;
        VkDescriptorPoolSize descriptor_pool_size;
        VkDescriptorSet descriptor_set = NULL;
        VkDescriptorSetAllocateInfo descriptor_alloc;
        VkDescriptorImageInfo descriptor_image;
        VkWriteDescriptorSet descriptor_write;
        VkShaderModuleCreateInfo sm_info;
        VkShaderModule vert_module = NULL;
        VkShaderModule frag_module = NULL;
        uint32_t bad_spirv_word = 0xdeadbeefu;
        VkPipelineShaderStageCreateInfo stages[2];
        VkPipelineVertexInputStateCreateInfo vertex_input;
        VkPipelineInputAssemblyStateCreateInfo input_assembly;
        VkViewport viewport;
        VkRect2D scissor;
        VkPipelineViewportStateCreateInfo viewport_state;
        VkPipelineRasterizationStateCreateInfo raster_state;
        VkPipelineMultisampleStateCreateInfo multisample_state;
        VkPipelineDepthStencilStateCreateInfo depth_state;
        VkPipelineColorBlendAttachmentState blend_attachment;
        VkPipelineColorBlendStateCreateInfo blend_state;
        VkPipelineLayoutCreateInfo layout_info;
        VkPipelineLayout pipeline_layout = NULL;
        VkGraphicsPipelineCreateInfo pipeline_info;
        VkPipeline pipeline = NULL;
        VkRenderPass render_pass = NULL;
        uint64_t t_start;
        uint64_t t_upload_start = 0u;
        uint64_t t_upload_end = 0u;
        uint64_t t_draw_start = 0u;
        uint64_t t_draw_end = 0u;
        uint64_t t_readback_start = 0u;
        uint64_t t_readback_end = 0u;
        uint64_t t_present_start = 0u;
        uint64_t t_present_end = 0u;
        int32_t saved_status = UI_GPU_TEX_OK;
        uint32_t frame;
        uint32_t target_layout = UI_GPU_TEX_IMAGE_LAYOUT_UNDEFINED;
        int16_t last_acquired = -1;

        if (wants_window) {
            if (desc->backend == UI_GPU_TEX_BACKEND_WAYLAND) backend = UI_GPU_TEX_BACKEND_WAYLAND;
            else if (desc->backend == UI_GPU_TEX_BACKEND_X11) backend = UI_GPU_TEX_BACKEND_X11;
            else if (desc->wl_display != 0u && desc->wl_surface != 0u) backend = UI_GPU_TEX_BACKEND_WAYLAND;
            else backend = UI_GPU_TEX_BACKEND_X11;
            backend_ext = backend == UI_GPU_TEX_BACKEND_WAYLAND
                              ? "VK_KHR_wayland_surface" : "VK_KHR_xlib_surface";
        } else if (wants_headless) {
            backend_ext = "VK_EXT_headless_surface";
        }

        memset(&fn, 0, sizeof(fn));
        memset(&st, 0, sizeof(st));
        memset(&chosen_props, 0, sizeof(chosen_props));
        memset(&chosen_memory, 0, sizeof(chosen_memory));
        memset(&chosen_queues, 0, sizeof(chosen_queues));
        memset(&caps, 0, sizeof(caps));
        memset(formats, 0, sizeof(formats));
        memset(present_modes, 0, sizeof(present_modes));
        memset(&chosen_format, 0, sizeof(chosen_format));
        memset(&device_info, 0, sizeof(device_info));
        memset(queue_infos, 0, sizeof(queue_infos));
        memset(&semaphore_info, 0, sizeof(semaphore_info));
        memset(&fence_info, 0, sizeof(fence_info));
        memset(&pool_info, 0, sizeof(pool_info));
        memset(&cmd_alloc, 0, sizeof(cmd_alloc));
        memset(&buffer_info, 0, sizeof(buffer_info));
        memset(&buffer_req, 0, sizeof(buffer_req));
        memset(&alloc_info, 0, sizeof(alloc_info));
        memset(&app_info, 0, sizeof(app_info));
        memset(&create_info, 0, sizeof(create_info));
        memset(&image_info, 0, sizeof(image_info));
        memset(&image_req, 0, sizeof(image_req));
        memset(&sampler_info, 0, sizeof(sampler_info));
        memset(&descriptor_layout_info, 0, sizeof(descriptor_layout_info));
        memset(&descriptor_binding, 0, sizeof(descriptor_binding));
        memset(&descriptor_pool_info, 0, sizeof(descriptor_pool_info));
        memset(&descriptor_pool_size, 0, sizeof(descriptor_pool_size));
        memset(&descriptor_alloc, 0, sizeof(descriptor_alloc));
        memset(&descriptor_image, 0, sizeof(descriptor_image));
        memset(&descriptor_write, 0, sizeof(descriptor_write));
        memset(&sm_info, 0, sizeof(sm_info));
        memset(&stages, 0, sizeof(stages));
        memset(&vertex_input, 0, sizeof(vertex_input));
        memset(&input_assembly, 0, sizeof(input_assembly));
        memset(&viewport, 0, sizeof(viewport));
        memset(&scissor, 0, sizeof(scissor));
        memset(&viewport_state, 0, sizeof(viewport_state));
        memset(&raster_state, 0, sizeof(raster_state));
        memset(&multisample_state, 0, sizeof(multisample_state));
        memset(&depth_state, 0, sizeof(depth_state));
        memset(&blend_attachment, 0, sizeof(blend_attachment));
        memset(&blend_state, 0, sizeof(blend_state));
        memset(&layout_info, 0, sizeof(layout_info));
        memset(&pipeline_info, 0, sizeof(pipeline_info));

        t_start = ui_gpu_tex_now_micros();

        loader = requested_loader ? dlopen(requested_loader, RTLD_LAZY | RTLD_LOCAL)
                                  : dlopen("libvulkan.so.1", RTLD_LAZY | RTLD_LOCAL);
        if (!loader && !requested_loader) {
            loader = dlopen("libvulkan.so", RTLD_LAZY | RTLD_LOCAL);
        }
        if (!loader) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_LOADER_UNAVAILABLE,
                requested_loader ? "requested Vulkan loader path could not be loaded"
                                 : "libvulkan.so.1/libvulkan.so could not be loaded (no loader or ICD)", 0);
            goto cleanup;
        }

        get_instance_proc = (PFN_vkGetInstanceProcAddr)dlsym(loader, "vkGetInstanceProcAddr");
        get_device_proc = (PFN_vkGetDeviceProcAddr)dlsym(loader, "vkGetDeviceProcAddr");
        if (!get_instance_proc || !get_device_proc) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_LOADER_UNAVAILABLE,
                "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", 0);
            goto cleanup;
        }
        enumerate_version = (PFN_vkEnumerateInstanceVersion)get_instance_proc(NULL, "vkEnumerateInstanceVersion");
        loader_api = ui_gpu_tex_version(1u, 0u, 0u);
        if (enumerate_version) {
            uint32_t reported = 0u;
            if (enumerate_version(&reported) == UI_GPU_TEX_SUCCESS && reported != 0u) loader_api = reported;
        }
        instance_api = loader_api < ui_gpu_tex_version(1u, 1u, 0u)
                           ? loader_api : ui_gpu_tex_version(1u, 1u, 0u);
        if (instance_api < ui_gpu_tex_version(1u, 0u, 0u)) instance_api = ui_gpu_tex_version(1u, 0u, 0u);

        enumerate_instance_ext = (PFN_vkEnumerateInstanceExtensionProperties)
            get_instance_proc(NULL, "vkEnumerateInstanceExtensionProperties");
        if (wants_surface && !enumerate_instance_ext) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_LOADER_UNAVAILABLE,
                "Vulkan loader is missing vkEnumerateInstanceExtensionProperties", 0);
            goto cleanup;
        }
        if (wants_surface) {
            VkExtensionProperties extensions[UI_GPU_TEX_MAX_EXTENSIONS];
            uint32_t ext_count = 0u;
            int have_surface;
            int have_backend;
            int have_wayland = 0;
            int have_xlib = 0;
            int have_headless = 0;
            memset(extensions, 0, sizeof(extensions));
            result = enumerate_instance_ext(NULL, &ext_count, NULL);
            if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_LOADER_UNAVAILABLE,
                    "vkEnumerateInstanceExtensionProperties(count) failed", result);
                goto cleanup;
            }
            if (ext_count > UI_GPU_TEX_MAX_EXTENSIONS) ext_count = UI_GPU_TEX_MAX_EXTENSIONS;
            if (ext_count != 0u) {
                result = enumerate_instance_ext(NULL, &ext_count, extensions);
                if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_LOADER_UNAVAILABLE,
                        "vkEnumerateInstanceExtensionProperties(list) failed", result);
                    goto cleanup;
                }
            }
            have_surface = ui_gpu_tex_extension_present(extensions, ext_count, "VK_KHR_surface");
            have_wayland = ui_gpu_tex_extension_present(extensions, ext_count, "VK_KHR_wayland_surface");
            have_xlib = ui_gpu_tex_extension_present(extensions, ext_count, "VK_KHR_xlib_surface");
            have_headless = ui_gpu_tex_extension_present(extensions, ext_count, "VK_EXT_headless_surface");
            if (desc->skip_surface_ext != 0u) have_surface = 0;
            if (desc->skip_backend_ext != 0u) {
                if (backend == UI_GPU_TEX_BACKEND_WAYLAND) have_wayland = 0;
                else if (backend == UI_GPU_TEX_BACKEND_X11) have_xlib = 0;
                else have_headless = 0;
            }
            if (wants_headless) have_backend = have_headless;
            else have_backend = backend == UI_GPU_TEX_BACKEND_WAYLAND ? have_wayland : have_xlib;
            if (!have_surface || !have_backend) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_EXTENSION_UNAVAILABLE,
                    !have_surface ? "VK_KHR_surface is unavailable"
                                  : (wants_headless ? "VK_EXT_headless_surface is unavailable"
                                     : (backend == UI_GPU_TEX_BACKEND_WAYLAND
                                            ? "VK_KHR_wayland_surface is unavailable"
                                            : "VK_KHR_xlib_surface is unavailable")), 0);
                goto cleanup;
            }
        }

        create_instance = (PFN_vkCreateInstance)get_instance_proc(NULL, "vkCreateInstance");
        if (!create_instance) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_LOADER_UNAVAILABLE,
                "Vulkan loader is missing vkCreateInstance", 0);
            goto cleanup;
        }
        instance_extensions[0] = "VK_KHR_surface";
        instance_extensions[1] = backend_ext;
        app_info.sType = UI_GPU_TEX_ST_APPLICATION_INFO;
        app_info.pApplicationName = "Chemical UI frame texture";
        app_info.applicationVersion = 1u;
        app_info.pEngineName = "Chemical";
        app_info.engineVersion = 1u;
        app_info.apiVersion = instance_api;
        create_info.sType = UI_GPU_TEX_ST_INSTANCE_CREATE_INFO;
        create_info.pApplicationInfo = &app_info;
        create_info.enabledExtensionCount = wants_surface ? 2u : 0u;
        create_info.ppEnabledExtensionNames = wants_surface ? instance_extensions : NULL;
        result = create_instance(&create_info, NULL, &instance);
        if (result != UI_GPU_TEX_SUCCESS || instance == NULL) {
            instance = NULL;
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_INSTANCE_FAILED, "vkCreateInstance failed", result);
            goto cleanup;
        }
        destroy_instance = (PFN_vkDestroyInstance)get_instance_proc(instance, "vkDestroyInstance");
        if (!destroy_instance) destroy_instance = (PFN_vkDestroyInstance)dlsym(loader, "vkDestroyInstance");
        enumerate_devices = (PFN_vkEnumeratePhysicalDevices)get_instance_proc(instance, "vkEnumeratePhysicalDevices");
        get_props = (PFN_vkGetPhysicalDeviceProperties)get_instance_proc(instance, "vkGetPhysicalDeviceProperties");
        get_queues = (PFN_vkGetPhysicalDeviceQueueFamilyProperties)get_instance_proc(instance, "vkGetPhysicalDeviceQueueFamilyProperties");
        get_memory = (PFN_vkGetPhysicalDeviceMemoryProperties)get_instance_proc(instance, "vkGetPhysicalDeviceMemoryProperties");
        get_format = (PFN_vkGetPhysicalDeviceFormatProperties)get_instance_proc(instance, "vkGetPhysicalDeviceFormatProperties");
        enumerate_device_ext = (PFN_vkEnumerateDeviceExtensionProperties)
            get_instance_proc(instance, "vkEnumerateDeviceExtensionProperties");
        create_device = (PFN_vkCreateDevice)get_instance_proc(instance, "vkCreateDevice");
        if (wants_surface) {
            get_surface_support = (PFN_vkGetPhysicalDeviceSurfaceSupportKHR)
                get_instance_proc(instance, "vkGetPhysicalDeviceSurfaceSupportKHR");
            get_surface_caps = (PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR)
                get_instance_proc(instance, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR");
            get_surface_formats = (PFN_vkGetPhysicalDeviceSurfaceFormatsKHR)
                get_instance_proc(instance, "vkGetPhysicalDeviceSurfaceFormatsKHR");
            get_present_modes = (PFN_vkGetPhysicalDeviceSurfacePresentModesKHR)
                get_instance_proc(instance, "vkGetPhysicalDeviceSurfacePresentModesKHR");
            if (wants_headless) {
                create_headless_surface = (PFN_vkCreateHeadlessSurfaceEXT)
                    get_instance_proc(instance, "vkCreateHeadlessSurfaceEXT");
            } else if (backend == UI_GPU_TEX_BACKEND_WAYLAND) {
                create_wayland_surface = (PFN_vkCreateWaylandSurfaceKHR)
                    get_instance_proc(instance, "vkCreateWaylandSurfaceKHR");
            } else {
                create_xlib_surface = (PFN_vkCreateXlibSurfaceKHR)
                    get_instance_proc(instance, "vkCreateXlibSurfaceKHR");
            }
            fn.destroy_surface = (PFN_vkDestroySurfaceKHR)
                get_instance_proc(instance, "vkDestroySurfaceKHR");
            if (!fn.destroy_surface) fn.destroy_surface = (PFN_vkDestroySurfaceKHR)dlsym(loader, "vkDestroySurfaceKHR");
        }
        if (!destroy_instance || !enumerate_devices || !get_props || !get_queues ||
            !get_memory || !get_format || !create_device) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_INSTANCE_FAILED,
                "Vulkan instance is missing required entry points", 0);
            goto cleanup;
        }
        if (wants_surface) {
            if (!get_surface_support || !get_surface_caps || !get_surface_formats ||
                !get_present_modes || !enumerate_device_ext || !fn.destroy_surface ||
                (wants_headless && !create_headless_surface) ||
                (!wants_headless && backend == UI_GPU_TEX_BACKEND_WAYLAND && !create_wayland_surface) ||
                (!wants_headless && backend == UI_GPU_TEX_BACKEND_X11 && !create_xlib_surface)) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_INSTANCE_FAILED,
                    "Vulkan instance is missing required WSI entry points", 0);
                goto cleanup;
            }
            if (wants_headless) {
                VkHeadlessSurfaceCreateInfoEXT surface_info;
                memset(&surface_info, 0, sizeof(surface_info));
                surface_info.sType = UI_GPU_TEX_ST_HEADLESS_SURFACE_CREATE_INFO_EXT;
                result = create_headless_surface(instance, &surface_info, NULL, &st.surface);
                if (result != UI_GPU_TEX_SUCCESS || st.surface == 0u) {
                    st.surface = 0u;
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SURFACE_FAILED,
                        "vkCreateHeadlessSurfaceEXT failed", result);
                    goto cleanup;
                }
            } else if (backend == UI_GPU_TEX_BACKEND_WAYLAND) {
                VkWaylandSurfaceCreateInfoKHR surface_info;
                memset(&surface_info, 0, sizeof(surface_info));
                surface_info.sType = UI_GPU_TEX_ST_WAYLAND_SURFACE_CREATE_INFO_KHR;
                surface_info.pDisplay = (void *)(uintptr_t)desc->wl_display;
                surface_info.pSurface = (void *)(uintptr_t)desc->wl_surface;
                result = create_wayland_surface(instance, &surface_info, NULL, &st.surface);
                if (result != UI_GPU_TEX_SUCCESS || st.surface == 0u) {
                    st.surface = 0u;
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SURFACE_FAILED,
                        "vkCreateWaylandSurfaceKHR failed", result);
                    goto cleanup;
                }
            } else {
                VkXlibSurfaceCreateInfoKHR surface_info;
                memset(&surface_info, 0, sizeof(surface_info));
                surface_info.sType = UI_GPU_TEX_ST_XLIB_SURFACE_CREATE_INFO_KHR;
                surface_info.dpy = (void *)(uintptr_t)desc->x11_display;
                surface_info.window = (unsigned long)desc->x11_window;
                result = create_xlib_surface(instance, &surface_info, NULL, &st.surface);
                if (result != UI_GPU_TEX_SUCCESS || st.surface == 0u) {
                    st.surface = 0u;
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SURFACE_FAILED,
                        "vkCreateXlibSurfaceKHR failed", result);
                    goto cleanup;
                }
            }
            out->surface_created = 1u;
        }

        result = enumerate_devices(instance, &physical_count, NULL);
        if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_ENUMERATE_FAILED,
                "vkEnumeratePhysicalDevices(count) failed", result);
            goto cleanup;
        }
        if (physical_count == 0u) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_NO_DEVICE,
                "Vulkan loader/instance present but no physical device was enumerated", 0);
            goto cleanup;
        }
        if (physical_count > UI_GPU_TEX_MAX_PHYSICAL_DEVICES) physical_count = UI_GPU_TEX_MAX_PHYSICAL_DEVICES;
        result = enumerate_devices(instance, &physical_count, physical);
        if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_ENUMERATE_FAILED,
                "vkEnumeratePhysicalDevices(devices) failed", result);
            goto cleanup;
        }
        if (wants_surface && desc->skip_swapchain_ext != 0u) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_EXTENSION_UNAVAILABLE,
                "VK_KHR_swapchain is unavailable (injected skip)", 0);
            goto cleanup;
        }

        for (i = 0u; i < physical_count; i++) {
            VkPhysicalDeviceProperties props;
            VkQueueFamilyProperties queues[UI_GPU_TEX_MAX_QUEUE_FAMILIES];
            uint32_t queue_count = UI_GPU_TEX_MAX_QUEUE_FAMILIES;
            uint32_t family = 0u;
            uint32_t family_queues = 0u;
            uint32_t soft;
            uint32_t j;
            int32_t score;
            int has_graphics = 0;
            int has_present = 0;
            int has_swapchain_ext = 1;
            memset(&props, 0, sizeof(props));
            memset(queues, 0, sizeof(queues));
            get_props(physical[i], &props);
            soft = (props.deviceType == UI_GPU_TEX_PHYSICAL_DEVICE_TYPE_CPU) ||
                   ui_gpu_tex_name_is_software(props.deviceName);
            if (desc->selection == UI_GPU_TEX_SELECT_INDEX) {
                if ((int32_t)i != desc->device_index) continue;
            } else if (desc->selection == UI_GPU_TEX_SELECT_HARDWARE) {
                if (soft) continue;
            } else if (desc->selection == UI_GPU_TEX_SELECT_SOFTWARE) {
                if (!soft) continue;
            } else if (soft && desc->allow_software == 0u) {
                continue;
            }
            if (wants_surface) {
                VkExtensionProperties extensions[UI_GPU_TEX_MAX_EXTENSIONS];
                uint32_t ext_count = 0u;
                memset(extensions, 0, sizeof(extensions));
                has_swapchain_ext = 0;
                result = enumerate_device_ext(physical[i], NULL, &ext_count, NULL);
                if (result == UI_GPU_TEX_SUCCESS || result == UI_GPU_TEX_INCOMPLETE) {
                    if (ext_count > UI_GPU_TEX_MAX_EXTENSIONS) ext_count = UI_GPU_TEX_MAX_EXTENSIONS;
                    if (ext_count != 0u) {
                        result = enumerate_device_ext(physical[i], NULL, &ext_count, extensions);
                        if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) ext_count = 0u;
                    }
                    has_swapchain_ext = ui_gpu_tex_extension_present(extensions, ext_count, "VK_KHR_swapchain");
                }
            }
            if (!has_swapchain_ext) continue;
            if (wants_surface) saw_swapchain_extension = 1;
            get_queues(physical[i], &queue_count, NULL);
            if (queue_count > UI_GPU_TEX_MAX_QUEUE_FAMILIES) queue_count = UI_GPU_TEX_MAX_QUEUE_FAMILIES;
            if (queue_count == 0u) continue;
            get_queues(physical[i], &queue_count, queues);
            for (j = 0u; j < queue_count; j++) {
                if ((queues[j].queueFlags & UI_GPU_TEX_QUEUE_GRAPHICS_BIT) != 0u) {
                    family = j;
                    family_queues = queues[j].queueCount;
                    has_graphics = 1;
                    break;
                }
            }
            if (!has_graphics) continue;
            if (wants_surface) {
                saw_graphics_family = 1;
                {
                    VkBool32 support = 0u;
                    if (get_surface_support(physical[i], family, st.surface, &support) == UI_GPU_TEX_SUCCESS &&
                        support != 0u) {
                        present_family = family;
                        present_queues = family_queues;
                        has_present = 1;
                    }
                }
                if (!has_present) {
                    for (j = 0u; j < queue_count; j++) {
                        VkBool32 support = 0u;
                        if (j == family) continue;
                        if (get_surface_support(physical[i], j, st.surface, &support) == UI_GPU_TEX_SUCCESS &&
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
            }
            score = soft ? 0 : 1;
            if (props.deviceType == 1u) score = soft ? 0 : 3;
            if (props.deviceType == 2u) score = soft ? 0 : 4;
            if (props.deviceType == 3u) score = soft ? 0 : 2;
            if (desc->selection == UI_GPU_TEX_SELECT_INDEX) score = 1000;
            if (score > best_score) {
                best_score = score;
                chosen = physical[i];
                chosen_props = props;
                chosen_index = i;
                chosen_software = soft ? 1u : 0u;
                chosen_queue_count = queue_count;
                graphics_family = family;
                graphics_queues = family_queues;
                if (wants_surface) {
                    present_family = present_family;
                    present_queues = present_queues;
                } else {
                    present_family = family;
                    present_queues = family_queues;
                }
                memcpy(chosen_queues, queues, sizeof(queues));
            }
        }
        if (!chosen) {
            if (desc->selection == UI_GPU_TEX_SELECT_INDEX) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_NO_DEVICE,
                    "requested Vulkan device index was not found (or lacks graphics/present support)", 0);
                goto cleanup;
            }
            if (wants_surface && !saw_swapchain_extension) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_EXTENSION_UNAVAILABLE,
                    "no physical device exposes VK_KHR_swapchain", 0);
            } else if (wants_surface && saw_graphics_family && !saw_present_family) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_PRESENT_UNSUPPORTED,
                    "no graphics queue family supports presentation to the target surface", 0);
            } else {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_NO_DEVICE,
                    "no Vulkan physical device exposes a usable graphics queue", 0);
            }
            goto cleanup;
        }
        get_memory(chosen, &chosen_memory);
        (void)graphics_queues;
        (void)chosen_queue_count;
        out->device_index = chosen_index;
        ui_gpu_tex_copy(out->device_name, sizeof(out->device_name), chosen_props.deviceName);
        out->is_software = chosen_software;

        /* Texture format. */
        if (desc->texture_format == UI_GPU_TEX_FORMAT_BGRA8) {
            texture_format = UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM;
            texture_format_explicit = 1;
        } else if (desc->texture_format == UI_GPU_TEX_FORMAT_RGBA8) {
            texture_format = UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM;
            texture_format_explicit = 1;
        } else {
            texture_format = UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM;
        }
        {
            VkFormatProperties format_props;
            memset(&format_props, 0, sizeof(format_props));
            get_format(chosen, texture_format, &format_props);
            if (!ui_gpu_tex_texture_format_supported(&format_props) && !texture_format_explicit) {
                texture_format = UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM;
                memset(&format_props, 0, sizeof(format_props));
                get_format(chosen, texture_format, &format_props);
            }
            if (!ui_gpu_tex_texture_format_supported(&format_props)) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_UNSUPPORTED,
                    "physical device does not support the requested sampled RGBA8/BGRA8 texture format", 0);
                goto cleanup;
            }
        }

        /* Target format and extent. */
        if (wants_surface) {
            result = get_surface_caps(chosen, st.surface, &caps);
            if (result != UI_GPU_TEX_SUCCESS) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SURFACE_FAILED,
                    "vkGetPhysicalDeviceSurfaceCapabilitiesKHR failed", result);
                goto cleanup;
            }
            format_count = 0u;
            result = get_surface_formats(chosen, st.surface, &format_count, NULL);
            if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SURFACE_FAILED,
                    "vkGetPhysicalDeviceSurfaceFormatsKHR(count) failed", result);
                goto cleanup;
            }
            if (format_count == 0u) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_UNSUPPORTED,
                    "target surface reports no swapchain formats", 0);
                goto cleanup;
            }
            if (format_count > UI_GPU_TEX_MAX_SURFACE_FORMATS) format_count = UI_GPU_TEX_MAX_SURFACE_FORMATS;
            result = get_surface_formats(chosen, st.surface, &format_count, formats);
            if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SURFACE_FAILED,
                    "vkGetPhysicalDeviceSurfaceFormatsKHR(list) failed", result);
                goto cleanup;
            }
            {
                int explicit_format = 0;
                int found = 0;
                uint32_t k;
                uint32_t want = UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM;
                if (desc->target_format == UI_GPU_TEX_FORMAT_BGRA8) {
                    want = UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM;
                    explicit_format = 1;
                } else if (desc->target_format == UI_GPU_TEX_FORMAT_RGBA8) {
                    want = UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM;
                    explicit_format = 1;
                }
                if (explicit_format) {
                    target_format_explicit = 1;
                    for (k = 0u; k < format_count; k++) {
                        if (formats[k].format == want) {
                            chosen_format = formats[k];
                            found = 1;
                            break;
                        }
                    }
                    if (!found) {
                        saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_UNSUPPORTED,
                            "requested target format is not exposed by the surface", 0);
                        goto cleanup;
                    }
                } else {
                    static const uint32_t preferred[] = {
                        UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM,
                        UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM,
                        UI_GPU_TEX_FORMAT_B8G8R8A8_SRGB,
                        UI_GPU_TEX_FORMAT_R8G8B8A8_SRGB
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
                st.image_format = chosen_format.format;
                st.color_space = chosen_format.colorSpace;
            }
            present_mode_count = 0u;
            result = get_present_modes(chosen, st.surface, &present_mode_count, NULL);
            if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_PRESENT_UNSUPPORTED,
                    "vkGetPhysicalDeviceSurfacePresentModesKHR(count) failed", result);
                goto cleanup;
            }
            if (present_mode_count > UI_GPU_TEX_MAX_PRESENT_MODES) present_mode_count = UI_GPU_TEX_MAX_PRESENT_MODES;
            if (present_mode_count != 0u) {
                result = get_present_modes(chosen, st.surface, &present_mode_count, present_modes);
                if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_INCOMPLETE) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_PRESENT_UNSUPPORTED,
                        "vkGetPhysicalDeviceSurfacePresentModesKHR(list) failed", result);
                    goto cleanup;
                }
            }
            {
                uint32_t requested = UI_GPU_TEX_PRESENT_MODE_FIFO;
                uint32_t k;
                int found = 0;
                switch (desc->present_mode) {
                    case UI_GPU_TEX_MODE_FIFO: requested = UI_GPU_TEX_PRESENT_MODE_FIFO; break;
                    case UI_GPU_TEX_MODE_MAILBOX: requested = UI_GPU_TEX_PRESENT_MODE_MAILBOX; break;
                    case UI_GPU_TEX_MODE_IMMEDIATE: requested = UI_GPU_TEX_PRESENT_MODE_IMMEDIATE; break;
                    case UI_GPU_TEX_MODE_FIFO_RELAXED: requested = UI_GPU_TEX_PRESENT_MODE_FIFO_RELAXED; break;
                    default: requested = UI_GPU_TEX_PRESENT_MODE_FIFO; break;
                }
                for (k = 0u; k < present_mode_count; k++) {
                    if (present_modes[k] == requested) { found = 1; break; }
                }
                if (!found) {
                    for (k = 0u; k < present_mode_count; k++) {
                        if (present_modes[k] == UI_GPU_TEX_PRESENT_MODE_FIFO) {
                            requested = UI_GPU_TEX_PRESENT_MODE_FIFO;
                            found = 1;
                            break;
                        }
                    }
                }
                if (!found && present_mode_count != 0u) {
                    requested = present_modes[0];
                    found = 1;
                }
                if (!found) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_PRESENT_UNSUPPORTED,
                        "target surface reports no present modes", 0);
                    goto cleanup;
                }
                chosen_present_mode = requested;
            }
            if (caps.currentExtent.width != 0xFFFFFFFFu && caps.currentExtent.width != 0u) {
                extent_width = caps.currentExtent.width;
            }
            if (caps.currentExtent.height != 0xFFFFFFFFu && caps.currentExtent.height != 0u) {
                extent_height = caps.currentExtent.height;
            }
            if (extent_width < caps.minImageExtent.width) extent_width = caps.minImageExtent.width;
            if (extent_width > caps.maxImageExtent.width) extent_width = caps.maxImageExtent.width;
            if (extent_height < caps.minImageExtent.height) extent_height = caps.minImageExtent.height;
            if (extent_height > caps.maxImageExtent.height) extent_height = caps.maxImageExtent.height;
            if (extent_width == 0u || extent_height == 0u) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_UNSUPPORTED,
                    "target surface produced a zero swapchain extent", 0);
                goto cleanup;
            }
            st.readback_available = readback &&
                (caps.supportedUsageFlags & UI_GPU_TEX_IMAGE_USAGE_TRANSFER_SRC_BIT) != 0u;
            if (desc->readback != 0u && !st.readback_available) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_UNSUPPORTED,
                    "target swapchain usage lacks TRANSFER_SRC for readback", 0);
                goto cleanup;
            }
            if ((caps.supportedCompositeAlpha & UI_GPU_TEX_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT) != 0u) {
                st.composite_alpha = UI_GPU_TEX_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT;
            } else if ((caps.supportedCompositeAlpha & UI_GPU_TEX_COMPOSITE_ALPHA_OPAQUE_BIT) != 0u) {
                st.composite_alpha = UI_GPU_TEX_COMPOSITE_ALPHA_OPAQUE_BIT;
            } else if ((caps.supportedCompositeAlpha & UI_GPU_TEX_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT) != 0u) {
                st.composite_alpha = UI_GPU_TEX_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT;
            } else {
                st.composite_alpha = UI_GPU_TEX_COMPOSITE_ALPHA_INHERIT_BIT;
            }
            st.current_transform = caps.currentTransform;
            st.extent_width = extent_width;
            st.extent_height = extent_height;
            st.present_mode = chosen_present_mode;
        } else {
            if (desc->target_format == UI_GPU_TEX_FORMAT_BGRA8) {
                requested_target_format = UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM;
                target_format_explicit = 1;
            } else if (desc->target_format == UI_GPU_TEX_FORMAT_RGBA8) {
                requested_target_format = UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM;
                target_format_explicit = 1;
            } else {
                requested_target_format = UI_GPU_TEX_FORMAT_R8G8B8A8_UNORM;
            }
            {
                VkFormatProperties format_props;
                memset(&format_props, 0, sizeof(format_props));
                get_format(chosen, requested_target_format, &format_props);
                if (!ui_gpu_tex_target_format_supported(&format_props) && !target_format_explicit) {
                    requested_target_format = UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM;
                    memset(&format_props, 0, sizeof(format_props));
                    get_format(chosen, requested_target_format, &format_props);
                }
                if (!ui_gpu_tex_target_format_supported(&format_props)) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_UNSUPPORTED,
                        "physical device does not support the requested target color-attachment + transfer-src format", 0);
                    goto cleanup;
                }
            }
            st.image_format = requested_target_format;
            st.extent_width = desc->width;
            st.extent_height = desc->height;
            st.readback_available = readback ? 1u : 0u;
            st.composite_alpha = 0u;
        }
        image_format = st.image_format;
        out->width = st.extent_width;
        out->height = st.extent_height;
        out->texture_format = texture_format;
        out->target_format = image_format;
        out->readback_available = st.readback_available;
        out->image_count = wants_surface ? 0u : 1u;
        out->present_mode = st.present_mode;
        out->composite_alpha = st.composite_alpha;

        if (readback) {
            uint64_t actual_required = (uint64_t)st.extent_width * (uint64_t)st.extent_height * 4u;
            if (actual_required > 0xFFFFFFFFull) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_INVALID_ARGUMENT,
                    "target byte count exceeds the 32-bit result bound", 0);
                goto cleanup;
            }
            out->bytes_required = (uint32_t)actual_required;
            if (capacity < (uint32_t)actual_required) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_BUFFER_TOO_SMALL,
                    "pixel buffer is too small for the actual target extent", 0);
                goto cleanup;
            }
        }

        queue_priorities[0] = 1.0f;
        queue_priorities[1] = 1.0f;
        queue_infos[0].sType = UI_GPU_TEX_ST_DEVICE_QUEUE_CREATE_INFO;
        queue_infos[0].queueFamilyIndex = graphics_family;
        queue_infos[0].queueCount = 1u;
        queue_infos[0].pQueuePriorities = &queue_priorities[0];
        if (!wants_surface || present_family == graphics_family) {
            device_info.queueCreateInfoCount = 1u;
        } else {
            queue_infos[1].sType = UI_GPU_TEX_ST_DEVICE_QUEUE_CREATE_INFO;
            queue_infos[1].queueFamilyIndex = present_family;
            queue_infos[1].queueCount = 1u;
            queue_infos[1].pQueuePriorities = &queue_priorities[1];
            device_info.queueCreateInfoCount = 2u;
        }
        device_extensions[0] = "VK_KHR_swapchain";
        device_info.sType = UI_GPU_TEX_ST_DEVICE_CREATE_INFO;
        device_info.pQueueCreateInfos = queue_infos;
        device_info.enabledExtensionCount = wants_surface ? 1u : 0u;
        device_info.ppEnabledExtensionNames = wants_surface ? device_extensions : NULL;
        result = create_device(chosen, &device_info, NULL, &device);
        if (result != UI_GPU_TEX_SUCCESS || device == NULL) {
            device = NULL;
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_DEVICE_FAILED, "vkCreateDevice failed", result);
            goto cleanup;
        }
        st.device = device;
        st.physical = chosen;
        st.graphics_family = graphics_family;
        st.present_family = present_family;

#define UI_GPU_TEX_LOAD_DEVICE_FN(field, name) \
        fn.field = (void *)get_device_proc(device, name)
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_device, "vkDestroyDevice");
        UI_GPU_TEX_LOAD_DEVICE_FN(get_device_queue, "vkGetDeviceQueue");
        UI_GPU_TEX_LOAD_DEVICE_FN(device_wait_idle, "vkDeviceWaitIdle");
        UI_GPU_TEX_LOAD_DEVICE_FN(queue_wait_idle, "vkQueueWaitIdle");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_swapchain, "vkCreateSwapchainKHR");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_swapchain, "vkDestroySwapchainKHR");
        UI_GPU_TEX_LOAD_DEVICE_FN(get_swapchain_images, "vkGetSwapchainImagesKHR");
        UI_GPU_TEX_LOAD_DEVICE_FN(acquire_next_image, "vkAcquireNextImageKHR");
        UI_GPU_TEX_LOAD_DEVICE_FN(queue_present, "vkQueuePresentKHR");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_semaphore, "vkCreateSemaphore");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_semaphore, "vkDestroySemaphore");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_image, "vkCreateImage");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_image, "vkDestroyImage");
        UI_GPU_TEX_LOAD_DEVICE_FN(get_image_memory_requirements, "vkGetImageMemoryRequirements");
        UI_GPU_TEX_LOAD_DEVICE_FN(bind_image_memory, "vkBindImageMemory");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_image_view, "vkCreateImageView");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_image_view, "vkDestroyImageView");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_render_pass, "vkCreateRenderPass");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_render_pass, "vkDestroyRenderPass");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_framebuffer, "vkCreateFramebuffer");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_framebuffer, "vkDestroyFramebuffer");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_command_pool, "vkCreateCommandPool");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_command_pool, "vkDestroyCommandPool");
        UI_GPU_TEX_LOAD_DEVICE_FN(allocate_command_buffers, "vkAllocateCommandBuffers");
        UI_GPU_TEX_LOAD_DEVICE_FN(begin_command_buffer, "vkBeginCommandBuffer");
        UI_GPU_TEX_LOAD_DEVICE_FN(end_command_buffer, "vkEndCommandBuffer");
        UI_GPU_TEX_LOAD_DEVICE_FN(cmd_pipeline_barrier, "vkCmdPipelineBarrier");
        UI_GPU_TEX_LOAD_DEVICE_FN(cmd_begin_render_pass, "vkCmdBeginRenderPass");
        UI_GPU_TEX_LOAD_DEVICE_FN(cmd_end_render_pass, "vkCmdEndRenderPass");
        UI_GPU_TEX_LOAD_DEVICE_FN(cmd_bind_pipeline, "vkCmdBindPipeline");
        UI_GPU_TEX_LOAD_DEVICE_FN(cmd_bind_descriptor_sets, "vkCmdBindDescriptorSets");
        UI_GPU_TEX_LOAD_DEVICE_FN(cmd_draw, "vkCmdDraw");
        UI_GPU_TEX_LOAD_DEVICE_FN(cmd_copy_buffer_to_image, "vkCmdCopyBufferToImage");
        UI_GPU_TEX_LOAD_DEVICE_FN(cmd_copy_image_to_buffer, "vkCmdCopyImageToBuffer");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_buffer, "vkCreateBuffer");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_buffer, "vkDestroyBuffer");
        UI_GPU_TEX_LOAD_DEVICE_FN(get_buffer_memory_requirements, "vkGetBufferMemoryRequirements");
        UI_GPU_TEX_LOAD_DEVICE_FN(bind_buffer_memory, "vkBindBufferMemory");
        UI_GPU_TEX_LOAD_DEVICE_FN(allocate_memory, "vkAllocateMemory");
        UI_GPU_TEX_LOAD_DEVICE_FN(free_memory, "vkFreeMemory");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_fence, "vkCreateFence");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_fence, "vkDestroyFence");
        UI_GPU_TEX_LOAD_DEVICE_FN(reset_fences, "vkResetFences");
        UI_GPU_TEX_LOAD_DEVICE_FN(queue_submit, "vkQueueSubmit");
        UI_GPU_TEX_LOAD_DEVICE_FN(wait_for_fences, "vkWaitForFences");
        UI_GPU_TEX_LOAD_DEVICE_FN(map_memory, "vkMapMemory");
        UI_GPU_TEX_LOAD_DEVICE_FN(unmap_memory, "vkUnmapMemory");
        UI_GPU_TEX_LOAD_DEVICE_FN(invalidate_mapped_memory_ranges, "vkInvalidateMappedMemoryRanges");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_shader_module, "vkCreateShaderModule");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_shader_module, "vkDestroyShaderModule");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_sampler, "vkCreateSampler");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_sampler, "vkDestroySampler");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_descriptor_set_layout, "vkCreateDescriptorSetLayout");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_descriptor_set_layout, "vkDestroyDescriptorSetLayout");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_descriptor_pool, "vkCreateDescriptorPool");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_descriptor_pool, "vkDestroyDescriptorPool");
        UI_GPU_TEX_LOAD_DEVICE_FN(allocate_descriptor_sets, "vkAllocateDescriptorSets");
        UI_GPU_TEX_LOAD_DEVICE_FN(update_descriptor_sets, "vkUpdateDescriptorSets");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_pipeline_layout, "vkCreatePipelineLayout");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_pipeline_layout, "vkDestroyPipelineLayout");
        UI_GPU_TEX_LOAD_DEVICE_FN(create_graphics_pipelines, "vkCreateGraphicsPipelines");
        UI_GPU_TEX_LOAD_DEVICE_FN(destroy_pipeline, "vkDestroyPipeline");
#undef UI_GPU_TEX_LOAD_DEVICE_FN
        if (!fn.destroy_device) {
            fn.destroy_device = (PFN_vkDestroyDevice)get_instance_proc(instance, "vkDestroyDevice");
            if (!fn.destroy_device) fn.destroy_device = (PFN_vkDestroyDevice)dlsym(loader, "vkDestroyDevice");
        }
        if (!fn.device_wait_idle) {
            fn.device_wait_idle = (PFN_vkDeviceWaitIdle)get_instance_proc(instance, "vkDeviceWaitIdle");
            if (!fn.device_wait_idle) fn.device_wait_idle = (PFN_vkDeviceWaitIdle)dlsym(loader, "vkDeviceWaitIdle");
        }
        if (!fn.get_device_queue || !fn.device_wait_idle || !fn.create_image ||
            !fn.destroy_image || !fn.get_image_memory_requirements || !fn.bind_image_memory ||
            !fn.create_image_view || !fn.destroy_image_view || !fn.create_render_pass ||
            !fn.destroy_render_pass || !fn.create_framebuffer || !fn.destroy_framebuffer ||
            !fn.create_command_pool || !fn.destroy_command_pool || !fn.allocate_command_buffers ||
            !fn.begin_command_buffer || !fn.end_command_buffer || !fn.cmd_pipeline_barrier ||
            !fn.cmd_begin_render_pass || !fn.cmd_end_render_pass || !fn.cmd_bind_pipeline ||
            !fn.cmd_bind_descriptor_sets || !fn.cmd_draw || !fn.cmd_copy_buffer_to_image ||
            !fn.cmd_copy_image_to_buffer || !fn.create_buffer || !fn.destroy_buffer ||
            !fn.get_buffer_memory_requirements || !fn.bind_buffer_memory || !fn.allocate_memory ||
            !fn.free_memory || !fn.create_fence || !fn.destroy_fence || !fn.queue_submit ||
            !fn.wait_for_fences || !fn.map_memory || !fn.unmap_memory ||
            !fn.invalidate_mapped_memory_ranges || !fn.create_shader_module ||
            !fn.destroy_shader_module || !fn.create_sampler || !fn.destroy_sampler ||
            !fn.create_descriptor_set_layout || !fn.destroy_descriptor_set_layout ||
            !fn.create_descriptor_pool || !fn.destroy_descriptor_pool ||
            !fn.allocate_descriptor_sets || !fn.update_descriptor_sets ||
            !fn.create_pipeline_layout || !fn.destroy_pipeline_layout ||
            !fn.create_graphics_pipelines || !fn.destroy_pipeline) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_INTERNAL,
                "logical device is missing required device-level entry points", 0);
            goto cleanup;
        }
        if (wants_surface) {
            if (!fn.create_swapchain || !fn.destroy_swapchain || !fn.get_swapchain_images ||
                !fn.acquire_next_image || !fn.queue_present || !fn.create_semaphore ||
                !fn.destroy_semaphore || !fn.reset_fences || !fn.queue_wait_idle) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_INTERNAL,
                    "logical device is missing required swapchain entry points", 0);
                goto cleanup;
            }
        }

        fn.get_device_queue(device, graphics_family, 0u, &graphics_queue);
        if (!graphics_queue) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_QUEUE_FAILED,
                "vkGetDeviceQueue returned no graphics queue", 0);
            goto cleanup;
        }
        if (wants_surface && present_family != graphics_family) {
            fn.get_device_queue(device, present_family, 0u, &present_queue);
            if (!present_queue) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_QUEUE_FAILED,
                    "vkGetDeviceQueue returned no present queue", 0);
                goto cleanup;
            }
        } else {
            present_queue = graphics_queue;
        }
        st.graphics_queue = graphics_queue;
        st.present_queue = present_queue;

        if (wants_surface) {
            result = ui_gpu_tex_create_swapchain(&st, &fn, &caps);
            if (result != UI_GPU_TEX_OK) {
                saved_status = ui_gpu_tex_fail(out, result,
                    "vkCreateSwapchainKHR failed for the texture target", result);
                goto cleanup;
            }
            out->image_count = st.image_total;
            for (i = 0u; i < st.image_total; i++) st.swapchain_image_layout[i] = UI_GPU_TEX_IMAGE_LAYOUT_UNDEFINED;
        }

        /* Command pool + buffer. */
        pool_info.sType = UI_GPU_TEX_ST_COMMAND_POOL_CREATE_INFO;
        pool_info.flags = UI_GPU_TEX_COMMAND_POOL_CREATE_TRANSIENT_BIT;
        pool_info.queueFamilyIndex = graphics_family;
        result = fn.create_command_pool(device, &pool_info, NULL, &pool);
        if (result != UI_GPU_TEX_SUCCESS || pool == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_COMMAND_FAILED, "vkCreateCommandPool failed", result);
            goto cleanup;
        }
        cmd_alloc.sType = UI_GPU_TEX_ST_COMMAND_BUFFER_ALLOCATE_INFO;
        cmd_alloc.commandPool = pool;
        cmd_alloc.level = UI_GPU_TEX_COMMAND_BUFFER_LEVEL_PRIMARY;
        cmd_alloc.commandBufferCount = 1u;
        result = fn.allocate_command_buffers(device, &cmd_alloc, &cmd);
        if (result != UI_GPU_TEX_SUCCESS || cmd == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_COMMAND_FAILED,
                "vkAllocateCommandBuffers failed", result);
            goto cleanup;
        }

        /* Upload staging buffer: exact RGBA8 bytes, byte-swapped for BGRA8
         * texture images so sampling still returns the caller's logical RGBA. */
        buffer_info.sType = UI_GPU_TEX_ST_BUFFER_CREATE_INFO;
        buffer_info.size = out->texture_bytes;
        buffer_info.usage = UI_GPU_TEX_BUFFER_USAGE_TRANSFER_SRC_BIT;
        buffer_info.sharingMode = UI_GPU_TEX_SHARING_MODE_EXCLUSIVE;
        result = fn.create_buffer(device, &buffer_info, NULL, &staging_buffer);
        if (result != UI_GPU_TEX_SUCCESS || staging_buffer == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_UPLOAD_FAILED,
                "vkCreateBuffer(staging) failed", result);
            goto cleanup;
        }
        fn.get_buffer_memory_requirements(device, staging_buffer, &buffer_req);
        memset(&alloc_info, 0, sizeof(alloc_info));
        alloc_info.sType = UI_GPU_TEX_ST_MEMORY_ALLOCATE_INFO;
        alloc_info.allocationSize = buffer_req.size;
        {
            int32_t type = ui_gpu_tex_memory_type(&chosen_memory, buffer_req.memoryTypeBits,
                UI_GPU_TEX_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                UI_GPU_TEX_MEMORY_PROPERTY_HOST_COHERENT_BIT);
            if (type < 0) {
                type = ui_gpu_tex_memory_type(&chosen_memory, buffer_req.memoryTypeBits,
                    UI_GPU_TEX_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
            }
            if (type < 0) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                    "no HOST_VISIBLE memory type satisfies the staging buffer", 0);
                goto cleanup;
            }
            alloc_info.memoryTypeIndex = (uint32_t)type;
        }
        result = fn.allocate_memory(device, &alloc_info, NULL, &staging_memory);
        if (result != UI_GPU_TEX_SUCCESS || staging_memory == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                "vkAllocateMemory(staging) failed", result);
            goto cleanup;
        }
        result = fn.bind_buffer_memory(device, staging_buffer, staging_memory, 0u);
        if (result != UI_GPU_TEX_SUCCESS) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                "vkBindBufferMemory(staging) failed", result);
            goto cleanup;
        }
        t_upload_start = ui_gpu_tex_now_micros();
        result = fn.map_memory(device, staging_memory, 0u, UI_GPU_TEX_WHOLE_SIZE, 0u, &mapped);
        if (result != UI_GPU_TEX_SUCCESS || mapped == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_UPLOAD_FAILED,
                "vkMapMemory(staging) failed", result);
            goto cleanup;
        }
        mapped_ok = 1;
        if (texture_format == UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM) {
            uint32_t count = desc->width * desc->height;
            uint8_t *dst = (uint8_t *)mapped;
            uint32_t j;
            for (j = 0u; j < count; j++) {
                dst[j * 4u + 0u] = src[j * 4u + 2u];
                dst[j * 4u + 1u] = src[j * 4u + 1u];
                dst[j * 4u + 2u] = src[j * 4u + 0u];
                dst[j * 4u + 3u] = src[j * 4u + 3u];
            }
        } else {
            memcpy(mapped, src, (size_t)out->texture_bytes);
        }
        fn.unmap_memory(device, staging_memory);
        mapped_ok = 0;
        t_upload_end = ui_gpu_tex_now_micros();

        /* Texture image. */
        image_info.sType = UI_GPU_TEX_ST_IMAGE_CREATE_INFO;
        image_info.imageType = UI_GPU_TEX_IMAGE_TYPE_2D;
        image_info.format = texture_format;
        image_info.extent.width = desc->width;
        image_info.extent.height = desc->height;
        image_info.extent.depth = 1u;
        image_info.mipLevels = 1u;
        image_info.arrayLayers = 1u;
        image_info.samples = UI_GPU_TEX_SAMPLE_COUNT_1_BIT;
        image_info.tiling = UI_GPU_TEX_IMAGE_TILING_OPTIMAL;
        image_info.usage = UI_GPU_TEX_IMAGE_USAGE_SAMPLED_BIT | UI_GPU_TEX_IMAGE_USAGE_TRANSFER_DST_BIT;
        image_info.sharingMode = UI_GPU_TEX_SHARING_MODE_EXCLUSIVE;
        image_info.initialLayout = UI_GPU_TEX_IMAGE_LAYOUT_UNDEFINED;
        result = fn.create_image(device, &image_info, NULL, &texture_image);
        if (result != UI_GPU_TEX_SUCCESS || texture_image == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_IMAGE_FAILED, "vkCreateImage(texture) failed", result);
            goto cleanup;
        }
        fn.get_image_memory_requirements(device, texture_image, &image_req);
        memset(&alloc_info, 0, sizeof(alloc_info));
        alloc_info.sType = UI_GPU_TEX_ST_MEMORY_ALLOCATE_INFO;
        alloc_info.allocationSize = image_req.size;
        {
            int32_t type = ui_gpu_tex_memory_type(&chosen_memory, image_req.memoryTypeBits,
                UI_GPU_TEX_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
            if (type < 0) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                    "no DEVICE_LOCAL memory type satisfies the texture image", 0);
                goto cleanup;
            }
            alloc_info.memoryTypeIndex = (uint32_t)type;
        }
        result = fn.allocate_memory(device, &alloc_info, NULL, &texture_memory);
        if (result != UI_GPU_TEX_SUCCESS || texture_memory == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED, "vkAllocateMemory(texture) failed", result);
            goto cleanup;
        }
        result = fn.bind_image_memory(device, texture_image, texture_memory, 0u);
        if (result != UI_GPU_TEX_SUCCESS) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED, "vkBindImageMemory(texture) failed", result);
            goto cleanup;
        }
        {
            VkImageViewCreateInfo view_info;
            memset(&view_info, 0, sizeof(view_info));
            view_info.sType = UI_GPU_TEX_ST_IMAGE_VIEW_CREATE_INFO;
            view_info.image = texture_image;
            view_info.viewType = UI_GPU_TEX_IMAGE_VIEW_TYPE_2D;
            view_info.format = texture_format;
            view_info.components.r = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
            view_info.components.g = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
            view_info.components.b = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
            view_info.components.a = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
            view_info.subresourceRange.aspectMask = UI_GPU_TEX_IMAGE_ASPECT_COLOR_BIT;
            view_info.subresourceRange.levelCount = 1u;
            view_info.subresourceRange.layerCount = 1u;
            result = fn.create_image_view(device, &view_info, NULL, &texture_view);
            if (result != UI_GPU_TEX_SUCCESS || texture_view == NULL) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_IMAGE_FAILED, "vkCreateImageView(texture) failed", result);
                goto cleanup;
            }
        }

        /* Sampler: nearest + clamp. `texture()` then lands on exact texels for a
         * 1:1 target and cannot blend or wrap at the edges. */
        sampler_info.sType = UI_GPU_TEX_ST_SAMPLER_CREATE_INFO;
        sampler_info.magFilter = UI_GPU_TEX_FILTER_NEAREST;
        sampler_info.minFilter = UI_GPU_TEX_FILTER_NEAREST;
        sampler_info.mipmapMode = desc->inject_bad_sampler ? 99u : UI_GPU_TEX_SAMPLER_MIPMAP_MODE_NEAREST;
        sampler_info.addressModeU = desc->inject_bad_sampler ? 99u : UI_GPU_TEX_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
        sampler_info.addressModeV = desc->inject_bad_sampler ? 99u : UI_GPU_TEX_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
        sampler_info.addressModeW = desc->inject_bad_sampler ? 99u : UI_GPU_TEX_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
        sampler_info.mipLodBias = 0.0f;
        sampler_info.anisotropyEnable = UI_GPU_TEX_FALSE;
        sampler_info.maxAnisotropy = 1.0f;
        sampler_info.compareEnable = UI_GPU_TEX_FALSE;
        sampler_info.minLod = 0.0f;
        sampler_info.maxLod = 0.0f;
        sampler_info.borderColor = UI_GPU_TEX_BORDER_COLOR_FLOAT_OPAQUE_BLACK;
        sampler_info.unnormalizedCoordinates = UI_GPU_TEX_FALSE;
        result = fn.create_sampler(device, &sampler_info, NULL, &sampler);
        if (result != UI_GPU_TEX_SUCCESS || sampler == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SAMPLER_FAILED, "vkCreateSampler failed", result);
            goto cleanup;
        }
        if (desc->inject_bad_sampler) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SAMPLER_FAILED,
                "injected invalid sampler was unexpectedly accepted by the driver", 0);
            goto cleanup;
        }

        /* Descriptor set layout/pool/set. */
        descriptor_binding.binding = 0u;
        descriptor_binding.descriptorType = desc->inject_bad_descriptor
            ? 0xFFFFFFFFu : UI_GPU_TEX_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        descriptor_binding.descriptorCount = 1u;
        descriptor_binding.stageFlags = UI_GPU_TEX_SHADER_STAGE_FRAGMENT_BIT;
        descriptor_layout_info.sType = UI_GPU_TEX_ST_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
        descriptor_layout_info.bindingCount = 1u;
        descriptor_layout_info.pBindings = &descriptor_binding;
        result = fn.create_descriptor_set_layout(device, &descriptor_layout_info, NULL, &descriptor_layout);
        if (result != UI_GPU_TEX_SUCCESS || descriptor_layout == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_DESCRIPTOR_FAILED,
                "vkCreateDescriptorSetLayout failed", result);
            goto cleanup;
        }
        if (desc->inject_bad_descriptor) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_DESCRIPTOR_FAILED,
                "injected invalid descriptor was unexpectedly accepted by the driver", 0);
            goto cleanup;
        }
        descriptor_pool_size.type = UI_GPU_TEX_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        descriptor_pool_size.descriptorCount = 1u;
        descriptor_pool_info.sType = UI_GPU_TEX_ST_DESCRIPTOR_POOL_CREATE_INFO;
        descriptor_pool_info.maxSets = 1u;
        descriptor_pool_info.poolSizeCount = 1u;
        descriptor_pool_info.pPoolSizes = &descriptor_pool_size;
        result = fn.create_descriptor_pool(device, &descriptor_pool_info, NULL, &descriptor_pool);
        if (result != UI_GPU_TEX_SUCCESS || descriptor_pool == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_DESCRIPTOR_FAILED,
                "vkCreateDescriptorPool failed", result);
            goto cleanup;
        }
        descriptor_alloc.sType = UI_GPU_TEX_ST_DESCRIPTOR_SET_ALLOCATE_INFO;
        descriptor_alloc.descriptorPool = descriptor_pool;
        descriptor_alloc.descriptorSetCount = 1u;
        descriptor_alloc.pSetLayouts = &descriptor_layout;
        result = fn.allocate_descriptor_sets(device, &descriptor_alloc, &descriptor_set);
        if (result != UI_GPU_TEX_SUCCESS || descriptor_set == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_DESCRIPTOR_FAILED,
                "vkAllocateDescriptorSets failed", result);
            goto cleanup;
        }
        descriptor_image.sampler = sampler;
        descriptor_image.imageView = texture_view;
        descriptor_image.imageLayout = UI_GPU_TEX_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
        descriptor_write.sType = UI_GPU_TEX_ST_WRITE_DESCRIPTOR_SET;
        descriptor_write.dstSet = descriptor_set;
        descriptor_write.dstBinding = 0u;
        descriptor_write.descriptorCount = 1u;
        descriptor_write.descriptorType = UI_GPU_TEX_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        descriptor_write.pImageInfo = &descriptor_image;
        fn.update_descriptor_sets(device, 1u, &descriptor_write, 0u, NULL);

        /* Shader modules. */
        sm_info.sType = UI_GPU_TEX_ST_SHADER_MODULE_CREATE_INFO;
        sm_info.codeSize = (size_t)UI_GPU_TEXTURED_VERT_SPV_BYTES;
        sm_info.pCode = ui_gpu_textured_vert_spv;
        if (desc->inject_bad_shader) {
            sm_info.codeSize = 4u;
            sm_info.pCode = &bad_spirv_word;
        }
        result = fn.create_shader_module(device, &sm_info, NULL, &vert_module);
        if (result != UI_GPU_TEX_SUCCESS || vert_module == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SHADER_MODULE_FAILED,
                "vkCreateShaderModule(textured vertex) rejected the SPIR-V", result);
            goto cleanup;
        }
        if (desc->inject_bad_shader) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SHADER_INVALID,
                "injected invalid SPIR-V was unexpectedly accepted by the driver", 0);
            goto cleanup;
        }
        sm_info.codeSize = (size_t)UI_GPU_TEXTURED_FRAG_SPV_BYTES;
        sm_info.pCode = ui_gpu_textured_frag_spv;
        result = fn.create_shader_module(device, &sm_info, NULL, &frag_module);
        if (result != UI_GPU_TEX_SUCCESS || frag_module == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SHADER_MODULE_FAILED,
                "vkCreateShaderModule(textured fragment) rejected the SPIR-V", result);
            goto cleanup;
        }

        /* Pipeline layout with the texture descriptor set. */
        layout_info.sType = UI_GPU_TEX_ST_PIPELINE_LAYOUT_CREATE_INFO;
        layout_info.setLayoutCount = 1u;
        layout_info.pSetLayouts = &descriptor_layout;
        result = fn.create_pipeline_layout(device, &layout_info, NULL, &pipeline_layout);
        if (result != UI_GPU_TEX_SUCCESS || pipeline_layout == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_PIPELINE_LAYOUT_FAILED,
                "vkCreatePipelineLayout failed", result);
            goto cleanup;
        }

        /* Render pass for the target format. */
        {
            int32_t status = ui_gpu_tex_create_render_pass(&st, &fn, image_format, &render_pass);
            if (status != UI_GPU_TEX_OK) {
                saved_status = ui_gpu_tex_fail(out, status,
                    "vkCreateRenderPass failed for the texture target", 0);
                goto cleanup;
            }
        }

        stages[0].sType = UI_GPU_TEX_ST_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[0].stage = UI_GPU_TEX_SHADER_STAGE_VERTEX_BIT;
        stages[0].module = vert_module;
        stages[0].pName = "main";
        stages[1].sType = UI_GPU_TEX_ST_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[1].stage = UI_GPU_TEX_SHADER_STAGE_FRAGMENT_BIT;
        stages[1].module = frag_module;
        stages[1].pName = "main";

        vertex_input.sType = UI_GPU_TEX_ST_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO;
        input_assembly.sType = UI_GPU_TEX_ST_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO;
        input_assembly.topology = desc->inject_bad_pipeline ? 0xFFFFFFFFu
                                                            : UI_GPU_TEX_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
        input_assembly.primitiveRestartEnable = UI_GPU_TEX_FALSE;

        viewport.x = 0.0f;
        viewport.y = 0.0f;
        viewport.width = (float)st.extent_width;
        viewport.height = (float)st.extent_height;
        viewport.minDepth = 0.0f;
        viewport.maxDepth = 1.0f;
        scissor.offset.x = 0;
        scissor.offset.y = 0;
        scissor.extent.width = st.extent_width;
        scissor.extent.height = st.extent_height;
        viewport_state.sType = UI_GPU_TEX_ST_PIPELINE_VIEWPORT_STATE_CREATE_INFO;
        viewport_state.viewportCount = 1u;
        viewport_state.pViewports = &viewport;
        viewport_state.scissorCount = 1u;
        viewport_state.pScissors = &scissor;

        raster_state.sType = UI_GPU_TEX_ST_PIPELINE_RASTERIZATION_STATE_CREATE_INFO;
        raster_state.polygonMode = UI_GPU_TEX_POLYGON_MODE_FILL;
        raster_state.cullMode = UI_GPU_TEX_CULL_MODE_NONE;
        raster_state.frontFace = UI_GPU_TEX_FRONT_FACE_COUNTER_CLOCKWISE;
        raster_state.lineWidth = 1.0f;
        multisample_state.sType = UI_GPU_TEX_ST_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO;
        multisample_state.rasterizationSamples = UI_GPU_TEX_SAMPLE_COUNT_1_BIT;
        depth_state.sType = UI_GPU_TEX_ST_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO;
        blend_attachment.colorWriteMask = UI_GPU_TEX_COLOR_COMPONENT_R_BIT |
                                          UI_GPU_TEX_COLOR_COMPONENT_G_BIT |
                                          UI_GPU_TEX_COLOR_COMPONENT_B_BIT |
                                          UI_GPU_TEX_COLOR_COMPONENT_A_BIT;
        blend_state.sType = UI_GPU_TEX_ST_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO;
        blend_state.attachmentCount = 1u;
        blend_state.pAttachments = &blend_attachment;
        pipeline_info.sType = UI_GPU_TEX_ST_GRAPHICS_PIPELINE_CREATE_INFO;
        pipeline_info.stageCount = 2u;
        pipeline_info.pStages = stages;
        pipeline_info.pVertexInputState = &vertex_input;
        pipeline_info.pInputAssemblyState = &input_assembly;
        pipeline_info.pViewportState = &viewport_state;
        pipeline_info.pRasterizationState = &raster_state;
        pipeline_info.pMultisampleState = &multisample_state;
        pipeline_info.pDepthStencilState = &depth_state;
        pipeline_info.pColorBlendState = &blend_state;
        pipeline_info.layout = pipeline_layout;
        pipeline_info.renderPass = render_pass;
        pipeline_info.subpass = 0u;
        pipeline_info.basePipelineIndex = -1;
        result = fn.create_graphics_pipelines(device, NULL, 1u, &pipeline_info, NULL, &pipeline);
        if (result != UI_GPU_TEX_SUCCESS || pipeline == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_PIPELINE_FAILED,
                "vkCreateGraphicsPipelines failed", result);
            goto cleanup;
        }
        if (desc->inject_bad_pipeline) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_PIPELINE_FAILED,
                "injected invalid pipeline was unexpectedly accepted by the driver", 0);
            goto cleanup;
        }

        /* Offscreen target image + view + framebuffer. */
        if (!wants_surface) {
            image_info.sType = UI_GPU_TEX_ST_IMAGE_CREATE_INFO;
            image_info.imageType = UI_GPU_TEX_IMAGE_TYPE_2D;
            image_info.format = image_format;
            image_info.extent.width = st.extent_width;
            image_info.extent.height = st.extent_height;
            image_info.extent.depth = 1u;
            image_info.mipLevels = 1u;
            image_info.arrayLayers = 1u;
            image_info.samples = UI_GPU_TEX_SAMPLE_COUNT_1_BIT;
            image_info.tiling = UI_GPU_TEX_IMAGE_TILING_OPTIMAL;
            image_info.usage = UI_GPU_TEX_IMAGE_USAGE_COLOR_ATTACHMENT_BIT |
                               UI_GPU_TEX_IMAGE_USAGE_TRANSFER_SRC_BIT;
            image_info.sharingMode = UI_GPU_TEX_SHARING_MODE_EXCLUSIVE;
            image_info.initialLayout = UI_GPU_TEX_IMAGE_LAYOUT_UNDEFINED;
            result = fn.create_image(device, &image_info, NULL, &target_image);
            if (result != UI_GPU_TEX_SUCCESS || target_image == NULL) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_IMAGE_FAILED,
                    "vkCreateImage(target) failed", result);
                goto cleanup;
            }
            fn.get_image_memory_requirements(device, target_image, &image_req);
            memset(&alloc_info, 0, sizeof(alloc_info));
            alloc_info.sType = UI_GPU_TEX_ST_MEMORY_ALLOCATE_INFO;
            alloc_info.allocationSize = image_req.size;
            {
                int32_t type = ui_gpu_tex_memory_type(&chosen_memory, image_req.memoryTypeBits,
                    UI_GPU_TEX_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
                if (type < 0) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                        "no DEVICE_LOCAL memory type satisfies the target image", 0);
                    goto cleanup;
                }
                alloc_info.memoryTypeIndex = (uint32_t)type;
            }
            result = fn.allocate_memory(device, &alloc_info, NULL, &target_memory);
            if (result != UI_GPU_TEX_SUCCESS || target_memory == NULL) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                    "vkAllocateMemory(target) failed", result);
                goto cleanup;
            }
            result = fn.bind_image_memory(device, target_image, target_memory, 0u);
            if (result != UI_GPU_TEX_SUCCESS) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                    "vkBindImageMemory(target) failed", result);
                goto cleanup;
            }
            {
                VkImageViewCreateInfo view_info;
                memset(&view_info, 0, sizeof(view_info));
                view_info.sType = UI_GPU_TEX_ST_IMAGE_VIEW_CREATE_INFO;
                view_info.image = target_image;
                view_info.viewType = UI_GPU_TEX_IMAGE_VIEW_TYPE_2D;
                view_info.format = image_format;
                view_info.components.r = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
                view_info.components.g = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
                view_info.components.b = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
                view_info.components.a = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
                view_info.subresourceRange.aspectMask = UI_GPU_TEX_IMAGE_ASPECT_COLOR_BIT;
                view_info.subresourceRange.levelCount = 1u;
                view_info.subresourceRange.layerCount = 1u;
                result = fn.create_image_view(device, &view_info, NULL, &target_view);
                if (result != UI_GPU_TEX_SUCCESS || target_view == NULL) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_IMAGE_FAILED,
                        "vkCreateImageView(target) failed", result);
                    goto cleanup;
                }
            }
            {
                VkFramebufferCreateInfo fb_info;
                memset(&fb_info, 0, sizeof(fb_info));
                fb_info.sType = UI_GPU_TEX_ST_FRAMEBUFFER_CREATE_INFO;
                fb_info.renderPass = render_pass;
                fb_info.attachmentCount = 1u;
                fb_info.pAttachments = &target_view;
                fb_info.width = st.extent_width;
                fb_info.height = st.extent_height;
                fb_info.layers = 1u;
                result = fn.create_framebuffer(device, &fb_info, NULL, &target_framebuffer);
                if (result != UI_GPU_TEX_SUCCESS || target_framebuffer == NULL) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_FRAMEBUFFER_FAILED,
                        "vkCreateFramebuffer(target) failed", result);
                    goto cleanup;
                }
            }
        } else {
            /* Views + framebuffers for each swapchain image (created lazily on
             * first use so an unused image costs nothing). */
            uint32_t k;
            for (k = 0u; k < st.image_total; k++) {
                VkImageViewCreateInfo view_info;
                VkFramebufferCreateInfo fb_info;
                memset(&view_info, 0, sizeof(view_info));
                view_info.sType = UI_GPU_TEX_ST_IMAGE_VIEW_CREATE_INFO;
                view_info.image = st.swapchain_images[k];
                view_info.viewType = UI_GPU_TEX_IMAGE_VIEW_TYPE_2D;
                view_info.format = image_format;
                view_info.components.r = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
                view_info.components.g = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
                view_info.components.b = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
                view_info.components.a = UI_GPU_TEX_COMPONENT_SWIZZLE_IDENTITY;
                view_info.subresourceRange.aspectMask = UI_GPU_TEX_IMAGE_ASPECT_COLOR_BIT;
                view_info.subresourceRange.levelCount = 1u;
                view_info.subresourceRange.layerCount = 1u;
                result = fn.create_image_view(device, &view_info, NULL, &st.swapchain_views[k]);
                if (result != UI_GPU_TEX_SUCCESS || st.swapchain_views[k] == NULL) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_IMAGE_FAILED,
                        "vkCreateImageView(swapchain) failed", result);
                    goto cleanup;
                }
                memset(&fb_info, 0, sizeof(fb_info));
                fb_info.sType = UI_GPU_TEX_ST_FRAMEBUFFER_CREATE_INFO;
                fb_info.renderPass = render_pass;
                fb_info.attachmentCount = 1u;
                fb_info.pAttachments = &st.swapchain_views[k];
                fb_info.width = st.extent_width;
                fb_info.height = st.extent_height;
                fb_info.layers = 1u;
                result = fn.create_framebuffer(device, &fb_info, NULL, &st.swapchain_framebuffers[k]);
                if (result != UI_GPU_TEX_SUCCESS || st.swapchain_framebuffers[k] == NULL) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_FRAMEBUFFER_FAILED,
                        "vkCreateFramebuffer(swapchain) failed", result);
                    goto cleanup;
                }
            }
        }

        /* Readback buffer. */
        if (readback) {
            buffer_info.sType = UI_GPU_TEX_ST_BUFFER_CREATE_INFO;
            buffer_info.size = out->bytes_required;
            buffer_info.usage = UI_GPU_TEX_BUFFER_USAGE_TRANSFER_DST_BIT;
            buffer_info.sharingMode = UI_GPU_TEX_SHARING_MODE_EXCLUSIVE;
            result = fn.create_buffer(device, &buffer_info, NULL, &readback_buffer);
            if (result != UI_GPU_TEX_SUCCESS || readback_buffer == NULL) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                    "vkCreateBuffer(readback) failed", result);
                goto cleanup;
            }
            fn.get_buffer_memory_requirements(device, readback_buffer, &buffer_req);
            memset(&alloc_info, 0, sizeof(alloc_info));
            alloc_info.sType = UI_GPU_TEX_ST_MEMORY_ALLOCATE_INFO;
            alloc_info.allocationSize = buffer_req.size;
            {
                int32_t type = ui_gpu_tex_memory_type(&chosen_memory, buffer_req.memoryTypeBits,
                    UI_GPU_TEX_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                    UI_GPU_TEX_MEMORY_PROPERTY_HOST_COHERENT_BIT);
                if (type < 0) {
                    type = ui_gpu_tex_memory_type(&chosen_memory, buffer_req.memoryTypeBits,
                        UI_GPU_TEX_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
                }
                if (type < 0) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                        "no HOST_VISIBLE memory type satisfies the readback buffer", 0);
                    goto cleanup;
                }
                alloc_info.memoryTypeIndex = (uint32_t)type;
            }
            result = fn.allocate_memory(device, &alloc_info, NULL, &readback_memory);
            if (result != UI_GPU_TEX_SUCCESS || readback_memory == NULL) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                    "vkAllocateMemory(readback) failed", result);
                goto cleanup;
            }
            result = fn.bind_buffer_memory(device, readback_buffer, readback_memory, 0u);
            if (result != UI_GPU_TEX_SUCCESS) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_MEMORY_FAILED,
                    "vkBindBufferMemory(readback) failed", result);
                goto cleanup;
            }
        }

        semaphore_info.sType = UI_GPU_TEX_ST_SEMAPHORE_CREATE_INFO;
        if (wants_surface) {
            result = fn.create_semaphore(device, &semaphore_info, NULL, &image_available);
            if (result != UI_GPU_TEX_SUCCESS || image_available == 0u) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SWAPCHAIN_FAILED,
                    "vkCreateSemaphore(image available) failed", result);
                goto cleanup;
            }
            result = fn.create_semaphore(device, &semaphore_info, NULL, &render_finished);
            if (result != UI_GPU_TEX_SUCCESS || render_finished == 0u) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SWAPCHAIN_FAILED,
                    "vkCreateSemaphore(render finished) failed", result);
                goto cleanup;
            }
        }
        fence_info.sType = UI_GPU_TEX_ST_FENCE_CREATE_INFO;
        fence_info.flags = 0u;
        result = fn.create_fence(device, &fence_info, NULL, &fence);
        if (result != UI_GPU_TEX_SUCCESS || fence == NULL) {
            saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_FENCE_FAILED, "vkCreateFence failed", result);
            goto cleanup;
        }

        t_draw_start = ui_gpu_tex_now_micros();
        for (frame = 0u; frame < desc->frames; frame++) {
            uint32_t image_index = 0u;
            VkImage frame_image;
            VkFramebuffer frame_framebuffer;
            uint32_t frame_layout;
            VkCommandBufferBeginInfo begin_info;
            VkSubmitInfo submit;
            VkClearValue clear_value;
            VkRenderPassBeginInfo pass_begin;
            VkPipelineStageFlags wait_stage = UI_GPU_TEX_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;

            if (wants_surface) {
                result = fn.acquire_next_image(device, st.swapchain, UI_GPU_TEX_ACQUIRE_TIMEOUT_NS,
                                               image_available, NULL, &image_index);
                if (result == UI_GPU_TEX_ERROR_OUT_OF_DATE) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SWAPCHAIN_FAILED,
                        "vkAcquireNextImageKHR returned OUT_OF_DATE", result);
                    goto cleanup;
                }
                if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_SUBOPTIMAL) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_ACQUIRE_FAILED,
                        "vkAcquireNextImageKHR failed", result);
                    goto cleanup;
                }
                if (image_index >= st.image_total) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_ACQUIRE_FAILED,
                        "vkAcquireNextImageKHR returned an out-of-range image index", 0);
                    goto cleanup;
                }
                frame_image = st.swapchain_images[image_index];
                frame_framebuffer = st.swapchain_framebuffers[image_index];
                frame_layout = st.swapchain_image_layout[image_index];
                out->acquired_index = image_index;
                out->frames_acquired = out->frames_acquired + 1u;
                last_acquired = (int16_t)image_index;
            } else {
                frame_image = target_image;
                frame_framebuffer = target_framebuffer;
                frame_layout = target_layout;
            }

            memset(&begin_info, 0, sizeof(begin_info));
            begin_info.sType = UI_GPU_TEX_ST_COMMAND_BUFFER_BEGIN_INFO;
            begin_info.flags = UI_GPU_TEX_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
            result = fn.begin_command_buffer(cmd, &begin_info);
            if (result != UI_GPU_TEX_SUCCESS) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_COMMAND_FAILED,
                    "vkBeginCommandBuffer failed", result);
                goto cleanup;
            }

            if (frame == 0u) {
                VkBufferImageCopy region;
                ui_gpu_tex_image_barrier(cmd, &fn, texture_image,
                    UI_GPU_TEX_IMAGE_LAYOUT_UNDEFINED,
                    UI_GPU_TEX_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                    UI_GPU_TEX_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                    UI_GPU_TEX_PIPELINE_STAGE_TRANSFER_BIT,
                    0u, UI_GPU_TEX_ACCESS_TRANSFER_WRITE_BIT);
                memset(&region, 0, sizeof(region));
                region.imageSubresource.aspectMask = UI_GPU_TEX_IMAGE_ASPECT_COLOR_BIT;
                region.imageSubresource.layerCount = 1u;
                region.imageExtent.width = desc->width;
                region.imageExtent.height = desc->height;
                region.imageExtent.depth = 1u;
                fn.cmd_copy_buffer_to_image(cmd, staging_buffer, texture_image,
                    UI_GPU_TEX_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1u, &region);
                ui_gpu_tex_image_barrier(cmd, &fn, texture_image,
                    UI_GPU_TEX_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                    UI_GPU_TEX_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                    UI_GPU_TEX_PIPELINE_STAGE_TRANSFER_BIT,
                    UI_GPU_TEX_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                    UI_GPU_TEX_ACCESS_TRANSFER_WRITE_BIT,
                    UI_GPU_TEX_ACCESS_SHADER_READ_BIT);
            }

            ui_gpu_tex_image_barrier(cmd, &fn, frame_image,
                frame_layout,
                UI_GPU_TEX_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                UI_GPU_TEX_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                UI_GPU_TEX_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                0u, UI_GPU_TEX_ACCESS_COLOR_ATTACHMENT_WRITE_BIT);

            memset(&clear_value, 0, sizeof(clear_value));
            memset(&pass_begin, 0, sizeof(pass_begin));
            pass_begin.sType = UI_GPU_TEX_ST_RENDER_PASS_BEGIN_INFO;
            pass_begin.renderPass = render_pass;
            pass_begin.framebuffer = frame_framebuffer;
            pass_begin.renderArea.extent.width = st.extent_width;
            pass_begin.renderArea.extent.height = st.extent_height;
            pass_begin.clearValueCount = 1u;
            pass_begin.pClearValues = &clear_value;
            fn.cmd_begin_render_pass(cmd, &pass_begin, UI_GPU_TEX_SUBPASS_CONTENTS_INLINE);
            fn.cmd_bind_pipeline(cmd, UI_GPU_TEX_PIPELINE_BIND_POINT_GRAPHICS, pipeline);
            fn.cmd_bind_descriptor_sets(cmd, UI_GPU_TEX_PIPELINE_BIND_POINT_GRAPHICS,
                pipeline_layout, 0u, 1u, &descriptor_set, 0u, NULL);
            if (desc->inject_bad_draw) {
                out->vertices_per_draw = 0u;
            } else {
                fn.cmd_draw(cmd, 3u, 1u, 0u, 0u);
                out->draw_calls = out->draw_calls + 1u;
                out->vertices_per_draw = 3u;
            }
            fn.cmd_end_render_pass(cmd);

            if (desc->inject_bad_draw) {
                /* The command buffer has no draw; report the typed failure
                 * instead of submitting an empty frame as success. */
                (void)fn.end_command_buffer(cmd);
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_DRAW_FAILED,
                    "injected draw did not record any vertices", 0);
                goto cleanup;
            }

            if (readback) {
                VkBufferImageCopy region;
                ui_gpu_tex_image_barrier(cmd, &fn, frame_image,
                    UI_GPU_TEX_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                    UI_GPU_TEX_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                    UI_GPU_TEX_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                    UI_GPU_TEX_PIPELINE_STAGE_TRANSFER_BIT,
                    UI_GPU_TEX_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
                    UI_GPU_TEX_ACCESS_TRANSFER_READ_BIT);
                memset(&region, 0, sizeof(region));
                region.imageSubresource.aspectMask = UI_GPU_TEX_IMAGE_ASPECT_COLOR_BIT;
                region.imageSubresource.layerCount = 1u;
                region.imageExtent.width = st.extent_width;
                region.imageExtent.height = st.extent_height;
                region.imageExtent.depth = 1u;
                fn.cmd_copy_image_to_buffer(cmd, frame_image,
                    UI_GPU_TEX_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                    readback_buffer, 1u, &region);
                if (wants_surface) {
                    ui_gpu_tex_image_barrier(cmd, &fn, frame_image,
                        UI_GPU_TEX_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                        UI_GPU_TEX_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                        UI_GPU_TEX_PIPELINE_STAGE_TRANSFER_BIT,
                        UI_GPU_TEX_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                        UI_GPU_TEX_ACCESS_TRANSFER_READ_BIT, 0u);
                    frame_layout = UI_GPU_TEX_IMAGE_LAYOUT_PRESENT_SRC_KHR;
                } else {
                    frame_layout = UI_GPU_TEX_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
                }
            } else {
                ui_gpu_tex_image_barrier(cmd, &fn, frame_image,
                    UI_GPU_TEX_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                    UI_GPU_TEX_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                    UI_GPU_TEX_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                    UI_GPU_TEX_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                    UI_GPU_TEX_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, 0u);
                frame_layout = UI_GPU_TEX_IMAGE_LAYOUT_PRESENT_SRC_KHR;
            }

            result = fn.end_command_buffer(cmd);
            if (result != UI_GPU_TEX_SUCCESS) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_COMMAND_FAILED,
                    "vkEndCommandBuffer failed", result);
                goto cleanup;
            }

            (void)fn.reset_fences(device, 1u, &fence);
            memset(&submit, 0, sizeof(submit));
            submit.sType = UI_GPU_TEX_ST_SUBMIT_INFO;
            if (wants_surface) {
                submit.waitSemaphoreCount = 1u;
                submit.pWaitSemaphores = &image_available;
                submit.pWaitDstStageMask = &wait_stage;
            }
            submit.commandBufferCount = 1u;
            submit.pCommandBuffers = &cmd;
            if (wants_surface) {
                submit.signalSemaphoreCount = 1u;
                submit.pSignalSemaphores = &render_finished;
            }
            result = fn.queue_submit(graphics_queue, 1u, &submit, fence);
            if (result != UI_GPU_TEX_SUCCESS) {
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SUBMIT_FAILED, "vkQueueSubmit failed", result);
                goto cleanup;
            }
            result = fn.wait_for_fences(device, 1u, &fence, UI_GPU_TEX_TRUE, UI_GPU_TEX_FENCE_TIMEOUT_NS);
            if (result != UI_GPU_TEX_SUCCESS) {
                (void)fn.device_wait_idle(device);
                saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_FENCE_FAILED,
                    "vkWaitForFences failed or timed out (5s)", result);
                goto cleanup;
            }
            if (wants_surface) st.swapchain_image_layout[image_index] = frame_layout;
            if (!wants_surface) target_layout = frame_layout;

            if (readback) {
                VkMappedMemoryRange range;
                t_readback_start = ui_gpu_tex_now_micros();
                result = fn.map_memory(device, readback_memory, 0u, UI_GPU_TEX_WHOLE_SIZE, 0u, &mapped);
                if (result != UI_GPU_TEX_SUCCESS || mapped == NULL) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_READBACK_FAILED,
                        "vkMapMemory(readback) failed", result);
                    goto cleanup;
                }
                mapped_ok = 1;
                memset(&range, 0, sizeof(range));
                range.sType = UI_GPU_TEX_ST_MAPPED_MEMORY_RANGE;
                range.memory = readback_memory;
                range.size = UI_GPU_TEX_WHOLE_SIZE;
                result = fn.invalidate_mapped_memory_ranges(device, 1u, &range);
                if (result != UI_GPU_TEX_SUCCESS) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_READBACK_FAILED,
                        "vkInvalidateMappedMemoryRanges failed", result);
                    goto cleanup;
                }
                {
                    const uint8_t *rb = (const uint8_t *)mapped;
                    uint32_t count = st.extent_width * st.extent_height;
                    uint32_t j;
                    if (image_format == UI_GPU_TEX_FORMAT_B8G8R8A8_UNORM ||
                        image_format == UI_GPU_TEX_FORMAT_B8G8R8A8_SRGB) {
                        for (j = 0u; j < count; j++) {
                            pixels[j * 4u + 0u] = rb[j * 4u + 2u];
                            pixels[j * 4u + 1u] = rb[j * 4u + 1u];
                            pixels[j * 4u + 2u] = rb[j * 4u + 0u];
                            pixels[j * 4u + 3u] = rb[j * 4u + 3u];
                        }
                    } else {
                        memcpy(pixels, rb, (size_t)out->bytes_required);
                    }
                }
                fn.unmap_memory(device, readback_memory);
                mapped_ok = 0;
                t_readback_end = ui_gpu_tex_now_micros();
            }

            if (wants_surface) {
                if (desc->inject_no_present) {
                    saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_PRESENT_UNSUPPORTED,
                        "present was injected off; the frame was rendered but not presented", 0);
                    goto cleanup;
                }
                {
                    VkPresentInfoKHR present_info;
                    VkResult present_result;
                    memset(&present_info, 0, sizeof(present_info));
                    present_info.sType = UI_GPU_TEX_ST_PRESENT_INFO_KHR;
                    present_info.waitSemaphoreCount = 1u;
                    present_info.pWaitSemaphores = &render_finished;
                    present_info.swapchainCount = 1u;
                    present_info.pSwapchains = &st.swapchain;
                    present_info.pImageIndices = &image_index;
                    present_info.pResults = &present_result;
                    present_result = 0;
                    t_present_start = ui_gpu_tex_now_micros();
                    result = fn.queue_present(present_queue, &present_info);
                    t_present_end = ui_gpu_tex_now_micros();
                    out->last_present_result = result;
                    if (result == UI_GPU_TEX_ERROR_OUT_OF_DATE) {
                        saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_SWAPCHAIN_FAILED,
                            "vkQueuePresentKHR returned OUT_OF_DATE", result);
                        goto cleanup;
                    }
                    if (result != UI_GPU_TEX_SUCCESS && result != UI_GPU_TEX_SUBOPTIMAL) {
                        saved_status = ui_gpu_tex_fail(out, UI_GPU_TEX_PRESENT_FAILED,
                            "vkQueuePresentKHR failed", result);
                        goto cleanup;
                    }
                    out->frames_presented = out->frames_presented + 1u;
                    out->presented = 1u;
                }
            }
        }
        t_draw_end = ui_gpu_tex_now_micros();
        out->upload_micros = t_upload_end > t_upload_start ? t_upload_end - t_upload_start : 0u;
        out->draw_micros = t_draw_end > t_draw_start ? t_draw_end - t_draw_start : 0u;
        out->readback_micros = t_readback_end > t_readback_start ? t_readback_end - t_readback_start : 0u;
        out->present_micros = t_present_end > t_present_start ? t_present_end - t_present_start : 0u;
        out->init_micros = t_draw_start > t_start ? t_draw_start - t_start : 0u;
        out->total_micros = ui_gpu_tex_now_micros() - t_start;
        out->status = UI_GPU_TEX_OK;
        out->message[0] = '\0';
        saved_status = UI_GPU_TEX_OK;
        (void)last_acquired;

cleanup:
        if (mapped_ok && mapped && device && fn.unmap_memory) {
            fn.unmap_memory(device, readback_memory ? readback_memory : staging_memory);
            mapped_ok = 0;
        }
        if (device && fn.device_wait_idle) (void)fn.device_wait_idle(device);
        if (device && fn.destroy_pipeline && pipeline) fn.destroy_pipeline(device, pipeline, NULL);
        if (device && fn.destroy_pipeline_layout && pipeline_layout) fn.destroy_pipeline_layout(device, pipeline_layout, NULL);
        if (device && fn.destroy_shader_module && frag_module) fn.destroy_shader_module(device, frag_module, NULL);
        if (device && fn.destroy_shader_module && vert_module) fn.destroy_shader_module(device, vert_module, NULL);
        if (device && fn.destroy_descriptor_pool && descriptor_pool) fn.destroy_descriptor_pool(device, descriptor_pool, NULL);
        if (device && fn.destroy_descriptor_set_layout && descriptor_layout) fn.destroy_descriptor_set_layout(device, descriptor_layout, NULL);
        if (device && fn.destroy_sampler && sampler) fn.destroy_sampler(device, sampler, NULL);
        if (device && fn.destroy_image_view && texture_view) fn.destroy_image_view(device, texture_view, NULL);
        if (device && fn.destroy_image && texture_image) fn.destroy_image(device, texture_image, NULL);
        if (device && fn.free_memory && texture_memory) fn.free_memory(device, texture_memory, NULL);
        if (device && fn.destroy_buffer && staging_buffer) fn.destroy_buffer(device, staging_buffer, NULL);
        if (device && fn.free_memory && staging_memory) fn.free_memory(device, staging_memory, NULL);
        if (device && fn.destroy_buffer && readback_buffer) fn.destroy_buffer(device, readback_buffer, NULL);
        if (device && fn.free_memory && readback_memory) fn.free_memory(device, readback_memory, NULL);
        if (device && fn.destroy_framebuffer && target_framebuffer) fn.destroy_framebuffer(device, target_framebuffer, NULL);
        if (device && fn.destroy_image_view && target_view) fn.destroy_image_view(device, target_view, NULL);
        if (device && fn.destroy_image && target_image) fn.destroy_image(device, target_image, NULL);
        if (device && fn.free_memory && target_memory) fn.free_memory(device, target_memory, NULL);
        {
            uint32_t k;
            for (k = 0u; k < st.image_total; k++) {
                if (device && fn.destroy_framebuffer && st.swapchain_framebuffers[k]) {
                    fn.destroy_framebuffer(device, st.swapchain_framebuffers[k], NULL);
                }
                if (device && fn.destroy_image_view && st.swapchain_views[k]) {
                    fn.destroy_image_view(device, st.swapchain_views[k], NULL);
                }
            }
        }
        if (device && fn.destroy_render_pass && render_pass) fn.destroy_render_pass(device, render_pass, NULL);
        if (device && fn.destroy_semaphore && render_finished) fn.destroy_semaphore(device, render_finished, NULL);
        if (device && fn.destroy_semaphore && image_available) fn.destroy_semaphore(device, image_available, NULL);
        if (device && fn.destroy_fence && fence) fn.destroy_fence(device, fence, NULL);
        if (device && fn.destroy_command_pool && pool) fn.destroy_command_pool(device, pool, NULL);
        if (device && fn.destroy_swapchain && st.swapchain) fn.destroy_swapchain(device, st.swapchain, NULL);
        if (device && fn.destroy_device) fn.destroy_device(device, NULL);
        if (st.surface && instance && fn.destroy_surface) fn.destroy_surface(instance, st.surface, NULL);
        if (instance && destroy_instance) destroy_instance(instance, NULL);
        if (loader) dlclose(loader);
        if (saved_status != UI_GPU_TEX_OK) {
            out->total_micros = ui_gpu_tex_now_micros() - t_start;
            if (out->message[0] == '\0') {
                ui_gpu_tex_copy(out->message, sizeof(out->message), "texture sample failed");
            }
            /* Typed failures never report pixels. */
            if (pixels && capacity > 0u) memset(pixels, 0, capacity);
            return saved_status;
        }
        return UI_GPU_TEX_OK;
    }
#endif
}

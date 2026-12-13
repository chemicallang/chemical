/*
 * P3.11d Vulkan graphics pipeline: SPIR-V shader modules, pipeline layout with
 * a push-constant tint, graphics pipeline, fullscreen-triangle draw, real
 * submit/fence and exact image->buffer readback.
 *
 * Like the other ui_gpu Vulkan shims this file is intentionally header-free
 * with respect to Vulkan: it declares only the ABI subset it uses and resolves
 * the loader with dlopen/dlsym, so the machine needs the Vulkan loader/ICD at
 * runtime but no Vulkan development package. The SPIR-V bytes are compiled into
 * the library from the generated shaders/fullscreen_spv.h (see
 * scripts/ui-gpu-shaders.sh); nothing here fabricates a pixel or skips the
 * draw.
 *
 * This is still NOT the UI renderer: it draws a deterministic four-quadrant
 * test pattern, not a UI display list, and never sets
 * GpuProbe.renderer_implemented.
 */
#define _POSIX_C_SOURCE 200809L

#if defined(__unix__) || defined(__APPLE__)
#include <dlfcn.h>
#define UI_GPU_PIPE_HAVE_DLFCN 1
#else
#define UI_GPU_PIPE_HAVE_DLFCN 0
#endif

#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <time.h>

#include "../shaders/fullscreen_spv.h"

#define UI_GPU_PIPE_NAME_MAX 256
#define UI_GPU_PIPE_LOADER_MAX 256
#define UI_GPU_PIPE_MESSAGE_MAX 256

/* Status codes, mirrored by vulkan_pipeline.ch. */
#define UI_GPU_PIPE_OK 0
#define UI_GPU_PIPE_LOADER_UNAVAILABLE 1
#define UI_GPU_PIPE_INSTANCE_FAILED 2
#define UI_GPU_PIPE_ENUMERATE_FAILED 3
#define UI_GPU_PIPE_NO_DEVICE 4
#define UI_GPU_PIPE_UNSUPPORTED 5
#define UI_GPU_PIPE_INTERNAL 6
#define UI_GPU_PIPE_DEVICE_FAILED 7
#define UI_GPU_PIPE_QUEUE_FAILED 8
#define UI_GPU_PIPE_MEMORY_FAILED 9
#define UI_GPU_PIPE_IMAGE_FAILED 10
#define UI_GPU_PIPE_RENDER_PASS_FAILED 11
#define UI_GPU_PIPE_FRAMEBUFFER_FAILED 12
#define UI_GPU_PIPE_COMMAND_FAILED 13
#define UI_GPU_PIPE_SUBMIT_FAILED 14
#define UI_GPU_PIPE_FENCE_FAILED 15
#define UI_GPU_PIPE_READBACK_FAILED 16
#define UI_GPU_PIPE_INVALID_ARGUMENT 17
#define UI_GPU_PIPE_SHADER_MODULE_FAILED 18
#define UI_GPU_PIPE_PIPELINE_LAYOUT_FAILED 19
#define UI_GPU_PIPE_PIPELINE_FAILED 20
#define UI_GPU_PIPE_DRAW_FAILED 21
#define UI_GPU_PIPE_SHADER_INVALID 22

/* Selection modes, mirrored by vulkan_offscreen.ch. */
#define UI_GPU_PIPE_SELECT_AUTO 0
#define UI_GPU_PIPE_SELECT_HARDWARE 1
#define UI_GPU_PIPE_SELECT_SOFTWARE 2
#define UI_GPU_PIPE_SELECT_INDEX 3

/* Requested image format, mirrored by vulkan_offscreen.ch. */
#define UI_GPU_PIPE_FORMAT_AUTO 0
#define UI_GPU_PIPE_FORMAT_RGBA8 1
#define UI_GPU_PIPE_FORMAT_BGRA8 2

#define UI_GPU_PIPE_READBACK_RGBA8 0

#define UI_GPU_MAX_QUEUE_FAMILIES 32u
#define UI_GPU_MAX_MEMORY_TYPES 32u
#define UI_GPU_MAX_MEMORY_HEAPS 16u
#define UI_GPU_MAX_PHYSICAL_DEVICES 16u
#define UI_GPU_MAX_PHYSICAL_DEVICE_NAME 256u
#define UI_GPU_MAX_UUID 16u

typedef int32_t VkResult;
typedef uint32_t VkBool32;
typedef uint32_t VkFlags;
typedef uint32_t VkPipelineStageFlags;
typedef uint32_t VkAccessFlags;
typedef uint64_t VkDeviceSize;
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

typedef struct VkExtent2D {
    uint32_t width;
    uint32_t height;
} VkExtent2D;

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

typedef struct VkSubmitInfo {
    uint32_t sType;
    const void *pNext;
    uint32_t waitSemaphoreCount;
    const void *pWaitSemaphores;
    const VkPipelineStageFlags *pWaitDstStageMask;
    uint32_t commandBufferCount;
    const VkCommandBuffer *pCommandBuffers;
    uint32_t signalSemaphoreCount;
    const void *pSignalSemaphores;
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

/* Constants used by the primitive (only the subset required). */
#define UI_GPU_VK_STRUCTURE_TYPE_APPLICATION_INFO 0u
#define UI_GPU_VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO 1u
#define UI_GPU_VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO 2u
#define UI_GPU_VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO 3u
#define UI_GPU_VK_STRUCTURE_TYPE_SUBMIT_INFO 4u
#define UI_GPU_VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO 5u
#define UI_GPU_VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE 6u
#define UI_GPU_VK_STRUCTURE_TYPE_FENCE_CREATE_INFO 8u
#define UI_GPU_VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO 12u
#define UI_GPU_VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO 14u
#define UI_GPU_VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO 15u
#define UI_GPU_VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO 16u
#define UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO 18u
#define UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO 19u
#define UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO 20u
#define UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO 22u
#define UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO 23u
#define UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO 24u
#define UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO 25u
#define UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO 26u
#define UI_GPU_VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO 28u
#define UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO 30u
#define UI_GPU_VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO 37u
#define UI_GPU_VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO 38u
#define UI_GPU_VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO 39u
#define UI_GPU_VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO 40u
#define UI_GPU_VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO 42u
#define UI_GPU_VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO 43u
#define UI_GPU_VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER 45u

#define UI_GPU_VK_SUCCESS 0
#define UI_GPU_VK_INCOMPLETE 5
#define UI_GPU_VK_TRUE 1u

#define UI_GPU_VK_QUEUE_GRAPHICS_BIT 0x00000001u
#define UI_GPU_VK_QUEUE_COMPUTE_BIT 0x00000002u
#define UI_GPU_VK_QUEUE_TRANSFER_BIT 0x00000004u

#define UI_GPU_VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT 0x00000001u
#define UI_GPU_VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT 0x00000002u
#define UI_GPU_VK_MEMORY_PROPERTY_HOST_COHERENT_BIT 0x00000004u

#define UI_GPU_VK_PHYSICAL_DEVICE_TYPE_CPU 4u

#define UI_GPU_VK_FORMAT_R8G8B8A8_UNORM 37u
#define UI_GPU_VK_FORMAT_B8G8R8A8_UNORM 44u
#define UI_GPU_VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT 0x00000080u
#define UI_GPU_VK_FORMAT_FEATURE_TRANSFER_SRC_BIT 0x00004000u

#define UI_GPU_VK_IMAGE_TYPE_2D 1u
#define UI_GPU_VK_IMAGE_TILING_OPTIMAL 0u
#define UI_GPU_VK_IMAGE_USAGE_TRANSFER_SRC_BIT 0x00000001u
#define UI_GPU_VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT 0x00000010u
#define UI_GPU_VK_SHARING_MODE_EXCLUSIVE 0u
#define UI_GPU_VK_IMAGE_LAYOUT_UNDEFINED 0u
#define UI_GPU_VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL 2u
#define UI_GPU_VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL 6u
#define UI_GPU_VK_IMAGE_ASPECT_COLOR_BIT 0x00000001u
#define UI_GPU_VK_IMAGE_VIEW_TYPE_2D 1u
#define UI_GPU_VK_COMPONENT_SWIZZLE_IDENTITY 0u

#define UI_GPU_VK_SAMPLE_COUNT_1_BIT 1u
#define UI_GPU_VK_ATTACHMENT_LOAD_OP_CLEAR 1u
#define UI_GPU_VK_ATTACHMENT_STORE_OP_STORE 0u
#define UI_GPU_VK_ATTACHMENT_LOAD_OP_DONT_CARE 2u
#define UI_GPU_VK_ATTACHMENT_STORE_OP_DONT_CARE 1u
#define UI_GPU_VK_PIPELINE_BIND_POINT_GRAPHICS 0u
#define UI_GPU_VK_SUBPASS_EXTERNAL 0xFFFFFFFFu
#define UI_GPU_VK_SUBPASS_CONTENTS_INLINE 0u

#define UI_GPU_VK_SHADER_STAGE_VERTEX_BIT 0x00000001u
#define UI_GPU_VK_SHADER_STAGE_FRAGMENT_BIT 0x00000010u
#define UI_GPU_VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST 3u
#define UI_GPU_VK_POLYGON_MODE_FILL 0u
#define UI_GPU_VK_CULL_MODE_NONE 0u
#define UI_GPU_VK_FRONT_FACE_COUNTER_CLOCKWISE 0u
#define UI_GPU_VK_COLOR_COMPONENT_R_BIT 0x00000001u
#define UI_GPU_VK_COLOR_COMPONENT_G_BIT 0x00000002u
#define UI_GPU_VK_COLOR_COMPONENT_B_BIT 0x00000004u
#define UI_GPU_VK_COLOR_COMPONENT_A_BIT 0x00000008u

#define UI_GPU_VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT 0x00000001u
#define UI_GPU_VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT 0x00000400u
#define UI_GPU_VK_PIPELINE_STAGE_TRANSFER_BIT 0x00001000u
#define UI_GPU_VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT 0x00000400u
#define UI_GPU_VK_ACCESS_TRANSFER_READ_BIT 0x00000800u
#define UI_GPU_VK_ACCESS_TRANSFER_WRITE_BIT 0x00001000u

#define UI_GPU_VK_BUFFER_USAGE_TRANSFER_DST_BIT 0x00000002u
#define UI_GPU_VK_COMMAND_POOL_CREATE_TRANSIENT_BIT 0x00000001u
#define UI_GPU_VK_COMMAND_BUFFER_LEVEL_PRIMARY 0u
#define UI_GPU_VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT 0x00000001u
#define UI_GPU_VK_FENCE_CREATE_SIGNALED_BIT 0x00000001u
#define UI_GPU_VK_DEPENDENCY_BY_REGION_BIT 0x00000001u
#define UI_GPU_VK_WHOLE_SIZE (~(VkDeviceSize)0u)
#define UI_GPU_VK_FALSE 0u
#define UI_GPU_PIPE_FENCE_TIMEOUT_NS 5000000000ull

typedef void (*PFN_vkVoidFunction)(void);
typedef PFN_vkVoidFunction (*PFN_vkGetInstanceProcAddr)(VkInstance, const char *);
typedef PFN_vkVoidFunction (*PFN_vkGetDeviceProcAddr)(VkDevice, const char *);
typedef VkResult (*PFN_vkEnumerateInstanceVersion)(uint32_t *);
typedef VkResult (*PFN_vkCreateInstance)(const VkInstanceCreateInfo *, const void *, VkInstance *);
typedef void (*PFN_vkDestroyInstance)(VkInstance, const void *);
typedef VkResult (*PFN_vkEnumeratePhysicalDevices)(VkInstance, uint32_t *, VkPhysicalDevice *);
typedef void (*PFN_vkGetPhysicalDeviceProperties)(VkPhysicalDevice, VkPhysicalDeviceProperties *);
typedef void (*PFN_vkGetPhysicalDeviceQueueFamilyProperties)(VkPhysicalDevice, uint32_t *, VkQueueFamilyProperties *);
typedef void (*PFN_vkGetPhysicalDeviceMemoryProperties)(VkPhysicalDevice, VkPhysicalDeviceMemoryProperties *);
typedef void (*PFN_vkGetPhysicalDeviceFormatProperties)(VkPhysicalDevice, uint32_t, VkFormatProperties *);
typedef VkResult (*PFN_vkCreateDevice)(VkPhysicalDevice, const VkDeviceCreateInfo *, const void *, VkDevice *);
typedef void (*PFN_vkDestroyDevice)(VkDevice, const void *);
typedef void (*PFN_vkGetDeviceQueue)(VkDevice, uint32_t, uint32_t, VkQueue *);
typedef VkResult (*PFN_vkDeviceWaitIdle)(VkDevice);
typedef VkResult (*PFN_vkCreateImage)(VkDevice, const VkImageCreateInfo *, const void *, VkImage *);
typedef void (*PFN_vkDestroyImage)(VkDevice, VkImage, const void *);
typedef void (*PFN_vkGetImageMemoryRequirements)(VkDevice, VkImage, VkMemoryRequirements *);
typedef VkResult (*PFN_vkAllocateMemory)(VkDevice, const VkMemoryAllocateInfo *, const void *, VkDeviceMemory *);
typedef void (*PFN_vkFreeMemory)(VkDevice, VkDeviceMemory, const void *);
typedef VkResult (*PFN_vkBindImageMemory)(VkDevice, VkImage, VkDeviceMemory, VkDeviceSize);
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
typedef VkResult (*PFN_vkCreateFence)(VkDevice, const VkFenceCreateInfo *, const void *, VkFence *);
typedef void (*PFN_vkDestroyFence)(VkDevice, VkFence, const void *);
typedef VkResult (*PFN_vkQueueSubmit)(VkQueue, uint32_t, const VkSubmitInfo *, VkFence);
typedef VkResult (*PFN_vkWaitForFences)(VkDevice, uint32_t, const VkFence *, VkBool32, uint64_t);
typedef VkResult (*PFN_vkMapMemory)(VkDevice, VkDeviceMemory, VkDeviceSize, VkDeviceSize, VkFlags, void **);
typedef void (*PFN_vkUnmapMemory)(VkDevice, VkDeviceMemory);
typedef VkResult (*PFN_vkInvalidateMappedMemoryRanges)(VkDevice, uint32_t, const VkMappedMemoryRange *);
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

typedef struct VkPushConstantRange {
    VkFlags stageFlags;
    uint32_t offset;
    uint32_t size;
} VkPushConstantRange;

typedef struct VkPipelineLayoutCreateInfo {
    uint32_t sType;
    const void *pNext;
    VkFlags flags;
    uint32_t setLayoutCount;
    const void *pSetLayouts;
    uint32_t pushConstantRangeCount;
    const VkPushConstantRange *pPushConstantRanges;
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

/* Input ABI mirrored by VkPipelineDesc in vulkan_pipeline.ch. */
typedef struct UiGpuVkPipelineDesc {
    uint32_t width;
    uint32_t height;
    float clear_r;
    float clear_g;
    float clear_b;
    float clear_a;
    float tint_r;
    float tint_g;
    float tint_b;
    float tint_a;
    int32_t selection;
    int32_t device_index;
    uint32_t allow_software;
    int32_t format;
    uint32_t inject_bad_shader;
    char loader_path[UI_GPU_PIPE_LOADER_MAX];
} UiGpuVkPipelineDesc;

/* Output ABI mirrored by VkPipelineResult in vulkan_pipeline.ch. */
typedef struct UiGpuVkPipelineResult {
    int32_t status;
    uint32_t width;
    uint32_t height;
    uint32_t image_format;
    uint32_t readback_format;
    uint32_t device_index;
    uint32_t is_software;
    uint32_t graphics_queue_family;
    uint32_t graphics_queues;
    uint32_t queue_family_count;
    uint32_t memory_type_index;
    uint32_t bytes_required;
    uint32_t vertex_shader_bytes;
    uint32_t fragment_shader_bytes;
    uint32_t vertex_shader_hash;
    uint32_t fragment_shader_hash;
    uint32_t draw_calls;
    uint32_t vertices_per_draw;
    uint32_t pipeline_layout_push_bytes;
    uint64_t init_micros;
    uint64_t draw_micros;
    uint64_t readback_micros;
    uint64_t total_micros;
    char device_name[UI_GPU_PIPE_NAME_MAX];
    char message[UI_GPU_PIPE_MESSAGE_MAX];
} UiGpuVkPipelineResult;

typedef VkResult (*PFN_vkCreateShaderModule)(VkDevice, const VkShaderModuleCreateInfo *, const void *, VkShaderModule *);
typedef void (*PFN_vkDestroyShaderModule)(VkDevice, VkShaderModule, const void *);
typedef VkResult (*PFN_vkCreatePipelineLayout)(VkDevice, const VkPipelineLayoutCreateInfo *, const void *, VkPipelineLayout *);
typedef void (*PFN_vkDestroyPipelineLayout)(VkDevice, VkPipelineLayout, const void *);
typedef VkResult (*PFN_vkCreateGraphicsPipelines)(VkDevice, void *, uint32_t, const VkGraphicsPipelineCreateInfo *, const void *, VkPipeline *);
typedef void (*PFN_vkDestroyPipeline)(VkDevice, VkPipeline, const void *);
typedef void (*PFN_vkCmdBindPipeline)(VkCommandBuffer, uint32_t, VkPipeline);
typedef void (*PFN_vkCmdPushConstants)(VkCommandBuffer, VkPipelineLayout, VkFlags, uint32_t, uint32_t, const void *);
typedef void (*PFN_vkCmdDraw)(VkCommandBuffer, uint32_t, uint32_t, uint32_t, uint32_t);

typedef struct UiGpuVkPipelineFunctions {
    PFN_vkDestroyDevice destroy_device;
    PFN_vkGetDeviceQueue get_device_queue;
    PFN_vkDeviceWaitIdle device_wait_idle;
    PFN_vkCreateImage create_image;
    PFN_vkDestroyImage destroy_image;
    PFN_vkGetImageMemoryRequirements get_image_memory_requirements;
    PFN_vkAllocateMemory allocate_memory;
    PFN_vkFreeMemory free_memory;
    PFN_vkBindImageMemory bind_image_memory;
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
    PFN_vkCreateFence create_fence;
    PFN_vkDestroyFence destroy_fence;
    PFN_vkQueueSubmit queue_submit;
    PFN_vkWaitForFences wait_for_fences;
    PFN_vkMapMemory map_memory;
    PFN_vkUnmapMemory unmap_memory;
    PFN_vkInvalidateMappedMemoryRanges invalidate_mapped_memory_ranges;
    PFN_vkCreateShaderModule create_shader_module;
    PFN_vkDestroyShaderModule destroy_shader_module;
    PFN_vkCreatePipelineLayout create_pipeline_layout;
    PFN_vkDestroyPipelineLayout destroy_pipeline_layout;
    PFN_vkCreateGraphicsPipelines create_graphics_pipelines;
    PFN_vkDestroyPipeline destroy_pipeline;
    PFN_vkCmdBindPipeline cmd_bind_pipeline;
    PFN_vkCmdPushConstants cmd_push_constants;
    PFN_vkCmdDraw cmd_draw;
} UiGpuVkPipelineFunctions;

static void ui_gpu_pipe_copy(char *dst, size_t cap, const char *src) {
    size_t i = 0u;
    if (cap == 0u) return;
    if (src) {
        for (; i + 1u < cap && src[i] != '\0'; i++) dst[i] = src[i];
    }
    dst[i] = '\0';
}

#if UI_GPU_PIPE_HAVE_DLFCN
static int ui_gpu_pipe_contains_ci(const char *haystack, const char *needle) {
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

static int ui_gpu_pipe_name_is_software(const char *name) {
    return ui_gpu_pipe_contains_ci(name, "lavapipe") ||
           ui_gpu_pipe_contains_ci(name, "llvmpipe") ||
           ui_gpu_pipe_contains_ci(name, "swiftshader") ||
           ui_gpu_pipe_contains_ci(name, "softpipe") ||
           ui_gpu_pipe_contains_ci(name, "software");
}
#endif

static void ui_gpu_pipe_append_int(char *buf, size_t cap, int32_t value) {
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

static int32_t ui_gpu_pipe_fail(UiGpuVkPipelineResult *out, int32_t status,
                               const char *message, VkResult vk_result) {
    out->status = status;
    ui_gpu_pipe_copy(out->message, sizeof(out->message), message);
    if (vk_result != 0 && vk_result != UI_GPU_VK_SUCCESS) {
        size_t used = strlen(out->message);
        if (used + 8u < sizeof(out->message)) {
            out->message[used++] = ' ';
            out->message[used++] = '(';
            out->message[used++] = 'v';
            out->message[used++] = 'k';
            out->message[used++] = '=';
            out->message[used] = '\0';
            ui_gpu_pipe_append_int(out->message, sizeof(out->message), vk_result);
            used = strlen(out->message);
            if (used + 2u < sizeof(out->message)) {
                out->message[used++] = ')';
                out->message[used] = '\0';
            }
        }
    }
    return status;
}

#if UI_GPU_PIPE_HAVE_DLFCN
static uint64_t ui_gpu_pipe_now_micros(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0u;
    return (uint64_t)ts.tv_sec * 1000000ull + (uint64_t)(ts.tv_nsec / 1000);
}

static uint32_t ui_gpu_pipe_version(uint32_t major, uint32_t minor, uint32_t patch) {
    return (major << 22u) | (minor << 12u) | patch;
}

static int32_t ui_gpu_pipe_find_graphics_family(const VkQueueFamilyProperties *queues,
                                               uint32_t queue_count,
                                               uint32_t *out_family,
                                               uint32_t *out_queue_count) {
    uint32_t i;
    for (i = 0u; i < queue_count; i++) {
        if ((queues[i].queueFlags & UI_GPU_VK_QUEUE_GRAPHICS_BIT) != 0u) {
            *out_family = i;
            *out_queue_count = queues[i].queueCount;
            return 1;
        }
    }
    return 0;
}

static int32_t ui_gpu_pipe_memory_type(const VkPhysicalDeviceMemoryProperties *memory,
                                      uint32_t type_bits, VkFlags required) {
    uint32_t i;
    for (i = 0u; i < memory->memoryTypeCount && i < UI_GPU_MAX_MEMORY_TYPES; i++) {
        if ((type_bits & (1u << i)) != 0u &&
            (memory->memoryTypes[i].propertyFlags & required) == required) {
            return (int32_t)i;
        }
    }
    return -1;
}

static int ui_gpu_pipe_format_supported(const VkFormatProperties *props) {
    VkFlags required = UI_GPU_VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT |
                       UI_GPU_VK_FORMAT_FEATURE_TRANSFER_SRC_BIT;
    return (props->optimalTilingFeatures & required) == required;
}

static void ui_gpu_pipe_image_barrier(VkCommandBuffer cmd,
                                     const UiGpuVkPipelineFunctions *fn,
                                     VkImage image,
                                     uint32_t old_layout, uint32_t new_layout,
                                     VkPipelineStageFlags src_stage,
                                     VkPipelineStageFlags dst_stage,
                                     VkAccessFlags src_access,
                                     VkAccessFlags dst_access) {
    VkImageMemoryBarrier barrier;
    memset(&barrier, 0, sizeof(barrier));
    barrier.sType = UI_GPU_VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
    barrier.srcAccessMask = src_access;
    barrier.dstAccessMask = dst_access;
    barrier.oldLayout = old_layout;
    barrier.newLayout = new_layout;
    barrier.srcQueueFamilyIndex = 0xFFFFFFFFu;
    barrier.dstQueueFamilyIndex = 0xFFFFFFFFu;
    barrier.image = image;
    barrier.subresourceRange.aspectMask = UI_GPU_VK_IMAGE_ASPECT_COLOR_BIT;
    barrier.subresourceRange.baseMipLevel = 0u;
    barrier.subresourceRange.levelCount = 1u;
    barrier.subresourceRange.baseArrayLayer = 0u;
    barrier.subresourceRange.layerCount = 1u;
    fn->cmd_pipeline_barrier(cmd, src_stage, dst_stage, 0u,
                             0u, NULL, 0u, NULL, 1u, &barrier);
}
#endif


static uint32_t ui_gpu_pipe_fnv1a(const uint8_t *data, size_t size) {
    uint32_t h = 0x811c9dc5u;
    size_t i;
    for (i = 0u; i < size; i++) {
        h ^= (uint32_t)data[i];
        h *= 0x01000193u;
    }
    return h;
}

/*
 * Create a real instance/device/graphics queue/image/render pass, load the
 * embedded SPIR-V shader modules, build a pipeline layout with a 16-byte
 * push-constant tint, create a graphics pipeline, draw a fullscreen triangle
 * (3 vertices), copy the rendered image into a host-visible buffer, and write
 * tightly packed RGBA8 bytes to `pixels`. Nothing is cleared into `pixels`
 * directly: only the clear color is used for the attachment loadOp, and every
 * returned pixel comes from the GPU after the draw.
 *
 * `capacity` must be at least width * height * 4. Returns the typed status
 * code (0 = success).
 */
int32_t ui_gpu_vk_pipeline_draw(const UiGpuVkPipelineDesc *desc,
                                uint8_t *pixels, uint32_t capacity,
                                UiGpuVkPipelineResult *out) {
    if (!out) return UI_GPU_PIPE_INTERNAL;
    memset(out, 0, sizeof(*out));
    out->status = UI_GPU_PIPE_INTERNAL;
    ui_gpu_pipe_copy(out->message, sizeof(out->message), "pipeline draw not started");
    if (!desc) return ui_gpu_pipe_fail(out, UI_GPU_PIPE_INVALID_ARGUMENT, "null descriptor", 0);
    if (desc->width == 0u || desc->height == 0u) {
        return ui_gpu_pipe_fail(out, UI_GPU_PIPE_INVALID_ARGUMENT, "width and height must be non-zero", 0);
    }
    if (desc->width > 16384u || desc->height > 16384u) {
        return ui_gpu_pipe_fail(out, UI_GPU_PIPE_INVALID_ARGUMENT, "image exceeds the supported 16384x16384 bound", 0);
    }
    {
        uint64_t required = (uint64_t)desc->width * (uint64_t)desc->height * 4u;
        if (required > 0xFFFFFFFFull) {
            return ui_gpu_pipe_fail(out, UI_GPU_PIPE_INVALID_ARGUMENT, "image byte count exceeds the 32-bit result bound", 0);
        }
        out->bytes_required = (uint32_t)required;
    }
    if (!pixels) {
        return ui_gpu_pipe_fail(out, UI_GPU_PIPE_INVALID_ARGUMENT, "null pixel buffer", 0);
    }
    if (capacity < out->bytes_required) {
        return ui_gpu_pipe_fail(out, UI_GPU_PIPE_INVALID_ARGUMENT, "pixel buffer is too small for width*height*4 bytes", 0);
    }
    out->vertex_shader_bytes = UI_GPU_FULLSCREEN_VERT_SPV_BYTES;
    out->fragment_shader_bytes = UI_GPU_FULLSCREEN_FRAG_SPV_BYTES;
    out->vertex_shader_hash = ui_gpu_pipe_fnv1a((const uint8_t *)ui_gpu_fullscreen_vert_spv,
                                                (size_t)UI_GPU_FULLSCREEN_VERT_SPV_BYTES);
    out->fragment_shader_hash = ui_gpu_pipe_fnv1a((const uint8_t *)ui_gpu_fullscreen_frag_spv,
                                                  (size_t)UI_GPU_FULLSCREEN_FRAG_SPV_BYTES);
    out->pipeline_layout_push_bytes = 16u;
#if !UI_GPU_PIPE_HAVE_DLFCN
    return ui_gpu_pipe_fail(out, UI_GPU_PIPE_UNSUPPORTED, "dlopen is unavailable on this platform", 0);
#else
    {
        const char *requested_loader = desc->loader_path[0] != '\0' ? desc->loader_path : NULL;
        void *loader = NULL;
        PFN_vkGetInstanceProcAddr get_instance_proc = NULL;
        PFN_vkGetDeviceProcAddr get_device_proc = NULL;
        PFN_vkEnumerateInstanceVersion enumerate_version = NULL;
        PFN_vkCreateInstance create_instance = NULL;
        PFN_vkDestroyInstance destroy_instance = NULL;
        PFN_vkEnumeratePhysicalDevices enumerate_devices = NULL;
        PFN_vkGetPhysicalDeviceProperties get_props = NULL;
        PFN_vkGetPhysicalDeviceQueueFamilyProperties get_queues = NULL;
        PFN_vkGetPhysicalDeviceMemoryProperties get_memory = NULL;
        PFN_vkGetPhysicalDeviceFormatProperties get_format = NULL;
        PFN_vkCreateDevice create_device = NULL;
        UiGpuVkPipelineFunctions fn;
        VkApplicationInfo app_info;
        VkInstanceCreateInfo create_info;
        VkInstance instance = NULL;
        VkPhysicalDevice physical[UI_GPU_MAX_PHYSICAL_DEVICES];
        uint32_t physical_count = 0u;
        VkPhysicalDevice chosen = NULL;
        VkPhysicalDeviceProperties chosen_props;
        VkPhysicalDeviceMemoryProperties chosen_memory;
        VkQueueFamilyProperties chosen_queues[UI_GPU_MAX_QUEUE_FAMILIES];
        uint32_t chosen_queue_count = 0u;
        uint32_t graphics_family = 0u;
        uint32_t graphics_queues = 0u;
        uint32_t chosen_index = 0u;
        uint32_t chosen_software = 0u;
        int32_t best_score = -1;
        uint32_t i;
        uint32_t loader_api;
        uint32_t instance_api;
        VkResult result;
        VkDeviceQueueCreateInfo queue_info;
        VkDeviceCreateInfo device_info;
        float queue_priority = 1.0f;
        VkDevice device = NULL;
        VkQueue queue = NULL;
        VkImageCreateInfo image_info;
        VkImage image = NULL;
        VkDeviceMemory image_memory = NULL;
        VkMemoryRequirements image_req;
        VkMemoryAllocateInfo alloc_info;
        VkImageViewCreateInfo view_info;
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
        VkFenceCreateInfo fence_info;
        VkFence fence = NULL;
        VkSubmitInfo submit;
        void *mapped = NULL;
        int mapped_ok = 0;
        uint32_t image_format = 0u;
        uint32_t requested_format = UI_GPU_VK_FORMAT_R8G8B8A8_UNORM;
        uint32_t format_choice = desc->format;
        uint64_t t_start;
        uint64_t t_mark;
        int32_t saved_status = UI_GPU_PIPE_OK;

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
        VkPushConstantRange push_range;
        VkPipelineLayoutCreateInfo layout_info;
        VkPipelineLayout pipeline_layout = NULL;
        VkGraphicsPipelineCreateInfo pipeline_info;
        VkPipeline pipeline = NULL;
        float tint[4];

        memset(&fn, 0, sizeof(fn));
        memset(&chosen_props, 0, sizeof(chosen_props));
        memset(&chosen_memory, 0, sizeof(chosen_memory));
        memset(&chosen_queues, 0, sizeof(chosen_queues));
        memset(&image_req, 0, sizeof(image_req));
        memset(&buffer_req, 0, sizeof(buffer_req));
        memset(&alloc_info, 0, sizeof(alloc_info));
        memset(&image_info, 0, sizeof(image_info));
        memset(&view_info, 0, sizeof(view_info));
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
        memset(&fence_info, 0, sizeof(fence_info));
        memset(&submit, 0, sizeof(submit));
        memset(&app_info, 0, sizeof(app_info));
        memset(&create_info, 0, sizeof(create_info));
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
        memset(&push_range, 0, sizeof(push_range));
        memset(&layout_info, 0, sizeof(layout_info));
        memset(&pipeline_info, 0, sizeof(pipeline_info));

        t_start = ui_gpu_pipe_now_micros();

        loader = requested_loader ? dlopen(requested_loader, RTLD_LAZY | RTLD_LOCAL)
                                  : dlopen("libvulkan.so.1", RTLD_LAZY | RTLD_LOCAL);
        if (!loader && !requested_loader) {
            loader = dlopen("libvulkan.so", RTLD_LAZY | RTLD_LOCAL);
        }
        if (!loader) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_LOADER_UNAVAILABLE,
                requested_loader ? "requested Vulkan loader path could not be loaded"
                                 : "libvulkan.so.1/libvulkan.so could not be loaded (no loader or ICD)", 0);
            goto cleanup;
        }

        get_instance_proc = (PFN_vkGetInstanceProcAddr)dlsym(loader, "vkGetInstanceProcAddr");
        get_device_proc = (PFN_vkGetDeviceProcAddr)dlsym(loader, "vkGetDeviceProcAddr");
        if (!get_instance_proc || !get_device_proc) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_LOADER_UNAVAILABLE,
                "Vulkan loader does not export vkGetInstanceProcAddr/vkGetDeviceProcAddr", 0);
            goto cleanup;
        }
        enumerate_version = (PFN_vkEnumerateInstanceVersion)get_instance_proc(NULL, "vkEnumerateInstanceVersion");
        loader_api = ui_gpu_pipe_version(1u, 0u, 0u);
        if (enumerate_version) {
            uint32_t reported = 0u;
            if (enumerate_version(&reported) == UI_GPU_VK_SUCCESS && reported != 0u) loader_api = reported;
        }
        instance_api = loader_api < ui_gpu_pipe_version(1u, 1u, 0u)
                           ? loader_api : ui_gpu_pipe_version(1u, 1u, 0u);
        if (instance_api < ui_gpu_pipe_version(1u, 0u, 0u)) instance_api = ui_gpu_pipe_version(1u, 0u, 0u);

        create_instance = (PFN_vkCreateInstance)get_instance_proc(NULL, "vkCreateInstance");
        if (!create_instance) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_LOADER_UNAVAILABLE,
                "Vulkan loader is missing vkCreateInstance", 0);
            goto cleanup;
        }
        app_info.sType = UI_GPU_VK_STRUCTURE_TYPE_APPLICATION_INFO;
        app_info.pApplicationName = "Chemical UI pipeline draw";
        app_info.applicationVersion = 1u;
        app_info.pEngineName = "Chemical";
        app_info.engineVersion = 1u;
        app_info.apiVersion = instance_api;
        create_info.sType = UI_GPU_VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
        create_info.pApplicationInfo = &app_info;
        result = create_instance(&create_info, NULL, &instance);
        if (result != UI_GPU_VK_SUCCESS || instance == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_INSTANCE_FAILED, "vkCreateInstance failed", result);
            goto cleanup;
        }
        destroy_instance = (PFN_vkDestroyInstance)get_instance_proc(instance, "vkDestroyInstance");
        if (!destroy_instance) destroy_instance = (PFN_vkDestroyInstance)dlsym(loader, "vkDestroyInstance");
        enumerate_devices = (PFN_vkEnumeratePhysicalDevices)get_instance_proc(instance, "vkEnumeratePhysicalDevices");
        get_props = (PFN_vkGetPhysicalDeviceProperties)get_instance_proc(instance, "vkGetPhysicalDeviceProperties");
        get_queues = (PFN_vkGetPhysicalDeviceQueueFamilyProperties)get_instance_proc(instance, "vkGetPhysicalDeviceQueueFamilyProperties");
        get_memory = (PFN_vkGetPhysicalDeviceMemoryProperties)get_instance_proc(instance, "vkGetPhysicalDeviceMemoryProperties");
        get_format = (PFN_vkGetPhysicalDeviceFormatProperties)get_instance_proc(instance, "vkGetPhysicalDeviceFormatProperties");
        create_device = (PFN_vkCreateDevice)get_instance_proc(instance, "vkCreateDevice");
        if (!destroy_instance || !enumerate_devices || !get_props || !get_queues ||
            !get_memory || !get_format || !create_device) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_INSTANCE_FAILED,
                "Vulkan instance is missing required entry points", 0);
            goto cleanup;
        }

        result = enumerate_devices(instance, &physical_count, NULL);
        if (result != UI_GPU_VK_SUCCESS && result != UI_GPU_VK_INCOMPLETE) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_ENUMERATE_FAILED,
                "vkEnumeratePhysicalDevices(count) failed", result);
            goto cleanup;
        }
        if (physical_count == 0u) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_NO_DEVICE,
                "Vulkan loader/instance present but no physical device was enumerated", 0);
            goto cleanup;
        }
        if (physical_count > UI_GPU_MAX_PHYSICAL_DEVICES) physical_count = UI_GPU_MAX_PHYSICAL_DEVICES;
        result = enumerate_devices(instance, &physical_count, physical);
        if (result != UI_GPU_VK_SUCCESS && result != UI_GPU_VK_INCOMPLETE) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_ENUMERATE_FAILED,
                "vkEnumeratePhysicalDevices(devices) failed", result);
            goto cleanup;
        }
        out->queue_family_count = 0u;

        for (i = 0u; i < physical_count; i++) {
            VkPhysicalDeviceProperties props;
            VkQueueFamilyProperties queues[UI_GPU_MAX_QUEUE_FAMILIES];
            uint32_t queue_count = UI_GPU_MAX_QUEUE_FAMILIES;
            uint32_t family = 0u;
            uint32_t family_queues = 0u;
            uint32_t software;
            int32_t score;
            memset(&props, 0, sizeof(props));
            memset(queues, 0, sizeof(queues));
            get_props(physical[i], &props);
            software = (props.deviceType == UI_GPU_VK_PHYSICAL_DEVICE_TYPE_CPU) ||
                       ui_gpu_pipe_name_is_software(props.deviceName);
            if (desc->selection == UI_GPU_PIPE_SELECT_INDEX) {
                if ((int32_t)i != desc->device_index) continue;
            } else if (desc->selection == UI_GPU_PIPE_SELECT_HARDWARE) {
                if (software) continue;
            } else if (desc->selection == UI_GPU_PIPE_SELECT_SOFTWARE) {
                if (!software) continue;
            } else if (software && !desc->allow_software) {
                continue;
            }
            get_queues(physical[i], &queue_count, NULL);
            if (queue_count > UI_GPU_MAX_QUEUE_FAMILIES) queue_count = UI_GPU_MAX_QUEUE_FAMILIES;
            if (queue_count == 0u) continue;
            get_queues(physical[i], &queue_count, queues);
            if (!ui_gpu_pipe_find_graphics_family(queues, queue_count, &family, &family_queues)) {
                continue;
            }
            score = software ? 0 : 1;
            if (props.deviceType == 1u) score = software ? 0 : 3;      /* integrated */
            if (props.deviceType == 2u) score = software ? 0 : 4;      /* discrete */
            if (props.deviceType == 3u) score = software ? 0 : 2;      /* virtual */
            if (desc->selection == UI_GPU_PIPE_SELECT_INDEX) score = 1000;
            if (score > best_score) {
                best_score = score;
                chosen = physical[i];
                chosen_props = props;
                chosen_index = i;
                chosen_software = software ? 1u : 0u;
                chosen_queue_count = queue_count;
                graphics_family = family;
                graphics_queues = family_queues;
                memcpy(chosen_queues, queues, sizeof(queues));
            }
        }
        if (!chosen) {
            const char *why = "no Vulkan physical device exposes a graphics queue";
            if (desc->selection == UI_GPU_PIPE_SELECT_HARDWARE) {
                why = "no hardware Vulkan device with a graphics queue is available";
            } else if (desc->selection == UI_GPU_PIPE_SELECT_SOFTWARE) {
                why = "no software Vulkan device with a graphics queue is available";
            } else if (desc->selection == UI_GPU_PIPE_SELECT_AUTO) {
                why = "no Vulkan physical device with a graphics queue is available (software may be disallowed)";
            }
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_NO_DEVICE, why, 0);
            goto cleanup;
        }
        get_memory(chosen, &chosen_memory);
        out->device_index = chosen_index;
        out->device_name[0] = '\0';
        ui_gpu_pipe_copy(out->device_name, sizeof(out->device_name), chosen_props.deviceName);
        out->is_software = chosen_software;
        out->graphics_queue_family = graphics_family;
        out->graphics_queues = graphics_queues;
        out->queue_family_count = chosen_queue_count;

        if (format_choice == UI_GPU_PIPE_FORMAT_BGRA8) {
            requested_format = UI_GPU_VK_FORMAT_B8G8R8A8_UNORM;
        } else if (format_choice == UI_GPU_PIPE_FORMAT_RGBA8) {
            requested_format = UI_GPU_VK_FORMAT_R8G8B8A8_UNORM;
        } else {
            requested_format = UI_GPU_VK_FORMAT_R8G8B8A8_UNORM;
        }
        {
            VkFormatProperties format_props;
            memset(&format_props, 0, sizeof(format_props));
            get_format(chosen, requested_format, &format_props);
            if (!ui_gpu_pipe_format_supported(&format_props) && format_choice == UI_GPU_PIPE_FORMAT_AUTO) {
                requested_format = UI_GPU_VK_FORMAT_B8G8R8A8_UNORM;
                memset(&format_props, 0, sizeof(format_props));
                get_format(chosen, requested_format, &format_props);
            }
            if (!ui_gpu_pipe_format_supported(&format_props)) {
                saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_UNSUPPORTED,
                    "physical device does not support the requested RGBA8/BGRA8 color-attachment + transfer-src format", 0);
                goto cleanup;
            }
        }
        image_format = requested_format;

        queue_info.sType = UI_GPU_VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
        queue_info.pNext = NULL;
        queue_info.flags = 0u;
        queue_info.queueFamilyIndex = graphics_family;
        queue_info.queueCount = 1u;
        queue_info.pQueuePriorities = &queue_priority;
        device_info.sType = UI_GPU_VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
        device_info.pNext = NULL;
        device_info.flags = 0u;
        device_info.queueCreateInfoCount = 1u;
        device_info.pQueueCreateInfos = &queue_info;
        device_info.enabledLayerCount = 0u;
        device_info.ppEnabledLayerNames = NULL;
        device_info.enabledExtensionCount = 0u;
        device_info.ppEnabledExtensionNames = NULL;
        device_info.pEnabledFeatures = NULL;
        result = create_device(chosen, &device_info, NULL, &device);
        if (result != UI_GPU_VK_SUCCESS || device == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_DEVICE_FAILED, "vkCreateDevice failed", result);
            goto cleanup;
        }

#define UI_GPU_PIPE_LOAD_DEVICE_FN(field, name) \
        fn.field = (void *)get_device_proc(device, name)
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_device, "vkDestroyDevice");
        UI_GPU_PIPE_LOAD_DEVICE_FN(get_device_queue, "vkGetDeviceQueue");
        UI_GPU_PIPE_LOAD_DEVICE_FN(device_wait_idle, "vkDeviceWaitIdle");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_image, "vkCreateImage");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_image, "vkDestroyImage");
        UI_GPU_PIPE_LOAD_DEVICE_FN(get_image_memory_requirements, "vkGetImageMemoryRequirements");
        UI_GPU_PIPE_LOAD_DEVICE_FN(allocate_memory, "vkAllocateMemory");
        UI_GPU_PIPE_LOAD_DEVICE_FN(free_memory, "vkFreeMemory");
        UI_GPU_PIPE_LOAD_DEVICE_FN(bind_image_memory, "vkBindImageMemory");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_image_view, "vkCreateImageView");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_image_view, "vkDestroyImageView");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_render_pass, "vkCreateRenderPass");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_render_pass, "vkDestroyRenderPass");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_framebuffer, "vkCreateFramebuffer");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_framebuffer, "vkDestroyFramebuffer");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_command_pool, "vkCreateCommandPool");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_command_pool, "vkDestroyCommandPool");
        UI_GPU_PIPE_LOAD_DEVICE_FN(allocate_command_buffers, "vkAllocateCommandBuffers");
        UI_GPU_PIPE_LOAD_DEVICE_FN(begin_command_buffer, "vkBeginCommandBuffer");
        UI_GPU_PIPE_LOAD_DEVICE_FN(end_command_buffer, "vkEndCommandBuffer");
        UI_GPU_PIPE_LOAD_DEVICE_FN(cmd_pipeline_barrier, "vkCmdPipelineBarrier");
        UI_GPU_PIPE_LOAD_DEVICE_FN(cmd_begin_render_pass, "vkCmdBeginRenderPass");
        UI_GPU_PIPE_LOAD_DEVICE_FN(cmd_end_render_pass, "vkCmdEndRenderPass");
        UI_GPU_PIPE_LOAD_DEVICE_FN(cmd_copy_image_to_buffer, "vkCmdCopyImageToBuffer");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_buffer, "vkCreateBuffer");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_buffer, "vkDestroyBuffer");
        UI_GPU_PIPE_LOAD_DEVICE_FN(get_buffer_memory_requirements, "vkGetBufferMemoryRequirements");
        UI_GPU_PIPE_LOAD_DEVICE_FN(bind_buffer_memory, "vkBindBufferMemory");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_fence, "vkCreateFence");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_fence, "vkDestroyFence");
        UI_GPU_PIPE_LOAD_DEVICE_FN(queue_submit, "vkQueueSubmit");
        UI_GPU_PIPE_LOAD_DEVICE_FN(wait_for_fences, "vkWaitForFences");
        UI_GPU_PIPE_LOAD_DEVICE_FN(map_memory, "vkMapMemory");
        UI_GPU_PIPE_LOAD_DEVICE_FN(unmap_memory, "vkUnmapMemory");
        UI_GPU_PIPE_LOAD_DEVICE_FN(invalidate_mapped_memory_ranges, "vkInvalidateMappedMemoryRanges");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_shader_module, "vkCreateShaderModule");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_shader_module, "vkDestroyShaderModule");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_pipeline_layout, "vkCreatePipelineLayout");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_pipeline_layout, "vkDestroyPipelineLayout");
        UI_GPU_PIPE_LOAD_DEVICE_FN(create_graphics_pipelines, "vkCreateGraphicsPipelines");
        UI_GPU_PIPE_LOAD_DEVICE_FN(destroy_pipeline, "vkDestroyPipeline");
        UI_GPU_PIPE_LOAD_DEVICE_FN(cmd_bind_pipeline, "vkCmdBindPipeline");
        UI_GPU_PIPE_LOAD_DEVICE_FN(cmd_push_constants, "vkCmdPushConstants");
        UI_GPU_PIPE_LOAD_DEVICE_FN(cmd_draw, "vkCmdDraw");
#undef UI_GPU_PIPE_LOAD_DEVICE_FN
        if (!fn.destroy_device) {
            fn.destroy_device = (PFN_vkDestroyDevice)get_instance_proc(instance, "vkDestroyDevice");
            if (!fn.destroy_device) fn.destroy_device = (PFN_vkDestroyDevice)dlsym(loader, "vkDestroyDevice");
        }
        if (!fn.device_wait_idle) {
            fn.device_wait_idle = (PFN_vkDeviceWaitIdle)get_instance_proc(instance, "vkDeviceWaitIdle");
            if (!fn.device_wait_idle) fn.device_wait_idle = (PFN_vkDeviceWaitIdle)dlsym(loader, "vkDeviceWaitIdle");
        }
        if (!fn.cmd_draw) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_DRAW_FAILED,
                "logical device is missing vkCmdDraw", 0);
            goto cleanup;
        }
        if (!fn.destroy_device || !fn.get_device_queue || !fn.device_wait_idle ||
            !fn.create_image || !fn.destroy_image || !fn.get_image_memory_requirements ||
            !fn.allocate_memory || !fn.free_memory || !fn.bind_image_memory ||
            !fn.create_image_view || !fn.destroy_image_view || !fn.create_render_pass ||
            !fn.destroy_render_pass || !fn.create_framebuffer || !fn.destroy_framebuffer ||
            !fn.create_command_pool || !fn.destroy_command_pool || !fn.allocate_command_buffers ||
            !fn.begin_command_buffer || !fn.end_command_buffer || !fn.cmd_pipeline_barrier ||
            !fn.cmd_begin_render_pass || !fn.cmd_end_render_pass || !fn.cmd_copy_image_to_buffer ||
            !fn.create_buffer || !fn.destroy_buffer || !fn.get_buffer_memory_requirements ||
            !fn.bind_buffer_memory || !fn.create_fence || !fn.destroy_fence ||
            !fn.queue_submit || !fn.wait_for_fences || !fn.map_memory || !fn.unmap_memory ||
            !fn.invalidate_mapped_memory_ranges || !fn.create_shader_module ||
            !fn.destroy_shader_module || !fn.create_pipeline_layout ||
            !fn.destroy_pipeline_layout || !fn.create_graphics_pipelines ||
            !fn.destroy_pipeline || !fn.cmd_bind_pipeline || !fn.cmd_push_constants ||
            !fn.cmd_draw) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_INTERNAL,
                "logical device is missing required device-level entry points", 0);
            goto cleanup;
        }

        fn.get_device_queue(device, graphics_family, 0u, &queue);
        if (!queue) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_QUEUE_FAILED,
                "vkGetDeviceQueue returned no graphics queue", 0);
            goto cleanup;
        }

        /* Shader modules: real embedded SPIR-V, optionally corrupted for the
         * typed-failure test. */
        sm_info.sType = UI_GPU_VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
        sm_info.pNext = NULL;
        sm_info.flags = 0u;
        sm_info.codeSize = (size_t)UI_GPU_FULLSCREEN_VERT_SPV_BYTES;
        sm_info.pCode = ui_gpu_fullscreen_vert_spv;
        if (desc->inject_bad_shader) {
            sm_info.codeSize = 4u;
            sm_info.pCode = &bad_spirv_word;
        }
        result = fn.create_shader_module(device, &sm_info, NULL, &vert_module);
        if (result != UI_GPU_VK_SUCCESS || vert_module == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_SHADER_MODULE_FAILED,
                "vkCreateShaderModule(vertex) rejected the SPIR-V", result);
            goto cleanup;
        }
        if (desc->inject_bad_shader) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_SHADER_INVALID,
                "injected invalid SPIR-V was unexpectedly accepted by the driver", 0);
            goto cleanup;
        }
        sm_info.codeSize = (size_t)UI_GPU_FULLSCREEN_FRAG_SPV_BYTES;
        sm_info.pCode = ui_gpu_fullscreen_frag_spv;
        result = fn.create_shader_module(device, &sm_info, NULL, &frag_module);
        if (result != UI_GPU_VK_SUCCESS || frag_module == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_SHADER_MODULE_FAILED,
                "vkCreateShaderModule(fragment) rejected the SPIR-V", result);
            goto cleanup;
        }

        push_range.stageFlags = UI_GPU_VK_SHADER_STAGE_FRAGMENT_BIT;
        push_range.offset = 0u;
        push_range.size = 16u;
        layout_info.sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
        layout_info.pNext = NULL;
        layout_info.flags = 0u;
        layout_info.setLayoutCount = 0u;
        layout_info.pSetLayouts = NULL;
        layout_info.pushConstantRangeCount = 1u;
        layout_info.pPushConstantRanges = &push_range;
        result = fn.create_pipeline_layout(device, &layout_info, NULL, &pipeline_layout);
        if (result != UI_GPU_VK_SUCCESS || pipeline_layout == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_PIPELINE_LAYOUT_FAILED,
                "vkCreatePipelineLayout failed", result);
            goto cleanup;
        }

        stages[0].sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[0].stage = UI_GPU_VK_SHADER_STAGE_VERTEX_BIT;
        stages[0].module = vert_module;
        stages[0].pName = "main";
        stages[1].sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[1].stage = UI_GPU_VK_SHADER_STAGE_FRAGMENT_BIT;
        stages[1].module = frag_module;
        stages[1].pName = "main";

        vertex_input.sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO;
        vertex_input.pNext = NULL;
        vertex_input.flags = 0u;
        vertex_input.vertexBindingDescriptionCount = 0u;
        vertex_input.pVertexBindingDescriptions = NULL;
        vertex_input.vertexAttributeDescriptionCount = 0u;
        vertex_input.pVertexAttributeDescriptions = NULL;

        input_assembly.sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO;
        input_assembly.pNext = NULL;
        input_assembly.flags = 0u;
        input_assembly.topology = UI_GPU_VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
        input_assembly.primitiveRestartEnable = UI_GPU_VK_FALSE;

        viewport.x = 0.0f;
        viewport.y = 0.0f;
        viewport.width = (float)desc->width;
        viewport.height = (float)desc->height;
        viewport.minDepth = 0.0f;
        viewport.maxDepth = 1.0f;
        scissor.offset.x = 0;
        scissor.offset.y = 0;
        scissor.extent.width = desc->width;
        scissor.extent.height = desc->height;
        viewport_state.sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO;
        viewport_state.pNext = NULL;
        viewport_state.flags = 0u;
        viewport_state.viewportCount = 1u;
        viewport_state.pViewports = &viewport;
        viewport_state.scissorCount = 1u;
        viewport_state.pScissors = &scissor;

        raster_state.sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO;
        raster_state.pNext = NULL;
        raster_state.flags = 0u;
        raster_state.depthClampEnable = UI_GPU_VK_FALSE;
        raster_state.rasterizerDiscardEnable = UI_GPU_VK_FALSE;
        raster_state.polygonMode = UI_GPU_VK_POLYGON_MODE_FILL;
        raster_state.cullMode = UI_GPU_VK_CULL_MODE_NONE;
        raster_state.frontFace = UI_GPU_VK_FRONT_FACE_COUNTER_CLOCKWISE;
        raster_state.depthBiasEnable = UI_GPU_VK_FALSE;
        raster_state.lineWidth = 1.0f;

        multisample_state.sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO;
        multisample_state.pNext = NULL;
        multisample_state.flags = 0u;
        multisample_state.rasterizationSamples = UI_GPU_VK_SAMPLE_COUNT_1_BIT;
        multisample_state.sampleShadingEnable = UI_GPU_VK_FALSE;

        depth_state.sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO;
        depth_state.pNext = NULL;
        depth_state.flags = 0u;
        depth_state.depthTestEnable = UI_GPU_VK_FALSE;
        depth_state.depthWriteEnable = UI_GPU_VK_FALSE;

        blend_attachment.blendEnable = UI_GPU_VK_FALSE;
        blend_attachment.colorWriteMask = UI_GPU_VK_COLOR_COMPONENT_R_BIT |
                                          UI_GPU_VK_COLOR_COMPONENT_G_BIT |
                                          UI_GPU_VK_COLOR_COMPONENT_B_BIT |
                                          UI_GPU_VK_COLOR_COMPONENT_A_BIT;
        blend_state.sType = UI_GPU_VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO;
        blend_state.pNext = NULL;
        blend_state.flags = 0u;
        blend_state.logicOpEnable = UI_GPU_VK_FALSE;
        blend_state.attachmentCount = 1u;
        blend_state.pAttachments = &blend_attachment;

        pipeline_info.sType = UI_GPU_VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO;
        pipeline_info.pNext = NULL;
        pipeline_info.flags = 0u;
        pipeline_info.stageCount = 2u;
        pipeline_info.pStages = stages;
        pipeline_info.pVertexInputState = &vertex_input;
        pipeline_info.pInputAssemblyState = &input_assembly;
        pipeline_info.pTessellationState = NULL;
        pipeline_info.pViewportState = &viewport_state;
        pipeline_info.pRasterizationState = &raster_state;
        pipeline_info.pMultisampleState = &multisample_state;
        pipeline_info.pDepthStencilState = &depth_state;
        pipeline_info.pColorBlendState = &blend_state;
        pipeline_info.pDynamicState = NULL;
        pipeline_info.layout = pipeline_layout;
        pipeline_info.subpass = 0u;
        pipeline_info.basePipelineHandle = NULL;
        pipeline_info.basePipelineIndex = -1;

        image_info.sType = UI_GPU_VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
        image_info.pNext = NULL;
        image_info.flags = 0u;
        image_info.imageType = UI_GPU_VK_IMAGE_TYPE_2D;
        image_info.format = image_format;
        image_info.extent.width = desc->width;
        image_info.extent.height = desc->height;
        image_info.extent.depth = 1u;
        image_info.mipLevels = 1u;
        image_info.arrayLayers = 1u;
        image_info.samples = UI_GPU_VK_SAMPLE_COUNT_1_BIT;
        image_info.tiling = UI_GPU_VK_IMAGE_TILING_OPTIMAL;
        image_info.usage = UI_GPU_VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT |
                           UI_GPU_VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
        image_info.sharingMode = UI_GPU_VK_SHARING_MODE_EXCLUSIVE;
        image_info.queueFamilyIndexCount = 0u;
        image_info.pQueueFamilyIndices = NULL;
        image_info.initialLayout = UI_GPU_VK_IMAGE_LAYOUT_UNDEFINED;
        result = fn.create_image(device, &image_info, NULL, &image);
        if (result != UI_GPU_VK_SUCCESS || image == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_IMAGE_FAILED, "vkCreateImage failed", result);
            goto cleanup;
        }
        fn.get_image_memory_requirements(device, image, &image_req);
        alloc_info.sType = UI_GPU_VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
        alloc_info.pNext = NULL;
        alloc_info.allocationSize = image_req.size;
        {
            int32_t type = ui_gpu_pipe_memory_type(&chosen_memory, image_req.memoryTypeBits,
                                                   UI_GPU_VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
            if (type < 0) {
                saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_MEMORY_FAILED,
                    "no DEVICE_LOCAL memory type satisfies the image requirements", 0);
                goto cleanup;
            }
            alloc_info.memoryTypeIndex = (uint32_t)type;
            out->memory_type_index = (uint32_t)type;
        }
        result = fn.allocate_memory(device, &alloc_info, NULL, &image_memory);
        if (result != UI_GPU_VK_SUCCESS || image_memory == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_MEMORY_FAILED, "vkAllocateMemory(image) failed", result);
            goto cleanup;
        }
        result = fn.bind_image_memory(device, image, image_memory, 0u);
        if (result != UI_GPU_VK_SUCCESS) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_MEMORY_FAILED, "vkBindImageMemory failed", result);
            goto cleanup;
        }

        view_info.sType = UI_GPU_VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
        view_info.pNext = NULL;
        view_info.flags = 0u;
        view_info.image = image;
        view_info.viewType = UI_GPU_VK_IMAGE_VIEW_TYPE_2D;
        view_info.format = image_format;
        view_info.components.r = UI_GPU_VK_COMPONENT_SWIZZLE_IDENTITY;
        view_info.components.g = UI_GPU_VK_COMPONENT_SWIZZLE_IDENTITY;
        view_info.components.b = UI_GPU_VK_COMPONENT_SWIZZLE_IDENTITY;
        view_info.components.a = UI_GPU_VK_COMPONENT_SWIZZLE_IDENTITY;
        view_info.subresourceRange.aspectMask = UI_GPU_VK_IMAGE_ASPECT_COLOR_BIT;
        view_info.subresourceRange.baseMipLevel = 0u;
        view_info.subresourceRange.levelCount = 1u;
        view_info.subresourceRange.baseArrayLayer = 0u;
        view_info.subresourceRange.layerCount = 1u;
        result = fn.create_image_view(device, &view_info, NULL, &view);
        if (result != UI_GPU_VK_SUCCESS || view == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_IMAGE_FAILED, "vkCreateImageView failed", result);
            goto cleanup;
        }

        attachment.flags = 0u;
        attachment.format = image_format;
        attachment.samples = UI_GPU_VK_SAMPLE_COUNT_1_BIT;
        attachment.loadOp = UI_GPU_VK_ATTACHMENT_LOAD_OP_CLEAR;
        attachment.storeOp = UI_GPU_VK_ATTACHMENT_STORE_OP_STORE;
        attachment.stencilLoadOp = UI_GPU_VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        attachment.stencilStoreOp = UI_GPU_VK_ATTACHMENT_STORE_OP_DONT_CARE;
        attachment.initialLayout = UI_GPU_VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        attachment.finalLayout = UI_GPU_VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        color_ref.attachment = 0u;
        color_ref.layout = UI_GPU_VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        subpass.flags = 0u;
        subpass.pipelineBindPoint = UI_GPU_VK_PIPELINE_BIND_POINT_GRAPHICS;
        subpass.inputAttachmentCount = 0u;
        subpass.pInputAttachments = NULL;
        subpass.colorAttachmentCount = 1u;
        subpass.pColorAttachments = &color_ref;
        subpass.pResolveAttachments = NULL;
        subpass.pDepthStencilAttachment = NULL;
        subpass.preserveAttachmentCount = 0u;
        subpass.pPreserveAttachments = NULL;
        dependency.srcSubpass = UI_GPU_VK_SUBPASS_EXTERNAL;
        dependency.dstSubpass = 0u;
        dependency.srcStageMask = UI_GPU_VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT;
        dependency.dstStageMask = UI_GPU_VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        dependency.srcAccessMask = 0u;
        dependency.dstAccessMask = UI_GPU_VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
        dependency.dependencyFlags = UI_GPU_VK_DEPENDENCY_BY_REGION_BIT;
        pass_info.sType = UI_GPU_VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO;
        pass_info.pNext = NULL;
        pass_info.flags = 0u;
        pass_info.attachmentCount = 1u;
        pass_info.pAttachments = &attachment;
        pass_info.subpassCount = 1u;
        pass_info.pSubpasses = &subpass;
        pass_info.dependencyCount = 1u;
        pass_info.pDependencies = &dependency;
        result = fn.create_render_pass(device, &pass_info, NULL, &render_pass);
        if (result != UI_GPU_VK_SUCCESS || render_pass == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_RENDER_PASS_FAILED, "vkCreateRenderPass failed", result);
            goto cleanup;
        }

        pipeline_info.renderPass = render_pass;
        result = fn.create_graphics_pipelines(device, NULL, 1u, &pipeline_info, NULL, &pipeline);
        if (result != UI_GPU_VK_SUCCESS || pipeline == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_PIPELINE_FAILED,
                "vkCreateGraphicsPipelines failed", result);
            goto cleanup;
        }

        fb_info.sType = UI_GPU_VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO;
        fb_info.pNext = NULL;
        fb_info.flags = 0u;
        fb_info.renderPass = render_pass;
        fb_info.attachmentCount = 1u;
        fb_info.pAttachments = &view;
        fb_info.width = desc->width;
        fb_info.height = desc->height;
        fb_info.layers = 1u;
        result = fn.create_framebuffer(device, &fb_info, NULL, &framebuffer);
        if (result != UI_GPU_VK_SUCCESS || framebuffer == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_FRAMEBUFFER_FAILED, "vkCreateFramebuffer failed", result);
            goto cleanup;
        }

        pool_info.sType = UI_GPU_VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
        pool_info.pNext = NULL;
        pool_info.flags = UI_GPU_VK_COMMAND_POOL_CREATE_TRANSIENT_BIT;
        pool_info.queueFamilyIndex = graphics_family;
        result = fn.create_command_pool(device, &pool_info, NULL, &pool);
        if (result != UI_GPU_VK_SUCCESS || pool == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_COMMAND_FAILED, "vkCreateCommandPool failed", result);
            goto cleanup;
        }
        cmd_alloc.sType = UI_GPU_VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
        cmd_alloc.pNext = NULL;
        cmd_alloc.commandPool = pool;
        cmd_alloc.level = UI_GPU_VK_COMMAND_BUFFER_LEVEL_PRIMARY;
        cmd_alloc.commandBufferCount = 1u;
        result = fn.allocate_command_buffers(device, &cmd_alloc, &cmd);
        if (result != UI_GPU_VK_SUCCESS || cmd == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_COMMAND_FAILED,
                "vkAllocateCommandBuffers failed", result);
            goto cleanup;
        }

        buffer_info.sType = UI_GPU_VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
        buffer_info.pNext = NULL;
        buffer_info.flags = 0u;
        buffer_info.size = out->bytes_required;
        buffer_info.usage = UI_GPU_VK_BUFFER_USAGE_TRANSFER_DST_BIT;
        buffer_info.sharingMode = UI_GPU_VK_SHARING_MODE_EXCLUSIVE;
        buffer_info.queueFamilyIndexCount = 0u;
        buffer_info.pQueueFamilyIndices = NULL;
        result = fn.create_buffer(device, &buffer_info, NULL, &readback_buffer);
        if (result != UI_GPU_VK_SUCCESS || readback_buffer == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_MEMORY_FAILED,
                "vkCreateBuffer(readback) failed", result);
            goto cleanup;
        }
        fn.get_buffer_memory_requirements(device, readback_buffer, &buffer_req);
        memset(&alloc_info, 0, sizeof(alloc_info));
        alloc_info.sType = UI_GPU_VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
        alloc_info.pNext = NULL;
        alloc_info.allocationSize = buffer_req.size;
        {
            int32_t type = ui_gpu_pipe_memory_type(&chosen_memory, buffer_req.memoryTypeBits,
                                                   UI_GPU_VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                                   UI_GPU_VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
            if (type < 0) {
                type = ui_gpu_pipe_memory_type(&chosen_memory, buffer_req.memoryTypeBits,
                                              UI_GPU_VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
            }
            if (type < 0) {
                saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_MEMORY_FAILED,
                    "no HOST_VISIBLE memory type satisfies the readback buffer requirements", 0);
                goto cleanup;
            }
            alloc_info.memoryTypeIndex = (uint32_t)type;
        }
        result = fn.allocate_memory(device, &alloc_info, NULL, &readback_memory);
        if (result != UI_GPU_VK_SUCCESS || readback_memory == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_MEMORY_FAILED,
                "vkAllocateMemory(readback) failed", result);
            goto cleanup;
        }
        result = fn.bind_buffer_memory(device, readback_buffer, readback_memory, 0u);
        if (result != UI_GPU_VK_SUCCESS) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_MEMORY_FAILED,
                "vkBindBufferMemory failed", result);
            goto cleanup;
        }

        begin_info.sType = UI_GPU_VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
        begin_info.pNext = NULL;
        begin_info.flags = UI_GPU_VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        begin_info.pInheritanceInfo = NULL;
        result = fn.begin_command_buffer(cmd, &begin_info);
        if (result != UI_GPU_VK_SUCCESS) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_COMMAND_FAILED,
                "vkBeginCommandBuffer failed", result);
            goto cleanup;
        }
        ui_gpu_pipe_image_barrier(cmd, &fn, image,
                                  UI_GPU_VK_IMAGE_LAYOUT_UNDEFINED,
                                  UI_GPU_VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                                  UI_GPU_VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                                  UI_GPU_VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                                  0u,
                                  UI_GPU_VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT);

        clear_value.color.float32[0] = desc->clear_r;
        clear_value.color.float32[1] = desc->clear_g;
        clear_value.color.float32[2] = desc->clear_b;
        clear_value.color.float32[3] = desc->clear_a;
        pass_begin.sType = UI_GPU_VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO;
        pass_begin.pNext = NULL;
        pass_begin.renderPass = render_pass;
        pass_begin.framebuffer = framebuffer;
        pass_begin.renderArea.offset.x = 0;
        pass_begin.renderArea.offset.y = 0;
        pass_begin.renderArea.extent.width = desc->width;
        pass_begin.renderArea.extent.height = desc->height;
        pass_begin.clearValueCount = 1u;
        pass_begin.pClearValues = &clear_value;
        fn.cmd_begin_render_pass(cmd, &pass_begin, UI_GPU_VK_SUBPASS_CONTENTS_INLINE);
        fn.cmd_bind_pipeline(cmd, UI_GPU_VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline);
        tint[0] = desc->tint_r;
        tint[1] = desc->tint_g;
        tint[2] = desc->tint_b;
        tint[3] = desc->tint_a;
        fn.cmd_push_constants(cmd, pipeline_layout, UI_GPU_VK_SHADER_STAGE_FRAGMENT_BIT,
                              0u, 16u, tint);
        fn.cmd_draw(cmd, 3u, 1u, 0u, 0u);
        out->draw_calls = 1u;
        out->vertices_per_draw = 3u;
        fn.cmd_end_render_pass(cmd);

        ui_gpu_pipe_image_barrier(cmd, &fn, image,
                                  UI_GPU_VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                                  UI_GPU_VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                  UI_GPU_VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                                  UI_GPU_VK_PIPELINE_STAGE_TRANSFER_BIT,
                                  UI_GPU_VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
                                  UI_GPU_VK_ACCESS_TRANSFER_READ_BIT);
        {
            VkBufferImageCopy region;
            memset(&region, 0, sizeof(region));
            region.bufferOffset = 0u;
            region.bufferRowLength = 0u;
            region.bufferImageHeight = 0u;
            region.imageSubresource.aspectMask = UI_GPU_VK_IMAGE_ASPECT_COLOR_BIT;
            region.imageSubresource.mipLevel = 0u;
            region.imageSubresource.baseArrayLayer = 0u;
            region.imageSubresource.layerCount = 1u;
            region.imageOffset.x = 0;
            region.imageOffset.y = 0;
            region.imageOffset.z = 0;
            region.imageExtent.width = desc->width;
            region.imageExtent.height = desc->height;
            region.imageExtent.depth = 1u;
            fn.cmd_copy_image_to_buffer(cmd, image,
                                        UI_GPU_VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                        readback_buffer, 1u, &region);
        }
        result = fn.end_command_buffer(cmd);
        if (result != UI_GPU_VK_SUCCESS) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_COMMAND_FAILED,
                "vkEndCommandBuffer failed", result);
            goto cleanup;
        }

        fence_info.sType = UI_GPU_VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
        fence_info.pNext = NULL;
        fence_info.flags = 0u;
        result = fn.create_fence(device, &fence_info, NULL, &fence);
        if (result != UI_GPU_VK_SUCCESS || fence == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_FENCE_FAILED, "vkCreateFence failed", result);
            goto cleanup;
        }

        out->init_micros = ui_gpu_pipe_now_micros() - t_start;
        t_mark = ui_gpu_pipe_now_micros();
        submit.sType = UI_GPU_VK_STRUCTURE_TYPE_SUBMIT_INFO;
        submit.pNext = NULL;
        submit.waitSemaphoreCount = 0u;
        submit.pWaitSemaphores = NULL;
        submit.pWaitDstStageMask = NULL;
        submit.commandBufferCount = 1u;
        submit.pCommandBuffers = &cmd;
        submit.signalSemaphoreCount = 0u;
        submit.pSignalSemaphores = NULL;
        result = fn.queue_submit(queue, 1u, &submit, fence);
        if (result != UI_GPU_VK_SUCCESS) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_SUBMIT_FAILED, "vkQueueSubmit failed", result);
            goto cleanup;
        }
        result = fn.wait_for_fences(device, 1u, &fence, UI_GPU_VK_TRUE, UI_GPU_PIPE_FENCE_TIMEOUT_NS);
        if (result != UI_GPU_VK_SUCCESS) {
            (void)fn.device_wait_idle(device);
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_FENCE_FAILED,
                "vkWaitForFences failed or timed out (5s)", result);
            goto cleanup;
        }
        out->draw_micros = ui_gpu_pipe_now_micros() - t_mark;

        t_mark = ui_gpu_pipe_now_micros();
        result = fn.map_memory(device, readback_memory, 0u, UI_GPU_VK_WHOLE_SIZE, 0u, &mapped);
        if (result != UI_GPU_VK_SUCCESS || mapped == NULL) {
            saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_READBACK_FAILED,
                "vkMapMemory(readback) failed", result);
            goto cleanup;
        }
        mapped_ok = 1;
        {
            VkMappedMemoryRange range;
            memset(&range, 0, sizeof(range));
            range.sType = UI_GPU_VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE;
            range.pNext = NULL;
            range.memory = readback_memory;
            range.offset = 0u;
            range.size = UI_GPU_VK_WHOLE_SIZE;
            result = fn.invalidate_mapped_memory_ranges(device, 1u, &range);
            if (result != UI_GPU_VK_SUCCESS) {
                saved_status = ui_gpu_pipe_fail(out, UI_GPU_PIPE_READBACK_FAILED,
                    "vkInvalidateMappedMemoryRanges failed", result);
                goto cleanup;
            }
        }
        {
            const uint8_t *src = (const uint8_t *)mapped;
            uint32_t count = desc->width * desc->height;
            uint32_t j;
            if (image_format == UI_GPU_VK_FORMAT_B8G8R8A8_UNORM) {
                for (j = 0u; j < count; j++) {
                    pixels[j * 4u + 0u] = src[j * 4u + 2u];
                    pixels[j * 4u + 1u] = src[j * 4u + 1u];
                    pixels[j * 4u + 2u] = src[j * 4u + 0u];
                    pixels[j * 4u + 3u] = src[j * 4u + 3u];
                }
            } else {
                memcpy(pixels, src, (size_t)out->bytes_required);
            }
        }
        fn.unmap_memory(device, readback_memory);
        mapped_ok = 0;
        out->readback_micros = ui_gpu_pipe_now_micros() - t_mark;

        out->status = UI_GPU_PIPE_OK;
        out->width = desc->width;
        out->height = desc->height;
        out->image_format = image_format;
        out->readback_format = UI_GPU_PIPE_READBACK_RGBA8;
        out->message[0] = '\0';
        out->total_micros = ui_gpu_pipe_now_micros() - t_start;
        saved_status = UI_GPU_PIPE_OK;

cleanup:
        if (mapped_ok && mapped && device && fn.unmap_memory) {
            fn.unmap_memory(device, readback_memory);
            mapped_ok = 0;
        }
        if (device && fn.device_wait_idle) (void)fn.device_wait_idle(device);
        if (device && fn.destroy_pipeline && pipeline) fn.destroy_pipeline(device, pipeline, NULL);
        if (device && fn.destroy_pipeline_layout && pipeline_layout) fn.destroy_pipeline_layout(device, pipeline_layout, NULL);
        if (device && fn.destroy_shader_module && frag_module) fn.destroy_shader_module(device, frag_module, NULL);
        if (device && fn.destroy_shader_module && vert_module) fn.destroy_shader_module(device, vert_module, NULL);
        if (device && fn.destroy_fence && fence) fn.destroy_fence(device, fence, NULL);
        if (device && fn.destroy_command_pool && pool) fn.destroy_command_pool(device, pool, NULL);
        if (device && fn.destroy_buffer && readback_buffer) fn.destroy_buffer(device, readback_buffer, NULL);
        if (device && fn.free_memory && readback_memory) fn.free_memory(device, readback_memory, NULL);
        if (device && fn.destroy_framebuffer && framebuffer) fn.destroy_framebuffer(device, framebuffer, NULL);
        if (device && fn.destroy_image_view && view) fn.destroy_image_view(device, view, NULL);
        if (device && fn.destroy_render_pass && render_pass) fn.destroy_render_pass(device, render_pass, NULL);
        if (device && fn.destroy_image && image) fn.destroy_image(device, image, NULL);
        if (device && fn.free_memory && image_memory) fn.free_memory(device, image_memory, NULL);
        if (device && fn.destroy_device) fn.destroy_device(device, NULL);
        if (instance && destroy_instance) destroy_instance(instance, NULL);
        if (loader) dlclose(loader);
        if (saved_status != UI_GPU_PIPE_OK) {
            out->total_micros = ui_gpu_pipe_now_micros() - t_start;
            return saved_status;
        }
        return UI_GPU_PIPE_OK;
    }
#endif
}

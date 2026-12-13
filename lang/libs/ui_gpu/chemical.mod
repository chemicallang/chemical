library ui_gpu

source "src"

link c "src/vulkan_probe.c"
link c "src/vulkan_offscreen.c"
link c "src/vulkan_pipeline.c"
link c "src/vulkan_texture.c"
link c "src/vulkan_rect.c"
link c "src/vulkan_glyph.c"
link c "src/vulkan_image.c"
link c "src/vulkan_swapchain.c"
link c "src/vulkan_window.c"
link "dl" if linux or freebsd

import std
import ui

library ui_gpu

source "src"

link c "src/vulkan_probe.c"
link "dl" if linux or freebsd

import std
import ui

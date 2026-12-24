library ui_gpu

source "src"
source "win" if windows

link "dl" if linux or freebsd
// Win32 hidden-window WSI fallback for the headless swapchain path.
link "user32" if windows

import cstd
import std
import ui
import window if windows

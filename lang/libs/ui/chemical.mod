library ui

source "src"

link c "src/raster_simd.c"
link c "src/shaping_ext.c"

import std
import font
import image
import path

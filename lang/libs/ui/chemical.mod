library ui

source "src"

link c "src/raster_simd.c"
link c "src/image_simd.c"
link c "src/shaping_ext.c"
link "m" if linux or freebsd

import std
import core
import font
import image
import fs
import path

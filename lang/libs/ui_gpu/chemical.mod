library ui_gpu

source "src"

link "dl" if linux or freebsd

import std
import ui

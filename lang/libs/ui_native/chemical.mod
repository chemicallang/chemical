library ui_native

source "src"

import cstd
import std
import fs
import path
import environment
import ui
import ui_debug
import ui_gpu
import window

link ":libcairo.so.2" if linux
link ":libnotify.so.4" if linux
link ":libatk-1.0.so.0" if linux

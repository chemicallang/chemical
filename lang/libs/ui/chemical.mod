library ui

source "src"
source "win" if windows
source "posix" if !windows

link "m" if linux or freebsd

import std
import core
import font
import image
import fs
import path

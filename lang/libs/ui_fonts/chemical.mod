library ui_fonts

source "src"
source "win" if windows
source "posix" if !windows

// Windows registry font enumeration.
link "advapi32" if windows

import std
import fs
import path
import environment
import font
import ui
import crypto
import encoding

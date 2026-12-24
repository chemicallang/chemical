library diagnostics

source "src"

// Real POSIX signal handlers on Linux, real SEH unhandled-exception filter on
// Windows. Other hosts get a typed Unsupported instead of a partial or fake
// handler.
source "posix/crash_linux.ch" if linux
source "windows/crash_windows.ch" if windows
source "unsupported/crash.ch" if !linux && !windows

import cstd
import std
import fs
import path
import datetime

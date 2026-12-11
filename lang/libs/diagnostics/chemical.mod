library diagnostics

source "src"

// Real POSIX signal handlers on Linux. Other hosts get a typed Unsupported
// instead of a partial or fake handler.
source "posix/crash_linux.ch" if linux
source "unsupported/crash.ch" if !linux

import cstd
import std
import fs
import path
import datetime

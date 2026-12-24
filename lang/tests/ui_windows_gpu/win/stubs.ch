// Test-only Windows link compatibility stubs.
//
// lang/libs/ui/src/shaping_ext.ch (owned by the UI text/shaper work, not the
// GPU track) declares and calls POSIX dlopen/dlsym/dlclose unconditionally, so
// every Windows executable that imports ui fails to link even when it never
// touches shaping. These stubs resolve those symbols and fail closed (null
// handle/symbol) without providing any dynamic loading. Remove once
// ui/shaping_ext.ch is guarded for Windows.
@export @no_mangle
public unsafe func dlopen(filename : *char, flag : i32) : *mut void {
    return null
}

@export @no_mangle
public unsafe func dlsym(handle : *mut void, symbol : *char) : *mut void {
    return null
}

@export @no_mangle
public unsafe func dlclose(handle : *mut void) : i32 {
    return -1i32
}

// POSIX dynamic loader for the optional HarfBuzz/FriBidi runtime libraries.
// RTLD_LAZY = 0x1. The C bridge loaded both optional libraries with RTLD_LAZY
// and kept the handles open for the process lifetime.
const SHAPING_RTLD_LAZY : i32 = 1

@extern @no_mangle
unsafe func dlopen(filename : *char, flag : i32) : *mut void

@extern @no_mangle
unsafe func dlsym(handle : *mut void, symbol : *char) : *mut void

@extern @no_mangle
unsafe func dlclose(handle : *mut void) : i32

func dyn_open(name : *char) : *mut void { return unsafe(dlopen(name, SHAPING_RTLD_LAZY)) }
func dyn_sym(module : *mut void, name : *char) : *mut void { return unsafe(dlsym(module, name)) }
func dyn_close(module : *mut void) : i32 { return unsafe(dlclose(module)) }

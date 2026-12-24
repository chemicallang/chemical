// Win32 dynamic loader for the optional HarfBuzz/FriBidi runtime DLLs.
// Pure Chemical: kernel32 is imported directly, no C shim.
func dyn_open(name : *char) : *mut void { return unsafe(LoadLibraryA(name)) }
func dyn_sym(module : *mut void, name : *char) : *mut void { return unsafe(GetProcAddress(module, name)) }
func dyn_close(module : *mut void) : i32 { return unsafe(FreeLibrary(module)) as i32 }

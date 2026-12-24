// Shared Win32 kernel32 dynamic-loader bindings used by Windows-only ui code.
@extern @stdcall @dllimport func LoadLibraryA(name : *char) : *mut void
@extern @stdcall @dllimport func GetProcAddress(module : *mut void, name : *char) : *mut void
@extern @stdcall @dllimport func FreeLibrary(module : *mut void) : int

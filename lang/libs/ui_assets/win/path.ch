// Windows executable-path lookup for P8.2a asset resolution.
// Uses GetModuleFileNameW so quoted/spaced command lines and unrelated CWDs
// resolve the true executable directory; UTF-16 is converted to owned UTF-8.
public namespace ui_assets {

using std::Option;
using std::string;

@extern @stdcall @dllimport unsafe func GetModuleFileNameW(hModule : *mut void, lpFilename : *mut u16, nSize : u32) : u32
@extern @stdcall @dllimport unsafe func WideCharToMultiByte(codePage : u32, flags : u32, wide : *u16, cchWide : i32, multi : *mut char, cbMulti : i32, defaultChar : *char, usedDefault : *mut i32) : i32

func win_exe_path() : Option<string> {
    var wbuf : [4096]u16
    var n : u32 = 0u32
    unsafe { n = GetModuleFileNameW(null, &raw mut wbuf[0], 4096u32) }
    if(n == 0u32 || n >= 4096u32) { return Option.None<string>() }
    var out = string()
    unsafe {
        var needed = WideCharToMultiByte(65001u32, 0u32, &raw mut wbuf[0], n as i32,
                                         null, 0, null, null)
        if(needed <= 0) { return Option.None<string>() }
        out.resize(needed as size_t)
        var got = WideCharToMultiByte(65001u32, 0u32, &raw mut wbuf[0], n as i32,
                                      out.mutable_data(), needed, null, null)
        if(got <= 0) { return Option.None<string>() }
        out.resize(got as size_t)
    }
    return Option.Some<string>(out)
}

} // namespace ui_assets

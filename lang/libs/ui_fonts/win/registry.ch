// Windows registry font enumeration: HKLM/HKCU
// SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts. Values hold the font
// file name (relative to %WINDIR%\Fonts) or a full path. We only use it as an
// additive scan source after the standard directories; failures are ignored.
@extern @stdcall @dllimport func RegOpenKeyExA(hKey : *mut void, sub_key : *char, options : ulong, sam : ulong, out_key : *mut *mut void) : i32
@extern @stdcall @dllimport func RegEnumValueA(hKey : *mut void, index : u32, value_name : *mut char, value_name_len : *mut u32, reserved : *mut u32, value_type : *mut u32, data : *mut u8, data_len : *mut u32) : i32
@extern @stdcall @dllimport func RegCloseKey(hKey : *mut void) : i32

public namespace ui_fonts {

func windows_font_registry_scan(provider : *mut FontProvider) {
    unsafe {
        if(provider == null) { return }
        var fonts_dir = path::PathBuf.from("C:/Windows/Fonts")
        var windir = environment::get("WINDIR")
        if(windir.is_none()) { windir = environment::get("SystemRoot") }
        if(windir.is_some()) {
            switch(windir) { Some(v) => { if(v.size() > 0u) { fonts_dir = path::PathBuf.from(v.to_view()).join(&path::PathBuf.from("Fonts").as_path()) } } None() => { } }
        }
        var hklm : *mut void = 0x80000002u64 as *mut void
        var hkcu : *mut void = 0x80000001u64 as *mut void
        var key_path = "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Fonts\0"
        windows_scan_reg_key(provider, hklm, key_path, &fonts_dir)
        windows_scan_reg_key(provider, hkcu, key_path, &fonts_dir)
    }
}

func windows_scan_reg_key(provider : *mut FontProvider, root : *mut void, key_path : *char, fonts_dir : &path::PathBuf) {
    unsafe {
        var key : *mut void = null
        var open_rc = RegOpenKeyExA(root, key_path, 0u32, 0x00020019u32, &raw mut key)
        if(open_rc != 0i32 || key == null) { return }
        var name_buf : [512]char
        var data_buf : [2048]u8
        var idx : u32 = 0u32
        while(idx < 4096u32) {
            var name_len : u32 = 512u32
            var data_len : u32 = 2048u32
            var value_type : u32 = 0u32
            var rc = RegEnumValueA(key, idx, &raw mut name_buf[0], &raw mut name_len, null, &raw mut value_type, &raw mut data_buf[0], &raw mut data_len)
            if(rc == 259i32) { break }
            idx = idx + 1u32
            if(rc != 0i32) { continue }
            if(value_type != 1u32 && value_type != 2u32) { continue }
            if(data_len == 0u32) { continue }
            var cap = data_len
            if(cap > 2048u32) { cap = 2048u32 }
            // Data is NUL-terminated (or may fill the buffer without NUL).
            var vlen : size_t = 0u
            while(vlen < cap as size_t && data_buf[vlen] != 0u8) { vlen = vlen + 1u }
            if(vlen == 0u) { continue }
            var raw_view = std::string_view(&raw mut data_buf[0] as *char, vlen)
            var fp = windows_resolve_font_file(raw_view, fonts_dir)
            if(fp.as_view().size() == 0u) { continue }
            if(!fs::is_file(&fp.as_path())) { continue }
            scan_font_file(provider, fp.as_view(), fp.as_path())
        }
        var _ = RegCloseKey(key)
    }
}

func windows_resolve_font_file(raw_view : std::string_view, fonts_dir : &path::PathBuf) : path::PathBuf {
    unsafe {
    var absolute = false
    if(raw_view.size() >= 2u) {
        var c0 = raw_view.get(0u)
        if(c0.is_some()) {
            var ch : u8 = 0u8
            switch(c0) { Some(v) => { ch = v as u8 } None() => { } }
            if(ch == '\\' as u8 || ch == '/' as u8) { absolute = true }
        }
    }
    var i : size_t = 0u
    while(i < raw_view.size()) {
        var c = raw_view.get(i)
        if(c.is_some()) {
            var ch : u8 = 0u8
            switch(c) { Some(v) => { ch = v as u8 } None() => { } }
            if(ch == ':' as u8) { absolute = true; break }
        }
        i = i + 1u
    }
    if(absolute) { return path::PathBuf.from(raw_view) }
    return fonts_dir.join(&path::PathBuf.from(raw_view).as_path())
    }
}

} // namespace ui_fonts

// Minimal Win32 hidden-window support for the headless swapchain primitive.
//
// Desktop Windows Vulkan ICDs do not expose VK_EXT_headless_surface, so the
// headless swapchain path uses a real, never-shown Win32 popup window and the
// standard VK_KHR_win32_surface extension. This file is pure Chemical and
// reuses the existing Win32 declarations from the window library (imported
// only on Windows) so C symbol declarations never collide when a consumer
// imports both window and ui_gpu.
public namespace ui_gpu {

const WIN32_WS_POPUP : DWORD = 0x80000000 as DWORD

func win32_headless_wndproc(hwnd : window::HWND, msg : UINT, wp : WPARAM, lp : LPARAM) : LRESULT {
    unsafe { return window::DefWindowProcW(hwnd, msg, wp, lp) }
}

func win32_widen_ascii(src : *char, dst : *mut ushort, cap : u32) {
    var i : u32 = 0u32
    if(cap == 0u32) { return }
    while(i + 1u32 < cap) {
        var c = unsafe(src[i])
        if(c == '\0') { break }
        unsafe { dst[i] = c as ushort }
        i = i + 1u32
    }
    unsafe { dst[i] = 0u16 }
}

// Create a hidden WS_POPUP window whose client area is exactly width x height.
// Returns the HWND, or null on failure; the class stays registered for the
// process lifetime (subsequent calls ignore CLASS_ALREADY_EXISTS).
public func win32_headless_create(width : u32, height : u32) : *mut void {
    unsafe {
        var hinst = window::GetModuleHandleW(null)
        if(hinst == null) { return null }
        var cname = zeroed<[64]ushort>()
        var title = zeroed<[64]ushort>()
        win32_widen_ascii("chemical_gpu_headless_surface\0" as *char, &raw mut cname[0], 64u32)
        win32_widen_ascii("chemical-gpu-headless\0" as *char, &raw mut title[0], 64u32)
        var wc = zeroed<window::WNDCLASSEXW>()
        wc.cbSize = sizeof(window::WNDCLASSEXW) as UINT
        wc.style = 0u32
        wc.lpfnWndProc = win32_headless_wndproc as window::WNDPROC
        wc.hInstance = hinst
        wc.lpszClassName = &raw mut cname[0]
        var atom = window::RegisterClassExW(&raw mut wc)
        if(atom == 0u16) {
            // Class may already exist from an earlier swapchain_present call.
            // CreateWindowExW reports the real failure if it does not.
        }
        var hwnd = window::CreateWindowExW(0u32 as DWORD, &raw mut cname[0], &raw mut title[0],
                                           WIN32_WS_POPUP,
                                           0, 0, width as int, height as int,
                                           null, null, hinst, null)
        return hwnd as *mut void
    }
}

public unsafe func win32_headless_destroy(hwnd : *mut void) {
    if(hwnd == null) { return }
    unsafe { var _ = window::DestroyWindow(hwnd as window::HWND) }
}

} // namespace ui_gpu

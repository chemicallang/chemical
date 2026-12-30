// Regression: the Win32 window procedure keeps a stable heap context instead
// of dereferencing the caller's relocatable NativeWindow pointer on every
// message. Moving the NativeWindow after creation must not break resize/event
// callbacks or constraints/cursor state captured at create time.
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

public namespace win32_window_ctx_tests {

@thread_local @never_destructed var g_ctx_marker : i32 = 0i32
@thread_local @never_destructed var g_ctx_resized : u32 = 0u32
@thread_local @never_destructed var g_ctx_rw : int = 0
@thread_local @never_destructed var g_ctx_rh : int = 0
@thread_local @never_destructed var g_ctx_chars : u32 = 0u32
@thread_local @never_destructed var g_ctx_char_key : int = 0
@thread_local @never_destructed var g_ctx_user_ok : bool = false

func ctx_marker_ptr() : *mut void { unsafe { return &raw mut g_ctx_marker as *mut void } }

func ctx_on_resize(data : *mut void, width : int, height : int) {
    unsafe {
        if(data == ctx_marker_ptr()) {
            g_ctx_user_ok = true
            g_ctx_resized = g_ctx_resized + 1u32
            g_ctx_rw = width
            g_ctx_rh = height
        }
    }
}

func ctx_on_event(data : *mut void, ev : *mut window::Event) {
    unsafe {
        if(data == ctx_marker_ptr() && ev != null && ev[0].kind == window::EVENT_CHAR) {
            g_ctx_chars = g_ctx_chars + 1u32
            g_ctx_char_key = ev[0].key
        }
    }
}

public func run() : bool {
    unsafe {
        g_ctx_resized = 0u32
        g_ctx_rw = 0
        g_ctx_rh = 0
        g_ctx_chars = 0u32
        g_ctx_char_key = 0
        g_ctx_user_ok = false
        var src = window::NativeWindow.make()
        src.user_data = ctx_marker_ptr()
        src.resize_cb = ctx_on_resize
        src.event_cb = ctx_on_event
        src.min_w = 200
        src.min_h = 120
        src.max_w = 640
        src.max_h = 480
        src.cursor = window::CURSOR_HAND
        var cr = window::raw::window_create(&raw mut src)
        if(cr is Result.Err) { printf("ui_win32 window-ctx FAIL create\n"); return false }
        var hwnd = src.hwnd
        if(hwnd == null) { printf("ui_win32 window-ctx FAIL hwnd\n"); return false }

        // Simulate moving NativeWindow to a new address after creation.
        var dst = new window::NativeWindow
        if(dst == null) { window::raw::window_destroy(&raw mut src); printf("ui_win32 window-ctx FAIL alloc\n"); return false }
        memset(dst as *mut void, 0, sizeof(window::NativeWindow))
        memcpy(dst as *mut void, &raw mut src as *mut void, sizeof(window::NativeWindow))
        memset(&raw mut src as *mut void, 0, sizeof(window::NativeWindow))

        var lp = ((123i64) << 16) | 321i64
        var _s = window::SendMessageW(hwnd, window::WM_SIZE, 0 as WPARAM, lp as LPARAM)
        if(!g_ctx_user_ok || g_ctx_resized != 1u32 || g_ctx_rw != 321 || g_ctx_rh != 123) {
            window::raw::window_destroy(dst)
            delete dst
            printf("ui_win32 window-ctx FAIL resize\n")
            return false
        }

        var mmi = zeroed<window::MINMAXINFO>()
        var _m = window::SendMessageW(hwnd, window::WM_GETMINMAXINFO, 0 as WPARAM, &raw mut mmi as LPARAM)
        var dpi = window::GetDpiForWindow(hwnd) as int
        if(dpi <= 0) { dpi = 96 }
        var min_x = (200 * dpi) / 96
        var max_x = (640 * dpi) / 96
        if(mmi.ptMinTrackSize.x != min_x || mmi.ptMaxSize.x != max_x) {
            window::raw::window_destroy(dst)
            delete dst
            printf("ui_win32 window-ctx FAIL minmax\n")
            return false
        }

        var _c = window::SendMessageW(hwnd, window::WM_CHAR, 90 as WPARAM, 0 as LPARAM)
        if(g_ctx_chars != 1u32 || g_ctx_char_key != 90) {
            window::raw::window_destroy(dst)
            delete dst
            printf("ui_win32 window-ctx FAIL char\n")
            return false
        }

        window::raw::window_destroy(dst)
        delete dst
        printf("ui_win32 window-ctx PASS\n")
        return true
    }
}

}

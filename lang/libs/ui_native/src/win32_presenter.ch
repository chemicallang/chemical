// P3.3 Win32 presenter: owns a top-down 32bpp DIB section (BGRA) and presents
// the shared CPU ColorBuffer through GDI (BitBlt). The host render pipeline is
// platform-neutral; this file only adapts pixels to a real Win32 window.
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace ui_native {

// ===========================================================================
// Win32 GDI declarations and structures
// ===========================================================================

public type Win32HBITMAP = HANDLE

@direct_init
public struct BITMAPINFOHEADER {
    var biSize : u32
    var biWidth : i32
    var biHeight : i32
    var biPlanes : u16
    var biBitCount : u16
    var biCompression : u32
    var biSizeImage : u32
    var biXPelsPerMeter : i32
    var biYPelsPerMeter : i32
    var biClrUsed : u32
    var biClrImportant : u32
}

@direct_init
public struct BITMAPINFO {
    var bmiHeader : BITMAPINFOHEADER
    var bmiColors : [1]u32
}

@direct_init
public struct PAINTSTRUCT {
    var hdc : window::HDC
    var fErase : BOOL
    var rcPaint : window::RECT
    var fRestore : BOOL
    var fIncUpdate : BOOL
    var rgbReserved : [32]u8
}

public comptime const WIN32_BI_RGB : u32 = 0u32
public comptime const WIN32_DIB_RGB_COLORS : u32 = 0u32
public comptime const WIN32_SRCCOPY : u32 = 0x00CC0020u32

public comptime const WIN32_WM_PAINT : UINT = 0x000F as UINT
public comptime const WIN32_WM_ERASEBKGND : UINT = 0x0014 as UINT
public comptime const WIN32_WM_SETFOCUS : UINT = 0x0007 as UINT
public comptime const WIN32_WM_KILLFOCUS : UINT = 0x0008 as UINT
public comptime const WIN32_WM_CHAR : UINT = 0x0102 as UINT
public comptime const WIN32_WM_MOUSEWHEEL : UINT = 0x020A as UINT
public comptime const WIN32_WM_MOUSEHWHEEL : UINT = 0x020E as UINT
public comptime const WIN32_WM_NCDESTROY : UINT = 0x0082 as UINT
public comptime const WIN32_WM_DPICHANGED : UINT = 0x02E0 as UINT
public comptime const WIN32_GWLP_WNDPROC : int = -4

public comptime const WIN32_SWP_NOSIZE : UINT = 0x0001 as UINT
public comptime const WIN32_SWP_NOMOVE : UINT = 0x0002 as UINT
public comptime const WIN32_SWP_NOZORDER : UINT = 0x0004 as UINT

// user32
@extern @stdcall @dllimport public func CallWindowProcW(prev : window::WNDPROC, hwnd : window::HWND, msg : UINT, wp : WPARAM, lp : LPARAM) : LRESULT
@extern @stdcall @dllimport public func PostMessageW(hwnd : window::HWND, msg : UINT, wp : WPARAM, lp : LPARAM) : BOOL
@extern @stdcall @dllimport public func GetWindowLongPtrW(hwnd : window::HWND, nIndex : int) : LONG_PTR
@extern @stdcall @dllimport public func SetWindowLongPtrW(hwnd : window::HWND, nIndex : int, dwNewLong : LONG_PTR) : LONG_PTR
@extern @stdcall @dllimport public unsafe func GetClientRect(hwnd : window::HWND, lpRect : *mut window::RECT) : BOOL
@extern @stdcall @dllimport public unsafe func ScreenToClient(hwnd : window::HWND, lpPoint : *mut window::POINT) : BOOL
@extern @stdcall @dllimport public func SetWindowPos(hwnd : window::HWND, after : window::HWND, x : int, y : int, cx : int, cy : int, flags : UINT) : BOOL
@extern @stdcall @dllimport public unsafe func BeginPaint(hwnd : window::HWND, ps : *mut PAINTSTRUCT) : window::HDC
@extern @stdcall @dllimport public unsafe func EndPaint(hwnd : window::HWND, ps : *mut PAINTSTRUCT) : BOOL
@extern @stdcall @dllimport public unsafe func InvalidateRect(hwnd : window::HWND, rect : *mut window::RECT, erase : BOOL) : BOOL
@extern @stdcall @dllimport public unsafe func SetTimer(hWnd : window::HWND, nIDEvent : UINT, uElapse : UINT, lpTimerFunc : *mut void) : UINT
@extern @stdcall @dllimport public func KillTimer(hWnd : window::HWND, nIDEvent : UINT) : BOOL

// gdi32
@extern @stdcall @dllimport public unsafe func CreateDIBSection(hdc : window::HDC, pbmi : *mut BITMAPINFO, usage : u32, bits : *mut *mut void, hSection : HANDLE, offset : u32) : HANDLE
@extern @stdcall @dllimport public func CreateCompatibleDC(hdc : window::HDC) : window::HDC
@extern @stdcall @dllimport public func SelectObject(hdc : window::HDC, obj : HANDLE) : HANDLE
@extern @stdcall @dllimport public func BitBlt(dst : window::HDC, x : int, y : int, w : int, h : int, src : window::HDC, sx : int, sy : int, rop : u32) : BOOL
@extern @stdcall @dllimport public func DeleteObject(obj : HANDLE) : BOOL
@extern @stdcall @dllimport public func DeleteDC(hdc : window::HDC) : BOOL
@extern @stdcall @dllimport public func GetDC(hwnd : window::HWND) : window::HDC
@extern @stdcall @dllimport public func ReleaseDC(hwnd : window::HWND, hdc : window::HDC) : int

// Monotonic-enough wall clock for host timers (portable, no Win32 import
// decoration differences between LLVM and TCC linkers).
public func win32_now_ms() : u64 {
    var t = std::chrono::SystemTime.now().as_unix_epoch_nanos() / 1000000i64
    if(t < 0i64) { return 0u64 }
    return t as u64
}

// DwmFlush is resolved dynamically from dwmapi.dll so the host still loads
// and reports vsync=false honestly when DWM/composition is unavailable (or
// dwmapi.dll is missing, e.g. stripped server installs).
type Win32DwmFlushFn = () => i32
@thread_local @never_destructed var g_win32_dwm_handle : HMODULE = null
@thread_local @never_destructed var g_win32_dwm_tried : bool = false
@thread_local @never_destructed var g_win32_dwm_available : bool = false
@thread_local @never_destructed var g_win32_dwm_flush : Win32DwmFlushFn = null

func win32_vsync_ensure() : bool {
    unsafe {
        if(g_win32_dwm_tried) { return g_win32_dwm_available }
        g_win32_dwm_tried = true
        var h = LoadLibraryA("dwmapi.dll\0" as *char)
        if(h == null) { return false }
        var p = GetProcAddress(h, "DwmFlush\0" as *char) as Win32DwmFlushFn
        if(p == null) {
            var _f = FreeLibrary(h)
            return false
        }
        // Probe with a real call: only claim vsync pacing if DWM actually
        // answers S_OK (0).
        var hr = p()
        if(hr != 0) {
            var _f = FreeLibrary(h)
            return false
        }
        g_win32_dwm_handle = h
        g_win32_dwm_flush = p
        g_win32_dwm_available = true
        return true
    }
}

public func win32_vsync_available() : bool {
    return win32_vsync_ensure()
}

public func win32_vsync_flush() : bool {
    unsafe {
        if(!win32_vsync_ensure()) { return false }
        if(g_win32_dwm_flush == null) { return false }
        return g_win32_dwm_flush() == 0
    }
}

public func win32_host_caps() : HostCaps {
    // Honest Win32 capabilities: partial damage-rect presents via GDI BitBlt,
    // DWM vsync pacing only when dwmapi.DwmFlush loads and answers S_OK,
    // multi-window (real extra top-level windows), Imm32 IME when imm32.dll
    // loads, Win32 popup menus + common file/message dialogs, real
    // Shell_NotifyIconW tray-balloon notifications when the shell answers.
    // Clipboard images have no public host API and remain false.
    return HostCaps {
        partial_present : true, vsync : win32_vsync_available(), multi_window : true,
        ime : win32_ime_available(),
        clipboard_images : false, drop_files : false, native_menus : true,
        notifications : win32_notifications_available(), a11y : win32_a11y_available()
    }
}

func win32_present_floor(v : float) : i32 {
    if(v <= 0.0f) { return 0 }
    var i = v as i32
    if((i as float) > v) { i = i - 1 }
    return i
}

func win32_present_ceil(v : float) : i32 {
    if(v <= 0.0f) { return 0 }
    var i = v as i32
    if((i as float) < v) { i = i + 1 }
    return i
}

func win32_cursor_handle(c : Cursor) : window::HCURSOR {
    var id : int = 32512
    switch(c) {
        Cursor.Arrow => { id = 32512 }
        Cursor.IBeam => { id = 32513 }
        Cursor.Wait => { id = 32514 }
        Cursor.Crosshair => { id = 32515 }
        Cursor.Hand => { id = 32649 }
        Cursor.Move => { id = 32646 }
        Cursor.ResizeNS => { id = 32645 }
        Cursor.ResizeEW => { id = 32644 }
        Cursor.ResizeNESW => { id = 32643 }
        Cursor.ResizeNWSE => { id = 32642 }
        Cursor.NotAllowed => { id = 32648 }
        default => { id = 32512 }
    }
    return unsafe(window::LoadCursorW(null, id as LPCWSTR))
}

public func win32_cursor_window_kind(c : Cursor) : int {
    switch(c) {
        Cursor.Arrow => { return window::CURSOR_ARROW }
        Cursor.IBeam => { return window::CURSOR_IBEAM }
        Cursor.Hand => { return window::CURSOR_HAND }
        Cursor.Wait => { return window::CURSOR_WAIT }
        Cursor.Crosshair => { return window::CURSOR_CROSS }
        Cursor.Move => { return window::CURSOR_MOVE }
        Cursor.ResizeNS => { return window::CURSOR_RESIZE_NS }
        Cursor.ResizeEW => { return window::CURSOR_RESIZE_EW }
        Cursor.ResizeNESW => { return window::CURSOR_RESIZE_NESW }
        Cursor.ResizeNWSE => { return window::CURSOR_RESIZE_NWSE }
        Cursor.NotAllowed => { return window::CURSOR_NO }
        default => { }
    }
    return window::CURSOR_ARROW
}

public struct Win32Presenter {
    var buffer : *mut ui_internal::ColorBuffer
    var hwnd : window::HWND
    var memdc : window::HDC
    var bitmap : HANDLE
    var old_bitmap : HANDLE
    var bits : *mut u8
    var dib_w : u32
    var dib_h : u32
    var monitors : u32
    var backend_value : string
    var scale_value : float
    var closed_value : bool
    var presents : u64
    var frame_requests : u64
    var last_damage_count : u32
    var last_damage_bounds : Rect
    var damage_dropped : u32
    var pixels_converted : u64
    var pixels_painted : u64
    var partial_presents : u64
    var full_presents : u64
    var last_full : bool
    var has_presented : bool
    var vsync_waits : u64
    var vsync_last : bool
    var cursor : Cursor
    var ime_rect : Rect

    public func empty() : Win32Presenter {
        return Win32Presenter {
            buffer : null, hwnd : null, memdc : null, bitmap : null, old_bitmap : null,
            bits : null, dib_w : 0u32, dib_h : 0u32, monitors : 1u32,
            backend_value : string("win32"), scale_value : 1.0f, closed_value : false,
            presents : 0u64, frame_requests : 0u64, last_damage_count : 0u32,
            last_damage_bounds : Rect.zero(), damage_dropped : 0u32,
            pixels_converted : 0u64, pixels_painted : 0u64, partial_presents : 0u64,
            full_presents : 0u64, last_full : true, has_presented : false,
            vsync_waits : 0u64, vsync_last : false, cursor : Cursor.Arrow,
            ime_rect : Rect.zero()
        }
    }

    public unsafe func new(buffer : *mut ui_internal::ColorBuffer, hwnd : window::HWND, scale : float, monitors : u32) : Win32Presenter {
        var s = scale
        if(s <= 0.0f || s != s) { s = 1.0f }
        var p = Win32Presenter.empty()
        p.buffer = buffer
        p.hwnd = hwnd
        p.scale_value = s
        p.monitors = monitors
        if(p.monitors == 0u32) { p.monitors = 1u32 }
        if(buffer != null) {
            unsafe {
                var bp = &raw mut buffer[0]
                if(bp.width > 0u32 && bp.height > 0u32) {
                    var _ok = p.allocate_dib(bp.width, bp.height)
                }
            }
        }
        return p
    }

    public func is_ready(&self) : bool {
        return self.memdc != null && self.bitmap != null && self.bits != null
    }

    func release_dib(&mut self) {
        unsafe {
            if(self.memdc != null) {
                if(self.old_bitmap != null) { var _r = SelectObject(self.memdc, self.old_bitmap) }
                if(self.bitmap != null) { var _d = DeleteObject(self.bitmap) }
                var _dc = DeleteDC(self.memdc)
            } else if(self.bitmap != null) {
                var _d = DeleteObject(self.bitmap)
            }
            self.memdc = null
            self.bitmap = null
            self.old_bitmap = null
            self.bits = null
            self.dib_w = 0u32
            self.dib_h = 0u32
            self.has_presented = false
        }
    }

    func allocate_dib(&mut self, width : u32, height : u32) : bool {
        self.release_dib()
        if(width == 0u32 || height == 0u32 || width > 16384u32 || height > 16384u32) { return false }
        unsafe {
            var dc = CreateCompatibleDC(null)
            if(dc == null) { return false }
            var bi = zeroed<BITMAPINFO>()
            bi.bmiHeader.biSize = 40u32
            bi.bmiHeader.biWidth = width as i32
            bi.bmiHeader.biHeight = -(height as i32)
            bi.bmiHeader.biPlanes = 1u16
            bi.bmiHeader.biBitCount = 32u16
            bi.bmiHeader.biCompression = WIN32_BI_RGB
            var bits_ptr : *mut void = null
            var bmp = CreateDIBSection(dc, &raw mut bi, WIN32_DIB_RGB_COLORS, &raw mut bits_ptr, null, 0u32)
            if(bmp == null || bits_ptr == null) {
                if(bmp != null) { var _d = DeleteObject(bmp) }
                var _dc = DeleteDC(dc)
                return false
            }
            var old = SelectObject(dc, bmp)
            self.memdc = dc
            self.bitmap = bmp
            self.old_bitmap = old
            self.bits = bits_ptr as *mut u8
            self.dib_w = width
            self.dib_h = height
            return true
        }
    }

    public func info(&self) : HostInfo {
        return HostInfo { backend : self.backend_value.copy(), scale : self.scale_value,
            monitors : self.monitors, caps : win32_host_caps() }
    }
    public func caps(&self) : HostCaps { return win32_host_caps() }
    public func is_closed(&self) : bool { return self.closed_value }
    public func present_count(&self) : u64 { return self.presents }
    public func frame_request_count(&self) : u64 { return self.frame_requests }
    public func damage_count(&self) : u32 { return self.last_damage_count }
    public func damage_bounds(&self) : Rect { return self.last_damage_bounds }
    public func damage_dropped_count(&self) : u32 { return self.damage_dropped }
    public func converted_pixels(&self) : u64 { return self.pixels_converted }
    public func painted_pixels(&self) : u64 { return self.pixels_painted }
    public func partial_present_count(&self) : u64 { return self.partial_presents }
    public func full_present_count(&self) : u64 { return self.full_presents }
    public func last_full_present(&self) : bool { return self.last_full }
    public func vsync_wait_count(&self) : u64 { return self.vsync_waits }
    public func last_vsync_flush_ok(&self) : bool { return self.vsync_last }
    // Read back a converted DIB pixel (floor/ceil damage tests compare partial
    // against full conversion byte-for-byte through this helper).
    public func dib_pixel(&self, x : u32, y : u32) : Color {
        if(self.bits == null || x >= self.dib_w || y >= self.dib_h) {
            return Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 }
        }
        unsafe {
            var o = (y as size_t) * (self.dib_w as size_t) * 4u + (x as size_t) * 4u
            return Color { r : self.bits[o + 2u], g : self.bits[o + 1u], b : self.bits[o], a : self.bits[o + 3u] }
        }
    }
    public func dib_hash(&self) : u64 {
        if(self.bits == null) { return 0u64 }
        var h : u64 = 1469598103934665603u64
        unsafe {
            var n = (self.dib_w as size_t) * (self.dib_h as size_t) * 4u
            var i : size_t = 0u
            while(i < n) {
                h = h ^ (self.bits[i] as u64)
                h = h * 1099511628211u64
                i = i + 1u
            }
        }
        return h
    }
    public func cursor_value(&self) : Cursor { return self.cursor }
    public func ime_rect_value(&self) : Rect { return self.ime_rect }
    public func desc_value(&self) : SurfaceDesc {
        if(self.buffer == null) { return SurfaceDesc { width : 0u32, height : 0u32, stride : 0u32, format : SurfaceFormat.Rgba8Premul } }
        unsafe {
            var b = self.buffer
            var bp = &raw mut b[0]
            return SurfaceDesc { width : bp.width, height : bp.height, stride : bp.stride, format : SurfaceFormat.Rgba8Premul }
        }
    }

    public func acquire(&mut self, d : SurfaceDesc) : Result<Surface,UiError> {
        if(self.closed_value) { return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface, "presenter closed")) }
        if(self.buffer == null) { return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface, "no Win32 buffer")) }
        if(!surface_desc_valid(d)) { return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface, "invalid surface description")) }
        unsafe {
            var b = self.buffer
            var bp = &raw mut b[0]
            if(d.width != bp.width || d.height != bp.height || d.stride != bp.stride) {
                return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface, "Win32 surface mismatch"))
            }
            if(bp.pixels.size() < (d.height as size_t) * (d.stride as size_t)) {
                return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface, "Win32 buffer too small"))
            }
            return Result.Ok<Surface,UiError>(Surface { desc : d, bytes : bp.pixels.size(), data : bp.pixels.mutable_data(), borrow_marker : std::PhantomData<&u8> {} })
        }
    }

    public func blit_to(&self, hdc : window::HDC) : bool {
        if(hdc == null || self.memdc == null || self.dib_w == 0u32 || self.dib_h == 0u32) { return false }
        var rc = unsafe(BitBlt(hdc, 0, 0, self.dib_w as int, self.dib_h as int, self.memdc, 0, 0, WIN32_SRCCOPY))
        return rc != 0
    }

    func blit_rects_to(&self, hdc : window::HDC, rects : &vector<Rect>) : bool {
        if(hdc == null || self.memdc == null) { return false }
        var i : size_t = 0u
        unsafe {
            while(i < rects.size()) {
                var r = rects.data()[i]
                var x = r.x as int
                var y = r.y as int
                var w = r.w as int
                var h = r.h as int
                if(w > 0 && h > 0) {
                    if(BitBlt(hdc, x, y, w, h, self.memdc, x, y, WIN32_SRCCOPY) == 0) { return false }
                }
                i = i + 1u
            }
        }
        return true
    }

    public func present(&mut self, damage : &[Rect]) : Result<Unit,UiError> {
        return self.present_to(damage, null)
    }

    // Convert the shared RGBA ColorBuffer into the BGRA DIB and blit. When a
    // real paint DC is supplied (WM_PAINT) it is used directly; otherwise the
    // window's DC is acquired and released around the BitBlt.
    //
    // Full frame is forced on the first frame, DIB allocation/resize, scale
    // change, empty damage, more than 64 damage rects (would lose damage), or
    // when the single damage rect already covers the whole frame (theme/text
    // scale/clip change). Otherwise only the clipped damage rectangles are
    // converted into the DIB and BitBlt'ed from their exact source offsets;
    // pixels outside the damage keep the previous full frame, so the DIB is
    // pixel-identical to a full conversion.
    public func present_to(&mut self, damage : &[Rect], paint_dc : window::HDC) : Result<Unit,UiError> {
        if(self.closed_value) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "presenter closed")) }
        if(self.buffer == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "no Win32 buffer")) }
        var n = damage.size() as u32
        self.last_damage_count = n
        self.last_damage_bounds = Rect.zero()
        var raw_bounds = Rect.zero()
        var i : u32 = 0u32
        while(i < n) {
            var dr = unsafe(damage.data()[i as size_t])
            if(i == 0u32) { raw_bounds = dr } else { raw_bounds = raw_bounds.union(dr) }
            i = i + 1u32
        }
        if(n > 64u32) { self.damage_dropped = n - 64u32 } else { self.damage_dropped = 0u32 }
        var converted : u64 = 0u64
        var painted : u64 = 0u64
        var full = false
        var merged = vector<Rect>()
        unsafe {
            var bp = &raw mut self.buffer[0]
            if(!bp.valid()) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 buffer invalid")) }
            if(self.bits == null || self.dib_w != bp.width || self.dib_h != bp.height) {
                if(!self.allocate_dib(bp.width, bp.height)) {
                    return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 DIB allocation failed"))
                }
                full = true
            }
            var w = bp.width as i32
            var h = bp.height as i32
            if(!self.has_presented || n == 0u32 || n > 64u32) { full = true }
            if(!full && n == 1u32) {
                var whole = damage.data()[0]
                if(win32_present_floor(whole.x) <= 0 && win32_present_floor(whole.y) <= 0 &&
                   win32_present_ceil(whole.x2()) >= w && win32_present_ceil(whole.y2()) >= h) {
                    full = true
                }
            }
            if(!full) {
                var k : u32 = 0u32
                var limit = n
                while(k < limit) {
                    var dr = damage.data()[k as size_t]
                    var x0 = win32_present_floor(dr.x)
                    var y0 = win32_present_floor(dr.y)
                    var x1 = win32_present_ceil(dr.x2())
                    var y1 = win32_present_ceil(dr.y2())
                    if(x0 < 0) { x0 = 0 }
                    if(y0 < 0) { y0 = 0 }
                    if(x1 > w) { x1 = w }
                    if(y1 > h) { y1 = h }
                    if(x0 < x1 && y0 < y1) {
                        var r = Rect.new(x0 as float, y0 as float, (x1 - x0) as float, (y1 - y0) as float)
                        // Merge overlapping rects into a bounding union so
                        // conversion/BitBlt never counts or paints the same
                        // pixel twice.
                        var j : size_t = 0u
                        var merged_any = true
                        while(merged_any && j < merged.size()) {
                            merged_any = false
                            j = 0u
                            while(j < merged.size()) {
                                var o = merged.get_ptr(j)[0]
                                if(o.intersects(r)) {
                                    r = r.union(o)
                                    merged.remove(j)
                                    merged_any = true
                                    j = 0u
                                } else { j = j + 1u }
                            }
                        }
                        merged.push(r)
                    }
                    k = k + 1u32
                }
                if(merged.size() == 0u) { full = true }
            }
            if(full) {
                var fa = vector<Rect>()
                fa.push(Rect.new(0.0f, 0.0f, bp.width as float, bp.height as float))
                converted = ui_internal::raster_present_convert(&*bp, self.bits, self.dib_w * 4u32, fa.as_span())
                painted = (bp.width as u64) * (bp.height as u64)
                if(paint_dc != null) {
                    if(!self.blit_to(paint_dc)) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 BitBlt failed")) }
                } else if(self.hwnd != null) {
                    var dc = GetDC(self.hwnd)
                    if(dc == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 GetDC failed")) }
                    var painted_ok = self.blit_to(dc)
                    var _r = ReleaseDC(self.hwnd, dc)
                    if(!painted_ok) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 BitBlt failed")) }
                }
                self.last_damage_count = 1u32
                self.last_damage_bounds = Rect.new(0.0f, 0.0f, bp.width as float, bp.height as float)
            } else {
                converted = ui_internal::raster_present_convert(&*bp, self.bits, self.dib_w * 4u32, merged.as_span())
                var area : u64 = 0u64
                var mi : size_t = 0u
                while(mi < merged.size()) {
                    var rr = merged.get_ptr(mi)[0]
                    area = area + (rr.w as u64) * (rr.h as u64)
                    mi = mi + 1u
                }
                painted = area
                if(paint_dc != null) {
                    if(!self.blit_rects_to(paint_dc, &merged)) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 BitBlt failed")) }
                } else if(self.hwnd != null) {
                    var dc = GetDC(self.hwnd)
                    if(dc == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 GetDC failed")) }
                    var painted_ok = self.blit_rects_to(dc, &merged)
                    var _r = ReleaseDC(self.hwnd, dc)
                    if(!painted_ok) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 BitBlt failed")) }
                }
                self.last_damage_count = merged.size() as u32
                self.last_damage_bounds = Rect.zero()
                var bi : size_t = 0u
                while(bi < merged.size()) {
                    var br = merged.get_ptr(bi)[0]
                    if(bi == 0u) { self.last_damage_bounds = br }
                    else { self.last_damage_bounds = self.last_damage_bounds.union(br) }
                    bi = bi + 1u
                }
            }
            // DwmFlush paces real window presents to the compositor. Only when
            // an actual window/paint DC present happened and DWM is available.
            if((paint_dc != null || self.hwnd != null) && win32_vsync_available()) {
                var ok = win32_vsync_flush()
                self.vsync_last = ok
                if(ok) { self.vsync_waits = self.vsync_waits + 1u64 }
            }
        }
        self.last_full = full
        self.has_presented = true
        self.pixels_converted = converted
        self.pixels_painted = painted
        if(full) { self.full_presents = self.full_presents + 1u64 } else { self.partial_presents = self.partial_presents + 1u64 }
        self.presents = self.presents + 1u64
        return Result.Ok<Unit,UiError>(Unit{})
    }

    public func resize(&mut self, width : u32, height : u32, scale : float) : Result<Unit,UiError> {
        if(self.closed_value) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "presenter closed")) }
        if(width == 0u32 || height == 0u32 || width > 16384u32 || height > 16384u32) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "invalid Win32 surface size")) }
        var s = scale
        if(s <= 0.0f || s != s) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "invalid Win32 scale")) }
        if(self.buffer != null) {
            unsafe {
                var bp = &raw mut self.buffer[0]
                var nb = ui_internal::ColorBuffer.new(width, height)
                *bp = nb
            }
        }
        if(!self.allocate_dib(width, height)) {
            return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 DIB resize failed"))
        }
        self.scale_value = s
        self.has_presented = false
        self.last_damage_count = 0u32
        self.last_damage_bounds = Rect.zero()
        self.damage_dropped = 0u32
        return Result.Ok<Unit,UiError>(Unit{})
    }

    public func request_frame(&mut self) { if(!self.closed_value) { self.frame_requests = self.frame_requests + 1u64 } }
    public func set_cursor(&mut self, c : Cursor) {
        self.cursor = c
        if(self.hwnd != null) {
            var h = win32_cursor_handle(c)
            if(h != null) { var _s = unsafe(window::SetCursor(h)) }
        }
    }
    public func set_ime_rect(&mut self, r : Rect) { self.ime_rect = r }
    public func close(&mut self) {
        if(self.closed_value) { return }
        self.release_dib()
        self.hwnd = null
        self.closed_value = true
        self.last_damage_count = 0u32
        self.last_damage_bounds = Rect.zero()
    }
}

} // namespace ui_native

// Regression tests for the Win32 pending text queue: long UTF-8 commits must
// be split only at code-point boundaries and every chunk must remain valid
// until dispatch (no fixed slot ring / >256-chunk clobbering).
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

public namespace win32_text_tests {

public func fail(name : *char) : bool {
    unsafe { printf("ui_win32 text FAIL %s\n", name) }
    return false
}

func utf8_valid(v : string_view) : bool {
    unsafe {
        var i : size_t = 0u
        var s = v.size()
        var d = v.data()
        while(i < s) {
            var b = d[i] as u8
            var need : size_t = 1u
            if(b < 0x80u8) { need = 1u }
            else if((b & 0xE0u8) == 0xC0u8) { need = 2u }
            else if((b & 0xF0u8) == 0xE0u8) { need = 3u }
            else if((b & 0xF8u8) == 0xF0u8) { need = 4u }
            else { return false }
            if(i + need > s) { return false }
            var k : size_t = 1u
            while(k < need) {
                var c = d[i + k] as u8
                if((c & 0xC0u8) != 0x80u8) { return false }
                k = k + 1u
            }
            i = i + need
        }
        return true
    }
}

@thread_local @never_destructed var g_text_app : *mut TextQueueApp = null
@thread_local @never_destructed var g_text_step : u32 = 0u32
@thread_local @never_destructed var g_text_timer : int = 0
@thread_local @never_destructed var g_text_failed : bool = false

public struct TextQueueApp {
    var orig : string
    var received : string
    var events : u32
    var valid : bool
    var closed : bool
}

impl Application for TextQueueApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind == EventKind.TextInput) {
            self.events = self.events + 1u32
            if(!utf8_valid(ev.text_value)) { self.valid = false }
            self.received.append_view(&ev.text_value)
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        self.closed = true
        return CloseAction.Allow
    }
}

func text_cancel_timer() {
    unsafe {
        if(g_text_timer > 0) {
            window::raw::window_cancel_timer(g_text_timer)
            g_text_timer = 0
        }
    }
}

func text_step_cb(data : *mut void) {
    unsafe {
        g_text_step = g_text_step + 1u32
        var step = g_text_step
        var host = ui_native::win32_host_current()
        if(host == null) {
            g_text_failed = true
            text_cancel_timer()
            window::raw::window_quit()
            return
        }
        if(step == 1u32) {
            var ap = g_text_app
            if(ap == null) {
                g_text_failed = true
                text_cancel_timer()
                window::raw::window_quit()
                return
            }
            // A stray surrogate pair for an unknown/destroyed window must not
            // be attributed to the primary window's surrogate state.
            ui_native::win32_host_on_char_window(host, zeroed<WindowId>(), 0xD83Du32)
            ui_native::win32_host_on_char_window(host, zeroed<WindowId>(), 0xDE00u32)
            var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
            ui_native::win32_host_enqueue_text_window(host, ap.orig.to_view(), mods, ui_native::win32_host_primary_id(host))
        } else if(step == 5u32) {
            var rid = ui_native::win32_host_primary_id(host)
            var _r = ui_native::win32_host_request_close_window(host, rid)
            text_cancel_timer()
        } else if(step > 12u32) {
            g_text_failed = true
            text_cancel_timer()
            window::raw::window_quit()
        }
    }
}

public func text_queue_run() : bool {
    var s = string()
    var i : u32 = 0u32
    while(i < 1100u32) {
        s.append_view("aé😀b")
        i = i + 1u32
    }
    // 8 bytes * 1100 = 8800 bytes and >256 old 31-byte chunks.
    var app = TextQueueApp { orig : s, received : string(), events : 0u32, valid : true, closed : false }
    unsafe {
        g_text_step = 0u32
        g_text_timer = 0
        g_text_failed = false
        g_text_app = &raw mut app
    }
    var o = Options.make()
    o.width = 200; o.height = 120; o.headless = false
    o.renderer = Renderer.Cpu
    o.fixed_time = true
    o.scale = 1.0f
    o.max_frames = 0u32
    ui_native::set_win32_test_plan(ui_native::Win32TestPlan {
        quit_after_ms : 4000u32,
        click_after_ms : 0u32, click_x : 0, click_y : 0,
        key_after_ms : 0u32, key_vk : 0, key_char : 0u32,
        resize_after_ms : 0u32, resize_w : 0, resize_h : 0,
        close_after_ms : 0u32
    })
    unsafe {
        g_text_timer = window::raw::window_set_timer(80, text_step_cb, null)
    }
    var r = run_with(&mut app, o)
    unsafe { text_cancel_timer() }
    ui_native::clear_win32_test_plan()
    if(r is Result.Err) { return fail("run") }
    if(unsafe(g_text_failed)) { return fail("timer") }
    if(!app.valid) { return fail("utf8-boundary") }
    if(app.events < 2u32) { return fail("event-count") }
    if(!app.received.to_view().equals_with_len(app.orig.data(), app.orig.size())) { return fail("text-roundtrip") }
    if(!app.closed) { return fail("on-close") }
    unsafe {
        printf("ui_win32 text PASS bytes=%llu events=%u\n", app.orig.size() as u64, app.events)
    }
    return true
}

} // namespace win32_text_tests

// P3.5 Windows IME tests: real Imm32 bridge availability plus synthetic
// composition/commit/cancel and WM_IME_CHAR/WM_IME_COMPOSITION/WM_IME_END
// message path into the shared UiCtx edit model (no fake system-IME claims;
// composition text is injected through the public test hook, while message
// routing exercises the real WndProc path).
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace win32_ime_tests {

public func fail(name : *char) : bool {
    unsafe { printf("ui_win32 ime FAIL %s\n", name) }
    return false
}

@thread_local @never_destructed var g_ime_focus_count : u32 = 0u32
@thread_local @never_destructed var g_ime_text_len : u32 = 0u32
@thread_local @never_destructed var g_ime_text_empty : bool = true
@thread_local @never_destructed var g_ime_text_hello : bool = false
@thread_local @never_destructed var g_ime_text_hello_a : bool = false
@thread_local @never_destructed var g_ime_fail_stage : u32 = 0u32
@thread_local @never_destructed var g_ime_step : u32 = 0u32
@thread_local @never_destructed var g_ime_timer : int = 0
@thread_local @never_destructed var g_ime_primary : WindowId = zeroed<WindowId>()

func ime_mark(stage : u32) : bool {
    if(g_ime_fail_stage == 0u32) { g_ime_fail_stage = stage }
    return false
}

func ime_field_key() : Key { return key("ime_field") }

public struct ImeApp {
    var primary : WindowId
    var text : string
    var focus_count : u32
    var updates : u32
    var close_called : bool
}

impl Application for ImeApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.primary = frame.window
        unsafe { g_ime_primary = frame.window }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var field = b.row(key("ime_field"), Style.new().width(Dim.Px(280.0f)).height(Dim.Px(44.0f)).background(ColorToken.SurfaceRaised))
        b.focusable(field, 0i32)
        b.test_id(field, "ime-field")
        b.child(root, field)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.updates = self.updates + 1u32
        var k = ime_field_key()
        if(ev.kind == EventKind.Focus) {
            self.focus_count = self.focus_count + 1u32
            var _ = ctx.begin_edit(k, self.text.to_view(), false, false, 64u32)
            ctx.ime_set_candidate(Rect.new(12.0f, 20.0f, 120.0f, 24.0f))
        }
        if(ev.kind == EventKind.TextInput || ev.kind == EventKind.KeyDown) {
            var st = ctx.text_state(k)
            if(st is Option.Some) {
                var Some(v) = st else return Result.Ok<Unit,UiError>(Unit{})
                self.text = string(v.text)
            }
        }
        unsafe {
            g_ime_focus_count = self.focus_count
            g_ime_text_len = self.text.size() as u32
            g_ime_text_empty = self.text.size() == 0u
            g_ime_text_hello = self.text.to_view().equals_with_len("hello", 5u)
            g_ime_text_hello_a = self.text.to_view().equals_with_len("helloA", 6u)
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        self.close_called = true
        return CloseAction.Allow
    }
}

func ime_cancel_timer() {
    unsafe {
        if(g_ime_timer > 0) {
            window::raw::window_cancel_timer(g_ime_timer)
            g_ime_timer = 0
        }
    }
}

func ime_step_cb(data : *mut void) {
    unsafe {
        if(g_ime_fail_stage != 0u32) {
            ime_cancel_timer()
            window::raw::window_quit()
            return
        }
        g_ime_step = g_ime_step + 1u32
        var step = g_ime_step
        var host = ui_native::win32_host_current()
        if(host == null) {
            var _f = ime_mark(1u32)
            ime_cancel_timer()
            window::raw::window_quit()
            return
        }
        if(step == 1u32) {
            var info = ui_native::win32_host_info(host)
            if(!info.caps.ime) { var _f = ime_mark(2u32) }
            if(!ui_native::win32_host_ime_is_available(host, g_ime_primary)) { var _f = ime_mark(3u32) }
            var eng = ui_native::win32_host_ime_engine(host, g_ime_primary)
            if(!eng.equals_with_len("imm32", 5u)) { var _f = ime_mark(4u32) }
            if(!ui_native::win32_host_click(host, g_ime_primary, 20, 20)) { var _f = ime_mark(5u32) }
        } else if(step == 2u32) {
            if(g_ime_focus_count == 0u32) { var _f = ime_mark(20u32) }
            if(!g_ime_text_empty) { var _f = ime_mark(21u32) }
            if(!ui_native::win32_host_post_ime_start(host, g_ime_primary)) { var _f = ime_mark(22u32) }
            ui_native::win32_host_ime_compose(host, g_ime_primary, "ni", 2u32)
        } else if(step == 3u32) {
            if(!ui_native::win32_host_ime_active(host, g_ime_primary)) { var _f = ime_mark(30u32) }
            var pre = ui_native::win32_host_ime_preedit(host, g_ime_primary)
            if(!pre.equals_with_len("ni", 2u)) { var _f = ime_mark(31u32) }
            if(ui_native::win32_host_ime_preedits(host, g_ime_primary) == 0u32) { var _f = ime_mark(32u32) }
            ui_native::win32_host_ime_set_candidate(host, g_ime_primary, Rect.new(12.0f, 20.0f, 120.0f, 24.0f))
            var cur = ui_native::win32_host_ime_cursor(host, g_ime_primary)
            if(cur.w != 120.0f || cur.h != 24.0f) { var _f = ime_mark(33u32) }
            if(!g_ime_text_empty) { var _f = ime_mark(34u32) }
            // Real WM_IME_COMPOSITION path with no OS composition string clears
            // the preedit through the shared cancel path.
            if(!ui_native::win32_host_post_ime_composition(host, g_ime_primary, 0x0008u32)) { var _f = ime_mark(35u32) }
        } else if(step == 4u32) {
            var pre = ui_native::win32_host_ime_preedit(host, g_ime_primary)
            if(pre.size() != 0u) { var _f = ime_mark(40u32) }
            if(ui_native::win32_host_ime_active(host, g_ime_primary)) { var _f = ime_mark(41u32) }
            if(!g_ime_text_empty) { var _f = ime_mark(42u32) }
            ui_native::win32_host_ime_compose(host, g_ime_primary, "ni", 2u32)
            ui_native::win32_host_ime_commit(host, g_ime_primary, "hello")
        } else if(step == 5u32) {
            if(!g_ime_text_hello) { var _f = ime_mark(50u32) }
            if(g_ime_text_len != 5u32) { var _f = ime_mark(51u32) }
            if(ui_native::win32_host_ime_committed(host, g_ime_primary) != 1u32) { var _f = ime_mark(52u32) }
            if(ui_native::win32_host_ime_active(host, g_ime_primary)) { var _f = ime_mark(53u32) }
            // WM_IME_CHAR echo of a committed result char must be filtered.
            if(!ui_native::win32_host_post_ime_char(host, g_ime_primary, 0x68u32)) { var _f = ime_mark(54u32) }
            ui_native::win32_host_ime_compose(host, g_ime_primary, "ab", 2u32)
            if(!ui_native::win32_host_post_ime_end(host, g_ime_primary)) { var _f = ime_mark(55u32) }
        } else if(step == 6u32) {
            if(!g_ime_text_hello) { var _f = ime_mark(60u32) }
            if(g_ime_text_len != 5u32) { var _f = ime_mark(61u32) }
            if(ui_native::win32_host_ime_filtered(host, g_ime_primary) != 1u32) { var _f = ime_mark(63u32) }
            if(ui_native::win32_host_ime_preedit(host, g_ime_primary).size() != 0u) { var _f = ime_mark(62u32) }
            if(!ui_native::win32_host_post_ime_char(host, g_ime_primary, 0x41u32)) { var _f = ime_mark(64u32) }
        } else if(step == 7u32) {
            if(!g_ime_text_hello_a) { var _f = ime_mark(70u32) }
            if(g_ime_text_len != 6u32) { var _f = ime_mark(71u32) }
            if(!ui_native::win32_host_request_close_window(host, g_ime_primary)) { var _f = ime_mark(72u32) }
            ime_cancel_timer()
        } else {
            var _f = ime_mark(80u32)
            ime_cancel_timer()
            window::raw::window_quit()
        }
        if(g_ime_fail_stage != 0u32) {
            ime_cancel_timer()
            window::raw::window_quit()
        }
    }
}

public func ime_long_commit_echo_checked() : bool {
    // Composition conversion keeps full length and embedded NUL code units
    // instead of truncating at a fixed stack buffer or NUL-terminated view.
    var wide_long = vector<ushort>()
    wide_long.resize(1200u)
    var wi : size_t = 0u
    unsafe { while(wi < 1200u) { wide_long.mutable_data()[wi] = 0x41u16; wi = wi + 1u } }
    var conv = ui_native::win32_ime_utf16_to_utf8(wide_long.data(), 1200i32)
    if(conv.size() != 1200u) { return false }
    unsafe {
        if(conv.to_view().data()[0] != (65 as char) || conv.to_view().data()[1199] != (65 as char)) { return false }
    }
    var wide_nul = vector<ushort>()
    wide_nul.resize(3u)
    unsafe {
        wide_nul.mutable_data()[0] = 0x41u16
        wide_nul.mutable_data()[1] = 0x0000u16
        wide_nul.mutable_data()[2] = 0x42u16
    }
    var conv_nul = ui_native::win32_ime_utf16_to_utf8(wide_nul.data(), 3i32)
    if(conv_nul.size() != 3u) { return false }
    unsafe { if(conv_nul.to_view().data()[1] != (0 as char)) { return false } }
    var wide_emoji = vector<ushort>()
    wide_emoji.resize(2u)
    unsafe {
        wide_emoji.mutable_data()[0] = 0xD83Du16
        wide_emoji.mutable_data()[1] = 0xDE00u16
    }
    var conv_emoji = ui_native::win32_ime_utf16_to_utf8(wide_emoji.data(), 2i32)
    if(conv_emoji.size() != 4u) { return false }
    var nb = ui_native::Win32ImeBridge.empty()
    nb.on_commit(conv_nul.to_view())
    var taken = nb.take_commit()
    if(taken.size() != 3u) { return false }
    var s = string()
    var i : u32 = 0u32
    while(i < 96u32) { s.append_view("abé") ; i = i + 1u32 }
    // >64 UTF-16 code units (2 Latin + 1 'é' = 3 units * 96 = 288 units).
    var b = ui_native::Win32ImeBridge.empty()
    b.on_commit(s.to_view())
    var units : u32 = 0u32
    var j : size_t = 0u
    var all_filtered = true
    // Every non-ASCII 'é' is one UTF-16 code unit; consume its exact unit.
    var wide = string()
    var bytes = s.to_view()
    var k : size_t = 0u
    while(k < bytes.size()) {
        var c = unsafe(bytes.data()[k]) as u8
        var unit : u32 = c as u32
        if((c & 0x80u8) != 0u8) {
            unit = 0x00E9u32
            k = k + 2u
        } else { k = k + 1u }
        if(!b.consume_ime_char(unit)) { all_filtered = false; break }
        units = units + 1u32
    }
    if(!all_filtered) { return false }
    if(units != 288u32) { return false }
    if(b.filtered() != 288u32) { return false }
    if(b.consume_ime_char(0x61u32)) { return false }
    var r = ui_native::Win32ImeBridge.empty()
    r.on_preedit("ab", 2u32)
    if(r.preedit_events() == 0u32) { return false }
    r.reset()
    if(r.preedit_events() != 0u32) { return false }
    if(r.preedit().size() != 0u) { return false }
    return true
}

public func ime_run() : bool {
    unsafe {
        g_ime_focus_count = 0u32
        g_ime_text_len = 0u32
        g_ime_text_empty = true
        g_ime_text_hello = false
        g_ime_text_hello_a = false
        g_ime_fail_stage = 0u32
        g_ime_step = 0u32
        g_ime_timer = 0
        g_ime_primary = zeroed<WindowId>()
    }
    var app = ImeApp { primary : zeroed<WindowId>(), text : string(), focus_count : 0u32, updates : 0u32, close_called : false }
    var o = Options.make()
    o.width = 320; o.height = 200; o.headless = false
    o.renderer = Renderer.Cpu
    o.fixed_time = true
    o.scale = 1.0f
    o.max_frames = 0u32
    ui_native::set_win32_test_plan(ui_native::Win32TestPlan {
        quit_after_ms : 3500u32,
        click_after_ms : 0u32, click_x : 0, click_y : 0,
        key_after_ms : 0u32, key_vk : 0, key_char : 0u32,
        resize_after_ms : 0u32, resize_w : 0, resize_h : 0,
        close_after_ms : 0u32
    })
    unsafe {
        g_ime_timer = window::raw::window_set_timer(120, ime_step_cb, null)
    }
    var r = run_with(&mut app, o)
    unsafe { ime_cancel_timer() }
    ui_native::clear_win32_test_plan()
    if(r is Result.Err) { return fail("run") }
    if(unsafe(g_ime_fail_stage) != 0u32) {
        unsafe { printf("ui_win32 ime FAIL stage=%u\n", g_ime_fail_stage) }
        return false
    }
    if(!app.close_called) { return fail("on-close") }
    if(app.focus_count == 0u32) { return fail("focus") }
    unsafe {
        printf("ui_win32 ime PASS focus=%u updates=%u len=%u committed=1 preedits>=2\n",
               app.focus_count, app.updates, g_ime_text_len)
    }
    return true
}

}

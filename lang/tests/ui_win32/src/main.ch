// P3.3 Win32 host tests: event mapping, presenter/host contract, real-window
// smoke (input + command dispatch + clean close).
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace win32_tests {

public func fail(name : *char) : bool {
    unsafe { printf("ui_win32 FAIL %s\n", name) }
    return false
}

func mods() : Modifiers {
    return Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
}

// ---------------------------------------------------------------------------
// Event mapping
// ---------------------------------------------------------------------------

public func mapping_checks() : bool {
    if(ui_native::map_vk(0x1B) != KeyCode.Escape) { return fail("vk-escape") }
    if(ui_native::map_vk(0x09) != KeyCode.Tab) { return fail("vk-tab") }
    if(ui_native::map_vk(0x0D) != KeyCode.Enter) { return fail("vk-enter") }
    if(ui_native::map_vk(0x25) != KeyCode.Left) { return fail("vk-left") }
    if(ui_native::map_vk(0x26) != KeyCode.Up) { return fail("vk-up") }
    if(ui_native::map_vk(0x27) != KeyCode.Right) { return fail("vk-right") }
    if(ui_native::map_vk(0x28) != KeyCode.Down) { return fail("vk-down") }
    if(ui_native::map_vk(0x41) != KeyCode.A) { return fail("vk-A") }
    if(ui_native::map_vk(0x5A) != KeyCode.Z) { return fail("vk-Z") }
    if(ui_native::map_vk(0x30) != KeyCode.Digit0) { return fail("vk-0") }
    if(ui_native::map_vk(0x39) != KeyCode.Digit9) { return fail("vk-9") }
    if(ui_native::map_vk(0x70) != KeyCode.F1) { return fail("vk-f1") }
    if(ui_native::map_vk(0xBD) != KeyCode.Minus) { return fail("vk-minus") }
    if(ui_native::map_vk(0xBB) != KeyCode.Equal) { return fail("vk-equal") }
    if(ui_native::map_vk(0x60) != KeyCode.Numpad0) { return fail("vk-num0") }
    if(ui_native::map_vk(0xFE) != KeyCode.Unknown) { return fail("vk-unknown") }

    var ev = window::Event.make()
    ev.kind = window::EVENT_MOUSE_DOWN
    ev.x = 100; ev.y = 50; ev.button = window::MOUSE_LEFT
    var m = ui_native::map_window_event(&ev, 2.0f)
    if(m.is_none()) { return fail("map-none") }
    var ue = ui_native::option_event(m, UiEvent {
        window : zeroed<WindowId>(), key : zeroed<Key>(), kind : EventKind.Frame,
        payload : Payload.None(), modifiers : mods(), local_x : 0.0f, local_y : 0.0f,
        timestamp_ms : 0.0, frame : 0u64, pointer_button : 0u8, scroll_dx : 0.0f,
        scroll_dy : 0.0f, key_code : KeyCode.Unknown, key_repeat : false, text_value : ""
    })
    if(ue.kind != EventKind.Press) { return fail("map-kind") }
    if(ue.local_x != 50.0f || ue.local_y != 25.0f) { return fail("map-scale") }

    var key = window::Event.make()
    key.kind = window::EVENT_KEY_DOWN; key.key = 0x1B
    key.modifiers = window::MOD_SHIFT | window::MOD_CTRL | window::MOD_ALT
    var km = ui_native::map_window_event(&key, 1.0f)
    var ke = ui_native::option_event(km, ue)
    if(ke.kind != EventKind.KeyDown || ke.key_code != KeyCode.Escape) { return fail("map-key") }
    if(!ke.modifiers.shift || !ke.modifiers.ctrl || !ke.modifiers.alt) { return fail("map-mods") }

    var wheel = window::Event.make()
    wheel.kind = window::EVENT_MOUSE_WHEEL; wheel.x = 30; wheel.y = 40
    wheel.scroll_dy = 100
    var wm = ui_native::map_window_event(&wheel, 1.0f)
    var we = ui_native::option_event(wm, ue)
    if(we.kind != EventKind.Scroll || we.scroll_dy != 100.0f) { return fail("map-wheel") }
    return true
}

public func host_contract_checks() : bool {
    if(windows_host_support() != HostSupport.Supported) { return fail("windows-supported") }
    if(windows_host_unavailable().code() != ErrorCode.Platform) { return fail("windows-unavailable") }
    if(!ui_native::backend_name().equals_with_len("win32", 5u)) { return fail("backend-name") }
    var caps = ui_native::win32_host_caps()
    if(caps.partial_present) { return fail("caps-partial") }
    if(!caps.multi_window) { return fail("caps-multi-window") }
    if(!caps.native_menus) { return fail("caps-native-menus") }
    if(!caps.ime || !ui_native::win32_ime_available()) { return fail("caps-ime") }
    if(caps.partial_present || caps.vsync || caps.notifications || caps.a11y) { return fail("caps-honest") }
    return true
}

public func presenter_checks() : bool {
    var buf = ui_internal::ColorBuffer.new(8u32, 4u32)
    var null_hwnd : window::HWND = null
    var p = ui_native::Win32Presenter.new(&raw mut buf, null_hwnd, 2.0f, 3u32)
    if(!p.is_ready()) { return fail("presenter-dib") }
    var hi = p.info()
    if(!hi.backend.equals_with_len("win32", 5u)) { return fail("presenter-backend") }
    if(hi.scale != 2.0f || hi.monitors != 3u32) { return fail("presenter-info") }
    if(hi.caps.vsync || hi.caps.partial_present) { return fail("presenter-caps") }
    var d = p.desc_value()
    if(d.width != 8u32 || d.height != 4u32 || d.stride != 32u32) { return fail("presenter-desc") }
    var acq = p.acquire(d)
    if(acq is Result.Err) { return fail("presenter-acquire") }
    var Ok(s) = acq else return false
    if(s.bytes != 128u32) { return fail("presenter-bytes") }
    unsafe {
        s.data[0] = 200u8; s.data[1] = 100u8; s.data[2] = 50u8; s.data[3] = 255u8
    }
    var damage = vector<Rect>()
    damage.push(Rect.new(0.0f, 0.0f, 4.0f, 4.0f))
    var pr = p.present(damage.as_span())
    if(pr is Result.Err) { return fail("presenter-present") }
    if(p.present_count() != 1u64) { return fail("presenter-presents") }
    if(p.damage_count() != 1u32 || p.damage_bounds().w != 4.0f) { return fail("presenter-damage") }
    if(p.converted_pixels() != 32u64 || p.painted_pixels() != 32u64) { return fail("presenter-pixels") }
    if(!p.last_full_present()) { return fail("presenter-full") }
    var rr = p.resize(16u32, 8u32, 1.0f)
    if(rr is Result.Err) { return fail("presenter-resize") }
    var hi2 = p.info()
    if(p.desc_value().width != 16u32 || hi2.scale != 1.0f) { return fail("presenter-resize-desc") }
    p.request_frame()
    if(p.frame_request_count() != 1u64) { return fail("presenter-frame-req") }
    p.set_cursor(Cursor.Hand)
    if(p.cursor_value() != Cursor.Hand) { return fail("presenter-cursor") }
    p.set_ime_rect(Rect.new(1.0f, 2.0f, 3.0f, 4.0f))
    if(p.ime_rect_value().w != 3.0f) { return fail("presenter-ime") }
    p.close()
    p.close()
    if(!p.is_closed()) { return fail("presenter-closed") }
    var acq2 = p.acquire(p.desc_value())
    if(acq2 is Result.Ok) { return fail("presenter-acquire-after-close") }
    return true
}

// ---------------------------------------------------------------------------
// Real-window smoke application
// ---------------------------------------------------------------------------

@thread_local @never_destructed
var g_views : u32 = 0u32

public struct SmokeApp {
    var clicks : u32
    var commands : u32
    var text_count : u32
    var toggled : bool
    var closed : bool
    var last_text_len : u32
}

impl Application for SmokeApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        unsafe { g_views = g_views + 1u32 }
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col : ColorToken = ColorToken.Danger
        if(self.toggled) { col = ColorToken.Primary }
        var btn = b.row(key("win32_button"), Style.new().width(Dim.Px(160.0f)).height(Dim.Px(80.0f)).background(col).radius(Radius.MD))
        b.focusable(btn, 0i32)
        b.command(btn, CommandId.make(77u32))
        b.test_id(btn, "win32-button")
        b.child(root, btn)
        var label = b.text(key("win32_label"), "Win32 host", Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(root, label)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind == EventKind.Release && ev.local_x >= 0.0f && ev.local_x <= 160.0f && ev.local_y >= 0.0f && ev.local_y <= 80.0f) {
            self.toggled = !self.toggled
            self.clicks = self.clicks + 1u32
            ctx.request_view()
        }
        if(ev.kind == EventKind.Command) {
            switch(ev.payload) {
                Command(p) => {
                    if(p.id.raw() == 77u32) { self.commands = self.commands + 1u32 }
                }
                default => { }
            }
        }
        if(ev.kind == EventKind.TextInput) {
            self.text_count = self.text_count + 1u32
            self.last_text_len = ev.text_value.size() as u32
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

public func run_opts(headless : bool) : Options {
    var o = Options.make()
    o.width = 240
    o.height = 160
    o.headless = headless
    o.renderer = Renderer.Cpu
    o.fixed_time = true
    o.scale = 1.0f
    o.max_frames = 0u32
    return o
}

public func smoke_click_key() : bool {
    unsafe { g_views = 0u32 }
    var app = SmokeApp { clicks : 0u32, commands : 0u32, text_count : 0u32, toggled : false, closed : false, last_text_len : 0u32 }
    ui_native::set_win32_test_plan(ui_native::Win32TestPlan {
        quit_after_ms : 750u32,
        click_after_ms : 150u32, click_x : 80, click_y : 40,
        key_after_ms : 320u32, key_vk : 0, key_char : 0x61u32,
        resize_after_ms : 0u32, resize_w : 0, resize_h : 0,
        close_after_ms : 0u32
    })
    var r = run_with(&mut app, run_opts(false))
    ui_native::clear_win32_test_plan()
    var st = ui_native::win32_last_host_stats()
    if(r is Result.Err) { return fail("smoke-run") }
    if(st.renders == 0u32 || st.presents == 0u32) { return fail("smoke-present") }
    if(st.width < 240u32 || st.height < 160u32) { return fail("smoke-size") }
    if(st.pixels_converted == 0u64) { return fail("smoke-convert") }
    if(app.clicks != 1u32 || app.commands != 1u32 || !app.toggled) { return fail("smoke-click-command") }
    if(app.text_count == 0u32 || app.last_text_len != 1u32) { return fail("smoke-text") }
    if(!app.closed) { return fail("smoke-on-close") }
    if(st.close_seen) { return fail("smoke-unexpected-close") }
    unsafe {
        printf("ui_win32 smoke-click PASS renders=%u presents=%u frames=%u clicks=%u commands=%u text=%u views=%u size=%ux%u scale=%.2f\n",
               st.renders, st.presents, st.frames, app.clicks, app.commands, app.text_count, g_views,
               st.width, st.height, st.scale as double)
    }
    return true
}

public func smoke_window_close() : bool {
    unsafe { g_views = 0u32 }
    var app = SmokeApp { clicks : 0u32, commands : 0u32, text_count : 0u32, toggled : false, closed : false, last_text_len : 0u32 }
    ui_native::set_win32_test_plan(ui_native::Win32TestPlan {
        quit_after_ms : 0u32,
        click_after_ms : 0u32, click_x : 0, click_y : 0,
        key_after_ms : 0u32, key_vk : 0, key_char : 0u32,
        resize_after_ms : 0u32, resize_w : 0, resize_h : 0,
        close_after_ms : 260u32
    })
    var r = run_with(&mut app, run_opts(false))
    ui_native::clear_win32_test_plan()
    var st = ui_native::win32_last_host_stats()
    if(r is Result.Err) { return fail("close-run") }
    if(st.renders == 0u32 || st.presents == 0u32) { return fail("close-present") }
    if(!st.close_seen) { return fail("close-seen") }
    if(!app.closed) { return fail("close-callback") }
    unsafe {
        printf("ui_win32 smoke-close PASS renders=%u presents=%u close_seen=%d closed=%d\n",
               st.renders, st.presents, st.close_seen as int, app.closed as int)
    }
    return true
}

public func headless_path_check() : bool {
    var app = SmokeApp { clicks : 0u32, commands : 0u32, text_count : 0u32, toggled : false, closed : false, last_text_len : 0u32 }
    var o = run_opts(true)
    o.max_frames = 1u32
    var r = run_with(&mut app, o)
    if(r is Result.Err) { return fail("headless-run") }
    if(!app.closed) { return fail("headless-close") }
    unsafe { printf("ui_win32 headless PASS views=%u\n", g_views) }
    return true
}

} // namespace win32_tests

public func main(argc : int, argv : **char) : int {
    if(!win32_tests::mapping_checks()) { return 1 }
    if(!win32_tests::host_contract_checks()) { return 1 }
    if(!win32_tests::presenter_checks()) { return 1 }
    if(!win32_tests::headless_path_check()) { return 1 }
    if(!win32_tests::smoke_click_key()) { return 1 }
    if(!win32_tests::smoke_window_close()) { return 1 }
    if(!win32_mw_tests::multiwindow_run()) { return 1 }
    if(!win32_ime_tests::ime_run()) { return 1 }
    if(!win32_shell_tests::shell_run()) { return 1 }
    unsafe { printf("ui_win32 ALL PASS\n") }
    return 0
}

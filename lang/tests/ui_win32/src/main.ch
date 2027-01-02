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
    wheel.scroll_dy = 100.0f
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
    if(!caps.partial_present) { return fail("caps-partial") }
    if(!caps.multi_window) { return fail("caps-multi-window") }
    if(!caps.native_menus) { return fail("caps-native-menus") }
    if(!caps.ime || !ui_native::win32_ime_available()) { return fail("caps-ime") }
    if(caps.clipboard_images) { return fail("caps-clipboard-images-not-implemented") }
    // Honest dynamic capabilities are only true when their probe succeeds.
    if(caps.vsync != ui_native::win32_vsync_available()) { return fail("caps-vsync-honest") }
    if(caps.notifications != ui_native::win32_notifications_available()) { return fail("caps-notify-honest") }
    if(caps.a11y != ui_native::win32_a11y_available()) { return fail("caps-a11y-honest") }
    if(ui_native::win32_vsync_available()) {
        if(!ui_native::win32_vsync_flush()) { return fail("vsync-flush-probe") }
    } else if(ui_native::win32_vsync_flush()) {
        return fail("vsync-flush-without-probe")
    }
    return true
}

public func fill_buffer(buf : *mut ui_internal::ColorBuffer, seed : u32) {
    unsafe {
        var y : u32 = 0u32
        while(y < buf.height) {
            var x : u32 = 0u32
            while(x < buf.width) {
                var c = Color {
                    r : ((x * 17u32 + y * 5u32 + seed) & 255u32) as u8,
                    g : ((x * 3u32 + y * 29u32 + seed * 2u32) & 255u32) as u8,
                    b : ((x * 11u32 + y * 7u32 + seed * 3u32) & 255u32) as u8,
                    a : 255u8
                }
                ui_internal::raster_set_pixel(buf, x, y, c)
                x = x + 1u32
            }
            y = y + 1u32
        }
    }
}

func presenter_dib_matches(p : &ui_native::Win32Presenter, ref : &ui_native::Win32Presenter, w : u32, h : u32) : bool {
    if(p.dib_hash() != ref.dib_hash()) { return false }
    var y : u32 = 0u32
    while(y < h) {
        var x : u32 = 0u32
        while(x < w) {
            var a = p.dib_pixel(x, y)
            var b = ref.dib_pixel(x, y)
            if(a.r != b.r || a.g != b.g || a.b != b.b || a.a != b.a) { return false }
            x = x + 1u32
        }
        y = y + 1u32
    }
    return true
}

public func presenter_checks() : bool {
    var buf = ui_internal::ColorBuffer.new(8u32, 4u32)
    fill_buffer(&raw mut buf, 0u32)
    var null_hwnd : window::HWND = null
    var p = unsafe(ui_native::Win32Presenter.new(&raw mut buf, null_hwnd, 1.0f, 1u32))
    var ref = unsafe(ui_native::Win32Presenter.new(&raw mut buf, null_hwnd, 1.0f, 1u32))
    if(!p.is_ready() || !ref.is_ready()) { return fail("presenter-dib") }
    var hi = p.info()
    if(!hi.backend.equals_with_len("win32", 5u)) { return fail("presenter-backend") }
    if(hi.scale != 1.0f || hi.monitors != 1u32) { return fail("presenter-info") }
    if(!hi.caps.partial_present) { return fail("presenter-caps-partial") }
    if(hi.caps.vsync != ui_native::win32_vsync_available()) { return fail("presenter-caps-vsync") }
    var d = p.desc_value()
    if(d.width != 8u32 || d.height != 4u32 || d.stride != 32u32) { return fail("presenter-desc") }
    var acq = p.acquire(d)
    if(acq is Result.Err) { return fail("presenter-acquire") }
    var Ok(s) = acq else return false
    if(s.bytes != 128u32) { return fail("presenter-bytes") }

    // First present is always a full frame even when only a sub-rectangle is
    // damaged; that seeds the persistent DIB for later partial presents.
    var small = vector<Rect>()
    small.push(Rect.new(0.0f, 0.0f, 4.0f, 4.0f))
    var pr = p.present(small.as_span())
    if(pr is Result.Err) { return fail("presenter-present") }
    if(p.present_count() != 1u64 || p.full_present_count() != 1u64 || p.partial_present_count() != 0u64) { return fail("presenter-first-full-counters") }
    if(!p.last_full_present()) { return fail("presenter-first-full") }
    if(p.converted_pixels() != 32u64 || p.painted_pixels() != 32u64) { return fail("presenter-first-full-pixels") }
    if(p.damage_count() != 1u32 || p.damage_bounds().w != 8.0f || p.damage_bounds().h != 4.0f) { return fail("presenter-first-full-damage") }
    var full = vector<Rect>()
    full.push(Rect.new(0.0f, 0.0f, 8.0f, 4.0f))
    if(ref.present(full.as_span()) is Result.Err) { return fail("presenter-ref-full") }
    if(!presenter_dib_matches(&p, &ref, 8u32, 4u32)) { return fail("presenter-first-full-match") }

    // Modify pixels inside a 3x2 subset and present only that damage rect.
    unsafe(ui_internal::raster_set_pixel(&raw mut buf, 2u32, 1u32, Color { r : 250u8, g : 10u8, b : 20u8, a : 255u8 }))
    unsafe(ui_internal::raster_set_pixel(&raw mut buf, 3u32, 1u32, Color { r : 10u8, g : 250u8, b : 30u8, a : 255u8 }))
    unsafe(ui_internal::raster_set_pixel(&raw mut buf, 4u32, 2u32, Color { r : 20u8, g : 30u8, b : 250u8, a : 255u8 }))
    var part = vector<Rect>()
    part.push(Rect.new(2.0f, 1.0f, 3.0f, 2.0f))
    var pr2 = p.present(part.as_span())
    if(pr2 is Result.Err) { return fail("presenter-partial-present") }
    if(p.present_count() != 2u64 || p.full_present_count() != 1u64 || p.partial_present_count() != 1u64) { return fail("presenter-partial-counters") }
    if(p.last_full_present()) { return fail("presenter-partial-not-full") }
    if(p.converted_pixels() != 6u64 || p.painted_pixels() != 6u64) { return fail("presenter-partial-pixels") }
    if(p.damage_count() != 1u32 || p.damage_bounds().x != 2.0f || p.damage_bounds().y != 1.0f || p.damage_bounds().w != 3.0f || p.damage_bounds().h != 2.0f) { return fail("presenter-partial-damage") }
    if(ref.present(full.as_span()) is Result.Err) { return fail("presenter-ref-full2") }
    if(!ref.last_full_present() || ref.full_present_count() != 2u64) { return fail("presenter-full-frame-detected") }
    if(!presenter_dib_matches(&p, &ref, 8u32, 4u32)) { return fail("presenter-partial-match") }

    // Overlapping damage rects merge to one bounding rect; conversion and
    // painted counters cover the merged region exactly once.
    unsafe(ui_internal::raster_set_pixel(&raw mut buf, 0u32, 0u32, Color { r : 1u8, g : 2u8, b : 3u8, a : 255u8 }))
    unsafe(ui_internal::raster_set_pixel(&raw mut buf, 2u32, 1u32, Color { r : 200u8, g : 100u8, b : 50u8, a : 255u8 }))
    var overlap = vector<Rect>()
    overlap.push(Rect.new(0.0f, 0.0f, 3.0f, 2.0f))
    overlap.push(Rect.new(2.0f, 1.0f, 3.0f, 2.0f))
    if(p.present(overlap.as_span()) is Result.Err) { return fail("presenter-overlap-present") }
    if(p.partial_present_count() != 2u64) { return fail("presenter-overlap-counters") }
    if(p.converted_pixels() != 15u64 || p.painted_pixels() != 15u64) { return fail("presenter-overlap-pixels") }
    if(p.damage_count() != 1u32 || p.damage_bounds().w != 5.0f || p.damage_bounds().h != 3.0f) { return fail("presenter-overlap-damage") }
    if(ref.present(full.as_span()) is Result.Err) { return fail("presenter-ref-full3") }
    if(!presenter_dib_matches(&p, &ref, 8u32, 4u32)) { return fail("presenter-overlap-match") }

    // Clipped damage at the right/bottom edge: only visible pixels converted.
    unsafe(ui_internal::raster_set_pixel(&raw mut buf, 7u32, 3u32, Color { r : 77u8, g : 88u8, b : 99u8, a : 255u8 }))
    var edge = vector<Rect>()
    edge.push(Rect.new(6.0f, 2.0f, 10.0f, 10.0f))
    if(p.present(edge.as_span()) is Result.Err) { return fail("presenter-edge-present") }
    if(p.partial_present_count() != 3u64) { return fail("presenter-edge-counters") }
    if(p.converted_pixels() != 4u64 || p.painted_pixels() != 4u64) { return fail("presenter-edge-pixels") }
    if(p.damage_bounds().w != 2.0f || p.damage_bounds().h != 2.0f) { return fail("presenter-edge-damage") }
    if(ref.present(full.as_span()) is Result.Err) { return fail("presenter-ref-full4") }
    if(!presenter_dib_matches(&p, &ref, 8u32, 4u32)) { return fail("presenter-edge-match") }

    // Empty damage falls back to a full frame.
    var none = vector<Rect>()
    if(p.present(none.as_span()) is Result.Err) { return fail("presenter-empty-present") }
    if(!p.last_full_present() || p.full_present_count() != 2u64 || p.partial_present_count() != 3u64) { return fail("presenter-empty-full") }
    if(p.converted_pixels() != 32u64 || p.painted_pixels() != 32u64) { return fail("presenter-empty-pixels") }

    // More than 64 damage rects cannot be trusted to cover the frame, so the
    // presenter reports the dropped count and falls back to a full present.
    var many = vector<Rect>()
    var mi : u32 = 0u32
    while(mi < 65u32) {
        many.push(Rect.new((mi % 8u32) as float, ((mi / 8u32) % 4u32) as float, 1.0f, 1.0f))
        mi = mi + 1u32
    }
    if(p.present(many.as_span()) is Result.Err) { return fail("presenter-many-present") }
    if(!p.last_full_present() || p.full_present_count() != 3u64) { return fail("presenter-many-full") }
    if(p.damage_dropped_count() != 1u32) { return fail("presenter-many-dropped") }

    // A single full-frame damage rect (theme/text-scale/clip full damage) is
    // a full present.
    if(p.present(full.as_span()) is Result.Err) { return fail("presenter-whole-present") }
    if(!p.last_full_present() || p.full_present_count() != 4u64) { return fail("presenter-whole-full") }

    // Resize: DIB reallocates and the next present is full again.
    var rr = p.resize(16u32, 8u32, 1.0f)
    var rr_ref = ref.resize(16u32, 8u32, 1.0f)
    if(rr is Result.Err || rr_ref is Result.Err) { return fail("presenter-resize") }
    fill_buffer(&raw mut buf, 7u32)
    var hi_r = p.info()
    if(p.desc_value().width != 16u32 || hi_r.scale != 1.0f) { return fail("presenter-resize-desc") }
    var tiny = vector<Rect>()
    tiny.push(Rect.new(0.0f, 0.0f, 2.0f, 2.0f))
    if(p.present(tiny.as_span()) is Result.Err) { return fail("presenter-resize-present") }
    if(!p.last_full_present() || p.full_present_count() != 5u64) { return fail("presenter-resize-full") }
    if(p.converted_pixels() != 128u64 || p.painted_pixels() != 128u64) { return fail("presenter-resize-pixels") }
    var full16 = vector<Rect>()
    full16.push(Rect.new(0.0f, 0.0f, 16.0f, 8.0f))
    if(ref.present(full16.as_span()) is Result.Err) { return fail("presenter-ref-resize") }
    if(!presenter_dib_matches(&p, &ref, 16u32, 8u32)) { return fail("presenter-resize-match") }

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
    ref.close()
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

public struct SteadyApp {
    var updates : u32
}
impl Application for SteadyApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        ctx.request_frame()
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var row = b.row(key("steady_row"), Style.new().width(Dim.Px(80.0f)).height(Dim.Px(40.0f)).background(ColorToken.Primary))
        b.child(root, row)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.updates = self.updates + 1u32
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        return CloseAction.Allow
    }
}

public func empty_damage_accounting() : bool {
    var app = SteadyApp { updates : 0u32 }
    ui_native::set_win32_test_plan(ui_native::Win32TestPlan {
        quit_after_ms : 500u32,
        click_after_ms : 0u32, click_x : 0, click_y : 0,
        key_after_ms : 0u32, key_vk : 0, key_char : 0u32,
        resize_after_ms : 0u32, resize_w : 0, resize_h : 0,
        close_after_ms : 0u32
    })
    var r = run_with(&mut app, run_opts(false))
    ui_native::clear_win32_test_plan()
    var st = ui_native::win32_last_host_stats()
    if(r is Result.Err) { return fail("empty-damage-run") }
    if(st.renders < 2u32) { return fail("empty-damage-frames") }
    if(st.full_repaints != 1u32) { return fail("empty-damage-full-repaints") }
    if(st.last_damage_count != 1u32) { return fail("empty-damage-count") }
    if(st.last_damage_bounds.w != st.width as float || st.last_damage_bounds.h != st.height as float) {
        return fail("empty-damage-bounds")
    }
    unsafe {
        printf("ui_win32 empty-damage PASS renders=%u full_repaints=%u damage=%u\n",
               st.renders, st.full_repaints, st.last_damage_count)
    }
    return true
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
    if(ui_native::win32_vsync_available()) {
        if(st.vsync_waits == 0u64) { return fail("smoke-vsync-waits") }
    } else if(st.vsync_waits != 0u64) {
        return fail("smoke-vsync-unexpected")
    }
    if(st.partial_presents + st.full_presents != st.presents) { return fail("smoke-present-counter-split") }
    if(st.full_presents == 0u64) { return fail("smoke-full-present") }
    if(app.clicks != 1u32 || app.commands != 1u32 || !app.toggled) { return fail("smoke-click-command") }
    if(app.text_count == 0u32 || app.last_text_len != 1u32) { return fail("smoke-text") }
    if(!app.closed) { return fail("smoke-on-close") }
    if(st.close_seen) { return fail("smoke-unexpected-close") }
    unsafe {
        printf("ui_win32 smoke-click PASS renders=%u presents=%u frames=%u clicks=%u commands=%u text=%u views=%u size=%ux%u scale=%.2f partial=%llu full=%llu vsync_waits=%llu\n",
               st.renders, st.presents, st.frames, app.clicks, app.commands, app.text_count, g_views,
               st.width, st.height, st.scale as double, st.partial_presents, st.full_presents, st.vsync_waits)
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
    var fixture = false
    unsafe {
        if(argc >= 2) {
            var arg1 = argv[1]
            if(arg1 != null) {
                var v = string_view.make_no_len(arg1)
                if(v.equals_with_len("--a11y-fixture", 14u)) { fixture = true }
            }
        }
    }
    if(fixture) { return win32_a11y_fixture_tests::fixture_run() }
    if(!win32_tests::mapping_checks()) { return 1 }
    if(!win32_tests::host_contract_checks()) { return 1 }
    if(!win32_tests::presenter_checks()) { return 1 }
    if(!win32_clipboard_tests::clipboard_run()) { return 1 }
    if(!win32_tests::headless_path_check()) { return 1 }
    if(!win32_window_ctx_tests::run()) { return 1 }
    if(!win32_tests::empty_damage_accounting()) { return 1 }
    if(!win32_tests::smoke_click_key()) { return 1 }
    if(!win32_tests::smoke_window_close()) { return 1 }
    if(!win32_mw_tests::multiwindow_run()) { return 1 }
    if(!win32_ime_tests::ime_long_commit_echo_checked()) { return 1 }
    if(!win32_ime_tests::ime_run()) { return 1 }
    if(!win32_shell_tests::shell_run()) { return 1 }
    if(!win32_text_tests::text_queue_run()) { return 1 }
    unsafe {
        var c = ui_native::win32_host_caps()
        printf("ui_win32 caps partial=%d vsync=%d multi_window=%d ime=%d clipboard_images=%d drop_files=%d menus=%d notifications=%d a11y=%d\n",
            c.partial_present as int, c.vsync as int, c.multi_window as int, c.ime as int,
            c.clipboard_images as int, c.drop_files as int, c.native_menus as int,
            c.notifications as int, c.a11y as int)
        printf("ui_win32 ALL PASS\n")
    }
    return 0
}

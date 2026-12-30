// P3.6a/c Windows multi-window tests: real primary + extra top-level Win32
// windows with distinct per-window content/pixels/focus/command dispatch,
// title/size registry updates, extra close leaving primary alive, and primary
// close exiting cleanly.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace win32_mw_tests {

public func fail(name : *char) : bool {
    unsafe { printf("ui_win32 mw FAIL %s\n", name) }
    return false
}

@thread_local @never_destructed var g_mw_second : WindowId = zeroed<WindowId>()
@thread_local @never_destructed var g_mw_primary : WindowId = zeroed<WindowId>()
@thread_local @never_destructed var g_mw_extra_cmds : u32 = 0u32
@thread_local @never_destructed var g_mw_primary_cmds : u32 = 0u32
@thread_local @never_destructed var g_mw_extra_cmd_window_ok : bool = false
@thread_local @never_destructed var g_mw_saw_after_close : bool = false
@thread_local @never_destructed var g_mw_fail_stage : u32 = 0u32
@thread_local @never_destructed var g_mw_step : u32 = 0u32
@thread_local @never_destructed var g_mw_timer : int = 0
@thread_local @never_destructed var g_mw_w0 : u32 = 0u32
@thread_local @never_destructed var g_mw_renders_before : u32 = 0u32
@thread_local @never_destructed var g_mw_primary_presents_before : u32 = 0u32
@thread_local @never_destructed var g_mw_menu_ok : bool = false
@thread_local @never_destructed var g_mw_notify_ok : bool = false

func mw_mark(stage : u32) : bool {
    if(g_mw_fail_stage == 0u32) { g_mw_fail_stage = stage }
    return false
}

public struct MultiApp {
    var primary : WindowId
    var second : WindowId
    var opened : bool
    var saw_two : bool
    var saw_after_close : bool
    var primary_cmds : u32
    var extra_cmds : u32
    var extra_cmd_window_ok : bool
    var close_called : bool
    var edit_after_close : bool
    var updates : u32
}

impl Application for MultiApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.primary = frame.window
        unsafe { g_mw_primary = frame.window }
        var spec = WindowSpec.make()
        spec.title = "Inspector"
        spec.size = Size.new(300.0f, 200.0f)
        var r = ctx.open_window(spec)
        if(r is Result.Err) { return Result.Ok<Unit,UiError>(Unit{}) }
        var Ok(id) = r else return Result.Ok<Unit,UiError>(Unit{})
        self.second = id
        unsafe { g_mw_second = id }
        self.opened = id.is_valid()
        if(ctx.windows().size() == 2u32) { self.saw_two = true }
        // Keep a primary edit/IME session alive across the extra window's
        // render and close; the host must restore the primary edit slot.
        var _edit = ctx.begin_edit(key("mw_edit"), "seed", false, false, 64u32)
        ctx.request_view()
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var extra = frame.window.equals_window(self.second)
        var root = ui_internal::view_root(b)
        var bg : ColorToken = ColorToken.Surface
        var btn_bg : ColorToken = ColorToken.Primary
        var cmd_id : u32 = 901u32
        var test_name : string = "mw-primary-btn"
        if(extra) {
            bg = ColorToken.Primary
            btn_bg = ColorToken.Danger
            cmd_id = 902u32
            test_name = "mw-extra-btn"
        }
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(bg))
        var btn = b.row(key("mw_button"), Style.new().width(Dim.Px(160.0f)).height(Dim.Px(80.0f)).background(btn_bg).radius(Radius.MD))
        b.command(btn, CommandId.make(cmd_id))
        b.focusable(btn, 0i32)
        b.test_id(btn, test_name.to_view())
        b.child(root, btn)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.updates = self.updates + 1u32
        if(ev.kind == EventKind.Command) {
            switch(ev.payload) {
                Command(p) => {
                    if(p.id.raw() == 902u32) {
                        self.extra_cmds = self.extra_cmds + 1u32
                        self.extra_cmd_window_ok = ev.window.equals_window(self.second)
                        unsafe {
                            g_mw_extra_cmds = self.extra_cmds
                            g_mw_extra_cmd_window_ok = self.extra_cmd_window_ok
                        }
                        // Native shell calls made while handling an extra-window
                        // event must target that window, not the primary.
                        var host = ui_native::win32_host_current()
                        if(host != null) {
                            var extra_hwnd = unsafe(ui_native::win32_host_active_window_hwnd(host))
                            if(extra_hwnd != null) {
                                var items = vector<ui_native::NativeMenuItem>()
                                items.push(ui_native::NativeMenuItem.item("Extra Menu", CommandId.make(903u32), true, false))
                                var mr = ui_native::Win32NativeMenu.build(items.as_span())
                                if(mr is Result.Ok) {
                                    var Ok(menu) = mr else return Result.Ok<Unit,UiError>(Unit{})
                                    unsafe { menu.bind_host(host) }
                                    var _posted = menu.activate_index(0u32)
                                    menu.close()
                                }
                                if(ui_native::win32_notifications_available()) {
                                    var nr = ui_native::NativeNotification.create("Extra window", "Owned by extra", "info")
                                    if(nr is Result.Ok) {
                                        var Ok(nn) = nr else return Result.Ok<Unit,UiError>(Unit{})
                                        var sr = nn.show()
                                        if(sr is Result.Ok && nn.owner_hwnd == extra_hwnd) {
                                            unsafe { g_mw_notify_ok = true }
                                        }
                                        nn.close()
                                    }
                                } else {
                                    unsafe { g_mw_notify_ok = true }
                                }
                            }
                        }
                    } else if(p.id.raw() == 903u32) {
                        if(ev.window.equals_window(self.second)) { unsafe { g_mw_menu_ok = true } }
                    } else if(p.id.raw() == 901u32) {
                        self.primary_cmds = self.primary_cmds + 1u32
                        unsafe { g_mw_primary_cmds = self.primary_cmds }
                    }
                }
                default => { }
            }
        }
        var count = ctx.windows().size()
        if(count == 2u32) { self.saw_two = true }
        if(self.opened && count == 1u32) {
            self.saw_after_close = true
            self.edit_after_close = ctx.edit_active() && ctx.edit_text().equals_with_len("seed", 4u)
            unsafe { g_mw_saw_after_close = true }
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

func mw_cancel_timer() {
    unsafe {
        if(g_mw_timer > 0) {
            window::raw::window_cancel_timer(g_mw_timer)
            g_mw_timer = 0
        }
    }
}

func mw_step_cb(data : *mut void) {
    unsafe {
        if(g_mw_fail_stage != 0u32) {
            mw_cancel_timer()
            window::raw::window_quit()
            return
        }
        g_mw_step = g_mw_step + 1u32
        var step = g_mw_step
        var host = ui_native::win32_host_current()
        if(host == null) {
            var _f = mw_mark(1u32)
            mw_cancel_timer()
            window::raw::window_quit()
            return
        }
        if(step == 1u32) {
            var info = ui_native::win32_host_info(host)
            if(!info.caps.multi_window) { var _f = mw_mark(2u32) }
            if(ui_native::win32_host_extra_count(host) != 1u32) { var _f = mw_mark(3u32) }
            if(!ui_native::win32_host_extra_mapped(host, 0u32)) { var _f = mw_mark(4u32) }
            if(!ui_native::win32_host_extra_id(host, 0u32).equals_window(g_mw_second)) { var _f = mw_mark(5u32) }
            if(ui_native::win32_host_extra_renders(host, 0u32) == 0u32) { var _f = mw_mark(6u32) }
            if(ui_native::win32_host_extra_presents_at(host, 0u32) == 0u32) { var _f = mw_mark(7u32) }
            var ph = ui_native::win32_host_primary_pixel_hash(host)
            var eh = ui_native::win32_host_extra_pixel_hash(host, 0u32)
            if(ph == 0u64 || eh == 0u64 || ph == eh) { var _f = mw_mark(8u32) }
            var pc = ui_native::win32_host_primary_pixel(host, 8u32, 8u32)
            var ec = ui_native::win32_host_extra_pixel(host, 0u32, 8u32, 8u32)
            if(pc.r == ec.r && pc.g == ec.g && pc.b == ec.b) { var _f = mw_mark(9u32) }
            var es = ui_native::win32_host_extra_size(host, 0u32)
            var exp_w = (300.0f * info.scale) as u32
            var exp_h = (200.0f * info.scale) as u32
            if(es.width != exp_w as float || es.height != exp_h as float) { var _f = mw_mark(10u32) }
            if(!ui_native::win32_host_focus_window(host, g_mw_second)) { var _f = mw_mark(11u32) }
            if(!ui_native::win32_host_focused_window(host).equals_window(g_mw_second)) { var _f = mw_mark(12u32) }
            if(!ui_native::win32_host_extra_click(host, 0u32, 40, 30)) { var _f = mw_mark(13u32) }
        } else if(step == 2u32) {
            if(g_mw_extra_cmds != 1u32) { var _f = mw_mark(20u32) }
            if(g_mw_primary_cmds != 0u32) { var _f = mw_mark(21u32) }
            if(!g_mw_extra_cmd_window_ok) { var _f = mw_mark(22u32) }
            var es = ui_native::win32_host_extra_size(host, 0u32)
            g_mw_w0 = es.width as u32
            g_mw_renders_before = ui_native::win32_host_extra_renders(host, 0u32)
            g_mw_primary_presents_before = ui_native::win32_host_presents(host)
            if(!ui_native::win32_host_set_window_title(host, g_mw_second, "Inspector Live")) { var _f = mw_mark(23u32) }
            if(!ui_native::win32_host_set_window_size(host, g_mw_second, 400.0f, 280.0f)) { var _f = mw_mark(24u32) }
        } else if(step == 3u32) {
            var title = ui_native::win32_host_extra_title(host, 0u32)
            if(!title.equals_with_len("Inspector Live", 14u)) { var _f = mw_mark(30u32) }
            var es = ui_native::win32_host_extra_size(host, 0u32)
            if((es.width as u32) <= g_mw_w0) { var _f = mw_mark(31u32) }
            if(ui_native::win32_host_extra_renders(host, 0u32) <= g_mw_renders_before) { var _f = mw_mark(32u32) }
            if(!g_mw_menu_ok) { var _f = mw_mark(34u32) }
            if(!g_mw_notify_ok) { var _f = mw_mark(35u32) }
            if(!ui_native::win32_host_request_close_window(host, g_mw_second)) { var _f = mw_mark(33u32) }
        } else if(step == 4u32) {
            if(ui_native::win32_host_extra_count(host) != 0u32) { var _f = mw_mark(40u32) }
            if(ui_native::win32_host_extra_destroyed(host) == 0u32) { var _f = mw_mark(41u32) }
            if(ui_native::win32_host_presents(host) <= g_mw_primary_presents_before) { var _f = mw_mark(42u32) }
            if(!g_mw_saw_after_close) { var _f = mw_mark(43u32) }
            var pid = ui_native::win32_host_primary_id(host)
            if(!ui_native::win32_host_request_close_window(host, pid)) { var _f = mw_mark(44u32) }
            mw_cancel_timer()
        } else {
            var _f = mw_mark(50u32)
            mw_cancel_timer()
            window::raw::window_quit()
        }
        if(g_mw_fail_stage != 0u32) {
            mw_cancel_timer()
            window::raw::window_quit()
        }
    }
}

public func multiwindow_run() : bool {
    unsafe {
        g_mw_second = zeroed<WindowId>()
        g_mw_primary = zeroed<WindowId>()
        g_mw_extra_cmds = 0u32
        g_mw_primary_cmds = 0u32
        g_mw_extra_cmd_window_ok = false
        g_mw_saw_after_close = false
        g_mw_fail_stage = 0u32
        g_mw_step = 0u32
        g_mw_timer = 0
        g_mw_w0 = 0u32
        g_mw_renders_before = 0u32
        g_mw_primary_presents_before = 0u32
        g_mw_menu_ok = false
        g_mw_notify_ok = false
    }
    var app = MultiApp {
        primary : zeroed<WindowId>(), second : zeroed<WindowId>(), opened : false,
        saw_two : false, saw_after_close : false, primary_cmds : 0u32, extra_cmds : 0u32,
        extra_cmd_window_ok : false, close_called : false, edit_after_close : false, updates : 0u32
    }
    var o = Options.make()
    o.width = 240; o.height = 160; o.headless = false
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
        g_mw_timer = window::raw::window_set_timer(100, mw_step_cb, null)
    }
    var r = run_with(&mut app, o)
    unsafe { mw_cancel_timer() }
    ui_native::clear_win32_test_plan()
    if(r is Result.Err) { return fail("run") }
    if(unsafe(g_mw_fail_stage) != 0u32) {
        unsafe { printf("ui_win32 mw FAIL stage=%u\n", g_mw_fail_stage) }
        return false
    }
    if(!app.opened || !app.saw_two) { return fail("app-registry") }
    if(app.primary_cmds != 0u32 || app.extra_cmds != 1u32 || !app.extra_cmd_window_ok) { return fail("app-command") }
    if(!app.saw_after_close) { return fail("app-after-close") }
    if(!app.edit_after_close) { return fail("primary-edit-after-close") }
    if(!app.close_called) { return fail("app-on-close") }
    unsafe {
        printf("ui_win32 multiwindow PASS extra_cmds=%u primary_cmds=%u updates=%u\n",
               app.extra_cmds, app.primary_cmds, app.updates)
    }
    return true
}

}

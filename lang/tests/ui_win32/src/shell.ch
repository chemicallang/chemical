// P3.6b Windows native shell tests: real Win32 popup menu build + WM_COMMAND
// dispatch into the live host queue, bounded native modal message dialog with
// a real Win32 timer response in the nested loop, comdlg32 file-dialog
// validation/state, and honest typed-unsupported notifications.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace win32_shell_tests {

public func fail(name : *char) : bool {
    unsafe { printf("ui_win32 shell FAIL %s\n", name) }
    return false
}

@thread_local @never_destructed var g_shell_fail_stage : u32 = 0u32
@thread_local @never_destructed var g_shell_step : u32 = 0u32
@thread_local @never_destructed var g_shell_timer : int = 0
@thread_local @never_destructed var g_shell_primary : WindowId = zeroed<WindowId>()
@thread_local @never_destructed var g_modal_timer : int = 0
@thread_local @never_destructed var g_modal_ptr : *mut ui_native::Win32MessageDialog = null

func shell_mark(stage : u32) : bool {
    if(g_shell_fail_stage == 0u32) { g_shell_fail_stage = stage }
    return false
}

public struct ShellApp {
    var primary : WindowId
    var commands : u32
    var last : u32
    var updates : u32
    var close_called : bool
}

impl Application for ShellApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.primary = frame.window
        unsafe { g_shell_primary = frame.window }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.updates = self.updates + 1u32
        if(ev.kind == EventKind.Command) {
            self.commands = self.commands + 1u32
            switch(ev.payload) {
                Command(p) => { self.last = p.id.raw() }
                default => { }
            }
            unsafe {
                g_shell_command_count = self.commands
                g_shell_commands = self.last
            }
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

func shell_cancel_timer() {
    unsafe {
        if(g_shell_timer > 0) {
            window::raw::window_cancel_timer(g_shell_timer)
            g_shell_timer = 0
        }
    }
}

func shell_bounds() : bool {
    var empty = vector<ui_native::NativeMenuItem>()
    var r0 = ui_native::Win32NativeMenu.build(empty.as_span())
    if(r0 is Result.Ok) { return shell_mark(10u32) }

    var many = vector<ui_native::NativeMenuItem>()
    var i : u32 = 0u32
    while(i < 33u32) {
        many.push(ui_native::NativeMenuItem.item("Item", CommandId.make(100u32 + i), true, false))
        i = i + 1u32
    }
    var r1 = ui_native::Win32NativeMenu.build(many.as_span())
    if(r1 is Result.Ok) { return shell_mark(11u32) }

    var bad = vector<ui_native::NativeMenuItem>()
    bad.push(ui_native::NativeMenuItem.item("", CommandId.make(1u32), true, false))
    var r2 = ui_native::Win32NativeMenu.build(bad.as_span())
    if(r2 is Result.Ok) { return shell_mark(12u32) }

    bad.clear()
    bad.push(ui_native::NativeMenuItem.item("x", CommandId.make(0u32), true, false))
    var r3 = ui_native::Win32NativeMenu.build(bad.as_span())
    if(r3 is Result.Ok) { return shell_mark(13u32) }

    bad.clear()
    bad.push(ui_native::NativeMenuItem.item("wide", CommandId.make(0x10000u32), true, false))
    var r4 = ui_native::Win32NativeMenu.build(bad.as_span())
    if(r4 is Result.Ok) { return shell_mark(14u32) }

    var f = vector<ui_native::NativeFileFilter>()
    var j : u32 = 0u32
    while(j < 9u32) {
        f.push(ui_native::NativeFileFilter.filter("Text", "*.txt"))
        j = j + 1u32
    }
    var r5 = unsafe(ui_native::Win32FileDialog.open("Open", f.as_span(), false, null))
    if(r5 is Result.Ok) { return shell_mark(15u32) }

    var b = vector<ui_native::NativeMessageButton>()
    b.push(ui_native::NativeMessageButton.button("A", 0u32, false))
    var r6 = ui_native::Win32MessageDialog.open("T", "B", ui_native::NativeMessageKind.Info, b.as_span(), null)
    if(r6 is Result.Ok) { return shell_mark(16u32) }

    b.clear()
    b.push(ui_native::NativeMessageButton.button("A", 1u32, false))
    b.push(ui_native::NativeMessageButton.button("B", 2u32, false))
    b.push(ui_native::NativeMessageButton.button("C", 3u32, false))
    b.push(ui_native::NativeMessageButton.button("D", 4u32, false))
    var r7 = ui_native::Win32MessageDialog.open("T", "B", ui_native::NativeMessageKind.Info, b.as_span(), null)
    if(r7 is Result.Ok) { return shell_mark(17u32) }
    return true
}

func shell_file_state() : bool {
    var filters = vector<ui_native::NativeFileFilter>()
    filters.push(ui_native::NativeFileFilter.filter("Text", "*.txt"))
    filters.push(ui_native::NativeFileFilter.filter("All", "*"))
    var r = unsafe(ui_native::Win32FileDialog.open("Native file", filters.as_span(), false, null, ""))
    if(r is Result.Err) { return shell_mark(20u32) }
    var Ok(d) = r else return false
    if(!d.is_valid() || !d.is_pending()) { return shell_mark(21u32) }
    if(d.status() != ui_native::NativeDialogStatus.Pending) { return shell_mark(22u32) }
    if(d.take_path().is_some()) { return shell_mark(23u32) }
    if(!d.set_filename("C:\\temp\\x.txt") || !d.set_start_folder("C:\\temp") || !d.set_current_name("y.txt")) { return shell_mark(24u32) }
    if(!d.respond_cancel()) { return shell_mark(25u32) }
    if(d.status() != ui_native::NativeDialogStatus.Cancelled) { return shell_mark(26u32) }
    if(d.response_count() != 1u32 || d.last_response() != -6) { return shell_mark(27u32) }
    if(d.respond_cancel()) { return shell_mark(28u32) }
    if(d.take_path().is_some()) { return shell_mark(29u32) }
    d.close()
    if(d.is_valid()) { return shell_mark(30u32) }
    if(d.run_modal() != ui_native::NativeDialogStatus.Failed) { return shell_mark(31u32) }
    return true
}

func make_repeat(ch : char, n : u32) : string {
    var out = string()
    var i : u32 = 0u32
    while(i < n) { out.append(ch); i = i + 1u32 }
    return out
}

func shell_notifications(inside_host : bool) : bool {
    // Validation: missing / oversize / embedded NUL are typed InvalidArgument
    // and never create a tray icon.
    var r0 = ui_native::NativeNotification.create("", "body", "")
    if(!(r0 is Result.Err)) { return shell_mark(35u32) }
    var r0b = ui_native::NativeNotification.create("title", "", "")
    if(!(r0b is Result.Err)) { return shell_mark(34u32) }
    var long_title = make_repeat('x', 64u32)
    var r_lt = ui_native::NativeNotification.create(long_title.to_view(), "body", "info")
    if(!(r_lt is Result.Err)) { return shell_mark(33u32) }
    var Err(e_lt) = r_lt else return false
    if(e_lt.code() != ErrorCode.InvalidArgument) { return shell_mark(32u32) }
    var long_body = make_repeat('y', 256u32)
    var r_lb = ui_native::NativeNotification.create("title", long_body.to_view(), "info")
    if(!(r_lb is Result.Err)) { return shell_mark(31u32) }
    var long_icon = make_repeat('i', 65u32)
    var r_li = ui_native::NativeNotification.create("title", "body", long_icon.to_view())
    if(!(r_li is Result.Err)) { return shell_mark(30u32) }
    var nulbuf = vector<char>()
    nulbuf.push('a'); nulbuf.push(0 as char); nulbuf.push('b'); nulbuf.push(0 as char)
    var nv = unsafe(string_view(nulbuf.mutable_data(), 3u))
    var r_nul = ui_native::NativeNotification.create(nv, "body", "info")
    if(!(r_nul is Result.Err)) { return shell_mark(29u32) }

    var before_refs = ui_native::notification_ref_count()
    var r = ui_native::NativeNotification.create("Chem 通知", "Body 🌍 text", "info")
    if(r is Result.Err) { return shell_mark(36u32) }
    var Ok(n) = r else return false
    if(n.is_open()) { return shell_mark(37u32) }
    var s = n.show()
    var available = ui_native::win32_notifications_available()
    if(available) {
        if(s is Result.Err) { return shell_mark(38u32) }
        if(!n.is_open()) { return shell_mark(39u32) }
        if(ui_native::notification_ref_count() != before_refs + 1u32) { return shell_mark(40u32) }
        if(n.error().size() != 0u) { return shell_mark(41u32) }
        // Re-showing an open notification replaces its tray icon without
        // leaking a reference.
        var s2 = n.show()
        if(s2 is Result.Err) { return shell_mark(42u32) }
        if(!n.is_open() || ui_native::notification_ref_count() != before_refs + 1u32) { return shell_mark(43u32) }
        // Second concurrent notification increments the refcount.
        var r2 = ui_native::NativeNotification.create("Second", "Second body", "warning")
        if(r2 is Result.Err) { return shell_mark(44u32) }
        var Ok(n2) = r2 else return false
        var s3 = n2.show()
        if(s3 is Result.Err) { return shell_mark(45u32) }
        if(ui_native::notification_ref_count() != before_refs + 2u32) { return shell_mark(46u32) }
        n2.close()
        if(n2.is_open() || ui_native::notification_ref_count() != before_refs + 1u32) { return shell_mark(47u32) }
        n.close()
        n.close()
        if(n.is_open() || ui_native::notification_ref_count() != before_refs) { return shell_mark(48u32) }
        if(n.error().size() != 0u) { return shell_mark(49u32) }
        // error-type notification icon variant maps to NIIF_ERROR path.
        var r3 = ui_native::NativeNotification.create("Error", "Error body", "error")
        if(r3 is Result.Err) { return shell_mark(27u32) }
        var Ok(n3) = r3 else return false
        var s4 = n3.show()
        if(s4 is Result.Err) { return shell_mark(28u32) }
        n3.close()
    } else {
        if(s is Result.Ok) { return shell_mark(26u32) }
        var Err(e) = s else return false
        if(e.code() != ErrorCode.Unsupported && e.code() != ErrorCode.Platform) { return shell_mark(25u32) }
        if(n.is_open()) { return shell_mark(24u32) }
        if(n.error().size() == 0u) { return shell_mark(23u32) }
        if(ui_native::notification_ref_count() != before_refs) { return shell_mark(22u32) }
        n.close()
        if(n.is_open() || n.error().size() != 0u) { return shell_mark(21u32) }
    }
    if(!inside_host) {
        // Standalone path (no active host): uses the hidden owner window; refs
        // returned to baseline after close.
        if(ui_native::notification_ref_count() != before_refs) { return shell_mark(20u32) }
    }
    return true
}

func shell_menu_activation(host : *mut ui_native::Win32Host) : bool {
    unsafe {
        if(host == null) { return shell_mark(50u32) }
        var info = ui_native::win32_host_info(host)
        if(!info.caps.native_menus) { return shell_mark(51u32) }
        if(info.caps.notifications != ui_native::win32_notifications_available()) { return shell_mark(52u32) }
        if(!info.caps.multi_window || !info.caps.ime) { return shell_mark(53u32) }
        if(!info.caps.partial_present) { return shell_mark(50u32) }

        var items = vector<ui_native::NativeMenuItem>()
        items.push(ui_native::NativeMenuItem.item("Open", CommandId.make(301u32), true, false))
        items.push(ui_native::NativeMenuItem.item("Disabled", CommandId.make(302u32), false, false))
        items.push(ui_native::NativeMenuItem.sep())
        items.push(ui_native::NativeMenuItem.item("Quit", CommandId.make(303u32), true, false))
        var r = ui_native::Win32NativeMenu.build(items.as_span())
        if(r is Result.Err) { return shell_mark(54u32) }
        var Ok(menu) = r else return false
        if(!menu.is_valid() || menu.item_count() != 4u32) { return shell_mark(55u32) }
        if(menu.activate_index(0u32)) { return shell_mark(56u32) }
        var null_host : *mut ui_native::Win32Host = null
        var sr = menu.show_at(null_host, 10.0f, 10.0f)
        if(sr is Result.Ok) { return shell_mark(57u32) }
        menu.bind_host(host)
        if(menu.activate_index(1u32)) { return shell_mark(58u32) }
        if(menu.activate_index(2u32)) { return shell_mark(59u32) }
        if(!menu.activate_index(0u32)) { return shell_mark(60u32) }
        menu.popdown()
        menu.close()
        if(menu.is_valid()) { return shell_mark(61u32) }
        return true
    }
}

@thread_local @never_destructed var g_shell_modal_seen : bool = false
func shell_modal_respond_cb(data : *mut void) {
    unsafe {
        if(ui_native::win32_host_modal_active()) { g_shell_modal_seen = true }
        var p = g_modal_ptr
        g_modal_ptr = null
        if(p != null) {
            var _r = p.respond(402u32)
        }
        var t = g_modal_timer
        g_modal_timer = 0
        if(t > 0) { window::raw::window_cancel_timer(t) }
    }
}

func shell_modal_dialog(host : *mut ui_native::Win32Host) : bool {
    unsafe {
        if(host == null) { return shell_mark(70u32) }
        var owner = ui_native::win32_host_window_hwnd(host, ui_native::win32_host_primary_id(host))
        if(owner == null) { return shell_mark(71u32) }
        var buttons = vector<ui_native::NativeMessageButton>()
        buttons.push(ui_native::NativeMessageButton.button("Yes", 401u32, true))
        buttons.push(ui_native::NativeMessageButton.button("No", 402u32, false))
        var r = ui_native::Win32MessageDialog.open("Question", "Continue?", ui_native::NativeMessageKind.Question, buttons.as_span(), owner)
        if(r is Result.Err) { return shell_mark(72u32) }
        var Ok(dlg) = r else return false
        if(!dlg.is_valid() || !dlg.is_pending()) { return shell_mark(73u32) }
        if(dlg.respond(999u32)) { return shell_mark(74u32) }
        g_modal_ptr = &raw mut dlg
        g_shell_modal_seen = false
        // Host timer ticks during the nested modal message loop must be paused.
        g_modal_timer = window::raw::window_set_timer(20, shell_modal_respond_cb, null)
        if(g_modal_timer <= 0) { g_modal_ptr = null; return shell_mark(75u32) }
        var act = dlg.run_modal()
        if(!g_shell_modal_seen) { return shell_mark(82u32) }
        if(ui_native::win32_host_modal_active()) { return shell_mark(83u32) }
        var t = g_modal_timer
        g_modal_timer = 0
        if(t > 0) { window::raw::window_cancel_timer(t) }
        g_modal_ptr = null
        if(act.is_none()) { return shell_mark(76u32) }
        var Some(v) = act else return false
        if(v != 402u32) { return shell_mark(77u32) }
        if(dlg.status() != ui_native::NativeDialogStatus.Accepted) { return shell_mark(78u32) }
        if(dlg.is_pending()) { return shell_mark(79u32) }
        var ta = dlg.take_action()
        if(ta.is_none()) { return shell_mark(80u32) }
        var Some(tv) = ta else return false
        if(tv != 402u32) { return shell_mark(81u32) }
        dlg.close()
        return true
    }
}

func shell_step_cb(data : *mut void) {
    unsafe {
        if(g_shell_fail_stage != 0u32) {
            shell_cancel_timer()
            window::raw::window_quit()
            return
        }
        g_shell_step = g_shell_step + 1u32
        var step = g_shell_step
        var host = ui_native::win32_host_current()
        if(host == null) {
            var _f = shell_mark(90u32)
            shell_cancel_timer()
            window::raw::window_quit()
            return
        }
        if(step == 1u32) {
            if(!shell_bounds()) { }
            if(g_shell_fail_stage == 0u32 && !shell_file_state()) { }
            if(g_shell_fail_stage == 0u32 && !shell_notifications(true)) { }
            if(g_shell_fail_stage == 0u32 && !shell_menu_activation(host)) { }
        } else if(step == 2u32) {
            // Step 1 posted WM_COMMAND(301) to the primary window; the host
            // subclass proc maps it to EventKind.Command and dispatches it.
            if(g_shell_commands != 301u32) { var _f = shell_mark(91u32) }
            if(g_shell_command_count != 1u32) { var _f = shell_mark(92u32) }
            if(g_shell_fail_stage == 0u32 && !shell_modal_dialog(host)) { }
        } else if(step == 3u32) {
            if(g_shell_commands != 301u32) { var _f = shell_mark(93u32) }
            var primary = ui_native::win32_host_primary_id(host)
            var _c = ui_native::win32_host_request_close_window(host, primary)
            shell_cancel_timer()
        } else {
            var _f = shell_mark(94u32)
            shell_cancel_timer()
            window::raw::window_quit()
        }
        if(g_shell_fail_stage != 0u32) {
            shell_cancel_timer()
            window::raw::window_quit()
        }
    }
}

// The app state lives in a global mirror so the timer callback can assert the
// command was dispatched through the real host queue between steps.
@thread_local @never_destructed var g_shell_commands : u32 = 0u32
@thread_local @never_destructed var g_shell_command_count : u32 = 0u32

public func shell_run() : bool {
    unsafe {
        g_shell_fail_stage = 0u32
        g_shell_step = 0u32
        g_shell_timer = 0
        g_shell_primary = zeroed<WindowId>()
        g_modal_timer = 0
        g_modal_ptr = null
        g_shell_commands = 0u32
        g_shell_command_count = 0u32
    }
    if(!shell_notifications(false)) { return false }
    var app = ShellApp { primary : zeroed<WindowId>(), commands : 0u32, last : 0u32, updates : 0u32, close_called : false }
    var o = Options.make()
    o.width = 320; o.height = 220; o.headless = false
    o.renderer = Renderer.Cpu
    o.fixed_time = true
    o.scale = 1.0f
    o.max_frames = 0u32
    ui_native::set_win32_test_plan(ui_native::Win32TestPlan {
        quit_after_ms : 5000u32,
        click_after_ms : 0u32, click_x : 0, click_y : 0,
        key_after_ms : 0u32, key_vk : 0, key_char : 0u32,
        resize_after_ms : 0u32, resize_w : 0, resize_h : 0,
        close_after_ms : 0u32
    })
    unsafe {
        g_shell_timer = window::raw::window_set_timer(160, shell_step_cb, null)
    }
    var r = run_with(&mut app, o)
    unsafe {
        shell_cancel_timer()
        if(g_modal_timer > 0) { window::raw::window_cancel_timer(g_modal_timer); g_modal_timer = 0 }
        g_modal_ptr = null
    }
    ui_native::clear_win32_test_plan()
    if(r is Result.Err) { return fail("run") }
    if(unsafe(g_shell_fail_stage) != 0u32) {
        unsafe { printf("ui_win32 shell FAIL stage=%u\n", g_shell_fail_stage) }
        return false
    }
    if(!app.close_called) { return fail("on-close") }
    if(app.commands != 1u32 || app.last != 301u32) {
        unsafe { printf("ui_win32 shell FAIL commands=%u last=%u\n", app.commands, app.last) }
        return false
    }
    unsafe {
        printf("ui_win32 shell PASS menus=win32-popup command=301 modal_action=402 file_state=ok notify=%s refs=%u updates=%u\n",
            if(ui_native::win32_notifications_available()) "shell-tray" else "typed-unsupported",
            ui_native::notification_ref_count(), app.updates)
    }
    return true
}

}

// P5.1 real debug-server probe app. It is a normal ui_native application: the
// Python probe talks to the local TCP server started from Options.debug_port.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

public struct DebugApp {
    var saved : u32
    var audit_fixture : bool
    var text : string
    var clicks : u32
    var doubles : u32
    var moves : u32
    var keys : u32
    var scrolls : u32
    var presses : u32
    var releases : u32
    var extra_window : bool
    var extra : WindowId
    var extra_commands : u32
}

func debug_edit_key() : Key { return key("debug_entry_edit") }

func debug_status_text(app : &DebugApp) : string {
    var s = string()
    s.append_view("clicks=")
    s.append_uinteger(app.clicks as ubigint)
    s.append_view(" doubles=")
    s.append_uinteger(app.doubles as ubigint)
    s.append_view(" moves=")
    s.append_uinteger(app.moves as ubigint)
    s.append_view(" keys=")
    s.append_uinteger(app.keys as ubigint)
    s.append_view(" scrolls=")
    s.append_uinteger(app.scrolls as ubigint)
    s.append_view(" presses=")
    s.append_uinteger(app.presses as ubigint)
    s.append_view(" releases=")
    s.append_uinteger(app.releases as ubigint)
    s.append_view(" extra_commands=")
    s.append_uinteger(app.extra_commands as ubigint)
    s.append_view(" text=")
    s.append_view(app.text.to_view())
    return s
}

func debug_sem(role : Role, label : string_view) : Semantics {
    var s = ui_internal::semantics_empty()
    s.role = role
    s.label = label
    return s
}

impl Application for DebugApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        // P5.4c: a real second toplevel owned by the app. The debug server can
        // list/focus/close it and target input/screenshot/audit/capture at it.
        if(self.extra_window) {
            var spec = WindowSpec.make()
            spec.title = "Debug Extra"
            spec.size = Size.new(360.0f, 240.0f)
            var r = ctx.open_window(spec)
            if(r is Result.Ok) {
                var Ok(id) = r else return Result.Ok<Unit,UiError>(Unit{})
                self.extra = id
                ctx.request_view()
            }
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col = b.column(key("debug_col"),
            Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.SM).gap(Space.XS))
        b.child(root, col)

        var heading = b.text(key("debug_heading"), "Debug Heading",
            Style.new().height(Dim.Px(32.0f)).text(TextRole.H1).foreground(ColorToken.OnSurface))
        var hs = debug_sem(Role.Heading, "Debug Heading")
        hs.level = 1u8
        b.semantics(heading, hs)
        b.test_id(heading, "debug-heading")
        b.child(col, heading)
        // P3.6c: content that exists only in the extra toplevel. Its audit
        // finding proves targeted audit uses that window's real tree.
        if(frame.window.equals_window(self.extra)) {
            var tiny = b.row(key("debug_extra_tiny"),
                Style.new().width(Dim.Px(12.0f)).height(Dim.Px(12.0f)).background(ColorToken.Danger))
            b.focusable(tiny, 0i32)
            b.command(tiny, CommandId.make(88u32))
            var tns = debug_sem(Role.Button, "Extra Tiny")
            tns.actions.focus = true
            tns.actions.press = true
            b.semantics(tiny, tns)
            b.test_id(tiny, "debug-extra-tiny")
            b.child(col, tiny)
        }

        // P5.1: a real ViewBuilder component wraps the action button so the
        // debug protocol publishes actual component/root metadata (not a
        // synthetic label). Component/Slot are transparent stack nodes.
        var panel = b.component(key("debug_panel"), "DebugPanel")
        var panel_root = ui_internal::component_root_of(&panel)
        var actions_slot = b.slot(panel, "actions")

        var btn = b.row(key("debug_button"), Style.new().width(Dim.Px(180.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.Primary).radius(Radius.SM))
        b.focusable(btn, 0i32)
        b.command(btn, CommandId.make(77u32))
        var bs = debug_sem(Role.Button, "Debug Action")
        bs.actions.focus = true
        bs.actions.press = true
        b.semantics(btn, bs)
        b.test_id(btn, "debug-action")
        b.child(actions_slot, btn)
        b.child(col, panel_root)
        var bl = b.text(key("debug_button_label"), "Debug Action",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnPrimary))
        b.child(btn, bl)

        var entry = b.row(key("debug_entry"), Style.new().width(Dim.Px(260.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.SurfaceRaised).radius(Radius.SM))
        b.focusable(entry, 0i32)
        var es = debug_sem(Role.TextField, "Debug Field")
        es.value = self.text.to_view()
        es.actions.focus = true
        es.actions.set_value = true
        b.semantics(entry, es)
        b.test_id(entry, "debug-entry")
        b.child(col, entry)
        var el = b.text(key("debug_entry_label"), self.text.to_view(),
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(entry, el)

        var list = b.column(key("debug_list"),
            Style.new().width(Dim.Px(260.0f)).height(Dim.Px(40.0f)).gap(Space.XS))
        var ls = debug_sem(Role.List, "Debug List")
        b.semantics(list, ls)
        b.test_id(list, "debug-list")
        b.child(col, list)
        var first = b.text(key("debug_item_first"), "First Item",
            Style.new().height(Dim.Px(24.0f)).text(TextRole.Body))
        var fis = debug_sem(Role.ListItem, "First Item")
        b.semantics(first, fis)
        b.child(list, first)
        var second = b.text(key("debug_item_second"), "Second Item",
            Style.new().height(Dim.Px(24.0f)).text(TextRole.Body))
        var sis = debug_sem(Role.ListItem, "Second Item")
        b.semantics(second, sis)
        b.child(list, second)

        // P5.7: a real scroll container so state.snapshot/restore can capture
        // and re-apply a non-zero scroll offset.
        var scroll = b.scroll(key("debug_scroll"),
            Style.new().width(Dim.Px(260.0f)).height(Dim.Px(32.0f)), Axis.Vertical)
        b.test_id(scroll, "debug-scroll")
        b.child(col, scroll)
        var scroll_inner = b.column(key("debug_scroll_inner"),
            Style.new().width(Dim.Fill()).height(Dim.Px(600.0f)).gap(Space.XS))
        b.child(scroll, scroll_inner)
        var si : u32 = 0u32
        while(si < 12u32) {
            var row = b.text(key_of("debug_scroll_row", si as u64), "Scroll Row",
                Style.new().height(Dim.Px(40.0f)).text(TextRole.Body))
            b.child(scroll_inner, row)
            si = si + 1u32
        }

        // P5.2 gesture pad: real pointer/keyboard gestures target this node so
        // the observable counters change only for deliberate input tests (the
        // P5.3 capture/replay action on debug-action stays pixel-stable).
        var pad = b.row(key("debug_gesture"),
            Style.new().width(Dim.Px(220.0f)).height(Dim.Px(48.0f)).background(ColorToken.SurfaceRaised).radius(Radius.SM))
        b.focusable(pad, 0i32)
        var ps = debug_sem(Role.Button, "Gesture Pad")
        ps.actions.focus = true
        ps.actions.press = true
        b.semantics(pad, ps)
        b.test_id(pad, "debug-gesture")
        b.child(col, pad)
        var pl = b.text(key("debug_gesture_label"), "Gesture Pad",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(pad, pl)

        // P5.2: real app state changed through the normal input path. The probe
        // reads this label after click/type/key/drag/scroll to prove the event
        // reached the application (not just the transport).
        var status_text = debug_status_text(self)
        var status = b.text(key("debug_status"), status_text.to_view(),
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        var ss = debug_sem(Role.Text, status_text.to_view())
        b.semantics(status, ss)
        b.test_id(status, "debug-status")
        b.child(col, status)

        // P5.6: a real error command. The probe subscribes, invokes this
        // button, and requires the host's actual UiError event (not a mock).
        var err_btn = b.row(key("debug_error_button"),
            Style.new().width(Dim.Px(180.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.Danger).radius(Radius.SM))
        b.focusable(err_btn, 0i32)
        b.command(err_btn, CommandId.make(78u32))
        var ebs = debug_sem(Role.Button, "Report Error")
        ebs.actions.focus = true
        ebs.actions.press = true
        b.semantics(err_btn, ebs)
        b.test_id(err_btn, "debug-error")
        b.child(col, err_btn)
        var ebl = b.text(key("debug_error_label"), "Report Error",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnDanger))
        b.child(err_btn, ebl)

        if(self.audit_fixture) {
            // Deliberately bad screen for audit.run. Each finding below is a
            // real semantics/layout fact, not a synthetic report:
            // low contrast, too-small target, missing name, overflow and a
            // skipped heading level.
            var low = b.text(key("audit_low_contrast"), "Low Contrast",
                Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.Surface))
            var ls2 = debug_sem(Role.Text, "Low Contrast")
            b.semantics(low, ls2)
            b.test_id(low, "audit-low")
            b.child(col, low)

            var small = b.row(key("audit_small_target"),
                Style.new().width(Dim.Px(10.0f)).height(Dim.Px(10.0f)).background(ColorToken.Primary))
            b.focusable(small, 0i32)
            var ss2 = debug_sem(Role.Button, "Tiny")
            ss2.actions.focus = true
            ss2.actions.press = true
            b.semantics(small, ss2)
            b.test_id(small, "audit-small")
            b.child(col, small)

            var unnamed = b.row(key("audit_missing_name"),
                Style.new().width(Dim.Px(44.0f)).height(Dim.Px(44.0f)).background(ColorToken.Primary))
            b.focusable(unnamed, 0i32)
            var us = debug_sem(Role.Button, "")
            us.actions.focus = true
            us.actions.press = true
            b.semantics(unnamed, us)
            b.test_id(unnamed, "audit-noname")
            b.child(col, unnamed)

            var wide = b.row(key("audit_overflow"),
                Style.new().width(Dim.Px(900.0f)).height(Dim.Px(24.0f)).background(ColorToken.Danger))
            var ws = debug_sem(Role.Group, "Wide")
            b.semantics(wide, ws)
            b.test_id(wide, "audit-wide")
            b.child(col, wide)

            var h3 = b.text(key("audit_heading_skip"), "Skipped Level",
                Style.new().height(Dim.Px(28.0f)).text(TextRole.H3))
            var h3s = debug_sem(Role.Heading, "Skipped Level")
            h3s.level = 3u8
            b.semantics(h3, h3s)
            b.test_id(h3, "audit-heading")
            b.child(col, h3)

            // Raw token fixture (raw text size). ui_lint flags raw tokens at the
            // source level; audit.run does not fabricate a live rule for it.
            var raw = b.text(key("audit_raw_token"), "Raw 13.7px",
                Style.new().text_style(TextStyle { family : FontFamily.Ui, family_name : "sans-serif",
                    size : 13.7f, weight : FontWeight.Regular, italic : false, line_height : 1.4f,
                    letter_spacing : 0.0f, features : TextFeatures { ligatures : false, tabular_numbers : false, slashed_zero : false, stylistic_set : 0u8, raw_tags : zeroed<[0]u32>() }, tab_size : 4u8 }))
            var rs2 = debug_sem(Role.Text, "Raw 13.7px")
            b.semantics(raw, rs2)
            b.test_id(raw, "audit-raw")
            b.child(col, raw)
        }
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var ek = debug_edit_key()
        var gesture_hit = ev.key.equals_key(key("debug_gesture"))
        if(ev.kind == EventKind.Focus) {
            if(ev.key.equals_key(key("debug_entry"))) {
                var _r = ctx.begin_edit(ek, self.text.to_view(), false, false, 64u32)
            }
        } else if(ev.kind == EventKind.Press) {
            if(gesture_hit) { self.presses = self.presses + 1u32 }
        } else if(ev.kind == EventKind.Release) {
            if(gesture_hit) { self.releases = self.releases + 1u32 }
        } else if(ev.kind == EventKind.PointerMove) {
            if(gesture_hit) { self.moves = self.moves + 1u32 }
        } else if(ev.kind == EventKind.Scroll) {
            if(gesture_hit) { self.scrolls = self.scrolls + 1u32 }
        } else if(ev.kind == EventKind.KeyDown) {
            self.keys = self.keys + 1u32
        } else if(ev.kind == EventKind.Click) {
            if(gesture_hit) { self.clicks = self.clicks + 1u32 }
        } else if(ev.kind == EventKind.DoubleClick) {
            if(gesture_hit) { self.doubles = self.doubles + 1u32 }
        }
        if(ev.kind == EventKind.TextInput || ev.kind == EventKind.KeyDown || ev.kind == EventKind.Frame) {
            var st = ctx.text_state(ek)
            if(st is Option.Some) {
                var Some(v) = st else return Result.Ok<Unit,UiError>(Unit{})
                if(!v.secure) {
                    var next = string()
                    next.append_view(&v.text)
                    if(!next.to_view().equals(&self.text.to_view())) {
                        self.text = next
                        ctx.request_view()
                    }
                }
            }
        }
        if(ev.kind == EventKind.Command) {
            if(self.extra_window && ev.window.equals_window(self.extra)) { self.extra_commands = self.extra_commands + 1u32 }
            self.saved = self.saved + 1u32
            var is_error = false
            switch(ev.payload) {
                Command(cp) => {
                    if(cp.id.raw() == 78u32) { is_error = true }
                }
                default => { }
            }
            if(is_error) {
                ctx.report_error(key("debug_error"), UiError.make(ErrorCode.PermissionDenied, "deliberate debug error"))
            } else {
                ctx.request_view()
                unsafe { var _ = write(1, "DEBUG_ACTION\n" as *void, 13u) }
            }
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        return CloseAction.Allow
    }
}

func debug_state_get_u32(value : &JsonValue, key : string_view, out : &mut u32) {
    if(!(value is JsonValue.Object)) { return }
    var Object(map) = value else return
    var k = string(key)
    var p = map.get_ptr(&k)
    if(p == null) { return }
    var val = unsafe(&*p)
    if(!(val is JsonValue.Number)) { return }
    var Number(s) = val else return
    var parsed = s.to_i64()
    if(parsed is Result.Err) { return }
    var Ok(n) = parsed else return
    if(n >= 0i64 && n <= 4294967295i64) { *out = n as u32 }
}

func debug_state_apply(value : &JsonValue, app : &mut DebugApp) {
    debug_state_get_u32(value, string_view("saved"), &mut app.saved)
    debug_state_get_u32(value, string_view("clicks"), &mut app.clicks)
    debug_state_get_u32(value, string_view("doubles"), &mut app.doubles)
    debug_state_get_u32(value, string_view("moves"), &mut app.moves)
    debug_state_get_u32(value, string_view("keys"), &mut app.keys)
    debug_state_get_u32(value, string_view("scrolls"), &mut app.scrolls)
    debug_state_get_u32(value, string_view("presses"), &mut app.presses)
    debug_state_get_u32(value, string_view("releases"), &mut app.releases)
    debug_state_get_u32(value, string_view("extra_commands"), &mut app.extra_commands)
}

impl StateHook for DebugApp {
    public func state_snapshot(&self) : string {
        var s = string()
        s.append_view("{\"saved\":")
        s.append_uinteger(self.saved as ubigint)
        s.append_view(",\"clicks\":")
        s.append_uinteger(self.clicks as ubigint)
        s.append_view(",\"doubles\":")
        s.append_uinteger(self.doubles as ubigint)
        s.append_view(",\"moves\":")
        s.append_uinteger(self.moves as ubigint)
        s.append_view(",\"keys\":")
        s.append_uinteger(self.keys as ubigint)
        s.append_view(",\"scrolls\":")
        s.append_uinteger(self.scrolls as ubigint)
        s.append_view(",\"presses\":")
        s.append_uinteger(self.presses as ubigint)
        s.append_view(",\"releases\":")
        s.append_uinteger(self.releases as ubigint)
        s.append_view(",\"extra_commands\":")
        s.append_uinteger(self.extra_commands as ubigint)
        s.append('}')
        return s
    }
    public func state_restore(&mut self, state : string_view) : Result<Unit,UiError> {
        var parsed = json::parse_with_limit(state, 4096u)
        if(parsed is Result.Err) {
            return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "app state is not JSON"))
        }
        var Ok(value) = parsed else return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Internal, "app state parse corrupt"))
        debug_state_apply(&value, self)
        return Result.Ok<Unit,UiError>(Unit{})
    }
}

func snapshot_bench(count : u32) {
    var bench_h = (count as float) * 16.0f + 32.0f
    var b = ui_internal::new_view_builder(count + 16u32, 1280.0f, bench_h)
    var root = ui_internal::view_root(&b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()))
    var col = b.column(key("bench_col"), Style.new().width(Dim.Fill()).height(Dim.Fill()))
    b.child(root, col)
    var i : u32 = 0u
    while(i < count) {
        var t = b.text(key_of("bench_row", i as u64), "Row",
            Style.new().height(Dim.Px(16.0f)).width(Dim.Fill()))
        b.child(col, t)
        i = i + 1u
    }
    var retained = ui_internal::new_retained_tree(count + 16u32)
    var rec = ui_internal::reconcile(&mut retained, &b)
    if(rec is Result.Err) {
        unsafe { var _ = printf("SNAPSHOT_BENCH failed=reconcile\n") }
        return
    }
    var layout = ui_internal::new_layout_state(count + 16u32)
    var lctx = ui_internal::new_layout_context(ui_internal::empty_text_context(), 1280.0f, bench_h)
    var theme = Theme.light()
    var _ls = ui_internal::layout_run(&mut layout, &b, &lctx, &theme)
    var vp = Size.new(1280.0f, bench_h)
    var sem = ui_internal::semantics_build(&b, &layout, &theme, vp, Option.None<Key>())
    var caps = HostCaps { partial_present : false, vsync : false, multi_window : false,
        ime : false, clipboard_images : false, drop_files : false,
        native_menus : false, notifications : false, a11y : false }
    var host = HostInfo { backend : string("bench"), scale : 1.0f, monitors : 1u32, caps : caps }
    var stats = headless_zero_stats()
    var t0 = std::chrono::Instant.now()
    var snap = ui_debug::snapshot_from_tree(&sem, vp, 1u64, 1u32, 1.0f, host, stats, "bench")
    var snapshot_us = t0.elapsed().as_micros()
    var t1 = std::chrono::Instant.now()
    var json = ui_debug::snapshot_json(&snap)
    var json_us = t1.elapsed().as_micros()
    unsafe {
        var _ = printf("SNAPSHOT_BENCH nodes=%u view_nodes=%u layout_nodes=%u snapshot_us=%.0f json_us=%.0f json_bytes=%llu\n",
            sem.nodes.size() as u32, ui_internal::view_node_count(&b),
            ui_internal::layout_node_count(&layout),
            snapshot_us as double, json_us as double, json.size() as u64)
    }
}

public func main(argc : int, argv : **char) : int {
    var port : u16 = 0u
    var bench = false
    var audit_fixture = false
    var extra_window = false
    var i = 1
    while(i < argc) {
        var arg = unsafe(std::string_view.make_no_len(unsafe(argv[i])))
        if(arg.starts_with(&string_view("--ui-debug-port="))) {
            var tail = arg.subview(16u, arg.size())
            var parsed = tail.to_int()
            switch(parsed) {
                Ok(v) => { if(v > 0 && v <= 65535) { port = v as u16 } }
                Err(e) => { }
            }
        }
        if(arg.starts_with(&string_view("--snapshot-bench"))) { bench = true }
        if(arg.starts_with(&string_view("--audit-fixture"))) { audit_fixture = true }
        if(arg.starts_with(&string_view("--extra-window"))) { extra_window = true }
        i = i + 1
    }
    if(bench) {
        snapshot_bench(10000u32)
        return 0
    }
    var app = DebugApp {
        saved : 0u32, audit_fixture : audit_fixture, text : string("sample value"),
        clicks : 0u32, doubles : 0u32, moves : 0u32, keys : 0u32, scrolls : 0u32,
        presses : 0u32, releases : 0u32,
        extra_window : extra_window, extra : zeroed<WindowId>(), extra_commands : 0u32
    }
    var options = Options.make()
    options.title = "Chemical UI Debug"
    options.width = 640
    options.height = 900
    options.debug_port = port
    options.max_frames = 0u32
    options.state_hook = app_state_hook(&mut app)
    var r = run_with(&mut app, options)
    if(r is Result.Ok) { return 0 }
    return 1
}

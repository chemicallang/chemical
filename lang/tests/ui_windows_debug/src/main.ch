// Real Windows debug-server test app. It is an ordinary ui_native app; the
// Python probe launches it with --ui-debug-port=N and drives the real TCP
// JSON-RPC server over 127.0.0.1. Fixed logical size + scale 1 keeps the DIB
// small on high-DPI hosts while still exercising the full Win32 pipeline.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

public struct WinDebugApp {
    var saved : u32
    var clicks : u32
    var presses : u32
    var releases : u32
    var moves : u32
    var scrolls : u32
    var keys : u32
    var doubles : u32
    var extra_commands : u32
    var text : string
    var extra_window : bool
    var extra : WindowId
    var audit_fixture : bool
}

func edit_key() : Key { return key("wd_entry_edit") }

func status_text(app : &WinDebugApp) : string {
    var s = string()
    s.append_view("saved=")
    s.append_uinteger(app.saved as ubigint)
    s.append_view(" clicks=")
    s.append_uinteger(app.clicks as ubigint)
    s.append_view(" keys=")
    s.append_uinteger(app.keys as ubigint)
    s.append_view(" moves=")
    s.append_uinteger(app.moves as ubigint)
    s.append_view(" scrolls=")
    s.append_uinteger(app.scrolls as ubigint)
    s.append_view(" extra=")
    s.append_uinteger(app.extra_commands as ubigint)
    s.append_view(" text=")
    s.append_view(app.text.to_view())
    return s
}

func sem(role : Role, label : string_view) : Semantics {
    var s = ui_internal::semantics_empty()
    s.role = role
    s.label = label
    return s
}

impl Application for WinDebugApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(self.extra_window) {
            var spec = WindowSpec.make()
            spec.title = "Debug Extra"
            spec.size = Size.new(220.0f, 140.0f)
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
        var col = b.column(key("wd_col"),
            Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.SM).gap(Space.XS))
        b.child(root, col)

        var heading = b.text(key("wd_heading"), "Debug Heading",
            Style.new().height(Dim.Px(32.0f)).text(TextRole.H1).foreground(ColorToken.OnSurface))
        var hs = sem(Role.Heading, "Debug Heading")
        hs.level = 1u8
        b.semantics(heading, hs)
        b.test_id(heading, "debug-heading")
        b.child(col, heading)

        if(frame.window.equals_window(self.extra)) {
            var tiny = b.row(key("wd_extra_tiny"),
                Style.new().width(Dim.Px(12.0f)).height(Dim.Px(12.0f)).background(ColorToken.Danger))
            b.focusable(tiny, 0i32)
            b.command(tiny, CommandId.make(88u32))
            var tns = sem(Role.Button, "Extra Tiny")
            tns.actions.focus = true
            tns.actions.press = true
            b.semantics(tiny, tns)
            b.test_id(tiny, "debug-extra-tiny")
            b.child(col, tiny)
        }

        var panel = b.component(key("wd_panel"), "DebugPanel")
        var panel_root = ui_internal::component_root_of(&panel)
        var actions_slot = b.slot(panel, "actions")
        var btn = b.row(key("wd_button"),
            Style.new().width(Dim.Px(180.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.Primary).radius(Radius.SM))
        b.focusable(btn, 0i32)
        b.command(btn, CommandId.make(77u32))
        var bs = sem(Role.Button, "Debug Action")
        bs.actions.focus = true
        bs.actions.press = true
        b.semantics(btn, bs)
        b.test_id(btn, "debug-action")
        b.child(actions_slot, btn)
        b.child(col, panel_root)
        var bl = b.text(key("wd_button_label"), "Debug Action",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnPrimary))
        b.child(btn, bl)

        var entry = b.row(key("wd_entry"),
            Style.new().width(Dim.Px(260.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.SurfaceRaised).radius(Radius.SM))
        b.focusable(entry, 0i32)
        var es = sem(Role.TextField, "Debug Field")
        es.value = self.text.to_view()
        es.actions.focus = true
        es.actions.set_value = true
        b.semantics(entry, es)
        b.test_id(entry, "debug-entry")
        b.child(col, entry)
        var el = b.text(key("wd_entry_label"), self.text.to_view(),
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(entry, el)

        var list = b.column(key("wd_list"),
            Style.new().width(Dim.Px(260.0f)).height(Dim.Px(40.0f)).gap(Space.XS))
        var ls = sem(Role.List, "Debug List")
        b.semantics(list, ls)
        b.test_id(list, "debug-list")
        b.child(col, list)
        var first = b.text(key("wd_item_first"), "First Item",
            Style.new().height(Dim.Px(24.0f)).text(TextRole.Body))
        b.semantics(first, sem(Role.ListItem, "First Item"))
        b.child(list, first)
        var second = b.text(key("wd_item_second"), "Second Item",
            Style.new().height(Dim.Px(24.0f)).text(TextRole.Body))
        b.semantics(second, sem(Role.ListItem, "Second Item"))
        b.child(list, second)

        var scroll = b.scroll(key("wd_scroll"),
            Style.new().width(Dim.Px(260.0f)).height(Dim.Px(32.0f)), Axis.Vertical)
        b.test_id(scroll, "debug-scroll")
        b.child(col, scroll)
        var inner = b.column(key("wd_scroll_inner"),
            Style.new().width(Dim.Fill()).height(Dim.Px(600.0f)).gap(Space.XS))
        b.child(scroll, inner)
        var si : u32 = 0u32
        while(si < 12u32) {
            var row = b.text(key_of("wd_scroll_row", si as u64), "Scroll Row",
                Style.new().height(Dim.Px(40.0f)).text(TextRole.Body))
            b.child(inner, row)
            si = si + 1u32
        }

        var pad = b.row(key("wd_gesture"),
            Style.new().width(Dim.Px(220.0f)).height(Dim.Px(48.0f)).background(ColorToken.SurfaceRaised).radius(Radius.SM))
        b.focusable(pad, 0i32)
        var ps = sem(Role.Button, "Gesture Pad")
        ps.actions.focus = true
        ps.actions.press = true
        b.semantics(pad, ps)
        b.test_id(pad, "debug-gesture")
        b.child(col, pad)
        var pl = b.text(key("wd_gesture_label"), "Gesture Pad",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(pad, pl)

        var st_text = status_text(self)
        var status = b.text(key("wd_status"), st_text.to_view(),
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.semantics(status, sem(Role.Text, st_text.to_view()))
        b.test_id(status, "debug-status")
        b.child(col, status)

        var err_btn = b.row(key("wd_error_button"),
            Style.new().width(Dim.Px(180.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.Danger).radius(Radius.SM))
        b.focusable(err_btn, 0i32)
        b.command(err_btn, CommandId.make(78u32))
        var ebs = sem(Role.Button, "Report Error")
        ebs.actions.focus = true
        ebs.actions.press = true
        b.semantics(err_btn, ebs)
        b.test_id(err_btn, "debug-error")
        b.child(col, err_btn)
        var ebl = b.text(key("wd_error_label"), "Report Error",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnDanger))
        b.child(err_btn, ebl)

        // Pixel-stable command target used by capture.replay: invoking it
        // dispatches a real press/release/command but does not mutate app state.
        var stable_btn = b.row(key("wd_stable_button"),
            Style.new().width(Dim.Px(180.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.Primary).radius(Radius.SM))
        b.focusable(stable_btn, 0i32)
        b.command(stable_btn, CommandId.make(79u32))
        var sbs = sem(Role.Button, "Stable Action")
        sbs.actions.focus = true
        sbs.actions.press = true
        b.semantics(stable_btn, sbs)
        b.test_id(stable_btn, "debug-stable")
        b.child(col, stable_btn)
        var sbl = b.text(key("wd_stable_label"), "Stable Action",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnPrimary))
        b.child(stable_btn, sbl)

        // Runtime app-owned extra window creation for real window.open events.
        var open_btn = b.row(key("wd_open_button"),
            Style.new().width(Dim.Px(180.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.SurfaceRaised).radius(Radius.SM))
        b.focusable(open_btn, 0i32)
        b.command(open_btn, CommandId.make(80u32))
        var obs = sem(Role.Button, "Open Extra")
        obs.actions.focus = true
        obs.actions.press = true
        b.semantics(open_btn, obs)
        b.test_id(open_btn, "debug-open")
        b.child(col, open_btn)
        var obl = b.text(key("wd_open_label"), "Open Extra",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(open_btn, obl)

        if(self.audit_fixture) {
            var low = b.text(key("wd_low_contrast"), "Low Contrast",
                Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.Surface))
            b.semantics(low, sem(Role.Text, "Low Contrast"))
            b.test_id(low, "audit-low")
            b.child(col, low)
            var small = b.row(key("wd_small_target"),
                Style.new().width(Dim.Px(10.0f)).height(Dim.Px(10.0f)).background(ColorToken.Primary))
            b.focusable(small, 0i32)
            var ss2 = sem(Role.Button, "Tiny")
            ss2.actions.focus = true
            ss2.actions.press = true
            b.semantics(small, ss2)
            b.test_id(small, "audit-small")
            b.child(col, small)
            var unnamed = b.row(key("wd_missing_name"),
                Style.new().width(Dim.Px(44.0f)).height(Dim.Px(44.0f)).background(ColorToken.Primary))
            b.focusable(unnamed, 0i32)
            var us = sem(Role.Button, "")
            us.actions.focus = true
            us.actions.press = true
            b.semantics(unnamed, us)
            b.test_id(unnamed, "audit-noname")
            b.child(col, unnamed)
            var h3 = b.text(key("wd_heading_skip"), "Skipped Level",
                Style.new().height(Dim.Px(28.0f)).text(TextRole.H3))
            var h3s = sem(Role.Heading, "Skipped Level")
            h3s.level = 3u8
            b.semantics(h3, h3s)
            b.test_id(h3, "audit-heading")
            b.child(col, h3)
        }
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var ek = edit_key()
        var gesture_hit = ev.key.equals_key(key("wd_gesture"))
        if(ev.kind == EventKind.Focus) {
            if(ev.key.equals_key(key("wd_entry"))) {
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
            var id : u32 = 0u32
            switch(ev.payload) {
                Command(cp) => { id = cp.id.raw() }
                default => { }
            }
            if(self.extra_window && ev.window.equals_window(self.extra)) {
                self.extra_commands = self.extra_commands + 1u32
            }
            if(id == 88u32) {
                // extra-only button command observed in the extra window
            } else if(id == 77u32) {
                self.saved = self.saved + 1u32
                ctx.request_view()
            } else if(id == 78u32) {
                ctx.report_error(key("wd_error"), UiError.make(ErrorCode.PermissionDenied, "deliberate debug error"))
            } else if(id == 79u32) {
                // Stable action: real command dispatch with no state change.
            } else if(id == 80u32) {
                var spec = WindowSpec.make()
                spec.title = "Debug Extra Two"
                spec.size = Size.new(180.0f, 120.0f)
                var opened = ctx.open_window(spec)
                if(opened is Result.Ok) { ctx.request_view() }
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

func state_get_u32(value : &JsonValue, name : string_view, out : &mut u32) {
    if(!(value is JsonValue.Object)) { return }
    var Object(map) = value else return
    var k = string(name)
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

func state_get_string(value : &JsonValue, name : string_view, out : &mut string) {
    if(!(value is JsonValue.Object)) { return }
    var Object(map) = value else return
    var k = string(name)
    var p = map.get_ptr(&k)
    if(p == null) { return }
    var val = unsafe(&*p)
    if(!(val is JsonValue.String)) { return }
    var String(s) = val else return
    out.clear()
    out.append_view(&s.to_view())
}

impl StateHook for WinDebugApp {
    public func state_snapshot(&self) : string {
        var s = string()
        s.append_view("{\"saved\":")
        s.append_uinteger(self.saved as ubigint)
        s.append_view(",\"clicks\":")
        s.append_uinteger(self.clicks as ubigint)
        s.append_view(",\"keys\":")
        s.append_uinteger(self.keys as ubigint)
        s.append_view(",\"moves\":")
        s.append_uinteger(self.moves as ubigint)
        s.append_view(",\"scrolls\":")
        s.append_uinteger(self.scrolls as ubigint)
        s.append_view(",\"extra_commands\":")
        s.append_uinteger(self.extra_commands as ubigint)
        s.append_view(",\"text\":")
        s.append('"')
        s.append_view(self.text.to_view())
        s.append_view("\"}")
        return s
    }
    public func state_restore(&mut self, state : string_view) : Result<Unit,UiError> {
        var parsed = json::parse_with_limit(state, 4096u)
        if(parsed is Result.Err) {
            return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "app state is not JSON"))
        }
        var Ok(value) = parsed else return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Internal, "state parse corrupt"))
        state_get_u32(&value, string_view("saved"), &mut self.saved)
        state_get_u32(&value, string_view("clicks"), &mut self.clicks)
        state_get_u32(&value, string_view("keys"), &mut self.keys)
        state_get_u32(&value, string_view("moves"), &mut self.moves)
        state_get_u32(&value, string_view("scrolls"), &mut self.scrolls)
        state_get_u32(&value, string_view("extra_commands"), &mut self.extra_commands)
        state_get_string(&value, string_view("text"), &mut self.text)
        return Result.Ok<Unit,UiError>(Unit{})
    }
}

public func main(argc : int, argv : **char) : int {
    var port : u16 = 0u16
    var extra_window = false
    var audit_fixture = false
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
        if(arg.starts_with(&string_view("--extra-window"))) { extra_window = true }
        if(arg.starts_with(&string_view("--audit-fixture"))) { audit_fixture = true }
        i = i + 1
    }
    var app = WinDebugApp {
        saved : 0u32, clicks : 0u32, presses : 0u32, releases : 0u32,
        moves : 0u32, scrolls : 0u32, keys : 0u32, doubles : 0u32,
        extra_commands : 0u32, text : string("sample value"),
        extra_window : extra_window, extra : zeroed<WindowId>(),
        audit_fixture : audit_fixture
    }
    var options = Options.make()
    options.title = "Chemical Win32 Debug"
    options.width = 420
    options.height = 520
    options.scale = 1.0f
    options.debug_port = port
    options.max_frames = 0u32
    options.state_hook = app_state_hook(&mut app)
    var r = run_with(&mut app, options)
    if(r is Result.Ok) { return 0 }
    return 1
}

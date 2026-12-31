// P6.1 harness self-tests: settle bounds, stale/forged queries, scoped
// queries, semantic assertions, overflow detection (including intentional
// clipped scroll content), and real input/IME/drag routing through UiEvent.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace uitest_tests {

func fail(name : *char) : bool {
    unsafe { printf("uitest FAIL %s\n", name) }
    return false
}

func k_root() : Key { return key("uitest.root") }
func k_header() : Key { return key("uitest.header") }
func k_btn() : Key { return key("uitest.btn") }
func k_field() : Key { return key("uitest.field") }
func k_wide() : Key { return key("uitest.wide") }
func k_scroll() : Key { return key("uitest.scroll") }
func k_content() : Key { return key("uitest.content") }
func k_item() : Key { return key("uitest.item") }
func k_cmd() : Key { return key("uitest.cmd") }
func edit_key() : Key { return key_of("value", k_field().id()) }
const CMD_HARNESS : u32 = 777u32

func sem(role : Role, label : string_view) : Semantics {
    var s = ui_internal::semantics_empty()
    s.role = role
    s.label = label
    return s
}

public struct HarnessApp {
    var clicks : u32
    var double_clicks : u32
    var hovers : u32
    var presses : u32
    var releases : u32
    var drag_moves : u32
    var focus_events : u32
    var ticks : u32
    var dirty_ticks : u32
    var never_settle : bool
    var show_button : bool
    var scene : u8
    var text : string
    var ime_commits : u32
    var command_hits : u32
    var pointer_down : bool
    var last_kind : EventKind
    var last_code : KeyCode
    var last_ts : double
}

func app_make() : HarnessApp {
    return HarnessApp {
        clicks : 0u32, double_clicks : 0u32, hovers : 0u32, presses : 0u32,
        releases : 0u32, drag_moves : 0u32, focus_events : 0u32, ticks : 0u32,
        dirty_ticks : 0u32, never_settle : false, show_button : true, scene : 0u8,
        text : string(), ime_commits : 0u32, command_hits : 0u32, pointer_down : false,
        last_kind : EventKind.Frame, last_code : KeyCode.Unknown, last_ts : 0.0
    }
}

func begin_field_edit(app : &HarnessApp, ctx : &mut UiCtx) {
    var _ = ctx.begin_edit(edit_key(), app.text.to_view(), false, false, 0u32)
}

func sync_text(app : &mut HarnessApp, ctx : &mut UiCtx) {
    var st = ctx.text_state(edit_key())
    if(st is Option.Some) {
        var Some(v) = st else return
        var next = string()
        next.append_view(&v.text)
        if(!next.to_view().equals(&app.text.to_view())) {
            app.text = next
            ctx.request_view()
        }
    }
}

impl Application for HarnessApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit, UiError> {
        begin_field_edit(self, ctx)
        return Result.Ok<Unit, UiError>(Unit{})
    }

    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId, UiError> {
        var root = ui_internal::view_root(b)
        var col = b.column(k_root(), Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface).gap(Space.SM))
        b.child(root, col)
        var header = b.row(k_header(), Style.new().width(Dim.Fill()).height(Dim.Px(40.0f)).background(ColorToken.SurfaceRaised))
        b.semantics(header, sem(Role.Group, "Header"))
        b.child(col, header)

        if(self.show_button) {
            var btn = b.row(k_btn(), Style.new().width(Dim.Px(100.0f)).height(Dim.Px(36.0f)).background(ColorToken.Primary).radius(Radius.MD))
            b.semantics(btn, sem(Role.Button, "Save"))
            b.test_id(btn, "save")
            b.focusable(btn, 0i32)
            b.child(header, btn)
        }

        var field = b.row(k_field(), Style.new().width(Dim.Px(180.0f)).height(Dim.Px(32.0f)).background(ColorToken.SurfaceRaised).radius(Radius.SM))
        var fs = sem(Role.TextField, "Name")
        fs.value = self.text.to_view()
        b.semantics(field, fs)
        b.test_id(field, "name")
        b.focusable(field, 1i32)
        b.control_meta(field, text_input_meta(false, false))
        b.child(col, field)

        if(self.scene == 1u8) {
            var wide = b.row(k_wide(), Style.new().width(Dim.Px(500.0f)).height(Dim.Px(40.0f)).background(ColorToken.Danger))
            b.semantics(wide, sem(Role.Group, "Wide"))
            b.test_id(wide, "wide")
            b.child(col, wide)
        } else if(self.scene == 2u8) {
            var sc = b.scroll(k_scroll(), Style.new().width(Dim.Px(100.0f)).height(Dim.Px(80.0f)), Axis.Vertical)
            b.semantics(sc, sem(Role.ScrollView, "List"))
            b.test_id(sc, "list")
            b.child(col, sc)
            var content = b.column(k_content(), Style.new().width(Dim.Px(300.0f)).height(Dim.Px(300.0f)))
            b.child(sc, content)
            var item = b.row(k_item(), Style.new().width(Dim.Px(300.0f)).height(Dim.Px(50.0f)).background(ColorToken.Secondary))
            b.semantics(item, sem(Role.ListItem, "Row"))
            b.test_id(item, "row")
            b.child(content, item)
        } else if(self.scene == 3u8) {
            var cmd = b.row(k_cmd(), Style.new().width(Dim.Px(100.0f)).height(Dim.Px(32.0f)).background(ColorToken.Secondary).radius(Radius.SM))
            b.semantics(cmd, sem(Role.Button, "Command"))
            b.focusable(cmd, 0i32)
            b.command(cmd, CommandId.make(CMD_HARNESS))
            b.test_id(cmd, "cmd")
            b.child(col, cmd)
        }
        return Result.Ok<NodeId, UiError>(root)
    }

    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit, UiError> {
        self.ticks = self.ticks + 1u32
        self.last_kind = ev.kind
        self.last_code = ev.key_code
        self.last_ts = ev.timestamp_ms
        switch(ev.kind) {
            EventKind.Click => { self.clicks = self.clicks + 1u32 }
            EventKind.DoubleClick => { self.double_clicks = self.double_clicks + 1u32 }
            EventKind.PointerMove => {
                self.hovers = self.hovers + 1u32
                if(self.pointer_down) { self.drag_moves = self.drag_moves + 1u32 }
            }
            EventKind.Press => { self.presses = self.presses + 1u32; self.pointer_down = true }
            EventKind.Release => { self.releases = self.releases + 1u32; self.pointer_down = false }
            EventKind.Focus => {
                self.focus_events = self.focus_events + 1u32
                if(ev.key.equals_key(k_field())) { begin_field_edit(self, ctx) }
                ctx.request_view()
            }
            EventKind.TextInput => { sync_text(self, ctx) }
            EventKind.Command => {
                switch(ev.payload) {
                    Command(p) => { if(p.id.raw() == CMD_HARNESS) { self.command_hits = self.command_hits + 1u32 } }
                    default => { }
                }
            }
            EventKind.Frame => { sync_text(self, ctx) }
            default => { }
        }
        if(self.never_settle) { ctx.request_view() }
        else if(self.dirty_ticks > 0u32) {
            self.dirty_ticks = self.dirty_ticks - 1u32
            ctx.request_view()
        }
        return Result.Ok<Unit, UiError>(Unit{})
    }

    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }

    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        return CloseAction.Allow
    }
}

func options() : Options {
    var o = Options.make()
    o.width = 320
    o.height = 240
    o.headless = true
    o.fixed_time = true
    o.scale = 1.0f
    o.theme = ThemeMode.Light
    o.font_file = "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
    return o
}

func check(name : *char, condition : bool) : bool {
    if(!condition) { return fail(name) }
    return true
}

func settle_bounds() : bool {
    var app = app_make()
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("settle-new") }
    var Ok(h) = h_r else return false
    var ok = true
    // Fresh harness already rendered one frame.
    ok = check("settle-initial", h.frame_count() >= 1u32) && ok
    app.dirty_ticks = 3u32
    var first = h.frame()
    if(first is Result.Err) { return fail("settle-first") }
    var settled = h.settle_bounded(20u32)
    if(settled is Result.Err) { return fail("settle-bounded") }
    var Ok(frames) = settled else return false
    ok = check("settle-frame-count", frames >= 1u32 && frames <= 20u32) && ok
    ok = check("settle-idle", h.idle()) && ok
    ok = check("settle-dirty-false", !h.dirty()) && ok

    app.never_settle = true
    var pushed = h.frame()
    if(pushed is Result.Err) { return fail("settle-never-push") }
    var timed = h.settle_bounded(5u32)
    ok = check("settle-timeout", timed is Result.Err) && ok
    if(timed is Result.Err) {
        var Err(e) = timed else return false
        switch(e.code()) {
            ErrorCode.Timeout => { ok = check("settle-timeout-code", true) && ok }
            default => { ok = check("settle-timeout-code", false) && ok }
        }
    }
    app.never_settle = false
    h.close()
    return ok
}

func wait_checks() : bool {
    var app = app_make()
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("wait-new") }
    var Ok(h) = h_r else return false
    var ok = true
    var target = app.ticks + 4u32
    g_wait_target = target
    var w = h.wait_until(tick_reached, 200u32)
    ok = check("wait-until", w is Result.Ok) && ok
    ok = check("wait-until-ticks", app.ticks >= target) && ok

    var q = Query.make().with_test_id("save")
    var found = h.wait_for_query(q, 200u32)
    ok = check("wait-query", found is Result.Ok) && ok

    // Snapshot predicate: wait until the button node exists in the tree.
    var w2 = h.wait_for(has_save_node, 200u32)
    ok = check("wait-snapshot", w2 is Result.Ok) && ok

    // Typed timeout on a predicate that never holds.
    var w3 = h.wait_for(never_snapshot, 48u32)
    ok = check("wait-timeout", w3 is Result.Err) && ok
    if(w3 is Result.Err) {
        var Err(e) = w3 else return false
        switch(e) {
            Timeout(frames, ms) => { ok = check("wait-timeout-typed", ms == 48u32) && ok }
            default => { ok = check("wait-timeout-typed", false) && ok }
        }
    }
    h.close()
    return ok
}

@thread_local @never_destructed
var g_wait_target : u32 = 0u32
func tick_reached(a : &HarnessApp) : bool { return a.ticks >= g_wait_target }

func has_save_node(s : &Snapshot) : bool {
    var q = Query.make().with_test_id("save")
    var r = snapshot_find(s, &q)
    return r is Result.Ok
}
func never_snapshot(s : &Snapshot) : bool { return false }

func query_checks() : bool {
    var app = app_make()
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("query-new") }
    var Ok(h) = h_r else return false
    var ok = true

    var by_role = h.find_role(Role.Button)
    ok = check("query-role", by_role is Option.Some) && ok
    var by_name = h.find_name("Save")
    ok = check("query-name", by_name is Option.Some) && ok
    var by_id = h.find_test_id("save")
    ok = check("query-test-id", by_id is Option.Some) && ok
    var by_k = h.by_key(k_btn())
    ok = check("query-key", by_k is Option.Some) && ok
    if(by_id is Option.None) { h.close(); return false }
    var Some(btn) = by_id else return false

    var header_id = h.find_test_id("name")
    var Some(field) = header_id else return false

    var scoped = h.within(btn, Query.make().with_role(Role.Button))
    if(scoped is Result.Err) { return fail("query-within-err") }
    var Ok(scoped_list) = scoped else return false
    ok = check("query-within-empties", scoped_list.size() == 0u) && ok

    var all_btns = h.find_all(Query.make().with_role(Role.TextField))
    ok = check("query-find-all", all_btns.size() == 1u) && ok

    // Forged / invalid id.
    var forged = h.resolve(zeroed<NodeId>())
    ok = check("query-forged", forged is Result.Err) && ok
    if(forged is Result.Err) {
        var Err(fe) = forged else return false
        switch(fe) {
            Forged(a, b) => { ok = check("query-forged-typed", true) && ok }
            default => { ok = check("query-forged-typed", false) && ok }
        }
    }

    // Stale: remove the button from the next frame, then resolve the old id.
    app.show_button = false
    var f = h.frame()
    if(f is Result.Err) { return fail("query-stale-frame") }
    var stale = h.resolve(btn)
    ok = check("query-stale", stale is Result.Err) && ok
    if(stale is Result.Err) {
        var Err(se) = stale else return false
        switch(se) {
            Stale(a, b) => { ok = check("query-stale-typed", true) && ok }
            default => { ok = check("query-stale-typed", false) && ok }
        }
    }
    ok = check("query-stale-bounds", h.bounds(btn) is Option.None) && ok
    ok = check("query-stale-text", h.text_of(btn) is Option.None) && ok
    h.close()
    return ok
}

func semantics_checks() : bool {
    var app = app_make()
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("sem-new") }
    var Ok(h) = h_r else return false
    var ok = true

    var spec = ComponentSpec.make().with_test_id("save").with_role(Role.Button).with_name("Save")
    spec.require_press = true
    spec.require_focus = true
    spec = spec.with_parent_key(k_header())
    var a = h.assert_semantics(&spec)
    ok = check("sem-pass", a is Result.Ok) && ok

    var header_spec = ComponentSpec.make().with_key(k_header()).with_role(Role.Group)
    header_spec = header_spec.with_child_key(k_btn())
    var b = h.assert_semantics(&header_spec)
    ok = check("sem-child", b is Result.Ok) && ok

    // Deliberate mismatch carries an actionable tree summary.
    var bad = ComponentSpec.make().with_test_id("save").with_value("Wrong")
    var c = h.assert_semantics(&bad)
    ok = check("sem-fail", c is Result.Err) && ok
    if(c is Result.Err) {
        var Err(ce) = c else return false
        switch(ce) {
            Assertion(code, message, tree) => {
                ok = check("sem-fail-code", code.to_view().equals_with_len("SEM-MISMATCH", 12u)) && ok
                ok = check("sem-fail-tree", tree.to_view().size() > 8u) && ok
            }
            default => { ok = check("sem-fail-typed", false) && ok }
        }
    }

    // Not found is also typed and contains the tree.
    var missing = ComponentSpec.make().with_test_id("nope")
    var d = h.assert_semantics(&missing)
    ok = check("sem-missing", d is Result.Err) && ok

    // PageSpec keeps the page-level assertion independent from a golden diff.
    var page = PageSpec.make("uitest/page")
    page.require_min_nodes(3u32)
    page.add(ComponentSpec.make().with_key(k_header()).with_role(Role.Group))
    page.add(ComponentSpec.make().with_test_id("save").with_role(Role.Button).with_name("Save"))
    ok = check("page-pass", h.assert_page(&page) is Result.Ok) && ok

    var bad_page = PageSpec.make("uitest/bad-page")
    bad_page.require_min_nodes(999u32)
    var pbad = h.assert_page(&bad_page)
    ok = check("page-fail", pbad is Result.Err) && ok
    if(pbad is Result.Err) {
        var Err(pe) = pbad else return false
        switch(pe) {
            Assertion(code, message, tree) => {
                ok = check("page-fail-code", code.to_view().equals_with_len("PAGE-MISMATCH", 13u)) && ok
                ok = check("page-fail-message", message.to_view().size() > 4u) && ok
            }
            default => { ok = check("page-fail-typed", false) && ok }
        }
    }
    h.close()
    return ok
}

func overflow_checks() : bool {
    var app = app_make()
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("overflow-new") }
    var Ok(h) = h_r else return false
    var ok = true
    ok = check("overflow-clean", h.assert_no_overflow() is Result.Ok) && ok
    ok = check("overflow-clean-count", h.overflow_findings().size() == 0u) && ok

    app.scene = 1u8
    var f = h.frame()
    if(f is Result.Err) { return fail("overflow-frame") }
    var findings = h.overflow_findings()
    ok = check("overflow-detected", findings.size() >= 1u) && ok
    var matched = false
    var i = 0u
    while(i < findings.size()) {
        var fi = unsafe(findings.get_ptr(i)[0])
        if(fi.key.equals_key(k_wide())) { matched = true }
        i = i + 1u
    }
    ok = check("overflow-wide-key", matched) && ok
    var bad = h.assert_no_overflow()
    ok = check("overflow-assert", bad is Result.Err) && ok
    if(bad is Result.Err) {
        var Err(be) = bad else return false
        switch(be) {
            Assertion(code, message, tree) => {
                ok = check("overflow-code", code.to_view().equals_with_len("UI-OVERFLOW", 11u)) && ok
                ok = check("overflow-message", message.to_view().size() > 4u) && ok
            }
            default => { ok = check("overflow-typed", false) && ok }
        }
    }

    // Scroll content is allowed to extend past the viewport.
    app.scene = 2u8
    f = h.frame()
    if(f is Result.Err) { return fail("overflow-scroll-frame") }
    var scroll_findings = h.overflow_findings()
    ok = check("overflow-scroll-clean", scroll_findings.size() == 0u) && ok
    ok = check("overflow-scroll-assert", h.assert_no_overflow() is Result.Ok) && ok
    h.close()
    return ok
}

func input_checks() : bool {
    var app = app_make()
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("input-new") }
    var Ok(h) = h_r else return false
    var ok = true
    var Some(btn) = h.find_test_id("save") else return false
    var Some(field) = h.find_test_id("name") else return false

    var c = h.click(btn)
    ok = check("input-click-ok", c is Result.Ok) && ok
    var s = h.settle()
    ok = check("input-click-settle", s is Result.Ok) && ok
    ok = check("input-click-seen", app.clicks == 1u32) && ok

    var Some(btn2) = h.by_key(k_btn()) else return false
    var dc = h.double_click(btn2)
    ok = check("input-double-ok", dc is Result.Ok) && ok
    s = h.settle()
    ok = check("input-double-seen", app.double_clicks >= 1u32) && ok

    var Some(btn3) = h.by_key(k_btn()) else return false
    var hov = h.hover(btn3)
    ok = check("input-hover-ok", hov is Result.Ok) && ok
    s = h.settle()
    ok = check("input-hover-seen", app.hovers >= 1u32) && ok

    var Some(btn4) = h.by_key(k_btn()) else return false
    var press = h.press(btn4)
    ok = check("input-press-ok", press is Result.Ok) && ok
    var rel = h.release(btn4)
    ok = check("input-release-ok", rel is Result.Ok) && ok
    s = h.settle()
    ok = check("input-press-seen", app.presses >= 1u32) && ok
    ok = check("input-release-seen", app.releases >= 1u32) && ok

    var Some(btn5) = h.by_key(k_btn()) else return false
    var Some(field5) = h.by_key(k_field()) else return false
    var before_drag = app.drag_moves
    var dr = h.drag(btn5, field5)
    ok = check("input-drag-ok", dr is Result.Ok) && ok
    s = h.settle()
    ok = check("input-drag-seen", app.drag_moves > before_drag) && ok

    var Some(btn6) = h.by_key(k_btn()) else return false
    var t = h.touch(btn6)
    ok = check("input-touch-ok", t is Result.Ok) && ok
    s = h.settle()
    ok = check("input-touch-seen", app.presses >= 2u32) && ok

    // Tab moves focus from none to the button, then to the field.
    h.set_size(320.0f, 240.0f)
    var f1 = h.frame()
    if(f1 is Result.Err) { return fail("input-tab-frame") }
    var tab = h.tab(false)
    ok = check("input-tab-ok", tab is Result.Ok) && ok
    s = h.settle()
    var focused = h.focused()
    ok = check("input-tab-focused", focused is Option.Some) && ok
    if(focused is Option.Some) {
        var Some(fid) = focused else return false
        var b = h.bounds(fid)
        ok = check("input-tab-bounds", b is Option.Some) && ok
    }
    h.close()
    return ok
}

func text_ime_checks() : bool {
    var app = app_make()
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("text-new") }
    var Ok(h) = h_r else return false
    var ok = true
    var Some(field) = h.find_test_id("name") else return false

    var c = h.click(field)
    ok = check("text-focus-click", c is Result.Ok) && ok
    var s = h.settle()
    ok = check("text-focus-settle", s is Result.Ok) && ok
    ok = check("text-focus-seen", h.app().focus_events >= 1u32) && ok

    var tt = h.type_text("hello")
    ok = check("text-type-ok", tt is Result.Ok) && ok
    s = h.settle()
    ok = check("text-type-value", h.app().text.to_view().equals_with_len("hello", 5u)) && ok

    var pre = h.ime_preedit("にほ", 2u32)
    ok = check("text-ime-preedit", pre is Result.Ok) && ok
    s = h.settle()
    ok = check("text-ime-preedit-settle", s is Result.Ok) && ok

    var commit = h.ime_commit("日本")
    ok = check("text-ime-commit", commit is Result.Ok) && ok
    s = h.settle()
    ok = check("text-ime-commit-settle", s is Result.Ok) && ok
    ok = check("text-ime-value", h.app().text.to_view().size() > 5u) && ok

    var cancel = h.ime_cancel()
    ok = check("text-ime-cancel", cancel is Result.Ok) && ok
    h.close()
    return ok
}

func snapshot_checks() : bool {
    var app = app_make()
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("snapshot-new") }
    var Ok(h) = h_r else return false
    var ok = true
    var geo = h.geometry_snapshot()
    ok = check("snapshot-geometry", geo.to_view().size() > 8u) && ok
    var sem = h.semantics_snapshot()
    ok = check("snapshot-semantics", sem.to_view().size() > 8u) && ok
    var rep = h.audit()
    ok = check("snapshot-audit", rep.findings.size() == (rep.errors + rep.warnings + rep.infos) as size_t) && ok
    var stats = h.stats()
    ok = check("snapshot-stats", stats.nodes >= 4u32) && ok
    ok = check("snapshot-pending", h.pending_events() == 0u32) && ok
    h.close()
    return ok
}

func constructor_checks() : bool {
    // Frozen spelling from API.md §11, resolved through the generic-struct
    // static-function path (Type.new).
    var app = app_make()
    var h_r = UiHarness.new(&mut app, options())
    if(h_r is Result.Err) { return fail("ctor-new") }
    var Ok(h) = h_r else return false
    var ok = true
    ok = check("ctor-frame", h.frame_count() >= 1u32) && ok
    var Some(btn) = h.find_test_id("save") else return false
    ok = check("ctor-query", h.bounds(btn) is Option.Some) && ok
    var f = h.frame()
    ok = check("ctor-frame-2", f is Result.Ok) && ok
    h.close()

    // The free factory stays supported as an alias with identical behaviour.
    var app2 = app_make()
    var alias = make_harness(&mut app2, options())
    if(alias is Result.Err) { return fail("ctor-alias") }
    var Ok(h2) = alias else return false
    ok = check("ctor-alias-frame", h2.frame_count() >= 1u32) && ok
    h2.close()
    return ok
}

func clock_options() : Options {
    var o = options()
    o.fixed_time = false
    return o
}

func real_clock_checks() : bool {
    var app = app_make()
    var h_r = UiHarness.new(&mut app, clock_options())
    if(h_r is Result.Err) { return fail("clock-new") }
    var Ok(h) = h_r else return false
    var ok = true
    var before = app.last_ts
    ok = check("clock-initial-nonnegative", before >= 0.0) && ok
    var adv = h.advance(10.0)
    ok = check("clock-advance-ok", adv is Result.Ok) && ok
    ok = check("clock-monotonic", app.last_ts >= before) && ok
    // sleep_ms guarantees at least the requested delay, so the next frame's
    // timestamp is at least 9 ms past the previous one (allow 1 ms slack).
    ok = check("clock-elapsed", app.last_ts >= before + 9.0) && ok
    // Bounded wait still works with the real clock (frames, not sleeps).
    var target = app.ticks + 2u32
    g_wait_target = target
    var w = h.wait_until(tick_reached, 200u32)
    ok = check("clock-wait", w is Result.Ok) && ok
    ok = check("clock-wait-monotonic", app.last_ts >= before + 9.0) && ok
    h.close()
    return ok
}

func golden_mask_checks() : bool {
    var app = app_make()
    var h_r = UiHarness.new(&mut app, options())
    if(h_r is Result.Err) { return fail("mask-new") }
    var Ok(h) = h_r else return false
    var ok = true
    var base_s = string("lang/tests/ui/build/uitest_mask_base.png")
    var shot = h.screenshot(base_s.to_view())
    ok = check("mask-shot", shot is Result.Ok) && ok
    var base_p = path::PathBuf.from(base_s.to_view())
    var read = fs::read(&base_p.as_path())
    if(read is Result.Err) { h.close(); return fail("mask-read") }
    var Ok(bytes) = read else return false
    var decoded = image::Image.from_png(bytes.as_span())
    if(decoded is Result.Err) { h.close(); return fail("mask-decode") }
    var Ok(img) = decoded else return false
    var mut_pixels = img.pixels_mut()
    var p = mut_pixels.data()
    unsafe {
        var r = p[0]
        p[0] = r ^ 255u8
        p[1] = 0u8
        p[2] = 255u8
        p[3] = 255u8
    }
    var enc = img.encode_png()
    if(enc is Result.Err) { h.close(); return fail("mask-encode") }
    var Ok(enc_bytes) = enc else return false
    var mod_s = string("lang/tests/ui/build/uitest_mask_mod.png")
    var mod_p = path::PathBuf.from(mod_s.to_view())
    var _w = fs::write(&mod_p.as_path(), enc_bytes.as_span())

    var opts = GoldenOptions.make()
    var no_mask = h.assert_golden(mod_s.to_view(), opts)
    ok = check("mask-without-mask-fails", no_mask is Result.Err) && ok

    var regions = vector<Rect>()
    regions.push(Rect.new(0.0f, 0.0f, 4.0f, 4.0f))
    opts.masks = regions.as_span()
    var with_mask = h.assert_golden(mod_s.to_view(), opts)
    ok = check("mask-with-mask-passes", with_mask is Result.Ok) && ok
    h.close()
    return ok
}

func command_checks() : bool {
    var app = app_make()
    app.scene = 3u8
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("command-new") }
    var Ok(h) = h_r else return false
    var ok = true
    var cmd_o = h.find_test_id("cmd")
    if(cmd_o is Option.None) { h.close(); return fail("command-find") }
    var Some(cmd) = cmd_o else return false
    var _ = cmd
    var r = h.command(k_cmd())
    ok = check("command-ok", r is Result.Ok) && ok
    var f = h.frame()
    ok = check("command-frame", f is Result.Ok) && ok
    ok = check("command-hit", app.command_hits == 1u32) && ok
    h.close()
    return ok
}

// Per-button shape/metrics/type hook (ui_kit ButtonStyle). Guards the root-cause
// fix for the material3 LG->999 global-token stopgap: a default Md button keeps
// Radius.LG / 36 height / 12 horizontal padding, while an opted-in
// button_styled may request a stadium (Radius.Full) shape plus explicit
// height/horizontal padding for that one button, without remapping shared
// theme tokens that cards/fields/dialogs also read.
@direct_init
public struct ButtonStyleApp { var none : u8 }
impl Application for ButtonStyleApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var row = b.row(key("bs_row"), Style.new().width(Dim.Fill()).padding_all(Space.LG).gap(Space.LG).align_items(Align.Center).justify(Justify.Start))
        b.child(root, row)
        // Distinct stable numeric ids keep the buttons' derived child keys
        // (btn_label:<parent id>) globally unique; plain key() has id 0, so two
        // coexisting buttons would share btn_label:0 under the whole-tree audit.
        var dk = key_of("bs_default", 901u64)
        var d = button(b, dk, ButtonProps.make("Action", CommandId.make(901u32), ButtonVariant.Primary, ControlSize.Md, 0u32, false, false, "bs-default"))
        b.child(row, d)
        var ov = ButtonStyle.make(Radius.Full, 40.0f, 24.0f)
        var pk = key_of("bs_pill", 902u64)
        var p = button_styled(b, pk, ButtonProps.make("Action", CommandId.make(902u32), ButtonVariant.Primary, ControlSize.Md, 0u32, false, false, "bs-pill"), ov)
        b.child(row, p)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func bs_close(a : float, b : float) : bool { var d=a-b; if(d<0.0f){d=0.0f-d}; return d<=1.0f }
func button_style_checks() : bool {
    var app = ButtonStyleApp{ none : 0u8 }
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("bs-new") }
    var Ok(h) = h_r else return false
    var ok = true
    var st = h.settle()
    if(st is Result.Err) { h.close(); return fail("bs-settle") }
    var fr = h.frame()
    if(fr is Result.Err) { h.close(); return fail("bs-frame") }

    var d_o = h.find_test_id("bs-default")
    var p_o = h.find_test_id("bs-pill")
    if(d_o is Option.None || p_o is Option.None) { h.close(); return fail("bs-find") }
    var Some(dn) = d_o else return false
    var Some(pn) = p_o else return false
    var dbr = h.bounds(dn)
    var pbr = h.bounds(pn)
    if(dbr is Option.None || pbr is Option.None) { h.close(); return fail("bs-bounds") }
    var Some(dr) = dbr else return false
    var Some(pr) = pbr else return false

    // (a) Default Md button metrics are unchanged: 36 high, LG radius path.
    ok = check("bs-default-h", bs_close(dr.h, 36.0f)) && ok
    // (b) Opted-in stadium metrics: 40 high; horizontal padding 24 vs 12 each
    // side on the same label makes the pill ~24 px wider. The Full stadium
    // shape itself is guarded by the reviewed golden/hash below.
    ok = check("bs-pill-h", bs_close(pr.h, 40.0f)) && ok
    ok = check("bs-pill-wider", pr.w > dr.w + 12.0f) && ok
    ok = check("bs-pill-pad-delta", bs_close(pr.w - dr.w, 24.0f)) && ok

    var s1 = ComponentSpec.make().with_test_id("bs-default").with_role(Role.Button).with_name("Action")
    ok = check("bs-sem-default", h.assert_semantics(&s1) is Result.Ok) && ok
    var s2 = ComponentSpec.make().with_test_id("bs-pill").with_role(Role.Button).with_name("Action")
    ok = check("bs-sem-pill", h.assert_semantics(&s2) is Result.Ok) && ok

    ok = check("bs-overflow", h.assert_no_overflow() is Result.Ok) && ok
    var rep = h.audit()
    // Compact Md controls are 36/40 high (24 is the enforced minimum; 44 is the
    // preferred target, UI-A11Y-006 warning only). The bar here is 0 errors.
    ok = check("bs-audit", rep.errors == 0u32) && ok

    var upd = false
    var e = environment::get("CHEMICAL_UI_UPDATE_GOLDENS")
    if(e is Option.Some) { var Some(v) = e else return false; upd = v.to_view().equals_with_len("1", 1u) }
    var golden = string("lang/tests/ui/fixtures/uitest/button_style.png")
    if(upd) {
        var sh = h.screenshot(golden.to_view())
        ok = check("bs-golden-update", sh is Result.Ok) && ok
    } else {
        var g = h.assert_golden(golden.to_view(), GoldenOptions.make())
        ok = check("bs-golden", g is Result.Ok) && ok
    }
    h.close()
    return ok
}

// Per-button explicit Color / border / elevation overrides (ui_kit ButtonStyle
// batch J). This is the root-cause mechanism behind the material3 elevated /
// filled-tonal / exact-outlined variants: one button supplies raw container +
// content + border Colors, an explicit border width and a Low elevation shadow,
// and a second supplies a transparent container with explicit content/border
// (the exact-outlined combination). The Colors below are arbitrary test
// fixtures, NOT a brand/MD3 palette - core stays palette-agnostic and the
// external design system passes its own scheme colors. Default rendering is
// separately covered by button_style_checks and its unchanged golden.
@direct_init
public struct ButtonColorApp { var none : u8 }
impl Application for ButtonColorApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var row = b.row(key("bc_row"), Style.new().width(Dim.Fill()).padding_all(Space.LG).gap(Space.LG).align_items(Align.Center).justify(Justify.Start))
        b.child(root, row)
        // Distinct stable numeric ids (903/904) keep the derived btn_label child
        // keys globally unique, same reason as the 901/902 buttons above.
        var full_ov = ButtonStyle.make(Radius.Full, 40.0f, 24.0f)
        full_ov.bg = Option.Some<Color>(Color.rgba(205u8, 232u8, 255u8, 255u8))
        full_ov.fg = Option.Some<Color>(Color.rgba(12u8, 38u8, 74u8, 255u8))
        full_ov.border_color = Option.Some<Color>(Color.rgba(28u8, 108u8, 214u8, 255u8))
        full_ov.border_width = Option.Some<float>(2.0f)
        full_ov.elevation = Option.Some<Elevation>(Elevation.Low)
        var fk = key_of("bc_full", 903u64)
        var fbtn = button_styled(b, fk, ButtonProps.make("Tonal", CommandId.make(903u32), ButtonVariant.Secondary, ControlSize.Md, 0u32, false, false, "bc-full"), full_ov)
        b.child(row, fbtn)
        var out_ov = ButtonStyle.make(Radius.Full, 40.0f, 24.0f)
        // Transparent container (alpha 0) + explicit content/border colors: the
        // exact-outlined mechanism without remapping SurfaceRaised/OnSurface/Border.
        out_ov.bg = Option.Some<Color>(Color.rgba(0u8, 0u8, 0u8, 0u8))
        out_ov.fg = Option.Some<Color>(Color.rgba(96u8, 64u8, 190u8, 255u8))
        out_ov.border_color = Option.Some<Color>(Color.rgba(121u8, 116u8, 126u8, 255u8))
        out_ov.border_width = Option.Some<float>(1.0f)
        var okey = key_of("bc_outline", 904u64)
        var obtn = button_styled(b, okey, ButtonProps.make("Outline", CommandId.make(904u32), ButtonVariant.Outline, ControlSize.Md, 0u32, false, false, "bc-outline"), out_ov)
        b.child(row, obtn)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func button_color_checks() : bool {
    var app = ButtonColorApp{ none : 0u8 }
    var h_r = make_harness(&mut app, options())
    if(h_r is Result.Err) { return fail("bc-new") }
    var Ok(h) = h_r else return false
    var ok = true
    var st = h.settle()
    if(st is Result.Err) { h.close(); return fail("bc-settle") }
    var fr = h.frame()
    if(fr is Result.Err) { h.close(); return fail("bc-frame") }

    var f_o = h.find_test_id("bc-full")
    var o_o = h.find_test_id("bc-outline")
    if(f_o is Option.None || o_o is Option.None) { h.close(); return fail("bc-find") }
    var Some(fn) = f_o else return false
    var Some(on) = o_o else return false
    var fbr = h.bounds(fn)
    var obr = h.bounds(on)
    if(fbr is Option.None || obr is Option.None) { h.close(); return fail("bc-bounds") }
    var Some(frect) = fbr else return false
    var Some(orect) = obr else return false

    // Both are explicit 40-high pills; widths are positive and comfortably
    // above the label-only minimum, so a zero-size/clip regression is caught.
    ok = check("bc-full-h", bs_close(frect.h, 40.0f)) && ok
    ok = check("bc-outline-h", bs_close(orect.h, 40.0f)) && ok
    ok = check("bc-full-w", frect.w > 60.0f) && ok
    ok = check("bc-outline-w", orect.w > 60.0f) && ok

    var s1 = ComponentSpec.make().with_test_id("bc-full").with_role(Role.Button).with_name("Tonal")
    ok = check("bc-sem-full", h.assert_semantics(&s1) is Result.Ok) && ok
    var s2 = ComponentSpec.make().with_test_id("bc-outline").with_role(Role.Button).with_name("Outline")
    ok = check("bc-sem-outline", h.assert_semantics(&s2) is Result.Ok) && ok

    ok = check("bc-overflow", h.assert_no_overflow() is Result.Ok) && ok
    var rep = h.audit()
    // 36/40-high compact controls may emit the UI-A11Y-006 touch-target warning;
    // the gate is zero audit ERRORS (same bar as button_style_checks).
    ok = check("bc-audit", rep.errors == 0u32) && ok

    var upd = false
    var e = environment::get("CHEMICAL_UI_UPDATE_GOLDENS")
    if(e is Option.Some) { var Some(v) = e else return false; upd = v.to_view().equals_with_len("1", 1u) }
    var golden = string("lang/tests/ui/fixtures/uitest/button_color.png")
    if(upd) {
        var sh = h.screenshot(golden.to_view())
        ok = check("bc-golden-update", sh is Result.Ok) && ok
    } else {
        var g = h.assert_golden(golden.to_view(), GoldenOptions.make())
        ok = check("bc-golden", g is Result.Ok) && ok
    }
    h.close()
    return ok
}

// Disabled controls must remain in the accessibility tree but must not be
// focusable, must not appear in Tab order, and must not accept commands. This
// is the core regression for UI-A11Y-003 (external MD3 audit, five disabled
// selection controls).
public struct DisabledFocusApp {
    var disabled_commands : u32
}

impl Application for DisabledFocusApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }

    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId, UiError> {
        var root = ui_internal::view_root(b)
        var col = b.column(key_of("df_root", 700u64), Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.LG).gap(Space.SM).background(ColorToken.Surface))
        b.child(root, col)

        var enabled = button(b, key_of("df_enabled", 701u64), ButtonProps.make("Enabled", CommandId.make(1u32), ButtonVariant.Primary, ControlSize.Md, 0u32, false, false, "df-enabled"))
        b.child(col, enabled)

        var cb = checkbox(b, key_of("df_checkbox", 702u64), CheckboxProps.make("Disabled checkbox", CommandId.make(2u32), false, true, "df-checkbox"))
        b.child(col, cb)
        var rd = radio(b, key_of("df_radio", 703u64), RadioProps.make("Disabled radio", CommandId.make(3u32), false, true, "df-radio"))
        b.child(col, rd)
        var sw = switch_control(b, key_of("df_switch", 704u64), SwitchProps.make("Disabled switch", CommandId.make(4u32), false, true, "df-switch"))
        b.child(col, sw)
        var db = button(b, key_of("df_button", 705u64), ButtonProps.make("Disabled button", CommandId.make(5u32), ButtonVariant.Secondary, ControlSize.Md, 0u32, false, true, "df-button"))
        b.child(col, db)
        var tf = text_input(b, key_of("df_text", 706u64), TextInputProps.make("Disabled field", "Locked", CommandId.make(6u32), CommandId.make(7u32), CommandId.make(8u32), "", "", "", "", "", 0u32, false, false, false, true, false, false, false, "df-text"))
        b.child(col, tf)

        var after = button(b, key_of("df_after", 707u64), ButtonProps.make("After enabled", CommandId.make(9u32), ButtonVariant.Secondary, ControlSize.Md, 0u32, false, false, "df-after"))
        b.child(col, after)
        return Result.Ok<NodeId, UiError>(root)
    }

    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit, UiError> {
        switch(ev.kind) {
            EventKind.Command => {
                switch(ev.payload) {
                    Command(p) => {
                        var raw = p.id.raw()
                        if(raw >= 2u32 && raw <= 8u32) { self.disabled_commands = self.disabled_commands + 1u32 }
                    }
                    default => { }
                }
            }
            default => { }
        }
        return Result.Ok<Unit, UiError>(Unit{})
    }

    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }

    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        return CloseAction.Allow
    }
}

func disabled_focus_options() : Options {
    var o = options()
    o.width = 420
    o.height = 720
    return o
}

func disabled_focus_checks() : bool {
    var app = DisabledFocusApp { disabled_commands : 0u32 }
    var h_r = make_harness(&mut app, disabled_focus_options())
    if(h_r is Result.Err) { return fail("df-new") }
    var Ok(h) = h_r else return false
    var settle0 = h.settle()
    if(settle0 is Result.Err) { h.close(); return fail("df-settle") }

    var ok = true
    var enabled_o = h.find_test_id("df-enabled")
    var after_o = h.find_test_id("df-after")
    if(enabled_o is Option.None || after_o is Option.None) { h.close(); return fail("df-enabled-nodes") }
    var Some(enabled_node) = enabled_o else return false
    var Some(after_node) = after_o else return false

    // Audit: the disabled nodes are in the tree and marked disabled, but they
    // are not focusable. UI-A11Y-003 must be absent rather than suppressed.
    var report = h.audit()
    var code_003 = 0u32
    var ai = 0u32
    while(ai < report.findings.size()) {
        var f = ui_internal::audit_finding(&report, ai as u32)
        if(f.code.equals_with_len("UI-A11Y-003", 11u)) { code_003 = code_003 + 1u32 }
        ai = ai + 1u32
    }
    ok = check("df-audit-003-zero", code_003 == 0u32) && ok
    ok = check("df-audit-errors-zero", report.errors == 0u32) && ok

    var disabled_ids = vector<string_view>()
    disabled_ids.push("df-checkbox")
    disabled_ids.push("df-radio")
    disabled_ids.push("df-switch")
    disabled_ids.push("df-button")
    disabled_ids.push("df-text_input")
    var di = 0u32
    while(di < disabled_ids.size()) {
        var tid = unsafe(disabled_ids.get_ptr(di as size_t)[0])
        var node_o = h.find_test_id(tid)
        if(node_o is Option.None) { h.close(); return fail("df-find-disabled") }
        var Some(node) = node_o else return false
        var sem_o = h.semantics(node)
        if(sem_o is Option.None) { h.close(); return fail("df-semantics") }
        var Some(disabled_sem) = sem_o else return false
        ok = check("df-disabled-state", disabled_sem.states.disabled) && ok
        ok = check("df-disabled-not-focusable", !disabled_sem.states.focusable) && ok
        ok = check("df-disabled-no-focus-action", !disabled_sem.actions.focus) && ok
        di = di + 1u32
    }

    // Tab from the first enabled control must skip every disabled control and
    // land on the trailing enabled control; Shift+Tab reverses the same order.
    var focus0 = h.focus_key(key_of("df_enabled", 701u64))
    ok = check("df-focus-enabled", focus0 is Result.Ok) && ok
    var frame0 = h.frame()
    ok = check("df-focus-frame", frame0 is Result.Ok) && ok

    var tab_forward = h.tab(false)
    ok = check("df-tab-forward-ok", tab_forward is Result.Ok) && ok
    var tab_frame1 = h.frame()
    ok = check("df-tab-forward-frame", tab_frame1 is Result.Ok) && ok
    var focused1_o = h.focused()
    if(focused1_o is Option.None) { h.close(); return fail("df-tab-forward-focus") }
    var Some(focused1) = focused1_o else return false
    ok = check("df-tab-skips-disabled", focused1.index() == after_node.index()) && ok

    var tab_back = h.tab(true)
    ok = check("df-tab-back-ok", tab_back is Result.Ok) && ok
    var tab_frame2 = h.frame()
    ok = check("df-tab-back-frame", tab_frame2 is Result.Ok) && ok
    var focused2_o = h.focused()
    if(focused2_o is Option.None) { h.close(); return fail("df-tab-back-focus") }
    var Some(focused2) = focused2_o else return false
    ok = check("df-shift-tab-skips-disabled", focused2.index() == enabled_node.index()) && ok

    // Programmatic focus requests to disabled keys are ignored and leave the
    // current enabled focus intact.
    var disabled_keys = vector<Key>()
    disabled_keys.push(key_of("df_checkbox", 702u64))
    disabled_keys.push(key_of("df_radio", 703u64))
    disabled_keys.push(key_of("df_switch", 704u64))
    disabled_keys.push(key_of("df_button", 705u64))
    disabled_keys.push(key_of("df_text", 706u64))
    var ki = 0u32
    while(ki < disabled_keys.size()) {
        var dk = unsafe(disabled_keys.get_ptr(ki as size_t)[0])
        var focus_disabled = h.focus_key(dk)
        ok = check("df-focus-disabled-ok", focus_disabled is Result.Ok) && ok
        var frame_d = h.frame()
        ok = check("df-focus-disabled-frame", frame_d is Result.Ok) && ok
        var focused_d_o = h.focused()
        if(focused_d_o is Option.None) { h.close(); return fail("df-disabled-focus-changed") }
        var Some(focused_d) = focused_d_o else return false
        ok = check("df-disabled-not-focused", focused_d.index() == enabled_node.index()) && ok
        ki = ki + 1u32
    }

    // Real mouse clicks on all disabled controls must not dispatch commands.
    var ci = 0u32
    while(ci < disabled_ids.size()) {
        var tid = unsafe(disabled_ids.get_ptr(ci as size_t)[0])
        var node_o = h.find_test_id(tid)
        if(node_o is Option.None) { h.close(); return fail("df-click-find") }
        var Some(node) = node_o else return false
        var click = h.click(node)
        ok = check("df-click-ok", click is Result.Ok) && ok
        var settle_c = h.settle()
        ok = check("df-click-settle", settle_c is Result.Ok) && ok
        ci = ci + 1u32
    }

    // Keyboard activation after an attempted disabled focus must not run a
    // disabled command; direct command dispatch is also gated.
    var attempted = h.focus_key(key_of("df_checkbox", 702u64))
    ok = check("df-key-focus-attempt", attempted is Result.Ok) && ok
    var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
    var space = h.key(KeyCode.Space, mods)
    ok = check("df-space-ok", space is Result.Ok) && ok
    var enter = h.key(KeyCode.Enter, mods)
    ok = check("df-enter-ok", enter is Result.Ok) && ok
    var settle_k = h.settle()
    ok = check("df-key-settle", settle_k is Result.Ok) && ok

    var cmd_i = 0u32
    while(cmd_i < disabled_keys.size()) {
        var dk = unsafe(disabled_keys.get_ptr(cmd_i as size_t)[0])
        var cmd = h.command(dk)
        ok = check("df-command-ok", cmd is Result.Ok) && ok
        cmd_i = cmd_i + 1u32
    }
    ok = check("df-no-disabled-commands", app.disabled_commands == 0u32) && ok

    h.close()
    return ok
}

public func run() : bool {
    var ok = true
    ok = disabled_focus_checks() && ok
    ok = command_checks() && ok
    ok = button_style_checks() && ok
    ok = button_color_checks() && ok
    ok = constructor_checks() && ok
    ok = real_clock_checks() && ok
    ok = golden_mask_checks() && ok
    ok = settle_bounds() && ok
    ok = wait_checks() && ok
    ok = query_checks() && ok
    ok = semantics_checks() && ok
    ok = overflow_checks() && ok
    ok = input_checks() && ok
    ok = text_ime_checks() && ok
    ok = snapshot_checks() && ok
    return ok
}

} // namespace uitest_tests

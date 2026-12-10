// P5.7 headless state snapshot/restore test. It uses the production
// UiHarness pipeline and the same ui::ui_state_capture/apply core as the
// native debug host; no app callback shortcuts.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace state_tests {

func fail(name : *char) : bool {
    unsafe { printf("state FAIL %s\n", name) }
    return false
}

func k_root() : Key { return key("state.root") }
func k_a() : Key { return key("state.a") }
func k_b() : Key { return key("state.b") }
func k_scroll() : Key { return key("state.scroll") }
func k_content() : Key { return key("state.content") }

func sem(role : Role, label : string_view) : Semantics {
    var s = ui_internal::semantics_empty()
    s.role = role
    s.label = label
    return s
}

public struct StateApp {
    var saved : u32
    var text : string
}

impl StateHook for StateApp {
    public func state_snapshot(&self) : string {
        var s = string()
        s.append_view("{\"saved\":")
        s.append_uinteger(self.saved as ubigint)
        s.append('}')
        return s
    }
    public func state_restore(&mut self, state : string_view) : Result<Unit,UiError> {
        // The test app uses a deliberately tiny, strict shape. A real app can
        // use the json library; this keeps the test independent of it.
        var marker = string_view("{\"saved\":")
        if(!state.starts_with(&marker)) {
            return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "bad app state"))
        }
        var i : size_t = 9u
        var n : u64 = 0u64
        var have = false
        while(i < state.size()) {
            var c = state.at(i)
            if(c == '}') { break }
            if(c < '0' || c > '9') {
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "bad app state number"))
            }
            n = n * 10u64 + (c as u8 - 48u8) as u64
            have = true
            i = i + 1u
        }
        if(!have) {
            return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "bad app state number"))
        }
        self.saved = n as u32
        return Result.Ok<Unit,UiError>(Unit{})
    }
}

impl Application for StateApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col = b.column(k_root(), Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.SM).gap(Space.SM))
        b.child(root, col)
        var a = b.row(k_a(), Style.new().width(Dim.Px(120.0f)).height(Dim.Px(40.0f)).background(ColorToken.Primary).radius(Radius.SM))
        b.focusable(a, 0i32)
        b.semantics(a, sem(Role.Button, "First"))
        b.test_id(a, "state-a")
        b.child(col, a)
        var bnode = b.row(k_b(), Style.new().width(Dim.Px(120.0f)).height(Dim.Px(40.0f)).background(ColorToken.SurfaceRaised).radius(Radius.SM))
        b.focusable(bnode, 0i32)
        b.semantics(bnode, sem(Role.Button, "Second"))
        b.test_id(bnode, "state-b")
        b.child(col, bnode)
        var sc = b.scroll(k_scroll(), Style.new().width(Dim.Px(240.0f)).height(Dim.Px(120.0f)), Axis.Vertical)
        b.semantics(sc, sem(Role.ScrollView, "Scroll"))
        b.test_id(sc, "state-scroll")
        b.child(col, sc)
        var content = b.column(k_content(), Style.new().width(Dim.Fill()).height(Dim.Px(600.0f)).gap(Space.XS))
        b.child(sc, content)
        var i : u32 = 0u32
        while(i < 12u32) {
            var row = b.row(key_of("state.row", i as u64),
                Style.new().height(Dim.Px(40.0f)).background(ColorToken.SurfaceRaised))
            b.child(content, row)
            i = i + 1u32
        }
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        return CloseAction.Allow
    }
}

func run() : bool {
    var app = StateApp { saved : 0u32, text : string() }
    var options = Options.make()
    options.width = 720
    options.height = 480
    options.scale = 1.0f
    options.fixed_time = true
    options.theme = ThemeMode.Light
    options.font_file = "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
    options.state_hook = app_state_hook(&mut app)
    var made = make_harness(&mut app, options)
    if(made is Result.Err) { return fail("harness") }
    var Ok(h) = made else return false
    var settled = h.settle()
    if(settled is Result.Err) { h.close(); return fail("settle") }

    // Establish a distinctive host-owned state.
    var fr = h.focus_key(k_a())
    if(fr is Result.Err) { h.close(); return fail("focus-a") }
    h.set_scroll_key(k_scroll(), Point { x : 0.0f, y : 42.0f })
    h.set_theme(ThemeMode.Dark)
    h.set_text_scale(1.25f)
    h.set_reduced_motion(true)
    h.app_mut().saved = 7u32
    var s1 = h.settle()
    if(s1 is Result.Err) { h.close(); return fail("settle-1") }

    var t0 = std::chrono::Instant.now()
    var st = h.capture_state()
    var capture_us = t0.elapsed().as_micros()
    if(!st.app_implemented) { h.close(); return fail("app-implemented") }
    if(st.focus is Option.None) { h.close(); return fail("focus-captured") }
    if(st.scrolls.size() == 0u) { h.close(); return fail("scroll-captured") }
    if(st.theme != ThemeMode.Dark) { h.close(); return fail("theme-captured") }
    if(st.density != Density.Comfortable) { h.close(); return fail("density-captured") }
    if(st.text_scale != 1.25f) { h.close(); return fail("scale-captured") }
    if(!st.reduced_motion) { h.close(); return fail("reduced-captured") }

    // Mutate every captured dimension.
    var fb = h.focus_key(k_b())
    if(fb is Result.Err) { h.close(); return fail("focus-b") }
    h.set_scroll_key(k_scroll(), Point.zero())
    h.set_theme(ThemeMode.Light)
    h.set_text_scale(1.0f)
    h.set_reduced_motion(false)
    h.app_mut().saved = 1u32
    var s2 = h.settle()
    if(s2 is Result.Err) { h.close(); return fail("settle-2") }

    var t1 = std::chrono::Instant.now()
    var rr = h.restore_state(&st)
    var apply_us = t1.elapsed().as_micros()
    if(rr is Result.Err) { h.close(); return fail("restore") }
    var t2 = std::chrono::Instant.now()
    var s3 = h.settle()
    var settle_us = t2.elapsed().as_micros()
    if(s3 is Result.Err) { h.close(); return fail("settle-3") }

    if(h.theme_mode() != ThemeMode.Dark) { h.close(); return fail("theme-restored") }
    if(h.text_scale_value() != 1.25f) { h.close(); return fail("scale-restored") }
    if(!h.reduced_motion()) { h.close(); return fail("reduced-restored") }
    if(h.app().saved != 7u32) { h.close(); return fail("app-restored") }
    var sc = h.scroll_offset(k_scroll())
    if(sc.y != 42.0f) { h.close(); return fail("scroll-restored") }
    var fid = zeroed<NodeId>()
    var focused = h.focused()
    switch(focused) {
        Some(v) => { fid = v }
        None() => { h.close(); return fail("focus-restored-none") }
    }
    var aid = zeroed<NodeId>()
    var by = h.by_key(k_a())
    switch(by) {
        Some(v) => { aid = v }
        None() => { h.close(); return fail("focus-key") }
    }
    if(fid.index() != aid.index()) { h.close(); return fail("focus-restored") }

    // Invalid versions are rejected before any host mutation.
    var bad = st
    bad.version = 99u32
    var before = h.theme_mode()
    var br = h.restore_state(&bad)
    if(br is Result.Ok) { h.close(); return fail("bad-version") }
    if(h.theme_mode() != before) { h.close(); return fail("bad-version-mutated") }

    unsafe {
        printf("STATE_BENCH capture_us=%ld apply_us=%ld settle_us=%ld scroll=%d app_saved=%u\n",
            capture_us as long, apply_us as long, settle_us as long,
            (sc.y != 0.0f) as int, h.app().saved)
    }
    h.close()
    return true
}

} // namespace state_tests

// Windows accessibility fixture: real Win32 app with semantics nodes
// (heading, enabled/disabled buttons, checkbox, text entry) used by the
// external PowerShell MSAA/UIA probe in a11y_probe.ps1.
using std::Result;
using std::Unit;
using std::string_view;

public namespace win32_a11y_fixture_tests {

public struct A11yFixtureApp {
    var clicks : u32
    var updates : u32
    var closed : bool
}

func fixture_sem(role : Role, label : string_view) : Semantics {
    var s = ui_internal::semantics_empty()
    s.role = role
    s.label = label
    return s
}

impl Application for A11yFixtureApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col = b.column(key("a11y_fixture_col"), Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.LG).gap(Space.MD).align_items(Align.Start))
        b.child(root, col)

        // Heading text node.
        var title = b.text(key("a11y_fixture_heading"), "Accessibility",
            Style.new().text(TextRole.H2).foreground(ColorToken.OnSurface))
        var hs = fixture_sem(Role.Heading, "Accessibility")
        b.semantics(title, hs)
        b.test_id(title, "a11y_heading")
        b.child(col, title)

        // Primary action button; label changes after the real command dispatch.
        var btn = b.row(key("a11y_fixture_button"), Style.new().width(Dim.Px(260.0f)).height(Dim.Px(48.0f)).background(ColorToken.Primary).radius(Radius.MD))
        b.focusable(btn, 0i32)
        b.command(btn, CommandId.make(777u32))
        var blabel : string_view = "Activate Save"
        if(self.clicks > 0u32) { blabel = "Activate Save (clicked 1)" }
        var bs = fixture_sem(Role.Button, blabel)
        bs.description = "Primary action"
        b.semantics(btn, bs)
        b.test_id(btn, "a11y_button")
        var btxt = b.text(key("a11y_fixture_button_text"), blabel,
            Style.new().text(TextRole.Label).foreground(ColorToken.OnPrimary))
        b.child(btn, btxt)
        b.child(col, btn)

        // Disabled button (states.disabled -> STATE_SYSTEM_UNAVAILABLE).
        var dis = b.row(key("a11y_fixture_disabled"), Style.new().width(Dim.Px(220.0f)).height(Dim.Px(44.0f)).background(ColorToken.SurfaceRaised).radius(Radius.MD))
        b.focusable(dis, 2i32)
        b.disabled(dis, true)
        var ds = fixture_sem(Role.Button, "Disabled Action")
        b.semantics(dis, ds)
        b.test_id(dis, "a11y_disabled")
        b.child(col, dis)

        // Checked checkbox (role + checked state).
        var chk = b.row(key("a11y_fixture_check"), Style.new().width(Dim.Px(220.0f)).height(Dim.Px(44.0f)).background(ColorToken.SurfaceRaised).radius(Radius.MD))
        b.focusable(chk, 3i32)
        var cs = fixture_sem(Role.Checkbox, "Remember me")
        cs.states.checked = true
        b.semantics(chk, cs)
        b.test_id(chk, "a11y_check")
        b.child(col, chk)

        // Text entry with value + description.
        var ent = b.row(key("a11y_fixture_entry"), Style.new().width(Dim.Px(300.0f)).height(Dim.Px(44.0f)).background(ColorToken.SurfaceRaised).radius(Radius.MD))
        b.focusable(ent, 1i32)
        var es = fixture_sem(Role.TextField, "Name")
        es.value = "Ada Lovelace"
        es.description = "Your name"
        b.semantics(ent, es)
        b.test_id(ent, "a11y_entry")
        b.child(col, ent)

        // Status text node reflecting command dispatches.
        var status_label : string_view = "Ready"
        if(self.clicks > 0u32) { status_label = "Clicked 1" }
        var status = b.text(key("a11y_fixture_status"), status_label,
            Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface))
        var ss = fixture_sem(Role.Status, status_label)
        b.semantics(status, ss)
        b.test_id(status, "a11y_status")
        b.child(col, status)

        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.updates = self.updates + 1u32
        if(ev.kind == EventKind.Command) {
            switch(ev.payload) {
                Command(p) => {
                    if(p.id.raw() == 777u32) {
                        self.clicks = self.clicks + 1u32
                        unsafe { printf("A11Y_FIXTURE_CLICKED %u\n", self.clicks) }
                        ctx.request_view()
                    }
                }
                default => { }
            }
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

public func fixture_run() : int {
    var app = A11yFixtureApp { clicks : 0u32, updates : 0u32, closed : false }
    var o = Options.make()
    o.title = "Chemical A11y Fixture"
    o.width = 480
    o.height = 360
    o.headless = false
    o.renderer = Renderer.Cpu
    o.fixed_time = true
    o.scale = 1.0f
    o.max_frames = 0u32
    ui_native::set_win32_test_plan(ui_native::Win32TestPlan {
        quit_after_ms : 20000u32,
        click_after_ms : 0u32, click_x : 0, click_y : 0,
        key_after_ms : 0u32, key_vk : 0, key_char : 0u32,
        resize_after_ms : 0u32, resize_w : 0, resize_h : 0,
        close_after_ms : 0u32
    })
    var r = run_with(&mut app, o)
    ui_native::clear_win32_test_plan()
    if(r is Result.Err) { return 1 }
    unsafe { printf("A11Y_FIXTURE_DONE clicks=%u closed=%d\n", app.clicks, app.closed as int) }
    if(!app.closed) { return 2 }
    if(app.clicks != 1u32) { return 3 }
    return 0
}

} // namespace win32_a11y_fixture_tests

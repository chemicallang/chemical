// P3.8 real AT-SPI probe app. It is a normal ui_native application; the probe
// drives the GTK accessibility tree, not an app-private test hook.
using std::Option;
using std::Result;
using std::Unit;
using std::string_view;

public struct A11yApp {
    var saved : u32
    var extra_saved : u32
    var second : WindowId
    var extra_focus : u32
}

impl Application for A11yApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        // P3.6c: a second real toplevel with its own distinct tree. The probe
        // addresses its AT-SPI subtree independently of the primary.
        var spec = WindowSpec.make()
        spec.title = "Extra Pane"
        spec.size = Size.new(380.0f, 280.0f)
        var r = ctx.open_window(spec)
        if(r is Result.Ok) { var Ok(id) = r else return Result.Ok<Unit,UiError>(Unit{}); self.second = id }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var extra = frame.window.equals_window(self.second)
        var root = ui_internal::view_root(b)
        var bg = ColorToken.Surface
        if(extra) { bg = ColorToken.SurfaceRaised }
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(bg))
        var col = b.column(key("a11y_col"), Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.LG).gap(Space.MD))
        b.child(root, col)
        if(extra) {
            var heading = b.text(key("a11y_extra_heading"), "Extra Window",
                Style.new().height(Dim.Px(32.0f)).text(TextRole.H1).foreground(ColorToken.OnSurface))
            var hs = kit_sem(Role.Heading, "Extra Window")
            hs.level = 1u8
            b.semantics(heading, hs)
            b.child(col, heading)
            var body = b.text(key("a11y_extra_body"), "Second pane",
                Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
            b.semantics(body, kit_sem(Role.Text, "Second pane"))
            b.child(col, body)
            var extra_save = button(b, key("extra_save"),
                ButtonProps.make("Extra Action", CommandId.make(2u32),
                    ButtonVariant.Secondary, ControlSize.Md, 0u32, false, false, "extra-save"))
            b.child(col, extra_save)
            return Result.Ok<NodeId,UiError>(root)
        }

        var heading = b.text(key("a11y_heading"), "Accessibility",
            Style.new().height(Dim.Px(32.0f)).text(TextRole.H1).foreground(ColorToken.OnSurface))
        var hs = kit_sem(Role.Heading, "Accessibility")
        hs.level = 1u8
        b.semantics(heading, hs)
        b.child(col, heading)

        var body = b.text(key("a11y_body"), "Native GTK accessibility mirror",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.semantics(body, kit_sem(Role.Text, "Native GTK accessibility mirror"))
        b.child(col, body)

        var save = button(b, key("save"),
            ButtonProps.make("Accessible Save", CommandId.make(1u32),
                ButtonVariant.Primary, ControlSize.Md, 0u32, false, false, "save"))
        b.child(col, save)

        var name = text_input(b, key("name"),
            TextInputProps.make("Name", "Ada Lovelace",
                CommandId.make(0u32), CommandId.make(0u32), CommandId.make(0u32),
                "Your name", "", "", "", "", 0u32, false, false, false, false, false, false, false, "name"))
        b.child(col, name)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind == EventKind.Focus && ev.window.equals_window(self.second)) {
            self.extra_focus = self.extra_focus + 1u32
            unsafe { write(1, "A11Y_EXTRA_FOCUS\n" as *void, 17u) }
        }
        if(ev.kind == EventKind.Command) {
            var activate = false
            var extra = false
            switch(ev.payload) {
                Command(p) => {
                    if(p.id.raw() == 1u32) { activate = true }
                    if(p.id.raw() == 2u32) { extra = true }
                }
                default => { }
            }
            if(extra && ev.window.equals_window(self.second)) {
                self.extra_saved = self.extra_saved + 1u32
                unsafe { write(1, "A11Y_EXTRA_ACTIVATED\n" as *void, 21u) }
            }
            if(activate) {
                self.saved = self.saved + 1u32
                unsafe { write(1, "A11Y_ACTIVATED\n" as *void, 15u) }
                ctx.request_quit()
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

public func main() : int {
    var app = A11yApp { saved : 0u32, extra_saved : 0u32,
        second : zeroed<WindowId>(), extra_focus : 0u32 }
    var options = Options.make()
    options.width = 640
    options.height = 480
    options.max_frames = 0u32
    var r = run_with(&mut app, options)
    if(r is Result.Ok) { return 0 }
    return 1
}

// P5.7 tiny watch/restart fixture. It owns one counter and exposes it through
// the typed StateHook so a watch restart can prove app-state restore.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;

public struct WatchApp {
    var saved : u32
}

func k_root() : Key { return key("watch.root") }
func k_btn() : Key { return key("watch.button") }
func k_status() : Key { return key("watch.status") }
func k_scroll() : Key { return key("watch.scroll") }
func k_content() : Key { return key("watch.content") }

func sem(role : Role, label : string_view) : Semantics {
    var s = ui_internal::semantics_empty()
    s.role = role
    s.label = label
    return s
}

func watch_status_text(app : &WatchApp) : string {
    var s = string("saved=")
    s.append_uinteger(app.saved as ubigint)
    return s
}

func watch_state_apply(value : &JsonValue, out : &mut u32) {
    if(!(value is JsonValue.Object)) { return }
    var Object(map) = value else return
    var k = string("saved")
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

impl StateHook for WatchApp {
    public func state_snapshot(&self) : string {
        var s = string()
        s.append_view("{\"saved\":")
        s.append_uinteger(self.saved as ubigint)
        s.append('}')
        return s
    }
    public func state_restore(&mut self, state : string_view) : Result<Unit,UiError> {
        var parsed = json::parse_with_limit(state, 4096u)
        if(parsed is Result.Err) {
            return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "bad app state"))
        }
        var Ok(value) = parsed else return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Internal, "app state corrupt"))
        var next = self.saved
        watch_state_apply(&value, &mut next)
        self.saved = next
        return Result.Ok<Unit,UiError>(Unit{})
    }
}

impl Application for WatchApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col = b.column(k_root(), Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.SM).gap(Space.XS))
        b.child(root, col)
        var btn = b.row(k_btn(), Style.new().width(Dim.Px(160.0f)).height(Dim.Px(44.0f)).background(ColorToken.Primary).radius(Radius.SM))
        b.focusable(btn, 0i32)
        b.command(btn, CommandId.make(1u32))
        b.semantics(btn, sem(Role.Button, "Increment"))
        b.test_id(btn, "watch-button")
        b.child(col, btn)
        var status_text = watch_status_text(self)
        var status = b.row(k_status(), Style.new().width(Dim.Fill()).height(Dim.Px(32.0f)).background(ColorToken.SurfaceRaised))
        b.semantics(status, sem(Role.Text, status_text.to_view()))
        b.test_id(status, "watch-status")
        b.child(col, status)
        var sc = b.scroll(k_scroll(), Style.new().width(Dim.Px(240.0f)).height(Dim.Px(80.0f)), Axis.Vertical)
        b.semantics(sc, sem(Role.ScrollView, "Scroll"))
        b.test_id(sc, "watch-scroll")
        b.child(col, sc)
        var content = b.column(k_content(), Style.new().width(Dim.Fill()).height(Dim.Px(400.0f)).gap(Space.XS))
        b.child(sc, content)
        var i : u32 = 0u32
        while(i < 8u32) {
            var row = b.row(key_of("watch.row", i as u64), Style.new().height(Dim.Px(40.0f)).background(ColorToken.SurfaceRaised))
            b.child(content, row)
            i = i + 1u32
        }
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind == EventKind.Command) {
            var is_one = false
            switch(ev.payload) {
                Command(cp) => { if(cp.id.raw() == 1u32) { is_one = true } }
                default => { }
            }
            if(is_one) {
                self.saved = self.saved + 1u32
                ctx.request_view()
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

public func main(argc : int, argv : **char) : int {
    var port : u16 = 0u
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
        i = i + 1
    }
    var app = WatchApp { saved : 0u32 }
    var options = Options.make()
    options.title = "Chemical UI Watch"
    options.width = 520
    options.height = 420
    options.debug_port = port
    options.state_hook = app_state_hook(&mut app)
    var r = run_with(&mut app, options)
    if(r is Result.Ok) { return 0 }
    return 1
}

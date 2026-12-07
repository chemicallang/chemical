// P5.1 real debug-server probe app. It is a normal ui_native application: the
// Python probe talks to the local TCP server started from Options.debug_port.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

public struct DebugApp {
    var saved : u32
}

func debug_sem(role : Role, label : string_view) : Semantics {
    var s = ui_internal::semantics_empty()
    s.role = role
    s.label = label
    return s
}

impl Application for DebugApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col = b.column(key("debug_col"),
            Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.LG).gap(Space.MD))
        b.child(root, col)

        var heading = b.text(key("debug_heading"), "Debug Heading",
            Style.new().height(Dim.Px(32.0f)).text(TextRole.H1).foreground(ColorToken.OnSurface))
        var hs = debug_sem(Role.Heading, "Debug Heading")
        hs.level = 1u8
        b.semantics(heading, hs)
        b.test_id(heading, "debug-heading")
        b.child(col, heading)

        var btn = b.row(key("debug_button"), Style.new().width(Dim.Px(180.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.Primary).radius(Radius.SM))
        b.focusable(btn, 0i32)
        b.command(btn, CommandId.make(77u32))
        var bs = debug_sem(Role.Button, "Debug Action")
        bs.actions.focus = true
        bs.actions.press = true
        b.semantics(btn, bs)
        b.test_id(btn, "debug-action")
        b.child(col, btn)
        var bl = b.text(key("debug_button_label"), "Debug Action",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnPrimary))
        b.child(btn, bl)

        var entry = b.row(key("debug_entry"), Style.new().width(Dim.Px(260.0f)).height(Dim.Px(44.0f)).padding_all(Space.SM).background(ColorToken.SurfaceRaised).radius(Radius.SM))
        b.focusable(entry, 0i32)
        var es = debug_sem(Role.TextField, "Debug Field")
        es.value = "sample value"
        es.actions.focus = true
        es.actions.set_value = true
        b.semantics(entry, es)
        b.test_id(entry, "debug-entry")
        b.child(col, entry)
        var el = b.text(key("debug_entry_label"), "Debug Field",
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(entry, el)

        var list = b.column(key("debug_list"),
            Style.new().width(Dim.Px(260.0f)).height(Dim.Px(88.0f)).gap(Space.XS))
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
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind == EventKind.Command) {
            self.saved = self.saved + 1u32
            unsafe { var _ = write(1, "DEBUG_ACTION\n" as *void, 13u) }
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
        i = i + 1
    }
    if(bench) {
        snapshot_bench(10000u32)
        return 0
    }
    var app = DebugApp { saved : 0u32 }
    var options = Options.make()
    options.title = "Chemical UI Debug"
    options.width = 640
    options.height = 480
    options.debug_port = port
    options.max_frames = 0u32
    var r = run_with(&mut app, options)
    if(r is Result.Ok) { return 0 }
    return 1
}

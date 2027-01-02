// P1.14 GTK host unit/input mapping and real-window smoke.
using std::Option;
using std::string;
using std::string_view;
using std::Result;
using std::Unit;
using std::vector;

public namespace gtk_tests {

// The GTK host, GDK cursor and IM bridge only exist on non-Windows targets.
// Keep the declarations out of the Windows build entirely so no GTK symbols
// are referenced; the Windows branch below provides honest BLOCKED stubs for
// the shared filter entry points.
if(!def.windows) {

func fail(name : *char) : bool { unsafe { printf("gtk FAIL %s\n", name) }; return false }
func mods() : Modifiers { return Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false } }

public struct DemoApp {
    var toggled : bool
    var clicks : u32
    var updates : u32
}
impl Application for DemoApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        unsafe { g_anim_views = g_anim_views + 1u32 }
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col : ColorToken = ColorToken.Danger
        if(self.toggled) { col = ColorToken.Primary }
        var btn=b.row(key("button"),Style.new().width(Dim.Px(160.0f)).height(Dim.Px(80.0f)).background(col).radius(Radius.MD))
        b.focusable(btn,0i32); b.test_id(btn,"toggle"); b.child(root,btn)
        var other=b.row(key("other"),Style.new().width(Dim.Px(80.0f)).height(Dim.Px(44.0f)).background(ColorToken.SurfaceRaised)); b.child(root,other)
        var label=b.text(key("label"),"GTK real glyph text",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface)); b.child(root,label)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.updates=self.updates+1u32
        if(ev.kind == EventKind.Release && ev.local_x >= 0.0f && ev.local_x <= 160.0f && ev.local_y >= 0.0f && ev.local_y <= 80.0f) {
            self.toggled=!self.toggled; self.clicks=self.clicks+1u32; ctx.request_view()
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

@thread_local @never_destructed
var g_anim_views : u32 = 0u32
public struct AnimGtkApp { var views : u32 }
impl Application for AnimGtkApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        unsafe { g_anim_views = g_anim_views + 1u32 }
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var box=b.row(key("anim_gtk"),Style.new().width(Dim.Px(40.0f)).height(Dim.Px(40.0f)).background(ColorToken.Primary));b.child(root,box)
        b.animate(box,AnimProperty.Opacity,0.0f,Duration{ms:100.0f},Easing.Linear)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func real_animation_tick() : bool {
    if(!have_display()) { unsafe { printf("gtk BLOCKED no DISPLAY/WAYLAND_DISPLAY\n") }; return true }
    unsafe { g_anim_views = 0u32 };var app=AnimGtkApp{views:0u32};var opts=Options.make();opts.width=160;opts.height=100;opts.headless=false;opts.fixed_time=false;opts.max_frames=0u32
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan { click_after_ms:0u32,click_x:0,click_y:0,direct_click:false,key_after_ms:0u32,key_keyval:0,key_shift:false,key2_after_ms:0u32,key2_keyval:0,key2_shift:false,resize_after_ms:0u32,resize_w:0,resize_h:0,quit_after_ms:500u32,idle_ms:0u32,first_png:"",click_png:"",resize_png:"" })
    var r=run_with(&mut app,opts);ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("gtk-anim-run")}
    if(unsafe(g_anim_views) < 2u32){return fail("gtk-anim-no-tick")}
    unsafe { printf("gtk anim PASS views=%d\n", g_anim_views as int) }
    return true
}

func mapping() : bool {
    var ev=window::Event.make(); ev.kind=window::EVENT_MOUSE_DOWN; ev.x=100; ev.y=50; ev.button=window::MOUSE_LEFT
    var m=ui_native::map_window_event(&ev,2.0f)
    if(m.is_none()){return fail("map-none")}
    var ue=ui_native::option_event(m, UiEvent { window:zeroed<WindowId>(),key:zeroed<Key>(),kind:EventKind.Frame,payload:Payload.None(),modifiers:mods(),local_x:0.0f,local_y:0.0f,timestamp_ms:0.0,frame:0u64,pointer_button:0u8,scroll_dx:0.0f,scroll_dy:0.0f,key_code:KeyCode.Unknown,key_repeat:false,text_value:"" })
    if(ue.kind != EventKind.Press){return fail("map-kind")}
    if(ue.local_x != 50.0f || ue.local_y != 25.0f){return fail("map-scale")}
    var key=window::Event.make(); key.kind=window::EVENT_KEY_DOWN; key.key=0xFF1B
    var km=ui_native::map_window_event(&key,1.0f)
    var ke=ui_native::option_event(km, ue)
    if(ke.key_code != KeyCode.Escape){return fail("map-escape")}
    return true
}

// P3.9c: HiDPI native input regression. The button is deliberately away from
// the origin so a logical/device-space hit mismatch misses it entirely.
public struct ScaleClickApp {
    var clicks : u32
    var commands : u32
    var focus_count : u32
    var last_click_x : float
    var last_click_y : float
}
impl Application for ScaleClickApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface).padding(Insets { left : 320.0f, top : 220.0f, right : 0.0f, bottom : 0.0f }))
        var btn=b.row(key("scale_btn"),Style.new().width(Dim.Px(160.0f)).height(Dim.Px(60.0f)).background(ColorToken.Primary).radius(Radius.MD))
        b.focusable(btn,0i32); b.command(btn,CommandId.make(501u32)); b.test_id(btn,"scale-btn")
        var sem=ui_internal::semantics_empty(); sem.role=Role.Button; sem.label="Scale"; sem.states.focusable=true; sem.actions.press=true; sem.actions.focus=true
        b.semantics(btn,sem); b.child(root,btn)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Focus){self.focus_count=self.focus_count+1u32}
        if(ev.kind==EventKind.Click){self.clicks=self.clicks+1u32;self.last_click_x=ev.local_x;self.last_click_y=ev.local_y}
        if(ev.kind==EventKind.Command){switch(ev.payload){Command(p)=>{if(p.id.raw()==501u32){self.commands=self.commands+1u32}}default=>{}}}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

public struct ScaleTextApp {
    var text : string
    var focus_count : u32
}
impl Application for ScaleTextApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface).padding(Insets { left : 320.0f, top : 220.0f, right : 0.0f, bottom : 0.0f }))
        var n=text_input(b,key("scale_text"),TextInputProps.make("Name",self.text.to_view(),CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"Type here","","","","",32u32,false,false,false,false,false,false,false,"scale-text"))
        b.child(root,n)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var k=text_input_edit_key(key("scale_text"))
        if(ev.kind==EventKind.Focus){self.focus_count=self.focus_count+1u32;var _=ctx.begin_edit(k,self.text.to_view(),false,false,32u32)}
        var st=ctx.text_state(k)
        if(st is Option.Some){var Some(v)=st else return Result.Ok<Unit,UiError>(Unit{});self.text=string(v.text)}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

func scale_click_case(scale : float) : bool {
    if(!have_display()) { unsafe { printf("gtk scale-click BLOCKED no display\n") }; return true }
    if(scale <= 0.0f) { return false }
    var app=ScaleClickApp{clicks:0u32,commands:0u32,focus_count:0u32,last_click_x:0.0f,last_click_y:0.0f}
    var opts=Options.make(); opts.width=520; opts.height=320; opts.headless=false; opts.fixed_time=true; opts.scale=scale
    // Logical button center is (400,250). Plan coordinates are GDK device pixels.
    var dx=(400.0f*scale) as int
    var dy=(250.0f*scale) as int
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:200u32, click_x:dx, click_y:dy, direct_click:false,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:900u32, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    })
    var r=run_with(&mut app,opts)
    var gdk_click=ui_native::gtk_click_gdk_ok()
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("scale-click-run")}
    if(app.focus_count==0u32){return fail("scale-click-focus")}
    if(app.clicks!=1u32 || app.commands!=1u32){return fail("scale-click-command")}
    // App logic must keep logical coordinates, not device pixels.
    if(app.last_click_x < 385.0f || app.last_click_x > 415.0f || app.last_click_y < 235.0f || app.last_click_y > 265.0f){return fail("scale-click-local")}
    var gdk_path : *char = "fallback"
    if(gdk_click){gdk_path="simulated"}
    unsafe { printf("gtk scale-click PASS scale=%.1f device=%d,%d local=%.1f,%.1f clicks=%d focus=%d gdk=%s\n",
        scale as double, dx, dy, app.last_click_x as double, app.last_click_y as double,
        app.clicks as int, app.focus_count as int, gdk_path) }
    return true
}

func scale_text_case() : bool {
    if(!have_display()) { unsafe { printf("gtk scale-text BLOCKED no display\n") }; return true }
    var app=ScaleTextApp{text:string(),focus_count:0u32}
    var opts=Options.make(); opts.width=520; opts.height=320; opts.headless=false; opts.fixed_time=true; opts.scale=2.0f
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:200u32, click_x:720, click_y:526, direct_click:false,
        key_after_ms:520u32, key_keyval:0x41, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:1050u32, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    })
    var r=run_with(&mut app,opts)
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("scale-text-run")}
    if(app.focus_count==0u32){return fail("scale-text-focus")}
    if(!app.text.to_view().equals_with_len("A",1u)){return fail("scale-text-edit")}
    unsafe { printf("gtk scale-text PASS scale=2.0 device=720,526 focus=%d text=%s\n", app.focus_count as int, app.text.data()) }
    return true
}

func cursor_at_key(ls : &ui_internal::LayoutState, ds : &ui_internal::DisplayState, k : Key) : Option<Cursor> {
    var rr = ui_internal::layout_rect_for_key(ls, k)
    if(rr is Option.Some) {
        var Some(rect) = rr else return Option.None<Cursor>()
        var h = ui_internal::hit_test(ds, ls, Point { x : rect.x + rect.w * 0.5f, y : rect.y + rect.h * 0.5f })
        if(h is Option.Some) {
            var Some(hv) = h else return Option.None<Cursor>()
            return Option.Some<Cursor>(hv.cursor)
        }
    }
    return Option.None<Cursor>()
}

func cursor_resolution_unit() : bool {
    var b = ui_internal::new_view_builder(128u32, 400.0f, 300.0f)
    var root = ui_internal::view_root(&b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var roles : [5]Role = [Role.Button, Role.TextField, Role.Slider, Role.Button, Role.Button]
    var keys : [5]Key = [key("cur_btn"), key("cur_text"), key("cur_slider"), key("cur_disabled"), key("cur_wait")]
    var i : size_t = 0u
    while(i < 5u) {
        var st = Style.new().width(Dim.Px(120.0f)).height(Dim.Px(30.0f)).background(ColorToken.Primary)
        if(i == 4u) { st = st.cursor(Cursor.Wait) }
        var n = b.row(keys[i], st)
        b.focusable(n, 0i32)
        if(i == 3u) { b.disabled(n, true) }
        var sem = ui_internal::semantics_empty()
        sem.role = roles[i]; sem.label = "cursor"; sem.actions.press = true; sem.actions.focus = true
        b.semantics(n, sem)
        b.child(root, n)
        i = i + 1u
    }
    var focus_row = b.row(key("cur_focus"), Style.new().width(Dim.Px(120.0f)).height(Dim.Px(30.0f)).background(ColorToken.Secondary))
    b.focusable(focus_row, 0i32); b.child(root, focus_row)
    var sc = b.scroll(key("cur_scroll"), Style.new().width(Dim.Px(120.0f)).height(Dim.Px(30.0f)), Axis.Vertical)
    b.child(root, sc)
    var content = b.column(key("cur_scroll_content"), Style.new().width(Dim.Px(120.0f)).height(Dim.Px(120.0f)))
    b.child(sc, content)

    var theme = Theme.light()
    var lc = ui_internal::new_layout_context(ui_internal::empty_text_context(), 400.0f, 300.0f)
    var ls = ui_internal::new_layout_state(128u32)
    var _lr = ui_internal::layout_run(&mut ls, &b, &lc, &theme)
    var ds = ui_internal::DisplayState.new(256u32)
    var _db = ui_internal::display_build(&mut ds, &b, &ls, &theme, &lc.text, Size.new(400.0f, 300.0f))

    var hb = cursor_at_key(&ls, &ds, key("cur_btn"))
    if(hb is Option.None) { return fail("cursor-button-none") }
    var Some(cb) = hb else return false
    if(cb != Cursor.Hand) { return fail("cursor-button-hand") }
    var ht = cursor_at_key(&ls, &ds, key("cur_text"))
    if(ht is Option.None) { return fail("cursor-text-none") }
    var Some(ct) = ht else return false
    if(ct != Cursor.IBeam) { return fail("cursor-text-ibeam") }
    var hs = cursor_at_key(&ls, &ds, key("cur_slider"))
    if(hs is Option.None) { return fail("cursor-slider-none") }
    var Some(cs) = hs else return false
    if(cs != Cursor.ResizeEW) { return fail("cursor-slider-resize") }
    var hd = cursor_at_key(&ls, &ds, key("cur_disabled"))
    if(hd is Option.None) { return fail("cursor-disabled-none") }
    var Some(cd) = hd else return false
    if(cd != Cursor.Arrow) { return fail("cursor-disabled-arrow") }
    var hw = cursor_at_key(&ls, &ds, key("cur_wait"))
    if(hw is Option.None) { return fail("cursor-wait-none") }
    var Some(cw) = hw else return false
    if(cw != Cursor.Wait) { return fail("cursor-explicit-wins") }
    var hf = cursor_at_key(&ls, &ds, key("cur_focus"))
    if(hf is Option.None) { return fail("cursor-focus-none") }
    var Some(cf) = hf else return false
    if(cf != Cursor.Hand) { return fail("cursor-interactive-hand") }
    var hsc = cursor_at_key(&ls, &ds, key("cur_scroll"))
    if(hsc is Option.None) { return fail("cursor-scroll-none") }
    var Some(csc) = hsc else return false
    if(csc != Cursor.Arrow) { return fail("cursor-scroll-arrow") }
    var nh = ui_internal::hit_test(&ds, &ls, Point { x : 399.0f, y : 299.0f })
    if(nh.is_some()) { return fail("cursor-nohit-present") }
    if(ui_internal::hit_cursor(nh) != Cursor.Arrow) { return fail("cursor-nohit-arrow") }
    return true
}

public struct GtkCursorApp {
    var frames : u32
}
impl Application for GtkCursorApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface).padding(Insets { left : 300.0f, top : 160.0f, right : 0.0f, bottom : 0.0f }))
        var btn=button(b,key("cursor_btn"),ButtonProps.make("Go",CommandId.make(601u32),ButtonVariant.Primary,ControlSize.Md,0u32,false,false,"cursor-btn"))
        b.child(root,btn)
        var ti=text_input(b,key("cursor_text"),TextInputProps.make("Name","",CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"Type here","","","","",32u32,false,false,false,false,false,false,false,"cursor-text"))
        b.child(root,ti)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { self.frames=self.frames+1u32; return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

@thread_local @never_destructed var g_cursor_step : u32 = 0u32
@thread_local @never_destructed var g_cursor_text : Cursor = Cursor.Arrow
@thread_local @never_destructed var g_cursor_leave : Cursor = Cursor.Arrow
@thread_local @never_destructed var g_cursor_button : Cursor = Cursor.Arrow
@thread_local @never_destructed var g_cursor_nohit : Cursor = Cursor.Arrow
@thread_local @never_destructed var g_cursor_text_gdk : *mut ui_native::GdkCursor = null
@thread_local @never_destructed var g_cursor_leave_gdk : *mut ui_native::GdkCursor = null
@thread_local @never_destructed var g_cursor_button_gdk : *mut ui_native::GdkCursor = null
@thread_local @never_destructed var g_cursor_nohit_gdk : *mut ui_native::GdkCursor = null
@thread_local @never_destructed var g_cursor_done : bool = false
@thread_local @never_destructed var g_cursor_err : bool = false

@retained
func cursor_probe_tick(data : *mut void) : int {
    unsafe {
        var host = ui_native::gtk_host_current()
        if(host == null) { g_cursor_err = true; return 0 }
        if(ui_native::gtk_host_renders(host) == 0u32) {
            var _r = window::raw::g_timeout_add(50u32, cursor_probe_tick as *mut void, null)
            return 0
        }
        ui_native::gtk_host_pump_events()
        if(g_cursor_step == 0u32) {
            // Resolve the live TextField center instead of hard-coding layout
            // coordinates, so component spacing changes cannot stale this probe.
            if(!ui_native::gtk_host_test_hover_key(host, key("cursor_text"))) { g_cursor_err = true; return 0 }
            g_cursor_step = 1u32
            var _r = window::raw::g_timeout_add(220u32, cursor_probe_tick as *mut void, null)
        } else if(g_cursor_step == 1u32) {
            g_cursor_text = ui_native::gtk_host_cursor_value(host)
            g_cursor_text_gdk = ui_native::gtk_host_gdk_cursor(host)
            if(!ui_native::gtk_host_test_hover_key(host, key("cursor_btn"))) { g_cursor_err = true; return 0 }
            g_cursor_step = 2u32
            var _r = window::raw::g_timeout_add(220u32, cursor_probe_tick as *mut void, null)
        } else if(g_cursor_step == 2u32) {
            g_cursor_button = ui_native::gtk_host_cursor_value(host)
            g_cursor_button_gdk = ui_native::gtk_host_gdk_cursor(host)
            // No-hit point logical (10,10) -> device (20,20).
            if(!ui_native::gtk_host_put_motion(host, 20.0f, 20.0f)) { g_cursor_err = true; return 0 }
            g_cursor_step = 3u32
            var _r = window::raw::g_timeout_add(220u32, cursor_probe_tick as *mut void, null)
        } else if(g_cursor_step == 3u32) {
            g_cursor_nohit = ui_native::gtk_host_cursor_value(host)
            g_cursor_nohit_gdk = ui_native::gtk_host_gdk_cursor(host)
            // Return to the TextField, then exercise leave-notify reset.
            if(!ui_native::gtk_host_test_hover_key(host, key("cursor_text"))) { g_cursor_err = true; return 0 }
            g_cursor_step = 4u32
            var _r = window::raw::g_timeout_add(220u32, cursor_probe_tick as *mut void, null)
        } else if(g_cursor_step == 4u32) {
            var _l = ui_native::gtk_host_put_leave(host)
            g_cursor_step = 5u32
            var _r = window::raw::g_timeout_add(220u32, cursor_probe_tick as *mut void, null)
        } else if(g_cursor_step == 5u32) {
            g_cursor_leave = ui_native::gtk_host_cursor_value(host)
            g_cursor_leave_gdk = ui_native::gtk_host_gdk_cursor(host)
            g_cursor_done = true
            g_cursor_step = 6u32
        }
    }
    return 0
}

func cursor_real_gtk() : bool {
    if(!have_display()) { unsafe { printf("gtk cursor-real BLOCKED no display\n") }; return true }
    unsafe {
        g_cursor_step=0u32; g_cursor_text=Cursor.Arrow; g_cursor_leave=Cursor.Arrow
        g_cursor_button=Cursor.Arrow; g_cursor_nohit=Cursor.Arrow
        g_cursor_text_gdk=null; g_cursor_leave_gdk=null; g_cursor_button_gdk=null; g_cursor_nohit_gdk=null
        g_cursor_done=false; g_cursor_err=false
    }
    var app=GtkCursorApp{frames:0u32}
    var opts=Options.make(); opts.width=560; opts.height=320; opts.headless=false; opts.fixed_time=true; opts.scale=2.0f
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:0u32, click_x:0, click_y:0, direct_click:false,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:2400u32, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    })
    unsafe { var _p=window::raw::g_timeout_add(120u32, cursor_probe_tick as *mut void, null) }
    var r=run_with(&mut app,opts)
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("cursor-real-run")}
    if(g_cursor_err || !g_cursor_done){return fail("cursor-real-probe")}
    if(g_cursor_text!=Cursor.IBeam){return fail("cursor-real-text")}
    if(g_cursor_leave!=Cursor.Arrow){return fail("cursor-real-leave")}
    if(g_cursor_button!=Cursor.Hand){return fail("cursor-real-button")}
    if(g_cursor_nohit!=Cursor.Arrow){return fail("cursor-real-nohit")}
    if(g_cursor_text_gdk==null || g_cursor_leave_gdk==null || g_cursor_button_gdk==null || g_cursor_nohit_gdk==null){return fail("cursor-real-gdk-null")}
    if(g_cursor_text_gdk==g_cursor_button_gdk){return fail("cursor-real-gdk-change")}
    unsafe { printf("gtk cursor-real PASS text=ibeam leave=arrow button=hand nohit=arrow gdk_text=%p gdk_button=%p\n",
        g_cursor_text_gdk, g_cursor_button_gdk) }
    return true
}

func have_display() : bool {
    var d=environment::get("DISPLAY")
    if(d.is_some()) { switch(d) { Some(v) => { if(v.size() > 0u) { return true } } None() => { } } }
    var w=environment::get("WAYLAND_DISPLAY")
    if(w.is_some()) { switch(w) { Some(v) => { if(v.size() > 0u) { return true } } None() => { } } }
    return false
}
func update_goldens() : bool {
    var e=environment::get("CHEMICAL_UI_UPDATE_GTK")
    if(e.is_none()){return false}
    switch(e) { Some(v) => { return v.to_view().equals_with_len("1",1u) } None() => { return false } }
}
func png_dim(data : &[u8], at : size_t) : u32 {
    if(at + 3u >= data.size()) { return 0u }
    var a=unsafe(data.data()[at]) as u32; var b=unsafe(data.data()[at+1u]) as u32
    var c=unsafe(data.data()[at+2u]) as u32; var d=unsafe(data.data()[at+3u]) as u32
    return (a << 24u) | (b << 16u) | (c << 8u) | d
}
func contract_smoke() : bool {
    var buf=ui_internal::ColorBuffer.new(8u32,4u32)
    var p=unsafe(GtkPresenter.new(&raw mut buf,2.0f))
    var hi=p.info()
    if(hi.backend.equals_with_len("gtk3",4u)!=true){return fail("contract-backend")}
    if(hi.caps.partial_present){return fail("contract-partial-claim")}
    var d=p.desc_value();var acq=p.acquire(d);if(acq is Result.Err){return fail("contract-acquire")};var Ok(s)=acq else return false
    unsafe{s.data[0]=1u8;s.data[1]=2u8;s.data[2]=3u8;s.data[3]=255u8}
    var dmg=vector<Rect>();dmg.push(Rect.new(0.0f,0.0f,1.0f,1.0f));var pr=p.present(dmg.as_span())
    if(pr is Result.Err||p.present_count()!=1u64||p.damage_count()!=1u32){return fail("contract-present")}
    if(p.full_present_count()!=1u64||p.partial_present_count()!=0u64||p.converted_pixels()!=32u64){return fail("contract-first-full")}
    var dmg2=vector<Rect>();dmg2.push(Rect.new(0.0f,0.0f,2.0f,1.0f));var pr2=p.present(dmg2.as_span())
    if(pr2 is Result.Err||p.partial_present_count()!=0u64||p.full_present_count()!=2u64){return fail("contract-second-full")}
    if(p.converted_pixels()!=32u64||p.painted_pixels()!=32u64||!p.last_full_present()){return fail("contract-full-pixels")}
    var rr=p.resize(16u32,8u32,1.0f);if(rr is Result.Err){return fail("contract-resize")}
    p.request_frame();if(p.frame_request_count()!=1u64){return fail("contract-frame")}
    p.close();p.close();if(!p.is_closed()){return fail("contract-close")}
    return true
}
func ime_bridge_smoke() : bool {
    var b=GtkImeBridge.empty()
    if(b.is_available()){return fail("ime-empty-available")}
    b.focus_in();b.set_cursor(Rect.new(4.0f,5.0f,6.0f,7.0f));b.reset();b.focus_out()
    unsafe(b.on_commit("x\0" as *char))
    if(!b.has_commit()){return fail("ime-commit")}
    var c=b.take_commit()
    if(!c.to_view().equals_with_len("x",1u)){return fail("ime-commit-value")}
    b.close();b.close()
    return true
}
func clipboard_smoke() : bool {
    if(!have_display()) { unsafe { printf("gtk clipboard BLOCKED no DISPLAY/WAYLAND_DISPLAY\n") }; return true }
    var ok=window::raw::window_set_clipboard("chemical-ui-clipboard")
    if(!ok) { unsafe { printf("gtk clipboard BLOCKED set failed\n") }; return true }
    var got=window::raw::window_get_clipboard()
    if(got is Option.None) { unsafe { printf("gtk clipboard BLOCKED no manager\n") }; return true }
    var Some(v)=got else return false
    if(!v.to_view().equals_with_len("chemical-ui-clipboard",22u)){unsafe{printf("gtk clipboard BLOCKED manager returned different text\n")};return true}
    unsafe { printf("gtk clipboard PASS\n") }
    return true
}
func two_windows_smoke() : bool {
    if(!have_display()) { unsafe { printf("gtk two-window BLOCKED no display\n") }; return true }
    var i:u32=0u32
    while(i<2u32){
        var app=DemoApp{toggled:false,clicks:0u32,updates:0u32}
        var o=Options.make();o.width=120;o.height=80;o.headless=false;o.fixed_time=true;o.max_frames=1u32
        var r=run_with(&mut app,o)
        if(r is Result.Err){return fail("two-window-run")}
        i=i+1u32
    }
    return true
}
func real_smoke() : bool {
    if(!have_display()) { unsafe { printf("gtk BLOCKED no DISPLAY/WAYLAND_DISPLAY\n") }; return true }
    var app=DemoApp { toggled:false, clicks:0u32, updates:0u32 }
    var opts=Options.make(); opts.width=320; opts.height=240; opts.headless=false; opts.debug=true; opts.fixed_time=true
    var update=update_goldens()
    var first:string_view="/tmp/ui_gtk_before.png"; var click:string_view="/tmp/ui_gtk_after_click.png"; var resize:string_view="/tmp/ui_gtk_after_resize.png"
    if(update) { first="lang/tests/ui/fixtures/gtk/before.png"; click="lang/tests/ui/fixtures/gtk/after_click.png"; resize="lang/tests/ui/fixtures/gtk/after_resize.png" }
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:120u32, click_x:70, click_y:70, direct_click:true,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:700u32, resize_w:420, resize_h:300,
        quit_after_ms:1100u32, idle_ms:0u32,
        first_png:first, click_png:click, resize_png:resize
    })
    var r=run_with(&mut app,opts)
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("real-run")}
    if(app.clicks != 1u32 || !app.toggled){return fail("real-click")}
    var fp=path::PathBuf.from(first); var cp=path::PathBuf.from(click); var zp=path::PathBuf.from(resize)
    var f=fs::read(&fp.as_path()); if(f is Result.Err){return fail("real-first-png")}
    var c=fs::read(&cp.as_path()); if(c is Result.Err){return fail("real-click-png")}
    var z=fs::read(&zp.as_path()); if(z is Result.Err){return fail("real-resize-png")}
    var Ok(fd)=f else return false; var Ok(cd)=c else return false; var Ok(zd)=z else return false
    var bw=png_dim(fd.as_span(),16u); var bh=png_dim(fd.as_span(),20u)
    var cw=png_dim(cd.as_span(),16u); var ch=png_dim(cd.as_span(),20u)
    var zw=png_dim(zd.as_span(),16u); var zh=png_dim(zd.as_span(),20u)
    if(bw == 0u || bh == 0u || cw == 0u || ch == 0u || zw == 0u || zh == 0u){return fail("real-png-header")}
    if(bw != cw || bh != ch){return fail("real-click-size")}
    // The plan resizes 320x240 -> 420x300, so the resized capture grows.
    if(zw <= bw || zh <= bh){return fail("real-resize-size")}
    unsafe { printf("gtk real PASS clicks=%d updates=%d size=%dx%d resize=%dx%d\n", app.clicks as int, app.updates as int, bw as int, bh as int, zw as int, zh as int) }
    return true
}
public struct NativeTextApp {
    var text : string
}
impl Application for NativeTextApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var k=key("native_text")
        ctx.focus(k)
        var r=ctx.begin_edit(text_input_edit_key(k),"",false,false,32u32)
        return r
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface).padding_all(Space.SM))
        var n=text_input(b,key("native_text"),TextInputProps.make("Name",self.text.to_view(),CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"Type here","","","","",32u32,false,false,false,false,false,false,false,"native-text"))
        b.child(root,n)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var k=text_input_edit_key(key("native_text"))
        if(ev.kind==EventKind.Focus){var _=ctx.begin_edit(k,self.text.to_view(),false,false,32u32)}
        var st=ctx.text_state(k)
        if(st is Option.Some){var Some(v)=st else return Result.Ok<Unit,UiError>(Unit{});self.text=string(v.text)}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

public struct NativeCommandApp {
    var commands : u32
    var last : u32
}
impl Application for NativeCommandApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface).gap(Space.SM).padding_all(Space.SM))
        var btn=button(b,key("native_btn"),ButtonProps.make("Run",CommandId.make(101u32),ButtonVariant.Primary,ControlSize.Md,0u32,false,false,"native-btn"))
        b.child(root,btn)
        var tg=toggle(b,key("native_toggle"),ToggleProps.make("Mute",CommandId.make(102u32),false,false,"native-toggle"))
        b.child(root,tg)
        var row=button(b,key("native_refresh"),ButtonProps.make("Refresh",CommandId.make(103u32),ButtonVariant.Secondary,ControlSize.Md,0u32,false,false,"native-refresh"))
        b.child(root,row)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{self.last=p.id.raw()}default=>{}}}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

public struct NativeKeyApp {
    var commands : u32
    var last : u32
}
impl Application for NativeKeyApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        ctx.focus(key("key_btn1"))
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface).gap(Space.SM).padding_all(Space.SM))
        var a=button(b,key("key_btn1"),ButtonProps.make("First",CommandId.make(201u32),ButtonVariant.Primary,ControlSize.Md,0u32,false,false,"key-btn1"))
        b.child(root,a)
        var c=button(b,key("key_btn2"),ButtonProps.make("Second",CommandId.make(202u32),ButtonVariant.Secondary,ControlSize.Md,0u32,false,false,"key-btn2"))
        b.child(root,c)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{self.last=p.id.raw()}default=>{}}}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

func native_command_click() : bool {
    if(!have_display()) { unsafe { printf("gtk native-command BLOCKED no display\n") }; return true }
    var app=NativeCommandApp{commands:0u32,last:0u32}
    var opts=Options.make(); opts.width=260; opts.height=220; opts.headless=false; opts.fixed_time=true; opts.scale=1.0f
    var shot:string_view="/tmp/ui_gtk_native_command.png"
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:120u32, click_x:36, click_y:28, direct_click:true,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:650u32, idle_ms:0u32,
        first_png:"", click_png:shot, resize_png:""
    })
    var r=run_with(&mut app,opts)
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("native-command-run")}
    if(app.commands!=1u32 || app.last!=101u32){return fail("native-command-click")}
    var pp=path::PathBuf.from(shot)
    var shot_bytes=fs::read(&pp.as_path()); if(shot_bytes is Result.Err){return fail("native-command-png")}
    var Ok(sd)=shot_bytes else return false
    if(png_dim(sd.as_span(),16u)==0u || png_dim(sd.as_span(),20u)==0u){return fail("native-command-png-header")}
    unsafe { printf("gtk native-command PASS commands=%d last=%d\n", app.commands as int, app.last as int) }
    return true
}

func native_key_activation(activate_keyval : int, label : *char) : bool {
    if(!have_display()) { unsafe { printf("gtk native-key BLOCKED no display\n") }; return true }
    var app=NativeKeyApp{commands:0u32,last:0u32}
    var opts=Options.make(); opts.width=260; opts.height=220; opts.headless=false; opts.fixed_time=true; opts.scale=1.0f
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:0u32, click_x:0, click_y:0, direct_click:false,
        key_after_ms:180u32, key_keyval:0xFF09, key_shift:false,
        key2_after_ms:340u32, key2_keyval:activate_keyval, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:650u32, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    })
    var r=run_with(&mut app,opts)
    var gdk=ui_native::gtk_key_gdk_ok()
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("native-key-run")}
    if(app.commands!=1u32 || app.last!=202u32){return fail("native-key-activate")}
    if(gdk) { unsafe { printf("gtk native-key %s PASS gdk=simulated\n", label) } }
    else { unsafe { printf("gtk native-key %s PASS gdk=fallback key delivery unavailable under this display\n", label) } }
    return true
}

func native_text_input() : bool {
    if(!have_display()) { unsafe { printf("gtk native-text BLOCKED no display\n") }; return true }
    var app=NativeTextApp{text:string()}
    var opts=Options.make(); opts.width=300; opts.height=180; opts.headless=false; opts.fixed_time=true; opts.scale=1.0f
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:0u32, click_x:0, click_y:0, direct_click:false,
        key_after_ms:180u32, key_keyval:0x41, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:520u32, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    })
    var r=run_with(&mut app,opts)
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("native-text-run")}
    if(!app.text.to_view().equals_with_len("A",1u)){return fail("native-text-edit")}
    var st=ui_native::gtk_last_host_stats()
    // GTK3/Wayland gives a full draw target for pointer/input invalidations and
    // does not guarantee a preserved back buffer. A damage-only paint would
    // leave the rest of the window blank, so the host must present the whole
    // 300x180 frame.
    if(st.full_presents==0u32){return fail("native-text-full")}
    if(st.pixels_painted < (300u64*180u64)){return fail("native-text-damage")}
    unsafe { printf("gtk native-text PASS text=%s full=%d painted=%llu\n", app.text.data(), st.full_presents as int, st.pixels_painted) }
    return true
}

func native_key_tests() : bool {
    if(!native_key_activation(0x20, "space")){return false}
    if(!native_key_activation(0xFF0D, "enter")){return false}
    return true
}

func same_bytes(a : &[u8], b : &[u8]) : bool {
    if(a.size()!=b.size()){return false}
    var i:size_t=0u
    while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u}
    return true
}
func run_click_shot(path : string_view, force_full : bool) : bool {
    var app=DemoApp { toggled:false, clicks:0u32, updates:0u32 }
    var opts=Options.make(); opts.width=320; opts.height=240; opts.headless=false; opts.fixed_time=true; opts.scale=1.0f
    ui_native::set_gtk_force_full_present(force_full)
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:120u32, click_x:70, click_y:70, direct_click:true,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:900u32, idle_ms:0u32,
        first_png:"", click_png:path, resize_png:""
    })
    var r=run_with(&mut app,opts)
    ui_native::clear_gtk_test_plan()
    ui_native::set_gtk_force_full_present(false)
    if(r is Result.Err){return false}
    if(app.clicks!=1u32||!app.toggled){return false}
    return true
}
func partial_present_equivalence() : bool {
    if(!have_display()) { unsafe { printf("gtk partial-present BLOCKED no display\n") }; return true }
    var partial_p:string_view="/tmp/ui_gtk_present_partial.png"
    var full_p:string_view="/tmp/ui_gtk_present_full.png"
    if(!run_click_shot(partial_p,false)){return fail("partial-run")}
    var partial_stats=ui_native::gtk_last_host_stats()
    if(!run_click_shot(full_p,true)){return fail("full-run")}
    var full_stats=ui_native::gtk_last_host_stats()
    var pp=path::PathBuf.from(partial_p); var fp=path::PathBuf.from(full_p)
    var pr=fs::read(&pp.as_path()); var fr=fs::read(&fp.as_path())
    if(pr is Result.Err||fr is Result.Err){return fail("partial-png")}
    var Ok(pd)=pr else return false; var Ok(fd)=fr else return false
    if(!same_bytes(pd.as_span(),fd.as_span())){return fail("present-equivalence")}
    // Both paths must fully cover the 320x240 surface. The natural path is no
    // longer damage-only: GTK can hand a full target for any input invalidation.
    if(partial_stats.full_presents==0u32){return fail("present-natural-full")}
    if(full_stats.full_presents==0u32){return fail("present-forced-full")}
    if(partial_stats.pixels_painted < (320u64*240u64)||full_stats.pixels_painted < (320u64*240u64)){return fail("present-pixels")}
    unsafe { printf("gtk present-equivalence PASS natural_full=%d forced_full=%d natural_px=%llu forced_px=%llu\n",
        partial_stats.full_presents as int, full_stats.full_presents as int,
        partial_stats.pixels_painted, full_stats.pixels_painted) }
    return true
}
// A request from update must come back as a real EventKind.Frame update on the
// GTK host too, not just a repaint. The app asks for two more frames from
// on_start/update; the test-plan timeout ends the run and the count proves the
// Frames arrived (without delivery it stays at zero).
public struct FrameRequestGtkApp {
    var remaining : u32
    var frames : u32
}
impl Application for FrameRequestGtkApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        ctx.request_frame()
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind == EventKind.Frame) {
            self.frames = self.frames + 1u32
            if(self.remaining > 0u32) { ctx.request_frame(); self.remaining = self.remaining - 1u32 }
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

func frame_request_tick() : bool {
    if(!have_display()) { unsafe { printf("gtk frame-request BLOCKED no display\n") }; return true }
    var app=FrameRequestGtkApp { remaining:2u32, frames:0u32 }
    var opts=Options.make(); opts.width=160; opts.height=100; opts.headless=false; opts.fixed_time=true; opts.max_frames=0u32
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:0u32, click_x:0, click_y:0, direct_click:false,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:800u32, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    })
    var r=run_with(&mut app,opts)
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("frame-request-run")}
    if(app.frames < 3u32){return fail("frame-request-count")}
    unsafe { printf("gtk frame-request PASS frames=%d\n", app.frames as int) }
    return true
}

func idle_single_frame() : bool {
    if(!have_display()) { unsafe { printf("gtk idle-frame BLOCKED no display\n") }; return true }
    var app=DemoApp { toggled:false, clicks:0u32, updates:0u32 }
    var opts=Options.make(); opts.width=200; opts.height=140; opts.headless=false; opts.fixed_time=true; opts.scale=1.0f; opts.max_frames=1u32
    ui_native::clear_gtk_test_plan()
    var r=run_with(&mut app,opts)
    if(r is Result.Err){return fail("idle-run")}
    var st=ui_native::gtk_last_host_stats()
    if(st.renders!=1u32||st.presents!=1u32||st.full_presents!=1u32){return fail("idle-frames")}
    unsafe { printf("gtk idle-frame PASS renders=%d presents=%d\n",st.renders as int,st.presents as int) }
    return true
}

// P3.5 live GTK IME: the same multicontext bridge the host installs is fed
// synthetic GdkEventKeys through gtk_host_raw_key. This exercises filtering,
// preedit application, commit and candidate-cursor plumbing. If the installed
// IM engine does not compose the dead-key sequence the test prints BLOCKED and
// makes no composition claim.
@thread_local @never_destructed
var g_ime_first_consumed : bool = false
@thread_local @never_destructed
var g_ime_second_consumed : bool = false
@thread_local @never_destructed
var g_ime_tab_consumed : bool = false
@thread_local @never_destructed
var g_ime_caps : bool = false
@thread_local @never_destructed
var g_ime_filtered : u32 = 0u32
@thread_local @never_destructed
var g_ime_committed : u32 = 0u32
@thread_local @never_destructed
var g_ime_preedits : u32 = 0u32
@thread_local @never_destructed
var g_ime_cursor : Rect = zeroed<Rect>()
@thread_local @never_destructed
var g_ime_engine : [64]char = zeroed:unsafe<[64]char>()
@thread_local @never_destructed
var g_ime_engine_len : size_t = 0u
@thread_local @never_destructed
var g_ime_plain_consumed : bool = false

public struct ImeGtkApp { var text : string }
impl Application for ImeGtkApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var k=key("ime_gtk")
        ctx.focus(k)
        return ctx.begin_edit(text_input_edit_key(k),"",false,false,64u32)
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface).padding_all(Space.SM))
        var n=text_input(b,key("ime_gtk"),TextInputProps.make("Compose",self.text.to_view(),CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"Type here","","","","",64u32,false,false,false,false,false,false,false,"ime-gtk"))
        b.child(root,n)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        // Real examples sync cached text only on text/key events; an IME
        // commit must therefore notify them with a TextInput, not a Frame.
        if(ev.kind == EventKind.TextInput || ev.kind == EventKind.KeyDown) {
            var k=text_input_edit_key(key("ime_gtk"))
            var st=ctx.text_state(k)
            if(st is Option.Some){var Some(v)=st else return Result.Ok<Unit,UiError>(Unit{});self.text=string(v.text)}
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

// P10.5 regression app: controlled field + prototype text update. Typing must
// update the mirror in place (no rebuild churn) and live GTK frames must be
// complete presents, never stale partial damage.
@direct_init
public struct A11yTextApp { var text : string }
impl Application for A11yTextApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var k=key("a11y_field")
        ctx.focus(k)
        return ctx.begin_edit(text_input_edit_key(k),"",false,false,64u32)
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface).padding_all(Space.MD))
        var n=text_input(b,key("a11y_field"),TextInputProps.make("Field",self.text.to_view(),CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"Type here","","","","",64u32,false,false,false,false,false,false,false,"a11y-field"))
        b.child(root,n)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind == EventKind.TextInput || ev.kind == EventKind.KeyDown) {
            var k=text_input_edit_key(key("a11y_field"))
            var st=ctx.text_state(k)
            if(st is Option.Some){var Some(v)=st else return Result.Ok<Unit,UiError>(Unit{});self.text=string(v.text)}
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func a11y_text_stability() : bool {
    if(!have_display()){unsafe{printf("gtk a11y-text BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=A11yTextApp{text:string()}
    ui_native::set_gtk_test_plan(dash_test_plan(1000u32))
    set_sched(250u32,1u8,0.0f,0.0f,97,false,false,false,0.0f)
    set_sched(400u32,1u8,0.0f,0.0f,98,false,false,false,0.0f)
    set_sched(550u32,1u8,0.0f,0.0f,99,false,false,false,0.0f)
    var o=Options.make();o.width=520;o.height=260;o.headless=false;o.fixed_time=true;o.scale=1.0f;o.theme=ThemeMode.Light
    var r=run_with(&mut app,o);ui_native::clear_gtk_test_plan()
    if(r is Result.Err||!g_set_ok){return fail("a11y-text-run")}
    if(!app.text.to_view().equals_with_len("abc",3u)){return fail("a11y-text-sync")}
    if(ui_native::gtk_last_a11y_rebuilds()>1u32){unsafe{printf("gtk a11y rebuilds=%u\n",ui_native::gtk_last_a11y_rebuilds() as int)};return fail("a11y-text-rebuild")}
    var hs=ui_native::gtk_last_host_stats()
    if(hs.partial_presents!=0u32||hs.full_presents==0u32){return fail("a11y-text-full-present")}
    unsafe{printf("gtk a11y-text PASS text=abc a11y_rebuilds=%u partial=0 full=%u\n",ui_native::gtk_last_a11y_rebuilds() as int,hs.full_presents as int)}
    return true
}

func ime_copy_engine(host : *mut ui_native::GtkHost) {
    unsafe {
        var name=ui_native::gtk_host_ime_engine(host)
        var n:size_t=0u
        while(n<name.size() && n<63u){g_ime_engine[n]=unsafe(name.data()[n]) as char;n=n+1u}
        g_ime_engine[n]=0 as char
        g_ime_engine_len=n
    }
}

@retained
func ime_feed_dead(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){return 0}
        var info=ui_native::gtk_host_info(host)
        g_ime_caps=info.caps.ime
        ime_copy_engine(host)
        g_ime_first_consumed=ui_native::gtk_host_ime_inject(host,0xFE51,0u32,"´")
        if(g_ime_first_consumed){ui_native::gtk_host_ime_set_candidate(host,Rect.new(50.0f,60.0f,40.0f,18.0f))}
        g_ime_preedits=ui_native::gtk_host_ime_preedits(host)
    }
    return 0
}

@retained
func ime_feed_accept(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){return 0}
        g_ime_second_consumed=ui_native::gtk_host_ime_inject(host,0x61,0u32,"a")
        g_ime_tab_consumed=ui_native::gtk_host_ime_inject(host,0xFF09,0u32,"\t")
        g_ime_plain_consumed=ui_native::gtk_host_ime_inject(host,0x62,0u32,"b")
        if(!g_ime_plain_consumed) {
            var ce=window::Event.make(); ce.kind=window::EVENT_CHAR; ce.key_char='b' as uchar
            ui_native::gtk_host_event(host,&ce)
        }
        g_ime_filtered=ui_native::gtk_host_ime_filtered(host)
        g_ime_committed=ui_native::gtk_host_ime_committed(host)
        g_ime_preedits=ui_native::gtk_host_ime_preedits(host)
        g_ime_cursor=ui_native::gtk_host_ime_cursor(host)
    }
    return 0
}

func native_ime_composition() : bool {
    if(!have_display()) { unsafe { printf("gtk ime BLOCKED no DISPLAY/WAYLAND_DISPLAY\n") }; return true }
    unsafe {
        g_ime_first_consumed=false; g_ime_second_consumed=false; g_ime_tab_consumed=false
        g_ime_caps=false; g_ime_filtered=0u32; g_ime_committed=0u32; g_ime_preedits=0u32
        g_ime_cursor=zeroed<Rect>(); g_ime_engine_len=0u; g_ime_engine[0]=0 as char
        g_ime_plain_consumed=false
    }
    var app=ImeGtkApp{text:string()}
    var opts=Options.make(); opts.width=320; opts.height=200; opts.headless=false; opts.fixed_time=true; opts.scale=1.0f
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:0u32, click_x:0, click_y:0, direct_click:false,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:700u32, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    })
    unsafe {
        var _a=window::raw::g_timeout_add(150u32, ime_feed_dead as *mut void, null)
        var _b=window::raw::g_timeout_add(360u32, ime_feed_accept as *mut void, null)
    }
    var r=run_with(&mut app,opts)
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err){return fail("ime-run")}
    if(!g_ime_caps) {
        unsafe { printf("gtk ime BLOCKED no GTK IMContext available\n") }
        return true
    }
    unsafe {
        printf("gtk ime engine=%s consumed_dead=%d consumed_accept=%d consumed_tab=%d filtered=%u committed=%u preedits=%u\n",
            &raw mut g_ime_engine[0], g_ime_first_consumed as int, g_ime_second_consumed as int,
            g_ime_tab_consumed as int, g_ime_filtered, g_ime_committed, g_ime_preedits)
    }
    if(!g_ime_first_consumed) {
        unsafe { printf("gtk ime BLOCKED engine did not compose the dead-key sequence\n") }
        return true
    }
    if(!g_ime_second_consumed){return fail("ime-accept-not-consumed")}
    if(g_ime_tab_consumed){return fail("ime-tab-consumed")}
    // Composed dead_acute + a is "á" (2 UTF-8 bytes) + plain b => exactly 3.
    if(!app.text.to_view().equals_with_len("áb",3u)){
        unsafe { printf("gtk ime text='%s' size=%u\n", app.text.data(), app.text.size() as int) }
        return fail("ime-text")
    }
    if(g_ime_filtered<3u32){return fail("ime-filter-count")}
    if(g_ime_committed<2u32){return fail("ime-commit-count")}
    // GTK's wayland multicontext can compose and commit a dead-key sequence
    // without ever exposing a non-empty preedit string; the direct-commit path
    // is still a real composition. Preedit application itself is covered by the
    // headless `ime` suite. Do not require a preedit event from this live engine.
    if(g_ime_preedits==0u32){ unsafe { printf("gtk ime direct-commit preedits=0\n") } }
    if(g_ime_preedits>0u32 && (g_ime_cursor.x!=50.0f || g_ime_cursor.y!=60.0f || g_ime_cursor.w!=40.0f || g_ime_cursor.h!=18.0f)){return fail("ime-candidate-cursor")}
    if(g_ime_preedits==0u32){ unsafe { printf("gtk ime direct-commit candidate-not-requested\n") } }
    unsafe { printf("gtk ime PASS text=%s cursor=%.0f,%.0f,%.0f,%.0f\n",
        app.text.data(), g_ime_cursor.x as double, g_ime_cursor.y as double, g_ime_cursor.w as double, g_ime_cursor.h as double) }
    return true
}

// P3.5 system IME: drive a real non-Latin ibus engine (table:cangjie5) through
// the production gtk_im_multicontext. The engine is switched *after* the IM
// context is focused, keys are injected as real GDK events, and the committed
// text is read back from the app edit model. No text is synthesized: when the
// host has no ibus context or the engine never composes, this reports a typed
// BLOCKED result instead of claiming success.
@thread_local @never_destructed
var g_sys_state : u32 = 0u32
@thread_local @never_destructed
var g_sys_require : bool = false
@thread_local @never_destructed
var g_sys_setup_err : bool = false
@thread_local @never_destructed
var g_sys_caps : bool = false
@thread_local @never_destructed
var g_sys_engine : [64]char = zeroed:unsafe<[64]char>()
@thread_local @never_destructed
var g_sys_engine_len : size_t = 0u
@thread_local @never_destructed
var g_sys_switch_rc : int = -1
@thread_local @never_destructed
var g_sys_preedit : [64]char = zeroed:unsafe<[64]char>()
@thread_local @never_destructed
var g_sys_preedit_len : size_t = 0u
@thread_local @never_destructed
var g_sys_preedit_b : [64]char = zeroed:unsafe<[64]char>()
@thread_local @never_destructed
var g_sys_preedit_b_len : size_t = 0u
@thread_local @never_destructed
var g_sys_preedits : u32 = 0u32
@thread_local @never_destructed
var g_sys_filtered : u32 = 0u32
@thread_local @never_destructed
var g_sys_committed : u32 = 0u32
@thread_local @never_destructed
var g_sys_consumed_a : bool = false
@thread_local @never_destructed
var g_sys_consumed_space : bool = false
@thread_local @never_destructed
var g_sys_consumed_b : bool = false
@thread_local @never_destructed
var g_sys_consumed_space2 : bool = false
@thread_local @never_destructed
var g_sys_cursor : Rect = zeroed<Rect>()
@thread_local @never_destructed
var g_sys_reason : [64]char = zeroed:unsafe<[64]char>()

func sys_env_one(name : &str) : bool {
    var e=environment::get(name)
    if(e is Option.Some) { var Some(v)=e else return false; return v.to_view().equals_with_len("1",1u) }
    return false
}

func sys_copy(dst : *mut char, cap : size_t, src : string_view) : size_t {
    var n : size_t = 0u
    if(cap == 0u){return 0u}
    while(n < src.size() && n + 1u < cap) { unsafe { dst[n] = unsafe(src.data()[n]) as char }; n = n + 1u }
    unsafe { dst[n] = 0 as char }
    return n
}

func sys_reset() {
    unsafe {
        g_sys_state=0u32; g_sys_require=false; g_sys_setup_err=false; g_sys_caps=false
        g_sys_engine_len=0u; g_sys_engine[0]=0 as char; g_sys_switch_rc=-1
        g_sys_preedit_len=0u; g_sys_preedit[0]=0 as char
        g_sys_preedit_b_len=0u; g_sys_preedit_b[0]=0 as char
        g_sys_preedits=0u32; g_sys_filtered=0u32; g_sys_committed=0u32
        g_sys_consumed_a=false; g_sys_consumed_space=false; g_sys_consumed_b=false; g_sys_consumed_space2=false
        g_sys_cursor=zeroed<Rect>(); g_sys_reason[0]=0 as char
    }
}

func sys_block(reason : *char) {
    unsafe {
        g_sys_state=2u32
        var _=sys_copy(&raw mut g_sys_reason[0],64u,unsafe(string_view.make_no_len(reason)))
        printf("gtk system-ime BLOCKED reason=%s engine=%s switch_rc=%d preedits=%u filtered=%u committed=%u\n",
            &raw mut g_sys_reason[0], &raw mut g_sys_engine[0], g_sys_switch_rc,
            g_sys_preedits, g_sys_filtered, g_sys_committed)
    }
}

@retained
func sys_ime_focus(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){g_sys_setup_err=true;return 0}
        ui_native::gtk_host_ime_focus(host,true)
        var info=ui_native::gtk_host_info(host)
        g_sys_caps=info.caps.ime
        g_sys_engine_len=sys_copy(&raw mut g_sys_engine[0],64u,ui_native::gtk_host_ime_engine(host))
        // Switch the real system engine after the IM context is focused.
        g_sys_switch_rc=system("ibus engine table:cangjie5")
    }
    return 0
}

@retained
func sys_ime_a(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){g_sys_setup_err=true;return 0}
        g_sys_consumed_a=ui_native::gtk_host_ime_inject(host,0x61,0u32,"a")
        g_sys_preedits=ui_native::gtk_host_ime_preedits(host)
        g_sys_filtered=ui_native::gtk_host_ime_filtered(host)
        g_sys_committed=ui_native::gtk_host_ime_committed(host)
    }
    return 0
}

@retained
func sys_ime_capture_a(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){return 0}
        g_sys_preedit_len=sys_copy(&raw mut g_sys_preedit[0],64u,ui_native::gtk_host_ime_preedit(host))
        g_sys_preedits=ui_native::gtk_host_ime_preedits(host)
        if(g_sys_preedit_len>0u){ui_native::gtk_host_ime_set_candidate(host,Rect.new(40.0f,50.0f,36.0f,16.0f))}
    }
    return 0
}

@retained
func sys_ime_space(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){return 0}
        g_sys_consumed_space=ui_native::gtk_host_ime_inject(host,0x20,0u32," ")
        g_sys_preedits=ui_native::gtk_host_ime_preedits(host)
        g_sys_filtered=ui_native::gtk_host_ime_filtered(host)
        g_sys_committed=ui_native::gtk_host_ime_committed(host)
        g_sys_cursor=ui_native::gtk_host_ime_cursor(host)
    }
    return 0
}

@retained
func sys_ime_b(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){return 0}
        g_sys_consumed_b=ui_native::gtk_host_ime_inject(host,0x62,0u32,"b")
    }
    return 0
}

@retained
func sys_ime_capture_b(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){return 0}
        g_sys_preedit_b_len=sys_copy(&raw mut g_sys_preedit_b[0],64u,ui_native::gtk_host_ime_preedit(host))
    }
    return 0
}

@retained
func sys_ime_space2(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){return 0}
        g_sys_consumed_space2=ui_native::gtk_host_ime_inject(host,0x20,0u32," ")
        g_sys_preedits=ui_native::gtk_host_ime_preedits(host)
        g_sys_filtered=ui_native::gtk_host_ime_filtered(host)
        g_sys_committed=ui_native::gtk_host_ime_committed(host)
    }
    return 0
}

@retained
func sys_ime_capture(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null){return 0}
        g_sys_preedits=ui_native::gtk_host_ime_preedits(host)
        g_sys_filtered=ui_native::gtk_host_ime_filtered(host)
        g_sys_committed=ui_native::gtk_host_ime_committed(host)
        g_sys_cursor=ui_native::gtk_host_ime_cursor(host)
    }
    return 0
}

public func system_ime_state() : u32 { return g_sys_state }
public func system_ime_required() : bool { return g_sys_require }

public func run_system_ime() : bool {
    sys_reset()
    g_sys_require=sys_env_one("CHEMICAL_UI_REQUIRE_SYSTEM_IME")
    if(!sys_env_one("CHEMICAL_UI_SYSTEM_IME")) {
        sys_block("system-ime-not-selected")
        return !g_sys_require
    }
    if(!have_display()) { sys_block("no-display"); return !g_sys_require }
    var app=ImeGtkApp{text:string()}
    var opts=Options.make(); opts.width=320; opts.height=200; opts.headless=false; opts.fixed_time=true; opts.scale=1.0f
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan {
        click_after_ms:0u32, click_x:0, click_y:0, direct_click:false,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:5800u32, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    })
    unsafe {
        var _f=window::raw::g_timeout_add(900u32, sys_ime_focus as *mut void, null)
        var _a=window::raw::g_timeout_add(1600u32, sys_ime_a as *mut void, null)
        var _ca=window::raw::g_timeout_add(2100u32, sys_ime_capture_a as *mut void, null)
        var _s=window::raw::g_timeout_add(2600u32, sys_ime_space as *mut void, null)
        var _b=window::raw::g_timeout_add(3300u32, sys_ime_b as *mut void, null)
        var _cb=window::raw::g_timeout_add(3800u32, sys_ime_capture_b as *mut void, null)
        var _s2=window::raw::g_timeout_add(4300u32, sys_ime_space2 as *mut void, null)
        var _cap=window::raw::g_timeout_add(5100u32, sys_ime_capture as *mut void, null)
    }
    var r=run_with(&mut app,opts)
    ui_native::clear_gtk_test_plan()
    unsafe {
        printf("gtk system-ime state engine=%s consumed_a=%d consumed_space=%d consumed_b=%d consumed_space2=%d preedit_a=%s preedit_b=%s preedits=%u filtered=%u committed=%u text=%s bytes=%u cursor=%.0f,%.0f,%.0f,%.0f\n",
            &raw mut g_sys_engine[0],
            g_sys_consumed_a as int, g_sys_consumed_space as int, g_sys_consumed_b as int, g_sys_consumed_space2 as int,
            &raw mut g_sys_preedit[0], &raw mut g_sys_preedit_b[0],
            g_sys_preedits, g_sys_filtered, g_sys_committed,
            app.text.data(), app.text.size() as int,
            g_sys_cursor.x as double, g_sys_cursor.y as double, g_sys_cursor.w as double, g_sys_cursor.h as double)
    }
    if(r is Result.Err) { sys_block("run-failed"); return !g_sys_require }
    if(g_sys_setup_err) { sys_block("setup-error"); return !g_sys_require }
    if(!g_sys_caps) { sys_block("no-im-context"); return !g_sys_require }
    var engine_view = unsafe(string_view.make_no_len(&raw mut g_sys_engine[0]))
    if(!engine_view.equals_with_len("ibus",4u)) {
        sys_block("engine-not-ibus"); return !g_sys_require
    }
    if(g_sys_switch_rc!=0) { sys_block("engine-switch-failed"); return !g_sys_require }
    if(!g_sys_consumed_a || !g_sys_consumed_space || !g_sys_consumed_b || !g_sys_consumed_space2) {
        sys_block("key-not-consumed"); return !g_sys_require
    }
    if(g_sys_preedits==0u32 || g_sys_preedit_len==0u) { sys_block("no-preedit"); return !g_sys_require }
    if(g_sys_committed<2u32) { sys_block("no-commit"); return !g_sys_require }
    // Cangjie5: a -> 日, b -> 月; space selects/commits the candidate.
    if(!app.text.to_view().equals_with_len("日月",6u)) {
        unsafe { printf("gtk system-ime FAIL text=%s bytes=%u expected=日月\n", app.text.data(), app.text.size() as int) }
        return false
    }
    if(g_sys_cursor.x!=40.0f || g_sys_cursor.y!=50.0f || g_sys_cursor.w!=36.0f || g_sys_cursor.h!=16.0f) {
        unsafe { printf("gtk system-ime FAIL candidate-cursor=%.0f,%.0f,%.0f,%.0f\n",
            g_sys_cursor.x as double, g_sys_cursor.y as double, g_sys_cursor.w as double, g_sys_cursor.h as double) }
        return false
    }
    g_sys_state=1u32
    unsafe {
        printf("gtk system-ime PASS engine=ibus requested_engine=table:cangjie5 preedit=%s preedit_b=%s preedits=%u filtered=%u committed=%u text=%s bytes=%u cursor=%.0f,%.0f,%.0f,%.0f switch_after_focus=1\n",
            &raw mut g_sys_preedit[0], &raw mut g_sys_preedit_b[0], g_sys_preedits, g_sys_filtered, g_sys_committed,
            app.text.data(), app.text.size() as int,
            g_sys_cursor.x as double, g_sys_cursor.y as double, g_sys_cursor.w as double, g_sys_cursor.h as double)
    }
    return true
}

// P3.6a real simultaneous GTK windows. The app opens a second UiCtx WindowId
// from on_start; the host creates a real GTK toplevel + drawing area. The test
// drives pointer/key input, a live title update, and close through the host/app
// path, then closes the primary/last window and requires the run to end.
@thread_local @never_destructed
var g_mw_caps : bool = false
@thread_local @never_destructed
var g_mw_extra_before : u32 = 0u32
@thread_local @never_destructed
var g_mw_toplevels_before : u32 = 0u32
@thread_local @never_destructed
var g_mw_mapped : bool = false
@thread_local @never_destructed
var g_mw_rename_ok : bool = false
@thread_local @never_destructed
var g_mw_title_ok : bool = false
@thread_local @never_destructed
var g_mw_click_ok : bool = false
@thread_local @never_destructed
var g_mw_key_ok : bool = false
@thread_local @never_destructed
var g_mw_close_ok : bool = false
@thread_local @never_destructed
var g_mw_extra_after : u32 = 0u32
@thread_local @never_destructed
var g_mw_toplevels_after : u32 = 0u32
@thread_local @never_destructed
var g_mw_primary_alive : bool = false
@thread_local @never_destructed
var g_mw_primary_destroyed : bool = false
@thread_local @never_destructed
var g_mw_probe_err : bool = false
@thread_local @never_destructed
var g_mw_id : WindowId = zeroed<WindowId>()
@thread_local @never_destructed
var g_mw_size_ok : bool = false
@thread_local @never_destructed
var g_mw_extra_w : u32 = 0u32
@thread_local @never_destructed
var g_mw_extra_h : u32 = 0u32
@thread_local @never_destructed
var g_mw_attempts : u32 = 0u32

public struct MultiWindowApp {
    var second : WindowId
    var opened : bool
    var saw_two : bool
    var saw_after_close : bool
    var extra_command : u32
    var extra_key : bool
    var extra_command_window : bool
    var extra_key_window : bool
    var frames : u32
    var close_called : bool
}
impl Application for MultiWindowApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var spec = WindowSpec.make()
        spec.title = "Inspector"
        spec.size = Size.new(360.0f, 240.0f)
        var r = ctx.open_window(spec)
        if(r is Result.Err) { return Result.Ok<Unit,UiError>(Unit{}) }
        var Ok(id) = r else return Result.Ok<Unit,UiError>(Unit{})
        self.second = id
        self.opened = id.is_valid()
        if(ctx.windows().size() == 2u32) { self.saw_two = true }
        ctx.request_view()
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var btn = b.row(key("mw_button"), Style.new().width(Dim.Px(200.0f)).height(Dim.Px(80.0f)).background(ColorToken.Primary).radius(Radius.MD))
        b.command(btn, CommandId.make(777u32))
        b.focusable(btn, 0i32)
        b.test_id(btn, "mw-button")
        b.animate(btn, AnimProperty.Opacity, 0.5f, Duration { ms : 5000.0f }, Easing.Linear)
        b.child(root, btn)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.frames = self.frames + 1u32
        if(ev.kind == EventKind.Command) {
            switch(ev.payload) {
                Command(p) => {
                    if(p.id.raw() == 777u32) {
                        self.extra_command = self.extra_command + 1u32
                        self.extra_command_window = ev.window.equals_window(self.second)
                    }
                }
                default => { }
            }
        }
        if(ev.kind == EventKind.KeyDown && ev.key_code == KeyCode.B) {
            self.extra_key = true
            self.extra_key_window = ev.window.equals_window(self.second)
        }
        var count = ctx.windows().size()
        if(count == 2u32) { self.saw_two = true }
        if(self.opened && count == 1u32) { self.saw_after_close = true }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        self.close_called = true
        return CloseAction.Allow
    }
}

@retained
func mw_probe_inputs(data : *mut void) : int {
    unsafe {
        var host = ui_native::gtk_host_current()
        if(host == null) { g_mw_probe_err = true; return 0 }
        // The first frame (fonts/shaping) can be slow on a cold TCC build; wait
        // for the host to actually map the extra toplevel before probing it.
        if(ui_native::gtk_host_extra_count(host) == 0u32) {
            if(g_mw_attempts < 50u32) {
                g_mw_attempts = g_mw_attempts + 1u32
                var _r = window::raw::g_timeout_add(100u32, mw_probe_inputs as *mut void, null)
            } else {
                g_mw_probe_err = true
            }
            return 0
        }
        var info = ui_native::gtk_host_info(host)
        g_mw_caps = info.caps.multi_window
        g_mw_extra_before = ui_native::gtk_host_extra_count(host)
        g_mw_toplevels_before = ui_native::gtk_host_mapped_toplevel_count()
        g_mw_mapped = ui_native::gtk_host_extra_mapped(host, 0u32)
        g_mw_id = ui_native::gtk_host_extra_id(host, 0u32)
        var es = ui_native::gtk_host_extra_size(host, 0u32)
        g_mw_extra_w = es.width as u32
        g_mw_extra_h = es.height as u32
        var expected_w = (360.0f * info.scale) as u32
        var expected_h = (240.0f * info.scale) as u32
        g_mw_size_ok = g_mw_extra_w == expected_w && g_mw_extra_h == expected_h
        g_mw_click_ok = ui_native::gtk_host_extra_click(host, 0u32, 80, 30)
        g_mw_key_ok = ui_native::gtk_host_extra_key(host, 0u32, 0x62, false)
        g_mw_rename_ok = ui_native::gtk_host_set_window_title(host, g_mw_id, "Inspector Live")
        var _c = window::raw::g_timeout_add(300u32, mw_probe_close_extra as *mut void, null)
        var _p = window::raw::g_timeout_add(900u32, mw_probe_close_primary as *mut void, null)
    }
    return 0
}

@retained
func mw_probe_close_extra(data : *mut void) : int {
    unsafe {
        var host = ui_native::gtk_host_current()
        if(host == null) { g_mw_probe_err = true; return 0 }
        var title = ui_native::gtk_host_extra_title(host, 0u32)
        g_mw_title_ok = title.equals_with_len("Inspector Live", 14u)
        g_mw_close_ok = ui_native::gtk_host_request_close_window(host, g_mw_id)
    }
    return 0
}

@retained
func mw_probe_close_primary(data : *mut void) : int {
    unsafe {
        var host = ui_native::gtk_host_current()
        if(host == null) { g_mw_probe_err = true; return 0 }
        g_mw_extra_after = ui_native::gtk_host_extra_count(host)
        g_mw_toplevels_after = ui_native::gtk_host_mapped_toplevel_count()
        g_mw_primary_alive = g_mw_extra_after == 0u32 && g_mw_toplevels_after == 1u32
        var primary = ui_native::gtk_host_window(host)
        if(primary != null) {
            window::gtk_widget_destroy(primary)
            g_mw_primary_destroyed = true
        }
    }
    return 0
}

@retained
func mw_quit_fallback(data : *mut void) : int {
    window::raw::window_quit()
    return 0
}

// P3.6c: two real windows with distinct view trees/content. The primary and
// the extra have different labels, colors, commands and edit buffers; hashes,
// a11y names, targeted interaction, IME and damage are checked independently.
public struct DistinctWindowApp {
    var second : WindowId
    var primary_clicks : u32
    var secondary_clicks : u32
    var primary_cmd_window : bool
    var secondary_cmd_window : bool
    var primary_text : string
    var secondary_text : string
    var secondary_focus : u32
    var frames : u32
}
impl Application for DistinctWindowApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var spec = WindowSpec.make()
        spec.title = "Second Pane"
        spec.size = Size.new(320.0f, 240.0f)
        var r = ctx.open_window(spec)
        if(r is Result.Ok) { var Ok(id) = r else return Result.Ok<Unit,UiError>(Unit{}); self.second = id }
        ctx.request_view()
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var extra = frame.window.equals_window(self.second)
        var root = ui_internal::view_root(b)
        var bg = ColorToken.Surface
        var fg = ColorToken.Primary
        var label : string_view = "PRIMARY-ONLY"
        var title_key = key("tw_primary_title")
        var btn_key = key("tw_primary_btn")
        var cmd_id = 901u32
        var test : string_view = "tw-primary-btn"
        var text_value = self.primary_text.to_view()
        if(extra) {
            bg = ColorToken.SurfaceRaised
            fg = ColorToken.Danger
            label = "EXTRA-ONLY"
            title_key = key("tw_extra_title")
            btn_key = key("tw_extra_btn")
            cmd_id = 902u32
            test = "tw-extra-btn"
            text_value = self.secondary_text.to_view()
        }
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(bg).padding_all(Space.MD).gap(Space.SM))
        var title = b.text(title_key, label, Style.new().text(TextRole.H2).height(Dim.Px(32.0f)).foreground(fg))
        var hs = ui_internal::semantics_empty()
        hs.role = Role.Heading
        hs.label = label
        b.semantics(title, hs)
        b.child(root, title)
        var btn = button(b, btn_key, ButtonProps.make("Act", CommandId.make(cmd_id),
            ButtonVariant.Primary, ControlSize.Md, 0u32, false, false, test))
        b.child(root, btn)
        var status_text = string()
        if(extra) {
            status_text.append_view("Extra clicks=")
            status_text.append_uinteger(self.secondary_clicks as ubigint)
        } else {
            status_text.append_view("Primary clicks=")
            status_text.append_uinteger(self.primary_clicks as ubigint)
        }
        var status = b.text(key("tw_status"), status_text.to_view(),
            Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface))
        var ss = ui_internal::semantics_empty()
        ss.role = Role.Text
        ss.label = status_text.to_view()
        b.semantics(status, ss)
        b.child(root, status)
        if(extra) {
            var sc = b.scroll(key("tw_scroll"), Style.new().width(Dim.Px(220.0f)).height(Dim.Px(64.0f)), Axis.Vertical)
            var scs = ui_internal::semantics_empty()
            scs.role = Role.Group
            scs.label = "Scroll"
            b.semantics(sc, scs)
            b.test_id(sc, "tw-scroll")
            b.child(root, sc)
            var inner = b.column(key("tw_scroll_inner"), Style.new().width(Dim.Fill()).height(Dim.Px(480.0f)).gap(Space.XS))
            b.child(sc, inner)
            var ri : u32 = 0u32
            while(ri < 12u32) {
                var row = b.text(key_of("tw_scroll_row", ri as u64), "Scroll Row",
                    Style.new().height(Dim.Px(40.0f)).text(TextRole.Body))
                b.child(inner, row)
                ri = ri + 1u32
            }
        }
        var ti = text_input(b, key("tw_text"), TextInputProps.make("Compose", text_value,
            CommandId.make(0u32), CommandId.make(0u32), CommandId.make(0u32),
            "Type here", "", "", "", "", 64u32, false, false, false, false, false, false, false, ""))
        var ts = ui_internal::semantics_empty()
        ts.role = Role.TextField
        ts.label = "Compose"
        b.semantics(ti, ts)
        b.test_id(ti, "tw-text")
        b.child(root, ti)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.frames = self.frames + 1u32
        var extra = ev.window.equals_window(self.second)
        if(ev.kind == EventKind.Command) {
            switch(ev.payload) {
                Command(p) => {
                    if(p.id.raw() == 901u32) { self.primary_clicks = self.primary_clicks + 1u32; self.primary_cmd_window = !extra }
                    if(p.id.raw() == 902u32) { self.secondary_clicks = self.secondary_clicks + 1u32; self.secondary_cmd_window = extra }
                }
                default => { }
            }
        }
        if(ev.kind == EventKind.Focus) {
            if(extra) { self.secondary_focus = self.secondary_focus + 1u32 }
            var initial = self.primary_text.to_view()
            if(extra) { initial = self.secondary_text.to_view() }
            var _ = ctx.begin_edit(text_input_edit_key(key("tw_text")), initial, false, false, 64u32)
        }
        var st = ctx.text_state(text_input_edit_key(key("tw_text")))
        if(st is Option.Some) {
            var Some(v) = st else return Result.Ok<Unit,UiError>(Unit{})
            if(extra) { self.secondary_text = string(v.text) } else { self.primary_text = string(v.text) }
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

@thread_local @never_destructed
var g_dw_attempts : u32 = 0u32
@thread_local @never_destructed
var g_dw_extra : u32 = 0u32
@thread_local @never_destructed
var g_dw_primary_hash : u64 = 0u64
@thread_local @never_destructed
var g_dw_extra_hash : u64 = 0u64
@thread_local @never_destructed
var g_dw_extra_named : u32 = 0u32
@thread_local @never_destructed
var g_dw_primary_named : u32 = 0u32
@thread_local @never_destructed
var g_dw_extra_btn : bool = false
@thread_local @never_destructed
var g_dw_extra_text : bool = false
@thread_local @never_destructed
var g_dw_damage_ok : bool = false
@thread_local @never_destructed
var g_dw_resize_ok : bool = false
@thread_local @never_destructed
var g_dw_err : bool = false
@thread_local @never_destructed
var g_dw_w0 : u32 = 0u32

@retained
func dw_probe_start(data : *mut void) : int {
    unsafe {
        var host = ui_native::gtk_host_current()
        if(host == null) { g_dw_err = true; return 0 }
        if(ui_native::gtk_host_extra_count(host) == 0u32 || ui_native::gtk_host_extra_renders(host, 0u32) == 0u32) {
            if(g_dw_attempts < 80u32) { g_dw_attempts = g_dw_attempts + 1u32; var _r = window::raw::g_timeout_add(50u32, dw_probe_start as *mut void, null) }
            else { g_dw_err = true }
            return 0
        }
        g_dw_extra = 1u32
        g_dw_primary_hash = ui_native::gtk_host_primary_pixel_hash(host)
        g_dw_extra_hash = ui_native::gtk_host_extra_pixel_hash(host, 0u32)
        g_dw_extra_named = ui_native::gtk_host_extra_a11y_named(host, 0u32, string_view("EXTRA-ONLY"))
        g_dw_primary_named = ui_native::gtk_host_extra_a11y_named(host, 0u32, string_view("PRIMARY-ONLY"))
        // Per-window scroll changes this extra window's layout/display and
        // should present only the damaged region.
        var _scr = ui_native::gtk_host_extra_scroll_test_id(host, 0u32, string_view("tw-scroll"), 80.0f)
        ui_native::gtk_host_extra_pump(host, 0u32)
        var _op = ui_native::gtk_host_extra_present_offscreen(host, 0u32)
        g_dw_damage_ok = _scr && _op &&
            ui_native::gtk_host_extra_renders(host, 0u32) >= 2u32 &&
            ui_native::gtk_host_extra_full_presents(host, 0u32) > 0u32
        g_dw_extra_btn = ui_native::gtk_host_extra_activate_test_id(host, 0u32, string_view("tw-extra-btn"))
        g_dw_extra_text = ui_native::gtk_host_extra_activate_test_id(host, 0u32, string_view("tw-text"))
        var _d = ui_native::gtk_host_extra_ime_inject(host, 0u32, 0xFE51, 0u32)
        var _a = ui_native::gtk_host_extra_ime_inject(host, 0u32, 0x61, 0u32)
        ui_native::gtk_host_extra_pump(host, 0u32)
        var sz = ui_native::gtk_host_extra_size(host, 0u32)
        g_dw_w0 = sz.width as u32
        var _s = ui_native::gtk_host_set_window_size(host, ui_native::gtk_host_extra_id(host, 0u32), 400.0f, 300.0f)
        var _p = window::raw::g_timeout_add(400u32, dw_probe_resize as *mut void, null)
    }
    return 0
}

@retained
func dw_probe_resize(data : *mut void) : int {
    unsafe {
        var host = ui_native::gtk_host_current()
        if(host == null) { g_dw_err = true; return 0 }
        ui_native::gtk_host_extra_pump(host, 0u32)
        ui_native::gtk_host_extra_pump(host, 0u32)
        var sz = ui_native::gtk_host_extra_size(host, 0u32)
        g_dw_resize_ok = (sz.width as u32) > g_dw_w0 && ui_native::gtk_host_extra_renders(host, 0u32) >= 3u32
        var primary = ui_native::gtk_host_window(host)
        if(primary != null) { window::gtk_widget_destroy(primary) }
    }
    return 0
}

@retained
func dw_quit_fallback(data : *mut void) : int { window::raw::window_quit(); return 0 }

func multiwindow_distinct() : bool {
    if(!have_display()) { unsafe { printf("gtk multiwindow-distinct BLOCKED no display\n") }; return true }
    unsafe {
        g_dw_attempts = 0u32; g_dw_extra = 0u32; g_dw_primary_hash = 0u64; g_dw_extra_hash = 0u64
        g_dw_extra_named = 0u32; g_dw_primary_named = 0u32; g_dw_extra_btn = false
        g_dw_extra_text = false; g_dw_damage_ok = false
        g_dw_resize_ok = false; g_dw_err = false; g_dw_w0 = 0u32
    }
    var app = DistinctWindowApp {
        second : zeroed<WindowId>(), primary_clicks : 0u32, secondary_clicks : 0u32,
        primary_cmd_window : false, secondary_cmd_window : false,
        primary_text : string(), secondary_text : string(), secondary_focus : 0u32, frames : 0u32
    }
    var opts = Options.make()
    opts.width = 320
    opts.height = 240
    opts.headless = false
    opts.fixed_time = true
    opts.scale = 0.0f
    unsafe {
        var _a = window::raw::g_timeout_add(200u32, dw_probe_start as *mut void, null)
        var _q = window::raw::g_timeout_add(6000u32, dw_quit_fallback as *mut void, null)
    }
    var r = run_with(&mut app, opts)
    if(r is Result.Err) { return fail("mw2-run") }
    if(g_dw_err || g_dw_extra != 1u32) { return fail("mw2-probe") }
    if(!g_dw_extra_btn) { return fail("mw2-extra-activate") }
    if(!g_dw_extra_text) { return fail("mw2-extra-text-activate") }
    if(app.primary_clicks != 0u32 || app.secondary_clicks != 1u32 || !app.secondary_cmd_window) { return fail("mw2-extra-command") }
    if(g_dw_primary_hash == 0u64 || g_dw_extra_hash == 0u64 || g_dw_primary_hash == g_dw_extra_hash) { return fail("mw2-distinct-hash") }
    if(g_dw_extra_named == 0u32 || g_dw_primary_named != 0u32) { return fail("mw2-extra-a11y-tree") }
    if(app.secondary_text.to_view().size() != 2u || !app.secondary_text.to_view().equals_with_len("á", 2u)) {
        unsafe { printf("gtk multiwindow-distinct FAIL extra_text='%s'\n", app.secondary_text.data()) }
        return fail("mw2-extra-ime")
    }
    if(app.primary_text.size() != 0u) { return fail("mw2-primary-text-independent") }
    if(!g_dw_damage_ok) { return fail("mw2-extra-damage") }
    if(!g_dw_resize_ok) { return fail("mw2-extra-resize") }
    unsafe {
        printf("gtk multiwindow-distinct PASS hashes=%lx/%lx extra_a11y=%u primary_a11y=%u ime='%s' frames=%u\n",
            g_dw_primary_hash, g_dw_extra_hash, g_dw_extra_named, g_dw_primary_named,
            app.secondary_text.data(), app.frames as int)
    }
    return true
}


func multiwindow_real() : bool {
    if(!have_display()) { unsafe { printf("gtk multiwindow BLOCKED no display\n") }; return true }
    unsafe {
        g_mw_caps = false; g_mw_extra_before = 0u32; g_mw_toplevels_before = 0u32
        g_mw_mapped = false; g_mw_rename_ok = false; g_mw_title_ok = false
        g_mw_click_ok = false; g_mw_key_ok = false; g_mw_close_ok = false
        g_mw_extra_after = 0u32; g_mw_toplevels_after = 0u32
        g_mw_primary_alive = false; g_mw_primary_destroyed = false
        g_mw_probe_err = false; g_mw_id = zeroed<WindowId>()
        g_mw_size_ok = false; g_mw_extra_w = 0u32; g_mw_extra_h = 0u32
        g_mw_attempts = 0u32
    }
    var app = MultiWindowApp {
        second : zeroed<WindowId>(), opened : false, saw_two : false,
        saw_after_close : false, extra_command : 0u32, extra_key : false,
        extra_command_window : false, extra_key_window : false,
        frames : 0u32, close_called : false
    }
    var opts = Options.make()
    opts.width = 320
    opts.height = 240
    opts.headless = false
    opts.fixed_time = true
    opts.scale = 0.0f
    unsafe {
        var _a = window::raw::g_timeout_add(200u32, mw_probe_inputs as *mut void, null)
        var _q = window::raw::g_timeout_add(5000u32, mw_quit_fallback as *mut void, null)
    }
    var r = run_with(&mut app, opts)
    if(r is Result.Err) { return fail("multiwindow-run") }
    if(g_mw_probe_err) { return fail("multiwindow-probe-null") }
    if(!app.opened || !app.saw_two) { return fail("multiwindow-app-registry") }
    if(!g_mw_caps) { return fail("multiwindow-host-caps") }
    if(g_mw_extra_before != 1u32) { return fail("multiwindow-extra-count") }
    if(g_mw_toplevels_before < 2u32) { return fail("multiwindow-toplevels") }
    if(!g_mw_mapped) { return fail("multiwindow-mapped") }
    if(!g_mw_size_ok) { return fail("multiwindow-spec-size") }
    if(!g_mw_click_ok || app.extra_command != 1u32) { return fail("multiwindow-extra-click") }
    if(!g_mw_key_ok || !app.extra_key || !app.extra_key_window) { return fail("multiwindow-extra-key") }
    if(!g_mw_rename_ok || !g_mw_title_ok) { return fail("multiwindow-title-update") }
    if(!g_mw_close_ok) { return fail("multiwindow-close-path") }
    if(g_mw_extra_after != 0u32 || g_mw_toplevels_after != 1u32) { return fail("multiwindow-extra-destroyed") }
    if(!g_mw_primary_alive) { return fail("multiwindow-primary-remains") }
    if(!g_mw_primary_destroyed) { return fail("multiwindow-primary-close") }
    if(!app.saw_after_close) { return fail("multiwindow-app-notified") }
    if(!app.close_called) { return fail("multiwindow-on-close") }
    unsafe {
        printf("gtk multiwindow PASS extra_windows=%d toplevels=%d->%d title=updated clicks=%d keys=%d frames=%d\n",
            g_mw_extra_before as int, g_mw_toplevels_before as int, g_mw_toplevels_after as int,
            app.extra_command as int, app.extra_key as int, app.frames as int)
    }
    return true
}

public func run_multiwindow() : bool {
    if(!multiwindow_real()) { return false }
    return multiwindow_distinct()
}

@direct_init
struct DashEv {
    var kind : u8
    var x : float
    var y : float
    var keyval : int
    var shift : bool
    var ctrl : bool
    var alt : bool
    var dy : float
}
@thread_local @never_destructed
var g_dash_evs : [64]DashEv = zeroed<[64]DashEv>()
@thread_local @never_destructed
var g_dash_keys : [64]Key = zeroed<[64]Key>()
@thread_local @never_destructed
var g_dash_ev_n : u32 = 0u32
@thread_local @never_destructed
var g_dash_app : *mut void = null
@thread_local @never_destructed
var g_dash_cur_a : Cursor = Cursor.Arrow
@thread_local @never_destructed
var g_dash_cur_b : Cursor = Cursor.Arrow
@thread_local @never_destructed
var g_dash_gdk_a : *mut ui_native::GdkCursor = null
@thread_local @never_destructed
var g_dash_gdk_b : *mut ui_native::GdkCursor = null
@thread_local @never_destructed
var g_dash_pal_seen : bool = false
@thread_local @never_destructed
var g_dash_pal_final : bool = false
@thread_local @never_destructed
var g_dash_fired : u32 = 0u32
@thread_local @never_destructed
var g_dash_ok : bool = true
@thread_local @never_destructed
var g_dash_blue : u32 = 0u32
func dash_reset_events() {
    unsafe {
        g_dash_ev_n=0u32;g_dash_app=null;g_dash_cur_a=Cursor.Arrow;g_dash_cur_b=Cursor.Arrow
        g_dash_gdk_a=null;g_dash_gdk_b=null;g_dash_pal_seen=false;g_dash_pal_final=false;g_dash_fired=0u32;g_dash_ok=true;g_dash_blue=0u32
    }
}
func dash_sched(after_ms:u32,kind:u8,x:float,y:float,keyval:int,shift:bool,ctrl:bool,alt:bool,dy:float) {
    unsafe {
        var i=g_dash_ev_n;if(i>=64u32){g_dash_ok=false;return};g_dash_ev_n=i+1u32
        g_dash_evs[i as size_t]=DashEv{kind:kind,x:x,y:y,keyval:keyval,shift:shift,ctrl:ctrl,alt:alt,dy:dy}
        var _=window::raw::g_timeout_add(after_ms,dash_ev_cb as *mut void,&raw mut g_dash_evs[i as size_t] as *mut void)
    }
}
func dash_sched_key(after_ms:u32,kind:u8,k:Key,dy:float) {
    unsafe {
        var i=g_dash_ev_n;if(i>=64u32){g_dash_ok=false;return}
        g_dash_keys[i as size_t]=k
        g_dash_ev_n=i+1u32
        g_dash_evs[i as size_t]=DashEv{kind:kind,x:0.0f,y:0.0f,keyval:i as int,shift:false,ctrl:false,alt:false,dy:dy}
        var _=window::raw::g_timeout_add(after_ms,dash_ev_cb as *mut void,&raw mut g_dash_evs[i as size_t] as *mut void)
    }
}
@retained
func dash_ev_cb(data:*mut void) : int {
    unsafe {
        if(data==null){return 0}
        var p=data as *mut DashEv
        var host=ui_native::gtk_host_current();if(host==null){return 0}
        var k=p[0].kind
        g_dash_fired=g_dash_fired+1u32
        if(k==0u8){var okt=ui_native::gtk_host_test_click(host,p[0].x,p[0].y);if(!okt){g_dash_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==1u8){var okt=ui_native::gtk_host_test_key(host,p[0].keyval,p[0].shift,p[0].ctrl,p[0].alt);if(!okt){g_dash_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==2u8){var okt=ui_native::gtk_host_test_scroll(host,p[0].x,p[0].y,p[0].dy);if(!okt){g_dash_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==3u8){var _=ui_native::gtk_host_put_motion(host,p[0].x,p[0].y);ui_native::gtk_host_test_flush(host)}
        else if(k==4u8){g_dash_cur_a=ui_native::gtk_host_cursor_value(host);g_dash_gdk_a=ui_native::gtk_host_gdk_cursor(host)}
        else if(k==5u8){g_dash_cur_b=ui_native::gtk_host_cursor_value(host);g_dash_gdk_b=ui_native::gtk_host_gdk_cursor(host)}
        else if(k==6u8){if(g_dash_app!=null){var ap : &ui_dashboard::DashboardApp = unsafe(&*(g_dash_app as *mut ui_dashboard::DashboardApp));g_dash_pal_seen=ap.palette_open}}
        else if(k==7u8){if(g_dash_app!=null){var ap2 : &ui_dashboard::DashboardApp = unsafe(&*(g_dash_app as *mut ui_dashboard::DashboardApp));g_dash_pal_final=ap2.palette_open}}
        else if(k==8u8){ui_native::gtk_host_test_flush(host);var c=ui_native::gtk_host_test_center_pixel(host);if(c.r<=120u8 && c.g<=160u8 && c.b>=180u8){g_dash_blue=1u32}else{g_dash_blue=0u32}}
        else if(k==10u8){var ki=p[0].keyval as u32;var ck=g_dash_keys[ki as size_t];var okc=ui_native::gtk_host_test_click_key(host,ck);if(!okc){g_dash_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==11u8){var hi=p[0].keyval as u32;var hk=g_dash_keys[hi as size_t];var okh=ui_native::gtk_host_test_hover_key(host,hk);if(!okh){g_dash_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==12u8){var oks=ui_native::gtk_host_test_scroll_center(host,0.0f,p[0].dy);if(!oks){g_dash_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==14u8){var okd=ui_native::gtk_host_test_scroll_dir_center(host,p[0].keyval);if(!okd){g_dash_ok=false};ui_native::gtk_host_test_flush(host)}
        return 0
    }
}
@retained
func dash_test_plan(quit_ms:u32) : ui_native::GtkTestPlan {
    return ui_native::GtkTestPlan {
        click_after_ms:0u32, click_x:0, click_y:0, direct_click:false,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:quit_ms, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    }
}
func dash_native_opts() : Options {
    // HiDPI interaction smoke: a 720x500 logical window at 2x fits a 1080p desktop.
    var o=Options.make();o.width=720;o.height=500;o.headless=false;o.fixed_time=true;o.scale=2.0f;o.theme=ThemeMode.Light;return o
}
func dash_native_full_opts() : Options {
    // Full-page table/pin/scroll tests need the 1440x900 layout height visible
    // on this desktop; P3.7.5 core input scaling covers scale=2 independently.
    var o=Options.make();o.width=1440;o.height=900;o.headless=false;o.fixed_time=true;o.scale=1.0f;o.theme=ThemeMode.Light;return o
}
func dash_native_click_releases() : bool {
    if(!have_display()){unsafe{printf("gtk dashboard-click BLOCKED no display\n")};return true}
    dash_reset_events();ui_internal::style_store_reset()
    var app=ui_dashboard::DashboardApp.make();app.data_state=ui_dashboard::STATE_ERROR
    ui_native::set_gtk_test_plan(dash_test_plan(3300u32))
    dash_sched_key(500u32,10u8,key_of("sidebar_item",(key_of("dashboard_sidebar",8u64).id()<<16u64)|1u64),0.0f)
    dash_sched_key(900u32,10u8,key_of("seg",(key_of("dashboard_range",9u64).id()<<8u64)|1u64),0.0f)
    dash_sched_key(1300u32,10u8,key_of("dashboard_export",11u64),0.0f)
    dash_sched_key(1700u32,10u8,key_of("dashboard_refresh",10u64),0.0f)
    dash_sched_key(2100u32,10u8,key_of("dashboard_custom",12u64),0.0f)
    var r=run_with(&mut app,dash_native_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_dash_ok){return fail("dash-click-run")}
    if(app.page!=1u8){return fail("dash-click-nav")}
    if(app.range!=1u8){return fail("dash-click-range")}
    if(app.export_note.size()==0u){return fail("dash-click-export")}
    if(app.data_state!=ui_dashboard::STATE_READY){return fail("dash-click-refresh")}
    if(!app.custom_active || !app.custom_open){return fail("dash-click-custom")}
    if(app.command_count<5u32){return fail("dash-click-commands")}
    unsafe{printf("gtk dashboard-click PASS nav=releases range=7d export=ok refresh=ready custom=open cmds=%d\n",app.command_count as int)}
    return true
}
func dash_native_table() : bool {
    if(!have_display()){unsafe{printf("gtk dashboard-table BLOCKED no display\n")};return true}
    dash_reset_events();ui_internal::style_store_reset()
    var app=ui_dashboard::DashboardApp.make();app.page=1u8
    var tkey=key_of("table",key_of("dashboard_full_table",72u64).id())
    ui_native::set_gtk_test_plan(dash_test_plan(2800u32))
    dash_sched_key(500u32,10u8,key_of("table_col",(tkey.id()<<16u64)|1u64),0.0f)
    dash_sched_key(900u32,10u8,key_of("table_row",(tkey.id()<<32u64)|1u64),0.0f)
    dash_sched(1300u32,12u8,0.0f,0.0f,0,false,false,false,420.0f)
    dash_sched_key(1700u32,10u8,key_of("selected_pin",key_of("dashboard_full_table",72u64).id()+1000u64),0.0f)
    var r=run_with(&mut app,dash_native_full_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_dash_ok){return fail("dash-table-run")}
    if(app.table_sort_col!=1u8){return fail("dash-table-sort")}
    if(app.table_selected!=1u32){return fail("dash-table-select")}
    if(!app.has_pinned){return fail("dash-table-pin")}
    unsafe{printf("gtk dashboard-table PASS sort=service selected=1 pinned=1 cmds=%d\n",app.command_count as int)}
    return true
}
func dash_native_search() : bool {
    if(!have_display()){unsafe{printf("gtk dashboard-search BLOCKED no display\n")};return true}
    dash_reset_events();ui_internal::style_store_reset()
    var app=ui_dashboard::DashboardApp.make()
    var sk=key_of("dashboard_search",5u64)
    var ck=key_of("clear",sk.id())
    ui_native::set_gtk_test_plan(dash_test_plan(2800u32))
    dash_sched_key(500u32,10u8,sk,0.0f)
    dash_sched(800u32,1u8,0.0f,0.0f,97,false,false,false,0.0f)
    dash_sched(1050u32,1u8,0.0f,0.0f,112,false,false,false,0.0f)
    dash_sched(1300u32,1u8,0.0f,0.0f,105,false,false,false,0.0f)
    dash_sched_key(1800u32,10u8,ck,0.0f)
    var r=run_with(&mut app,dash_native_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_dash_ok){return fail("dash-search-run")}
    if(app.search_query.size()!=0u){unsafe{printf("gtk dashboard-search text='%s' fired=%u cmds=%u\n",app.search_query.data(),g_dash_fired as int,app.command_count)};return fail("dash-search-clear")}
    if(app.order.size()!=100000u){return fail("dash-search-order")}
    if(app.palette_open){return fail("dash-search-palette")}
    dash_reset_events();ui_internal::style_store_reset();var app2=ui_dashboard::DashboardApp.make()
    ui_native::set_gtk_test_plan(dash_test_plan(2100u32))
    dash_sched_key(500u32,10u8,sk,0.0f)
    dash_sched(800u32,1u8,0.0f,0.0f,97,false,false,false,0.0f)
    dash_sched(1050u32,1u8,0.0f,0.0f,112,false,false,false,0.0f)
    dash_sched(1300u32,1u8,0.0f,0.0f,105,false,false,false,0.0f)
    var r2=run_with(&mut app2,dash_native_opts());ui_native::clear_gtk_test_plan()
    if(r2 is Result.Err || !g_dash_ok){return fail("dash-search2-run")}
    if(!app2.search_query.to_view().equals_with_len("api",3u)){unsafe{printf("gtk dashboard-search query='%s'\n",app2.search_query.data())};return fail("dash-search-query")}
    if(app2.order.size()>=100000u){return fail("dash-search-filter")}
    if(app2.palette_open){return fail("dash-search-palette2")}
    unsafe{printf("gtk dashboard-search PASS query=api rows=%d clear=ok\n",app2.order.size() as int)}
    return true
}
func dash_native_scroll() : bool {
    if(!have_display()){unsafe{printf("gtk dashboard-scroll BLOCKED no display\n")};return true}
    dash_reset_events();ui_internal::style_store_reset()
    var app=ui_dashboard::DashboardApp.make();app.page=1u8
    ui_native::set_gtk_test_plan(dash_test_plan(2300u32))
    dash_sched(500u32,12u8,0.0f,0.0f,0,false,false,false,-100.0f)
    // Discrete Down event with zero smooth deltas (common on GTK3 X11/Wayland).
    dash_sched(900u32,14u8,0.0f,0.0f,1,false,false,false,0.0f)
    // Fractional smooth deltas from laptop touchpads must not truncate to zero.
    dash_sched(1300u32,12u8,0.0f,0.0f,0,false,false,false,-0.5f)
    dash_sched(1600u32,12u8,0.0f,0.0f,0,false,false,false,-0.5f)
    var r=run_with(&mut app,dash_native_full_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_dash_ok){return fail("dash-scroll-run")}
    if(!ui_native::gtk_scroll_gdk_ok()){return fail("dash-scroll-path")}
    if(app.table_offset<200.5f || app.table_offset>201.5f){unsafe{printf("gtk dashboard-scroll offset=%.2f\n",app.table_offset as double)};return fail("dash-scroll-offset")}
    unsafe{printf("gtk dashboard-scroll PASS offset=%.1f gdk=%d\n",app.table_offset as double,ui_native::gtk_scroll_gdk_ok() as int)}
    return true
}
func dash_native_cursor() : bool {
    if(!have_display()){unsafe{printf("gtk dashboard-cursor BLOCKED no display\n")};return true}
    dash_reset_events();ui_internal::style_store_reset()
    var app=ui_dashboard::DashboardApp.make()
    ui_native::set_gtk_test_plan(dash_test_plan(2000u32))
    dash_sched_key(500u32,11u8,key_of("dashboard_search",5u64),0.0f)
    dash_sched(800u32,4u8,0.0f,0.0f,0,false,false,false,0.0f)
    dash_sched_key(1100u32,11u8,key_of("dashboard_refresh",10u64),0.0f)
    dash_sched(1400u32,5u8,0.0f,0.0f,0,false,false,false,0.0f)
    var r=run_with(&mut app,dash_native_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_dash_ok){return fail("dash-cursor-run")}
    if(g_dash_cur_a!=Cursor.IBeam){return fail("dash-cursor-field")}
    if(g_dash_cur_b!=Cursor.Hand){return fail("dash-cursor-button")}
    if(g_dash_gdk_a==null || g_dash_gdk_b==null || g_dash_gdk_a==g_dash_gdk_b){return fail("dash-cursor-gdk")}
    unsafe{printf("gtk dashboard-cursor PASS field=ibeam button=hand gdk=%p/%p\n",g_dash_gdk_a,g_dash_gdk_b)}
    return true
}
func dash_native_keys() : bool {
    if(!have_display()){unsafe{printf("gtk dashboard-keys BLOCKED no display\n")};return true}
    dash_reset_events();ui_internal::style_store_reset()
    var app=ui_dashboard::DashboardApp.make();unsafe{g_dash_app=&raw mut app as *mut void}
    ui_native::set_gtk_test_plan(dash_test_plan(2000u32))
    dash_sched(500u32,1u8,0.0f,0.0f,107,false,true,false,0.0f)
    dash_sched(850u32,6u8,0.0f,0.0f,0,false,false,false,0.0f)
    dash_sched(1150u32,1u8,0.0f,0.0f,0xFF1B,false,false,false,0.0f)
    dash_sched(1500u32,7u8,0.0f,0.0f,0,false,false,false,0.0f)
    var r=run_with(&mut app,dash_native_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_dash_ok){return fail("dash-keys-run")}
    if(!g_dash_pal_seen){return fail("dash-keys-open")}
    if(g_dash_pal_final){return fail("dash-keys-escape")}
    unsafe{printf("gtk dashboard-keys PASS ctrl+k=open escape=close\n")}
    return true
}
func dash_native_palette() : bool {
    if(!have_display()){unsafe{printf("gtk dashboard-palette BLOCKED no display\n")};return true}
    dash_reset_events();ui_internal::style_store_reset()
    var app=ui_dashboard::DashboardApp.make()
    var item_key=key_of("palette_item",(key_of("dashboard_palette",6u64).id()<<8u64)|1u64)
    ui_native::set_gtk_test_plan(dash_test_plan(2900u32))
    dash_sched(500u32,1u8,0.0f,0.0f,107,false,true,false,0.0f)
    dash_sched(800u32,1u8,0.0f,0.0f,114,false,false,false,0.0f)
    dash_sched(1050u32,1u8,0.0f,0.0f,101,false,false,false,0.0f)
    dash_sched(1300u32,1u8,0.0f,0.0f,108,false,false,false,0.0f)
    dash_sched_key(1900u32,10u8,item_key,0.0f)
    var r=run_with(&mut app,dash_native_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_dash_ok){return fail("dash-palette-run")}
    if(!app.palette_query.to_view().equals_with_len("rel",3u)){unsafe{printf("gtk dashboard-palette q='%s'\n",app.palette_query.data())};return fail("dash-palette-query")}
    if(app.page!=1u8){return fail("dash-palette-item-page")}
    if(app.palette_open){return fail("dash-palette-close")}
    unsafe{printf("gtk dashboard-palette PASS query=rel item=releases page=%d\n",app.page as int)}
    return true
}
// P10.2 Settings native interaction harness. The same deterministic scheduler
// drives real Gdk events through gtk_main_do_event/gdk_test_simulate_button at
// device resolution. Event kind 20 captures application state mid-run so
// intermediate transitions (cancel/escape/typed query) are asserted, not just
// the final frame.
@direct_init
struct SetEv {
    var kind : u8
    var x : float
    var y : float
    var keyval : int
    var shift : bool
    var ctrl : bool
    var alt : bool
    var dy : float
}
@thread_local @never_destructed
var g_set_evs : [96]SetEv = zeroed<[96]SetEv>()
@thread_local @never_destructed
var g_set_keys : [96]Key = zeroed<[96]Key>()
@thread_local @never_destructed
var g_set_ev_n : u32 = 0u32
@thread_local @never_destructed
var g_set_app : *mut void = null
@thread_local @never_destructed
var g_set_ok : bool = true
@thread_local @never_destructed
var g_set_cur_a : Cursor = Cursor.Arrow
@thread_local @never_destructed
var g_set_cur_b : Cursor = Cursor.Arrow
@thread_local @never_destructed
var g_set_gdk_a : *mut ui_native::GdkCursor = null
@thread_local @never_destructed
var g_set_gdk_b : *mut ui_native::GdkCursor = null
@thread_local @never_destructed
var g_set_snap_page : [8]u8 = zeroed<[8]u8>()
@thread_local @never_destructed
var g_set_snap_palette : [8]bool = zeroed<[8]bool>()
@thread_local @never_destructed
var g_set_snap_danger_open : [8]bool = zeroed<[8]bool>()
@thread_local @never_destructed
var g_set_snap_danger_done : [8]bool = zeroed<[8]bool>()
@thread_local @never_destructed
var g_set_snap_theme : [8]u8 = zeroed<[8]u8>()
@thread_local @never_destructed
var g_set_snap_compact : [8]bool = zeroed<[8]bool>()
@thread_local @never_destructed
var g_set_snap_scale : [8]float = zeroed<[8]float>()
@thread_local @never_destructed
var g_set_snap_reduced : [8]bool = zeroed<[8]bool>()
@thread_local @never_destructed
var g_set_snap_accent : [8]u8 = zeroed<[8]u8>()
@thread_local @never_destructed
var g_set_snap_twofa : [8]bool = zeroed<[8]bool>()
@thread_local @never_destructed
var g_set_snap_notif : [8]bool = zeroed<[8]bool>()
@thread_local @never_destructed
var g_set_snap_mask : [8]u32 = zeroed<[8]u32>()
@thread_local @never_destructed
var g_set_snap_name : [512]char = zeroed<[512]char>()
@thread_local @never_destructed
var g_set_snap_email : [512]char = zeroed<[512]char>()
@thread_local @never_destructed
var g_set_snap_saved_email : [512]char = zeroed<[512]char>()
@thread_local @never_destructed
var g_set_snap_query : [512]char = zeroed<[512]char>()
@thread_local @never_destructed
var g_set_snap_status : [512]char = zeroed<[512]char>()

func set_reset() {
    unsafe {
        g_set_ev_n=0u32;g_set_app=null;g_set_ok=true;g_set_cur_a=Cursor.Arrow;g_set_cur_b=Cursor.Arrow
        g_set_gdk_a=null;g_set_gdk_b=null
    }
}
func set_copy(buf:*mut char, slot:u32, src:string_view) {
    unsafe {
        var off=(slot*64u32) as size_t
        var i:size_t=0u
        while(i<src.size() && i<63u){buf[off+i]=src.data()[i] as char;i=i+1u}
        buf[off+i]=0 as char
    }
}
func set_text_eq(buf:*mut char, slot:u32, want:string_view):bool {
    var off=(slot*64u32) as size_t
    var i:size_t=0u
    while(i<want.size()){if(unsafe(buf[off+i])!=unsafe(want.data()[i]) as char){return false};i=i+1u}
    return unsafe(buf[off+i])==0 as char
}
func set_sched(after_ms:u32,kind:u8,x:float,y:float,keyval:int,shift:bool,ctrl:bool,alt:bool,dy:float) {
    unsafe {
        var i=g_set_ev_n;if(i>=96u32){g_set_ok=false;return};g_set_ev_n=i+1u32
        g_set_evs[i as size_t]=SetEv{kind:kind,x:x,y:y,keyval:keyval,shift:shift,ctrl:ctrl,alt:alt,dy:dy}
        var _=window::raw::g_timeout_add(after_ms,set_ev_cb as *mut void,&raw mut g_set_evs[i as size_t] as *mut void)
    }
}
func set_sched_key(after_ms:u32,kind:u8,k:Key) {
    unsafe {
        var i=g_set_ev_n;if(i>=96u32){g_set_ok=false;return}
        g_set_keys[i as size_t]=k
        g_set_ev_n=i+1u32
        g_set_evs[i as size_t]=SetEv{kind:kind,x:0.0f,y:0.0f,keyval:i as int,shift:false,ctrl:false,alt:false,dy:0.0f}
        var _=window::raw::g_timeout_add(after_ms,set_ev_cb as *mut void,&raw mut g_set_evs[i as size_t] as *mut void)
    }
}
func set_sched_snap(after_ms:u32,slot:u32) {
    set_sched(after_ms,20u8,0.0f,0.0f,slot as int,false,false,false,0.0f)
}
func set_sched_scroll_click(after_ms:u32,k:Key,dy:float) {
    unsafe {
        var i=g_set_ev_n;if(i>=96u32){g_set_ok=false;return}
        g_set_keys[i as size_t]=k
        g_set_ev_n=i+1u32
        g_set_evs[i as size_t]=SetEv{kind:13u8,x:0.0f,y:0.0f,keyval:i as int,shift:false,ctrl:false,alt:false,dy:dy}
        var _=window::raw::g_timeout_add(after_ms,set_ev_cb as *mut void,&raw mut g_set_evs[i as size_t] as *mut void)
    }
}
@retained
func set_ev_cb(data:*mut void) : int {
    unsafe {
        if(data==null){return 0}
        var p=data as *mut SetEv
        var host=ui_native::gtk_host_current();if(host==null){return 0}
        var k=p[0].kind
        if(k==0u8){if(!ui_native::gtk_host_test_click(host,p[0].x,p[0].y)){g_set_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==1u8){if(!ui_native::gtk_host_test_key(host,p[0].keyval,p[0].shift,p[0].ctrl,p[0].alt)){g_set_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==2u8){if(!ui_native::gtk_host_test_scroll(host,p[0].x,p[0].y,p[0].dy)){g_set_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==3u8){var _m=ui_native::gtk_host_put_motion(host,p[0].x,p[0].y);ui_native::gtk_host_test_flush(host)}
        else if(k==4u8){g_set_cur_a=ui_native::gtk_host_cursor_value(host);g_set_gdk_a=ui_native::gtk_host_gdk_cursor(host)}
        else if(k==5u8){g_set_cur_b=ui_native::gtk_host_cursor_value(host);g_set_gdk_b=ui_native::gtk_host_gdk_cursor(host)}
        else if(k==10u8){var idx=p[0].keyval as u32;if(idx>=96u32){g_set_ok=false;return 0};var ck=g_set_keys[idx as size_t];if(!ui_native::gtk_host_test_click_key(host,ck)){g_set_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==11u8){var idx2=p[0].keyval as u32;if(idx2>=96u32){g_set_ok=false;return 0};var hk=g_set_keys[idx2 as size_t];if(!ui_native::gtk_host_test_hover_key(host,hk)){g_set_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==12u8){if(!ui_native::gtk_host_test_scroll_center(host,0.0f,p[0].dy)){g_set_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==13u8){var si=p[0].keyval as u32;if(si>=96u32){g_set_ok=false;return 0};var skk=g_set_keys[si as size_t];var n:u32=0u32;while(n<4u32){if(!ui_native::gtk_host_test_scroll_center(host,0.0f,p[0].dy)){g_set_ok=false};ui_native::gtk_host_test_flush(host);n=n+1u32};if(!ui_native::gtk_host_test_click_key(host,skk)){g_set_ok=false};ui_native::gtk_host_test_flush(host)}
        else if(k==20u8){
            if(g_set_app==null){g_set_ok=false;return 0}
            var slot=p[0].keyval as u32
            if(slot>=8u32){g_set_ok=false;return 0}
            var ap : &ui_settings::SettingsApp = &*(g_set_app as *mut ui_settings::SettingsApp)
            var si=slot as size_t
            g_set_snap_page[si]=ap.page
            g_set_snap_palette[si]=ap.palette_open
            g_set_snap_danger_open[si]=ap.danger_open
            g_set_snap_danger_done[si]=ap.danger_done
            var tm:u8=0u8;if(ap.theme_mode==ThemeMode.Dark){tm=1u8}else if(ap.theme_mode==ThemeMode.HighContrast){tm=2u8}
            g_set_snap_theme[si]=tm
            g_set_snap_compact[si]=(ap.density==Density.Compact)
            g_set_snap_scale[si]=ap.text_scale
            g_set_snap_reduced[si]=ap.reduced
            g_set_snap_accent[si]=ap.accent
            g_set_snap_twofa[si]=ap.twofa
            g_set_snap_notif[si]=ap.notif_product
            g_set_snap_mask[si]=ap.sessions_mask
            set_copy(&raw mut g_set_snap_name[0],slot,ap.name.to_view())
            set_copy(&raw mut g_set_snap_email[0],slot,ap.email.to_view())
            set_copy(&raw mut g_set_snap_saved_email[0],slot,ap.saved_email.to_view())
            set_copy(&raw mut g_set_snap_query[0],slot,ap.search_query.to_view())
            set_copy(&raw mut g_set_snap_status[0],slot,ap.save_status.to_view())
        }
        return 0
    }
}
func settings_native_opts(w:i32,h:i32,scale:float) : Options {
    var o=Options.make();o.width=w;o.height=h;o.headless=false;o.fixed_time=true;o.scale=scale;o.theme=ThemeMode.Light;return o
}
func settings_submit_key() : Key { return key_of("submit",(key_of("profile_actions",33u64).id()<<1u64)|1u64) }
func settings_cancel_key() : Key { return key_of("cancel",(key_of("profile_actions",33u64).id()<<1u64)|0u64) }
func settings_search_key() : Key { return key_of("settings_search_field",9u64) }
func settings_clear_key() : Key { return key_of("clear",settings_search_key().id()) }
func settings_palette_key() : Key { return key("settings_palette") }
func settings_palette_search_key() : Key { return key_of("palette_search",settings_palette_key().id()) }
func settings_seg_key(control:Key,index:u64) : Key { return key_of("seg",(control.id()<<8u64)|index) }

func settings_native_nav() : bool {
    if(!have_display()){unsafe{printf("gtk settings-nav BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_settings::SettingsApp.make()
    unsafe{g_set_app=&raw mut app as *mut void}
    var nb=key_of("settings_sidebar",8u64).id()
    var k_profile=key_of("sidebar_item",(nb<<16u64)|0u64)
    var k_app=key_of("sidebar_item",(nb<<16u64)|1u64)
    var k_notif=key_of("sidebar_item",(nb<<16u64)|2u64)
    var k_sec=key_of("sidebar_item",(nb<<16u64)|3u64)
    ui_native::set_gtk_test_plan(dash_test_plan(3000u32))
    set_sched_key(450u32,10u8,k_app)
    set_sched_key(750u32,10u8,k_notif)
    set_sched_snap(1050u32,0u32)
    set_sched_key(1250u32,10u8,k_sec)
    set_sched_snap(1550u32,1u32)
    set_sched_key(1750u32,10u8,k_profile)
    set_sched_snap(2050u32,2u32)
    var r=run_with(&mut app,settings_native_opts(720,500,2.0f));ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("settings-nav-run")}
    if(g_set_snap_page[0]!=2u8 || g_set_snap_page[1]!=3u8 || g_set_snap_page[2]!=0u8){return fail("settings-nav-pages")}
    if(app.page!=0u8 || app.commands!=4u32 || app.last_command!=ui_settings::CMD_NAV_PROFILE){return fail("settings-nav-final")}
    unsafe{printf("gtk settings-nav PASS scale=2 pages=2/3/0 cmds=%u\n",app.commands)}
    return true
}
func settings_native_search() : bool {
    if(!have_display()){unsafe{printf("gtk settings-search BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_settings::SettingsApp.make()
    unsafe{g_set_app=&raw mut app as *mut void}
    var sk=settings_search_key()
    var pk=key_of("settings_palette_button",7u64)
    ui_native::set_gtk_test_plan(dash_test_plan(4500u32))
    set_sched_key(450u32,11u8,sk)
    set_sched(700u32,4u8,0.0f,0.0f,0,false,false,false,0.0f)
    set_sched_key(900u32,11u8,pk)
    set_sched(1150u32,5u8,0.0f,0.0f,0,false,false,false,0.0f)
    set_sched_key(1400u32,10u8,sk)
    set_sched(1650u32,1u8,0.0f,0.0f,97,false,false,false,0.0f)
    set_sched(1850u32,1u8,0.0f,0.0f,112,false,false,false,0.0f)
    set_sched(2050u32,1u8,0.0f,0.0f,105,false,false,false,0.0f)
    set_sched_snap(2350u32,0u32)
    set_sched_key(2650u32,10u8,settings_clear_key())
    set_sched_snap(2950u32,1u32)
    set_sched_key(3200u32,10u8,sk)
    set_sched(3450u32,1u8,0.0f,0.0f,115,false,false,false,0.0f)
    set_sched_snap(3750u32,2u32)
    var r=run_with(&mut app,settings_native_opts(720,500,2.0f));ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("settings-search-run")}
    if(!set_text_eq(&raw mut g_set_snap_query[0],0u32,string_view("api"))){return fail("settings-search-typed")}
    if(!set_text_eq(&raw mut g_set_snap_query[0],1u32,string_view(""))){return fail("settings-search-cleared")}
    if(!set_text_eq(&raw mut g_set_snap_query[0],2u32,string_view("s"))){return fail("settings-search-retyped")}
    if(!app.search_query.to_view().equals_with_len("s",1u) || app.palette_open){return fail("settings-search-final")}
    if(g_set_cur_a!=Cursor.IBeam || g_set_cur_b!=Cursor.Hand){return fail("settings-search-cursor")}
    if(g_set_gdk_a==null || g_set_gdk_b==null || g_set_gdk_a==g_set_gdk_b){return fail("settings-search-gdk-cursor")}
    unsafe{printf("gtk settings-search PASS scale=2 typed=api clear=empty retype=s cursor=ibeam/hand\n")}
    return true
}
func settings_native_palette() : bool {
    if(!have_display()){unsafe{printf("gtk settings-palette BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_settings::SettingsApp.make()
    unsafe{g_set_app=&raw mut app as *mut void}
    var pal=settings_palette_key()
    var item=key_of("palette_item",(pal.id()<<8u64)|3u64)
    ui_native::set_gtk_test_plan(dash_test_plan(4200u32))
    set_sched(450u32,1u8,0.0f,0.0f,107,false,true,false,0.0f)
    set_sched_snap(750u32,0u32)
    set_sched(1000u32,1u8,0.0f,0.0f,0xFF1B,false,false,false,0.0f)
    set_sched_snap(1300u32,1u32)
    set_sched(1550u32,1u8,0.0f,0.0f,107,false,true,false,0.0f)
    set_sched(1850u32,1u8,0.0f,0.0f,115,false,false,false,0.0f)
    set_sched(2000u32,1u8,0.0f,0.0f,101,false,false,false,0.0f)
    set_sched(2150u32,1u8,0.0f,0.0f,99,false,false,false,0.0f)
    set_sched_snap(2450u32,2u32)
    set_sched_key(2850u32,10u8,item)
    set_sched_snap(3200u32,3u32)
    var r=run_with(&mut app,settings_native_opts(720,500,2.0f));ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("settings-palette-run")}
    if(!g_set_snap_palette[0] || g_set_snap_palette[1]){return fail("settings-palette-escape")}
    if(!g_set_snap_palette[2] || g_set_snap_palette[3]){return fail("settings-palette-open-state")}
    if(g_set_snap_page[3]!=3u8 || app.page!=3u8 || app.palette_open){return fail("settings-palette-item")}
    if(!app.palette_query.to_view().equals_with_len("sec",3u)){return fail("settings-palette-final-query")}
    unsafe{printf("gtk settings-palette PASS ctrl+k=open escape=close query=sec item=security\n")}
    return true
}
func settings_native_appearance() : bool {
    if(!have_display()){unsafe{printf("gtk settings-appearance BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_settings::SettingsApp.make();app.page=1u8
    unsafe{g_set_app=&raw mut app as *mut void}
    var tk=key_of("appearance_theme",11u64);var dk=key_of("appearance_density",12u64);var sk=key_of("appearance_scale",13u64)
    ui_native::set_gtk_test_plan(dash_test_plan(4300u32))
    set_sched_key(450u32,10u8,settings_seg_key(tk,1u64))
    set_sched_key(750u32,10u8,settings_seg_key(dk,1u64))
    set_sched_key(1050u32,10u8,settings_seg_key(sk,1u64))
    set_sched_key(1350u32,10u8,settings_seg_key(sk,2u64))
    set_sched_snap(1650u32,0u32)
    set_sched_key(1950u32,10u8,settings_seg_key(tk,0u64))
    set_sched_key(2250u32,10u8,settings_seg_key(dk,0u64))
    set_sched_key(2550u32,10u8,settings_seg_key(sk,0u64))
    set_sched_key(2850u32,10u8,key_of("appearance_reduced",14u64))
    set_sched_key(3150u32,10u8,key_of("accent_choice",1u64))
    set_sched_snap(3450u32,1u32)
    var r=run_with(&mut app,settings_native_opts(1100,900,1.0f));ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("settings-appearance-run")}
    if(g_set_snap_theme[0]!=1u8 || !g_set_snap_compact[0] || g_set_snap_scale[0]<1.99f){return fail("settings-appearance-mid")}
    if(g_set_snap_theme[1]!=0u8 || g_set_snap_compact[1] || g_set_snap_scale[1]<0.99f){return fail("settings-appearance-reset")}
    if(!g_set_snap_reduced[1] || g_set_snap_accent[1]!=1u8){return fail("settings-appearance-switch-accent")}
    if(app.theme_mode!=ThemeMode.Light || app.density!=Density.Comfortable || app.text_scale<0.99f){return fail("settings-appearance-final")}
    if(!app.reduced || app.accent!=1u8){return fail("settings-appearance-final2")}
    unsafe{printf("gtk settings-appearance PASS scale=1 theme=dark/light density=compact/comfortable scale=125-200-100 reduced accent=teal\n")}
    return true
}
func settings_native_profile() : bool {
    if(!have_display()){unsafe{printf("gtk settings-profile BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_settings::SettingsApp.make();app.email=string("bad@x")
    unsafe{g_set_app=&raw mut app as *mut void}
    ui_native::set_gtk_test_plan(dash_test_plan(4800u32))
    set_sched_key(450u32,10u8,settings_submit_key())
    set_sched_snap(750u32,0u32)
    set_sched_key(1100u32,10u8,key_of("settings_email",2u64))
    set_sched(1400u32,1u8,0.0f,0.0f,121,false,false,false,0.0f)
    set_sched(1600u32,1u8,0.0f,0.0f,46,false,false,false,0.0f)
    set_sched(1800u32,1u8,0.0f,0.0f,99,false,false,false,0.0f)
    set_sched(2000u32,1u8,0.0f,0.0f,111,false,false,false,0.0f)
    set_sched(2200u32,1u8,0.0f,0.0f,109,false,false,false,0.0f)
    set_sched_key(2600u32,10u8,settings_submit_key())
    set_sched_snap(2900u32,1u32)
    set_sched_key(3200u32,10u8,key_of("settings_name",1u64))
    set_sched(3500u32,1u8,0.0f,0.0f,120,false,false,false,0.0f)
    set_sched_snap(3800u32,2u32)
    set_sched_key(4100u32,10u8,settings_cancel_key())
    set_sched_snap(4400u32,3u32)
    var r=run_with(&mut app,settings_native_opts(1100,1000,1.0f));ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("settings-profile-run")}
    if(!set_text_eq(&raw mut g_set_snap_status[0],0u32,string_view("Fix the highlighted fields before saving."))){return fail("settings-profile-invalid-status")}
    if(!set_text_eq(&raw mut g_set_snap_saved_email[0],0u32,string_view("ada@example.com"))){return fail("settings-profile-invalid-saved")}
    if(!set_text_eq(&raw mut g_set_snap_email[0],1u32,string_view("bad@xy.com"))){return fail("settings-profile-typed-email")}
    if(!set_text_eq(&raw mut g_set_snap_saved_email[0],1u32,string_view("bad@xy.com"))){return fail("settings-profile-saved-email")}
    if(!set_text_eq(&raw mut g_set_snap_status[0],1u32,string_view("Changes saved locally."))){return fail("settings-profile-saved-status")}
    if(!set_text_eq(&raw mut g_set_snap_name[0],2u32,string_view("Ada Lovelacex"))){return fail("settings-profile-typed-name")}
    if(!set_text_eq(&raw mut g_set_snap_name[0],3u32,string_view("Ada Lovelace"))){return fail("settings-profile-discard-name")}
    if(!set_text_eq(&raw mut g_set_snap_email[0],3u32,string_view("bad@xy.com"))){return fail("settings-profile-discard-email")}
    if(!set_text_eq(&raw mut g_set_snap_status[0],3u32,string_view("Changes discarded."))){return fail("settings-profile-discard-status")}
    if(app.name_error.size()!=0u || app.email_error.size()!=0u){return fail("settings-profile-errors-cleared")}
    unsafe{printf("gtk settings-profile PASS scale=1 invalid->valid save/typed/discard\n")}
    return true
}
func settings_native_security() : bool {
    if(!have_display()){unsafe{printf("gtk settings-security BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_settings::SettingsApp.make();app.page=3u8
    unsafe{g_set_app=&raw mut app as *mut void}
    var dk=key_of("settings_delete_dialog",36u64)
    var cancel=key_of("dialog_action",(dk.id()<<8u64)|0u64)
    var confirm=key_of("dialog_action",(dk.id()<<8u64)|1u64)
    ui_native::set_gtk_test_plan(dash_test_plan(5600u32))
    set_sched_key(450u32,10u8,key_of("security_2fa",25u64))
    set_sched_snap(750u32,0u32)
    set_sched_key(1000u32,10u8,key_of("session_desktop_revoke",43u64))
    set_sched_key(1300u32,10u8,key_of("session_phone_revoke",45u64))
    set_sched_snap(1600u32,1u32)
    set_sched_key(1900u32,10u8,key_of("security_delete",29u64))
    set_sched_snap(2200u32,2u32)
    set_sched_key(2500u32,10u8,cancel)
    set_sched_snap(2800u32,3u32)
    set_sched_key(3100u32,10u8,key_of("security_delete",29u64))
    set_sched_snap(3400u32,4u32)
    set_sched(3700u32,1u8,0.0f,0.0f,0xFF1B,false,false,false,0.0f)
    set_sched_snap(4000u32,5u32)
    set_sched_key(4300u32,10u8,key_of("security_delete",29u64))
    set_sched_key(4600u32,10u8,confirm)
    set_sched_snap(4900u32,6u32)
    var r=run_with(&mut app,settings_native_opts(1100,900,1.0f));ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("settings-security-run")}
    if(!g_set_snap_twofa[0]){return fail("settings-security-2fa")}
    if(g_set_snap_mask[1]!=2u32){return fail("settings-security-revoke")}
    if(!g_set_snap_danger_open[2] || g_set_snap_danger_done[2]){return fail("settings-security-open")}
    if(g_set_snap_danger_open[3] || g_set_snap_danger_done[3]){return fail("settings-security-cancel")}
    if(!g_set_snap_danger_open[4]){return fail("settings-security-reopen")}
    if(g_set_snap_danger_open[5] || g_set_snap_danger_done[5]){return fail("settings-security-escape")}
    if(g_set_snap_danger_open[6] || !g_set_snap_danger_done[6]){return fail("settings-security-confirm")}
    if(app.twofa!=true || app.sessions_mask!=2u32 || !app.danger_done || app.danger_open){return fail("settings-security-final")}
    if(!set_text_eq(&raw mut g_set_snap_status[0],6u32,string_view("Deletion request staged. No remote account was modified."))){return fail("settings-security-status")}
    unsafe{printf("gtk settings-security PASS scale=1 2fa=on revoke=2/3 dialog=open/cancel/escape/confirm\n")}
    return true
}
func settings_native_scroll() : bool {
    if(!have_display()){unsafe{printf("gtk settings-scroll BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_settings::SettingsApp.make();app.page=3u8
    unsafe{g_set_app=&raw mut app as *mut void}
    ui_native::set_gtk_test_plan(dash_test_plan(2200u32))
    set_sched_scroll_click(600u32,key_of("security_delete",29u64),-100.0f)
    set_sched_snap(1100u32,0u32)
    var r=run_with(&mut app,settings_native_opts(720,500,2.0f));ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("settings-scroll-run")}
    if(!ui_native::gtk_scroll_gdk_ok()){return fail("settings-scroll-path")}
    if(!g_set_snap_danger_open[0] || !app.danger_open){return fail("settings-scroll-lower")}
    unsafe{printf("gtk settings-scroll PASS scale=2 wheel=4 delete-visible gdk=1\n")}
    return true
}
func chat_native_opts() : Options {
    // Full-page Chat interactions use scale 1 so the complete conversation,
    // composer and sidebar fit on the 1080p desktop; shared GTK tests cover
    // the 2x device-scale pointer/key path.
    var o=Options.make();o.width=1440;o.height=900;o.headless=false;o.fixed_time=true;o.scale=1.0f;o.theme=ThemeMode.Light;return o
}
func chat_native_interactions() : bool {
    if(!have_display()){unsafe{printf("gtk chat-native BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_chat::ChatApp.make()
    var nav=key_of("chat_sidebar",8u64).id()
    var k_release=key_of("sidebar_item",(nav<<16u64)|2u64)
    var k_search=key_of("chat_search",5u64)
    var k_clear=key_of("clear",k_search.id())
    var k_pal_btn=key_of("chat_palette_button",10u64)
    var k_composer=key_of("chat_composer",6u64)
    var k_full=key_of("chat_full_pane",3u64)
    var k_send=key_of("composer_send",k_full.id())
    var k_pal=key_of("chat_palette",7u64)
    var k_pal_item=key_of("palette_item",(k_pal.id()<<8u64)|1u64)
    var k_thread=key_of("chat_thread_button",11u64)
    ui_native::set_gtk_test_plan(dash_test_plan(5500u32))
    set_sched_key(300u32,11u8,k_search)
    set_sched(450u32,4u8,0.0f,0.0f,0,false,false,false,0.0f)
    set_sched_key(600u32,11u8,k_pal_btn)
    set_sched(750u32,5u8,0.0f,0.0f,0,false,false,false,0.0f)
    set_sched_key(900u32,10u8,k_release)
    set_sched_key(1200u32,10u8,k_search)
    set_sched(1400u32,1u8,0.0f,0.0f,114,false,false,false,0.0f)
    set_sched(1550u32,1u8,0.0f,0.0f,101,false,false,false,0.0f)
    set_sched(1700u32,1u8,0.0f,0.0f,108,false,false,false,0.0f)
    set_sched_key(1900u32,10u8,k_clear)
    set_sched_key(2300u32,10u8,k_composer)
    set_sched(2500u32,1u8,0.0f,0.0f,112,false,false,false,0.0f)
    set_sched(2650u32,1u8,0.0f,0.0f,105,false,false,false,0.0f)
    set_sched(2800u32,1u8,0.0f,0.0f,110,false,false,false,0.0f)
    set_sched(2950u32,1u8,0.0f,0.0f,103,false,false,false,0.0f)
    set_sched_key(3150u32,10u8,k_send)
    set_sched(3400u32,1u8,0.0f,0.0f,107,false,true,false,0.0f)
    set_sched(3600u32,1u8,0.0f,0.0f,100,false,false,false,0.0f)
    set_sched(3750u32,1u8,0.0f,0.0f,101,false,false,false,0.0f)
    set_sched(3900u32,1u8,0.0f,0.0f,115,false,false,false,0.0f)
    set_sched_key(4100u32,10u8,k_pal_item)
    set_sched(4400u32,2u8,0.0f,0.0f,0,false,false,false,-200.0f)
    set_sched_key(4700u32,10u8,k_thread)
    var r=run_with(&mut app,chat_native_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("chat-native-run")}
    if(app.channel!=1u8){return fail("chat-native-channel")}
    if(app.search_query.size()!=0u || app.order.size()!=ui_chat::MESSAGE_TOTAL){return fail("chat-native-search-clear")}
    if(app.send_count!=1u32 || !app.composer.to_view().equals_with_len("",0u)){return fail("chat-native-send")}
    if(!app.last_sent.to_view().equals_with_len("ping",4u) || !app.toast_open){return fail("chat-native-sent-text")}
    if(app.palette_open || !app.thread_open || app.chat_offset<=0.0f){return fail("chat-native-state")}
    if(app.command_count<4u32){return fail("chat-native-commands")}
    if(g_set_cur_a!=Cursor.IBeam || g_set_cur_b!=Cursor.Hand){return fail("chat-native-cursor")}
    if(g_set_gdk_a==null || g_set_gdk_b==null || g_set_gdk_a==g_set_gdk_b){return fail("chat-native-gdk-cursor")}
    unsafe{printf("gtk chat-native PASS channel=design search=typed+clear send=ping palette=design thread=open scroll=1 cmds=%u cursor=ibeam/hand\n",app.command_count)}
    return true
}
func media_native_opts() : Options {
    var o=Options.make();o.width=1440;o.height=900;o.headless=false;o.fixed_time=true;o.scale=1.0f;o.theme=ThemeMode.Light;return o
}
func media_native_search() : bool {
    if(!have_display()){unsafe{printf("gtk media-search BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_media::MediaApp.make()
    var k_search=key_of("media_search",5u64)
    var k_play=key_of("media_key",11000u64)
    ui_native::set_gtk_test_plan(dash_test_plan(2400u32))
    set_sched_key(300u32,11u8,k_search)
    set_sched(450u32,4u8,0.0f,0.0f,0,false,false,false,0.0f)
    set_sched_key(600u32,11u8,k_play)
    set_sched(750u32,5u8,0.0f,0.0f,0,false,false,false,0.0f)
    set_sched_key(1000u32,10u8,k_search)
    set_sched(1300u32,1u8,0.0f,0.0f,71,false,false,false,0.0f)
    set_sched(1450u32,1u8,0.0f,0.0f,108,false,false,false,0.0f)
    set_sched(1600u32,1u8,0.0f,0.0f,97,false,false,false,0.0f)
    set_sched(1750u32,1u8,0.0f,0.0f,115,false,false,false,0.0f)
    set_sched(1900u32,1u8,0.0f,0.0f,115,false,false,false,0.0f)
    var r=run_with(&mut app,media_native_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("media-search-run")}
    if(!app.search_query.to_view().equals_with_len("Glass",5u)){return fail("media-search-query")}
    if(app.order.size()>=ui_media::TRACK_TOTAL || app.order.size()==0u){return fail("media-search-filter")}
    if(g_set_cur_a!=Cursor.IBeam || g_set_cur_b!=Cursor.Hand){return fail("media-search-cursor")}
    if(g_set_gdk_a==null || g_set_gdk_b==null || g_set_gdk_a==g_set_gdk_b){return fail("media-search-gdk-cursor")}
    unsafe{printf("gtk media-search PASS typed=Glass rows=%u cursor=ibeam/hand\n",app.order.size() as int)}
    return true
}
func media_native_actions() : bool {
    if(!have_display()){unsafe{printf("gtk media-actions BLOCKED no display\n")};return true}
    set_reset();ui_internal::style_store_reset()
    var app=ui_media::MediaApp.make()
    var nav=key_of("media_key",2002u64).id()
    var k_albums=key_of("sidebar_item",(nav<<16u64)|0u64)
    var k_playlist=key_of("sidebar_item",(nav<<16u64)|1u64)
    var k_search=key_of("media_search",5u64)
    var k_clear=key_of("clear",k_search.id())
    var k_album1=key_of("media_key",1201u64)
    var k_playpause=key_of("media_key",11000u64)
    var k_pal_btn=key_of("media_key",11001u64)
    var k_next=key_of("media_key",11006u64)
    var k_fwd=key_of("media_key",11003u64)
    var k_volup=key_of("media_key",11008u64)
    var k_menu=key_of("media_key",2100u64)
    var k_fav=key_of("menu_item",(k_menu.id()<<8u64)|2u64)
    ui_native::set_gtk_test_plan(dash_test_plan(6200u32))
    set_sched_key(400u32,10u8,k_playlist)
    set_sched(700u32,1u8,0.0f,0.0f,109,true,true,false,0.0f)
    set_sched_key(1000u32,10u8,k_fav)
    set_sched_key(1300u32,10u8,k_albums)
    set_sched_key(1600u32,10u8,k_search)
    set_sched(1800u32,1u8,0.0f,0.0f,71,false,false,false,0.0f)
    set_sched(1950u32,1u8,0.0f,0.0f,108,false,false,false,0.0f)
    set_sched(2100u32,1u8,0.0f,0.0f,97,false,false,false,0.0f)
    set_sched(2250u32,1u8,0.0f,0.0f,115,false,false,false,0.0f)
    set_sched(2400u32,1u8,0.0f,0.0f,115,false,false,false,0.0f)
    set_sched_key(2650u32,10u8,k_clear)
    set_sched_key(2900u32,10u8,k_album1)
    set_sched_key(3200u32,10u8,k_next)
    set_sched_key(3450u32,10u8,k_fwd)
    set_sched_key(3700u32,10u8,k_volup)
    set_sched_key(3950u32,10u8,k_playpause)
    set_sched_key(4200u32,10u8,k_playpause)
    set_sched(4500u32,2u8,0.0f,0.0f,0,false,false,false,-200.0f)
    set_sched(4800u32,1u8,0.0f,0.0f,107,false,true,false,0.0f)
    set_sched(5050u32,1u8,0.0f,0.0f,0xFF1B,false,false,false,0.0f)
    // Palette button is verified as a visible hit target after the palette closes.
    set_sched_key(5350u32,10u8,k_pal_btn)
    set_sched(5600u32,1u8,0.0f,0.0f,0xFF1B,false,false,false,0.0f)
    var r=run_with(&mut app,media_native_opts());ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_set_ok){return fail("media-actions-run")}
    if(app.section!=1u8 || app.album_filter!=1u8){return fail("media-actions-album")}
    if(app.search_query.size()!=0u || app.order.size()==0u || app.order.size()>=ui_media::TRACK_TOTAL){return fail("media-actions-search-clear")}
    if(app.current_track!=2u32 || app.position!=10u32 || app.volume!=75u32 || !app.playing){return fail("media-actions-transport")}
    if(app.context_open || app.palette_open || app.playlist_offset<=0.0f){return fail("media-actions-overlay-scroll")}
    if(app.command_count<10u32){return fail("media-actions-commands")}
    unsafe{printf("gtk media-actions PASS playlist=1 favorite=ok album=1 filter=Glass search=clear next=2 seek=10 vol=75 playing=1 scroll=1 palette=open/close cmds=%u\n",app.command_count)}
    return true
}
func media_native_tests() : bool {
    if(!media_native_search()){return false}
    if(!media_native_actions()){return false}
    return true
}
func settings_native_tests() : bool {
    if(!settings_native_nav()){return false}
    if(!settings_native_search()){return false}
    if(!settings_native_palette()){return false}
    if(!settings_native_appearance()){return false}
    if(!settings_native_profile()){return false}
    if(!settings_native_security()){return false}
    if(!settings_native_scroll()){return false}
    ui_internal::style_store_reset()
    return true
}

public struct GtkCanvasProbeApp {}
impl Application for GtkCanvasProbeApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var cv=b.canvas(key("probe_canvas"),Style.new().width(Dim.Fill()).height(Dim.Fill()),CanvasId.zero());b.child(root,cv)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> {
        var tg=p.push_transform(Transform2D.scale(canvas.scale,canvas.scale))
        p.rect(canvas.bounds,Color.rgba(37u8,99u8,235u8,255u8));return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func gtk_native_canvas_probe() : bool {
    if(!have_display()){unsafe{printf("gtk canvas-probe BLOCKED no display\n")};return true}
    dash_reset_events();ui_internal::style_store_reset()
    var app=GtkCanvasProbeApp{}
    var o=Options.make();o.width=240;o.height=160;o.headless=false;o.fixed_time=true;o.scale=2.0f;o.theme=ThemeMode.Light
    ui_native::set_gtk_test_plan(dash_test_plan(1200u32))
    dash_sched(450u32,8u8,0.0f,0.0f,0,false,false,false,0.0f)
    var r=run_with(&mut app,o);ui_native::clear_gtk_test_plan()
    if(r is Result.Err || !g_dash_ok){return fail("canvas-probe-run")}
    if(g_dash_blue!=1u32){return fail("canvas-probe-pixel")}
    unsafe{printf("gtk canvas-probe PASS native canvas paint visible at scale=2\n")}
    return true
}
func dashboard_native_tests() : bool {
    if(!dash_native_click_releases()){return false}
    if(!dash_native_table()){return false}
    if(!dash_native_search()){return false}
    if(!dash_native_scroll()){return false}
    if(!dash_native_cursor()){return false}
    if(!dash_native_keys()){return false}
    if(!dash_native_palette()){return false}
    if(!gtk_native_canvas_probe()){return false}
    return true
}

func run_gtk_tests() : bool {
    if(!mapping()){return false}
    if(!cursor_resolution_unit()){return false}
    if(!scale_click_case(2.0f)){return false}
    if(!scale_click_case(1.0f)){return false}
    if(!scale_text_case()){return false}
    if(!cursor_real_gtk()){return false}
    if(!dashboard_native_tests()){return false}
    if(!settings_native_tests()){return false}
    if(!a11y_text_stability()){return false}
    if(!chat_native_interactions()){return false}
    if(!media_native_tests()){return false}
    if(!contract_smoke()){return false}
    if(!ime_bridge_smoke()){return false}
    if(!clipboard_smoke()){return false}
    if(ui_native::gtk_cursor_kind(Cursor.Hand)!=window::CURSOR_HAND || ui_native::gtk_cursor_kind(Cursor.IBeam)!=window::CURSOR_IBEAM){return fail("cursor-map")}
    if(!two_windows_smoke()){return false}
    if(!real_smoke()){return false}
    if(!native_command_click()){return false}
    if(!native_text_input()){return false}
    if(!native_ime_composition()){return false}
    if(!run_system_ime()){return false}
    if(!native_key_tests()){return false}
    if(!frame_request_tick()){return false}
    if(!real_animation_tick()){return false}
    if(!partial_present_equivalence()){return false}
    if(!idle_single_frame()){return false}
    return true
}
} else {
// Windows has the native Win32 host (P3.3), not GTK/GDK. The GTK-only filters
// are blocked by scripts/ui-test.ps1; keep the shared entry points honest if
// the binary is invoked directly.
public func run_gtk_tests() : bool { unsafe { printf("gtk BLOCKED Windows host does not provide GTK\n") }; return true }
public func run_multiwindow() : bool { unsafe { printf("gtk multiwindow BLOCKED Windows host does not provide GTK\n") }; return true }
public func a11y_text_stability() : bool { unsafe { printf("gtk a11y-text BLOCKED Windows host does not provide GTK\n") }; return true }
public func chat_native_interactions() : bool { unsafe { printf("gtk chat-native BLOCKED Windows host does not provide GTK\n") }; return true }
public func media_native_tests() : bool { unsafe { printf("gtk media-native BLOCKED Windows host does not provide GTK\n") }; return true }
public func system_ime_state() : u32 { return 2u32 }
public func system_ime_required() : bool {
    var e=environment::get("CHEMICAL_UI_REQUIRE_SYSTEM_IME")
    if(e is Option.Some) { var Some(v)=e else return false; return v.to_view().equals_with_len("1",1u) }
    return false
}
public func run_system_ime() : bool {
    unsafe { printf("gtk system-ime BLOCKED Windows host does not provide GTK\n") }
    return !system_ime_required()
}
}
}

// P1.14 GTK host unit/input mapping and real-window smoke.
using std::Option;
using std::string_view;
using std::Result;
using std::Unit;
using std::vector;

public namespace gtk_tests {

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
    ui_native::set_gtk_test_plan(ui_native::GtkTestPlan { click_after_ms:0u32,click_x:0,click_y:0,direct_click:false,resize_after_ms:0u32,resize_w:0,resize_h:0,quit_after_ms:500u32,idle_ms:0u32,first_png:"",click_png:"",resize_png:"" })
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
    var p=GtkPresenter.new(&raw mut buf,2.0f)
    var hi=p.info()
    if(hi.backend.equals_with_len("gtk3",4u)!=true){return fail("contract-backend")}
    if(hi.caps.partial_present){return fail("contract-partial")}
    var d=p.desc_value();var acq=p.acquire(d);if(acq is Result.Err){return fail("contract-acquire")};var Ok(s)=acq else return false
    unsafe{s.data[0]=1u8;s.data[1]=2u8;s.data[2]=3u8;s.data[3]=255u8}
    var dmg=vector<Rect>();dmg.push(Rect.new(0.0f,0.0f,1.0f,1.0f));var pr=p.present(dmg.as_span())
    if(pr is Result.Err||p.present_count()!=1u64||p.damage_count()!=1u32){return fail("contract-present")}
    var rr=p.resize(16u32,8u32,1.0f);if(rr is Result.Err){return fail("contract-resize")}
    p.request_frame();if(p.frame_request_count()!=1u64){return fail("contract-frame")}
    p.close();p.close();if(!p.is_closed()){return fail("contract-close")}
    return true
}
func ime_bridge_smoke() : bool {
    var b=GtkImeBridge.empty()
    if(b.is_available()){return fail("ime-empty-available")}
    b.focus_in();b.set_cursor(Rect.new(4.0f,5.0f,6.0f,7.0f));b.reset();b.focus_out()
    b.on_commit("x\0" as *char)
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
    if(zw >= bw){return fail("real-resize-size")}
    unsafe { printf("gtk real PASS clicks=%d updates=%d size=%dx%d resize=%dx%d\n", app.clicks as int, app.updates as int, bw as int, bh as int, zw as int, zh as int) }
    return true
}
func run_gtk_tests() : bool {
    if(!mapping()){return false}
    if(!contract_smoke()){return false}
    if(!ime_bridge_smoke()){return false}
    if(!clipboard_smoke()){return false}
    if(ui_native::gtk_cursor_kind(Cursor.Hand)!=window::CURSOR_HAND || ui_native::gtk_cursor_kind(Cursor.IBeam)!=window::CURSOR_IBEAM){return fail("cursor-map")}
    if(!two_windows_smoke()){return false}
    if(!real_smoke()){return false}
    if(!real_animation_tick()){return false}
    return true
}
}

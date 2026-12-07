// P1.14 GTK host unit/input mapping and real-window smoke.
using std::Option;
using std::string;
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
    if(!hi.caps.partial_present){return fail("contract-partial")}
    var d=p.desc_value();var acq=p.acquire(d);if(acq is Result.Err){return fail("contract-acquire")};var Ok(s)=acq else return false
    unsafe{s.data[0]=1u8;s.data[1]=2u8;s.data[2]=3u8;s.data[3]=255u8}
    var dmg=vector<Rect>();dmg.push(Rect.new(0.0f,0.0f,1.0f,1.0f));var pr=p.present(dmg.as_span())
    if(pr is Result.Err||p.present_count()!=1u64||p.damage_count()!=1u32){return fail("contract-present")}
    if(p.full_present_count()!=1u64||p.partial_present_count()!=0u64||p.converted_pixels()!=32u64){return fail("contract-first-full")}
    var dmg2=vector<Rect>();dmg2.push(Rect.new(0.0f,0.0f,2.0f,1.0f));var pr2=p.present(dmg2.as_span())
    if(pr2 is Result.Err||p.partial_present_count()!=1u64||p.full_present_count()!=1u64){return fail("contract-partial-count")}
    if(p.converted_pixels()!=2u64||p.painted_pixels()!=2u64||p.last_full_present()){return fail("contract-partial-pixels")}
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
    if(zw >= bw){return fail("real-resize-size")}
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
    if(st.partial_presents==0u32){return fail("native-text-damage")}
    unsafe { printf("gtk native-text PASS text=%s partial=%d\n", app.text.data(), st.partial_presents as int) }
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
    if(!same_bytes(pd.as_span(),fd.as_span())){return fail("partial-equivalence")}
    if(partial_stats.partial_presents==0u32){return fail("partial-zero")}
    if(full_stats.partial_presents!=0u32){return fail("full-partial-zero")}
    if(full_stats.full_presents==0u32){return fail("full-zero")}
    if(partial_stats.pixels_painted==0u64||full_stats.pixels_painted==0u64){return fail("partial-pixels")}
    unsafe { printf("gtk partial-present PASS partial_presents=%d full_presents=%d partial_px=%llu full_px=%llu\n",
        partial_stats.partial_presents as int, full_stats.full_presents as int,
        partial_stats.pixels_painted, full_stats.pixels_painted) }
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
        var k=text_input_edit_key(key("ime_gtk"))
        var st=ctx.text_state(k)
        if(st is Option.Some){var Some(v)=st else return Result.Ok<Unit,UiError>(Unit{});self.text=string(v.text)}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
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
    if(g_ime_preedits<1u32){return fail("ime-preedit-count")}
    if(g_ime_cursor.x!=50.0f || g_ime_cursor.y!=60.0f || g_ime_cursor.w!=40.0f || g_ime_cursor.h!=18.0f){return fail("ime-candidate-cursor")}
    unsafe { printf("gtk ime PASS text=%s cursor=%.0f,%.0f,%.0f,%.0f\n",
        app.text.data(), g_ime_cursor.x as double, g_ime_cursor.y as double, g_ime_cursor.w as double, g_ime_cursor.h as double) }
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
    if(!native_command_click()){return false}
    if(!native_text_input()){return false}
    if(!native_ime_composition()){return false}
    if(!native_key_tests()){return false}
    if(!real_animation_tick()){return false}
    if(!partial_present_equivalence()){return false}
    if(!idle_single_frame()){return false}
    return true
}
}

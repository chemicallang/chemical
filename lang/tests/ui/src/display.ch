// P1.8 display list and Painter recording tests. No rasterization.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using ui_internal::LayoutState;
using ui_internal::DisplayState;
using ui_internal::DisplayCommandKind;
using ui_internal::DisplayList;
using ui_internal::new_painter;
using ui_internal::new_painter_with_text;
using ui_internal::display_build;
using ui_internal::display_command_count;
using ui_internal::display_kind;
using ui_internal::display_rect;
using ui_internal::display_text;
using ui_internal::display_transform;
using ui_internal::display_clip;
using ui_internal::display_opacity;
using ui_internal::display_layer;
using ui_internal::display_z;
using ui_internal::display_baseline;
using ui_internal::display_path_count;
using ui_internal::display_gradient_count;
using ui_internal::display_damage;
using ui_internal::display_serialize;
using ui_internal::RenderBackend;
using ui_internal::RecordingBackend;
using ui_internal::new_layout_state;
using ui_internal::new_layout_context;
using ui_internal::layout_run;
using ui_internal::layout_set_scroll;
using ui_internal::new_view_builder;
using ui_internal::view_root;
using ui_internal::empty_text_context;
using ui_internal::ColorBuffer;
using ui_internal::Rasterizer;
using ui_internal::raster_pixel;

public namespace display_tests {
func close(a : float, b : float) : bool {
    var d = a - b
    if(d < 0.0f) { d = 0.0f - d }
    return d <= 0.5f
}
func fail(name : *char) : bool {
    unsafe { printf("display FAIL %s\n", name) }
    return false
}
func build_node_list(b : &ViewBuilder, st : &LayoutState, theme : &Theme) : u32 {
    var ds = DisplayState.new(512u32)
    var _=display_build(&mut ds,b,st,theme,&empty_text_context(),Size.new(200.0f,100.0f))
    return display_command_count(&ds)
}
func node_commands() : bool {
    var b=new_view_builder(64u32,200.0f,100.0f); var root=view_root(&b)
    var box=b.row(key("box"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)).background(ColorToken.Primary).foreground(ColorToken.OnPrimary).border(Border{width:2.0f,color:ColorToken.Danger}).radius(Radius.SM).shadow(Elevation.Low).opacity(0.5f)); b.child(root,box)
    var t=b.text(key("t"),"A",Style.new().text(TextRole.Body)); b.child(box,t)
    var img=b.image(key("im"),ImageSource.Path("test.png"),Style.new().width(Dim.Px(8.0f)).height(Dim.Px(8.0f))); b.child(box,img)
    var ic=b.icon(key("ic"),IconId.zero(),Style.new().width(Dim.Px(8.0f)).height(Dim.Px(8.0f))); b.child(box,ic)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),200.0f,100.0f); var ls=new_layout_state(64u32); var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(512u32); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(200.0f,100.0f))
    var n=display_command_count(&ds)
    if(n < 8u32) { return fail("command-count") }
    if(display_kind(&ds,0u32) != DisplayCommandKind.TransformPush && display_kind(&ds,0u32) != DisplayCommandKind.LayerPush) {
        // Shadow is first if present; layer/transform may precede.
    }
    var has_shadow=false; var has_round=false; var has_border=false; var has_text=false; var has_image=false; var has_icon=false
    var i=0u32
    while(i<n) {
        var k=display_kind(&ds,i)
        if(k == DisplayCommandKind.Shadow) { has_shadow=true }
        if(k == DisplayCommandKind.RoundedRect) { has_round=true }
        if(k == DisplayCommandKind.Border) { has_border=true }
        if(k == DisplayCommandKind.Text) { has_text=true }
        if(k == DisplayCommandKind.Image) { has_image=true }
        if(k == DisplayCommandKind.Icon) { has_icon=true }
        i=i+1u32
    }
    if(!has_shadow || !has_round || !has_border || !has_text || !has_image || !has_icon) { return fail("command-kinds") }
    // Determinism: rebuilding into a second state yields the same count/order.
    var ds2=DisplayState.new(512u32); var _n2=display_build(&mut ds2,&b,&ls,&theme,&empty_text_context(),Size.new(200.0f,100.0f))
    if(display_command_count(&ds2) != n) { return fail("determinism-count") }
    i=0u32; while(i<n) { if(display_kind(&ds2,i) != display_kind(&ds,i)) { return fail("determinism-order") }; i=i+1u32 }
    return true
}
func per_side_borders() : bool {
    var b=new_view_builder(64u32,200.0f,100.0f); var root=view_root(&b)
    var ps=Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f))
    ps=ps.border_top(Border{width:2.0f,color:ColorToken.Danger})
    ps=ps.border_left(Border{width:3.0f,color:ColorToken.Primary})
    var box=b.row(key("psbox"),ps); b.child(root,box)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),200.0f,100.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(64u32); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(200.0f,100.0f))
    var n=display_command_count(&ds)
    var top=false; var left=false; var right=false; var bottom=false; var uniform=false
    var i=0u32
    while(i<n) {
        var k=display_kind(&ds,i)
        if(k == DisplayCommandKind.Border) { uniform=true }
        if(k == DisplayCommandKind.Rect) {
            var r=display_rect(&ds,i)
            if(close(r.x,0.0f) && close(r.y,0.0f) && close(r.w,100.0f) && close(r.h,2.0f)) { top=true }
            if(close(r.x,0.0f) && close(r.y,2.0f) && close(r.w,3.0f) && close(r.h,48.0f)) { left=true }
            if(close(r.x,97.0f)) { right=true }
            if(close(r.y,48.0f)) { bottom=true }
        }
        i=i+1u32
    }
    if(uniform || !top || !left || right || bottom) { return fail("per-side-paint") }
    return true
}
func clip_transform_layers() : bool {
    var b=new_view_builder(64u32,100.0f,100.0f); var root=view_root(&b)
    var sc=b.scroll(key("sc"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)),Axis.Vertical); b.child(root,sc)
    var c=b.row(key("c"),Style.new().width(Dim.Px(20.0f)).height(Dim.Px(20.0f)).background(ColorToken.Surface)); b.child(sc,c)
    b.transform(c,Transform2D.translate(5.0f,6.0f))
    var ov=b.overlay(key("ov"),OverlayLayer.Dialog,Option.Some(root)); b.child(root,ov); b.style(ov,Style.new().width(Dim.Px(10.0f)).height(Dim.Px(10.0f)).background(ColorToken.Danger).z(7i32))
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),100.0f,100.0f); var ls=new_layout_state(64u32); var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(512u32); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,100.0f))
    var clip_found=false; var tr_found=false; var layer_found=false; var i=0u32
    while(i<display_command_count(&ds)) {
        var k=display_kind(&ds,i)
        if(k == DisplayCommandKind.ClipPush) { clip_found=true }
        if(k == DisplayCommandKind.TransformPush) { tr_found=true }
        if(k == DisplayCommandKind.LayerPush) { if(display_layer(&ds,i) == OverlayLayer.Dialog as u8) { layer_found=true } }
        i=i+1u32
    }
    if(!clip_found || !tr_found || !layer_found) { return fail("stack-commands") }
    return true
}
func painter_records() : bool {
    var theme=Theme.light(); var ds=DisplayState.new(256u32)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(100.0f,50.0f)))
    p.rect(Rect.new(0.0f,0.0f,10.0f,10.0f),Color.new(1u8,2u8,3u8))
    p.rounded_rect(Rect.new(1.0f,1.0f,10.0f,10.0f),2.0f,Color.new(1u8,1u8,1u8))
    p.border(Rect.new(0.0f,0.0f,10.0f,10.0f),2.0f,1.0f,Color.new(0u8,0u8,0u8))
    p.line(Point{x:0.0f,y:0.0f},Point{x:10.0f,y:10.0f},1.0f,Color.new(0u8,0u8,0u8))
    var path=Path{commands:vector<PathCommand>(),fill_rule:0u8}; path.commands.push(PathCommand.MoveTo(Point{x:0.0f,y:0.0f})); path.commands.push(PathCommand.LineTo(Point{x:1.0f,y:1.0f})); p.path(&path,Color.new(0u8,0u8,0u8))
    var stops=vector<GradientStop>(); stops.push(GradientStop{offset:0.0f,color:Color.new(0u8,0u8,0u8)}); stops.push(GradientStop{offset:1.0f,color:Color.new(255u8,255u8,255u8)})
    p.gradient_rect(Rect.new(0.0f,0.0f,10.0f,10.0f),Gradient.Linear(Point{x:0.0f,y:0.0f},Point{x:10.0f,y:0.0f},stops))
    p.shadow(Rect.new(0.0f,0.0f,10.0f,10.0f),2.0f,Shadow{x:0.0f,y:1.0f,blur:2.0f,spread:0.0f,color:Color.new(0u8,0u8,0u8)})
    p.image(ImageHandle.zero(),Rect.new(0.0f,0.0f,10.0f,10.0f),ImageFit.None)
    p.text("A",Point{x:0.0f,y:10.0f},theme.text(TextRole.Body),Color.new(0u8,0u8,0u8))
    {
        var g=p.push_clip(Rect.new(0.0f,0.0f,50.0f,50.0f),0.0f)
        p.rect(Rect.new(0.0f,0.0f,5.0f,5.0f),Color.new(0u8,0u8,0u8))
    }
    {
        var g=p.push_opacity(0.5f)
        p.rect(Rect.new(0.0f,0.0f,5.0f,5.0f),Color.new(0u8,0u8,0u8))
    }
    {
        var g=p.push_transform(Transform2D.translate(1.0f,2.0f))
        p.rect(Rect.new(0.0f,0.0f,5.0f,5.0f),Color.new(0u8,0u8,0u8))
    }
    if(display_command_count(&ds) < 16u32 || display_path_count(&ds) != 1u32 || display_gradient_count(&ds) != 1u32) { return fail("painter-commands") }
    return true
}
func build_10k() : ViewBuilder {
    var b=new_view_builder(10064u32,200000.0f,100.0f); var root=view_root(&b)
    var row=b.row(key("r"),Style.new().width(Dim.Px(200000.0f)).height(Dim.Px(20.0f))); b.child(root,row)
    var i=0u32
    while(i<10000u32) { var c=b.row(key_of("c",i as u64),Style.new().width(Dim.Px(1.0f)).height(Dim.Px(1.0f)).background(ColorToken.Primary)); b.child(row,c); i=i+1u32 }
    return b
}
func is_llvm() : bool { var e=environment::get("CHEMICAL_UI_TEST_BACKEND"); if(e is Option.Some){var Some(v)=e else return false; return v.to_view().equals_with_len("llvm",4u)}; return false }
func is_release() : bool { var e=environment::get("CHEMICAL_UI_RELEASE"); if(e is Option.Some){var Some(v)=e else return false; return v.to_view().equals_with_len("1",1u)}; return false }
func sorted5(a:*mut i64) { var i=0; while(i<5){var j=i+1; while(j<5){ if(unsafe(a[j])<unsafe(a[i])){var t=unsafe(a[i]);unsafe{a[i]=unsafe(a[j]);a[j]=t}}; j=j+1}; i=i+1} }
func perf_display() : bool {
    var b=build_10k(); var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),200000.0f,100.0f); var ls=new_layout_state(10064u32); var _=layout_run(&mut ls,&b,&ctx,&theme)
    var times : [5]i64
    var i=0
    while(i<5) {
        var ds=DisplayState.new(10064u32)
        var start=std::chrono::Instant.now()
        var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(200000.0f,100.0f))
        times[i]=start.elapsed().as_micros()
        i=i+1
    }
    sorted5(&raw mut times[0])
    unsafe { printf("display 10k_us p50=%ld p95=%ld\n", times[2], times[4]) }
    if(is_llvm() && (times[2] > 3000i64 || times[4] > 7000i64)) { return fail("display-gate") }
    return true
}
func backend_damage() : bool {
    var b=new_view_builder(64u32,100.0f,100.0f); var root=view_root(&b)
    var box=b.row(key("box"),Style.new().width(Dim.Px(20.0f)).height(Dim.Px(20.0f)).background(ColorToken.Primary)); b.child(root,box)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),100.0f,100.0f); var ls=new_layout_state(64u32); var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,100.0f))
    var dmg=display_damage(&ds,Size.new(100.0f,100.0f),false)
    if(dmg.size() == 0u) { return fail("damage-empty") }
    var backend=RecordingBackend.make()
    var sub=backend.submit(&ds.list,dmg.as_span())
    if(sub is Result.Err || backend.submits != 1u32 || backend.last_commands == 0u32 || backend.last_damage.size() == 0u32) { return fail("backend-submit") }
    var pres=backend.present()
    if(pres is Result.Err || backend.presents != 1u32) { return fail("backend-present") }
    backend.resize(100u32,100u32); backend.device_lost()
    if(backend.resizes != 1u32 || backend.lost != 1u32) { return fail("backend-hooks") }
    if(display_damage(&ds,Size.new(100.0f,100.0f),true).size() != 1u32) { return fail("damage-full") }
    return true
}
func scene_build(id : u32) : DisplayState {
    var b=new_view_builder(64u32,100.0f,100.0f); var root=view_root(&b)
    var bg = ColorToken.Primary
    if(id % 3u == 0u) { bg = ColorToken.Secondary }
    if(id % 3u == 1u) { bg = ColorToken.Success }
    var box=b.row(key("scene"),Style.new().width(Dim.Px(80.0f)).height(Dim.Px(60.0f)).background(bg).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.SM)); b.child(root,box)
    if(id % 2u == 0u) { var t=b.text(key("t"),"Scene",Style.new().text(TextRole.Body)); b.child(box,t) }
    if(id % 4u == 0u) { var im=b.image(key("im"),ImageSource.Path("scene.png"),Style.new().width(Dim.Px(8.0f)).height(Dim.Px(8.0f))); b.child(box,im) }
    if(id % 5u == 0u) { var ov=b.overlay(key("ov"),OverlayLayer.Dialog,Option.Some(root)); b.child(root,ov); b.style(ov,Style.new().width(Dim.Px(10.0f)).height(Dim.Px(10.0f)).background(ColorToken.Danger).z((id as i32))) }
    if(id % 6u == 0u) { b.transform(box,Transform2D.translate(1.0f,2.0f)) }
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),100.0f,100.0f); var ls=new_layout_state(64u32); var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(256u32); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,100.0f))
    if(id % 7u == 0u) {
        var th=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut th,Size.new(100.0f,100.0f)))
        var path=Path{commands:vector<PathCommand>(),fill_rule:0u8}; path.commands.push(PathCommand.MoveTo(Point{x:0.0f,y:0.0f})); path.commands.push(PathCommand.LineTo(Point{x:5.0f,y:5.0f})); p.path(&path,Color.new(1u8,2u8,3u8))
        var stops=vector<GradientStop>(); stops.push(GradientStop{offset:0.0f,color:Color.new(0u8,0u8,0u8)}); stops.push(GradientStop{offset:1.0f,color:Color.new(255u8,255u8,255u8)})
        p.gradient_rect(Rect.new(0.0f,0.0f,10.0f,10.0f),Gradient.Linear(Point{x:0.0f,y:0.0f},Point{x:10.0f,y:0.0f},stops))
    }
    return ds
}
func scenes() : bool {
    var update=false
    var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS")
    if(e is Option.Some) { var Some(v)=e else return false; update = v.to_view().equals_with_len("1",1u) }
    var i=0u32
    while(i<20u32) {
        var ds=scene_build(i); var text=display_serialize(&ds)
        var full = string("lang/tests/ui/fixtures/display/scene")
        if(i < 9u32) { full.append('0') }
        full.append_integer((i + 1u32) as int)
        full.append_view(".dl.txt")
        var p=path::PathBuf.from(std::str.make_view(full.to_view()))
        if(update) { var wr=fs::write(&p.as_path(),text.to_view().as_bytes()); if(wr is Result.Err){return fail("scene-write")} }
        else {
            var rd=fs::read_to_string(&p.as_path())
            if(rd is Result.Err){ return fail("scene-read") }
            var Ok(want)=rd else return false
            if(!want.to_view().equals(&text.to_view())){ return fail("scene-mismatch") }
        }
        i=i+1u32
    }
    return true
}
// Scrollbars are overlay paint: the layout pass owns the geometry and the
// display pass emits two rounded rects (track, then thumb) per overflowing axis.
func scrollbar_count(ds : &DisplayState, vertical : bool) : u32 {
    var count = 0u32
    var i = 0u32
    while(i < display_command_count(ds)) {
        if(display_kind(ds, i) == DisplayCommandKind.RoundedRect) {
            var r = display_rect(ds, i)
            if(vertical) { if(close(r.w, 6.0f)) { count = count + 1u32 } }
            else { if(close(r.h, 6.0f)) { count = count + 1u32 } }
        }
        i = i + 1u32
    }
    return count
}
func last_scrollbar(ds : &DisplayState, vertical : bool) : Rect {
    var out = Rect.zero()
    var i = 0u32
    while(i < display_command_count(ds)) {
        if(display_kind(ds, i) == DisplayCommandKind.RoundedRect) {
            var r = display_rect(ds, i)
            if(vertical) { if(close(r.w, 6.0f)) { out = r } }
            else { if(close(r.h, 6.0f)) { out = r } }
        }
        i = i + 1u32
    }
    return out
}
func scrollbar_vertical() : bool {
    var b=new_view_builder(64u32,100.0f,50.0f); var root=view_root(&b)
    var sc=b.scroll(key("sc"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)),Axis.Vertical); b.child(root,sc)
    var content=b.column(key("content"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(200.0f)).background(ColorToken.Primary)); b.child(sc,content)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),100.0f,50.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32); ds.hover_key=Option.Some<Key>(key("sc")); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,50.0f))
    if(scrollbar_count(&ds,true) != 2u32) { return fail("scrollbar-v-count") }
    if(scrollbar_count(&ds,false) != 0u32) { return fail("scrollbar-v-extra") }
    var thumb=last_scrollbar(&ds,true)
    if(!close(thumb.w,6.0f) || thumb.h < 20.0f || thumb.h >= 50.0f) { return fail("scrollbar-v-thumb") }
    if(!close(thumb.x,94.0f) || !close(thumb.y,0.0f)) { return fail("scrollbar-v-start") }
    // Scrolling to the end must move the thumb, not resize it.
    layout_set_scroll(&mut ls,key("sc"),Point{x:0.0f,y:150.0f}); var _2=layout_run(&mut ls,&b,&ctx,&theme)
    var ds2=DisplayState.new(128u32); ds2.hover_key=Option.Some<Key>(key("sc")); var _3=display_build(&mut ds2,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,50.0f))
    var moved=last_scrollbar(&ds2,true)
    if(!(moved.y > thumb.y + 1.0f)) { return fail("scrollbar-v-move") }
    if(!close(moved.h,thumb.h) || !close(moved.y + moved.h,50.0f)) { return fail("scrollbar-v-end") }
    return true
}
func scrollbar_none() : bool {
    var b=new_view_builder(64u32,100.0f,50.0f); var root=view_root(&b)
    var sc=b.scroll(key("sc"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)),Axis.Both); b.child(root,sc)
    var content=b.column(key("content"),Style.new().width(Dim.Px(80.0f)).height(Dim.Px(20.0f))); b.child(sc,content)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),100.0f,50.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,50.0f))
    if(scrollbar_count(&ds,true) != 0u32 || scrollbar_count(&ds,false) != 0u32) { return fail("scrollbar-none") }
    return true
}
func scrollbar_hidden_until_hover() : bool {
    var b=new_view_builder(64u32,100.0f,50.0f); var root=view_root(&b)
    var sc=b.scroll(key("sc"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)),Axis.Vertical); b.child(root,sc)
    var content=b.column(key("content"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(200.0f))); b.child(sc,content)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),100.0f,50.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,50.0f))
    // Overlay bars must not cover content in a static frame.
    if(scrollbar_count(&ds,true) != 0u32) { return fail("scrollbar-hidden") }
    ds.hover_key=Option.Some<Key>(key("sc"))
    var ds2=DisplayState.new(128u32); ds2.hover_key=Option.Some<Key>(key("sc")); var _2=display_build(&mut ds2,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,50.0f))
    if(scrollbar_count(&ds2,true) != 2u32) { return fail("scrollbar-hover") }
    return true
}
func scrollbar_both_axes() : bool {
    var b=new_view_builder(64u32,100.0f,50.0f); var root=view_root(&b)
    var sc=b.scroll(key("sc"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)),Axis.Both); b.child(root,sc)
    var content=b.column(key("content"),Style.new().width(Dim.Px(300.0f)).height(Dim.Px(200.0f))); b.child(sc,content)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),100.0f,50.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32); ds.hover_key=Option.Some<Key>(key("sc")); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,50.0f))
    if(scrollbar_count(&ds,true) != 2u32 || scrollbar_count(&ds,false) != 2u32) { return fail("scrollbar-both-count") }
    var v=last_scrollbar(&ds,true); var h=last_scrollbar(&ds,false)
    if(!close(v.w,6.0f) || v.h < 20.0f || !close(v.x,94.0f)) { return fail("scrollbar-both-v") }
    if(!close(h.h,6.0f) || h.w < 20.0f || !close(h.y,44.0f)) { return fail("scrollbar-both-h") }
    return true
}
func edit_overlay_transform() : bool {
    var b=new_view_builder(128u32,240.0f,80.0f);var root=view_root(&b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    b.transform(root,Transform2D.scale(2.0f,2.0f))
    var k=key_of("overlay_field",1u64)
    var n=text_input(&mut b,k,TextInputProps.make("Field","abc",CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"","","","","",64u32,false,false,false,false,false,false,false,"overlay-field"))
    b.child(root,n)
    var theme=Theme.light();var ctx=new_layout_context(empty_text_context(),240.0f,80.0f);var ls=new_layout_state(128u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ek=text_input_edit_key(k)
    var rr=ui_internal::layout_rect_for_key(&ls,ek);var Some(nr)=rr else return fail("overlay-node")
    var er=edit_new("abc");if(er is Result.Err){return fail("overlay-model")};var Ok(em)=er else return false
    var ds=DisplayState.new(64u32)
    var before=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(240.0f,80.0f))
    unsafe(display_edit_overlay(&raw mut ds,&b,&ls,&empty_text_context(),&theme,ek,&em,true))
    var after=display_command_count(&ds)
    if(after<=before){return fail("overlay-no-caret")}
    var ci=after-1u32
    if(display_kind(&ds,ci)!=DisplayCommandKind.Rect){return fail("overlay-kind")}
    var tr=display_transform(&ds,ci)
    if(!close(tr.m[0],2.0f)||!close(tr.m[3],2.0f)){return fail("overlay-caret-transform")}
    var cr=display_rect(&ds,ci)
    if(cr.x<nr.x-1.0f||cr.x>nr.x2()+1.0f||cr.y<nr.y-1.0f||cr.y>nr.y2()+1.0f){return fail("overlay-caret-bounds")}
    return true
}
func rect_inside(a : Rect, b : Rect) : bool {
    return a.x >= b.x - 1.0f && a.y >= b.y - 1.0f && a.x2() <= b.x2() + 1.0f && a.y2() <= b.y2() + 1.0f
}
// The field clip may be taller than the text line box, but it must never be
// wider than the text box and must cover it vertically.
func clip_field_ok(c : Rect, t : Rect) : bool {
    if(c.x < t.x - 1.0f || c.x2() > t.x2() + 1.0f) { return false }
    if(c.y > t.y + 1.0f || c.y2() < t.y2() - 1.0f) { return false }
    return true
}
func find_text_cmd(ds : &DisplayState, t : string_view) : i32 {
    var i = 0u32
    while(i < display_command_count(ds)) {
        if(display_kind(ds, i) == DisplayCommandKind.Text) {
            var o = display_text(ds, i)
            if(o is Option.Some) {
                var Some(s) = o else return -1i32
                if(s.equals(&t)) { return i as i32 }
            }
        }
        i = i + 1u32
    }
    return -1i32
}
// A long value in a narrow single-line field must stay inside the field:
// the static text is clipped, the edit overlay (selection/caret/underline) is
// clipped, and the text scrolls horizontally so the caret stays visible.
func edit_overlay_clip() : bool {
    var b=new_view_builder(128u32,240.0f,80.0f); var root=view_root(&b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var k=key_of("clip_field",7u64)
    var value=string_view("the quick brown fox jumps over the lazy dog")
    var n=text_input(&mut b,k,TextInputProps.make("Field",value,CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"","","","","",0u32,false,false,false,false,false,false,false,"clip-field"))
    b.child(root,n)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),240.0f,80.0f); var ls=new_layout_state(128u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ek=text_input_edit_key(k)
    var rr=ui_internal::layout_rect_for_key(&ls,ek); var Some(nr)=rr else return fail("clip-node")
    var ds=DisplayState.new(256u32)
    var before=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(240.0f,80.0f))
    var ti=find_text_cmd(&ds,value)
    if(ti<0){return fail("clip-static-text")}
    var cl=display_clip(&ds,ti as u32)
    if(cl is Option.None){return fail("clip-static-none")}
    var Some(sc)=cl else return false
    if(!clip_field_ok(sc,nr)){return fail("clip-static-bounds")}
    var text_before=display_rect(&ds,ti as u32)
    var er=edit_new(value); if(er is Result.Err){return fail("clip-model")}; var Ok(em)=er else return false
    em.caret=value.size() as u32; em.anchor=em.caret
    unsafe(display_edit_overlay(&raw mut ds,&b,&ls,&empty_text_context(),&theme,ek,&em,true))
    var after=display_command_count(&ds)
    var i=before
    while(i<after) {
        if(display_kind(&ds,i)==DisplayCommandKind.Rect) {
            var oc=display_clip(&ds,i)
            if(oc is Option.None){return fail("clip-overlay-none")}
            var Some(ocv)=oc else return false
            if(!clip_field_ok(ocv,nr)){return fail("clip-overlay-bounds")}
            var orr=display_rect(&ds,i)
            if(orr.x<nr.x-1.0f || orr.x>nr.x2()+1.0f){return fail("clip-overlay-rect")}
        }
        i=i+1u32
    }
    // Caret at the end: text origin moved left and the last glyph is visible.
    var text_after=display_rect(&ds,ti as u32)
    if(!(text_after.x < text_before.x - 1.0f)){return fail("clip-scroll-left")}
    // Selection highlight is clipped too.
    em.anchor=0u32; em.caret=value.size() as u32
    unsafe(display_edit_overlay(&raw mut ds,&b,&ls,&empty_text_context(),&theme,ek,&em,true))
    var j=after
    var sel_count=0u32
    while(j<display_command_count(&ds)) {
        if(display_kind(&ds,j)==DisplayCommandKind.Rect) {
            sel_count=sel_count+1u32
            var sc2=display_clip(&ds,j)
            if(sc2 is Option.None){return fail("clip-sel-none")}
            var Some(scv)=sc2 else return false
            if(!clip_field_ok(scv,nr)){return fail("clip-sel-bounds")}
        }
        j=j+1u32
    }
    if(sel_count==0u32){return fail("clip-sel-empty")}
    // Fresh build with caret at the start: no scroll, the beginning is shown.
    var ds2=DisplayState.new(256u32)
    var _b2=display_build(&mut ds2,&b,&ls,&theme,&empty_text_context(),Size.new(240.0f,80.0f))
    var er2=edit_new(value); if(er2 is Result.Err){return fail("clip-model2")}; var Ok(em2)=er2 else return false
    em2.caret=0u32; em2.anchor=0u32
    unsafe(display_edit_overlay(&raw mut ds2,&b,&ls,&empty_text_context(),&theme,ek,&em2,true))
    var ti2=find_text_cmd(&ds2,value)
    if(ti2<0){return fail("clip-static2")}
    var text_zero=display_rect(&ds2,ti2 as u32)
    if(!close(text_zero.x,text_before.x)){return fail("clip-scroll-home")}
    return true
}
func glyph_max_x(ds : &DisplayState) : float {
    var m = -1000000.0f; var i = 0u32
    while(i < ui_internal::display_glyph_count(ds)) {
        var x = ui_internal::display_glyph_x(ds, i)
        if(x > m) { m = x }
        i = i + 1u32
    }
    return m
}
func glyph_min_x(ds : &DisplayState) : float {
    var m = 1000000.0f; var i = 0u32
    while(i < ui_internal::display_glyph_count(ds)) {
        var x = ui_internal::display_glyph_x(ds, i)
        if(x < m) { m = x }
        i = i + 1u32
    }
    return m
}
// Real font: the glyphs themselves move left when the caret is at the end,
// and nothing paints past the field's right edge.
func edit_overlay_scroll_glyphs() : bool {
    var fset=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fset,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return fail("glyph-font")}
    var tctx=unsafe(ui_internal::text_context_from_set(&raw mut fset))
    var b=new_view_builder(128u32,240.0f,80.0f); var root=view_root(&b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var k=key_of("glyph_field",9u64)
    var value=string_view("the quick brown fox jumps over the lazy dog")
    var n=text_input(&mut b,k,TextInputProps.make("Field",value,CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"","","","","",0u32,false,false,false,false,false,false,false,"glyph-field"))
    b.child(root,n)
    var theme=Theme.light(); var ctx=new_layout_context(tctx,240.0f,80.0f); var ls=new_layout_state(128u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ek=text_input_edit_key(k)
    var rr=ui_internal::layout_rect_for_key(&ls,ek); var Some(nr)=rr else return fail("glyph-node")
    var ds=DisplayState.new(256u32)
    var _before=display_build(&mut ds,&b,&ls,&theme,&tctx,Size.new(240.0f,80.0f))
    if(ui_internal::display_glyph_count(&ds)==0u32){return fail("glyph-none")}
    var max_before=glyph_max_x(&ds)
    if(!(max_before > nr.x2())){return fail("glyph-overflow")}
    var er=edit_new(value); if(er is Result.Err){return fail("glyph-model")}; var Ok(em)=er else return false
    em.caret=value.size() as u32; em.anchor=em.caret
    unsafe(display_edit_overlay(&raw mut ds,&b,&ls,&tctx,&theme,ek,&em,true))
    if(glyph_max_x(&ds) > nr.x2()+2.0f){return fail("glyph-clipped")}
    if(!(glyph_min_x(&ds) < nr.x)){return fail("glyph-scrolled")}
    return true
}
func shadow_extent() : bool {
    var ds=DisplayState.new(8u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(160.0f,160.0f)))
    p.shadow(Rect.new(40.0f,40.0f,40.0f,40.0f),0.0f,Shadow{x:0.0f,y:12.0f,blur:24.0f,spread:0.0f,color:Color.rgba(0u8,0u8,0u8,255u8)})
    var buf=ColorBuffer.new(160u32,160u32); var r=unsafe(Rasterizer.new(&raw mut buf)); var st=r.render(&ds.list)
    if(st.drawn==0u32){return fail("shadow-draw")}
    // CSS blur 24 is ~2 sigma: the falloff reaches ~36 px past the box, not
    // the 72 px of treating blur as sigma. With the 12 px y offset the shadow
    // starts around y=16 above the box.
    if(raster_pixel(&buf,60u32,10u32).a!=0u8){return fail("shadow-extent-above")}
    if(raster_pixel(&buf,60u32,100u32).a==0u8){return fail("shadow-extent-below")}
    return true
}
func canvas_splice_clip() : bool {
    var b=new_view_builder(64u32,100.0f,100.0f); var root=view_root(&b)
    var sc=b.scroll(key("sc"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)),Axis.Vertical); b.child(root,sc)
    var content=b.column(key("content"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(200.0f))); b.child(sc,content)
    var cv=b.canvas(key("cv"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(100.0f)),CanvasId.zero()); b.child(content,cv)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),100.0f,100.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32)
    var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,100.0f))
    var before=display_command_count(&ds)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(100.0f,100.0f)))
    p.rect(Rect.new(0.0f,0.0f,100.0f,100.0f),Color.rgba(1u8,2u8,3u8,255u8))
    ds.canvas_ranges.push(before); ds.canvas_ranges.push(display_command_count(&ds))
    ds.canvas_paint_keys.push(unsafe(ds.canvas_marker_keys.get_ptr(0u)[0]))
    ui_internal::display_splice_canvas(&mut ds,before)
    var i=0u32
    while(i<display_command_count(&ds)) {
        if(display_kind(&ds,i)==DisplayCommandKind.Rect) {
            var cc=ds.list.commands.get_ptr(i as size_t)
            var cr=unsafe(cc.color.r); var cg=unsafe(cc.color.g); var cb=unsafe(cc.color.b)
            if(cr==1u8 && cg==2u8 && cb==3u8) {
                // The canvas marker sits under the scroll clip; spliced paint
                // must inherit it or the canvas draws over later chrome.
                if(!unsafe(cc.has_clip)) { return fail("canvas-splice-clip") }
                if(unsafe(cc.clip.h) > 50.5f) { return fail("canvas-splice-clip-bounds") }
                return true
            }
        }
        i=i+1u32
    }
    return fail("canvas-splice-missing")
}
// Two canvases in one screen: each marker must receive its own paint range.
// Both use CanvasId.zero(); `same_key` also reuses one key, which the old
// key-id identity could not tell apart.
func canvas_splice_two(same_key : bool) : bool {
    var b=new_view_builder(64u32,200.0f,100.0f); var root=view_root(&b)
    var col=b.column(key("col"),Style.new().width(Dim.Px(200.0f)).height(Dim.Px(100.0f))); b.child(root,col)
    var k1=key("one"); var k2=key("two")
    if(same_key) { k2=key("one") }
    b.child(col,b.canvas(k1,Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)),CanvasId.zero()))
    b.child(col,b.canvas(k2,Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)),CanvasId.zero()))
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),200.0f,100.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32)
    var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(200.0f,100.0f))
    if(ds.canvas_marker_keys.size()!=2u32) { return fail("canvas-two-markers") }
    var before=display_command_count(&ds)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(200.0f,100.0f)))
    var i=0u32
    while(i<2u32) {
        var start=display_command_count(&ds)
        p.rect(Rect.new(0.0f,(i as float)*50.0f,100.0f,50.0f),Color.rgba((i+1u32) as u8,0u8,0u8,255u8))
        ds.canvas_ranges.push(start); ds.canvas_ranges.push(display_command_count(&ds))
        ds.canvas_paint_keys.push(unsafe(ds.canvas_marker_keys.get_ptr(i as size_t)[0]))
        i=i+1u32
    }
    ui_internal::display_splice_canvas(&mut ds,before)
    var seen1=false; var seen2=false; var extra=0u32
    i=0u32
    while(i<display_command_count(&ds)) {
        if(display_kind(&ds,i)==DisplayCommandKind.Rect) {
            var cc=ds.list.commands.get_ptr(i as size_t)
            var cr=unsafe(cc.color.r)
            if(cr==1u8) { if(seen1) { extra=extra+1u32 }; seen1=true }
            else if(cr==2u8) { if(seen2) { extra=extra+1u32 }; seen2=true }
        }
        i=i+1u32
    }
    if(!seen1 || !seen2 || extra!=0u32) { return fail("canvas-two-splice") }
    return true
}
// Regression: `Style.background_gradient` must reach the display list and the
// rasterizer, not just resolve into ResolvedStyle. A horizontal two-stop
// gradient must paint the node and vary left-to-right.
func gradient_background_paints() : bool {
    var b=new_view_builder(64u32,200.0f,100.0f); var root=view_root(&b)
    var box=b.row(key("grad"),Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)).background_gradient(GradientBackground.horizontal(ColorToken.Primary, ColorToken.Chart4))); b.child(root,box)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),200.0f,100.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32); var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(200.0f,100.0f))
    if(display_gradient_count(&ds) != 1u32) { return fail("gradient-command") }
    var has_gradient=false; var i=0u32
    while(i<display_command_count(&ds)) { if(display_kind(&ds,i)==DisplayCommandKind.Gradient) { has_gradient=true }; i=i+1u32 }
    if(!has_gradient) { return fail("gradient-kind") }
    var buf=ColorBuffer.new(200u32,100u32); var r=unsafe(Rasterizer.new(&raw mut buf)); var st=r.render(&ds.list)
    if(st.drawn==0u32) { return fail("gradient-draw") }
    var left=raster_pixel(&buf,10u32,25u32); var right=raster_pixel(&buf,90u32,25u32)
    if(left.a==0u8 || right.a==0u8) { return fail("gradient-pixels") }
    if(left.r==right.r && left.g==right.g && left.b==right.b) { return fail("gradient-stops") }
    return true
}
// The progress-arc primitive strokes a ring segment: the ring is painted while
// the centre stays empty.
func painter_progress_arc() : bool {
    var theme=Theme.light(); var ds=DisplayState.new(64u32)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(100.0f,100.0f)))
    p.progress_arc(Point.new(50.0f,50.0f),40.0f,8.0f,0.68f,Color.new(37u8,99u8,235u8))
    if(display_path_count(&ds) != 1u32) { return fail("progress-arc-path") }
    var buf=ColorBuffer.new(100u32,100u32); var r=unsafe(Rasterizer.new(&raw mut buf)); var st=r.render(&ds.list)
    if(st.drawn==0u32) { return fail("progress-arc-draw") }
    if(raster_pixel(&buf,90u32,50u32).a==0u8) { return fail("progress-arc-ring") }
    if(raster_pixel(&buf,50u32,50u32).a!=0u8) { return fail("progress-arc-center") }
    return true
}
// Dashed rounded border: paints alternating dash/gap runs along the perimeter,
// honors corner radius (corner pixels stay empty), and leaves the interior
// untouched.
func painter_dashed_border() : bool {
    var theme=Theme.light(); var ds=DisplayState.new(64u32)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(80.0f,40.0f)))
    p.dashed_border(Rect.new(4.0f,4.0f,72.0f,32.0f),8.0f,1.0f,3.0f,2.0f,Color.rgba(255u8,0u8,0u8,255u8))
    if(display_path_count(&ds) != 1u32) { return fail("dashed-border-path") }
    var buf=ColorBuffer.new(80u32,40u32); var r=unsafe(Rasterizer.new(&raw mut buf)); var st=r.render(&ds.list)
    if(st.drawn==0u32) { return fail("dashed-border-draw") }
    var on=0u32; var off=0u32
    var x=16u32
    while(x<64u32) {
        var px=raster_pixel(&buf,x,4u32)
        if(px.a>128u8 && px.r>128u8 && px.g<80u8) { on=on+1u32 } else { off=off+1u32 }
        x=x+1u32
    }
    if(on<8u32 || off<4u32) { return fail("dashed-border-pattern") }
    var mid=raster_pixel(&buf,40u32,20u32)
    if(mid.a!=0u8) { return fail("dashed-border-interior") }
    var corner=raster_pixel(&buf,4u32,4u32)
    if(corner.a!=0u8) { return fail("dashed-border-radius") }
    return true
}
func painter_text_measure() : bool {
    var theme = Theme.light()
    var ds = DisplayState.new(64u32)
    var style = theme.text(TextRole.Body)
    style.size = 20.0f
    style.line_height = 1.2f
    var p = unsafe(new_painter(&raw mut ds.list, &raw mut theme, Size.new(100.0f, 50.0f)))
    if(!close(p.text_width("iiii", style), 4.0f * 20.0f * 0.56f)) { return fail("fallback-measure") }
    var fset = ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fset, "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))) { return fail("measure-font") }
    var tc = unsafe(ui_internal::text_context_from_set(&raw mut fset))
    var p2 = unsafe(new_painter_with_text(&raw mut ds.list, &raw mut theme, Size.new(100.0f, 50.0f), &raw mut tc))
    var wi = p2.text_width("iiii", style)
    var ww = p2.text_width("WWWW", style)
    if(wi <= 0.0f || ww <= wi + 1.0f) { return fail("measured-width") }
    if(p2.line_height(style) <= 0.0f) { return fail("measured-line-height") }
    var m = p2.measure_text("hello world", style, 40.0f, WrapMode.Wrap, 4u16, TextOverflow.Clip)
    if(m.lines < 2u32) { return fail("measured-wrap") }
    var b2 = new_view_builder(16u32, 100.0f, 50.0f)
    b2.text_ctx = &raw mut tc
    var vbw = b2.text_width("iiii", style)
    if(!close(vbw, wi)) { return fail("view-text-width") }
    if(b2.text_block_height("hello world", style, 40.0f, 4u16) <= p2.line_height(style)) { return fail("view-text-height") }
    fset.close()
    return true
}
// Regression: a Canvas paint command that carries its own translate+scale
// transform and clip must be spliced with the marker clip converted into the
// paint command's clip space. Intersecting raw command-space rects clipped the
// transformed canvas to half size (the marker's viewport clip was scaled again
// by the paint transform).
func canvas_splice_transform_clip() : bool {
    var b=new_view_builder(64u32,200.0f,120.0f); var root=view_root(&b)
    var cv=b.canvas(key("cv"),Style.new().width(Dim.Px(200.0f)).height(Dim.Px(120.0f)),CanvasId.zero()); b.child(root,cv)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),200.0f,120.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32)
    var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(200.0f,120.0f))
    var before=display_command_count(&ds)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(200.0f,120.0f)))
    {
        var clip=p.push_clip(Rect.new(20.0f,20.0f,160.0f,80.0f),0.0f)
        var tr=p.push_transform(Transform2D.translate(20.0f,20.0f).multiply(Transform2D.scale(0.5f,0.5f)))
        p.rect(Rect.new(0.0f,0.0f,320.0f,160.0f),Color.rgba(255u8,0u8,0u8,255u8))
    }
    ds.canvas_ranges.push(before); ds.canvas_ranges.push(display_command_count(&ds))
    ds.canvas_paint_keys.push(unsafe(ds.canvas_marker_keys.get_ptr(0u)[0]))
    ui_internal::display_splice_canvas(&mut ds,before)
    var buf=ColorBuffer.new(200u32,120u32)
    var r=unsafe(Rasterizer.new(&raw mut buf))
    var st=r.render(&ds.list)
    if(st.drawn==0u32){return fail("canvas-xform-draw")}
    var inside=raster_pixel(&buf,160u32,90u32)
    if(inside.r!=255u8 || inside.g!=0u8 || inside.b!=0u8){return fail("canvas-xform-full")}
    var corner=raster_pixel(&buf,30u32,30u32)
    if(corner.r!=255u8 || corner.g!=0u8){return fail("canvas-xform-clip")}
    var outside=raster_pixel(&buf,190u32,110u32)
    if(outside.r==255u8 && outside.g==0u8 && outside.b==0u8){return fail("canvas-xform-outside")}
    return true
}
// CSS box-shadow must escape the element's own overflow: clip so modal/dialog
// shadows stay visible outside the clipped box (they are still clipped by
// ancestor clips).
func shadow_escapes_own_clip() : bool {
    var b=new_view_builder(64u32,100.0f,100.0f); var root=view_root(&b)
    b.style(root,Style.new().width(Dim.Px(100.0f)).height(Dim.Px(100.0f)).background_color(Color.rgba(255u8,255u8,255u8,255u8)))
    var box=b.row(key("box"),Style.new().width(Dim.Px(40.0f)).height(Dim.Px(20.0f)).margin(Insets{left:30.0f,top:30.0f,right:0.0f,bottom:0.0f}).background_color(Color.rgba(0u8,0u8,255u8,255u8)).shadow_raw(Shadow{x:0.0f,y:0.0f,blur:0.0f,spread:10.0f,color:Color.rgba(255u8,0u8,0u8,255u8)}).clip(true).overflow(Overflow.Clip))
    b.child(root,box)
    var theme=Theme.light(); var ctx=new_layout_context(empty_text_context(),100.0f,100.0f); var ls=new_layout_state(64u32)
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(64u32)
    var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,100.0f))
    var buf=ColorBuffer.new(100u32,100u32)
    var r=unsafe(Rasterizer.new(&raw mut buf))
    var _st=r.render(&ds.list)
    var outside=raster_pixel(&buf,25u32,40u32)
    if(!(outside.r>200u8 && outside.g<60u8 && outside.b<60u8)) { return fail("shadow-outside-clip") }
    var inside=raster_pixel(&buf,50u32,40u32)
    if(!(inside.b>200u8 && inside.r<60u8)) { return fail("shadow-node-fill") }
    var far=raster_pixel(&buf,5u32,5u32)
    if(!(far.r>240u8 && far.g>240u8 && far.b>240u8)) { return fail("shadow-extent") }
    return true
}
func backdrop_blur_command() : bool {
    var ds=DisplayState.new(32u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(40.0f,10.0f)))
    p.rect(Rect.new(0.0f,0.0f,20.0f,10.0f),Color.rgba(0u8,0u8,0u8,255u8))
    p.rect(Rect.new(20.0f,0.0f,20.0f,10.0f),Color.rgba(255u8,255u8,255u8,255u8))
    p.backdrop_blur(Rect.new(0.0f,0.0f,40.0f,10.0f),2.0f)
    var has=false
    var i=0u32
    var n=ds.list.commands.size() as u32
    while(i<n) {
        if(display_kind(&ds,i) == DisplayCommandKind.BackdropBlur) { has=true }
        i=i+1u32
    }
    if(!has) { return fail("backdrop-blur-command") }
    var buf=ColorBuffer.new(40u32,10u32)
    var r=unsafe(Rasterizer.new(&raw mut buf))
    var _=r.render(&ds.list)
    var mid=raster_pixel(&buf,20u32,5u32)
    if(mid.r <= 20u8 || mid.r >= 235u8) { return fail("backdrop-blur-smooth") }
    var far=raster_pixel(&buf,1u32,5u32)
    if(far.r > 20u8) { return fail("backdrop-blur-edge") }
    return true
}
func run_display() : bool {
    if(!painter_text_measure()) { return false }
    if(!node_commands()) { return false }
    if(!gradient_background_paints()) { return false }
    if(!painter_progress_arc()) { return false }
    if(!painter_dashed_border()) { return false }
    if(!per_side_borders()) { return false }
    if(!shadow_extent()) { return false }
    if(!shadow_escapes_own_clip()) { return false }
    if(!backdrop_blur_command()) { return false }
    if(!canvas_splice_clip()) { return false }
    if(!canvas_splice_transform_clip()) { return false }
    if(!canvas_splice_two(false)) { return false }
    if(!canvas_splice_two(true)) { return false }
    if(!edit_overlay_transform()) { return false }
    if(!edit_overlay_clip()) { return false }
    if(!edit_overlay_scroll_glyphs()) { return false }
    if(!clip_transform_layers()) { return false }
    if(!scrollbar_vertical()) { return false }
    if(!scrollbar_none()) { return false }
    if(!scrollbar_both_axes()) { return false }
    if(!scrollbar_hidden_until_hover()) { return false }
    if(!painter_records()) { return false }
    if(!backend_damage()) { return false }
    if(!scenes()) { return false }
    if(is_release()) { if(!perf_display()) { return false } }
    return true
}
}

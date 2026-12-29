// P2.6 HarfBuzz Arabic/Hebrew shaping and FriBidi maps.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

public namespace complex_tests {
func fail(name : *char) : bool { unsafe { printf("complex FAIL %s\n", name) }; return false }
func same_png(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a); var pb=path::PathBuf.from(b)
    var ra=fs::read(&pa.as_path()); var rb=fs::read(&pb.as_path())
    if(ra is Result.Err || rb is Result.Err){return false}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    if(da.size()!=db.size()){return false}
    var i:size_t=0u;while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return false};i=i+1u}
    return true
}
@direct_init
public struct ComplexApp { var nothing : u8 }
impl Application for ComplexApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("col"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(12.0f)).gap(Space.SM))
        b.child(root,col)
        var a=b.text(key("ar"),"مرحبا بالعالم",Style.new().text(TextRole.H2).foreground(ColorToken.OnSurface)); b.child(col,a)
        var h=b.text(key("he"),"שלום עולם",Style.new().text(TextRole.H2).foreground(ColorToken.OnSurface)); b.child(col,h)
        var m=b.text(key("mix"),"Hello مرحبا / שלום",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface)); b.child(col,m)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init
public struct BidiEditApp { var nothing : u8 }
impl Application for BidiEditApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var r=ctx.set_text(key("field"),"Hello مرحبا / שלום"); if(r is Result.Err){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Internal,"bidi-edit"))}
        ctx.focus(key("field")); ctx.set_selection(key("field"),6u32,12u32)
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var t=b.text(key("field"),"Hello مرحبا / שלום",Style.new().text(TextRole.H3).foreground(ColorToken.OnSurface))
        b.child(root,t)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func hit_mapping() : bool {
    if(unavailable()){return true}
    var s=ui_internal::text_font_set_new()
    var _=unsafe(ui_internal::text_font_set_add_path(&raw mut s,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))
    var _ar=unsafe(ui_internal::text_font_set_add_path(&raw mut s,"/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf"))
    var _he=unsafe(ui_internal::text_font_set_add_path(&raw mut s,"/usr/share/fonts/truetype/noto/NotoSansHebrew-Regular.ttf"))
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut s)); ctx.set_shaper(ShaperKind.HarfBuzz)
    var st=Theme.light().text(TextRole.H3); var c=TextConstraints{max_width:0.0f,max_lines:0u16,wrap:WrapMode.NoWrap,overflow:TextOverflow.Clip,tab_size:4u8,direction:Direction.Ltr}
    var text:string_view="Hello مرحبا / שלום"
    var sr=shaper_shape(&ctx,text,st,c,0u32); if(sr is Result.Err){return fail("hit-shape")}; var Ok(sh)=sr else return false
    var h=edit_visual_hit(text,&sh,0.0f); if(h!=0u32){return fail("hit-start")}
    var mid=edit_visual_hit(text,&sh,40.0f); if(mid==0u32 || mid>text.size() as u32){return fail("hit-mid")}
    unsafe{printf("complex hit x0=0 x40=%u glyphs=%u\n",mid as int,sh.glyphs.size() as int)}
    sh.close();s.close();return true
}
func unavailable() : bool { return !harfbuzz_available() || !fribidi_available() }
func check_bidi() : bool {
    if(unavailable()){unsafe{printf("complex BLOCKED HarfBuzz/FriBidi unavailable\\n")};return true}
    var r=bidi_reorder("Hello مرحبا / שלום 123",false)
    if(!r.available || r.visual.size()!=r.codepoints.size()){return fail("bidi-result")}
    if(bidi_visual_for_logical(&r,0)<0 || bidi_logical_for_visual(&r,0)<0){return fail("bidi-map-api")}
    if(bidi_caret_visual("Hello مرحبا / שלום",0u32,false)<0){return fail("bidi-caret")}
    var ltr=shaper_report(Theme.light().text(TextRole.Body),"Hello",0u32)
    if(!ltr.supported){return fail("bidi-ltr")}
    // Pure-Latin reorder is identity; pure-Hebrew is reversed visual order.
    // These exact FriBidi log2vis outputs pin the runtime bridge ABI/behavior.
    var lat=bidi_reorder("abc",false)
    if(!lat.available || lat.visual.size()!=3u){return fail("bidi-latin-size")}
    if(unsafe(lat.visual.get_ptr(0)[0])!=97u32 || unsafe(lat.visual.get_ptr(1)[0])!=98u32 || unsafe(lat.visual.get_ptr(2)[0])!=99u32){return fail("bidi-latin-visual")}
    if(unsafe(lat.logical_to_visual.get_ptr(2)[0])!=2i32 || unsafe(lat.levels.get_ptr(0)[0])!=0u8){return fail("bidi-latin-map")}
    var heb=bidi_reorder("אבג",false)
    if(!heb.available || heb.visual.size()!=3u){return fail("bidi-hebrew-size")}
    if(unsafe(heb.visual.get_ptr(0)[0])!=1490u32 || unsafe(heb.visual.get_ptr(1)[0])!=1489u32 || unsafe(heb.visual.get_ptr(2)[0])!=1488u32){return fail("bidi-hebrew-visual")}
    if(unsafe(heb.logical_to_visual.get_ptr(0)[0])!=2i32 || unsafe(heb.visual_to_logical.get_ptr(0)[0])!=2i32 || unsafe(heb.levels.get_ptr(0)[0])!=1u8){return fail("bidi-hebrew-map")}
    // FriBidi maps are total and bounded.
    var i:size_t=0u; while(i<r.logical_to_visual.size()){var v=unsafe(r.logical_to_visual.get_ptr(i)[0]);if(v<0 || v>=r.codepoints.size() as i32){return fail("bidi-map")};i=i+1u}
    unsafe{printf("complex bidi visual=%u levels=%u\n",r.visual.size() as int,r.levels.size() as int)}
    return true
}
func pngs() : bool {
    if(unavailable()){unsafe{printf("complex PNG BLOCKED\\n")};return true}
    var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");var up=false
    if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var i:u32=0u32
    while(i<2u32){
        var scale=1.0f; var name:string_view="complex_1x.png"; if(i==1u32){scale=2.0f;name="complex_2x.png"}
        var app=ComplexApp{nothing:0u8}
        var o=Options.make();o.width=420;o.height=180;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.shaper=ShaperKind.HarfBuzz
        var dir=string("lang/tests/ui/fixtures/complex/");dir.append_view(&name);var exp=path::PathBuf.from(dir.to_view())
        var out=path::PathBuf.from("/tmp/complex_scene.png"); if(up){out=exp}
        var s=run_headless_shot(&mut app,o,out.as_view()); if(s is Result.Err){return fail("png-shot")}
        if(!up && !same_png(out.as_view(),exp.as_view())){return fail("png-golden")}
        i=i+1u32
    }
    return true
}
func bidi_pngs() : bool {
    if(unavailable()){return true}
    var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");var up=false
    if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var i:u32=0u32
    while(i<2u32){
        var scale=1.0f; var name:string_view="bidi_selection_1x.png"; if(i==1u32){scale=2.0f;name="bidi_selection_2x.png"}
        var app=BidiEditApp{nothing:0u8}
        var o=Options.make();o.width=420;o.height=90;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.shaper=ShaperKind.HarfBuzz
        var dir=string("lang/tests/ui/fixtures/complex/");dir.append_view(&name);var exp=path::PathBuf.from(dir.to_view())
        var out=path::PathBuf.from("/tmp/bidi_scene.png");if(up){out=exp}
        var sh=run_headless_shot(&mut app,o,out.as_view());if(sh is Result.Err){return fail("bidi-png")}
        if(!up && !same_png(out.as_view(),exp.as_view())){return fail("bidi-png-golden")}
        i=i+1u32
    }
    return true
}
@direct_init
public struct AutoSceneApp { var nothing : u8 }
impl Application for AutoSceneApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("col"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(12.0f)).gap(Space.SM))
        b.child(root,col)
        var title=b.text(key("title"),"Auto shaping (HarfBuzz for complex runs)",Style.new().text(TextRole.H3).foreground(ColorToken.OnSurface)); b.child(col,title)
        var mix=b.text(key("mix"),"Hello مرحبا / שלום / नमस्ते / 世界",Style.new().text(TextRole.H2).foreground(ColorToken.OnSurface)); b.child(col,mix)
        var ar=b.text(key("ar"),"مرحبا بالعالم ١٢٣",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface)); b.child(col,ar)
        var he=b.text(key("he"),"שלום עולם 123",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface)); b.child(col,he)
        var dv=b.text(key("dv"),"नमस्ते दुनिया १२३",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface)); b.child(col,dv)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func auto_pngs() : bool {
    if(unavailable()){unsafe{printf("complex AUTO PNG BLOCKED\\n")};return true}
    var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");var up=false
    if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var i:u32=0u32
    while(i<2u32){
        var scale=1.0f; var name:string_view="auto_1x.png"; if(i==1u32){scale=2.0f;name="auto_2x.png"}
        var app=AutoSceneApp{nothing:0u8}
        var o=Options.make();o.width=520;o.height=220;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.shaper=ShaperKind.Auto
        var dir=string("lang/tests/ui/fixtures/complex/");dir.append_view(&name);var exp=path::PathBuf.from(dir.to_view())
        var out=path::PathBuf.from("/tmp/complex_auto_scene.png"); if(up){out=exp}
        var s=run_headless_shot(&mut app,o,out.as_view()); if(s is Result.Err){return fail("auto-png-shot")}
        if(!up && !same_png(out.as_view(),exp.as_view())){return fail("auto-png-golden")}
        i=i+1u32
    }
    return true
}
func run_complex_tests() : bool {
    if(!check_bidi()){return false}
    if(!hit_mapping()){return false}
    if(!pngs()){return false}
    if(!bidi_pngs()){return false}
    if(!auto_pngs()){return false}
    return true
}
}

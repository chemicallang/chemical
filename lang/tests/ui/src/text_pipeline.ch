// P2.2b real text pipeline: display glyph quads, headless/GTK glyph text.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

public namespace text_pipeline_tests {

func fail(name : *char) : bool { unsafe { printf("text_pipeline FAIL %s\n", name) }; return false }
func asset_font() : string_view { return "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf" }
func droid_font() : string_view { return "/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf" }
func emoji_font() : string_view { return "/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf" }
func update() : bool {
    var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS")
    if(e.is_none()){return false}
    switch(e){Some(v)=>{return v.to_view().equals_with_len("1",1u)}None()=>{return false}}
}
func same_png_pixels(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a); var pb=path::PathBuf.from(b)
    var ra=fs::read(&pa.as_path()); var rb=fs::read(&pb.as_path())
    if(ra is Result.Err || rb is Result.Err){return false}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    var ia=image::Image.from_png(da.as_span()); var ib=image::Image.from_png(db.as_span())
    if(ia is Result.Err || ib is Result.Err){return false}
    var Ok(aa)=ia else return false; var Ok(bb)=ib else return false
    if(aa.width()!=bb.width() || aa.height()!=bb.height()){return false}
    var ap=aa.pixels(); var bp=bb.pixels(); var n=(aa.width() as size_t)*(aa.height() as size_t)*4u
    var i:size_t=0u; while(i<n){if(unsafe(ap[i])!=unsafe(bp[i])){return false};i=i+1u}
    return true
}

@direct_init
public struct TextPageApp {
    var cjk : bool
    var fail : bool
}
impl Application for TextPageApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("col"), Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(12.0f)).gap(Space.SM))
        b.child(root,col)
        var h=b.text(key("h"), "Chemical UI", Style.new().text(TextRole.H1).foreground(ColorToken.OnSurface))
        b.child(col,h)
        var sample : string_view = "Hello, world"
        if(self.cjk) { sample = "Hello, 世界 / 😀" }
        var t=b.text(key("t"), sample, Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(col,t)
        var t2=b.text(key("t2"), "The quick brown fox jumps over the lazy dog.", Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(col,t2)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

func options_for(scale : float, pinned : bool) : Options {
    var o=Options.make(); o.width=480; o.height=150; o.headless=true; o.fixed_time=true; o.max_frames=1u32; o.scale=scale
    if(pinned) { o.font_file=asset_font() }
    return o
}
func fixture_dir() : path::PathBuf { return path::PathBuf.from("lang/tests/ui/fixtures/text_pipeline/") }
func run_scene(name : string_view, scale : float, pinned : bool, cjk : bool, update_mode : bool) : bool {
    // P8.1c: style ids are interned into a bounded process-global store. A
    // previous suite check (view/safety) may leave it full; reset per scene so
    // this golden cannot depend on suite order.
    ui_internal::style_store_reset()
    var app=TextPageApp { cjk:cjk, fail:false }
    var opts=options_for(scale,pinned)
    var out=path::PathBuf.from("/tmp/ui_text_pipeline.png")
    var ename=string("lang/tests/ui/fixtures/text_pipeline/"); ename.append_view(&name)
    var expected=path::PathBuf.from(ename.to_view())
    if(update_mode){out=expected}
    var t=std::chrono::Instant.now()
    var shot=run_headless_shot(&mut app,opts,out.as_view())
    var us=t.elapsed().as_micros() as double
    if(shot is Result.Err){return fail("shot")}
    if(update_mode){ unsafe{printf("text_pipeline %s frame_us=%.0f\n",name.data(),us)}; return true }
    if(!same_png_pixels(out.as_view(),expected.as_view())){return fail("png")}
    unsafe{printf("text_pipeline %s frame_us=%.0f\n",name.data(),us)}
    return true
}
func goldens() : bool {
    var up=update()
    if(!run_scene("latin_1x.png",1.0f,true,false,up)){return false}
    if(!run_scene("latin_1_5x.png",1.5f,true,false,up)){return false}
    if(!run_scene("latin_2x.png",2.0f,true,false,up)){return false}
    // System stack sample: real CJK fallback where present; emoji is typed
    // ColorBitmap and renders the deterministic notdef placeholder. Without a
    // glyf CJK face this visual is BLOCKED, not a fake CJK claim.
    if(fs::is_file(&path::PathBuf.from(droid_font()).as_path())) {
        if(!run_scene("fallback_1x.png",1.0f,false,true,up)){return false}
    } else { unsafe{printf("text_pipeline CJK golden BLOCKED missing=%s\n",droid_font().data())} }
    return true
}
func fallback_picks() : bool {
    var set=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut set,asset_font()))){return fail("latin-add")}
    var latin=unsafe(ui_internal::text_font_set_pick(&raw mut set,0x41u32))
    if(!latin.found || latin.kind!=1u8){return fail("latin-pick")}
    if(fs::is_file(&path::PathBuf.from(droid_font()).as_path())) {
        if(!unsafe(ui_internal::text_font_set_add_path(&raw mut set,droid_font()))){return fail("droid-add")}
        var cjk=unsafe(ui_internal::text_font_set_pick(&raw mut set,0x4E16u32))
        if(!cjk.found || cjk.kind!=1u8 || cjk.face==0u32){return fail("cjk-fallback")}
        var emoji=unsafe(ui_internal::text_font_set_pick(&raw mut set,0x1F600u32))
        if(emoji.found){return fail("emoji-claimed")}
        unsafe{printf("text_pipeline cjk_face=%u kind=%u\n",cjk.face as int,cjk.kind as int)}
    } else { unsafe{printf("text_pipeline CJK BLOCKED missing=%s\n",droid_font().data())} }
    if(fs::is_file(&path::PathBuf.from(emoji_font()).as_path())) {
        if(!unsafe(ui_internal::text_font_set_add_path(&raw mut set,emoji_font()))){return fail("emoji-add")}
        var color=unsafe(ui_internal::text_font_set_pick(&raw mut set,0x1F600u32))
        if(!color.found || color.kind!=3u8){return fail("emoji-color-kind")}
        unsafe{printf("text_pipeline emoji_kind=%u\n",color.kind as int)}
    } else { unsafe{printf("text_pipeline EMOJI BLOCKED missing=%s\n",emoji_font().data())} }
    var missing=unsafe(ui_internal::text_font_set_pick(&raw mut set,0x10FFFFu32))
    if(missing.found){return fail("missing-claimed")}
    return true
}
func display_quads() : bool {
    var set=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut set,asset_font()))){return fail("quads-font")}
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var b=ui_internal::new_view_builder(64u32,200.0f,60.0f)
    var root=ui_internal::view_root(&b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var t=b.text(key("t"),"Glyph quads",Style.new().text(TextRole.Body)); b.child(root,t)
    var lc=ui_internal::new_layout_context(ctx,200.0f,60.0f)
    var ls=ui_internal::new_layout_state(64u32)
    var _ = ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var ds=ui_internal::DisplayState.new(64u32)
    var _n=ui_internal::display_build(&mut ds,&b,&ls,&Theme.light(),&lc.text,Size.new(200.0f,60.0f))
    if(ds.list.glyphs.size()==0u){return fail("quads-empty")}
    var found : u32 = 0u32
    var ci : size_t = 0u
    while(ci < ds.list.commands.size()) {
        var cc=unsafe(ds.list.commands.get_ptr(ci)[0])
        if(cc.kind==ui_internal::DisplayCommandKind.Text && cc.glyph_count>0u32){found=cc.glyph_count}
        ci=ci+1u
    }
    if(found==0u32){return fail("quads-command")}
    var misses1=ds.atlas.stats().misses
    var g1=ds.list.glyphs.size()
    var _n2=ui_internal::display_build(&mut ds,&b,&ls,&Theme.light(),&lc.text,Size.new(200.0f,60.0f))
    var misses2=ds.atlas.stats().misses
    var g2=ds.list.glyphs.size()
    if(misses2!=misses1){unsafe{printf("cache misses1=%u misses2=%u g1=%u g2=%u\n",misses1,misses2,g1 as int,g2 as int)};return fail("quads-cache-miss")}
    var ast=ds.atlas.stats()
    unsafe{printf("text_pipeline glyphs=%u first_page=%u outcome=%u atlas_pages=%u entries=%u bytes=%llu hits=%u misses=%u\n",ds.list.glyphs.size() as int,ds.list.glyphs.get_ptr(0)[0].entry.page as int,ds.list.glyphs.get_ptr(0)[0].outcome as int,ast.pages,ast.entries,ast.bytes,ast.hits,misses2)}
    return true
}
public func run_text_pipeline() : bool {
    if(!fallback_picks()){return false}
    if(!display_quads()){return false}
    if(!goldens()){return false}
    return true
}
}

// P2.3 shaping/cluster/line-break tests (own shaper; no GPOS/GSUB claim).
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

public namespace shaping_tests {

func fail(name : *char) : bool { unsafe { printf("shaping FAIL %s\n", name) }; return false }
func close(a:float,b:float) : bool { var d=a-b; if(d<0.0f){d=0.0f-d}; return d<0.01f }
func asset_font() : string_view { return "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf" }
func droid_font() : string_view { return "/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf" }
func style() : TextStyle { return Theme.light().text(TextRole.Body) }
func c_none() : TextConstraints {
    return TextConstraints { max_width:0.0f, max_lines:0u16, wrap:WrapMode.NoWrap,
        overflow:TextOverflow.Clip, tab_size:4u8, direction:Direction.Ltr }
}
func c_wrap(w : float, lines : u16, over : TextOverflow) : TextConstraints {
    return TextConstraints { max_width:w, max_lines:lines, wrap:WrapMode.Wrap,
        overflow:over, tab_size:4u8, direction:Direction.Ltr }
}
func load_set() : Result<TextFontSet,UiError> {
    var s=ui_internal::text_font_set_new()
    if(!ui_internal::text_font_set_add_path(&raw mut s,asset_font())) { return Result.Err<TextFontSet,UiError>(UiError.make(ErrorCode.Font,"asset")) }
    return Result.Ok<TextFontSet,UiError>(s)
}
func shape(ctx : &TextContext, text : string_view, c : TextConstraints) : ui_internal::TextShapeResult {
    return ui_internal::text_shape_run(ctx,text,style(),c)
}
func check_kerning(ctx : &TextContext) : bool {
    var a=shape(ctx,"A",c_none())
    var v=shape(ctx,"V",c_none())
    var av=shape(ctx,"AV",c_none())
    if(a.glyphs.size()!=1u || v.glyphs.size()!=1u || av.glyphs.size()!=2u){return fail("kern-glyphs")}
    if(!(av.metrics.width < a.metrics.width+v.metrics.width)){return fail("kern-absent")}
    if(!close(a.metrics.width,9.34375f) || !close(av.metrics.width,17.640625f)){return fail("kern-oracle")}
    unsafe{printf("shaping kern A=%.6f V=%.6f AV=%.6f delta=%.6f\n",a.metrics.width,v.metrics.width,av.metrics.width,(a.metrics.width+v.metrics.width)-av.metrics.width)}
    return true
}
func check_cluster(ctx : &TextContext) : bool {
    var e=shape(ctx,"e",c_none())
    var ec=shape(ctx,"e\u0301",c_none())
    if(ec.glyphs.size()!=2u || ec.lines.size()!=1u){return fail("cluster-glyphs")}
    var c0=unsafe(ec.glyphs.get_ptr(0)[0]); var c1=unsafe(ec.glyphs.get_ptr(1)[0])
    if(c0.cluster != c1.cluster){return fail("cluster-split")}
    if(!close(e.metrics.width,7.78125f) || !close(ec.metrics.width,7.78125f)){return fail("cluster-oracle")}
    unsafe{printf("shaping cluster base=%.6f combined=%.6f glyphs=%u\n",e.metrics.width,ec.metrics.width,ec.glyphs.size() as int)}
    return true
}
func check_fallback(ctx : &TextContext) : bool {
    if(!fs::is_file(&path::PathBuf.from(droid_font()).as_path())) { unsafe{printf("shaping FALLBACK BLOCKED missing=%s\n",droid_font().data())}; return true }
    var set=ui_internal::text_font_set_new()
    if(!ui_internal::text_font_set_add_path(&raw mut set,asset_font())){return fail("fallback-asset")}
    if(!ui_internal::text_font_set_add_path(&raw mut set,droid_font())){return fail("fallback-add")}
    var cx=ui_internal::text_context_from_set(&raw mut set)
    var r=ui_internal::text_shape_run(&cx,"A中",style(),c_none())
    if(r.glyphs.size()<2u){return fail("fallback-glyphs")}
    var f0=unsafe(r.glyphs.get_ptr(0)[0]); var f1=unsafe(r.glyphs.get_ptr(1)[0])
    if(f0.face==f1.face){return fail("fallback-face")}
    unsafe{printf("shaping fallback faces=%u/%u\n",r.glyphs.get_ptr(0).face as int,r.glyphs.get_ptr(1).face as int)}
    return true
}
func check_breaks(ctx : &TextContext) : bool {
    var long=shape(ctx,"supercalifragilisticexpialidocious",c_wrap(40.0f,0u16,TextOverflow.Clip))
    if(long.lines.size()<2u){return fail("long-word")}
    var cjk=shape(ctx,"世界世界世界",c_wrap(30.0f,0u16,TextOverflow.Clip))
    if(cjk.lines.size()<2u){return fail("cjk-break")}
    var hy=shape(ctx,"hello-world",c_wrap(35.0f,0u16,TextOverflow.Clip))
    if(hy.lines.size()<2u){return fail("hyphen-break")}
    var w40=shape(ctx,"hello world",c_wrap(40.0f,0u16,TextOverflow.Clip))
    if(w40.lines.size()!=2u){return fail("wrap-lines")}; if(!close(w40.metrics.width,33.4375f)){unsafe{printf("wrap width=%.9f lines=%u\n",w40.metrics.width,w40.lines.size() as int)};return fail("wrap-oracle")}
    var tr=shape(ctx,"hello world",c_wrap(40.0f,1u16,TextOverflow.Ellipsis))
    if(!tr.truncated || tr.lines.size()!=1u || !close(tr.metrics.width,43.5625f)){return fail("ellipsis-lines")}
    unsafe{printf("shaping ellipsis glyphs=%u lines=%u count=%u width=%.3f\n",tr.glyphs.size() as int,tr.lines.size() as int,tr.lines.get_ptr(0)[0].count,tr.metrics.width)}
    var sp=shape(ctx,"A ",c_none())
    var a=shape(ctx,"A",c_none())
    if(sp.metrics.width != a.metrics.width){return fail("trailing-space")}
    var nb=shape(ctx,"hello\u00A0world",c_wrap(35.0f,0u16,TextOverflow.Clip))
    if(nb.lines.size()!=1u){var li2:size_t=0u; while(li2<nb.lines.size()){var ll=nb.lines.get_ptr(li2);unsafe{printf("nbsp line %u start=%u count=%u w=%.2f bytes=%u-%u\n",li2 as int,ll.start,ll.count,ll.width,ll.byte_start,ll.byte_end)};li2=li2+1u}; unsafe{printf("nbsp lines=%u width=%.3f glyphs=%u\n",nb.lines.size() as int,nb.metrics.width,nb.glyphs.size() as int)};return fail("nbsp-break")}
    unsafe{printf("shaping breaks long=%u cjk=%u hyphen=%u trunc=%d trailing=%.4f\n",long.lines.size() as int,cjk.lines.size() as int,hy.lines.size() as int,tr.truncated as int,sp.metrics.width)}
    return true
}
@direct_init
public struct ParagraphApp { var max_lines : u16; var align : TextAlign }
impl Application for ParagraphApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("col"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(12.0f)))
        b.child(root,col)
        var t=b.text(key("p"), "The quick brown fox jumps over the lazy dog. Kerning AV works.", Style.new().text(TextRole.Body).width(Dim.Px(260.0f)).height(Dim.Auto()).wrap(WrapMode.Wrap).max_lines(self.max_lines).text_overflow(TextOverflow.Ellipsis).text_align(self.align))
        b.child(col,t)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func png_path(name : string_view, update : bool) : path::PathBuf {
    var s=string("lang/tests/ui/fixtures/shaping/"); s.append_view(&name)
    var p=path::PathBuf.from(s.to_view())
    if(update){return p}
    var t=string("/tmp/"); t.append_view(&name); return path::PathBuf.from(t.to_view())
}
func run_png(name : string_view, scale : float, update : bool) : bool {
    var app=ParagraphApp{max_lines:4u16, align:TextAlign.Center}
    var o=Options.make(); o.width=400; o.height=180; o.headless=true; o.fixed_time=true; o.max_frames=1u32; o.scale=scale; o.font_file=asset_font()
    var out=png_path(name,update)
    var shot=run_headless_shot(&mut app,o,out.as_view())
    if(shot is Result.Err){return fail("png-shot")}
    if(update){return true}
    var exp=png_path(name,true)
    var ra=fs::read(&out.as_path()); var rb=fs::read(&exp.as_path())
    if(ra is Result.Err || rb is Result.Err){return fail("png-read")}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    if(da.size()!=db.size()){return fail("png-size")}
    var i:size_t=0u; while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return fail("png-golden")};i=i+1u}
    return true
}
func run_ellipsis(update : bool) : bool {
    var app=ParagraphApp{max_lines:1u16, align:TextAlign.Center}
    var o=Options.make(); o.width=400; o.height=100; o.headless=true; o.fixed_time=true; o.max_frames=1u32; o.scale=1.0f; o.font_file=asset_font()
    var out=png_path("ellipsis_1x.png",update)
    var shot=run_headless_shot(&mut app,o,out.as_view())
    if(shot is Result.Err){return fail("ellipsis-shot")}
    if(update){return true}
    var exp=png_path("ellipsis_1x.png",true)
    var ra=fs::read(&out.as_path()); var rb=fs::read(&exp.as_path())
    if(ra is Result.Err || rb is Result.Err){return fail("ellipsis-read")}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    if(da.size()!=db.size()){return fail("ellipsis-size")}
    var i:size_t=0u; while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return fail("ellipsis-golden")};i=i+1u}
    return true
}
func run_justify(update : bool) : bool {
    var app=ParagraphApp{max_lines:4u16, align:TextAlign.Justify}
    var o=Options.make(); o.width=400; o.height=180; o.headless=true; o.fixed_time=true; o.max_frames=1u32; o.scale=1.0f; o.font_file=asset_font()
    var out=png_path("justify_1x.png",update)
    var shot=run_headless_shot(&mut app,o,out.as_view())
    if(shot is Result.Err){return fail("justify-shot")}
    if(update){return true}
    var exp=png_path("justify_1x.png",true)
    var ra=fs::read(&out.as_path()); var rb=fs::read(&exp.as_path())
    if(ra is Result.Err || rb is Result.Err){return fail("justify-read")}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    if(da.size()!=db.size()){return fail("justify-size")}
    var i:size_t=0u; while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return fail("justify-golden")};i=i+1u}
    return true
}
func pngs() : bool {
    var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS")
    var up=false
    if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    if(!run_png("paragraph_1x.png",1.0f,up)){return false}
    if(!run_png("paragraph_2x.png",2.0f,up)){return false}
    if(!run_ellipsis(up)){return false}
    if(!run_justify(up)){return false}
    return true
}
public func run_shaping_tests() : bool {
    var set=ui_internal::text_font_set_new()
    if(!ui_internal::text_font_set_add_path(&raw mut set,asset_font())){return fail("set")}
    var ctx=ui_internal::text_context_from_set(&raw mut set)
    if(!check_kerning(&ctx)){return false}
    if(!check_cluster(&ctx)){return false}
    if(!check_fallback(&ctx)){return false}
    if(!check_breaks(&ctx)){return false}
    if(!pngs()){return false}
    set.close()
    return true
}
}

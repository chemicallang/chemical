// P2.3 shaping/cluster/line-break tests (own shaper; no GPOS/GSUB claim).
using std::vector;
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using ui_internal::ColorBuffer;
using ui_internal::Rasterizer;
using ui_internal::raster_pixel;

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
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut s,asset_font()))) { return Result.Err<TextFontSet,UiError>(UiError.make(ErrorCode.Font,"asset")) }
    return Result.Ok<TextFontSet,UiError>(s)
}
func mono_font() : string_view { return "lang/tests/ui/assets/fonts/LiberationMono-Regular.ttf" }
func load_styled_set() : Result<TextFontSet,UiError> {
    var s=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_bundle(&raw mut s,asset_font()))) { return Result.Err<TextFontSet,UiError>(UiError.make(ErrorCode.Font,"asset-bundle")) }
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut s,mono_font()))) { return Result.Err<TextFontSet,UiError>(UiError.make(ErrorCode.Font,"asset-mono")) }
    return Result.Ok<TextFontSet,UiError>(s)
}
func make_rich_style(weight : FontWeight, italic : bool, family : FontFamily, size : float) : RichStyle {
    var r=rich_style_inherit()
    r.weight=weight; r.italic=italic; r.family=family; r.size=size
    return r
}
func make_rich(text : string_view, style : RichStyle, color : ColorToken, bg : ColorToken, link : Option<string_view>, decor : u8) : RichSpan {
    return RichSpan { text:text, style:style, color:color, background:bg, link:link, decoration:decor,
        color_raw:Color{r:0u8,g:0u8,b:0u8,a:0u8}, background_raw:Color{r:0u8,g:0u8,b:0u8,a:0u8},
        use_raw_color:false, use_raw_background:false }
}
func color_eq(a : Color, b : Color) : bool { return a.r==b.r && a.g==b.g && a.b==b.b && a.a==b.a }
func repeated(ch : string_view, n : u32) : string {
    var out=string(); var i:u32=0u32; while(i<n){out.append_view(&ch);i=i+1u32}; return out
}
func shape(ctx : &TextContext, text : string_view, c : TextConstraints) : TextShapeResult {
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
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut set,asset_font()))){return fail("fallback-asset")}
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut set,droid_font()))){return fail("fallback-add")}
    var cx=unsafe(ui_internal::text_context_from_set(&raw mut set))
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
    // Runs are shaped independently, so a trailing space keeps its advance;
    // line layout is what trims it at a line end.
    if(!(sp.metrics.width > a.metrics.width)){return fail("trailing-space")}
    var nb=shape(ctx,"hello\u00A0world",c_wrap(35.0f,0u16,TextOverflow.Clip))
    if(nb.lines.size()!=1u){var li2:size_t=0u; while(li2<nb.lines.size()){var ll=nb.lines.get_ptr(li2);unsafe{printf("nbsp line %u start=%u count=%u w=%.2f bytes=%u-%u\n",li2 as int,ll.start,ll.count,ll.width,ll.byte_start,ll.byte_end)};li2=li2+1u}; unsafe{printf("nbsp lines=%u width=%.3f glyphs=%u\n",nb.lines.size() as int,nb.metrics.width,nb.glyphs.size() as int)};return fail("nbsp-break")}
    unsafe{printf("shaping breaks long=%u cjk=%u hyphen=%u trunc=%d trailing=%.4f\n",long.lines.size() as int,cjk.lines.size() as int,hy.lines.size() as int,tr.truncated as int,sp.metrics.width)}
    return true
}
func check_newline_breaks(ctx : &TextContext) : bool {
    // A terminator ends a line and starts the next one, even when that
    // segment is empty. CRLF is a single terminator.
    var cases : [6]string_view = ["alpha\nbeta", "\n", "a\n", "\na", "a\n\nb", "\r\n"]
    var want : [6]u32 = [2u32, 2u32, 2u32, 2u32, 3u32, 2u32]
    var line_box = shape(ctx,"A",c_none()).metrics.height
    var i : size_t = 0u
    while(i < 6u) {
        var r = shape(ctx,cases[i],c_none())
        if(r.metrics.lines != want[i]) { unsafe{printf("newline case %d lines=%u want=%u\n",i as int,r.metrics.lines as int,want[i] as int)}; return fail("newline-lines") }
        if(!close(r.metrics.height,(want[i] as float) * line_box)) { return fail("newline-height") }
        if(r.lines.size() != want[i] as size_t) { return fail("newline-run-lines") }
        var gi : size_t = 0u
        while(gi < r.glyphs.size()) {
            // A painted gid 0 is the tofu box the terminator used to draw.
            if(unsafe(r.glyphs.get_ptr(gi)[0].glyph_id) == 0u16) { return fail("newline-tofu") }
            gi = gi + 1u
        }
        var li : size_t = 0u
        while(li < r.lines.size()) {
            unsafe{ var ln = r.lines.get_ptr(li); if(ln.start + ln.count > r.glyphs.size() as u32) { return fail("newline-line-range") } }
            li = li + 1u
        }
        i = i + 1u
    }
    // The terminator is consumed by breaking: alpha\nbeta keeps 9 letters and
    // its line byte ranges exclude the newline.
    var ab = shape(ctx,"alpha\nbeta",c_none())
    if(ab.glyphs.size() != 9u) { return fail("newline-glyph-count") }
    if(unsafe(ab.lines.get_ptr(0).byte_start) != 0u32 || unsafe(ab.lines.get_ptr(0).byte_end) != 5u32) { return fail("newline-line0-bytes") }
    if(unsafe(ab.lines.get_ptr(1).byte_start) != 6u32 || unsafe(ab.lines.get_ptr(1).byte_end) != 10u32) { return fail("newline-line1-bytes") }
    var crlf = shape(ctx,"a\r\nb",c_none())
    if(crlf.metrics.lines != 2u32 || crlf.glyphs.size() != 2u) { return fail("crlf-one-break") }
    // max_lines still caps explicit newlines.
    var ml = shape(ctx,"one\ntwo",TextConstraints{max_width:0.0f,max_lines:1u16,wrap:WrapMode.NoWrap,overflow:TextOverflow.Ellipsis,tab_size:4u8,direction:Direction.Ltr})
    if(ml.metrics.lines != 1u32 || !ml.truncated) { return fail("newline-max-lines") }
    unsafe{printf("shaping newline lines=%u glyphs=%u height=%.3f\n",ab.metrics.lines as int,ab.glyphs.size() as int,ab.metrics.height)}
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
func rich_spans() : vector<TextSpan> {
    var spans=vector<TextSpan>()
    var tr=TextFeatures{ligatures:false,tabular_numbers:false,slashed_zero:false,stylistic_set:0u8,raw_tags:zeroed<[0]u32>()}
    spans.push(TextSpan{text:"Bold",role:TextRole.BodyStrong,color:ColorToken.Primary,weight:FontWeight.Bold,italic:false,family:FontFamily.Ui,features:tr,link:Option.Some<string_view>("https://example.com/bold"),decoration:1u8})
    spans.push(TextSpan{text:" normal ",role:TextRole.Body,color:ColorToken.OnSurface,weight:FontWeight.Regular,italic:false,family:FontFamily.Ui,features:tr,link:Option.None<string_view>(),decoration:0u8})
    spans.push(TextSpan{text:"e",role:TextRole.Body,color:ColorToken.Success,weight:FontWeight.Regular,italic:true,family:FontFamily.Ui,features:tr,link:Option.None<string_view>(),decoration:2u8})
    spans.push(TextSpan{text:"\u0301",role:TextRole.Body,color:ColorToken.Danger,weight:FontWeight.Regular,italic:false,family:FontFamily.Ui,features:tr,link:Option.None<string_view>(),decoration:0u8})
    return spans
}
func check_rich() : bool {
    var loaded=load_styled_set()
    if(loaded is Result.Err){return fail("rich-set")}
    var Ok(set)=loaded else return false
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var spans=rich_spans(); var c=c_wrap(260.0f,4u16,TextOverflow.Ellipsis)
    var m=ctx.measure_rich(spans.as_span(),style(),c)
    if(m.width<=0.0f || m.lines==0u32){return fail("rich-measure")}
    var sh=ui_internal::text_shape_rich(&ctx,spans.as_span(),style(),c)
    if(sh.glyphs.size()==0u){return fail("rich-glyphs")}
    // The final span starts with a combining mark; it must stay in the preceding cluster.
    var last=unsafe(sh.glyphs.get_ptr(sh.glyphs.size()-1u)[0])
    var prev=unsafe(sh.glyphs.get_ptr(sh.glyphs.size()-2u)[0])
    if(last.cluster != prev.cluster){return fail("rich-cluster")}
    var gi:size_t=0u
    var saw_bold=false; var saw_italic=false
    while(gi<sh.glyphs.size()){var q=unsafe(sh.glyphs.get_ptr(gi)[0]);var f=q.face;if(f==1u32){saw_bold=true};if(f==2u32){saw_italic=true};gi=gi+1u}
    if(!saw_bold || !saw_italic){return fail("rich-real-faces")}
    unsafe{printf("shaping rich lines=%u width=%.3f glyphs=%u span_last=%u faces=bold/italic\n",m.lines,m.width,sh.glyphs.size() as int,last.span as int)}
    sh.close(); set.close(); return true
}
func check_rich_display() : bool {
    var loaded=load_styled_set()
    if(loaded is Result.Err){return fail("rich-display-set")}
    var Ok(set)=loaded else return false
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var b=ui_internal::new_view_builder(64u32,260.0f,140.0f)
    var root=ui_internal::view_root(&b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var spans=rich_spans()
    var r=b.rich_text(key("rich"),spans.as_span(),Style.new().width(Dim.Px(180.0f)).height(Dim.Auto()).wrap(WrapMode.Wrap))
    b.child(root,r)
    var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),260.0f,140.0f)
    var ls=ui_internal::new_layout_state(64u32); var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var ds=ui_internal::DisplayState.new(64u32); var _n=ui_internal::display_build(&mut ds,&b,&ls,&Theme.light(),&ctx,Size.new(260.0f,140.0f))
    if(ds.list.glyphs.size()==0u){return fail("rich-display-glyphs")}
    var has_link=false; var color_varied=false
    var g0=unsafe(ds.list.glyphs.get_ptr(0)[0]); var c0=g0.color
    var i:size_t=0u; while(i<ds.list.glyphs.size()){var q=unsafe(ds.list.glyphs.get_ptr(i)[0]);if(q.link.size()>0u){has_link=true};if(q.color.r!=c0.r||q.color.g!=c0.g||q.color.b!=c0.b){color_varied=true};i=i+1u}
    if(!has_link || !color_varied){return fail("rich-display-meta")}
    unsafe{printf("shaping rich_display glyphs=%u link=%d color=1\n",ds.list.glyphs.size() as int,has_link as int)}
    set.close()
    return true
}
func check_mixed_faces() : bool {
    var loaded=load_styled_set()
    if(loaded is Result.Err){return fail("mixed-set")}
    var Ok(set)=loaded else return false
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var spans=vector<RichSpan>()
    var a=string("A"); var b=string("A"); var c=string("A"); var d=string("A"); var e=string("A")
    var tr=TextFeatures{ligatures:false,tabular_numbers:false,slashed_zero:false,stylistic_set:0u8,raw_tags:zeroed<[0]u32>()}
    var r0=make_rich_style(FontWeight.Regular,false,FontFamily.Ui,14.0f)
    var r1=make_rich_style(FontWeight.Bold,false,FontFamily.Ui,14.0f)
    var r2=make_rich_style(FontWeight.Regular,true,FontFamily.Ui,14.0f)
    var r3=make_rich_style(FontWeight.Regular,false,FontFamily.Mono,14.0f)
    var r4=make_rich_style(FontWeight.Bold,false,FontFamily.Ui,24.0f)
    spans.push(make_rich(a.to_view(),r0,ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans.push(make_rich(b.to_view(),r1,ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans.push(make_rich(c.to_view(),r2,ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans.push(make_rich(d.to_view(),r3,ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans.push(make_rich(e.to_view(),r4,ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    var sh=ui_internal::text_shape_rich_styled(&ctx,spans.as_span(),style(),c_none())
    if(sh.glyphs.size()!=5u){return fail("mixed-glyph-count")}
    var g0=unsafe(sh.glyphs.get_ptr(0)[0]); var g1=unsafe(sh.glyphs.get_ptr(1)[0])
    var g2=unsafe(sh.glyphs.get_ptr(2)[0]); var g3=unsafe(sh.glyphs.get_ptr(3)[0])
    var g4=unsafe(sh.glyphs.get_ptr(4)[0])
    if(g0.face!=0u32 || g1.face!=1u32 || g2.face!=2u32 || g3.face!=3u32 || g4.face!=1u32){unsafe{printf("mixed faces %u %u %u %u %u\n",g0.face as int,g1.face as int,g2.face as int,g3.face as int,g4.face as int)};return fail("mixed-face")}
    if(g0.advance_q!=598i32 || g1.advance_q!=647i32 || g2.advance_q!=598i32 || g3.advance_q!=538i32 || g4.advance_q!=1109i32){unsafe{printf("mixed adv %d %d %d %d %d\n",g0.advance_q,g1.advance_q,g2.advance_q,g3.advance_q,g4.advance_q)};return fail("mixed-advance")}
    if(g0.size!=14.0f || g4.size!=24.0f){return fail("mixed-size")}
    if(!close(sh.metrics.width,54.53125f)){unsafe{printf("mixed width=%.6f height=%.6f\n",sh.metrics.width,sh.metrics.height)};return fail("mixed-width")}
    if(!close(sh.metrics.height,34.285713f)){return fail("mixed-lineheight")}
    unsafe{printf("shaping mixed faces=0/1/2/3/1 adv=598/647/598/538/1109 width=%.5f height=%.5f\n",sh.metrics.width,sh.metrics.height)}
    sh.close(); set.close()
    return true
}

func check_rich_inheritance() : bool {
    var loaded=load_styled_set()
    if(loaded is Result.Err){return fail("inherit-set")}
    var Ok(set)=loaded else return false
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    // An inherited span keeps the paragraph role's mono face instead of
    // resetting it to the default UI family.
    var code_style=Theme.light().text(TextRole.Code)
    var mono_text=string("ii")
    var mono_spans=vector<RichSpan>()
    mono_spans.push(make_rich(mono_text.to_view(),rich_style_inherit(),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    var mono_shape=ui_internal::text_shape_rich_styled(&ctx,mono_spans.as_span(),code_style,c_none())
    if(mono_shape.glyphs.size()!=2u){return fail("inherit-mono-glyphs")}
    var mg0=unsafe(mono_shape.glyphs.get_ptr(0)[0]); var mg1=unsafe(mono_shape.glyphs.get_ptr(1)[0])
    if(mg0.face!=3u32){unsafe{printf("inherit mono face=%u\n",mg0.face as int)};return fail("inherit-mono-face")}
    if(mg0.advance_q!=mg1.advance_q){return fail("inherit-mono-advance")}
    // An inherited span keeps the role weight too (BodyStrong -> bold face).
    var strong_style=Theme.light().text(TextRole.BodyStrong)
    var strong_text=string("A")
    var strong_spans=vector<RichSpan>()
    strong_spans.push(make_rich(strong_text.to_view(),rich_style_inherit(),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    var strong_shape=ui_internal::text_shape_rich_styled(&ctx,strong_spans.as_span(),strong_style,c_none())
    if(strong_shape.glyphs.size()!=1u){return fail("inherit-weight-glyphs")}
    var sg=unsafe(strong_shape.glyphs.get_ptr(0)[0])
    if(sg.face!=1u32){unsafe{printf("inherit weight face=%u\n",sg.face as int)};return fail("inherit-weight-face")}
    // Letter spacing changes advances in the rich path as well.
    var plain=vector<RichSpan>(); var spaced=vector<RichSpan>()
    var two=string("AA")
    plain.push(make_rich(two.to_view(),rich_style_inherit(),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    var ls=rich_style_inherit(); ls.letter_spacing=0.1f
    spaced.push(make_rich(two.to_view(),ls,ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    var base=Theme.light().text(TextRole.Body)
    var p=ui_internal::text_shape_rich_styled(&ctx,plain.as_span(),base,c_none())
    var s=ui_internal::text_shape_rich_styled(&ctx,spaced.as_span(),base,c_none())
    var d=s.metrics.width-p.metrics.width
    if(!(d>2.7f && d<2.9f)){unsafe{printf("rich letter spacing delta=%.4f\n",d)};return fail("rich-letter-spacing")}
    unsafe{printf("shaping rich_inherit mono_face=%u mono_adv=%d weight_face=%u ls_delta=%.4f\n",mg0.face as int,mg0.advance_q,sg.face as int,d)}
    p.close(); s.close(); mono_shape.close(); strong_shape.close(); set.close()
    return true
}

func check_heavy_weight() : bool {
    // FontWeight.Heavy (CSS 800) must resolve to a real 800-weight face when
    // one is loaded; with only Regular+Bold available it picks the closer Bold
    // face rather than falling back to Regular.
    var loaded=load_styled_set()
    if(loaded is Result.Err){return fail("heavy-set")}
    var Ok(set)=loaded else return false
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var heavy_style=Theme.light().text(TextRole.Body)
    heavy_style.weight=FontWeight.Heavy
    var heavy_shape=ui_internal::text_shape_run(&ctx,string_view("A"),heavy_style,c_none())
    if(heavy_shape.glyphs.size()!=1u){return fail("heavy-glyphs")}
    var hg=unsafe(heavy_shape.glyphs.get_ptr(0)[0])
    if(hg.face!=1u32){unsafe{printf("heavy face=%u\n",hg.face as int)};return fail("heavy-face")}
    // The style layer must keep the enum value intact.
    var st=Style.new().text_style(heavy_style)
    var th=Theme.light()
    var rs=ui_internal::style_resolve(st,&th)
    if(rs.text.weight!=FontWeight.Heavy){return fail("heavy-resolve")}
    heavy_shape.close(); set.close()
    return true
}

func check_rich_cache() : bool {
    var loaded=load_styled_set()
    if(loaded is Result.Err){return fail("rich-cache-set")}
    var Ok(set)=loaded else return false
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var t1=repeated("A ",125u32); var t2=repeated("A ",125u32)
    var t3=repeated("A ",125u32); var t4=repeated("A ",125u32)
    var spans=vector<RichSpan>()
    spans.push(make_rich(t1.to_view(),make_rich_style(FontWeight.Regular,false,FontFamily.Ui,14.0f),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans.push(make_rich(t2.to_view(),make_rich_style(FontWeight.Bold,false,FontFamily.Ui,14.0f),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans.push(make_rich(t3.to_view(),make_rich_style(FontWeight.Regular,true,FontFamily.Ui,14.0f),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans.push(make_rich(t4.to_view(),make_rich_style(FontWeight.Regular,false,FontFamily.Mono,14.0f),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    var first=ui_internal::text_shape_rich_styled(&ctx,spans.as_span(),style(),c_none()); first.close()
    var hits0=set.cache_hits; var miss0=set.cache_misses
    var st=std::chrono::Instant.now()
    var i:u32=0u32
    while(i<10u32){var s2=ui_internal::text_shape_rich_styled(&ctx,spans.as_span(),style(),c_none());s2.close();i=i+1u32}
    var us=st.elapsed().as_micros() as double/10.0
    if(set.cache_hits<=hits0 || set.cache_misses!=miss0){return fail("rich-cache-hit")}
    if(unsafe(ui_internal::text_shape_cache_entries(&raw mut set))>64u32){return fail("rich-cache-bound")}
    var t5=repeated("A ",250u32); var t6=repeated("A ",250u32)
    var t7=repeated("A ",250u32); var t8=repeated("A ",250u32)
    var spans2=vector<RichSpan>()
    spans2.push(make_rich(t5.to_view(),make_rich_style(FontWeight.Regular,false,FontFamily.Ui,14.0f),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans2.push(make_rich(t6.to_view(),make_rich_style(FontWeight.Bold,false,FontFamily.Ui,14.0f),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans2.push(make_rich(t7.to_view(),make_rich_style(FontWeight.Regular,true,FontFamily.Ui,14.0f),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    spans2.push(make_rich(t8.to_view(),make_rich_style(FontWeight.Regular,false,FontFamily.Mono,14.0f),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
    var seed2=ui_internal::text_shape_rich_styled(&ctx,spans2.as_span(),style(),c_none()); seed2.close()
    var hits2=set.cache_hits
    var st2=std::chrono::Instant.now()
    i=0u32
    while(i<10u32){var s4=ui_internal::text_shape_rich_styled(&ctx,spans2.as_span(),style(),c_none());s4.close();i=i+1u32}
    var us2=st2.elapsed().as_micros() as double/10.0
    if(set.cache_hits<=hits2){return fail("rich-cache-2k-hit")}
    var miss_before=set.cache_misses
    unsafe { spans.get_ptr(1).style.size=24.0f }
    var s3=ui_internal::text_shape_rich_styled(&ctx,spans.as_span(),style(),c_none());s3.close()
    if(set.cache_misses<=miss_before){return fail("rich-cache-style-key")}
    unsafe{printf("shaping rich_cache 1k_us=%.0f 2k_us=%.0f hits=%u misses=%u entries=%u bytes=%llu\n",us,us2,set.cache_hits,set.cache_misses,ui_internal::text_shape_cache_entries(&raw mut set),set.cache_bytes)}
    set.close()
    return true
}

func check_rich_decor() : bool {
    var loaded=load_styled_set()
    if(loaded is Result.Err){return fail("decor-set")}
    var Ok(set)=loaded else return false
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var b=ui_internal::new_view_builder(64u32,320.0f,140.0f)
    var root=ui_internal::view_root(&b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var col=b.column(key("dc"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(8.0f)))
    b.child(root,col)
    var spans=vector<RichSpan>()
    var s1=string("Under"); var s2=string("Strike"); var s3=string("Over")
    var r=make_rich_style(FontWeight.Bold,false,FontFamily.Ui,18.0f)
    spans.push(make_rich(s1.to_view(),r,ColorToken.Primary,ColorToken.Selection,Option.Some<string_view>("https://example.com/a"),TEXT_DECORATION_UNDERLINE))
    spans.push(make_rich(s2.to_view(),r,ColorToken.Danger,ColorToken.SurfaceSunken,Option.None<string_view>(),TEXT_DECORATION_STRIKETHROUGH))
    spans.push(make_rich(s3.to_view(),r,ColorToken.Success,ColorToken.Transparent,Option.None<string_view>(),TEXT_DECORATION_OVERLINE))
    var node=b.rich_text_styled(key("decor"),spans.as_span(),Style.new().width(Dim.Px(300.0f)).height(Dim.Auto()).wrap(WrapMode.NoWrap).text_align(TextAlign.Start))
    b.child(col,node)
    var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),320.0f,140.0f)
    var ls=ui_internal::new_layout_state(64u32); var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var ds=ui_internal::DisplayState.new(64u32)
    var _n=ui_internal::display_build(&mut ds,&b,&ls,&Theme.light(),&ctx,Size.new(320.0f,140.0f))
    if(ds.list.glyphs.size()<10u){return fail("decor-glyphs")}
    var theme=Theme.light()
    var first=unsafe(ds.list.glyphs.get_ptr(0)[0])
    if(!color_eq(first.background,theme.color(ColorToken.Selection))){return fail("decor-bg-meta")}
    if(first.decoration!=TEXT_DECORATION_UNDERLINE || first.link.size()==0u){return fail("decor-meta")}
    var bg_rects=0u32; var dec_rects=0u32
    var ci:size_t=0u
    while(ci<ds.list.commands.size()){
        var c=unsafe(ds.list.commands.get_ptr(ci)[0])
        if(c.kind==ui_internal::DisplayCommandKind.Rect){
            if(color_eq(c.color,theme.color(ColorToken.Selection))){bg_rects=bg_rects+1u32}
            if(color_eq(c.color,theme.color(ColorToken.Primary)) && c.rect.h<3.0f){dec_rects=dec_rects+1u32}
            if(color_eq(c.color,theme.color(ColorToken.Danger)) && c.rect.h<3.0f){dec_rects=dec_rects+1u32}
        }
        ci=ci+1u
    }
    if(bg_rects==0u32 || dec_rects<2u32){unsafe{printf("decor rects bg=%u dec=%u\n",bg_rects,dec_rects)};return fail("decor-rects")}
    var buf=ui_internal::ColorBuffer.new(320u32,140u32)
    var rr=unsafe(ui_internal::Rasterizer.new_with_atlas(&raw mut buf,&raw mut ds.atlas))
    var _st=rr.render(&ds.list)
    var bx=(first.pen_x+2.0f) as u32; var by=(first.line_top+1.0f) as u32
    var bgp=ui_internal::raster_pixel(&buf,bx,by)
    var want=theme.color(ColorToken.Selection)
    if(bgp.r!=want.r || bgp.g!=want.g || bgp.b!=want.b || bgp.a!=want.a){unsafe{printf("decor bg px %u,%u,%u,%u\n",bgp.r,bgp.g,bgp.b,bgp.a)};return fail("decor-bg-pixel")}
    var outside=ui_internal::raster_pixel(&buf,bx,(first.line_top-2.0f) as u32)
    var surf=theme.color(ColorToken.Surface)
    if(outside.r!=surf.r || outside.g!=surf.g || outside.b!=surf.b){return fail("decor-bleed")}
    unsafe{printf("shaping decor glyphs=%u bg_rects=%u dec_rects=%u bg=(%u,%u,%u)\n",ds.list.glyphs.size() as int,bg_rects,dec_rects,bgp.r,bgp.g,bgp.b)}
    set.close()
    return true
}

func check_cache() : bool {
    var set=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut set,asset_font()))){return fail("cache-set")}
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var t=string(); var i:u32=0u32; while(i<1000u32){t.append_view("A");i=i+1u32}
    var c=TextConstraints{max_width:0.0f,max_lines:0u16,wrap:WrapMode.NoWrap,overflow:TextOverflow.Clip,tab_size:4u8,direction:Direction.Ltr}
    var first=ui_internal::text_shape_run(&ctx,t.to_view(),style(),c); var cold=first.metrics
    var hits0=set.cache_hits; var miss0=set.cache_misses
    first.close()
    var st=std::chrono::Instant.now()
    var j:u32=0u32
    while(j<10u32){var s2=ui_internal::text_shape_run(&ctx,t.to_view(),style(),c);s2.close();j=j+1u32}
    var us=st.elapsed().as_micros() as double / 10.0
    if(set.cache_hits <= hits0 || set.cache_misses != miss0){return fail("cache-hit")}
    // P7.5: alternate two runs. A single-entry cache would evict on every
    // switch and record misses; the bounded multi-entry cache must hit both.
    var alt_a=string("Alpha"); var alt_b=string("Beta")
    var seed_a=ui_internal::text_shape_run(&ctx,alt_a.to_view(),style(),c); seed_a.close()
    var seed_b=ui_internal::text_shape_run(&ctx,alt_b.to_view(),style(),c); seed_b.close()
    var alt_hits=set.cache_hits; var alt_miss=set.cache_misses
    var k:u32=0u32
    while(k<10u32){
        var ra=ui_internal::text_shape_run(&ctx,alt_a.to_view(),style(),c); ra.close()
        var rb=ui_internal::text_shape_run(&ctx,alt_b.to_view(),style(),c); rb.close()
        k=k+1u32
    }
    if(set.cache_hits <= alt_hits || set.cache_misses != alt_miss){return fail("cache-multi-entry")}
    var p=string(); i=0u32; while(i<2000u32){p.append_view("A");i=i+1u32}
    var cw=TextConstraints{max_width:400.0f,max_lines:0u16,wrap:WrapMode.Wrap,overflow:TextOverflow.Clip,tab_size:4u8,direction:Direction.Ltr}
    var coldp=ui_internal::text_shape_run(&ctx,p.to_view(),style(),cw); var coldus=0.0
    coldp.close()
    var st2=std::chrono::Instant.now()
    j=0u32; while(j<10u32){var q=ui_internal::text_shape_run(&ctx,p.to_view(),style(),cw);q.close();j=j+1u32}
    var us2=st2.elapsed().as_micros() as double / 10.0
    var st3=style(); st3.size=13.0f
    var miss_before=set.cache_misses
    var sx=ui_internal::text_shape_run(&ctx,t.to_view(),st3,c); sx.close()
    if(set.cache_misses <= miss_before){return fail("cache-invalidate")}
    unsafe{printf("shaping cache 1k_cached_us=%.0f 2k_cached_us=%.0f hits=%u misses=%u evictions=%u bytes=%llu\n",us,us2,set.cache_hits,set.cache_misses,set.cache_evictions,set.cache_bytes)}
    set.close()
    return true
}
@direct_init
public struct RichApp { var nothing : u8 }
impl Application for RichApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("col"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(12.0f)))
        b.child(root,col)
        var spans=vector<TextSpan>()
        var tr=TextFeatures{ligatures:false,tabular_numbers:false,slashed_zero:false,stylistic_set:0u8,raw_tags:zeroed<[0]u32>()}
        spans.push(TextSpan{text:"Bold",role:TextRole.BodyStrong,color:ColorToken.Primary,weight:FontWeight.Bold,italic:false,family:FontFamily.Ui,features:tr,link:Option.Some<string_view>("https://example.com/bold"),decoration:1u8})
        spans.push(TextSpan{text:" normal ",role:TextRole.Body,color:ColorToken.OnSurface,weight:FontWeight.Regular,italic:false,family:FontFamily.Ui,features:tr,link:Option.None<string_view>(),decoration:0u8})
        spans.push(TextSpan{text:"italic",role:TextRole.Body,color:ColorToken.Success,weight:FontWeight.Regular,italic:true,family:FontFamily.Ui,features:tr,link:Option.None<string_view>(),decoration:2u8})
        spans.push(TextSpan{text:" linked and more text",role:TextRole.Body,color:ColorToken.Danger,weight:FontWeight.Semibold,italic:false,family:FontFamily.Ui,features:tr,link:Option.Some<string_view>("https://example.com"),decoration:0u8})
        var r=b.rich_text(key("rich"),spans.as_span(),Style.new().width(Dim.Px(180.0f)).height(Dim.Auto()).wrap(WrapMode.Wrap).max_lines(4u16).text_overflow(TextOverflow.Ellipsis))
        b.child(col,r)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func run_rich(update : bool) : bool {
    var app=RichApp{nothing:0u8}
    var o=Options.make(); o.width=400; o.height=160; o.headless=true; o.fixed_time=true; o.max_frames=1u32; o.scale=1.0f; o.font_file=asset_font()
    var shot_path=png_path("rich_1x.png",update)
    var shot=run_headless_shot(&mut app,o,shot_path.as_view())
    if(shot is Result.Err){return fail("rich-shot")}
    if(update){return true}
    var out=png_path("rich_1x.png",false); var exp=png_path("rich_1x.png",true)
    var ra=fs::read(&out.as_path()); var rb=fs::read(&exp.as_path())
    if(ra is Result.Err || rb is Result.Err){return fail("rich-read")}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    if(da.size()!=db.size()){return fail("rich-size")}
    var i:size_t=0u; while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return fail("rich-golden")};i=i+1u}
    return true
}

func run_rich2(update : bool) : bool {
    var app=RichApp{nothing:0u8}
    var o=Options.make(); o.width=400; o.height=180; o.headless=true; o.fixed_time=true; o.max_frames=1u32; o.scale=2.0f; o.font_file=asset_font()
    var shot_path=png_path("rich_2x.png",update)
    var shot=run_headless_shot(&mut app,o,shot_path.as_view())
    if(shot is Result.Err){return fail("rich2-shot")}
    if(update){return true}
    var out=png_path("rich_2x.png",false); var exp=png_path("rich_2x.png",true)
    var ra=fs::read(&out.as_path()); var rb=fs::read(&exp.as_path())
    if(ra is Result.Err || rb is Result.Err){return fail("rich2-read")}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    if(da.size()!=db.size()){return fail("rich2-size")}
    var i:size_t=0u; while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return fail("rich2-golden")};i=i+1u}
    return true
}
@direct_init
public struct StyledRichApp { var nothing : u8 }
impl Application for StyledRichApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("scol"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(12.0f)))
        b.child(root,col)
        var spans=vector<RichSpan>()
        var s1=string("Bold "); var s2=string("Italic "); var s3=string("Mono "); var s4=string("Size24")
        spans.push(make_rich(s1.to_view(),make_rich_style(FontWeight.Bold,false,FontFamily.Ui,18.0f),ColorToken.Primary,ColorToken.Selection,Option.Some<string_view>("https://example.com/bold"),TEXT_DECORATION_UNDERLINE))
        spans.push(make_rich(s2.to_view(),make_rich_style(FontWeight.Regular,true,FontFamily.Ui,18.0f),ColorToken.Success,ColorToken.SurfaceSunken,Option.None<string_view>(),TEXT_DECORATION_STRIKETHROUGH))
        spans.push(make_rich(s3.to_view(),make_rich_style(FontWeight.Regular,false,FontFamily.Mono,16.0f),ColorToken.Danger,ColorToken.Transparent,Option.None<string_view>(),TEXT_DECORATION_OVERLINE))
        spans.push(make_rich(s4.to_view(),make_rich_style(FontWeight.Bold,false,FontFamily.Ui,24.0f),ColorToken.OnSurface,ColorToken.Transparent,Option.None<string_view>(),0u8))
        var r=b.rich_text_styled(key("styled-rich"),spans.as_span(),Style.new().width(Dim.Px(300.0f)).height(Dim.Auto()).wrap(WrapMode.Wrap).max_lines(3u16))
        b.child(col,r)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func run_rich_style(scale : float, update : bool) : bool {
    var app=StyledRichApp{nothing:0u8}
    var o=Options.make(); o.width=400; o.height=170; o.headless=true; o.fixed_time=true; o.max_frames=1u32; o.scale=scale; o.font_file=asset_font()
    var name=string("rich_style_1x.png"); if(scale>1.5f){name=string("rich_style_2x.png")}
    var shot_path=png_path(name.to_view(),update)
    var shot=run_headless_shot(&mut app,o,shot_path.as_view())
    if(shot is Result.Err){return fail("rich-style-shot")}
    if(update){return true}
    var out=png_path(name.to_view(),false); var exp=png_path(name.to_view(),true)
    var ra=fs::read(&out.as_path()); var rb=fs::read(&exp.as_path())
    if(ra is Result.Err || rb is Result.Err){return fail("rich-style-read")}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    if(da.size()!=db.size()){return fail("rich-style-size")}
    var i:size_t=0u; while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return fail("rich-style-golden")};i=i+1u}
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
    if(!run_rich(up)){return false}
    if(!run_rich2(up)){return false}
    if(!run_rich_style(1.0f,up)){return false}
    if(!run_rich_style(2.0f,up)){return false}
    return true
}
public func run_shaping_tests() : bool {
    var set=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut set,asset_font()))){return fail("set")}
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    if(!check_kerning(&ctx)){return false}
    if(!check_cluster(&ctx)){return false}
    if(!check_fallback(&ctx)){return false}
    if(!check_breaks(&ctx)){return false}
    if(!check_newline_breaks(&ctx)){return false}
    if(!check_rich()){return false}
    if(!check_rich_display()){return false}
    if(!check_mixed_faces()){return false}
    if(!check_rich_inheritance()){return false}
    if(!check_heavy_weight()){return false}
    if(!check_rich_cache()){return false}
    if(!check_rich_decor()){return false}
    if(!check_cache()){return false}
    if(!pngs()){return false}
    set.close()
    return true
}
}

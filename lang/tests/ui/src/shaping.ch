// P2.3 shaping/cluster/line-break tests (own shaper; no GPOS/GSUB claim).
using std::vector;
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
func rich_spans() : vector<TextSpan> {
    var spans=vector<TextSpan>()
    var tr=TextFeatures{ligatures:false,tabular_numbers:false,slashed_zero:false,stylistic_set:0u8,raw_tags:zeroed<[0]u32>()}
    spans.push(TextSpan{text:"Bold",role:TextRole.BodyStrong,color:ColorToken.Primary,weight:FontWeight.Bold,italic:false,family:FontFamily.Ui,features:tr,link:Option.Some<string_view>("https://example.com/bold"),decoration:1u8})
    spans.push(TextSpan{text:" normal ",role:TextRole.Body,color:ColorToken.OnSurface,weight:FontWeight.Regular,italic:false,family:FontFamily.Ui,features:tr,link:Option.None<string_view>(),decoration:0u8})
    spans.push(TextSpan{text:"e",role:TextRole.Body,color:ColorToken.Success,weight:FontWeight.Regular,italic:true,family:FontFamily.Ui,features:tr,link:Option.None<string_view>(),decoration:2u8})
    spans.push(TextSpan{text:"\u0301",role:TextRole.Body,color:ColorToken.Danger,weight:FontWeight.Regular,italic:false,family:FontFamily.Ui,features:tr,link:Option.None<string_view>(),decoration:0u8})
    return spans
}
func check_rich(ctx : &TextContext) : bool {
    var spans=rich_spans(); var c=c_wrap(260.0f,4u16,TextOverflow.Ellipsis)
    var m=ctx.measure_rich(spans.as_span(),style(),c)
    if(m.width<=0.0f || m.lines==0u32){return fail("rich-measure")}
    var sh=ui_internal::text_shape_rich(ctx,spans.as_span(),style(),c)
    if(sh.glyphs.size()==0u){return fail("rich-glyphs")}
    // The final span starts with a combining mark; it must stay in the preceding cluster.
    var last=unsafe(sh.glyphs.get_ptr(sh.glyphs.size()-1u)[0])
    var prev=unsafe(sh.glyphs.get_ptr(sh.glyphs.size()-2u)[0])
    if(last.cluster != prev.cluster){return fail("rich-cluster")}
    unsafe{printf("shaping rich lines=%u width=%.3f glyphs=%u span_last=%u\n",m.lines,m.width,sh.glyphs.size() as int,last.span as int)}
    sh.close(); return true
}
func check_rich_display(ctx : &TextContext) : bool {
    var b=ui_internal::new_view_builder(64u32,260.0f,140.0f)
    var root=ui_internal::view_root(&b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var spans=rich_spans()
    var r=b.rich_text(key("rich"),spans.as_span(),Style.new().width(Dim.Px(180.0f)).height(Dim.Auto()).wrap(WrapMode.Wrap))
    b.child(root,r)
    var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),260.0f,140.0f)
    var ls=ui_internal::new_layout_state(64u32); var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var ds=ui_internal::DisplayState.new(64u32); var _n=ui_internal::display_build(&mut ds,&b,&ls,&Theme.light(),ctx,Size.new(260.0f,140.0f))
    if(ds.list.glyphs.size()==0u){return fail("rich-display-glyphs")}
    var has_link=false; var color_varied=false
    var g0=unsafe(ds.list.glyphs.get_ptr(0)[0]); var c0=g0.color
    var i:size_t=0u; while(i<ds.list.glyphs.size()){var q=unsafe(ds.list.glyphs.get_ptr(i)[0]);if(q.link.size()>0u){has_link=true};if(q.color.r!=c0.r||q.color.g!=c0.g||q.color.b!=c0.b){color_varied=true};i=i+1u}
    if(!has_link || !color_varied){return fail("rich-display-meta")}
    unsafe{printf("shaping rich_display glyphs=%u link=%d color=1\n",ds.list.glyphs.size() as int,has_link as int)}
    return true
}
func check_cache() : bool {
    var set=ui_internal::text_font_set_new()
    if(!ui_internal::text_font_set_add_path(&raw mut set,asset_font())){return fail("cache-set")}
    var ctx=ui_internal::text_context_from_set(&raw mut set)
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
    var shot=run_headless_shot(&mut app,o,png_path("rich_1x.png",update).as_view())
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
    var shot=run_headless_shot(&mut app,o,png_path("rich_2x.png",update).as_view())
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
    if(!check_rich(&ctx)){return false}
    if(!check_rich_display(&ctx)){return false}
    if(!check_cache()){return false}
    if(!pngs()){return false}
    set.close()
    return true
}
}

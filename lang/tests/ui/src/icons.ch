// P2.7 vector path and built-in icon tests.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;
using ui_internal::DisplayState;
using ui_internal::ColorBuffer;
using ui_internal::Rasterizer;
using ui_internal::raster_pixel;
using ui_internal::new_painter;

public namespace icon_tests {
func fail(name : *char) : bool { unsafe { printf("icons FAIL %s\n", name) }; return false }
func same_file(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a);var pb=path::PathBuf.from(b);var ra=fs::read(&pa.as_path());var rb=fs::read(&pb.as_path())
    if(ra is Result.Err||rb is Result.Err){return false};var Ok(da)=ra else return false;var Ok(db)=rb else return false
    if(da.size()!=db.size()){return false};var i:size_t=0u;while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return false};i=i+1u};return true
}
func check_paths() : bool {
    var cmds=vector<PathCommand>()
    cmds.push(PathCommand.MoveTo(Point.new(2.0f,2.0f)));cmds.push(PathCommand.LineTo(Point.new(20.0f,2.0f)));cmds.push(PathCommand.LineTo(Point.new(20.0f,20.0f)));cmds.push(PathCommand.Close())
    var p=Path{commands:cmds,fill_rule:0u8};var f=path_flatten(&p)
    if(!f.valid || f.points.size()<4u || f.ends.size()!=1u){return fail("fill-flatten")}
    var c2=vector<PathCommand>();c2.push(PathCommand.MoveTo(Point.new(2.0f,2.0f)));c2.push(PathCommand.CubicTo(Point.new(8.0f,0.0f),Point.new(16.0f,24.0f),Point.new(22.0f,2.0f)));var p2=Path{commands:c2,fill_rule:0u8};var f2=path_flatten(&p2)
    if(f2.points.size()<4u){return fail("cubic-flatten")}
    var c3=vector<PathCommand>();c3.push(PathCommand.MoveTo(Point.new(2.0f,12.0f)));c3.push(PathCommand.ArcTo(8.0f,8.0f,0.0f,false,true,Point.new(22.0f,12.0f)));var p3=Path{commands:c3,fill_rule:0u8};var f3=path_flatten(&p3)
    if(f3.points.size()<4u){return fail("arc-flatten")}
    var rel=vector<PathCommand>();rel.push(PathCommand.MoveTo(Point.new(4.0f,4.0f)));rel.push(PathCommand.HorizontalBy(8.0f));rel.push(PathCommand.VerticalBy(8.0f));rel.push(PathCommand.HorizontalBy(-8.0f));rel.push(PathCommand.Close());var pr=Path{commands:rel,fill_rule:0u8};var fr=path_flatten(&pr)
    if(!fr.valid || fr.points.size()<5u || fr.bounds.x!=4.0f || fr.bounds.w!=8.0f || fr.bounds.h!=8.0f){return fail("relative-path")}
    var sm=vector<PathCommand>();sm.push(PathCommand.MoveTo(Point.new(2.0f,2.0f)));sm.push(PathCommand.QuadTo(Point.new(6.0f,0.0f),Point.new(10.0f,2.0f)));sm.push(PathCommand.SmoothQuadTo(Point.new(18.0f,2.0f)));sm.push(PathCommand.SmoothCubicTo(Point.new(20.0f,8.0f),Point.new(22.0f,2.0f)));var ps=Path{commands:sm,fill_rule:0u8};var fs=path_flatten(&ps)
    if(!fs.valid || fs.points.size()<6u){return fail("smooth-path")}
    var ar=vector<PathCommand>();ar.push(PathCommand.MoveTo(Point.new(2.0f,12.0f)));ar.push(PathCommand.ArcBy(8.0f,8.0f,0.0f,false,true,Point.new(20.0f,0.0f)));var pa=Path{commands:ar,fill_rule:0u8};var fa=path_flatten(&pa);if(!fa.valid || fa.points.size()<4u){return fail("relative-arc")}
    var bad=vector<PathCommand>();bad.push(PathCommand.MoveTo(Point.new(0.0f,0.0f)));bad.push(PathCommand.LineTo(ui_internal::path_point_from_bits(0x7fc00000u32,0x40800000u32)));var pb=Path{commands:bad,fill_rule:0u8};var fb=path_flatten(&pb)
    if(fb.valid){return fail("invalid-path")}
    var v=path_validate(&pb);if(v is Result.Ok){return fail("invalid-typed")}
    var b=path_bounds(&pb);if(b is Result.Ok){return fail("invalid-bounds")}
    return true
}
func clone_cmds(src : &vector<PathCommand>) : vector<PathCommand> {
    var out=vector<PathCommand>();var i:size_t=0u
    while(i<src.size()){out.push(unsafe(src.get_ptr(i)[0]));i=i+1u}
    return out
}
func check_parser() : bool {
    var a=path_parse("M 4 4 h 8 v 8 h -8 z")
    if(a is Result.Err){return fail("parse-abs-rel")}
    var Ok(pa)=a else return false
    var fa=path_flatten(&pa);if(!fa.valid || fa.bounds.x!=4.0f || fa.bounds.w!=8.0f){return fail("parse-bounds")}
    var b=path_parse("m 2 2 l 4 0 l 0 4 z")
    if(b is Result.Err){return fail("parse-relative")}
    var c=path_parse("M 2 2 C 4 0 8 0 10 2 S 16 4 20 2 Q 22 6 24 2 T 28 2 A 4 4 0 0 1 32 6 Z")
    if(c is Result.Err){return fail("parse-curves-arcs")}
    var Ok(pc)=c else return false
    if(path_validate(&pc) is Result.Err){return fail("parse-validate")}
    var bad1=path_parse("M 1");if(bad1 is Result.Ok){return fail("parse-malformed-missing")}
    var bad2=path_parse("M 1 2 X 3 4");if(bad2 is Result.Ok){return fail("parse-malformed-command")}
    var bad3=path_parse("M 0 0 A 4 4 0 2 0 8 8");if(bad3 is Result.Ok){return fail("parse-arc-flags")}
    return true
}
func check_path_raster() : bool {
    var ds=DisplayState.new(32u32);var theme=Theme.light();var p=new_painter(&raw mut ds.list,&raw mut theme,Size.new(32.0f,32.0f))
    var cmds=vector<PathCommand>();cmds.push(PathCommand.MoveTo(Point.new(4.0f,4.0f)));cmds.push(PathCommand.LineTo(Point.new(20.0f,4.0f)));cmds.push(PathCommand.LineTo(Point.new(20.0f,20.0f)));cmds.push(PathCommand.LineTo(Point.new(4.0f,20.0f)));cmds.push(PathCommand.Close())
    var fill=Path{commands:cmds,fill_rule:0u8};p.path(&fill,Color.rgba(255u8,0u8,0u8,255u8))
    var buf=ColorBuffer.new(32u32,32u32);var r=Rasterizer.new(&raw mut buf);var st=r.render(&ds.list)
    if(st.drawn==0u32){return fail("path-draw")}
    var inpx=raster_pixel(&buf,8u32,8u32);if(inpx.r!=255u8||inpx.g!=0u8){return fail("path-fill")}
    var outpx=raster_pixel(&buf,26u32,26u32);if(outpx.a!=0u8){return fail("path-outside")}
    // Even-odd vs nonzero: inner contour has the same orientation.
    var hole=vector<PathCommand>();hole.push(PathCommand.MoveTo(Point.new(2.0f,2.0f)));hole.push(PathCommand.LineTo(Point.new(30.0f,2.0f)));hole.push(PathCommand.LineTo(Point.new(30.0f,30.0f)));hole.push(PathCommand.LineTo(Point.new(2.0f,30.0f)));hole.push(PathCommand.Close());hole.push(PathCommand.MoveTo(Point.new(10.0f,10.0f)));hole.push(PathCommand.LineTo(Point.new(22.0f,10.0f)));hole.push(PathCommand.LineTo(Point.new(22.0f,22.0f)));hole.push(PathCommand.LineTo(Point.new(10.0f,22.0f)));hole.push(PathCommand.Close())
    var pn=Path{commands:clone_cmds(&hole),fill_rule:0u8};var pe=Path{commands:clone_cmds(&hole),fill_rule:1u8}
    var dsn=DisplayState.new(8u32);var pnt=new_painter(&raw mut dsn.list,&raw mut theme,Size.new(32.0f,32.0f));pnt.path(&pn,Color.rgba(0u8,255u8,0u8,255u8));var bn=ColorBuffer.new(32u32,32u32);var rn=Rasterizer.new(&raw mut bn);var _=rn.render(&dsn.list);if(raster_pixel(&bn,16u32,16u32).g!=255u8){return fail("nonzero-rule")}
    var dse=DisplayState.new(8u32);var pet=new_painter(&raw mut dse.list,&raw mut theme,Size.new(32.0f,32.0f));pet.path(&pe,Color.rgba(0u8,255u8,0u8,255u8));var be=ColorBuffer.new(32u32,32u32);var re=Rasterizer.new(&raw mut be);var _2=re.render(&dse.list);if(raster_pixel(&be,16u32,16u32).a!=0u8){return fail("evenodd-hole")}
    // Stroke: a horizontal stroke must cover the centerline, not a point away.
    var line=vector<PathCommand>();line.push(PathCommand.MoveTo(Point.new(2.0f,16.0f)));line.push(PathCommand.LineTo(Point.new(22.0f,16.0f)));var lp=Path{commands:line,fill_rule:0u8}
    var dss=DisplayState.new(4u32);var ps=new_painter(&raw mut dss.list,&raw mut theme,Size.new(32.0f,32.0f));ps.path_stroke(&lp,4.0f,Color.rgba(0u8,0u8,255u8,255u8));var bs=ColorBuffer.new(32u32,32u32);var rs=Rasterizer.new(&raw mut bs);var _3=rs.render(&dss.list)
    if(raster_pixel(&bs,12u32,16u32).b!=255u8){return fail("path-stroke")}
    if(raster_pixel(&bs,12u32,26u32).a!=0u8){return fail("path-stroke-outside")}
    var line2=vector<PathCommand>();line2.push(PathCommand.MoveTo(Point.new(8.0f,16.0f)));line2.push(PathCommand.LineTo(Point.new(16.0f,16.0f)));var lp2=Path{commands:line2,fill_rule:0u8}
    var dsc=DisplayState.new(4u32);var pc=new_painter(&raw mut dsc.list,&raw mut theme,Size.new(32.0f,32.0f));pc.path_stroke_style(&lp2,8.0f,StrokeCap.Round,StrokeJoin.Round,Color.rgba(0u8,128u8,0u8,255u8));var bc=ColorBuffer.new(32u32,32u32);var rc=Rasterizer.new(&raw mut bc);var _4=rc.render(&dsc.list)
    if(raster_pixel(&bc,18u32,16u32).g==0u8){return fail("path-round-cap")}
    // Clip and transform are applied to paths exactly like filled primitives.
    var clipcmds=vector<PathCommand>();clipcmds.push(PathCommand.MoveTo(Point.new(0.0f,0.0f)));clipcmds.push(PathCommand.LineTo(Point.new(32.0f,0.0f)));clipcmds.push(PathCommand.LineTo(Point.new(32.0f,32.0f)));clipcmds.push(PathCommand.LineTo(Point.new(0.0f,32.0f)));clipcmds.push(PathCommand.Close());var cp=Path{commands:clipcmds,fill_rule:0u8}
    var dclip=DisplayState.new(8u32);var pclip=new_painter(&raw mut dclip.list,&raw mut theme,Size.new(32.0f,32.0f));var _g=pclip.push_clip(Rect.new(0.0f,0.0f,16.0f,32.0f),0.0f);pclip.path(&cp,Color.rgba(10u8,20u8,30u8,255u8));var bclip=ColorBuffer.new(32u32,32u32);var rclip=Rasterizer.new(&raw mut bclip);var _5=rclip.render(&dclip.list)
    if(raster_pixel(&bclip,4u32,4u32).r!=10u8){return fail("path-clip-in")}
    if(raster_pixel(&bclip,24u32,4u32).a!=0u8){return fail("path-clip-out")}
    return true
}
func check_registry() : bool {
    if(ui_icons::list().size()!=24u){return fail("icon-count")}
    var s=ui_icons::find("settings");if(s is Option.None){return fail("icon-find")}
    var g=ui_icons::find("gear");if(g is Option.None){return fail("icon-alias")}
    var missing=ui_icons::find("does-not-exist");if(missing is Option.Some){return fail("icon-missing")}
    var Some(sid)=s else return false
    if(!ui_icons::name(sid).equals_with_len("settings",8u)){return fail("icon-name")}
    if(ui_icons::viewbox(sid)!=24.0f){return fail("icon-viewbox")}
    if(!ui_icons::title(sid).equals_with_len("Settings",8u)){return fail("icon-title")}
    var Some(gid)=g else return false
    var gn=ui_icons::name(gid);var sn=ui_icons::name(sid);if(!gn.equals(&sn)){return fail("icon-alias-id")}
    var k:u32=1u32
    while(k<=24u32){var ip=icon_path_for(IconId.make(k));if(ip.commands.size()==0u32){return fail("icon-empty")};if(path_validate(&ip) is Result.Err){return fail("icon-invalid")};k=k+1u32}
    return true
}
@direct_init
public struct IconSheetApp { var none : u8 }
impl Application for IconSheetApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("icons"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(8.0f)).gap(Space.XS))
        b.child(root,col)
        var sizes=vector<float>();sizes.push(16.0f);sizes.push(24.0f);sizes.push(32.0f);sizes.push(48.0f);var si:size_t=0u;var names=ui_icons::list()
        while(si<sizes.size()){
            var sz=unsafe(sizes.get_ptr(si)[0])
            var row=b.row(key_of("row",si as u64),Style.new().width(Dim.Fill()).height(Dim.Px(sz+4.0f)).gap(Space.XS));b.child(col,row)
            var i:size_t=0u
            while(i<names.size()){
                var nm=unsafe(names.get_ptr(i)[0]);var id=ui_icons::find(nm)
                if(id is Option.Some){var Some(x)=id else return Result.Ok<NodeId,UiError>(root);var n=b.icon(key_of("icon",(si*32u+i) as u64),x,Style.new().width(Dim.Px(sz)).height(Dim.Px(sz)).foreground(ColorToken.OnSurface));b.child(row,n)}
                i=i+1u
            }
            si=si+1u
        }
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init
public struct IconPerfApp { var count : u32 }
impl Application for IconPerfApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("perf-icons"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(4.0f)).gap(Space.XS));b.child(root,col)
        var names=ui_icons::list();var per_row:u32=40u32;var done:u32=0u32;var r:u32=0u32
        while(done<self.count){
            var row=b.row(key_of("perf-row",r as u64),Style.new().width(Dim.Fill()).height(Dim.Px(24.0f)).gap(Space.XS));b.child(col,row)
            var j:u32=0u32
            while(j<per_row && done<self.count){
                var nm=unsafe(names.get_ptr((done%24u32) as size_t)[0]);var id=ui_icons::find(nm)
                if(id is Option.Some){var Some(x)=id else return Result.Ok<NodeId,UiError>(root)
                    var n=b.icon(key_of("perf-icon",done as u64),x,Style.new().width(Dim.Px(20.0f)).height(Dim.Px(20.0f)).foreground(ColorToken.OnSurface));b.child(row,n)}
                done=done+1u32;j=j+1u32
            }
            r=r+1u32
        }
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func perf_1k() : bool {
    var app=IconPerfApp{count:1000u32};var o=Options.make();o.width=900;o.height=660;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.theme=ThemeMode.Light
    var t=std::chrono::Instant.now();var sh=run_headless_shot(&mut app,o,"/tmp/icons_1k.png");var us=t.elapsed().as_micros()
    if(sh is Result.Err){return fail("perf-shot")}
    unsafe{printf("icons_1k_us=%ld\n",us as long)}
    return true
}
func pngs() : bool {
    var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");var up=false
    if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var i:u32=0u32
    while(i<4u32){
        var scale=1.0f;if((i&1u32)==1u32){scale=2.0f}
        var dark=(i>=2u32)
        var name:string_view="icons_light_1x.png"
        if(i==1u32){name="icons_light_2x.png"} else if(i==2u32){name="icons_dark_1x.png"} else if(i==3u32){name="icons_dark_2x.png"}
        var app=IconSheetApp{none:0u8}
        var o=Options.make();o.width=1280;o.height=4*52+16;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale
        if(dark){o.theme=ThemeMode.Dark}else{o.theme=ThemeMode.Light}
        var dir=string("lang/tests/ui/fixtures/icons/");dir.append_view(&name);var exp=path::PathBuf.from(dir.to_view());var out=path::PathBuf.from("/tmp/icons_sheet.png");if(up){out=exp}
        var sh=run_headless_shot(&mut app,o,out.as_view());if(sh is Result.Err){return fail("png-shot")}
        if(!up && !same_file(out.as_view(),exp.as_view())){return fail("png-golden")}
        i=i+1u32
    }
    return true
}
public func run_icon_tests() : bool {
    if(!check_paths()){return false}
    if(!check_parser()){return false}
    if(!check_path_raster()){return false}
    if(!check_registry()){return false}
    if(!pngs()){return false}
    if(!perf_1k()){return false}
    return true
}
}

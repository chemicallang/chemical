// P2.9 gradient, shadow, opacity and transform tests.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using std::Unit;
using ui_internal::DisplayState;
using ui_internal::ColorBuffer;
using ui_internal::Rasterizer;
using ui_internal::raster_pixel;
using ui_internal::raster_save_png;
using ui_internal::new_painter;

public namespace effect_tests {
func fail(name : *char) : bool { unsafe { printf("effects FAIL %s\n", name) }; return false }
func same_file(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a);var pb=path::PathBuf.from(b);var ra=fs::read(&pa.as_path());var rb=fs::read(&pb.as_path())
    if(ra is Result.Err||rb is Result.Err){return false};var Ok(da)=ra else return false;var Ok(db)=rb else return false
    if(da.size()!=db.size()){return false};var i:size_t=0u;while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return false};i=i+1u};return true
}
func stop_vec(a:Color,b:Color,offs:float) : vector<GradientStop> {
    var stops=vector<GradientStop>();stops.push(GradientStop{offset:0.0f-offs,color:a});stops.push(GradientStop{offset:1.0f+offs,color:b});return stops
}
func stops2(a:Color,b:Color,offs:float) : Gradient { return Gradient.Linear(Point.new(0.0f,0.0f),Point.new(32.0f,0.0f),stop_vec(a,b,offs)) }
func gradient_checks() : bool {
    var theme=Theme.light();var ds=DisplayState.new(8u32);ds.list.viewport=Size.new(64.0f,64.0f);var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(64.0f,64.0f)))
    var g=stops2(Color.new(0u8,0u8,0u8),Color.new(255u8,255u8,255u8),0.0f);p.gradient_rect(Rect.new(0.0f,0.0f,32.0f,16.0f),g)
    var g2=Gradient.Radial(Point.new(48.0f,32.0f),12.0f,stop_vec(Color.new(255u8,255u8,255u8),Color.new(0u8,0u8,0u8),0.0f))
    p.gradient_rect(Rect.new(32.0f,16.0f,32.0f,32.0f),g2)
    var rounded=Gradient.Linear(Point.new(0.0f,32.0f),Point.new(32.0f,32.0f),stop_vec(Color.new(0u8,0u8,0u8),Color.new(255u8,255u8,255u8),0.0f));p.gradient_rounded_rect(Rect.new(0.0f,32.0f,32.0f,24.0f),8.0f,rounded)
    var pc=vector<PathCommand>();pc.push(PathCommand.MoveTo(Point.new(40.0f,40.0f)));pc.push(PathCommand.LineTo(Point.new(58.0f,40.0f)));pc.push(PathCommand.LineTo(Point.new(49.0f,56.0f)));pc.push(PathCommand.Close());var path=Path{commands:pc,fill_rule:0u8};p.gradient_path(&path,Gradient.Linear(Point.new(0.0f,32.0f),Point.new(32.0f,32.0f),stop_vec(Color.new(0u8,0u8,0u8),Color.new(255u8,255u8,255u8),0.0f)))
    var b=ColorBuffer.new(64u32,64u32);var r=unsafe(Rasterizer.new(&raw mut b));var st=r.render(&ds.list);if(st.drawn==0u32){return fail("gradient-draw")}
    var left=raster_pixel(&b,1u32,8u32);var right=raster_pixel(&b,30u32,8u32);if(left.r>=right.r){return fail("linear-order")}
    var out=raster_pixel(&b,40u32,2u32);if(out.a!=0u8){return fail("gradient-bounds")}
    var center=raster_pixel(&b,48u32,32u32);if(center.r<180u8){return fail("radial-center")}
    var tri=raster_pixel(&b,49u32,45u32);if(tri.a==0u8){return fail("gradient-path")}
    return true
}
func gradient_scale_checks() : bool {
    var theme=Theme.light()
    var ds=DisplayState.new(8u32); ds.list.viewport=Size.new(320.0f,200.0f)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(160.0f,100.0f)))
    var guard=p.push_transform(Transform2D.scale(2.0f,2.0f))
    var stops=vector<GradientStop>()
    stops.push(GradientStop{offset:0.0f,color:Color.rgba(255u8,0u8,0u8,255u8)})
    stops.push(GradientStop{offset:0.5f,color:Color.rgba(255u8,0u8,0u8,0u8)})
    stops.push(GradientStop{offset:1.0f,color:Color.rgba(255u8,0u8,0u8,0u8)})
    p.gradient_rect(Rect.new(0.0f,0.0f,160.0f,100.0f),Gradient.Radial(Point.new(80.0f,50.0f),50.0f,stops))
    var lin=vector<GradientStop>()
    lin.push(GradientStop{offset:0.0f,color:Color.rgba(20u8,60u8,220u8,255u8)})
    lin.push(GradientStop{offset:1.0f,color:Color.rgba(20u8,200u8,80u8,255u8)})
    p.gradient_rounded_rect(Rect.new(10.0f,10.0f,40.0f,20.0f),8.0f,Gradient.Linear(Point.new(10.0f,10.0f),Point.new(50.0f,10.0f),lin))
    var b=ColorBuffer.new(320u32,200u32);var r=unsafe(Rasterizer.new(&raw mut b));var st=r.render(&ds.list)
    if(st.drawn==0u32){return fail("grad-scale-draw")}
    var center=raster_pixel(&b,160u32,100u32)
    if(center.r<180u8 || center.a<200u8){return fail("grad-scale-center")}
    var corner=raster_pixel(&b,2u32,2u32)
    if(corner.a!=0u8){return fail("grad-scale-cutoff")}
    var inside=raster_pixel(&b,60u32,40u32)
    if(inside.a!=255u8){return fail("grad-scale-rounded-inside")}
    var cut=raster_pixel(&b,21u32,21u32)
    if(cut.a!=0u8){return fail("grad-scale-rounded-corner")}
    // Non-uniform device scale (elliptical radial wash): must use the fast
    // gradient path yet keep the logical circular falloff.
    var ds2=DisplayState.new(8u32); ds2.list.viewport=Size.new(200.0f,120.0f)
    var p2=unsafe(new_painter(&raw mut ds2.list,&raw mut theme,Size.new(100.0f,120.0f)))
    var g2=p2.push_transform(Transform2D.scale(2.0f,1.0f))
    var rs=vector<GradientStop>()
    rs.push(GradientStop{offset:0.0f,color:Color.rgba(255u8,0u8,0u8,255u8)})
    rs.push(GradientStop{offset:1.0f,color:Color.rgba(255u8,0u8,0u8,0u8)})
    p2.gradient_rect(Rect.new(0.0f,0.0f,100.0f,60.0f),Gradient.Radial(Point.new(50.0f,30.0f),30.0f,rs))
    var b2=ColorBuffer.new(200u32,120u32); var r2=unsafe(Rasterizer.new(&raw mut b2)); var st2=r2.render(&ds2.list)
    if(st2.drawn==0u32){return fail("grad-nonuniform-draw")}
    var c2=raster_pixel(&b2,100u32,30u32)
    if(c2.r<200u8 || c2.a<200u8){return fail("grad-nonuniform-center")}
    var mid2=raster_pixel(&b2,150u32,30u32)
    if(mid2.a<10u8 || mid2.a>160u8){return fail("grad-nonuniform-mid")}
    var out2=raster_pixel(&b2,190u32,30u32)
    if(out2.a>20u8){return fail("grad-nonuniform-edge")}
    return true
}
func shadow_checks() : bool {
    var theme=Theme.light();var ds=DisplayState.new(8u32);ds.list.viewport=Size.new(64.0f,64.0f);var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(64.0f,64.0f)))
    p.shadow(Rect.new(16.0f,16.0f,24.0f,24.0f),4.0f,Shadow{x:3.0f,y:4.0f,blur:8.0f,spread:2.0f,color:Color.rgba(0u8,0u8,0u8,180u8)})
    var b=ColorBuffer.new(64u32,64u32);var r=unsafe(Rasterizer.new(&raw mut b));var st=r.render(&ds.list);if(st.drawn==0u32){return fail("shadow-draw")}
    var near=raster_pixel(&b,30u32,24u32);var far=raster_pixel(&b,2u32,2u32);if(near.a==0u8){return fail("shadow-cover")};if(far.a>near.a){return fail("shadow-bounds")}
    return true
}
// The blur alpha must follow the Gaussian CDF: ~50% at the shadow edge, a
// smooth long tail, and no step at the 3-sigma cutoff. A wrong curve here
// paints flat grey slabs with a hard rim under every raised surface.
func shadow_falloff_checks() : bool {
    var theme=Theme.light();var ds=DisplayState.new(8u32);ds.list.viewport=Size.new(128.0f,128.0f)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(128.0f,128.0f)))
    p.shadow(Rect.new(40.0f,40.0f,40.0f,40.0f),0.0f,Shadow{x:0.0f,y:0.0f,blur:24.0f,spread:0.0f,color:Color.rgba(0u8,0u8,0u8,255u8)})
    var b=ColorBuffer.new(128u32,128u32);var r=unsafe(Rasterizer.new(&raw mut b));var st=r.render(&ds.list)
    if(st.drawn==0u32){return fail("shadow-falloff-draw")}
    var at_edge=raster_pixel(&b,36u32,60u32).a
    var out4=raster_pixel(&b,36u32,60u32).a
    var out12=raster_pixel(&b,28u32,60u32).a
    var out24=raster_pixel(&b,16u32,60u32).a
    var inside=raster_pixel(&b,60u32,60u32).a
    if(inside<240u8){return fail("shadow-falloff-inside")}
    // 4 px outside the edge with sigma 12 is ~37% coverage.
    if(out4<80u8 || out4>120u8){return fail("shadow-falloff-edge")}
    if(out12<35u8 || out12>75u8){return fail("shadow-falloff-mid")}
    if(out24>25u8){return fail("shadow-falloff-tail")}
    if(!(inside>out4 && out4>out12 && out12>out24)){return fail("shadow-falloff-monotone")}
    // No hard step: the last two samples must not drop by more than the curve allows.
    var far=raster_pixel(&b,8u32,60u32).a
    if(far>8u8){return fail("shadow-falloff-cutoff")}
    if(out24>0u8 && far>out24){return fail("shadow-falloff-order")}
    if(at_edge<out4){return fail("shadow-falloff-inverted")}
    return true
}
// A cached shadow mask must still be clipped by the shadow command's clip:
// otherwise a clipped shadow (preview sheet, dialog body) paints its full
// blurred extent over unrelated pixels once the mask cache is warm.
func shadow_clip_checks() : bool {
    var theme=Theme.light()
    var ds=DisplayState.new(8u32)
    ds.list.viewport=Size.new(128.0f,128.0f)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(128.0f,128.0f)))
    var sh=Shadow{x:0.0f,y:2.0f,blur:8.0f,spread:0.0f,color:Color.rgba(0u8,0u8,0u8,255u8)}
    // Warm the mask cache with an identical unclipped shadow far away.
    p.shadow(Rect.new(80.0f,80.0f,20.0f,20.0f),2.0f,sh)
    // Identical parameters (same cache key) but clipped to 10..30 x 10..30.
    {var g=p.push_clip(Rect.new(10.0f,10.0f,20.0f,20.0f),0.0f);p.shadow(Rect.new(20.0f,20.0f,20.0f,20.0f),2.0f,sh)}
    var b=ColorBuffer.new(128u32,128u32)
    var r=unsafe(Rasterizer.new_with_cache(&raw mut b,&raw mut ds.list.mask_cache))
    var st=r.render(&ds.list)
    if(st.drawn==0u32){return fail("shadow-clip-draw")}
    var inside=raster_pixel(&b,25u32,25u32).a
    if(inside==0u8){return fail("shadow-clip-inside")}
    var outside=raster_pixel(&b,34u32,34u32).a
    if(outside!=0u8){return fail("shadow-clip-leak")}
    var far=raster_pixel(&b,90u32,96u32).a
    if(far==0u8){return fail("shadow-clip-unclipped")}
    return true
}
func clipped_shadow_mask_checks() : bool {
    // A tall sheet shadow clipped to a small viewport must only build a mask
    // for the visible clip region, not for the full off-screen shadow extent.
    var theme=Theme.light()
    var ds=DisplayState.new(8u32)
    ds.list.viewport=Size.new(200.0f,160.0f)
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(200.0f,160.0f)))
    p.rect(Rect.new(0.0f,0.0f,200.0f,160.0f),Color.rgba(240u8,240u8,240u8,255u8))
    {var g=p.push_clip(Rect.new(20.0f,20.0f,60.0f,50.0f),0.0f)
     p.shadow(Rect.new(10.0f,10.0f,300.0f,2000.0f),10.0f,Shadow{x:0.0f,y:24.0f,blur:60.0f,spread:-28.0f,color:Color.rgba(24u8,22u8,33u8,120u8)})}
    var b=ColorBuffer.new(200u32,160u32)
    var r=unsafe(Rasterizer.new_with_atlas_cache(&raw mut b,&raw mut ds.atlas,&raw mut ds.list.mask_cache))
    var st=r.render(&ds.list)
    if(st.drawn==0u32){return fail("clipped-shadow-draw")}
    var ms=ds.list.mask_cache.stats()
    if(ms.entries==0u32||ms.bytes==0u){return fail("clipped-shadow-mask-missing")}
    if(ms.bytes > 20000u){return fail("clipped-shadow-mask-too-large")}
    return true
}
func transform_opacity_checks() : bool {
    var theme=Theme.light();var ds=DisplayState.new(8u32);ds.list.viewport=Size.new(64.0f,64.0f);var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(64.0f,64.0f)))
    {var g=p.push_transform(Transform2D.rotate(0.35f));p.rect(Rect.new(20.0f,20.0f,24.0f,12.0f),Color.rgba(220u8,20u8,20u8,255u8))}
    {var g=p.push_transform(Transform2D.scale(1.0f,0.5f));p.rect(Rect.new(4.0f,4.0f,8.0f,8.0f),Color.rgba(20u8,20u8,220u8,255u8))}
    {var g=p.push_opacity(0.5f);p.rect(Rect.new(40.0f,4.0f,12.0f,12.0f),Color.rgba(20u8,220u8,20u8,255u8))}
    {var g=p.push_transform(Transform2D.translate(32.0f,46.0f).multiply(Transform2D.rotate(0.4f)));p.rounded_rect(Rect.new(-14.0f,-8.0f,28.0f,16.0f),5.0f,Color.rgba(240u8,160u8,30u8,255u8))}
    var b=ColorBuffer.new(64u32,64u32);var r=unsafe(Rasterizer.new(&raw mut b));var st=r.render(&ds.list);if(st.drawn==0u32){return fail("transform-draw")}
    var rot=raster_pixel(&b,25u32,32u32);if(rot.a==0u8){return fail("rotate-rect")}
    var rround=raster_pixel(&b,32u32,46u32);if(rround.a!=255u8){return fail("rotate-rounded-center")}
    var rcorner=raster_pixel(&b,46u32,54u32);if(rcorner.r>20u8){return fail("rotate-rounded-corner")}
    var op=raster_pixel(&b,44u32,8u32);if(op.a==0u8||op.a>=250u8){return fail("opacity")}
    var gds=DisplayState.new(4u32);gds.list.viewport=Size.new(64.0f,64.0f);var gp=unsafe(new_painter(&raw mut gds.list,&raw mut theme,Size.new(64.0f,64.0f)));{var g=gp.push_opacity(0.5f);gp.rect(Rect.new(4.0f,4.0f,20.0f,20.0f),Color.rgba(200u8,20u8,20u8,255u8));gp.rect(Rect.new(14.0f,4.0f,20.0f,20.0f),Color.rgba(200u8,20u8,20u8,255u8))};var gb=ColorBuffer.new(64u32,64u32);var gr=unsafe(Rasterizer.new(&raw mut gb));var _g=gr.render(&gds.list);var ov=raster_pixel(&gb,18u32,10u32);if(ov.a<110u8||ov.a>145u8){return fail("group-opacity")}
    var k:u32=0u32
    while(k<8u32){var d2=DisplayState.new(4u32);d2.list.viewport=Size.new(64.0f,64.0f);var q=unsafe(new_painter(&raw mut d2.list,&raw mut theme,Size.new(64.0f,64.0f)));var gg=q.push_transform(Transform2D.rotate((k as float)*0.09f).multiply(Transform2D.scale(1.0f+(k as float)*0.01f,0.9f)));var _c=q.push_clip(Rect.new(2.0f,2.0f,58.0f,58.0f),0.0f);q.rect(Rect.new(18.0f,18.0f,28.0f,20.0f),Color.rgba(30u8,120u8,220u8,180u8));var qb=ColorBuffer.new(64u32,64u32);var qr=unsafe(Rasterizer.new(&raw mut qb));var qs=qr.render(&d2.list);if(qs.drawn==0u32){return fail("transform-fuzz")};k=k+1u32}
    return true
}
func text_transform_checks() : bool {
    var set=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut set,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return fail("text-font")}
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var b=ui_internal::new_view_builder(64u32,240.0f,100.0f)
    var root=ui_internal::view_root(&b)
    var t=b.text(key("rot"),"Rotate",Style.new().text(TextRole.Body));b.child(root,t);b.transform(t,Transform2D.rotate(0.2f))
    var lc=ui_internal::new_layout_context(ctx,240.0f,100.0f)
    var ls=ui_internal::new_layout_state(64u32)
    var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var ds=ui_internal::DisplayState.new(64u32)
    var _n=ui_internal::display_build(&mut ds,&b,&ls,&Theme.light(),&lc.text,Size.new(240.0f,100.0f))
    var found=false
    var i:size_t=0u
    while(i<ds.list.commands.size()){var c=unsafe(ds.list.commands.get_ptr(i)[0]);if(c.kind==ui_internal::DisplayCommandKind.Text && c.text_transformed && c.glyph_count>0u32){found=true};i=i+1u}
    if(!found){return fail("text-transform-command")}
    var buf=ColorBuffer.new(240u32,100u32);var r=unsafe(Rasterizer.new_with_atlas(&raw mut buf,&raw mut ds.atlas));var st=r.render(&ds.list);if(st.drawn==0u32){return fail("text-transform-draw")}
    return true
}
@direct_init
public struct EffectsApp { var none : u8 }
impl Application for EffectsApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> { return Result.Ok<NodeId,UiError>(ui_internal::view_root(b)) }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func golden(scale:float,dark:bool,path_text:string_view,update:bool) : bool {
    var theme=Theme.light();if(dark){theme=Theme.dark()}
    var w=(360.0f*scale) as u32;var h=(120.0f*scale) as u32
    var ds=DisplayState.new(16u32);ds.list.viewport=Size.new(360.0f*scale,120.0f*scale);var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(360.0f*scale,120.0f*scale)))
    var rootg=p.push_transform(Transform2D.scale(scale,scale))
    p.rect(Rect.new(0.0f,0.0f,360.0f,120.0f),theme.color(ColorToken.Surface))
    p.gradient_rect(Rect.new(8.0f,8.0f,100.0f,40.0f),Gradient.Linear(Point.new(8.0f,8.0f),Point.new(108.0f,8.0f),stop_vec(Color.new(25u8,80u8,220u8),Color.new(240u8,80u8,40u8),0.0f)))
    p.gradient_rounded_rect(Rect.new(120.0f,8.0f,100.0f,40.0f),12.0f,Gradient.Linear(Point.new(120.0f,8.0f),Point.new(220.0f,8.0f),stop_vec(Color.new(20u8,180u8,100u8),Color.new(250u8,220u8,40u8),0.0f)))
    p.shadow(Rect.new(240.0f,10.0f,80.0f,36.0f),8.0f,Shadow{x:3.0f,y:5.0f,blur:10.0f,spread:2.0f,color:Color.rgba(0u8,0u8,0u8,180u8)})
    p.rect(Rect.new(240.0f,10.0f,80.0f,36.0f),theme.color(ColorToken.SurfaceRaised))
    {var g=p.push_transform(Transform2D.translate(65.0f,82.0f).multiply(Transform2D.rotate(0.25f)).multiply(Transform2D.translate(-65.0f,-82.0f)));p.gradient_rect(Rect.new(20.0f,65.0f,90.0f,35.0f),Gradient.Linear(Point.new(20.0f,65.0f),Point.new(110.0f,100.0f),stop_vec(Color.new(220u8,40u8,120u8),Color.new(40u8,220u8,220u8),0.0f)))}
    p.rounded_rect(Rect.new(130.0f,65.0f,100.0f,35.0f),10.0f,Color.rgba(80u8,80u8,220u8,150u8))
    var b=ColorBuffer.new(w,h);var r=unsafe(Rasterizer.new(&raw mut b));var _=r.render(&ds.list)
    var pth=path::PathBuf.from(path_text);if(update){var sv=raster_save_png(&b,&pth.as_path());return sv is Result.Ok}
    var tmp=path::PathBuf.from("/tmp/effects_sheet.png");var sv2=raster_save_png(&b,&tmp.as_path());if(sv2 is Result.Err){return false};return same_file(tmp.as_view(),path_text)
}
func sheets() : bool {
    var upd=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;upd=v.to_view().equals_with_len("1",1u)}
    if(!golden(1.0f,false,"lang/tests/ui/fixtures/effects/effects_light_1x.png",upd)){return fail("golden-light-1x")}
    if(!golden(2.0f,false,"lang/tests/ui/fixtures/effects/effects_light_2x.png",upd)){return fail("golden-light-2x")}
    if(!golden(1.0f,true,"lang/tests/ui/fixtures/effects/effects_dark_1x.png",upd)){return fail("golden-dark-1x")}
    if(!golden(2.0f,true,"lang/tests/ui/fixtures/effects/effects_dark_2x.png",upd)){return fail("golden-dark-2x")}
    return true
}
func is_release() : bool { var e=environment::get("CHEMICAL_UI_RELEASE");if(e is Option.Some){var Some(v)=e else return false;return v.to_view().equals_with_len("1",1u)};return false }
func perf() : bool {
    var theme=Theme.light();var ds=DisplayState.new(1024u32);ds.list.viewport=Size.new(512.0f,512.0f);var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(512.0f,512.0f)))
    var i:u32=0u32;while(i<1000u32){p.shadow(Rect.new((i%32u32) as float*16.0f,(i/32u32) as float*16.0f,16.0f,16.0f),4.0f,Shadow{x:1.0f,y:2.0f,blur:3.0f,spread:1.0f,color:Color.rgba(0u8,0u8,0u8,40u8)});i=i+1u32}
    var b=ColorBuffer.new(512u32,512u32)
    var sh:[5]i64;var k:u32=0u32
    while(k<5u32){var r=unsafe(Rasterizer.new_with_cache(&raw mut b,&raw mut ds.list.mask_cache));var t=std::chrono::Instant.now();var _=r.render(&ds.list);sh[k]=t.elapsed().as_micros();k=k+1u32}
    var a:u32=1u32;while(a<5u32){var v=sh[a];var bb=a;while(bb>0u32&&sh[bb-1u32]>v){sh[bb]=sh[bb-1u32];bb=bb-1u32};sh[bb]=v;a=a+1u32}
    var ds2=DisplayState.new(4u32);ds2.list.viewport=Size.new(1920.0f,1080.0f);var p2=unsafe(new_painter(&raw mut ds2.list,&raw mut theme,Size.new(1920.0f,1080.0f)));p2.gradient_rect(Rect.new(0.0f,0.0f,1920.0f,1080.0f),stops2(Color.new(0u8,0u8,0u8),Color.new(255u8,255u8,255u8),0.0f));var b2=ColorBuffer.new(1920u32,1080u32)
    var gr:[5]i64;k=0u32
    while(k<5u32){var r2=unsafe(Rasterizer.new(&raw mut b2));var t2=std::chrono::Instant.now();var _2=r2.render(&ds2.list);gr[k]=t2.elapsed().as_micros();k=k+1u32}
    a=1u32;while(a<5u32){var v=gr[a];var bb=a;while(bb>0u32&&gr[bb-1u32]>v){gr[bb]=gr[bb-1u32];bb=bb-1u32};gr[bb]=v;a=a+1u32}
    unsafe{printf("effects_shadows_1k_us p50=%ld p95=%ld effects_gradient_1080p_us p50=%ld p95=%ld\n",sh[2],sh[4],gr[2],gr[4])}
    return true
}
public func run_effect_tests() : bool {
    if(!gradient_checks()){return false}
    if(!gradient_scale_checks()){return false}
    if(!clipped_shadow_mask_checks()){return false}
    if(!shadow_checks()){return false}
    if(!shadow_falloff_checks()){return false}
    if(!shadow_clip_checks()){return false}
    if(!transform_opacity_checks()){return false}
    if(!text_transform_checks()){return false}
    if(!sheets()){return false}
    if(is_release()){if(!perf()){return false}}
    return true
}
}

// P1.9 CPU rasterizer tests: deterministic torture PNGs, fuzz, clipping/seams.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using ui_internal::DisplayState;
using ui_internal::DisplayList;
using ui_internal::new_painter;
using ui_internal::ColorBuffer;
using ui_internal::Rasterizer;
using ui_internal::RasterStats;
using ui_internal::raster_render;
using ui_internal::raster_save_png;
using ui_internal::raster_pixel;
using ui_internal::raster_fill;
using ui_internal::raster_copy;
using ui_internal::raster_clear;
using ui_internal::raster_clear_cpu;
using ui_internal::raster_set_pixel;
using ui_internal::raster_present_convert;
using ui_internal::glyph_blit_page_region;

public namespace raster_tests {
func close(a : float, b : float) : bool { var d=a-b; if(d<0.0f){d=0.0f-d}; return d <= 0.5f }
func fail(name : *char) : bool { unsafe { printf("raster FAIL %s\n", name) }; return false }
func same_file(a : &path::Path, b : &path::Path) : bool {
    var ra=fs::read(a); var rb=fs::read(b)
    if(ra is Result.Err || rb is Result.Err) { return false }
    var Ok(da)=ra else return false
    var Ok(db)=rb else return false
    if(da.size() != db.size()) { return false }
    var i : size_t = 0u
    while(i < da.size()) { if(unsafe(da.get_ptr(i)[0]) != unsafe(db.get_ptr(i)[0])) { return false }; i=i+1u }
    return true
}

func sr(x : float, y : float, w : float, h : float, s : float) : Rect {
    return Rect.new(x*s,y*s,w*s,h*s)
}
func torture(scale : u32) : DisplayState {
    var w=320u32*scale; var h=240u32*scale
    var s=scale as float
    var ds=DisplayState.new(128u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(w as float,h as float)))
    p.rect(sr(0.0f,0.0f,320.0f,240.0f,s),Color.rgba(24u8,32u8,48u8,255u8))
    p.rect(sr(12.0f,12.0f,120.0f,70.0f,s),Color.rgba(220u8,60u8,70u8,255u8))
    p.rounded_rect(sr(150.0f,18.0f,140.0f,80.0f,s),16.0f*s,Color.rgba(40u8,120u8,220u8,190u8))
    p.border(sr(300.0f,100.0f,80.0f,60.0f,s),8.0f*s,2.0f*s,Color.rgba(240u8,240u8,240u8,255u8))
    p.rect(sr(20.0f,100.0f,200.0f,100.0f,s),Color.rgba(80u8,200u8,120u8,120u8))
    {
        var g=p.push_clip(sr(30.0f,110.0f,120.0f,70.0f,s),0.0f)
        p.rect(sr(0.0f,0.0f,300.0f,200.0f,s),Color.rgba(255u8,200u8,40u8,180u8))
    }
    {
        var g=p.push_opacity(0.5f)
        p.rounded_rect(sr(180.0f,120.0f,110.0f,70.0f,s),24.0f*s,Color.rgba(255u8,255u8,255u8,255u8))
    }
    {
        var g=p.push_transform(Transform2D.translate(8.0f*s,4.0f*s))
        p.rect(sr(40.0f,190.0f,60.0f,24.0f,s),Color.rgba(240u8,80u8,220u8,200u8))
    }
    return ds
}

func render_torture(scale : u32, update : bool) : bool {
    var ds=torture(scale)
    var w=320u32*scale; var h=240u32*scale
    var buf=ColorBuffer.new(w,h)
    var r=unsafe(Rasterizer.new(&raw mut buf))
    var st=r.render(&ds.list)
    if(st.drawn == 0u32 || st.pixels == 0u64) { return fail("torture-draw") }
    var full=string("lang/tests/ui/fixtures/raster/torture_")
    full.append_integer((w) as int); full.append('x'); full.append_integer(h as int); full.append_view(".png")
    var p=path::PathBuf.from(std::str.make_view(full.to_view()))
    if(update) {
        var sv=raster_save_png(&buf,&p.as_path())
        if(sv is Result.Err) { return fail("torture-save") }
    } else {
        var tmp=path::PathBuf.from("/tmp/raster_torture.png")
        var sv=raster_save_png(&buf,&tmp.as_path())
        if(sv is Result.Err) { return fail("torture-save-temp") }
        if(!same_file(&tmp.as_path(),&p.as_path())) { return fail("torture-golden") }
    }
    return true
}
func fuzz() : bool {
    var buf=ColorBuffer.new(180u32,140u32); var rng=Rng{state:0x12345678u64}
    var i=0u32
    while(i<500u32) {
        var ds=DisplayState.new(32u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(180.0f,140.0f)))
        var x=(rng.next()%150u64) as float; var y=(rng.next()%110u64) as float; var w=(rng.next()%80u64+1u64) as float; var h=(rng.next()%60u64+1u64) as float
        var r=(rng.next()%255u64) as u8; var g=(rng.next()%255u64) as u8; var b=(rng.next()%255u64) as u8; var a=(rng.next()%255u64) as u8
        p.rounded_rect(Rect.new(x,y,w,h),(rng.next()%20u64) as float,Color.rgba(r,g,b,a))
        var back=unsafe(Rasterizer.new(&raw mut buf)); var _=back.render(&ds.list)
        i=i+1u32
    }
    return true
}
func same_buffer(a : &ColorBuffer, b : &ColorBuffer) : bool {
    if(a.width != b.width || a.height != b.height) { return false }
    var y=0u32
    while(y<a.height){var x=0u32; while(x<a.width){var ca=raster_pixel(a,x,y); var cb=raster_pixel(b,x,y); if(ca.r!=cb.r||ca.g!=cb.g||ca.b!=cb.b||ca.a!=cb.a){return false}; x=x+1u32}; y=y+1u32}
    return true
}
func simd_scalar() : bool {
    var ds=torture(1u32)
    var a=ColorBuffer.new(320u32,240u32)
    var b=ColorBuffer.new(320u32,240u32)
    var ra=unsafe(Rasterizer.new(&raw mut a)); var sa=ra.render(&ds.list)
    var rb=unsafe(Rasterizer.new_scalar(&raw mut b)); var sb=rb.render(&ds.list)
    if(sa.drawn != sb.drawn || sa.skipped != sb.skipped) { return fail("simd-stats") }
    if(!same_buffer(&a,&b)) { return fail("simd-scalar") }
    return true
}
// P7.5: the C rounded-rect/border fast paths split the ring into solid spans
// plus a radial corner table. This pins them byte-for-byte against the scalar
// Chemical path for fully visible, integral shapes (the tile cases only cover
// clipped shapes, which take the general loop).
func fast_parity() : bool {
    var ds=DisplayState.new(16u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(96.0f,64.0f)))
    p.rect(Rect.new(0.0f,0.0f,96.0f,64.0f),Color.rgba(24u8,32u8,48u8,255u8))
    p.rounded_rect(Rect.new(8.0f,6.0f,60.0f,40.0f),10.0f,Color.rgba(40u8,120u8,220u8,190u8))
    p.border(Rect.new(24.0f,16.0f,48.0f,32.0f),6.0f,3.0f,Color.rgba(255u8,255u8,255u8,200u8))
    p.rounded_rect(Rect.new(70.0f,4.0f,20.0f,20.0f),20.0f,Color.rgba(255u8,200u8,40u8,255u8))
    var a=ColorBuffer.new(96u32,64u32); var ra=unsafe(Rasterizer.new(&raw mut a)); var sa=ra.render(&ds.list)
    var b=ColorBuffer.new(96u32,64u32); var rb=unsafe(Rasterizer.new_scalar(&raw mut b)); var sb=rb.render(&ds.list)
    if(sa.drawn != sb.drawn || sa.skipped != sb.skipped) { return fail("fast-stats") }
    if(!same_buffer(&a,&b)) { return fail("fast-parity") }
    return true
}
// Zero-radius border: ui_round_cov returned 255 for every pixel when the
// radius was 0, ignoring the rect, so the border's outer-minus-inner coverage
// was 0 everywhere and Painter.border drew nothing. These pin the ring to
// exactly outer-minus-inner at 1x, keep the rounded corners cut, and check that
// coverage is computed in device space (fractional edges at 2x get AA).
func zb_count(buf : &ColorBuffer) : u32 {
    var n=0u32; var y=0u32
    while(y<buf.height){var x=0u32
        while(x<buf.width){if(raster_pixel(buf,x,y).a!=0u8){n=n+1u32}; x=x+1u32}
        y=y+1u32}
    return n
}
func zb_sum(buf : &ColorBuffer) : u64 {
    var n=0u64; var y=0u32
    while(y<buf.height){var x=0u32
        while(x<buf.width){n=n+(raster_pixel(buf,x,y).a as u64); x=x+1u32}
        y=y+1u32}
    return n
}
func zb_partials(buf : &ColorBuffer) : u32 {
    var n=0u32; var y=0u32
    while(y<buf.height){var x=0u32
        while(x<buf.width){var a=raster_pixel(buf,x,y).a; if(a>0u8 && a<255u8){n=n+1u32}; x=x+1u32}
        y=y+1u32}
    return n
}
func zb_render(buf : *mut ColorBuffer, w : u32, h : u32, r : Rect, radius : float, width : float, scale : float) {
    var ds=DisplayState.new(8u32); var theme=Theme.light()
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(w as float,h as float)))
    var g=p.push_transform(Transform2D.scale(scale,scale))
    p.border(r,radius,width,Color.rgba(255u8,255u8,255u8,255u8))
    var rz=unsafe(Rasterizer.new(buf)); var _=rz.render(&ds.list)
}
func zb_render_scalar(buf : *mut ColorBuffer, w : u32, h : u32, r : Rect, radius : float, width : float, scale : float) {
    var ds=DisplayState.new(8u32); var theme=Theme.light()
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(w as float,h as float)))
    var g=p.push_transform(Transform2D.scale(scale,scale))
    p.border(r,radius,width,Color.rgba(255u8,255u8,255u8,255u8))
    var rz=unsafe(Rasterizer.new_scalar(buf)); var _=rz.render(&ds.list)
}
func zb_render_filled(buf : *mut ColorBuffer, w : u32, h : u32, r : Rect) {
    var ds=DisplayState.new(8u32); var theme=Theme.light()
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(w as float,h as float)))
    p.rect(r,Color.rgba(255u8,255u8,255u8,255u8))
    var rz=unsafe(Rasterizer.new(buf)); var _=rz.render(&ds.list)
}
func border_zero_radius() : bool {
    // Filled-rect control: the ring's outer rect alone is 16x16 = 256 pixels.
    var filled=ColorBuffer.new(24u32,24u32)
    zb_render_filled(&raw mut filled,24u32,24u32,Rect.new(4.0f,4.0f,16.0f,16.0f))
    if(zb_count(&filled) != 256u32) { return fail("zb-fill-count") }
    if(zb_sum(&filled) != 256u64*255u64) { return fail("zb-fill-area") }

    // Radius 0, width 2: exactly the ring 16x16 - 12x12 = 112 full pixels.
    var sharp=ColorBuffer.new(24u32,24u32)
    zb_render(&raw mut sharp,24u32,24u32,Rect.new(4.0f,4.0f,16.0f,16.0f),0.0f,2.0f,1.0f)
    var sc=zb_count(&sharp)
    if(sc != 112u32) { unsafe { printf("zb sharp count=%u expected=112\n", sc) }; return fail("zb-sharp-count") }
    if(zb_sum(&sharp) != 112u64*255u64) { return fail("zb-sharp-area") }
    var y=0u32
    while(y<24u32){var x=0u32
        while(x<24u32){
            var a=raster_pixel(&sharp,x,y).a
            var outer=x>=4u32 && x<20u32 && y>=4u32 && y<20u32
            var inner=x>=6u32 && x<18u32 && y>=6u32 && y<18u32
            if(inner) { if(a!=0u8) { return fail("zb-sharp-inner") } }
            else if(outer) { if(a!=255u8) { return fail("zb-sharp-ring") } }
            else { if(a!=0u8) { return fail("zb-sharp-outside") } }
            x=x+1u32}
        y=y+1u32}

    // Rounded radius 4 keeps its corners cut and its straight mid-edge solid.
    var round=ColorBuffer.new(24u32,24u32)
    zb_render(&raw mut round,24u32,24u32,Rect.new(4.0f,4.0f,16.0f,16.0f),4.0f,2.0f,1.0f)
    if(zb_count(&round) == 0u32) { return fail("zb-round-empty") }
    if(raster_pixel(&round,4u32,4u32).a != 0u8) { return fail("zb-round-corner") }
    if(raster_pixel(&round,4u32,12u32).a != 255u8) { return fail("zb-round-edge") }
    if(raster_pixel(&sharp,4u32,4u32).a != 255u8) { return fail("zb-sharp-corner") }

    // 2x device scale, fractional edges: device outer 15.5x15.5 at (4.5,4.5),
    // inner 13.5x13.5 at (5.5,5.5) -> ring area 15.5^2 - 13.5^2 = 58.
    var scaled=ColorBuffer.new(24u32,24u32)
    zb_render(&raw mut scaled,24u32,24u32,Rect.new(2.25f,2.25f,7.75f,7.75f),0.0f,1.0f,2.0f)
    var want=58u64*255u64
    var got=zb_sum(&scaled)
    if(got > want+128u64 || got+128u64 < want) { return fail("zb-scale-area") }
    if(zb_partials(&scaled) == 0u32) { return fail("zb-scale-aa") }
    y=0u32
    while(y<24u32){var x=0u32
        while(x<24u32){
            var a=raster_pixel(&scaled,x,y).a
            if(!(x>=4u32 && x<20u32 && y>=4u32 && y<20u32)) { if(a!=0u8) { return fail("zb-scale-outside") } }
            if(x>=6u32 && x<19u32 && y>=6u32 && y<19u32) { if(a!=0u8) { return fail("zb-scale-inner") } }
            x=x+1u32}
        y=y+1u32}

    // SIMD and scalar agree byte-for-byte on the fractional device geometry.
    var sa=ColorBuffer.new(24u32,24u32)
    var sb=ColorBuffer.new(24u32,24u32)
    zb_render(&raw mut sa,24u32,24u32,Rect.new(2.25f,2.25f,7.75f,7.75f),0.0f,1.0f,2.0f)
    zb_render_scalar(&raw mut sb,24u32,24u32,Rect.new(2.25f,2.25f,7.75f,7.75f),0.0f,1.0f,2.0f)
    if(!same_buffer(&sa,&sb)) { return fail("zb-simd-scalar") }
    return true
}
func tile_seams() : bool {
    var ds=DisplayState.new(16u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(32.0f,16.0f)))
    p.rounded_rect(Rect.new(4.0f,2.0f,24.0f,12.0f),4.0f,Color.rgba(30u8,180u8,210u8,255u8))
    p.border(Rect.new(12.0f,4.0f,16.0f,8.0f),3.0f,2.0f,Color.rgba(255u8,255u8,255u8,200u8))
    var full=ColorBuffer.new(32u32,16u32)
    var rf=unsafe(Rasterizer.new(&raw mut full)); var fs=rf.render(&ds.list)
    var tiled=ColorBuffer.new(32u32,16u32)
    var rt=unsafe(Rasterizer.new(&raw mut tiled))
    var ts1=rt.render_tile(&ds.list,Rect.new(0.0f,0.0f,16.0f,16.0f),true)
    var ts2=rt.render_tile(&ds.list,Rect.new(16.0f,0.0f,16.0f,16.0f),false)
    if(fs.drawn == 0u32 || ts1.drawn == 0u32 || ts2.drawn == 0u32) { return fail("tile-stats") }
    if(!same_buffer(&full,&tiled)) { return fail("tile-seam") }
    return true
}
func damage_tiles() : bool {
    var ds=torture(1u32)
    var full=ColorBuffer.new(320u32,240u32)
    var rf=unsafe(Rasterizer.new(&raw mut full));var _f=rf.render(&ds.list)
    var tiled=ColorBuffer.new(320u32,240u32)
    var tiles=vector<Rect>()
    // Walk the tile grid backwards and include an out-of-bounds rect; render_damage
    // must clamp it and still reproduce the full frame byte-for-byte.
    var ty=192i32
    while(ty>=0){var tx=320i32
        while(tx>=0){tiles.push(Rect.new(tx as float,ty as float,64.0f,64.0f));tx=tx-64i32}
        ty=ty-64i32}
    tiles.push(Rect.new(-32.0f,-32.0f,500.0f,400.0f))
    var rt=unsafe(Rasterizer.new(&raw mut tiled))
    var st=rt.render_damage(&ds.list,tiles.as_span(),64u32)
    if(st.commands==0u32||st.drawn==0u32){return fail("damage-tile-stats")}
    if(!same_buffer(&full,&tiled)){return fail("damage-tile-seam")}
    return true
}
func edge_clamps() : bool {
    var buf=ColorBuffer.new(24u32,24u32)
    var ds=DisplayState.new(16u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(24.0f,24.0f)))
    var z=0.0f
    var nan=z/z
    p.rect(Rect.new(-8.0f,-8.0f,-10.0f,-10.0f),Color.rgba(255u8,0u8,0u8,255u8))
    {
        var g=p.push_opacity(nan)
        p.rect(Rect.new(2.0f,2.0f,10.0f,10.0f),Color.rgba(0u8,255u8,0u8,255u8))
    }
    {
        var g=p.push_transform(Transform2D.translate(-1000.0f,0.0f))
        p.rect(Rect.new(0.0f,0.0f,10.0f,10.0f),Color.rgba(0u8,0u8,255u8,255u8))
    }
    var r=unsafe(Rasterizer.new(&raw mut buf)); var st=r.render(&ds.list)
    if(st.commands == 0u32) { return fail("edge-commands") }
    // The invalid/off-surface commands must not write outside the buffer; the
    // in-bounds NaN-opacity command must leave the cleared pixel untouched.
    var a=raster_pixel(&buf,5u32,5u32)
    if(a.r != 0u8 || a.g != 0u8 || a.b != 0u8) { return fail("edge-nan") }
    return true
}
// Painter clip + transform composition. A clip is placed in device space with
// the full transform in effect when it is pushed; raster then applies only the
// linear part of each command's transform to the stored (command-space) clip.
func clip_scene(mode : u32, w : u32, h : u32) : DisplayState {
    var ds=DisplayState.new(16u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(w as float,h as float)))
    var red=Color.rgba(255u8,0u8,0u8,255u8)
    if(mode==0u32) {
        var g=p.push_clip(Rect.new(10.0f,10.0f,50.0f,50.0f),0.0f)
        p.rect(Rect.new(10.0f,10.0f,50.0f,50.0f),red)
    } else if(mode==1u32) {
        var t=p.push_transform(Transform2D.translate(100.0f,0.0f))
        var g=p.push_clip(Rect.new(10.0f,10.0f,50.0f,50.0f),0.0f)
        p.rect(Rect.new(10.0f,10.0f,50.0f,50.0f),red)
    } else if(mode==2u32) {
        var g=p.push_clip(Rect.new(10.0f,10.0f,50.0f,50.0f),0.0f)
        var t=p.push_transform(Transform2D.translate(100.0f,0.0f))
        p.rect(Rect.new(10.0f,10.0f,50.0f,50.0f),red)
    } else {
        var t=p.push_transform(Transform2D.scale(2.0f,2.0f))
        var g=p.push_clip(Rect.new(10.0f,10.0f,30.0f,30.0f),0.0f)
        p.rect(Rect.new(10.0f,10.0f,30.0f,30.0f),red)
    }
    return ds
}
func count_red(buf : &ColorBuffer) : u32 {
    var n=0u32; var y=0u32
    while(y<buf.height){var x=0u32
        while(x<buf.width){var c=raster_pixel(buf,x,y); if(c.r>0u8 && c.g==0u8 && c.b==0u8){n=n+1u32}; x=x+1u32}
        y=y+1u32}
    return n
}
func render_clip_case(mode : u32, w : u32, h : u32) : u32 {
    var ds=clip_scene(mode,w,h); var buf=ColorBuffer.new(w,h)
    var r=unsafe(Rasterizer.new(&raw mut buf)); var _=r.render(&ds.list)
    return count_red(&buf)
}
func clip_transform_compose() : bool {
    if(render_clip_case(0u32,220u32,120u32) != 2500u32) { return fail("clip-compose-none") }
    if(render_clip_case(1u32,220u32,120u32) != 2500u32) { return fail("clip-compose-translate-then-clip") }
    // The clip is fixed in device space at push time (the scroll-viewport
    // model), so translating afterwards must not drag it: content moves out
    // of the clip and nothing paints. Before the fix this was 0 for both
    // orders because the clip's translation was dropped at raster time.
    if(render_clip_case(2u32,220u32,120u32) != 0u32) { return fail("clip-compose-clip-then-translate") }
    // DPI scale still composes: a 30x30 logical clip at 2x covers 60x60.
    if(render_clip_case(3u32,220u32,120u32) != 3600u32) { return fail("clip-compose-scale") }
    return true
}
func clip_seam() : bool {
    var buf=ColorBuffer.new(32u32,16u32)
    var ds=DisplayState.new(8u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(32.0f,16.0f)))
    var g=p.push_clip(Rect.new(0.0f,0.0f,16.0f,16.0f),0.0f)
    p.rect(Rect.new(0.0f,0.0f,16.0f,16.0f),Color.rgba(255u8,0u8,0u8,255u8))
    p.rect(Rect.new(16.0f,0.0f,16.0f,16.0f),Color.rgba(0u8,0u8,255u8,255u8))
    var r=unsafe(Rasterizer.new(&raw mut buf)); var _=r.render(&ds.list)
    var a=raster_pixel(&buf,15u32,8u32); var b=raster_pixel(&buf,16u32,8u32)
    if(a.r != 255u8 || a.b != 0u8 || b.b != 0u8) { unsafe { printf("clip px15=%u,%u,%u,%u px16=%u,%u,%u,%u\n",a.r,a.g,a.b,a.a,b.r,b.g,b.b,b.a) }; return fail("clip") }
    return true
}
struct Rng { var state:u64; func next(&mut self):u64 { var x=self.state; x=x^(x<<13u64); x=x^(x>>7u64); x=x^(x<<17u64); self.state=x; return x } }
func is_llvm() : bool { var e=environment::get("CHEMICAL_UI_TEST_BACKEND"); if(e is Option.Some){var Some(v)=e else return false; return v.to_view().equals_with_len("llvm",4u)}; return false }
func is_release() : bool { var e=environment::get("CHEMICAL_UI_RELEASE"); if(e is Option.Some){var Some(v)=e else return false; return v.to_view().equals_with_len("1",1u)}; return false }
func sorted5(a:*mut i64) { var i=0; while(i<5){var j=i+1; while(j<5){if(unsafe(a[j])<unsafe(a[i])){var t=unsafe(a[i]);unsafe{a[i]=unsafe(a[j]);a[j]=t}};j=j+1};i=i+1} }
func make_quads(aa : bool) : DisplayState {
    var ds=DisplayState.new(10032u32); var theme=Theme.light(); var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(1920.0f,1080.0f)))
    var n=0u32
    while(n<10000u32) {
        var gx=n%100u32; var gy=n/100u32
        var x=(gx as float)*19.2f+1.0f; var y=(gy as float)*10.8f+1.0f
        if(aa) { p.rounded_rect(Rect.new(x,y,15.0f,7.0f),1.5f,Color.rgba(200u8,80u8,40u8,180u8)) }
        else { p.rect(Rect.new(x,y,15.0f,7.0f),Color.rgba(200u8,80u8,40u8,255u8)) }
        n=n+1u32
    }
    return ds
}
func perf_raster() : bool {
    var solid=make_quads(false); var aa=make_quads(true)
    var buf=ColorBuffer.new(1920u32,1080u32)
    var st:[5]i64; var i=0
    while(i<5){var r=unsafe(Rasterizer.new(&raw mut buf)); var s=std::chrono::Instant.now(); var _=r.render(&solid.list); st[i]=s.elapsed().as_micros(); i=i+1} sorted5(&raw mut st[0])
    unsafe { printf("raster solid10k_us p50=%ld p95=%ld\n",st[2],st[4]) }
    var at:[5]i64; i=0
    while(i<5){var r=unsafe(Rasterizer.new(&raw mut buf)); var s=std::chrono::Instant.now(); var _=r.render(&aa.list); at[i]=s.elapsed().as_micros(); i=i+1} sorted5(&raw mut at[0])
    unsafe { printf("raster aa10k_us p50=%ld p95=%ld\n",at[2],at[4]) }
    var ct:[5]i64; i=0
    while(i<5){var s=std::chrono::Instant.now(); buf.clear(); var c=Color.rgba(10u8,20u8,30u8,255u8); buf.fill(c); ct[i]=s.elapsed().as_micros(); i=i+1} sorted5(&raw mut ct[0])
    unsafe { printf("raster clearfill1080p_us p50=%ld p95=%ld\n",ct[2],ct[4]) }
    var dt:[5]i64; i=0
    while(i<5){var s=std::chrono::Instant.now(); unsafe(raster_copy(&raw mut buf,&buf,0u32,0u32,200u32,120u32,300u32,200u32)); dt[i]=s.elapsed().as_micros(); i=i+1} sorted5(&raw mut dt[0])
    unsafe { printf("raster damage200x120_us p50=%ld p95=%ld\n",dt[2],dt[4]) }
    if(is_llvm()) {
        if(st[2] > 2000i64) { return fail("solid-gate") }
        if(at[2] > 6000i64) { return fail("aa-gate") }
        if(ct[2] > 1000i64) { return fail("clear-gate") }
        if(dt[2] > 1500i64) { return fail("damage-gate") }
    }
    return true
}
// P9.7c: pins the Chemical raster ops (SWAR span tails/alignment, opacity
// clamps, analytic fast/general rounded paths) byte-for-byte against the
// Chemical scalar path, and checks odd-width fill/clear/copy directly.
func span_parity() : bool {
    var w=97u32; var h=61u32
    var ds=DisplayState.new(512u32); var theme=Theme.light()
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(w as float,h as float)))
    p.rect(Rect.new(0.0f,0.0f,w as float,h as float),Color.rgba(24u8,32u8,48u8,255u8))
    var ai=0u32
    while(ai<8u32) {
        var a:u8=200u8
        if(ai==0u32){a=0u8} else if(ai==1u32){a=1u8} else if(ai==2u32){a=77u8}
        else if(ai==3u32){a=180u8} else if(ai==4u32){a=254u8} else if(ai==5u32){a=255u8}
        else if(ai==6u32){a=128u8}
        var x=0u32
        while(x<w) {
            var width=(ai+x)%13u32+1u32
            var y=(x+ai*3u32)%(h-4u32)+1u32
            var height=(width%5u32)+1u32
            p.rect(Rect.new(x as float,y as float,width as float,height as float),
                Color.rgba((ai*31u32+17u32) as u8,(x*7u32) as u8,(ai*53u32) as u8,a))
            x=x+17u32
        }
        ai=ai+1u32
    }
    var ops=[0.0f,0.25f,0.5f,1.0f,1.5f,-1.0f]
    var oi=0u32
    while(oi<6u32) {
        { var g=p.push_opacity(ops[oi as size_t])
          p.rect(Rect.new(3.0f,5.0f,83.0f,11.0f),Color.rgba(220u8,70u8,30u8,201u8))
          p.rounded_rect(Rect.new(5.0f,12.0f,51.0f,20.0f),3.5f,Color.rgba(60u8,190u8,120u8,170u8)) }
        oi=oi+1u32
    }
    { var z=0.0f; var nan=z/z; var g=p.push_opacity(nan)
      p.rect(Rect.new(1.0f,1.0f,90.0f,30.0f),Color.rgba(255u8,255u8,255u8,255u8)) }
    p.rounded_rect(Rect.new(1.0f,2.0f,93.0f,55.0f),1.5f,Color.rgba(200u8,80u8,40u8,180u8))
    p.border(Rect.new(11.0f,7.0f,61.0f,41.0f),7.0f,2.5f,Color.rgba(255u8,255u8,255u8,210u8))
    p.rounded_rect(Rect.new(24.0f,12.0f,40.0f,24.0f),8.0f,Color.rgba(40u8,120u8,220u8,190u8))
    p.border(Rect.new(30.0f,16.0f,28.0f,16.0f),4.0f,2.0f,Color.rgba(240u8,240u8,240u8,200u8))
    var a=ColorBuffer.new(w,h); var ra=unsafe(Rasterizer.new(&raw mut a)); var sa=ra.render(&ds.list)
    var b=ColorBuffer.new(w,h); var rb=unsafe(Rasterizer.new_scalar(&raw mut b)); var sb=rb.render(&ds.list)
    if(sa.drawn!=sb.drawn||sa.skipped!=sb.skipped){return fail("span-stats")}
    if(!same_buffer(&a,&b)){return fail("span-parity")}
    var f=ColorBuffer.new(17u32,5u32)
    f.fill(Color.rgba(11u8,22u8,33u8,44u8))
    var y=0u32
    while(y<5u32){var x=0u32
        while(x<17u32){var c=raster_pixel(&f,x,y)
            if(c.r!=11u8||c.g!=22u8||c.b!=33u8||c.a!=44u8){return fail("fill-odd")}
            x=x+1u32}
        y=y+1u32}
    f.clear()
    if(raster_pixel(&f,3u32,2u32).a!=0u8){return fail("clear-odd")}
    f.fill(Color.rgba(1u8,2u8,3u8,255u8))
    unsafe(raster_clear_cpu(&raw mut f))
    if(raster_pixel(&f,16u32,4u32).a!=0u8){return fail("clear-cpu")}
    f.fill(Color.rgba(9u8,8u8,7u8,6u8))
    var src=ColorBuffer.new(11u32,4u32)
    src.fill(Color.rgba(100u8,110u8,120u8,130u8))
    unsafe(raster_copy(&raw mut f,&src,1u32,1u32,7u32,2u32,3u32,1u32))
    if(raster_pixel(&f,3u32,1u32).r!=100u8||raster_pixel(&f,9u32,2u32).a!=130u8){return fail("copy-odd")}
    if(raster_pixel(&f,2u32,1u32).r!=9u8||raster_pixel(&f,10u32,2u32).r!=9u8){return fail("copy-bounds")}
    return true
}

func am_clamp_u8(v:u32) : u8 { if(v>255u32){return 255u8}; return v as u8 }
func am_div255(c:u32) : u8 { var n=c+128u32; return ((n+(n>>8u32))>>8u32) as u8 }
func am_clamp_opacity(v:float) : float {
    if(v!=v||v<0.0f){return 0.0f}
    if(v>1.0f){return 1.0f}
    return v
}
func am_expected(dst:*mut ColorBuffer,page:&[u8],pw:u32,ph:u32,sx:u32,sy:u32,sw:u32,sh:u32,
                 dx:i32,dy:i32,color:Color,opacity:float) {
    unsafe {
    var dw=dst.width; var dh=dst.height
    if(sw==0u32||sh==0u32||sx>=pw||sy>=ph){return}
    var cw=sw; var ch=sh
    if(sx+cw>pw){cw=pw-sx}
    if(sy+ch>ph){ch=ph-sy}
    var oq=(am_clamp_opacity(opacity)*255.0f+0.5f) as u32
    var y=0u32
    while(y<dh){var x=0u32
        while(x<dw){
            var lx=(x as i32)-dx; var ly=(y as i32)-dy
            if(lx>=0i32 && ly>=0i32 && lx<(cw as i32) && ly<(ch as i32)){
                var mi=((sy+(ly as u32)) as size_t)*(pw as size_t)+((sx+(lx as u32)) as size_t)
                var cov=page.data()[mi]
                if(cov!=0u8){
                    var sa=((color.a as u32)*(cov as u32))/255u32
                    sa=(sa*oq)/255u32
                    var sr=((color.r as u32)*sa)/255u32
                    var sg=((color.g as u32)*sa)/255u32
                    var sb=((color.b as u32)*sa)/255u32
                    var ia=255u32-sa
                    var old=raster_pixel(unsafe(&*dst),x,y)
                    raster_set_pixel(dst,x,y,Color.rgba(
                        am_clamp_u8(sr+(am_div255((old.r as u32)*ia) as u32)),
                        am_clamp_u8(sg+(am_div255((old.g as u32)*ia) as u32)),
                        am_clamp_u8(sb+(am_div255((old.b as u32)*ia) as u32)),
                        am_clamp_u8(sa+(am_div255((old.a as u32)*ia) as u32))))
                }
            }
            x=x+1u32}
        y=y+1u32}
    }
}
func mask_case(dst:*mut ColorBuffer,ref:*mut ColorBuffer,page:&[u8],
               sx:u32,sy:u32,sw:u32,sh:u32,dx:i32,dy:i32,color:Color,opacity:float) : bool {
    unsafe(glyph_blit_page_region(page,8u32,8u32,sx,sy,sw,sh,dx,dy,dst,color,opacity))
    am_expected(ref,page,8u32,8u32,sx,sy,sw,sh,dx,dy,color,opacity)
    return same_buffer(unsafe(&*dst),unsafe(&*ref))
}
func alpha_mask_checks() : bool {
    var page=vector<u8>(); page.resize(64u32)
    var y=0u32
    while(y<8u32){var x=0u32
        while(x<8u32){
            var v=((x*29u32+y*53u32)%255u32)+1u32
            if((x+y)%5u32==0u32){v=0u32}
            if(x==7u32&&y==7u32){v=255u32}
            unsafe { page.get_ptr((y*8u32+x) as size_t)[0]=v as u8 }
            x=x+1u32}
        y=y+1u32}
    var dst=ColorBuffer.new(24u32,20u32)
    var ref=ColorBuffer.new(24u32,20u32)
    y=0u32
    while(y<20u32){var x=0u32
        while(x<24u32){
            var c=Color.rgba(((x*7u32+y*3u32)%256u32) as u8,((x*5u32+y*11u32)%256u32) as u8,
                             ((x*13u32+y*17u32)%256u32) as u8,255u8)
            unsafe(raster_set_pixel(&raw mut dst,x,y,c))
            unsafe(raster_set_pixel(&raw mut ref,x,y,c))
            x=x+1u32}
        y=y+1u32}
    var pg=page.as_span()
    if(!mask_case(&raw mut dst,&raw mut ref,pg,0u32,0u32,8u32,8u32,0i32,0i32,Color.rgba(200u8,80u8,40u8,180u8),1.0f)){return fail("mask-case1")}
    if(!mask_case(&raw mut dst,&raw mut ref,pg,0u32,0u32,8u32,8u32,6i32,5i32,Color.rgba(200u8,80u8,40u8,180u8),1.0f)){return fail("mask-case2")}
    if(!mask_case(&raw mut dst,&raw mut ref,pg,0u32,0u32,8u32,8u32,-3i32,-2i32,Color.rgba(40u8,200u8,90u8,255u8),0.5f)){return fail("mask-case3")}
    if(!mask_case(&raw mut dst,&raw mut ref,pg,0u32,0u32,8u32,8u32,16i32,12i32,Color.rgba(255u8,0u8,128u8,128u8),1.5f)){return fail("mask-case4")}
    if(!mask_case(&raw mut dst,&raw mut ref,pg,0u32,0u32,8u32,8u32,2i32,2i32,Color.rgba(10u8,20u8,30u8,200u8),-1.0f)){return fail("mask-case5")}
    var z=0.0f; var nan=z/z
    if(!mask_case(&raw mut dst,&raw mut ref,pg,0u32,0u32,8u32,8u32,2i32,2i32,Color.rgba(10u8,20u8,30u8,200u8),nan)){return fail("mask-case6")}
    if(!mask_case(&raw mut dst,&raw mut ref,pg,2u32,1u32,4u32,5u32,10i32,10i32,Color.rgba(70u8,60u8,50u8,220u8),0.75f)){return fail("mask-case7")}
    if(!mask_case(&raw mut dst,&raw mut ref,pg,0u32,0u32,8u32,8u32,4i32,3i32,Color.rgba(255u8,255u8,255u8,255u8),1.0f)){return fail("mask-case8")}
    return true
}

// Open-polyline icons are stroke geometry. The stroker used to wrap from the
// last point back to the first, so an open chevron was painted as an implicitly
// closed wedge. The arms must paint while the enclosed interior stays clear.
func icon_open_path_strokes() : bool {
    var ds=DisplayState.new(8u32); ds.list.viewport=Size.new(24.0f,24.0f)
    unsafe(display_push_test_icon(&raw mut ds,IconId.make(25u32),Rect.new(0.0f,0.0f,24.0f,24.0f),Color.rgba(0u8,0u8,0u8,255u8)))
    var buf=ColorBuffer.new(24u32,24u32)
    var r=unsafe(Rasterizer.new(&raw mut buf)); var _=r.render(&ds.list)
    // chevron-left: (15,6)->(9,12)->(15,18); arm midpoints paint, the middle of
    // the triangle (12,12) does not.
    if(raster_pixel(&buf,12u32,9u32).a==0u8){return fail("icon-arm-upper")}
    if(raster_pixel(&buf,12u32,15u32).a==0u8){return fail("icon-arm-lower")}
    if(raster_pixel(&buf,12u32,12u32).a!=0u8){return fail("icon-open-wedge")}
    // No right-hand edge between the arms: the old stroker closed the contour
    // from (15,18) back to (15,6) and painted it.
    if(raster_pixel(&buf,15u32,12u32).a!=0u8){return fail("icon-open-closed")}
    // A zero-width command must still stroke an open icon (default width).
    var ds0=DisplayState.new(8u32); ds0.list.viewport=Size.new(24.0f,24.0f)
    unsafe(display_push_test_icon(&raw mut ds0,IconId.make(25u32),Rect.new(0.0f,0.0f,24.0f,24.0f),Color.rgba(0u8,0u8,0u8,255u8)))
    var cp=ds0.list.commands.get_ptr(0); unsafe{cp.width=0.0f}
    var buf0=ColorBuffer.new(24u32,24u32)
    var r0=unsafe(Rasterizer.new(&raw mut buf0)); var _0=r0.render(&ds0.list)
    if(raster_pixel(&buf0,12u32,9u32).a==0u8){return fail("icon-zero-width-arm")}
    if(raster_pixel(&buf0,12u32,12u32).a!=0u8){return fail("icon-zero-width-wedge")}
    // Closed glyphs keep filling when the command asks for fill (width 0).
    var dsc=DisplayState.new(8u32); dsc.list.viewport=Size.new(24.0f,24.0f)
    unsafe(display_push_test_icon(&raw mut dsc,IconId.make(17u32),Rect.new(0.0f,0.0f,24.0f,24.0f),Color.rgba(0u8,0u8,0u8,255u8)))
    var cpc=dsc.list.commands.get_ptr(0); unsafe{cpc.width=0.0f}
    var bufc=ColorBuffer.new(24u32,24u32)
    var rc=unsafe(Rasterizer.new(&raw mut bufc)); var _c=rc.render(&dsc.list)
    if(raster_pixel(&bufc,14u32,12u32).a==0u8){return fail("icon-closed-fill")}
    return true
}
func present_edge_and_validation() : bool {
    var b=ColorBuffer.new(16u32,8u32)
    var y=0u32
    while(y<8u32){var x=0u32
        while(x<16u32){unsafe(ui_internal::raster_set_pixel(&raw mut b,x,y,Color.rgba((x*7u32) as u8,(y*11u32) as u8,((x+y)*3u32) as u8,255u8)));x=x+1u32}
        y=y+1u32}
    var dst=vector<u8>();dst.resize((16u32 as size_t)*(8u32 as size_t)*4u)
    // Entirely off-screen damage (negative or positive) must convert nothing;
    // casting negative coordinates to u32 used to wrap into a full frame.
    var off=vector<Rect>();off.push(Rect.new(-50.0f,-50.0f,10.0f,10.0f))
    if(unsafe(raster_present_convert(&b,dst.mutable_data(),64u32,off.as_span()))!=0u64){return fail("present-offscreen-negative")}
    off.clear();off.push(Rect.new(100.0f,100.0f,10.0f,10.0f))
    if(unsafe(raster_present_convert(&b,dst.mutable_data(),64u32,off.as_span()))!=0u64){return fail("present-offscreen-positive")}
    // A rect straddling the top-left corner converts only its visible 2x2 area.
    off.clear();off.push(Rect.new(-2.0f,-2.0f,4.0f,4.0f))
    if(unsafe(raster_present_convert(&b,dst.mutable_data(),64u32,off.as_span()))!=4u64){return fail("present-negclip-count")}
    // Forged huge geometry must fail validation (old u32 width*4 wrapped to 0)
    // and pixel() must never read past the pixel storage.
    var forged=ColorBuffer.new(4u32,4u32)
    forged.width=0x40000000u32;forged.stride=0xFFFFFFFFu32
    if(forged.valid()){return fail("forged-valid-wrap")}
    var forged2=ColorBuffer.new(4u32,4u32)
    forged2.width=16385u32;forged2.height=1u32;forged2.stride=16385u32*4u32
    if(forged2.valid()){return fail("forged-valid-cap")}
    var forged3=ColorBuffer.new(4u32,4u32)
    forged3.width=0xFFFFFFFFu32;forged3.height=0xFFFFFFFFu32;forged3.stride=0xFFFFFFFFu32
    var pc=forged3.pixel(100u32,100u32)
    if(pc.a!=0u8||pc.r!=0u8){return fail("forged-pixel-bounds")}
    // Non-default stride must validate and convert each row from the correct offset.
    var strided=ColorBuffer.new(4u32,3u32)
    strided.stride=32u32
    strided.pixels.resize((3u32 as size_t)*(32u32 as size_t))
    if(!strided.valid()){return fail("strided-valid")}
    y=0u32
    while(y<3u32){var x=0u32
        while(x<4u32){var o=(y as size_t)*32u+(x as size_t)*4u
            unsafe{strided.pixels.get_ptr(o)[0]=((x+1u32)*10u32) as u8;strided.pixels.get_ptr(o+1u)[0]=20u8;strided.pixels.get_ptr(o+2u)[0]=30u8;strided.pixels.get_ptr(o+3u)[0]=255u8}
            x=x+1u32}
        y=y+1u32}
    var out=vector<u8>();out.resize((3u32 as size_t)*(16u32 as size_t))
    var rects=vector<Rect>();rects.push(Rect.new(0.0f,0.0f,4.0f,3.0f))
    if(unsafe(raster_present_convert(&strided,out.mutable_data(),16u32,rects.as_span()))!=12u64){return fail("strided-convert-count")}
    if(unsafe(out.data()[0])!=30u8||unsafe(out.data()[2])!=10u8||unsafe(out.data()[3])!=255u8){return fail("strided-convert-pixel")}
    // Checked view converter must reject an undersized destination.
    var tiny=vector<u8>();tiny.resize(4u)
    if(b.present_convert_into(tiny.as_mut_span(),64u32,rects.as_span())!=0u64){return fail("convert-into-tiny")}
    // MaskCache must reject a forged dimension product instead of overflowing.
    var mc=ui_internal::MaskCache.new(1024u,4u32)
    var alpha=vector<u8>();alpha.resize(4u)
    if(mc.put(1u64,alpha,65536u32,65536u32,0i32,0i32)){return fail("mask-dim-overflow")}
    return true
}
func bilinear_alpha_composite() : bool {
    // A mostly-opaque 2x2 RGBA sprite with one transparent corner must still
    // render its opaque texels as their true colour (not saturated white).
    var img = image::Image.new_rgba(2, 2)
    if(img is Result.Err) { return fail("blit-img") }
    var Ok(im) = img else return false
    var px = im.pixels_mut()
    px[0] = 0u8; px[1] = 0u8; px[2] = 0u8; px[3] = 0u8
    var off : size_t = 0u
    var slots : [3]size_t = [4u, 8u, 12u]
    var si : size_t = 0u
    while(si < 3u) {
        var o = slots[si]
        px[o] = 20u8; px[o + 1u] = 40u8; px[o + 2u] = 60u8; px[o + 3u] = 255u8
        si = si + 1u
    }
    var enc = unsafe(image::raw::encode_png(&raw mut im))
    if(enc is Result.Err) { return fail("blit-encode") }
    var Ok(bytes) = enc else return false
    ui_internal::image_store_reset()
    var loaded = ui_internal::image_store_load_bytes(bytes.as_span(), 0u64)
    if(loaded is ImageState.Failed) { return fail("blit-load") }
    var Ready(handle) = loaded else return fail("blit-ready")
    var ds = DisplayState.new(32u32)
    var theme = Theme.light()
    var p = unsafe(new_painter(&raw mut ds.list, &raw mut theme, Size.new(40.0f, 40.0f)))
    p.rect(Rect.new(0.0f, 0.0f, 40.0f, 40.0f), Color.rgba(255u8, 255u8, 255u8, 255u8))
    p.image_ex(handle, Rect.new(0.0f, 0.0f, 40.0f, 40.0f), ImageFit.Fill, ImageFilter.Bilinear, NineSlice.none())
    var buf = ColorBuffer.new(40u32, 40u32)
    var r = unsafe(Rasterizer.new(&raw mut buf))
    var _st = r.render(&ds.list)
    // Sample a point well inside the opaque quadrant: before the fix this was
    // saturated to white because premultiplied samples were not un-premultiplied.
    var col = raster_pixel(&buf, 30u32, 30u32)
    if(col.r != 20u8 || col.g != 40u8 || col.b != 60u8 || col.a != 255u8) {
        unsafe { printf("blit pixel got %u,%u,%u,%u\n", col.r as int, col.g as int, col.b as int, col.a as int) }
        return fail("blit-bilinear-unpremultiply")
    }
    return true
}
func cached_path_respects_clip() : bool {
    // Frame 2 reuses a cached path mask: the mask cache hit must still honor
    // the command's clip rect (registered path and icon masks used to ignore
    // c.clip and spill outside rounded/scrolled clips on later frames).
    var ds = DisplayState.new(16u32)
    var theme = Theme.light()
    var p = unsafe(new_painter(&raw mut ds.list, &raw mut theme, Size.new(64.0f, 64.0f)))
    p.rect(Rect.new(0.0f, 0.0f, 64.0f, 64.0f), Color.rgba(255u8, 255u8, 255u8, 255u8))
    var pth = Path { commands : vector<PathCommand>(), fill_rule : 0u8 }
    pth.commands.push(PathCommand.MoveTo(Point.new(0.0f, 0.0f)))
    pth.commands.push(PathCommand.LineTo(Point.new(64.0f, 0.0f)))
    pth.commands.push(PathCommand.LineTo(Point.new(64.0f, 64.0f)))
    pth.commands.push(PathCommand.LineTo(Point.new(0.0f, 64.0f)))
    pth.commands.push(PathCommand.Close())
    {
        var g = p.push_clip(Rect.new(10.0f, 10.0f, 20.0f, 20.0f), 0.0f)
        p.path(&pth, Color.rgba(220u8, 20u8, 30u8, 255u8))
    }
    var cache = ui_internal::MaskCache.new(1048576u, 16u32)
    var buf = ColorBuffer.new(64u32, 64u32)
    var ri = 0
    while(ri < 2) {
        var r = unsafe(Rasterizer.new_with_cache(&raw mut buf, &raw mut cache))
        var _st = r.render(&ds.list)
        ri = ri + 1
    }
    var inside = raster_pixel(&buf, 20u32, 20u32)
    var outside = raster_pixel(&buf, 45u32, 45u32)
    if(inside.r < 180u8 || inside.g > 80u8) { return fail("cached-path-clip-inside") }
    if(outside.r != 255u8 || outside.g != 255u8 || outside.b != 255u8) {
        unsafe { printf("cached path clip leaked: outside=%u,%u,%u\n", outside.r as int, outside.g as int, outside.b as int) }
        return fail("cached-path-clip-outside")
    }
    // Icon mask cache hit must honor the command clip as well.
    var dsi = DisplayState.new(8u32)
    var thi = Theme.light()
    var pi = unsafe(new_painter(&raw mut dsi.list, &raw mut thi, Size.new(64.0f, 64.0f)))
    pi.rect(Rect.new(0.0f, 0.0f, 64.0f, 64.0f), Color.rgba(255u8, 255u8, 255u8, 255u8))
    unsafe(display_push_test_icon(&raw mut dsi, IconId.make(11u32), Rect.new(8.0f, 8.0f, 24.0f, 24.0f), Color.rgba(20u8, 20u8, 20u8, 255u8)))
    var icmd = dsi.list.commands.get_ptr(1u)
    unsafe { icmd.clip = Rect.new(10.0f, 10.0f, 20.0f, 20.0f); icmd.has_clip = true }
    var cache2 = ui_internal::MaskCache.new(1048576u, 16u32)
    var buf2 = ColorBuffer.new(64u32, 64u32)
    var rj = 0
    while(rj < 2) {
        var r2 = unsafe(Rasterizer.new_with_cache(&raw mut buf2, &raw mut cache2))
        var _st2 = r2.render(&dsi.list)
        rj = rj + 1
    }
    var hi = raster_pixel(&buf2, 20u32, 20u32)
    var ho = raster_pixel(&buf2, 40u32, 40u32)
    if(hi.r > 200u8) { return fail("cached-icon-clip-inside") }
    if(ho.r != 255u8) {
        unsafe { printf("cached icon clip leaked: outside=%u,%u,%u\n", ho.r as int, ho.g as int, ho.b as int) }
        return fail("cached-icon-clip-outside")
    }
    return true
}
func run_raster() : bool {
    if(!icon_open_path_strokes()){return false}
    if(!cached_path_respects_clip()){return false}
    if(!present_edge_and_validation()){return false}
    if(!bilinear_alpha_composite()){return false}
    var update=false; var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS")
    if(e is Option.Some){var Some(v)=e else return false; update=v.to_view().equals_with_len("1",1u)}
    if(!render_torture(1u32,update)){return false}
    if(!render_torture(2u32,update)){return false}
    if(!fuzz()){return false}
    if(!simd_scalar()){return false}
    if(!fast_parity()){return false}
    if(!border_zero_radius()){return false}
    if(!span_parity()){return false}
    if(!alpha_mask_checks()){return false}
    if(!clip_seam()){return false}
    if(!clip_transform_compose()){return false}
    if(!tile_seams()){return false}
    if(!damage_tiles()){return false}
    if(!edge_clamps()){return false}
    if(is_release()) { if(!perf_raster()){return false} }
    return true
}
}

// P3.9 frame damage, scroll blit, tile raster and present-conversion tests.
using std::Option;
using std::Result;
using std::string;
using std::vector;
using ui_internal::DisplayState;
using ui_internal::DamageState;
using ui_internal::new_painter;
using ui_internal::ColorBuffer;
using ui_internal::Rasterizer;
using ui_internal::damage_update;
using ui_internal::damage_present_count;
using ui_internal::damage_present_rect;
using ui_internal::damage_raster_count;
using ui_internal::damage_raster_rect;
using ui_internal::damage_is_full;
using ui_internal::damage_is_scrolled;
using ui_internal::damage_scroll_region;
using ui_internal::damage_scroll_dy;
using ui_internal::damage_change_count;
using ui_internal::raster_copy;
using ui_internal::raster_scroll_blit;
using ui_internal::raster_present_convert;
using ui_internal::raster_save_png;

public namespace damage_tests {
func fail(name : *char) : bool { unsafe { printf("damage FAIL %s\n", name) }; return false }
func same_buffer(a : &ColorBuffer, b : &ColorBuffer) : bool {
    if(a.width != b.width || a.height != b.height) { return false }
    var y=0u32
    while(y<a.height){var x=0u32
        while(x<a.width){var ca=ui_internal::raster_pixel(a,x,y);var cb=ui_internal::raster_pixel(b,x,y)
            if(ca.r!=cb.r||ca.g!=cb.g||ca.b!=cb.b||ca.a!=cb.a){return false};x=x+1u32}
        y=y+1u32}
    return true
}
func rects_area(n : u32, d : &DamageState) : u64 {
    var total:u64=0u64
    var i:u32=0u32
    while(i<n){var r=damage_present_rect(d,i);total=total+(r.w as u64)*(r.h as u64);i=i+1u32}
    return total
}
func raster_list(d : &DamageState) : vector<Rect> {
    var out=vector<Rect>()
    var i:u32=0u32
    while(i<damage_raster_count(d)){out.push(damage_raster_rect(d,i));i=i+1u32}
    return out
}
func oneline(w : u32, h : u32, col : Color, offset : float) : DisplayState {
    var ds=DisplayState.new(128u32);var theme=Theme.light()
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(w as float,h as float)))
    p.rect(Rect.new(0.0f,0.0f,w as float,h as float),Color.rgba(245u8,245u8,245u8,255u8))
    p.rect(Rect.new(10.0f,10.0f,40.0f,20.0f),col)
    p.rect(Rect.new(80.0f,40.0f,30.0f,30.0f),Color.rgba(40u8,80u8,160u8,255u8))
    ds.list.viewport=Size.new(w as float,h as float)
    return ds
}
func scroll_scene(w : u32, h : u32, offset : float, bg : Color) : DisplayState {
    var ds=DisplayState.new(256u32);var theme=Theme.light()
    var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(w as float,h as float)))
    p.rect(Rect.new(0.0f,0.0f,w as float,h as float),bg)
    {
        var g=p.push_clip(Rect.new(40.0f,40.0f,320.0f,200.0f),0.0f)
        {
            var t=p.push_transform(Transform2D.translate(0.0f,offset))
            var i=0u32
            while(i<12u32) {
                var y=40.0f+(i as float)*16.0f
                var col=Color.rgba(90u8,140u8,210u8,255u8)
                if(i%2u==0u32){col=Color.rgba(220u8,230u8,245u8,255u8)}
                p.rect(Rect.new(40.0f,y,320.0f,14.0f),col)
                i=i+1u32
            }
        }
    }
    ds.list.viewport=Size.new(w as float,h as float)
    return ds
}
func rect_contains(outer : Rect, inner : Rect) : bool {
    return outer.x <= inner.x+0.01f && outer.y <= inner.y+0.01f &&
           outer.x2() >= inner.x2()-0.01f && outer.y2() >= inner.y2()-0.01f
}

func unchanged_and_small_change() : bool {
    var d=DamageState.new()
    var a=oneline(200u32,120u32,Color.rgba(200u8,40u8,40u8,255u8),0.0f)
    var _n0=damage_update(&a,&mut d,Size.new(200.0f,120.0f),ThemeMode.Light,1.0f,true)
    if(!damage_is_full(&d)){return fail("first-full")}
    var n1=damage_update(&a,&mut d,Size.new(200.0f,120.0f),ThemeMode.Light,1.0f,false)
    if(n1!=0u32||damage_is_full(&d)){return fail("unchanged-zero")}
    var b=oneline(200u32,120u32,Color.rgba(30u8,190u8,60u8,255u8),0.0f)
    var n2=damage_update(&b,&mut d,Size.new(200.0f,120.0f),ThemeMode.Light,1.0f,false)
    if(n2!=1u32||damage_is_full(&d)){return fail("small-one-rect")}
    var dr=damage_present_rect(&d,0u32)
    var want=Rect.new(10.0f,10.0f,40.0f,20.0f)
    if(!rect_contains(dr,want)){return fail("small-bounds")}
    if(dr.w>60.0f||dr.h>40.0f){return fail("small-tight")}
    if(damage_change_count(&d)!=2u32){return fail("small-change-count")}
    return true
}
func reorder_zero() : bool {
    var d=DamageState.new()
    var theme=Theme.light()
    var a=DisplayState.new(64u32)
    var pa=unsafe(new_painter(&raw mut a.list,&raw mut theme,Size.new(100.0f,80.0f)))
    pa.rect(Rect.new(0.0f,0.0f,10.0f,10.0f),Color.rgba(10u8,20u8,30u8,255u8))
    pa.rect(Rect.new(20.0f,0.0f,10.0f,10.0f),Color.rgba(40u8,50u8,60u8,255u8))
    pa.rect(Rect.new(40.0f,0.0f,10.0f,10.0f),Color.rgba(70u8,80u8,90u8,255u8))
    a.list.viewport=Size.new(100.0f,80.0f)
    var _n=damage_update(&a,&mut d,Size.new(100.0f,80.0f),ThemeMode.Light,1.0f,true)
    var b=DisplayState.new(64u32)
    var pb=unsafe(new_painter(&raw mut b.list,&raw mut theme,Size.new(100.0f,80.0f)))
    pb.rect(Rect.new(40.0f,0.0f,10.0f,10.0f),Color.rgba(70u8,80u8,90u8,255u8))
    pb.rect(Rect.new(0.0f,0.0f,10.0f,10.0f),Color.rgba(10u8,20u8,30u8,255u8))
    pb.rect(Rect.new(20.0f,0.0f,10.0f,10.0f),Color.rgba(40u8,50u8,60u8,255u8))
    b.list.viewport=Size.new(100.0f,80.0f)
    var n=damage_update(&b,&mut d,Size.new(100.0f,80.0f),ThemeMode.Light,1.0f,false)
    if(n!=0u32||damage_is_full(&d)){return fail("reorder-zero")}
    return true
}
func removed_damages_old() : bool {
    var d=DamageState.new()
    var theme=Theme.light()
    var a=DisplayState.new(64u32)
    var pa=unsafe(new_painter(&raw mut a.list,&raw mut theme,Size.new(100.0f,80.0f)))
    pa.rect(Rect.new(10.0f,10.0f,20.0f,20.0f),Color.rgba(200u8,0u8,0u8,255u8))
    pa.rect(Rect.new(60.0f,50.0f,10.0f,10.0f),Color.rgba(0u8,200u8,0u8,255u8))
    a.list.viewport=Size.new(100.0f,80.0f)
    var _n=damage_update(&a,&mut d,Size.new(100.0f,80.0f),ThemeMode.Light,1.0f,true)
    var b=DisplayState.new(64u32)
    var pb=unsafe(new_painter(&raw mut b.list,&raw mut theme,Size.new(100.0f,80.0f)))
    pb.rect(Rect.new(60.0f,50.0f,10.0f,10.0f),Color.rgba(0u8,200u8,0u8,255u8))
    b.list.viewport=Size.new(100.0f,80.0f)
    var n=damage_update(&b,&mut d,Size.new(100.0f,80.0f),ThemeMode.Light,1.0f,false)
    if(n==0u32){return fail("removed-empty")}
    var dr=damage_present_rect(&d,0u32)
    if(!rect_contains(dr,Rect.new(10.0f,10.0f,20.0f,20.0f))){return fail("removed-bounds")}
    return true
}
func coalesce_adjacent() : bool {
    var d=DamageState.new()
    var theme=Theme.light()
    var a=DisplayState.new(64u32)
    var pa=unsafe(new_painter(&raw mut a.list,&raw mut theme,Size.new(100.0f,60.0f)))
    var i=0u32
    while(i<6u32){pa.rect(Rect.new((i as float)*10.0f,10.0f,10.0f,10.0f),Color.rgba(10u8,10u8,10u8,255u8));i=i+1u32}
    a.list.viewport=Size.new(100.0f,60.0f)
    var _n=damage_update(&a,&mut d,Size.new(100.0f,60.0f),ThemeMode.Light,1.0f,true)
    var b=DisplayState.new(64u32)
    var pb=unsafe(new_painter(&raw mut b.list,&raw mut theme,Size.new(100.0f,60.0f)))
    i=0u32
    while(i<6u32){pb.rect(Rect.new((i as float)*10.0f,10.0f,10.0f,10.0f),Color.rgba(200u8,10u8,10u8,255u8));i=i+1u32}
    b.list.viewport=Size.new(100.0f,60.0f)
    var n=damage_update(&b,&mut d,Size.new(100.0f,60.0f),ThemeMode.Light,1.0f,false)
    if(n!=1u32){return fail("coalesce-count")}
    var dr=damage_present_rect(&d,0u32)
    if(!rect_contains(dr,Rect.new(0.0f,10.0f,60.0f,10.0f))){return fail("coalesce-bounds")}
    return true
}
func full_triggers() : bool {
    var d=DamageState.new()
    var a=oneline(200u32,120u32,Color.rgba(10u8,10u8,10u8,255u8),0.0f)
    var _n=damage_update(&a,&mut d,Size.new(200.0f,120.0f),ThemeMode.Light,1.0f,true)
    var nv=damage_update(&a,&mut d,Size.new(240.0f,120.0f),ThemeMode.Light,1.0f,false)
    if(nv!=1u32||!damage_is_full(&d)){return fail("resize-full")}
    var _r=damage_update(&a,&mut d,Size.new(200.0f,120.0f),ThemeMode.Light,1.0f,true)
    var nt=damage_update(&a,&mut d,Size.new(200.0f,120.0f),ThemeMode.Dark,1.0f,false)
    if(nt!=1u32||!damage_is_full(&d)){return fail("theme-full")}
    var _t=damage_update(&a,&mut d,Size.new(200.0f,120.0f),ThemeMode.Light,1.0f,true)
    var ns=damage_update(&a,&mut d,Size.new(200.0f,120.0f),ThemeMode.Light,2.0f,false)
    if(ns!=1u32||!damage_is_full(&d)){return fail("text-full")}
    return true
}
func scroll_blit_and_strips() : bool {
    var d=DamageState.new()
    var a=scroll_scene(400u32,300u32,0.0f,Color.rgba(245u8,245u8,245u8,255u8))
    var _n=damage_update(&a,&mut d,Size.new(400.0f,300.0f),ThemeMode.Light,1.0f,true)
    var full=ColorBuffer.new(400u32,300u32)
    var r0=unsafe(Rasterizer.new(&raw mut full)); var _s0=r0.render(&a.list)
    var buf=ColorBuffer.new(400u32,300u32)
    unsafe(raster_copy(&raw mut buf,&full,0u32,0u32,400u32,300u32,0u32,0u32))
    var b=scroll_scene(400u32,300u32,-8.0f,Color.rgba(245u8,245u8,245u8,255u8))
    var n=damage_update(&b,&mut d,Size.new(400.0f,300.0f),ThemeMode.Light,1.0f,false)
    if(n!=1u32||damage_is_full(&d)){return fail("scroll-present")}
    if(!damage_is_scrolled(&d)){return fail("scroll-detect")}
    if(damage_scroll_dy(&d)!=-8i32){return fail("scroll-delta")}
    var reg=damage_scroll_region(&d)
    if(reg.x!=40.0f||reg.y!=40.0f||reg.w!=320.0f||reg.h!=200.0f){return fail("scroll-region")}
    unsafe(raster_scroll_blit(&raw mut buf,reg,0i32,-8i32))
    var rl=vector<Rect>()
    var i=0u32
    while(i<damage_raster_count(&d)){rl.push(damage_raster_rect(&d,i));i=i+1u32}
    var rd=unsafe(Rasterizer.new(&raw mut buf));var _sd=rd.render_damage(&b.list,rl.as_span(),64u32)
    var want=ColorBuffer.new(400u32,300u32)
    var rf=unsafe(Rasterizer.new(&raw mut want));var _sf=rf.render(&b.list)
    if(!same_buffer(&buf,&want)){return fail("scroll-equivalence")}
    var present_area=rects_area(n,&d)
    if(present_area >= 400u64*300u64){return fail("scroll-present-not-full")}
    return true
}
func scroll_rejects_bad_background() : bool {
    var d=DamageState.new()
    var a=scroll_scene(400u32,300u32,0.0f,Color.rgba(200u8,100u8,50u8,255u8))
    var _n=damage_update(&a,&mut d,Size.new(400.0f,300.0f),ThemeMode.Light,1.0f,true)
    // A non-uniform unchanged background (rounded rect) must not be blitted.
    var b=DisplayState.new(256u32);var theme=Theme.light()
    var p=unsafe(new_painter(&raw mut b.list,&raw mut theme,Size.new(400.0f,300.0f)))
    p.rounded_rect(Rect.new(0.0f,0.0f,400.0f,300.0f),12.0f,Color.rgba(245u8,245u8,245u8,255u8))
    {
        var g=p.push_clip(Rect.new(40.0f,40.0f,320.0f,200.0f),0.0f)
        {
            var t=p.push_transform(Transform2D.translate(0.0f,-8.0f))
            var i=0u32
            while(i<12u32){p.rect(Rect.new(40.0f,40.0f+(i as float)*16.0f,320.0f,14.0f),Color.rgba(90u8,140u8,210u8,255u8));i=i+1u32}
        }
    }
    b.list.viewport=Size.new(400.0f,300.0f)
    var _m=damage_update(&b,&mut d,Size.new(400.0f,300.0f),ThemeMode.Light,1.0f,false)
    if(damage_is_scrolled(&d)){return fail("scroll-bad-bg")}
    return true
}
func tile_damage_seams() : bool {
    var a=oneline(320u32,240u32,Color.rgba(200u8,40u8,40u8,255u8),0.0f)
    var full=ColorBuffer.new(320u32,240u32)
    var r0=unsafe(Rasterizer.new(&raw mut full));var _s=r0.render(&a.list)
    var buf=ColorBuffer.new(320u32,240u32)
    unsafe(raster_copy(&raw mut buf,&full,0u32,0u32,320u32,240u32,0u32,0u32))
    var b=oneline(320u32,240u32,Color.rgba(30u8,190u8,60u8,255u8),0.0f)
    var want=ColorBuffer.new(320u32,240u32)
    var rw=unsafe(Rasterizer.new(&raw mut want));var _sw=rw.render(&b.list)
    // Deliberately unsorted, overlapping tile rects crossing 64px boundaries.
    var rl=vector<Rect>()
    rl.push(Rect.new(0.0f,0.0f,80.0f,80.0f))
    rl.push(Rect.new(64.0f,32.0f,128.0f,96.0f))
    rl.push(Rect.new(0.0f,96.0f,96.0f,128.0f))
    rl.push(Rect.new(8.0f,8.0f,44.0f,30.0f))
    var rb=unsafe(Rasterizer.new(&raw mut buf));var sd=rb.render_damage(&b.list,rl.as_span(),64u32)
    // A fragmented damage frame must replay the display list once (union box),
    // never once per 64x64 tile.
    if(sd.commands > b.list.commands.size() as u32){return fail("damage-command-replay")}
    // Only the changed rect lies in these regions, so the rest of buf is already
    // correct; compare the damage region against the full render.
    var y=8u32
    while(y<128u32){var x=0u32
        while(x<192u32){var ca=ui_internal::raster_pixel(&buf,x,y);var cb=ui_internal::raster_pixel(&want,x,y)
            if(ca.r!=cb.r||ca.g!=cb.g||ca.b!=cb.b||ca.a!=cb.a){return fail("tile-seam")};x=x+1u32}
        y=y+1u32}
    return true
}
func present_conversion_partial() : bool {
    var buf=ColorBuffer.new(64u32,48u32)
    var y=0u32
    while(y<48u32){var x=0u32
        while(x<64u32){unsafe(ui_internal::raster_set_pixel(&raw mut buf,x,y,Color.rgba((x*3u32) as u8,(y*5u32) as u8,((x+y)*2u32) as u8,255u8)));x=x+1u32}
        y=y+1u32}
    var full_bgra=vector<u8>();full_bgra.resize((64u32 as size_t)*(48u32 as size_t)*4u)
    var part_bgra=vector<u8>();part_bgra.resize((64u32 as size_t)*(48u32 as size_t)*4u)
    var far=vector<Rect>();far.push(Rect.new(0.0f,0.0f,64.0f,48.0f))
    var fc=unsafe(raster_present_convert(&buf,full_bgra.mutable_data(),64u32*4u32,far.as_span()))
    var pc0=unsafe(raster_present_convert(&buf,part_bgra.mutable_data(),64u32*4u32,far.as_span()))
    if(fc!=3072u64||pc0!=3072u64){return fail("convert-full-count")}
    // Change two pixels, then convert only the damage rect. The untouched BGRA
    // bytes must remain identical to a full conversion.
    unsafe(ui_internal::raster_set_pixel(&raw mut buf,20u32,10u32,Color.rgba(1u8,2u8,3u8,255u8)))
    unsafe(ui_internal::raster_set_pixel(&raw mut buf,21u32,10u32,Color.rgba(4u8,5u8,6u8,255u8)))
    var dr=vector<Rect>();dr.push(Rect.new(20.0f,10.0f,2.0f,1.0f))
    var pc=unsafe(raster_present_convert(&buf,part_bgra.mutable_data(),64u32*4u32,dr.as_span()))
    if(pc!=2u64){return fail("convert-partial-count")}
    var fc2=unsafe(raster_present_convert(&buf,full_bgra.mutable_data(),64u32*4u32,far.as_span()))
    if(fc2!=3072u64){return fail("convert-full2-count")}
    var k:size_t=0u
    while(k<full_bgra.size()){if(unsafe(full_bgra.data()[k])!=unsafe(part_bgra.data()[k])){return fail("convert-equivalence")};k=k+1u}
    return true
}
func measured_path() : bool {
    var theme=Theme.light()
    var a=DisplayState.new(2048u32)
    var pa=unsafe(new_painter(&raw mut a.list,&raw mut theme,Size.new(800.0f,600.0f)))
    pa.rect(Rect.new(0.0f,0.0f,800.0f,600.0f),Color.rgba(240u8,240u8,240u8,255u8))
    var i=0u32
    while(i<500u32){var gx=i%25u32;var gy=i/25u32;pa.rect(Rect.new((gx as float)*30.0f+4.0f,(gy as float)*20.0f+4.0f,24.0f,14.0f),Color.rgba(40u8,120u8,200u8,255u8));i=i+1u32}
    a.list.viewport=Size.new(800.0f,600.0f)
    var d=DamageState.new()
    var _n=damage_update(&a,&mut d,Size.new(800.0f,600.0f),ThemeMode.Light,1.0f,true)
    var buf=ColorBuffer.new(800u32,600u32)
    var tb=std::chrono::Instant.now()
    var rf=unsafe(Rasterizer.new(&raw mut buf));var _sf=rf.render(&a.list)
    var full_us=tb.elapsed().as_micros()
    // Frame 1: no visual change.
    var t0=std::chrono::Instant.now()
    var n0=damage_update(&a,&mut d,Size.new(800.0f,600.0f),ThemeMode.Light,1.0f,false)
    var update0_us=t0.elapsed().as_micros()
    // Frame 2: one small rect changes colour.
    var b=DisplayState.new(2048u32)
    var pb=unsafe(new_painter(&raw mut b.list,&raw mut theme,Size.new(800.0f,600.0f)))
    pb.rect(Rect.new(0.0f,0.0f,800.0f,600.0f),Color.rgba(240u8,240u8,240u8,255u8))
    i=0u32
    while(i<500u32){var gx=i%25u32;var gy=i/25u32;var col=Color.rgba(40u8,120u8,200u8,255u8);if(i==0u32){col=Color.rgba(220u8,60u8,60u8,255u8)};pb.rect(Rect.new((gx as float)*30.0f+4.0f,(gy as float)*20.0f+4.0f,24.0f,14.0f),col);i=i+1u32}
    b.list.viewport=Size.new(800.0f,600.0f)
    var t1=std::chrono::Instant.now()
    var n1=damage_update(&b,&mut d,Size.new(800.0f,600.0f),ThemeMode.Light,1.0f,false)
    var update1_us=t1.elapsed().as_micros()
    var want=ColorBuffer.new(800u32,600u32)
    var rw=unsafe(Rasterizer.new(&raw mut want));var _sw=rw.render(&b.list)
    var rl=vector<Rect>()
    i=0u32
    while(i<damage_raster_count(&d)){rl.push(damage_raster_rect(&d,i));i=i+1u32}
    var t2=std::chrono::Instant.now()
    var rd=unsafe(Rasterizer.new(&raw mut buf));var sd=rd.render_damage(&b.list,rl.as_span(),64u32)
    var damage_us=t2.elapsed().as_micros()
    var present_area=rects_area(n1,&d)
    var full_area=800u64*600u64
    if(n0!=0u32){return fail("measure-unchanged")}
    if(!same_buffer(&buf,&want)){return fail("measure-equivalence")}
    if(present_area==0u64||present_area>=full_area/4u64){return fail("measure-damage-area")}
    unsafe { printf("damage measured full_render_us=%ld update_idle_us=%ld update_change_us=%ld damage_raster_us=%ld commands=%u present_px=%llu full_px=%llu changed=%u\n",
        full_us,update0_us,update1_us,damage_us,sd.commands as u32,present_area,full_area,damage_change_count(&d)) }
    var he=environment::get("CHEMICAL_UI_DAMAGE_HEATMAP")
    if(he is Option.Some){
        var heat=ColorBuffer.new(800u32,600u32)
        unsafe(raster_copy(&raw mut heat,&want,0u32,0u32,800u32,600u32,0u32,0u32))
        var hri=0u32
        while(hri<n1){
            var hr=damage_present_rect(&d,hri)
            var hy=(hr.y as u32);var hy1=(hr.y2() as u32);var hx=(hr.x as u32);var hx1=(hr.x2() as u32)
            while(hy<hy1){var hx2=hx
                while(hx2<hx1){unsafe(ui_internal::raster_set_pixel(&raw mut heat,hx2,hy,Color.rgba(220u8,30u8,30u8,255u8)));hx2=hx2+1u32}
                hy=hy+1u32}
            hri=hri+1u32
        }
        var hp=path::PathBuf.from("/tmp/p39_damage_heatmap.png")
        var _sv=raster_save_png(&heat,&hp.as_path())
    }
    return true
}
func index_shift_no_false_damage() : bool {
    var theme=Theme.light()
    var a=DisplayState.new(16u32); a.list.viewport=Size.new(1280.0f,800.0f)
    var pa=unsafe(new_painter(&raw mut a.list,&raw mut theme,Size.new(1280.0f,800.0f)))
    pa.rect(Rect.new(0.0f,0.0f,1280.0f,800.0f),Color.rgba(255u8,255u8,255u8,255u8))
    var s1=vector<GradientStop>()
    s1.push(GradientStop{offset:0.0f,color:Color.rgba(20u8,20u8,20u8,255u8)})
    s1.push(GradientStop{offset:1.0f,color:Color.rgba(80u8,80u8,80u8,255u8)})
    pa.gradient_rect(Rect.new(700.0f,80.0f,80.0f,80.0f),Gradient.Linear(Point.new(700.0f,80.0f),Point.new(700.0f,160.0f),s1))
    var b=DisplayState.new(16u32); b.list.viewport=Size.new(1280.0f,800.0f)
    var pb=unsafe(new_painter(&raw mut b.list,&raw mut theme,Size.new(1280.0f,800.0f)))
    pb.rect(Rect.new(0.0f,0.0f,1280.0f,800.0f),Color.rgba(255u8,255u8,255u8,255u8))
    var s0=vector<GradientStop>()
    s0.push(GradientStop{offset:0.0f,color:Color.rgba(200u8,20u8,20u8,255u8)})
    s0.push(GradientStop{offset:1.0f,color:Color.rgba(20u8,200u8,20u8,255u8)})
    pb.gradient_rect(Rect.new(40.0f,80.0f,80.0f,80.0f),Gradient.Linear(Point.new(40.0f,80.0f),Point.new(40.0f,160.0f),s0))
    var s1b=vector<GradientStop>()
    s1b.push(GradientStop{offset:0.0f,color:Color.rgba(20u8,20u8,20u8,255u8)})
    s1b.push(GradientStop{offset:1.0f,color:Color.rgba(80u8,80u8,80u8,255u8)})
    pb.gradient_rect(Rect.new(700.0f,80.0f,80.0f,80.0f),Gradient.Linear(Point.new(700.0f,80.0f),Point.new(700.0f,160.0f),s1b))
    var d=DamageState.new()
    var _n0=damage_update(&a,&mut d,Size.new(1280.0f,800.0f),ThemeMode.Light,1.0f,true)
    var n=damage_update(&b,&mut d,Size.new(1280.0f,800.0f),ThemeMode.Light,1.0f,false)
    if(n==0u32){return fail("index-shift-no-damage")}
    var i=0u32
    while(i<n){
        var pr=damage_present_rect(&d,i)
        if(pr.x2()>650.0f && pr.x<800.0f && pr.y2()>60.0f && pr.y<180.0f){return fail("index-shift-false-damage")}
        i=i+1u32
    }
    return true
}

func scaled_clip_bounds_checks() : bool {
    // A clipped command under a 2x transform must report its full device-space
    // damage bounds, not intersection with the command-space clip rect.
    var theme=Theme.light()
    var a=DisplayState.new(8u32); a.list.viewport=Size.new(2560.0f,1600.0f)
    var pa=unsafe(new_painter(&raw mut a.list,&raw mut theme,Size.new(1280.0f,800.0f)))
    { var gt=pa.push_transform(Transform2D.scale(2.0f,2.0f))
      pa.rect(Rect.new(0.0f,0.0f,1280.0f,800.0f),Color.rgba(240u8,240u8,240u8,255u8))
      var g=pa.push_clip(Rect.new(100.0f,100.0f,400.0f,300.0f),0.0f)
      pa.rect(Rect.new(300.0f,200.0f,100.0f,50.0f),Color.rgba(30u8,60u8,90u8,255u8)) }
    var b=DisplayState.new(8u32); b.list.viewport=Size.new(2560.0f,1600.0f)
    var pb=unsafe(new_painter(&raw mut b.list,&raw mut theme,Size.new(1280.0f,800.0f)))
    { var gt2=pb.push_transform(Transform2D.scale(2.0f,2.0f))
      pb.rect(Rect.new(0.0f,0.0f,1280.0f,800.0f),Color.rgba(240u8,240u8,240u8,255u8))
      var g2=pb.push_clip(Rect.new(100.0f,100.0f,400.0f,300.0f),0.0f)
      pb.rect(Rect.new(300.0f,200.0f,100.0f,50.0f),Color.rgba(190u8,60u8,30u8,255u8)) }
    var d=DamageState.new()
    var _n=damage_update(&a,&mut d,Size.new(2560.0f,1600.0f),ThemeMode.Light,1.0f,true)
    var n=damage_update(&b,&mut d,Size.new(2560.0f,1600.0f),ThemeMode.Light,1.0f,false)
    if(n==0u32){return fail("scaled-clip-damage-missing")}
    var covered=false
    var target=Rect.new(606.0f,406.0f,188.0f,88.0f)
    var i=0u32
    while(i<n){
        var pr=damage_present_rect(&d,i)
        if(pr.x<=target.x && pr.y<=target.y && pr.x2()>=target.x2() && pr.y2()>=target.y2()){covered=true}
        i=i+1u32
    }
    if(!covered){return fail("scaled-clip-bounds-cut")}
    return true
}

func hover_clip_shift_not_full() : bool {
    // Replacing/shortening a clipped draw (hover/focus ring changes or moved
    // clips) changes clips at equal command counts. That must stay a bounded
    // partial update instead of forcing a full frame.
    var theme=Theme.light()
    var a=DisplayState.new(8u32)
    var pa=unsafe(new_painter(&raw mut a.list,&raw mut theme,Size.new(200.0f,160.0f)))
    pa.rect(Rect.new(0.0f,0.0f,200.0f,160.0f),Color.rgba(240u8,240u8,240u8,255u8))
    {var g=pa.push_clip(Rect.new(10.0f,10.0f,30.0f,30.0f),0.0f);pa.rect(Rect.new(12.0f,12.0f,12.0f,12.0f),Color.rgba(200u8,40u8,40u8,255u8))}
    {var g=pa.push_clip(Rect.new(120.0f,90.0f,30.0f,30.0f),0.0f);pa.rect(Rect.new(124.0f,94.0f,12.0f,12.0f),Color.rgba(40u8,80u8,200u8,255u8))}
    a.list.viewport=Size.new(200.0f,160.0f)
    var d=DamageState.new()
    var _n=damage_update(&a,&mut d,Size.new(200.0f,160.0f),ThemeMode.Light,1.0f,true)
    var b=DisplayState.new(8u32)
    var pb=unsafe(new_painter(&raw mut b.list,&raw mut theme,Size.new(200.0f,160.0f)))
    pb.rect(Rect.new(0.0f,0.0f,200.0f,160.0f),Color.rgba(240u8,240u8,240u8,255u8))
    // Same command count, changed clip at index 1 and changed colour.
    {var g=pb.push_clip(Rect.new(14.0f,14.0f,34.0f,34.0f),0.0f);pb.rect(Rect.new(16.0f,16.0f,12.0f,12.0f),Color.rgba(40u8,190u8,60u8,255u8))}
    {var g=pb.push_clip(Rect.new(120.0f,90.0f,30.0f,30.0f),0.0f);pb.rect(Rect.new(124.0f,94.0f,12.0f,12.0f),Color.rgba(40u8,80u8,200u8,255u8))}
    b.list.viewport=Size.new(200.0f,160.0f)
    var n=damage_update(&b,&mut d,Size.new(200.0f,160.0f),ThemeMode.Light,1.0f,false)
    if(damage_is_full(&d)){return fail("hover-clip-full")}
    if(n==0u32){return fail("hover-clip-damage")}
    var area=rects_area(n,&d)
    if(area >= 200u64*160u64/2u64){return fail("hover-clip-area")}
    return true
}
func run() : bool {
    if(!unchanged_and_small_change()){return false}
    if(!reorder_zero()){return false}
    if(!removed_damages_old()){return false}
    if(!coalesce_adjacent()){return false}
    if(!full_triggers()){return false}
    if(!scroll_blit_and_strips()){return false}
    if(!scroll_rejects_bad_background()){return false}
    if(!tile_damage_seams()){return false}
    if(!present_conversion_partial()){return false}
    if(!measured_path()){return false}
    if(!scaled_clip_bounds_checks()){return false}
    if(!index_shift_no_false_damage()){return false}
    if(!hover_clip_shift_not_full()){return false}
    return true
}
}

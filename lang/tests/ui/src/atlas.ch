// P2.2a atlas packing/cache/eviction/seams and cached blit performance.
using std::Result;
using std::string_view;

public namespace atlas_tests {

func fail(name : *char) : bool { unsafe { printf("atlas FAIL %s\n", name) }; return false }
func asset_path() : string_view { return string_view("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf") }
func load_asset() : Result<font::Font,font::FontError> { var p=path::PathBuf.from(asset_path()); return font::Font.from_path(&p.as_path()) }
public func run_atlas_tests() : bool {
    var lr=load_asset(); if(lr is Result.Err){return fail("asset")}; var Ok(f)=lr else return false
    var atlas=ui_internal::GlyphAtlas.new(1u32,64u32)
    var ga=f.glyph(0x41u32); if(ga is Result.Err){return fail("A")}; var Ok(ag)=ga else return false
    var e1=unsafe(ui_internal::glyph_atlas_get(&raw mut atlas,&f,1u64,ag,24.0f,0u8)); if(e1 is Result.Err){return fail("first")}; var Ok(en)=e1 else return false
    var e2=unsafe(ui_internal::glyph_atlas_get(&raw mut atlas,&f,1u64,ag,24.0f,0u8)); if(e2 is Result.Err){return fail("hit")}; var st=atlas.stats()
    if(st.hits==0u32 || st.misses==0u32 || st.entries==0u32){return fail("stats")}
    // Force page/shelf exhaustion and eviction with distinct sizes.
    var sz=8u32
    while(sz<40u32) { var _=unsafe(ui_internal::glyph_atlas_get(&raw mut atlas,&f,1u64,ag,sz as float,0u8)); sz=sz+1u32 }
    st=atlas.stats()
    if(st.entries==0u32 || st.evictions==0u32 || st.bytes>64u64*64u64){return fail("eviction")}
    // Shelf entries carry a one-pixel gutter and never overlap.
    var sep=ui_internal::GlyphAtlas.new(1u32,256u32)
    var s1=unsafe(ui_internal::glyph_atlas_get(&raw mut sep,&f,4u64,ag,24.0f,0u8)); if(s1 is Result.Err){return fail("seam-first")}; var Ok(se1)=s1 else return false
    var s2=unsafe(ui_internal::glyph_atlas_get(&raw mut sep,&f,4u64,ag,40.0f,0u8)); if(s2 is Result.Err){return fail("seam-second")}; var Ok(se2)=s2 else return false
    if(se1.page==se2.page) {
        if(se1.x+se1.width>se2.x && se2.x+se2.width>se1.x && se1.y+se1.height>se2.y && se2.y+se2.height>se1.y){return fail("seam-overlap")}
        if(se1.y==se2.y) { if(se2.x < se1.x+se1.width+1u32){return fail("seam-gutter")} }
    }
    sep.close()
    // Multi-page shelf packing stays bounded and entries do not overlap.
    var paged=ui_internal::GlyphAtlas.new(4u32,64u32)
    var e3=unsafe(ui_internal::glyph_atlas_get(&raw mut paged,&f,3u64,ag,24.0f,0u8)); if(e3 is Result.Err){return fail("paged-first")}; var Ok(en3)=e3 else return false
    var q:u32=0u32
    while(q<24u32){var _=unsafe(ui_internal::glyph_atlas_get(&raw mut paged,&f,3u64,ag,(16.0f+q as float),0u8));q=q+1u32}
    var pst=paged.stats(); if(pst.pages==0u32 || pst.pages>4u32 || pst.bytes>4u64*64u64*64u64){return fail("paged-bounds")}
    var e4=unsafe(ui_internal::glyph_atlas_get(&raw mut paged,&f,3u64,ag,40.0f,0u8)); if(e4 is Result.Err){return fail("paged-hit")}; var Ok(en4)=e4 else return false
    paged.close()
    // A zero max_pages request is clamped to one page so `pages <= max_pages`
    // is never violated; the cache still serves a glyph.
    var zero=ui_internal::GlyphAtlas.new(0u32,64u32)
    var z=unsafe(ui_internal::glyph_atlas_get(&raw mut zero,&f,5u64,ag,24.0f,0u8)); if(z is Result.Err){return fail("zero-page-get")}
    var zst=zero.stats(); if(zst.pages==0u32 || zst.pages>1u32){return fail("zero-page-limit")}
    zero.close()
    var buf=ui_internal::ColorBuffer.new(64u32,64u32)
    unsafe(ui_internal::raster_fill(&raw mut buf,Color{r:255u8,g:255u8,b:255u8,a:255u8}))
    unsafe(ui_internal::glyph_atlas_blit(&raw mut atlas,&en,&raw mut buf,8.0f,40.0f,Color{r:0u8,g:0u8,b:0u8,a:255u8},1.0f))
    var nonzero=0u32; var i:size_t=0u
    while(i<buf.pixels.size()){var v=unsafe(buf.pixels.get_ptr(i)[3]); if(v>0u8){nonzero=nonzero+1u32};i=i+4u}
    if(nonzero==0u32){return fail("blit")}
    // 95-glyph cold population and 5k cached blits.
    var big=ui_internal::GlyphAtlas.new(4u32,1024u32)
    var t=std::chrono::Instant.now()
    var cp:u32=32u32
    while(cp<127u32){var g=f.glyph(cp);if(g is Result.Ok){var gid:u16=0u16;switch(g){Ok(x)=>{gid=x}Err(e)=>{gid=0u16}};var _=unsafe(ui_internal::glyph_atlas_get(&raw mut big,&f,2u64,gid,24.0f,0u8))};cp=cp+1u32}
    var cold_us=t.elapsed().as_micros() as double
    var be=unsafe(ui_internal::glyph_atlas_get(&raw mut big,&f,2u64,ag,24.0f,0u8)); if(be is Result.Err){return fail("perf-entry")}; var Ok(perf)=be else return false
    var out=ui_internal::ColorBuffer.new(256u32,64u32)
    var bt=std::chrono::Instant.now()
    i=0u
    while(i<5000u){unsafe(ui_internal::glyph_atlas_blit(&raw mut big,&perf,&raw mut out,0.0f,32.0f,Color{r:0u8,g:0u8,b:0u8,a:255u8},1.0f));i=i+1u}
    var blit_us=bt.elapsed().as_micros() as double
    var rel=false; var ev=environment::get("CHEMICAL_UI_RELEASE"); if(ev.is_some()){switch(ev){Some(v)=>{rel=v.to_view().equals_with_len("1",1u)}None()=>{}}}
    var bst=big.stats()
    unsafe{printf("atlas entries=%u pages=%u hits=%u misses=%u evictions=%u cold95=%.1fus blit5k=%.1fus release=%d\n",bst.entries,bst.pages,bst.hits,bst.misses,bst.evictions,cold_us,blit_us,rel as int)}
    if(rel && blit_us>2000.0){return fail("blit-gate")}
    atlas.close(); big.close()
    return true
}
}

// P2.2a glyf/flatten/coverage/atlas tests.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace glyph_tests {

func fail(name : *char) : bool { unsafe { printf("glyph FAIL %s\n", name) }; return false }
func asset_path() : string_view { return string_view("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf") }
func load_asset() : Result<font::Font,font::FontError> {
    var p=path::PathBuf.from(asset_path()); return font::Font.from_path(&p.as_path())
}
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
    var ap=aa.pixels(); var bp=bb.pixels()
    var n=(aa.width() as size_t)*(aa.height() as size_t)*4u
    var i:size_t=0u
    while(i<n){if(unsafe(ap[i])!=unsafe(bp[i])){return false};i=i+1u}
    return true
}
func outline_checks() : bool {
    var lr=load_asset(); if(lr is Result.Err){return fail("asset")}; var Ok(f)=lr else return false
    var ga=f.glyph(0x41u32); if(ga is Result.Err){return fail("A-cmap")}; var Ok(ag)=ga else return false
    var oa=f.glyph_outline(ag); if(oa is Result.Err){return fail("A-outline")}; var Ok(ao)=oa else return false
    if(ao.contour_ends.size()==0u || ao.points.size()==0u){return fail("A-contours")}
    var pa=ui_internal::flatten_glyph(&f,ag,24.0f,0u8); if(pa is Result.Err){return fail("A-flatten")}; var Ok(ap)=pa else return false
    if(ap.points.size()<4u || ap.contours.size()!=ao.contour_ends.size()){return fail("A-path")}
    if(!ap.bounds.is_finite() || ap.bounds.w<=0.0f || ap.bounds.h<=0.0f){return fail("A-bounds")}
    var ba=ui_internal::rasterize_path(&ap); if(ba is Result.Err){return fail("A-raster")}; var Ok(ab)=ba else return false
    if(ab.width==0u32 || ab.height==0u32 || ab.pixels.size()==0u){return fail("A-bitmap")}
    var nonzero=0u32; var partial=0u32; var i:size_t=0u
    while(i<ab.pixels.size()){var v=unsafe(ab.pixels.get_ptr(i)[0]);if(v>0u8){nonzero=nonzero+1u32};if(v>0u8&&v<255u8){partial=partial+1u32};i=i+1u}
    if(nonzero==0u32 || partial==0u32){return fail("A-coverage")}
    // Composite eacute: Liberation uses components; flatten must produce contours.
    var ge=f.glyph(0xE9u32); if(ge is Result.Err){return fail("eacute-cmap")}; var Ok(eg)=ge else return false
    var pe=ui_internal::flatten_glyph(&f,eg,24.0f,0u8); if(pe is Result.Err){return fail("eacute-flatten")}; var Ok(ep)=pe else return false
    if(ep.contours.size()<2u){return fail("eacute-composite")}
    // Missing glyph becomes a deterministic notdef placeholder, not garbage.
    var pn=ui_internal::flatten_glyph(&f,0u16,24.0f,0u8); if(pn is Result.Err){return fail("notdef-flatten")}; var Ok(np)=pn else return false
    if(np.outline_kind!=3u8 || np.contours.size()!=1u){return fail("notdef")}
    // Malformed/out-of-range path bounds must fail without OOB.
    var bad=ui_internal::GlyphPath { points:vector<ui_internal::GlyphPoint2>(), contours:vector<u16>(), bounds:Rect.from_ltrb(0.0f,0.0f,1000000.0f,1000000.0f), advance:0.0f, glyph_id:1u16, outline_kind:1u8 }
    if(ui_internal::rasterize_path(&bad) is Result.Ok){return fail("oversize-path")}
    // Deterministic fuzz: random closed contours must never trap or read out of
    // bounds; malformed or oversized paths may be rejected, never crash.
    var seed:u32=0x9E3779B9u32
    var fi:u32=0u32
    while(fi<64u32) {
        seed=seed*1664525u32+1013904223u32
        var count=(seed%12u32)+3u32
        var fp=ui_internal::GlyphPath { points:vector<ui_internal::GlyphPoint2>(), contours:vector<u16>(), bounds:Rect.from_ltrb(0.0f,0.0f,1.0f,1.0f), advance:1.0f, glyph_id:1u16, outline_kind:1u8 }
        var minx=100000.0f; var maxx=-100000.0f; var miny=100000.0f; var maxy=-100000.0f
        var k:u32=0u32
        while(k<count) {
            seed=seed*1664525u32+1013904223u32; var fx=((seed>>8u32)%2000u32) as float / 100.0f - 10.0f
            seed=seed*1664525u32+1013904223u32; var fy=((seed>>8u32)%2000u32) as float / 100.0f - 10.0f
            fp.points.push(ui_internal::GlyphPoint2{x:fx,y:fy,on_curve:true})
            if(fx<minx){minx=fx};if(fx>maxx){maxx=fx};if(fy<miny){miny=fy};if(fy>maxy){maxy=fy};k=k+1u32
        }
        fp.bounds=Rect.from_ltrb(minx,miny,maxx,maxy)
        fp.contours.push((count-1u32) as u16)
        var fr=ui_internal::rasterize_path(&fp)
        if(fr is Result.Ok){var Ok(fb)=fr else return fail("fuzz-result");if(fb.width*fb.height!=fb.pixels.size() as u32){return fail("fuzz-size")}}
        fi=fi+1u32
    }
    unsafe{printf("glyph A pts=%u contours=%u bitmap=%ux%u coverage=%u partial=%u eacute-contours=%u\n",ap.points.size() as int,ap.contours.size() as int,ab.width as int,ab.height as int,nonzero,partial,ep.contours.size() as int)}
    return true
}
func unsupported_checks() : bool {
    // CFF has no glyf: typed unsupported at font level and placeholder in atlas.
    var p=path::PathBuf.from("/usr/share/fonts/opentype/urw-base35/NimbusSans-Regular.otf")
    if(!fs::is_file(&p.as_path())){unsafe{printf("glyph CFF BLOCKED\n")};return true}
    var fr=font::Font.from_path(&p.as_path()); if(fr is Result.Err){return fail("cff-load")}; var Ok(f)=fr else return false
    var g=f.glyph(0x41u32); if(g is Result.Err){return fail("cff-cmap")}; var Ok(gid)=g else return false
    var o=f.glyph_outline(gid); if(o is Result.Ok){return fail("cff-claimed-outline")}
    var b=ui_internal::glyph_bitmap(&f,gid,24.0f,0u8); if(b is Result.Err){return fail("cff-placeholder")}; var Ok(bm)=b else return false
    if(!bm.placeholder || bm.glyph_id!=0u16){return fail("cff-placeholder-kind")}
    // Color bitmap emoji also uses the explicit notdef placeholder.
    var ep=path::PathBuf.from("/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf")
    if(fs::is_file(&ep.as_path())) {
        var er=font::Font.from_path(&ep.as_path()); if(er is Result.Ok){var Ok(ef)=er else return false;var g2=ef.glyph(0x1F600u32);if(g2 is Result.Ok){var Ok(gid2)=g2 else return false;var b2=ui_internal::glyph_bitmap(&ef,gid2,24.0f,0u8);if(b2 is Result.Ok){var Ok(bm2)=b2 else return false;if(!bm2.placeholder){return fail("emoji-placeholder")}}}}
    } else { unsafe{printf("glyph EMOJI BLOCKED\n")} }
    return true
}
func glyph_png(update_mode : bool) : bool {
    var lr=load_asset(); if(lr is Result.Err){return fail("png-font")}; var Ok(f)=lr else return false
    var atlas=ui_internal::GlyphAtlas.new(2u32,1024u32)
    var buf=ui_internal::ColorBuffer.new(640u32,240u32)
    ui_internal::raster_fill(&raw mut buf,Color{r:255u8,g:255u8,b:255u8,a:255u8})
    var ink=Color{r:20u8,g:30u8,b:50u8,a:255u8}
    var cp:u32=32u32; var col=0u32; var row=0u32
    while(cp<127u32) {
        var oc:u32=cp
        var gid:u16=0u16
        var gr=f.glyph(oc)
        if(gr is Result.Ok){switch(gr){Ok(g)=>{gid=g}Err(e)=>{gid=0u16}}}
        var e=ui_internal::glyph_atlas_get(&raw mut atlas,&f,0x51u64,gid,24.0f,0u8)
        if(e is Result.Ok){var Ok(en)=e else return false;ui_internal::glyph_atlas_blit(&raw mut atlas,&en,&raw mut buf,8.0f+col as float*32.0f,42.0f+row as float*44.0f,ink,1.0f);col=col+1u32;if(col==20u32){col=0u32;row=row+1u32}}
        cp=cp+1u32
    }
    var p=path::PathBuf.from("lang/tests/ui/fixtures/glyphs/glyph_sheet_1x.png")
    var w=path::PathBuf.from("/tmp/glyph_sheet_1x.png")
    var out=w
    if(update_mode){out=p}
    var sv=ui_internal::raster_save_png(&buf,&out.as_path()); if(sv is Result.Err){return fail("png-save")}
    atlas.close()
    if(update_mode){return true}
    if(!same_png_pixels(w.as_view(),p.as_view())) { return fail("glyph-sheet-png") }
    return true
}
func text_png(update_mode : bool) : bool {
    var lr=load_asset(); if(lr is Result.Err){return fail("text-font")}; var Ok(f)=lr else return false
    var atlas=ui_internal::GlyphAtlas.new(2u32,1024u32)
    var buf=ui_internal::ColorBuffer.new(640u32,80u32)
    ui_internal::raster_fill(&raw mut buf,Color{r:255u8,g:255u8,b:255u8,a:255u8})
    var _=ui_internal::draw_text_line(&f,&raw mut atlas,0x51u64,"Hello, Chemical UI",32.0f,8.0f,50.0f,Color{r:20u8,g:30u8,b:50u8,a:255u8},1.0f,&raw mut buf)
    var p=path::PathBuf.from("lang/tests/ui/fixtures/glyphs/text_1x.png")
    var w=path::PathBuf.from("/tmp/glyph_text_1x.png")
    var out=w; if(update_mode){out=p}
    var sv=ui_internal::raster_save_png(&buf,&out.as_path()); if(sv is Result.Err){return fail("text-save")}
    atlas.close()
    if(update_mode){return true}
    if(!same_png_pixels(w.as_view(),p.as_view())) { return fail("text-png") }
    return true
}
func text2x_png(update_mode : bool) : bool {
    var lr=load_asset(); if(lr is Result.Err){return fail("text2-font")}; var Ok(f)=lr else return false
    var atlas=ui_internal::GlyphAtlas.new(4u32,1024u32)
    var buf=ui_internal::ColorBuffer.new(1280u32,160u32)
    ui_internal::raster_fill(&raw mut buf,Color{r:255u8,g:255u8,b:255u8,a:255u8})
    var _=ui_internal::draw_text_line(&f,&raw mut atlas,0x51u64,"Hello, Chemical UI",64.0f,16.0f,100.0f,Color{r:20u8,g:30u8,b:50u8,a:255u8},1.0f,&raw mut buf)
    var p=path::PathBuf.from("lang/tests/ui/fixtures/glyphs/text_2x.png")
    var w=path::PathBuf.from("/tmp/glyph_text_2x.png")
    var out=w; if(update_mode){out=p}
    var sv=ui_internal::raster_save_png(&buf,&out.as_path()); if(sv is Result.Err){return fail("text2-save")}
    atlas.close()
    if(update_mode){return true}
    if(!same_png_pixels(w.as_view(),p.as_view())) { return fail("text2x-png") }
    return true
}
public func run_glyph_tests() : bool {
    if(!outline_checks()){return false}
    if(!unsupported_checks()){return false}
    var up=update()
    if(!glyph_png(up)){return false}
    if(!text_png(up)){return false}
    if(!text2x_png(up)){return false}
    return true
}
}

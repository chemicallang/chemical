// P2.2a deterministic glyf extraction, coverage rasterization and R8 atlas.
// No shaping, line breaking, CFF outlines, color color-bitmap rendering or host
// present integration yet (P2.2b/P2.3/P2.5).
using std::Option;
using std::Result;
using std::Unit;
using std::span;
using std::vector;
using std::string_view;

@extern @no_mangle
func ui_raster_blend_alpha_mask(pixels : *mut u8, dw : u32, dh : u32, stride : u32,
                                mask : *u8, mw : u32, mh : u32, mx : u32, my : u32,
                                pw : u32, ph : u32, dx : i32, dy : i32,
                                r : u8, g : u8, b : u8, a : u8, opacity : float)

public namespace ui_internal {

@direct_init
public struct GlyphPoint2 {
    var x : float
    var y : float
    var on_curve : bool
}

@direct_init
public struct GlyphPath {
    var points : vector<GlyphPoint2>
    var contours : vector<u16>
    var bounds : Rect
    var advance : float
    var glyph_id : u16
    var outline_kind : u8       // 1 glyf, 3 placeholder/bitmap
}

@direct_init
public struct GlyphBitmap {
    var width : u32
    var height : u32
    var bearing_x : float
    var bearing_y : float
    var advance : float
    var pixels : vector<u8>
    var glyph_id : u16
    var placeholder : bool
    var outline_kind : u8
}

@direct_init
public struct GlyphAtlasEntry {
    var font_hash : u64
    var glyph_id : u16
    var size_q : u32
    var subpixel_q : u8
    var page : u32
    var x : u32
    var y : u32
    var width : u32
    var height : u32
    var bearing_x : float
    var bearing_y : float
    var advance : float
    var placeholder : bool
    var outline_kind : u8
}

@direct_init
public struct GlyphAtlasStats {
    var pages : u32
    var entries : u32
    var bytes : u64
    var hits : u32
    var misses : u32
    var evictions : u32
    var rasterized : u32
}

@direct_init
public struct GlyphAtlasPage {
    var pixels : vector<u8>
    var shelf_x : u32
    var shelf_y : u32
    var shelf_h : u32
    var last_used : u64
}

@direct_init
public struct GlyphAtlasSlot {
    var key_hash : u64
    var glyph_id : u16
    var size_q : u32
    var subpixel_q : u8
    var page : u32
    var x : u32
    var y : u32
    var width : u32
    var height : u32
    var bearing_x : float
    var bearing_y : float
    var advance : float
    var placeholder : bool
    var outline_kind : u8
    var last_used : u64
}

public struct GlyphAtlas {
    internal var pages : vector<GlyphAtlasPage>
    internal var slots : vector<GlyphAtlasSlot>
    internal var max_pages : u32
    internal var page_size : u32
    internal var hits : u32
    internal var misses : u32
    internal var evictions : u32
    internal var rasterized : u32
    internal var seq : u64

    @make
    public func new(max_pages_ : u32 = 4u32, page_size_ : u32 = 1024u32) : GlyphAtlas {
        // A zero-page atlas cannot satisfy `pages <= max_pages`; clamp to the
        // smallest real configuration instead of creating an invalid cache.
        var mp=max_pages_;if(mp==0u32){mp=1u32}
        var ps=page_size_;if(ps==0u32){ps=1u32}
        return GlyphAtlas { pages:vector<GlyphAtlasPage>(), slots:vector<GlyphAtlasSlot>(),
            max_pages:mp, page_size:ps, hits:0u32, misses:0u32,
            evictions:0u32, rasterized:0u32, seq:1u64 }
    }

    public func close(&mut self) {
        self.pages.clear(); self.slots.clear()
        self.hits=0u32; self.misses=0u32; self.evictions=0u32; self.rasterized=0u32
    }

    @delete
    func delete(&mut self) { self.close() }

    public func stats(&self) : GlyphAtlasStats {
        return GlyphAtlasStats { pages:self.pages.size() as u32, entries:self.slots.size() as u32,
            bytes:(self.pages.size() as u64) * (self.page_size as u64) * (self.page_size as u64),
            hits:self.hits, misses:self.misses, evictions:self.evictions, rasterized:self.rasterized }
    }

    // Additive read-only page access for upload paths (e.g. the P3.11g Vulkan
    // glyph batch). The returned span borrows this atlas; it is never a copy
    // and never fabricates texels.
    public func page_count(&self) : u32 { return self.pages.size() as u32 }
    public func page_pixel_size(&self) : u32 { return self.page_size }
    public func page_view(&self, page : u32) : Option<span<'self, u8>> {
        if(page >= self.pages.size() as u32) { return Option.None<span<'self, u8>>() }
        unsafe {
            var pg = self.pages.get_ptr(page as size_t)
            return Option.Some<span<'self, u8>>(pg.pixels.as_span())
        }
    }
}

public func glyph_atlas_get(atlas : *mut GlyphAtlas, font_ref : &font::Font, font_hash : u64, glyph_id : u16, pixel_size : float, subpixel_q : u8) : Result<GlyphAtlasEntry,UiError> {
    unsafe {
        var size_q = (pixel_size * 64.0f) as u32
        var key_hash = glyph_key(font_hash,glyph_id,size_q,subpixel_q)
        var i:size_t=0u
        while(i<atlas.slots.size()) {
            var s=atlas.slots.get_ptr(i)
            if(s.key_hash==key_hash && s.glyph_id==glyph_id && s.size_q==size_q && s.subpixel_q==subpixel_q) {
                s.last_used=atlas.seq; atlas.seq=atlas.seq+1u64; atlas.hits=atlas.hits+1u32
                return Result.Ok<GlyphAtlasEntry,UiError>(slot_entry(s))
            }
            i=i+1u
        }
        atlas.misses=atlas.misses+1u32
        var bmp=glyph_bitmap(font_ref,glyph_id,pixel_size,subpixel_q)
        if(bmp is Result.Err) { return Result.Err<GlyphAtlasEntry,UiError>(UiError.make(ErrorCode.Unsupported,"glyph bitmap failed")) }
        var Ok(b)=bmp else return Result.Err<GlyphAtlasEntry,UiError>(UiError.make(ErrorCode.Internal,"glyph bitmap"))
        atlas.rasterized=atlas.rasterized+1u32
        var slot=allocate_slot(atlas,b.width,b.height)
        if(slot < 0i32) { return Result.Err<GlyphAtlasEntry,UiError>(UiError.make(ErrorCode.ResourceExhausted,"glyph atlas full")) }
        var si=slot as size_t; var st=atlas.slots.get_ptr(si)
        st.key_hash=key_hash; st.glyph_id=glyph_id; st.size_q=size_q; st.subpixel_q=subpixel_q
        st.width=b.width; st.height=b.height; st.bearing_x=b.bearing_x; st.bearing_y=b.bearing_y
        st.advance=b.advance; st.placeholder=b.placeholder; st.outline_kind=b.outline_kind; st.last_used=atlas.seq
        if(b.width > 0u32 && b.height > 0u32) {
        var page_i=st.page
        var pg=atlas.pages.get_ptr(page_i as size_t)
        var y:u32=0u
        while(y<b.height) {
            var x:u32=0u
            while(x<b.width) {
                var a=unsafe(b.pixels.get_ptr((y as size_t)*(b.width as size_t)+(x as size_t))[0])
                var o=((st.y+y) as size_t)*(atlas.page_size as size_t)+(st.x+x) as size_t
                unsafe { pg.pixels.get_ptr(o)[0]=a }
                x=x+1u32
            }
            y=y+1u32
        }
        }
        atlas.seq=atlas.seq+1u64
        return Result.Ok<GlyphAtlasEntry,UiError>(slot_entry(st))
    }
}
public func glyph_atlas_blit_region(atlas : *mut GlyphAtlas, entry : &GlyphAtlasEntry, sx : u32, sy : u32, sw : u32, sh : u32, dest_x : i32, dest_y : i32, dest : *mut ColorBuffer, color : Color, opacity : float) {
    unsafe {
        if(dest == null || entry.page >= atlas.pages.size()) { return }
        if(sx >= entry.width || sy >= entry.height || sw == 0u32 || sh == 0u32) { return }
        if(sx + sw > entry.width) { sw = entry.width - sx }
        if(sy + sh > entry.height) { sh = entry.height - sy }
        var pg=atlas.pages.get_ptr(entry.page as size_t)
        ui_raster_blend_alpha_mask(dest.pixels.mutable_data(), dest.width, dest.height, dest.stride,
            pg.pixels.mutable_data(), atlas.page_size, atlas.page_size, entry.x + sx, entry.y + sy,
            sw, sh, dest_x, dest_y, color.r, color.g, color.b, color.a, opacity)
    }
}

// Additive CPU reference for callers that already own an R8 page (for example
// a Vulkan glyph batch upload). It performs the same source-over alpha-mask
// blend as glyph_atlas_blit_region, on the caller-provided page bytes. It never
// allocates a GPU resource and never fabricates coverage.
public func glyph_blit_page_region(page : &[u8], page_w : u32, page_h : u32,
                                   sx : u32, sy : u32, sw : u32, sh : u32,
                                   dest_x : i32, dest_y : i32, dest : *mut ColorBuffer,
                                   color : Color, opacity : float) {
    if(dest == null || sw == 0u32 || sh == 0u32) { return }
    if(sx >= page_w || sy >= page_h) { return }
    if(sx + sw > page_w) { sw = page_w - sx }
    if(sy + sh > page_h) { sh = page_h - sy }
    if(page.size() < (page_w as size_t) * (page_h as size_t)) { return }
    unsafe {
        ui_raster_blend_alpha_mask(dest.pixels.mutable_data(), dest.width, dest.height, dest.stride,
            page.data() as *mut u8, page_w, page_h, sx, sy, sw, sh, dest_x, dest_y,
            color.r, color.g, color.b, color.a, opacity)
    }
}

public func glyph_atlas_blit(atlas : *mut GlyphAtlas, entry : &GlyphAtlasEntry, dest : *mut ColorBuffer, pen_x : float, baseline_y : float, color : Color, opacity : float) {
    glyph_atlas_blit_region(atlas, entry, 0u32, 0u32, entry.width, entry.height,
        (pen_x + entry.bearing_x) as i32, (baseline_y + entry.bearing_y) as i32,
        dest, color, opacity)
}
public func glyph_key(font_hash : u64, glyph_id : u16, size_q : u32, subpixel_q : u8) : u64 {
    var h=font_hash
    h=(h^glyph_id as u64)*1099511628211u64
    h=(h^size_q as u64)*1099511628211u64
    h=(h^subpixel_q as u64)*1099511628211u64
    return h
}

func slot_entry(s : *GlyphAtlasSlot) : GlyphAtlasEntry {
    unsafe {
        return GlyphAtlasEntry { font_hash:0u64, glyph_id:s.glyph_id, size_q:s.size_q, subpixel_q:s.subpixel_q,
            page:s.page, x:s.x, y:s.y, width:s.width, height:s.height, bearing_x:s.bearing_x,
            bearing_y:s.bearing_y, advance:s.advance, placeholder:s.placeholder, outline_kind:s.outline_kind }
    }
}

func allocate_slot(atlas : *mut GlyphAtlas, w : u32, h : u32) : i32 {
    unsafe {
        if(w==0u32 || h==0u32) {
            var zi=atlas.slots.size()
            atlas.slots.push(GlyphAtlasSlot { key_hash:0u64,glyph_id:0u16,size_q:0u32,subpixel_q:0u8,page:0u32,x:0u32,y:0u32,width:0u32,height:0u32,bearing_x:0.0f,bearing_y:0.0f,advance:0.0f,placeholder:false,outline_kind:1u8,last_used:atlas.seq })
            return zi as i32
        }
        if(w+1u>atlas.page_size || h+1u>atlas.page_size) { return -1i32 }
        if(atlas.pages.size()==0u32) { add_page(atlas) }
        var p:size_t=0u
        while(p<atlas.pages.size()) {
            var pg=atlas.pages.get_ptr(p)
            if(pg.shelf_x+w>atlas.page_size) { pg.shelf_y=pg.shelf_y+pg.shelf_h; pg.shelf_x=0u32; pg.shelf_h=0u32 }
            if(pg.shelf_y+h<=atlas.page_size) {
                var x=pg.shelf_x; var y=pg.shelf_y
                pg.shelf_x=pg.shelf_x+w+1u32
                if(h>pg.shelf_h){pg.shelf_h=h+1u32}; pg.last_used=atlas.seq
                var idx=atlas.slots.size()
                atlas.slots.push(GlyphAtlasSlot { key_hash:0u64,glyph_id:0u16,size_q:0u32,subpixel_q:0u8,page:p as u32,x:x,y:y,width:w,height:h,bearing_x:0.0f,bearing_y:0.0f,advance:0.0f,placeholder:false,outline_kind:1u8,last_used:atlas.seq })
                return idx as i32
            }
            p=p+1u
        }
        if(atlas.pages.size()<atlas.max_pages) { add_page(atlas); return allocate_slot(atlas,w,h) }
        // Evict the least-recently-used page and rebuild its entries.
        var victim=0i32; var oldest=0xffffffffffffffffu64
        p=0u
        while(p<atlas.pages.size()) { var pg=atlas.pages.get_ptr(p); if(pg.last_used<oldest){oldest=pg.last_used;victim=p as i32}; p=p+1u }
        if(victim<0i32){return -1i32}
        var vi=victim as size_t
        var pp=atlas.pages.get_ptr(vi)
        pp.pixels.clear(); pp.pixels.resize((atlas.page_size as size_t)*(atlas.page_size as size_t)); pp.shelf_x=0u32;pp.shelf_y=0u32;pp.shelf_h=0u32;pp.last_used=atlas.seq
        var j:size_t=0u
        while(j<atlas.slots.size()) {
            if(atlas.slots.get_ptr(j).page==vi as u32) { atlas.slots.remove(j) } else { j=j+1u }
        }
        atlas.evictions=atlas.evictions+1u32
        return allocate_slot(atlas,w,h)
    }
}

func add_page(atlas : *mut GlyphAtlas) {
    unsafe {
        var pg=GlyphAtlasPage { pixels:vector<u8>(), shelf_x:0u32,shelf_y:0u32,shelf_h:0u32,last_used:atlas.seq }
        pg.pixels.resize((atlas.page_size as size_t)*(atlas.page_size as size_t))
        atlas.pages.push(pg)
    }
}

public func glyph_bitmap(font : &font::Font, glyph_id : u16, pixel_size : float, subpixel_q : u8) : Result<GlyphBitmap,UiError> {
    var path=flatten_glyph(font,glyph_id,pixel_size,subpixel_q)
    if(path is Result.Err) { return Result.Err<GlyphBitmap,UiError>(UiError.make(ErrorCode.Unsupported,"glyph outline unsupported")) }
    var Ok(p)=path else return Result.Err<GlyphBitmap,UiError>(UiError.make(ErrorCode.Internal,"glyph path"))
    return rasterize_path(&p)
}

public func flatten_glyph(font : &font::Font, glyph_id : u16, pixel_size : float, subpixel_q : u8) : Result<GlyphPath,UiError> {
    unsafe {
    if(pixel_size<=0.0f || pixel_size!=pixel_size || pixel_size>512.0f) { return Result.Err<GlyphPath,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid glyph size")) }
    if(glyph_id==0u16) { return make_notdef(pixel_size) }
    var out=font.glyph_outline(glyph_id)
    if(out is Result.Err) { return make_notdef(pixel_size) }
    var Ok(o)=out else return make_notdef(pixel_size)
    var upem=font.em_size()
    if(upem==0u16) { return make_notdef(pixel_size) }
    var scale=pixel_size/(upem as float)
    var n=(o.points.size()/2u)
    var path=GlyphPath { points:vector<GlyphPoint2>(), contours:vector<u16>(), bounds:Rect.zero(), advance:0.0f, glyph_id:glyph_id, outline_kind:1u8 }
    var gm=font.glyph_metrics(glyph_id)
    if(gm is Result.Ok) { var Ok(m)=gm else return Result.Err<GlyphPath,UiError>(UiError.make(ErrorCode.Internal,"glyph metrics")); path.advance=(m.advance_width as float)*scale }
    if(n==0u) { return Result.Ok<GlyphPath,UiError>(path) }
    var subpix=(subpixel_q as float)/4.0f
    var first_point:size_t=0u
    var start_idx:size_t=0u
    var ci:size_t=0u
    while(ci<o.contour_ends.size()) {
        var end=o.contour_ends.get_ptr(ci)[0] as size_t
        if(end>=n) { return Result.Err<GlyphPath,UiError>(UiError.make(ErrorCode.InvalidArgument,"contour end")) }
        var start=first_point
        var on=-1i32
        var k=start
        while(k<=end) { var fl=o.flags.get_ptr(k)[0]; if((fl&1u8)!=0u8){on=k as i32;break}; k=k+1u }
        var cur_x:float=0.0f; var cur_y:float=0.0f
        if(on>=0i32) {
            var oi=on as size_t
            cur_x=(o.points.get_ptr(oi*2u)[0] as float)*scale+subpix
            cur_y=-(o.points.get_ptr(oi*2u+1u)[0] as float)*scale+subpix
            start_idx=(oi+1u)
        } else {
            var last=end
            cur_x=(((o.points.get_ptr(last*2u)[0] as float)+(o.points.get_ptr(start*2u)[0] as float))*0.5f)*scale+subpix
            cur_y=-(((o.points.get_ptr(last*2u+1u)[0] as float)+(o.points.get_ptr(start*2u+1u)[0] as float))*0.5f)*scale+subpix
            start_idx=start
        }
        push_path_point(&mut path,cur_x,cur_y,true)
        var processed:size_t=0u
        var idx=start_idx
        var count=end-start+1u
        while(processed<count) {
            var fl=o.flags.get_ptr(idx)[0]
            var px=(o.points.get_ptr(idx*2u)[0] as float)*scale+subpix
            var py=-(o.points.get_ptr(idx*2u+1u)[0] as float)*scale+subpix
            if((fl&1u8)!=0u8) {
                push_path_point(&mut path,px,py,true); cur_x=px;cur_y=py; idx=idx+1u; processed=processed+1u
                if(idx>end){idx=start}
            } else {
                var nidx=idx+1u; if(nidx>end){nidx=start}
                var nfl=o.flags.get_ptr(nidx)[0]
                var nx=(o.points.get_ptr(nidx*2u)[0] as float)*scale+subpix
                var ny=-(o.points.get_ptr(nidx*2u+1u)[0] as float)*scale+subpix
                if((nfl&1u8)!=0u8) {
                    flatten_quad(&mut path,cur_x,cur_y,px,py,nx,ny,0.0625f,0u8)
                    cur_x=nx;cur_y=ny; idx=nidx+1u; processed=processed+2u; if(idx>end){idx=start}
                } else {
                    var mx=(px+nx)*0.5f; var my=(py+ny)*0.5f
                    flatten_quad(&mut path,cur_x,cur_y,px,py,mx,my,0.0625f,0u8)
                    cur_x=mx;cur_y=my; idx=nidx; processed=processed+1u
                }
            }
        }
        var close_x=unsafe(path.points.get_ptr(0u)[0].x)
        var close_y=unsafe(path.points.get_ptr(0u)[0].y)
        push_path_point(&mut path,close_x,close_y,true)
        var cend=(path.points.size()-1u) as u16
        path.contours.push(cend)
        first_point=end+1u; ci=ci+1u
    }
    compute_bounds(&mut path)
    return Result.Ok<GlyphPath,UiError>(path)    }

}

func make_notdef(pixel_size : float) : Result<GlyphPath,UiError> {
    var adv=pixel_size*0.6f
    var path=GlyphPath { points:vector<GlyphPoint2>(), contours:vector<u16>(), bounds:Rect.zero(), advance:adv, glyph_id:0u16, outline_kind:3u8 }
    var h=pixel_size*0.75f
    push_path_point(&mut path,0.0f,-h,true); push_path_point(&mut path,pixel_size*0.5f,-h,true)
    push_path_point(&mut path,pixel_size*0.5f,0.0f,true); push_path_point(&mut path,0.0f,0.0f,true); push_path_point(&mut path,0.0f,-h,true)
    path.contours.push(4u16); compute_bounds(&mut path)
    return Result.Ok<GlyphPath,UiError>(path)
}

func push_path_point(path : &mut GlyphPath, x : float, y : float, on : bool) {
    unsafe { path.points.push(GlyphPoint2 { x:x,y:y,on_curve:on }) }
}

func flatten_quad(path : &mut GlyphPath, x0:float,y0:float,x1:float,y1:float,x2:float,y2:float,tol:float,depth:u8) {
    var mx=(x0+2.0f*x1+x2)*0.25f; var my=(y0+2.0f*y1+y2)*0.25f
    var dx=(x0+x2)*0.5f-mx; var dy=(y0+y2)*0.5f-my
    var d=dx*dx+dy*dy
    if(depth>=8u8 || d<=tol*tol) { push_path_point(path,x2,y2,true); return }
    var ax=(x0+x1)*0.5f; var ay=(y0+y1)*0.5f
    var bx=(x1+x2)*0.5f; var by=(y1+y2)*0.5f
    flatten_quad(path,x0,y0,ax,ay,mx,my,tol,depth+1u8)
    flatten_quad(path,mx,my,bx,by,x2,y2,tol,depth+1u8)
}

func compute_bounds(path : &mut GlyphPath) {
    unsafe {
        if(path.points.size()==0u){path.bounds=Rect.zero();return}
        var minx=path.points.get_ptr(0u).x;var maxx=minx;var miny=path.points.get_ptr(0u).y;var maxy=miny
        var i:size_t=1u
        while(i<path.points.size()) {
            var p=path.points.get_ptr(i)
            if(p.x<minx){minx=p.x};if(p.x>maxx){maxx=p.x};if(p.y<miny){miny=p.y};if(p.y>maxy){maxy=p.y};i=i+1u
        }
        path.bounds=Rect.from_ltrb(minx,miny,maxx,maxy)
    }
}

func glyph_floor(v : float) : float {
    var i=v as i32
    if(v < i as float) { i=i-1i32 }
    return i as float
}
func glyph_ceil(v : float) : float {
    var i=v as i32
    if(v > i as float) { i=i+1i32 }
    return i as float
}

public func rasterize_path(path : &GlyphPath) : Result<GlyphBitmap,UiError> {
    var b=path.bounds
    if(!b.is_finite() || b.w<0.0f || b.h<0.0f || b.x < -1000000.0f || b.y < -1000000.0f || b.x2() > 1000000.0f || b.y2() > 1000000.0f){return Result.Err<GlyphBitmap,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid glyph bounds"))}
    var ox=glyph_floor(b.x); var oy=glyph_floor(b.y)
    var w=(glyph_ceil(b.x2())-ox) as u32; var h=(glyph_ceil(b.y2())-oy) as u32
    if(w==0u32||h==0u32){return Result.Ok<GlyphBitmap,UiError>(GlyphBitmap{width:0u32,height:0u32,bearing_x:ox,bearing_y:oy,advance:path.advance,pixels:vector<u8>(),glyph_id:path.glyph_id,placeholder:path.outline_kind==3u8,outline_kind:path.outline_kind})}
    if(w>512u32||h>512u32||(w as u64)*(h as u64)>262144u64){return Result.Err<GlyphBitmap,UiError>(UiError.make(ErrorCode.ResourceExhausted,"glyph bitmap too large"))}
    var out=GlyphBitmap{width:w,height:h,bearing_x:ox,bearing_y:oy,advance:path.advance,pixels:vector<u8>(),glyph_id:path.glyph_id,placeholder:path.outline_kind==3u8,outline_kind:path.outline_kind}
    out.pixels.resize((w as size_t)*(h as size_t))
    var y:u32=0u
    while(y<h) {
        var x:u32=0u
        while(x<w) {
            var cov:u32=0u
            var sy:u32=0u
            while(sy<4u32){var sx:u32=0u;while(sx<4u32){var px=ox+x as float+(sx as float+0.5f)/4.0f;var py=oy+y as float+(sy as float+0.5f)/4.0f;if(point_in_path(path,px,py)){cov=cov+1u32};sx=sx+1u32};sy=sy+1u32}
            unsafe{out.pixels.get_ptr((y as size_t)*(w as size_t)+(x as size_t))[0]=((cov*255u32)/16u32) as u8}
            x=x+1u32
        }
        y=y+1u32
    }
    return Result.Ok<GlyphBitmap,UiError>(out)
}

func point_in_path(path : &GlyphPath, px:float, py:float) : bool {
    unsafe {
    var winding:i32=0
    var start:size_t=0u
    var ci:size_t=0u
    while(ci<path.contours.size()) {
        var end=path.contours.get_ptr(ci)[0] as size_t
        if(end>=path.points.size()){return false}
        var i=start
        while(i<=end) {
            var j=start
            if(i!=end){j=i+1u}
            var p1=path.points.get_ptr(i);var p2=path.points.get_ptr(j)
            if((p1.y<=py && p2.y>py)||(p2.y<=py && p1.y>py)) {
                var xint=p1.x+(py-p1.y)*(p2.x-p1.x)/(p2.y-p1.y)
                if(xint>px){if(p2.y>p1.y){winding=winding+1i32}else{winding=winding-1i32}}
            }
            i=i+1u
        }
        start=end+1u;ci=ci+1u
    }
    return winding!=0i32
    }
}

public func draw_text_line(font : &font::Font, atlas : *mut GlyphAtlas, font_hash : u64, text : string_view, pixel_size : float, pen_x : float, baseline_y : float, color : Color, opacity : float, dest : *mut ColorBuffer) : float {
    var x=pen_x
    var pos:size_t=0u
    while(pos<text.size()) {
        var step=utf8_next_glyph(text,pos)
        var cp=step[0]
        var gid:u16=0u16
        var gr=font.glyph(cp)
        if(gr is Result.Ok){switch(gr){Ok(g)=>{gid=g}Err(e)=>{gid=0u16}}}
        var e=glyph_atlas_get(atlas,font,font_hash,gid,pixel_size,0u8)
        if(e is Result.Ok) {
            var Ok(en)=e else return x
            glyph_atlas_blit(atlas,&en,dest,x,baseline_y,color,opacity)
            x=x+en.advance
        } else {
            x=x+pixel_size*0.5f
        }
        var adv=step[1]; if(adv==0u32){adv=1u32}
        pos=pos+adv as size_t
    }
    return x
}

func utf8_next_glyph(text : string_view, pos : size_t) : [2]u32 {
    var out:[2]u32=[0u32,1u32]
    if(pos>=text.size()){return out}
    var oc=text.get(pos)
    if(oc.is_none()){return out}
    var b0:u8=0u8
    switch(oc){Some(v)=>{b0=v as u8}None()=>{}}
    var need:size_t=0u; var cp:u32=0u
    if(b0<0x80u8){out[0]=b0 as u32;return out}
    if(b0>=0xC2u8 && b0<=0xDFu8){need=1u;cp=(b0 as u32)&0x1Fu32}
    else if(b0>=0xE0u8 && b0<=0xEFu8){need=2u;cp=(b0 as u32)&0x0Fu32}
    else if(b0>=0xF0u8 && b0<=0xF4u8){need=3u;cp=(b0 as u32)&0x07u32}
    else {out[0]=0xFFFDu32;return out}
    if(pos+need>=text.size()){out[0]=0xFFFDu32;return out}
    var i:size_t=1u
    while(i<=need){var oc2=text.get(pos+i);if(oc2.is_none()){out[0]=0xFFFDu32;return out};var b:u32=0u32;switch(oc2){Some(v)=>{var tb:u8=v as u8;b=tb as u32}None()=>{}};if(b<0x80u32||b>0xBFu32){out[0]=0xFFFDu32;return out};cp=(cp<<6u32)|(b&0x3Fu32);i=i+1u}
    out[0]=cp;out[1]=need as u32+1u32;return out
}

} // namespace ui_internal

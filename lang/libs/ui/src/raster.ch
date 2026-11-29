// P1.9 CPU rasterizer v1. Internal; no host/present/window. P1.10 wires output.
using std::Option;
using std::Result;
using std::Unit;
using std::vector;

// P1.9b: in-tree C hot loops (raster_simd.c). The Chemical wrapper validates
// the buffer, stride and clip; the C side also checks bounds defensively.
@extern @no_mangle
func ui_raster_clear(pixels : *mut u8, bytes : size_t)
@extern @no_mangle
func ui_raster_fill(pixels : *mut u8, w : u32, h : u32, stride : u32, r : u8, g : u8, b : u8, a : u8)
@extern @no_mangle
func ui_raster_blend_rect(pixels : *mut u8, w : u32, h : u32, stride : u32, x0 : u32, y0 : u32, x1 : u32, y1 : u32, r : u8, g : u8, b : u8, a : u8, opacity : float)
@extern @no_mangle
func ui_raster_rounded_rect(pixels : *mut u8, w : u32, h : u32, stride : u32, x0 : u32, y0 : u32, x1 : u32, y1 : u32, rx : float, ry : float, rw : float, rh : float, radius : float, r : u8, g : u8, b : u8, a : u8, opacity : float)
@extern @no_mangle
func ui_raster_copy(dst : *mut u8, dw : u32, dh : u32, dstride : u32, src : *u8, sw : u32, sh : u32, sstride : u32, sx : u32, sy : u32, cw : u32, ch : u32, dx : u32, dy : u32)
@extern func ui_image_blit_nearest(dst : *mut u8, dw : u32, dh : u32, dstride : u32, src : *mut u8, sw : u32, sh : u32, sstride : u32, ch : u32, opaque : u8, sx : float, sy : float, swidth : float, sheight : float, dx : float, dy : float, dwidth : float, dheight : float, x0 : u32, y0 : u32, x1 : u32, y1 : u32, opacity : float) : i32
@extern func ui_image_blit_bilinear(dst : *mut u8, dw : u32, dh : u32, dstride : u32, src : *mut u8, sw : u32, sh : u32, sstride : u32, ch : u32, opaque : u8, sx : float, sy : float, swidth : float, sheight : float, dx : float, dy : float, dwidth : float, dheight : float, x0 : u32, y0 : u32, x1 : u32, y1 : u32, opacity : float) : i32

public namespace ui_internal {

@direct_init
public struct ColorBuffer {
    var width : u32
    var height : u32
    var stride : u32
    var pixels : vector<u8>

    public func new(width_ : u32, height_ : u32) : ColorBuffer {
        var w = width_
        var h = height_
        if(w > 16384u32) { w = 0u32 }
        if(h > 16384u32) { h = 0u32 }
        var b = ColorBuffer { width : w, height : h, stride : w * 4u32, pixels : vector<u8>() }
        if(w > 0u32 && h > 0u32) { b.pixels.resize((w as size_t) * (h as size_t) * 4u) }
        return b
    }
    public func bytes(&self) : size_t { return self.pixels.size() }
    public func valid(&self) : bool {
        if(self.width == 0u32 || self.height == 0u32) { return false }
        if(self.stride < self.width * 4u32) { return false }
        var need = (self.height as size_t - 1u) * (self.stride as size_t) + (self.width as size_t) * 4u
        return self.pixels.size() >= need
    }
    public func clear(&mut self) {
        if(!self.valid()) { return }
        unsafe { ui_raster_clear(self.pixels.mutable_data(), self.pixels.size()) }
    }
    func clear_cpu(&mut self) {
        var i : size_t = 0u
        while(i < self.pixels.size()) { unsafe { self.pixels.get_ptr(i)[0] = 0u8 }; i = i + 1u }
    }
    func put(&mut self, x : u32, y : u32, r : u8, g : u8, b : u8, a : u8) {
        if(x >= self.width || y >= self.height) { return }
        var o = (y as size_t) * (self.stride as size_t) + (x as size_t) * 4u
        if(o + 3u >= self.pixels.size()) { return }
        unsafe {
            self.pixels.get_ptr(o)[0] = r
            self.pixels.get_ptr(o + 1u)[0] = g
            self.pixels.get_ptr(o + 2u)[0] = b
            self.pixels.get_ptr(o + 3u)[0] = a
        }
    }
    func pixel(&self, x : u32, y : u32) : Color {
        if(x >= self.width || y >= self.height) { return Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 } }
        var o = (y as size_t) * (self.stride as size_t) + (x as size_t) * 4u
        unsafe { return Color { r : self.pixels.get_ptr(o)[0], g : self.pixels.get_ptr(o + 1u)[0],
            b : self.pixels.get_ptr(o + 2u)[0], a : self.pixels.get_ptr(o + 3u)[0] } }
    }
    public func copy_rect(&mut self, src : &ColorBuffer, sx : u32, sy : u32, w : u32, h : u32, dx : u32, dy : u32) {
        var y = 0u32
        while(y < h) {
            var x = 0u32
            while(x < w) {
                var c = src.pixel(sx + x, sy + y)
                self.put(dx + x, dy + y, c.r, c.g, c.b, c.a)
                x = x + 1u32
            }
            y = y + 1u32
        }
    }
}

func raster_div255(x : u32) : u32 {
    var n = x + 128u32
    return (n + (n >> 8u32)) >> 8u32
}

func raster_clamp_u8(v : u32) : u8 { if(v > 255u32) { return 255u8 }; return v as u8 }

func raster_blend(buf : *mut ColorBuffer, x : u32, y : u32, c : Color, cov : u8, opacity : float) {
    if(cov == 0u8) { return }
    var op = opacity
    if(op != op || op < 0.0f) { op = 0.0f }
    if(op > 1.0f) { op = 1.0f }
    var sa = ((c.a as u32) * (cov as u32) / 255u32) as u32
    sa = (sa * ((op * 255.0f) as u32)) / 255u32
    if(sa == 0u32) { return }
    var sr = ((c.r as u32) * sa) / 255u32
    var sg = ((c.g as u32) * sa) / 255u32
    var sb = ((c.b as u32) * sa) / 255u32
    unsafe {
        var old = buf.pixel(x,y)
        var ia = 255u32 - sa
        buf.put(x,y, raster_clamp_u8(sr + raster_div255((old.r as u32) * ia)),
            raster_clamp_u8(sg + raster_div255((old.g as u32) * ia)),
            raster_clamp_u8(sb + raster_div255((old.b as u32) * ia)),
            raster_clamp_u8(sa + raster_div255((old.a as u32) * ia)))
    }
}

func raster_rect_bounds(buf : *ColorBuffer, r : Rect, clip : Rect, has_clip : bool) : Rect {
    var x0 = r.x
    var y0 = r.y
    var x1 = r.x2()
    var y1 = r.y2()
    if(has_clip) {
        x0 = max32(x0, clip.x); y0 = max32(y0, clip.y)
        x1 = min32(x1, clip.x2()); y1 = min32(y1, clip.y2())
    }
    x0 = max32(0.0f, x0); y0 = max32(0.0f, y0)
    unsafe { x1 = min32(buf.width as float, x1); y1 = min32(buf.height as float, y1) }
    if(x1 <= x0 || y1 <= y0) { return Rect.zero() }
    return Rect.from_ltrb(x0,y0,x1,y1)
}

func raster_round_cov(px : u32, py : u32, r : Rect, radius : float) : u8 {
    var rad = radius
    if(rad <= 0.0f) { return 255u8 }
    if(rad > r.w * 0.5f) { rad = r.w * 0.5f }
    if(rad > r.h * 0.5f) { rad = r.h * 0.5f }
    if(rad <= 0.0f) { return 255u8 }
    var halfw = r.w * 0.5f
    var halfh = r.h * 0.5f
    var cx = px as float + 0.5f
    var cy = py as float + 0.5f
    var dx = cx - (r.x + halfw)
    var dy = cy - (r.y + halfh)
    if(dx < 0.0f) { dx = 0.0f - dx }
    if(dy < 0.0f) { dy = 0.0f - dy }
    var qx = dx - (halfw - rad)
    var qy = dy - (halfh - rad)
    if(qx < 0.0f) { qx = 0.0f }
    if(qy < 0.0f) { qy = 0.0f }
    if(qx <= 0.0f && qy <= 0.0f) { return 255u8 }
    var cov = 0.0f
    if(qx <= 0.0f) {
        cov = 0.5f - (qy - rad)
    } else if(qy <= 0.0f) {
        cov = 0.5f - (qx - rad)
    } else {
        var q2 = qx * qx + qy * qy
        var r2 = rad * rad
        cov = 0.5f - (q2 - r2) / (2.0f * rad)
    }
    if(cov != cov || cov <= 0.0f) { return 0u8 }
    if(cov >= 1.0f) { return 255u8 }
    return (cov * 255.0f) as u8
}

func raster_rect_xf(r : Rect, t : Transform2D) : Option<Rect> {
    if(t.m[1] != 0.0f || t.m[2] != 0.0f) { return Option.None<Rect>() }
    var x0 = t.m[0] * r.x + t.m[4]
    var y0 = t.m[3] * r.y + t.m[5]
    var x1 = t.m[0] * r.x2() + t.m[4]
    var y1 = t.m[3] * r.y2() + t.m[5]
    if(!finite32(x0) || !finite32(y0) || !finite32(x1) || !finite32(y1)) { return Option.None<Rect>() }
    return Option.Some<Rect>(Rect.from_ltrb(x0,y0,x1,y1))
}

@direct_init
public struct RasterStats {
    var commands : u32
    var drawn : u32
    var skipped : u32
    var clipped : u32
    var pixels : u64
}

public struct Rasterizer {
    var buffer : *mut ColorBuffer
    var stats : RasterStats
    var clip : Rect
    var has_clip : bool
    var opacity : float
    var opacity_stack : [16]float
    var opacity_count : u8
    var use_simd : bool
    var image_simd : bool
    var atlas : *mut GlyphAtlas
    var mask_cache : *mut MaskCache

    public func new(buffer_ : *mut ColorBuffer) : Rasterizer {
        return Rasterizer.make(buffer_, true)
    }
    public func new_with_atlas(buffer_ : *mut ColorBuffer, atlas_ : *mut GlyphAtlas) : Rasterizer {
        var r = Rasterizer.make(buffer_, true)
        r.atlas = atlas_
        return r
    }
    public func new_with_cache(buffer_ : *mut ColorBuffer, cache_ : *mut MaskCache) : Rasterizer {
        var r = Rasterizer.make(buffer_, true)
        r.mask_cache = cache_
        return r
    }
    public func new_with_atlas_cache(buffer_ : *mut ColorBuffer, atlas_ : *mut GlyphAtlas, cache_ : *mut MaskCache) : Rasterizer {
        var r = Rasterizer.make(buffer_, true)
        r.atlas = atlas_
        r.mask_cache = cache_
        return r
    }
    // Test/non-x86 escape hatch: same command path, scalar Chemical pixels.
    public func new_scalar(buffer_ : *mut ColorBuffer) : Rasterizer {
        return Rasterizer.make(buffer_, false)
    }
    func make(buffer_ : *mut ColorBuffer, simd : bool) : Rasterizer {
        var c = Rect.new(0.0f,0.0f,0.0f,0.0f)
        if(buffer_ != null) { unsafe { c = Rect.new(0.0f,0.0f,buffer_.width as float, buffer_.height as float) } }
        return Rasterizer { buffer : buffer_, stats : RasterStats { commands:0u32, drawn:0u32, skipped:0u32, clipped:0u32, pixels:0u64 }, clip:c, has_clip:true, opacity:1.0f, opacity_stack : zeroed<[16]float>(), opacity_count:0u8, use_simd : simd, image_simd : simd, atlas : null, mask_cache : null }
    }

    public func render(&mut self, list : &DisplayList) : RasterStats {
        if(self.buffer == null) { return self.stats }
        var tile = Rect.new(0.0f,0.0f,0.0f,0.0f)
        unsafe { tile = Rect.new(0.0f,0.0f,self.buffer.width as float,self.buffer.height as float) }
        return self.render_tile(list, tile, true)
    }

    // Absolute-device tile scissor. Adjacent tiles use the same per-pixel
    // coverage geometry, so a rounded edge crossing a tile boundary is split
    // without a seam or a double-blended pixel. `clear=false` is for the
    // second and later tiles of one surface.
    public func render_tile(&mut self, list : &DisplayList, tile : Rect, clear : bool) : RasterStats {
        if(self.buffer == null) { return self.stats }
        unsafe {
            if(!self.buffer.valid()) { return self.stats }
            if(clear) {
                if(self.use_simd) { self.buffer.clear() } else { self.buffer.clear_cpu() }
            }
            self.stats = RasterStats { commands : 0u32, drawn : 0u32, skipped : 0u32, clipped : 0u32, pixels : 0u64 }
            var full = Rect.new(0.0f,0.0f,self.buffer.width as float,self.buffer.height as float)
            self.clip = display_rect_intersect(full, tile, true)
            self.has_clip = true; self.opacity = 1.0f; self.opacity_count = 0u8
            if(self.clip.w <= 0.0f || self.clip.h <= 0.0f) { return self.stats }
            var i : size_t = 0u
            while(i < list.commands.size()) {
                self.stats.commands = self.stats.commands + 1u32
                var c = list.commands.get_ptr(i)[0]
                self.draw_command(list, c)
                i = i + 1u
            }
        }
        return self.stats
    }

    func draw_text(&mut self, list : &DisplayList, c : DisplayCommand) : bool {
        if(self.atlas == null) { return false }
        if(c.glyph_start >= list.glyphs.size()) { return c.glyph_count == 0u32 }
        var end = c.glyph_start + c.glyph_count
        if(end > list.glyphs.size()) { end = list.glyphs.size() as u32 }
        var clip = self.clip
        if(c.has_clip) { clip = display_rect_intersect(clip, c.clip, true) }
        var i = c.glyph_start
        while(i < end) {
            unsafe {
                var q = list.glyphs.get_ptr(i as size_t)
                var gx0 = q.x; var gy0 = q.y
                var gx1 = gx0 + q.entry.width as float; var gy1 = gy0 + q.entry.height as float
                var ix0 = max32(gx0, clip.x); var iy0 = max32(gy0, clip.y)
                var ix1 = min32(gx1, clip.x2()); var iy1 = min32(gy1, clip.y2())
                if(ix1 > ix0 && iy1 > iy0) {
                    var sx = (ix0 - gx0) as u32; var sy = (iy0 - gy0) as u32
                    var sw = (ix1 - ix0) as u32; var sh = (iy1 - iy0) as u32
                    glyph_atlas_blit_region(self.atlas, &q.entry, sx, sy, sw, sh,
                        ix0 as i32, iy0 as i32, self.buffer, q.color, q.opacity * self.opacity)
                    self.stats.pixels = self.stats.pixels + (sw as u64) * (sh as u64)
                }
            }
            i = i + 1u32
        }
        return true
    }

    func make_alpha_mask(&mut self, flat : *PathFlatten, width : u32, height : u32, tr : Transform2D, even : bool) : vector<u8> {
        unsafe {
        var out=vector<u8>()
        if(width==0u32 || height==0u32 || flat==null || !flat.valid) { return out }
        var tmp=ColorBuffer.new(width,height)
        var temp=Rasterizer.new(&raw mut tmp)
        var cmd=display_empty_command(DisplayCommandKind.Path)
        cmd.color=Color.rgba(255u8,255u8,255u8,255u8)
        cmd.transform=tr; cmd.has_clip=false; cmd.opacity=1.0f
        var _=temp.draw_path_flat(flat,cmd,even)
        var i:u32=0u32
        while(i<height){var j:u32=0u32;while(j<width){out.push(tmp.pixel(j,i).a);j=j+1u32};i=i+1u32}
        return out
        }
    }
    func blend_mask(&mut self, e : *MaskEntry, x0 : i32, y0 : i32, color : Color, opacity : float) {
        unsafe {
        if(e==null || e.alpha.size()==0u32) { return }
        var opa = opacity
        if(opa != opa || opa < 0.0f) { opa = 0.0f }
        if(opa > 1.0f) { opa = 1.0f }
        var op8 = (opa * 255.0f) as u32
        if(op8 == 0u32 || color.a == 0u8) { return }
        var cx0=glyph_floor(self.clip.x) as i32; var cy0=glyph_floor(self.clip.y) as i32
        var cx1=glyph_ceil(self.clip.x2()) as i32; var cy1=glyph_ceil(self.clip.y2()) as i32
        var xa=x0;if(xa<cx0){xa=cx0};var ya=y0;if(ya<cy0){ya=cy0}
        var xb=x0+(e.width as i32);var yb=y0+(e.height as i32);if(xb>cx1){xb=cx1};if(yb>cy1){yb=cy1}
        if(xa>=xb||ya>=yb){return}
        var buf=self.buffer
        var stride=buf.stride as size_t
        var pixels=buf.pixels.mutable_data()
        var y=ya
        while(y<yb){
            var x=xa
            var srcrow=((y-y0) as size_t)*(e.width as size_t)
            while(x<xb){
                var a=e.alpha.get_ptr(srcrow+((x-x0) as size_t))[0]
                if(a>0u8){
                    var sa=(color.a as u32)*(a as u32)/255u32
                    sa=(sa*op8)/255u32
                    if(sa>0u32){
                        var off=(y as size_t)*stride+(x as size_t)*4u
                        var sr=(color.r as u32)*sa/255u32
                        var sg=(color.g as u32)*sa/255u32
                        var sb=(color.b as u32)*sa/255u32
                        var ia=255u32-sa
                        pixels[off]=raster_clamp_u8(sr+raster_div255((pixels[off] as u32)*ia))
                        pixels[off+1u]=raster_clamp_u8(sg+raster_div255((pixels[off+1u] as u32)*ia))
                        pixels[off+2u]=raster_clamp_u8(sb+raster_div255((pixels[off+2u] as u32)*ia))
                        pixels[off+3u]=raster_clamp_u8(sa+raster_div255((pixels[off+3u] as u32)*ia))
                    }
                }
                x=x+1i32
            }
            y=y+1i32
        }
        }
    }
    func icon_mask_key(&self, c : DisplayCommand, width : u32, height : u32) : u64 {
        return mask_key(width,height,f32_bits(absf32(c.width)),c.stroke_cap,c.stroke_join, ((c.icon.index() as u64) << 32u64) | 0x49434f4eu64)
    }
    func path_mask_key(&self, flat : *PathFlatten, c : DisplayCommand, even : bool) : u64 {
        unsafe {
        var h:u64=1469598103934665603u64
        h=mask_mix(h,f32_bits(c.width) as u64);h=mask_mix(h,c.stroke_cap as u64);h=mask_mix(h,c.stroke_join as u64)
        var ev : u64 = 0u64; if(even){ev=1u64}; h=mask_mix(h,ev)
        h=mask_mix(h,f32_bits(c.transform.m[0]) as u64);h=mask_mix(h,f32_bits(c.transform.m[1]) as u64)
        h=mask_mix(h,f32_bits(c.transform.m[2]) as u64);h=mask_mix(h,f32_bits(c.transform.m[3]) as u64)
        h=mask_mix(h,f32_bits(c.transform.m[4]) as u64);h=mask_mix(h,f32_bits(c.transform.m[5]) as u64)
        if(flat!=null){var i:size_t=0u;while(i<flat.points.size()){var p=flat.points.get_ptr(i)[0];h=mask_mix(h,f32_bits(p.x) as u64);h=mask_mix(h,f32_bits(p.y) as u64);i=i+1u}}
        return h
        }
    }
    func image_texel(info : ImageRasterInfo, x : i32, y : i32) : Color {
        unsafe {
            if(!info.valid || info.pixels==null || info.width==0u32 || info.height==0u32){return Color.rgba(0u8,0u8,0u8,0u8)}
            var xx=x;if(xx<0){xx=0};if(xx>=info.width as i32){xx=info.width as i32-1}
            var yy=y;if(yy<0){yy=0};if(yy>=info.height as i32){yy=info.height as i32-1}
            var c=info.channels;var off=((yy as size_t)*(info.width as size_t)+(xx as size_t))*(c as size_t)
            var p=info.pixels
            if(c==1u32){var v=p[off];return Color.rgba(v,v,v,255u8)}
            if(c==2u32){var v=p[off];return Color.rgba(v,v,v,p[off+1u])}
            if(c==3u32){return Color.rgba(p[off],p[off+1u],p[off+2u],255u8)}
            return Color.rgba(p[off],p[off+1u],p[off+2u],p[off+3u])
        }
    }
    func image_sample(&self, info : ImageRasterInfo, sx : float, sy : float, filter : ImageFilter) : Color {
        if(filter == ImageFilter.Nearest){return self.image_texel(info, glyph_floor(sx) as i32,glyph_floor(sy) as i32)}
        var x0=glyph_floor(sx-0.5f) as i32;var y0=glyph_floor(sy-0.5f) as i32
        var fx=sx-0.5f-x0 as float;var fy=sy-0.5f-y0 as float
        var p00=self.image_texel(info,x0,y0);var p10=self.image_texel(info,x0+1i32,y0)
        var p01=self.image_texel(info,x0,y0+1i32);var p11=self.image_texel(info,x0+1i32,y0+1i32)
        // Interpolate premultiplied channels so transparent pixels do not fringe.
        var ai00 : int = p00.a as int;var ai10 : int = p10.a as int;var ai01 : int = p01.a as int;var ai11 : int = p11.a as int
        var alpha00=(ai00 as float)/255.0f;var alpha10=(ai10 as float)/255.0f;var alpha01=(ai01 as float)/255.0f;var alpha11=(ai11 as float)/255.0f
        var alpha=alpha00*(1.0f-fx)*(1.0f-fy)+alpha10*fx*(1.0f-fy)+alpha01*(1.0f-fx)*fy+alpha11*fx*fy
        var rr=((p00.r as float)*alpha00)*(1.0f-fx)*(1.0f-fy)+((p10.r as float)*alpha10)*fx*(1.0f-fy)+((p01.r as float)*alpha01)*(1.0f-fx)*fy+((p11.r as float)*alpha11)*fx*fy
        var gg=((p00.g as float)*alpha00)*(1.0f-fx)*(1.0f-fy)+((p10.g as float)*alpha10)*fx*(1.0f-fy)+((p01.g as float)*alpha01)*(1.0f-fx)*fy+((p11.g as float)*alpha11)*fx*fy
        var bb=((p00.b as float)*alpha00)*(1.0f-fx)*(1.0f-fy)+((p10.b as float)*alpha10)*fx*(1.0f-fy)+((p01.b as float)*alpha01)*(1.0f-fx)*fy+((p11.b as float)*alpha11)*fx*fy
        if(alpha<=0.0001f){return Color.rgba(0u8,0u8,0u8,0u8)}
        return Color.rgba((rr/alpha) as u8,(gg/alpha) as u8,(bb/alpha) as u8,(alpha*255.0f) as u8)
    }
    func image_region(&mut self, info : ImageRasterInfo, c : DisplayCommand, src : Rect, dst : Rect) {
        unsafe {
        if(src.w<=0.0f || src.h<=0.0f || dst.w<=0.0f || dst.h<=0.0f){return}
        var tr=c.transform;var det=tr.m[0]*tr.m[3]-tr.m[1]*tr.m[2]
        if(absf32(det)<0.000001f){return}
        var p0=tr.transform_point(Point.new(dst.x,dst.y));var p1=tr.transform_point(Point.new(dst.x2(),dst.y))
        var p2=tr.transform_point(Point.new(dst.x,dst.y2()));var p3=tr.transform_point(Point.new(dst.x2(),dst.y2()))
        var minx=min32(min32(p0.x,p1.x),min32(p2.x,p3.x));var maxx=max32(max32(p0.x,p1.x),max32(p2.x,p3.x))
        var miny=min32(min32(p0.y,p1.y),min32(p2.y,p3.y));var maxy=max32(max32(p0.y,p1.y),max32(p2.y,p3.y))
        var x0=glyph_floor(max32(minx,self.clip.x)) as u32;var y0=glyph_floor(max32(miny,self.clip.y)) as u32
        var x1=glyph_ceil(min32(maxx,self.clip.x2())) as u32;var y1=glyph_ceil(min32(maxy,self.clip.y2())) as u32
        if(x0>=x1||y0>=y1){return}
        // Fast identity-transform RGBA path. The C helper validates every
        // pointer, stride, clip and source range and never allocates.
        var identity=tr.m[0]==1.0f && tr.m[1]==0.0f && tr.m[2]==0.0f && tr.m[3]==1.0f && tr.m[4]==0.0f && tr.m[5]==0.0f
        if((self.image_simd || c.image_filter == ImageFilter.Bilinear) && identity && info.channels==4u32){
            var rx0=x0;var ry0=y0;var rx1=x1;var ry1=y1
            if(c.has_clip){
                var lx0=glyph_floor(max32(c.clip.x,0.0f)) as u32;var ly0=glyph_floor(max32(c.clip.y,0.0f)) as u32
                var lx1=glyph_ceil(c.clip.x2()) as u32;var ly1=glyph_ceil(c.clip.y2()) as u32
                if(rx0<lx0){rx0=lx0};if(ry0<ly0){ry0=ly0};if(rx1>lx1){rx1=lx1};if(ry1>ly1){ry1=ly1}
                if(rx0>=rx1 || ry0>=ry1){return}
            }
            var sstride=info.width*4u32
            var opq : u8 = 0u8;if(info.opaque){opq=1u8}
            var cnt=0i32
            if(c.image_filter == ImageFilter.Bilinear){
                cnt=unsafe(ui_image_blit_bilinear(self.buffer.pixels.mutable_data(),self.buffer.width,self.buffer.height,self.buffer.stride,
                    info.pixels as *mut u8,info.width,info.height,sstride,4u32,opq,
                    src.x,src.y,src.w,src.h,dst.x,dst.y,dst.w,dst.h,rx0,ry0,rx1,ry1,c.opacity*self.opacity))
            } else {
                cnt=unsafe(ui_image_blit_nearest(self.buffer.pixels.mutable_data(),self.buffer.width,self.buffer.height,self.buffer.stride,
                    info.pixels as *mut u8,info.width,info.height,sstride,4u32,opq,
                    src.x,src.y,src.w,src.h,dst.x,dst.y,dst.w,dst.h,rx0,ry0,rx1,ry1,c.opacity*self.opacity))
            }
            if(cnt>0i32){self.stats.pixels=self.stats.pixels+cnt as u64}
            return
        }
        var y=y0
        while(y<y1){var x=x0
            while(x<x1){
                var dx=(x as float)+0.5f-tr.m[4];var dy=(y as float)+0.5f-tr.m[5]
                var lx=(tr.m[3]*dx-tr.m[2]*dy)/det;var ly=(-tr.m[1]*dx+tr.m[0]*dy)/det
                if(lx>=dst.x && lx<dst.x2() && ly>=dst.y && ly<dst.y2() && (!c.has_clip || (lx>=c.clip.x && lx<c.clip.x2() && ly>=c.clip.y && ly<c.clip.y2()))){
                    var u=(lx-dst.x)/dst.w;var v=(ly-dst.y)/dst.h
                    var col=self.image_sample(info,src.x+u*src.w,src.y+v*src.h,c.image_filter)
                    if(col.a>0u8){raster_blend(self.buffer,x,y,col,255u8,c.opacity*self.opacity);self.stats.pixels=self.stats.pixels+1u64}
                }
                x=x+1u32}
            y=y+1u32}
        }
    }
    func draw_image(&mut self, list : &DisplayList, c : DisplayCommand) : bool {
        unsafe {
        var info=image_store_info(c.image)
        if(!info.valid){return false}
        var iw=info.width as float;var ih=info.height as float
        var box=c.rect
        if(c.nine_slice.src_left>0.0f || c.nine_slice.src_top>0.0f || c.nine_slice.src_right>0.0f || c.nine_slice.src_bottom>0.0f){
            var sl=c.nine_slice.src_left;if(sl>iw){sl=iw};var st=c.nine_slice.src_top;if(st>ih){st=ih}
            var sr=c.nine_slice.src_right;if(sr>iw){sr=iw};var sb=c.nine_slice.src_bottom;if(sb>ih){sb=ih}
            var dl=c.nine_slice.dst_left;var dt=c.nine_slice.dst_top;var dr=c.nine_slice.dst_right;var db=c.nine_slice.dst_bottom
            if(dl<0.0f){dl=0.0f};if(dt<0.0f){dt=0.0f};if(dr<0.0f){dr=0.0f};if(db<0.0f){db=0.0f}
            var xs=[0.0f,dl,box.w-dr,box.w]
            var ys=[0.0f,dt,box.h-db,box.h]
            var sxs=[0.0f,sl,iw-sr,iw]
            var sys=[0.0f,st,ih-sb,ih]
            var ry:u32=0u32
            while(ry<3u32){var rx:u32=0u32
                while(rx<3u32){
                    var dx0=min32(xs[rx],xs[rx+1u32]);var dx1=max32(xs[rx],xs[rx+1u32])
                    var dy0=min32(ys[ry],ys[ry+1u32]);var dy1=max32(ys[ry],ys[ry+1u32])
                    var sx0=min32(sxs[rx],sxs[rx+1u32]);var sx1=max32(sxs[rx],sxs[rx+1u32])
                    var sy0=min32(sys[ry],sys[ry+1u32]);var sy1=max32(sys[ry],sys[ry+1u32])
                    if(rx==1u32 && ry==1u32 && c.nine_slice.tile_center && sx1>sx0 && sy1>sy0){
                        var tw=sx1-sx0;var th=sy1-sy0;var ty=box.y+dy0
                        while(ty<box.y+dy1){var tx=box.x+dx0
                            while(tx<box.x+dx1){var w=tw;var h=th
                                if(tx+w>box.x+dx1){w=box.x+dx1-tx};if(ty+h>box.y+dy1){h=box.y+dy1-ty}
                                if(w>0.0f && h>0.0f){self.image_region(info,c,Rect.new(sx0,sy0,w,h),Rect.new(tx,ty,w,h))}
                                tx=tx+tw}
                            ty=ty+th}
                    } else {
                        self.image_region(info,c,Rect.from_ltrb(sx0,sy0,sx1,sy1),Rect.from_ltrb(box.x+dx0,box.y+dy0,box.x+dx1,box.y+dy1))
                    }
                    rx=rx+1u32}
                ry=ry+1u32}
            return true
        }
        var dst=box;var src=Rect.new(0.0f,0.0f,iw,ih)
        var fit=c.image_fit
        if(fit == ImageFit.Contain || fit == ImageFit.ScaleDown || fit == ImageFit.Cover){
            var sx=box.w/iw;var sy=box.h/ih
            var s=sx;if(sy<sx){s=sy}
            if(fit == ImageFit.Cover){if(sx>sy){s=sx}else{s=sy}}
            if(fit == ImageFit.ScaleDown && (iw<=box.w && ih<=box.h)){s=1.0f;dst=Rect.new(box.x+(box.w-iw)*0.5f,box.y+(box.h-ih)*0.5f,iw,ih);src=Rect.new(0.0f,0.0f,iw,ih)}
            else if(fit == ImageFit.Cover){dst=box;var cw=box.w/s;var ch=box.h/s;src=Rect.new((iw-cw)*0.5f,(ih-ch)*0.5f,cw,ch)}
            else {var dw=iw*s;var dh=ih*s;dst=Rect.new(box.x+(box.w-dw)*0.5f,box.y+(box.h-dh)*0.5f,dw,dh);src=Rect.new(0.0f,0.0f,iw,ih)}
        } else if(fit == ImageFit.None){
            dst=Rect.new(box.x+(box.w-iw)*0.5f,box.y+(box.h-ih)*0.5f,iw,ih);src=Rect.new(0.0f,0.0f,iw,ih)
        }
        self.image_region(info,c,src,dst)
        return true
        }
    }

    func draw_path(&mut self, list : &DisplayList, c : DisplayCommand) : bool {
        unsafe {
        if(c.path_index>=list.paths.size()){return false}
        var pth=list.paths.get_ptr(c.path_index as size_t)
        var flat=path_flatten(unsafe(&*pth)); if(!flat.valid){return false}
        if(c.width>0.0f){flat=raster_stroke_flat(&flat,c.width,c.stroke_cap,c.stroke_join)}
        var even=pth.fill_rule==1u8
        if(self.mask_cache!=null){
            var key=self.path_mask_key(&raw mut flat,c,even)
            var hit=(*self.mask_cache).get(key)
            if(hit is Option.Some){var Some(hi)=hit else return false;var e=(*self.mask_cache).entry_ptr(hi);if(e!=null){self.blend_mask(e,e.x,e.y,c.color,c.opacity);return true}}
            // Build a device-space alpha mask for the next frame from a fresh
            // flatten; the original flat is still needed for the cold draw.
            var mflat=path_flatten(unsafe(&*pth));if(mflat.valid){if(c.width>0.0f){mflat=raster_stroke_flat(&mflat,c.width,c.stroke_cap,c.stroke_join)}
                var minx=1000000.0f;var miny=1000000.0f;var maxx=-1000000.0f;var maxy=-1000000.0f;var pi:size_t=0u
                while(pi<mflat.points.size()){var p=mflat.points.get_ptr(pi)[0];var q=c.transform.transform_point(p);if(q.x<minx){minx=q.x};if(q.x>maxx){maxx=q.x};if(q.y<miny){miny=q.y};if(q.y>maxy){maxy=q.y};pi=pi+1u}
                var mx0=glyph_floor(minx) as i32;var my0=glyph_floor(miny) as i32;var mx1=glyph_ceil(maxx) as i32;var my1=glyph_ceil(maxy) as i32
                if(mx1>mx0 && my1>my0){var mw=(mx1-mx0) as u32;var mh=(my1-my0) as u32;if((mw as u64)*(mh as u64)<=4000000u64){var local=Transform2D.translate(0.0f-mx0 as float,0.0f-my0 as float).multiply(c.transform);var mask=self.make_alpha_mask(&raw mut mflat,mw,mh,local,even);if(mask.size()>0u32){var _=self.mask_cache.put(key,mask,mw,mh,mx0,my0)}}}}
        }
        return self.draw_path_flat(&raw mut flat,c,even)
        }
    }
    func draw_icon(&mut self, list : &DisplayList, c : DisplayCommand) : bool {
        unsafe {
        if(c.icon.index()==0u32 || c.path_index>=list.paths.size()){return false}
        var pth=list.paths.get_ptr(c.path_index as size_t)
        var s=1.0f
        if(c.rect.w>0.0f && c.rect.h>0.0f){var sw=c.rect.w/24.0f;var sh=c.rect.h/24.0f;s=sw;if(sh<sw){s=sh}}
        var tr=c.transform
        var axis=absf32(tr.m[1])<0.0001f && absf32(tr.m[2])<0.0001f && tr.m[0]>0.0f && tr.m[3]>0.0f
        var origin=tr.transform_point(Point.new(c.rect.x,c.rect.y))
        var ox=glyph_floor(origin.x) as i32;var oy=glyph_floor(origin.y) as i32
        var integral=absf32(origin.x-ox as float)<0.0001f && absf32(origin.y-oy as float)<0.0001f
        if(self.mask_cache!=null && axis && integral && s>0.0f){
            var sx=tr.m[0]*s;var sy=tr.m[3]*s
            var mw=glyph_ceil(24.0f*sx) as u32;var mh=glyph_ceil(24.0f*sy) as u32
            if(mw>0u32 && mh>0u32){var key=self.icon_mask_key(c,mw,mh)
                var hit=(*self.mask_cache).get(key)
                if(hit is Option.Some){var Some(hi)=hit else return false;var e=(*self.mask_cache).entry_ptr(hi);if(e!=null){self.blend_mask(e,ox,oy,c.color,c.opacity*c.opacity);return true}}
                // Cold: preserve the exact existing raster for the first frame,
                // then build the reusable local alpha mask.
                var flat=path_flatten(unsafe(&*pth));if(flat.valid){var stroke=c.width;var cap=c.stroke_cap;var join=c.stroke_join;if(stroke>0.0f){flat=raster_stroke_flat(&flat,stroke,cap,join)};var coldc=c;var ltr=Transform2D.translate(c.rect.x,c.rect.y).multiply(Transform2D.scale(s,s));coldc.transform=tr.multiply(ltr);var _=self.draw_path_flat(&raw mut flat,coldc,false)}
                var mflat=path_flatten(unsafe(&*pth));if(mflat.valid){if(c.width>0.0f){mflat=raster_stroke_flat(&mflat,c.width,c.stroke_cap,c.stroke_join)};var local=Transform2D.scale(sx,sy);var mask=self.make_alpha_mask(&raw mut mflat,mw,mh,local,false);if(mask.size()>0u32){var _=self.mask_cache.put(key,mask,mw,mh,0,0)}}
                return true
            }
        }
        var flat=path_flatten(unsafe(&*pth)); if(!flat.valid){return false}
        if(c.width>0.0f){flat=raster_stroke_flat(&flat,c.width,c.stroke_cap,c.stroke_join)}
        var local=Transform2D.translate(c.rect.x,c.rect.y).multiply(Transform2D.scale(s,s))
        var saved=c.transform; c.transform=saved.multiply(local); c.width=2.0f
        var ok=self.draw_path_flat(&raw mut flat,c,false)
        c.transform=saved; return ok
        }
    }
    func add_path_span(&self, cov : *mut u8, xbase : u32, xhi : u32, xa : float, xb : float) {
        unsafe {
        var px = glyph_floor(max32(xa, xbase as float)) as u32
        var pend = glyph_ceil(min32(xb, xhi as float)) as u32
        while(px < pend) {
            var c = 0u8
            var sx = 0u32
            while(sx < 4u32) {
                var sxv = px as float + (sx as float + 0.5f) / 4.0f
                if(sxv >= xa && sxv < xb) { c = c + 1u8 }
                sx = sx + 1u32
            }
            cov[(px - xbase) as size_t] = cov[(px - xbase) as size_t] + c
            px = px + 1u32
        }
        }
    }
    func draw_path_flat(&mut self, flat : *PathFlatten, c : DisplayCommand, even : bool) : bool {
        unsafe {
        if(flat==null || !flat.valid || flat.points.size()==0u32){return true}
        var tr=c.transform; var clip=self.clip
        if(c.has_clip){var cc=raster_rect_xf(c.clip,tr);if(cc is Option.Some){var Some(cr)=cc else return false;clip=display_rect_intersect(clip,cr,true)}}
        var minx=1000000.0f;var miny=1000000.0f;var maxx=-1000000.0f;var maxy=-1000000.0f;var i:size_t=0u
        while(i<flat.points.size()){var p=tr.transform_point(flat.points.get_ptr(i)[0]);flat.points.get_ptr(i)[0]=p;if(p.x<minx){minx=p.x};if(p.x>maxx){maxx=p.x};if(p.y<miny){miny=p.y};if(p.y>maxy){maxy=p.y};i=i+1u}
        var x0=glyph_floor(max32(minx,clip.x)) as u32;var y0=glyph_floor(max32(miny,clip.y)) as u32;var x1=glyph_ceil(min32(maxx,clip.x2())) as u32;var y1=glyph_ceil(min32(maxy,clip.y2())) as u32
        if(x0>=x1||y0>=y1){return true}
        var rw=(x1-x0) as u64;var rh=(y1-y0) as u64;if(rw*rh>4000000u64){return false}
        var cov=vector<u8>();var cw:u32=0u32;while(cw<(rw as u32)){cov.push(0u8);cw=cw+1u32}
        var y=y0
        while(y<y1){
            var k:u32=0u32;while(k<(rw as u32)){cov.get_ptr(k as size_t)[0]=0u8;k=k+1u32}
            var sy:u32=0u32
            while(sy<4u32){
                var py=y as float+(sy as float+0.5f)/4.0f
                var xs : [1024]float
                var dirs : [1024]i32
                var n:u32=0u32;var start:size_t=0u;var ci:size_t=0u
                while(ci<flat.ends.size()){
                    var endp=flat.ends.get_ptr(ci)[0] as size_t
                    if(endp>=flat.points.size()){start=endp+1u;ci=ci+1u;continue}
                    var ei=start
                    while(ei<=endp){
                        var ej=start;if(ei<endp){ej=ei+1u}
                        var pa=flat.points.get_ptr(ei)[0];var pb=flat.points.get_ptr(ej)[0]
                        if((pa.y<=py&&pb.y>py)||(pb.y<=py&&pa.y>py)){
                            var xx=pa.x+(py-pa.y)*(pb.x-pa.x)/(pb.y-pa.y)
                            if(n<1024u32){xs[n as size_t]=xx;if(pb.y>pa.y){dirs[n as size_t]=1i32}else{dirs[n as size_t]=-1i32};n=n+1u32}
                        }
                        ei=ei+1u
                    }
                    start=endp+1u;ci=ci+1u
                }
                if(n>1u32){
                    var a:u32=1u32
                    while(a<n){var xv=xs[a as size_t];var dv=dirs[a as size_t];var b=a
                        while(b>0u32 && xs[(b-1u32) as size_t]>xv){xs[b as size_t]=xs[(b-1u32) as size_t];dirs[b as size_t]=dirs[(b-1u32) as size_t];b=b-1u32}
                        xs[b as size_t]=xv;dirs[b as size_t]=dv;a=a+1u32}
                    if(even){
                        var q:u32=0u32
                        while(q+1u32<n){self.add_path_span(cov.get_ptr(0),x0,x1,xs[q as size_t],xs[(q+1u32) as size_t]);q=q+2u32}
                    } else {
                        var w:i32=0i32;var q:u32=0u32
                        while(q+1u32<n){w=w+dirs[q as size_t];if(w!=0i32){self.add_path_span(cov.get_ptr(0),x0,x1,xs[q as size_t],xs[(q+1u32) as size_t])};q=q+1u32}
                    }
                }
                sy=sy+1u32
            }
            var px=x0
            while(px<x1){var cvg=cov.get_ptr((px-x0) as size_t)[0];if(cvg>0u8){raster_blend(self.buffer,px,y,c.color,((cvg as u32)*255u32)/16u32 as u8,c.opacity*self.opacity)};px=px+1u32}
            y=y+1u32
        }
        return true
        }
    }
    func draw_command(&mut self, list : &DisplayList, c : DisplayCommand) {
        if(c.kind == DisplayCommandKind.ClipPush) { return }
        if(c.kind == DisplayCommandKind.ClipPop) { return }
        if(c.kind == DisplayCommandKind.LayerPush) {
            if(self.opacity_count < 16u8) {
                self.opacity_stack[self.opacity_count as size_t] = self.opacity
                self.opacity_count = self.opacity_count + 1u8
                self.opacity = self.opacity * c.opacity
            }
            return
        }
        if(c.kind == DisplayCommandKind.LayerPop) {
            if(self.opacity_count > 0u8) {
                self.opacity_count = self.opacity_count - 1u8
                self.opacity = self.opacity_stack[self.opacity_count as size_t]
            }
            return
        }
        if(c.kind == DisplayCommandKind.TransformPush) { return }
        if(c.kind == DisplayCommandKind.TransformPop) { return }
        if(c.kind == DisplayCommandKind.Text) {
            if(!self.draw_text(list, c)) { self.stats.skipped = self.stats.skipped + 1u32 }
            else { self.stats.drawn = self.stats.drawn + 1u32 }
            return
        }
        if(c.kind == DisplayCommandKind.Path) {
            if(!self.draw_path(list,c)) { self.stats.skipped=self.stats.skipped+1u32 } else { self.stats.drawn=self.stats.drawn+1u32 }
            return
        }
        if(c.kind == DisplayCommandKind.Icon) {
            if(!self.draw_icon(list,c)) { self.stats.skipped=self.stats.skipped+1u32 } else { self.stats.drawn=self.stats.drawn+1u32 }
            return
        }
        if(c.kind == DisplayCommandKind.Image) {
            if(!self.draw_image(list,c)) { self.stats.skipped=self.stats.skipped+1u32 } else { self.stats.drawn=self.stats.drawn+1u32 }
            return
        }
        if(c.kind == DisplayCommandKind.Gradient || c.kind == DisplayCommandKind.Shadow) {
            self.stats.skipped = self.stats.skipped + 1u32
            return
        }
        var xf = raster_rect_xf(c.rect, c.transform)
        if(xf is Option.None) { self.stats.skipped = self.stats.skipped + 1u32; return }
        var Some(tr) = xf else return
        var clip = self.clip
        if(c.has_clip) { clip = display_rect_intersect(clip, c.clip, true) }
        var r = raster_rect_bounds(self.buffer, tr, clip, true)
        if(r.w <= 0.0f || r.h <= 0.0f) { self.stats.clipped = self.stats.clipped + 1u32; return }
        if(c.kind == DisplayCommandKind.Rect) {
            var ix0 = r.x as u32
            var iy0 = r.y as u32
            var ix1 = r.x2() as u32
            var iy1 = r.y2() as u32
            if(self.use_simd) {
                unsafe { ui_raster_blend_rect(self.buffer.pixels.mutable_data(), self.buffer.width, self.buffer.height, self.buffer.stride, ix0, iy0, ix1, iy1, c.color.r, c.color.g, c.color.b, c.color.a, c.opacity*self.opacity) }
                self.stats.pixels = self.stats.pixels + ((ix1 - ix0) as u64) * ((iy1 - iy0) as u64)
            } else {
                var y = iy0
                while(y < iy1) {
                    var x = ix0
                    while(x < ix1) { raster_blend(self.buffer,x,y,c.color,255u8,c.opacity*self.opacity); self.stats.pixels = self.stats.pixels + 1u64; x=x+1u32 }
                    y=y+1u32
                }
            }
            self.stats.drawn = self.stats.drawn + 1u32
        } else if(c.kind == DisplayCommandKind.RoundedRect || c.kind == DisplayCommandKind.Border) {
            var sx = c.transform.m[0]
            if(sx < 0.0f) { sx = 0.0f - sx }
            if(sx == 0.0f) { sx = 1.0f }
            var radius = c.radius * sx
            var ix0 = r.x as u32
            var iy0 = r.y as u32
            var ix1 = r.x2() as u32
            var iy1 = r.y2() as u32
            if(c.kind == DisplayCommandKind.RoundedRect && self.use_simd) {
                unsafe { ui_raster_rounded_rect(self.buffer.pixels.mutable_data(), self.buffer.width, self.buffer.height, self.buffer.stride, ix0, iy0, ix1, iy1, tr.x, tr.y, tr.w, tr.h, radius, c.color.r, c.color.g, c.color.b, c.color.a, c.opacity*self.opacity) }
                self.stats.pixels = self.stats.pixels + ((ix1 - ix0) as u64) * ((iy1 - iy0) as u64)
            } else {
                var y = iy0
                while(y < iy1) {
                    var x = ix0
                    while(x < ix1) {
                        var cov = raster_round_cov(x,y,tr,radius)
                        if(c.kind == DisplayCommandKind.Border) {
                            var inner = Rect.new(tr.x + c.width, tr.y + c.width, max32(0.0f,tr.w - 2.0f*c.width), max32(0.0f,tr.h - 2.0f*c.width))
                            var ic = raster_round_cov(x,y,inner,max32(0.0f,radius - c.width))
                            if(cov <= ic) { cov = 0u8 } else { cov = cov - ic }
                        }
                        raster_blend(self.buffer,x,y,c.color,cov,c.opacity*self.opacity)
                        self.stats.pixels = self.stats.pixels + 1u64
                        x=x+1u32
                    }
                    y=y+1u32
                }
            }
            self.stats.drawn = self.stats.drawn + 1u32
        } else if(c.kind == DisplayCommandKind.Line) {
            // P1.9 torture uses horizontal/vertical borders; draw an axis-aligned
            // thin capsule approximation, skip diagonal lines.
            self.stats.skipped = self.stats.skipped + 1u32
        }
    }
}

func raster_point_in(flat : &PathFlatten, px : float, py : float, even_odd : bool) : bool {
    unsafe {
    var winding:i32=0; var parity=0u32; var start:size_t=0u
    var ci:size_t=0u
    while(ci<flat.ends.size()) {
        var end=flat.ends.get_ptr(ci)[0] as size_t
        if(end>=flat.points.size()){return false}
        var i=start
        while(i<=end){var j=start;if(i!=end){j=i+1u};var p1=flat.points.get_ptr(i)[0];var p2=flat.points.get_ptr(j)[0]
            if((p1.y<=py&&p2.y>py)||(p2.y<=py&&p1.y>py)){var xint=p1.x+(py-p1.y)*(p2.x-p1.x)/(p2.y-p1.y);if(xint>px){if(even_odd){parity=parity^1u32}else{if(p2.y>p1.y){winding=winding+1i32}else{winding=winding-1i32}}}}
            i=i+1u}
        start=end+1u;ci=ci+1u
    }
    if(even_odd){return parity!=0u32}; return winding!=0i32
    }
}
func raster_round_dot(out : *mut PathFlatten, p : Point, radius : float) {
    unsafe {
    if(radius<=0.0f){return}
    var base=out.points.size();var k:u32=0u32
    while(k<=12u32){var a=(k as float)/12.0f*6.283185307179586f;out.points.push(Point.new(p.x+cos32(a)*radius,p.y+sin32(a)*radius));k=k+1u32}
    out.ends.push((base+12u) as u16)
    }
}
func raster_stroke_flat(flat : &PathFlatten, width : float, cap : u8, join : u8) : PathFlatten {
    unsafe {
    var out=PathFlatten{points:vector<Point>(),ends:vector<u32>(),bounds:flat.bounds,valid:true}
    if(width<=0.0f){return out}
    var start:size_t=0u;var ci:size_t=0u
    while(ci<flat.ends.size()){var end=flat.ends.get_ptr(ci)[0] as size_t;if(end>=flat.points.size()){break};if(end==start){start=end+1u;ci=ci+1u;continue}
        var i=start
        while(i<=end){var j=start;if(i<end){j=i+1u};var p1=flat.points.get_ptr(i)[0];var p2=flat.points.get_ptr(j)[0]
            var dx=p2.x-p1.x;var dy=p2.y-p1.y;var len=sqrt32(dx*dx+dy*dy)
            if(len>0.0001f){var ux=dx/len;var uy=dy/len;var nx=-uy*width*0.5f;var ny=ux*width*0.5f
                var q1=p1;var q2=p2
                if(cap==2u8){q1=Point.new(p1.x-ux*width*0.5f,p1.y-uy*width*0.5f);q2=Point.new(p2.x+ux*width*0.5f,p2.y+uy*width*0.5f)}
                var a=Point.new(q1.x+nx,q1.y+ny);var b=Point.new(q2.x+nx,q2.y+ny);var c=Point.new(q2.x-nx,q2.y-ny);var d=Point.new(q1.x-nx,q1.y-ny)
                var base=out.points.size();out.points.push(a);out.points.push(b);out.points.push(c);out.points.push(d);out.points.push(a);out.ends.push((base+4u) as u32)
                if(cap==1u8){raster_round_dot(&raw mut out,p1,width*0.5f);raster_round_dot(&raw mut out,p2,width*0.5f)}
                if(join==1u8 && i>start){raster_round_dot(&raw mut out,p1,width*0.5f)}}
            i=i+1u}
        start=end+1u;ci=ci+1u
    }
    return out
    }
}
public func raster_render(list : &DisplayList, buffer : *mut ColorBuffer) : RasterStats {
    var r = Rasterizer.new(buffer)
    return r.render(list)
}

public func raster_save_png(buf : &ColorBuffer, path : &path::Path) : Result<Unit, UiError> {
    var img = image::Image.new_rgba(buf.width as int, buf.height as int)
    if(img is Result.Err) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Io, "image allocation failed")) }
    var Ok(im) = img else return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Internal, "image allocation corrupt"))
    var dst = im.pixels_mut()
    var n = dst.size()
    if(buf.pixels.size() < n) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Internal, "raster buffer too small")) }
    var i : size_t = 0u
    unsafe { memcpy(dst.data() as *mut void, buf.pixels.data() as *mut void, n) }
    var saved = im.save(path)
    if(saved is Result.Err) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Io, "png save failed")) }
    return Result.Ok<Unit,UiError>(Unit{})
}

public func raster_buffer_bytes(buf : &ColorBuffer) : &[u8] { return buf.pixels.as_span() }
public func raster_pixel(buf : &ColorBuffer, x : u32, y : u32) : Color { return buf.pixel(x,y) }
public func raster_set_pixel(buf : *mut ColorBuffer, x : u32, y : u32, c : Color) {
    if(buf == null) { return }
    unsafe { buf.put(x,y,c.r,c.g,c.b,c.a) }
}
public func raster_clear(buf : *mut ColorBuffer) {
    if(buf == null) { return }
    unsafe { if(!buf.valid()) { return }; ui_raster_clear(buf.pixels.mutable_data(), buf.pixels.size()) }
}
public func raster_clear_cpu(buf : *mut ColorBuffer) {
    if(buf == null) { return }
    unsafe { if(!buf.valid()) { return }; buf.clear_cpu() }
}
public func raster_fill(buf : *mut ColorBuffer, c : Color) {
    if(buf == null) { return }
    unsafe {
        if(!buf.valid()) { return }
        ui_raster_fill(buf.pixels.mutable_data(), buf.width, buf.height, buf.stride, c.r, c.g, c.b, c.a)
    }
}
public func raster_fill_cpu(buf : *mut ColorBuffer, c : Color) {
    if(buf == null) { return }
    unsafe { var y=0u32; while(y<buf.height){var x=0u32; while(x<buf.width){buf.put(x,y,c.r,c.g,c.b,c.a); x=x+1u32}; y=y+1u32} }
}
public func raster_copy(dst : *mut ColorBuffer, src : &ColorBuffer, x : u32, y : u32, w : u32, h : u32, dx : u32, dy : u32) {
    if(dst == null) { return }
    unsafe {
        if(!dst.valid() || !src.valid()) { return }
        if(x + w > src.width || y + h > src.height || dx + w > dst.width || dy + h > dst.height) { return }
        ui_raster_copy(dst.pixels.mutable_data(), dst.width, dst.height, dst.stride,
            src.pixels.data(), src.width, src.height, src.stride, x, y, w, h, dx, dy)
    }
}
public func raster_copy_cpu(dst : *mut ColorBuffer, src : &ColorBuffer, x : u32, y : u32, w : u32, h : u32, dx : u32, dy : u32) {
    if(dst == null) { return }
    unsafe { dst.copy_rect(src,x,y,w,h,dx,dy) }
}

} // namespace ui_internal

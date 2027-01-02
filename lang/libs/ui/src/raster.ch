// P1.9 CPU rasterizer v1. Internal; no host/present/window. P1.10 wires output.
using std::Option;
using std::Result;
using std::Unit;
using std::vector;

// P9.7c: the CPU raster hot loops are Chemical in raster_ops.ch (P9.7b moved
// image blit/bilinear/gradient loops to image_ops.ch).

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
        // Match ColorBuffer.new's hard dimension cap so forged/overflowing
        // u32 geometry cannot wrap stride math and falsely validate.
        if(self.width > 16384u32 || self.height > 16384u32) { return false }
        var row_bytes = self.width as size_t * 4u
        if((self.stride as size_t) < row_bytes) { return false }
        var need = (self.height as size_t - 1u) * (self.stride as size_t) + row_bytes
        return self.pixels.size() >= need
    }
    public func clear(&mut self) {
        if(!self.valid()) { return }
        unsafe { ui_raster_clear(self.pixels.mutable_data(), self.pixels.size()) }
    }
    // Safe additive surface: fill the whole buffer with one color after
    // validating its geometry, without requiring a raw ColorBuffer pointer.
    public func fill(&mut self, c : Color) {
        if(!self.valid()) { return }
        unsafe { ui_raster_fill(self.pixels.mutable_data(), self.width, self.height, self.stride, c.r, c.g, c.b, c.a) }
    }
    func clear_cpu(&mut self) {
        var i : size_t = 0u
        while(i < self.pixels.size()) { unsafe { self.pixels.get_ptr(i)[0] = 0u8 }; i = i + 1u }
    }
    // P3.9: zero one device rectangle without touching the rest of the buffer.
    public func clear_rect(&mut self, x0 : u32, y0 : u32, x1 : u32, y1 : u32) {
        if(!self.valid()) { return }
        if(x0 >= x1 || y0 >= y1) { return }
        var cx1 = x1; if(cx1 > self.width) { cx1 = self.width }
        var cy1 = y1; if(cy1 > self.height) { cy1 = self.height }
        if(x0 >= cx1 || y0 >= cy1) { return }
        unsafe { ui_raster_clear_rect(self.pixels.mutable_data(), self.width, self.height, self.stride, x0, y0, cx1, cy1) }
    }
    // P3.9: move the overlap of a region by (dx,dy) in place (scroll blit).
    public func blit_offset(&mut self, region : Rect, dx : i32, dy : i32) {
        if(!self.valid()) { return }
        if(region.w <= 0.0f || region.h <= 0.0f) { return }
        var x0 = glyph_floor(max32(region.x, 0.0f)) as u32
        var y0 = glyph_floor(max32(region.y, 0.0f)) as u32
        var x1 = glyph_ceil(min32(region.x2(), self.width as float)) as u32
        var y1 = glyph_ceil(min32(region.y2(), self.height as float)) as u32
        if(x0 >= x1 || y0 >= y1) { return }
        unsafe { ui_raster_blit_offset(self.pixels.mutable_data(), self.width, self.height, self.stride, x0, y0, x1, y1, dx, dy) }
    }
    // Checked view form of present_convert: verifies the destination slice
    // covers the stride/height and then converts into it.
    public func present_convert_into(&self, dst : &mut [u8], dst_stride : u32, rects : &[Rect]) : u64 {
        if(!self.valid() || dst.size() == 0u || dst_stride < self.width * 4u32) { return 0u64 }
        var need = (self.height as size_t - 1u) * (dst_stride as size_t) + (self.width as size_t) * 4u
        if(dst.size() < need) { return 0u64 }
        return unsafe(self.present_convert(dst.data(), dst_stride, rects))
    }
    // P3.9: convert only the requested rects from RGBA8 to BGRA8 (Cairo).
    public unsafe func present_convert(&self, dst : *mut u8, dst_stride : u32, rects : &[Rect]) : u64 {
        if(!self.valid() || dst == null) { return 0u64 }
        var count : u64 = 0u64
        unsafe {
            var i : size_t = 0u
            while(i < rects.size()) {
                var r = rects.data()[i]
                i = i + 1u
                // Skip empty/NaN and wholly off-screen rects before converting;
                // casting a negative right/bottom edge to u32 would wrap and
                // turn an off-screen rect into a full-frame conversion.
                if(r.x != r.x || r.y != r.y || r.w != r.w || r.h != r.h) { continue }
                if(r.w <= 0.0f || r.h <= 0.0f) { continue }
                if(r.x2() <= 0.0f || r.y2() <= 0.0f) { continue }
                if(r.x >= self.width as float || r.y >= self.height as float) { continue }
                var x0 = glyph_floor(max32(r.x, 0.0f)) as u32
                var y0 = glyph_floor(max32(r.y, 0.0f)) as u32
                var x1 = glyph_ceil(min32(r.x2(), self.width as float)) as u32
                var y1 = glyph_ceil(min32(r.y2(), self.height as float)) as u32
                if(x0 < x1 && y0 < y1) {
                    count = count + ui_raster_to_bgra(dst, dst_stride, self.pixels.data(), self.width, self.height, self.stride, x0, y0, x1, y1)
                }
            }
        }
        return count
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
        if(self.stride == 0u32) { return Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 } }
        var row = (y as size_t) * (self.stride as size_t)
        if(row > self.pixels.size()) { return Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 } }
        var o = row + (x as size_t) * 4u
        if(o + 3u >= self.pixels.size()) { return Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 } }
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

// Exact area coverage of an axis-aligned rect against one pixel square. The
// zero-radius case must still respect the rect (see ui_round_cov).
func raster_box_cov(px : u32, py : u32, r : Rect) : u8 {
    if(!(r.w > 0.0f) || !(r.h > 0.0f)) { return 0u8 }
    var x = px as float
    var y = py as float
    var ox0 = r.x
    if(ox0 < x) { ox0 = x }
    var ox1 = r.x + r.w
    if(ox1 > x + 1.0f) { ox1 = x + 1.0f }
    var oy0 = r.y
    if(oy0 < y) { oy0 = y }
    var oy1 = r.y + r.h
    if(oy1 > y + 1.0f) { oy1 = y + 1.0f }
    if(ox1 <= ox0 || oy1 <= oy0) { return 0u8 }
    var cov = (ox1 - ox0) * (oy1 - oy0)
    if(cov >= 1.0f) { return 255u8 }
    return (cov * 255.0f) as u8
}

func raster_round_cov(px : u32, py : u32, r : Rect, radius : float) : u8 {
    var rad = radius
    if(rad > r.w * 0.5f) { rad = r.w * 0.5f }
    if(rad > r.h * 0.5f) { rad = r.h * 0.5f }
    if(rad <= 0.0f) { return raster_box_cov(px, py, r) }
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

// Clip rects are authored in layout/logical space. Apply the linear part of
// the command transform only (device scale / rotation), never the content
// translation, mirroring display_clip_xf. Paint commands were previously
// intersecting raw logical clips against device pixels, cutting off clipped
// content (scroll views, tables, cards) at half width on 2x hosts.
func raster_clip_xf(r : Rect, t : Transform2D) : Rect {
    var x0 = t.m[0] * r.x
    var y0 = t.m[3] * r.y
    var x1 = t.m[0] * r.x2()
    var y1 = t.m[3] * r.y2()
    if(t.m[1] != 0.0f || t.m[2] != 0.0f) {
        var lin = t; lin.m[4] = 0.0f; lin.m[5] = 0.0f
        var rr = display_transform_rect(lin, r)
        return rr
    }
    if(x1 < x0) { var tx = x0; x0 = x1; x1 = tx }
    if(y1 < y0) { var ty = y0; y0 = y1; y1 = ty }
    if(!finite32(x0) || !finite32(y0) || !finite32(x1) || !finite32(y1)) { return Rect.zero() }
    return Rect.from_ltrb(x0, y0, x1, y1)
}
func raster_command_clip(c : DisplayCommand, base : Rect) : Rect {
    if(!c.has_clip) { return base }
    return display_rect_intersect(base, raster_clip_xf(c.clip, c.transform), true)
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
    var layer_buffers : [8]*mut ColorBuffer
    var layer_saved : [8]*mut ColorBuffer
    var layer_alpha : [8]float
    var layer_saved_opacity : [8]float
    var layer_count : u8
    var clip_layer_buffers : vector<*mut ColorBuffer>
    var clip_layer_saved : vector<*mut ColorBuffer>
    var clip_layer_shapes : vector<Rect>
    var clip_layer_radii : vector<float>

    public unsafe func new(buffer_ : *mut ColorBuffer) : Rasterizer {
        return Rasterizer.make(buffer_, true)
    }
    public unsafe func new_with_atlas(buffer_ : *mut ColorBuffer, atlas_ : *mut GlyphAtlas) : Rasterizer {
        var r = Rasterizer.make(buffer_, true)
        r.atlas = atlas_
        return r
    }
    public unsafe func new_with_cache(buffer_ : *mut ColorBuffer, cache_ : *mut MaskCache) : Rasterizer {
        var r = Rasterizer.make(buffer_, true)
        r.mask_cache = cache_
        return r
    }
    public unsafe func new_with_atlas_cache(buffer_ : *mut ColorBuffer, atlas_ : *mut GlyphAtlas, cache_ : *mut MaskCache) : Rasterizer {
        var r = Rasterizer.make(buffer_, true)
        r.atlas = atlas_
        r.mask_cache = cache_
        return r
    }
    // Test/non-x86 escape hatch: same command path, scalar Chemical pixels.
    public unsafe func new_scalar(buffer_ : *mut ColorBuffer) : Rasterizer {
        return Rasterizer.make(buffer_, false)
    }
    func make(buffer_ : *mut ColorBuffer, simd : bool) : Rasterizer {
        var c = Rect.new(0.0f,0.0f,0.0f,0.0f)
        if(buffer_ != null) { unsafe { c = Rect.new(0.0f,0.0f,buffer_.width as float, buffer_.height as float) } }
        return Rasterizer { buffer : buffer_, stats : RasterStats { commands:0u32, drawn:0u32, skipped:0u32, clipped:0u32, pixels:0u64 }, clip:c, has_clip:true, opacity:1.0f, opacity_stack : zeroed<[16]float>(), opacity_count:0u8, use_simd : simd, image_simd : simd, atlas : null, mask_cache : null,
            layer_buffers : zeroed<[8]*mut ColorBuffer>(), layer_saved : zeroed<[8]*mut ColorBuffer>(),
            layer_alpha : zeroed<[8]float>(), layer_saved_opacity : zeroed<[8]float>(), layer_count : 0u8,
            clip_layer_buffers : vector<*mut ColorBuffer>(), clip_layer_saved : vector<*mut ColorBuffer>(),
            clip_layer_shapes : vector<Rect>(), clip_layer_radii : vector<float>() }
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
                if(c.kind == DisplayCommandKind.LayerPush){ self.push_layer(c) }
                else if(c.kind == DisplayCommandKind.LayerPop){ self.pop_layer() }
                else { self.draw_command(list, c) }
                i = i + 1u
            }
        }
        return self.stats
    }

    // P3.9: repaint only damaged tiles. Each tile is cleared to transparent and
    // then every command is replayed with the tile as an absolute device clip.
    // Adjacent tiles share the same per-pixel coverage geometry (see
    // render_tile), so a shape crossing a 64x64 boundary has no seam and is not
    // double-blended. `damage` rects may overlap; overlap is repainted, never
    // wrongly skipped.
    public func render_damage(&mut self, list : &DisplayList, damage : &[Rect], tile_size : u32) : RasterStats {
        var total = RasterStats { commands : 0u32, drawn : 0u32, skipped : 0u32, clipped : 0u32, pixels : 0u64 }
        if(self.buffer == null) { self.stats = total; return total }
        unsafe {
            if(!self.buffer.valid()) { self.stats = total; return total }
            var _ts = tile_size
            var bw = self.buffer.width
            var bh = self.buffer.height
            // Replay the command list once for the union of the damage rects
            // instead of once per 64x64 tile (and per fragmented rect). Tiling
            // replayed every command, path flatten, gradient and mask lookup
            // for every tile, so a normal partial redraw of a command-heavy
            // canvas could cost seconds and starve the event loop. The union
            // box is cleared and fully re-rendered, which is pixel-equivalent
            // to a full render inside that box.
            var x0 = bw; var y0 = bh; var x1 = 0u32; var y1 = 0u32
            var i : size_t = 0u
            var have = false
            while(i < damage.size()) {
                var r = damage.data()[i]
                var rx0 = glyph_floor(max32(r.x, 0.0f)) as u32
                var ry0 = glyph_floor(max32(r.y, 0.0f)) as u32
                var rx1 = glyph_ceil(min32(r.x2(), bw as float)) as u32
                var ry1 = glyph_ceil(min32(r.y2(), bh as float)) as u32
                if(rx0 < rx1 && ry0 < ry1) {
                    if(rx0 < x0) { x0 = rx0 }
                    if(ry0 < y0) { y0 = ry0 }
                    if(rx1 > x1) { x1 = rx1 }
                    if(ry1 > y1) { y1 = ry1 }
                    have = true
                }
                i = i + 1u
            }
            if(have) {
                if(x0 >= bw) { x0 = bw - 1u32 }
                if(y0 >= bh) { y0 = bh - 1u32 }
                if(x1 > bw) { x1 = bw }
                if(y1 > bh) { y1 = bh }
                if(x0 < x1 && y0 < y1) {
                    self.buffer.clear_rect(x0, y0, x1, y1)
                    var s = self.render_tile(list, Rect.new(x0 as float, y0 as float, (x1 - x0) as float, (y1 - y0) as float), false)
                    total.commands = s.commands
                    total.drawn = s.drawn
                    total.skipped = s.skipped
                    total.clipped = s.clipped
                    total.pixels = s.pixels
                }
            }
        }
        self.stats = total
        return total
    }

    func push_layer(&mut self, c : DisplayCommand) {
        unsafe {
        if(self.layer_count>=8u8 || self.buffer==null) { self.opacity=self.opacity*display_clamp_opacity(c.opacity); return }
        var w=self.buffer.width;var h=self.buffer.height
        if((w as u64)*(h as u64)>16777216u64) { self.opacity=self.opacity*display_clamp_opacity(c.opacity); return }
        var p=malloc(sizeof(ColorBuffer)) as *mut ColorBuffer
        if(p==null) { self.opacity=self.opacity*display_clamp_opacity(c.opacity); return }
        memset(p as *mut void,0u,sizeof(ColorBuffer))
        p.width=w;p.height=h;p.stride=w*4u32;p.pixels=vector<u8>();p.pixels.resize((w as size_t)*(h as size_t)*4u)
        if(p.pixels.size()==0u32) { dealloc p; self.opacity=self.opacity*display_clamp_opacity(c.opacity); return }
        p.clear()
        var i=self.layer_count as size_t
        self.layer_buffers[i]=p; self.layer_saved[i]=self.buffer
        self.layer_alpha[i]=display_clamp_opacity(c.opacity); self.layer_saved_opacity[i]=self.opacity
        self.layer_count=self.layer_count+1u8; self.buffer=p; self.opacity=1.0f
        }
    }
    func pop_layer(&mut self) {
        unsafe {
        if(self.layer_count==0u8){return}
        self.layer_count=self.layer_count-1u8
        var i=self.layer_count as size_t
        var p=self.layer_buffers[i]
        if(p==null){self.opacity=self.layer_saved_opacity[i];return}
        var old=self.layer_saved[i];var alpha=self.layer_alpha[i]
        self.buffer=old;self.opacity=self.layer_saved_opacity[i]
        var clip=self.clip
        var x0=glyph_floor(max32(clip.x,0.0f)) as u32;var y0=glyph_floor(max32(clip.y,0.0f)) as u32
        var x1=glyph_ceil(min32(clip.x2(),old.width as float)) as u32;var y1=glyph_ceil(min32(clip.y2(),old.height as float)) as u32
        var y=y0
        while(y<y1){var x=x0;while(x<x1){var src=p.pixel(x,y);if(src.a>0u8){var straight=src.unpremultiply();raster_blend(old,x,y,straight,255u8,alpha)};x=x+1u32};y=y+1u32}
        p.pixels.release();dealloc p;self.layer_buffers[i]=null;self.layer_saved[i]=null
        }
    }
    func push_inactive_clip_layer(&mut self) {
        self.clip_layer_buffers.push(null)
        self.clip_layer_saved.push(null)
        self.clip_layer_shapes.push(Rect.zero())
        self.clip_layer_radii.push(0.0f)
    }

    // A rounded clip is an alpha coverage boundary, not merely a scissor.
    // Render the balanced ClipPush/ClipPop subtree into an offscreen layer and
    // composite that layer back through the analytic rounded-rect coverage.
    // Radius-zero clips keep the old direct scissor path and allocate nothing.
    func push_clip_layer(&mut self, c : DisplayCommand) {
        if(c.radius <= 0.0f) { return }
        if(self.buffer == null) { self.push_inactive_clip_layer(); return }
        var xf = raster_rect_xf(c.rect, c.transform)
        if(xf is Option.None || absf32(c.transform.m[1]) > 0.0001f || absf32(c.transform.m[2]) > 0.0001f) {
            self.push_inactive_clip_layer()
            return
        }
        var Some(shape) = xf else return
        var sx = absf32(c.transform.m[0])
        if(sx < 0.0001f) { sx = absf32(c.transform.m[3]) }
        if(sx < 0.0001f) { sx = 1.0f }
        var radius = c.radius * sx
        if(!shape.is_finite() || shape.w <= 0.0f || shape.h <= 0.0f || radius <= 0.0f) {
            self.push_inactive_clip_layer()
            return
        }
        var w = 0u32
        var h = 0u32
        unsafe { w = self.buffer.width; h = self.buffer.height }
        if((w as u64) * (h as u64) > 16777216u64) { self.push_inactive_clip_layer(); return }
        unsafe {
            var p = malloc(sizeof(ColorBuffer)) as *mut ColorBuffer
            if(p == null) { self.push_inactive_clip_layer(); return }
            memset(p as *mut void, 0u, sizeof(ColorBuffer))
            p.width = w; p.height = h; p.stride = w * 4u32
            p.pixels = vector<u8>(); p.pixels.resize((w as size_t) * (h as size_t) * 4u)
            if(p.pixels.size() == 0u32) { dealloc p; self.push_inactive_clip_layer(); return }
            p.clear()
            self.clip_layer_buffers.push(p)
            self.clip_layer_saved.push(self.buffer)
            self.clip_layer_shapes.push(shape)
            self.clip_layer_radii.push(radius)
            self.buffer = p
        }
    }

    func pop_clip_layer(&mut self, c : DisplayCommand) {
        if(c.radius <= 0.0f || self.clip_layer_radii.size() == 0u) { return }
        var i = self.clip_layer_radii.size() - 1u
        unsafe {
            var layer = self.clip_layer_buffers.get_ptr(i)[0]
            var saved = self.clip_layer_saved.get_ptr(i)[0]
            var shape = self.clip_layer_shapes.get_ptr(i)[0]
            var radius = self.clip_layer_radii.get_ptr(i)[0]
            self.clip_layer_buffers.erase(i)
            self.clip_layer_saved.erase(i)
            self.clip_layer_shapes.erase(i)
            self.clip_layer_radii.erase(i)
            if(layer == null || saved == null) { return }
            self.buffer = saved
            var clip = self.clip
            var x0i = glyph_floor(max32(max32(clip.x, shape.x), 0.0f))
            var y0i = glyph_floor(max32(max32(clip.y, shape.y), 0.0f))
            var x1i = glyph_ceil(min32(min32(clip.x2(), shape.x2()), saved.width as float))
            var y1i = glyph_ceil(min32(min32(clip.y2(), shape.y2()), saved.height as float))
            if(x1i <= x0i || y1i <= y0i) { layer.pixels.release(); dealloc layer; return }
            var x0 = x0i as u32; var y0 = y0i as u32
            var x1 = x1i as u32; var y1 = y1i as u32
            var y = y0
            while(y < y1) {
                var x = x0
                while(x < x1) {
                    var src = layer.pixel(x, y)
                    if(src.a > 0u8) {
                        var cov = raster_round_cov(x, y, shape, radius)
                        if(cov > 0u8) {
                            var straight = src.unpremultiply()
                            raster_blend(saved, x, y, straight, cov, 1.0f)
                        }
                    }
                    x = x + 1u32
                }
                y = y + 1u32
            }
            layer.pixels.release()
            dealloc layer
        }
    }

    func draw_text_xform(&mut self, list : &DisplayList, c : DisplayCommand) : bool {
        if(self.atlas == null){return false}
        unsafe {
        var clip=self.clip
        if(c.has_clip){clip=display_rect_intersect(clip,c.clip,true)}
        var end=c.glyph_start+c.glyph_count
        if(end>list.glyphs.size() as u32){end=list.glyphs.size() as u32}
        var i=c.glyph_start
        while(i<end){
            var q=list.glyphs.get_ptr(i as size_t)
            var w=q.entry.width as float;var h=q.entry.height as float
            var p0=c.transform.transform_point(Point.new(q.x,q.y));var p1=c.transform.transform_point(Point.new(q.x+w,q.y));var p2=c.transform.transform_point(Point.new(q.x,q.y+h));var p3=c.transform.transform_point(Point.new(q.x+w,q.y+h))
            var minx=min32(min32(p0.x,p1.x),min32(p2.x,p3.x));var maxx=max32(max32(p0.x,p1.x),max32(p2.x,p3.x));var miny=min32(min32(p0.y,p1.y),min32(p2.y,p3.y));var maxy=max32(max32(p0.y,p1.y),max32(p2.y,p3.y))
            var x0=glyph_floor(max32(minx,clip.x)) as u32;var y0=glyph_floor(max32(miny,clip.y)) as u32;var x1=glyph_ceil(min32(maxx,clip.x2())) as u32;var y1=glyph_ceil(min32(maxy,clip.y2())) as u32
            if(x0<x1 && y0<y1 && q.entry.page<self.atlas.pages.size()){
                var page=self.atlas.pages.get_ptr(q.entry.page as size_t)
                var y=y0
                while(y<y1){var x=x0
                    while(x<x1){var lp=self.inverse_point(c.transform,x as float+0.5f,y as float+0.5f)
                        if(lp.x>=q.x && lp.x<q.x+w && lp.y>=q.y && lp.y<q.y+h){
                            var u=((lp.x-q.x)/w*q.entry.width as float) as u32;var v=((lp.y-q.y)/h*q.entry.height as float) as u32
                            if(u<q.entry.width && v<q.entry.height){var idx=(q.entry.y+v)*(self.atlas.page_size as u32)+q.entry.x+u;if(idx<page.pixels.size() as u32){var a=page.pixels.get_ptr(idx as size_t)[0];if(a>0u8){raster_blend(self.buffer,x,y,q.color,a,q.opacity*self.opacity);self.stats.pixels=self.stats.pixels+1u64}}}
                        }
                        x=x+1u32};y=y+1u32}
            }
            i=i+1u32
        }
        return true
        }
    }
    func draw_text(&mut self, list : &DisplayList, c : DisplayCommand) : bool {
        if(c.text_transformed){ return self.draw_text_xform(list,c) }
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
                // P10.2: snap the visible glyph region to whole destination
                // pixels. Truncating fractional clip spans to u32 dropped an
                // entire glyph row when a damage tile cut through its top row
                // (full renders kept it, partial tile renders lost it).
                var gxi = glyph_floor(gx0); var gyi = glyph_floor(gy0)
                var ix0 = glyph_floor(max32(gx0, clip.x)); var iy0 = glyph_floor(max32(gy0, clip.y))
                var ix1 = glyph_ceil(min32(gx1, clip.x2())); var iy1 = glyph_ceil(min32(gy1, clip.y2()))
                if(ix1 > ix0 && iy1 > iy0) {
                    var sx = (ix0 - gxi) as u32; var sy = (iy0 - gyi) as u32
                    var sw = (ix1 - ix0) as u32; var sh = (iy1 - iy0) as u32
                    var ew = q.entry.width as u32; var eh = q.entry.height as u32
                    if(sx < ew && sy < eh) {
                        if(sx + sw > ew) { sw = ew - sx }
                        if(sy + sh > eh) { sh = eh - sy }
                        if(sw > 0u32 && sh > 0u32) {
                            glyph_atlas_blit_region(self.atlas, &q.entry, sx, sy, sw, sh,
                                ix0 as i32, iy0 as i32, self.buffer, q.color, q.opacity * self.opacity)
                            self.stats.pixels = self.stats.pixels + (sw as u64) * (sh as u64)
                        }
                    }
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
        // Use the table-driven clipped blit for partial clips too. The
        // scalar div255 path was only taken for full-surface draw and made
        // large clipped shadow masks (e.g. scrolled sheets) very slow.
        ui_raster_blend_alpha_mask(self.buffer.pixels.mutable_data(),self.buffer.width,self.buffer.height,self.buffer.stride,
            e.alpha.data(),e.width,e.height,(xa-x0) as u32,(ya-y0) as u32,(xb-xa) as u32,(yb-ya) as u32,
            xa,ya,color.r,color.g,color.b,color.a,opacity)
        }
    }
    func icon_mask_key(&self, c : DisplayCommand, width : u32, height : u32, sx : float, sy : float) : u64 {
        var hh : u64 = mask_key(width,height,f32_bits(absf32(c.width)),c.stroke_cap,c.stroke_join, ((c.icon.index() as u64) << 32u64) | 0x49434f4eu64)
        hh = mask_mix(hh, f32_bits(sx)); hh = mask_mix(hh, f32_bits(sy))
        return hh
    }
    // Icons are stroke geometry. Open contours (chevrons, checks) must be
    // stroked with round joins/caps (and a default width if the command has
    // none), never implicitly closed and filled; closed glyphs keep the
    // caller's paint exactly as before.
    func icon_paint(&self, c : DisplayCommand, flat : &PathFlatten) : DisplayCommand {
        var out=c
        if(!raster_flat_closed(flat)) {
            if(out.width<=0.0f){out.width=ICON_STROKE_WIDTH}
            if(out.width>0.0f){out.stroke_cap=StrokeCap.Round as u8;out.stroke_join=StrokeJoin.Round as u8}
        }
        return out
    }
    func path_raw_mask_key(path : *mut Path, c : DisplayCommand, even : bool) : u64 {
        unsafe {
        var h:u64=1469598103934665603u64
        h=mask_mix(h,f32_bits(c.width) as u64);h=mask_mix(h,c.stroke_cap as u64);h=mask_mix(h,c.stroke_join as u64)
        var ev : u64 = 0u64; if(even){ev=1u64}; h=mask_mix(h,ev)
        h=mask_mix(h,f32_bits(c.transform.m[0]) as u64);h=mask_mix(h,f32_bits(c.transform.m[1]) as u64)
        h=mask_mix(h,f32_bits(c.transform.m[2]) as u64);h=mask_mix(h,f32_bits(c.transform.m[3]) as u64)
        h=mask_mix(h,f32_bits(c.transform.m[4]) as u64);h=mask_mix(h,f32_bits(c.transform.m[5]) as u64)
        if(path!=null){
            var i:size_t=0u
            while(i<path.commands.size()){
                var cmd=path.commands.get_ptr(i)[0]
                var tag:u64=0u64
                switch(cmd) {
                    MoveTo(p)=>{tag=1u64;h=mask_mix(h,f32_bits(p.x) as u64);h=mask_mix(h,f32_bits(p.y) as u64)}
                    MoveBy(p)=>{tag=2u64;h=mask_mix(h,f32_bits(p.x) as u64);h=mask_mix(h,f32_bits(p.y) as u64)}
                    LineTo(p)=>{tag=3u64;h=mask_mix(h,f32_bits(p.x) as u64);h=mask_mix(h,f32_bits(p.y) as u64)}
                    LineBy(p)=>{tag=4u64;h=mask_mix(h,f32_bits(p.x) as u64);h=mask_mix(h,f32_bits(p.y) as u64)}
                    HorizontalTo(x)=>{tag=5u64;h=mask_mix(h,f32_bits(x) as u64)}
                    HorizontalBy(x)=>{tag=6u64;h=mask_mix(h,f32_bits(x) as u64)}
                    VerticalTo(y)=>{tag=7u64;h=mask_mix(h,f32_bits(y) as u64)}
                    VerticalBy(y)=>{tag=8u64;h=mask_mix(h,f32_bits(y) as u64)}
                    QuadTo(a,b)=>{tag=9u64;h=mask_mix(h,f32_bits(a.x) as u64);h=mask_mix(h,f32_bits(a.y) as u64);h=mask_mix(h,f32_bits(b.x) as u64);h=mask_mix(h,f32_bits(b.y) as u64)}
                    QuadBy(a,b)=>{tag=10u64;h=mask_mix(h,f32_bits(a.x) as u64);h=mask_mix(h,f32_bits(a.y) as u64);h=mask_mix(h,f32_bits(b.x) as u64);h=mask_mix(h,f32_bits(b.y) as u64)}
                    CubicTo(a,b,d)=>{tag=11u64;h=mask_mix(h,f32_bits(a.x) as u64);h=mask_mix(h,f32_bits(a.y) as u64);h=mask_mix(h,f32_bits(b.x) as u64);h=mask_mix(h,f32_bits(b.y) as u64);h=mask_mix(h,f32_bits(d.x) as u64);h=mask_mix(h,f32_bits(d.y) as u64)}
                    CubicBy(a,b,d)=>{tag=12u64;h=mask_mix(h,f32_bits(a.x) as u64);h=mask_mix(h,f32_bits(a.y) as u64);h=mask_mix(h,f32_bits(b.x) as u64);h=mask_mix(h,f32_bits(b.y) as u64);h=mask_mix(h,f32_bits(d.x) as u64);h=mask_mix(h,f32_bits(d.y) as u64)}
                    SmoothQuadTo(p)=>{tag=13u64;h=mask_mix(h,f32_bits(p.x) as u64);h=mask_mix(h,f32_bits(p.y) as u64)}
                    SmoothQuadBy(p)=>{tag=14u64;h=mask_mix(h,f32_bits(p.x) as u64);h=mask_mix(h,f32_bits(p.y) as u64)}
                    SmoothCubicTo(a,b)=>{tag=15u64;h=mask_mix(h,f32_bits(a.x) as u64);h=mask_mix(h,f32_bits(a.y) as u64);h=mask_mix(h,f32_bits(b.x) as u64);h=mask_mix(h,f32_bits(b.y) as u64)}
                    SmoothCubicBy(a,b)=>{tag=16u64;h=mask_mix(h,f32_bits(a.x) as u64);h=mask_mix(h,f32_bits(a.y) as u64);h=mask_mix(h,f32_bits(b.x) as u64);h=mask_mix(h,f32_bits(b.y) as u64)}
                    ArcTo(rx,ry,rot,large,sweep,p)=>{tag=17u64;h=mask_mix(h,f32_bits(rx) as u64);h=mask_mix(h,f32_bits(ry) as u64);h=mask_mix(h,f32_bits(rot) as u64);var lf:u64=0u64;if(large){lf=1u64};var sf:u64=0u64;if(sweep){sf=1u64};h=mask_mix(h,lf);h=mask_mix(h,sf);h=mask_mix(h,f32_bits(p.x) as u64);h=mask_mix(h,f32_bits(p.y) as u64)}
                    ArcBy(rx,ry,rot,large,sweep,p)=>{tag=18u64;h=mask_mix(h,f32_bits(rx) as u64);h=mask_mix(h,f32_bits(ry) as u64);h=mask_mix(h,f32_bits(rot) as u64);var lf2:u64=0u64;if(large){lf2=1u64};var sf2:u64=0u64;if(sweep){sf2=1u64};h=mask_mix(h,lf2);h=mask_mix(h,sf2);h=mask_mix(h,f32_bits(p.x) as u64);h=mask_mix(h,f32_bits(p.y) as u64)}
                    Close()=>{tag=19u64}
                }
                h=mask_mix(h,tag)
                i=i+1u
            }
        }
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
    func inverse_point(&self, tr : Transform2D, x : float, y : float) : Point {
        var det=tr.m[0]*tr.m[3]-tr.m[1]*tr.m[2]
        if(absf32(det)<0.000001f){return Point.new(0.0f,0.0f)}
        var dx=x-tr.m[4];var dy=y-tr.m[5]
        return Point.new((tr.m[3]*dx-tr.m[2]*dy)/det,(-tr.m[1]*dx+tr.m[0]*dy)/det)
    }
    func round_contains(p : Point, r : Rect, radius : float) : bool {
        var rad=radius;if(rad<0.0f){rad=0.0f};var lim=min32(r.w,r.h)*0.5f;if(rad>lim){rad=lim}
        var cx=r.x+r.w*0.5f;var cy=r.y+r.h*0.5f;var hx=r.w*0.5f;var hy=r.h*0.5f
        var qx=absf32(p.x-cx)-(hx-rad);var qy=absf32(p.y-cy)-(hy-rad)
        var outside=sqrt32(max32(qx,0.0f)*max32(qx,0.0f)+max32(qy,0.0f)*max32(qy,0.0f))
        var inside=min32(max32(qx,qy),0.0f)
        return outside+inside-rad<=0.0f
    }
    func gradient_stops_color(stops : &vector<GradientStop>, t : float) : Color {
        unsafe {
        if(stops.size()==0u){return Color.rgba(0u8,0u8,0u8,0u8)}
        var prev=stops.get_ptr(0)[0].color;var prev_off=min32(max32(stops.get_ptr(0)[0].offset,0.0f),1.0f)
        if(stops.size()==1u || t<=prev_off){return prev}
        var i:size_t=1u
        while(i<stops.size()){
            var st=stops.get_ptr(i)[0];var off=min32(max32(st.offset,0.0f),1.0f)
            if(t<=off){var span=off-prev_off;var u=0.0f;if(span>0.000001f){u=(t-prev_off)/span};var pa=prev.premultiply();var pb=st.color.premultiply();var out=Color.rgba(mix_u8(pa.r,pb.r,u),mix_u8(pa.g,pb.g,u),mix_u8(pa.b,pb.b,u),mix_u8(pa.a,pb.a,u));return out.unpremultiply()}
            prev=st.color;prev_off=off;i=i+1u
        }
        return prev
        }
    }
    func gradient_color(&self, g : &Gradient, p : Point) : Color {
        var t=0.0f
        switch(g) {
            Linear(a,b,ss)=>{var dx=b.x-a.x;var dy=b.y-a.y;var dd=dx*dx+dy*dy;if(dd>0.000001f){t=((p.x-a.x)*dx+(p.y-a.y)*dy)/dd};if(t<0.0f){t=0.0f};if(t>1.0f){t=1.0f};return self.gradient_stops_color(&ss,t)}
            Radial(center,radius,ss)=>{if(radius>0.000001f){t=sqrt32((p.x-center.x)*(p.x-center.x)+(p.y-center.y)*(p.y-center.y))/radius};if(t<0.0f){t=0.0f};if(t>1.0f){t=1.0f};return self.gradient_stops_color(&ss,t)}
        }
        return Color.rgba(0u8,0u8,0u8,0u8)
    }
    func try_gradient_fast(&mut self, mode : u32, gax : float, gay : float, gbx : float, gby : float, rrad : float,
                           stops : &vector<GradientStop>, tr : Transform2D,
                           x0 : u32, y0 : u32, x1 : u32, y1 : u32, opacity : float,
                           rct : Rect, rcorn : float) : bool {
        unsafe {
        var n = stops.size()
        if(n == 0u32 || n > 8u32) { return false }
        var goffs : [8]float = zeroed<[8]float>()
        var gcols : [32]u8 = zeroed<[32]u8>()
        var i : u32 = 0u32
        while(i < n) {
            var st = stops.get_ptr(i as size_t)[0]
            goffs[i as size_t] = st.offset
            var cc = st.color
            gcols[(i as size_t) * 4u] = cc.r
            gcols[(i as size_t) * 4u + 1u] = cc.g
            gcols[(i as size_t) * 4u + 2u] = cc.b
            gcols[(i as size_t) * 4u + 3u] = cc.a
            i = i + 1u32
        }
        var cnt = ui_gradient_rect_fast(self.buffer.pixels.mutable_data(), self.buffer.width, self.buffer.height, self.buffer.stride,
            x0, y0, x1, y1, mode, tr.m[0], tr.m[3], tr.m[4], tr.m[5],
            gax, gay, gbx, gby, rrad, rct.x, rct.y, rct.w, rct.h, rcorn,
            &raw mut goffs[0], &raw mut gcols[0], n, opacity)
        if(cnt >= 0i32) {
            self.stats.pixels = self.stats.pixels + (cnt as u64)
            return true
        }
        return false
        }
    }
    func draw_gradient(&mut self, list : &DisplayList, c : DisplayCommand) : bool {
        unsafe {
        if(c.gradient_index>=list.gradients.size()){return false}
        var gptr=list.gradients.get_ptr(c.gradient_index as size_t)
        var tr=c.transform;var det=tr.m[0]*tr.m[3]-tr.m[1]*tr.m[2];if(absf32(det)<0.000001f){return false}
        var minx=0.0f;var miny=0.0f;var maxx=0.0f;var maxy=0.0f;var has_path=false
        if(c.has_path_gradient && c.path_index<list.paths.size()){
            var pth=list.paths.get_ptr(c.path_index as size_t)
            var flat=path_flatten(unsafe(&*pth));if(!flat.valid){return false}
            var i:size_t=0u;has_path=true
            while(i<flat.points.size()){var p=tr.transform_point(flat.points.get_ptr(i)[0]);if(i==0u){minx=p.x;maxx=p.x;miny=p.y;maxy=p.y}else{if(p.x<minx){minx=p.x};if(p.x>maxx){maxx=p.x};if(p.y<miny){miny=p.y};if(p.y>maxy){maxy=p.y}};i=i+1u}
        } else {
            var p0=tr.transform_point(Point.new(c.rect.x,c.rect.y));var p1=tr.transform_point(Point.new(c.rect.x2(),c.rect.y));var p2=tr.transform_point(Point.new(c.rect.x,c.rect.y2()));var p3=tr.transform_point(Point.new(c.rect.x2(),c.rect.y2()))
            minx=min32(min32(p0.x,p1.x),min32(p2.x,p3.x));maxx=max32(max32(p0.x,p1.x),max32(p2.x,p3.x));miny=min32(min32(p0.y,p1.y),min32(p2.y,p3.y));maxy=max32(max32(p0.y,p1.y),max32(p2.y,p3.y))
        }
        var clip=raster_command_clip(c,self.clip)
        var x0=glyph_floor(max32(minx,clip.x)) as u32;var y0=glyph_floor(max32(miny,clip.y)) as u32;var x1=glyph_ceil(min32(maxx,clip.x2())) as u32;var y1=glyph_ceil(min32(maxy,clip.y2())) as u32
        if(x0>=x1||y0>=y1){return true}
        var axis_aligned = tr.m[1]==0.0f && tr.m[2]==0.0f && tr.m[0]>0.000001f && tr.m[3]>0.000001f
        var uniform_scale = absf32(tr.m[0]-tr.m[3])<=0.0001f
        if(!has_path && axis_aligned && (c.radius<=0.0f || uniform_scale)) {
            var opac = c.opacity * self.opacity
            switch(gptr) {
                Linear(a,b,ss)=>{
                    if(self.try_gradient_fast(0u32, a.x, a.y, b.x, b.y, 0.0f, &ss, tr, x0, y0, x1, y1, opac, c.rect, c.radius)) { return true }
                }
                Radial(center,radius,ss)=>{
                    if(self.try_gradient_fast(1u32, center.x, center.y, 0.0f, 0.0f, radius, &ss, tr, x0, y0, x1, y1, opac, c.rect, c.radius)) { return true }
                }
            }
        }
        var identity=tr.m[0]==1.0f&&tr.m[1]==0.0f&&tr.m[2]==0.0f&&tr.m[3]==1.0f&&tr.m[4]==0.0f&&tr.m[5]==0.0f
        if(!has_path && c.radius<=0.0f && identity){
            switch(gptr) { Linear(a,b,ss)=>{ if(ss.size()==2u){var q0=ss.get_ptr(0)[0].color;var q1=ss.get_ptr(1)[0].color;if(q0.a==255u8&&q1.a==255u8){var cnt=unsafe(ui_gradient_linear2(self.buffer.pixels.mutable_data(),self.buffer.width,self.buffer.height,self.buffer.stride,x0,y0,x1,y1,a.x,a.y,b.x,b.y,q0.r,q0.g,q0.b,q1.r,q1.g,q1.b,c.opacity*self.opacity));if(cnt>0i32){self.stats.pixels=self.stats.pixels+cnt as u64;return true}} } } Radial(_,_,_)=>{} }
        }
        var flatpath=PathFlatten{points:vector<Point>(),ends:vector<u32>(),bounds:Rect.zero(),valid:false}
        var even=false
        if(has_path){var pth=list.paths.get_ptr(c.path_index as size_t);flatpath=path_flatten(unsafe(&*pth));even=pth.fill_rule==1u8}
        var y=y0
        while(y<y1){var x=x0
            while(x<x1){
                var cov=16u32
                var simple=(!has_path && c.radius<=0.0f)
                if(!simple){cov=0u32;var sy:u32=0u32
                    while(sy<4u32){var sx:u32=0u32
                        while(sx<4u32){var px=x as float+(sx as float+0.5f)/4.0f;var py=y as float+(sy as float+0.5f)/4.0f;var lp=self.inverse_point(tr,px,py);var inside=false
                            if(has_path){inside=raster_point_in(&flatpath,lp.x,lp.y,even)}else if(c.radius>0.0f){inside=self.round_contains(lp,c.rect,c.radius)}else{inside=(lp.x>=c.rect.x&&lp.x<c.rect.x2()&&lp.y>=c.rect.y&&lp.y<c.rect.y2())}
                            if(inside){cov=cov+1u32};sx=sx+1u32};sy=sy+1u32}
                }
                if(cov>0u32){var lp=self.inverse_point(tr,x as float+0.5f,y as float+0.5f);var col=self.gradient_color(unsafe(&*gptr),lp);raster_blend(self.buffer,x,y,col,((cov*255u32)/16u32) as u8,c.opacity*self.opacity);self.stats.pixels=self.stats.pixels+1u64}
                x=x+1u32};y=y+1u32}
        return true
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

    func rect_sdf(&self, p : Point, r : Rect, radius : float) : float {
        var rad = radius
        if(rad < 0.0f) { rad = 0.0f }
        var lim = min32(r.w, r.h) * 0.5f
        if(rad > lim) { rad = lim }
        var cx = r.x + r.w * 0.5f
        var cy = r.y + r.h * 0.5f
        var hx = r.w * 0.5f
        var hy = r.h * 0.5f
        var qx = absf32(p.x - cx) - (hx - rad)
        var qy = absf32(p.y - cy) - (hy - rad)
        var ox = max32(qx, 0.0f)
        var oy = max32(qy, 0.0f)
        var outside = sqrt32(ox * ox + oy * oy)
        var inside = min32(max32(qx, qy), 0.0f)
        return outside + inside - rad
    }
    func draw_rect_xform(&mut self, c : DisplayCommand) : bool {
        unsafe {
        var tr=c.transform;var det=tr.m[0]*tr.m[3]-tr.m[1]*tr.m[2];if(absf32(det)<0.000001f){return false}
        var p0=tr.transform_point(Point.new(c.rect.x,c.rect.y));var p1=tr.transform_point(Point.new(c.rect.x2(),c.rect.y));var p2=tr.transform_point(Point.new(c.rect.x,c.rect.y2()));var p3=tr.transform_point(Point.new(c.rect.x2(),c.rect.y2()))
        var minx=min32(min32(p0.x,p1.x),min32(p2.x,p3.x));var maxx=max32(max32(p0.x,p1.x),max32(p2.x,p3.x));var miny=min32(min32(p0.y,p1.y),min32(p2.y,p3.y));var maxy=max32(max32(p0.y,p1.y),max32(p2.y,p3.y))
        var clip=raster_command_clip(c,self.clip)
        var x0=glyph_floor(max32(minx,clip.x)) as u32;var y0=glyph_floor(max32(miny,clip.y)) as u32;var x1=glyph_ceil(min32(maxx,clip.x2())) as u32;var y1=glyph_ceil(min32(maxy,clip.y2())) as u32
        if(x0>=x1||y0>=y1){return true}
        var inner_rect=Rect.zero();var has_inner=c.kind==DisplayCommandKind.Border
        if(has_inner){inner_rect=Rect.new(c.rect.x+c.width,c.rect.y+c.width,max32(0.0f,c.rect.w-2.0f*c.width),max32(0.0f,c.rect.h-2.0f*c.width))}
        // Conservative interior/exterior classification: only the thin boundary
        // band around the transformed shape needs 4x4 supersampling. Interior
        // and far-outside pixels take the exact same full/zero coverage the
        // 16-sample path would produce, without the 16x cost on large rotated
        // fills (art canvas clouds, rotated cards, etc.).
        var ic0x = tr.m[3] / det
        var ic0y = (0.0f - tr.m[1]) / det
        var ic1x = (0.0f - tr.m[2]) / det
        var ic1y = tr.m[0] / det
        var inv_sq = ic0x * ic0x + ic0y * ic0y + ic1x * ic1x + ic1y * ic1y
        var sample_r = 0.375f * sqrt32(inv_sq) + 0.0005f
        var eps = 0.0005f
        var inner_r = max32(0.0f, c.radius - c.width)
        var y=y0
        while(y<y1){
            var yf = y as float
            var x=x0
            while(x<x1){
                var xf = x as float
                var lpc = self.inverse_point(tr, xf + 0.5f, yf + 0.5f)
                var outer_d = self.rect_sdf(lpc, c.rect, c.radius)
                var outer_out = outer_d > sample_r + eps
                var outer_in = outer_d < (0.0f - sample_r - eps)
                if(outer_out) {
                    x = x + 1u32
                    continue
                }
                var inner_hole = false
                var inner_hole_all = false
                if(has_inner) {
                    var inner_d = self.rect_sdf(lpc, inner_rect, inner_r)
                    if(inner_d < (0.0f - sample_r - eps)) { inner_hole_all = true }
                }
                if(inner_hole_all) {
                    x = x + 1u32
                    continue
                }
                var cov = 0u32
                if(!has_inner && outer_in) {
                    cov = 16u32
                } else if(has_inner && outer_in) {
                    var inner_d2 = self.rect_sdf(lpc, inner_rect, inner_r)
                    if(inner_d2 > sample_r + eps) {
                        cov = 16u32
                    }
                }
                if(cov == 0u32 && !(outer_in && !has_inner)) {
                    // Exact 4x4 coverage only near the boundary/corners.
                    var sy:u32=0u32
                    while(sy<4u32){var sx:u32=0u32
                        while(sx<4u32){var px=xf+(sx as float+0.5f)/4.0f;var py=yf+(sy as float+0.5f)/4.0f;var lp=self.inverse_point(tr,px,py);var inside=false
                            if(c.radius>0.0f){inside=self.round_contains(lp,c.rect,c.radius)}else{inside=(lp.x>=c.rect.x&&lp.x<c.rect.x2()&&lp.y>=c.rect.y&&lp.y<c.rect.y2())}
                            if(has_inner){var inn=false;if(c.radius>0.0f){inn=self.round_contains(lp,inner_rect,inner_r)}else{inn=(lp.x>=inner_rect.x&&lp.x<inner_rect.x2()&&lp.y>=inner_rect.y&&lp.y<inner_rect.y2())};if(inn){inside=false}}
                            if(inside){cov=cov+1u32};sx=sx+1u32};sy=sy+1u32}
                }
                if(cov>0u32){raster_blend(self.buffer,x,y,c.color,((cov*255u32)/16u32) as u8,c.opacity*self.opacity);self.stats.pixels=self.stats.pixels+1u64}
                x=x+1u32};y=y+1u32}
        return true
        }
    }
    // Gaussian falloff for a blur. `sdf` is the signed distance from the
    // shadow shape edge (positive outside), `sigma` the blur's standard
    // deviation. The previous parabola was discontinuous at its 3-sigma
    // cutoff (0.25 -> 0), which painted flat grey slabs with a hard rim
    // around every raised surface. This is the error-function CDF, so the
    // alpha reaches 1 deep inside and 0 smoothly at the cutoff.
    func shadow_coverage(sdf : float, sigma : float) : float {
        if(sigma<=0.0001f) { if(sdf<=0.0f) { return 1.0f }; return 0.0f }
        // Abramowitz & Stegun 7.1.27 (|error| <= 3e-7): erf(x) = 1 - P(x)^-16.
        // Coverage is the blur CDF: inside (negative sdf) -> 1.
        var x=(0.0f-sdf)/(sigma*1.41421356f)
        var ax=absf32(x)
        var p=1.0f+ax*(0.0705230784f+ax*(0.0422820123f+ax*(0.0092705272f+ax*(0.0001520143f+ax*(0.0002765672f+ax*0.0000430638f)))))
        var p2=p*p;var p4=p2*p2;var p8=p4*p4;var p16=p8*p8
        var er=1.0f-1.0f/p16
        if(x<0.0f) { er=0.0f-er }
        var cov=0.5f+0.5f*er
        if(cov<0.0f) { cov=0.0f }; if(cov>1.0f) { cov=1.0f }
        return cov
    }
    func shadow_mask_key(&self, c : DisplayCommand, w : u32, h : u32, s : float, relx : i32, rely : i32) : u64 {
        var hh:u64=1469598103934665603u64
        hh=mask_mix(hh,w as u64);hh=mask_mix(hh,h as u64)
        hh=mask_mix(hh,f32_bits(c.rect.w) as u64);hh=mask_mix(hh,f32_bits(c.rect.h) as u64)
        hh=mask_mix(hh,f32_bits(c.radius) as u64);hh=mask_mix(hh,f32_bits(c.p1.x) as u64);hh=mask_mix(hh,f32_bits(c.p1.y) as u64)
        hh=mask_mix(hh,f32_bits(s) as u64)
        hh=mask_mix(hh,((relx as u32) as u64) | (((rely as u32) as u64) << 32u64))
        return mask_mix(hh,0x53484457u64)
    }
    func draw_shadow(&mut self, c : DisplayCommand) : bool {
        unsafe {
        var tr=c.transform;var det=tr.m[0]*tr.m[3]-tr.m[1]*tr.m[2];if(absf32(det)<0.000001f){return false}
        var spread=c.p1.y;var blur=c.p1.x;var rect=c.rect
        // CSS blur radius is (approximately) two standard deviations: the
        // visible falloff is ~3 sigma, so extent and sigma both derive from
        // blur/2 instead of treating blur as sigma directly (which made every
        // elevation shadow twice as large and twice as soft as the token).
        var ext=spread+blur*1.5f
        var minx=rect.x+c.p0.x-ext;var miny=rect.y+c.p0.y-ext;var maxx=rect.x2()+c.p0.x+ext;var maxy=rect.y2()+c.p0.y+ext
        var uniform=tr.m[1]==0.0f&&tr.m[2]==0.0f&&tr.m[0]==tr.m[3]&&tr.m[0]>0.000001f
        if(uniform && self.mask_cache!=null){
            // Device-space mask cache also covers uniform scaling (HiDPI).
            // Without this, every scaled shadow takes the per-pixel fallback
            // below and costs tens of milliseconds on every frame.
            var us=tr.m[0]; var utx=tr.m[4]; var uty=tr.m[5]
            var dminx=minx*us+utx; var dminy=miny*us+uty; var dmaxx=maxx*us+utx; var dmaxy=maxy*us+uty
            var dox=glyph_floor(dminx) as i32; var doy=glyph_floor(dminy) as i32
            var dfullw=glyph_ceil(dmaxx) as i32-dox; var dfullh=glyph_ceil(dmaxy) as i32-doy
            if(dfullw>0 && dfullh>0){
                // Clip the cached mask to the visible buffer/command clip (NOT
                // the current damage tile) so huge off-screen shadow extents do
                // not allocate multi-megabyte masks, and the same clipped mask
                // is reused across every tile of a partial frame. Including the
                // clip offset in the key keeps differently clipped masks distinct.
                var mask_clip = Rect.new(0.0f, 0.0f, self.buffer.width as float, self.buffer.height as float)
                if(c.has_clip) { mask_clip = display_rect_intersect(mask_clip, raster_clip_xf(c.clip, tr), true) }
                var ci0 = glyph_floor(mask_clip.x) as i32; var ci1 = glyph_ceil(mask_clip.x2()) as i32
                var cj0 = glyph_floor(mask_clip.y) as i32; var cj1 = glyph_ceil(mask_clip.y2()) as i32
                var ix0 = dox; if(ix0 < ci0) { ix0 = ci0 }
                var iy0 = doy; if(iy0 < cj0) { iy0 = cj0 }
                var ix1 = dox + dfullw; if(ix1 > ci1) { ix1 = ci1 }
                var iy1 = doy + dfullh; if(iy1 > cj1) { iy1 = cj1 }
                var dmw=ix1-ix0; var dmh=iy1-iy0
                if(dmw>0 && dmh>0){
                    var relx = ix0 - dox; var rely = iy0 - doy
                    var cclip=raster_command_clip(c,self.clip)
                    var saved_clip=self.clip
                    var key=self.shadow_mask_key(c,dmw as u32,dmh as u32,us,relx,rely)
                    var hit=(*self.mask_cache).get(key)
                    if(hit is Option.Some){var Some(hi)=hit else return false;var e=(*self.mask_cache).entry_ptr(hi);if(e!=null){self.clip=cclip;self.blend_mask(e,ix0,iy0,c.color,c.opacity*self.opacity);self.clip=saved_clip;return true}}
                    var alpha=vector<u8>()
                    alpha.resize((dmw as size_t) * (dmh as size_t))
                    var ap=alpha.mutable_data()
                    var yy:u32=0u32
                    var sigma=blur*0.5f;if(sigma<0.0f){sigma=0.0f};if(sigma>128.0f){sigma=128.0f}
                    while(yy<dmh as u32){
                        var xx:u32=0u32
                        var rowbase=(yy as size_t)*(dmw as size_t)
                        while(xx<dmw as u32){
                            var ddx=ix0 as float+xx as float+0.5f; var ddy=iy0 as float+yy as float+0.5f
                            var lp=Point.new((ddx-utx)/us,(ddy-uty)/us)
                            var cx=rect.x+rect.w*0.5f+c.p0.x;var cy=rect.y+rect.h*0.5f+c.p0.y;var hx=rect.w*0.5f+spread;var hy=rect.h*0.5f+spread;var rad=c.radius+spread
                            var lim=min32(hx,hy);if(rad>lim){rad=lim};if(rad<0.0f){rad=0.0f}
                            var qx=absf32(lp.x-cx)-(hx-rad);var qy=absf32(lp.y-cy)-(hy-rad)
                            var outside=sqrt32(max32(qx,0.0f)*max32(qx,0.0f)+max32(qy,0.0f)*max32(qy,0.0f));var inside=min32(max32(qx,qy),0.0f);var sdf=outside+inside-rad
                            var cov=self.shadow_coverage(sdf,sigma)
                            ap[rowbase + (xx as size_t)] = (cov*255.0f) as u8
                            xx=xx+1u32}
                        yy=yy+1u32}
                    var put_ok=self.mask_cache.put(key,alpha,dmw as u32,dmh as u32,ix0,iy0)
                    if(put_ok){
                        var hit2=(*self.mask_cache).get(key)
                        if(hit2 is Option.Some){var Some(hi2)=hit2 else return false;var e2=(*self.mask_cache).entry_ptr(hi2);if(e2!=null){self.clip=cclip;self.blend_mask(e2,ix0,iy0,c.color,c.opacity*self.opacity);self.clip=saved_clip;return true}}
                    }
                }
            }
        }
        var p0=tr.transform_point(Point.new(minx,miny));var p1=tr.transform_point(Point.new(maxx,miny));var p2=tr.transform_point(Point.new(minx,maxy));var p3=tr.transform_point(Point.new(maxx,maxy))
        var bx0=min32(min32(p0.x,p1.x),min32(p2.x,p3.x));var bx1=max32(max32(p0.x,p1.x),max32(p2.x,p3.x));var by0=min32(min32(p0.y,p1.y),min32(p2.y,p3.y));var by1=max32(max32(p0.y,p1.y),max32(p2.y,p3.y))
        var clip=raster_command_clip(c,self.clip)
        var x0=glyph_floor(max32(bx0,clip.x)) as u32;var y0=glyph_floor(max32(by0,clip.y)) as u32;var x1=glyph_ceil(min32(bx1,clip.x2())) as u32;var y1=glyph_ceil(min32(by1,clip.y2())) as u32
        if(x0>=x1||y0>=y1){return true}
        var sigma=blur*0.5f;if(sigma<0.0f){sigma=0.0f};if(sigma>128.0f){sigma=128.0f}
        var y=y0
        while(y<y1){var x=x0
            while(x<x1){var lp=self.inverse_point(tr,x as float+0.5f,y as float+0.5f);var sdf=0.0f
                var cx=rect.x+rect.w*0.5f+c.p0.x;var cy=rect.y+rect.h*0.5f+c.p0.y;var hx=rect.w*0.5f+spread;var hy=rect.h*0.5f+spread;var rad=c.radius+spread
                var lim=min32(hx,hy);if(rad>lim){rad=lim};if(rad<0.0f){rad=0.0f}
                var qx=absf32(lp.x-cx)-(hx-rad);var qy=absf32(lp.y-cy)-(hy-rad)
                var ox2=max32(qx,0.0f);var oy2=max32(qy,0.0f);var outside=sqrt32(ox2*ox2+oy2*oy2);var inside=min32(max32(qx,qy),0.0f);sdf=outside+inside-rad
                var cov=self.shadow_coverage(sdf,sigma)
                if(cov>0.0f){raster_blend(self.buffer,x,y,c.color,(cov*255.0f) as u8,c.opacity*self.opacity);self.stats.pixels=self.stats.pixels+1u64}
                x=x+1u32};y=y+1u32}
        return true
        }
    }

    func draw_path(&mut self, list : &DisplayList, c : DisplayCommand) : bool {
        unsafe {
        if(c.path_index>=list.paths.size()){return false}
        var pth=list.paths.get_ptr(c.path_index as size_t)
        var even=pth.fill_rule==1u8
        var key : u64 = 0u64
        if(self.mask_cache!=null){
            // Hash raw path commands so a cache hit can return before the
            // expensive arc/cubic flatten (and before rebuilding a tile).
            key=self.path_raw_mask_key(pth,c,even)
            var hit=(*self.mask_cache).get(key)
            if(hit is Option.Some){var Some(hi)=hit else return false;var e=(*self.mask_cache).entry_ptr(hi);if(e!=null){var saved_clip=self.clip;if(c.has_clip){self.clip=display_rect_intersect(saved_clip,raster_clip_xf(c.clip,c.transform),true)};self.blend_mask(e,e.x,e.y,c.color,c.opacity);self.clip=saved_clip;return true}}
        }
        var flat=path_flatten(unsafe(&*pth)); if(!flat.valid){return false}
        if(c.width>0.0f){flat=raster_stroke_flat(&flat,c.width,c.stroke_cap,c.stroke_join)}
        if(self.mask_cache!=null){
            // Build a device-space alpha mask for the next frame from a fresh
            // flatten; the original flat is still needed for the cold draw.
            var cclip=self.clip
            if(c.has_clip){cclip=display_rect_intersect(cclip,raster_clip_xf(c.clip,c.transform),true)}
            var mflat=path_flatten(unsafe(&*pth));if(mflat.valid){if(c.width>0.0f){mflat=raster_stroke_flat(&mflat,c.width,c.stroke_cap,c.stroke_join)}
                var minx=1000000.0f;var miny=1000000.0f;var maxx=-1000000.0f;var maxy=-1000000.0f;var pi:size_t=0u
                while(pi<mflat.points.size()){var p=mflat.points.get_ptr(pi)[0];var q=c.transform.transform_point(p);if(q.x<minx){minx=q.x};if(q.x>maxx){maxx=q.x};if(q.y<miny){miny=q.y};if(q.y>maxy){maxy=q.y};pi=pi+1u}
                // Skip mask generation for paths completely outside the visible clip.
                if(maxx<cclip.x||minx>cclip.x2()||maxy<cclip.y||miny>cclip.y2()){return true}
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
            if(mw>0u32 && mh>0u32){var key=self.icon_mask_key(c,mw,mh,sx,sy)
                var hit=(*self.mask_cache).get(key)
                if(hit is Option.Some){var Some(hi)=hit else return false;var e=(*self.mask_cache).entry_ptr(hi);if(e!=null){var saved_clip=self.clip;if(c.has_clip){self.clip=display_rect_intersect(saved_clip,raster_clip_xf(c.clip,c.transform),true)};self.blend_mask(e,ox,oy,c.color,c.opacity*self.opacity);self.clip=saved_clip;return true}}
                // Cold: preserve the exact existing raster for the first frame,
                // then build the reusable local alpha mask. The icon's local
                // placement is baked into the flattened points instead of into
                // c.transform: draw_path_flat maps the (layout-space) command
                // clip through c.transform's linear part, so folding the icon
                // scale in there shrank the clip and painted only a sliver of
                // the glyph.
                var flat=path_flatten(unsafe(&*pth))
                var cc=self.icon_paint(c,&flat)
                if(flat.valid){var stroke=cc.width;var cap=cc.stroke_cap;var join=cc.stroke_join;if(stroke>0.0f){flat=raster_stroke_flat(&flat,stroke,cap,join)};var ltr=Transform2D.translate(c.rect.x,c.rect.y).multiply(Transform2D.scale(s,s));var fp:size_t=0u;while(fp<flat.points.size()){flat.points.get_ptr(fp)[0]=ltr.transform_point(flat.points.get_ptr(fp)[0]);fp=fp+1u};var _=self.draw_path_flat(&raw mut flat,c,false)}
                var mflat=path_flatten(unsafe(&*pth));if(mflat.valid){if(cc.width>0.0f){mflat=raster_stroke_flat(&mflat,cc.width,cc.stroke_cap,cc.stroke_join)};var local=Transform2D.scale(sx,sy);var mask=self.make_alpha_mask(&raw mut mflat,mw,mh,local,false);if(mask.size()>0u32){var _=self.mask_cache.put(key,mask,mw,mh,0,0)}}
                return true
            }
        }
        var flat=path_flatten(unsafe(&*pth)); if(!flat.valid){return false}
        var cc=self.icon_paint(c,&flat)
        if(cc.width>0.0f){flat=raster_stroke_flat(&flat,cc.width,cc.stroke_cap,cc.stroke_join)}
        // Bake the icon's local placement into the points (see the cold path
        // above): transforming the command would also transform its clip.
        var local=Transform2D.translate(c.rect.x,c.rect.y).multiply(Transform2D.scale(s,s))
        var fp:size_t=0u
        while(fp<flat.points.size()){flat.points.get_ptr(fp)[0]=local.transform_point(flat.points.get_ptr(fp)[0]);fp=fp+1u}
        var ok=self.draw_path_flat(&raw mut flat,c,false)
        return ok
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
        if(c.has_clip){clip=display_rect_intersect(clip,raster_clip_xf(c.clip,tr),true)}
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
    // CSS-like backdrop blur: three separable box-blur passes over the
    // already-rendered pixels under c.rect. The full command rect is blurred
    // (including pixels outside the current tile) and only the current clip
    // is written back, so tiled/damage repaints stay seamless.
    func apply_backdrop_blur(&mut self, c : DisplayCommand) {
        unsafe {
        if(self.buffer == null) { return }
        var buf = self.buffer
        if(!buf.valid()) { return }
        var tr = c.transform
        var p0 = tr.transform_point(Point.new(c.rect.x, c.rect.y))
        var p1 = tr.transform_point(Point.new(c.rect.x2(), c.rect.y2()))
        var minx = min32(p0.x, p1.x); var maxx = max32(p0.x, p1.x)
        var miny = min32(p0.y, p1.y); var maxy = max32(p0.y, p1.y)
        var full = Rect.new(0.0f, 0.0f, buf.width as float, buf.height as float)
        var src_clip = full
        if(c.has_clip) { src_clip = display_rect_intersect(full, raster_clip_xf(c.clip, tr), true) }
        var rgn = display_rect_intersect(Rect.new(minx, miny, maxx - minx, maxy - miny), src_clip, true)
        if(rgn.w <= 0.0f || rgn.h <= 0.0f) { return }
        var radf = c.radius
        if(radf < 0.5f) { return }
        var x0 = glyph_floor(rgn.x); var y0 = glyph_floor(rgn.y)
        var x1 = glyph_ceil(rgn.x2()); var y1 = glyph_ceil(rgn.y2())
        if(x0 >= x1 || y0 >= y1) { return }
        var rw = (x1 - x0) as i32; var rh = (y1 - y0) as i32
        if((rw as i64) * (rh as i64) > 12000000i64) { return }
        var rad = radf as i32
        if(rad < 1) { rad = 1 }
        if(rad > 64) { rad = 64 }
        var stride = buf.stride as i32
        var pix = buf.pixels.mutable_data()
        var nbytes = (rw as size_t) * (rh as size_t) * 4u
        var a = vector<u8>(); a.resize(nbytes)
        var b = vector<u8>(); b.resize(nbytes)
        var ap = a.mutable_data(); var bp = b.mutable_data()
        var yy = 0i32
        while(yy < rh) {
            var src = ((y0 as i32 + yy) * stride + (x0 as i32) * 4) as size_t
            var dst = (yy * rw * 4) as size_t
            var xx = 0i32
            while(xx < rw * 4) { bp[dst + xx as size_t] = pix[src + xx as size_t]; xx = xx + 1i32 }
            yy = yy + 1i32
        }
        var pass = 0i32
        var win = 2i32 * rad + 1i32
        while(pass < 3i32) {
            // horizontal: bp -> ap
            yy = 0i32
            while(yy < rh) {
                var base = (yy * rw * 4) as size_t
                var sr = 0i32; var sg = 0i32; var sb = 0i32; var sa = 0i32
                var k = -rad
                while(k <= rad) {
                    var xi = k
                    if(xi < 0) { xi = 0 }
                    if(xi >= rw) { xi = rw - 1 }
                    var idx = base + (xi * 4) as size_t
                    sr = sr + (bp[idx] as i32); sg = sg + (bp[idx + 1u] as i32); sb = sb + (bp[idx + 2u] as i32); sa = sa + (bp[idx + 3u] as i32)
                    k = k + 1i32
                }
                var xx = 0i32
                while(xx < rw) {
                    var di = base + (xx * 4) as size_t
                    ap[di] = (sr / win) as u8; ap[di + 1u] = (sg / win) as u8; ap[di + 2u] = (sb / win) as u8; ap[di + 3u] = (sa / win) as u8
                    var xout = xx - rad
                    if(xout < 0) { xout = 0 }
                    var xin = xx + rad + 1i32
                    if(xin >= rw) { xin = rw - 1 }
                    var oi = base + (xout * 4) as size_t
                    var ii = base + (xin * 4) as size_t
                    sr = sr - (bp[oi] as i32) + (bp[ii] as i32)
                    sg = sg - (bp[oi + 1u] as i32) + (bp[ii + 1u] as i32)
                    sb = sb - (bp[oi + 2u] as i32) + (bp[ii + 2u] as i32)
                    sa = sa - (bp[oi + 3u] as i32) + (bp[ii + 3u] as i32)
                    xx = xx + 1i32
                }
                yy = yy + 1i32
            }
            // vertical: ap -> bp
            var xx2 = 0i32
            while(xx2 < rw) {
                var sr2 = 0i32; var sg2 = 0i32; var sb2 = 0i32; var sa2 = 0i32
                var k2 = -rad
                while(k2 <= rad) {
                    var yi = k2
                    if(yi < 0) { yi = 0 }
                    if(yi >= rh) { yi = rh - 1 }
                    var idx2 = (yi * rw * 4 + xx2 * 4) as size_t
                    sr2 = sr2 + (ap[idx2] as i32); sg2 = sg2 + (ap[idx2 + 1u] as i32); sb2 = sb2 + (ap[idx2 + 2u] as i32); sa2 = sa2 + (ap[idx2 + 3u] as i32)
                    k2 = k2 + 1i32
                }
                var yy2 = 0i32
                while(yy2 < rh) {
                    var di2 = (yy2 * rw * 4 + xx2 * 4) as size_t
                    bp[di2] = (sr2 / win) as u8; bp[di2 + 1u] = (sg2 / win) as u8; bp[di2 + 2u] = (sb2 / win) as u8; bp[di2 + 3u] = (sa2 / win) as u8
                    var yout = yy2 - rad
                    if(yout < 0) { yout = 0 }
                    var yin = yy2 + rad + 1i32
                    if(yin >= rh) { yin = rh - 1 }
                    var oi2 = (yout * rw * 4 + xx2 * 4) as size_t
                    var ii2 = (yin * rw * 4 + xx2 * 4) as size_t
                    sr2 = sr2 - (ap[oi2] as i32) + (ap[ii2] as i32)
                    sg2 = sg2 - (ap[oi2 + 1u] as i32) + (ap[ii2 + 1u] as i32)
                    sb2 = sb2 - (ap[oi2 + 2u] as i32) + (ap[ii2 + 2u] as i32)
                    sa2 = sa2 - (ap[oi2 + 3u] as i32) + (ap[ii2 + 3u] as i32)
                    yy2 = yy2 + 1i32
                }
                xx2 = xx2 + 1i32
            }
            pass = pass + 1i32
        }
        // write only the visible clip region back
        var out_clip = self.clip
        if(c.has_clip) { out_clip = display_rect_intersect(out_clip, raster_clip_xf(c.clip, tr), true) }
        var wx0 = (x0 as i32)
        var wy0 = (y0 as i32)
        var wx1 = (x1 as i32)
        var wy1 = (y1 as i32)
        var ocx0 = glyph_ceil(out_clip.x) as i32
        var ocy0 = glyph_ceil(out_clip.y) as i32
        var ocx1 = glyph_floor(out_clip.x2()) as i32
        var ocy1 = glyph_floor(out_clip.y2()) as i32
        if(ocx0 > wx0) { wx0 = ocx0 }
        if(ocy0 > wy0) { wy0 = ocy0 }
        if(ocx1 < wx1) { wx1 = ocx1 }
        if(ocy1 < wy1) { wy1 = ocy1 }
        var wy = wy0
        while(wy < wy1) {
            var di3 = (wy * stride + wx0 * 4) as size_t
            var si3 = (((wy - y0 as i32) * rw) + (wx0 - x0 as i32)) * 4
            var wlen = (wx1 - wx0) * 4
            var xx3 = 0i32
            while(xx3 < wlen) { pix[di3 + xx3 as size_t] = bp[si3 as size_t + xx3 as size_t]; xx3 = xx3 + 1i32 }
            wy = wy + 1i32
        }
        self.stats.pixels = self.stats.pixels + ((wx1 - wx0) as u64) * ((wy1 - wy0) as u64)
        }
    }
    func draw_command(&mut self, list : &DisplayList, c : DisplayCommand) {
        if(c.kind == DisplayCommandKind.ClipPush) { self.push_clip_layer(c); return }
        if(c.kind == DisplayCommandKind.ClipPop) { self.pop_clip_layer(c); return }
        if(c.kind == DisplayCommandKind.Canvas) { return }
        if(c.kind == DisplayCommandKind.BackdropBlur) { self.apply_backdrop_blur(c); return }
        if(c.kind == DisplayCommandKind.Line) {
            var flat=PathFlatten{points:vector<Point>(),ends:vector<u32>(),bounds:Rect.zero(),valid:true}
            flat.points.push(Point.new(c.p0.x,c.p0.y));flat.points.push(Point.new(c.p1.x,c.p1.y));flat.ends.push(1u32)
            var stroke=raster_stroke_flat(&flat,c.width,1u8,1u8)
            if(self.draw_path_flat(&raw mut stroke,c,false)){self.stats.drawn=self.stats.drawn+1u32}else{self.stats.skipped=self.stats.skipped+1u32}
            return
        }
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
        if(c.kind == DisplayCommandKind.Gradient) {
            if(!self.draw_gradient(list,c)) { self.stats.skipped=self.stats.skipped+1u32 } else { self.stats.drawn=self.stats.drawn+1u32 }
            return
        }
        if(c.kind == DisplayCommandKind.Shadow) {
            if(!self.draw_shadow(c)) { self.stats.skipped=self.stats.skipped+1u32 } else { self.stats.drawn=self.stats.drawn+1u32 }
            return
        }
        if((absf32(c.transform.m[1])>0.0001f || absf32(c.transform.m[2])>0.0001f) && (c.kind == DisplayCommandKind.Rect || c.kind == DisplayCommandKind.RoundedRect || c.kind == DisplayCommandKind.Border)) {
            if(!self.draw_rect_xform(c)) { self.stats.skipped=self.stats.skipped+1u32 } else { self.stats.drawn=self.stats.drawn+1u32 }
            return
        }
        var xf = raster_rect_xf(c.rect, c.transform)
        if(xf is Option.None) { self.stats.skipped = self.stats.skipped + 1u32; return }
        var Some(tr) = xf else return
        var clip = raster_command_clip(c, self.clip)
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
            if(self.use_simd) {
                unsafe {
                    if(c.kind == DisplayCommandKind.Border) {
                        ui_raster_rounded_border(self.buffer.pixels.mutable_data(), self.buffer.width, self.buffer.height, self.buffer.stride, ix0, iy0, ix1, iy1, tr.x, tr.y, tr.w, tr.h, radius, c.width, c.color.r, c.color.g, c.color.b, c.color.a, c.opacity*self.opacity)
                    } else {
                        ui_raster_rounded_rect(self.buffer.pixels.mutable_data(), self.buffer.width, self.buffer.height, self.buffer.stride, ix0, iy0, ix1, iy1, tr.x, tr.y, tr.w, tr.h, radius, c.color.r, c.color.g, c.color.b, c.color.a, c.opacity*self.opacity)
                    }
                }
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
func raster_flat_closed(flat : &PathFlatten) : bool {
    unsafe {
    if(flat.ends.size()==0u32){return false}
    var start:size_t=0u
    var ci:size_t=0u
    while(ci<flat.ends.size()){
        var end=flat.ends.get_ptr(ci)[0] as size_t
        if(end>=flat.points.size()){return false}
        var a=flat.points.get_ptr(start)[0]
        var b=flat.points.get_ptr(end)[0]
        if(a.x!=b.x || a.y!=b.y){return false}
        start=end+1u;ci=ci+1u
    }
    return true
    }
}
func raster_stroke_flat(flat : &PathFlatten, width : float, cap : u8, join : u8) : PathFlatten {
    unsafe {
    var out=PathFlatten{points:vector<Point>(),ends:vector<u32>(),bounds:flat.bounds,valid:true}
    if(width<=0.0f){return out}
    var start:size_t=0u;var ci:size_t=0u
    while(ci<flat.ends.size()){var end=flat.ends.get_ptr(ci)[0] as size_t;if(end>=flat.points.size()){break};if(end==start){start=end+1u;ci=ci+1u;continue}
        var i=start
        // Only real segments: a contour's closing edge already exists as the
        // last segment when the path was closed (path_flatten repeats the
        // start point). Wrapping from the last point back to the first turned
        // every open polyline (chevrons, checks) into a closed outline.
        while(i<end){var j=i+1u;var p1=flat.points.get_ptr(i)[0];var p2=flat.points.get_ptr(j)[0]
            var dx=p2.x-p1.x;var dy=p2.y-p1.y;var len=sqrt32(dx*dx+dy*dy)
            if(len>0.0001f){var ux=dx/len;var uy=dy/len;var nx=-uy*width*0.5f;var ny=ux*width*0.5f
                var q1=p1;var q2=p2
                if(cap==2u8){q1=Point.new(p1.x-ux*width*0.5f,p1.y-uy*width*0.5f);q2=Point.new(p2.x+ux*width*0.5f,p2.y+uy*width*0.5f)}
                var a=Point.new(q1.x+nx,q1.y+ny);var b=Point.new(q2.x+nx,q2.y+ny);var c=Point.new(q2.x-nx,q2.y-ny);var d=Point.new(q1.x-nx,q1.y-ny)
                var base=out.points.size();out.points.push(a);out.points.push(b);out.points.push(c);out.points.push(d);out.points.push(a);out.ends.push((base+4u) as u32)
                if(cap==1u8){raster_round_dot(&raw mut out,p1,width*0.5f);raster_round_dot(&raw mut out,p2,width*0.5f)}
                if(join==1u8 && i>start){raster_round_dot(&raw mut out,p1,width*0.5f)}}
            i=i+1u}
        if(join==1u8 && end>start){var p0=flat.points.get_ptr(start)[0];var pe=flat.points.get_ptr(end)[0];if(p0.x==pe.x && p0.y==pe.y){raster_round_dot(&raw mut out,p0,width*0.5f)}}
        start=end+1u;ci=ci+1u
    }
    return out
    }
}
public unsafe func raster_render(list : &DisplayList, buffer : *mut ColorBuffer) : RasterStats {
    var r = unsafe(Rasterizer.new(buffer))
    return r.render(list)
}
public unsafe func raster_render_damage(list : &DisplayList, buffer : *mut ColorBuffer, damage : &[Rect], tile_size : u32) : RasterStats {
    var r = unsafe(Rasterizer.new(buffer))
    return r.render_damage(list, damage, tile_size)
}
public unsafe func raster_scroll_blit(buffer : *mut ColorBuffer, region : Rect, dx : i32, dy : i32) {
    if(buffer == null) { return }
    unsafe { buffer.blit_offset(region, dx, dy) }
}
public unsafe func raster_present_convert(buffer : &ColorBuffer, dst : *mut u8, dst_stride : u32, rects : &[Rect]) : u64 {
    return unsafe(buffer.present_convert(dst, dst_stride, rects))
}
// Safe additive wrappers over the raw raster/present surface.
public func raster_present_convert_into(buffer : &ColorBuffer, dst : &mut [u8], dst_stride : u32, rects : &[Rect]) : u64 {
    return buffer.present_convert_into(dst, dst_stride, rects)
}
public func raster_render_into(list : &DisplayList, buffer : &mut ColorBuffer) : RasterStats {
    var r = unsafe(Rasterizer.new(unsafe(buffer as *mut ColorBuffer)))
    return r.render(list)
}
public func raster_render_damage_into(list : &DisplayList, buffer : &mut ColorBuffer, damage : &[Rect], tile_size : u32) : RasterStats {
    var r = unsafe(Rasterizer.new(unsafe(buffer as *mut ColorBuffer)))
    return r.render_damage(list, damage, tile_size)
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
public unsafe func raster_set_pixel(buf : *mut ColorBuffer, x : u32, y : u32, c : Color) {
    if(buf == null) { return }
    unsafe { buf.put(x,y,c.r,c.g,c.b,c.a) }
}
public unsafe func raster_clear(buf : *mut ColorBuffer) {
    if(buf == null) { return }
    unsafe { if(!buf.valid()) { return }; ui_raster_clear(buf.pixels.mutable_data(), buf.pixels.size()) }
}
public unsafe func raster_clear_cpu(buf : *mut ColorBuffer) {
    if(buf == null) { return }
    unsafe { if(!buf.valid()) { return }; buf.clear_cpu() }
}
public unsafe func raster_fill(buf : *mut ColorBuffer, c : Color) {
    if(buf == null) { return }
    unsafe {
        if(!buf.valid()) { return }
        ui_raster_fill(buf.pixels.mutable_data(), buf.width, buf.height, buf.stride, c.r, c.g, c.b, c.a)
    }
}
public unsafe func raster_fill_cpu(buf : *mut ColorBuffer, c : Color) {
    if(buf == null) { return }
    unsafe { var y=0u32; while(y<buf.height){var x=0u32; while(x<buf.width){buf.put(x,y,c.r,c.g,c.b,c.a); x=x+1u32}; y=y+1u32} }
}
public unsafe func raster_copy(dst : *mut ColorBuffer, src : &ColorBuffer, x : u32, y : u32, w : u32, h : u32, dx : u32, dy : u32) {
    if(dst == null) { return }
    unsafe {
        if(!dst.valid() || !src.valid()) { return }
        if(x + w > src.width || y + h > src.height || dx + w > dst.width || dy + h > dst.height) { return }
        ui_raster_copy(dst.pixels.mutable_data(), dst.width, dst.height, dst.stride,
            src.pixels.data(), src.width, src.height, src.stride, x, y, w, h, dx, dy)
    }
}
public unsafe func raster_copy_cpu(dst : *mut ColorBuffer, src : &ColorBuffer, x : u32, y : u32, w : u32, h : u32, dx : u32, dy : u32) {
    if(dst == null) { return }
    unsafe { dst.copy_rect(src,x,y,w,h,dx,dy) }
}

} // namespace ui_internal

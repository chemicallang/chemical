// P9.7c Chemical-only CPU raster hot loops.
//
// Replaces the former `raster_simd.c`. The callers in raster.ch validate the
// buffer/stride/clip ranges before dispatching here; these functions keep the
// same validation, byte-exact integer blend arithmetic, NaN/opacity clamps,
// analytic rounded coverage, alpha-mask table cache and row-order/memmove
// overlap semantics. Allocation-free.

// R8 alpha-mask table for ui_raster_blend_alpha_mask (single-threaded UI
// renderer, matching the former C file-scope statics). `key` starts at
// 0xffffffff so the first call builds the table.
var g_ui_alpha_src : [1024]u8 = zeroed<[1024]u8>()
var g_ui_alpha_ia : [256]u8 = zeroed<[256]u8>()
var g_ui_alpha_key : u32 = 0xffffffffu32

func ui_rclamp_u8(v : u32) : u8 {
    if(v > 255u32) { return 255u8 }
    return v as u8
}

func ui_ropacity(v : float) : float {
    if(v != v || v < 0.0f) { return 0.0f }
    if(v > 1.0f) { return 1.0f }
    return v
}

// r,g,b,a in little-endian memory order. Used for 32-bit opaque stores.
func ui_pack_rgba(r : u8, g : u8, b : u8, a : u8) : u32 {
    return (r as u32) + ((g as u32) * 256u32) + ((b as u32) * 65536u32) +
           ((a as u32) * 16777216u32)
}

func ui_blend_cov(d : *mut u8, r : u8, g : u8, b : u8, a : u8, cov : u8, opacity : float) {
    unsafe {
        if(cov == 0u8) { return }
        if(cov == 255u8 && a == 255u8 && opacity >= 1.0f) {
            d[0] = r
            d[1] = g
            d[2] = b
            d[3] = a
            return
        }
        var sa = ((a as u32) * (cov as u32)) / 255u32
        var op = opacity
        if(op != op || op < 0.0f) { op = 0.0f }
        if(op > 1.0f) { op = 1.0f }
        sa = (sa * ((op * 255.0f) as u32)) / 255u32
        if(sa == 0u32) { return }
        var sr = ((r as u32) * sa) / 255u32
        var sg = ((g as u32) * sa) / 255u32
        var sb = ((b as u32) * sa) / 255u32
        var ia = 255u32 - sa
        var n0 = (d[0] as u32) * ia + 128u32
        var v0 = sr + ((n0 + (n0 >> 8u32)) >> 8u32)
        if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
        var n1 = (d[1] as u32) * ia + 128u32
        var v1 = sg + ((n1 + (n1 >> 8u32)) >> 8u32)
        if(v1 > 255u32) { d[1] = 255u8 } else { d[1] = v1 as u8 }
        var n2 = (d[2] as u32) * ia + 128u32
        var v2 = sb + ((n2 + (n2 >> 8u32)) >> 8u32)
        if(v2 > 255u32) { d[2] = 255u8 } else { d[2] = v2 as u8 }
        var n3 = (d[3] as u32) * ia + 128u32
        var v3 = sa + ((n3 + (n3 >> 8u32)) >> 8u32)
        if(v3 > 255u32) { d[3] = 255u8 } else { d[3] = v3 as u8 }
    }
}

// One pixel of the source-over span formula with precomputed source terms
// (sr,sg,sb,sa and inverse alpha ia). Used for alignment lead/tail pixels.
func ui_blend_px_terms(d : *mut u8, sr : u32, sg : u32, sb : u32, sa : u32, ia : u32) {
    unsafe {
        var n0 = (d[0] as u32) * ia + 128u32
        var n1 = (d[1] as u32) * ia + 128u32
        var n2 = (d[2] as u32) * ia + 128u32
        var n3 = (d[3] as u32) * ia + 128u32
        var v0 = sr + ((n0 + (n0 >> 8u32)) >> 8u32)
        var v1 = sg + ((n1 + (n1 >> 8u32)) >> 8u32)
        var v2 = sb + ((n2 + (n2 >> 8u32)) >> 8u32)
        var v3 = sa + ((n3 + (n3 >> 8u32)) >> 8u32)
        if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
        if(v1 > 255u32) { d[1] = 255u8 } else { d[1] = v1 as u8 }
        if(v2 > 255u32) { d[2] = 255u8 } else { d[2] = v2 as u8 }
        if(v3 > 255u32) { d[3] = 255u8 } else { d[3] = v3 as u8 }
    }
}

// SWAR source-over span: two RGBA pixels per 64-bit word with four 16-bit
// lanes per parity (even/odd bytes), matching the scalar integer arithmetic
// exactly. Alignment lead/tail pixels use the scalar formula.
func ui_blend_span_terms(p : *mut u8, n : u32, sr : u32, sg : u32, sb : u32, sa : u32, ia : u32) {
    unsafe {
        if(n == 0u32 || sa == 0u32) { return }
        var i = 0u32
        while(i < n && (((p + (i as size_t) * 4u) as size_t) & 7u) != 0u32) {
            ui_blend_px_terms(p + (i as size_t) * 4u, sr, sg, sb, sa, ia)
            i = i + 1u32
        }
        comptime if(def.big_endian) {
            while(i < n) {
                ui_blend_px_terms(p + (i as size_t) * 4u, sr, sg, sb, sa, ia)
                i = i + 1u32
            }
        } else {
            var pair = (sr as u64) + ((sb as u64) * 65536u64)
            var src_e = pair + (pair * 4294967296u64)
            pair = (sg as u64) + ((sa as u64) * 65536u64)
            var src_o = pair + (pair * 4294967296u64)
            var ia64 = ia as u64
            while(i + 1u32 < n) {
                var q = (p + (i as size_t) * 4u) as *mut u64
                var d = q[0]
                var even = d & 0x00FF00FF00FF00FFu64
                var odd = (d >> 8u64) & 0x00FF00FF00FF00FFu64
                var ne = (even * ia64) + 0x0080008000800080u64
                var no = (odd * ia64) + 0x0080008000800080u64
                var he = (ne >> 8u64) & 0x00FF00FF00FF00FFu64
                var ho = (no >> 8u64) & 0x00FF00FF00FF00FFu64
                var de = ((ne + he) >> 8u64) & 0x00FF00FF00FF00FFu64
                var do_ = ((no + ho) >> 8u64) & 0x00FF00FF00FF00FFu64
                var se = de + src_e
                var so = do_ + src_o
                var se_hi = (se >> 8u64) & 0x0001000100010001u64
                var so_hi = (so >> 8u64) & 0x0001000100010001u64
                var sate = (se | (se_hi * 255u64)) & 0x00FF00FF00FF00FFu64
                var sato = (so | (so_hi * 255u64)) & 0x00FF00FF00FF00FFu64
                q[0] = sate | (sato << 8u64)
                i = i + 2u32
            }
            while(i < n) {
                ui_blend_px_terms(p + (i as size_t) * 4u, sr, sg, sb, sa, ia)
                i = i + 1u32
            }
        }
    }
}

func ui_blend_span(p : *mut u8, n : u32, r : u8, g : u8, b : u8, a : u8, opacity : float) {
    unsafe {
        if(n == 0u32) { return }
        var op = ui_ropacity(opacity)
        if(op != 1.0f) {
            var sa = ((a as u32) * 255u32) / 255u32
            sa = (sa * ((op * 255.0f) as u32)) / 255u32
            if(sa == 0u32) { return }
            var sr = ((r as u32) * sa) / 255u32
            var sg = ((g as u32) * sa) / 255u32
            var sb = ((b as u32) * sa) / 255u32
            ui_blend_span_terms(p, n, sr, sg, sb, sa, 255u32 - sa)
            return
        }
        if(a == 255u8) {
            comptime if(def.big_endian) {
                var i = 0u32
                while(i < n) {
                    var q = p + (i as size_t) * 4u
                    q[0] = r
                    q[1] = g
                    q[2] = b
                    q[3] = a
                    i = i + 1u32
                }
            } else {
                if(((p as size_t) & 3u) == 0u32) {
                    var v = ui_pack_rgba(r, g, b, a)
                    var q = p as *mut u32
                    var i = 0u32
                    while(i < n) {
                        q[i as size_t] = v
                        i = i + 1u32
                    }
                } else {
                    var i = 0u32
                    while(i < n) {
                        var q = p + (i as size_t) * 4u
                        q[0] = r
                        q[1] = g
                        q[2] = b
                        q[3] = a
                        i = i + 1u32
                    }
                }
            }
            return
        }
        if(a == 0u8) { return }
        var sa = a as u32
        var sr = ((r as u32) * sa) / 255u32
        var sg = ((g as u32) * sa) / 255u32
        var sb = ((b as u32) * sa) / 255u32
        ui_blend_span_terms(p, n, sr, sg, sb, sa, 255u32 - sa)
    }
}

func ui_blend_span_cov(p : *mut u8, n : u32, r : u8, g : u8, b : u8, a : u8, cov : u8, opacity : float) {
    unsafe {
        if(n == 0u32 || cov == 0u8) { return }
        if(cov == 255u8) {
            ui_blend_span(p, n, r, g, b, a, opacity)
            return
        }
        var sa = ((a as u32) * (cov as u32)) / 255u32
        sa = (sa * ((ui_ropacity(opacity) * 255.0f) as u32)) / 255u32
        if(sa == 0u32) { return }
        var sr = ((r as u32) * sa) / 255u32
        var sg = ((g as u32) * sa) / 255u32
        var sb = ((b as u32) * sa) / 255u32
        ui_blend_span_terms(p, n, sr, sg, sb, sa, 255u32 - sa)
    }
}

func ui_raster_clear(pixels : *mut u8, bytes : size_t) {
    unsafe {
        if(pixels == null || bytes == 0u) { return }
        memset(pixels as *mut void, 0, bytes)
    }
}

func ui_raster_fill(pixels : *mut u8, w : u32, h : u32, stride : u32, r : u8, g : u8, b : u8, a : u8) {
    unsafe {
        if(pixels == null || w == 0u32 || h == 0u32 || stride < w * 4u32) { return }
        var y = 0u32
        comptime if(def.big_endian) {
            while(y < h) {
                var row = pixels + (y as size_t) * (stride as size_t)
                var x = 0u32
                while(x < w) {
                    var q = row + (x as size_t) * 4u
                    q[0] = r
                    q[1] = g
                    q[2] = b
                    q[3] = a
                    x = x + 1u32
                }
                y = y + 1u32
            }
        } else {
            if((((pixels as size_t) & 3u) == 0u32) && ((stride & 3u32) == 0u32)) {
                var v = ui_pack_rgba(r, g, b, a)
                while(y < h) {
                    var row = (pixels + (y as size_t) * (stride as size_t)) as *mut u32
                    var x = 0u32
                    while(x < w) {
                        row[x as size_t] = v
                        x = x + 1u32
                    }
                    y = y + 1u32
                }
            } else {
                while(y < h) {
                    var row = pixels + (y as size_t) * (stride as size_t)
                    var x = 0u32
                    while(x < w) {
                        var q = row + (x as size_t) * 4u
                        q[0] = r
                        q[1] = g
                        q[2] = b
                        q[3] = a
                        x = x + 1u32
                    }
                    y = y + 1u32
                }
            }
        }
    }
}

func ui_raster_blend_rect(pixels : *mut u8, w : u32, h : u32, stride : u32,
                          x0 : u32, y0 : u32, x1 : u32, y1 : u32,
                          r : u8, g : u8, b : u8, a : u8, opacity : float) {
    unsafe {
        if(pixels == null || x0 >= x1 || y0 >= y1 || stride < w * 4u32) { return }
        var cx1 = x1
        if(cx1 > w) { cx1 = w }
        var cy1 = y1
        if(cy1 > h) { cy1 = h }
        var y = y0
        var op = ui_ropacity(opacity)
        if(a == 255u8 && op == 1.0f) {
            comptime if(def.big_endian) {
                while(y < cy1) {
                    var row = pixels + (y as size_t) * (stride as size_t)
                    var x = x0
                    while(x < cx1) {
                        var q = row + (x as size_t) * 4u
                        q[0] = r
                        q[1] = g
                        q[2] = b
                        q[3] = a
                        x = x + 1u32
                    }
                    y = y + 1u32
                }
            } else {
                if((((pixels as size_t) & 3u) == 0u32) && ((stride & 3u32) == 0u32)) {
                    var v = ui_pack_rgba(r, g, b, a)
                    var rowbytes = ((cx1 - x0) as size_t) * 4u
                    // Fill one row, then copy it with libc memcpy. Full-screen
                    // backgrounds are the common case and this avoids a
                    // per-pixel loop over millions of pixels.
                    var first = pixels + (y0 as size_t) * (stride as size_t)
                    var firstw = first as *mut u32
                    var x = x0
                    while(x < cx1) {
                        firstw[x as size_t] = v
                        x = x + 1u32
                    }
                    var yy = y0 + 1u32
                    if(cx1 - x0 >= 16u32) {
                        var src = (first + (x0 as size_t) * 4u) as *mut void
                        while(yy < cy1) {
                            var dst = pixels + (yy as size_t) * (stride as size_t) + (x0 as size_t) * 4u
                            memcpy(dst as *mut void, src, rowbytes)
                            yy = yy + 1u32
                        }
                    } else {
                        while(yy < cy1) {
                            var roww = (pixels + (yy as size_t) * (stride as size_t)) as *mut u32
                            var xx = x0
                            while(xx < cx1) {
                                roww[xx as size_t] = v
                                xx = xx + 1u32
                            }
                            yy = yy + 1u32
                        }
                    }
                } else {
                    while(y < cy1) {
                        var row = pixels + (y as size_t) * (stride as size_t)
                        var x = x0
                        while(x < cx1) {
                            var q = row + (x as size_t) * 4u
                            q[0] = r
                            q[1] = g
                            q[2] = b
                            q[3] = a
                            x = x + 1u32
                        }
                        y = y + 1u32
                    }
                }
            }
            return
        }
        while(y < cy1) {
            ui_blend_span(pixels + (y as size_t) * (stride as size_t) + (x0 as size_t) * 4u,
                cx1 - x0, r, g, b, a, opacity)
            y = y + 1u32
        }
    }
}

func ui_build_alpha_table(r : u8, g : u8, b : u8, a : u8, opacity : float) {
    unsafe {
        var oq = (ui_ropacity(opacity) * 255.0f + 0.5f) as u32
        var key = (((r as u32) << 24u32) | ((g as u32) << 16u32) |
                   ((b as u32) << 8u32) | (a as u32)) ^ (oq << 4u32)
        if(key == g_ui_alpha_key) { return }
        g_ui_alpha_key = key
        var cov = 0u32
        while(cov < 256u32) {
            var sa = ((a as u32) * cov) / 255u32
            sa = (sa * oq) / 255u32
            var off = (cov as size_t) * 4u
            g_ui_alpha_src[off] = ui_rclamp_u8(((r as u32) * sa) / 255u32)
            g_ui_alpha_src[off + 1u] = ui_rclamp_u8(((g as u32) * sa) / 255u32)
            g_ui_alpha_src[off + 2u] = ui_rclamp_u8(((b as u32) * sa) / 255u32)
            g_ui_alpha_src[off + 3u] = ui_rclamp_u8(sa)
            g_ui_alpha_ia[cov as size_t] = ui_rclamp_u8(255u32 - sa)
            cov = cov + 1u32
        }
    }
}

func ui_raster_blend_alpha_mask(pixels : *mut u8, dw : u32, dh : u32,
                                stride : u32, mask : *u8, mw : u32, mh : u32,
                                mx : u32, my : u32, pw : u32, ph : u32,
                                dx : i32, dy : i32, r : u8, g : u8, b : u8,
                                a : u8, opacity : float) {
    unsafe {
        if(pixels == null || mask == null || stride < dw * 4u32) { return }
        if((mx as size_t) + (pw as size_t) > (mw as size_t) ||
           (my as size_t) + (ph as size_t) > (mh as size_t)) { return }
        ui_build_alpha_table(r, g, b, a, opacity)
        var cx0 = 0i32
        if(dx >= 0i32) { cx0 = dx }
        var cy0 = 0i32
        if(dy >= 0i32) { cy0 = dy }
        var cx1 = dx + (pw as i32)
        var cy1 = dy + (ph as i32)
        if(cx1 > (dw as i32)) { cx1 = dw as i32 }
        if(cy1 > (dh as i32)) { cy1 = dh as i32 }
        if(cx0 >= cx1 || cy0 >= cy1) { return }
        var moffx = mx + ((cx0 - dx) as u32)
        var oy = cy0
        while(oy < cy1) {
            var sy = my + ((oy - dy) as u32)
            var mrow = mask + (sy as size_t) * (mw as size_t) + (moffx as size_t)
            var drow = pixels + (oy as size_t) * (stride as size_t) + (cx0 as size_t) * 4u
            var n = (cx1 - cx0) as u32
            var x = 0u32
            while(x < n) {
                var cov = mrow[x as size_t]
                if(cov != 0u8) {
                    var d = drow + (x as size_t) * 4u
                    var src = (cov as size_t) * 4u
                    var ia = g_ui_alpha_ia[cov as size_t] as u32
                    var n0 = (d[0] as u32) * ia + 128u32
                    var n1 = (d[1] as u32) * ia + 128u32
                    var n2 = (d[2] as u32) * ia + 128u32
                    var n3 = (d[3] as u32) * ia + 128u32
                    var v0 = (g_ui_alpha_src[src] as u32) + ((n0 + (n0 >> 8u32)) >> 8u32)
                    var v1 = (g_ui_alpha_src[src + 1u] as u32) + ((n1 + (n1 >> 8u32)) >> 8u32)
                    var v2 = (g_ui_alpha_src[src + 2u] as u32) + ((n2 + (n2 >> 8u32)) >> 8u32)
                    var v3 = (g_ui_alpha_src[src + 3u] as u32) + ((n3 + (n3 >> 8u32)) >> 8u32)
                    if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                    if(v1 > 255u32) { d[1] = 255u8 } else { d[1] = v1 as u8 }
                    if(v2 > 255u32) { d[2] = 255u8 } else { d[2] = v2 as u8 }
                    if(v3 > 255u32) { d[3] = 255u8 } else { d[3] = v3 as u8 }
                }
                x = x + 1u32
            }
            oy = oy + 1i32
        }
    }
}

// Exact area coverage of the axis-aligned rectangle [rx,rx+rw) x [ry,ry+rh)
// against pixel (px,py)'s unit square. A zero corner radius is still a rect:
// returning a constant 255 ignored the rect entirely, which made a radius-0
// border invisible (outer and inner coverage were both 255 everywhere).
func ui_box_cov(px : u32, py : u32, rx : float, ry : float, rw : float, rh : float) : u8 {
    if(!(rw > 0.0f) || !(rh > 0.0f)) { return 0u8 }
    var x = px as float
    var y = py as float
    var ox0 = rx
    if(ox0 < x) { ox0 = x }
    var ox1 = rx + rw
    if(ox1 > x + 1.0f) { ox1 = x + 1.0f }
    var oy0 = ry
    if(oy0 < y) { oy0 = y }
    var oy1 = ry + rh
    if(oy1 > y + 1.0f) { oy1 = y + 1.0f }
    if(ox1 <= ox0 || oy1 <= oy0) { return 0u8 }
    var cov = (ox1 - ox0) * (oy1 - oy0)
    if(cov >= 1.0f) { return 255u8 }
    return (cov * 255.0f) as u8
}

func ui_round_cov(px : u32, py : u32, rx : float, ry : float, rw : float,
                  rh : float, radius : float) : u8 {
    var rad = radius
    if(rad > rw * 0.5f) { rad = rw * 0.5f }
    if(rad > rh * 0.5f) { rad = rh * 0.5f }
    if(rad <= 0.0f) { return ui_box_cov(px, py, rx, ry, rw, rh) }
    var halfw = rw * 0.5f
    var halfh = rh * 0.5f
    var cx = (px as float) + 0.5f
    var cy = (py as float) + 0.5f
    var dx = cx - (rx + halfw)
    var dy = cy - (ry + halfh)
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

func ui_raster_rounded_rect(pixels : *mut u8, w : u32, h : u32, stride : u32,
                            x0 : u32, y0 : u32, x1 : u32, y1 : u32,
                            rx : float, ry : float, rw : float, rh : float,
                            radius : float, r : u8, g : u8, b : u8, a : u8,
                            opacity : float) {
    unsafe {
        if(pixels == null || x0 >= x1 || y0 >= y1 || stride < w * 4u32) { return }
        var ex1 = x1
        if(ex1 > w) { ex1 = w }
        var ey1 = y1
        if(ey1 > h) { ey1 = h }

        var rad = radius
        if(rad > rw * 0.5f) { rad = rw * 0.5f }
        if(rad > rh * 0.5f) { rad = rh * 0.5f }
        if(rad < 0.0f) { rad = 0.0f }

        var fast = rx >= 0.0f && ry >= 0.0f && rw > 0.0f && rh > 0.0f &&
                   rx + rw <= (w as float) && ry + rh <= (h as float) &&
                   rx == floorf(rx) && ry == floorf(ry) &&
                   rw == floorf(rw) && rh == floorf(rh) &&
                   rad == floorf(rad) &&
                   x0 == (rx as u32) && y0 == (ry as u32) &&
                   ex1 == ((rx + rw) as u32) && ey1 == ((ry + rh) as u32) &&
                   (rad <= 0.0f || (rad as i32) <= 64i32)
        if(fast) {
            var lx0 = rx as u32
            var ly0 = ry as u32
            var lx1 = lx0 + (rw as u32)
            var ly1 = ly0 + (rh as u32)
            if(rad <= 0.0f) {
                ui_raster_blend_rect(pixels, w, h, stride, lx0, ly0, lx1, ly1, r, g, b, a, opacity)
                return
            }
            var rr = rad as u32
            var corner : [4096]u8
            var cornerp = &raw mut corner[0]
            var dy = 0u32
            while(dy < rr) {
                var qy = rad - ((dy as float) + 0.5f)
                var dx = 0u32
                while(dx < rr) {
                    var qx = rad - ((dx as float) + 0.5f)
                    var d2 = qx * qx + qy * qy
                    var co = 0.5f - (d2 - rad * rad) / (2.0f * rad)
                    var cv = 0u8
                    if(co <= 0.0f) { cv = 0u8 }
                    else if(co >= 1.0f) { cv = 255u8 }
                    else { cv = (co * 255.0f) as u8 }
                    cornerp[(dy * rr + dx) as size_t] = cv
                    dx = dx + 1u32
                }
                dy = dy + 1u32
            }
            if(rw > 2.0f * rad) {
                ui_raster_blend_rect(pixels, w, h, stride, lx0 + rr, ly0, lx1 - rr, ly1, r, g, b, a, opacity)
            }
            if(rh > 2.0f * rad) {
                ui_raster_blend_rect(pixels, w, h, stride, lx0, ly0 + rr, lx0 + rr, ly1 - rr, r, g, b, a, opacity)
                ui_raster_blend_rect(pixels, w, h, stride, lx1 - rr, ly0 + rr, lx1, ly1 - rr, r, g, b, a, opacity)
            }
            var opc = opacity
            if(opc != opc || opc < 0.0f) { opc = 0.0f }
            if(opc > 1.0f) { opc = 1.0f }
            var opq = (opc * 255.0f) as u32
            dy = 0u32
            while(dy < rr) {
                var dx = 0u32
                while(dx < rr) {
                    var cov = cornerp[(dy * rr + dx) as size_t]
                    if(cov != 0u8) {
                        var xl = lx0 + dx
                        var xr = lx1 - 1u32 - dx
                        var yt = ly0 + dy
                        var yb = ly1 - 1u32 - dy
                        var sa0 = ((a as u32) * (cov as u32)) / 255u32
                        sa0 = (sa0 * opq) / 255u32
                        if(sa0 != 0u32) {
                            var sr0 = ((r as u32) * sa0) / 255u32
                            var sg0 = ((g as u32) * sa0) / 255u32
                            var sb0 = ((b as u32) * sa0) / 255u32
                            var ia0 = 255u32 - sa0
                            var d = pixels + (yt as size_t) * (stride as size_t) + (xl as size_t) * 4u
                            var n0 = (d[0] as u32) * ia0 + 128u32
                            var v0 = sr0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                            n0 = (d[1] as u32) * ia0 + 128u32
                            v0 = sg0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[1] = 255u8 } else { d[1] = v0 as u8 }
                            n0 = (d[2] as u32) * ia0 + 128u32
                            v0 = sb0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[2] = 255u8 } else { d[2] = v0 as u8 }
                            n0 = (d[3] as u32) * ia0 + 128u32
                            v0 = sa0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[3] = 255u8 } else { d[3] = v0 as u8 }
                            d = pixels + (yt as size_t) * (stride as size_t) + (xr as size_t) * 4u
                            n0 = (d[0] as u32) * ia0 + 128u32
                            v0 = sr0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                            n0 = (d[1] as u32) * ia0 + 128u32
                            v0 = sg0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[1] = 255u8 } else { d[1] = v0 as u8 }
                            n0 = (d[2] as u32) * ia0 + 128u32
                            v0 = sb0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[2] = 255u8 } else { d[2] = v0 as u8 }
                            n0 = (d[3] as u32) * ia0 + 128u32
                            v0 = sa0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[3] = 255u8 } else { d[3] = v0 as u8 }
                            d = pixels + (yb as size_t) * (stride as size_t) + (xl as size_t) * 4u
                            n0 = (d[0] as u32) * ia0 + 128u32
                            v0 = sr0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                            n0 = (d[1] as u32) * ia0 + 128u32
                            v0 = sg0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[1] = 255u8 } else { d[1] = v0 as u8 }
                            n0 = (d[2] as u32) * ia0 + 128u32
                            v0 = sb0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[2] = 255u8 } else { d[2] = v0 as u8 }
                            n0 = (d[3] as u32) * ia0 + 128u32
                            v0 = sa0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[3] = 255u8 } else { d[3] = v0 as u8 }
                            d = pixels + (yb as size_t) * (stride as size_t) + (xr as size_t) * 4u
                            n0 = (d[0] as u32) * ia0 + 128u32
                            v0 = sr0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                            n0 = (d[1] as u32) * ia0 + 128u32
                            v0 = sg0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[1] = 255u8 } else { d[1] = v0 as u8 }
                            n0 = (d[2] as u32) * ia0 + 128u32
                            v0 = sb0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[2] = 255u8 } else { d[2] = v0 as u8 }
                            n0 = (d[3] as u32) * ia0 + 128u32
                            v0 = sa0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[3] = 255u8 } else { d[3] = v0 as u8 }
                        }
                    }
                    dx = dx + 1u32
                }
                dy = dy + 1u32
            }
            return
        }

        var sx0 = x0
        var sx1 = ex1
        var sy0 = y0
        var sy1 = ey1
        if(rad > 0.0f) {
            var fl = rx + rad - 0.5f
            var fr = rx + rw - rad - 0.5f
            var ft = ry + rad - 0.5f
            var fb = ry + rh - rad - 0.5f
            if(fl > 0.0f) { sx0 = (fl + 0.999999f) as u32 }
            if(fr > 0.0f) { sx1 = fr as u32 }
            if(ft > 0.0f) { sy0 = (ft + 0.999999f) as u32 }
            if(fb > 0.0f) { sy1 = fb as u32 }
            if(sx0 < x0) { sx0 = x0 }
            if(sx1 > ex1) { sx1 = ex1 }
            if(sy0 < y0) { sy0 = y0 }
            if(sy1 > ey1) { sy1 = ey1 }
        }

        var y = y0
        while(y < ey1) {
            var row = pixels + (y as size_t) * (stride as size_t)
            var solid_row = y >= sy0 && y < sy1
            if(solid_row) {
                if(sx1 > sx0) {
                    ui_blend_span(row + (sx0 as size_t) * 4u, sx1 - sx0, r, g, b, a, opacity)
                }
                var x = x0
                while(x < sx0) {
                    var cov = ui_round_cov(x, y, rx, ry, rw, rh, rad)
                    if(cov != 0u8) {
                        ui_blend_cov(row + (x as size_t) * 4u, r, g, b, a, cov, opacity)
                    }
                    x = x + 1u32
                }
                x = sx1
                while(x < ex1) {
                    var cov = ui_round_cov(x, y, rx, ry, rw, rh, rad)
                    if(cov != 0u8) {
                        ui_blend_cov(row + (x as size_t) * 4u, r, g, b, a, cov, opacity)
                    }
                    x = x + 1u32
                }
            } else {
                var x = x0
                if(sx1 > sx0) {
                    while(x < sx0) {
                        var cov = ui_round_cov(x, y, rx, ry, rw, rh, rad)
                        if(cov != 0u8) {
                            ui_blend_cov(row + (x as size_t) * 4u, r, g, b, a, cov, opacity)
                        }
                        x = x + 1u32
                    }
                    var covmid = ui_round_cov(sx0, y, rx, ry, rw, rh, rad)
                    ui_blend_span_cov(row + (sx0 as size_t) * 4u, sx1 - sx0, r, g, b, a, covmid, opacity)
                    x = sx1
                    while(x < ex1) {
                        var cov = ui_round_cov(x, y, rx, ry, rw, rh, rad)
                        if(cov != 0u8) {
                            ui_blend_cov(row + (x as size_t) * 4u, r, g, b, a, cov, opacity)
                        }
                        x = x + 1u32
                    }
                } else {
                    while(x < ex1) {
                        var cov = ui_round_cov(x, y, rx, ry, rw, rh, rad)
                        if(cov != 0u8) {
                            ui_blend_cov(row + (x as size_t) * 4u, r, g, b, a, cov, opacity)
                        }
                        x = x + 1u32
                    }
                }
            }
            y = y + 1u32
        }
    }
}

func ui_raster_rounded_border(pixels : *mut u8, w : u32, h : u32, stride : u32,
                              x0 : u32, y0 : u32, x1 : u32, y1 : u32,
                              rx : float, ry : float, rw : float, rh : float,
                              radius : float, border_width : float,
                              r : u8, g : u8, b : u8, a : u8, opacity : float) {
    unsafe {
        if(pixels == null || x0 >= x1 || y0 >= y1 || stride < w * 4u32) { return }
        var ex1 = x1
        if(ex1 > w) { ex1 = w }
        var ey1 = y1
        if(ey1 > h) { ey1 = h }

        var bw = border_width
        if(bw < 0.0f) { bw = 0.0f }

        var rad = radius
        if(rad > rw * 0.5f) { rad = rw * 0.5f }
        if(rad > rh * 0.5f) { rad = rh * 0.5f }
        var fast = bw >= 1.0f && bw == floorf(bw) && rad >= 1.0f && bw < rad &&
                   rx >= 0.0f && ry >= 0.0f && rw > 0.0f && rh > 0.0f &&
                   rx + rw <= (w as float) && ry + rh <= (h as float) &&
                   rad == floorf(rad) && rx == floorf(rx) && ry == floorf(ry) &&
                   rw == floorf(rw) && rh == floorf(rh) &&
                   x0 == (rx as u32) && y0 == (ry as u32) &&
                   ex1 == ((rx + rw) as u32) && ey1 == ((ry + rh) as u32) &&
                   (rad as i32) <= 64i32
        if(fast) {
            var rr = rad as u32
            var bw_i = bw as u32
            var corner : [4096]u8
            var cornerp = &raw mut corner[0]
            var ri = rad - (bw_i as float)
            var dy = 0u32
            while(dy < rr) {
                var qy = rad - ((dy as float) + 0.5f)
                var dx = 0u32
                while(dx < rr) {
                    var qx = rad - ((dx as float) + 0.5f)
                    var d2 = qx * qx + qy * qy
                    var co = 0.5f - (d2 - rad * rad) / (2.0f * rad)
                    var covo = 0u8
                    if(co <= 0.0f) { covo = 0u8 }
                    else if(co >= 1.0f) { covo = 255u8 }
                    else { covo = (co * 255.0f) as u8 }
                    var ci = 0.5f - (d2 - ri * ri) / (2.0f * ri)
                    var covi = 0u8
                    if(ci <= 0.0f) { covi = 0u8 }
                    else if(ci >= 1.0f) { covi = 255u8 }
                    else { covi = (ci * 255.0f) as u8 }
                    var cv = 0u8
                    if(covo > covi) { cv = covo - covi }
                    cornerp[(dy * rr + dx) as size_t] = cv
                    dx = dx + 1u32
                }
                dy = dy + 1u32
            }
            var lx0 = rx as u32
            var ly0 = ry as u32
            var lx1 = lx0 + (rw as u32)
            var ly1 = ly0 + (rh as u32)
            if(rw > 2.0f * rad) {
                var sx0 = lx0 + rr
                var sx1 = lx1 - rr
                ui_raster_blend_rect(pixels, w, h, stride, sx0, ly0, sx1, ly0 + bw_i, r, g, b, a, opacity)
                ui_raster_blend_rect(pixels, w, h, stride, sx0, ly1 - bw_i, sx1, ly1, r, g, b, a, opacity)
            }
            if(rh > 2.0f * rad) {
                var sy0 = ly0 + rr
                var sy1 = ly1 - rr
                ui_raster_blend_rect(pixels, w, h, stride, lx0, sy0, lx0 + bw_i, sy1, r, g, b, a, opacity)
                ui_raster_blend_rect(pixels, w, h, stride, lx1 - bw_i, sy0, lx1, sy1, r, g, b, a, opacity)
            }
            var opc = opacity
            if(opc != opc || opc < 0.0f) { opc = 0.0f }
            if(opc > 1.0f) { opc = 1.0f }
            var opq = (opc * 255.0f) as u32
            dy = 0u32
            while(dy < rr) {
                var dx = 0u32
                while(dx < rr) {
                    var cov = cornerp[(dy * rr + dx) as size_t]
                    if(cov != 0u8) {
                        var xl = lx0 + dx
                        var xr = lx1 - 1u32 - dx
                        var yt = ly0 + dy
                        var yb = ly1 - 1u32 - dy
                        var sa0 = ((a as u32) * (cov as u32)) / 255u32
                        sa0 = (sa0 * opq) / 255u32
                        if(sa0 != 0u32) {
                            var sr0 = ((r as u32) * sa0) / 255u32
                            var sg0 = ((g as u32) * sa0) / 255u32
                            var sb0 = ((b as u32) * sa0) / 255u32
                            var ia0 = 255u32 - sa0
                            var d = pixels + (yt as size_t) * (stride as size_t) + (xl as size_t) * 4u
                            var n0 = (d[0] as u32) * ia0 + 128u32
                            var v0 = sr0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                            n0 = (d[1] as u32) * ia0 + 128u32
                            v0 = sg0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[1] = 255u8 } else { d[1] = v0 as u8 }
                            n0 = (d[2] as u32) * ia0 + 128u32
                            v0 = sb0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[2] = 255u8 } else { d[2] = v0 as u8 }
                            n0 = (d[3] as u32) * ia0 + 128u32
                            v0 = sa0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[3] = 255u8 } else { d[3] = v0 as u8 }
                            d = pixels + (yt as size_t) * (stride as size_t) + (xr as size_t) * 4u
                            n0 = (d[0] as u32) * ia0 + 128u32
                            v0 = sr0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                            n0 = (d[1] as u32) * ia0 + 128u32
                            v0 = sg0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[1] = 255u8 } else { d[1] = v0 as u8 }
                            n0 = (d[2] as u32) * ia0 + 128u32
                            v0 = sb0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[2] = 255u8 } else { d[2] = v0 as u8 }
                            n0 = (d[3] as u32) * ia0 + 128u32
                            v0 = sa0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[3] = 255u8 } else { d[3] = v0 as u8 }
                            d = pixels + (yb as size_t) * (stride as size_t) + (xl as size_t) * 4u
                            n0 = (d[0] as u32) * ia0 + 128u32
                            v0 = sr0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                            n0 = (d[1] as u32) * ia0 + 128u32
                            v0 = sg0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[1] = 255u8 } else { d[1] = v0 as u8 }
                            n0 = (d[2] as u32) * ia0 + 128u32
                            v0 = sb0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[2] = 255u8 } else { d[2] = v0 as u8 }
                            n0 = (d[3] as u32) * ia0 + 128u32
                            v0 = sa0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[3] = 255u8 } else { d[3] = v0 as u8 }
                            d = pixels + (yb as size_t) * (stride as size_t) + (xr as size_t) * 4u
                            n0 = (d[0] as u32) * ia0 + 128u32
                            v0 = sr0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                            n0 = (d[1] as u32) * ia0 + 128u32
                            v0 = sg0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[1] = 255u8 } else { d[1] = v0 as u8 }
                            n0 = (d[2] as u32) * ia0 + 128u32
                            v0 = sb0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[2] = 255u8 } else { d[2] = v0 as u8 }
                            n0 = (d[3] as u32) * ia0 + 128u32
                            v0 = sa0 + ((n0 + (n0 >> 8u32)) >> 8u32)
                            if(v0 > 255u32) { d[3] = 255u8 } else { d[3] = v0 as u8 }
                        }
                    }
                    dx = dx + 1u32
                }
                dy = dy + 1u32
            }
            return
        }

        var iw = rw - 2.0f * bw
        var ih = rh - 2.0f * bw
        if(iw < 0.0f) { iw = 0.0f }
        if(ih < 0.0f) { ih = 0.0f }
        var ir = radius - bw
        if(ir < 0.0f) { ir = 0.0f }
        var ix = rx + bw
        var iy = ry + bw

        var y = y0
        while(y < ey1) {
            var row = pixels + (y as size_t) * (stride as size_t)
            var cy = (y as float) + 0.5f
            var inner_y = iw > 0.0f && ih > 0.0f && cy >= iy + 1.0f && cy < iy + ih - 1.0f
            var corner_m = ir + 1.0f
            var near_top = cy < iy + corner_m
            var near_bottom = cy > iy + ih - corner_m
            var x = x0
            while(x < ex1) {
                var cx = (x as float) + 0.5f
                if(inner_y && cx >= ix + 1.0f && cx < ix + iw - 1.0f &&
                   !((near_top || near_bottom) &&
                     ((cx < ix + corner_m) || (cx > ix + iw - corner_m)))) {
                    x = x + 1u32
                    continue
                }
                var cov = ui_round_cov(x, y, rx, ry, rw, rh, radius)
                if(cov == 0u8) { x = x + 1u32; continue }
                var ic = ui_round_cov(x, y, ix, iy, iw, ih, ir)
                if(cov <= ic) { x = x + 1u32; continue }
                cov = cov - ic
                ui_blend_cov(row + (x as size_t) * 4u, r, g, b, a, cov, opacity)
                x = x + 1u32
            }
            y = y + 1u32
        }
    }
}

func ui_raster_copy(dst : *mut u8, dw : u32, dh : u32, dstride : u32,
                    src : *u8, sw : u32, sh : u32, sstride : u32,
                    sx : u32, sy : u32, cw : u32, ch : u32,
                    dx : u32, dy : u32) {
    unsafe {
        if(dst == null || src == null || cw == 0u32 || ch == 0u32) { return }
        if(dstride < dw * 4u32 || sstride < sw * 4u32) { return }
        if(sx + cw > sw || sy + ch > sh || dx + cw > dw || dy + ch > dh) { return }
        var y = 0u32
        while(y < ch) {
            var doff = ((dy + y) as size_t) * (dstride as size_t) + (dx as size_t) * 4u
            var soff = ((sy + y) as size_t) * (sstride as size_t) + (sx as size_t) * 4u
            memmove((dst + doff) as *mut void, (src + soff) as *void, (cw as size_t) * 4u)
            y = y + 1u32
        }
    }
}

func ui_raster_clear_rect(pixels : *mut u8, w : u32, h : u32, stride : u32,
                          x0 : u32, y0 : u32, x1 : u32, y1 : u32) {
    unsafe {
        if(pixels == null || x0 >= x1 || y0 >= y1 || stride < w * 4u32) { return }
        var cx1 = x1
        if(cx1 > w) { cx1 = w }
        var cy1 = y1
        if(cy1 > h) { cy1 = h }
        var y = y0
        while(y < cy1) {
            memset((pixels + (y as size_t) * (stride as size_t) + (x0 as size_t) * 4u) as *mut void,
                0, ((cx1 - x0) as size_t) * 4u)
            y = y + 1u32
        }
    }
}

func ui_raster_blit_offset(pixels : *mut u8, w : u32, h : u32, stride : u32,
                           x0 : u32, y0 : u32, x1 : u32, y1 : u32,
                           dx : i32, dy : i32) {
    unsafe {
        if(pixels == null || x0 >= x1 || y0 >= y1 || stride < w * 4u32) { return }
        var cx1 = x1
        if(cx1 > w) { cx1 = w }
        var cy1 = y1
        if(cy1 > h) { cy1 = h }
        var ix0 = x0 as i64
        var ix1 = cx1 as i64
        var iy0 = y0 as i64
        var iy1 = cy1 as i64
        var ix0d = ix0 + (dx as i64)
        var ix1d = ix1 + (dx as i64)
        var iy0d = iy0 + (dy as i64)
        var iy1d = iy1 + (dy as i64)
        var rx0 = ix0
        if(ix0d > rx0) { rx0 = ix0d }
        var rx1 = ix1
        if(ix1d < rx1) { rx1 = ix1d }
        var ry0 = iy0
        if(iy0d > ry0) { ry0 = iy0d }
        var ry1 = iy1
        if(iy1d < ry1) { ry1 = iy1d }
        if(rx0 >= rx1 || ry0 >= ry1) { return }
        if(dy > 0i32) {
            var y = ry1 - 1i64
            while(y >= ry0) {
                var doff = (y as size_t) * (stride as size_t) + (rx0 as size_t) * 4u
                var soff = ((y - (dy as i64)) as size_t) * (stride as size_t) + ((rx0 - (dx as i64)) as size_t) * 4u
                memmove((pixels + doff) as *mut void, (pixels + soff) as *void, ((rx1 - rx0) as size_t) * 4u)
                y = y - 1i64
            }
        } else if(dy < 0i32) {
            var y = ry0
            while(y < ry1) {
                var doff = (y as size_t) * (stride as size_t) + (rx0 as size_t) * 4u
                var soff = ((y - (dy as i64)) as size_t) * (stride as size_t) + ((rx0 - (dx as i64)) as size_t) * 4u
                memmove((pixels + doff) as *mut void, (pixels + soff) as *void, ((rx1 - rx0) as size_t) * 4u)
                y = y + 1i64
            }
        } else {
            var y = ry0
            while(y < ry1) {
                var doff = (y as size_t) * (stride as size_t) + (rx0 as size_t) * 4u
                var soff = (y as size_t) * (stride as size_t) + ((rx0 - (dx as i64)) as size_t) * 4u
                memmove((pixels + doff) as *mut void, (pixels + soff) as *void, ((rx1 - rx0) as size_t) * 4u)
                y = y + 1i64
            }
        }
    }
}

func ui_raster_to_bgra(dst : *mut u8, dstride : u32, src : *u8,
                       sw : u32, sh : u32, sstride : u32,
                       x0 : u32, y0 : u32, x1 : u32, y1 : u32) : u64 {
    unsafe {
        if(dst == null || src == null || sw == 0u32 || sh == 0u32) { return 0u64 }
        if(x0 >= x1 || y0 >= y1) { return 0u64 }
        if(x0 >= sw || y0 >= sh) { return 0u64 }
        var cx1 = x1
        if(cx1 > sw) { cx1 = sw }
        var cy1 = y1
        if(cy1 > sh) { cy1 = sh }
        if(x0 >= cx1 || y0 >= cy1) { return 0u64 }
        var row_bytes = sw as size_t * 4u
        if((sstride as size_t) < row_bytes || (dstride as size_t) < row_bytes) { return 0u64 }
        var y = y0
        var count = 0u64
        while(y < cy1) {
            var srow = src + (y as size_t) * (sstride as size_t) + (x0 as size_t) * 4u
            var drow = dst + (y as size_t) * (dstride as size_t) + (x0 as size_t) * 4u
            var x = x0
            // Swap R/B two pixels at a time in one 64-bit word. The full-frame
            // present path converts every pixel on each frame, so the byte-wise
            // loop is a visible typing cost.
            while(x < cx1 && ((((srow as size_t) | (drow as size_t)) & 7u) != 0u32)) {
                drow[0] = srow[2]
                drow[1] = srow[1]
                drow[2] = srow[0]
                drow[3] = srow[3]
                srow = srow + 4u
                drow = drow + 4u
                count = count + 1u64
                x = x + 1u32
            }
            while(x + 1u32 < cx1) {
                var sq = srow as *mut u64
                var dq = drow as *mut u64
                var d = sq[0]
                var o = (d & 0xFF00FF00FF00FF00u64) |
                        ((d & 0x000000FF000000FFu64) << 16u64) |
                        ((d & 0x00FF000000FF0000u64) >> 16u64)
                dq[0] = o
                srow = srow + 8u
                drow = drow + 8u
                count = count + 2u64
                x = x + 2u32
            }
            if(x < cx1) {
                drow[0] = srow[2]
                drow[1] = srow[1]
                drow[2] = srow[0]
                drow[3] = srow[3]
                count = count + 1u64
            }
            y = y + 1u32
        }
        return count
    }
}

// P9.7b Chemical-only image blit/sampling and two-stop gradient hot loops.
//
// Replaces the former `image_simd.c`. Allocation-free: the Chemical caller
// validates buffers/strides once and every helper preserves the former C
// re-clamping, straight-RGBA to premultiplied destination compositing, opaque
// fast path, 8192-column precompute/fallback split, gradient LUT and span fill.

@extern func floorf(v : float) : float



func img_opacity(v : float) : float {
    if(v != v || v < 0.0f) { return 0.0f }
    if(v > 1.0f) { return 1.0f }
    return v
}

func img_floor_i32(v : float) : i32 {
    return unsafe(floorf(v)) as i32
}


// Sample one source texel (clamped coordinates) and pack r|g<<8|b<<16|a<<24.
func img_sx_packed(src : *mut u8, stride : u32, ch : u32,
                   sx : float, sy : float, sw : u32, sh : u32) : u32 {
    unsafe {
        var x = img_floor_i32(sx)
        var y = img_floor_i32(sy)
        if(x < 0i32) { x = 0i32 }
        var swi = sw as i32
        if(x >= swi) { x = swi - 1i32 }
        if(y < 0i32) { y = 0i32 }
        var shi = sh as i32
        if(y >= shi) { y = shi - 1i32 }
        var p = src + (y as size_t) * (stride as size_t) + (x as size_t) * (ch as size_t)
        if(ch == 4u32) {
            return (p[0] as u32) | ((p[1] as u32) << 8u32) |
                   ((p[2] as u32) << 16u32) | ((p[3] as u32) << 24u32)
        } else if(ch == 3u32) {
            return (p[0] as u32) | ((p[1] as u32) << 8u32) |
                   ((p[2] as u32) << 16u32) | (255u32 << 24u32)
        } else if(ch == 2u32) {
            var v = p[0] as u32
            return v | (v << 8u32) | (v << 16u32) | ((p[1] as u32) << 24u32)
        }
        var v = p[0] as u32
        return v | (v << 8u32) | (v << 16u32) | (255u32 << 24u32)
    }
}

// Source-over blend of one straight pixel with the precomputed opacity byte
// `op8 = (uint32_t)(opacity * 255.0f)`.
func img_blend_op8(d : *mut u8, r : u8, g : u8, b : u8, a : u8, op8 : u32) {
    unsafe {
        var sa = a as u32
        sa = (sa * op8) / 255u32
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



// Generic float bilinear sampler used for spans wider than 8192 columns.
// Returns r|g<<8|b<<16|a<<24.
func img_bilinear_generic(src : *mut u8, stride : u32, ch : u32,
                          sw : u32, sh : u32, sx : float, sy : float) : u32 {
    unsafe {
        var x0 = img_floor_i32(sx - 0.5f)
        var y0 = img_floor_i32(sy - 0.5f)
        var fx = sx - 0.5f - (x0 as float)
        var fy = sy - 0.5f - (y0 as float)
        var p00 = img_sx_packed(src, stride, ch, x0 as float, y0 as float, sw, sh)
        var p10 = img_sx_packed(src, stride, ch, (x0 + 1i32) as float, y0 as float, sw, sh)
        var p01 = img_sx_packed(src, stride, ch, x0 as float, (y0 + 1i32) as float, sw, sh)
        var p11 = img_sx_packed(src, stride, ch, (x0 + 1i32) as float, (y0 + 1i32) as float, sw, sh)
        var r00 = (p00 & 0xFFu32) as u8
        var g00 = ((p00 >> 8u32) & 0xFFu32) as u8
        var b00 = ((p00 >> 16u32) & 0xFFu32) as u8
        var a00 = ((p00 >> 24u32) & 0xFFu32) as u8
        var r10 = (p10 & 0xFFu32) as u8
        var g10 = ((p10 >> 8u32) & 0xFFu32) as u8
        var b10 = ((p10 >> 16u32) & 0xFFu32) as u8
        var a10 = ((p10 >> 24u32) & 0xFFu32) as u8
        var r01 = (p01 & 0xFFu32) as u8
        var g01 = ((p01 >> 8u32) & 0xFFu32) as u8
        var b01 = ((p01 >> 16u32) & 0xFFu32) as u8
        var a01 = ((p01 >> 24u32) & 0xFFu32) as u8
        var r11 = (p11 & 0xFFu32) as u8
        var g11 = ((p11 >> 8u32) & 0xFFu32) as u8
        var b11 = ((p11 >> 16u32) & 0xFFu32) as u8
        var a11 = ((p11 >> 24u32) & 0xFFu32) as u8
        var fa00 = (a00 as float) / 255.0f
        var fa10 = (a10 as float) / 255.0f
        var fa01 = (a01 as float) / 255.0f
        var fa11 = (a11 as float) / 255.0f
        var fa = fa00 * (1.0f - fx) * (1.0f - fy) + fa10 * fx * (1.0f - fy) +
                 fa01 * (1.0f - fx) * fy + fa11 * fx * fy
        if(fa <= 0.0001f) { return 0u32 }
        var fr = ((r00 as float) * fa00) * (1.0f - fx) * (1.0f - fy) +
                 ((r10 as float) * fa10) * fx * (1.0f - fy) +
                 ((r01 as float) * fa01) * (1.0f - fx) * fy +
                 ((r11 as float) * fa11) * fx * fy
        var fg = ((g00 as float) * fa00) * (1.0f - fx) * (1.0f - fy) +
                 ((g10 as float) * fa10) * fx * (1.0f - fy) +
                 ((g01 as float) * fa01) * (1.0f - fx) * fy +
                 ((g11 as float) * fa11) * fx * fy
        var fb = ((b00 as float) * fa00) * (1.0f - fx) * (1.0f - fy) +
                 ((b10 as float) * fa10) * fx * (1.0f - fy) +
                 ((b01 as float) * fa01) * (1.0f - fx) * fy +
                 ((b11 as float) * fa11) * fx * fy
        var rr = (fr / fa) as u8
        var gg = (fg / fa) as u8
        var bb = (fb / fa) as u8
        var aa = (fa * 255.0f) as u8
        return (rr as u32) | ((gg as u32) << 8u32) | ((bb as u32) << 16u32) | ((aa as u32) << 24u32)
    }
}

func ui_image_blit_nearest(dst : *mut u8, dw : u32, dh : u32, dstride : u32,
                           src : *mut u8, sw : u32, sh : u32, sstride : u32,
                           ch : u32, opaque : u8,
                           sx : float, sy : float, swidth : float, sheight : float,
                           dx : float, dy : float, dwidth : float, dheight : float,
                           x0 : u32, y0 : u32, x1 : u32, y1 : u32,
                           opacity : float) : i32 {
    unsafe {
        if(dst == null || src == null || ch < 1u32 || ch > 4u32 || sw == 0u32 || sh == 0u32 ||
           dw == 0u32 || dh == 0u32 || dstride < dw * 4u32 || sstride < sw * ch) { return 0i32 }
        if(x0 >= x1 || y0 >= y1 || x1 > dw || y1 > dh) { return 0i32 }
        var op = img_opacity(opacity)
        if(op == 0.0f) { return 0i32 }
        if(opaque != 0u8 && ch == 4u32 && sw == dw && sh == dh && sx == 0.0f && sy == 0.0f &&
           swidth == (sw as float) && sheight == (sh as float) && dx == 0.0f && dy == 0.0f &&
           dwidth == (dw as float) && dheight == (dh as float) && x0 == 0u32 && y0 == 0u32 &&
           x1 == dw && y1 == dh && op == 1.0f) {
            var yy = 0u32
            while(yy < dh) {
                var doff = (yy as size_t) * (dstride as size_t)
                var soff = (yy as size_t) * (sstride as size_t)
                memcpy((dst + doff) as *mut void, (src + soff) as *void, (dw as size_t) * 4u)
                yy = yy + 1u32
            }
            return (dw * dh) as i32
        }
        var op8 = (op * 255.0f) as u32
        var y = y0
        var count : i32 = 0i32
        while(y < y1) {
            var drow = dst + (y as size_t) * (dstride as size_t)
            var x = x0
            while(x < x1) {
                var u = (((x as float) + 0.5f) - dx) / dwidth
                var v = (((y as float) + 0.5f) - dy) / dheight
                var tx = sx + u * swidth
                var ty = sy + v * sheight
                var px = img_sx_packed(src, sstride, ch, tx, ty, sw, sh)
                var a = ((px >> 24u32) & 0xFFu32) as u8
                if(a > 0u8) {
                    img_blend_op8(drow + (x as size_t) * 4u,
                        (px & 0xFFu32) as u8,
                        ((px >> 8u32) & 0xFFu32) as u8,
                        ((px >> 16u32) & 0xFFu32) as u8,
                        a, op8)
                    count = count + 1i32
                }
                x = x + 1u32
            }
            y = y + 1u32
        }
        return count
    }
}

func ui_image_blit_bilinear(dst : *mut u8, dw : u32, dh : u32, dstride : u32,
                            src : *mut u8, sw : u32, sh : u32, sstride : u32,
                            ch : u32, opaque : u8,
                            sx : float, sy : float, swidth : float, sheight : float,
                            dx : float, dy : float, dwidth : float, dheight : float,
                            x0 : u32, y0 : u32, x1 : u32, y1 : u32,
                            opacity : float) : i32 {
    unsafe {
        if(dst == null || src == null || ch < 1u32 || ch > 4u32 || sw == 0u32 || sh == 0u32 ||
           dw == 0u32 || dh == 0u32 || dstride < dw * 4u32 || sstride < sw * ch) { return 0i32 }
        if(x0 >= x1 || y0 >= y1 || x1 > dw || y1 > dh) { return 0i32 }
        var op = img_opacity(opacity)
        if(op == 0.0f) { return 0i32 }
        var op8 = (op * 255.0f) as u32
        var count : i32 = 0i32
        if(x1 - x0 > 8192u32) {
            var yy = y0
            while(yy < y1) {
                var drow = dst + (yy as size_t) * (dstride as size_t)
                var xx = x0
                while(xx < x1) {
                    var u = (((xx as float) + 0.5f) - dx) / dwidth
                    var v = (((yy as float) + 0.5f) - dy) / dheight
                    var tx = sx + u * swidth
                    var ty = sy + v * sheight
                    var px = img_bilinear_generic(src, sstride, ch, sw, sh, tx, ty)
                    var a = ((px >> 24u32) & 0xFFu32) as u8
                    if(a > 0u8) {
                        img_blend_op8(drow + (xx as size_t) * 4u,
                            (px & 0xFFu32) as u8,
                            ((px >> 8u32) & 0xFFu32) as u8,
                            ((px >> 16u32) & 0xFFu32) as u8,
                            a, op8)
                        count = count + 1i32
                    }
                    xx = xx + 1u32
                }
                yy = yy + 1u32
            }
            return count
        }
        var xstep = swidth / dwidth
        var ystep = sheight / dheight
        var ix0a : [8192]i32
        var ix1a : [8192]i32
        var wxa : [8192]i32
        var ix0p = &raw mut ix0a[0]
        var ix1p = &raw mut ix1a[0]
        var wxp = &raw mut wxa[0]
        var nx = x1 - x0
        var tx0 = sx + (((x0 as float) + 0.5f) - dx) * xstep
        var xi : u32 = 0u32
        var tx = tx0
        while(xi < nx) {
            var q = img_floor_i32(tx - 0.5f)
            var ff = tx - 0.5f - (q as float)
            var q1 = q + 1i32
            if(q < 0i32) { q = 0i32 }
            if(q1 < 0i32) { q1 = 0i32 }
            var swi = sw as i32
            if(q >= swi) { q = swi - 1i32 }
            if(q1 >= swi) { q1 = swi - 1i32 }
            ix0p[xi] = q
            ix1p[xi] = q1
            var w = (ff * 256.0f) as i32
            if(w < 0i32) { w = 0i32 }
            if(w > 256i32) { w = 256i32 }
            wxp[xi] = w
            xi = xi + 1u32
            tx = tx + xstep
        }
        var y = y0
        while(y < y1) {
            var ty = sy + (((y as float) + 0.5f) - dy) * ystep
            var iy0 = img_floor_i32(ty - 0.5f)
            var fy = ty - 0.5f - (iy0 as float)
            var iy1 = iy0 + 1i32
            if(iy0 < 0i32) { iy0 = 0i32 }
            if(iy1 < 0i32) { iy1 = 0i32 }
            var shi = sh as i32
            if(iy0 >= shi) { iy0 = shi - 1i32 }
            if(iy1 >= shi) { iy1 = shi - 1i32 }
            var wy = (fy * 256.0f) as i32
            if(wy < 0i32) { wy = 0i32 }
            if(wy > 256i32) { wy = 256i32 }
            var r0 = src + (iy0 as size_t) * (sstride as size_t)
            var r1 = src + (iy1 as size_t) * (sstride as size_t)
            var drow = dst + (y as size_t) * (dstride as size_t)
            var x = x0
            var j : u32 = 0u32
            while(x < x1) {
                var ix0 = ix0p[j]
                var ix1 = ix1p[j]
                var wx = wxp[j]
                var iwx = 256i32 - wx
                var iwy = 256i32 - wy
                var w00 = (iwx * iwy) as u32
                var w10 = (wx * iwy) as u32
                var w01 = (iwx * wy) as u32
                var w11 = (wx * wy) as u32
                var o00 = (ix0 as size_t) * 4u
                var o10 = (ix1 as size_t) * 4u
                var a00 = r0[o00 + 3u] as u32
                var a10 = r0[o10 + 3u] as u32
                var a01 = r1[o00 + 3u] as u32
                var a11 = r1[o10 + 3u] as u32
                if(opaque != 0u8 && op == 1.0f && a00 == 255u32 && a10 == 255u32 &&
                   a01 == 255u32 && a11 == 255u32) {
                    var sr = ((r0[o00] as u32) * w00 + (r0[o10] as u32) * w10 +
                              (r1[o00] as u32) * w01 + (r1[o10] as u32) * w11 + 32768u32) >> 16u32
                    var sg = ((r0[o00 + 1u] as u32) * w00 + (r0[o10 + 1u] as u32) * w10 +
                              (r1[o00 + 1u] as u32) * w01 + (r1[o10 + 1u] as u32) * w11 + 32768u32) >> 16u32
                    var sb = ((r0[o00 + 2u] as u32) * w00 + (r0[o10 + 2u] as u32) * w10 +
                              (r1[o00 + 2u] as u32) * w01 + (r1[o10 + 2u] as u32) * w11 + 32768u32) >> 16u32
                    var d = drow + (x as size_t) * 4u
                    if(sr > 255u32) { d[0] = 255u8 } else { d[0] = sr as u8 }
                    if(sg > 255u32) { d[1] = 255u8 } else { d[1] = sg as u8 }
                    if(sb > 255u32) { d[2] = 255u8 } else { d[2] = sb as u8 }
                    d[3] = 255u8
                    count = count + 1i32
                } else {
                    var sa = ((a00 * w00 + a10 * w10 + a01 * w01 + a11 * w11 + 32768u32) >> 16u32)
                    if(sa > 0u32) {
                        var sr = (((r0[o00] as u32) * a00 * w00 +
                                   (r0[o10] as u32) * a10 * w10 +
                                   (r1[o00] as u32) * a01 * w01 +
                                   (r1[o10] as u32) * a11 * w11 + 32768u32) >> 16u32)
                        var sg = (((r0[o00 + 1u] as u32) * a00 * w00 +
                                   (r0[o10 + 1u] as u32) * a10 * w10 +
                                   (r1[o00 + 1u] as u32) * a01 * w01 +
                                   (r1[o10 + 1u] as u32) * a11 * w11 + 32768u32) >> 16u32)
                        var sb = (((r0[o00 + 2u] as u32) * a00 * w00 +
                                   (r0[o10 + 2u] as u32) * a10 * w10 +
                                   (r1[o00 + 2u] as u32) * a01 * w01 +
                                   (r1[o10 + 2u] as u32) * a11 * w11 + 32768u32) >> 16u32)
                        var d = drow + (x as size_t) * 4u
                        img_blend_op8(d, (sr / sa) as u8, (sg / sa) as u8, (sb / sa) as u8, sa as u8, op8)
                        count = count + 1i32
                    }
                }
                x = x + 1u32
                j = j + 1u32
            }
            y = y + 1u32
        }
        return count
    }
}

// Two-stop opaque linear gradient fill for axis-aligned rects. The scalar
// interpolation uses the same integer mix_u8 arithmetic as the Chemical path;
// fully opaque stops can be stored directly.
func ui_gradient_linear2(dst : *mut u8, dw : u32, dh : u32, dstride : u32,
                         x0 : u32, y0 : u32, x1 : u32, y1 : u32,
                         sx : float, sy : float, ex : float, ey : float,
                         r0 : u8, g0 : u8, b0 : u8,
                         r1 : u8, g1 : u8, b1 : u8, opacity : float) : i32 {
    unsafe {
        if(dst == null || dw == 0u32 || dh == 0u32 || dstride < dw * 4u32) { return 0i32 }
        if(x0 >= x1 || y0 >= y1 || x1 > dw || y1 > dh) { return 0i32 }
        var op = img_opacity(opacity)
        if(op == 0.0f) { return 0i32 }
        var dx = ex - sx
        var dy = ey - sy
        var dd = dx * dx + dy * dy
        if(dd <= 0.000001f) { return 0i32 }
        var count : i32 = 0i32
        var lut : [256]u32
        var lutp = &raw mut lut[0]
        var li : u32 = 0u32
        while(li < 256u32) {
            var inv = 255u32 - li
            var lr = ((r0 as u32) * inv + (r1 as u32) * li + 127u32) / 255u32
            var lg = ((g0 as u32) * inv + (g1 as u32) * li + 127u32) / 255u32
            var lb = ((b0 as u32) * inv + (b1 as u32) * li + 127u32) / 255u32
            lutp[li] = lr | (lg << 8u32) | (lb << 16u32) | (255u32 << 24u32)
            li = li + 1u32
        }
        var invdd = 1.0f / dd
        var step = dx * invdd
        var op8 = (op * 255.0f) as u32
        var y = y0
        if(op == 1.0f) {
            while(y < y1) {
                var row = dst + (y as size_t) * (dstride as size_t)
                var t = ((((x0 as float) + 0.5f) - sx) * dx + (((y as float) + 0.5f) - sy) * dy) * invdd
                var x = x0
                while(x < x1) {
                    var tc = t
                    if(!(tc >= 0.0f)) { tc = 0.0f }
                    if(tc > 1.0f) { tc = 1.0f }
                    var ti = (tc * 255.0f) as u32
                    var dp = (row + (x as size_t) * 4u) as *mut u32
                    dp[0] = lutp[ti]
                    count = count + 1i32
                    t = t + step
                    x = x + 1u32
                }
                y = y + 1u32
            }
        } else {
            while(y < y1) {
                var row = dst + (y as size_t) * (dstride as size_t)
                var t = ((((x0 as float) + 0.5f) - sx) * dx + (((y as float) + 0.5f) - sy) * dy) * invdd
                var x = x0
                while(x < x1) {
                    var tc = t
                    if(!(tc >= 0.0f)) { tc = 0.0f }
                    if(tc > 1.0f) { tc = 1.0f }
                    var ti = (tc * 255.0f) as u32
                    var word = lutp[ti]
                    var rr = (word & 255u32) as u8
                    var gg = ((word >> 8u32) & 255u32) as u8
                    var bb = ((word >> 16u32) & 255u32) as u8
                    img_blend_op8(row + (x as size_t) * 4u, rr, gg, bb, 255u8, op8)
                    count = count + 1i32
                    t = t + step
                    x = x + 1u32
                }
                y = y + 1u32
            }
        }
        return count
    }


}

// Fast gradient fill for axis-aligned uniform-scale rectangles with optional
// rounded corners and no path. It mirrors gradient_stops_color's integer
// interpolation (segment LUT) and raster_blend's source-over math, but evaluates
// linear gradients incrementally and supersamples only boundary/corner pixels.
// Full-window background/glow gradients previously spent seconds in the scalar
// 4x4-per-pixel fallback.
func gd_div255(x : u32) : u32 {
    var n = x + 128u32
    return (n + (n >> 8u32)) >> 8u32
}
func gd_mix_u8_i(a : u32, b : u32, ti : u32) : u32 {
    var t = ti
    if(t > 255u32) { t = 255u32 }
    var inv = 255u32 - t
    return (a * inv + b * t + 127u32) / 255u32
}
func gd_clamp8(v : u32) : u8 {
    if(v > 255u32) { return 255u8 }
    return v as u8
}
func gd_round_inside(px : float, py : float, rectx : float, recty : float, rectw : float, recth : float, radius : float) : bool {
    var rad = radius
    if(rad < 0.0f) { rad = 0.0f }
    var lim = min32(rectw, recth) * 0.5f
    if(rad > lim) { rad = lim }
    var cx = rectx + rectw * 0.5f
    var cy = recty + recth * 0.5f
    var hx = rectw * 0.5f
    var hy = recth * 0.5f
    var qx = absf32(px - cx) - (hx - rad)
    var qy = absf32(py - cy) - (hy - rad)
    var ox = max32(qx, 0.0f)
    var oy = max32(qy, 0.0f)
    var outside = sqrt32(ox * ox + oy * oy)
    var inside = min32(max32(qx, qy), 0.0f)
    return outside + inside - rad <= 0.0f
}
func ui_gradient_rect_fast(dst : *mut u8, dw : u32, dh : u32, dstride : u32,
                           x0 : u32, y0 : u32, x1 : u32, y1 : u32,
                           mode : u32,
                           m0 : float, m3 : float, m4 : float, m5 : float,
                           gax : float, gay : float, gbx : float, gby : float,
                           rrad : float,
                           rectx : float, recty : float, rectw : float, recth : float, radius : float,
                           offs : *mut float, cols : *mut u8, count : u32,
                           opacity : float) : i32 {
    unsafe {
        if(dst == null || dw == 0u32 || dh == 0u32 || dstride < dw * 4u32) { return -1i32 }
        if(x0 >= x1 || y0 >= y1 || x1 > dw || y1 > dh) { return -1i32 }
        if(offs == null || cols == null || count == 0u32 || count > 8u32) { return -1i32 }
        if(m0 <= 0.000001f || m3 <= 0.000001f) { return -1i32 }
        // Rounded-rect coverage below assumes uniform device scaling. Plain
        // rect gradients (including elliptical radial washes authored with a
        // non-uniform scale transform) are handled for arbitrary m0/m3.
        if(radius > 0.0f && absf32(m0 - m3) > 0.0001f) { return -1i32 }
        var det = m0 * m3
        if(absf32(det) < 0.000001f) { return -1i32 }
        var op = opacity
        if(op != op || op < 0.0f) { op = 0.0f }
        if(op > 1.0f) { op = 1.0f }
        var op8 = (op * 255.0f) as u32
        if(op8 == 0u32) { return 0i32 }
        var cl_off : [8]float = zeroed<[8]float>()
        var cr : [8]u8 = zeroed<[8]u8>()
        var cg : [8]u8 = zeroed<[8]u8>()
        var cb : [8]u8 = zeroed<[8]u8>()
        var ca : [8]u8 = zeroed<[8]u8>()
        var si : u32 = 0u32
        while(si < count) {
            var of = offs[si as size_t]
            if(of < 0.0f) { of = 0.0f }
            if(of > 1.0f) { of = 1.0f }
            cl_off[si as size_t] = of
            cr[si as size_t] = cols[(si as size_t) * 4u]
            cg[si as size_t] = cols[(si as size_t) * 4u + 1u]
            cb[si as size_t] = cols[(si as size_t) * 4u + 2u]
            ca[si as size_t] = cols[(si as size_t) * 4u + 3u]
            si = si + 1u32
        }
        // Per-segment LUT: segment i-1 covers [stops[i-1], stops[i]].
        var lut : [7168]u8 = zeroed<[7168]u8>()
        var li : u32 = 1u32
        while(li < count) {
            var pa_r = gd_div255((cr[(li - 1u32) as size_t] as u32) * (ca[(li - 1u32) as size_t] as u32))
            var pa_g = gd_div255((cg[(li - 1u32) as size_t] as u32) * (ca[(li - 1u32) as size_t] as u32))
            var pa_b = gd_div255((cb[(li - 1u32) as size_t] as u32) * (ca[(li - 1u32) as size_t] as u32))
            var pa_a = ca[(li - 1u32) as size_t] as u32
            var pb_r = gd_div255((cr[li as size_t] as u32) * (ca[li as size_t] as u32))
            var pb_g = gd_div255((cg[li as size_t] as u32) * (ca[li as size_t] as u32))
            var pb_b = gd_div255((cb[li as size_t] as u32) * (ca[li as size_t] as u32))
            var pb_a = ca[li as size_t] as u32
            var ti : u32 = 0u32
            while(ti < 256u32) {
                var mr = gd_mix_u8_i(pa_r, pb_r, ti)
                var mg = gd_mix_u8_i(pa_g, pb_g, ti)
                var mb = gd_mix_u8_i(pa_b, pb_b, ti)
                var ma = gd_mix_u8_i(pa_a, pb_a, ti)
                var ur : u8 = 0u8
                var ug : u8 = 0u8
                var ub : u8 = 0u8
                if(ma != 0u32) {
                    ur = gd_clamp8((mr * 255u32 + ma / 2u32) / ma)
                    ug = gd_clamp8((mg * 255u32 + ma / 2u32) / ma)
                    ub = gd_clamp8((mb * 255u32 + ma / 2u32) / ma)
                }
                var lb = (((li - 1u32) * 256u32 + ti) * 4u32) as size_t
                lut[lb] = ur
                lut[lb + 1u] = ug
                lut[lb + 2u] = ub
                lut[lb + 3u] = ma as u8
                ti = ti + 1u32
            }
            li = li + 1u32
        }
        var is_radial = mode != 0u32
        var gdx = gbx - gax
        var gdy = gby - gay
        var gdd = gdx * gdx + gdy * gdy
        if(!is_radial && gdd <= 0.000001f) { return -1i32 }
        var first_off = cl_off[0]
        var first_r = cr[0] as u32
        var first_g = cg[0] as u32
        var first_b = cb[0] as u32
        var first_a = ca[0] as u32
        var last_idx = (count - 1u32) as size_t
        var last_r = cr[last_idx] as u32
        var last_g = cg[last_idx] as u32
        var last_b = cb[last_idx] as u32
        var last_a = ca[last_idx] as u32
        // Last t that can still contribute nonzero alpha (for radial span clipping).
        var tmax = 1.0f
        var has_any_alpha = false
        var nzi : u32 = 0u32
        while(nzi < count) {
            if(ca[nzi as size_t] != 0u8) { has_any_alpha = true }
            nzi = nzi + 1u32
        }
        if(!has_any_alpha) { return 0i32 }
        if(is_radial) {
            var lastnz : i32 = -1i32
            var mi : u32 = 0u32
            while(mi < count) {
                if(ca[mi as size_t] != 0u8) { lastnz = mi as i32 }
                mi = mi + 1u32
            }
            if(lastnz >= 0) {
                if((lastnz as u32) + 1u32 < count) {
                    var noff = cl_off[((lastnz as u32) + 1u32) as size_t]
                    var zok = true
                    var zj : u32 = (lastnz as u32) + 1u32
                    while(zj < count) {
                        if(ca[zj as size_t] != 0u8) { zok = false }
                        zj = zj + 1u32
                    }
                    if(zok) { tmax = noff }
                } else {
                    tmax = 1.0f
                }
            }
        }
        // Device-space rounded-rect geometry for interior skipping.
        var has_round = radius > 0.0f
        var drx = rectx * m0 + m4
        var dry = recty * m3 + m5
        var drw = rectw * m0
        var drh = recth * m3
        var drad = radius * m0
        var dlim = min32(drw, drh) * 0.5f
        if(drad > dlim) { drad = dlim }
        if(drad < 0.0f) { drad = 0.0f }
        var lx0 = (m3 * (((x0 as float) + 0.5f) - m4)) / det
        var dlx = m3 / det
        var step_t = (dlx * gdx) / gdd
        var count_px : i32 = 0i32
        var y = y0
        var radial_cut = is_radial && tmax < 0.99999f && rrad > 0.000001f
        var cut_r = rrad * tmax
        var cut_r2 = cut_r * cut_r
        while(y < y1) {
            var ly = (m0 * (((y as float) + 0.5f) - m5)) / det
            var row = (y as size_t) * (dstride as size_t)
            var t = 0.0f
            if(is_radial) { t = 0.0f } else { t = ((lx0 - gax) * gdx + (ly - gay) * gdy) / gdd }
            var row_x0 = x0
            var row_x1 = x1
            if(radial_cut) {
                var rdy = ly - gay
                var rem = cut_r2 - rdy * rdy
                if(rem <= 0.0f) { y = y + 1u32; continue }
                var hspan = sqrt32(rem)
                var lxf = m4 + m0 * (gax - hspan)
                var rxf = m4 + m0 * (gax + hspan)
                var lo_i = img_floor_i32(lxf - 0.5f) - 1i32
                var hi_i = img_floor_i32(rxf + 0.5f) + 2i32
                if(lo_i < x0 as i32) { lo_i = x0 as i32 }
                if(hi_i > x1 as i32) { hi_i = x1 as i32 }
                if(lo_i >= hi_i) { y = y + 1u32; continue }
                row_x0 = lo_i as u32
                row_x1 = hi_i as u32
            }
            var lx = lx0 + (((row_x0 - x0) as float) * dlx)
            var yf = y as float
            var x = row_x0
            while(x < row_x1) {
                var tcur = t
                if(is_radial) {
                    if(rrad > 0.000001f) {
                        var rx = lx - gax
                        var ry = ly - gay
                        tcur = sqrt32(rx * rx + ry * ry) / rrad
                    } else {
                        tcur = 0.0f
                    }
                }
                if(tcur < 0.0f) { tcur = 0.0f }
                if(tcur > 1.0f) { tcur = 1.0f }
                // Coverage: full interior pixels skip supersampling.
                var cov8 = 255u32
                if(has_round) {
                    var xf = x as float
                    var inside_box = xf >= drx && (xf + 1.0f) <= (drx + drw) && yf >= dry && (yf + 1.0f) <= (dry + drh)
                    var corner = false
                    if(inside_box) {
                        if(xf < drx + drad && yf < dry + drad) { corner = true }
                        else if((xf + 1.0f) > (drx + drw - drad) && yf < dry + drad) { corner = true }
                        else if(xf < drx + drad && (yf + 1.0f) > (dry + drh - drad)) { corner = true }
                        else if((xf + 1.0f) > (drx + drw - drad) && (yf + 1.0f) > (dry + drh - drad)) { corner = true }
                    }
                    if(!(inside_box && !corner)) {
                        var cov = 0u32
                        var syi : u32 = 0u32
                        while(syi < 4u32) {
                            var py = yf + ((syi as float) + 0.5f) / 4.0f
                            var lyy = (m0 * (py - m5)) / det
                            var sxi : u32 = 0u32
                            while(sxi < 4u32) {
                                var px = xf + ((sxi as float) + 0.5f) / 4.0f
                                var lxx = (m3 * (px - m4)) / det
                                if(gd_round_inside(lxx, lyy, rectx, recty, rectw, recth, radius)) { cov = cov + 1u32 }
                                sxi = sxi + 1u32
                            }
                            syi = syi + 1u32
                        }
                        if(cov == 0u32) {
                            x = x + 1u32
                            lx = lx + dlx
                            t = t + step_t
                            continue
                        }
                        cov8 = (cov * 255u32) / 16u32
                    }
                }
                var sr8 : u32 = 0u32
                var sg8 : u32 = 0u32
                var sb8 : u32 = 0u32
                var sa8 : u32 = 0u32
                if(count == 1u32 || tcur <= first_off) {
                    sr8 = first_r; sg8 = first_g; sb8 = first_b; sa8 = first_a
                } else {
                    var got = false
                    var prev_off = first_off
                    var k : u32 = 1u32
                    while(k < count) {
                        var off = cl_off[k as size_t]
                        if(tcur <= off) {
                            var span = off - prev_off
                            var u = 0.0f
                            if(span > 0.000001f) { u = (tcur - prev_off) / span }
                            var ti2 = (u * 255.0f) as u32
                            if(ti2 > 255u32) { ti2 = 255u32 }
                            var lb2 = (((k - 1u32) * 256u32 + ti2) * 4u32) as size_t
                            sr8 = lut[lb2] as u32
                            sg8 = lut[lb2 + 1u] as u32
                            sb8 = lut[lb2 + 2u] as u32
                            sa8 = lut[lb2 + 3u] as u32
                            got = true
                            break
                        }
                        prev_off = off
                        k = k + 1u32
                    }
                    if(!got) {
                        sr8 = last_r; sg8 = last_g; sb8 = last_b; sa8 = last_a
                    }
                }
                // raster_blend math with cov8 and opacity.
                var sa = (sa8 * cov8) / 255u32
                sa = (sa * op8) / 255u32
                if(sa != 0u32) {
                    var sr = (sr8 * sa) / 255u32
                    var sg = (sg8 * sa) / 255u32
                    var sb = (sb8 * sa) / 255u32
                    var idx = row + (x as size_t) * 4u
                    var dr = dst[idx] as u32
                    var dg = dst[idx + 1u] as u32
                    var db = dst[idx + 2u] as u32
                    var da = dst[idx + 3u] as u32
                    var ia = 255u32 - sa
                    var nr = sr + gd_div255(dr * ia)
                    var ng = sg + gd_div255(dg * ia)
                    var nb = sb + gd_div255(db * ia)
                    var na = sa + gd_div255(da * ia)
                    if(nr > 255u32) { nr = 255u32 }
                    if(ng > 255u32) { ng = 255u32 }
                    if(nb > 255u32) { nb = 255u32 }
                    if(na > 255u32) { na = 255u32 }
                    dst[idx] = nr as u8
                    dst[idx + 1u] = ng as u8
                    dst[idx + 2u] = nb as u8
                    dst[idx + 3u] = na as u8
                    count_px = count_px + 1i32
                }
                x = x + 1u32
                lx = lx + dlx
                t = t + step_t
            }
            y = y + 1u32
        }
        return count_px
    }
}

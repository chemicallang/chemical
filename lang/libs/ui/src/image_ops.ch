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
                        var ia = ((255u32 - sa) * op8) / 255u32
                        var d = drow + (x as size_t) * 4u
                        var n0 = (d[0] as u32) * ia + 128u32
                        var n1 = (d[1] as u32) * ia + 128u32
                        var n2 = (d[2] as u32) * ia + 128u32
                        var n3 = (d[3] as u32) * ia + 128u32
                        var v0 = (sr * op8 / 255u32) + ((n0 + (n0 >> 8u32)) >> 8u32)
                        var v1 = (sg * op8 / 255u32) + ((n1 + (n1 >> 8u32)) >> 8u32)
                        var v2 = (sb * op8 / 255u32) + ((n2 + (n2 >> 8u32)) >> 8u32)
                        var v3 = (sa * op8 / 255u32) + ((n3 + (n3 >> 8u32)) >> 8u32)
                        if(v0 > 255u32) { d[0] = 255u8 } else { d[0] = v0 as u8 }
                        if(v1 > 255u32) { d[1] = 255u8 } else { d[1] = v1 as u8 }
                        if(v2 > 255u32) { d[2] = 255u8 } else { d[2] = v2 as u8 }
                        if(v3 > 255u32) { d[3] = 255u8 } else { d[3] = v3 as u8 }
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

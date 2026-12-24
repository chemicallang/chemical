// Chemical SPIR-V effect shaders (P3.14): analytic rounded-rect/border SDF,
// 4x4-supersampled capsule line, linear/radial gradient with up to 3 stops, and
// Gaussian outer-shadow SDF. All parameters travel in a 128-byte push-constant
// block (8 vec4 members); fragment shaders read gl_FragCoord for pixel centers.
using std::vector;

// Shared layout: push[0..1] = target extent for the vertex shader.
// Fragment layout begins at push[2].

func fx_bool_true(a : &mut FxAsm) : u32 {
    return a.le(a.fzero, a.fzero)
}

// Analytic rounded coverage matching cpu ui_round_cov (raster_ops.ch).
// dx/dy are signed pixel-center offsets from the rect center; hw/hh half extent;
// rad already clamped to [0, min(hw,hh)]; fx/fy pixel center for box coverage.
func fx_round_cov(a : &mut FxAsm, dx : u32, dy : u32, cx : u32, cy : u32,
                  hw : u32, hh : u32, rad : u32, fx : u32, fy : u32) : u32 {
    var adx = a.abs(dx)
    var ady = a.abs(dy)
    // Box area overlap against the pixel square [fx-0.5,fx+0.5]x[fy-0.5,fy+0.5].
    var rx0 = a.sub(cx, hw)
    var rx1 = a.add(cx, hw)
    var ry0 = a.sub(cy, hh)
    var ry1 = a.add(cy, hh)
    var ox0 = a.max(rx0, a.sub(fx, a.fhalf))
    var ox1 = a.min(rx1, a.add(fx, a.fhalf))
    var oy0 = a.max(ry0, a.sub(fy, a.fhalf))
    var oy1 = a.min(ry1, a.add(fy, a.fhalf))
    var ow = a.max(a.sub(ox1, ox0), a.fzero)
    var oh = a.max(a.sub(oy1, oy0), a.fzero)
    var boxc = a.min(a.mul(ow, oh), a.fone)
    // Analytic corner/edge coverage.
    var qx = a.max(a.sub(adx, a.sub(hw, rad)), a.fzero)
    var qy = a.max(a.sub(ady, a.sub(hh, rad)), a.fzero)
    var qxpos = a.gt(qx, a.fzero)
    var qypos = a.gt(qy, a.fzero)
    var q2 = a.add(a.mul(qx, qx), a.mul(qy, qy))
    var r2 = a.mul(rad, rad)
    var denom = a.mul(a.ftwo, rad)
    var corner = a.sub(a.fhalf, a.div(a.sub(q2, r2), denom))
    var xedge = a.sub(a.fhalf, a.sub(qy, rad))
    var yedge = a.sub(a.fhalf, a.sub(qx, rad))
    var one = fx_bool_true(a)
    var inner = a.sel(qypos, a.sel(qxpos, corner, xedge), a.sel(qxpos, yedge, a.fone))
    var roundc = a.clamp(inner, a.fzero, a.fone)
    var is_zero = a.le(rad, a.fzero)
    return a.sel(is_zero, boxc, roundc)
}

// CPU round_contains predicate (raster.ch), used for 4x4-supersampled
// rounded gradient coverage.
func fx_round_contains(a : &mut FxAsm, px : u32, py : u32,
                       cx : u32, cy : u32, hw : u32, hh : u32, rad : u32) : u32 {
    var adx = a.abs(a.sub(px, cx))
    var ady = a.abs(a.sub(py, cy))
    var qx = a.sub(adx, a.sub(hw, rad))
    var qy = a.sub(ady, a.sub(hh, rad))
    var qxpos = a.gt(qx, a.fzero)
    var qypos = a.gt(qy, a.fzero)
    var both = a.land(qxpos, qypos)
    var onlyx = a.land(qxpos, a.lnot(qypos))
    var onlyy = a.land(a.lnot(qxpos), qypos)
    var d2 = a.add(a.mul(qx, qx), a.mul(qy, qy))
    var r2 = a.mul(rad, rad)
    var c_both = a.le(d2, r2)
    var c_x = a.le(qx, rad)
    var c_y = a.le(qy, rad)
    var always = fx_bool_true(a)
    return a.sel_bool(both, c_both, a.sel_bool(onlyx, c_x, a.sel_bool(onlyy, c_y, always)))
}

public func build_effect_vert() : SpvModule {
    var a = FxAsm.new_vertex()
    a.begin_function()
    var pos = a.load_vertex_vec2()
    var px = a.extract(pos, 0u32)
    var py = a.extract(pos, 1u32)
    var ew = a.push(0u32)
    var eh = a.push(1u32)
    var ndcx = a.fma(a.div(px, ew), a.ftwo, a.fneg_one)
    var ndcy = a.fma(a.div(py, eh), a.ftwo, a.fneg_one)
    var v = a.vcompose(ndcx, ndcy, a.fzero, a.fone)
    a.store_position(v)
    a.finish()
    return a.m
}

public func build_shape_frag() : SpvModule {
    var a = FxAsm.new_fragment()
    a.begin_function()
    var fc = a.load_frag_vec4()
    var fx = a.extract(fc, 0u32)
    var fy = a.extract(fc, 1u32)
    var cx = a.push(2u32)
    var cy = a.push(3u32)
    var hw = a.push(4u32)
    var hh = a.push(5u32)
    var tl = a.push(6u32)
    var tr = a.push(7u32)
    var br = a.push(8u32)
    var bl = a.push(9u32)
    var bw = a.push(10u32)
    var col = a.vcompose(a.push(11u32), a.push(12u32), a.push(13u32), a.push(14u32))
    var lim = a.min(hw, hh)
    var rtl = a.clamp(tl, a.fzero, lim)
    var rtr = a.clamp(tr, a.fzero, lim)
    var rbr = a.clamp(br, a.fzero, lim)
    var rbl = a.clamp(bl, a.fzero, lim)
    var dx = a.sub(fx, cx)
    var dy = a.sub(fy, cy)
    var left = a.lt(dx, a.fzero)
    var top = a.lt(dy, a.fzero)
    var rleft = a.sel(top, rtl, rbl)
    var rright = a.sel(top, rtr, rbr)
    var rad = a.sel(left, rleft, rright)
    var cov_out = fx_round_cov(&mut a, dx, dy, cx, cy, hw, hh, rad, fx, fy)
    // Border: subtract the inner rounded rect (width clamped >= 0).
    var bw0 = a.max(bw, a.fzero)
    var ihw = a.max(a.sub(hw, bw0), a.fzero)
    var ihh = a.max(a.sub(hh, bw0), a.fzero)
    var ilim = a.min(ihw, ihh)
    var irad = a.clamp(a.sub(rad, bw0), a.fzero, ilim)
    var cov_in = fx_round_cov(&mut a, dx, dy, cx, cy, ihw, ihh, irad, fx, fy)
    var diff = a.max(a.sub(cov_out, cov_in), a.fzero)
    diff = a.clamp(diff, a.fzero, a.fone)
    var is_border = a.ge(bw, a.fzero)
    var cov = a.sel(is_border, diff, cov_out)
    cov = a.clamp(cov, a.fzero, a.fone)
    var outv = a.vscale(col, cov)
    a.store_out_vec4(outv)
    a.finish()
    return a.m
}

public func build_line_frag() : SpvModule {
    var a = FxAsm.new_fragment()
    var eps = a.const_f(0.000001f)
    var offs : [4]u32 = zeroed<[4]u32>()
    offs[0] = a.const_f(0.125f)
    offs[1] = a.const_f(0.375f)
    offs[2] = a.const_f(0.625f)
    offs[3] = a.const_f(0.875f)
    var inv16 = a.const_f(0.0625f)
    a.begin_function()
    var fc = a.load_frag_vec4()
    var fx = a.extract(fc, 0u32)
    var fy = a.extract(fc, 1u32)
    var p0x = a.push(2u32)
    var p0y = a.push(3u32)
    var p1x = a.push(4u32)
    var p1y = a.push(5u32)
    var hw = a.push(6u32)
    var col = a.vcompose(a.push(7u32), a.push(8u32), a.push(9u32), a.push(10u32))
    var bx = a.sub(p1x, p0x)
    var by = a.sub(p1y, p0y)
    var bb = a.add(a.mul(bx, bx), a.mul(by, by))
    var bb_safe = a.sel(a.gt(bb, eps), bb, a.fone)
    var r2 = a.mul(hw, hw)
    var base_x = a.sub(fx, a.fhalf)
    var base_y = a.sub(fy, a.fhalf)
    var acc = a.fzero
    var sy : u32 = 0u32
    while(sy < 4u32) {
        var py = a.add(base_y, offs[sy as usize])
        var sx : u32 = 0u32
        while(sx < 4u32) {
            var px = a.add(base_x, offs[sx as usize])
            var vx = a.sub(px, p0x)
            var vy = a.sub(py, p0y)
            var dot = a.add(a.mul(vx, bx), a.mul(vy, by))
            var t = a.clamp(a.div(dot, bb_safe), a.fzero, a.fone)
            var cpx = a.add(p0x, a.mul(bx, t))
            var cpy = a.add(p0y, a.mul(by, t))
            var ex = a.sub(px, cpx)
            var ey = a.sub(py, cpy)
            var d2 = a.add(a.mul(ex, ex), a.mul(ey, ey))
            var inside = a.le(d2, r2)
            acc = a.add(acc, a.sel(inside, a.fone, a.fzero))
            sx = sx + 1u32
        }
        sy = sy + 1u32
    }
    var cov = a.mul(acc, inv16)
    var outv = a.vscale(col, cov)
    a.store_out_vec4(outv)
    a.finish()
    return a.m
}

public func build_gradient_frag() : SpvModule {
    var a = FxAsm.new_fragment()
    var eps = a.const_f(0.000001f)
    var c15 = a.const_f(1.5f)
    var c25 = a.const_f(2.5f)
    var offs : [4]u32 = zeroed<[4]u32>()
    offs[0] = a.const_f(0.125f)
    offs[1] = a.const_f(0.375f)
    offs[2] = a.const_f(0.625f)
    offs[3] = a.const_f(0.875f)
    var inv16 = a.const_f(0.0625f)
    a.begin_function()
    var fc = a.load_frag_vec4()
    var fx = a.extract(fc, 0u32)
    var fy = a.extract(fc, 1u32)
    var mode = a.push(2u32)
    var opacity = a.clamp(a.push(3u32), a.fzero, a.fone)
    var cx = a.push(4u32)
    var cy = a.push(5u32)
    var hw = a.push(6u32)
    var hh = a.push(7u32)
    var radius = a.push(8u32)
    var p0x = a.push(9u32)
    var p0y = a.push(10u32)
    var p1x = a.push(11u32)
    var p1y = a.push(12u32)
    var stop_count = a.push(13u32)
    var off0 = a.clamp(a.push(14u32), a.fzero, a.fone)
    var c0 = a.vcompose(a.push(15u32), a.push(16u32), a.push(17u32), a.push(18u32))
    var off1 = a.clamp(a.push(19u32), a.fzero, a.fone)
    var c1 = a.vcompose(a.push(20u32), a.push(21u32), a.push(22u32), a.push(23u32))
    var off2 = a.clamp(a.push(24u32), a.fzero, a.fone)
    var c2 = a.vcompose(a.push(25u32), a.push(26u32), a.push(27u32), a.push(28u32))

    // Linear gradient parameter t.
    var ldx = a.sub(p1x, p0x)
    var ldy = a.sub(p1y, p0y)
    var ldd = a.add(a.mul(ldx, ldx), a.mul(ldy, ldy))
    var ldd_safe = a.sel(a.gt(ldd, eps), ldd, a.fone)
    var ldot = a.add(a.mul(a.sub(fx, p0x), ldx), a.mul(a.sub(fy, p0y), ldy))
    var tlin = a.clamp(a.div(ldot, ldd_safe), a.fzero, a.fone)
    // Radial gradient parameter t (center p0, radius p1.x).
    var rx = a.sub(fx, p0x)
    var ry = a.sub(fy, p0y)
    var dist = a.sqrt(a.add(a.mul(rx, rx), a.mul(ry, ry)))
    var rad_ok = a.gt(p1x, eps)
    var rad_safe = a.sel(rad_ok, p1x, a.fone)
    var trad = a.clamp(a.sel(rad_ok, a.div(dist, rad_safe), a.fzero), a.fzero, a.fone)
    var is_radial = a.gt(mode, a.fhalf)
    var t = a.sel(is_radial, trad, tlin)

    var span01 = a.sub(off1, off0)
    var safe01 = a.sel(a.gt(span01, eps), span01, a.fone)
    var u01 = a.clamp(a.div(a.sub(t, off0), safe01), a.fzero, a.fone)
    var c01 = a.vmix(c0, c1, a.vcompose(u01, u01, u01, u01))
    var span12 = a.sub(off2, off1)
    var safe12 = a.sel(a.gt(span12, eps), span12, a.fone)
    var u12 = a.clamp(a.div(a.sub(t, off1), safe12), a.fzero, a.fone)
    var c12 = a.vmix(c1, c2, a.vcompose(u12, u12, u12, u12))
    var le0 = a.le(t, off0)
    var le1 = a.le(t, off1)
    var le2 = a.le(t, off2)
    var pick3 = a.vsel(le0, c0, a.vsel(le1, c01, a.vsel(le2, c12, c2)))
    var pick2 = a.vsel(le0, c0, a.vsel(le1, c01, c1))
    var color = a.vsel(a.le(stop_count, c15), c0, a.vsel(a.le(stop_count, c25), pick2, pick3))

    // Shape coverage: radius <= 0 => full rect quad; radius > 0 => 4x4
    // round_contains supersampling matching cpu draw_gradient.
    var cov = a.fone
    var is_round = a.gt(radius, a.fzero)
    if(true) {
        // Always emit the sampling path and select, so the shader has no
        // control flow differences between radius 0 and > 0.
        var clim = a.min(hw, hh)
        var rad = a.clamp(radius, a.fzero, clim)
        var base_x = a.sub(fx, a.fhalf)
        var base_y = a.sub(fy, a.fhalf)
        var acc = a.fzero
        var sy : u32 = 0u32
        while(sy < 4u32) {
            var py = a.add(base_y, offs[sy as usize])
            var sx : u32 = 0u32
            while(sx < 4u32) {
                var px = a.add(base_x, offs[sx as usize])
                var ins = fx_round_contains(&mut a, px, py, cx, cy, hw, hh, rad)
                acc = a.add(acc, a.sel(ins, a.fone, a.fzero))
                sx = sx + 1u32
            }
            sy = sy + 1u32
        }
        cov = a.sel(is_round, a.mul(acc, inv16), a.fone)
    }
    var alpha_scale = a.mul(cov, opacity)
    var outv = a.vscale(color, alpha_scale)
    a.store_out_vec4(outv)
    a.finish()
    return a.m
}

public func build_shadow_frag() : SpvModule {
    var a = FxAsm.new_fragment()
    var eps = a.const_f(0.0001f)
    var sqrt2 = a.const_f(1.41421356f)
    var c0 = a.const_f(0.0705230784f)
    var c1 = a.const_f(0.0422820123f)
    var c2 = a.const_f(0.0092705272f)
    var c3 = a.const_f(0.0001520143f)
    var c4 = a.const_f(0.0002765672f)
    var c5 = a.const_f(0.0000430638f)
    a.begin_function()
    var fc = a.load_frag_vec4()
    var fx = a.extract(fc, 0u32)
    var fy = a.extract(fc, 1u32)
    var cx = a.push(2u32)
    var cy = a.push(3u32)
    var hx = a.push(4u32)
    var hy = a.push(5u32)
    var rad = a.push(6u32)
    var sigma = a.push(7u32)
    var col = a.vcompose(a.push(8u32), a.push(9u32), a.push(10u32), a.push(11u32))
    var adx = a.abs(a.sub(fx, cx))
    var ady = a.abs(a.sub(fy, cy))
    var qx = a.sub(adx, a.sub(hx, rad))
    var qy = a.sub(ady, a.sub(hy, rad))
    var ox = a.max(qx, a.fzero)
    var oy = a.max(qy, a.fzero)
    var outside = a.sqrt(a.add(a.mul(ox, ox), a.mul(oy, oy)))
    var inside = a.min(a.max(qx, qy), a.fzero)
    var sdf = a.sub(a.add(outside, inside), rad)
    // shadow_coverage(sdf, sigma): Gaussian CDF via A&S 7.1.27 erf.
    var is_small = a.le(sigma, eps)
    var sigma_safe = a.sel(is_small, a.fone, sigma)
    var x = a.div(a.neg(sdf), a.mul(sigma_safe, sqrt2))
    var ax = a.abs(x)
    var p = c5
    p = a.fma(ax, p, c4)
    p = a.fma(ax, p, c3)
    p = a.fma(ax, p, c2)
    p = a.fma(ax, p, c1)
    p = a.fma(ax, p, c0)
    p = a.fma(ax, p, a.fone)
    var p2 = a.mul(p, p)
    var p4 = a.mul(p2, p2)
    var p8 = a.mul(p4, p4)
    var p16 = a.mul(p8, p8)
    var er = a.sub(a.fone, a.div(a.fone, p16))
    er = a.sel(a.lt(x, a.fzero), a.neg(er), er)
    var cov = a.clamp(a.add(a.fhalf, a.mul(a.fhalf, er)), a.fzero, a.fone)
    var sharp = a.sel(a.le(sdf, a.fzero), a.fone, a.fzero)
    cov = a.sel(is_small, sharp, cov)
    var outv = a.vscale(col, cov)
    a.store_out_vec4(outv)
    a.finish()
    return a.m
}

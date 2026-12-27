// Benchmark-local safe-tier WebP VP8L lossless decoder (RIFF/VP8L header,
// canonical prefix codes with simple/normal lengths, meta prefix groups,
// LZ77 + distance map, color cache, color-indexing/predictor/color/
// subtract-green inverse transforms) plus digest helpers. Safe buffers only.

using namespace std;

const VP8L_CL_ORDER : [19]int = [17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]

const VP8L_DIST_X : [120]int = [0, 1, 1, -1, 0, 2, 1, -1, 2, -2, 2, -2, 0, 3, 1, -1, 3, -3, 2, -2, 3, -3, 0, 4, 1, -1, 4, -4, 3, -3, 2, -2, 4, -4, 0, 3, -3, 4, -4, 5, 1, -1, 5, -5, 2, -2, 5, -5, 4, -4, 3, -3, 5, -5, 0, 6, 1, -1, 6, -6, 2, -2, 6, -6, 4, -4, 5, -5, 3, -3, 6, -6, 0, 7, 1, -1, 5, -5, 7, -7, 4, -4, 6, -6, 2, -2, 7, -7, 3, -3, 7, -7, 5, -5, 6, -6, 8, 4, -4, 7, -7, 8, 8, 6, -6, 8, 5, -5, 7, -7, 8, 6, -6, 7, -7, 8, 7, -7, 8, 8]

const VP8L_DIST_Y : [120]int = [1, 0, 1, 1, 2, 0, 2, 2, 1, 1, 2, 2, 3, 0, 3, 3, 1, 1, 3, 3, 2, 2, 4, 0, 4, 4, 1, 1, 3, 3, 4, 4, 2, 2, 5, 4, 4, 3, 3, 0, 5, 5, 1, 1, 5, 5, 2, 2, 4, 4, 5, 5, 3, 3, 6, 0, 6, 6, 1, 1, 6, 6, 2, 2, 5, 5, 4, 4, 6, 6, 3, 3, 7, 0, 7, 7, 5, 5, 1, 1, 6, 6, 4, 4, 7, 7, 2, 2, 7, 7, 3, 3, 6, 6, 5, 5, 0, 7, 7, 4, 4, 1, 2, 6, 6, 3, 7, 7, 5, 5, 4, 7, 7, 6, 6, 5, 7, 7, 6, 7]

struct Vp8lImage {
    var width : int
    var height : int
    var channels : int
    var pixels : vector<u8>
}

struct Vp8lRaw {
    var width : size_t
    var height : size_t
    var pixels : vector<u32>
}

struct Vp8lBitState {
    var pos : size_t
    var end : size_t
    var bitbuf : u32
    var nbits : u32
    var failed : bool
}

struct Vp8lHuffSet {
    var counts : vector<u32>
    var symbols : vector<u16>
    var maxbits : vector<u32>
    var single : vector<i32>
    var symoff : vector<size_t>
}


func vp8l_fill(st : &mut Vp8lBitState, data : &vector<u8>, need : u32) {
    while(st.nbits < need && st.pos < st.end) {
        st.bitbuf = st.bitbuf | ((data.at(st.pos) as u32) << st.nbits)
        st.pos += 1u
        st.nbits += 8u32
    }
}

func vp8l_read_bits(st : &mut Vp8lBitState, data : &vector<u8>, n : u32) : u32 {
    if(n == 0u32) { return 0u32 }
    vp8l_fill(st, data, n)
    if(st.nbits < n) {
        st.failed = true
        return 0u32
    }
    var mask = (1u32 << n) - 1u32
    var v = st.bitbuf & mask
    st.bitbuf = st.bitbuf >> n
    st.nbits -= n
    return v
}

func vp8l_build_huff(lengths : &vector<u8>, alphabet : size_t,
                     hs : &mut Vp8lHuffSet) : size_t {
    var counts = vector<u32>()
    counts.resize(16u)
    var maxb : u32 = 0u32
    var nonzero : size_t = 0u
    var last : i32 = 0
    var i : size_t = 0u
    while(i < alphabet) {
        var l = lengths.at(i) as u32
        if(l > 15u32) { l = 15u32 }
        if(l > 0u32) {
            counts.set(l as size_t, counts.at(l as size_t) + 1u32)
            if(l > maxb) { maxb = l }
            nonzero += 1u
            last = i as i32
        }
        i += 1u
    }
    var tbl = hs.maxbits.size()
    i = 0u
    while(i < 16u) {
        hs.counts.push(counts.at(i))
        i += 1u
    }
    var off = hs.symbols.size()
    if(nonzero == 0u) { hs.single.push(0) }
    else if(nonzero == 1u) { hs.single.push(last) }
    else { hs.single.push(-1) }
    var l2 : u32 = 1u32
    while(l2 <= 15u32) {
        i = 0u
        while(i < alphabet) {
            if((lengths.at(i) as u32) == l2) {
                hs.symbols.push(i as u16)
            }
            i += 1u
        }
        l2 += 1u32
    }
    hs.maxbits.push(maxb)
    hs.symoff.push(off)
    return tbl
}

func vp8l_huff_decode(st : &mut Vp8lBitState, data : &vector<u8>,
                      hs : &Vp8lHuffSet, tbl : size_t) : i32 {
    var sg = hs.single.at(tbl)
    if(sg >= 0) { return sg }
    var maxb = hs.maxbits.at(tbl)
    var code : u32 = 0u32
    var first : u32 = 0u32
    var index : u32 = 0u32
    var len : u32 = 1u32
    while(len <= maxb) {
        var bit = vp8l_read_bits(st, data, 1u32)
        if(st.failed) { return 0 }
        code = (code << 1u32) | bit
        var cnt = hs.counts.at(tbl * 16u + (len as size_t))
        if(code >= first && (code - first) < cnt) {
            return hs.symbols.at(hs.symoff.at(tbl) +
                                 (index + (code - first)) as size_t) as i32
        }
        index += cnt
        first = (first + cnt) << 1u32
        len += 1u32
    }
    st.failed = true
    return 0
}

func vp8l_read_huff(st : &mut Vp8lBitState, data : &vector<u8>,
                    alphabet : size_t, hs : &mut Vp8lHuffSet) : size_t {
    var simple = vp8l_read_bits(st, data, 1u32)
    var lens = vector<u8>()
    lens.resize(alphabet)
    if(simple != 0u32) {
        var num = vp8l_read_bits(st, data, 1u32) + 1u32
        var is8 = vp8l_read_bits(st, data, 1u32)
        var sbits = 1u32 + 7u32 * is8
        var s0 = vp8l_read_bits(st, data, sbits)
        if((s0 as size_t) < alphabet) { lens.set(s0 as size_t, 1u8) }
        if(num == 2u32) {
            var s1 = vp8l_read_bits(st, data, 8u32)
            if((s1 as size_t) < alphabet) { lens.set(s1 as size_t, 1u8) }
        }
        return vp8l_build_huff(&lens, alphabet, hs)
    }
    var ncl = vp8l_read_bits(st, data, 4u32) + 4u32
    var cl_len = vector<u8>()
    cl_len.resize(19u)
    var i : u32 = 0u32
    while(i < ncl) {
        var oi = VP8L_CL_ORDER[i as size_t] as size_t
        cl_len.set(oi, vp8l_read_bits(st, data, 3u32) as u8)
        i += 1u32
    }
    var cl_tbl = vp8l_build_huff(&cl_len, 19u, hs)
    var maxsym : size_t = alphabet
    var flag = vp8l_read_bits(st, data, 1u32)
    if(flag != 0u32) {
        var nbits = 2u32 + 2u32 * vp8l_read_bits(st, data, 3u32)
        var ms = 2u32 + vp8l_read_bits(st, data, nbits)
        if(ms as size_t > alphabet) {
            st.failed = true
            return cl_tbl
        }
        maxsym = ms as size_t
    }
    var idx : size_t = 0u
    var prev : u8 = 8u8
    while(idx < maxsym && !st.failed) {
        var sym = vp8l_huff_decode(st, data, hs, cl_tbl)
        if(st.failed) { break }
        if(sym < 16) {
            lens.set(idx, sym as u8)
            if(sym != 0) { prev = sym as u8 }
            idx += 1u
        } else if(sym == 16) {
            var rep = 3u32 + vp8l_read_bits(st, data, 2u32)
            var r : u32 = 0u32
            while(r < rep) {
                lens.set(idx, prev)
                idx += 1u
                r += 1u32
            }
        } else if(sym == 17) {
            var rep = 3u32 + vp8l_read_bits(st, data, 3u32)
            idx += rep as size_t
        } else {
            var rep = 11u32 + vp8l_read_bits(st, data, 7u32)
            idx += rep as size_t
        }
    }
    if(idx > maxsym) { st.failed = true }
    return vp8l_build_huff(&lens, alphabet, hs)
}

func vp8l_prefix_value(st : &mut Vp8lBitState, data : &vector<u8>, code : u32) : u32 {
    if(code < 4u32) { return code + 1u32 }
    var extra = (code - 2u32) >> 1u32
    var offset = (2u32 + (code & 1u32)) << extra
    return offset + vp8l_read_bits(st, data, extra) + 1u32
}

func vp8l_cache_insert(cache : &mut vector<u32>, bits : u32, px : u32) {
    if(cache.size() == 0u) { return }
    var idx = ((0x1e35a7bdu32 * px) >> (32u32 - bits)) as size_t
    cache.set(idx, px)
}

func vp8l_decode_stream(st : &mut Vp8lBitState, data : &vector<u8>,
                        width : size_t, height : size_t, level0 : bool,
                        out : &mut Vp8lRaw) : bool {
    if(width == 0u || height == 0u) { return false }
    var total = width * height
    if(total > 100000000u) { return false }
    var cache_bits : u32 = 0u32
    var cache_size : size_t = 0u
    if(vp8l_read_bits(st, data, 1u32) != 0u32) {
        cache_bits = vp8l_read_bits(st, data, 4u32)
        if(cache_bits < 1u32 || cache_bits > 11u32) {
            st.failed = true
            return false
        }
        cache_size = (1u32 << cache_bits) as size_t
    }
    var cache = vector<u32>()
    if(cache_size > 0u) { cache.resize(cache_size) }
    var use_meta : u32 = 0u32
    var prefix_bits : u32 = 0u32
    var meta_w : size_t = 0u
    var meta = Vp8lRaw { width : 0u, height : 0u, pixels : vector<u32>() }
    var num_groups : size_t = 1u
    if(level0) {
        use_meta = vp8l_read_bits(st, data, 1u32)
        if(use_meta != 0u32) {
            prefix_bits = vp8l_read_bits(st, data, 3u32) + 2u32
            var bs : size_t = 1u
            var q : u32 = 0u32
            while(q < prefix_bits) { bs *= 2u; q += 1u32 }
            meta_w = (width + bs - 1u) / bs
            var meta_h = (height + bs - 1u) / bs
            if(!vp8l_decode_stream(st, data, meta_w, meta_h, false, &mut meta)) {
                return false
            }
            var max_meta : u32 = 0u32
            var mi : size_t = 0u
            while(mi < meta.pixels.size()) {
                var mp = meta.pixels.at(mi)
                var code = (mp >> 8u32) & 0xFFFFu32
                if(code > max_meta) { max_meta = code }
                mi += 1u
            }
            num_groups = (max_meta as size_t) + 1u
            if(num_groups > 1024u) { return false }
        }
    }
    var hs = Vp8lHuffSet {
        counts : vector<u32>(),
        symbols : vector<u16>(),
        maxbits : vector<u32>(),
        single : vector<i32>(),
        symoff : vector<size_t>()
    }
    var table_ids = vector<size_t>()
    if(!table_ids.try_reserve(num_groups * 5u)) { return false }
    var gi : size_t = 0u
    while(gi < num_groups && !st.failed) {
        var t0 = vp8l_read_huff(st, data, 256u + 24u + cache_size, &mut hs)
        table_ids.push(t0)
        var t1 = vp8l_read_huff(st, data, 256u, &mut hs)
        table_ids.push(t1)
        var t2 = vp8l_read_huff(st, data, 256u, &mut hs)
        table_ids.push(t2)
        var t3 = vp8l_read_huff(st, data, 256u, &mut hs)
        table_ids.push(t3)
        var t4 = vp8l_read_huff(st, data, 40u, &mut hs)
        table_ids.push(t4)
        gi += 1u
    }
    if(st.failed) { return false }

    out.width = width
    out.height = height
    out.pixels.clear()
    out.pixels.resize(total)
    var pos : size_t = 0u
    var x : size_t = 0u
    var y : size_t = 0u
    while(pos < total && !st.failed) {
        var g : size_t = 0u
        if(use_meta != 0u32) {
            var mpos = (y >> (prefix_bits as size_t)) * meta_w + (x >> (prefix_bits as size_t))
            var mp = meta.pixels.at(mpos)
            var code = ((mp >> 8u32) & 0xFFFFu32) as size_t
            if(code >= num_groups) {
                st.failed = true
                break
            }
            g = code
        }
        var base = g * 5u
        var s = vp8l_huff_decode(st, data, &hs, table_ids.at(base))
        if(st.failed) { break }
        if(s < 256) {
            var r = vp8l_huff_decode(st, data, &hs, table_ids.at(base + 1u))
            var b = vp8l_huff_decode(st, data, &hs, table_ids.at(base + 2u))
            var a = vp8l_huff_decode(st, data, &hs, table_ids.at(base + 3u))
            if(st.failed) { break }
            var px = (((a as u32) & 0xFFu32) << 24u32) |
                     (((r as u32) & 0xFFu32) << 16u32) |
                     (((s as u32) & 0xFFu32) << 8u32) |
                     ((b as u32) & 0xFFu32)
            out.pixels.set(pos, px)
            vp8l_cache_insert(&mut cache, cache_bits, px)
            pos += 1u
            x += 1u
            if(x == width) { x = 0u; y += 1u }
        } else if(s < 280) {
            var length = vp8l_prefix_value(st, data, (s - 256) as u32)
            var dsym = vp8l_huff_decode(st, data, &hs, table_ids.at(base + 4u))
            if(st.failed) { break }
            var dcode = vp8l_prefix_value(st, data, dsym as u32)
            if(st.failed) { break }
            var dist : i64 = 0i64
            if(dcode > 120u32) {
                dist = (dcode - 120u32) as i64
            } else {
                var di = (dcode - 1u32) as size_t
                var xi = VP8L_DIST_X[di] as i64
                var yi = VP8L_DIST_Y[di] as i64
                dist = xi + yi * (width as i64)
                if(dist < 1i64) { dist = 1i64 }
            }
            if(dist < 1i64 || dist > (pos as i64)) {
                st.failed = true
                break
            }
            var dup = dist as size_t
            var k : u32 = 0u32
            while(k < length) {
                if(pos >= total) {
                    st.failed = true
                    break
                }
                var px = out.pixels.at(pos - dup)
                out.pixels.set(pos, px)
                vp8l_cache_insert(&mut cache, cache_bits, px)
                pos += 1u
                x += 1u
                if(x == width) { x = 0u; y += 1u }
                k += 1u32
            }
        } else {
            var ci = (s - 280) as size_t
            if(ci >= cache_size) {
                st.failed = true
                break
            }
            var px = cache.at(ci)
            out.pixels.set(pos, px)
            vp8l_cache_insert(&mut cache, cache_bits, px)
            pos += 1u
            x += 1u
            if(x == width) { x = 0u; y += 1u }
        }
    }
    if(st.failed || pos != total) { return false }
    return true
}

func vp8l_abs(v : i32) : i32 {
    if(v < 0) { return -v }
    return v
}

func vp8l_clampch(v : i32) : i32 {
    if(v < 0) { return 0 }
    if(v > 255) { return 255 }
    return v
}

func vp8l_avg2(a : i32, b : i32) : i32 {
    return (a + b) >> 1
}

func vp8l_ashr5(v : i32) : i32 {
    if(v >= 0) { return v >> 5 }
    return -(((-v) + 31) >> 5)
}

func vp8l_s8(v : u32) : i32 {
    var x = (v & 0xFFu32) as i32
    if(x >= 128) { return x - 256 }
    return x
}

func vp8l_predictor_inv(raw : &mut Vp8lRaw, bits : u32, modes : &vector<u32>) : bool {
    var w = raw.width
    var h = raw.height
    if(w == 0u || h == 0u) { return false }
    var bs : size_t = 1u
    var q : u32 = 0u32
    while(q < bits) { bs *= 2u; q += 1u32 }
    var tw = (w + bs - 1u) / bs
    var y : size_t = 0u
    while(y < h) {
        var x : size_t = 0u
        while(x < w) {
            var i = y * w + x
            var res = raw.pixels.at(i)
            var ra = ((res >> 24u32) & 0xFFu32) as i32
            var rr = ((res >> 16u32) & 0xFFu32) as i32
            var rg = ((res >> 8u32) & 0xFFu32) as i32
            var rb = (res & 0xFFu32) as i32
            var pa = 0
            var pr = 0
            var pg = 0
            var pb = 0
            if(x == 0u && y == 0u) {
                pa = 255
            } else if(y == 0u) {
                var p = raw.pixels.at(i - 1u)
                pa = ((p >> 24u32) & 0xFFu32) as i32
                pr = ((p >> 16u32) & 0xFFu32) as i32
                pg = ((p >> 8u32) & 0xFFu32) as i32
                pb = (p & 0xFFu32) as i32
            } else if(x == 0u) {
                var p = raw.pixels.at(i - w)
                pa = ((p >> 24u32) & 0xFFu32) as i32
                pr = ((p >> 16u32) & 0xFFu32) as i32
                pg = ((p >> 8u32) & 0xFFu32) as i32
                pb = (p & 0xFFu32) as i32
            } else {
                var mode_pix = modes.at((y >> (bits as size_t)) * tw +
                                          (x >> (bits as size_t)))
                var mode = ((mode_pix >> 8u32) & 0xFFu32) as i32
                var lp = raw.pixels.at(i - 1u)
                var tp = raw.pixels.at(i - w)
                var tlp = raw.pixels.at(i - w - 1u)
                var trp = raw.pixels.at(i - w + 1u)
                if(x + 1u >= w) { trp = raw.pixels.at(y * w) }
                var la = ((lp >> 24u32) & 0xFFu32) as i32
                var lr = ((lp >> 16u32) & 0xFFu32) as i32
                var lg = ((lp >> 8u32) & 0xFFu32) as i32
                var lb = (lp & 0xFFu32) as i32
                var ta = ((tp >> 24u32) & 0xFFu32) as i32
                var trr = ((tp >> 16u32) & 0xFFu32) as i32
                var tg = ((tp >> 8u32) & 0xFFu32) as i32
                var tb = (tp & 0xFFu32) as i32
                var tla = ((tlp >> 24u32) & 0xFFu32) as i32
                var tlr = ((tlp >> 16u32) & 0xFFu32) as i32
                var tlg = ((tlp >> 8u32) & 0xFFu32) as i32
                var tlb = (tlp & 0xFFu32) as i32
                var tra = ((trp >> 24u32) & 0xFFu32) as i32
                var trr2 = ((trp >> 16u32) & 0xFFu32) as i32
                var trg = ((trp >> 8u32) & 0xFFu32) as i32
                var trb = (trp & 0xFFu32) as i32
                pa = la
                pr = lr
                pg = lg
                pb = lb
                if(mode == 0) {
                    pa = 255; pr = 0; pg = 0; pb = 0
                } else if(mode == 1) {
                    // L
                } else if(mode == 2) {
                    pa = ta; pr = trr; pg = tg; pb = tb
                } else if(mode == 3) {
                    pa = tra; pr = trr2; pg = trg; pb = trb
                } else if(mode == 4) {
                    pa = tla; pr = tlr; pg = tlg; pb = tlb
                } else if(mode == 5) {
                    pa = vp8l_avg2(vp8l_avg2(la, tra), ta)
                    pr = vp8l_avg2(vp8l_avg2(lr, trr2), trr)
                    pg = vp8l_avg2(vp8l_avg2(lg, trg), tg)
                    pb = vp8l_avg2(vp8l_avg2(lb, trb), tb)
                } else if(mode == 6) {
                    pa = vp8l_avg2(la, tla); pr = vp8l_avg2(lr, tlr)
                    pg = vp8l_avg2(lg, tlg); pb = vp8l_avg2(lb, tlb)
                } else if(mode == 7) {
                    pa = vp8l_avg2(la, ta); pr = vp8l_avg2(lr, trr)
                    pg = vp8l_avg2(lg, tg); pb = vp8l_avg2(lb, tb)
                } else if(mode == 8) {
                    pa = vp8l_avg2(tla, ta); pr = vp8l_avg2(tlr, trr)
                    pg = vp8l_avg2(tlg, tg); pb = vp8l_avg2(tlb, tb)
                } else if(mode == 9) {
                    pa = vp8l_avg2(ta, tra); pr = vp8l_avg2(trr, trr2)
                    pg = vp8l_avg2(tg, trg); pb = vp8l_avg2(tb, trb)
                } else if(mode == 10) {
                    pa = vp8l_avg2(vp8l_avg2(la, tla), vp8l_avg2(ta, tra))
                    pr = vp8l_avg2(vp8l_avg2(lr, tlr), vp8l_avg2(trr, trr2))
                    pg = vp8l_avg2(vp8l_avg2(lg, tlg), vp8l_avg2(tg, trg))
                    pb = vp8l_avg2(vp8l_avg2(lb, tlb), vp8l_avg2(tb, trb))
                } else if(mode == 11) {
                    var pA = la + ta - tla
                    var pR = lr + trr - tlr
                    var pG = lg + tg - tlg
                    var pB = lb + tb - tlb
                    var pL = vp8l_abs(pA - la) + vp8l_abs(pR - lr) +
                             vp8l_abs(pG - lg) + vp8l_abs(pB - lb)
                    var pT = vp8l_abs(pA - ta) + vp8l_abs(pR - trr) +
                             vp8l_abs(pG - tg) + vp8l_abs(pB - tb)
                    if(pL < pT) {
                        pa = la; pr = lr; pg = lg; pb = lb
                    } else {
                        pa = ta; pr = trr; pg = tg; pb = tb
                    }
                } else if(mode == 12) {
                    pa = vp8l_clampch(la + ta - tla)
                    pr = vp8l_clampch(lr + trr - tlr)
                    pg = vp8l_clampch(lg + tg - tlg)
                    pb = vp8l_clampch(lb + tb - tlb)
                } else {
                    var aa = (la + ta) >> 1
                    var rr2 = (lr + trr) >> 1
                    var gg = (lg + tg) >> 1
                    var bb = (lb + tb) >> 1
                    pa = vp8l_clampch(aa + (aa - tla) / 2)
                    pr = vp8l_clampch(rr2 + (rr2 - tlr) / 2)
                    pg = vp8l_clampch(gg + (gg - tlg) / 2)
                    pb = vp8l_clampch(bb + (bb - tlb) / 2)
                }
            }
            var oa = ((ra + pa) & 255) as u32
            var orr = ((rr + pr) & 255) as u32
            var og = ((rg + pg) & 255) as u32
            var ob = ((rb + pb) & 255) as u32
            raw.pixels.set(i, (oa << 24u32) | (orr << 16u32) | (og << 8u32) | ob)
            x += 1u
        }
        y += 1u
    }
    return true
}

func vp8l_color_inv(raw : &mut Vp8lRaw, bits : u32, ctes : &vector<u32>) : bool {
    var w = raw.width
    var h = raw.height
    if(w == 0u || h == 0u) { return false }
    var bs : size_t = 1u
    var q : u32 = 0u32
    while(q < bits) { bs *= 2u; q += 1u32 }
    var tw = (w + bs - 1u) / bs
    var y : size_t = 0u
    while(y < h) {
        var by = y >> (bits as size_t)
        var x : size_t = 0u
        while(x < w) {
            var cte = ctes.at(by * tw + (x >> (bits as size_t)))
            var gtr = vp8l_s8(cte)
            var gtb = vp8l_s8(cte >> 8u32)
            var rtb = vp8l_s8(cte >> 16u32)
            var i = y * w + x
            var p = raw.pixels.at(i)
            var r = ((p >> 16u32) & 0xFFu32) as i32
            var g = ((p >> 8u32) & 0xFFu32) as i32
            var b = (p & 0xFFu32) as i32
            var sg = vp8l_s8(g as u32)
            var r2 = (r + vp8l_ashr5(gtr * sg)) & 255
            var b2 = (b + vp8l_ashr5(gtb * sg) +
                      vp8l_ashr5(rtb * vp8l_s8(r2 as u32))) & 255
            var a = p & 0xFF000000u32
            raw.pixels.set(i, a | ((r2 as u32) << 16u32) |
                           (((g as u32) & 0xFFu32) << 8u32) | (b2 as u32))
            x += 1u
        }
        y += 1u
    }
    return true
}

func vp8l_subgreen_inv(raw : &mut Vp8lRaw) {
    var i : size_t = 0u
    while(i < raw.pixels.size()) {
        var p = raw.pixels.at(i)
        var a = p & 0xFF000000u32
        var r = ((p >> 16u32) & 0xFFu32) as u32
        var g = (p >> 8u32) & 0xFFu32
        var b = p & 0xFFu32
        r = (r + g) & 0xFFu32
        b = (b + g) & 0xFFu32
        raw.pixels.set(i, a | (r << 16u32) | (g << 8u32) | b)
        i += 1u
    }
}

func vp8l_index_inv(raw : &mut Vp8lRaw, width_bits : u32, colors : size_t,
                    xsize : size_t, palette : &vector<u32>) : bool {
    var wb = width_bits
    var outw = xsize
    var h = raw.height
    var inw = raw.width
    var packed_per : size_t = 1u
    var q : u32 = 0u32
    while(q < wb) { packed_per *= 2u; q += 1u32 }
    var bits_per : u32 = 8u32 >> wb
    var mask = (1u32 << bits_per) - 1u32
    var out = vector<u32>()
    if(outw == 0u || h == 0u) { return false }
    out.resize(outw * h)
    var y : size_t = 0u
    while(y < h) {
        var x : size_t = 0u
        while(x < outw) {
            var p = raw.pixels.at(y * inw + (x >> (wb as size_t)))
            var g = (p >> 8u32) & 0xFFu32
            var sh = (((x & (packed_per - 1u)) * (bits_per as size_t)) as u32)
            var idx = (g >> sh) & mask
            var px : u32 = 0u32
            if((idx as size_t) < colors) {
                px = palette.at(idx as size_t)
            }
            out.set(y * outw + x, px)
            x += 1u
        }
        y += 1u
    }
    raw.pixels = out
    raw.width = outw
    return true
}

func vp8l_decode(data : &vector<u8>, img : &mut Vp8lImage) : bool {
    if(data.size() < 21u) { return false }
    if(data.at(0u) != 0x52u8 || data.at(1u) != 0x49u8 ||
       data.at(2u) != 0x46u8 || data.at(3u) != 0x46u8) { return false }
    if(data.at(8u) != 0x57u8 || data.at(9u) != 0x45u8 ||
       data.at(10u) != 0x42u8 || data.at(11u) != 0x50u8) { return false }
    var pos : size_t = 12u
    var chunk_start : size_t = 0u
    var chunk_size : size_t = 0u
    var found = false
    while(pos + 8u <= data.size()) {
        var t0 = data.at(pos)
        var t1 = data.at(pos + 1u)
        var t2 = data.at(pos + 2u)
        var t3 = data.at(pos + 3u)
        var csz = (data.at(pos + 4u) as u32) |
                  ((data.at(pos + 5u) as u32) << 8u32) |
                  ((data.at(pos + 6u) as u32) << 16u32) |
                  ((data.at(pos + 7u) as u32) << 24u32)
        var cstart = pos + 8u
        if(cstart + (csz as size_t) > data.size()) { return false }
        if(t0 == 0x56u8 && t1 == 0x50u8 && t2 == 0x38u8 && t3 == 0x4Cu8) {
            chunk_start = cstart
            chunk_size = csz as size_t
            found = true
            break
        }
        pos = cstart + (csz as size_t) + ((csz & 1u32) as size_t)
    }
    if(!found || chunk_size < 5u) { return false }
    if(data.at(chunk_start) != 0x2Fu8) { return false }
    var hw = (data.at(chunk_start + 1u) as u32) |
             ((data.at(chunk_start + 2u) as u32) << 8u32)
    var hh = (data.at(chunk_start + 2u) as u32) |
             ((data.at(chunk_start + 3u) as u32) << 8u32)
    // Header is 32-bit little-endian after signature byte.
    var hdr = (data.at(chunk_start + 1u) as u32) |
              ((data.at(chunk_start + 2u) as u32) << 8u32) |
              ((data.at(chunk_start + 3u) as u32) << 16u32) |
              ((data.at(chunk_start + 4u) as u32) << 24u32)
    var width = ((hdr & 0x3FFFu32) + 1u32) as size_t
    var height = (((hdr >> 14u32) & 0x3FFFu32) + 1u32) as size_t
    var version = (hdr >> 29u32) & 7u32
    if(version != 0u32) { return false }
    if(width == 0u || height == 0u) { return false }
    var st = Vp8lBitState {
        pos : chunk_start + 5u,
        end : chunk_start + chunk_size,
        bitbuf : 0u32,
        nbits : 0u32,
        failed : false
    }
    var kind_arr : [4]int = [0, 0, 0, 0]
    var xsize_arr : [4]size_t = [0u, 0u, 0u, 0u]
    var ysize_arr : [4]size_t = [0u, 0u, 0u, 0u]
    var bits_arr : [4]u32 = [0u32, 0u32, 0u32, 0u32]
    var wbits_arr : [4]u32 = [0u32, 0u32, 0u32, 0u32]
    var colors_arr : [4]size_t = [0u, 0u, 0u, 0u]
    var used_tx : [4]int = [0, 0, 0, 0]
    var pred_data = vector<u32>()
    var color_data = vector<u32>()
    var palette = vector<u32>()
    var ntx : size_t = 0u
    var cur_w = width
    var cur_h = height
    while(!st.failed && vp8l_read_bits(&mut st, data, 1u32) != 0u32) {
        var kind = vp8l_read_bits(&mut st, data, 2u32) as int
        if(ntx >= 4u || used_tx[kind] != 0) { return false }
        used_tx[kind] = 1
        if(kind == 0 || kind == 1) {
            var bits = vp8l_read_bits(&mut st, data, 3u32) + 2u32
            var bs : size_t = 1u
            var q : u32 = 0u32
            while(q < bits) { bs *= 2u; q += 1u32 }
            var tw = (cur_w + bs - 1u) / bs
            var th = (cur_h + bs - 1u) / bs
            var sub = Vp8lRaw { width : 0u, height : 0u, pixels : vector<u32>() }
            if(!vp8l_decode_stream(&mut st, data, tw, th, false, &mut sub)) {
                return false
            }
            if(kind == 0) { pred_data = sub.pixels } else { color_data = sub.pixels }
            kind_arr[ntx] = kind
            xsize_arr[ntx] = cur_w
            ysize_arr[ntx] = cur_h
            bits_arr[ntx] = bits
            ntx += 1u
        } else if(kind == 2) {
            kind_arr[ntx] = kind
            xsize_arr[ntx] = cur_w
            ysize_arr[ntx] = cur_h
            ntx += 1u
        } else {
            var ct = (vp8l_read_bits(&mut st, data, 8u32) + 1u32) as size_t
            var pal = Vp8lRaw { width : 0u, height : 0u, pixels : vector<u32>() }
            if(!vp8l_decode_stream(&mut st, data, ct, 1u, false, &mut pal)) {
                return false
            }
            palette.resize(ct)
            var aa : u32 = 0u32
            var ar : u32 = 0u32
            var ag : u32 = 0u32
            var ab : u32 = 0u32
            var pi : size_t = 0u
            while(pi < ct) {
                var pp = pal.pixels.at(pi)
                aa = (aa + ((pp >> 24u32) & 0xFFu32)) & 0xFFu32
                ar = (ar + ((pp >> 16u32) & 0xFFu32)) & 0xFFu32
                ag = (ag + ((pp >> 8u32) & 0xFFu32)) & 0xFFu32
                ab = (ab + (pp & 0xFFu32)) & 0xFFu32
                palette.set(pi, (aa << 24u32) | (ar << 16u32) | (ag << 8u32) | ab)
                pi += 1u
            }
            var wb : u32 = 0u32
            if(ct <= 2u) { wb = 3u32 }
            else if(ct <= 4u) { wb = 2u32 }
            else if(ct <= 16u) { wb = 1u32 }
            var sh : size_t = 1u
            var q2 : u32 = 0u32
            while(q2 < wb) { sh *= 2u; q2 += 1u32 }
            kind_arr[ntx] = kind
            xsize_arr[ntx] = cur_w
            ysize_arr[ntx] = cur_h
            wbits_arr[ntx] = wb
            colors_arr[ntx] = ct
            ntx += 1u
            cur_w = (cur_w + sh - 1u) / sh
        }
    }
    if(st.failed) { return false }
    var raw = Vp8lRaw { width : 0u, height : 0u, pixels : vector<u32>() }
    if(!vp8l_decode_stream(&mut st, data, cur_w, cur_h, true, &mut raw)) {
        return false
    }
    var ti = ntx
    while(ti > 0u) {
        ti -= 1u
        var k = kind_arr[ti]
        if(k == 0) {
            if(!vp8l_predictor_inv(&mut raw, bits_arr[ti], &pred_data)) { return false }
        } else if(k == 1) {
            if(!vp8l_color_inv(&mut raw, bits_arr[ti], &color_data)) { return false }
        } else if(k == 2) {
            vp8l_subgreen_inv(&mut raw)
        } else {
            if(!vp8l_index_inv(&mut raw, wbits_arr[ti], colors_arr[ti],
                               xsize_arr[ti], &palette)) { return false }
        }
    }
    if(raw.width == 0u || raw.height == 0u) { return false }
    img.width = raw.width as int
    img.height = raw.height as int
    img.channels = 3
    img.pixels.clear()
    img.pixels.resize(raw.width * raw.height * 3u)
    var oi : size_t = 0u
    while(oi < raw.width * raw.height) {
        var p = raw.pixels.at(oi)
        img.pixels.set(oi * 3u, ((p >> 16u32) & 0xFFu32) as u8)
        img.pixels.set(oi * 3u + 1u, ((p >> 8u32) & 0xFFu32) as u8)
        img.pixels.set(oi * 3u + 2u, (p & 0xFFu32) as u8)
        oi += 1u
    }
    return true
}

func vp8l_crc32_build() : vector<u32> {
    var table = vector<u32>()
    if(!table.try_reserve(256u)) { return table }
    var i : u32 = 0u32
    while(i < 256u32) {
        var c : u32 = i
        var k : u32 = 0u32
        while(k < 8u32) {
            if((c & 1u32) != 0u32) {
                c = 0xEDB88320u32 ^ (c >> 1u32)
            } else {
                c = c >> 1u32
            }
            k += 1u32
        }
        table.push(c)
        i += 1u32
    }
    return table
}

func vp8l_crc32_range(data : &vector<u8>, start : size_t, len : size_t,
                     table : &vector<u32>) : u32 {
    var c : u32 = 0xFFFFFFFFu32
    var i : size_t = 0u
    while(i < len) {
        var idx = ((c ^ (data.at(start + i) as u32)) & 0xFFu32) as size_t
        c = table.at(idx) ^ (c >> 8u32)
        i += 1u
    }
    return c ^ 0xFFFFFFFFu32
}

func vp8l_fnv64_bytes(data : &vector<u8>, start : size_t, len : size_t) : u64 {
    var h : u64 = 14695981039346656037u64
    var i : size_t = 0u
    while(i < len) {
        h = (h ^ (data.at(start + i) as u64)) * 1099511628211u64
        i += 1u
    }
    return h
}

func vp8l_transform_flip_luma(pixels : &vector<u8>, width : size_t, height : size_t,
                              channels : size_t) : u64 {
    var h : u64 = 14695981039346656037u64
    var y : size_t = 0u
    while(y < height) {
        var xi : size_t = 0u
        while(xi < width) {
            var x = width - 1u - xi
            var off = (y * width + x) * channels
            var luma : u32 = 0u32
            if(channels == 1u || channels == 2u) {
                luma = pixels.at(off) as u32
            } else {
                var r = pixels.at(off) as u32
                var g = pixels.at(off + 1u) as u32
                var b = pixels.at(off + 2u) as u32
                luma = (r * 77u32 + g * 150u32 + b * 29u32) >> 8u32
            }
            h = (h ^ (luma & 0xFFu32) as u64) * 1099511628211u64
            xi += 1u
        }
        y += 1u
    }
    return h
}

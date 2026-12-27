// Benchmark-local safe-tier baseline JPEG 4:2:0 decoder (8-bit, Huffman,
// quantized DCT, fixed-point IDCT, triangle 4:2:0 chroma upsampling,
// YCbCr->RGB) plus digest helpers. No raw pointers, C FFI or inline assembly.

using namespace std;

const JPEG_ZZ : [64]int = [
    0, 1, 8, 16, 9, 2, 3, 10,
    17, 24, 32, 25, 18, 11, 4, 5,
    12, 19, 26, 33, 40, 48, 41, 34,
    27, 20, 13, 6, 7, 14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36,
    29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46,
    53, 60, 61, 54, 47, 55, 62, 63
]

// A[x*8+u] = C(u) * cos((2x+1)u*pi/16) * 4096
const JPEG_A : [64]i32 = [
    2896, 4017, 3784, 3406, 2896, 2276, 1567, 799,
    2896, 3406, 1567, -799, -2896, -4017, -3784, -2276,
    2896, 2276, -1567, -4017, -2896, 799, 3784, 3406,
    2896, 799, -3784, -2276, 2896, 3406, -1567, -4017,
    2896, -799, -3784, 2276, 2896, -3406, -1567, 4017,
    2896, -2276, -1567, 4017, -2896, -799, 3784, -3406,
    2896, -3406, 1567, 799, -2896, 4017, -3784, 2276,
    2896, -4017, 3784, -3406, 2896, -2276, 1567, -799
]

struct JpegImage {
    var width : int
    var height : int
    var channels : int
    var pixels : vector<u8>
}

struct JpegHuff {
    var counts : vector<u32>
    var symbols : vector<u16>
    var max_bits : u32
}

struct JpegBitState {
    var pos : size_t
    var end : size_t
    var bitbuf : u32
    var nbits : u32
    var failed : bool
}

func jpeg_be16(data : &vector<u8>, off : size_t) : u32 {
    return (data.at(off) as u32) * 256u32 + (data.at(off + 1u) as u32)
}

func jpeg_huff_build(lengths : &vector<u8>, num : size_t, tbl : &mut JpegHuff) : bool {
    tbl.counts.clear()
    tbl.counts.resize(17u)
    var max_bits : u32 = 0u32
    var i : size_t = 0u
    while(i < num) {
        var l = lengths.at(i) as u32
        if(l > 16u32) { return false }
        if(l > 0u32) {
            if(l > max_bits) { max_bits = l }
            var idx = l as size_t
            tbl.counts.set(idx, tbl.counts.at(idx) + 1u32)
        }
        i += 1u
    }
    if(max_bits == 0u32) { return false }
    var left : i32 = 1
    var b : u32 = 1u32
    while(b <= 16u32) {
        left = left * 2 - (tbl.counts.at(b as size_t) as i32)
        if(left < 0) { return false }
        b += 1u32
    }
    tbl.symbols.clear()
    var bl : u32 = 1u32
    while(bl <= 16u32) {
        i = 0u
        while(i < num) {
            if((lengths.at(i) as u32) == bl) { tbl.symbols.push(i as u16) }
            i += 1u
        }
        bl += 1u32
    }
    tbl.max_bits = max_bits
    return true
}

func jpeg_next_byte(st : &mut JpegBitState, data : &vector<u8>) : i32 {
    if(st.pos >= st.end) {
        st.failed = true
        return -1
    }
    var b = data.at(st.pos) as u32
    st.pos += 1u
    if(b == 0xFFu32) {
        if(st.pos >= st.end) {
            st.failed = true
            return -1
        }
        var b2 = data.at(st.pos) as u32
        if(b2 == 0x00u32) {
            st.pos += 1u
            return 255
        }
        // Marker reached inside entropy data (EOI/RST): stop cleanly.
        st.pos -= 1u
        st.failed = true
        return -1
    }
    return b as i32
}

func jpeg_read_bit(st : &mut JpegBitState, data : &vector<u8>) : i32 {
    if(st.nbits == 0u32) {
        var b = jpeg_next_byte(st, data)
        if(b < 0) { return -1 }
        st.bitbuf = b as u32
        st.nbits = 8u32
    }
    var bit = ((st.bitbuf >> 7u32) & 1u32) as i32
    st.bitbuf = st.bitbuf << 1u32
    st.nbits -= 1u32
    return bit
}

func jpeg_read_bits(st : &mut JpegBitState, data : &vector<u8>, n : u32) : i32 {
    var v : i32 = 0
    var i : u32 = 0u32
    while(i < n) {
        var bit = jpeg_read_bit(st, data)
        if(bit < 0) { return -1 }
        v = (v << 1) | bit
        i += 1u32
    }
    return v
}

func jpeg_huff_decode(st : &mut JpegBitState, data : &vector<u8>,
                      tbl : &JpegHuff) : i32 {
    if(tbl.max_bits == 0u32) {
        st.failed = true
        return -1
    }
    var code : i32 = 0
    var first : i32 = 0
    var index : i32 = 0
    var len : u32 = 1u32
    while(len <= tbl.max_bits) {
        var bit = jpeg_read_bit(st, data)
        if(bit < 0) { return -1 }
        code = (code << 1) | bit
        var count = tbl.counts.at(len as size_t) as i32
        if(code >= first && (code - first) < count) {
            return tbl.symbols.at((index + (code - first)) as size_t) as i32
        }
        index = index + count
        first = (first + count) << 1
        len += 1u32
    }
    st.failed = true
    return -1
}

func jpeg_receive_extend(st : &mut JpegBitState, data : &vector<u8>, s : u32) : i32 {
    if(s == 0u32) { return 0 }
    var v = jpeg_read_bits(st, data, s)
    if(v < 0) { return -1 }
    var thresh = 1 << (s - 1u32)
    if(v < thresh) { v = v - ((1 << s) - 1) }
    return v
}

func jpeg_round26(v : i64) : i64 {
    if(v >= 0i64) { return (v + 33554432i64) / 67108864i64 }
    return -(((-v) + 33554432i64) / 67108864i64)
}

func jpeg_asr16(v : i64) : i64 {
    if(v >= 0i64) { return v / 65536i64 }
    return -(((-v) + 65535i64) / 65536i64)
}

func jpeg_clamp_u8(v : i32) : u8 {
    if(v < 0) { return 0u8 }
    if(v > 255) { return 255u8 }
    return v as u8
}

func jpeg_decode_block(st : &mut JpegBitState, data : &vector<u8>,
                       dc : &JpegHuff, ac : &JpegHuff,
                       quant : &vector<u32>, qoff : size_t,
                       pred : &mut i32, out : &mut vector<u8>,
                       stride : size_t, ox : size_t, oy : size_t) : bool {
    var zz : [64]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    var s = jpeg_huff_decode(st, data, dc)
    if(st.failed || s < 0 || s > 11) { return false }
    var diff = jpeg_receive_extend(st, data, s as u32)
    if(st.failed) { return false }
    *pred = *pred + diff
    zz[0] = *pred
    var k : size_t = 1u
    var done = false
    while(k < 64u && !done) {
        var rs = jpeg_huff_decode(st, data, ac)
        if(st.failed || rs < 0) { return false }
        var run = (rs >> 4) as size_t
        var size = (rs & 15) as u32
        if(size == 0u32) {
            if(run == 15u) {
                k += 16u
            } else {
                done = true
            }
        } else {
            k += run
            if(k >= 64u) { return false }
            var val = jpeg_receive_extend(st, data, size)
            if(st.failed) { return false }
            zz[k] = val
            k += 1u
        }
    }

    var nat : [64]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    var idx : size_t = 0u
    while(idx < 64u) {
        var nz = JPEG_ZZ[idx] as size_t
        nat[nz] = zz[idx] * (quant.at(qoff + idx) as i32)
        idx += 1u
    }

    var tmp : [64]i64 = [0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64]
    var y : size_t = 0u
    while(y < 8u) {
        var u : size_t = 0u
        while(u < 8u) {
            var sum : i64 = 0i64
            var v : size_t = 0u
            while(v < 8u) {
                sum = sum + (JPEG_A[y * 8u + v] as i64) * (nat[v * 8u + u] as i64)
                v += 1u
            }
            tmp[y * 8u + u] = sum
            u += 1u
        }
        y += 1u
    }
    y = 0u
    while(y < 8u) {
        var x : size_t = 0u
        while(x < 8u) {
            var sum2 : i64 = 0i64
            var u : size_t = 0u
            while(u < 8u) {
                sum2 = sum2 + (JPEG_A[x * 8u + u] as i64) * tmp[y * 8u + u]
                u += 1u
            }
            var val = jpeg_round26(sum2) + 128i64
            out.set((oy + y) * stride + (ox + x), jpeg_clamp_u8(val as i32))
            x += 1u
        }
        y += 1u
    }
    return true
}

func jpeg_hsample(plane : &vector<u8>, stride : size_t, cw : size_t,
                  row : size_t, x : size_t) : i32 {
    var ix = x / 2u
    var coeff : u32 = 3u32
    var nb = ix
    if((x & 1u) == 0u) {
        if(ix > 0u) { nb = ix - 1u } else { nb = ix }
    } else {
        if(ix + 1u < cw) { nb = ix + 1u } else { nb = ix }
    }
    var c = plane.at(row * stride + ix) as i32
    var n = plane.at(row * stride + nb) as i32
    return (c * 3 + n + 2) >> 2
}

func jpeg_upsample2(plane : &vector<u8>, stride : size_t, cw : size_t,
                    ch : size_t, x : size_t, y : size_t) : i32 {
    var iy = y / 2u
    var ny = iy
    if((y & 1u) == 0u) {
        if(iy > 0u) { ny = iy - 1u } else { ny = iy }
    } else {
        if(iy + 1u < ch) { ny = iy + 1u } else { ny = iy }
    }
    var hc = jpeg_hsample(plane, stride, cw, iy, x)
    var hn = jpeg_hsample(plane, stride, cw, ny, x)
    return (hc * 3 + hn + 2) >> 2
}

func jpeg_sample(plane : &vector<u8>, stride : size_t, cw : size_t, ch : size_t,
                 sx : size_t, sy : size_t, x : size_t, y : size_t) : i32 {
    if(sx == 1u && sy == 1u) {
        return plane.at(y * stride + x) as i32
    }
    if(sx == 2u && sy == 2u) {
        return jpeg_upsample2(plane, stride, cw, ch, x, y)
    }
    var px = x * sx
    var py = y * sy
    if(px >= cw) { px = cw - 1u }
    if(py >= ch) { py = ch - 1u }
    return plane.at(py * stride + px) as i32
}

func jpeg_decode(data : &vector<u8>, img : &mut JpegImage) : bool {
    if(data.size() < 4u) { return false }
    if(data.at(0u) != 0xFFu8 || data.at(1u) != 0xD8u8) { return false }
    var pos : size_t = 2u
    var quant = vector<u32>()
    quant.resize(256u)
    var quant_ok : [4]bool = [false, false, false, false]
    var comp_id : [4]int = [0, 0, 0, 0]
    var comp_h : [4]int = [0, 0, 0, 0]
    var comp_v : [4]int = [0, 0, 0, 0]
    var comp_tq : [4]int = [0, 0, 0, 0]
    var ncomp : int = 0
    var width : int = 0
    var height : int = 0
    var max_h : int = 0
    var max_v : int = 0
    var dc0 = JpegHuff { counts : vector<u32>(), symbols : vector<u16>(), max_bits : 0u32 }
    var dc1 = JpegHuff { counts : vector<u32>(), symbols : vector<u16>(), max_bits : 0u32 }
    var ac0 = JpegHuff { counts : vector<u32>(), symbols : vector<u16>(), max_bits : 0u32 }
    var ac1 = JpegHuff { counts : vector<u32>(), symbols : vector<u16>(), max_bits : 0u32 }
    var scan_comp : [4]int = [0, 0, 0, 0]
    var scan_dc : [4]int = [0, 0, 0, 0]
    var scan_ac : [4]int = [0, 0, 0, 0]
    var ns : int = 0
    var sos_found = false
    var entropy_pos : size_t = 0u

    while(pos + 1u < data.size() && !sos_found) {
        if(data.at(pos) != 0xFFu8) { return false }
        while(pos < data.size() && data.at(pos) == 0xFFu8) { pos += 1u }
        if(pos >= data.size()) { return false }
        var marker = data.at(pos) as u32
        pos += 1u
        if(marker == 0xD9u32) { return false }
        if(marker == 0x01u32 || (marker >= 0xD0u32 && marker <= 0xD7u32)) {
            // standalone marker, no length
        } else {
            if(pos + 2u > data.size()) { return false }
            var seg_len = jpeg_be16(data, pos) as size_t
            if(seg_len < 2u || pos + seg_len > data.size()) { return false }
            var sp = pos + 2u
            var se = pos + seg_len
            if(marker == 0xDBu32) { // DQT
                var qp = sp
                while(qp < se) {
                    var info = data.at(qp) as u32
                    qp += 1u
                    var prec = (info >> 4u) & 15u32
                    var tid = (info & 15u32) as int
                    if(tid > 3 || prec > 1) { return false }
                    if(prec == 0u32) {
                        if(qp + 64u > se) { return false }
                        var i : size_t = 0u
                        while(i < 64u) {
                            quant.set((tid as size_t) * 64u + i, data.at(qp + i) as u32)
                            i += 1u
                        }
                        qp += 64u
                    } else {
                        if(qp + 128u > se) { return false }
                        var i : size_t = 0u
                        while(i < 64u) {
                            quant.set((tid as size_t) * 64u + i, jpeg_be16(data, qp + i * 2u))
                            i += 1u
                        }
                        qp += 128u
                    }
                    quant_ok[tid] = true
                }
            } else if(marker == 0xC0u32) { // SOF0 baseline
                if(sp + 6u > se) { return false }
                var prec = data.at(sp) as int
                height = jpeg_be16(data, sp + 1u) as int
                width = jpeg_be16(data, sp + 3u) as int
                ncomp = data.at(sp + 5u) as int
                if(prec != 8 || width <= 0 || height <= 0) { return false }
                if(ncomp != 3 || sp + 6u + (ncomp as size_t) * 3u > se) { return false }
                var ci : int = 0
                while(ci < ncomp) {
                    var bp = sp + 6u + (ci as size_t) * 3u
                    comp_id[ci] = data.at(bp) as int
                    var hv = data.at(bp + 1u) as int
                    comp_h[ci] = hv >> 4
                    comp_v[ci] = hv & 15
                    comp_tq[ci] = data.at(bp + 2u) as int
                    if(comp_h[ci] < 1 || comp_v[ci] < 1 || comp_tq[ci] > 3) { return false }
                    if(comp_h[ci] > max_h) { max_h = comp_h[ci] }
                    if(comp_v[ci] > max_v) { max_v = comp_v[ci] }
                    ci += 1
                }
            } else if(marker == 0xC4u32) { // DHT
                var hp = sp
                while(hp < se) {
                    if(hp + 17u > se) { return false }
                    var info = data.at(hp) as u32
                    hp += 1u
                    var tc = (info >> 4u) & 1u32
                    var th = (info & 15u32) as int
                    if(th > 1) { return false }
                    var lengths = vector<u8>()
                    lengths.resize(256u)
                    var total : size_t = 0u
                    var l : size_t = 1u
                    while(l <= 16u) {
                        var cnt = data.at(hp) as size_t
                        hp += 1u
                        if(total + cnt > 256u) { return false }
                        var r : size_t = 0u
                        while(r < cnt) {
                            lengths.set(total, l as u8)
                            total += 1u
                            r += 1u
                        }
                        l += 1u
                    }
                    if(hp + total > se) { return false }
                    var hvals = vector<u8>()
                    hvals.resize(total)
                    var i : size_t = 0u
                    while(i < total) {
                        hvals.set(i, data.at(hp + i))
                        i += 1u
                    }
                    hp += total
                    // hvals already symbol order by length; build lengths keyed by symbol.
                    var sym_lens = vector<u8>()
                    sym_lens.resize(256u)
                    i = 0u
                    while(i < total) {
                        sym_lens.set(hvals.at(i) as size_t, lengths.at(i))
                        i += 1u
                    }
                    var okb = false
                    if(tc == 0u32 && th == 0) { okb = jpeg_huff_build(&sym_lens, 256u, &mut dc0) }
                    else if(tc == 0u32 && th == 1) { okb = jpeg_huff_build(&sym_lens, 256u, &mut dc1) }
                    else if(tc == 1u32 && th == 0) { okb = jpeg_huff_build(&sym_lens, 256u, &mut ac0) }
                    else { okb = jpeg_huff_build(&sym_lens, 256u, &mut ac1) }
                    if(!okb) { return false }
                }
            } else if(marker == 0xDAu32) { // SOS
                if(sp >= se) { return false }
                ns = data.at(sp) as int
                if(ns < 1 || ns > 3 || sp + 1u + (ns as size_t) * 2u + 3u > se) { return false }
                var si : int = 0
                while(si < ns) {
                    var bp = sp + 1u + (si as size_t) * 2u
                    var cid = data.at(bp) as int
                    var tbls = data.at(bp + 1u) as int
                    scan_dc[si] = tbls >> 4
                    scan_ac[si] = tbls & 15
                    if(scan_dc[si] > 1 || scan_ac[si] > 1) { return false }
                    var found : int = -1
                    var di : int = 0
                    while(di < ncomp) {
                        if(comp_id[di] == cid) { found = di }
                        di += 1
                    }
                    if(found < 0) { return false }
                    scan_comp[si] = found
                    si += 1
                }
                var ss = data.at(sp + 1u + (ns as size_t) * 2u) as int
                var se_spec = data.at(sp + 2u + (ns as size_t) * 2u) as int
                var ah_al = data.at(sp + 3u + (ns as size_t) * 2u) as int
                if(ss != 0 || se_spec != 63 || ah_al != 0) { return false }
                entropy_pos = se
                sos_found = true
            } else if(marker == 0xC2u32 || marker == 0xC1u32 || marker == 0xC3u32) {
                return false
            }
            pos = se
        }
    }
    if(!sos_found || ncomp != 3 || max_h < 1 || max_v < 1) { return false }
    var ci0 : int = 0
    while(ci0 < 3) {
        if(!quant_ok[comp_tq[ci0]]) { return false }
        ci0 += 1
    }
    if(ac0.max_bits == 0u32 || dc0.max_bits == 0u32) { return false }

    var mcu_w = max_h * 8
    var mcu_h = max_v * 8
    var mcu_cols = ((width as size_t) + (mcu_w as size_t) - 1u) / (mcu_w as size_t)
    var mcu_rows = ((height as size_t) + (mcu_h as size_t) - 1u) / (mcu_h as size_t)
    var pw0 = mcu_cols * (comp_h[0] as size_t) * 8u
    var ph0 = mcu_rows * (comp_v[0] as size_t) * 8u
    var pw1 = mcu_cols * (comp_h[1] as size_t) * 8u
    var ph1 = mcu_rows * (comp_v[1] as size_t) * 8u
    var pw2 = mcu_cols * (comp_h[2] as size_t) * 8u
    var ph2 = mcu_rows * (comp_v[2] as size_t) * 8u
    if(pw0 > 100000u || ph0 > 100000u || pw1 > 100000u || ph1 > 100000u) { return false }
    var plane0 = vector<u8>()
    var plane1 = vector<u8>()
    var plane2 = vector<u8>()
    var n0 = pw0 * ph0
    var n1 = pw1 * ph1
    var n2 = pw2 * ph2
    if(n0 > 200000000u || n1 > 200000000u || n2 > 200000000u) { return false }
    plane0.resize(n0)
    plane1.resize(n1)
    plane2.resize(n2)

    var st = JpegBitState { pos : entropy_pos, end : data.size(), bitbuf : 0u32, nbits : 0u32, failed : false }
    var pred0 : i32 = 0
    var pred1 : i32 = 0
    var pred2 : i32 = 0
    var my : size_t = 0u
    while(my < mcu_rows) {
        var mx : size_t = 0u
        while(mx < mcu_cols) {
            var si : int = 0
            while(si < ns) {
                var ci = scan_comp[si]
                var hs = comp_h[ci] as size_t
                var vs = comp_v[ci] as size_t
                var bh : size_t = 0u
                while(bh < vs) {
                    var bw : size_t = 0u
                    while(bw < hs) {
                        var ox = (mx * hs + bw) * 8u
                        var oy = (my * vs + bh) * 8u
                        var qoff = (comp_tq[ci] as size_t) * 64u
                        var okblk = false
                        if(ci == 0) {
                            if(scan_dc[si] == 0 && scan_ac[si] == 0) {
                                okblk = jpeg_decode_block(&mut st, data, &dc0, &ac0, &quant, qoff, &mut pred0, &mut plane0, pw0, ox, oy)
                            } else if(scan_dc[si] == 0 && scan_ac[si] == 1) {
                                okblk = jpeg_decode_block(&mut st, data, &dc0, &ac1, &quant, qoff, &mut pred0, &mut plane0, pw0, ox, oy)
                            } else if(scan_dc[si] == 1 && scan_ac[si] == 0) {
                                okblk = jpeg_decode_block(&mut st, data, &dc1, &ac0, &quant, qoff, &mut pred0, &mut plane0, pw0, ox, oy)
                            } else {
                                okblk = jpeg_decode_block(&mut st, data, &dc1, &ac1, &quant, qoff, &mut pred0, &mut plane0, pw0, ox, oy)
                            }
                        } else if(ci == 1) {
                            if(scan_dc[si] == 0 && scan_ac[si] == 0) {
                                okblk = jpeg_decode_block(&mut st, data, &dc0, &ac0, &quant, qoff, &mut pred1, &mut plane1, pw1, ox, oy)
                            } else if(scan_dc[si] == 0 && scan_ac[si] == 1) {
                                okblk = jpeg_decode_block(&mut st, data, &dc0, &ac1, &quant, qoff, &mut pred1, &mut plane1, pw1, ox, oy)
                            } else if(scan_dc[si] == 1 && scan_ac[si] == 0) {
                                okblk = jpeg_decode_block(&mut st, data, &dc1, &ac0, &quant, qoff, &mut pred1, &mut plane1, pw1, ox, oy)
                            } else {
                                okblk = jpeg_decode_block(&mut st, data, &dc1, &ac1, &quant, qoff, &mut pred1, &mut plane1, pw1, ox, oy)
                            }
                        } else {
                            if(scan_dc[si] == 0 && scan_ac[si] == 0) {
                                okblk = jpeg_decode_block(&mut st, data, &dc0, &ac0, &quant, qoff, &mut pred2, &mut plane2, pw2, ox, oy)
                            } else if(scan_dc[si] == 0 && scan_ac[si] == 1) {
                                okblk = jpeg_decode_block(&mut st, data, &dc0, &ac1, &quant, qoff, &mut pred2, &mut plane2, pw2, ox, oy)
                            } else if(scan_dc[si] == 1 && scan_ac[si] == 0) {
                                okblk = jpeg_decode_block(&mut st, data, &dc1, &ac0, &quant, qoff, &mut pred2, &mut plane2, pw2, ox, oy)
                            } else {
                                okblk = jpeg_decode_block(&mut st, data, &dc1, &ac1, &quant, qoff, &mut pred2, &mut plane2, pw2, ox, oy)
                            }
                        }
                        if(!okblk) { return false }
                        bw += 1u
                    }
                    bh += 1u
                }
                si += 1
            }
            mx += 1u
        }
        my += 1u
    }

    var sx1 = (max_h / comp_h[1]) as size_t
    var sy1 = (max_v / comp_v[1]) as size_t
    var sx2 = (max_h / comp_h[2]) as size_t
    var sy2 = (max_v / comp_v[2]) as size_t
    var cw1 = (width as size_t + sx1 - 1u) / sx1
    var ch1 = (height as size_t + sy1 - 1u) / sy1
    var cw2 = (width as size_t + sx2 - 1u) / sx2
    var ch2 = (height as size_t + sy2 - 1u) / sy2
    if(cw1 == 0u || ch1 == 0u || cw2 == 0u || ch2 == 0u) { return false }
    if(cw1 > pw1 || ch1 > ph1 || cw2 > pw2 || ch2 > ph2) { return false }
    if(cw1 * sx1 < width as size_t || ch1 * sy1 < height as size_t) { return false }
    if(cw2 * sx2 < width as size_t || ch2 * sy2 < height as size_t) { return false }

    img.width = width
    img.height = height
    img.channels = 3
    var out_len = (width as size_t) * (height as size_t) * 3u
    img.pixels.clear()
    img.pixels.resize(out_len)
    var y : size_t = 0u
    while(y < height as size_t) {
        var x : size_t = 0u
        while(x < width as size_t) {
            var yv = plane0.at(y * pw0 + x) as i64
            var cb = jpeg_sample(&plane1, pw1, cw1, ch1, sx1, sy1, x, y) as i64 - 128i64
            var cr = jpeg_sample(&plane2, pw2, cw2, ch2, sx2, sy2, x, y) as i64 - 128i64
            var r = yv + jpeg_asr16(91881i64 * cr + 32768i64)
            var g = yv - jpeg_asr16(22554i64 * cb + 46802i64 * cr + 32768i64)
            var b = yv + jpeg_asr16(116130i64 * cb + 32768i64)
            var off = (y * (width as size_t) + x) * 3u
            img.pixels.set(off, jpeg_clamp_u8(r as i32))
            img.pixels.set(off + 1u, jpeg_clamp_u8(g as i32))
            img.pixels.set(off + 2u, jpeg_clamp_u8(b as i32))
            x += 1u
        }
        y += 1u
    }
    return true
}

func jpeg_crc32_build() : vector<u32> {
    var table = vector<u32>()
    if(!table.try_reserve(256u)) { return table }
    var i : u32 = 0u32
    while(i < 256u32) {
        var c : u32 = i
        var k : u32 = 0u32
        while(k < 8u32) {
            if((c & 1u32) != 0u32) {
                c = 0xEDB88320u32 ^ ((c >> 1u32))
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

func jpeg_crc32_range(data : &vector<u8>, start : size_t, len : size_t,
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

func jpeg_fnv64_bytes(data : &vector<u8>, start : size_t, len : size_t) : u64 {
    var h : u64 = 14695981039346656037u64
    var i : size_t = 0u
    while(i < len) {
        h = (h ^ (data.at(start + i) as u64)) * 1099511628211u64
        i += 1u
    }
    return h
}

func jpeg_transform_flip_luma(pixels : &vector<u8>, width : size_t, height : size_t,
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

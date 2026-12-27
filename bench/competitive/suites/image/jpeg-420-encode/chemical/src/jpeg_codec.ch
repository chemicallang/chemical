// Benchmark-local safe-tier baseline JPEG 4:2:0 encoder (8-bit, quality=85
// standard quantization tables scaled per IJG, deterministic canonical
// Huffman tables, RGB->YCbCr 4:2:0, 8x8 forward DCT, quantize, DC/AC coding,
// byte stuffing) plus digest helpers. No raw pointers, C FFI or inline asm.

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

const JPEG_QL : [64]i32 = [
    5, 3, 3, 5, 7, 12, 15, 18,
    4, 4, 4, 6, 8, 17, 18, 17,
    4, 4, 5, 7, 12, 17, 21, 17,
    4, 5, 7, 9, 15, 26, 24, 19,
    5, 7, 11, 17, 20, 33, 31, 23,
    7, 11, 17, 19, 24, 31, 34, 28,
    15, 19, 23, 26, 31, 36, 36, 30,
    22, 28, 29, 29, 34, 30, 31, 30
]

const JPEG_QC : [64]i32 = [
    5, 5, 7, 14, 30, 30, 30, 30,
    5, 6, 8, 20, 30, 30, 30, 30,
    7, 8, 17, 30, 30, 30, 30, 30,
    14, 20, 30, 30, 30, 30, 30, 30,
    30, 30, 30, 30, 30, 30, 30, 30,
    30, 30, 30, 30, 30, 30, 30, 30,
    30, 30, 30, 30, 30, 30, 30, 30,
    30, 30, 30, 30, 30, 30, 30, 30
]

struct JpegEncState {
    var out : vector<u8>
    var bitbuf : u32
    var nbits : u32
    var pred_y : i32
    var pred_cb : i32
    var pred_cr : i32
}

func jpeg_put_u8(st : &mut JpegEncState, v : u8) {
    st.out.push(v)
}

func jpeg_put_be16(st : &mut JpegEncState, v : u32) {
    st.out.push(((v >> 8u32) & 0xFFu32) as u8)
    st.out.push((v & 0xFFu32) as u8)
}

func jpeg_bw_write(st : &mut JpegEncState, value : u32, n : u32) {
    if(n == 0u32) { return }
    var i : i32 = (n as i32) - 1
    while(i >= 0) {
        var bit = (value >> (i as u32)) & 1u32
        st.bitbuf = (st.bitbuf << 1u32) | bit
        st.nbits += 1u32
        if(st.nbits == 8u32) {
            var b = (st.bitbuf & 0xFFu32) as u8
            st.out.push(b)
            if(b == 0xFFu8) { st.out.push(0x00u8) }
            st.bitbuf = 0u32
            st.nbits = 0u32
        }
        i -= 1
    }
}

func jpeg_bw_flush(st : &mut JpegEncState) {
    while(st.nbits != 0u32) {
        jpeg_bw_write(st, 1u32, 1u32)
    }
}

func jpeg_clamp8(v : i32) : i32 {
    if(v < 0) { return 0 }
    if(v > 255) { return 255 }
    return v
}

func jpeg_bitlen(absval : i32) : u32 {
    var n : u32 = 0u32
    var v = absval
    while(v > 0) {
        n += 1u32
        v = v >> 1
    }
    return n
}

func jpeg_emit_dc(st : &mut JpegEncState, diff : i32) {
    var av = diff
    if(av < 0) { av = -av }
    var cat = jpeg_bitlen(av)
    var code : u32 = 0u32
    var clen : u32 = 0u32
    if(cat < 11u32) {
        code = cat
        clen = 4u32
    } else {
        code = 22u32
        clen = 5u32
    }
    jpeg_bw_write(st, code, clen)
    if(cat > 0u32) {
        var v : i32 = diff
        if(v < 0) { v = v + ((1 << (cat as i32)) - 1) }
        jpeg_bw_write(st, v as u32, cat)
    }
}

func jpeg_emit_ac_symbol(st : &mut JpegEncState, sym : u32) {
    var code : u32 = 0u32
    var clen : u32 = 0u32
    if(sym <= 254u32) {
        code = sym
        clen = 9u32
    } else {
        code = 510u32
        clen = 10u32
    }
    jpeg_bw_write(st, code, clen)
}

func jpeg_round26(v : i64) : i64 {
    if(v >= 0i64) { return (v + 33554432i64) / 67108864i64 }
    return -(((-v) + 33554432i64) / 67108864i64)
}

func jpeg_fdct_quant(block : &[64]i32, qtab : &[64]i32, coeff : &mut [64]i32) {
    var tmp : [64]i64 = [0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64, 0i64]
    var nat : [64]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    var y : size_t = 0u
    while(y < 8u) {
        var u : size_t = 0u
        while(u < 8u) {
            var sum : i64 = 0i64
            var x : size_t = 0u
            while(x < 8u) {
                var sample = (block[y * 8u + x] - 128) as i64
                sum = sum + (JPEG_A[x * 8u + u] as i64) * sample
                x += 1u
            }
            tmp[y * 8u + u] = sum
            u += 1u
        }
        y += 1u
    }
    var v : size_t = 0u
    while(v < 8u) {
        var u : size_t = 0u
        while(u < 8u) {
            var sum2 : i64 = 0i64
            var yy : size_t = 0u
            while(yy < 8u) {
                sum2 = sum2 + (JPEG_A[yy * 8u + v] as i64) * tmp[yy * 8u + u]
                yy += 1u
            }
            var dc = jpeg_round26(sum2)
            var q = qtab[v * 8u + u] as i64
            var qv : i64 = 0i64
            if(dc >= 0i64) { qv = (dc + q / 2i64) / q } else { qv = -(((-dc) + q / 2i64) / q) }
            nat[v * 8u + u] = qv as i32
            u += 1u
        }
        v += 1u
    }
    var k : size_t = 0u
    while(k < 64u) {
        coeff[k] = nat[JPEG_ZZ[k] as size_t]
        k += 1u
    }
}

func jpeg_encode_block(st : &mut JpegEncState, block : &[64]i32,
                       qtab : &[64]i32, which : int) {
    var coeff : [64]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    jpeg_fdct_quant(block, qtab, &mut coeff)
    var dc = coeff[0]
    var diff : i32 = 0
    if(which == 0) {
        diff = dc - st.pred_y
        st.pred_y = dc
    } else if(which == 1) {
        diff = dc - st.pred_cb
        st.pred_cb = dc
    } else {
        diff = dc - st.pred_cr
        st.pred_cr = dc
    }
    jpeg_emit_dc(st, diff)
    var k : size_t = 1u
    var run : u32 = 0u32
    while(k < 64u) {
        var c = coeff[k]
        if(c == 0) {
            run += 1u32
        } else {
            while(run >= 16u32) {
                jpeg_emit_ac_symbol(st, 0xF0u32)
                run -= 16u32
            }
            var av = c
            if(av < 0) { av = -av }
            var cat = jpeg_bitlen(av)
            var sym = (run << 4u32) | cat
            jpeg_emit_ac_symbol(st, sym)
            var v : i32 = c
            if(v < 0) { v = v + ((1 << (cat as i32)) - 1) }
            jpeg_bw_write(st, v as u32, cat)
            run = 0u32
        }
        k += 1u
    }
    if(run > 0u32) {
        jpeg_emit_ac_symbol(st, 0u32)
    }
}

func jpeg_write_headers(st : &mut JpegEncState, width : size_t, height : size_t) {
    // SOI
    st.out.push(0xFFu8)
    st.out.push(0xD8u8)
    // DQT table 0 (luma)
    st.out.push(0xFFu8)
    st.out.push(0xDBu8)
    jpeg_put_be16(st, 67u32)
    st.out.push(0x00u8)
    var k : size_t = 0u
    while(k < 64u) {
        st.out.push(JPEG_QL[JPEG_ZZ[k] as size_t] as u8)
        k += 1u
    }
    // DQT table 1 (chroma)
    st.out.push(0xFFu8)
    st.out.push(0xDBu8)
    jpeg_put_be16(st, 67u32)
    st.out.push(0x01u8)
    k = 0u
    while(k < 64u) {
        st.out.push(JPEG_QC[JPEG_ZZ[k] as size_t] as u8)
        k += 1u
    }
    // SOF0 baseline
    st.out.push(0xFFu8)
    st.out.push(0xC0u8)
    jpeg_put_be16(st, 17u32)
    st.out.push(8u8)
    jpeg_put_be16(st, height as u32)
    jpeg_put_be16(st, width as u32)
    st.out.push(3u8)
    st.out.push(1u8)
    st.out.push(0x22u8)
    st.out.push(0u8)
    st.out.push(2u8)
    st.out.push(0x11u8)
    st.out.push(1u8)
    st.out.push(3u8)
    st.out.push(0x11u8)
    st.out.push(1u8)
    // DHT DC table 0: 12 categories (11 len4, 1 len5; incomplete, no all-ones code)
    st.out.push(0xFFu8)
    st.out.push(0xC4u8)
    jpeg_put_be16(st, 31u32)
    st.out.push(0x00u8)
    var l : size_t = 1u
    while(l <= 16u) {
        if(l == 4u) { st.out.push(11u8) }
        else if(l == 5u) { st.out.push(1u8) }
        else { st.out.push(0u8) }
        l += 1u
    }
    var sym : size_t = 0u
    while(sym < 12u) {
        st.out.push(sym as u8)
        sym += 1u
    }
    // DHT AC table 0: all 256 symbols (255 len9, 1 len10; incomplete)
    st.out.push(0xFFu8)
    st.out.push(0xC4u8)
    jpeg_put_be16(st, 275u32)
    st.out.push(0x10u8)
    l = 1u
    while(l <= 16u) {
        if(l == 9u) { st.out.push(255u8) }
        else if(l == 10u) { st.out.push(1u8) }
        else { st.out.push(0u8) }
        l += 1u
    }
    sym = 0u
    while(sym < 256u) {
        st.out.push(sym as u8)
        sym += 1u
    }
    // SOS baseline, all components select table 0
    st.out.push(0xFFu8)
    st.out.push(0xDAu8)
    jpeg_put_be16(st, 12u32)
    st.out.push(3u8)
    st.out.push(1u8)
    st.out.push(0x00u8)
    st.out.push(2u8)
    st.out.push(0x00u8)
    st.out.push(3u8)
    st.out.push(0x00u8)
    st.out.push(0u8)
    st.out.push(63u8)
    st.out.push(0u8)
}

func jpeg_encode(input : &vector<u8>, width : size_t, height : size_t,
                 channels : size_t, out : &mut vector<u8>) : bool {
    if(channels != 3u || width == 0u || height == 0u) { return false }
    if(width > 100000u || height > 100000u) { return false }
    if(input.size() != width * height * 3u) { return false }
    var st = JpegEncState {
        out : vector<u8>(),
        bitbuf : 0u32,
        nbits : 0u32,
        pred_y : 0,
        pred_cb : 0,
        pred_cr : 0
    }
    if(!st.out.try_reserve(4096u)) { return false }
    jpeg_write_headers(&mut st, width, height)

    var ql : [64]i32 = JPEG_QL
    var qc : [64]i32 = JPEG_QC
    var yvals : [256]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    var cbacc : [64]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    var cracc : [64]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    var block : [64]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    var mcu_cols = (width + 15u) / 16u
    var mcu_rows = (height + 15u) / 16u
    var my : size_t = 0u
    while(my < mcu_rows) {
        var mx : size_t = 0u
        while(mx < mcu_cols) {
            var i : size_t = 0u
            while(i < 64u) {
                cbacc[i] = 0
                cracc[i] = 0
                i += 1u
            }
            var py : size_t = 0u
            while(py < 16u) {
                var gx = mx * 16u + 0u
                var gy = my * 16u + py
                if(gy >= height) { gy = height - 1u }
                var px : size_t = 0u
                while(px < 16u) {
                    gx = mx * 16u + px
                    if(gx >= width) { gx = width - 1u }
                    var off = (gy * width + gx) * 3u
                    var r = input.at(off) as i32
                    var g = input.at(off + 1u) as i32
                    var b = input.at(off + 2u) as i32
                    var yy = (19595 * r + 38470 * g + 7471 * b + 32768) / 65536
                    var cb = (-11059 * r - 21709 * g + 32768 * b + 8388608 + 32768) / 65536
                    var cr = (32768 * r - 27439 * g - 5329 * b + 8388608 + 32768) / 65536
                    yvals[py * 16u + px] = jpeg_clamp8(yy)
                    var ci = (py / 2u) * 8u + (px / 2u)
                    cbacc[ci] = cbacc[ci] + jpeg_clamp8(cb)
                    cracc[ci] = cracc[ci] + jpeg_clamp8(cr)
                    px += 1u
                }
                py += 1u
            }
            // Four Y blocks: top-left, top-right, bottom-left, bottom-right
            var by : size_t = 0u
            while(by < 2u) {
                var bx : size_t = 0u
                while(bx < 2u) {
                    var j : size_t = 0u
                    while(j < 8u) {
                        var jx : size_t = 0u
                        while(jx < 8u) {
                            block[j * 8u + jx] = yvals[(by * 8u + j) * 16u + bx * 8u + jx]
                            jx += 1u
                        }
                        j += 1u
                    }
                    jpeg_encode_block(&mut st, &block, &ql, 0)
                    bx += 1u
                }
                by += 1u
            }
            var c : size_t = 0u
            while(c < 64u) {
                block[c] = (cbacc[c] + 2) / 4
                c += 1u
            }
            jpeg_encode_block(&mut st, &block, &qc, 1)
            c = 0u
            while(c < 64u) {
                block[c] = (cracc[c] + 2) / 4
                c += 1u
            }
            jpeg_encode_block(&mut st, &block, &qc, 2)
            mx += 1u
        }
        my += 1u
    }
    jpeg_bw_flush(&mut st)
    st.out.push(0xFFu8)
    st.out.push(0xD9u8)
    out.clear()
    if(!out.try_reserve(st.out.size())) { return false }
    var i2 : size_t = 0u
    while(i2 < st.out.size()) {
        out.push(st.out.at(i2))
        i2 += 1u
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

// Benchmark-local safe-tier WebP VP8L lossless encoder:
//   - deterministic RIFF/VP8L header (RGB -> opaque ARGB, no transforms)
//   - custom canonical prefix codes (green+length, red, blue, alpha, distance)
//   - LZ77 backward references with nearest-previous hash matching and
//     distance mapping via direct distance codes (>120)
//   - no color cache, no meta prefix groups (valid compliant VP8L subset)
// All buffer access goes through bounds-checked vector operations.

using namespace std;

const VP8L_ENC_ZZ : [64]int = [
    0, 1, 8, 16, 9, 2, 3, 10,
    17, 24, 32, 25, 18, 11, 4, 5,
    12, 19, 26, 33, 40, 48, 41, 34,
    27, 20, 13, 6, 7, 14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36,
    29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46,
    53, 60, 61, 54, 47, 55, 62, 63
]

struct Vp8lEncState {
    var out : vector<u8>
    var bitbuf : u32
    var nbits : u32
}

func vp8l_put_bits(st : &mut Vp8lEncState, value : u32, n : u32) {
    if(n == 0u32) { return }
    st.bitbuf = st.bitbuf | ((value & ((1u32 << n) - 1u32)) << st.nbits)
    st.nbits += n
    while(st.nbits >= 8u32) {
        st.out.push((st.bitbuf & 0xFFu32) as u8)
        st.bitbuf = st.bitbuf >> 8u32
        st.nbits -= 8u32
    }
}

func vp8l_put_code(st : &mut Vp8lEncState, code : u32, n : u32) {
    var rev : u32 = 0u32
    var i : u32 = 0u32
    while(i < n) {
        rev = (rev << 1u32) | ((code >> i) & 1u32)
        i += 1u32
    }
    vp8l_put_bits(st, rev, n)
}

func vp8l_put_code8(st : &mut Vp8lEncState, code : u32, rev8 : &vector<u8>) {
    vp8l_put_bits(st, rev8.at(code as size_t) as u32, 8u32)
}

func vp8l_build_rev8() : vector<u8> {
    var rev = vector<u8>()
    rev.resize(256u)
    var i : u32 = 0u32
    while(i < 256u32) {
        var v : u32 = 0u32
        var k : u32 = 0u32
        while(k < 8u32) {
            v = (v << 1u32) | ((i >> k) & 1u32)
            k += 1u32
        }
        rev.set(i as size_t, v as u8)
        i += 1u32
    }
    return rev
}

func vp8l_enc_cl_literal(st : &mut Vp8lEncState, sym : u32) {
    // cl code lengths: sym 8 len1 code0; sym5 len3 code4; sym6 len3 code5;
    // sym9 len3 code6; sym16 len3 code7.
    if(sym == 8u32) {
        vp8l_put_code(st, 0u32, 1u32)
    } else if(sym == 5u32) {
        vp8l_put_code(st, 4u32, 3u32)
    } else if(sym == 6u32) {
        vp8l_put_code(st, 5u32, 3u32)
    } else if(sym == 9u32) {
        vp8l_put_code(st, 6u32, 3u32)
    } else {
        vp8l_put_code(st, 7u32, 3u32)
    }
}

func vp8l_enc_write_cl_header(st : &mut Vp8lEncState) {
    // normal code length code, num_code_lengths = 13, order entries:
    // [17,18,0,1,2,3,4,5,16,6,7,8,9,10,11,12,13,14,15]
    vp8l_put_bits(st, 0u32, 1u32)
    vp8l_put_bits(st, 9u32, 4u32)
    var order : [13]int = [17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9]
    var i : size_t = 0u
    while(i < 13u) {
        var s = order[i]
        var l : u32 = 0u32
        if(s == 16) { l = 3u32 }
        else if(s == 5) { l = 3u32 }
        else if(s == 6) { l = 3u32 }
        else if(s == 8) { l = 1u32 }
        else if(s == 9) { l = 3u32 }
        vp8l_put_bits(st, l, 3u32)
        i += 1u
    }
    // max_symbol flag 0 -> alphabet size
    vp8l_put_bits(st, 0u32, 1u32)
}

func vp8l_enc_repeats(st : &mut Vp8lEncState, prev : u32, total : u32) {
    // emit repeat16 runs (3..6) covering total occurrences of literal prev
    var rem = total
    while(rem > 0u32) {
        var rep = rem
        if(rep > 6u32) { rep = 6u32 }
        if(rem - rep > 0u32 && rem - rep < 3u32) { rep = rem - 3u32 }
        vp8l_enc_cl_literal(st, 16u32)
        vp8l_put_bits(st, rep - 3u32, 2u32)
        rem -= rep
    }
}

func vp8l_enc_write_green_table(st : &mut Vp8lEncState) {
    // 280 symbols: 0..231 length 8, 232..279 length 9
    vp8l_enc_write_cl_header(st)
    vp8l_enc_cl_literal(st, 8u32)
    vp8l_enc_repeats(st, 8u32, 231u32)
    vp8l_enc_cl_literal(st, 9u32)
    vp8l_enc_repeats(st, 9u32, 47u32)
}

func vp8l_enc_write_256_table(st : &mut Vp8lEncState) {
    // 256 symbols all length 8
    vp8l_enc_write_cl_header(st)
    vp8l_enc_cl_literal(st, 8u32)
    vp8l_enc_repeats(st, 8u32, 255u32)
}

func vp8l_enc_write_dist_table(st : &mut Vp8lEncState) {
    // 40 symbols: 0..23 length 5, 24..39 length 6
    vp8l_enc_write_cl_header(st)
    vp8l_enc_cl_literal(st, 5u32)
    vp8l_enc_repeats(st, 5u32, 23u32)
    vp8l_enc_cl_literal(st, 6u32)
    vp8l_enc_repeats(st, 6u32, 15u32)
}

func vp8l_enc_emit_green(st : &mut Vp8lEncState, sym : u32,
                         rev8 : &vector<u8>) {
    if(sym < 232u32) {
        vp8l_put_code8(st, sym, rev8)
    } else {
        // symbols 232..279 length9 codes 464..511
        vp8l_put_code(st, sym + 232u32, 9u32)
    }
}

func vp8l_enc_prefix(value : u32, code : &mut u32, ebits : &mut u32,
                     eval : &mut u32) {
    if(value <= 4u32) {
        *code = value - 1u32
        *ebits = 0u32
        *eval = 0u32
        return
    }
    var c : u32 = 4u32
    while(c < 40u32) {
        var extra = (c - 2u32) >> 1u32
        var offset = (2u32 + (c & 1u32)) << extra
        var lo = offset + 1u32
        var hi = offset + (1u32 << extra)
        if(value >= lo && value <= hi) {
            *code = c
            *ebits = extra
            *eval = value - lo
            return
        }
        c += 1u32
    }
    *code = 39u32
    *ebits = 18u32
    *eval = 0u32
}

func vp8l_enc_emit_distance(st : &mut Vp8lEncState, sym : u32) {
    if(sym < 24u32) {
        // 0..23 length5 codes 0..23
        vp8l_put_code(st, sym, 5u32)
    } else {
        // 24..39 length6 codes 48..63
        vp8l_put_code(st, sym + 24u32, 6u32)
    }
}

func vp8l_enc_pixel(input : &vector<u8>, pos : size_t) : u32 {
    var off = pos * 3u
    var r = input.at(off) as u32
    var g = input.at(off + 1u) as u32
    var b = input.at(off + 2u) as u32
    return 0xFF000000u32 | (r << 16u32) | (g << 8u32) | b
}

func vp8l_input_hash(input : &vector<u8>, pos : size_t) : size_t {
    var off = pos * 3u
    var r = input.at(off) as u32
    var g = input.at(off + 1u) as u32
    var b = input.at(off + 2u) as u32
    var h = (r * 73856093u32) ^ (g * 19349663u32) ^ (b * 83492791u32)
    return (h & 0xFFFFu32) as size_t
}

func vp8l_input_eq(input : &vector<u8>, a : size_t, b : size_t) : bool {
    var oa = a * 3u
    var ob = b * 3u
    return input.at(oa) == input.at(ob) &&
           input.at(oa + 1u) == input.at(ob + 1u) &&
           input.at(oa + 2u) == input.at(ob + 2u)
}

func vp8l_enc_put_u32le(out : &mut vector<u8>, off : size_t, v : u32) {
    out.set(off, (v & 0xFFu32) as u8)
    out.set(off + 1u, ((v >> 8u32) & 0xFFu32) as u8)
    out.set(off + 2u, ((v >> 16u32) & 0xFFu32) as u8)
    out.set(off + 3u, ((v >> 24u32) & 0xFFu32) as u8)
}

func vp8l_encode(input : &vector<u8>, width : size_t, height : size_t,
                 channels : size_t, out : &mut vector<u8>) : bool {
    if(channels != 3u || width == 0u || height == 0u) { return false }
    if(width > 16384u || height > 16384u) { return false }
    var total = width * height
    if(total == 0u || total > 100000000u) { return false }
    if(input.size() != total * 3u) { return false }
    var st = Vp8lEncState {
        out : vector<u8>(),
        bitbuf : 0u32,
        nbits : 0u32
    }
    if(!st.out.try_reserve(4096u)) { return false }
    // RIFF/WEBP/VP8L headers with placeholders for sizes
    st.out.push(0x52u8); st.out.push(0x49u8); st.out.push(0x46u8); st.out.push(0x46u8)
    st.out.push(0u8); st.out.push(0u8); st.out.push(0u8); st.out.push(0u8)
    st.out.push(0x57u8); st.out.push(0x45u8); st.out.push(0x42u8); st.out.push(0x50u8)
    st.out.push(0x56u8); st.out.push(0x50u8); st.out.push(0x38u8); st.out.push(0x4Cu8)
    st.out.push(0u8); st.out.push(0u8); st.out.push(0u8); st.out.push(0u8)
    // VP8L payload: signature 0x2f + 32-bit le header
    st.out.push(0x2Fu8)
    var hdr = ((width - 1u) as u32) |
              ((((height - 1u) as u32) & 0x3FFFu32) << 14u32) |
              (0u32 << 28u32) | (0u32 << 29u32)
    st.out.push((hdr & 0xFFu32) as u8)
    st.out.push(((hdr >> 8u32) & 0xFFu32) as u8)
    st.out.push(((hdr >> 16u32) & 0xFFu32) as u8)
    st.out.push(((hdr >> 24u32) & 0xFFu32) as u8)
    // has_transform=0, color_cache_info=0, meta_prefix=0
    vp8l_put_bits(&mut st, 0u32, 1u32)
    vp8l_put_bits(&mut st, 0u32, 1u32)
    vp8l_put_bits(&mut st, 0u32, 1u32)
    var rev8 = vp8l_build_rev8()
    vp8l_enc_write_green_table(&mut st)
    vp8l_enc_write_256_table(&mut st)
    vp8l_enc_write_256_table(&mut st)
    vp8l_enc_write_256_table(&mut st)
    vp8l_enc_write_dist_table(&mut st)

    var hash_table = vector<u32>()
    hash_table.resize(65536u)
    var pos : size_t = 0u
    while(pos < total) {
        var hidx = vp8l_input_hash(input, pos)
        var cand : size_t = 0u
        var have = false
        var hv = hash_table.at(hidx)
        if(hv != 0u32) {
            var c = (hv - 1u32) as size_t
            if(c < pos && pos - c <= 1000000u) {
                cand = c
                have = true
            }
        }
        var mlen : size_t = 0u
        if(have) {
            var maxlen = total - pos
            if(maxlen > 4096u) { maxlen = 4096u }
            while(mlen < maxlen && vp8l_input_eq(input, cand + mlen, pos + mlen)) {
                mlen += 1u
            }
        }
        if(mlen >= 3u) {
            var lcode : u32 = 0u32
            var lebits : u32 = 0u32
            var leval : u32 = 0u32
            vp8l_enc_prefix(mlen as u32, &mut lcode, &mut lebits, &mut leval)
            vp8l_enc_emit_green(&mut st, 256u32 + lcode, &rev8)
            vp8l_put_bits(&mut st, leval, lebits)
            var dvalue = (pos - cand) as u32 + 120u32
            var dcode : u32 = 0u32
            var debits : u32 = 0u32
            var deval : u32 = 0u32
            vp8l_enc_prefix(dvalue, &mut dcode, &mut debits, &mut deval)
            vp8l_enc_emit_distance(&mut st, dcode)
            vp8l_put_bits(&mut st, deval, debits)
            var k : size_t = 0u
            while(k < mlen) {
                hash_table.set(vp8l_input_hash(input, pos + k),
                               (pos + k + 1u) as u32)
                k += 1u
            }
            pos += mlen
        } else {
            var p = vp8l_enc_pixel(input, pos)
            var r = (p >> 16u32) & 0xFFu32
            var g = (p >> 8u32) & 0xFFu32
            var b = p & 0xFFu32
            vp8l_enc_emit_green(&mut st, g, &rev8)
            vp8l_put_code8(&mut st, r, &rev8)
            vp8l_put_code8(&mut st, b, &rev8)
            vp8l_put_code8(&mut st, 255u32, &rev8)
            hash_table.set(hidx, (pos + 1u) as u32)
            pos += 1u
        }
    }
    if(st.nbits > 0u32) {
        st.out.push((st.bitbuf & 0xFFu32) as u8)
        st.bitbuf = 0u32
        st.nbits = 0u32
    }
    var chunk_size = st.out.size() - 20u
    if((chunk_size & 1u) != 0u) { st.out.push(0u8) }
    var file_size = st.out.size() - 8u
    vp8l_enc_put_u32le(&mut st.out, 4u, file_size as u32)
    vp8l_enc_put_u32le(&mut st.out, 16u, chunk_size as u32)
    out.clear()
    if(!out.try_reserve(st.out.size())) { return false }
    var i : size_t = 0u
    while(i < st.out.size()) {
        out.push(st.out.at(i))
        i += 1u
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

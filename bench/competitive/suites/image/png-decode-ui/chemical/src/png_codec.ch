// Benchmark-local safe-tier PNG decode codec:
//   - PNG container parse / chunk CRC validation (IHDR/PLTE/IDAT/IEND)
//   - zlib (RFC 1950) wrapper around DEFLATE (RFC 1951) inflate:
//     stored, fixed-Huffman and dynamic-Huffman blocks, fast prefix table
//   - all five PNG row filters (None/Sub/Up/Average/Paeth) reconstruction
//   - deterministic luma + horizontal-flip transform kernel
// All buffer access goes through bounds-checked vector operations; this file
// contains no raw-pointer, C-FFI or inline-assembly constructs.

using namespace std;

const PNG_MAX_BITS : u32 = 15u32

const PNG_FAST_BITS : u32 = 9u32

const PNG_FAST_SIZE : size_t = 512u

const PNG_FAST_MASK : u32 = 511u32

const PNG_COLOR_GRAY : int = 0

const PNG_COLOR_RGB : int = 2

const PNG_COLOR_INDEXED : int = 3

const PNG_COLOR_GRAY_ALPHA : int = 4

const PNG_COLOR_RGBA : int = 6

func png_shl32(v : u32, n : u32) : u32 {
    return ((v as u64) << (n as u64)) as u32
}

func png_shr32(v : u32, n : u32) : u32 {
    return ((v as u64) >> (n as u64)) as u32
}

func png_crc32_build() : vector<u32> {
    var table = vector<u32>()
    if(!table.try_reserve(256u)) { return table }
    var i : u32 = 0u32
    while(i < 256u32) {
        var c : u32 = i
        var k : u32 = 0u32
        while(k < 8u32) {
            if((c & 1u32) != 0u32) {
                c = 0xEDB88320u32 ^ png_shr32(c, 1u32)
            } else {
                c = png_shr32(c, 1u32)
            }
            k += 1u32
        }
        table.push(c)
        i += 1u32
    }
    return table
}

func png_crc32_range(data : &vector<u8>, start : size_t, len : size_t, table : &vector<u32>) : u32 {
    var crc : u32 = 0xFFFFFFFFu32
    var i : size_t = 0u
    while(i < len) {
        var b = data.at(start + i) as u32
        var idx = (crc ^ b) & 0xFFu32
        crc = table.at(idx as size_t) ^ png_shr32(crc, 8u32)
        i += 1u
    }
    return crc ^ 0xFFFFFFFFu32
}

func png_adler32(data : &vector<u8>, len : size_t) : u32 {
    var a : u32 = 1u32
    var b : u32 = 0u32
    var i : size_t = 0u
    while(i < len) {
        var chunk = len - i
        if(chunk > 5552u) { chunk = 5552u }
        var k : size_t = 0u
        while(k < chunk) {
            a = a + (data.at(i + k) as u32)
            b = b + a
            k += 1u
        }
        a = a % 65521u32
        b = b % 65521u32
        i = i + chunk
    }
    return png_shl32(b, 16u32) | a
}

func png_paeth_i(a : i32, b : i32, c : i32) : i32 {
    var p = a + b - c
    var pa = p - a
    if(pa < 0) { pa = -pa }
    var pb = p - b
    if(pb < 0) { pb = -pb }
    var pc = p - c
    if(pc < 0) { pc = -pc }
    if(pa <= pb && pa <= pc) { return a }
    if(pb <= pc) { return b }
    return c
}

func png_fnv64_bytes(data : &vector<u8>, start : size_t, len : size_t) : u64 {
    var h : u64 = 14695981039346656037u64
    var i : size_t = 0u
    while(i < len) {
        h = (h ^ (data.at(start + i) as u64)) * 1099511628211u64
        i += 1u
    }
    return h
}

func png_be32(data : &vector<u8>, off : size_t) : u32 {
    var v : u32 = png_shl32(data.at(off) as u32, 24u32)
    v = v | png_shl32(data.at(off + 1u) as u32, 16u32)
    v = v | png_shl32(data.at(off + 2u) as u32, 8u32)
    v = v | (data.at(off + 3u) as u32)
    return v
}

struct PngImage {
    var width : int
    var height : int
    var channels : int
    var pixels : vector<u8>
}

struct PngBitState {
    var pos : size_t
    var end : size_t
    var bitbuf : u32
    var nbits : u32
    var failed : bool
}

func png_fill_bits(st : &mut PngBitState, data : &vector<u8>, need : u32) {
    while(st.nbits < need && st.pos < st.end) {
        var b = data.at(st.pos) as u32
        st.pos += 1u
        st.bitbuf = st.bitbuf | png_shl32(b, st.nbits)
        st.nbits += 8u32
    }
}

func png_peek_bits(st : &mut PngBitState, data : &vector<u8>, n : u32) : u32 {
    if(n == 0u32) { return 0u32 }
    png_fill_bits(st, data, n)
    var mask = png_shl32(1u32, n) - 1u32
    return st.bitbuf & mask
}

func png_drop_bits(st : &mut PngBitState, n : u32) {
    if(st.nbits < n) {
        st.failed = true
        return
    }
    st.bitbuf = png_shr32(st.bitbuf, n)
    st.nbits -= n
}

func png_read_bits(st : &mut PngBitState, data : &vector<u8>, n : u32) : u32 {
    var v = png_peek_bits(st, data, n)
    png_drop_bits(st, n)
    return v
}

func png_align_byte(st : &mut PngBitState) {
    var rem = st.nbits & 7u32
    if(rem != 0u32) {
        st.bitbuf = png_shr32(st.bitbuf, rem)
        st.nbits -= rem
    }
}

func png_read_aligned_byte(st : &mut PngBitState, data : &vector<u8>) : u8 {
    if(st.nbits >= 8u32) {
        var b = (st.bitbuf & 0xFFu32) as u8
        png_drop_bits(st, 8u32)
        return b
    }
    if(st.pos < st.end) {
        var b = data.at(st.pos)
        st.pos += 1u
        return b
    }
    st.failed = true
    return 0u8
}

struct PngHuffTable {
    var counts : vector<u32>
    var symbols : vector<u16>
    var fast : vector<u32>
    var max_bits : u32
}

func png_huff_build(lengths : &vector<u8>, num : size_t, tbl : &mut PngHuffTable) : bool {
    tbl.counts.clear()
    var i : size_t = 0u
    while(i <= 15u) {
        tbl.counts.push(0u32)
        i += 1u
    }
    var max_bits : u32 = 0u32
    i = 0u
    while(i < num) {
        var l = lengths.at(i) as u32
        if(l > PNG_MAX_BITS) { return false }
        if(l > 0u32) {
            if(l > max_bits) { max_bits = l }
            var idx = l as size_t
            tbl.counts.set(idx, tbl.counts.at(idx) + 1u32)
        }
        i += 1u
    }
    if(max_bits == 0u32) { return false }
    // Reject over-subscribed code sets.
    var left : i32 = 1
    var b : u32 = 1u32
    while(b <= PNG_MAX_BITS) {
        left = left * 2 - (tbl.counts.at(b as size_t) as i32)
        if(left < 0) { return false }
        b += 1u32
    }

    var next_code = vector<u32>()
    next_code.resize(16u)
    var code : u32 = 0u32
    b = 1u32
    while(b <= PNG_MAX_BITS) {
        var c = tbl.counts.at((b - 1u32) as size_t)
        code = png_shl32(code + c, 1u32)
        next_code.set(b as size_t, code)
        b += 1u32
    }

    var offsets = vector<u32>()
    offsets.resize(16u)
    var total : u32 = 0u32
    b = 1u32
    while(b <= PNG_MAX_BITS) {
        offsets.set(b as size_t, total)
        total = total + tbl.counts.at(b as size_t)
        b += 1u32
    }

    tbl.symbols.clear()
    tbl.symbols.resize(num)
    tbl.fast.clear()
    tbl.fast.resize(PNG_FAST_SIZE)
    i = 0u
    while(i < num) {
        var l = lengths.at(i) as u32
        if(l > 0u32) {
            var off = offsets.at(l as size_t)
            tbl.symbols.set(off as size_t, i as u16)
            offsets.set(l as size_t, off + 1u32)
            var c = next_code.at(l as size_t)
            next_code.set(l as size_t, c + 1u32)
            if(l <= PNG_FAST_BITS) {
                // Reverse the canonical code so table index matches the
                // low-bit-first order produced by the bit reader.
                var rev : u32 = 0u32
                var k : u32 = 0u32
                while(k < l) {
                    rev = png_shl32(rev, 1u32) | ((c >> k) & 1u32)
                    k += 1u32
                }
                var suffix_count = png_shl32(1u32, PNG_FAST_BITS - l)
                var high : u32 = 0u32
                while(high < suffix_count) {
                    var idx = rev | png_shl32(high, l)
                    tbl.fast.set(idx as size_t, ((i as u32) << 4u32) | l)
                    high += 1u32
                }
            }
        }
        i += 1u
    }
    tbl.max_bits = max_bits
    return true
}

func png_huff_decode_slow(st : &mut PngBitState, data : &vector<u8>, tbl : &PngHuffTable) : u16 {
    var code : u32 = 0u32
    var first : u32 = 0u32
    var index : u32 = 0u32
    var len : u32 = 1u32
    while(len <= tbl.max_bits) {
        var bit = png_read_bits(st, data, 1u32)
        if(st.failed) { return 0u16 }
        code = code | bit
        var count = tbl.counts.at(len as size_t)
        if(code >= first && (code - first) < count) {
            return tbl.symbols.at((index + (code - first)) as size_t)
        }
        index = index + count
        first = png_shl32(first + count, 1u32)
        code = png_shl32(code, 1u32)
        len += 1u32
    }
    st.failed = true
    return 0u16
}

func png_huff_decode(st : &mut PngBitState, data : &vector<u8>, tbl : &PngHuffTable) : u16 {
    if(tbl.max_bits == 0u32) {
        st.failed = true
        return 0u16
    }
    var peek = png_peek_bits(st, data, PNG_FAST_BITS) & PNG_FAST_MASK
    var entry = tbl.fast.at(peek as size_t)
    if(entry != 0u32) {
        var l = entry & 15u32
        png_drop_bits(st, l)
        return (entry >> 4u32) as u16
    }
    return png_huff_decode_slow(st, data, tbl)
}

func png_len_extra(code : u32) : u32 {
    if(code <= 264u32) { return 0u32 }
    if(code <= 268u32) { return 1u32 }
    if(code <= 272u32) { return 2u32 }
    if(code <= 276u32) { return 3u32 }
    if(code <= 280u32) { return 4u32 }
    if(code <= 284u32) { return 5u32 }
    return 0u32
}

func png_len_base(code : u32) : u32 {
    if(code <= 264u32) { return 3u32 + (code - 257u32) }
    if(code <= 268u32) { return 11u32 + ((code - 265u32) << 1u32) }
    if(code <= 272u32) { return 19u32 + ((code - 269u32) << 2u32) }
    if(code <= 276u32) { return 35u32 + ((code - 273u32) << 3u32) }
    if(code <= 280u32) { return 67u32 + ((code - 277u32) << 4u32) }
    if(code <= 284u32) { return 131u32 + ((code - 281u32) << 5u32) }
    return 258u32
}

func png_dist_extra(code : u32) : u32 {
    if(code <= 3u32) { return 0u32 }
    return (code >> 1u32) - 1u32
}

func png_dist_base(code : u32) : u32 {
    var base : u32 = 1u32
    var c : u32 = 0u32
    while(c < code) {
        base = base + png_shl32(1u32, png_dist_extra(c))
        c += 1u32
    }
    return base
}

func png_inflate_zlib(data : &vector<u8>, out : &mut vector<u8>) : bool {
    if(data.size() < 6u) { return false }
    var cmf = data.at(0u) as u32
    var flg = data.at(1u) as u32
    if((cmf & 15u32) != 8u32) { return false }
    if(((cmf >> 4u32) & 15u32) > 7u32) { return false }
    if((flg & 0x20u32) != 0u32) { return false }
    if(((cmf * 256u32 + flg) % 31u32) != 0u32) { return false }

    var expected = out.size()
    var st = PngBitState {
        pos : 2u,
        end : data.size() - 4u,
        bitbuf : 0u32,
        nbits : 0u32,
        failed : false
    }
    var out_pos : size_t = 0u
    var is_final : u32 = 0u32

    while(is_final == 0u32) {
        is_final = png_read_bits(&mut st, data, 1u32)
        var btype = png_read_bits(&mut st, data, 2u32)
        if(st.failed) { return false }

        if(btype == 0u32) {
            png_align_byte(&mut st)
            var len = png_read_aligned_byte(&mut st, data) as u32
            len = len | (png_shl32(png_read_aligned_byte(&mut st, data) as u32, 8u32))
            var nlen = png_read_aligned_byte(&mut st, data) as u32
            nlen = nlen | (png_shl32(png_read_aligned_byte(&mut st, data) as u32, 8u32))
            if(st.failed) { return false }
            if(((len ^ 0xFFFFu32) & 0xFFFFu32) != (nlen & 0xFFFFu32)) { return false }
            if((out_pos + (len as size_t)) > expected) { return false }
            var k : u32 = 0u32
            while(k < len) {
                var b = png_read_aligned_byte(&mut st, data)
                if(st.failed) { return false }
                out.set(out_pos, b)
                out_pos += 1u
                k += 1u32
            }
        } else if(btype == 1u32 || btype == 2u32) {
            var lit_lens = vector<u8>()
            lit_lens.resize(288u)
            var dist_lens = vector<u8>()
            dist_lens.resize(32u)
            var num_lit : size_t = 288u
            var num_dist : size_t = 32u

            if(btype == 1u32) {
                var i : size_t = 0u
                while(i < 288u) {
                    if(i < 144u) { lit_lens.set(i, 8u8) }
                    else if(i < 256u) { lit_lens.set(i, 9u8) }
                    else if(i < 280u) { lit_lens.set(i, 7u8) }
                    else { lit_lens.set(i, 8u8) }
                    i += 1u
                }
                i = 0u
                while(i < 32u) {
                    dist_lens.set(i, 5u8)
                    i += 1u
                }
            } else {
                var hlit = (png_read_bits(&mut st, data, 5u32) as size_t) + 257u
                var hdist = (png_read_bits(&mut st, data, 5u32) as size_t) + 1u
                var hclen = (png_read_bits(&mut st, data, 4u32) as size_t) + 4u
                if(st.failed) { return false }
                if(hlit > 288u || hdist > 32u) { return false }
                num_lit = hlit
                num_dist = hdist

                var cl_order : [19]int = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
                var cl_lens = vector<u8>()
                cl_lens.resize(19u)
                var k : size_t = 0u
                while(k < hclen) {
                    var v = png_read_bits(&mut st, data, 3u32) as u8
                    cl_lens.set(cl_order[k] as size_t, v)
                    k += 1u
                }
                if(st.failed) { return false }
                var cl_table = PngHuffTable {
                    counts : vector<u32>(),
                    symbols : vector<u16>(),
                    fast : vector<u32>(),
                    max_bits : 0u32
                }
                if(!png_huff_build(&cl_lens, 19u, &mut cl_table)) { return false }

                var total = hlit + hdist
                var idx : size_t = 0u
                while(idx < total) {
                    var sym = png_huff_decode(&mut st, data, &cl_table) as u32
                    if(st.failed) { return false }
                    if(sym <= 15u32) {
                        if(idx < hlit) { lit_lens.set(idx, sym as u8) }
                        else { dist_lens.set(idx - hlit, sym as u8) }
                        idx += 1u
                    } else if(sym == 16u32) {
                        if(idx == 0u) { return false }
                        var rep = (png_read_bits(&mut st, data, 2u32) as size_t) + 3u
                        var prev : u8 = 0u8
                        if(idx - 1u < hlit) { prev = lit_lens.at(idx - 1u) }
                        else { prev = dist_lens.at(idx - 1u - hlit) }
                        var r : size_t = 0u
                        while(r < rep && idx < total) {
                            if(idx < hlit) { lit_lens.set(idx, prev) }
                            else { dist_lens.set(idx - hlit, prev) }
                            idx += 1u
                            r += 1u
                        }
                    } else if(sym == 17u32) {
                        var rep = (png_read_bits(&mut st, data, 3u32) as size_t) + 3u
                        var r : size_t = 0u
                        while(r < rep && idx < total) {
                            if(idx < hlit) { lit_lens.set(idx, 0u8) }
                            else { dist_lens.set(idx - hlit, 0u8) }
                            idx += 1u
                            r += 1u
                        }
                    } else if(sym == 18u32) {
                        var rep = (png_read_bits(&mut st, data, 7u32) as size_t) + 11u
                        var r : size_t = 0u
                        while(r < rep && idx < total) {
                            if(idx < hlit) { lit_lens.set(idx, 0u8) }
                            else { dist_lens.set(idx - hlit, 0u8) }
                            idx += 1u
                            r += 1u
                        }
                    } else {
                        return false
                    }
                    if(st.failed) { return false }
                }
            }

            var lit_table = PngHuffTable {
                counts : vector<u32>(),
                symbols : vector<u16>(),
                fast : vector<u32>(),
                max_bits : 0u32
            }
            if(!png_huff_build(&lit_lens, num_lit, &mut lit_table)) { return false }
            var dist_table = PngHuffTable {
                counts : vector<u32>(),
                symbols : vector<u16>(),
                fast : vector<u32>(),
                max_bits : 0u32
            }
            if(!png_huff_build(&dist_lens, num_dist, &mut dist_table)) { return false }

            while(true) {
                var sym = png_huff_decode(&mut st, data, &lit_table) as u32
                if(st.failed) { return false }
                if(sym < 256u32) {
                    if(out_pos >= expected) { return false }
                    out.set(out_pos, sym as u8)
                    out_pos += 1u
                } else if(sym == 256u32) {
                    break
                } else {
                    if(sym > 285u32) { return false }
                    var le = png_len_extra(sym)
                    var length = png_len_base(sym)
                    if(le > 0u32) {
                        length = length + png_read_bits(&mut st, data, le)
                    }
                    var dsym = png_huff_decode(&mut st, data, &dist_table) as u32
                    if(st.failed) { return false }
                    if(dsym > 29u32) { return false }
                    var de = png_dist_extra(dsym)
                    var distance = png_dist_base(dsym)
                    if(de > 0u32) {
                        distance = distance + png_read_bits(&mut st, data, de)
                    }
                    if(st.failed) { return false }
                    if(distance == 0u32 || (distance as size_t) > out_pos) { return false }
                    if((out_pos + (length as size_t)) > expected) { return false }
                    var src = out_pos - (distance as size_t)
                    var k : u32 = 0u32
                    while(k < length) {
                        var b = out.at(src)
                        out.set(out_pos, b)
                        src += 1u
                        out_pos += 1u
                        k += 1u32
                    }
                }
            }
        } else {
            return false
        }
    }

    if(st.failed) { return false }
    if(out_pos != expected) { return false }
    var stored_adler = png_be32(data, data.size() - 4u)
    var computed = png_adler32(out, expected)
    return computed == stored_adler
}

func png_unfilter(pixels : &mut vector<u8>, width : size_t, height : size_t,
                  bpp : size_t, row_bytes : size_t) : bool {
    var y : size_t = 0u
    while(y < height) {
        var src_row = y * (row_bytes + 1u)
        var dst_row = y * row_bytes
        var f = pixels.at(src_row) as int
        var i : size_t = 0u
        while(i < row_bytes) {
            var raw = pixels.at(src_row + 1u + i) as u32
            var val : u32 = raw
            if(f == 0) {
                val = raw
            } else if(f == 1) {
                var left : u32 = 0u
                if(i >= bpp) { left = pixels.at(dst_row + i - bpp) as u32 }
                val = (raw + left) & 0xFFu32
            } else if(f == 2) {
                var up : u32 = 0u
                if(y > 0u) { up = pixels.at(dst_row - row_bytes + i) as u32 }
                val = (raw + up) & 0xFFu32
            } else if(f == 3) {
                var left : u32 = 0u
                var up : u32 = 0u
                if(i >= bpp) { left = pixels.at(dst_row + i - bpp) as u32 }
                if(y > 0u) { up = pixels.at(dst_row - row_bytes + i) as u32 }
                val = (raw + ((left + up) >> 1u32)) & 0xFFu32
            } else if(f == 4) {
                var left : u32 = 0u
                var up : u32 = 0u
                var ul : u32 = 0u
                if(y > 0u) {
                    up = pixels.at(dst_row - row_bytes + i) as u32
                    if(i >= bpp) {
                        left = pixels.at(dst_row + i - bpp) as u32
                        ul = pixels.at(dst_row - row_bytes + i - bpp) as u32
                    }
                } else if(i >= bpp) {
                    left = pixels.at(dst_row + i - bpp) as u32
                }
                var pred = png_paeth_i(left as i32, up as i32, ul as i32)
                val = (raw + (pred as u32)) & 0xFFu32
            } else {
                return false
            }
            pixels.set(dst_row + i, val as u8)
            i += 1u
        }
        y += 1u
    }
    return true
}

func png_decode(data : &vector<u8>, img : &mut PngImage) : bool {
    if(data.size() < 8u) { return false }
    if(data.at(0u) != 0x89u8 || data.at(1u) != 0x50u8 || data.at(2u) != 0x4Eu8 ||
       data.at(3u) != 0x47u8 || data.at(4u) != 0x0Du8 || data.at(5u) != 0x0Au8 ||
       data.at(6u) != 0x1Au8 || data.at(7u) != 0x0Au8) {
        return false
    }
    var crc_table = png_crc32_build()
    var pos : size_t = 8u
    var width_u : u32 = 0u32
    var height_u : u32 = 0u32
    var bit_depth : int = 0
    var color_type : int = -1
    var interlace : int = -1
    var ihdr_seen = false
    var iend_seen = false
    var idat = vector<u8>()
    var plte = vector<u8>()

    while(pos + 12u <= data.size()) {
        var chunk_len = png_be32(data, pos) as size_t
        var chunk_type = png_be32(data, pos + 4u)
        var chunk_start = pos + 8u
        if(chunk_len > data.size()) { return false }
        if(chunk_start + chunk_len + 4u > data.size()) { return false }
        var stored_crc = png_be32(data, chunk_start + chunk_len)
        var computed_crc = png_crc32_range(data, pos + 4u, chunk_len + 4u, &crc_table)
        if(stored_crc != computed_crc) { return false }

        if(chunk_type == 0x49484452u32) { // IHDR
            if(chunk_len < 13u) { return false }
            width_u = png_be32(data, chunk_start)
            height_u = png_be32(data, chunk_start + 4u)
            bit_depth = data.at(chunk_start + 8u) as int
            color_type = data.at(chunk_start + 9u) as int
            var comp_method = data.at(chunk_start + 10u) as int
            var filter_method = data.at(chunk_start + 11u) as int
            interlace = data.at(chunk_start + 12u) as int
            if(comp_method != 0 || filter_method != 0) { return false }
            ihdr_seen = true
        } else if(chunk_type == 0x504C5445u32) { // PLTE
            var j : size_t = 0u
            while(j < chunk_len) {
                plte.push(data.at(chunk_start + j))
                j += 1u
            }
        } else if(chunk_type == 0x49444154u32) { // IDAT
            if(!idat.try_reserve(idat.size() + chunk_len)) { return false }
            var j : size_t = 0u
            while(j < chunk_len) {
                idat.push(data.at(chunk_start + j))
                j += 1u
            }
        } else if(chunk_type == 0x49454E44u32) { // IEND
            iend_seen = true
            break
        }
        pos = chunk_start + chunk_len + 4u
    }

    if(!ihdr_seen || !iend_seen) { return false }
    if(idat.size() == 0u) { return false }
    if(bit_depth != 8) { return false }
    if(interlace != 0) { return false }
    if(width_u == 0u32 || height_u == 0u32) { return false }
    if(width_u > 100000u32 || height_u > 100000u32) { return false }

    var channels : int = 0
    if(color_type == PNG_COLOR_GRAY) { channels = 1 }
    else if(color_type == PNG_COLOR_RGB) { channels = 3 }
    else if(color_type == PNG_COLOR_INDEXED) { channels = 1 }
    else if(color_type == PNG_COLOR_GRAY_ALPHA) { channels = 2 }
    else if(color_type == PNG_COLOR_RGBA) { channels = 4 }
    else { return false }

    var width = width_u as size_t
    var height = height_u as size_t
    var bpp = channels as size_t
    var row_bytes = width * bpp
    if(row_bytes / bpp != width) { return false }
    var raw_size = (row_bytes + 1u) * height
    if(raw_size / height != (row_bytes + 1u)) { return false }
    if(raw_size > 400000000u) { return false }

    img.width = width as int
    img.height = height as int
    img.channels = channels
    img.pixels.clear()
    img.pixels.resize(raw_size)
    if(!png_inflate_zlib(&idat, &mut img.pixels)) { return false }
    if(!png_unfilter(&mut img.pixels, width, height, bpp, row_bytes)) { return false }

    var pixel_count = width * height
    if(color_type == PNG_COLOR_INDEXED) {
        if(plte.size() < 3u) { return false }
        var entries = plte.size() / 3u
        img.pixels.resize(pixel_count * 3u)
        var i = pixel_count
        while(i > 0u) {
            i -= 1u
            var idx = img.pixels.at(i) as size_t
            if(idx >= entries) { return false }
            var r = plte.at(idx * 3u)
            var g = plte.at(idx * 3u + 1u)
            var b = plte.at(idx * 3u + 2u)
            img.pixels.set(i * 3u, r)
            img.pixels.set(i * 3u + 1u, g)
            img.pixels.set(i * 3u + 2u, b)
        }
        img.channels = 3
        return true
    }

    img.pixels.resize(pixel_count * bpp)
    return true
}

func png_transform_flip_luma(pixels : &vector<u8>, width : size_t, height : size_t,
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

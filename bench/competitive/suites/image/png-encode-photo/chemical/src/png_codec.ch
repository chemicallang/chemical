// Benchmark-local safe-tier PNG encode codec:
//   - adaptive row filter selection + all five PNG filters (None/Sub/Up/Average/Paeth)
//   - streaming fixed-Huffman LZ77 DEFLATE (RFC 1951) with zlib (RFC 1950) wrapper
//   - PNG chunk assembly with CRC-32 and Adler-32 checks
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

func png_put_be32(out : &mut vector<u8>, off : size_t, value : u32) {
    out.set(off, png_shr32(value, 24u32) as u8)
    out.set(off + 1u, png_shr32(value, 16u32) as u8)
    out.set(off + 2u, png_shr32(value, 8u32) as u8)
    out.set(off + 3u, value as u8)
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

func png_filter_predict(f : int, left : i32, up : i32, ul : i32) : i32 {
    if(f == 1) { return left }
    if(f == 2) { return up }
    if(f == 3) { return (left + up) / 2 }
    if(f == 4) { return png_paeth_i(left, up, ul) }
    return 0
}

func png_choose_filter(pixels : &vector<u8>, raw_off : size_t, prev_off : size_t,
                       row_bytes : size_t, bpp : size_t, has_prev : bool) : int {
    var best_f : int = 0
    var best_cost : u64 = 0xFFFFFFFFFFFFFFFFu64
    var step : size_t = row_bytes / 64u
    if(step == 0u) { step = 1u }
    var f : int = 0
    while(f < 5) {
        var cost : u64 = 0u64
        var i : size_t = 0u
        while(i < row_bytes) {
            var raw = pixels.at(raw_off + i) as i32
            var left : i32 = 0
            if(i >= bpp) { left = pixels.at(raw_off + i - bpp) as i32 }
            var up : i32 = 0
            var ul : i32 = 0
            if(has_prev) {
                up = pixels.at(prev_off + i) as i32
                if(i >= bpp) { ul = pixels.at(prev_off + i - bpp) as i32 }
            }
            var pred = png_filter_predict(f, left, up, ul)
            var res = (raw - pred) & 0xFF
            var mag : i32 = res
            if(mag >= 128) { mag = 256 - mag }
            cost = cost + (mag as u64)
            i += step
        }
        if(cost < best_cost) {
            best_cost = cost
            best_f = f
        }
        f += 1
    }
    return best_f
}

func png_filter_row_into(pixels : &vector<u8>, out : &mut vector<u8>, out_off : size_t,
                         raw_off : size_t, prev_off : size_t, row_bytes : size_t,
                         bpp : size_t, has_prev : bool, f : int) {
    out.set(out_off, f as u8)
    var i : size_t = 0u
    while(i < row_bytes) {
        var raw = pixels.at(raw_off + i) as i32
        var left : i32 = 0
        if(i >= bpp) { left = pixels.at(raw_off + i - bpp) as i32 }
        var up : i32 = 0
        var ul : i32 = 0
        if(has_prev) {
            up = pixels.at(prev_off + i) as i32
            if(i >= bpp) { ul = pixels.at(prev_off + i - bpp) as i32 }
        }
        var pred = png_filter_predict(f, left, up, ul)
        var res = (raw - pred) & 0xFF
        out.set(out_off + 1u + i, res as u8)
        i += 1u
    }
}

struct PngBitOut {
    var bytes : vector<u8>
    var acc : u64
    var count : u64
    var failed : bool
}

func png_bo_push_byte(w : &mut PngBitOut, value : u32) {
    if(w.failed) { return }
    if(!w.bytes.try_push(value as u8)) { w.failed = true }
}

func png_bo_put_bits(w : &mut PngBitOut, value : u32, n : u32) {
    if(w.failed || n == 0u32) { return }
    var v : u64 = value as u64
    if(n < 32u32) {
        v = v & ((1u64 << (n as u64)) - 1u64)
    }
    w.acc = w.acc | (v << w.count)
    w.count = w.count + (n as u64)
    while(w.count >= 8u64) {
        png_bo_push_byte(w, (w.acc & 0xFFu64) as u32)
        w.acc = w.acc >> 8u64
        w.count = w.count - 8u64
    }
}

func png_bo_put_code(w : &mut PngBitOut, code : u32, n : u32) {
    var rev : u32 = 0u32
    var i : u32 = 0u32
    while(i < n) {
        rev = ((rev << 1u32) | ((code >> i) & 1u32)) as u32
        i += 1u32
    }
    png_bo_put_bits(w, rev, n)
}

func png_bo_align(w : &mut PngBitOut) {
    if(w.failed || w.count == 0u64) { return }
    png_bo_push_byte(w, (w.acc & 0xFFu64) as u32)
    w.acc = 0u64
    w.count = 0u64
}

func png_put_lit_sym(w : &mut PngBitOut, sym : u32) {
    if(sym <= 143u32) {
        png_bo_put_code(w, 0x30u32 + sym, 8u32)
    } else if(sym <= 255u32) {
        png_bo_put_code(w, 0x190u32 + (sym - 144u32), 9u32)
    } else if(sym <= 279u32) {
        png_bo_put_code(w, sym - 256u32, 7u32)
    } else {
        png_bo_put_code(w, 0xC0u32 + (sym - 280u32), 8u32)
    }
}

func png_enc_len_code(len : u32) : u32 {
    if(len >= 258u32) { return 285u32 }
    if(len <= 10u32) { return 257u32 + (len - 3u32) }
    if(len <= 18u32) { return 265u32 + ((len - 11u32) >> 1u32) }
    if(len <= 34u32) { return 269u32 + ((len - 19u32) >> 2u32) }
    if(len <= 66u32) { return 273u32 + ((len - 35u32) >> 3u32) }
    if(len <= 130u32) { return 277u32 + ((len - 67u32) >> 4u32) }
    return 281u32 + ((len - 131u32) >> 5u32)
}

func png_enc_dist_code(dist : u32) : u32 {
    if(dist >= 24577u32) { return 29u32 }
    if(dist >= 16385u32) { return 28u32 }
    if(dist >= 12289u32) { return 27u32 }
    if(dist >= 8193u32) { return 26u32 }
    if(dist >= 6145u32) { return 25u32 }
    if(dist >= 4097u32) { return 24u32 }
    if(dist >= 3073u32) { return 23u32 }
    if(dist >= 2049u32) { return 22u32 }
    if(dist >= 1537u32) { return 21u32 }
    if(dist >= 1025u32) { return 20u32 }
    if(dist >= 769u32) { return 19u32 }
    if(dist >= 513u32) { return 18u32 }
    if(dist >= 385u32) { return 17u32 }
    if(dist >= 257u32) { return 16u32 }
    if(dist >= 193u32) { return 15u32 }
    if(dist >= 129u32) { return 14u32 }
    if(dist >= 97u32) { return 13u32 }
    if(dist >= 65u32) { return 12u32 }
    if(dist >= 49u32) { return 11u32 }
    if(dist >= 33u32) { return 10u32 }
    if(dist >= 25u32) { return 9u32 }
    if(dist >= 17u32) { return 8u32 }
    if(dist >= 13u32) { return 7u32 }
    if(dist >= 9u32) { return 6u32 }
    if(dist >= 7u32) { return 5u32 }
    if(dist >= 5u32) { return 4u32 }
    if(dist >= 4u32) { return 3u32 }
    if(dist >= 3u32) { return 2u32 }
    if(dist >= 2u32) { return 1u32 }
    return 0u32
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

func png_hash3(data : &vector<u8>, p : size_t) : size_t {
    var v : u32 = (data.at(p) as u32)
    v = (v * 257u32) ^ (data.at(p + 1u) as u32)
    v = (v * 257u32) ^ (data.at(p + 2u) as u32)
    return ((v >> 4u32) & 65535u32) as size_t
}

func png_deflate_encode(raw : &vector<u8>, out : &mut vector<u8>) : bool {
    var w = PngBitOut { bytes : vector<u8>(), acc : 0u64, count : 0u64, failed : false }
    if(!w.bytes.try_reserve(raw.size() / 4u + 64u)) { return false }
    // zlib header CM=8 CINFO=7 FCHECK valid, FLEVEL=0, no preset dictionary
    png_bo_push_byte(&mut w, 0x78u32)
    png_bo_push_byte(&mut w, 0x01u32)

    var head = vector<size_t>()
    if(!head.try_reserve(65536u)) { return false }
    var z : size_t = 0u
    while(z < 65536u) {
        head.push(0u)
        z += 1u
    }

    var n = raw.size()
    var pos : size_t = 0u
    // fixed-Huffman block header: BFINAL=1, BTYPE=01
    png_bo_put_bits(&mut w, 1u32, 1u32)
    png_bo_put_bits(&mut w, 1u32, 2u32)

    while(pos < n) {
        var best_len : size_t = 0u
        var best_dist : size_t = 0u
        if(pos + 2u < n) {
            var h = png_hash3(raw, pos)
            var cand1 = head.at(h)
            if(cand1 > 0u) {
                var cand = cand1 - 1u
                if(cand < pos && (pos - cand) <= 32768u) {
                    var max_len = n - pos
                    if(max_len > 258u) { max_len = 258u }
                    var l : size_t = 0u
                    var match = true
                    while(l < max_len && match) {
                        if(raw.at(cand + l) != raw.at(pos + l)) {
                            match = false
                        } else {
                            l += 1u
                        }
                    }
                    if(l >= 3u) {
                        best_len = l
                        best_dist = pos - cand
                    }
                }
            }
            head.set(h, pos + 1u)
        }
        if(best_len >= 3u) {
            var mlen = best_len as u32
            var lc = png_enc_len_code(mlen)
            png_put_lit_sym(&mut w, lc)
            var le = png_len_extra(lc)
            if(le > 0u32) {
                png_bo_put_bits(&mut w, mlen - png_len_base(lc), le)
            }
            var md = best_dist as u32
            var dc = png_enc_dist_code(md)
            png_bo_put_code(&mut w, dc, 5u32)
            var de = png_dist_extra(dc)
            if(de > 0u32) {
                png_bo_put_bits(&mut w, md - png_dist_base(dc), de)
            }
            var last_ins = pos + best_len - 1u
            if(last_ins + 2u < n) {
                var h2 = png_hash3(raw, last_ins)
                head.set(h2, last_ins + 1u)
            }
            pos = pos + best_len
        } else {
            png_put_lit_sym(&mut w, raw.at(pos) as u32)
            pos += 1u
        }
        if(w.failed) { return false }
    }
    png_put_lit_sym(&mut w, 256u32)
    png_bo_align(&mut w)
    if(w.failed) { return false }
    var adler = png_adler32(raw, n)
    png_bo_push_byte(&mut w, png_shr32(adler, 24u32) as u32)
    png_bo_push_byte(&mut w, png_shr32(adler, 16u32) as u32)
    png_bo_push_byte(&mut w, png_shr32(adler, 8u32) as u32)
    png_bo_push_byte(&mut w, adler as u32)
    if(w.failed) { return false }

    out.clear()
    if(!out.try_reserve(w.bytes.size())) { return false }
    var i : size_t = 0u
    while(i < w.bytes.size()) {
        if(!out.try_push(w.bytes.at(i))) { return false }
        i += 1u
    }
    return true
}

func png_write_chunk(out : &mut vector<u8>, pos : size_t, chunk_type : u32,
                     data : &vector<u8>, table : &vector<u32>) : size_t {
    png_put_be32(out, pos, data.size() as u32)
    png_put_be32(out, pos + 4u, chunk_type)
    var i : size_t = 0u
    while(i < data.size()) {
        out.set(pos + 8u + i, data.at(i))
        i += 1u
    }
    var crc_off = pos + 8u + data.size()
    var crc = png_crc32_range(out, pos + 4u, data.size() + 4u, table)
    png_put_be32(out, crc_off, crc)
    return crc_off + 4u
}

func png_encode(pixels : &vector<u8>, width : size_t, height : size_t,
                channels : size_t, out : &mut vector<u8>) : bool {
    if(width == 0u || height == 0u) { return false }
    if(channels < 1u || channels > 4u) { return false }
    var pixel_count = width * height
    if(pixel_count / height != width) { return false }
    if(pixel_count > 400000000u / 4u) { return false }
    if(pixels.size() != pixel_count * channels) { return false }

    var bpp = channels
    var row_bytes = width * bpp
    var filtered_size = (row_bytes + 1u) * height
    if(filtered_size > 500000000u) { return false }
    var filtered = vector<u8>()
    filtered.resize(filtered_size)

    var y : size_t = 0u
    while(y < height) {
        var raw_off = y * row_bytes
        var prev_off : size_t = 0u
        var has_prev = false
        if(y > 0u) {
            prev_off = (y - 1u) * row_bytes
            has_prev = true
        }
        var f = png_choose_filter(pixels, raw_off, prev_off, row_bytes, bpp, has_prev)
        png_filter_row_into(pixels, &mut filtered, y * (row_bytes + 1u),
                            raw_off, prev_off, row_bytes, bpp, has_prev, f)
        y += 1u
    }

    var zdata = vector<u8>()
    if(!png_deflate_encode(&filtered, &mut zdata)) { return false }

    var crc_table = png_crc32_build()
    var ihdr = vector<u8>()
    ihdr.resize(13u)
    png_put_be32(&mut ihdr, 0u, width as u32)
    png_put_be32(&mut ihdr, 4u, height as u32)
    ihdr.set(8u, 8u8) // bit depth
    if(channels == 1u) { ihdr.set(9u, PNG_COLOR_GRAY as u8) }
    else if(channels == 2u) { ihdr.set(9u, PNG_COLOR_GRAY_ALPHA as u8) }
    else if(channels == 3u) { ihdr.set(9u, PNG_COLOR_RGB as u8) }
    else { ihdr.set(9u, PNG_COLOR_RGBA as u8) }
    ihdr.set(10u, 0u8)
    ihdr.set(11u, 0u8)
    ihdr.set(12u, 0u8)

    var total = 8u + (12u + 13u) + (12u + zdata.size()) + 12u
    out.clear()
    out.resize(total)
    var sig : [8]u8 = [0x89u8, 0x50u8, 0x4Eu8, 0x47u8, 0x0Du8, 0x0Au8, 0x1Au8, 0x0Au8]
    var s : size_t = 0u
    while(s < 8u) {
        out.set(s, sig[s])
        s += 1u
    }
    var pos : size_t = 8u
    pos = png_write_chunk(out, pos, 0x49484452u32, &ihdr, &crc_table)
    pos = png_write_chunk(out, pos, 0x49444154u32, &zdata, &crc_table)
    var empty = vector<u8>()
    pos = png_write_chunk(out, pos, 0x49454E44u32, &empty, &crc_table)
    return pos == total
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

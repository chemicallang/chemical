// Benchmark-local safe gzip/DEFLATE encoder (RFC 1952 / RFC 1951).
// Uses fixed-Huffman blocks only; levels 1/6/9 select benchmark LZ77 search
// effort (chain depth / lazy matching), not zlib's exact heuristics.

using namespace std;

struct BitOut {
    var bytes : vector<u8>
    var acc : u64
    var count : u64
    var failed : bool
}

func bitout_init(w : &mut BitOut) {
    if(!w.bytes.try_reserve(1024)) { w.failed = true }
}

func bitout_push_byte(w : &mut BitOut, value : u32) {
    if(w.failed) { return }
    if(!w.bytes.try_push(value as u8)) { w.failed = true }
}

func bitout_put_bits(w : &mut BitOut, value : u32, n : u32) {
    if(w.failed || n == 0u32) { return }
    var v : u64 = value as u64
    if(n < 32u32) {
        v = v & (((1u64) << (n as u64)) - 1u64)
    }
    w.acc = w.acc | (v << w.count)
    w.count = w.count + (n as u64)
    while(w.count >= 8u64) {
        bitout_push_byte(w, (w.acc & 0xFFu64) as u32)
        w.acc = w.acc >> 8u64
        w.count = w.count - 8u64
    }
}

func bitout_put_code(w : &mut BitOut, code : u32, n : u32) {
    var rev : u32 = 0u32
    var i : u32 = 0u32
    while(i < n) {
        rev = ((rev << 1u32) | ((code >> i) & 1u32)) as u32
        i = i + 1u32
    }
    bitout_put_bits(w, rev, n)
}

func bitout_align(w : &mut BitOut) {
    if(w.failed || w.count == 0u64) { return }
    bitout_push_byte(w, (w.acc & 0xFFu64) as u32)
    w.acc = 0u64
    w.count = 0u64
}

func bitout_put_u32_le(w : &mut BitOut, value : u32) {
    bitout_push_byte(w, value & 0xFFu32)
    bitout_push_byte(w, (value >> 8u32) & 0xFFu32)
    bitout_push_byte(w, (value >> 16u32) & 0xFFu32)
    bitout_push_byte(w, (value >> 24u32) & 0xFFu32)
}

func put_lit_sym(w : &mut BitOut, sym : u32) {
    if(sym <= 143u32) {
        bitout_put_code(w, 0x30u32 + sym, 8u32)
    } else if(sym <= 255u32) {
        bitout_put_code(w, 0x190u32 + (sym - 144u32), 9u32)
    } else if(sym <= 279u32) {
        bitout_put_code(w, sym - 256u32, 7u32)
    } else {
        bitout_put_code(w, 0xC0u32 + (sym - 280u32), 8u32)
    }
}

func len_code(len : u32) : u32 {
    if(len >= 258u32) { return 285u32 }
    if(len <= 10u32) { return 257u32 + (len - 3u32) }
    if(len <= 18u32) { return 265u32 + ((len - 11u32) >> 1u32) }
    if(len <= 34u32) { return 269u32 + ((len - 19u32) >> 2u32) }
    if(len <= 66u32) { return 273u32 + ((len - 35u32) >> 3u32) }
    if(len <= 130u32) { return 277u32 + ((len - 67u32) >> 4u32) }
    return 281u32 + ((len - 131u32) >> 5u32)
}

func len_extra_bits(code : u32) : u32 {
    if(code <= 264u32) { return 0u32 }
    if(code <= 268u32) { return 1u32 }
    if(code <= 272u32) { return 2u32 }
    if(code <= 276u32) { return 3u32 }
    if(code <= 280u32) { return 4u32 }
    if(code <= 284u32) { return 5u32 }
    return 0u32
}

func len_base(code : u32) : u32 {
    if(code <= 264u32) { return 3u32 + (code - 257u32) }
    if(code <= 268u32) { return 11u32 + ((code - 265u32) << 1u32) }
    if(code <= 272u32) { return 19u32 + ((code - 269u32) << 2u32) }
    if(code <= 276u32) { return 35u32 + ((code - 273u32) << 3u32) }
    if(code <= 280u32) { return 67u32 + ((code - 277u32) << 4u32) }
    if(code <= 284u32) { return 131u32 + ((code - 281u32) << 5u32) }
    return 258u32
}

func dist_code(dist : u32) : u32 {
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

func dist_extra_bits(code : u32) : u32 {
    if(code <= 3u32) { return 0u32 }
    return (code >> 1u32) - 1u32
}

func dist_base(code : u32) : u32 {
    var base : u32 = 1u32
    var c : u32 = 0u32
    while(c < code) {
        base = base + ((1u32) << dist_extra_bits(c))
        c = c + 1u32
    }
    return base
}

struct Match {
    var len : size_t
    var dist : size_t
}

func hash3(src : &vector<u8>, p : size_t) : size_t {
    var v : u32 = (src.at(p) as u32)
    v = (v << 8u32) | (src.at(p + 1u) as u32)
    v = (v << 8u32) | (src.at(p + 2u) as u32)
    v = v * 2654435761u32
    return (((v >> 17u32) & 32767u32) as size_t)
}

func insert3(src : &vector<u8>, head : &mut vector<size_t>, prev : &mut vector<size_t>, p : size_t) {
    if(p + 2u >= src.size()) { return }
    if(p >= prev.size()) { return }
    var h = hash3(src, p)
    if(h >= head.size()) { return }
    var old = head.at(h)
    prev.set(p, old)
    head.set(h, p + 1u)
}

func find_match(src : &vector<u8>, head : &vector<size_t>, prev : &vector<size_t>, pos : size_t, min_len : size_t, chain_limit : u32, nice : size_t) : Match {
    var best = Match { len : 0u, dist : 0u }
    var n = src.size()
    if(pos + 2u >= n) { return best }
    var max_len : size_t = n - pos
    if(max_len > 258u) { max_len = 258u }
    if(max_len <= min_len) { return best }
    if(head.size() == 0u) { return best }
    var h = hash3(src, pos)
    if(h >= head.size()) { return best }
    var cand = head.at(h)
    var chain : u32 = 0u32
    while(cand != 0u && chain < chain_limit) {
        var cand_pos = cand - 1u
        if(cand_pos >= pos) { break }
        var dist = pos - cand_pos
        if(dist > 32768u) { break }
        if(src.at(cand_pos + best.len) == src.at(pos + best.len)) {
            var l : size_t = 0u
            while(l < max_len && src.at(cand_pos + l) == src.at(pos + l)) {
                l = l + 1u
            }
            if(l > best.len) {
                best.len = l
                best.dist = dist
                if(l >= max_len || l >= nice) { break }
            }
        }
        if(cand_pos >= prev.size()) { break }
        cand = prev.at(cand_pos)
        chain = chain + 1u32
    }
    return best
}

func token_is_match(t : u32) : bool {
    return (t & 0x80000000u32) != 0u32
}

func token_len(t : u32) : u32 {
    return (t >> 16u32) & 511u32
}

func token_dist(t : u32) : u32 {
    return t & 65535u32
}

func tokenize(src : &vector<u8>, tokens : &mut vector<u32>, chain_limit : u32, nice : size_t, lazy : bool) : bool {
    var n = src.size()
    var head = vector<size_t>()
    var prev = vector<size_t>()
    if(!head.try_reserve(32768u) || !prev.try_reserve(n)) { return false }
    if(!tokens.try_reserve(n / 2u + 16u)) { return false }
    var z : size_t = 0u
    while(z < 32768u) {
        if(!head.try_push(0u)) { return false }
        z = z + 1u
    }
    z = 0u
    while(z < n) {
        if(!prev.try_push(0u)) { return false }
        z = z + 1u
    }
    var pos : size_t = 0u
    var pending = Match { len : 0u, dist : 0u }
    var pending_valid = false
    while(pos < n) {
        var m = Match { len : 0u, dist : 0u }
        if(pending_valid) {
            m = pending
            pending_valid = false
        } else {
            m = find_match(src, &head, &prev, pos, 0u, chain_limit, nice)
        }
        if(m.len >= 3u && lazy && pos + 1u < n) {
            insert3(src, &mut head, &mut prev, pos)
            var next = find_match(src, &head, &prev, pos + 1u, m.len, chain_limit, nice)
            if(next.len > m.len) {
                if(!tokens.try_push(src.at(pos) as u32)) { return false }
                pos = pos + 1u
                pending = next
                pending_valid = true
                continue
            }
        }
        if(m.len >= 3u) {
            var packed : u32 = 0x80000000u32 | ((m.len as u32) << 16u32) | (m.dist as u32)
            if(!tokens.try_push(packed)) { return false }
            var k = pos
            while(k < pos + m.len) {
                insert3(src, &mut head, &mut prev, k)
                k = k + 1u
            }
            pos = pos + m.len
        } else {
            if(!tokens.try_push(src.at(pos) as u32)) { return false }
            insert3(src, &mut head, &mut prev, pos)
            pos = pos + 1u
        }
    }
    return true
}

func emit_fixed(tokens : &vector<u32>, w : &mut BitOut) {
    bitout_put_bits(w, 1u32, 1u32)
    bitout_put_bits(w, 1u32, 2u32)
    var i : size_t = 0u
    while(i < tokens.size()) {
        var t = tokens.at(i)
        if(token_is_match(t)) {
            var mlen = token_len(t)
            var md = token_dist(t)
            var lc = len_code(mlen)
            put_lit_sym(w, lc)
            var le = len_extra_bits(lc)
            if(le > 0u32) {
                bitout_put_bits(w, mlen - len_base(lc), le)
            }
            var dc = dist_code(md)
            bitout_put_code(w, dc, 5u32)
            var de = dist_extra_bits(dc)
            if(de > 0u32) {
                bitout_put_bits(w, md - dist_base(dc), de)
            }
        } else {
            put_lit_sym(w, t)
        }
        i = i + 1u
    }
    put_lit_sym(w, 256u32)
    bitout_align(w)
}

func crc32_build() : vector<u32> {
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
            k = k + 1u32
        }
        table.push(c)
        i = i + 1u32
    }
    return table
}

func crc32_bytes(data : &vector<u8>, table : &vector<u32>) : u32 {
    var crc : u32 = 0xFFFFFFFFu32
    var i : size_t = 0u
    while(i < data.size()) {
        var idx : usize = 0u
        var tmp = (crc ^ (data.at(i) as u32)) & 0xFFu32
        idx = tmp as usize
        crc = table.at(idx) ^ (crc >> 8u32)
        i = i + 1u
    }
    return crc ^ 0xFFFFFFFFu32
}

func gzip_compress(src : &vector<u8>, level : u32, out : &mut vector<u8>) : bool {
    var chain_limit : u32 = 32u32
    var nice : size_t = 128u
    var lazy = true
    var xfl : u32 = 0u32
    if(level <= 1u32) {
        chain_limit = 2u32
        nice = 16u
        lazy = false
        xfl = 4u32
    } else if(level >= 9u32) {
        chain_limit = 256u32
        nice = 258u
        lazy = true
        xfl = 2u32
    }
    var w = BitOut { bytes : vector<u8>(), acc : 0u64, count : 0u64, failed : false }
    bitout_init(&mut w)
    bitout_push_byte(&mut w, 0x1fu32)
    bitout_push_byte(&mut w, 0x8bu32)
    bitout_push_byte(&mut w, 8u32)
    bitout_push_byte(&mut w, 0u32)
    bitout_push_byte(&mut w, 0u32)
    bitout_push_byte(&mut w, 0u32)
    bitout_push_byte(&mut w, 0u32)
    bitout_push_byte(&mut w, 0u32)
    bitout_push_byte(&mut w, xfl)
    bitout_push_byte(&mut w, 3u32)
    var tokens = vector<u32>()
    if(!tokenize(src, &mut tokens, chain_limit, nice, lazy)) { return false }
    emit_fixed(&tokens, &mut w)
    if(w.failed) { return false }
    var table = crc32_build()
    var crc = crc32_bytes(src, &table)
    bitout_put_u32_le(&mut w, crc)
    bitout_put_u32_le(&mut w, src.size() as u32)
    if(w.failed) { return false }
    out.clear()
    if(!out.try_reserve(w.bytes.size())) { return false }
    var i : size_t = 0u
    while(i < w.bytes.size()) {
        if(!out.try_push(w.bytes.at(i))) { return false }
        i = i + 1u
    }
    return true
}

// Benchmark-local safe LZ4 block and frame codec.
// Standard LZ4 block sequence format and LZ4 frame format v1.6.x
// (independent 64 KiB blocks, content size present, XXH32 header checksum).

using namespace std;

const LZ4_PRIME1 : u32 = 2654435761u32
const LZ4_PRIME2 : u32 = 2246822519u32
const LZ4_PRIME3 : u32 = 3266489917u32
const LZ4_PRIME4 : u32 = 668265263u32
const LZ4_PRIME5 : u32 = 374761393u32

func rotl32(x : u32, r : u32) : u32 {
    var lx : u64 = x as u64
    var left = (lx << (r as u64)) & 0xFFFFFFFFu64
    var right = lx >> ((32u32 - r) as u64)
    return (left | right) as u32
}

func read32_le(data : &vector<u8>, p : size_t) : u32 {
    var v : u32 = data.at(p) as u32
    v = v | ((data.at(p + 1u) as u32) << 8u32)
    v = v | ((data.at(p + 2u) as u32) << 16u32)
    v = v | ((data.at(p + 3u) as u32) << 24u32)
    return v
}

func xxh_round(acc : u32, input : u32) : u32 {
    var a = acc + (input * LZ4_PRIME2)
    a = rotl32(a, 13u32)
    return a * LZ4_PRIME1
}

func xxh32(data : &vector<u8>, seed : u32) : u32 {
    var n = data.size()
    var p : size_t = 0u
    var h : u32 = 0u32
    if(n >= 16u) {
        var v1 = seed + LZ4_PRIME1 + LZ4_PRIME2
        var v2 = seed + LZ4_PRIME2
        var v3 = seed
        var v4 = seed - LZ4_PRIME1
        while(p + 16u <= n) {
            v1 = xxh_round(v1, read32_le(data, p))
            v2 = xxh_round(v2, read32_le(data, p + 4u))
            v3 = xxh_round(v3, read32_le(data, p + 8u))
            v4 = xxh_round(v4, read32_le(data, p + 12u))
            p = p + 16u
        }
        h = rotl32(v1, 1u32) + rotl32(v2, 7u32) + rotl32(v3, 12u32) + rotl32(v4, 18u32)
    } else {
        h = seed + LZ4_PRIME5
    }
    h = h + (n as u32)
    while(p + 4u <= n) {
        h = h + (read32_le(data, p) * LZ4_PRIME3)
        h = rotl32(h, 17u32) * LZ4_PRIME4
        p = p + 4u
    }
    while(p < n) {
        h = h + ((data.at(p) as u32) * LZ4_PRIME5)
        h = rotl32(h, 11u32) * LZ4_PRIME1
        p = p + 1u
    }
    h = h ^ (h >> 15u32)
    h = h * LZ4_PRIME2
    h = h ^ (h >> 13u32)
    h = h * LZ4_PRIME3
    h = h ^ (h >> 16u32)
    return h
}

func push_u32_le_bytes(out : &mut vector<u8>, value : u32) {
    out.push((value & 0xFFu32) as u8)
    out.push(((value >> 8u32) & 0xFFu32) as u8)
    out.push(((value >> 16u32) & 0xFFu32) as u8)
    out.push(((value >> 24u32) & 0xFFu32) as u8)
}

func push_u64_le_bytes(out : &mut vector<u8>, value : u64) {
    var i : u32 = 0u32
    while(i < 8u32) {
        out.push(((value >> ((i * 8u32)) as u64) & 0xFFu64) as u8)
        i = i + 1u32
    }
}

func hash4_prefix(data : &vector<u8>, p : size_t) : size_t {
    var v = read32_le(data, p)
    v = v * LZ4_PRIME1
    return (((v >> 18u32) & 16383u32) as size_t)
}

func emit_len_bytes(out : &mut vector<u8>, rem_in : size_t) {
    var rem = rem_in
    while(rem >= 255u) {
        out.push(255u8)
        rem = rem - 255u
    }
    out.push(rem as u8)
}

func emit_match_seq(out : &mut vector<u8>, src : &vector<u8>, anchor : size_t, pos : size_t, offset : size_t, mlen : size_t) {
    var lit_len = pos - anchor
    var mc = mlen - 4u
    var token : u32 = 0u32
    if(lit_len >= 15u) {
        token = token | (15u32 << 4u32)
    } else {
        token = token | ((lit_len as u32) << 4u32)
    }
    if(mc >= 15u) {
        token = token | 15u32
    } else {
        token = token | (mc as u32)
    }
    out.push(token as u8)
    if(lit_len >= 15u) {
        emit_len_bytes(out, lit_len - 15u)
    }
    var k : size_t = 0u
    while(k < lit_len) {
        out.push(src.at(anchor + k))
        k = k + 1u
    }
    out.push(((offset as u32) & 0xFFu32) as u8)
    out.push((((offset as u32) >> 8u32) & 0xFFu32) as u8)
    if(mc >= 15u) {
        emit_len_bytes(out, mc - 15u)
    }
}

func lz4_block_compress(src : &vector<u8>, out : &mut vector<u8>) : bool {
    out.clear()
    var n = src.size()
    if(!out.try_reserve(n + (n / 255u) + 16u)) { return false }
    if(n == 0u) {
        out.push(0u8)
        return true
    }
    var head = vector<size_t>()
    if(!head.try_reserve(16384u)) { return false }
    var z : size_t = 0u
    while(z < 16384u) {
        if(!head.try_push(0u)) { return false }
        z = z + 1u
    }
    var anchor : size_t = 0u
    var pos : size_t = 0u
    var limit = n - 5u
    while(pos + 12u <= n) {
        var h = hash4_prefix(src, pos)
        var ref = head.at(h)
        head.set(h, pos + 1u)
        if(ref != 0u) {
            var refpos = ref - 1u
            var offset = pos - refpos
            if(offset > 0u && offset <= 65535u &&
               src.at(refpos) == src.at(pos) &&
               src.at(refpos + 1u) == src.at(pos + 1u) &&
               src.at(refpos + 2u) == src.at(pos + 2u) &&
               src.at(refpos + 3u) == src.at(pos + 3u)) {
                var mlen : size_t = 4u
                while(pos + mlen < limit && src.at(refpos + mlen) == src.at(pos + mlen)) {
                    mlen = mlen + 1u
                }
                emit_match_seq(out, src, anchor, pos, offset, mlen)
                var k = pos + 1u
                var mend = pos + mlen
                while(k < mend) {
                    if(k + 4u <= n) {
                        var hk = hash4_prefix(src, k)
                        head.set(hk, k + 1u)
                    }
                    k = k + 1u
                }
                pos = mend
                anchor = mend
                continue
            }
        }
        pos = pos + 1u
    }
    var lit_len = n - anchor
    var token : u32 = 0u32
    if(lit_len >= 15u) {
        token = 15u32 << 4u32
    } else {
        token = (lit_len as u32) << 4u32
    }
    out.push(token as u8)
    if(lit_len >= 15u) {
        emit_len_bytes(out, lit_len - 15u)
    }
    var k : size_t = 0u
    while(k < lit_len) {
        out.push(src.at(anchor + k))
        k = k + 1u
    }
    return true
}

func lz4_block_decompress(src : &vector<u8>, max_out : size_t, out : &mut vector<u8>) : bool {
    out.clear()
    if(!out.try_reserve(max_out)) { return false }
    var n = src.size()
    var ip : size_t = 0u
    while(ip < n) {
        var token = src.at(ip)
        ip = ip + 1u
        var lit : u32 = (token as u32) >> 4u32
        if(lit == 15u32) {
            var reading = true
            while(reading) {
                if(ip >= n) { return false }
                var b = src.at(ip)
                ip = ip + 1u
                lit = lit + (b as u32)
                if(b != 255u8) { reading = false }
            }
        }
        var lit_len = lit as size_t
        if(lit_len > max_out || out.size() > max_out - lit_len) { return false }
        if(lit_len > n - ip) { return false }
        var k : size_t = 0u
        while(k < lit_len) {
            if(!out.try_push(src.at(ip + k))) { return false }
            k = k + 1u
        }
        ip = ip + lit_len
        if(ip >= n) {
            return true
        }
        if(ip + 2u > n) { return false }
        var offset : size_t = ((src.at(ip) as size_t) | ((src.at(ip + 1u) as size_t) << 8u))
        ip = ip + 2u
        if(offset == 0u || offset > out.size()) { return false }
        var ml : u32 = (token as u32) & 15u32
        if(ml == 15u32) {
            var reading = true
            while(reading) {
                if(ip >= n) { return false }
                var b = src.at(ip)
                ip = ip + 1u
                ml = ml + (b as u32)
                if(b != 255u8) { reading = false }
            }
        }
        var mlen = (ml as size_t) + 4u
        if(mlen > max_out || out.size() > max_out - mlen) { return false }
        var j : size_t = 0u
        while(j < mlen) {
            var bidx = out.size() - offset
            var bval = out.at(bidx)
            if(!out.try_push(bval)) { return false }
            j = j + 1u
        }
    }
    return true
}

func lz4_frame_compress(src : &vector<u8>, out : &mut vector<u8>) : bool {
    out.clear()
    if(!out.try_reserve(src.size() + (src.size() / 255u) + 64u)) { return false }
    out.push(0x04u8)
    out.push(0x22u8)
    out.push(0x4Du8)
    out.push(0x18u8)
    var flg : u8 = 0x68u8
    var bd : u8 = 0x40u8
    out.push(flg)
    out.push(bd)
    var desc = vector<u8>()
    desc.push(flg)
    desc.push(bd)
    var size_bytes = vector<u8>()
    push_u64_le_bytes(&mut size_bytes, src.size() as u64)
    var si : size_t = 0u
    while(si < 8u) {
        var sb = size_bytes.at(si)
        out.push(sb)
        desc.push(sb)
        si = si + 1u
    }
    var hc = xxh32(&desc, 0u32)
    out.push(((hc >> 8u32) & 0xFFu32) as u8)
    var pos : size_t = 0u
    while(pos < src.size()) {
        var len = src.size() - pos
        if(len > 65536u) { len = 65536u }
        var chunk = vector<u8>()
        if(!chunk.try_reserve(len)) { return false }
        var i : size_t = 0u
        while(i < len) {
            if(!chunk.try_push(src.at(pos + i))) { return false }
            i = i + 1u
        }
        var comp = vector<u8>()
        if(!lz4_block_compress(&chunk, &mut comp)) { return false }
        if(comp.size() >= len) {
            push_u32_le_bytes(out, 0x80000000u32 | (len as u32))
            var j : size_t = 0u
            while(j < len) {
                out.push(chunk.at(j))
                j = j + 1u
            }
        } else {
            push_u32_le_bytes(out, comp.size() as u32)
            var j : size_t = 0u
            while(j < comp.size()) {
                out.push(comp.at(j))
                j = j + 1u
            }
        }
        pos = pos + len
    }
    push_u32_le_bytes(out, 0u32)
    return true
}

func lz4_frame_decompress(src : &vector<u8>, out : &mut vector<u8>) : bool {
    out.clear()
    if(src.size() < 7u) { return false }
    if(src.at(0u) != 0x04u8 || src.at(1u) != 0x22u8 || src.at(2u) != 0x4Du8 || src.at(3u) != 0x18u8) {
        return false
    }
    var ip : size_t = 4u
    var flg = src.at(ip)
    ip = ip + 1u
    var bd = src.at(ip)
    ip = ip + 1u
    var version = ((flg as u32) >> 6u32) & 3u32
    if(version != 1u32) { return false }
    if((flg & 0x02u8) != 0u8) { return false }
    var b_indep = (flg & 0x20u8) != 0u8
    if(!b_indep) { return false }
    var b_checksum = (flg & 0x10u8) != 0u8
    var c_size_flag = (flg & 0x08u8) != 0u8
    var c_checksum = (flg & 0x04u8) != 0u8
    var dict_flag = (flg & 0x01u8) != 0u8
    if(b_checksum || c_checksum || dict_flag) { return false }
    if((bd & 0x8Fu8) != 0u8) { return false }
    var bd_code = ((bd as u32) >> 4u32) & 7u32
    var max_block : size_t = 0u
    if(bd_code == 4u32) {
        max_block = 65536u
    } else if(bd_code == 5u32) {
        max_block = 262144u
    } else if(bd_code == 6u32) {
        max_block = 1048576u
    } else if(bd_code == 7u32) {
        max_block = 4194304u
    } else {
        return false
    }
    var desc = vector<u8>()
    desc.push(flg)
    desc.push(bd)
    var content_size : u64 = 0u64
    if(c_size_flag) {
        if(ip + 8u > src.size()) { return false }
        var k : u32 = 0u32
        while(k < 8u32) {
            var sb = src.at(ip + (k as size_t))
            desc.push(sb)
            content_size = content_size | ((sb as u64) << ((k * 8u32) as u64))
            k = k + 1u32
        }
        ip = ip + 8u
    }
    if(ip >= src.size()) { return false }
    var hc = xxh32(&desc, 0u32)
    var expected_hc = ((hc >> 8u32) & 0xFFu32) as u8
    if(src.at(ip) != expected_hc) { return false }
    ip = ip + 1u
    var reading = true
    while(reading) {
        if(ip + 4u > src.size()) { return false }
        var bsize = read32_le(src, ip)
        ip = ip + 4u
        if(bsize == 0u32) {
            reading = false
            break
        }
        var uncompressed = (bsize & 0x80000000u32) != 0u32
        var blen = (bsize & 0x7FFFFFFFu32) as size_t
        if(blen > max_block) { return false }
        if(blen > src.size() - ip) { return false }
        if(uncompressed) {
            var k : size_t = 0u
            while(k < blen) {
                if(!out.try_push(src.at(ip + k))) { return false }
                k = k + 1u
            }
            ip = ip + blen
        } else {
            var bsrc = vector<u8>()
            if(!bsrc.try_reserve(blen)) { return false }
            var k : size_t = 0u
            while(k < blen) {
                if(!bsrc.try_push(src.at(ip + k))) { return false }
                k = k + 1u
            }
            var bout = vector<u8>()
            if(!lz4_block_decompress(&bsrc, max_block, &mut bout)) { return false }
            var j : size_t = 0u
            while(j < bout.size()) {
                if(!out.try_push(bout.at(j))) { return false }
                j = j + 1u
            }
            ip = ip + blen
        }
    }
    if(c_size_flag && ((out.size() as u64) != content_size)) { return false }
    return true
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
        var tmp = (crc ^ (data.at(i) as u32)) & 0xFFu32
        crc = table.at(tmp as size_t) ^ (crc >> 8u32)
        i = i + 1u
    }
    return crc ^ 0xFFFFFFFFu32
}

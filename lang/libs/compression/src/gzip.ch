// ===== gzip (RFC 1952) — precompressed assets =====
//
// A browser caches compressed bytes, not decoded ones, so shipping a JS bundle
// gzipped is a transfer-size win on every request that is not already behind a
// compressing CDN. This is the repo's own encoder and decoder, so a build never
// depends on a native zlib being present on the machine doing the build.
//
// The deflate stream is our own LZ77 (32 KiB window, hash chains over 3-byte
// prefixes) with **lazy matching**, encoded either as a fixed-Huffman block or,
// when that is smaller, a dynamic-Huffman one: the token stream is parsed first,
// the code tables are built from its frequencies, and the exact bit cost of both
// block types is compared before anything is written. Compression is a
// build-time cost (`StaticSite.build()`), never per request.
//
// Bit order follows the spec exactly and is the part that is easy to get wrong:
// deflate packs bits into bytes low-bit first, while a Huffman code is written
// most-significant bit first (`gz_put_bits` vs `gz_put_code`). The decoder mirrors
// that, which is why `gunzip` can verify `gzip`'s output in-process (the library
// tests round-trip, and `scripts/static-site-test.sh` cross-checks with node's
// zlib so an outside implementation agrees too).
//
// Determinism: the gzip header carries no timestamp (`MTIME = 0`) and the encoder
// has no randomness, so the same input always produces the same bytes and a
// content hash still names the output it describes.

public namespace compression {

using std::Result;
using std::string_view;
using std::vector;

// ── Bit output ───────────────────────────────────────────────────────────────

// `<<` and `>>` widen their result to `long` even when both operands are `uint`,
// and a `long` then does not assign back to a `uint`. These keep the bit
// arithmetic in `uint` with one cast each, instead of one at every shift.
func gz_shl(value : uint, n : uint) : uint {
    return (value << n) as uint
}

func gz_shr(value : uint, n : uint) : uint {
    return (value >> n) as uint
}

// Accumulates bits into bytes, low-bit first. `failed` is set when the output
// buffer cannot grow: the caller turns that into `CompressionError.OutOfMemory()`
// instead of a panic.
struct GzOut {
    var bytes : vector<u8>
    // A 64-bit accumulator, not a byte-at-a-time one: a Huffman code is up to 9
    // bits, so `acc`/`count` hold a whole code plus the previous partial byte and
    // a call emits its bytes with a shift instead of a loop over bits. The bit
    // stream is unchanged; this is the same encoder, written so a 3 KB page does
    // not cost 20,000 function calls.
    var acc : u64
    var count : u64
    var failed : bool
}

// Built in place by the caller, never returned from a helper: a struct holding a
// `vector` must not be copied out of a function (the copy shares the buffer with
// the temporary that owns it, which then frees it).
func gz_out_init(out : &mut GzOut) {
    if(!out.bytes.try_reserve(4096)) { out.failed = true }
}

func gz_push_byte(out : &mut GzOut, value : uint) {
    if(out.failed) { return }
    if(!out.bytes.try_push(value as u8)) { out.failed = true }
}

func gz_put_bit(out : &mut GzOut, bit : uint) {
    gz_put_bits(out, bit & 1, 1)
}

// `n` bits of `value`, least-significant bit first: headers, lengths, distances.
func gz_put_bits(out : &mut GzOut, value : uint, n : uint) {
    if(out.failed || n == 0) { return }
    var v : u64 = value as u64
    if(n < 32) { v = v & (((1 as u64) << (n as u64)) - 1) }
    out.acc = out.acc | (v << out.count)
    out.count = out.count + (n as u64)
    while(out.count >= 8) {
        gz_push_byte(out, (out.acc & 0xFF) as uint)
        out.acc = out.acc >> 8
        out.count = out.count - 8
    }
}

// A Huffman code, most-significant bit first (deflate packs codes that way).
// Reversing first and then writing least-significant bit first is the same bit
// sequence, and it is one bulk write instead of a call per bit.
func gz_put_code(out : &mut GzOut, code : uint, n : uint) {
    var reversed : uint = 0
    var i : uint = 0
    while(i < n) {
        reversed = gz_shl(reversed, 1) | (gz_shr(code, i) & 1)
        i = i + 1
    }
    gz_put_bits(out, reversed, n)
}

// Pad the last byte with zero bits so the next field starts byte-aligned.
func gz_align(out : &mut GzOut) {
    if(out.failed || out.count == 0) { return }
    gz_push_byte(out, (out.acc & 0xFF) as uint)
    out.acc = 0
    out.count = 0
}

func gz_put_u32_le(out : &mut GzOut, value : uint) {
    gz_put_bits(out, value & 0xFF, 8)
    gz_put_bits(out, gz_shr(value, 8) & 0xFF, 8)
    gz_put_bits(out, gz_shr(value, 16) & 0xFF, 8)
    gz_put_bits(out, gz_shr(value, 24) & 0xFF, 8)
}

// ── The fixed Huffman literal/length code (RFC 1951 §3.2.6) ──────────────────

func gz_put_literal(out : &mut GzOut, sym : uint) {
    if(sym <= 143) {
        gz_put_code(out, 0x30 + sym, 8)
    } else if(sym <= 255) {
        gz_put_code(out, 0x190 + (sym - 144), 9)
    } else if(sym <= 279) {
        gz_put_code(out, sym - 256, 7)
    } else {
        gz_put_code(out, 0xC0 + (sym - 280), 8)
    }
}

// The length code (257..285) for a match of `len` bytes (3..258).
func gz_length_code(len : uint) : uint {
    if(len >= 258) { return 285 }
    if(len <= 10) { return 257 + (len - 3) }
    if(len <= 18) { return 265 + gz_shr(len - 11, 1) }
    if(len <= 34) { return 269 + gz_shr(len - 19, 2) }
    if(len <= 66) { return 273 + gz_shr(len - 35, 3) }
    if(len <= 130) { return 277 + gz_shr(len - 67, 4) }
    return 281 + gz_shr(len - 131, 5)
}

func gz_length_extra(code : uint) : uint {
    if(code <= 264) { return 0 }
    if(code <= 268) { return 1 }
    if(code <= 272) { return 2 }
    if(code <= 276) { return 3 }
    if(code <= 280) { return 4 }
    if(code <= 284) { return 5 }
    return 0
}

// First length a code covers; the extra bits select within its range.
func gz_length_base(code : uint) : uint {
    if(code <= 264) { return 3 + (code - 257) }
    if(code <= 268) { return 11 + gz_shl(code - 265, 1) }
    if(code <= 272) { return 19 + gz_shl(code - 269, 2) }
    if(code <= 276) { return 35 + gz_shl(code - 273, 3) }
    if(code <= 280) { return 67 + gz_shl(code - 277, 4) }
    if(code <= 284) { return 131 + gz_shl(code - 281, 5) }
    return 258
}

// The distance code (0..29) for a match `dist` bytes back (1..32768).
func gz_dist_code(dist : uint) : uint {
    if(dist >= 24577) { return 29 }
    if(dist >= 16385) { return 28 }
    if(dist >= 12289) { return 27 }
    if(dist >= 8193) { return 26 }
    if(dist >= 6145) { return 25 }
    if(dist >= 4097) { return 24 }
    if(dist >= 3073) { return 23 }
    if(dist >= 2049) { return 22 }
    if(dist >= 1537) { return 21 }
    if(dist >= 1025) { return 20 }
    if(dist >= 769) { return 19 }
    if(dist >= 513) { return 18 }
    if(dist >= 385) { return 17 }
    if(dist >= 257) { return 16 }
    if(dist >= 193) { return 15 }
    if(dist >= 129) { return 14 }
    if(dist >= 97) { return 13 }
    if(dist >= 65) { return 12 }
    if(dist >= 49) { return 11 }
    if(dist >= 33) { return 10 }
    if(dist >= 25) { return 9 }
    if(dist >= 17) { return 8 }
    if(dist >= 13) { return 7 }
    if(dist >= 9) { return 6 }
    if(dist >= 7) { return 5 }
    if(dist >= 5) { return 4 }
    if(dist >= 4) { return 3 }
    if(dist >= 3) { return 2 }
    if(dist >= 2) { return 1 }
    return 0
}

func gz_dist_extra(code : uint) : uint {
    if(code <= 3) { return 0 }
    return gz_shr(code, 1) - 1
}

// First distance a code covers. Codes 0..3 are single distances; from 4 on each
// code covers `2^extra` consecutive distances, so summing the previous ranges is
// both exact and shorter than a 30-entry table that has to stay in step with
// `gz_dist_extra`.
func gz_dist_base(code : uint) : uint {
    var base : uint = 1
    var c : uint = 0
    while(c < code) {
        base = base + gz_shl(1, gz_dist_extra(c))
        c = c + 1
    }
    return base
}

// ── LZ77 ─────────────────────────────────────────────────────────────────────

// The hash slot for `p` in a table of `hsize` entries. A short input gets a short
// table (see `gz_tokenize`), so the slot is reduced into range here — one
// division per position, versus zeroing 256 KB of table per call.
func gz_hash_slot(src : &[u8], p : size_t, hsize : size_t) : size_t {
    var h = gz_hash_at_raw(src, p)
    if(h >= hsize) { h = h % hsize }
    return h
}

func gz_hash_at_raw(src : &[u8], p : size_t) : size_t {
    var v = gz_shl(unsafe(*src.at(p)) as uint, 16)
    v = v | gz_shl(unsafe(*src.at(p + 1)) as uint, 8)
    v = v | (unsafe(*src.at(p + 2)) as uint)
    v = v * (2654435761 as uint)
    return gz_shr(v, 17) & (32767 as size_t)
}

// Record position `p` as the newest occurrence of its 3-byte prefix.
// `head` stores `position + 1` (0 = empty), so a zeroed vector is already valid.
func gz_insert(src : &[u8], head : &mut vector<size_t>, prev : &mut vector<size_t>, p : size_t) {
    if(p + 2 >= src.size()) { return }
    if(p >= prev.size()) { return }
    if(head.size() == 0) { return }
    var h = gz_hash_slot(src, p, head.size())
    if(h >= head.size()) { return }
    unsafe {
        *prev.get_ptr(p) = *head.get_ptr(h)
        *head.get_ptr(h) = p + 1
    }
}

// The best match found at one position: length 0 means "no match".
struct GzMatch {
    var len : size_t
    var dist : size_t
}

// Longest match for `pos` in the hash chain, searching at most `MAX_CHAIN` older
// occurrences. `min_len` is the length to beat: a candidate no longer than that
// cannot improve on a match the caller already has, and `NICE_MATCH` stops the
// search once a match is long enough that more chain walking is not worth it.
func gz_find_match(src : &[u8], head : &vector<size_t>, prev : &vector<size_t>, pos : size_t, min_len : size_t) : GzMatch {
    const WSIZE : size_t = 32768
    const MAX_MATCH : size_t = 258
    const MAX_CHAIN : uint = 512
    const NICE_MATCH : size_t = 128
    var best = GzMatch { len : 0, dist : 0 }
    var n = src.size()
    // A 3-byte hash needs three readable bytes; two left at the end cannot match.
    if(pos + 2 >= n) { return best }
    var max_len = n - pos
    if(max_len > MAX_MATCH) { max_len = MAX_MATCH }
    if(max_len <= min_len) { return best }
    var cand = head.at(gz_hash_slot(src, pos, head.size()))
    var chain : uint = 0
    // Newest occurrence first; a chain of older ones. Once a candidate is
    // farther back than the window, every later one is too (the chain is
    // ordered by decreasing position), so stop.
    while(cand != 0 && chain < MAX_CHAIN) {
        var cand_pos = cand - 1
        var dist = pos - cand_pos
        if(dist > WSIZE) { break }
        // A candidate cannot beat `best.len` if it starts with a byte that
        // differs from the one after the best match.
        if(unsafe(*src.at(cand_pos + best.len)) == unsafe(*src.at(pos + best.len))) {
            var l : size_t = 0
            while(l < max_len && unsafe(*src.at(cand_pos + l)) == unsafe(*src.at(pos + l))) {
                l = l + 1
            }
            if(l > best.len) {
                best.len = l
                best.dist = dist
                if(l >= max_len || l >= NICE_MATCH) { break }
            }
        }
        cand = prev.at(cand_pos)
        chain = chain + 1
    }
    return best
}

// ── Tokens ──────────────────────────────────────────────────────────────────

// A token is a literal byte (0..255), or a match when bit 31 is set, packed as
// `0x80000000 | (length << 16) | distance`. Length is at most 258 (nine bits)
// and distance at most 32768 (sixteen bits), so the flag sits above both.
func gz_token_is_match(t : u32) : bool {
    return (t & (0x80000000 as u32)) != 0
}

func gz_token_len(t : u32) : uint {
    return gz_shr(t as uint, 16) & 511
}

func gz_token_dist(t : u32) : uint {
    return (t as uint) & 65535
}

// LZ77 over the whole input, appending tokens. This is the lazy-matching parser
// described above; it no longer writes bits, because the block type is chosen
// from the token stream afterwards.
func gz_tokenize(src : &[u8], tokens : &mut vector<u32>) : bool {
    const HSIZE : size_t = 32768
    const MIN_MATCH : size_t = 3

    var n = src.size()
    // The hash table is sized for the input, not always for a full window: a 2.5 KB
    // page zeroed a 32,768-entry table (256 KB of `memset`) per compression, which
    // cost more than the encoding. `gz_insert` skips a hash that is past the end of
    // a small table, so a short input loses some chain depth and stays correct.
    var hsize = HSIZE
    if(n < hsize) { hsize = n }
    if(hsize == 0) { hsize = 1 }
    var head = vector<size_t>()
    var prev = vector<size_t>()
    if(!head.try_reserve(hsize) || !prev.try_reserve(n) || !tokens.try_reserve(n / 2 + 16)) {
        return false
    }
    var z : size_t = 0
    while(z < hsize) {
        if(!head.try_push(0)) { return false }
        z = z + 1
    }
    z = 0
    while(z < n) {
        if(!prev.try_push(0)) { return false }
        z = z + 1
    }

    var pos : size_t = 0
    // A match found one byte ahead while deciding whether to be lazy. The
    // position it was found at has not been consumed yet, so the next iteration
    // reuses it instead of searching the same chain twice.
    var pending = GzMatch { len : 0, dist : 0 }
    var pending_valid = false
    while(pos < n) {
        var m = GzMatch { len : 0, dist : 0 }
        if(pending_valid) {
            m = pending
            pending_valid = false
        } else {
            m = gz_find_match(src, &head, &prev, pos, 0)
        }

        // Lazy matching: a match at `pos` may be shorter than one starting at
        // `pos + 1`, and emitting the literal then the longer match is a net
        // win. `pos` is inserted first so the search at `pos + 1` can find it
        // as a distance-1 candidate, exactly as zlib does.
        var checked_next = false
        if(m.len >= MIN_MATCH && pos + 1 < n) {
            gz_insert(src, &mut head, &mut prev, pos)
            var next = gz_find_match(src, &head, &prev, pos + 1, m.len)
            if(next.len > m.len) {
                if(!tokens.try_push(unsafe(*src.at(pos)) as u32)) { return false }
                pos = pos + 1
                pending = next
                pending_valid = true
                continue
            }
            checked_next = true
        }

        if(m.len >= MIN_MATCH) {
            var packed : u32 = (0x80000000 as u32) | ((m.len as u32) << 16) | (m.dist as u32)
            if(!tokens.try_push(packed)) { return false }
            var k = pos
            if(checked_next) { k = pos + 1 }
            while(k < pos + m.len) {
                gz_insert(src, &mut head, &mut prev, k)
                k = k + 1
            }
            pos = pos + m.len
        } else {
            if(!tokens.try_push(unsafe(*src.at(pos)) as u32)) { return false }
            gz_insert(src, &mut head, &mut prev, pos)
            pos = pos + 1
        }
    }
    return true
}

// ── Fixed-Huffman block ─────────────────────────────────────────────────────

func gz_fixed_literal_bits(sym : uint) : uint {
    if(sym <= 143) { return 8 }
    if(sym <= 255) { return 9 }
    if(sym <= 279) { return 7 }
    return 8
}

func gz_emit_fixed(tokens : &vector<u32>, out : &mut GzOut) {
    gz_put_bits(out, 1, 1)   // BFINAL
    gz_put_bits(out, 1, 2)   // BTYPE = 01, fixed Huffman
    var i : size_t = 0
    while(i < tokens.size()) {
        var t = tokens.at(i)
        if(gz_token_is_match(t)) {
            var len = gz_token_len(t)
            var dist = gz_token_dist(t)
            var code = gz_length_code(len)
            gz_put_literal(out, code)
            var extra = gz_length_extra(code)
            if(extra > 0) {
                gz_put_bits(out, len - gz_length_base(code), extra)
            }
            var dcode = gz_dist_code(dist)
            gz_put_code(out, dcode, 5)
            var dextra = gz_dist_extra(dcode)
            if(dextra > 0) {
                gz_put_bits(out, dist - gz_dist_base(dcode), dextra)
            }
        } else {
            gz_put_literal(out, t as uint)
        }
        if(out.failed) { return }
        i = i + 1
    }
    gz_put_literal(out, 256)   // end of block
}

func gz_fixed_token_bits(tokens : &vector<u32>) : u64 {
    var bits : u64 = (3 as u64) + (7 as u64)   // block header + end-of-block symbol
    var i : size_t = 0
    while(i < tokens.size()) {
        var t = tokens.at(i)
        if(gz_token_is_match(t)) {
            var code = gz_length_code(gz_token_len(t))
            bits = bits + (gz_fixed_literal_bits(code) as u64)
            bits = bits + (gz_length_extra(code) as u64)
            bits = bits + 5
            bits = bits + (gz_dist_extra(gz_dist_code(gz_token_dist(t))) as u64)
        } else {
            bits = bits + (gz_fixed_literal_bits(t as uint) as u64)
        }
        i = i + 1
    }
    return bits
}

// ── Huffman code lengths ────────────────────────────────────────────────────

func gz_resize_u8(v : &mut vector<u8>, n : size_t, value : u8) : bool {
    while(v.size() < n) {
        if(!v.try_push(value)) { return false }
    }
    return true
}

func gz_resize_u32(v : &mut vector<u32>, n : size_t, value : u32) : bool {
    while(v.size() < n) {
        if(!v.try_push(value)) { return false }
    }
    return true
}

func gz_resize_u16(v : &mut vector<u16>, n : size_t, value : u16) : bool {
    while(v.size() < n) {
        if(!v.try_push(value)) { return false }
    }
    return true
}

// Code lengths for `freq`, limited to `max_bits`, written into `lengths`.
// Returns false on allocation failure (the caller reports OutOfMemory).
//
// A plain Huffman tree first; when it is deeper than the format allows, the
// overflow is repaired the way zlib does it (move a leaf down, give the
// overflowed symbol a sibling) and the resulting length multiset is handed to
// the least frequent symbols first. Length 0 means "symbol unused". At least
// two symbols always get a code: an incomplete tree is accepted by some
// inflaters and rejected by others, and the extra code costs one bit.
public func try_gz_build_lengths(freq : &vector<u32>, lengths : &mut vector<u8>, max_bits : uint) : bool {
    var m = freq.size()
    if(!gz_resize_u8(lengths, m, 0)) { return false }
    var i : size_t = 0
    while(i < m) {
        lengths.set(i, 0)
        i = i + 1
    }

    var nonzero : uint = 0
    var only : size_t = 0
    var total : u64 = 0
    i = 0
    while(i < m) {
        if(freq.at(i) > 0) { nonzero = nonzero + 1; only = i; total = total + (freq.at(i) as u64) }
        i = i + 1
    }
    if(nonzero == 0) {
        lengths.set(0, 1)
        if(m > 1) { lengths.set(1, 1) }
        return true
    }
    if(nonzero == 1) {
        lengths.set(only, 1)
        var other : size_t = 0
        if(only == 0) { other = 1 }
        if(other < m) { lengths.set(other, 1) }
        return true
    }

    var nodes = 2 * m
    var weight = vector<u64>()
    var parent = vector<int>()
    var active = vector<u8>()
    if(!weight.try_reserve(nodes) || !parent.try_reserve(nodes) || !active.try_reserve(nodes)) { return false }
    i = 0
    while(i < nodes) {
        var w : u64 = 0
        var a : u8 = 0
        if(i < m) {
            w = freq.at(i) as u64
            if(freq.at(i) > 0) { a = 1 }
        }
        if(!weight.try_push(w) || !parent.try_push(-1) || !active.try_push(a)) { return false }
        i = i + 1
    }

    var inf : u64 = total + (1 as u64)
    var next : size_t = m
    var merges : uint = nonzero - 1
    var done : uint = 0
    while(done < merges) {
        var a : size_t = nodes
        var b : size_t = nodes
        var aw : u64 = inf
        var bw : u64 = inf
        i = 0
        while(i < next) {
            if(active.at(i) != 0) {
                var w = weight.at(i)
                if(w < aw) {
                    b = a
                    bw = aw
                    a = i
                    aw = w
                } else if(w < bw) {
                    b = i
                    bw = w
                }
            }
            i = i + 1
        }
        weight.set(next, aw + bw)
        parent.set(a, next as int)
        parent.set(b, next as int)
        active.set(a, 0)
        active.set(b, 0)
        active.set(next, 1)
        next = next + 1
        done = done + 1
    }

    var count = vector<u32>()
    if(!gz_resize_u32(&mut count, (max_bits as size_t) + 1, 0)) { return false }
    i = 0
    while(i < m) {
        if(freq.at(i) > 0) {
            var depth : uint = 0
            var p = i
            while(parent.at(p) != -1) {
                p = parent.at(p) as size_t
                depth = depth + 1
            }
            if(depth > max_bits) { depth = max_bits }
            count.set(depth, count.at(depth) + 1)
        }
        i = i + 1
    }
    // The Kraft sum of the clamped lengths, in units of 2^-max_bits. A valid
    // prefix code has at most 2^max_bits, and clamping only ever raises it.
    var limit : u64 = (1 as u64) << (max_bits as u64)
    var kraft : u64 = 0
    var b : uint = 0
    while(b <= max_bits) {
        kraft = kraft + ((count.at(b) as u64) << ((max_bits - b) as u64))
        b = b + 1
    }
    // One repair moves a leaf down a level and reuses the freed slot for an
    // overflowed symbol, lowering the Kraft sum by exactly one. Loop on the
    // measured excess rather than on a count of overlong leaves: an overlong
    // internal node contributes to the excess too, so counting leaves alone
    // under-repairs and leaves the code over-subscribed (codes >= 2^len).
    var guard : uint = 0
    var max_repairs : uint = (m as uint) + max_bits
    while(kraft > limit && guard < max_repairs) {
        var bits : uint = max_bits - 1
        while(bits > 0 && count.at(bits) == 0) { bits = bits - 1 }
        if(count.at(bits) == 0 || count.at(max_bits) == 0) { break }
        count.set(bits, count.at(bits) - 1)
        count.set(bits + 1, count.at(bits + 1) + 2)
        count.set(max_bits, count.at(max_bits) - 1)
        kraft = kraft - 1
        guard = guard + 1
    }

    var syms = vector<size_t>()
    i = 0
    while(i < m) {
        if(freq.at(i) > 0) {
            if(!syms.try_push(i)) { return false }
        }
        i = i + 1
    }
    // Insertion sort by frequency, then by symbol: deterministic on ties.
    var j : size_t = 1
    while(j < syms.size()) {
        var key = syms.at(j)
        var k = j
        while(k > 0) {
            var before = syms.at(k - 1)
            var move = false
            if(freq.at(before) > freq.at(key)) { move = true }
            else if(freq.at(before) == freq.at(key) && before > key) { move = true }
            if(!move) { break }
            syms.set(k, before)
            k = k - 1
        }
        syms.set(k, key)
        j = j + 1
    }
    var idx : size_t = 0
    var len : uint = max_bits
    while(len > 0) {
        var c = count.at(len)
        while(c > 0) {
            lengths.set(syms.at(idx), len as u8)
            idx = idx + 1
            c = c - 1
        }
        len = len - 1
    }
    return true
}

// Pre-A public contract: void return; legacy direct callers cannot observe
// allocation failure. New code should use try_gz_build_lengths().
public func gz_build_lengths(freq : &vector<u32>, lengths : &mut vector<u8>, max_bits : uint) {
    var _ = try_gz_build_lengths(freq, lengths, max_bits)
}

// Canonical codes (RFC 1951 §3.2.2) from code lengths.
public func try_gz_assign_codes(lengths : &vector<u8>, codes : &mut vector<u16>, max_bits : uint) : bool {
    var m = lengths.size()
    if(!gz_resize_u16(codes, m, 0)) { return false }
    var count = vector<u32>()
    if(!gz_resize_u32(&mut count, (max_bits as size_t) + 1, 0)) { return false }
    var i : size_t = 0
    while(i < m) {
        var l = lengths.at(i) as uint
        if(l > 0) { count.set(l, count.at(l) + 1) }
        i = i + 1
    }
    var next = vector<u32>()
    if(!gz_resize_u32(&mut next, (max_bits as size_t) + 2, 0)) { return false }
    var code : uint = 0
    var bits : uint = 1
    while(bits <= max_bits) {
        code = gz_shl(code + count.at(bits - 1), 1)
        next.set(bits, code)
        bits = bits + 1
    }
    i = 0
    while(i < m) {
        var l = lengths.at(i) as uint
        if(l > 0) {
            codes.set(i, next.at(l) as u16)
            next.set(l, next.at(l) + 1)
        }
        i = i + 1
    }
    return true
}

// Pre-A public contract: void return; legacy direct callers cannot observe
// allocation failure. New code should use try_gz_assign_codes().
public func gz_assign_codes(lengths : &vector<u8>, codes : &mut vector<u16>, max_bits : uint) {
    var _ = try_gz_assign_codes(lengths, codes, max_bits)
}

// ── Dynamic-Huffman block ──────────────────────────────────────────────────

// The order deflate writes code-length code lengths in (RFC 1951 §3.2.7).
func gz_cl_order(index : uint) : uint {
    if(index == 0) { return 16 }
    if(index == 1) { return 17 }
    if(index == 2) { return 18 }
    if(index == 3) { return 0 }
    if(index == 4) { return 8 }
    if(index == 5) { return 7 }
    if(index == 6) { return 9 }
    if(index == 7) { return 6 }
    if(index == 8) { return 10 }
    if(index == 9) { return 5 }
    if(index == 10) { return 11 }
    if(index == 11) { return 4 }
    if(index == 12) { return 12 }
    if(index == 13) { return 3 }
    if(index == 14) { return 13 }
    if(index == 15) { return 2 }
    if(index == 16) { return 14 }
    if(index == 17) { return 1 }
    return 15
}

func gz_cl_extra(sym : uint) : uint {
    if(sym == 16) { return 2 }
    if(sym == 17) { return 3 }
    if(sym == 18) { return 7 }
    return 0
}

// Emit a dynamic-Huffman block if its exact bit cost is below the fixed block's;
// return false (having written nothing) otherwise. Costs are counted from the
// same tables that would be emitted, so the choice can never make the output
// bigger than the fixed encoding.
func gz_try_dynamic(tokens : &vector<u32>, out : &mut GzOut) : bool {
    const LIT_CODES : size_t = 286
    const DIST_CODES : size_t = 30
    const MAX_LIT_BITS : uint = 15
    const MAX_DIST_BITS : uint = 15
    const MAX_CL_BITS : uint = 7

    var lit_freq = vector<u32>()
    var dist_freq = vector<u32>()
    if(!gz_resize_u32(&mut lit_freq, LIT_CODES, 0) ||
       !gz_resize_u32(&mut dist_freq, DIST_CODES, 0)) {
        out.failed = true
        return false
    }

    var i : size_t = 0
    while(i < tokens.size()) {
        var t = tokens.at(i)
        if(gz_token_is_match(t)) {
            var code = gz_length_code(gz_token_len(t))
            lit_freq.set(code, lit_freq.at(code) + 1)
            var dcode = gz_dist_code(gz_token_dist(t))
            dist_freq.set(dcode, dist_freq.at(dcode) + 1)
        } else {
            lit_freq.set(t as size_t, lit_freq.at(t as size_t) + 1)
        }
        i = i + 1
    }
    lit_freq.set(256, lit_freq.at(256) + 1)   // end of block

    var lit_len = vector<u8>()
    var dist_len = vector<u8>()
    if(!try_gz_build_lengths(&lit_freq, &mut lit_len, MAX_LIT_BITS) ||
       !try_gz_build_lengths(&dist_freq, &mut dist_len, MAX_DIST_BITS)) {
        out.failed = true
        return false
    }

    var num_lit : uint = 257
    i = 0
    while(i < LIT_CODES) {
        if(lit_len.at(i) != 0) { num_lit = (i as uint) + 1 }
        i = i + 1
    }
    if(num_lit < 257) { num_lit = 257 }
    var num_dist : uint = 1
    i = 0
    while(i < DIST_CODES) {
        if(dist_len.at(i) != 0) { num_dist = (i as uint) + 1 }
        i = i + 1
    }
    if(num_dist < 1) { num_dist = 1 }

    // Run-length code the concatenated code lengths: 16 repeats the previous
    // nonzero length, 17/18 repeat zeros.
    var rle = vector<u32>()
    var total : size_t = (num_lit as size_t) + (num_dist as size_t)
    i = 0
    while(i < total) {
        var v : uint = 0
        if(i < (num_lit as size_t)) {
            v = lit_len.at(i) as uint
        } else {
            v = dist_len.at(i - (num_lit as size_t)) as uint
        }
        var run : size_t = 1
        while(i + run < total) {
            var w : uint = 0
            if(i + run < (num_lit as size_t)) {
                w = lit_len.at(i + run) as uint
            } else {
                w = dist_len.at(i + run - (num_lit as size_t)) as uint
            }
            if(w != v) { break }
            run = run + 1
        }
        if(v == 0) {
            var r = run
            while(r >= 11) {
                var c = r
                if(c > 138) { c = 138 }
                if(!rle.try_push((18 as u32) | (((c - 11) as u32) << 8))) { out.failed = true; return false }
                r = r - c
            }
            while(r >= 3) {
                var c = r
                if(c > 10) { c = 10 }
                if(!rle.try_push((17 as u32) | (((c - 3) as u32) << 8))) { out.failed = true; return false }
                r = r - c
            }
            while(r > 0) {
                if(!rle.try_push(0)) { out.failed = true; return false }
                r = r - 1
            }
        } else {
            if(!rle.try_push(v)) { out.failed = true; return false }
            var r = run - 1
            while(r >= 3) {
                var c = r
                if(c > 6) { c = 6 }
                if(!rle.try_push((16 as u32) | (((c - 3) as u32) << 8))) { out.failed = true; return false }
                r = r - c
            }
            while(r > 0) {
                if(!rle.try_push(v)) { out.failed = true; return false }
                r = r - 1
            }
        }
        i = i + run
    }

    var cl_freq = vector<u32>()
    if(!gz_resize_u32(&mut cl_freq, 19, 0)) {
        out.failed = true
        return false
    }
    i = 0
    while(i < rle.size()) {
        var sym = (rle.at(i) & 0xFF) as size_t
        cl_freq.set(sym, cl_freq.at(sym) + 1)
        i = i + 1
    }
    var cl_len = vector<u8>()
    if(!try_gz_build_lengths(&cl_freq, &mut cl_len, MAX_CL_BITS)) {
        out.failed = true
        return false
    }

    var hclen : uint = 19
    while(hclen > 4 && cl_len.at(gz_cl_order(hclen - 1) as size_t) == 0) { hclen = hclen - 1 }

    // Exact cost of the header: 3 block bits, the three counts, the code-length
    // code lengths, then the run-length symbols with their extra bits.
    var header_bits : u64 = (3 as u64) + (5 as u64) + (5 as u64) + (4 as u64) + (3 as u64) * (hclen as u64)
    i = 0
    while(i < rle.size()) {
        var sym = (rle.at(i) & 0xFF) as uint
        header_bits = header_bits + (cl_len.at(sym) as u64) + (gz_cl_extra(sym) as u64)
        i = i + 1
    }
    var dynamic_bits : u64 = header_bits + (lit_len.at(256) as u64)
    i = 0
    while(i < tokens.size()) {
        var t = tokens.at(i)
        if(gz_token_is_match(t)) {
            var len = gz_token_len(t)
            var dist = gz_token_dist(t)
            var code = gz_length_code(len)
            var dcode = gz_dist_code(dist)
            dynamic_bits = dynamic_bits + (lit_len.at(code) as u64) + (gz_length_extra(code) as u64)
            dynamic_bits = dynamic_bits + (dist_len.at(dcode) as u64) + (gz_dist_extra(dcode) as u64)
        } else {
            dynamic_bits = dynamic_bits + (lit_len.at(t as size_t) as u64)
        }
        i = i + 1
    }
    if(dynamic_bits >= gz_fixed_token_bits(tokens)) { return false }

    var lit_code = vector<u16>()
    var dist_code = vector<u16>()
    var cl_code = vector<u16>()
    if(!try_gz_assign_codes(&lit_len, &mut lit_code, MAX_LIT_BITS) ||
       !try_gz_assign_codes(&dist_len, &mut dist_code, MAX_DIST_BITS) ||
       !try_gz_assign_codes(&cl_len, &mut cl_code, MAX_CL_BITS)) {
        out.failed = true
        return false
    }

    gz_put_bits(out, 1, 1)   // BFINAL
    gz_put_bits(out, 2, 2)   // BTYPE = 10, dynamic Huffman
    gz_put_bits(out, num_lit - 257, 5)
    gz_put_bits(out, num_dist - 1, 5)
    gz_put_bits(out, hclen - 4, 4)
    i = 0
    while(i < (hclen as size_t)) {
        gz_put_bits(out, cl_len.at(gz_cl_order(i as uint) as size_t) as uint, 3)
        i = i + 1
    }
    i = 0
    while(i < rle.size()) {
        var e = rle.at(i)
        var sym = (e & 0xFF) as uint
        var extra = gz_cl_extra(sym)
        gz_put_code(out, cl_code.at(sym) as uint, cl_len.at(sym) as uint)
        if(extra > 0) {
            gz_put_bits(out, (e >> 8) & 0x7F, extra)
        }
        i = i + 1
    }
    i = 0
    while(i < tokens.size()) {
        var t = tokens.at(i)
        if(gz_token_is_match(t)) {
            var len = gz_token_len(t)
            var dist = gz_token_dist(t)
            var code = gz_length_code(len)
            gz_put_code(out, lit_code.at(code) as uint, lit_len.at(code) as uint)
            var lextra = gz_length_extra(code)
            if(lextra > 0) {
                gz_put_bits(out, len - gz_length_base(code), lextra)
            }
            var dcode = gz_dist_code(dist)
            gz_put_code(out, dist_code.at(dcode) as uint, dist_len.at(dcode) as uint)
            var dextra = gz_dist_extra(dcode)
            if(dextra > 0) {
                gz_put_bits(out, dist - gz_dist_base(dcode), dextra)
            }
        } else {
            gz_put_code(out, lit_code.at(t as size_t) as uint, lit_len.at(t as size_t) as uint)
        }
        if(out.failed) { return true }
        i = i + 1
    }
    gz_put_code(out, lit_code.at(256) as uint, lit_len.at(256) as uint)
    return true
}

// One deflate block holding all of `src`: dynamic Huffman when it is smaller,
// fixed Huffman otherwise.
func gz_deflate(src : &[u8], out : &mut GzOut) {
    var tokens = vector<u32>()
    if(!gz_tokenize(src, &mut tokens)) {
        out.failed = true
        return
    }
    if(gz_try_dynamic(&tokens, out)) { return }
    if(out.failed) { return }
    gz_emit_fixed(&tokens, out)
}


// ── CRC-32 (the gzip trailer's integrity check) ──────────────────────────────

func gz_crc32_ptr(data : *u8, n : size_t) : uint {
    var crc : uint = 0xFFFFFFFF
    var i : size_t = 0
    unsafe {
        while(i < n) {
            crc = crc ^ (data[i] as uint)
            var k : uint = 0
            while(k < 8) {
                if((crc & 1) != 0) {
                    crc = gz_shr(crc, 1) ^ (0xEDB88320 as uint)
                } else {
                    crc = gz_shr(crc, 1)
                }
                k = k + 1
            }
            i = i + 1
        }
    }
    return crc ^ (0xFFFFFFFF as uint)
}

// ── Public: compress ────────────────────────────────────────────────────────

/// gzip-compress `data`. The result is a complete RFC 1952 stream (header,
/// deflate body, CRC-32 and input size) that `gunzip` accepts.
///
/// Never falls back to storing the input uncompressed: an asset that is already
/// compressed (a PNG) grows by a few bytes, so a caller that cares compares the
/// two sizes (`StaticSite` only keeps a compressed variant when it is smaller).
public func gzip(data : &[u8]) : Result<vector<u8>, CompressionError> {
    var out = GzOut {
        bytes : vector<u8>(),
        acc : 0,
        count : 0,
        failed : false
    }
    gz_out_init(&mut out)
    if(out.failed) { return Result.Err(CompressionError.OutOfMemory()) }

    gz_put_bits(&mut out, 0x1f, 8)   // magic
    gz_put_bits(&mut out, 0x8b, 8)
    gz_put_bits(&mut out, 8, 8)      // CM = deflate
    gz_put_bits(&mut out, 0, 8)      // FLG = 0 (no name/comment/extra/crc)
    gz_put_bits(&mut out, 0, 32)     // MTIME = 0: deterministic bytes
    gz_put_bits(&mut out, 0, 8)      // XFL
    gz_put_bits(&mut out, 3, 8)      // OS = Unix

    gz_deflate(data, &mut out)
    if(out.failed) { return Result.Err(CompressionError.OutOfMemory()) }
    gz_align(&mut out)

    gz_put_u32_le(&mut out, gz_crc32_ptr(data.data(), data.size()))
    gz_put_u32_le(&mut out, data.size() as uint)
    if(out.failed) { return Result.Err(CompressionError.OutOfMemory()) }

    // Copied into a fresh local rather than moved out of `out.bytes`: moving a
    // `vector` out of a struct field is a shape the compiler does not model
    // correctly today (the field's buffer ends up shared with a temporary that
    // frees it). One copy of a build-time buffer is the cheap side of that.
    var packed = vector<u8>()
    if(!packed.try_reserve(out.bytes.size())) {
        return Result.Err(CompressionError.OutOfMemory())
    }
    var i : size_t = 0
    while(i < out.bytes.size()) {
        if(!packed.try_push(out.bytes.at(i))) {
            return Result.Err(CompressionError.OutOfMemory())
        }
        i = i + 1
    }
    return Result.Ok(packed)
}

// ── Bit input (the decoder) ─────────────────────────────────────────────────

struct GzIn {
    var pos : size_t
    var acc : uint
    var nbits : uint
    var failed : bool
    var oom : bool
}

func gz_read_bit(rd : &mut GzIn, src : &[u8]) : uint {
    if(rd.failed) { return 0 }
    if(rd.nbits == 0) {
        if(rd.pos >= src.size()) {
            rd.failed = true
            return 0
        }
        rd.acc = unsafe(*src.at(rd.pos)) as uint
        rd.pos = rd.pos + 1
        rd.nbits = 8
    }
    const bit = rd.acc & 1
    rd.acc = gz_shr(rd.acc, 1)
    rd.nbits = rd.nbits - 1
    return bit
}

func gz_read_bits(rd : &mut GzIn, src : &[u8], n : uint) : uint {
    var value : uint = 0
    var i : uint = 0
    while(i < n) {
        value = value | gz_shl(gz_read_bit(rd, src), i)
        if(rd.failed) { return 0 }
        i = i + 1
    }
    return value
}

// Huffman codes arrive most-significant bit first.
func gz_read_code(rd : &mut GzIn, src : &[u8], n : uint) : uint {
    var value : uint = 0
    var i : uint = 0
    while(i < n) {
        value = gz_shl(value, 1) | gz_read_bit(rd, src)
        if(rd.failed) { return 0 }
        i = i + 1
    }
    return value
}

// Decode one fixed-Huffman symbol: 7, 8 or 9 bits depending on the prefix.
func gz_read_fixed(rd : &mut GzIn, src : &[u8]) : uint {
    var c = gz_read_code(rd, src, 7)
    if(rd.failed) { return 0xFFFF }
    if(c <= 0x17) { return 256 + c }
    c = gz_shl(c, 1) | gz_read_bit(rd, src)
    if(rd.failed) { return 0xFFFF }
    if(c >= 0x30 && c <= 0xBF) { return c - 0x30 }
    if(c >= 0xC0 && c <= 0xC7) { return 280 + (c - 0xC0) }
    c = gz_shl(c, 1) | gz_read_bit(rd, src)
    if(rd.failed) { return 0xFFFF }
    if(c >= 0x190 && c <= 0x1FF) { return 144 + (c - 0x190) }
    rd.failed = true
    return 0xFFFF
}

// A malformed stream can describe an unbounded output (a "zip bomb", or simply a
// wrong symbol read as a long length), so decoding stops at this many bytes and
// reports invalid data. It is far above any asset this encoder is used for.
func gz_inflate_fixed(rd : &mut GzIn, src : &[u8], out : &mut vector<u8>) {
    const MAX_OUTPUT : size_t = 268435456 as size_t
    while(!rd.failed) {
        if(out.size() > MAX_OUTPUT) { rd.failed = true; return }
        var sym = gz_read_fixed(rd, src)
        if(rd.failed) { return }
        if(sym < 256) {
            if(!out.try_push(sym as u8)) { rd.failed = true; rd.oom = true; return }
            continue
        }
        if(sym == 256) { return }
        // `sym` is the length symbol itself (257..285); the base/extra helpers
        // are indexed by it, not by `sym - 257`.
        if(sym > 285) { rd.failed = true; return }
        var len = gz_length_base(sym) + gz_read_bits(rd, src, gz_length_extra(sym))
        if(rd.failed) { return }
        var dcode = gz_read_code(rd, src, 5)
        if(rd.failed) { return }
        // Fixed-Huffman distance codes are 5 bits, but only 0..29 are defined;
        // 30 and 31 would index past the table the base/extra helpers describe.
        if(dcode > 29) { rd.failed = true; return }
        var dist = gz_dist_base(dcode) + gz_read_bits(rd, src, gz_dist_extra(dcode))
        if(rd.failed) { return }
        if(dist == 0 || (dist as size_t) > out.size()) { rd.failed = true; return }
        var k : uint = 0
        while(k < len) {
            var byte_val = out.at(out.size() - (dist as size_t))
            if(!out.try_push(byte_val)) { rd.failed = true; rd.oom = true; return }
            k = k + 1
        }
    }
}

// A canonical Huffman decoding table (RFC 1951 §3.2.2). Built in place by
// `gz_huff_build`: counts per length, the first code of each length, where that
// length's symbols start in `symbols`, and the symbols ordered by length then
// value. Decoding walks one bit at a time and checks the length prefix.
struct GzHuff {
    var counts : vector<u32>
    var first : vector<u32>
    var offsets : vector<u32>
    var symbols : vector<u32>
    var max_bits : uint
    var failed : bool
    var oom : bool
}

func gz_huff_build(h : &mut GzHuff, lengths : &vector<u8>, max_bits : uint) {
    var m = lengths.size()
    if(!gz_resize_u32(&mut h.counts, (max_bits as size_t) + 1, 0)) {
        h.failed = true
        h.oom = true
        return
    }
    var l : size_t = 0
    while(l <= (max_bits as size_t)) {
        h.counts.set(l, 0)
        l = l + 1
    }
    var i : size_t = 0
    while(i < m) {
        var len = lengths.at(i) as uint
        if(len > 0) {
            if(len > max_bits) { h.failed = true; return }
            h.counts.set(len, h.counts.at(len) + 1)
        }
        i = i + 1
    }
    h.max_bits = 0
    l = 1
    while(l <= (max_bits as size_t)) {
        if(h.counts.at(l) > 0) { h.max_bits = l as uint }
        l = l + 1
    }
    if(!gz_resize_u32(&mut h.first, (max_bits as size_t) + 1, 0) ||
       !gz_resize_u32(&mut h.offsets, (max_bits as size_t) + 1, 0)) {
        h.failed = true
        h.oom = true
        return
    }
    var code : uint = 0
    var off : u32 = 0
    l = 1
    while(l <= (max_bits as size_t)) {
        code = gz_shl(code + h.counts.at(l - 1), 1)
        h.first.set(l, code)
        h.offsets.set(l, off)
        off = off + h.counts.at(l)
        l = l + 1
    }
    h.symbols.clear()
    l = 1
    while(l <= (max_bits as size_t)) {
        i = 0
        while(i < m) {
            if((lengths.at(i) as size_t) == l) {
                if(!h.symbols.try_push(i as u32)) { h.failed = true; h.oom = true; return }
            }
            i = i + 1
        }
        l = l + 1
    }
}

func gz_huff_decode(rd : &mut GzIn, src : &[u8], h : &GzHuff) : uint {
    if(h.failed || h.max_bits == 0) {
        rd.failed = true
        if(h.oom) { rd.oom = true }
        return 0xFFFF
    }
    var code : uint = 0
    var l : uint = 1
    while(l <= h.max_bits) {
        code = gz_shl(code, 1) | gz_read_bit(rd, src)
        if(rd.failed) { return 0xFFFF }
        var cnt = h.counts.at(l) as uint
        var first = h.first.at(l) as uint
        if(cnt > 0 && code >= first && code - first < cnt) {
            return h.symbols.at((h.offsets.at(l) as uint) + (code - first)) as uint
        }
        l = l + 1
    }
    rd.failed = true
    return 0xFFFF
}

// A dynamic-Huffman block (BTYPE = 10): the code tables are described in the
// stream itself, so this is the general inflate path, not just a check for our
// own encoder.
func gz_inflate_dynamic(rd : &mut GzIn, src : &[u8], out : &mut vector<u8>) {
    const MAX_OUTPUT : size_t = 268435456 as size_t
    var hlit = gz_read_bits(rd, src, 5) + 257
    var hdist = gz_read_bits(rd, src, 5) + 1
    var hclen = gz_read_bits(rd, src, 4) + 4
    if(rd.failed) { return }

    var cl_lengths = vector<u8>()
    if(!gz_resize_u8(&mut cl_lengths, 19, 0)) {
        rd.failed = true
        rd.oom = true
        return
    }
    var i : size_t = 0
    while(i < (hclen as size_t)) {
        var sym = gz_cl_order(i as uint)
        cl_lengths.set(sym as size_t, gz_read_bits(rd, src, 3) as u8)
        i = i + 1
    }
    if(rd.failed) { return }
    var cl_huff = GzHuff {
        counts : vector<u32>(),
        first : vector<u32>(),
        offsets : vector<u32>(),
        symbols : vector<u32>(),
        max_bits : 0,
        failed : false,
        oom : false
    }
    gz_huff_build(&mut cl_huff, &cl_lengths, 7)
    if(cl_huff.failed) {
        rd.failed = true
        if(cl_huff.oom) { rd.oom = true }
        return
    }

    var total = (hlit as size_t) + (hdist as size_t)
    var lengths = vector<u8>()
    if(!gz_resize_u8(&mut lengths, total, 0)) {
        rd.failed = true
        rd.oom = true
        return
    }
    i = 0
    while(i < total) {
        var sym = gz_huff_decode(rd, src, &cl_huff)
        if(rd.failed) { return }
        if(sym < 16) {
            lengths.set(i, sym as u8)
            i = i + 1
        } else if(sym == 16) {
            if(i == 0) { rd.failed = true; return }
            var rep = 3 + gz_read_bits(rd, src, 2)
            if(i + (rep as size_t) > total) { rd.failed = true; return }
            var v = lengths.at(i - 1)
            while(rep > 0) {
                lengths.set(i, v)
                i = i + 1
                rep = rep - 1
            }
        } else if(sym == 17 || sym == 18) {
            var rep : uint = 0
            if(sym == 17) {
                rep = 3 + gz_read_bits(rd, src, 3)
            } else {
                rep = 11 + gz_read_bits(rd, src, 7)
            }
            if(rd.failed) { return }
            if(i + (rep as size_t) > total) { rd.failed = true; return }
            while(rep > 0) {
                lengths.set(i, 0)
                i = i + 1
                rep = rep - 1
            }
        } else {
            rd.failed = true
            return
        }
    }

    var lit_lengths = vector<u8>()
    var dist_lengths = vector<u8>()
    if(!gz_resize_u8(&mut lit_lengths, hlit as size_t, 0) ||
       !gz_resize_u8(&mut dist_lengths, hdist as size_t, 0)) {
        rd.failed = true
        rd.oom = true
        return
    }
    i = 0
    while(i < (hlit as size_t)) {
        lit_lengths.set(i, lengths.at(i))
        i = i + 1
    }
    i = 0
    while(i < (hdist as size_t)) {
        dist_lengths.set(i, lengths.at((hlit as size_t) + i))
        i = i + 1
    }
    // The end-of-block symbol must exist or this block can never terminate.
    if(lit_lengths.at(256) == 0) { rd.failed = true; return }
    var lit_huff = GzHuff {
        counts : vector<u32>(),
        first : vector<u32>(),
        offsets : vector<u32>(),
        symbols : vector<u32>(),
        max_bits : 0,
        failed : false,
        oom : false
    }
    var dist_huff = GzHuff {
        counts : vector<u32>(),
        first : vector<u32>(),
        offsets : vector<u32>(),
        symbols : vector<u32>(),
        max_bits : 0,
        failed : false,
        oom : false
    }
    gz_huff_build(&mut lit_huff, &lit_lengths, 15)
    gz_huff_build(&mut dist_huff, &dist_lengths, 15)
    if(lit_huff.failed || dist_huff.failed) {
        rd.failed = true
        if(lit_huff.oom || dist_huff.oom) { rd.oom = true }
        return
    }

    while(!rd.failed) {
        if(out.size() > MAX_OUTPUT) { rd.failed = true; return }
        var sym = gz_huff_decode(rd, src, &lit_huff)
        if(rd.failed) { return }
        if(sym < 256) {
            if(!out.try_push(sym as u8)) { rd.failed = true; rd.oom = true; return }
            continue
        }
        if(sym == 256) { return }
        if(sym > 285) { rd.failed = true; return }
        var len = gz_length_base(sym) + gz_read_bits(rd, src, gz_length_extra(sym))
        if(rd.failed) { return }
        var dsym = gz_huff_decode(rd, src, &dist_huff)
        if(rd.failed) { return }
        if(dsym > 29) { rd.failed = true; return }
        var dist = gz_dist_base(dsym) + gz_read_bits(rd, src, gz_dist_extra(dsym))
        if(rd.failed) { return }
        if(dist == 0 || (dist as size_t) > out.size()) { rd.failed = true; return }
        var k : uint = 0
        while(k < len) {
            var byte_val = out.at(out.size() - (dist as size_t))
            if(!out.try_push(byte_val)) { rd.failed = true; rd.oom = true; return }
            k = k + 1
        }
    }
}

func gz_read_u32_le(data : &[u8], at : size_t) : uint {
    var value = unsafe(*data.at(at)) as uint
    value = value | gz_shl(unsafe(*data.at(at + 1)) as uint, 8)
    value = value | gz_shl(unsafe(*data.at(at + 2)) as uint, 16)
    value = value | gz_shl(unsafe(*data.at(at + 3)) as uint, 24)
    return value
}

// ── Public: decompress ──────────────────────────────────────────────────────

/// Decode a gzip stream produced by `gzip` (or by any encoder that emits stored,
/// fixed-Huffman or dynamic-Huffman blocks). Every malformed stream is rejected
/// rather than producing partial bytes: a truncated body, a bad magic byte, an
/// unknown block type, a distance before the start of the output, a length
/// mismatch, or a CRC-32 that does not match the payload.
///
/// This decoder exists to verify the encoder, not to replace a general-purpose
/// inflater, so it supports exactly the three deflate block types and nothing
/// beyond them (no FEXTRA/FHCRC header fields, for example).
public func gunzip(data : &[u8]) : Result<vector<u8>, CompressionError> {
    if(data.size() < 18) { return Result.Err(CompressionError.InvalidData()) }
    if(unsafe(*data.at(0)) != 0x1f || unsafe(*data.at(1)) != 0x8b) {
        return Result.Err(CompressionError.InvalidData())
    }
    if(unsafe(*data.at(2)) != 8) {
        return Result.Err(CompressionError.UnsupportedAlgorithm())
    }
    var flags = unsafe(*data.at(3))
    // FEXTRA / FHCRC / reserved bits are never emitted here, and skipping them
    // would only add paths this decoder cannot test.
    if((flags & 0xE6) != 0) {
        return Result.Err(CompressionError.UnsupportedAlgorithm())
    }

    var pos : size_t = 10
    if((flags & 0x08) != 0) {
        while(pos < data.size() && unsafe(*data.at(pos)) != 0) { pos = pos + 1 }
        pos = pos + 1
    }
    if((flags & 0x10) != 0) {
        while(pos < data.size() && unsafe(*data.at(pos)) != 0) { pos = pos + 1 }
        pos = pos + 1
    }
    if(pos > data.size()) { return Result.Err(CompressionError.InvalidData()) }

    var rd = GzIn {
        pos : pos,
        acc : 0,
        nbits : 0,
        failed : false,
        oom : false
    }
    var out = vector<u8>()
    var final : uint = 0
    while(final == 0) {
        final = gz_read_bit(&mut rd, data)
        var btype = gz_read_bits(&mut rd, data, 2)
        if(rd.failed) { return Result.Err(CompressionError.InvalidData()) }
        if(btype == 1) {
            gz_inflate_fixed(&mut rd, data, &mut out)
            if(rd.failed) {
                if(rd.oom) { return Result.Err(CompressionError.OutOfMemory()) }
                return Result.Err(CompressionError.InvalidData())
            }
        } else if(btype == 2) {
            gz_inflate_dynamic(&mut rd, data, &mut out)
            if(rd.failed) {
                if(rd.oom) { return Result.Err(CompressionError.OutOfMemory()) }
                return Result.Err(CompressionError.InvalidData())
            }
        } else if(btype == 0) {
            // Stored: the input is byte-aligned after the block header.
            rd.acc = 0
            rd.nbits = 0
            if(rd.pos + 4 > data.size()) { return Result.Err(CompressionError.InvalidData()) }
            var len = gz_read_u32_le(data, rd.pos) & 0xFFFF
            var nlen = gz_shr(gz_read_u32_le(data, rd.pos), 16) & 0xFFFF
            if((len ^ 0xFFFF) != nlen) { return Result.Err(CompressionError.InvalidData()) }
            rd.pos = rd.pos + 4
            if(rd.pos + (len as size_t) > data.size()) {
                return Result.Err(CompressionError.InvalidData())
            }
            var k : uint = 0
            while(k < len) {
                if(!out.try_push(unsafe(*data.at(rd.pos)))) {
                    return Result.Err(CompressionError.OutOfMemory())
                }
                rd.pos = rd.pos + 1
                k = k + 1
            }
        } else {
            return Result.Err(CompressionError.UnsupportedAlgorithm())
        }
    }

    // The trailer starts at the next unread byte: the bit reader consumed the
    // byte holding the end-of-block marker, and the rest of that byte is padding.
    if(rd.pos + 8 > data.size()) { return Result.Err(CompressionError.InvalidData()) }
    var crc_stored = gz_read_u32_le(data, rd.pos)
    var size_stored = gz_read_u32_le(data, rd.pos + 4)
    if(size_stored != (out.size() as uint)) {
        return Result.Err(CompressionError.InvalidData())
    }
    if(crc_stored != gz_crc32_ptr(out.data(), out.size())) {
        return Result.Err(CompressionError.InvalidData())
    }
    return Result.Ok(out)
}

} // end namespace compression

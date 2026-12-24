// Windows Ed25519 verifier: pure Chemical implementation of RFC 8032
// verification (no C shim, no OpenSSL dependency). SHA-512 comes from the
// pure-Chemical `crypto` library; curve arithmetic uses 8x32-bit field limbs.
//
// The inputs to signature verification (public key, message, signature) are
// public data, so the verification path is not required to be constant-time.
public namespace update_feed {

using std::Result;

comptime const ED_P_BYTES : [32]u8 = [
    0xed as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8,
    0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8,
    0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8,
    0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0x7f as u8
]

comptime const ED_L_BYTES : [32]u8 = [
    0xed as u8, 0xd3 as u8, 0xf5 as u8, 0x5c as u8, 0x1a as u8, 0x63 as u8, 0x12 as u8, 0x58 as u8,
    0xd6 as u8, 0x9c as u8, 0xf7 as u8, 0xa2 as u8, 0xde as u8, 0xf9 as u8, 0xde as u8, 0x14 as u8,
    0x00 as u8, 0x00 as u8, 0x00 as u8, 0x00 as u8, 0x00 as u8, 0x00 as u8, 0x00 as u8, 0x00 as u8,
    0x00 as u8, 0x00 as u8, 0x00 as u8, 0x00 as u8, 0x00 as u8, 0x00 as u8, 0x00 as u8, 0x10 as u8
]

comptime const ED_D_BYTES : [32]u8 = [
    0xa3 as u8, 0x78 as u8, 0x59 as u8, 0x13 as u8, 0xca as u8, 0x4d as u8, 0xeb as u8, 0x75 as u8,
    0xab as u8, 0xd8 as u8, 0x41 as u8, 0x41 as u8, 0x4d as u8, 0x0a as u8, 0x70 as u8, 0x00 as u8,
    0x98 as u8, 0xe8 as u8, 0x79 as u8, 0x77 as u8, 0x79 as u8, 0x40 as u8, 0xc7 as u8, 0x8c as u8,
    0x73 as u8, 0xfe as u8, 0x6f as u8, 0x2b as u8, 0xee as u8, 0x6c as u8, 0x03 as u8, 0x52 as u8
]

comptime const ED_D2_BYTES : [32]u8 = [
    0x59 as u8, 0xf1 as u8, 0xb2 as u8, 0x26 as u8, 0x94 as u8, 0x9b as u8, 0xd6 as u8, 0xeb as u8,
    0x56 as u8, 0xb1 as u8, 0x83 as u8, 0x82 as u8, 0x9a as u8, 0x14 as u8, 0xe0 as u8, 0x00 as u8,
    0x30 as u8, 0xd1 as u8, 0xf3 as u8, 0xee as u8, 0xf2 as u8, 0x80 as u8, 0x8e as u8, 0x19 as u8,
    0xe7 as u8, 0xfc as u8, 0xdf as u8, 0x56 as u8, 0xdc as u8, 0xd9 as u8, 0x06 as u8, 0x24 as u8
]

comptime const ED_SQRTM1_BYTES : [32]u8 = [
    0xb0 as u8, 0xa0 as u8, 0x0e as u8, 0x4a as u8, 0x27 as u8, 0x1b as u8, 0xee as u8, 0xc4 as u8,
    0x78 as u8, 0xe4 as u8, 0x2f as u8, 0xad as u8, 0x06 as u8, 0x18 as u8, 0x43 as u8, 0x2f as u8,
    0xa7 as u8, 0xd7 as u8, 0xfb as u8, 0x3d as u8, 0x99 as u8, 0x00 as u8, 0x4d as u8, 0x2b as u8,
    0x0b as u8, 0xdf as u8, 0xc1 as u8, 0x4f as u8, 0x80 as u8, 0x24 as u8, 0x83 as u8, 0x2b as u8
]

comptime const ED_E_INV_BYTES : [32]u8 = [
    0xeb as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8,
    0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8,
    0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8,
    0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0x7f as u8
]

comptime const ED_E_SQRT_BYTES : [32]u8 = [
    0xfe as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8,
    0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8,
    0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8,
    0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0xff as u8, 0x0f as u8
]

comptime const ED_BASE_BYTES : [32]u8 = [
    0x58 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8,
    0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8,
    0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8,
    0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8, 0x66 as u8
]

struct EdPoint {
    var x : [8]u32
    var y : [8]u32
    var z : [8]u32
    var t : [8]u32
}

unsafe func ed_fe_zero(f : *mut u32) { unsafe {
    var i : size_t = 0u
    while(i < 8u) {
        f[i] = 0u32
        i = i + 1u
    }
}}

unsafe func ed_fe_copy(dst : *mut u32, src : *u32) { unsafe {
    var i : size_t = 0u
    while(i < 8u) {
        dst[i] = src[i]
        i = i + 1u
    }
}}

unsafe func ed_fe_one(f : *mut u32) { unsafe {
    ed_fe_zero(f)
    f[0] = 1u32
}}

unsafe func ed_fe_set_small(f : *mut u32, value : u32) { unsafe {
    ed_fe_zero(f)
    f[0] = value
}}

unsafe func ed_fe_decode(f : *mut u32, data : *u8) { unsafe {
    var i : size_t = 0u
    while(i < 8u) {
        var off = i * 4u
        f[i] = (data[off] as u32) |
               ((data[off + 1u] as u32) << 8u) |
               ((data[off + 2u] as u32) << 16u) |
               ((data[off + 3u] as u32) << 24u)
        i = i + 1u
    }
}}

unsafe func ed_fe_encode(data : *mut u8, f : *u32) { unsafe {
    var i : size_t = 0u
    while(i < 8u) {
        var off = i * 4u
        var v = f[i]
        data[off] = (v & 0xFFu32) as u8
        data[off + 1u] = ((v >> 8u) & 0xFFu32) as u8
        data[off + 2u] = ((v >> 16u) & 0xFFu32) as u8
        data[off + 3u] = ((v >> 24u) & 0xFFu32) as u8
        i = i + 1u
    }
}}

unsafe func ed_fe_canonicalize(f : *mut u32) { unsafe {
    var pass : int = 0
    while(pass < 3) {
        var ge : bool = true
        var i : int = 7
        while(i >= 0) {
            var idx = i as size_t
            var pv = ed_p_limb(idx)
            if(f[idx] > pv) {
                ge = true
                i = -1
            } else if(f[idx] < pv) {
                ge = false
                i = -1
            } else {
                i = i - 1
            }
        }
        if(!ge) {
            pass = 3
        } else {
            var borrow : i64 = 0i64
            var j : size_t = 0u
            while(j < 8u) {
                var cur : i64 = (f[j] as i64) - (ed_p_limb(j) as i64) - borrow
                if(cur < 0i64) {
                    cur = cur + 4294967296i64
                    borrow = 1i64
                } else {
                    borrow = 0i64
                }
                f[j] = cur as u32
                j = j + 1u
            }
            pass = pass + 1
        }
    }
}}

unsafe func ed_p_limb(idx : size_t) : u32 { unsafe {
    if(idx == 0u) { return 0xFFFFFFEDu32 }
    if(idx == 7u) { return 0x7FFFFFFFu32 }
    return 0xFFFFFFFFu32
}}

unsafe func ed_fe_is_zero(f : *u32) : bool { unsafe {
    var i : size_t = 0u
    while(i < 8u) {
        if(f[i] != 0u32) { return false }
        i = i + 1u
    }
    return true
}}

unsafe func ed_fe_equal(a : *u32, b : *u32) : bool { unsafe {
    var i : size_t = 0u
    while(i < 8u) {
        if(a[i] != b[i]) { return false }
        i = i + 1u
    }
    return true
}}

unsafe func ed_write_u32_limbs(out : *mut u32, r : *mut u64) { unsafe {
    // Fold any carry out of limb 7 via 2^256 == 38 (mod p) until the
    // representation is normalized to eight 32-bit limbs.
    var round : int = 0
    while(round < 8) {
        var carry : u64 = 0u64
        var i : size_t = 0u
        while(i < 8u) {
            var cur = r[i] + carry
            r[i] = cur & 0xFFFFFFFFu64
            carry = cur >> 32u64
            i = i + 1u
        }
        if(carry == 0u64) {
            round = 8
        } else {
            r[0] = r[0] + carry * 38u64
            round = round + 1
        }
    }
    var j : size_t = 0u
    while(j < 8u) {
        out[j] = r[j] as u32
        j = j + 1u
    }
    ed_fe_canonicalize(out)
}}

unsafe func ed_fe_add(out : *mut u32, a : *u32, b : *u32) { unsafe {
    var r : [8]u64
    var carry : u64 = 0u64
    var i : size_t = 0u
    while(i < 8u) {
        var cur = (a[i] as u64) + (b[i] as u64) + carry
        r[i] = cur & 0xFFFFFFFFu64
        carry = cur >> 32u64
        i = i + 1u
    }
    if(carry > 0u64) {
        r[0] = r[0] + carry * 38u64
    }
    ed_write_u32_limbs(out, &raw mut r[0])
}}

unsafe func ed_fe_neg(out : *mut u32, a : *u32) { unsafe {
    var tmp : [8]u32
    var borrow : i64 = 0i64
    var i : size_t = 0u
    while(i < 8u) {
        var cur : i64 = (ed_p_limb(i) as i64) - (a[i] as i64) - borrow
        if(cur < 0i64) {
            cur = cur + 4294967296i64
            borrow = 1i64
        } else {
            borrow = 0i64
        }
        tmp[i] = cur as u32
        i = i + 1u
    }
    ed_fe_copy(out, &raw mut tmp[0])
    ed_fe_canonicalize(out)
}}

unsafe func ed_fe_sub(out : *mut u32, a : *u32, b : *u32) { unsafe {
    // t = a + p - b, then canonicalize (all inputs canonical < p).
    var t : [8]u64
    var carry : u64 = 0u64
    var i : size_t = 0u
    while(i < 8u) {
        var cur = (a[i] as u64) + (ed_p_limb(i) as u64) + carry
        t[i] = cur & 0xFFFFFFFFu64
        carry = cur >> 32u64
        i = i + 1u
    }
    if(carry > 0u64) {
        // a + p < 2p < 2^256, so this should not happen; fold defensively.
        t[0] = t[0] + carry * 38u64
    }
    var borrow : i64 = 0i64
    var u : [8]u64
    i = 0u
    while(i < 8u) {
        var cur : i64 = (t[i] as i64) - (b[i] as i64) - borrow
        if(cur < 0i64) {
            cur = cur + 4294967296i64
            borrow = 1i64
        } else {
            borrow = 0i64
        }
        u[i] = cur as u64
        i = i + 1u
    }
    ed_write_u32_limbs(out, &raw mut u[0])
}}

unsafe func ed_fe_mul(out : *mut u32, a : *u32, b : *u32) { unsafe {
    var t : [16]u64
    var i : size_t = 0u
    while(i < 16u) {
        t[i] = 0u64
        i = i + 1u
    }
    i = 0u
    while(i < 8u) {
        var ai = a[i] as u64
        var j : size_t = 0u
        while(j < 8u) {
            var prod = ai * (b[j] as u64)
            t[i + j] = t[i + j] + (prod & 0xFFFFFFFFu64)
            t[i + j + 1u] = t[i + j + 1u] + (prod >> 32u64)
            j = j + 1u
        }
        i = i + 1u
    }
    var carry : u64 = 0u64
    i = 0u
    while(i < 16u) {
        var cur = t[i] + carry
        t[i] = cur & 0xFFFFFFFFu64
        carry = cur >> 32u64
        i = i + 1u
    }
    var r : [8]u64
    i = 0u
    while(i < 8u) {
        r[i] = t[i] + t[i + 8u] * 38u64
        i = i + 1u
    }
    if(carry > 0u64) {
        r[0] = r[0] + carry * 1444u64
    }
    ed_write_u32_limbs(out, &raw mut r[0])
}}

unsafe func ed_fe_sq(out : *mut u32, a : *u32) { unsafe {
    ed_fe_mul(out, a, a)
}}

unsafe func ed_fe_pow(out : *mut u32, base : *u32, exp : *u8, exp_len : size_t) { unsafe {
    var result : [8]u32
    var b : [8]u32
    ed_fe_one(&raw mut result[0])
    ed_fe_copy(&raw mut b[0], base)
    var total_bits : int = (exp_len * 8u) as int
    var bit : int = total_bits - 1
    while(bit >= 0) {
        ed_fe_sq(&raw mut result[0], &raw result[0])
        var byte_idx = (bit / 8) as size_t
        var bit_idx = (bit % 8) as u32
        if(((exp[byte_idx] >> bit_idx) & 1u8) != 0u8) {
            ed_fe_mul(&raw mut result[0], &raw result[0], &raw b[0])
        }
        bit = bit - 1
    }
    ed_fe_copy(out, &raw mut result[0])
}}

unsafe func ed_fe_inv(out : *mut u32, a : *u32) { unsafe {
    ed_fe_pow(out, a, &raw ED_E_INV_BYTES[0], 32u)
}}

unsafe func ed_point_identity(p : *mut EdPoint) { unsafe {
    ed_fe_zero(&raw mut p.x[0])
    ed_fe_zero(&raw mut p.y[0])
    ed_fe_zero(&raw mut p.z[0])
    ed_fe_zero(&raw mut p.t[0])
    p.y[0] = 1u32
    p.z[0] = 1u32
}}

unsafe func ed_point_copy(dst : *mut EdPoint, src : *EdPoint) { unsafe {
    ed_fe_copy(&raw mut dst.x[0], &raw src.x[0])
    ed_fe_copy(&raw mut dst.y[0], &raw src.y[0])
    ed_fe_copy(&raw mut dst.z[0], &raw src.z[0])
    ed_fe_copy(&raw mut dst.t[0], &raw src.t[0])
}}

unsafe func ed_point_double(out : *mut EdPoint, p : *EdPoint) { unsafe {
    var a : [8]u32
    var b : [8]u32
    var c : [8]u32
    var hh : [8]u32
    var e : [8]u32
    var g : [8]u32
    var f : [8]u32
    var t1 : [8]u32
    ed_fe_sq(&raw mut a[0], &raw p.x[0])
    ed_fe_sq(&raw mut b[0], &raw p.y[0])
    ed_fe_sq(&raw mut c[0], &raw p.z[0])
    ed_fe_add(&raw mut c[0], &raw c[0], &raw c[0])
    ed_fe_add(&raw mut hh[0], &raw a[0], &raw b[0])
    ed_fe_add(&raw mut t1[0], &raw p.x[0], &raw p.y[0])
    ed_fe_sq(&raw mut t1[0], &raw t1[0])
    ed_fe_sub(&raw mut e[0], &raw hh[0], &raw t1[0])
    ed_fe_sub(&raw mut g[0], &raw a[0], &raw b[0])
    ed_fe_add(&raw mut f[0], &raw c[0], &raw g[0])
    // All reads of `p` are complete; safe when out aliases p.
    ed_fe_mul(&raw mut out.x[0], &raw e[0], &raw f[0])
    ed_fe_mul(&raw mut out.y[0], &raw g[0], &raw hh[0])
    ed_fe_mul(&raw mut out.t[0], &raw e[0], &raw hh[0])
    ed_fe_mul(&raw mut out.z[0], &raw f[0], &raw g[0])
}}

unsafe func ed_point_add(out : *mut EdPoint, p : *EdPoint, q : *EdPoint) { unsafe {
    var pmx : [8]u32
    var pmy : [8]u32
    var qmx : [8]u32
    var qmy : [8]u32
    var a : [8]u32
    var b : [8]u32
    var c : [8]u32
    var d : [8]u32
    var e : [8]u32
    var f : [8]u32
    var g : [8]u32
    var hh : [8]u32
    var two_d : [8]u32
    var t1 : [8]u32
    var t2 : [8]u32
    ed_fe_decode(&raw mut two_d[0], &raw ED_D2_BYTES[0])
    ed_fe_sub(&raw mut pmx[0], &raw p.y[0], &raw p.x[0])
    ed_fe_sub(&raw mut qmx[0], &raw q.y[0], &raw q.x[0])
    ed_fe_mul(&raw mut a[0], &raw pmx[0], &raw qmx[0])
    ed_fe_add(&raw mut pmy[0], &raw p.y[0], &raw p.x[0])
    ed_fe_add(&raw mut qmy[0], &raw q.y[0], &raw q.x[0])
    ed_fe_mul(&raw mut b[0], &raw pmy[0], &raw qmy[0])
    ed_fe_mul(&raw mut t1[0], &raw p.t[0], &raw q.t[0])
    ed_fe_mul(&raw mut c[0], &raw t1[0], &raw two_d[0])
    ed_fe_mul(&raw mut t2[0], &raw p.z[0], &raw q.z[0])
    ed_fe_add(&raw mut d[0], &raw t2[0], &raw t2[0])
    ed_fe_sub(&raw mut e[0], &raw b[0], &raw a[0])
    ed_fe_sub(&raw mut f[0], &raw d[0], &raw c[0])
    ed_fe_add(&raw mut g[0], &raw d[0], &raw c[0])
    ed_fe_add(&raw mut hh[0], &raw b[0], &raw a[0])
    // All reads of `p`/`q` are complete; safe when out aliases either input.
    ed_fe_mul(&raw mut out.x[0], &raw e[0], &raw f[0])
    ed_fe_mul(&raw mut out.y[0], &raw g[0], &raw hh[0])
    ed_fe_mul(&raw mut out.t[0], &raw e[0], &raw hh[0])
    ed_fe_mul(&raw mut out.z[0], &raw f[0], &raw g[0])
}}

unsafe func ed_point_equal(p : *EdPoint, q : *EdPoint) : bool { unsafe {
    var lx : [8]u32
    var rx : [8]u32
    var ly : [8]u32
    var ry : [8]u32
    ed_fe_mul(&raw mut lx[0], &raw p.x[0], &raw q.z[0])
    ed_fe_mul(&raw mut rx[0], &raw q.x[0], &raw p.z[0])
    if(!ed_fe_equal(&raw lx[0], &raw rx[0])) { return false }
    ed_fe_mul(&raw mut ly[0], &raw p.y[0], &raw q.z[0])
    ed_fe_mul(&raw mut ry[0], &raw q.y[0], &raw p.z[0])
    return ed_fe_equal(&raw ly[0], &raw ry[0])
}}

unsafe func ed_point_is_identity(p : *EdPoint) : bool { unsafe {
    if(!ed_fe_is_zero(&raw p.x[0])) { return false }
    return ed_fe_equal(&raw p.y[0], &raw p.z[0])
}}

unsafe func ed_point_is_small_order(p : *EdPoint) : bool { unsafe {
    var t : EdPoint
    var tmp : EdPoint
    ed_point_copy(&raw mut t, p)
    ed_point_double(&raw mut tmp, &raw t)
    ed_point_copy(&raw mut t, &raw tmp)
    ed_point_double(&raw mut tmp, &raw t)
    ed_point_copy(&raw mut t, &raw tmp)
    ed_point_double(&raw mut tmp, &raw t)
    return ed_point_is_identity(&raw tmp)
}}

unsafe func ed_bytes_lt_mod_p(b : *u8) : bool { unsafe {
    var i : int = 31
    while(i >= 0) {
        var idx = i as size_t
        if(b[idx] < ED_P_BYTES[idx]) { return true }
        if(b[idx] > ED_P_BYTES[idx]) { return false }
        i = i - 1
    }
    return false
}}

unsafe func ed_scalar_lt_L(s : *u8) : bool { unsafe {
    var i : int = 31
    while(i >= 0) {
        var idx = i as size_t
        if(s[idx] < ED_L_BYTES[idx]) { return true }
        if(s[idx] > ED_L_BYTES[idx]) { return false }
        i = i - 1
    }
    return false
}}

unsafe func ed_bytes_ge_L(b : *u8) : bool { unsafe {
    var i : int = 31
    while(i >= 0) {
        var idx = i as size_t
        if(b[idx] > ED_L_BYTES[idx]) { return true }
        if(b[idx] < ED_L_BYTES[idx]) { return false }
        i = i - 1
    }
    return true
}}

unsafe func ed_scalar_sub_L_inplace(b : *mut u8) { unsafe {
    var borrow : i64 = 0i64
    var i : size_t = 0u
    while(i < 32u) {
        var cur : i64 = (b[i] as i64) - (ED_L_BYTES[i] as i64) - borrow
        if(cur < 0i64) {
            cur = cur + 256i64
            borrow = 1i64
        } else {
            borrow = 0i64
        }
        b[i] = cur as u8
        i = i + 1u
    }
}}

unsafe func ed_scalar_reduce_64(digest : *u8, out : *mut u8) { unsafe {
    var r : [32]u8
    var i : size_t = 0u
    while(i < 32u) {
        r[i] = 0u8
        i = i + 1u
    }
    var bitpos : size_t = 0u
    while(bitpos < 512u) {
        // SHA-512 output is a 64-byte little-endian integer; process it from
        // its most significant byte (byte 63) down to byte 0.
        var byte_idx = 63u - (bitpos / 8u)
        var bit_in_byte : u32 = 7u32 - ((bitpos % 8u) as u32)
        var carry : u32 = ((digest[byte_idx] >> bit_in_byte) & 1u8) as u32
        i = 0u
        while(i < 32u) {
            var cur : u32 = ((r[i] as u32) << 1u) | carry
            r[i] = cur as u8
            carry = cur >> 8u
            i = i + 1u
        }
        if(ed_bytes_ge_L(&raw mut r[0])) {
            ed_scalar_sub_L_inplace(&raw mut r[0])
        }
        bitpos = bitpos + 1u
    }
    i = 0u
    while(i < 32u) {
        out[i] = r[i]
        i = i + 1u
    }
}}

unsafe func ed_point_decode(out : *mut EdPoint, enc : *u8) : bool { unsafe {
    var ybytes : [32]u8
    var i : size_t = 0u
    while(i < 32u) {
        ybytes[i] = enc[i]
        i = i + 1u
    }
    var sign : u8 = (ybytes[31] >> 7u) & 1u8
    ybytes[31] = ybytes[31] & 0x7Fu8
    if(!ed_bytes_lt_mod_p(&raw mut ybytes[0])) { return false }

    var y : [8]u32
    var y2 : [8]u32
    var one : [8]u32
    var u : [8]u32
    var d : [8]u32
    var v : [8]u32
    var vinv : [8]u32
    var x2 : [8]u32
    var x : [8]u32
    var xcheck : [8]u32
    var negx2 : [8]u32
    var sqrtm1 : [8]u32
    ed_fe_decode(&raw mut y[0], &raw mut ybytes[0])
    ed_fe_sq(&raw mut y2[0], &raw y[0])
    ed_fe_one(&raw mut one[0])
    ed_fe_sub(&raw mut u[0], &raw y2[0], &raw one[0])
    ed_fe_decode(&raw mut d[0], &raw ED_D_BYTES[0])
    ed_fe_mul(&raw mut v[0], &raw d[0], &raw y2[0])
    ed_fe_add(&raw mut v[0], &raw v[0], &raw one[0])
    if(ed_fe_is_zero(&raw v[0])) { return false }
    ed_fe_inv(&raw mut vinv[0], &raw v[0])
    ed_fe_mul(&raw mut x2[0], &raw u[0], &raw vinv[0])
    ed_fe_pow(&raw mut x[0], &raw mut x2[0], &raw ED_E_SQRT_BYTES[0], 32u)
    ed_fe_sq(&raw mut xcheck[0], &raw x[0])
    if(!ed_fe_equal(&raw xcheck[0], &raw x2[0])) {
        ed_fe_neg(&raw mut negx2[0], &raw x2[0])
        if(!ed_fe_equal(&raw xcheck[0], &raw negx2[0])) { return false }
        ed_fe_decode(&raw mut sqrtm1[0], &raw ED_SQRTM1_BYTES[0])
        ed_fe_mul(&raw mut x[0], &raw x[0], &raw sqrtm1[0])
        ed_fe_sq(&raw mut xcheck[0], &raw x[0])
        if(!ed_fe_equal(&raw xcheck[0], &raw x2[0])) { return false }
    }
    if(ed_fe_is_zero(&raw x[0]) && sign != 0u8) { return false }
    var parity : u8 = (x[0] & 1u32) as u8
    if(parity != sign) {
        ed_fe_neg(&raw mut x[0], &raw x[0])
    }
    ed_fe_copy(&raw mut out.x[0], &raw x[0])
    ed_fe_copy(&raw mut out.y[0], &raw y[0])
    ed_fe_one(&raw mut out.z[0])
    ed_fe_mul(&raw mut out.t[0], &raw x[0], &raw y[0])
    return true
}}

unsafe func ed_point_scalar_mul(out : *mut EdPoint, p : *EdPoint, scalar : *u8) { unsafe {
    var r : EdPoint
    ed_point_identity(&raw mut r)
    var bit : int = 255
    while(bit >= 0) {
        ed_point_double(&raw mut r, &raw r)
        var byte_idx = (bit / 8) as size_t
        var bit_idx = (bit % 8) as u32
        if(((scalar[byte_idx] >> bit_idx) & 1u8) != 0u8) {
            ed_point_add(&raw mut r, &raw r, p)
        }
        bit = bit - 1
    }
    ed_point_copy(out, &raw r)
}}

unsafe func ed_verify_raw(public_key : *u8, message : *u8, message_len : size_t, signature : *u8) : int { unsafe {
    var s_ptr = signature + 32u
    if(!ed_scalar_lt_L(s_ptr)) {
        return 0
    }
    var a_point : EdPoint
    if(!ed_point_decode(&raw mut a_point, public_key)) {
        return -1
    }
    if(ed_point_is_small_order(&raw mut a_point)) {
        return -1
    }
    var r_point : EdPoint
    if(!ed_point_decode(&raw mut r_point, signature)) {
        return 0
    }
    if(ed_point_is_small_order(&raw mut r_point)) {
        return 0
    }

    var r_bytes : [32]u8
    var i : size_t = 0u
    while(i < 32u) {
        r_bytes[i] = signature[i]
        i = i + 1u
    }
    var hasher = crypto::Sha512Hasher.make()
    var r_span = std::span<u8>(&raw mut r_bytes[0], 32u)
    hasher.update(r_span)
    hasher.update(unsafe(std::span<u8>(public_key, 32u)))
    if(message_len > 0u) {
        hasher.update(std::span<u8>(message, message_len))
    }
    var digest = hasher.finish()
    var k : [32]u8
    ed_scalar_reduce_64(&raw mut digest[0], &raw mut k[0])

    var base : EdPoint
    if(!ed_point_decode(&raw mut base, &raw ED_BASE_BYTES[0])) {
        return 0
    }
    var p1 : EdPoint
    var p2 : EdPoint
    ed_point_scalar_mul(&raw mut p1, &raw base, s_ptr)
    ed_point_scalar_mul(&raw mut p2, &raw a_point, &raw mut k[0])
    ed_point_add(&raw mut p2, &raw r_point, &raw p2)
    if(ed_point_equal(&raw p1, &raw p2)) {
        return 1
    }
    return 0
}}

/// Verify a detached Ed25519 signature. `public_key` must be exactly 32 raw
/// key bytes and `signature` exactly 64 bytes.
public func verify_ed25519(public_key : &[u8], message : &[u8], signature : &[u8]) : Result<bool, UpdateError> {
    if(public_key.size() != ED25519_PUBLIC_KEY_BYTES) {
        return Result.Err<bool, UpdateError>(
            UpdateError.InvalidPublicKey("expected 32 raw Ed25519 key bytes"))
    }
    if(signature.size() != ED25519_SIGNATURE_BYTES) {
        return Result.Err<bool, UpdateError>(
            UpdateError.InvalidSignatureEncoding("expected 64 signature bytes"))
    }
    var rc : int = 0
    unsafe {
        var msg_ptr : *u8 = null
        if(message.size() > 0u) { msg_ptr = message.data() as *mut u8 }
        rc = ed_verify_raw(public_key.data() as *mut u8, msg_ptr, message.size(),
                           signature.data() as *mut u8)
    }
    if(rc < 0) {
        return Result.Err<bool, UpdateError>(
            UpdateError.InvalidPublicKey("Ed25519 public key is not a valid curve point"))
    }
    return Result.Ok<bool, UpdateError>(rc == 1)
}


} // namespace update_feed

// Shared safe-tier helper functions for the A1.20 Goose suites.
// All buffer access goes through safe vector/string APIs (0 unchecked tokens).
using namespace std;
using std::string;
using std::string_view;

comptime const FNV_OFFSET : u64 = 1469598103934665603u64
comptime const FNV_PRIME : u64 = 1099511628211u64

func append_u64(out : &mut string, value : u64) {
    if(value == 0u64) {
        out.append('0')
        return
    }
    var digits : [32]char
    var n : int = 0
    var x = value
    while(x > 0u64) {
        var d = (x % 10u64) as int
        digits[n] = (48 + d) as char
        n = n + 1
        x = x / 10u64
    }
    while(n > 0) {
        n = n - 1
        out.append(digits[n])
    }
}

func append_i64(out : &mut string, value : i64) {
    if(value < 0i64) {
        out.append('-')
        var mag : u64 = 0u64 - (value as u64)
        append_u64(out, mag)
    } else {
        append_u64(out, value as u64)
    }
}

func append_hex16(out : &mut string, value : u64) {
    var shift : int = 60
    while(shift >= 0) {
        var nib = ((value >> shift) & 15u64) as int
        var c : char
        if(nib < 10) {
            c = (48 + nib) as char
        } else {
            c = (97 + nib - 10) as char
        }
        out.append(c)
        shift = shift - 4
    }
}

func fnv_byte(h : u64, b : u8) : u64 {
    return (h ^ (b as u64)) * FNV_PRIME
}

func fnv_u32(h : u64, v : u32) : u64 {
    var x = h
    var i : u32 = 0u32
    while(i < 4u32) {
        x = fnv_byte(x, ((v >> (i * 8u32)) & 255u32) as u8)
        i = i + 1u32
    }
    return x
}

func fnv_u64(h : u64, v : u64) : u64 {
    var x = h
    var i : u32 = 0u32
    while(i < 8u32) {
        var sh : u64 = (i as u64) * 8u64
        x = fnv_byte(x, ((v >> sh) & 255u64) as u8)
        i = i + 1u32
    }
    return x
}

func fnv_i64(h : u64, v : i64) : u64 {
    return fnv_u64(h, v as u64)
}

func fnv_bytes_range(h : u64, data : &vector<u8>, start : size_t, end : size_t) : u64 {
    var x = h
    var i = start
    while(i < end) {
        x = fnv_byte(x, data.at(i))
        i = i + 1u
    }
    return x
}

func read_u32_le(data : &vector<u8>, p : size_t) : u32 {
    var v : u32 = data.at(p) as u32
    v = v | ((data.at(p + 1u) as u32) << 8u32)
    v = v | ((data.at(p + 2u) as u32) << 16u32)
    v = v | ((data.at(p + 3u) as u32) << 24u32)
    return v
}

func read_i32_le(data : &vector<u8>, p : size_t) : i32 {
    return read_u32_le(data, p) as i32
}

func read_u64_le(data : &vector<u8>, p : size_t) : u64 {
    var lo = read_u32_le(data, p) as u64
    var hi = read_u32_le(data, p + 4u) as u64
    return lo | (hi << 32u64)
}

func is_space_byte(b : u8) : bool {
    return b == 32u8 || b == 10u8 || b == 13u8 || b == 9u8
}

func is_digit_byte(b : u8) : bool {
    return b >= 48u8 && b <= 57u8
}

func is_alpha_lower(b : u8) : bool {
    return b >= 97u8 && b <= 122u8
}

func parse_dec_range(data : &vector<u8>, start : size_t, end : size_t) : i64 {
    var i = start
    var neg = false
    if(i < end && data.at(i) == 45u8) {
        neg = true
        i = i + 1u
    } else if(i < end && data.at(i) == 43u8) {
        i = i + 1u
    }
    var val : i64 = 0i64
    while(i < end && is_digit_byte(data.at(i))) {
        val = val * 10i64 + ((data.at(i) as i64) - 48i64)
        i = i + 1u
    }
    if(neg) {
        return -val
    }
    return val
}

func emit_output(out : &string) : int {
    var w = write_stdout(out)
    if(w is std::Result.Err) {
        return 4
    }
    return 0
}

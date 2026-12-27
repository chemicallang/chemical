// Goose workload `calc`: line-oriented calculator expression evaluator.
using namespace std;
using std::string;

func calc_skip_ws(data : &vector<u8>, pos : &mut size_t, end : size_t) {
    while(*pos < end) {
        var b = data.at(*pos)
        if(b == 32u8 || b == 9u8 || b == 13u8) {
            *pos = *pos + 1u
        } else {
            break
        }
    }
}

func calc_expr(data : &vector<u8>, pos : &mut size_t, end : size_t) : i64 {
    var left = calc_term(data, pos, end)
    while(true) {
        calc_skip_ws(data, pos, end)
        if(*pos >= end) { break }
        var op = data.at(*pos)
        if(op == 43u8) {
            *pos = *pos + 1u
            left = left + calc_term(data, pos, end)
        } else if(op == 45u8) {
            *pos = *pos + 1u
            left = left - calc_term(data, pos, end)
        } else {
            break
        }
    }
    return left
}

func calc_term(data : &vector<u8>, pos : &mut size_t, end : size_t) : i64 {
    var left = calc_unary(data, pos, end)
    while(true) {
        calc_skip_ws(data, pos, end)
        if(*pos >= end) { break }
        if(data.at(*pos) == 42u8) {
            *pos = *pos + 1u
            left = left * calc_unary(data, pos, end)
        } else {
            break
        }
    }
    return left
}

func calc_unary(data : &vector<u8>, pos : &mut size_t, end : size_t) : i64 {
    calc_skip_ws(data, pos, end)
    if(*pos < end && data.at(*pos) == 45u8) {
        *pos = *pos + 1u
        return 0i64 - calc_unary(data, pos, end)
    }
    if(*pos < end && data.at(*pos) == 40u8) {
        *pos = *pos + 1u
        var v = calc_expr(data, pos, end)
        calc_skip_ws(data, pos, end)
        if(*pos < end && data.at(*pos) == 41u8) {
            *pos = *pos + 1u
        }
        return v
    }
    var start = *pos
    while(*pos < end && is_digit_byte(data.at(*pos))) {
        *pos = *pos + 1u
    }
    return parse_dec_range(data, start, *pos)
}

public func main() : int {
    var args = environment::args()
    if(args is Result.Err) { return 2 }
    var Ok(argv) = args else return 2
    if(argv.size() < 2u) { return 2 }
    var Some(inarg) = argv.get(1u) else return 2
    var inpath = path::PathBuf.from(inarg.to_view())
    var rd = fs::read(&inpath.as_path())
    if(rd is Result.Err) { return 3 }
    var Ok(data) = rd else return 3
    var nbytes = data.size()
    var i : size_t = 0u
    var count : u64 = 0u64
    var sum : i64 = 0i64
    var minv : i64 = 0i64
    var maxv : i64 = 0i64
    var first = true
    var h : u64 = FNV_OFFSET
    while(i < nbytes) {
        while(i < nbytes && (data.at(i) == 10u8 || data.at(i) == 13u8)) { i = i + 1u }
        if(i >= nbytes) { break }
        var line_start = i
        while(i < nbytes && data.at(i) != 10u8) { i = i + 1u }
        var line_end = i
        if(i < nbytes && data.at(i) == 10u8) { i = i + 1u }
        var pos = line_start
        calc_skip_ws(&data, &mut pos, line_end)
        if(pos >= line_end) { continue }
        var v = calc_expr(&data, &mut pos, line_end)
        count = count + 1u64
        sum = sum + v
        if(first) {
            minv = v
            maxv = v
            first = false
        } else {
            if(v < minv) { minv = v }
            if(v > maxv) { maxv = v }
        }
        h = fnv_i64(h, v)
    }
    var out = string()
    out.append_view("calc exprs=")
    append_u64(&mut out, count)
    out.append_view(" sum=")
    append_i64(&mut out, sum)
    out.append_view(" min=")
    append_i64(&mut out, minv)
    out.append_view(" max=")
    append_i64(&mut out, maxv)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

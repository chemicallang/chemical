// Goose workload `sum`: parse signed decimal stream and aggregate.
// Safe-tier Chemical, 0 unchecked tokens.
using namespace std;
using std::string;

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
    var reported_n : i64 = 0i64
    var count : i64 = 0i64
    var sum : i64 = 0i64
    var xorv : u64 = 0u64
    var minv : i64 = 0i64
    var maxv : i64 = 0i64
    var first = true
    var saw_header = false
    while(i < nbytes) {
        while(i < nbytes && is_space_byte(data.at(i))) { i = i + 1u }
        if(i >= nbytes) { break }
        var start = i
        if(data.at(i) == 45u8 || data.at(i) == 43u8) { i = i + 1u }
        while(i < nbytes && is_digit_byte(data.at(i))) { i = i + 1u }
        var v = parse_dec_range(&data, start, i)
        if(!saw_header) {
            reported_n = v
            saw_header = true
        } else {
            count = count + 1i64
            sum = sum + v
            xorv = xorv ^ (v as u64)
            if(first) {
                minv = v
                maxv = v
                first = false
            } else {
                if(v < minv) { minv = v }
                if(v > maxv) { maxv = v }
            }
        }
    }
    var h : u64 = FNV_OFFSET
    var k : size_t = 0u
    while(k < nbytes) {
        h = fnv_byte(h, data.at(k))
        k = k + 1u
    }
    var out = string()
    out.append_view("sum count=")
    append_i64(&mut out, count)
    out.append_view(" reported=")
    append_i64(&mut out, reported_n)
    out.append_view(" sum=")
    append_i64(&mut out, sum)
    out.append_view(" min=")
    append_i64(&mut out, minv)
    out.append_view(" max=")
    append_i64(&mut out, maxv)
    out.append_view(" xor=")
    append_hex16(&mut out, xorv)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

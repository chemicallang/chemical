// Goose workload `push`: build a vector<i64> from the decimal fixture and aggregate.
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
    var saw_header = false
    var values = vector<i64>()
    while(i < nbytes) {
        while(i < nbytes && is_space_byte(data.at(i))) { i = i + 1u }
        if(i >= nbytes) { break }
        var start = i
        if(data.at(i) == 45u8 || data.at(i) == 43u8) { i = i + 1u }
        while(i < nbytes && is_digit_byte(data.at(i))) { i = i + 1u }
        var v = parse_dec_range(&data, start, i)
        if(!saw_header) {
            saw_header = true
        } else {
            values.push(v)
        }
    }
    var sum : i64 = 0i64
    var weighted : i64 = 0i64
    var h : u64 = FNV_OFFSET
    var j : size_t = 0u
    while(j < values.size()) {
        var v = values.at(j)
        sum = sum + v
        weighted = weighted + ((j as i64) * v)
        h = fnv_i64(h, v)
        j = j + 1u
    }
    var out = string()
    out.append_view("push count=")
    append_u64(&mut out, values.size() as u64)
    out.append_view(" sum=")
    append_i64(&mut out, sum)
    out.append_view(" weighted=")
    append_i64(&mut out, weighted)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

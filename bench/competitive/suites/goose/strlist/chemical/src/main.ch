// Goose workload `strlist`: split fixture lines into vector<string> and digest.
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
    var items = vector<string>()
    var i : size_t = 0u
    while(i < nbytes) {
        var start = i
        while(i < nbytes && data.at(i) != 10u8) { i = i + 1u }
        var end = i
        if(end > start && data.at(end - 1u) == 13u8) { end = end - 1u }
        if(end > start) {
            var s = string()
            var k = start
            while(k < end) {
                s.append(data.at(k) as char)
                k = k + 1u
            }
            items.push(s)
        }
        if(i < nbytes && data.at(i) == 10u8) { i = i + 1u }
    }
    var chars : u64 = 0u64
    var longest : u64 = 0u64
    var h : u64 = FNV_OFFSET
    var j : size_t = 0u
    while(j < items.size()) {
        var opt = items.get(j)
        if(opt is Option.Some) {
            var Some(item) = opt else return 5
            var sz = item.size()
            chars = chars + (sz as u64)
            if((sz as u64) > longest) { longest = sz as u64 }
            var q : size_t = 0u
            while(q < sz) {
                h = fnv_byte(h, item.at(q) as u8)
                q = q + 1u
            }
            h = fnv_byte(h, 0u8)
        }
        j = j + 1u
    }
    var out = string()
    out.append_view("strlist count=")
    append_u64(&mut out, items.size() as u64)
    out.append_view(" chars=")
    append_u64(&mut out, chars)
    out.append_view(" longest=")
    append_u64(&mut out, longest)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

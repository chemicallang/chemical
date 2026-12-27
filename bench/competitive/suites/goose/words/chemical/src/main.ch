// Goose workload `words`: lowercase word-frequency count with ordered_map.
using namespace std;
using std::string;

struct Counter {
    var count : i64

    func get(&self) : i64 {
        return self.count
    }
}

func lookup_count(m : &ordered_map<string, Counter>, key : &string) : i64 {
    var opt = m.get(key)
    if(opt is Option.Some) {
        var Some(v) = opt else return 0i64
        return v.get()
    }
    return 0i64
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
    var counts = ordered_map<string, Counter>()
    var i : size_t = 0u
    var total_words : i64 = 0i64
    var total_chars : u64 = 0u64
    while(i < nbytes) {
        while(i < nbytes && !is_alpha_lower(data.at(i))) { i = i + 1u }
        if(i >= nbytes) { break }
        var start = i
        while(i < nbytes && is_alpha_lower(data.at(i))) { i = i + 1u }
        var w = string()
        var q = start
        while(q < i) {
            w.append(data.at(q) as char)
            q = q + 1u
        }
        total_words = total_words + 1i64
        total_chars = total_chars + (w.size() as u64)
        var prev = lookup_count(&counts, &w)
        counts.insert(w, Counter { count : prev + 1i64 })
    }
    var unique : u64 = counts.size() as u64
    var sum_counts : i64 = 0i64
    var h : u64 = FNV_OFFSET
    var itr = counts.iterator()
    while(itr.valid()) {
        var key = itr.key()
        var cnt = itr.value().get()
        sum_counts = sum_counts + cnt
        var sz = key.size()
        var p : size_t = 0u
        while(p < sz) {
            h = fnv_byte(h, key.at(p) as u8)
            p = p + 1u
        }
        h = fnv_byte(h, 0u8)
        h = fnv_i64(h, cnt)
        itr.next()
    }
    var out = string()
    out.append_view("words total=")
    append_i64(&mut out, total_words)
    out.append_view(" unique=")
    append_u64(&mut out, unique)
    out.append_view(" sum_counts=")
    append_i64(&mut out, sum_counts)
    out.append_view(" chars=")
    append_u64(&mut out, total_chars)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

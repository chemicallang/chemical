// Goose evaluation `jq-core`: JSON DOM parse + select/map/reduce core pipeline.
using namespace std;
using std::string;
using std::string_view;
using std::Option;

func jq_field(obj : &JsonValue, key : &string_view) : Option<&JsonValue> {
    if(obj is JsonValue.Object) {
        var Object(map) = obj else return Option.None<&JsonValue>()
        var k = string(key)
        return map.get(&k)
    }
    return Option.None<&JsonValue>()
}

func jq_parse_i64_raw(token : &string_view) : i64 {
    var i : size_t = 0u
    var neg = false
    var s = token
    if(i < s.size() && s.at(i) == '-') {
        neg = true
        i = i + 1u
    } else if(i < s.size() && s.at(i) == '+') {
        i = i + 1u
    }
    var val : i64 = 0i64
    var digits = 0
    while(i < s.size() && s.at(i) >= '0' && s.at(i) <= '9') {
        val = val * 10i64 + ((s.at(i) as i64) - 48i64)
        digits = digits + 1
        i = i + 1u
    }
    if(digits == 0 || i != s.size()) { return 0i64 }
    if(neg) { return -val }
    return val
}

func jq_i64(obj : &JsonValue, key : &string_view) : i64 {
    var f = jq_field(obj, key)
    if(f is Option.Some) {
        var Some(v) = f else return 0i64
        if(v is JsonValue.Number) {
            var Number(s) = v else return 0i64
            var view = s.to_view()
            return jq_parse_i64_raw(&view)
        }
    }
    return 0i64
}

func jq_bool(obj : &JsonValue, key : &string_view) : bool {
    var f = jq_field(obj, key)
    if(f is Option.Some) {
        var Some(v) = f else return false
        if(v is JsonValue.Bool) {
            var Bool(b) = v else return false
            return b
        }
    }
    return false
}

func jq_hash_string_field(obj : &JsonValue, key : &string_view, h : u64) : u64 {
    var x = h
    var f = jq_field(obj, key)
    if(f is Option.Some) {
        var Some(v) = f else return x
        if(v is JsonValue.String) {
            var String(s) = v else return x
            var i : size_t = 0u
            while(i < s.size()) {
                x = fnv_byte(x, s.at(i) as u8)
                i = i + 1u
            }
            x = fnv_byte(x, 0u8)
        }
    }
    return x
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
    var text = string()
    var di : size_t = 0u
    while(di < data.size()) {
        text.append(data.at(di) as char)
        di = di + 1u
    }
    var parsed = json::parse_with_limit(text.to_view(), 1048576u)
    if(parsed is std::Result.Err) { return 5 }
    var Ok(root) = parsed else return 5
    var total_items : u64 = 0u64
    var selected : u64 = 0u64
    var sum_id : i64 = 0i64
    var sum_score : i64 = 0i64
    var h : u64 = FNV_OFFSET
    var items = jq_field(&root, string_view("items"))
    if(items is Option.Some) {
        var Some(iv) = items else return 5
        if(iv is JsonValue.Array) {
            var Array(arr) = iv else return 5
            total_items = arr.size() as u64
            var i : size_t = 0u
            while(i < arr.size()) {
                var item = arr.get(i)
                if(item is Option.Some) {
                    var Some(el) = item else return 5
                    if(jq_bool(el, string_view("active")) && jq_i64(el, string_view("score")) >= 50i64) {
                        selected = selected + 1u64
                        var id = jq_i64(el, string_view("id"))
                        var score = jq_i64(el, string_view("score"))
                        sum_id = sum_id + id
                        sum_score = sum_score + score
                        h = fnv_u32(h, id as u32)
                        h = fnv_u32(h, score as u32)
                        h = jq_hash_string_field(el, string_view("name"), h)
                    }
                }
                i = i + 1u
            }
        }
    }
    var out = string()
    out.append_view("jq_core items=")
    append_u64(&mut out, total_items)
    out.append_view(" selected=")
    append_u64(&mut out, selected)
    out.append_view(" sum_id=")
    append_i64(&mut out, sum_id)
    out.append_view(" sum_score=")
    append_i64(&mut out, sum_score)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

// Goose evaluation `json-tree`: parse JSON DOM and recursively traverse/digest.
using namespace std;
using std::string;
using std::string_view;
using std::Option;

struct JsonAcc {
    var nodes : u64
    var objects : u64
    var arrays : u64
    var strings : u64
    var numbers : u64
    var bools : u64
    var nulls : u64
    var max_depth : i32
    var sum_int : i64
    var str_bytes : u64
    var h : u64
}

func jt_parse_i64_raw(token : &string_view) : i64 {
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
    if(digits == 0) { return 0i64 }
    if(neg) { return -val }
    return val
}

func jt_hash_string(s : &string, h : u64) : u64 {
    var x = h
    var i : size_t = 0u
    while(i < s.size()) {
        x = fnv_byte(x, s.at(i) as u8)
        i = i + 1u
    }
    x = fnv_byte(x, 0u8)
    return x
}

func walk_json(v : &JsonValue, depth : i32, acc : &mut JsonAcc) {
    acc.nodes = acc.nodes + 1u64
    if(depth > acc.max_depth) { acc.max_depth = depth }
    if(v is JsonValue.Null) {
        acc.nulls = acc.nulls + 1u64
        acc.h = fnv_byte(acc.h, 78u8)
    } else if(v is JsonValue.Bool) {
        var Bool(b) = v else return
        acc.bools = acc.bools + 1u64
        acc.h = fnv_byte(acc.h, 66u8)
        if(b) { acc.h = fnv_byte(acc.h, 1u8) } else { acc.h = fnv_byte(acc.h, 0u8) }
    } else if(v is JsonValue.Number) {
        var Number(s) = v else return
        acc.numbers = acc.numbers + 1u64
        acc.h = fnv_byte(acc.h, 68u8)
        var view = s.to_view()
        acc.sum_int = acc.sum_int + jt_parse_i64_raw(&view)
        var i : size_t = 0u
        while(i < s.size()) {
            acc.h = fnv_byte(acc.h, s.at(i) as u8)
            i = i + 1u
        }
        acc.h = fnv_byte(acc.h, 0u8)
    } else if(v is JsonValue.String) {
        var String(s) = v else return
        acc.strings = acc.strings + 1u64
        acc.str_bytes = acc.str_bytes + (s.size() as u64)
        acc.h = fnv_byte(acc.h, 83u8)
        acc.h = jt_hash_string(&s, acc.h)
    } else if(v is JsonValue.Array) {
        var Array(arr) = v else return
        acc.arrays = acc.arrays + 1u64
        acc.h = fnv_byte(acc.h, 91u8)
        var i : size_t = 0u
        while(i < arr.size()) {
            var item = arr.get(i)
            if(item is Option.Some) {
                var Some(child) = item else return
                walk_json(child, depth + 1i32, acc)
            }
            i = i + 1u
        }
        acc.h = fnv_byte(acc.h, 93u8)
    } else if(v is JsonValue.Object) {
        var Object(map) = v else return
        acc.objects = acc.objects + 1u64
        acc.h = fnv_byte(acc.h, 123u8)
        var itr = map.iterator()
        while(itr.valid()) {
            var key = itr.key()
            var val = itr.value()
            acc.h = fnv_byte(acc.h, 75u8)
            acc.h = jt_hash_string(key, acc.h)
            walk_json(val, depth + 1i32, acc)
            itr.next()
        }
        acc.h = fnv_byte(acc.h, 125u8)
    }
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
    var acc = JsonAcc {
        nodes : 0u64, objects : 0u64, arrays : 0u64, strings : 0u64,
        numbers : 0u64, bools : 0u64, nulls : 0u64, max_depth : 0i32,
        sum_int : 0i64, str_bytes : 0u64, h : FNV_OFFSET
    }
    walk_json(&root, 0i32, &mut acc)
    var out = string()
    out.append_view("json_tree nodes=")
    append_u64(&mut out, acc.nodes)
    out.append_view(" objects=")
    append_u64(&mut out, acc.objects)
    out.append_view(" arrays=")
    append_u64(&mut out, acc.arrays)
    out.append_view(" strings=")
    append_u64(&mut out, acc.strings)
    out.append_view(" numbers=")
    append_u64(&mut out, acc.numbers)
    out.append_view(" bools=")
    append_u64(&mut out, acc.bools)
    out.append_view(" nulls=")
    append_u64(&mut out, acc.nulls)
    out.append_view(" max_depth=")
    append_i64(&mut out, acc.max_depth as i64)
    out.append_view(" sum_int=")
    append_i64(&mut out, acc.sum_int)
    out.append_view(" str_bytes=")
    append_u64(&mut out, acc.str_bytes)
    out.append_view(" fnv=")
    append_hex16(&mut out, acc.h)
    out.append('\n')
    return emit_output(&out)
}

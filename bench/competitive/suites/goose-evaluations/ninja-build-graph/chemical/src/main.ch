// Goose evaluation `ninja-build-graph`: parse Ninja-like build file + topo sort.
using namespace std;
using std::string;

struct NodeRef {
    var idx : i32
    func get(&self) : i32 { return self.idx }
}

func slice_to_string(data : &vector<u8>, start : size_t, end : size_t) : string {
    var s = string()
    var i = start
    while(i < end) {
        s.append(data.at(i) as char)
        i = i + 1u
    }
    return s
}

func ninja_has_prefix(data : &vector<u8>, start : size_t, end : size_t, prefix : string_view) : bool {
    if(end - start < prefix.size()) { return false }
    var i : size_t = 0u
    while(i < prefix.size()) {
        if(data.at(start + i) != (prefix.at(i) as u8)) { return false }
        i = i + 1u
    }
    return true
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
    var target_map = ordered_map<string, NodeRef>()
    var names = vector<string>()
    var offsets = vector<i32>()
    offsets.push(0i32)
    var dep_list = vector<i32>()
    var src_inputs : u64 = 0u64
    var default_name = string()
    var i : size_t = 0u
    while(i < nbytes) {
        var line_start = i
        while(i < nbytes && data.at(i) != 10u8) { i = i + 1u }
        var line_end = i
        if(i < nbytes && data.at(i) == 10u8) { i = i + 1u }
        if(line_end > line_start && data.at(line_end - 1u) == 13u8) { line_end = line_end - 1u }
        if(line_end <= line_start) { continue }
        if(data.at(line_start) == 32u8 || data.at(line_start) == 9u8) { continue }
        if(ninja_has_prefix(&data, line_start, line_end, string_view("rule "))) { continue }
        if(ninja_has_prefix(&data, line_start, line_end, string_view("build "))) {
            var p : size_t = line_start + 6u
            var out_name = string()
            var tok_idx : u32 = 0u32
            while(p < line_end) {
                while(p < line_end && is_space_byte(data.at(p))) { p = p + 1u }
                if(p >= line_end) { break }
                var ts = p
                while(p < line_end && !is_space_byte(data.at(p))) { p = p + 1u }
                var te = p
                if(tok_idx == 0u32) {
                    var oe = te
                    if(oe > ts && data.at(oe - 1u) == 58u8) { oe = oe - 1u }
                    out_name = slice_to_string(&data, ts, oe)
                } else if(tok_idx >= 2u32) {
                    var is_src = false
                    if(te - ts >= 4u && data.at(ts) == 115u8 && data.at(ts + 1u) == 114u8 && data.at(ts + 2u) == 99u8 && data.at(ts + 3u) == 47u8) {
                        is_src = true
                    }
                    if(is_src) {
                        src_inputs = src_inputs + 1u64
                    } else {
                        var dep_name = slice_to_string(&data, ts, te)
                        var opt = target_map.get(&dep_name)
                        if(opt is Option.Some) {
                            var Some(nr) = opt else return 5
                            dep_list.push(nr.get())
                        }
                    }
                }
                tok_idx = tok_idx + 1u32
            }
            var node_idx = names.size() as i32
            names.push(out_name.copy())
            target_map.insert(out_name, NodeRef { idx : node_idx })
            offsets.push(dep_list.size() as i32)
        } else if(ninja_has_prefix(&data, line_start, line_end, string_view("default "))) {
            var p2 : size_t = line_start + 8u
            while(p2 < line_end && is_space_byte(data.at(p2))) { p2 = p2 + 1u }
            var e2 = line_end
            while(e2 > p2 && is_space_byte(data.at(e2 - 1u))) { e2 = e2 - 1u }
            default_name = slice_to_string(&data, p2, e2)
        }
    }
    var n = names.size()
    var indeg = vector<u32>()
    var dep_deg = vector<u32>()
    var di : size_t = 0u
    while(di < n) {
        var d = (offsets.at(di + 1u) - offsets.at(di)) as u32
        indeg.push(d)
        dep_deg.push(0u32)
        di = di + 1u
    }
    var p : i32 = 0i32
    while((p as size_t) < dep_list.size()) {
        var dep = dep_list.at(p as size_t)
        if(dep >= 0i32 && (dep as size_t) < n) {
            dep_deg.set(dep as size_t, dep_deg.at(dep as size_t) + 1u32)
        }
        p = p + 1i32
    }
    var dep_offsets = vector<u32>()
    dep_offsets.push(0u32)
    var acc : u32 = 0u32
    var k : size_t = 0u
    while(k < n) {
        acc = acc + dep_deg.at(k)
        dep_offsets.push(acc)
        k = k + 1u
    }
    var dep_cursor = vector<u32>()
    var dc : size_t = 0u
    while(dc < n) {
        dep_cursor.push(dep_offsets.at(dc))
        dc = dc + 1u
    }
    var dependents = vector<i32>()
    var z : u32 = 0u32
    while((z as size_t) < dep_list.size()) {
        dependents.push(-1i32)
        z = z + 1u32
    }
    var node_i : size_t = 0u
    while(node_i < n) {
        var q = offsets.at(node_i)
        var qe = offsets.at(node_i + 1u)
        while(q < qe) {
            var dep = dep_list.at(q as size_t)
            if(dep >= 0i32 && (dep as size_t) < n) {
                var pos = dep_cursor.at(dep as size_t)
                if((pos as size_t) < dependents.size()) {
                    dependents.set(pos as size_t, node_i as i32)
                    dep_cursor.set(dep as size_t, pos + 1u32)
                }
            }
            q = q + 1i32
        }
        node_i = node_i + 1u
    }
    var queue = vector<i32>()
    var qi : size_t = 0u
    while(qi < n) {
        if(indeg.at(qi) == 0u32) { queue.push(qi as i32) }
        qi = qi + 1u
    }
    var head : size_t = 0u
    var order_count : u64 = 0u64
    var h : u64 = FNV_OFFSET
    while(head < queue.size()) {
        var cur = queue.at(head)
        head = head + 1u
        order_count = order_count + 1u64
        h = fnv_u32(h, cur as u32)
        var nmopt = names.get(cur as size_t)
        if(nmopt is Option.Some) {
            var Some(nm) = nmopt else return 5
            var nq : size_t = 0u
            while(nq < nm.size()) {
                h = fnv_byte(h, nm.at(nq) as u8)
                nq = nq + 1u
            }
            h = fnv_byte(h, 0u8)
        }
        var s = dep_offsets.at(cur as size_t)
        var se = dep_offsets.at((cur as size_t) + 1u)
        var r = s
        while(r < se) {
            var dnode = dependents.at(r as size_t)
            if(dnode >= 0i32 && (dnode as size_t) < n) {
                var nd = indeg.at(dnode as size_t) - 1u32
                indeg.set(dnode as size_t, nd)
                if(nd == 0u32) { queue.push(dnode) }
            }
            r = r + 1u32
        }
    }
    var default_idx : i64 = -1i64
    var dopt = target_map.get(&default_name)
    if(dopt is Option.Some) {
        var Some(dnr) = dopt else return 5
        default_idx = dnr.get() as i64
    }
    var out = string()
    out.append_view("ninja nodes=")
    append_u64(&mut out, n as u64)
    out.append_view(" edges=")
    append_u64(&mut out, dep_list.size() as u64)
    out.append_view(" src_inputs=")
    append_u64(&mut out, src_inputs)
    out.append_view(" default=")
    append_i64(&mut out, default_idx)
    out.append_view(" order=")
    append_u64(&mut out, order_count)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

// Goose evaluation `yaml-tree`: indentation-based YAML subset parser into a node arena.
using namespace std;
using std::string;

struct YNode {
    var kind : u8
    var is_int : u8
    var key_hash : u64
    var val_hash : u64
    var val_int : i64
    var first : i32
    var next : i32
    var count : i32
    var depth : i32
}
impl Copy for YNode {}

struct YamlAcc {
    var nodes : u64
    var maps : u64
    var seqs : u64
    var scalars : u64
    var ints : u64
    var sum_ints : i64
    var max_depth : i32
    var h : u64
}

func yaml_new_node(kind : u8, is_int : u8, kh : u64, vh : u64, vi : i64, depth : i32, nodes : &mut vector<YNode>, last_child : &mut vector<i32>) : i32 {
    var idx = nodes.size() as i32
    nodes.push(YNode {
        kind : kind, is_int : is_int, key_hash : kh, val_hash : vh, val_int : vi,
        first : -1i32, next : -1i32, count : 0i32, depth : depth
    })
    last_child.push(-1i32)
    return idx
}

func yaml_attach(parent : i32, child : i32, nodes : &mut vector<YNode>, last_child : &mut vector<i32>) {
    var pnode = nodes.at(parent as size_t)
    var lc = last_child.at(parent as size_t)
    if(pnode.first < 0i32) {
        pnode.first = child
    } else {
        var prev = nodes.at(lc as size_t)
        prev.next = child
        nodes.set(lc as size_t, prev)
    }
    pnode.count = pnode.count + 1i32
    nodes.set(parent as size_t, pnode)
    last_child.set(parent as size_t, child)
}

func yaml_force_kind(parent : i32, want : u8, nodes : &mut vector<YNode>) {
    var pnode = nodes.at(parent as size_t)
    if(pnode.kind == 4u8) {
        pnode.kind = want
        nodes.set(parent as size_t, pnode)
    }
}

func yaml_hash_range(data : &vector<u8>, start : size_t, end : size_t) : u64 {
    return fnv_bytes_range(FNV_OFFSET, data, start, end)
}

func yaml_parse_int_flag(data : &vector<u8>, start : size_t, end : size_t) : u8 {
    if(start >= end) { return 0u8 }
    var i = start
    if(data.at(i) == 45u8) {
        i = i + 1u
        if(i >= end) { return 0u8 }
    }
    while(i < end) {
        if(!is_digit_byte(data.at(i))) { return 0u8 }
        i = i + 1u
    }
    return 1u8
}

func walk_yaml(idx : i32, nodes : &vector<YNode>, acc : &mut YamlAcc) {
    if(idx < 0i32) { return }
    var nd = nodes.at(idx as size_t)
    acc.nodes = acc.nodes + 1u64
    if(nd.kind == 1u8) {
        acc.maps = acc.maps + 1u64
    } else if(nd.kind == 2u8) {
        acc.seqs = acc.seqs + 1u64
    } else if(nd.kind == 0u8 || nd.kind == 3u8) {
        acc.scalars = acc.scalars + 1u64
    }
    if(nd.is_int == 1u8) {
        acc.ints = acc.ints + 1u64
        acc.sum_ints = acc.sum_ints + nd.val_int
    }
    if(nd.depth > acc.max_depth) { acc.max_depth = nd.depth }
    acc.h = fnv_byte(acc.h, nd.kind)
    acc.h = fnv_byte(acc.h, nd.is_int)
    acc.h = fnv_u64(acc.h, nd.key_hash)
    acc.h = fnv_u64(acc.h, nd.val_hash)
    acc.h = fnv_i64(acc.h, nd.val_int)
    acc.h = fnv_u32(acc.h, nd.count as u32)
    var child = nd.first
    while(child >= 0i32) {
        walk_yaml(child, nodes, acc)
        child = nodes.at(child as size_t).next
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
    var nbytes = data.size()
    var nodes = vector<YNode>()
    var last_child = vector<i32>()
    var root = yaml_new_node(4u8, 0u8, FNV_OFFSET, FNV_OFFSET, 0i64, 0i32, &mut nodes, &mut last_child)
    var stack_indent = vector<i32>()
    var stack_node = vector<i32>()
    stack_indent.push(-1i32)
    stack_node.push(root)
    var max_depth_seen : i32 = 0i32
    var i : size_t = 0u
    while(i < nbytes) {
        var line_start = i
        while(i < nbytes && data.at(i) != 10u8) { i = i + 1u }
        var line_end = i
        if(i < nbytes && data.at(i) == 10u8) { i = i + 1u }
        if(line_end > line_start && data.at(line_end - 1u) == 13u8) { line_end = line_end - 1u }
        var indent : i32 = 0i32
        var p = line_start
        while(p < line_end && data.at(p) == 32u8) {
            indent = indent + 1i32
            p = p + 1u
        }
        if(p >= line_end) { continue }
        while(stack_indent.size() > 1u && indent <= stack_indent.at(stack_indent.size() - 1u)) {
            var popped_i = stack_indent.pop()
            var popped_n = stack_node.pop()
        }
        var parent = stack_node.at(stack_node.size() - 1u)
        var pdepth = nodes.at(parent as size_t).depth
        var ndepth = pdepth + 1i32
        if(ndepth > max_depth_seen) { max_depth_seen = ndepth }
        if(data.at(p) == 45u8 && p + 1u < line_end && data.at(p + 1u) == 32u8) {
            yaml_force_kind(parent, 2u8, &mut nodes)
            var item_start = p + 2u
            while(item_start < line_end && data.at(item_start) == 32u8) { item_start = item_start + 1u }
            var colon : size_t = line_end
            var cs = item_start
            while(cs < line_end) {
                if(data.at(cs) == 58u8) {
                    colon = cs
                    break
                }
                cs = cs + 1u
            }
            if(colon < line_end) {
                var item_map = yaml_new_node(1u8, 0u8, FNV_OFFSET, FNV_OFFSET, 0i64, ndepth, &mut nodes, &mut last_child)
                yaml_attach(parent, item_map, &mut nodes, &mut last_child)
                var key_end = colon
                while(key_end > item_start && data.at(key_end - 1u) == 32u8) { key_end = key_end - 1u }
                var kh = yaml_hash_range(&data, item_start, key_end)
                var vs = colon + 1u
                while(vs < line_end && data.at(vs) == 32u8) { vs = vs + 1u }
                var ve = line_end
                while(ve > vs && data.at(ve - 1u) == 32u8) { ve = ve - 1u }
                if(vs >= ve) {
                    var cont = yaml_new_node(4u8, 0u8, kh, FNV_OFFSET, 0i64, ndepth + 1i32, &mut nodes, &mut last_child)
                    yaml_attach(item_map, cont, &mut nodes, &mut last_child)
                    stack_indent.push(indent)
                    stack_node.push(cont)
                } else {
                    var vh = yaml_hash_range(&data, vs, ve)
                    var isint = yaml_parse_int_flag(&data, vs, ve)
                    var vi : i64 = 0i64
                    if(isint == 1u8) { vi = parse_dec_range(&data, vs, ve) }
                    var sc = yaml_new_node(0u8, isint, kh, vh, vi, ndepth + 1i32, &mut nodes, &mut last_child)
                    yaml_attach(item_map, sc, &mut nodes, &mut last_child)
                    stack_indent.push(indent)
                    stack_node.push(item_map)
                }
            } else {
                var vh = yaml_hash_range(&data, item_start, line_end)
                var isint = yaml_parse_int_flag(&data, item_start, line_end)
                var vi : i64 = 0i64
                if(isint == 1u8) { vi = parse_dec_range(&data, item_start, line_end) }
                var item = yaml_new_node(3u8, isint, FNV_OFFSET, vh, vi, ndepth, &mut nodes, &mut last_child)
                yaml_attach(parent, item, &mut nodes, &mut last_child)
            }
        } else {
            yaml_force_kind(parent, 1u8, &mut nodes)
            var colon : size_t = line_end
            var cs = p
            while(cs < line_end) {
                if(data.at(cs) == 58u8) {
                    colon = cs
                    break
                }
                cs = cs + 1u
            }
            if(colon < line_end) {
                var key_end = colon
                while(key_end > p && data.at(key_end - 1u) == 32u8) { key_end = key_end - 1u }
                var kh = yaml_hash_range(&data, p, key_end)
                var vs = colon + 1u
                while(vs < line_end && data.at(vs) == 32u8) { vs = vs + 1u }
                var ve = line_end
                while(ve > vs && data.at(ve - 1u) == 32u8) { ve = ve - 1u }
                if(vs >= ve) {
                    var cont = yaml_new_node(4u8, 0u8, kh, FNV_OFFSET, 0i64, ndepth, &mut nodes, &mut last_child)
                    yaml_attach(parent, cont, &mut nodes, &mut last_child)
                    stack_indent.push(indent)
                    stack_node.push(cont)
                } else {
                    var vh = yaml_hash_range(&data, vs, ve)
                    var isint = yaml_parse_int_flag(&data, vs, ve)
                    var vi : i64 = 0i64
                    if(isint == 1u8) { vi = parse_dec_range(&data, vs, ve) }
                    var sc = yaml_new_node(0u8, isint, kh, vh, vi, ndepth, &mut nodes, &mut last_child)
                    yaml_attach(parent, sc, &mut nodes, &mut last_child)
                }
            }
        }
    }
    var acc = YamlAcc {
        nodes : 0u64, maps : 0u64, seqs : 0u64, scalars : 0u64, ints : 0u64,
        sum_ints : 0i64, max_depth : 0i32, h : FNV_OFFSET
    }
    walk_yaml(root, &nodes, &mut acc)
    var out = string()
    out.append_view("yaml nodes=")
    append_u64(&mut out, acc.nodes)
    out.append_view(" maps=")
    append_u64(&mut out, acc.maps)
    out.append_view(" seqs=")
    append_u64(&mut out, acc.seqs)
    out.append_view(" scalars=")
    append_u64(&mut out, acc.scalars)
    out.append_view(" ints=")
    append_u64(&mut out, acc.ints)
    out.append_view(" sum_ints=")
    append_i64(&mut out, acc.sum_ints)
    out.append_view(" max_depth=")
    append_i64(&mut out, acc.max_depth as i64)
    out.append_view(" fnv=")
    append_hex16(&mut out, acc.h)
    out.append('\n')
    return emit_output(&out)
}

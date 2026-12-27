// Goose workload `sexp`: parse S-expressions into a node arena and digest.
using namespace std;
using std::string;

struct SNode {
    var kind : u8
    var val : i64
    var first : i32
    var next : i32
    var count : i32
}
impl Copy for SNode {}

struct SexpAcc {
    var nodes : u64
    var ints : u64
    var syms : u64
    var lists : u64
    var sum : i64
    var h : u64
}

func skip_ws(data : &vector<u8>, pos : &mut size_t) {
    while(*pos < data.size() && is_space_byte(data.at(*pos))) {
        *pos = *pos + 1u
    }
}

func parse_sexp(data : &vector<u8>, pos : &mut size_t, nodes : &mut vector<SNode>) : i32 {
    skip_ws(data, pos)
    if(*pos >= data.size()) { return -1i32 }
    if(data.at(*pos) == 40u8) {
        *pos = *pos + 1u
        var myidx = nodes.size() as i32
        nodes.push(SNode { kind : 2u8, val : 0i64, first : -1i32, next : -1i32, count : 0i32 })
        var first : i32 = -1i32
        var last : i32 = -1i32
        var cnt : i32 = 0i32
        while(true) {
            skip_ws(data, pos)
            if(*pos >= data.size()) { break }
            if(data.at(*pos) == 41u8) {
                *pos = *pos + 1u
                break
            }
            var child = parse_sexp(data, pos, nodes)
            if(child < 0i32) { break }
            if(first < 0i32) {
                first = child
            } else {
                var prev = nodes.at(last as size_t)
                prev.next = child
                nodes.set(last as size_t, prev)
            }
            last = child
            cnt = cnt + 1i32
        }
        var nd = nodes.at(myidx as size_t)
        nd.first = first
        nd.count = cnt
        nodes.set(myidx as size_t, nd)
        return myidx
    }
    var start = *pos
    while(*pos < data.size() && !is_space_byte(data.at(*pos)) && data.at(*pos) != 40u8 && data.at(*pos) != 41u8) {
        *pos = *pos + 1u
    }
    var end = *pos
    if(start >= end) { return -1i32 }
    var idx = nodes.size() as i32
    if(is_digit_byte(data.at(start)) || data.at(start) == 45u8) {
        var v = parse_dec_range(data, start, end)
        nodes.push(SNode { kind : 0u8, val : v, first : -1i32, next : -1i32, count : 0i32 })
    } else {
        var hh : u64 = FNV_OFFSET
        var q = start
        while(q < end) {
            hh = fnv_byte(hh, data.at(q))
            q = q + 1u
        }
        nodes.push(SNode { kind : 1u8, val : hh as i64, first : -1i32, next : -1i32, count : 0i32 })
    }
    return idx
}

func walk_sexp(idx : i32, nodes : &vector<SNode>, acc : &mut SexpAcc) {
    if(idx < 0i32) { return }
    var nd = nodes.at(idx as size_t)
    acc.nodes = acc.nodes + 1u64
    if(nd.kind == 0u8) {
        acc.ints = acc.ints + 1u64
        acc.sum = acc.sum + nd.val
    } else if(nd.kind == 1u8) {
        acc.syms = acc.syms + 1u64
    } else {
        acc.lists = acc.lists + 1u64
    }
    acc.h = fnv_byte(acc.h, nd.kind)
    acc.h = fnv_i64(acc.h, nd.val)
    acc.h = fnv_u32(acc.h, nd.count as u32)
    var child = nd.first
    while(child >= 0i32) {
        walk_sexp(child, nodes, acc)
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
    var nodes = vector<SNode>()
    var pos : size_t = 0u
    var root = parse_sexp(&data, &mut pos, &mut nodes)
    if(root < 0i32) { return 5 }
    var acc = SexpAcc { nodes : 0u64, ints : 0u64, syms : 0u64, lists : 0u64, sum : 0i64, h : FNV_OFFSET }
    walk_sexp(root, &nodes, &mut acc)
    var out = string()
    out.append_view("sexp nodes=")
    append_u64(&mut out, acc.nodes)
    out.append_view(" ints=")
    append_u64(&mut out, acc.ints)
    out.append_view(" syms=")
    append_u64(&mut out, acc.syms)
    out.append_view(" lists=")
    append_u64(&mut out, acc.lists)
    out.append_view(" sum=")
    append_i64(&mut out, acc.sum)
    out.append_view(" fnv=")
    append_hex16(&mut out, acc.h)
    out.append('\n')
    return emit_output(&out)
}

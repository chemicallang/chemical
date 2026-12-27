// Goose workload `bintrees`: build and check complete binary trees in an arena.
using namespace std;
using std::string;

struct TNode {
    var left : i32
    var right : i32
    var value : i64
}
impl Copy for TNode {}

func build_tree(depth : i32, nodes : &mut vector<TNode>) : i32 {
    var idx = nodes.size() as i32
    nodes.push(TNode { left : -1i32, right : -1i32, value : depth as i64 })
    if(depth > 0i32) {
        var l = build_tree(depth - 1i32, nodes)
        var r = build_tree(depth - 1i32, nodes)
        var nd = nodes.at(idx as size_t)
        nd.left = l
        nd.right = r
        nd.value = depth as i64
        nodes.set(idx as size_t, nd)
    }
    return idx
}

func check_tree(idx : i32, nodes : &vector<TNode>) : i64 {
    var nd = nodes.at(idx as size_t)
    var total = nd.value
    if(nd.left >= 0i32) { total = total + check_tree(nd.left, nodes) }
    if(nd.right >= 0i32) { total = total + check_tree(nd.right, nodes) }
    return total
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
    if(data.size() < 4u) { return 5 }
    var ntasks = read_u32_le(&data, 0u)
    if(data.size() < 4u + (ntasks as size_t) * 8u) { return 5 }
    var nodes = vector<TNode>()
    var trees : u64 = 0u64
    var nodes_built : u64 = 0u64
    var check_sum : i64 = 0i64
    var h : u64 = FNV_OFFSET
    var t : u32 = 0u32
    while(t < ntasks) {
        var p : size_t = 4u + (t as size_t) * 8u
        var depth = read_u32_le(&data, p)
        var repeats = read_u32_le(&data, p + 4u)
        var r : u32 = 0u32
        while(r < repeats) {
            nodes.clear()
            var root = build_tree(depth as i32, &mut nodes)
            var chk = check_tree(root, &nodes)
            trees = trees + 1u64
            nodes_built = nodes_built + (nodes.size() as u64)
            check_sum = check_sum + chk
            h = fnv_i64(h, chk)
            r = r + 1u32
        }
        t = t + 1u32
    }
    var out = string()
    out.append_view("bintrees trees=")
    append_u64(&mut out, trees)
    out.append_view(" nodes=")
    append_u64(&mut out, nodes_built)
    out.append_view(" sum=")
    append_i64(&mut out, check_sum)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

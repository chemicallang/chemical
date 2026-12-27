// Goose workload `graph`: CSR adjacency build from binary edges + deterministic BFS.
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
    if(data.size() < 8u) { return 5 }
    var n = read_u32_le(&data, 0u)
    var m = read_u32_le(&data, 4u)
    if(data.size() < 8u + (m as size_t) * 12u) { return 5 }
    var deg = vector<u32>()
    var i : u32 = 0u32
    while(i < n) {
        deg.push(0u32)
        i = i + 1u32
    }
    var edge_sum : u64 = 0u64
    var e : u32 = 0u32
    while(e < m) {
        var base : size_t = 8u + (e as size_t) * 12u
        var u = read_u32_le(&data, base)
        var w = read_u32_le(&data, base + 8u)
        if(u < n) {
            deg.set(u as size_t, deg.at(u as size_t) + 1u32)
        }
        edge_sum = edge_sum + (w as u64)
        e = e + 1u32
    }
    var offsets = vector<u32>()
    var acc : u32 = 0u32
    var k : u32 = 0u32
    while(k <= n) {
        offsets.push(acc)
        if(k < n) { acc = acc + deg.at(k as size_t) }
        k = k + 1u32
    }
    var cursor = vector<u32>()
    var ci : u32 = 0u32
    while(ci < n) {
        cursor.push(offsets.at(ci as size_t))
        ci = ci + 1u32
    }
    var adj = vector<u32>()
    var ai : u32 = 0u32
    while(ai < m) {
        adj.push(0u32)
        ai = ai + 1u32
    }
    e = 0u32
    while(e < m) {
        var base : size_t = 8u + (e as size_t) * 12u
        var u = read_u32_le(&data, base)
        var v = read_u32_le(&data, base + 4u)
        if(u < n) {
            var pos = cursor.at(u as size_t)
            if(pos < m) {
                adj.set(pos as size_t, v)
                cursor.set(u as size_t, pos + 1u32)
            }
        }
        e = e + 1u32
    }
    var dist = vector<i32>()
    var di : u32 = 0u32
    while(di < n) {
        dist.push(-1i32)
        di = di + 1u32
    }
    var queue = vector<u32>()
    if(n > 0u) {
        dist.set(0u, 0i32)
        queue.push(0u32)
    }
    var head : size_t = 0u
    var visited : u64 = 0u64
    var dist_sum : i64 = 0i64
    var max_dist : i32 = 0i32
    var h : u64 = FNV_OFFSET
    while(head < queue.size()) {
        var u = queue.at(head)
        head = head + 1u
        visited = visited + 1u64
        var du = dist.at(u as size_t)
        dist_sum = dist_sum + (du as i64)
        if(du > max_dist) { max_dist = du }
        h = fnv_u32(h, u)
        var start = offsets.at(u as size_t)
        var end = offsets.at((u + 1u32) as size_t)
        var p = start
        while(p < end) {
            var v = adj.at(p as size_t)
            if(v < n && dist.at(v as size_t) < 0i32) {
                dist.set(v as size_t, du + 1i32)
                queue.push(v)
            }
            p = p + 1u32
        }
    }
    var out = string()
    out.append_view("graph n=")
    append_u64(&mut out, n as u64)
    out.append_view(" m=")
    append_u64(&mut out, m as u64)
    out.append_view(" visited=")
    append_u64(&mut out, visited)
    out.append_view(" dist_sum=")
    append_i64(&mut out, dist_sum)
    out.append_view(" max_dist=")
    append_i64(&mut out, max_dist as i64)
    out.append_view(" edge_sum=")
    append_u64(&mut out, edge_sum)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

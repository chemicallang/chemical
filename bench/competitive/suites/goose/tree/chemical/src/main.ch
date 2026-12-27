// Goose workload `tree`: binary search tree in a safe node arena + in-order walk.
using namespace std;
using std::string;

struct TreeNode {
    var value : i64
    var left : i32
    var right : i32
    var depth : i32
}
impl Copy for TreeNode {}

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
    var nodes = vector<TreeNode>()
    var i : size_t = 0u
    var saw_header = false
    var max_depth : i32 = 0i32
    while(i < nbytes) {
        while(i < nbytes && is_space_byte(data.at(i))) { i = i + 1u }
        if(i >= nbytes) { break }
        var start = i
        if(data.at(i) == 45u8 || data.at(i) == 43u8) { i = i + 1u }
        while(i < nbytes && is_digit_byte(data.at(i))) { i = i + 1u }
        var val = parse_dec_range(&data, start, i)
        if(!saw_header) {
            saw_header = true
        } else {
            if(nodes.size() == 0u) {
                nodes.push(TreeNode { value : val, left : -1i32, right : -1i32, depth : 1i32 })
                max_depth = 1i32
            } else {
                var cur : i32 = 0i32
                while(true) {
                    var node = nodes.at(cur as size_t)
                    if(val <= node.value) {
                        if(node.left < 0i32) {
                            var ni = nodes.size() as i32
                            node.left = ni
                            nodes.set(cur as size_t, node)
                            nodes.push(TreeNode { value : val, left : -1i32, right : -1i32, depth : node.depth + 1i32 })
                            if(node.depth + 1i32 > max_depth) { max_depth = node.depth + 1i32 }
                            break
                        } else {
                            cur = node.left
                        }
                    } else {
                        if(node.right < 0i32) {
                            var ni = nodes.size() as i32
                            node.right = ni
                            nodes.set(cur as size_t, node)
                            nodes.push(TreeNode { value : val, left : -1i32, right : -1i32, depth : node.depth + 1i32 })
                            if(node.depth + 1i32 > max_depth) { max_depth = node.depth + 1i32 }
                            break
                        } else {
                            cur = node.right
                        }
                    }
                }
            }
        }
    }
    var stack = vector<i32>()
    var cur : i32 = -1i32
    if(nodes.size() > 0u) { cur = 0i32 }
    var sum : i64 = 0i64
    var count : u64 = 0u64
    var h : u64 = FNV_OFFSET
    while(cur >= 0i32 || stack.size() > 0u) {
        while(cur >= 0i32) {
            stack.push(cur)
            cur = nodes.at(cur as size_t).left
        }
        var popped = stack.pop()
        if(popped is Option.Some) {
            var Some(sidx) = popped else return 5
            var nd = nodes.at(sidx as size_t)
            sum = sum + nd.value
            count = count + 1u64
            h = fnv_i64(h, nd.value)
            cur = nd.right
        } else {
            break
        }
    }
    var out = string()
    out.append_view("tree count=")
    append_u64(&mut out, count)
    out.append_view(" sum=")
    append_i64(&mut out, sum)
    out.append_view(" max_depth=")
    append_i64(&mut out, max_depth as i64)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

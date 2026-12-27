// Goose workload `interp`: execute a straight-line stack bytecode fixture.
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
    if(data.size() < 4u) { return 5 }
    var nops = read_u32_le(&data, 0u)
    var mem = vector<i64>()
    var init_i : u32 = 0u32
    while(init_i < 8u32) {
        mem.push(0i64)
        init_i = init_i + 1u32
    }
    var stack = vector<i64>()
    var max_stack : u64 = 0u64
    var pc : u32 = 0u32
    var p : size_t = 4u
    while(pc < nops) {
        if(p + 5u > data.size()) { return 6 }
        var op = data.at(p) as u8
        var imm = read_i32_le(&data, p + 1u) as i64
        p = p + 5u
        if(op == 1u8) {
            stack.push(imm)
        } else if(op == 2u8) {
            if(stack.size() < 2u) { return 7 }
            var Some(b) = stack.pop() else return 7
            var Some(a) = stack.pop() else return 7
            stack.push(a + b)
        } else if(op == 3u8) {
            if(stack.size() < 2u) { return 7 }
            var Some(b) = stack.pop() else return 7
            var Some(a) = stack.pop() else return 7
            stack.push(a - b)
        } else if(op == 4u8) {
            if(stack.size() < 2u) { return 7 }
            var Some(b) = stack.pop() else return 7
            var Some(a) = stack.pop() else return 7
            stack.push(a * b)
        } else if(op == 5u8) {
            if(imm < 0i64 || imm >= 8i64) { return 8 }
            stack.push(mem.at(imm as size_t))
        } else if(op == 6u8) {
            if(imm < 0i64 || imm >= 8i64) { return 8 }
            if(stack.size() == 0u) { return 7 }
            var Some(v) = stack.pop() else return 7
            mem.set(imm as size_t, v)
        } else if(op == 7u8) {
            if(stack.size() == 0u) { return 7 }
            stack.push(stack.at(stack.size() - 1u))
        } else {
            return 9
        }
        if((stack.size() as u64) > max_stack) { max_stack = stack.size() as u64 }
        pc = pc + 1u32
    }
    var out = string()
    out.append_view("interp ops=")
    append_u64(&mut out, nops as u64)
    out.append_view(" max_stack=")
    append_u64(&mut out, max_stack)
    var h : u64 = FNV_OFFSET
    var mi : size_t = 0u
    while(mi < 8u) {
        out.append_view(" m")
        append_u64(&mut out, mi as u64)
        out.append('=')
        append_i64(&mut out, mem.at(mi))
        h = fnv_i64(h, mem.at(mi))
        mi = mi + 1u
    }
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

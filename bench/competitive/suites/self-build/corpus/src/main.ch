using std::string
using std::string_view

func mix(x : u64, y : u64) : u64 {
    var a : u64 = x + y
    var b : u64 = y ^ (x >> 7)
    a = a + b
    return a ^ b
}

public func main() : int {
    var acc : u64 = 0x123456789abcdef0u64
    for(var i : u64 = 0u; i < 256u; i = i + 1u) {
        acc = mix(acc, i + 0x9e3779b97f4a7c15u64)
    }
    var p = path::PathBuf.from("/a/b/self-build.txt")
    var data : [4]u8 = ['s','e','l','f']
    var view : [u8] = data
    var digest = crypto::sha256(view)
    var value = JsonValue.String(string("self-build"))
    var compact = json::stringify(&value)
    println(`${p.basename().as_view()} ${digest[0]} ${compact} ${acc}`)
    return 0
}

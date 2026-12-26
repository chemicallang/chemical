// A1.10 alias/access-facts exploratory micro workload.
// Safe-tier source. Functions take shared and mutable fixed-array references
// whose MIR facts publish readonly/noalias/nonnull/dereferenceable/align/noundef
// for LLVM and `restrict` for C.
using namespace std;

func sum64(a : &[64]i64, n : u32) : i64 {
    var s : i64 = 0i64
    var i : u32 = 0u32
    while(i < n) {
        s = s + a[i]
        i++
    }
    return s
}

func add64(a : &mut [64]i64, x : i64, n : u32) {
    var i : u32 = 0u32
    while(i < n) {
        a[i] = a[i] + x
        i++
    }
}

func dot64(a : &[64]i64, b : &[64]i64, n : u32) : i64 {
    var s : i64 = 0i64
    var i : u32 = 0u32
    while(i < n) {
        s = s + a[i] * b[i]
        i++
    }
    return s
}

public func main() : int {
    var a : [64]i64
    var b : [64]i64
    var i : u32 = 0u32
    while(i < 64u32) {
        a[i] = (i as i64) + 1i64
        b[i] = (i as i64) * 2i64 + 1i64
        i++
    }
    var checksum : i64 = 0i64
    var iters : u32 = 0u32
    var start = std::chrono::Instant::now()
    while(iters < 1500000u32) {
        var s1 = sum64(&a, 64u32)
        add64(&mut a, 3i64, 64u32)
        var s2 = sum64(&a, 64u32)
        var d = dot64(&a, &b, 64u32)
        checksum = checksum + (s1 & 255i64) + (s2 & 255i64) + (d & 255i64)
        iters++
    }
    var ns = std::chrono::Instant::now().duration_since(&start).as_nanos()
    println(`checksum ${checksum}`)
    println(`timing_ns ${ns}`)
    return 0
}

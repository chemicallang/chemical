// A1.9 local non-escaping closure stack optimization exploratory micro workload.
// Safe-tier source: zero raw-pointer/FFI/asm tokens. The same source is compiled
// with the optimization enabled and with CHEM_DISABLE_CLOSURE_STACK=1 (heap
// baseline); timings are printed via std::chrono::Instant.
using namespace std;

public func main() : int {
    const DIRECT_N : u32 = 200000u32
    const MULTI_N : u32 = 100000u32
    const SEED : u64 = 3u64

    // direct: create a capturing closure and call it once per iteration.
    var direct_sum : u64 = 0u64
    var direct_start = std::chrono::Instant::now()
    var i : u32 = 0u32
    while(i < DIRECT_N) {
        var seed = (i as u64) + SEED
        var f = |seed|() => { return seed * 2u64 + 1u64 }
        direct_sum = direct_sum + f()
        i = i + 1u32
    }
    var direct_ns = std::chrono::Instant::now().duration_since(&direct_start).as_nanos()

    // multi: create one closure and call it three times per iteration.
    var multi_sum : u64 = 0u64
    var multi_start = std::chrono::Instant::now()
    i = 0u32
    while(i < MULTI_N) {
        var a = (i as u64) + 1u64
        var b = (i as u64) + 2u64
        var g = |a, b|() => { return a + b }
        multi_sum = multi_sum + g() + g() + g()
        i = i + 1u32
    }
    var multi_ns = std::chrono::Instant::now().duration_since(&multi_start).as_nanos()

    println(`checksum direct ${direct_sum}`)
    println(`checksum multi ${multi_sum}`)
    println(`timing direct_ns ${direct_ns}`)
    println(`timing multi_ns ${multi_ns}`)
    return 0
}

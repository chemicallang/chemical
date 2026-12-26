// A1.14 scoped structured concurrency exploratory micro workload.
// Safe-tier source: zero raw-pointer/FFI/asm tokens. Measures the same
// two-worker borrow+increment scope loop through the new A1.14 scope API and
// through the existing std::thread.scoped_run_closure baseline. Exploratory
// only; no performance claim.
using namespace std;

const SCOPE_ITERS : u32 = 500u32;

public func main() : int {
    var checksum_scope : u64 = 0u64
    var checksum_baseline : u64 = 0u64

    var scope_start = std::chrono::Instant::now()
    var i : u32 = 0u32
    while(i < SCOPE_ITERS) {
        var a = 0
        var b = 0
        std::concurrency.scope(|&mut a, &mut b|(s : &mut std::concurrency.Scope) => {
            s.spawn(|&mut a|() => { *a = *a + 1 })
            s.spawn(|&mut b|() => { *b = *b + 1 })
        })
        checksum_scope = checksum_scope + (a as u64) + (b as u64)
        i = i + 1u32
    }
    var scope_ns = std::chrono::Instant::now().duration_since(&scope_start).as_nanos()

    var baseline_start = std::chrono::Instant::now()
    i = 0u32
    while(i < SCOPE_ITERS) {
        var a = 0
        var b = 0
        std::thread.scoped_run_closure(|&mut a, &mut b|(s : &mut std::thread.ScopedClosureScope) => {
            std::thread.scoped_spawn_closure_in(s, |&mut a|() => { *a = *a + 1 })
            std::thread.scoped_spawn_closure_in(s, |&mut b|() => { *b = *b + 1 })
        })
        checksum_baseline = checksum_baseline + (a as u64) + (b as u64)
        i = i + 1u32
    }
    var baseline_ns = std::chrono::Instant::now().duration_since(&baseline_start).as_nanos()

    println(`checksum scope ${checksum_scope}`)
    println(`checksum baseline ${checksum_baseline}`)
    println(`timing scope_ns ${scope_ns}`)
    println(`timing baseline_ns ${baseline_ns}`)
    return 0
}

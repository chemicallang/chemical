// A1.6 arena / gen_arena exploratory micro workload.
// Safe-tier source: no raw/FFI/asm tokens. Timings are printed by the
// program using std::chrono::Instant; deterministic checksums are verified by
// the suite-local runner (receipts are exploratory, not a market claim).
using namespace std;

public func main() : int {
    // ---- GenArena: 1,000,000 insert -> get_mut -> remove cycles -----------
    var gen = GenArena<u64>()
    var gen_checksum : u64 = 0u64
    var gen_start = std::chrono::Instant::now()
    var gi : u32 = 0u32
    while(gi < 1000000u32) {
        var gh = gen.insert((gi as u64) + 1u64)
        var gmr = gen.get_mut(gh)
        var Present(gp) = gmr else return 10
        *gp = *gp + 1u64
        var grm = gen.remove(gh)
        var Some(gv) = grm else return 11
        gen_checksum = gen_checksum + gv
        gi = gi + 1u32
    }
    var gen_ns = std::chrono::Instant::now().duration_since(&gen_start).as_nanos()

    // ---- Arena: 1,000,000 alloc -> get_mut -> remove cycles ---------------
    var arena = Arena<u64>()
    var arena_checksum : u64 = 0u64
    var arena_start = std::chrono::Instant::now()
    var ai : u32 = 0u32
    while(ai < 1000000u32) {
        var aidx = arena.alloc((ai as u64) + 1u64)
        var amr = arena.get_mut(aidx)
        var Present(ap) = amr else return 20
        *ap = *ap + 1u64
        var arm = arena.remove(aidx)
        var Some(av) = arm else return 21
        arena_checksum = arena_checksum + av
        ai = ai + 1u32
    }
    var arena_ns = std::chrono::Instant::now().duration_since(&arena_start).as_nanos()
    arena.reset()

    // ---- GenArena clear cycle: 2,000 * (64 insert + clear) ----------------
    var gc = GenArena<u64>()
    var clear_checksum : u64 = 0u64
    var clear_start = std::chrono::Instant::now()
    var cr : u32 = 0u32
    while(cr < 2000u32) {
        var ci : u32 = 0u32
        while(ci < 64u32) {
            var ch = gc.insert(ci as u64)
            clear_checksum = clear_checksum + (ch.index() as u64)
            ci = ci + 1u32
        }
        gc.clear()
        cr = cr + 1u32
    }
    var clear_ns = std::chrono::Instant::now().duration_since(&clear_start).as_nanos()

    // ---- Arena reset cycle: 10,000 * (16 alloc + reset) -------------------
    var ar = Arena<u64>()
    var reset_checksum : u64 = 0u64
    var reset_start = std::chrono::Instant::now()
    var rr : u32 = 0u32
    while(rr < 10000u32) {
        var ri : u32 = 0u32
        while(ri < 16u32) {
            var ridx = ar.alloc(ri as u64)
            reset_checksum = reset_checksum + (ridx.index() as u64)
            ri = ri + 1u32
        }
        ar.reset()
        rr = rr + 1u32
    }
    var reset_ns = std::chrono::Instant::now().duration_since(&reset_start).as_nanos()

    // ---- Arena empty-slot reset overhead: 1,000,000 resets ----------------
    var er = Arena<u64>()
    var er_start = std::chrono::Instant::now()
    var ec : u32 = 0u32
    while(ec < 1000000u32) {
        er.reset()
        ec = ec + 1u32
    }
    var empty_reset_ns = std::chrono::Instant::now().duration_since(&er_start).as_nanos()

    println(`checksum ${gen_checksum} ${arena_checksum} ${clear_checksum} ${reset_checksum}`)
    println(`timing gen_ns ${gen_ns}`)
    println(`timing arena_ns ${arena_ns}`)
    println(`timing clear_ns ${clear_ns}`)
    println(`timing reset_ns ${reset_ns}`)
    println(`timing empty_reset_ns ${empty_reset_ns}`)
    return 0
}

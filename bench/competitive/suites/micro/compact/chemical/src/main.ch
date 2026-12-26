// A1.8 compact library types exploratory micro workload.
// Safe-tier source: zero raw-pointer/FFI/asm tokens. Timings are printed by the
// program using std::chrono::Instant; deterministic checksums and layout bytes
// are verified by the suite-local runner (receipts are exploratory, not a
// market claim).
using namespace std;

public func main() : int {
    const N : u32 = 200000u32
    const READ_PASSES : u32 = 10u32
    const WRITE_PASSES : u32 = 10u32
    const CLEAR_CYCLES : u32 = 2000u32
    const CLEAR_ELEMS : u32 = 64u32
    const STR_RECORDS : u32 = 50000u32
    const STR_READ_PASSES : u32 = 3u32

    println(`layout ${sizeof(CompactVec<u64>)} ${sizeof(vector<u64>)} ${sizeof(VarString)} ${sizeof(std::string)}`)

    // ---- CompactVec growth: 200,000 pushes from empty ----------------------
    var cv_grow = CompactVec<u64>()
    var cv_grow_start = std::chrono::Instant::now()
    var i : u32 = 0u32
    while(i < N) {
        cv_grow.push((i as u64) * 3u64 + 1u64)
        i = i + 1u32
    }
    var cv_grow_ns = std::chrono::Instant::now().duration_since(&cv_grow_start).as_nanos()

    var sv_grow = vector<u64>()
    var sv_grow_start = std::chrono::Instant::now()
    i = 0u32
    while(i < N) {
        sv_grow.push((i as u64) * 3u64 + 1u64)
        i = i + 1u32
    }
    var sv_grow_ns = std::chrono::Instant::now().duration_since(&sv_grow_start).as_nanos()

    var cv_grow_sum : u64 = 0u64
    var sv_grow_sum : u64 = 0u64
    i = 0u32
    while(i < N) {
        cv_grow_sum = cv_grow_sum + cv_grow.at(i as size_t)
        sv_grow_sum = sv_grow_sum + sv_grow.at(i as size_t)
        i = i + 1u32
    }

    // ---- Preallocated arrays for indexed read/write ------------------------
    var cv = CompactVec<u64>.with_capacity(N as size_t)
    var sv = vector<u64>.with_capacity(N as size_t)
    i = 0u32
    while(i < N) {
        cv.push(i as u64)
        sv.push(i as u64)
        i = i + 1u32
    }

    var cv_read_sum : u64 = 0u64
    var cv_read_start = std::chrono::Instant::now()
    var pass : u32 = 0u32
    while(pass < READ_PASSES) {
        i = 0u32
        while(i < N) {
            cv_read_sum = cv_read_sum + cv.at(i as size_t)
            i = i + 1u32
        }
        pass = pass + 1u32
    }
    var cv_read_ns = std::chrono::Instant::now().duration_since(&cv_read_start).as_nanos()

    var sv_read_sum : u64 = 0u64
    var sv_read_start = std::chrono::Instant::now()
    pass = 0u32
    while(pass < READ_PASSES) {
        i = 0u32
        while(i < N) {
            sv_read_sum = sv_read_sum + sv.at(i as size_t)
            i = i + 1u32
        }
        pass = pass + 1u32
    }
    var sv_read_ns = std::chrono::Instant::now().duration_since(&sv_read_start).as_nanos()

    var cv_write_start = std::chrono::Instant::now()
    pass = 0u32
    while(pass < WRITE_PASSES) {
        i = 0u32
        while(i < N) {
            cv.set(i as size_t, (i as u64) + (pass as u64))
            i = i + 1u32
        }
        pass = pass + 1u32
    }
    var cv_write_ns = std::chrono::Instant::now().duration_since(&cv_write_start).as_nanos()

    var sv_write_start = std::chrono::Instant::now()
    pass = 0u32
    while(pass < WRITE_PASSES) {
        i = 0u32
        while(i < N) {
            sv.set(i as size_t, (i as u64) + (pass as u64))
            i = i + 1u32
        }
        pass = pass + 1u32
    }
    var sv_write_ns = std::chrono::Instant::now().duration_since(&sv_write_start).as_nanos()

    var cv_write_sum : u64 = 0u64
    var sv_write_sum : u64 = 0u64
    i = 0u32
    while(i < N) {
        cv_write_sum = cv_write_sum + cv.at(i as size_t)
        sv_write_sum = sv_write_sum + sv.at(i as size_t)
        i = i + 1u32
    }

    // ---- 64-element push + clear cycles -----------------------------------
    var cv_clear = CompactVec<u64>.with_capacity(CLEAR_ELEMS as size_t)
    var cv_clear_sum : u64 = 0u64
    var cv_clear_start = std::chrono::Instant::now()
    var cyc : u32 = 0u32
    while(cyc < CLEAR_CYCLES) {
        var j : u32 = 0u32
        while(j < CLEAR_ELEMS) {
            cv_clear.push(j as u64)
            cv_clear_sum = cv_clear_sum + (j as u64)
            j = j + 1u32
        }
        cv_clear.clear()
        cyc = cyc + 1u32
    }
    var cv_clear_ns = std::chrono::Instant::now().duration_since(&cv_clear_start).as_nanos()

    var sv_clear = vector<u64>.with_capacity(CLEAR_ELEMS as size_t)
    var sv_clear_sum : u64 = 0u64
    var sv_clear_start = std::chrono::Instant::now()
    cyc = 0u32
    while(cyc < CLEAR_CYCLES) {
        var j : u32 = 0u32
        while(j < CLEAR_ELEMS) {
            sv_clear.push(j as u64)
            sv_clear_sum = sv_clear_sum + (j as u64)
            j = j + 1u32
        }
        sv_clear.clear()
        cyc = cyc + 1u32
    }
    var sv_clear_ns = std::chrono::Instant::now().duration_since(&sv_clear_start).as_nanos()

    // ---- JSON-like string building: 50,000 x 24-byte records --------------
    var p1 = std::string_view("{\"k\":\"")
    var p2 = std::string_view("\",\"v\":1234567890}")

    var cs = VarString()
    var cs_append_start = std::chrono::Instant::now()
    i = 0u32
    while(i < STR_RECORDS) {
        cs.append(p1)
        var digit : int = 48 + ((i % 10u32) as int)
        cs.push_char(digit as char)
        cs.append(p2)
        i = i + 1u32
    }
    var cs_append_ns = std::chrono::Instant::now().duration_since(&cs_append_start).as_nanos()

    var ss = std::string()
    var ss_append_start = std::chrono::Instant::now()
    i = 0u32
    while(i < STR_RECORDS) {
        ss.append_view(&p1)
        var digit : int = 48 + ((i % 10u32) as int)
        ss.append(digit as char)
        ss.append_view(&p2)
        i = i + 1u32
    }
    var ss_append_ns = std::chrono::Instant::now().duration_since(&ss_append_start).as_nanos()

    var cs_len = cs.size()
    var ss_len = ss.size()
    var cs_sum : u64 = 0u64
    var cs_read_start = std::chrono::Instant::now()
    pass = 0u32
    while(pass < STR_READ_PASSES) {
        var idx : size_t = 0u
        while(idx < cs_len) {
            cs_sum = cs_sum + ((cs.at(idx) as u8) as u64)
            idx = idx + 1u
        }
        pass = pass + 1u32
    }
    var cs_read_ns = std::chrono::Instant::now().duration_since(&cs_read_start).as_nanos()

    var ss_sum : u64 = 0u64
    var ss_read_start = std::chrono::Instant::now()
    pass = 0u32
    while(pass < STR_READ_PASSES) {
        var idx : size_t = 0u
        while(idx < ss_len) {
            ss_sum = ss_sum + ((ss.at(idx) as u8) as u64)
            idx = idx + 1u
        }
        pass = pass + 1u32
    }
    var ss_read_ns = std::chrono::Instant::now().duration_since(&ss_read_start).as_nanos()

    // ---- 64-byte append + clear cycles ------------------------------------
    var chunk = std::string_view("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef")
    var cs_clear = VarString()
    var cs_clear_sum : u64 = 0u64
    var cs_clear_start = std::chrono::Instant::now()
    cyc = 0u32
    while(cyc < CLEAR_CYCLES) {
        cs_clear.append(chunk)
        cs_clear_sum = cs_clear_sum + (cs_clear.size() as u64)
        cs_clear.clear()
        cyc = cyc + 1u32
    }
    var cs_clear_ns = std::chrono::Instant::now().duration_since(&cs_clear_start).as_nanos()

    var ss_clear = std::string()
    var ss_clear_sum : u64 = 0u64
    var ss_clear_start = std::chrono::Instant::now()
    cyc = 0u32
    while(cyc < CLEAR_CYCLES) {
        ss_clear.append_view(&chunk)
        ss_clear_sum = ss_clear_sum + (ss_clear.size() as u64)
        ss_clear.clear()
        cyc = cyc + 1u32
    }
    var ss_clear_ns = std::chrono::Instant::now().duration_since(&ss_clear_start).as_nanos()

    // ---- UTF-8 round-trip parity (not timed separately) -------------------
    var utf8 = VarString.from_view(std::string_view("héllo 水 😀"))
    var utf8_std = utf8.to_string()
    var utf8_cv_sum : u64 = 0u64
    var utf8_ss_sum : u64 = 0u64
    var ui : size_t = 0u
    while(ui < utf8.size()) {
        utf8_cv_sum = utf8_cv_sum + ((utf8.at(ui) as u8) as u64)
        ui = ui + 1u
    }
    ui = 0u
    while(ui < utf8_std.size()) {
        utf8_ss_sum = utf8_ss_sum + ((utf8_std.at(ui) as u8) as u64)
        ui = ui + 1u
    }

    println(`checksum cv_grow ${cv_grow_sum}`)
    println(`checksum sv_grow ${sv_grow_sum}`)
    println(`checksum cv_read ${cv_read_sum}`)
    println(`checksum sv_read ${sv_read_sum}`)
    println(`checksum cv_write ${cv_write_sum}`)
    println(`checksum sv_write ${sv_write_sum}`)
    println(`checksum cv_clear ${cv_clear_sum}`)
    println(`checksum sv_clear ${sv_clear_sum}`)
    println(`checksum cs_len ${cs_len}`)
    println(`checksum ss_len ${ss_len}`)
    println(`checksum cs_sum ${cs_sum}`)
    println(`checksum ss_sum ${ss_sum}`)
    println(`checksum cs_clear ${cs_clear_sum}`)
    println(`checksum ss_clear ${ss_clear_sum}`)
    println(`checksum utf8_cv_len ${utf8.size()}`)
    println(`checksum utf8_ss_len ${utf8_std.size()}`)
    println(`checksum utf8_cv_sum ${utf8_cv_sum}`)
    println(`checksum utf8_ss_sum ${utf8_ss_sum}`)

    println(`timing cv_grow_ns ${cv_grow_ns}`)
    println(`timing sv_grow_ns ${sv_grow_ns}`)
    println(`timing cv_read_ns ${cv_read_ns}`)
    println(`timing sv_read_ns ${sv_read_ns}`)
    println(`timing cv_write_ns ${cv_write_ns}`)
    println(`timing sv_write_ns ${sv_write_ns}`)
    println(`timing cv_clear_ns ${cv_clear_ns}`)
    println(`timing sv_clear_ns ${sv_clear_ns}`)
    println(`timing cs_append_ns ${cs_append_ns}`)
    println(`timing ss_append_ns ${ss_append_ns}`)
    println(`timing cs_read_ns ${cs_read_ns}`)
    println(`timing ss_read_ns ${ss_read_ns}`)
    println(`timing cs_clear_ns ${cs_clear_ns}`)
    println(`timing ss_clear_ns ${ss_clear_ns}`)
    return 0
}

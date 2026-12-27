// A1.11 construct-in-destination exploratory micro workload.
// Safe-tier source (zero raw-pointer/FFI/asm tokens). The same source is
// compiled with construct-in-destination enabled and with
// CHEM_DISABLE_CONSTRUCT_IN_DEST=1 (baseline temp+move/copy path).
using namespace std;

@thread_local var drops : i64 = 0i64
@thread_local var drop_sum : i64 = 0i64
@thread_local var elapsed_struct_ns : i64 = 0i64
@thread_local var elapsed_vector_ns : i64 = 0i64
@thread_local var elapsed_box_ns : i64 = 0i64

struct Record {
    var a : i64
    var b : i64
    var c : i64
    var d : i64
    @delete
    func delete(&self) {
        drops = drops + 1i64
        drop_sum = drop_sum + self.a
    }
}

struct Nested {
    var inner : Record
    var tag : i64
}

variant Slot {
    Empty()
    One(r : Record)
}

func make_record(x : i64) : Record {
    return Record { a : x, b : x + 1i64, c : x + 2i64, d : x + 3i64 }
}

func make_nested(x : i64) : Nested {
    return Nested {
        inner : Record { a : x, b : x + 1i64, c : x + 2i64, d : x + 3i64 },
        tag : x
    }
}

func make_slot(x : i64) : Slot {
    return Slot.One(make_record(x))
}

func take_record(r : Record) : i64 {
    return r.a + r.b + r.c + r.d
}

func pick_record(flag : bool) : Record {
    var c = if(flag) make_record(7i64) else make_record(8i64)
    return c
}

func run_struct_phase(n : u32) : i64 {
    var acc : i64 = 0i64
    var start = std::chrono::Instant::now()
    var i : u32 = 0u32
    while(i < n) {
        var x = i as i64
        var r = make_record(x)
        acc = acc + r.a
        var nested = make_nested(x)
        acc = acc + nested.inner.b + nested.tag
        var s = take_record(make_record(x + 1i64))
        acc = acc + s
        var p = pick_record((i & 1u32) == 0u32)
        acc = acc + p.a
        var slot = make_slot(x + 2i64)
        if(slot is Slot.One) {
            var One(sr) = slot else return 91
            acc = acc + sr.b
        } else {
            return 92
        }
        i = i + 1u32
    }
    elapsed_struct_ns = std::chrono::Instant::now().duration_since(&start).as_nanos()
    return acc
}

func run_vector_phase(n : u32) : i64 {
    var acc : i64 = 0i64
    var vec = vector<Record>()
    vec.reserve(n as size_t)
    var start = std::chrono::Instant::now()
    var j : u32 = 0u32
    while(j < n) {
        vec.push(make_record((j as i64) + 3i64))
        vec.push(Record { a : (j as i64) + 4i64, b : 0i64, c : 1i64, d : 2i64 })
        j = j + 1u32
    }
    var k : u32 = 0u32
    while(k < n) {
        var Some(r0) = vec.get((k * 2u32) as size_t) else return 93
        var Some(r1) = vec.get((k * 2u32 + 1u32) as size_t) else return 94
        acc = acc + r0.c + r1.a
        k = k + 1u32
    }
    elapsed_vector_ns = std::chrono::Instant::now().duration_since(&start).as_nanos()
    return acc
}

func run_box_phase(n : u32) : i64 {
    var acc : i64 = 0i64
    var start = std::chrono::Instant::now()
    var i : u32 = 0u32
    while(i < n) {
        var b = std::Box.new(make_record(i as i64))
        acc = acc + b.get().a + b.get().d
        i = i + 1u32
    }
    elapsed_box_ns = std::chrono::Instant::now().duration_since(&start).as_nanos()
    return acc
}

func run_workload() : int {
    const N : u32 = 100000u32
    const BOX_N : u32 = 20000u32
    var checksum : i64 = 0i64
    checksum = checksum + run_struct_phase(N)
    checksum = checksum + run_vector_phase(N)
    checksum = checksum + run_box_phase(BOX_N)
    println(`checksum ${checksum}`)
    println(`drops ${drops}`)
    println(`drop_sum ${drop_sum}`)
    println(`timing struct_ns ${elapsed_struct_ns}`)
    println(`timing vector_ns ${elapsed_vector_ns}`)
    println(`timing box_ns ${elapsed_box_ns}`)
    return 0
}

public func main() : int {
    return run_workload()
}

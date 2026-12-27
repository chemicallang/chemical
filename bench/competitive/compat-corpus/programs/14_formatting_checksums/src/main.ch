using namespace std;

func checksum(data : &[u8]) : u64 {
    var h : u64 = 14695981039346656037u64
    for(var i = 0u; i < data.size(); i++) {
        h = h ^ (data[i] as u64)
        h = h * 1099511628211u64
    }
    return h
}

public func main() : int {
    var b = true
    var f = false
    var i : int = -42
    var u : u64 = 18446744073709551615u64
    var c : char = 'Q'
    var v : u64 = 255u64
    var pi = 3.5
    var third = 1.0 / 3.0
    var bytes : [8]u8 = [67u8, 72u8, 69u8, 77u8, 73u8, 67u8, 65u8, 76u8]
    var h = checksum(bytes)
    println(`scalars ${b} ${f} ${i} ${u} ${c}`)
    println(`bases ${v:x} ${v:X} ${v:#x} ${v:b} ${v:o} ${v:d}`)
    println(`widths [${i:6}] [${i:<6}] [${i:>6}] [${i:^6}] [${i:*>6}] [${i:06}]`)
    println(`floats ${pi} ${third:.2f} ${third:.3e} ${third:g}`)
    println(`checksum ${h}`)
    return 0
}

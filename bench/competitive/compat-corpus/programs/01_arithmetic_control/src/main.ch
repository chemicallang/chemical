using namespace std;

func checksum(n : int) : int {
    var acc : int = 7
    var i = 0
    while(i < n) {
        var v = (i * 3 + 5) % 17
        switch(v % 4) {
            0 => { acc = acc + v }
            1 => { acc = acc - 1 }
            2 => { acc = acc * 2 }
            default => { acc = acc + 3 }
        }
        i++
    }
    return acc
}

func control_mix(n : int) : int {
    var sum = 0
    for(var i = 0; i < n; i++) {
        if(i == 3) { continue }
        if(i == 9) { break }
        sum = sum + i * i
    }
    var j = 0
    do {
        j = j + 1
    } while(j < 4)
    var k = 0
    var x = 0
    while(k < 5) {
        x = if((k % 2) == 0) x + k else x - k
        k = k + 1
    }
    return sum * 100 + j * 10 + (x + 20)
}

public func main() : int {
    var a : i32 = -123456
    var b : i64 = 9000000000i64
    var u : u64 = 18446744073709551615u64
    var ch : char = 'Z'
    var flag = true
    var c = checksum(24)
    var m = control_mix(14)
    if(m != 19562) { return 1 }
    if(a != -123456) { return 2 }
    if(b != 9000000000i64) { return 3 }
    if(c == 0) { return 4 }
    println(`control=${m} checksum=${c} i32=${a} i64=${b} u64=${u} char=${ch} bool=${flag}`)
    return 0
}

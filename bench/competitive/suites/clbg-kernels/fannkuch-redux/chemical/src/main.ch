// fannkuch-redux — strict 1:1 safe Chemical port of the classic CLBG kernel.
// 0 unsafe tokens in benchmark source. Fixed-size stack arrays replace the C
// reference's malloc(n * sizeof(int)) for the CLBG workload n <= 12.

public func main() : int {
    var n = 10
    var args = environment::args()
    if(args is std::Result.Ok) {
        var Ok(argv) = args else return 2
        var opt = argv.get(1u)
        if(opt is std::Option.Some) {
            var Some(a) = opt else return 3
            var parsed = a.to_view().to_int()
            if(parsed is std::Result.Ok) {
                var Ok(v) = parsed else return 4
                if(v > 0 && v <= 32) { n = v }
            }
        }
    }
    var perm : [32]int
    var perm1 : [32]int
    var count : [32]int
    var i = 0
    while(i < n) {
        perm1[i] = i
        i = i + 1
    }
    var maxflips = 0
    var checksum = 0
    var r = n
    var perm_count = 0
    var running = true
    while(running) {
        while(r != 1) {
            count[r - 1] = r
            r = r - 1
        }
        i = 0
        while(i < n) {
            perm[i] = perm1[i]
            i = i + 1
        }
        var flips = 0
        var k = perm[0]
        while(k != 0) {
            var k2 = (k + 1) >> 1
            var a = 0
            while(a < k2) {
                var t = perm[a]
                perm[a] = perm[k - a]
                perm[k - a] = t
                a = a + 1
            }
            flips = flips + 1
            k = perm[0]
        }
        if(flips > maxflips) { maxflips = flips }
        if((perm_count & 1) == 1) {
            checksum = checksum - flips
        } else {
            checksum = checksum + flips
        }
        perm_count = perm_count + 1
        var next = true
        while(next) {
            if(r == n) {
                println(`${checksum}`)
                println(`Pfannkuchen(${n}) = ${maxflips}`)
                return 0
            }
            var perm0 = perm1[0]
            var q = 0
            while(q < r) {
                perm1[q] = perm1[q + 1]
                q = q + 1
            }
            perm1[r] = perm0
            count[r] = count[r] - 1
            if(count[r] > 0) {
                next = false
            } else {
                r = r + 1
            }
        }
    }
    return 0
}

// mandelbrot — strict 1:1 safe Chemical port of the CLBG kernel.
// 0 unsafe tokens in benchmark source. PBM bytes are written through safe
// write_stdout on a per-row std::string (no C stdio pointer calls).
// FMA policy: C compiled with -ffp-contract=off; Chemical LLVM is generic
// (no FMA), so both evaluate separately-rounded IEEE-754 operations.

using std::string;

public func main() : int {
    var N = 4000
    var args = environment::args()
    if(args is std::Result.Ok) {
        var Ok(argv) = args else return 2
        var opt = argv.get(1u)
        if(opt is std::Option.Some) {
            var Some(a) = opt else return 3
            var parsed = a.to_view().to_int()
            if(parsed is std::Result.Ok) {
                var Ok(v) = parsed else return 4
                if(v > 0) { N = v }
            }
        }
    }
    println(`P4\n${N} ${N}`)
    var y = 0
    while(y < N) {
        var row = string()
        var x = 0
        while(x < N) {
            var bits = 0
            var i = 0
            while(i < 8) {
                var cr = 2.0 * ((x + i) as double) / (N as double) - 1.5
                var ci = 2.0 * (y as double) / (N as double) - 1.0
                var zr = 0.0
                var zi = 0.0
                var k = 0
                while(k < 50 && zr * zr + zi * zi <= 4.0) {
                    var tr = zr * zr - zi * zi + cr
                    var ti = 2.0 * zr * zi + ci
                    zr = tr
                    zi = ti
                    k = k + 1
                }
                if(zr * zr + zi * zi > 4.0) {
                    bits = bits | (1 << (7 - i))
                }
                i = i + 1
            }
            row.append(bits as char)
            x = x + 8
        }
        var _ = write_stdout(&row)
        y = y + 1
    }
    return 0
}

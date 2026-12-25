// spectral-norm — strict 1:1 safe Chemical port of the CLBG kernel.
// 0 unsafe tokens in benchmark source.
// Adaptation: Chemical std exposes sqrt/fabs only as @extern (unsafe-call), so
// the final sqrt uses a safe Newton-Raphson implementation; storage uses safe
// std::vector because the kernel's VLA is runtime-sized.
// FMA policy: Chemical LLVM target is generic (no FMA); C built with
// -ffp-contract=off.

using std::vector;

func safe_sqrt(x : double) : double {
    if(x <= 0.0) { return 0.0 }
    var y = x
    var scale = 1.0
    while(y > 16.0) {
        y = y * 0.0625
        scale = scale * 4.0
    }
    while(y < 0.0625) {
        y = y * 16.0
        scale = scale * 0.25
    }
    var g = 0.5 * (1.0 + y)
    var i = 0
    while(i < 6) {
        g = 0.5 * (g + y / g)
        i = i + 1
    }
    return g * scale
}

func eval_A(i : int, j : int) : double {
    return 1.0 / (((i + j) * (i + j + 1) / 2 + i + 1) as double)
}

func eval_A_times_u(N : int, u : &vector<double>, Au : &mut vector<double>) {
    var i = 0
    while(i < N) {
        var sum = 0.0
        var j = 0
        while(j < N) {
            sum += eval_A(i, j) * u.at(j as size_t)
            j = j + 1
        }
        Au.set(i as size_t, sum)
        i = i + 1
    }
}

func eval_At_times_u(N : int, u : &vector<double>, Au : &mut vector<double>) {
    var i = 0
    while(i < N) {
        var sum = 0.0
        var j = 0
        while(j < N) {
            sum += eval_A(j, i) * u.at(j as size_t)
            j = j + 1
        }
        Au.set(i as size_t, sum)
        i = i + 1
    }
}

func eval_AtA_times_u(N : int, u : &vector<double>, AtAu : &mut vector<double>) {
    var v = vector<double>()
    v.resize(N as size_t)
    eval_A_times_u(N, u, &mut v)
    eval_At_times_u(N, &v, AtAu)
}

public func main() : int {
    var N = 2500
    var args = environment::args()
    if(args is std::Result.Ok) {
        var Ok(argv) = args else return 2
        var opt = argv.get(1u)
        if(opt is std::Option.Some) {
            var Some(a) = opt else return 3
            var parsed = a.to_view().to_int()
            if(parsed is std::Result.Ok) {
                var Ok(vv) = parsed else return 4
                if(vv > 0) { N = vv }
            }
        }
    }
    var u = vector<double>()
    var v = vector<double>()
    u.resize(N as size_t)
    v.resize(N as size_t)
    var i = 0
    while(i < N) {
        u.set(i as size_t, 1.0)
        i = i + 1
    }
    var k = 0
    while(k < 10) {
        eval_AtA_times_u(N, &u, &mut v)
        eval_AtA_times_u(N, &v, &mut u)
        k = k + 1
    }
    var vBv = 0.0
    var vv = 0.0
    i = 0
    while(i < N) {
        vBv += u.at(i as size_t) * v.at(i as size_t)
        vv += v.at(i as size_t) * v.at(i as size_t)
        i = i + 1
    }
    println(`${safe_sqrt(vBv / vv):.9f}`)
    return 0
}

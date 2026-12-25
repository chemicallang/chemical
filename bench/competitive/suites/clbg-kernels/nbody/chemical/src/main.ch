// nbody — strict 1:1 safe Chemical port of the CLBG kernel.
// 0 unsafe tokens in benchmark source. Safe Newton-Raphson sqrt because
// Chemical std's cstd::sqrt is an @extern function (requires unsafe at call).
// FMA policy: Chemical LLVM target is generic (no FMA); C built with
// -ffp-contract=off for matching separately-rounded IEEE-754 results.

comptime const PI : double = 3.141592653589793
comptime const SOLAR_MASS : double = 4.0 * PI * PI
comptime const DAYS_PER_YEAR : double = 365.24

struct Body {
    var x : double
    var y : double
    var z : double
    var vx : double
    var vy : double
    var vz : double
    var mass : double
}

// Wrapper avoids a compiler bug with direct `&[N]T`/`&mut [N]T` parameters
// (fixed-array reference parameters read/write garbage in v0.6.10).
struct System {
    var bodies : [5]Body
}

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

func advance(sys : &mut System, nbodies : int, dt : double) {
    var i = 0
    while(i < nbodies) {
        var j = i + 1
        while(j < nbodies) {
            var dx = sys.bodies[i].x - sys.bodies[j].x
            var dy = sys.bodies[i].y - sys.bodies[j].y
            var dz = sys.bodies[i].z - sys.bodies[j].z
            var d2 = dx * dx + dy * dy + dz * dz
            var distance = safe_sqrt(d2)
            var mag = dt / (d2 * distance)
            sys.bodies[i].vx -= dx * sys.bodies[j].mass * mag
            sys.bodies[i].vy -= dy * sys.bodies[j].mass * mag
            sys.bodies[i].vz -= dz * sys.bodies[j].mass * mag
            sys.bodies[j].vx += dx * sys.bodies[i].mass * mag
            sys.bodies[j].vy += dy * sys.bodies[i].mass * mag
            sys.bodies[j].vz += dz * sys.bodies[i].mass * mag
            j = j + 1
        }
        i = i + 1
    }
    i = 0
    while(i < nbodies) {
        sys.bodies[i].x += dt * sys.bodies[i].vx
        sys.bodies[i].y += dt * sys.bodies[i].vy
        sys.bodies[i].z += dt * sys.bodies[i].vz
        i = i + 1
    }
}

func energy(sys : &System, nbodies : int) : double {
    var e = 0.0
    var i = 0
    while(i < nbodies) {
        e += 0.5 * sys.bodies[i].mass * (sys.bodies[i].vx * sys.bodies[i].vx + sys.bodies[i].vy * sys.bodies[i].vy + sys.bodies[i].vz * sys.bodies[i].vz)
        var j = i + 1
        while(j < nbodies) {
            var dx = sys.bodies[i].x - sys.bodies[j].x
            var dy = sys.bodies[i].y - sys.bodies[j].y
            var dz = sys.bodies[i].z - sys.bodies[j].z
            e -= (sys.bodies[i].mass * sys.bodies[j].mass) / safe_sqrt(dx * dx + dy * dy + dz * dz)
            j = j + 1
        }
        i = i + 1
    }
    return e
}

func offset_momentum(sys : &mut System, nbodies : int) {
    var px = 0.0
    var py = 0.0
    var pz = 0.0
    var i = 0
    while(i < nbodies) {
        px += sys.bodies[i].vx * sys.bodies[i].mass
        py += sys.bodies[i].vy * sys.bodies[i].mass
        pz += sys.bodies[i].vz * sys.bodies[i].mass
        i = i + 1
    }
    sys.bodies[0].vx = -px / SOLAR_MASS
    sys.bodies[0].vy = -py / SOLAR_MASS
    sys.bodies[0].vz = -pz / SOLAR_MASS
}

public func main() : int {
    var N = 5000000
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
    var sys = System { bodies : [
        Body { x : 0.0, y : 0.0, z : 0.0, vx : 0.0, vy : 0.0, vz : 0.0, mass : SOLAR_MASS },
        Body {
            x : 4.8414314424647209,
            y : -1.16032004402742839,
            z : -0.103622044471123109,
            vx : 0.00166007664274403694 * DAYS_PER_YEAR,
            vy : 0.00769901118419740425 * DAYS_PER_YEAR,
            vz : -0.0000690460016972063023 * DAYS_PER_YEAR,
            mass : 0.000954791938424326609 * SOLAR_MASS
        },
        Body {
            x : 8.34336671824457987,
            y : 4.12479856412430479,
            z : -0.403523417114321381,
            vx : -0.00276742510726862411 * DAYS_PER_YEAR,
            vy : 0.00499852801234917238 * DAYS_PER_YEAR,
            vz : 0.0000230417297573763929 * DAYS_PER_YEAR,
            mass : 0.000285885980666130812 * SOLAR_MASS
        },
        Body {
            x : 12.894369562139131,
            y : -15.1111514016986312,
            z : -0.223307578892655734,
            vx : 0.00296460137564761618 * DAYS_PER_YEAR,
            vy : 0.0023784717395948095 * DAYS_PER_YEAR,
            vz : -0.0000296589568540237556 * DAYS_PER_YEAR,
            mass : 0.0000436624404335156298 * SOLAR_MASS
        },
        Body {
            x : 15.3796971148509165,
            y : -25.9193146099879641,
            z : 0.179258772950371181,
            vx : 0.00268067772490389322 * DAYS_PER_YEAR,
            vy : 0.00162824170038242295 * DAYS_PER_YEAR,
            vz : -0.000095159225451971587 * DAYS_PER_YEAR,
            mass : 0.0000515138902046611451 * SOLAR_MASS
        }
    ] }
    offset_momentum(&mut sys, 5)
    var i = 0
    while(i < N) {
        advance(&mut sys, 5, 0.01)
        i = i + 1
    }
    println(`${energy(&sys, 5):.9f}`)
    return 0
}

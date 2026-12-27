// Goose workload `particles`: fixed-point particle field integration with wrap.
using namespace std;
using std::string;

struct Particle {
    var x : u32
    var y : u32
    var vx : u32
    var vy : u32
}
impl Copy for Particle {}

public func main() : int {
    var args = environment::args()
    if(args is Result.Err) { return 2 }
    var Ok(argv) = args else return 2
    if(argv.size() < 2u) { return 2 }
    var Some(inarg) = argv.get(1u) else return 2
    var inpath = path::PathBuf.from(inarg.to_view())
    var rd = fs::read(&inpath.as_path())
    if(rd is Result.Err) { return 3 }
    var Ok(data) = rd else return 3
    if(data.size() < 4u) { return 5 }
    var n = read_u32_le(&data, 0u)
    if(data.size() < 4u + (n as size_t) * 16u) { return 5 }
    var parts = vector<Particle>()
    var i : u32 = 0u32
    while(i < n) {
        var p : size_t = 4u + (i as size_t) * 16u
        parts.push(Particle {
            x : read_u32_le(&data, p) & 4095u32,
            y : read_u32_le(&data, p + 4u) & 4095u32,
            vx : read_u32_le(&data, p + 8u) & 63u32,
            vy : read_u32_le(&data, p + 12u) & 63u32,
        })
        i = i + 1u32
    }
    var steps : u32 = 40u32
    var step : u32 = 0u32
    while(step < steps) {
        var j : size_t = 0u
        while(j < parts.size()) {
            var p = parts.at(j)
            var x = p.x
            var y = p.y
            var vx = p.vx
            var vy = p.vy
            var ax = (((y * 7u32) >> 12u32) + ((x * 3u32) >> 12u32) + 1u32) & 7u32
            var ay = (((x * 5u32) >> 12u32) + ((y * 11u32) >> 12u32) + 1u32) & 7u32
            vx = (vx + ax) & 63u32
            vy = (vy + ay) & 63u32
            x = (x + (vx >> 2u32) + 1u32) & 4095u32
            y = (y + (vy >> 2u32) + 1u32) & 4095u32
            parts.set(j, Particle { x : x, y : y, vx : vx, vy : vy })
            j = j + 1u
        }
        step = step + 1u32
    }
    var sum_x : u64 = 0u64
    var sum_y : u64 = 0u64
    var h : u64 = FNV_OFFSET
    var k : size_t = 0u
    while(k < parts.size()) {
        var p = parts.at(k)
        sum_x = sum_x + (p.x as u64)
        sum_y = sum_y + (p.y as u64)
        h = fnv_u32(h, p.x)
        h = fnv_u32(h, p.y)
        h = fnv_u32(h, p.vx)
        h = fnv_u32(h, p.vy)
        k = k + 1u
    }
    var out = string()
    out.append_view("particles count=")
    append_u64(&mut out, parts.size() as u64)
    out.append_view(" steps=")
    append_u64(&mut out, steps as u64)
    out.append_view(" sum_x=")
    append_u64(&mut out, sum_x)
    out.append_view(" sum_y=")
    append_u64(&mut out, sum_y)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

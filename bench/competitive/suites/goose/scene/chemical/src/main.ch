// Goose workload `scene`: 2D fixed-point scene graph world transform pass.
using namespace std;
using std::string;

struct Transform {
    var a : i64
    var b : i64
    var c : i64
    var d : i64
    var tx : i64
    var ty : i64
}
impl Copy for Transform {}

func fmul(x : i64, y : i64) : i64 {
    return (x * y) >> 12i64
}

func compose(p : &Transform, l : &Transform) : Transform {
    return Transform {
        a : fmul(p.a, l.a) + fmul(p.b, l.c),
        b : fmul(p.a, l.b) + fmul(p.b, l.d),
        c : fmul(p.c, l.a) + fmul(p.d, l.c),
        d : fmul(p.c, l.b) + fmul(p.d, l.d),
        tx : fmul(p.a, l.tx) + fmul(p.b, l.ty) + p.tx,
        ty : fmul(p.c, l.tx) + fmul(p.d, l.ty) + p.ty,
    }
}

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
    if(data.size() < 4u + (n as size_t) * 32u) { return 5 }
    var world = vector<Transform>()
    var roots : u64 = 0u64
    var i : u32 = 0u32
    while(i < n) {
        var p : size_t = 4u + (i as size_t) * 32u
        var parent = read_i32_le(&data, p)
        var local = Transform {
            a : read_i32_le(&data, p + 8u) as i64,
            b : read_i32_le(&data, p + 12u) as i64,
            c : read_i32_le(&data, p + 16u) as i64,
            d : read_i32_le(&data, p + 20u) as i64,
            tx : read_i32_le(&data, p + 24u) as i64,
            ty : read_i32_le(&data, p + 28u) as i64,
        }
        if(parent < 0i32) {
            world.push(local)
            roots = roots + 1u64
        } else {
            var pw = world.at(parent as size_t)
            var w = compose(&pw, &local)
            world.push(w)
        }
        i = i + 1u32
    }
    var sum_tx : i64 = 0i64
    var sum_ty : i64 = 0i64
    var max_tx : i64 = 0i64
    var max_ty : i64 = 0i64
    var h : u64 = FNV_OFFSET
    var j : size_t = 0u
    while(j < world.size()) {
        var w = world.at(j)
        sum_tx = sum_tx + w.tx
        sum_ty = sum_ty + w.ty
        if(w.tx > max_tx) { max_tx = w.tx }
        if(w.ty > max_ty) { max_ty = w.ty }
        h = fnv_i64(h, w.a)
        h = fnv_i64(h, w.b)
        h = fnv_i64(h, w.c)
        h = fnv_i64(h, w.d)
        h = fnv_i64(h, w.tx)
        h = fnv_i64(h, w.ty)
        j = j + 1u
    }
    var out = string()
    out.append_view("scene nodes=")
    append_u64(&mut out, world.size() as u64)
    out.append_view(" roots=")
    append_u64(&mut out, roots)
    out.append_view(" sum_tx=")
    append_i64(&mut out, sum_tx)
    out.append_view(" sum_ty=")
    append_i64(&mut out, sum_ty)
    out.append_view(" max_tx=")
    append_i64(&mut out, max_tx)
    out.append_view(" max_ty=")
    append_i64(&mut out, max_ty)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

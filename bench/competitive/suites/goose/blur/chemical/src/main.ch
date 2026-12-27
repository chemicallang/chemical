// Goose workload `blur`: two-pass integer box blur over a grayscale PGM-like image.
using namespace std;
using std::string;

func blur_clamp(v : i64, limit : i64) : i64 {
    if(v < 0i64) { return 0i64 }
    if(v >= limit) { return limit - 1i64 }
    return v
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
    if(data.size() < 8u) { return 5 }
    var width = read_u32_le(&data, 0u)
    var height = read_u32_le(&data, 4u)
    if(width == 0u32 || height == 0u32) { return 5 }
    var npix = (width as size_t) * (height as size_t)
    if(data.size() < 8u + npix) { return 5 }
    var radius : i64 = 3i64
    var ksize : i64 = 7i64
    var wi = width as i64
    var hi = height as i64
    var tmp = vector<u8>()
    var y : i64 = 0i64
    while(y < hi) {
        var x : i64 = 0i64
        while(x < wi) {
            var sum : i64 = 0i64
            var k : i64 = -radius
            while(k <= radius) {
                var sx = blur_clamp(x + k, wi)
                sum = sum + (data.at(8u + ((y * wi + sx) as size_t)) as i64)
                k = k + 1i64
            }
            tmp.push((sum / ksize) as u8)
            x = x + 1i64
        }
        y = y + 1i64
    }
    var total : u64 = 0u64
    var minv : i64 = 256i64
    var maxv : i64 = -1i64
    var h : u64 = FNV_OFFSET
    y = 0i64
    while(y < hi) {
        var x2 : i64 = 0i64
        while(x2 < wi) {
            var sum2 : i64 = 0i64
            var k2 : i64 = -radius
            while(k2 <= radius) {
                var sy = blur_clamp(y + k2, hi)
                sum2 = sum2 + (tmp.at((sy * wi + x2) as size_t) as i64)
                k2 = k2 + 1i64
            }
            var outb = (sum2 / ksize) as i64
            var ub = outb as u8
            total = total + (outb as u64)
            if(outb < minv) { minv = outb }
            if(outb > maxv) { maxv = outb }
            h = fnv_byte(h, ub)
            x2 = x2 + 1i64
        }
        y = y + 1i64
    }
    var out = string()
    out.append_view("blur width=")
    append_u64(&mut out, width as u64)
    out.append_view(" height=")
    append_u64(&mut out, height as u64)
    out.append_view(" radius=")
    append_u64(&mut out, radius as u64)
    out.append_view(" sum=")
    append_u64(&mut out, total)
    out.append_view(" min=")
    append_i64(&mut out, minv)
    out.append_view(" max=")
    append_i64(&mut out, maxv)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

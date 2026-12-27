// Goose workload `records`: parse fixed 32-byte records into structs and aggregate.
using namespace std;
using std::string;

struct Record {
    var id : u32
    var x : i32
    var y : i32
    var z : i32
    var kind : u32
    var flags : u32
    var payload : u32
    var seq : u32
}
impl Copy for Record {}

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
    var recs = vector<Record>()
    var p : size_t = 4u
    var idx : u32 = 0u32
    while(idx < n && p + 32u <= data.size()) {
        var r = Record {
            id : read_u32_le(&data, p),
            x : read_i32_le(&data, p + 4u),
            y : read_i32_le(&data, p + 8u),
            z : read_i32_le(&data, p + 12u),
            kind : read_u32_le(&data, p + 16u),
            flags : read_u32_le(&data, p + 20u),
            payload : read_u32_le(&data, p + 24u),
            seq : read_u32_le(&data, p + 28u),
        }
        recs.push(r)
        p = p + 32u
        idx = idx + 1u32
    }
    var sum_id : u64 = 0u64
    var sum_x : i64 = 0i64
    var sum_y : i64 = 0i64
    var sum_z : i64 = 0i64
    var xor_payload : u64 = 0u64
    var xsum : u64 = 0u64
    var h : u64 = FNV_OFFSET
    var j : size_t = 0u
    while(j < recs.size()) {
        var r = recs.at(j)
        sum_id = sum_id + (r.id as u64)
        sum_x = sum_x + (r.x as i64)
        sum_y = sum_y + (r.y as i64)
        sum_z = sum_z + (r.z as i64)
        xor_payload = xor_payload ^ (r.payload as u64)
        xsum = xsum ^ (r.seq as u64)
        h = fnv_u32(h, r.id)
        h = fnv_u32(h, r.x as u32)
        h = fnv_u32(h, r.y as u32)
        h = fnv_u32(h, r.z as u32)
        h = fnv_u32(h, r.kind)
        h = fnv_u32(h, r.flags)
        h = fnv_u32(h, r.payload)
        h = fnv_u32(h, r.seq)
        j = j + 1u
    }
    var out = string()
    out.append_view("records count=")
    append_u64(&mut out, recs.size() as u64)
    out.append_view(" sum_id=")
    append_u64(&mut out, sum_id)
    out.append_view(" sum_x=")
    append_i64(&mut out, sum_x)
    out.append_view(" sum_y=")
    append_i64(&mut out, sum_y)
    out.append_view(" sum_z=")
    append_i64(&mut out, sum_z)
    out.append_view(" xor_payload=")
    append_hex16(&mut out, xor_payload)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}

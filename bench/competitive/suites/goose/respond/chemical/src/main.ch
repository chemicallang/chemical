// Goose workload `respond`: stream HTTP/1.1 response framing from request records.
using namespace std;
using std::string;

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
    var resp = string()
    var total_bytes : u64 = 0u64
    var body_bytes : u64 = 0u64
    var valid : u64 = 0u64
    var dh : u64 = FNV_OFFSET
    var i : u32 = 0u32
    while(i < n) {
        var p : size_t = 4u + (i as size_t) * 16u
        var id = read_u32_le(&data, p)
        var path_code = read_u32_le(&data, p + 4u)
        var body_len = read_u32_le(&data, p + 8u) & 63u32
        var flags = read_u32_le(&data, p + 12u)
        resp.clear()
        resp.append_view("HTTP/1.1 200 OK\r\nContent-Length: ")
        append_u64(&mut resp, body_len as u64)
        resp.append_view("\r\nX-Id: ")
        append_u64(&mut resp, id as u64)
        resp.append_view("\r\nX-Path: /api/v1/")
        append_u64(&mut resp, path_code as u64)
        resp.append_view("\r\nX-Flags: ")
        append_u64(&mut resp, flags as u64)
        resp.append_view("\r\n\r\n")
        var j : u32 = 0u32
        while(j < body_len) {
            var b = ((((j * 31u32) + id + path_code) & 63u32) + 32u32) as char
            resp.append(b)
            j = j + 1u32
        }
        var sz = resp.size()
        total_bytes = total_bytes + (sz as u64)
        body_bytes = body_bytes + (body_len as u64)
        var q : size_t = 0u
        while(q < sz) {
            dh = fnv_byte(dh, resp.at(q) as u8)
            q = q + 1u
        }
        var hdr_end : size_t = 0u
        var found = false
        var idx : size_t = 0u
        while(idx + 4u <= sz) {
            if(resp.at(idx) == '\r' && resp.at(idx + 1u) == '\n' && resp.at(idx + 2u) == '\r' && resp.at(idx + 3u) == '\n') {
                hdr_end = idx
                found = true
                break
            }
            idx = idx + 1u
        }
        if(found) {
            var actual_body = sz - (hdr_end + 4u)
            if(actual_body == body_len as size_t) { valid = valid + 1u64 }
        }
        i = i + 1u32
    }
    var out = string()
    out.append_view("respond responses=")
    append_u64(&mut out, n as u64)
    out.append_view(" total_bytes=")
    append_u64(&mut out, total_bytes)
    out.append_view(" body_bytes=")
    append_u64(&mut out, body_bytes)
    out.append_view(" valid=")
    append_u64(&mut out, valid)
    out.append_view(" fnv=")
    append_hex16(&mut out, dh)
    out.append('\n')
    return emit_output(&out)
}

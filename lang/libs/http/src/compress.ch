// ===== Content-Encoding negotiation =====
//
// The artifact sink negotiates its own gzip variants at build time. A rendered
// response has no frozen variant, so this asks the same question of the request's
// `Accept-Encoding`: may the server compress, and is gzip the form to use?
public namespace http {

using std::string_view;

// True when `header[start..end]` is exactly `lit`, ASCII case-insensitively
// (encoding tokens are case-insensitive: `GZIP` is `gzip`).
func accept_token_is(header : string_view, start : size_t, end : size_t, lit : string_view) : bool {
    if(end < start) { return false }
    if(end - start != lit.size()) { return false }
    var i : size_t = 0
    while(i < lit.size()) {
        var c = header.at(start + i)
        if(c >= 'A' && c <= 'Z') { c = (c as int + 32) as char }
        if(c != lit.at(i)) { return false }
        i = i + 1
    }
    return true
}

// True when the `q` parameter among the `;`-separated parameters in
// `header[start..end]` is zero (`q=0`, `q=0.0`). The `q` may sit anywhere
// (`gzip; foo=bar; q=0`); other parameters' `=` signs are not it. A missing
// `q` is not zero: it means 1.
func accept_q_is_zero(header : string_view, start : size_t, end : size_t) : bool {
    var seg = start
    while(seg < end) {
        var seg_end = seg
        while(seg_end < end && header.at(seg_end) != ';') { seg_end = seg_end + 1 }
        var s = seg
        while(s < seg_end && header.at(s) == ' ') { s = s + 1 }
        var e = seg_end
        while(e > s && header.at(e - 1) == ' ') { e = e - 1 }
        if(e > s && (header.at(s) == 'q' || header.at(s) == 'Q')) {
            var k = s + 1
            while(k < e && header.at(k) == ' ') { k = k + 1 }
            if(k < e && header.at(k) == '=') {
                k = k + 1
                while(k < e && header.at(k) == ' ') { k = k + 1 }
                var saw_digit = false
                var non_zero = false
                var valid = true
                while(k < e) {
                    var c = header.at(k)
                    if(c == '.') {
                        k = k + 1
                        continue
                    }
                    if(c < '0' || c > '9') { valid = false; break }
                    saw_digit = true
                    if(c != '0') { non_zero = true }
                    k = k + 1
                }
                if(valid && saw_digit) { return !non_zero }
                return false
            }
        }
        seg = seg_end + 1
    }
    return false
}

/// Whether an `Accept-Encoding` header accepts gzip: it names `gzip` with a
/// non-zero quality, or names `*` with a non-zero quality and does not exclude
/// gzip. `gzip;q=0` is an explicit refusal, which outranks a `*` wildcard.
public func accepts_gzip(header : string_view) : bool {
    if(header.size() == 0) { return false }
    var i : size_t = 0
    var wildcard_ok = false
    var gzip_seen = false
    while(i < header.size()) {
        // One comma-separated token, trimmed of surrounding spaces.
        var start = i
        while(i < header.size() && header.at(i) != ',') { i = i + 1 }
        var end = i
        while(start < end && header.at(start) == ' ') { start = start + 1 }
        while(end > start && header.at(end - 1) == ' ') { end = end - 1 }
        // `name` runs to the first `;`, the parameters follow it.
        var name_end = start
        while(name_end < end && header.at(name_end) != ';') { name_end = name_end + 1 }
        var params_start = name_end
        if(params_start < end && header.at(params_start) == ';') { params_start = params_start + 1 }
        var q_is_zero = accept_q_is_zero(header, params_start, end)
        if(accept_token_is(header, start, name_end, string_view("gzip"))) {
            gzip_seen = true
            if(!q_is_zero) { return true }
        } else if(accept_token_is(header, start, name_end, string_view("*"))) {
            if(!q_is_zero) { wildcard_ok = true }
        }
        i = i + 1
    }
    if(gzip_seen) { return false }
    return wildcard_ok
}

} // namespace http

// ===== Byte ranges (`Range: bytes=…`) =====
//
// A resumable download, a video seek and a browser's partial fetch all send
// `Range: bytes=<first>-<last>`. Without support the server answers 200 with the
// whole body: a seek re-downloads the file from byte 0 and an interrupted download
// cannot resume. That is a production gap, not a nicety.
//
// Scope, stated so it cannot surprise anyone:
//
//   * `bytes` units only, and a **single** range. The multi-range form needs
//     `multipart/byteranges`, which nothing in this stack emits; a request for two
//     ranges gets the whole representation (200), which RFC 9110 permits for a
//     server that does not support it.
//   * every body kind: an in-memory body (`Text`, `Bytes`, `View`) is sliced (a
//     `View` without a copy, an owned body by copying), and a `File` body is
//     served by seeking the handle and streaming the slice — no read into memory.
//   * `If-Range` is honoured when it is an `ETag`: a client holding a stale ETag
//     gets the whole current representation instead of a slice of a different one.
public namespace http {

using std::Option;
using std::Result;
using std::string;
using std::string_view;

/// What a response should do about the request's `Range` header.
public variant RangeDecision {
    /// No range was asked for (or it cannot be honoured): answer the whole body.
    /// `Accept-Ranges: bytes` is still advertised when the body is in memory.
    None()
    /// Bytes `first .. last` (both inclusive) of the representation.
    Slice(first : usize, last : usize)
    /// A syntactically valid range that the representation cannot satisfy: `416`.
    Unsatisfiable()

    public func is_slice(&self) : bool {
        switch(self) {
            Slice(_) => { return true }
            default => { return false }
        }
    }
}

func range_digits(view : string_view, from : usize, to : usize, out : *mut usize) : bool {
    if(from >= to) { return false }
    var i = from
    var value : usize = 0
    while(i < to) {
        var c = view.at(i)
        if(c < '0' || c > '9') { return false }
        value = value * 10u + (c as usize - 48u)
        i = i + 1u
    }
    unsafe { *out = value }
    return true
}

/// Resolve a `Range` header value against `length` bytes of representation.
///
/// Handles `first-last`, `first-` and `-suffix`, ignores any other unit, and
/// reports `Unsatisfiable` for a range that starts past the end (RFC 9110 §14.1.2:
/// that is a `416`, not a `200`). A `last` past the end is clamped.
func range_trim(value : string_view) : string_view {
    var first : usize = 0u
    var last = value.size()
    while(first < last) {
        var c = value.at(first)
        if(c != ' ' && c != '\t') { break }
        first = first + 1u
    }
    while(last > first) {
        var c = value.at(last - 1u)
        if(c != ' ' && c != '\t') { break }
        last = last - 1u
    }
    return value.subview(first, last)
}

func range_unit_is_bytes(unit : string_view) : bool {
    // Range units are tokens and therefore case-insensitive (`BYTES=0-9`).
    var want = string_view("bytes")
    if(unit.size() != want.size()) { return false }
    var i : usize = 0u
    while(i < unit.size()) {
        var c = unit.at(i)
        if(c >= 'A' && c <= 'Z') { c = (c as int + 32) as char }
        if(c != want.at(i)) { return false }
        i = i + 1u
    }
    return true
}

public func parse_byte_range(value : string_view, length : usize) : RangeDecision {
    var eq : usize = 0u
    var found_eq = false
    var scan_eq : usize = 0u
    while(scan_eq < value.size()) {
        if(value.at(scan_eq) == '=') {
            eq = scan_eq
            found_eq = true
            break
        }
        scan_eq = scan_eq + 1u
    }
    if(!found_eq) { return RangeDecision.None() }
    var unit = range_trim(value.subview(0u, eq))
    if(!range_unit_is_bytes(unit)) {
        return RangeDecision.None()
    }
    // Optional whitespace after `=` (and around the `-`) is not significant.
    var spec = range_trim(value.subview(eq + 1u, value.size()))
    if(spec.empty()) { return RangeDecision.None() }
    // A comma means multiple ranges; serve the whole representation instead.
    var comma = spec.find(std::string_view(","))
    if(comma is Option.Some) { return RangeDecision.None() }
    var dash_at : usize = 0
    var found_dash = false
    var scan : usize = 0
    while(scan < spec.size()) {
        if(spec.at(scan) == '-') {
            dash_at = scan
            found_dash = true
            break
        }
        scan = scan + 1u
    }
    if(!found_dash) { return RangeDecision.None() }

    var first : usize = 0
    var last : usize = 0
    var first_part = range_trim(spec.subview(0u, dash_at))
    var has_first = range_digits(first_part, 0u, first_part.size(), &raw mut first)
    var has_last = false
    if(dash_at + 1u <= spec.size()) {
        var last_part = range_trim(spec.subview(dash_at + 1u, spec.size()))
        if(!last_part.empty()) {
            has_last = range_digits(last_part, 0u, last_part.size(), &raw mut last)
        }
        if(!has_last && !last_part.empty()) { return RangeDecision.None() }
    }
    if(!has_first && !has_last) { return RangeDecision.None() }

    if(length == 0u) { return RangeDecision.Unsatisfiable() }

    if(!has_first) {
        // `-N`: the last N bytes. A suffix larger than the body is the whole body.
        if(last == 0u) { return RangeDecision.Unsatisfiable() }
        if(last >= length) { return RangeDecision.Slice(0u, length - 1u) }
        return RangeDecision.Slice(length - last, length - 1u)
    }
    if(first >= length) { return RangeDecision.Unsatisfiable() }
    var end = length - 1u
    if(has_last) {
        if(last < first) { return RangeDecision.None() }
        if(last < end) { end = last }
    }
    return RangeDecision.Slice(first, end)
}

/// True when the body can be served in pieces.
///
/// A `File` body is rangeable without a copy: the writer streams exactly `len`
/// bytes from the handle's current position, so a slice is a seek plus a shorter
/// length. That is what makes a resumed download or a video seek cost one syscall
/// instead of reading the whole file into memory.
func body_is_rangeable(body : &ResponseBody) : bool {
    switch(body) {
        Text(_) => { return true }
        Bytes(_) => { return true }
        View(_) => { return true }
        File(_, _) => { return true }
        default => { return false }
    }
}

/// `body` cut to `first .. last` (inclusive). A `View` is sliced in place — it
/// already borrows bytes that outlive the response — while an owned body is copied,
/// because a view into it would point at storage the response replaces.
func body_slice(body : &ResponseBody, first : usize, last : usize) : ResponseBody {
    if(last < first) { return ResponseBody.Empty() }
    switch(body) {
        Text(t) => {
            var out = string()
            var view = unsafe(t.to_view())
            out.reserve(last + 1u - first)
            out.append_view(&unsafe(view.subview(first, last + 1u)))
            return ResponseBody.Text(out)
        }
        Bytes(d) => {
            var out = std::vector<u8>()
            out.reserve(last + 1u - first)
            var base = unsafe(d.data() as *u8)
            var i = first
            while(i <= last) {
                out.push_back(unsafe(base[i]))
                i = i + 1u
            }
            return ResponseBody.Bytes(out)
        }
        View(v) => {
            return ResponseBody.View(unsafe(v.subview(first, last + 1u)))
        }
        default => { return ResponseBody.Empty() }
    }
}

/// Rewrite `res` for `decision`: `206` + `Content-Range`, `416` + `Content-Range:
/// bytes *​/<len>`, or just advertise `Accept-Ranges: bytes`.
///
/// Called by the server immediately before writing, so a handler never has to think
/// about ranges and an artifact gets them for free.
public func apply_byte_range(res : &mut Response, decision : RangeDecision) {
    if(res.headers.contains("Content-Encoding")) {
        // A range applies to the representation that was sent, and a compressed one
        // has no byte offsets the client knows about. Serve the whole thing.
        return
    }
    if(res.body.is_stream()) {
        // A stream has no length to range over and cannot be rewound or sliced:
        // answering `416` would throw the body away, and advertising ranges
        // would promise something the producer cannot deliver. Leave it whole.
        return
    }
    var rangeable = body_is_rangeable(&res.body)
    switch(decision) {
        None() => {
            if(rangeable && res.status == 200u && !res.headers.contains("Accept-Ranges")) {
                res.set_header_view("Accept-Ranges", "bytes")
            }
            return
        }
        Unsatisfiable() => {
            if(res.status != 200u) { return }
            var length = res.body.size()
            var content_range = string()
            content_range.append_view("bytes */")
            content_range.append_uinteger(length)
            var header = content_range.to_view()
            res.set_header_view("Content-Range", &header)
            res.set_header_view("Accept-Ranges", "bytes")
            res.status = 416u
            res.body = ResponseBody.Empty()
            return
        }
        Slice(first, last) => {
            if(res.status != 200u || !rangeable) { return }
            var length = res.body.size()
            if(res.body is ResponseBody.File) {
                // Seek instead of copy: the head then advertises the slice's length
                // and the writer streams exactly that many bytes.
                var taken = std::replace(&mut res.body, ResponseBody.Empty())
                var File(file, file_len) = taken else unsafe { unreachable }
                var mut_file = file
                var moved = mut_file.seek(std::io::SeekFrom.Start(first as i64))
                if(moved is Result.Err) {
                    // Cannot position the handle: answer the whole representation
                    // rather than a slice starting at the wrong offset.
                    res.body = ResponseBody.File(mut_file, file_len)
                    return
                }
                res.body = ResponseBody.File(mut_file, (last + 1u - first) as u64)
            } else {
                res.body = body_slice(&res.body, first, last)
            }
            var content_range = string()
            content_range.append_view("bytes ")
            content_range.append_uinteger(first as ubigint)
            content_range.append('-')
            content_range.append_uinteger(last as ubigint)
            content_range.append('/')
            content_range.append_uinteger(length)
            var header = content_range.to_view()
            res.set_header_view("Content-Range", &header)
            res.set_header_view("Accept-Ranges", "bytes")
            res.status = 206u
            return
        }
    }
}

/// `decision` for a request: `None` when `If-Range` names a different `ETag` than
/// the response carries (the client's copy is stale, so it needs the whole thing).
public func range_decision_for(range : string_view, if_range : Option<string_view>,
                               etag : Option<string_view>, length : usize) : RangeDecision {
    if(if_range is Option.None) {
        return parse_byte_range(range, length)
    }
    var Some(want) = if_range else unsafe { unreachable }
    if(etag is Option.None) {
        return parse_byte_range(range, length)
    }
    var Some(current) = etag else unsafe { unreachable }
    if(!text_equals(want, current)) { return RangeDecision.None() }
    return parse_byte_range(range, length)
}

} // namespace http

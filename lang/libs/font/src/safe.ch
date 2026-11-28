// Safe font surface: `&[u8]` parsing, `&path::Path` loading, `&str` text
// measurement, `Result` glyph lookups, and owned `Font` values. The legacy raw
// functions in `ttf.ch` remain available; new code should use the methods on
// `Font` or the helpers here (no `*mut Font` or `*char` in the new surface).
public namespace font {

using std::Result;
using std::string;
using std::vector;

// Scaled font metrics. All pixel values are relative to `units_per_em`.
@direct_init
public struct FontMetrics {
    var units_per_em : u16
    var ascent : i32
    var descent : i32
    var line_height : i32
    var line_gap : i32
    var cap_height : i32
    var x_height : i32
    var num_glyphs : u16
}

// ── loading ───────────────────────────────────────────────────────────────

func load_from_path(path : &path::Path) : Result<Font, FontError> {
    var read = fs::read(path)
    if(read is Result.Err) {
        return Result.Err(FontError.FileNotFound())
    }
    var Ok(data) = read else unsafe { unreachable }
    return decode_font(data.data(), data.size())
}

func load_from_path_face(path : &path::Path, face_index : u16) : Result<Font, FontError> {
    var read = fs::read(path)
    if(read is Result.Err) { return Result.Err(FontError.FileNotFound()) }
    var Ok(data) = read else return Result.Err<Font,FontError>(FontError.FileNotFound())
    return decode_font_face(data.data(), data.size(), face_index)
}

func decode_font_face(data : *u8, len : size_t, face_index : u16) : Result<Font, FontError> {
    if(data == null || len < 12u) {
        return Result.Err<Font, FontError>(FontError.InvalidFormat(string("font file too small")))
    }
    var parsed = Font.make()
    unsafe {
        var i : size_t = 0
        while(i < len) {
            parsed.data.push(data[i])
            i += 1
        }
    }
    var offset : size_t = 0u
    var tag = read_u32_be(unsafe(parsed.data.data()), 0u)
    if(tag == 0x74746366u32) { // 'ttcf'
        if(len < 16u) { return Result.Err<Font, FontError>(FontError.InvalidFormat(string("TTC header too small"))) }
        var count = read_u32_be(unsafe(parsed.data.data()), 8u)
        if((face_index as u32) >= count) { return Result.Err<Font, FontError>(FontError.InvalidFormat(string("TTC face index out of range"))) }
        var offset_at = 12u + (face_index as size_t) * 4u
        if(offset_at + 4u > len) { return Result.Err<Font, FontError>(FontError.InvalidFormat(string("TTC face offset out of range"))) }
        offset = read_u32_be(unsafe(parsed.data.data()), offset_at) as size_t
        if(offset + 12u > len) { return Result.Err<Font, FontError>(FontError.InvalidFormat(string("TTC face offset out of range"))) }
        parsed.is_collection = true
        parsed.face_index = face_index
    } else {
        if(face_index != 0u16) { return Result.Err<Font, FontError>(FontError.InvalidFormat(string("face index requires a TTC"))) }
    }
    parsed.face_offset = offset
    var header = parse_font_header(&raw mut parsed)
    if(header is Result.Err) {
        var Err(e) = header else return Result.Err<Font, FontError>(FontError.InvalidFormat(string("font header corrupt")))
        return Result.Err(e)
    }
    parsed.loaded = true
    impl_font_parse_kern(&raw mut parsed)
    return Result.Ok(parsed)
}

public func collection_face_count(data : &[u8]) : u32 {
    if(data.size() < 12u) { return 0u32 }
    if(unsafe(read_u32_be(data.data(), 0u)) != 0x74746366u32) { return 1u32 }
    if(data.size() < 16u) { return 0u32 }
    return unsafe(read_u32_be(data.data(), 8u))
}

func decode_font(data : *u8, len : size_t) : Result<Font, FontError> {
    return decode_font_face(data, len, 0u16)
}

// ── metrics ───────────────────────────────────────────────────────────────

func metrics_scaled(f : &Font, font_size : float) : FontMetrics {
    var scale : float = 0.0f
    if(f.units_per_em > 0) {
        scale = font_size / (f.units_per_em as float)
    }
    return FontMetrics {
        units_per_em : f.units_per_em,
        ascent : (f.ascent as float * scale) as i32,
        descent : (-f.descent as float * scale) as i32,
        line_height : (unsafe(raw::font_line_height(unsafe(f as *mut Font))) as float * scale) as i32,
        line_gap : (f.line_gap() as float * scale) as i32,
        cap_height : (f.cap_height() as float * scale) as i32,
        x_height : (f.x_height() as float * scale) as i32,
        num_glyphs : f.num_glyphs
    }
}

} // end namespace font

using std::string_view;
using std::vector;

@never_destructed
var g_dw_force_unavailable : bool = false

// Platform facade for the Windows DirectWrite backend. The win/ and posix/
// source directories provide dw_available/dw_shape_run so this file compiles
// unchanged on every target.
public func directwrite_available() : bool {
    if(unsafe(g_dw_force_unavailable)) { return false }
    return dw_available()
}

// Test-only: force Auto/explicit selection to treat DirectWrite as missing
// without unloading dwrite.dll, mirroring harfbuzz_test_force_unavailable.
public func directwrite_test_force_unavailable(on : bool) {
    unsafe { g_dw_force_unavailable = on }
}

public func directwrite_blocked_reason() : string_view {
    if(directwrite_available()) { return string_view("") }
    if(unsafe(g_dw_force_unavailable)) { return string_view("DirectWrite forced unavailable for test") }
    return dw_unavailable_reason()
}

func directwrite_shape_run(
    text : string_view,
    path : string_view,
    face_index : u32,
    face_type : i32,
    em_size : float,
    rtl : bool,
    feature_bits : u32,
    byte_base : u32,
    face_id : u32,
    face_hash : u64,
    face_span : u32,
    out_glyphs : *mut vector<ShapedGlyph>,
    out_width_q : *mut i32
) : i32 {
    return dw_shape_run(text, path, face_index, face_type, em_size, rtl, feature_bits, byte_base, face_id, face_hash, face_span, out_glyphs, out_width_q)
}

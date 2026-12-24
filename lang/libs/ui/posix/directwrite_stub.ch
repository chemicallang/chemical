using std::string_view;
using std::vector;

// Non-Windows DirectWrite stub: the backend is unavailable and every shape
// request reports failure so callers use their built-in/HarfBuzz path.
func dw_available() : bool { return false }

func dw_unavailable_reason() : string_view {
    return string_view("Windows DirectWrite unavailable on this platform")
}

func dw_layout_ok() : bool { return true }

func dw_bidi_available() : bool { return false }

func dw_bidi_reorder(text : string_view, base_rtl : bool) : BidiResult {
    var _ = text
    return BidiResult {
        available : false,
        base_rtl : base_rtl,
        codepoints : vector<u32>(),
        visual : vector<u32>(),
        logical_to_visual : vector<i32>(),
        visual_to_logical : vector<i32>(),
        levels : vector<u8>()
    }
}

func dw_shape_run(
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
    var _ = text; var _1 = path; var _2 = face_index; var _3 = face_type
    var _4 = em_size; var _5 = rtl; var _6 = feature_bits; var _7 = byte_base
    var _8 = face_id; var _9 = face_hash; var _10 = face_span
    var _11 = out_glyphs; var _12 = out_width_q
    return 1
}

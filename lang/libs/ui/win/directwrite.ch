using std::string_view;
using std::vector;

// P2.5b Windows DirectWrite shaping backend (pure Chemical COM).
//
// Loads dwrite.dll with LoadLibraryA/GetProcAddress (no C shim, no link c),
// creates the shared IDWriteFactory + IDWriteTextAnalyzer once per process, and
// shapes a run through IDWriteFontFace + IDWriteTextAnalyzer::GetGlyphs /
// GetGlyphPlacements with the exact font file/face index from our font parser.
// No success is reported unless DWriteCreateFactory and CreateTextAnalyzer
// succeed and a real shape call returns S_OK.

@repr("C")
struct DwGuid {
    var data1 : u32
    var data2 : u16
    var data3 : u16
    var data4 : [8]u8
}

const IID_DWRITE_FACTORY : DwGuid = DwGuid {
    data1 : 0xb859ee5au32,
    data2 : 0xd838u16,
    data3 : 0x4b5bu16,
    data4 : [0xa2u8, 0xe8u8, 0x1au8, 0xdcu8, 0x7du8, 0x93u8, 0xdbu8, 0x48u8]
}

// DWRITE_SCRIPT_ANALYSIS: UINT16 script + 2-byte pad + enum (4 bytes) = 8 bytes.
@repr("C")
struct DwScriptAnalysis {
    var script : u16
    var pad : u16
    var shapes : i32
}

@repr("C")
struct DwGlyphOffset {
    var advance_offset : float
    var ascender_offset : float
}

@repr("C")
struct DwFontFeature {
    var tag : u32
    var parameter : u32
}

@repr("C")
struct DwTypographicFeatures {
    var features : *mut DwFontFeature
    var feature_count : u32
}

@repr("C")
struct DwGlyphMetrics {
    var left_side_bearing : i32
    var advance_width : u32
    var right_side_bearing : i32
    var top_side_bearing : i32
    var advance_height : u32
    var bottom_side_bearing : i32
    var vertical_origin_y : i32
}

@repr("C")
struct DwFontMetrics {
    var design_units_per_em : u16
    var ascent : u16
    var descent : u16
    var line_gap : i16
    var cap_height : u16
    var x_height : u16
    var underline_position : i16
    var underline_thickness : u16
    var strikethrough_position : i16
    var strikethrough_thickness : u16
}

// ---- IUnknown prefix (shared by every COM object) ----
struct DwIfaceVtbl {
    var QueryInterface : (s : *mut void, riid : *DwGuid, ppv : *mut *mut void) => i32
    var AddRef : (s : *mut void) => u32
    var Release : (s : *mut void) => u32
}

struct DwIface {
    var lpVtbl : *DwIfaceVtbl
}

// ---- IDWriteFactory (slots 0..21 per dwrite.h) ----
struct DwFactoryVtbl {
    var QueryInterface : (s : *mut void, riid : *DwGuid, ppv : *mut *mut void) => i32
    var AddRef : (s : *mut void) => u32
    var Release : (s : *mut void) => u32
    var _slot3 : *mut void
    var _slot4 : *mut void
    var _slot5 : *mut void
    var _slot6 : *mut void
    var CreateFontFileReference : (s : *mut void, path : *u16, writetime : *mut void, font_file : *mut *mut void) => i32
    var _slot8 : *mut void
    var CreateFontFace : (s : *mut void, face_type : i32, files_count : u32, font_files : *mut *mut void, face_index : u32, sim_flags : u32, font_face : *mut *mut void) => i32
    var _slot10 : *mut void
    var _slot11 : *mut void
    var _slot12 : *mut void
    var _slot13 : *mut void
    var _slot14 : *mut void
    var _slot15 : *mut void
    var _slot16 : *mut void
    var _slot17 : *mut void
    var _slot18 : *mut void
    var _slot19 : *mut void
    var _slot20 : *mut void
    var CreateTextAnalyzer : (s : *mut void, analyzer : *mut *mut void) => i32
}

struct DwFactory {
    var lpVtbl : *DwFactoryVtbl
}

// ---- IDWriteTextAnalyzer (IUnknown + AnalyzeScript/Bidi/Number/Lines + GetGlyphs + GetGlyphPlacements) ----
struct DwAnalyzerVtbl {
    var QueryInterface : (s : *mut void, riid : *DwGuid, ppv : *mut *mut void) => i32
    var AddRef : (s : *mut void) => u32
    var Release : (s : *mut void) => u32
    var AnalyzeScript : (s : *mut void, source : *mut void, position : u32, length : u32, sink : *mut void) => i32
    var AnalyzeBidi : (s : *mut void, source : *mut void, position : u32, length : u32, sink : *mut void) => i32
    var AnalyzeNumberSubstitution : (s : *mut void, source : *mut void, position : u32, length : u32, sink : *mut void) => i32
    var AnalyzeLineBreakpoints : (s : *mut void, source : *mut void, position : u32, length : u32, sink : *mut void) => i32
    var GetGlyphs : (
        s : *mut void,
        text : *u16,
        length : u32,
        font_face : *mut void,
        is_sideways : i32,
        is_rtl : i32,
        analysis : *mut DwScriptAnalysis,
        locale : *u16,
        substitution : *mut void,
        features : *mut *mut DwTypographicFeatures,
        feature_range_len : *mut u32,
        feature_ranges : u32,
        max_glyph_count : u32,
        cluster_map : *mut u16,
        text_props : *mut u16,
        glyph_indices : *mut u16,
        glyph_props : *mut u16,
        actual_glyph_count : *mut u32
    ) => i32
    var GetGlyphPlacements : (
        s : *mut void,
        text : *u16,
        cluster_map : *mut u16,
        text_props : *mut u16,
        text_len : u32,
        glyph_indices : *mut u16,
        glyph_props : *mut u16,
        glyph_count : u32,
        font_face : *mut void,
        font_em_size : float,
        is_sideways : i32,
        is_rtl : i32,
        analysis : *mut DwScriptAnalysis,
        locale : *u16,
        features : *mut *mut DwTypographicFeatures,
        feature_range_len : *mut u32,
        feature_ranges : u32,
        glyph_advances : *mut float,
        glyph_offsets : *mut DwGlyphOffset
    ) => i32
    var GetGdiCompatibleGlyphPlacements : *mut void
}

struct DwAnalyzer {
    var lpVtbl : *DwAnalyzerVtbl
}

type DwCreateFactoryFn = (factory_type : i32, iid : *DwGuid, factory : *mut *mut void) => i32

// ---- IDWriteTextAnalysisSource / Sink for AnalyzeScript ----
struct DwTextSourceVtbl {
    var QueryInterface : (s : *mut void, riid : *DwGuid, ppv : *mut *mut void) => i32
    var AddRef : (s : *mut void) => u32
    var Release : (s : *mut void) => u32
    var GetTextAtPosition : (s : *mut void, position : u32, text : *mut *u16, text_len : *mut u32) => i32
    var GetTextBeforePosition : (s : *mut void, position : u32, text : *mut *u16, text_len : *mut u32) => i32
    var GetParagraphReadingDirection : (s : *mut void) => i32
    var GetLocaleName : (s : *mut void, position : u32, text_len : *mut u32, locale : *mut *u16) => i32
    var GetNumberSubstitution : (s : *mut void, position : u32, text_len : *mut u32, substitution : *mut *mut void) => i32
}

@repr("C")
struct DwTextSource {
    var lpVtbl : *DwTextSourceVtbl
    var units : *mut u16
    var len : u32
    var rtl : i32
    var locale : *mut u16
}

struct DwTextSinkVtbl {
    var QueryInterface : (s : *mut void, riid : *DwGuid, ppv : *mut *mut void) => i32
    var AddRef : (s : *mut void) => u32
    var Release : (s : *mut void) => u32
    var SetScriptAnalysis : (s : *mut void, position : u32, length : u32, analysis : *mut DwScriptAnalysis) => i32
    var SetLineBreakpoints : (s : *mut void, position : u32, length : u32, breakpoints : *mut void) => i32
    var SetBidiLevel : (s : *mut void, position : u32, length : u32, explicit_level : u8, resolved_level : u8) => i32
    var SetNumberSubstitution : (s : *mut void, position : u32, length : u32, substitution : *mut void) => i32
}

@repr("C")
struct DwTextSink {
    var lpVtbl : *DwTextSinkVtbl        // 0
    var got : u32                       // 8
    var script : u16                    // 12
    var pad : u16                       // 14
    var shapes : i32                    // 16
    var best_len : u32                  // 20
    var levels : *mut u8                // 24
    var levels_len : u32                // 32
    var best_strong : u32               // 36
    var source : *mut DwTextSource      // 40
}

// Pure-Chemical x64 ABI guard for every DirectWrite record/vtable we touch.
// Checked before availability is reported or any COM call is made, so a layout
// mismatch degrades to typed unavailable instead of corrupting a call frame.
func dw_layout_ok() : bool {
    if(sizeof(*mut void) != 8) { return false }
    if(sizeof(DwGuid) != 16 || offsetof(DwGuid, data1) != 0 || offsetof(DwGuid, data2) != 4 ||
       offsetof(DwGuid, data3) != 6 || offsetof(DwGuid, data4) != 8) { return false }
    if(sizeof(DwScriptAnalysis) != 8 || offsetof(DwScriptAnalysis, script) != 0 ||
       offsetof(DwScriptAnalysis, shapes) != 4) { return false }
    if(sizeof(DwGlyphMetrics) != 28 || offsetof(DwGlyphMetrics, left_side_bearing) != 0 ||
       offsetof(DwGlyphMetrics, advance_width) != 4 || offsetof(DwGlyphMetrics, right_side_bearing) != 8 ||
       offsetof(DwGlyphMetrics, top_side_bearing) != 12 || offsetof(DwGlyphMetrics, advance_height) != 16 ||
       offsetof(DwGlyphMetrics, bottom_side_bearing) != 20 || offsetof(DwGlyphMetrics, vertical_origin_y) != 24) { return false }
    if(sizeof(DwFontMetrics) != 20 || offsetof(DwFontMetrics, design_units_per_em) != 0 ||
       offsetof(DwFontMetrics, ascent) != 2 || offsetof(DwFontMetrics, descent) != 4 ||
       offsetof(DwFontMetrics, line_gap) != 6 || offsetof(DwFontMetrics, cap_height) != 8 ||
       offsetof(DwFontMetrics, x_height) != 10 || offsetof(DwFontMetrics, underline_position) != 12 ||
       offsetof(DwFontMetrics, underline_thickness) != 14 || offsetof(DwFontMetrics, strikethrough_position) != 16 ||
       offsetof(DwFontMetrics, strikethrough_thickness) != 18) { return false }
    if(sizeof(DwGlyphOffset) != 8 || offsetof(DwGlyphOffset, advance_offset) != 0 ||
       offsetof(DwGlyphOffset, ascender_offset) != 4) { return false }
    if(sizeof(DwFontFeature) != 8 || offsetof(DwFontFeature, tag) != 0 ||
       offsetof(DwFontFeature, parameter) != 4) { return false }
    if(sizeof(DwTypographicFeatures) != 16 || offsetof(DwTypographicFeatures, features) != 0 ||
       offsetof(DwTypographicFeatures, feature_count) != 8) { return false }
    if(sizeof(DwIfaceVtbl) != 24 || sizeof(DwIface) != 8) { return false }
    if(sizeof(DwTextSource) != 32 || offsetof(DwTextSource, lpVtbl) != 0 ||
       offsetof(DwTextSource, units) != 8 || offsetof(DwTextSource, len) != 16 ||
       offsetof(DwTextSource, rtl) != 20 || offsetof(DwTextSource, locale) != 24) { return false }
    if(sizeof(DwTextSink) != 48 || offsetof(DwTextSink, lpVtbl) != 0 || offsetof(DwTextSink, got) != 8 ||
       offsetof(DwTextSink, script) != 12 || offsetof(DwTextSink, pad) != 14 ||
       offsetof(DwTextSink, shapes) != 16 || offsetof(DwTextSink, best_len) != 20 ||
       offsetof(DwTextSink, levels) != 24 || offsetof(DwTextSink, levels_len) != 32 ||
       offsetof(DwTextSink, best_strong) != 36 || offsetof(DwTextSink, source) != 40) { return false }
    if(sizeof(DwFactoryVtbl) != 176 || offsetof(DwFactoryVtbl, CreateFontFileReference) != 56 ||
       offsetof(DwFactoryVtbl, CreateFontFace) != 72 || offsetof(DwFactoryVtbl, CreateTextAnalyzer) != 168) { return false }
    if(sizeof(DwFactory) != 8 || offsetof(DwFactory, lpVtbl) != 0) { return false }
    if(sizeof(DwAnalyzerVtbl) != 80 || offsetof(DwAnalyzerVtbl, AnalyzeScript) != 24 ||
       offsetof(DwAnalyzerVtbl, AnalyzeBidi) != 32 || offsetof(DwAnalyzerVtbl, GetGlyphs) != 56 ||
       offsetof(DwAnalyzerVtbl, GetGlyphPlacements) != 64) { return false }
    if(sizeof(DwAnalyzer) != 8 || offsetof(DwAnalyzer, lpVtbl) != 0) { return false }
    if(sizeof(DwTextSourceVtbl) != 64 || offsetof(DwTextSourceVtbl, GetTextAtPosition) != 24 ||
       offsetof(DwTextSourceVtbl, GetNumberSubstitution) != 56) { return false }
    if(sizeof(DwTextSinkVtbl) != 56 || offsetof(DwTextSinkVtbl, SetScriptAnalysis) != 24 ||
       offsetof(DwTextSinkVtbl, SetBidiLevel) != 40 || offsetof(DwTextSinkVtbl, SetNumberSubstitution) != 48) { return false }
    return true
}

func dw_source_qi(s : *mut void, riid : *DwGuid, ppv : *mut *mut void) : i32 {
    unsafe { if(ppv != null) { *ppv = null } }
    return 0x80004002i32
}
func dw_source_addref(s : *mut void) : u32 { return 2u32 }
func dw_source_release(s : *mut void) : u32 { return 1u32 }
func dw_source_get_text_at(s : *mut void, position : u32, text : *mut *u16, text_len : *mut u32) : i32 {
    unsafe {
        if(s == null || text == null || text_len == null) { return 0x80070057i32 }
        var src = s as *mut DwTextSource
        if(position >= src.len) {
            *text = null
            *text_len = 0u32
            return 0i32
        }
        *text = src.units + (position as size_t)
        *text_len = src.len - position
        return 0i32
    }
}
func dw_source_get_text_before(s : *mut void, position : u32, text : *mut *u16, text_len : *mut u32) : i32 {
    unsafe {
        if(s == null || text == null || text_len == null) { return 0x80070057i32 }
        var src = s as *mut DwTextSource
        if(position == 0u32 || position > src.len) {
            *text = null
            *text_len = 0u32
            return 0i32
        }
        *text = src.units
        *text_len = position
        return 0i32
    }
}
func dw_source_get_reading_dir(s : *mut void) : i32 {
    unsafe {
        if(s == null) { return 0i32 }
        var src = s as *mut DwTextSource
        return src.rtl
    }
}
func dw_source_get_locale(s : *mut void, position : u32, text_len : *mut u32, locale : *mut *u16) : i32 {
    unsafe {
        if(s == null || text_len == null || locale == null) { return 0x80070057i32 }
        var src = s as *mut DwTextSource
        if(position >= src.len) {
            *text_len = 0u32
            *locale = null
            return 0i32
        }
        *text_len = src.len - position
        *locale = src.locale
        return 0i32
    }
}
func dw_source_get_num_sub(s : *mut void, position : u32, text_len : *mut u32, substitution : *mut *mut void) : i32 {
    unsafe {
        if(s == null || text_len == null || substitution == null) { return 0x80070057i32 }
        var src = s as *mut DwTextSource
        if(position >= src.len) { *text_len = 0u32 } else { *text_len = src.len - position }
        *substitution = null
        return 0i32
    }
}

func dw_sink_qi(s : *mut void, riid : *DwGuid, ppv : *mut *mut void) : i32 {
    unsafe { if(ppv != null) { *ppv = null } }
    return 0x80004002i32
}
func dw_sink_addref(s : *mut void) : u32 { return 2u32 }
func dw_sink_release(s : *mut void) : u32 { return 1u32 }
func dw_sink_set_script(s : *mut void, position : u32, length : u32, analysis : *mut DwScriptAnalysis) : i32 {
    unsafe {
        if(s == null || analysis == null) { return 0x80070057i32 }
        var sink = s as *mut DwTextSink
        var sc = analysis.script
        var sh = analysis.shapes
        // DirectWrite reports script id 0 for Common/neutral ranges (digits,
        // punctuation, symbols) and a nonzero id for real scripts. Prefer
        // scripted ranges over neutral ones; ties fall back to longest range.
        var strong : u32 = 0u32
        if(sc != 0u16) { strong = 1u32 }
        if(sink.got == 0u32) {
            sink.got = 1u32
            sink.script = sc
            sink.shapes = sh
            sink.best_len = length
            sink.best_strong = strong
        } else if(strong > sink.best_strong || (strong == sink.best_strong && length > sink.best_len)) {
            sink.script = sc
            sink.shapes = sh
            sink.best_len = length
            sink.best_strong = strong
        }
        return 0i32
    }
}
func dw_sink_set_line_breaks(s : *mut void, position : u32, length : u32, breakpoints : *mut void) : i32 { return 0i32 }
func dw_sink_set_bidi(s : *mut void, position : u32, length : u32, explicit_level : u8, resolved_level : u8) : i32 {
    unsafe {
        if(s == null) { return 0x80070057i32 }
        var sink = s as *mut DwTextSink
        if(sink.levels != null && sink.levels_len > 0u32) {
            var end = position + length
            if(end > sink.levels_len) { end = sink.levels_len }
            var p = position
            while(p < end) {
                sink.levels[p] = resolved_level
                p = p + 1u32
            }
        }
        return 0i32
    }
}
func dw_sink_set_num_sub(s : *mut void, position : u32, length : u32, substitution : *mut void) : i32 { return 0i32 }

const g_dw_source_vtbl : DwTextSourceVtbl = DwTextSourceVtbl {
    QueryInterface : dw_source_qi,
    AddRef : dw_source_addref,
    Release : dw_source_release,
    GetTextAtPosition : dw_source_get_text_at,
    GetTextBeforePosition : dw_source_get_text_before,
    GetParagraphReadingDirection : dw_source_get_reading_dir,
    GetLocaleName : dw_source_get_locale,
    GetNumberSubstitution : dw_source_get_num_sub
}

const g_dw_sink_vtbl : DwTextSinkVtbl = DwTextSinkVtbl {
    QueryInterface : dw_sink_qi,
    AddRef : dw_sink_addref,
    Release : dw_sink_release,
    SetScriptAnalysis : dw_sink_set_script,
    SetLineBreakpoints : dw_sink_set_line_breaks,
    SetBidiLevel : dw_sink_set_bidi,
    SetNumberSubstitution : dw_sink_set_num_sub
}

@never_destructed var g_dw_module : *mut void = null
@never_destructed var g_dw_tried : bool = false
@never_destructed var g_dw_factory : *mut void = null
@never_destructed var g_dw_analyzer : *mut void = null
@never_destructed var g_dw_bidi_probed : bool = false
@never_destructed var g_dw_bidi_ok : bool = false

func dw_com_release(obj : *mut void) {
    unsafe {
        if(obj == null) { return }
        var o = obj as *mut DwIface
        var _ = o.lpVtbl.Release(obj)
    }
}

func dw_ensure() : bool {
    unsafe {
        if(!dw_layout_ok()) { return false }
        if(g_dw_tried) { return g_dw_factory != null }
        g_dw_tried = true
        g_dw_module = LoadLibraryA("dwrite.dll\0" as *char)
        if(g_dw_module == null) { return false }
        var create_fn = GetProcAddress(g_dw_module, "DWriteCreateFactory\0" as *char) as DwCreateFactoryFn
        if(create_fn == null) {
            var _ = FreeLibrary(g_dw_module)
            g_dw_module = null
            return false
        }
        var factory : *mut void = null
        var hr = create_fn(0i32, &raw IID_DWRITE_FACTORY, &raw mut factory)
        if(hr < 0i32 || factory == null) {
            var _fl0 = FreeLibrary(g_dw_module)
            g_dw_module = null
            return false
        }
        var f = factory as *mut DwFactory
        var analyzer : *mut void = null
        hr = f.lpVtbl.CreateTextAnalyzer(factory, &raw mut analyzer)
        if(hr < 0i32 || analyzer == null) {
            var _rel0 = f.lpVtbl.Release(factory)
            var _fl1 = FreeLibrary(g_dw_module)
            g_dw_module = null
            return false
        }
        g_dw_factory = factory
        g_dw_analyzer = analyzer
        return true
    }
}

func dw_available() : bool {
    if(!dw_layout_ok()) { return false }
    return dw_ensure()
}

func dw_unavailable_reason() : string_view {
    if(!dw_layout_ok()) { return string_view("DirectWrite x64 ABI layout guard failed") }
    return string_view("DirectWrite factory/analyzer unavailable")
}

func dw_widen_z(text : string_view) : vector<u16> {
    var out = vector<u16>()
    var i : size_t = 0u
    while(i < text.size()) {
        var u = text_utf8_next(text.data(), text.size(), i)
        if(u.step == 0u) { break }
        var cp = u.cp
        if(cp <= 0xFFFFu32) {
            out.push(cp as u16)
        } else {
            cp = cp - 0x10000u32
            out.push((0xD800u32 + (cp >> 10u32)) as u16)
            out.push((0xDC00u32 + (cp & 0x3FFu32)) as u16)
        }
        i = i + u.step
    }
    out.push(0u16)
    return out
}

@direct_init
struct DwUtf16 {
    var units : vector<u16>
    var byte_of_unit : vector<u32>
}

func dw_encode_utf16(text : string_view) : DwUtf16 {
    var units = vector<u16>()
    var map = vector<u32>()
    var i : size_t = 0u
    while(i < text.size()) {
        var u = text_utf8_next(text.data(), text.size(), i)
        if(u.step == 0u) { break }
        var cp = u.cp
        if(cp <= 0xFFFFu32) {
            units.push(cp as u16)
            map.push(i as u32)
        } else {
            cp = cp - 0x10000u32
            units.push((0xD800u32 + (cp >> 10u32)) as u16)
            units.push((0xDC00u32 + (cp & 0x3FFu32)) as u16)
            map.push(i as u32)
            map.push(i as u32)
        }
        i = i + u.step
    }
    return DwUtf16 { units : units, byte_of_unit : map }
}

func dw_round_q(v : float) : i32 {
    if(v >= 0.0f) { return (v * 64.0f + 0.5f) as i32 }
    return (v * 64.0f - 0.5f) as i32
}

// Shape one homogeneous UTF-8 run (single font face, single script/direction).
// Appends ShapedGlyph records to out_glyphs with cluster = byte_base + local
// UTF-8 byte offset, and adds the total advance (1/64 px) to out_width_q.
// Returns 0 on success, non-zero on failure (caller falls back to builtin).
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
    unsafe {
        if(!dw_ensure()) { return 1 }
        if(out_glyphs == null || out_width_q == null) { return 2 }
        var enc = dw_encode_utf16(text)
        var n16 = enc.units.size() as u32
        if(n16 == 0u32) { enc.units.release(); enc.byte_of_unit.release(); return 0 }
        var width_accum : i32 = 0i32

        var path_z = dw_widen_z(path)
        var f = g_dw_factory as *mut DwFactory
        var font_file : *mut void = null
        var hr = f.lpVtbl.CreateFontFileReference(g_dw_factory, path_z.data(), null, &raw mut font_file)
        if(hr < 0i32 || font_file == null) {
            path_z.release(); enc.units.release(); enc.byte_of_unit.release()
            return 3
        }

        var font_face : *mut void = null
        hr = f.lpVtbl.CreateFontFace(g_dw_factory, face_type, 1u32, &raw mut font_file, face_index, 0u32, &raw mut font_face)
        dw_com_release(font_file)
        if(hr < 0i32 || font_face == null) {
            path_z.release(); enc.units.release(); enc.byte_of_unit.release()
            return 4
        }

        var a = g_dw_analyzer as *mut DwAnalyzer
        var analysis = DwScriptAnalysis { script : 0u16, pad : 0u16, shapes : 0i32 }

        var locale : [6]u16 = [0x65u16, 0x6eu16, 0x2du16, 0x55u16, 0x53u16, 0u16]
        var rtl_flag : i32 = 0i32
        if(rtl) { rtl_flag = 1i32 }

        // Ask DirectWrite for the real script analysis (script id + shaping
        // flags) so complex scripts select the right shaping engine.
        var src = DwTextSource {
            lpVtbl : &raw g_dw_source_vtbl,
            units : enc.units.mutable_data(),
            len : n16,
            rtl : rtl_flag,
            locale : &raw mut locale[0]
        }
        var sink = DwTextSink {
            lpVtbl : &raw g_dw_sink_vtbl,
            got : 0u32,
            script : 0u16,
            pad : 0u16,
            shapes : 0i32,
            best_len : 0u32,
            levels : null,
            levels_len : 0u32,
            best_strong : 0u32,
            source : &raw mut src
        }
        hr = a.lpVtbl.AnalyzeScript(
            g_dw_analyzer,
            &raw mut src as *mut void,
            0u32,
            n16,
            &raw mut sink as *mut void
        )
        if(hr >= 0i32 && sink.got != 0u32) {
            analysis.script = sink.script
            analysis.shapes = sink.shapes
        }

        // Feature ranges (whole run) for the style features the interface exposes.
        var feats : [4]DwFontFeature
        var nf : u32 = 0u32
        if((feature_bits & 1u32) != 0u32) { feats[nf as size_t].tag = 0x6167696cu32; feats[nf as size_t].parameter = 1u32; nf = nf + 1u32 }
        if((feature_bits & 2u32) != 0u32) { feats[nf as size_t].tag = 0x6d756e74u32; feats[nf as size_t].parameter = 1u32; nf = nf + 1u32 }
        if((feature_bits & 4u32) != 0u32) { feats[nf as size_t].tag = 0x6f72657au32; feats[nf as size_t].parameter = 1u32; nf = nf + 1u32 }
        if((feature_bits & 8u32) != 0u32) { feats[nf as size_t].tag = 0x31307373u32; feats[nf as size_t].parameter = 1u32; nf = nf + 1u32 }
        var tf : DwTypographicFeatures
        var tfp : *mut DwTypographicFeatures = null
        var feature_ranges : u32 = 0u32
        var range_lens : [1]u32 = [n16]
        if(nf > 0u32) {
            tf.features = &raw mut feats[0]
            tf.feature_count = nf
            tfp = &raw mut tf
            feature_ranges = 1u32
        }

        var cap : u32 = n16 * 4u32 + 16u32
        var cluster_map = vector<u16>(); cluster_map.resize(cap as size_t)
        var text_props = vector<u16>(); text_props.resize(cap as size_t)
        var glyph_indices = vector<u16>(); glyph_indices.resize(cap as size_t)
        var glyph_props = vector<u16>(); glyph_props.resize(cap as size_t)
        var actual : u32 = 0u32
        var feats_arg : *mut *mut DwTypographicFeatures = null
        var range_arg : *mut u32 = null
        if(nf > 0u32) {
            feats_arg = &raw mut tfp
            range_arg = &raw mut range_lens[0]
        }
        hr = a.lpVtbl.GetGlyphs(
            g_dw_analyzer,
            enc.units.mutable_data(),
            n16,
            font_face,
            0i32,
            rtl_flag,
            &raw mut analysis,
            &raw mut locale[0],
            null,
            feats_arg,
            range_arg,
            feature_ranges,
            cap,
            cluster_map.mutable_data(),
            text_props.mutable_data(),
            glyph_indices.mutable_data(),
            glyph_props.mutable_data(),
            &raw mut actual
        )
        if(hr < 0i32 || actual == 0u32 || actual > cap) {
            dw_com_release(font_face)
            cluster_map.release(); text_props.release(); glyph_indices.release(); glyph_props.release()
            enc.units.release(); enc.byte_of_unit.release(); path_z.release()
            return 5
        }
        var ng : u32 = actual

        var advances = vector<float>(); advances.resize(ng as size_t)
        var offsets = vector<DwGlyphOffset>(); offsets.resize(ng as size_t)
        hr = a.lpVtbl.GetGlyphPlacements(
            g_dw_analyzer,
            enc.units.mutable_data(),
            cluster_map.mutable_data(),
            text_props.mutable_data(),
            n16,
            glyph_indices.mutable_data(),
            glyph_props.mutable_data(),
            ng,
            font_face,
            em_size,
            0i32,
            rtl_flag,
            &raw mut analysis,
            &raw mut locale[0],
            feats_arg,
            range_arg,
            feature_ranges,
            advances.mutable_data(),
            offsets.mutable_data()
        )
        dw_com_release(font_face)
        if(hr < 0i32) {
            advances.release(); offsets.release()
            cluster_map.release(); text_props.release(); glyph_indices.release(); glyph_props.release()
            enc.units.release(); enc.byte_of_unit.release(); path_z.release()
            return 6
        }

        var produced = vector<ShapedGlyph>()
        var k : size_t = 0u
        while(k < ng as size_t) {
            var cl_u16 = cluster_map.get_ptr(k)[0] as size_t
            var byte_off : u32 = text.size() as u32
            if(cl_u16 < enc.byte_of_unit.size()) { byte_off = enc.byte_of_unit.get_ptr(cl_u16)[0] }
            var adv_q = dw_round_q(advances.get_ptr(k)[0])
            var off = offsets.get_ptr(k)[0]
            var gx = dw_round_q(off.advance_offset)
            var gy = 0i32 - dw_round_q(off.ascender_offset)
            produced.push(ShapedGlyph {
                face : face_id,
                glyph_id : glyph_indices.get_ptr(k)[0],
                cluster : byte_base + byte_off,
                advance_q : adv_q,
                x_q : gx,
                y_q : gy,
                flags : 0u32,
                kind : 1u8,
                span : face_span,
                hash : face_hash,
                size : em_size
            })
            width_accum = width_accum + adv_q
            k = k + 1u
        }
        // DirectWrite's GetGlyphs emits logical order. The UI painter lays
        // glyphs left-to-right sequentially, so RTL runs must be reversed to
        // visual order (advances/offsets stay attached to each glyph).
        if(rtl) {
            var rk = produced.size()
            while(rk > 0u) {
                rk = rk - 1u
                out_glyphs.push(produced.get_ptr(rk)[0])
            }
        } else {
            var pk : size_t = 0u
            while(pk < produced.size()) { out_glyphs.push(produced.get_ptr(pk)[0]); pk = pk + 1u }
        }
        produced.release()
        out_width_q[0] = out_width_q[0] + width_accum

        advances.release(); offsets.release()
        cluster_map.release(); text_props.release(); glyph_indices.release(); glyph_props.release()
        enc.units.release(); enc.byte_of_unit.release(); path_z.release()
        return 0
    }
}

func dw_unavailable_bidi(base_rtl : bool) : BidiResult {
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

// Windows bidi via IDWriteTextAnalyzer::AnalyzeBidi + UAX #9 L2 visual
// reordering over the resolved per-codepoint levels. Returns the same map
// shape as the FriBidi backend; returns available=false on any failure so the
// caller can fall back to FriBidi or report unavailable.
func dw_bidi_reorder(text : string_view, base_rtl : bool) : BidiResult {
    unsafe {
        if(!dw_ensure()) { return dw_unavailable_bidi(base_rtl) }
        var cps = vector<u32>()
        var cp_u16 = vector<u32>()
        var units = vector<u16>()
        var i : size_t = 0u
        while(i < text.size()) {
            var u = text_utf8_next(text.data(), text.size(), i)
            if(u.step == 0u) { break }
            cps.push(u.cp)
            cp_u16.push(units.size() as u32)
            if(u.cp <= 0xFFFFu32) {
                units.push(u.cp as u16)
            } else {
                var cp = u.cp - 0x10000u32
                units.push((0xD800u32 + (cp >> 10u32)) as u16)
                units.push((0xDC00u32 + (cp & 0x3FFu32)) as u16)
            }
            i = i + u.step
        }
        var n_cp = cps.size()
        var n16 = units.size() as u32
        if(n_cp == 0u) {
            cp_u16.release(); units.release()
            return BidiResult {
                available : true,
                base_rtl : base_rtl,
                codepoints : cps,
                visual : vector<u32>(),
                logical_to_visual : vector<i32>(),
                visual_to_logical : vector<i32>(),
                levels : vector<u8>()
            }
        }
        var levels16 = vector<u8>()
        levels16.resize(n16 as size_t)
        var zi : size_t = 0u
        while(zi < levels16.size()) { levels16.get_ptr(zi)[0] = 0u8; zi = zi + 1u }
        var locale : [6]u16 = [0x65u16, 0x6eu16, 0x2du16, 0x55u16, 0x53u16, 0u16]
        var para_dir : i32 = 0i32
        if(base_rtl) { para_dir = 1i32 }
        var src = DwTextSource {
            lpVtbl : &raw g_dw_source_vtbl,
            units : units.mutable_data(),
            len : n16,
            rtl : para_dir,
            locale : &raw mut locale[0]
        }
        var sink = DwTextSink {
            lpVtbl : &raw g_dw_sink_vtbl,
            got : 0u32,
            script : 0u16,
            pad : 0u16,
            shapes : 0i32,
            best_len : 0u32,
            levels : levels16.mutable_data(),
            levels_len : n16,
            best_strong : 0u32,
            source : &raw mut src
        }
        var a = g_dw_analyzer as *mut DwAnalyzer
        var hr = a.lpVtbl.AnalyzeBidi(
            g_dw_analyzer,
            &raw mut src as *mut void,
            0u32,
            n16,
            &raw mut sink as *mut void
        )
        if(hr < 0i32) {
            levels16.release(); cps.release(); cp_u16.release(); units.release()
            return dw_unavailable_bidi(base_rtl)
        }
        var levels = vector<u8>()
        levels.resize(n_cp)
        var max_level : i32 = 0i32
        var lowest_odd : i32 = 1000i32
        var ci : size_t = 0u
        while(ci < n_cp) {
            var u16i = cp_u16.get_ptr(ci)[0] as size_t
            var lv : u8 = 0u8
            if(u16i < levels16.size()) { lv = levels16.get_ptr(u16i)[0] }
            levels.get_ptr(ci)[0] = lv
            var lvi = lv as i32
            if(lvi > max_level) { max_level = lvi }
            if((lvi & 1i32) == 1i32 && lvi < lowest_odd) { lowest_odd = lvi }
            ci = ci + 1u
        }
        if(lowest_odd == 1000i32) { lowest_odd = max_level + 1i32 }
        var order = vector<u32>()
        order.resize(n_cp)
        ci = 0u
        while(ci < n_cp) { order.get_ptr(ci)[0] = ci as u32; ci = ci + 1u }
        var lev = max_level
        while(lev >= lowest_odd) {
            var oi : size_t = 0u
            while(oi < n_cp) {
                var ord = order.get_ptr(oi)[0] as size_t
                if((levels.get_ptr(ord)[0] as i32) >= lev) {
                    var oj = oi
                    while(oj < n_cp) {
                        var orj = order.get_ptr(oj)[0] as size_t
                        if((levels.get_ptr(orj)[0] as i32) < lev) { break }
                        oj = oj + 1u
                    }
                    var lo = oi
                    var hi = oj
                    while(lo + 1u < hi) {
                        var tmp = order.get_ptr(lo)[0]
                        order.get_ptr(lo)[0] = order.get_ptr(hi - 1u)[0]
                        order.get_ptr(hi - 1u)[0] = tmp
                        lo = lo + 1u
                        hi = hi - 1u
                    }
                    oi = oj
                } else {
                    oi = oi + 1u
                }
            }
            lev = lev - 1i32
        }
        var visual = vector<u32>()
        visual.resize(n_cp)
        var l2v = vector<i32>()
        l2v.resize(n_cp)
        var v2l = vector<i32>()
        v2l.resize(n_cp)
        var vi : size_t = 0u
        while(vi < n_cp) {
            var li = order.get_ptr(vi)[0] as size_t
            visual.get_ptr(vi)[0] = cps.get_ptr(li)[0]
            l2v.get_ptr(li)[0] = vi as i32
            v2l.get_ptr(vi)[0] = li as i32
            vi = vi + 1u
        }
        levels16.release()
        cp_u16.release()
        units.release()
        order.release()
        return BidiResult {
            available : true,
            base_rtl : base_rtl,
            codepoints : cps,
            visual : visual,
            logical_to_visual : l2v,
            visual_to_logical : v2l,
            levels : levels
        }
    }
}

func dw_bidi_available() : bool {
    unsafe {
        if(g_dw_bidi_probed) { return g_dw_bidi_ok }
        g_dw_bidi_probed = true
        if(!dw_layout_ok() || !dw_ensure()) { g_dw_bidi_ok = false; return false }
        var r = dw_bidi_reorder("ab", false)
        g_dw_bidi_ok = r.available && r.codepoints.size() == 2u && r.visual.size() == 2u &&
            r.logical_to_visual.size() == 2u && r.visual_to_logical.size() == 2u && r.levels.size() == 2u &&
            r.logical_to_visual.get_ptr(0)[0] == 0i32 && r.visual.get_ptr(0)[0] == 0x61u32
        r.codepoints.release()
        r.visual.release()
        r.logical_to_visual.release()
        r.visual_to_logical.release()
        r.levels.release()
        return g_dw_bidi_ok
    }
}

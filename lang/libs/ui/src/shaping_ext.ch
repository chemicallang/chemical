// P9.7a Chemical-only runtime HarfBuzz/FriBidi bridge.
//
// This file replaces the former `shaping_ext.c`. It never includes HarfBuzz or
// FriBidi headers and never links a C helper: `libharfbuzz.so.0` and
// `libfribidi.so.0` are resolved with `dlopen`/`dlsym`, and every entry point
// is called through a Chemical `unsafe (...) => ...` function pointer. The
// public shaper API is unchanged; this is the internal runtime bridge only.
// ── libc dynamic loader ABI (Linux/BSD) ─────────────────────────────────────
//
// RTLD_LAZY = 0x1. The C bridge loaded both optional libraries with RTLD_LAZY
// and kept the handles open for the process lifetime.
const SHAPING_RTLD_LAZY : i32 = 1

@extern @no_mangle
unsafe func dlopen(filename : *char, flag : i32) : *mut void

@extern @no_mangle
unsafe func dlsym(handle : *mut void, symbol : *char) : *mut void

@extern @no_mangle
unsafe func dlclose(handle : *mut void) : i32

// ── HarfBuzz / FriBidi C ABI records ────────────────────────────────────────
//
// `@repr("C")` keeps every field in the same order and width as the manual C
// declarations. Opaque HarfBuzz objects are `*mut void` handles.
@repr("C")
struct HbGlyphInfo {
    var codepoint : u32
    var mask : u32
    var cluster : u32
    var var1 : u32
    var var2 : u32
}

@repr("C")
struct HbGlyphPosition {
    var x_advance : i32
    var y_advance : i32
    var x_offset : i32
    var y_offset : i32
    var var_ : u32
}

@repr("C")
struct HbFeature {
    var tag : u32
    var value : u32
    var start : u32
    var end : u32
}

// ── HarfBuzz entry-point types ───────────────────────────────────────────────
//
// Signatures mirror the former C bridge exactly. `hb_bool_t` is `int` (i32),
// `hb_script_t` is `u32`, and the blob destroy callback slot stays `*mut void`
// because the bridge always passes NULL there.
type HbBlobCreateFn = unsafe (data : *char, length : u32, mode : i32,
                              user_data : *mut void, destroy : *mut void) => *mut void
type HbFaceCreateFn = unsafe (blob : *mut void, face_index : u32) => *mut void
type HbFontCreateFn = unsafe (face : *mut void) => *mut void
type HbFontSetScaleFn = unsafe (font : *mut void, x_scale : i32, y_scale : i32) => void
type HbBufferCreateFn = unsafe () => *mut void
type HbBufferDestroyFn = unsafe (buffer : *mut void) => void
type HbBufferAddCodepointsFn = unsafe (buffer : *mut void, codepoints : *u32,
                                       text_length : i32, item_offset : u32,
                                       item_length : i32) => void
type HbBufferGuessPropsFn = unsafe (buffer : *mut void) => void
type HbBufferSetDirectionFn = unsafe (buffer : *mut void, direction : i32) => void
type HbBufferSetScriptFn = unsafe (buffer : *mut void, script : u32) => void
type HbShapeFn = unsafe (font : *mut void, buffer : *mut void,
                         features : *HbFeature, num_features : u32) => i32
type HbBufferGetLengthFn = unsafe (buffer : *mut void) => u32
type HbBufferGetInfosFn = unsafe (buffer : *mut void, length : *mut u32) => *mut HbGlyphInfo
type HbBufferGetPositionsFn = unsafe (buffer : *mut void, length : *mut u32) => *mut HbGlyphPosition
type HbBlobDestroyFn = unsafe (blob : *mut void) => void
type HbFaceDestroyFn = unsafe (face : *mut void) => void
type HbFontDestroyFn = unsafe (font : *mut void) => void

type FbLog2VisFn = unsafe (str : *u32, len : i32, base_dir : *mut i32,
                           visual : *mut u32, l2v : *mut i32, v2l : *mut i32,
                           levels : *mut u8) => i32

// ── loaded-once process state ───────────────────────────────────────────────
//
// The handles are opened lazily once and never closed after a successful load.
// `ui_hb_test_force_unavailable` only flips a flag; it does not unload. These
// globals mirror the former C static state (no per-thread reloading).
@never_destructed var g_hb_handle : *mut void = null
@never_destructed var g_hb_tried : bool = false
@never_destructed var g_hb_forced_unavailable : bool = false

@never_destructed var p_hb_blob_create : HbBlobCreateFn = null
@never_destructed var p_hb_face_create : HbFaceCreateFn = null
@never_destructed var p_hb_font_create : HbFontCreateFn = null
@never_destructed var p_hb_font_set_scale : HbFontSetScaleFn = null
@never_destructed var p_hb_buffer_create : HbBufferCreateFn = null
@never_destructed var p_hb_buffer_destroy : HbBufferDestroyFn = null
@never_destructed var p_hb_buffer_add_codepoints : HbBufferAddCodepointsFn = null
@never_destructed var p_hb_buffer_guess_segment_properties : HbBufferGuessPropsFn = null
@never_destructed var p_hb_buffer_set_direction : HbBufferSetDirectionFn = null
@never_destructed var p_hb_buffer_set_script : HbBufferSetScriptFn = null
@never_destructed var p_hb_shape : HbShapeFn = null
@never_destructed var p_hb_buffer_get_length : HbBufferGetLengthFn = null
@never_destructed var p_hb_buffer_get_glyph_infos : HbBufferGetInfosFn = null
@never_destructed var p_hb_buffer_get_glyph_positions : HbBufferGetPositionsFn = null
@never_destructed var p_hb_blob_destroy : HbBlobDestroyFn = null
@never_destructed var p_hb_face_destroy : HbFaceDestroyFn = null
@never_destructed var p_hb_font_destroy : HbFontDestroyFn = null

@never_destructed var g_fb_handle : *mut void = null
@never_destructed var g_fb_tried : bool = false
@never_destructed var p_fb_log2vis : FbLog2VisFn = null

func hb_resolve_symbols(handle : *mut void) : bool {
    comptime if(def.windows) {
        // The optional HarfBuzz/FriBidi runtime loader is POSIX dlopen-based;
        // Windows keeps the builtin shaper and the bridge compiles without
        // unresolved dlopen/dlsym symbols.
        return false
    } else {
    unsafe {
        p_hb_blob_create = dlsym(handle, "hb_blob_create\0" as *char) as HbBlobCreateFn
        if(p_hb_blob_create == null) { return false }
        p_hb_face_create = dlsym(handle, "hb_face_create\0" as *char) as HbFaceCreateFn
        if(p_hb_face_create == null) { return false }
        p_hb_font_create = dlsym(handle, "hb_font_create\0" as *char) as HbFontCreateFn
        if(p_hb_font_create == null) { return false }
        p_hb_font_set_scale = dlsym(handle, "hb_font_set_scale\0" as *char) as HbFontSetScaleFn
        if(p_hb_font_set_scale == null) { return false }
        p_hb_buffer_create = dlsym(handle, "hb_buffer_create\0" as *char) as HbBufferCreateFn
        if(p_hb_buffer_create == null) { return false }
        p_hb_buffer_destroy = dlsym(handle, "hb_buffer_destroy\0" as *char) as HbBufferDestroyFn
        if(p_hb_buffer_destroy == null) { return false }
        p_hb_buffer_add_codepoints = dlsym(handle, "hb_buffer_add_codepoints\0" as *char) as HbBufferAddCodepointsFn
        if(p_hb_buffer_add_codepoints == null) { return false }
        p_hb_buffer_guess_segment_properties = dlsym(handle, "hb_buffer_guess_segment_properties\0" as *char) as HbBufferGuessPropsFn
        if(p_hb_buffer_guess_segment_properties == null) { return false }
        p_hb_buffer_set_direction = dlsym(handle, "hb_buffer_set_direction\0" as *char) as HbBufferSetDirectionFn
        if(p_hb_buffer_set_direction == null) { return false }
        p_hb_buffer_set_script = dlsym(handle, "hb_buffer_set_script\0" as *char) as HbBufferSetScriptFn
        if(p_hb_buffer_set_script == null) { return false }
        p_hb_shape = dlsym(handle, "hb_shape\0" as *char) as HbShapeFn
        if(p_hb_shape == null) { return false }
        p_hb_buffer_get_length = dlsym(handle, "hb_buffer_get_length\0" as *char) as HbBufferGetLengthFn
        if(p_hb_buffer_get_length == null) { return false }
        p_hb_buffer_get_glyph_infos = dlsym(handle, "hb_buffer_get_glyph_infos\0" as *char) as HbBufferGetInfosFn
        if(p_hb_buffer_get_glyph_infos == null) { return false }
        p_hb_buffer_get_glyph_positions = dlsym(handle, "hb_buffer_get_glyph_positions\0" as *char) as HbBufferGetPositionsFn
        if(p_hb_buffer_get_glyph_positions == null) { return false }
        p_hb_blob_destroy = dlsym(handle, "hb_blob_destroy\0" as *char) as HbBlobDestroyFn
        if(p_hb_blob_destroy == null) { return false }
        p_hb_face_destroy = dlsym(handle, "hb_face_destroy\0" as *char) as HbFaceDestroyFn
        if(p_hb_face_destroy == null) { return false }
        p_hb_font_destroy = dlsym(handle, "hb_font_destroy\0" as *char) as HbFontDestroyFn
        if(p_hb_font_destroy == null) { return false }
        return true
    }
    }
}

func hb_load() : int {
    comptime if(def.windows) {
        return 0
    } else {
    unsafe {
        if(g_hb_tried) {
            var ready : int = 0
            if(g_hb_handle != null) { ready = 1 }
            return ready
        }
        g_hb_tried = true
        g_hb_handle = dlopen("libharfbuzz.so.0\0" as *char, SHAPING_RTLD_LAZY)
        if(g_hb_handle == null) { return 0 }
        if(!hb_resolve_symbols(g_hb_handle)) {
            var _ = dlclose(g_hb_handle)
            g_hb_handle = null
            return 0
        }
        return 1
    }
    }
}

func ui_hb_available() : int {
    unsafe {
        if(g_hb_forced_unavailable) { return 0 }
        return hb_load()
    }
}

// Test-only switch used by the P2.5d Auto fallback test. It does not unload the
// library; callers must reset it to 0.
func ui_hb_test_force_unavailable(on : int) {
    unsafe {
        g_hb_forced_unavailable = on != 0
    }
}

func ui_hb_shape(font_data : *u8, font_len : u32, face_index : u32,
                 cps : *u32, count : u32, scale_q : i32, direction : i32,
                 script : u32, feature_bits : u32,
                 gids : *mut u32, adv : *mut i32, dx : *mut i32, dy : *mut i32,
                 clusters : *mut u32, out_count : *mut u32) : i32 {
    unsafe {
        if(hb_load() == 0 || font_data == null || cps == null || gids == null ||
           adv == null || dx == null || dy == null || clusters == null ||
           out_count == null) {
            return 1
        }
        var blob = p_hb_blob_create(font_data as *char, font_len, 1i32, null, null)
        if(blob == null) { return 2 }
        var face = p_hb_face_create(blob, face_index)
        if(face == null) {
            p_hb_blob_destroy(blob)
            return 3
        }
        var font = p_hb_font_create(face)
        if(font == null) {
            p_hb_face_destroy(face)
            p_hb_blob_destroy(blob)
            return 4
        }
        p_hb_font_set_scale(font, scale_q, scale_q)
        var buf = p_hb_buffer_create()
        if(buf == null) {
            p_hb_font_destroy(font)
            p_hb_face_destroy(face)
            p_hb_blob_destroy(blob)
            return 5
        }
        p_hb_buffer_add_codepoints(buf, cps, count as i32, 0u32, count as i32)
        if(direction == 4i32 || direction == 5i32) {
            p_hb_buffer_set_direction(buf, direction)
        } else {
            p_hb_buffer_guess_segment_properties(buf)
        }
        if(script != 0u32) { p_hb_buffer_set_script(buf, script) }
        var feats = zeroed<[4]HbFeature>()
        var nf : u32 = 0u32
        if((feature_bits & 1u32) != 0u32) {
            feats[nf as size_t].tag = 0x6C696761u32
            feats[nf as size_t].value = 1u32
            feats[nf as size_t].start = 0u32
            feats[nf as size_t].end = 0xFFFFFFFFu32
            nf = nf + 1u32
        }
        if((feature_bits & 2u32) != 0u32) {
            feats[nf as size_t].tag = 0x746E756Du32
            feats[nf as size_t].value = 1u32
            feats[nf as size_t].start = 0u32
            feats[nf as size_t].end = 0xFFFFFFFFu32
            nf = nf + 1u32
        }
        if((feature_bits & 4u32) != 0u32) {
            feats[nf as size_t].tag = 0x7A65726Fu32
            feats[nf as size_t].value = 1u32
            feats[nf as size_t].start = 0u32
            feats[nf as size_t].end = 0xFFFFFFFFu32
            nf = nf + 1u32
        }
        if((feature_bits & 8u32) != 0u32) {
            feats[nf as size_t].tag = 0x73733031u32
            feats[nf as size_t].value = 1u32
            feats[nf as size_t].start = 0u32
            feats[nf as size_t].end = 0xFFFFFFFFu32
            nf = nf + 1u32
        }
        var shaped : i32 = 0i32
        if(nf > 0u32) {
            shaped = p_hb_shape(font, buf, &raw mut feats[0], nf)
        } else {
            shaped = p_hb_shape(font, buf, null, nf)
        }
        if(shaped == 0i32) {
            p_hb_buffer_destroy(buf)
            p_hb_font_destroy(font)
            p_hb_face_destroy(face)
            p_hb_blob_destroy(blob)
            return 6
        }
        var n = p_hb_buffer_get_length(buf)
        var len : u32 = 0u32
        var info = p_hb_buffer_get_glyph_infos(buf, &raw mut len)
        var pos = p_hb_buffer_get_glyph_positions(buf, &raw mut len)
        if(info == null || pos == null) {
            p_hb_buffer_destroy(buf)
            p_hb_font_destroy(font)
            p_hb_face_destroy(face)
            p_hb_blob_destroy(blob)
            return 7
        }
        var cap = out_count[0]
        if(n > cap) { n = cap }
        var i : u32 = 0u32
        while(i < n) {
            gids[i as size_t] = info[i as size_t].codepoint
            clusters[i as size_t] = info[i as size_t].cluster
            adv[i as size_t] = pos[i as size_t].x_advance
            dx[i as size_t] = pos[i as size_t].x_offset
            dy[i as size_t] = pos[i as size_t].y_offset
            i = i + 1u32
        }
        out_count[0] = n
        p_hb_buffer_destroy(buf)
        p_hb_font_destroy(font)
        p_hb_face_destroy(face)
        p_hb_blob_destroy(blob)
        return 0
    }
}

func ui_ext_fribidi_available() : int {
    comptime if(def.windows) {
        return 0
    } else {
    unsafe {
        if(g_fb_tried) {
            var ready : int = 0
            if(g_fb_handle != null) { ready = 1 }
            return ready
        }
        g_fb_tried = true
        g_fb_handle = dlopen("libfribidi.so.0\0" as *char, SHAPING_RTLD_LAZY)
        if(g_fb_handle == null) { return 0 }
        p_fb_log2vis = dlsym(g_fb_handle, "fribidi_log2vis\0" as *char) as FbLog2VisFn
        if(p_fb_log2vis == null) {
            var _ = dlclose(g_fb_handle)
            g_fb_handle = null
            return 0
        }
        return 1
    }
    }
}

func ui_ext_fribidi_reorder(cps : *u32, count : u32, base_dir : i32,
                            visual : *mut u32, l2v : *mut i32,
                            v2l : *mut i32, levels : *mut u8) : i32 {
    unsafe {
        if(ui_ext_fribidi_available() == 0 || cps == null || visual == null ||
           l2v == null || v2l == null || levels == null) {
            return 1
        }
        var p : i32 = 0i32
        if(base_dir == 1i32) { p = 1i32 }
        var r = p_fb_log2vis(cps, count as i32, &raw mut p, visual, l2v, v2l, levels)
        if(r != 0i32) { return 0 }
        return 2
    }
}

public namespace ui_internal {
// Exact LP64 layout used by the optional HarfBuzz/FriBidi ABI records.
public func shaping_ext_layout_ok() : bool {
    if(sizeof(*void) != 8) { return false }
    if(sizeof(HbGlyphInfo) != 20) { return false }
    if(sizeof(HbGlyphPosition) != 20) { return false }
    if(sizeof(HbFeature) != 16) { return false }
    if(offsetof(HbGlyphInfo, codepoint) != 0) { return false }
    if(offsetof(HbGlyphInfo, mask) != 4) { return false }
    if(offsetof(HbGlyphInfo, cluster) != 8) { return false }
    if(offsetof(HbGlyphPosition, x_advance) != 0) { return false }
    if(offsetof(HbGlyphPosition, y_advance) != 4) { return false }
    if(offsetof(HbGlyphPosition, x_offset) != 8) { return false }
    if(offsetof(HbGlyphPosition, y_offset) != 12) { return false }
    if(offsetof(HbGlyphPosition, var_) != 16) { return false }
    if(offsetof(HbFeature, tag) != 0) { return false }
    if(offsetof(HbFeature, value) != 4) { return false }
    if(offsetof(HbFeature, start) != 8) { return false }
    if(offsetof(HbFeature, end) != 12) { return false }
    return true
}

// Test-only probe of the exact argument-validation return codes (1) without
// dereferencing any caller buffer.
public func shaping_ext_null_args_ok() : bool {
    unsafe {
        var hb = ui_hb_shape(null, 0u32, 0u32, null, 0u32, 0i32, 0i32, 0u32,
                             0u32, null, null, null, null, null, null)
        if(hb != 1) { return false }
        var fb = ui_ext_fribidi_reorder(null, 0u32, 0i32, null, null, null, null)
        if(fb != 1) { return false }
        return true
    }
}
}

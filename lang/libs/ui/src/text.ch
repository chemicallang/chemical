// P1.5b DOM-free, shaping-free text metrics. Fonts are opt-in; this module
using std::string;
using std::vector;
// never links or embeds a font. No rasterization/atlas/kerning yet (P2.2/P2.3).
using std::Option;
using std::Result;
using std::string_view;

@direct_init
public struct TextLayoutMetrics {
    var width : float
    var height : float
    var first_baseline : float
    var last_baseline : float
    var line_gap : float
    var lines : u32
    var truncated : bool
    var cap_height : float
    var x_height : float
}

@direct_init
public struct TextConstraints {
    var max_width : float
    var max_lines : u16
    var wrap : WrapMode
    var overflow : TextOverflow
    var tab_size : u8
    var direction : Direction
}

@direct_init
public struct ShapedGlyph {
    var face : u32
    var glyph_id : u16
    var cluster : u32
    var advance_q : i32
    var x_q : i32
    var y_q : i32
    var flags : u32
    var kind : u8
    var span : u32
    var hash : u64
    var size : float          // resolved per-run size (not the paragraph style)
}

@direct_init
public struct TextRunLine {
    var start : u32
    var count : u32
    var x : float
    var baseline : float
    var width : float
    var byte_start : u32
    var byte_end : u32
}

@direct_init
public struct TextShapeResult {
    var glyphs : vector<ShapedGlyph>
    var lines : vector<TextRunLine>
    var metrics : TextLayoutMetrics
    var truncated : bool

    public func close(&mut self) {
        self.glyphs.release()
        self.lines.release()
    }
}

@direct_init
public struct TextFontFace {
    var font : font::Font
    var path : string
    var face_index : u32
    var hash : u64
    var has_glyf : bool
    var has_cff : bool
    // P2.3c: real face identity from the `name`/`OS/2` tables. `family` is the
    // coarse UI bucket (Ui/Mono/System); `family_name` is the face family.
    var family : FontFamily
    var family_name : string
    var weight : u16
    var italic : bool
}

@direct_init
public struct TextFontSet {
    var faces : vector<TextFontFace>
    var pending : vector<string>
    var primary : u32
    var has_primary : bool
    // Bounded multi-entry shaping/text-layout cache. A single-entry cache
    // thrashes whenever a frame alternates runs (label/body/caption,
    // button/icon/label), which is the normal case. Parallel keys/ages with a
    // `TextShapeResult` per entry avoid a new public cache type.
    var cache_keys : vector<u64>
    var cache_ages : vector<u64>
    var cache_results : vector<TextShapeResult>
    var cache_age : u64
    var cache_hits : u32
    var cache_misses : u32
    var cache_evictions : u32
    var cache_bytes : u64

    public func close(&mut self) {
        self.faces.release()
        self.pending.release()
        var i : size_t = 0u
        unsafe {
            while(i < self.cache_results.size()) {
                self.cache_results.get_ptr(i).close()
                i = i + 1u
            }
        }
        self.cache_keys.release()
        self.cache_ages.release()
        self.cache_results.release()
        self.has_primary = false
        self.primary = 0u32
        self.cache_bytes = 0u64
    }

    // Safe additive methods over the raw TextFontSet pointer surface.
    public func add_path(&mut self, path_text : string_view) : bool {
        return unsafe(ui_internal::text_font_set_add_path(unsafe(self as *mut TextFontSet), path_text))
    }
    public func add_bundle(&mut self, path_text : string_view) : bool {
        return unsafe(ui_internal::text_font_set_add_bundle(unsafe(self as *mut TextFontSet), path_text))
    }
    public func add_pending(&mut self, path_text : string_view) {
        unsafe(ui_internal::text_font_set_add_pending(unsafe(self as *mut TextFontSet), path_text))
    }
    public func face_hash(&self, face : u32) : u64 {
        return unsafe(ui_internal::text_font_set_face_hash(unsafe(self as *mut TextFontSet), face))
    }
    public func pick(&mut self, cp : u32) : TextPick {
        return unsafe(ui_internal::text_font_set_pick(unsafe(self as *mut TextFontSet), cp))
    }
    public func cache_entries(&self) : u32 {
        return unsafe(ui_internal::text_shape_cache_entries(unsafe(self as *mut TextFontSet)))
    }
}

@direct_init
public struct TextPick {
    var found : bool
    var face : u32
    var gid : u16
    var kind : u8              // 1 glyf, 2 CFF/CFF2, 3 color/bitmap, 0 missing
    var font : *mut font::Font
    var hash : u64
    var advance_units : i16
    var upem : u16
}

@direct_init
public struct TextContext {
    internal var font_value : font::Font
    internal var has_font : bool
    internal var fallback_advance_em : float
    internal var font_set : *mut TextFontSet
    internal var shaper_kind : ShaperKind

    // TextContext is intentionally internal/test-constructible in P1.5b.
    public func measure(&self, text : string_view, style : TextStyle, c : TextConstraints) : TextLayoutMetrics {
        return text_measure_impl(self, text, style, c)
    }

    public func set_shaper(&mut self, kind : ShaperKind) { self.shaper_kind = kind }
    public func shaper(&self) : Shaper { return shaper_make(self.shaper_kind) }

    public func measure_rich(&self, spans : &[TextSpan], style : TextStyle, c : TextConstraints) : TextLayoutMetrics {
        if(self.font_set != null) {
            var sh=ui_internal::text_shape_rich(self, spans, style, c)
            var m=sh.metrics
            sh.close()
            return m
        }
        var out = TextLayoutMetrics { width : 0.0f, height : 0.0f, first_baseline : 0.0f,
            last_baseline : 0.0f, line_gap : 0.0f, lines : 0u32, truncated : false,
            cap_height : 0.0f, x_height : 0.0f }
        var i : size_t = 0
        while(i < spans.size()) {
            var span = spans[i]
            var m = text_measure_impl(self, span.text, style, c)
            out.width = out.width + m.width
            if(m.height > out.height) { out.height = m.height }
            if(m.first_baseline > out.first_baseline) { out.first_baseline = m.first_baseline }
            if(m.last_baseline > out.last_baseline) { out.last_baseline = m.last_baseline }
            if(m.line_gap > out.line_gap) { out.line_gap = m.line_gap }
            if(m.lines > out.lines) { out.lines = m.lines }
            if(m.truncated) { out.truncated = true }
            if(m.cap_height > out.cap_height) { out.cap_height = m.cap_height }
            if(m.x_height > out.x_height) { out.x_height = m.x_height }
            i = i + 1u
        }
        return out
    }

    // P2.3c additive rich measure. Font-set contexts shape per-span
    // weight/italic/family/size; single-font contexts fall back to the
    // historical span-sum oracle.
    public func measure_rich_styled(&self, spans : &[RichSpan], style : TextStyle, c : TextConstraints) : TextLayoutMetrics {
        if(self.font_set != null) {
            var sh=ui_internal::text_shape_rich_styled(self, spans, style, c)
            var m=sh.metrics
            sh.close()
            return m
        }
        var out = empty_text_metrics()
        var i : size_t = 0
        while(i < spans.size()) {
            var rs = spans[i]
            var span_style = style
            if(rs.style.weight != style.weight) { span_style.weight = rs.style.weight }
            if(rs.style.italic != style.italic) { span_style.italic = rs.style.italic }
            if(rs.style.family != FontFamily.Ui) { span_style.family = rs.style.family }
            if(rs.style.size > 0.0f) { span_style.size = rs.style.size }
            if(rs.style.line_height > 0.0f) { span_style.line_height = rs.style.line_height }
            if(rs.style.letter_spacing != 0.0f) { span_style.letter_spacing = rs.style.letter_spacing }
            if(rs.style.has_features) { span_style.features = rs.style.features }
            var m = text_measure_impl(self, rs.text, span_style, c)
            out.width = out.width + m.width
            if(m.height > out.height) { out.height = m.height }
            if(m.first_baseline > out.first_baseline) { out.first_baseline = m.first_baseline }
            if(m.last_baseline > out.last_baseline) { out.last_baseline = m.last_baseline }
            if(m.line_gap > out.line_gap) { out.line_gap = m.line_gap }
            if(m.lines > out.lines) { out.lines = m.lines }
            if(m.truncated) { out.truncated = true }
            if(m.cap_height > out.cap_height) { out.cap_height = m.cap_height }
            if(m.x_height > out.x_height) { out.x_height = m.x_height }
            i = i + 1u
        }
        return out
    }
}

// A lightweight handle for measuring text with the frame's font context.
// Obtain one from a ViewBuilder, UiCtx or Painter; it is valid for that
// callback and copies freely. All methods return deterministic fallback
// metrics when no text context is attached.
public struct TextMetrics {
    internal var ctx : *TextContext
    internal var enabled : bool
    public func width(&self, text : string_view, style : TextStyle) : float {
        return self.measure(text, style, 0.0f, WrapMode.NoWrap, 1u16, TextOverflow.Clip).width
    }
    public func measure(&self, text : string_view, style : TextStyle, max_width : float,
                        wrap : WrapMode, max_lines : u16, overflow : TextOverflow) : TextLayoutMetrics {
        var constraints = TextConstraints { max_width : max_width, max_lines : max_lines, wrap : wrap, overflow : overflow, tab_size : style.tab_size, direction : Direction.Ltr }
        if(self.enabled && self.ctx != null) {
            return unsafe(self.ctx.measure(text, style, constraints))
        }
        return ui_internal::text_measure_fallback(text, style, constraints)
    }
}
public namespace ui_internal {
public func empty_text_context() : TextContext {
    return TextContext { font_value : font::Font.make(), has_font : false, fallback_advance_em : 0.5f, font_set : null, shaper_kind : ShaperKind.Builtin }
}

public func text_context_from_font(f : font::Font) : TextContext {
    return TextContext { font_value : f, has_font : true, fallback_advance_em : 0.5f, font_set : null, shaper_kind : ShaperKind.Builtin }
}

public unsafe func text_context_from_set(set : *mut TextFontSet) : TextContext {
    return TextContext { font_value : font::Font.make(), has_font : false, fallback_advance_em : 0.5f, font_set : set, shaper_kind : ShaperKind.Builtin }
}

public func text_font_hash(path_text : string_view, face_index : u32) : u64 {
    var h : u64 = 1469598103934665603u64
    var i : size_t = 0u
    while(i < path_text.size()) {
        h = (h ^ (unsafe(path_text.data()[i]) as u64)) * 1099511628211u64
        i = i + 1u
    }
    h = (h ^ (face_index as u64)) * 1099511628211u64
    return h
}

public func text_font_set_new() : TextFontSet {
    return TextFontSet { faces : vector<TextFontFace>(), pending : vector<string>(), primary : 0u32, has_primary : false,
        cache_keys : vector<u64>(), cache_ages : vector<u64>(), cache_results : vector<TextShapeResult>(), cache_age : 0u64,
        cache_hits : 0u32, cache_misses : 0u32, cache_evictions : 0u32, cache_bytes : 0u64 }
}

func text_name_contains(haystack : string_view, needle : string_view) : bool {
    if(needle.size() == 0u || haystack.size() < needle.size()) { return false }
    var i : size_t = 0u
    while(i + needle.size() <= haystack.size()) {
        var j : size_t = 0u
        var same = true
        while(j < needle.size()) {
            if(unsafe(haystack.data()[i + j]) != unsafe(needle.data()[j])) { same = false; break }
            j = j + 1u
        }
        if(same) { return true }
        i = i + 1u
    }
    return false
}

func text_family_bucket(family_name : string_view, weight : u16, italic : bool) : FontFamily {
    if(text_name_contains(family_name, "Mono") || text_name_contains(family_name, "mono")) { return FontFamily.Mono }
    if(text_name_contains(family_name, "System") || text_name_contains(family_name, "system")) { return FontFamily.System }
    return FontFamily.Ui
}

func text_face_add(set : *mut TextFontSet, fv : font::Font, path_text : string_view) {
    unsafe {
        var h = text_font_hash(path_text, fv.face_index_value() as u32)
        var fname = string(fv.family())
        var fam = text_family_bucket(fname.to_view(), fv.weight(), fv.is_italic())
        var face = TextFontFace { font : fv, path : string(path_text), face_index : fv.face_index_value() as u32,
            hash : h, has_glyf : fv.has_glyf(), has_cff : fv.has_cff(),
            family : fam, family_name : fname, weight : fv.weight(), italic : fv.is_italic() }
        set.faces.push(face)
        if(!set.has_primary) { set.has_primary = true; set.primary = (set.faces.size() - 1u) as u32 }
    }
}

public unsafe func text_font_set_add_path(set : *mut TextFontSet, path_text : string_view) : bool {
    if(set == null || path_text.size() == 0u) { return false }
    var p = path::PathBuf.from(path_text)
    var f = font::Font.from_path(&p.as_path())
    if(f is Result.Err) { return false }
    var Ok(fv) = f else return false
    text_face_add(set, fv, path_text)
    return true
}

// Add a face and, when it is a static sibling of a family bundle, its
// Bold/Italic/BoldItalic variants. Pinned test assets use this so a single
// `Options.font_file` still exposes the real weights/italics for rich runs.
// Missing siblings are ignored; the base face is still added.
public unsafe func text_font_set_add_bundle(set : *mut TextFontSet, path_text : string_view) : bool {
    if(!unsafe(text_font_set_add_path(set, path_text))) { return false }
    var s = string(path_text)
    var stem = s.to_view()
    var suffix = string_view("-Regular.ttf")
    if(stem.size() > suffix.size()) {
        var tail = stem.subview(stem.size() - suffix.size(), stem.size())
        if(tail.equals(&suffix)) {
            var base = stem.subview(0u, stem.size() - suffix.size())
            var names : [3]string_view = ["-Bold.ttf", "-Italic.ttf", "-BoldItalic.ttf"]
            var i : size_t = 0u
            while(i < 3u) {
                var alt = string(base)
                var nv = names[i]
                alt.append_view(&nv)
                var _ = unsafe(text_font_set_add_path(set, alt.to_view()))
                i = i + 1u
            }
        }
    }
    return true
}

public unsafe func text_font_set_add_pending(set : *mut TextFontSet, path_text : string_view) {
    if(set == null || path_text.size() == 0u) { return }
    unsafe { set.pending.push(string(path_text)) }
}

public unsafe func text_font_set_face_font(set : *mut TextFontSet, face : u32) : *mut font::Font {
    unsafe {
        if(set == null || face >= set.faces.size()) { return null }
        return &raw mut set.faces.get_ptr(face as size_t).font
    }
}

public unsafe func text_font_set_face_hash(set : *mut TextFontSet, face : u32) : u64 {
    unsafe {
        if(set == null || face >= set.faces.size()) { return 0u64 }
        return set.faces.get_ptr(face as size_t).hash
    }
}

public unsafe func text_font_set_primary(set : *mut TextFontSet) : *mut font::Font {
    unsafe {
        if(set == null || !set.has_primary || set.primary >= set.faces.size()) { return null }
        return &raw mut set.faces.get_ptr(set.primary as size_t).font
    }
}

func text_missing_pick() : TextPick {
    return TextPick { found : false, face : 0u32, gid : 0u16, kind : 0u8, font : null, hash : 0u64, advance_units : 0i16, upem : 0u16 }
}

func text_weight_units(w : FontWeight) : i32 {
    switch(w) {
        FontWeight.Regular => return 400i32
        FontWeight.Medium => return 500i32
        FontWeight.Semibold => return 600i32
        FontWeight.Bold => return 700i32
        FontWeight.Heavy => return 800i32
    }
    return 400i32
}

func text_face_score(face : *mut TextFontFace, weight : FontWeight, italic : bool,
                     family : FontFamily, family_name : string_view) : i32 {
    unsafe {
    var score : i32 = 0i32
    var fam_ok = false
    if(family == FontFamily.Mono && face.family == FontFamily.Mono) { fam_ok = true }
    else if(family == FontFamily.System && face.family == FontFamily.System) { fam_ok = true }
    else if(family == FontFamily.Ui && (face.family == FontFamily.Ui || face.family == FontFamily.System)) { fam_ok = true }
    if(fam_ok) { score = score + 10000i32 } else { score = score - 20000i32 }
    if(family_name.size() > 0u) {
        if(text_name_contains(face.family_name.to_view(), family_name)) { score = score + 3000i32 }
        else { score = score - 3000i32 }
    }
    if(face.italic == italic) { score = score + 2000i32 } else { score = score - 1000i32 }
    var d : i32 = (face.weight as i32) - text_weight_units(weight)
    if(d < 0i32) { d = 0i32 - d }
    score = score + 1000i32 - d
    if(face.has_glyf) { score = score + 100i32 }
    return score
    }
}

func text_font_set_pick_styled(set : *mut TextFontSet, cp : u32, weight : FontWeight,
                               italic : bool, family : FontFamily, family_name : string_view) : TextPick {
    unsafe {
    if(set == null) { return text_missing_pick() }
    var guard : u32 = 0u32
    while(guard < 16u32) {
        guard = guard + 1u32
        if(set.faces.size() > 0u) {
            var best : i32 = -2000000000i32
            var best_i : size_t = 0u
            var best_gid : u16 = 0u16
            var found_any = false
            var i : size_t = 0u
            while(i < set.faces.size()) {
                var face = set.faces.get_ptr(i)
                var g = face.font.glyph(cp)
                if(g is Result.Ok) {
                    var Ok(gid) = g else return text_missing_pick()
                    if(gid != 0u16) {
                        var score = text_face_score(face, weight, italic, family, family_name)
                        if(!found_any || score > best) { found_any = true; best = score; best_i = i; best_gid = gid }
                    }
                }
                i = i + 1u
            }
            if(found_any) {
                var face = set.faces.get_ptr(best_i)
                var gkind : u8 = 3u8
                if(face.has_glyf) { gkind = 1u8 } else if(face.has_cff) { gkind = 2u8 }
                var pick = TextPick { found : true, face : best_i as u32, gid : best_gid, kind : gkind,
                    font : &raw mut face.font, hash : face.hash, advance_units : 0i16, upem : face.font.em_size() }
                var gm = face.font.glyph_metrics(best_gid)
                if(gm is Result.Ok) { var Ok(m) = gm else return pick; pick.advance_units = m.advance_width }
                return pick
            }
        }
        if(set.pending.size() == 0u) { break }
        var next_view = set.pending.get_ptr(0).to_view()
        var ok = text_font_set_add_path(set, next_view)
        set.pending.remove(0u)
        if(!ok) { continue }
    }
    return text_missing_pick()
    }
}

public unsafe func text_font_set_pick(set : *mut TextFontSet, cp : u32) : TextPick {
    return text_font_set_pick_styled(set, cp, FontWeight.Regular, false, FontFamily.Ui, "")
}
}

@direct_init
struct Utf8Step {
    var cp : u32
    var step : size_t
}

func text_utf8_next(data : *char, len : size_t, pos : size_t) : Utf8Step {
    unsafe {
        if(pos >= len) { return Utf8Step { cp : 0u32, step : 0u } }
        var b0 = data[pos] as u8
        if(b0 < 0x80u8) { return Utf8Step { cp : b0 as u32, step : 1u } }
        if(b0 < 0xC2u8 || b0 > 0xF4u8) { return Utf8Step { cp : 0xFFFDu32, step : 1u } }
        var need : size_t = 0u
        var cp : u32 = 0u32
        if(b0 <= 0xDFu8) { need = 1u; cp = (b0 as u32) & 0x1Fu32 }
        else if(b0 <= 0xEFu8) { need = 2u; cp = (b0 as u32) & 0x0Fu32 }
        else { need = 3u; cp = (b0 as u32) & 0x07u32 }
        if(pos + need >= len) { return Utf8Step { cp : 0xFFFDu32, step : 1u } }
        var i : size_t = 1u
        while(i <= need) {
            var b = (data[pos + i] as u8) as u32
            if(b < 0x80u32 || b > 0xBFu32) { return Utf8Step { cp : 0xFFFDu32, step : 1u } }
            cp = (cp << 6u32) | (b & 0x3Fu32)
            i = i + 1u
        }
        if(need == 2u && cp < 0x800u32) { return Utf8Step { cp : 0xFFFDu32, step : 1u } }
        if(need == 3u && cp < 0x10000u32) { return Utf8Step { cp : 0xFFFDu32, step : 1u } }
        if(cp >= 0xD800u32 && cp <= 0xDFFFu32) { return Utf8Step { cp : 0xFFFDu32, step : 1u } }
        if(cp > 0x10FFFFu32) { return Utf8Step { cp : 0xFFFDu32, step : 1u } }
        return Utf8Step { cp : cp, step : need + 1u }
    }
}

func text_clamp_finite(v : float, fallback : float) : float {
    if(v != v) { return fallback }
    if(v > 1000000.0f || v < -1000000.0f) { return fallback }
    return v
}

func text_advance(ctx : &TextContext, cp : u32, font_size : float, scale : float, fallback : float) : float {
    if(ctx.font_set != null) {
        var pick = unsafe(ui_internal::text_font_set_pick(ctx.font_set, cp))
        if(pick.found && pick.kind == 1u8 && pick.upem > 0u16) {
            return (pick.advance_units as float) * (font_size / (pick.upem as float))
        }
        return fallback
    }
    if(ctx.has_font) {
        var glyph = ctx.font_value.glyph(cp)
        if(glyph is Result.Ok) {
            var Ok(gid) = glyph else return fallback
            var gm = ctx.font_value.glyph_metrics(gid)
            if(gm is Result.Ok) {
                var Ok(m) = gm else return fallback
                return (m.advance_width as float) * scale
            }
        }
    }
    return fallback
}

func text_is_space(cp : u32) : bool { return cp == 0x20u32 || cp == 0x09u32 || cp == 0x0Du32 }

@direct_init
struct TextLineState {
    var line_width : float
    var max_line_width : float
    var lines : u32
    var has_content : bool
    var truncated : bool
}

func text_finish_line(s : &mut TextLineState) {
    if(s.line_width > s.max_line_width) { s.max_line_width = s.line_width }
    s.lines = s.lines + 1u32
    s.line_width = 0.0f
    s.has_content = false
}

func text_measure_impl(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints) : TextLayoutMetrics {
    // Production contexts (headless/GTK) use the P2.3 shaper. Legacy
    // single-font P1.5b oracles keep the old codepoint metric path so the
    // historical text_metrics fixture stays a regression oracle.
    if(ctx.font_set != null) {
        if(ctx.shaper_kind == ShaperKind.Builtin || ctx.shaper_kind == ShaperKind.Fallback) {
            // Metrics-only path: reuse the multi-entry cache without cloning
            // the glyph/line vectors that measurement does not consume.
            return ui_internal::text_measure_cached(ctx, text, style, c)
        }
        var sr=shaper_shape(ctx,text,style,c,0u32)
        if(sr is Result.Ok) {
            var sh:TextShapeResult
            var Ok(v)=sr else return TextLayoutMetrics{width:0.0f,height:0.0f,first_baseline:0.0f,last_baseline:0.0f,line_gap:0.0f,lines:0u32,truncated:false,cap_height:0.0f,x_height:0.0f}
            sh=v; var m=sh.metrics; sh.close(); return m
        }
    }
    var size = text_clamp_finite(style.size, 14.0f)
    if(size <= 0.0f) { size = 14.0f }
    var ratio = text_clamp_finite(style.line_height, 1.2f)
    if(ratio <= 0.0f) { ratio = 1.2f }
    var max_width = text_clamp_finite(c.max_width, 0.0f)
    if(max_width <= 0.0f) { max_width = 0.0f }
    var upem = 0u16
    var ascent_u : i16 = 0
    var descent_u : i16 = 0
    var gap_u : i16 = 0
    var cap_u : i16 = 0
    var x_u : i16 = 0
    if(ctx.has_font) {
        upem = ctx.font_value.em_size()
        ascent_u = ctx.font_value.ascender()
        descent_u = ctx.font_value.descender()
        gap_u = ctx.font_value.line_gap()
        cap_u = ctx.font_value.cap_height()
        x_u = ctx.font_value.x_height()
    }
    var scale = 0.0f
    if(upem > 0u16) { scale = size / (upem as float) }
    var ascent = 0.0f
    var descent = 0.0f
    var line_gap = 0.0f
    if(ascent_u > 0i16) { ascent = (ascent_u as float) * scale }
    if(descent_u < 0i16) { descent = (-(descent_u as i32) as float) * scale }
    if(gap_u > 0i16) { line_gap = (gap_u as float) * scale }
    var cap_height = 0.0f
    var x_height = 0.0f
    if(cap_u > 0i16) { cap_height = (cap_u as float) * scale }
    if(x_u > 0i16) { x_height = (x_u as float) * scale }
    var font_line = ascent + descent + line_gap
    var line_box = size * ratio
    if(!style.exact_line_height && line_box < font_line) { line_box = font_line }
    var first_baseline = ascent
    if(style.exact_line_height || line_box > font_line) { first_baseline = ascent + (line_box - font_line) * 0.5f }
    var fallback = size * ctx.fallback_advance_em
    var data = text.data()
    var len = text.size()
    var i : size_t = 0u
    var word_width = 0.0f
    var space_width = 0.0f
    var has_word = false
    var saw_any = false
    var state = TextLineState { line_width : 0.0f, max_line_width : 0.0f, lines : 0u32,
        has_content : false, truncated : false }
    while(i < len) {
        var u = text_utf8_next(data, len, i)
        var cp = u.cp
        var adv = 0.0f
        if(cp == 0x09u32) {
            var space = text_advance(ctx, 0x20u32, size, scale, fallback)
            var tabs = c.tab_size
            if(tabs == 0u8) { tabs = style.tab_size }
            if(tabs == 0u8) { tabs = 4u8 }
            adv = space * (tabs as float)
        } else {
            adv = text_advance(ctx, cp, size, scale, fallback)
        }
        saw_any = true
        if(cp == 0x0Au32) {
            if(has_word) {
                var add = space_width + word_width
                if(c.wrap != WrapMode.NoWrap && state.has_content && max_width > 0.0f && state.line_width + add > max_width) {
                    text_finish_line(&mut state)
                    if(c.max_lines > 0u16 && state.lines >= c.max_lines as u32) { state.truncated = true; break }
                    state.line_width = word_width
                } else {
                    state.line_width = state.line_width + add
                }
                state.has_content = true
                has_word = false; word_width = 0.0f; space_width = 0.0f
            }
            if(state.has_content) {
                text_finish_line(&mut state)
                if(c.max_lines > 0u16 && state.lines >= c.max_lines as u32) {
                    // There is a newline after this line; mark truncated if more bytes remain.
                    if(i + u.step < len) { state.truncated = true }
                    if(state.truncated) { break }
                }
            }
            i = i + u.step
            continue
        }
        if(text_is_space(cp)) {
            if(has_word) {
                var add = space_width + word_width
                if(c.wrap != WrapMode.NoWrap && state.has_content && max_width > 0.0f && state.line_width + add > max_width) {
                    text_finish_line(&mut state)
                    if(c.max_lines > 0u16 && state.lines >= c.max_lines as u32) { state.truncated = true; break }
                    state.line_width = word_width
                } else {
                    state.line_width = state.line_width + add
                }
                state.has_content = true
                has_word = false; word_width = 0.0f; space_width = 0.0f
            }
            space_width = space_width + adv
        } else {
            word_width = word_width + adv
            has_word = true
        }
        i = i + u.step
    }
    if(has_word && !state.truncated) {
        var add = space_width + word_width
        if(c.wrap != WrapMode.NoWrap && state.has_content && max_width > 0.0f && state.line_width + add > max_width) {
            text_finish_line(&mut state)
            if(c.max_lines == 0u16 || state.lines < c.max_lines as u32) { state.line_width = word_width }
            else { state.truncated = true }
        } else {
            state.line_width = state.line_width + add
        }
        state.has_content = true
    }
    if(state.has_content && !state.truncated) { text_finish_line(&mut state) }
    if(state.truncated && state.lines == 0u32) {
        // A single truncated line still has a visible line.
        state.lines = 1u32
    }
    var height = 0.0f
    if(state.lines > 0u32) { height = line_box * (state.lines as float) }
    var last = 0.0f
    if(state.lines > 0u32) { last = first_baseline + line_box * ((state.lines - 1u32) as float) }
    var width = state.max_line_width
    if(state.lines == 0u32) { width = 0.0f }
    return TextLayoutMetrics {
        width : width,
        height : height,
        first_baseline : first_baseline,
        last_baseline : last,
        line_gap : line_gap,
        lines : state.lines,
        truncated : state.truncated,
        cap_height : cap_height,
        x_height : x_height
    }
}

func empty_text_metrics() : TextLayoutMetrics {
    return TextLayoutMetrics { width : 0.0f, height : 0.0f, first_baseline : 0.0f,
        last_baseline : 0.0f, line_gap : 0.0f, lines : 0u32, truncated : false,
        cap_height : 0.0f, x_height : 0.0f }
}

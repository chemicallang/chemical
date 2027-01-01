// P2.3a shaping: Latin/combining clusters, cmap/hmtx/kern-0, deterministic 1/64 px.
// No GSUB/GPOS ligatures, Arabic/Indic shaping, or bidi; those are P2.5/P2.6.
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_internal {

@direct_init
struct TextClusterRec {
    var byte_start : u32
    var byte_end : u32
    var cp : u32
    var glyph_start : u32
    var glyph_count : u32
    var width_q : i32
    var break_after : bool
    var no_break : bool
    var space : bool
    var newline : bool
    var span : u32
    var style : TextStyle
}

func text_shape_key(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints) : u64 {
    unsafe {
    var h : u64 = 1469598103934665603u64
    var i : size_t = 0u
    while(i < text.size()) { h = (h ^ (text.data()[i] as u64)) * 1099511628211u64; i = i + 1u }
    h = (h ^ (ctx.font_set as u64)) * 1099511628211u64
    h = (h ^ (f32_bits(style.size) as u64)) * 1099511628211u64
    h = (h ^ ((style.weight as u64) << 1u)) * 1099511628211u64
    h = (h ^ (style.family as u64)) * 1099511628211u64
    h = (h ^ (f32_bits(style.line_height) as u64)) * 1099511628211u64
    h = (h ^ (f32_bits(style.letter_spacing) as u64)) * 1099511628211u64
    h = (h ^ (style.italic as u64)) * 1099511628211u64
    h = (h ^ (style.exact_line_height as u64)) * 1099511628211u64
    h = (h ^ (style.features.ligatures as u64)) * 1099511628211u64
    h = (h ^ (style.features.tabular_numbers as u64)) * 1099511628211u64
    h = (h ^ (style.features.slashed_zero as u64)) * 1099511628211u64
    h = (h ^ (style.features.stylistic_set as u64)) * 1099511628211u64
    var fi : size_t = 0u
    while(fi < style.family_name.size()) { h = (h ^ (style.family_name.data()[fi] as u64)) * 1099511628211u64; fi = fi + 1u }
    h = (h ^ (c.max_width as u64)) * 1099511628211u64
    h = (h ^ (c.max_lines as u64)) * 1099511628211u64
    h = (h ^ (c.wrap as u64)) * 1099511628211u64
    h = (h ^ (c.overflow as u64)) * 1099511628211u64
    h = (h ^ (c.tab_size as u64)) * 1099511628211u64
    h = (h ^ (c.direction as u64)) * 1099511628211u64
    return h
    }
}

func text_shape_clone_parts(glyphs : &vector<ShapedGlyph>, lines : &vector<TextRunLine>, metrics : TextLayoutMetrics, truncated : bool) : TextShapeResult {
    var out=TextShapeResult { glyphs:vector<ShapedGlyph>(), lines:vector<TextRunLine>(), metrics:metrics, truncated:truncated }
    out.glyphs.reserve(glyphs.size())
    out.lines.reserve(lines.size())
    var i:size_t=0u
    while(i<glyphs.size()){out.glyphs.push(unsafe(glyphs.get_ptr(i)[0]));i=i+1u}
    i=0u
    while(i<lines.size()){out.lines.push(unsafe(lines.get_ptr(i)[0]));i=i+1u}
    return out
}

func text_shape_clone(src : &TextShapeResult) : TextShapeResult {
    return text_shape_clone_parts(&src.glyphs,&src.lines,src.metrics,src.truncated)
}

// Bounded LRU. Wrapped text measurement creates many substring candidates per
// frame (headings, descriptions, truncated labels); 64 entries thrashed and
// re-shaped nearly every string on large Canvas views. 2048 entries / 8 MiB
// keeps a whole screen's measurement set warm while still bounded.
const TEXT_SHAPE_CACHE_MAX_ENTRIES : size_t = 2048u
const TEXT_SHAPE_CACHE_MAX_BYTES : u64 = 8388608u64

func text_shape_cache_find(set : *mut TextFontSet, key : u64) : i32 {
    unsafe {
        var i : size_t = 0u
        while(i < set.cache_keys.size()) {
            if(set.cache_keys.get_ptr(i)[0] == key) {
                set.cache_age = set.cache_age + 1u64
                set.cache_ages.get_ptr(i)[0] = set.cache_age
                set.cache_hits = set.cache_hits + 1u32
                return i as i32
            }
            i = i + 1u
        }
    }
    return -1i32
}

func text_shape_cache_evict(set : *mut TextFontSet) {
    unsafe {
        if(set.cache_keys.size() == 0u) { return }
        var victim : size_t = 0u
        var i : size_t = 1u
        while(i < set.cache_keys.size()) {
            if(set.cache_ages.get_ptr(i)[0] < set.cache_ages.get_ptr(victim)[0]) { victim = i }
            i = i + 1u
        }
        var e = set.cache_results.get_ptr(victim)
        var bytes = (e.glyphs.size() as u64) * 32u64 + (e.lines.size() as u64) * 24u64
        if(bytes <= set.cache_bytes) { set.cache_bytes = set.cache_bytes - bytes } else { set.cache_bytes = 0u64 }
        e.close()
        set.cache_keys.erase(victim)
        set.cache_ages.erase(victim)
        set.cache_results.erase(victim)
        set.cache_evictions = set.cache_evictions + 1u32
    }
}

public unsafe func text_shape_cache_entries(set : *mut TextFontSet) : u32 {
    if(set == null) { return 0u32 }
    unsafe { return set.cache_keys.size() as u32 }
}

func text_shape_cache_put(set : *mut TextFontSet, key : u64, glyphs : &vector<ShapedGlyph>,
                          lines : &vector<TextRunLine>, metrics : TextLayoutMetrics, truncated : bool) {
    unsafe {
        var bytes = (glyphs.size() as u64) * 32u64 + (lines.size() as u64) * 24u64
        if(bytes > TEXT_SHAPE_CACHE_MAX_BYTES) { set.cache_misses = set.cache_misses + 1u32; return }
        while(set.cache_keys.size() >= TEXT_SHAPE_CACHE_MAX_ENTRIES ||
              set.cache_bytes + bytes > TEXT_SHAPE_CACHE_MAX_BYTES) {
            if(set.cache_keys.size() == 0u) { break }
            text_shape_cache_evict(set)
        }
        set.cache_age = set.cache_age + 1u64
        set.cache_keys.push(key)
        set.cache_ages.push(set.cache_age)
        set.cache_results.push(TextShapeResult { glyphs : vector<ShapedGlyph>(),
            lines : vector<TextRunLine>(), metrics : metrics, truncated : truncated })
        var e = set.cache_results.get_ptr(set.cache_results.size() - 1u)
        e.glyphs.reserve(glyphs.size())
        e.lines.reserve(lines.size())
        var i : size_t = 0u
        while(i < glyphs.size()) { e.glyphs.push(unsafe(glyphs.get_ptr(i)[0])); i = i + 1u }
        i = 0u
        while(i < lines.size()) { e.lines.push(unsafe(lines.get_ptr(i)[0])); i = i + 1u }
        set.cache_bytes = set.cache_bytes + bytes
        set.cache_misses = set.cache_misses + 1u32
    }
}

// Metrics-only lookup used by layout. A hit returns the cached metrics without
// cloning glyph/line storage; a miss shapes once and populates the cache.
public func text_measure_cached(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints) : TextLayoutMetrics {
    unsafe {
        if(ctx.font_set != null && text.size() <= 8192u) {
            var key = text_shape_key(ctx,text,style,c)
            var hit = text_shape_cache_find(ctx.font_set,key)
            if(hit >= 0i32) { return ctx.font_set.cache_results.get_ptr(hit as size_t).metrics }
        }
    }
    var sh = text_shape_run(ctx,text,style,c)
    var m = sh.metrics
    sh.close()
    return m
}

func text_combining(cp : u32) : bool {
    if(cp >= 0x0300u32 && cp <= 0x036Fu32) { return true }
    if(cp >= 0x1AB0u32 && cp <= 0x1AFFu32) { return true }
    if(cp >= 0x1DC0u32 && cp <= 0x1DFFu32) { return true }
    if(cp >= 0x20D0u32 && cp <= 0x20FFu32) { return true }
    if(cp >= 0xFE00u32 && cp <= 0xFE0Fu32) { return true }
    if(cp >= 0xFE20u32 && cp <= 0xFE2Fu32) { return true }
    if(cp >= 0xE0100u32 && cp <= 0xE01EFu32) { return true }
    return false
}
func text_cjk(cp : u32) : bool {
    return (cp >= 0x3400u32 && cp <= 0x4DBFu32) || (cp >= 0x4E00u32 && cp <= 0x9FFFu32) ||
           (cp >= 0xF900u32 && cp <= 0xFAFFu32) || (cp >= 0x20000u32 && cp <= 0x2FA1Fu32)
}
func text_no_break(cp : u32) : bool { return cp == 0x00A0u32 || cp == 0x202Fu32 }
func text_is_hyphen(cp : u32) : bool { return cp == 0x002Du32 || cp == 0x2010u32 || cp == 0x2011u32 }
// LF and CR terminate a line; a CRLF pair is one terminator. They are control
// characters, never painted glyphs.
func text_is_line_terminator(cp : u32) : bool { return cp == 0x0Au32 || cp == 0x0Du32 }
func text_q(v : float) : i32 { return (v * 64.0f + 0.5f) as i32 }

func text_pick_ctx(ctx : &TextContext, cp : u32, style : TextStyle) : TextPick {
    unsafe {
    if(ctx.font_set != null) { return text_font_set_pick_styled(ctx.font_set, cp, style.weight, style.italic, style.family, style.family_name) }
    if(ctx.has_font) {
        var g = ctx.font_value.glyph(cp)
        if(g is Result.Ok) {
            var Ok(gid) = g else return TextPick { found:false, face:0u32, gid:0u16, kind:0u8, font:null, hash:0u64, advance_units:0i16, upem:ctx.font_value.em_size() }
            var gm = ctx.font_value.glyph_metrics(gid)
            var adv : i16 = 0i16
            if(gm is Result.Ok) { var Ok(m)=gm else return TextPick { found:false, face:0u32, gid:gid, kind:1u8, font:unsafe(&raw mut ctx.font_value), hash:0u64, advance_units:0i16, upem:ctx.font_value.em_size() }; adv=m.advance_width }
            return TextPick { found:true, face:0u32, gid:gid, kind:1u8, font:unsafe(&raw mut ctx.font_value), hash:0u64, advance_units:adv, upem:ctx.font_value.em_size() }
        }
    }
    return TextPick { found:false, face:0u32, gid:0u16, kind:0u8, font:null, hash:0u64, advance_units:0i16, upem:0u16 }
    }
}

func text_pick_family(ctx : &TextContext, pick : TextPick) : FontFamily {
    unsafe {
        if(ctx.font_set == null || !pick.found) { return FontFamily.Ui }
        if(pick.face >= ctx.font_set.faces.size()) { return FontFamily.Ui }
        return ctx.font_set.faces.get_ptr(pick.face as size_t).family
    }
}

// Fixed advance for one base glyph in a Code (monospace) run. A loaded mono
// face supplies its real advance; otherwise synthesize 0.6em so indentation
// and token columns still line up even without a bundled mono fallback.
func text_fixed_advance_q(ctx : &TextContext, pick : TextPick, size : float) : i32 {
    var s = size
    if(s <= 0.0f || s != s) { s = 14.0f }
    if(pick.found && pick.kind == 1u8 && pick.upem > 0u16 && text_pick_family(ctx, pick) == FontFamily.Mono) {
        return text_q((pick.advance_units as float) * s / (pick.upem as float))
    }
    return text_q(s * 0.6f)
}

// Letter spacing is stored in em, like the theme tokens (`-0.01em`).
func text_letter_spacing_q(style : TextStyle, size : float) : i32 {
    var s = size
    if(s <= 0.0f || s != s) { s = 14.0f }
    var ls = style.letter_spacing
    if(ls == 0.0f || ls != ls) { return 0i32 }
    return text_q(ls * s)
}

func text_line_geometry(ctx : &TextContext, size : float, ratio : float, exact : bool) : [5]float {
    unsafe {
    var upem : u16 = 0u16
    var ascent_u : i16 = 0i16; var descent_u : i16 = 0i16; var gap_u : i16 = 0i16
    var cap_u : i16 = 0i16; var x_u : i16 = 0i16
    if(ctx.font_set != null) {
        var pf=text_font_set_primary(ctx.font_set)
        if(pf != null) { unsafe { upem=pf.em_size(); ascent_u=pf.ascender(); descent_u=pf.descender(); gap_u=pf.line_gap(); cap_u=pf.cap_height(); x_u=pf.x_height() } }
    } else if(ctx.has_font) {
        upem=ctx.font_value.em_size(); ascent_u=ctx.font_value.ascender(); descent_u=ctx.font_value.descender()
        gap_u=ctx.font_value.line_gap(); cap_u=ctx.font_value.cap_height(); x_u=ctx.font_value.x_height()
    }
    var scale=0.0f; if(upem>0u16){scale=size/(upem as float)}
    var ascent=0.0f; var descent=0.0f; var gap=0.0f; var cap=0.0f; var xh=0.0f
    if(ascent_u>0i16){ascent=(ascent_u as float)*scale}
    if(descent_u<0i16){descent=(-(descent_u as i32) as float)*scale}
    if(gap_u>0i16){gap=(gap_u as float)*scale}
    if(cap_u>0i16){cap=(cap_u as float)*scale}
    if(x_u>0i16){xh=(x_u as float)*scale}
    var font_line=ascent+descent+gap
    var box=size*ratio
    if(!exact && box<font_line){box=font_line}
    var first=ascent+(box-font_line)*0.5f
    return [first, box, cap, xh, gap]
    }
}

func text_shape_clusters(ctx : &TextContext, text : string_view, style : TextStyle) : vector<TextClusterRec> {
    unsafe {
    var clusters=vector<TextClusterRec>()
    var bind_next=false
    var data=text.data(); var len=text.size(); var i:size_t=0u
    while(i<len) {
        var u=text_utf8_next(data,len,i)
        if(u.step==0u){break}
        var cluster_start=i as u32
        var cp=u.cp
        var j=i+u.step
        while(j<len){var n=text_utf8_next(data,len,j);if(n.step==0u){break};if(text_combining(n.cp)){j=j+n.step}else{break}}
        var pick=text_pick_ctx(ctx,cp,style)
        var face=pick.face; var hash=pick.hash; var gid=pick.gid; var kind=pick.kind
        if(!pick.found) { gid=0u16; kind=4u8 } else if(kind!=1u8) { gid=0u16 }
        var adv_units:i32=0i32
        if(pick.found && kind==1u8 && pick.upem>0u16) { adv_units=pick.advance_units as i32 }
        var width_q:i32=0i32
        if(style.family==FontFamily.Mono) { width_q=text_fixed_advance_q(ctx,pick,style.size) }
        else if(adv_units!=0i32) { width_q=text_q((adv_units as float)*style.size/(pick.upem as float)) }
        if(width_q<=0) { width_q=text_q(style.size*0.5f) }
        if(!text_is_line_terminator(cp)) { width_q=width_q+text_letter_spacing_q(style,style.size) }
        var break_after=text_is_space(cp) || text_is_hyphen(cp) || text_cjk(cp)
        if(text_no_break(cp)) { break_after=false }
        clusters.push(TextClusterRec { byte_start:cluster_start, byte_end:j as u32, cp:cp,
            glyph_start:clusters.size() as u32, glyph_count:1u32, width_q:width_q,
            break_after:break_after, no_break:text_no_break(cp)||bind_next, space:text_is_space(cp), newline:text_is_line_terminator(cp),
            span:0u32, style:style })
        if(text_no_break(cp)) { bind_next=true } else if(text_is_space(cp)) { bind_next=false }
        i=j
    }
    return clusters
    }
}

public func text_shape_run(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints) : TextShapeResult {
    unsafe {
    var cache_key : u64 = 0u64
    if(ctx.font_set != null && text.size() <= 8192u) {
        cache_key=text_shape_key(ctx,text,style,c)
        var hit=text_shape_cache_find(ctx.font_set,cache_key)
        if(hit >= 0i32) {
            var e=ctx.font_set.cache_results.get_ptr(hit as size_t)
            return text_shape_clone_parts(&e.glyphs,&e.lines,e.metrics,e.truncated)
        }
    }
    var size=style.size; if(size<=0.0f||size!=size){size=14.0f}
    var ratio=style.line_height; if(ratio<=0.0f||ratio!=ratio){ratio=1.2f}
    var geom=text_line_geometry(ctx,size,ratio,style.exact_line_height)
    var first_baseline=geom[0]; var line_box=geom[1]; var cap_h=geom[2]; var x_h=geom[3]; var gap=geom[4]
    var clusters=text_shape_clusters(ctx,text,style)
    var glyphs=vector<ShapedGlyph>()
    var out=TextShapeResult { glyphs:vector<ShapedGlyph>(), lines:vector<TextRunLine>(), metrics:TextLayoutMetrics { width:0.0f,height:0.0f,first_baseline:first_baseline,last_baseline:first_baseline,line_gap:gap,lines:0u32,truncated:false,cap_height:cap_h,x_height:x_h }, truncated:false }
    // Shape each cluster; combining marks share the base face and follow it.
    var idx:size_t=0u
    while(idx<clusters.size()) {
        var cl=clusters.get_ptr(idx)
        var data=text.data(); var len=text.size()
        var u=text_utf8_next(data,len,cl.byte_start as size_t)
        var pick=text_pick_ctx(ctx,u.cp,style)
        var face=pick.face; var hash=pick.hash; var base_gid=pick.gid; var kind=pick.kind
        if(!pick.found) { base_gid=0u16; kind=4u8 } else if(kind!=1u8) { base_gid=0u16 }
        var face_font=pick.font
        if(face_font==null) { face_font=text_font_set_primary(ctx.font_set) }
        var cstart=glyphs.size() as u32
        if(cl.newline) {
            // A line terminator owns no glyph: painting its gid-0 fallback is
            // the tofu box. Line breaking consumes the cluster instead.
            cl.glyph_start=cstart; cl.glyph_count=0u32; cl.width_q=0i32
            idx=idx+1u
            continue
        }
        var cp_pos=cl.byte_start as size_t
        var first_glyph=true
        while(cp_pos < cl.byte_end as size_t) {
            var cu=text_utf8_next(data,len,cp_pos)
            var gid=base_gid
            if(!first_glyph && face_font!=null) {
                var g=unsafe(face_font.glyph(cu.cp))
                if(g is Result.Ok) { switch(g){Ok(v)=>{gid=v}Err(e)=>{gid=0u16}} } else { gid=0u16 }
            }
            var advance_q:i32=0i32
            if(face_font!=null) {
                var gm=unsafe(face_font.glyph_metrics(gid))
                if(gm is Result.Ok) {
                    var Ok(m)=gm else return out 
                    var kern:i16=0i16
                    if(glyphs.size()>0) {
                        var prev=glyphs.get_ptr(glyphs.size()-1u)
                        if(prev.face==face && prev.hash==hash) { kern=unsafe(face_font.kern(prev.glyph_id,gid)) }
                    }
                    if(first_glyph || gid!=0u16) {
                        if(pick.upem > 0u16) { advance_q=text_q(((m.advance_width as i32)+(kern as i32)) as float*size/(pick.upem as float)) }
                    }
                }
            }
            if(style.family==FontFamily.Mono && first_glyph) { advance_q=text_fixed_advance_q(ctx,pick,size) }
            if(advance_q<=0 && first_glyph) { advance_q=text_q(size*0.5f) }
            if(first_glyph) { advance_q=advance_q+text_letter_spacing_q(style,size) }
            var flags:u32=1u32; if(kind==1u8){flags=0u32}
            if(text_is_space(cu.cp)){flags=flags|2u32}
            glyphs.push(ShapedGlyph { face:face, glyph_id:gid, cluster:cl.byte_start,
                advance_q:advance_q, x_q:0i32, y_q:0i32, flags:flags, kind:kind, span:0u32, hash:hash, size:size })
            first_glyph=false
            cp_pos=cp_pos+cu.step
        }
        cl.glyph_start=cstart; cl.glyph_count=(glyphs.size() as u32)-cstart
        var wq:i32=0i32; var gi:size_t=cstart as size_t
        while(gi<glyphs.size()){wq=wq+glyphs.get_ptr(gi).advance_q;gi=gi+1u}
        cl.width_q=wq
        idx=idx+1u
    }
    // Greedy line breaking over clusters. Break opportunities are spaces,
    // hyphens, CJK boundaries; long words hard-break at the cluster.
    var max_w=text_clamp_finite(c.max_width,0.0f)
    var max_q:i32=0i32; if(max_w>0.0f){max_q=text_q(max_w)}
    var wrap=c.wrap
    var line_start:size_t=0u; var line_count:u32=0u32
    var max_lines=c.max_lines
    var nowrap_overflow=false
    // A line terminator ends the current line and the next segment starts a
    // new one, even when that segment is empty: "a\n" has two line boxes and
    // "a\n\nb" has three. CRLF is a single terminator. Empty text is the one
    // exception and keeps the zero-line metric.
    var pending_line:bool=false
    while(line_start<clusters.size() || pending_line) {
        var at_end:bool=line_start>=clusters.size()
        if(max_lines>0u16 && line_count>=max_lines as u32) {
            // A trailing empty line cut by max_lines is not content worth an
            // ellipsis; only text that remains is reported as truncated.
            if(!at_end) { out.truncated=true }
            break
        }
        var line_end=line_start; var width_q=0i32; var last_ok:size_t=line_start
        var first_cluster=true
        var hard_truncated=false
        while(line_end<clusters.size()) {
            var cl=clusters.get_ptr(line_end)
            if(cl.newline) { break }
            var next_w=width_q+cl.width_q
            if(wrap!=WrapMode.NoWrap && max_q>0 && !first_cluster && next_w>max_q) {
                // A trailing space may hang past the measure at a soft wrap
                // opportunity; it must not itself force the previous word onto
                // the next line. Keep consuming spaces and break when the next
                // non-space cluster arrives, then trim the space at line end.
                if(cl.space) {
                    width_q=next_w
                    if(cl.break_after) { last_ok=line_end+1u }
                    line_end=line_end+1u
                    first_cluster=false
                    continue
                }
                if(cl.no_break || (line_end>line_start && clusters.get_ptr(line_end-1u).no_break)) {
                    width_q=next_w; line_end=line_end+1u; first_cluster=false; continue
                }
                if(last_ok>line_start){line_end=last_ok}
                break
            }
            // NoWrap has one line per explicit newline, but it still has to
            // stop at the box width: keep the clusters that fit and mark the
            // line truncated so the ellipsis (if requested) is appended.
            if(wrap==WrapMode.NoWrap && c.overflow==TextOverflow.Ellipsis && max_q>0 && !first_cluster && next_w>max_q) { hard_truncated=true; break }
            width_q=next_w
            if(cl.break_after) { last_ok=line_end+1u }
            line_end=line_end+1u
            first_cluster=false
        }
        if(line_end==line_start && !at_end && !clusters.get_ptr(line_start).newline) { line_end=line_start+1u }
        // Keep trailing spaces at the end of a run: runs are shaped
        // independently, so trimming here glues adjacent runs together
        // ("struct" + " " + "Greeting"). Line layout trims at a line end.
        var at_run_end = line_end >= clusters.size()
        var ended_newline = line_end>line_start && clusters.get_ptr(line_end-1u).newline
        var trim_end=line_end
        if(!at_run_end || ended_newline) {
            while(trim_end>line_start && clusters.get_ptr(trim_end-1u).space) { trim_end=trim_end-1u }
        }
        var glyph_start:u32=0u32; var glyph_end:u32=0u32
        if(line_start<clusters.size()){glyph_start=clusters.get_ptr(line_start).glyph_start} else { glyph_start=glyphs.size() as u32 }
        if(trim_end>line_start){
            var lc=clusters.get_ptr(trim_end-1u); glyph_end=lc.glyph_start+lc.glyph_count
        }
        var line_glyphs:size_t=glyph_start as size_t
        var trim_q:i32=0i32
        while(line_glyphs<glyph_end as size_t && line_glyphs<glyphs.size()) { trim_q=trim_q+glyphs.get_ptr(line_glyphs).advance_q; line_glyphs=line_glyphs+1u }
        var line_w=trim_q as float/64.0f
        var byte_start:u32=text.size() as u32
        if(line_start<clusters.size()){byte_start=clusters.get_ptr(line_start).byte_start}
        var byte_end:u32=byte_start
        if(line_end>line_start){byte_end=clusters.get_ptr(line_end-1u).byte_end}
        out.lines.push(TextRunLine { start:glyph_start,count:glyph_end-glyph_start,x:0.0f,
            baseline:first_baseline+(line_count as float)*line_box,width:line_w,
            byte_start:byte_start, byte_end:byte_end })
        if(line_w>out.metrics.width){out.metrics.width=line_w}
        line_count=line_count+1u32
        if(hard_truncated) { out.truncated=true; nowrap_overflow=true }
        if(at_end) { pending_line=false; break }
        if(line_end<clusters.size() && clusters.get_ptr(line_end).newline) {
            line_start=line_end+1u
            if(clusters.get_ptr(line_end).cp==0x0Du32 && line_start<clusters.size() && clusters.get_ptr(line_start).cp==0x0Au32) { line_start=line_start+1u }
            pending_line=line_start>=clusters.size()
        } else {
            line_start=line_end
            pending_line=false
        }
        if(hard_truncated) { break }
    }
    if(out.truncated && c.overflow == TextOverflow.Ellipsis && out.lines.size() > 0u) {
        var ep=text_pick_ctx(ctx,0x2026u32,style)
        var eface=ep.face; var ehash=ep.hash; var egid=ep.gid
        if(!ep.found || ep.kind != 1u8) { egid=0u16; eface=0u32; ehash=0u64 }
        var eadv:i32=0i32
        if(style.family==FontFamily.Mono) { eadv=text_fixed_advance_q(ctx,ep,size) }
        else if(ep.found && ep.kind==1u8 && ep.upem>0u16) { eadv=text_q((ep.advance_units as float)*size/(ep.upem as float)) }
        if(eadv<=0){eadv=text_q(size*0.5f)}
        var li=out.lines.size()-1u
        var last=out.lines.get_ptr(li)
        var keep=last.start+last.count
        // A NoWrap line is cut at the box width, so make room for the
        // ellipsis instead of painting it past the box.
        if(nowrap_overflow && max_q>0i32) {
            var wq:i32=0i32
            var wi:size_t=last.start as size_t
            while(wi<keep as size_t && wi<glyphs.size()){wq=wq+glyphs.get_ptr(wi).advance_q;wi=wi+1u}
            while(keep>last.start && wq+eadv>max_q) {
                keep=keep-1u
                wq=wq-glyphs.get_ptr(keep as size_t).advance_q
            }
            last.width=(wq as float)/64.0f
        }
        var kept=vector<ShapedGlyph>()
        var ki:size_t=0u
        while(ki<keep as size_t && ki<glyphs.size()){kept.push(glyphs.get_ptr(ki)[0]);ki=ki+1u}
        kept.push(ShapedGlyph { face:eface, glyph_id:egid, cluster:0u32, advance_q:eadv, x_q:0i32, y_q:0i32, flags:0u32, kind:ep.kind, span:0u32, hash:ehash, size:size })
        glyphs=kept
        last.count=(glyphs.size() as u32)-last.start
        last.width=last.width+(eadv as float)/64.0f
        if(last.width>out.metrics.width){out.metrics.width=last.width}
        if(nowrap_overflow) {
            var mw=0.0f; var lj:size_t=0u
            while(lj<out.lines.size()){var lw=out.lines.get_ptr(lj).width;if(lw>mw){mw=lw};lj=lj+1u}
            out.metrics.width=mw
        }
    }
    // A whitespace-only/empty run still has a deterministic zero-line metric.
    out.metrics.lines=line_count
    out.metrics.height=(line_count as float)*line_box
    out.metrics.last_baseline=first_baseline+((line_count as float)-1.0f)*line_box
    if(line_count==0u32){out.metrics.last_baseline=first_baseline}
    out.metrics.truncated=out.truncated
    out.glyphs=glyphs
    if(ctx.font_set != null && text.size() <= 8192u) {
        text_shape_cache_put(ctx.font_set,cache_key,&out.glyphs,&out.lines,out.metrics,out.truncated)
    }
    return out
    }
}

func text_rich_resolve_style(base : TextStyle, rs : RichStyle) : TextStyle {
    var s = base
    // Regular/Ui are the inherit sentinels: a span built by
    // `rich_style_inherit()` keeps the paragraph role's weight and face
    // (Code stays mono, BodyStrong stays semibold). An explicit non-default
    // weight/family still overrides.
    if(rs.weight != FontWeight.Regular) { s.weight = rs.weight }
    s.italic = rs.italic
    if(rs.family != FontFamily.Ui) { s.family = rs.family }
    if(rs.family_name.size() > 0u) { s.family_name = rs.family_name }
    if(rs.size > 0.0f) { s.size = rs.size }
    if(rs.line_height > 0.0f) { s.line_height = rs.line_height }
    if(rs.letter_spacing != 0.0f) { s.letter_spacing = rs.letter_spacing }
    if(rs.has_features) { s.features = rs.features }
    return s
}

func text_rich_hash_bytes(h_in : u64, text : string_view) : u64 {
    unsafe {
    var h = h_in
    var i : size_t = 0u
    while(i < text.size()) { h = (h ^ (text.data()[i] as u64)) * 1099511628211u64; i = i + 1u }
    return h
    }
}

func text_rich_hash_style(h_in : u64, st : TextStyle) : u64 {
    unsafe {
    var h = h_in
    h = (h ^ (st.weight as u64)) * 1099511628211u64
    h = (h ^ (st.italic as u64)) * 1099511628211u64
    h = (h ^ (st.family as u64)) * 1099511628211u64
    h = (h ^ (f32_bits(st.size) as u64)) * 1099511628211u64
    h = (h ^ (f32_bits(st.line_height) as u64)) * 1099511628211u64
    h = (h ^ (f32_bits(st.letter_spacing) as u64)) * 1099511628211u64
    h = (h ^ (st.exact_line_height as u64)) * 1099511628211u64
    h = (h ^ (st.features.ligatures as u64)) * 1099511628211u64
    h = (h ^ (st.features.tabular_numbers as u64)) * 1099511628211u64
    h = (h ^ (st.features.slashed_zero as u64)) * 1099511628211u64
    h = (h ^ (st.features.stylistic_set as u64)) * 1099511628211u64
    h = text_rich_hash_bytes(h, st.family_name)
    return h
    }
}

func text_shape_key_rich(ctx : &TextContext, spans : &[RichSpan], base : TextStyle, c : TextConstraints) : u64 {
    var h : u64 = 1469598103934665603u64
    h = (h ^ 0x9E3779B97F4A7C15u64) * 1099511628211u64
    h = (h ^ (ctx.font_set as u64)) * 1099511628211u64
    h = text_rich_hash_style(h, base)
    h = (h ^ (f32_bits(c.max_width) as u64)) * 1099511628211u64
    h = (h ^ (c.max_lines as u64)) * 1099511628211u64
    h = (h ^ (c.wrap as u64)) * 1099511628211u64
    h = (h ^ (c.overflow as u64)) * 1099511628211u64
    h = (h ^ (c.tab_size as u64)) * 1099511628211u64
    h = (h ^ (c.direction as u64)) * 1099511628211u64
    var i : size_t = 0u
    while(i < spans.size()) {
        var sp = spans[i]
        h = text_rich_hash_bytes(h, sp.text)
        h = (h ^ 0xFFFFFFFFFFFFFFFFu64) * 1099511628211u64
        var st = text_rich_resolve_style(base, sp.style)
        h = text_rich_hash_style(h, st)
        h = (h ^ (sp.background as u64)) * 1099511628211u64
        h = (h ^ (sp.decoration as u64)) * 1099511628211u64
        i = i + 1u
    }
    return h
}

// Raw font line geometry: [ascent, descent, gap, line_box, cap, x_height].
func text_line_metrics(ctx : &TextContext, size : float, ratio : float) : [6]float {
    unsafe {
    var upem : u16 = 0u16
    var ascent_u : i16 = 0i16; var descent_u : i16 = 0i16; var gap_u : i16 = 0i16
    var cap_u : i16 = 0i16; var x_u : i16 = 0i16
    if(ctx.font_set != null) {
        var pf=text_font_set_primary(ctx.font_set)
        if(pf != null) { upem=pf.em_size(); ascent_u=pf.ascender(); descent_u=pf.descender(); gap_u=pf.line_gap(); cap_u=pf.cap_height(); x_u=pf.x_height() }
    } else if(ctx.has_font) {
        upem=ctx.font_value.em_size(); ascent_u=ctx.font_value.ascender(); descent_u=ctx.font_value.descender()
        gap_u=ctx.font_value.line_gap(); cap_u=ctx.font_value.cap_height(); x_u=ctx.font_value.x_height()
    }
    var scale=0.0f; if(upem>0u16){scale=size/(upem as float)}
    var ascent=0.0f; var descent=0.0f; var gap=0.0f; var cap=0.0f; var xh=0.0f
    if(ascent_u>0i16){ascent=(ascent_u as float)*scale}
    if(descent_u<0i16){descent=(-(descent_u as i32) as float)*scale}
    if(gap_u>0i16){gap=(gap_u as float)*scale}
    if(cap_u>0i16){cap=(cap_u as float)*scale}
    if(x_u>0i16){xh=(x_u as float)*scale}
    var box=size*ratio
    return [ascent, descent, gap, box, cap, xh]
    }
}

func text_rich_clusters(ctx : &TextContext, text : string_view, spans : &[RichSpan], starts : &vector<u32>, base : TextStyle) : vector<TextClusterRec> {
    unsafe {
    var clusters=vector<TextClusterRec>()
    var bind_next=false
    var data=text.data(); var len=text.size(); var i:size_t=0u
    var span_i:size_t=0u
    while(i<len) {
        while(span_i+1u<starts.size() && i >= starts.get_ptr(span_i+1u)[0]) { span_i=span_i+1u }
        var st=base
        if(span_i<spans.size()) { st=text_rich_resolve_style(base, spans[span_i].style) }
        var u=text_utf8_next(data,len,i)
        if(u.step==0u){break}
        var cluster_start=i as u32
        var cp=u.cp
        var j=i+u.step
        while(j<len){var n=text_utf8_next(data,len,j);if(n.step==0u){break};if(text_combining(n.cp)){j=j+n.step}else{break}}
        var pick=text_font_set_pick_styled(ctx.font_set,cp,st.weight,st.italic,st.family,st.family_name)
        var face=pick.face; var hash=pick.hash; var gid=pick.gid; var kind=pick.kind
        if(!pick.found) { gid=0u16; kind=4u8 } else if(kind!=1u8) { gid=0u16 }
        var adv_units:i32=0i32
        if(pick.found && kind==1u8 && pick.upem>0u16) { adv_units=pick.advance_units as i32 }
        var size=st.size; if(size<=0.0f || size!=size) { size=14.0f }
        var width_q:i32=0i32
        if(st.family==FontFamily.Mono) { width_q=text_fixed_advance_q(ctx,pick,size) }
        else if(adv_units!=0i32) { width_q=text_q((adv_units as float)*size/(pick.upem as float)) }
        if(width_q<=0) { width_q=text_q(size*0.5f) }
        if(!text_is_line_terminator(cp)) { width_q=width_q+text_letter_spacing_q(st,size) }
        var break_after=text_is_space(cp) || text_is_hyphen(cp) || text_cjk(cp)
        if(text_no_break(cp)) { break_after=false }
        clusters.push(TextClusterRec { byte_start:cluster_start, byte_end:j as u32, cp:cp,
            glyph_start:clusters.size() as u32, glyph_count:1u32, width_q:width_q,
            break_after:break_after, no_break:text_no_break(cp)||bind_next, space:text_is_space(cp), newline:text_is_line_terminator(cp),
            span:span_i as u32, style:st })
        if(text_no_break(cp)) { bind_next=true } else if(text_is_space(cp)) { bind_next=false }
        i=j
    }
    return clusters
    }
}

public func text_shape_rich_styled(ctx : &TextContext, spans : &[RichSpan], style : TextStyle, c : TextConstraints) : TextShapeResult {
    unsafe {
    if(spans.size() == 0u) { return text_shape_run(ctx, "", style, c) }
    var joined=string()
    var starts=vector<u32>()
    var i:size_t=0u
    while(i<spans.size()) {
        starts.push(joined.size() as u32)
        joined.append_view(&spans[i].text)
        i=i+1u
    }
    starts.push(joined.size() as u32)
    var cache_key : u64 = 0u64
    if(ctx.font_set != null && joined.size() <= 8192u) {
        cache_key=text_shape_key_rich(ctx,spans,style,c)
        var hit=text_shape_cache_find(ctx.font_set,cache_key)
        if(hit >= 0i32) {
            var e=ctx.font_set.cache_results.get_ptr(hit as size_t)
            var cloned=text_shape_clone_parts(&e.glyphs,&e.lines,e.metrics,e.truncated)
            starts.release()
            return cloned
        }
    }
    // Line geometry is the max ascent/descent/leading across every run so all
    // baselines stay aligned while a larger run still raises the line box.
    var max_ascent=0.0f; var max_descent=0.0f; var max_gap=0.0f; var max_box=0.0f
    var max_cap=0.0f; var max_x=0.0f
    i=0u
    while(i<spans.size()) {
        var st=text_rich_resolve_style(style,spans[i].style)
        var size=st.size; if(size<=0.0f || size!=size){size=14.0f}
        var ratio=st.line_height; if(ratio<=0.0f || ratio!=ratio){ratio=1.2f}
        var g=text_line_metrics(ctx,size,ratio)
        if(g[0]>max_ascent){max_ascent=g[0]}
        if(g[1]>max_descent){max_descent=g[1]}
        if(g[2]>max_gap){max_gap=g[2]}
        if(g[3]>max_box){max_box=g[3]}
        if(g[4]>max_cap){max_cap=g[4]}
        if(g[5]>max_x){max_x=g[5]}
        i=i+1u
    }
    var font_line=max_ascent+max_descent+max_gap
    var line_box=max_box
    if(!style.exact_line_height && line_box<font_line){line_box=font_line}
    var first_baseline=max_ascent+(line_box-font_line)*0.5f
    var gap=max_gap
    var cap_h=max_cap; var x_h=max_x
    var clusters=text_rich_clusters(ctx,joined.to_view(),spans,&starts,style)
    var glyphs=vector<ShapedGlyph>()
    var out=TextShapeResult { glyphs:vector<ShapedGlyph>(), lines:vector<TextRunLine>(), metrics:TextLayoutMetrics { width:0.0f,height:0.0f,first_baseline:first_baseline,last_baseline:first_baseline,line_gap:gap,lines:0u32,truncated:false,cap_height:cap_h,x_height:x_h }, truncated:false }
    var idx:size_t=0u
    while(idx<clusters.size()) {
        var cl=clusters.get_ptr(idx)
        var data=joined.data(); var len=joined.size()
        var st=cl.style
        var size=st.size; if(size<=0.0f || size!=size){size=14.0f}
        var u=text_utf8_next(data,len,cl.byte_start as size_t)
        var pick=text_font_set_pick_styled(ctx.font_set,u.cp,st.weight,st.italic,st.family,st.family_name)
        var face=pick.face; var hash=pick.hash; var base_gid=pick.gid; var kind=pick.kind
        if(!pick.found) { base_gid=0u16; kind=4u8 } else if(kind!=1u8) { base_gid=0u16 }
        var face_font=pick.font
        if(face_font==null) { face_font=text_font_set_primary(ctx.font_set) }
        var cstart=glyphs.size() as u32
        if(cl.newline) {
            // A line terminator owns no glyph: painting its gid-0 fallback is
            // the tofu box. Line breaking consumes the cluster instead.
            cl.glyph_start=cstart; cl.glyph_count=0u32; cl.width_q=0i32
            idx=idx+1u
            continue
        }
        var cp_pos=cl.byte_start as size_t
        var first_glyph=true
        while(cp_pos < cl.byte_end as size_t) {
            var cu=text_utf8_next(data,len,cp_pos)
            var gid=base_gid
            if(!first_glyph && face_font!=null) {
                var g=unsafe(face_font.glyph(cu.cp))
                if(g is Result.Ok) { switch(g){Ok(v)=>{gid=v}Err(e)=>{gid=0u16}} } else { gid=0u16 }
            }
            var advance_q:i32=0i32
            if(face_font!=null) {
                var gm=unsafe(face_font.glyph_metrics(gid))
                if(gm is Result.Ok) {
                    var Ok(m)=gm else return out
                    var kern:i16=0i16
                    if(glyphs.size()>0) {
                        var prev=glyphs.get_ptr(glyphs.size()-1u)
                        if(prev.face==face && prev.hash==hash && prev.size==size) { kern=unsafe(face_font.kern(prev.glyph_id,gid)) }
                    }
                    if(first_glyph || gid!=0u16) {
                        if(pick.upem > 0u16) { advance_q=text_q(((m.advance_width as i32)+(kern as i32)) as float*size/(pick.upem as float)) }
                    }
                }
            }
            if(st.family==FontFamily.Mono && first_glyph) { advance_q=text_fixed_advance_q(ctx,pick,size) }
            if(advance_q<=0 && first_glyph) { advance_q=text_q(size*0.5f) }
            if(first_glyph) { advance_q=advance_q+text_letter_spacing_q(st,size) }
            var flags:u32=1u32; if(kind==1u8){flags=0u32}
            if(text_is_space(cu.cp)){flags=flags|2u32}
            glyphs.push(ShapedGlyph { face:face, glyph_id:gid, cluster:cl.byte_start,
                advance_q:advance_q, x_q:0i32, y_q:0i32, flags:flags, kind:kind, span:cl.span, hash:hash, size:size })
            first_glyph=false
            cp_pos=cp_pos+cu.step
        }
        cl.glyph_start=cstart; cl.glyph_count=(glyphs.size() as u32)-cstart
        var wq:i32=0i32; var gi:size_t=cstart as size_t
        while(gi<glyphs.size()){wq=wq+glyphs.get_ptr(gi).advance_q;gi=gi+1u}
        cl.width_q=wq
        idx=idx+1u
    }
    var max_w=text_clamp_finite(c.max_width,0.0f)
    var max_q:i32=0i32; if(max_w>0.0f){max_q=text_q(max_w)}
    var wrap=c.wrap
    var line_start:size_t=0u; var line_count:u32=0u32
    var max_lines=c.max_lines
    var nowrap_overflow=false
    // Line terminators are breaks, not glyphs; each one starts a new segment
    // (see text_shape_run). CRLF is a single terminator.
    var pending_line:bool=false
    while(line_start<clusters.size() || pending_line) {
        var at_end:bool=line_start>=clusters.size()
        if(max_lines>0u16 && line_count>=max_lines as u32) {
            if(!at_end) { out.truncated=true }
            break
        }
        var line_end=line_start; var width_q=0i32; var last_ok:size_t=line_start
        var first_cluster=true
        var hard_truncated=false
        while(line_end<clusters.size()) {
            var cl=clusters.get_ptr(line_end)
            if(cl.newline) { break }
            var next_w=width_q+cl.width_q
            if(wrap!=WrapMode.NoWrap && max_q>0 && !first_cluster && next_w>max_q) {
                // A trailing space may hang past the measure at a soft wrap
                // opportunity; it must not itself force the previous word onto
                // the next line. Keep consuming spaces and break when the next
                // non-space cluster arrives, then trim the space at line end.
                if(cl.space) {
                    width_q=next_w
                    if(cl.break_after) { last_ok=line_end+1u }
                    line_end=line_end+1u
                    first_cluster=false
                    continue
                }
                if(cl.no_break || (line_end>line_start && clusters.get_ptr(line_end-1u).no_break)) {
                    width_q=next_w; line_end=line_end+1u; first_cluster=false; continue
                }
                if(last_ok>line_start){line_end=last_ok}
                break
            }
            // NoWrap still stops at the box width; the kept clusters are the
            // prefix that fits and the ellipsis (if requested) replaces the
            // rest. Inter-run spaces inside the prefix are left untouched.
            if(wrap==WrapMode.NoWrap && c.overflow==TextOverflow.Ellipsis && max_q>0 && !first_cluster && next_w>max_q) { hard_truncated=true; break }
            width_q=next_w
            if(cl.break_after) { last_ok=line_end+1u }
            line_end=line_end+1u
            first_cluster=false
        }
        if(line_end==line_start && !at_end && !clusters.get_ptr(line_start).newline) { line_end=line_start+1u }
        // Trim trailing spaces only at a real line boundary (wrap or
        // newline). At the end of the run they are content: separate text
        // nodes are shaped independently, so dropping them loses the space
        // between adjacent runs ("struct" + " " + "Greeting").
        var at_run_end = line_end >= clusters.size()
        var ended_line = line_end<clusters.size() && clusters.get_ptr(line_end).newline
        var trim_end=line_end
        if(!at_run_end || ended_line) {
            while(trim_end>line_start && clusters.get_ptr(trim_end-1u).space) { trim_end=trim_end-1u }
        }
        var glyph_start:u32=0u32; var glyph_end:u32=0u32
        if(line_start<clusters.size()){glyph_start=clusters.get_ptr(line_start).glyph_start} else { glyph_start=glyphs.size() as u32 }
        if(trim_end>line_start){
            var lc=clusters.get_ptr(trim_end-1u); glyph_end=lc.glyph_start+lc.glyph_count
        }
        var line_glyphs:size_t=glyph_start as size_t
        var trim_q:i32=0i32
        while(line_glyphs<glyph_end as size_t && line_glyphs<glyphs.size()) { trim_q=trim_q+glyphs.get_ptr(line_glyphs).advance_q; line_glyphs=line_glyphs+1u }
        var line_w=trim_q as float/64.0f
        var byte_start:u32=joined.size() as u32
        if(line_start<clusters.size()){byte_start=clusters.get_ptr(line_start).byte_start}
        var byte_end:u32=byte_start
        if(line_end>line_start){byte_end=clusters.get_ptr(line_end-1u).byte_end}
        out.lines.push(TextRunLine { start:glyph_start,count:glyph_end-glyph_start,x:0.0f,
            baseline:first_baseline+(line_count as float)*line_box,width:line_w,
            byte_start:byte_start, byte_end:byte_end })
        if(line_w>out.metrics.width){out.metrics.width=line_w}
        line_count=line_count+1u32
        if(hard_truncated) { out.truncated=true; nowrap_overflow=true }
        if(at_end) { pending_line=false; break }
        if(line_end<clusters.size() && clusters.get_ptr(line_end).newline) {
            line_start=line_end+1u
            if(clusters.get_ptr(line_end).cp==0x0Du32 && line_start<clusters.size() && clusters.get_ptr(line_start).cp==0x0Au32) { line_start=line_start+1u }
            pending_line=line_start>=clusters.size()
        } else {
            line_start=line_end
            pending_line=false
        }
        if(hard_truncated) { break }
    }
    if(out.truncated && c.overflow == TextOverflow.Ellipsis && out.lines.size() > 0u) {
        var est=style
        var espan=0u32
        if(clusters.size()>0u) { var lastcl=clusters.get_ptr(clusters.size()-1u); est=lastcl.style; espan=lastcl.span }
        var esize=est.size; if(esize<=0.0f || esize!=esize){esize=14.0f}
        var ep=text_font_set_pick_styled(ctx.font_set,0x2026u32,est.weight,est.italic,est.family,est.family_name)
        var eface=ep.face; var ehash=ep.hash; var egid=ep.gid
        if(!ep.found || ep.kind != 1u8) { egid=0u16; eface=0u32; ehash=0u64 }
        var eadv:i32=0i32
        if(ep.found && ep.kind==1u8 && ep.upem>0u16) { eadv=text_q((ep.advance_units as float)*esize/(ep.upem as float)) }
        if(eadv<=0){eadv=text_q(esize*0.5f)}
        var li=out.lines.size()-1u
        var last=out.lines.get_ptr(li)
        var keep=last.start+last.count
        // NoWrap: make room for the ellipsis inside the box. Only the
        // truncated tail is dropped; spaces between runs that remain visible
        // are untouched (the normal line path never trims at a run end).
        if(nowrap_overflow && max_q>0i32) {
            var wq:i32=0i32
            var wi:size_t=last.start as size_t
            while(wi<keep as size_t && wi<glyphs.size()){wq=wq+glyphs.get_ptr(wi).advance_q;wi=wi+1u}
            while(keep>last.start && wq+eadv>max_q) {
                keep=keep-1u
                wq=wq-glyphs.get_ptr(keep as size_t).advance_q
            }
            last.width=(wq as float)/64.0f
        }
        var kept=vector<ShapedGlyph>()
        var ki:size_t=0u
        while(ki<keep as size_t && ki<glyphs.size()){kept.push(glyphs.get_ptr(ki)[0]);ki=ki+1u}
        kept.push(ShapedGlyph { face:eface, glyph_id:egid, cluster:0u32, advance_q:eadv, x_q:0i32, y_q:0i32, flags:0u32, kind:ep.kind, span:espan, hash:ehash, size:esize })
        glyphs=kept
        last.count=(glyphs.size() as u32)-last.start
        last.width=last.width+(eadv as float)/64.0f
        if(last.width>out.metrics.width){out.metrics.width=last.width}
        if(nowrap_overflow) {
            var mw=0.0f; var lj:size_t=0u
            while(lj<out.lines.size()){var lw=out.lines.get_ptr(lj).width;if(lw>mw){mw=lw};lj=lj+1u}
            out.metrics.width=mw
        }
    }
    out.metrics.lines=line_count
    out.metrics.height=(line_count as float)*line_box
    out.metrics.last_baseline=first_baseline+((line_count as float)-1.0f)*line_box
    if(line_count==0u32){out.metrics.last_baseline=first_baseline}
    out.metrics.truncated=out.truncated
    out.glyphs=glyphs
    if(ctx.font_set != null && joined.size() <= 8192u) {
        text_shape_cache_put(ctx.font_set,cache_key,&out.glyphs,&out.lines,out.metrics,out.truncated)
    }
    starts.release()
    return out
    }
}

public func text_shape_rich(ctx : &TextContext, spans : &[TextSpan], style : TextStyle, c : TextConstraints) : TextShapeResult {
    var rich=vector<RichSpan>()
    var i:size_t=0u
    while(i<spans.size()) {
        var sp=spans[i]
        rich.push(RichSpan { text : sp.text, style : rich_style_from_text_span(sp), color : sp.color,
            background : ColorToken.Transparent, link : sp.link, decoration : sp.decoration,
            color_raw : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
            background_raw : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
            use_raw_color : false, use_raw_background : false })
        i=i+1u
    }
    var out=text_shape_rich_styled(ctx,rich.as_span(),style,c)
    rich.release()
    return out
}

} // namespace ui_internal

// P2.5a shaper interface/vtable and built-in fallback. No platform shaper is
// claimed on this Linux host.
using std::vector;
using std::Result;
using std::string_view;

// Auto is appended last so existing numeric values (and any serialized data)
// stay stable. It uses HarfBuzz only for runs that need system shaping and the
// built-in shaper byte-for-byte for plain runs; when HarfBuzz is missing it is
// exactly Builtin.
public enum ShaperKind { Builtin, Fallback, HarfBuzz, DirectWrite, CoreText, Auto }

@direct_init
public struct ShaperCaps {
    var kerning : bool
    var ligatures : bool
    var complex_scripts : bool
    var features : bool
    var bidi : bool
}

@direct_init
public struct ShaperReport {
    var kind : ShaperKind
    var unsupported_features : u32   // 1 ligatures, 2 tabular, 4 slashed, 8 stylistic
    var unsupported_script : u32     // 1 Arabic, 2 Indic, 3 complex
    var used_fallback : bool
    var supported : bool
}

@direct_init
public struct Shaper {
    var kind : ShaperKind
    var caps : ShaperCaps
}

public func shaper_caps(kind : ShaperKind) : ShaperCaps {
    var k=false; var l=false; var c=false; var f=false; var b=false
    if(kind==ShaperKind.Builtin || kind==ShaperKind.Fallback) { k=true }
    if(kind==ShaperKind.HarfBuzz && harfbuzz_available()) { k=true; l=true; c=true; f=true; b=true }
    if(kind==ShaperKind.DirectWrite && directwrite_available()) {
        k=true; l=true; c=true; f=true
        if(directwrite_bidi_available()) { b=true }
    }
    if(kind==ShaperKind.Auto) {
        k=true
        if(harfbuzz_available()) { l=true; c=true; f=true; b=true }
        if(directwrite_available()) {
            l=true; c=true; f=true
            if(directwrite_bidi_available()) { b=true }
        }
    }
    return ShaperCaps{kerning:k,ligatures:l,complex_scripts:c,features:f,bidi:b}
}
public func shaper_make(kind : ShaperKind) : Shaper { return Shaper{kind:kind,caps:shaper_caps(kind)} }
public func shaper_name(kind : ShaperKind) : string_view {
    switch(kind) {
        ShaperKind.Builtin => { return "builtin" }
        ShaperKind.Fallback => { return "builtin-fallback" }
        ShaperKind.HarfBuzz => { return "harfbuzz" }
        ShaperKind.DirectWrite => { return "directwrite" }
        ShaperKind.CoreText => { return "coretext" }
        ShaperKind.Auto => { return "auto" }
    }
    return "unknown"
}
public func shaper_backend_available(kind : ShaperKind) : bool {
    if(kind==ShaperKind.Builtin || kind==ShaperKind.Fallback || kind==ShaperKind.Auto){return true}
    if(kind==ShaperKind.HarfBuzz){return harfbuzz_available()}
    if(kind==ShaperKind.DirectWrite){return directwrite_available()}
    return false
}
public func shaper_backend_blocked_reason(kind : ShaperKind) : string_view {
    if(kind==ShaperKind.HarfBuzz){return "no HarfBuzz bridge; built-in fallback is active"}
    if(kind==ShaperKind.DirectWrite){return directwrite_blocked_reason()}
    if(kind==ShaperKind.CoreText){return "macOS CoreText SDK/runner unavailable"}
    return ""
}
func shaper_script_of(cp : u32) : u32 {
    if((cp>=0x0600u32&&cp<=0x06FFu32)||(cp>=0x0750u32&&cp<=0x077Fu32)){return 1u32}
    if(cp>=0x0900u32&&cp<=0x097Fu32){return 2u32}
    if((cp>=0x1E00u32&&cp<=0x1EFFu32)||(cp>=0x2E80u32&&cp<=0x9FFFu32)||(cp>=0xF900u32&&cp<=0xFAFFu32)){return 3u32}
    return 0u32
}
public func shaper_features(style : TextStyle) : u32 {
    var f:u32=0u32
    if(style.features.ligatures){f=f|1u32}
    if(style.features.tabular_numbers){f=f|2u32}
    if(style.features.slashed_zero){f=f|4u32}
    if(style.features.stylistic_set!=0u8){f=f|8u32}
    return f
}
public func shaper_report(styles : TextStyle, text : string_view, script : u32) : ShaperReport {
    var unsupported_script=script
    if(unsupported_script==0u32) {
        var i:size_t=0u; var len=text.size()
        while(i<len) { var u=text_utf8_next(text.data(),len,i); if(u.step==0u){break}; var s=shaper_script_of(u.cp); if(s!=0u32){unsupported_script=s;break}; i=i+u.step }
    }
    return ShaperReport{kind:ShaperKind.Builtin,unsupported_features:shaper_features(styles),
        unsupported_script:unsupported_script,used_fallback:false,supported:(unsupported_script==0u32 && shaper_features(styles)==0u32)}
}
// Test-only: force the runtime bridge unavailable without unloading it so the
// deterministic Auto→Builtin fallback can be exercised on a host that has
// HarfBuzz. Never called by production code.

public func harfbuzz_available() : bool { unsafe { return ui_hb_available()!=0 } }
public func harfbuzz_test_force_unavailable(on : bool) {
    var v : int = 0
    if(on) { v = 1 }
    unsafe { ui_hb_test_force_unavailable(v) }
}
public func fribidi_available() : bool { unsafe { return ui_ext_fribidi_available()!=0 } }

@direct_init
public struct BidiResult {
    var available : bool
    var base_rtl : bool
    var codepoints : vector<u32>
    var visual : vector<u32>
    var logical_to_visual : vector<i32>
    var visual_to_logical : vector<i32>
    var levels : vector<u8>
}
public func bidi_reorder(text : string_view, base_rtl : bool) : BidiResult {
    if(directwrite_available() && directwrite_bidi_available()) {
        var dr = directwrite_bidi_reorder(text, base_rtl)
        if(dr.available) { return dr }
        dr.codepoints.release()
        dr.visual.release()
        dr.logical_to_visual.release()
        dr.visual_to_logical.release()
        dr.levels.release()
    }
    var cps=vector<u32>(); var i:size_t=0u
    while(i<text.size()){var u=text_utf8_next(text.data(),text.size(),i);if(u.step==0u){break};cps.push(u.cp);i=i+u.step}
    var vis=vector<u32>(); vis.resize(cps.size())
    var l2v=vector<i32>(); l2v.resize(cps.size()); var v2l=vector<i32>(); v2l.resize(cps.size())
    var lv=vector<u8>(); lv.resize(cps.size())
    if(cps.size()==0u){return BidiResult{available:fribidi_available(),base_rtl:base_rtl,codepoints:cps,visual:vis,logical_to_visual:l2v,visual_to_logical:v2l,levels:lv}}
    var bd:i32=0i32; if(base_rtl){bd=1i32}
    var r=0i32
    unsafe { r=ui_ext_fribidi_reorder(cps.data(),cps.size() as u32,bd,vis.mutable_data(),l2v.mutable_data(),v2l.mutable_data(),lv.mutable_data()) }
    return BidiResult{available:r==0,base_rtl:base_rtl,codepoints:cps,visual:vis,logical_to_visual:l2v,visual_to_logical:v2l,levels:lv}
}

public func bidi_visual_for_logical(b : &BidiResult, logical : i32) : i32 {
    if(logical<0 || logical>=b.logical_to_visual.size() as i32){return -1i32}
    return unsafe(b.logical_to_visual.get_ptr(logical as size_t)[0])
}
public func bidi_logical_for_visual(b : &BidiResult, visual : i32) : i32 {
    if(visual<0 || visual>=b.visual_to_logical.size() as i32){return -1i32}
    return unsafe(b.visual_to_logical.get_ptr(visual as size_t)[0])
}
func bidi_codepoint_index(text : string_view, byte_off : u32) : i32 {
    var i:size_t=0u; var idx=0i32
    while(i<text.size()){if(i as u32>=byte_off){return idx};var u=text_utf8_next(text.data(),text.size(),i);if(u.step==0u){break};i=i+u.step;idx=idx+1i32}
    return idx
}
public func bidi_caret_visual(text : string_view, logical_byte : u32, base_rtl : bool) : i32 {
    var b=bidi_reorder(text,base_rtl)
    var idx=bidi_codepoint_index(text,logical_byte)
    var out=bidi_visual_for_logical(&b,idx)
    b.codepoints.release(); b.visual.release(); b.logical_to_visual.release()
    b.visual_to_logical.release(); b.levels.release()
    return out
}

func hb_script_tag(script : u32) : u32 {
    if(script==1u32){return 0x41726162u32}
    if(script==2u32){return 0x44657661u32}
    if(script==3u32){return 0x48616E69u32}
    return 0u32
}

// --- P2.5d Auto selection -------------------------------------------------
// A run needs HarfBuzz when it contains a script whose shaping is not the
// built-in cmap/hmtx/kern-0 path (Arabic/Hebrew/Indic/Thai/Khmer/CJK/...), or
// when the style explicitly requests an OpenType feature. Plain Latin runs are
// left to the built-in shaper byte-for-byte.
func shaper_auto_tag(cp : u32) : u32 {
    if((cp>=0x0590u32&&cp<=0x05FFu32)||(cp>=0xFB1Du32&&cp<=0xFB4Fu32)){return 0x48656272u32} // Hebrew
    if((cp>=0x0600u32&&cp<=0x06FFu32)||(cp>=0x0750u32&&cp<=0x077Fu32)||
       (cp>=0x08A0u32&&cp<=0x08FFu32)||(cp>=0xFB50u32&&cp<=0xFDFFu32)||
       (cp>=0xFE70u32&&cp<=0xFEFFu32)){return 0x41726162u32} // Arabic
    if(cp>=0x0700u32&&cp<=0x074Fu32){return 0x53797263u32} // Syriac
    if(cp>=0x0780u32&&cp<=0x07BFu32){return 0x54686161u32} // Thaana
    if(cp>=0x07C0u32&&cp<=0x07FFu32){return 0x4E6B6F20u32} // NKo
    if((cp>=0x0900u32&&cp<=0x097Fu32)||(cp>=0xA8E0u32&&cp<=0xA8FFu32)){return 0x44657661u32} // Devanagari
    if(cp>=0x0980u32&&cp<=0x09FFu32){return 0x42656E67u32} // Bengali
    if(cp>=0x0A00u32&&cp<=0x0A7Fu32){return 0x47757275u32} // Gurmukhi
    if(cp>=0x0A80u32&&cp<=0x0AFFu32){return 0x47756A72u32} // Gujarati
    if(cp>=0x0B00u32&&cp<=0x0B7Fu32){return 0x4F727961u32} // Oriya
    if(cp>=0x0B80u32&&cp<=0x0BFFu32){return 0x54616D6Cu32} // Tamil
    if(cp>=0x0C00u32&&cp<=0x0C7Fu32){return 0x54656C75u32} // Telugu
    if(cp>=0x0C80u32&&cp<=0x0CFFu32){return 0x4B6E6461u32} // Kannada
    if(cp>=0x0D00u32&&cp<=0x0D7Fu32){return 0x4D6C796Du32} // Malayalam
    if(cp>=0x0D80u32&&cp<=0x0DFFu32){return 0x53696E68u32} // Sinhala
    if(cp>=0x0E00u32&&cp<=0x0E7Fu32){return 0x54686169u32} // Thai
    if(cp>=0x0E80u32&&cp<=0x0EFFu32){return 0x4C616F6Fu32} // Lao
    if(cp>=0x0F00u32&&cp<=0x0FFFu32){return 0x54696274u32} // Tibetan
    if((cp>=0x1000u32&&cp<=0x109Fu32)||(cp>=0xA9E0u32&&cp<=0xAA7Fu32)){return 0x4D796D72u32} // Myanmar
    if(cp>=0x1780u32&&cp<=0x17FFu32){return 0x4B686D72u32} // Khmer
    if((cp>=0x3040u32&&cp<=0x309Fu32)){return 0x48697261u32} // Hiragana
    if((cp>=0x30A0u32&&cp<=0x30FFu32)||(cp>=0x31F0u32&&cp<=0x31FFu32)){return 0x4B616E61u32} // Katakana
    if(cp>=0x3100u32&&cp<=0x312Fu32){return 0x426F706Fu32} // Bopomofo
    if((cp>=0x1100u32&&cp<=0x11FFu32)||(cp>=0xA960u32&&cp<=0xA97Fu32)||
       (cp>=0xAC00u32&&cp<=0xD7AFu32)){return 0x48616E67u32} // Hangul
    if((cp>=0x3400u32&&cp<=0x4DBFu32)||(cp>=0x4E00u32&&cp<=0x9FFFu32)||
       (cp>=0xF900u32&&cp<=0xFAFFu32)||(cp>=0x20000u32&&cp<=0x2FA1Fu32)){return 0x48616E69u32} // Han
    return 0u32
}
func shaper_auto_rtl(tag : u32) : bool {
    return tag==0x48656272u32 || tag==0x41726162u32 || tag==0x53797263u32 ||
           tag==0x54686161u32 || tag==0x4E6B6F20u32
}
func shaper_auto_joiner(cp : u32) : bool {
    return cp==0x200Cu32 || cp==0x200Du32
}
@direct_init
struct ShaperAutoRun {
    var start : size_t
    var end : size_t
    var byte_start : u32
    var byte_end : u32
    var hb : bool
    var script : u32
    var face : u32
    var hash : u64
}
func shaper_auto_runs(ctx : &TextContext, cps : &vector<u32>, byte_offsets : &vector<u32>, text_len : size_t, style : TextStyle) : vector<ShaperAutoRun> {
    var runs=vector<ShaperAutoRun>()
    if(cps.size()==0u){return runs}
    var features=shaper_features(style)
    var i:size_t=0u
    while(i<cps.size()) {
        var cp=unsafe(cps.get_ptr(i)[0])
        var pick=ui_internal::text_pick_ctx(ctx,cp,style)
        var tag=shaper_auto_tag(cp)
        var hb= (features!=0u32) || tag!=0u32
        var start=i
        var face=pick.face
        var hash=pick.hash
        var script_tag=tag
        i=i+1u
        while(i<cps.size()) {
            var cp2=unsafe(cps.get_ptr(i)[0])
            if(ui_internal::text_combining(cp2) || shaper_auto_joiner(cp2)) { i=i+1u; continue }
            var p2=ui_internal::text_pick_ctx(ctx,cp2,style)
            var tag2=shaper_auto_tag(cp2)
            var hb2= (features!=0u32) || tag2!=0u32
            if(hb2!=hb){break}
            if(tag2!=tag){break}
            if(p2.face!=face || p2.hash!=hash){break}
            if(script_tag==0u32 && tag2!=0u32){script_tag=tag2}
            i=i+1u
        }
        var b0=unsafe(byte_offsets.get_ptr(start)[0])
        var b1=text_len as u32
        if(i<cps.size()){b1=unsafe(byte_offsets.get_ptr(i)[0])}
        runs.push(ShaperAutoRun{start:start,end:i,byte_start:b0,byte_end:b1,hb:hb,script:script_tag,face:face,hash:hash})
    }
    return runs
}
func shaper_auto_needed(runs : &vector<ShaperAutoRun>) : bool {
    var i:size_t=0u
    while(i<runs.size()) {
        var rr=unsafe(runs.get_ptr(i)[0])
        if(rr.hb){return true}
        i=i+1u
    }
    return false
}
@direct_init
struct ShaperAutoLines {
    var lines : vector<TextRunLine>
    var width : float
}
func shaper_auto_rebuild_lines(old_lines : &vector<TextRunLine>, glyphs : &vector<ShapedGlyph>, ellipsis : ShapedGlyph, has_ellipsis : bool) : ShaperAutoLines {
    unsafe {
    var lines=vector<TextRunLine>()
    var lg:size_t=0u
    var li:size_t=0u
    var maxw=0.0f
    while(li<old_lines.size()) {
        var line=old_lines.get_ptr(li)[0]
        var bstart=line.byte_start
        var bend=line.byte_end
        while(lg<glyphs.size() && glyphs.get_ptr(lg).cluster<bstart){lg=lg+1u}
        var lstart=lg
        var lwq:i32=0i32
        while(lg<glyphs.size() && glyphs.get_ptr(lg).cluster<bend) {
            lwq=lwq+glyphs.get_ptr(lg).advance_q
            lg=lg+1u
        }
        line.start=lstart as u32
        line.count=(lg-lstart) as u32
        line.width=(lwq as float)/64.0f
        if(line.width>maxw){maxw=line.width}
        lines.push(line)
        li=li+1u
    }
    if(has_ellipsis && lines.size()>0u) {
        var last=lines.get_ptr(lines.size()-1u)
        last.count=last.count+1u32
        last.width=last.width+(ellipsis.advance_q as float)/64.0f
        if(last.width>maxw){maxw=last.width}
    }
    return ShaperAutoLines{lines:lines,width:maxw}
    }
}
func harfbuzz_shape_auto(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints) : Result<TextShapeResult,UiError> {
    unsafe {
    if(!harfbuzz_available()){return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))}
    // Cheap gate: a plain Latin run must not pay per-codepoint font picking or
    // even allocate codepoint/byte-offset vectors. Only build HB runs after we
    // know the text or feature set needs them.
    var needs=false
    if(shaper_features(style)!=0u32){needs=true}
    else {
        var gi0:size_t=0u
        while(gi0<text.size()) {
            var b0=text.data()[gi0] as u8
            if(b0<0x80u8){gi0=gi0+1u;continue}
            var gu=text_utf8_next(text.data(),text.size(),gi0)
            if(gu.step==0u){break}
            if(shaper_auto_tag(gu.cp)!=0u32){needs=true;break}
            gi0=gi0+gu.step
        }
    }
    if(!needs) {
        return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))
    }
    var cps=vector<u32>(); var byte_offsets=vector<u32>(); var i:size_t=0u
    while(i<text.size()){var u=text_utf8_next(text.data(),text.size(),i);if(u.step==0u){break};cps.push(u.cp);byte_offsets.push(i as u32);i=i+u.step}
    if(cps.size()==0u){return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))}
    var runs=shaper_auto_runs(ctx,&cps,&byte_offsets,text.size(),style)
    if(!shaper_auto_needed(&runs)) {
        cps.release();byte_offsets.release();runs.release()
        return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))
    }
    var base=ui_internal::text_shape_run(ctx,text,style,c)
    // The built-in ellipsis glyph uses cluster 0 and is appended after the
    // logical text; detach it so the per-run splice cannot consume it.
    var ellipsis=ShapedGlyph{face:0u32,glyph_id:0u16,cluster:0u32,advance_q:0i32,x_q:0i32,y_q:0i32,flags:0u32,kind:0u8,span:0u32,hash:0u64,size:0.0f}
    var has_ellipsis=false
    var base_count=base.glyphs.size()
    if(base.truncated && c.overflow==TextOverflow.Ellipsis && base_count>0u) {
        var last=base.glyphs.get_ptr(base_count-1u)[0]
        if(last.cluster==0u32) { ellipsis=last; has_ellipsis=true; base_count=base_count-1u }
    }
    var out_glyphs=vector<ShapedGlyph>()
    var gi:size_t=0u
    var any_success=false
    var ri:size_t=0u
    while(ri<runs.size()) {
        var r=runs.get_ptr(ri)[0]
        while(gi<base_count && base.glyphs.get_ptr(gi).cluster<r.byte_start) { out_glyphs.push(base.glyphs.get_ptr(gi)[0]); gi=gi+1u }
        // Re-pick the face immediately before shaping. Lazy pending-font loads
        // can push into `set.faces`, invalidating a pointer captured while the
        // run list was built.
        var p0=ui_internal::text_pick_ctx(ctx,cps.get_ptr(r.start)[0],style)
        if(r.hb && p0.found && p0.font!=null) {
            var n=r.end-r.start
            var cap:u32=n as u32*4u32+8u32
            var gids=vector<u32>(); gids.resize(cap as size_t)
            var adv=vector<i32>(); adv.resize(cap as size_t)
            var dx=vector<i32>(); dx.resize(cap as size_t)
            var dy=vector<i32>(); dy.resize(cap as size_t)
            var cl=vector<u32>(); cl.resize(cap as size_t)
            var oc:u32=cap
            var direction:i32=4i32
            if(shaper_auto_rtl(r.script)){direction=5i32}
            else if(c.direction==Direction.Rtl){direction=5i32}
            var rc=ui_hb_shape(p0.font.data_view().data(),p0.font.data_size() as u32,p0.font.face_index_value() as u32,cps.data()+r.start,n as u32,(style.size*64.0f) as i32,direction,r.script,shaper_features(style),gids.mutable_data(),adv.mutable_data(),dx.mutable_data(),dy.mutable_data(),cl.mutable_data(),&raw mut oc)
            if(rc==0) {
                any_success=true
                var k:size_t=0u
                while(k<oc as size_t) {
                    var ci=r.start+cl.get_ptr(k)[0] as size_t
                    var byte=0u32
                    if(ci<byte_offsets.size()){byte=byte_offsets.get_ptr(ci)[0]}
                    out_glyphs.push(ShapedGlyph{face:p0.face,glyph_id:gids.get_ptr(k)[0] as u16,cluster:byte,advance_q:adv.get_ptr(k)[0],x_q:dx.get_ptr(k)[0],y_q:dy.get_ptr(k)[0],flags:0u32,kind:1u8,span:0u32,hash:p0.hash,size:style.size})
                    k=k+1u
                }
                while(gi<base_count && base.glyphs.get_ptr(gi).cluster<r.byte_end) { gi=gi+1u }
            } else {
                while(gi<base_count && base.glyphs.get_ptr(gi).cluster<r.byte_end) { out_glyphs.push(base.glyphs.get_ptr(gi)[0]); gi=gi+1u }
            }
            gids.release();adv.release();dx.release();dy.release();cl.release()
        } else {
            while(gi<base_count && base.glyphs.get_ptr(gi).cluster<r.byte_end) { out_glyphs.push(base.glyphs.get_ptr(gi)[0]); gi=gi+1u }
        }
        ri=ri+1u
    }
    while(gi<base_count) { out_glyphs.push(base.glyphs.get_ptr(gi)[0]); gi=gi+1u }
    if(!any_success) {
        out_glyphs.release();cps.release();byte_offsets.release();runs.release()
        return Result.Ok<TextShapeResult,UiError>(base)
    }
    if(has_ellipsis) { out_glyphs.push(ellipsis) }
    base.glyphs.release()
    base.glyphs=out_glyphs
    var rebuilt=shaper_auto_rebuild_lines(&base.lines,&base.glyphs,ellipsis,has_ellipsis)
    var rebuilt_width=rebuilt.width
    base.lines.release()
    base.lines=rebuilt.lines
    base.metrics.width=rebuilt_width
    cps.release();byte_offsets.release();runs.release()
    return Result.Ok<TextShapeResult,UiError>(base)
    }
}
func harfbuzz_shape(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints, script : u32) : Result<TextShapeResult,UiError> {
    unsafe {
    if(!harfbuzz_available()){return Result.Err<TextShapeResult,UiError>(UiError.make(ErrorCode.Unsupported,"HarfBuzz unavailable"))}
    var cps=vector<u32>(); var byte_offsets=vector<u32>(); var i:size_t=0u
    while(i<text.size()){var u=text_utf8_next(text.data(),text.size(),i);if(u.step==0u){break};cps.push(u.cp);byte_offsets.push(i as u32);i=i+u.step}
    if(cps.size()==0u){return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))}
    var base=ui_internal::text_shape_run(ctx,text,style,c); base.glyphs.release(); var total=0i32
    var run_start:size_t=0u
    while(run_start<cps.size()) {
        var p0=ui_internal::text_pick_ctx(ctx,cps.get_ptr(run_start)[0],style)
        if(!p0.found || p0.font==null){return Result.Err<TextShapeResult,UiError>(UiError.make(ErrorCode.Font,"no HarfBuzz face"))}
        var run_end=run_start+1u
        while(run_end<cps.size()) {
            var pn=ui_internal::text_pick_ctx(ctx,cps.get_ptr(run_end)[0],style)
            if(!pn.found || pn.face!=p0.face || pn.hash!=p0.hash){break}
            run_end=run_end+1u
        }
        var n=run_end-run_start; var cap:u32=n as u32*4u32+8u32
        var gids=vector<u32>(); gids.resize(cap as size_t); var adv=vector<i32>(); adv.resize(cap as size_t); var dx=vector<i32>(); dx.resize(cap as size_t); var dy=vector<i32>(); dy.resize(cap as size_t); var cl=vector<u32>(); cl.resize(cap as size_t); var oc:u32=cap
        var direction:i32=0i32
        var scr=shaper_script_of(cps.get_ptr(run_start)[0])
        if(scr==1u32 || scr==3u32){direction=5i32}
        else if(c.direction==Direction.Ltr){direction=4i32}else if(c.direction==Direction.Rtl){direction=5i32}
        var rc=ui_hb_shape(p0.font.data_view().data(),p0.font.data_size() as u32,p0.font.face_index_value() as u32,cps.data()+run_start,n as u32,(style.size*64.0f) as i32,direction,hb_script_tag(scr),shaper_features(style),gids.mutable_data(),adv.mutable_data(),dx.mutable_data(),dy.mutable_data(),cl.mutable_data(),&raw mut oc)
        if(rc!=0){gids.release();adv.release();dx.release();dy.release();cl.release();return Result.Err<TextShapeResult,UiError>(UiError.make(ErrorCode.Unsupported,"HarfBuzz shape failed"))}
        var gi:size_t=0u
        while(gi<oc as size_t) {
            var ci=run_start+cl.get_ptr(gi)[0] as size_t; var byte=0u32; if(ci<byte_offsets.size()){byte=byte_offsets.get_ptr(ci)[0]}
            base.glyphs.push(ShapedGlyph{face:p0.face,glyph_id:gids.get_ptr(gi)[0] as u16,cluster:byte,advance_q:adv.get_ptr(gi)[0],x_q:dx.get_ptr(gi)[0],y_q:dy.get_ptr(gi)[0],flags:0u32,kind:1u8,span:0u32,hash:p0.hash,size:style.size})
            total=total+adv.get_ptr(gi)[0]; gi=gi+1u
        }
        gids.release();adv.release();dx.release();dy.release();cl.release()
        run_start=run_end
    }
    base.metrics.width=total as float/64.0f
    if(base.lines.size()>0u){var l=base.lines.get_ptr(0);l.count=base.glyphs.size() as u32;l.width=base.metrics.width}
    cps.release();byte_offsets.release()
    return Result.Ok<TextShapeResult,UiError>(base)
    }
}
func directwrite_ends_with_ci(p : string_view, suffix : string_view) : bool {
    if(p.size() < suffix.size()) { return false }
    var off = p.size() - suffix.size()
    var i : size_t = 0u
    while(i < suffix.size()) {
        var a = p.get(off + i); var b = suffix.get(i)
        if(a.is_none() || b.is_none()) { return false }
        var ca : u8 = 0u8; var cb : u8 = 0u8
        switch(a) { Some(v) => { ca = v as u8 } None() => { } }
        switch(b) { Some(v) => { cb = v as u8 } None() => { } }
        if(ca >= 65u8 && ca <= 90u8) { ca = ca + 32u8 }
        if(cb >= 65u8 && cb <= 90u8) { cb = cb + 32u8 }
        if(ca != cb) { return false }
        i = i + 1u
    }
    return true
}

func directwrite_face_type(rec : *mut TextFontFace) : i32 {
    unsafe {
        var p = rec.path.to_view()
        if(directwrite_ends_with_ci(p, ".ttc") || directwrite_ends_with_ci(p, ".otc") || rec.face_index > 0u32) { return 2i32 }
        if(rec.has_cff) { return 0i32 }
        return 1i32
    }
}

// Windows Auto/DirectWrite path: replace every run that resolves to a known
// font file with real DirectWrite shaping; missing/unshaped runs keep the
// built-in result. Lines/ellipsis are rebuilt from the final glyph clusters.
func directwrite_shape_auto(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints) : Result<TextShapeResult,UiError> {
    unsafe {
        if(!directwrite_available()){return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))}
        if(text.size()==0u || ctx.font_set==null){return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))}
        var cps=vector<u32>(); var byte_offsets=vector<u32>(); var i:size_t=0u
        while(i<text.size()){var u=text_utf8_next(text.data(),text.size(),i);if(u.step==0u){break};cps.push(u.cp);byte_offsets.push(i as u32);i=i+u.step}
        if(cps.size()==0u){cps.release();byte_offsets.release();return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))}
        var runs=shaper_auto_runs(ctx,&cps,&byte_offsets,text.size(),style)
        var base=ui_internal::text_shape_run(ctx,text,style,c)
        var ellipsis=ShapedGlyph{face:0u32,glyph_id:0u16,cluster:0u32,advance_q:0i32,x_q:0i32,y_q:0i32,flags:0u32,kind:0u8,span:0u32,hash:0u64,size:0.0f}
        var has_ellipsis=false
        var base_count=base.glyphs.size()
        if(base.truncated && c.overflow==TextOverflow.Ellipsis && base_count>0u) {
            var last=base.glyphs.get_ptr(base_count-1u)[0]
            if(last.cluster==0u32) { ellipsis=last; has_ellipsis=true; base_count=base_count-1u }
        }
        var out_glyphs=vector<ShapedGlyph>()
        var gi:size_t=0u
        var any_success=false
        var ri:size_t=0u
        while(ri<runs.size()) {
            var r=runs.get_ptr(ri)[0]
            while(gi<base_count && base.glyphs.get_ptr(gi).cluster<r.byte_start) { out_glyphs.push(base.glyphs.get_ptr(gi)[0]); gi=gi+1u }
            var p0=ui_internal::text_pick_ctx(ctx,cps.get_ptr(r.start)[0],style)
            var shaped=false
            if(p0.found && p0.font!=null && p0.face < ctx.font_set.faces.size()) {
                var rec=ctx.font_set.faces.get_ptr(p0.face as size_t)
                var run_view=text.subview(r.byte_start as size_t,r.byte_end as size_t)
                var rtl=shaper_auto_rtl(r.script)
                if(c.direction==Direction.Rtl){rtl=true}
                var tg=vector<ShapedGlyph>()
                var wq:i32=0i32
                var rc=directwrite_shape_run(run_view,rec.path.to_view(),rec.face_index,directwrite_face_type(rec),style.size,rtl,shaper_features(style),r.byte_start,p0.face,p0.hash,0u32,&raw mut tg,&raw mut wq)
                if(rc==0 && tg.size()>0u) {
                    shaped=true; any_success=true
                    var k:size_t=0u
                    while(k<tg.size()){out_glyphs.push(tg.get_ptr(k)[0]);k=k+1u}
                }
                tg.release()
            }
            if(shaped) {
                while(gi<base_count && base.glyphs.get_ptr(gi).cluster<r.byte_end) { gi=gi+1u }
            } else {
                while(gi<base_count && base.glyphs.get_ptr(gi).cluster<r.byte_end) { out_glyphs.push(base.glyphs.get_ptr(gi)[0]); gi=gi+1u }
            }
            ri=ri+1u
        }
        while(gi<base_count) { out_glyphs.push(base.glyphs.get_ptr(gi)[0]); gi=gi+1u }
        if(!any_success) {
            out_glyphs.release();cps.release();byte_offsets.release();runs.release()
            return Result.Ok<TextShapeResult,UiError>(base)
        }
        if(has_ellipsis) { out_glyphs.push(ellipsis) }
        base.glyphs.release()
        base.glyphs=out_glyphs
        var rebuilt=shaper_auto_rebuild_lines(&base.lines,&base.glyphs,ellipsis,has_ellipsis)
        var rebuilt_width=rebuilt.width
        base.lines.release()
        base.lines=rebuilt.lines
        base.metrics.width=rebuilt_width
        cps.release();byte_offsets.release();runs.release()
        return Result.Ok<TextShapeResult,UiError>(base)
    }
}

public func shaper_shape(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints, script : u32) : Result<TextShapeResult,UiError> {
    if(ctx.shaper_kind==ShaperKind.Builtin || ctx.shaper_kind==ShaperKind.Fallback) {
        return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))
    }
    if(ctx.shaper_kind==ShaperKind.Auto) {
        // Auto is additive: no complex run or explicit feature means the
        // built-in result is returned untouched. A missing/failing HarfBuzz
        // bridge degrades to the same built-in result. On Windows a usable
        // DirectWrite backend shapes all runs (Latin + complex + fallback).
        if(directwrite_available()) {
            var dr=directwrite_shape_auto(ctx,text,style,c)
            if(dr is Result.Ok){return dr}
            return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))
        }
        return harfbuzz_shape_auto(ctx,text,style,c)
    }
    if(ctx.shaper_kind==ShaperKind.DirectWrite && directwrite_available()) {
        var d=directwrite_shape_auto(ctx,text,style,c)
        if(d is Result.Ok){return d}
        return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))
    }
    if(ctx.shaper_kind==ShaperKind.HarfBuzz && harfbuzz_available()) {
        var h=harfbuzz_shape(ctx,text,style,c,script)
        if(h is Result.Ok){return h}
        return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))
    }
    return Result.Err<TextShapeResult,UiError>(UiError.make(ErrorCode.Unsupported,"system shaper unavailable"))
}

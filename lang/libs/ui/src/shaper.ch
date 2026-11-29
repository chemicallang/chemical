// P2.5a shaper interface/vtable and built-in fallback. No platform shaper is
// claimed on this Linux host.
using std::vector;
using std::Result;
using std::string_view;

public enum ShaperKind { Builtin, Fallback, HarfBuzz, DirectWrite, CoreText }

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
    }
    return "unknown"
}
public func shaper_backend_available(kind : ShaperKind) : bool {
    if(kind==ShaperKind.Builtin || kind==ShaperKind.Fallback){return true}
    if(kind==ShaperKind.HarfBuzz){return harfbuzz_available()}
    return false
}
public func shaper_backend_blocked_reason(kind : ShaperKind) : string_view {
    if(kind==ShaperKind.HarfBuzz){return "no HarfBuzz bridge; built-in fallback is active"}
    if(kind==ShaperKind.DirectWrite){return "Windows DirectWrite SDK/runner unavailable"}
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
@extern func ui_hb_available() : int
@extern func ui_hb_shape(font_data : *u8, font_len : u32, face_index : u32, cps : *u32, count : u32, scale_q : i32, direction : i32, script : u32, feature_bits : u32, gids : *u32, adv : *i32, dx : *i32, dy : *i32, clusters : *u32, out_count : *u32) : i32
@extern func ui_ext_fribidi_available() : int
@extern func ui_ext_fribidi_reorder(cps : *u32, count : u32, base_dir : i32, visual : *u32, l2v : *i32, v2l : *i32, levels : *u8) : i32

public func harfbuzz_available() : bool { unsafe { return ui_hb_available()!=0 } }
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
    var cps=vector<u32>(); var i:size_t=0u
    while(i<text.size()){var u=text_utf8_next(text.data(),text.size(),i);if(u.step==0u){break};cps.push(u.cp);i=i+u.step}
    var vis=vector<u32>(); vis.resize(cps.size())
    var l2v=vector<i32>(); l2v.resize(cps.size()); var v2l=vector<i32>(); v2l.resize(cps.size())
    var lv=vector<u8>(); lv.resize(cps.size())
    if(cps.size()==0u){return BidiResult{available:fribidi_available(),base_rtl:base_rtl,codepoints:cps,visual:vis,logical_to_visual:l2v,visual_to_logical:v2l,levels:lv}}
    var bd:i32=0i32; if(base_rtl){bd=1i32}
    var r=0i32
    unsafe { r=ui_ext_fribidi_reorder(cps.data(),cps.size() as u32,bd,vis.data(),l2v.data(),v2l.data(),lv.data()) }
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
    var b=bidi_reorder(text,base_rtl); var idx=bidi_codepoint_index(text,logical_byte); return bidi_visual_for_logical(&b,idx)
}

func hb_script_tag(script : u32) : u32 {
    if(script==1u32){return 0x41726162u32}
    if(script==2u32){return 0x44657661u32}
    if(script==3u32){return 0x48616E69u32}
    return 0u32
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
        var p0=ui_internal::text_pick_ctx(ctx,cps.get_ptr(run_start)[0])
        if(!p0.found || p0.font==null){return Result.Err<TextShapeResult,UiError>(UiError.make(ErrorCode.Font,"no HarfBuzz face"))}
        var run_end=run_start+1u
        while(run_end<cps.size()) {
            var pn=ui_internal::text_pick_ctx(ctx,cps.get_ptr(run_end)[0])
            if(!pn.found || pn.face!=p0.face || pn.hash!=p0.hash){break}
            run_end=run_end+1u
        }
        var n=run_end-run_start; var cap:u32=n as u32*4u32+8u32
        var gids=vector<u32>(); gids.resize(cap as size_t); var adv=vector<i32>(); adv.resize(cap as size_t); var dx=vector<i32>(); dx.resize(cap as size_t); var dy=vector<i32>(); dy.resize(cap as size_t); var cl=vector<u32>(); cl.resize(cap as size_t); var oc:u32=cap
        var direction:i32=0i32
        var scr=shaper_script_of(cps.get_ptr(run_start)[0])
        if(scr==1u32 || scr==3u32){direction=5i32}
        else if(c.direction==Direction.Ltr){direction=4i32}else if(c.direction==Direction.Rtl){direction=5i32}
        var rc=ui_hb_shape(p0.font.data_view().data(),p0.font.data_size() as u32,p0.font.face_index_value() as u32,cps.data()+run_start,n as u32,(style.size*64.0f) as i32,direction,hb_script_tag(scr),shaper_features(style),gids.data(),adv.data(),dx.data(),dy.data(),cl.data(),&raw mut oc)
        if(rc!=0){gids.release();adv.release();dx.release();dy.release();cl.release();return Result.Err<TextShapeResult,UiError>(UiError.make(ErrorCode.Unsupported,"HarfBuzz shape failed"))}
        var gi:size_t=0u
        while(gi<oc as size_t) {
            var ci=run_start+cl.get_ptr(gi)[0] as size_t; var byte=0u32; if(ci<byte_offsets.size()){byte=byte_offsets.get_ptr(ci)[0]}
            base.glyphs.push(ShapedGlyph{face:p0.face,glyph_id:gids.get_ptr(gi)[0] as u16,cluster:byte,advance_q:adv.get_ptr(gi)[0],x_q:dx.get_ptr(gi)[0],y_q:dy.get_ptr(gi)[0],flags:0u32,kind:1u8,span:0u32,hash:p0.hash})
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
public func shaper_shape(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints, script : u32) : Result<TextShapeResult,UiError> {
    if(ctx.shaper_kind==ShaperKind.Builtin || ctx.shaper_kind==ShaperKind.Fallback) {
        return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))
    }
    if(ctx.shaper_kind==ShaperKind.HarfBuzz && harfbuzz_available()) {
        var h=harfbuzz_shape(ctx,text,style,c,script)
        if(h is Result.Ok){return h}
        return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))
    }
    return Result.Err<TextShapeResult,UiError>(UiError.make(ErrorCode.Unsupported,"system shaper unavailable"))
}

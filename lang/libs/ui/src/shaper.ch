// P2.5a shaper interface/vtable and built-in fallback. No platform shaper is
// claimed on this Linux host.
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
    return kind==ShaperKind.Builtin || kind==ShaperKind.Fallback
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
public func shaper_shape(ctx : &TextContext, text : string_view, style : TextStyle, c : TextConstraints, script : u32) : Result<TextShapeResult,UiError> {
    if(ctx.shaper_kind==ShaperKind.Builtin || ctx.shaper_kind==ShaperKind.Fallback) {
        return Result.Ok<TextShapeResult,UiError>(ui_internal::text_shape_run(ctx,text,style,c))
    }
    return Result.Err<TextShapeResult,UiError>(UiError.make(ErrorCode.Unsupported,"system shaper unavailable"))
}

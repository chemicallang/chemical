// P2.5a/P2.5c shaper interface and built-in fallback tests.
using std::Result;
using std::string_view;
using std::Unit;

public namespace shaper_tests {
func fail(name : *char) : bool { unsafe { printf("shaper FAIL %s\n", name) }; return false }
func set_for() : Result<TextFontSet,UiError> {
    var s=ui_internal::text_font_set_new()
    if(!ui_internal::text_font_set_add_path(&raw mut s,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")){return Result.Err<TextFontSet,UiError>(UiError.make(ErrorCode.Font,"asset"))}
    return Result.Ok<TextFontSet,UiError>(s)
}
func style() : TextStyle { return Theme.light().text(TextRole.Body) }
func constraints() : TextConstraints { return TextConstraints{max_width:0.0f,max_lines:0u16,wrap:WrapMode.NoWrap,overflow:TextOverflow.Clip,tab_size:4u8,direction:Direction.Ltr} }
func check_caps() : bool {
    var b=shaper_make(ShaperKind.Builtin)
    if(!b.caps.kerning || b.caps.ligatures || b.caps.complex_scripts || b.caps.features || b.caps.bidi){return fail("builtin-caps")}
    if(!shaper_backend_available(ShaperKind.Builtin) || shaper_backend_available(ShaperKind.DirectWrite) || shaper_backend_available(ShaperKind.CoreText)){return fail("availability")}
    if(shaper_backend_blocked_reason(ShaperKind.DirectWrite).size()==0u || shaper_backend_blocked_reason(ShaperKind.CoreText).size()==0u){return fail("blocked-reason")}
    return true
}
func check_report() : bool {
    var s=style(); s.features.ligatures=true; s.features.tabular_numbers=true
    var r=shaper_report(s,"Hello",0u32)
    if((r.unsupported_features&3u32)!=3u32 || r.supported){unsafe{printf("feature bits=%u supported=%d\n",r.unsupported_features,r.supported as int)};return fail("feature-report")}
    var a=shaper_report(style(),"مرحبا",0u32)
    if(a.unsupported_script!=1u32 || a.supported){return fail("script-report")}
    return true
}
func check_dispatch() : bool {
    var sr=set_for(); if(sr is Result.Err){return fail("set")}; var Ok(set)=sr else return false
    var ctx=ui_internal::text_context_from_set(&raw mut set)
    var s=style(); var c=constraints()
    var b=shaper_shape(&ctx,"AV",s,c,0u32)
    if(b is Result.Err){return fail("builtin-shape")}
    var Ok(bs)=b else return false
    if(bs.glyphs.size()!=2u || bs.lines.size()!=1u){return fail("builtin-run")}
    var w1=bs.metrics.width; bs.close()
    ctx.set_shaper(ShaperKind.DirectWrite)
    if(shaper_shape(&ctx,"AV",s,c,0u32) is Result.Ok){return fail("directwrite-claimed")}
    if(shaper_shape(&ctx,"AV",s,c,0u32) is Result.Err){ } else { return false }
    ctx.set_shaper(ShaperKind.Fallback)
    var f=shaper_shape(&ctx,"AV",s,c,0u32)
    if(f is Result.Err){return fail("fallback")}
    var Ok(fs)=f else return false
    if(fs.metrics.width!=w1){return fail("fallback-determinism")}
    unsafe{printf("shaper builtin=%s fallback=%s width=%.6f harfbuzz=%d\n",shaper_name(ShaperKind.Builtin).data(),shaper_name(ShaperKind.Fallback).data(),w1,harfbuzz_available() as int)}
    fs.close(); set.close()
    return true
}
func check_harfbuzz() : bool {
    if(!harfbuzz_available()){unsafe{printf("shaper HARFBUZZ BLOCKED unavailable\n")};return true}
    var s=ui_internal::text_font_set_new()
    if(!ui_internal::text_font_set_add_path(&raw mut s,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")){return fail("hb-asset")}
    var ar:string_view="/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf"
    if(fs::is_file(&path::PathBuf.from(ar).as_path())){if(!ui_internal::text_font_set_add_path(&raw mut s,ar)){return fail("hb-arabic")}}else{unsafe{printf("shaper ARABIC BLOCKED missing=NotoSansArabic\n")}}
    var ctx=ui_internal::text_context_from_set(&raw mut s); ctx.set_shaper(ShaperKind.HarfBuzz)
    var st=style(); var c=constraints()
    var l=shaper_shape(&ctx,"fi",st,c,0u32)
    if(l is Result.Ok){var Ok(ls)=l else return false;if(ls.glyphs.size()>2u){return fail("hb-liga-count")};ls.close()}
    if(fs::is_file(&path::PathBuf.from(ar).as_path())){
        var a=shaper_shape(&ctx,"مرحبا",st,c,1u32)
        if(a is Result.Err){return fail("hb-arabic-shape")}
        var Ok(As)=a else return false
        if(As.glyphs.size()==0u){return fail("hb-arabic-empty")}
        unsafe{printf("shaper harfbuzz_arabic_glyphs=%u width=%.3f\n",As.glyphs.size() as int,As.metrics.width)}
        As.close()
    }
    var b=bidi_reorder("abcمرحبا",false)
    if(!b.available || b.visual.size()!=b.codepoints.size() || b.logical_to_visual.size()!=b.codepoints.size()){return fail("fribidi")}
    unsafe{printf("shaper fribidi_available=%d base_level=%u\n",b.available as int,b.levels.get_ptr(0)[0] as int)}
    s.close()
    return true
}

public func run_shaper_tests() : bool {
    if(!check_caps()){return false}
    if(!check_report()){return false}
    if(!check_dispatch()){return false}
    if(!check_harfbuzz()){return false}
    return true
}
}

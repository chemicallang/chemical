// P2.5a/P2.5c shaper interface and built-in fallback tests.
using std::Result;
using std::string_view;
using std::Unit;

public namespace shaper_tests {
func fail(name : *char) : bool { unsafe { printf("shaper FAIL %s\n", name) }; return false }
func set_for() : Result<TextFontSet,UiError> {
    var s=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut s,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return Result.Err<TextFontSet,UiError>(UiError.make(ErrorCode.Font,"asset"))}
    return Result.Ok<TextFontSet,UiError>(s)
}
func style() : TextStyle { return Theme.light().text(TextRole.Body) }
func constraints() : TextConstraints { return TextConstraints{max_width:0.0f,max_lines:0u16,wrap:WrapMode.NoWrap,overflow:TextOverflow.Clip,tab_size:4u8,direction:Direction.Ltr} }
func check_caps() : bool {
    if(!ui_internal::shaping_ext_layout_ok()){return fail("shaping-ext-layout")}
    if(!ui_internal::shaping_ext_null_args_ok()){return fail("shaping-ext-null-args")}
    var b=shaper_make(ShaperKind.Builtin)
    if(!b.caps.kerning || b.caps.ligatures || b.caps.complex_scripts || b.caps.features || b.caps.bidi){return fail("builtin-caps")}
    if(!shaper_backend_available(ShaperKind.Builtin) || shaper_backend_available(ShaperKind.CoreText)){return fail("availability")}
    if(shaper_backend_blocked_reason(ShaperKind.CoreText).size()==0u){return fail("blocked-reason")}
    comptime if(def.windows) {
        if(!directwrite_layout_ok()){return fail("directwrite-layout")}
        if(!shaper_backend_available(ShaperKind.DirectWrite)){return fail("directwrite-available")}
        if(shaper_backend_blocked_reason(ShaperKind.DirectWrite).size()!=0u){return fail("directwrite-blocked-reason")}
        var dw=shaper_make(ShaperKind.DirectWrite)
        if(!dw.caps.kerning || !dw.caps.ligatures || !dw.caps.complex_scripts || !dw.caps.features){return fail("directwrite-caps")}
        if(dw.caps.bidi != directwrite_bidi_available()){return fail("directwrite-caps-bidi")}
        if(!shaper_name(ShaperKind.DirectWrite).equals_with_len("directwrite",11u)){return fail("directwrite-name")}
    } else {
        if(shaper_backend_available(ShaperKind.DirectWrite)){return fail("availability")}
        if(shaper_backend_blocked_reason(ShaperKind.DirectWrite).size()==0u){return fail("blocked-reason")}
    }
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
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var s=style(); var c=constraints()
    var b=shaper_shape(&ctx,"AV",s,c,0u32)
    if(b is Result.Err){return fail("builtin-shape")}
    var Ok(bs)=b else return false
    if(bs.glyphs.size()!=2u || bs.lines.size()!=1u){return fail("builtin-run")}
    var w1=bs.metrics.width; bs.close()
    comptime if(def.windows) {
        ctx.set_shaper(ShaperKind.DirectWrite)
        var d=shaper_shape(&ctx,"AV",s,c,0u32)
        if(d is Result.Err){return fail("directwrite-shape")}
        var Ok(ds)=d else return false
        if(ds.glyphs.size()==0u || ds.metrics.width<=0.0f){return fail("directwrite-run")}
        ds.close()
    } else {
        ctx.set_shaper(ShaperKind.DirectWrite)
        if(shaper_shape(&ctx,"AV",s,c,0u32) is Result.Ok){return fail("directwrite-claimed")}
        if(shaper_shape(&ctx,"AV",s,c,0u32) is Result.Err){ } else { return false }
    }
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
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut s,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return fail("hb-asset")}
    var ar:string_view="/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf"
    if(fs::is_file(&path::PathBuf.from(ar).as_path())){if(!unsafe(ui_internal::text_font_set_add_path(&raw mut s,ar))){return fail("hb-arabic")}}else{unsafe{printf("shaper ARABIC BLOCKED missing=NotoSansArabic\n")}}
    var ctx=unsafe(ui_internal::text_context_from_set(&raw mut s)); ctx.set_shaper(ShaperKind.HarfBuzz)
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

union AutoF32Bits {
    var f : float
    var u : u32
}
func autof32_bits(x : float) : u32 {
    unsafe { var v : AutoF32Bits; v.f = x; return v.u }
}
func same_float(a : float, b : float) : bool {
    return autof32_bits(a) == autof32_bits(b)
}
func same_glyph(a : ShapedGlyph, b : ShapedGlyph) : bool {
    return a.face==b.face && a.glyph_id==b.glyph_id && a.cluster==b.cluster &&
        a.advance_q==b.advance_q && a.x_q==b.x_q && a.y_q==b.y_q &&
        a.flags==b.flags && a.kind==b.kind && a.span==b.span && a.hash==b.hash
}
func same_shape(a : &TextShapeResult, b : &TextShapeResult) : bool {
    unsafe {
    if(a.glyphs.size()!=b.glyphs.size() || a.lines.size()!=b.lines.size() || a.truncated!=b.truncated){return false}
    var i:size_t=0u
    while(i<a.glyphs.size()) {
        if(!same_glyph(a.glyphs.get_ptr(i)[0],b.glyphs.get_ptr(i)[0])){return false}
        i=i+1u
    }
    i=0u
    while(i<a.lines.size()) {
        var x=a.lines.get_ptr(i)[0]; var y=b.lines.get_ptr(i)[0]
        if(x.start!=y.start || x.count!=y.count || x.byte_start!=y.byte_start || x.byte_end!=y.byte_end){return false}
        if(!same_float(x.x,y.x) || !same_float(x.baseline,y.baseline) || !same_float(x.width,y.width)){return false}
        i=i+1u
    }
    var am=a.metrics; var bm=b.metrics
    return same_float(am.width,bm.width) && same_float(am.height,bm.height) &&
        same_float(am.first_baseline,bm.first_baseline) && same_float(am.last_baseline,bm.last_baseline) &&
        same_float(am.line_gap,bm.line_gap) && am.lines==bm.lines && am.truncated==bm.truncated &&
        same_float(am.cap_height,bm.cap_height) && same_float(am.x_height,bm.x_height)
    }
}
func result_hash(a : &TextShapeResult) : u64 {
    unsafe {
    var h:u64=1469598103934665603u64
    var mix:u64=0u64
    var i:size_t=0u
    while(i<a.glyphs.size()) {
        var g=a.glyphs.get_ptr(i)[0]
        mix=(g.glyph_id as u64) | ((g.cluster as u64)<<16u64) | ((g.advance_q as u64)<<32u64)
        h=(h^mix)*1099511628211u64
        i=i+1u
    }
    h=(h^(autof32_bits(a.metrics.width) as u64))*1099511628211u64
    h=(h^(a.metrics.lines as u64))*1099511628211u64
    return h
    }
}
func add_if_present(set : *mut TextFontSet, p : string_view) : bool {
    if(!fs::is_file(&path::PathBuf.from(p).as_path())){return false}
    return unsafe(ui_internal::text_font_set_add_path(set,p))
}
func auto_set() : Result<TextFontSet,UiError> {
    var s=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut s,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return Result.Err<TextFontSet,UiError>(UiError.make(ErrorCode.Font,"asset"))}
    return Result.Ok<TextFontSet,UiError>(s)
}
func auto_complex_set() : Result<TextFontSet,UiError> {
    var s=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut s,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return Result.Err<TextFontSet,UiError>(UiError.make(ErrorCode.Font,"asset"))}
    var ar:string_view="/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf"
    var he:string_view="/usr/share/fonts/truetype/noto/NotoSansHebrew-Regular.ttf"
    var dv:string_view="/usr/share/fonts/truetype/noto/NotoSansDevanagari-Regular.ttf"
    var cj:string_view="/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf"
    if(!add_if_present(&raw mut s,ar) || !add_if_present(&raw mut s,he) || !add_if_present(&raw mut s,dv) || !add_if_present(&raw mut s,cj)) {
        s.close()
        return Result.Err<TextFontSet,UiError>(UiError.make(ErrorCode.Unsupported,"complex fonts missing"))
    }
    return Result.Ok<TextFontSet,UiError>(s)
}
func check_auto_caps() : bool {
    var a=shaper_make(ShaperKind.Auto)
    if(!shaper_name(ShaperKind.Auto).equals_with_len("auto",4u)){return fail("auto-name")}
    if(!shaper_backend_available(ShaperKind.Auto) || !a.caps.kerning){return fail("auto-available")}
    if(harfbuzz_available() && (!a.caps.complex_scripts || !a.caps.features || !a.caps.bidi)){return fail("auto-caps")}
    comptime if(def.windows) {
        if(!a.caps.ligatures || !a.caps.complex_scripts || !a.caps.features || a.caps.bidi != directwrite_bidi_available()){return fail("auto-directwrite-caps")}
    }
    unsafe{printf("shaper auto name=%s hb=%d caps_complex=%d\n",shaper_name(ShaperKind.Auto).data(),harfbuzz_available() as int,a.caps.complex_scripts as int)}
    return true
}
if(def.windows) {
func check_auto_latin() : bool {
    var sr=auto_set(); if(sr is Result.Err){return fail("auto-latin-set")}
    var Ok(set)=sr else return false
    var actx=unsafe(ui_internal::text_context_from_set(&raw mut set)); actx.set_shaper(ShaperKind.Auto)
    var samples : [7]string_view = ["Hello world","AVATAR fi 0123","The quick brown fox jumps over the lazy dog.","A","hello-world","hello\u00A0world","Kerning AV works."]
    // On Windows Auto selects DirectWrite for every run, not the built-in
    // shaper; verify Auto matches explicit DirectWrite byte-for-byte.
    if(!directwrite_available()){set.close();unsafe{printf("shaper auto latin BLOCKED directwrite unavailable\n")};return true}
    var dctx=unsafe(ui_internal::text_context_from_set(&raw mut set)); dctx.set_shaper(ShaperKind.DirectWrite)
    var wi:size_t=0u
    while(wi<7u) {
        var wc=constraints()
        if(wi==2u || wi==6u) { wc=TextConstraints{max_width:90.0f,max_lines:0u16,wrap:WrapMode.Wrap,overflow:TextOverflow.Clip,tab_size:4u8,direction:Direction.Ltr} }
        var wa=shaper_shape(&actx,samples[wi],style(),wc,0u32)
        var wd=shaper_shape(&dctx,samples[wi],style(),wc,0u32)
        if(wa is Result.Err || wd is Result.Err){return fail("auto-windows-shape")}
        var Ok(waa)=wa else return false; var Ok(wdd)=wd else return false
        if(waa.glyphs.size()==0u || waa.metrics.width<=0.0f){return fail("auto-windows-empty")}
        if(!same_shape(&waa,&wdd)){return fail("auto-windows-identical")}
        unsafe{printf("shaper auto_windows i=%u hash=%llu width=%.4f glyphs=%u\n",wi as int,result_hash(&waa),waa.metrics.width,waa.glyphs.size() as int)}
        waa.close(); wdd.close()
        wi=wi+1u
    }
    set.close()
    return true
}
} else {
func check_auto_latin() : bool {
    var sr=auto_set(); if(sr is Result.Err){return fail("auto-latin-set")}
    var Ok(set)=sr else return false
    var bctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var actx=unsafe(ui_internal::text_context_from_set(&raw mut set)); actx.set_shaper(ShaperKind.Auto)
    var samples : [7]string_view = ["Hello world","AVATAR fi 0123","The quick brown fox jumps over the lazy dog.","A","hello-world","hello\u00A0world","Kerning AV works."]
    var i:size_t=0u
    while(i<7u) {
        var c=constraints()
        if(i==2u || i==6u) { c=TextConstraints{max_width:90.0f,max_lines:0u16,wrap:WrapMode.Wrap,overflow:TextOverflow.Clip,tab_size:4u8,direction:Direction.Ltr} }
        var b=shaper_shape(&bctx,samples[i],style(),c,0u32)
        var a=shaper_shape(&actx,samples[i],style(),c,0u32)
        if(b is Result.Err || a is Result.Err){return fail("auto-latin-shape")}
        var Ok(bs)=b else return false; var Ok(As)=a else return false
        if(!same_shape(&bs,&As)){unsafe{printf("auto-latin mismatch i=%u bh=%llu ah=%llu\n",i as int,result_hash(&bs),result_hash(&As))};return fail("auto-latin-identical")}
        var bm=bctx.measure(samples[i],style(),c); var am=actx.measure(samples[i],style(),c)
        if(!same_float(bm.width,am.width) || !same_float(bm.height,am.height) || bm.lines!=am.lines){return fail("auto-latin-metrics")}
        unsafe{printf("shaper auto_latin i=%u hash=%llu width=%.4f\n",i as int,result_hash(&As),As.metrics.width)}
        bs.close(); As.close()
        i=i+1u
    }
    set.close()
    return true
}
}
func check_auto_features() : bool {
    if(!harfbuzz_available()){unsafe{printf("shaper auto features BLOCKED harfbuzz unavailable\n")};return true}
    var sr=auto_set(); if(sr is Result.Err){return fail("auto-feature-set")}
    var Ok(set)=sr else return false
    var actx=unsafe(ui_internal::text_context_from_set(&raw mut set)); actx.set_shaper(ShaperKind.Auto)
    var hctx=unsafe(ui_internal::text_context_from_set(&raw mut set)); hctx.set_shaper(ShaperKind.HarfBuzz)
    var bctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var fstyle=style(); fstyle.features.ligatures=true; fstyle.features.tabular_numbers=true
    var c=constraints()
    var a=shaper_shape(&actx,"fi 1234",fstyle,c,0u32)
    var h=shaper_shape(&hctx,"fi 1234",fstyle,c,0u32)
    var b=shaper_shape(&bctx,"fi 1234",style(),c,0u32)
    if(a is Result.Err || h is Result.Err || b is Result.Err){return fail("auto-feature-shape")}
    var Ok(af)=a else return false; var Ok(hf)=h else return false; var Ok(bf)=b else return false
    if(!same_shape(&af,&hf)){return fail("auto-feature-hb")}
    unsafe{printf("shaper auto_features fi_tnum_glyphs=%u builtin_glyphs=%u width=%.3f\n",af.glyphs.size() as int,bf.glyphs.size() as int,af.metrics.width)}
    af.close(); hf.close(); bf.close(); set.close()
    return true
}
func check_auto_complex() : bool {
    if(!harfbuzz_available()){unsafe{printf("shaper auto complex BLOCKED harfbuzz unavailable\n")};return true}
    var sr=auto_complex_set()
    if(sr is Result.Err){unsafe{printf("shaper auto complex BLOCKED missing fonts\n")};return true}
    var Ok(set)=sr else return false
    var bctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var actx=unsafe(ui_internal::text_context_from_set(&raw mut set)); actx.set_shaper(ShaperKind.Auto)
    var hctx=unsafe(ui_internal::text_context_from_set(&raw mut set)); hctx.set_shaper(ShaperKind.HarfBuzz)
    var st=style(); var c=constraints()
    // Pure runs must equal the explicit HarfBuzz path for scripts where the
    // existing explicit path has a script tag (Arabic, Devanagari, Han).
    var ar=shaper_shape(&actx,"مرحبا",st,c,0u32); var arh=shaper_shape(&hctx,"مرحبا",st,c,1u32)
    if(ar is Result.Err || arh is Result.Err){return fail("auto-arabic-shape")}
    var Ok(arA)=ar else return false; var Ok(arH)=arh else return false
    if(!same_shape(&arA,&arH)){return fail("auto-arabic-hb")}
    var dv=shaper_shape(&actx,"नमस्ते",st,c,0u32); var dvh=shaper_shape(&hctx,"नमस्ते",st,c,2u32)
    if(dv is Result.Err || dvh is Result.Err){return fail("auto-deva-shape")}
    var Ok(dvA)=dv else return false; var Ok(dvH)=dvh else return false
    if(!same_shape(&dvA,&dvH)){return fail("auto-deva-hb")}
    var han=shaper_shape(&actx,"世",st,c,0u32); var hanh=shaper_shape(&hctx,"世",st,c,3u32)
    if(han is Result.Err || hanh is Result.Err){return fail("auto-han-shape")}
    var Ok(hanA)=han else return false; var Ok(hanH)=hanh else return false
    if(!same_shape(&hanA,&hanH)){return fail("auto-han-hb")}
    var he=shaper_shape(&actx,"שלום",st,c,0u32)
    if(he is Result.Err){return fail("auto-hebrew-shape")}
    var Ok(heA)=he else return false
    if(heA.glyphs.size()==0u){return fail("auto-hebrew-empty")}
    // Mixed text: Latin prefix is untouched, complex clusters use real HB gids.
    var mixed:string_view="Hello مرحبا שלום नमस्ते 世界"
    var ma=shaper_shape(&actx,mixed,st,c,0u32); var mb=shaper_shape(&bctx,mixed,st,c,0u32)
    if(ma is Result.Err || mb is Result.Err){return fail("auto-mixed-shape")}
    var Ok(mixA)=ma else return false; var Ok(mixB)=mb else return false
    if(mixA.glyphs.size()<6u || mixB.glyphs.size()<6u){return fail("auto-mixed-small")}
    var i:size_t=0u
    while(i<6u) {
        if(!same_glyph(unsafe(mixA.glyphs.get_ptr(i)[0]),unsafe(mixB.glyphs.get_ptr(i)[0]))){return fail("auto-mixed-latin")}
        i=i+1u
    }
    var complex_glyphs:u32=0u; var differs=false; var sum: i32=0
    i=0u
    while(i<mixA.glyphs.size()) {
        var g=unsafe(mixA.glyphs.get_ptr(i)[0])
        if(g.cluster>=6u32) {
            complex_glyphs=complex_glyphs+1u32
            if(g.glyph_id==0u16){return fail("auto-mixed-tofu")}
            if(g.kind!=1u8){return fail("auto-mixed-kind")}
            if(i<mixB.glyphs.size() && !same_glyph(g,unsafe(mixB.glyphs.get_ptr(i)[0]))){differs=true}
        }
        if(g.cluster>=mixed.size() as u32){return fail("auto-mixed-cluster")}
        sum=sum+g.advance_q
        i=i+1u
    }
    if(complex_glyphs<4u32 || !differs){return fail("auto-mixed-not-hb")}
    if(!same_float((sum as float)/64.0f,mixA.metrics.width)){return fail("auto-mixed-advance-sum")}
    unsafe{printf("shaper auto_complex arabic=%u hebrew=%u deva=%u han=1 mixed_glyphs=%u complex=%u width=%.3f hash=%llu\n",arA.glyphs.size() as int,heA.glyphs.size() as int,dvA.glyphs.size() as int,mixA.glyphs.size() as int,complex_glyphs as int,mixA.metrics.width,result_hash(&mixA))}
    arA.close();arH.close();dvA.close();dvH.close();hanA.close();hanH.close();heA.close();mixA.close();mixB.close()
    set.close()
    return true
}
func check_auto_fallback() : bool {
    var sr=auto_complex_set()
    if(sr is Result.Err){unsafe{printf("shaper auto fallback BLOCKED missing fonts\n")};return true}
    var Ok(set)=sr else return false
    var bctx=unsafe(ui_internal::text_context_from_set(&raw mut set))
    var actx=unsafe(ui_internal::text_context_from_set(&raw mut set)); actx.set_shaper(ShaperKind.Auto)
    var st=style(); var c=constraints()
    var samples : [2]string_view = ["Hello مرحبا שלום नमस्ते 世界","مرحبا"]
    var ok=true
    var hb_was=harfbuzz_available()
    comptime if(def.windows) {
        directwrite_test_force_unavailable(true)
        if(directwrite_available()){return fail("auto-fallback-force-dw")}
    } else {
        harfbuzz_test_force_unavailable(true)
        if(harfbuzz_available()){return fail("auto-fallback-force-flag")}
    }
    var i:size_t=0u
    while(i<2u) {
        var a=shaper_shape(&actx,samples[i],st,c,0u32); var b=shaper_shape(&bctx,samples[i],st,c,0u32)
        if(a is Result.Err || b is Result.Err) { ok=false }
        else {
            var Ok(As)=a else return false
            var Ok(bs)=b else return false
            if(!same_shape(&As,&bs)) { ok=false }
            As.close(); bs.close()
        }
        i=i+1u
    }
    comptime if(def.windows) {
        directwrite_test_force_unavailable(false)
        if(!directwrite_available()){return fail("auto-fallback-dw-reload")}
    } else {
        harfbuzz_test_force_unavailable(false)
        // The force switch must not unload an already loaded handle.
        if(hb_was && !harfbuzz_available()){return fail("auto-fallback-unload")}
    }
    if(!ok){return fail("auto-fallback-determinism")}
    unsafe{printf("shaper auto fallback forced_unavailable matched builtin samples=2 hb_reloaded=%d\n",harfbuzz_available() as int)}
    set.close()
    return true
}
@direct_init
public struct AutoLatinApp { var nothing : u8 }
impl Application for AutoLatinApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("col"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(12.0f)).gap(Space.SM))
        b.child(root,col)
        var a=b.text(key("h"),"Auto Latin paragraph",Style.new().text(TextRole.H2).foreground(ColorToken.OnSurface)); b.child(col,a)
        var p=b.text(key("p"),"The quick brown fox jumps over the lazy dog. Kerning AV works.",Style.new().text(TextRole.Body).width(Dim.Px(260.0f)).height(Dim.Auto()).wrap(WrapMode.Wrap).foreground(ColorToken.OnSurface)); b.child(col,p)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func same_file(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a); var pb=path::PathBuf.from(b)
    var ra=fs::read(&pa.as_path()); var rb=fs::read(&pb.as_path())
    if(ra is Result.Err || rb is Result.Err){return false}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    if(da.size()!=db.size()){return false}
    var i:size_t=0u
    while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return false};i=i+1u}
    return true
}
func check_auto_latin_png() : bool {
    var app_b=AutoLatinApp{nothing:0u8}; var app_a=AutoLatinApp{nothing:0u8}
    var ob=Options.make(); ob.width=420; ob.height=180; ob.headless=true; ob.fixed_time=true; ob.max_frames=1u32; ob.scale=2.0f; ob.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
    comptime if(def.windows) {
        if(!directwrite_available()){unsafe{printf("shaper auto_latin_png BLOCKED directwrite unavailable\n")};return true}
        ob.shaper=ShaperKind.DirectWrite
    } else {
        ob.shaper=ShaperKind.Builtin
    }
    var oa=ob; oa.shaper=ShaperKind.Auto
    var pb=path::PathBuf.from("/tmp/auto_latin_builtin.png"); var pa=path::PathBuf.from("/tmp/auto_latin_auto.png")
    var rb=run_headless_shot(&mut app_b,ob,pb.as_view()); var ra=run_headless_shot(&mut app_a,oa,pa.as_view())
    if(rb is Result.Err || ra is Result.Err){return fail("auto-latin-png-shot")}
    if(!same_file(pb.as_view(),pa.as_view())){return fail("auto-latin-png-identical")}
    var rb2=fs::read(&pb.as_path())
    if(rb2 is Result.Err){return fail("auto-latin-png-read")}
    var Ok(d)=rb2 else return false
    unsafe{printf("shaper auto_latin_png identical bytes=%llu\n",d.size() as u64)}
    return true
}
func make_repeat(unit : string_view, target : size_t) : std::string {
    var s=std::string()
    while(s.size()<target){s.append_view(&unit)}
    return s
}
func check_auto_perf() : bool {
    var srb=auto_complex_set(); var sra=auto_complex_set()
    if(srb is Result.Err || sra is Result.Err){unsafe{printf("shaper auto perf BLOCKED missing fonts\n")};return true}
    var Ok(setb)=srb else return false; var Ok(seta)=sra else return false
    var bctx=unsafe(ui_internal::text_context_from_set(&raw mut setb))
    var actx=unsafe(ui_internal::text_context_from_set(&raw mut seta)); actx.set_shaper(ShaperKind.Auto)
    var latin1=make_repeat("The quick brown fox. ",1000u)
    var latin2=make_repeat("The quick brown fox. ",2000u)
    var mixed1=make_repeat("Hello مرحبا שלום नमस्ते 世界 ",1000u)
    var mixed2=make_repeat("Hello مرحبا שלום नमस्ते 世界 ",2000u)
    var st=style(); var c=constraints()
    var b1=ui_internal::text_shape_run(&bctx,latin1.to_view(),st,c); b1.close()
    var a1=shaper_shape(&actx,latin1.to_view(),st,c,0u32); if(a1 is Result.Ok){var Ok(v)=a1 else return false;v.close()}
    var b2=ui_internal::text_shape_run(&bctx,latin2.to_view(),st,c); b2.close()
    var a2=shaper_shape(&actx,latin2.to_view(),st,c,0u32); if(a2 is Result.Ok){var Ok(v)=a2 else return false;v.close()}
    var bm1=ui_internal::text_shape_run(&bctx,mixed1.to_view(),st,c); bm1.close()
    var am1=shaper_shape(&actx,mixed1.to_view(),st,c,0u32); if(am1 is Result.Ok){var Ok(v)=am1 else return false;v.close()}
    var bm2=ui_internal::text_shape_run(&bctx,mixed2.to_view(),st,c); bm2.close()
    var am2=shaper_shape(&actx,mixed2.to_view(),st,c,0u32); if(am2 is Result.Ok){var Ok(v)=am2 else return false;v.close()}
    // Warm timings (10 iterations each), same deterministic text.
    var t0=std::chrono::Instant.now(); var j:u32=0u32
    while(j<10u32){var q=ui_internal::text_shape_run(&bctx,latin1.to_view(),st,c);q.close();j=j+1u32}
    var tus_b1=t0.elapsed().as_micros() as double/10.0
    t0=std::chrono::Instant.now(); j=0u32
    while(j<10u32){var q=shaper_shape(&actx,latin1.to_view(),st,c,0u32);if(q is Result.Ok){var Ok(v)=q else return fail("auto-perf-shape");v.close()};j=j+1u32}
    var tus_a1=t0.elapsed().as_micros() as double/10.0
    t0=std::chrono::Instant.now(); j=0u32
    while(j<10u32){var q=ui_internal::text_shape_run(&bctx,mixed1.to_view(),st,c);q.close();j=j+1u32}
    var tus_bm1=t0.elapsed().as_micros() as double/10.0
    t0=std::chrono::Instant.now(); j=0u32
    while(j<10u32){var q=shaper_shape(&actx,mixed1.to_view(),st,c,0u32);if(q is Result.Ok){var Ok(v)=q else return fail("auto-perf-shape");v.close()};j=j+1u32}
    var tus_am1=t0.elapsed().as_micros() as double/10.0
    t0=std::chrono::Instant.now(); j=0u32
    while(j<10u32){var q=ui_internal::text_shape_run(&bctx,latin2.to_view(),st,c);q.close();j=j+1u32}
    var tus_b2=t0.elapsed().as_micros() as double/10.0
    t0=std::chrono::Instant.now(); j=0u32
    while(j<10u32){var q=shaper_shape(&actx,latin2.to_view(),st,c,0u32);if(q is Result.Ok){var Ok(v)=q else return fail("auto-perf-shape");v.close()};j=j+1u32}
    var tus_a2=t0.elapsed().as_micros() as double/10.0
    t0=std::chrono::Instant.now(); j=0u32
    while(j<10u32){var q=ui_internal::text_shape_run(&bctx,mixed2.to_view(),st,c);q.close();j=j+1u32}
    var tus_bm2=t0.elapsed().as_micros() as double/10.0
    t0=std::chrono::Instant.now(); j=0u32
    while(j<10u32){var q=shaper_shape(&actx,mixed2.to_view(),st,c,0u32);if(q is Result.Ok){var Ok(v)=q else return fail("auto-perf-shape");v.close()};j=j+1u32}
    var tus_am2=t0.elapsed().as_micros() as double/10.0
    unsafe{printf("shaper auto_perf warm_us latin1k b=%.0f a=%.0f latin2k b=%.0f a=%.0f mixed1k b=%.0f a=%.0f mixed2k b=%.0f a=%.0f\n",tus_b1,tus_a1,tus_b2,tus_a2,tus_bm1,tus_am1,tus_bm2,tus_am2)}
    setb.close(); seta.close()
    return true
}

public func run_shaper_tests() : bool {
    if(!check_caps()){return false}
    if(!check_report()){return false}
    if(!check_dispatch()){return false}
    if(!check_harfbuzz()){return false}
    if(!check_auto_caps()){return false}
    if(!check_auto_latin()){return false}
    if(!check_auto_features()){return false}
    if(!check_auto_complex()){return false}
    if(!check_auto_fallback()){return false}
    if(!check_auto_latin_png()){return false}
    if(!check_auto_perf()){return false}
    return true
}
}

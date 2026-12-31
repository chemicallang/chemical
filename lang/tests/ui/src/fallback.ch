// P2.1c deterministic fallback, pinned strict policy and missing/unsupported records.
using std::Option;
using std::Result;
using std::string;
using std::string_view;

public namespace fallback_tests {

func fail(name : *char) : bool { unsafe { printf("fallback FAIL %s\n", name) }; return false }
func ui_style() : ui_fonts::FontStyleSpec {
    return ui_fonts::FontStyleSpec { family:FontFamily.Ui, family_name:string_view(""), weight:400u16, italic:false }
}
func open_provider() : Result<ui_fonts::FontProvider,FontError> {
    var p=ui_fonts::FontProvider.new(512u32,8u32,512u32,33554432u64)
    var n=p.discover()
    if(n==0u32){return Result.Err<ui_fonts::FontProvider,FontError>(FontError.NotFound(string("system fonts")))}
    return Result.Ok<ui_fonts::FontProvider,FontError>(p)
}
func want(provider : *mut ui_fonts::FontProvider, family : string_view) : Option<FontHandle> {
    var h=unsafe(provider.find(family,400u16,false))
    if(h is Result.Ok){var Ok(v)=h else return Option.None<FontHandle>(); return Option.Some<FontHandle>(v)}
    return Option.None<FontHandle>()
}
func outcome_key(o : ui_fonts::FallbackOutcome) : string {
    switch(o) {
        Covered(v)=>{var s=string(); s.append_view(&v.family.to_view()); s.append('|'); s.append_view(&v.path.to_view()); s.append('|'); s.append_view(&v.sha256.to_view()); return s}
        Missing(v)=>{return string("missing")}
        Unsupported(v)=>{var s=string("unsupported|");s.append_view(&v.run.family.to_view());return s}
        ColorBitmap(v)=>{var s=string("bitmap|");s.append_view(&v.run.family.to_view());return s}
        Exhausted(v)=>{return string("exhausted")}
    }
}
func deterministic_order() : bool {
    var a=open_provider(); if(a is Result.Err){unsafe{printf("fallback BLOCKED no system fonts\n")};return true}
    var Ok(p1)=a else return false
    var b=open_provider(); if(b is Result.Err){p1.close();return fail("second-provider")}
    var Ok(p2)=b else return false
    if(p1.face_count()!=p2.face_count()){p1.close();p2.close();return fail("face-count")}
    var i:u32=0u
    while(i<p1.face_count() && i<32u32) {
        var f1=p1.face_at(i); var f2=p2.face_at(i)
        if(f1.is_none()||f2.is_none()){p1.close();p2.close();return fail("face-missing")}
        var Some(x)=f1 else return false; var Some(y)=f2 else return false
        if(!x.family.equals(&y.family)||!x.path.equals(&y.path)||!x.sha256.equals(&y.sha256)){p1.close();p2.close();return fail("order")}
        i=i+1u
    }
    var st=ui_style()
    var o1=unsafe(ui_fonts::fallback_for(&raw mut p1,0x41u32,&st,Option.None<FontHandle>(),false))
    var o2=unsafe(ui_fonts::fallback_for(&raw mut p2,0x41u32,&st,Option.None<FontHandle>(),false))
    var k1=outcome_key(o1); var k2=outcome_key(o2)
    if(!k1.to_view().equals(&k2.to_view())){p1.close();p2.close();return fail("fallback-order")}
    unsafe{printf("fallback order stable keys=%s faces=%u\n",k1.data(),p1.face_count())}
    p1.close();p2.close();return true
}
func coverage() : bool {
    var op=open_provider(); if(op is Result.Err){unsafe{printf("fallback BLOCKED no system fonts\n")};return true}
    var Ok(p)=op else return false
    var st=ui_style()
    var latin=unsafe(ui_fonts::fallback_for(&raw mut p,0x41u32,&st,Option.None<FontHandle>(),false))
    switch(latin) { Covered(v)=>{if(v.sha256.size()!=64u||v.family.size()==0u){p.close();return fail("latin-record")}} Missing(v)=>{p.close();return fail("latin-missing")} Unsupported(v)=>{p.close();return fail("latin-unsupported")} ColorBitmap(v)=>{p.close();return fail("latin-bitmap")} Exhausted(v)=>{p.close();return fail("latin-exhausted")} }
    var cjk=unsafe(ui_fonts::fallback_for(&raw mut p,0x4E2Du32,&st,Option.None<FontHandle>(),false))
    var cjk_ok=false
    switch(cjk) { Covered(v)=>{cjk_ok=true;unsafe{printf("fallback cjk=%s sha=%s\n",v.family.data(),v.sha256.data())}} Unsupported(v)=>{cjk_ok=true;unsafe{printf("fallback cjk unsupported=%s\n",v.run.family.data())}} Missing(v)=>{ } ColorBitmap(v)=>{cjk_ok=true} Exhausted(v)=>{ } }
    if(!cjk_ok){p.close();return fail("cjk")}
    var emoji=unsafe(ui_fonts::fallback_for(&raw mut p,0x1F600u32,&st,Option.None<FontHandle>(),false))
    var emoji_ok=false
    switch(emoji) { Covered(v)=>{emoji_ok=true} Unsupported(v)=>{emoji_ok=true} Missing(v)=>{ } ColorBitmap(v)=>{emoji_ok=true} Exhausted(v)=>{ } }
    if(!emoji_ok){p.close();return fail("emoji")}
    var missing=unsafe(ui_fonts::fallback_for(&raw mut p,0x10FFFFu32,&st,Option.None<FontHandle>(),false))
    var exhausted=false
    switch(missing) { Exhausted(v)=>{exhausted=v.attempted>0u32} Missing(v)=>{ } Covered(v)=>{p.close();return fail("missing-covered")} Unsupported(v)=>{ } ColorBitmap(v)=>{ } }
    if(!exhausted){p.close();return fail("exhausted")}
    p.close();return true
}
func pinned_policy() : bool {
    var op=open_provider(); if(op is Result.Err){unsafe{printf("fallback BLOCKED no system fonts\n")};return true}
    var Ok(p)=op else return false
    var st=ui_style()
    var lh=want(&raw mut p,string_view("Liberation Sans"))
    if(lh.is_none()){unsafe{printf("fallback BLOCKED no Liberation Sans\n")};p.close();return true}
    var Some(lpin)=lh else return false
    var pin=Option.Some<FontHandle>(lpin)
    var strict_cjk=unsafe(ui_fonts::fallback_for(&raw mut p,0x4E2Du32,&st,pin,true))
    var strict_missing=false
    switch(strict_cjk) { Missing(v)=>{strict_missing=v.pinned && v.strict && v.notdef} Covered(v)=>{ } Unsupported(v)=>{ } ColorBitmap(v)=>{ } Exhausted(v)=>{ } }
    if(!strict_missing){p.close();return fail("strict-fallback")}
    var loose_cjk=unsafe(ui_fonts::fallback_for(&raw mut p,0x4E2Du32,&st,pin,false))
    var loose_ok=false
    switch(loose_cjk) { Covered(v)=>{loose_ok=!v.from_pin} Unsupported(v)=>{loose_ok=!v.run.from_pin} Missing(v)=>{ } ColorBitmap(v)=>{loose_ok=!v.run.from_pin} Exhausted(v)=>{ } }
    if(!loose_ok){unsafe{printf("fallback loose CJK BLOCKED\n")}}
    var em=want(&raw mut p,string_view("Noto Color Emoji"))
    if(em.is_some()) {
        var Some(eh)=em else return false
        var eo=unsafe(ui_fonts::fallback_for(&raw mut p,0x1F600u32,&st,Option.Some<FontHandle>(eh),true))
        var bitmap=false
        switch(eo) { ColorBitmap(v)=>{bitmap=true} Covered(v)=>{ } Unsupported(v)=>{ } Missing(v)=>{ } Exhausted(v)=>{ } }
        if(!bitmap){p.close();return fail("emoji-bitmap-policy")}
    } else { unsafe{printf("fallback EMOJI face BLOCKED\n")} }
    var cff=want(&raw mut p,string_view("Noto Sans CJK KR"))
    if(cff.is_some()) {
        var Some(ch)=cff else return false
        var co=unsafe(ui_fonts::fallback_for(&raw mut p,0x4E2Du32,&st,Option.Some<FontHandle>(ch),true))
        var unsupported=false
        switch(co) { Unsupported(v)=>{unsupported=v.kind==1u8} Covered(v)=>{ } ColorBitmap(v)=>{ } Missing(v)=>{ } Exhausted(v)=>{ } }
        if(!unsupported){p.close();return fail("cff-outline-policy")}
    } else { unsafe{printf("fallback CFF face BLOCKED\n")} }
    p.close();return true
}
func report_and_closed() : bool {
    var op=open_provider(); if(op is Result.Err){unsafe{printf("fallback BLOCKED no system fonts\n")};return true}
    var Ok(p)=op else return false
    var st=ui_style()
    var report=unsafe(ui_fonts::fallback_report(&raw mut p,string_view("A中😀"),&st,Option.None<FontHandle>(),false))
    if(report.results.size()!=3u){p.close();return fail("report-count")}
    if(report.covered+report.unsupported+report.color_bitmap+report.missing+report.exhausted != 3u32){p.close();return fail("report-total")}
    p.close()
    var stale=unsafe(ui_fonts::fallback_for(&raw mut p,0x41u32,&st,Option.None<FontHandle>(),false))
    switch(stale) { Missing(v)=>{ } Covered(v)=>{return fail("closed-provider")} Unsupported(v)=>{return fail("closed-provider")} ColorBitmap(v)=>{return fail("closed-provider")} Exhausted(v)=>{return fail("closed-provider")} }
    return true
}
public func run_fallback() : bool {
    if(!deterministic_order()){return false}
    if(!coverage()){return false}
    if(!pinned_policy()){return false}
    if(!report_and_closed()){return false}
    return true
}
}

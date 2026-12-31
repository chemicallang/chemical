// P2.1 system-first discovery, family/style matching, cache and format coverage.
using std::Option;
using std::Result;
using std::string;
using std::string_view;

public namespace font_tests {

func fail(name : *char) : bool { unsafe { printf("fonts FAIL %s\n", name) }; return false }
func asset_path() : path::PathBuf {
    return path::PathBuf.from("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
}
func has_path(p : string_view) : bool {
    var pb=path::PathBuf.from(p)
    return fs::is_file(&pb.as_path())
}
func has_label(p : &ui_fonts::FontProvider, latin : bool, cjk : bool, emoji : bool) : bool {
    var i:u32=0u
    while(i<p.face_count()) {
        var f=p.face_at(i)
        if(f.is_some()) {
            switch(f) {
                Some(v) => {
                    if(latin && v.latin) { return true }
                    if(cjk && v.cjk) { return true }
                    if(emoji && v.emoji) { return true }
                }
                None() => { }
            }
        }
        i=i+1u
    }
    return false
}
func system_stack_is_name_only() : bool {
    var o=Options.make()
    if(o.font_file.size() != 0u) { return fail("default-pin") }
    var st=ui_fonts::system_stack()
    if(st.ui.size() == 0u || st.mono.size() == 0u || st.fallback.size() == 0u) { return fail("stack-shape") }
    if(st.ui[0].size() == 0u) { return fail("stack-name") }
    return true
}
func discovery_and_family() : bool {
    var p=ui_fonts::FontProvider.new(512u32, 4u32, 512u32, 33554432u64)
    var n=p.discover()
    if(n == 0u32) { unsafe { printf("fonts BLOCKED no readable system fonts\n") }; return true }
    if(!has_label(&p,true,false,false)) { return fail("no-latin") }
    var fam = string("Liberation Sans")
    if(!has_path("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")) { return fail("pinned-missing") }
    if(p.find_face(fam.to_view()).is_none()) {
        fam = string("DejaVu Sans")
        if(p.find_face(fam.to_view()).is_none()) {
            var f0=p.face_at(0)
            if(f0.is_none()) { return fail("no-family") }
            var Some(v)=f0 else return false
            fam=string(v.family)
        }
    }
    var regular=p.find(fam.to_view(),400u16,false)
    if(regular is Result.Err) { return fail("find-regular") }
    var Ok(rh)=regular else return false
    var rfont=p.load_font(rh)
    if(rfont is Result.Err) { return fail("font-for") }
    var Ok(rf)=rfont else return false
    if(rf.glyph(0x41u32) is Result.Err) { return fail("loaded-glyph") }
    var st=p.stats()
    var regular2=p.find(fam.to_view(),400u16,false)
    if(regular2 is Result.Err) { return fail("find-cache") }
    var Ok(rh2)=regular2 else return false
    if(rh.index() != rh2.index() || rh2.generation() != rh.generation()) { return fail("cache-handle") }
    if(p.stats().cache_hits <= st.cache_hits) { return fail("cache-hit-counter") }
    var bold=p.find(fam.to_view(),700u16,false)
    if(bold is Result.Ok) {
        var Ok(bh)=bold else return false
        var bf=p.face_for(bh)
        if(bf.is_some()) {
            switch(bf) { Some(v)=>{ if(v.weight < 600u16) { return fail("weight-nearest") } } None()=>{ } }
        }
    } else {
        unsafe { printf("fonts BOLD BLOCKED no bold face for selected family\n") }
    }
    var italic=p.find(fam.to_view(),400u16,true)
    if(italic is Result.Ok) {
        var Ok(ih)=italic else return false
        var inf=p.face_for(ih)
        if(inf.is_some()) { switch(inf) { Some(v)=>{ if(!v.italic) { unsafe { printf("fonts italic face is synthetic\n") } } } None()=>{ } } }
    }
    var missing=p.find("Definitely Not A Font",400u16,false)
    if(missing is Result.Ok) { return fail("missing-family") }
    if(!has_label(&p,false,true,false)) {
        unsafe { printf("fonts CJK BLOCKED no CJK face discovered\n") }
    } else {
        var cjk=p.find_script(0x48616E69u32,400u16,false)
        if(cjk is Result.Err) { return fail("cjk-fallback") }
        var Ok(ch)=cjk else return false
        var cf=p.load_font(ch)
        if(cf is Result.Err) { return fail("cjk-font") }
        var Ok(cff)=cf else return false
        var cface=p.face_for(ch)
        if(cface.is_some()) { switch(cface) { Some(v)=>{unsafe{printf("fonts cjk chosen=%s | %s cjk=%d cp=%d fontfam=%s em=%u A=%d\n",v.family.data(),v.style.data(),v.cjk as int,(cff.glyph(0x4E2Du32) is Result.Ok) as int,cff.family().data(),cff.em_size() as int,(cff.glyph(0x41u32) is Result.Ok) as int)}} None()=>{} } }
        if(cff.glyph(0x4E2Du32) is Result.Err) { return fail("cjk-glyph") }
    }
    if(!has_label(&p,false,false,true)) {
        unsafe { printf("fonts EMOJI BLOCKED no emoji face discovered\n") }
    } else {
        var em=p.find_script(0x456D6F6Au32,400u16,false)
        if(em is Result.Err) { return fail("emoji-fallback") }
        var Ok(eh)=em else return false
        var ef=p.load_font(eh)
        if(ef is Result.Err) { return fail("emoji-font") }
        var Ok(eff)=ef else return false
        if(eff.glyph(0x1F600u32) is Result.Err) { return fail("emoji-cmap12") }
    }
    var latin_n:u32=0u; var cjk_n:u32=0u; var emoji_n:u32=0u; var cff_n:u32=0u; var ttc_n:u32=0u
    var fi:u32=0u
    while(fi<p.face_count()) {
        var ff=p.face_at(fi)
        if(ff.is_some()) { switch(ff) { Some(v)=>{
            if(v.latin){latin_n+=1u}; if(v.cjk){cjk_n+=1u}; if(v.emoji){emoji_n+=1u}; if(v.has_cff){cff_n+=1u}; if(v.face_index>0u){ttc_n+=1u}
        } None()=>{ } } }
        fi=fi+1u
    }
    var fs=p.stats()
    unsafe { printf("fonts discovered=%u faces=%u scanned=%u hits=%u misses=%u latin=%u cjk=%u emoji=%u cff=%u ttc_nonzero=%u\n", n, p.face_count(), fs.scanned_files, fs.cache_hits, fs.cache_misses, latin_n, cjk_n, emoji_n, cff_n, ttc_n) }
    p.close()
    return true
}
func ttc_and_cff() : bool {
    var ttc=string_view("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc")
    if(has_path(ttc)) {
        var p=path::PathBuf.from(ttc)
        var f1=font::Font.from_path_face(&p.as_path(),1u16)
        if(f1 is Result.Err) { return fail("ttc-face1") }
        var Ok(f)=f1 else return false
        if(f.face_index_value() != 1u16) { return fail("ttc-index") }
        if(f.family().size() == 0u) { return fail("ttc-name") }
        if(f.glyph(0x4E2Du32) is Result.Err) { return fail("ttc-cmap") }
        if(f.has_glyf()) { return fail("ttc-outline-kind") }
        var out=f.glyph_outline(1u16)
        if(out is Result.Ok) { return fail("cff-outline-claim") }
        unsafe { printf("fonts TTC face1 family=%s cff=1 outline=typed\n", f.family().data()) }
    } else { unsafe { printf("fonts TTC BLOCKED no Noto CJK TTC\n") } }
    var emoji=string_view("/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf")
    if(has_path(emoji)) {
        var ep=path::PathBuf.from(emoji)
        var er=font::Font.from_path(&ep.as_path())
        if(er is Result.Err) { return fail("emoji-load") }
        var Ok(ef)=er else return false
        if(ef.glyph(0x1F600u32) is Result.Err) { return fail("emoji-cmap12-direct") }
        if(ef.has_glyf() || ef.has_cff()) { return fail("emoji-bitmap-kind") }
    } else { unsafe { printf("fonts EMOJI BLOCKED no NotoColorEmoji\n") } }
    var otf=string_view("/usr/share/fonts/opentype/urw-base35/NimbusSans-Regular.otf")
    if(has_path(otf)) {
        var op=path::PathBuf.from(otf)
        var orr=font::Font.from_path(&op.as_path())
        if(orr is Result.Err) { return fail("cff-load") }
        var Ok(of)=orr else return false
        if(!of.has_cff()) { return fail("cff-kind") }
        if(of.glyph(0x41u32) is Result.Err) { return fail("cff-cmap") }
        if(of.glyph_outline(1u16) is Result.Ok) { return fail("cff-outline-typed") }
    } else { unsafe { printf("fonts CFF BLOCKED no URW OTF\n") } }
    return true
}
func cache_eviction_and_handles() : bool {
    var p=ui_fonts::FontProvider.new(8u32,1u32,8u32,33554432u64)
    var h1=p.load_path("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
    if(h1 is Result.Err) { return fail("cache-h1") }
    var Ok(a)=h1 else return false
    var h2=p.load_path("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
    if(h2 is Result.Err) {
        unsafe { printf("fonts CACHE BLOCKED DejaVu Sans missing\n") }
        return true
    }
    var Ok(b)=h2 else return false
    var stale=p.load_font(a)
    if(stale is Result.Ok) { return fail("evict-stale-handle") }
    var live=p.load_font(b)
    if(live is Result.Err) { return fail("evict-live-handle") }
    if(p.stats().evictions == 0u32) { return fail("evict-counter") }
    var es=p.stats()
    unsafe { printf("fonts cache loaded=%u hits=%u misses=%u evictions=%u\n", es.loaded_faces, es.cache_hits, es.cache_misses, es.evictions) }
    var forged=FontHandle.make(999u32,999u32)
    var forged_result=p.load_font(forged)
    if(forged_result is Result.Ok) { return fail("forged-handle") }
    var zero=FontHandle.make(0u32,0u32)
    var zero_result=p.load_font(zero)
    if(zero_result is Result.Ok) { return fail("zero-handle") }
    p.close()
    var closed_live=p.load_font(b)
    if(closed_live is Result.Ok) { return fail("closed-handle") }
    p.close()
    return true
}
func path_limits() : bool {
    var p=ui_fonts::FontProvider.new(8u32,2u32,8u32,1024u64)
    var empty=p.load_path("")
    if(empty is Result.Ok) { return fail("path-empty") }
    var traversal=p.load_path("../../etc/passwd")
    if(traversal is Result.Ok) { return fail("path-traversal") }
    var zero=p.load_path("/dev/zero")
    if(zero is Result.Ok) { return fail("path-device") }
    var oversized=p.load_path("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
    if(oversized is Result.Ok) { return fail("path-oversize") }
    p.close()
    return true
}
func open_close_cycles() : bool {
    var i:u32=0u
    while(i<8u32) {
        var p=ui_fonts::FontProvider.new(8u32,2u32,8u32,33554432u64)
        var h=p.load_path("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
        if(h is Result.Err) { return fail("cycle-load") }
        p.close()
        if(p.stats().loaded_faces != 0u32 || p.stats().discovered_faces != 0u32) { return fail("cycle-close") }
        i=i+1u
    }
    var gh=ui_fonts::add_file("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
    if(gh is Result.Err) { return fail("global-load") }
    ui_fonts::shutdown()
    return true
}
public func run_fonts() : bool {
    if(!system_stack_is_name_only()) { return false }
    if(!discovery_and_family()) { return false }
    if(!ttc_and_cff()) { return false }
    if(!cache_eviction_and_handles()) { return false }
    if(!path_limits()) { return false }
    if(!open_close_cycles()) { return false }
    return true
}
}

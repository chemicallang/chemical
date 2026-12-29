// P2.1c deterministic per-codepoint fallback policy. This is a selection and
// reporting layer only; P2.3 owns shaping and P2.2 owns rasterization.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_fonts {

@direct_init
public struct FontStyleSpec {
    var family : FontFamily
    var family_name : string_view
    var weight : u16
    var italic : bool
}

@direct_init
public struct FallbackRun {
    var codepoint : u32
    var handle : FontHandle
    var family : string
    var path : string
    var sha256 : string
    var glyph_id : u16
    var outline_kind : u8       // 1 glyf, 2 CFF/CFF2, 3 color/bitmap-only
    var from_pin : bool
    var from_fallback : bool
}

@direct_init
public struct FallbackMissing {
    var codepoint : u32
    var script : u32
    var pinned : bool
    var strict : bool
    var notdef : bool           // P2.2 renders tofu/notdef; no fake glyph here
    var reason : u8              // 1 strict pin missing, 2 no faces, 3 no covering face
}

@direct_init
public struct FallbackUnsupported {
    var run : FallbackRun
    var kind : u8               // 1 CFF/composite outline, 2 color bitmap
}

@direct_init
public struct FallbackExhausted {
    var codepoint : u32
    var script : u32
    var pinned : bool
    var attempted : u32
}

public variant FallbackOutcome {
    Covered(value : FallbackRun)
    Missing(value : FallbackMissing)
    Unsupported(value : FallbackUnsupported)
    ColorBitmap(value : FallbackUnsupported)
    Exhausted(value : FallbackExhausted)
}

@direct_init
public struct FallbackReport {
    var results : vector<FallbackOutcome>
    var covered : u32
    var missing : u32
    var unsupported : u32
    var color_bitmap : u32
    var exhausted : u32
}

func codepoint_script(cp : u32) : u32 {
    if(cp >= 0x0600u32 && cp <= 0x06FFu32) { return 0x41726162u32 } // Arabic
    if(cp >= 0x0750u32 && cp <= 0x077Fu32) { return 0x41726162u32 }
    if(cp >= 0x0900u32 && cp <= 0x097Fu32) { return 0x44657661u32 } // Devanagari
    if((cp >= 0x4E00u32 && cp <= 0x9FFFu32) || (cp >= 0x3400u32 && cp <= 0x4DBFu32) ||
       (cp >= 0x20000u32 && cp <= 0x2FA1Fu32) || (cp >= 0xF900u32 && cp <= 0xFAFFu32)) { return 0x48616E69u32 } // CJK
    if((cp >= 0x1F000u32 && cp <= 0x1FAFFu32) || (cp >= 0x2600u32 && cp <= 0x27BFu32)) { return 0x456D6F6Au32 } // Emoji
    return 0x4C61746Eu32 // Latin/UI default
}

func style_score(face : FontFace, style : &FontStyleSpec) : i32 {
    var score = weight_distance(face.weight, style.weight)
    if(face.italic != style.italic) { score = score + 20i32 }
    if(face.italic && !style.italic) { score = score + 2i32 }
    return score
}

func name_rank(names : &[string], family : string_view) : u32 {
    var i:size_t=0u
    while(i<names.size()) {
        var nv=unsafe(names.at(i).to_view())
        if(lower_compare(nv, family) == 0i32) { return i as u32 }
        i=i+1u
    }
    return 0xFFFFu32
}

func candidate_less(provider : *mut FontProvider, a : u32, b : u32, names : &[string], style : &FontStyleSpec) : bool {
    unsafe {
        var fa=provider.face_at(a); var fb=provider.face_at(b)
        if(fa.is_none() || fb.is_none()) { return a < b }
        var Some(x)=fa else return false; var Some(y)=fb else return false
        var rx=name_rank(names,x.family); var ry=name_rank(names,y.family)
        if(rx != ry) { return rx < ry }
        var sx=style_score(x,style); var sy=style_score(y,style)
        if(sx != sy) { return sx < sy }
        var c=lower_compare(x.path,y.path)
        if(c != 0i32) { return c < 0i32 }
        if(x.face_index != y.face_index) { return x.face_index < y.face_index }
        return lower_compare(x.sha256,y.sha256) < 0i32
    }
}

func ordered_names(style : &FontStyleSpec, script : u32) : vector<string> {
    var out=vector<string>()
    if(style.family_name.size() > 0u) { out.push(string(style.family_name)) }
    var st=FontStack.system()
    var i:size_t=0u
    if(style.family == FontFamily.Mono) {
        while(i<st.mono.size()) { out.push(string(st.mono[i])); i=i+1u }
    } else {
        while(i<st.ui.size()) { out.push(string(st.ui[i])); i=i+1u }
    }
    i=0u
    while(i<st.fallback.size()) {
        var fb=st.fallback[i]
        if(fb.script == script) {
            var j:size_t=0u
            while(j<fb.families.size()) { out.push(string(fb.families[j])); j=j+1u }
        }
        i=i+1u
    }
    return out
}

func ordered_candidates(provider : *mut FontProvider, script : u32, style : &FontStyleSpec) : vector<u32> {
    unsafe {
        var names=ordered_names(style,script)
        var out=vector<u32>()
        var i:size_t=0u
        while(i<provider.face_count() as size_t) { out.push(i as u32); i=i+1u }
        // Stable insertion sort over the deterministic face/candidate fields.
        var a:size_t=1u
        while(a<out.size()) {
            var v=out.get_ptr(a)[0]; var b=a
            while(b>0u) {
                var prev=out.get_ptr(b-1u)[0]
                if(!candidate_less(provider, v, prev, names.as_span(), style)) { break }
                out.get_ptr(b)[0]=prev; b=b-1u
            }
            out.get_ptr(b)[0]=v; a=a+1u
        }
        return out
    }
}

func make_run(provider : *mut FontProvider, face : FontFace, font : &font::Font, handle : FontHandle, cp : u32, from_pin : bool, from_fallback : bool) : FallbackRun {
    var gid: u16 = 0u16
    var gr=font.glyph(cp)
    if(gr is Result.Ok) { switch(gr) { Ok(g)=>{gid=g} Err(e)=>{ } } }
    var kind:u8=3u8
    if(font.has_glyf()) { kind=1u8 } else if(font.has_cff()) { kind=2u8 }
    return FallbackRun {
        codepoint:cp, handle:handle, family:string(face.family), path:string(face.path),
        sha256:string(face.sha256), glyph_id:gid, outline_kind:kind,
        from_pin:from_pin, from_fallback:from_fallback
    }
}

func outcome_for_font(provider : *mut FontProvider, handle : FontHandle, face : FontFace, font : &font::Font, cp : u32, from_pin : bool, from_fallback : bool) : FallbackOutcome {
    var run=make_run(provider, face, font, handle, cp, from_pin, from_fallback)
    if(font.has_glyf() || font.has_cff()) {
        var outline=font.glyph_outline(run.glyph_id)
        if(outline is Result.Err) {
            return FallbackOutcome.Unsupported(FallbackUnsupported { run:run, kind:1u8 })
        }
    } else {
        return FallbackOutcome.ColorBitmap(FallbackUnsupported { run:run, kind:2u8 })
    }
    return FallbackOutcome.Covered(run)
}

public unsafe func fallback_for(provider : *mut FontProvider, cp : u32, style : &FontStyleSpec, pin : Option<FontHandle>, strict : bool) : FallbackOutcome {
    unsafe {
        var script=codepoint_script(cp)
        var pinned=false
        if(pin.is_some()) {
            pinned=true
            var Some(ph)=pin else return FallbackOutcome.Missing(FallbackMissing { codepoint:cp, script:script, pinned:true, strict:strict, notdef:true, reason:1u8 })
            var ff=provider.load_font(ph)
            if(ff is Result.Err) {
                return FallbackOutcome.Missing(FallbackMissing { codepoint:cp, script:script, pinned:true, strict:strict, notdef:true, reason:1u8 })
            }
            var Ok(pf)=ff else return FallbackOutcome.Missing(FallbackMissing { codepoint:cp, script:script, pinned:true, strict:strict, notdef:true, reason:1u8 })
            var faceopt=provider.face_for(ph)
            if(faceopt.is_none()) { return FallbackOutcome.Missing(FallbackMissing { codepoint:cp, script:script, pinned:true, strict:strict, notdef:true, reason:1u8 }) }
            var Some(pface)=faceopt else return FallbackOutcome.Missing(FallbackMissing { codepoint:cp, script:script, pinned:true, strict:strict, notdef:true, reason:1u8 })
            if(pf.glyph(cp) is Result.Err) {
                if(strict) { return FallbackOutcome.Missing(FallbackMissing { codepoint:cp, script:script, pinned:true, strict:true, notdef:true, reason:1u8 }) }
            } else {
                return outcome_for_font(provider, ph, pface, &pf, cp, true, false)
            }
        }
        if(provider.face_count() == 0u32) {
            return FallbackOutcome.Missing(FallbackMissing { codepoint:cp, script:script, pinned:pinned, strict:strict, notdef:true, reason:2u8 })
        }
        var candidates=ordered_candidates(provider, script, style)
        var attempted:u32=0u
        var i:size_t=0u
        while(i<candidates.size()) {
            var idx=candidates.get_ptr(i)[0]
            var h=provider_handle_at(provider,idx)
            if(h is Result.Ok) {
                var Ok(handle)=h else return FallbackOutcome.Exhausted(FallbackExhausted { codepoint:cp, script:script, pinned:pinned, attempted:attempted })
                var ff=provider.load_font(handle)
                if(ff is Result.Ok) {
                    var Ok(f)=ff else return FallbackOutcome.Exhausted(FallbackExhausted { codepoint:cp, script:script, pinned:pinned, attempted:attempted })
                    attempted=attempted+1u32
                    if(f.glyph(cp) is Result.Ok) {
                        var faceopt=provider.face_for(handle)
                        if(faceopt.is_some()) {
                            var Some(face)=faceopt else return FallbackOutcome.Exhausted(FallbackExhausted { codepoint:cp, script:script, pinned:pinned, attempted:attempted })
                            return outcome_for_font(provider,handle,face,&f,cp,false,true)
                        }
                    }
                }
            }
            i=i+1u
        }
        return FallbackOutcome.Exhausted(FallbackExhausted { codepoint:cp, script:script, pinned:pinned, attempted:attempted })
    }
}

func utf8_next_report(text : string_view, pos : size_t) : [2]u32 {
    var out : [2]u32 = [0u32,1u32]
    if(pos>=text.size()){return out}
    var b0=unsafe(text.get(pos).unwrap_or('\0' as char) as u8)
    var need:size_t=0u; var cp:u32=0u
    if(b0<0x80u8){out[0]=b0 as u32;return out}
    if(b0>=0xC2u8 && b0<=0xDFu8){need=1u;cp=(b0 as u32)&0x1Fu32}
    else if(b0>=0xE0u8 && b0<=0xEFu8){need=2u;cp=(b0 as u32)&0x0Fu32}
    else if(b0>=0xF0u8 && b0<=0xF4u8){need=3u;cp=(b0 as u32)&0x07u32}
    else {out[0]=0xFFFDu32;return out}
    if(pos+need>=text.size()){out[0]=0xFFFDu32;return out}
    var i:size_t=1u
    while(i<=need){var oc=text.get(pos+i); if(oc.is_none()){out[0]=0xFFFDu32;return out}; var b=unsafe(oc.unwrap_or('\0' as char) as u8) as u32; if(b<0x80u32||b>0xBFu32){out[0]=0xFFFDu32;return out}; cp=(cp<<6u32)|(b&0x3Fu32);i=i+1u}
    out[0]=cp; out[1]=need as u32+1u32; return out
}

public unsafe func fallback_report(provider : *mut FontProvider, text : string_view, style : &FontStyleSpec, pin : Option<FontHandle>, strict : bool) : FallbackReport {
    var report=FallbackReport { results:vector<FallbackOutcome>(), covered:0u32, missing:0u32, unsupported:0u32, color_bitmap:0u32, exhausted:0u32 }
    var pos:size_t=0u
    while(pos<text.size()) {
        var step=utf8_next_report(text,pos)
        var cp=step[0]
        var out=unsafe(fallback_for(provider,cp,style,pin,strict))
        switch(out) {
            Covered(v)=>{report.covered=report.covered+1u32}
            Missing(v)=>{report.missing=report.missing+1u32}
            Unsupported(v)=>{report.unsupported=report.unsupported+1u32}
            ColorBitmap(v)=>{report.color_bitmap=report.color_bitmap+1u32}
            Exhausted(v)=>{report.exhausted=report.exhausted+1u32}
        }
        report.results.push(out)
        var adv=step[1]; if(adv==0u32){adv=1u32}
        pos=pos+adv as size_t
    }
    return report
}

} // namespace ui_fonts

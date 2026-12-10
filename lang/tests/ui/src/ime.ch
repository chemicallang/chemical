// P3.5 mock IME composition, fuzz, secure redaction and candidate metadata.
using std::Option;
using std::Result;
using std::string;
using std::string_view;

public namespace ime_tests {
func fail(name : *char) : bool { unsafe { printf("ime FAIL %s\n", name) }; return false }
func same(a:string_view,b:string_view) : bool {
    if(a.size()!=b.size()){return false}
    var i:size_t=0u;while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u};return true
}
func new_model(s:string_view) : Result<EditModel,UiError> { return edit_new(s) }
func candidate_checks() : bool {
    var r=new_model("hello");if(r is Result.Err){return fail("cand-new")};var Ok(m)=r else return false
    var p=edit_ime_preedit(&mut m,"世",1u32,0u32,Range{start:2u32,end:4u32});if(p is Result.Err){return fail("cand-preedit")}
    edit_ime_candidate(&mut m,Rect.new(40.0f,10.0f,60.0f,18.0f))
    var st=edit_snapshot(&m)
    if(st.composition is Option.None){return fail("cand-comp")}
    var Some(c)=st.composition else return false
    if(c.candidate is Option.None){return fail("cand-missing")}
    var Some(cr)=c.candidate else return false
    if(cr.w!=60.0f||cr.h!=18.0f){return fail("cand-rect")}
    edit_ime_cancel(&mut m)
    return true
}
func secure_checks() : bool {
    var r=new_model("secret");if(r is Result.Err){return fail("secure-new")};var Ok(m)=r else return false
    m.secure=true
    var _=edit_ime_preedit(&mut m,"private",1u32,0u32,Range{start:0u32,end:0u32})
    var st=edit_snapshot(&m)
    if(!same(st.text,"••••")){return fail("secure-text")}
    if(st.composition is Option.Some){return fail("secure-composition-leak")}
    return true
}
func ordering_checks() : bool {
    var r=new_model("");if(r is Result.Err){return fail("order-new")};var Ok(m)=r else return false
    var _=edit_insert(&mut m,"a")
    var _2=edit_insert(&mut m,"b")
    var _3=edit_insert(&mut m,"c")
    if(!same(edit_raw_text(&m),"abc")){return fail("text-key-order")}
    var _4=edit_ime_preedit(&mut m,"e\u0301",2u32,0u32,Range{start:3u32,end:3u32});if(_4 is Result.Err){return fail("dead-preedit")}
    var _5=edit_ime_commit(&mut m,"e\u0301");if(_5 is Result.Err){return fail("dead-commit")}
    if(!same(edit_raw_text(&m),"abce\u0301")){return fail("dead-result")}
    // Repeat is a caller policy; repeated text must not be deduplicated.
    var _6=edit_insert(&mut m,"x");var _7=edit_insert(&mut m,"x")
    if(!same(edit_raw_text(&m),"abce\u0301xx")){return fail("repeat")}
    return true
}
func stale_checks() : bool {
    var r=new_model("abc");if(r is Result.Err){return fail("stale-new")};var Ok(m)=r else return false
    if(edit_ime_commit(&mut m,"x") is Result.Ok){return fail("stale-commit")}
    var p=edit_ime_preedit(&mut m,"y",1u32,0u32,Range{start:1u32,end:2u32});if(p is Result.Err){return fail("stale-preedit")}
    edit_ime_cancel(&mut m)
    if(edit_ime_commit(&mut m,"y") is Result.Ok){return fail("stale-after-cancel")}
    // The caret/anchor are byte offsets into the preedit; out-of-range values
    // must be rejected before they reach display/caret mapping.
    if(edit_ime_preedit(&mut m,"xy",9u32,0u32,Range{start:0u32,end:0u32}) is Result.Ok){return fail("stale-oob-caret")}
    if(edit_ime_preedit(&mut m,"xy",0u32,9u32,Range{start:0u32,end:0u32}) is Result.Ok){return fail("stale-oob-anchor")}
    return true
}
func no_duplicate_scripted() : bool {
    var r=new_model("");if(r is Result.Err){return fail("dup-new")};var Ok(m)=r else return false
    m.max_len=4096u32
    var i:u32=0u32
    while(i<1000u32){
        var n=m.text.size() as u32
        var p=edit_ime_preedit(&mut m,"x",1u32,0u32,Range{start:n,end:n});if(p is Result.Err){return fail("dup-preedit")}
        var c=edit_ime_commit(&mut m,"x");if(c is Result.Err){return fail("dup-commit")}
        if(m.text.size()!=(i as size_t)+1u){return fail("dup-lost")}
        i=i+1u
    }
    if(m.text.size()!=1000u){return fail("dup-final")}
    return true
}
func fuzz_1000() : bool {
    var r=new_model("seed");if(r is Result.Err){return fail("fuzz-new")};var Ok(m)=r else return false
    m.max_len=512u32
    var seed:u64=0x9E3779B97F4A7C15u64
    var events:u32=0u32
    while(events<1000u32){
        seed=(seed*6364136223846793005u64)+1442695040888963407u64
        var op=(seed>>33u32)%7u32
        var n=m.text.size() as u32
        if(op==0u32){
            var p=edit_ime_preedit(&mut m,"a",1u32,0u32,Range{start:0u32,end:0u32});if(p is Result.Err){return fail("fuzz-preedit")}
        } else if(op==1u32){
            var _=edit_ime_preedit(&mut m,"世",1u32,0u32,Range{start:0u32,end:0u32})
        } else if(op==2u32){
            var _=edit_ime_commit(&mut m,"z")
        } else if(op==3u32){
            edit_ime_cancel(&mut m)
        } else if(op==4u32){
            var _=edit_ime_preedit(&mut m,"e\u0301",2u32,0u32,Range{start:0u32,end:0u32})
            edit_ime_cancel(&mut m)
        } else if(op==5u32){
            if(n>0u32){edit_set_selection(&mut m,0u32,n)}
        } else {
            if(n<500u32){var _=edit_insert(&mut m,"k")}
        }
        var raw=edit_raw_text(&m)
        if(raw.size()>512u){return fail("fuzz-bound")}
        var st=edit_snapshot(&m)
        if(st.secure && st.composition is Option.Some){return fail("fuzz-secure")}
        events=events+1u32
    }
    unsafe{printf("ime_fuzz_events=%u final_bytes=%u\n",events,edit_raw_text(&m).size() as int)}
    return true
}
public func run() : bool {
    if(!candidate_checks()){return false}
    if(!secure_checks()){return false}
    if(!ordering_checks()){return false}
    if(!stale_checks()){return false}
    if(!no_duplicate_scripted()){return false}
    if(!fuzz_1000()){return false}
    return true
}
}

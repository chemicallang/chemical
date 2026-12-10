// P2.4a UTF-8 cluster-safe edit model and IME state.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace edit_tests {
func fail(name : *char) : bool { unsafe { printf("edit FAIL %s\n", name) }; return false }
func same(a:string_view,b:string_view) : bool {
    if(a.size()!=b.size()){return false}
    var i:size_t=0u; while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u}
    return true
}
func make(s:string_view) : Result<EditModel,UiError> { return edit_new(s) }
func check_ascii() : bool {
    var r=make("abc"); if(r is Result.Err){return fail("new")}; var Ok(m)=r else return false
    edit_set_selection(&mut m,1u,2u)
    var ins=edit_insert(&mut m,"X"); if(ins is Result.Err){return fail("insert")}
    if(!same(edit_raw_text(&m),"aXc") || m.caret!=2u32){return fail("insert-result")}
    var bs=edit_backspace(&mut m); if(bs is Result.Err){return fail("backspace")}
    if(!same(edit_raw_text(&m),"ac")){return fail("backspace-result")}
    var u=edit_undo(&mut m); if(!u){return fail("undo")}
    if(!same(edit_raw_text(&m),"aXc")){return fail("undo-result")}
    var rr=edit_redo(&mut m); if(!rr){return fail("redo")}
    if(!same(edit_raw_text(&m),"ac")){return fail("redo-result")}
    return true
}
func check_clusters() : bool {
    var r=make("e\u0301x"); if(r is Result.Err){return fail("cluster-new")}; var Ok(m)=r else return false
    m.caret=3u32; m.anchor=3u32 // after e + acute
    var b=edit_backspace(&mut m); if(b is Result.Err){return fail("cluster-bs")}
    if(!same(edit_raw_text(&m),"x")){return fail("combining-split")}
    var e=make("A👨‍👩‍👧B"); if(e is Result.Err){return fail("emoji-new")}; var Ok(em)=e else return false
    em.caret=1u32; em.anchor=1u32
    edit_move(&mut em,KeyCode.Right,false,false)
    var ed=edit_backspace(&mut em); if(ed is Result.Err){return fail("emoji-del")}
    if(!same(edit_raw_text(&em),"AB")){return fail("emoji-split")}
    return true
}
func check_nav() : bool {
    var r=make("one two three"); if(r is Result.Err){return fail("nav-new")}; var Ok(m)=r else return false
    m.caret=0u32; m.anchor=0u32
    edit_move(&mut m,KeyCode.Right,false,true)
    if(m.caret!=4u32){return fail("word-right")}
    edit_move(&mut m,KeyCode.Right,false,true)
    if(m.caret!=8u32){return fail("word-right2")}
    edit_move(&mut m,KeyCode.Left,false,true)
    if(m.caret!=4u32){return fail("word-left")}
    edit_select_word(&mut m); if(m.anchor!=4u32 || m.caret!=7u32){return fail("select-word")}
    edit_select_line(&mut m); if(m.anchor!=0u32 || m.caret!=13u32){return fail("select-line")}
    return true
}
func check_limits_secure() : bool {
    var r=make("abc"); if(r is Result.Err){return fail("limit-new")}; var Ok(m)=r else return false
    m.max_len=4u32; m.caret=4u32; m.anchor=4u32
    var ins=edit_insert(&mut m,"XYZ"); if(ins is Result.Err){return fail("limit-insert")}
    if(edit_raw_text(&m).size()!=4u){return fail("max-len")}
    m.secure=true
    var st=edit_snapshot(&m); if(st.text.size()==0u){return fail("secure-len")}
    if(same(st.text,"abcd") || !same(st.text,"••••")){return fail("secure-leak")}
    m.read_only=true
    if(edit_insert(&mut m,"Q") is Result.Ok){return fail("read-only")}
    // max_len clips on a UTF-8 cluster boundary, not a raw byte offset.
    var clip=make(""); if(clip is Result.Err){return fail("limit-clip-new")}; var Ok(cm)=clip else return false
    cm.max_len=4u32
    var ci=edit_insert(&mut cm,"世界"); if(ci is Result.Err){return fail("limit-clip-insert")}
    if(cm.text.size()>4u || !same(cm.text.to_view(),"世")){return fail("limit-clip-bytes")}
    return true
}
func check_crlf_invalid() : bool {
    var r=make("a\r\nb\rc"); if(r is Result.Err){return fail("crlf-new")}; var Ok(m)=r else return false
    if(!same(edit_raw_text(&m),"a\nb\nc")){return fail("crlf")}
    var bad:[2]char=[0xC0u8 as char,0xAFu8 as char]
    var bv=unsafe(string_view(&bad[0] as *char,2u))
    var br=edit_new(bv); if(br is Result.Ok){return fail("invalid-utf8")}
    return true
}
func check_ime() : bool {
    var r=make("hello world"); if(r is Result.Err){return fail("ime-new")}; var Ok(m)=r else return false
    edit_set_selection(&mut m,6u32,11u32)
    var p=edit_ime_preedit(&mut m,"世界",1u32,0u32,Range{start:6u32,end:11u32}); if(p is Result.Err){return fail("ime-preedit")}
    if(!same(edit_raw_text(&m),"hello world")){return fail("ime-mutated")}
    var c=edit_ime_commit(&mut m,"世界"); if(c is Result.Err){return fail("ime-commit")}
    if(!same(edit_raw_text(&m),"hello 世界") || m.caret!=12u32){unsafe{printf("ime textlen=%u caret=%u\n",edit_raw_text(&m).size() as int,m.caret as int)};return fail("ime-commit-result")}
    if(edit_ime_commit(&mut m,"x") is Result.Ok){return fail("stale-commit")}
    var q=make("abc"); if(q is Result.Err){return fail("ime2")}; var Ok(m2)=q else return false
    var pp=edit_ime_preedit(&mut m2,"x",1u32,0u32,Range{start:1u32,end:2u32}); if(pp is Result.Err){return fail("ime2-preedit")}
    edit_ime_cancel(&mut m2)
    if(!same(edit_raw_text(&m2),"abc")){return fail("ime-cancel")}
    if(edit_ime_commit(&mut m2,"x") is Result.Ok){return fail("stale-after-cancel")}
    return true
}
public struct EditApp {
    var last_text : string
    var saw_state : bool
}
impl Application for EditApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var r=ctx.set_text(key("field"),"abc"); if(r is Result.Err){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Internal,"set text"))}
        ctx.focus(key("field"))
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var st=ctx.text_state(key("field"))
        if(st is Option.Some){var Some(v)=st else return Result.Ok<Unit,UiError>(Unit{});self.last_text=string(v.text);self.saw_state=true}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func check_headless_ui() : bool {
    var app=EditApp{last_text:string(),saw_state:false}
    headless_input_reset()
    headless_input_text("X")
    var o=Options.make(); o.width=120; o.height=60; o.headless=true; o.fixed_time=true; o.max_frames=2u32; o.scale=1.0f; o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
    var r=run_headless(&mut app,o)
    if(r is Result.Err || !app.saw_state){return fail("headless-edit")}
    if(!same(app.last_text.to_view(),"abcX")){return fail("headless-text")}
    return true
}
func check_perf() : bool {
    var s=string(); var i:u32=0u32; while(i<100000u32){s.append_view("a");i=i+1u32}
    var r=edit_new(s.to_view()); if(r is Result.Err){return fail("perf-new")}; var Ok(m)=r else return false
    var t=std::chrono::Instant.now()
    i=0u32; while(i<100u32){var _=edit_insert(&mut m,"x");var _2=edit_backspace(&mut m);i=i+1u32}
    var us=t.elapsed().as_micros() as double
    var t2=std::chrono::Instant.now(); i=0u32; while(i<50u32){var _=edit_undo(&mut m);var _2=edit_redo(&mut m);i=i+1u32}
    var us2=t2.elapsed().as_micros() as double
    unsafe{printf("edit perf 100k_typing_us=%.0f undo_redo_us=%.0f final=%u\n",us,us2,edit_raw_text(&m).size() as int)}
    return true
}
@direct_init
public struct EditDisplayApp { var composition : bool }
impl Application for EditDisplayApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        var r=ctx.set_text(key("field"),"Hello world"); if(r is Result.Err){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Internal,"edit-set"))}
        ctx.focus(key("field")); ctx.set_selection(key("field"),2u32,6u32)
        if(self.composition){var _=ctx.ime(ImeTestEvent.Preedit("world",1u32,0u32,Range{start:6u32,end:11u32}));ctx.ime_candidate(key("field"),Rect.new(150.0f,34.0f,70.0f,18.0f))}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var t=b.text(key("field"),"Hello world",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface))
        b.child(root,t)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func run_edit_png(name : string_view, scale : float, composition : bool, update : bool) : bool {
    var app=EditDisplayApp{composition:composition}
    var o=Options.make(); o.width=240; o.height=64; o.headless=true; o.fixed_time=true; o.max_frames=1u32; o.scale=scale; o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
    var out=path::PathBuf.from("/tmp/edit_scene.png")
    var expected=path::PathBuf.from("/tmp/edit_expected.png")
    var dir=path::PathBuf.from("lang/tests/ui/fixtures/edit/"); var sp=string("lang/tests/ui/fixtures/edit/"); sp.append_view(&name); expected=path::PathBuf.from(sp.to_view())
    if(update){out=expected}
    var shot=run_headless_shot(&mut app,o,out.as_view()); if(shot is Result.Err){return fail("edit-shot")}
    if(update){return true}
    if(!same_file_bytes(out.as_view(),expected.as_view())){return fail("edit-png")}
    return true
}
func same_file_bytes(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a); var pb=path::PathBuf.from(b)
    var ra=fs::read(&pa.as_path()); var rb=fs::read(&pb.as_path())
    if(ra is Result.Err || rb is Result.Err){return false}
    var Ok(da)=ra else return false; var Ok(db)=rb else return false
    if(da.size()!=db.size()){return false}
    var i:size_t=0u; while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return false};i=i+1u}
    return true
}
func edit_pngs() : bool {
    var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS"); var up=false
    if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    if(!run_edit_png("selection_1x.png",1.0f,false,up)){return false}
    if(!run_edit_png("selection_2x.png",2.0f,false,up)){return false}
    if(!run_edit_png("composition_1x.png",1.0f,true,up)){return false}
    return true
}
func check_blink() : bool {
    if(!edit_caret_visible(0.0,false)){return fail("blink-on")}
    if(edit_caret_visible(500.0,false)){return fail("blink-off")}
    if(!edit_caret_visible(0.0,true)){return fail("reduced")}
    return true
}
public func run_edit_tests() : bool {
    if(!check_ascii()){return false}
    if(!check_clusters()){return false}
    if(!check_nav()){return false}
    if(!check_limits_secure()){return false}
    if(!check_crlf_invalid()){return false}
    if(!check_ime()){return false}
    if(!check_headless_ui()){return false}
    if(!check_perf()){return false}
    if(!check_blink()){return false}
    if(!edit_pngs()){return false}
    return true
}
}

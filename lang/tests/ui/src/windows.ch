// P3.6a multi-window registry and window-state simulation (headless).
using std::Option;
using std::Result;
using std::Unit;
using std::string_view;
using std::vector;
using ui_internal::empty_text_context;

public namespace windows_tests {
func fail(name : *char) : bool { unsafe { printf("windows FAIL %s\n", name) }; return false }
func ctx_new() : UiCtx {
    var o=Options.make();o.width=320;o.height=200;o.fixed_time=true
    var vp=Viewport{size:Size.new(320.0f,200.0f),safe_area:Insets.zero(),breakpoint:Breakpoint.Md}
    var f=headless_make_frame(&o,vp,1.0f,0u64)
    return ui_ctx_new(f,vp,Theme.light(),empty_text_context(),headless_zero_stats(),Option.None<Key>(),1.0f)
}
func spec(title:string_view,w:float,h:float) : WindowSpec {
    var s=WindowSpec.make();s.title=title;s.size=Size.new(w,h);return s
}
func registry_checks() : bool {
    var c=ctx_new()
    if(c.windows().size()!=1u){return fail("initial-window")}
    var a=c.window()
    if(!a.is_valid()){return fail("initial-id")}
    var r=c.open_window(spec("Inspector",400.0f,300.0f));if(r is Result.Err){return fail("open")};var Ok(b)=r else return false
    if(!b.is_valid()||c.windows().size()!=2u){return fail("open-count")}
    var bs=c.window_size(b);if(bs is Option.None){return fail("size-none")};var Some(sz)=bs else return false
    if(sz.width!=400.0f||sz.height!=300.0f){return fail("size")}
    c.focus_window(b)
    var ws=c.windows();if(ws.size()!=2u){return fail("windows-slice")}
    c.set_window_size(b,Size.new(500.0f,320.0f));var bs2=c.window_size(b);if(bs2 is Option.None){return fail("resize-none")};var Some(sz2)=bs2 else return false
    if(sz2.width!=500.0f||sz2.height!=320.0f){return fail("resize")}
    c.set_window_title(b,"Renamed")
    c.close_window(b)
    if(c.window_size(b) is Option.Some){return fail("closed-size")}
    if(c.windows().size()!=1u){return fail("close-count")}
    // Closed/stale id must not alias a future window.
    var r2=c.open_window(spec("Second",200.0f,100.0f));if(r2 is Result.Err){return fail("reopen")};var Ok(d)=r2 else return false
    if(d.equals_window(b)){return fail("generation-alias")}
    if(c.window_size(b) is Option.Some){return fail("stale-size")}
    c.close_window(d)
    // Forged/zero id is rejected without panic.
    if(c.window_size(zeroed<WindowId>()) is Option.Some){return fail("forged-size")}
    c.close_window(zeroed<WindowId>())
    return true
}
func limit_checks() : bool {
    var c=ctx_new()
    var i:u32=0u32
    while(i<20u32){var r=c.open_window(spec("w",100.0f,80.0f));if(r is Result.Err){break};i=i+1u32}
    if(c.windows().size()>16u){return fail("window-limit")}
    return true
}
func monitor_dpi_checks() : bool {
    var p=HeadlessPresenter.new(64u32,64u32,1.0f)
    var hi=p.info()
    if(hi.monitors!=1u32||hi.scale!=1.0f){return fail("monitor-headless")}
    var rr=p.resize(128u32,64u32,2.0f);if(rr is Result.Err){return fail("dpi-resize")}
    var hi2=p.info();if(hi2.scale!=2.0f||p.desc_value().width!=128u32){return fail("dpi-info")}
    p.close()
    var s=WindowSpec.make();if(s.size.width!=640.0f||!s.resizable||!s.decorated){return fail("window-spec")}
    return true
}
func churn_checks() : bool {
    var c=ctx_new()
    var live=vector<WindowId>()
    var closed=vector<WindowId>()
    live.push(c.window())
    var i:u32=0u32
    while(i<15u32){
        var r=c.open_window(spec("churn",100.0f,80.0f))
        if(r is Result.Err){return fail("churn-open")}
        var Ok(id)=r else return false
        live.push(id)
        i=i+1u32
    }
    if(live.size()!=16u){return fail("churn-live16")}
    var extra=c.open_window(spec("overflow",100.0f,80.0f))
    if(extra is Result.Ok){return fail("churn-limit")}
    // Closing must return lifecycle capacity, and no closed id may alias a
    // reused slot.
    i=1u32
    while(i<live.size()){
        var id=unsafe(live.get_ptr(i as size_t)[0])
        c.close_window(id)
        closed.push(id)
        i=i+1u32
    }
    if(c.windows().size()!=1u){return fail("churn-close-count")}
    i=0u32
    while(i<15u32){
        var r=c.open_window(spec("reopen",100.0f,80.0f))
        if(r is Result.Err){return fail("churn-reopen")}
        var Ok(id)=r else return false
        var j:size_t=0u
        while(j<closed.size()){
            var old=unsafe(closed.get_ptr(j)[0])
            if(old.equals_window(id)){return fail("churn-alias")}
            j=j+1u
        }
        live.push(id)
        i=i+1u32
    }
    // Focusing a stale id is a no-op, not a focus clear.
    var before=c.focused_window()
    c.focus_window(unsafe(closed.get_ptr(0u)[0]))
    if(!c.focused_window().equals_window(before)){return fail("churn-stale-focus")}
    return true
}
public func run() : bool {
    if(!registry_checks()){return false}
    if(!limit_checks()){return false}
    if(!churn_checks()){return false}
    if(!monitor_dpi_checks()){return false}
    return true
}
}

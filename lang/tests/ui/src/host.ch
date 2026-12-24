// P3.1 host/present contract, deterministic headless presenter and queues.
using std::Option;
using std::Result;
using std::Unit;
using std::string_view;
using std::vector;

public namespace host_tests {
func fail(name : *char) : bool { unsafe { printf("host FAIL %s\n", name) }; return false }
func mods() : Modifiers { return Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false} }
func surface_checks() : bool {
    var d=SurfaceDesc{width:8u32,height:4u32,stride:32u32,format:SurfaceFormat.Rgba8Premul}
    if(!surface_desc_valid(d)){return fail("desc-valid")}
    if(surface_format_bpp(SurfaceFormat.Bgra8Premul)!=4u32){return fail("bpp")}
    var bad=SurfaceDesc{width:8u32,height:4u32,stride:31u32,format:SurfaceFormat.Rgba8Premul}
    if(surface_desc_valid(bad)){return fail("desc-stride")}
    var b=surface_bytes(d);if(b is Result.Err){return fail("bytes")};var Ok(n)=b else return false
    if(n!=128u32){return fail("bytes-value")}
    if(logical_to_physical(10.0f,2.0f)!=20i32||physical_to_logical(20i32,2.0f)!=10.0f){return fail("units")}
    if(logical_to_physical(-3.0f,2.0f)!=-6i32){return fail("negative-units")}
    return true
}
func presenter_checks() : bool {
    var p=HeadlessPresenter.new(8u32,4u32,2.0f)
    var hi=p.info()
    if(hi.backend.equals_with_len("headless",8u)!=true){return fail("backend")}
    if(hi.scale!=2.0f||hi.monitors!=1u32){return fail("info")}
    if(hi.caps.vsync!=true||hi.caps.partial_present!=false){return fail("caps")}
    var d=p.desc_value()
    var acq=p.acquire(d);if(acq is Result.Err){return fail("acquire")};var Ok(s)=acq else return false
    if(s.bytes != 128u32){return fail("surface-bytes")}
    unsafe {
        s.data[0]=10u8;s.data[1]=20u8;s.data[2]=30u8;s.data[3]=255u8
    }
    var damage=vector<Rect>();damage.push(Rect.new(0.0f,0.0f,2.0f,2.0f))
    var pr=p.present(damage.as_span());if(pr is Result.Err){return fail("present")}
    if(p.damage_count()!=1u32||p.present_count()!=1u64){return fail("present-count")}
    if(p.damage_bounds().w!=2.0f||p.damage_bounds().h!=2.0f){return fail("damage-bounds")}
    var c=p.front_pixel(0u32,0u32);if(c.r!=10u8||c.g!=20u8||c.b!=30u8||c.a!=255u8){return fail("front-pixel")}
    var acq2=p.acquire(d);if(acq2 is Result.Err){return fail("acquire2")};var Ok(s2)=acq2 else return false
    unsafe {s2.data[0]=99u8;s2.data[1]=0u8;s2.data[2]=0u8;s2.data[3]=255u8}
    var _p2=p.present(damage.as_span())
    var c2=p.front_pixel(0u32,0u32);if(c2.r!=99u8){return fail("double-buffer")}
    var rr=p.resize(16u32,8u32,1.0f);if(rr is Result.Err){return fail("resize")}
    if(p.desc_value().width!=16u32||p.desc_value().height!=8u32){return fail("resize-desc")}
    p.request_frame();if(p.frame_request_count()!=1u64){return fail("request-frame")}
    p.set_cursor(Cursor.Hand);p.set_ime_rect(Rect.new(1.0f,2.0f,3.0f,4.0f))
    p.close();p.close()
    if(!p.is_closed()){return fail("close")}
    if(p.acquire(p.desc_value()) is Result.Ok){return fail("acquire-after-close")}
    return true
}
func queue_checks() : bool {
    var q=HostInputQueue.make(2u32)
    var a=HostInput{kind:HostInputKind.Pointer,x:1.0f,y:2.0f,pointer_id:1u32,buttons:1u32,modifiers:mods(),text:"",files:["","","","","","","",""],file_count:0u8}
    var b=HostInput{kind:HostInputKind.Touch,x:2.0f,y:3.0f,pointer_id:2u32,buttons:0u32,modifiers:mods(),text:"",files:["","","","","","","",""],file_count:0u8}
    var f=HostInput{kind:HostInputKind.FileDrop,x:0.0f,y:0.0f,pointer_id:0u32,buttons:0u32,modifiers:mods(),text:"",files:["","","","","","","",""],file_count:0u8}
    if(!q.push(a)||!q.push(b)){return fail("queue-push")}
    if(q.push(f)){return fail("queue-bound")}
    if(q.dropped_count()!=1u32||q.size()!=2u32){return fail("queue-drop")}
    var first=q.pop();if(first is Option.None){return fail("queue-pop")}
    var Some(v)=first else return false
    if(v.kind!=HostInputKind.Pointer){return fail("queue-value")}
    return true
}
func platform_stub_checks() : bool {
    comptime if(def.windows) {
        if(windows_host_support()!=HostSupport.Supported){return fail("windows-supported")}
    } else {
        if(windows_host_support()!=HostSupport.PlatformNotSupported){return fail("windows-stub")}
    }
    if(macos_host_support()!=HostSupport.PlatformNotSupported){return fail("macos-stub")}
    if(windows_host_unavailable().code()!=ErrorCode.Platform){return fail("windows-error")}
    if(macos_host_unavailable().code()!=ErrorCode.Platform){return fail("macos-error")}
    return true
}
func run() : bool {
    if(!surface_checks()){return false}
    if(!presenter_checks()){return false}
    if(!queue_checks()){return false}
    if(!platform_stub_checks()){return false}
    return true
}
}

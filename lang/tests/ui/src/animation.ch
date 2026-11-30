// P2.10 deterministic keyed animation tests and goldens.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;
using ui_internal::DisplayState;
using ui_internal::new_view_builder;
using ui_internal::view_root;
using ui_internal::new_layout_state;
using ui_internal::new_layout_context;
using ui_internal::empty_text_context;
using ui_internal::layout_run;
using ui_internal::layout_rect;
using ui_internal::animation_prepare_layout;
using ui_internal::display_build;
using ui_internal::display_command_count;
using ui_internal::display_kind;
using ui_internal::display_color;
using ui_internal::display_rect;
using ui_internal::DisplayCommandKind;

public namespace animation_tests {
func fail(name : *char) : bool { unsafe { printf("animation FAIL %s\n", name) }; return false }
func spec(ms:float,e:Easing,delay:float,repeat:u32,alt:bool) : AnimationSpec {
    return AnimationSpec{duration:Duration{ms:ms},easing:e,delay:Duration{ms:delay},repeat:repeat,alternate:alt}
}
func same_file(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a);var pb=path::PathBuf.from(b);var ra=fs::read(&pa.as_path());var rb=fs::read(&pb.as_path())
    if(ra is Result.Err||rb is Result.Err){return false};var Ok(da)=ra else return false;var Ok(db)=rb else return false
    if(da.size()!=db.size()){return false};var i:size_t=0u;while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return false};i=i+1u};return true
}
func easing_checks() : bool {
    var curves=vector<Easing>();curves.push(Easing.Linear);curves.push(Easing.EaseIn);curves.push(Easing.EaseOut);curves.push(Easing.EaseInOut);curves.push(Easing.Spring)
    var i:size_t=0u
    while(i<curves.size()){
        var e=unsafe(curves.get_ptr(i)[0]);var a=animation_ease(e,0.0f);var b=animation_ease(e,1.0f);var m=animation_ease(e,0.5f)
        if(a!=0.0f||b!=1.0f){return fail("easing-endpoints")}
        if(e==Easing.Linear && m!=0.5f){return fail("easing-linear")}
        if(m<0.0f||m>1.2f){return fail("easing-mid")};i=i+1u
    }
    return true
}
func state_checks() : bool {
    var st=AnimationState.new();st.begin_frame(0.0,false)
    var k=key("anim");var s=spec(100.0f,Easing.Linear,0.0f,0u32,false)
    var a=st.sample(k,AnimProperty.Opacity,1.0f,s,0.0f);if(a!=0.0f){return fail("anim-start")}
    st.begin_frame(50.0,false);var b=st.sample(k,AnimProperty.Opacity,1.0f,s,0.0f);if(b<0.49f||b>0.51f){return fail("anim-mid")}
    st.begin_frame(100.0,false);var c=st.sample(k,AnimProperty.Opacity,1.0f,s,0.0f);if(c!=1.0f){return fail("anim-finish")};if(st.active()){return fail("anim-active")}
    // Delay: no movement before the delay.
    var d=st.sample(key("delay"),AnimProperty.TranslateX,10.0f,spec(100.0f,Easing.Linear,40.0f,0u32,false),0.0f);if(d!=0.0f){return fail("anim-delay")}
    // Retarget from current value.
    var rk=key("retarget");st.begin_frame(0.0,false);var _=st.sample(rk,AnimProperty.TranslateX,10.0f,spec(100.0f,Easing.Linear,0.0f,0u32,false),0.0f)
    st.begin_frame(50.0,false);var _2=st.sample(rk,AnimProperty.TranslateX,10.0f,spec(100.0f,Easing.Linear,0.0f,0u32,false),0.0f)
    st.begin_frame(50.0,false);var rr=st.sample(rk,AnimProperty.TranslateX,20.0f,spec(100.0f,Easing.Linear,0.0f,0u32,false),0.0f)
    if(rr<4.9f||rr>5.1f){return fail("anim-retarget")}
    // Reduced motion snaps.
    st.clear();st.begin_frame(0.0,true);var rm=st.sample(key("reduced"),AnimProperty.Opacity,1.0f,spec(1000.0f,Easing.Linear,0.0f,0u32,false),0.0f);if(rm!=1.0f||st.active()){return fail("anim-reduced")}
    // Repeat/alternate and explicit cancellation/removal.
    var rk2=key("repeat");st.begin_frame(0.0,false);var _4=st.sample(rk2,AnimProperty.Opacity,1.0f,spec(100.0f,Easing.Linear,0.0f,1u32,true),0.0f)
    st.begin_frame(150.0,false);var rep=st.sample(rk2,AnimProperty.Opacity,1.0f,spec(100.0f,Easing.Linear,0.0f,1u32,true),0.0f);if(rep<0.49f||rep>0.51f){return fail("anim-alternate")}
    st.cancel(rk2,AnimProperty.Opacity);if(st.active()){return fail("anim-cancel")};st.remove(rk2,AnimProperty.Opacity)
    // Color interpolation endpoints and midpoint.
    var ck=key("color");st.begin_frame(0.0,false);var c0=Color.from_u32(st.sample_color_packed(ck,AnimProperty.Background,Color.new(0u8,0u8,0u8).to_u32(),spec(100.0f,Easing.Linear,0.0f,0u32,false),Color.new(255u8,255u8,255u8).to_u32()))
    if(c0.r!=255u8||c0.g!=255u8||c0.b!=255u8){return fail("color-start")}
    st.begin_frame(50.0,false);var cm=Color.from_u32(st.sample_color_packed(ck,AnimProperty.Background,Color.new(0u8,0u8,0u8).to_u32(),spec(100.0f,Easing.Linear,0.0f,0u32,false),Color.new(255u8,255u8,255u8).to_u32()));if(cm.r<127u8||cm.r>128u8){return fail("color-mid")}
    // Keyed state survives reorder because keys, not node ids, identify it.
    st.begin_frame(0.0,false);var _3=st.sample(key("stable"),AnimProperty.Scale,2.0f,spec(100.0f,Easing.Linear,0.0f,0u32,false),1.0f)
    st.begin_frame(50.0,false);var stable=st.sample(key("stable"),AnimProperty.Scale,2.0f,spec(100.0f,Easing.Linear,0.0f,0u32,false),1.0f);if(stable<1.49f||stable>1.51f){return fail("anim-keyed")}
    return true
}
func layout_transition() : bool {
    var b=new_view_builder(32u32,100.0f,100.0f);var root=view_root(&b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var box=b.row(key("widthbox"),Style.new().width(Dim.Px(80.0f)).height(Dim.Px(40.0f)).background(ColorToken.Primary));b.child(root,box)
    b.animate(box,AnimProperty.Width,120.0f,Duration{ms:100.0f},Easing.Linear)
    var theme=Theme.light();var ctx=new_layout_context(empty_text_context(),100.0f,100.0f);var ls=new_layout_state(32u32);var anim=AnimationState.new()
    var _=layout_run(&mut ls,&b,&ctx,&theme)
    anim.now_ms=0.0;anim.reduced_motion=false;animation_prepare_layout(&mut anim,&mut b,&ls,&theme);var _2=layout_run(&mut ls,&b,&ctx,&theme)
    var r0=layout_rect(&ls,box);if(r0 is Option.None){return fail("layout-width-none")};var Some(w0)=r0 else return false
    if(w0.w<79.0f||w0.w>81.0f){return fail("layout-width-start")}
    anim.now_ms=50.0;animation_prepare_layout(&mut anim,&mut b,&ls,&theme);var _3=layout_run(&mut ls,&b,&ctx,&theme)
    var r1=layout_rect(&ls,box);if(r1 is Option.None){return fail("layout-width-mid-none")};var Some(w1)=r1 else return false
    if(w1.w<99.0f||w1.w>101.0f){return fail("layout-width-mid")}
    return true
}

func state_transition() : bool {
    var b=new_view_builder(32u32,100.0f,100.0f);var root=view_root(&b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var box=b.row(key("statebox"),Style.new().width(Dim.Px(40.0f)).height(Dim.Px(40.0f)).background(ColorToken.Primary));b.child(root,box)
    b.animate_state(box,WidgetState.Hover,Style.new().background(ColorToken.Danger),spec(100.0f,Easing.Linear,0.0f,0u32,false))
    var theme=Theme.light();var ctx=new_layout_context(empty_text_context(),100.0f,100.0f);var ls=new_layout_state(32u32);var _=layout_run(&mut ls,&b,&ctx,&theme)
    var ds=DisplayState.new(128u32);ds.hover_key=Option.Some<Key>(key("statebox"));ds.anim_now=0.0;ds.anim_reduced=false
    var _n=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,100.0f))
    var c0=Color{r:0u8,g:0u8,b:0u8,a:0u8};var i:u32=0u32;while(i<display_command_count(&ds)){var rr=display_rect(&ds,i);if((display_kind(&ds,i)==DisplayCommandKind.RoundedRect||display_kind(&ds,i)==DisplayCommandKind.Rect) && rr.w>35.0f && rr.w<45.0f){c0=display_color(&ds,i);break};i=i+1u}
    if(c0.r<30u8||c0.b<100u8){return fail("state-start")}
    ds.anim_now=50.0;var _n2=display_build(&mut ds,&b,&ls,&theme,&empty_text_context(),Size.new(100.0f,100.0f))
    var c1=Color{r:0u8,g:0u8,b:0u8,a:0u8};i=0u32;while(i<display_command_count(&ds)){var rr1=display_rect(&ds,i);if((display_kind(&ds,i)==DisplayCommandKind.RoundedRect||display_kind(&ds,i)==DisplayCommandKind.Rect) && rr1.w>35.0f && rr1.w<45.0f){c1=display_color(&ds,i);break};i=i+1u}
    if(c1.r==c0.r && c1.g==c0.g && c1.b==c0.b){return fail("state-transition")}
    return true
}

func invalid_checks() : bool {
    var st=AnimationState.new();st.begin_frame(0.0,false)
    var a=st.sample(key("bad"),AnimProperty.Opacity,1.0f,spec(-5.0f,Easing.Linear,-3.0f,9999u32,true),0.0f)
    if(a!=1.0f){return fail("invalid-duration")}
    return true
}
@direct_init
public struct AnimationApp { var nothing : u8 }
impl Application for AnimationApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var box=b.row(key("box"),Style.new().width(Dim.Px(80.0f)).height(Dim.Px(48.0f)).background(ColorToken.Primary));b.child(root,box)
        b.animate(box,AnimProperty.Opacity,0.0f,Duration{ms:100.0f},Easing.Linear)
        b.animate(box,AnimProperty.TranslateX,24.0f,Duration{ms:100.0f},Easing.Linear)
        b.animate(box,AnimProperty.Width,120.0f,Duration{ms:100.0f},Easing.Linear)
        var swatch=b.row(key("swatch"),Style.new().width(Dim.Px(40.0f)).height(Dim.Px(40.0f)).background(ColorToken.Primary));b.child(root,swatch)
        b.animate_style(swatch,Style.new().background(ColorToken.Danger),AnimationSpec{duration:Duration{ms:100.0f},easing:Easing.Linear,delay:Duration{ms:0.0f},repeat:0u32,alternate:false})
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func golden(name:string_view,frames:u32,update:bool) : bool {
    var app=AnimationApp{nothing:0u8};var o=Options.make();o.width=160;o.height=80;o.headless=true;o.fixed_time=false;o.max_frames=frames;o.scale=1.0f;o.theme=ThemeMode.Light
    var dir=string("lang/tests/ui/fixtures/animation/");dir.append_view(&name);var exp=path::PathBuf.from(dir.to_view());var out=path::PathBuf.from("/tmp/animation_sheet.png");if(update){out=exp}
    var sh=run_headless_shot(&mut app,o,out.as_view());if(sh is Result.Err){return fail("animation-shot")};if(!update && !same_file(out.as_view(),exp.as_view())){return fail("animation-golden")};return true
}
func goldens() : bool {
    var upd=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;upd=v.to_view().equals_with_len("1",1u)}
    if(!golden("anim_t0.png",1u32,upd)){return false}
    if(!golden("anim_mid.png",4u32,upd)){return false}
    if(!golden("anim_t1.png",8u32,upd)){return false}
    return true
}
func perf_1k() : bool {
    var st=AnimationState.new();var keys=vector<Key>();var i:u32=0u32
    while(i<1000u32){keys.push(key_of("a",i as u64));i=i+1u32}
    var samples = zeroed<[24]double>();var n:u32=0u32;var total:u64=0u64
    var frame:u32=0u32
    while(frame<24u32){var t=std::chrono::Instant.now();st.begin_frame(frame as double*16.0,false);var j:size_t=0u;while(j<keys.size()){var k=unsafe(keys.get_ptr(j)[0]);var _=st.sample(k,AnimProperty.Opacity,1.0f,spec(100.0f,Easing.Linear,0.0f,0u32,false),0.0f);j=j+1u};var us=t.elapsed().as_micros();samples[n]=us as double;total=total+us as u64;n=n+1u32;frame=frame+1u}
    var a:u32=1u32;while(a<n){var v=samples[a];var b=a;while(b>0u32&&samples[b-1u32]>v){samples[b]=samples[b-1u32];b=b-1u32};samples[b]=v;a=a+1u32}
    var p50=samples[12];var p95=samples[22];unsafe{printf("animation_1k_ticks_us=%ld p50_us=%.1f p95_us=%.1f\n",total as long,p50,p95)};return true
}
public func run_animation_tests() : bool {
    if(!easing_checks()){return false}
    if(!state_checks()){return false}
    if(!layout_transition()){return false}
    if(!state_transition()){return false}
    if(!invalid_checks()){return false}
    if(!goldens()){return false}
    if(!perf_1k()){return false}
    return true
}
}

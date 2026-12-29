// P4.10 feedback and status components.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;
using ui_internal::DisplayState;

public namespace feedback_tests {
func ffail(name : *char) : bool { unsafe { printf("feedback FAIL %s\n", name) }; return false }
func fopts(h : i32, reduced : bool) : Options {
    var o=Options.make();o.width=720;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.reduced_motion=reduced;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o
}
func fmods() : Modifiers { return Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false} }
func same(a:string_view,b:string_view) : bool {
    if(a.size()!=b.size()){return false};var i:size_t=0u;while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u};return true
}
func sem_of(b:&ViewBuilder, n:NodeId) : Option<Semantics> { return ui_internal::view_semantics(b,n) }

func builder_checks() : bool {
    var b=ui_internal::new_view_builder(512u32,720.0f,600.0f);var root=ui_internal::view_root(&b)
    var ak=key("alert")
    var a=alert(&mut b,ak,AlertProps.make("Saved",CommandId.make(7001u32),CommandId.make(7002u32),"All changes saved and the request completed successfully.",FeedbackTone.Success,FeedbackVariant.Soft,ControlSize.Md,"✓","Undo","alert"));b.child(root,a)
    if(ui_internal::view_diagnostic_count(&b)!=0u32){return ffail("alert-diagnostic")}
    var asem=sem_of(&b,a);var Some(av)=asem else return ffail("alert-sem")
    if(av.role!=Role.Alert || av.states.live!=1u8){return ffail("alert-a11y")}
    var acts=ui_internal::view_child_at(&b,a,3u32);var Some(an)=acts else return ffail("alert-actions")
    var act=ui_internal::view_child_at(&b,an,0u32);var Some(acn)=act else return ffail("alert-action")
    var cls=ui_internal::view_child_at(&b,an,1u32);var Some(cln)=cls else return ffail("alert-close")
    if(!ui_internal::view_has_command(&b,acn) || !ui_internal::view_has_command(&b,cln)){return ffail("alert-commands")}

    var ck=key("callout")
    var c=callout(&mut b,ck,CalloutProps.make("Heads up","Read this",FeedbackTone.Warning,FeedbackVariant.Outline,ControlSize.Sm,"!","callout"));b.child(root,c)
    var cs=sem_of(&b,c);var Some(cv)=cs else return ffail("callout-sem")
    if(cv.role!=Role.Status || cv.states.live!=2u8){return ffail("callout-a11y")}

    var pk=key("progress")
    var p=progress_bar(&mut b,pk,ProgressBarProps.make(40.0f,100.0f,false,"Upload","",true,FeedbackTone.Info,8.0f,"progress"));b.child(root,p)
    var ps=sem_of(&b,p);var Some(pv)=ps else return ffail("progress-sem")
    if(pv.role!=Role.ProgressBar || !same(pv.value,"40%") || pv.states.busy){return ffail("progress-value")}
    var ik=key("indeterminate")
    var ip=progress_bar(&mut b,ik,ProgressBarProps.make(0.0f,100.0f,true,"Syncing","",false,FeedbackTone.Info,8.0f,"indeterminate"));b.child(root,ip)
    var isem=sem_of(&b,ip);var Some(iv)=isem else return ffail("indeterminate-sem")
    if(!iv.states.busy || !same(iv.value,"indeterminate")){return ffail("indeterminate-a11y")}
    var lo=progress_bar(&mut b,key("progress_low"),ProgressBarProps.make(-5.0f,100.0f,false,"Low","",true,FeedbackTone.Info,8.0f,"progress_low"));b.child(root,lo)
    var ls=sem_of(&b,lo);var Some(lv)=ls else return ffail("progress-low-sem")
    if(!same(lv.value,"0%")){return ffail("progress-low-clamp")}
    var hi=progress_bar(&mut b,key("progress_high"),ProgressBarProps.make(150.0f,100.0f,false,"High","",true,FeedbackTone.Info,8.0f,"progress_high"));b.child(root,hi)
    var hs=sem_of(&b,hi);var Some(hv)=hs else return ffail("progress-high-sem")
    if(!same(hv.value,"100%")){return ffail("progress-high-clamp")}

    var sk=key("spinner")
    var sp=spinner(&mut b,sk,SpinnerProps.make(24.0f,"Loading",FeedbackTone.Info,true,"spinner"));b.child(root,sp)
    var ss=sem_of(&b,sp);var Some(sv)=ss else return ffail("spinner-sem")
    if(sv.role!=Role.ProgressBar || !sv.states.busy){return ffail("spinner-a11y")}
    if(!ui_internal::view_has_animation(&b,sp)){return ffail("spinner-animation")}

    var kk=key("skeleton")
    var sn=skeleton(&mut b,kk,SkeletonProps.make(120.0f,12.0f,Radius.SM,"skeleton",true));b.child(root,sn)
    if(!ui_internal::view_has_animation(&b,sn)){return ffail("skeleton-animation")}

    var ek=key("empty")
    var e=empty_state(&mut b,ek,EmptyStateProps.make("Nothing here",CommandId.make(7003u32),"Try a different filter","○","Reset","empty"));b.child(root,e)
    var es=sem_of(&b,e);var Some(ev)=es else return ffail("empty-sem")
    if(ev.role!=Role.Status){return ffail("empty-a11y")}
    var er=ui_internal::view_child_at(&b,e,4u32);var Some(ern)=er else return ffail("empty-action")
    if(!ui_internal::view_has_command(&b,ern)){return ffail("empty-command")}

    var xk=key("error")
    var x=error_state(&mut b,xk,ErrorStateProps.make("Request failed",CommandId.make(7004u32),"Check your connection","HTTP 503","Retry","error"));b.child(root,x)
    var xs=sem_of(&b,x);var Some(xv)=xs else return ffail("error-sem")
    if(xv.role!=Role.Alert || xv.states.live!=2u8){return ffail("error-a11y")}
    var xr=ui_internal::view_child_at(&b,x,5u32);var Some(xrn)=xr else return ffail("error-retry")
    if(!ui_internal::view_has_command(&b,xrn)){return ffail("error-command")}

    var stk=key("stat")
    var st=stat(&mut b,stk,StatProps.make("Revenue","$42k","+12%",StatDeltaTone.Positive,ControlSize.Md,"stat"));b.child(root,st)
    var sts=sem_of(&b,st);var Some(stv)=sts else return ffail("stat-sem")
    if(stv.role!=Role.Status || !same(stv.value,"$42k") || !same(stv.description,"+12%")){return ffail("stat-a11y")}

    var kb=kbd(&mut b,key("kbd"),KbdProps.make("Ctrl + K","kbd"));b.child(root,kb)
    var kbs=sem_of(&b,kb);var Some(kbv)=kbs else return ffail("kbd-sem")
    if(kbv.role!=Role.Text){return ffail("kbd-a11y")}

    var dk=key("dot")
    var d=status_dot(&mut b,dk,StatusDotProps.make(FeedbackTone.Success,"Online",false,"dot"));b.child(root,d)
    var ds=sem_of(&b,d);var Some(dv)=ds else return ffail("dot-sem")
    if(dv.role!=Role.Status){return ffail("dot-a11y")}

    // Reduced motion disables animated feedback.
    var rb=ui_internal::new_view_builder(64u32,320.0f,160.0f);rb.frame_data.reduced_motion=true;var rr=ui_internal::view_root(&rb)
    var rsp=spinner(&mut rb,key("rspinner"),SpinnerProps.make(24.0f,"Loading",FeedbackTone.Info,true,"rspinner"));rb.child(rr,rsp)
    var rsk=skeleton(&mut rb,key("rskeleton"),SkeletonProps.make(80.0f,12.0f,Radius.SM,"rskeleton",true));rb.child(rr,rsk)
    if(ui_internal::view_has_animation(&rb,rsp) || ui_internal::view_has_animation(&rb,rsk)){return ffail("reduced-motion")}
    return true
}

@direct_init public struct AlertApp { var focus:u8;var commands:u32;var actions:u32;var closes:u32 }
impl Application for AlertApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{if(self.focus==1u8){ctx.focus(key_of("alert_action",key("alert").id()))}else if(self.focus==2u8){ctx.focus(key_of("alert_close",key("alert").id()))};return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var a=alert(b,key("alert"),AlertProps.make("Saved",CommandId.make(7001u32),CommandId.make(7002u32),"All changes saved and the request completed successfully.",FeedbackTone.Success,FeedbackVariant.Soft,ControlSize.Md,"✓","Undo","alert"));b.child(root,a);return Result.Ok<NodeId,UiError>(root)}
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.id.raw()==7001u32){self.actions=self.actions+1u32}else if(p.id.raw()==7002u32){self.closes=self.closes+1u32}}default=>{}}};return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func command_checks() : bool {
    var a=AlertApp{focus:1u8,commands:0u32,actions:0u32,closes:0u32};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,fmods(),false,"");if(!(run_headless(&mut a,fopts(420,false)) is Result.Ok)){return ffail("alert-action-run")};if(a.actions!=1u32||a.commands!=1u32){return ffail("alert-action-count")}
    var c=AlertApp{focus:2u8,commands:0u32,actions:0u32,closes:0u32};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,fmods(),false,"");if(!(run_headless(&mut c,fopts(420,false)) is Result.Ok)){return ffail("alert-close-run")};if(c.closes!=1u32||c.commands!=1u32){return ffail("alert-close-count")}
    return true
}
func rect_contains(outer:Rect,inner:Rect) : bool {
    return inner.x >= outer.x - 0.5f && inner.y >= outer.y - 0.5f && inner.x + inner.w <= outer.x + outer.w + 0.5f && inner.y + inner.h <= outer.y + outer.h + 0.5f
}
func rect_overlap(a:Rect,b:Rect) : bool {
    if(a.x + a.w <= b.x + 0.5f || b.x + b.w <= a.x + 0.5f){return false}
    if(a.y + a.h <= b.y + 0.5f || b.y + b.h <= a.y + 0.5f){return false}
    return true
}
func rect_of(ls:&ui_internal::LayoutState,k:Key) : Option<Rect> { return ui_internal::layout_rect_for_key(ls,k) }
func inside(ls:&ui_internal::LayoutState,outer:Key,inner:Key,name:*char) : bool {
    var o=rect_of(ls,outer);var i=rect_of(ls,inner)
    if(o is Option.None || i is Option.None){return ffail(name)};var Some(or)=o else return false;var Some(ir)=i else return false
    if(!rect_contains(or,ir)){return ffail(name)};return true
}
func no_overlap(ls:&ui_internal::LayoutState,a:Key,b:Key,name:*char) : bool {
    var ao=rect_of(ls,a);var bo=rect_of(ls,b)
    if(ao is Option.None || bo is Option.None){return ffail(name)};var Some(ar)=ao else return false;var Some(br)=bo else return false
    if(rect_overlap(ar,br)){return ffail(name)};return true
}
func min_h(ls:&ui_internal::LayoutState,k:Key,h:float,name:*char) : bool {
    var r=rect_of(ls,k);if(r is Option.None){return ffail(name)};var Some(rr)=r else return false;if(rr.h + 0.5f < h){return ffail(name)};return true
}
func bounds_one(scale:float,compact:bool) : bool {
    ui_internal::style_store_reset()
    var o=Options.make();o.width=480;o.height=1200;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale
    var th=Theme.light();if(compact){th.set_density(Density.Compact)}
    var fs=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return ffail("bounds-font")}
    var b=ui_internal::new_view_builder(1024u32,480.0f,1200.0f)
    var vp=Viewport{size:Size.new(480.0f,1200.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(480.0f)}
    b.frame_data=headless_make_frame(&o,vp,scale,0u64);b.viewport_data=vp
    var root=ui_internal::view_root(&b);var col=b.column(key("fb_bounds_col"),Style.new().width(Dim.Fill()).padding_all(Space.MD).gap(Space.MD));b.child(root,col)
    var ak=key_of("fb_bounds_alert",1u64);var a=alert(&mut b,ak,AlertProps.make("Saved",CommandId.make(1u32),CommandId.make(2u32),"All changes saved and the request completed successfully.",FeedbackTone.Success,FeedbackVariant.Soft,ControlSize.Md,"✓","Undo","fb_bounds_alert"));b.child(col,a)
    var ck=key_of("fb_bounds_callout",2u64);var c=callout(&mut b,ck,CalloutProps.make("Careful","This action cannot be undone and will remove the item permanently.",FeedbackTone.Warning,FeedbackVariant.Outline,ControlSize.Sm,"!"));b.child(col,c)
    var ek=key_of("fb_bounds_empty",3u64);var e=empty_state(&mut b,ek,EmptyStateProps.make("Nothing here",CommandId.make(3u32),"Try a different filter or create a new item.","○","Reset"));b.child(col,e)
    var xk=key_of("fb_bounds_error",4u64);var x=error_state(&mut b,xk,ErrorStateProps.make("Request failed",CommandId.make(4u32),"Check your connection and try again.","HTTP 503 service unavailable","Retry"));b.child(col,x)
    var pk=key_of("fb_bounds_progress",5u64);var p=progress_bar(&mut b,pk,ProgressBarProps.make(64.0f,100.0f,false,"Upload","64%",true,FeedbackTone.Info,8.0f));b.child(col,p)
    var sk=key_of("fb_bounds_stat",6u64);var st=stat(&mut b,sk,StatProps.make("Revenue","$42k","+12%",StatDeltaTone.Positive,ControlSize.Md));b.child(col,st)
    var kk=key_of("fb_bounds_kbd",7u64);var kb=kbd(&mut b,kk,KbdProps.make("Ctrl + K"));b.child(col,kb)
    var dk=key_of("fb_bounds_dot",8u64);var d=status_dot(&mut b,dk,StatusDotProps.make(FeedbackTone.Success,"Online"));b.child(col,d)
    var ls=ui_internal::new_layout_state(1024u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,480.0f,1200.0f);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var s=scale
    if(!inside(&ls,ak,key_of("feedback_title",ak.id()),"alert-title-inside")){return false}
    if(!inside(&ls,ak,key_of("feedback_body",ak.id()),"alert-body-inside")){return false}
    if(!inside(&ls,ak,key_of("alert_actions",ak.id()),"alert-actions-inside")){return false}
    if(!no_overlap(&ls,key_of("feedback_title",ak.id()),key_of("feedback_body",ak.id()),"alert-title-body-overlap")){return false}
    if(!no_overlap(&ls,key_of("feedback_body",ak.id()),key_of("alert_actions",ak.id()),"alert-body-actions-overlap")){return false}
    if(!min_h(&ls,key_of("feedback_title",ak.id()),20.0f,"alert-title-height")){return false}
    if(!min_h(&ls,key_of("feedback_body",ak.id()),20.0f,"alert-body-height")){return false}
    if(!inside(&ls,ck,key_of("feedback_title",ck.id()),"callout-title-inside")){return false}
    if(!inside(&ls,ck,key_of("feedback_body",ck.id()),"callout-body-inside")){return false}
    if(!no_overlap(&ls,key_of("feedback_title",ck.id()),key_of("feedback_body",ck.id()),"callout-title-body-overlap")){return false}
    if(!min_h(&ls,key_of("feedback_body",ck.id()),20.0f,"callout-body-height")){return false}
    if(!inside(&ls,ek,key_of("empty_title",ek.id()),"empty-title-inside")){return false}
    if(!inside(&ls,ek,key_of("empty_body",ek.id()),"empty-body-inside")){return false}
    if(!inside(&ls,ek,key_of("empty_action",ek.id()),"empty-action-inside")){return false}
    if(!no_overlap(&ls,key_of("empty_body",ek.id()),key_of("empty_action",ek.id()),"empty-body-action-overlap")){return false}
    if(!inside(&ls,xk,key_of("error_title",xk.id()),"error-title-inside")){return false}
    if(!inside(&ls,xk,key_of("error_body",xk.id()),"error-body-inside")){return false}
    if(!inside(&ls,xk,key_of("error_details",xk.id()),"error-details-inside")){return false}
    if(!inside(&ls,xk,key_of("error_retry",xk.id()),"error-retry-inside")){return false}
    if(!no_overlap(&ls,key_of("error_details",xk.id()),key_of("error_retry",xk.id()),"error-details-retry-overlap")){return false}
    if(!inside(&ls,pk,key_of("progress_head",pk.id()),"progress-head-inside")){return false}
    if(!inside(&ls,pk,key_of("progress_track",pk.id()),"progress-track-inside")){return false}
    if(!inside(&ls,sk,key_of("stat_label",sk.id()),"stat-label-inside")){return false}
    if(!inside(&ls,sk,key_of("stat_value",sk.id()),"stat-value-inside")){return false}
    if(!inside(&ls,sk,key_of("stat_delta",sk.id()),"stat-delta-inside")){return false}
    if(!inside(&ls,kk,kk,"kbd-inside")){return false}
    if(!inside(&ls,dk,key_of("status_dot_label",dk.id()),"dot-label-inside")){return false}
    fs.close();return true
}
func bounds_checks() : bool {
    if(!bounds_one(1.0f,false)){return false}
    if(!bounds_one(2.0f,false)){return false}
    if(!bounds_one(1.0f,true)){return false}
    if(!bounds_one(2.0f,true)){return false}
    return true
}

func empty_centered(scale:float) : bool {
    ui_internal::style_store_reset()
    var o=Options.make();o.width=480;o.height=400;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale
    var th=Theme.light()
    var fs=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return ffail("empty-font")}
    var b=ui_internal::new_view_builder(128u32,480.0f,400.0f)
    var vp=Viewport{size:Size.new(480.0f,400.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(480.0f)}
    b.frame_data=headless_make_frame(&o,vp,scale,0u64);b.viewport_data=vp
    var root=ui_internal::view_root(&b);var col=b.column(key("empty_col"),Style.new().width(Dim.Px(360.0f)));b.child(root,col)
    var e=empty_state(&mut b,key("empty_center"),EmptyStateProps.make("Nothing here",CommandId.make(1u32),"","",""));b.child(col,e)
    var ls=ui_internal::new_layout_state(128u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,480.0f,400.0f);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var ds=DisplayState.new(4096u32)
    var _n=ui_internal::display_build(&mut ds,&b,&ls,&th,&lc.text,Size.new(480.0f,400.0f))
    if(ui_internal::display_glyph_count(&ds)==0u32){fs.close();return ffail("empty-glyphs")}
    var gx=ui_internal::display_glyph_x(&ds,0u32)
    var er=ui_internal::layout_rect(&ls,e)
    if(er is Option.None){fs.close();return ffail("empty-rect")};var Some(err)=er else return false
    fs.close()
    // Start-aligned text begins at the padded left edge; centered text starts
    // well inside the state's content box.
    if(gx <= err.x+60.0f){return ffail("empty-title-not-centered")}
    return true
}
func empty_checks() : bool {
    if(!empty_centered(1.0f)){return false}
    if(!empty_centered(2.0f)){return false}
    return true
}
public func run() : bool { if(!builder_checks()){return false};if(!empty_checks()){return false};if(!command_checks()){return false};if(!catalog_snippets::feedback_check()){return false};if(!bounds_checks()){return false};return true }
}

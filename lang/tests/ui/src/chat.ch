// P7.3 Chat app interaction, semantics, virtualization and screenshot tour.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace chat_tests {
func cfail(name:*char):bool{unsafe{printf("chat FAIL %s\n",name)};return false}
func copts(w:i32,h:i32) : Options { var o=Options.make();o.width=w;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func run_app(app:&mut ui_chat::ChatApp,w:i32,h:i32) : bool { return run_headless(app,copts(w,h)) is Result.Ok }
func app_make() : ui_chat::ChatApp { return ui_chat::ChatApp.make() }
func audit_ok(app:&mut ui_chat::ChatApp,w:i32,h:i32,check_overflow:bool=false) : bool {
    var o=copts(w,h);var sc=app.text_scale;if(sc<=0.0f){sc=1.0f};o.font_size_scale=sc;var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return cfail("audit-font")}
    var b=ui_internal::new_view_builder(16384u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var r=app.view(&fr,&mut b);if(r is Result.Err){return cfail("audit-view")}
    var th=app.make_theme();var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),w as float,h as float);var ls=ui_internal::new_layout_state(16384u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(w as float,h as float),Option.None<Key>());var audit=ui_internal::semantics_audit(&tree,AuditOptions.make());var snap=capture(&tree,&ls);fs.close()
    unsafe{printf("chat audit %dx%d scale=%f findings=%u errors=%u warnings=%u\n",w,h,sc,ui_internal::audit_finding_count(&audit),ui_internal::audit_error_count(&audit),ui_internal::audit_warning_count(&audit))}
    if(ui_internal::audit_error_count(&audit)!=0u32){var ai:u32=0u32;var an=ui_internal::audit_finding_count(&audit);while(ai<an){var af=ui_internal::audit_finding(&audit,ai);if(af.severity==AuditSeverity.Error){unsafe{printf("chat audit-error code=%s msg=%s\n",af.code.data(),af.message.data())}};ai=ai+1u32};return cfail("audit-errors")};if(check_overflow && assert_no_overflow_snapshot(&snap) is Result.Err){var of=overflow_findings_snapshot(&snap);unsafe{printf("chat overflow findings=%u\n",of.size() as int)};var oi:size_t=0u;while(oi<of.size()){var ofp=unsafe(of.get_ptr(oi)[0]);var ot=overflow_text(&ofp);unsafe{printf("%s\n",ot.data())};oi=oi+1u};return cfail("audit-overflow")};return true
}
func scale_nodes_check(app:&mut ui_chat::ChatApp,w:i32,h:i32) : bool {
    var o=copts(w,h);var sc=app.text_scale;if(sc<=0.0f){sc=1.0f};o.font_size_scale=sc;var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return cfail("nodes-font")}
    var b=ui_internal::new_view_builder(16384u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    if(!(app.view(&fr,&mut b) is Result.Ok)){fs.close();return cfail("nodes-view")}
    var th=app.make_theme();var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),w as float,h as float);var ls=ui_internal::new_layout_state(16384u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var keys=vector<Key>();keys.push(key("chat_title"));keys.push(key_of("chat_composer",6u64));keys.push(key_of("chat_search",5u64));keys.push(key_of("chat_sidebar",8u64));keys.push(key_of("chat_thread_button",11u64));if(app.thread_open){keys.push(key_of("thread_body",2u64))}
    var i:size_t=0u
    while(i<keys.size()){var k=unsafe(keys.get_ptr(i)[0]);var rr=ui_internal::layout_rect_for_key(&ls,k);switch(rr){Some(rc)=>{if(rc.w<=0.0f||rc.h<=0.0f){fs.close();return cfail("nodes-zero")}}None()=>{fs.close();return cfail("nodes-missing")}};i=i+1u}
    fs.close();return true
}
func runtime_scale_check() : bool {
    var app=app_make();headless_input_reset()
    headless_input_key(EventKind.KeyDown,KeyCode.Equal,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"")
    headless_input_key(EventKind.KeyUp,KeyCode.Equal,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"")
    headless_input_key(EventKind.KeyDown,KeyCode.Equal,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"")
    headless_input_key(EventKind.KeyUp,KeyCode.Equal,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"")
    var o=copts(1440,900);o.max_frames=4u32
    if(!(run_headless(&mut app,o) is Result.Ok)){return cfail("runtime-run")}
    if(app.text_scale<1.99f){return cfail("runtime-scale-state")}
    if(!audit_ok(&mut app,1440,900,true)){return false}
    if(!scale_nodes_check(&mut app,1440,900)){return false}
    var th=app_make();th.thread_open=true;th.thread_message=42u32;th.text_scale=2.0f
    if(!audit_ok(&mut th,1440,900,true)){return false}
    if(!scale_nodes_check(&mut th,1440,900)){return false}
    var narrow=app_make();headless_input_reset()
    headless_input_key(EventKind.KeyDown,KeyCode.Equal,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"")
    headless_input_key(EventKind.KeyUp,KeyCode.Equal,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"")
    headless_input_key(EventKind.KeyDown,KeyCode.Equal,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"")
    headless_input_key(EventKind.KeyUp,KeyCode.Equal,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"")
    var n=copts(640,1000);n.max_frames=4u32
    if(!(run_headless(&mut narrow,n) is Result.Ok)){return cfail("runtime-narrow-run")}
    if(narrow.text_scale<1.99f){return cfail("runtime-narrow-state")}
    if(!audit_ok(&mut narrow,640,1000,true)){return false}
    if(!scale_nodes_check(&mut narrow,640,1000)){return false}
    var ns=app_make();ns.text_scale=2.0f;ns.thread_open=true;ns.thread_message=42u32;if(!audit_ok(&mut ns,640,1000,true)){return false};if(!scale_nodes_check(&mut ns,640,1000)){return false}
    return true
}
func semantics_check() : bool {
    var a=app_make();if(!audit_ok(&mut a,1440,900)){return false}
    var b=app_make();b.theme_mode=ThemeMode.Dark;if(!audit_ok(&mut b,1440,900)){return false}
    var c=app_make();c.density=Density.Compact;if(!audit_ok(&mut c,1024,768)){return false}
    var d=app_make();if(!audit_ok(&mut d,640,900)){return false}
    var e=app_make();e.data_state=ui_chat::STATE_LOADING;if(!audit_ok(&mut e,1440,900)){return false}
    var f=app_make();f.data_state=ui_chat::STATE_EMPTY;if(!audit_ok(&mut f,1440,900)){return false}
    var g=app_make();g.data_state=ui_chat::STATE_ERROR;if(!audit_ok(&mut g,1440,900)){return false}
    return true
}
func interaction_checks() : bool {
    var ch=app_make();ch.dispatch_command(ui_chat::CMD_CHANNEL_BASE+2u32);if(ch.channel!=2u8){return cfail("channel")}
    var snd=app_make();snd.start_focus=1u8;headless_input_reset();headless_input_text("hello chat");headless_input_key(EventKind.KeyDown,KeyCode.Enter,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut snd,1440,900)){return cfail("send-run")};if(snd.send_count!=1u32){return cfail("send")};if(snd.last_sent.size()==0u){return cfail("sent-text")};if(!snd.toast_open){return cfail("send-toast")}
    var sr=app_make();sr.start_focus=2u8;headless_input_reset();headless_input_text("Maya");if(!run_app(&mut sr,1440,900)){return cfail("search-run")};if(sr.search_query.size()==0u){return cfail("search-query")};if(sr.order.size()>=10000u){return cfail("search-filter")}
    var pal=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.K,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut pal,1440,900)){return cfail("palette-run")};if(!pal.palette_open){return cfail("palette")}
    var th=app_make();th.dispatch_command(ui_chat::CMD_TAB_THREAD);if(!th.thread_open){return cfail("thread-open")};th.dispatch_command(ui_chat::CMD_TAB_THREAD);if(th.thread_open){return cfail("thread-close")}
    var ctx=app_make();ctx.dispatch_command(ui_chat::CMD_CONTEXT);if(!ctx.context_open){return cfail("context")};ctx.dispatch_command(ui_chat::CMD_REACT);if(!ctx.has_reaction){return cfail("reaction")}
    var dlg=app_make();dlg.dispatch_command(ui_chat::CMD_LEAVE);if(!dlg.confirm_open){return cfail("dialog-open")};dlg.dispatch_command(ui_chat::CMD_CANCEL_LEAVE);if(dlg.confirm_open){return cfail("dialog-cancel")}
    var kb=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Down,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut kb,1440,900)){return cfail("key-run")};if(kb.selected_message!=1u32){return cfail("key-down")}
    var st=app_make();st.dispatch_command(ui_chat::CMD_STATE+1u32);if(st.data_state!=ui_chat::STATE_LOADING){return cfail("loading")};st.dispatch_command(ui_chat::CMD_STATE+2u32);if(st.data_state!=ui_chat::STATE_EMPTY){return cfail("empty")};st.dispatch_command(ui_chat::CMD_STATE+3u32);if(st.data_state!=ui_chat::STATE_ERROR){return cfail("error")}
    var vis=visible_fixed(10000u32,76.0f,0.0f,460.0f,3u32);if(vis[1]-vis[0]>20u32){return cfail("visible-window")}
    return true
}
func shot(app:&mut ui_chat::ChatApp,name:string_view,w:i32,h:i32,scale:float,update:bool) : bool {
    var o=copts(w,h);o.scale=scale;o.font_size_scale=1.0f;var p=path::PathBuf.from("lang/examples/ui_chat/screenshots/");var _outer=fs::create_dir_all(&p.as_path())
    var expected=string("lang/examples/ui_chat/screenshots/");expected.append_view(&name);expected.append_view(".png")
    var out=expected.copy()
    if(!update){var t=path::PathBuf.from("/tmp/ui_goldens/chat/");var _tmpdir=fs::create_dir_all(&t.as_path());var tmp=string("/tmp/ui_goldens/chat/");tmp.append_view(&name);tmp.append_view(".png");out=tmp}
    var r=run_headless_shot(app,o,out.to_view());if(r is Result.Err){return cfail("shot")}
    var Ok(s)=r else return false
    if(update){return true}
    if(s.hash!=screenshot_expected_hash(expected.to_view())){var _saved=write_golden_actual(out.to_view(),expected.to_view());return cfail("shot-golden")}
    return true
}
func page_check() : bool {
    var a=app_make()
    var o=copts(1440,900)
    var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return cfail("page-font")}
    var b=ui_internal::new_view_builder(16384u32,1440.0f,900.0f)
    var vp=Viewport{size:Size.new(1440.0f,900.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(1440.0f)}
    var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var vr=a.view(&fr,&mut b);if(vr is Result.Err){fs.close();return cfail("page-view")}
    var th=a.make_theme()
    var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),1440.0f,900.0f)
    var ls=ui_internal::new_layout_state(16384u32)
    var _lr=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(1440.0f,900.0f),Option.None<Key>())
    var snap=capture(&tree,&ls)
    fs.close()
    var spec=PageSpec.make("chat/conversation")
    spec.require_min_nodes(35u32)
    spec.add(ComponentSpec.make().with_test_id("chat_sidebar").with_role(Role.Navigation).with_name("Sidebar"))
    spec.add(ComponentSpec.make().with_key(key_of("chat_search",5u64)).with_role(Role.SearchBox).with_name("Search messages"))
    spec.add(ComponentSpec.make().with_key(key_of("chat_palette_button",10u64)).with_role(Role.Button).with_name("Commands"))
    spec.add(ComponentSpec.make().with_test_id("chat_messages").with_role(Role.List).with_name("Virtual list"))
    var pr=assert_page_snapshot(&snap,&spec)
    if(pr is Result.Err){var Err(pe)=pr else return false;switch(pe){Assertion(code,message,tree)=>{unsafe{printf("chat page %s\n%s\n",code.data(),message.data())}}default=>{unsafe{printf("chat page error\n")}}};return cfail("page-semantics")}
    if(assert_no_overflow_snapshot(&snap) is Result.Err){return cfail("page-overflow")}
    return true
}
public func tour() : bool {
    if(!page_check()){return false}
    var up=golden_update_requested()
    var a=app_make();if(!shot(&mut a,"conversation_light",1440,900,1.0f,up)){return false}
    var d=app_make();d.theme_mode=ThemeMode.Dark;if(!shot(&mut d,"conversation_dark",1440,900,1.0f,up)){return false}
    var hc=app_make();hc.theme_mode=ThemeMode.HighContrast;if(!shot(&mut hc,"conversation_high_contrast",1440,900,1.0f,up)){return false}
    var z=app_make();z.selected_message=9990u32;z.chat_offset=9990.0f*76.0f-240.0f;if(!shot(&mut z,"messages_10000",1440,900,1.0f,up)){return false}
    var c=app_make();c.start_focus=1u8;c.composer=string("Drafting a reply to the release thread…");if(!shot(&mut c,"composer_ime",1440,900,1.0f,up)){return false}
    var p=app_make();p.start_focus=3u8;p.palette_open=true;if(!shot(&mut p,"command_palette",1440,900,1.0f,up)){return false}
    var t=app_make();t.thread_open=true;t.thread_message=42u32;if(!shot(&mut t,"thread_split",1440,900,1.0f,up)){return false}
    var m=app_make();if(!shot(&mut m,"conversation_1024",1024,768,1.0f,up)){return false}
    var s=app_make();if(!shot(&mut s,"conversation_640",640,900,1.0f,up)){return false}
    var k=app_make();k.density=Density.Compact;if(!shot(&mut k,"compact_200",1440,900,2.0f,up)){return false}
    var l=app_make();l.data_state=ui_chat::STATE_LOADING;if(!shot(&mut l,"loading_light",1440,900,1.0f,up)){return false}
    var e=app_make();e.data_state=ui_chat::STATE_EMPTY;if(!shot(&mut e,"empty_light",1440,900,1.0f,up)){return false}
    var r=app_make();r.data_state=ui_chat::STATE_ERROR;if(!shot(&mut r,"error_light",1440,900,1.0f,up)){return false}
    return true
}
func run() : bool { if(!semantics_check()){return false};if(!interaction_checks()){return false};if(!runtime_scale_check()){return false};return true }
}

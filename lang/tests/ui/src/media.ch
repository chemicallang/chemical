// P7.8a Media Library interaction, semantics, images and screenshot tour.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;
using ui_internal::DisplayState;
using ui_internal::new_painter;

public namespace media_tests {
func mfail(name:*char):bool{unsafe{printf("media FAIL %s\n",name)};return false}
func mopts(w:i32,h:i32) : Options { var o=Options.make();o.width=w;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func run_app(app:&mut ui_media::MediaApp,w:i32,h:i32) : bool { return run_headless(app,mopts(w,h)) is Result.Ok }
func app_make() : ui_media::MediaApp { return ui_media::MediaApp.make() }
func audit_ok(app:&mut ui_media::MediaApp,w:i32,h:i32,check_overflow:bool=false) : bool {
    var o=mopts(w,h);var sc=app.text_scale;if(sc<=0.0f){sc=1.0f};o.font_size_scale=sc;var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return mfail("audit-font")}
    var b=ui_internal::new_view_builder(16384u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var r=app.view(&fr,&mut b);if(r is Result.Err){return mfail("audit-view")}
    var th=app.make_theme();var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),w as float,h as float);var ls=ui_internal::new_layout_state(16384u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(w as float,h as float),Option.None<Key>());var audit=ui_internal::semantics_audit(&tree,AuditOptions.make());var snap=capture(&tree,&ls);fs.close()
    unsafe{printf("media audit %dx%d scale=%f findings=%u errors=%u warnings=%u\n",w,h,sc,ui_internal::audit_finding_count(&audit),ui_internal::audit_error_count(&audit),ui_internal::audit_warning_count(&audit))}

    if(ui_internal::audit_error_count(&audit)!=0u32){return mfail("audit-errors")};if(check_overflow && assert_no_overflow_snapshot(&snap) is Result.Err){unsafe{printf("media overflow findings=%u\n",overflow_findings_snapshot(&snap).size() as int)};return mfail("audit-overflow")};return true
}
func semantics_check() : bool {
    var a=app_make();if(!audit_ok(&mut a,1440,900)){return false}
    var b=app_make();b.theme_mode=ThemeMode.Dark;if(!audit_ok(&mut b,1440,900)){return false}
    var hc=app_make();hc.theme_mode=ThemeMode.HighContrast;if(!audit_ok(&mut hc,1440,900)){return false}
    var c=app_make();c.density=Density.Compact;if(!audit_ok(&mut c,1024,768)){return false}
    var d=app_make();d.section=1u8;if(!audit_ok(&mut d,640,900)){return false}
    var e=app_make();e.data_state=ui_media::STATE_LOADING;if(!audit_ok(&mut e,1440,900)){return false}
    var f=app_make();f.data_state=ui_media::STATE_EMPTY;if(!audit_ok(&mut f,1440,900)){return false}
    var g=app_make();g.data_state=ui_media::STATE_ERROR;if(!audit_ok(&mut g,1440,900)){return false}
    return true
}
func interaction_checks() : bool {
    var al=app_make();al.dispatch_command(ui_media::CMD_ALBUM_BASE+1u32);if(al.album_filter!=1u8){return mfail("album")};if(al.section!=1u8){return mfail("album-section")};if(!al.playing){return mfail("album-play")}
    var tr=app_make();tr.dispatch_command(ui_media::CMD_PLAYPAUSE);if(!tr.playing){return mfail("play")};tr.dispatch_command(ui_media::CMD_NEXT);if(tr.current_track!=1u32){return mfail("next")};tr.dispatch_command(ui_media::CMD_PREV);if(tr.current_track!=0u32){return mfail("prev")};tr.dispatch_command(ui_media::CMD_SEEK_FWD);if(tr.position!=10u32){return mfail("seek")};tr.dispatch_command(ui_media::CMD_VOL_UP);if(tr.volume!=75u32){return mfail("volume")}
    var sr=app_make();sr.start_focus=1u8;headless_input_reset();headless_input_text("Glass");if(!run_app(&mut sr,1440,900)){return mfail("search-run")};if(sr.search_query.size()==0u){return mfail("search-query")};if(sr.order.size()>=10000u){return mfail("search-filter")}
    var ctx=app_make();ctx.dispatch_command(ui_media::CMD_CONTEXT);if(!ctx.context_open){return mfail("context")};ctx.dispatch_command(ui_media::CMD_PLAY_TRACK);if(!ctx.playing){return mfail("context-play")}
    var mo=app_make();mo.selected_pos=3u32;var before=mo.order.at(3u32);mo.dispatch_command(ui_media::CMD_MOVE_UP);if(mo.selected_pos!=2u32){return mfail("move-up")};if(mo.order.at(2u32)!=before){return mfail("move-order")}
    var kb=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Down,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut kb,1440,900)){return mfail("key-run")};if(kb.selected_pos!=1u32){return mfail("key-down")}
    var st=app_make();st.dispatch_command(ui_media::CMD_STATE+1u32);if(st.data_state!=ui_media::STATE_LOADING){return mfail("loading")};st.dispatch_command(ui_media::CMD_STATE+2u32);if(st.data_state!=ui_media::STATE_EMPTY){return mfail("empty")};st.dispatch_command(ui_media::CMD_STATE+3u32);if(st.data_state!=ui_media::STATE_ERROR){return mfail("error")}
    var vis=visible_fixed(10000u32,58.0f,0.0f,460.0f,2u32);if(vis[1]-vis[0]>14u32){return mfail("visible-window")}
    return true
}
func mctrl():Modifiers{return Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false}}
func runtime_scale_check():bool{
    var app=app_make()
    headless_input_reset()
    headless_input_key(EventKind.KeyDown,KeyCode.Equal,mctrl(),false,"")
    headless_input_key(EventKind.KeyUp,KeyCode.Equal,mctrl(),false,"")
    headless_input_key(EventKind.KeyDown,KeyCode.Equal,mctrl(),false,"")
    headless_input_key(EventKind.KeyUp,KeyCode.Equal,mctrl(),false,"")
    var o=mopts(1440,900);o.max_frames=4u32
    if(!(run_headless(&mut app,o) is Result.Ok)){return mfail("runtime-run")}
    if(app.text_scale<1.99f){return mfail("runtime-scale-state")}
    if(!audit_ok(&mut app,1440,900,true)){return false}
    var narrow=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Equal,mctrl(),false,"");headless_input_key(EventKind.KeyUp,KeyCode.Equal,mctrl(),false,"");headless_input_key(EventKind.KeyDown,KeyCode.Equal,mctrl(),false,"");headless_input_key(EventKind.KeyUp,KeyCode.Equal,mctrl(),false,"")
    var n=mopts(640,1000);n.max_frames=4u32
    if(!(run_headless(&mut narrow,n) is Result.Ok)){return mfail("runtime-narrow-run")}
    if(narrow.text_scale<1.99f){return mfail("runtime-narrow-state")}
    return audit_ok(&mut narrow,640,1000,true)
}
func image_cache_check() : bool {
    var s=ui_images::image("lang/examples/ui_media/assets/covers/cover_0.png");if(s is ImageState.Failed){return mfail("image-load")};var st=ui_images::stats();if(st.entries==0u32){return mfail("image-cache")};unsafe{printf("media_image_cache entries=%u bytes=%lu hits=%lu misses=%lu\n",st.entries as int,st.bytes as long,st.hits as long,st.misses as long)};return true
}
func visualizer_perf() : bool {
    var app=app_make();app.playing=true;var ds=DisplayState.new(8192u32);var th=Theme.light();var p=unsafe(ui_internal::new_painter(&raw mut ds.list,&raw mut th,Size.new(320.0f,96.0f)));var cp=CanvasPaint{node:zeroed<NodeId>(),key:ui_media::k_visualizer(),id:CanvasId.zero(),bounds:Rect.new(0.0f,0.0f,320.0f,96.0f),scale:1.0f};var times:[31]i64=zeroed:unsafe<[31]i64>();var i:size_t=0u;while(i<31u){var t=std::chrono::Instant.now();app.paint_visualizer(cp,&mut p,(i as double)*16.0);times[i]=t.elapsed().as_micros();i=i+1u};i=0u;while(i<31u){var j=i+1u;while(j<31u){if(times[j]<times[i]){var z=times[i];times[i]=times[j];times[j]=z};j=j+1u};i=i+1u};unsafe{printf("media_visualizer_us p50=%ld p95=%ld p99=%ld\n",times[15],times[29],times[30])};if(times[30]>8000i64){return mfail("visualizer-budget")};return true
}
func shot(app:&mut ui_media::MediaApp,name:string_view,w:i32,h:i32,scale:float,update:bool) : bool {
    var o=mopts(w,h);o.scale=scale;o.font_size_scale=1.0f;var p=path::PathBuf.from("lang/examples/ui_media/screenshots/");var _outer=fs::create_dir_all(&p.as_path())
    var expected=string("lang/examples/ui_media/screenshots/");expected.append_view(&name);expected.append_view(".png")
    var out=expected.copy()
    if(!update){var t=path::PathBuf.from("/tmp/ui_goldens/media/");var _tmpdir=fs::create_dir_all(&t.as_path());var tmp=string("/tmp/ui_goldens/media/");tmp.append_view(&name);tmp.append_view(".png");out=tmp}
    var r=run_headless_shot(app,o,out.to_view());if(r is Result.Err){return mfail("shot")}
    var Ok(s)=r else return false
    if(update){return true}
    if(s.hash!=screenshot_expected_hash(expected.to_view())){var _saved=write_golden_actual(out.to_view(),expected.to_view());return mfail("shot-golden")}
    return true
}
func page_assert(app:&mut ui_media::MediaApp, spec:&PageSpec) : bool {
    var o=mopts(1440,900)
    var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return mfail("page-font")}
    var b=ui_internal::new_view_builder(16384u32,1440.0f,900.0f)
    var vp=Viewport{size:Size.new(1440.0f,900.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(1440.0f)}
    var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var vr=app.view(&fr,&mut b);if(vr is Result.Err){fs.close();return mfail("page-view")}
    var th=app.make_theme()
    var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),1440.0f,900.0f)
    var ls=ui_internal::new_layout_state(16384u32)
    var _lr=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(1440.0f,900.0f),Option.None<Key>())
    var snap=capture(&tree,&ls)
    fs.close()
    var pr=assert_page_snapshot(&snap,spec)
    if(pr is Result.Err){var Err(pe)=pr else return false;switch(pe){Assertion(code,message,tree)=>{unsafe{printf("media page %s\n%s\n",code.data(),message.data())}}default=>{unsafe{printf("media page error\n")}}};return mfail("page-semantics")}
    if(assert_no_overflow_snapshot(&snap) is Result.Err){return mfail("page-overflow")}
    return true
}
func page_check() : bool {
    var a=app_make()
    var s1=PageSpec.make("media/library")
    s1.require_min_nodes(30u32)
    s1.add(ComponentSpec.make().with_test_id("media_sidebar").with_role(Role.Navigation).with_name("Sidebar"))
    var media_sidebar=key_of("media_key",2002u64)
    s1.add(ComponentSpec.make().with_key(key_of("sidebar_item",media_sidebar.id()<<16u64)).with_role(Role.ListItem).with_name("Albums").with_selected(true))
    if(!page_assert(&mut a,&s1)){return false}

    var p=app_make();p.section=1u8
    var s2=PageSpec.make("media/playlist")
    s2.require_min_nodes(30u32)
    s2.add(ComponentSpec.make().with_test_id("media_sidebar").with_role(Role.Navigation).with_name("Sidebar"))
    s2.add(ComponentSpec.make().with_key(key_of("media_key",1701u64)).with_role(Role.List).with_name("Virtual list"))
    if(!page_assert(&mut p,&s2)){return false}
    return true
}
public func tour() : bool {
    if(!page_check()){return false}
    var up=golden_update_requested()
    var a=app_make();if(!shot(&mut a,"library_light",1440,900,1.0f,up)){return false}
    var d=app_make();d.theme_mode=ThemeMode.Dark;if(!shot(&mut d,"library_dark",1440,900,1.0f,up)){return false}
    var hc=app_make();hc.theme_mode=ThemeMode.HighContrast;if(!shot(&mut hc,"library_hc",1440,900,1.0f,up)){return false}
    var p=app_make();p.section=1u8;p.selected_pos=9990u32;p.playlist_offset=9990.0f*58.0f-240.0f;if(!shot(&mut p,"playlist_10000",1440,900,1.0f,up)){return false}
    var n=app_make();n.section=1u8;n.current_track=42u32;n.playing=true;n.position=73u32;if(!shot(&mut n,"now_playing",1440,900,1.0f,up)){return false}
    var v=app_make();v.section=1u8;v.current_track=17u32;v.playing=true;v.position=91u32;if(!shot(&mut v,"visualizer",1440,900,1.0f,up)){return false}
    var c=app_make();c.section=1u8;c.context_open=true;if(!shot(&mut c,"context_menu",1440,900,1.0f,up)){return false}
    var m=app_make();m.section=1u8;if(!shot(&mut m,"playlist_1024",1024,768,1.0f,up)){return false}
    var s=app_make();if(!shot(&mut s,"library_640",640,900,1.0f,up)){return false}
    var k=app_make();k.density=Density.Compact;if(!shot(&mut k,"compact_200",1024,900,2.0f,up)){return false}
    var l=app_make();l.data_state=ui_media::STATE_LOADING;if(!shot(&mut l,"loading_light",1440,900,1.0f,up)){return false}
    var e=app_make();e.data_state=ui_media::STATE_EMPTY;if(!shot(&mut e,"empty_light",1440,900,1.0f,up)){return false}
    var r=app_make();r.data_state=ui_media::STATE_ERROR;if(!shot(&mut r,"error_light",1440,900,1.0f,up)){return false}
    return true
}

func seek_probe(w:i32,h:i32) : [4]float {
    var app=app_make();app.section=1u8;app.current_track=0u32;app.position=42u32
    var o=mopts(w,h);var b=ui_internal::new_view_builder(16384u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var r=app.view(&fr,&mut b);if(r is Result.Err){return [0.0f,0.0f,0.0f,w as float]}
    var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),w as float,h as float);var ls=ui_internal::new_layout_state(16384u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var tr=ui_internal::layout_rect_for_key(&ls,key_of("media_key",1604u64));var tf=ui_internal::layout_rect_for_key(&ls,key_of("seek_fill",key_of("media_key",1604u64).id()))
    var tx=0.0f;var tw=-1.0f;var fw=-1.0f
    switch(tr){Some(rr)=>{tx=rr.x;tw=rr.w}None()=>{}}
    switch(tf){Some(rr)=>{fw=rr.w}None()=>{}}
    return [tx,tw,fw,w as float]
}
func seek_check() : bool {
    var widths:[3]i32=[640i32,1024i32,1440i32]
    var i:size_t=0u
    while(i<3u){
        var w=widths[i];var p=seek_probe(w,900)
        if(p[1]<120.0f||p[1]>340.0f){return mfail("seek-width")}
        if(p[0]+p[1]>p[3]){return mfail("seek-overflow")}
        var want=p[1]*(42.0f/150.0f)
        var d=p[2]-want;if(d<0.0f){d=0.0f-d};if(d>0.6f){return mfail("seek-fill")}
        i=i+1u
    }
    return true
}

func run() : bool { if(!semantics_check()){return false};if(!interaction_checks()){return false};if(!seek_check()){return false};if(!image_cache_check()){return false};if(!visualizer_perf()){return false};if(!runtime_scale_check()){return false};return true }
}

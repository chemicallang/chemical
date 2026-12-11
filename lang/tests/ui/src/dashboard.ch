// P7.2 Analytics dashboard interaction, semantics and screenshot tour.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;
using ui_internal::DisplayState;
using ui_internal::new_painter;

public namespace dashboard_tests {
func dfail(name:*char):bool{unsafe{printf("dashboard FAIL %s\n",name)};return false}
func dmods():Modifiers{return Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false}}
func dopts(w:i32,h:i32) : Options { var o=Options.make();o.width=w;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func run_app(app:&mut ui_dashboard::DashboardApp,w:i32,h:i32) : bool { return run_headless(app,dopts(w,h)) is Result.Ok }
func app_make() : ui_dashboard::DashboardApp { return ui_dashboard::DashboardApp.make() }
func audit_ok(app:&mut ui_dashboard::DashboardApp,w:i32,h:i32) : bool {
    var o=dopts(w,h);var sc=app.text_scale;if(sc<=0.0f){sc=1.0f};o.font_size_scale=sc;var fs=ui_internal::text_font_set_new();if(!ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")){return dfail("audit-font")}
    var b=ui_internal::new_view_builder(16384u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var r=app.view(&fr,&mut b);if(r is Result.Err){return dfail("audit-view")}
    var th=app.make_theme();var lc=ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut fs),w as float,h as float);var ls=ui_internal::new_layout_state(16384u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(w as float,h as float),Option.None<Key>());var audit=ui_internal::semantics_audit(&tree,AuditOptions.make());var snap=capture(&tree,&ls);fs.close()
    unsafe{printf("dashboard audit %dx%d scale=%f findings=%u errors=%u warnings=%u\n",w,h,sc,ui_internal::audit_finding_count(&audit),ui_internal::audit_error_count(&audit),ui_internal::audit_warning_count(&audit))}
    if(ui_internal::audit_error_count(&audit)!=0u32){return dfail("audit-errors")};if(assert_no_overflow_snapshot(&snap) is Result.Err){unsafe{printf("dashboard overflow findings=%u\n",overflow_findings_snapshot(&snap).size() as int)};return dfail("audit-overflow")};return true
}
func semantics_check() : bool {
    var a=app_make();if(!audit_ok(&mut a,1440,900)){return false}
    var b=app_make();b.theme_mode=ThemeMode.Dark;if(!audit_ok(&mut b,1440,900)){return false}
    var c=app_make();c.density=Density.Compact;if(!audit_ok(&mut c,1024,768)){return false}
    var d=app_make();d.page=1u8;if(!audit_ok(&mut d,640,900)){return false}
    var e=app_make();e.data_state=ui_dashboard::STATE_LOADING;if(!audit_ok(&mut e,1440,900)){return false}
    var f=app_make();f.data_state=ui_dashboard::STATE_EMPTY;if(!audit_ok(&mut f,1440,900)){return false}
    var g=app_make();g.data_state=ui_dashboard::STATE_ERROR;if(!audit_ok(&mut g,1440,900)){return false}
    var h=app_make();h.custom_active=true;h.custom_open=true;if(!audit_ok(&mut h,1440,900)){return false}
    var i=app_make();i.custom_active=true;i.custom_open=true;if(!audit_ok(&mut i,640,1000)){return false}
    return true
}
func interaction_checks() : bool {
    var nav=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Digit2,Modifiers{shift:false,ctrl:false,alt:true,meta:false,caps:false},false,"");if(!run_app(&mut nav,1440,900)){return dfail("nav-run")};if(nav.page!=1u8){return dfail("nav-page")}
    var rg=app_make();rg.dispatch_command(ui_dashboard::CMD_RANGE+1u32);if(rg.range!=1u8){return dfail("range")};if(rg.line.count()!=1u){return dfail("range-chart")}
    var cr=app_make();cr.dispatch_command(ui_dashboard::CMD_RANGE_CUSTOM);if(!cr.custom_active||!cr.custom_open){return dfail("custom-open")}
    cr.dispatch_command(ui_dashboard::CMD_CUSTOM_DAY+0u32);if(!cr.custom_start.is_set()){return dfail("custom-start")}
    cr.dispatch_command(ui_dashboard::CMD_CUSTOM_DAY+10u32);if(!cr.custom_end.is_set()){return dfail("custom-end")}
    cr.dispatch_command(ui_dashboard::CMD_CUSTOM_APPLY);if(cr.custom_open){return dfail("custom-apply")};if(cr.status_message.size()==0u){return dfail("custom-status")}
    var ci=app_make();ci.dispatch_command(ui_dashboard::CMD_RANGE_CUSTOM);ci.dispatch_command(ui_dashboard::CMD_CUSTOM_DAY+20u32);ci.dispatch_command(ui_dashboard::CMD_CUSTOM_DAY+5u32);if(date_range_valid(&ci.custom_start,&ci.custom_end)){return dfail("custom-order")};ci.dispatch_command(ui_dashboard::CMD_CUSTOM_APPLY);if(!ci.custom_open){return dfail("custom-invalid-apply")}
    var cc=app_make();cc.dispatch_command(ui_dashboard::CMD_RANGE_CUSTOM);cc.dispatch_command(ui_dashboard::CMD_CUSTOM_CANCEL);if(cc.custom_active||cc.custom_open){return dfail("custom-cancel")}
    var sr=app_make();sr.dispatch_command(ui_dashboard::CMD_TABLE_BASE+1u32);if(sr.table_sort_col!=1u8){return dfail("sort")};if(sr.order.size()!=100000u){return dfail("sort-size")}
    var fl=app_make();fl.start_focus=1u8;headless_input_reset();headless_input_text("api");if(!run_app(&mut fl,1440,900)){return dfail("filter-run")};if(fl.search_query.size()==0u){return dfail("filter-query")};if(fl.order.size()>=100000u){return dfail("filter-size")}
    var se=app_make();se.dispatch_command(ui_dashboard::CMD_TABLE_ROW+123u32);if(se.table_selected!=123u32){return dfail("select")};se.dispatch_command(ui_dashboard::CMD_PIN);if(!se.has_pinned){return dfail("pin")};se.dispatch_command(ui_dashboard::CMD_PIN);if(se.has_pinned){return dfail("unpin")}
    var ex=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.E,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut ex,1440,900)){return dfail("export-run")};if(ex.export_note.size()==0u){return dfail("export")}
    var rf=app_make();rf.data_state=ui_dashboard::STATE_ERROR;rf.dispatch_command(ui_dashboard::CMD_REFRESH);if(rf.data_state!=ui_dashboard::STATE_READY){return dfail("refresh")}
    var st=app_make();st.dispatch_command(ui_dashboard::CMD_STATE+1u32);if(st.data_state!=ui_dashboard::STATE_LOADING){return dfail("loading-state")};st.dispatch_command(ui_dashboard::CMD_STATE+2u32);if(st.data_state!=ui_dashboard::STATE_EMPTY){return dfail("empty-state")};st.dispatch_command(ui_dashboard::CMD_STATE+3u32);if(st.data_state!=ui_dashboard::STATE_ERROR){return dfail("error-state")}
    var kb=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Down, dmods(),false,"");if(!run_app(&mut kb,1440,900)){return dfail("key-run")};if(kb.table_selected!=1u32){return dfail("key-down")}
    var rz=app_make();var before=rz.table_widths[1];rz.dispatch_command(ui_dashboard::CMD_TABLE_RESIZE+1u32);if(rz.table_widths[1]<=before){return dfail("resize")}
    var vis=visible_fixed(100000u32,36.0f,0.0f,420.0f,3u32);if(vis[1]-vis[0]>30u32){return dfail("visible-window")}
    return true
}
func dno_mods():Modifiers{return Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false}}
func dshift():Modifiers{return Modifiers{shift:true,ctrl:false,alt:false,meta:false,caps:false}}
func dctrl():Modifiers{return Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false}}
func dmeta():Modifiers{return Modifiers{shift:false,ctrl:false,alt:false,meta:true,caps:false}}
func dnear(a:float,b:float):bool{var d=a-b;if(d<0.0f){d=0.0f-d};return d<0.06f}
func dash_table_key():Key{return key_of("table",key_of("dashboard_full_table",72u64).id())}
func dash_row_key(i:u64):Key{return key_of("table_row",(dash_table_key().id()<<32u64)|i)}
func dash_row_rect(row:u32):Rect{
    var app=app_make();app.page=1u8
    var o=dopts(1440,900);var fs=ui_internal::text_font_set_new();var _f=ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
    var b=ui_internal::new_view_builder(16384u32,1440.0f,900.0f);var vp=Viewport{size:Size.new(1440.0f,900.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(1440.0f)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var _v=app.view(&fr,&mut b);var lc=ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut fs),1440.0f,900.0f);var ls=ui_internal::new_layout_state(16384u32);var _l=ui_internal::layout_run(&mut ls,&b,&lc,&app.make_theme());var r=ui_internal::layout_rect_for_key(&ls,dash_row_key(row as u64));fs.close()
    switch(r){Some(rr)=>{return rr}None()=>{}};return Rect.new(0.0f,0.0f,0.0f,0.0f)
}
func dash_resize_probe(app:&ui_dashboard::DashboardApp) : [8]float {
    var o=dopts(1440,900);var fs=ui_internal::text_font_set_new();var _f=ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
    var b=ui_internal::new_view_builder(16384u32,1440.0f,900.0f);var vp=Viewport{size:Size.new(1440.0f,900.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(1440.0f)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var _v=app.view(&fr,&mut b);var diag=ui_internal::view_diagnostic_count(&b);var lc=ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut fs),1440.0f,900.0f);var ls=ui_internal::new_layout_state(16384u32);var _l=ui_internal::layout_run(&mut ls,&b,&lc,&app.make_theme());var warn=ui_internal::layout_warning_count(&ls)
    var hx=-1.0f;var hy=-1.0f;var hw=-1.0f;var hh=-1.0f;var px=-1.0f;var rr=1441.0f
    var hr=ui_internal::layout_rect_for_key(&ls,table_resize_handle_key(dash_table_key(),1u32));switch(hr){Some(r)=>{hx=r.x;hy=r.y;hw=r.w;hh=r.h}None()=>{}}
    var pr=ui_internal::layout_rect_for_key(&ls,key_of("table_col_label",(dash_table_key().id()<<16u64)|0u64));switch(pr){Some(r)=>{px=r.x}None()=>{}}
    var tr=ui_internal::layout_rect_for_key(&ls,dash_table_key());switch(tr){Some(r)=>{rr=r.x+r.w}None()=>{}}
    fs.close();return [hx,hy,hw,hh,px,rr,diag as float,warn as float]
}
func dash_click_at(r:Rect,mods:Modifiers){var x=r.x+r.w*0.5f;var y=r.y+r.h*0.5f;headless_input_pointer(EventKind.Press,x,y,1u8,mods);headless_input_pointer(EventKind.Release,x,y,1u8,mods)}
func dash_selection_check():bool{
    var app=app_make();app.page=1u8
    headless_input_reset()
    dash_click_at(dash_row_rect(0u32),dno_mods())
    dash_click_at(dash_row_rect(3u32),dshift())
    dash_click_at(dash_row_rect(1u32),dctrl())
    dash_click_at(dash_row_rect(5u32),dmeta())
    if(!run_app(&mut app,1440,900)){return dfail("sel-run")}
    var rows=app.table_selection.selected_rows();if(rows.size()!=4u){return dfail("sel-count")}
    var exp:[4]u32=[0u32,2u32,3u32,5u32];var i:size_t=0u;while(i<4u){if(rows.at(i)!=exp[i]){return dfail("sel-set")};i=i+1u}
    if(app.table_selection.anchor!=5u32||app.table_selection.primary!=5u32){return dfail("sel-anchor")}
    if(app.table_selected!=5u32){return dfail("sel-primary")}
    return true
}
func dash_resize_check():bool{
    var app=app_make();app.page=1u8;var before=dash_resize_probe(&app);if(before[2]<=0.0f){return dfail("resize-handle")}
    var x=before[0]+before[2]*0.5f;var y=before[1]+before[3]*0.5f
    headless_input_reset();headless_input_pointer(EventKind.Press,x,y,1u8,dno_mods());headless_input_pointer(EventKind.PointerMove,x+40.0f,y,1u8,dno_mods());headless_input_pointer(EventKind.Release,x+40.0f,y,1u8,dno_mods())
    if(!run_app(&mut app,1440,900)){return dfail("resize-run")}
    if(!dnear(app.table_widths[1],230.0f)){return dfail("resize-delta")}
    if(app.table_widths[0]!=130.0f){return dfail("resize-pinned-width")}
    var after=dash_resize_probe(&app)
    if(!dnear(after[4],before[4])){return dfail("resize-pinned-x")}
    if(after[5]>1440.0f){return dfail("resize-overflow")}
    if(after[6]!=0.0f||after[7]!=0.0f){return dfail("resize-layout")}
    return true
}
func runtime_keys() { headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Equal,dctrl(),false,"");headless_input_key(EventKind.KeyUp,KeyCode.Equal,dctrl(),false,"");headless_input_key(EventKind.KeyDown,KeyCode.Equal,dctrl(),false,"");headless_input_key(EventKind.KeyUp,KeyCode.Equal,dctrl(),false,"") }
func runtime_scale_check():bool{
    var app=app_make();runtime_keys()
    var o=dopts(1440,900);o.max_frames=4u32
    if(!(run_headless(&mut app,o) is Result.Ok)){return dfail("runtime-run")}
    if(!dnear(app.text_scale,2.0f)){return dfail("runtime-scale-state")}
    if(!audit_ok(&mut app,1440,900)){return false}
    var narrow=app_make();runtime_keys()
    var n=dopts(640,1000);n.max_frames=4u32
    if(!(run_headless(&mut narrow,n) is Result.Ok)){return dfail("runtime-narrow-run")}
    if(!dnear(narrow.text_scale,2.0f)){return dfail("runtime-narrow-state")}
    return audit_ok(&mut narrow,640,1000)
}
func chart_perf() : bool {
    var c=ui_dashboard::perf_chart(10000u32);var ds=DisplayState.new(100000u32);var th=Theme.light();var p=ui_internal::new_painter(&raw mut ds.list,&raw mut th,Size.new(640.0f,240.0f));var cp=CanvasPaint{node:zeroed<NodeId>(),key:key("perf"),id:CanvasId.zero(),bounds:Rect.new(0.0f,0.0f,640.0f,240.0f),scale:1.0f}
    var times:[7]i64;var i:size_t=0u;while(i<7u){var t=std::chrono::Instant.now();chart_paint(&c,cp,&mut p);times[i]=t.elapsed().as_micros();i=i+1u};var j=0u;while(j<7u){var k=j+1u;while(k<7u){if(times[k]<times[j]){var z=times[j];times[j]=times[k];times[k]=z};k=k+1u};j=j+1u};unsafe{printf("dashboard_chart_10k_us p50=%ld p95=%ld p99=%ld\n",times[3],times[5],times[6])};if(times[6]>4000i64){return dfail("chart-budget")};return true
}
func shot(app:&mut ui_dashboard::DashboardApp,name:string_view,w:i32,h:i32,scale:float,update:bool) : bool {
    var o=dopts(w,h);o.scale=scale;o.font_size_scale=1.0f;var p=path::PathBuf.from("lang/examples/ui_dashboard/screenshots/");var _outer=fs::create_dir_all(&p.as_path())
    var expected=string("lang/examples/ui_dashboard/screenshots/");expected.append_view(&name);expected.append_view(".png")
    var out=expected.copy()
    if(!update){var t=path::PathBuf.from("/tmp/ui_goldens/dashboard/");var _tmpdir=fs::create_dir_all(&t.as_path());var tmp=string("/tmp/ui_goldens/dashboard/");tmp.append_view(&name);tmp.append_view(".png");out=tmp}
    var r=run_headless_shot(app,o,out.to_view());if(r is Result.Err){return dfail("shot")}
    var Ok(s)=r else return false
    if(update){return true}
    if(!golden_hash_or_pixels_match(s.hash,screenshot_expected_hash(expected.to_view()),out.to_view(),expected.to_view())){var _saved=write_golden_actual(out.to_view(),expected.to_view());return dfail("shot-golden")};if(s.hash!=screenshot_expected_hash(expected.to_view())){unsafe{printf("dashboard pixel-golden: hash table stale, decoded pixels identical\n")}}
    return true
}
func page_check() : bool {
    var a=app_make()
    var o=dopts(1440,900)
    var fs=ui_internal::text_font_set_new();if(!ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")){return dfail("page-font")}
    var b=ui_internal::new_view_builder(16384u32,1440.0f,900.0f)
    var vp=Viewport{size:Size.new(1440.0f,900.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(1440.0f)}
    var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var vr=a.view(&fr,&mut b);if(vr is Result.Err){fs.close();return dfail("page-view")}
    var th=a.make_theme()
    var lc=ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut fs),1440.0f,900.0f)
    var ls=ui_internal::new_layout_state(16384u32)
    var _lr=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(1440.0f,900.0f),Option.None<Key>())
    var snap=capture(&tree,&ls)
    fs.close()
    var spec=PageSpec.make("dashboard/overview")
    spec.require_min_nodes(40u32)
    spec.add(ComponentSpec.make().with_test_id("dashboard_sidebar").with_role(Role.Navigation).with_name("Sidebar"))
    spec.add(ComponentSpec.make().with_key(key_of("dashboard_refresh",10u64)).with_role(Role.Button).with_name("Refresh"))
    spec.add(ComponentSpec.make().with_key(key_of("dashboard_export",11u64)).with_role(Role.Button).with_name("Export"))
    spec.add(ComponentSpec.make().with_test_id("dashboard_table").with_role(Role.Table).with_name("Table"))
    var pr=assert_page_snapshot(&snap,&spec)
    if(pr is Result.Err){var Err(pe)=pr else return false;switch(pe){Assertion(code,message,tree)=>{unsafe{printf("dashboard page %s\n%s\n",code.data(),message.data())}}default=>{unsafe{printf("dashboard page error\n")}}};return dfail("page-semantics")}
    if(assert_no_overflow_snapshot(&snap) is Result.Err){return dfail("page-overflow")}
    return true
}
public func tour() : bool {
    if(!page_check()){return false}
    var up=golden_update_requested()
    var a=app_make();if(!shot(&mut a,"overview_light",1440,900,1.0f,up)){return false}
    var d=app_make();d.theme_mode=ThemeMode.Dark;if(!shot(&mut d,"overview_dark",1440,900,1.0f,up)){return false}
    var hc=app_make();hc.theme_mode=ThemeMode.HighContrast;if(!shot(&mut hc,"overview_high_contrast",1440,900,1.0f,up)){return false}
    var t=app_make();t.page=1u8;t.table_selected=4u32;t.table_offset=64.0f;t.has_pinned=true;t.pinned_release=t.current_row();if(!shot(&mut t,"releases_table",1440,900,1.0f,up)){return false}
    var z=app_make();z.page=1u8;z.table_selected=99990u32;z.table_offset=99990.0f*36.0f;if(!shot(&mut z,"releases_100k",1440,900,1.0f,up)){return false}
    var o1=app_make();o1.page=0u8;if(!shot(&mut o1,"overview_1024",1024,1000,1.0f,up)){return false}
    var o2=app_make();o2.page=0u8;if(!shot(&mut o2,"overview_640",640,1000,1.0f,up)){return false}
    var m=app_make();m.page=1u8;if(!shot(&mut m,"releases_1024",1024,900,1.0f,up)){return false}
    var s=app_make();s.page=1u8;if(!shot(&mut s,"releases_640",640,1000,1.0f,up)){return false}
    var c=app_make();c.density=Density.Compact;c.page=1u8;if(!shot(&mut c,"compact_200",1200,900,2.0f,up)){return false}
    var l=app_make();l.data_state=ui_dashboard::STATE_LOADING;if(!shot(&mut l,"loading_light",1440,900,1.0f,up)){return false}
    var cr=app_make();cr.custom_active=true;cr.custom_open=true;if(!shot(&mut cr,"overview_custom_range",1440,1100,1.0f,up)){return false}
    var e=app_make();e.data_state=ui_dashboard::STATE_EMPTY;if(!shot(&mut e,"empty_light",1440,900,1.0f,up)){return false}
    var r=app_make();r.data_state=ui_dashboard::STATE_ERROR;if(!shot(&mut r,"error_light",1440,900,1.0f,up)){return false}
    return true
}
func run() : bool { if(!semantics_check()){return false};if(!interaction_checks()){return false};if(!chart_perf()){return false};if(!dash_selection_check()){return false};if(!dash_resize_check()){return false};if(!runtime_scale_check()){return false};return true }
}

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
func run_app(app:&mut ui_dashboard::DashboardApp,w:i32,h:i32) : bool { ui_internal::style_store_reset(); return run_headless(app,dopts(w,h)) is Result.Ok }
func app_make() : ui_dashboard::DashboardApp { return ui_dashboard::DashboardApp.make() }
func audit_ok(app:&mut ui_dashboard::DashboardApp,w:i32,h:i32) : bool {
    ui_internal::style_store_reset()
    var o=dopts(w,h);o.theme=app.theme_mode;var sc=app.text_scale;if(sc<=0.0f){sc=1.0f};o.font_size_scale=sc;var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return dfail("audit-font")}
    var b=ui_internal::new_view_builder(16384u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var r=app.view(&fr,&mut b);if(r is Result.Err){return dfail("audit-view")}
    var th=app.make_theme();var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),w as float,h as float);var ls=ui_internal::new_layout_state(16384u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(w as float,h as float),Option.None<Key>());var audit=ui_internal::semantics_audit(&tree,AuditOptions.make());var snap=capture(&tree,&ls);fs.close()
    unsafe{printf("dashboard audit %dx%d scale=%f findings=%u errors=%u warnings=%u\n",w,h,sc,ui_internal::audit_finding_count(&audit),ui_internal::audit_error_count(&audit),ui_internal::audit_warning_count(&audit))}
    if(ui_internal::audit_error_count(&audit)!=0u32){
        var fi:u32=0u32
        while(fi<ui_internal::audit_finding_count(&audit)){
            var ff=ui_internal::audit_finding(&audit,fi)
            if(ff.severity==AuditSeverity.Error){
                unsafe{printf("audit error %s key=%llu msg=%s\n",ff.code.data(),ff.key.id(),ff.message.data())}
                var ni:u32=0u32
                while(ni<tree.nodes.size()){var nn=ui_internal::semantics_node_at(&tree,ni);if(nn.key.equals_key(ff.key)){unsafe{printf("  node label=%s fg=%u,%u,%u,%u bg=%u,%u,%u,%u role=%s\n",nn.semantics.label.data(),nn.foreground.r as int,nn.foreground.g as int,nn.foreground.b as int,nn.foreground.a as int,nn.background.r as int,nn.background.g as int,nn.background.b as int,nn.background.a as int,ui_internal::semantics_role_name(nn.semantics.role).data())}};ni=ni+1u32}
            }
            fi=fi+1u32
        }
        return dfail("audit-errors")
    };if(assert_no_overflow_snapshot(&snap) is Result.Err){unsafe{printf("dashboard overflow findings=%u\n",overflow_findings_snapshot(&snap).size() as int)};return dfail("audit-overflow")};return true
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
    var j=app_make();j.page=1u8;if(!audit_ok(&mut j,1440,900)){return false}
    var k=app_make();k.page=1u8;if(!audit_ok(&mut k,1024,900)){return false}
    var l=app_make();l.page=1u8;if(!audit_ok(&mut l,640,1000)){return false}
    var m=app_make();m.theme_mode=ThemeMode.HighContrast;if(!audit_ok(&mut m,1440,900)){return false}
    var n=app_make();n.palette_open=true;if(!audit_ok(&mut n,1440,900)){return false}
    var o=app_make();if(!audit_ok(&mut o,900,900)){return false}
    var p=app_make();p.page=1u8;if(!audit_ok(&mut p,900,900)){return false}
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
    var o=dopts(1440,900);var fs=ui_internal::text_font_set_new();var _f=unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))
    var b=ui_internal::new_view_builder(16384u32,1440.0f,900.0f);var vp=Viewport{size:Size.new(1440.0f,900.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(1440.0f)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var _v=app.view(&fr,&mut b);var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),1440.0f,900.0f);var ls=ui_internal::new_layout_state(16384u32);var _l=ui_internal::layout_run(&mut ls,&b,&lc,&app.make_theme());var r=ui_internal::layout_rect_for_key(&ls,dash_row_key(row as u64));fs.close()
    switch(r){Some(rr)=>{return rr}None()=>{}};return Rect.new(0.0f,0.0f,0.0f,0.0f)
}
func dash_resize_probe(app:&ui_dashboard::DashboardApp) : [8]float {
    ui_internal::style_store_reset()
    var o=dopts(1440,900);var fs=ui_internal::text_font_set_new();var _f=unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))
    var b=ui_internal::new_view_builder(16384u32,1440.0f,900.0f);var vp=Viewport{size:Size.new(1440.0f,900.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(1440.0f)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var _v=app.view(&fr,&mut b);var diag=ui_internal::view_diagnostic_count(&b);var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),1440.0f,900.0f);var ls=ui_internal::new_layout_state(16384u32);var _l=ui_internal::layout_run(&mut ls,&b,&lc,&app.make_theme());var warn=ui_internal::layout_warning_count(&ls)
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
func dash_rect(app:&ui_dashboard::DashboardApp,k:Key,w:i32,h:i32,ts:f32) : Rect {
    ui_internal::style_store_reset()
    var o=dopts(w,h);o.font_size_scale=ts;o.theme=app.theme_mode
    var fs=ui_internal::text_font_set_new();var _f=unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))
    var b=ui_internal::new_view_builder(16384u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var _v=app.view(&fr,&mut b);var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),w as float,h as float);var ls=ui_internal::new_layout_state(16384u32);var _l=ui_internal::layout_run(&mut ls,&b,&lc,&app.make_theme());var r=ui_internal::layout_rect_for_key(&ls,k);fs.close()
    switch(r){Some(rr)=>{return rr}None()=>{}};return Rect.new(0.0f,0.0f,0.0f,0.0f)
}
func dash_click(app:&mut ui_dashboard::DashboardApp,k:Key,w:i32,h:i32,ts:f32) : bool {
    var r=dash_rect(app,k,w,h,ts);if(r.w<=0.0f || r.h<=0.0f){return false};dash_click_at(r,dno_mods());return true
}
func dash_search_key() : Key { return key_of("dashboard_search",5u64) }
func dash_palette_key() : Key { return key_of("dashboard_palette",6u64) }
func dash_palette_search_key() : Key { return key_of("palette_search",dash_palette_key().id()) }
func dash_palette_item_key(i:u64) : Key { return key_of("palette_item",(dash_palette_key().id()<<8u64)|i) }
func dash_sidebar_key() : Key { return key_of("dashboard_sidebar",8u64) }
func dash_nav_key(i:u64) : Key { return key_of("sidebar_item",(dash_sidebar_key().id()<<16u64)|i) }
func dash_seg_key(i:u64) : Key { return key_of("seg",(key_of("dashboard_range",9u64).id()<<8u64)|i) }
func dash_overview_table_key() : Key { return key_of("table",key_of("dashboard_overview_table",71u64).id()) }
func dash_table_body_key(k:Key) : Key { return key_of("table_body",k.id()) }
func dash_table_col_key(k:Key,i:u64) : Key { return key_of("table_col",(k.id()<<16u64)|i) }
func dash_search_clear_key() : Key { return key_of("clear",dash_search_key().id()) }
func dash_pin_key() : Key { return key_of("selected_pin",key_of("dashboard_full_table",72u64).id()+1000u64) }
func dr_inside(outer:Rect,inner:Rect):bool{
    var e=0.75f
    return inner.w>0.0f && inner.h>0.0f && inner.x>=outer.x-e && inner.y>=outer.y-e && inner.x+inner.w<=outer.x+outer.w+e && inner.y+inner.h<=outer.y+outer.h+e
}
func dr_overlap(a:Rect,b:Rect):bool{
    if(a.w<=0.0f||a.h<=0.0f||b.w<=0.0f||b.h<=0.0f){return false}
    if(a.x+a.w<=b.x+0.5f||b.x+b.w<=a.x+0.5f){return false}
    if(a.y+a.h<=b.y+0.5f||b.y+b.h<=a.y+0.5f){return false}
    return true
}
func dr_cy(r:Rect):float{return r.y+r.h*0.5f}
func dash_body_shift(app:&ui_dashboard::DashboardApp,w:i32,h:i32,ts:f32) : float {
    ui_internal::style_store_reset()
    var o=dopts(w,h);o.font_size_scale=ts;o.theme=app.theme_mode
    var fs=ui_internal::text_font_set_new();var _f=unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))
    var b=ui_internal::new_view_builder(16384u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var _v=app.view(&fr,&mut b);var th=app.make_theme();var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),w as float,h as float);var ls=ui_internal::new_layout_state(16384u32);var _l=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var ds=DisplayState.new(16384u32);var _n=ui_internal::display_build(&mut ds,&b,&ls,&th,&lc.text,Size.new(w as float,h as float))
    var sh=0.0f;var i:size_t=0u
    unsafe { while(i<ds.list.commands.size()){var c=ds.list.commands.get_ptr(i)[0];if(c.kind==ui_internal::DisplayCommandKind.TransformPush && c.transform.m[5]<sh){sh=c.transform.m[5]};i=i+1u} }
    fs.close();return sh
}
func dash_geometry_checks():bool{
    // Header toolbar geometry at wide 1x: controls aligned in one row, search
    // field sized/aligned with the right edge and never overlapping buttons.
    var app=app_make()
    var search=dash_rect(&app,dash_search_key(),1440,900,1.0f)
    if(search.w<=0.0f||search.h<=0.0f){return dfail("geo-search-rect")}
    if(search.h<36.0f||search.h>44.0f){return dfail("geo-search-height")}
    if(search.w<220.0f){return dfail("geo-search-width")}
    var controls=dash_rect(&app,key("dashboard_controls"),1440,900,1.0f)
    if(!dr_inside(controls,search)){return dfail("geo-search-controls")}
    var range=dash_rect(&app,key_of("dashboard_range",9u64),1440,900,1.0f)
    var custom=dash_rect(&app,key_of("dashboard_custom",12u64),1440,900,1.0f)
    var refresh=dash_rect(&app,key_of("dashboard_refresh",10u64),1440,900,1.0f)
    var exportb=dash_rect(&app,key_of("dashboard_export",11u64),1440,900,1.0f)
    if(dr_overlap(search,range)||dr_overlap(search,custom)||dr_overlap(search,refresh)||dr_overlap(search,exportb)){return dfail("geo-search-overlap")}
    if(exportb.x+exportb.w>search.x-4.0f){return dfail("geo-search-gap")}
    if(dr_overlap(range,custom)||dr_overlap(custom,refresh)||dr_overlap(refresh,exportb)){return dfail("geo-actions-overlap")}
    var cy0=dr_cy(search);var cy1=dr_cy(range);var cy2=dr_cy(custom);var cy3=dr_cy(refresh);var cy4=dr_cy(exportb)
    if(cy1<cy0-3.0f||cy1>cy0+3.0f||cy2<cy0-3.0f||cy2>cy0+3.0f||cy3<cy0-3.0f||cy3>cy0+3.0f||cy4<cy0-3.0f||cy4>cy0+3.0f){return dfail("geo-actions-center")}
    var head=dash_rect(&app,key("dashboard_head"),1440,900,1.0f)
    var title=dash_rect(&app,key("dashboard_title"),1440,900,1.0f)
    var sub=dash_rect(&app,key("dashboard_sub"),1440,900,1.0f)
    var kpi=dash_rect(&app,key("kpi_row_wide"),1440,900,1.0f)
    var charts=dash_rect(&app,key("dashboard_charts"),1440,900,1.0f)
    var lower=dash_rect(&app,key("dashboard_lower"),1440,900,1.0f)
    if(!dr_inside(head,title)||!dr_inside(head,sub)||!dr_inside(head,controls)){return dfail("geo-head-inside")}
    if(dr_overlap(title,sub)||dr_overlap(sub,controls)||dr_overlap(controls,kpi)||dr_overlap(kpi,charts)||dr_overlap(charts,lower)){return dfail("geo-head-overlap")}
    if(title.y+title.h>sub.y+0.75f||sub.y+sub.h>controls.y+0.75f||controls.y+controls.h>kpi.y+0.75f||kpi.y+kpi.h>charts.y+0.75f||charts.y+charts.h>lower.y+0.75f){return dfail("geo-head-order")}
    if(lower.y+lower.h>900.75f){return dfail("geo-overview-fits")}
    // Line chart: title -> legend -> canvas -> x axis stack without overlap;
    // y-axis labels stay left of canvas; x ticks don't collide.
    var chart_k=key_of("dashboard_line_chart",60u64).id()
    var chart=key_of("chart",chart_k)
    var cr=dash_rect(&app,chart,1440,900,1.0f)
    var ctitle=dash_rect(&app,key_of("chart_title",chart.id()),1440,900,1.0f)
    var legend=dash_rect(&app,key_of("chart_legend",chart.id()),1440,900,1.0f)
    var canvas=dash_rect(&app,key_of("plot",chart.id()),1440,900,1.0f)
    var xrow=dash_rect(&app,key_of("chart_xaxis",chart.id()),1440,900,1.0f)
    var ycol=dash_rect(&app,key_of("chart_yaxis",chart.id()),1440,900,1.0f)
    if(!dr_inside(cr,ctitle)||!dr_inside(cr,legend)||!dr_inside(cr,canvas)||!dr_inside(cr,xrow)){return dfail("geo-chart-inside")}
    if(dr_overlap(ctitle,legend)||dr_overlap(legend,canvas)||dr_overlap(canvas,xrow)){return dfail("geo-chart-overlap")}
    if(ctitle.y+ctitle.h>legend.y+0.75f||legend.y+legend.h>canvas.y+0.75f||canvas.y+canvas.h>xrow.y+0.75f||xrow.y+xrow.h>cr.y+cr.h+0.75f){return dfail("geo-chart-order")}
    if(canvas.w<120.0f||canvas.h<80.0f){return dfail("geo-chart-size")}
    if(ycol.x+ycol.w>canvas.x+0.75f){return dfail("geo-chart-yaxis-overlap")}
    var prev_tick=Rect.zero()
    var ti:u32=0u32
    while(ti<=4u32){
        var tk=key_of("chart_xtick",(chart.id()<<8u64)|(ti as u64))
        var tr=dash_rect(&app,tk,1440,900,1.0f)
        if(!dr_inside(xrow,tr)){return dfail("geo-chart-xtick-inside")}
        if(ti>0u32 && dr_overlap(prev_tick,tr)){return dfail("geo-chart-xtick-overlap")}
        prev_tick=tr
        var yk=key_of("chart_ytick",(chart.id()<<8u64)|(ti as u64))
        var yr=dash_rect(&app,yk,1440,900,1.0f)
        if(yr.w<=0.0f||yr.x+yr.w>canvas.x+0.75f){return dfail("geo-chart-ytick-clip")}
        if(yr.x<cr.x-0.75f){return dfail("geo-chart-ytick-left")}
        ti=ti+1u32
    }
    // Bar chart paints all eight category labels, non-overlapping.
    var bar_k=key_of("dashboard_bar_chart",62u64).id()
    var bar=key_of("chart",bar_k)
    var bxrow=dash_rect(&app,key_of("chart_xaxis",bar.id()),1440,900,1.0f)
    var prev_bar=Rect.zero()
    var bi:u32=0u32
    while(bi<8u32){
        var bk=key_of("chart_xtick",(bar.id()<<8u64)|(bi as u64))
        var btr=dash_rect(&app,bk,1440,900,1.0f)
        if(!dr_inside(bxrow,btr)){return dfail("geo-bar-label-inside")}
        if(bi>0u32 && dr_overlap(prev_bar,btr)){return dfail("geo-bar-label-overlap")}
        prev_bar=btr
        bi=bi+1u32
    }
    // Releases table: columns fill the table width, headers and cells align,
    // resize separators stay inside the header, rows fill viewport.
    var rel=app_make();rel.page=1u8
    var tk2=dash_table_key();var tid=tk2.id()
    var tbl=dash_rect(&rel,tk2,1440,900,1.0f)
    var hdr=dash_rect(&rel,key_of("table_header",tid),1440,900,1.0f)
    var body=dash_rect(&rel,key_of("table_body",tid),1440,900,1.0f)
    if(!dr_inside(tbl,hdr)||!dr_inside(tbl,body)){return dfail("geo-table-inside")}
    if(hdr.y+hdr.h>body.y+0.75f||body.y+body.h>tbl.y+tbl.h+0.75f){return dfail("geo-table-order")}
    var ci:u64=0u64
    while(ci<4u64){
        var hc=dash_rect(&rel,key_of("table_col",(tid<<16u64)|ci),1440,900,1.0f)
        var cellk=key_of("table_cell",(tid<<48u64)|ci)
        var cc=dash_rect(&rel,cellk,1440,900,1.0f)
        if(!dr_inside(hdr,hc)){return dfail("geo-table-header-cell")}
        if(!dr_inside(body,cc)){return dfail("geo-table-row-cell")}
        if(cc.x<hc.x-1.0f||cc.x>hc.x+1.0f){return dfail("geo-table-col-align")}
        if(cc.w<hc.w-1.0f||cc.w>hc.w+1.0f){return dfail("geo-table-col-width")}
        var rline=dash_rect(&rel,key_of("table_resize_line",(tid<<16u64)|ci),1440,900,1.0f)
        if(!dr_inside(hdr,rline)){return dfail("geo-table-resize-inside")}
        if(rline.w>2.5f){return dfail("geo-table-resize-width")}
        ci=ci+1u64
    }
    var hlast=dash_rect(&rel,key_of("table_col",(tid<<16u64)|3u64),1440,900,1.0f)
    if(hlast.x+hlast.w>tbl.x+tbl.w+0.75f||hlast.x+hlast.w<tbl.x+tbl.w-1.5f){return dfail("geo-table-fill-width")}
    var r0=dash_rect(&rel,dash_row_key(0u64),1440,900,1.0f)
    var r9=dash_rect(&rel,dash_row_key(9u64),1440,900,1.0f)
    if(r0.y<body.y-0.75f||r9.y+r9.h>body.y+body.h+0.75f){return dfail("geo-table-rows-fit")}
    // Fixed-offset 100k scroll: the rendered body must be translated by
    // overscan_rows*row_h - offset so the selected row anchors at viewport top
    // and overscan rows are clipped above instead of pushing rows down.
    var sc=app_make();sc.page=1u8;sc.table_selected=99990u32;sc.table_selection.select_only(99990u32);sc.table_offset=99990.0f*36.0f
    var sshift=dash_body_shift(&sc,1440,900,1.0f)
    if(sshift>-106.0f||sshift<-110.0f){return dfail("geo-scroll-shift")}
    var sc2=app_make();sc2.page=1u8;sc2.table_offset=64.0f
    var sshift2=dash_body_shift(&sc2,1440,900,1.0f)
    if(sshift2>-62.0f||sshift2<-66.0f){return dfail("geo-scroll-partial")}
    // Narrow/compact layouts stack controls and keep the search full width.
    var nar=app_make()
    var nsearch=dash_rect(&nar,dash_search_key(),640,1000,1.0f)
    var ncontrols=dash_rect(&nar,key("dashboard_controls"),640,1000,1.0f)
    if(!dr_inside(ncontrols,nsearch)){return dfail("geo-narrow-controls")}
    if(nsearch.x>ncontrols.x+1.0f||nsearch.w<ncontrols.w-1.5f){return dfail("geo-narrow-search-width")}
    if(nsearch.x+nsearch.w>640.75f){return dfail("geo-narrow-overflow")}
    var nb=dash_rect(&nar,key("dashboard_buttons"),640,1000,1.0f)
    if(dr_overlap(nb,nsearch)||nb.y+nb.h>nsearch.y+0.75f){return dfail("geo-narrow-search-order")}
    // 900px still stacks the header controls rather than overflowing.
    var mid=app_make()
    var mids=dash_rect(&mid,dash_search_key(),900,900,1.0f)
    var midc=dash_rect(&mid,key("dashboard_controls"),900,900,1.0f)
    if(!dr_inside(midc,mids)){return dfail("geo-900-controls")}
    if(mids.x>midc.x+1.0f||mids.w<midc.w-1.5f){return dfail("geo-900-search-width")}
    var midb=dash_rect(&mid,key("dashboard_buttons"),900,900,1.0f)
    if(dr_overlap(midb,mids)||midb.y+midb.h>mids.y+0.75f){return dfail("geo-900-search-order")}
    var nrel=app_make();nrel.page=1u8
    var ntbl=dash_rect(&nrel,tk2,640,1000,1.0f)
    var nl=dash_rect(&nrel,key_of("table_col",(tid<<16u64)|3u64),640,1000,1.0f)
    if(nl.x+nl.w>ntbl.x+ntbl.w+0.75f||nl.x+nl.w<ntbl.x+ntbl.w-1.5f){return dfail("geo-narrow-table-fill")}
    // 200% text: header controls still fit/align without overlap, and the
    // 640-wide stacked layout keeps search below the button rows.
    var big=app_make();big.text_scale=2.0f
    var bsearch=dash_rect(&big,dash_search_key(),1440,900,2.0f)
    var bcontrols=dash_rect(&big,key("dashboard_controls"),1440,900,2.0f)
    var bexport=dash_rect(&big,key_of("dashboard_export",11u64),1440,900,2.0f)
    if(!dr_inside(bcontrols,bsearch)){return dfail("geo-200-search")}
    if(bsearch.h<72.0f||bsearch.h>84.0f){return dfail("geo-200-search-height")}
    if(dr_overlap(bsearch,bexport)||bexport.x+bexport.w>bsearch.x-3.0f){return dfail("geo-200-overlap")}
    var bsub=dash_rect(&big,key("dashboard_sub"),1440,900,2.0f)
    if(dr_overlap(bsub,bsearch)){return dfail("geo-200-sub-overlap")}
    var bchart=dash_rect(&big,key_of("plot",chart.id()),1440,900,2.0f)
    var bxaxis=dash_rect(&big,key_of("chart_xaxis",chart.id()),1440,900,2.0f)
    if(dr_overlap(bchart,bxaxis)){return dfail("geo-200-chart-overlap")}
    // Custom range picker occupies a bounded card inside the header and its
    // month navigation/calendar/actions stay inside.
    var capp=app_make();capp.custom_active=true;capp.custom_open=true
    var picker=dash_rect(&capp,key("dashboard_custom_range"),1440,900,1.0f)
    var ckpi=dash_rect(&capp,key("kpi_row_wide"),1440,900,1.0f)
    if(picker.w<=0.0f||picker.h<=0.0f){return dfail("geo-custom-picker")}
    if(picker.x<256.0f||picker.x+picker.w>1424.75f){return dfail("geo-custom-bounds")}
    if(dr_overlap(picker,ckpi)||picker.y+picker.h>ckpi.y+0.75f){return dfail("geo-custom-kpi")}
    var cnav=dash_rect(&capp,key_of("dr_nav",key("dashboard_custom_range").id()),1440,900,1.0f)
    var cgrid=dash_rect(&capp,key_of("cal_grid",key_of("dr_cal",key("dashboard_custom_range").id()).id()),1440,900,1.0f)
    var cact=dash_rect(&capp,key_of("dr_actions",key("dashboard_custom_range").id()),1440,900,1.0f)
    if(!dr_inside(picker,cnav)||!dr_inside(picker,cgrid)||!dr_inside(picker,cact)){return dfail("geo-custom-inside")}
    if(cnav.y+cnav.h>cgrid.y+0.75f||cgrid.y+cgrid.h>cact.y+0.75f){return dfail("geo-custom-order")}
    var cprev=dash_rect(&capp,key_of("dr_prev",(key("dashboard_custom_range").id()<<8u64)|4u64),1440,900,1.0f)
    var cnext=dash_rect(&capp,key_of("dr_next",(key("dashboard_custom_range").id()<<8u64)|5u64),1440,900,1.0f)
    if(!dr_inside(cnav,cprev)||!dr_inside(cnav,cnext)||dr_overlap(cprev,cnext)){return dfail("geo-custom-nav")}
    var cmonth=dash_rect(&capp,key_of("dr_month",key("dashboard_custom_range").id()),1440,900,1.0f)
    var cmcenter=cmonth.x+cmonth.w*0.5f;var cncenter=cnav.x+cnav.w*0.5f
    if(!dr_inside(cnav,cmonth)||cmcenter<cncenter-0.75f||cmcenter>cncenter+0.75f){return dfail("geo-custom-month-center")}
    // Palette overlay stays inside the viewport and centered.
    var pal=app_make();pal.palette_open=true
    var pr=dash_rect(&pal,dash_palette_key(),1440,900,1.0f)
    if(pr.w<300.0f||pr.h<=0.0f){return dfail("geo-palette-rect")}
    if(pr.x<0.0f||pr.y<0.0f||pr.x+pr.w>1440.75f||pr.y+pr.h>900.75f){return dfail("geo-palette-bounds")}
    var pcenter=pr.x+pr.w*0.5f
    if(pcenter<718.0f||pcenter>722.0f){return dfail("geo-palette-center")}
    var plast=dash_rect(&pal,key_of("palette_item",(dash_palette_key().id()<<8u64)|9u64),1440,900,1.0f)
    if(!dr_inside(pr,plast)){return dfail("geo-palette-last-item")}
    var psearch=dash_rect(&pal,dash_palette_search_key(),1440,900,1.0f)
    if(!dr_inside(pr,psearch)||dr_overlap(psearch,plast)){return dfail("geo-palette-search")}
    return true
}
func dash_ptr_checks():bool{
    // Sidebar click navigates to Releases through the real hit-test/command path.
    var nav=app_make();headless_input_reset();if(!dash_click(&mut nav,dash_nav_key(1u64),1440,900,1.0f)){return dfail("ptr-nav-rect")}
    if(!run_app(&mut nav,1440,900)){return dfail("ptr-nav-run")};if(nav.page!=1u8){return dfail("ptr-nav-page")};if(nav.last_command!=ui_dashboard::CMD_NAV_RELEASES){return dfail("ptr-nav-cmd")}
    // Range segmented click selects 7 days and rebuilds the charts.
    var rg=app_make();headless_input_reset();if(!dash_click(&mut rg,dash_seg_key(1u64),1440,900,1.0f)){return dfail("ptr-seg-rect")}
    if(!run_app(&mut rg,1440,900)){return dfail("ptr-seg-run")};if(rg.range!=1u8){return dfail("ptr-seg-range")};if(rg.line.count()!=1u){return dfail("ptr-seg-chart")}
    // Custom range button opens the picker.
    var cr=app_make();headless_input_reset();if(!dash_click(&mut cr,key_of("dashboard_custom",12u64),1440,900,1.0f)){return dfail("ptr-custom-rect")}
    if(!run_app(&mut cr,1440,900)){return dfail("ptr-custom-run")};if(!cr.custom_active||!cr.custom_open){return dfail("ptr-custom-open")}
    // Refresh recovers from the error state and Export records its local note.
    var rf=app_make();rf.data_state=ui_dashboard::STATE_ERROR;headless_input_reset();if(!dash_click(&mut rf,key_of("dashboard_refresh",10u64),1440,900,1.0f)){return dfail("ptr-refresh-rect")}
    if(!run_app(&mut rf,1440,900)){return dfail("ptr-refresh-run")};if(rf.data_state!=ui_dashboard::STATE_READY){return dfail("ptr-refresh-state")}
    var ex=app_make();headless_input_reset();if(!dash_click(&mut ex,key_of("dashboard_export",11u64),1440,900,1.0f)){return dfail("ptr-export-rect")}
    if(!run_app(&mut ex,1440,900)){return dfail("ptr-export-run")};if(ex.export_note.size()==0u){return dfail("ptr-export-note")}
    // Clicking Search focuses the field; typing filters without opening the palette.
    var sf=app_make();headless_input_reset();if(!dash_click(&mut sf,dash_search_key(),1440,900,1.0f)){return dfail("ptr-search-rect")}
    headless_input_text("api");if(!run_app(&mut sf,1440,900)){return dfail("ptr-search-run")}
    if(sf.search_query.to_view().equals_with_len("api",3u)!=true){return dfail("ptr-search-query")};if(sf.order.size()>=100000u){return dfail("ptr-search-filter")};if(sf.palette_open){return dfail("ptr-search-palette")}
    // Clear button restores the full release stream.
    var cl=app_make();cl.search_query=string("api");cl.rebuild_order();headless_input_reset();if(!dash_click(&mut cl,dash_search_clear_key(),1440,900,1.0f)){return dfail("ptr-clear-rect")}
    if(!run_app(&mut cl,1440,900)){return dfail("ptr-clear-run")};if(cl.search_query.size()!=0u){return dfail("ptr-clear-query")};if(cl.order.size()!=100000u){return dfail("ptr-clear-order")}
    // Table row select, header sort, pin, and wheel scroll go through pointer paths.
    var tb=app_make();tb.page=1u8;headless_input_reset();var rowr=dash_rect(&tb,dash_row_key(1u32),1440,900,1.0f)
    if(rowr.w<=0.0f){return dfail("ptr-row-rect")};dash_click_at(rowr,dno_mods())  // rect computed from same layout; click direct
    if(!run_app(&mut tb,1440,900)){return dfail("ptr-row-run")};if(tb.table_selected!=1u32){return dfail("ptr-row-select")}
    var so=app_make();so.page=1u8;headless_input_reset();if(!dash_click(&mut so,dash_table_col_key(dash_table_key(),1u64),1440,900,1.0f)){return dfail("ptr-sort-rect")}
    if(!run_app(&mut so,1440,900)){return dfail("ptr-sort-run")};if(so.table_sort_col!=1u8){return dfail("ptr-sort-col")}
    var pn=app_make();pn.page=1u8;pn.table_selected=1u32;pn.table_selection.select_only(1u32);headless_input_reset();if(!dash_click(&mut pn,dash_pin_key(),1440,900,1.0f)){return dfail("ptr-pin-rect")}
    if(!run_app(&mut pn,1440,900)){return dfail("ptr-pin-run")};if(!pn.has_pinned){return dfail("ptr-pin-state")}
    var sc=app_make();sc.page=1u8;headless_input_reset();var br=dash_rect(&sc,dash_table_body_key(dash_table_key()),1440,900,1.0f)
    if(br.w<=0.0f){return dfail("ptr-scroll-rect")};headless_input_wheel(br.x+br.w*0.5f,br.y+br.h*0.5f,0.0f,-120.0f,dno_mods());if(!run_app(&mut sc,1440,900)){return dfail("ptr-scroll-run")}
    if(sc.table_offset<=0.0f){return dfail("ptr-scroll-offset")}
    return true
}
func dash_palette_checks():bool{
    // Ctrl+K opens the palette and focuses its search field.
    var p=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.K,dctrl(),false,"");if(!run_app(&mut p,1440,900)){return dfail("pal-open-run")}
    if(!p.palette_open){return dfail("pal-open")}
    // Typing in the palette query updates palette_query even when the main search was never focused.
    var pt=app_make();pt.start_focus=6u8;headless_input_reset();headless_input_text("exp");if(!run_app(&mut pt,1440,900)){return dfail("pal-type-run")}
    if(!pt.palette_open){return dfail("pal-type-open")};if(!pt.palette_query.to_view().equals_with_len("exp",3u)){return dfail("pal-type-query")}
    // Clicking a palette item runs its command and closes the palette.
    var pc=app_make();pc.palette_open=true;headless_input_reset();if(!dash_click(&mut pc,dash_palette_item_key(1u64),1440,900,1.0f)){return dfail("pal-item-rect")}
    if(!run_app(&mut pc,1440,900)){return dfail("pal-item-run")};if(pc.page!=1u8){return dfail("pal-item-page")};if(pc.palette_open){return dfail("pal-item-close")}
    // Escape closes an open palette.
    var pe=app_make();pe.palette_open=true;headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Escape,dno_mods(),false,"");if(!run_app(&mut pe,1440,900)){return dfail("pal-esc-run")}
    if(pe.palette_open){return dfail("pal-esc-close")}
    // Advertised keyboard shortcuts still work: Ctrl+E export, Ctrl+Shift+D dark, Ctrl+Shift+C compact.
    var ke=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.E, dctrl(),false,"");if(!run_app(&mut ke,1440,900)){return dfail("key-export-run")};if(ke.export_note.size()==0u){return dfail("key-export")}
    var kd=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.D,Modifiers{shift:true,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut kd,1440,900)){return dfail("key-dark-run")};if(kd.theme_mode!=ThemeMode.Dark){return dfail("key-dark")}
    var kc=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.C,Modifiers{shift:true,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut kc,1440,900)){return dfail("key-compact-run")};if(kc.density!=Density.Compact){return dfail("key-compact")}
    // Enter activates the focused Refresh control.
    var en=app_make();en.start_focus=4u8;headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,dno_mods(),false,"");if(!run_app(&mut en,1440,900)){return dfail("key-enter-run")};if(en.command_count==0u32){return dfail("key-enter-refresh")}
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
    if(!audit_ok(&mut narrow,640,1000)){return false}
    var rel=app_make();runtime_keys();rel.page=1u8;var ro=dopts(1440,900);ro.max_frames=4u32
    if(!(run_headless(&mut rel,ro) is Result.Ok)){return dfail("runtime-release-run")}
    return audit_ok(&mut rel,1440,900)
}
func chart_perf() : bool {
    var c=ui_dashboard::perf_chart(10000u32);var ds=DisplayState.new(100000u32);var th=Theme.light();var p=unsafe(ui_internal::new_painter(&raw mut ds.list,&raw mut th,Size.new(640.0f,240.0f)));var cp=CanvasPaint{node:zeroed<NodeId>(),key:key("perf"),id:CanvasId.zero(),bounds:Rect.new(0.0f,0.0f,640.0f,240.0f),scale:1.0f}
    var times:[7]i64;var i:size_t=0u;while(i<7u){var t=std::chrono::Instant.now();chart_paint(&c,cp,&mut p);times[i]=t.elapsed().as_micros();i=i+1u};var j=0u;while(j<7u){var k=j+1u;while(k<7u){if(times[k]<times[j]){var z=times[j];times[j]=times[k];times[k]=z};k=k+1u};j=j+1u};unsafe{printf("dashboard_chart_10k_us p50=%ld p95=%ld p99=%ld\n",times[3],times[5],times[6])};if(times[6]>4000i64){return dfail("chart-budget")};return true
}
func shot(app:&mut ui_dashboard::DashboardApp,name:string_view,w:i32,h:i32,scale:float,update:bool) : bool {
    ui_internal::style_store_reset()
    var o=dopts(w,h);o.scale=scale;var stsc=app.text_scale;if(stsc<=0.0f){stsc=1.0f};o.font_size_scale=stsc;var p=path::PathBuf.from("lang/examples/ui_dashboard/screenshots/");var _outer=fs::create_dir_all(&p.as_path())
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
    var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return dfail("page-font")}
    var b=ui_internal::new_view_builder(16384u32,1440.0f,900.0f)
    var vp=Viewport{size:Size.new(1440.0f,900.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(1440.0f)}
    var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var vr=a.view(&fr,&mut b);if(vr is Result.Err){fs.close();return dfail("page-view")}
    var th=a.make_theme()
    var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),1440.0f,900.0f)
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
    spec.add(ComponentSpec.make().with_key(dash_search_key()).with_role(Role.SearchBox).with_name("Search releases"))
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
    var t=app_make();t.page=1u8;t.table_selected=4u32;t.table_offset=72.0f;t.has_pinned=true;t.pinned_release=t.current_row();if(!shot(&mut t,"releases_table",1440,900,1.0f,up)){return false}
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
    var tx=app_make();tx.text_scale=2.0f;if(!shot(&mut tx,"overview_text_200",1440,900,1.0f,up)){return false}
    var tn=app_make();tn.text_scale=2.0f;if(!shot(&mut tn,"overview_640_text_200",640,1000,1.0f,up)){return false}
    var pl=app_make();pl.palette_open=true;if(!shot(&mut pl,"palette_light",1440,900,1.0f,up)){return false}
    var rt=app_make();rt.page=1u8;rt.text_scale=2.0f;if(!shot(&mut rt,"releases_text_200",1440,900,1.0f,up)){return false}
    return true
}
func run() : bool { if(!semantics_check()){return false};if(!interaction_checks()){return false};if(!dash_geometry_checks()){return false};if(!dash_ptr_checks()){return false};if(!dash_palette_checks()){return false};if(!chart_perf()){return false};if(!dash_selection_check()){return false};if(!dash_resize_check()){return false};if(!runtime_scale_check()){return false};return true }
}

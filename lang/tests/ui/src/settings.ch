// P7.1 Settings app interaction, semantics and screenshot tour.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace settings_tests {
func sfail(name:*char):bool{unsafe{printf("settings FAIL %s\n",name)};return false}
func smods():Modifiers{return Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false}}
func sopts(w:i32,h:i32) : Options { var o=Options.make();o.width=w;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func run_app(app:&mut ui_settings::SettingsApp, w:i32, h:i32) : bool { return run_headless(app,sopts(w,h)) is Result.Ok }
func app_make() : ui_settings::SettingsApp { var a=ui_settings::SettingsApp.make();a.start_focus=0u8;return a }
func audit_ok(app:&mut ui_settings::SettingsApp, w:i32 = 1100, h:i32 = 760, check_overflow:bool = false) : bool {
    var o=sopts(w,h);o.theme=app.theme_mode;var sc=app.text_scale;if(sc<=0.0f){sc=1.0f};o.font_size_scale=sc;var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return sfail("audit-font")}
    var b=ui_internal::new_view_builder(8192u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var r=app.view(&fr,&mut b);if(r is Result.Err){return sfail("audit-view")}
    var th=app.make_theme();var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),w as float,h as float);var ls=ui_internal::new_layout_state(8192u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(w as float,h as float),Option.None<Key>());var audit=ui_internal::semantics_audit(&tree,AuditOptions.make());var snap=capture(&tree,&ls);fs.close()
    unsafe{printf("settings audit scale=%f findings=%u errors=%u warnings=%u\n",sc,ui_internal::audit_finding_count(&audit),ui_internal::audit_error_count(&audit),ui_internal::audit_warning_count(&audit))}
    if(ui_internal::audit_error_count(&audit)!=0u32){return sfail("audit-errors")};if(check_overflow && assert_no_overflow_snapshot(&snap) is Result.Err){unsafe{printf("settings overflow findings=%u\n",overflow_findings_snapshot(&snap).size() as int)};return sfail("audit-overflow")}
    return true
}
func semantics_check() : bool {
    var a=app_make();if(!audit_ok(&mut a)){return false}
    var b=app_make();b.page=1u8;b.theme_mode=ThemeMode.Dark;b.density=Density.Compact;b.text_scale=1.25f;if(!audit_ok(&mut b)){return false}
    var d=app_make();d.page=3u8;d.danger_open=true;if(!audit_ok(&mut d)){return false}
    return true
}
func interaction_checks() : bool {
    var a=app_make();a.start_focus=1u8;headless_input_reset();headless_input_text("!");if(!run_app(&mut a,1100,760)){return sfail("name-run")};if(a.name.size()<=12u){return sfail("name-typing")}
    var nav=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Digit2,Modifiers{shift:false,ctrl:false,alt:true,meta:false,caps:false},false,"");if(!run_app(&mut nav,1100,760)){return sfail("nav-run")};if(nav.page!=1u8){return sfail("nav-page")}
    var pal=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.K,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut pal,1100,760)){return sfail("palette-run")};if(!pal.palette_open){return sfail("palette-open")}
    var sv=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.S,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut sv,1100,760)){return sfail("save-run")};if(sv.saved_name.size()==0u){return sfail("save-empty")}
    var th=app_make();th.page=1u8;headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.D,Modifiers{shift:true,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut th,1100,760)){return sfail("theme-run")};if(th.theme_mode!=ThemeMode.Dark){return sfail("theme-dark")}
    var nt=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.N,Modifiers{shift:true,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut nt,1100,760)){return sfail("notify-run")};if(nt.notif_product){return sfail("notify-toggle")}
    var dg=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.X,Modifiers{shift:true,ctrl:true,alt:false,meta:false,caps:false},false,"");headless_input_key(EventKind.KeyDown,KeyCode.Delete,Modifiers{shift:true,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut dg,1100,760)){return sfail("danger-run")};if(!dg.danger_done || dg.danger_open){return sfail("danger-confirm")}
    return true
}
func ctrl_mods():Modifiers{return Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false}}
func runtime_scale_check():bool{
    var app=app_make()
    headless_input_reset()
    headless_input_key(EventKind.KeyDown,KeyCode.Equal,ctrl_mods(),false,"")
    headless_input_key(EventKind.KeyUp,KeyCode.Equal,ctrl_mods(),false,"")
    headless_input_key(EventKind.KeyDown,KeyCode.Equal,ctrl_mods(),false,"")
    headless_input_key(EventKind.KeyUp,KeyCode.Equal,ctrl_mods(),false,"")
    var o=sopts(1100,760);o.max_frames=4u32
    if(!(run_headless(&mut app,o) is Result.Ok)){return sfail("runtime-run")}
    if(app.text_scale<1.99f){return sfail("runtime-scale-state")}
    if(!audit_ok(&mut app,1100,760,true)){return false}
    var narrow=app_make();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Equal,ctrl_mods(),false,"");headless_input_key(EventKind.KeyUp,KeyCode.Equal,ctrl_mods(),false,"");headless_input_key(EventKind.KeyDown,KeyCode.Equal,ctrl_mods(),false,"");headless_input_key(EventKind.KeyUp,KeyCode.Equal,ctrl_mods(),false,"")
    var n=sopts(640,1000);n.max_frames=4u32
    if(!(run_headless(&mut narrow,n) is Result.Ok)){return sfail("runtime-narrow-run")}
    if(narrow.text_scale<1.99f){return sfail("runtime-narrow-state")}
    return audit_ok(&mut narrow,640,1000,true)
}
func shot(app:&mut ui_settings::SettingsApp,name:string_view,w:i32,h:i32,scale:float,update:bool) : bool {
    var o=sopts(w,h);o.scale=scale;var stsc=app.text_scale;if(stsc<=0.0f){stsc=1.0f};o.font_size_scale=stsc;var p=path::PathBuf.from("lang/examples/ui_settings/screenshots/");var _outer=fs::create_dir_all(&p.as_path())
    var expected=string("lang/examples/ui_settings/screenshots/");expected.append_view(&name);expected.append_view(".png")
    var out=expected.copy()
    if(!update){var t=path::PathBuf.from("/tmp/ui_goldens/settings/");var _tmpdir=fs::create_dir_all(&t.as_path());var tmp=string("/tmp/ui_goldens/settings/");tmp.append_view(&name);tmp.append_view(".png");out=tmp}
    var r=run_headless_shot(app,o,out.to_view());if(r is Result.Err){return sfail("shot")}
    var Ok(s)=r else return false
    if(update){return true}
    if(s.hash!=screenshot_expected_hash(expected.to_view())){var _saved=write_golden_actual(out.to_view(),expected.to_view());return sfail("shot-golden")}
    return true
}
func page_check() : bool {
    var a=app_make()
    var o=sopts(1100,760)
    var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return sfail("page-font")}
    var b=ui_internal::new_view_builder(8192u32,1100.0f,760.0f)
    var vp=Viewport{size:Size.new(1100.0f,760.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(1100.0f)}
    var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var vr=a.view(&fr,&mut b);if(vr is Result.Err){fs.close();return sfail("page-view")}
    var th=a.make_theme()
    var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),1100.0f,760.0f)
    var ls=ui_internal::new_layout_state(8192u32)
    var _lr=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(1100.0f,760.0f),Option.None<Key>())
    var snap=capture(&tree,&ls)
    fs.close()
    var spec=PageSpec.make("settings/profile")
    spec.require_min_nodes(30u32)
    spec.add(ComponentSpec.make().with_test_id("settings_sidebar").with_role(Role.Navigation).with_name("Sidebar"))
    spec.add(ComponentSpec.make().with_key(key_of("settings_search_field",9u64)).with_role(Role.SearchBox).with_name("Search"))
    spec.add(ComponentSpec.make().with_key(key("settings_title")).with_role(Role.Text).with_name("Settings"))
    spec.add(ComponentSpec.make().with_test_id("profile_actions").with_role(Role.Toolbar))
    spec.add(ComponentSpec.make().with_key(key_of("settings_name",1u64)).with_role(Role.TextField).with_name("Display name"))
    var pr=assert_page_snapshot(&snap,&spec)
    if(pr is Result.Err){var Err(pe)=pr else return false;switch(pe){Assertion(code,message,tree)=>{unsafe{printf("settings page %s\n%s\n",code.data(),message.data())}}default=>{unsafe{printf("settings page error\n")}}};return sfail("page-semantics")}
    if(assert_no_overflow_snapshot(&snap) is Result.Err){return sfail("page-overflow")}
    return true
}
func geom_rect(ls:&ui_internal::LayoutState,k:Key) : Rect {
    var r=ui_internal::layout_rect_for_key(ls,k)
    if(r is Option.Some){var Some(v)=r else return Rect.zero();return v}
    return Rect.zero()
}
func geom_inside(o:Rect,i:Rect) : bool { return i.w>0.0f && i.h>0.0f && i.x>=o.x-0.5f && i.y>=o.y-0.5f && i.x+i.w<=o.x+o.w+0.5f && i.y+i.h<=o.y+o.h+0.5f }
func geom_disjoint(a:Rect,b:Rect) : bool { return a.x+a.w<=b.x+0.5f || b.x+b.w<=a.x+0.5f || a.y+a.h<=b.y+0.5f || b.y+b.h<=a.y+0.5f }
func geom_view(app:&ui_settings::SettingsApp,w:i32,h:i32) : ui_internal::LayoutState {
    ui_internal::style_store_reset()
    var o=sopts(w,h);var sc=app.text_scale;if(sc<=0.0f){sc=1.0f};o.font_size_scale=sc
    var fs=ui_internal::text_font_set_new();var _fa=unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))
    var b=ui_internal::new_view_builder(8192u32,w as float,h as float);var vp=Viewport{size:Size.new(w as float,h as float),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w as float)};var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var _vr=app.view(&fr,&mut b);var th=app.make_theme();var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),w as float,h as float);var ls=ui_internal::new_layout_state(8192u32);var _lr=ui_internal::layout_run(&mut ls,&b,&lc,&th);fs.close()
    return ls
}
func geometry_checks() : bool {
    // 640px at 200%: wrapped subtitle pushes search/actions down, fields stack
    // in one column, and the profile panel follows the actions.
    var p=app_make();p.text_scale=2.0f
    var ls=geom_view(&p,640,1000)
    var title=geom_rect(&ls,key("settings_title"));var sub=geom_rect(&ls,key("settings_sub"));var sk=key_of("settings_search_field",9u64);var srch=geom_rect(&ls,sk);var sb=geom_rect(&ls,key_of("settings_palette_button",7u64));var panel=geom_rect(&ls,key_of("profile_form",30u64))
    if(sub.h<=20.0f || !geom_disjoint(sub,srch) || srch.y < sub.y+sub.h-0.5f){return sfail("geom-header-wrap")}
    if(sb.y < srch.y+srch.h-0.5f || !geom_disjoint(srch,sb)){return sfail("geom-actions-stack")}
    if(panel.y < sb.y+sb.h-0.5f || panel.w<=0.0f || panel.x<0.0f || panel.x+panel.w>640.5f){return sfail("geom-profile-panel")}
    var name=geom_rect(&ls,key_of("settings_name",1u64));var email=geom_rect(&ls,key_of("settings_email",2u64));var role=geom_rect(&ls,key_of("settings_role",3u64))
    if(!geom_inside(panel,name) || !geom_inside(panel,email) || !geom_inside(panel,role)){return sfail("geom-profile-fields")}
    if(!geom_disjoint(name,email) || email.y < name.y+name.h-0.5f || role.y < email.y+email.h-0.5f){return sfail("geom-profile-stack")}
    // Appearance at 640/200%: stacked rows and wrapped accent swatches stay
    // inside the panel and never overlap one another.
    var a=app_make();a.page=1u8;a.text_scale=2.0f
    var als=geom_view(&a,640,1000);var ap=geom_rect(&als,key_of("appearance_panel",31u64))
    var theme=geom_rect(&als,key_of("appearance_theme",11u64));var dens=geom_rect(&als,key_of("appearance_density",12u64));var scale=geom_rect(&als,key_of("appearance_scale",13u64))
    if(!geom_inside(ap,theme) || !geom_inside(ap,dens) || !geom_inside(ap,scale)){return sfail("geom-appearance-controls")}
    if(!geom_disjoint(theme,dens) || !geom_disjoint(dens,scale)){return sfail("geom-appearance-stack")}
    var prev=Rect.zero();var i:u64=0u64
    while(i<5u64){var ac=geom_rect(&als,key_of("accent_choice",i));if(!geom_inside(ap,ac)){return sfail("geom-accent-inside")};if(i>0u64 && !geom_disjoint(prev,ac)){return sfail("geom-accent-overlap")};prev=ac;i=i+1u64}
    // Switches: the label wraps but never overlaps its track/knob; track stays
    // inside the row and the knob travels inside the track.
    var n=app_make();n.page=2u8;n.text_scale=2.0f
    var nls=geom_view(&n,640,1000);var np=geom_rect(&nls,key_of("notifications_panel",32u64));var sw=key_of("notif_product",21u64)
    var srow=geom_rect(&nls,sw);var slab=geom_rect(&nls,key_of("label",sw.id()));var st=geom_rect(&nls,key_of("switch_track",sw.id()));var skn=geom_rect(&nls,key_of("switch_knob",sw.id()))
    if(!geom_inside(np,srow) || !geom_inside(srow,slab) || !geom_inside(srow,st) || !geom_inside(st,skn)){return sfail("geom-switch-bounds")}
    if(!geom_disjoint(slab,st)){return sfail("geom-switch-label-track")}
    var sw2=key_of("notif_security",22u64);var srow2=geom_rect(&nls,sw2)
    if(!geom_disjoint(srow,srow2) || srow2.y < srow.y+srow.h-0.5f){return sfail("geom-switch-rows")}
    var n2=app_make();n2.page=3u8;n2.text_scale=2.0f
    var s2ls=geom_view(&n2,640,1000);var sp33=geom_rect(&s2ls,key_of("security_panel",33u64));var tfa=key_of("security_2fa",25u64)
    var tl=geom_rect(&s2ls,key_of("label",tfa.id()));var tt=geom_rect(&s2ls,key_of("switch_track",tfa.id()))
    if(!geom_inside(sp33,geom_rect(&s2ls,tfa)) || !geom_disjoint(tl,tt)){return sfail("geom-security-switch")}
    var sessions=geom_rect(&s2ls,key_of("security_sessions",34u64));var danger=geom_rect(&s2ls,key_of("security_danger",35u64))
    if(sessions.w<=0.0f || sessions.x<0.0f || sessions.x+sessions.w>640.5f || !geom_disjoint(sessions,danger)){return sfail("geom-security-panels")}
    // Dialog at 200%: actions stay inside the panel and the viewport.
    var d=app_make();d.page=3u8;d.text_scale=2.0f;d.danger_open=true
    var dls=geom_view(&d,1100,1000);var dk=key_of("settings_delete_dialog",36u64);var dp=geom_rect(&dls,key_of("dialog_panel",dk.id()));var da=geom_rect(&dls,key_of("dialog_actions",dk.id()))
    if(!geom_inside(Rect.new(0.0f,0.0f,1100.0f,1000.0f),dp) || !geom_inside(dp,da)){return sfail("geom-dialog")}
    return true
}
func responsive_audit() : bool {
    var pages:[4]u64=[0u64,1u64,2u64,3u64]
    var i:size_t=0u
    while(i<4u){var a=app_make();a.page=pages[i] as u8;a.text_scale=2.0f;if(!audit_ok(&mut a,640,1000,true)){return false};i=i+1u}
    var d=app_make();d.theme_mode=ThemeMode.Dark;d.page=1u8;if(!audit_ok(&mut d,1100,760)){return false}
    var h=app_make();h.theme_mode=ThemeMode.HighContrast;h.page=3u8;h.danger_open=true;if(!audit_ok(&mut h,1100,900)){return false}
    return true
}
public func tour() : bool {
    if(!page_check()){return false}
    var up=golden_update_requested()
    var a=ui_settings::SettingsApp.make();a.start_focus=0u8;if(!shot(&mut a,"profile_light",1100,760,1.0f,up)){return false}
    var d=ui_settings::SettingsApp.make();d.theme_mode=ThemeMode.Dark;if(!shot(&mut d,"profile_dark",1100,760,1.0f,up)){return false}
    var hc=ui_settings::SettingsApp.make();hc.theme_mode=ThemeMode.HighContrast;if(!shot(&mut hc,"profile_high_contrast",1100,760,1.0f,up)){return false}
    var ap=ui_settings::SettingsApp.make();ap.page=1u8;if(!shot(&mut ap,"appearance_light",1100,1000,1.0f,up)){return false}
    var nt=ui_settings::SettingsApp.make();nt.page=2u8;if(!shot(&mut nt,"notifications_light",1100,760,1.0f,up)){return false}
    var se=ui_settings::SettingsApp.make();se.page=3u8;se.danger_open=true;if(!shot(&mut se,"security_dialog",1100,900,1.0f,up)){return false}
    var sc=ui_settings::SettingsApp.make();sc.page=3u8;if(!shot(&mut sc,"security_light",1100,900,1.0f,up)){return false}
    var c=ui_settings::SettingsApp.make();c.density=Density.Compact;c.text_scale=1.0f;if(!shot(&mut c,"profile_compact_200",1200,900,2.0f,up)){return false}
    var ad=ui_settings::SettingsApp.make();ad.page=1u8;ad.theme_mode=ThemeMode.Dark;if(!shot(&mut ad,"appearance_dark",1100,760,1.0f,up)){return false}
    var p2=ui_settings::SettingsApp.make();p2.text_scale=2.0f;if(!shot(&mut p2,"profile_text_200",1100,1000,1.0f,up)){return false}
    var m=ui_settings::SettingsApp.make();m.text_scale=2.0f;if(!shot(&mut m,"profile_640_text_200",640,1400,1.0f,up)){return false}
    var am=ui_settings::SettingsApp.make();am.page=1u8;am.text_scale=2.0f;if(!shot(&mut am,"appearance_640_text_200",640,1400,1.0f,up)){return false}
    var pal=ui_settings::SettingsApp.make();pal.palette_open=true;if(!shot(&mut pal,"palette_light",1100,760,1.0f,up)){return false}
    var er=ui_settings::SettingsApp.make();er.name=string();er.email=string("bad");er.name_error=string("Name is required");er.email_error=string("Enter a valid email address");er.save_status=string("Fix the highlighted fields before saving.");if(!shot(&mut er,"profile_errors",1100,1000,1.0f,up)){return false}
    var nm=ui_settings::SettingsApp.make();nm.page=2u8;nm.text_scale=2.0f;if(!shot(&mut nm,"notifications_640_text_200",640,1600,1.0f,up)){return false}
    var sm=ui_settings::SettingsApp.make();sm.page=3u8;sm.text_scale=2.0f;if(!shot(&mut sm,"security_640_text_200",640,2200,1.0f,up)){return false}
    var dm=ui_settings::SettingsApp.make();dm.page=3u8;dm.text_scale=2.0f;dm.danger_open=true;if(!shot(&mut dm,"security_dialog_text_200",1100,1200,1.0f,up)){return false}
    return true
}
func danger_contrast() : bool {
    var b=ui_internal::new_view_builder(64u32,320.0f,200.0f);var root=ui_internal::view_root(&b);var d=button(&mut b,key("danger_button"),ButtonProps.make("Delete",CommandId.make(1u32),ButtonVariant.Danger));b.child(root,d)
    var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return sfail("danger-font")}
    var th=Theme.light();var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),320.0f,200.0f);var ls=ui_internal::new_layout_state(64u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th);var tr=ui_internal::semantics_build(&b,&ls,&th,Size.new(320.0f,200.0f),Option.None<Key>());var r=ui_internal::semantics_audit(&tr,AuditOptions.make());fs.close()
    var i:u32=0u32;while(i<ui_internal::audit_finding_count(&r)){var f=ui_internal::audit_finding(&r,i);var code=string_view("UI-A11Y-007");if(f.code.equals(&code)){return sfail("danger-contrast")};i=i+1u32};return true
}
func run() : bool { if(!semantics_check()){return false};if(!danger_contrast()){return false};if(!interaction_checks()){return false};if(!runtime_scale_check()){return false};if(!geometry_checks()){return false};if(!responsive_audit()){return false};return true }
}

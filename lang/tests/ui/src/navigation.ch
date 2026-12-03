// P4.7 layout/navigation component tests.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace nav_tests {
func nfail(name : *char) : bool { unsafe { printf("navigation FAIL %s\n", name) }; return false }
func same(a:string_view,b:string_view) : bool { if(a.size()!=b.size()){return false};var i:size_t=0u;while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u};return true }
func mods(ctrl:bool) : Modifiers { return Modifiers{shift:false,ctrl:ctrl,alt:false,meta:false,caps:false} }
func k_tabs() : Key { return key_of("tabs",1u64) }
func k_tab(i:u32) : Key { return key_of("tab",(k_tabs().id()<<8u64)|(i as u64)) }
func k_side() : Key { return key_of("side",2u64) }
func k_side_item(i:u32) : Key { return key_of("sidebar_item",(k_side().id()<<16u64)|(i as u64)) }
func k_split() : Key { return key_of("split",3u64) }
func k_divider() : Key { return key_of("split_divider",k_split().id()) }
func k_shell() : Key { return key_of("shell",4u64) }
func k_page() : Key { return key_of("page",5u64) }
func tab_items() : vector<TabItem> { var v=vector<TabItem>();v.push(TabItem.make("Overview",CommandId.make(600u32),"12"));v.push(TabItem.make("Activity",CommandId.make(601u32),""));v.push(TabItem.make("Settings",CommandId.make(602u32),"3"));return v }
func side_items() : vector<SidebarItem> { var a=vector<SidebarItem>();a.push(SidebarItem.make("Home",CommandId.make(610u32),true,false));a.push(SidebarItem.make("Search",CommandId.make(611u32),false,false));return a }
@direct_init public struct TabsApp { var selected:u32; var commands:u32; var last:u32 }
impl Application for TabsApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { ctx.focus(k_tab(0u32));return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var items=tab_items();var n=tabs(b,k_tabs(),TabsProps.make(self.selected,items.as_span()));b.child(root,n);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.id.raw()>=600u32){self.last=p.id.raw();self.selected=p.id.raw()-600u32}}default=>{}}};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init public struct SidebarApp { var collapsed:bool; var commands:u32; var last_focus:Key }
impl Application for SidebarApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { ctx.focus(k_side_item(0u32));return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var items=side_items();var secs=vector<SidebarSection>();secs.push(SidebarSection.make("Main",items.as_span()));var h=sidebar(b,k_side(),SidebarProps.make(self.collapsed,secs.as_span(),CommandId.make(620u32)));b.child(root,h.root);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Focus){self.last_focus=ev.key};if(ev.kind==EventKind.Command){self.commands=self.commands+1u32};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init public struct SplitApp { var ratio:float; var commands:u32 }
impl Application for SplitApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { ctx.focus(k_divider());return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Px(640.0f)).height(Dim.Px(360.0f)).background(ColorToken.Surface));var h=split_pane(b,k_split(),SplitPaneProps.make(SplitAxis.Horizontal,self.ratio,CommandId.make(630u32)));b.child(root,h.root);var l=b.text(key("split_left"),"Left",Style.new().height(Dim.Px(22.0f)).text(TextRole.Body));b.child(h.first,l);var r=b.text(key("split_right"),"Right",Style.new().height(Dim.Px(22.0f)).text(TextRole.Body));b.child(h.second,r);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.has_value){self.ratio=p.value}}default=>{}}};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func opts(w:i32) : Options { var o=Options.make();o.width=w;o.height=360;o.headless=true;o.fixed_time=true;o.max_frames=3u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func tabs_checks() : bool {
    var app=TabsApp{selected:0u32,commands:0u32,last:0u32};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Right,mods(false),false,"");if(!(run_headless(&mut app,opts(640)) is Result.Ok)){return nfail("tabs-run")};if(app.selected!=1u32||app.commands!=1u32){return nfail("tabs-right")}
    var home=TabsApp{selected:2u32,commands:0u32,last:0u32};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Home,mods(false),false,"");if(!(run_headless(&mut home,opts(640)) is Result.Ok)){return nfail("tabs-home-run")};if(home.selected!=0u32){return nfail("tabs-home")}
    var end=TabsApp{selected:0u32,commands:0u32,last:0u32};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.End,mods(false),false,"");if(!(run_headless(&mut end,opts(640)) is Result.Ok)){return nfail("tabs-end-run")};if(end.selected!=2u32){return nfail("tabs-end")}
    return true
}
func sidebar_checks() : bool {
    var app=SidebarApp{collapsed:false,commands:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Down,mods(false),false,"");if(!(run_headless(&mut app,opts(640)) is Result.Ok)){return nfail("sidebar-run")};if(!app.last_focus.equals_key(k_side_item(1u32))){return nfail("sidebar-arrow")}
    var enter=SidebarApp{collapsed:false,commands:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,mods(false),false,"");if(!(run_headless(&mut enter,opts(640)) is Result.Ok)){return nfail("sidebar-enter-run")};if(enter.commands!=1u32){return nfail("sidebar-command")}
    var b=ui_internal::new_view_builder(256u32,320.0f,300.0f);var root=ui_internal::view_root(&b);var items=side_items();var secs=vector<SidebarSection>();secs.push(SidebarSection.make("Main",items.as_span()));var h=sidebar(&mut b,k_side(),SidebarProps.make(true,secs.as_span(),CommandId.make(620u32)));b.child(root,h.root);if(ui_internal::view_diagnostic_count(&b)!=0u32){return nfail("sidebar-collapse")}
    return true
}
func split_checks() : bool {
    var b=ui_internal::new_view_builder(64u32,640.0f,360.0f);var root=ui_internal::view_root(&b);var h=split_pane(&mut b,k_split(),SplitPaneProps.make(SplitAxis.Horizontal,0.5f,CommandId.make(630u32)));b.child(root,h.root);if(!ui_internal::view_focusable(&b,h.divider)){return nfail("split-focusable")};if(!ui_internal::view_has_command(&b,h.divider)){return nfail("split-command")};var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),640.0f,360.0f);var ls=ui_internal::new_layout_state(64u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light());var dr=ui_internal::layout_rect_for_key(&ls,k_divider());var Some(drr)=dr else return nfail("split-divider-rect");if(drr.w<=0.0f||drr.h<=0.0f){return nfail("split-divider-size")}
    if(split_ratio_at(100.0f,0.0f,400.0f,0.2f,0.8f)!=0.25f){return nfail("split-drag")}
    if(split_clamp(0.1f,0.2f,0.8f)!=0.2f){return nfail("split-min")}
    return true
}
func shell_checks() : bool {
    var b=ui_internal::new_view_builder(256u32,640.0f,360.0f);var root=ui_internal::view_root(&b);var h=shell(&mut b,k_shell(),ShellProps.make("App",false,true));b.child(root,h.root);var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),640.0f,360.0f);var ls=ui_internal::new_layout_state(256u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light());var nr=ui_internal::layout_rect_for_key(&ls,key_of("shell_nav",k_shell().id()));var Some(nv)=nr else return nfail("shell-nav");if(nv.w>60.0f){return nfail("shell-collapse")}
    var b2=ui_internal::new_view_builder(256u32,1024.0f,360.0f);var r2=ui_internal::view_root(&b2);var h2=shell(&mut b2,k_shell(),ShellProps.make("App",false,true));b2.child(r2,h2.root);var lc2=ui_internal::new_layout_context(ui_internal::empty_text_context(),1024.0f,360.0f);var ls2=ui_internal::new_layout_state(256u32);var _2=ui_internal::layout_run(&mut ls2,&b2,&lc2,&Theme.light());var nr2=ui_internal::layout_rect_for_key(&ls2,key_of("shell_nav",k_shell().id()));var Some(nv2)=nr2 else return nfail("shell-nav2");if(nv2.w<200.0f){return nfail("shell-expand")}
    return true
}
func misc_checks() : bool {
    var b=ui_internal::new_view_builder(512u32,640.0f,400.0f);var root=ui_internal::view_root(&b)
    var cols=vector<GridTrack>();cols.push(GridTrack.Fr(1.0f));cols.push(GridTrack.Fr(1.0f));var rows=vector<GridTrack>();rows.push(GridTrack.Auto());var g=layout_grid(&mut b,key("grid"),GridProps.make(cols.as_span(),rows.as_span()));b.child(root,g);var w=layout_wrap(&mut b,key("wrap"),WrapProps.make());b.child(root,w)
    var crumbs=vector<Crumb>();var i:u32=0u32;while(i<6u32){var s=string();s.append_uinteger((i+1u32) as ubigint);crumbs.push(Crumb.make(s.to_view(),CommandId.make(700u32+i)));i=i+1u32};var bc=breadcrumb(&mut b,key("crumb"),BreadcrumbProps.make(crumbs.as_span(),3u32));b.child(root,bc);if(!ui_internal::view_dump(&b).contains("…")){return nfail("breadcrumb-truncate")}
    var pg=pagination(&mut b,key("page"),PaginationProps.make(10u32,20u32,CommandId.make(800u32)));b.child(root,pg);var pv=ui_internal::view_child_at(&b,pg,0u32);var Some(pvn)=pv else return nfail("page-prev-node");if(!ui_internal::view_has_command(&b,pvn)){return nfail("page-prev")}
    var ti=vector<ToolbarItem>();ti.push(ToolbarItem.make("Save",CommandId.make(900u32)));var tb=toolbar(&mut b,key("toolbar"),ToolbarProps.make(ti.as_span()));b.child(root,tb)
    var si=vector<StatusItem>();si.push(StatusItem.make("Ready"));var sb=status_bar(&mut b,key("status"),StatusBarProps.make(si.as_span()));b.child(root,sb)
    var ni=vector<NavItem>();ni.push(NavItem.make("Home",CommandId.make(910u32),true));var nb=navbar(&mut b,key("navbar"),NavbarProps.make("App",ni.as_span()));b.child(root,nb)
    if(ui_internal::view_diagnostic_count(&b)!=0u32){return nfail("misc-diag")}
    return true
}
public func run() : bool {
    if(!tabs_checks()){return false}
    if(!sidebar_checks()){return false}
    if(!split_checks()){return false}
    if(!shell_checks()){return false}
    if(!misc_checks()){return false}
    return true
}
}

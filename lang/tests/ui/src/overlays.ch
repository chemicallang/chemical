// P4.5 menus, popovers, tooltips and command palette tests.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace overlay_tests {
func key_has_transform(b:&ViewBuilder,k:Key) : bool {
    switch(ui_internal::view_node_for_key(b,k)){Some(n)=>{return ui_internal::view_has_transform(b,n)}None()=>{}}
    return false
}
func ofail(name : *char) : bool { unsafe { printf("overlays FAIL %s\n", name) }; return false }
func same(a:string_view,b:string_view) : bool { if(a.size()!=b.size()){return false};var i:size_t=0u;while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u};return true }
func k_anchor() : Key { return key_of("anchor",1u64) }
func k_menu() : Key { return key_of("menu",2u64) }
func k_menu_item(i:u32) : Key { return key_of("menu_item",(k_menu().id()<<8u64)|(i as u64)) }
func k_pop() : Key { return key_of("pop",3u64) }
func k_pop_button() : Key { return key_of("pop_button",4u64) }
func k_palette() : Key { return key_of("palette",5u64) }
func k_palette_search() : Key { return key_of("palette_search",k_palette().id()) }
func k_palette_item(i:u32) : Key { return key_of("palette_item",(k_palette().id()<<8u64)|(i as u64)) }
func mods(ctrl:bool) : Modifiers { return Modifiers{shift:false,ctrl:ctrl,alt:false,meta:false,caps:false} }
func menu_items() : vector<MenuEntry> {
    var v=vector<MenuEntry>()
    v.push(MenuEntry.Item(MenuItemProps.make("New file",CommandId.make(100u32),"Ctrl+N",0u32,false,false,false,"")))
    v.push(MenuEntry.Item(MenuItemProps.make("Open",CommandId.make(101u32),"Ctrl+O",0u32,false,false,false,"")))
    v.push(MenuEntry.Separator())
    v.push(MenuEntry.Item(MenuItemProps.make("Delete",CommandId.make(102u32),"Del",0u32,false,true,true,"")))
    return v
}
@direct_init public struct MenuApp { var open:bool; var selected:u32; var commands:u32; var closes:u32; var last_focus:Key }
impl Application for MenuApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { if(self.open){ctx.focus(k_menu_item(0u32))}else{ctx.focus(k_anchor())};return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var a=button(b,k_anchor(),ButtonProps.make("Open menu",CommandId.make(90u32),ButtonVariant.Secondary));b.child(root,a);var items=menu_items();var ov=menu(b,k_menu(),MenuProps.make(a,self.open,items.as_span(),CommandId.make(91u32),self.selected));if(ov.is_valid()){b.child(root,ov)};return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Focus){self.last_focus=ev.key}
        if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.id.raw()>=100u32){self.selected=p.id.raw()-100u32}}default=>{}}}
        if(ev.kind==EventKind.KeyDown && ev.key_code==KeyCode.Escape){self.open=false;self.closes=self.closes+1u32;ctx.focus(k_anchor())}
        if(ev.kind==EventKind.Press && self.open){var in_menu=false;var i:u32=0u32;while(i<3u32){if(ev.key.equals_key(k_menu_item(i))){in_menu=true};i=i+1u32};if(!in_menu){self.open=false;self.closes=self.closes+1u32;ctx.focus(k_anchor())}}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init public struct PopoverApp { var open:bool; var closes:u32; var last_focus:Key }
impl Application for PopoverApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { if(self.open){ctx.focus(k_pop_button());self.last_focus=k_pop_button()}else{ctx.focus(k_anchor())};return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var a=button(b,k_anchor(),ButtonProps.make("Anchor",CommandId.make(120u32),ButtonVariant.Secondary));b.child(root,a);var ov=popover(b,k_pop(),PopoverProps.make(a,self.open,CommandId.make(121u32),OverlayPlacement.BottomStart,6.0f,240.0f,true));if(ov.is_valid()){b.child(root,ov);var p=button(b,k_pop_button(),ButtonProps.make("Inside",CommandId.make(122u32),ButtonVariant.Primary));b.child(ov,p)};return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Focus){self.last_focus=ev.key};if(ev.kind==EventKind.KeyDown && ev.key_code==KeyCode.Escape){self.open=false;self.closes=self.closes+1u32;ctx.focus(k_anchor())};if(ev.kind==EventKind.Press && self.open && !ev.key.equals_key(k_pop_button())){self.open=false;self.closes=self.closes+1u32;ctx.focus(k_anchor())};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init public struct PaletteApp { var open:bool; var query:string; var selected:u32; var commands:u32; var closes:u32; var last_focus:Key }
impl Application for PaletteApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { var r=ctx.begin_edit(text_input_edit_key(k_palette_search()),self.query.to_view(),false,false,64u32);if(r is Result.Err){return r};ctx.focus(k_palette_search());return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var v=vector<PaletteCommand>();v.push(PaletteCommand.make("Open file",CommandId.make(300u32),"File","Ctrl+O"));v.push(PaletteCommand.make("Open settings",CommandId.make(301u32),"Settings","Ctrl+,"));v.push(PaletteCommand.make("Close window",CommandId.make(302u32),"Window","Alt+F4"));var ov=command_palette(b,k_palette(),CommandPaletteProps.make(self.open,self.query.to_view(),v.as_span(),zeroed<NodeId>(),self.selected));if(ov.is_valid()){b.child(root,ov)};return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Focus){self.last_focus=ev.key}
        if(ev.kind==EventKind.TextInput||ev.kind==EventKind.KeyDown){var st=ctx.text_state(text_input_edit_key(k_palette_search()));if(st is Option.Some){var Some(v)=st else return Result.Ok<Unit,UiError>(Unit{});self.query=string(v.text)}}
        if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.id.raw()>=300u32){self.selected=p.id.raw()-300u32}}default=>{}}}
        if(ev.kind==EventKind.KeyDown && ev.key_code==KeyCode.Escape){self.open=false;self.closes=self.closes+1u32}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func opts() : Options { var o=Options.make();o.width=420;o.height=320;o.headless=true;o.fixed_time=true;o.max_frames=3u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func run_a(app:&mut MenuApp) : bool { return run_headless(app,opts()) is Result.Ok }
func run_p(app:&mut PopoverApp) : bool { return run_headless(app,opts()) is Result.Ok }
func run_pal(app:&mut PaletteApp) : bool { return run_headless(app,opts()) is Result.Ok }
func menu_checks() : bool {
    var app=MenuApp{open:true,selected:0u32,commands:0u32,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Down,mods(false),false,"");if(!run_a(&mut app)){return ofail("menu-run")};if(!app.last_focus.equals_key(k_menu_item(1u32))){return ofail("menu-arrow")}
    var sel=MenuApp{open:true,selected:0u32,commands:0u32,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,mods(false),false,"");if(!run_a(&mut sel)){return ofail("menu-enter-run")};if(sel.commands!=1u32||sel.selected!=0u32){return ofail("menu-enter")}
    var esc=MenuApp{open:true,selected:0u32,commands:0u32,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Escape,mods(false),false,"");if(!run_a(&mut esc)){return ofail("menu-esc-run")};if(esc.closes!=1u32||esc.open){return ofail("menu-escape")}
    var tab=MenuApp{open:true,selected:0u32,commands:0u32,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Tab,mods(false),false,"");if(!run_a(&mut tab)){return ofail("menu-tab-run")};if(!tab.last_focus.equals_key(k_menu_item(1u32))){return ofail("menu-trap")}
    var clk=MenuApp{open:true,selected:0u32,commands:0u32,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_pointer(EventKind.Press,5.0f,5.0f,1u8,mods(false));if(!run_a(&mut clk)){return ofail("menu-click-run")};if(clk.closes!=1u32||clk.open){return ofail("menu-click-outside")}
    return true
}
func popover_checks() : bool {
    var app=PopoverApp{open:true,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Tab,mods(false),false,"");if(!run_p(&mut app)){return ofail("pop-tab-run")};if(!app.last_focus.equals_key(k_pop_button())){return ofail("pop-trap")}
    var esc=PopoverApp{open:true,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Escape,mods(false),false,"");if(!run_p(&mut esc)){return ofail("pop-esc-run")};if(esc.closes!=1u32||esc.open){return ofail("pop-escape")}
    var clk=PopoverApp{open:true,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_pointer(EventKind.Press,5.0f,5.0f,1u8,mods(false));if(!run_p(&mut clk)){return ofail("pop-click-run")};if(clk.closes!=1u32||clk.open){return ofail("pop-click-outside")}
    return true
}
func palette_checks() : bool {
    if(!palette_matches("Open file","file")){return ofail("palette-match")};if(palette_matches("Open file","zzz")){return ofail("palette-filter")}
    var app=PaletteApp{open:true,query:string("file"),selected:0u32,commands:0u32,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Tab,mods(false),false,"");if(!run_pal(&mut app)){return ofail("palette-tab-run")};if(!app.last_focus.equals_key(k_palette_item(0u32))){return ofail("palette-tab-search")}
    var cmd=PaletteApp{open:true,query:string("file"),selected:0u32,commands:0u32,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Tab,mods(false),false,"");headless_input_key(EventKind.KeyDown,KeyCode.Enter,mods(false),false,"");if(!run_pal(&mut cmd)){return ofail("palette-cmd-run")};if(cmd.commands!=1u32||cmd.selected!=0u32){return ofail("palette-command")}
    var esc=PaletteApp{open:true,query:string("file"),selected:0u32,commands:0u32,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Escape,mods(false),false,"");if(!run_pal(&mut esc)){return ofail("palette-esc-run")};if(esc.closes!=1u32||esc.open){return ofail("palette-escape")}
    return true
}
func builder_checks() : bool {
    var b=ui_internal::new_view_builder(256u32,420.0f,320.0f);var root=ui_internal::view_root(&b);var items=menu_items();var a=button(&mut b,k_anchor(),ButtonProps.make("A",CommandId.make(1u32)));b.child(root,a);var ov=menu(&mut b,k_menu(),MenuProps.make(a,true,items.as_span(),CommandId.make(2u32),0u32));b.child(root,ov);var first=ui_internal::view_child_at(&b,ov,0u32);var Some(f)=first else return ofail("menu-first");var sem=ui_internal::view_semantics(&b,f);var Some(s)=sem else return ofail("menu-sem");if(s.role!=Role.MenuItem){return ofail("menu-role")}
    if(!tooltip_delay_elapsed(500.0,0.0,500u32)){return ofail("tooltip-delay")};if(tooltip_delay_elapsed(499.0,0.0,500u32)){return ofail("tooltip-early")}
    var first_item=k_menu_item(0u32);var fl=ui_internal::view_node_for_key(&b,key_of("mi_label",first_item.id()));if(fl is Option.None){return ofail("menu-label-node")};var Some(fln)=fl else return false
    if(ui_internal::view_has_transform(&b,fln)){return ofail("menu-label-unexpected-lift")}
    var pv=vector<PaletteCommand>();var pk=key_of("palette",5u64);var empty=command_palette(&mut b,pk,CommandPaletteProps.make(true,"zzz",pv.as_span(),zeroed<NodeId>(),0u32));b.child(root,empty);if(!ui_internal::view_dump(&b).contains("No commands")){return ofail("palette-empty")}
    var psk=key_of("palette_search",pk.id());var psn=ui_internal::view_node_for_key(&b,psk);var Some(psnode)=psn else return ofail("palette-search-node")
    var psv=ui_internal::view_semantics(&b,psnode);var Some(psem)=psv else return ofail("palette-search-sem")
    if(psem.role!=Role.TextField||!same(psem.label,"Search commands")){return ofail("palette-search-a11y")}
    var pvk=text_input_edit_key(psk);if(key_has_transform(&b,pvk)){return ofail("palette-search-unexpected-lift")}
    var pe=ui_internal::view_node_for_key(&b,key_of("palette_empty",pk.id()));if(pe is Option.None){return ofail("palette-empty-node")};var Some(pen)=pe else return false;if(ui_internal::view_has_transform(&b,pen)){return ofail("palette-empty-unexpected-lift")}
    return true
}
func placement_checks() : bool {
    var b=ui_internal::new_view_builder(64u32,400.0f,300.0f);var root=ui_internal::view_root(&b);var a=b.row(key("anchor"),Style.new().width(Dim.Px(40.0f)).height(Dim.Px(20.0f)).position(Position.Absolute(Dim.Px(250.0f),Dim.Auto(),Dim.Auto(),Dim.Px(350.0f))));b.child(root,a);var ov=b.overlay(key("pop"),OverlayLayer.Popover,Option.Some<NodeId>(a));b.style(ov,Style.new().width(Dim.Px(100.0f)).height(Dim.Px(50.0f)));b.overlay_options(ov,OverlayPlacement.BottomStart,4.0f,true,true,false);b.child(root,ov)
    var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),400.0f,300.0f);var ls=ui_internal::new_layout_state(64u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light());var r=ui_internal::layout_rect_for_key(&ls,key("pop"));var Some(rr)=r else return ofail("placement-missing")
    if(rr.x+rr.w>400.0f||rr.y+rr.h>300.0f){return ofail("placement-clamp")};if(rr.y>=250.0f){return ofail("placement-flip")}
    return true
}
public func run() : bool { if(!menu_checks()){return false};if(!popover_checks()){return false};if(!palette_checks()){return false};if(!builder_checks()){return false};if(!placement_checks()){return false}
    return true
}
}

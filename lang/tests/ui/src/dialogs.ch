// P4.6 dialog, sheet, scrim and toast tests.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace dialog_tests {
func dfail(name : *char) : bool { unsafe { printf("dialogs FAIL %s\n", name) }; return false }
func k_anchor() : Key { return key_of("d_anchor",1u64) }
func k_dialog() : Key { return key_of("dialog",2u64) }
func k_dialog_action(i:u32) : Key { return key_of("dialog_action",(k_dialog().id()<<8u64)|(i as u64)) }
func k_sheet() : Key { return key_of("sheet",3u64) }
func k_sheet_action(i:u32) : Key { return key_of("sheet_action",(k_sheet().id()<<8u64)|(i as u64)) }
func k_toasts() : Key { return key_of("toasts",4u64) }
func k_toast(i:u32) : Key { return key_of("toast",(k_toasts().id()<<8u64)|(i as u64)) }
func k_toast_close(i:u32) : Key { return key_of("toast_close",k_toast(i).id()) }
func mods(ctrl:bool) : Modifiers { return Modifiers{shift:false,ctrl:ctrl,alt:false,meta:false,caps:false} }
func dialog_actions() : vector<DialogAction> { var v=vector<DialogAction>();v.push(DialogAction.make("Cancel",CommandId.make(200u32),ButtonVariant.Ghost));v.push(DialogAction.make("Delete",CommandId.make(201u32),ButtonVariant.Danger));return v }
@direct_init public struct DialogApp { var open:bool; var danger:bool; var veto:bool; var commands:u32; var closes:u32; var last_focus:Key; var restored:bool }
impl Application for DialogApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { if(self.open){ctx.focus(k_dialog_action(0u32))}else{ctx.focus(k_anchor())};return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var a=button(b,k_anchor(),ButtonProps.make("Open",CommandId.make(199u32)));b.child(root,a);var acts=dialog_actions();var h=confirm_dialog(b,k_dialog(),DialogProps.make(self.open,"Delete item","This action cannot be undone.",acts.as_span(),CommandId.make(202u32),420.0f,160.0f,self.danger,true,true));if(h.root.is_valid()){b.child(root,h.root);var bt=b.text(key_of("dialog_body_text",k_dialog().id()),"Body content",Style.new().height(Dim.Px(22.0f)).text(TextRole.Body));b.child(h.body,bt)};return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Focus){self.last_focus=ev.key}
        if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.id.raw()==202u32||p.id.raw()==201u32||p.id.raw()==200u32){if(!self.veto){self.open=false;self.closes=self.closes+1u32;ctx.focus(k_anchor());self.restored=true}}}default=>{}}}
        if(ev.kind==EventKind.KeyDown && ev.key_code==KeyCode.Escape){if(self.veto){self.closes=self.closes+1u32}else{self.open=false;self.closes=self.closes+1u32;ctx.focus(k_anchor());self.restored=true}}
        if(ev.kind==EventKind.Press && self.open && !ev.key.equals_key(k_dialog_action(0u32)) && !ev.key.equals_key(k_dialog_action(1u32))){self.open=false;self.closes=self.closes+1u32;ctx.focus(k_anchor());self.restored=true}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init public struct SheetApp { var open:bool; var side:SheetSide; var closes:u32; var last_focus:Key }
impl Application for SheetApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { if(self.open){ctx.focus(k_sheet_action(0u32))}else{ctx.focus(k_anchor())};return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var a=button(b,k_anchor(),ButtonProps.make("Open",CommandId.make(220u32)));b.child(root,a);var acts=dialog_actions();var h=sheet(b,k_sheet(),SheetProps.make(self.open,self.side,240.0f,"Filters","Choose filters",acts.as_span(),CommandId.make(221u32)));if(h.root.is_valid()){b.child(root,h.root);var bt=b.text(key_of("sheet_body_text",k_sheet().id()),"Sheet body",Style.new().height(Dim.Px(22.0f)).text(TextRole.Body));b.child(h.body,bt)};return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Focus){self.last_focus=ev.key};if(ev.kind==EventKind.KeyDown && ev.key_code==KeyCode.Escape){self.open=false;self.closes=self.closes+1u32;ctx.focus(k_anchor())};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init public struct ToastApp { var commands:u32; var last_focus:Key }
impl Application for ToastApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { ctx.focus(k_toast_close(0u32));return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var v=vector<ToastData>();v.push(ToastData.make("Saved","All changes saved",ToastTone.Success,"Undo",CommandId.make(240u32),CommandId.make(241u32),5000u32));v.push(ToastData.make("Delete failed","Try again",ToastTone.Danger,"Retry",CommandId.make(242u32),CommandId.make(243u32),0u32));v.push(ToastData.make("Info","Third",ToastTone.Info,"",CommandId.make(0u32),CommandId.make(0u32),1000u32));var ov=toast_host(b,k_toasts(),ToastHostProps.make(v.as_span(),3u32));if(ov.is_valid()){b.child(root,ov)};return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Focus){self.last_focus=ev.key};if(ev.kind==EventKind.Command){self.commands=self.commands+1u32};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func opts() : Options { var o=Options.make();o.width=520;o.height=420;o.headless=true;o.fixed_time=true;o.max_frames=3u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func run_d(app:&mut DialogApp) : bool { return run_headless(app,opts()) is Result.Ok }
func run_s(app:&mut SheetApp) : bool { return run_headless(app,opts()) is Result.Ok }
func run_t(app:&mut ToastApp) : bool { return run_headless(app,opts()) is Result.Ok }
func dialog_checks() : bool {
    var app=DialogApp{open:true,danger:true,veto:false,commands:0u32,closes:0u32,last_focus:zeroed<Key>(),restored:false};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Tab,mods(false),false,"");if(!run_d(&mut app)){return dfail("dialog-run")};if(!app.last_focus.equals_key(k_dialog_action(1u32))){return dfail("dialog-tab")}
    var act=DialogApp{open:true,danger:false,veto:false,commands:0u32,closes:0u32,last_focus:zeroed<Key>(),restored:false};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,mods(false),false,"");if(!run_d(&mut act)){return dfail("dialog-action-run")};if(act.commands!=1u32||act.closes!=1u32||act.open){return dfail("dialog-action")}
    var esc=DialogApp{open:true,danger:false,veto:false,commands:0u32,closes:0u32,last_focus:zeroed<Key>(),restored:false};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Escape,mods(false),false,"");if(!run_d(&mut esc)){return dfail("dialog-esc-run")};if(esc.closes!=1u32||esc.open||!esc.restored){return dfail("dialog-escape")}
    var veto=DialogApp{open:true,danger:false,veto:true,commands:0u32,closes:0u32,last_focus:zeroed<Key>(),restored:false};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Escape,mods(false),false,"");if(!run_d(&mut veto)){return dfail("dialog-veto-run")};if(!veto.open||veto.closes!=1u32){return dfail("dialog-veto")}
    var out=DialogApp{open:true,danger:false,veto:false,commands:0u32,closes:0u32,last_focus:zeroed<Key>(),restored:false};headless_input_reset();headless_input_pointer(EventKind.Press,5.0f,5.0f,1u8,mods(false));if(!run_d(&mut out)){return dfail("dialog-out-run")};if(out.open||out.closes!=1u32){return dfail("dialog-outside")}
    return true
}
func sheet_checks() : bool {
    var app=SheetApp{open:true,side:SheetSide.Bottom,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Tab,mods(false),false,"");if(!run_s(&mut app)){return dfail("sheet-run")};if(!app.last_focus.equals_key(k_sheet_action(1u32))){return dfail("sheet-trap")}
    var esc=SheetApp{open:true,side:SheetSide.Right,closes:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Escape,mods(false),false,"");if(!run_s(&mut esc)){return dfail("sheet-esc-run")};if(esc.closes!=1u32||esc.open){return dfail("sheet-escape")}
    return true
}
func toast_checks() : bool {
    if(!toast_expired(6000.0,0.0,5000u32,false)){return dfail("toast-expire")};if(toast_expired(6000.0,0.0,5000u32,true)){return dfail("toast-pause")}
    var app=ToastApp{commands:0u32,last_focus:zeroed<Key>()};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Space,mods(false),false,"");if(!run_t(&mut app)){return dfail("toast-run")};if(app.commands!=1u32){return dfail("toast-close")}
    return true
}
func builder_checks() : bool {
    var b=ui_internal::new_view_builder(256u32,520.0f,420.0f);var root=ui_internal::view_root(&b);var acts=dialog_actions();var h=confirm_dialog(&mut b,k_dialog(),DialogProps.make(true,"Delete","Cannot undo",acts.as_span(),CommandId.make(202u32),420.0f,120.0f,true,true,true));b.child(root,h.root);var sem=ui_internal::view_semantics(&b,h.panel);var Some(s)=sem else return dfail("dialog-sem");if(s.role!=Role.AlertDialog||!s.states.modal){return dfail("dialog-role")}
    var info_key=key_of("dialog_info",3u64);var hi=confirm_dialog(&mut b,info_key,DialogProps.make(true,"Details","",acts.as_span(),CommandId.make(203u32),420.0f,0.0f,false,true,true));b.child(root,hi.root);var isem=ui_internal::view_semantics(&b,hi.panel);var Some(isv)=isem else return dfail("dialog-info-sem");if(isv.role!=Role.Dialog){return dfail("dialog-info-role")}
    if(hi.body.is_valid()){return dfail("dialog-empty-body-node")}
    if(!(ui_internal::view_node_for_key(&b,key_of("dialog_body",info_key.id())) is Option.None)){return dfail("dialog-empty-body-present")}
    var v=vector<ToastData>();v.push(ToastData.make("A","",ToastTone.Success,"",CommandId.make(0u32),CommandId.make(0u32),1000u32));v.push(ToastData.make("B","",ToastTone.Danger,"",CommandId.make(0u32),CommandId.make(0u32),1000u32));v.push(ToastData.make("C","",ToastTone.Info,"",CommandId.make(0u32),CommandId.make(0u32),1000u32));v.push(ToastData.make("D","",ToastTone.Warning,"",CommandId.make(0u32),CommandId.make(0u32),1000u32));var ov=toast_host(&mut b,k_toasts(),ToastHostProps.make(v.as_span(),3u32));b.child(root,ov);if(ui_internal::view_child_count(&b,ov)!=3u32){return dfail("toast-limit")}
    var sc=scrim(&mut b,key_of("scrim",9u64),true);b.child(root,sc);if(!ui_internal::view_node_kind(&b,sc).is_some()){return dfail("scrim")}
    return true
}
func placement_checks() : bool {
    var b=ui_internal::new_view_builder(64u32,520.0f,420.0f);var root=ui_internal::view_root(&b);var acts=vector<DialogAction>();var h=sheet(&mut b,k_sheet(),SheetProps.make(true,SheetSide.Right,240.0f,"S","",acts.as_span(),CommandId.make(0u32)));b.child(root,h.root);var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),520.0f,420.0f);var ls=ui_internal::new_layout_state(64u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light());var r=ui_internal::layout_rect_for_key(&ls,key_of("sheet_panel",k_sheet().id()));var Some(rr)=r else return dfail("sheet-placement-missing");if(rr.x!=280.0f||rr.w!=240.0f){unsafe{printf("sheet panel x=%.1f y=%.1f w=%.1f h=%.1f\n",rr.x,rr.y,rr.w,rr.h)};return dfail("sheet-placement")}
    return true
}
public func run() : bool {
    if(!dialog_checks()){return false}
    if(!sheet_checks()){return false}
    if(!toast_checks()){return false}
    if(!builder_checks()){return false}
    if(!placement_checks()){return false}
    return true
}
}

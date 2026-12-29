// P7.3 Chat app view and application entry. Public first-party components only.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace ui_chat {

func channel_test_id(c:u8) : string_view {
    if(c==0u8){return "chat_channel_general"};if(c==1u8){return "chat_channel_design"};if(c==2u8){return "chat_channel_release"};if(c==3u8){return "chat_channel_random"}
    if(c==4u8){return "chat_dm_maya"};if(c==5u8){return "chat_dm_lin"};return "chat_dm_ops"
}
func input_props(label:string_view,value:string_view,placeholder:string_view,hint:string_view,error:string_view,submit:CommandId,change:CommandId,clear:CommandId,test_id:string_view) : TextInputProps {
    return TextInputProps.make(label,value,submit,change,clear,placeholder,hint,error,"","",0u32,false,false,false,false,false,false,error.size()>0u,test_id)
}
func panel(b:&mut ViewBuilder,key:Key,title:string_view,subtitle:string_view) : NodeId {
    var c=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.LG).gap(Space.MD).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG))
    if(title.size()>0u){var tstyle=Style.new().text(TextRole.H3).foreground(ColorToken.OnSurface);if(b.frame_data.text_scale>1.25f){tstyle=tstyle.width(Dim.Fill()).wrap(WrapMode.Wrap)};var t=b.text(key_of("panel_title",key.id()),title,tstyle);b.child(c,t)}
    if(subtitle.size()>0u){var sstyle=Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap);var pts=b.frame_data.text_scale;if(pts<=0.0f){pts=1.0f};if(pts>1.25f){sstyle=sstyle.height(Dim.Px(22.0f*pts*2.0f))};var st=b.text(key_of("panel_sub",key.id()),subtitle,sstyle);b.child(c,st)}
    return c
}
func nav_width(bp:Breakpoint,viewport_w:float,ts:float) : float { var navw=220.0f;if(bp==Breakpoint.Sm){navw=168.0f}else if(bp==Breakpoint.Md){navw=196.0f}else if(bp==Breakpoint.Xl){navw=240.0f};if(ts>1.25f){navw=navw*ts;var cap=viewport_w*0.42f;if(navw>cap){navw=cap}};return navw }
func content_width(bp:Breakpoint,viewport_w:float,ts:float) : float { var navw=nav_width(bp,viewport_w,ts);var pad=16.0f;if(bp==Breakpoint.Sm){pad=12.0f};var w=viewport_w-navw-pad*2.0f;if(w<220.0f){w=220.0f};return w }
func (app:&ChatApp) header_view(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var stack=bp==Breakpoint.Sm || bp==Breakpoint.Md || app.text_scale>1.25f
    var head=b.column(key("chat_head"),Style.new().width(Dim.Fill()).gap(Space.SM))
    var tr=b.row(key("chat_title_row"),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Start).gap(Space.MD))
    var tc_style=Style.new().width(Dim.Fill()).gap(Space.XXS);var tc=b.column(key("chat_title_col"),tc_style);var title=channel_title(app.channel);var h=b.text(key("chat_title"),title,Style.new().height(Dim.Px(40.0f*app.text_scale)).text(TextRole.H2).foreground(ColorToken.OnSurface));b.child(tc,h);var sub=string();sub.append_view(channel_kind(app.channel));sub.append_view(" · ");sub.append_uinteger(channel_count(app.channel) as ubigint);sub.append_view(" members · local demo");var sub_h=22.0f*app.text_scale;if(app.text_scale>1.25f){sub_h=sub_h*2.0f};var st=b.text(key("chat_sub"),sub.to_view(),Style.new().width(Dim.Fill()).height(Dim.Px(sub_h)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(tc,st)
    var badge_node=badge(b,key("chat_live_badge"),BadgeProps.make("Local demo",BadgeTone.Neutral));if(stack){b.child(tc,badge_node);b.child(tr,tc)}else{b.child(tr,tc);b.child(tr,badge_node)};b.child(head,tr)
    var controls=b.row(key("chat_controls"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center));if(stack){controls=b.column(key("chat_controls"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Start))}
    var search_label : string_view = string_view("Search messages");var search_ph : string_view = string_view("");if(app.text_scale>1.25f){search_label=string_view("");search_ph=string_view("Search messages")}
    var search=search_field(b,sk_search(),input_props(search_label,app.search_query.to_view(),search_ph,"","",CommandId.make(0u32),CommandId.make(CMD_SEARCH_CHANGE),CommandId.make(CMD_SEARCH_CLEAR),"chat_search"));b.child(controls,search)
    var btnrow=b.row(key("chat_head_buttons"),Style.new().gap(Space.SM).align_items(Align.Center));var pal=button(b,key_of("chat_palette_button",10u64),ButtonProps.make("Commands",CommandId.make(CMD_PALETTE),ButtonVariant.Secondary,ControlSize.Sm));b.child(btnrow,pal)
    var thread_label=string_view("Threads");if(app.thread_open){thread_label=string_view("Close thread")};var tb=button(b,key_of("chat_thread_button",11u64),ButtonProps.make(thread_label,CommandId.make(CMD_TAB_THREAD),ButtonVariant.Secondary,ControlSize.Sm));b.child(btnrow,tb);b.child(controls,btnrow);b.child(head,controls)
    if(app.status_message.size()>0u){var msg=b.text(key("chat_status"),app.status_message.to_view(),Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(head,msg)}
    b.child(parent,head)
}
func (app:&ChatApp) tabs_row(b:&mut ViewBuilder,parent:NodeId) {
    var items=vector<TabItem>();items.push(TabItem.make("Channel",CommandId.make(CMD_TAB_CHANNEL),"",false,"chat_tab_channel"));items.push(TabItem.make("Threads",CommandId.make(CMD_TAB_THREAD),"",false,"chat_tab_thread"));var sel=0u32;if(app.thread_open){sel=1u32};var t=tabs(b,key("chat_tabs"),TabsProps.make(sel,items.as_span(),"chat_tabs"));if(t.is_valid()){b.child(parent,t);if(app.text_scale>1.25f){var tg=b.row(key("chat_tabs_gap"),Style.new().width(Dim.Fill()).height(Dim.Px(12.0f*app.text_scale)));b.child(parent,tg)}}
}
func (app:&ChatApp) chat_pane(b:&mut ViewBuilder,parent:NodeId,key:Key,pane_w:float) : NodeId {
    var pane=b.column(key,Style.new().width(Dim.Px(pane_w)).height(Dim.Fill()).gap(Space.SM).align_items(Align.Stretch))
    var src=MessageSource{app:app,width:pane_w};var vp=app.viewport_for(b.frame_data.viewport.size.height,b.frame_data.viewport.size.width);var overscan=0u32;var row_h=app.row_height()
    var list:NodeId
    if(b.frame_data.scale>1.0f){list=b.column(key_of("messages",key.id()),Style.new().width(Dim.Px(pane_w)).height(Dim.Px(vp)).align_items(Align.Stretch).clip(true).overflow(Overflow.Clip));var vis=visible_fixed(app.order.size() as u32,row_h,app.chat_offset,vp,0u32);var ri:u32=vis[0];while(ri<=vis[1] && ri<app.order.size() as u32){var rw=src.item(b,ri as size_t);b.child(list,rw);ri=ri+1u32}}
    else {list=virtual_list_view(b,key_of("messages",key.id()),&src,VirtualListProps.make(row_h,vp,app.chat_offset,app.selected_message,overscan,false,"chat_messages"));b.style(list,Style.new().width(Dim.Px(pane_w)).align_items(Align.Stretch).clip(true).overflow(Overflow.Clip))};b.child(pane,list)
    var label : string
    if(app.text_scale>1.25f){label=string("Message")}else{label=string("Message ");label.append_view(channel_title(app.channel))}
    var comp=panel(b,key_of("composer_panel",key.id()),label.to_view(),"Ctrl+Enter sends · local demo")
    var cts=app.text_scale;if(cts<=0.0f){cts=1.0f};var cl=b.text(key_of("composer_label",key.id()),"Message",Style.new().height(Dim.Px(22.0f*cts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(comp,cl)
    var cp=input_props("",app.composer.to_view(),"","","",CommandId.make(CMD_SEND),CommandId.make(CMD_COMPOSER_CHANGE),CommandId.make(0u32),"chat_composer")
    var ta=text_area(b,sk_composer(),cp,3u32);var fld=ui_internal::view_child_at(b,ta,0u32);if(fld is Option.Some){var Some(fn)=fld else return pane;b.semantics(fn,kit_sem(Role.MultilineTextField,"Message"))};b.child(comp,ta)
    var crow=b.row(key_of("composer_actions",key.id()),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center).justify(Justify.End));var send=button(b,key_of("composer_send",key.id()),ButtonProps.make("Send",CommandId.make(CMD_SEND),ButtonVariant.Primary,ControlSize.Md));b.child(crow,send);b.child(comp,crow)
    if(app.typing){var ty=b.row(key_of("typing_row",key.id()),Style.new().gap(Space.XS).align_items(Align.Center));var sp=spinner(b,key_of("typing_spinner",key.id()),SpinnerProps.make(16.0f,"Maya is typing",FeedbackTone.Info,true));b.child(ty,sp);var tt=b.text(key_of("typing_text",key.id()),"Maya is typing…",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(ty,tt);b.child(comp,ty)}
    if(app.last_sent.size()>0u){var lsx=string("You: ");lsx.append_view(app.last_sent.to_view());var ls=b.text(key_of("last_sent",key.id()),lsx.to_view(),Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(comp,ls)}
    b.child(pane,comp);b.child(parent,pane);return list
}
func (app:&ChatApp) thread_pane(b:&mut ViewBuilder,parent:NodeId,key:Key) {
    var c=panel(b,key,"Thread","Selected message and local demo replies.")
    var msgid=app.thread_message;var body=message_body(msgid,app.channel);var author=author_name(msgid);var line=string();var autv=author;var tmv=message_time(msgid);line.append_view(&autv);line.append_view(" · ");var tmv2=tmv.to_view();line.append_view(&tmv2);var meta=b.text(key_of("thread_meta",key.id()),line.to_view(),Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(c,meta)
    var bv=body.to_view();var bt_style=Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap);if(app.text_scale>1.25f){var bts=app.text_scale;if(bts<=0.0f){bts=1.0f};bt_style=bt_style.height(Dim.Px(24.0f*bts*3.0f))};var bt=b.text(key_of("thread_body",key.id()),bv,bt_style);b.child(c,bt)
    var rb=b.row(key_of("thread_replies",key.id()),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center));var reply=button(b,key_of("thread_close",key.id()),ButtonProps.make("Close thread",CommandId.make(CMD_TAB_CHANNEL),ButtonVariant.Ghost,ControlSize.Sm));b.child(rb,reply);b.child(c,rb)
    var replies=vector<string_view>();replies.push("Maya: I will take the checklist.");replies.push("Lin: The compact table looks good.");replies.push("Noah: Re-running the TCC smoke now.")
    var i:size_t=0u;while(i<replies.size()){var rstyle=Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap);if(app.text_scale>1.25f){var rts=app.text_scale;if(rts<=0.0f){rts=1.0f};rstyle=rstyle.height(Dim.Px(24.0f*rts*2.0f))};var rt=b.text(key_of("thread_reply",(key.id()<<8u64)|(i as u64)),replies.at(i),rstyle);b.child(c,rt);i=i+1u}
    var files=panel(b,key_of("files_panel",(key.id()<<8u64)|1u64),"Shared files","Local demo attachments.")
    var f0=b.text(key_of("file_0",key.id()),"release-notes.txt · 12 KB",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(files,f0)
    var f1=b.text(key_of("file_1",key.id()),"latency-snapshot.png · 84 KB",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(files,f1)
    b.child(c,files);b.child(parent,c)
}
func (app:&ChatApp) state_view(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var pw=content_width(bp,b.frame_data.viewport.size.width,app.text_scale);var c=panel(b,key("chat_state_panel"),"Workspace status","");b.style(c,Style.new().width(Dim.Px(pw)))
    if(app.data_state==STATE_LOADING){var sp=spinner(b,key("chat_spinner"),SpinnerProps.make(28.0f,"Loading chat",FeedbackTone.Info,true));b.child(c,sp);var msg=b.text(key("chat_loading_text"),"Loading local demo conversation…",Style.new().text(TextRole.BodyStrong).foreground(ColorToken.OnSurface));b.child(c,msg);var sk=b.row(key("chat_skeleton"),Style.new().width(Dim.Fill()).gap(Space.SM));var s1=skeleton(b,key("chat_sk1"),SkeletonProps.make(180.0f,64.0f,Radius.MD,"",false));b.child(sk,s1);var s2=skeleton(b,key("chat_sk2"),SkeletonProps.make(180.0f,64.0f,Radius.MD,"",false));b.child(sk,s2);b.child(c,sk)}
    else if(app.data_state==STATE_EMPTY || (app.data_state==STATE_READY && app.order.size()==0u)){var e=empty_state(b,key("chat_empty"),EmptyStateProps.make("No messages here yet",CommandId.make(0u32),"Start a local demo conversation.","○","","chat_empty"));b.child(c,e);var er=b.row(key("chat_empty_action_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var ab=button(b,key("chat_empty_action"),ButtonProps.make("Refresh workspace",CommandId.make(CMD_REFRESH),ButtonVariant.Primary,ControlSize.Md));b.child(er,ab);b.child(c,er)}
    else {var e=error_state(b,key("chat_error"),ErrorStateProps.make("Workspace unavailable",CommandId.make(CMD_REFRESH),"The local demo workspace returned an error. No network request was made.","","Retry","chat_error"));b.child(c,e)}
    b.child(parent,c)
}
impl Application for ChatApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> {
        self.apply_theme(ctx)
        if(self.start_focus==1u8){ctx.focus(sk_composer());var _=ctx.begin_edit(text_input_edit_key(sk_composer()),self.composer.to_view(),false,false,0u32)}
        else if(self.start_focus==2u8){ctx.focus(sk_search());var _=ctx.begin_edit(text_input_edit_key(sk_search()),self.search_query.to_view(),false,false,0u32)}
        else if(self.start_focus==3u8){self.open_palette(ctx)}
        else if(self.start_focus==4u8){ctx.focus(key_of("chat_row",0u64))}
        else if(self.start_focus==5u8){self.context_open=true}
        else if(self.start_focus==6u8){self.thread_open=true;self.thread_message=self.current_message()}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Focus){if(ev.key.equals_key(sk_search())){var _=ctx.begin_edit(text_input_edit_key(sk_search()),self.search_query.to_view(),false,false,0u32)}else if(ev.key.equals_key(sk_composer())){var _=ctx.begin_edit(text_input_edit_key(sk_composer()),self.composer.to_view(),false,false,0u32)}else if(ev.key.equals_key(sk_palette_search())){var _=ctx.begin_edit(text_input_edit_key(sk_palette_search()),self.palette_query.to_view(),false,false,0u32)}}
        if(ev.kind==EventKind.TextInput || ev.kind==EventKind.KeyDown){self.sync_fields(ctx)}
        if(ev.kind==EventKind.KeyDown){
            if(ev.modifiers.ctrl && ev.key_code==KeyCode.K){self.open_palette(ctx)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.Equal){self.step_text_scale(1i32,ctx)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.Minus){self.step_text_scale(-1i32,ctx)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.Enter){self.send(ctx)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.F){ctx.focus(sk_search());var _=ctx.begin_edit(text_input_edit_key(sk_search()),self.search_query.to_view(),false,false,0u32)}
            else if(ev.key_code==KeyCode.Escape){self.context_open=false;self.palette_open=false}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit1){self.dispatch_command(CMD_CHANNEL_BASE)}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit2){self.dispatch_command(CMD_CHANNEL_BASE+1u32)}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit3){self.dispatch_command(CMD_CHANNEL_BASE+2u32)}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit4){self.dispatch_command(CMD_CHANNEL_BASE+3u32)}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit5){self.dispatch_command(CMD_CHANNEL_BASE+4u32)}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.T){self.thread_open=!self.thread_open;if(self.thread_open){self.thread_message=self.current_message()}}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.M){self.context_open=true}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.R){self.dispatch_command(CMD_REACT)}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.D){if(self.theme_mode==ThemeMode.Dark){self.theme_mode=ThemeMode.Light}else{self.theme_mode=ThemeMode.Dark};self.apply_theme(ctx)}
            else if(!ctx.is_focused(sk_composer()) && !ctx.is_focused(sk_search())){
                if(ev.key_code==KeyCode.Down){self.move_selection(1i32,ctx.frame_info().viewport.size.height)}
                else if(ev.key_code==KeyCode.Up){self.move_selection(-1i32,ctx.frame_info().viewport.size.height)}
                else if(ev.key_code==KeyCode.PageDown){self.move_selection(8i32,ctx.frame_info().viewport.size.height)}
                else if(ev.key_code==KeyCode.PageUp){self.move_selection(-8i32,ctx.frame_info().viewport.size.height)}
            }
        }
        if(ev.kind==EventKind.Command){switch(ev.payload){Command(p)=>{self.handle_command(p.id.raw(),ctx)}default=>{}}}
        if(ev.kind==EventKind.Scroll){self.scroll_by(ev.scroll_dy,self.viewport_for(ctx.frame_info().viewport.size.height,ctx.frame_info().viewport.size.width))}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var bp=frame.viewport.breakpoint
        var body=b.row(key("chat_body"),Style.new().width(Dim.Fill()).height(Dim.Fill()));b.child(root,body)
        var nav=vector<SidebarItem>();var i:u8=0u8
        while(i<4u8){nav.push(SidebarItem.make(channel_title(i),CommandId.make(CMD_CHANNEL_BASE+i as u32),i==self.channel,false,0u32,channel_unread(i),channel_test_id(i)));i=i+1u8}
        var dms=vector<SidebarItem>();var j:u8=4u8;while(j<7u8){dms.push(SidebarItem.make(channel_title(j),CommandId.make(CMD_CHANNEL_BASE+j as u32),j==self.channel,false,0u32,channel_unread(j),channel_test_id(j)));j=j+1u8}
        var secs=vector<SidebarSection>();secs.push(SidebarSection.make("Channels",nav.as_span()));secs.push(SidebarSection.make("Direct messages",dms.as_span()))
        var navw=nav_width(bp,frame.viewport.size.width,self.text_scale)
        var sb=sidebar(b,key_of("chat_sidebar",8u64),SidebarProps.make(self.sidebar_collapsed,secs.as_span(),CommandId.make(CMD_TOGGLE_SIDEBAR),navw,"chat_sidebar","Orbit"));b.child(body,sb.root)
        var pad=Space.LG;if(bp==Breakpoint.Sm){pad=Space.MD};var ts=self.text_scale;if(ts<=0.0f){ts=1.0f}
        var main:NodeId;var surface:NodeId
        // P6.6b: HiDPI/device scale also needs the scroll path so controls and
        // the composer stay reachable by keyboard at a small logical viewport.
        if(ts>1.25f || frame.scale>1.0f){
            main=b.scroll(key("chat_main_scroll"),Style.new().width(Dim.Fill()).height(Dim.Fill()),Axis.Vertical)
            var surface_w=frame.viewport.size.width-navw;if(surface_w<220.0f){surface_w=220.0f};surface=b.column(key("chat_main"),Style.new().width(Dim.Px(surface_w)).padding_all(pad).gap(Space.SM));b.child(main,surface);b.child(body,main)
        } else {
            main=b.column(key("chat_main"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(pad).gap(Space.SM));surface=main;b.child(body,main)
        }
        self.header_view(b,surface,bp);self.tabs_row(b,surface)
        var content:NodeId
        if(self.data_state==STATE_READY && self.order.size()>0u){
            if(self.thread_open){var axis=SplitAxis.Horizontal;if(bp==Breakpoint.Sm || bp==Breakpoint.Md){axis=SplitAxis.Vertical};var split=split_pane(b,key("chat_split"),SplitPaneProps.make(axis,0.62f,CommandId.make(CMD_SPLIT),0.35f,0.8f,0.05f,"chat_split"));var left=split.first;var right=split.second;var pw=content_width(bp,frame.viewport.size.width,self.text_scale);var sw=pw*0.62f;var chat_w=sw;if(axis==SplitAxis.Horizontal){b.style(left,Style.new().width(Dim.Px(sw)))}else{chat_w=pw;b.style(left,Style.new().height(Dim.Px(frame.viewport.size.height*0.62f)))}var anchor=self.chat_pane(b,left,key_of("chat_main_pane",1u64),chat_w);self.thread_pane(b,right,key_of("chat_thread_pane",2u64));b.child(surface,split.root);content=anchor}
            else {var anchor=self.chat_pane(b,surface,key_of("chat_full_pane",3u64),content_width(bp,frame.viewport.size.width,self.text_scale));content=anchor}
        } else {self.state_view(b,surface,bp);content=surface}
        if(self.context_open){var items=vector<MenuEntry>();items.push(MenuEntry.Item(MenuItemProps.make("Add reaction +1",CommandId.make(CMD_REACT),"",0u32,false,false,false,"chat_menu_react")));items.push(MenuEntry.Item(MenuItemProps.make("Reply in thread",CommandId.make(CMD_REPLY),"",0u32,false,false,false,"chat_menu_reply")));items.push(MenuEntry.Item(MenuItemProps.make("Mark unread",CommandId.make(CMD_MARK_UNREAD),"",0u32,false,false,false,"chat_menu_unread")));items.push(MenuEntry.Item(MenuItemProps.make("Copy text",CommandId.make(CMD_COPY),"",0u32,false,false,false,"chat_menu_copy")));items.push(MenuEntry.Separator());items.push(MenuEntry.Item(MenuItemProps.make("Leave channel (demo)",CommandId.make(CMD_LEAVE),"",0u32,false,false,true,"chat_menu_leave")));var mn=menu(b,key("chat_context"),MenuProps.make(content,true,items.as_span(),CommandId.make(CMD_CLOSE_MENU),0u32,220.0f,OverlayPlacement.BottomStart,"chat_context"));if(mn.is_valid()){b.child(root,mn)}}
        if(self.confirm_open){var acts=vector<DialogAction>();acts.push(DialogAction.make("Cancel",CommandId.make(CMD_CANCEL_LEAVE),ButtonVariant.Ghost));acts.push(DialogAction.make("Leave channel",CommandId.make(CMD_CONFIRM_LEAVE),ButtonVariant.Danger));var dlg=confirm_dialog(b,key("chat_leave_dialog"),DialogProps.make(true,"Leave channel?","This local demo only clears your draft. Nothing is sent to a server.",acts.as_span(),CommandId.make(CMD_CANCEL_LEAVE),420.0f,54.0f,true,true,true,"chat_leave_dialog"));var warn=b.text(key_of("chat_leave_warning",key("chat_leave_dialog").id()),"The channel history remains available.",Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(dlg.body,warn);b.child(root,dlg.root)}
        if(self.toast_open){var toasts=vector<ToastData>();toasts.push(ToastData.make(self.toast_text.to_view(),"Local demo only.",ToastTone.Success,"",CommandId.make(0u32),CommandId.make(CMD_TOAST_CLOSE),8000u32,frame.now_ms,false,"chat_toast"));var th=toast_host(b,key("chat_toast_host"),ToastHostProps.make(toasts.as_span(),3u32,OverlayPlacement.TopEnd,"chat_toast_host"));if(th.is_valid()){b.child(root,th)}}
        if(self.palette_open){var pcs=vector<PaletteCommand>();pcs.push(PaletteCommand.make("General",CommandId.make(CMD_CHANNEL_BASE),"Conversations","Alt+1"));pcs.push(PaletteCommand.make("Design",CommandId.make(CMD_CHANNEL_BASE+1u32),"Conversations"));pcs.push(PaletteCommand.make("Release",CommandId.make(CMD_CHANNEL_BASE+2u32),"Conversations"));pcs.push(PaletteCommand.make("Maya Chen",CommandId.make(CMD_CHANNEL_BASE+4u32),"Direct messages"));pcs.push(PaletteCommand.make("Refresh workspace",CommandId.make(CMD_REFRESH),"Actions","Ctrl+R"));pcs.push(PaletteCommand.make("Send message",CommandId.make(CMD_SEND),"Actions","Ctrl+Enter"));pcs.push(PaletteCommand.make("Toggle thread",CommandId.make(CMD_TAB_THREAD),"View","Ctrl+Shift+T"));pcs.push(PaletteCommand.make("Add reaction +1",CommandId.make(CMD_REACT),"Message actions"));pcs.push(PaletteCommand.make("Leave channel (demo)",CommandId.make(CMD_LEAVE),"Actions"));pcs.push(PaletteCommand.make("Show loading",CommandId.make(CMD_STATE+1u32),"Demo state"));pcs.push(PaletteCommand.make("Show empty",CommandId.make(CMD_STATE+2u32),"Demo state"));pcs.push(PaletteCommand.make("Show error",CommandId.make(CMD_STATE+3u32),"Demo state"));var pal=command_palette(b,sk_palette(),CommandPaletteProps.make(true,self.palette_query.to_view(),pcs.as_span(),root,0u32,420.0f,OverlayPlacement.Center,"chat_palette"));if(pal.is_valid()){b.child(root,pal)}}
        return Result.Ok<NodeId,UiError>(root)
    }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}

} // namespace ui_chat

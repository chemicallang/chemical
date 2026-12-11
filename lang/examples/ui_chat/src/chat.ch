// P7.3 Chat example. Public first-party components only; local demo data.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace ui_chat {

const STATE_READY : u8 = 0u8
const STATE_LOADING : u8 = 1u8
const STATE_EMPTY : u8 = 2u8
const STATE_ERROR : u8 = 3u8
const MESSAGE_TOTAL : u32 = 10000u32
const MESSAGE_ROW_H : float = 76.0f

const CMD_CHANNEL_BASE : u32 = 100u32
const CMD_TAB_CHANNEL : u32 = 200u32
const CMD_TAB_THREAD : u32 = 201u32
const CMD_SEARCH : u32 = 210u32
const CMD_SEARCH_CHANGE : u32 = 211u32
const CMD_SEARCH_CLEAR : u32 = 212u32
const CMD_SEND : u32 = 220u32
const CMD_COMPOSER_CHANGE : u32 = 221u32
const CMD_REFRESH : u32 = 222u32
const CMD_PALETTE : u32 = 223u32
const CMD_CLOSE_MENU : u32 = 224u32
const CMD_CONTEXT : u32 = 225u32
const CMD_REACT : u32 = 226u32
const CMD_REPLY : u32 = 227u32
const CMD_MARK_UNREAD : u32 = 228u32
const CMD_COPY : u32 = 229u32
const CMD_TOAST_CLOSE : u32 = 230u32
const CMD_SPLIT : u32 = 231u32
const CMD_LEAVE : u32 = 232u32
const CMD_CANCEL_LEAVE : u32 = 233u32
const CMD_CONFIRM_LEAVE : u32 = 234u32
const CMD_THEME : u32 = 300u32
const CMD_DENSITY : u32 = 310u32
const CMD_SCALE : u32 = 320u32
const CMD_STATE : u32 = 330u32
const CMD_TOGGLE_SIDEBAR : u32 = 340u32
const CMD_MESSAGE_BASE : u32 = 5000u32

func sk_search() : Key { return key_of("chat_search",5u64) }
func sk_composer() : Key { return key_of("chat_composer",6u64) }
func sk_palette() : Key { return key_of("chat_palette",7u64) }
func sk_palette_search() : Key { return key_of("palette_search",sk_palette().id()) }
func sk_thread() : Key { return key_of("chat_thread",8u64) }
func k_messages() : Key { return key_of("chat_messages",9u64) }

func channel_title(c:u8) : string_view {
    if(c==0u8){return "# general"};if(c==1u8){return "# design"};if(c==2u8){return "# release"};if(c==3u8){return "# random"};if(c==4u8){return "Maya Chen"};if(c==5u8){return "Lin Park"};return "Ops"
}
func channel_short(c:u8) : string_view {
    if(c==0u8){return "general"};if(c==1u8){return "design"};if(c==2u8){return "release"};if(c==3u8){return "random"};if(c==4u8){return "Maya Chen"};if(c==5u8){return "Lin Park"};return "Ops"
}
func channel_kind(c:u8) : string_view { if(c<4u8){return "Channel"};return "Direct message" }
func channel_unread(c:u8) : string_view { if(c==0u8){return "3"};if(c==2u8){return "1"};if(c==4u8){return "2"};return "" }
func channel_count(c:u8) : u32 { if(c==0u8){return 12u32};if(c==1u8){return 8u32};if(c==2u8){return 15u32};if(c==3u8){return 6u32};return 2u32 }

func author_name(id:u32) : string_view {
    var m=id%6u32;if(m==0u32){return "Maya Chen"};if(m==1u32){return "Lin Park"};if(m==2u32){return "Noah Rivera"};if(m==3u32){return "Priya Shah"};if(m==4u32){return "Jon Bell"};return "You"
}
func author_initials(id:u32) : string_view {
    var m=id%6u32;if(m==0u32){return "MC"};if(m==1u32){return "LP"};if(m==2u32){return "NR"};if(m==3u32){return "PS"};if(m==4u32){return "JB"};return "ME"
}
func message_body(id:u32,c:u8) : string {
    var s=string();var m=id%9u32
    if(m==0u32){s.append_view("The release checklist is ready for a final pass.")}
    else if(m==1u32){s.append_view("I moved the deployment window to 14:30 UTC.")}
    else if(m==2u32){s.append_view("Can someone review the latency chart before the sync?")}
    else if(m==3u32){s.append_view("The new empty state looks much cleaner in compact mode.")}
    else if(m==4u32){s.append_view("I left a note on the thread about the API boundary.")}
    else if(m==5u32){s.append_view("Tested the TCC build and the composer on this machine.")}
    else if(m==6u32){s.append_view("Let us keep the placeholder copy short and local.")}
    else if(m==7u32){s.append_view("The 10k message stream is virtualized and stays responsive.")}
    else{s.append_view("Thanks — this is ready for review.")}
    return s
}
func message_time(id:u32) : string {
    var s=string();var minutes=(id*3u32)%1440u32;var h=minutes/60u32;var m=minutes%60u32
    if(h<10u32){s.append('0')};s.append_uinteger(h as ubigint);s.append(':');if(m<10u32){s.append('0')};s.append_uinteger(m as ubigint);return s
}
func message_is_self(id:u32) : bool { return id%6u32==5u32 }
func message_matches(id:u32,q:string_view) : bool {
    if(q.size()==0u){return true}
    var a=author_name(id);if(a.contains(&q)){return true}
    var b=message_body(id,0u8);if(b.to_view().contains(&q)){return true}
    return false
}

@direct_init
public struct ChatApp {
    var channel : u8
    var data_state : u8
    var theme_mode : ThemeMode
    var density : Density
    var text_scale : float
    var reduced : bool
    var sidebar_collapsed : bool
    var search_query : string
    var order : vector<u32>
    var chat_offset : float
    var selected_message : u32
    var thread_open : bool
    var thread_message : u32
    var reaction_message : u32
    var has_reaction : bool
    var context_open : bool
    var confirm_open : bool
    var palette_open : bool
    var palette_query : string
    var composer : string
    var last_sent : string
    var send_count : u32
    var typing : bool
    var toast_open : bool
    var toast_text : string
    var status_message : string
    var start_focus : u8
    var command_count : u32
    var last_command : u32

    @make func make() : ChatApp {
        var order=vector<u32>();order.reserve(MESSAGE_TOTAL);var i:u32=0u32;while(i<MESSAGE_TOTAL){order.push(i);i=i+1u32}
        return ChatApp{channel:0u8,data_state:STATE_READY,theme_mode:ThemeMode.Light,density:Density.Comfortable,text_scale:1.0f,reduced:false,sidebar_collapsed:false,
            search_query:string(),order:order,chat_offset:0.0f,selected_message:0u32,thread_open:false,thread_message:0u32,reaction_message:0u32,has_reaction:false,
            context_open:false,confirm_open:false,palette_open:false,palette_query:string(),composer:string(),last_sent:string(),send_count:0u32,typing:false,
            toast_open:false,toast_text:string(),status_message:string(),start_focus:0u8,command_count:0u32,last_command:0u32}
    }
    public func theme_index(&self) : u32 { if(self.theme_mode==ThemeMode.Dark){return 1u32};if(self.theme_mode==ThemeMode.HighContrast){return 2u32};return 0u32 }
    public func scale_index(&self) : u32 { if(self.text_scale>=1.75f){return 2u32};if(self.text_scale>=1.1f){return 1u32};return 0u32 }
    public func step_text_scale(&mut self,direction:i32,ctx:&mut UiCtx) {
        if(direction>0i32){if(self.text_scale<1.1f){self.text_scale=1.25f}else{self.text_scale=2.0f}}
        else{if(self.text_scale>1.75f){self.text_scale=1.25f}else{self.text_scale=1.0f}}
        self.apply_theme(ctx)
    }
    public func make_theme(&self) : Theme { var t=Theme.light();if(self.theme_mode==ThemeMode.Dark){t=Theme.dark()}else if(self.theme_mode==ThemeMode.HighContrast){t=Theme.high_contrast()};t.set_density(self.density);t.set_text_scale(self.text_scale);return t }
    public func apply_theme(&self,ctx:&mut UiCtx) { var t=self.make_theme();ctx.set_theme_mode(self.theme_mode);ctx.set_theme(t);ctx.set_text_scale(self.text_scale) }
    public func row_height(&self) : float { var ts=self.text_scale;if(ts<=0.0f){ts=1.0f};return MESSAGE_ROW_H*ts }
    public func viewport_height(&self,frame_h:float) : float { var ts=self.text_scale;if(ts<=0.0f){ts=1.0f};var rh=MESSAGE_ROW_H*ts;var avail=frame_h-470.0f*ts;var n:u32=(avail/rh) as u32;if(n<2u32){n=2u32};if(n>5u32){n=5u32};return (n as float)*rh-1.0f }
    public func viewport_for(&self,frame_h:float,frame_w:float) : float { var h=frame_h;if(frame_w<700.0f){h=h-240.0f};return self.viewport_height(h) }
    public func type_char(&mut self,ch:char) { self.composer.append(ch) }
    public func scroll_by(&mut self,dy:float,vp:float) { var max=(self.order.size() as float)*self.row_height()-vp;if(max<0.0f){max=0.0f};self.chat_offset=self.chat_offset-dy;if(self.chat_offset<0.0f){self.chat_offset=0.0f};if(self.chat_offset>max){self.chat_offset=max} }
    public func rebuild_order(&mut self) { self.order.clear();self.order.reserve(MESSAGE_TOTAL);var q=self.search_query.to_view();var i:u32=0u32;while(i<MESSAGE_TOTAL){if(message_matches(i,q)){self.order.push(i)};i=i+1u32};if(self.order.size()==0u){self.selected_message=0u32;self.chat_offset=0.0f}else{if(self.selected_message>=self.order.size() as u32){self.selected_message=(self.order.size() as u32)-1u32};self.chat_offset=table_ensure_visible(self.selected_message,self.chat_offset,self.row_height(),self.viewport_height(900.0f))} }
    public func move_selection(&mut self,delta:i32,frame_h:float) { if(self.order.size()==0u){return};var p=self.selected_message as i64+delta as i64;if(p<0i64){p=0i64};var n=(self.order.size() as i64)-1i64;if(p>n){p=n};self.selected_message=p as u32;self.chat_offset=table_ensure_visible(self.selected_message,self.chat_offset,self.row_height(),self.viewport_height(frame_h)) }
    public func current_message(&self) : u32 { if(self.order.size()==0u){return 0u32};var p=self.selected_message;if(p>=self.order.size() as u32){p=(self.order.size() as u32)-1u32};return self.order.at(p as size_t) }
    public func open_palette(&mut self,ctx:&mut UiCtx) { self.palette_open=true;self.palette_query=string();ctx.focus(sk_palette_search());var _=ctx.begin_edit(text_input_edit_key(sk_palette_search()),self.palette_query.to_view(),false,false,0u32) }
    public func send(&mut self,ctx:&mut UiCtx) { if(self.composer.size()==0u){self.status_message=string("Write a message first.");return};self.last_sent=self.composer.copy();self.send_count=self.send_count+1u32;self.status_message=string("Message sent locally.");self.toast_open=true;self.toast_text=string("Message sent to ");self.toast_text.append_view(channel_title(self.channel));self.composer=string();var _=ctx.set_text(text_input_edit_key(sk_composer()),"");ctx.focus(sk_composer()) }
    public func dispatch_command(&mut self,id:u32) {
        self.command_count=self.command_count+1u32;self.last_command=id
        if(id>=CMD_CHANNEL_BASE && id<CMD_CHANNEL_BASE+7u32){self.channel=(id-CMD_CHANNEL_BASE) as u8;self.chat_offset=0.0f;self.selected_message=0u32;self.status_message=string("Conversation changed.")}
        else if(id==CMD_TAB_CHANNEL){self.thread_open=false}
        else if(id==CMD_TAB_THREAD){if(self.thread_open){self.thread_open=false}else{self.thread_open=true;self.thread_message=self.current_message()}}
        else if(id==CMD_SEARCH){self.palette_open=true}
        else if(id==CMD_SEARCH_CLEAR){self.search_query=string();self.rebuild_order()}
        else if(id==CMD_REFRESH){self.data_state=STATE_READY;self.rebuild_order();self.status_message=string("Demo workspace refreshed.")}
        else if(id==CMD_PALETTE){self.palette_open=true;self.palette_query=string()}
        else if(id==CMD_CLOSE_MENU){self.context_open=false}
        else if(id==CMD_CONTEXT){self.context_open=true;self.status_message=string("Message actions opened.")}
        else if(id==CMD_REACT){self.reaction_message=self.current_message();self.has_reaction=true;self.context_open=false;self.toast_open=true;self.toast_text=string("Reaction +1 added.")}
        else if(id==CMD_REPLY){self.thread_open=true;self.thread_message=self.current_message();self.context_open=false;self.status_message=string("Thread opened.")}
        else if(id==CMD_MARK_UNREAD){self.context_open=false;self.status_message=string("Marked unread in this demo.")}
        else if(id==CMD_COPY){self.context_open=false;self.status_message=string("Message text copied locally.")}
        else if(id==CMD_TOAST_CLOSE){self.toast_open=false}
        else if(id==CMD_SPLIT){}
        else if(id==CMD_LEAVE){self.confirm_open=true;self.context_open=false}
        else if(id==CMD_CANCEL_LEAVE){self.confirm_open=false}
        else if(id==CMD_CONFIRM_LEAVE){self.confirm_open=false;self.composer=string();self.last_sent=string();self.status_message=string("Local draft cleared. No remote channel was changed.");self.toast_open=true;self.toast_text=string("Channel draft cleared locally.")}
        else if(id>=CMD_THEME && id<CMD_THEME+3u32){var w=id-CMD_THEME;if(w==0u32){self.theme_mode=ThemeMode.Light}else if(w==1u32){self.theme_mode=ThemeMode.Dark}else{self.theme_mode=ThemeMode.HighContrast}}
        else if(id>=CMD_DENSITY && id<CMD_DENSITY+2u32){if(id==CMD_DENSITY){self.density=Density.Comfortable}else{self.density=Density.Compact}}
        else if(id>=CMD_SCALE && id<CMD_SCALE+3u32){var w=id-CMD_SCALE;if(w==0u32){self.text_scale=1.0f}else if(w==1u32){self.text_scale=1.25f}else{self.text_scale=2.0f}}
        else if(id>=CMD_STATE && id<CMD_STATE+4u32){self.data_state=(id-CMD_STATE) as u8;if(self.data_state==STATE_EMPTY){self.status_message=string("Empty demo state.")}else if(self.data_state==STATE_ERROR){self.status_message=string("Demo source error.")}else if(self.data_state==STATE_LOADING){self.status_message=string("Loading demo workspace.")}else{self.status_message=string()}}
        else if(id==CMD_TOGGLE_SIDEBAR){self.sidebar_collapsed=!self.sidebar_collapsed}
        else if(id>=CMD_MESSAGE_BASE && id<CMD_MESSAGE_BASE+MESSAGE_TOTAL){var p=id-CMD_MESSAGE_BASE;if(p<self.order.size() as u32){self.selected_message=p;self.chat_offset=table_ensure_visible(p,self.chat_offset,self.row_height(),self.viewport_height(900.0f));self.thread_message=self.order.at(p as size_t)}}
        if(self.palette_open && id!=CMD_PALETTE && id!=CMD_SEARCH){self.palette_open=false}
    }
    public func handle_command(&mut self,id:u32,ctx:&mut UiCtx) {
        if(id==CMD_SEND){self.send(ctx);return}
        self.dispatch_command(id)
        if(id==CMD_SEARCH || id==CMD_PALETTE){self.open_palette(ctx)}
        if(id==CMD_SEARCH_CLEAR){var _=ctx.set_text(text_input_edit_key(sk_search()),"")}
        if(id>=CMD_THEME && id<CMD_THEME+3u32){self.apply_theme(ctx)}else if(id>=CMD_DENSITY && id<CMD_DENSITY+2u32){self.apply_theme(ctx)}else if(id>=CMD_SCALE && id<CMD_SCALE+3u32){self.apply_theme(ctx)}
        if(id==CMD_TOAST_CLOSE){self.toast_open=false}
    }
    public func sync_fields(&mut self,ctx:&mut UiCtx) {
        var st=ctx.text_state(text_input_edit_key(sk_search()));if(st is Option.Some){var Some(v)=st else return;var q=string(v.text);if(!q.to_view().equals(&self.search_query.to_view())){self.search_query=q;self.rebuild_order()}}
        var sc=ctx.text_state(text_input_edit_key(sk_composer()));if(sc is Option.Some){var Some(c)=sc else return;self.composer=string(c.text)}
        var sp=ctx.text_state(text_input_edit_key(sk_palette_search()));if(sp is Option.Some){var Some(p)=sp else return;self.palette_query=string(p.text)}
    }
}

public struct MessageSource { var app:&ChatApp; var width:float }
impl ItemSource for MessageSource {
    func count(&self) : size_t { return self.app.order.size() }
    func key(&self,index:size_t) : Key { return key_of("chat_row",self.app.order.at(index) as u64) }
    func extent(&self,index:size_t) : float { return self.app.row_height() }
    func item(&self,b:&mut ViewBuilder,index:size_t) : NodeId {
        var id=self.app.order.at(index);var sel=id==self.app.selected_message
        var bg=ColorToken.Transparent;if(sel){bg=ColorToken.Selection}
        var ts=self.app.text_scale;if(ts<=0.0f){ts=1.0f};var rh=self.app.row_height()
        var row=b.row(key_of("chat_row",id as u64),Style.new().width(Dim.Px(self.width-2.0f)).height(Dim.Px(rh)).padding_all(Space.XS).gap(Space.SM).background(bg).radius(Radius.SM))
        var av=b.row(key_of("chat_avatar",id as u64),Style.new().width(Dim.Px(34.0f*ts)).height(Dim.Px(34.0f*ts)).radius(Radius.Full).background(ColorToken.Secondary).align_items(Align.Center).justify(Justify.Center));var init=author_initials(id);var it=b.text(key_of("chat_initials",id as u64),init,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(av,it);b.child(row,av)
        var cb=ColorToken.SurfaceRaised;if(sel){cb=ColorToken.Selection};var col=b.column(key_of("chat_body",id as u64),Style.new().width(Dim.Fill()).padding_all(Space.XS).gap(Space.XXS).background(cb).radius(Radius.MD))
        var head=b.row(key_of("chat_head",id as u64),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center));var auth=author_name(id);var an=b.text(key_of("chat_author",id as u64),auth,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(head,an);var tm=message_time(id);var tmv=tm.to_view();var tms=string();tms.append_view(&tmv);if(self.app.has_reaction && self.app.reaction_message==id){tms.append_view(" · +1")};var tn=b.text(key_of("chat_time",id as u64),tms.to_view(),Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(head,tn);b.child(col,head)
        var body=message_body(id,self.app.channel);var bv=body.to_view();var bt=b.text(key_of("chat_text",id as u64),bv,Style.new().width(Dim.Fill()).height(Dim.Px(42.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(col,bt)
        b.child(row,col);b.focusable(row,0i32);b.command(row,CommandId.make(CMD_MESSAGE_BASE+id));b.control_meta(row,ControlMeta.make(ControlKind.Menu,0.0f,0.0f,0.0f,0.0f,true));var sem=kit_sem(Role.ListItem,auth);sem.description=bv;sem.states.selected=sel;b.semantics(row,sem)
        return row
    }
}

} // namespace ui_chat

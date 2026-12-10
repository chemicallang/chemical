// P7.1 Settings example app. Public first-party components only; no raw chrome.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace ui_settings {

const CMD_NAV_PROFILE : u32 = 101u32
const CMD_NAV_APPEARANCE : u32 = 102u32
const CMD_NAV_NOTIFICATIONS : u32 = 103u32
const CMD_NAV_SECURITY : u32 = 104u32
const CMD_SAVE : u32 = 200u32
const CMD_DISCARD : u32 = 201u32
const CMD_SEARCH : u32 = 202u32
const CMD_SEARCH_CHANGE : u32 = 203u32
const CMD_SEARCH_CLEAR : u32 = 204u32
const CMD_THEME : u32 = 300u32
const CMD_DENSITY : u32 = 310u32
const CMD_SCALE : u32 = 320u32
const CMD_REDUCED : u32 = 330u32
const CMD_ACCENT : u32 = 340u32
const CMD_NOTIFY : u32 = 400u32
const CMD_TWOFA : u32 = 410u32
const CMD_REVOKE : u32 = 420u32
const CMD_DANGER : u32 = 430u32
const CMD_CANCEL_DELETE : u32 = 431u32
const CMD_CONFIRM_DELETE : u32 = 432u32

func sk_name() : Key { return key_of("settings_name",1u64) }
func sk_email() : Key { return key_of("settings_email",2u64) }
func sk_role() : Key { return key_of("settings_role",3u64) }
func sk_timezone() : Key { return key_of("settings_timezone",4u64) }
func sk_search() : Key { return key_of("settings_search",5u64) }
func sk_palette() : Key { return key("settings_palette") }
func sk_palette_search() : Key { return key_of("palette_search",sk_palette().id()) }

func input_props(label:string_view,value:string_view,hint:string_view,error:string_view,required:bool,submit:CommandId,change:CommandId,clear:CommandId,test_id:string_view) : TextInputProps {
    return TextInputProps.make(label,value,submit,change,clear,"",hint,error,"","",0u32,false,false,false,false,false,required,error.size()>0u,test_id)
}
func settings_field(b:&mut ViewBuilder,parent:NodeId,k:Key,label:string_view,value:string_view,hint:string_view,error:string_view,required:bool,optional:bool) {
    var p=input_props(label,value,hint,error,required,CommandId.make(0u32),CommandId.make(CMD_SEARCH_CHANGE),CommandId.make(0u32),"")
    var f=form_field(b,k,FormFieldProps.make(p,optional,false,false,3u32,""))
    b.child(parent,f.root)
}
func panel(b:&mut ViewBuilder,key:Key,title:string_view,subtitle:string_view) : NodeId {
    var c=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.LG).gap(Space.MD).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG))
    if(title.size()>0u){var t=b.text(key_of("title",key.id()),title,Style.new().text(TextRole.H3).foreground(ColorToken.OnSurface));b.child(c,t)}
    if(subtitle.size()>0u){var s=b.text(key_of("subtitle",key.id()),subtitle,Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(c,s);var sg=b.row(key_of("subtitle_gap",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(6.0f)));b.child(c,sg)}
    return c
}
func accent_token(i:u8) : ColorToken {
    if(i==0u8){return ColorToken.Primary};if(i==1u8){return ColorToken.Success};if(i==2u8){return ColorToken.Warning};if(i==3u8){return ColorToken.Danger};return ColorToken.Chart4
}
func accent_name(i:u8) : string_view {
    if(i==0u8){return "Blue"};if(i==1u8){return "Teal"};if(i==2u8){return "Amber"};if(i==3u8){return "Rose"};return "Violet"
}

@direct_init
public struct SettingsApp {
    var page : u8
    var name : string
    var email : string
    var role : string
    var timezone : string
    var saved_name : string
    var saved_email : string
    var saved_role : string
    var saved_timezone : string
    var name_error : string
    var email_error : string
    var save_status : string
    var theme_mode : ThemeMode
    var density : Density
    var text_scale : float
    var reduced : bool
    var accent : u8
    var notif_product : bool
    var notif_security : bool
    var notif_digest : bool
    var notif_marketing : bool
    var twofa : bool
    var sessions_mask : u32
    var danger_open : bool
    var danger_done : bool
    var palette_open : bool
    var palette_query : string
    var search_query : string
    var sidebar_collapsed : bool
    var start_focus : u8
    var commands : u32
    var last_command : u32

    @make func make() : SettingsApp {
        return SettingsApp {
            page:0u8, name:string("Ada Lovelace"), email:string("ada@example.com"), role:string("Engineer"), timezone:string("UTC"),
            saved_name:string("Ada Lovelace"), saved_email:string("ada@example.com"), saved_role:string("Engineer"), saved_timezone:string("UTC"),
            name_error:string(), email_error:string(), save_status:string(),
            theme_mode:ThemeMode.Light, density:Density.Comfortable, text_scale:1.0f, reduced:false, accent:0u8,
            notif_product:true, notif_security:true, notif_digest:false, notif_marketing:false,
            twofa:false, sessions_mask:7u32, danger_open:false, danger_done:false,
            palette_open:false, palette_query:string(), search_query:string(), sidebar_collapsed:false,
            start_focus:0u8, commands:0u32, last_command:0u32
        }
    }
    public func is_dirty(&self) : bool {
        var a=self.name.to_view();var b=self.saved_name.to_view();if(!a.equals(&b)){return true}
        a=self.email.to_view();b=self.saved_email.to_view();if(!a.equals(&b)){return true}
        a=self.role.to_view();b=self.saved_role.to_view();if(!a.equals(&b)){return true}
        a=self.timezone.to_view();b=self.saved_timezone.to_view();if(!a.equals(&b)){return true}
        return false
    }
    public func theme_index(&self) : u32 {
        if(self.theme_mode==ThemeMode.Dark){return 1u32};if(self.theme_mode==ThemeMode.HighContrast){return 2u32};return 0u32
    }
    public func scale_index(&self) : u32 {
        if(self.text_scale>=1.75f){return 2u32};if(self.text_scale>=1.1f){return 1u32};return 0u32
    }
    public func make_theme(&self) : Theme {
        var t=Theme.light()
        if(self.theme_mode==ThemeMode.Dark){t=Theme.dark()}else if(self.theme_mode==ThemeMode.HighContrast){t=Theme.high_contrast()}
        var base=Theme.light();if(self.theme_mode==ThemeMode.Dark){base=Theme.dark()}else if(self.theme_mode==ThemeMode.HighContrast){base=Theme.high_contrast()}
        var ac=base.color(accent_token(self.accent));t.set_color(ColorToken.Primary,ac);t.set_color(ColorToken.PrimaryHover,ac);t.set_color(ColorToken.PrimaryPressed,ac);t.set_color(ColorToken.FocusRing,ac)
        var onp=Color.rgba(255u8,255u8,255u8,255u8);if(self.theme_mode!=ThemeMode.Light){onp=Color.rgba(15u8,23u8,42u8,255u8)};t.set_color(ColorToken.OnPrimary,onp)
        t.set_color(ColorToken.Danger,Color.rgba(185u8,28u8,28u8,255u8));t.set_color(ColorToken.OnDanger,Color.rgba(255u8,255u8,255u8,255u8))
        if(self.theme_mode==ThemeMode.Light){t.set_color(ColorToken.OnSurfaceFaint,Color.rgba(71u8,85u8,105u8,255u8))}else{t.set_color(ColorToken.OnSurfaceFaint,Color.rgba(148u8,163u8,184u8,255u8))}
        t.set_density(self.density);t.set_text_scale(self.text_scale);return t
    }
    public func apply_theme(&self,ctx:&mut UiCtx) {
        var t=self.make_theme()
        ctx.set_theme_mode(self.theme_mode);ctx.set_theme(t);ctx.set_text_scale(self.text_scale)
    }
    public func step_text_scale(&mut self,direction:i32,ctx:&mut UiCtx) {
        if(direction>0i32){if(self.text_scale<1.1f){self.text_scale=1.25f}else{self.text_scale=2.0f}}
        else{if(self.text_scale>1.75f){self.text_scale=1.25f}else{self.text_scale=1.0f}}
        self.apply_theme(ctx)
    }
    public func save(&mut self,ctx:&mut UiCtx) {
        var ok=true
        if(self.name.size()==0u){self.name_error=string("Name is required");ok=false}else{self.name_error=string()}
        var ev=self.email.to_view();var at=string_view("@");var dot=string_view(".")
        if(!ev.contains(&at) || !ev.contains(&dot)){self.email_error=string("Enter a valid email address");ok=false}else{self.email_error=string()}
        if(ok){self.saved_name=self.name.copy();self.saved_email=self.email.copy();self.saved_role=self.role.copy();self.saved_timezone=self.timezone.copy();self.save_status=string("Changes saved locally.")}else{self.save_status=string("Fix the highlighted fields before saving.")}
    }
    public func discard(&mut self,ctx:&mut UiCtx) {
        self.name=self.saved_name.copy();self.email=self.saved_email.copy();self.role=self.saved_role.copy();self.timezone=self.saved_timezone.copy();self.name_error=string();self.email_error=string();self.save_status=string("Changes discarded.")
        var _1=ctx.set_text(text_input_edit_key(sk_name()),self.name.to_view())
        var _2=ctx.set_text(text_input_edit_key(sk_email()),self.email.to_view())
        var _3=ctx.set_text(text_input_edit_key(sk_role()),self.role.to_view())
        var _4=ctx.set_text(text_input_edit_key(sk_timezone()),self.timezone.to_view())
    }
    public func open_palette(&mut self,ctx:&mut UiCtx) {
        self.palette_open=true;self.palette_query=self.search_query.copy()
        ctx.focus(sk_palette_search())
        var _=ctx.begin_edit(text_input_edit_key(sk_palette_search()),self.palette_query.to_view(),false,false,0u32)
    }
    public func close_palette(&mut self) { self.palette_open=false }
    func focus_edit(&self,ctx:&mut UiCtx,k:Key,value:string_view,secure:bool) {
        var _=ctx.begin_edit(text_input_edit_key(k),value,secure,false,0u32)
    }
    public func sync_fields(&mut self,ctx:&mut UiCtx) {
        var st=ctx.text_state(text_input_edit_key(sk_name()));if(st is Option.Some){var Some(v)=st else return;self.name=string(v.text)}
        var se=ctx.text_state(text_input_edit_key(sk_email()));if(se is Option.Some){var Some(v)=se else return;self.email=string(v.text)}
        var sr=ctx.text_state(text_input_edit_key(sk_role()));if(sr is Option.Some){var Some(v)=sr else return;self.role=string(v.text)}
        var sz=ctx.text_state(text_input_edit_key(sk_timezone()));if(sz is Option.Some){var Some(v)=sz else return;self.timezone=string(v.text)}
        var ss=ctx.text_state(text_input_edit_key(sk_search()));if(ss is Option.Some){var Some(v)=ss else return;self.search_query=string(v.text)}
        var sp=ctx.text_state(text_input_edit_key(sk_palette_search()));if(sp is Option.Some){var Some(v)=sp else return;self.palette_query=string(v.text)}
    }
    public func handle_command(&mut self,id:u32,ctx:&mut UiCtx) {
        self.commands=self.commands+1u32;self.last_command=id
        if(id==CMD_NAV_PROFILE){self.page=0u8}
        else if(id==CMD_NAV_APPEARANCE){self.page=1u8}
        else if(id==CMD_NAV_NOTIFICATIONS){self.page=2u8}
        else if(id==CMD_NAV_SECURITY){self.page=3u8}
        else if(id==CMD_SAVE){self.save(ctx)}
        else if(id==CMD_DISCARD){self.discard(ctx)}
        else if(id==CMD_SEARCH){self.open_palette(ctx)}
        else if(id==CMD_SEARCH_CLEAR){self.search_query=string();self.palette_query=string()}
        else if(id==CMD_THEME){}
        else if(id==CMD_DENSITY){}
        else if(id==CMD_SCALE){}
        else if(id==CMD_REDUCED){self.reduced=!self.reduced;self.save_status=string("Reduced motion preference updated.")}
        else if(id==CMD_TWOFA){self.twofa=!self.twofa;self.save_status=string("Two-factor authentication updated.")}
        else if(id==CMD_DANGER){self.danger_open=true}
        else if(id==CMD_CANCEL_DELETE){self.danger_open=false}
        else if(id==CMD_CONFIRM_DELETE){self.danger_open=false;self.danger_done=true;self.save_status=string("Deletion request staged. No remote account was modified.")}
        else if(id>=CMD_NOTIFY && id<CMD_NOTIFY+4u32){var which=id-CMD_NOTIFY;if(which==0u32){self.notif_product=!self.notif_product}else if(which==1u32){self.notif_security=!self.notif_security}else if(which==2u32){self.notif_digest=!self.notif_digest}else{self.notif_marketing=!self.notif_marketing}}
        else if(id>=CMD_REVOKE && id<CMD_REVOKE+3u32){var bit=1u32<<(id-CMD_REVOKE);self.sessions_mask=self.sessions_mask & (0xFFFFFFFFu32 ^ bit)}
        else if(id>=CMD_THEME && id<CMD_THEME+3u32){var which=id-CMD_THEME;if(which==0u32){self.theme_mode=ThemeMode.Light}else if(which==1u32){self.theme_mode=ThemeMode.Dark}else{self.theme_mode=ThemeMode.HighContrast};self.apply_theme(ctx)}
        else if(id>=CMD_DENSITY && id<CMD_DENSITY+2u32){if(id==CMD_DENSITY){self.density=Density.Comfortable}else{self.density=Density.Compact};self.apply_theme(ctx)}
        else if(id>=CMD_SCALE && id<CMD_SCALE+3u32){var which=id-CMD_SCALE;if(which==0u32){self.text_scale=1.0f}else if(which==1u32){self.text_scale=1.25f}else{self.text_scale=2.0f};self.apply_theme(ctx)}
        else if(id>=CMD_ACCENT && id<CMD_ACCENT+5u32){self.accent=(id-CMD_ACCENT) as u8;self.apply_theme(ctx)}
    }
}

impl Application for SettingsApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> {
        self.apply_theme(ctx)
        if(self.start_focus==1u8){ctx.focus(sk_name());var _=ctx.begin_edit(text_input_edit_key(sk_name()),self.name.to_view(),false,false,0u32)}
        else if(self.start_focus==2u8){ctx.focus(sk_search());var _=ctx.begin_edit(text_input_edit_key(sk_search()),self.search_query.to_view(),false,false,0u32)}
        else if(self.start_focus==3u8){ctx.focus(sk_palette_search());var _=ctx.begin_edit(text_input_edit_key(sk_palette_search()),self.palette_query.to_view(),false,false,0u32)}
        else if(self.start_focus==4u8){ctx.focus(key_of("sidebar_item",0u64))}
        else if(self.start_focus==5u8){ctx.focus(key_of("sidebar_item",2u64))}
        else if(self.start_focus==6u8){ctx.focus(key_of("sidebar_item",3u64))}
        else if(self.start_focus==8u8){ctx.focus(key_of("seg",(key_of("appearance_theme",11u64).id()<<8u64)|1u64))}
        else if(self.start_focus==9u8){ctx.focus(key_of("notif_product",21u64))}
        else if(self.start_focus==10u8){ctx.focus(key_of("security_delete",29u64))}
        else if(self.start_focus==11u8){ctx.focus(key_of("dialog_action",(key_of("settings_delete_dialog",36u64).id()<<8u64)|1u64))}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Focus){
            if(ev.key.equals_key(sk_name())){self.focus_edit(ctx,sk_name(),self.name.to_view(),false)}
            else if(ev.key.equals_key(sk_email())){self.focus_edit(ctx,sk_email(),self.email.to_view(),false)}
            else if(ev.key.equals_key(sk_role())){self.focus_edit(ctx,sk_role(),self.role.to_view(),false)}
            else if(ev.key.equals_key(sk_timezone())){self.focus_edit(ctx,sk_timezone(),self.timezone.to_view(),false)}
            else if(ev.key.equals_key(sk_search())){self.focus_edit(ctx,sk_search(),self.search_query.to_view(),false)}
            else if(ev.key.equals_key(sk_palette_search())){self.focus_edit(ctx,sk_palette_search(),self.palette_query.to_view(),false)}
        }
        if(ev.kind==EventKind.TextInput || ev.kind==EventKind.KeyDown){self.sync_fields(ctx)}
        if(ev.kind==EventKind.KeyDown){
            if(ev.modifiers.ctrl && ev.key_code==KeyCode.K){self.open_palette(ctx)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.S){self.save(ctx)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.Equal){self.step_text_scale(1i32,ctx)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.Minus){self.step_text_scale(-1i32,ctx)}
            else if(ev.key_code==KeyCode.Escape){self.danger_open=false;self.palette_open=false}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit1){self.page=0u8}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit2){self.page=1u8}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit3){self.page=2u8}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit4){self.page=3u8}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.D){if(self.theme_mode==ThemeMode.Dark){self.theme_mode=ThemeMode.Light}else{self.theme_mode=ThemeMode.Dark};self.apply_theme(ctx)}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.N){self.notif_product=!self.notif_product}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.X){self.danger_open=true}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.Delete){if(self.danger_open){self.danger_open=false;self.danger_done=true;self.save_status=string("Deletion request staged. No remote account was modified.")}}
        }
        if(ev.kind==EventKind.Command){switch(ev.payload){Command(p)=>{self.handle_command(p.id.raw(),ctx)}default=>{}}}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var body=b.row(key("settings_body"),Style.new().width(Dim.Fill()).height(Dim.Fill()));b.child(root,body)
        var nav_items=vector<SidebarItem>()
        nav_items.push(SidebarItem.make("Profile",CommandId.make(CMD_NAV_PROFILE),self.page==0u8,false,0u32,"","settings_nav_profile"))
        nav_items.push(SidebarItem.make("Appearance",CommandId.make(CMD_NAV_APPEARANCE),self.page==1u8,false,0u32,"","settings_nav_appearance"))
        nav_items.push(SidebarItem.make("Notifications",CommandId.make(CMD_NAV_NOTIFICATIONS),self.page==2u8,false,0u32,"","settings_nav_notifications"))
        nav_items.push(SidebarItem.make("Security",CommandId.make(CMD_NAV_SECURITY),self.page==3u8,false,0u32,"","settings_nav_security"))
        var secs=vector<SidebarSection>();secs.push(SidebarSection.make("",nav_items.as_span()))
        var ts0=self.text_scale;if(ts0<=0.0f){ts0=1.0f};var vw0=b.frame_data.viewport.size.width;var nav_w=220.0f*ts0;if(vw0<700.0f){nav_w=168.0f}else{var nav_cap=vw0*0.36f;if(nav_w>nav_cap){nav_w=nav_cap}};var sb=sidebar(b,key_of("settings_sidebar",8u64),SidebarProps.make(self.sidebar_collapsed,secs.as_span(),CommandId.make(0u32),nav_w,"settings_sidebar","Settings"));b.child(body,sb.root)
        var main=b.column(key("settings_main"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.LG).gap(Space.MD));b.child(body,main)
        var ts=self.text_scale;if(ts<=0.0f){ts=1.0f};var large=ts>1.25f
        var content_w0=b.frame_data.viewport.size.width-nav_w-32.0f;if(content_w0<200.0f){content_w0=200.0f}
        var head=b.column(key("settings_head"),Style.new().width(Dim.Fill()).gap(Space.SM))
        var title_col=b.column(key("settings_title_col"),Style.new().width(Dim.Fill()).max_width(content_w0).gap(Space.XXS));var h=b.text(key("settings_title"),"Settings",Style.new().height(Dim.Px(48.0f*ts)).text(TextRole.H1).foreground(ColorToken.OnSurface));b.child(title_col,h);var sub=b.text(key("settings_sub"),"Manage your profile, appearance, notifications and security.",Style.new().height(Dim.Px(22.0f*ts)).width(Dim.Fill()).max_width(content_w0).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(title_col,sub);b.child(head,title_col)
        var actions=b.row(key("settings_actions"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))
        if(large){actions=b.column(key("settings_actions"),Style.new().width(Dim.Fill()).gap(Space.XS).align_items(Align.Start))}
        var sf=search_field(b,key_of("settings_search_field",9u64),input_props("Search","","Search settings", "",false,CommandId.make(CMD_SEARCH),CommandId.make(CMD_SEARCH_CHANGE),CommandId.make(CMD_SEARCH_CLEAR),"settings_search"))
        b.child(actions,sf)
        var pb=button(b,key_of("settings_palette_button",7u64),ButtonProps.make("Search",CommandId.make(CMD_SEARCH),ButtonVariant.Secondary,ControlSize.Sm));b.child(actions,pb)
        b.child(head,actions);b.child(main,head)
        var content_w=b.frame_data.viewport.size.width-nav_w-32.0f;if(content_w<200.0f){content_w=200.0f}
        var content:NodeId
        var page:NodeId
        if(b.frame_data.scale>1.0f){
            content=b.column(key("settings_content"),Style.new().width(Dim.Fill()).height(Dim.Fill()));b.child(main,content)
            page=b.column(key("settings_page"),Style.new().width(Dim.Px(content_w)).gap(Space.MD));b.child(content,page)
        } else {
            content=b.scroll(key("settings_content"),Style.new().width(Dim.Fill()).height(Dim.Fill()),Axis.Vertical);b.child(main,content)
            page=b.column(key("settings_page"),Style.new().width(Dim.Px(content_w)).gap(Space.MD));b.child(content,page)
        }
        if(self.page==0u8){self.profile_view(b,page)}
        else if(self.page==1u8){self.appearance_view(b,page)}
        else if(self.page==2u8){self.notifications_view(b,page)}
        else{self.security_view(b,page)}
        if(self.palette_open){
            var pcs=vector<PaletteCommand>();pcs.push(PaletteCommand.make("Profile",CommandId.make(CMD_NAV_PROFILE),"Navigate","Alt+1"));pcs.push(PaletteCommand.make("Appearance",CommandId.make(CMD_NAV_APPEARANCE),"Navigate","Alt+2"));pcs.push(PaletteCommand.make("Notifications",CommandId.make(CMD_NAV_NOTIFICATIONS),"Navigate","Alt+3"));pcs.push(PaletteCommand.make("Security",CommandId.make(CMD_NAV_SECURITY),"Navigate","Alt+4"));pcs.push(PaletteCommand.make("Save changes",CommandId.make(CMD_SAVE),"Actions","Ctrl+S"));pcs.push(PaletteCommand.make("Dark theme",CommandId.make(CMD_THEME+1u32),"Appearance"));pcs.push(PaletteCommand.make("High contrast",CommandId.make(CMD_THEME+2u32),"Appearance"))
            var pal=command_palette(b,sk_palette(),CommandPaletteProps.make(true,self.palette_query.to_view(),pcs.as_span(),root,0u32,420.0f,OverlayPlacement.Center,"settings_palette"));if(pal.is_valid()){b.child(root,pal)}
        }
        if(self.danger_open){var acts=vector<DialogAction>();acts.push(DialogAction.make("Cancel",CommandId.make(CMD_CANCEL_DELETE),ButtonVariant.Ghost));acts.push(DialogAction.make("Delete account",CommandId.make(CMD_CONFIRM_DELETE),ButtonVariant.Danger));var d=confirm_dialog(b,key_of("settings_delete_dialog",36u64),DialogProps.make(true,"Delete account?","Local demo only. No remote account is modified.",acts.as_span(),CommandId.make(CMD_CANCEL_DELETE),440.0f,58.0f,true,true,true,"settings_delete_dialog"));var dw=b.text(key_of("settings_delete_warning",36u64),"This local demo cannot be undone here.",Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.Danger).wrap(WrapMode.Wrap));b.child(d.body,dw);b.child(root,d.root)}
        return Result.Ok<NodeId,UiError>(root)
    }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}

func (app:&SettingsApp) profile_view(b:&mut ViewBuilder,parent:NodeId) {
    var form_key=key_of("profile_form",30u64)
    var f=form(b,form_key,FormProps.make("Profile","Your identity and locale. Changes are saved locally in this example.",true,false,false,"profile_panel"))
    var row=b.row(key("profile_row"),Style.new().width(Dim.Fill()).gap(Space.MD))
    var left=form_section(b,key_of("profile_left",31u64),FormSectionProps.make("Identity",""));var right=form_section(b,key_of("profile_right",32u64),FormSectionProps.make("Locale",""))
    settings_field(b,left,sk_name(),"Display name",app.name.to_view(),"Visible to teammates",app.name_error.to_view(),true,false)
    settings_field(b,left,sk_email(),"Email",app.email.to_view(),"Used for notifications",app.email_error.to_view(),true,false)
    settings_field(b,right,sk_role(),"Role",app.role.to_view(),"Your primary role","",false,true)
    settings_field(b,right,sk_timezone(),"Time zone",app.timezone.to_view(),"Used for scheduling","",false,true)
    var large=app.text_scale>1.25f
    if(large){b.child(f.body,left);b.child(f.body,right)}else{b.child(row,left);b.child(row,right);b.child(f.body,row)}
    var errs=vector<FormError>()
    if(app.name_error.size()>0u){errs.push(FormError.make("Display name",app.name_error.to_view(),CommandId.make(0u32)))}
    if(app.email_error.size()>0u){errs.push(FormError.make("Email",app.email_error.to_view(),CommandId.make(0u32)))}
    var summary=form_error_summary(b,key_of("profile_errors",34u64),FormErrorSummaryProps.make(errs.as_span(),CommandId.make(0u32),"Please fix the following errors","","profile_errors"))
    if(summary.is_valid()){b.child(f.body,summary)}
    var status_row=b.row(key("profile_status_row"),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center))
    if(large){status_row=b.column(key("profile_status_row"),Style.new().width(Dim.Fill()).gap(Space.XS).align_items(Align.Start))}
    var dirty=app.is_dirty();var state_text=string();if(dirty){state_text=string("Unsaved changes")}else{state_text=string("All changes saved")};var sc=ColorToken.OnSurfaceMuted;if(dirty){sc=ColorToken.Warning};var st=b.text(key("profile_status"),state_text.to_view(),Style.new().text(TextRole.Caption).foreground(sc));b.child(status_row,st);b.child(f.body,status_row)
    var actions=form_actions(b,key_of("profile_actions",33u64),FormActionsProps.make("Save changes",CommandId.make(CMD_SAVE),CommandId.make(CMD_DISCARD),"Discard",false,false,ButtonVariant.Primary,Justify.End,"profile_actions"));b.child(f.body,actions)
    if(app.save_status.size()>0u){var color=ColorToken.Success;if(app.name_error.size()>0u || app.email_error.size()>0u){color=ColorToken.Danger};var msg=b.text(key("profile_save_status"),app.save_status.to_view(),Style.new().text(TextRole.Caption).foreground(color));b.child(f.body,msg)}
    b.child(parent,f.root)
}
func (app:&SettingsApp) appearance_view(b:&mut ViewBuilder,parent:NodeId) {
    var c=panel(b,key_of("appearance_panel",31u64),"Appearance","Theme, density, text scale and motion preferences.")
    var themes=vector<string_view>();themes.push("Light");themes.push("Dark");themes.push("High contrast")
    var trow=b.row(key("appearance_theme_row"),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center).gap(Space.MD));var tl=b.text(key("appearance_theme_label"),"Theme",Style.new().text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(trow,tl);var tg=segmented_control(b,key_of("appearance_theme",11u64),SegmentedControlProps.make(themes.as_span(),app.theme_index(),CommandId.make(CMD_THEME),false,"settings_theme"));b.child(trow,tg);b.child(c,trow)
    var dens=vector<string_view>();dens.push("Comfortable");dens.push("Compact");var dsel=0u32;if(app.density==Density.Compact){dsel=1u32};var drow=b.row(key("appearance_density_row"),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center).gap(Space.MD));var dl=b.text(key("appearance_density_label"),"Density",Style.new().text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(drow,dl);var dg=segmented_control(b,key_of("appearance_density",12u64),SegmentedControlProps.make(dens.as_span(),dsel,CommandId.make(CMD_DENSITY),false,"settings_density"));b.child(drow,dg);b.child(c,drow)
    var scales=vector<string_view>();scales.push("1x");scales.push("1.25x");scales.push("2x");var srow=b.row(key("appearance_scale_row"),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center).gap(Space.MD));var sl=b.text(key("appearance_scale_label"),"Text scale",Style.new().text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(srow,sl);var sg=segmented_control(b,key_of("appearance_scale",13u64),SegmentedControlProps.make(scales.as_span(),app.scale_index(),CommandId.make(CMD_SCALE),false,"settings_scale"));b.child(srow,sg);b.child(c,srow)
    var rrow=b.row(key("appearance_reduced_row"),Style.new().width(Dim.Fill()).align_items(Align.Center));var rs=switch_control(b,key_of("appearance_reduced",14u64),SwitchProps.make("Reduced motion",CommandId.make(CMD_REDUCED),app.reduced,false,"settings_reduced"));b.child(rrow,rs);b.child(c,rrow)
    var arow=b.row(key("appearance_accent_row"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center));var al=b.text(key("appearance_accent_label"),"Accent",Style.new().text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(arow,al)
    var i:u8=0u8;while(i<5u8){var ac=ColorToken.Transparent;if(i==app.accent){ac=ColorToken.Selection};var bw=0.0f;var bc=ColorToken.Transparent;if(i==app.accent){bw=2.0f;bc=ColorToken.FocusRing};var item=b.row(key_of("accent_choice",i as u64),Style.new().width(Dim.Px(84.0f)).height(Dim.Px(44.0f)).padding_all(Space.XS).gap(Space.XS).align_items(Align.Center).background(ac).border(Border{width:bw,color:bc}).radius(Radius.MD));var dot=b.row(key_of("accent_dot",i as u64),Style.new().width(Dim.Px(16.0f)).height(Dim.Px(16.0f)).radius(Radius.Full).background(accent_token(i)));b.child(item,dot);var lab=b.text(key_of("accent_label",i as u64),accent_name(i),Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(item,lab);b.focusable(item,0i32);b.command(item,CommandId.make(CMD_ACCENT+i as u32));var asem=control_sem(Role.Button,accent_name(i),false,false,i==app.accent);b.semantics(item,asem);b.child(arow,item);i=i+1u8}
    b.child(c,arow)
    b.child(parent,c)
}
func (app:&SettingsApp) notifications_view(b:&mut ViewBuilder,parent:NodeId) {
    var c=panel(b,key_of("notifications_panel",32u64),"Notifications","Choose which updates reach you. These preferences are local.")
    var items=b.column(key("notification_items"),Style.new().width(Dim.Fill()).gap(Space.SM))
    var n0=switch_control(b,key_of("notif_product",21u64),SwitchProps.make("Product updates",CommandId.make(CMD_NOTIFY),app.notif_product,false,"settings_notif_product"));b.child(items,n0)
    var n1=switch_control(b,key_of("notif_security",22u64),SwitchProps.make("Security alerts",CommandId.make(CMD_NOTIFY+1u32),app.notif_security,false,"settings_notif_security"));b.child(items,n1)
    var n2=switch_control(b,key_of("notif_digest",23u64),SwitchProps.make("Weekly digest",CommandId.make(CMD_NOTIFY+2u32),app.notif_digest,false,"settings_notif_digest"));b.child(items,n2)
    var n3=switch_control(b,key_of("notif_marketing",24u64),SwitchProps.make("Marketing email",CommandId.make(CMD_NOTIFY+3u32),app.notif_marketing,false,"settings_notif_marketing"));b.child(items,n3)
    b.child(c,items);b.child(parent,c)
}
func (app:&SettingsApp) security_view(b:&mut ViewBuilder,parent:NodeId) {
    var c=panel(b,key_of("security_panel",33u64),"Security","Sessions and account protection.")
    var tfa=switch_control(b,key_of("security_2fa",25u64),SwitchProps.make("Two-factor authentication",CommandId.make(CMD_TWOFA),app.twofa,false,"settings_2fa"));b.child(c,tfa)
    var sessions=panel(b,key_of("security_sessions",34u64),"Active sessions","Revoke a session to sign that device out.")
    var s0=b.row(key_of("session_desktop",26u64),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center));var s0l=b.text(key_of("session_desktop_label",40u64),"Linux desktop · Chrome · current",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(s0,s0l);var s0b=button(b,key_of("session_desktop_revoke",43u64),ButtonProps.make("Revoke",CommandId.make(CMD_REVOKE),ButtonVariant.Ghost,ControlSize.Sm,0u32,false,(app.sessions_mask&1u32)==0u32,"settings_session_0"));b.child(s0,s0b);b.child(sessions,s0)
    var s1=b.row(key_of("session_laptop",27u64),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center));var s1l=b.text(key_of("session_laptop_label",41u64),"MacBook Air · Safari",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(s1,s1l);var s1b=button(b,key_of("session_laptop_revoke",44u64),ButtonProps.make("Revoke",CommandId.make(CMD_REVOKE+1u32),ButtonVariant.Ghost,ControlSize.Sm,0u32,false,(app.sessions_mask&2u32)==0u32,"settings_session_1"));b.child(s1,s1b);b.child(sessions,s1)
    var s2=b.row(key_of("session_phone",28u64),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center));var s2l=b.text(key_of("session_phone_label",42u64),"Pixel · Android",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(s2,s2l);var s2b=button(b,key_of("session_phone_revoke",45u64),ButtonProps.make("Revoke",CommandId.make(CMD_REVOKE+2u32),ButtonVariant.Ghost,ControlSize.Sm,0u32,false,(app.sessions_mask&4u32)==0u32,"settings_session_2"));b.child(s2,s2b);b.child(sessions,s2)
    b.child(c,sessions)
    var danger=panel(b,key_of("security_danger",35u64),"Danger zone","Deleting an account is irreversible. This demo only stages the local request.")
    var db=button(b,key_of("security_delete",29u64),ButtonProps.make("Delete",CommandId.make(CMD_DANGER),ButtonVariant.Danger,ControlSize.Lg));b.child(danger,db)
    if(app.danger_done){var done=b.text(key("security_deleted"),"Deletion request staged locally. No remote account was modified.",Style.new().text(TextRole.Caption).foreground(ColorToken.Danger));b.child(danger,done)}
    b.child(c,danger);b.child(parent,c)
}

} // namespace ui_settings

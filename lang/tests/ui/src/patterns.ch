// P4.11 page patterns, generic slots, commands and deterministic gallery.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;
using ui_patterns::AuthPageHandle;
using ui_patterns::AuthPageProps;
using ui_patterns::ChatPageHandle;
using ui_patterns::ChatPageProps;
using ui_patterns::DashboardShellHandle;
using ui_patterns::DashboardShellProps;
using ui_patterns::DataTablePageHandle;
using ui_patterns::DataTablePageProps;
using ui_patterns::MasterDetailPageHandle;
using ui_patterns::MasterDetailPageProps;
using ui_patterns::PageHeaderHandle;
using ui_patterns::PageHeaderProps;
using ui_patterns::PageState;
using ui_patterns::SettingsPageHandle;
using ui_patterns::SettingsPageProps;
using ui_patterns::StatePageHandle;
using ui_patterns::StatePageProps;
using ui_patterns::StatePanelProps;
using ui_patterns::state_panel;
using ui_patterns::state_page;
using ui_patterns::ready_state;

public namespace patterns_tests {

const KIND_DASHBOARD : u8 = 0u8
const KIND_SETTINGS : u8 = 1u8
const KIND_AUTH : u8 = 2u8
const KIND_CHAT : u8 = 3u8
const KIND_MASTER : u8 = 4u8
const KIND_TABLE : u8 = 5u8
const KIND_STATES : u8 = 6u8

func pfail(name : *char) : bool { unsafe { printf("patterns FAIL %s\n", name) }; return false }
func same(a:string_view,b:string_view) : bool {
    if(a.size()!=b.size()){return false};var i:size_t=0u;while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u};return true
}
func sem_of(b:&ViewBuilder,n:NodeId) : Option<Semantics> { return ui_internal::view_semantics(b,n) }
func child(b:&ViewBuilder,n:NodeId,i:u32) : Option<NodeId> { return ui_internal::view_child_at(b,n,i) }
func has_command_descendant(b:&ViewBuilder,n:NodeId) : bool {
    if(ui_internal::view_has_command(b,n)){return true}
    var i:u32=0u32;var c=ui_internal::view_child_count(b,n)
    while(i<c){var ch=ui_internal::view_child_at(b,n,i);if(ch is Option.Some){var Some(cn)=ch else return false;if(has_command_descendant(b,cn)){return true}};i=i+1u}
    return false
}
func find_text_recursive(b:&ViewBuilder,n:NodeId,want:string_view) : bool {
    var t=ui_internal::view_text(b,n);if(t is Option.Some){var Some(tv)=t else return false;if(same(tv,want)){return true}}
    var i:u32=0u32;var c=ui_internal::view_child_count(b,n)
    while(i<c){var ch=ui_internal::view_child_at(b,n,i);if(ch is Option.Some){var Some(cn)=ch else return false;if(find_text_recursive(b,cn,want)){return true}};i=i+1u}
    return false
}
func input_props(label:string_view,value:string_view,placeholder:string_view,hint:string_view,error:string_view,required:bool,submit:CommandId,change:CommandId,clear:CommandId,test_id:string_view) : TextInputProps {
    return TextInputProps.make(label,value,submit,change,clear,placeholder,hint,error,"","",0u32,false,false,false,false,false,required,error.size()>0u,test_id)
}
func field_props(label:string_view,value:string_view,placeholder:string_view,hint:string_view,error:string_view,required:bool,optional:bool,secure:bool,multiline:bool,rows:u32,test_id:string_view) : FormFieldProps {
    var p=input_props(label,value,placeholder,hint,error,required,CommandId.make(0u32),CommandId.make(4100u32),CommandId.make(0u32),test_id)
    p.secure=secure
    return FormFieldProps.make(p,optional,false,multiline,rows,test_id)
}
func k_root(kind:u8) : Key { return key_of("pattern_root",(700u64+kind as u64)) }
func k_dashboard() : Key { return k_root(KIND_DASHBOARD) }
func k_settings() : Key { return k_root(KIND_SETTINGS) }
func k_auth() : Key { return k_root(KIND_AUTH) }
func k_chat() : Key { return k_root(KIND_CHAT) }
func k_master() : Key { return k_root(KIND_MASTER) }
func k_table() : Key { return k_root(KIND_TABLE) }
func k_states() : Key { return k_root(KIND_STATES) }
func k_state() : Key { return key_of("state_page_panel",k_states().id()) }
func k_error_retry() : Key { return key_of("error_retry",k_state().id()) }
func k_settings_actions() : Key { return key_of("settings_actions",k_settings().id()) }
func k_settings_submit() : Key { return key_of("submit",(k_settings_actions().id()<<1u64)|1u64) }

func nav_items() : vector<SidebarItem> {
    var v=vector<SidebarItem>()
    v.push(SidebarItem.make("Overview",CommandId.make(3001u32),true,false,0u32,"","nav_overview"))
    v.push(SidebarItem.make("Activity",CommandId.make(3002u32),false,false,0u32,"12","nav_activity"))
    v.push(SidebarItem.make("Members",CommandId.make(3003u32),false,false,0u32,"","nav_members"))
    v.push(SidebarItem.make("Settings",CommandId.make(3004u32),false,false,0u32,"","nav_settings"))
    return v
}
func admin_items() : vector<SidebarItem> {
    var v=vector<SidebarItem>()
    v.push(SidebarItem.make("Billing",CommandId.make(3011u32),false,false,0u32,"","nav_billing"))
    v.push(SidebarItem.make("Security",CommandId.make(3012u32),false,false,0u32,"","nav_security"))
    return v
}
func channel_items() : vector<SidebarItem> {
    var v=vector<SidebarItem>()
    v.push(SidebarItem.make("# general",CommandId.make(3101u32),true,false,0u32,"","nav_general"))
    v.push(SidebarItem.make("# design",CommandId.make(3102u32),false,false,0u32,"3","nav_design"))
    v.push(SidebarItem.make("# releases",CommandId.make(3103u32),false,false,0u32,"","nav_releases"))
    v.push(SidebarItem.make("@ Maya",CommandId.make(3111u32),false,false,0u32,"","nav_maya"))
    return v
}
func sidebar_sections(nav:&mut vector<SidebarItem>,admin:&mut vector<SidebarItem>) : vector<SidebarSection> {
    var secs=vector<SidebarSection>()
    secs.push(SidebarSection.make("Workspace",nav.as_span()));secs.push(SidebarSection.make("Admin",admin.as_span()));return secs
}
func chat_sections(nav:&mut vector<SidebarItem>) : vector<SidebarSection> {
    var secs=vector<SidebarSection>();secs.push(SidebarSection.make("Channels",nav.as_span()));return secs
}

func build_dashboard(b:&mut ViewBuilder,key:Key) : DashboardShellHandle {
    var nav=nav_items();var admin=admin_items();var secs=sidebar_sections(&mut nav,&mut admin)
    var sh=ui_patterns::dashboard_shell(b,key,DashboardShellProps.make("Overview",secs.as_span(),CommandId.make(3000u32),CommandId.make(3005u32),false,220.0f,"pattern_dashboard"))
    var ph=ui_patterns::page_header(b,key_of("page_header",key.id()),PageHeaderProps.make("Workspace overview","Health, activity and the work that needs attention."));b.child(sh.content,ph.root)
    var actions=button(b,key_of("refresh",key.id()),ButtonProps.make("Refresh",CommandId.make(3020u32),ButtonVariant.Primary,ControlSize.Sm));b.child(ph.actions,actions)
    var more=button(b,key_of("export",key.id()),ButtonProps.make("Export",CommandId.make(3021u32),ButtonVariant.Secondary,ControlSize.Sm));b.child(ph.actions,more)
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var stats : NodeId
    if(ts>1.5f){stats=b.column(key_of("stats",key.id()),Style.new().width(Dim.Fill()).gap(Space.MD))}else{stats=b.row(key_of("stats",key.id()),Style.new().width(Dim.Fill()).gap(Space.MD))}
    var c1=card(b,key_of("stat_card_1",key.id()),CardProps.make("",Space.MD,Elevation.Low,""));b.style(c1,Style.new().width(Dim.Fill()));var s1=stat(b,key_of("stat_1",key.id()),StatProps.make("Active users","12,480","+3.1%",StatDeltaTone.Positive,ControlSize.Md));b.style(s1,Style.new().height(Dim.Px(76.0f*ts)));b.child(c1,s1);b.child(stats,c1)
    var c2=card(b,key_of("stat_card_2",key.id()),CardProps.make("",Space.MD,Elevation.Low,""));b.style(c2,Style.new().width(Dim.Fill()));var s2=stat(b,key_of("stat_2",key.id()),StatProps.make("Requests","48.2k","+8.4%",StatDeltaTone.Positive,ControlSize.Md));b.style(s2,Style.new().height(Dim.Px(76.0f*ts)));b.child(c2,s2);b.child(stats,c2)
    var c3=card(b,key_of("stat_card_3",key.id()),CardProps.make("",Space.MD,Elevation.Low,""));b.style(c3,Style.new().width(Dim.Fill()));var s3=stat(b,key_of("stat_3",key.id()),StatProps.make("Error rate","0.12%","-0.03 pp",StatDeltaTone.Neutral,ControlSize.Md));b.style(s3,Style.new().height(Dim.Px(76.0f*ts)));b.child(c3,s3);b.child(stats,c3)
    b.child(sh.content,stats)
    var panel=card(b,key_of("activity_panel",key.id()),CardProps.make("Recent activity",Space.LG,Elevation.Low,""));b.style(panel,Style.new().width(Dim.Fill()));b.child(sh.content,panel)
    var i:u32=0u32
    while(i<3u32){var line=string();line.append_view("Deploy ");line.append_uinteger((1200u32+i) as ubigint);line.append_view(" completed successfully");var row=b.row(key_of("activity_row",((key.id()<<8u64)|(i as u64))),Style.new().width(Dim.Fill()).height(Dim.Px(32.0f*ts)).padding_all(Space.XS).gap(Space.SM).align_items(Align.Center));var dot=status_dot(b,key_of("activity_dot",((key.id()<<8u64)|(i as u64))),StatusDotProps.make(FeedbackTone.Success,""));b.child(row,dot);var t=b.text(key_of("activity_text",((key.id()<<8u64)|(i as u64))),line.to_view(),Style.new().width(Dim.Fill()).height(Dim.Px(24.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(row,t);b.child(panel,row);i=i+1u}
    return sh
}

func build_settings(b:&mut ViewBuilder,key:Key) : SettingsPageHandle {
    var nav=nav_items();var admin=admin_items();var secs=sidebar_sections(&mut nav,&mut admin)
    var page=ui_patterns::settings_page(b,key,SettingsPageProps.make("Settings","Manage your workspace profile and preferences.",secs.as_span(),CommandId.make(3200u32),CommandId.make(3201u32),"Profile","Public identity and contact details.","Save changes",CommandId.make(3210u32),"Discard",CommandId.make(3211u32),ready_state(),false,220.0f,"pattern_settings"))
    var ident=form_section(b,key_of("settings_identity",key.id()),FormSectionProps.make("Identity","Visible to teammates."));b.child(page.form_body,ident)
    var n=form_field(b,key_of("settings_name",key.id()+1u64),field_props("Display name","Ada Lovelace","","Visible to teammates","",true,false,false,false,3u32,"settings_name"));b.child(ident,n.root)
    var e=form_field(b,key_of("settings_email",key.id()+2u64),field_props("Email","ada@example.com","","","",true,false,false,false,3u32,"settings_email"));b.child(ident,e.root)
    var prefs=form_section(b,key_of("settings_prefs",key.id()),FormSectionProps.make("Preferences","Optional settings."));b.child(page.form_body,prefs)
    var r=form_field(b,key_of("settings_role",key.id()+3u64),field_props("Role","Engineer","","Your primary role","",false,true,false,false,3u32,"settings_role"));b.child(prefs,r.root)
    var bio=form_field(b,key_of("settings_bio",key.id()+4u64),field_props("Bio","Building calm software.","","","",false,true,false,true,3u32,"settings_bio"));b.child(prefs,bio.root)
    return page
}

func build_auth(b:&mut ViewBuilder,key:Key) : AuthPageHandle {
    var page=ui_patterns::auth_page(b,key,AuthPageProps.make("Welcome back","Sign in to continue to your workspace.","Sign in","Use your account email and password.","Sign in",CommandId.make(3300u32),"Create account",CommandId.make(3301u32),"Forgot your password?","pattern_auth"))
    var e=form_field(b,key_of("auth_email",key.id()+1u64),field_props("Email","ada@example.com","you@example.com","","",true,false,false,false,3u32,"auth_email"));b.child(page.body,e.root)
    var p=form_field(b,key_of("auth_password",key.id()+2u64),field_props("Password","hunter2","","","",true,false,true,false,3u32,"auth_password"));b.child(page.body,p.root)
    var foot=b.text(key_of("auth_footer_note",key.id()),"Protected by two-factor authentication.",Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).text_align(TextAlign.Center).wrap(WrapMode.Wrap));b.child(page.footer,foot)
    return page
}

func build_chat(b:&mut ViewBuilder,key:Key) : ChatPageHandle {
    var channels=channel_items();var secs=chat_sections(&mut channels)
    var page=ui_patterns::chat_page(b,key,ChatPageProps.make("General","Team conversation and decisions.",secs.as_span(),CommandId.make(3400u32),CommandId.make(3401u32),ready_state(),true,false,220.0f,"Members","pattern_chat"))
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var i:u32=0u32
    while(i<5u32){var row=b.column(key_of("chat_message",((key.id()<<8u64)|(i as u64))),Style.new().width(Dim.Fill()).padding_all(Space.SM).gap(Space.XXS).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.MD));var name=string();name.append_view("Teammate ");name.append_uinteger((i+1u32) as ubigint);var who=b.text(key_of("chat_author",((key.id()<<8u64)|(i as u64))),name.to_view(),Style.new().width(Dim.Fill()).height(Dim.Px(18.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(row,who);var bh=20.0f*ts;if(ts>1.5f){bh=52.0f*ts};var body=b.text(key_of("chat_body",((key.id()<<8u64)|(i as u64))),"The release is on track. Please review the latest notes before the sync.",Style.new().width(Dim.Fill()).height(Dim.Px(bh)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(row,body);b.child(page.messages,row);i=i+1u}
    var input=text_input(b,key_of("chat_input",key.id()+1u64),input_props("","","Message…","","",false,CommandId.make(0u32),CommandId.make(3402u32),CommandId.make(0u32),"chat_input"));b.child(page.composer,input)
    var row=b.row(key_of("chat_composer_actions",key.id()),Style.new().width(Dim.Fill()).gap(Space.SM).justify(Justify.End));var send=button(b,key_of("chat_send",key.id()),ButtonProps.make("Send",CommandId.make(3403u32),ButtonVariant.Primary,ControlSize.Sm));b.child(row,send);b.child(page.composer,row)
    var j:u32=0u32
    while(j<4u32){var name=string();name.append_view("Member ");name.append_uinteger((j+1u32) as ubigint);var m=b.text(key_of("chat_member",((key.id()<<8u64)|(j as u64))),name.to_view(),Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(page.aside_body,m);j=j+1u}
    return page
}

public struct PatternItemSource { var count_value:u32; var row_h:float }
impl ItemSource for PatternItemSource {
    func count(&self) : size_t { return self.count_value as size_t }
    func key(&self,index:size_t) : Key { return key_of("pattern_item",index as u64) }
    func extent(&self,index:size_t) : float { return self.row_h }
    func item(&self,b:&mut ViewBuilder,index:size_t) : NodeId {
        var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
        var row=b.row(key_of("pattern_item_row",index as u64),Style.new().width(Dim.Fill()).height(Dim.Px(self.row_h)).padding_all(Space.XS).gap(Space.SM).align_items(Align.Center));var s=string();s.append_view("Workspace ");s.append_uinteger((index+1u64) as ubigint);var t=b.text(key_of("pattern_item_text",index as u64),s.to_view(),Style.new().width(Dim.Fill()).height(Dim.Px(24.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurface).text_overflow(TextOverflow.Ellipsis));b.child(row,t);return row
    }
}
public struct PatternTableSource { var rows:u32; var row_h:float }
impl TableSource for PatternTableSource {
    func count(&self) : size_t { return self.rows as size_t }
    func row_key(&self,index:size_t) : Key { return key_of("pattern_table_row",index as u64) }
    func row_extent(&self,index:size_t) : float { return self.row_h }
    func cell(&self,b:&mut ViewBuilder,row:size_t,column:string_view) : NodeId {
        var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
        var s=string();var col:u64=0u64
        if(column.equals_with_len("name",4u)){s.append_view("Workspace ");s.append_uinteger((row+1u64) as ubigint)}else if(column.equals_with_len("owner",5u)){s.append_view("Ada Lovelace")}else if(column.equals_with_len("status",6u)){s.append_view("Active")}else{s.append_uinteger((row*3u64) as ubigint);s.append_view(" members")};if(column.equals_with_len("owner",5u)){col=1u64}else if(column.equals_with_len("status",6u)){col=2u64}else if(column.equals_with_len("members",7u)){col=3u64}
        return b.text(key_of("pattern_table_cell",(row<<8u64)|col),s.to_view(),Style.new().width(Dim.Fill()).height(Dim.Px(24.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurface).text_overflow(TextOverflow.Ellipsis))
    }
    func sort(&mut self,spec:SortSpec) { }
    func filter(&self,query:string_view) { }
}

func build_master(b:&mut ViewBuilder,key:Key) : MasterDetailPageHandle {
    var page=ui_patterns::master_detail_page(b,key,MasterDetailPageProps.make("Workspaces","Choose a workspace, then review its details.",ready_state(),SplitAxis.Horizontal,0.38f,CommandId.make(3500u32),"Workspaces","Workspace detail"))
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var row_h=36.0f*ts;var src=PatternItemSource{count_value:40u32,row_h:row_h};var vl=virtual_list_view(b,key_of("master_virtual",key.id()),&src,VirtualListProps.make(row_h,360.0f*ts,0.0f,0u32,2u32,false,"master_list"));b.child(page.list_body,vl)
    var title=b.text(key_of("master_title",key.id()),"Workspace 1",Style.new().width(Dim.Fill()).height(Dim.Px(36.0f*ts)).text(TextRole.H3).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(page.detail_body,title)
    var dh=20.0f*ts;if(ts>1.5f){dh=52.0f*ts};var desc=b.text(key_of("master_desc",key.id()),"Owned by Ada Lovelace. 3 members. Last activity 2 minutes ago.",Style.new().width(Dim.Fill()).height(Dim.Px(dh)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(page.detail_body,desc)
    var actions=b.row(key_of("master_actions",key.id()),Style.new().width(Dim.Fill()).gap(Space.SM));var open=button(b,key_of("master_open",key.id()),ButtonProps.make("Open",CommandId.make(3501u32),ButtonVariant.Primary,ControlSize.Sm));b.child(actions,open);var archive=button(b,key_of("master_archive",key.id()),ButtonProps.make("Archive",CommandId.make(3502u32),ButtonVariant.Ghost,ControlSize.Sm));b.child(actions,archive);b.child(page.detail_body,actions)
    return page
}

func build_table(b:&mut ViewBuilder,key:Key) : DataTablePageHandle {
    var toolbar=vector<ToolbarItem>();toolbar.push(ToolbarItem.make("New workspace",CommandId.make(3600u32)));toolbar.push(ToolbarItem.make("Columns",CommandId.make(3601u32)));toolbar.push(ToolbarItem.make("Export",CommandId.make(3602u32)))
    var page=ui_patterns::data_table_page(b,key,DataTablePageProps.make("Workspaces","All workspaces in this account. Sorted by activity.",ready_state(),toolbar.as_span(),"pattern_table"))
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var cols=vector<DataColumn>();cols.push(DataColumn.make("name","Name",Dim.Px(220.0f*ts),TextAlign.Start,true,true));cols.push(DataColumn.make("owner","Owner",Dim.Px(160.0f*ts),TextAlign.Start,true,false));cols.push(DataColumn.make("status","Status",Dim.Px(120.0f*ts),TextAlign.Start,true,false));cols.push(DataColumn.make("members","Members",Dim.Fill(),TextAlign.End,true,false))
    var row_h=36.0f*ts;var src=PatternTableSource{rows:80u32,row_h:row_h};var tp=TableProps.make(cols.as_span(),CommandId.make(3610u32),row_h,32.0f*ts,360.0f*ts,0.0f,0.0f,0u32,2u32,SelectionMode.Single,"name",false,"",false,false,"","")
    var table=table_view(b,key_of("pattern_table",key.id()),&src,tp);b.child(page.table,table)
    return page
}

func build_states(b:&mut ViewBuilder,key:Key) : StatePageHandle {
    var page=state_page(b,key,StatePageProps.make("Workspace states","Loading, empty and error states use the same feedback primitives across pages.",ready_state(),"pattern_states"))
    var col=b.column(key_of("states_panels",key.id()),Style.new().width(Dim.Fill()).gap(Space.LG));b.child(page.content,col)
    var loading=state_panel(b,key_of("state_loading",key.id()),StatePanelProps.make(PageState.Loading,"Loading workspaces","Fetching the latest data from the local store.","",CommandId.make(0u32),"",CommandId.make(0u32),"","state_loading"));b.child(col,loading)
    var empty=state_panel(b,key_of("state_empty",key.id()),StatePanelProps.make(PageState.Empty,"No workspaces yet","Create a workspace to start collaborating.","New workspace",CommandId.make(3700u32),"",CommandId.make(0u32),"","state_empty"));b.child(col,empty)
    var error=state_panel(b,key_of("state_error",key.id()),StatePanelProps.make(PageState.Error,"Workspaces unavailable","Check your connection and try again.","",CommandId.make(0u32),"Retry",CommandId.make(3701u32),"HTTP 503 service unavailable","state_error"));b.child(col,error)
    return page
}

func build_kind(b:&mut ViewBuilder,kind:u8) : NodeId {
    if(kind==KIND_DASHBOARD){var h=build_dashboard(b,k_dashboard());return h.root}
    else if(kind==KIND_SETTINGS){var h=build_settings(b,k_settings());return h.root}
    else if(kind==KIND_AUTH){var h=build_auth(b,k_auth());return h.root}
    else if(kind==KIND_CHAT){var h=build_chat(b,k_chat());return h.root}
    else if(kind==KIND_MASTER){var h=build_master(b,k_master());return h.root}
    else if(kind==KIND_TABLE){var h=build_table(b,k_table());return h.root}
    var h=build_states(b,k_states());return h.root
}

func builder_checks() : bool {
    var b=ui_internal::new_view_builder(16384u32,1200.0f,1600.0f);var root=ui_internal::view_root(&b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var dash=build_dashboard(&mut b,k_dashboard());b.child(root,dash.root)
    var nav=ui_internal::view_child_at(&b,dash.sidebar,0u32);var Some(navn)=nav else return pfail("dash-nav-toggle")
    if(!ui_internal::view_has_command(&b,navn)){return pfail("dash-nav-command")}
    var nv=sem_of(&b,dash.sidebar);var Some(nsem)=nv else return pfail("dash-nav-sem")
    if(nsem.role!=Role.Navigation){return pfail("dash-nav-role")}
    var ph=ui_internal::view_child_at(&b,dash.content,0u32);var Some(phn)=ph else return pfail("dash-header")
    var phs=sem_of(&b,phn);var Some(phsv)=phs else return pfail("dash-header-sem")
    if(phsv.role!=Role.Group){return pfail("dash-header-role")}

    var set=build_settings(&mut b,k_settings());b.child(root,set.root)
    var fk=key_of("settings_form",k_settings().id());var fs=ui_internal::view_semantics(&b,set.form);var Some(fsv)=fs else return pfail("settings-form-sem")
    if(fsv.role!=Role.Form || !same(fsv.label,"Profile")){return pfail("settings-form-a11y")}
    if(set.form_body.is_valid()==false || set.actions.is_valid()==false){return pfail("settings-slots")}
    var ac=ui_internal::view_child_at(&b,set.actions,0u32);var Some(acn)=ac else return pfail("settings-cancel")
    var asub=ui_internal::view_child_at(&b,set.actions,1u32);var Some(asn)=asub else return pfail("settings-submit")
    if(!ui_internal::view_has_command(&b,acn) || !ui_internal::view_has_command(&b,asn)){return pfail("settings-commands")}

    var au=build_auth(&mut b,k_auth());b.child(root,au.root)
    var aus=ui_internal::view_semantics(&b,au.form);var Some(ausv)=aus else return pfail("auth-form-sem")
    if(ausv.role!=Role.Form){return pfail("auth-form-role")}
    if(au.body.is_valid()==false || au.actions.is_valid()==false || au.footer.is_valid()==false){return pfail("auth-slots")}
    if(!has_command_descendant(&b,au.actions)){return pfail("auth-commands")}

    var chat=build_chat(&mut b,k_chat());b.child(root,chat.root)
    if(chat.messages.is_valid()==false || chat.composer.is_valid()==false || chat.aside_body.is_valid()==false){return pfail("chat-slots")}
    if(!has_command_descendant(&b,chat.composer)){return pfail("chat-send-command")}
    if(!has_command_descendant(&b,chat.nav)){return pfail("chat-nav-command")}

    var md=build_master(&mut b,k_master());b.child(root,md.root)
    if(md.list_body.is_valid()==false || md.detail_body.is_valid()==false){return pfail("master-slots")}
    if(!ui_internal::view_has_command(&b,md.divider)){return pfail("master-resize-command")}
    var ds=ui_internal::view_semantics(&b,md.divider);var Some(dsv)=ds else return pfail("master-divider-sem")
    if(dsv.role!=Role.Separator){return pfail("master-divider-role")}
    if(!has_command_descendant(&b,md.detail_body)){return pfail("master-detail-commands")}
    var list_role=false;var li:u32=0u32;var lc=ui_internal::view_child_count(&b,md.list_body);while(li<lc){var lch=ui_internal::view_child_at(&b,md.list_body,li);if(lch is Option.Some){var Some(ln)=lch else return false;var lsem=sem_of(&b,ln);if(lsem is Option.Some){var Some(lsv)=lsem else return false;if(lsv.role==Role.List){list_role=true}}};li=li+1u32};if(!list_role){return pfail("master-list-role")}

    var tab=build_table(&mut b,k_table());b.child(root,tab.root)
    if(tab.table.is_valid()==false){return pfail("table-slot")}
    if(!has_command_descendant(&b,tab.table)){return pfail("table-row-command")}
    var tv0=ui_internal::view_child_at(&b,tab.table,0u32);var Some(tvn)=tv0 else return pfail("table-sem")
    var th=ui_internal::view_semantics(&b,tvn);var Some(thv)=th else return pfail("table-sem")
    if(thv.role!=Role.Table){return pfail("table-role")}
    if(tab.toolbar.is_valid()==false || !has_command_descendant(&b,tab.toolbar)){return pfail("table-toolbar")}

    var loading=state_page(&mut b,k_states(),StatePageProps.make("States","",StatePanelProps.make(PageState.Loading,"Loading","Create a workspace to begin.","New workspace",CommandId.make(3800u32),"",CommandId.make(0u32),"","state_loading_page")));b.child(root,loading.root)
    if(loading.state.is_valid()==false){return pfail("state-loading-missing")}
    var ls=ui_internal::view_semantics(&b,loading.state);var Some(lsv)=ls else return pfail("state-loading-sem")
    if(lsv.role!=Role.Status || !lsv.states.busy){return pfail("state-loading-a11y")}
    var empty=state_page(&mut b,k_root(20u8),StatePageProps.make("States","",StatePanelProps.make(PageState.Empty,"Empty","Create a workspace to begin.","New workspace",CommandId.make(3800u32),"",CommandId.make(0u32)),"state_empty_page"));b.child(root,empty.root)
    if(!has_command_descendant(&b,empty.state)){return pfail("state-empty-command")}
    var err=state_page(&mut b,k_root(21u8),StatePageProps.make("States","",StatePanelProps.make(PageState.Error,"Error","","",CommandId.make(0u32),"Retry",CommandId.make(3801u32),""),"state_error_page"));b.child(root,err.root)
    var es=ui_internal::view_semantics(&b,err.state);var Some(esv)=es else return pfail("state-error-sem")
    if(esv.role!=Role.Alert || esv.states.live!=2u8){return pfail("state-error-a11y")}
    if(!has_command_descendant(&b,err.state)){return pfail("state-error-command")}
    var ready=state_page(&mut b,k_root(22u8),StatePageProps.make("Ready","",ready_state(),"state_ready_page"));b.child(root,ready.root)
    if(ready.content.is_valid()==false || ready.state.is_valid()){return pfail("state-ready")}
    if(ui_internal::view_diagnostic_count(&b)!=0u32){return pfail("pattern-diagnostics")}
    return true
}

// Runtime command check: the settings form submit button is a real command node.
@direct_init public struct PatternsCommandApp { var commands:u32; var last:u32; var events:u32; var last_kind:u32; var last_keyid:u64 }
impl Application for PatternsCommandApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { ctx.focus(k_settings_submit());return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var page=build_settings(b,k_settings());b.child(root,page.root);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { self.events=self.events+1u32;self.last_kind=ev.kind as u32;self.last_keyid=ev.key.id();if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{self.last=p.id.raw()}default=>{}}};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func command_checks() : bool {
    var app=PatternsCommandApp{commands:0u32,last:0u32,events:0u32,last_kind:0u32,last_keyid:0u64};var o=Options.make();o.width=1200;o.height=1000;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");if(!(run_headless(&mut app,o) is Result.Ok)){return pfail("command-run")};if(app.commands!=1u32 || app.last!=3210u32 || app.events==0u32){return pfail("command-submit")};return true
}

func rect_contains(outer:Rect,inner:Rect) : bool {
    return inner.x >= outer.x - 0.5f && inner.y >= outer.y - 0.5f && inner.x + inner.w <= outer.x + outer.w + 0.5f && inner.y + inner.h <= outer.y + outer.h + 0.5f
}
func rect_overlap(a:Rect,b:Rect) : bool {
    if(a.x + a.w <= b.x + 0.5f || b.x + b.w <= a.x + 0.5f){return false};if(a.y + a.h <= b.y + 0.5f || b.y + b.h <= a.y + 0.5f){return false};return true
}
func rect_of(ls:&ui_internal::LayoutState,n:NodeId) : Option<Rect> { return ui_internal::layout_rect(ls,n) }
func inside(ls:&ui_internal::LayoutState,outer:NodeId,inner:NodeId,name:*char) : bool {
    var o=rect_of(ls,outer);var i=rect_of(ls,inner);if(o is Option.None || i is Option.None){return pfail(name)};var Some(or)=o else return false;var Some(ir)=i else return false;if(!rect_contains(or,ir)){return pfail(name)};return true
}
func inside_nk(ls:&ui_internal::LayoutState,outer:NodeId,inner:Key,name:*char) : bool {
    var o=rect_of(ls,outer);var i=ui_internal::layout_rect_for_key(ls,inner);if(o is Option.None || i is Option.None){return pfail(name)};var Some(or)=o else return false;var Some(ir)=i else return false;if(!rect_contains(or,ir)){return pfail(name)};return true
}
func inside_kk(ls:&ui_internal::LayoutState,outer:Key,inner:Key,name:*char) : bool {
    var o=ui_internal::layout_rect_for_key(ls,outer);var i=ui_internal::layout_rect_for_key(ls,inner);if(o is Option.None || i is Option.None){return pfail(name)};var Some(or)=o else return false;var Some(ir)=i else return false;if(!rect_contains(or,ir)){return pfail(name)};return true
}
func no_overlap(ls:&ui_internal::LayoutState,a:NodeId,b:NodeId,name:*char) : bool {
    var ao=rect_of(ls,a);var bo=rect_of(ls,b);if(ao is Option.None || bo is Option.None){return pfail(name)};var Some(ar)=ao else return false;var Some(br)=bo else return false;if(rect_overlap(ar,br)){return pfail(name)};return true
}
func positive(ls:&ui_internal::LayoutState,n:NodeId,name:*char) : bool {
    var r=rect_of(ls,n);if(r is Option.None){return pfail(name)};var Some(rr)=r else return false;if(rr.w<=0.0f || rr.h<=0.0f){return pfail(name)};return true
}
func root_ok(ls:&ui_internal::LayoutState,n:NodeId,w:float,h:float,name:*char) : bool {
    var r=rect_of(ls,n);if(r is Option.None){return pfail(name)};var Some(rr)=r else return false
    if(rr.w<=0.0f || rr.h<=0.0f || rr.x < -0.5f || rr.y < -0.5f || rr.x+rr.w > w+0.5f || rr.y+rr.h > h+0.5f){return pfail(name)};return true
}
func prepare(scale:float,compact:bool,w:float,h:float) : Options {
    ui_internal::style_store_reset();var o=Options.make();o.width=w as i32;o.height=h as i32;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_size_scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o
}
func theme_for(scale:float,compact:bool) : Theme { var th=Theme.light();if(compact){th.set_density(Density.Compact)};if(scale>1.0f){th.set_text_scale(scale)};return th }

func bounds_dashboard(scale:float,compact:bool) : bool {
    var w=1200.0f;var h=2100.0f;var o=prepare(scale,compact,w,h);var th=theme_for(scale,compact);var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("bounds-font")}
    var b=ui_internal::new_view_builder(16384u32,w,h);var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)};b.frame_data=headless_make_frame(&o,vp,1.0f,0u64);b.viewport_data=vp;var root=ui_internal::view_root(&b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var page=build_dashboard(&mut b,k_dashboard());b.child(root,page.root)
    var ls=ui_internal::new_layout_state(16384u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,w,h);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    if(!root_ok(&ls,page.root,w,h,"dash-root")){return false}
    if(!positive(&ls,page.header,"dash-header")){return false};if(!positive(&ls,page.nav,"dash-nav")){return false};if(!positive(&ls,page.content,"dash-content")){return false}
    if(!no_overlap(&ls,page.header,page.nav,"dash-header-nav")){return false};if(!no_overlap(&ls,page.nav,page.content,"dash-nav-content")){return false}
    var ph=ui_internal::view_child_at(&b,page.content,0u32);var Some(phn)=ph else return pfail("dash-ph");if(!inside(&ls,page.content,phn,"dash-ph-inside")){return false}
    fs.close();return true
}
func bounds_settings(scale:float,compact:bool) : bool {
    var w=1200.0f;var h=2300.0f;var o=prepare(scale,compact,w,h);var th=theme_for(scale,compact);var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("bounds-font")}
    var b=ui_internal::new_view_builder(16384u32,w,h);var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)};b.frame_data=headless_make_frame(&o,vp,1.0f,0u64);b.viewport_data=vp;var root=ui_internal::view_root(&b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var page=build_settings(&mut b,k_settings());b.child(root,page.root)
    var ls=ui_internal::new_layout_state(16384u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,w,h);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
if(!root_ok(&ls,page.root,w,h,"settings-root")){return false}
    if(!inside(&ls,page.root,page.form,"settings-form-inside")){return false}
    if(!inside(&ls,page.form,page.form_body,"settings-body-inside")){return false}
    if(!inside(&ls,page.form,page.actions,"settings-actions-inside")){return false}
    if(!no_overlap(&ls,page.form_body,page.actions,"settings-body-actions-overlap")){return false}
    if(!has_command_descendant(&b,page.actions)){return pfail("settings-actions-command")}
    var ac=ui_internal::view_child_at(&b,page.actions,0u32);var Some(acn)=ac else return pfail("settings-cancel");if(!inside(&ls,page.actions,acn,"settings-cancel-inside")){return false}
    var sub=ui_internal::view_child_at(&b,page.actions,1u32);var Some(subn)=sub else return pfail("settings-submit");if(!inside(&ls,page.actions,subn,"settings-submit-inside")){return false};if(!no_overlap(&ls,acn,subn,"settings-buttons-overlap")){return false}
    fs.close();return true
}
func bounds_auth(scale:float,compact:bool) : bool {
    var w=1000.0f;var h=1500.0f;var o=prepare(scale,compact,w,h);var th=theme_for(scale,compact);var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("bounds-font")}
    var b=ui_internal::new_view_builder(8192u32,w,h);var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)};b.frame_data=headless_make_frame(&o,vp,1.0f,0u64);b.viewport_data=vp;var root=ui_internal::view_root(&b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var page=build_auth(&mut b,k_auth());b.child(root,page.root)
    var ls=ui_internal::new_layout_state(8192u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,w,h);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    if(!root_ok(&ls,page.root,w,h,"auth-root")){return false};if(!inside(&ls,page.root,page.card,"auth-card-inside")){return false}
    if(!inside(&ls,page.card,page.title,"auth-title-inside")){return false};if(!inside(&ls,page.card,page.form,"auth-form-inside")){return false}
    if(!inside(&ls,page.form,page.body,"auth-body-inside")){return false};if(!inside(&ls,page.form,page.actions,"auth-actions-inside")){return false}
    if(!inside(&ls,page.card,page.footer,"auth-footer-inside")){return false};if(!no_overlap(&ls,page.form,page.footer,"auth-form-footer-overlap")){return false}
    fs.close();return true
}
func bounds_chat(scale:float,compact:bool) : bool {
    var w=1200.0f;var h=2100.0f;var o=prepare(scale,compact,w,h);var th=theme_for(scale,compact);var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("bounds-font")}
    var b=ui_internal::new_view_builder(16384u32,w,h);var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)};b.frame_data=headless_make_frame(&o,vp,1.0f,0u64);b.viewport_data=vp;var root=ui_internal::view_root(&b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var page=build_chat(&mut b,k_chat());b.child(root,page.root)
    var ls=ui_internal::new_layout_state(16384u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,w,h);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    if(!root_ok(&ls,page.root,w,h,"chat-root")){return false};if(!inside(&ls,page.content,page.messages,"chat-messages-inside")){return false};if(!inside(&ls,page.content,page.composer,"chat-composer-inside")){return false}
    if(!no_overlap(&ls,page.messages,page.composer,"chat-messages-composer-overlap")){return false};if(!inside(&ls,page.aside,page.aside_body,"chat-aside-inside")){return false}
    fs.close();return true
}
func bounds_master(scale:float,compact:bool) : bool {
    var w=1200.0f;var h=1800.0f;var o=prepare(scale,compact,w,h);var th=theme_for(scale,compact);var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("bounds-font")}
    var b=ui_internal::new_view_builder(16384u32,w,h);var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)};b.frame_data=headless_make_frame(&o,vp,1.0f,0u64);b.viewport_data=vp;var root=ui_internal::view_root(&b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var page=build_master(&mut b,k_master());b.child(root,page.root)
    var ls=ui_internal::new_layout_state(16384u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,w,h);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    if(!root_ok(&ls,page.root,w,h,"master-root")){return false};if(!inside(&ls,page.root,page.split,"master-split-inside")){return false}
    if(!inside(&ls,page.split,page.list,"master-list-inside")){return false};if(!inside(&ls,page.split,page.detail,"master-detail-inside")){return false}
    if(!no_overlap(&ls,page.list,page.detail,"master-list-detail-overlap")){return false};if(!inside(&ls,page.list,page.list_body,"master-list-body-inside")){return false};if(!inside(&ls,page.detail,page.detail_body,"master-detail-body-inside")){return false}
    fs.close();return true
}
func bounds_table(scale:float,compact:bool) : bool {
    var w=1200.0f;var h=1800.0f;var o=prepare(scale,compact,w,h);var th=theme_for(scale,compact);var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("bounds-font")}
    var b=ui_internal::new_view_builder(16384u32,w,h);var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)};b.frame_data=headless_make_frame(&o,vp,1.0f,0u64);b.viewport_data=vp;var root=ui_internal::view_root(&b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var page=build_table(&mut b,k_table());b.child(root,page.root)
    var ls=ui_internal::new_layout_state(16384u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,w,h);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    if(!root_ok(&ls,page.root,w,h,"table-root")){return false};if(!inside(&ls,page.root,page.content,"table-content-inside")){return false};if(!inside(&ls,page.content,page.table,"table-table-inside")){return false}
    if(!positive(&ls,page.toolbar,"table-toolbar")){return false};if(!inside(&ls,page.root,page.toolbar,"table-toolbar-inside")){return false};if(!no_overlap(&ls,page.toolbar,page.content,"table-toolbar-content-overlap")){return false}
    fs.close();return true
}
func bounds_states(scale:float,compact:bool) : bool {
    var w=1000.0f;var h=3200.0f;var o=prepare(scale,compact,w,h);var th=theme_for(scale,compact);var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("bounds-font")}
    var b=ui_internal::new_view_builder(16384u32,w,h);var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)};b.frame_data=headless_make_frame(&o,vp,1.0f,0u64);b.viewport_data=vp;var root=ui_internal::view_root(&b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var page=build_states(&mut b,k_states());b.child(root,page.root)
    var ls=ui_internal::new_layout_state(16384u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,w,h);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    if(!root_ok(&ls,page.root,w,h,"states-root")){return false};if(!inside_nk(&ls,page.content,key_of("states_panels",k_states().id()),"states-panels-inside")){return false}
    var panels=key_of("states_panels",k_states().id());var lk=key_of("state_loading",k_states().id());var ek=key_of("state_empty",k_states().id());var xk=key_of("state_error",k_states().id())
    var lr=ui_internal::layout_rect_for_key(&ls,lk);var er=ui_internal::layout_rect_for_key(&ls,ek);var xr=ui_internal::layout_rect_for_key(&ls,xk);if(lr is Option.None || er is Option.None || xr is Option.None){return pfail("states-panels")};var Some(lv)=lr else return false;var Some(ev)=er else return false;var Some(xv)=xr else return false
    if(lv.w<=0.0f || ev.w<=0.0f || xv.w<=0.0f){return pfail("states-panel-size")};if(rect_overlap(lv,ev) || rect_overlap(ev,xv)){return pfail("states-panel-overlap")}
    if(!inside_nk(&ls,page.content,key_of("state_spinner",lk.id()),"states-spinner-inside")){return false}
    if(!inside_kk(&ls,ek,key_of("empty_title",ek.id()),"states-empty-title-inside")){return false};if(!inside_kk(&ls,xk,key_of("error_title",xk.id()),"states-error-title-inside")){return false}
    fs.close();return true
}

func bounds_checks() : bool {
    if(!bounds_dashboard(1.0f,false) || !bounds_dashboard(2.0f,false) || !bounds_dashboard(1.0f,true)){return false}
    if(!bounds_settings(1.0f,false) || !bounds_settings(2.0f,false) || !bounds_settings(1.0f,true)){return false}
    if(!bounds_auth(1.0f,false) || !bounds_auth(2.0f,false) || !bounds_auth(1.0f,true)){return false}
    if(!bounds_chat(1.0f,false) || !bounds_chat(2.0f,false) || !bounds_chat(1.0f,true)){return false}
    if(!bounds_master(1.0f,false) || !bounds_master(2.0f,false) || !bounds_master(1.0f,true)){return false}
    if(!bounds_table(1.0f,false) || !bounds_table(2.0f,false) || !bounds_table(1.0f,true)){return false}
    if(!bounds_states(1.0f,false) || !bounds_states(2.0f,false) || !bounds_states(1.0f,true)){return false}
    return true
}

@direct_init public struct PatternsGalleryApp { var kind:u8;var compact:bool;var dark:bool;var text_scale:float }
impl Application for PatternsGalleryApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> {
        var th=Theme.light();var mode=ThemeMode.Light
        if(self.dark){th=Theme.dark();mode=ThemeMode.Dark}
        if(self.compact){th.set_density(Density.Compact)}
        if(self.text_scale>1.0f){th.set_text_scale(self.text_scale)}
        ctx.set_theme_mode(mode);ctx.set_theme(th);ctx.set_text_scale(self.text_scale)
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var page=build_kind(b,self.kind);b.child(root,page);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> {
        var th=Theme.light();var mode=ThemeMode.Light
        if(self.dark){th=Theme.dark();mode=ThemeMode.Dark}
        if(self.compact){th.set_density(Density.Compact)}
        if(self.text_scale>1.0f){th.set_text_scale(self.text_scale)}
        ctx.set_theme_mode(mode);ctx.set_theme(th);ctx.set_text_scale(self.text_scale)
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}

func pattern_name(kind:u8) : string_view { if(kind==KIND_DASHBOARD){return "dashboard"}else if(kind==KIND_SETTINGS){return "settings"}else if(kind==KIND_AUTH){return "auth"}else if(kind==KIND_CHAT){return "chat"}else if(kind==KIND_MASTER){return "master_detail"}else if(kind==KIND_TABLE){return "data_table"}return "states" }
func pattern_width(kind:u8) : i32 { if(kind==KIND_AUTH){return 1000};return 1200 }
func pattern_height(kind:u8) : i32 { if(kind==KIND_DASHBOARD){return 980}else if(kind==KIND_SETTINGS){return 1240}else if(kind==KIND_AUTH){return 900}else if(kind==KIND_CHAT){return 980}else if(kind==KIND_MASTER){return 900}else if(kind==KIND_TABLE){return 900}else{return 1600} }
func expected_pattern_hash(name:string_view) : u64 {
    if(name.equals_with_len("dashboard_light_1x.png",22u)){return 0x6396b479a316cec3u64}
    if(name.equals_with_len("dashboard_dark_1x.png",21u)){return 0x82bd910562d944e4u64}
    if(name.equals_with_len("dashboard_light_compact_1x.png",30u)){return 0x2285d54b415c57c8u64}
    if(name.equals_with_len("dashboard_light_text200_1x.png",30u)){return 0x2b07c6a742655d2eu64}
    if(name.equals_with_len("settings_light_1x.png",21u)){return 0x54220f94e321b9bfu64}
    if(name.equals_with_len("settings_dark_1x.png",20u)){return 0xcb084af86b7449e4u64}
    if(name.equals_with_len("settings_light_compact_1x.png",29u)){return 0xcaa859d773eec057u64}
    if(name.equals_with_len("settings_light_text200_1x.png",29u)){return 0x3fa75fd66191a3a6u64}
    if(name.equals_with_len("auth_light_1x.png",17u)){return 0xd8a3672e13f3ccfbu64}
    if(name.equals_with_len("auth_dark_1x.png",16u)){return 0xc8ffd2def61c0875u64}
    if(name.equals_with_len("auth_light_compact_1x.png",25u)){return 0x0193bc9485bc31abu64}
    if(name.equals_with_len("auth_light_text200_1x.png",25u)){return 0x9bc0622da1966fa4u64}
    if(name.equals_with_len("chat_light_1x.png",17u)){return 0xc710749e517c5102u64}
    if(name.equals_with_len("chat_dark_1x.png",16u)){return 0x5b66e5350df5bc84u64}
    if(name.equals_with_len("chat_light_compact_1x.png",25u)){return 0xcb1dd24e2549f402u64}
    if(name.equals_with_len("chat_light_text200_1x.png",25u)){return 0x526e92b720d474f7u64}
    if(name.equals_with_len("master_detail_light_1x.png",26u)){return 0x2b7e6a4385d901afu64}
    if(name.equals_with_len("master_detail_dark_1x.png",25u)){return 0xa1153d8b55443445u64}
    if(name.equals_with_len("master_detail_light_compact_1x.png",34u)){return 0xfec5f76f571097dfu64}
    if(name.equals_with_len("master_detail_light_text200_1x.png",34u)){return 0x95c3b2014be72410u64}
    if(name.equals_with_len("data_table_light_1x.png",23u)){return 0x0606154dca96f99au64}
    if(name.equals_with_len("data_table_dark_1x.png",22u)){return 0xe9ff4f87871c44d9u64}
    if(name.equals_with_len("data_table_light_compact_1x.png",31u)){return 0x71e4064839e4e27au64}
    if(name.equals_with_len("data_table_light_text200_1x.png",31u)){return 0x24053ac9b2d0f31au64}
    if(name.equals_with_len("states_light_1x.png",19u)){return 0x6b5e72f11b596483u64}
    if(name.equals_with_len("states_dark_1x.png",18u)){return 0x8ba20c1f7e0292aau64}
    if(name.equals_with_len("states_light_compact_1x.png",27u)){return 0x4288e849c9a07303u64}
    if(name.equals_with_len("states_light_text200_1x.png",27u)){return 0xe2c7a701bc16df0eu64}
    return 0u64
}
func render_pattern(name:string_view,kind:u8,dark:bool,compact:bool,text_scale:float,update:bool) : bool {
    ui_internal::style_store_reset();var o=Options.make();o.width=pattern_width(kind);o.height=pattern_height(kind);if(text_scale>1.0f){o.height=(o.height as float*1.9f) as i32};o.headless=true;o.fixed_time=true;o.max_frames=2u32;o.scale=1.0f;o.font_size_scale=text_scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark};var th=Theme.light();if(dark){th=Theme.dark()};if(compact){th.set_density(Density.Compact)};if(text_scale>1.0f){th.set_text_scale(text_scale)};o.theme_override=Option.Some<Theme>(th)
    var out=path::PathBuf.from("/tmp/pattern_gallery.png");var dir=string("lang/tests/ui/fixtures/patterns/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());var d=path::PathBuf.from("lang/tests/ui/fixtures/patterns/");var _=fs::create_dir_all(&d.as_path());if(update){out=expected}
    var app=PatternsGalleryApp{kind:kind,compact:compact,dark:dark,text_scale:text_scale};var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return pfail("pattern-shot")};var Ok(s)=shot else return false
    if(update){unsafe{printf("patterns %s hash=%llx\n",name.data(),s.hash)};return true}
    if(s.hash!=expected_pattern_hash(name)){unsafe{printf("patterns %s got=%llx want=%llx\n",name.data(),s.hash,expected_pattern_hash(name))};return pfail("pattern-golden")};return true
}
func pattern_gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var kinds:[7]u8=[KIND_DASHBOARD,KIND_SETTINGS,KIND_AUTH,KIND_CHAT,KIND_MASTER,KIND_TABLE,KIND_STATES]
    var ki:size_t=0u
    while(ki<7u){var kind=kinds[ki];var base=pattern_name(kind);var modes:[4]string_view=[string_view("light_1x"),string_view("dark_1x"),string_view("light_compact_1x"),string_view("light_text200_1x")];var mi:size_t=0u
        while(mi<4u){var mode=modes[mi];var name=string();name.append_view(&base);name.append_view("_");name.append_view(&mode);name.append_view(".png");var dark=mode.contains(&string_view("dark"));var compact=mode.contains(&string_view("compact"));var text_scale=1.0f;if(mode.contains(&string_view("text200"))){text_scale=2.0f};if(!render_pattern(name.to_view(),kind,dark,compact,text_scale,up)){return false};mi=mi+1u}
        ki=ki+1u
    }
    return true
}

func page_snapshot_check(kind:u8,w:float,h:float,spec:&PageSpec) : bool {
    var o=prepare(1.0f,false,w,h)
    var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("page-font")}
    var b=ui_internal::new_view_builder(16384u32,w,h)
    var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)}
    var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var app=PatternsGalleryApp{kind:kind,compact:false,dark:false,text_scale:1.0f}
    var vr=app.view(&fr,&mut b);if(vr is Result.Err){fs.close();return pfail("page-view")}
    var th=theme_for(1.0f,false)
    var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),w,h)
    var ls=ui_internal::new_layout_state(16384u32)
    var _lr=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(w,h),Option.None<Key>())
    var snap=capture(&tree,&ls)
    fs.close()
    var pr=assert_page_snapshot(&snap,spec)
    if(pr is Result.Err){var Err(pe)=pr else return false;switch(pe){Assertion(code,message,tree)=>{unsafe{printf("patterns page %s\n%s\n",code.data(),message.data())}}default=>{unsafe{printf("patterns page error\n")}}};return pfail("page-semantics")}
    if(assert_no_overflow_snapshot(&snap) is Result.Err){return pfail("page-overflow")}
    return true
}
func page_semantics_checks() : bool {
    var ds=PageSpec.make("patterns/dashboard")
    ds.require_min_nodes(20u32)
    var dash_sidebar=key_of("pattern_sidebar",k_dashboard().id())
    ds.add(ComponentSpec.make().with_key(dash_sidebar).with_role(Role.Navigation).with_name("Sidebar"))
    ds.add(ComponentSpec.make().with_key(key_of("sidebar_item",dash_sidebar.id()<<16u64)).with_role(Role.ListItem).with_name("Overview").with_selected(true))
    ds.add(ComponentSpec.make().with_key(key_of("page_title",key_of("page_header",k_dashboard().id()).id())).with_role(Role.Text).with_name("Workspace overview"))
    ds.add(ComponentSpec.make().with_key(key_of("refresh",k_dashboard().id())).with_role(Role.Button).with_name("Refresh"))
    if(!page_snapshot_check(KIND_DASHBOARD,1200.0f,980.0f,&ds)){return false}

    var ss=PageSpec.make("patterns/states")
    ss.require_min_nodes(10u32)
    ss.add(ComponentSpec.make().with_key(key_of("page_title",key_of("state_page_header",k_states().id()).id())).with_role(Role.Text).with_name("Workspace states"))
    if(!page_snapshot_check(KIND_STATES,1200.0f,1600.0f,&ss)){return false}
    return true
}
public func run() : bool { if(!builder_checks()){return false};if(!command_checks()){return false};if(!bounds_checks()){return false};if(!page_semantics_checks()){return false};if(!pattern_gallery()){return false};return true }
}

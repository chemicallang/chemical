// P4.11 reusable page patterns. These are composition helpers over ui_kit
// components: callers own application state and fill the returned slots.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace ui_patterns {

public enum PageState { Ready, Loading, Empty, Error }

func pattern_scale(b : &ViewBuilder) : float {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};return ts
}
func pattern_padding(b : &ViewBuilder) : Space {
    var w=b.frame_data.viewport.size.width
    if(w<640.0f){return Space.MD}
    if(w>=1440.0f){return Space.XL}
    return Space.LG
}
func pattern_gap(b : &ViewBuilder) : Space {
    var w=b.frame_data.viewport.size.width
    if(w<640.0f){return Space.SM}
    return Space.LG
}

@direct_init public struct PageHeaderProps {
    var title : string_view
    var description : string_view
    var test_id : string_view
    @make func make(title : string_view, description : string_view = "", test_id : string_view = "") : PageHeaderProps {
        return PageHeaderProps{title:title,description:description,test_id:test_id}
    }
}
public struct PageHeaderHandle { var root : NodeId; var title : NodeId; var description : NodeId; var actions : NodeId }
public func page_header(b : &mut ViewBuilder, key : Key, props : PageHeaderProps) : PageHeaderHandle {
    var root=b.column(key,Style.new().width(Dim.Fill()).gap(Space.SM))
    var ts=pattern_scale(b)
    var stacked=ts>1.5f
    var top : NodeId
    if(stacked){top=b.column(key_of("page_header_top",key.id()),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Start))}
    else{top=b.row(key_of("page_header_top",key.id()),Style.new().width(Dim.Fill()).gap(Space.MD).justify(Justify.SpaceBetween).align_items(Align.Start))}
    var text_col=b.column(key_of("page_header_text",key.id()),Style.new().width(Dim.Fill()).gap(Space.XXS))
    var title_h=48.0f*ts;if(stacked && b.frame_data.viewport.size.width<900.0f){title_h=72.0f*ts}
    var title=b.text(key_of("page_title",key.id()),props.title,Style.new().width(Dim.Fill()).height(Dim.Px(title_h)).text(TextRole.H1).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(text_col,title)
    var desc=zeroed<NodeId>()
    if(props.description.size()>0u){
        var desc_h=20.0f*ts;if(b.frame_data.viewport.size.width<900.0f){desc_h=40.0f*ts};if(stacked){desc_h=28.0f*ts};if(stacked && b.frame_data.viewport.size.width<900.0f){desc_h=44.0f*ts}
        desc=b.text(key_of("page_desc",key.id()),props.description,Style.new().width(Dim.Fill()).height(Dim.Px(desc_h)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(text_col,desc)
    }
    b.child(top,text_col)
    var actions=b.row(key_of("page_actions",key.id()),Style.new().gap(Space.SM).align_items(Align.Center).justify(Justify.End));b.child(top,actions)
    b.child(root,top)
    var sem=kit_sem(Role.Group,props.title);sem.states.focusable=false;b.semantics(root,sem)
    if(props.test_id.size()>0u){b.test_id(root,props.test_id)}
    return PageHeaderHandle{root:root,title:title,description:desc,actions:actions}
}

// State panels are built from the P4.10 feedback primitives. A single title/body
// pair drives the visible state; callers switch the copy with the state.
@direct_init public struct StatePanelProps {
    var state : PageState
    var title : string_view
    var body : string_view
    var details : string_view
    var action_label : string_view
    var action_command : CommandId
    var retry_label : string_view
    var retry_command : CommandId
    var test_id : string_view
    @make func make(state : PageState, title : string_view, body : string_view, action_label : string_view, action_command : CommandId, retry_label : string_view, retry_command : CommandId, details : string_view = "", test_id : string_view = "") : StatePanelProps {
        return StatePanelProps{state:state,title:title,body:body,details:details,action_label:action_label,action_command:action_command,retry_label:retry_label,retry_command:retry_command,test_id:test_id}
    }
}
public func ready_state() : StatePanelProps {
    return StatePanelProps.make(PageState.Ready,"","","",CommandId.make(0u32),"",CommandId.make(0u32))
}
public func state_panel(b : &mut ViewBuilder, key : Key, props : StatePanelProps) : NodeId {
    if(props.state==PageState.Loading){
        var ts=pattern_scale(b)
        var root=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.XL).gap(Space.MD).align_items(Align.Center).justify(Justify.Center).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG))
        var sp=spinner(b,key_of("state_spinner",key.id()),SpinnerProps.make(28.0f,props.title,FeedbackTone.Info,true,""));b.child(root,sp)
        var th=24.0f*ts;if(ts>1.5f){th=48.0f*ts}
        var title=b.text(key_of("state_title",key.id()),props.title,Style.new().width(Dim.Fill()).height(Dim.Px(th)).text(TextRole.H4).foreground(ColorToken.OnSurface).text_align(TextAlign.Center).wrap(WrapMode.Wrap));b.child(root,title)
        if(props.body.size()>0u){var bh=20.0f*ts;if(ts>1.5f){bh=40.0f*ts};var body=b.text(key_of("state_body",key.id()),props.body,Style.new().width(Dim.Fill()).height(Dim.Px(bh)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).text_align(TextAlign.Center).wrap(WrapMode.Wrap));b.child(root,body)}
        var skrow=b.row(key_of("state_skeleton_row",key.id()),Style.new().width(Dim.Fill()).gap(Space.SM).justify(Justify.Center))
        var s1=skeleton(b,key_of("state_skeleton_1",key.id()),SkeletonProps.make(160.0f*ts,72.0f*ts,Radius.MD,"",false));b.child(skrow,s1)
        var s2=skeleton(b,key_of("state_skeleton_2",key.id()),SkeletonProps.make(160.0f*ts,72.0f*ts,Radius.MD,"",false));b.child(skrow,s2)
        var s3=skeleton(b,key_of("state_skeleton_3",key.id()),SkeletonProps.make(160.0f*ts,72.0f*ts,Radius.MD,"",false));b.child(skrow,s3)
        b.child(root,skrow)
        var sem=kit_sem(Role.Status,props.title);sem.description=props.body;sem.states.busy=true;sem.states.live=1u8;b.semantics(root,sem)
        if(props.test_id.size()>0u){b.test_id(root,props.test_id)}
        return root
    }
    if(props.state==PageState.Empty){
        var e=empty_state(b,key,EmptyStateProps.make(props.title,props.action_command,props.body,"○",props.action_label,props.test_id));return e
    }
    if(props.state==PageState.Error){
        var e=error_state(b,key,ErrorStateProps.make(props.title,props.retry_command,props.body,props.details,props.retry_label,props.test_id));return e
    }
    return zeroed<NodeId>()
}

@direct_init public struct StatePageProps {
    var title : string_view
    var description : string_view
    var state : StatePanelProps
    var test_id : string_view
    @make func make(title : string_view, description : string_view, state : StatePanelProps, test_id : string_view = "") : StatePageProps {
        return StatePageProps{title:title,description:description,state:state,test_id:test_id}
    }
}
public struct StatePageHandle { var root : NodeId; var header : PageHeaderHandle; var content : NodeId; var state : NodeId }
public func state_page(b : &mut ViewBuilder, key : Key, props : StatePageProps) : StatePageHandle {
    var root=b.column(key,Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(pattern_padding(b)).gap(pattern_gap(b)).background(ColorToken.Surface))
    var header=page_header(b,key_of("state_page_header",key.id()),PageHeaderProps.make(props.title,props.description,""));b.child(root,header.root)
    var content=b.column(key_of("state_page_content",key.id()),Style.new().width(Dim.Fill()).gap(Space.MD));b.child(root,content)
    var st=zeroed<NodeId>()
    if(props.state.state!=PageState.Ready){st=state_panel(b,key_of("state_page_panel",key.id()),props.state);b.child(content,st)}
    if(props.test_id.size()>0u){b.test_id(root,props.test_id)}
    return StatePageHandle{root:root,header:header,content:content,state:st}
}

@direct_init public struct DashboardShellProps {
    var title : string_view
    var sections : &[SidebarSection]
    var nav_command : CommandId
    var toggle_command : CommandId
    var sidebar_collapsed : bool
    var sidebar_width : float
    var test_id : string_view
    @make func make(title : string_view, sections : &[SidebarSection], nav_command : CommandId, toggle_command : CommandId, sidebar_collapsed : bool = false, sidebar_width : float = 220.0f, test_id : string_view = "") : DashboardShellProps {
        return DashboardShellProps{title:title,sections:sections,nav_command:nav_command,toggle_command:toggle_command,sidebar_collapsed:sidebar_collapsed,sidebar_width:sidebar_width,test_id:test_id}
    }
}
public struct DashboardShellHandle { var root : NodeId; var header : NodeId; var nav : NodeId; var content : NodeId; var aside : NodeId; var footer : NodeId; var sidebar : NodeId }
public func dashboard_shell(b : &mut ViewBuilder, key : Key, props : DashboardShellProps) : DashboardShellHandle {
    var sh=shell(b,key,ShellProps.make(props.title,props.sidebar_collapsed,true,props.test_id))
    var sb=sidebar(b,key_of("pattern_sidebar",key.id()),SidebarProps.make(props.sidebar_collapsed,props.sections,props.toggle_command,props.sidebar_width,"",""))
    b.child(sh.nav,sb.root)
    return DashboardShellHandle{root:sh.root,header:sh.header,nav:sh.nav,content:sh.content,aside:sh.aside,footer:sh.footer,sidebar:sb.root}
}

@direct_init public struct SettingsPageProps {
    var title : string_view
    var description : string_view
    var sections : &[SidebarSection]
    var nav_command : CommandId
    var toggle_command : CommandId
    var form_title : string_view
    var form_description : string_view
    var submit_label : string_view
    var submit_command : CommandId
    var cancel_label : string_view
    var cancel_command : CommandId
    var state : StatePanelProps
    var sidebar_collapsed : bool
    var sidebar_width : float
    var test_id : string_view
    @make func make(title : string_view, description : string_view, sections : &[SidebarSection], nav_command : CommandId, toggle_command : CommandId, form_title : string_view, form_description : string_view, submit_label : string_view, submit_command : CommandId, cancel_label : string_view, cancel_command : CommandId, state : StatePanelProps, sidebar_collapsed : bool = false, sidebar_width : float = 220.0f, test_id : string_view = "") : SettingsPageProps {
        return SettingsPageProps{title:title,description:description,sections:sections,nav_command:nav_command,toggle_command:toggle_command,form_title:form_title,form_description:form_description,submit_label:submit_label,submit_command:submit_command,cancel_label:cancel_label,cancel_command:cancel_command,state:state,sidebar_collapsed:sidebar_collapsed,sidebar_width:sidebar_width,test_id:test_id}
    }
}
public struct SettingsPageHandle { var root : NodeId; var header : NodeId; var nav : NodeId; var content : NodeId; var page_header : PageHeaderHandle; var form : NodeId; var form_body : NodeId; var actions : NodeId; var state : NodeId; var sidebar : NodeId }
public func settings_page(b : &mut ViewBuilder, key : Key, props : SettingsPageProps) : SettingsPageHandle {
    var sh=dashboard_shell(b,key,DashboardShellProps.make(props.title,props.sections,props.nav_command,props.toggle_command,props.sidebar_collapsed,props.sidebar_width,props.test_id))
    var ph=page_header(b,key_of("page_header",key.id()),PageHeaderProps.make(props.title,props.description,""));b.child(sh.content,ph.root)
    var form_root=zeroed<NodeId>()
    var body=zeroed<NodeId>()
    var actions=zeroed<NodeId>()
    var st=zeroed<NodeId>()
    if(props.state.state!=PageState.Ready){
        st=state_panel(b,key_of("settings_state",key.id()),props.state);b.child(sh.content,st)
    } else {
        var fk=key_of("settings_form",key.id())
        var f=form(b,fk,FormProps.make(props.form_title,props.form_description,true,false,false,""));form_root=f.root;b.child(sh.content,form_root)
        body=b.column(key_of("settings_fields",key.id()),Style.new().width(Dim.Fill()).gap(Space.MD));b.child(f.body,body)
        actions=form_actions(b,key_of("settings_actions",key.id()),FormActionsProps.make(props.submit_label,props.submit_command,props.cancel_command,props.cancel_label,false,false,ButtonVariant.Primary,Justify.End,""));b.child(f.body,actions)
    }
    return SettingsPageHandle{root:sh.root,header:sh.header,nav:sh.nav,content:sh.content,page_header:ph,form:form_root,form_body:body,actions:actions,state:st,sidebar:sh.sidebar}
}

@direct_init public struct AuthPageProps {
    var title : string_view
    var subtitle : string_view
    var form_title : string_view
    var form_description : string_view
    var submit_label : string_view
    var submit_command : CommandId
    var secondary_label : string_view
    var secondary_command : CommandId
    var footer_text : string_view
    var test_id : string_view
    @make func make(title : string_view, subtitle : string_view, form_title : string_view, form_description : string_view, submit_label : string_view, submit_command : CommandId, secondary_label : string_view, secondary_command : CommandId, footer_text : string_view = "", test_id : string_view = "") : AuthPageProps {
        return AuthPageProps{title:title,subtitle:subtitle,form_title:form_title,form_description:form_description,submit_label:submit_label,submit_command:submit_command,secondary_label:secondary_label,secondary_command:secondary_command,footer_text:footer_text,test_id:test_id}
    }
}
public struct AuthPageHandle { var root : NodeId; var card : NodeId; var form : NodeId; var body : NodeId; var actions : NodeId; var footer : NodeId; var title : NodeId; var subtitle : NodeId }
public func auth_page(b : &mut ViewBuilder, key : Key, props : AuthPageProps) : AuthPageHandle {
    var root=b.column(key,Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(pattern_padding(b)).gap(Space.MD).align_items(Align.Center).justify(Justify.Center).background(ColorToken.Surface))
    var card=b.column(key_of("auth_card",key.id()),Style.new().width(Dim.Fill()).max_width(520.0f).padding_all(Space.XL).gap(Space.MD).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG).shadow(Elevation.Low));b.child(root,card)
    var ts=pattern_scale(b)
    var title_h=32.0f*ts
    var title=b.text(key_of("auth_title",key.id()),props.title,Style.new().width(Dim.Fill()).height(Dim.Px(title_h)).text(TextRole.H2).foreground(ColorToken.OnSurface).text_align(TextAlign.Center).wrap(WrapMode.Wrap));b.child(card,title)
    var subtitle=zeroed<NodeId>()
    if(props.subtitle.size()>0u){var sh=20.0f*ts;if(ts>1.5f){sh=40.0f*ts};subtitle=b.text(key_of("auth_subtitle",key.id()),props.subtitle,Style.new().width(Dim.Fill()).height(Dim.Px(sh)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).text_align(TextAlign.Center).wrap(WrapMode.Wrap));b.child(card,subtitle)}
    var fk=key_of("auth_form",key.id())
    var f=form(b,fk,FormProps.make(props.form_title,props.form_description,false,false,false,""));b.child(card,f.root)
    var body=b.column(key_of("auth_fields",key.id()),Style.new().width(Dim.Fill()).gap(Space.MD));b.child(f.body,body)
    var actions=form_actions(b,key_of("auth_actions",key.id()),FormActionsProps.make(props.submit_label,props.submit_command,props.secondary_command,props.secondary_label,false,false,ButtonVariant.Primary,Justify.Center,""));b.child(f.body,actions)
    var footer=b.column(key_of("auth_footer",key.id()),Style.new().width(Dim.Fill()).gap(Space.XS))
    if(props.footer_text.size()>0u){var ft=b.text(key_of("auth_footer_text",key.id()),props.footer_text,Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).text_align(TextAlign.Center).wrap(WrapMode.Wrap));b.child(footer,ft)}
    b.child(card,footer)
    if(props.test_id.size()>0u){b.test_id(root,props.test_id)}
    return AuthPageHandle{root:root,card:card,form:f.root,body:body,actions:actions,footer:footer,title:title,subtitle:subtitle}
}

@direct_init public struct ChatPageProps {
    var title : string_view
    var description : string_view
    var sections : &[SidebarSection]
    var nav_command : CommandId
    var toggle_command : CommandId
    var state : StatePanelProps
    var show_aside : bool
    var sidebar_collapsed : bool
    var sidebar_width : float
    var aside_title : string_view
    var test_id : string_view
    @make func make(title : string_view, description : string_view, sections : &[SidebarSection], nav_command : CommandId, toggle_command : CommandId, state : StatePanelProps, show_aside : bool = true, sidebar_collapsed : bool = false, sidebar_width : float = 220.0f, aside_title : string_view = "Details", test_id : string_view = "") : ChatPageProps {
        return ChatPageProps{title:title,description:description,sections:sections,nav_command:nav_command,toggle_command:toggle_command,state:state,show_aside:show_aside,sidebar_collapsed:sidebar_collapsed,sidebar_width:sidebar_width,aside_title:aside_title,test_id:test_id}
    }
}
public struct ChatPageHandle { var root : NodeId; var header : NodeId; var nav : NodeId; var content : NodeId; var page_header : PageHeaderHandle; var messages : NodeId; var composer : NodeId; var aside : NodeId; var aside_body : NodeId; var footer : NodeId; var state : NodeId }
public func chat_page(b : &mut ViewBuilder, key : Key, props : ChatPageProps) : ChatPageHandle {
    var sh=dashboard_shell(b,key,DashboardShellProps.make(props.title,props.sections,props.nav_command,props.toggle_command,props.sidebar_collapsed,props.sidebar_width,""))
    var ph=page_header(b,key_of("page_header",key.id()),PageHeaderProps.make(props.title,props.description,""));b.child(sh.content,ph.root)
    var stage=b.column(key_of("chat_stage",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.SM));b.child(sh.content,stage)
    var messages=zeroed<NodeId>()
    var composer=zeroed<NodeId>()
    var st=zeroed<NodeId>()
    if(props.state.state!=PageState.Ready){st=state_panel(b,key_of("chat_state",key.id()),props.state);b.child(stage,st)}
    else {
        messages=b.column(key_of("chat_messages",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.SM));b.child(stage,messages)
        composer=b.column(key_of("chat_composer",key.id()),Style.new().width(Dim.Fill()).padding_all(Space.SM).gap(Space.XS).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.MD));b.child(stage,composer)
    }
    var aside=zeroed<NodeId>()
    var aside_body=zeroed<NodeId>()
    if(props.show_aside){
        aside=b.column(key_of("chat_aside",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.SM))
        if(props.aside_title.size()>0u){var ah=b.text(key_of("chat_aside_title",key.id()),props.aside_title,Style.new().width(Dim.Fill()).text(TextRole.H4).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(aside,ah)}
        aside_body=b.column(key_of("chat_aside_body",key.id()),Style.new().width(Dim.Fill()).gap(Space.XS));b.child(aside,aside_body);b.child(sh.aside,aside)
    }
    if(props.test_id.size()>0u){b.test_id(sh.root,props.test_id)}
    return ChatPageHandle{root:sh.root,header:sh.header,nav:sh.nav,content:sh.content,page_header:ph,messages:messages,composer:composer,aside:aside,aside_body:aside_body,footer:sh.footer,state:st}
}

@direct_init public struct MasterDetailPageProps {
    var title : string_view
    var description : string_view
    var state : StatePanelProps
    var axis : SplitAxis
    var ratio : float
    var min_ratio : float
    var max_ratio : float
    var step : float
    var resize_command : CommandId
    var list_title : string_view
    var detail_title : string_view
    var test_id : string_view
    @make func make(title : string_view, description : string_view, state : StatePanelProps, axis : SplitAxis, ratio : float, resize_command : CommandId, list_title : string_view, detail_title : string_view, min_ratio : float = 0.2f, max_ratio : float = 0.8f, step : float = 0.05f, test_id : string_view = "") : MasterDetailPageProps {
        return MasterDetailPageProps{title:title,description:description,state:state,axis:axis,ratio:ratio,min_ratio:min_ratio,max_ratio:max_ratio,step:step,resize_command:resize_command,list_title:list_title,detail_title:detail_title,test_id:test_id}
    }
}
public struct MasterDetailPageHandle { var root : NodeId; var header : PageHeaderHandle; var stage : NodeId; var split : NodeId; var list : NodeId; var list_body : NodeId; var detail : NodeId; var detail_body : NodeId; var divider : NodeId; var state : NodeId }
public func master_detail_page(b : &mut ViewBuilder, key : Key, props : MasterDetailPageProps) : MasterDetailPageHandle {
    var root=b.column(key,Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(pattern_padding(b)).gap(pattern_gap(b)).background(ColorToken.Surface))
    var ph=page_header(b,key_of("page_header",key.id()),PageHeaderProps.make(props.title,props.description,""));b.child(root,ph.root)
    var stage=b.column(key_of("master_stage",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.SM));b.child(root,stage)
    var st=zeroed<NodeId>()
    var split=zeroed<NodeId>()
    var list=zeroed<NodeId>()
    var list_body=zeroed<NodeId>()
    var detail=zeroed<NodeId>()
    var detail_body=zeroed<NodeId>()
    var divider=zeroed<NodeId>()
    if(props.state.state!=PageState.Ready){st=state_panel(b,key_of("master_state",key.id()),props.state);b.child(stage,st)}
    else {
        var sh=split_pane(b,key_of("master_split",key.id()),SplitPaneProps.make(props.axis,props.ratio,props.resize_command,props.min_ratio,props.max_ratio,props.step,""))
        split=sh.root;divider=sh.divider
        var lk=key_of("master_list_card",key.id())
        list=card(b,lk,CardProps.make(props.list_title,Space.MD,Elevation.Low,""));b.style(list,Style.new().width(Dim.Fill()).height(Dim.Fill()));b.child(sh.first,list)
        if(props.list_title.size()>0u){var lts=pattern_scale(b);var lt=b.text(key_of("master_list_title",key.id()),props.list_title,Style.new().width(Dim.Fill()).height(Dim.Px(36.0f*lts)).text(TextRole.H3).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(list,lt)}
        list_body=b.column(key_of("master_list_body",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.XS));b.child(list,list_body)
        var dk=key_of("master_detail_card",key.id())
        detail=card(b,dk,CardProps.make(props.detail_title,Space.MD,Elevation.Low,""));b.style(detail,Style.new().width(Dim.Fill()).height(Dim.Fill()));b.child(sh.second,detail)
        if(props.detail_title.size()>0u){var dts=pattern_scale(b);var dt=b.text(key_of("master_detail_title",key.id()),props.detail_title,Style.new().width(Dim.Fill()).height(Dim.Px(36.0f*dts)).text(TextRole.H3).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(detail,dt)}
        detail_body=b.column(key_of("master_detail_body",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.SM));b.child(detail,detail_body);b.child(stage,split)
    }
    if(props.test_id.size()>0u){b.test_id(root,props.test_id)}
    return MasterDetailPageHandle{root:root,header:ph,stage:stage,split:split,list:list,list_body:list_body,detail:detail,detail_body:detail_body,divider:divider,state:st}
}

@direct_init public struct DataTablePageProps {
    var title : string_view
    var description : string_view
    var state : StatePanelProps
    var toolbar_items : &[ToolbarItem]
    var test_id : string_view
    @make func make(title : string_view, description : string_view, state : StatePanelProps, toolbar_items : &[ToolbarItem], test_id : string_view = "") : DataTablePageProps {
        return DataTablePageProps{title:title,description:description,state:state,toolbar_items:toolbar_items,test_id:test_id}
    }
}
public struct DataTablePageHandle { var root : NodeId; var header : PageHeaderHandle; var toolbar : NodeId; var content : NodeId; var table : NodeId; var state : NodeId }
public func data_table_page(b : &mut ViewBuilder, key : Key, props : DataTablePageProps) : DataTablePageHandle {
    var root=b.column(key,Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(pattern_padding(b)).gap(Space.MD).background(ColorToken.Surface))
    var ph=page_header(b,key_of("page_header",key.id()),PageHeaderProps.make(props.title,props.description,""));b.child(root,ph.root)
    var tb=zeroed<NodeId>()
    if(props.toolbar_items.size()>0u){tb=toolbar(b,key_of("table_toolbar",key.id()),ToolbarProps.make(props.toolbar_items,""));b.child(root,tb)}
    var content=b.column(key_of("table_content",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.SM));b.child(root,content)
    var table=zeroed<NodeId>()
    var st=zeroed<NodeId>()
    if(props.state.state!=PageState.Ready){st=state_panel(b,key_of("table_state",key.id()),props.state);b.child(content,st)}
    else {table=b.column(key_of("data_table",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()));b.child(content,table)}
    if(props.test_id.size()>0u){b.test_id(root,props.test_id)}
    return DataTablePageHandle{root:root,header:ph,toolbar:tb,content:content,table:table,state:st}
}

} // namespace ui_patterns

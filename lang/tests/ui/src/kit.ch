// P4.1 component framework, metadata, keyed lists and gallery goldens.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace kit_tests {
func fail(name : *char) : bool { unsafe { printf("kit FAIL %s\n", name) }; return false }
func switch_close(a:float,b:float) : bool { var d=a-b;if(d<0.0f){d=0.0f-d};return d<=0.5f }
func same_file(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a);var pb=path::PathBuf.from(b);var ra=fs::read(&pa.as_path());var rb=fs::read(&pb.as_path())
    if(ra is Result.Err||rb is Result.Err){return false};var Ok(da)=ra else return false;var Ok(db)=rb else return false
    if(da.size()!=db.size()){return false};var i:size_t=0u;while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return false};i=i+1u};return true
}
func meta_checks() : bool {
    var cs=components()
    if(cs.size()!=73u32){return fail("meta-count")}
    var found_badge=false;var found_div=false;var found_card=false
    var found_text=false;var found_heading=false;var found_label=false;var found_icon=false;var found_image=false
    var found_avatar=false;var found_spacer=false;var found_surface=false;var found_skeleton=false;var found_link=false;var found_code=false
    var found_button=false;var found_icon_button=false;var found_toggle=false;var found_checkbox=false;var found_radio=false;var found_radio_group=false;var found_switch=false;var found_slider=false;var found_seg=false;var found_toggle_group=false
    var found_text_input=false;var found_text_area=false;var found_search=false;var found_password=false;var found_number=false
    var found_form=false;var found_form_section=false;var found_form_field=false;var found_form_actions=false;var found_form_summary=false
    var found_menu=false;var found_popover=false;var found_tooltip=false;var found_palette=false
    var found_dialog=false;var found_alert=false;var found_confirm=false;var found_sheet=false;var found_toast=false;var found_toast_host=false;var found_scrim=false
    var found_grid=false;var found_wrap=false;var found_split=false;var found_sidebar=false;var found_shell=false;var found_tabs=false;var found_navbar=false;var found_breadcrumb=false;var found_pagination=false;var found_toolbar=false;var found_status=false
    var found_virtual=false;var found_table=false;var found_tree=false
    var found_calendar=false;var found_date_picker=false;var found_date_range=false;var found_time_picker=false;var found_color_picker=false
    var i:size_t=0u
    while(i<cs.size()){
        unsafe {
        var c=cs.get_ptr(i)
        if(c.name.equals_with_len("Badge",5u)){found_badge=true;if(c.props.size()!=7u||c.examples.size()<2u||c.required_a11y.size()==0u){return fail("badge-meta")}}
        if(c.name.equals_with_len("Divider",7u)){found_div=true;if(c.props.size()!=4u||c.examples.size()<2u){return fail("divider-meta")}}
        if(c.name.equals_with_len("Card",4u)){found_card=true;if(!c.children||c.props.size()!=7u||c.examples.size()<2u){return fail("card-meta")}}
        if(c.name.equals_with_len("Text",4u)){found_text=true}
        if(c.name.equals_with_len("Heading",7u)){found_heading=true}
        if(c.name.equals_with_len("Label",5u)){found_label=true}
        if(c.name.equals_with_len("Icon",4u)){found_icon=true}
        if(c.name.equals_with_len("Image",5u)){found_image=true}
        if(c.name.equals_with_len("Avatar",6u)){found_avatar=true}
        if(c.name.equals_with_len("Spacer",6u)){found_spacer=true}
        if(c.name.equals_with_len("Surface",7u)){found_surface=true}
        if(c.name.equals_with_len("Skeleton",8u)){found_skeleton=true}
        if(c.name.equals_with_len("Link",4u)){found_link=true}
        if(c.name.equals_with_len("Code",4u)){found_code=true}
        if(c.name.equals_with_len("Button",6u)){found_button=true}
        if(c.name.equals_with_len("IconButton",10u)){found_icon_button=true}
        if(c.name.equals_with_len("Toggle",6u)){found_toggle=true}
        if(c.name.equals_with_len("Checkbox",8u)){found_checkbox=true}
        if(c.name.equals_with_len("Radio",5u)){found_radio=true}
        if(c.name.equals_with_len("RadioGroup",10u)){found_radio_group=true}
        if(c.name.equals_with_len("Switch",6u)){found_switch=true}
        if(c.name.equals_with_len("Slider",6u)){found_slider=true}
        if(c.name.equals_with_len("SegmentedControl",16u)){found_seg=true}
        if(c.name.equals_with_len("ToggleGroup",11u)){found_toggle_group=true}
        if(c.name.equals_with_len("TextInput",9u)){found_text_input=true}
        if(c.name.equals_with_len("TextArea",8u)){found_text_area=true}
        if(c.name.equals_with_len("SearchField",11u)){found_search=true}
        if(c.name.equals_with_len("PasswordField",13u)){found_password=true}
        if(c.name.equals_with_len("NumberField",11u)){found_number=true}
        if(c.name.equals_with_len("Form",4u)){found_form=true;if(c.props.size()!=6u||c.examples.size()<2u||c.a11y.role!=Role.Form){return fail("form-meta")}}
        if(c.name.equals_with_len("FormSection",11u)){found_form_section=true;if(c.props.size()!=3u||c.a11y.role!=Role.Group){return fail("form-section-meta")}}
        if(c.name.equals_with_len("FormField",9u)){found_form_field=true;if(c.props.size()!=6u||c.examples.size()<2u||c.a11y.role!=Role.Group){return fail("form-field-meta")}}
        if(c.name.equals_with_len("FormActions",11u)){found_form_actions=true;if(c.props.size()!=9u||c.examples.size()<2u||c.a11y.role!=Role.Toolbar){return fail("form-actions-meta")}}
        if(c.name.equals_with_len("FormErrorSummary",16u)){found_form_summary=true;if(c.props.size()!=5u||c.a11y.role!=Role.Alert){return fail("form-summary-meta")}}
        if(c.name.equals_with_len("Menu",4u)){found_menu=true}
        if(c.name.equals_with_len("Popover",7u)){found_popover=true}
        if(c.name.equals_with_len("Tooltip",7u)){found_tooltip=true}
        if(c.name.equals_with_len("CommandPalette",14u)){found_palette=true}
        if(c.name.equals_with_len("Dialog",6u)){found_dialog=true}
        if(c.name.equals_with_len("AlertDialog",11u)){found_alert=true}
        if(c.name.equals_with_len("ConfirmDialog",13u)){found_confirm=true}
        if(c.name.equals_with_len("Sheet",5u)){found_sheet=true}
        if(c.name.equals_with_len("Toast",5u)){found_toast=true}
        if(c.name.equals_with_len("ToastHost",9u)){found_toast_host=true}
        if(c.name.equals_with_len("Scrim",5u)){found_scrim=true}
        if(c.name.equals_with_len("Grid",4u)){found_grid=true}
        if(c.name.equals_with_len("Wrap",4u)){found_wrap=true}
        if(c.name.equals_with_len("SplitPane",9u)){found_split=true}
        if(c.name.equals_with_len("Sidebar",7u)){found_sidebar=true}
        if(c.name.equals_with_len("Shell",5u)){found_shell=true}
        if(c.name.equals_with_len("Tabs",4u)){found_tabs=true}
        if(c.name.equals_with_len("Navbar",6u)){found_navbar=true}
        if(c.name.equals_with_len("Breadcrumb",10u)){found_breadcrumb=true}
        if(c.name.equals_with_len("Pagination",10u)){found_pagination=true}
        if(c.name.equals_with_len("Toolbar",7u)){found_toolbar=true}
        if(c.name.equals_with_len("StatusBar",9u)){found_status=true}
        if(c.name.equals_with_len("VirtualList",11u)){found_virtual=true}
        if(c.name.equals_with_len("Table",5u)){found_table=true}
        if(c.name.equals_with_len("Tree",4u)){found_tree=true}
        if(c.name.equals_with_len("Calendar",8u)){found_calendar=true;if(c.props.size()!=12u||c.examples.size()<2u||c.a11y.role!=Role.Group){return fail("calendar-meta")}}
        if(c.name.equals_with_len("DatePicker",10u)){found_date_picker=true;if(c.props.size()!=15u||c.examples.size()<2u||c.a11y.role!=Role.Button){return fail("date-picker-meta")}}
        if(c.name.equals_with_len("DateRangePicker",15u)){found_date_range=true;if(c.props.size()!=18u||c.examples.size()<2u||c.a11y.role!=Role.Group){return fail("date-range-meta")}}
        if(c.name.equals_with_len("TimePicker",10u)){found_time_picker=true;if(c.props.size()!=12u||c.examples.size()<2u||c.a11y.role!=Role.Group){return fail("time-picker-meta")}}
        if(c.name.equals_with_len("ColorPicker",11u)){found_color_picker=true;if(c.props.size()!=9u||c.examples.size()<2u||c.a11y.role!=Role.Group){return fail("color-picker-meta")}}
        if(c.a11y.role==Role.Unknown && !c.name.equals_with_len("Spacer",6u)){return fail("a11y-role")}
        }
        i=i+1u
    }
    if(!found_badge||!found_div||!found_card||!found_text||!found_heading||!found_label||!found_icon||!found_image||!found_avatar||!found_spacer||!found_surface||!found_skeleton||!found_link||!found_code||!found_button||!found_icon_button||!found_toggle||!found_checkbox||!found_radio||!found_radio_group||!found_switch||!found_slider||!found_seg||!found_toggle_group||!found_text_input||!found_text_area||!found_search||!found_password||!found_number||!found_form||!found_form_section||!found_form_field||!found_form_actions||!found_form_summary||!found_menu||!found_popover||!found_tooltip||!found_palette||!found_dialog||!found_alert||!found_confirm||!found_sheet||!found_toast||!found_toast_host||!found_scrim||!found_grid||!found_wrap||!found_split||!found_sidebar||!found_shell||!found_tabs||!found_navbar||!found_breadcrumb||!found_pagination||!found_toolbar||!found_status||!found_virtual||!found_table||!found_tree||!found_calendar||!found_date_picker||!found_date_range||!found_time_picker||!found_color_picker){return fail("meta-names")}
    var bp=BadgeProps.make("New");if(bp.tone!=BadgeTone.Neutral||bp.size!=BadgeSize.Md||bp.variant!=BadgeVariant.Solid){return fail("badge-defaults")}
    var bsp=BadgeProps.make("New",BadgeTone.Success,BadgeSize.Sm,"",BadgeVariant.Soft);if(bsp.variant!=BadgeVariant.Soft||bsp.size!=BadgeSize.Sm){return fail("badge-soft")}
    var dp=DividerProps.make();if(dp.axis!=DividerAxis.Horizontal||dp.inset){return fail("divider-defaults")}
    var cp=CardProps.make();if(cp.padding!=Space.LG||cp.elevation!=Elevation.Low||cp.gap!=Space.SM){return fail("card-defaults")}
    switch(cp.width){Auto()=>{}default=>{return fail("card-width-default")}}
    var slp=SliderProps.make("v",0.0f,0.0f,1.0f,1.0f,CommandId.make(1u32));if(slp.inline_mode){return fail("slider-inline-default")}
    var empty_navs=vector<NavItem>();var nbp=NavbarProps.make("App",empty_navs.as_span());if(!switch_close(nbp.height,44.0f)){return fail("navbar-height-default")}
    var nit=NavItem.make("Home",CommandId.make(1u32));if(nit.test_id.size()!=0u||nit.icon!=0u32){return fail("nav-item-defaults")}
    var empty_tools=vector<ToolbarItem>();var tbp=ToolbarProps.make(empty_tools.as_span());if(tbp.fill){return fail("toolbar-fill-default")}
    return true
}
func missing_checks() : bool {
    var b=ui_internal::new_view_builder(32u32,200.0f,120.0f);var root=ui_internal::view_root(&b)
    var c=b.column(key("m"),Style.new());b.child(root,c)
    var im=kit_image(&mut b,key("missing_image"),ImageProps.make(ImageSource.Path("missing.png"),"Missing"));b.child(c,im)
    var ic=icon(&mut b,key("missing_icon"),IconProps.make(IconId.zero(),"Missing"));b.child(c,ic)
    // Missing image records a typed diagnostic and renders a safe placeholder; it must not panic.
    if(ui_internal::view_diagnostic_count(&b)==0u32){return fail("missing-image-diagnostic")}
    if(ui_internal::view_node_count(&b)<4u32){return fail("missing-count")}
    return true
}
func builder_checks() : bool {
    var b=ui_internal::new_view_builder(128u32,320.0f,240.0f);var root=ui_internal::view_root(&b)
    var c=card(&mut b,key("card"),CardProps.make("Account"))
    var t=b.text(key("body"),"Body",Style.new().text(TextRole.Body));b.child(c,t)
    var badge_n=badge(&mut b,key("badge"),BadgeProps.make("New",BadgeTone.Primary));b.child(c,badge_n)
    var div=divider(&mut b,key("div"),DividerProps.make());b.child(c,div)
    var tx=kit_text(&mut b,key("text"),TextProps.make("Text"));b.child(c,tx)
    var hd=heading(&mut b,key("heading"),HeadingProps.make("Heading"));b.child(c,hd)
    var lb=label(&mut b,key("label"),LabelProps.make("Label"));b.child(c,lb)
    var ic=icon(&mut b,key("icon"),IconProps.make(IconId.make(1u32),"Icon"));b.child(c,ic)
    var im=kit_image(&mut b,key("image"),ImageProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Image",ImageFit.Cover,64.0f,48.0f));b.child(c,im)
    var av=avatar(&mut b,key("avatar"),AvatarProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Avatar"));b.child(c,av)
    var sp=spacer(&mut b,key("spacer"),SpacerProps.make());b.child(c,sp)
    var su=surface(&mut b,key("surface"),SurfaceProps.make());var stx=b.text(key("surface_text"),"Surface",Style.new().text(TextRole.Body));b.child(su,stx);b.child(c,su)
    var sk=skeleton(&mut b,key("skeleton"),SkeletonProps.make());b.child(c,sk)
    var lk=link(&mut b,key("link"),LinkProps.make("Link","https://example.com"));b.child(c,lk)
    var cd=code(&mut b,key("code"),CodeProps.make("fn()"));b.child(c,cd)
    var bt=button(&mut b,key("button"),ButtonProps.make("Save",CommandId.make(1u32),ButtonVariant.Primary));b.child(c,bt)
    var ib=icon_button(&mut b,key("icon_button"),IconButtonProps.make(IconId.make(1u32),"Settings",CommandId.make(2u32)));b.child(c,ib)
    var tg=toggle(&mut b,key("toggle"),ToggleProps.make("Toggle",CommandId.make(3u32),true));b.child(c,tg)
    var cb=checkbox(&mut b,key("checkbox"),CheckboxProps.make("Checkbox",CommandId.make(4u32),true));b.child(c,cb)
    var rd=radio(&mut b,key("radio"),RadioProps.make("Radio",CommandId.make(5u32),true));b.child(c,rd)
    var sw=switch_control(&mut b,key("switch"),SwitchProps.make("Switch",CommandId.make(6u32),true));b.child(c,sw)
    var opts=vector<string_view>();opts.push("A");opts.push("B")
    var rg=radio_group(&mut b,key("radio_group"),RadioGroupProps.make("Group",opts.as_span(),0u32,CommandId.make(10u32)));b.child(c,rg)
    var seg=segmented_control(&mut b,key("seg"),SegmentedControlProps.make(opts.as_span(),0u32,CommandId.make(20u32)));b.child(c,seg)
    var tgg=toggle_group(&mut b,key("toggle_group"),ToggleGroupProps.make(opts.as_span(),1u32,CommandId.make(30u32)));b.child(c,tgg)
    var sl=slider(&mut b,key("slider"),SliderProps.make("Value",42.0f,0.0f,100.0f,5.0f,CommandId.make(40u32)));b.child(c,sl)
    var list=b.column(key("list"),Style.new().gap(Space.XS));b.child(c,list)
    var i:u32=0u32
    while(i<12u32){var n=badge(&mut b,key_of("item",i as u64),BadgeProps.make("Item",BadgeTone.Neutral,BadgeSize.Sm));b.child(list,n);i=i+1u}
    b.child(root,c)
    if(ui_internal::view_diagnostic_count(&b)!=0u32){return fail("builder-diag")}
    if(ui_internal::view_node_count(&b)<20u32){return fail("builder-count")}
    if(!ui_internal::view_has_semantics(&b,c)){return fail("card-semantics")}
    var lbl=ui_internal::view_semantics_label(&b,c);if(lbl is Option.None){return fail("card-label")}
    return true
}
func gallery_section(b : &mut ViewBuilder, k : Key, text : string_view) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var n=heading(b,k,HeadingProps.make(text,3u8));b.style(n,Style.new().height(Dim.Px(42.0f*ts)))
    return n
}
public func build_gallery(b : &mut ViewBuilder) : Result<NodeId,UiError> {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var root=ui_internal::view_root(b)
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var page=b.column(key("page"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.LG).gap(Space.LG));b.child(root,page)
    // Header section: title and version badge share a sized row; the subtitle
    // and the first content section are separated by the page gap.
    var header=b.column(key("header"),Style.new().width(Dim.Fill()).gap(Space.XS))
    var head=b.row(key("head"),Style.new().width(Dim.Fill()).height(Dim.Px(56.0f*ts)).gap(Space.SM).align_items(Align.Center).justify(Justify.SpaceBetween))
    var bt=b.text(key("title"),"Component gallery",Style.new().height(Dim.Px(44.0f*ts)).text(TextRole.H2).foreground(ColorToken.OnSurface));b.child(head,bt)
    var badge_n=badge(b,key("head_badge"),BadgeProps.make("P4.1 / P4.3",BadgeTone.Primary));b.child(head,badge_n);b.child(header,head)
    var sub=b.text(key("subtitle"),"P4.1 primitives and P4.3 controls",Style.new().height(Dim.Px(24.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(header,sub);b.child(page,header)
    // Primitives section.
    b.child(page,gallery_section(b,key("sec_primitives"),"Primitives"))
    var tones=b.wrap(key("tones"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))
    var _1=badge(b,key("b1"),BadgeProps.make("Neutral",BadgeTone.Neutral));b.child(tones,_1)
    var _2=badge(b,key("b2"),BadgeProps.make("Success",BadgeTone.Success));b.child(tones,_2)
    var _3=badge(b,key("b3"),BadgeProps.make("Warning",BadgeTone.Warning));b.child(tones,_3)
    var _4=badge(b,key("b4"),BadgeProps.make("Danger",BadgeTone.Danger));b.child(tones,_4);b.child(page,tones)
    var c=card(b,key("card"),CardProps.make("Card surface"));b.style(c,Style.new().width(Dim.Fill()));b.child(page,c)
    var card_title=kit_text(b,key("card_title"),TextProps.make("Card surface",TextRole.Label));b.child(c,card_title)
    var body=b.text(key("card_body"),"Token-styled surface with a free-form child slot.",Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(c,body)
    var d=divider(b,key("card_div"),DividerProps.make());b.child(c,d)
    var row=b.row(key("row"),Style.new().gap(Space.SM).align_items(Align.Center));var _5=badge(b,key("card_b"),BadgeProps.make("Keyed list",BadgeTone.Success));b.child(row,_5);b.child(c,row)
    var prim=b.row(key("prim"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Center));var _6=icon(b,key("g_icon"),IconProps.make(IconId.make(1u32),"Settings",Space.LG));b.child(prim,_6);var _7=avatar(b,key("g_avatar"),AvatarProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Ada",40.0f));b.child(prim,_7);var _8=badge(b,key("g_badge"),BadgeProps.make("Primitive",BadgeTone.Success));b.child(prim,_8);b.child(page,prim)
    var txt=b.column(key("txt"),Style.new().width(Dim.Fill()).gap(Space.XS));var _9=heading(b,key("g_heading"),HeadingProps.make("Heading",3u8));b.child(txt,_9);var _10=kit_text(b,key("g_text"),TextProps.make("Token-styled body text with a link and code.",TextRole.Body));b.child(txt,_10);var _11=label(b,key("g_label"),LabelProps.make("Label"));b.child(txt,_11);b.child(page,txt)
    var media=b.row(key("media"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Start));var _12=kit_image(b,key("g_image"),ImageProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Preview",ImageFit.Cover,96.0f,64.0f));b.child(media,_12);var right=b.column(key("media_right"),Style.new().gap(Space.XS));var _13=link(b,key("g_link"),LinkProps.make("Documentation","https://example.com"));b.child(right,_13);var _14=code(b,key("g_code"),CodeProps.make("--focus-width: 2px;"));b.child(right,_14);b.child(media,right);b.child(page,media)
    var su=surface(b,key("g_surface"),SurfaceProps.make(SurfaceTone.Sunken,Space.MD,Radius.MD));b.style(su,Style.new().width(Dim.Fill()));var _15=skeleton(b,key("g_skeleton"),SkeletonProps.make(160.0f,10.0f));b.child(su,_15);var _16=spacer(b,key("g_spacer"),SpacerProps.make(Axis.Horizontal,Space.MD));b.child(su,_16);b.child(page,su)
    // Controls section: wrap rows rather than relying on a Row's text-wrap
    // flag; layout wrapping only applies to ViewKind.Wrap.
    b.child(page,gallery_section(b,key("sec_controls"),"Controls"))
    var controls=b.wrap(key("controls"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center));var _b1=button(b,key("g_btn_primary"),ButtonProps.make("Primary",CommandId.make(101u32),ButtonVariant.Primary));b.child(controls,_b1);var _b2=button(b,key("g_btn_secondary"),ButtonProps.make("Secondary",CommandId.make(102u32)));b.child(controls,_b2);var _b3=button(b,key("g_btn_danger"),ButtonProps.make("Danger",CommandId.make(103u32),ButtonVariant.Danger,ControlSize.Sm));b.child(controls,_b3);var _b4=button(b,key("g_btn_loading"),ButtonProps.make("Loading",CommandId.make(104u32),ButtonVariant.Ghost,ControlSize.Md,0u32,true));b.child(controls,_b4);var _b5=button(b,key("g_btn_disabled"),ButtonProps.make("Disabled",CommandId.make(105u32),ButtonVariant.Secondary,ControlSize.Md,0u32,false,true));b.child(controls,_b5);b.child(page,controls)
    var checks=b.wrap(key("checks"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center));var _c1=checkbox(b,key("g_check"),CheckboxProps.make("Checked",CommandId.make(110u32),true));b.child(checks,_c1);var _c2=radio(b,key("g_radio"),RadioProps.make("Selected",CommandId.make(111u32),true));b.child(checks,_c2);var _c3=switch_control(b,key("g_switch"),SwitchProps.make("Switch",CommandId.make(112u32),true));b.child(checks,_c3);var _c4=toggle(b,key("g_toggle"),ToggleProps.make("Toggle",CommandId.make(113u32),true));b.child(checks,_c4);b.child(page,checks)
    var opts=vector<string_view>();opts.push("One");opts.push("Two");var seg=segmented_control(b,key("g_seg"),SegmentedControlProps.make(opts.as_span(),0u32,CommandId.make(120u32)));b.child(page,seg);var sl=slider(b,key("g_slider"),SliderProps.make("Volume",42.0f,0.0f,100.0f,5.0f,CommandId.make(130u32)));b.child(page,sl)
    // Form inputs: empty/filled/focus/error/disabled/read-only/secure/clear/
    // count/number-invalid and multiline states.
    b.child(page,gallery_section(b,key("sec_inputs"),"Form inputs"))
    var form=b.column(key("form_inputs"),Style.new().width(Dim.Fill()).gap(Space.SM))
    var ik_empty=key_of("g_input_empty",11u64);var ik_filled=key_of("g_input_filled",12u64);var ik_error=key_of("g_input_error",13u64);var ik_disabled=key_of("g_input_disabled",14u64);var ik_readonly=key_of("g_input_readonly",15u64);var ik_password=key_of("g_password",16u64);var ik_search=key_of("g_search",17u64);var ik_number=key_of("g_number",18u64);var ik_notes=key_of("g_notes",19u64)
    var i1=text_input(b,ik_empty,TextInputProps.make("Name","",CommandId.make(200u32),CommandId.make(201u32),CommandId.make(202u32),"Type your name","Helper text","","","",32u32,true,true,false,false,false,true,false,""));b.child(form,i1)
    var i2=text_input(b,ik_filled,TextInputProps.make("Email","ada@example.com",CommandId.make(210u32),CommandId.make(211u32),CommandId.make(212u32),"you@example.com","Counted field","","","",64u32,true,true,false,false,false,true,false,""));b.child(form,i2)
    var i3=text_input(b,ik_error,TextInputProps.make("Email","bad",CommandId.make(220u32),CommandId.make(221u32),CommandId.make(222u32),"you@example.com","","Enter a valid email","","",64u32,true,false,false,false,false,true,true,""));b.child(form,i3)
    var i4=text_input(b,ik_disabled,TextInputProps.make("Disabled","Locked",CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"","","","","",0u32,false,false,false,true,false,false,false,""));b.child(form,i4)
    var i5=text_input(b,ik_readonly,TextInputProps.make("Read only","Read only value",CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"","","","","",0u32,false,false,true,false,false,false,false,""));b.child(form,i5)
    var i6=password_field(b,ik_password,TextInputProps.make("Password","hunter2",CommandId.make(230u32),CommandId.make(231u32),CommandId.make(0u32),"Password","Never shown","","","",0u32,false,false,false,false,true,true,false,""));b.child(form,i6)
    var i7=search_field(b,ik_search,TextInputProps.make("Search","chemical",CommandId.make(240u32),CommandId.make(241u32),CommandId.make(242u32),"Search docs","Clearable","","","",0u32,false,true,false,false,false,false,false,""));b.child(form,i7)
    var i8=number_field(b,ik_number,NumberFieldProps.make(TextInputProps.make("Count","abc",CommandId.make(250u32),CommandId.make(251u32),CommandId.make(0u32),"0","","Number expected","","",0u32,false,false,false,false,false,true,true,""),0.0f,100.0f,1.0f,true));b.child(form,i8)
    var i9=text_area(b,ik_notes,TextInputProps.make("Notes","Line one\nLine two",CommandId.make(260u32),CommandId.make(261u32),CommandId.make(0u32),"Write notes","Ctrl+Enter submits","","","",0u32,false,false,false,false,false,false,false,""),3u32);b.child(form,i9)
    b.child(page,form)
    // State matrix is its own wrapped section, not a continuation of controls.
    b.child(page,gallery_section(b,key("sec_states"),"State matrix"))
    var states=b.wrap(key("states"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center));var _s1=button(b,key("g_state_default"),ButtonProps.make("Default",CommandId.make(140u32),ButtonVariant.Primary));b.child(states,_s1);var _s2=button(b,key("g_state_hover"),ButtonProps.make("Hover",CommandId.make(141u32),ButtonVariant.Primary));b.style(_s2,Style.new().background(ColorToken.PrimaryHover));b.child(states,_s2);var _s3=button(b,key("g_state_focus"),ButtonProps.make("Focus",CommandId.make(142u32),ButtonVariant.Primary));b.style(_s3,Style.new().border(Border{width:2.0f,color:ColorToken.FocusRing}));b.child(states,_s3);var _s4=button(b,key("g_state_pressed"),ButtonProps.make("Pressed",CommandId.make(143u32),ButtonVariant.Primary));b.style(_s4,Style.new().background(ColorToken.PrimaryPressed));b.child(states,_s4);var _s5=button(b,key("g_state_disabled"),ButtonProps.make("Disabled",CommandId.make(144u32),ButtonVariant.Primary,ControlSize.Md,0u32,false,true));b.child(states,_s5);var _s6=button(b,key("g_state_loading"),ButtonProps.make("Loading",CommandId.make(145u32),ButtonVariant.Primary,ControlSize.Md,0u32,true));b.child(states,_s6);var _s7=checkbox(b,key("g_state_checked"),CheckboxProps.make("Checked",CommandId.make(146u32),true));b.child(states,_s7);b.child(page,states)
    // Overlay section: menu, anchored popover, tooltip and command palette.
    b.child(page,gallery_section(b,key("sec_overlays"),"Overlays"))
    var anchors=b.column(key("overlay_anchors"),Style.new().width(Dim.Fill()).gap(Space.XS))
    var ma=key_of("g_menu_anchor",21u64);var pa=key_of("g_pop_anchor",22u64);var ta=key_of("g_tip_anchor",23u64);var pla=key_of("g_pal_anchor",28u64)
    var ar1=b.row(key("ov_anchor_row1"),Style.new().width(Dim.Fill()).height(Dim.Px(48.0f)));var ma_btn=button(b,ma,ButtonProps.make("Menu",CommandId.make(400u32),ButtonVariant.Secondary));b.child(ar1,ma_btn);b.child(anchors,ar1)
    var sp1=b.row(key("ov_space1"),Style.new().width(Dim.Fill()).height(Dim.Px(150.0f)));b.child(anchors,sp1)
    var ar2=b.row(key("ov_anchor_row2"),Style.new().width(Dim.Fill()).height(Dim.Px(48.0f)));var pa_btn=button(b,pa,ButtonProps.make("Popover",CommandId.make(401u32),ButtonVariant.Secondary));b.child(ar2,pa_btn);b.child(anchors,ar2)
    var sp2=b.row(key("ov_space2"),Style.new().width(Dim.Fill()).height(Dim.Px(150.0f)));b.child(anchors,sp2)
    var ar3=b.row(key("ov_anchor_row3"),Style.new().width(Dim.Fill()).height(Dim.Px(48.0f)));var ta_btn=button(b,ta,ButtonProps.make("Tooltip",CommandId.make(402u32),ButtonVariant.Secondary));b.child(ar3,ta_btn);b.child(anchors,ar3)
    var sp3=b.row(key("ov_space3"),Style.new().width(Dim.Fill()).height(Dim.Px(150.0f)));b.child(anchors,sp3)
    var ar4=b.row(key("ov_anchor_row4"),Style.new().width(Dim.Fill()).height(Dim.Px(48.0f)));var pla_btn=button(b,pla,ButtonProps.make("Palette",CommandId.make(403u32),ButtonVariant.Secondary));b.child(ar4,pla_btn);b.child(anchors,ar4)
    b.child(page,anchors)
    var mi=vector<MenuEntry>();mi.push(MenuEntry.Item(MenuItemProps.make("New file",CommandId.make(410u32),"Ctrl+N",0u32,false,false,false,"")));mi.push(MenuEntry.Item(MenuItemProps.make("Open",CommandId.make(411u32),"Ctrl+O",0u32,true,false,false,"")));mi.push(MenuEntry.Separator());mi.push(MenuEntry.Item(MenuItemProps.make("Delete",CommandId.make(412u32),"Del",0u32,false,true,true,"")))
    var mv=menu(b,key_of("g_menu",24u64),MenuProps.make(ma_btn,true,mi.as_span(),CommandId.make(413u32),0u32));if(mv.is_valid()){b.child(page,mv)}
    var pv=popover(b,key_of("g_popover",25u64),PopoverProps.make(pa_btn,true,CommandId.make(420u32),OverlayPlacement.BottomStart,6.0f,260.0f,true));if(pv.is_valid()){b.child(page,pv);var pt=b.text(key_of("g_pop_text",25u64),"Anchored popover",Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(pv,pt)}
    var tv=tooltip(b,key_of("g_tooltip",26u64),TooltipProps.make(ta_btn,true,"Tooltip content",OverlayPlacement.BottomStart,6.0f,220.0f,500u32,0.0));if(tv.is_valid()){b.child(page,tv)}
    var pc=vector<PaletteCommand>();pc.push(PaletteCommand.make("Open file",CommandId.make(430u32),"File","Ctrl+O"));pc.push(PaletteCommand.make("Open settings",CommandId.make(431u32),"Settings","Ctrl+,"));pc.push(PaletteCommand.make("Close window",CommandId.make(432u32),"Window","Alt+F4"));var pal=command_palette(b,key_of("g_palette",27u64),CommandPaletteProps.make(true,"file",pc.as_span(),pla_btn,0u32,380.0f,OverlayPlacement.BottomStart));if(pal.is_valid()){b.child(page,pal)}
    return Result.Ok<NodeId,UiError>(root)
}

@direct_init
public struct KitApp { var dark : bool }
impl Application for KitApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { ctx.focus(key_of("g_input_filled",12u64)); return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        return build_gallery(b)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func expected_gallery_hash(name:string_view) : u64 {
    if(name.equals_with_len("gallery_light_1x.png",20u)){return 0x04359ef0156c3f9au64}
    if(name.equals_with_len("gallery_light_2x.png",20u)){return 0x7c78115f5fdacbeeu64}
    if(name.equals_with_len("gallery_dark_1x.png",19u)){return 0x32cb9573825aa3d1u64}
    if(name.equals_with_len("gallery_dark_2x.png",19u)){return 0xddb700e33bf6399cu64}
    if(name.equals_with_len("gallery_light_compact_1x.png",28u)){return 0x27faf9b382f4baaeu64}
    if(name.equals_with_len("gallery_light_compact_2x.png",28u)){return 0x59c6607b22897d1eu64}
    if(name.equals_with_len("gallery_dark_compact_1x.png",27u)){return 0xf984328107fc9099u64}
    if(name.equals_with_len("gallery_dark_compact_2x.png",27u)){return 0x9e81fa050219f84u64}
    if(name.equals_with_len("gallery_hc_1x.png",17u)){return 0x1b9e5d6366db81afu64}
    if(name.equals_with_len("gallery_hc_2x.png",17u)){return 0xa001e51046599757u64}
    if(name.equals_with_len("gallery_hc_compact_1x.png",25u)){return 0xb1d409f8a1654fafu64}
    return 0u64
}

@direct_init
public struct CommandApp { var commands:u32; var last:u32; var focus_on_start:bool; var loading:bool }
impl Application for CommandApp {
    public func on_start(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : Result<Unit,UiError> { if(self.focus_on_start){ctx.focus(key("cmd_button"))};return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame:&FrameInfo, b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var n=button(b,key("cmd_button"),ButtonProps.make("Run",CommandId.make(77u32),ButtonVariant.Primary,ControlSize.Md,0u32,self.loading));b.child(root,n);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self, ev:&UiEvent, ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{self.last=p.id.raw()}default=>{}}};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame:&FrameInfo, canvas:CanvasPaint, p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func command_checks() : bool {
    var app=CommandApp{commands:0u32,last:0u32,focus_on_start:false,loading:false};headless_input_reset();headless_input_pointer(EventKind.Press,20.0f,20.0f,1u8,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false});headless_input_pointer(EventKind.Release,20.0f,20.0f,1u8,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false})
    var o=Options.make();o.width=200;o.height=100;o.headless=true;o.fixed_time=true;o.max_frames=2u32;var r=run_headless(&mut app,o);if(r is Result.Err||app.commands!=1u32||app.last!=77u32){return fail("command-click")}
    var kapp=CommandApp{commands:0u32,last:0u32,focus_on_start:true,loading:false};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Space,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");var r2=run_headless(&mut kapp,o);if(r2 is Result.Err||kapp.commands!=1u32||kapp.last!=77u32){return fail("command-key")}
    var eapp=CommandApp{commands:0u32,last:0u32,focus_on_start:true,loading:false};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");var r3=run_headless(&mut eapp,o);if(r3 is Result.Err||eapp.commands!=1u32){return fail("command-enter")}
    var lapp=CommandApp{commands:0u32,last:0u32,focus_on_start:false,loading:true};headless_input_reset();headless_input_pointer(EventKind.Press,20.0f,20.0f,1u8,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false});headless_input_pointer(EventKind.Release,20.0f,20.0f,1u8,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false});var lr=run_headless(&mut lapp,o);if(lr is Result.Err||lapp.commands!=0u32){return fail("command-loading")}
    if(slider_value(SliderProps.make("v",42.0f,0.0f,100.0f,5.0f,CommandId.make(1u32)))!=40.0f){return fail("slider-step")}
    if(slider_value(SliderProps.make("v",-5.0f,0.0f,100.0f,5.0f,CommandId.make(1u32)))!=0.0f){return fail("slider-min")}
    return true
}

@direct_init
public struct SliderApp { var value:float; var commands:u32; var focus:bool; var disabled:bool }
impl Application for SliderApp {
    public func on_start(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : Result<Unit,UiError> { if(self.focus){ctx.focus(key("sl"))};return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame:&FrameInfo, b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var n=slider(b,key("sl"),SliderProps.make("Value",self.value,0.0f,100.0f,5.0f,CommandId.make(500u32),self.disabled));b.style(n,Style.new().width(Dim.Px(200.0f)).height(Dim.Px(40.0f)));b.child(root,n);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self, ev:&UiEvent, ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.has_value){self.value=p.value}}default=>{}}};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame:&FrameInfo, canvas:CanvasPaint, p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init
public struct SelectionApp { var selected:u32; var commands:u32; var focus:bool }
impl Application for SelectionApp {
    public func on_start(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : Result<Unit,UiError> { if(self.focus){var k=key("rg");ctx.focus(key_of("radio",((k.id()<<8u64)|0u64)))};return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame:&FrameInfo, b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var o=vector<string_view>();o.push("A");o.push("B");o.push("C");var n=radio_group(b,key("rg"),RadioGroupProps.make("Choice",o.as_span(),self.selected,CommandId.make(600u32)));b.child(root,n);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self, ev:&UiEvent, ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.id.raw()>=600u32){self.selected=p.id.raw()-600u32}}default=>{}}};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame:&FrameInfo, canvas:CanvasPaint, p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init
public struct SegmentedApp { var selected:u32; var commands:u32; var focus:bool }
impl Application for SegmentedApp {
    public func on_start(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : Result<Unit,UiError> { if(self.focus){var k=key("segroot");ctx.focus(key_of("seg",((k.id()<<8u64)|0u64)))};return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame:&FrameInfo, b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var o=vector<string_view>();o.push("A");o.push("B");o.push("C");var n=segmented_control(b,key("segroot"),SegmentedControlProps.make(o.as_span(),self.selected,CommandId.make(800u32)));b.child(root,n);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self, ev:&UiEvent, ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.id.raw()>=800u32){self.selected=p.id.raw()-800u32}}default=>{}}};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame:&FrameInfo, canvas:CanvasPaint, p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init
public struct ToggleGroupApp { var mask:u32; var commands:u32; var focus:bool }
impl Application for ToggleGroupApp {
    public func on_start(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : Result<Unit,UiError> { if(self.focus){var k=key("tgroup");ctx.focus(key_of("tg",((k.id()<<8u64)|0u64)))};return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame:&FrameInfo, b:&mut ViewBuilder) : Result<NodeId,UiError> { var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var o=vector<string_view>();o.push("X");o.push("Y");var n=toggle_group(b,key("tgroup"),ToggleGroupProps.make(o.as_span(),self.mask,CommandId.make(700u32),true));b.child(root,n);return Result.Ok<NodeId,UiError>(root) }
    public func update(&mut self, ev:&UiEvent, ctx:&mut UiCtx) : Result<Unit,UiError> { if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{var d=p.id.raw()-700u32;if(d<2u32){self.mask=self.mask^(1u32<<d)}}default=>{}}};return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame:&FrameInfo, canvas:CanvasPaint, p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func control_checks() : bool {
    var mods=Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false}
    var o=Options.make();o.width=220;o.height=80;o.headless=true;o.fixed_time=true;o.max_frames=2u32
    var a=SliderApp{value:40.0f,commands:0u32,focus:false,disabled:false};headless_input_reset();headless_input_pointer(EventKind.Press,100.0f,20.0f,1u8,mods);headless_input_pointer(EventKind.Release,100.0f,20.0f,1u8,mods);var r=run_headless(&mut a,o);if(r is Result.Err||a.commands!=1u32||a.value!=50.0f){return fail("slider-click")}
    var d=SliderApp{value:40.0f,commands:0u32,focus:false,disabled:false};headless_input_reset();headless_input_pointer(EventKind.Press,20.0f,20.0f,1u8,mods);headless_input_pointer(EventKind.PointerMove,100.0f,20.0f,1u8,mods);headless_input_pointer(EventKind.Release,100.0f,20.0f,1u8,mods);var dr=run_headless(&mut d,o);if(dr is Result.Err||d.commands!=2u32||d.value!=50.0f){return fail("slider-drag")}
    var k=SliderApp{value:40.0f,commands:0u32,focus:true,disabled:false};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Right,mods,false,"");var kr=run_headless(&mut k,o);if(kr is Result.Err||k.commands!=1u32||k.value!=45.0f){return fail("slider-key")}
    var h=SliderApp{value:40.0f,commands:0u32,focus:true,disabled:false};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.End,mods,false,"");var hr=run_headless(&mut h,o);if(hr is Result.Err||h.commands!=1u32||h.value!=100.0f){return fail("slider-end")}
    var dis=SliderApp{value:40.0f,commands:0u32,focus:false,disabled:true};headless_input_reset();headless_input_pointer(EventKind.Press,110.0f,20.0f,1u8,mods);headless_input_pointer(EventKind.Release,110.0f,20.0f,1u8,mods);var disr=run_headless(&mut dis,o);if(disr is Result.Err||dis.commands!=0u32){return fail("slider-disabled")}
    var s=SelectionApp{selected:0u32,commands:0u32,focus:true};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Down,mods,false,"");headless_input_key(EventKind.KeyDown,KeyCode.Down,mods,false,"");var sr=run_headless(&mut s,o);if(sr is Result.Err||s.commands!=2u32||s.selected!=2u32){return fail("radio-arrows")}
    var sh=SelectionApp{selected:2u32,commands:0u32,focus:true};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Home,mods,false,"");var shr=run_headless(&mut sh,o);if(shr is Result.Err||sh.selected!=0u32){return fail("radio-home")}
    var seg=SegmentedApp{selected:0u32,commands:0u32,focus:true};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Right,mods,false,"");var segr=run_headless(&mut seg,o);if(segr is Result.Err||seg.commands!=1u32||seg.selected!=1u32){return fail("segmented-arrow")}
    var segh=SegmentedApp{selected:2u32,commands:0u32,focus:true};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Home,mods,false,"");var seghr=run_headless(&mut segh,o);if(seghr is Result.Err||segh.selected!=0u32){return fail("segmented-home")}
    var tg=ToggleGroupApp{mask:0u32,commands:0u32,focus:true};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Right,mods,false,"");headless_input_key(EventKind.KeyDown,KeyCode.Space,mods,false,"");var tgr=run_headless(&mut tg,o);if(tgr is Result.Err||tg.commands!=1u32||tg.mask!=2u32){return fail("toggle-group")}
    return true
}
func semantics_checks() : bool {
    var b=ui_internal::new_view_builder(64u32,320.0f,240.0f);var root=ui_internal::view_root(&b)
    var bt=button(&mut b,key("sem_btn"),ButtonProps.make("Save",CommandId.make(1u32),ButtonVariant.Primary,ControlSize.Md,0u32,true,false));b.child(root,bt)
    var bs=ui_internal::view_semantics(&b,bt);if(bs is Option.None){return fail("sem-missing")};var Some(bsv)=bs else return false;if(bsv.role!=Role.Button||!bsv.states.busy||!bsv.actions.press||!bsv.states.focusable){return fail("sem-button")}
    var cb=checkbox(&mut b,key("sem_cb"),CheckboxProps.make("Remember",CommandId.make(2u32),true));b.child(root,cb);var cs=ui_internal::view_semantics(&b,cb);if(cs is Option.None){return fail("sem-cb-missing")};var Some(csv)=cs else return false;if(csv.role!=Role.Checkbox||!csv.states.checked){return fail("sem-checkbox")}
    var sl=slider(&mut b,key("sem_sl"),SliderProps.make("Volume",42.0f,0.0f,100.0f,5.0f,CommandId.make(3u32)));b.child(root,sl);var ss=ui_internal::view_semantics(&b,sl);if(ss is Option.None){return fail("sem-sl-missing")};var Some(ssv)=ss else return false;if(ssv.role!=Role.Slider||!ssv.actions.increment||!ssv.actions.decrement||ssv.value.size()==0u){return fail("sem-slider")}
    return true
}

func bounds_overlap(a:Rect,b:Rect) : bool {
    return a.x < b.x2() && b.x < a.x2() && a.y < b.y2() && b.y < a.y2()
}
func bounds_contains(outer:Rect,inner:Rect) : bool {
    var e=0.5f
    return inner.x >= outer.x-e && inner.y >= outer.y-e && inner.x2() <= outer.x2()+e && inner.y2() <= outer.y2()+e
}
func bounds_group(ls:&ui_internal::LayoutState,parent:Key,kids:&[Key]) : bool {
    var po=ui_internal::layout_rect_for_key(ls,parent);if(po is Option.None){return fail("bounds-parent")};var Some(pr)=po else return false
    var i:size_t=0u
    while(i<kids.size()){
        var a=ui_internal::layout_rect_for_key(ls,kids[i]);if(a is Option.None){return fail("bounds-child")};var Some(ar)=a else return false
        if(!bounds_contains(pr,ar)){return fail("bounds-overflow")}
        var j:size_t=i+1u
        while(j<kids.size()){
            var b=ui_internal::layout_rect_for_key(ls,kids[j]);if(b is Option.None){return fail("bounds-sibling")};var Some(br)=b else return false
            if(bounds_overlap(ar,br)){return fail("bounds-overlap")}
            j=j+1u
        }
        i=i+1u
    }
    return true
}
func bounds_tree(ls:&ui_internal::LayoutState) : bool {
    unsafe {
    var i:size_t=1u
    while(i<ls.result.nodes.size()){
        var n=ls.result.nodes.get_ptr(i)
        if(n.parent != 0u32 && !n.is_overlay) {
            var p=ls.result.nodes.get_ptr(n.parent as size_t)
            if(!bounds_contains(p.rect,n.rect)){unsafe{printf("bto child key=%llu/%llu kind=%d rect=%.1f,%.1f,%.1f,%.1f parent key=%llu/%llu kind=%d rect=%.1f,%.1f,%.1f,%.1f\n",n.key.hash(),n.key.id(),n.kind as int,n.rect.x as double,n.rect.y as double,n.rect.w as double,n.rect.h as double,p.key.hash(),p.key.id(),p.kind as int,p.rect.x as double,p.rect.y as double,p.rect.w as double,p.rect.h as double)};return fail("bounds-tree-overflow")}
        }
        var ca=n.first_child
        while(ca != 0u32){
            var a=ls.result.nodes.get_ptr(ca as size_t)
            if(a.kind==ui_internal::ViewKind.Text || a.kind==ui_internal::ViewKind.RichText){
                var cb=a.next_sibling
                while(cb != 0u32){
                    var b=ls.result.nodes.get_ptr(cb as size_t)
                    if((b.kind==ui_internal::ViewKind.Text || b.kind==ui_internal::ViewKind.RichText) && bounds_overlap(a.rect,b.rect)){return fail("bounds-text-overlap")}
                    cb=b.next_sibling
                }
            }
            ca=a.next_sibling
        }
        i=i+1u
    }
    }
    return true
}
func bounds_order(ls:&ui_internal::LayoutState,a:Key,b:Key) : bool {
    var ao=ui_internal::layout_rect_for_key(ls,a);var bo=ui_internal::layout_rect_for_key(ls,b)
    if(ao is Option.None||bo is Option.None){return fail("bounds-order-key")};var Some(ar)=ao else return false;var Some(br)=bo else return false
    if(ar.y2() > br.y + 0.5f){return fail("bounds-order")}
    return true
}
func check_gallery_bounds(dark:bool,compact:bool,scale:float) : bool {
    ui_internal::style_store_reset()
    var o=Options.make();o.width=480;o.height=3200;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;if(dark){o.theme=ThemeMode.Dark}
    var th=Theme.light();if(dark){th=Theme.dark()};if(compact){th.set_density(Density.Compact)}
    var fs=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return fail("bounds-font")}
    var b=ui_internal::new_view_builder(4096u32,480.0f,3200.0f)
    var vp=Viewport{size:Size.new(480.0f,3200.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(480.0f)}
    var fr=headless_make_frame(&o,vp,scale,0u64);b.frame_data=fr;b.viewport_data=vp
    var vr=build_gallery(&mut b);if(vr is Result.Err){return fail("bounds-view")}
    var ls=ui_internal::new_layout_state(4096u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,480.0f,3200.0f);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    if(!bounds_tree(&ls)){return false}
    var head=key("head");var title=key("title");var hb=key("head_badge")
    var hk=vector<Key>();hk.push(title);hk.push(hb)
    if(!bounds_group(&ls,head,hk.as_span())){return false}
    if(!bounds_order(&ls,head,key("tones"))){return false}
    if(!bounds_order(&ls,key("sec_primitives"),key("tones"))){return false}
    if(!bounds_order(&ls,key("sec_controls"),key("controls"))){return false}
    if(!bounds_order(&ls,key("sec_inputs"),key("form_inputs"))){return false}
    if(!bounds_order(&ls,key("form_inputs"),key("sec_states"))){return false}
    if(!bounds_order(&ls,key("sec_states"),key("sec_overlays"))){return false}
    if(!bounds_order(&ls,key("sec_overlays"),key("overlay_anchors"))){return false}
    if(!bounds_order(&ls,key("sec_states"),key("states"))){return false}
    var ck=vector<Key>();ck.push(key("g_btn_primary"));ck.push(key("g_btn_secondary"));ck.push(key("g_btn_danger"));ck.push(key("g_btn_loading"));ck.push(key("g_btn_disabled"))
    if(!bounds_group(&ls,key("controls"),ck.as_span())){return false}
    var sk=vector<Key>();sk.push(key("g_check"));sk.push(key("g_radio"));sk.push(key("g_switch"));sk.push(key("g_toggle"))
    if(!bounds_group(&ls,key("checks"),sk.as_span())){return false}
    var stk=vector<Key>();stk.push(key("g_state_default"));stk.push(key("g_state_hover"));stk.push(key("g_state_focus"));stk.push(key("g_state_pressed"));stk.push(key("g_state_disabled"));stk.push(key("g_state_loading"));stk.push(key("g_state_checked"))
    if(!bounds_group(&ls,key("states"),stk.as_span())){return false}
    var slk=key("g_slider");var sl=vector<Key>();sl.push(key_of("sl_track",slk.id()));sl.push(key_of("sl_label",slk.id()));sl.push(key_of("sl_val",slk.id()))
    if(!bounds_group(&ls,slk,sl.as_span())){return false}
    var tk=vector<Key>();tk.push(key("b1"));tk.push(key("b2"));tk.push(key("b3"));tk.push(key("b4"))
    if(!bounds_group(&ls,key("tones"),tk.as_span())){return false}
    var fk=vector<Key>();fk.push(key_of("g_input_empty",11u64));fk.push(key_of("g_input_filled",12u64));fk.push(key_of("g_input_error",13u64));fk.push(key_of("g_input_disabled",14u64));fk.push(key_of("g_input_readonly",15u64));fk.push(key_of("g_password",16u64));fk.push(key_of("g_search",17u64));fk.push(key_of("g_number",18u64));fk.push(key_of("g_notes",19u64))
    if(!bounds_group(&ls,key("form_inputs"),fk.as_span())){return false}
    fs.close()
    return true
}
func gallery_bounds_checks() : bool {
    if(!check_gallery_bounds(false,false,1.0f)){return fail("bounds-light-1x")}
    if(!check_gallery_bounds(false,false,2.0f)){return fail("bounds-light-2x")}
    if(!check_gallery_bounds(true,false,1.0f)){return fail("bounds-dark-1x")}
    if(!check_gallery_bounds(true,false,2.0f)){return fail("bounds-dark-2x")}
    if(!check_gallery_bounds(false,true,1.0f)){return fail("bounds-light-compact-1x")}
    if(!check_gallery_bounds(false,true,2.0f)){return fail("bounds-light-compact-2x")}
    if(!check_gallery_bounds(true,true,1.0f)){return fail("bounds-dark-compact-1x")}
    if(!check_gallery_bounds(true,true,2.0f)){return fail("bounds-dark-compact-2x")}
    return true
}

func render_gallery(name:string_view,mode:u8,compact:bool,scale:float,update:bool) : bool {
    ui_internal::style_store_reset()
    var app=KitApp{dark:mode==1u8};var o=Options.make();o.width=480;o.height=3200;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(mode==1u8){o.theme=ThemeMode.Dark}else if(mode==2u8){o.theme=ThemeMode.HighContrast};var th=Theme.light();if(mode==1u8){th=Theme.dark()}else if(mode==2u8){th=Theme.high_contrast()};if(compact){th.set_density(Density.Compact)};o.theme_override=Option.Some<Theme>(th)
    var out=path::PathBuf.from("/tmp/kit_gallery.png");var dir=string("lang/tests/ui/fixtures/kit/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());if(update){out=expected}
    var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return fail("gallery-shot")};var Ok(s)=shot else return false;if(update){unsafe{printf("gallery %s got=%llx\n",name.data(),s.hash)}}else if(s.hash!=expected_gallery_hash(name)){unsafe{printf("gallery %s got=%llx want=%llx\n",name.data(),s.hash,expected_gallery_hash(name))};return fail("gallery-golden")};return true
}
func gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    if(!render_gallery("gallery_light_1x.png",0u8,false,1.0f,up)){return false}
    if(!render_gallery("gallery_light_2x.png",0u8,false,2.0f,up)){return false}
    if(!render_gallery("gallery_dark_1x.png",1u8,false,1.0f,up)){return false}
    if(!render_gallery("gallery_dark_2x.png",1u8,false,2.0f,up)){return false}
    if(!render_gallery("gallery_light_compact_1x.png",0u8,true,1.0f,up)){return false}
    if(!render_gallery("gallery_light_compact_2x.png",0u8,true,2.0f,up)){return false}
    if(!render_gallery("gallery_dark_compact_1x.png",1u8,true,1.0f,up)){return false}
    if(!render_gallery("gallery_dark_compact_2x.png",1u8,true,2.0f,up)){return false}
    if(!render_gallery("gallery_hc_1x.png",2u8,false,1.0f,up)){return false}
    if(!render_gallery("gallery_hc_2x.png",2u8,false,2.0f,up)){return false}
    if(!render_gallery("gallery_hc_compact_1x.png",2u8,true,1.0f,up)){return false}
    return true
}
func gallery_page_check() : bool {
    var o=Options.make();o.width=480;o.height=3200;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
    var fs=ui_internal::text_font_set_new();if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return fail("page-font")}
    var b=ui_internal::new_view_builder(8192u32,480.0f,3200.0f)
    var vp=Viewport{size:Size.new(480.0f,3200.0f),safe_area:Insets.zero(),breakpoint:headless_breakpoint(480.0f)}
    var fr=headless_make_frame(&o,vp,1.0f,0u64);b.frame_data=fr;b.viewport_data=vp
    var app=KitApp{dark:false}
    var vr=app.view(&fr,&mut b);if(vr is Result.Err){fs.close();return fail("page-view")}
    var th=Theme.light()
    var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),480.0f,3200.0f)
    var ls=ui_internal::new_layout_state(8192u32)
    var _lr=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var tree=ui_internal::semantics_build(&b,&ls,&th,Size.new(480.0f,3200.0f),Option.Some<Key>(key_of("g_input_filled",12u64)))
    var snapshot_value=capture(&tree,&ls)
    fs.close()
    var spec=PageSpec.make("kit/gallery")
    spec.require_min_nodes(60u32)
    spec.add(ComponentSpec.make().with_key(key("g_btn_primary")).with_role(Role.Button).with_name("Primary"))
    spec.add(ComponentSpec.make().with_key(key("g_btn_disabled")).with_role(Role.Button).with_disabled(true))
    spec.add(ComponentSpec.make().with_key(key_of("g_input_filled",12u64)).with_role(Role.TextField).with_name("Email").with_focused(true))
    spec.add(ComponentSpec.make().with_key(key_of("g_input_error",13u64)).with_role(Role.TextField).with_name("Email").with_invalid(true))
    spec.add(ComponentSpec.make().with_key(key("g_state_checked")).with_role(Role.Checkbox).with_checked(true))
    spec.add(ComponentSpec.make().with_key(key("g_switch")).with_role(Role.Switch).with_checked(true))
    var pr=assert_page_snapshot(&snapshot_value,&spec)
    if(pr is Result.Err){var Err(pe)=pr else return false;switch(pe){Assertion(code,message,tree)=>{unsafe{printf("kit page %s\n%s\n",code.data(),message.data())}}default=>{unsafe{printf("kit page error\n")}}};return fail("page-semantics")}
    if(assert_no_overflow_snapshot(&snapshot_value) is Result.Err){return fail("page-overflow")}
    return true
}
// P10.2: switch track/knob geometry, checked knob travel, and wrapped labels.
func switch_layout_checks() : bool {
    var b=ui_internal::new_view_builder(64u32,260.0f,180.0f);var root=ui_internal::view_root(&b)
    var kon=key_of("sw_on",1u64);var koff=key_of("sw_off",2u64);var klng=key_of("sw_long",3u64)
    var on=switch_control(&mut b,kon,SwitchProps.make("On",CommandId.make(1u32),true,false));b.style(on,Style.new().width(Dim.Px(200.0f)));b.child(root,on)
    var off=switch_control(&mut b,koff,SwitchProps.make("Off",CommandId.make(2u32),false,false));b.style(off,Style.new().width(Dim.Px(200.0f)));b.child(root,off)
    var lng=switch_control(&mut b,klng,SwitchProps.make("Two-factor authentication",CommandId.make(3u32),false,false));b.style(lng,Style.new().width(Dim.Px(120.0f)));b.child(root,lng)
    var th=Theme.light();var ctx=ui_internal::new_layout_context(ui_internal::empty_text_context(),260.0f,180.0f);var st=ui_internal::new_layout_state(64u32)
    var _=ui_internal::layout_run(&mut st,&b,&ctx,&th)
    var onr=ui_internal::layout_rect_for_key(&st,kon);var ofr=ui_internal::layout_rect_for_key(&st,koff);var lr=ui_internal::layout_rect_for_key(&st,klng)
    var ton=ui_internal::layout_rect_for_key(&st,key_of("switch_track",kon.id()));var tonk=ui_internal::layout_rect_for_key(&st,key_of("switch_knob",kon.id()))
    var toff=ui_internal::layout_rect_for_key(&st,key_of("switch_track",koff.id()));var toffk=ui_internal::layout_rect_for_key(&st,key_of("switch_knob",koff.id()))
    var ll=ui_internal::layout_rect_for_key(&st,key_of("label",klng.id()));var ltr=ui_internal::layout_rect_for_key(&st,key_of("switch_track",klng.id()))
    if(onr is Option.None || ton is Option.None || tonk is Option.None || toff is Option.None || toffk is Option.None || lr is Option.None || ll is Option.None || ltr is Option.None){return fail("switch-rect")}
    var Some(onr_v)=onr else return false;var Some(ton_v)=ton else return false;var Some(tonk_v)=tonk else return false
    var Some(toff_v)=toff else return false;var Some(toffk_v)=toffk else return false;var Some(lr_v)=lr else return false
    var Some(ll_v)=ll else return false;var Some(ltr_v)=ltr else return false
    if(!switch_close(onr_v.w,200.0f)){return fail("switch-width")}
    if(!switch_close(ton_v.w,36.0f) || !switch_close(ton_v.h,20.0f) || !switch_close(tonk_v.w,16.0f) || !switch_close(tonk_v.h,16.0f)){return fail("switch-metrics")}
    if(tonk_v.x <= toffk_v.x+10.0f){unsafe{printf("knob on=%.1f off=%.1f ton=%.1f,%.1f,%.1f,%.1f toff=%.1f,%.1f,%.1f,%.1f\n",tonk_v.x as double,toffk_v.x as double,ton_v.x as double,ton_v.y as double,ton_v.w as double,ton_v.h as double,toff_v.x as double,toff_v.y as double,toff_v.w as double,toff_v.h as double)};return fail("switch-knob-travel")}
    if(tonk_v.x < ton_v.x || tonk_v.x+tonk_v.w > ton_v.x+ton_v.w+0.5f){return fail("switch-knob-bounds")}
    if(ll_v.h <= 20.5f || lr_v.h < ll_v.h){return fail("switch-label-wrap")}
    if(ll_v.x+ll_v.w > ltr_v.x+0.5f || ltr_v.x+ltr_v.w > lr_v.x+lr_v.w+0.5f){return fail("switch-track-layout")}
    ui_internal::style_store_reset()
    return true
}
// The keycap chrome lives on a container: its padding/border must be part of
// the laid-out rect, not painted outside a glyph-only box.
func kbd_layout_checks() : bool {
    var b=ui_internal::new_view_builder(64u32,240.0f,80.0f);var root=ui_internal::view_root(&b)
    var k=key("kbd_layout")
    var n=kbd(&mut b,k,KbdProps.make("KD"));b.child(root,n)
    var th=Theme.light();var ctx=ui_internal::new_layout_context(ui_internal::empty_text_context(),240.0f,80.0f);var st=ui_internal::new_layout_state(64u32)
    var _=ui_internal::layout_run(&mut st,&b,&ctx,&th)
    var nr=ui_internal::layout_rect_for_key(&st,k)
    var tr=ui_internal::layout_rect_for_key(&st,key_of("kbd_text",k.id()))
    if(nr is Option.None || tr is Option.None){return fail("kbd-rect")}
    var Some(nrv)=nr else return false; var Some(trv)=tr else return false
    if(!switch_close(nrv.h,20.0f)){return fail("kbd-height")}
    if(!(nrv.w >= trv.w + 11.0f)){return fail("kbd-padding")}
    if(nrv.w < 19.5f){return fail("kbd-min-width")}
    if(trv.x < nrv.x || trv.x+trv.w > nrv.x+nrv.w+0.5f){return fail("kbd-text-inside")}
    ui_internal::style_store_reset()
    return true
}
// Regression checks for the defects fixed in this pass: explicit icon sizes,
// derived test ids on interactive sub-nodes, and constrained wrapped text.
func icon_size_checks() : bool {
    var b=ui_internal::new_view_builder(128u32,320.0f,480.0f);var root=ui_internal::view_root(&b)
    var col=b.column(key("reg_col"),Style.new().width(Dim.Fill()).gap(Space.None));b.child(root,col)
    var spaces=vector<Space>();spaces.push(Space.None);spaces.push(Space.XXS);spaces.push(Space.XS);spaces.push(Space.SM);spaces.push(Space.MD);spaces.push(Space.LG);spaces.push(Space.XL);spaces.push(Space.XXL);spaces.push(Space.XXXL)
    var icons=vector<NodeId>();var si:size_t=0u
    while(si<spaces.size()){var sp=unsafe(spaces.get_ptr(si)[0]);var ic=icon(&mut b,key_of("reg_icon",si as u64),IconProps.make(IconId.make(1u32),"",sp));b.child(col,ic);icons.push(ic);si=si+1u}
    var ls=ui_internal::new_layout_state(256u32);var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),320.0f,480.0f)
    var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    si=0u
    while(si<spaces.size()){
        var want=12.0f
        if(unsafe(spaces.get_ptr(si)[0])==Space.XS){want=14.0f}else if(unsafe(spaces.get_ptr(si)[0])==Space.SM){want=16.0f}else if(unsafe(spaces.get_ptr(si)[0])==Space.MD){want=20.0f}else if(unsafe(spaces.get_ptr(si)[0])==Space.LG){want=24.0f}else if(unsafe(spaces.get_ptr(si)[0])==Space.XL){want=28.0f}else if(unsafe(spaces.get_ptr(si)[0])==Space.XXL){want=32.0f}else if(unsafe(spaces.get_ptr(si)[0])==Space.XXXL){want=40.0f}
        var r=ui_internal::layout_rect(&ls,unsafe(icons.get_ptr(si)[0]))
        if(r is Option.None){return fail("reg-icon-rect")};var Some(rr)=r else return false
        if(!switch_close(rr.w,want) || !switch_close(rr.h,want)){return fail("reg-icon-size")}
        si=si+1u
    }
    return true
}
func control_test_id_checks() : bool {
    var b=ui_internal::new_view_builder(128u32,320.0f,480.0f);var root=ui_internal::view_root(&b)
    var opts=vector<string_view>();opts.push("A");opts.push("B");opts.push("C")
    var seg=segmented_control(&mut b,key("reg_seg"),SegmentedControlProps.make(opts.as_span(),0u32,CommandId.make(10u32),false,"reg_seg_id"));b.child(root,seg)
    var tf=text_input(&mut b,key("reg_tf"),TextInputProps.make("Name","Ada",CommandId.make(11u32),CommandId.make(12u32),CommandId.make(13u32),"","","","","",0u32,false,true,false,false,false,false,false,"reg_tf_id"));b.child(root,tf)
    var seg0=ui_internal::view_node_for_key(&b,key_of("seg",((key("reg_seg").id()<<8u64)|0u64)))
    if(seg0 is Option.None){return fail("reg-seg-node")};var Some(sn)=seg0 else return false
    var stid=ui_internal::view_test_id(&b,sn)
    if(stid is Option.None){return fail("reg-seg-id")};var Some(sv)=stid else return false
    if(!sv.equals_with_len("reg_seg_id_seg_0",16u)){return fail("reg-seg-id-value")}
    var row_n=ui_internal::view_node_for_key(&b,key("reg_tf"))
    if(row_n is Option.None){return fail("reg-tf-node")};var Some(rn)=row_n else return false
    var rtid=ui_internal::view_test_id(&b,rn)
    if(rtid is Option.None){return fail("reg-tf-id")};var Some(rv)=rtid else return false
    if(!rv.equals_with_len("reg_tf_id_input",15u)){return fail("reg-tf-id-value")}
    var clr_n=ui_internal::view_node_for_key(&b,key_of("clear",key("reg_tf").id()))
    if(clr_n is Option.None){return fail("reg-clear-node")};var Some(cn)=clr_n else return false
    var ctid=ui_internal::view_test_id(&b,cn)
    if(ctid is Option.None){return fail("reg-clear-id")};var Some(cv)=ctid else return false
    if(!cv.equals_with_len("reg_tf_id_clear",15u)){return fail("reg-clear-id-value")}
    return true
}
func sidebar_test_id_checks() : bool {
    var b=ui_internal::new_view_builder(64u32,320.0f,480.0f);var root=ui_internal::view_root(&b)
    var secs=vector<SidebarSection>()
    var side=sidebar(&mut b,key("reg_side"),SidebarProps.make(false,secs.as_span(),CommandId.make(14u32),220.0f,"reg_side_id"));b.child(root,side.root)
    var tog_n=ui_internal::view_node_for_key(&b,key_of("sidebar_toggle",key("reg_side").id()))
    if(tog_n is Option.None){return fail("reg-toggle-node")};var Some(tn)=tog_n else return false
    var ttid=ui_internal::view_test_id(&b,tn)
    if(ttid is Option.None){return fail("reg-toggle-id")};var Some(tv)=ttid else return false
    if(!tv.equals_with_len("reg_side_id_toggle",18u)){return fail("reg-toggle-id-value")}
    return true
}
func wrapped_text_checks() : bool {
    var b=ui_internal::new_view_builder(128u32,320.0f,480.0f);var root=ui_internal::view_root(&b)
    var col=b.column(key("reg_text_col"),Style.new().width(Dim.Fill()).gap(Space.None));b.child(root,col)
    var card_n=card(&mut b,key("reg_card"),CardProps.make("",Space.LG));b.style(card_n,Style.new().width(Dim.Px(200.0f)));b.child(col,card_n)
    var body=b.text(key("reg_body"),"Sign in to sync maps across devices and to share them. Until then everything you make stays in the local store, with drafts and trash.",Style.new().text(TextRole.Body).wrap(WrapMode.Wrap));b.child(card_n,body)
    var fs=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return fail("reg-font")}
    var ls=ui_internal::new_layout_state(256u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,320.0f,480.0f)
    var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var cr=ui_internal::layout_rect(&ls,card_n);var br=ui_internal::layout_rect(&ls,body)
    if(cr is Option.None || br is Option.None){fs.close();return fail("reg-card-rect")}
    var Some(crr)=cr else return false;var Some(brr)=br else return false
    if(brr.x+brr.w > crr.x+crr.w+0.5f){fs.close();return fail("reg-card-text-overflow")}
    if(brr.h <= 20.5f){fs.close();return fail("reg-card-text-wrap")}
    fs.close()
    return true
}
// Regression coverage for the ui_kit parity fixes: sizing/state nodes that the
// golden images only exercise implicitly, asserted through layout and metadata.
func parity_fix_checks() : bool {
    var b=ui_internal::new_view_builder(512u32,720.0f,640.0f);var root=ui_internal::view_root(&b)
    var col=b.column(key("reg_col"),Style.new().width(Dim.Fill()).gap(Space.None));b.child(root,col)
    var badge_sm=badge(&mut b,key("reg_badge_sm"),BadgeProps.make("Small",BadgeTone.Success,BadgeSize.Sm));b.child(col,badge_sm)
    var badge_md=badge(&mut b,key("reg_badge_md"),BadgeProps.make("Medium",BadgeTone.Success,BadgeSize.Md));b.child(col,badge_md)
    var badge_soft=badge(&mut b,key("reg_badge_soft"),BadgeProps.make("Soft",BadgeTone.Danger,BadgeSize.Sm,"reg_soft_id",BadgeVariant.Soft));b.child(col,badge_soft)
    var badge_lg=badge(&mut b,key("reg_badge_lg"),BadgeProps.make("Large",BadgeTone.Success,BadgeSize.Lg));b.child(col,badge_lg)
    var card_n=card(&mut b,key("reg_card_w"),CardProps.make("Wide",Space.SM,Elevation.None,"",Dim.Fill(),Space.LG));b.child(col,card_n)
    var cb=checkbox(&mut b,key("reg_cb"),CheckboxProps.make("Checked",CommandId.make(1u32),true));b.child(col,cb)
    var rd=radio(&mut b,key("reg_rd"),RadioProps.make("Selected",CommandId.make(2u32),true));b.child(col,rd)
    var sl=slider(&mut b,key("reg_slider_inline"),SliderProps.make("Volume",50.0f,0.0f,100.0f,1.0f,CommandId.make(3u32),false,"",true));b.child(col,sl)
    var tab_items=vector<TabItem>();tab_items.push(TabItem.make("Main",CommandId.make(4u32),"",false,"reg_tab",4u32,true,900u32))
    var tb=tabs(&mut b,key("reg_tabs"),TabsProps.make(0u32,tab_items.as_span()));b.child(col,tb)
    var nav_items=vector<NavItem>();nav_items.push(NavItem.make("Home",CommandId.make(5u32),true,false,0u32,"reg_nav_home"))
    var np=NavbarProps.make("Brand",nav_items.as_span(),"reg_navbar",56.0f)
    var acts=vector<NavItem>();acts.push(NavItem.make("Search",CommandId.make(6u32),false,false,1u32,"reg_nav_action"));np.actions=Option.Some<NavActions>(NavActions.make(acts.as_span()))
    var nv=navbar(&mut b,key("reg_navbar_k"),np);b.child(col,nv)
    var pg=pagination(&mut b,key("reg_pages"),PaginationProps.make(9u32,20u32,CommandId.make(20u32),"reg_pages_id"));b.child(col,pg)
    var sp=split_pane(&mut b,key("reg_split"),SplitPaneProps.make(SplitAxis.Horizontal,0.5f,CommandId.make(30u32),0.2f,0.8f,0.05f,"reg_split_id"));b.child(col,sp.root)
    var av=avatar(&mut b,key("reg_avatar"),AvatarProps.make(ImageSource.Placeholder(),"Ada",48.0f));b.child(col,av)
    var badge_dot=badge(&mut b,key_of("reg_badge_dot",77u64),BadgeProps.make("REC",BadgeTone.Danger,BadgeSize.Sm,"",BadgeVariant.Solid,true,ColorToken.Danger));b.child(col,badge_dot)
    var ib24=icon_button(&mut b,key("reg_ib24"),IconButtonProps.make(IconId.make(1u32),"Settings",CommandId.make(7u32),ButtonVariant.Secondary,ControlSize.Md,false,"",IconButtonShape.Round,24.0f));b.child(col,ib24)
    var ib36=icon_button(&mut b,key("reg_ib36"),IconButtonProps.make(IconId.make(1u32),"Settings",CommandId.make(8u32),ButtonVariant.Secondary,ControlSize.Md,false,"",IconButtonShape.Square,36.0f));b.child(col,ib36)
    var btn_lg=button(&mut b,key("reg_btn_lg"),ButtonProps.make("Pay $128.40",CommandId.make(9u32),ButtonVariant.Primary,ControlSize.Lg));b.child(col,btn_lg)
    var stat_u=stat(&mut b,key("reg_stat_unit"),StatProps.make("Temp","98","",StatDeltaTone.Neutral,ControlSize.Md,"","°F"));b.child(col,stat_u)
    var tf_icon=text_input(&mut b,key("reg_tf_icon"),TextInputProps.make("Search","",CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"Search","","","","",0u32,false,false,false,false,false,false,false,"",2u32));b.child(col,tf_icon)
    var tf_sm_props=TextInputProps.make("Compact","",CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"Compact field")
    tf_sm_props.size=ControlSize.Sm;tf_sm_props.label_visible=false
    var tf_sm=text_input(&mut b,key("reg_tf_sm"),tf_sm_props);b.child(col,tf_sm)
    var sfp=TextInputProps.make("Search docs","",CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"Search docs")
    var sfn=search_field(&mut b,key_of("reg_search",88u64),sfp);b.child(col,sfn)
    var pb=progress_bar(&mut b,key("reg_pb"),ProgressBarProps.make(60.0f,100.0f,false,"In transit","60%",true,FeedbackTone.Info,8.0f,"reg_pb"));b.child(col,pb)
    var al=alert(&mut b,key("reg_alert"),AlertProps.make("You can change this later in settings.",CommandId.make(0u32),CommandId.make(0u32),"",FeedbackTone.Info,FeedbackVariant.Soft,ControlSize.Sm,"i","","reg_alert"));b.child(col,al)
    var cal=callout(&mut b,key("reg_callout"),CalloutProps.make("Heads up","Button is keyboard focusable by default. When the label is not descriptive, pair it with an accessible name so screen readers announce the action.",FeedbackTone.Info,FeedbackVariant.Soft,ControlSize.Md,"i","reg_callout"));b.child(col,cal)
    var halo=b.row(key("reg_halo"),ring_style(24.0f,4.0f,ColorToken.Selection));b.child(col,halo)
    var lp=LinkProps.make("Large link","#");lp.text_role=TextRole.H3
    var lk=link(&mut b,key("reg_link"),lp);b.child(col,lk)
    var seg_opts=vector<string_view>();seg_opts.push("One");seg_opts.push("Starters");seg_opts.push("Three")
    var seg_eq_props=SegmentedControlProps.make(seg_opts.as_span(),0u32,CommandId.make(8u32));seg_eq_props.width=Dim.Px(420.0f)
    var seg_eq=segmented_control(&mut b,key("reg_seg_eq"),seg_eq_props);b.child(col,seg_eq)
    var seg_auto=segmented_control(&mut b,key("reg_seg_auto"),SegmentedControlProps.make(seg_opts.as_span(),0u32,CommandId.make(9u32)));b.child(col,seg_auto)
    var sb_items=vector<StatusItem>();sb_items.push(StatusItem.make("Open since 9:00"));sb_items.push(StatusItem.make("Shift total $42"))
    var sb=status_bar(&mut b,key("reg_status"),StatusBarProps.make(sb_items.as_span(),"",Justify.SpaceBetween));b.style(sb,Style.new().width(Dim.Px(300.0f)));b.child(col,sb)

    var ls=ui_internal::new_layout_state(512u32);var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),720.0f,640.0f)
    var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var smr=ui_internal::layout_rect_for_key(&ls,key("reg_badge_sm"));var mdr=ui_internal::layout_rect_for_key(&ls,key("reg_badge_md"))
    if(smr is Option.None || mdr is Option.None){return fail("reg-badge-rect")}
    var Some(smrv)=smr else return false;var Some(mdrv)=mdr else return false
    if(!(smrv.h < mdrv.h)){return fail("reg-badge-size")}
    if(!switch_close(mdrv.h,20.0f)){return fail("reg-badge-md-20")}
    var lgr=ui_internal::layout_rect_for_key(&ls,key("reg_badge_lg"))
    if(lgr is Option.None){return fail("reg-badge-lg-rect")};var Some(lgrv)=lgr else return false
    if(!switch_close(lgrv.h,24.0f)){return fail("reg-badge-lg-24")}
    var colr=ui_internal::layout_rect_for_key(&ls,key("reg_col"));var cardr=ui_internal::layout_rect_for_key(&ls,key("reg_card_w"))
    if(colr is Option.None || cardr is Option.None){return fail("reg-card-rect")}
    var Some(colrv)=colr else return false;var Some(cardrv)=cardr else return false
    if(!switch_close(cardrv.w,colrv.w)){return fail("reg-card-width")}
    var cbr=ui_internal::layout_rect_for_key(&ls,key("reg_cb"));var rdr=ui_internal::layout_rect_for_key(&ls,key("reg_rd"))
    if(cbr is Option.None || rdr is Option.None){return fail("reg-select-row-rect")}
    var Some(cbrv)=cbr else return false;var Some(rdrv)=rdr else return false
    if(!switch_close(cbrv.h,24.0f) || !switch_close(rdrv.h,24.0f)){return fail("reg-select-row-24")}

    if(ui_internal::view_node_for_key(&b,key_pair("selection_check",key("reg_cb").id(),key("reg_cb").hash())) is Option.None){return fail("reg-check-glyph")}
    if(ui_internal::view_node_for_key(&b,key_pair("selection_dot",key("reg_rd").id(),key("reg_rd").hash())) is Option.None){return fail("reg-radio-dot")}
    if(ui_internal::view_node_for_key(&b,key_of("sl_head",key("reg_slider_inline").id())) is Option.Some){return fail("reg-slider-inline-header")}
    if(ui_internal::view_node_for_key(&b,key_of("sl_thumb",key("reg_slider_inline").id())) is Option.None){return fail("reg-slider-thumb")}

    var tab_base=key("reg_tabs").id()<<8u64
    var lab_n=ui_internal::view_node_for_key(&b,key_of("tab_label",tab_base))
    if(lab_n is Option.None){return fail("reg-tab-label")};var Some(ln)=lab_n else return false
    var ltid=ui_internal::view_test_id(&b,ln)
    if(ltid is Option.None){return fail("reg-tab-label-id")};var Some(ltv)=ltid else return false
    if(!ltv.equals_with_len("reg_tab_label",13u)){return fail("reg-tab-label-id-value")}
    var cl_n=ui_internal::view_node_for_key(&b,key_of("tab_close",tab_base))
    if(cl_n is Option.None){return fail("reg-tab-close")};var Some(cn)=cl_n else return false
    var ctid=ui_internal::view_test_id(&b,cn)
    if(ctid is Option.None){return fail("reg-tab-close-id")};var Some(ctv)=ctid else return false
    if(!ctv.equals_with_len("reg_tab_close",13u)){return fail("reg-tab-close-id-value")}

    var nvr=ui_internal::layout_rect_for_key(&ls,key("reg_navbar_k"))
    if(nvr is Option.None){return fail("reg-navbar-rect")};var Some(nvrv)=nvr else return false
    if(!switch_close(nvrv.h,56.0f)){return fail("reg-navbar-height")}
    var ni_n=ui_internal::view_node_for_key(&b,key_of("nav_item",0u64))
    if(ni_n is Option.None){return fail("reg-nav-item")};var Some(nin)=ni_n else return false
    var nit=ui_internal::view_test_id(&b,nin)
    if(nit is Option.None){return fail("reg-nav-item-id")};var Some(nitv)=nit else return false
    if(!nitv.equals_with_len("reg_nav_home",12u)){return fail("reg-nav-item-id-value")}

    if(ui_internal::view_node_for_key(&b,key_of("page_num",(key("reg_pages").id()<<8u64)|0u64)) is Option.None){return fail("reg-page-first")}
    if(ui_internal::view_node_for_key(&b,key_of("page_num",(key("reg_pages").id()<<8u64)|19u64)) is Option.None){return fail("reg-page-last")}
    if(ui_internal::view_node_for_key(&b,key_of("page_gap_start",key("reg_pages").id())) is Option.None){return fail("reg-page-gap-start")}
    if(ui_internal::view_node_for_key(&b,key_of("page_gap_end",key("reg_pages").id())) is Option.None){return fail("reg-page-gap-end")}

    var divr=ui_internal::layout_rect_for_key(&ls,key_of("split_divider",key("reg_split").id()))
    if(divr is Option.None){return fail("reg-split-rect")};var Some(divrv)=divr else return false
    if(!switch_close(divrv.w,1.0f)){return fail("reg-split-gutter")}
    var divn=ui_internal::view_node_for_key(&b,key_of("split_divider",key("reg_split").id()))
    if(divn is Option.None){return fail("reg-split-node")};var Some(dn)=divn else return false
    var dtid=ui_internal::view_test_id(&b,dn)
    if(dtid is Option.None){return fail("reg-split-id")};var Some(dtv)=dtid else return false
    if(!dtv.equals_with_len("reg_split_id_divider",20u)){return fail("reg-split-id-value")}

    if(ui_internal::view_node_for_key(&b,key_of("avatar_text",key("reg_avatar").hash())) is Option.None){return fail("reg-avatar-monogram")}

    if(ui_internal::view_node_for_key(&b,key_of("badge_dot",key_of("reg_badge_dot",77u64).id())) is Option.None){return fail("reg-badge-dot")}
    var ibr=ui_internal::layout_rect_for_key(&ls,key("reg_ib24"))
    if(ibr is Option.None){return fail("reg-ib24-rect")};var Some(ibrv)=ibr else return false
    if(!switch_close(ibrv.w,24.0f) || !switch_close(ibrv.h,24.0f)){return fail("reg-ib24-size")}
    var ib36r=ui_internal::layout_rect_for_key(&ls,key("reg_ib36"))
    if(ib36r is Option.None){return fail("reg-ib36-rect")};var Some(ib36rv)=ib36r else return false
    if(!switch_close(ib36rv.w,36.0f) || !switch_close(ib36rv.h,36.0f)){return fail("reg-ib36-size")}
    var ib36n=ui_internal::view_node_for_key(&b,key("reg_ib36"))
    if(ib36n is Option.None){return fail("reg-ib36-node")};var Some(ib36nv)=ib36n else return false
    var ib36c=ui_internal::view_child_at(&b,ib36nv,0u32)
    if(ib36c is Option.None){return fail("reg-ib36-child")};var Some(ib36cv)=ib36c else return false
    var ib36ir=ui_internal::layout_rect(&ls,ib36cv)
    if(ib36ir is Option.None){return fail("reg-ib36-icon-rect")};var Some(ib36irv)=ib36ir else return false
    if(!switch_close(ib36irv.w,16.0f)){return fail("reg-ib36-glyph-16")}
    var btnlgr=ui_internal::layout_rect_for_key(&ls,key("reg_btn_lg"))
    if(btnlgr is Option.None){return fail("reg-btn-lg-rect")};var Some(btnlgrv)=btnlgr else return false
    // Lg follows the theme control token (40 px) so a form's action lines up
    // with its Lg fields.
    if(!switch_close(btnlgrv.h,40.0f)){return fail("reg-btn-lg-40")}
    if(ui_internal::view_node_for_key(&b,key_of("stat_unit",key("reg_stat_unit").id())) is Option.None){return fail("reg-stat-unit")}
    if(ui_internal::view_node_for_key(&b,key_of("leading_icon",key("reg_tf_icon").id())) is Option.None){return fail("reg-text-input-leading-icon")}
    var sw_min=100000.0f;var sw_max=0.0f;var si:size_t=0u
    while(si<3u){
        var sr=ui_internal::layout_rect_for_key(&ls,key_of("seg",((key("reg_seg_eq").id()<<8u64)|(si as u64))))
        if(sr is Option.None){return fail("reg-seg-rect")};var Some(srv)=sr else return false
        if(srv.w<sw_min){sw_min=srv.w};if(srv.w>sw_max){sw_max=srv.w};si=si+1u
    }
    if(sw_max-sw_min>0.75f){return fail("reg-seg-equal")}
    if(sw_min<50.0f){return fail("reg-seg-collapsed")}
    var ai:size_t=0u
    while(ai<3u){
        var ar=ui_internal::layout_rect_for_key(&ls,key_of("seg",((key("reg_seg_auto").id()<<8u64)|(ai as u64))))
        if(ar is Option.None){return fail("reg-seg-auto-rect")};var Some(arv)=ar else return false
        if(arv.w<20.0f){return fail("reg-seg-auto-collapsed")};ai=ai+1u
    }
    var s0r=ui_internal::layout_rect_for_key(&ls,key_of("status",((key("reg_status").id()<<8u64)|0u64)))
    var s1r=ui_internal::layout_rect_for_key(&ls,key_of("status",((key("reg_status").id()<<8u64)|1u64)))
    if(s0r is Option.None || s1r is Option.None){return fail("reg-status-rect")}
    var Some(s0rv)=s0r else return false;var Some(s1rv)=s1r else return false
    if(s1rv.x < 150.0f){return fail("reg-status-justify")}
    var sbr=ui_internal::layout_rect_for_key(&ls,key("reg_status"))
    if(sbr is Option.None){return fail("reg-status-bar-rect")};var Some(sbrv)=sbr else return false
    if(!switch_close(sbrv.h,28.0f)){return fail("reg-status-bar-height")}
    var pbr=ui_internal::layout_rect_for_key(&ls,key("reg_pb"))
    if(pbr is Option.None){return fail("reg-progress-rect")};var Some(pbrv)=pbr else return false
    if(!switch_close(pbrv.h,28.0f)){return fail("reg-progress-height")}
    var phr=ui_internal::layout_rect_for_key(&ls,key_of("progress_head",key("reg_pb").id()))
    if(phr is Option.None){return fail("reg-progress-head-rect")};var Some(phrv)=phr else return false
    if(!switch_close(phrv.h,16.0f)){return fail("reg-progress-head-height")}
    var alr=ui_internal::layout_rect_for_key(&ls,key("reg_alert"))
    if(alr is Option.None){return fail("reg-alert-rect")};var Some(alrv)=alr else return false
    if(alrv.h<36.0f || alrv.h>44.0f){return fail("reg-alert-height")}
    var calr=ui_internal::layout_rect_for_key(&ls,key("reg_callout"))
    if(calr is Option.None){return fail("reg-callout-rect")};var Some(calrv)=calr else return false
    if(calrv.h<70.0f || calrv.h>120.0f){return fail("reg-callout-height")}
    var tfsmr=ui_internal::layout_rect_for_key(&ls,key("reg_tf_sm"))
    if(tfsmr is Option.None){return fail("reg-tf-sm-rect")};var Some(tfsmrv)=tfsmr else return false
    if(!switch_close(tfsmrv.h,32.0f)){return fail("reg-tf-sm-height")}
    if(ui_internal::view_node_for_key(&b,key_of("label",key_of("reg_search",88u64).id())) is Option.Some){return fail("reg-search-visible-label")}
    var halor=ui_internal::layout_rect_for_key(&ls,key("reg_halo"))
    if(halor is Option.None){return fail("reg-ring-rect")};var Some(halorv)=halor else return false
    if(!switch_close(halorv.w,32.0f) || !switch_close(halorv.h,32.0f)){return fail("reg-ring-size")}
    var lkr=ui_internal::layout_rect_for_key(&ls,key("reg_link"))
    if(lkr is Option.None){return fail("reg-link-rect")};var Some(lkrv)=lkr else return false
    if(lkrv.h<27.0f){return fail("reg-link-large")}
    var dotr=ui_internal::layout_rect_for_key(&ls,key_of("badge_dot",key_of("reg_badge_dot",77u64).id()))
    var dotmr=ui_internal::layout_rect_for_key(&ls,key_of("badge_dot_mark",key_of("reg_badge_dot",77u64).id()))
    var dlblr=ui_internal::layout_rect_for_key(&ls,key_of("badge_label",key_of("reg_badge_dot",77u64).id()))
    if(dotr is Option.None || dotmr is Option.None || dlblr is Option.None){return fail("reg-badge-dot-rect")}
    var Some(dotbrv)=dotr else return false
    var Some(dotrv)=dotmr else return false;var Some(dlblrv)=dlblr else return false
    if(!switch_close(dotbrv.w,10.0f)){return fail("reg-badge-dot-box")}
    if(!switch_close(dlblrv.x-(dotrv.x+dotrv.w),6.0f)){return fail("reg-badge-dot-gap")}
    return true
}
// Regressions from the HTML-parity apps: a secure field longer than the string
// SSO buffer used to read freed heap (garbage glyphs), and there was no bordered
// on-surface button variant for secondary form actions.
func password_and_variant_checks() : bool {
    var b=ui_internal::new_view_builder(256u32,520.0f,480.0f);var root=ui_internal::view_root(&b)
    var col=b.column(key("pv_col"),Style.new().width(Dim.Fill()).gap(Space.SM));b.child(root,col)
    var secret=string_view("correct-horse-battery")
    var pf=password_field(&mut b,key("pv_secret"),TextInputProps.make("Password",secret,CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"password"))
    b.child(col,pf)
    var ob=button(&mut b,key("pv_outline"),ButtonProps.make("Continue with GitHub",CommandId.make(41u32),ButtonVariant.Outline,ControlSize.Lg));b.child(col,ob)
    var ls=ui_internal::new_layout_state(256u32);var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),520.0f,480.0f)
    var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var vk=key_of("value",key("pv_secret").id())
    var vn=ui_internal::view_node_for_key(&b,vk)
    if(vn is Option.None){return fail("pv-value-node")};var Some(vnv)=vn else return false
    var vt=ui_internal::view_text(&b,vnv)
    if(vt is Option.None){return fail("pv-value-text")};var Some(vtv)=vt else return false
    if(vtv.size()!=secret.size()*3u){return fail("pv-mask-length")}
    var i:size_t=0u
    while(i<vtv.size()) {
        var c=unsafe(vtv.data()[i]) as u8
        if(c!=0xE2u8 && c!=0x80u8 && c!=0xA2u8){return fail("pv-mask-bullet")}
        i=i+1u
    }
    var orr=ui_internal::layout_rect_for_key(&ls,key("pv_outline"))
    if(orr is Option.None){return fail("pv-outline-rect")};var Some(orr2)=orr else return false
    if(!switch_close(orr2.h,40.0f)){return fail("pv-outline-h40")}
    return true
}
func round_fix_checks() : bool {
    var b=ui_internal::new_view_builder(128u32,400.0f,400.0f);var root=ui_internal::view_root(&b)
    var col=b.column(key("rf_col"),Style.new().width(Dim.Fill()).gap(Space.None));b.child(root,col)
    var ibp=IconButtonProps.make(IconId.make(1u32),"Notifications",CommandId.make(1u32));ibp.notification=true;ibp.test_id="reg_notif"
    var ib=icon_button(&mut b,key("reg_notif"),ibp);b.child(col,ib)
    var sl=slider(&mut b,key("reg_sl_fmt"),SliderProps.make("Exposure",0.35f,-2.0f,2.0f,0.05f,CommandId.make(2u32),false,"reg_sl_fmt"));b.child(col,sl)
    var pill_items=vector<TabItem>();pill_items.push(TabItem.make("One",CommandId.make(3u32)));pill_items.push(TabItem.make("Two",CommandId.make(4u32)))
    var pt=tabs(&mut b,key("reg_pill"),TabsProps.make(0u32,pill_items.as_span(),"",TabVariant.Pill));b.child(col,pt)
    var dv=divider(&mut b,key("reg_div"),DividerProps.make(DividerAxis.Horizontal,false,"reg_div",60.0f));b.child(col,dv)
    var ls=ui_internal::new_layout_state(256u32);var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),400.0f,400.0f)
    var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    if(ui_internal::view_node_for_key(&b,key_of("ib_dot",key("reg_notif").id())) is Option.None){return fail("reg-notification-dot")}
    var tr=ui_internal::layout_rect_for_key(&ls,key_of("sl_thumb",key("reg_sl_fmt").id()))
    if(tr is Option.None){return fail("reg-thumb-rect")};var Some(trv)=tr else return false
    if(trv.w<14.0f){return fail("reg-thumb-size")}
    if(ui_internal::view_node_for_key(&b,key_of("tab_rule",key("reg_pill").id())) is Option.Some){return fail("reg-pill-rule")}
    var dlr=ui_internal::layout_rect_for_key(&ls,key_of("divider_line",key("reg_div").id()))
    if(dlr is Option.None){return fail("reg-divider-line")};var Some(dlrv)=dlr else return false
    if(dlrv.x<59.0f){return fail("reg-divider-inset")}
    return true
}
func table_padding_check() : bool {
    var b=ui_internal::new_view_builder(512u32,320.0f,240.0f);var root=ui_internal::view_root(&b)
    var cols=vector<DataColumn>();cols.push(DataColumn.make("name","Name",Dim.Px(200.0f)));cols.push(DataColumn.make("owner","Owner",Dim.Px(200.0f),TextAlign.End))
    var src=data_tests::BigTable{n:100000u64}
    var t=table_view(&mut b,key("reg_table"),&src,TableProps.make(cols.as_span(),CommandId.make(1u32),32.0f,32.0f,64.0f));b.child(root,t)
    var t2=table_view(&mut b,key_of("reg_table_noresize",77u64),&src,TableProps.make(cols.as_span(),CommandId.make(2u32),32.0f,32.0f,64.0f,0.0f,0.0f,0u32,2u32,SelectionMode.Single,"",false,"",false,false,"","",TABLE_NO_ROW,0.0f));b.child(root,t2)
    var ls=ui_internal::new_layout_state(256u32);var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),320.0f,240.0f)
    var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var hk=key_of("table_col",0u64);var ck=key_of("table_cell",0u64)
    var hn=ui_internal::view_node_for_key(&b,hk);var cn=ui_internal::view_node_for_key(&b,ck)
    if(hn is Option.None || cn is Option.None){return fail("reg-table-node")}
    var Some(hid)=hn else return false;var Some(cid)=cn else return false
    var hcr=ui_internal::layout_rect(&ls,hid);var ccr=ui_internal::layout_rect(&ls,cid)
    if(hcr is Option.None || ccr is Option.None){return fail("reg-table-cell-rect")}
    var Some(hcrv)=hcr else return false;var Some(ccrv)=ccr else return false
    var hch=ui_internal::view_child_at(&b,hid,0u32);var cch=ui_internal::view_child_at(&b,cid,0u32)
    if(hch is Option.None || cch is Option.None){return fail("reg-table-child")}
    var Some(hchi)=hch else return false;var Some(cchi)=cch else return false
    var htr=ui_internal::layout_rect(&ls,hchi);var ctr=ui_internal::layout_rect(&ls,cchi)
    if(htr is Option.None || ctr is Option.None){return fail("reg-table-text-rect")}
    var Some(htrv)=htr else return false;var Some(ctrv)=ctr else return false
    if(!switch_close(htrv.x-hcrv.x,16.0f)){return fail("reg-table-header-pad")}
    if(!switch_close(ctrv.x-ccrv.x,16.0f)){return fail("reg-table-cell-pad")}
    // Align.End column: the cell content hugs the right padding edge.
    var cn2=ui_internal::view_node_for_key(&b,key_of("table_cell",1u64))
    if(cn2 is Option.None){return fail("reg-table-end-node")};var Some(cid2)=cn2 else return false
    var ccr2=ui_internal::layout_rect(&ls,cid2);if(ccr2 is Option.None){return fail("reg-table-end-rect")};var Some(ccr2v)=ccr2 else return false
    var cch2=ui_internal::view_child_at(&b,cid2,0u32);if(cch2 is Option.None){return fail("reg-table-end-child")};var Some(cchi2)=cch2 else return false
    var ctr2=ui_internal::layout_rect(&ls,cchi2);if(ctr2 is Option.None){return fail("reg-table-end-text-rect")};var Some(ctr2v)=ctr2 else return false
    if(!switch_close((ccr2v.x+ccr2v.w)-(ctr2v.x+ctr2v.w),16.0f)){return fail("reg-table-cell-align-end")}
    if(ui_internal::view_node_for_key(&b,key_of("table_resize_line",(77u64<<16u64)|0u64)) is Option.Some){return fail("reg-table-resize-disabled")}
    return true
}
public func run() : bool {
    if(!password_and_variant_checks()){return false}
    if(!parity_fix_checks()){return false}
    if(!round_fix_checks()){return false}
    if(!table_padding_check()){return false}
    if(!icon_size_checks()){return false}
    if(!control_test_id_checks()){return false}
    if(!sidebar_test_id_checks()){return false}
    if(!wrapped_text_checks()){return false}
    if(!switch_layout_checks()){return false}
    if(!kbd_layout_checks()){return false}
    if(!catalog_snippets::check()){return false}
    if(!catalog_snippets::input_check()){return false}
    if(!catalog_snippets::forms_check()){return false}
    if(!catalog_snippets::overlay_check()){return false}
    if(!catalog_snippets::modal_check()){return false}
    if(!catalog_snippets::nav_check()){return false}
    if(!catalog_snippets::data_check()){return false}
    if(!meta_checks()){return false}
    if(!builder_checks()){return false}
    if(!command_checks()){return false}
    if(!control_checks()){return false}
    if(!semantics_checks()){return false}
    if(!gallery_page_check()){return false}
    if(!missing_checks()){return false}
    if(!gallery()){return false}
    if(!modal_gallery()){return false}
    if(!nav_gallery()){return false}
    if(!table_gallery()){return false}
    if(!tree_gallery()){return false}
    if(!feedback_gallery()){return false}
    if(!chart_gallery()){return false}
    if(!gallery_bounds_checks()){return false}
    return true
}
}

public namespace kit_tests {

// P4.6 modal-surface gallery: dialog/confirm + toast, and sheet + toast.
@direct_init
public struct DialogGalleryApp { var none : u8 }
impl Application for DialogGalleryApp {
    public func on_start(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame:&FrameInfo, b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var acts=vector<DialogAction>();acts.push(DialogAction.make("Cancel",CommandId.make(500u32),ButtonVariant.Ghost));acts.push(DialogAction.make("Delete",CommandId.make(501u32),ButtonVariant.Danger))
        var d=confirm_dialog(b,key("g_dialog"),DialogProps.make(true,"Delete item","This action cannot be undone.",acts.as_span(),CommandId.make(502u32),420.0f,140.0f,true,true,true));b.child(root,d.root);var body=b.text(key("g_dialog_body"),"Deleting this item removes it from every collection.",Style.new().width(Dim.Fill()).height(Dim.Px(44.0f)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(d.body,body)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev:&UiEvent, ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame:&FrameInfo, canvas:CanvasPaint, p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
@direct_init
public struct SheetGalleryApp { var none : u8 }
impl Application for SheetGalleryApp {
    public func on_start(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame:&FrameInfo, b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var acts=vector<DialogAction>();acts.push(DialogAction.make("Cancel",CommandId.make(510u32),ButtonVariant.Ghost));acts.push(DialogAction.make("Apply",CommandId.make(511u32),ButtonVariant.Primary))
        var s=sheet(b,key("g_sheet"),SheetProps.make(true,SheetSide.Bottom,360.0f,"Filters","Choose filters",acts.as_span(),CommandId.make(512u32),120.0f,true,true));b.child(root,s.root);var body_col=b.column(key("g_sheet_body_col"),Style.new().width(Dim.Fill()).gap(Space.None));b.child(s.body,body_col);var b1=b.text(key("g_sheet_body1"),"Status",Style.new().width(Dim.Fill()).height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(body_col,b1);var b2=b.text(key("g_sheet_body2"),"Owner",Style.new().width(Dim.Fill()).height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(body_col,b2);var b3=b.text(key("g_sheet_body3"),"Updated",Style.new().width(Dim.Fill()).height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(body_col,b3)
        var ts=vector<ToastData>();ts.push(ToastData.make("Saved","All changes saved",ToastTone.Success,"Undo",CommandId.make(514u32),CommandId.make(515u32),5000u32));ts.push(ToastData.make("Delete failed","Try again",ToastTone.Danger,"Retry",CommandId.make(516u32),CommandId.make(517u32),0u32));var th=toast_host(b,key("g_sheet_toasts"),ToastHostProps.make(ts.as_span(),3u32,OverlayPlacement.TopStart));b.child(root,th)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev:&UiEvent, ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame:&FrameInfo, canvas:CanvasPaint, p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func expected_modal_hash(name:string_view) : u64 {
    if(name.equals_with_len("dialog_light_1x.png",19u)){return 0xbdd56162d48b678bu64}
    if(name.equals_with_len("dialog_light_2x.png",19u)){return 0xdd679b4243744b6au64}
    if(name.equals_with_len("dialog_dark_1x.png",18u)){return 0x101773bf83f5f45fu64}
    if(name.equals_with_len("dialog_dark_2x.png",18u)){return 0xa19eae005dfbfbc0u64}
    if(name.equals_with_len("dialog_light_compact_1x.png",27u)){return 0x673abf47a4af4a73u64}
    if(name.equals_with_len("dialog_light_compact_2x.png",27u)){return 0xc45f14ff65666b5au64}
    if(name.equals_with_len("dialog_dark_compact_1x.png",26u)){return 0x0a20a62f6a8f6defu64}
    if(name.equals_with_len("dialog_dark_compact_2x.png",26u)){return 0x1dd6fd61e9c2e0e0u64}
    if(name.equals_with_len("sheet_light_1x.png",18u)){return 0xa90eb45c82fe4d4cu64}
    if(name.equals_with_len("sheet_light_2x.png",18u)){return 0x1fa59684d53c0815u64}
    if(name.equals_with_len("sheet_dark_1x.png",17u)){return 0xdc5cbd100c14cc0fu64}
    if(name.equals_with_len("sheet_dark_2x.png",17u)){return 0x94214d68bb6be793u64}
    if(name.equals_with_len("sheet_light_compact_1x.png",26u)){return 0xf85b17f047e3be14u64}
    if(name.equals_with_len("sheet_light_compact_2x.png",26u)){return 0xb325ea56984f9df1u64}
    if(name.equals_with_len("sheet_dark_compact_1x.png",25u)){return 0x7deb3668e8f576f3u64}
    if(name.equals_with_len("sheet_dark_compact_2x.png",25u)){return 0x66f0e46f6849cd2bu64}
    return 0u64
}
func render_modal_gallery(name:string_view,dark:bool,compact:bool,scale:float,update:bool,sheet_mode:bool) : bool {
    ui_internal::style_store_reset()
    var th=Theme.light();if(dark){th=Theme.dark()};if(compact){th.set_density(Density.Compact)}
    var o=Options.make();o.width=520;o.height=600;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark};o.theme_override=Option.Some<Theme>(th)
    var out=path::PathBuf.from("/tmp/modal_gallery.png");var dir=string("lang/tests/ui/fixtures/kit/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());if(update){out=expected}
    var shot=Result.Err<Screenshot,UiError>(UiError.make(ErrorCode.Internal,"modal"))
    if(sheet_mode){var app=SheetGalleryApp{none:0u8};shot=run_headless_shot(&mut app,o,out.as_view())}else{var app=DialogGalleryApp{none:0u8};shot=run_headless_shot(&mut app,o,out.as_view())}
    if(shot is Result.Err){return fail("modal-shot")};var Ok(s)=shot else return false;if(update){unsafe{printf("modal %s got=%llx\n",name.data(),s.hash)}}else if(s.hash!=expected_modal_hash(name)){unsafe{printf("modal %s got=%llx want=%llx\n",name.data(),s.hash,expected_modal_hash(name))};return fail("modal-golden")};return true
}
func modal_gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    if(!render_modal_gallery("dialog_light_1x.png",false,false,1.0f,up,false)){return false}
    if(!render_modal_gallery("dialog_light_2x.png",false,false,2.0f,up,false)){return false}
    if(!render_modal_gallery("dialog_dark_1x.png",true,false,1.0f,up,false)){return false}
    if(!render_modal_gallery("dialog_dark_2x.png",true,false,2.0f,up,false)){return false}
    if(!render_modal_gallery("dialog_light_compact_1x.png",false,true,1.0f,up,false)){return false}
    if(!render_modal_gallery("dialog_light_compact_2x.png",false,true,2.0f,up,false)){return false}
    if(!render_modal_gallery("dialog_dark_compact_1x.png",true,true,1.0f,up,false)){return false}
    if(!render_modal_gallery("dialog_dark_compact_2x.png",true,true,2.0f,up,false)){return false}
    if(!render_modal_gallery("sheet_light_1x.png",false,false,1.0f,up,true)){return false}
    if(!render_modal_gallery("sheet_light_2x.png",false,false,2.0f,up,true)){return false}
    if(!render_modal_gallery("sheet_dark_1x.png",true,false,1.0f,up,true)){return false}
    if(!render_modal_gallery("sheet_dark_2x.png",true,false,2.0f,up,true)){return false}
    if(!render_modal_gallery("sheet_light_compact_1x.png",false,true,1.0f,up,true)){return false}
    if(!render_modal_gallery("sheet_light_compact_2x.png",false,true,2.0f,up,true)){return false}
    if(!render_modal_gallery("sheet_dark_compact_1x.png",true,true,1.0f,up,true)){return false}
    if(!render_modal_gallery("sheet_dark_compact_2x.png",true,true,2.0f,up,true)){return false}
    return true
}

}

public namespace kit_tests {

// P4.7 responsive navigation gallery at 640/1024/1440.
@direct_init
public struct NavGalleryApp { var none:u8 }
impl Application for NavGalleryApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var sh=shell(b,key("navg_shell"),ShellProps.make("Workspace"));b.child(root,sh.root)
        var ni=vector<SidebarItem>();ni.push(SidebarItem.make("Home",CommandId.make(1000u32),true));ni.push(SidebarItem.make("Projects",CommandId.make(1001u32),false));ni.push(SidebarItem.make("Reports",CommandId.make(1002u32),false,true));var secs=vector<SidebarSection>();secs.push(SidebarSection.make("Main",ni.as_span()));var collapsed=frame.viewport.size.width<1024.0f;var side=sidebar(b,key("navg_side"),SidebarProps.make(collapsed,secs.as_span(),CommandId.make(1003u32)));b.child(sh.nav,side.root)
        var navs=vector<NavItem>();navs.push(NavItem.make("Home",CommandId.make(1010u32),true));navs.push(NavItem.make("Library",CommandId.make(1011u32),false));navs.push(NavItem.make("Settings",CommandId.make(1012u32),false));var nb=navbar(b,key("navg_nav"),NavbarProps.make("Workspace",navs.as_span()));b.child(sh.content,nb)
        var crumbs=vector<Crumb>();crumbs.push(Crumb.make("Home",CommandId.make(1020u32)));crumbs.push(Crumb.make("Projects",CommandId.make(1021u32)));crumbs.push(Crumb.make("Alpha",CommandId.make(1022u32)));crumbs.push(Crumb.make("Reports",CommandId.make(1023u32)));var maxc=4u32;if(frame.viewport.size.width<=640.0f){maxc=2u32}else if(frame.viewport.size.width<1024.0f){maxc=3u32};var bc=breadcrumb(b,key("navg_crumb"),BreadcrumbProps.make(crumbs.as_span(),maxc));b.child(sh.content,bc)
        var tabs_v=vector<TabItem>();tabs_v.push(TabItem.make("Overview",CommandId.make(1030u32),"12"));tabs_v.push(TabItem.make("Activity",CommandId.make(1031u32)));tabs_v.push(TabItem.make("Settings",CommandId.make(1032u32),"3"));var tb=tabs(b,key("navg_tabs"),TabsProps.make(0u32,tabs_v.as_span()));b.child(sh.content,tb)
        var cols=vector<GridTrack>();cols.push(GridTrack.Fr(1.0f));cols.push(GridTrack.Fr(1.0f));var rows=vector<GridTrack>();rows.push(GridTrack.Auto());var g=layout_grid(b,key("navg_grid"),GridProps.make(cols.as_span(),rows.as_span()));b.child(sh.content,g);var c1=card(b,key("navg_card1"),CardProps.make("Revenue"));b.child(g,c1);b.grid_cell(c1,0u16,0u16,1u16,1u16);var t1=b.text(key("navg_card1_text"),"$48,210",Style.new().height(Dim.Px(24.0f)).text(TextRole.H3));b.child(c1,t1);var c2=card(b,key("navg_card2"),CardProps.make("Users"));b.child(g,c2);b.grid_cell(c2,1u16,0u16,1u16,1u16);var t2=b.text(key("navg_card2_text"),"12,840",Style.new().height(Dim.Px(24.0f)).text(TextRole.H3));b.child(c2,t2)
        var ti=vector<ToolbarItem>();ti.push(ToolbarItem.make("Refresh",CommandId.make(1050u32)));ti.push(ToolbarItem.make("Export",CommandId.make(1051u32)));var tool=toolbar(b,key("navg_tool"),ToolbarProps.make(ti.as_span()));b.child(sh.content,tool)
        var pg=pagination(b,key("navg_page"),PaginationProps.make(2u32,20u32,CommandId.make(1060u32)));b.child(sh.content,pg)
        var si=vector<StatusItem>();si.push(StatusItem.make("Ready"));si.push(StatusItem.make("3 selected",ColorToken.Primary));var st=status_bar(b,key("navg_status"),StatusBarProps.make(si.as_span()));b.child(sh.footer,st)
        if(frame.viewport.size.width>=1024.0f){var aside1=b.text(key("navg_aside1"),"Details panel",Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(sh.aside,aside1);var aside2=b.text(key("navg_aside2"),"Related items",Style.new().height(Dim.Px(22.0f)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(sh.aside,aside2)}
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func expected_nav_hash(name:string_view) : u64 {
    if(name.equals_with_len("nav_640_light_1x.png",20u)){return 0xf51c80869354dfb8u64}
    if(name.equals_with_len("nav_640_light_2x.png",20u)){return 0x85c3ff191595e124u64}
    if(name.equals_with_len("nav_640_dark_1x.png",19u)){return 0x7548beef2b269ee5u64}
    if(name.equals_with_len("nav_640_dark_2x.png",19u)){return 0x1127aaa1eb1cf2b1u64}
    if(name.equals_with_len("nav_640_light_compact_1x.png",28u)){return 0xab38d5c69cbfdb4cu64}
    if(name.equals_with_len("nav_640_light_compact_2x.png",28u)){return 0x1d30ab3075b805b4u64}
    if(name.equals_with_len("nav_640_dark_compact_1x.png",27u)){return 0xb72d26841e4bd0a1u64}
    if(name.equals_with_len("nav_640_dark_compact_2x.png",27u)){return 0x39482d0d6a737541u64}
    if(name.equals_with_len("nav_1024_light_1x.png",21u)){return 0x4f5686fd0efacf3au64}
    if(name.equals_with_len("nav_1024_light_2x.png",21u)){return 0x503a0ea7e7b3c976u64}
    if(name.equals_with_len("nav_1024_dark_1x.png",20u)){return 0x40fbb1f3efede58cu64}
    if(name.equals_with_len("nav_1024_dark_2x.png",20u)){return 0xa8378c216feff6c3u64}
    if(name.equals_with_len("nav_1024_light_compact_1x.png",29u)){return 0xc4b4e99e91a4550au64}
    if(name.equals_with_len("nav_1024_light_compact_2x.png",29u)){return 0x03797657ef68d75eu64}
    if(name.equals_with_len("nav_1024_dark_compact_1x.png",28u)){return 0x5a3820d40778eb74u64}
    if(name.equals_with_len("nav_1024_dark_compact_2x.png",28u)){return 0xe44efdf24f04c9e3u64}
    if(name.equals_with_len("nav_1440_light_1x.png",21u)){return 0xe04c82872cba3426u64}
    if(name.equals_with_len("nav_1440_light_2x.png",21u)){return 0x4247763f1aa6fa72u64}
    if(name.equals_with_len("nav_1440_dark_1x.png",20u)){return 0x4a7b7f944c77918cu64}
    if(name.equals_with_len("nav_1440_dark_2x.png",20u)){return 0x7543e5cbb043524bu64}
    if(name.equals_with_len("nav_1440_light_compact_1x.png",29u)){return 0xfc6ef34633421ae2u64}
    if(name.equals_with_len("nav_1440_light_compact_2x.png",29u)){return 0x8d7f8aa6a7177a52u64}
    if(name.equals_with_len("nav_1440_dark_compact_1x.png",28u)){return 0xba033f8221053924u64}
    if(name.equals_with_len("nav_1440_dark_compact_2x.png",28u)){return 0x70d623f4d0647e07u64}
    return 0u64
}
func render_nav_gallery(name:string_view,width:i32,dark:bool,compact:bool,scale:float,update:bool) : bool {
    ui_internal::style_store_reset();var o=Options.make();o.width=width;o.height=720;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark};var th=Theme.light();if(dark){th=Theme.dark()};if(compact){th.set_density(Density.Compact)};o.theme_override=Option.Some<Theme>(th)
    var out=path::PathBuf.from("/tmp/nav_gallery.png");var dir=string("lang/tests/ui/fixtures/kit/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());if(update){out=expected};var app=NavGalleryApp{none:0u8};var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return fail("nav-shot")};var Ok(s)=shot else return false;if(update){unsafe{printf("nav %s got=%llx\n",name.data(),s.hash)}}else if(s.hash!=expected_nav_hash(name)){unsafe{printf("nav %s got=%llx\\n",name.data(),s.hash)};return fail("nav-golden")};return true
}
func nav_name(w:string_view,s:string_view) : string { var out=string("nav_");out.append_view(&w);out.append_view(&s);return out }
func nav_gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var widths=vector<i32>();widths.push(640);widths.push(1024);widths.push(1440);var wi:size_t=0u
    while(wi<widths.size()){var w=unsafe(widths.get_ptr(wi)[0]);var wname:string_view="640";if(w==1024){wname="1024"}else if(w==1440){wname="1440"}
        var n1=nav_name(wname,"_light_1x.png");if(!render_nav_gallery(n1.to_view(),w,false,false,1.0f,up)){return false}
        var n2=nav_name(wname,"_light_2x.png");if(!render_nav_gallery(n2.to_view(),w,false,false,2.0f,up)){return false}
        var n3=nav_name(wname,"_dark_1x.png");if(!render_nav_gallery(n3.to_view(),w,true,false,1.0f,up)){return false}
        var n4=nav_name(wname,"_dark_2x.png");if(!render_nav_gallery(n4.to_view(),w,true,false,2.0f,up)){return false}
        var n5=nav_name(wname,"_light_compact_1x.png");if(!render_nav_gallery(n5.to_view(),w,false,true,1.0f,up)){return false}
        var n6=nav_name(wname,"_light_compact_2x.png");if(!render_nav_gallery(n6.to_view(),w,false,true,2.0f,up)){return false}
        var n7=nav_name(wname,"_dark_compact_1x.png");if(!render_nav_gallery(n7.to_view(),w,true,true,1.0f,up)){return false}
        var n8=nav_name(wname,"_dark_compact_2x.png");if(!render_nav_gallery(n8.to_view(),w,true,true,2.0f,up)){return false}
        wi=wi+1u}
    return true
}

}

public namespace kit_tests {

// P4.8 100k table gallery, anchored at row 50k.
@direct_init
public struct TableGalleryApp { var source:data_tests::BigTable; var compact:bool }
impl Application for TableGalleryApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var row_h=32.0f;var head_h=32.0f;if(self.compact){row_h=32.0f;head_h=30.0f};var cols=vector<DataColumn>();cols.push(DataColumn.make("name","Name",Dim.Fill(),TextAlign.Start,true,true));cols.push(DataColumn.make("owner","Owner",Dim.Fill(),TextAlign.Start,false,false));cols.push(DataColumn.make("status","Status",Dim.Fill(),TextAlign.Start,false,false));var p=TableProps.make(cols.as_span(),CommandId.make(3000u32),row_h,head_h,360.0f,50000.0f*row_h,0.0f,50000u32,2u32,SelectionMode.Single,"name",false,"row",true,false,"");var t=table_view(b,key("g_table"),&self.source,p);b.child(root,t);return Result.Ok<NodeId,UiError>(root)}
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func expected_table_hash(name:string_view) : u64 {
    if(name.equals_with_len("table_light_1x.png",18u)){return 0x6ffc13b23ab85e89u64}
    if(name.equals_with_len("table_light_2x.png",18u)){return 0xdc1865ddbf15c23fu64}
    if(name.equals_with_len("table_light_compact_1x.png",26u)){return 0x193b78e25b30fdd9u64}
    if(name.equals_with_len("table_light_compact_2x.png",26u)){return 0x36b907371a789e3fu64}
    if(name.equals_with_len("table_dark_1x.png",17u)){return 0x848a70f19e130e41u64}
    if(name.equals_with_len("table_dark_2x.png",17u)){return 0xe1db26c326272961u64}
    if(name.equals_with_len("table_dark_compact_1x.png",25u)){return 0x974180749427593du64}
    if(name.equals_with_len("table_dark_compact_2x.png",25u)){return 0xc006b3e8cfb95961u64}
    return 0u64
}
func render_table_gallery(name:string_view,dark:bool,compact:bool,scale:float,update:bool) : bool {
    ui_internal::style_store_reset();var o=Options.make();o.width=900;o.height=420;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark};var th=Theme.light();if(dark){th=Theme.dark()};o.theme_override=Option.Some<Theme>(th);var out=path::PathBuf.from("/tmp/table_gallery.png");var dir=string("lang/tests/ui/fixtures/kit/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());if(update){out=expected};var app=TableGalleryApp{source:data_tests::BigTable{n:100000u64},compact:compact};var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return fail("table-shot")};var Ok(s)=shot else return false;if(update){unsafe{printf("table %s got=%llx\n",name.data(),s.hash)}}else if(s.hash!=expected_table_hash(name)){unsafe{printf("table %s got=%llx\n",name.data(),s.hash)};return fail("table-golden")};return true
}
func table_gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var names=vector<string_view>();names.push("table_light_1x.png");names.push("table_light_2x.png");names.push("table_dark_1x.png");names.push("table_dark_2x.png");names.push("table_light_compact_1x.png");names.push("table_light_compact_2x.png");names.push("table_dark_compact_1x.png");names.push("table_dark_compact_2x.png")
    var i:size_t=0u;while(i<names.size()){var n=unsafe(names.get_ptr(i)[0]);var dark_tag=string_view("dark");var compact_tag=string_view("compact");var two_tag=string_view("2x");var dark=n.contains(&dark_tag);var compact=n.contains(&compact_tag);var sc=1.0f;if(n.contains(&two_tag)){sc=2.0f};if(!render_table_gallery(n,dark,compact,sc,up)){return false};i=i+1u}
    return true
}

}

public namespace kit_tests {

// P4.8b tree gallery, expanded 100k flattened source.
@direct_init
public struct TreeGalleryApp { var source:data_tests::BigTree; var compact:bool }
impl Application for TreeGalleryApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var p=TreeProps.make(CommandId.make(5000u32),self.source.row_height,360.0f,0.0f,3u32,2u32,SelectionMode.Single);var t=tree_view(b,key("g_tree"),&self.source,p);b.child(root,t);return Result.Ok<NodeId,UiError>(root)}
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func expected_tree_hash(name:string_view) : u64 {
    if(name.equals_with_len("tree_light_1x.png",17u)){return 0x91ac5b5d129d33au64}
    if(name.equals_with_len("tree_light_2x.png",17u)){return 0x686a3ddaf91ed322u64}
    if(name.equals_with_len("tree_light_compact_1x.png",25u)){return 0x91ac5b5d129d33au64}
    if(name.equals_with_len("tree_light_compact_2x.png",25u)){return 0x686a3ddaf91ed322u64}
    if(name.equals_with_len("tree_dark_1x.png",16u)){return 0x5eca98b57da01036u64}
    if(name.equals_with_len("tree_dark_2x.png",16u)){return 0x532f84158661b9f3u64}
    if(name.equals_with_len("tree_dark_compact_1x.png",24u)){return 0x5eca98b57da01036u64}
    if(name.equals_with_len("tree_dark_compact_2x.png",24u)){return 0x532f84158661b9f3u64}
    return 0u64
}
func render_tree_gallery(name:string_view,dark:bool,compact:bool,scale:float,update:bool) : bool {
    ui_internal::style_store_reset();var o=Options.make();o.width=700;o.height=420;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark};var th=Theme.light();if(dark){th=Theme.dark()};o.theme_override=Option.Some<Theme>(th);var out=path::PathBuf.from("/tmp/tree_gallery.png");var dir=string("lang/tests/ui/fixtures/kit/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());if(update){out=expected};var rh=26.0f;if(compact){rh=26.0f};var app=TreeGalleryApp{source:data_tests::BigTree{n:100000u64,expanded_flag:true,row_height:rh},compact:compact};var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return fail("tree-shot")};var Ok(s)=shot else return false;if(update){unsafe{printf("tree %s got=%llx\n",name.data(),s.hash)}}else if(s.hash!=expected_tree_hash(name)){unsafe{printf("tree %s got=%llx\n",name.data(),s.hash)};return fail("tree-golden")};return true
}
func tree_gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var names=vector<string_view>();names.push("tree_light_1x.png");names.push("tree_light_2x.png");names.push("tree_dark_1x.png");names.push("tree_dark_2x.png");names.push("tree_light_compact_1x.png");names.push("tree_light_compact_2x.png");names.push("tree_dark_compact_1x.png");names.push("tree_dark_compact_2x.png")
    var i:size_t=0u;while(i<names.size()){var n=unsafe(names.get_ptr(i)[0]);var dt=string_view("dark");var ct=string_view("compact");var two=string_view("2x");var dark=n.contains(&dt);var compact=n.contains(&ct);var sc=1.0f;if(n.contains(&two)){sc=2.0f};if(!render_tree_gallery(n,dark,compact,sc,up)){return false};i=i+1u}
    return true
}

}

public namespace kit_tests {

// P4.10 feedback gallery: tones, variants, determinate/indeterminate progress,
// spinner, skeleton, stats, keyboard hints, status dots, empty/error states.
@direct_init
public struct FeedbackGalleryApp { var compact:bool }
impl Application for FeedbackGalleryApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var pad=Space.LG;var gap=Space.MD;if(self.compact){pad=Space.MD;gap=Space.SM}
        var col=b.column(key("feedback_gallery"),Style.new().width(Dim.Fill()).padding_all(pad).gap(gap));b.child(root,col)
        var r1=b.row(key("fb_alerts"),Style.new().width(Dim.Fill()).gap(Space.SM));var a1=alert(b,key_of("fb_alert_success",1u64),AlertProps.make("Saved",CommandId.make(8001u32),CommandId.make(8002u32),"All changes saved",FeedbackTone.Success,FeedbackVariant.Soft,ControlSize.Md,"✓","Undo"));b.child(r1,a1);var a2=alert(b,key_of("fb_alert_danger",2u64),AlertProps.make("Upload failed",CommandId.make(8003u32),CommandId.make(8004u32),"Check the file and try again",FeedbackTone.Danger,FeedbackVariant.Outline,ControlSize.Md,"!","Retry"));b.child(r1,a2);b.child(col,r1)
        var r2=b.row(key("fb_callouts"),Style.new().width(Dim.Fill()).gap(Space.SM));var c1=callout(b,key_of("fb_callout_info",3u64),CalloutProps.make("Tip","Use keyboard shortcuts to move faster",FeedbackTone.Info,FeedbackVariant.Soft,ControlSize.Md,"i"));b.child(r2,c1);var c2=callout(b,key_of("fb_callout_warning",4u64),CalloutProps.make("Careful","This action cannot be undone",FeedbackTone.Warning,FeedbackVariant.Outline,ControlSize.Md,"!"));b.child(r2,c2);b.child(col,r2)
        var r3=b.row(key("fb_progress"),Style.new().width(Dim.Fill()).gap(Space.LG).align_items(Align.Center));var p1=progress_bar(b,key_of("fb_progress_det",7u64),ProgressBarProps.make(64.0f,100.0f,false,"Upload","64%",true,FeedbackTone.Info,8.0f));b.child(r3,p1);var p2=progress_bar(b,key_of("fb_progress_ind",8u64),ProgressBarProps.make(0.0f,100.0f,true,"Syncing","",false,FeedbackTone.Success,8.0f));b.child(r3,p2);var sp=spinner(b,key_of("fb_spinner",9u64),SpinnerProps.make(24.0f,"Loading",FeedbackTone.Info,true));b.child(r3,sp);b.child(col,r3)
        var r4=b.row(key("fb_skeletons"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Center));var s1=skeleton(b,key_of("fb_skel_anim",10u64),SkeletonProps.make(160.0f,12.0f,Radius.SM,"",true));b.child(r4,s1);var s2=skeleton(b,key_of("fb_skel_static",11u64),SkeletonProps.make(120.0f,12.0f,Radius.SM,"",false));b.child(r4,s2);b.child(col,r4)
        var r5=b.row(key("fb_stats"),Style.new().width(Dim.Fill()).height(Dim.Px(76.0f)).gap(Space.XL));var st1=stat(b,key_of("fb_stat_rev",12u64),StatProps.make("Revenue","$42k","+12%",StatDeltaTone.Positive,ControlSize.Md));b.child(r5,st1);var st2=stat(b,key_of("fb_stat_churn",13u64),StatProps.make("Churn","2.4%","+0.3%",StatDeltaTone.Negative,ControlSize.Md));b.child(r5,st2);var st3=stat(b,key_of("fb_stat_users",14u64),StatProps.make("Users","12,480","flat",StatDeltaTone.Neutral,ControlSize.Md));b.child(r5,st3);b.child(col,r5)
        var r6=b.row(key("fb_status"),Style.new().width(Dim.Fill()).gap(Space.LG).align_items(Align.Center));var k1=kbd(b,key_of("fb_kbd",15u64),KbdProps.make("Ctrl + K"));b.child(r6,k1);var d1=status_dot(b,key_of("fb_dot_ok",16u64),StatusDotProps.make(FeedbackTone.Success,"Online"));b.child(r6,d1);var d2=status_dot(b,key_of("fb_dot_warn",17u64),StatusDotProps.make(FeedbackTone.Warning,"Degraded"));b.child(r6,d2);var d3=status_dot(b,key_of("fb_dot_danger",18u64),StatusDotProps.make(FeedbackTone.Danger,"Offline"));b.child(r6,d3);b.child(col,r6)
        var r7=b.row(key("fb_states"),Style.new().width(Dim.Fill()).gap(Space.MD));var e=empty_state(b,key_of("fb_empty",5u64),EmptyStateProps.make("No results",CommandId.make(8005u32),"Try another search","○","Reset"));b.child(r7,e);var x=error_state(b,key_of("fb_error",6u64),ErrorStateProps.make("Request failed",CommandId.make(8006u32),"Check your connection","HTTP 503","Retry"));b.child(r7,x);b.child(col,r7)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func expected_feedback_hash(name:string_view) : u64 {
    if(name.equals_with_len("feedback_light_1x.png",21u)){return 0x64a3bbf212490f92u64}
    if(name.equals_with_len("feedback_light_2x.png",21u)){return 0x52913491706c594bu64}
    if(name.equals_with_len("feedback_light_compact_1x.png",29u)){return 0x2c83d1b9faff40c2u64}
    if(name.equals_with_len("feedback_light_compact_2x.png",29u)){return 0xa41c25c14417b46fu64}
    if(name.equals_with_len("feedback_dark_1x.png",20u)){return 0x5c62ca5b65685eebu64}
    if(name.equals_with_len("feedback_dark_2x.png",20u)){return 0xed3139c3857f3dbbu64}
    if(name.equals_with_len("feedback_dark_compact_1x.png",28u)){return 0x6f4455fdc97d3373u64}
    if(name.equals_with_len("feedback_dark_compact_2x.png",28u)){return 0xc4cce7855c46b1a7u64}
    return 0u64
}
func render_feedback_gallery(name:string_view,dark:bool,compact:bool,scale:float,update:bool) : bool {
    ui_internal::style_store_reset();var o=Options.make();o.width=900;o.height=820;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark};var th=Theme.light();if(dark){th=Theme.dark()};o.theme_override=Option.Some<Theme>(th);var out=path::PathBuf.from("/tmp/feedback_gallery.png");var dir=string("lang/tests/ui/fixtures/kit/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());if(update){out=expected};var app=FeedbackGalleryApp{compact:compact};var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return fail("feedback-shot")};var Ok(s)=shot else return false;if(update){unsafe{printf("feedback %s got=%llx\n",name.data(),s.hash)}}else if(s.hash!=expected_feedback_hash(name)){unsafe{printf("feedback %s got=%llx\n",name.data(),s.hash)};return fail("feedback-golden")};return true
}
func feedback_gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var names=vector<string_view>();names.push("feedback_light_1x.png");names.push("feedback_light_2x.png");names.push("feedback_dark_1x.png");names.push("feedback_dark_2x.png");names.push("feedback_light_compact_1x.png");names.push("feedback_light_compact_2x.png");names.push("feedback_dark_compact_1x.png");names.push("feedback_dark_compact_2x.png")
    var i:size_t=0u;while(i<names.size()){var n=unsafe(names.get_ptr(i)[0]);var dt=string_view("dark");var ct=string_view("compact");var two=string_view("2x");var dark=n.contains(&dt);var compact=n.contains(&ct);var sc=1.0f;if(n.contains(&two)){sc=2.0f};if(!render_feedback_gallery(n,dark,compact,sc,up)){return false};i=i+1u}
    return true
}

}

public namespace kit_tests {

// P4.12 chart gallery: all chart kinds plus loading/empty/error.
func cg_points(n:size_t,phase:float) : vector<ChartPoint> {
    var v=vector<ChartPoint>();var i:size_t=0u
    while(i<n){var x=i as float;var y=45.0f+((i%17u) as float)*2.0f+phase;v.push(ChartPoint.make(x,y));i=i+1u}
    return v
}
func cg_line() : Chart { var c=Chart.make(ChartKind.Line,"",150.0f);c.show_legend=true;c.add_series(ChartSeries.make("Web",cg_points(24u,0.0f),ColorToken.Chart1));c.add_series(ChartSeries.make("API",cg_points(24u,8.0f),ColorToken.Chart2));return c }
func cg_area() : Chart { var c=Chart.make(ChartKind.Area,"",150.0f);c.show_legend=false;c.add_series(ChartSeries.make("Requests",cg_points(24u,0.0f),ColorToken.Chart1));return c }
func cg_bar() : Chart { var c=Chart.make(ChartKind.Bar,"",150.0f);c.labels.push("Web");c.labels.push("API");c.labels.push("Data");var a=vector<ChartPoint>();a.push(ChartPoint.make(0.0f,40.0f));a.push(ChartPoint.make(1.0f,65.0f));a.push(ChartPoint.make(2.0f,30.0f));c.add_series(ChartSeries.make("Now",a,ColorToken.Chart1));var b=vector<ChartPoint>();b.push(ChartPoint.make(0.0f,22.0f));b.push(ChartPoint.make(1.0f,28.0f));b.push(ChartPoint.make(2.0f,18.0f));c.add_series(ChartSeries.make("Prev",b,ColorToken.Chart2));return c }
func cg_stack() : Chart { var c=cg_bar();c.bar_mode=ChartBarMode.Stacked;return c }
func cg_scatter() : Chart { var c=Chart.make(ChartKind.Scatter,"",150.0f);c.add_series(ChartSeries.make("Samples",cg_points(36u,0.0f),ColorToken.Chart4));return c }
func cg_pie() : Chart { var c=Chart.make(ChartKind.Pie,"",150.0f);c.labels.push("Web");c.labels.push("API");c.labels.push("Data");c.values.push(50.0f);c.values.push(30.0f);c.values.push(20.0f);return c }
func cg_donut() : Chart { var c=Chart.make(ChartKind.Donut,"",150.0f);c.labels.push("Web");c.labels.push("API");c.labels.push("Data");c.values.push(45.0f);c.values.push(35.0f);c.values.push(20.0f);return c }
func cg_heat() : Chart { var c=Chart.make(ChartKind.Heatmap,"",150.0f);c.rows=3u32;c.cols=6u32;var i:u32=0u32;while(i<18u32){c.values.push((i*7u32%13u32) as float);i=i+1u32};return c }
func cg_load() : Chart { var c=Chart.make(ChartKind.Line,"",150.0f);c.state=ChartState.Loading;return c }
func cg_empty() : Chart { var c=Chart.make(ChartKind.Bar,"",150.0f);c.state=ChartState.Empty;return c }
func cg_error() : Chart { var c=Chart.make(ChartKind.Line,"",150.0f);c.state=ChartState.Error;c.error_text="Chart unavailable";return c }
func cg_card(b:&mut ViewBuilder,row:NodeId,idx:u32,label:string_view,c:&Chart) {
    var card=b.column(key_of("chart_card",idx as u64),Style.new().width(Dim.Fill()).padding_all(Space.SM).gap(Space.XS).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.MD))
    var lt=b.text(key_of("chart_label",idx as u64),label,Style.new().text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(card,lt)
    var cv=chart_view(b,key_of("gchart",idx as u64),c);b.child(card,cv);b.child(row,card)
}
@direct_init
public struct ChartGalleryApp {
    var compact:bool;var line:Chart;var area:Chart;var bar:Chart;var stack:Chart;var scatter:Chart
    var pie:Chart;var donut:Chart;var heat:Chart;var loading:Chart;var empty:Chart;var error:Chart
}
impl Application for ChartGalleryApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var pad=Space.LG;var gap=Space.MD;if(self.compact){gap=Space.SM}
        var col=b.column(key("chart_gallery"),Style.new().width(Dim.Fill()).padding_all(pad).gap(gap));b.child(root,col)
        var title=b.text(key("chart_gallery_title"),"Charts v1",Style.new().height(Dim.Px(40.0f)).text(TextRole.H2).foreground(ColorToken.OnSurface));b.child(col,title)
        var r0=b.row(key("chart_row0"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Start));cg_card(b,r0,0u32,"Line",&self.line);cg_card(b,r0,1u32,"Area",&self.area);cg_card(b,r0,2u32,"Bar grouped",&self.bar);b.child(col,r0)
        var r1=b.row(key("chart_row1"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Start));cg_card(b,r1,3u32,"Bar stacked",&self.stack);cg_card(b,r1,4u32,"Scatter",&self.scatter);cg_card(b,r1,5u32,"Pie",&self.pie);b.child(col,r1)
        var r2=b.row(key("chart_row2"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Start));cg_card(b,r2,6u32,"Donut",&self.donut);cg_card(b,r2,7u32,"Heatmap",&self.heat);cg_card(b,r2,8u32,"Loading",&self.loading);b.child(col,r2)
        var r3=b.row(key("chart_row3"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Start));cg_card(b,r3,9u32,"Empty",&self.empty);cg_card(b,r3,10u32,"Error",&self.error);b.child(col,r3)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{
        if(canvas.key.equals_key(key_of("plot",key_of("gchart",0u64).id()))){chart_paint(&self.line,canvas,p)}
        else if(canvas.key.equals_key(key_of("plot",key_of("gchart",1u64).id()))){chart_paint(&self.area,canvas,p)}
        else if(canvas.key.equals_key(key_of("plot",key_of("gchart",2u64).id()))){chart_paint(&self.bar,canvas,p)}
        else if(canvas.key.equals_key(key_of("plot",key_of("gchart",3u64).id()))){chart_paint(&self.stack,canvas,p)}
        else if(canvas.key.equals_key(key_of("plot",key_of("gchart",4u64).id()))){chart_paint(&self.scatter,canvas,p)}
        else if(canvas.key.equals_key(key_of("plot",key_of("gchart",5u64).id()))){chart_paint(&self.pie,canvas,p)}
        else if(canvas.key.equals_key(key_of("plot",key_of("gchart",6u64).id()))){chart_paint(&self.donut,canvas,p)}
        else if(canvas.key.equals_key(key_of("plot",key_of("gchart",7u64).id()))){chart_paint(&self.heat,canvas,p)}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func expected_chart_hash_llvm(name:string_view) : u64 {
    if(name.equals_with_len("chart_light_1x.png",18u)){return 0x02aee0ceec9575ecu64}
    if(name.equals_with_len("chart_light_2x.png",18u)){return 0x5216b97ab1572697u64}
    if(name.equals_with_len("chart_dark_1x.png",17u)){return 0x12546ba1ff16c979u64}
    if(name.equals_with_len("chart_dark_2x.png",17u)){return 0xbd1d002dfbc8362bu64}
    if(name.equals_with_len("chart_hc_1x.png",15u)){return 0x654eeecf3e2cdff6u64}
    if(name.equals_with_len("chart_hc_2x.png",15u)){return 0x5bd58ac09aac3774u64}
    if(name.equals_with_len("chart_light_compact_1x.png",26u)){return 0x00d5b472d463f5ecu64}
    if(name.equals_with_len("chart_light_compact_2x.png",26u)){return 0x8fae0c437e484a97u64}
    if(name.equals_with_len("chart_dark_compact_1x.png",25u)){return 0xea33fd24cc97e179u64}
    if(name.equals_with_len("chart_dark_compact_2x.png",25u)){return 0x628ed3db7762762bu64}
    if(name.equals_with_len("chart_hc_compact_1x.png",23u)){return 0x51feefc76dee5ff6u64}
    if(name.equals_with_len("chart_hc_compact_2x.png",23u)){return 0x5aacfcb99462b774u64}
    return 0u64
}
func expected_chart_hash(name:string_view) : u64 {
    var llvm=false;comptime if(intrinsics::get_backend_name() == "LLVM") { llvm=true };if(llvm){return expected_chart_hash_llvm(name)}
    if(name.equals_with_len("chart_light_1x.png",18u)){return 0x19160e787d026296u64}
    if(name.equals_with_len("chart_light_2x.png",18u)){return 0x7f9cb5c34e749921u64}
    if(name.equals_with_len("chart_dark_1x.png",17u)){return 0xe7d11519e7f54fb9u64}
    if(name.equals_with_len("chart_dark_2x.png",17u)){return 0x43883b33ac376b6bu64}
    if(name.equals_with_len("chart_hc_1x.png",15u)){return 0xf98ea8998b47c2f9u64}
    if(name.equals_with_len("chart_hc_2x.png",15u)){return 0xab1449b60040e74au64}
    if(name.equals_with_len("chart_light_compact_1x.png",26u)){return 0xca08d9092d1ac996u64}
    if(name.equals_with_len("chart_light_compact_2x.png",26u)){return 0x67a09b5d51956d21u64}
    if(name.equals_with_len("chart_dark_compact_1x.png",25u)){return 0xa1181db2fdcc39b9u64}
    if(name.equals_with_len("chart_dark_compact_2x.png",25u)){return 0xa6e00d8532fbab6bu64}
    if(name.equals_with_len("chart_hc_compact_1x.png",23u)){return 0xec4fc17ec4522f9u64}
    if(name.equals_with_len("chart_hc_compact_2x.png",23u)){return 0x7495cf06356c674au64}
    return 0u64
}
func render_chart_gallery(name:string_view,dark:bool,hc:bool,compact:bool,scale:float,update:bool) : bool {
    ui_internal::style_store_reset();var o=Options.make();o.width=1200;o.height=1120;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark}else if(hc){o.theme=ThemeMode.HighContrast};var th=Theme.light();if(dark){th=Theme.dark()}else if(hc){th=Theme.high_contrast()};o.theme_override=Option.Some<Theme>(th);var out=path::PathBuf.from("/tmp/chart_gallery.png");var dir=string("lang/tests/ui/fixtures/kit/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());if(update){out=expected};var app=ChartGalleryApp{compact:compact,line:cg_line(),area:cg_area(),bar:cg_bar(),stack:cg_stack(),scatter:cg_scatter(),pie:cg_pie(),donut:cg_donut(),heat:cg_heat(),loading:cg_load(),empty:cg_empty(),error:cg_error()};var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return fail("chart-shot")};var Ok(s)=shot else return false;if(update){unsafe{printf("chart %s got=%llx\n",name.data(),s.hash)}}else if(s.hash!=expected_chart_hash(name)){unsafe{printf("chart %s got=%llx\n",name.data(),s.hash)};return fail("chart-golden")};return true
}
func chart_gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var names=vector<string_view>();names.push("chart_light_1x.png");names.push("chart_light_2x.png");names.push("chart_dark_1x.png");names.push("chart_dark_2x.png");names.push("chart_hc_1x.png");names.push("chart_hc_2x.png");names.push("chart_light_compact_1x.png");names.push("chart_light_compact_2x.png");names.push("chart_dark_compact_1x.png");names.push("chart_dark_compact_2x.png");names.push("chart_hc_compact_1x.png");names.push("chart_hc_compact_2x.png")
    var i:size_t=0u;while(i<names.size()){var n=unsafe(names.get_ptr(i)[0]);var dt=string_view("dark");var ht=string_view("hc");var ct=string_view("compact");var two=string_view("2x");var dark=n.contains(&dt);var hc=n.contains(&ht);var compact=n.contains(&ct);var sc=1.0f;if(n.contains(&two)){sc=2.0f};if(!render_chart_gallery(n,dark,hc,compact,sc,up)){return false};i=i+1u}
    return true
}

}

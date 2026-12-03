// P4.1 compile-checked equivalents of the catalog examples.
using std::Result;
using std::Unit;
using std::string_view;
using std::vector;

public namespace catalog_snippets {
public func badge_primary(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var n=badge(b,key("example_badge_primary"),BadgeProps.make("New",BadgeTone.Primary));b.child(parent,n);return Result.Ok<NodeId,UiError>(n)
}
public func badge_danger(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var n=badge(b,key("example_badge_danger"),BadgeProps.make("Error",BadgeTone.Danger,BadgeSize.Sm));b.child(parent,n);return Result.Ok<NodeId,UiError>(n)
}
public func divider_horizontal(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var n=divider(b,key("example_divider_h"),DividerProps.make());b.child(parent,n);return Result.Ok<NodeId,UiError>(n)
}
public func divider_vertical(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var n=divider(b,key("example_divider_v"),DividerProps.make(DividerAxis.Vertical));b.child(parent,n);return Result.Ok<NodeId,UiError>(n)
}
public func card_basic(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var c=card(b,key("example_card"),CardProps.make("Account"));var t=b.text(key("example_card_text"),"Ada",Style.new().text(TextRole.Body));b.child(c,t);b.child(parent,c);return Result.Ok<NodeId,UiError>(c)
}
public func card_compact(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var c=card(b,key("example_card_compact"),CardProps.make("",Space.MD,Elevation.Medium));b.child(parent,c);return Result.Ok<NodeId,UiError>(c)
}
public func check() : bool {
    var b=ui_internal::new_view_builder(512u32,320.0f,200.0f);var root=ui_internal::view_root(&b)
    var col=b.column(key("examples"),Style.new().gap(Space.SM));b.child(root,col)
    var _1=badge_primary(&mut b,col);var _2=badge_danger(&mut b,col)
    var _3=divider_horizontal(&mut b,col);var _4=divider_vertical(&mut b,col)
    var _5=card_basic(&mut b,col);var _6=card_compact(&mut b,col)
    var _7=kit_text(&mut b,key("ex_text"),TextProps.make("Text"));b.child(col,_7)
    var _8=heading(&mut b,key("ex_heading"),HeadingProps.make("Heading"));b.child(col,_8)
    var _9=label(&mut b,key("ex_label"),LabelProps.make("Label"));b.child(col,_9)
    var _10=icon(&mut b,key("ex_icon"),IconProps.make(IconId.make(1u32),"Icon"));b.child(col,_10)
    var _11=kit_image(&mut b,key("ex_image"),ImageProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Image"));b.child(col,_11)
    var _12=avatar(&mut b,key("ex_avatar"),AvatarProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Avatar"));b.child(col,_12)
    var _13=spacer(&mut b,key("ex_spacer"),SpacerProps.make());b.child(col,_13)
    var _14=surface(&mut b,key("ex_surface"),SurfaceProps.make());b.child(col,_14)
    var _15=skeleton(&mut b,key("ex_skeleton"),SkeletonProps.make());b.child(col,_15)
    var _16=link(&mut b,key("ex_link"),LinkProps.make("Link","#docs"));b.child(col,_16)
    var _17=code(&mut b,key("ex_code"),CodeProps.make("fn()"));b.child(col,_17)
    var _18=button(&mut b,key("ex_button"),ButtonProps.make("Save",CommandId.make(1u32),ButtonVariant.Primary));b.child(col,_18)
    var _19=icon_button(&mut b,key("ex_icon_button"),IconButtonProps.make(IconId.make(1u32),"Settings",CommandId.make(2u32)));b.child(col,_19)
    var _20=toggle(&mut b,key("ex_toggle"),ToggleProps.make("Toggle",CommandId.make(3u32),true));b.child(col,_20)
    var _21=checkbox(&mut b,key("ex_check"),CheckboxProps.make("Check",CommandId.make(4u32),true));b.child(col,_21)
    var _22=radio(&mut b,key("ex_radio"),RadioProps.make("Radio",CommandId.make(5u32),true));b.child(col,_22)
    var _23=switch_control(&mut b,key("ex_switch"),SwitchProps.make("Switch",CommandId.make(6u32),true));b.child(col,_23)
    var o=vector<string_view>();o.push("A");o.push("B")
    var _24=radio_group(&mut b,key("ex_rg"),RadioGroupProps.make("Group",o.as_span(),0u32,CommandId.make(10u32)));b.child(col,_24)
    var _25=segmented_control(&mut b,key("ex_seg"),SegmentedControlProps.make(o.as_span(),0u32,CommandId.make(20u32)));b.child(col,_25)
    var _26=toggle_group(&mut b,key("ex_tg"),ToggleGroupProps.make(o.as_span(),1u32,CommandId.make(30u32)));b.child(col,_26)
    var _27=slider(&mut b,key("ex_slider"),SliderProps.make("Value",40.0f,0.0f,100.0f,5.0f,CommandId.make(40u32)));b.child(col,_27)
    return ui_internal::view_diagnostic_count(&b)==0u32
}
public func input_check() : bool {
    var b=ui_internal::new_view_builder(512u32,360.0f,800.0f);var root=ui_internal::view_root(&b)
    var col=b.column(key("input_examples"),Style.new().gap(Space.SM));b.child(root,col)
    var _1=text_input(&mut b,key("ex_input"),TextInputProps.make("Name","Ada",CommandId.make(50u32),CommandId.make(51u32),CommandId.make(52u32),"Type your name","Hint"));b.child(col,_1)
    var _2=text_area(&mut b,key("ex_area"),TextInputProps.make("Notes","Line one\nLine two",CommandId.make(53u32),CommandId.make(54u32),CommandId.make(0u32)),3u32);b.child(col,_2)
    var _3=search_field(&mut b,key("ex_search"),TextInputProps.make("Search","chemical",CommandId.make(55u32),CommandId.make(56u32),CommandId.make(57u32),"Search"));b.child(col,_3)
    var _4=password_field(&mut b,key("ex_password"),TextInputProps.make("Password","hunter2",CommandId.make(58u32),CommandId.make(59u32),CommandId.make(0u32),"Password"));b.child(col,_4)
    var _5=number_field(&mut b,key("ex_number"),NumberFieldProps.make(TextInputProps.make("Count","42",CommandId.make(60u32),CommandId.make(61u32),CommandId.make(0u32),"0"),0.0f,100.0f,1.0f));b.child(col,_5)
    return ui_internal::view_diagnostic_count(&b)==0u32
}
public func overlay_check() : bool {
    var b=ui_internal::new_view_builder(512u32,420.0f,600.0f);var root=ui_internal::view_root(&b)
    var a=button(&mut b,key("ex_overlay_anchor"),ButtonProps.make("Anchor",CommandId.make(70u32)));b.child(root,a)
    var items=vector<MenuEntry>();items.push(MenuEntry.Item(MenuItemProps.make("Open",CommandId.make(71u32),"Ctrl+O")));items.push(MenuEntry.Separator())
    var m=menu(&mut b,key("ex_menu"),MenuProps.make(a,true,items.as_span(),CommandId.make(72u32),0u32));b.child(root,m)
    var p=popover(&mut b,key("ex_popover"),PopoverProps.make(a,true,CommandId.make(73u32)));b.child(root,p)
    var t=tooltip(&mut b,key("ex_tooltip"),TooltipProps.make(a,true,"Tip"));b.child(root,t)
    var pc=vector<PaletteCommand>();pc.push(PaletteCommand.make("Open file",CommandId.make(74u32),"File","Ctrl+O"))
    var pal=command_palette(&mut b,key("ex_palette"),CommandPaletteProps.make(true,"file",pc.as_span(),a));b.child(root,pal)
    return ui_internal::view_diagnostic_count(&b)==0u32
}

public func modal_check() : bool {
    var b=ui_internal::new_view_builder(512u32,520.0f,600.0f);var root=ui_internal::view_root(&b)
    var acts=vector<DialogAction>();acts.push(DialogAction.make("Cancel",CommandId.make(80u32)));acts.push(DialogAction.make("Delete",CommandId.make(81u32),ButtonVariant.Danger))
    var d=confirm_dialog(&mut b,key("ex_dialog"),DialogProps.make(true,"Delete","Cannot undo",acts.as_span(),CommandId.make(82u32)));b.child(root,d.root)
    var sh=sheet(&mut b,key("ex_sheet"),SheetProps.make(true,SheetSide.Bottom,180.0f,"Details","",acts.as_span(),CommandId.make(83u32)));b.child(root,sh.root)
    var ts=vector<ToastData>();ts.push(ToastData.make("Saved","",ToastTone.Success,"",CommandId.make(0u32),CommandId.make(84u32),1000u32));var th=toast_host(&mut b,key("ex_toasts"),ToastHostProps.make(ts.as_span(),3u32));b.child(root,th)
    var sc=scrim(&mut b,key("ex_scrim"),true);b.child(root,sc)
    return ui_internal::view_diagnostic_count(&b)==0u32
}

public func nav_check() : bool {
    var b=ui_internal::new_view_builder(512u32,1024.0f,700.0f);var root=ui_internal::view_root(&b)
    var cols=vector<GridTrack>();cols.push(GridTrack.Fr(1.0f));cols.push(GridTrack.Fr(1.0f));var rows=vector<GridTrack>();rows.push(GridTrack.Auto());var g=layout_grid(&mut b,key("ex_grid"),GridProps.make(cols.as_span(),rows.as_span()));b.child(root,g)
    var wr=layout_wrap(&mut b,key("ex_wrap"),WrapProps.make());b.child(root,wr)
    var sp=split_pane(&mut b,key("ex_split"),SplitPaneProps.make(SplitAxis.Horizontal,0.5f,CommandId.make(90u32)));b.child(root,sp.root)
    var items=vector<SidebarItem>();items.push(SidebarItem.make("Home",CommandId.make(91u32),true));var secs=vector<SidebarSection>();secs.push(SidebarSection.make("Main",items.as_span()));var sh=sidebar(&mut b,key("ex_sidebar"),SidebarProps.make(false,secs.as_span(),CommandId.make(92u32)));b.child(root,sh.root)
    var shell_h=shell(&mut b,key("ex_shell"),ShellProps.make("App"));b.child(root,shell_h.root)
    var tabs_v=vector<TabItem>();tabs_v.push(TabItem.make("Overview",CommandId.make(93u32)));var tb=tabs(&mut b,key("ex_tabs"),TabsProps.make(0u32,tabs_v.as_span()));b.child(root,tb)
    var navs=vector<NavItem>();navs.push(NavItem.make("Home",CommandId.make(94u32),true));var nb=navbar(&mut b,key("ex_navbar"),NavbarProps.make("App",navs.as_span()));b.child(root,nb)
    var crumbs=vector<Crumb>();crumbs.push(Crumb.make("Home",CommandId.make(95u32)));var bc=breadcrumb(&mut b,key("ex_crumb"),BreadcrumbProps.make(crumbs.as_span()));b.child(root,bc)
    var pg=pagination(&mut b,key("ex_page"),PaginationProps.make(0u32,5u32,CommandId.make(96u32)));b.child(root,pg)
    var tools=vector<ToolbarItem>();tools.push(ToolbarItem.make("Save",CommandId.make(97u32)));var tool=toolbar(&mut b,key("ex_toolbar"),ToolbarProps.make(tools.as_span()));b.child(root,tool)
    var stats=vector<StatusItem>();stats.push(StatusItem.make("Ready"));var st=status_bar(&mut b,key("ex_status"),StatusBarProps.make(stats.as_span()));b.child(root,st)
    return ui_internal::view_diagnostic_count(&b)==0u32
}

public struct SnippetSource { var n:size_t }
impl ItemSource for SnippetSource {
    func count(&self):size_t{return self.n}
    func key(&self,index:size_t):Key{return key_of("snippet_row",index as u64)}
    func item(&self,b:&mut ViewBuilder,index:size_t):NodeId{var t=b.text(key_of("snippet_text",index as u64),"Row",Style.new().height(Dim.Px(20.0f)));return t}
    func extent(&self,index:size_t):float{return 28.0f}
}
public struct SnippetTable { var n:size_t }
impl TableSource for SnippetTable {
    func count(&self):size_t{return self.n}
    func row_key(&self,index:size_t):Key{return key_of("snippet_trow",index as u64)}
    func row_extent(&self,index:size_t):float{return 32.0f}
    func cell(&self,b:&mut ViewBuilder,row:size_t,col:string_view):NodeId{return b.text(key_of("snippet_cell",row as u64),"R",Style.new().height(Dim.Px(18.0f)))}
    func sort(&mut self,spec:SortSpec){ }
    func filter(&mut self,query:string_view){ }
}
public func feedback_check() : bool {
    var b=ui_internal::new_view_builder(512u32,900.0f,900.0f);var root=ui_internal::view_root(&b)
    var col=b.column(key("feedback_examples"),Style.new().gap(Space.SM));b.child(root,col)
    var _1=alert(&mut b,key("ex_alert"),AlertProps.make("Saved",CommandId.make(100u32),CommandId.make(101u32),"All changes saved",FeedbackTone.Success,FeedbackVariant.Soft,ControlSize.Md,"✓","Undo"));b.child(col,_1)
    var _2=callout(&mut b,key("ex_callout"),CalloutProps.make("Tip","Use keyboard shortcuts",FeedbackTone.Info));b.child(col,_2)
    var _3=progress_bar(&mut b,key("ex_progress"),ProgressBarProps.make(40.0f,100.0f,false,"Upload"));b.child(col,_3)
    var _4=progress_bar(&mut b,key("ex_indeterminate"),ProgressBarProps.make(0.0f,100.0f,true,"Syncing","",false));b.child(col,_4)
    var _5=spinner(&mut b,key("ex_spinner"),SpinnerProps.make(24.0f,"Loading"));b.child(col,_5)
    var _6=skeleton(&mut b,key("ex_skeleton_anim"),SkeletonProps.make(120.0f,12.0f,Radius.SM,"",true));b.child(col,_6)
    var _7=skeleton(&mut b,key("ex_skeleton_static"),SkeletonProps.make(160.0f,48.0f,Radius.MD,"",false));b.child(col,_7)
    var _8=empty_state(&mut b,key("ex_empty"),EmptyStateProps.make("No results",CommandId.make(102u32),"Try another search","○","Reset"));b.child(col,_8)
    var _9=error_state(&mut b,key("ex_error"),ErrorStateProps.make("Request failed",CommandId.make(103u32),"Check your connection","HTTP 503"));b.child(col,_9)
    var _10=stat(&mut b,key("ex_stat"),StatProps.make("Revenue","$42k","+12%",StatDeltaTone.Positive));b.child(col,_10)
    var _11=kbd(&mut b,key("ex_kbd"),KbdProps.make("Ctrl + K"));b.child(col,_11)
    var _12=status_dot(&mut b,key("ex_dot"),StatusDotProps.make(FeedbackTone.Success,"Online"));b.child(col,_12)
    return ui_internal::view_diagnostic_count(&b)==0u32
}
public func forms_check() : bool {
    var b=ui_internal::new_view_builder(1024u32,900.0f,900.0f);var root=ui_internal::view_root(&b)
    var f=form(&mut b,key_of("ex_form",1u64),FormProps.make("Profile","Update your details"))
    var sec=form_section(&mut b,key_of("ex_form_section",2u64),FormSectionProps.make("Identity"));b.child(f.body,sec)
    var f1=form_field(&mut b,key_of("ex_form_name",1u64),FormFieldProps.make(TextInputProps.make("Display name","Ada",CommandId.make(1u32),CommandId.make(2u32),CommandId.make(0u32),"","Visible to teammates"),false,true));b.child(sec,f1.root)
    var f2=form_field(&mut b,key_of("ex_form_role",2u64),FormFieldProps.make(TextInputProps.make("Role","Engineer",CommandId.make(3u32),CommandId.make(4u32),CommandId.make(0u32)),true));b.child(sec,f2.root)
    var act=form_actions(&mut b,key_of("ex_form_actions",3u64),FormActionsProps.make("Save",CommandId.make(10u32),CommandId.make(11u32),"Cancel"));b.child(f.body,act)
    var errs=vector<FormError>();errs.push(FormError.make("Email","Enter a valid email",CommandId.make(20u32)))
    var sum=form_error_summary(&mut b,key_of("ex_form_errors",4u64),FormErrorSummaryProps.make(errs.as_span(),CommandId.make(0u32)))
    if(sum.is_valid()){b.child(f.body,sum)}
    b.child(root,f.root)
    return ui_internal::view_diagnostic_count(&b)==0u32
}
public func data_check() : bool {
    var b=ui_internal::new_view_builder(512u32,900.0f,500.0f);var root=ui_internal::view_root(&b);var src=SnippetSource{n:100000u64};var vl=virtual_list_view(&mut b,key("ex_virtual"),&src,VirtualListProps.make(28.0f,200.0f,100.0f));b.child(root,vl);var cols=vector<DataColumn>();cols.push(DataColumn.make("name","Name"));var tsrc=SnippetTable{n:100000u64};var tv=table_view(&mut b,key("ex_table"),&tsrc,TableProps.make(cols.as_span(),CommandId.make(1u32)));b.child(root,tv);return ui_internal::view_diagnostic_count(&b)==0u32
}

}

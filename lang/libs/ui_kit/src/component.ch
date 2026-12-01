// P4.1 small component framework. Components are pure functions over
// ViewBuilder; metadata is data, not hidden global state.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public struct PropMeta {
    var name : string_view
    var type_name : string_view
    var required : bool
    var default_value : string_view
    var values : vector<string_view>
}
public struct SlotMeta { var name : string_view; var required : bool; var description : string_view }
public struct ExampleMeta { var title : string_view; var code : string_view }
@direct_init public struct A11yContract {
    var role : Role
    var states : vector<string_view>
    var relations : vector<string_view>
}
@direct_init public struct ComponentMeta {
    var name : string_view
    var module : string_view
    var summary : string_view
    var props : vector<PropMeta>
    var slots : vector<SlotMeta>
    var children : bool
    var variants : vector<string_view>
    var defaults : vector<string_view>
    var required_a11y : vector<string_view>
    var keyboard : vector<string_view>
    var states : vector<string_view>
    var examples : vector<ExampleMeta>
    var a11y : A11yContract
    var tags : vector<string_view>
}
public type ComponentSpec = ComponentMeta

func kit_sem(role : Role, label : string_view) : Semantics {
    return Semantics {
        role : role, label : label, description : "", value : "", alt : "",
        lang : "", placeholder : "", error : "",
        states : zeroed<SemState>(), actions : zeroed<SemAction>(),
        level : 0u8, pos_in_set : 0u32, set_size : 0u32, row_index : 0u32,
        column_index : 0u32, selected_index : 0i32,
        labelled_by : Option.None<NodeId>(), described_by : Option.None<NodeId>(),
        controls : Option.None<NodeId>(), owns : Option.None<NodeId>(),
        active_descendant : Option.None<NodeId>(), has_popup : false, secure : false
    }
}
public enum BadgeTone { Neutral, Primary, Success, Danger, Warning }
public enum BadgeSize { Sm, Md }
@direct_init public struct BadgeProps {
    var label : string_view
    var tone : BadgeTone
    var size : BadgeSize
    var test_id : string_view
    @make func make(label : string_view, tone : BadgeTone = BadgeTone.Neutral, size : BadgeSize = BadgeSize.Md, test_id : string_view = "") : BadgeProps {
        return BadgeProps{label:label,tone:tone,size:size,test_id:test_id}
    }
}
func badge_bg(t : BadgeTone) : ColorToken {
    switch(t) {
        BadgeTone.Primary=>{return ColorToken.Primary}
        BadgeTone.Success=>{return ColorToken.Success}
        BadgeTone.Danger=>{return ColorToken.Danger}
        BadgeTone.Warning=>{return ColorToken.Warning}
        BadgeTone.Neutral=>{return ColorToken.Secondary}
    }
    return ColorToken.Secondary
}
func badge_fg(t : BadgeTone) : ColorToken {
    switch(t) {
        BadgeTone.Primary=>{return ColorToken.OnPrimary}
        BadgeTone.Success=>{return ColorToken.OnSuccess}
        BadgeTone.Danger=>{return ColorToken.OnDanger}
        BadgeTone.Warning=>{return ColorToken.OnWarning}
        BadgeTone.Neutral=>{return ColorToken.OnSecondary}
    }
    return ColorToken.OnSecondary
}
public func badge(b : &mut ViewBuilder, key : Key, props : BadgeProps) : NodeId {
    var pad=Space.XS
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var n=b.row(key,Style.new().height(Dim.Px(32.0f*ts)).padding_all(pad).align_items(Align.Center).background(badge_bg(props.tone)).foreground(badge_fg(props.tone)).radius(Radius.SM))
    var t=b.text(key_of("badge_label",key.id()),props.label,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(badge_fg(props.tone)))
    b.child(n,t)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Status,props.label))
    return n
}

public enum DividerAxis { Horizontal, Vertical }
@direct_init public struct DividerProps {
    var axis : DividerAxis
    var inset : bool
    var test_id : string_view
    @make func make(axis : DividerAxis = DividerAxis.Horizontal, inset : bool = false, test_id : string_view = "") : DividerProps {
        return DividerProps{axis:axis,inset:inset,test_id:test_id}
    }
}
public func divider(b : &mut ViewBuilder, key : Key, props : DividerProps) : NodeId {
    var st=Style.new().background(ColorToken.Border)
    if(props.axis==DividerAxis.Horizontal){st=st.width(Dim.Fill()).height(Dim.Px(1.0f))}
    else{st=st.width(Dim.Px(1.0f)).height(Dim.Fill())}
    if(props.inset){st=st.padding(Insets{left:0.0f,top:0.0f,right:0.0f,bottom:0.0f})}
    var n=b.row(key,st)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Separator,""))
    return n
}

@direct_init public struct CardProps {
    var label : string_view
    var padding : Space
    var elevation : Elevation
    var test_id : string_view
    @make func make(label : string_view = "", padding : Space = Space.LG, elevation : Elevation = Elevation.Low, test_id : string_view = "") : CardProps {
        return CardProps{label:label,padding:padding,elevation:elevation,test_id:test_id}
    }
}
public func card(b : &mut ViewBuilder, key : Key, props : CardProps) : NodeId {
    var n=b.column(key,Style.new().padding_all(props.padding).gap(Space.SM).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG).shadow(props.elevation))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Group,props.label))
    return n
}

// P4.2 text/icon/surface primitives. No controls, charts, or hidden state.
@direct_init public struct TextProps {
    var text : string_view
    var role : TextRole
    var tone : ColorToken
    var align : TextAlign
    var wrap : WrapMode
    var test_id : string_view
    @make func make(text : string_view, role : TextRole = TextRole.Body, tone : ColorToken = ColorToken.OnSurface, align : TextAlign = TextAlign.Start, wrap : WrapMode = WrapMode.NoWrap, test_id : string_view = "") : TextProps {
        return TextProps{text:text,role:role,tone:tone,align:align,wrap:wrap,test_id:test_id}
    }
}
public func kit_text(b : &mut ViewBuilder, key : Key, props : TextProps) : NodeId {
    var n=b.text(key,props.text,Style.new().text(props.role).foreground(props.tone).text_align(props.align).wrap(props.wrap))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Text,props.text))
    return n
}
@direct_init public struct HeadingProps {
    var text : string_view
    var level : u8
    var test_id : string_view
    @make func make(text : string_view, level : u8 = 2u8, test_id : string_view = "") : HeadingProps {
        return HeadingProps{text:text,level:level,test_id:test_id}
    }
}
func heading_role(level : u8) : TextRole {
    if(level<=1u8){return TextRole.H1}
    if(level==2u8){return TextRole.H2}
    if(level==3u8){return TextRole.H3}
    return TextRole.H4
}
public func heading(b : &mut ViewBuilder, key : Key, props : HeadingProps) : NodeId {
    var n=b.text(key,props.text,Style.new().text(heading_role(props.level)).foreground(ColorToken.OnSurface))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    var s=kit_sem(Role.Heading,props.text);s.level=props.level;b.semantics(n,s)
    return n
}
@direct_init public struct LabelProps {
    var text : string_view
    var tone : ColorToken
    var test_id : string_view
    @make func make(text : string_view, tone : ColorToken = ColorToken.OnSurfaceMuted, test_id : string_view = "") : LabelProps {
        return LabelProps{text:text,tone:tone,test_id:test_id}
    }
}
public func label(b : &mut ViewBuilder, key : Key, props : LabelProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var n=b.text(key,props.text,Style.new().height(Dim.Px(24.0f*ts)).text(TextRole.Label).foreground(props.tone))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Label,props.text))
    return n
}
@direct_init public struct IconProps {
    var icon : IconId
    var label : string_view
    var size : Space
    var tone : ColorToken
    var test_id : string_view
    @make func make(icon : IconId, label : string_view, size : Space = Space.MD, tone : ColorToken = ColorToken.OnSurface, test_id : string_view = "") : IconProps {
        return IconProps{icon:icon,label:label,size:size,tone:tone,test_id:test_id}
    }
}
public func icon(b : &mut ViewBuilder, key : Key, props : IconProps) : NodeId {
    var px=12.0f
    if(props.size==Space.SM){px=16.0f}else if(props.size==Space.MD){px=20.0f}else if(props.size==Space.LG){px=24.0f}
    var n=b.icon(key,props.icon,Style.new().width(Dim.Px(px)).height(Dim.Px(px)).foreground(props.tone))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Image,props.label))
    return n
}
@direct_init public struct ImageProps {
    var src : ImageSource
    var alt : string_view
    var fit : ImageFit
    var width : float
    var height : float
    var radius : Radius
    var test_id : string_view
    @make func make(src : ImageSource, alt : string_view, fit : ImageFit = ImageFit.Cover, width : float = 96.0f, height : float = 64.0f, radius : Radius = Radius.MD, test_id : string_view = "") : ImageProps {
        return ImageProps{src:src,alt:alt,fit:fit,width:width,height:height,radius:radius,test_id:test_id}
    }
}
public func kit_image(b : &mut ViewBuilder, key : Key, props : ImageProps) : NodeId {
    var n=b.image_ex(key,props.src,props.fit,ImageFilter.Nearest,NineSlice.none(),Style.new().width(Dim.Px(props.width)).height(Dim.Px(props.height)).radius(props.radius).background(ColorToken.SurfaceSunken))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Image,props.alt))
    return n
}
@direct_init public struct AvatarProps {
    var src : ImageSource
    var label : string_view
    var size : float
    var test_id : string_view
    @make func make(src : ImageSource, label : string_view, size : float = 32.0f, test_id : string_view = "") : AvatarProps {
        return AvatarProps{src:src,label:label,size:size,test_id:test_id}
    }
}
public func avatar(b : &mut ViewBuilder, key : Key, props : AvatarProps) : NodeId {
    var n=b.image_ex(key,props.src,ImageFit.Cover,ImageFilter.Nearest,NineSlice.none(),Style.new().width(Dim.Px(props.size)).height(Dim.Px(props.size)).radius(Radius.Full).background(ColorToken.Secondary))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Image,props.label))
    return n
}
@direct_init public struct SpacerProps {
    var axis : Axis
    var size : Space
    var test_id : string_view
    @make func make(axis : Axis = Axis.Vertical, size : Space = Space.MD, test_id : string_view = "") : SpacerProps {
        return SpacerProps{axis:axis,size:size,test_id:test_id}
    }
}
public func spacer(b : &mut ViewBuilder, key : Key, props : SpacerProps) : NodeId {
    var px=12.0f
    if(props.size==Space.XS){px=4.0f}else if(props.size==Space.SM){px=8.0f}else if(props.size==Space.LG){px=16.0f}else if(props.size==Space.XL){px=24.0f}
    var st=Style.new()
    if(props.axis==Axis.Horizontal){st=st.width(Dim.Px(px)).height(Dim.Px(1.0f))}else{st=st.width(Dim.Px(1.0f)).height(Dim.Px(px))}
    var n=b.row(key,st)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public enum SurfaceTone { Surface, Raised, Sunken }
@direct_init public struct SurfaceProps {
    var tone : SurfaceTone
    var padding : Space
    var radius : Radius
    var test_id : string_view
    @make func make(tone : SurfaceTone = SurfaceTone.Raised, padding : Space = Space.LG, radius : Radius = Radius.LG, test_id : string_view = "") : SurfaceProps {
        return SurfaceProps{tone:tone,padding:padding,radius:radius,test_id:test_id}
    }
}
func surface_token(t : SurfaceTone) : ColorToken {
    if(t==SurfaceTone.Sunken){return ColorToken.SurfaceSunken}
    if(t==SurfaceTone.Surface){return ColorToken.Surface}
    return ColorToken.SurfaceRaised
}
public func surface(b : &mut ViewBuilder, key : Key, props : SurfaceProps) : NodeId {
    var n=b.column(key,Style.new().padding_all(props.padding).gap(Space.SM).background(surface_token(props.tone)).radius(props.radius))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Group,""))
    return n
}
@direct_init public struct SkeletonProps {
    var width : float
    var height : float
    var radius : Radius
    var test_id : string_view
    @make func make(width : float = 120.0f, height : float = 12.0f, radius : Radius = Radius.SM, test_id : string_view = "") : SkeletonProps {
        return SkeletonProps{width:width,height:height,radius:radius,test_id:test_id}
    }
}
public func skeleton(b : &mut ViewBuilder, key : Key, props : SkeletonProps) : NodeId {
    var n=b.row(key,Style.new().width(Dim.Px(props.width)).height(Dim.Px(props.height)).background(ColorToken.SurfaceSunken).radius(props.radius))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.ProgressBar,"Loading"))
    return n
}
@direct_init public struct LinkProps {
    var text : string_view
    var href : string_view
    var test_id : string_view
    @make func make(text : string_view, href : string_view, test_id : string_view = "") : LinkProps {
        return LinkProps{text:text,href:href,test_id:test_id}
    }
}
public func link(b : &mut ViewBuilder, key : Key, props : LinkProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var n=b.text(key,props.text,Style.new().height(Dim.Px(28.0f*ts)).text(TextRole.Body).foreground(ColorToken.Primary))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Link,props.text))
    return n
}
@direct_init public struct CodeProps {
    var text : string_view
    var test_id : string_view
    @make func make(text : string_view, test_id : string_view = "") : CodeProps {
        return CodeProps{text:text,test_id:test_id}
    }
}
public func code(b : &mut ViewBuilder, key : Key, props : CodeProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var n=b.text(key,props.text,Style.new().height(Dim.Px(24.0f*ts)).text(TextRole.Code).foreground(ColorToken.OnSurfaceMuted).background(ColorToken.SurfaceSunken))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Text,props.text))
    return n
}

// P4.3 controls. Builders publish CommandId and semantics; the host dispatches
// CommandPayload on click/Space/Enter. No hidden control state.
public enum ButtonVariant { Primary, Secondary, Ghost, Danger }
public enum ControlSize { Sm, Md, Lg }
@direct_init public struct ButtonProps {
    var label : string_view
    var variant : ButtonVariant
    var size : ControlSize
    var icon : u32
    var loading : bool
    var disabled : bool
    var command : CommandId
    var test_id : string_view
    @make func make(label : string_view, command : CommandId, variant : ButtonVariant = ButtonVariant.Secondary, size : ControlSize = ControlSize.Md, icon : u32 = 0u32, loading : bool = false, disabled : bool = false, test_id : string_view = "") : ButtonProps {
        return ButtonProps{label:label,variant:variant,size:size,icon:icon,loading:loading,disabled:disabled,command:command,test_id:test_id}
    }
}
func button_bg(v : ButtonVariant) : ColorToken {
    switch(v){ButtonVariant.Primary=>{return ColorToken.Primary}ButtonVariant.Danger=>{return ColorToken.Danger}ButtonVariant.Ghost=>{return ColorToken.Transparent}ButtonVariant.Secondary=>{return ColorToken.Secondary}}
    return ColorToken.Secondary
}
func button_fg(v : ButtonVariant) : ColorToken {
    switch(v){ButtonVariant.Primary=>{return ColorToken.OnPrimary}ButtonVariant.Danger=>{return ColorToken.OnDanger}ButtonVariant.Ghost=>{return ColorToken.Primary}ButtonVariant.Secondary=>{return ColorToken.OnSecondary}}
    return ColorToken.OnSecondary
}
func control_pad(s : ControlSize) : Space { if(s==ControlSize.Sm){return Space.XS};if(s==ControlSize.Lg){return Space.MD};return Space.SM }
func control_h(s : ControlSize) : float { if(s==ControlSize.Sm){return 28.0f};if(s==ControlSize.Lg){return 40.0f};return 34.0f }
func control_states(b : &mut ViewBuilder, n : NodeId) {
    var spec=AnimationSpec{duration:Duration{ms:0.0f},easing:Easing.Linear,delay:Duration{ms:0.0f},repeat:0u32,alternate:false}
    b.animate_state(n,WidgetState.Focus,Style.new().border(Border{width:2.0f,color:ColorToken.FocusRing}),spec)
    b.animate_state(n,WidgetState.Hover,Style.new().background(ColorToken.SurfaceRaised),spec)
    b.animate_state(n,WidgetState.Pressed,Style.new().background(ColorToken.SurfaceSunken),spec)
}
func control_sem(role : Role, label : string_view, disabled : bool, checked : bool, selected : bool) : Semantics {
    var s=kit_sem(role,label);s.states.disabled=disabled;s.states.checked=checked;s.states.selected=selected;s.states.focusable=true;s.actions.press=true;s.actions.focus=true;return s
}
public func button(b : &mut ViewBuilder, key : Key, props : ButtonProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var st=Style.new().height(Dim.Px((control_h(props.size)+8.0f)*ts)).min_width(72.0f*ts).padding_all(control_pad(props.size)).gap(Space.XS).align_items(Align.Center).justify(Justify.Center).background(button_bg(props.variant)).foreground(button_fg(props.variant)).radius(Radius.MD)
    var n=b.row(key,st)
    if(props.icon!=0u32){var i=icon(b,key_of("btn_icon",key.id()),IconProps.make(IconId.make(props.icon),"",Space.SM,button_fg(props.variant)));b.child(n,i)}
    var text=props.label
    if(props.loading){text="…"}
    var t=b.text(key_of("btn_label",key.id()),text,Style.new().height(Dim.Px(22.0f*ts)).max_width(160.0f*ts).text(TextRole.Label).foreground(button_fg(props.variant)).text_overflow(TextOverflow.Ellipsis));b.child(n,t)
    b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};if(props.command.is_valid()){b.command(n,props.command)}
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    control_states(b,n);var sem=control_sem(Role.Button,props.label,props.disabled,false,false);sem.states.busy=props.loading;b.semantics(n,sem)
    return n
}
@direct_init public struct IconButtonProps {
    var icon : IconId
    var label : string_view
    var variant : ButtonVariant
    var size : ControlSize
    var disabled : bool
    var command : CommandId
    var test_id : string_view
    @make func make(icon : IconId, label : string_view, command : CommandId, variant : ButtonVariant = ButtonVariant.Secondary, size : ControlSize = ControlSize.Md, disabled : bool = false, test_id : string_view = "") : IconButtonProps {
        return IconButtonProps{icon:icon,label:label,variant:variant,size:size,disabled:disabled,command:command,test_id:test_id}
    }
}
public func icon_button(b : &mut ViewBuilder, key : Key, props : IconButtonProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var n=b.row(key,Style.new().width(Dim.Px((control_h(props.size)+8.0f)*ts)).height(Dim.Px((control_h(props.size)+8.0f)*ts)).align_items(Align.Center).justify(Justify.Center).background(button_bg(props.variant)).foreground(button_fg(props.variant)).radius(Radius.MD))
    var i=icon(b,key_of("ib_icon",key.id()),IconProps.make(props.icon,props.label,Space.MD,button_fg(props.variant)));b.child(n,i)
    b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};if(props.command.is_valid()){b.command(n,props.command)}
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    control_states(b,n);b.semantics(n,control_sem(Role.Button,props.label,props.disabled,false,false));return n
}
@direct_init public struct ToggleProps { var label:string_view;var checked:bool;var disabled:bool;var command:CommandId;var test_id:string_view; @make func make(label:string_view,command:CommandId,checked:bool=false,disabled:bool=false,test_id:string_view="") : ToggleProps { return ToggleProps{label:label,checked:checked,disabled:disabled,command:command,test_id:test_id} } }
func selection_row(b:&mut ViewBuilder,key:Key,label:string_view,role:Role,checked:bool,selected:bool,disabled:bool,command:CommandId,test_id:string_view) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var bg=ColorToken.Transparent;if(checked||selected){bg=ColorToken.Selection}
    var n=b.row(key,Style.new().height(Dim.Px(32.0f*ts)).min_width(140.0f*ts).padding_all(Space.XS).gap(Space.SM).align_items(Align.Center).background(bg).radius(Radius.SM))
    var mark=ColorToken.BorderStrong;if(checked||selected){mark=ColorToken.Primary}
    var dot=b.row(key_of("mark",key.id()),Style.new().width(Dim.Px(12.0f*ts)).height(Dim.Px(12.0f*ts)).radius(Radius.SM).background(mark));b.child(n,dot)
    var t=b.text(key_of("label",key.id()),label,Style.new().height(Dim.Px(22.0f*ts)).max_width(160.0f*ts).text(TextRole.Body).foreground(ColorToken.OnSurface).text_overflow(TextOverflow.Ellipsis));b.child(n,t)
    b.focusable(n,0i32);if(disabled){b.disabled(n,true)};if(command.is_valid()){b.command(n,command)}
    if(test_id.size()>0u){b.test_id(n,test_id)}
    control_states(b,n);b.semantics(n,control_sem(role,label,disabled,checked,selected));return n
}
public func toggle(b:&mut ViewBuilder,key:Key,props:ToggleProps) : NodeId { return selection_row(b,key,props.label,Role.Switch,props.checked,false,props.disabled,props.command,props.test_id) }
@direct_init public struct CheckboxProps { var label:string_view;var checked:bool;var disabled:bool;var command:CommandId;var test_id:string_view; @make func make(label:string_view,command:CommandId,checked:bool=false,disabled:bool=false,test_id:string_view="") : CheckboxProps { return CheckboxProps{label:label,checked:checked,disabled:disabled,command:command,test_id:test_id} } }
public func checkbox(b:&mut ViewBuilder,key:Key,props:CheckboxProps) : NodeId { return selection_row(b,key,props.label,Role.Checkbox,props.checked,false,props.disabled,props.command,props.test_id) }
@direct_init public struct RadioProps { var label:string_view;var selected:bool;var disabled:bool;var command:CommandId;var test_id:string_view; @make func make(label:string_view,command:CommandId,selected:bool=false,disabled:bool=false,test_id:string_view="") : RadioProps { return RadioProps{label:label,selected:selected,disabled:disabled,command:command,test_id:test_id} } }
public func radio(b:&mut ViewBuilder,key:Key,props:RadioProps) : NodeId { return selection_row(b,key,props.label,Role.Radio,false,props.selected,props.disabled,props.command,props.test_id) }
@direct_init public struct SwitchProps { var label:string_view;var checked:bool;var disabled:bool;var command:CommandId;var test_id:string_view; @make func make(label:string_view,command:CommandId,checked:bool=false,disabled:bool=false,test_id:string_view="") : SwitchProps { return SwitchProps{label:label,checked:checked,disabled:disabled,command:command,test_id:test_id} } }
public func switch_control(b:&mut ViewBuilder,key:Key,props:SwitchProps) : NodeId { return selection_row(b,key,props.label,Role.Switch,props.checked,false,props.disabled,props.command,props.test_id) }
@direct_init public struct RadioGroupProps { var label:string_view;var options:&[string_view];var selected:u32;var disabled:bool;var command_base:CommandId;var test_id:string_view; @make func make(label:string_view,options:&[string_view],selected:u32,command_base:CommandId,disabled:bool=false,test_id:string_view="") : RadioGroupProps { return RadioGroupProps{label:label,options:options,selected:selected,disabled:disabled,command_base:command_base,test_id:test_id} } }
public func radio_group(b:&mut ViewBuilder,key:Key,props:RadioGroupProps) : NodeId {
    var c=b.column(key,Style.new().gap(Space.XS));var i:size_t=0u
    while(i<props.options.size()){var opt=props.options[i];var cmd=CommandId.make(props.command_base.raw()+i as u32);var n=radio(b,key_of("radio",((key.id()<<8u64)|(i as u64))),RadioProps.make(opt,cmd,i==props.selected as size_t,props.disabled));b.control_meta(n,ControlMeta.make(ControlKind.RadioGroup,0.0f,0.0f,0.0f,0.0f,true));b.child(c,n);i=i+1u}
    if(props.test_id.size()>0u){b.test_id(c,props.test_id)};b.semantics(c,control_sem(Role.Group,props.label,props.disabled,false,false));return c
}
@direct_init public struct SegmentedControlProps { var options:&[string_view];var selected:u32;var disabled:bool;var command_base:CommandId;var test_id:string_view; @make func make(options:&[string_view],selected:u32,command_base:CommandId,disabled:bool=false,test_id:string_view="") : SegmentedControlProps { return SegmentedControlProps{options:options,selected:selected,disabled:disabled,command_base:command_base,test_id:test_id} } }
public func segmented_control(b:&mut ViewBuilder,key:Key,props:SegmentedControlProps) : NodeId {
    var r=b.row(key,Style.new().gap(Space.XS));var i:size_t=0u
    while(i<props.options.size()){var bg=ColorToken.Secondary;var fg=ColorToken.OnSurface;if(i==props.selected as size_t){bg=ColorToken.Primary;fg=ColorToken.OnPrimary};var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var n=b.row(key_of("seg",((key.id()<<8u64)|(i as u64))),Style.new().height(Dim.Px(36.0f*ts)).padding_all(Space.XS).background(bg).radius(Radius.SM));var t=b.text(key_of("seg_t",((key.id()<<8u64)|(i as u64))),props.options[i],Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Label).foreground(fg));b.child(n,t);b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};var cmd=CommandId.make(props.command_base.raw()+i as u32);if(cmd.is_valid()){b.command(n,cmd)};control_states(b,n);b.semantics(n,control_sem(Role.Button,props.options[i],props.disabled,false,i==props.selected as size_t));b.control_meta(n,ControlMeta.make(ControlKind.Segmented,0.0f,0.0f,0.0f,0.0f,true));b.child(r,n);i=i+1u}
    if(props.test_id.size()>0u){b.test_id(r,props.test_id)};return r
}
@direct_init public struct ToggleGroupProps { var options:&[string_view];var selected_mask:u32;var multiple:bool;var disabled:bool;var command_base:CommandId;var test_id:string_view; @make func make(options:&[string_view],selected_mask:u32,command_base:CommandId,multiple:bool=false,disabled:bool=false,test_id:string_view="") : ToggleGroupProps { return ToggleGroupProps{options:options,selected_mask:selected_mask,multiple:multiple,disabled:disabled,command_base:command_base,test_id:test_id} } }
public func toggle_group(b:&mut ViewBuilder,key:Key,props:ToggleGroupProps) : NodeId {
    var r=b.row(key,Style.new().gap(Space.XS));var i:size_t=0u
    while(i<props.options.size()){var bit=(1u32<<(i as u32));var on=(props.selected_mask&bit)!=0u32;var bg=ColorToken.Secondary;var fg=ColorToken.OnSurface;if(on){bg=ColorToken.Primary;fg=ColorToken.OnPrimary};var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var n=b.row(key_of("tg",((key.id()<<8u64)|(i as u64))),Style.new().height(Dim.Px(36.0f*ts)).padding_all(Space.XS).background(bg).radius(Radius.SM));var t=b.text(key_of("tg_t",((key.id()<<8u64)|(i as u64))),props.options[i],Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Label).foreground(fg));b.child(n,t);b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};var cmd=CommandId.make(props.command_base.raw()+i as u32);if(cmd.is_valid()){b.command(n,cmd)};control_states(b,n);b.semantics(n,control_sem(Role.Button,props.options[i],props.disabled,on,on));b.control_meta(n,ControlMeta.make(ControlKind.ToggleGroup,0.0f,0.0f,0.0f,0.0f,true));b.child(r,n);i=i+1u}
    if(props.test_id.size()>0u){b.test_id(r,props.test_id)};return r
}
@direct_init public struct SliderProps { var label:string_view;var value:float;var min_value:float;var max_value:float;var step:float;var disabled:bool;var command:CommandId;var test_id:string_view; @make func make(label:string_view,value:float,min_value:float,max_value:float,step:float,command:CommandId,disabled:bool=false,test_id:string_view="") : SliderProps { return SliderProps{label:label,value:value,min_value:min_value,max_value:max_value,step:step,disabled:disabled,command:command,test_id:test_id} } }
public func slider_value(p:SliderProps) : float {
    var v=p.value;if(v<p.min_value){v=p.min_value};if(v>p.max_value){v=p.max_value};if(p.step>0.0f){var n=(v-p.min_value)/p.step;var q=(n as i32) as float;if(n-q>=0.5f){q=q+1.0f};v=p.min_value+q*p.step;if(v>p.max_value){v=p.max_value}};return v
}
public func slider(b:&mut ViewBuilder,key:Key,props:SliderProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var v=slider_value(props)
    var n=b.row(key,Style.new().width(Dim.Fill()).height(Dim.Px(36.0f*ts)).min_width(220.0f*ts).gap(Space.SM).align_items(Align.Center).background(ColorToken.Transparent))
    var track_w=96.0f*ts;var track=b.row(key_of("sl_track",key.id()),Style.new().width(Dim.Px(track_w)).height(Dim.Px(4.0f)).background(ColorToken.BorderStrong).radius(Radius.Full))
    var frac=0.0f;if(props.max_value>props.min_value){frac=(v-props.min_value)/(props.max_value-props.min_value)};if(frac<0.0f){frac=0.0f};if(frac>1.0f){frac=1.0f};var fill_w=frac*track_w;if(fill_w<4.0f){fill_w=4.0f}
    var fill=b.row(key_of("sl_fill",key.id()),Style.new().width(Dim.Px(fill_w)).height(Dim.Px(4.0f)).background(ColorToken.Primary).radius(Radius.Full));b.child(track,fill);b.child(n,track)
    var lab=b.text(key_of("sl_label",key.id()),props.label,Style.new().width(Dim.Px(80.0f*ts)).height(Dim.Px(22.0f*ts)).max_width(80.0f*ts).text(TextRole.Label).foreground(ColorToken.OnSurface).text_overflow(TextOverflow.Ellipsis));b.child(n,lab)
    var vs=string();vs.append_float(v,0);var val=b.text(key_of("sl_val",key.id()),vs.to_view(),Style.new().width(Dim.Px(40.0f*ts)).height(Dim.Px(22.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(n,val)
    b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};if(props.command.is_valid()){b.command(n,props.command)}
    b.control_meta(n,ControlMeta.make(ControlKind.Slider,props.min_value,props.max_value,props.step,v,false))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    control_states(b,n);var s=control_sem(Role.Slider,props.label,props.disabled,false,false);s.value=vs.to_view();s.actions.increment=true;s.actions.decrement=true;s.actions.set_value=true;b.semantics(n,s);return n
}

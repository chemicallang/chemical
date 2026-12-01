// P4.1 small component framework. Components are pure functions over
// ViewBuilder; metadata is data, not hidden global state.
using std::Option;
using std::Result;
using std::Unit;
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
    if(props.size==BadgeSize.Md){pad=Space.SM}
    var n=b.row(key,Style.new().padding_all(pad).background(badge_bg(props.tone)).foreground(badge_fg(props.tone)).radius(Radius.SM))
    var t=b.text(key_of("badge_label",key.id()),props.label,Style.new().text(TextRole.Caption).foreground(badge_fg(props.tone)))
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

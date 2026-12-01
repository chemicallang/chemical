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
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var n=b.row(key,Style.new().height(Dim.Px(28.0f*ts)).padding_all(pad).align_items(Align.Center).background(badge_bg(props.tone)).foreground(badge_fg(props.tone)).radius(Radius.SM))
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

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

@retained
public func kit_sem(role : Role, label : string_view) : Semantics {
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
// Additive Lg keeps the old 24 px pill available while Md is the 20 px
// standard used by navigation counts and status pills.
public enum BadgeSize { Sm, Md, Lg }
// Solid is the original saturated pill; Soft is an additive tinted variant for
// non-status labels (issue labels, tags, categories) where a solid fill is too
// heavy. Soft uses the closest tint tokens available in the theme.
public enum BadgeVariant { Solid, Soft }
@direct_init public struct BadgeProps {
    var label : string_view
    var tone : BadgeTone
    var size : BadgeSize
    var test_id : string_view
    var variant : BadgeVariant
    // Additive: an optional leading status dot so a badge can carry a live
    // indicator (recording, connection) without the caller composing a row.
    var dot : bool
    var dot_tone : ColorToken
    // Additive leading glyph (arrow-up, lock, ...). 0 means no icon.
    var icon : u32
    @make func make(label : string_view, tone : BadgeTone = BadgeTone.Neutral, size : BadgeSize = BadgeSize.Md, test_id : string_view = "", variant : BadgeVariant = BadgeVariant.Solid, dot : bool = false, dot_tone : ColorToken = ColorToken.Danger, icon : u32 = 0u32) : BadgeProps {
        return BadgeProps{label:label,tone:tone,size:size,test_id:test_id,variant:variant,dot:dot,dot_tone:dot_tone,icon:icon}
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
func badge_soft_bg(t : BadgeTone) : ColorToken {
    // Status pills carry a tinted surface (green/amber/red wash) so a Paid /
    // Overdue / +12% pill reads at a glance. High contrast resolves the three
    // soft tokens to the page colour, where the tone belongs on the text.
    switch(t) {
        BadgeTone.Primary=>{return ColorToken.Selection}
        BadgeTone.Success=>{return ColorToken.SuccessSoft}
        BadgeTone.Danger=>{return ColorToken.DangerSoft}
        BadgeTone.Warning=>{return ColorToken.WarningSoft}
        BadgeTone.Neutral=>{return ColorToken.SurfaceSunken}
    }
    return ColorToken.SurfaceSunken
}
func badge_soft_fg(t : BadgeTone) : ColorToken {
    switch(t) {
        BadgeTone.Primary=>{return ColorToken.Primary}
        BadgeTone.Success=>{return ColorToken.Success}
        BadgeTone.Danger=>{return ColorToken.Danger}
        BadgeTone.Warning=>{return ColorToken.Warning}
        BadgeTone.Neutral=>{return ColorToken.OnSurfaceMuted}
    }
    return ColorToken.OnSurfaceMuted
}
public func badge(b : &mut ViewBuilder, key : Key, props : BadgeProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    // Sm is the compact overline pill (LIVE, counts); Md is the 20 px standard
    // tag/count; Lg is the old 24 px pill for headline-level labels.
    var h=20.0f;var pad_x=8.0f;var th=16.0f
    if(props.size==BadgeSize.Sm){h=16.0f;pad_x=6.0f;th=12.0f} else if(props.size==BadgeSize.Lg){h=24.0f}
    var bg=badge_bg(props.tone);var fg=badge_fg(props.tone)
    if(props.variant==BadgeVariant.Soft){bg=badge_soft_bg(props.tone);fg=badge_soft_fg(props.tone)}
    var n=b.row(key,Style.new().height(Dim.Px(h*ts)).padding(Insets{left:pad_x*ts,top:0.0f,right:pad_x*ts,bottom:0.0f}).gap(Space.XXS).align_items(Align.Center).background(bg).foreground(fg).radius(Radius.Full))
    if(props.dot) {
        var ds=6.0f*ts
        // The design gap between the dot and the label is 6 px, but the
        // comfortable spacing scale has no 6 step (XXS=2, XS=4). The dot's box
        // is 6 px of mark plus 4 px of trailing space, so the row's 2 px gap
        // completes the 6 px visual gap.
        var dbox=b.row(key_of("badge_dot",key.id()),Style.new().width(Dim.Px(ds+4.0f*ts)).height(Dim.Px(ds)).align_items(Align.Center))
        var d=b.row(key_of("badge_dot_mark",key.id()),Style.new().width(Dim.Px(ds)).height(Dim.Px(ds)).radius(Radius.Full).background(props.dot_tone))
        b.child(dbox,d);b.child(n,dbox)
    }
    if(props.icon!=0u32) {
        var isz=Space.XXS;if(props.size==BadgeSize.Sm){isz=Space.XXS}
        var ic=icon(b,key_of("badge_icon",key.id()),IconProps.make(IconId.make(props.icon),"",isz,fg));b.child(n,ic)
    }
    // Caption is Regular; a badge label is a semibold tag, and the weight gap
    // showed as a visibly narrower pill next to the same text in CSS.
    var t=b.text(key_of("badge_label",key.id()),props.label,Style.new().height(Dim.Px(th*ts)).text(TextRole.Caption).weight(FontWeight.Semibold).foreground(fg))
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
    // Additive: an explicit inset amount in px (0 keeps the legacy bool/16px
    // behaviour). Lets a list rule start after a leading icon/avatar column.
    var inset_px : float
    @make func make(axis : DividerAxis = DividerAxis.Horizontal, inset : bool = false, test_id : string_view = "", inset_px : float = 0.0f) : DividerProps {
        return DividerProps{axis:axis,inset:inset,test_id:test_id,inset_px:inset_px}
    }
}
public func divider(b : &mut ViewBuilder, key : Key, props : DividerProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var inset=16.0f*ts
    if(props.inset_px>0.0f){inset=props.inset_px*ts}
    var do_inset=props.inset
    if(props.inset_px>0.0f){do_inset=true}
    var n : NodeId
    var line : NodeId=zeroed<NodeId>()
    if(do_inset) {
        if(props.axis==DividerAxis.Horizontal) {
            n=b.row(key,Style.new().width(Dim.Fill()).height(Dim.Px(1.0f)).padding(Insets{left:inset,top:0.0f,right:inset,bottom:0.0f}))
            line=b.row(key_of("divider_line",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(1.0f)).background(ColorToken.Border));b.child(n,line)
        } else {
            n=b.row(key,Style.new().width(Dim.Px(1.0f)).height(Dim.Fill()).padding(Insets{left:0.0f,top:inset,right:0.0f,bottom:inset}))
            line=b.row(key_of("divider_line",key.id()),Style.new().width(Dim.Px(1.0f)).height(Dim.Fill()).background(ColorToken.Border));b.child(n,line)
        }
    } else {
        var st=Style.new().background(ColorToken.Border)
        if(props.axis==DividerAxis.Horizontal){st=st.width(Dim.Fill()).height(Dim.Px(1.0f))}
        else{st=st.width(Dim.Px(1.0f)).height(Dim.Fill())}
        n=b.row(key,st)
    }
    // With an inset the painted rule is the meaningful geometry (x/width), so
    // the caller's test id belongs on it rather than on the full-width wrapper.
    if(props.test_id.size()>0u){
        if(do_inset && line.is_valid()){b.test_id(line,props.test_id)}
        else{b.test_id(n,props.test_id)}
    }
    b.semantics(n,kit_sem(Role.Separator,""))
    return n
}

@direct_init public struct CardProps {
    var label : string_view
    var padding : Space
    var elevation : Elevation
    var test_id : string_view
    // Additive layout controls. Auto/SM preserve the original shrink-wrap and
    // child gap; pass Dim.Fill() to make a card fill its column.
    var width : Dim
    var gap : Space
    // Additive surface tone. Raised preserves the original look; Surface lets
    // a card sit on a raised sidebar without painting a second white layer.
    var surface : ColorToken
    @make func make(label : string_view = "", padding : Space = Space.LG, elevation : Elevation = Elevation.Low, test_id : string_view = "", width : Dim = Dim.Auto(), gap : Space = Space.SM, surface : ColorToken = ColorToken.SurfaceRaised) : CardProps {
        return CardProps{label:label,padding:padding,elevation:elevation,test_id:test_id,width:width,gap:gap,surface:surface}
    }
}
public func card(b : &mut ViewBuilder, key : Key, props : CardProps) : NodeId {
    var st=Style.new().padding_all(props.padding).gap(props.gap).background(props.surface).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG).shadow(props.elevation)
    switch(props.width) { Auto()=>{} default=>{st=st.width(props.width)} }
    var n=b.column(key,st)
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
    // Additive: Fill makes the text node occupy its parent's content width
    // (HTML block behaviour) instead of shrink-wrapping the glyph run.
    var fill : bool
    @make func make(text : string_view, role : TextRole = TextRole.Body, tone : ColorToken = ColorToken.OnSurface, align : TextAlign = TextAlign.Start, wrap : WrapMode = WrapMode.NoWrap, test_id : string_view = "", fill : bool = false) : TextProps {
        return TextProps{text:text,role:role,tone:tone,align:align,wrap:wrap,test_id:test_id,fill:fill}
    }
}
public func kit_text(b : &mut ViewBuilder, key : Key, props : TextProps) : NodeId {
    var st=Style.new().text(props.role).foreground(props.tone).text_align(props.align).wrap(props.wrap)
    if(props.fill){st=st.width(Dim.Fill())}
    var n=b.text(key,props.text,st)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    b.semantics(n,kit_sem(Role.Text,props.text))
    return n
}
@direct_init public struct HeadingProps {
    var text : string_view
    var level : u8
    var test_id : string_view
    // Additive: Fill spans the parent width; Align positions the glyphs in it.
    var fill : bool
    var align : TextAlign
    @make func make(text : string_view, level : u8 = 2u8, test_id : string_view = "", fill : bool = false, align : TextAlign = TextAlign.Start) : HeadingProps {
        return HeadingProps{text:text,level:level,test_id:test_id,fill:fill,align:align}
    }
}
func heading_role(level : u8) : TextRole {
    if(level<=1u8){return TextRole.H1}
    if(level==2u8){return TextRole.H2}
    if(level==3u8){return TextRole.H3}
    return TextRole.H4
}
public func heading(b : &mut ViewBuilder, key : Key, props : HeadingProps) : NodeId {
    var st=Style.new().text(heading_role(props.level)).foreground(ColorToken.OnSurface).text_align(props.align)
    if(props.fill){st=st.width(Dim.Fill())}
    var n=b.text(key,props.text,st)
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
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var n=b.text(key,props.text,Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Label).foreground(props.tone))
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
public func icon_size_px(size : Space) : float {
    switch(size) {
        Space.None => { return 12.0f }
        Space.XXS => { return 12.0f }
        Space.XS => { return 14.0f }
        Space.SM => { return 16.0f }
        Space.MD => { return 20.0f }
        Space.LG => { return 24.0f }
        Space.XL => { return 28.0f }
        Space.XXL => { return 32.0f }
        Space.XXXL => { return 40.0f }
    }
    return 12.0f
}
public func icon(b : &mut ViewBuilder, key : Key, props : IconProps) : NodeId {
    var px=icon_size_px(props.size)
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
    // Additive tone hooks: the placeholder circle and its monogram used to be
    // hard-coded to Secondary/OnSecondary, which made translucent overlays and
    // per-person colours impossible without restyling the whole node.
    var tone : ColorToken
    var text_tone : ColorToken
    // Additive: explicit glyph for the monogram. Empty derives one initial
    // from the accessible label so the circle never paints the whole name.
    var monogram : string_view
    @make func make(src : ImageSource, label : string_view, size : float = 32.0f, test_id : string_view = "", tone : ColorToken = ColorToken.Secondary, text_tone : ColorToken = ColorToken.OnSecondary, monogram : string_view = "") : AvatarProps {
        return AvatarProps{src:src,label:label,size:size,test_id:test_id,tone:tone,text_tone:text_tone,monogram:monogram}
    }
}
// First UTF-8 code point of a label, as a view: "Mina Chen" -> "M".
public func avatar_initial(label : string_view) : string_view {
    if(label.size()==0u){return label}
    var lead=unsafe(label.data()[0]) as u8
    var n:size_t=1u
    if((lead & 0xE0u8)==0xC0u8){n=2u}
    else if((lead & 0xF0u8)==0xE0u8){n=3u}
    else if((lead & 0xF8u8)==0xF0u8){n=4u}
    if(n>label.size()){n=label.size()}
    return label.subview(0u,n)
}
public func avatar(b : &mut ViewBuilder, key : Key, props : AvatarProps) : NodeId {
    var n=b.stack(key,Style.new().width(Dim.Px(props.size)).height(Dim.Px(props.size)).radius(Radius.Full).background(props.tone).align_items(Align.Center).justify(Justify.Center).clip(true).overflow(Overflow.Clip))
    var img=b.image_ex(key_of("avatar_img",key.hash()),props.src,ImageFit.Cover,ImageFilter.Nearest,NineSlice.none(),Style.new().width(Dim.Fill()).height(Dim.Fill()).radius(Radius.Full));b.child(n,img)
    if(props.src is ImageSource.Placeholder && props.label.size()>0u) {
        // Monogram typography follows the circle: a 20px avatar cannot fit an
        // H3, a 56px avatar should not render 12px caption text.
        var tr=TextRole.Caption
        if(props.size>=64.0f){tr=TextRole.H2}else if(props.size>=44.0f){tr=TextRole.H3}else if(props.size>=32.0f){tr=TextRole.H4}else if(props.size>=24.0f){tr=TextRole.Caption}
        var glyph=props.monogram
        if(glyph.size()==0u){glyph=avatar_initial(props.label)}
        var t=b.text(key_of("avatar_text",key.hash()),glyph,Style.new().width(Dim.Px(props.size)).max_width(props.size).max_lines(1u16).text_overflow(TextOverflow.Clip).text(tr).foreground(props.text_tone).text_align(TextAlign.Center));b.child(n,t)
    }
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
    if(props.size==Space.XS){px=4.0f}else if(props.size==Space.SM){px=8.0f}else if(props.size==Space.LG){px=16.0f}else if(props.size==Space.XL){px=24.0f}else if(props.size==Space.XXL){px=32.0f}else if(props.size==Space.XXXL){px=48.0f}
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
    var animated : bool
    @make func make(width : float = 120.0f, height : float = 12.0f, radius : Radius = Radius.SM, test_id : string_view = "", animated : bool = false) : SkeletonProps {
        return SkeletonProps{width:width,height:height,radius:radius,test_id:test_id,animated:animated}
    }
}
public func skeleton(b : &mut ViewBuilder, key : Key, props : SkeletonProps) : NodeId {
    var n=b.row(key,Style.new().width(Dim.Px(props.width)).height(Dim.Px(props.height)).background(ColorToken.SurfaceSunken).radius(props.radius))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    if(props.animated && !b.frame_data.reduced_motion){b.animate_spec(n,AnimProperty.Opacity,0.55f,AnimationSpec{duration:Duration{ms:900.0f},easing:Easing.EaseInOut,delay:Duration{ms:0.0f},repeat:1000u32,alternate:true})}
    var sem=kit_sem(Role.ProgressBar,"Loading");sem.states.busy=true;b.semantics(n,sem)
    return n
}
@direct_init public struct LinkProps {
    var text : string_view
    var href : string_view
    var test_id : string_view
    // Additive: links underline by default (DESIGN.md) and can carry a leading
    // icon (external-link, chevron, ...). 0 means no icon.
    var underline : bool
    var icon : u32
    // Additive: the text role controls size/line-height, so a link can be as
    // small as Caption or as large as a heading instead of being pinned to
    // Body's 20 px line.
    var text_role : TextRole
    @make func make(text : string_view, href : string_view, test_id : string_view = "", underline : bool = true, icon : u32 = 0u32, text_role : TextRole = TextRole.Body) : LinkProps {
        return LinkProps{text:text,href:href,test_id:test_id,underline:underline,icon:icon,text_role:text_role}
    }
}
public func link(b : &mut ViewBuilder, key : Key, props : LinkProps) : NodeId {
    var dec=0u8;if(props.underline){dec=TEXT_DECORATION_UNDERLINE}
    var spans=vector<RichSpan>()
    spans.push(RichSpan{text:props.text,style:rich_style_inherit(),color:ColorToken.Primary,background:ColorToken.Transparent,link:Option.Some<string_view>(props.href),decoration:dec,color_raw:Color{r:0u8,g:0u8,b:0u8,a:0u8},background_raw:Color{r:0u8,g:0u8,b:0u8,a:0u8},use_raw_color:false,use_raw_background:false})
    var tst=Style.new().text(props.text_role).foreground(ColorToken.Primary)
    var n : NodeId
    if(props.icon!=0u32) {
        n=b.row(key,Style.new().gap(Space.XS).align_items(Align.Center))
        var ic=icon(b,key_of("link_icon",key.hash()),IconProps.make(IconId.make(props.icon),"",Space.XS,ColorToken.Primary));b.child(n,ic)
        var t=b.rich_text_styled(key_of("link_text",key.hash()),spans.as_span(),tst);b.child(n,t)
    } else {
        n=b.rich_text_styled(key,spans.as_span(),tst)
    }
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
// `Outline` is the bordered-on-surface secondary action (white surface + 1 px
// border). `Secondary` stays the filled grey chip; forms that pair a submit
// with GitHub/Google-style buttons need the outline shape and had no way to
// express it before.
public enum ButtonVariant { Primary, Secondary, Ghost, Danger, GhostDanger, GhostNeutral, Outline }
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
    switch(v){ButtonVariant.Primary=>{return ColorToken.Primary}ButtonVariant.Danger=>{return ColorToken.Danger}ButtonVariant.Ghost=>{return ColorToken.Transparent}ButtonVariant.GhostDanger=>{return ColorToken.Transparent}ButtonVariant.GhostNeutral=>{return ColorToken.Transparent}ButtonVariant.Secondary=>{return ColorToken.Secondary}ButtonVariant.Outline=>{return ColorToken.SurfaceRaised}}
    return ColorToken.Secondary
}
func button_fg(v : ButtonVariant) : ColorToken {
    switch(v){ButtonVariant.Primary=>{return ColorToken.OnPrimary}ButtonVariant.Danger=>{return ColorToken.OnDanger}ButtonVariant.Ghost=>{return ColorToken.Primary}ButtonVariant.GhostDanger=>{return ColorToken.Danger}ButtonVariant.GhostNeutral=>{return ColorToken.OnSurfaceMuted}ButtonVariant.Secondary=>{return ColorToken.OnSecondary}ButtonVariant.Outline=>{return ColorToken.OnSurface}}
    return ColorToken.OnSecondary
}
func button_border(v : ButtonVariant) : Border {
    if(v==ButtonVariant.Outline) { return Border{width:1.0f,color:ColorToken.Border} }
    return Border{width:0.0f,color:ColorToken.Transparent}
}
func control_pad(s : ControlSize) : Space { if(s==ControlSize.Sm){return Space.MD};if(s==ControlSize.Lg){return Space.LG};return Space.MD }
// Box heights follow the theme's control tokens (32 / 36 / 40). The old Lg
// value made a 48 px button next to 40 px Lg inputs, so no form could align
// its submit action with its fields.
func control_h(s : ControlSize) : float { if(s==ControlSize.Sm){return 24.0f};if(s==ControlSize.Lg){return 32.0f};return 28.0f }
// Glyph size tracks the control box rather than a fixed token. Buckets are
// monotonic in box size: 32/36 -> 16, 40 -> 20, 48+ -> 24, and smaller boxes
// step down without the old 28->16 / 34->14 discontinuity.
func icon_space_for_box(box : float) : Space {
    if(box>=48.0f){return Space.LG}
    if(box>=40.0f){return Space.MD}
    if(box>=32.0f){return Space.SM}
    if(box>=24.0f){return Space.XS}
    if(box>=20.0f){return Space.XXS}
    return Space.XXS
}
func control_states(b : &mut ViewBuilder, n : NodeId) {
    var spec=AnimationSpec{duration:Duration{ms:0.0f},easing:Easing.Linear,delay:Duration{ms:0.0f},repeat:0u32,alternate:false}
    b.animate_state(n,WidgetState.Focus,Style.new().border(Border{width:2.0f,color:ColorToken.FocusRing}),spec)
    b.animate_state(n,WidgetState.Hover,Style.new().background(ColorToken.SurfaceRaised),spec)
    b.animate_state(n,WidgetState.Pressed,Style.new().background(ColorToken.SurfaceSunken),spec)
}
func control_states_variant(b : &mut ViewBuilder, n : NodeId, variant : ButtonVariant) {
    var spec=AnimationSpec{duration:Duration{ms:0.0f},easing:Easing.Linear,delay:Duration{ms:0.0f},repeat:0u32,alternate:false}
    b.animate_state(n,WidgetState.Focus,Style.new().border(Border{width:2.0f,color:ColorToken.FocusRing}),spec)
    if(variant==ButtonVariant.Danger){
        b.animate_state(n,WidgetState.Hover,Style.new().background(ColorToken.Danger).border(Border{width:1.0f,color:ColorToken.OnDanger}),spec)
        b.animate_state(n,WidgetState.Pressed,Style.new().background(ColorToken.Danger).border(Border{width:2.0f,color:ColorToken.OnDanger}),spec)
    } else if(variant==ButtonVariant.Primary){
        b.animate_state(n,WidgetState.Hover,Style.new().background(ColorToken.PrimaryHover),spec)
        b.animate_state(n,WidgetState.Pressed,Style.new().background(ColorToken.PrimaryPressed),spec)
    } else if(variant==ButtonVariant.Ghost){
        b.animate_state(n,WidgetState.Hover,Style.new().background(ColorToken.SurfaceSunken),spec)
        b.animate_state(n,WidgetState.Pressed,Style.new().background(ColorToken.Selection),spec)
    } else if(variant==ButtonVariant.GhostNeutral){
        b.animate_state(n,WidgetState.Hover,Style.new().background(ColorToken.SurfaceSunken),spec)
        b.animate_state(n,WidgetState.Pressed,Style.new().background(ColorToken.Selection),spec)
    } else if(variant==ButtonVariant.GhostDanger){
        b.animate_state(n,WidgetState.Hover,Style.new().background(ColorToken.SurfaceSunken),spec)
        b.animate_state(n,WidgetState.Pressed,Style.new().background(ColorToken.Selection),spec)
    } else if(variant==ButtonVariant.Outline){
        b.animate_state(n,WidgetState.Hover,Style.new().background(ColorToken.SurfaceSunken).border(Border{width:1.0f,color:ColorToken.BorderStrong}),spec)
        b.animate_state(n,WidgetState.Pressed,Style.new().background(ColorToken.SurfaceSunken),spec)
    } else {
        b.animate_state(n,WidgetState.Hover,Style.new().background(ColorToken.Secondary).border(Border{width:1.0f,color:ColorToken.BorderStrong}),spec)
        b.animate_state(n,WidgetState.Pressed,Style.new().background(ColorToken.SurfaceSunken),spec)
    }
}
@retained
public func control_sem(role : Role, label : string_view, disabled : bool, checked : bool, selected : bool) : Semantics {
    var s=kit_sem(role,label);s.states.disabled=disabled;s.states.checked=checked;s.states.selected=selected;s.states.focusable=true;s.actions.press=true;s.actions.focus=true;return s
}
// Additive per-button visual overrides. Every field is a no-op default, so a
// default-constructed ButtonStyle changes nothing and the plain button() keeps
// its exact size/theme appearance. This is the per-component hook that lets a
// design system request a stadium shape or custom metrics/label type for one
// button without remapping shared theme tokens such as Radius.LG, which cards,
// fields, menus and dialogs also read. `radius` defaults to the historical LG;
// zero height_px/pad_x_px/label_height_px mean "use the current size/theme
// default"; label_role_set/label_style optionally override the label role and
// fully-resolved label style (typographic values stay theme/token supplied).
// Construct with ButtonStyle.make(...) and pass to button_styled(); the plain
// button() uses the defaults. New fields are appended after the existing
// ButtonProps.make contract, which is unchanged.
@direct_init public struct ButtonStyle {
    var radius : Radius
    var height_px : float
    var pad_x_px : float
    var label_height_px : float
    var label_role : TextRole
    var label_role_set : bool
    var label_style : Option<TextStyle>
    // Additive explicit per-button color/border/elevation overrides. Every one
    // defaults to None, so a default ButtonStyle changes nothing and button()
    // renders byte-for-byte as before. Set Some(...) after make() to override the
    // ButtonVariant token colors for THIS button only. Colors are raw,
    // palette-agnostic values (use Color.rgba(...)); core defines no MD3/brand
    // roles and performs no global token remap. `border_width` overrides the
    // variant border width in logical px; `elevation` reuses Style.shadow.
    var bg : Option<Color>
    var fg : Option<Color>
    var border_color : Option<Color>
    var border_width : Option<float>
    var elevation : Option<Elevation>
    @make func make(radius : Radius = Radius.LG, height_px : float = 0.0f, pad_x_px : float = 0.0f, label_height_px : float = 0.0f, label_role : TextRole = TextRole.Label, label_role_set : bool = false) : ButtonStyle {
        return ButtonStyle{radius:radius,height_px:height_px,pad_x_px:pad_x_px,label_height_px:label_height_px,label_role:label_role,label_role_set:label_role_set,label_style:Option.None<TextStyle>(),bg:Option.None<Color>(),fg:Option.None<Color>(),border_color:Option.None<Color>(),border_width:Option.None<float>(),elevation:Option.None<Elevation>()}
    }
}
public func button(b : &mut ViewBuilder, key : Key, props : ButtonProps) : NodeId {
    return button_styled(b, key, props, ButtonStyle.make())
}
// Extended button entry point: same Props, stable keys, commands and semantics
// as button(), with additive per-component shape, metrics and label-style
// overrides. button() delegates here with a default ButtonStyle, so this is the
// single render path and default buttons render byte-for-byte as before.
public func button_styled(b : &mut ViewBuilder, key : Key, props : ButtonProps, ov : ButtonStyle) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var pad_s=control_pad(props.size)
    var box_h=(control_h(props.size)+8.0f)*ts
    if(ov.height_px>0.0f){box_h=ov.height_px*ts}
    var rad=ov.radius
    var st=Style.new().height(Dim.Px(box_h))
    if(ov.pad_x_px>0.0f){
        // Fixed-height, center-justified control: horizontal-only padding uses
        // zero vertical insets (same as the text-field chrome), so an explicit
        // metric is independent of the size token's vertical padding.
        st=st.padding(Insets{left:ov.pad_x_px*ts,top:0.0f,right:ov.pad_x_px*ts,bottom:0.0f})
    } else {
        st=st.padding_all(pad_s)
    }
    st=st.gap(Space.XS).align_items(Align.Center).justify(Justify.Center).background(button_bg(props.variant)).foreground(button_fg(props.variant)).border(button_border(props.variant)).radius(rad)
    // Additive per-button explicit color/border/elevation overrides. Each arm is
    // a no-op when its Option is None, so the default chain above is unchanged.
    // Raw Colors/numbers/Elevation are caller-supplied (palette-agnostic); no
    // core token roles are added and no global theme token is remapped.
    switch(ov.bg){Some(c)=>{st=st.background_color(c)}None()=>{}}
    switch(ov.fg){Some(c)=>{st=st.foreground_color(c)}None()=>{}}
    switch(ov.border_width){Some(w)=>{var vb=button_border(props.variant);st=st.border(Border{width:w,color:vb.color})}None()=>{}}
    switch(ov.border_color){Some(c)=>{st=st.border_color(c)}None()=>{}}
    switch(ov.elevation){Some(e)=>{st=st.shadow(e)}None()=>{}}
    var n=b.row(key,st)
    if(props.icon!=0u32){var i=icon(b,key_of("btn_icon",key.id()),IconProps.make(IconId.make(props.icon),"",icon_space_for_box(box_h),button_fg(props.variant)));b.child(n,i)}
    var text=props.label
    if(props.loading){text="…"}
    // Label typography scales with the control: the Lg (40 px) action uses the
    // 14/20 semibold body-strong role, Sm/Md keep the compact 13/18 label.
    // (16/24 H4 overflowed the 40 px box once Lg followed the control token.)
    var trole=TextRole.Label;var th=18.0f
    if(props.size==ControlSize.Lg){trole=TextRole.BodyStrong;th=20.0f}
    if(ov.label_role_set){trole=ov.label_role}
    if(ov.label_height_px>0.0f){th=ov.label_height_px}
    var tst=Style.new().height(Dim.Px(th*ts)).max_width(160.0f*ts).text(trole).foreground(button_fg(props.variant)).text_overflow(TextOverflow.Ellipsis)
    // Optional fully-resolved label style (size/weight/tracking/...). None keeps
    // the theme role above; Style.text_style replaces the resolved role style.
    switch(ov.label_style){Some(lst)=>{tst=tst.text_style(lst)}None()=>{}}
    // Optional explicit content/label color override (same raw Color as the
    // container foreground above); None keeps the variant token foreground.
    switch(ov.fg){Some(c)=>{tst=tst.foreground_color(c)}None()=>{}}
    // The design uses a 6px icon/text gap; Space has no 6px step, so add the
    // missing 2px as a leading margin on the label.
    if(props.icon!=0u32){tst=tst.margin(Insets{left:2.0f*ts,top:0.0f,right:0.0f,bottom:0.0f})}
    var t=b.text(key_of("btn_label",key.id()),text,tst);b.child(n,t)
    b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};if(props.command.is_valid()){b.command(n,props.command)}
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    control_states_variant(b,n,props.variant);var sem=control_sem(Role.Button,props.label,props.disabled,false,false);sem.states.busy=props.loading;b.semantics(n,sem)
    return n
}
public enum IconButtonShape { Square, Round }
@direct_init public struct IconButtonProps {
    var icon : IconId
    var label : string_view
    var variant : ButtonVariant
    var size : ControlSize
    var disabled : bool
    var command : CommandId
    var test_id : string_view
    // Additive: a circular shape and an explicit box override. `size_px` lets
    // dense toolbars request 24x24 without inventing another ControlSize.
    var shape : IconButtonShape
    var size_px : float
    // Additive notification indicator drawn as an overlay dot in the corner.
    var notification : bool
    var notification_tone : ColorToken
    @make func make(icon : IconId, label : string_view, command : CommandId, variant : ButtonVariant = ButtonVariant.Secondary, size : ControlSize = ControlSize.Md, disabled : bool = false, test_id : string_view = "", shape : IconButtonShape = IconButtonShape.Square, size_px : float = 0.0f, notification : bool = false, notification_tone : ColorToken = ColorToken.Danger) : IconButtonProps {
        return IconButtonProps{icon:icon,label:label,variant:variant,size:size,disabled:disabled,command:command,test_id:test_id,shape:shape,size_px:size_px,notification:notification,notification_tone:notification_tone}
    }
}
public func icon_button(b : &mut ViewBuilder, key : Key, props : IconButtonProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var box=(control_h(props.size)+8.0f)*ts
    if(props.size_px>0.0f){box=props.size_px*ts}
    var rad=Radius.MD;if(props.shape==IconButtonShape.Round){rad=Radius.Full}
    var n=b.row(key,Style.new().width(Dim.Px(box)).height(Dim.Px(box)).align_items(Align.Center).justify(Justify.Center).background(button_bg(props.variant)).foreground(button_fg(props.variant)).radius(rad))
    var isz=icon_space_for_box(box)
    var i=icon(b,key_of("ib_icon",key.id()),IconProps.make(props.icon,props.label,isz,button_fg(props.variant)));b.child(n,i)
    if(props.notification) {
        var ds=8.0f*ts
        var dot=b.row(key_of("ib_dot",key.id()),Style.new().width(Dim.Px(ds)).height(Dim.Px(ds)).radius(Radius.Full).background(props.notification_tone).position(Position.Absolute(Dim.Px(4.0f*ts),Dim.Px(4.0f*ts),Dim.Auto(),Dim.Auto())))
        b.child(n,dot)
        if(props.test_id.size()>0u){var dtid=string();dtid.append_view(&props.test_id);dtid.append_view("_dot");b.test_id(dot,dtid.to_view())}
    }
    b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};if(props.command.is_valid()){b.command(n,props.command)}
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    control_states(b,n);b.semantics(n,control_sem(Role.Button,props.label,props.disabled,false,false));return n
}
@direct_init public struct ToggleProps { var label:string_view;var checked:bool;var disabled:bool;var command:CommandId;var test_id:string_view;var label_tone:ColorToken;var label_strike:bool; @make func make(label:string_view,command:CommandId,checked:bool=false,disabled:bool=false,test_id:string_view="",label_tone:ColorToken=ColorToken.OnSurface,label_strike:bool=false) : ToggleProps { return ToggleProps{label:label,checked:checked,disabled:disabled,command:command,test_id:test_id,label_tone:label_tone,label_strike:label_strike} } }
func selection_row(b:&mut ViewBuilder,key:Key,label:string_view,role:Role,checked:bool,selected:bool,disabled:bool,command:CommandId,test_id:string_view,label_tone:ColorToken,label_strike:bool) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    // The focusable row keeps the 24 px minimum interactive target while the
    // marker itself stays 18 px and is centred in it.
    var n=b.row(key,Style.new().height(Dim.Px(24.0f*ts)).gap(Space.SM).align_items(Align.Center).radius(Radius.SM))
    var is_radio=role==Role.Radio
    var on=checked||selected
    var border_col=ColorToken.BorderStrong;var fill_col=ColorToken.Transparent;var bwidth=1.5f
    if(on){border_col=ColorToken.Primary;bwidth=2.0f}
    if(checked && !is_radio){fill_col=ColorToken.Primary}
    // A radio is a ring plus a dot: the marker stays on the surface colour and
    // only the inner dot takes the Primary fill.
    if(is_radio){fill_col=ColorToken.SurfaceRaised}
    var rad=Radius.SM;if(is_radio){rad=Radius.Full}
    // Internal keys derive from both the key label hash and its id: key(label)
    // has id 0 (so two different labels need the hash), while two key_of()
    // controls share the label hash (so they need the id).
    var kh=key.hash()
    var kid=key.id()
    var mark=b.row(key_pair("selection_mark",kid,kh),Style.new().width(Dim.Px(18.0f*ts)).height(Dim.Px(18.0f*ts)).align_items(Align.Center).justify(Justify.Center).radius(rad).background(fill_col).border(Border{width:bwidth,color:border_col}))
    if(checked && !is_radio) {
        var cf=icon_find("check")
        if(cf is Option.Some){var Some(ci)=cf else return n;var ch=b.icon(key_pair("selection_check",kid,kh),ci,Style.new().width(Dim.Px(12.0f*ts)).height(Dim.Px(12.0f*ts)).foreground(ColorToken.OnPrimary));var csem=kit_sem(Role.Image,"");csem.states.hidden=true;b.semantics(ch,csem);b.child(mark,ch)} else { }
    } else if(selected && is_radio) {
        var dot=b.row(key_pair("selection_dot",kid,kh),Style.new().width(Dim.Px(8.0f*ts)).height(Dim.Px(8.0f*ts)).radius(Radius.Full).background(ColorToken.Primary));b.child(mark,dot)
    }
    b.child(n,mark)
    if(label.size()>0u){
        var lst=Style.new().height(Dim.Px(18.0f*ts)).width(Dim.Fill()).text(TextRole.Body).foreground(label_tone).text_overflow(TextOverflow.Ellipsis)
        var t : NodeId
        if(label_strike){
            var span=TextSpan{text:label,role:TextRole.Body,color:label_tone,weight:FontWeight.Regular,italic:false,family:FontFamily.Ui,features:TextFeatures{ligatures:false,tabular_numbers:false,slashed_zero:false,stylistic_set:0u8,raw_tags:zeroed<[0]u32>()},link:Option.None<string_view>(),decoration:TEXT_DECORATION_STRIKETHROUGH}
            var spans=vector<TextSpan>();spans.push(span)
            t=b.rich_text(key_pair("selection_label",kid,kh),spans.as_span(),lst)
        } else {
            t=b.text(key_pair("selection_label",kid,kh),label,lst)
        }
        b.child(n,t)
    }
    b.focusable(n,0i32);if(disabled){b.disabled(n,true)};if(command.is_valid()){b.command(n,command)}
    if(test_id.size()>0u){b.test_id(n,test_id)}
    control_states(b,n);b.semantics(n,control_sem(role,label,disabled,checked,selected));return n
}
public func toggle(b:&mut ViewBuilder,key:Key,props:ToggleProps) : NodeId { return selection_row(b,key,props.label,Role.Switch,props.checked,false,props.disabled,props.command,props.test_id,props.label_tone,props.label_strike) }
@direct_init public struct CheckboxProps { var label:string_view;var checked:bool;var disabled:bool;var command:CommandId;var test_id:string_view;var label_tone:ColorToken;var label_strike:bool; @make func make(label:string_view,command:CommandId,checked:bool=false,disabled:bool=false,test_id:string_view="",label_tone:ColorToken=ColorToken.OnSurface,label_strike:bool=false) : CheckboxProps { return CheckboxProps{label:label,checked:checked,disabled:disabled,command:command,test_id:test_id,label_tone:label_tone,label_strike:label_strike} } }
public func checkbox(b:&mut ViewBuilder,key:Key,props:CheckboxProps) : NodeId { return selection_row(b,key,props.label,Role.Checkbox,props.checked,false,props.disabled,props.command,props.test_id,props.label_tone,props.label_strike) }
@direct_init public struct RadioProps { var label:string_view;var selected:bool;var disabled:bool;var command:CommandId;var test_id:string_view;var label_tone:ColorToken;var label_strike:bool; @make func make(label:string_view,command:CommandId,selected:bool=false,disabled:bool=false,test_id:string_view="",label_tone:ColorToken=ColorToken.OnSurface,label_strike:bool=false) : RadioProps { return RadioProps{label:label,selected:selected,disabled:disabled,command:command,test_id:test_id,label_tone:label_tone,label_strike:label_strike} } }
public func radio(b:&mut ViewBuilder,key:Key,props:RadioProps) : NodeId { return selection_row(b,key,props.label,Role.Radio,false,props.selected,props.disabled,props.command,props.test_id,props.label_tone,props.label_strike) }
@direct_init public struct SwitchProps { var label:string_view;var checked:bool;var disabled:bool;var command:CommandId;var test_id:string_view; @make func make(label:string_view,command:CommandId,checked:bool=false,disabled:bool=false,test_id:string_view="") : SwitchProps { return SwitchProps{label:label,checked:checked,disabled:disabled,command:command,test_id:test_id} } }
public func switch_control(b:&mut ViewBuilder,key:Key,props:SwitchProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var n=b.row(key,Style.new().width(Dim.Fill()).padding(Insets{left:0.0f,top:4.0f*ts,right:0.0f,bottom:4.0f*ts}).gap(Space.SM).align_items(Align.Center).radius(Radius.SM))
    var t=b.text(key_of("label",key.id()),props.label,Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap).max_lines(2u16).text_overflow(TextOverflow.Ellipsis));b.child(n,t)
    var track_bg=ColorToken.BorderStrong;if(props.checked){track_bg=ColorToken.Primary}
    var track_pad=2.0f*ts
    var tj=Justify.Start;if(props.checked){tj=Justify.End}
    var track=b.row(key_of("switch_track",key.id()),Style.new().width(Dim.Px(36.0f*ts)).height(Dim.Px(20.0f*ts)).padding(Insets{left:track_pad,top:track_pad,right:track_pad,bottom:track_pad}).align_items(Align.Center).justify(tj).background(track_bg).radius(Radius.Full))
    var knob_bg=ColorToken.SurfaceRaised;if(props.checked){knob_bg=ColorToken.OnPrimary}
    var knob=b.row(key_of("switch_knob",key.id()),Style.new().width(Dim.Px(16.0f*ts)).height(Dim.Px(16.0f*ts)).radius(Radius.Full).background(knob_bg));b.child(track,knob);b.child(n,track)
    b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};if(props.command.is_valid()){b.command(n,props.command)}
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    control_states(b,n);b.semantics(n,control_sem(Role.Switch,props.label,props.disabled,props.checked,false));return n
}
@direct_init public struct RadioGroupProps { var label:string_view;var options:&[string_view];var selected:u32;var disabled:bool;var command_base:CommandId;var test_id:string_view; @make func make(label:string_view,options:&[string_view],selected:u32,command_base:CommandId,disabled:bool=false,test_id:string_view="") : RadioGroupProps { return RadioGroupProps{label:label,options:options,selected:selected,disabled:disabled,command_base:command_base,test_id:test_id} } }
public func radio_group(b:&mut ViewBuilder,key:Key,props:RadioGroupProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var c=b.column(key,Style.new().gap(Space.XS))
    if(props.label.size()>0u){var lt=b.text(key_of("radio_group_label",key.hash()),props.label,Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(c,lt)}
    var i:size_t=0u
    while(i<props.options.size()){var opt=props.options[i];var cmd=CommandId.make(props.command_base.raw()+i as u32);var n=radio(b,key_of("radio",((key.id()<<8u64)|(i as u64))),RadioProps.make(opt,cmd,i==props.selected as size_t,props.disabled));b.control_meta(n,ControlMeta.make(ControlKind.RadioGroup,0.0f,0.0f,0.0f,0.0f,true));b.child(c,n);i=i+1u}
    if(props.test_id.size()>0u){b.test_id(c,props.test_id)};b.semantics(c,control_sem(Role.Group,props.label,props.disabled,false,false));return c
}
public type SegmentedIconList = &[u32]
public type SegmentedIdList = &[string_view]
func segmented_icon_at(icons:Option<SegmentedIconList>, i:size_t) : u32 {
    if(icons is Option.Some){var Some(v)=icons else return 0u32;if(i<v.size()){return v[i]}}
    return 0u32
}
func segmented_test_id_at(ids:Option<SegmentedIdList>, i:size_t) : string_view {
    if(ids is Option.Some){var Some(v)=ids else return "";if(i<v.size()){return v[i]}}
    return ""
}
@direct_init public struct SegmentedControlProps {
    var options:&[string_view]
    var selected:u32
    var disabled:bool
    var command_base:CommandId
    var test_id:string_view
    var height:float
    // Additive per-option metadata. Missing/short slices fall back to the
    // text-only segment and the derived `<test_id>_seg_<i>` id.
    var icons:Option<SegmentedIconList>
    var option_test_ids:Option<SegmentedIdList>
    // Auto keeps the track content-sized (segments request their labels);
    // Fill or Px stretches it and divides the space equally.
    var width:Dim
    @make func make(options:&[string_view],selected:u32,command_base:CommandId,disabled:bool=false,test_id:string_view="",height:float=0.0f,width:Dim=Dim.Auto()) : SegmentedControlProps {
        return SegmentedControlProps{options:options,selected:selected,disabled:disabled,command_base:command_base,test_id:test_id,height:height,icons:Option.None(),option_test_ids:Option.None(),width:width}
    }
}
public func segmented_control(b:&mut ViewBuilder,key:Key,props:SegmentedControlProps) : NodeId {
    var sts=b.frame_data.text_scale;if(sts<=0.0f){sts=1.0f}
    var seg_h=32.0f*sts
    var track_h=Dim.Auto()
    if(props.height>0.0f){seg_h=props.height*sts-4.0f*sts;track_h=Dim.Px(props.height*sts)}
    var stretched=false
    switch(props.width){Auto()=>{} default=>{stretched=true}}
    var track_st=Style.new().height(track_h).padding_all(Space.XXS).gap(Space.XXS).background(ColorToken.SurfaceSunken).radius(Radius.MD)
    switch(props.width){Auto()=>{} default=>{track_st=track_st.width(props.width)}}
    var r=b.row(key,track_st);var i:size_t=0u
    while(i<props.options.size()){
        var bg=ColorToken.Transparent;var fg=ColorToken.OnSurfaceMuted;if(i==props.selected as size_t){bg=ColorToken.SurfaceRaised;fg=ColorToken.OnSurface}
        var seg_st=Style.new().height(Dim.Px(seg_h)).min_width(0.0f).padding(Insets{left:8.0f*sts,top:0.0f,right:8.0f*sts,bottom:0.0f}).grow(1.0f).align_items(Align.Center).justify(Justify.Center).background(bg).foreground(fg).radius(Radius.SM).gap(Space.XXS)
        // Auto track: content basis so intrinsic sizing requests the widest
        // label. Stretched track: zero basis so every segment is equal.
        if(stretched){seg_st=seg_st.basis(Dim.Px(0.0f))} else {seg_st=seg_st.basis(Dim.Auto())}
        if(i==props.selected as size_t){seg_st=seg_st.shadow(Elevation.Low)}
        var n=b.row(key_of("seg",((key.id()<<8u64)|(i as u64))),seg_st)
        if(segmented_icon_at(props.icons,i)!=0u32){var ic=icon(b,key_of("seg_icon",((key.id()<<8u64)|(i as u64))),IconProps.make(IconId.make(segmented_icon_at(props.icons,i)),"",Space.XS,fg));b.child(n,ic)}
        var t=b.text(key_of("seg_t",((key.id()<<8u64)|(i as u64))),props.options[i],Style.new().height(Dim.Px(20.0f*sts)).shrink(1.0f).max_lines(1u16).text_overflow(TextOverflow.Ellipsis).text_align(TextAlign.Center).text(TextRole.Label).foreground(fg));b.child(n,t)
        b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};var cmd=CommandId.make(props.command_base.raw()+i as u32);if(cmd.is_valid()){b.command(n,cmd)};control_states(b,n);b.semantics(n,control_sem(Role.Button,props.options[i],props.disabled,false,i==props.selected as size_t));b.control_meta(n,ControlMeta.make(ControlKind.Segmented,0.0f,0.0f,0.0f,0.0f,true))
        if(props.test_id.size()>0u){
            var stid=string()
            if(segmented_test_id_at(props.option_test_ids,i).size()>0u){stid.append_view(&segmented_test_id_at(props.option_test_ids,i))}
            else {stid.append_view(&props.test_id);stid.append_view("_seg_");stid.append_uinteger(i as ubigint)}
            b.test_id(n,stid.to_view())
        }
        b.child(r,n);i=i+1u
    }
    if(props.test_id.size()>0u){b.test_id(r,props.test_id)};return r
}
@direct_init public struct ToggleGroupProps { var options:&[string_view];var selected_mask:u32;var multiple:bool;var disabled:bool;var command_base:CommandId;var test_id:string_view; @make func make(options:&[string_view],selected_mask:u32,command_base:CommandId,multiple:bool=false,disabled:bool=false,test_id:string_view="") : ToggleGroupProps { return ToggleGroupProps{options:options,selected_mask:selected_mask,multiple:multiple,disabled:disabled,command_base:command_base,test_id:test_id} } }
public func toggle_group(b:&mut ViewBuilder,key:Key,props:ToggleGroupProps) : NodeId {
    var r=b.row(key,Style.new().gap(Space.XS));var i:size_t=0u
    while(i<props.options.size()){var bit=(1u32<<(i as u32));var on=(props.selected_mask&bit)!=0u32;var bg=ColorToken.Secondary;var fg=ColorToken.OnSurface;if(on){bg=ColorToken.Primary;fg=ColorToken.OnPrimary};var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var n=b.row(key_of("tg",((key.id()<<8u64)|(i as u64))),Style.new().height(Dim.Px(36.0f*ts)).min_width(32.0f*ts).padding_all(Space.XS).background(bg).foreground(fg).radius(Radius.SM));var t=b.text(key_of("tg_t",((key.id()<<8u64)|(i as u64))),props.options[i],Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Label).foreground(fg));b.child(n,t);b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};var cmd=CommandId.make(props.command_base.raw()+i as u32);if(cmd.is_valid()){b.command(n,cmd)};control_states(b,n);b.semantics(n,control_sem(Role.Button,props.options[i],props.disabled,on,on));b.control_meta(n,ControlMeta.make(ControlKind.ToggleGroup,0.0f,0.0f,0.0f,0.0f,true));b.child(r,n);i=i+1u}
    if(props.test_id.size()>0u){b.test_id(r,props.test_id)};return r
}
@direct_init public struct SliderProps { var label:string_view;var value:float;var min_value:float;var max_value:float;var step:float;var disabled:bool;var command:CommandId;var test_id:string_view;var inline_mode:bool;var value_suffix:string_view;var signed_value:bool;var value_decimals:u8;var compact_value:bool;var thumb_px:float; @make func make(label:string_view,value:float,min_value:float,max_value:float,step:float,command:CommandId,disabled:bool=false,test_id:string_view="",inline_mode:bool=false,value_suffix:string_view="",signed_value:bool=false,value_decimals:u8=255u8,compact_value:bool=false,thumb_px:float=0.0f) : SliderProps { return SliderProps{label:label,value:value,min_value:min_value,max_value:max_value,step:step,disabled:disabled,command:command,test_id:test_id,inline_mode:inline_mode,value_suffix:value_suffix,signed_value:signed_value,value_decimals:value_decimals,compact_value:compact_value,thumb_px:thumb_px} } }
public func slider_value(p:SliderProps) : float {
    var v=p.value;if(v<p.min_value){v=p.min_value};if(v>p.max_value){v=p.max_value};if(p.step>0.0f){var n=(v-p.min_value)/p.step;var q=(n as i32) as float;if(n-q>=0.5f){q=q+1.0f};v=p.min_value+q*p.step;if(v>p.max_value){v=p.max_value}};return v
}
func slider_pow10(d : u8) : u32 { var p=1u32;var i:u8=0u8;while(i<d){p=p*10u32;i=i+1u8};return p }
func slider_decimals(step : float) : u8 {
    if(step<=0.0f){return 0u8}
    var d:u8=0u8;var s=step
    while(s<1.0f && d<4u8){s=s*10.0f;d=d+1u8}
    return d
}
func slider_text(v : float, props : SliderProps) : string {
    var decimals=props.value_decimals
    if(decimals==255u8){decimals=slider_decimals(props.step)}
    var av=v;var neg=v<0.0f;if(neg){av=0.0f-v}
    var suffix=props.value_suffix;var abbreviated=false
    if(props.compact_value && av>=1000.0f){av=av/1000.0f;abbreviated=true;if(suffix.size()==0u){suffix="K"}}
    var p=slider_pow10(decimals)
    var scaled=(av*(p as float)+0.5f) as u32
    var ip=scaled/p;var frac=scaled%p
    var s=string()
    var signed=props.signed_value
    if(props.min_value<0.0f){signed=true}
    if(neg){s.append_view("−")}
    else if(signed && v>0.0f){s.append('+')}
    s.append_uinteger(ip as ubigint)
    if(decimals>0u8){
        s.append('.')
        var div=p/10u32;var dd:u8=0u8
        while(dd<decimals){var digit=frac/div;s.append_uinteger(digit as ubigint);frac=frac%div;if(div>1u32){div=div/10u32};dd=dd+1u8}
    }
    if(suffix.size()>0u){if(!abbreviated){s.append(' ')};s.append_view(&suffix)}
    return s
}
public func slider(b:&mut ViewBuilder,key:Key,props:SliderProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var v=slider_value(props)
    var frac=0.0f;if(props.max_value>props.min_value){frac=(v-props.min_value)/(props.max_value-props.min_value)};if(frac<0.0f){frac=0.0f};if(frac>1.0f){frac=1.0f}
    var vs=slider_text(v,props)
    var n=b.column(key,Style.new().width(Dim.Fill()).gap(Space.XXS))
    // Inline mode is the bare track: no label/value header, for player bars and
    // dense rows where the surrounding chrome already names the control.
    if(!props.inline_mode && props.label.size()>0u) {
        var head=b.row(key_of("sl_head",key.id()),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center))
        var lab=b.text(key_of("sl_label",key.id()),props.label,Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(head,lab)
        var val=b.text(key_of("sl_val",key.id()),vs.to_view(),Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(head,val)
        b.child(n,head)
    }
    var track_h=20.0f;if(props.inline_mode){track_h=16.0f}
    var tw=b.stack(key_of("sl_trackwrap",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(track_h*ts)).align_items(Align.Start).justify(Justify.Center))
    var track=b.row(key_of("sl_track",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(8.0f*ts)).background(ColorToken.BorderStrong).radius(Radius.Full));b.child(tw,track)
    var fw=frac;if(fw<0.02f){fw=0.02f}
    var thumb_px=16.0f*ts;if(props.thumb_px>0.0f){thumb_px=props.thumb_px*ts}
    // The handle lives in a full-height container so it never overflows the
    // track box; the visible bar is the 8px child inside it.
    var fill=b.row(key_of("sl_fill",key.id()),Style.new().width(Dim.Percent(fw)).min_width(thumb_px).height(Dim.Px(thumb_px)).justify(Justify.End).align_items(Align.Center))
    var fbar=b.row(key_of("sl_fillbar",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(8.0f*ts)).background(ColorToken.Primary).radius(Radius.Full));b.child(fill,fbar)
    var thumb=b.row(key_of("sl_thumb",key.id()),Style.new().width(Dim.Px(thumb_px)).height(Dim.Px(thumb_px)).shrink(0.0f).radius(Radius.Full).background(ColorToken.SurfaceRaised).border(Border{width:2.0f,color:ColorToken.Primary}));b.child(fill,thumb)
    b.child(tw,fill);b.child(n,tw)
    b.focusable(n,0i32);if(props.disabled){b.disabled(n,true)};if(props.command.is_valid()){b.command(n,props.command)}
    b.control_meta(n,ControlMeta.make(ControlKind.Slider,props.min_value,props.max_value,props.step,v,false))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    control_states(b,n);var s=control_sem(Role.Slider,props.label,props.disabled,false,false);s.value=vs.to_view();s.actions.increment=true;s.actions.decrement=true;s.actions.set_value=true;b.semantics(n,s);return n
}

// P4.4 text input family. The builder is controlled: `value` is the app's
// value, while the P2.4 edit model is seeded by `text_input_begin` on focus.
public func text_input_default_style() : TextStyle {
    return TextStyle {
        family : FontFamily.Ui, family_name : string_view(""), size : 0.0f,
        weight : FontWeight.Regular, italic : false, line_height : 0.0f,
        letter_spacing : 0.0f,
        features : TextFeatures { ligatures : false, tabular_numbers : false, slashed_zero : false, stylistic_set : 0u8, raw_tags : zeroed<[0]u32>() },
        tab_size : 4u8
    }
}

public struct TextInputProps {
    var label : string_view
    var hint : string_view
    var error : string_view
    var placeholder : string_view
    var prefix : string_view
    var suffix : string_view
    var value : string_view
    var max_length : u32
    var show_count : bool
    var clearable : bool
    var read_only : bool
    var disabled : bool
    var secure : bool
    var required : bool
    var invalid : bool
    var command : CommandId
    var change_command : CommandId
    var clear_command : CommandId
    var test_id : string_view
    // Additive leading icon slot (e.g. a search magnifier) rendered inside the
    // field before any text prefix. 0 means no icon.
    var leading_icon : u32
    // Additive: control height (Sm 32 / Md 36 / Lg 40) instead of one fixed
    // 36 px row; callers can also restyle the inner row through field_style.
    var size : ControlSize
    // Additive: hide the visible form label while keeping it as the a11y name.
    var label_visible : bool
    // Additive: merged over the inner field row (background, radius, border...).
    var field_style : Style
    // Additive: when size > 0, overrides the value/placeholder text style.
    var text_override : TextStyle
    @make func make(label : string_view, value : string_view, command : CommandId, change_command : CommandId, clear_command : CommandId, placeholder : string_view = "", hint : string_view = "", error : string_view = "", prefix : string_view = "", suffix : string_view = "", max_length : u32 = 0u32, show_count : bool = false, clearable : bool = false, read_only : bool = false, disabled : bool = false, secure : bool = false, required : bool = false, invalid : bool = false, test_id : string_view = "", leading_icon : u32 = 0u32, size : ControlSize = ControlSize.Md, label_visible : bool = true, field_style : Style = zeroed<Style>()) : TextInputProps {
        return TextInputProps{label:label,hint:hint,error:error,placeholder:placeholder,prefix:prefix,suffix:suffix,value:value,max_length:max_length,show_count:show_count,clearable:clearable,read_only:read_only,disabled:disabled,secure:secure,required:required,invalid:invalid,command:command,change_command:change_command,clear_command:clear_command,test_id:test_id,leading_icon:leading_icon,size:size,label_visible:label_visible,field_style:field_style,text_override:text_input_default_style()}
    }
}
public struct NumberFieldProps {
    var input : TextInputProps
    var min_value : float
    var max_value : float
    var step : float
    var invalid : bool
    @make func make(input : TextInputProps, min_value : float = 0.0f, max_value : float = 0.0f, step : float = 1.0f, invalid : bool = false) : NumberFieldProps {
        return NumberFieldProps{input:input,min_value:min_value,max_value:max_value,step:step,invalid:invalid}
    }
}
func text_mask_secret(value : string_view) : string {
    var out=string()
    var i:size_t=0u
    while(i<value.size()) {
        var b=unsafe(value.data()[i]) as u8
        if((b & 0xC0u8) != 0x80u8) { out.append_view("•") }
        i=i+1u
    }
    return out
}
func text_char_count(value : string_view) : u32 {
    var n=0u32;var i:size_t=0u
    while(i<value.size()){var b=unsafe(value.data()[i]) as u8;if((b & 0xC0u8)!=0x80u8){n=n+1u32};i=i+1u}
    return n
}
func text_count_text(value : string_view, max_length : u32) : string {
    var out=string(); out.append_uinteger(text_char_count(value) as ubigint)
    if(max_length > 0u32) { out.append('/'); out.append_uinteger(max_length as ubigint) }
    return out
}
public func number_parse(text : string_view) : Option<float> {
    var r=text.to_float()
    switch(r) { Ok(v)=>{ if(v==v) { return Option.Some<float>(v) } } Err(_)=>{ } }
    return Option.None<float>()
}
public func number_clamp(value : float, min_value : float, max_value : float, step : float) : float {
    var v=value
    if(max_value>min_value) { if(v<min_value){v=min_value}; if(v>max_value){v=max_value} }
    if(step>0.0f) { var n=(v-min_value)/step; var q=(n as i32) as float; if(n-q>=0.5f){q=q+1.0f}; v=min_value+q*step; if(max_value>min_value && v>max_value){v=max_value} }
    return v
}
public func text_input_edit_key(key : Key) : Key { return key_of("value",key.id()) }
public func text_input_begin(ctx : &mut UiCtx, key : Key, props : TextInputProps) : Result<Unit,UiError> {
    var ek=text_input_edit_key(key)
    var st=ctx.text_state(ek)
    if(st is Option.Some) { ctx.set_edit_options(ek,props.secure,props.read_only,props.max_length); return Result.Ok<Unit,UiError>(Unit{}) }
    return ctx.begin_edit(ek,props.value,props.secure,props.read_only,props.max_length)
}
func hide_text_node_semantics(b : &mut ViewBuilder, n : NodeId) {
    var hs=ui_internal::semantics_empty();hs.states.hidden=true;b.semantics(n,hs)
}
func text_field(b : &mut ViewBuilder, key : Key, props : TextInputProps, rows : u32, role : Role, secure : bool, submit_enter : bool, submit_ctrl_enter : bool, force_invalid : bool) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var bad=props.invalid || force_invalid || props.error.size()>0u
    var root=b.column(key_of("input",key.hash()),Style.new().width(Dim.Fill()).gap(Space.SM))
    var label_node=zeroed<NodeId>()
    if(props.label.size()>0u && props.label_visible) {
        var lab=string();lab.append_view(&props.label);if(props.required){lab.append_view(" *")}
        var l=b.text(key_of("label",key.id()),lab.to_view(),Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(root,l);label_node=l
    }
    var field_h=(36.0f*ts)
    if(props.size==ControlSize.Sm){field_h=(32.0f*ts)} else if(props.size==ControlSize.Lg){field_h=(40.0f*ts)}
    if(rows>1u32){field_h=(rows as float*20.0f+16.0f)*ts}
    var border_color=ColorToken.Border;if(bad){border_color=ColorToken.Danger}
    var row_style=Style.new().width(Dim.Fill()).height(Dim.Px(field_h)).padding(Insets{left:12.0f*ts,top:0.0f,right:12.0f*ts,bottom:0.0f}).gap(Space.XS).align_items(Align.Center).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:border_color}).radius(Radius.LG)
    row_style=row_style.merge(props.field_style)
    var row=b.row(key,row_style)
    // The value lives in a clipping content box: single-line text can never
    // paint past the field, and the edit overlay uses this box as its clip.
    var field_content=b.row(key_of("content",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).clip(true).overflow(Overflow.Clip).gap(Space.XS).align_items(Align.Center))
    if(props.leading_icon!=0u32) { var li=icon(b,key_of("leading_icon",key.id()),IconProps.make(IconId.make(props.leading_icon),"",Space.SM,ColorToken.OnSurfaceMuted));b.child(row,li) }
    if(props.prefix.size()>0u) { var p=b.text(key_of("prefix",key.id()),props.prefix,Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(row,p) }
    var shown=props.value
    // The masked value must outlive the builder call: copy_text runs after the
    // edit-key node is created, and a short-lived local made every password
    // longer than SSO read freed heap (garbage glyphs in the field).
    var masked=string()
    if(secure && shown.size()>0u) { masked=text_mask_secret(shown);shown=masked.to_view() }
    var placeholder=false
    if(shown.size()==0u && props.placeholder.size()>0u) { shown=props.placeholder;placeholder=true }
    var value_color=ColorToken.OnSurface;if(placeholder){value_color=ColorToken.OnSurfaceFaint}
    var vstyle=Style.new().height(Dim.Px(20.0f*ts)).width(Dim.Fill()).text(TextRole.Body).foreground(value_color)
    if(props.text_override.size>0.0f){vstyle=vstyle.text_style(props.text_override)}
    if(rows>1u32) { vstyle=vstyle.height(Dim.Px((rows as float*20.0f)*ts)).wrap(WrapMode.Wrap) }
    else { vstyle=vstyle.wrap(WrapMode.NoWrap).max_lines(1u16).text_overflow(TextOverflow.Clip) }
    var edit_key=text_input_edit_key(key)
    if(rows>1u32) {
        var lines=b.column(key_of("lines",key.id()),Style.new().width(Dim.Fill()).gap(Space.None))
        var start:size_t=0u;var li:u32=0u
        while(start<=shown.size()) {
            var e=start;while(e<shown.size() && unsafe(shown.data()[e])!=10u8){e=e+1u}
            var line=shown.subview(start,e)
            var lk=edit_key;if(li>0u32){lk=key_of("line",(key.id()<<8u64)|(li as u64))}
            var ln=b.text(lk,line,Style.new().width(Dim.Fill()).height(Dim.Px(22.0f*ts)).text(TextRole.Body).foreground(value_color).wrap(WrapMode.NoWrap).max_lines(1u16).text_overflow(TextOverflow.Ellipsis));hide_text_node_semantics(b,ln);b.child(lines,ln)
            if(e>=shown.size()){break};start=e+1u;li=li+1u
        }
        b.child(field_content,lines)
    } else { var v=b.text(edit_key,shown,vstyle);hide_text_node_semantics(b,v);b.child(field_content,v) }
    b.child(row,field_content)
    if(props.suffix.size()>0u) { var sf=b.text(key_of("suffix",key.id()),props.suffix,Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(row,sf) }
    if(props.clearable && props.value.size()>0u && !props.read_only && !props.disabled) {
        var clr=b.row(key_of("clear",key.id()),Style.new().width(Dim.Px(24.0f*ts)).height(Dim.Px(24.0f*ts)).align_items(Align.Center).justify(Justify.Center).radius(Radius.SM));var ct=b.text(key_of("clear_text",key.id()),"×",Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurfaceMuted));b.child(clr,ct);b.focusable(clr,0i32);if(props.clear_command.is_valid()){b.command(clr,props.clear_command)};b.semantics(clr,control_sem(Role.Button,"Clear",false,false,false));if(props.test_id.size()>0u){var ctid=string();ctid.append_view(&props.test_id);ctid.append_view("_clear");b.test_id(clr,ctid.to_view())};b.child(row,clr)
    }
    b.child(root,row)
    var desc_node=zeroed<NodeId>()
    if(props.show_count) { var cr=b.row(key_of("count_row",key.id()),Style.new().width(Dim.Fill()).justify(Justify.End));var ct=text_count_text(props.value,props.max_length);var cn=b.text(key_of("count",key.id()),ct.to_view(),Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(cr,cn);b.child(root,cr) }
    if(props.error.size()>0u) { var er=b.text(key_of("error",key.id()),props.error,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.Danger));b.child(root,er);desc_node=er }
    else if(props.hint.size()>0u) { var hi=b.text(key_of("hint",key.id()),props.hint,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(root,hi);desc_node=hi }
    b.focusable(row,0i32);if(props.disabled){b.disabled(row,true)};if(props.command.is_valid()){b.command(row,props.command)};if(props.change_command.is_valid()){b.change_command(row,props.change_command)}
    b.control_meta(row,text_input_meta(submit_enter,submit_ctrl_enter));control_states(b,row)
    var sem=kit_sem(role,props.label);if(props.label.size()==0u && props.placeholder.size()>0u){sem.label=props.placeholder};sem.description=props.hint;sem.error=props.error;sem.value=shown;sem.states.disabled=props.disabled;sem.states.readonly=props.read_only;sem.states.required=props.required;sem.states.invalid=bad;sem.secure=secure;sem.actions.focus=true;sem.actions.set_value=true
    if(label_node.is_valid()){sem.labelled_by=Option.Some<NodeId>(label_node)}
    if(desc_node.is_valid()){sem.described_by=Option.Some<NodeId>(desc_node)}
    b.semantics(row,sem)
    if(props.test_id.size()>0u){b.test_id(root,props.test_id);var rtid=string();rtid.append_view(&props.test_id);rtid.append_view("_input");b.test_id(row,rtid.to_view())}
    return root
}
public func text_input(b : &mut ViewBuilder, key : Key, props : TextInputProps) : NodeId {
    return text_field(b,key,props,1u32,Role.TextField,props.secure,true,false,false)
}
public func text_area(b : &mut ViewBuilder, key : Key, props : TextInputProps, rows : u32 = 3u32) : NodeId {
    return text_field(b,key,props,rows,Role.MultilineTextField,false,false,true,false)
}
public func search_field(b : &mut ViewBuilder, key : Key, props : TextInputProps) : NodeId {
    var p=props;p.clearable=true
    // In a top bar the placeholder is the visible name; showing the form label
    // above the field both duplicates it and breaks the compact bar height. The
    // label still becomes the a11y name through text_field's semantics.
    if(p.placeholder.size()>0u){p.label_visible=false}
    // A search field reads as a recessed well; a caller-supplied field_style
    // still wins over this default.
    p.field_style=Style.new().background(ColorToken.SurfaceSunken).merge(p.field_style)
    return text_field(b,key,p,1u32,Role.SearchBox,false,true,false,false)
}
public func password_field(b : &mut ViewBuilder, key : Key, props : TextInputProps) : NodeId {
    var p=props;p.secure=true
    return text_field(b,key,p,1u32,Role.TextField,true,true,false,false)
}
public func number_field(b : &mut ViewBuilder, key : Key, props : NumberFieldProps) : NodeId {
    var p=props.input;var bad=props.invalid
    if(p.value.size()>0u && number_parse(p.value) is Option.None){bad=true}
    return text_field(b,key,p,1u32,Role.Spinbutton,false,true,false,bad)
}

// P4.9 forms: pure composition over the input/button/alert components. Field
// state (value, errors, disabled) is controlled by the app; the helpers only
// publish structure, required/optional text, and a11y relations.
public struct FormProps {
    var title : string_view
    var description : string_view
    var surface : bool
    var disabled : bool
    var read_only : bool
    var test_id : string_view
    @make func make(title : string_view, description : string_view = "", surface : bool = true, disabled : bool = false, read_only : bool = false, test_id : string_view = "") : FormProps {
        return FormProps{title:title,description:description,surface:surface,disabled:disabled,read_only:read_only,test_id:test_id}
    }
}
public struct FormHandle { var root : NodeId; var body : NodeId }
public func form(b : &mut ViewBuilder, key : Key, props : FormProps) : FormHandle {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var st=Style.new().width(Dim.Fill()).gap(Space.MD)
    if(props.surface){st=st.padding_all(Space.LG).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG)}
    var root=b.column(key,st)
    if(props.title.size()>0u){var t=b.text(key_of("title",key.id()),props.title,Style.new().width(Dim.Fill()).text(TextRole.H3).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(root,t)}
    if(props.description.size()>0u){var d=b.text(key_of("desc",key.id()),props.description,Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(root,d)}
    var body=b.column(key_of("body",key.id()),Style.new().width(Dim.Fill()).gap(Space.MD));b.child(root,body)
    var sem=kit_sem(Role.Form,props.title);sem.description=props.description;sem.states.disabled=props.disabled;sem.states.readonly=props.read_only;b.semantics(root,sem)
    if(props.test_id.size()>0u){b.test_id(root,props.test_id)}
    return FormHandle{root:root,body:body}
}
public struct FormSectionProps {
    var title : string_view
    var description : string_view
    var test_id : string_view
    @make func make(title : string_view, description : string_view = "", test_id : string_view = "") : FormSectionProps {
        return FormSectionProps{title:title,description:description,test_id:test_id}
    }
}
public func form_section(b : &mut ViewBuilder, key : Key, props : FormSectionProps) : NodeId {
    var n=b.column(key,Style.new().width(Dim.Fill()).gap(Space.SM))
    if(props.title.size()>0u){var t=b.text(key_of("title",key.id()),props.title,Style.new().width(Dim.Fill()).text(TextRole.H4).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(n,t)}
    if(props.description.size()>0u){var d=b.text(key_of("desc",key.id()),props.description,Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(n,d)}
    var sem=kit_sem(Role.Group,props.title);sem.description=props.description;b.semantics(n,sem)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public struct FormFieldProps {
    var input : TextInputProps
    var optional : bool
    var autofocus : bool
    var multiline : bool
    var rows : u32
    var test_id : string_view
    @make func make(input : TextInputProps, optional : bool = false, autofocus : bool = false, multiline : bool = false, rows : u32 = 3u32, test_id : string_view = "") : FormFieldProps {
        return FormFieldProps{input:input,optional:optional,autofocus:autofocus,multiline:multiline,rows:rows,test_id:test_id}
    }
}
public struct FormFieldHandle { var root : NodeId; var input_key : Key; var focus_key : Option<Key> }
public func form_field(b : &mut ViewBuilder, key : Key, props : FormFieldProps) : FormFieldHandle {
    var p=props.input
    var label_store=string()
    if(props.optional && !p.required && p.label.size()>0u){
        label_store.append_view(&p.label);label_store.append_view(" (optional)");p.label=label_store.to_view()
    }
    var root : NodeId
    if(props.multiline){root=text_area(b,key,p,props.rows)}else{root=text_input(b,key,p)}
    if(p.label.size()>0u){
        var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
        var lc=ui_internal::view_child_at(b,root,0u32)
        if(lc is Option.Some){
            var Some(ln)=lc else return FormFieldHandle{root:root,input_key:key,focus_key:Option.None<Key>()}
            b.style(ln,Style.new().height(Dim.Px(18.0f*ts)))
        }
    }
    if(props.test_id.size()>0u){b.test_id(root,props.test_id)}
    var fk=Option.None<Key>()
    if(props.autofocus){fk=Option.Some<Key>(key)}
    return FormFieldHandle{root:root,input_key:key,focus_key:fk}
}
public struct FormActionsProps {
    var submit_label : string_view
    var submit_command : CommandId
    var cancel_label : string_view
    var cancel_command : CommandId
    var submit_disabled : bool
    var cancel_disabled : bool
    var submit_variant : ButtonVariant
    var align : Justify
    var test_id : string_view
    @make func make(submit_label : string_view, submit_command : CommandId, cancel_command : CommandId, cancel_label : string_view = "Cancel", submit_disabled : bool = false, cancel_disabled : bool = false, submit_variant : ButtonVariant = ButtonVariant.Primary, align : Justify = Justify.End, test_id : string_view = "") : FormActionsProps {
        return FormActionsProps{submit_label:submit_label,submit_command:submit_command,cancel_label:cancel_label,cancel_command:cancel_command,submit_disabled:submit_disabled,cancel_disabled:cancel_disabled,submit_variant:submit_variant,align:align,test_id:test_id}
    }
}
public func form_actions(b : &mut ViewBuilder, key : Key, props : FormActionsProps) : NodeId {
    var n=b.row(key,Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center).justify(props.align))
    if(props.cancel_label.size()>0u && props.cancel_command.is_valid()){
        var ck=key_of("cancel",(key.id()<<1u64)|0u64)
        var c=button(b,ck,ButtonProps.make(props.cancel_label,props.cancel_command,ButtonVariant.Ghost,ControlSize.Md,0u32,false,props.cancel_disabled));b.child(n,c)
    }
    if(props.submit_label.size()>0u && props.submit_command.is_valid()){
        var sk=key_of("submit",(key.id()<<1u64)|1u64)
        var s=button(b,sk,ButtonProps.make(props.submit_label,props.submit_command,props.submit_variant,ControlSize.Md,0u32,false,props.submit_disabled));b.child(n,s)
    }
    b.semantics(n,kit_sem(Role.Toolbar,"Form actions"))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public struct FormError {
    var field_label : string_view
    var message : string_view
    var command : CommandId
    @make func make(field_label : string_view, message : string_view, command : CommandId) : FormError {
        return FormError{field_label:field_label,message:message,command:command}
    }
}
public struct FormErrorSummaryProps {
    var errors : &[FormError]
    var title : string_view
    var body : string_view
    var close_command : CommandId
    var test_id : string_view
    @make func make(errors : &[FormError], close_command : CommandId, title : string_view = "Please fix the following errors", body : string_view = "", test_id : string_view = "") : FormErrorSummaryProps {
        return FormErrorSummaryProps{errors:errors,title:title,body:body,close_command:close_command,test_id:test_id}
    }
}
public func form_error_summary(b : &mut ViewBuilder, key : Key, props : FormErrorSummaryProps) : NodeId {
    if(props.errors.size()==0u){return zeroed<NodeId>()}
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var n=b.column(key,Style.new().width(Dim.Fill()).gap(Space.XS))
    var summary=alert(b,key_of("alert",key.id()),AlertProps.make(props.title,CommandId.make(0u32),props.close_command,props.body,FeedbackTone.Danger,FeedbackVariant.Soft,ControlSize.Md,"!","",""))
    b.child(n,summary)
    var list=b.column(key_of("errors",key.id()),Style.new().width(Dim.Fill()).gap(Space.XXS));b.child(n,list)
    var i:size_t=0u
    while(i<props.errors.size()){
        var e=props.errors[i]
        var line=string()
        if(e.field_label.size()>0u){line.append_view(&e.field_label);line.append_view(": ")}
        line.append_view(&e.message)
        var row=b.row(key_of("error",(key.id()<<8u64)|(i as u64)),Style.new().width(Dim.Fill()).padding_all(Space.XS).gap(Space.XS).align_items(Align.Start).radius(Radius.SM))
        var mark=b.text(key_of("mark",(key.id()<<8u64)|(i as u64)),"•",Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.Danger));b.child(row,mark)
        var t=b.text(key_of("text",(key.id()<<8u64)|(i as u64)),line.to_view(),Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.Danger).wrap(WrapMode.Wrap));b.child(row,t)
        b.focusable(row,0i32)
        if(e.command.is_valid()){b.command(row,e.command)}
        var sem=kit_sem(Role.ListItem,line.to_view());sem.description=e.field_label;sem.actions.focus=true;if(e.command.is_valid()){sem.actions.press=true};b.semantics(row,sem)
        b.child(list,row)
        i=i+1u
    }
    b.semantics(n,kit_sem(Role.Group,"Validation summary"))
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}

// P4.5 overlays: menu, popover, tooltip and command palette. Open/selected/
// query state is controlled by the app; overlay placement and focus-trap flags
// live on the overlay node metadata.
public struct MenuItemProps {
    var label : string_view
    var shortcut : string_view
    var icon : u32
    var checked : bool
    var disabled : bool
    var danger : bool
    var command : CommandId
    var test_id : string_view
    @make func make(label : string_view, command : CommandId, shortcut : string_view = "", icon : u32 = 0u32, checked : bool = false, disabled : bool = false, danger : bool = false, test_id : string_view = "") : MenuItemProps {
        return MenuItemProps{label:label,shortcut:shortcut,icon:icon,checked:checked,disabled:disabled,danger:danger,command:command,test_id:test_id}
    }
}
public variant MenuEntry {
    Item(value : MenuItemProps)
    Separator()
}
public struct MenuProps {
    var anchor : NodeId
    var open : bool
    var selected : u32
    var items : &[MenuEntry]
    var width : float
    var placement : OverlayPlacement
    var close_command : CommandId
    var test_id : string_view
    @make func make(anchor : NodeId, open : bool, items : &[MenuEntry], close_command : CommandId, selected : u32 = 0u32, width : float = 220.0f, placement : OverlayPlacement = OverlayPlacement.BottomStart, test_id : string_view = "") : MenuProps {
        return MenuProps{anchor:anchor,open:open,selected:selected,items:items,width:width,placement:placement,close_command:close_command,test_id:test_id}
    }
}
public struct PopoverProps {
    var anchor : NodeId
    var open : bool
    var placement : OverlayPlacement
    var gap : float
    var width : float
    var modal : bool
    var close_command : CommandId
    var test_id : string_view
    @make func make(anchor : NodeId, open : bool, close_command : CommandId, placement : OverlayPlacement = OverlayPlacement.BottomStart, gap : float = 6.0f, width : float = 240.0f, modal : bool = false, test_id : string_view = "") : PopoverProps {
        return PopoverProps{anchor:anchor,open:open,placement:placement,gap:gap,width:width,modal:modal,close_command:close_command,test_id:test_id}
    }
}
public struct TooltipProps {
    var anchor : NodeId
    var visible : bool
    var text : string_view
    var placement : OverlayPlacement
    var gap : float
    var max_width : float
    var delay_ms : u32
    var shown_at_ms : double
    var test_id : string_view
    @make func make(anchor : NodeId, visible : bool, text : string_view, placement : OverlayPlacement = OverlayPlacement.TopStart, gap : float = 6.0f, max_width : float = 240.0f, delay_ms : u32 = 500u32, shown_at_ms : double = 0.0, test_id : string_view = "") : TooltipProps {
        return TooltipProps{anchor:anchor,visible:visible,text:text,placement:placement,gap:gap,max_width:max_width,delay_ms:delay_ms,shown_at_ms:shown_at_ms,test_id:test_id}
    }
}
public struct PaletteCommand {
    var label : string_view
    var group : string_view
    var shortcut : string_view
    var icon : u32
    var disabled : bool
    var command : CommandId
    var test_id : string_view
    @make func make(label : string_view, command : CommandId, group : string_view = "", shortcut : string_view = "", icon : u32 = 0u32, disabled : bool = false, test_id : string_view = "") : PaletteCommand {
        return PaletteCommand{label:label,group:group,shortcut:shortcut,icon:icon,disabled:disabled,command:command,test_id:test_id}
    }
}
public struct CommandPaletteProps {
    var open : bool
    var query : string_view
    var commands : &[PaletteCommand]
    var anchor : NodeId
    var selected : u32
    var width : float
    var placement : OverlayPlacement
    var test_id : string_view
    @make func make(open : bool, query : string_view, commands : &[PaletteCommand], anchor : NodeId, selected : u32 = 0u32, width : float = 380.0f, placement : OverlayPlacement = OverlayPlacement.Center, test_id : string_view = "") : CommandPaletteProps {
        return CommandPaletteProps{open:open,query:query,commands:commands,anchor:anchor,selected:selected,width:width,placement:placement,test_id:test_id}
    }
}
func overlay_anchor(a : NodeId) : Option<NodeId> { if(a.is_valid()){return Option.Some<NodeId>(a)};return Option.None<NodeId>() }
func menu_item_row(b : &mut ViewBuilder, key : Key, item : MenuItemProps, selected : bool) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var bg=ColorToken.Transparent;if(selected){bg=ColorToken.Selection}
    var fg=ColorToken.OnSurface;if(item.danger){fg=ColorToken.Danger};if(selected && b.frame_data.theme==ThemeMode.HighContrast){fg=ColorToken.OnPrimary}
    var n=b.row(key,Style.new().width(Dim.Fill()).height(Dim.Px(30.0f*ts)).padding_all(Space.XS).gap(Space.SM).align_items(Align.Center).background(bg).foreground(fg).radius(Radius.SM))
    if(item.icon!=0u32){var ic=icon(b,key_of("mi_icon",key.id()),IconProps.make(IconId.make(item.icon),"",Space.SM,fg));b.child(n,ic)}
    if(item.checked){var ck=b.text(key_of("mi_check",key.id()),"✓",Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(ColorToken.Primary));b.child(n,ck)}
    var lab=b.text(key_of("mi_label",key.id()),item.label,Style.new().height(Dim.Px(22.0f*ts)).width(Dim.Fill()).text(TextRole.Body).foreground(fg));b.child(n,lab)
    if(item.shortcut.size()>0u){var sh=b.text(key_of("mi_shortcut",key.id()),item.shortcut,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(n,sh)}
    b.focusable(n,0i32);if(item.disabled){b.disabled(n,true)};if(item.command.is_valid()){b.command(n,item.command)}
    b.control_meta(n,ControlMeta.make(ControlKind.Menu,0.0f,0.0f,0.0f,0.0f,true));control_states(b,n)
    var sem=kit_sem(Role.MenuItem,item.label);sem.description=item.shortcut;sem.states.disabled=item.disabled;sem.states.checked=item.checked;sem.states.selected=selected;sem.actions.press=true;sem.actions.focus=true;b.semantics(n,sem)
    if(item.test_id.size()>0u){b.test_id(n,item.test_id)}
    return n
}
public func menu(b : &mut ViewBuilder, key : Key, props : MenuProps) : NodeId {
    if(!props.open){return zeroed<NodeId>()}
    var ov=b.overlay(key,OverlayLayer.Menu,overlay_anchor(props.anchor));b.style(ov,Style.new().width(Dim.Px(props.width)).background(ColorToken.SurfaceOverlay).border(Border{width:1.0f,color:ColorToken.BorderStrong}).radius(Radius.MD).shadow(Elevation.High).padding_all(Space.XS))
    b.overlay_options(ov,props.placement,4.0f,true,true,true)
    b.semantics(ov,kit_sem(Role.Menu,"Menu"))
    var i:size_t=0u;var selected_index:u32=0u
    while(i<props.items.size()){
        var e=props.items[i]
        switch(e){Item(item)=>{var n=menu_item_row(b,key_of("menu_item",(key.id()<<8u64)|(i as u64)),item,selected_index==props.selected);b.child(ov,n);selected_index=selected_index+1u32}Separator()=>{var sep=b.row(key_of("menu_sep",(key.id()<<8u64)|(i as u64)),Style.new().width(Dim.Fill()).height(Dim.Px(1.0f)).background(ColorToken.Border));b.child(ov,sep);b.semantics(sep,kit_sem(Role.Separator,""))}}
        i=i+1u
    }
    if(props.test_id.size()>0u){b.test_id(ov,props.test_id)}
    return ov
}
public func popover(b : &mut ViewBuilder, key : Key, props : PopoverProps) : NodeId {
    if(!props.open){return zeroed<NodeId>()}
    var ov=b.overlay(key,OverlayLayer.Popover,overlay_anchor(props.anchor));b.style(ov,Style.new().width(Dim.Px(props.width)).background(ColorToken.SurfaceOverlay).border(Border{width:1.0f,color:ColorToken.BorderStrong}).radius(Radius.MD).shadow(Elevation.High).padding_all(Space.MD))
    b.overlay_options(ov,props.placement,props.gap,true,true,props.modal)
    var ps=kit_sem(Role.Group,"Popover");ps.states.modal=props.modal;b.semantics(ov,ps)
    if(props.test_id.size()>0u){b.test_id(ov,props.test_id)}
    return ov
}
public func tooltip_delay_elapsed(now_ms : double, shown_at_ms : double, delay_ms : u32) : bool { return now_ms - shown_at_ms >= delay_ms as double }
public func tooltip(b : &mut ViewBuilder, key : Key, props : TooltipProps) : NodeId {
    if(!props.visible || props.text.size()==0u){return zeroed<NodeId>()}
    var ov=b.overlay(key,OverlayLayer.Tooltip,overlay_anchor(props.anchor));b.style(ov,Style.new().max_width(props.max_width).background(ColorToken.SurfaceOverlay).border(Border{width:1.0f,color:ColorToken.BorderStrong}).radius(Radius.SM).shadow(Elevation.Medium).padding_all(Space.XS))
    b.overlay_options(ov,props.placement,props.gap,true,true,false)
    var t=b.text(key_of("tooltip_text",key.id()),props.text,Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(ov,t)
    b.semantics(ov,kit_sem(Role.Tooltip,props.text))
    if(props.test_id.size()>0u){b.test_id(ov,props.test_id)}
    return ov
}
func palette_fold(c : u8) : u8 { if(c>=65u8 && c<=90u8){return c+32u8};return c }
public func palette_matches(label : string_view, query : string_view) : bool {
    if(query.size()==0u){return true}
    if(query.size()>label.size()){return false}
    unsafe {
        var i:size_t=0u
        while(i+query.size()<=label.size()){
            var j:size_t=0u
            while(j<query.size()){
                if(palette_fold(label.data()[i+j] as u8)!=palette_fold(query.data()[j] as u8)){break}
                j=j+1u
            }
            if(j==query.size()){return true}
            i=i+1u
        }
    }
    return false
}
public func command_palette(b : &mut ViewBuilder, key : Key, props : CommandPaletteProps) : NodeId {
    if(!props.open){return zeroed<NodeId>()}
    var ov=b.overlay(key,OverlayLayer.Popover,overlay_anchor(props.anchor));b.style(ov,Style.new().width(Dim.Px(props.width)).background(ColorToken.SurfaceOverlay).border(Border{width:1.0f,color:ColorToken.BorderStrong}).radius(Radius.LG).shadow(Elevation.High).padding_all(Space.SM).gap(Space.XS))
    b.overlay_options(ov,props.placement,6.0f,true,true,true)
    b.semantics(ov,kit_sem(Role.Menu,"Command palette"))
    var sk=key_of("palette_search",key.id());var sp=TextInputProps.make("",props.query,CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"Search commands","","","","",0u32,false,false,false,false,false,false,false,"");var search=text_input(b,sk,sp);b.child(ov,search)
    var shown:u32=0u32;var last_group:string_view="";var sel:u32=0u32;var i:size_t=0u
    while(i<props.commands.size()){
        var c=props.commands[i]
        if(palette_matches(c.label,props.query)){
            if(c.group.size()>0u && !c.group.equals(&last_group)){var gh=b.text(key_of("palette_group",(key.id()<<8u64)|(i as u64)),c.group,Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(ov,gh);last_group=c.group}
            var n=menu_item_row(b,key_of("palette_item",(key.id()<<8u64)|(i as u64)),MenuItemProps.make(c.label,c.command,c.shortcut,c.icon,false,c.disabled,false,c.test_id),sel==props.selected);b.child(ov,n);shown=shown+1u32;sel=sel+1u32
        }
        i=i+1u
    }
    if(shown==0u32){var empty=b.text(key_of("palette_empty",key.id()),"No commands",Style.new().height(Dim.Px(24.0f)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(ov,empty)}
    if(props.test_id.size()>0u){b.test_id(ov,props.test_id)}
    return ov
}

// P4.6 modal surfaces: dialogs, sheets, scrim and toast host. All open state,
// commands and veto/close decisions are controlled by the app.
public struct DialogAction {
    var label : string_view
    var command : CommandId
    var variant : ButtonVariant
    var disabled : bool
    var test_id : string_view
    @make func make(label : string_view, command : CommandId, variant : ButtonVariant = ButtonVariant.Secondary, disabled : bool = false, test_id : string_view = "") : DialogAction {
        return DialogAction{label:label,command:command,variant:variant,disabled:disabled,test_id:test_id}
    }
}
public struct DialogProps {
    var open : bool
    var title : string_view
    var description : string_view
    var width : float
    var body_height : float
    var danger : bool
    var modal : bool
    var scrim : bool
    var close_command : CommandId
    var actions : &[DialogAction]
    var test_id : string_view
    @make func make(open : bool, title : string_view, description : string_view, actions : &[DialogAction], close_command : CommandId, width : float = 420.0f, body_height : float = 220.0f, danger : bool = false, modal : bool = true, scrim : bool = true, test_id : string_view = "") : DialogProps {
        return DialogProps{open:open,title:title,description:description,width:width,body_height:body_height,danger:danger,modal:modal,scrim:scrim,close_command:close_command,actions:actions,test_id:test_id}
    }
}
public struct DialogHandle { var root:NodeId; var panel:NodeId; var body:NodeId; var actions:NodeId }
public struct SheetProps {
    var open : bool
    var side : SheetSide
    var size : float
    var title : string_view
    var description : string_view
    var body_height : float
    var modal : bool
    var scrim : bool
    var close_command : CommandId
    var actions : &[DialogAction]
    var test_id : string_view
    @make func make(open : bool, side : SheetSide, size : float, title : string_view, description : string_view, actions : &[DialogAction], close_command : CommandId, body_height : float = 240.0f, modal : bool = true, scrim : bool = true, test_id : string_view = "") : SheetProps {
        return SheetProps{open:open,side:side,size:size,title:title,description:description,body_height:body_height,modal:modal,scrim:scrim,close_command:close_command,actions:actions,test_id:test_id}
    }
}
public struct SheetHandle { var root:NodeId; var panel:NodeId; var body:NodeId; var actions:NodeId }
public enum SheetSide { Left, Right, Bottom }
public enum ToastTone { Info, Success, Warning, Danger }
public struct ToastData {
    var title : string_view
    var body : string_view
    var tone : ToastTone
    var action_label : string_view
    var action_command : CommandId
    var close_command : CommandId
    var duration_ms : u32
    var shown_at_ms : double
    var paused : bool
    var test_id : string_view
    @make func make(title : string_view, body : string_view, tone : ToastTone, action_label : string_view, action_command : CommandId, close_command : CommandId, duration_ms : u32 = 5000u32, shown_at_ms : double = 0.0, paused : bool = false, test_id : string_view = "") : ToastData {
        return ToastData{title:title,body:body,tone:tone,action_label:action_label,action_command:action_command,close_command:close_command,duration_ms:duration_ms,shown_at_ms:shown_at_ms,paused:paused,test_id:test_id}
    }
}
public struct ToastHostProps {
    var toasts : &[ToastData]
    var max_visible : u32
    var placement : OverlayPlacement
    var test_id : string_view
    @make func make(toasts : &[ToastData], max_visible : u32 = 3u32, placement : OverlayPlacement = OverlayPlacement.TopEnd, test_id : string_view = "") : ToastHostProps {
        return ToastHostProps{toasts:toasts,max_visible:max_visible,placement:placement,test_id:test_id}
    }
}
func dialog_shell(b : &mut ViewBuilder, key : Key, props : DialogProps, kind : Role) : DialogHandle {
    if(!props.open){return DialogHandle{root:zeroed<NodeId>(),panel:zeroed<NodeId>(),body:zeroed<NodeId>(),actions:zeroed<NodeId>()}}
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var ov=b.overlay(key,OverlayLayer.Dialog,Option.None<NodeId>());var scrim_color=ColorToken.Transparent;if(props.scrim){scrim_color=ColorToken.Scrim}
    b.style(ov,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(scrim_color).padding_all(Space.LG).align_items(Align.Center).justify(Justify.Center));b.overlay_options(ov,OverlayPlacement.AnchorStart,0.0f,false,false,true)
    var panel_color=ColorToken.BorderStrong;if(props.danger){panel_color=ColorToken.Danger}
    var panel=b.column(key_of("dialog_panel",key.id()),Style.new().width(Dim.Px(props.width)).max_width(props.width).align_self(Align.Center).background(ColorToken.SurfaceOverlay).border(Border{width:1.0f,color:panel_color}).radius(Radius.LG).shadow(Elevation.High).padding_all(Space.LG).gap(Space.SM));b.child(ov,panel)
    var title_row=b.row(key_of("dialog_title_row",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(40.0f*ts)).align_items(Align.Center).justify(Justify.SpaceBetween));var title=b.text(key_of("dialog_title",key.id()),props.title,Style.new().height(Dim.Px(30.0f*ts)).text(TextRole.H3).foreground(ColorToken.OnSurface));b.child(title_row,title)
    if(props.close_command.is_valid()){var cb=button(b,key_of("dialog_close",key.id()),ButtonProps.make("Close",props.close_command,ButtonVariant.Ghost,ControlSize.Sm));b.child(title_row,cb)};b.child(panel,title_row)
    if(props.description.size()>0u){var desc=b.text(key_of("dialog_desc",key.id()),props.description,Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(panel,desc)}
    var body : NodeId = zeroed<NodeId>()
    if(props.body_height > 0.0f) {
        body=b.scroll(key_of("dialog_body",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(props.body_height)).background(ColorToken.SurfaceSunken).radius(Radius.SM).padding_all(Space.SM),Axis.Vertical);b.child(panel,body)
    }
    var actions=b.row(key_of("dialog_actions",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(44.0f*ts)).gap(Space.SM).align_items(Align.Center).justify(Justify.End))
    var i:size_t=0u;while(i<props.actions.size()){var a=props.actions[i];var ab=button(b,key_of("dialog_action",(key.id()<<8u64)|(i as u64)),ButtonProps.make(a.label,a.command,a.variant,ControlSize.Md,0u32,false,a.disabled,a.test_id));b.child(actions,ab);i=i+1u}
    b.child(panel,actions)
    var ps=kit_sem(kind,props.title);ps.description=props.description;ps.states.modal=props.modal;b.semantics(panel,ps)
    if(props.test_id.size()>0u){b.test_id(ov,props.test_id)}
    return DialogHandle{root:ov,panel:panel,body:body,actions:actions}
}
public func dialog(b : &mut ViewBuilder, key : Key, props : DialogProps) : DialogHandle { return dialog_shell(b,key,props,Role.Dialog) }
public func alert_dialog(b : &mut ViewBuilder, key : Key, props : DialogProps) : DialogHandle { return dialog_shell(b,key,props,Role.AlertDialog) }
public func confirm_dialog(b : &mut ViewBuilder, key : Key, props : DialogProps) : DialogHandle { var p=props;var kind=Role.Dialog;if(p.danger){kind=Role.AlertDialog};return dialog_shell(b,key,p,kind) }
public func scrim(b : &mut ViewBuilder, key : Key, open : bool) : NodeId {
    if(!open){return zeroed<NodeId>()}
    var ov=b.overlay(key,OverlayLayer.Dialog,Option.None<NodeId>());b.style(ov,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Scrim));b.overlay_options(ov,OverlayPlacement.AnchorStart,0.0f,false,false,false);b.semantics(ov,kit_sem(Role.Custom,"Scrim"));return ov
}
public func sheet(b : &mut ViewBuilder, key : Key, props : SheetProps) : SheetHandle {
    if(!props.open){return SheetHandle{root:zeroed<NodeId>(),panel:zeroed<NodeId>(),body:zeroed<NodeId>(),actions:zeroed<NodeId>()}}
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var vp=b.frame_data.viewport.size
    var ov=b.overlay(key,OverlayLayer.Dialog,Option.None<NodeId>());var sc=ColorToken.Transparent;if(props.scrim){sc=ColorToken.Scrim};b.style(ov,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(sc));b.overlay_options(ov,OverlayPlacement.AnchorStart,0.0f,false,false,true)
    var panel_style=Style.new().background(ColorToken.SurfaceOverlay).border(Border{width:1.0f,color:ColorToken.BorderStrong}).shadow(Elevation.High).padding_all(Space.LG).gap(Space.SM)
    switch(props.side){
        SheetSide.Bottom=>{panel_style=panel_style.width(Dim.Fill()).height(Dim.Px(props.size));b.style(ov,Style.new().justify(Justify.End))}
        SheetSide.Left=>{panel_style=panel_style.width(Dim.Px(props.size)).height(Dim.Px(vp.height)).position(Position.Absolute(Dim.Px(0.0f),Dim.Auto(),Dim.Auto(),Dim.Px(0.0f)))}
        SheetSide.Right=>{panel_style=panel_style.width(Dim.Px(props.size)).height(Dim.Px(vp.height)).position(Position.Absolute(Dim.Px(0.0f),Dim.Auto(),Dim.Auto(),Dim.Px(vp.width-props.size)))}
    }
    var panel=b.column(key_of("sheet_panel",key.id()),panel_style);b.child(ov,panel)
    var title_row=b.row(key_of("sheet_title_row",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(32.0f*ts)).align_items(Align.Center).justify(Justify.SpaceBetween));var title=b.text(key_of("sheet_title",key.id()),props.title,Style.new().height(Dim.Px(26.0f*ts)).text(TextRole.H3).foreground(ColorToken.OnSurface));b.child(title_row,title);if(props.close_command.is_valid()){var cb=button(b,key_of("sheet_close",key.id()),ButtonProps.make("Close",props.close_command,ButtonVariant.Ghost,ControlSize.Sm));b.child(title_row,cb)};b.child(panel,title_row)
    if(props.description.size()>0u){var desc=b.text(key_of("sheet_desc",key.id()),props.description,Style.new().width(Dim.Fill()).height(Dim.Px(22.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(panel,desc)}
    var body=b.scroll(key_of("sheet_body",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(props.body_height)).background(ColorToken.SurfaceSunken).radius(Radius.SM).padding_all(Space.SM),Axis.Vertical);b.child(panel,body)
    var actions=b.row(key_of("sheet_actions",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(40.0f*ts)).gap(Space.SM).align_items(Align.Center).justify(Justify.End));var i:size_t=0u;while(i<props.actions.size()){var a=props.actions[i];var ab=button(b,key_of("sheet_action",(key.id()<<8u64)|(i as u64)),ButtonProps.make(a.label,a.command,a.variant,ControlSize.Md,0u32,false,a.disabled));b.child(actions,ab);i=i+1u};b.child(panel,actions)
    var ps=kit_sem(Role.Dialog,props.title);ps.description=props.description;ps.states.modal=props.modal;b.semantics(panel,ps)
    if(props.test_id.size()>0u){b.test_id(ov,props.test_id)}
    return SheetHandle{root:ov,panel:panel,body:body,actions:actions}
}
func toast_color(t : ToastTone) : ColorToken { switch(t){ToastTone.Success=>{return ColorToken.Success}ToastTone.Warning=>{return ColorToken.Warning}ToastTone.Danger=>{return ColorToken.Danger}ToastTone.Info=>{return ColorToken.Primary}};return ColorToken.Primary }
public func toast_expired(now_ms : double, shown_at_ms : double, duration_ms : u32, paused : bool) : bool { if(paused || duration_ms==0u32){return false};return now_ms-shown_at_ms >= duration_ms as double }
public func toast(b : &mut ViewBuilder, key : Key, props : ToastData) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var c=toast_color(props.tone)
    var n=b.column(key,Style.new().width(Dim.Fill()).background(ColorToken.SurfaceOverlay).border(Border{width:1.0f,color:c}).radius(Radius.MD).shadow(Elevation.Medium).padding_all(Space.SM).gap(Space.XS))
    var tr=b.row(key_of("toast_title_row",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(24.0f*ts)).align_items(Align.Center).justify(Justify.SpaceBetween));var t=b.text(key_of("toast_title",key.id()),props.title,Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(tr,t)
    if(props.close_command.is_valid()){var x=b.row(key_of("toast_close",key.id()),Style.new().width(Dim.Px(24.0f*ts)).height(Dim.Px(24.0f*ts)).align_items(Align.Center).justify(Justify.Center));var xt=b.text(key_of("toast_close_text",key.id()),"×",Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurfaceMuted));b.child(x,xt);b.focusable(x,0i32);b.command(x,props.close_command);b.semantics(x,control_sem(Role.Button,"Close",false,false,false));b.child(tr,x)};b.child(n,tr)
    if(props.body.size()>0u){var body=b.text(key_of("toast_body",key.id()),props.body,Style.new().width(Dim.Fill()).height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(n,body)}
    if(props.action_label.size()>0u && props.action_command.is_valid()){var ar=b.row(key_of("toast_action_row",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(28.0f*ts)).justify(Justify.End));var ab=button(b,key_of("toast_action",key.id()),ButtonProps.make(props.action_label,props.action_command,ButtonVariant.Ghost,ControlSize.Sm));b.child(ar,ab);b.child(n,ar)}
    var sem=kit_sem(Role.Status,props.title);sem.description=props.body;var live:u8=1u8;if(props.tone==ToastTone.Danger){live=2u8};sem.states.live=live;b.semantics(n,sem)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public func toast_host(b : &mut ViewBuilder, key : Key, props : ToastHostProps) : NodeId {
    if(props.toasts.size()==0u){return zeroed<NodeId>()}
    var ov=b.overlay(key,OverlayLayer.Toast,Option.None<NodeId>());b.style(ov,Style.new().width(Dim.Px(320.0f)).background(ColorToken.Transparent).gap(Space.SM));b.overlay_options(ov,props.placement,8.0f,true,true,false);b.semantics(ov,kit_sem(Role.Status,"Notifications"))
    var n:u32=0u32;var i:size_t=0u;while(i<props.toasts.size() && n<props.max_visible){var t=toast(b,key_of("toast",(key.id()<<8u64)|(i as u64)),props.toasts[i]);b.child(ov,t);n=n+1u32;i=i+1u};if(props.test_id.size()>0u){b.test_id(ov,props.test_id)};return ov
}

// P4.7 layout and navigation components. All selection/open/ratio state is
// controlled by props/commands; responsive decisions use the frame viewport.
public struct GridProps { var columns : &[GridTrack]; var rows : &[GridTrack]; var gap : Space; var test_id : string_view
    @make func make(columns : &[GridTrack], rows : &[GridTrack], gap : Space = Space.SM, test_id : string_view = "") : GridProps { return GridProps{columns:columns,rows:rows,gap:gap,test_id:test_id} }
}
public func layout_grid(b : &mut ViewBuilder, key : Key, props : GridProps) : NodeId { var n=b.grid(key,Style.new().width(Dim.Fill()).gap(props.gap),GridTracks{columns:props.columns,rows:props.rows,gap:props.gap});if(props.test_id.size()>0u){b.test_id(n,props.test_id)};return n }
public struct WrapProps { var gap : Space; var align : Align; var test_id : string_view
    @make func make(gap : Space = Space.SM, align : Align = Align.Start, test_id : string_view = "") : WrapProps { return WrapProps{gap:gap,align:align,test_id:test_id} }
}
public func layout_wrap(b : &mut ViewBuilder, key : Key, props : WrapProps) : NodeId { var n=b.wrap(key,Style.new().width(Dim.Fill()).gap(props.gap).align_items(props.align));if(props.test_id.size()>0u){b.test_id(n,props.test_id)};return n }
public enum SplitAxis { Horizontal, Vertical }
public struct SplitPaneProps { var axis : SplitAxis; var ratio : float; var min_ratio : float; var max_ratio : float; var step : float; var command : CommandId; var test_id : string_view
    @make func make(axis : SplitAxis, ratio : float, command : CommandId, min_ratio : float = 0.2f, max_ratio : float = 0.8f, step : float = 0.05f, test_id : string_view = "") : SplitPaneProps { return SplitPaneProps{axis:axis,ratio:ratio,min_ratio:min_ratio,max_ratio:max_ratio,step:step,command:command,test_id:test_id} }
}
public struct SplitHandle { var root:NodeId; var first:NodeId; var second:NodeId; var divider:NodeId }
public func split_clamp(r : float, min_ratio : float, max_ratio : float) : float { var v=r;if(v<min_ratio){v=min_ratio};if(v>max_ratio){v=max_ratio};return v }
public func split_ratio_at(x : float, track_x : float, track_w : float, min_ratio : float, max_ratio : float) : float { if(track_w<=0.0f){return min_ratio};return split_clamp((x-track_x)/track_w,min_ratio,max_ratio) }
public func split_pane(b : &mut ViewBuilder, key : Key, props : SplitPaneProps) : SplitHandle {
    var r=split_clamp(props.ratio,props.min_ratio,props.max_ratio);var root : NodeId;var first : NodeId;var second : NodeId;var div : NodeId
    if(props.axis==SplitAxis.Horizontal){root=b.row(key,Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.None));first=b.column(key_of("split_first",key.id()),Style.new().width(Dim.Percent(r)).height(Dim.Fill()));div=b.row(key_of("split_divider",key.id()),Style.new().width(Dim.Px(1.0f)).height(Dim.Fill()).background(ColorToken.BorderStrong));second=b.column(key_of("split_second",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()))}
    else {root=b.column(key,Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.None));first=b.column(key_of("split_first",key.id()),Style.new().width(Dim.Fill()).height(Dim.Percent(r)));div=b.row(key_of("split_divider",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(1.0f)).background(ColorToken.BorderStrong));second=b.column(key_of("split_second",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()))}
    b.child(root,first);b.child(root,div);b.child(root,second);b.focusable(div,0i32);if(props.command.is_valid()){b.command(div,props.command)};b.control_meta(div,ControlMeta.make(ControlKind.Slider,props.min_ratio,props.max_ratio,props.step,r,false));var s=control_sem(Role.Separator,"Resize panes",false,false,false);s.actions.increment=true;s.actions.decrement=true;s.value="";b.semantics(div,s)
    if(props.test_id.size()>0u){var dtid=string();dtid.append_view(&props.test_id);dtid.append_view("_divider");b.test_id(div,dtid.to_view());b.test_id(root,props.test_id)}else{b.test_id(div,"split_divider")}
    return SplitHandle{root:root,first:first,second:second,divider:div}
}
public struct SidebarItem { var label:string_view;var command:CommandId;var active:bool;var disabled:bool;var icon:u32;var badge:string_view;var test_id:string_view
    @make func make(label:string_view,command:CommandId,active:bool=false,disabled:bool=false,icon:u32=0u32,badge:string_view="",test_id:string_view="") : SidebarItem { return SidebarItem{label:label,command:command,active:active,disabled:disabled,icon:icon,badge:badge,test_id:test_id} }
}
public struct SidebarSection { var title:string_view;var items:&[SidebarItem]
    @make func make(title:string_view,items:&[SidebarItem]) : SidebarSection { return SidebarSection{title:title,items:items} }
}
public struct SidebarProps { var collapsed:bool;var sections:&[SidebarSection];var width:float;var toggle_command:CommandId;var test_id:string_view;var header_label:string_view;var header_subtitle:string_view;var header_icon:u32
    @make func make(collapsed:bool,sections:&[SidebarSection],toggle_command:CommandId,width:float=220.0f,test_id:string_view="",header_label:string_view="",header_subtitle:string_view="",header_icon:u32=0u32) : SidebarProps { return SidebarProps{collapsed:collapsed,sections:sections,width:width,toggle_command:toggle_command,test_id:test_id,header_label:header_label,header_subtitle:header_subtitle,header_icon:header_icon} }
}
public struct SidebarHandle { var root:NodeId;var content:NodeId;var toggle:NodeId }
public func sidebar(b : &mut ViewBuilder, key : Key, props : SidebarProps) : SidebarHandle {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var w=props.width;if(props.collapsed){w=52.0f}
    var just=Justify.Start;if(props.collapsed){just=Justify.Center};var toggle_label:string_view="Menu";if(props.collapsed){toggle_label="≡"};var header_mode=props.header_label.size()>0u;if(header_mode){toggle_label=props.header_label;if(props.collapsed){toggle_label="≡"}}
    var root=b.column(key,Style.new().width(Dim.Px(w)).height(Dim.Fill()).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).padding_all(Space.SM).gap(Space.XXS))
    var toggle=b.row(key_of("sidebar_toggle",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(32.0f*ts)).padding_all(Space.XS).align_items(Align.Center).justify(just).background(ColorToken.SurfaceSunken).radius(Radius.SM))
    if(header_mode){toggle=b.row(key_of("sidebar_toggle",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(44.0f*ts)).padding_all(Space.XS).gap(Space.SM).align_items(Align.Center).justify(just).background(ColorToken.Transparent).border(Border{width:0.0f,color:ColorToken.Transparent}))}
    if(header_mode && !props.collapsed) {
        if(props.header_icon!=0u32){var logo=b.row(key_of("sidebar_logo",key.id()),Style.new().width(Dim.Px(32.0f*ts)).height(Dim.Px(32.0f*ts)).align_items(Align.Center).justify(Justify.Center).background(ColorToken.Selection).radius(Radius.MD));var li=icon(b,key_of("sidebar_logo_icon",key.id()),IconProps.make(IconId.make(props.header_icon),"",Space.LG,ColorToken.Primary));b.child(logo,li);b.child(toggle,logo);if(props.test_id.size()>0u){var ltid=string();ltid.append_view(&props.test_id);ltid.append_view("_logo");b.test_id(logo,ltid.to_view())}}
        var brand=b.column(key_of("sidebar_brand",key.id()),Style.new().gap(Space.None).justify(Justify.Center))
        var title=b.text(key_of("sidebar_toggle_text",key.id()),toggle_label,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(brand,title)
        if(props.test_id.size()>0u){var ttid=string();ttid.append_view(&props.test_id);ttid.append_view("_title");b.test_id(title,ttid.to_view())}
        if(props.header_subtitle.size()>0u){var sub=b.text(key_of("sidebar_subtitle",key.id()),props.header_subtitle,Style.new().height(Dim.Px(16.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(brand,sub);if(props.test_id.size()>0u){var stid=string();stid.append_view(&props.test_id);stid.append_view("_subtitle");b.test_id(sub,stid.to_view())}}
        b.child(toggle,brand)
    } else {
        var tr=TextRole.Label;var th=20.0f;if(header_mode){tr=TextRole.H3;th=32.0f};var tt=b.text(key_of("sidebar_toggle_text",key.id()),toggle_label,Style.new().height(Dim.Px(th*ts)).text(tr).foreground(ColorToken.OnSurface));b.child(toggle,tt)
    }
    if(props.toggle_command.is_valid()){b.focusable(toggle,0i32);b.command(toggle,props.toggle_command);b.semantics(toggle,control_sem(Role.Button,"Toggle sidebar",false,false,false))}
    else if(header_mode){var hs=kit_sem(Role.Heading,toggle_label);hs.level=2u8;b.semantics(toggle,hs)}
    else{b.semantics(toggle,kit_sem(Role.Text,toggle_label))}
    b.child(root,toggle)
    // P6.6b: at 200% (or on a HiDPI host) the sections can exceed the sidebar
    // height. Keep the toggle fixed and scroll the section list so every item
    // remains reachable by keyboard and does not overflow the window clip.
    var content=root
    if(ts>1.25f || b.frame_data.scale>1.0f) {
        var sc=b.scroll(key_of("sidebar_scroll",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()),Axis.Vertical);b.child(root,sc)
        content=b.column(key_of("sidebar_sections",key.id()),Style.new().width(Dim.Fill()).gap(Space.XS));b.child(sc,content)
    }
    var i:size_t=0u;while(i<props.sections.size()){var sec=props.sections[i];if(!props.collapsed && sec.title.size()>0u){var shh=18.0f*ts;if(ts>1.5f){shh=24.0f*ts};var sh=b.text(key_of("sidebar_section",(key.id()<<8u64)|(i as u64)),sec.title,Style.new().height(Dim.Px(shh)).padding(Insets{left:4.0f,top:0.0f,right:4.0f,bottom:0.0f}).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(content,sh)};var j:size_t=0u;while(j<sec.items.size()){var it=sec.items[j];var bg=ColorToken.Transparent;if(it.active){bg=ColorToken.Selection};var row_fg=ColorToken.OnSurface;if(it.active && b.frame_data.theme==ThemeMode.HighContrast){row_fg=ColorToken.OnPrimary};var row=b.row(key_of("sidebar_item",(key.id()<<16u64)|((i as u64)<<8u64)|(j as u64)),Style.new().width(Dim.Fill()).height(Dim.Px(38.0f*ts)).padding(Insets{left:10.0f*ts,top:0.0f,right:10.0f*ts,bottom:0.0f}).gap(Space.SM).align_items(Align.Center).background(bg).foreground(row_fg).radius(Radius.SM));if(it.test_id.size()>0u){b.test_id(row,it.test_id)};if(it.icon!=0u32){var ic=icon(b,key_of("sidebar_icon",(key.id()<<16u64)|((i as u64)<<8u64)|(j as u64)),IconProps.make(IconId.make(it.icon),"",Space.SM,row_fg));b.child(row,ic)};var lab=it.label;if(props.collapsed && lab.size()>0u){lab=lab.subview(0u,1u)};var lb_fg=ColorToken.OnSurface;if(it.active){lb_fg=ColorToken.Primary};if(it.active && b.frame_data.theme==ThemeMode.HighContrast){lb_fg=ColorToken.OnPrimary};var lab_role=TextRole.Body;if(it.active){lab_role=TextRole.BodyStrong};var l=b.text(key_of("sidebar_label",(key.id()<<16u64)|((i as u64)<<8u64)|(j as u64)),lab,Style.new().height(Dim.Px(20.0f*ts)).width(Dim.Fill()).max_lines(1u16).text(lab_role).foreground(lb_fg).text_overflow(TextOverflow.Ellipsis));b.child(row,l);if(!props.collapsed && it.badge.size()>0u){var badge_fg=ColorToken.OnSurfaceMuted;if(it.active && b.frame_data.theme==ThemeMode.HighContrast){badge_fg=ColorToken.OnPrimary};var bd=b.text(key_of("sidebar_badge",(key.id()<<16u64)|((i as u64)<<8u64)|(j as u64)),it.badge,Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(badge_fg));b.child(row,bd)};b.focusable(row,0i32);if(it.disabled){b.disabled(row,true)};if(it.command.is_valid()){b.command(row,it.command)};b.control_meta(row,ControlMeta.make(ControlKind.Menu,0.0f,0.0f,0.0f,0.0f,true));var ss=control_sem(Role.ListItem,it.label,it.disabled,false,it.active);b.semantics(row,ss);b.child(content,row);j=j+1u};i=i+1u}
    if(props.test_id.size()>0u){b.test_id(root,props.test_id);var ttid=string();ttid.append_view(&props.test_id);ttid.append_view("_toggle");b.test_id(toggle,ttid.to_view())};b.semantics(root,kit_sem(Role.Navigation,"Sidebar"));return SidebarHandle{root:root,content:root,toggle:toggle}
}
public struct ShellProps { var title:string_view;var sidebar_collapsed:bool;var show_aside:bool;var test_id:string_view
    @make func make(title:string_view,sidebar_collapsed:bool=false,show_aside:bool=true,test_id:string_view="") : ShellProps { return ShellProps{title:title,sidebar_collapsed:sidebar_collapsed,show_aside:show_aside,test_id:test_id} }
}
public struct ShellHandle { var root:NodeId;var header:NodeId;var nav:NodeId;var content:NodeId;var aside:NodeId;var footer:NodeId }
public func shell(b : &mut ViewBuilder, key : Key, props : ShellProps) : ShellHandle {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var vw=b.frame_data.viewport.size.width;var compact=vw<1024.0f;var pad=Space.MD;if(vw<640.0f){pad=Space.SM}else if(vw>=1440.0f){pad=Space.LG}
    var root=b.column(key,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var header=b.row(key_of("shell_header",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(48.0f*ts)).padding_all(pad).align_items(Align.Center).justify(Justify.SpaceBetween).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}));var ht=b.text(key_of("shell_title",key.id()),props.title,Style.new().height(Dim.Px(24.0f*ts)).text(TextRole.H3).foreground(ColorToken.OnSurface));b.child(header,ht);b.child(root,header)
    var body=b.row(key_of("shell_body",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()))
    var nav_w=220.0f;if(props.sidebar_collapsed || compact){nav_w=52.0f}
    var nav=b.column(key_of("shell_nav",key.id()),Style.new().width(Dim.Px(nav_w)).height(Dim.Fill()).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).padding_all(Space.XS).gap(Space.XS));b.child(body,nav)
    var content=b.column(key_of("shell_content",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(pad).gap(Space.SM));b.child(body,content)
    var aside_w=0.0f;var aside_pad=Space.None;if(props.show_aside && !compact){aside_w=240.0f;aside_pad=pad}
    var aside=b.column(key_of("shell_aside",key.id()),Style.new().width(Dim.Px(aside_w)).height(Dim.Fill()).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).padding_all(aside_pad).gap(Space.SM));b.child(body,aside)
    b.child(root,body);var footer=b.row(key_of("shell_footer",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(32.0f*ts)).padding_all(pad).align_items(Align.Center).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}));b.child(root,footer)
    if(props.test_id.size()>0u){b.test_id(root,props.test_id)};return ShellHandle{root:root,header:header,nav:nav,content:content,aside:aside,footer:footer}
}
public struct TabItem { var label:string_view;var badge:string_view;var command:CommandId;var disabled:bool;var test_id:string_view;var icon:u32;var close:bool;var close_command:CommandId
    @make func make(label:string_view,command:CommandId,badge:string_view="",disabled:bool=false,test_id:string_view="",icon:u32=0u32,close:bool=false,close_command_raw:u32=0u32) : TabItem { return TabItem{label:label,badge:badge,command:command,disabled:disabled,test_id:test_id,icon:icon,close:close,close_command:CommandId.make(close_command_raw)} }
}
public enum TabVariant { Underline, Pill }
public struct TabsProps { var selected:u32;var items:&[TabItem];var test_id:string_view;var variant:TabVariant
    @make func make(selected:u32,items:&[TabItem],test_id:string_view="",variant:TabVariant=TabVariant.Underline) : TabsProps { return TabsProps{selected:selected,items:items,test_id:test_id,variant:variant} }
}
func tab_content(b : &mut ViewBuilder, key : Key, it : TabItem, fg : ColorToken, body_h : float) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var body=b.row(key,Style.new().width(Dim.Fill()).height(Dim.Px(body_h*ts)).gap(Space.XS).align_items(Align.Center).justify(Justify.Center))
    if(it.icon!=0u32){var ic=icon(b,key_of("tab_icon",key.id()),IconProps.make(IconId.make(it.icon),"",Space.SM,fg));b.child(body,ic);if(it.test_id.size()>0u){var itid=string();itid.append_view(&it.test_id);itid.append_view("_icon");b.test_id(ic,itid.to_view())}}
    var l=b.text(key_of("tab_label",key.id()),it.label,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Label).foreground(fg));b.child(body,l)
    if(it.test_id.size()>0u){var ltid=string();ltid.append_view(&it.test_id);ltid.append_view("_label");b.test_id(l,ltid.to_view())}
    if(it.badge.size()>0u){var bd=b.text(key_of("tab_badge",key.id()),it.badge,Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(fg));b.child(body,bd)}
    if(it.close){var cr=b.row(key_of("tab_close",key.id()),Style.new().width(Dim.Px(16.0f*ts)).height(Dim.Px(16.0f*ts)).align_items(Align.Center).justify(Justify.Center).radius(Radius.XS));var ct=b.text(key_of("tab_close_text",key.id()),"×",Style.new().height(Dim.Px(16.0f*ts)).text(TextRole.Caption).foreground(fg));b.child(cr,ct);b.focusable(cr,0i32);if(it.close_command.is_valid()){b.command(cr,it.close_command)};b.semantics(cr,control_sem(Role.Button,"Close tab",it.disabled,false,false));if(it.test_id.size()>0u){var ctid=string();ctid.append_view(&it.test_id);ctid.append_view("_close");b.test_id(cr,ctid.to_view())};b.child(body,cr)}
    return body
}
public func tabs(b : &mut ViewBuilder, key : Key, props : TabsProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var root=b.column(key,Style.new().width(Dim.Fill()).gap(Space.None))
    var pill=props.variant==TabVariant.Pill
    var r_gap=Space.XS;if(pill){r_gap=Space.SM}
    var r=b.row(key_of("tab_row",key.id()),Style.new().width(Dim.Fill()).gap(r_gap).align_items(Align.Stretch));var i:size_t=0u
    while(i<props.items.size()){
        var it=props.items[i];var active=i==props.selected as size_t
        var fg=ColorToken.OnSurfaceMuted;if(active){fg=ColorToken.OnSurface}
        var t : NodeId
        var body_h=35.0f;if(active){body_h=33.0f}
        if(pill){
            fg=ColorToken.OnSurfaceMuted;var pbg=ColorToken.Transparent
            if(active){fg=ColorToken.OnPrimary;pbg=ColorToken.Primary}
            t=b.row(key_of("tab",(key.id()<<8u64)|(i as u64)),Style.new().height(Dim.Px(36.0f*ts)).padding(Insets{left:16.0f*ts,top:0.0f,right:16.0f*ts,bottom:0.0f}).radius(Radius.Full).background(pbg).align_items(Align.Center).justify(Justify.Center))
            var body=tab_content(b,key_of("tab_body",(key.id()<<8u64)|(i as u64)),it,fg,36.0f);b.child(t,body)
        } else {
            t=b.column(key_of("tab",(key.id()<<8u64)|(i as u64)),Style.new().height(Dim.Px(35.0f*ts)).padding(Insets{left:12.0f*ts,top:0.0f,right:12.0f*ts,bottom:0.0f}))
            var body=tab_content(b,key_of("tab_body",(key.id()<<8u64)|(i as u64)),it,fg,body_h);b.child(t,body)
            if(active){var line=b.row(key_of("tab_line",(key.id()<<8u64)|(i as u64)),Style.new().width(Dim.Fill()).height(Dim.Px(2.0f)).background(ColorToken.Primary).radius(Radius.Full));b.child(t,line)}
        }
        b.focusable(t,0i32);if(it.disabled){b.disabled(t,true)};if(it.command.is_valid()){b.command(t,it.command)}
        if(it.test_id.size()>0u){b.test_id(t,it.test_id)}
        b.control_meta(t,ControlMeta.make(ControlKind.Segmented,0.0f,0.0f,0.0f,0.0f,true));b.semantics(t,control_sem(Role.Tab,it.label,it.disabled,false,active));b.child(r,t);i=i+1u
    }
    b.child(root,r)
    // One rule under the whole tab row, not just under the active tab.
    if(!pill){var rule=b.row(key_of("tab_rule",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(1.0f)).background(ColorToken.Border));b.child(root,rule)}
    if(props.test_id.size()>0u){b.test_id(root,props.test_id)};return root
}
public struct NavItem { var label:string_view;var command:CommandId;var active:bool;var disabled:bool;var icon:u32;var test_id:string_view
    @make func make(label:string_view,command:CommandId,active:bool=false,disabled:bool=false,icon:u32=0u32,test_id:string_view="") : NavItem { return NavItem{label:label,command:command,active:active,disabled:disabled,icon:icon,test_id:test_id} }
}
@direct_init public struct NavActions { var items:&[NavItem]
    @make func make(items:&[NavItem]) : NavActions { return NavActions{items:items} }
}
public struct NavbarProps { var title:string_view;var items:&[NavItem];var test_id:string_view;var height:float;var actions:Option<NavActions>
    // `actions` is an optional trailing group (search, bell, avatar, ...). It is
    // initialized to None so existing calls keep their exact layout; set the
    // field after make() to attach actions.
    @make func make(title:string_view,items:&[NavItem],test_id:string_view="",height:float=44.0f) : NavbarProps { return NavbarProps{title:title,items:items,test_id:test_id,height:height,actions:Option.None<NavActions>()} }
}
func navbar_item(b : &mut ViewBuilder, key : Key, it : NavItem, index : u64) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var bg=ColorToken.Transparent;if(it.active){bg=ColorToken.Selection}
    var n=b.row(key,Style.new().height(Dim.Px(28.0f*ts)).padding_all(Space.XS).gap(Space.XS).align_items(Align.Center).background(bg).radius(Radius.SM))
    if(it.icon!=0u32){var ic=icon(b,key_of("nav_icon",index),IconProps.make(IconId.make(it.icon),"",Space.SM,ColorToken.OnSurface));b.child(n,ic)}
    if(it.label.size()>0u){var l=b.text(key_of("nav_label",index),it.label,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(n,l)}
    b.focusable(n,0i32);if(it.disabled){b.disabled(n,true)};if(it.command.is_valid()){b.command(n,it.command)}
    if(it.test_id.size()>0u){b.test_id(n,it.test_id)}
    b.semantics(n,control_sem(Role.Link,it.label,it.disabled,false,it.active));return n
}
public func navbar(b : &mut ViewBuilder, key : Key, props : NavbarProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var h=props.height;if(h<=0.0f){h=44.0f}
    var r=b.row(key,Style.new().width(Dim.Fill()).height(Dim.Px(h*ts)).padding_all(Space.SM).gap(Space.SM).align_items(Align.Center).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}))
    var t=b.text(key_of("nav_title",key.id()),props.title,Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(r,t)
    if(b.frame_data.viewport.size.width>=640.0f){var i:size_t=0u;while(i<props.items.size()){var n=navbar_item(b,key_of("nav_item",(key.id()<<8u64)|(i as u64)),props.items[i],(key.id()<<8u64)|(i as u64));b.child(r,n);i=i+1u}}
    switch(props.actions){
        Some(acts)=>{
            var sp=b.row(key_of("nav_actions_spacer",key.id()),Style.new().grow(1.0f));b.child(r,sp)
            var j:size_t=0u
            while(j<acts.items.size()){var an=navbar_item(b,key_of("nav_action",(key.id()<<8u64)|(j as u64)),acts.items[j],(key.id()<<16u64)|(j as u64));b.child(r,an);j=j+1u}
        }
        None()=>{}
    }
    if(props.test_id.size()>0u){b.test_id(r,props.test_id)};return r
}
public struct Crumb { var label:string_view;var command:CommandId
    @make func make(label:string_view,command:CommandId) : Crumb { return Crumb{label:label,command:command} }
}
public struct BreadcrumbProps { var items:&[Crumb];var max_items:u32;var test_id:string_view
    @make func make(items:&[Crumb],max_items:u32=4u32,test_id:string_view="") : BreadcrumbProps { return BreadcrumbProps{items:items,max_items:max_items,test_id:test_id} }
}
public func breadcrumb(b : &mut ViewBuilder, key : Key, props : BreadcrumbProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var max=props.max_items;if(b.frame_data.viewport.size.width<640.0f && max>2u32){max=2u32};var r=b.wrap(key,Style.new().width(Dim.Fill()).gap(Space.XS).align_items(Align.Center));var i:size_t=0u;while(i<props.items.size()){var it=props.items[i];var show=i==0u || i+1u==props.items.size() || i<max;if(show){if(i>0u){var sep=b.text(key_of("crumb_sep",(key.id()<<8u64)|(i as u64)),"/",Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(r,sep)};var crumb_color=ColorToken.OnSurfaceMuted;if(i+1u==props.items.size()){crumb_color=ColorToken.OnSurface};var n=b.text(key_of("crumb",(key.id()<<8u64)|(i as u64)),it.label,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(crumb_color));b.child(r,n)}else if(i==max){var el=b.text(key_of("crumb_ellipsis",key.id()),"…",Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(r,el)};i=i+1u};if(props.test_id.size()>0u){b.test_id(r,props.test_id)};b.semantics(r,kit_sem(Role.Navigation,"Breadcrumb"));return r
}
public struct PaginationProps { var page:u32;var page_count:u32;var command_base:CommandId;var test_id:string_view
    @make func make(page:u32,page_count:u32,command_base:CommandId,test_id:string_view="") : PaginationProps { return PaginationProps{page:page,page_count:page_count,command_base:command_base,test_id:test_id} }
}
func page_text(v:u32) : string { var s=string();s.append_uinteger(v as ubigint);return s }
func pagination_page(b : &mut ViewBuilder, key : Key, p : u32, cur : u32, command_base : CommandId) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var txt=page_text(p+1u32);var bg=ColorToken.SurfaceRaised;if(p==cur){bg=ColorToken.Primary}
    var n=b.row(key,Style.new().height(Dim.Px(28.0f*ts)).min_width(28.0f*ts).padding(Insets{left:4.0f*ts,top:0.0f,right:4.0f*ts,bottom:0.0f}).align_items(Align.Center).justify(Justify.Center).background(bg).radius(Radius.SM))
    var num_color=ColorToken.OnSurface;if(p==cur){num_color=ColorToken.OnPrimary}
    var t=b.text(key_of("page_num_text",key.id()),txt.to_view(),Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(num_color));b.child(n,t)
    b.focusable(n,0i32);b.command(n,CommandId.make(command_base.raw()+p));b.semantics(n,control_sem(Role.Button,txt.to_view(),false,false,p==cur))
    return n
}
func pagination_gap(b : &mut ViewBuilder, key : Key) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var n=b.row(key,Style.new().height(Dim.Px(28.0f*ts)).min_width(20.0f*ts).align_items(Align.Center).justify(Justify.Center))
    var t=b.text(key_of("page_gap_text",key.id()),"…",Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(n,t)
    b.semantics(n,kit_sem(Role.Text,"More pages"))
    return n
}
public func pagination(b : &mut ViewBuilder, key : Key, props : PaginationProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var r=b.row(key,Style.new().width(Dim.Fill()).height(Dim.Px(32.0f*ts)).gap(Space.XS).align_items(Align.Center));var total=props.page_count;if(total==0u32){total=1u32};var cur=props.page;if(cur>=total){cur=total-1u32};var prev=b.row(key_of("page_prev",key.id()),Style.new().height(Dim.Px(28.0f*ts)).padding_all(Space.XS).background(ColorToken.SurfaceRaised).radius(Radius.SM));var prev_color=ColorToken.OnSurface;if(cur==0u32){prev_color=ColorToken.OnSurfaceFaint};var pt=b.text(key_of("page_prev_text",key.id()),"Prev",Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(prev_color));b.child(prev,pt);b.focusable(prev,0i32);if(cur>0u32){b.command(prev,CommandId.make(props.command_base.raw()+cur-1u32))}else{b.disabled(prev,true)};b.semantics(prev,control_sem(Role.Button,"Previous page",cur==0u32,false,false));b.child(r,prev)
    // Window: first page, a run around the current page, last page, with an
    // ellipsis wherever the run is not contiguous.
    var start=0u32;var end=total
    if(total>7u32){
        if(cur<=3u32){start=0u32;end=5u32}
        else if(cur+4u32>=total){start=total-5u32;end=total}
        else{start=cur-2u32;end=cur+3u32}
    }
    if(start>0u32){
        var fn=pagination_page(b,key_of("page_num",(key.id()<<8u64)|0u64),0u32,cur,props.command_base);b.child(r,fn)
        if(start>1u32){var gp=pagination_gap(b,key_of("page_gap_start",key.id()));b.child(r,gp)}
    }
    var p=start;while(p<end){var n=pagination_page(b,key_of("page_num",(key.id()<<8u64)|(p as u64)),p,cur,props.command_base);b.child(r,n);p=p+1u}
    if(end<total){
        if(end<total-1u32){var gp2=pagination_gap(b,key_of("page_gap_end",key.id()));b.child(r,gp2)}
        var ln=pagination_page(b,key_of("page_num",(key.id()<<8u64)|((total-1u32) as u64)),total-1u32,cur,props.command_base);b.child(r,ln)
    }
    var next=b.row(key_of("page_next",key.id()),Style.new().height(Dim.Px(28.0f*ts)).padding_all(Space.XS).background(ColorToken.SurfaceRaised).radius(Radius.SM));var next_color=ColorToken.OnSurface;if(cur+1u>=total){next_color=ColorToken.OnSurfaceFaint};var nt=b.text(key_of("page_next_text",key.id()),"Next",Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(next_color));b.child(next,nt);b.focusable(next,0i32);if(cur+1u<total){b.command(next,CommandId.make(props.command_base.raw()+cur+1u32))}else{b.disabled(next,true)};b.semantics(next,control_sem(Role.Button,"Next page",cur+1u>=total,false,false));b.child(r,next)
    if(props.test_id.size()>0u){b.test_id(r,props.test_id)};return r
}
public struct ToolbarItem { var label:string_view;var command:CommandId;var disabled:bool
    @make func make(label:string_view,command:CommandId,disabled:bool=false) : ToolbarItem { return ToolbarItem{label:label,command:command,disabled:disabled} }
}
public struct ToolbarProps { var items:&[ToolbarItem];var test_id:string_view;var fill:bool
    // `fill` right-aligns the actions across the available width; the default
    // keeps the original left-packed wrap.
    @make func make(items:&[ToolbarItem],test_id:string_view="",fill:bool=false) : ToolbarProps { return ToolbarProps{items:items,test_id:test_id,fill:fill} }
}
public func toolbar(b : &mut ViewBuilder, key : Key, props : ToolbarProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var tj=Justify.Start;if(props.fill){tj=Justify.End};var r=b.wrap(key,Style.new().width(Dim.Fill()).gap(Space.XS).align_items(Align.Center).justify(tj).background(ColorToken.SurfaceRaised).padding_all(Space.XS));var i:size_t=0u;while(i<props.items.size()){var it=props.items[i];var n=b.row(key_of("tool",(key.id()<<8u64)|(i as u64)),Style.new().height(Dim.Px(28.0f*ts)).padding_all(Space.XS).background(ColorToken.SurfaceSunken).radius(Radius.SM));var t=b.text(key_of("tool_label",(key.id()<<8u64)|(i as u64)),it.label,Style.new().height(Dim.Px(18.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(n,t);b.focusable(n,0i32);if(it.disabled){b.disabled(n,true)};if(it.command.is_valid()){b.command(n,it.command)};b.semantics(n,control_sem(Role.Button,it.label,it.disabled,false,false));b.child(r,n);i=i+1u};if(props.test_id.size()>0u){b.test_id(r,props.test_id)};return r
}
public struct StatusItem { var text:string_view;var tone:ColorToken
    @make func make(text:string_view,tone:ColorToken=ColorToken.OnSurfaceMuted) : StatusItem { return StatusItem{text:text,tone:tone} }
}
public struct StatusBarProps { var items:&[StatusItem];var test_id:string_view;var justify:Justify
    // Additive geometry: the design reference is a 28 px strip with 24 px
    // side padding and a top rule only. Pass a larger height/padding or
    // top_border_only=false to get the boxed variant.
    var height:float;var padding_x:float;var top_border_only:bool
    @make func make(items:&[StatusItem],test_id:string_view="",justify:Justify=Justify.Start,height:float=28.0f,padding_x:float=24.0f,top_border_only:bool=true) : StatusBarProps { return StatusBarProps{items:items,test_id:test_id,justify:justify,height:height,padding_x:padding_x,top_border_only:top_border_only} }
}
public func status_bar(b : &mut ViewBuilder, key : Key, props : StatusBarProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var h=props.height;if(h<=0.0f){h=28.0f}
    var px=props.padding_x;if(px<0.0f){px=0.0f}
    var st=Style.new().width(Dim.Fill()).height(Dim.Px(h*ts)).padding(Insets{left:px*ts,top:0.0f,right:px*ts,bottom:0.0f}).gap(Space.MD).align_items(Align.Center).justify(props.justify).background(ColorToken.SurfaceRaised)
    if(props.top_border_only){st=st.border_top(Border{width:1.0f,color:ColorToken.Border})}
    else{st=st.border(Border{width:1.0f,color:ColorToken.Border})}
    var r=b.row(key,st);var i:size_t=0u;while(i<props.items.size()){var it=props.items[i];var t=b.text(key_of("status",(key.id()<<8u64)|(i as u64)),it.text,Style.new().height(Dim.Px(16.0f*ts)).text(TextRole.Caption).foreground(it.tone));b.child(r,t);i=i+1u};if(props.test_id.size()>0u){b.test_id(r,props.test_id)};b.semantics(r,kit_sem(Role.Status,"Status bar"));return r
}

// P7.4c measured-extent index. A caller-owned cache of row heights plus a
// Fenwick prefix-sum tree: `visible`/`row_at`/`offset_for_row` are O(log n) after
// one O(n) build, and `set_height` updates prefix sums in O(log n) without
// re-scanning rows. `invalidate` + `variable_index_build_*` is the content/
// font/scale-change path; `variable_index_refresh_*` remeasures one row.
// Fixed-height callers never construct this; the fixed path stays O(1).
public const VARIABLE_INDEX_NO_ROW : u32 = 4294967295u32
public struct VariableExtentIndex {
    var heights:vector<f32>
    var tree:vector<f64>
    var count_value:u32
    var total_value:f64
    var built:bool
    var extent_calls:u64
    var index_builds:u64
    @make func make() : VariableExtentIndex { return VariableExtentIndex{heights:vector<f32>(),tree:vector<f64>(),count_value:0u32,total_value:0.0,built:false,extent_calls:0u64,index_builds:0u64} }
    public func count(&self) : u32 { return self.count_value }
    public func total_height(&self) : float { return self.total_value as float }
    public func is_built(&self) : bool { return self.built }
    public func reset(&mut self,count:u32) {
        self.count_value=count;self.total_value=0.0;self.built=false
        self.heights.clear();self.tree.clear()
        self.heights.resize(count as size_t)
        var i:u32=0u32;while(i<count){self.heights.set(i as size_t,0.0f);i=i+1u32}
    }
    public func invalidate(&mut self) { self.built=false;self.total_value=0.0;self.tree.clear() }
    // Build helpers are used by the free `variable_index_build_*` functions.
    public func record(&mut self,row:u32,height:f32) {
        if(row>=self.count_value){return}
        var h=height;if(h<0.0f){h=0.0f}
        self.heights.set(row as size_t,h)
    }
    public func seal(&mut self) {
        var n=self.count_value;self.tree.clear();self.tree.resize(n as size_t+1u)
        var i:u32=0u32;var total:f64=0.0
        while(i<n){var h=self.heights.at(i as size_t) as f64;self.tree.set((i+1u32) as size_t,h);total=total+h;i=i+1u32}
        var k:u32=1u32
        while(k<=n){var j=k+(k&(0u32-k));if(j<=n){self.tree.set(j as size_t,self.tree.at(j as size_t)+self.tree.at(k as size_t))};k=k+1u32}
        self.total_value=total
        self.built=true;self.index_builds=self.index_builds+1u64
    }
    public func height_at(&self,row:u32) : float {
        if(row>=self.count_value){return 0.0f}
        return self.heights.at(row as size_t)
    }
    // Sum of heights before `row` (rows [0,row)), O(log n).
    public func prefix(&self,row:u32) : float {
        var i=row;if(i>self.count_value){i=self.count_value}
        var sum:f64=0.0
        while(i>0u32){sum=sum+self.tree.at(i as size_t);i=i-(i&(0u32-i))}
        return sum as float
    }
    // Row containing logical `offset`; clamps to the last row. O(log n).
    public func row_at(&self,offset:float) : u32 {
        var n=self.count_value;if(n==0u32){return 0u32}
        var rem=offset as f64;if(rem<0.0){rem=0.0}
        if(rem>=self.total_value){return n-1u32}
        var bit:u32=1u32
        while(bit<=n/2u32){bit=bit*2u32}
        var idx:u32=0u32
        while(bit!=0u32){
            var nxt=idx+bit
            if(nxt<=n){
                var v=self.tree.at(nxt as size_t)
                if(v<=rem){idx=nxt;rem=rem-v}
            }
            bit=bit/2u32
        }
        if(idx>=n){return n-1u32}
        return idx
    }
    // Exact visible row range, matching `visible_fixed` boundary semantics:
    // a row starting exactly at offset+viewport is included.
    public func visible(&self,offset:float,viewport:float,overscan:u32) : [2]u32 {
        var n=self.count_value;if(n==0u32){return [0u32,0u32]}
        var off=offset;if(off<0.0f){off=0.0f};var vp=viewport;if(vp<0.0f){vp=0.0f}
        var first=self.row_at(off);var last=self.row_at(off+vp)
        if(last<first){last=first}
        var f=first;if(f>overscan){f=f-overscan}else{f=0u32}
        var l=last+overscan;if(l<last){l=VARIABLE_INDEX_NO_ROW};if(l>=n){l=n-1u32}
        return [f,l]
    }
    // O(log n) height mutation after remeasuring one row.
    public func set_height(&mut self,row:u32,height:f32) {
        if(row>=self.count_value || !self.built){return}
        var h=height;if(h<0.0f){h=0.0f}
        var old=self.heights.at(row as size_t);if(old==h){return}
        self.heights.set(row as size_t,h)
        var delta=(h-old) as f64;self.total_value=self.total_value+delta
        var i=row+1u32;var n=self.count_value
        while(i<=n){self.tree.set(i as size_t,self.tree.at(i as size_t)+delta);i=i+(i&(0u32-i))}
    }
}
public func variable_index_offset_for_row(index:&VariableExtentIndex, row:u32, offset:float, viewport:float) : float {
    if(row>=index.count_value){return offset}
    var top=index.prefix(row);var bottom=top+index.heights.at(row as size_t)
    if(top<offset){return top}
    if(bottom>offset+viewport){var v=bottom-viewport;if(v<0.0f){v=0.0f};return v}
    return offset
}
// Concrete Option accessors: keeping the Some/None switch out of generic
// function bodies avoids the generic-instantiation variant-name limitation.
@retained
public func extent_index_valid(o:Option<&VariableExtentIndex>, total:u32) : bool {
    switch(o){Some(idx)=>{return idx.is_built() && idx.count()==total}None()=>{}}
    return false
}
@retained
public func extent_index_window(o:Option<&VariableExtentIndex>, offset:float, viewport:float, overscan:u32) : [2]u32 {
    switch(o){Some(idx)=>{return idx.visible(offset,viewport,overscan)}None()=>{}}
    return [0u32,0u32]
}
@retained
public func extent_index_prefix(o:Option<&VariableExtentIndex>, row:u32) : float {
    switch(o){Some(idx)=>{return idx.prefix(row)}None()=>{}}
    return 0.0f
}
@retained
public func extent_index_height(o:Option<&VariableExtentIndex>, row:u32, fallback:float) : float {
    switch(o){Some(idx)=>{return idx.height_at(row)}None()=>{}}
    return fallback
}
public func <S : ItemSource> variable_index_build_list(index:&mut VariableExtentIndex, source:&S) {
    var n=source.count() as u32;index.reset(n)
    var i:u32=0u32
    while(i<n){index.record(i,source.extent(i as size_t));index.extent_calls=index.extent_calls+1u64;i=i+1u32}
    index.seal()
}
public func <S : TableSource> variable_index_build_table(index:&mut VariableExtentIndex, source:&S) {
    var n=source.count() as u32;index.reset(n)
    var i:u32=0u32
    while(i<n){index.record(i,source.row_extent(i as size_t));index.extent_calls=index.extent_calls+1u64;i=i+1u32}
    index.seal()
}
public func <S : ItemSource> variable_index_refresh_list_row(index:&mut VariableExtentIndex, source:&S, row:u32) {
    if(row>=index.count_value){return};index.extent_calls=index.extent_calls+1u64;index.set_height(row,source.extent(row as size_t))
}
public func <S : TableSource> variable_index_refresh_table_row(index:&mut VariableExtentIndex, source:&S, row:u32) {
    if(row>=index.count_value){return};index.extent_calls=index.extent_calls+1u64;index.set_height(row,source.row_extent(row as size_t))
}
// P4.8 data views. Virtualization is controlled by the app's scroll offset;
// only the visible + overscan rows are asked from the source. `extent_index`
// is the additive P7.4c opt-in: when set (and built for the current count) a
// variable-height source is indexed instead of prefix-scanned every frame.
public struct VirtualListProps {
    var row_height:float;var viewport_height:float;var offset_y:float;var overscan:u32;var selected:u32;var variable:bool;var test_id:string_view;var extent_index:Option<&VariableExtentIndex>
    @make func make(row_height:float, viewport_height:float, offset_y:float, selected:u32=0u32, overscan:u32=2u32, variable:bool=false, test_id:string_view="") : VirtualListProps { return VirtualListProps{row_height:row_height,viewport_height:viewport_height,offset_y:offset_y,overscan:overscan,selected:selected,variable:variable,test_id:test_id,extent_index:Option.None<&VariableExtentIndex>()} }
}
@retained
public func visible_fixed(total:u32,row_height:float,offset:float,viewport:float,overscan:u32) : [2]u32 {
    var first:u32=0u32;var last:u32=0u32
    if(row_height>0.0f && total>0u32){var f=offset/row_height;if(f>0.0f){first=f as u32};var l=(offset+viewport)/row_height;last=l as u32;if(last>=total){last=total-1u32};if(first>overscan){first=first-overscan}else{first=0u32};last=last+overscan;if(last>=total){last=total-1u32}}
    return [first,last]
}
public func <S : ItemSource> virtual_list_view(b : &mut ViewBuilder, key : Key, source : &S, props : VirtualListProps) : NodeId {
    var total=source.count() as u32;var n=b.column(key,Style.new().width(Dim.Fill()).height(Dim.Px(props.viewport_height)).clip(true).overflow(Overflow.Clip).gap(Space.None).background(ColorToken.Surface))
    var first:u32=0u32;var last:u32=0u32
    var partial:float=0.0f
    if(props.variable){
        var used_index=extent_index_valid(props.extent_index,total)
        if(used_index){var v=extent_index_window(props.extent_index,props.offset_y,props.viewport_height,props.overscan);first=v[0];last=v[1];partial=props.offset_y-extent_index_prefix(props.extent_index,first)}
        if(!used_index){
            // Legacy path for callers that have not opted into an index: one
            // prefix scan per frame (O(n)); documented as the fallback only.
            var acc=0.0f;var i:u32=0u32;var started=false
            while(i<total){var e=source.extent(i as size_t);var y=acc;acc=acc+e;if(!started && y+e>props.offset_y){first=i;started=true};if(y>props.offset_y+props.viewport_height){last=i;break};i=i+1u32}
            if(last==0u32){last=total-1u32}
            if(first>props.overscan){first=first-props.overscan}else{first=0u32}
            if(last<total-1u32){last=last+props.overscan}
            if(last>=total){last=total-1u32}
        }
    }
    else {var v=visible_fixed(total,props.row_height,props.offset_y,props.viewport_height,props.overscan);first=v[0];last=v[1]}
    var shift=0.0f
    if(props.variable){if(extent_index_valid(props.extent_index,total)){shift=0.0f-partial}else{var acc2=0.0f;var fi:u32=0u32;while(fi<first){acc2=acc2+source.extent(fi as size_t);fi=fi+1u32};shift=acc2-props.offset_y}}
    else{shift=(first as float)*props.row_height-props.offset_y}
    var content=n
    if(shift!=0.0f){content=b.column(key_of("virtual_content",key.id()),Style.new().width(Dim.Fill()).gap(Space.None));b.child(n,content);b.transform(content,Transform2D.translate(0.0f,shift))}
    var i:u32=first;while(i<=last && i<total){var row=source.item(b,i as size_t);b.child(content,row);i=i+1u32}
    b.semantics(n,kit_sem(Role.List,"Virtual list"));if(props.test_id.size()>0u){b.test_id(n,props.test_id)};return n
}
public struct DataColumn {
    var id:string_view;var title:string_view;var width:Dim;var align:TextAlign;var sortable:bool;var pinned:bool
    @make func make(id:string_view,title:string_view,width:Dim=Dim.Fill(),align:TextAlign=TextAlign.Start,sortable:bool=false,pinned:bool=false) : DataColumn { return DataColumn{id:id,title:title,width:width,align:align,sortable:sortable,pinned:pinned} }
}
// P7.4b selection model. Rows are stable, zero-based view indices (the same
// index the table row command carries), not data ids. `anchor` is the row a
// Shift range grows from; `primary` is the last row the user acted on.
public const TABLE_NO_ROW : u32 = 4294967295u32
func sel_pack(first:u32,last:u32) : u64 { return ((first as u64)<<32u64)|(last as u64) }
func sel_first(v:u64) : u32 { return (v>>32u64) as u32 }
func sel_last(v:u64) : u32 { return (v&4294967295u64) as u32 }
public struct TableSelection {
    var mode:SelectionMode;var primary:u32;var anchor:u32;var has_primary:bool;var has_anchor:bool;var ranges:vector<u64>
    @make func make(mode:SelectionMode=SelectionMode.Single,selected:u32=0u32) : TableSelection {
        var ranges=vector<u64>()
        if(mode!=SelectionMode.None){ranges.push(sel_pack(selected,selected))}
        return TableSelection{mode:mode,primary:selected,anchor:selected,has_primary:mode!=SelectionMode.None,has_anchor:mode!=SelectionMode.None,ranges:ranges}
    }
    public func clear(&mut self) { self.ranges.clear();self.primary=TABLE_NO_ROW;self.anchor=TABLE_NO_ROW;self.has_primary=false;self.has_anchor=false }
    public func select_only(&mut self,row:u32) {
        if(self.mode==SelectionMode.None){self.clear();return}
        self.ranges.clear();self.ranges.push(sel_pack(row,row));self.primary=row;self.anchor=row;self.has_primary=true;self.has_anchor=true
    }
    public func normalize(&mut self) {
        var n=self.ranges.size();var i:size_t=0u
        while(i<n){
            var j=i+1u
            while(j<n){
                if(self.ranges.at(j)<self.ranges.at(i)){var t=self.ranges.at(i);self.ranges.set(i,self.ranges.at(j));self.ranges.set(j,t)}
                j=j+1u
            }
            i=i+1u
        }
        var out=vector<u64>();i=0u
        while(i<n){
            var cur=self.ranges.at(i);var cur_s=sel_first(cur);var cur_e=sel_last(cur)
            while(i+1u<n){
                var nxt=self.ranges.at(i+1u);var nxt_s=sel_first(nxt);var nxt_e=sel_last(nxt)
                if(cur_e==4294967295u32 || nxt_s>cur_e+1u){break}
                if(nxt_e>cur_e){cur_e=nxt_e}
                i=i+1u
            }
            out.push(sel_pack(cur_s,cur_e));i=i+1u
        }
        self.ranges.clear();i=0u
        while(i<out.size()){self.ranges.push(out.at(i));i=i+1u}
    }
    public func add_range(&mut self,first:u32,last:u32) {
        var lo=first;var hi=last;if(lo>hi){var t=lo;lo=hi;hi=t}
        self.ranges.push(sel_pack(lo,hi));self.normalize()
    }
    public func remove_row(&mut self,row:u32) {
        var i:size_t=0u
        while(i<self.ranges.size()){
            var lo=sel_first(self.ranges.at(i));var hi=sel_last(self.ranges.at(i))
            if(row<lo || row>hi){i=i+1u;continue}
            if(lo==hi){self.ranges.remove(i);continue}
            if(row==lo){self.ranges.set(i,sel_pack(lo+1u,hi));i=i+1u}
            else if(row==hi){self.ranges.set(i,sel_pack(lo,hi-1u));i=i+1u}
            else {self.ranges.set(i,sel_pack(lo,row-1u));self.ranges.push(sel_pack(row+1u,hi));i=i+1u}
        }
        self.normalize()
    }
    public func is_selected(&self,row:u32) : bool {
        var i:size_t=0u
        while(i<self.ranges.size()){var v=self.ranges.at(i);if(row>=sel_first(v) && row<=sel_last(v)){return true};i=i+1u}
        return false
    }
    public func count(&self) : u32 {
        var n:u32=0u32;var i:size_t=0u
        while(i<self.ranges.size()){var lo=sel_first(self.ranges.at(i));var hi=sel_last(self.ranges.at(i));if(hi>=lo){n=n+(hi-lo)+1u32};i=i+1u}
        return n
    }
    public func selected_rows(&self) : vector<u32> {
        var out=vector<u32>();var i:size_t=0u
        while(i<self.ranges.size()){
            var row=sel_first(self.ranges.at(i));var hi=sel_last(self.ranges.at(i))
            while(row<=hi){out.push(row);if(row==4294967295u32){break};row=row+1u32}
            i=i+1u
        }
        return out
    }
    public func toggle(&mut self,row:u32) {
        if(self.mode!=SelectionMode.Multiple){self.select_only(row);return}
        if(self.is_selected(row)){self.remove_row(row)}else{self.add_range(row,row)}
        self.primary=row;self.has_primary=true;self.anchor=row;self.has_anchor=true
    }
    public func extend_to(&mut self,row:u32) {
        if(self.mode!=SelectionMode.Multiple){self.select_only(row);return}
        if(!self.has_anchor){self.select_only(row);return}
        self.ranges.clear();self.add_range(self.anchor,row);self.primary=row;self.has_primary=true
    }
    // Click/keyboard semantics: click replaces; Shift extends from the anchor;
    // Ctrl/Meta toggles one row. Single mode ignores Shift/Ctrl and replaces.
    public func apply(&mut self,row:u32,mods:Modifiers) {
        if(self.mode==SelectionMode.None){self.clear();return}
        if(self.mode==SelectionMode.Single){self.select_only(row);return}
        if(mods.shift && self.has_anchor){self.extend_to(row);return}
        if(mods.ctrl || mods.meta){self.toggle(row);return}
        self.select_only(row)
    }
}
public struct TableResizeState {
    var active:bool;var column:u32;var start_x:float;var start_width:float
    @make func make() : TableResizeState { return TableResizeState{active:false,column:TABLE_NO_ROW,start_x:0.0f,start_width:0.0f} }
    public func begin(&mut self,column:u32,start_x:float,start_width:float) { self.active=true;self.column=column;self.start_x=start_x;self.start_width=start_width }
    public func width_at(&self,x:float,minimum:float,maximum:float) : float {
        var w=self.start_width+(x-self.start_x)
        if(w<minimum){w=minimum};if(w>maximum){w=maximum};return w
    }
    public func end(&mut self) { self.active=false;self.column=TABLE_NO_ROW }
}
public struct TableProps {
    var columns:&[DataColumn];var command_base:CommandId;var row_height:float;var header_height:float;var viewport_height:float;var offset_y:float;var offset_x:float;var selected:u32;var overscan:u32;var selection:SelectionMode;var sort_column:string_view;var sort_desc:bool;var filter:string_view;var show_filter:bool;var loading:bool;var error:string_view;var test_id:string_view;var selection_anchor:u32;var resize_handle_width:float;var resize_column:u32;var extent_index:Option<&VariableExtentIndex>;var row_background:ColorToken
    @make func make(columns:&[DataColumn],command_base:CommandId,row_height:float=32.0f,header_height:float=32.0f,viewport_height:float=320.0f,offset_y:float=0.0f,offset_x:float=0.0f,selected:u32=0u32,overscan:u32=2u32,selection:SelectionMode=SelectionMode.Single,sort_column:string_view="",sort_desc:bool=false,filter:string_view="",show_filter:bool=false,loading:bool=false,error:string_view="",test_id:string_view="",selection_anchor:u32=TABLE_NO_ROW,resize_handle_width:float=4.0f,resize_column:u32=TABLE_NO_ROW,row_background:ColorToken=ColorToken.SurfaceRaised) : TableProps { return TableProps{columns:columns,command_base:command_base,row_height:row_height,header_height:header_height,viewport_height:viewport_height,offset_y:offset_y,offset_x:offset_x,selected:selected,overscan:overscan,selection:selection,sort_column:sort_column,sort_desc:sort_desc,filter:filter,show_filter:show_filter,loading:loading,error:error,test_id:test_id,selection_anchor:selection_anchor,resize_handle_width:resize_handle_width,resize_column:resize_column,extent_index:Option.None<&VariableExtentIndex>(),row_background:row_background} }
}
public func table_resize(width:float,delta:float,minimum:float=32.0f) : float { var w=width+delta;if(w<minimum){w=minimum};return w }
public func table_resize_clamp(width:float,minimum:float=32.0f,maximum:float=480.0f) : float { var w=width;if(w<minimum){w=minimum};if(w>maximum){w=maximum};return w }
public func table_ensure_visible(row:u32,offset:float,row_height:float,viewport:float) : float { if(row_height<=0.0f){return offset};var top=(row as float)*row_height;var bottom=top+row_height;if(top<offset){return top};if(bottom>offset+viewport){return bottom-viewport};return offset }
@retained
public func table_row_command(command_base:CommandId,row:u32) : CommandId { return CommandId.make(command_base.raw()+1000u32+row) }
public func table_row_index(command_base:CommandId,command:CommandId) : Option<u32> {
    var raw=command.raw();var base=command_base.raw()+1000u32
    if(raw<base){return Option.None<u32>()}
    return Option.Some<u32>(raw-base)
}
@retained
public func table_resize_command(command_base:CommandId,column:u32) : CommandId { return CommandId.make(command_base.raw()+200u32+column) }
public func table_resize_column_for_command(command_base:CommandId,command:CommandId) : Option<u32> {
    var raw=command.raw();var base=command_base.raw()+200u32
    if(raw<base){return Option.None<u32>()}
    return Option.Some<u32>(raw-base)
}
@retained
public func table_resize_handle_key(table_key:Key,column:u32) : Key { return key_of("table_resize",(table_key.id()<<16u64)|(column as u64)) }
public func table_resize_column_for_key(table_key:Key,event_key:Key,column_count:u32) : Option<u32> {
    var i:u32=0u32
    while(i<column_count){if(table_resize_handle_key(table_key,i).equals_key(event_key)){return Option.Some<u32>(i)};i=i+1u}
    return Option.None<u32>()
}
@retained
public func table_row_selected(props:&TableProps,selection:Option<&TableSelection>,row:u32) : bool {
    switch(selection){Some(sel)=>{return sel.is_selected(row)}None()=>{}}
    if(props.selection==SelectionMode.None){return false}
    if(props.selection==SelectionMode.Multiple && props.selection_anchor!=TABLE_NO_ROW){
        var lo=props.selected;var hi=props.selection_anchor;if(lo>hi){var t=lo;lo=hi;hi=t}
        return row>=lo && row<=hi
    }
    return row==props.selected
}
// Concise Px probe for the generic table builder; -1 means non-Px.
@retained
public func table_column_px(c : DataColumn) : float {
    switch(c.width) { Px(v) => { return v } default => { return 0.0f - 1.0f } }
}
// Percent columns share the space left after fixed-width columns (weights
// distribute the remainder) instead of resolving against the full table
// width, which made mixed Px+Percent tables overflow their frame.
@retained
public func table_column_style(c : DataColumn) : Style {
    switch(c.width) {
        Percent(v) => {
            var p = v
            if(p > 1.0f || p < -1.0f) { p = p / 100.0f }
            if(p < 0.0f) { p = 0.0f }
            return Style.new().width(Dim.Px(0.0f)).grow(p)
        }
        default => {}
    }
    return Style.new().width(c.width)
}
// A fixed pane requires a leading prefix of pinned columns with determinate
// Px widths. Reorder the data or use an unpinned column if a pinned column
// must follow an unpinned one; trailing pinned columns keep the visual pin
// background but scroll with the rest of the row.
public func <S : TableSource> table_view(b : &mut ViewBuilder, key : Key, source : &S, props : TableProps) : NodeId {
    return table_view_impl(b,key,source,props,Option.None<&TableSelection>())
}
// P7.4b explicit selection model. Rows are stable table indices, so callers
// can keep a `TableSelection` with the same index their row command receives.
public func <S : TableSource> table_view_selected(b : &mut ViewBuilder, key : Key, source : &S, props : TableProps, selection : &TableSelection) : NodeId {
    return table_view_impl(b,key,source,props,Option.Some<&TableSelection>(selection))
}
@retained
public func <S : TableSource> table_view_impl(b : &mut ViewBuilder, key : Key, source : &S, props : TableProps, selection : Option<&TableSelection>) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var total=source.count() as u32;var extra_h=0.0f;if(props.show_filter){extra_h=36.0f};var root=b.column(key,Style.new().width(Dim.Fill()).height(Dim.Px(props.viewport_height+props.header_height+extra_h)).background(ColorToken.Surface))
    if(props.show_filter){var fk=key_of("table_filter",key.id());var fp=TextInputProps.make("",props.filter,CommandId.make(0u32),CommandId.make(0u32),CommandId.make(props.command_base.raw()+900u32),"Filter rows","","","","",0u32,false,true,false,false,false,false,false,"");var fi=text_input(b,fk,fp);b.child(root,fi)}
    var pin_count:size_t=0u;var pin_w=0.0f
    while(pin_count<props.columns.size()){var pc=props.columns[pin_count];if(!pc.pinned){break};var pv=table_column_px(pc);if(pv<0.0f){pin_count=0u;pin_w=0.0f;break};pin_w=pin_w+pv;pin_count=pin_count+1u}
    var scroll_w=0.0f;var scroll_all_px=true;var sw_i:size_t=pin_count
    while(sw_i<props.columns.size()){var sv=table_column_px(props.columns[sw_i]);if(sv<0.0f){scroll_all_px=false}else{scroll_w=scroll_w+sv};sw_i=sw_i+1u}
    // Mixed/Fill unpinned columns cannot have a determinate horizontal extent;
    // give the scroll content the viewport width (clipped) instead of a fake
    // 1% width that would collapse every unpinned cell.
    var scroll_dim : Dim = Dim.Fill();if(scroll_all_px){scroll_dim=Dim.Px(scroll_w)}
    var shift=props.offset_x;if(shift<0.0f){shift=0.0f}
    // P10.1: a small non-zero radius takes the rasterizer's border path so the
    // header frame is visible (radius-0 borders were dropped) while staying
    // visually square inside the table card.
    var header=b.row(key_of("table_header",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(props.header_height)).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.XS))
    var hp=zeroed<NodeId>();var hscroll=zeroed<NodeId>();var hcontent=zeroed<NodeId>()
    if(pin_count>0u){hp=b.row(key_of("table_header_pinned",key.id()),Style.new().width(Dim.Px(pin_w)).height(Dim.Fill()));hscroll=b.row(key_of("table_header_scroll",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).clip(true).overflow(Overflow.Clip));hcontent=b.row(key_of("table_header_content",key.id()),Style.new().width(scroll_dim).height(Dim.Fill()))}
    var i:size_t=0u
    while(i<props.columns.size()){
        var c=props.columns[i];var h_bg=ColorToken.Transparent
        var h=b.row(key_of("table_col",(key.id()<<16u64)|(i as u64)),table_column_style(c).height(Dim.Fill()).padding(Insets{left:16.0f*ts,top:0.0f,right:16.0f*ts,bottom:0.0f}).gap(Space.None).justify(Justify.SpaceBetween).align_items(Align.Center).background(h_bg))
        var label=c.title;var sortc=props.sort_column
        if(c.id.equals(&sortc)){if(props.sort_desc){label="▼ "}else{label="▲ "};var lab=string();lab.append_view(&label);lab.append_view(&c.title);var t_ts=b.frame_data.text_scale;if(t_ts<=0.0f){t_ts=1.0f};var t=b.text(key_of("table_col_label",(key.id()<<16u64)|(i as u64)),lab.to_view(),Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurface).text_align(c.align).text_overflow(TextOverflow.Ellipsis));b.child(h,t)}else{var t_ts2=b.frame_data.text_scale;if(t_ts2<=0.0f){t_ts2=1.0f};var t=b.text(key_of("table_col_label",(key.id()<<16u64)|(i as u64)),c.title,Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurface).text_align(c.align).text_overflow(TextOverflow.Ellipsis));b.child(h,t)}
        if(c.sortable){b.focusable(h,0i32);b.command(h,CommandId.make(props.command_base.raw()+i as u32));b.semantics(h,control_sem(Role.ColumnHeader,c.title,false,false,c.id.equals(&sortc)))}else{b.semantics(h,kit_sem(Role.ColumnHeader,c.title))}
        if(props.resize_handle_width>0.0f){
            var hw=props.resize_handle_width;var rz_active=props.resize_column==i as u32;var rz_bg=ColorToken.Border;if(rz_active){rz_bg=ColorToken.Primary}
            var rz=b.row(table_resize_handle_key(key,i as u32),Style.new().width(Dim.Px(hw)).height(Dim.Fill()).align_items(Align.Center).justify(Justify.Center).background(ColorToken.Transparent))
            var rz_line_w=1.0f;if(rz_active){rz_line_w=2.0f}
            var rz_line=b.row(key_of("table_resize_line",(key.id()<<16u64)|(i as u64)),Style.new().width(Dim.Px(rz_line_w)).height(Dim.Fill()).background(rz_bg));b.child(rz,rz_line)
            b.focusable(rz,0i32);b.command(rz,table_resize_command(props.command_base,i as u32));b.semantics(rz,kit_sem(Role.Separator,"Resize column"));b.child(h,rz)
        }
        if(pin_count>0u){if(i<pin_count){b.child(hp,h)}else{b.child(hcontent,h)}}else{b.child(header,h)}
        i=i+1u
    }
    if(pin_count>0u){b.child(hscroll,hcontent);b.child(header,hp);b.child(header,hscroll);if(shift>0.0f){b.transform(hcontent,Transform2D.translate(0.0f-shift,0.0f))}};b.child(root,header)
    var use_index=extent_index_valid(props.extent_index,total)
    var first_row:u32=0u32;var last_row:u32=0u32;var partial:float=0.0f
    if(use_index){var vv=extent_index_window(props.extent_index,props.offset_y,props.viewport_height,props.overscan);first_row=vv[0];last_row=vv[1];partial=props.offset_y-extent_index_prefix(props.extent_index,first_row)}
    if(!use_index){var v=visible_fixed(total,props.row_height,props.offset_y,props.viewport_height,props.overscan);first_row=v[0];last_row=v[1]}
    var body=b.column(key_of("table_body",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(props.viewport_height)).clip(true).overflow(Overflow.Clip).background(props.row_background))
    var body_content=body
    var body_shift=0.0f
    if(use_index){body_shift=0.0f-partial}else{body_shift=(first_row as float)*props.row_height-props.offset_y}
    if(body_shift!=0.0f){body_content=b.column(key_of("table_body_content",key.id()),Style.new().width(Dim.Fill()).gap(Space.None));b.child(body,body_content);b.transform(body_content,Transform2D.translate(0.0f,body_shift))}
    var r=first_row;while(r<=last_row && r<total){var row_h=props.row_height
        if(use_index){row_h=extent_index_height(props.extent_index,r,props.row_height)}
        var row_sel=table_row_selected(&props,selection,r);var row_bg=props.row_background;if(row_sel){row_bg=ColorToken.Selection};var rid=(key.id()<<32u64)|(r as u64);var row=b.row(key_of("table_row",rid),Style.new().width(Dim.Fill()).height(Dim.Px(row_h)).background(row_bg).border_bottom(Border{width:1.0f,color:ColorToken.Border}))
        var rp=zeroed<NodeId>();var rscroll=zeroed<NodeId>();var rcontent=zeroed<NodeId>()
        if(pin_count>0u){rp=b.row(key_of("table_row_pinned",rid),Style.new().width(Dim.Px(pin_w)).height(Dim.Fill()));rscroll=b.row(key_of("table_row_scroll",rid),Style.new().width(Dim.Fill()).height(Dim.Fill()).clip(true).overflow(Overflow.Clip));rcontent=b.row(key_of("table_row_content",rid),Style.new().width(scroll_dim).height(Dim.Px(row_h)))}
        var cidx:size_t=0u;while(cidx<props.columns.size()){var c=props.columns[cidx];var cj=Justify.Start;if(c.align==TextAlign.End){cj=Justify.End}else if(c.align==TextAlign.Center){cj=Justify.Center};var cell=source.cell(b,r as size_t,c.id);var cellbox=b.row(key_of("table_cell",(key.id()<<48u64)|((r as u64)<<8u64)|(cidx as u64)),table_column_style(c).height(Dim.Px(row_h)).padding(Insets{left:16.0f*ts,top:0.0f,right:16.0f*ts,bottom:0.0f}).align_items(Align.Center).justify(cj).background(row_bg));b.child(cellbox,cell);if(pin_count>0u){if(cidx<pin_count){b.child(rp,cellbox)}else{b.child(rcontent,cellbox)}}else{b.child(row,cellbox)};cidx=cidx+1u}
        if(pin_count>0u){b.child(rscroll,rcontent);b.child(row,rp);b.child(row,rscroll);if(shift>0.0f){b.transform(rcontent,Transform2D.translate(0.0f-shift,0.0f))}}
        b.focusable(row,0i32);b.command(row,table_row_command(props.command_base,r));b.control_meta(row,ControlMeta.make(ControlKind.Menu,0.0f,0.0f,0.0f,0.0f,true));var rs=control_sem(Role.Row,"Row",false,false,row_sel);rs.states.selected=row_sel;b.semantics(row,rs);b.child(body_content,row);r=r+1u}
    if(props.error.size()>0u){var er=b.text(key_of("table_error",key.id()),props.error,Style.new().height(Dim.Px(24.0f)).text(TextRole.Body).foreground(ColorToken.Danger));b.child(body,er)}else if(props.loading){var ld=b.text(key_of("table_loading",key.id()),"Loading…",Style.new().height(Dim.Px(24.0f)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(body,ld)}else if(total==0u32){var empty=b.text(key_of("table_empty",key.id()),"No rows",Style.new().height(Dim.Px(24.0f)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(body,empty)}
    b.child(root,body);if(pin_count==0u && shift>0.0f){b.transform(body,Transform2D.translate(0.0f-shift,0.0f))};b.semantics(root,kit_sem(Role.Table,"Table"));if(props.test_id.size()>0u){b.test_id(root,props.test_id)};return root
}
public interface TreeSource {
    func count(&self) : size_t
    func row_key(&self,index:size_t) : Key
    func depth(&self,index:size_t) : u32
    func has_children(&self,index:size_t) : bool
    func expanded(&self,index:size_t) : bool
    func extent(&self,index:size_t) : float
    func item(&self,b:&mut ViewBuilder,index:size_t) : NodeId
}
public struct TreeProps {
    var command_base:CommandId;var row_height:float;var viewport_height:float;var offset_y:float;var selected:u32;var overscan:u32;var selection:SelectionMode;var test_id:string_view
    @make func make(command_base:CommandId,row_height:float=28.0f,viewport_height:float=320.0f,offset_y:float=0.0f,selected:u32=0u32,overscan:u32=2u32,selection:SelectionMode=SelectionMode.Single,test_id:string_view="") : TreeProps { return TreeProps{command_base:command_base,row_height:row_height,viewport_height:viewport_height,offset_y:offset_y,selected:selected,overscan:overscan,selection:selection,test_id:test_id} }
}
public func <S : TreeSource> tree_view(b : &mut ViewBuilder, key : Key, source : &S, props : TreeProps) : NodeId {
    var total=source.count() as u32;var n=b.column(key,Style.new().width(Dim.Fill()).height(Dim.Px(props.viewport_height)).clip(true).overflow(Overflow.Clip));var v=visible_fixed(total,props.row_height,props.offset_y,props.viewport_height,props.overscan);var content=n;var shift=(v[0] as float)*props.row_height-props.offset_y;if(shift!=0.0f){content=b.column(key_of("tree_content",key.id()),Style.new().width(Dim.Fill()).gap(Space.None));b.child(n,content);b.transform(content,Transform2D.translate(0.0f,shift))};var i=v[0];while(i<=v[1] && i<total){var row=source.item(b,i as size_t);if(i==props.selected){b.style(row,Style.new().background(ColorToken.Selection))};b.child(content,row);b.focusable(row,0i32);b.command(row,CommandId.make(props.command_base.raw()+i));b.control_meta(row,ControlMeta.make(ControlKind.Tree,0.0f,0.0f,0.0f,0.0f,true));var ts=control_sem(Role.TreeItem,"Tree item",false,false,i==props.selected);ts.level=source.depth(i as size_t) as u8;ts.states.expanded=source.expanded(i as size_t);b.semantics(row,ts);i=i+1u};b.semantics(n,kit_sem(Role.Tree,"Tree"));if(props.test_id.size()>0u){b.test_id(n,props.test_id)};return n
}
// P4.10 feedback and status components. All visuals are token-backed; motion
// is opt-in and disabled by the frame's reduced-motion flag.
public enum FeedbackTone { Neutral, Info, Success, Warning, Danger }
public enum FeedbackVariant { Soft, Outline }
public enum StatDeltaTone { Neutral, Positive, Negative }

func feedback_color(tone : FeedbackTone) : ColorToken {
    if(tone==FeedbackTone.Success){return ColorToken.Success}
    if(tone==FeedbackTone.Warning){return ColorToken.Warning}
    if(tone==FeedbackTone.Danger){return ColorToken.Danger}
    if(tone==FeedbackTone.Info){return ColorToken.Primary}
    return ColorToken.OnSurfaceMuted
}
func feedback_live(tone : FeedbackTone) : u8 {
    if(tone==FeedbackTone.Danger || tone==FeedbackTone.Warning){return 2u8}
    if(tone==FeedbackTone.Info || tone==FeedbackTone.Success){return 1u8}
    return 0u8
}
func feedback_pad_x(size : ControlSize) : float {
    if(size==ControlSize.Sm){return 12.0f}
    if(size==ControlSize.Lg){return 16.0f}
    return 12.0f
}
func feedback_pad_y(size : ControlSize) : float {
    if(size==ControlSize.Sm){return 8.0f}
    if(size==ControlSize.Lg){return 16.0f}
    return 12.0f
}
func feedback_icon_px(size : ControlSize) : float {
    if(size==ControlSize.Sm){return 18.0f}
    if(size==ControlSize.Lg){return 22.0f}
    return 20.0f
}
func feedback_scale(b : &ViewBuilder) : float { var s=b.frame_data.scale;if(s<=0.0f){s=1.0f};return s }
func feedback_panel(b : &mut ViewBuilder, key : Key, tone : FeedbackTone, variant : FeedbackVariant, size : ControlSize, title : string_view, body : string_view, icon : string_view, test_id : string_view) : NodeId {
    var tone_col=feedback_color(tone)
    var bg=ColorToken.SurfaceRaised
    if(variant==FeedbackVariant.Outline){bg=ColorToken.Transparent}
    else if(tone==FeedbackTone.Info){bg=ColorToken.Selection}
    else if(tone==FeedbackTone.Neutral){bg=ColorToken.SurfaceSunken}
    // The theme exposes no per-tone soft surfaces beyond these neutral/primary
    // tints; other tones keep the raised surface and carry the tone through the
    // border, icon and text.
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var px=feedback_pad_x(size)*ts;var py=feedback_pad_y(size)*ts
    var accent_w=3.0f;if(size==ControlSize.Sm){accent_w=4.0f}
    var n=b.row(key,Style.new().width(Dim.Fill()).background(bg).border(Border{width:1.0f,color:tone_col}).radius(Radius.LG).padding(Insets{left:px,top:py,right:px,bottom:py}).gap(Space.SM).align_items(Align.Start))
    var accent=b.row(key_of("feedback_accent",key.id()),Style.new().width(Dim.Px(accent_w)).height(Dim.Fill()).background(tone_col).radius(Radius.Full))
    b.child(n,accent)
    // The icon is a leading sibling of the content column, not a line inside it.
    var ipx=feedback_icon_px(size)*ts
    if(icon.size()>0u){
        var ibox=b.row(key_of("feedback_icon",key.id()),Style.new().width(Dim.Px(ipx)).height(Dim.Px(ipx)).radius(Radius.Full).background(tone_col).align_items(Align.Center).justify(Justify.Center))
        var it=b.text(key_of("feedback_icon_text",key.id()),icon,Style.new().text(TextRole.Caption).weight(FontWeight.Bold).foreground(ColorToken.OnPrimary))
        // The tone glyph is decorative: the alert/callout already carries the
        // title as its accessible name, so keep the symbol out of semantics.
        var isem=kit_sem(Role.Image,"");isem.states.hidden=true;b.semantics(it,isem)
        b.child(ibox,it);b.child(n,ibox)
    }
    var content=b.column(key_of("feedback_content",key.id()),Style.new().width(Dim.Fill()).gap(Space.XXS))
    var title_role=TextRole.BodyStrong;var body_role=TextRole.Body;var title_tone=ColorToken.OnSurface;var title_weight=FontWeight.Semibold
    if(size==ControlSize.Sm){title_role=TextRole.Body;body_role=TextRole.Body;title_tone=ColorToken.OnSurfaceMuted;title_weight=FontWeight.Regular}
    if(title.size()>0u){var t=b.text(key_of("feedback_title",key.id()),title,Style.new().width(Dim.Fill()).text(title_role).weight(title_weight).foreground(title_tone).wrap(WrapMode.Wrap));b.child(content,t)}
    if(body.size()>0u){var d=b.text(key_of("feedback_body",key.id()),body,Style.new().width(Dim.Fill()).text(body_role).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(content,d)}
    b.child(n,content)
    if(test_id.size()>0u){b.test_id(n,test_id)}
    return n
}
func feedback_space_px(s : Space) : float {
    if(s==Space.XXS){return 2.0f};if(s==Space.XS){return 4.0f};if(s==Space.SM){return 8.0f};if(s==Space.MD){return 12.0f};if(s==Space.LG){return 16.0f};if(s==Space.XL){return 24.0f};if(s==Space.XXL){return 32.0f};if(s==Space.XXXL){return 48.0f};return 0.0f
}
func feedback_text_width(b : &ViewBuilder, pad : Space, reserve : float) : float {
    var w=b.frame_data.viewport.size.width - 2.0f*feedback_space_px(pad) - 4.0f - reserve
    if(w<80.0f){w=80.0f};return w
}
public struct AlertProps {
    var title:string_view;var body:string_view;var tone:FeedbackTone;var variant:FeedbackVariant;var size:ControlSize;var icon:string_view;var action_label:string_view;var action_command:CommandId;var close_command:CommandId;var test_id:string_view
    @make func make(title:string_view,action_command:CommandId,close_command:CommandId,body:string_view="",tone:FeedbackTone=FeedbackTone.Info,variant:FeedbackVariant=FeedbackVariant.Soft,size:ControlSize=ControlSize.Md,icon:string_view="",action_label:string_view="",test_id:string_view="") : AlertProps { return AlertProps{title:title,body:body,tone:tone,variant:variant,size:size,icon:icon,action_label:action_label,action_command:action_command,close_command:close_command,test_id:test_id} }
}
public func alert(b : &mut ViewBuilder, key : Key, props : AlertProps) : NodeId {
    var n=feedback_panel(b,key,props.tone,props.variant,props.size,props.title,props.body,props.icon,props.test_id)
    var actions=b.row(key_of("alert_actions",key.id()),Style.new().gap(Space.XS).align_items(Align.Center))
    if(props.action_label.size()>0u && props.action_command.is_valid()){var a=button(b,key_of("alert_action",key.id()),ButtonProps.make(props.action_label,props.action_command,ButtonVariant.Ghost,ControlSize.Sm));b.child(actions,a)}
    if(props.close_command.is_valid()){var c=button(b,key_of("alert_close",key.id()),ButtonProps.make("Dismiss",props.close_command,ButtonVariant.Ghost,ControlSize.Sm));b.child(actions,c)}
    if(props.action_label.size()>0u || props.close_command.is_valid()){b.child(n,actions)}
    var sem=kit_sem(Role.Alert,props.title);sem.description=props.body;sem.states.live=feedback_live(props.tone);sem.states.busy=false;b.semantics(n,sem)
    return n
}
public struct CalloutProps {
    var title:string_view;var body:string_view;var tone:FeedbackTone;var variant:FeedbackVariant;var size:ControlSize;var icon:string_view;var test_id:string_view
    @make func make(title:string_view,body:string_view="",tone:FeedbackTone=FeedbackTone.Neutral,variant:FeedbackVariant=FeedbackVariant.Soft,size:ControlSize=ControlSize.Md,icon:string_view="",test_id:string_view="") : CalloutProps { return CalloutProps{title:title,body:body,tone:tone,variant:variant,size:size,icon:icon,test_id:test_id} }
}
public func callout(b : &mut ViewBuilder, key : Key, props : CalloutProps) : NodeId {
    var n=feedback_panel(b,key,props.tone,props.variant,props.size,props.title,props.body,props.icon,props.test_id)
    var sem=kit_sem(Role.Status,props.title);sem.description=props.body;sem.states.live=feedback_live(props.tone);b.semantics(n,sem)
    return n
}
public struct ProgressBarProps {
    var value:float;var max_value:float;var indeterminate:bool;var label:string_view;var value_label:string_view;var show_value:bool;var tone:FeedbackTone;var height:float;var test_id:string_view
    @make func make(value:float=0.0f,max_value:float=100.0f,indeterminate:bool=false,label:string_view="Progress",value_label:string_view="",show_value:bool=true,tone:FeedbackTone=FeedbackTone.Info,height:float=8.0f,test_id:string_view="") : ProgressBarProps { return ProgressBarProps{value:value,max_value:max_value,indeterminate:indeterminate,label:label,value_label:value_label,show_value:show_value,tone:tone,height:height,test_id:test_id} }
}
public func progress_bar(b : &mut ViewBuilder, key : Key, props : ProgressBarProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var maxv=props.max_value;if(maxv<=0.0f){maxv=100.0f};var v=props.value;if(v<0.0f){v=0.0f};if(v>maxv){v=maxv};var ratio=0.0f;if(!props.indeterminate){ratio=v/maxv}
    var n=b.column(key,Style.new().width(Dim.Fill()).gap(Space.XS))
    if(props.label.size()>0u || props.show_value){
        var head=b.row(key_of("progress_head",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(16.0f*ts)).justify(Justify.SpaceBetween).align_items(Align.Center))
        if(props.label.size()>0u){
            var l=b.text(key_of("progress_label",key.id()),props.label,Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted))
            b.child(head,l)
        }
        if(props.show_value){
            var value_s=string()
            var vs=props.value_label
            if(vs.size()==0u && !props.indeterminate){
                value_s.append_uinteger(((ratio*100.0f) as ubigint))
                value_s.append_view("%")
                vs=value_s.to_view()
            }
            if(vs.size()>0u){
                var vt=b.text(key_of("progress_value",key.id()),vs,Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurface))
                b.child(head,vt)
            }
        }
        b.child(n,head)
    }
    var track=b.row(key_of("progress_track",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(props.height)).background(ColorToken.SurfaceSunken).radius(Radius.Full))
    if(props.indeterminate){var fill=b.row(key_of("progress_fill",key.id()),Style.new().width(Dim.Percent(0.32f)).height(Dim.Fill()).background(feedback_color(props.tone)).radius(Radius.Full));b.child(track,fill);if(!b.frame_data.reduced_motion){b.animate_spec(fill,AnimProperty.TranslateX,16.0f,AnimationSpec{duration:Duration{ms:900.0f},easing:Easing.EaseInOut,delay:Duration{ms:0.0f},repeat:1000u32,alternate:true})}}else{var fill=b.row(key_of("progress_fill",key.id()),Style.new().width(Dim.Percent(ratio)).height(Dim.Fill()).background(feedback_color(props.tone)).radius(Radius.Full));b.child(track,fill)}
    b.child(n,track)
    var percent_s=string()
    if(!props.indeterminate){percent_s.append_uinteger(((ratio*100.0f) as ubigint));percent_s.append_view("%")}
    var sem=kit_sem(Role.ProgressBar,props.label);sem.states.busy=props.indeterminate
    if(!props.indeterminate){sem.value=percent_s.to_view()}else{sem.value="indeterminate"}
    b.semantics(n,sem)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public struct SpinnerProps {
    var size:float;var label:string_view;var tone:FeedbackTone;var animated:bool;var test_id:string_view
    @make func make(size:float=24.0f,label:string_view="Loading",tone:FeedbackTone=FeedbackTone.Info,animated:bool=true,test_id:string_view="") : SpinnerProps { return SpinnerProps{size:size,label:label,tone:tone,animated:animated,test_id:test_id} }
}
public func spinner(b : &mut ViewBuilder, key : Key, props : SpinnerProps) : NodeId {
    var s=props.size;if(s<8.0f){s=8.0f};var n=b.row(key,Style.new().width(Dim.Px(s)).height(Dim.Px(s)).align_items(Align.Center).justify(Justify.Center).radius(Radius.Full).background(ColorToken.SurfaceSunken))
    var ring=b.row(key_of("spinner_ring",key.id()),Style.new().width(Dim.Px(s*0.72f)).height(Dim.Px(s*0.72f)).radius(Radius.Full).background(feedback_color(props.tone)))
    var hole=b.row(key_of("spinner_hole",key.id()),Style.new().width(Dim.Px(s*0.48f)).height(Dim.Px(s*0.48f)).radius(Radius.Full).background(ColorToken.Surface))
    b.child(ring,hole);b.child(n,ring)
    if(props.animated && !b.frame_data.reduced_motion){b.animate_spec(n,AnimProperty.Rotate,360.0f,AnimationSpec{duration:Duration{ms:900.0f},easing:Easing.Linear,delay:Duration{ms:0.0f},repeat:1000u32,alternate:false})}
    var sem=kit_sem(Role.ProgressBar,props.label);sem.states.busy=true;sem.value="indeterminate";b.semantics(n,sem)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public struct EmptyStateProps {
    var title:string_view;var body:string_view;var icon:string_view;var action_label:string_view;var action_command:CommandId;var test_id:string_view
    @make func make(title:string_view,action_command:CommandId,body:string_view="",icon:string_view="○",action_label:string_view="",test_id:string_view="") : EmptyStateProps { return EmptyStateProps{title:title,body:body,icon:icon,action_label:action_label,action_command:action_command,test_id:test_id} }
}
public func empty_state(b : &mut ViewBuilder, key : Key, props : EmptyStateProps) : NodeId {
    var sc=feedback_scale(b);var tw=feedback_text_width(b,Space.XL,0.0f);var n=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.XL).gap(Space.SM).align_items(Align.Center).justify(Justify.Center).background(ColorToken.Surface))
    if(props.icon.size()>0u){var ic=b.text(key_of("empty_icon",key.id()),props.icon,Style.new().text(TextRole.H2).foreground(ColorToken.OnSurfaceFaint));b.child(n,ic)}
    var t=b.text(key_of("empty_title",key.id()),props.title,Style.new().max_width(tw).text(TextRole.H4).foreground(ColorToken.OnSurface).text_align(TextAlign.Center).wrap(WrapMode.Wrap));b.child(n,t)
    if(props.body.size()>0u){var d=b.text(key_of("empty_body",key.id()),props.body,Style.new().max_width(tw).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).text_align(TextAlign.Center).wrap(WrapMode.Wrap));b.child(n,d)}
    if(props.action_label.size()>0u && props.action_command.is_valid()){var eg=b.row(key_of("empty_action_gap",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(6.0f)));b.child(n,eg);var a=button(b,key_of("empty_action",key.id()),ButtonProps.make(props.action_label,props.action_command,ButtonVariant.Primary,ControlSize.Sm));b.child(n,a)}
    var sem=kit_sem(Role.Status,props.title);sem.description=props.body;b.semantics(n,sem)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public struct ErrorStateProps {
    var title:string_view;var body:string_view;var details:string_view;var retry_label:string_view;var retry_command:CommandId;var test_id:string_view
    @make func make(title:string_view,retry_command:CommandId,body:string_view="",details:string_view="",retry_label:string_view="Retry",test_id:string_view="") : ErrorStateProps { return ErrorStateProps{title:title,body:body,details:details,retry_label:retry_label,retry_command:retry_command,test_id:test_id} }
}
public func error_state(b : &mut ViewBuilder, key : Key, props : ErrorStateProps) : NodeId {
    var sc=feedback_scale(b);var tw=feedback_text_width(b,Space.XL,0.0f);var n=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.XL).gap(Space.SM).align_items(Align.Center).justify(Justify.Center).background(ColorToken.Surface).border(Border{width:1.0f,color:ColorToken.Danger}).radius(Radius.MD))
    var ic=b.text(key_of("error_icon",key.id()),"!",Style.new().text(TextRole.H2).foreground(ColorToken.Danger));b.child(n,ic)
    var t=b.text(key_of("error_title",key.id()),props.title,Style.new().width(Dim.Fill()).max_width(tw).text(TextRole.H4).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(n,t)
    if(props.body.size()>0u){var d=b.text(key_of("error_body",key.id()),props.body,Style.new().width(Dim.Fill()).max_width(tw).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(n,d)}
    if(props.details.size()>0u){var det=b.text(key_of("error_details",key.id()),props.details,Style.new().width(Dim.Fill()).max_width(tw).text(TextRole.Code).foreground(ColorToken.Danger).wrap(WrapMode.Wrap));b.child(n,det)}
    if(props.retry_label.size()>0u && props.retry_command.is_valid()){var rg=b.row(key_of("error_retry_gap",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(6.0f)));b.child(n,rg);var a=button(b,key_of("error_retry",key.id()),ButtonProps.make(props.retry_label,props.retry_command,ButtonVariant.Danger,ControlSize.Sm));b.child(n,a)}
    var sem=kit_sem(Role.Alert,props.title);sem.description=props.body;sem.states.live=2u8;b.semantics(n,sem)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public struct StatProps {
    var label:string_view;var value:string_view;var delta:string_view;var delta_tone:StatDeltaTone;var size:ControlSize;var test_id:string_view;var unit:string_view
    @make func make(label:string_view,value:string_view,delta:string_view="",delta_tone:StatDeltaTone=StatDeltaTone.Neutral,size:ControlSize=ControlSize.Md,test_id:string_view="",unit:string_view="") : StatProps { return StatProps{label:label,value:value,delta:delta,delta_tone:delta_tone,size:size,test_id:test_id,unit:unit} }
}
func stat_delta_color(t : StatDeltaTone) : ColorToken {
    if(t==StatDeltaTone.Positive){return ColorToken.Success}
    if(t==StatDeltaTone.Negative){return ColorToken.Danger}
    return ColorToken.OnSurfaceMuted
}
public func stat(b : &mut ViewBuilder, key : Key, props : StatProps) : NodeId {
    var sc=feedback_scale(b);var n=b.column(key,Style.new().gap(Space.XXS))
    var l=b.text(key_of("stat_label",key.id()),props.label,Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(n,l)
    var vr=TextRole.H3;if(props.size==ControlSize.Sm){vr=TextRole.H4}else if(props.size==ControlSize.Lg){vr=TextRole.H2}
    var vh=32.0f;if(props.size==ControlSize.Sm){vh=26.0f}else if(props.size==ControlSize.Lg){vh=40.0f}
    if(props.unit.size()>0u) {
        var vrow=b.row(key_of("stat_value_row",key.id()),Style.new().gap(Space.XXS).align_items(Align.Start))
        var v=b.text(key_of("stat_value",key.id()),props.value,Style.new().text(vr).foreground(ColorToken.OnSurface));b.child(vrow,v)
        var u=b.text(key_of("stat_unit",key.id()),props.unit,Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(vrow,u)
        b.child(n,vrow)
    } else {
        var v=b.text(key_of("stat_value",key.id()),props.value,Style.new().text(vr).foreground(ColorToken.OnSurface));b.child(n,v)
    }
    if(props.delta.size()>0u){var d=b.text(key_of("stat_delta",key.id()),props.delta,Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(stat_delta_color(props.delta_tone)));b.child(n,d)}
    var sem=kit_sem(Role.Status,props.label);sem.value=props.value;sem.description=props.delta;b.semantics(n,sem)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public struct KbdProps { var text:string_view;var test_id:string_view
    @make func make(text:string_view,test_id:string_view="") : KbdProps { return KbdProps{text:text,test_id:test_id} }
}
func kbd_tail_starts(tail : string_view, sym : string_view) : bool {
    if(tail.size() < sym.size()) { return false }
    return tail.subview(0u, sym.size()).equals(&sym)
}
// Common keycap glyphs are missing from many UI fonts (LiberationSans has no
// U+2318), which used to reserve an advance but paint nothing. Expand them to
// readable ASCII so a shortcut never depends on a missing glyph.
func kbd_ascii_label(text : string_view) : string {
    var out = string()
    var i : size_t = 0u
    while(i < text.size()) {
        var tail = text.subview(i, text.size())
        if(kbd_tail_starts(tail, "⌘")) { out.append_view("Cmd+"); i = i + 3u }
        else if(kbd_tail_starts(tail, "⌥")) { out.append_view("Alt+"); i = i + 3u }
        else if(kbd_tail_starts(tail, "⇧")) { out.append_view("Shift+"); i = i + 3u }
        else if(kbd_tail_starts(tail, "⌃")) { out.append_view("Ctrl+"); i = i + 3u }
        else if(kbd_tail_starts(tail, "↑↓")) { out.append_view("Up/Down"); i = i + 6u }
        else if(kbd_tail_starts(tail, "↑")) { out.append_view("Up"); i = i + 3u }
        else if(kbd_tail_starts(tail, "↓")) { out.append_view("Down"); i = i + 3u }
        else if(kbd_tail_starts(tail, "←")) { out.append_view("Left"); i = i + 3u }
        else if(kbd_tail_starts(tail, "→")) { out.append_view("Right"); i = i + 3u }
        else if(kbd_tail_starts(tail, "↵") || kbd_tail_starts(tail, "⏎")) { out.append_view("Enter"); i = i + 3u }
        else if(kbd_tail_starts(tail, "⎋")) { out.append_view("Esc"); i = i + 3u }
        else { out.append(text.at(i)); i = i + 1u }
    }
    return out
}
public func kbd(b : &mut ViewBuilder, key : Key, props : KbdProps) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    // Row + text: the row owns the keycap chrome so its padding and border are
    // measured, and the fixed height keeps the keycap compact.
    var n=b.row(key,Style.new().height(Dim.Px(20.0f*ts)).min_width(20.0f*ts).padding(Insets{left:5.0f*ts,top:0.0f,right:5.0f*ts,bottom:0.0f}).background(ColorToken.SurfaceSunken).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.XS).align_items(Align.Center).justify(Justify.Center))
    var label=kbd_ascii_label(props.text)
    var t=b.text(key_of("kbd_text",key.id()),label.to_view(),Style.new().text(TextRole.Code).foreground(ColorToken.OnSurfaceMuted))
    b.child(n,t)
    var sem=kit_sem(Role.Text,props.text);b.semantics(n,sem)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}
public struct StatusDotProps { var tone:FeedbackTone;var label:string_view;var pulse:bool;var test_id:string_view
    @make func make(tone:FeedbackTone,label:string_view,pulse:bool=false,test_id:string_view="") : StatusDotProps { return StatusDotProps{tone:tone,label:label,pulse:pulse,test_id:test_id} }
}
public func status_dot(b : &mut ViewBuilder, key : Key, props : StatusDotProps) : NodeId {
    var n=b.row(key,Style.new().gap(Space.XXS).align_items(Align.Center))
    var dot=b.row(key_of("status_dot_mark",key.id()),Style.new().width(Dim.Px(8.0f)).height(Dim.Px(8.0f)).radius(Radius.Full).background(feedback_color(props.tone)))
    b.child(n,dot)
    if(props.label.size()>0u){var l=b.text(key_of("status_dot_label",key.id()),props.label,Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(n,l)}
    if(props.pulse && !b.frame_data.reduced_motion){b.animate_spec(dot,AnimProperty.Opacity,0.5f,AnimationSpec{duration:Duration{ms:800.0f},easing:Easing.EaseInOut,delay:Duration{ms:0.0f},repeat:1000u32,alternate:true})}
    var sem=kit_sem(Role.Status,props.label);sem.states.live=feedback_live(props.tone);b.semantics(n,sem)
    if(props.test_id.size()>0u){b.test_id(n,props.test_id)}
    return n
}

// Ring/halo style for an active marker (stepper circle, selected dot, avatar).
// The returned style is a round box that pads `ring_px` around an
// `inner_px` marker, so the caller builds the inner circle as its child:
//   var halo = b.row(k, ring_style(24.0f, 4.0f, ColorToken.Selection))
//   b.child(halo, inner_circle)
// It composes existing style primitives instead of needing an outline/shadow
// property the layout does not expose.
public func ring_style(inner_px : float, ring_px : float, color : ColorToken) : Style {
    var r=ring_px;if(r<0.0f){r=0.0f}
    var i=inner_px;if(i<0.0f){i=0.0f}
    return Style.new().width(Dim.Px(i+2.0f*r)).height(Dim.Px(i+2.0f*r)).padding(Insets::symmetric(r,r)).align_items(Align.Center).justify(Justify.Center).background(color).radius(Radius.Full)
}

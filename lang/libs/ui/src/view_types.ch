// P1.3 supporting value types for ViewBuilder. No layout/paint behavior.
using std::Option;
using std::Result;
using std::Unit;
using std::string_view;

public enum Direction { Auto, Ltr, Rtl }
public enum Breakpoint { Sm, Md, Lg, Xl }
public enum Overflow { Visible, Clip, Scroll }
public enum Align { Start, Center, End, Stretch, Baseline }
public enum Justify { Start, Center, End, SpaceBetween, SpaceAround, SpaceEvenly }
public enum Axis { Horizontal, Vertical, Both }
public enum TextAlign { Start, Center, End, Justify }
public enum WrapMode { NoWrap, Wrap, WrapReverse }
public enum TextOverflow { Clip, Ellipsis }
public enum WidgetState { Hover, Focus, Pressed, Disabled, Selected, Checked, Invalid }
public enum OverlayLayer { Tooltip, Popover, Menu, Dialog, Toast }
public enum OverlayPlacement { AnchorStart, BottomStart, BottomEnd, TopStart, TopEnd, RightStart, LeftStart, Center }
public enum Easing { Linear, EaseIn, EaseOut, EaseInOut, Spring }
public enum AnimProperty { Opacity, TranslateX, TranslateY, Scale, Rotate, Background, Width, Height, Foreground, Border, Radius, Basis, InsetTop, InsetRight, InsetBottom, InsetLeft }
public enum Cursor { Arrow, IBeam, Hand, Wait, Crosshair, Move, ResizeNS, ResizeEW, ResizeNESW, ResizeNWSE, NotAllowed }
public enum ImageFit { Contain, Cover, Fill, None, ScaleDown }
public enum ImageFilter { Nearest, Bilinear }
@direct_init public struct NineSlice {
    var src_left : float; var src_top : float; var src_right : float; var src_bottom : float
    var dst_left : float; var dst_top : float; var dst_right : float; var dst_bottom : float
    var tile_center : bool
    @make func none() : NineSlice { return NineSlice { src_left : 0.0f, src_top : 0.0f, src_right : 0.0f, src_bottom : 0.0f, dst_left : 0.0f, dst_top : 0.0f, dst_right : 0.0f, dst_bottom : 0.0f, tile_center : false } }
    @make func make(sl : float, st : float, sr : float, sb : float, dl : float, dt : float, dr : float, db : float, tile : bool) : NineSlice { return NineSlice { src_left : sl, src_top : st, src_right : sr, src_bottom : sb, dst_left : dl, dst_top : dt, dst_right : dr, dst_bottom : db, tile_center : tile } }
}

public enum Role {
    Unknown, Button, Checkbox, Radio, Switch, Slider, TextField, MultilineTextField,
    Combobox, Listbox, Option, Spinbutton, SearchBox,
    Heading, Text, Image, Link, List, ListItem, Table, Grid, Row, Cell, ColumnHeader,
    Tree, TreeItem, Tab, TabList, TabPanel, Menu, MenuItem, MenuBar, MenuButton,
    Toolbar, Banner, Main, Navigation,
    Dialog, AlertDialog, Alert, Tooltip, ProgressBar, Status, Group, Form, Label,
    Separator, ScrollView, Canvas, Custom
}

public struct WindowId {
    private var index_value : u32
    private var generation_value : u32
    func make(index : u32, generation : u32) : WindowId { return WindowId{index_value:index,generation_value:generation} }
    public func index(&self) : u32 { return self.index_value }
    public func generation(&self) : u32 { return self.generation_value }
    public func is_valid(&self) : bool { return self.index_value!=0u32 && self.generation_value!=0u32 }
    public func equals_window(&self, other : WindowId) : bool { return self.index_value==other.index_value && self.generation_value==other.generation_value }
}

public struct CanvasId {
    private var value : u32
    func zero() : CanvasId { return CanvasId { value : 0u32 } }
    // Distinct canvases are addressed by distinct ids. Zero stays the "no
    // canvas" handle (view defaults and headless fallbacks); apps construct
    // stable ids for their own canvases with make.
    @make public func make(value : u32) : CanvasId { return CanvasId { value : value } }
    public func raw(&self) : u32 { return self.value }
    public func is_valid(&self) : bool { return self.value != 0u32 }
    public func equals_canvas(&self, other : CanvasId) : bool { return self.value == other.value }
}
public struct IconId {
    private var value : u32
    func zero() : IconId { return IconId { value : 0u32 } }
    @make public func make(index : u32) : IconId { return IconId { value : index } }
    public func index(&self) : u32 { return self.value }
}
public struct ImageHandle {
    private var index_value : u32
    private var generation_value : u32
    func zero() : ImageHandle { return ImageHandle { index_value : 0u32, generation_value : 0u32 } }
    @make public func make(index : u32, generation : u32) : ImageHandle { return ImageHandle { index_value : index, generation_value : generation } }
    public func index(&self) : u32 { return self.index_value }
    public func generation(&self) : u32 { return self.generation_value }
}
public variant ImageState { Missing() Loading() Ready(value : ImageHandle) Failed(err : UiError) }
@direct_init public struct ImageCacheStats { var entries : u32; var bytes : u64; var hits : u64; var misses : u64; var dedup : u64; var evictions : u64; var failures : u64 }
public struct FontHandle {
    private var index_value : u32
    private var generation_value : u32
    func zero() : FontHandle { return FontHandle.make(0u32, 0u32) }
    // Registry factory used only by ui_fonts; fields stay private. Passing a
    // handle that was not issued by the active provider is rejected by lookup.
    @make public func make(index : u32, generation : u32) : FontHandle {
        return FontHandle { index_value : index, generation_value : generation }
    }
    public func index(&self) : u32 { return self.index_value }
    public func generation(&self) : u32 { return self.generation_value }
}
public struct CommandId {
    private var value : u32
    func zero() : CommandId { return CommandId{value:0u32} }
    @make public func make(value : u32) : CommandId { return CommandId{value:value} }
    public func raw(&self) : u32 { return self.value }
    public func is_valid(&self) : bool { return self.value != 0u32 }
    public func equals_command(&self, other : CommandId) : bool { return self.value == other.value }
}

@direct_init
public struct FrameInfo {
    var window : WindowId
    var viewport : Viewport
    var scale : float
    var text_scale : float
    var theme : ThemeMode
    var reduced_motion : bool
    var locale : string_view
    var direction : Direction
    var frame : u64
    var now_ms : double
    var focused : bool
    var occluded : bool
    var renderer : Renderer
    var gpu_backend : GpuBackend
}

@direct_init
public struct Viewport {
    var size : Size
    var safe_area : Insets
    var breakpoint : Breakpoint
}

public variant Dim {
    Auto()
    Px(value : float)
    Percent(value : float)
    Fill()
}
public variant Position { Relative() Absolute(top : Dim, right : Dim, bottom : Dim, left : Dim) }
public variant ScrollAnchor { Start() End() Center() Node(key : Key) }
public variant GridTrack { Px(value : float) Fr(value : float) Auto() }
public variant ImageSource {
    Path(path : string_view)
    Bytes(bytes : &[u8])
    Handle(h : ImageHandle)
    Placeholder()
}

@direct_init
public struct Border { var width : float; var color : ColorToken }

// Direction of an additive gradient background.
public enum GradientAxis { Vertical, Horizontal, DiagonalDown, DiagonalUp }

// Additive gradient background value. It deliberately holds only plain,
// heap-free data (tokens + axis) so it can be stored inside an interned
// StyleData without sharing ownership.
@direct_init
public struct GradientBackground {
    var from : ColorToken
    var to : ColorToken
    var axis : GradientAxis
    public func none() : GradientBackground {
        return GradientBackground { from : ColorToken.Transparent, to : ColorToken.Transparent, axis : GradientAxis.Vertical }
    }
    public func vertical(from : ColorToken, to : ColorToken) : GradientBackground {
        return GradientBackground { from : from, to : to, axis : GradientAxis.Vertical }
    }
    public func horizontal(from : ColorToken, to : ColorToken) : GradientBackground {
        return GradientBackground { from : from, to : to, axis : GradientAxis.Horizontal }
    }
    public func diagonal(from : ColorToken, to : ColorToken, down : bool) : GradientBackground {
        if(down) { return GradientBackground { from : from, to : to, axis : GradientAxis.DiagonalDown } } else { return GradientBackground { from : from, to : to, axis : GradientAxis.DiagonalUp } }
    }
}

// Additive per-side border value. `Style.border()` keeps painting a uniform
// border; `Style.border_sides()` (or the individual `border_top/right/
// bottom/left` methods) overrides any side without changing `Border` itself.
@direct_init
public struct BorderSides {
    var top : Border
    var right : Border
    var bottom : Border
    var left : Border
    public func none() : BorderSides {
        var z = Border { width : 0.0f, color : ColorToken.Transparent }
        return BorderSides { top : z, right : z, bottom : z, left : z }
    }
    public func all(b : Border) : BorderSides {
        return BorderSides { top : b, right : b, bottom : b, left : b }
    }
    public func horizontal(b : Border) : BorderSides {
        var z = Border { width : 0.0f, color : ColorToken.Transparent }
        return BorderSides { top : z, right : b, bottom : z, left : b }
    }
    public func vertical(b : Border) : BorderSides {
        var z = Border { width : 0.0f, color : ColorToken.Transparent }
        return BorderSides { top : b, right : z, bottom : b, left : z }
    }
}

@direct_init
public struct TextSpan {
    var text : string_view
    var role : TextRole
    var color : ColorToken
    var weight : FontWeight
    var italic : bool
    var family : FontFamily
    var features : TextFeatures
    var link : Option<string_view>
    var decoration : u8
}

// P2.3c additive rich style. Zero `size`/`line_height`/`letter_spacing` and an
// empty `family_name` inherit the paragraph style. `TextSpan` callers keep
// working unchanged: `rich_style_from_text_span` fills the face fields it
// already carries and leaves size/leading inherited.
@direct_init
public struct RichStyle {
    var weight : FontWeight
    var italic : bool
    var family : FontFamily
    var family_name : string_view
    var size : float
    var line_height : float
    var letter_spacing : float
    var features : TextFeatures
    var has_features : bool
}

// One run of rich text with an explicitly styled face/size, optional
// background, link and decoration bitmask (1 underline, 2 strikethrough,
// 4 overline). This is the additive path for P2.3c; the existing TextSpan
// `rich_text` API is unchanged and lowers to the same run table.
@direct_init
public struct RichSpan {
    var text : string_view
    var style : RichStyle
    var color : ColorToken
    var background : ColorToken
    var link : Option<string_view>
    var decoration : u8
    // Additive raw overrides: when `use_raw_color` / `use_raw_background` is
    // true the concrete Color wins over the token lookup for that span.
    var color_raw : Color
    var background_raw : Color
    var use_raw_color : bool
    var use_raw_background : bool
}

// Convenience constructor for a plain token-colored rich span.
public func rich_span(text : string_view, style : RichStyle, color : ColorToken,
                      background : ColorToken, link : Option<string_view>,
                      decoration : u8) : RichSpan {
    return RichSpan { text : text, style : style, color : color, background : background,
        link : link, decoration : decoration,
        color_raw : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        background_raw : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        use_raw_color : false, use_raw_background : false }
}

// Convenience constructor for a rich span with concrete colors (for example a
// highlight color or a document palette color that has no theme token). Pass
// Color.rgba(0,0,0,0) for `background` with has_background=false for none.
public func rich_span_raw(text : string_view, style : RichStyle, color : Color,
                          background : Color, has_background : bool, decoration : u8) : RichSpan {
    return RichSpan { text : text, style : style, color : ColorToken.OnSurface,
        background : ColorToken.Transparent, link : Option.None<string_view>(),
        decoration : decoration, color_raw : color, background_raw : background,
        use_raw_color : true, use_raw_background : has_background }
}

public const TEXT_DECORATION_UNDERLINE : u8 = 1u8
public const TEXT_DECORATION_STRIKETHROUGH : u8 = 2u8
public const TEXT_DECORATION_OVERLINE : u8 = 4u8

public func rich_style_inherit() : RichStyle {
    return RichStyle {
        weight : FontWeight.Regular, italic : false, family : FontFamily.Ui,
        family_name : "", size : 0.0f, line_height : 0.0f, letter_spacing : 0.0f,
        features : TextFeatures { ligatures : false, tabular_numbers : false,
            slashed_zero : false, stylistic_set : 0u8, raw_tags : zeroed<[0]u32>() },
        has_features : false
    }
}

public func rich_style_from_text_span(span : TextSpan) : RichStyle {
    return RichStyle {
        weight : span.weight, italic : span.italic, family : span.family,
        family_name : "", size : 0.0f, line_height : 0.0f, letter_spacing : 0.0f,
        features : span.features, has_features : true
    }
}

// Builder-side run metadata kept parallel to the TextSpan table.
@direct_init
public struct RichTextRun {
    var style : RichStyle
    var background : ColorToken
    var color_raw : Color
    var background_raw : Color
    var use_raw_color : bool
    var use_raw_background : bool
}

@direct_init
public struct GridTracks {
    var columns : &[GridTrack]
    var rows : &[GridTrack]
    var gap : Space
}

@direct_init
public struct AnimationSpec {
    var duration : Duration
    var easing : Easing
    var delay : Duration
    var repeat : u32
    var alternate : bool
}

@direct_init
public struct SemState {
    var focusable : bool; var focused : bool; var disabled : bool
    var checked : bool; var selected : bool; var expanded : bool
    var busy : bool; var invalid : bool; var readonly : bool
    var required : bool; var pressed : bool; var hidden : bool
    var modal : bool; var live : u8
    var multiselectable : bool
}

@direct_init
public struct SemAction {
    var press : bool; var focus : bool; var set_value : bool
    var scroll_into_view : bool; var expand : bool; var collapse : bool
    var increment : bool; var decrement : bool
}

@direct_init
public struct Semantics {
    var role : Role
    var label : string_view
    var description : string_view
    var value : string_view
    var alt : string_view
    var lang : string_view
    var placeholder : string_view
    var error : string_view
    var states : SemState
    var actions : SemAction
    var level : u8
    var pos_in_set : u32
    var set_size : u32
    var row_index : u32
    var column_index : u32
    var selected_index : i32
    var labelled_by : Option<NodeId>
    var described_by : Option<NodeId>
    var controls : Option<NodeId>
    var owns : Option<NodeId>
    var active_descendant : Option<NodeId>
    var has_popup : bool
    var secure : bool
}

public enum ControlKind { None, Slider, RadioGroup, Segmented, ToggleGroup, Menu, Tree }

@direct_init
public struct ControlMeta {
    var kind : ControlKind
    var min_value : float
    var max_value : float
    var step : float
    var value : float
    var nav_group : bool
    var text_input : bool
    var submit_enter : bool
    var submit_ctrl_enter : bool
    @make func make(kind : ControlKind, min_value : float, max_value : float, step : float, value : float, nav_group : bool) : ControlMeta {
        return ControlMeta{kind:kind,min_value:min_value,max_value:max_value,step:step,value:value,nav_group:nav_group,text_input:false,submit_enter:false,submit_ctrl_enter:false}
    }
    func none() : ControlMeta {
        return ControlMeta{kind:ControlKind.None,min_value:0.0f,max_value:0.0f,step:0.0f,value:0.0f,nav_group:false,text_input:false,submit_enter:false,submit_ctrl_enter:false}
    }
}
public func text_input_meta(submit_enter : bool, submit_ctrl_enter : bool) : ControlMeta {
    return ControlMeta{kind:ControlKind.None,min_value:0.0f,max_value:0.0f,step:0.0f,value:0.0f,nav_group:false,text_input:true,submit_enter:submit_enter,submit_ctrl_enter:submit_ctrl_enter}
}

public struct Component {
    internal var root : NodeId
    internal var key_value : Key
    internal var name_value : string_view
}


@direct_init
public struct WindowSpec {
    var title : string_view
    var size : Size
    var min_size : Size
    var max_size : Size
    var position : Option<Point>
    var resizable : bool
    var decorated : bool
    var always_on_top : bool
    var transparent : bool
    var start_visible : bool
    @make func make() : WindowSpec {
        return WindowSpec{title:"Window",size:Size.new(640.0f,480.0f),min_size:Size.new(0.0f,0.0f),max_size:Size.new(0.0f,0.0f),position:Option.None<Point>(),resizable:true,decorated:true,always_on_top:false,transparent:false,start_visible:true}
    }
}

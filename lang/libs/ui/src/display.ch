// P1.8 display list and Painter. Commands only; no rasterization or host.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using std::Unit;

@direct_init
public struct GradientStop { var offset : float; var color : Color }
public variant Gradient {
    Linear(start : Point, end : Point, stops : vector<GradientStop>)
    Radial(center : Point, radius : float, stops : vector<GradientStop>)
}
public enum StrokeCap { Butt, Round, Square }
public enum StrokeJoin { Miter, Round, Bevel }

public variant PathCommand {
    MoveTo(p : Point) MoveBy(p : Point)
    LineTo(p : Point) LineBy(p : Point)
    HorizontalTo(x : float) HorizontalBy(dx : float)
    VerticalTo(y : float) VerticalBy(dy : float)
    QuadTo(c : Point, p : Point) QuadBy(c : Point, p : Point)
    CubicTo(c1 : Point, c2 : Point, p : Point) CubicBy(c1 : Point, c2 : Point, p : Point)
    SmoothQuadTo(p : Point) SmoothQuadBy(p : Point)
    SmoothCubicTo(c2 : Point, p : Point) SmoothCubicBy(c2 : Point, p : Point)
    ArcTo(rx : float, ry : float, rotation : float, large : bool, sweep : bool, p : Point)
    ArcBy(rx : float, ry : float, rotation : float, large : bool, sweep : bool, p : Point)
    Close()
}
@direct_init
public struct Path { var commands : vector<PathCommand>; var fill_rule : u8 }

@direct_init
public struct CanvasPaint {
    var node : NodeId
    var key : Key
    var id : CanvasId
    var bounds : Rect
    var scale : float
}

public namespace ui_internal {

@direct_init
public struct GlyphQuad {
    var entry : GlyphAtlasEntry
    var x : float
    var y : float
    var color : Color
    var opacity : float
    var u0 : float
    var v0 : float
    var u1 : float
    var v1 : float
    var outcome : u8          // 1 glyf, 2 unsupported, 3 color bitmap, 4 missing
    var span : u32
    var link : string_view
    var decoration : u8
}


public enum DisplayCommandKind {
    Rect, RoundedRect, Border, Line, Path, Gradient, Shadow, Image, Icon, Text,
    ClipPush, ClipPop, LayerPush, LayerPop, TransformPush, TransformPop
}

@direct_init
public struct DisplayCommand {
    var kind : DisplayCommandKind
    var rect : Rect
    var p0 : Point
    var p1 : Point
    var radius : float
    var width : float
    var opacity : float
    var color : Color
    var transform : Transform2D
    var clip : Rect
    var has_clip : bool
    var text : string_view
    var text_style : TextStyle
    var baseline : float
    var layer : u8
    var z : i32
    var path_index : u32
    var has_path_gradient : bool
    var text_transformed : bool
    var stroke_cap : u8
    var stroke_join : u8
    var gradient_index : u32
    var image : ImageHandle
    var image_fit : ImageFit
    var image_filter : ImageFilter
    var nine_slice : NineSlice
    var icon : IconId
    var glyph_start : u32
    var glyph_count : u32
}

@direct_init
public struct DisplayList {
    var commands : vector<DisplayCommand>
    var paths : vector<Path>
    var gradients : vector<Gradient>
    var glyphs : vector<GlyphQuad>
    var viewport : Size
    var text_arena : FrameArena
    var mask_cache : MaskCache

    // vector<Path> owns a nested command vector per element; empty it explicitly
    // before dropping/reusing the outer buffer so paths do not leak.
    func clear_paths(&mut self) {
        unsafe {
            var i : size_t = 0u
            while(i < self.paths.size()) { var pp = self.paths.get_ptr(i); pp.commands.clear(); i = i + 1u }
            self.paths.clear()
        }
    }
    func clear_gradients(&mut self) {
        unsafe {
            var i:size_t=0u
            while(i<self.gradients.size()){
                var g=self.gradients.get_ptr(i)
                switch(g) { Linear(_,_,stops)=>{stops.release()} Radial(_,_,stops)=>{stops.release()} }
                i=i+1u
            }
            self.gradients.release()
        }
    }
    @delete func delete(&mut self) { self.clear_paths(); self.mask_cache.close(); self.clear_gradients(); self.commands.clear(); self.glyphs.clear() }
}

@direct_init
public struct PaintProps {
    var background : Color
    var foreground : Color
    var border_width : float
    var border_color : Color
    var radius : float
    var shadow : Shadow
    var opacity : float
    var overflow : Overflow
    var z : i32
    var text : TextStyle
    var wrap : WrapMode
    var max_lines : u16
    var text_overflow : TextOverflow
    var text_align : TextAlign
    var direction : Direction
}
func display_empty_paint() : PaintProps {
    return PaintProps {
        background : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        foreground : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        border_width : 0.0f, border_color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        radius : 0.0f, shadow : Shadow { x : 0.0f, y : 0.0f, blur : 0.0f, spread : 0.0f, color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 } },
        opacity : 1.0f, overflow : Overflow.Visible, z : 0i32,
        text : layout_text_style_default(), wrap : WrapMode.NoWrap, max_lines : 0u16,
        text_overflow : TextOverflow.Clip, text_align : TextAlign.Start, direction : Direction.Auto
    }
}
func display_resolve(st : &mut DisplayState, style_id : u32, theme : &Theme) : PaintProps {
    if(st.has_paint && st.last_style_id == style_id) { return st.last_paint }
    var r = style_resolve(Style { id : style_id }, theme)
    var p = PaintProps {
        background : r.background, foreground : r.foreground,
        border_width : r.border_width, border_color : r.border_color,
        radius : r.radius, shadow : r.shadow, opacity : r.opacity,
        overflow : r.overflow, z : r.z, text : r.text,
        wrap : r.wrap, max_lines : r.max_lines, text_overflow : r.text_overflow, text_align : r.text_align, direction : r.direction
    }
    st.last_style_id = style_id; st.last_paint = p; st.has_paint = true
    return p
}

@direct_init
public struct HitRecord {
    var node : NodeId
    var key : Key
    var rect : Rect
    var device_rect : Rect
    var transform : Transform2D
    var clip : Rect
    var device_clip : Rect
    var has_clip : bool
    var z : i32
    var order : u32
    var tab_index : i32
    var focusable : bool
    var interactive : bool
    var disabled : bool
    var scrollable : bool
    var parent : u32
}

@direct_init
public struct DisplayState {
    var list : DisplayList
    var last_style_id : u32
    var last_paint : PaintProps
    var has_paint : bool
    var focus_key : Option<Key>
    var hover_key : Option<Key>
    var pressed_key : Option<Key>
    var theme_mode : ThemeMode
    var hits : vector<HitRecord>
    var atlas : GlyphAtlas
    var anim : AnimationState
    var anim_now : double
    var anim_reduced : bool
    public func new(capacity : u32) : DisplayState {
        var l = DisplayList { commands : vector<DisplayCommand>(), paths : vector<Path>(),
            gradients : vector<Gradient>(), glyphs : vector<GlyphQuad>(), viewport : Size.zero(),
            text_arena : FrameArena.new(1024u * 1024u), mask_cache : MaskCache.new() }
        l.commands.reserve(capacity as size_t)
        return DisplayState { list : l, last_style_id : 0u32,
            last_paint : display_empty_paint(), has_paint : false,
            focus_key : Option.None<Key>(), hover_key : Option.None<Key>(),
            hits : vector<HitRecord>(), atlas : GlyphAtlas.new(4u32, 1024u32),
            pressed_key : Option.None<Key>(), theme_mode : ThemeMode.Light, anim : AnimationState.new(), anim_now : 0.0, anim_reduced : false }
    }
}

public interface RenderBackend {
    func submit(&mut self, display : &DisplayList, damage : &[Rect]) : Result<Unit, UiError>
    func present(&mut self) : Result<Unit, UiError>
    func resize(&mut self, width : u32, height : u32)
    func device_lost(&mut self)
}

public struct RecordingBackend {
    var submits : u32
    var presents : u32
    var resizes : u32
    var lost : u32
    var last_commands : u32
    var last_damage : vector<Rect>
    @make func make() : RecordingBackend {
        return RecordingBackend { submits : 0u32, presents : 0u32, resizes : 0u32,
            lost : 0u32, last_commands : 0u32, last_damage : vector<Rect>() }
    }
}

impl RenderBackend for RecordingBackend {
    func submit(&mut self, display : &DisplayList, damage : &[Rect]) : Result<Unit, UiError> {
        self.submits = self.submits + 1u32
        self.last_commands = display.commands.size() as u32
        self.last_damage.clear()
        var i : size_t = 0u
        while(i < damage.size()) { self.last_damage.push(damage[i]); i = i + 1u }
        return Result.Ok<Unit, UiError>(Unit{})
    }
    func present(&mut self) : Result<Unit, UiError> {
        self.presents = self.presents + 1u32
        return Result.Ok<Unit, UiError>(Unit{})
    }
    func resize(&mut self, width : u32, height : u32) {
        self.resizes = self.resizes + 1u32
    }
    func device_lost(&mut self) {
        self.lost = self.lost + 1u32
    }
}

func display_command_bounds(c : DisplayCommand, viewport : Size) : Option<Rect> {
    var r = c.rect
    if(c.kind == DisplayCommandKind.Line) {
        r = Rect.from_ltrb(min32(c.p0.x,c.p1.x), min32(c.p0.y,c.p1.y), max32(c.p0.x,c.p1.x), max32(c.p0.y,c.p1.y))
    } else if(c.kind == DisplayCommandKind.Text) {
        if(r.w <= 0.0f) { r = Rect.new(r.x, r.y, 1.0f, max32(1.0f, c.baseline - r.y)) }
    } else if(c.kind == DisplayCommandKind.ClipPush || c.kind == DisplayCommandKind.ClipPop ||
              c.kind == DisplayCommandKind.LayerPush || c.kind == DisplayCommandKind.LayerPop ||
              c.kind == DisplayCommandKind.TransformPush || c.kind == DisplayCommandKind.TransformPop) {
        return Option.None<Rect>()
    }
    if(r.w <= 0.0f || r.h <= 0.0f) { return Option.None<Rect>() }
    var tr = display_transform_rect(c.transform, r)
    if(c.has_clip) { tr = display_rect_intersect(tr, c.clip, true) }
    tr = display_rect_intersect(tr, Rect.new(0.0f,0.0f,viewport.width,viewport.height), true)
    if(tr.w <= 0.0f || tr.h <= 0.0f) { return Option.None<Rect>() }
    return Option.Some<Rect>(tr)
}

public func display_damage(st : &DisplayState, viewport : Size, full : bool) : vector<Rect> {
    var out = vector<Rect>()
    if(full) { out.push(Rect.new(0.0f,0.0f,viewport.width,viewport.height)); return out }
    unsafe {
        var i : size_t = 0u
        while(i < st.list.commands.size()) {
            var b = display_command_bounds(st.list.commands.get_ptr(i)[0], viewport)
            if(b is Option.Some) { var Some(r)=b else continue; out.push(r) }
            i = i + 1u
        }
    }
    return out
}

func display_kind_name(k : DisplayCommandKind) : string_view {
    switch(k) {
        DisplayCommandKind.Rect => return "rect"
        DisplayCommandKind.RoundedRect => return "roundrect"
        DisplayCommandKind.Border => return "border"
        DisplayCommandKind.Line => return "line"
        DisplayCommandKind.Path => return "path"
        DisplayCommandKind.Gradient => return "gradient"
        DisplayCommandKind.Shadow => return "shadow"
        DisplayCommandKind.Image => return "image"
        DisplayCommandKind.Icon => return "icon"
        DisplayCommandKind.Text => return "text"
        DisplayCommandKind.ClipPush => return "clippush"
        DisplayCommandKind.ClipPop => return "clippop"
        DisplayCommandKind.LayerPush => return "layerpush"
        DisplayCommandKind.LayerPop => return "layerpop"
        DisplayCommandKind.TransformPush => return "transformpush"
        DisplayCommandKind.TransformPop => return "transformpop"
    }
    return "unknown"
}

public func display_serialize(st : &DisplayState) : string {
    unsafe {
    var out = string("DISPLAY 1\n")
    out.append_view("viewport "); out.append_float(st.list.viewport.width,3); out.append(' '); out.append_float(st.list.viewport.height,3); out.append('\n')
    out.append_view("commands "); out.append_integer(st.list.commands.size() as int); out.append('\n')
    out.append_view("paths "); out.append_integer(st.list.paths.size() as int); out.append_view(" gradients "); out.append_integer(st.list.gradients.size() as int); out.append('\n')
    var i : size_t = 0u
    while(i < st.list.commands.size()) {
        var c = st.list.commands.get_ptr(i)[0]
        out.append_integer(i as int); out.append(' '); out.append_view(display_kind_name(c.kind))
        out.append_view(" rect "); out.append_float(c.rect.x,3); out.append(' '); out.append_float(c.rect.y,3); out.append(' '); out.append_float(c.rect.w,3); out.append(' '); out.append_float(c.rect.h,3)
        out.append_view(" color "); out.append_integer(c.color.r as int); out.append(' '); out.append_integer(c.color.g as int); out.append(' '); out.append_integer(c.color.b as int); out.append(' '); out.append_integer(c.color.a as int)
        out.append_view(" radius "); out.append_float(c.radius,3); out.append_view(" width "); out.append_float(c.width,3)
        out.append_view(" opacity "); out.append_float(c.opacity,3); out.append_view(" layer "); out.append_integer(c.layer as int); out.append_view(" z "); out.append_integer(c.z as int)
        out.append_view(" transform "); var tm : size_t = 0u; while(tm < 6u) { out.append_float(c.transform.m[tm],3); out.append(' '); tm=tm+1u }
        out.append_view("clip "); if(c.has_clip) { out.append_float(c.clip.x,3); out.append(' '); out.append_float(c.clip.y,3); out.append(' '); out.append_float(c.clip.w,3); out.append(' '); out.append_float(c.clip.h,3) } else { out.append_view("none") }
        out.append_view(" text "); out.append_view(&c.text); out.append_view(" baseline "); out.append_float(c.baseline,3)
        out.append_view(" path "); out.append_integer(c.path_index as int); out.append_view(" gradient "); out.append_integer(c.gradient_index as int)
        out.append('\n')
        i = i + 1u
    }
    return out

    }}

func display_empty_command(kind : DisplayCommandKind) : DisplayCommand {
    return DisplayCommand {
        kind : kind, rect : Rect.zero(), p0 : Point.zero(), p1 : Point.zero(),
        radius : 0.0f, width : 0.0f, opacity : 1.0f,
        color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        transform : Transform2D.identity(), clip : Rect.zero(), has_clip : false,
        text : "", text_style : layout_text_style_default(),
        baseline : 0.0f, layer : 0u8, z : 0i32, path_index : 0u32,
        gradient_index : 0u32, has_path_gradient : false, text_transformed : false, image : ImageHandle.zero(), icon : IconId.zero(),
        image_fit : ImageFit.Fill, image_filter : ImageFilter.Nearest, nine_slice : NineSlice.none(),
        stroke_cap : 0u8, stroke_join : 0u8,
        glyph_start : 0u32, glyph_count : 0u32
    }
}

func layout_text_style_default() : TextStyle {
    return TextStyle {
        family : FontFamily.Ui, family_name : "", size : 14.0f,
        weight : FontWeight.Regular, italic : false,
        line_height : 20.0f / 14.0f, letter_spacing : 0.0f,
        features : TextFeatures { ligatures : false, tabular_numbers : false,
            slashed_zero : false, stylistic_set : 0u8, raw_tags : zeroed<[0]u32>() },
        tab_size : 4u8
    }
}

func display_emit(list : *mut DisplayList, c : DisplayCommand) {
    unsafe {
        if(list == null) { return }
        if(c.text.size() > 0u) {
            var p = list.text_arena.alloc(c.text.size(), 1u)
            if(p is Result.Ok) {
                var Ok(dst) = p else return
                memcpy(dst as *mut void, c.text.data() as *mut void, c.text.size())
                c.text = string_view(dst as *char, c.text.size())
            }
        }
        list.commands.push(c)
    }
}

func display_rect_intersect(a : Rect, b : Rect, has_b : bool) : Rect {
    if(!has_b) { return a }
    var x0 = max32(a.x, b.x)
    var y0 = max32(a.y, b.y)
    var x1 = min32(a.x2(), b.x2())
    var y1 = min32(a.y2(), b.y2())
    if(x1 <= x0 || y1 <= y0) { return Rect.zero() }
    return Rect.from_ltrb(x0, y0, x1, y1)
}

func display_transform_rect(t : Transform2D, r : Rect) : Rect {
    var p0 = t.transform_point(Point { x : r.x, y : r.y })
    var p1 = t.transform_point(Point { x : r.x2(), y : r.y })
    var p2 = t.transform_point(Point { x : r.x, y : r.y2() })
    var p3 = t.transform_point(Point { x : r.x2(), y : r.y2() })
    var x0 = min32(min32(p0.x, p1.x), min32(p2.x, p3.x))
    var y0 = min32(min32(p0.y, p1.y), min32(p2.y, p3.y))
    var x1 = max32(max32(p0.x, p1.x), max32(p2.x, p3.x))
    var y1 = max32(max32(p0.y, p1.y), max32(p2.y, p3.y))
    return Rect.from_ltrb(x0, y0, x1, y1)
}

func display_clamp_opacity(v : float) : float {
    if(v != v || v < 0.0f) { return 0.0f }
    if(v > 1.0f) { return 1.0f }
    return v
}

func display_text_scale(t : Transform2D) : float {
    if(!finite32(t.m[1]) || !finite32(t.m[2])) { return 1.0f }
    if(t.m[1] > 0.0001f || t.m[1] < -0.0001f || t.m[2] > 0.0001f || t.m[2] < -0.0001f) { return 1.0f }
    var sx = t.m[0]; var sy = t.m[3]
    if(sx < 0.0f) { sx = 0.0f - sx }
    if(sy < 0.0f) { sy = 0.0f - sy }
    if(sx <= 0.0f || sy <= 0.0f) { return 1.0f }
    if(sx > sy) { return sx }
    return sy
}

func display_build_text_run(state : &mut DisplayState, textctx : &TextContext, text : string_view,
                            style : TextStyle, rect : Rect, baseline : float, color : Color,
                            tr : Transform2D, clip : Rect, has_clip : bool, opacity : float,
                            wrap : WrapMode, max_lines : u16, overflow : TextOverflow, align : TextAlign, direction : Direction) : u32 {
    var size = style.size
    if(size <= 0.0f || size != size) { size = 14.0f }
    var scale = display_text_scale(tr)
    var rotated = absf32(tr.m[1]) > 0.0001f || absf32(tr.m[2]) > 0.0001f
    var px_size = size * scale
    var origin = tr.transform_point(Point.new(rect.x, baseline))
    if(rotated) { scale = 1.0f; px_size = size; origin = Point.new(rect.x, baseline) }
    var shaped_style = style
    shaped_style.size = px_size
    var constraints = TextConstraints { max_width : 0.0f, max_lines : max_lines,
        wrap : wrap, overflow : overflow, tab_size : style.tab_size, direction : direction }
    if(wrap != WrapMode.NoWrap && rect.w > 0.0f) { constraints.max_width = rect.w * scale }
    else { constraints.max_width = 0.0f }
    var sr=shaper_shape(textctx,text,shaped_style,constraints,0u32)
    var shape:TextShapeResult
    if(sr is Result.Ok){var Ok(sv)=sr else return 0u32; shape=sv}
    else { shape=text_shape_run(textctx,text,shaped_style,constraints) }
    var glyph_start = state.list.glyphs.size() as u32
    var line_i : size_t = 0u
    while(line_i < shape.lines.size()) {
        var line = unsafe(shape.lines.get_ptr(line_i)[0])
        var xoff = 0.0f
        if(align == TextAlign.Center) { xoff = (shape.metrics.width - line.width) * 0.5f }
        else if(align == TextAlign.End) { xoff = shape.metrics.width - line.width }
        var pen_x = origin.x + xoff
        var gi = line.start
        var ge = line.start + line.count
        var justify_extra = 0.0f
        if(align == TextAlign.Justify && line_i + 1u < shape.lines.size() && constraints.max_width > line.width) {
            var spaces = 0u32
            var si = line.start
            while(si < ge && si < (shape.glyphs.size() as u32)) {
                var ss=unsafe(shape.glyphs.get_ptr(si as size_t)[0])
                if((ss.flags & 2u32) != 0u32) { spaces = spaces + 1u32 }
                si = si + 1u32
            }
            if(spaces > 0u32) { justify_extra = (constraints.max_width - line.width) / (spaces as float) }
        }
        while(gi < ge && gi < shape.glyphs.size() as u32) {
            var sg = unsafe(shape.glyphs.get_ptr(gi as size_t)[0])
            var font_ptr = text_font_set_face_font(textctx.font_set, sg.face)
            if(font_ptr == null && textctx.has_font) { font_ptr = unsafe(&raw mut textctx.font_value) }
            if(font_ptr != null) {
                var e = glyph_atlas_get(&raw mut state.atlas, unsafe(&*font_ptr), sg.hash, sg.glyph_id, px_size, 0u8)
                if(e is Result.Ok) {
                    var Ok(en) = e else return 0u32
                    var u0 = (en.x as float) / (state.atlas.page_size as float)
                    var v0 = (en.y as float) / (state.atlas.page_size as float)
                    var u1 = ((en.x + en.width) as float) / (state.atlas.page_size as float)
                    var v1 = ((en.y + en.height) as float) / (state.atlas.page_size as float)
                    var q = GlyphQuad { entry : en, x : pen_x + en.bearing_x, y : origin.y + line.baseline + en.bearing_y,
                        color : color, opacity : opacity, u0 : u0, v0 : v0, u1 : u1, v1 : v1, outcome : sg.kind,
                        span : 0u32, link : "", decoration : 0u8 }
                    state.list.glyphs.push(q)
                }
            }
            pen_x = pen_x + (sg.advance_q as float) / 64.0f
            if(justify_extra > 0.0f && (sg.flags & 2u32) != 0u32) { pen_x = pen_x + justify_extra }
            gi = gi + 1u32
        }
        line_i = line_i + 1u
    }
    var count = state.list.glyphs.size() as u32 - glyph_start
    var dev_clip = clip
    if(has_clip) { dev_clip = display_transform_rect(tr, clip) }
    var cmd = display_empty_command(DisplayCommandKind.Text)
    var cmd_w = shape.metrics.width
    if(cmd_w <= 0.0f) { cmd_w = 1.0f }
    cmd.rect = Rect.new(origin.x, origin.y - px_size, cmd_w, shape.metrics.height)
    cmd.p0 = Point.new(origin.x, origin.y)
    cmd.p1 = Point.new(origin.x + shape.metrics.width, origin.y + shape.metrics.height)
    cmd.baseline = origin.y
    cmd.text = text; cmd.text_style = style; cmd.color = color; cmd.opacity = opacity
    var ctr=Transform2D.identity();if(rotated){ctr=tr};cmd.transform=ctr; cmd.text_transformed = rotated
    cmd.clip = dev_clip; cmd.has_clip = has_clip
    cmd.glyph_start = glyph_start; cmd.glyph_count = count
    display_emit(&raw mut state.list, cmd)
    shape.close()
    return count
}

func display_build_rich_run(state : &mut DisplayState, textctx : &TextContext, b : &ViewBuilder,
                             theme : &Theme, n : *mut LayoutNode, rs : &PaintProps,
                             tr : Transform2D, clip : Rect, has_clip : bool, opacity : float) : u32 {
    unsafe {
    var meta_start:u32=0u32; var meta_count:u32=0u32
    if((n.id.index() as size_t) < b.node_count_value + 1u32) {
        var vn=b.node_base + (n.id.index()-1u32)
        if(vn.meta_index != VIEW_NONE && (vn.meta_index as size_t)<b.metas.size()) {
            var m=b.metas.get_ptr(vn.meta_index as size_t); meta_start=m.span_start; meta_count=m.span_count
        }
    }
    var spans=vector<TextSpan>()
    var starts=vector<u32>()
    var joined=string()
    var i:size_t=0u
    while(i<meta_count as size_t && (meta_start as size_t)+i<b.spans.size()) {
        var sp=b.spans.get_ptr((meta_start as size_t)+i)[0]
        starts.push(joined.size() as u32); spans.push(sp); joined.append_view(&sp.text); i=i+1u
    }
    starts.push(joined.size() as u32)
    var size=rs.text.size; if(size<=0.0f||size!=size){size=14.0f}
    var scale=display_text_scale(tr)
    var rotated=absf32(tr.m[1])>0.0001f || absf32(tr.m[2])>0.0001f
    var px_size=size*scale
    var origin=tr.transform_point(Point.new(n.rect.x,n.baseline))
    if(rotated){scale=1.0f;px_size=size;origin=Point.new(n.rect.x,n.baseline)}
    var styled=rs.text; styled.size=px_size
    var constraints=TextConstraints { max_width:0.0f, max_lines:rs.max_lines, wrap:rs.wrap, overflow:rs.text_overflow, tab_size:styled.tab_size, direction:rs.direction }
    if(rs.wrap != WrapMode.NoWrap && n.rect.w>0.0f){constraints.max_width=n.rect.w*scale}else{constraints.max_width=0.0f}
    var sr=shaper_shape(textctx,joined.to_view(),styled,constraints,0u32)
    var shape:TextShapeResult
    if(sr is Result.Ok){var Ok(sv)=sr else return 0u32; shape=sv}
    else { shape=text_shape_rich(textctx,spans.as_span(),styled,constraints) }
    var mm:size_t=0u
    while(mm<shape.glyphs.size()) {
        var g=shape.glyphs.get_ptr(mm)
        var si:size_t=0u
        while(si+1u<starts.size() && g.cluster>=starts.get_ptr(si+1u)[0]){si=si+1u}
        g.span=si as u32
        mm=mm+1u
    }
    var glyph_start=state.list.glyphs.size() as u32
    var li:size_t=0u
    while(li<shape.lines.size()) {
        var line=shape.lines.get_ptr(li)[0]
        var xoff=0.0f
        if(rs.text_align==TextAlign.Center){xoff=(shape.metrics.width-line.width)*0.5f}
        else if(rs.text_align==TextAlign.End){xoff=shape.metrics.width-line.width}
        var pen_x=origin.x+xoff
        var gi=line.start; var ge=line.start+line.count
        while(gi<ge && gi<(shape.glyphs.size() as u32)) {
            var sg=shape.glyphs.get_ptr(gi as size_t)[0]
            var fp=text_font_set_face_font(textctx.font_set,sg.face)
            if(fp==null && textctx.has_font){fp=unsafe(&raw mut textctx.font_value)}
            var col=rs.foreground; var link:string_view=""; var decor:u8=0u8
            if(sg.span<spans.size()){
                var sp=spans.get_ptr(sg.span as size_t)[0]
                col=theme.color(sp.color); decor=sp.decoration
                if(sp.link is Option.Some){switch(sp.link){Some(l)=>{link=l}None()=>{}}}
            }
            if(fp!=null){
                var er=glyph_atlas_get(&raw mut state.atlas,unsafe(&*fp),sg.hash,sg.glyph_id,px_size,0u8)
                if(er is Result.Ok){var Ok(en)=er else return 0u32
                    var u0=(en.x as float)/(state.atlas.page_size as float); var v0=(en.y as float)/(state.atlas.page_size as float)
                    var u1=((en.x+en.width) as float)/(state.atlas.page_size as float); var v1=((en.y+en.height) as float)/(state.atlas.page_size as float)
                    state.list.glyphs.push(GlyphQuad{entry:en,x:pen_x+en.bearing_x,y:origin.y+line.baseline+en.bearing_y,color:col,opacity:opacity,u0:u0,v0:v0,u1:u1,v1:v1,outcome:sg.kind,span:sg.span,link:link,decoration:decor})
                }
            }
            pen_x=pen_x+(sg.advance_q as float)/64.0f; gi=gi+1u32
        }
        li=li+1u
    }
    var count=state.list.glyphs.size() as u32-glyph_start
    var dev_clip=clip; if(has_clip){dev_clip=display_transform_rect(tr,clip)}
    var cmd=display_empty_command(DisplayCommandKind.Text)
    cmd.rect=Rect.new(origin.x,origin.y-px_size,shape.metrics.width,shape.metrics.height)
    cmd.p0=Point.new(origin.x,origin.y); cmd.p1=Point.new(origin.x+shape.metrics.width,origin.y+shape.metrics.height)
    cmd.baseline=origin.y; cmd.text=joined.to_view(); cmd.text_style=rs.text; cmd.color=rs.foreground; cmd.opacity=opacity
    var ctr2=Transform2D.identity();if(rotated){ctr2=tr};cmd.transform=ctr2; cmd.text_transformed=rotated; cmd.clip=dev_clip; cmd.has_clip=has_clip; cmd.glyph_start=glyph_start; cmd.glyph_count=count
    display_emit(&raw mut state.list,cmd)
    shape.close()
    return count
    }
}

func display_option_key(o : Option<Key>, fallback : Key) : Key {
    if(o is Option.Some) { var Some(v)=o else return fallback; return v }
    return fallback
}

func display_build_node(state : &mut DisplayState, b : &ViewBuilder, layout : &LayoutState,
                        theme : &Theme, textctx : &TextContext, index : u32,
                        parent_transform : Transform2D, parent_clip : Rect,
                        has_parent_clip : bool, overlay_root : bool) {
    if(index == 0u32 || index as size_t >= layout.result.nodes.size()) { return }
    var n = layout.result.nodes.get_ptr(index as size_t)
    unsafe {
        if(!n.id.is_valid()) { return }
        var tr = parent_transform
        var has_node_transform = false
        var anim_count = 0u8
        var anim_node : *mut ui_internal::NodeMeta = null
        if((n.id.index() as size_t) < b.node_count_value + 1u32) {
            var vn = b.node_base + (n.id.index() - 1u32)
            if(vn.meta_index != VIEW_NONE && (vn.meta_index as size_t) < b.metas.size()) {
                var m = b.metas.get_ptr(vn.meta_index as size_t)
                if(m.has_transform) { tr = parent_transform.multiply(m.transform); has_node_transform = true }
                anim_node = m
                anim_count = m.anim_count
            }
        }
        var rs = display_resolve(state, n.style_id, theme)
        var opacity = display_clamp_opacity(rs.opacity)
        if(anim_node != null && (anim_node.has_style_anim || anim_node.has_state_anim)) {
            var target_id=n.style_id
            var ss=anim_node.style_anim_spec
            if(anim_node.has_style_anim){target_id=anim_node.style_anim_target;ss=anim_node.style_anim_spec}
            else {
                var active_id=0u32
                var disabled=anim_node.disabled
                if(anim_node.has_semantics){disabled=disabled||anim_node.semantics.states.disabled}
                if(disabled){active_id=anim_node.state_anim_disabled}
                else if(state.pressed_key.is_some()){var pk=display_option_key(state.pressed_key,zeroed<Key>());if(pk.equals_key(n.key)){active_id=anim_node.state_anim_pressed}}
                if(active_id==0u32 && state.focus_key.is_some()){var fk=display_option_key(state.focus_key,zeroed<Key>());if(fk.equals_key(n.key)){active_id=anim_node.state_anim_focus}}
                if(active_id==0u32 && state.hover_key.is_some()){var hk=display_option_key(state.hover_key,zeroed<Key>());if(hk.equals_key(n.key)){active_id=anim_node.state_anim_hover}}
                if(active_id!=0u32){target_id=active_id};ss=anim_node.state_anim_spec
            }
            var ts=style_resolve((Style{id:n.style_id}).merge(Style{id:target_id}),theme)
            rs.background=Color.from_u32(state.anim.sample_color_packed(n.key,AnimProperty.Background,ts.background.to_u32(),ss,rs.background.to_u32()))
            rs.foreground=Color.from_u32(state.anim.sample_color_packed(n.key,AnimProperty.Foreground,ts.foreground.to_u32(),ss,rs.foreground.to_u32()))
            rs.border_color=Color.from_u32(state.anim.sample_color_packed(n.key,AnimProperty.Border,ts.border_color.to_u32(),ss,rs.border_color.to_u32()))
            rs.radius=state.anim.sample(n.key,AnimProperty.Radius,ts.radius,ss,rs.radius)
        }
        if(anim_node != null) {
            var i:size_t=0u
            while(i<anim_count as size_t) {
                var prop=anim_node.anim_props[i];var target=anim_node.anim_tos[i];var spec=anim_node.anim_specs[i]
                var base=0.0f
                if(prop==AnimProperty.Scale){base=1.0f}
                else if(prop==AnimProperty.Opacity){base=rs.opacity}
                var av=state.anim.sample(n.key,prop,target,spec,base)
                if(prop==AnimProperty.TranslateX){tr=tr.multiply(Transform2D.translate(av,0.0f));has_node_transform=true}
                else if(prop==AnimProperty.TranslateY){tr=tr.multiply(Transform2D.translate(0.0f,av));has_node_transform=true}
                else if(prop==AnimProperty.Scale){tr=tr.multiply(Transform2D.scale(av,av));has_node_transform=true}
                else if(prop==AnimProperty.Rotate){tr=tr.multiply(Transform2D.rotate(av));has_node_transform=true}
                else if(prop==AnimProperty.Opacity){opacity=display_clamp_opacity(av)}
                else if(prop==AnimProperty.Width || prop==AnimProperty.Height || prop==AnimProperty.Basis || prop==AnimProperty.InsetTop || prop==AnimProperty.InsetRight || prop==AnimProperty.InsetBottom || prop==AnimProperty.InsetLeft){var _=state.anim.sample(n.key,prop,target,spec,0.0f)}
                i=i+1u
            }
        }
        var clip = parent_clip
        var has_clip = has_parent_clip
        if(n.has_clip) {
            var c = n.clip
            if(has_clip) { c = display_rect_intersect(c, parent_clip, true) }
            clip = c; has_clip = true
        }
        if(n.spec.overflow == Overflow.Clip) {
            var c = n.rect
            if(has_clip) { c = display_rect_intersect(c, clip, true) }
            clip = c; has_clip = true
        }
        var visible = n.rect.is_finite() && n.rect.w > 0.0f && n.rect.h > 0.0f
        if(has_clip && !overlay_root) {
            var trr = display_transform_rect(tr, n.rect)
            if(!trr.contains(Point { x : clip.x, y : clip.y }) &&
               !trr.contains(Point { x : clip.x2(), y : clip.y2() }) &&
               !clip.contains(Point { x : trr.x, y : trr.y }) &&
               !clip.contains(Point { x : trr.x2(), y : trr.y2() })) { visible = false }
        }
        if(!visible) {
            // Overlay nodes still get a chance to escape a clipped ancestor.
            if(!n.is_overlay) { return }
        }
        var meta_focusable = false
        var meta_interactive = false
        var meta_disabled = false
        var meta_tab_index = 0i32
        var meta_has_command = false
        if((n.id.index() as size_t) < b.node_count_value + 1u32) {
            var vn0 = b.node_base + (n.id.index() - 1u32)
            if(vn0.meta_index != VIEW_NONE && (vn0.meta_index as size_t) < b.metas.size()) {
                var m0 = b.metas.get_ptr(vn0.meta_index as size_t)
                meta_focusable = m0.focusable
                meta_has_command = m0.has_command
                meta_tab_index = m0.tab_index
                meta_disabled = m0.disabled
                if(m0.has_semantics) { meta_disabled = meta_disabled || m0.semantics.states.disabled }
            }
        }
        meta_interactive = meta_focusable || meta_has_command
        if(meta_disabled) { opacity = display_clamp_opacity(opacity * theme.disabled_opacity()) }
        if(meta_focusable || meta_has_command || n.kind == ViewKind.Scroll) {
            var dev_rect = display_transform_rect(tr, n.rect)
            var dev_clip = Rect.zero()
            if(has_clip) { dev_clip = display_transform_rect(tr, clip) }
            state.hits.push(HitRecord {
                node : n.id, key : n.key, rect : n.rect, device_rect : dev_rect,
                transform : tr, clip : clip, device_clip : dev_clip, has_clip : has_clip,
                z : n.z_index, order : state.hits.size() as u32, tab_index : meta_tab_index,
                focusable : meta_focusable, interactive : meta_interactive,
                disabled : meta_disabled, scrollable : n.kind == ViewKind.Scroll,
                parent : n.parent
            })
        }
        if(has_node_transform) {
            var cptr = display_empty_command(DisplayCommandKind.TransformPush)
            cptr.transform = tr; cptr.opacity = opacity; cptr.clip = clip; cptr.has_clip = has_clip
            display_emit(&raw mut state.list, cptr)
        }
        if(has_clip) {
            var cp = display_empty_command(DisplayCommandKind.ClipPush)
            cp.clip = clip; cp.has_clip = true; cp.transform = tr
            display_emit(&raw mut state.list, cp)
        }
        if(opacity < 1.0f) {
            var lp = display_empty_command(DisplayCommandKind.LayerPush)
            lp.opacity = opacity; lp.rect = n.rect; lp.transform = tr
            display_emit(&raw mut state.list, lp)
        }
        if(n.is_overlay) {
            var op = display_empty_command(DisplayCommandKind.LayerPush)
            op.layer = n.overlay_layer as u8; op.z = n.z_index; op.rect = n.rect; op.transform = tr
            display_emit(&raw mut state.list, op)
        }
        // Node paint primitives.
        if(rs.shadow.blur > 0.0f || rs.shadow.spread > 0.0f || rs.shadow.color.a > 0u8) {
            var sc = display_empty_command(DisplayCommandKind.Shadow)
            sc.rect = n.rect; sc.radius = rs.radius; sc.color = rs.shadow.color
            sc.transform = tr; sc.clip = clip; sc.has_clip = has_clip
            sc.p0 = Point { x : rs.shadow.x, y : rs.shadow.y }
            sc.p1 = Point { x : rs.shadow.blur, y : rs.shadow.spread }
            display_emit(&raw mut state.list, sc)
        }
        if(rs.background.a > 0u8) {
            var bk = DisplayCommandKind.Rect
            if(rs.radius > 0.0f) { bk = DisplayCommandKind.RoundedRect }
            var bc = display_empty_command(bk)
            bc.rect = n.rect; bc.radius = rs.radius; bc.color = rs.background
            bc.transform = tr; bc.clip = clip; bc.has_clip = has_clip
            display_emit(&raw mut state.list, bc)
        }
        if(rs.border_width > 0.0f && rs.border_color.a > 0u8) {
            var bo = display_empty_command(DisplayCommandKind.Border)
            bo.rect = n.rect; bo.radius = rs.radius; bo.width = rs.border_width
            bo.color = rs.border_color; bo.transform = tr; bo.clip = clip; bo.has_clip = has_clip
            display_emit(&raw mut state.list, bo)
        }
        if(n.kind == ViewKind.RichText) {
            var _rglyphs = display_build_rich_run(state, textctx, b, theme, n, &rs, tr, clip, has_clip, opacity)
        } else if(layout_is_text(n.kind)) {
            var _glyphs = display_build_text_run(state, textctx, n.text, rs.text, n.rect,
                n.baseline, rs.foreground, tr, clip, has_clip, opacity,
                rs.wrap, rs.max_lines, rs.text_overflow, rs.text_align, rs.direction)
        } else if(n.kind == ViewKind.Image || n.kind == ViewKind.Icon) {
            var ik = DisplayCommandKind.Image
            if(n.kind == ViewKind.Icon) { ik = DisplayCommandKind.Icon }
            var ic = display_empty_command(ik)
            ic.rect = n.rect; ic.transform = tr; ic.clip = clip; ic.has_clip = has_clip
            if(n.kind == ViewKind.Icon) { ic.color = rs.foreground }
            if((n.id.index() as size_t) < b.node_count_value + 1u32) {
                var vn = b.node_base + (n.id.index() - 1u32)
                if(vn.meta_index != VIEW_NONE && (vn.meta_index as size_t) < b.metas.size()) {
                    var m = b.metas.get_ptr(vn.meta_index as size_t)
                    ic.icon = m.icon
                    if(n.kind == ViewKind.Image) {
                        switch(m.image) { Handle(h) => { ic.image=h } Path(_) => {} Bytes(_) => {} Placeholder() => {} }
                        ic.image_fit=m.image_fit; ic.image_filter=m.image_filter; ic.nine_slice=m.nine_slice
                    }
                }
            }
            if(n.kind == ViewKind.Icon && ic.icon.index()!=0u32) {
                var ip=icon_path_for(ic.icon)
                var idx=state.list.paths.size() as u32; state.list.paths.push(ip)
                ic.path_index=idx; ic.width=2.0f
            }
            display_emit(&raw mut state.list, ic)
        }
        // Normal children first.
        var cur = n.first_child
        while(cur != 0u32) {
            var cp = layout.result.nodes.get_ptr(cur as size_t)
            if(cp.kind != ViewKind.Overlay) { display_build_node(state, b, layout, theme, textctx, cur, tr, clip, has_clip, overlay_root) }
            cur = cp.next_sibling
        }
        // Overlay children after normal flow, by layer bucket then tree order.
        var layer = 0u32
        while(layer < 5u32) {
            cur = n.first_child
            while(cur != 0u32) {
                var cp = layout.result.nodes.get_ptr(cur as size_t)
                if(cp.kind == ViewKind.Overlay && (cp.overlay_layer as u32) == layer) {
                    display_build_node(state, b, layout, theme, textctx, cur, tr, Rect.zero(), false, true)
                }
                cur = cp.next_sibling
            }
            layer = layer + 1u32
        }
        var has_ring_state = state.focus_key.is_some() || state.hover_key.is_some()
        if(has_ring_state) {
        var is_focus = false
        switch(state.focus_key) {
            Some(fk) => { is_focus = fk.equals_key(n.key) }
            None() => { }
        }
        var is_hover = false
        switch(state.hover_key) {
            Some(hk) => { is_hover = hk.equals_key(n.key) }
            None() => { }
        }
        if((is_focus || is_hover) && n.rect.w > 0.0f && n.rect.h > 0.0f) {
            var fo = ui_internal::focus_offset(state.theme_mode) as float
            var fr = Rect.from_ltrb(n.rect.x - fo, n.rect.y - fo,
                n.rect.x2() + fo, n.rect.y2() + fo)
            var token = ColorToken.BorderStrong
            var fw = 1.0f
            if(is_focus) { token = ColorToken.FocusRing; fw = ui_internal::focus_width(state.theme_mode) as float }
            var frc = theme.color(token)
            var fcmd = display_empty_command(DisplayCommandKind.Border)
            fcmd.rect = fr; fcmd.radius = rs.radius; fcmd.width = fw
            fcmd.color = frc; fcmd.transform = tr; fcmd.clip = clip; fcmd.has_clip = has_clip
            display_emit(&raw mut state.list, fcmd)
        }
        }
        if(n.is_overlay) {
            var op = display_empty_command(DisplayCommandKind.LayerPop)
            op.layer = n.overlay_layer as u8; op.z = n.z_index
            display_emit(&raw mut state.list, op)
        }
        if(opacity < 1.0f) {
            display_emit(&raw mut state.list, display_empty_command(DisplayCommandKind.LayerPop))
        }
        if(has_clip) {
            display_emit(&raw mut state.list, display_empty_command(DisplayCommandKind.ClipPop))
        }
        if(has_node_transform) {
            display_emit(&raw mut state.list, display_empty_command(DisplayCommandKind.TransformPop))
        }
    }
}

public func display_glyph_count(st : &DisplayState) : u32 { return st.list.glyphs.size() as u32 }

public func animation_prepare_layout(st : &mut AnimationState, b : &mut ViewBuilder, layout : &LayoutState, theme : &Theme) {
    unsafe {
    st.begin_frame(st.now_ms, st.reduced_motion)
    var i:u32=0u32
    while(i<b.node_count_value) {
        var vn=b.node_base+(i as size_t)
        if(vn.meta_index != VIEW_NONE && (vn.meta_index as size_t)<b.metas.size()) {
            var m=b.metas.get_ptr(vn.meta_index as size_t)
            if(m.anim_count>0u8) {
                var j:size_t=0u
                while(j<m.anim_count as size_t) {
                    var prop=m.anim_props[j];var target=m.anim_tos[j];var spec=m.anim_specs[j]
                    if(prop==AnimProperty.Width || prop==AnimProperty.Height || prop==AnimProperty.Basis || prop==AnimProperty.InsetTop || prop==AnimProperty.InsetRight || prop==AnimProperty.InsetBottom || prop==AnimProperty.InsetLeft) {
                        var base=0.0f
                        var ni=vn.id.index() as size_t
                        if(layout.valid && ni<layout.result.nodes.size()) { var ln=layout.result.nodes.get_ptr(ni)
                            if(prop==AnimProperty.Width){base=ln.rect.w}else if(prop==AnimProperty.Height){base=ln.rect.h}else if(prop==AnimProperty.Basis){switch(ln.spec.basis){Px(v)=>{base=v} Percent(v)=>{base=v} default=>{}}}
                            else if(prop==AnimProperty.InsetTop){base=ln.spec.inset.top}else if(prop==AnimProperty.InsetRight){base=ln.spec.inset.right}else if(prop==AnimProperty.InsetBottom){base=ln.spec.inset.bottom}else{base=ln.spec.inset.left}
                        } else { var sr=style_resolve(Style{id:vn.style_index},theme)
                            if(prop==AnimProperty.Width){switch(sr.width){Px(wv)=>{base=wv} default=>{}}}else if(prop==AnimProperty.Height){switch(sr.height){Px(hv)=>{base=hv} default=>{}}}
                            else if(prop==AnimProperty.Basis){switch(sr.basis){Px(bv)=>{base=bv} Percent(bv)=>{base=bv} default=>{}}}
                            else if(prop==AnimProperty.InsetTop){base=sr.inset.top}else if(prop==AnimProperty.InsetRight){base=sr.inset.right}else if(prop==AnimProperty.InsetBottom){base=sr.inset.bottom}else{base=sr.inset.left}
                        }
                        var av=st.sample(vn.key,prop,target,spec,base)
                        if(prop==AnimProperty.Width){m.anim_layout_width=av;m.has_anim_layout_width=true}
                        else if(prop==AnimProperty.Height){m.anim_layout_height=av;m.has_anim_layout_height=true}
                        else if(prop==AnimProperty.Basis){m.anim_layout_basis=av;m.has_anim_layout_basis=true}
                        else if(prop==AnimProperty.InsetTop){m.anim_layout_inset_top=av;m.has_anim_layout_inset_top=true}
                        else if(prop==AnimProperty.InsetRight){m.anim_layout_inset_right=av;m.has_anim_layout_inset_right=true}
                        else if(prop==AnimProperty.InsetBottom){m.anim_layout_inset_bottom=av;m.has_anim_layout_inset_bottom=true}
                        else {m.anim_layout_inset_left=av;m.has_anim_layout_inset_left=true}
                        b.layout_epoch=b.layout_epoch+1u64
                    }
                    j=j+1u
                }
            }
        }
        i=i+1u
    }
    }
}

public func display_build(st : &mut DisplayState, b : &ViewBuilder, layout : &LayoutState,
                          theme : &Theme, textctx : &TextContext, viewport : Size) : u32 {
    st.anim.begin_frame(st.anim_now, st.anim_reduced)
    st.list.commands.clear()
    st.list.clear_paths()
    st.list.clear_gradients()
    st.list.glyphs.clear()
    st.list.text_arena.reset()
    st.hits.clear()
    st.list.viewport = viewport
    display_build_node(st, b, layout, theme, textctx, layout.result.root_index,
        Transform2D.identity(), Rect.new(0.0f,0.0f,viewport.width,viewport.height), true, false)
    st.anim.prune()
    return st.list.commands.size() as u32
}

// ── Painter: records into a DisplayList; never rasterizes ──────────────────
func display_emit_color(list : *mut DisplayList, kind : DisplayCommandKind, r : Rect,
                        color : Color, radius : float, width : float,
                        tr : Transform2D, clip : Rect, has_clip : bool, opacity : float,
                        p0 : Point, p1 : Point) {
    var c = display_empty_command(kind)
    c.rect = r; c.color = color; c.radius = radius; c.width = width
    c.transform = tr; c.clip = clip; c.has_clip = has_clip; c.opacity = opacity
    c.p0 = p0; c.p1 = p1
    display_emit(list, c)
}

} // namespace ui_internal

public struct Painter {
    internal var list : *mut ui_internal::DisplayList
    internal var theme_ptr : *Theme
    internal var size_value : Size
    internal var transform : Transform2D
    internal var clip : Rect
    internal var has_clip : bool
    internal var opacity : float
    internal var clip_stack : [16]Rect
    internal var transform_stack : [16]Transform2D
    internal var opacity_stack : [16]float
    internal var clip_count : u32
    internal var transform_count : u32
    internal var opacity_count : u32

    public func size(&self) : Size { return self.size_value }
    public func theme(&self) : &Theme { unsafe { return &*self.theme_ptr } }
    public func color(&self, t : ColorToken) : Color { unsafe { return self.theme_ptr.color(t) } }

    public func push_clip(&mut self, r : Rect, radius : float) : ClipGuard {
        if(self.clip_count >= 16u32) { return ClipGuard { owner : null, active : false } }
        self.clip_stack[self.clip_count as size_t] = self.clip
        self.clip_count = self.clip_count + 1u32
        if(self.has_clip) { r = ui_internal::display_rect_intersect(r, self.clip, true) }
        self.clip = r; self.has_clip = true
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.ClipPush)
        c.rect = r; c.radius = radius; c.clip = r; c.has_clip = true; c.transform = self.transform; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
        return ClipGuard { owner : unsafe(&raw mut self), active : true }
    }
    public func push_opacity(&mut self, o : float) : LayerGuard {
        if(self.opacity_count >= 16u32) { return LayerGuard { owner : null, active : false } }
        self.opacity_stack[self.opacity_count as size_t] = self.opacity
        self.opacity_count = self.opacity_count + 1u32
        var group_alpha = ui_internal::display_clamp_opacity(o)
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.LayerPush)
        // Layer opacity is applied once when the offscreen group is composited.
        c.opacity = group_alpha; c.rect = Rect.new(0.0f,0.0f,self.size_value.width,self.size_value.height); c.transform = self.transform; c.clip = self.clip; c.has_clip = self.has_clip
        ui_internal::display_emit(self.list, c)
        self.opacity = 1.0f
        return LayerGuard { owner : unsafe(&raw mut self), active : true }
    }
    public func push_transform(&mut self, t : Transform2D) : TransformGuard {
        if(self.transform_count >= 16u32) { return TransformGuard { owner : null, active : false } }
        self.transform_stack[self.transform_count as size_t] = self.transform
        self.transform_count = self.transform_count + 1u32
        self.transform = self.transform.multiply(t)
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.TransformPush)
        c.transform = self.transform; c.clip = self.clip; c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
        return TransformGuard { owner : unsafe(&raw mut self), active : true }
    }
    public func rect(&mut self, r : Rect, color : Color) {
        ui_internal::display_emit_color(self.list, ui_internal::DisplayCommandKind.Rect, r, color, 0.0f, 0.0f, self.transform, self.clip, self.has_clip, self.opacity, Point.zero(), Point.zero())
    }
    public func rounded_rect(&mut self, r : Rect, radius : float, color : Color) {
        ui_internal::display_emit_color(self.list, ui_internal::DisplayCommandKind.RoundedRect, r, color, radius, 0.0f, self.transform, self.clip, self.has_clip, self.opacity, Point.zero(), Point.zero())
    }
    public func border(&mut self, r : Rect, radius : float, width : float, color : Color) {
        ui_internal::display_emit_color(self.list, ui_internal::DisplayCommandKind.Border, r, color, radius, width, self.transform, self.clip, self.has_clip, self.opacity, Point.zero(), Point.zero())
    }
    public func line(&mut self, a : Point, b : Point, width : float, color : Color) {
        ui_internal::display_emit_color(self.list, ui_internal::DisplayCommandKind.Line, Rect.zero(), color, 0.0f, width, self.transform, self.clip, self.has_clip, self.opacity, a, b)
    }
    public func path(&mut self, path : &Path, color : Color) {
        var idx : u32 = 0u32
        unsafe { idx = self.list.paths.size() as u32 }
        var p = Path { commands : vector<PathCommand>(), fill_rule : path.fill_rule }
        var pi : size_t = 0u
        while(pi < path.commands.size()) { p.commands.push(unsafe(path.commands.get_ptr(pi)[0])); pi = pi + 1u }
        unsafe { self.list.paths.push(p) }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Path)
        c.color = color; c.path_index = idx; c.transform = self.transform; c.clip = self.clip; c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }
    public func path_stroke(&mut self, path : &Path, width : float, color : Color) {
        self.path_stroke_style(path, width, StrokeCap.Butt, StrokeJoin.Miter, color)
    }
    public func path_stroke_style(&mut self, path : &Path, width : float, cap : StrokeCap, join : StrokeJoin, color : Color) {
        var idx : u32 = 0u32
        unsafe { idx = self.list.paths.size() as u32 }
        var p = Path { commands : vector<PathCommand>(), fill_rule : path.fill_rule }
        var pi : size_t = 0u
        while(pi < path.commands.size()) { p.commands.push(unsafe(path.commands.get_ptr(pi)[0])); pi = pi + 1u }
        unsafe { self.list.paths.push(p) }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Path)
        c.color=color; c.width=width; c.path_index=idx; c.transform=self.transform; c.clip=self.clip; c.has_clip=self.has_clip; c.opacity=self.opacity
        c.stroke_cap=cap as u8; c.stroke_join=join as u8
        ui_internal::display_emit(self.list,c)
    }

    public func gradient_rounded_rect(&mut self, r : Rect, radius : float, g : Gradient) {
        var idx : u32 = 0u32
        unsafe { idx = self.list.gradients.size() as u32; self.list.gradients.push(g) }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Gradient)
        c.rect = r; c.radius = radius; c.gradient_index = idx
        c.transform = self.transform; c.clip = self.clip; c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }
    public func gradient_path(&mut self, path : &Path, g : Gradient) {
        var idx : u32 = 0u32
        unsafe { idx = self.list.gradients.size() as u32; self.list.gradients.push(g) }
        var pidx : u32 = 0u32
        unsafe { pidx = self.list.paths.size() as u32 }
        var p = Path { commands : vector<PathCommand>(), fill_rule : path.fill_rule }
        var pi : size_t = 0u
        while(pi < path.commands.size()) { p.commands.push(unsafe(path.commands.get_ptr(pi)[0])); pi = pi + 1u }
        unsafe { self.list.paths.push(p) }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Gradient)
        c.path_index = pidx; c.gradient_index = idx; c.has_path_gradient = true
        c.transform = self.transform; c.clip = self.clip; c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }

    public func gradient_rect(&mut self, r : Rect, g : Gradient) {
        var idx : u32 = 0u32
        unsafe { idx = self.list.gradients.size() as u32; self.list.gradients.push(g) }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Gradient)
        c.rect = r; c.gradient_index = idx; c.transform = self.transform; c.clip = self.clip; c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }
    public func shadow(&mut self, r : Rect, radius : float, s : Shadow) {
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Shadow)
        c.rect = r; c.radius = radius; c.color = s.color; c.p0 = Point { x : s.x, y : s.y }; c.p1 = Point { x : s.blur, y : s.spread }
        c.transform = self.transform; c.clip = self.clip; c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }
    public func image(&mut self, img : ImageHandle, r : Rect, fit : ImageFit) {
        self.image_ex(img,r,fit,ImageFilter.Nearest,NineSlice.none())
    }
    public func image_ex(&mut self, img : ImageHandle, r : Rect, fit : ImageFit, filter : ImageFilter, ns : NineSlice) {
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Image)
        c.rect = r; c.image = img; c.image_fit = fit; c.image_filter = filter; c.nine_slice = ns
        c.transform = self.transform; c.clip = self.clip; c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }
    public func text(&mut self, text : string_view, pos : Point, style : TextStyle, color : Color) {
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Text)
        c.p0 = pos; c.text = text; c.text_style = style; c.color = color
        c.transform = self.transform; c.clip = self.clip; c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }

    internal func pop_clip(&mut self) {
        if(self.clip_count == 0u32) { return }
        self.clip_count = self.clip_count - 1u32
        self.clip = self.clip_stack[self.clip_count as size_t]
        if(self.clip_count == 0u32) { self.has_clip = false }
        ui_internal::display_emit(self.list, ui_internal::display_empty_command(ui_internal::DisplayCommandKind.ClipPop))
    }
    internal func pop_opacity(&mut self) {
        if(self.opacity_count == 0u32) { return }
        self.opacity_count = self.opacity_count - 1u32
        self.opacity = self.opacity_stack[self.opacity_count as size_t]
        ui_internal::display_emit(self.list, ui_internal::display_empty_command(ui_internal::DisplayCommandKind.LayerPop))
    }
    internal func pop_transform(&mut self) {
        if(self.transform_count == 0u32) { return }
        self.transform_count = self.transform_count - 1u32
        self.transform = self.transform_stack[self.transform_count as size_t]
        ui_internal::display_emit(self.list, ui_internal::display_empty_command(ui_internal::DisplayCommandKind.TransformPop))
    }
}

public struct ClipGuard {
    internal var owner : *mut Painter
    internal var active : bool
    @delete func delete(&mut self) { if(self.active && self.owner != null) { unsafe((*self.owner).pop_clip()) } }
}
public struct LayerGuard {
    internal var owner : *mut Painter
    internal var active : bool
    @delete func delete(&mut self) { if(self.active && self.owner != null) { unsafe((*self.owner).pop_opacity()) } }
}
public struct TransformGuard {
    internal var owner : *mut Painter
    internal var active : bool
    @delete func delete(&mut self) { if(self.active && self.owner != null) { unsafe((*self.owner).pop_transform()) } }
}

public namespace ui_internal {
public func new_painter(list : *mut DisplayList, theme : *Theme, size : Size) : Painter {
    return Painter { list : list, theme_ptr : theme, size_value : size,
        transform : Transform2D.identity(), clip : Rect.new(0.0f,0.0f,size.width,size.height),
        has_clip : true, opacity : 1.0f, clip_stack : zeroed<[16]Rect>(),
        transform_stack : zeroed<[16]Transform2D>(), opacity_stack : zeroed<[16]float>(),
        clip_count : 0u32, transform_count : 0u32, opacity_count : 0u32 }
}
public func display_command_count(st : &DisplayState) : u32 { return st.list.commands.size() as u32 }
public func display_kind(st : &DisplayState, i : u32) : DisplayCommandKind {
    if(i as size_t >= st.list.commands.size()) { return DisplayCommandKind.Rect }
    return unsafe(st.list.commands.get_ptr(i as size_t)[0].kind)
}
public func display_rect(st : &DisplayState, i : u32) : Rect {
    if(i as size_t >= st.list.commands.size()) { return Rect.zero() }
    return unsafe(st.list.commands.get_ptr(i as size_t)[0].rect)
}
public func display_text(st : &DisplayState, i : u32) : Option<string_view> {
    if(i as size_t >= st.list.commands.size()) { return Option.None<string_view>() }
    return Option.Some<string_view>(unsafe(st.list.commands.get_ptr(i as size_t)[0].text))
}
public func display_transform(st : &DisplayState, i : u32) : Transform2D {
    if(i as size_t >= st.list.commands.size()) { return Transform2D.identity() }
    return unsafe(st.list.commands.get_ptr(i as size_t)[0].transform)
}
public func display_clip(st : &DisplayState, i : u32) : Option<Rect> {
    if(i as size_t >= st.list.commands.size()) { return Option.None<Rect>() }
    var c = st.list.commands.get_ptr(i as size_t)
    if(!unsafe(c.has_clip)) { return Option.None<Rect>() }
    return Option.Some<Rect>(unsafe(c.clip))
}
public func display_opacity(st : &DisplayState, i : u32) : float {
    if(i as size_t >= st.list.commands.size()) { return 0.0f }
    return unsafe(st.list.commands.get_ptr(i as size_t)[0].opacity)
}
public func display_color(st : &DisplayState, i : u32) : Color {
    if(i as size_t >= st.list.commands.size()) { return Color{r:0u8,g:0u8,b:0u8,a:0u8} }
    return unsafe(st.list.commands.get_ptr(i as size_t)[0].color)
}
public func display_layer(st : &DisplayState, i : u32) : u8 {
    if(i as size_t >= st.list.commands.size()) { return 0u8 }
    return unsafe(st.list.commands.get_ptr(i as size_t)[0].layer)
}
public func display_z(st : &DisplayState, i : u32) : i32 {
    if(i as size_t >= st.list.commands.size()) { return 0i32 }
    return unsafe(st.list.commands.get_ptr(i as size_t)[0].z)
}
public func display_baseline(st : &DisplayState, i : u32) : float {
    if(i as size_t >= st.list.commands.size()) { return 0.0f }
    return unsafe(st.list.commands.get_ptr(i as size_t)[0].baseline)
}
public func display_path_count(st : &DisplayState) : u32 { return st.list.paths.size() as u32 }
public func display_gradient_count(st : &DisplayState) : u32 { return st.list.gradients.size() as u32 }
} // namespace ui_internal

// Test/diagnostic builder for cache and raster benchmarks. Not part of the
// frozen app surface; it emits the same commands display_build would.
public func display_push_test_icon(st : *mut ui_internal::DisplayState, icon : IconId, rect : Rect, color : Color) {
    unsafe {
        if(st == null || icon.index() == 0u32) { return }
        var ip = icon_path_for(icon)
        var idx = st.list.paths.size() as u32
        st.list.paths.push(ip)
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Icon)
        c.rect = rect; c.icon = icon; c.path_index = idx; c.color = color
        c.width = 2.0f; c.transform = Transform2D.identity()
        c.clip = Rect.new(0.0f, 0.0f, st.list.viewport.width, st.list.viewport.height)
        c.has_clip = false
        ui_internal::display_emit(&raw mut st.list, c)
    }
}
public func display_push_test_path(st : *mut ui_internal::DisplayState, path : &Path, width : float, color : Color, tr : Transform2D) {
    unsafe {
        if(st == null) { return }
        var idx = st.list.paths.size() as u32
        var p = Path { commands : vector<PathCommand>(), fill_rule : path.fill_rule }
        var i : size_t = 0u
        while(i < path.commands.size()) { p.commands.push(path.commands.get_ptr(i)[0]); i = i + 1u }
        st.list.paths.push(p)
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Path)
        c.path_index = idx; c.width = width; c.color = color; c.transform = tr
        c.clip = Rect.new(0.0f, 0.0f, st.list.viewport.width, st.list.viewport.height); c.has_clip = false
        ui_internal::display_emit(&raw mut st.list, c)
    }
}

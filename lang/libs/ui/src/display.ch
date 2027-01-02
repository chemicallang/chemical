// P1.8 display list and Painter. Commands only; no rasterization or host.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using std::Unit;
using std::unordered_map;

@direct_init
public struct GradientStop { var offset : float; var color : Color }
public variant Gradient {
    Linear(start : Point, end : Point, stops : vector<GradientStop>)
    Radial(center : Point, radius : float, stops : vector<GradientStop>)
}
public enum StrokeCap { Butt, Round, Square }
public enum StrokeJoin { Miter, Round, Bevel }
// Default stroke width for line-art icon geometry, in the icon's 24-unit
// viewbox. Icons are authored as strokes, so open paths need a width even when
// a caller forgets to set one.
public const ICON_STROKE_WIDTH : float = 2.0f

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
struct RichPaintGroup {
    var x0 : float
    var x1 : float
    var baseline : float
    var line_top : float
    var line_height : float
    var font_size : float
    var span : u32
    var decoration : u8
    var background : Color
    var color : Color
}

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
    // P2.3c painted-run metadata. Background/decorations are also emitted as
    // display-list rects so clip/layer/transform and 1x/2x stay exact.
    var background : Color
    var baseline : float
    var line_top : float
    var line_height : float
    var font_size : float
    var pen_x : float
    var advance : float
}


public enum DisplayCommandKind {
    Rect, RoundedRect, Border, Line, Path, Gradient, Shadow, Image, Icon, Text,
    ClipPush, ClipPop, LayerPush, LayerPop, TransformPush, TransformPop, Canvas,
    BackdropBlur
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
    var border_top_width : float
    var border_right_width : float
    var border_bottom_width : float
    var border_left_width : float
    var border_top_color : Color
    var border_right_color : Color
    var border_bottom_color : Color
    var border_left_color : Color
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
    var cursor : Cursor
    var background_gradient : bool
    var gradient_from : Color
    var gradient_to : Color
    var gradient_axis : GradientAxis
    var gradient_angle : float
    var gradient_stop : float
}
func display_empty_paint() : PaintProps {
    return PaintProps {
        background : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        foreground : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        border_width : 0.0f, border_color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        border_top_width : 0.0f, border_right_width : 0.0f, border_bottom_width : 0.0f, border_left_width : 0.0f,
        border_top_color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 }, border_right_color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        border_bottom_color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 }, border_left_color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        radius : 0.0f, shadow : Shadow { x : 0.0f, y : 0.0f, blur : 0.0f, spread : 0.0f, color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 } },
        opacity : 1.0f, overflow : Overflow.Visible, z : 0i32,
        text : layout_text_style_default(), wrap : WrapMode.NoWrap, max_lines : 0u16,
        text_overflow : TextOverflow.Clip, text_align : TextAlign.Start, direction : Direction.Auto,
        cursor : Cursor.Arrow,
        background_gradient : false, gradient_from : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
        gradient_to : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 }, gradient_axis : GradientAxis.Vertical,
        gradient_angle : 0.0f, gradient_stop : 1.0f
    }
}
func display_resolve(st : &mut DisplayState, style_id : u32, theme : &Theme) : PaintProps {
    if(st.has_paint && st.last_style_id == style_id) { return st.last_paint }
    var r = style_resolve(Style { id : style_id }, theme)
    var p = PaintProps {
        background : r.background, foreground : r.foreground,
        border_width : r.border_width, border_color : r.border_color,
        border_top_width : r.border_top_width, border_right_width : r.border_right_width,
        border_bottom_width : r.border_bottom_width, border_left_width : r.border_left_width,
        border_top_color : r.border_top_color, border_right_color : r.border_right_color,
        border_bottom_color : r.border_bottom_color, border_left_color : r.border_left_color,
        radius : r.radius, shadow : r.shadow, opacity : r.opacity,
        overflow : r.overflow, z : r.z, text : r.text,
        wrap : r.wrap, max_lines : r.max_lines, text_overflow : r.text_overflow, text_align : r.text_align, direction : r.direction,
        cursor : r.cursor,
        background_gradient : r.background_gradient, gradient_from : r.gradient_from,
        gradient_to : r.gradient_to, gradient_axis : r.gradient_axis,
        gradient_angle : r.gradient_angle, gradient_stop : r.gradient_stop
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
    var cursor : Cursor
}

// One Text paint command per painted text node, kept so the edit overlay can
// clip and horizontally scroll the glyphs of the field it owns.
@direct_init
public struct TextPaintRecord {
    var key : Key
    var cmd_index : u32
    var glyph_start : u32
    var glyph_count : u32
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
    internal var text_paint : vector<TextPaintRecord>
    var atlas : GlyphAtlas
    var anim : AnimationState
    var anim_now : double
    var anim_reduced : bool
    var canvas_markers : u32
    var canvas_ranges : vector<u32>
    var canvas_marker_keys : vector<u64>
    var canvas_paint_keys : vector<u64>
    public func new(capacity : u32) : DisplayState {
        var l = DisplayList { commands : vector<DisplayCommand>(), paths : vector<Path>(),
            gradients : vector<Gradient>(), glyphs : vector<GlyphQuad>(), viewport : Size.zero(),
            text_arena : FrameArena.new(1024u * 1024u), mask_cache : MaskCache.new() }
        l.commands.reserve(capacity as size_t)
        return DisplayState { list : l, last_style_id : 0u32,
            last_paint : display_empty_paint(), has_paint : false,
            focus_key : Option.None<Key>(), hover_key : Option.None<Key>(),
            hits : vector<HitRecord>(), atlas : GlyphAtlas.new(4u32, 1024u32),
            text_paint : vector<TextPaintRecord>(),
            pressed_key : Option.None<Key>(), theme_mode : ThemeMode.Light, anim : AnimationState.new(), anim_now : 0.0, anim_reduced : false, canvas_markers : 0u32, canvas_ranges : vector<u32>(), canvas_marker_keys : vector<u64>(), canvas_paint_keys : vector<u64>() }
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
              c.kind == DisplayCommandKind.TransformPush || c.kind == DisplayCommandKind.TransformPop ||
              c.kind == DisplayCommandKind.Canvas) {
        return Option.None<Rect>()
    }
    if(r.w <= 0.0f || r.h <= 0.0f) { return Option.None<Rect>() }
    var tr = display_transform_rect(c.transform, r)
    if(c.has_clip) {
        // c.clip is stored in command space (inverse linear transform); map it
        // back to device space before intersecting. Intersecting a device-space
        // rect with the raw command-space clip cut damage off by the scale factor
        // (half-screen/quarter-screen stale pixels on HiDPI targets).
        var dev_clip = display_clip_xf(c.transform, c.clip)
        tr = display_rect_intersect(tr, dev_clip, true)
    }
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

// ── P3.9 damage tracking ───────────────────────────────────────────────────
// The tracker keeps a per-command snapshot (signature, geometry, clip) from
// the previous frame. It reports the device rectangles that actually changed,
// coalesces them, and separately tile-aligns the raster regions. A conservative
// scroll-translation check can turn a uniform translation of clipped content
// into a blit + exposed-strip repaint; anything ambiguous falls back to the
// ordinary changed-command damage path (never to a fake full-frame claim).

@direct_init
public struct DamageTrack {
    var sigs : vector<u64>
    var shapes : vector<u64>
    var rects : vector<Rect>
    var transforms : vector<Transform2D>
    var clips : vector<Rect>
    var has_clips : vector<u8>
    var bounds : vector<Rect>
    var has_bounds : vector<u8>
}

@direct_init
public struct DamageState {
    var initialized : bool
    var viewport : Size
    var theme_mode : ThemeMode
    var text_scale : float
    var prev : DamageTrack
    var present : vector<Rect>
    var raster : vector<Rect>
    var last_full : bool
    var last_scrolled : bool
    var scroll_region : Rect
    var scroll_dx : i32
    var scroll_dy : i32
    var last_change_count : u32
    var last_tiles : u32
    var tile_size : u32

    public func new() : DamageState {
        return DamageState {
            initialized : false, viewport : Size.zero(), theme_mode : ThemeMode.Light,
            text_scale : 1.0f,
            prev : DamageTrack { sigs : vector<u64>(), shapes : vector<u64>(),
                rects : vector<Rect>(), transforms : vector<Transform2D>(),
                clips : vector<Rect>(), has_clips : vector<u8>(),
                bounds : vector<Rect>(), has_bounds : vector<u8>() },
            present : vector<Rect>(), raster : vector<Rect>(),
            last_full : false, last_scrolled : false,
            scroll_region : Rect.zero(), scroll_dx : 0i32, scroll_dy : 0i32,
            last_change_count : 0u32, last_tiles : 0u32, tile_size : 64u32
        }
    }
    public func reset(&mut self) {
        self.initialized = false
        self.viewport = Size.zero()
        self.present.clear()
        self.raster.clear()
        self.prev.sigs.clear(); self.prev.shapes.clear(); self.prev.rects.clear()
        self.prev.transforms.clear(); self.prev.clips.clear()
        self.prev.has_clips.clear(); self.prev.bounds.clear(); self.prev.has_bounds.clear()
        self.last_full = false; self.last_scrolled = false
        self.scroll_region = Rect.zero(); self.scroll_dx = 0i32; self.scroll_dy = 0i32
        self.last_change_count = 0u32; self.last_tiles = 0u32
    }
}

public func damage_present_count(d : &DamageState) : u32 { return d.present.size() as u32 }
public func damage_present_rect(d : &DamageState, i : u32) : Rect {
    if(i as size_t >= d.present.size()) { return Rect.zero() }
    return unsafe(d.present.data()[i as size_t])
}
public func damage_raster_count(d : &DamageState) : u32 { return d.raster.size() as u32 }
public func damage_raster_rect(d : &DamageState, i : u32) : Rect {
    if(i as size_t >= d.raster.size()) { return Rect.zero() }
    return unsafe(d.raster.data()[i as size_t])
}
public func damage_is_full(d : &DamageState) : bool { return d.last_full }
public func damage_is_scrolled(d : &DamageState) : bool { return d.last_scrolled }
public func damage_scroll_region(d : &DamageState) : Rect { return d.scroll_region }
public func damage_scroll_dx(d : &DamageState) : i32 { return d.scroll_dx }
public func damage_scroll_dy(d : &DamageState) : i32 { return d.scroll_dy }
public func damage_change_count(d : &DamageState) : u32 { return d.last_change_count }
public func damage_tile_count(d : &DamageState) : u32 { return d.last_tiles }

func damage_bool_u64(v : bool) : u64 { if(v) { return 1u64 }; return 0u64 }
func damage_bool_u8(v : bool) : u8 { if(v) { return 1u8 }; return 0u8 }
func damage_hash_f32(h : u64, v : float) : u64 { return mask_mix(h, f32_bits(v) as u64) }
func damage_hash_bytes(h : u64, v : string_view) : u64 {
    var r = mask_mix(h, v.size() as u64)
    var i : size_t = 0u
    unsafe {
        while(i < v.size()) { r = mask_mix(r, v.data()[i] as u64); i = i + 1u }
    }
    return r
}
func damage_hash_rect(h : u64, r : Rect, origin : bool) : u64 {
    var x = h
    if(origin) { x = damage_hash_f32(x, r.x); x = damage_hash_f32(x, r.y) }
    x = damage_hash_f32(x, r.w); x = damage_hash_f32(x, r.h)
    return x
}
func damage_hash_style(h : u64, s : TextStyle) : u64 {
    var x = h
    x = mask_mix(x, s.family as u64)
    x = damage_hash_bytes(x, s.family_name)
    x = damage_hash_f32(x, s.size)
    x = mask_mix(x, s.weight as u64)
    x = mask_mix(x, damage_bool_u64(s.italic))
    x = damage_hash_f32(x, s.line_height)
    x = damage_hash_f32(x, s.letter_spacing)
    x = mask_mix(x, s.tab_size as u64)
    x = mask_mix(x, damage_bool_u64(s.features.ligatures))
    x = mask_mix(x, damage_bool_u64(s.features.tabular_numbers))
    x = mask_mix(x, damage_bool_u64(s.features.slashed_zero))
    x = mask_mix(x, s.features.stylistic_set as u64)
    return x
}
func damage_hash_path(h : u64, path : &Path) : u64 {
    var hh = mask_mix(h, path.fill_rule as u64)
    unsafe {
        var i : size_t = 0u
        while(i < path.commands.size()) {
            var cmd = path.commands.get_ptr(i)[0]
            var tag : u64 = 0u64
            switch(cmd) {
                MoveTo(p)=>{tag=1u64;hh=damage_hash_f32(hh,p.x);hh=damage_hash_f32(hh,p.y)}
                MoveBy(p)=>{tag=2u64;hh=damage_hash_f32(hh,p.x);hh=damage_hash_f32(hh,p.y)}
                LineTo(p)=>{tag=3u64;hh=damage_hash_f32(hh,p.x);hh=damage_hash_f32(hh,p.y)}
                LineBy(p)=>{tag=4u64;hh=damage_hash_f32(hh,p.x);hh=damage_hash_f32(hh,p.y)}
                HorizontalTo(x)=>{tag=5u64;hh=damage_hash_f32(hh,x)}
                HorizontalBy(x)=>{tag=6u64;hh=damage_hash_f32(hh,x)}
                VerticalTo(y)=>{tag=7u64;hh=damage_hash_f32(hh,y)}
                VerticalBy(y)=>{tag=8u64;hh=damage_hash_f32(hh,y)}
                QuadTo(a,b)=>{tag=9u64;hh=damage_hash_f32(hh,a.x);hh=damage_hash_f32(hh,a.y);hh=damage_hash_f32(hh,b.x);hh=damage_hash_f32(hh,b.y)}
                QuadBy(a,b)=>{tag=10u64;hh=damage_hash_f32(hh,a.x);hh=damage_hash_f32(hh,a.y);hh=damage_hash_f32(hh,b.x);hh=damage_hash_f32(hh,b.y)}
                CubicTo(a,b,d)=>{tag=11u64;hh=damage_hash_f32(hh,a.x);hh=damage_hash_f32(hh,a.y);hh=damage_hash_f32(hh,b.x);hh=damage_hash_f32(hh,b.y);hh=damage_hash_f32(hh,d.x);hh=damage_hash_f32(hh,d.y)}
                CubicBy(a,b,d)=>{tag=12u64;hh=damage_hash_f32(hh,a.x);hh=damage_hash_f32(hh,a.y);hh=damage_hash_f32(hh,b.x);hh=damage_hash_f32(hh,b.y);hh=damage_hash_f32(hh,d.x);hh=damage_hash_f32(hh,d.y)}
                SmoothQuadTo(p)=>{tag=13u64;hh=damage_hash_f32(hh,p.x);hh=damage_hash_f32(hh,p.y)}
                SmoothQuadBy(p)=>{tag=14u64;hh=damage_hash_f32(hh,p.x);hh=damage_hash_f32(hh,p.y)}
                SmoothCubicTo(a,b)=>{tag=15u64;hh=damage_hash_f32(hh,a.x);hh=damage_hash_f32(hh,a.y);hh=damage_hash_f32(hh,b.x);hh=damage_hash_f32(hh,b.y)}
                SmoothCubicBy(a,b)=>{tag=16u64;hh=damage_hash_f32(hh,a.x);hh=damage_hash_f32(hh,a.y);hh=damage_hash_f32(hh,b.x);hh=damage_hash_f32(hh,b.y)}
                ArcTo(rx,ry,rot,large,sweep,p)=>{tag=17u64;hh=damage_hash_f32(hh,rx);hh=damage_hash_f32(hh,ry);hh=damage_hash_f32(hh,rot);hh=mask_mix(hh,(if_bool_u64(large)));hh=mask_mix(hh,(if_bool_u64(sweep)));hh=damage_hash_f32(hh,p.x);hh=damage_hash_f32(hh,p.y)}
                ArcBy(rx,ry,rot,large,sweep,p)=>{tag=18u64;hh=damage_hash_f32(hh,rx);hh=damage_hash_f32(hh,ry);hh=damage_hash_f32(hh,rot);hh=mask_mix(hh,(if_bool_u64(large)));hh=mask_mix(hh,(if_bool_u64(sweep)));hh=damage_hash_f32(hh,p.x);hh=damage_hash_f32(hh,p.y)}
                Close()=>{tag=19u64}
            }
            hh = mask_mix(hh, tag)
            i = i + 1u
        }
    }
    return hh
}
func if_bool_u64(b : bool) : u64 { if(b) { return 1u64 } return 0u64 }
func damage_hash_gradient(h : u64, g : &Gradient) : u64 {
    var hh = h
    switch(g) {
        Linear(a,b,stops)=>{
            hh = mask_mix(hh, 1u64)
            hh = damage_hash_f32(hh,a.x); hh = damage_hash_f32(hh,a.y)
            hh = damage_hash_f32(hh,b.x); hh = damage_hash_f32(hh,b.y)
            hh = mask_mix(hh, stops.size() as u64)
            unsafe { var i:size_t=0u; while(i<stops.size()){ var st=stops.get_ptr(i)[0]; hh=damage_hash_f32(hh,st.offset); hh=mask_mix(hh,st.color.r as u64); hh=mask_mix(hh,st.color.g as u64); hh=mask_mix(hh,st.color.b as u64); hh=mask_mix(hh,st.color.a as u64); i=i+1u } }
        }
        Radial(c,r,stops)=>{
            hh = mask_mix(hh, 2u64)
            hh = damage_hash_f32(hh,c.x); hh = damage_hash_f32(hh,c.y); hh = damage_hash_f32(hh,r)
            hh = mask_mix(hh, stops.size() as u64)
            unsafe { var i:size_t=0u; while(i<stops.size()){ var st=stops.get_ptr(i)[0]; hh=damage_hash_f32(hh,st.offset); hh=mask_mix(hh,st.color.r as u64); hh=mask_mix(hh,st.color.g as u64); hh=mask_mix(hh,st.color.b as u64); hh=mask_mix(hh,st.color.a as u64); i=i+1u } }
        }
    }
    return hh
}

func display_command_signature(c : DisplayCommand, shape : bool, list : &DisplayList) : u64 {
    var h : u64 = 1469598103934665603u64
    h = mask_mix(h, c.kind as u64)
    h = damage_hash_rect(h, c.rect, !shape)
    h = damage_hash_f32(h, c.p0.x); h = damage_hash_f32(h, c.p0.y)
    h = damage_hash_f32(h, c.p1.x); h = damage_hash_f32(h, c.p1.y)
    h = damage_hash_f32(h, c.radius); h = damage_hash_f32(h, c.width)
    h = damage_hash_f32(h, c.opacity)
    h = mask_mix(h, c.color.r as u64); h = mask_mix(h, c.color.g as u64)
    h = mask_mix(h, c.color.b as u64); h = mask_mix(h, c.color.a as u64)
    h = damage_hash_f32(h, c.transform.m[0]); h = damage_hash_f32(h, c.transform.m[1])
    h = damage_hash_f32(h, c.transform.m[2]); h = damage_hash_f32(h, c.transform.m[3])
    if(!shape) {
        h = damage_hash_f32(h, c.transform.m[4]); h = damage_hash_f32(h, c.transform.m[5])
    }
    h = mask_mix(h, damage_bool_u64(c.has_clip))
    h = damage_hash_rect(h, c.clip, true)
    h = damage_hash_bytes(h, c.text)
    h = damage_hash_style(h, c.text_style)
    h = damage_hash_f32(h, c.baseline)
    h = mask_mix(h, c.layer as u64)
    h = mask_mix(h, c.z as u64)
    h = mask_mix(h, damage_bool_u64(c.has_path_gradient))
    if(c.kind == DisplayCommandKind.Path && (c.path_index as size_t) < list.paths.size()) {
        h = damage_hash_path(h, unsafe(&*list.paths.get_ptr(c.path_index as size_t)))
    } else if(c.kind == DisplayCommandKind.Gradient) {
        if((c.gradient_index as size_t) < list.gradients.size()) {
            h = damage_hash_gradient(h, unsafe(&*list.gradients.get_ptr(c.gradient_index as size_t)))
        }
        if(c.has_path_gradient && (c.path_index as size_t) < list.paths.size()) {
            h = damage_hash_path(h, unsafe(&*list.paths.get_ptr(c.path_index as size_t)))
        }
    }
    h = mask_mix(h, damage_bool_u64(c.text_transformed))
    h = mask_mix(h, c.stroke_cap as u64)
    h = mask_mix(h, c.stroke_join as u64)
    h = mask_mix(h, c.image.index() as u64)
    h = mask_mix(h, c.image.generation() as u64)
    h = mask_mix(h, c.image_fit as u64)
    h = mask_mix(h, c.image_filter as u64)
    h = damage_hash_f32(h, c.nine_slice.src_left); h = damage_hash_f32(h, c.nine_slice.src_top)
    h = damage_hash_f32(h, c.nine_slice.src_right); h = damage_hash_f32(h, c.nine_slice.src_bottom)
    h = damage_hash_f32(h, c.nine_slice.dst_left); h = damage_hash_f32(h, c.nine_slice.dst_top)
    h = damage_hash_f32(h, c.nine_slice.dst_right); h = damage_hash_f32(h, c.nine_slice.dst_bottom)
    h = mask_mix(h, damage_bool_u64(c.nine_slice.tile_center))
    h = mask_mix(h, c.icon.index() as u64)
    // Do not hash glyph_start: inserting/removing glyphs earlier in the frame
    // shifts every later text run's index and falsely damages the whole scene.
    h = mask_mix(h, c.glyph_count as u64)
    return h
}

func damage_close(a : float, b : float) : bool { return absf32(a - b) <= 0.01f }
func damage_rect_close(a : Rect, b : Rect) : bool {
    return damage_close(a.x, b.x) && damage_close(a.y, b.y) &&
           damage_close(a.w, b.w) && damage_close(a.h, b.h)
}
func damage_rect_empty(r : Rect) : bool { return r.w <= 0.0f || r.h <= 0.0f }
func damage_clamp_rect(r : Rect, viewport : Size) : Rect {
    var x0 = max32(r.x, 0.0f); var y0 = max32(r.y, 0.0f)
    var x1 = min32(r.x2(), viewport.width); var y1 = min32(r.y2(), viewport.height)
    if(x1 <= x0 || y1 <= y0) { return Rect.zero() }
    return Rect.from_ltrb(x0, y0, x1, y1)
}
func damage_add_rect(out : &mut vector<Rect>, r : Rect, viewport : Size) {
    var c = damage_clamp_rect(r, viewport)
    if(!damage_rect_empty(c)) { out.push(c) }
}
func damage_touches(a : Rect, b : Rect) : bool {
    return a.x <= b.x2() + 1.0f && a.x2() + 1.0f >= b.x &&
           a.y <= b.y2() + 1.0f && a.y2() + 1.0f >= b.y
}
func damage_coalesce(raw : &vector<Rect>, viewport : Size) : vector<Rect> {
    var out = vector<Rect>()
    var i : size_t = 0u
    while(i < raw.size()) {
        var r = damage_clamp_rect(unsafe(raw.data()[i]), viewport)
        if(!damage_rect_empty(r)) {
            var merged = true
            while(merged) {
                merged = false
                var j : size_t = 0u
                while(j < out.size()) {
                    var o = unsafe(out.data()[j])
                    if(damage_touches(r, o)) {
                        r = r.union(o)
                        out.remove(j)
                        merged = true
                    } else { j = j + 1u }
                }
            }
            out.push(r)
        }
        i = i + 1u
    }
    // Bound the rect count; a very fragmented change becomes its bounding box
    // (still a measured damage path, not a full-frame claim).
    if(out.size() > 96u) {
        var box = Rect.zero()
        var k : size_t = 0u
        while(k < out.size()) { box = box.union(unsafe(out.data()[k])); k = k + 1u }
        out.clear()
        if(!damage_rect_empty(box)) { out.push(box) }
    }
    var area = 0.0f
    var q : size_t = 0u
    while(q < out.size()) { var rr = unsafe(out.data()[q]); area = area + rr.area(); q = q + 1u }
    var vp = viewport.width * viewport.height
    if(vp > 0.0f && area > vp * 0.82f) {
        out.clear(); out.push(Rect.new(0.0f, 0.0f, viewport.width, viewport.height))
    }
    return out
}
func damage_tile_rects(raw : &vector<Rect>, viewport : Size, tile : u32) : vector<Rect> {
    var out = vector<Rect>()
    if(viewport.width <= 0.0f || viewport.height <= 0.0f) { return out }
    var ts : u32 = tile; if(ts == 0u32) { ts = 64u32 }
    var gx = ((viewport.width as u32) + ts - 1u32) / ts
    var gy = ((viewport.height as u32) + ts - 1u32) / ts
    if(gx == 0u32 || gy == 0u32) { return out }
    if(gx > 256u32) { gx = 256u32 }
    if(gy > 256u32) { gy = 256u32 }
    var grid = vector<u8>()
    grid.resize((gx as size_t) * (gy as size_t))
    var i : size_t = 0u
    while(i < raw.size()) {
        var r = damage_clamp_rect(unsafe(raw.data()[i]), viewport)
        if(!damage_rect_empty(r)) {
            var tx0 = (r.x as u32) / ts
            var ty0 = (r.y as u32) / ts
            var tx1 = ((r.x2() as u32) + ts - 1u32) / ts
            var ty1 = ((r.y2() as u32) + ts - 1u32) / ts
            if(tx1 > gx) { tx1 = gx }
            if(ty1 > gy) { ty1 = gy }
            var ty = ty0
            while(ty < ty1) {
                var tx = tx0
                while(tx < tx1) {
                    unsafe { grid.mutable_data()[(ty as size_t) * (gx as size_t) + (tx as size_t)] = 1u8 }
                    tx = tx + 1u32
                }
                ty = ty + 1u32
            }
        }
        i = i + 1u
    }
    var y : u32 = 0u32
    while(y < gy) {
        var x : u32 = 0u32
        while(x < gx) {
            if(unsafe(grid.data()[(y as size_t) * (gx as size_t) + (x as size_t)]) != 0u8) {
                var x0 = x
                while(x < gx && unsafe(grid.data()[(y as size_t) * (gx as size_t) + (x as size_t)]) != 0u8) { x = x + 1u32 }
                var r = Rect.new((x0 as float) * (ts as float), (y as float) * (ts as float),
                    ((x - x0) as float) * (ts as float), ts as float)
                var merged = false
                var j : size_t = 0u
                while(j < out.size()) {
                    var o = unsafe(out.data()[j])
                    if(damage_close(o.x, r.x) && damage_close(o.w, r.w) && damage_close(o.y2(), r.y)) {
                        unsafe { out.get_ptr(j)[0].h = o.h + r.h }
                        merged = true
                        break
                    }
                    j = j + 1u
                }
                if(!merged) { out.push(r) }
            } else { x = x + 1u32 }
        }
        y = y + 1u32
    }
    return out
}
func damage_structural_safe(c : DisplayCommand, region : Rect) : bool {
    // An unchanged command drawn before translated content is safe to blit over
    // only when it is a uniform opaque rectangle covering the scroll region.
    if(c.kind != DisplayCommandKind.Rect) { return false }
    if(c.color.a != 255u8 || c.opacity < 0.999f) { return false }
    if(c.radius > 0.0f) { return false }
    if(absf32(c.transform.m[1]) > 0.0001f || absf32(c.transform.m[2]) > 0.0001f) { return false }
    if(!damage_close(c.transform.m[0], 1.0f) || !damage_close(c.transform.m[3], 1.0f)) { return false }
    var b = display_command_bounds(c, Size.new(region.x2(), region.y2()))
    if(b is Option.None) { return false }
    var Some(r) = b else return false
    return r.x <= region.x + 0.01f && r.y <= region.y + 0.01f &&
           r.x2() >= region.x2() - 0.01f && r.y2() >= region.y2() - 0.01f
}
func damage_build_track(st : &DisplayState, viewport : Size) : DamageTrack {
    var tr = DamageTrack { sigs : vector<u64>(), shapes : vector<u64>(),
        rects : vector<Rect>(), transforms : vector<Transform2D>(),
        clips : vector<Rect>(), has_clips : vector<u8>(),
        bounds : vector<Rect>(), has_bounds : vector<u8>() }
    var n = st.list.commands.size()
    tr.sigs.reserve(n); tr.shapes.reserve(n); tr.rects.reserve(n)
    tr.transforms.reserve(n); tr.clips.reserve(n); tr.has_clips.reserve(n)
    tr.bounds.reserve(n); tr.has_bounds.reserve(n)
    unsafe {
        var i : size_t = 0u
        while(i < n) {
            var c = st.list.commands.get_ptr(i)[0]
            tr.sigs.push(display_command_signature(c, false, &st.list))
            tr.shapes.push(display_command_signature(c, true, &st.list))
            tr.rects.push(c.rect)
            tr.transforms.push(c.transform)
            tr.clips.push(c.clip)
            tr.has_clips.push(damage_bool_u8(c.has_clip))
            var b = display_command_bounds(c, viewport)
            if(b is Option.Some) { var Some(r) = b else continue; tr.bounds.push(r); tr.has_bounds.push(1u8) }
            else { tr.bounds.push(Rect.zero()); tr.has_bounds.push(0u8) }
            i = i + 1u
        }
    }
    return tr
}

func damage_store_rects(dst : &mut vector<Rect>, src : &vector<Rect>) {
    dst.clear()
    var i : size_t = 0u
    unsafe { while(i < src.size()) { dst.push(src.data()[i]); i = i + 1u } }
}
func damage_store_track(dst : &mut DamageTrack, src : &DamageTrack) {
    dst.sigs.clear(); dst.shapes.clear(); dst.rects.clear(); dst.transforms.clear()
    dst.clips.clear(); dst.has_clips.clear(); dst.bounds.clear(); dst.has_bounds.clear()
    var i : size_t = 0u
    unsafe {
        while(i < src.sigs.size()) {
            dst.sigs.push(src.sigs.data()[i]); dst.shapes.push(src.shapes.data()[i])
            dst.rects.push(src.rects.data()[i]); dst.transforms.push(src.transforms.data()[i])
            dst.clips.push(src.clips.data()[i]); dst.has_clips.push(src.has_clips.data()[i])
            dst.bounds.push(src.bounds.data()[i]); dst.has_bounds.push(src.has_bounds.data()[i])
            i = i + 1u
        }
    }
}
func damage_mark_full(d : &mut DamageState, viewport : Size) {
    var r = Rect.new(0.0f, 0.0f, viewport.width, viewport.height)
    d.present.clear(); d.raster.clear()
    if(!damage_rect_empty(r)) { d.present.push(r); d.raster.push(r) }
    d.last_full = true
    d.last_scrolled = false
    d.scroll_region = Rect.zero()
    d.last_tiles = d.raster.size() as u32
}

@retained
public func damage_update(st : &DisplayState, d : &mut DamageState, viewport : Size,
                          theme_mode : ThemeMode, text_scale : float, force_full : bool) : u32 {
    d.present.clear(); d.raster.clear()
    d.last_full = false; d.last_scrolled = false
    d.scroll_region = Rect.zero(); d.scroll_dx = 0i32; d.scroll_dy = 0i32
    d.last_change_count = 0u32; d.last_tiles = 0u32
    var n = st.list.commands.size()
    var tr = damage_build_track(st, viewport)
    // Per-command signatures already include has_clip and the clip rect, so a
    // clip edit is attributed to exactly the affected command bounds. Do NOT
    // compare clip arrays by index here: inserting/removing a command (e.g. a
    // hover/focus ring) shifts every later index and used to force a full
    // frame on ordinary hovers in scenes with many commands.
    var full = force_full || !d.initialized ||
        !damage_close(viewport.width, d.viewport.width) ||
        !damage_close(viewport.height, d.viewport.height) ||
        theme_mode != d.theme_mode || !damage_close(text_scale, d.text_scale)
    if(full) {
        damage_mark_full(d, viewport)
        damage_store_track(&mut d.prev, &tr); d.initialized = true
        d.viewport = viewport; d.theme_mode = theme_mode; d.text_scale = text_scale
        return d.present.size() as u32
    }

    // Conservative scroll-translation path. Every command must be either
    // unchanged or translated by one integer delta under one shared clip; the
    // clip must not have moved (geometry change already forced a full frame),
    // and every unchanged command drawn behind the translated content must be a
    // uniform opaque rect covering the scroll region.
    if(n == d.prev.sigs.size() && n > 0u) {
        var ok = true
        var moved = 0u32
        var first = 0u32
        var dx = 0.0f
        var dy = 0.0f
        var region = Rect.zero()
        var have_region = false
        var i : size_t = 0u
        unsafe {
            while(i < n) {
                var osig = d.prev.sigs.data()[i]
                var nsig = tr.sigs.data()[i]
                if(osig == nsig) { i = i + 1u; continue }
                if(d.prev.shapes.data()[i] != tr.shapes.data()[i]) { ok = false; break }
                var cdx = (tr.rects.data()[i].x - d.prev.rects.data()[i].x) +
                          (tr.transforms.data()[i].m[4] - d.prev.transforms.data()[i].m[4])
                var cdy = (tr.rects.data()[i].y - d.prev.rects.data()[i].y) +
                          (tr.transforms.data()[i].m[5] - d.prev.transforms.data()[i].m[5])
                if(moved == 0u32) {
                    dx = cdx; dy = cdy
                    first = i as u32
                    if(damage_close(dx, 0.0f) && damage_close(dy, 0.0f)) { ok = false; break }
                    var ix = dx as i32; var iy = dy as i32
                    if(!damage_close(dx, ix as float) || !damage_close(dy, iy as float)) { ok = false; break }
                } else if(!damage_close(cdx, dx) || !damage_close(cdy, dy)) {
                    ok = false; break
                }
                if(tr.has_clips.data()[i] == 0u8) { ok = false; break }
                var nc = tr.clips.data()[i]
                if(!have_region) { region = nc; have_region = true }
                else if(!damage_rect_close(region, nc)) { ok = false; break }
                moved = moved + 1u32
                i = i + 1u
            }
        }
        if(ok && moved > 0u32 && have_region) {
            var reg = damage_clamp_rect(region, viewport)
            if(!damage_rect_empty(reg)) {
                var repaint = vector<Rect>()
                var safe = true
                unsafe {
                    var j : size_t = 0u
                    while(j < n) {
                        if(tr.sigs.data()[j] == d.prev.sigs.data()[j]) {
                            if(tr.has_bounds.data()[j] != 0u8) {
                                var b = tr.bounds.data()[j]
                                if(b.intersects(reg)) {
                                    if(j as u32 > first) {
                                        damage_add_rect(&mut repaint, b, viewport)
                                    } else if(!damage_structural_safe(st.list.commands.get_ptr(j)[0], reg)) {
                                        safe = false; break
                                    }
                                }
                            }
                        }
                        j = j + 1u
                    }
                }
                if(safe) {
                    var strips = vector<Rect>()
                    if(dy > 0.0f) {
                        damage_add_rect(&mut strips, Rect.from_ltrb(reg.x, reg.y, reg.x2(), reg.y + dy), viewport)
                    } else if(dy < 0.0f) {
                        damage_add_rect(&mut strips, Rect.from_ltrb(reg.x, reg.y2() + dy, reg.x2(), reg.y2()), viewport)
                    }
                    if(dx > 0.0f) {
                        damage_add_rect(&mut strips, Rect.from_ltrb(reg.x, reg.y, reg.x + dx, reg.y2()), viewport)
                    } else if(dx < 0.0f) {
                        damage_add_rect(&mut strips, Rect.from_ltrb(reg.x2() + dx, reg.y, reg.x2(), reg.y2()), viewport)
                    }
                    var raw_present = vector<Rect>()
                    raw_present.push(reg)
                    var raw_raster = vector<Rect>()
                    var q : size_t = 0u
                    while(q < repaint.size()) { raw_present.push(unsafe(repaint.data()[q])); raw_raster.push(unsafe(repaint.data()[q])); q = q + 1u }
                    q = 0u
                    while(q < strips.size()) { raw_raster.push(unsafe(strips.data()[q])); q = q + 1u }
                    var dp = damage_coalesce(&raw_present, viewport)
                    var dr = damage_tile_rects(&raw_raster, viewport, d.tile_size)
                    damage_store_rects(&mut d.present, &dp)
                    damage_store_rects(&mut d.raster, &dr)
                    if(d.present.size() == 1u32) {
                        var pr = unsafe(d.present.data()[0])
                        if(damage_close(pr.w, viewport.width) && damage_close(pr.h, viewport.height)) {
                            damage_mark_full(d, viewport)
                            damage_store_track(&mut d.prev, &tr); d.initialized = true
                            d.viewport = viewport; d.theme_mode = theme_mode; d.text_scale = text_scale
                            return d.present.size() as u32
                        }
                    }
                    d.last_scrolled = true
                    d.scroll_region = reg
                    d.scroll_dx = dx as i32
                    d.scroll_dy = dy as i32
                    d.last_tiles = d.raster.size() as u32
                    damage_store_track(&mut d.prev, &tr); d.initialized = true
                    d.viewport = viewport; d.theme_mode = theme_mode; d.text_scale = text_scale
                    return d.present.size() as u32
                }
            }
        }
    }

    // Ordinary changed-command damage: exact multiset comparison of full
    // command signatures. Reordering unchanged commands produces zero damage;
    // an inserted/changed/removed command damages only its own bounds.
    var prev_counts = unordered_map<u64,u32>()
    var new_counts = unordered_map<u64,u32>()
    var drects = vector<Rect>()
    var changed = 0u32
    unsafe {
        var i : size_t = 0u
        while(i < n) {
            var sig = tr.sigs.data()[i]
            var np = new_counts.get_ptr(&sig)
            if(np == null) { new_counts.insert(sig, 1u32) } else { *np = *np + 1u32 }
            i = i + 1u
        }
        i = 0u
        while(i < d.prev.sigs.size()) {
            var sig = d.prev.sigs.data()[i]
            var pp = prev_counts.get_ptr(&sig)
            if(pp == null) { prev_counts.insert(sig, 1u32) } else { *pp = *pp + 1u32 }
            i = i + 1u
        }
        i = 0u
        while(i < n) {
            var sig = tr.sigs.data()[i]
            var pp = prev_counts.get_ptr(&sig)
            if(pp != null && *pp > 0u32) { *pp = *pp - 1u32 }
            else {
                changed = changed + 1u32
                if(tr.has_bounds.data()[i] != 0u8) { damage_add_rect(&mut drects, tr.bounds.data()[i], viewport) }
            }
            i = i + 1u
        }
        i = 0u
        while(i < d.prev.sigs.size()) {
            var sig = d.prev.sigs.data()[i]
            var np = new_counts.get_ptr(&sig)
            if(np != null && *np > 0u32) { *np = *np - 1u32 }
            else {
                changed = changed + 1u32
                if(d.prev.has_bounds.data()[i] != 0u8) { damage_add_rect(&mut drects, d.prev.bounds.data()[i], viewport) }
            }
            i = i + 1u
        }
    }
    d.last_change_count = changed
    if(drects.size() > 0u) {
        var dp = damage_coalesce(&drects, viewport)
        var dr = damage_tile_rects(&drects, viewport, d.tile_size)
        damage_store_rects(&mut d.present, &dp)
        damage_store_rects(&mut d.raster, &dr)
        if(d.present.size() == 1u32) {
            var pr = unsafe(d.present.data()[0])
            if(damage_close(pr.w, viewport.width) && damage_close(pr.h, viewport.height)) {
                damage_mark_full(d, viewport)
                d.last_change_count = changed
            }
        }
    }
    d.last_tiles = d.raster.size() as u32
    damage_store_track(&mut d.prev, &tr); d.initialized = true
    d.viewport = viewport; d.theme_mode = theme_mode; d.text_scale = text_scale
    return d.present.size() as u32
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
        DisplayCommandKind.Canvas => return "canvas"
        DisplayCommandKind.BackdropBlur => return "backdropblur"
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

// Clip rects live in layout space; apply the linear part of the device
// transform (DPR scale/rotation) but not content translation. A scrolled
// child must not drag its ancestor's clip with it.
func display_clip_xf(t : Transform2D, r : Rect) : Rect {
    var lin = t
    lin.m[4] = 0.0f
    lin.m[5] = 0.0f
    return display_transform_rect(lin, r)
}

// Corrected clip space for display_build commands. display_build tracks clips
// in device space (so translated ancestors move their own clips with them);
// non-text raster paths apply only the linear part of the command transform to
// the stored clip, so invert that linear part here. Painter commands keep
// their local-space clip and are unaffected.
func display_space_clip(t : Transform2D, clip_dev : Rect) : Rect {
    if(!clip_dev.is_finite() || clip_dev.w <= 0.0f || clip_dev.h <= 0.0f) { return clip_dev }
    var det = t.m[0] * t.m[3] - t.m[1] * t.m[2]
    if(absf32(det) < 0.000001f) { return clip_dev }
    var inv = Transform2D.identity()
    inv.m[0] = t.m[3] / det
    inv.m[1] = (0.0f - t.m[1]) / det
    inv.m[2] = (0.0f - t.m[2]) / det
    inv.m[3] = t.m[0] / det
    return display_transform_rect(inv, clip_dev)
}

func display_color_equal(a : Color, b : Color) : bool {
    return a.r == b.r && a.g == b.g && a.b == b.b && a.a == b.a
}

// Content box of a node: border-box minus padding and per-side borders.
func display_content_rect(n : *mut LayoutNode) : Rect {
    unsafe {
        return Rect.new(n.rect.x + n.spec.padding.left + n.spec.border_left,
            n.rect.y + n.spec.padding.top + n.spec.border_top,
            n.rect.w - n.spec.padding.left - n.spec.padding.right - n.spec.border_left - n.spec.border_right,
            n.rect.h - n.spec.padding.top - n.spec.padding.bottom - n.spec.border_top - n.spec.border_bottom)
    }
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
    // Layout already stores the real first baseline; display shapes the text
    // from its box top and adds line.baseline once. Using `baseline` here
    // applied first_baseline twice and pushed every run (and its caret/overlay)
    // about one ascent below its layout box.
    var origin = tr.transform_point(Point.new(rect.x, rect.y))
    if(rotated) { scale = 1.0f; px_size = size; origin = Point.new(rect.x, rect.y) }
    var shaped_style = style
    shaped_style.size = px_size
    var constraints = TextConstraints { max_width : 0.0f, max_lines : max_lines,
        wrap : wrap, overflow : overflow, tab_size : style.tab_size, direction : direction }
    // The final box width bounds wrapped runs and NoWrap runs that ask for an
    // ellipsis. NoWrap with Clip keeps its natural advance and lets the parent
    // clip or scroll it (editable fields rely on that).
    if(rect.w > 0.0f && (wrap != WrapMode.NoWrap || overflow == TextOverflow.Ellipsis)) { constraints.max_width = rect.w * scale }
    var sr=shaper_shape(textctx,text,shaped_style,constraints,0u32)
    var shape:TextShapeResult
    if(sr is Result.Ok){var Ok(sv)=sr else return 0u32; shape=sv}
    else { shape=text_shape_run(textctx,text,shaped_style,constraints) }
    var glyph_start = state.list.glyphs.size() as u32
    var line_i : size_t = 0u
    while(line_i < shape.lines.size()) {
        var line = unsafe(shape.lines.get_ptr(line_i)[0])
        var align_w = shape.metrics.width
        if(rect.w > 0.0f && rect.w * scale > align_w) { align_w = rect.w * scale }
        var xoff = 0.0f
        if(align == TextAlign.Center) { xoff = (align_w - line.width) * 0.5f }
        else if(align == TextAlign.End) { xoff = align_w - line.width }
        var pen_x = origin.x + xoff
        var line_top = origin.y + line.baseline - shape.metrics.first_baseline
        var line_h = 0.0f
        if(shape.metrics.lines > 0u32) { line_h = shape.metrics.height / (shape.metrics.lines as float) }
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
            var font_ptr = unsafe(text_font_set_face_font(textctx.font_set, sg.face))
            if(font_ptr == null && textctx.has_font) { font_ptr = unsafe(&raw mut textctx.font_value) }
            if(font_ptr != null) {
                var e = unsafe(glyph_atlas_get(&raw mut state.atlas, unsafe(&*font_ptr), sg.hash, sg.glyph_id, px_size, 0u8))
                if(e is Result.Ok) {
                    var Ok(en) = e else return 0u32
                    var u0 = (en.x as float) / (state.atlas.page_size as float)
                    var v0 = (en.y as float) / (state.atlas.page_size as float)
                    var u1 = ((en.x + en.width) as float) / (state.atlas.page_size as float)
                    var v1 = ((en.y + en.height) as float) / (state.atlas.page_size as float)
                    var q = GlyphQuad { entry : en, x : pen_x + en.bearing_x, y : origin.y + line.baseline + en.bearing_y,
                        color : color, opacity : opacity, u0 : u0, v0 : v0, u1 : u1, v1 : v1, outcome : sg.kind,
                        span : 0u32, link : "", decoration : 0u8,
                        background : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 },
                        baseline : origin.y + line.baseline, line_top : line_top, line_height : line_h,
                        font_size : sg.size, pen_x : pen_x, advance : (sg.advance_q as float) / 64.0f }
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
    var cmd = display_empty_command(DisplayCommandKind.Text)
    var cmd_w = shape.metrics.width
    if(cmd_w <= 0.0f) { cmd_w = 1.0f }
    cmd.rect = Rect.new(origin.x, origin.y, cmd_w, shape.metrics.height)
    cmd.p0 = Point.new(origin.x, origin.y)
    cmd.p1 = Point.new(origin.x + shape.metrics.width, origin.y + shape.metrics.height)
    cmd.baseline = origin.y + shape.metrics.first_baseline
    cmd.text = text; cmd.text_style = style; cmd.color = color; cmd.opacity = opacity
    var ctr=Transform2D.identity();if(rotated){ctr=tr};cmd.transform=ctr; cmd.text_transformed = rotated
    cmd.clip = clip; cmd.has_clip = has_clip
    cmd.glyph_start = glyph_start; cmd.glyph_count = count
    display_emit(&raw mut state.list, cmd)
    shape.close()
    return count
}

func display_paint_rect(state : &mut DisplayState, r : Rect, color : Color,
                        tr : Transform2D, clip : Rect, has_clip : bool) {
    if(color.a == 0u8) { return }
    var c = display_empty_command(DisplayCommandKind.Rect)
    c.rect = r; c.color = color; c.transform = tr; c.clip = clip; c.has_clip = has_clip
    display_emit(&raw mut state.list, c)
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
    var richspans=vector<RichSpan>()
    var i:size_t=0u
    while(i<meta_count as size_t && (meta_start as size_t)+i<b.spans.size()) {
        var sp=b.spans.get_ptr((meta_start as size_t)+i)[0]
        var run_style=rich_style_from_text_span(sp)
        var run_bg=ColorToken.Transparent
        var run_color_raw=Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 }
        var run_bg_raw=Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 }
        var run_use_color_raw=false; var run_use_bg_raw=false
        var ri=(meta_start as size_t)+i
        if(ri<b.span_runs.size()) {
            var run=b.span_runs.get_ptr(ri)[0]
            run_style=run.style; run_bg=run.background
            run_color_raw=run.color_raw; run_bg_raw=run.background_raw
            run_use_color_raw=run.use_raw_color; run_use_bg_raw=run.use_raw_background
        }
        spans.push(sp)
        richspans.push(RichSpan { text : sp.text, style : run_style, color : sp.color,
            background : run_bg, link : sp.link, decoration : sp.decoration,
            color_raw : run_color_raw, background_raw : run_bg_raw,
            use_raw_color : run_use_color_raw, use_raw_background : run_use_bg_raw })
        i=i+1u
    }
    var size=rs.text.size; if(size<=0.0f||size!=size){size=14.0f}
    var scale=display_text_scale(tr)
    var rotated=absf32(tr.m[1])>0.0001f || absf32(tr.m[2])>0.0001f
    var px_size=size*scale
    var content=display_content_rect(n)
    var origin=tr.transform_point(Point.new(content.x,content.y))
    if(rotated){scale=1.0f;px_size=size;origin=Point.new(content.x,content.y)}
    // Per-span sizes are authored in logical px; scale them with the device
    // transform exactly like the paragraph size. A zero size inherits px_size.
    if(scale != 1.0f) {
        var si:size_t=0u
        while(si<richspans.size()) {
            var rr=richspans.get_ptr(si)
            if(rr.style.size > 0.0f) { rr.style.size = rr.style.size * scale }
            si=si+1u
        }
    }
    var styled=rs.text; styled.size=px_size
    var constraints=TextConstraints { max_width:0.0f, max_lines:rs.max_lines, wrap:rs.wrap, overflow:rs.text_overflow, tab_size:styled.tab_size, direction:rs.direction }
    if(content.w>0.0f && (rs.wrap != WrapMode.NoWrap || rs.text_overflow == TextOverflow.Ellipsis)){constraints.max_width=content.w*scale}
    var shape=text_shape_rich_styled(textctx,richspans.as_span(),styled,constraints)
    var glyph_start=state.list.glyphs.size() as u32
    var groups=vector<RichPaintGroup>()
    var li:size_t=0u
    while(li<shape.lines.size()) {
        var line=shape.lines.get_ptr(li)[0]
        var align_w=shape.metrics.width
        if(content.w>0.0f && content.w*scale>align_w){align_w=content.w*scale}
        var xoff=0.0f
        if(rs.text_align==TextAlign.Center){xoff=(align_w-line.width)*0.5f}
        else if(rs.text_align==TextAlign.End){xoff=align_w-line.width}
        var pen_x=origin.x+xoff
        var baseline_y=origin.y+line.baseline
        var line_top=baseline_y-shape.metrics.first_baseline
        var line_h=0.0f
        if(shape.metrics.lines>0u32){line_h=shape.metrics.height/(shape.metrics.lines as float)}
        var gi=line.start; var ge=line.start+line.count
        var has_group=false
        var g_span:u32=0u32; var g_decor:u8=0u8
        var g_bg=Color{r:0u8,g:0u8,b:0u8,a:0u8}; var g_color=rs.foreground
        var g_font=0.0f; var gx0=0.0f; var gx1=0.0f
        while(gi<ge && gi<(shape.glyphs.size() as u32)) {
            var sg=shape.glyphs.get_ptr(gi as size_t)[0]
            var fp=text_font_set_face_font(textctx.font_set,sg.face)
            if(fp==null && textctx.has_font){fp=unsafe(&raw mut textctx.font_value)}
            var col=rs.foreground; var link:string_view=""; var decor:u8=0u8
            var bg=Color{r:0u8,g:0u8,b:0u8,a:0u8}
            if(sg.span<spans.size()){
                var sp=spans.get_ptr(sg.span as size_t)[0]
                col=theme.color(sp.color); decor=sp.decoration
                if(sp.link is Option.Some){switch(sp.link){Some(l)=>{link=l}None()=>{}}}
                if(((meta_start as size_t)+(sg.span as size_t))<b.span_runs.size()) {
                    var run=b.span_runs.get_ptr((meta_start as size_t)+(sg.span as size_t))[0]
                    if(run.use_raw_color) { col=run.color_raw }
                    bg=theme.color(run.background)
                    if(run.use_raw_background) { bg=run.background_raw }
                }
            }
            var adv=(sg.advance_q as float)/64.0f
            if((bg.a>0u8 || decor!=0u8) && line_h>0.0f) {
                if(!has_group || sg.span!=g_span) {
                    if(has_group) { groups.push(RichPaintGroup{x0:gx0,x1:gx1,baseline:baseline_y,line_top:line_top,line_height:line_h,font_size:g_font,span:g_span,decoration:g_decor,background:g_bg,color:g_color}) }
                    has_group=true; g_span=sg.span; g_decor=decor; g_bg=bg; g_color=col
                    g_font=sg.size; gx0=pen_x; gx1=pen_x+adv
                } else {
                    if(bg.a>0u8){g_bg=bg}; if(decor!=0u8){g_decor=decor}; g_color=col
                    gx1=pen_x+adv
                }
            }
            if(fp!=null){
                var er=glyph_atlas_get(&raw mut state.atlas,unsafe(&*fp),sg.hash,sg.glyph_id,sg.size,0u8)
                if(er is Result.Ok){var Ok(en)=er else return 0u32
                    var u0=(en.x as float)/(state.atlas.page_size as float); var v0=(en.y as float)/(state.atlas.page_size as float)
                    var u1=((en.x+en.width) as float)/(state.atlas.page_size as float); var v1=((en.y+en.height) as float)/(state.atlas.page_size as float)
                    state.list.glyphs.push(GlyphQuad{entry:en,x:pen_x+en.bearing_x,y:baseline_y+en.bearing_y,color:col,opacity:opacity,u0:u0,v0:v0,u1:u1,v1:v1,outcome:sg.kind,span:sg.span,link:link,decoration:decor,background:bg,baseline:baseline_y,line_top:line_top,line_height:line_h,font_size:sg.size,pen_x:pen_x,advance:adv})
                }
            }
            pen_x=pen_x+adv; gi=gi+1u32
        }
        if(has_group) { groups.push(RichPaintGroup{x0:gx0,x1:gx1,baseline:baseline_y,line_top:line_top,line_height:line_h,font_size:g_font,span:g_span,decoration:g_decor,background:g_bg,color:g_color}) }
        li=li+1u
    }
    var count=state.list.glyphs.size() as u32-glyph_start
    var paint_tr=Transform2D.identity(); if(rotated){paint_tr=tr}
    var paint_clip=clip; if(rotated && has_clip){paint_clip=display_space_clip(paint_tr,clip)}
    // Backgrounds paint behind the text command; decorations paint above it.
    var pi:size_t=0u
    while(pi<groups.size()) {
        var g=groups.get_ptr(pi)[0]
        if(g.background.a>0u8) {
            display_paint_rect(state,Rect.new(g.x0,g.line_top,g.x1-g.x0,g.line_height),g.background,paint_tr,paint_clip,has_clip)
        }
        pi=pi+1u
    }
    var cmd=display_empty_command(DisplayCommandKind.Text)
    cmd.rect=Rect.new(origin.x,origin.y,shape.metrics.width,shape.metrics.height)
    cmd.p0=Point.new(origin.x,origin.y); cmd.p1=Point.new(origin.x+shape.metrics.width,origin.y+shape.metrics.height)
    cmd.baseline=origin.y+shape.metrics.first_baseline; cmd.text=n.text; cmd.text_style=rs.text; cmd.color=rs.foreground; cmd.opacity=opacity
    var ctr2=Transform2D.identity();if(rotated){ctr2=tr};cmd.transform=ctr2; cmd.text_transformed=rotated; cmd.clip=clip; cmd.has_clip=has_clip; cmd.glyph_start=glyph_start; cmd.glyph_count=count
    display_emit(&raw mut state.list,cmd)
    pi=0u
    while(pi<groups.size()) {
        var g=groups.get_ptr(pi)[0]
        var thickness=g.font_size*0.06f
        if(thickness<1.0f){thickness=1.0f}
        if((g.decoration & TEXT_DECORATION_UNDERLINE)!=0u8) {
            var uy=g.baseline+g.font_size*0.08f
            display_paint_rect(state,Rect.new(g.x0,uy,g.x1-g.x0,thickness),g.color,paint_tr,paint_clip,has_clip)
        }
        if((g.decoration & TEXT_DECORATION_STRIKETHROUGH)!=0u8) {
            var sy=g.baseline-g.font_size*0.30f
            display_paint_rect(state,Rect.new(g.x0,sy,g.x1-g.x0,thickness),g.color,paint_tr,paint_clip,has_clip)
        }
        if((g.decoration & TEXT_DECORATION_OVERLINE)!=0u8) {
            var oy=g.line_top+thickness
            display_paint_rect(state,Rect.new(g.x0,oy,g.x1-g.x0,thickness),g.color,paint_tr,paint_clip,has_clip)
        }
        pi=pi+1u
    }
    groups.release()
    shape.close()
    return count
    }
}

// P3.9c: explicit non-Arrow style cursors win. Otherwise the effective hit
// cursor comes from the control's semantic role / interactivity; disabled and
// non-interactive hit targets keep the default Arrow.
func display_hit_cursor(style_cursor : Cursor, role : Role, text_input : bool,
                        interactive : bool, disabled : bool, has_command : bool) : Cursor {
    if(style_cursor != Cursor.Arrow) { return style_cursor }
    if(disabled || !interactive) { return Cursor.Arrow }
    switch(role) {
        Role.TextField, Role.MultilineTextField, Role.SearchBox, Role.Combobox, Role.Spinbutton => { return Cursor.IBeam }
        Role.Slider => { return Cursor.ResizeEW }
        Role.Button, Role.Checkbox, Role.Radio, Role.Switch, Role.Link, Role.MenuItem,
        Role.Tab, Role.Option, Role.Listbox => { return Cursor.Hand }
        default => { }
    }
    if(text_input) { return Cursor.IBeam }
    if(has_command || interactive) { return Cursor.Hand }
    return Cursor.Arrow
}

func display_option_key(o : Option<Key>, fallback : Key) : Key {
    if(o is Option.Some) { var Some(v)=o else return fallback; return v }
    return fallback
}

// Scrollbar overlay. Layout computes track/thumb geometry; this is the only
// consumer that turns it into paint commands. Overlay style: nothing here
// changes layout or content size. The guard keeps non-overflowing nodes at one
// branch, so there is no per-frame cost for the common case.
func display_scrollbar_rect(state : &mut DisplayState, r : Rect, color : Color,
                            tr : Transform2D, command_clip : Rect, has_clip : bool) {
    var c = display_empty_command(DisplayCommandKind.RoundedRect)
    c.rect = r
    c.radius = min32(r.w, r.h) * 0.5f
    c.color = color; c.transform = tr; c.clip = command_clip; c.has_clip = has_clip
    display_emit(&raw mut state.list, c)
}

func display_build_scrollbars(state : &mut DisplayState, n : *mut LayoutNode, theme : &Theme,
                              tr : Transform2D, command_clip : Rect, has_clip : bool) {
    unsafe {
        if(!n.scrollbar_visible_x && !n.scrollbar_visible_y) { return }
        // Overlay scrollbars: show them only while the scroll container is
        // hovered or focused. Painting them unconditionally put a track on top
        // of the last line of content in every static frame.
        var active = false
        switch(state.hover_key) { Some(hk) => { if(hk.equals_key(n.key)) { active = true } } None() => { } }
        switch(state.focus_key) { Some(fk) => { if(fk.equals_key(n.key)) { active = true } } None() => { } }
        if(!active) { return }
        var content = Rect.new(n.rect.x + n.spec.padding.left, n.rect.y + n.spec.padding.top,
            n.rect.w - n.spec.padding.left - n.spec.padding.right,
            n.rect.h - n.spec.padding.top - n.spec.padding.bottom)
        if(content.w <= 0.0f || content.h <= 0.0f) { return }
        var track_color = theme.color(ColorToken.SurfaceSunken)
        var thumb_color = theme.color(ColorToken.OnSurfaceFaint)
        if(state.theme_mode != ThemeMode.HighContrast) {
            // Keep the overlay light in the normal themes; high contrast stays
            // fully opaque so the affordance remains visible.
            track_color = track_color.with_alpha(96u8)
        }
        if(n.scrollbar_visible_y) {
            var thumb = n.scrollbar_thumb_y
            if(thumb.w > 0.0f && thumb.h > 0.0f) {
                var track = Rect.new(thumb.x, content.y, thumb.w, content.h)
                display_scrollbar_rect(state, track, track_color, tr, command_clip, has_clip)
            }
        }
        if(n.scrollbar_visible_x) {
            var thumb = n.scrollbar_thumb_x
            if(thumb.w > 0.0f && thumb.h > 0.0f) {
                var track = Rect.new(content.x, thumb.y, content.w, thumb.h)
                display_scrollbar_rect(state, track, track_color, tr, command_clip, has_clip)
            }
        }
        // Thumbs last: they stay above both tracks at the shared corner.
        if(n.scrollbar_visible_y) {
            var thumb = n.scrollbar_thumb_y
            if(thumb.w > 0.0f && thumb.h > 0.0f) {
                display_scrollbar_rect(state, thumb, thumb_color, tr, command_clip, has_clip)
            }
        }
        if(n.scrollbar_visible_x) {
            var thumb = n.scrollbar_thumb_x
            if(thumb.w > 0.0f && thumb.h > 0.0f) {
                display_scrollbar_rect(state, thumb, thumb_color, tr, command_clip, has_clip)
            }
        }
    }
}

// Additive gradient background: `Style.background_gradient` resolves to two
// colors plus an axis. Paint it over the solid background (if any) as a
// Gradient command in the node's local space, so the command transform and
// rounded-radius clip are identical to the rectangle underneath. Without this
// the property was stored and resolved but never reached the renderer.
func display_paint_background_gradient(state : &mut DisplayState, r : Rect, radius : float,
                                       rs : PaintProps, tr : Transform2D,
                                       command_clip : Rect, has_clip : bool) {
    if(!rs.background_gradient) { return }
    if(rs.gradient_from.a == 0u8 && rs.gradient_to.a == 0u8) { return }
    var a = Point { x : r.x, y : r.y }
    var b = Point { x : r.x, y : r.y2() }
    if(rs.gradient_angle != 0.0f) {
        // CSS linear-gradient angle: 0deg points up, 90deg right, 180deg down.
        var rad = rs.gradient_angle * 3.14159265358979323846f / 180.0f
        var dx = sin32(rad); var dy = 0.0f - cos32(rad)
        var len = absf32(r.w * dx) + absf32(r.h * dy)
        var cx = r.x + r.w * 0.5f; var cy = r.y + r.h * 0.5f
        a = Point { x : cx - dx * len * 0.5f, y : cy - dy * len * 0.5f }
        b = Point { x : cx + dx * len * 0.5f, y : cy + dy * len * 0.5f }
    } else {
        switch(rs.gradient_axis) {
            GradientAxis.Vertical => { a = Point { x : r.x, y : r.y }; b = Point { x : r.x, y : r.y2() } }
            GradientAxis.Horizontal => { a = Point { x : r.x, y : r.y }; b = Point { x : r.x2(), y : r.y } }
            GradientAxis.DiagonalDown => { a = Point { x : r.x, y : r.y }; b = Point { x : r.x2(), y : r.y2() } }
            GradientAxis.DiagonalUp => { a = Point { x : r.x, y : r.y2() }; b = Point { x : r.x2(), y : r.y } }
        }
    }
    var stops = vector<GradientStop>()
    stops.push(GradientStop { offset : 0.0f, color : rs.gradient_from })
    var stop2 = rs.gradient_stop
    if(stop2 <= 0.0f || stop2 > 1.0f) { stop2 = 1.0f }
    stops.push(GradientStop { offset : stop2, color : rs.gradient_to })
    if(stop2 < 1.0f) { stops.push(GradientStop { offset : 1.0f, color : rs.gradient_to }) }
    var idx : u32 = 0u32
    unsafe { idx = state.list.gradients.size() as u32; state.list.gradients.push(Gradient.Linear(a, b, stops)) }
    var gc = display_empty_command(DisplayCommandKind.Gradient)
    gc.rect = r; gc.radius = radius; gc.gradient_index = idx
    gc.transform = tr; gc.clip = command_clip; gc.has_clip = has_clip
    display_emit(&raw mut state.list, gc)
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
        // Clips are tracked in device space so a translated ancestor moves
        // clips defined inside it (e.g. virtualized table rows with their own
        // horizontal scroll clip) while an ancestor's own clip stays fixed.
        var clip = parent_clip
        var has_clip = has_parent_clip
        // The rectangle alone cannot describe a rounded overflow boundary. Keep
        // the node-local shape/radius that owns this clip so the rasterizer can
        // create the matching rounded coverage mask for the clipped subtree.
        var own_clip_shape = Rect.zero()
        var own_clip_radius = 0.0f
        if(n.has_clip) {
            var c = display_transform_rect(tr, n.clip)
            if(has_clip) { c = display_rect_intersect(c, parent_clip, true) }
            clip = c; has_clip = true
            own_clip_shape = n.clip
            var clip_border = max32(rs.border_left_width, rs.border_right_width)
            clip_border = max32(clip_border, rs.border_top_width)
            clip_border = max32(clip_border, rs.border_bottom_width)
            own_clip_radius = max32(0.0f, rs.radius - clip_border)
        }
        if(n.spec.overflow == Overflow.Clip) {
            var c = display_transform_rect(tr, n.rect)
            if(has_clip) { c = display_rect_intersect(c, clip, true) }
            clip = c; has_clip = true
            if(!n.has_clip) {
                own_clip_shape = n.rect
                own_clip_radius = max32(0.0f, rs.radius)
            }
        }
        var visible = n.rect.is_finite() && n.rect.w > 0.0f && n.rect.h > 0.0f
        if(has_clip && !overlay_root) {
            var trr = display_transform_rect(tr, n.rect)
            // A corner-only test hides large nodes that straddle a small clip
            // (charts, table bodies): neither rect's corners fall inside the
            // other even though the rects overlap. Use real intersection.
            if(!trr.intersects(clip)) { visible = false }
        }
        var command_clip = clip
        if(has_clip) { command_clip = display_space_clip(tr, clip) }
        if(!visible) {
            // Overlay nodes still get a chance to escape a clipped ancestor.
            if(!n.is_overlay) { return }
        }
        var meta_focusable = false
        var meta_interactive = false
        var meta_disabled = false
        var meta_tab_index = 0i32
        var meta_has_command = false
        var meta_role = Role.Unknown
        var meta_text_input = false
        if((n.id.index() as size_t) < b.node_count_value + 1u32) {
            var vn0 = b.node_base + (n.id.index() - 1u32)
            if(vn0.meta_index != VIEW_NONE && (vn0.meta_index as size_t) < b.metas.size()) {
                var m0 = b.metas.get_ptr(vn0.meta_index as size_t)
                meta_focusable = m0.focusable
                meta_has_command = m0.has_command
                meta_tab_index = m0.tab_index
                meta_disabled = m0.disabled
                meta_text_input = m0.control.text_input
                if(m0.has_semantics) {
                    meta_role = m0.semantics.role
                    meta_disabled = meta_disabled || m0.semantics.states.disabled
                }
            }
        }
        meta_interactive = meta_focusable || meta_has_command
        if(meta_disabled) { opacity = display_clamp_opacity(opacity * theme.disabled_opacity()) }
        if(meta_focusable || meta_has_command || n.kind == ViewKind.Scroll) {
            var dev_rect = display_transform_rect(tr, n.rect)
            state.hits.push(HitRecord {
                node : n.id, key : n.key, rect : n.rect, device_rect : dev_rect,
                transform : tr, clip : clip, device_clip : clip, has_clip : has_clip,
                z : n.z_index, order : state.hits.size() as u32, tab_index : meta_tab_index,
                // Keep the raw focusable metadata for record creation, but make
                // the hit/traversal predicate reflect effective focusability.
                focusable : meta_focusable && !meta_disabled, interactive : meta_interactive,
                disabled : meta_disabled, scrollable : n.kind == ViewKind.Scroll,
                parent : n.parent,
                cursor : display_hit_cursor(rs.cursor, meta_role, meta_text_input, meta_interactive, meta_disabled, meta_has_command)
            })
        }
        if(has_node_transform) {
            var cptr = display_empty_command(DisplayCommandKind.TransformPush)
            cptr.transform = tr; cptr.opacity = opacity; cptr.clip = command_clip; cptr.has_clip = has_clip
            display_emit(&raw mut state.list, cptr)
        }
        if(has_clip) {
            // The structural clip remains rectangular: every paint command still
            // carries its exact scissor rect. Rounded subtree masking starts just
            // before content so the node's own background, border and shadow are
            // not double-covered by the same corner mask.
            var cp = display_empty_command(DisplayCommandKind.ClipPush)
            cp.rect = own_clip_shape; cp.radius = 0.0f
            cp.clip = command_clip; cp.has_clip = true; cp.transform = tr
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
            // CSS box-shadow is not clipped by the element's own overflow/clip
            // (only by ancestor clips). Using `command_clip` here hid every
            // dialog shadow whose root has `overflow: clip`.
            var shadow_clip = Rect.zero()
            var has_shadow_clip = false
            if(has_parent_clip) {
                shadow_clip = display_space_clip(tr, parent_clip)
                has_shadow_clip = true
            }
            var sc = display_empty_command(DisplayCommandKind.Shadow)
            sc.rect = n.rect; sc.radius = rs.radius; sc.color = rs.shadow.color
            sc.transform = tr; sc.clip = shadow_clip; sc.has_clip = has_shadow_clip
            sc.p0 = Point { x : rs.shadow.x, y : rs.shadow.y }
            sc.p1 = Point { x : rs.shadow.blur, y : rs.shadow.spread }
            display_emit(&raw mut state.list, sc)
        }
        if(rs.background.a > 0u8) {
            var bk = DisplayCommandKind.Rect
            if(rs.radius > 0.0f) { bk = DisplayCommandKind.RoundedRect }
            var bc = display_empty_command(bk)
            bc.rect = n.rect; bc.radius = rs.radius; bc.color = rs.background
            bc.transform = tr; bc.clip = command_clip; bc.has_clip = has_clip
            display_emit(&raw mut state.list, bc)
        }
        display_paint_background_gradient(state, n.rect, rs.radius, rs, tr, command_clip, has_clip)
        var uniform_border = rs.border_width > 0.0f && rs.border_color.a > 0u8 &&
            rs.border_top_width == rs.border_width && rs.border_right_width == rs.border_width &&
            rs.border_bottom_width == rs.border_width && rs.border_left_width == rs.border_width &&
            display_color_equal(rs.border_top_color, rs.border_color) && display_color_equal(rs.border_right_color, rs.border_color) &&
            display_color_equal(rs.border_bottom_color, rs.border_color) && display_color_equal(rs.border_left_color, rs.border_color)
        if(uniform_border) {
            var bo = display_empty_command(DisplayCommandKind.Border)
            bo.rect = n.rect; bo.radius = rs.radius; bo.width = rs.border_width
            bo.color = rs.border_color; bo.transform = tr; bo.clip = command_clip; bo.has_clip = has_clip
            display_emit(&raw mut state.list, bo)
        } else {
            // Per-side borders paint as one rect per side; corners belong to
            // the top/bottom rules so adjacent cells never double a shared edge.
            var rr = n.rect
            if(rs.border_top_width > 0.0f && rs.border_top_color.a > 0u8) {
                display_paint_rect(state, Rect.new(rr.x, rr.y, rr.w, rs.border_top_width), rs.border_top_color, tr, command_clip, has_clip)
            }
            if(rs.border_bottom_width > 0.0f && rs.border_bottom_color.a > 0u8) {
                display_paint_rect(state, Rect.new(rr.x, rr.y + rr.h - rs.border_bottom_width, rr.w, rs.border_bottom_width), rs.border_bottom_color, tr, command_clip, has_clip)
            }
            var side_h = rr.h - rs.border_top_width - rs.border_bottom_width
            if(side_h > 0.0f) {
                if(rs.border_left_width > 0.0f && rs.border_left_color.a > 0u8) {
                    display_paint_rect(state, Rect.new(rr.x, rr.y + rs.border_top_width, rs.border_left_width, side_h), rs.border_left_color, tr, command_clip, has_clip)
                }
                if(rs.border_right_width > 0.0f && rs.border_right_color.a > 0u8) {
                    display_paint_rect(state, Rect.new(rr.x + rr.w - rs.border_right_width, rr.y + rs.border_top_width, rs.border_right_width, side_h), rs.border_right_color, tr, command_clip, has_clip)
                }
            }
        }
        var rounded_content_clip = own_clip_radius > 0.0f
        if(rounded_content_clip) {
            var rcp = display_empty_command(DisplayCommandKind.ClipPush)
            rcp.rect = own_clip_shape; rcp.radius = own_clip_radius
            rcp.clip = command_clip; rcp.has_clip = true; rcp.transform = tr
            display_emit(&raw mut state.list, rcp)
        }
        if(n.kind == ViewKind.RichText) {
            var _rglyphs = display_build_rich_run(state, textctx, b, theme, n, &rs, tr, clip, has_clip, opacity)
        } else if(layout_is_text(n.kind)) {
            var paint_start = state.list.commands.size() as u32
            var _glyphs = display_build_text_run(state, textctx, n.text, rs.text, display_content_rect(n),
                n.baseline, rs.foreground, tr, clip, has_clip, opacity,
                rs.wrap, rs.max_lines, rs.text_overflow, rs.text_align, rs.direction)
            var paint_end = state.list.commands.size() as u32
            var pi = paint_start
            while(pi < paint_end) {
                var pc = state.list.commands.get_ptr(pi as size_t)
                if(pc.kind == DisplayCommandKind.Text) {
                    state.text_paint.push(TextPaintRecord { key : n.key, cmd_index : pi,
                        glyph_start : pc.glyph_start, glyph_count : pc.glyph_count })
                    break
                }
                pi = pi + 1u32
            }
        } else if(n.kind == ViewKind.Image || n.kind == ViewKind.Icon) {
            var ik = DisplayCommandKind.Image
            if(n.kind == ViewKind.Icon) { ik = DisplayCommandKind.Icon }
            var ic = display_empty_command(ik)
            ic.rect = n.rect; ic.transform = tr; ic.clip = command_clip; ic.has_clip = has_clip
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
                ic.path_index=idx; ic.width=ICON_STROKE_WIDTH
            }
            display_emit(&raw mut state.list, ic)
        }
        if(n.kind == ViewKind.Canvas) {
            var cm = display_empty_command(DisplayCommandKind.Canvas)
            cm.rect = n.rect; cm.transform = tr; cm.clip = command_clip; cm.has_clip = has_clip; cm.opacity = opacity
            cm.path_index = state.canvas_markers
            state.canvas_markers = state.canvas_markers + 1u32
            state.canvas_marker_keys.push(canvas_node_identity(n.id))
            display_emit(&raw mut state.list, cm)
        }
        // Normal children first.
        var cur = n.first_child
        while(cur != 0u32) {
            var cp = layout.result.nodes.get_ptr(cur as size_t)
            if(cp.kind != ViewKind.Overlay) { display_build_node(state, b, layout, theme, textctx, cur, tr, clip, has_clip, overlay_root) }
            cur = cp.next_sibling
        }
        if(rounded_content_clip) {
            var rcp_pop = display_empty_command(DisplayCommandKind.ClipPop)
            rcp_pop.radius = own_clip_radius
            display_emit(&raw mut state.list, rcp_pop)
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
        // Scrollbars paint last so the content and overlays below never cover
        // them; the node clip still bounds them to the content box.
        if(n.kind == ViewKind.Scroll) { display_build_scrollbars(state, n, theme, tr, command_clip, has_clip) }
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
            fcmd.color = frc; fcmd.transform = tr; fcmd.clip = command_clip; fcmd.has_clip = has_clip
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
            var clip_pop = display_empty_command(DisplayCommandKind.ClipPop)
            clip_pop.radius = 0.0f
            display_emit(&raw mut state.list, clip_pop)
        }
        if(has_node_transform) {
            display_emit(&raw mut state.list, display_empty_command(DisplayCommandKind.TransformPop))
        }
    }
}

// P10.1: canvas paint appends its commands after display_build. Splice those
// commands at the Canvas marker positions recorded during the tree walk so
// overlays/dialogs/menus and later siblings paint above charts. Paint ranges
// are matched by canvas node identity (not traversal ordinal) because
// hidden/clipped canvases and overlay canvases can be visited in a different
// order by the paint walk than the display walk.
// Node identity is the only identity guaranteed unique per canvas: keys are
// not (`key(label)` has id 0, and repeated components often reuse one key) and
// CanvasId is caller-supplied (`CanvasId.zero()` is common). The layout node id
// is the same value in both walks, so every canvas gets exactly its own paint.
public func canvas_node_identity(id : NodeId) : u64 {
    return ((id.generation() as u64) << 32u64) + (id.index() as u64)
}
public func display_splice_canvas(st : &mut DisplayState, ui_before : u32) {
    unsafe {
        var rlen = st.canvas_ranges.size()
        var marker_n = st.canvas_marker_keys.size()
        var paint_n = st.canvas_paint_keys.size()
        var total = st.list.commands.size()
        if(marker_n == 0u32 && rlen == 0u32) { return }
        var merged = vector<DisplayCommand>()
        merged.reserve(total as size_t)
        var mi:u32=0u32
        while(mi<ui_before && mi<total) {
            var mc = st.list.commands.get_ptr(mi as size_t)[0]
            if(mc.kind == DisplayCommandKind.Canvas) {
                var ord = mc.path_index
                if(ord < marker_n) {
                    var mkey = st.canvas_marker_keys.get_ptr(ord as size_t)[0]
                    var pi:u32=0u32
                    while(pi<paint_n) {
                        if(st.canvas_paint_keys.get_ptr(pi as size_t)[0] == mkey) {
                            if((pi*2u32+1u32) < rlen as u32) {
                                var rs = st.canvas_ranges.get_ptr((pi*2u32) as size_t)[0]
                                var rr = st.canvas_ranges.get_ptr((pi*2u32+1u32) as size_t)[0]
                                var ci = rs
                                while(ci < rr && ci < total) {
                                    var cc = st.list.commands.get_ptr(ci as size_t)[0]
                                    // Canvas paint commands are recorded by a fresh
                                    // Painter with no inherited clip. Stamp the
                                    // marker's clip onto them so canvas content
                                    // inside a ScrollView stays inside the
                                    // viewport instead of spilling over chrome.
                                    // Marker and paint clips live in their own
                                    // command spaces; intersect them in device
                                    // space, then store back in the paint
                                    // command's space. Intersecting raw command
                                    // rects broke Canvas painting when the app
                                    // pushed its own translate/scale transform.
                                    if(mc.has_clip) {
                                        var marker_dev = display_clip_xf(mc.transform, mc.clip)
                                        var dev = marker_dev
                                        if(cc.has_clip) {
                                            var paint_dev = display_clip_xf(cc.transform, cc.clip)
                                            dev = display_rect_intersect(paint_dev, marker_dev, true)
                                        }
                                        cc.clip = display_space_clip(cc.transform, dev)
                                        cc.has_clip = true
                                    }
                                    merged.push(cc); ci=ci+1u32
                                }
                            }
                            break
                        }
                        pi=pi+1u32
                    }
                }
            } else {
                merged.push(mc)
            }
            mi=mi+1u32
        }
        st.list.commands.clear()
        var mj:size_t=0u
        while(mj<merged.size()) {
            st.list.commands.push(merged.get_ptr(mj)[0])
            mj=mj+1u
        }
    }
}

public func display_glyph_count(st : &DisplayState) : u32 { return st.list.glyphs.size() as u32 }
public func display_glyph_x(st : &DisplayState, i : u32) : float {
    if(i as size_t >= st.list.glyphs.size()) { return 0.0f }
    return unsafe(st.list.glyphs.get_ptr(i as size_t)[0].x)
}
public func display_glyph_y(st : &DisplayState, i : u32) : float {
    if(i as size_t >= st.list.glyphs.size()) { return 0.0f }
    return unsafe(st.list.glyphs.get_ptr(i as size_t)[0].y)
}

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

public func display_world_transform(b : &ViewBuilder, layout : &LayoutState, index : u32) : Transform2D {
    if(index == 0u32 || index as size_t >= layout.result.nodes.size()) { return Transform2D.identity() }
    unsafe {
        var n = layout.result.nodes.get_ptr(index as size_t)
        var tr = Transform2D.identity()
        if(n.parent > 0u32 && n.parent < layout.result.nodes.size() as u32) {
            tr = display_world_transform(b, layout, n.parent)
        }
        var id = n.id
        if((id.index() as size_t) < b.node_count_value + 1u32) {
            var vn = b.node_base + (id.index() - 1u32)
            if(vn.meta_index != VIEW_NONE && (vn.meta_index as size_t) < b.metas.size()) {
                var m = b.metas.get_ptr(vn.meta_index as size_t)
                if(m.has_transform) { tr = tr.multiply(m.transform) }
            }
        }
        return tr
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
    st.text_paint.clear()
    st.canvas_markers = 0u32
    st.canvas_marker_keys.clear()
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

// Dashed rounded-rectangle perimeter sampling helpers (used by
// `Painter.dashed_border`). Kept private to the display module.
func dashed_path_push(pts : &mut vector<Point>, cum : &mut vector<float>, p : Point) {
    if(pts.size() > 0u) {
        var prev = pts.at(pts.size() - 1u)
        var dx = p.x - prev.x
        var dy = p.y - prev.y
        var d = sqrt32(dx * dx + dy * dy)
        if(d < 0.00001f) { return }
        cum.push(cum.at(cum.size() - 1u) + d)
    } else {
        cum.push(0.0f)
    }
    pts.push(p)
}

func dashed_round_rect_perimeter(r : Rect, rad : float, pts : &mut vector<Point>, cum : &mut vector<float>) {
    var segs : i32 = 6
    if(rad > 0.0f) {
        var s = rad * 1.5707963f / 2.0f
        if(s < 4.0f) { s = 4.0f }
        if(s > 24.0f) { s = 24.0f }
        segs = s as i32
    }
    // Clockwise from the top edge, matching CSS border painting.
    dashed_path_push(pts, cum, Point.new(r.x + rad, r.y))
    dashed_path_push(pts, cum, Point.new(r.x + r.w - rad, r.y))
    if(rad > 0.0f) {
        var cx = r.x + r.w - rad
        var cy = r.y + rad
        var k = 1
        while(k <= segs) {
            var a = -1.5707963f + ((k as float) / (segs as float)) * 1.5707963f
            dashed_path_push(pts, cum, Point.new(cx + cos32(a) * rad, cy + sin32(a) * rad))
            k = k + 1
        }
    }
    dashed_path_push(pts, cum, Point.new(r.x + r.w, r.y + r.h - rad))
    if(rad > 0.0f) {
        var cx = r.x + r.w - rad
        var cy = r.y + r.h - rad
        var k = 1
        while(k <= segs) {
            var a = ((k as float) / (segs as float)) * 1.5707963f
            dashed_path_push(pts, cum, Point.new(cx + cos32(a) * rad, cy + sin32(a) * rad))
            k = k + 1
        }
    }
    dashed_path_push(pts, cum, Point.new(r.x + rad, r.y + r.h))
    if(rad > 0.0f) {
        var cx = r.x + rad
        var cy = r.y + r.h - rad
        var k = 1
        while(k <= segs) {
            var a = 1.5707963f + ((k as float) / (segs as float)) * 1.5707963f
            dashed_path_push(pts, cum, Point.new(cx + cos32(a) * rad, cy + sin32(a) * rad))
            k = k + 1
        }
    }
    dashed_path_push(pts, cum, Point.new(r.x, r.y + rad))
    if(rad > 0.0f) {
        var cx = r.x + rad
        var cy = r.y + rad
        var k = 1
        while(k <= segs) {
            var a = 3.1415927f + ((k as float) / (segs as float)) * 1.5707963f
            dashed_path_push(pts, cum, Point.new(cx + cos32(a) * rad, cy + sin32(a) * rad))
            k = k + 1
        }
    }
    // Close the loop so the last dash wraps cleanly to the start.
    if(pts.size() > 0u) {
        var first = pts.at(0u)
        dashed_path_push(pts, cum, first)
    }
}

func dashed_point_at(pts : &vector<Point>, cum : &vector<float>, d : float) : Point {
    var i : size_t = 0u
    while(i + 1u < pts.size()) {
        if(d <= cum.at(i + 1u)) {
            var c0 = cum.at(i)
            var c1 = cum.at(i + 1u)
            var span = c1 - c0
            var t = 0.0f
            if(span > 0.000001f) { t = (d - c0) / span }
            var p0 = pts.at(i)
            var p1 = pts.at(i + 1u)
            return Point.new(p0.x + (p1.x - p0.x) * t, p0.y + (p1.y - p0.y) * t)
        }
        i = i + 1u
    }
    return pts.at(pts.size() - 1u)
}

public struct Painter {
    internal var list : *mut ui_internal::DisplayList
    internal var theme_ptr : *Theme
    internal var size_value : Size
    internal var transform : Transform2D
    internal var clip : Rect
    internal var has_clip : bool
    internal var opacity : float
    internal var clip_stack : [16]Rect
    internal var clip_radius_stack : [16]float
    internal var transform_stack : [16]Transform2D
    internal var opacity_stack : [16]float
    internal var clip_count : u32
    internal var transform_count : u32
    internal var opacity_count : u32
    internal var text_ctx : *TextContext
    internal var has_text : bool
    internal var state_ptr : *mut ui_internal::DisplayState

    public func size(&self) : Size { return self.size_value }
    public func theme(&self) : &Theme { unsafe { return &*self.theme_ptr } }
    public func color(&self, t : ColorToken) : Color { unsafe { return self.theme_ptr.color(t) } }

    // Raster applies only the linear part of a command's transform to its clip
    // (see raster_clip_xf), so a command's clip is stored in command space while
    // Painter tracks the authoritative clip in device space. This is the same
    // convention display_build uses for its commands.
    func command_clip(&self) : Rect {
        if(!self.has_clip) { return Rect.zero() }
        return ui_internal::display_space_clip(self.transform, self.clip)
    }
    public func push_clip(&mut self, r : Rect, radius : float) : ClipGuard {
        if(self.clip_count >= 16u32) { return ClipGuard { owner : null, active : false } }
        var shape = r
        self.clip_stack[self.clip_count as size_t] = self.clip
        self.clip_radius_stack[self.clip_count as size_t] = radius
        self.clip_count = self.clip_count + 1u32
        // Place the clip in device space with the full transform in effect at
        // push time (translation included). A later transform must not drag it:
        // a scroll viewport stays put while its content translates underneath.
        r = ui_internal::display_transform_rect(self.transform, r)
        if(self.has_clip) { r = ui_internal::display_rect_intersect(r, self.clip, true) }
        self.clip = r; self.has_clip = true
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.ClipPush)
        c.rect = shape; c.radius = radius; c.clip = self.command_clip(); c.has_clip = true; c.transform = self.transform; c.opacity = self.opacity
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
        c.opacity = group_alpha; c.rect = Rect.new(0.0f,0.0f,self.size_value.width,self.size_value.height); c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip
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
        c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
        return TransformGuard { owner : unsafe(&raw mut self), active : true }
    }
    public func rect(&mut self, r : Rect, color : Color) {
        ui_internal::display_emit_color(self.list, ui_internal::DisplayCommandKind.Rect, r, color, 0.0f, 0.0f, self.transform, self.command_clip(), self.has_clip, self.opacity, Point.zero(), Point.zero())
    }
    public func rounded_rect(&mut self, r : Rect, radius : float, color : Color) {
        ui_internal::display_emit_color(self.list, ui_internal::DisplayCommandKind.RoundedRect, r, color, radius, 0.0f, self.transform, self.command_clip(), self.has_clip, self.opacity, Point.zero(), Point.zero())
    }
    public func border(&mut self, r : Rect, radius : float, width : float, color : Color) {
        ui_internal::display_emit_color(self.list, ui_internal::DisplayCommandKind.Border, r, color, radius, width, self.transform, self.command_clip(), self.has_clip, self.opacity, Point.zero(), Point.zero())
    }
    public func line(&mut self, a : Point, b : Point, width : float, color : Color) {
        ui_internal::display_emit_color(self.list, ui_internal::DisplayCommandKind.Line, Rect.zero(), color, 0.0f, width, self.transform, self.command_clip(), self.has_clip, self.opacity, a, b)
    }
    // Progress ring / arc primitive: a stroked circular arc starting at 12
    // o'clock and sweeping clockwise by `fraction` of a full turn. Fraction is
    // clamped to [0, 1]; the stroke is centered on `radius`, so a caller draws a
    // background ring at the same radius and then the progress arc over it.
    public func progress_arc(&mut self, center : Point, radius : float, thickness : float, fraction : float, color : Color) {
        if(radius <= 0.0f || thickness <= 0.0f) { return }
        var f = fraction
        if(f <= 0.0f) { return }
        if(f > 1.0f) { f = 1.0f }
        var path = Path { commands : vector<PathCommand>(), fill_rule : 0u8 }
        var start = -1.5707963f
        var sweep = f * 6.2831853f
        path.commands.push(PathCommand.MoveTo(Point.new(center.x + cos32(start) * radius, center.y + sin32(start) * radius)))
        // Quarter-turn chunks: ArcTo stays unambiguous (large=false) and a full
        // turn works even though its start and end points coincide.
        var done = 0.0f
        var step = 1.5707963f
        while(done < sweep - 0.00001f) {
            var seg = sweep - done
            if(seg > step) { seg = step }
            var a1 = start + done + seg
            path.commands.push(PathCommand.ArcTo(radius, radius, 0.0f, false, true, Point.new(center.x + cos32(a1) * radius, center.y + sin32(a1) * radius)))
            done = done + seg
        }
        self.path_stroke(&path, thickness, color)
    }
    public func path(&mut self, path : &Path, color : Color) {
        var idx : u32 = 0u32
        unsafe { idx = self.list.paths.size() as u32 }
        var p = Path { commands : vector<PathCommand>(), fill_rule : path.fill_rule }
        var pi : size_t = 0u
        while(pi < path.commands.size()) { p.commands.push(unsafe(path.commands.get_ptr(pi)[0])); pi = pi + 1u }
        unsafe { self.list.paths.push(p) }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Path)
        c.color = color; c.path_index = idx; c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip; c.opacity = self.opacity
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
        c.color=color; c.width=width; c.path_index=idx; c.transform=self.transform; c.clip=self.command_clip(); c.has_clip=self.has_clip; c.opacity=self.opacity
        c.stroke_cap=cap as u8; c.stroke_join=join as u8
        ui_internal::display_emit(self.list,c)
    }

    public func gradient_rounded_rect(&mut self, r : Rect, radius : float, g : Gradient) {
        var idx : u32 = 0u32
        unsafe { idx = self.list.gradients.size() as u32; self.list.gradients.push(g) }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Gradient)
        c.rect = r; c.radius = radius; c.gradient_index = idx
        c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip; c.opacity = self.opacity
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
        c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }

    public func gradient_rect(&mut self, r : Rect, g : Gradient) {
        var idx : u32 = 0u32
        unsafe { idx = self.list.gradients.size() as u32; self.list.gradients.push(g) }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Gradient)
        c.rect = r; c.gradient_index = idx; c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }
    // Blur the already-painted pixels underneath `r` (CSS backdrop-filter:
    // blur(radius)). `radius` is the blur sigma in logical pixels; the
    // rasterizer applies an approximate Gaussian (three box passes). Call
    // before painting a translucent scrim or panel over the same rect.
    public func backdrop_blur(&mut self, r : Rect, radius : float) {
        if(radius <= 0.0f) { return }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.BackdropBlur)
        c.rect = r; c.radius = radius
        c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }
    // Dashed rounded-rectangle border inside `r`, styled like CSS
    // `border: width dashed <color>; border-radius: radius`. `dash` and `gap`
    // are segment lengths in logical pixels (Chromium's 1px dashed pattern is
    // roughly dash 3, gap 2). Dash caps are butt; corners follow the arc.
    public func dashed_border(&mut self, r : Rect, radius : float, width : float, dash : float, gap : float, color : Color) {
        if(r.w <= 0.0f || r.h <= 0.0f || width <= 0.0f) { return }
        var half = width * 0.5f
        var inner = Rect.new(r.x + half, r.y + half, r.w - width, r.h - width)
        if(inner.w <= 0.0f || inner.h <= 0.0f) { return }
        var rad = radius - half
        if(rad < 0.0f) { rad = 0.0f }
        var lim = inner.w * 0.5f
        if(inner.h * 0.5f < lim) { lim = inner.h * 0.5f }
        if(rad > lim) { rad = lim }
        var d = dash
        if(d <= 0.0f) { d = width * 3.0f }
        var g = gap
        if(g < 0.0f) { g = 0.0f }
        if(g <= 0.000001f) {
            self.border(r, radius, width, color)
            return
        }
        var pts = vector<Point>()
        var cum = vector<float>()
        dashed_round_rect_perimeter(inner, rad, &mut pts, &mut cum)
        if(pts.size() < 2u) { return }
        var total = cum.at(cum.size() - 1u)
        if(total <= 0.0f) { return }
        var path = Path { commands : vector<PathCommand>(), fill_rule : 0u8 }
        var period = d + g
        var pos = 0.0f
        while(pos < total) {
            var e = pos + d
            if(e > total) { e = total }
            if(e > pos) {
                path.commands.push(PathCommand.MoveTo(dashed_point_at(&pts, &cum, pos)))
                var i : size_t = 0u
                while(i < cum.size()) {
                    var cd = cum.at(i)
                    if(cd > pos && cd < e) { path.commands.push(PathCommand.LineTo(pts.at(i))) }
                    i = i + 1u
                }
                path.commands.push(PathCommand.LineTo(dashed_point_at(&pts, &cum, e)))
            }
            pos = pos + period
        }
        if(path.commands.size() >= 2u) {
            self.path_stroke_style(&path, width, StrokeCap.Butt, StrokeJoin.Miter, color)
        }
    }
    public func shadow(&mut self, r : Rect, radius : float, s : Shadow) {
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Shadow)
        c.rect = r; c.radius = radius; c.color = s.color; c.p0 = Point { x : s.x, y : s.y }; c.p1 = Point { x : s.blur, y : s.spread }
        c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }
    public func image(&mut self, img : ImageHandle, r : Rect, fit : ImageFit) {
        self.image_ex(img,r,fit,ImageFilter.Nearest,NineSlice.none())
    }
    public func image_ex(&mut self, img : ImageHandle, r : Rect, fit : ImageFit, filter : ImageFilter, ns : NineSlice) {
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Image)
        c.rect = r; c.image = img; c.image_fit = fit; c.image_filter = filter; c.nine_slice = ns
        c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }
    public func text(&mut self, text : string_view, pos : Point, style : TextStyle, color : Color) {
        if(self.state_ptr != null && self.has_text && self.text_ctx != null) {
            var st = self.state_ptr
            var tc = self.text_ctx
            // display_build_text_run pre-transforms glyph positions into device
            // space for non-rotated runs and emits the Text command with an
            // identity transform, so its clip must be the device-space clip.
            // Rotated runs keep a local-space clip because the command carries
            // the rotation transform. This matters when a Canvas Painter has a
            // DPI-scale transform pushed.
            var text_clip = self.command_clip()
            var rotated = absf32(self.transform.m[1]) > 0.0001f || absf32(self.transform.m[2]) > 0.0001f
            if(!rotated) { text_clip = self.clip }
            var _ = ui_internal::display_build_text_run(unsafe(&mut *st), unsafe(&*tc), text, style,
                Rect.new(pos.x, pos.y, 0.0f, 0.0f), 0.0f, color, self.transform,
                text_clip, self.has_clip, self.opacity,
                WrapMode.NoWrap, 1u16, TextOverflow.Clip, TextAlign.Start, Direction.Ltr)
            return
        }
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Text)
        c.p0 = pos; c.text = text; c.text_style = style; c.color = color
        c.transform = self.transform; c.clip = self.command_clip(); c.has_clip = self.has_clip; c.opacity = self.opacity
        ui_internal::display_emit(self.list, c)
    }

    // Measure a string with the same font context the display list uses for
    // painting. Use this before `text()` to centre, right-align, ellipsize, or
    // wrap painted canvas text without guessing glyph widths. `max_width = 0`
    // means unbounded; when no text context is attached the result is a
    // deterministic estimate (0.56 em per byte).
    public func measure_text(&self, text : string_view, style : TextStyle, max_width : float, wrap : WrapMode, max_lines : u16, overflow : TextOverflow) : TextLayoutMetrics {
        var constraints = TextConstraints { max_width : max_width, max_lines : max_lines, wrap : wrap, overflow : overflow, tab_size : style.tab_size, direction : Direction.Ltr }
        if(self.has_text && self.text_ctx != null) {
            return unsafe(self.text_ctx.measure(text, style, constraints))
        }
        return ui_internal::text_measure_fallback(text, style, constraints)
    }

    // Reusable measurement handle for layout helpers that also run in view/update.
    public func metrics(&self) : TextMetrics {
        return TextMetrics { ctx : self.text_ctx, enabled : self.has_text && self.text_ctx != null }
    }

    // Single-line width of `text` in logical pixels.
    public func text_width(&self, text : string_view, style : TextStyle) : float {
        return self.measure_text(text, style, 0.0f, WrapMode.NoWrap, 1u16, TextOverflow.Clip).width
    }

    // Height of one line of `style` (font size times line-height multiplier).
    public func line_height(&self, style : TextStyle) : float {
        return self.measure_text("Ag", style, 0.0f, WrapMode.NoWrap, 1u16, TextOverflow.Clip).height
    }

    internal func pop_clip(&mut self) {
        if(self.clip_count == 0u32) { return }
        self.clip_count = self.clip_count - 1u32
        self.clip = self.clip_stack[self.clip_count as size_t]
        var radius = self.clip_radius_stack[self.clip_count as size_t]
        if(self.clip_count == 0u32) { self.has_clip = false }
        var pop = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.ClipPop)
        pop.radius = radius
        ui_internal::display_emit(self.list, pop)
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
public unsafe func new_painter(list : *mut DisplayList, theme : *Theme, size : Size) : Painter {
    // No implicit clip: the rasterizer already clips to its buffer/tile, and a
    // logical surface clip would be wrong once a DPI-scale transform is pushed
    // (it would shrink to logical size in device space). Canvas bounds are
    // applied by the canvas splice, explicit clips by push_clip.
    return Painter { list : list, theme_ptr : theme, size_value : size,
        transform : Transform2D.identity(), clip : Rect.zero(),
        has_clip : false, opacity : 1.0f, clip_stack : zeroed<[16]Rect>(),
        clip_radius_stack : zeroed<[16]float>(),
        transform_stack : zeroed<[16]Transform2D>(), opacity_stack : zeroed<[16]float>(),
        clip_count : 0u32, transform_count : 0u32, opacity_count : 0u32,
        text_ctx : null, has_text : false, state_ptr : null }
}
// Full painter: owns the DisplayState pointer so `Painter.text` shapes real
// glyphs (with wrapping/ellipsis-free single lines; use measure_text to lay out
// lines) and `measure_text` uses the frame's text context.
public unsafe func new_painter_state(state : *mut DisplayState, theme : *Theme, size : Size, text : *TextContext) : Painter {
    var p = unsafe(ui_internal::new_painter(&raw mut state.list, theme, size))
    p.state_ptr = state
    p.text_ctx = text
    p.has_text = text != null
    return p
}
// Like `new_painter`, but also attaches the frame's text context so
// `Painter.measure_text` / `text_width` return real shaped metrics. The
// context must outlive the painter (the runtime passes its layout context).
public unsafe func new_painter_with_text(list : *mut DisplayList, theme : *Theme, size : Size, text : *TextContext) : Painter {
    var p = unsafe(ui_internal::new_painter(list, theme, size))
    p.text_ctx = text
    p.has_text = text != null
    return p
}
// Deterministic fallback metrics used when a Painter has no text context
// (e.g. semantic helpers that only emit rectangles): 0.56 em per byte and a
// single line height from the style's line-height multiplier.
public func text_measure_fallback(text : string_view, style : TextStyle, constraints : TextConstraints) : TextLayoutMetrics {
    var line_h = style.size * style.line_height
    if(line_h <= 0.0f) { line_h = style.size * 1.2f }
    var width = (text.size() as float) * style.size * 0.56f
    if(constraints.max_width > 0.0f && width > constraints.max_width) { width = constraints.max_width }
    return TextLayoutMetrics { width : width, height : line_h, first_baseline : style.size * 0.8f,
        last_baseline : style.size * 0.8f, line_gap : 0.0f, lines : 1u32, truncated : false,
        cap_height : style.size * 0.7f, x_height : style.size * 0.5f }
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
public unsafe func display_push_test_icon(st : *mut ui_internal::DisplayState, icon : IconId, rect : Rect, color : Color) {
    unsafe {
        if(st == null || icon.index() == 0u32) { return }
        var ip = icon_path_for(icon)
        var idx = st.list.paths.size() as u32
        st.list.paths.push(ip)
        var c = ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Icon)
        c.rect = rect; c.icon = icon; c.path_index = idx; c.color = color
        c.width = ICON_STROKE_WIDTH; c.transform = Transform2D.identity()
        c.clip = Rect.new(0.0f, 0.0f, st.list.viewport.width, st.list.viewport.height)
        c.has_clip = false
        ui_internal::display_emit(&raw mut st.list, c)
    }
}
public unsafe func display_push_test_path(st : *mut ui_internal::DisplayState, path : &Path, width : float, color : Color, tr : Transform2D) {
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

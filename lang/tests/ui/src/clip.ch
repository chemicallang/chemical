// Rounded container clipping regression tests. The CPU rasterizer used to
// treat every clip as an axis-aligned rectangle and ignored the radius on a
// ClipPush, so an oversized child could paint square pixels into a rounded
// corner. These scenes go through the real ViewBuilder/layout/display path
// and assert the final headless ColorBuffer pixels.
using std::Option;
using std::Result;
using std::string;
using std::vector;
using ui_internal::DisplayState;
using ui_internal::ColorBuffer;
using ui_internal::Rasterizer;
using ui_internal::raster_pixel;
using ui_internal::new_view_builder;
using ui_internal::view_root;
using ui_internal::new_layout_state;
using ui_internal::new_layout_context;
using ui_internal::layout_run;
using ui_internal::display_build;
using ui_internal::empty_text_context;

public namespace clip_tests {

func fail(name : *char) : bool {
    unsafe { printf("clip FAIL %s\n", name) }
    return false
}

func same_rgb(c : Color, r : u8, g : u8, b : u8) : bool {
    return c.r == r && c.g == g && c.b == b && c.a == 255u8
}

// nested=false: rounded overflow container directly owns the oversized child.
// nested=true:  outer rounded clip -> inner rectangular overflow clip -> child.
// The second form pins ancestor rounded-clip propagation through the merged
// overflow/clip snapshot.
func rounded_scene(nested : bool) : DisplayState {
    var b = new_view_builder(64u32, 100.0f, 100.0f)
    var root = view_root(&b)
    var root_style = Style.new().width(Dim.Fill()).height(Dim.Fill()).background_color(Color.rgba(255u8, 255u8, 255u8, 255u8))
    b.style(root, root_style)

    var outer_style = Style.new().width(Dim.Px(100.0f)).height(Dim.Px(100.0f)).radius_px(24.0f).background_color(Color.rgba(30u8, 110u8, 220u8, 255u8)).clip(true).overflow(Overflow.Clip)
    var outer = b.row(key_of("clip.outer", 4101u64), outer_style)
    b.child(root, outer)

    var child_parent = outer
    if(nested) {
        var inner_style = Style.new().width(Dim.Px(100.0f)).height(Dim.Px(60.0f)).clip(true).overflow(Overflow.Clip)
        var inner = b.row(key_of("clip.inner", 4102u64), inner_style)
        b.child(outer, inner)
        child_parent = inner
    }

    var child_style = Style.new().width(Dim.Px(120.0f)).height(Dim.Px(120.0f)).background_color(Color.rgba(230u8, 30u8, 30u8, 255u8))
    var child = b.row(key_of("clip.child", 4103u64), child_style)
    b.child(child_parent, child)

    var theme = Theme.light()
    var ctx = new_layout_context(empty_text_context(), 100.0f, 100.0f)
    var ls = new_layout_state(64u32)
    var _ = layout_run(&mut ls, &b, &ctx, &theme)
    var ds = DisplayState.new(128u32)
    var _n = display_build(&mut ds, &b, &ls, &theme, &empty_text_context(), Size.new(100.0f, 100.0f))
    return ds
}

func assert_scene(ds : &DisplayState, label : *char) : bool {
    var buf = ColorBuffer.new(100u32, 100u32)
    var r = unsafe(Rasterizer.new(&raw mut buf))
    var st = r.render(&ds.list)
    if(st.drawn == 0u32) { return fail("clip-no-draw") }

    // Local (2,2) is only a few pixels diagonally into the corner bounding box
    // but is outside the r=24 arc. A square clip/bleed leaves the opaque red
    // child here; correct clipping reveals the white root outside the shape.
    var corner = raster_pixel(&buf, 2u32, 2u32)
    if(!same_rgb(corner, 255u8, 255u8, 255u8)) {
        unsafe { printf("%s corner=%u,%u,%u,%u\n", label, corner.r as int, corner.g as int, corner.b as int, corner.a as int) }
        return fail("rounded-corner-bleed")
    }

    // Local (12,12) is safely inside both the outer rounded arc and the inner
    // rectangular clip, so the oversized red child must still paint.
    var inside = raster_pixel(&buf, 12u32, 12u32)
    if(!same_rgb(inside, 230u8, 30u8, 30u8)) {
        unsafe { printf("%s inside=%u,%u,%u,%u\n", label, inside.r as int, inside.g as int, inside.b as int, inside.a as int) }
        return fail("rounded-interior-missing")
    }
    return true
}

func rounded_container_clips_child() : bool {
    var ds = rounded_scene(false)
    return assert_scene(&ds, "clip direct")
}

func ancestor_rounded_clip_propagates() : bool {
    var ds = rounded_scene(true)
    return assert_scene(&ds, "clip nested")
}

public func run() : bool {
    if(!rounded_container_clips_child()) { return false }
    if(!ancestor_rounded_clip_propagates()) { return false }
    return true
}

} // namespace clip_tests

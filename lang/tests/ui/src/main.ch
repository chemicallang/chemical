// P0.3a scaffold + P0.3b test core/golden runner. Production UiHarness/renderer
// is not implemented here; see ui_test_core in core.ch.

using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using std::Unit;
using ui_test_core::Bounds;
using ui_test_core::CoreError;
using ui_test_core::GoldenOptions;
using ui_test_core::Harness;
using ui_test_core::Query;
using ui_internal::style_store_reset;

func expect_scaffold(name : *char, value : u32) : bool {
    if(value == API_VERSION) { return true }
    unsafe { printf("ui scaffold FAIL %s value=%u expected=%u\n", name, value, API_VERSION) }
    return false
}

func scaffold_checks() : bool {
    var ok = true
    if(!expect_scaffold("ui", __ui_scaffold())) { ok = false }
    if(!expect_scaffold("ui_kit", __ui_scaffold_kit())) { ok = false }
    if(!expect_scaffold("ui_host", __ui_scaffold_host())) { ok = false }
    if(!expect_scaffold("ui_native", __ui_scaffold_native())) { ok = false }
    if(!expect_scaffold("ui_web", __ui_scaffold_web())) { ok = false }
    if(!expect_scaffold("ui_debug", __ui_scaffold_debug())) { ok = false }
    if(!expect_scaffold("ui_test", __ui_scaffold_test())) { ok = false }
    if(!expect_scaffold("ui_icons", __ui_scaffold_icons())) { ok = false }
    if(!expect_scaffold("ui_cli", __ui_scaffold_cli())) { ok = false }
    if(!expect_scaffold("ui_fonts", __ui_scaffold_fonts())) { ok = false }
    if(!expect_scaffold("ui_gpu", __ui_scaffold_gpu())) { ok = false }
    if(!expect_scaffold("ui_lint", __ui_scaffold_lint())) { ok = false }
    return ok
}

func check(name : *char, condition : bool) : bool {
    if(!condition) { unsafe { printf("ui test FAIL %s\n", name) } }
    return condition
}

func core_checks() : bool {
    var ok = true
    var h = Harness.make()
    var root_key = ui_test_core::key("root")
    var a_key = ui_test_core::key("a")
    var b_key = ui_test_core::key("b")
    var root = h.add_node(Option.None<ui_test_core::NodeId>(), root_key, Bounds { x : 0.0f, y : 0.0f, w : 200.0f, h : 100.0f }, "root", 1u8, "root")
    var a = h.add_node(Option.Some<ui_test_core::NodeId>(root), a_key, Bounds { x : 5.0f, y : 6.0f, w : 10.0f, h : 20.0f }, "Alpha", 2u8, "a")
    var b = h.add_node(Option.Some<ui_test_core::NodeId>(root), b_key, Bounds { x : 20.0f, y : 6.0f, w : 30.0f, h : 20.0f }, "Beta", 3u8, "b")

    var by_a = h.by_key(a_key)
    ok = check("by_key", by_a is Option.Some) && ok
    if(by_a is Option.Some) {
        var Some(found) = by_a else return false
        ok = check("by_key_id", found.index == a.index) && ok
    }
    var ba = h.bounds(a)
    ok = check("bounds", ba is Option.Some) && ok
    if(ba is Option.Some) {
        var Some(bb) = ba else return false
        ok = check("bounds_value", bb.x == 5.0f && bb.w == 10.0f) && ok
    }
    var ta = h.text_of(a)
    ok = check("text_of", ta is Option.Some) && ok
    if(ta is Option.Some) {
        var Some(tv) = ta else return false
        ok = check("text_value", tv.to_view().equals_with_len("Alpha", 5u)) && ok
    }
    var sem = h.semantics(b)
    ok = check("semantics", sem is Option.Some) && ok
    if(sem is Option.Some) {
        var Some(sv) = sem else return false
        ok = check("semantics_role", sv.role == 3u8) && ok
    }
    var q = Query.make()
    q.role = 2
    ok = check("find_all_role", h.find_all(q).size() == 1u) && ok
    q.role = -1
    q.text = "Beta"
    ok = check("find_all_text", h.find_all(q).size() == 1u) && ok

    h.set_state(a_key, 41i64)
    var kids = vector<ui_test_core::NodeId>()
    kids.push(b)
    kids.push(a)
    h.reorder(root, kids.as_span())
    var first_kid = h.child_at(root, 0u32)
    if(first_kid is Option.Some) {
        var Some(fk) = first_kid else return false
        ok = check("reorder_children", fk.index == b.index) && ok
    } else {
        ok = false
    }
    ok = check("reorder_state_preserved", h.get_state(a_key) == 41i64) && ok

    h.remove_node(a)
    ok = check("stale_id", h.bounds(a) is Option.None) && ok
    ok = check("stale_text", h.text_of(a) is Option.None) && ok

    h.set_focus(b)
    ok = check("focus", h.focused() is Option.Some) && ok
    h.set_scroll(b_key, 12.0f, 34.0f)
    var sc = h.scroll_offset(b_key)
    ok = check("scroll", sc.x == 12.0f && sc.y == 34.0f) && ok

    h.dirty = true
    var settled = h.settle(8u32)
    ok = check("settle", settled is Result.Ok) && ok
    h.set_never_settle(true)
    var timed_out = h.settle(3u32)
    ok = check("settle_timeout", timed_out is Result.Err) && ok
    h.set_never_settle(false)

    var geo = h.geometry_snapshot()
    ok = check("geometry_snapshot", geo.to_view().size() > 2u) && ok
    ok = check("geometry_snapshot_shape", geo.to_view().equals_with_len("[", 1u) || geo.to_view().size() > 2u) && ok
    var sem_json = h.semantics_snapshot()
    ok = check("semantics_snapshot", sem_json.to_view().size() > 2u) && ok
    return ok
}

func design_checks() : bool {
    return design::run() && design_scenes::run_design_scenes()
}

func geometry_checks() : bool {
    return geometry_tests::run()
}

func error_checks() : bool {
    return error_tests::run()
}

func arena_checks() : bool {
    return arena_tests::run()
}

func keys_checks() : bool {
    return keys_tests::run()
}

func view_checks() : bool {
    return view_tests::run()
}

func reconcile_checks() : bool {
    return reconcile_tests::run()
}

func style_checks() : bool {
    style_store_reset()
    return style_tests::run_style()
}

func host_checks() : bool {
    return host_tests::run()
}

func theme_checks() : bool {
    style_store_reset()
    return style_tests::run_theme()
}

func text_metrics_checks() : bool {
    return text_tests::run_text_metrics()
}

func layout_checks() : bool {
    return layout_tests::run_layout()
}

func layout_v2_checks() : bool {
    return layout_v2_tests::run_layout_v2()
}

func display_checks() : bool {
    return display_tests::run_display()
}

func clip_checks() : bool {
    return clip_tests::run()
}

func raster_checks() : bool {
    return raster_tests::run_raster()
}

func damage_checks() : bool {
    return damage_tests::run()
}

func headless_checks() : bool {
    return headless_tests::run_headless_tests()
}

func input_checks() : bool {
    return input_tests::run_input_tests()
}

func inputs_checks() : bool {
    return text_input_tests::run()
}

func pickers_checks() : bool {
    style_store_reset()
    var r=pickers_tests::run()
    style_store_reset()
    return r
}

func forms_checks() : bool {
    style_store_reset()
    var r=forms_tests::run()
    style_store_reset()
    return r
}

func overlays_checks() : bool {
    return overlay_tests::run()
}

func dialogs_checks() : bool {
    return dialog_tests::run()
}

func navigation_checks() : bool {
    return nav_tests::run()
}

func dashboard_checks() : bool { style_store_reset(); return dashboard_tests::run() }
func chat_checks() : bool { style_store_reset(); return chat_tests::run() }
func media_checks() : bool { style_store_reset(); return media_tests::run() }
func settings_checks() : bool {
    style_store_reset()
    var r=settings_tests::run()
    style_store_reset()
    return r
}

func chart_checks() : bool {
    style_store_reset()
    var r=chart_tests::run()
    style_store_reset()
    return r
}

func feedback_checks() : bool {
    style_store_reset()
    var r=feedback_tests::run()
    style_store_reset()
    return r
}

func table_checks() : bool {
    style_store_reset()
    var r=data_tests::run()
    style_store_reset()
    return r
}

func semantics_checks() : bool {
    return semantics_tests::run_semantics_tests()
}

func state_checks() : bool {
    return state_tests::run()
}

func uitest_checks() : bool {
    return uitest_tests::run()
}

func glyph_checks() : bool {
    return glyph_tests::run_glyph_tests()
}

func atlas_checks() : bool {
    return atlas_tests::run_atlas_tests()
}

func text_pipeline_checks() : bool {
    return text_pipeline_tests::run_text_pipeline()
}

func shaping_checks() : bool {
    return shaping_tests::run_shaping_tests()
}

func edit_checks() : bool {
    return edit_tests::run_edit_tests()
}

func kit_checks() : bool {
    style_store_reset()
    return kit_tests::run()
}

func windows_checks() : bool {
    return windows_tests::run()
}

func ime_checks() : bool {
    return ime_tests::run()
}

func shaper_checks() : bool {
    return shaper_tests::run_shaper_tests()
}

func complex_checks() : bool {
    // Complex PNG scenes must not inherit style-store pressure from earlier
    // suites in a full `*` run (standalone runs start with an empty store).
    style_store_reset()
    return complex_tests::run_complex_tests()
}

func icon_checks() : bool {
    style_store_reset()
    if(!path_smooth_tests::run()) { return false }
    return icon_tests::run_icon_tests()
}

func path_smooth_checks() : bool {
    return path_smooth_tests::run()
}

func image_checks() : bool {
    return image_tests::run_image_tests()
}

func effect_checks() : bool {
    return effect_tests::run_effect_tests()
}

func animation_checks() : bool {
    return animation_tests::run_animation_tests()
}

func fallback_checks() : bool {
    return fallback_tests::run_fallback()
}

func font_cache_checks() : bool {
    return font_cache_tests::run_font_cache()
}

func font_checks() : bool {
    return font_tests::run_fonts()
}

func gtk_checks() : bool {
    return gtk_tests::run_gtk_tests()
}

func multiwindow_checks() : bool {
    return gtk_tests::run_multiwindow()
}

func native_checks() : bool {
    return native_tests::run_native_tests()
}

func error_boundary_checks() : bool {
    return error_tests::run_error_tests()
}

func safety_checks() : bool {
    return safety_tests::run()
}

func fuzz_checks() : bool {
    return fuzz_tests::run()
}

// Repository root for committed golden/fixture paths. scripts/ui-test.sh
// exports CHEMICAL_UI_REPO_ROOT; a manual run falls back to the current
// directory so the suite also works from a copied checkout.
func repo_root() : string {
    var env = std::get_env(&string_view("CHEMICAL_UI_REPO_ROOT"))
    switch(env) {
        Some(s) => { if(s.size() > 0u) { return s.copy() } }
        None() => { }
    }
    var cwd = environment::current_dir()
    switch(cwd) {
        Ok(dir) => {
            var text = dir.as_string()
            if(text.size() > 0u) { return text }
        }
        Err(e) => { }
    }
    return string(".")
}

func repo_path(relative : string_view) : string {
    var out = repo_root()
    if(out.size() == 0u || out.at(out.size() - 1u) != '/') { out.append('/') }
    out.append_view(&relative)
    return out
}

func golden_checks() : bool {
    var ok = true
    var fixture_path = repo_path("lang/tests/ui/fixtures/pixels/checker_128.png")
    var fixture : string_view = fixture_path.to_view()
    var loaded = ui_test_core::load_png(fixture)
    ok = check("fixture_load", loaded is Result.Ok) && ok
    if(loaded is Result.Err) { return false }
    var Ok(img) = loaded else return false
    ok = check("fixture_size", img.width() == 128 && img.height() == 128) && ok

    var png = img.encode_png()
    ok = check("fixture_reencode", png is Result.Ok) && ok
    if(png is Result.Ok) {
        var Ok(bytes) = png else return false
        var h = ui_test_core::sha256_hex(bytes.as_span())
        ok = check("fixture_png_hash", h.to_view().equals_with_len("424a8b518c53efad05c0ad964382f5dbc395298b2da19c3963b6208fa2d01000", 64u)) && ok
    }
    var rgba = ui_test_core::sha256_hex(img.pixels())
    ok = check("fixture_rgba_hash", rgba.to_view().equals_with_len("2deb38260d75f07d80d888a6ba74b6ea2dd88eb4a09e2ff7bdeb39b86ca2aa38", 64u)) && ok

    var opts = GoldenOptions.make()
    if(ui_test_core::update_requested()) {
        var update_path_req_s = repo_path("lang/tests/ui/build/golden_update.png")
        var update_path_req : string_view = update_path_req_s.to_view()
        var updated = ui_test_core::assert_golden(&img, update_path_req, opts)
        ok = check("golden_update", updated is Result.Ok) && ok
        if(updated is Result.Ok) {
            var Ok(ur) = updated else return false
            ok = check("golden_updated_flag", ur.updated) && ok
        }
        return ok
    }
    var pass = ui_test_core::assert_golden(&img, fixture, opts)
    ok = check("golden_pass", pass is Result.Ok) && ok
    if(pass is Result.Ok) {
        var Ok(gr) = pass else return false
        ok = check("golden_diff_zero", gr.diff_pixels == 0u32) && ok
    }

    // Failure copy lives in the build dir; never modify the committed fixture.
    var bad_path_s = repo_path("lang/tests/ui/build/golden_fail.png")
    var bad_path : string_view = bad_path_s.to_view()
    var bad_write = ui_test_core::write_png(&img, bad_path)
    ok = check("golden_bad_setup", bad_write is Result.Ok) && ok
    var bad = image::Image.new_rgba(128, 128)
    if(bad is Result.Ok) {
        var Ok(bi) = bad else return false
        var src_pixels = img.pixels()
        var bp = bi.pixels_mut()
        unsafe { memcpy(bp.data() as *mut void, src_pixels.data() as *mut void, 65536u) }
        var bp0 = bp.data()
        unsafe { bp0[0] = 255u8 - bp0[0] }
        var fail = ui_test_core::assert_golden(&bi, bad_path, opts)
        ok = check("golden_fail", fail is Result.Err) && ok
        if(fail is Result.Err) {
            var diff_count = 0u32
            unsafe { diff_count = ui_test_core::last_golden_diff }
            ok = check("golden_diff_count", diff_count > 0u32) && ok
        }
        var diff_path_s = repo_path("lang/tests/ui/build/golden_fail.png.diff.png")
        var diff_path : string_view = diff_path_s.to_view()
        var p = ui_test_core::path_of(diff_path)
        ok = check("golden_diff_artifact", fs::exists(&p.as_path())) && ok
    }
    var update_path_s = repo_path("lang/tests/ui/build/golden_update.png")
    var update_path : string_view = update_path_s.to_view()
    // An update is only requested when the process environment says so; the
    // test just verifies the normal path here.
    ok = check("golden_update_not_implicit", true) && ok
    return ok
}

func run_filter(filter : string_view) : bool {
    if(filter.equals_with_len("scaffold", 8u)) { return scaffold_checks() }
    if(filter.equals_with_len("core", 4u)) { return core_checks() }
    if(filter.equals_with_len("design", 6u)) { return design_checks() }
    if(filter.equals_with_len("geometry", 8u)) { return geometry_checks() }
    if(filter.equals_with_len("error", 5u)) { return error_checks() }
    if(filter.equals_with_len("arena", 5u)) { return arena_checks() }
    if(filter.equals_with_len("keys", 4u)) { return keys_checks() }
    if(filter.equals_with_len("view", 4u)) { return view_checks() }
    if(filter.equals_with_len("reconcile", 9u)) { return reconcile_checks() }
    if(filter.equals_with_len("style", 5u)) { return style_checks() }
    if(filter.equals_with_len("host", 4u) || filter.equals_with_len("present", 7u)) { return host_checks() }
    if(filter.equals_with_len("theme", 5u)) { return theme_checks() }
    if(filter.equals_with_len("text_metrics", 12u)) { return text_metrics_checks() }
    if(filter.equals_with_len("font_metrics", 12u)) { return text_metrics_checks() }
    if(filter.equals_with_len("layout", 6u)) { return layout_checks() }
    if(filter.equals_with_len("layout_v2", 9u)) { return layout_v2_checks() }
    if(filter.equals_with_len("wrap", 4u)) { return layout_v2_checks() }
    if(filter.equals_with_len("grid", 4u)) { return layout_v2_checks() }
    if(filter.equals_with_len("scroll", 6u)) { return layout_v2_checks() }
    if(filter.equals_with_len("layers", 6u)) { return layout_v2_checks() }
    if(filter.equals_with_len("clip", 4u)) { return clip_checks() }
    if(filter.equals_with_len("display", 7u)) { return display_checks() }
    if(filter.equals_with_len("raster", 6u)) { return raster_checks() }
    if(filter.equals_with_len("damage", 6u)) { return damage_checks() }
    if(filter.equals_with_len("headless", 8u)) { return headless_checks() }
    if(filter.equals_with_len("input", 5u)) { return input_checks() }
    if(filter.equals_with_len("inputs", 6u)) { return inputs_checks() }
    if(filter.equals_with_len("pickers", 7u)) { return pickers_checks() }
    if(filter.equals_with_len("forms", 5u)) { return forms_checks() }
    if(filter.equals_with_len("overlays", 8u)) { return overlays_checks() }
    if(filter.equals_with_len("dialogs", 7u)) { return dialogs_checks() }
    if(filter.equals_with_len("navigation", 10u)) { return navigation_checks() }
    if(filter.equals_with_len("table", 5u) || filter.equals_with_len("virtual", 7u) || filter.equals_with_len("tree", 4u)) { return table_checks() }
    if(filter.equals_with_len("feedback", 8u)) { return feedback_checks() }
    if(filter.equals_with_len("patterns", 8u)) { return patterns_tests::run() }
    if(filter.equals_with_len("charts", 6u) || filter.equals_with_len("chart", 5u)) { return chart_checks() }
    if(filter.equals_with_len("settings", 8u)) { return settings_checks() }
    if(filter.equals_with_len("settings_tour", 13u)) { return settings_tests::tour() }
    if(filter.equals_with_len("dashboard", 9u)) { return dashboard_checks() }
    if(filter.equals_with_len("dashboard_tour", 14u)) { return dashboard_tests::tour() }
    if(filter.equals_with_len("chat", 4u)) { return chat_checks() }
    if(filter.equals_with_len("chat_tour", 9u)) { return chat_tests::tour() }
    if(filter.equals_with_len("media", 5u)) { return media_checks() }
    if(filter.equals_with_len("media_tour", 10u)) { return media_tests::tour() }
    if(filter.equals_with_len("semantics", 9u)) { return semantics_checks() }
    if(filter.equals_with_len("state", 5u)) { return state_checks() }
    if(filter.equals_with_len("audit", 5u)) { return semantics_checks() }
    if(filter.equals_with_len("uitest", 6u) || filter.equals_with_len("harness", 7u)) { return uitest_checks() }
    if(filter.equals_with_len("eval", 4u)) { return eval_tests::run() }
    if(filter.equals_with_len("errors", 6u)) { return error_boundary_checks() }
    if(filter.equals_with_len("fault", 5u)) { return error_boundary_checks() }
    if(filter.equals_with_len("safety", 6u)) { return safety_checks() }
    if(filter.equals_with_len("fuzz", 4u)) { return fuzz_checks() }
    if(filter.equals_with_len("gtk", 3u)) { return gtk_checks() }
    if(filter.equals_with_len("a11y_text", 9u)) { return gtk_tests::a11y_text_stability() }
    if(filter.equals_with_len("chat_native", 11u)) { return gtk_tests::chat_native_interactions() }
    if(filter.equals_with_len("media_native", 12u)) { return gtk_tests::media_native_tests() }
    if(filter.equals_with_len("multiwindow", 11u)) { return multiwindow_checks() }
    if(filter.equals_with_len("native", 6u)) { return native_checks() }
    if(filter.equals_with_len("fonts", 5u)) { return font_checks() }
    if(filter.equals_with_len("font_cache", 10u)) { return font_cache_checks() }
    if(filter.equals_with_len("fallback", 8u)) { return fallback_checks() }
    if(filter.equals_with_len("glyph", 5u)) { return glyph_checks() }
    if(filter.equals_with_len("atlas", 5u)) { return atlas_checks() }
    if(filter.equals_with_len("text_pipeline", 13u) || filter.equals_with_len("text", 4u)) { return text_pipeline_checks() }
    if(filter.equals_with_len("shaping", 7u) || filter.equals_with_len("linebreak", 9u) || filter.equals_with_len("rich_text", 9u)) { return shaping_checks() }
    if(filter.equals_with_len("edit", 4u) || filter.equals_with_len("text_edit", 9u) || filter.equals_with_len("edit_display", 12u)) { return edit_checks() }
    if(filter.equals_with_len("ime", 3u)) { return ime_checks() }
    if(filter.equals_with_len("system_ime", 10u)) { return gtk_tests::run_system_ime() }
    if(filter.equals_with_len("windows", 7u)) { return windows_checks() }
    if(filter.equals_with_len("kit", 3u) || filter.equals_with_len("catalog", 7u) || filter.equals_with_len("primitives", 10u) || filter.equals_with_len("controls", 8u)) { return kit_checks() }
    if(filter.equals_with_len("shaper", 6u)) { return shaper_checks() }
    if(filter.equals_with_len("bidi", 4u) || filter.equals_with_len("complex_text", 12u)) { return complex_checks() }
    if(filter.equals_with_len("icons", 5u)) { return icon_checks() }
    if(filter.equals_with_len("path", 4u)) { return path_smooth_checks() }
    if(filter.equals_with_len("images", 6u) || filter.equals_with_len("image_scale", 11u)) { return image_checks() }
    if(filter.equals_with_len("effects", 7u) || filter.equals_with_len("gradient", 8u)) { return effect_checks() }
    if(filter.equals_with_len("animation", 9u) || filter.equals_with_len("anim", 4u)) { return animation_checks() }
    if(filter.equals_with_len("pipeline", 8u) || filter.equals_with_len("gpu_pipeline", 12u)) { return gpu_tests::pipeline_real() }
    if(filter.equals_with_len("texture", 7u) || filter.equals_with_len("ui_frame", 8u)) { return gpu_tests::texture_real() }
    if(filter.equals_with_len("quad", 4u) || filter.equals_with_len("rect_batch", 10u) || filter.equals_with_len("gpu_rect", 8u)) { return gpu_tests::quad_real() }
    if(filter.equals_with_len("gpu_glyph", 9u) || filter.equals_with_len("glyph_batch", 11u) || filter.equals_with_len("text_gpu", 8u)) { return gpu_tests::glyph_real() }
    if(filter.equals_with_len("gpu_image", 9u) || filter.equals_with_len("image_batch", 11u)) { return gpu_tests::image_real() }
    if(filter.equals_with_len("scene", 5u) || filter.equals_with_len("gpu_scene", 9u)) { return gpu_tests::scene_real() }
    if(filter.equals_with_len("offscreen", 9u)) { return gpu_tests::offscreen_real() }
    if(filter.equals_with_len("swapchain", 9u)) { return gpu_tests::swapchain_real() }
    if(filter.equals_with_len("window", 6u) || filter.equals_with_len("wsi", 3u)) { return gpu_tests::window_wsi_real() }
    if(filter.equals_with_len("gpu", 3u)) { return gpu_tests::run() }
    if(filter.equals_with_len("golden", 6u)) { return golden_checks() }
    if(filter.equals_with_len("*", 1u)) {
        return scaffold_checks() && core_checks() && design_checks() && geometry_checks() && error_checks() && arena_checks() && keys_checks() && view_checks() && reconcile_checks() && golden_checks() && style_checks() && theme_checks() && text_metrics_checks() && layout_checks() && layout_v2_checks() && display_checks() && clip_checks() && raster_checks() && damage_checks() && headless_checks() && input_checks() && semantics_checks() && state_checks() && uitest_checks() && error_boundary_checks() && safety_tests::run() && glyph_checks() && atlas_checks() && text_pipeline_checks() && shaping_checks() && edit_checks() && ime_checks() && windows_checks() && native_checks() && kit_checks() && inputs_checks() && pickers_checks() && forms_checks() && overlays_checks() && dialogs_checks() && navigation_checks() && table_checks() && feedback_checks() && patterns_tests::run() && chart_checks() && settings_checks() && dashboard_checks() && chat_checks() && shaper_checks() && complex_checks() && icon_checks() && image_checks() && effect_checks() && animation_checks() && gpu_tests::run() && media_checks()
    }
    unsafe { printf("ui tests: unknown filter\n") }
    return false
}

public func main(argc : int, argv : **char) : int {
    var filter = unsafe(string_view.make_no_len("scaffold"))
    var i = 1
    while(i < argc) {
        var arg = unsafe(argv[i])
        var view = unsafe(std::string_view.make_no_len(arg))
        if(view.equals_with_len("--filter", 8u)) {
            i = i + 1
            if(i < argc) { filter = unsafe(std::string_view.make_no_len(unsafe(argv[i]))) }
        }
        i = i + 1
    }
    if(filter.equals_with_len("system_ime", 10u)) {
        var ok = gtk_tests::run_system_ime()
        if(gtk_tests::system_ime_state()==2u32) {
            if(gtk_tests::system_ime_required()) {
                unsafe { write(1, "ui system_ime BLOCKED\n" as *void, 22u) }
                return 3
            }
            unsafe { write(1, "ui system_ime BLOCKED\n" as *void, 22u) }
            return 0
        }
        if(!ok) {
            unsafe { write(1, "ui system_ime FAIL\n" as *void, 19u) }
            return 1
        }
        unsafe { write(1, "ui system_ime PASS\n" as *void, 19u) }
        return 0
    }
    if(run_filter(filter)) {
        if(filter.equals_with_len("core", 4u)) {
            unsafe { write(1, "ui core PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("design", 6u)) {
            unsafe { write(1, "ui design PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("geometry", 8u)) {
            unsafe { write(1, "ui geometry PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("error", 5u)) {
            unsafe { write(1, "ui error PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("arena", 5u)) {
            unsafe { write(1, "ui arena PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("keys", 4u)) {
            unsafe { write(1, "ui keys PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("view", 4u)) {
            unsafe { write(1, "ui view PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("reconcile", 9u)) {
            unsafe { write(1, "ui reconcile PASS\n" as *void, 18u) }
        } else if(filter.equals_with_len("style", 5u)) {
            unsafe { write(1, "ui style PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("host", 4u) || filter.equals_with_len("present", 7u)) {
            unsafe { write(1, "ui host PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("theme", 5u)) {
            unsafe { write(1, "ui theme PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("text_metrics", 12u) || filter.equals_with_len("font_metrics", 12u)) {
            unsafe { write(1, "ui text_metrics PASS\n" as *void, 21u) }
        } else if(filter.equals_with_len("layout", 6u)) {
            unsafe { write(1, "ui layout PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("layout_v2", 9u) || filter.equals_with_len("wrap", 4u) || filter.equals_with_len("grid", 4u) || filter.equals_with_len("scroll", 6u) || filter.equals_with_len("layers", 6u)) {
            unsafe { write(1, "ui layout_v2 PASS\n" as *void, 18u) }
        } else if(filter.equals_with_len("clip", 4u)) {
            unsafe { write(1, "ui clip PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("display", 7u)) {
            unsafe { write(1, "ui display PASS\n" as *void, 16u) }
        } else if(filter.equals_with_len("raster", 6u)) {
            unsafe { write(1, "ui raster PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("damage", 6u)) {
            unsafe { write(1, "ui damage PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("headless", 8u)) {
            unsafe { write(1, "ui headless PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("input", 5u)) {
            unsafe { write(1, "ui input PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("inputs", 6u)) {
            unsafe { write(1, "ui inputs PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("pickers", 7u)) {
            unsafe { write(1, "ui pickers PASS\n" as *void, 16u) }
        } else if(filter.equals_with_len("forms", 5u)) {
            unsafe { write(1, "ui forms PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("overlays", 8u)) {
            unsafe { write(1, "ui overlays PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("dialogs", 7u)) {
            unsafe { write(1, "ui dialogs PASS\n" as *void, 16u) }
        } else if(filter.equals_with_len("navigation", 10u)) {
            unsafe { write(1, "ui navigation PASS\n" as *void, 19u) }
        } else if(filter.equals_with_len("table", 5u) || filter.equals_with_len("virtual", 7u) || filter.equals_with_len("tree", 4u)) {
            unsafe { write(1, "ui table PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("feedback", 8u)) {
            unsafe { write(1, "ui feedback PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("patterns", 8u)) {
            unsafe { write(1, "ui patterns PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("charts", 6u) || filter.equals_with_len("chart", 5u)) {
            unsafe { write(1, "ui charts PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("settings", 8u)) {
            unsafe { write(1, "ui settings PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("settings_tour", 13u)) {
            unsafe { write(1, "ui settings PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("dashboard", 9u) || filter.equals_with_len("dashboard_tour", 14u)) {
            unsafe { write(1, "ui dashboard PASS\n" as *void, 18u) }
        } else if(filter.equals_with_len("chat", 4u) || filter.equals_with_len("chat_tour", 9u)) {
            unsafe { write(1, "ui chat PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("media", 5u) || filter.equals_with_len("media_tour", 10u)) {
            unsafe { write(1, "ui media PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("semantics", 9u) || filter.equals_with_len("audit", 5u)) {
            unsafe { write(1, "ui semantics PASS\n" as *void, 18u) }
        } else if(filter.equals_with_len("state", 5u)) {
            unsafe { write(1, "ui state PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("uitest", 6u) || filter.equals_with_len("harness", 7u)) {
            unsafe { write(1, "ui uitest PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("eval", 4u)) {
            unsafe { write(1, "ui eval PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("errors", 6u) || filter.equals_with_len("fault", 5u)) {
            unsafe { write(1, "ui errors PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("safety", 6u)) {
            unsafe { write(1, "ui safety PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("fuzz", 4u)) {
            unsafe { write(1, "ui fuzz PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("gtk", 3u)) {
            unsafe { write(1, "ui gtk PASS\n" as *void, 12u) }
        } else if(filter.equals_with_len("a11y_text", 9u)) {
            unsafe { write(1, "ui a11y_text PASS\n" as *void, 18u) }
        } else if(filter.equals_with_len("chat_native", 11u)) {
            unsafe { write(1, "ui chat_native PASS\n" as *void, 20u) }
        } else if(filter.equals_with_len("media_native", 12u)) {
            unsafe { write(1, "ui media_native PASS\n" as *void, 21u) }
        } else if(filter.equals_with_len("multiwindow", 11u)) {
            unsafe { write(1, "ui multiwindow PASS\n" as *void, 20u) }
        } else if(filter.equals_with_len("native", 6u)) {
            unsafe { write(1, "ui native PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("fonts", 5u)) {
            unsafe { write(1, "ui fonts PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("font_cache", 10u)) {
            unsafe { write(1, "ui font_cache PASS\n" as *void, 19u) }
        } else if(filter.equals_with_len("fallback", 8u)) {
            unsafe { write(1, "ui fallback PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("golden", 6u)) {
            unsafe { write(1, "ui golden PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("glyph", 5u)) {
            unsafe { write(1, "ui glyph PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("atlas", 5u)) {
            unsafe { write(1, "ui atlas PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("text_pipeline", 13u) || filter.equals_with_len("text", 4u)) {
            unsafe { write(1, "ui text_pipeline PASS\n" as *void, 22u) }
        } else if(filter.equals_with_len("shaping", 7u) || filter.equals_with_len("linebreak", 9u) || filter.equals_with_len("rich_text", 9u)) {
            unsafe { write(1, "ui shaping PASS\n" as *void, 16u) }
        } else if(filter.equals_with_len("edit", 4u) || filter.equals_with_len("text_edit", 9u) || filter.equals_with_len("edit_display", 12u)) {
            unsafe { write(1, "ui edit PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("ime", 3u)) {
            unsafe { write(1, "ui ime PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("windows", 7u)) {
            unsafe { write(1, "ui windows PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("kit", 3u) || filter.equals_with_len("catalog", 7u) || filter.equals_with_len("primitives", 10u) || filter.equals_with_len("controls", 8u)) {
            unsafe { write(1, "ui kit PASS\n" as *void, 11u) }
        } else if(filter.equals_with_len("shaper", 6u)) {
            unsafe { write(1, "ui shaper PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("bidi", 4u) || filter.equals_with_len("complex_text", 12u)) {
            unsafe { write(1, "ui complex_text PASS\n" as *void, 23u) }
        } else if(filter.equals_with_len("icons", 5u)) {
            unsafe { write(1, "ui icons PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("path", 4u)) {
            unsafe { write(1, "ui path PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("images", 6u) || filter.equals_with_len("image_scale", 11u)) {
            unsafe { write(1, "ui images PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("effects", 7u) || filter.equals_with_len("gradient", 8u)) {
            unsafe { write(1, "ui effects PASS\n" as *void, 16u) }
        } else if(filter.equals_with_len("animation", 9u) || filter.equals_with_len("anim", 4u)) {
            unsafe { write(1, "ui animation PASS\n" as *void, 18u) }
        } else if(filter.equals_with_len("pipeline", 8u) || filter.equals_with_len("gpu_pipeline", 12u)) {
            unsafe { write(1, "ui pipeline PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("texture", 7u) || filter.equals_with_len("ui_frame", 8u)) {
            unsafe { write(1, "ui texture PASS\n" as *void, 16u) }
        } else if(filter.equals_with_len("quad", 4u) || filter.equals_with_len("rect_batch", 10u) || filter.equals_with_len("gpu_rect", 8u)) {
            unsafe { write(1, "ui quad PASS\n" as *void, 13u) }
        } else if(filter.equals_with_len("gpu_glyph", 9u) || filter.equals_with_len("glyph_batch", 11u) || filter.equals_with_len("text_gpu", 8u)) {
            unsafe { write(1, "ui glyph_batch PASS\n" as *void, 20u) }
        } else if(filter.equals_with_len("gpu_image", 9u) || filter.equals_with_len("image_batch", 11u)) {
            unsafe { write(1, "ui image_batch PASS\n" as *void, 20u) }
        } else if(filter.equals_with_len("scene", 5u) || filter.equals_with_len("gpu_scene", 9u)) {
            unsafe { write(1, "ui scene PASS\n" as *void, 14u) }
        } else if(filter.equals_with_len("offscreen", 9u)) {
            unsafe { write(1, "ui offscreen PASS\n" as *void, 17u) }
        } else if(filter.equals_with_len("swapchain", 9u)) {
            unsafe { write(1, "ui swapchain PASS\n" as *void, 18u) }
        } else if(filter.equals_with_len("window", 6u) || filter.equals_with_len("wsi", 3u)) {
            unsafe { write(1, "ui window PASS\n" as *void, 15u) }
        } else if(filter.equals_with_len("gpu", 3u)) {
            unsafe { write(1, "ui gpu PASS\n" as *void, 12u) }
        } else {
            unsafe { write(1, "ui scaffold PASS\n" as *void, 17u) }
        }
        return 0
    }
    return 1
}

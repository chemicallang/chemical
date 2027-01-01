// P1.14 host entry. Linux with GTK3 uses ui_native's real window; the headless
// loop remains the explicit opt-in (Options.headless / --ui-headless).
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

// Non-generic argv helper: the generic `run` entry cannot switch on a Result
// value in this compiler version, so parse integer option tails here.
@retained
public func int_arg_tail(arg : string_view, prefix_len : size_t) : int {
    var tail = arg.subview(prefix_len, arg.size())
    var parsed = tail.to_int()
    switch(parsed) {
        Ok(v) => { return v }
        Err(e) => { }
    }
    return 0
}

@retained
public func debug_port_from_arg(arg : string_view) : u16 {
    var v = int_arg_tail(arg, 16u)
    if(v > 0 && v <= 65535) { return v as u16 }
    return 0u16
}

@retained
public func warn_selection(sel : &ui_gpu::GpuSelection) {
    if(!sel.warning) { return }
    var msg = ui_gpu::warning_message(sel)
    var _ = write_stderr(&msg)
}

if(def.windows) {
public func <A> run_with(app : &mut A, options : Options) : Result<Unit, UiError> where A : Application {
    var selection = ui_gpu::resolve(&options)
    warn_selection(&selection)
    if(options.headless) {
        return run_headless(app, options)
    }
    return ui_native::run_win32_selected(app, options, &selection)
}
} else {
public func <A> run_with(app : &mut A, options : Options) : Result<Unit, UiError> where A : Application {
    var selection = ui_gpu::resolve(&options)
    warn_selection(&selection)
    if(options.headless) {
        return run_headless(app, options)
    }
    return ui_native::run_gtk_selected(app, options, &selection)
}
}
// Minimal argv entry. `--ui-headless` keeps the deterministic P1.10 loop for
// tests/CI; otherwise the native host is selected on Linux. `--ui-debug-port=N`
// opts into the real debug server (the same one the debug app registers), so
// automation and accessibility probes can drive a normal application.
public unsafe func <A> run(app : &mut A, argc : int, argv : **char) : int where A : Application {
    return unsafe(run_titled(app, argc, argv, string_view("Chemical")))
}

// Same argv entry with a meaningful accessible window title. Example apps use
// this so AT-SPI/Orca announce "Settings"/"Chat" instead of a generic title.

// Native apps designed against the Chemical desktop reference use the local
// Lato / Liberation Serif / DejaVu Sans Mono / Noto faces. Tests supply these
// explicitly; the native entry points should load the same set so live text
// metrics and fallback behavior match the design and headless screenshots.
// Missing files are ignored by the font loader, so the list is portable.
@thread_local @never_destructed
var g_std_font_span_storage : [24]string_view

@thread_local @never_destructed
var g_std_font_cand_primary : [3]string_view

@thread_local @never_destructed
var g_std_font_cand_extra : [20]string_view

func std_font_exists(p : string_view) : bool {
    var pb = path::PathBuf.from(p)
    return fs::exists(&pb.as_path())
}

func init_std_font_candidates() {
    if(g_std_font_cand_primary[0].size() > 0u) { return }
    g_std_font_cand_primary[0] = string_view("/usr/share/fonts/truetype/lato/Lato-Regular.ttf")
    g_std_font_cand_primary[1] = string_view("/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf")
    g_std_font_cand_primary[2] = string_view("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
    g_std_font_cand_extra[0] = string_view("/usr/share/fonts/truetype/lato/Lato-Medium.ttf")
    g_std_font_cand_extra[1] = string_view("/usr/share/fonts/truetype/lato/Lato-Semibold.ttf")
    g_std_font_cand_extra[2] = string_view("/usr/share/fonts/truetype/lato/Lato-Bold.ttf")
    g_std_font_cand_extra[3] = string_view("/usr/share/fonts/truetype/lato/Lato-Heavy.ttf")
    g_std_font_cand_extra[4] = string_view("/usr/share/fonts/truetype/lato/Lato-Black.ttf")
    g_std_font_cand_extra[5] = string_view("/usr/share/fonts/truetype/lato/Lato-Italic.ttf")
    g_std_font_cand_extra[6] = string_view("/usr/share/fonts/truetype/lato/Lato-BoldItalic.ttf")
    g_std_font_cand_extra[7] = string_view("/usr/share/fonts/truetype/lato/Lato-SemiBoldItalic.ttf")
    g_std_font_cand_extra[8] = string_view("/usr/share/fonts/truetype/lato/Lato-MediumItalic.ttf")
    g_std_font_cand_extra[9] = string_view("/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf")
    g_std_font_cand_extra[10] = string_view("/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf")
    g_std_font_cand_extra[11] = string_view("/usr/share/fonts/truetype/liberation/LiberationSerif-Italic.ttf")
    g_std_font_cand_extra[12] = string_view("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf")
    g_std_font_cand_extra[13] = string_view("/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf")
    g_std_font_cand_extra[14] = string_view("/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Oblique.ttf")
    g_std_font_cand_extra[15] = string_view("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
    g_std_font_cand_extra[16] = string_view("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf")
    g_std_font_cand_extra[17] = string_view("/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf")
    g_std_font_cand_extra[18] = string_view("/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf")
    g_std_font_cand_extra[19] = string_view("")
}

public func apply_standard_system_fonts(options : &mut Options) {
    if(options.font_file.size() > 0u) { return }
    init_std_font_candidates()
    var primary : string_view = string_view("")
    var ci : u32 = 0u
    while(ci < 3u32) {
        var cand = g_std_font_cand_primary[ci as size_t]
        if(primary.size() == 0u && std_font_exists(cand)) { primary = cand }
        ci = ci + 1u32
    }
    if(primary.size() == 0u) { return }
    options.font_file = primary
    var n : u32 = 0u
    var fi : u32 = 0u
    while(fi < 19u32) {
        var pathv = g_std_font_cand_extra[fi as size_t]
        if(std_font_exists(pathv)) {
            g_std_font_span_storage[n as size_t] = pathv
            n = n + 1u32
        }
        fi = fi + 1u32
    }
    if(n > 0u32) {
        options.extra_fonts = unsafe(std::span<string_view>(&raw mut g_std_font_span_storage[0], n))
    }
}

public unsafe func <A> run_titled_defaults(app : &mut A, argc : int, argv : **char,
                           window_title : string_view, default_width : int, default_height : int) : int where A : Application {
    var options = Options.make()
    options.title = window_title
    options.width = default_width
    options.height = default_height
    options.headless = false
    options.max_frames = 0u32
    apply_standard_system_fonts(&mut options)
    var i = 1
    while(i < argc) {
        var arg = unsafe(std::string_view.make_no_len(unsafe(argv[i])))
        if(arg.equals_with_len("--ui-headless", 13u)) { options.headless = true; options.max_frames = 1u32 }
        if(arg.starts_with(&string_view("--ui-debug-port="))) {
            options.debug_port = debug_port_from_arg(arg)
        }
        // P6.6b: let the live accessibility/reflow probes choose a wide or
        // narrow viewport without a second binary or compositor resize.
        if(arg.starts_with(&string_view("--ui-width="))) {
            var w = int_arg_tail(arg, 11u)
            if(w >= 320 && w <= 4096) { options.width = w }
        }
        if(arg.starts_with(&string_view("--ui-height="))) {
            var h = int_arg_tail(arg, 12u)
            if(h >= 240 && h <= 4096) { options.height = h }
        }
        i = i + 1
    }
    var r = run_with(app, options)
    if(r is Result.Ok) { return 0 }
    return 1
}

public unsafe func <A> run_titled(app : &mut A, argc : int, argv : **char,
                           window_title : string_view) : int where A : Application {
    return unsafe(run_titled_defaults(app, argc, argv, window_title, 960, 640))
}

// Same argv entry with an explicit default logical window size. Apps designed
// for a concrete desktop viewport (for example 1280x800) should use this so the
// live window opens at the same size their seeded screen layouts and
// `--ui-headless` screenshots use. `--ui-width`/`--ui-height` still override it.
public unsafe func <A> run_titled_sized(app : &mut A, argc : int, argv : **char,
                           window_title : string_view, width : int, height : int) : int where A : Application {
    return unsafe(run_titled_defaults(app, argc, argv, window_title, width, height))
}

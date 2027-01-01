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
public unsafe func <A> run_titled_defaults(app : &mut A, argc : int, argv : **char,
                           window_title : string_view, default_width : int, default_height : int) : int where A : Application {
    var options = Options.make()
    options.title = window_title
    options.width = default_width
    options.height = default_height
    options.headless = false
    options.max_frames = 0u32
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

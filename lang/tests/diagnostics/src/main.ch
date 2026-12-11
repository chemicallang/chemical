// P8.2b diagnostics probe: real non-crash report and a deliberate signal crash.
using std::Result;
using std::string;
using std::string_view;
using std::vector;

func arg_text(args : &vector<string>, index : size_t) : string_view {
    return unsafe(args.get_ptr(index).to_view())
}

func arg_copy(args : &vector<string>, index : size_t) : string {
    return unsafe(args.get_ptr(index).copy())
}

func configure(root : string_view, app : string_view, version : string_view,
               backend : string_view, target : string_view, shot : string_view) : Result<std::Unit, diagnostics::DiagnosticsError> {
    var cfg = diagnostics::DiagnosticsConfig.make(
        string(app), string(version), string(backend), string(target), string(root))
    if(shot.size() > 0u) { cfg.screenshot_path = string(shot) }
    return diagnostics::configure(&cfg)
}

func cmd_report(args : vector<string>) : int {
    var configured = configure(arg_text(&args, 0u), arg_text(&args, 1u), arg_text(&args, 2u),
                               arg_text(&args, 3u), arg_text(&args, 4u), arg_text(&args, 5u))
    if(configured is Result.Err) {
        var Err(e) = configured else unsafe { unreachable }
        var msg = string("diagnostics: FAIL ")
        msg.append_string(&e.message())
        var _ = write_stderr(&msg)
        return 1
    }
    diagnostics::record_log(string_view("ui: opened settings"))
    diagnostics::record_log(string_view("ui: clicked save"))
    diagnostics::record_state(string_view("{\"screen\":\"settings\",\"dirty\":true,\"count\":3}"))
    var report = diagnostics::report_error(string_view("ui_error"), string_view("failed to save settings: disk full"))
    if(report is Result.Err) {
        var Err(e) = report else unsafe { unreachable }
        var msg = string("diagnostics: FAIL ")
        msg.append_string(&e.message())
        var _ = write_stderr(&msg)
        return 1
    }
    var Ok(paths) = report else unsafe { unreachable }
    var out = string("diagnostics: PASS report=")
    out.append_string(&paths.dir)
    out.append_view(" screenshot=")
    if(paths.has_screenshot) { out.append_string(&paths.screenshot_png) } else { out.append_view("none") }
    var _ = write_stdout(&out)
    return 0
}

func cmd_crash(args : vector<string>, sig : int) : int {
    var configured = configure(arg_text(&args, 0u), arg_text(&args, 1u), arg_text(&args, 2u),
                               arg_text(&args, 3u), arg_text(&args, 4u), arg_text(&args, 5u))
    if(configured is Result.Err) {
        var Err(e) = configured else unsafe { unreachable }
        var msg = string("diagnostics: FAIL ")
        msg.append_string(&e.message())
        var _ = write_stderr(&msg)
        return 1
    }
    var installed = diagnostics::install_crash_handler()
    if(installed is Result.Err) {
        var Err(e) = installed else unsafe { unreachable }
        var msg = string("diagnostics: FAIL ")
        msg.append_string(&e.message())
        var _ = write_stderr(&msg)
        return 1
    }
    var Ok(dir) = installed else unsafe { unreachable }
    var out = string("diagnostics: READY crash=")
    out.append_string(&dir)
    var _ = write_stdout(&out)
    diagnostics::record_log(string_view("ui: crash probe about to raise signal"))
    diagnostics::record_state(string_view("{\"screen\":\"crash-probe\",\"frame\":42}"))
    return unsafe(raise(sig))
}

public func main(argc : int, argv : **char) : int {
    var args = vector<string>()
    var i = 1
    while(i < argc) {
        args.push(unsafe(string.make_no_len(unsafe(argv[i]))))
        i = i + 1
    }
    if(args.size() < 6u) {
        var usage = string("usage: diagnostics_probe <report|crash-segv|crash-fpe|crash-ill> <root> <app> <version> <backend> <target> [screenshot]\n")
        var _ = write_stderr(&usage)
        return 2
    }
    var cmd = arg_text(&args, 0u)
    var rest = vector<string>()
    var j : size_t = 1u
    while(j < args.size()) { rest.push(arg_copy(&args, j)); j = j + 1u }
    var report = string_view("report")
    var segv = string_view("crash-segv")
    var fpe = string_view("crash-fpe")
    var ill = string_view("crash-ill")
    if(cmd.equals_view(&report)) { return cmd_report(rest) }
    if(cmd.equals_view(&segv)) { return cmd_crash(rest, SIGSEGV) }
    if(cmd.equals_view(&fpe)) { return cmd_crash(rest, SIGFPE) }
    if(cmd.equals_view(&ill)) { return cmd_crash(rest, SIGILL) }
    var usage = string("diagnostics_probe: unknown command\n")
    var _ = write_stderr(&usage)
    return 2
}

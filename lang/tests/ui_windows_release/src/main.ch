// P8.2a/b Windows release-platform probe:
//   * update_feed: canonical manifest, Ed25519 verification, file download
//   * diagnostics: non-crash report and real Windows unhandled-exception crash
//   * ui_assets: asset resolution under CHEMICAL_UI_ASSETS / exe-relative roots
using std::Result;
using std::string;
using std::string_view;
using std::vector;


func usage() {
    var line = string("usage: ui_windows_release_probe <command> ...\n")
    line.append_view("  uf-canonical <manifest>\n")
    line.append_view("  uf-check <manifest> <pubkey-hex> <app> <channel> <current>\n")
    line.append_view("  uf-download <manifest> <pubkey-hex> <app> <channel> <current> <dest>\n")
    line.append_view("  diag-report <root> <app> <version> <backend> <target> [screenshot]\n")
    line.append_view("  diag-crash <root> <app> <version> <backend> <target> [screenshot]\n")
    line.append_view("  assets-resolve <app> <relative>\n")
    var _ = write_stderr(&line)
}

func arg_text(args : &vector<string>, index : size_t) : string_view {
    return unsafe(args.get_ptr(index).to_view())
}

func arg_copy(args : &vector<string>, index : size_t) : string {
    return unsafe(args.get_ptr(index).copy())
}

func emit(text : string) {
    var line = text.copy()
    line.append('\n')
    var _ = write_stdout(&line)
}

func read_manifest(path_text : string_view) : Result<update_feed::UpdateManifest, update_feed::UpdateError> {
    var p = path::Path.new(path_text)
    var text = fs::read_to_string(&p)
    if(text is Result.Err) {
        var Err(e) = text else unsafe { unreachable }
        return Result.Err<update_feed::UpdateManifest, update_feed::UpdateError>(
            update_feed::UpdateError.Io(e.message()))
    }
    var Ok(doc) = text else unsafe { unreachable }
    return update_feed::parse_manifest(doc.to_view())
}

func build_policy(pubkey_hex : string_view, app : string_view, channel : string_view, current : string_view) : Result<update_feed::UpdatePolicy, update_feed::UpdateError> {
    var key = update_feed::parse_public_key_hex(pubkey_hex)
    if(key is Result.Err) {
        var Err(e) = key else unsafe { unreachable }
        return Result.Err<update_feed::UpdatePolicy, update_feed::UpdateError>(e)
    }
    var Ok(raw) = key else unsafe { unreachable }
    return update_feed::policy_make(string(app), string(channel), raw.as_span(), string(current))
}

func print_error(e : update_feed::UpdateError) {
    var msg = e.message()
    var line = string("update_feed: FAIL ")
    line.append_string(&msg)
    var _ = write_stderr(&line)
}

func cmd_uf_canonical(args : vector<string>) : int {
    var m = read_manifest(arg_text(&args, 0u))
    if(m is Result.Err) {
        var Err(e) = m else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(manifest) = m else unsafe { unreachable }
    var payload = update_feed::canonical_payload(&manifest)
    if(payload is Result.Err) {
        var Err(e) = payload else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(canonical) = payload else unsafe { unreachable }
    emit(canonical)
    return 0
}

func cmd_uf_check(args : vector<string>) : int {
    var m = read_manifest(arg_text(&args, 0u))
    if(m is Result.Err) {
        var Err(e) = m else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(manifest) = m else unsafe { unreachable }
    var policy = build_policy(arg_text(&args, 1u), arg_text(&args, 2u),
                              arg_text(&args, 3u), arg_text(&args, 4u))
    if(policy is Result.Err) {
        var Err(e) = policy else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(pol) = policy else unsafe { unreachable }
    var decision = update_feed::decide(&manifest, &pol)
    if(decision is Result.Err) {
        var Err(e) = decision else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(d) = decision else unsafe { unreachable }
    if(d is update_feed::UpdateDecision.Available) {
        var Available(avail) = d else unsafe { unreachable }
        var line = string("update_feed: PASS available version=")
        line.append_string(&avail.version)
        line.append_view(" size=")
        line.append_uinteger(avail.size)
        line.append_view(" sha256=")
        line.append_string(&avail.sha256)
        emit(line)
        return 0
    }
    if(d is update_feed::UpdateDecision.UpToDate) {
        var UpToDate(current, available) = d else unsafe { unreachable }
        var line = string("update_feed: PASS up_to_date current=")
        line.append_string(&current)
        line.append_view(" available=")
        line.append_string(&available)
        emit(line)
        return 0
    }
    var Incompatible(current, min_version) = d else unsafe { unreachable }
    var line = string("update_feed: PASS incompatible current=")
    line.append_string(&current)
    line.append_view(" min=")
    line.append_string(&min_version)
    emit(line)
    return 0
}

func cmd_uf_download(args : vector<string>) : int {
    var m = read_manifest(arg_text(&args, 0u))
    if(m is Result.Err) {
        var Err(e) = m else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(manifest) = m else unsafe { unreachable }
    var policy = build_policy(arg_text(&args, 1u), arg_text(&args, 2u),
                              arg_text(&args, 3u), arg_text(&args, 4u))
    if(policy is Result.Err) {
        var Err(e) = policy else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(pol) = policy else unsafe { unreachable }
    var decision = update_feed::decide(&manifest, &pol)
    if(decision is Result.Err) {
        var Err(e) = decision else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(d) = decision else unsafe { unreachable }
    if(!(d is update_feed::UpdateDecision.Available)) {
        print_error(update_feed::UpdateError.InvalidField("version", "manifest is not a newer update"))
        return 1
    }
    var Available(avail) = d else unsafe { unreachable }
    var transport = update_feed::file_transport()
    var receipt = update_feed::download(&mut transport.transport, &avail,
                                       arg_text(&args, 5u), pol.max_download_bytes)
    if(receipt is Result.Err) {
        var Err(e) = receipt else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(r) = receipt else unsafe { unreachable }
    var line = string("update_feed: PASS downloaded path=")
    line.append_string(&r.path)
    line.append_view(" size=")
    line.append_uinteger(r.size)
    line.append_view(" sha256=")
    line.append_string(&r.sha256)
    line.append_view(" reused=")
    if(r.reused) { line.append_view("true") } else { line.append_view("false") }
    emit(line)
    return 0
}

func diag_configure(root : string_view, app : string_view, version : string_view,
                    backend : string_view, target : string_view, shot : string_view) : Result<std::Unit, diagnostics::DiagnosticsError> {
    var cfg = diagnostics::DiagnosticsConfig.make(
        string(app), string(version), string(backend), string(target), string(root))
    if(shot.size() > 0u) { cfg.screenshot_path = string(shot) }
    return diagnostics::configure(&cfg)
}

func cmd_diag_report(args : vector<string>) : int {
    var shot = string_view("")
    if(args.size() > 5u) { shot = arg_text(&args, 5u) }
    var configured = diag_configure(arg_text(&args, 0u), arg_text(&args, 1u), arg_text(&args, 2u),
                                    arg_text(&args, 3u), arg_text(&args, 4u), shot)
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
    emit(out)
    return 0
}

func trigger_windows_crash() {
    unsafe {
        var bad : *mut u32 = null
        *bad = 0xDEADBEEFu32
    }
}

func cmd_diag_crash(args : vector<string>) : int {
    var shot = string_view("")
    if(args.size() > 5u) { shot = arg_text(&args, 5u) }
    var configured = diag_configure(arg_text(&args, 0u), arg_text(&args, 1u), arg_text(&args, 2u),
                                    arg_text(&args, 3u), arg_text(&args, 4u), shot)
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
    emit(out)
    diagnostics::record_log(string_view("ui: crash probe about to fault"))
    diagnostics::record_state(string_view("{\"screen\":\"crash-probe\",\"frame\":42}"))
    trigger_windows_crash()
    return 0
}

func cmd_assets_resolve(args : vector<string>) : int {
    var app = arg_text(&args, 0u)
    var relative = arg_text(&args, 1u)
    var resolved = ui_assets::resolve(app, relative)
    if(resolved is Result.Err) {
        var Err(e) = resolved else unsafe { unreachable }
        var msg = e.message()
        var out = string("ui_assets: FAIL ")
        out.append_string(&msg)
        var _ = write_stderr(&out)
        return 1
    }
    var Ok(full) = resolved else unsafe { unreachable }
    var out = string("ui_assets: PASS path=")
    out.append_string(&full)
    emit(out)
    return 0
}

public func main(argc : int, argv : **char) : int {
    var args = vector<string>()
    var i = 1
    while(i < argc) {
        args.push(unsafe(string.make_no_len(unsafe(argv[i]))))
        i = i + 1
    }
    if(args.size() < 1u) {
        usage()
        return 2
    }
    var cmd = arg_text(&args, 0u)
    var rest = vector<string>()
    var j : size_t = 1u
    while(j < args.size()) {
        rest.push(arg_copy(&args, j))
        j = j + 1u
    }
    var c_uf_canonical = string_view("uf-canonical")
    var c_uf_check = string_view("uf-check")
    var c_uf_download = string_view("uf-download")
    var c_diag_report = string_view("diag-report")
    var c_diag_crash = string_view("diag-crash")
    var c_assets = string_view("assets-resolve")
    if(cmd.equals_view(&c_uf_canonical)) {
        if(rest.size() != 1u) { usage(); return 2 }
        return cmd_uf_canonical(rest)
    }
    if(cmd.equals_view(&c_uf_check)) {
        if(rest.size() != 5u) { usage(); return 2 }
        return cmd_uf_check(rest)
    }
    if(cmd.equals_view(&c_uf_download)) {
        if(rest.size() != 6u) { usage(); return 2 }
        return cmd_uf_download(rest)
    }
    if(cmd.equals_view(&c_diag_report)) {
        if(rest.size() < 5u) { usage(); return 2 }
        return cmd_diag_report(rest)
    }
    if(cmd.equals_view(&c_diag_crash)) {
        if(rest.size() < 5u) { usage(); return 2 }
        return cmd_diag_crash(rest)
    }
    if(cmd.equals_view(&c_assets)) {
        if(rest.size() != 2u) { usage(); return 2 }
        return cmd_assets_resolve(rest)
    }
    usage()
    return 2
}

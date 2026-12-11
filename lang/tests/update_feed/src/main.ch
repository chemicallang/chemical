// P8.2b update-feed probe: real manifest verification, version policy, and
// file:// download. Exit 0 only when the requested operation succeeds.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

func usage() {
    var line = string("usage: update_feed_probe check <manifest> <pubkey-hex> <app> <channel> <current>\n")
    line.append_view("       update_feed_probe download <manifest> <pubkey-hex> <app> <channel> <current> <dest>\n")
    line.append_view("       update_feed_probe download-checked <manifest> <pubkey-hex> <app> <channel> <current> <dest>\n")
    line.append_view("       update_feed_probe download-http <manifest> <pubkey-hex> <app> <channel> <current> <dest>\n")
    line.append_view("       update_feed_probe canonical <manifest>\n")
    var _ = write_stderr(&line)
}

func emit(text : string) {
    var line = text.copy()
    line.append('\n')
    var _ = write_stdout(&line)
}

func arg_text(args : &vector<string>, index : size_t) : string_view {
    return unsafe(args.get_ptr(index).to_view())
}

func arg_copy(args : &vector<string>, index : size_t) : string {
    return unsafe(args.get_ptr(index).copy())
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

func cmd_check(args : vector<string>) : int {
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
        line.append('\n')
        var _ = write_stdout(&line)
        return 0
    }
    if(d is update_feed::UpdateDecision.UpToDate) {
        var UpToDate(current, available) = d else unsafe { unreachable }
        var line = string("update_feed: PASS up_to_date current=")
        line.append_string(&current)
        line.append_view(" available=")
        line.append_string(&available)
        line.append('\n')
        var _ = write_stdout(&line)
        return 0
    }
    var Incompatible(current, min_version) = d else unsafe { unreachable }
    var line = string("update_feed: PASS incompatible current=")
    line.append_string(&current)
    line.append_view(" min=")
    line.append_string(&min_version)
    line.append('\n')
    var _ = write_stdout(&line)
    return 0
}

func cmd_download(args : vector<string>) : int {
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
    line.append('\n')
    var _ = write_stdout(&line)
    return 0
}

func cmd_download_checked(args : vector<string>) : int {
    var p = path::Path.new(arg_text(&args, 0u))
    var text = fs::read_to_string(&p)
    if(text is Result.Err) {
        var Err(e) = text else unsafe { unreachable }
        print_error(update_feed::UpdateError.Io(e.message()))
        return 1
    }
    var Ok(doc) = text else unsafe { unreachable }
    var policy = build_policy(arg_text(&args, 1u), arg_text(&args, 2u),
                              arg_text(&args, 3u), arg_text(&args, 4u))
    if(policy is Result.Err) {
        var Err(e) = policy else unsafe { unreachable }
        print_error(e)
        return 1
    }
    var Ok(pol) = policy else unsafe { unreachable }
    var transport = update_feed::file_transport()
    var receipt = update_feed::download_checked(&mut transport.transport, doc.to_view(),
                                                &pol, arg_text(&args, 5u))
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
    var _ = write_stdout(&line)
    return 0
}

func cmd_download_http(args : vector<string>) : int {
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
    var transport = update_feed_http::http_transport()
    var receipt = update_feed::download(&mut transport, &avail,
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
    var _ = write_stdout(&line)
    return 0
}

func cmd_canonical(args : vector<string>) : int {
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

public func main(argc : int, argv : **char) : int {
    var args = vector<string>()
    var i = 1
    while(i < argc) {
        args.push(unsafe(string.make_no_len(unsafe(argv[i]))))
        i = i + 1
    }
    if(args.size() < 2u) {
        usage()
        return 2
    }
    var cmd = arg_text(&args, 0u)
    var check = string_view("check")
    var download = string_view("download")
    var checked = string_view("download-checked")
    var http_download = string_view("download-http")
    var canonical = string_view("canonical")
    if(cmd.equals_view(&check)) {
        if(args.size() != 6u) { usage(); return 2 }
        var rest = vector<string>()
        var j : size_t = 1u
        while(j < args.size()) { rest.push(arg_copy(&args, j)); j = j + 1u }
        return cmd_check(rest)
    }
    if(cmd.equals_view(&download)) {
        if(args.size() != 7u) { usage(); return 2 }
        var rest = vector<string>()
        var j : size_t = 1u
        while(j < args.size()) { rest.push(arg_copy(&args, j)); j = j + 1u }
        return cmd_download(rest)
    }
    if(cmd.equals_view(&checked)) {
        if(args.size() != 7u) { usage(); return 2 }
        var rest = vector<string>()
        var j : size_t = 1u
        while(j < args.size()) { rest.push(arg_copy(&args, j)); j = j + 1u }
        return cmd_download_checked(rest)
    }
    if(cmd.equals_view(&http_download)) {
        if(args.size() != 7u) { usage(); return 2 }
        var rest = vector<string>()
        var j : size_t = 1u
        while(j < args.size()) { rest.push(arg_copy(&args, j)); j = j + 1u }
        return cmd_download_http(rest)
    }
    if(cmd.equals_view(&canonical)) {
        if(args.size() != 2u) { usage(); return 2 }
        var rest = vector<string>()
        rest.push(arg_copy(&args, 1u))
        return cmd_canonical(rest)
    }
    usage()
    return 2
}

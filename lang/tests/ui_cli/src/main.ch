// ui_cli — the self-built `chemical ui` executable.
//
// The wire work lives in the `ui_cli` library; this file is argument parsing,
// command dispatch, one-line JSON output, human summaries, and typed exit
// codes. No command claims success without a real server response.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using namespace ui_cli;

const EXIT_OK : int = 0
const EXIT_USAGE_CODE : int = 2

@direct_init
struct GlobalOpts {
    var json : bool
    var pid : int
    var port : u16
    var token : string
    var discovery : string
    var timeout_ms : u64
    var rpc_timeout_ms : u64
}

@direct_init
struct Outcome {
    var result_json : string
    var human : string
    var exit_code : int
}

func make_global() : GlobalOpts {
    return GlobalOpts {
        json : true,
        pid : -1,
        port : 0u,
        token : string(),
        discovery : string(),
        timeout_ms : 8000u,
        rpc_timeout_ms : 5000u
    }
}

func out_line(text : string_view) {
    unsafe { printf("%.*s\n", text.size() as int, text.data()) }
}

func arg_view(args : &vector<string>, index : size_t) : string_view {
    var p = args.get_ptr(index)
    var value = unsafe(&*p)
    return value.to_view()
}

func append_arg(out : &mut string, args : &vector<string>, index : size_t) {
    var value = arg_view(args, index)
    out.append_view(&value)
}

// P5.4c: --window <id> / --window=<id> is shared by the window-aware verbs.
// Returns the number of tokens consumed (0 when this is not a window flag).
func take_window_flag(args : &vector<string>, i : size_t, window : &mut string) : size_t {
    var tok = arg_view(args, i)
    if(tok.equals(&string_view("--window"))) {
        if(i + 1u >= args.size()) { return 0u }
        window.clear()
        window.append_view(arg_view(args, i + 1u))
        return 2u
    }
    if(tok.starts_with(&string_view("--window="))) {
        window.clear()
        window.append_view(tok.subview(9u, tok.size()))
        return 1u
    }
    return 0u
}

func add_window_param(out : &mut string, first : &mut bool, window : string_view) {
    if(window.size() > 0u) { json_add_string(out, first, string_view("window"), window) }
}

func now_ms() : i64 {
    return std::chrono::SystemTime.now().as_unix_epoch_nanos() / 1000000i64
}

func ok_outcome(result : JsonValue, human : string) : Outcome {
    return Outcome { result_json : json::stringify(&result), human : human, exit_code : EXIT_OK }
}

func ok_raw(raw : string, human : string) : Outcome {
    return Outcome { result_json : raw, human : human, exit_code : EXIT_OK }
}

func gate_outcome(raw : string, human : string, exit_code : int) : Outcome {
    return Outcome { result_json : raw, human : human, exit_code : exit_code }
}

func usage_error(message : string_view) : Result<Outcome, UiCliError> {
    return Result.Err<Outcome, UiCliError>(UiCliError.Usage(string(message)))
}

func usage_vec(message : string_view) : Result<vector<string>, UiCliError> {
    return Result.Err<vector<string>, UiCliError>(UiCliError.Usage(string(message)))
}

func parse_int_flag(value : string_view, name : string_view) : Result<int, UiCliError> {
    var parsed = value.to_int()
    if(parsed is Result.Err) {
        var msg = string("invalid ")
        msg.append_view(&name)
        msg.append_view(" value")
        return Result.Err<int, UiCliError>(UiCliError.Usage(msg))
    }
    var Ok(v) = parsed else return Result.Err<int, UiCliError>(UiCliError.Usage("invalid integer"))
    return Result.Ok<int, UiCliError>(v)
}

func parse_u64_flag(value : string_view, name : string_view) : Result<u64, UiCliError> {
    var parsed = value.to_u64()
    if(parsed is Result.Err) {
        var msg = string("invalid ")
        msg.append_view(&name)
        msg.append_view(" value")
        return Result.Err<u64, UiCliError>(UiCliError.Usage(msg))
    }
    var Ok(v) = parsed else return Result.Err<u64, UiCliError>(UiCliError.Usage("invalid integer"))
    return Result.Ok<u64, UiCliError>(v)
}

/// Split common flags out of `args`. Remaining tokens keep command-specific
/// meaning. Common flags may appear anywhere in the command tail.
func parse_common(args : &vector<string>, start : size_t, g : &mut GlobalOpts) : Result<vector<string>, UiCliError> {
    var rest = vector<string>()
    var i = start
    while(i < args.size()) {
        var tok = arg_view(args, i)
        if(tok.equals(&string_view("--json"))) {
            g.json = true
            i = i + 1u
            continue
        }
        if(tok.equals(&string_view("--human"))) {
            g.json = false
            i = i + 1u
            continue
        }
        if(tok.equals(&string_view("--pid")) || tok.starts_with(&string_view("--pid="))) {
            var value : string_view
            if(tok.equals(&string_view("--pid"))) {
                if(i + 1u >= args.size()) { return usage_vec("--pid needs a value") }
                value = arg_view(args, i + 1u)
                i = i + 2u
            } else {
                value = tok.subview(6u, tok.size())
                i = i + 1u
            }
            var parsed = parse_int_flag(value, string_view("--pid"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_vec("invalid --pid"); return Result.Err<vector<string>,UiCliError>(e) }
            var Ok(v) = parsed else return usage_vec("invalid --pid")
            g.pid = v
            continue
        }
        if(tok.equals(&string_view("--port")) || tok.starts_with(&string_view("--port="))) {
            var value : string_view
            if(tok.equals(&string_view("--port"))) {
                if(i + 1u >= args.size()) { return usage_vec("--port needs a value") }
                value = arg_view(args, i + 1u)
                i = i + 2u
            } else {
                value = tok.subview(7u, tok.size())
                i = i + 1u
            }
            var parsed = parse_int_flag(value, string_view("--port"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_vec("invalid --port"); return Result.Err<vector<string>,UiCliError>(e) }
            var Ok(v) = parsed else return usage_vec("invalid --port")
            if(v <= 0 || v > 65535) { return usage_vec("--port must be 1..65535") }
            g.port = v as u16
            continue
        }
        if(tok.equals(&string_view("--token")) || tok.starts_with(&string_view("--token="))) {
            var value : string_view
            if(tok.equals(&string_view("--token"))) {
                if(i + 1u >= args.size()) { return usage_vec("--token needs a value") }
                value = arg_view(args, i + 1u)
                i = i + 2u
            } else {
                value = tok.subview(8u, tok.size())
                i = i + 1u
            }
            g.token = string(value)
            continue
        }
        if(tok.equals(&string_view("--discovery")) || tok.starts_with(&string_view("--discovery="))) {
            var value : string_view
            if(tok.equals(&string_view("--discovery"))) {
                if(i + 1u >= args.size()) { return usage_vec("--discovery needs a value") }
                value = arg_view(args, i + 1u)
                i = i + 2u
            } else {
                value = tok.subview(12u, tok.size())
                i = i + 1u
            }
            g.discovery = string(value)
            continue
        }
        if(tok.equals(&string_view("--timeout-ms")) || tok.starts_with(&string_view("--timeout-ms="))) {
            var value : string_view
            if(tok.equals(&string_view("--timeout-ms"))) {
                if(i + 1u >= args.size()) { return usage_vec("--timeout-ms needs a value") }
                value = arg_view(args, i + 1u)
                i = i + 2u
            } else {
                value = tok.subview(13u, tok.size())
                i = i + 1u
            }
            var parsed = parse_u64_flag(value, string_view("--timeout-ms"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_vec("invalid --timeout-ms"); return Result.Err<vector<string>,UiCliError>(e) }
            var Ok(v) = parsed else return usage_vec("invalid --timeout-ms")
            g.timeout_ms = v
            continue
        }
        if(tok.equals(&string_view("--"))) {
            i = i + 1u
            while(i < args.size()) {
                rest.push(string(arg_view(args, i)))
                i = i + 1u
            }
            break
        }
        if(tok.equals(&string_view("--rpc-timeout-ms")) || tok.starts_with(&string_view("--rpc-timeout-ms="))) {
            var value : string_view
            if(tok.equals(&string_view("--rpc-timeout-ms"))) {
                if(i + 1u >= args.size()) { return usage_vec("--rpc-timeout-ms needs a value") }
                value = arg_view(args, i + 1u)
                i = i + 2u
            } else {
                value = tok.subview(17u, tok.size())
                i = i + 1u
            }
            var parsed = parse_u64_flag(value, string_view("--rpc-timeout-ms"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_vec("invalid --rpc-timeout-ms"); return Result.Err<vector<string>,UiCliError>(e) }
            var Ok(v) = parsed else return usage_vec("invalid --rpc-timeout-ms")
            g.rpc_timeout_ms = v
            continue
        }
        rest.push(string(tok))
        i = i + 1u
    }
    return Result.Ok<vector<string>, UiCliError>(rest)
}

func await_client(opened : Result<Client, UiCliError>, g : &GlobalOpts) : Result<Client, UiCliError> {
    if(opened is Result.Err) { var Err(e) = opened else return Result.Err<Client, UiCliError>(UiCliError.Protocol("connect failed")); return Result.Err<Client, UiCliError>(e) }
    var Ok(client) = opened else return Result.Err<Client, UiCliError>(UiCliError.Protocol("connect failed"))
    var ready = client.wait_ready(g.rpc_timeout_ms)
    if(ready is Result.Err) {
        var Err(e) = ready else return Result.Err<Client, UiCliError>(UiCliError.Timeout("debug server not ready"))
        return Result.Err<Client, UiCliError>(e)
    }
    return Result.Ok<Client, UiCliError>(client)
}

func connect(g : &mut GlobalOpts) : Result<Client, UiCliError> {
    if(g.port != 0u) {
        if(g.token.size() == 0u) {
            return Result.Err<Client, UiCliError>(UiCliError.Usage("--port requires --token"))
        }
        return await_client(open_explicit(g.port, g.token.to_view(), g.rpc_timeout_ms), g)
    }
    if(g.token.size() > 0u) {
        return Result.Err<Client, UiCliError>(UiCliError.Usage("--token requires --port"))
    }
    var d : Discovery
    if(g.discovery.size() > 0u) {
        var loaded = load_discovery(g.discovery.to_view())
        if(loaded is Result.Err) { var Err(e) = loaded else return Result.Err<Client,UiCliError>(UiCliError.Discovery("discovery failed")); return Result.Err<Client, UiCliError>(e) }
        var Ok(found) = loaded else return Result.Err<Client, UiCliError>(UiCliError.Discovery("discovery failed"))
        d = found
    } else if(g.pid > 0) {
        var loaded = find_discovery(g.pid)
        if(loaded is Result.Err) { var Err(e) = loaded else return Result.Err<Client,UiCliError>(UiCliError.Discovery("discovery failed")); return Result.Err<Client, UiCliError>(e) }
        var Ok(found) = loaded else return Result.Err<Client, UiCliError>(UiCliError.Discovery("discovery failed"))
        d = found
    } else {
        var loaded = discover_default()
        if(loaded is Result.Err) { var Err(e) = loaded else return Result.Err<Client,UiCliError>(UiCliError.Discovery("discovery failed")); return Result.Err<Client, UiCliError>(e) }
        var Ok(found) = loaded else return Result.Err<Client, UiCliError>(UiCliError.Discovery("discovery failed"))
        d = found
    }
    return await_client(open_from_discovery(&d, g.rpc_timeout_ms), g)
}

func json_add_string(out : &mut string, first : &mut bool, key : string_view, value : string_view) {
    if(!(*first)) { out.append(',') }
    *first = false
    append_json_string(out, key)
    out.append(':')
    append_json_string(out, value)
}

func json_add_bool(out : &mut string, first : &mut bool, key : string_view, value : bool) {
    if(!(*first)) { out.append(',') }
    *first = false
    append_json_string(out, key)
    if(value) { out.append_view(":true") } else { out.append_view(":false") }
}

func json_add_i64(out : &mut string, first : &mut bool, key : string_view, value : i64) {
    if(!(*first)) { out.append(',') }
    *first = false
    append_json_string(out, key)
    out.append(':')
    out.append_integer(value as bigint)
}

func node_item(result : &JsonValue, index : size_t) : *mut JsonValue {
    var p = json_field(result, "nodes")
    if(p == null) { return null }
    var val = unsafe(&*p)
    if(!(val is JsonValue.Array)) { return null }
    var Array(items) = val else return null
    if(index >= items.size()) { return null }
    return items.get_ptr(index)
}

func resolve_node_id(c : &mut Client, selector : string_view, index : int) : Result<string, UiCliError> {
    if(selector.starts_with(&string_view("node="))) {
        return Result.Ok<string, UiCliError>(string(selector.subview(5u, selector.size())))
    }
    if(selector.starts_with(&string_view("n")) && selector.contains(&string_view(":"))) {
        return Result.Ok<string, UiCliError>(string(selector))
    }
    var role = string()
    var name = string()
    var label = string()
    var test_id = string()
    if(selector.starts_with(&string_view("test_id="))) {
        test_id = string(selector.subview(8u, selector.size()))
    } else if(selector.starts_with(&string_view("role="))) {
        role = string(selector.subview(5u, selector.size()))
    } else if(selector.starts_with(&string_view("name="))) {
        name = string(selector.subview(5u, selector.size()))
    } else if(selector.starts_with(&string_view("label="))) {
        label = string(selector.subview(6u, selector.size()))
    } else if(selector.size() > 0u) {
        test_id = string(selector)
    } else {
        return Result.Err<string, UiCliError>(UiCliError.Usage("missing node selector"))
    }
    var params = string()
    params.append('{')
    var first = true
    if(role.size() > 0u) { json_add_string(&mut params, &mut first, string_view("role"), role.to_view()) }
    if(name.size() > 0u) { json_add_string(&mut params, &mut first, string_view("name"), name.to_view()) }
    if(label.size() > 0u) { json_add_string(&mut params, &mut first, string_view("label"), label.to_view()) }
    if(test_id.size() > 0u) { json_add_string(&mut params, &mut first, string_view("test_id"), test_id.to_view()) }
    json_add_bool(&mut params, &mut first, string_view("all"), true)
    params.append('}')
    var wanted : size_t = 0u
    if(index > 0) { wanted = index as size_t }
    var attempt : u32 = 0u32
    var last_count : i64 = -1i64
    while(attempt < 3u32) {
        var found = c.call("tree.find", params.to_view())
        if(found is Result.Err) { var Err(e) = found else return Result.Err<string,UiCliError>(UiCliError.Protocol("find failed")); return Result.Err<string, UiCliError>(e) }
        var Ok(result) = found else return Result.Err<string, UiCliError>(UiCliError.Protocol("find failed"))
        last_count = json_get_i64(&result, "count")
        var item = node_item(&result, wanted)
        if(item != null) {
            var id = json_get_string(unsafe(&*item), "id")
            if(id.size() > 0u) {
                return Result.Ok<string, UiCliError>(id)
            }
        }
        attempt = attempt + 1u32
        if(attempt < 3u32) { process::sleep_ms(20) }
    }
    var msg = string("no node matched selector ")
    msg.append_view(&selector)
    msg.append_view(" (tree.find count=")
    msg.append_integer(last_count as bigint)
    msg.append_view(", attempts=3)")
    return Result.Err<string, UiCliError>(UiCliError.NotFound(msg))
}

func cmd_hello(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() > 0u) { return usage_error("hello takes no arguments") }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call0("hello")
    if(got is Result.Err) { var Err(e) = got else return usage_error("hello failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("hello failed")
    var protocol = json_get_string(&result, "protocol")
    var backend = json_get_string(&result, "backend")
    var frame = json_get_i64(&result, "frame")
    var human = string("hello ")
    human.append_string(&protocol)
    human.append_view(" backend=")
    human.append_string(&backend)
    human.append_view(" frame=")
    human.append_integer(frame as bigint)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_info(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() > 0u) { return usage_error("info takes no arguments") }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call0("app.info")
    if(got is Result.Err) { var Err(e) = got else return usage_error("app.info failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("app.info failed")
    var frame = json_get_i64(&result, "frame")
    var count = json_get_i64(&result, "frame_count")
    var viewport = json_field(&result, "viewport")
    var w = 0i64
    var h = 0i64
    if(viewport != null) { w = json_get_i64(unsafe(&*viewport), "w"); h = json_get_i64(unsafe(&*viewport), "h") }
    var human = string("app frame=")
    human.append_integer(frame as bigint)
    human.append_view(" frames=")
    human.append_integer(count as bigint)
    human.append_view(" viewport=")
    human.append_integer(w as bigint)
    human.append('x')
    human.append_integer(h as bigint)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_snapshot(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var window = string()
    var i : size_t = 0u
    while(i < rest.size()) {
        var n = take_window_flag(rest, i, &mut window)
        if(n > 0u) { i = i + n; continue }
        return usage_error("snapshot: unknown argument")
    }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var params = string()
    params.append('{')
    var first = true
    add_window_param(&mut params, &mut first, window.to_view())
    params.append('}')
    var got = client.call("tree.snapshot", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("tree.snapshot failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("tree.snapshot failed")
    var frame = json_get_i64(&result, "frame")
    var nodes = json_array_len(&result, "nodes")
    var human = string("tree frame=")
    human.append_integer(frame as bigint)
    human.append_view(" nodes=")
    human.append_uinteger(nodes as ubigint)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_state(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var action = string("snapshot")
    var out_path = string()
    var in_path = string()
    var window = string()
    var i : size_t = 0u
    var saw_action = false
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        var wn = take_window_flag(rest, i, &mut window)
        if(wn > 0u) { i = i + wn; continue }
        if(tok.equals(&string_view("--out")) && i + 1u < rest.size()) {
            out_path = string(arg_view(rest, i + 1u)); i = i + 2u; continue
        }
        if(tok.starts_with(&string_view("--out="))) { out_path = string(tok.subview(6u, tok.size())); i = i + 1u; continue }
        if(!saw_action) {
            if(tok.equals(&string_view("snapshot")) || tok.equals(&string_view("save"))) { action = string("snapshot"); saw_action = true; i = i + 1u; continue }
            if(tok.equals(&string_view("restore")) || tok.equals(&string_view("load"))) { action = string("restore"); saw_action = true; i = i + 1u; continue }
        }
        if(action.to_view().equals(&string_view("restore")) && in_path.size() == 0u) {
            in_path = string(tok); i = i + 1u; continue
        }
        return usage_error("state: expected snapshot [--out FILE] | restore FILE")
    }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var wparams = string()
    wparams.append('{')
    var wfirst = true
    add_window_param(&mut wparams, &mut wfirst, window.to_view())
    wparams.append('}')
    if(action.to_view().equals(&string_view("snapshot"))) {
        var got = client.call("state.snapshot", wparams.to_view())
        if(got is Result.Err) { var Err(e) = got else return usage_error("state.snapshot failed"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(result) = got else return usage_error("state.snapshot failed")
        if(out_path.size() > 0u) {
            var text = json::stringify(&result)
            var pb = path::PathBuf.from(out_path.to_view())
            var wrote = fs::write(&pb.as_path(), text.as_bytes())
            if(wrote is Result.Err) { return Result.Err<Outcome, UiCliError>(UiCliError.Io("cannot write state snapshot file")) }
        }
        var version = json_get_i64(&result, "version")
        var frame = json_get_i64(&result, "frame")
        var hash = json_get_i64(&result, "hash")
        var state = json_field(&result, "state")
        var app = false
        if(state != null) { app = json_get_bool(unsafe(&*state), "app_implemented") }
        var human = string("state v=")
        human.append_integer(version as bigint)
        human.append_view(" frame=")
        human.append_integer(frame as bigint)
        human.append_view(" hash=")
        human.append_integer(hash as bigint)
        if(out_path.size() > 0u) { human.append_view(" out="); human.append_view(out_path.to_view()) }
        if(!app) { human.append_view(" app=none") }
        return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
    }
    if(in_path.size() == 0u) { return usage_error("state restore needs a snapshot file") }
    var pb = path::PathBuf.from(in_path.to_view())
    var read = fs::read_to_string(&pb.as_path())
    if(read is Result.Err) { return Result.Err<Outcome, UiCliError>(UiCliError.Io("cannot read state snapshot file")) }
    var Ok(text) = read else return Result.Err<Outcome, UiCliError>(UiCliError.Io("cannot read state snapshot file"))
    if(text.size() == 0u || text.size() > 1048576u) { return usage_error("state snapshot file is empty or too large") }
    var parsed = json::parse_with_limit(text.to_view(), 1048576u)
    if(parsed is Result.Err) { return usage_error("state snapshot file is not valid JSON") }
    var restore_params = text
    if(window.size() > 0u) {
        // The snapshot file is the request object; add the optional target
        // alongside version/state without reserialising the state tree. Trim
        // trailing whitespace so the final object brace is the one replaced.
        var tv = text.to_view()
        var end = tv.size()
        while(end > 0u) {
            var c = unsafe(tv.data()[end - 1u]) as u8
            if(c != 32u8 && c != 9u8 && c != 10u8 && c != 13u8) { break }
            end = end - 1u
        }
        if(end == 0u || (unsafe(tv.data()[end - 1u]) as u8) != 125u8) {
            return usage_error("state snapshot file is not a JSON object")
        }
        restore_params = string()
        restore_params.append_view(tv.subview(0u, end - 1u))
        restore_params.append_view(",\"window\":")
        append_json_string(&mut restore_params, window.to_view())
        restore_params.append('}')
    }
    var got = client.call("state.restore", restore_params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("state.restore failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("state.restore failed")
    var human = string("state restored from ")
    human.append_view(in_path.to_view())
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_find(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var role = string()
    var name = string()
    var label = string()
    var test_id = string()
    var all = false
    var window = string()
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        var wn = take_window_flag(rest, i, &mut window)
        if(wn > 0u) { i = i + wn; continue }
        if(tok.equals(&string_view("--all"))) { all = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--role")) && i + 1u < rest.size()) { role = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.equals(&string_view("--name")) && i + 1u < rest.size()) { name = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.equals(&string_view("--label")) && i + 1u < rest.size()) { label = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.equals(&string_view("--test-id")) && i + 1u < rest.size()) { test_id = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.starts_with(&string_view("--role="))) { role = string(tok.subview(7u, tok.size())); i = i + 1u; continue }
        if(tok.starts_with(&string_view("--name="))) { name = string(tok.subview(7u, tok.size())); i = i + 1u; continue }
        if(tok.starts_with(&string_view("--label="))) { label = string(tok.subview(8u, tok.size())); i = i + 1u; continue }
        if(tok.starts_with(&string_view("--test-id="))) { test_id = string(tok.subview(10u, tok.size())); i = i + 1u; continue }
        return usage_error("find: unknown argument")
    }
    if(role.size() == 0u && name.size() == 0u && label.size() == 0u && test_id.size() == 0u) {
        return usage_error("find needs --role, --name, --label or --test-id")
    }
    var params = string()
    params.append('{')
    var first = true
    if(role.size() > 0u) { json_add_string(&mut params, &mut first, string_view("role"), role.to_view()) }
    if(name.size() > 0u) { json_add_string(&mut params, &mut first, string_view("name"), name.to_view()) }
    if(label.size() > 0u) { json_add_string(&mut params, &mut first, string_view("label"), label.to_view()) }
    if(test_id.size() > 0u) { json_add_string(&mut params, &mut first, string_view("test_id"), test_id.to_view()) }
    if(all) { json_add_bool(&mut params, &mut first, string_view("all"), true) }
    add_window_param(&mut params, &mut first, window.to_view())
    params.append('}')
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call("tree.find", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("tree.find failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("tree.find failed")
    var count = json_get_i64(&result, "count")
    var human = string("found ")
    human.append_integer(count as bigint)
    human.append_view(" node(s)")
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_inspect(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var selector = string()
    var window = string()
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        var wn = take_window_flag(rest, i, &mut window)
        if(wn > 0u) { i = i + wn; continue }
        if(tok.equals(&string_view("--node")) && i + 1u < rest.size()) { selector = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.equals(&string_view("--test-id")) && i + 1u < rest.size()) { selector = string("test_id="); append_arg(&mut selector, rest, i + 1u); i = i + 2u; continue }
        if(tok.starts_with(&string_view("--node="))) { selector = string(tok.subview(7u, tok.size())); i = i + 1u; continue }
        if(selector.size() == 0u) { selector = string(tok); i = i + 1u; continue }
        return usage_error("inspect takes one selector")
    }
    if(selector.size() == 0u) { return usage_error("inspect needs a node id or selector") }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var id_r = resolve_node_id(&mut client, selector.to_view(), 0)
    if(id_r is Result.Err) { var Err(e) = id_r else return usage_error("inspect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(id) = id_r else return usage_error("inspect failed")
    var params = string()
    params.append('{')
    var first = true
    json_add_string(&mut params, &mut first, string_view("node_id"), id.to_view())
    add_window_param(&mut params, &mut first, window.to_view())
    params.append('}')
    var got = client.call("node.inspect", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("node.inspect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("node.inspect failed")
    var role = json_get_string(&result, "role")
    var label = json_get_string(&result, "label")
    var human = string()
    human.append_string(&id)
    human.append_view(" role=")
    human.append_string(&role)
    human.append_view(" label=")
    human.append_string(&label)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_highlight(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var selector = string()
    var clear = false
    var duration = 1500
    var color = string()
    var layer = string()
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        if(tok.equals(&string_view("--clear")) || tok.equals(&string_view("--off"))) { clear = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--node")) && i + 1u < rest.size()) { selector = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.starts_with(&string_view("--node="))) { selector = string(tok.subview(7u, tok.size())); i = i + 1u; continue }
        if(tok.equals(&string_view("--test-id")) && i + 1u < rest.size()) { selector = string("test_id="); append_arg(&mut selector, rest, i + 1u); i = i + 2u; continue }
        if(tok.equals(&string_view("--duration-ms")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--duration-ms"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --duration-ms"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --duration-ms")
            duration = v
            i = i + 2u
            continue
        }
        if(tok.starts_with(&string_view("--duration-ms="))) {
            var parsed = parse_int_flag(tok.subview(14u, tok.size()), string_view("--duration-ms"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --duration-ms"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --duration-ms")
            duration = v
            i = i + 1u
            continue
        }
        if(tok.equals(&string_view("--color")) && i + 1u < rest.size()) { color = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.starts_with(&string_view("--color="))) { color = string(tok.subview(8u, tok.size())); i = i + 1u; continue }
        if(tok.equals(&string_view("--layer")) && i + 1u < rest.size()) { layer = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.starts_with(&string_view("--layer="))) { layer = string(tok.subview(8u, tok.size())); i = i + 1u; continue }
        if(selector.size() == 0u) { selector = string(tok); i = i + 1u; continue }
        return usage_error("highlight takes one selector")
    }
    if(clear && selector.size() > 0u) { return usage_error("highlight --clear takes no selector") }
    if(!clear && selector.size() == 0u) { return usage_error("highlight needs a node id/selector or --clear") }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var params = string()
    params.append('{')
    var first = true
    if(clear) {
        json_add_bool(&mut params, &mut first, string_view("clear"), true)
    } else {
        var id_r = resolve_node_id(&mut client, selector.to_view(), 0)
        if(id_r is Result.Err) { var Err(e) = id_r else return usage_error("highlight failed"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(id) = id_r else return usage_error("highlight failed")
        json_add_string(&mut params, &mut first, string_view("node_id"), id.to_view())
        json_add_i64(&mut params, &mut first, string_view("duration_ms"), duration as i64)
        if(color.size() > 0u) { json_add_string(&mut params, &mut first, string_view("color"), color.to_view()) }
        if(layer.size() > 0u) { json_add_string(&mut params, &mut first, string_view("layer"), layer.to_view()) }
    }
    params.append('}')
    var got = client.call("node.highlight", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("node.highlight failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("node.highlight failed")
    var status = json_get_string(&result, "status")
    var node_id = json_get_string(&result, "node_id")
    var frame = json_get_i64(&result, "frame")
    var human = string("highlight status=")
    human.append_string(&status)
    if(node_id.size() > 0u) { human.append_view(" node="); human.append_string(&node_id) }
    human.append_view(" frame="); human.append_integer(frame as bigint)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_action(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var selector = string()
    var index = 0
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        if(tok.equals(&string_view("--index")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--index"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --index"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --index")
            index = v
            i = i + 2u
            continue
        }
        if(tok.starts_with(&string_view("--index="))) {
            var parsed = parse_int_flag(tok.subview(8u, tok.size()), string_view("--index"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --index"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --index")
            index = v
            i = i + 1u
            continue
        }
        if(tok.equals(&string_view("--test-id")) && i + 1u < rest.size()) { selector = string("test_id="); append_arg(&mut selector, rest, i + 1u); i = i + 2u; continue }
        if(selector.size() == 0u) { selector = string(tok); i = i + 1u; continue }
        return usage_error("action takes one selector")
    }
    if(selector.size() == 0u) { return usage_error("action needs a node id or selector") }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var id_r = resolve_node_id(&mut client, selector.to_view(), index)
    if(id_r is Result.Err) { var Err(e) = id_r else return usage_error("action failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(id) = id_r else return usage_error("action failed")
    var params = string()
    params.append('{')
    var first = true
    json_add_string(&mut params, &mut first, string_view("node_id"), id.to_view())
    params.append('}')
    var got = client.call("action.invoke", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("action.invoke failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("action.invoke failed")
    var human = string("action queued for ")
    human.append_string(&id)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_type(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var selector = string()
    var text = string()
    var window = string()
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        var wn = take_window_flag(rest, i, &mut window)
        if(wn > 0u) { i = i + wn; continue }
        if(tok.equals(&string_view("--test-id")) && i + 1u < rest.size()) { selector = string("test_id="); append_arg(&mut selector, rest, i + 1u); i = i + 2u; continue }
        if(tok.equals(&string_view("--text")) && i + 1u < rest.size()) { text = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(selector.size() == 0u) { selector = string(tok); i = i + 1u; continue }
        if(text.size() == 0u) { text = string(tok); i = i + 1u; continue }
        return usage_error("type takes <selector> <text>")
    }
    if(text.size() == 0u) { return usage_error("type needs text") }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var node_id = string()
    if(selector.size() > 0u) {
        var id_r = resolve_node_id(&mut client, selector.to_view(), 0)
        if(id_r is Result.Err) { var Err(e) = id_r else return usage_error("type failed"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(id) = id_r else return usage_error("type failed")
        node_id = id
    }
    var params = string()
    params.append('{')
    var first = true
    if(node_id.size() > 0u) { json_add_string(&mut params, &mut first, string_view("node_id"), node_id.to_view()) }
    add_window_param(&mut params, &mut first, window.to_view())
    json_add_string(&mut params, &mut first, string_view("text"), text.to_view())
    params.append('}')
    var got = client.call("input.text", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("input.text failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("input.text failed")
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, string("input.text accepted")))
}

func cmd_key(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() == 0u) { return usage_error("key needs a chord") }
    var chord = string(arg_view(rest, 0u))
    var window = string()
    var ki : size_t = 1u
    while(ki < rest.size()) {
        var wn = take_window_flag(rest, ki, &mut window)
        if(wn > 0u) { ki = ki + wn; continue }
        return usage_error("key: unknown argument")
    }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var params = string()
    params.append('{')
    var first = true
    json_add_string(&mut params, &mut first, string_view("action"), string_view("tap"))
    json_add_string(&mut params, &mut first, string_view("code"), chord.to_view())
    add_window_param(&mut params, &mut first, window.to_view())
    params.append('}')
    var got = client.call("input.key", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("input.key failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("input.key failed")
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, string("input.key accepted")))
}

func cmd_wait(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() == 0u) { return usage_error("wait needs 'idle'") }
    var what = arg_view(rest, 0u)
    if(!what.equals(&string_view("idle"))) { return usage_error("wait supports only 'idle'") }
    var timeout : u64 = g.timeout_ms
    if(timeout > 10000u) { timeout = 10000u }
    var i : size_t = 1u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        if(tok.equals(&string_view("--timeout-ms")) && i + 1u < rest.size()) {
            var parsed = parse_u64_flag(arg_view(rest, i + 1u), string_view("--timeout-ms"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --timeout-ms"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --timeout-ms")
            timeout = v
            i = i + 2u
            continue
        }
        if(tok.equals(&string_view("--stable-ms")) && i + 1u < rest.size()) {
            // Kept for CLI compatibility; the host settles on its own event
            // loop, so this value is a lower bound on the wait timeout.
            var parsed = parse_u64_flag(arg_view(rest, i + 1u), string_view("--stable-ms"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --stable-ms"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --stable-ms")
            if(v > timeout) { timeout = v }
            i = i + 2u
            continue
        }
        return usage_error("wait: unknown argument")
    }
    if(timeout == 0u || timeout > 10000u) { return usage_error("wait timeout must be 1..10000 ms") }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var params = string()
    params.append_view("{\"timeout_ms\":")
    params.append_uinteger(timeout as ubigint)
    params.append('}')
    var got = client.call("wait.idle", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("wait.idle failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("wait.idle failed")
    if(!json_get_bool(&result, "stable")) {
        return Result.Err<Outcome, UiCliError>(UiCliError.Timeout("host did not settle before the timeout"))
    }
    var frame = json_get_i64(&result, "frame")
    var human = string("idle at frame ")
    human.append_integer(frame as bigint)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_frame(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() > 0u) {
        var tok = arg_view(rest, 0u)
        if(!tok.equals(&string_view("step"))) { return usage_error("frame supports only 'step'") }
    }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call0("frame.step")
    if(got is Result.Err) { var Err(e) = got else return usage_error("frame.step failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("frame.step failed")
    if(!json_get_bool(&result, "completed")) {
        return Result.Err<Outcome, UiCliError>(UiCliError.Timeout("frame.step did not present before the timeout"))
    }
    var frame = json_get_i64(&result, "frame")
    var human = string("presented frame ")
    human.append_integer(frame as bigint)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

// kind 0 = simple pointer gesture, 1 = drag, 2 = scroll.
func cmd_gesture(rest : &vector<string>, g : &mut GlobalOpts,
                 method : string_view, kind : u32) : Result<Outcome, UiCliError> {
    var selector = string()
    var button : i64 = 1i64
    var tox : i64 = 0i64
    var toy : i64 = 0i64
    var dx : i64 = 0i64
    var dy : i64 = 120i64
    var have_to = false
    var have_delta = false
    var node_index : int = 0
    var window = string()
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        var wn = take_window_flag(rest, i, &mut window)
        if(wn > 0u) { i = i + wn; continue }
        if(tok.equals(&string_view("--test-id")) && i + 1u < rest.size()) {
            selector = string("test_id="); append_arg(&mut selector, rest, i + 1u); i = i + 2u; continue
        }
        if(tok.equals(&string_view("--index")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--index"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --index"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --index")
            node_index = v
            i = i + 2u; continue
        }
        if(tok.equals(&string_view("--button")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--button"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --button"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --button")
            button = v as i64
            i = i + 2u; continue
        }
        if(tok.equals(&string_view("--to-x")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--to-x"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --to-x"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --to-x")
            tox = v as i64; have_to = true; i = i + 2u; continue
        }
        if(tok.equals(&string_view("--to-y")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--to-y"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --to-y"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --to-y")
            toy = v as i64; have_to = true; i = i + 2u; continue
        }
        if(tok.equals(&string_view("--to")) && i + 1u < rest.size()) {
            var pair = arg_view(rest, i + 1u)
            var comma = pair.find_or_npos(&string_view(","))
            if(comma == std::NPOS) { return usage_error("--to needs X,Y") }
            var px = parse_int_flag(pair.subview(0u, comma), string_view("--to-x"))
            var py = parse_int_flag(pair.subview(comma + 1u, pair.size()), string_view("--to-y"))
            if(px is Result.Err || py is Result.Err) { return usage_error("--to needs X,Y") }
            var Ok(vx) = px else return usage_error("bad --to")
            var Ok(vy) = py else return usage_error("bad --to")
            tox = vx as i64; toy = vy as i64; have_to = true; i = i + 2u; continue
        }
        if(tok.equals(&string_view("--dx")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--dx"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --dx"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --dx")
            dx = v as i64; have_delta = true; i = i + 2u; continue
        }
        if(tok.equals(&string_view("--dy")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--dy"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --dy"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --dy")
            dy = v as i64; have_delta = true; i = i + 2u; continue
        }
        if(selector.size() == 0u) { selector = string(tok); i = i + 1u; continue }
        return usage_error("gesture takes one selector")
    }
    if(selector.size() == 0u) { return usage_error("gesture needs a node id or selector") }
    if(kind == 1u && !have_to) { return usage_error("drag needs --to X,Y or --to-x/--to-y") }
    if(kind == 2u && !have_delta) { dx = 0i64; dy = 120i64 }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var id_r = resolve_node_id(&mut client, selector.to_view(), node_index)
    if(id_r is Result.Err) { var Err(e) = id_r else return usage_error("gesture failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(id) = id_r else return usage_error("gesture failed")
    var params = string()
    params.append('{')
    var first = true
    json_add_string(&mut params, &mut first, string_view("node_id"), id.to_view())
    add_window_param(&mut params, &mut first, window.to_view())
    if(kind == 1u) {
        json_add_i64(&mut params, &mut first, string_view("to_x"), tox)
        json_add_i64(&mut params, &mut first, string_view("to_y"), toy)
    }
    if(kind == 2u) {
        json_add_i64(&mut params, &mut first, string_view("dx"), dx)
        json_add_i64(&mut params, &mut first, string_view("dy"), dy)
    }
    if(button != 1i64) { json_add_i64(&mut params, &mut first, string_view("button"), button) }
    params.append('}')
    var got = client.call(method, params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("input gesture failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("input gesture failed")
    var human = string("gesture queued for ")
    human.append_string(&id)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_clock(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() == 0u) { return usage_error("clock needs get|pause|resume|step|set") }
    var what = arg_view(rest, 0u)
    var method = string("clock.")
    method.append_view(&what)
    var params = string("{}")
    if(what.equals(&string_view("step"))) {
        if(rest.size() < 2u) { return usage_error("clock step needs milliseconds") }
        var parsed = parse_int_flag(arg_view(rest, 1u), string_view("advance_ms"))
        if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad advance"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(v) = parsed else return usage_error("bad advance")
        params = string("{\"advance_ms\":")
        params.append_integer(v as bigint)
        params.append('}')
    } else if(what.equals(&string_view("set"))) {
        if(rest.size() < 2u) { return usage_error("clock set needs milliseconds") }
        var parsed = parse_int_flag(arg_view(rest, 1u), string_view("time_ms"))
        if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad time"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(v) = parsed else return usage_error("bad time")
        params = string("{\"time_ms\":")
        params.append_integer(v as bigint)
        params.append('}')
    } else if(!(what.equals(&string_view("get")) || what.equals(&string_view("pause")) || what.equals(&string_view("resume")))) {
        return usage_error("clock supports get|pause|resume|step|set")
    }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call(method.to_view(), params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("clock failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("clock failed")
    var human = string("clock ")
    human.append_view(&what)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_animation(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() == 0u) { return usage_error("animation needs state|pause|resume|seek|step") }
    var what = arg_view(rest, 0u)
    var method = string("animation.")
    method.append_view(&what)
    var params = string("{}")
    if(what.equals(&string_view("seek")) || what.equals(&string_view("step"))) {
        if(rest.size() < 2u) { return usage_error("animation seek/step needs milliseconds") }
        var parsed = parse_int_flag(arg_view(rest, 1u), string_view("ms"))
        if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad milliseconds"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(v) = parsed else return usage_error("bad milliseconds")
        if(what.equals(&string_view("seek"))) {
            params = string("{\"time_ms\":")
        } else {
            params = string("{\"advance_ms\":")
        }
        params.append_integer(v as bigint)
        params.append('}')
    } else if(!(what.equals(&string_view("state")) || what.equals(&string_view("pause")) || what.equals(&string_view("resume")))) {
        return usage_error("animation supports state|pause|resume|seek|step")
    }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call(method.to_view(), params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("animation failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("animation failed")
    var human = string("animation ")
    human.append_view(&what)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func png_signature_ok(bytes : &vector<u8>) : bool {
    if(bytes.size() < 8u) { return false }
    var sig : [8]u8 = [0x89u8, 0x50u8, 0x4Eu8, 0x47u8, 0x0Du8, 0x0Au8, 0x1Au8, 0x0Au8]
    var i : size_t = 0u
    while(i < 8u) {
        if(bytes.at(i) != sig[i]) { return false }
        i = i + 1u
    }
    return true
}

func cmd_inspector(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var sub = string_view("get")
    var enabled = false
    var has_enabled = false
    var pick = false
    var has_pick = false
    var panel = false
    var has_panel = false
    var layers = string()
    var select = string()
    var clear = false
    var i : size_t = 0u
    if(rest.size() > 0u) {
        var first = arg_view(rest, 0u)
        if(first.equals(&string_view("get"))) { sub = string_view("get"); i = 1u }
        else if(first.equals(&string_view("set")) || first.equals(&string_view("on")) || first.equals(&string_view("off"))) {
            sub = string_view("set")
            if(first.equals(&string_view("on"))) { enabled = true; has_enabled = true }
            if(first.equals(&string_view("off"))) { enabled = false; has_enabled = true }
            i = 1u
        } else { return usage_error("inspector takes get|set|on|off") }
    }
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        if(tok.equals(&string_view("--enabled"))) { enabled = true; has_enabled = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--disabled")) || tok.equals(&string_view("--disable"))) { enabled = false; has_enabled = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--pick"))) { pick = true; has_pick = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--no-pick"))) { pick = false; has_pick = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--panel"))) { panel = true; has_panel = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--no-panel"))) { panel = false; has_panel = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--clear"))) { clear = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--layers")) && i + 1u < rest.size()) { layers = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.starts_with(&string_view("--layers="))) { layers = string(tok.subview(9u, tok.size())); i = i + 1u; continue }
        if(tok.equals(&string_view("--select")) && i + 1u < rest.size()) { select = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.starts_with(&string_view("--select="))) { select = string(tok.subview(9u, tok.size())); i = i + 1u; continue }
        return usage_error("inspector: unknown argument")
    }
    var method = string("inspector.")
    method.append_view(&sub)
    var params = string()
    params.append('{')
    var firstf = true
    if(sub.equals(&string_view("set"))) {
        if(has_enabled) { json_add_bool(&mut params, &mut firstf, string_view("enabled"), enabled) }
        if(has_pick) { json_add_bool(&mut params, &mut firstf, string_view("pick"), pick) }
        if(has_panel) { json_add_bool(&mut params, &mut firstf, string_view("panel"), panel) }
        if(clear) { json_add_bool(&mut params, &mut firstf, string_view("clear_selection"), true) }
        if(layers.size() > 0u) {
            if(layers.to_view().equals(&string_view("all")) || layers.to_view().equals(&string_view("none"))) {
                json_add_string(&mut params, &mut firstf, string_view("layers"), layers.to_view())
            } else {
                // Comma list -> object of booleans.
                if(!firstf) { params.append(',') }
                firstf = false
                params.append_view("\"layers\":{")
                var lfirst = true
                var start : size_t = 0u
                var k : size_t = 0u
                while(k <= layers.size()) {
                    var at_end2 = k == layers.size()
                    var ch : u8 = 44u8
                    if(!at_end2) { ch = unsafe(layers.data()[k]) as u8 }
                    if(ch == 44u8) {
                        if(k > start) {
                            var nm = layers.to_view().subview(start, k)
                            if(!lfirst) { params.append(',') }
                            lfirst = false
                            params.append('"'); params.append_view(&nm); params.append_view("\":true")
                        }
                        start = k + 1u
                    }
                    k = k + 1u
                }
                params.append('}')
            }
        }
        if(select.size() > 0u) { json_add_string(&mut params, &mut firstf, string_view("select"), select.to_view()) }
    }
    params.append('}')
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call(method.to_view(), params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("inspector failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("inspector failed")
    var on = json_get_bool(&result, "enabled")
    var mask = json_get_i64(&result, "mask")
    var pk = json_get_bool(&result, "pick")
    var pn = json_get_bool(&result, "panel")
    var key = json_get_string(&result, "key")
    var test_id = json_get_string(&result, "test_id")
    var human = string("inspector enabled=")
    if(on) { human.append_view("true") } else { human.append_view("false") }
    human.append_view(" mask="); human.append_integer(mask as bigint)
    human.append_view(" pick="); if(pk) { human.append_view("true") } else { human.append_view("false") }
    human.append_view(" panel="); if(pn) { human.append_view("true") } else { human.append_view("false") }
    if(test_id.size() > 0u) {
        human.append_view(" test_id="); human.append_string(&test_id)
        human.append_view(" key="); human.append_string(&key)
    }
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_screenshot(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var out_path = string()
    var scale = 1i64
    var overlay = false
    var window = string()
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        var wn = take_window_flag(rest, i, &mut window)
        if(wn > 0u) { i = i + wn; continue }
        if(tok.equals(&string_view("--out")) && i + 1u < rest.size()) { out_path = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.equals(&string_view("--scale")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--scale"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --scale"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --scale")
            scale = v as i64
            i = i + 2u
            continue
        }
        if(tok.equals(&string_view("--overlay")) || tok.equals(&string_view("--include-overlay"))) { overlay = true; i = i + 1u; continue }
        if(tok.starts_with(&string_view("--out="))) { out_path = string(tok.subview(6u, tok.size())); i = i + 1u; continue }
        if(tok.starts_with(&string_view("--scale="))) {
            var parsed = parse_int_flag(tok.subview(8u, tok.size()), string_view("--scale"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --scale"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --scale")
            scale = v as i64
            i = i + 1u
            continue
        }
        return usage_error("screenshot: unknown argument")
    }
    if(out_path.size() == 0u) { return usage_error("screenshot needs --out FILE") }
    if(scale < 1i64 || scale > 4i64) { return usage_error("--scale must be 1..4") }
    var params = string()
    params.append('{')
    var first = true
    json_add_i64(&mut params, &mut first, string_view("scale"), scale)
    json_add_bool(&mut params, &mut first, string_view("include_overlay"), overlay)
    add_window_param(&mut params, &mut first, window.to_view())
    params.append('}')
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call("screenshot", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("screenshot failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("screenshot failed")
    var b64 = json_get_string(&result, "png_base64")
    if(b64.size() == 0u) { return Result.Err<Outcome, UiCliError>(UiCliError.Protocol("screenshot result has no png_base64")) }
    var decoded = encoding::base64_decode(b64.to_view())
    if(decoded is Result.Err) { return Result.Err<Outcome, UiCliError>(UiCliError.Protocol("screenshot png_base64 is not valid Base64")) }
    var Ok(bytes) = decoded else return Result.Err<Outcome, UiCliError>(UiCliError.Protocol("screenshot png_base64 is not valid Base64"))
    if(!png_signature_ok(&bytes)) { return Result.Err<Outcome, UiCliError>(UiCliError.Protocol("screenshot bytes are not a PNG")) }
    var pb = path::PathBuf.from(out_path.to_view())
    var wrote = fs::write(&pb.as_path(), bytes.as_span())
    if(wrote is Result.Err) { return Result.Err<Outcome, UiCliError>(UiCliError.Io("cannot write screenshot output file")) }
    var width = json_get_i64(&result, "width")
    var height = json_get_i64(&result, "height")
    var frame = json_get_i64(&result, "frame")
    var out_scale = json_get_i64(&result, "scale")
    var hash = json_get_string(&result, "hash")
    var png_bytes = json_get_i64(&result, "png_bytes")
    var raw = string()
    raw.append('{')
    var rf = true
    json_add_string(&mut raw, &mut rf, string_view("path"), out_path.to_view())
    json_add_i64(&mut raw, &mut rf, string_view("width"), width)
    json_add_i64(&mut raw, &mut rf, string_view("height"), height)
    json_add_i64(&mut raw, &mut rf, string_view("frame"), frame)
    json_add_i64(&mut raw, &mut rf, string_view("scale"), out_scale)
    json_add_string(&mut raw, &mut rf, string_view("hash"), hash.to_view())
    json_add_i64(&mut raw, &mut rf, string_view("png_bytes"), png_bytes)
    json_add_bool(&mut raw, &mut rf, string_view("overlay"), overlay)
    raw.append('}')
    var human = string("wrote ")
    human.append_string(&out_path)
    human.append_view(" (")
    human.append_integer(width as bigint)
    human.append('x')
    human.append_integer(height as bigint)
    human.append_view(" frame=")
    human.append_integer(frame as bigint)
    human.append_view(" hash=")
    human.append_string(&hash)
    human.append(')')
    return Result.Ok<Outcome, UiCliError>(ok_raw(raw, human))
}

func cmd_unsupported(reason : string_view) : Result<Outcome, UiCliError> {
    return Result.Err<Outcome, UiCliError>(UiCliError.Unsupported(string(reason)))
}

func cmd_audit(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var params = string()
    var first = true
    var min_target = 0i64
    var preferred_target = 0i64
    var contrast = true
    var headings = true
    var window = string()
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        var wn = take_window_flag(rest, i, &mut window)
        if(wn > 0u) { i = i + wn; continue }
        if(tok.equals(&string_view("--min-target")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--min-target"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --min-target"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --min-target")
            min_target = v as i64
            i = i + 2u
            continue
        }
        if(tok.equals(&string_view("--preferred-target")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--preferred-target"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --preferred-target"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --preferred-target")
            preferred_target = v as i64
            i = i + 2u
            continue
        }
        if(tok.equals(&string_view("--no-contrast"))) { contrast = false; i = i + 1u; continue }
        if(tok.equals(&string_view("--no-headings"))) { headings = false; i = i + 1u; continue }
        return usage_error("audit: unknown argument")
    }
    params.append('{')
    if(min_target > 0i64) { json_add_i64(&mut params, &mut first, string_view("min_target"), min_target) }
    if(preferred_target > 0i64) { json_add_i64(&mut params, &mut first, string_view("preferred_target"), preferred_target) }
    json_add_bool(&mut params, &mut first, string_view("contrast"), contrast)
    json_add_bool(&mut params, &mut first, string_view("headings"), headings)
    add_window_param(&mut params, &mut first, window.to_view())
    params.append('}')
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call("audit.run", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("audit.run failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("audit.run failed")
    var raw = json::stringify(&result)
    var passed = json_get_bool(&result, "passed")
    var errors = json_get_i64(&result, "errors")
    var warnings = json_get_i64(&result, "warnings")
    var infos = json_get_i64(&result, "infos")
    var count = json_get_i64(&result, "count")
    var human = string("audit ")
    if(passed) { human.append_view("PASS") } else { human.append_view("FAIL") }
    human.append_view(" errors=")
    human.append_integer(errors as bigint)
    human.append_view(" warnings=")
    human.append_integer(warnings as bigint)
    human.append_view(" infos=")
    human.append_integer(infos as bigint)
    human.append_view(" findings=")
    human.append_integer(count as bigint)
    var exit_code = EXIT_OK
    if(!passed) { exit_code = EXIT_GATE }
    return Result.Ok<Outcome, UiCliError>(gate_outcome(raw, human, exit_code))
}

func cmd_perf(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var window = 120i64
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        if(tok.equals(&string_view("--window")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--window"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --window"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --window")
            window = v as i64
            i = i + 2u
            continue
        }
        return usage_error("perf: unknown argument")
    }
    var params = string()
    params.append('{')
    var first = true
    json_add_i64(&mut params, &mut first, string_view("window"), window)
    params.append('}')
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call("perf.stats", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("perf.stats failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("perf.stats failed")
    var count = json_get_i64(&result, "count")
    var p50 = 0.0
    var p95 = 0.0
    var p99 = 0.0
    var summary = json_field(&result, "summary")
    if(summary != null) {
        var frame_us = json_field(unsafe(&*summary), "frame_us")
        if(frame_us != null) {
            p50 = json_get_double(unsafe(&*frame_us), "p50")
            p95 = json_get_double(unsafe(&*frame_us), "p95")
            p99 = json_get_double(unsafe(&*frame_us), "p99")
        }
    }
    var human = string("perf frames=")
    human.append_integer(count as bigint)
    human.append_view(" frame_us p50=")
    human.append_double_fixed(p50, 2, true)
    human.append_view(" p95=")
    human.append_double_fixed(p95, 2, true)
    human.append_view(" p99=")
    human.append_double_fixed(p99, 2, true)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_capture(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() == 0u) { return usage_error("capture needs start|stop|replay") }
    var sub = arg_view(rest, 0u)
    var params = string()
    if(sub.equals(&string_view("start"))) {
        var capture_path = string()
        var fps = 0i64
        var max_frames = 16i64
        var include_input = false
        var include_screenshots = true
        var window = string()
        var i : size_t = 1u
        while(i < rest.size()) {
            var tok = arg_view(rest, i)
            var wn = take_window_flag(rest, i, &mut window)
            if(wn > 0u) { i = i + wn; continue }
            if(tok.equals(&string_view("--path")) && i + 1u < rest.size()) { capture_path = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
            if(tok.starts_with(&string_view("--path="))) { capture_path = string(tok.subview(7u, tok.size())); i = i + 1u; continue }
            if(tok.equals(&string_view("--fps")) && i + 1u < rest.size()) {
                var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--fps"))
                if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --fps"); return Result.Err<Outcome, UiCliError>(e) }
                var Ok(v) = parsed else return usage_error("bad --fps")
                fps = v as i64
                i = i + 2u
                continue
            }
            if(tok.equals(&string_view("--max-frames")) && i + 1u < rest.size()) {
                var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--max-frames"))
                if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --max-frames"); return Result.Err<Outcome, UiCliError>(e) }
                var Ok(v) = parsed else return usage_error("bad --max-frames")
                max_frames = v as i64
                i = i + 2u
                continue
            }
            if(tok.equals(&string_view("--include-input"))) { include_input = true; i = i + 1u; continue }
            if(tok.equals(&string_view("--no-screenshots"))) { include_screenshots = false; i = i + 1u; continue }
            return usage_error("capture start: unknown argument")
        }
        if(capture_path.size() == 0u) { return usage_error("capture start needs --path DIR") }
        params.append('{')
        var first = true
        json_add_string(&mut params, &mut first, string_view("path"), capture_path.to_view())
        json_add_i64(&mut params, &mut first, string_view("fps"), fps)
        json_add_i64(&mut params, &mut first, string_view("max_frames"), max_frames)
        json_add_bool(&mut params, &mut first, string_view("include_input"), include_input)
        json_add_bool(&mut params, &mut first, string_view("include_screenshots"), include_screenshots)
        add_window_param(&mut params, &mut first, window.to_view())
        params.append('}')
    } else if(sub.equals(&string_view("stop"))) {
        params.append_view("{}")
    } else if(sub.equals(&string_view("replay"))) {
        var capture_id = string()
        var i : size_t = 1u
        while(i < rest.size()) {
            var tok = arg_view(rest, i)
            if(tok.equals(&string_view("--capture-id")) && i + 1u < rest.size()) { capture_id = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
            return usage_error("capture replay: unknown argument")
        }
        params.append('{')
        var first = true
        if(capture_id.size() > 0u) { json_add_string(&mut params, &mut first, string_view("capture_id"), capture_id.to_view()) }
        params.append('}')
    } else {
        return usage_error("capture needs start|stop|replay")
    }
    var method = string("capture.")
    method.append_view(&sub)
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call(method.to_view(), params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("capture failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("capture failed")
    var human = string("capture ")
    human.append_view(&sub)
    if(sub.equals(&string_view("start"))) {
        var capture_id = json_get_string(&result, "capture_id")
        human.append_view(" id=")
        human.append_string(&capture_id)
    } else if(sub.equals(&string_view("stop"))) {
        var frames = json_get_i64(&result, "frames")
        var png_files = json_get_i64(&result, "png_files")
        human.append_view(" frames=")
        human.append_integer(frames as bigint)
        human.append_view(" png=")
        human.append_integer(png_files as bigint)
    }
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_record(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var out_dir = string()
    var seconds = 1i64
    var fps = 0i64
    var max_frames = 16i64
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        if(tok.equals(&string_view("--out")) && i + 1u < rest.size()) { out_dir = string(arg_view(rest, i + 1u)); i = i + 2u; continue }
        if(tok.equals(&string_view("--seconds")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--seconds"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --seconds"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --seconds")
            seconds = v as i64
            i = i + 2u
            continue
        }
        if(tok.equals(&string_view("--fps")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--fps"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --fps"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --fps")
            fps = v as i64
            i = i + 2u
            continue
        }
        if(tok.equals(&string_view("--max-frames")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--max-frames"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --max-frames"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --max-frames")
            max_frames = v as i64
            i = i + 2u
            continue
        }
        return usage_error("record: unknown argument")
    }
    if(out_dir.size() == 0u) { return usage_error("record needs --out DIR") }
    if(seconds < 0i64 || seconds > 60i64) { return usage_error("--seconds must be 0..60") }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var start_params = string()
    start_params.append('{')
    var sf = true
    json_add_string(&mut start_params, &mut sf, string_view("path"), out_dir.to_view())
    json_add_i64(&mut start_params, &mut sf, string_view("fps"), fps)
    json_add_i64(&mut start_params, &mut sf, string_view("max_frames"), max_frames)
    start_params.append('}')
    var started = client.call("capture.start", start_params.to_view())
    if(started is Result.Err) { var Err(e) = started else return usage_error("capture.start failed"); return Result.Err<Outcome, UiCliError>(e) }
    process::sleep_ms((seconds * 1000i64) as int)
    var stopped = client.call0("capture.stop")
    if(stopped is Result.Err) { var Err(e) = stopped else return usage_error("capture.stop failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = stopped else return usage_error("capture.stop failed")
    var frames = json_get_i64(&result, "frames")
    var human = string("recorded ")
    human.append_integer(frames as bigint)
    human.append_view(" frame(s) into ")
    human.append_string(&out_dir)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_log(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var limit = 50i64
    var since = 0i64
    var have_since = false
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        if(tok.equals(&string_view("--limit")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--limit"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --limit"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --limit")
            limit = v as i64
            i = i + 2u
            continue
        }
        if(tok.equals(&string_view("--since")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--since"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --since"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --since")
            if(v < 0) { return usage_error("--since must be >= 0") }
            since = v as i64
            have_since = true
            i = i + 2u
            continue
        }
        return usage_error("log: unknown argument")
    }
    var params = string()
    params.append('{')
    var first = true
    json_add_i64(&mut params, &mut first, string_view("limit"), limit)
    if(have_since) { json_add_i64(&mut params, &mut first, string_view("since"), since) }
    params.append('}')
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call("log.tail", params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("log.tail failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("log.tail failed")
    var count = json_get_i64(&result, "count")
    var human = string("log records=")
    human.append_integer(count as bigint)
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_events(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var count = 1i64
    var wait_ms = g.timeout_ms
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        if(tok.equals(&string_view("--count")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--count"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --count"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --count")
            count = v as i64
            i = i + 2u
            continue
        }
        if(tok.equals(&string_view("--wait-ms")) && i + 1u < rest.size()) {
            var parsed = parse_u64_flag(arg_view(rest, i + 1u), string_view("--wait-ms"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --wait-ms"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --wait-ms")
            wait_ms = v
            i = i + 2u
            continue
        }
        return usage_error("events: unknown argument")
    }
    if(count < 1i64 || count > 256i64) { return usage_error("--count must be 1..256") }
    var params = string()
    params.append_view("{\"kinds\":[\"frame\",\"error\",\"window\",\"a11y\",\"log\"]}")
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var sub = client.call("events.subscribe", params.to_view())
    if(sub is Result.Err) { var Err(e) = sub else return usage_error("events.subscribe failed"); return Result.Err<Outcome, UiCliError>(e) }
    var events = string("[")
    var got : i64 = 0i64
    var start = now_ms()
    while(got < count && now_ms() - start < wait_ms as i64) {
        var line = client.recv_line()
        if(line is Result.Err) {
            var Err(e) = line else return usage_error("event read failed")
            if(e is UiCliError.Timeout) {
                if(got > 0i64) { break }
                return Result.Err<Outcome, UiCliError>(e)
            }
            return Result.Err<Outcome, UiCliError>(e)
        }
        var Ok(text) = line else return usage_error("event read failed")
        if(got > 0i64) { events.append(',') }
        events.append_view(text.to_view())
        got = got + 1i64
    }
    events.append(']')
    var _ = client.call0("events.unsubscribe")
    var raw = string()
    raw.append_view("{\"subscribed\":true,\"count\":")
    raw.append_integer(got as bigint)
    raw.append_view(",\"events\":")
    raw.append_string(&events)
    raw.append_view(",\"truncated\":")
    if(got < count) { raw.append_view("true") } else { raw.append_view("false") }
    raw.append('}')
    var human = string("received ")
    human.append_integer(got as bigint)
    human.append_view(" event(s)")
    return Result.Ok<Outcome, UiCliError>(ok_raw(raw, human))
}

func cmd_shutdown(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() > 0u) { return usage_error("shutdown takes no arguments") }
    var watched = string()
    if(g.pid > 0) {
        watched = discovery_path_for(g.pid)
    } else if(g.discovery.size() > 0u) {
        watched = g.discovery.copy()
    }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    var got = client.call0("shutdown")
    if(got is Result.Err) { var Err(e) = got else return usage_error("shutdown failed"); return Result.Err<Outcome, UiCliError>(e) }
    var removed = false
    if(watched.size() > 0u) {
        var deadline = now_ms() + g.timeout_ms as i64
        while(now_ms() < deadline) {
            var pb = path::PathBuf.from(watched.to_view())
            if(!fs::exists(&pb.as_path())) { removed = true; break }
            process::sleep_ms(20)
        }
    }
    var raw = string("{\"shutdown\":true,\"discovery_removed\":")
    if(removed) { raw.append_view("true") } else { raw.append_view("false") }
    raw.append_view(",\"pid\":")
    raw.append_integer(g.pid as bigint)
    raw.append('}')
    var human = string("shutdown requested")
    if(watched.size() > 0u) {
        if(removed) { human.append_view("; discovery removed") } else { human.append_view("; discovery still present") }
    }
    return Result.Ok<Outcome, UiCliError>(ok_raw(raw, human))
}

func free_port() : Result<u16, UiCliError> {
    var bound = net::TcpListener.bind("127.0.0.1", 0u16)
    if(bound is Result.Err) { return Result.Err<u16, UiCliError>(UiCliError.App(0, string("Internal"), string("cannot list a free TCP port"), string())) }
    var Ok(listener) = bound else return Result.Err<u16, UiCliError>(UiCliError.App(0, string("Internal"), string("cannot list a free TCP port"), string()))
    var addr = listener.local_addr()
    if(addr is Result.Err) { return Result.Err<u16, UiCliError>(UiCliError.App(0, string("Internal"), string("cannot read the free TCP port"), string())) }
    var Ok(a) = addr else return Result.Err<u16, UiCliError>(UiCliError.App(0, string("Internal"), string("cannot read the free TCP port"), string()))
    return Result.Ok<u16, UiCliError>(a.port)
}

func discovery_exists(pid : int) : bool {
    var path_text = discovery_path_for(pid)
    var pb = path::PathBuf.from(path_text.to_view())
    return fs::exists(&pb.as_path())
}

func cmd_run_windows(app_path : string, app_args : vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var res : Result<Outcome, UiCliError> = Result.Err<Outcome, UiCliError>(UiCliError.Usage(string("run is not supported on this platform")))
    comptime if(def.windows) {
        res = cmd_run_windows_impl(app_path, app_args, g)
    }
    return res
}

if(def.windows) {
    func cmd_run_windows_impl(app_path : string, app_args : vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
        var spawned = spawn_detached(app_path.to_view(), &app_args)
        if(spawned is Result.Err) {
            var Err(e) = spawned else return usage_error("cannot launch app")
            return Result.Err<Outcome, UiCliError>(e)
        }
        var Ok(child) = spawned else return usage_error("cannot launch app")
        var pid = child.pid()
        var deadline = now_ms() + g.timeout_ms as i64
        var ready = false
        var exited : i64 = -1i64
        var has_exited = false
        while(now_ms() < deadline) {
            if(discovery_exists(pid)) {
                var loaded = find_discovery(pid)
                if(loaded is Result.Ok) { ready = true; break }
            }
            var ended = child.try_exit_code()
            if(ended is Option.Some) {
                var Some(code) = ended else return usage_error("no exit code")
                exited = code as i64
                has_exited = true
                break
            }
            process::sleep_ms(25)
        }
        if(has_exited) {
            var msg = string("app exited before writing discovery (exit ")
            msg.append_integer(exited as bigint)
            msg.append(')')
            return Result.Err<Outcome, UiCliError>(UiCliError.App(0, string("LaunchFailed"), msg, string()))
        }
        if(!ready) {
            child.kill()
            var msg = string("no discovery for app pid ")
            msg.append_integer(pid as bigint)
            msg.append_view(" within the timeout (does the app understand --ui-debug-port?)")
            return Result.Err<Outcome, UiCliError>(UiCliError.Timeout(msg))
        }
        var loaded = find_discovery(pid)
        if(loaded is Result.Err) { var Err(e) = loaded else return usage_error("discovery failed"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(d) = loaded else return usage_error("discovery failed")
        var opened_run = open_from_discovery(&d, g.rpc_timeout_ms)
        var ready_run = await_client(opened_run, g)
        if(ready_run is Result.Err) {
            child.kill()
            var Err(e) = ready_run else return usage_error("debug server not ready")
            return Result.Err<Outcome, UiCliError>(e)
        }
        var raw = string()
        raw.append('{')
        var rf = true
        json_add_i64(&mut raw, &mut rf, string_view("pid"), d.pid as i64)
        json_add_i64(&mut raw, &mut rf, string_view("port"), d.port as i64)
        json_add_string(&mut raw, &mut rf, string_view("token"), d.token.to_view())
        json_add_string(&mut raw, &mut rf, string_view("protocol"), d.protocol.to_view())
        json_add_i64(&mut raw, &mut rf, string_view("protocol_version"), d.protocol_version as i64)
        json_add_i64(&mut raw, &mut rf, string_view("started_ms"), d.started_ms)
        json_add_string(&mut raw, &mut rf, string_view("exe"), app_path.to_view())
        raw.append('}')
        var human = string("launched pid=")
        human.append_integer(pid as bigint)
        human.append_view(" port=")
        human.append_uinteger(d.port as ubigint)
        return Result.Ok<Outcome, UiCliError>(ok_raw(raw, human))
    }
}

func cmd_run(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var debug_port = 0u16
    var auto_port = true
    var inherit_io = false
    var app_path = string()
    var app_args = vector<string>()
    var i : size_t = 0u
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        if(app_path.size() > 0u) {
            if(tok.equals(&string_view("--"))) { i = i + 1u; continue }
            app_args.push(string(tok))
            i = i + 1u
            continue
        }
        if(tok.equals(&string_view("--debug-port")) && i + 1u < rest.size()) {
            var parsed = parse_int_flag(arg_view(rest, i + 1u), string_view("--debug-port"))
            if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad --debug-port"); return Result.Err<Outcome, UiCliError>(e) }
            var Ok(v) = parsed else return usage_error("bad --debug-port")
            if(v <= 0 || v > 65535) { return usage_error("--debug-port must be 1..65535") }
            debug_port = v as u16
            i = i + 2u
            continue
        }
        if(tok.equals(&string_view("--no-auto-port"))) { auto_port = false; i = i + 1u; continue }
        if(tok.equals(&string_view("--inherit"))) { inherit_io = true; i = i + 1u; continue }
        if(tok.equals(&string_view("--"))) { i = i + 1u; continue }
        if(tok.starts_with(&string_view("-"))) { return usage_error("run: unknown option before the app path") }
        app_path = string(tok)
        i = i + 1u
    }
    if(app_path.size() == 0u) { return usage_error("run needs an app path") }
    var has_port_arg = false
    var j : size_t = 0u
    while(j < app_args.size()) {
        var a = arg_view(&app_args, j)
        if(a.starts_with(&string_view("--ui-debug-port="))) { has_port_arg = true }
        j = j + 1u
    }
    if(debug_port == 0u && !has_port_arg && auto_port) {
        var picked = free_port()
        if(picked is Result.Err) { var Err(e) = picked else return usage_error("cannot pick a port"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(port) = picked else return usage_error("cannot pick a port")
        debug_port = port
    }
    if(debug_port != 0u && !has_port_arg) {
        var arg = string("--ui-debug-port=")
        arg.append_uinteger(debug_port as ubigint)
        app_args.push(arg)
    }
    if(def.windows) {
        return cmd_run_windows(app_path, app_args, g)
    }
    var command = process::Command.new(std::str.make_view(app_path.to_view()))
    j = 0u
    while(j < app_args.size()) {
        command.arg(std::str.make_view(arg_view(&app_args, j)))
        j = j + 1u
    }
    if(inherit_io) {
        command.stdin(process::Stdio.Inherit())
        command.stdout(process::Stdio.Inherit())
        command.stderr(process::Stdio.Inherit())
    } else {
        command.stdin(process::Stdio.Null())
        command.stdout(process::Stdio.Null())
        command.stderr(process::Stdio.Null())
    }
    var spawned = command.spawn()
    if(spawned is Result.Err) { var Err(e) = spawned else return usage_error("cannot launch app"); return Result.Err<Outcome, UiCliError>(UiCliError.App(0, string("LaunchFailed"), string("cannot launch the app"), string())) }
    var Ok(child) = spawned else return Result.Err<Outcome, UiCliError>(UiCliError.App(0, string("LaunchFailed"), string("cannot launch the app"), string()))
    var pid = process::child_pid(&mut child)
    var deadline = now_ms() + g.timeout_ms as i64
    var ready = false
    var exited : i64 = -1i64
    while(now_ms() < deadline) {
        if(discovery_exists(pid)) {
            var loaded = find_discovery(pid)
            if(loaded is Result.Ok) { ready = true; break }
        }
        var ended = process::try_wait(&mut child)
        if(ended is Result.Ok) {
            var Ok(state) = ended else return usage_error("wait failed")
            if(state is Option.Some) {
                var Some(status) = state else return usage_error("wait failed")
                var code = status.code()
                if(code is Option.Some) {
                    var Some(c) = code else return usage_error("no exit code")
                    exited = c as i64
                } else {
                    exited = -2i64
                }
                break
            }
        }
        process::sleep_ms(25)
    }
    if(exited >= 0i64 || exited == -2i64) {
        var msg = string("app exited before writing discovery (exit ")
        msg.append_integer(exited as bigint)
        msg.append(')')
        return Result.Err<Outcome, UiCliError>(UiCliError.App(0, string("LaunchFailed"), msg, string()))
    }
    if(!ready) {
        var msg = string("no discovery for app pid ")
        msg.append_integer(pid as bigint)
        msg.append_view(" within the timeout (does the app understand --ui-debug-port?)")
        return Result.Err<Outcome, UiCliError>(UiCliError.Timeout(msg))
    }
    var loaded = find_discovery(pid)
    if(loaded is Result.Err) { var Err(e) = loaded else return usage_error("discovery failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(d) = loaded else return usage_error("discovery failed")
    var opened_run = open_from_discovery(&d, g.rpc_timeout_ms)
    var ready_run = await_client(opened_run, g)
    if(ready_run is Result.Err) {
        var _ = process::kill_process(&mut child, 9)
        var Err(e) = ready_run else return usage_error("debug server not ready")
        return Result.Err<Outcome, UiCliError>(e)
    }
    var raw = string()
    raw.append('{')
    var rf = true
    json_add_i64(&mut raw, &mut rf, string_view("pid"), d.pid as i64)
    json_add_i64(&mut raw, &mut rf, string_view("port"), d.port as i64)
    json_add_string(&mut raw, &mut rf, string_view("token"), d.token.to_view())
    json_add_string(&mut raw, &mut rf, string_view("protocol"), d.protocol.to_view())
    json_add_i64(&mut raw, &mut rf, string_view("protocol_version"), d.protocol_version as i64)
    json_add_i64(&mut raw, &mut rf, string_view("started_ms"), d.started_ms)
    json_add_string(&mut raw, &mut rf, string_view("exe"), app_path.to_view())
    raw.append('}')
    var human = string("launched pid=")
    human.append_integer(pid as bigint)
    human.append_view(" port=")
    human.append_uinteger(d.port as ubigint)
    return Result.Ok<Outcome, UiCliError>(ok_raw(raw, human))
}

func cmd_window(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var action = string("list")
    var window = string()
    var i : size_t = 0u
    if(rest.size() > 0u) {
        var first = arg_view(rest, 0u)
        if(first.equals(&string_view("list")) || first.equals(&string_view("focus")) ||
           first.equals(&string_view("close")) || first.equals(&string_view("open"))) {
            action = string(first)
            i = 1u
        }
    }
    while(i < rest.size()) {
        var tok = arg_view(rest, i)
        var wn = take_window_flag(rest, i, &mut window)
        if(wn > 0u) { i = i + wn; continue }
        if(window.size() == 0u && !tok.starts_with(&string_view("-"))) {
            window = string(tok)
            i = i + 1u
            continue
        }
        return usage_error("window: expected list|focus <id>|close <id>|open")
    }
    var opened = connect(g)
    if(opened is Result.Err) { var Err(e) = opened else return usage_error("connect failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(client) = opened else return usage_error("connect failed")
    if(action.to_view().equals(&string_view("list"))) {
        if(window.size() > 0u) { return usage_error("window list takes no window id") }
        var got = client.call0("window.list")
        if(got is Result.Err) { var Err(e) = got else return usage_error("window.list failed"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(result) = got else return usage_error("window.list failed")
        var count = json_array_len(&result, "windows")
        var primary = json_get_string(&result, "primary")
        var focused = json_get_string(&result, "focused")
        var human = string("windows=")
        human.append_uinteger(count as ubigint)
        human.append_view(" primary=")
        human.append_string(&primary)
        human.append_view(" focused=")
        human.append_string(&focused)
        return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
    }
    if(action.to_view().equals(&string_view("open"))) {
        var got = client.call0("window.open")
        if(got is Result.Err) { var Err(e) = got else return usage_error("window.open failed"); return Result.Err<Outcome, UiCliError>(e) }
        var Ok(result) = got else return usage_error("window.open failed")
        return Result.Ok<Outcome, UiCliError>(ok_outcome(result, string("window.open accepted")))
    }
    if(window.size() == 0u) { return usage_error("window focus/close needs a window id") }
    var params = string()
    params.append('{')
    var firstp = true
    add_window_param(&mut params, &mut firstp, window.to_view())
    params.append('}')
    var method = string("window.")
    method.append_view(action.to_view())
    var got = client.call(method.to_view(), params.to_view())
    if(got is Result.Err) { var Err(e) = got else return usage_error("window command failed"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(result) = got else return usage_error("window command failed")
    var applied = json_get_bool(&result, "applied")
    var human = string("window ")
    human.append_view(action.to_view())
    human.append_view(" ")
    human.append_view(window.to_view())
    if(!applied) { human.append_view(" (not applied)") }
    return Result.Ok<Outcome, UiCliError>(ok_outcome(result, human))
}

func cmd_capabilities(rest : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    if(rest.size() > 0u) { return usage_error("capabilities takes no arguments") }
    var raw = string()
    raw.append_view("{\"api\":\"ui.debug.v1\",\"cli\":\"ui_cli\",\"transport\":\"tcp-jsonrpc\",")
    raw.append_view("\"methods\":[\"hello\",\"app.info\",\"tree.snapshot\",\"tree.find\",\"node.inspect\",\"node.highlight\",\"action.invoke\",\"input.pointer\",\"input.click\",\"input.double_click\",\"input.move\",\"input.press\",\"input.release\",\"input.drag\",\"input.scroll\",\"input.key\",\"input.text\",\"input.ime\",\"input.touch\",\"input.status\",\"frame.step\",\"wait.idle\",\"clock.get\",\"clock.pause\",\"clock.resume\",\"clock.step\",\"clock.set\",\"animation.state\",\"animation.pause\",\"animation.resume\",\"animation.seek\",\"animation.step\",\"perf.stats\",\"audit.run\",\"log.tail\",\"events.subscribe\",\"events.unsubscribe\",\"screenshot\",\"overlay.set\",\"overlay.get\",\"inspector.set\",\"inspector.get\",\"capture.start\",\"capture.stop\",\"capture.replay\",\"window.list\",\"window.focus\",\"window.close\",\"window.open\",\"shutdown\"],")
    raw.append_view("\"commands\":[\"run\",\"hello\",\"info\",\"snapshot\",\"tree\",\"find\",\"inspect\",\"highlight\",\"action\",\"click\",\"type\",\"key\",\"hover\",\"drag\",\"scroll\",\"wait\",\"frame\",\"clock\",\"animation\",\"inspector\",\"screenshot\",\"shot\",\"audit\",\"perf\",\"bench\",\"capture\",\"record\",\"replay\",\"log\",\"events\",\"diff\",\"mcp\",\"window\",\"windows\",\"shutdown\",\"capabilities\",\"contract\"],")
    raw.append_view("\"exit_codes\":{\"success\":0,\"usage\":2,\"not_found\":3,\"app_or_protocol\":4,\"timeout\":5,\"gate_failure\":6},")
    raw.append_view("\"remaining\":[\"relay\",\"window.open (app-owned content)\",\"catalog\",\"tokens\",\"fonts\",\"test\"]}")
    return Result.Ok<Outcome, UiCliError>(ok_raw(raw, string("ui_cli ui.debug.v1 client")))
}

func print_usage() {
    out_line("usage: ui_cli <command> [options]")
    out_line("  run <app> [app args] [--debug-port N] [--no-auto-port] [--inherit]")
    out_line("  hello | info | snapshot|tree | find --role|--name|--label|--test-id")
    out_line("  inspect <selector> | action <selector> | click <selector> [--index N] [--button N]")
    out_line("  highlight <selector> [--duration-ms N] [--color HEX] [--layer outline|fill|both] | highlight --clear")
    out_line("  type <selector> <text> | key <chord> | hover <selector>")
    out_line("  drag <selector> --to X,Y [--button N] | scroll <selector> [--dx N] [--dy N]")
    out_line("  wait idle [--timeout-ms N] | frame step")
    out_line("  clock get|pause|resume|step MS|set MS")
    out_line("  animation state|pause|resume|seek MS|step MS")
    out_line("  inspector get|set|on|off [--layers all|none|boxes,layout,...] [--select ID] [--clear]")
    out_line("  screenshot|shot --out FILE [--scale 1..4] [--overlay] [--window ID]")
    out_line("  audit [--window ID] | perf [--window N] | log [--limit N] | events [--count N] [--wait-ms N]")
    out_line("  capture start|stop|replay ... | record --out DIR [--seconds N]")
    out_line("  state snapshot [--out FILE] [--window ID] | state restore FILE [--window ID]")
    out_line("  window list | windows | window focus ID | window close ID | window open")
    out_line("  diff A.png B.png [--max-diff-pixels N]")
    out_line("  mcp (scripts/ui-cli.sh mcp runs the MCP stdio adapter)")
    out_line("  shutdown | capabilities|contract")
    out_line("common: --pid N | --port N --token T | --discovery FILE | --timeout-ms N")
    out_line("        --rpc-timeout-ms N | --json (default) | --human")
}

func dispatch(args : &vector<string>, g : &mut GlobalOpts) : Result<Outcome, UiCliError> {
    var cmd = arg_view(args, 0u)
    var parsed = parse_common(args, 1u, g)
    if(parsed is Result.Err) { var Err(e) = parsed else return usage_error("bad options"); return Result.Err<Outcome, UiCliError>(e) }
    var Ok(rest) = parsed else return usage_error("bad options")
    if(cmd.equals(&string_view("hello"))) { return cmd_hello(&rest, g) }
    if(cmd.equals(&string_view("info"))) { return cmd_info(&rest, g) }
    if(cmd.equals(&string_view("snapshot")) || cmd.equals(&string_view("tree"))) { return cmd_snapshot(&rest, g) }
    if(cmd.equals(&string_view("find"))) { return cmd_find(&rest, g) }
    if(cmd.equals(&string_view("inspect"))) { return cmd_inspect(&rest, g) }
    if(cmd.equals(&string_view("highlight"))) { return cmd_highlight(&rest, g) }
    if(cmd.equals(&string_view("action"))) { return cmd_action(&rest, g) }
    if(cmd.equals(&string_view("click"))) { return cmd_gesture(&rest, g, string_view("input.click"), 0u32) }
    if(cmd.equals(&string_view("type"))) { return cmd_type(&rest, g) }
    if(cmd.equals(&string_view("key"))) { return cmd_key(&rest, g) }
    if(cmd.equals(&string_view("hover"))) { return cmd_gesture(&rest, g, string_view("input.move"), 0u32) }
    if(cmd.equals(&string_view("drag"))) { return cmd_gesture(&rest, g, string_view("input.drag"), 1u32) }
    if(cmd.equals(&string_view("scroll"))) { return cmd_gesture(&rest, g, string_view("input.scroll"), 2u32) }
    if(cmd.equals(&string_view("wait"))) { return cmd_wait(&rest, g) }
    if(cmd.equals(&string_view("frame"))) { return cmd_frame(&rest, g) }
    if(cmd.equals(&string_view("clock"))) { return cmd_clock(&rest, g) }
    if(cmd.equals(&string_view("animation"))) { return cmd_animation(&rest, g) }
    if(cmd.equals(&string_view("inspector"))) { return cmd_inspector(&rest, g) }
    if(cmd.equals(&string_view("screenshot")) || cmd.equals(&string_view("shot"))) { return cmd_screenshot(&rest, g) }
    if(cmd.equals(&string_view("audit"))) { return cmd_audit(&rest, g) }
    if(cmd.equals(&string_view("perf")) || cmd.equals(&string_view("bench"))) { return cmd_perf(&rest, g) }
    if(cmd.equals(&string_view("capture"))) { return cmd_capture(&rest, g) }
    if(cmd.equals(&string_view("record"))) { return cmd_record(&rest, g) }
    if(cmd.equals(&string_view("replay"))) {
        var replay_args = vector<string>()
        replay_args.push(string("replay"))
        var j : size_t = 0u
        while(j < rest.size()) { replay_args.push(string(arg_view(&rest, j))); j = j + 1u }
        return cmd_capture(&replay_args, g)
    }
    if(cmd.equals(&string_view("log"))) { return cmd_log(&rest, g) }
    if(cmd.equals(&string_view("events"))) { return cmd_events(&rest, g) }
    if(cmd.equals(&string_view("shutdown"))) { return cmd_shutdown(&rest, g) }
    if(cmd.equals(&string_view("run"))) { return cmd_run(&rest, g) }
    if(cmd.equals(&string_view("diff"))) {
        return cmd_unsupported(string_view("diff is provided by scripts/ui-cli.sh diff (scripts/ui-diff.py, Python stdlib PNG decode + pixel diff)"))
    }
    if(cmd.equals(&string_view("mcp"))) {
        return cmd_unsupported(string_view("MCP stdio is served by scripts/ui-mcp.py; run it through scripts/ui-cli.sh mcp"))
    }
    if(cmd.equals(&string_view("state"))) {
        return cmd_state(&rest, g)
    }
    if(cmd.equals(&string_view("window")) || cmd.equals(&string_view("windows"))) {
        return cmd_window(&rest, g)
    }
    if(cmd.equals(&string_view("relay"))) {
        return cmd_unsupported(string_view("the native GTK debug host has no WASM DOM bridge or WebSocket relay transport; relay requires a WASM build with --ui-debug"))
    }
    if(cmd.equals(&string_view("capabilities")) || cmd.equals(&string_view("contract"))) { return cmd_capabilities(&rest, g) }
    if(cmd.equals(&string_view("catalog")) || cmd.equals(&string_view("tokens")) || cmd.equals(&string_view("fonts")) || cmd.equals(&string_view("test"))) {
        return Result.Err<Outcome, UiCliError>(UiCliError.Unsupported(string("this command is outside P5.4a")))
    }
    var msg = string("unknown command ")
    msg.append_view(&cmd)
    return usage_error(msg.to_view())
}

func emit_outcome(command : string_view, outcome : &Outcome, g : &GlobalOpts) : int {
    if(g.json) {
        var out = string("{\"ok\":true,\"command\":")
        append_json_string(&mut out, command)
        out.append_view(",\"result\":")
        out.append_string(&outcome.result_json)
        out.append('}')
        out_line(out.to_view())
    } else {
        out_line(outcome.human.to_view())
    }
    return outcome.exit_code
}

func emit_error(command : string_view, e : &UiCliError, g : &GlobalOpts) : int {
    var rc = e.exit_code()
    if(g.json) {
        var out = string("{\"ok\":false,\"command\":")
        append_json_string(&mut out, command)
        out.append_view(",\"error\":{\"code\":")
        append_json_string(&mut out, e.code())
        out.append_view(",\"message\":")
        append_json_string(&mut out, e.message())
        out.append_view(",\"detail\":")
        append_json_string(&mut out, e.detail())
        out.append_view(",\"jsonrpc_code\":")
        out.append_integer(e.jsonrpc_code() as bigint)
        out.append_view("},\"exit_code\":")
        out.append_integer(rc as bigint)
        out.append('}')
        out_line(out.to_view())
    } else {
        var out = string("ui_cli: ")
        out.append_view(&command)
        out.append_view(" failed [")
        out.append_view(e.code())
        out.append_view("] ")
        out.append_view(e.message())
        var detail = e.detail()
        if(detail.size() > 0u) {
            out.append_view(" (")
            out.append_view(&detail)
            out.append(')')
        }
        out_line(out.to_view())
    }
    return rc
}

public func main(argc : int, argv : **char) : int {
    var args = vector<string>()
    var i = 1
    while(i < argc) {
        var view = unsafe(std::string_view.make_no_len(unsafe(argv[i])))
        args.push(string(view))
        i = i + 1
    }
    if(args.size() == 0u) {
        print_usage()
        return EXIT_USAGE_CODE
    }
    var cmd = arg_view(&args, 0u)
    if(cmd.equals(&string_view("--help")) || cmd.equals(&string_view("-h")) || cmd.equals(&string_view("help"))) {
        print_usage()
        return EXIT_OK
    }
    var g = make_global()
    var result = dispatch(&args, &mut g)
    if(result is Result.Ok) {
        var Ok(outcome) = result else return EXIT_USAGE_CODE
        return emit_outcome(cmd, &outcome, &g)
    }
    var Err(e) = result else return EXIT_USAGE_CODE
    return emit_error(cmd, &e, &g)
}




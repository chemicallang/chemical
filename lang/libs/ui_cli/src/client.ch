// ui_cli — real TCP/NDJSON JSON-RPC client for `ui.debug.v1`.
//
// One request per line, one response per line, token at the request top level.
// This file performs no UI work: `Client` owns one socket and the request-id
// sequence; command code lives in the app module.
public namespace ui_cli {

using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

func runtime_dir() : string {
    var out = string()
    var key = string_view("XDG_RUNTIME_DIR")
    var got = std::get_env(&key)
    switch(got) {
        Some(v) => { if(v.size() > 0u) { out.append_string(&v) } }
        None() => { }
    }
    if(out.size() == 0u) { out.append_view("/tmp") }
    return out
}

public func discovery_dir() : string {
    return runtime_dir()
}

public func discovery_path_for(pid : int) : string {
    var dir = runtime_dir()
    var out = string()
    out.append_string(&dir)
    var last = dir.size()
    if(last > 0u && (unsafe(dir.data()[last - 1u]) as u8) != 47u8) {
        out.append('/')
    }
    out.append_view("chemical-ui-")
    out.append_integer(pid as bigint)
    out.append_view(".json")
    return out
}

func file_exists(text : string_view) : bool {
    var pb = path::PathBuf.from(text)
    return fs::exists(&pb.as_path())
}

func pid_alive(pid : int) : bool {
    comptime if(def.linux) {
        var text = string("/proc/")
        text.append_integer(pid as bigint)
        var pb = path::PathBuf.from(text.to_view())
        return fs::exists(&pb.as_path())
    } else {
        return true
    }
}

/// Read + validate one discovery file.
public func load_discovery(path_text : string_view) : Result<Discovery, UiCliError> {
    var pb = path::PathBuf.from(path_text)
    var got = fs::read_to_string(&pb.as_path())
    if(got is Result.Err) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery file not found"))
    }
    var Ok(text) = got else return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery file not found"))
    var parsed = json::parse_with_limit(text.to_view(), 1048576u)
    if(parsed is Result.Err) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery file is not valid JSON"))
    }
    var Ok(root) = parsed else return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery file is not valid JSON"))
    if(!(root is JsonValue.Object)) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery file is not a JSON object"))
    }
    var pid = json_get_i64(&root, "pid")
    var port = json_get_i64(&root, "port")
    var token = json_get_string(&root, "token")
    var protocol = json_get_string(&root, "protocol")
    var version = json_get_i64(&root, "protocol_version")
    var started = json_get_i64(&root, "started_ms")
    if(pid <= 0i64) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery record has no pid"))
    }
    if(port <= 0i64 || port > 65535i64) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery record has no usable port"))
    }
    if(token.size() < 16u) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery record has no usable token"))
    }
    if(!protocol.starts_with(&string_view("ui.debug."))) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery record has an unknown protocol"))
    }
    return Result.Ok<Discovery, UiCliError>(Discovery {
        pid : pid as int,
        port : port as u16,
        token : token,
        protocol : protocol,
        protocol_version : version as int,
        started_ms : started
    })
}

/// Discovery by pid (`$XDG_RUNTIME_DIR/chemical-ui-<pid>.json`).
public func find_discovery(pid : int) : Result<Discovery, UiCliError> {
    if(pid <= 0) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Usage("--pid must be a positive process id"))
    }
    var path_text = discovery_path_for(pid)
    if(!file_exists(path_text.to_view())) {
        var msg = string("no discovery file for pid ")
        msg.append_integer(pid as bigint)
        msg.append_view(" (is the app running with --ui-debug-port?)")
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery(msg))
    }
    return load_discovery(path_text.to_view())
}

/// Pick the only live-looking discovery record in the runtime directory. When
/// more than one exists the caller must choose with --pid; silently guessing
/// would attach to the wrong app.
public func discover_default() : Result<Discovery, UiCliError> {
    var dir = runtime_dir()
    var pb = path::PathBuf.from(dir.to_view())
    var got = fs::read_dir(&pb.as_path())
    if(got is Result.Err) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("runtime directory is not readable"))
    }
    var Ok(entries) = got else return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("runtime directory is not readable"))
    var best = vector<Discovery>()
    var count : size_t = 0u
    var pids = string()
    var i : size_t = 0u
    while(i < entries.size()) {
        var entry = entries.get_ptr(i)
        var name = unsafe(entry.file_name())
        var nv = name.to_view()
        if(nv.starts_with(&string_view("chemical-ui-")) && nv.ends_with(&string_view(".json"))) {
            var entry_path = unsafe(entry.path())
            var loaded = load_discovery(entry_path.as_view())
            if(loaded is Result.Ok) {
                var Ok(d) = loaded else return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("discovery file became unreadable"))
                if(!pid_alive(d.pid)) { i = i + 1u; continue }
                count = count + 1u
                if(count > 1u) { pids.append_view(", ") }
                pids.append_integer(d.pid as bigint)
                if(best.size() == 0u) {
                    best.push(d)
                } else {
                    var current = unsafe(&*best.get_ptr(0u))
                    if(d.started_ms > current.started_ms) {
                        best.clear()
                        best.push(d)
                    }
                }
            }
        }
        i = i + 1u
    }
    if(count == 0u) {
        return Result.Err<Discovery, UiCliError>(UiCliError.Discovery("no chemical-ui discovery file found"))
    }
    if(count > 1u) {
        var msg = string("multiple debug apps found (pids ")
        msg.append_string(&pids)
        msg.append_view("); pass --pid")
        return Result.Err<Discovery, UiCliError>(UiCliError.Usage(msg))
    }
    return Result.Ok<Discovery, UiCliError>(clone_discovery(unsafe(&*best.get_ptr(0u))))
}

// Discovery has owning strings; the default vector is not copyable through the
// generated `.copy()` name, so provide an explicit clone for the usual single
// candidate path.
func clone_discovery(d : &Discovery) : Discovery {
    return Discovery {
        pid : d.pid,
        port : d.port,
        token : d.token.copy(),
        protocol : d.protocol.copy(),
        protocol_version : d.protocol_version,
        started_ms : d.started_ms
    }
}

/// Owning JSON-RPC client. Drop closes the socket.
public struct Client {
    internal var stream : net::TcpStream
    internal var token : string
    internal var next_id : u64
    internal var buffer : string
    internal var timeout_ms : u64

    public func token_view(&self) : string_view { return self.token.to_view() }
    public func next_request_id(&self) : u64 { return self.next_id }

    public func connect(port : u16, token : string_view, timeout_ms : u64) : Result<Client, UiCliError> {
       	if(port == 0u) {
            return Result.Err<Client, UiCliError>(UiCliError.Usage("port must be nonzero"))
        }
        var made = net::TcpStream.connect("127.0.0.1", port)
        if(made is Result.Err) {
            return Result.Err<Client, UiCliError>(UiCliError.Connect("cannot connect to 127.0.0.1 debug port"))
        }
        var Ok(sock) = made else return Result.Err<Client, UiCliError>(UiCliError.Connect("cannot connect"))
        var timeout = timeout_ms
        if(timeout == 0u) { timeout = 5000u }
        var set = sock.set_read_timeout(timeout)
        if(set is Result.Err) {
            return Result.Err<Client, UiCliError>(UiCliError.Io("cannot set socket read timeout"))
        }
        return Result.Ok<Client, UiCliError>(Client {
            stream : sock,
            token : string(token),
            next_id : 1u64,
            buffer : string(),
            timeout_ms : timeout
        })
    }

    func is_timeout_error(e : &std::io::IoError) : bool {
        return e.kind() is std::io::IoErrorKind.TimedOut
    }

    /// Read one newline-terminated line. A socket timeout becomes
    /// `UiCliError.Timeout`; EOF becomes a protocol error.
    public func recv_line(&mut self) : Result<string, UiCliError> {
        while(true) {
            var nl = string_view("\n")
            var at = self.buffer.find_or_npos(&nl)
            if(at != std::NPOS) {
                var line = self.buffer.substring(0u, at)
                self.buffer.erase(0u, at + 1u)
                return Result.Ok<string, UiCliError>(line)
            }
            var chunk : [8192]u8
            var span = unsafe(std::mut_span<u8>(&raw mut chunk[0], 8192u))
            var read = self.stream.read_bytes(span)
            if(read is Result.Err) {
                var Err(e) = read else return Result.Err<string, UiCliError>(UiCliError.Io("socket read failed"))
                if(is_timeout_error(&e)) {
                    return Result.Err<string, UiCliError>(UiCliError.Timeout("no response from debug server before the timeout"))
                }
                return Result.Err<string, UiCliError>(UiCliError.Io("socket read failed"))
            }
            var Ok(n) = read else return Result.Err<string, UiCliError>(UiCliError.Io("socket read failed"))
            if(n == 0u) {
                return Result.Err<string, UiCliError>(UiCliError.Protocol("debug server closed the connection"))
            }
            unsafe(self.buffer.append_with_len(span.subview(0u, n).data() as *char, n))
        }
        return Result.Err<string, UiCliError>(UiCliError.Protocol("unreachable read loop"))
    }

    func rpc_error(root : &JsonValue) : UiCliError {
        var errp = json_field(root, "error")
        if(errp == null) { return UiCliError.Protocol("response has neither result nor error") }
        var err = unsafe(&*errp)
        var code = json_get_i64(err, "code")
        var message = json_get_string(err, "message")
        if(message.size() == 0u) { message.append_view("server error") }
        var ui_code = string()
        var detail = string()
        var datap = json_field(err, "data")
        if(datap != null) {
            var data = unsafe(&*datap)
            ui_code = json_get_string(data, "ui_code")
            detail = json_get_string(data, "detail")
        }
        if(ui_code.size() == 0u) { ui_code.append_view("Error") }
        var code_int = code as int
        if(code_int == -32001) {
            return UiCliError.Unauthorized(message)
        }
        if(code_int == -32002) {
            return UiCliError.NotFound(message)
        }
        if(code_int == -32004) {
            return UiCliError.Unsupported(message)
        }
        return UiCliError.App(code_int, ui_code, message, detail)
    }

    /// Send one request and return its `result` object. Notifications that
    /// arrive before the matching response are skipped.
    public func call(&mut self, method : string_view, params_json : string_view) : Result<JsonValue, UiCliError> {
        var id = self.next_id
        self.next_id = self.next_id + 1u64
        var req = string()
        req.append_view("{\"jsonrpc\":\"2.0\",\"id\":")
        req.append_uinteger(id as ubigint)
        req.append_view(",\"method\":")
        append_json_string(&mut req, method)
        req.append_view(",\"params\":")
        if(params_json.size() == 0u) {
            req.append_view("{}")
        } else {
            req.append_view(&params_json)
        }
        req.append_view(",\"token\":")
        append_json_string(&mut req, self.token.to_view())
        req.append_view("}\n")
        var written = self.stream.write_bytes(req.as_bytes())
        if(written is Result.Err) {
            return Result.Err<JsonValue, UiCliError>(UiCliError.Io("socket write failed"))
        }
        while(true) {
            var line_r = self.recv_line()
            if(line_r is Result.Err) {
                var Err(e) = line_r else return Result.Err<JsonValue, UiCliError>(UiCliError.Io("socket read failed"))
                return Result.Err<JsonValue, UiCliError>(e)
            }
            var Ok(line) = line_r else return Result.Err<JsonValue, UiCliError>(UiCliError.Io("socket read failed"))
            var parsed = json::parse_with_limit(line.to_view(), 33554432u)
            if(parsed is Result.Err) {
                return Result.Err<JsonValue, UiCliError>(UiCliError.Protocol("debug server returned invalid JSON"))
            }
            var Ok(root) = parsed else return Result.Err<JsonValue, UiCliError>(UiCliError.Protocol("debug server returned invalid JSON"))
            if(!(root is JsonValue.Object)) {
                return Result.Err<JsonValue, UiCliError>(UiCliError.Protocol("debug response is not a JSON object"))
            }
            var idp = json_field(&root, "id")
            if(idp == null) {
                // Subscription/event notification while a response is pending.
                continue
            }
            var got_id = json_get_i64(&root, "id")
            if(got_id != id as i64) {
                return Result.Err<JsonValue, UiCliError>(UiCliError.Protocol("debug response id does not match request"))
            }
            var errp = json_field(&root, "error")
            if(errp != null) {
                return Result.Err<JsonValue, UiCliError>(rpc_error(&root))
            }
            var resp = json_field(&root, "result")
            if(resp == null) {
                return Result.Err<JsonValue, UiCliError>(UiCliError.Protocol("debug response has no result"))
            }
            return Result.Ok<JsonValue, UiCliError>(std::replace<JsonValue>(unsafe(&mut *resp), JsonValue.Null()))
        }
        return Result.Err<JsonValue, UiCliError>(UiCliError.Protocol("unreachable response loop"))
    }

    /// Convenience: `call` with empty params.
    public func call0(&mut self, method : string_view) : Result<JsonValue, UiCliError> {
        return self.call(method, string_view(""))
    }

    /// Retry `hello` until the host has published its first frame. The server
    /// answers `-32603 Internal` (snapshot not ready) during startup; that is a
    /// real readiness state, not a command failure.
    public func wait_ready(&mut self, timeout_ms : u64) : Result<JsonValue, UiCliError> {
        var deadline : i64 = ui_now_ms() + timeout_ms as i64
        while(ui_now_ms() < deadline) {
            var got = self.call("hello", string_view(""))
            if(got is Result.Ok) {
                return got
            }
            var Err(e) = got else return Result.Err<JsonValue, UiCliError>(UiCliError.Protocol("hello failed"))
            if(e.jsonrpc_code() != (-32603)) {
                return Result.Err<JsonValue, UiCliError>(e)
            }
            process::sleep_ms(20)
        }
        var msg = string("debug server did not publish a frame before the timeout")
        return Result.Err<JsonValue, UiCliError>(UiCliError.Timeout(msg))
    }
}

func ui_now_ms() : i64 {
    return std::chrono::SystemTime.now().as_unix_epoch_nanos() / 1000000i64
}

public func open_explicit(port : u16, token : string_view, timeout_ms : u64) : Result<Client, UiCliError> {
    if(token.size() == 0u) {
        return Result.Err<Client, UiCliError>(UiCliError.Usage("--token is required with --port"))
    }
    return Client.connect(port, token, timeout_ms)
}

public func open_from_discovery(d : &Discovery, timeout_ms : u64) : Result<Client, UiCliError> {
    return Client.connect(d.port, d.token.to_view(), timeout_ms)
}

} // namespace ui_cli

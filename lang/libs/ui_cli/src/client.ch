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

if(def.windows) {
    // Wide environment lookup so non-ASCII user profile paths (LOCALAPPDATA/
    // TEMP) match the discovery files written by ui_debug. MultiByteToWideChar,
    // WideCharToMultiByte, LPWSTR/LPCWSTR/LPCWCH and DWORD come from cstd.
    @dllimport @stdcall @extern func GetEnvironmentVariableW(name : LPCWSTR, buf : LPWSTR, size : DWORD) : DWORD

    func win_utf8_to_wide(v : string_view, out : *mut u16, cap : size_t) : i32 {
        if(v.size() == 0u || v.size() > 32766u || cap == 0u || out == null) { return -1 }
        var n = unsafe(MultiByteToWideChar(65001u32, 0u32, v.data(), v.size() as int, out as LPWSTR, cap as int))
        if(n <= 0 || (n as size_t) >= cap) { return -1 }
        unsafe { out[n as size_t] = 0u16 }
        return n
    }

    func win_wide_to_utf8(wide : *u16, n_chars : i32) : string {
        var out = string()
        if(wide == null || n_chars <= 0) { return out }
        var need = unsafe(WideCharToMultiByte(65001u32, 0u32, wide as LPCWCH, n_chars, null, 0, null, null))
        if(need <= 0) { return out }
        out.resize(need as size_t)
        var got = unsafe(WideCharToMultiByte(65001u32, 0u32, wide as LPCWCH, n_chars, out.mutable_data(), need, null, null))
        if(got <= 0) { out.resize(0); return out }
        out.resize(got as size_t)
        return out
    }

    func win_env_utf8(name : string_view) : string {
        var out = string()
        var wname : [128]u16
        var wn = win_utf8_to_wide(name, &raw mut wname[0], 128u)
        if(wn <= 0) { return out }
        var wbuf : [4096]u16
        var n = unsafe(GetEnvironmentVariableW(&raw mut wname[0] as LPCWSTR, &raw mut wbuf[0] as LPWSTR, 4096u32))
        if(n > 0u32 && n < 4096u32) {
            out = win_wide_to_utf8(&raw mut wbuf[0], n as i32)
        }
        return out
    }

    func win_temp_dir() : string {
        var out = win_env_utf8(string_view("TEMP"))
        if(out.size() == 0u) { out = win_env_utf8(string_view("TMP")) }
        if(out.size() == 0u) {
            var wbuf : [1024]u16
            var n = unsafe(fs::GetTempPathW(1024u32, &raw mut wbuf[0] as LPWSTR))
            if(n > 0u32 && n < 1024u32) { out = win_wide_to_utf8(&raw mut wbuf[0], n as i32) }
        }
        return out
    }

    func win_is_letter(c : u8) : bool {
        return (c >= 65u8 && c <= 90u8) || (c >= 97u8 && c <= 122u8)
    }

    func win_upper_ascii(c : u8) : u8 {
        if(c >= 97u8 && c <= 122u8) { return c - 32u8 }
        return c
    }

    // Forward-slash normalization with an uppercase drive letter, matching the
    // discovery path normalization used by the debug host.
    func win_slash_normalize(v : string_view) : string {
        var out = string()
        var i : size_t = 0u
        while(i < v.size()) {
            var c = unsafe(v.data()[i]) as u8
            if(c == 92u8) { c = 47u8 }
            if(i == 0u && win_is_letter(c) && v.size() >= 2u && (unsafe(v.data()[1]) as u8) == 58u8) {
                c = win_upper_ascii(c)
            }
            var skip = false
            if(c == 47u8 && out.size() > 0u && (unsafe(out.data()[out.size() - 1u]) as u8) == 47u8) {
                // Preserve a leading UNC "//" but collapse later duplicates.
                if(!(out.size() == 1u && i == 1u)) { skip = true }
            }
            if(!skip) { out.append(c as char) }
            i = i + 1u
        }
        var n = out.size()
        while(n > 1u) {
            var c = unsafe(out.data()[n - 1u]) as u8
            if(c != 47u8) { break }
            // Keep a drive root ("C:/") intact.
            if(n == 3u) {
                var c0 = unsafe(out.data()[0]) as u8
                if(win_is_letter(c0) && (unsafe(out.data()[1]) as u8) == 58u8) { break }
            }
            n = n - 1u
        }
        var res = string()
        res.append_view(out.to_view().subview(0u, n))
        return res
    }
}

func runtime_dir() : string {
    var out = string()
    comptime if(def.windows) {
        // Windows discovery lives in the per-user LocalAppData directory, with
        // the per-user TEMP directory as fallback when LOCALAPPDATA is absent,
        // matching ui_debug.
        var local = win_env_utf8(string_view("LOCALAPPDATA"))
        if(local.size() > 0u) { return win_slash_normalize(local.to_view()) }
        var temp = win_temp_dir()
        if(temp.size() > 0u) { return win_slash_normalize(temp.to_view()) }
        return string("C:/Windows/Temp")
    } else {
        var key = string_view("XDG_RUNTIME_DIR")
        var got = std::get_env(&key)
        switch(got) {
            Some(v) => { if(v.size() > 0u) { out.append_string(&v) } }
            None() => { }
        }
        if(out.size() == 0u) { out.append_view("/tmp") }
        return out
    }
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

/// Discovery by pid (`$XDG_RUNTIME_DIR/chemical-ui-<pid>.json` on POSIX,
/// `%LOCALAPPDATA%/chemical-ui-<pid>.json` with `%TEMP%` fallback on Windows).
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

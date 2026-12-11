// P8.2b diagnostics state, bounded UI log/state snapshots, and the non-crash
// error-report path. Crash signal handlers live in the platform source file.
public namespace diagnostics {

using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

// Configuration is deliberately kept in fixed buffers so the crash handler can
// write it without allocating.
@thread_local
var g_configured : bool = false
@thread_local
var g_installed : bool = false
@thread_local
var g_app_id : [256]char
@thread_local
var g_app_id_len : size_t = 0u
@thread_local
var g_app_version : [128]char
@thread_local
var g_app_version_len : size_t = 0u
@thread_local
var g_backend : [64]char
@thread_local
var g_backend_len : size_t = 0u
@thread_local
var g_target : [128]char
@thread_local
var g_target_len : size_t = 0u
@thread_local
var g_root : [2048]char
@thread_local
var g_root_len : size_t = 0u
@thread_local
var g_screenshot_path : [2048]char
@thread_local
var g_screenshot_path_len : size_t = 0u
@thread_local
var g_exe_path : [4096]char
@thread_local
var g_exe_path_len : size_t = 0u
@thread_local
var g_meta_prefix : [CRASH_METADATA_MAX]char
@thread_local
var g_meta_prefix_len : size_t = 0u
@thread_local
var g_log : [MAX_LOG_BYTES]char
@thread_local
var g_log_len : size_t = 0u
@thread_local
var g_max_log : size_t = 16384u
@thread_local
var g_state : [MAX_STATE_BYTES]char
@thread_local
var g_state_len : size_t = 0u
@thread_local
var g_max_state : size_t = 16384u
@thread_local
var g_bundle_seq : u64 = 0u
@thread_local
var g_crash_dir : [2048]char
@thread_local
var g_crash_dir_len : size_t = 0u
@thread_local
var g_crash_dir_fd : int = -1
@thread_local
var g_crashing : int = 0
@thread_local
var g_handled_signal : int = 0

func take_size(r : Result<size_t, DiagnosticsError>) : size_t {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_dstring(r : Result<string, DiagnosticsError>) : string {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_error_size(r : Result<size_t, DiagnosticsError>) : DiagnosticsError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

func take_error_dstring(r : Result<string, DiagnosticsError>) : DiagnosticsError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

func take_error_dunit(r : Result<Unit, DiagnosticsError>) : DiagnosticsError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

func take_error_fsunit(r : Result<UnitTy, fs::FsError>) : DiagnosticsError {
    var Err(e) = r else unsafe { unreachable }
    return fs_error(e)
}

func take_fsmeta(r : Result<fs::Metadata, fs::FsError>) : fs::Metadata {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_error_fsmeta(r : Result<fs::Metadata, fs::FsError>) : DiagnosticsError {
    var Err(e) = r else unsafe { unreachable }
    return fs_error(e)
}

func take_fsbytes(r : Result<vector<u8>, fs::FsError>) : vector<u8> {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_error_fsbytes(r : Result<vector<u8>, fs::FsError>) : DiagnosticsError {
    var Err(e) = r else unsafe { unreachable }
    return fs_error(e)
}

func take_bytes_result(r : Result<vector<u8>, DiagnosticsError>) : vector<u8> {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_error_bytes_result(r : Result<vector<u8>, DiagnosticsError>) : DiagnosticsError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

func empty_bundle_paths() : BundlePaths {
    return BundlePaths {
        dir : string(), metadata_json : string(), backtrace_txt : string(),
        logs_txt : string(), state_json : string(), readme_txt : string(),
        screenshot_png : string(), has_screenshot : false
    }
}

func take_bundle(r : Result<BundlePaths, DiagnosticsError>) : BundlePaths {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_error_bundle(r : Result<BundlePaths, DiagnosticsError>) : DiagnosticsError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

func copy_text(dst : *mut char, cap : size_t, text : string_view) : Result<size_t, DiagnosticsError> {
    if(text.size() + 1u > cap) {
        return Result.Err<size_t, DiagnosticsError>(
            DiagnosticsError.InvalidConfig("configured value is too long"))
    }
    unsafe {
        if(text.size() > 0u) {
            memcpy(dst as *mut void, text.data() as *void, text.size()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
        }
        dst[text.size()] = '\0'
    }
    return Result.Ok<size_t, DiagnosticsError>(text.size())
}

func copy_len(dst : *mut char, cap : size_t, text : string_view) : size_t {
    var r = copy_text(dst, cap, text)
    if(r is Result.Err) { return 0u }
    return take_size(r)
}

func buffer_view(buf : *mut char, len : size_t) : string_view {
    return unsafe(string_view(buf, len))
}

func json_escape(out : &mut string, value : string_view) {
    var i : size_t = 0u
    while(i < value.size()) {
        var c = value.at(i)
        switch(c) {
            '"' => { out.append_view("\\\"") }
            '\\' => { out.append_view("\\\\") }
            '\b' => { out.append_view("\\b") }
            '\f' => { out.append_view("\\f") }
            '\n' => { out.append_view("\\n") }
            '\r' => { out.append_view("\\r") }
            '\t' => { out.append_view("\\t") }
            default => {
                if((c as u8) <= 0x1Fu) {
                    var hex = "0123456789abcdef"
                    out.append_view("\\u00")
                    out.append(hex[((c as u8) >> 4) & 0xF])
                    out.append(hex[(c as u8) & 0xF])
                } else {
                    out.append(c)
                }
            }
        }
        i = i + 1u
    }
}

func json_string(value : string_view) : string {
    var out = string()
    out.append('"')
    json_escape(&mut out, value)
    out.append('"')
    return out
}

func current_epoch() : i64 {
    var t : time_t = 0
    unsafe { time(&raw mut t) }
    return t as i64
}

func safe_join(root : string_view, leaf : string_view) : string {
    var out = string(root)
    if(out.size() > 0u && out.at(out.size() - 1u) != '/') { out.append('/') }
    out.append_view(&leaf)
    return out
}

func fs_error(e : fs::FsError) : DiagnosticsError {
    return DiagnosticsError.Io(e.message())
}

func write_text_file(dir : string_view, name : string_view, text : string_view) : Result<string, DiagnosticsError> {
    var path_text = safe_join(dir, name)
    var p = path::Path.new(path_text.to_view())
    var wrote = fs::write(&p, text.as_bytes())
    if(wrote is Result.Err) {
        return Result.Err<string, DiagnosticsError>(take_error_fsunit(wrote))
    }
    return Result.Ok<string, DiagnosticsError>(path_text)
}

func write_bytes_file(dir : string_view, name : string_view, bytes : &[u8]) : Result<string, DiagnosticsError> {
    var path_text = safe_join(dir, name)
    var p = path::Path.new(path_text.to_view())
    var wrote = fs::write(&p, bytes)
    if(wrote is Result.Err) {
        return Result.Err<string, DiagnosticsError>(take_error_fsunit(wrote))
    }
    return Result.Ok<string, DiagnosticsError>(path_text)
}

func readme_text() : string {
    var out = string()
    out.append_view("Chemical UI diagnostics bundle\n")
    out.append_view("=============================\n\n")
    out.append_view("metadata.json   app/version/backend/target/pid/timestamp and crash/error fields\n")
    out.append_view("backtrace.txt   raw return addresses for a crash (use addr2line on the executable)\n")
    out.append_view("logs.txt        last bounded UI log lines recorded with diagnostics::record_log\n")
    out.append_view("state.json      last bounded UI state snapshot recorded with diagnostics::record_state\n")
    out.append_view("screenshot.png optional real screenshot copied at install/report time\n\n")
    out.append_view("No network upload is performed. Bundles are opt-in and written under the configured root.\n")
    return out
}

func build_crash_prefix(exe : string_view) : string {
    var out = string()
    out.append_view("{\"schema\":1,\"kind\":\"crash\",\"app_id\":")
    var app_json = json_string(buffer_view(&raw mut g_app_id[0], g_app_id_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    out.append_view(app_json.to_view())
    out.append_view(",\"version\":")
    var version_json = json_string(buffer_view(&raw mut g_app_version[0], g_app_version_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    out.append_view(version_json.to_view())
    out.append_view(",\"backend\":")
    var backend_json = json_string(buffer_view(&raw mut g_backend[0], g_backend_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    out.append_view(backend_json.to_view())
    out.append_view(",\"target\":")
    var target_json = json_string(buffer_view(&raw mut g_target[0], g_target_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    out.append_view(target_json.to_view())
    out.append_view(",\"exe\":")
    var exe_json = json_string(exe)
    out.append_view(exe_json.to_view())
    out.append_view(",\"pid\":")
    return out
}

/// Configure the process. Safe to call once before installing the crash
/// handler; a later reconfiguration is rejected after installation.
public func configure(cfg : &DiagnosticsConfig) : Result<Unit, DiagnosticsError> {
    if(g_installed) {
        return Result.Err<Unit, DiagnosticsError>(DiagnosticsError.AlreadyConfigured())
    }
    if(cfg.app_id.size() == 0u || cfg.app_version.size() == 0u ||
       cfg.backend.size() == 0u || cfg.target.size() == 0u ||
       cfg.bundle_root.size() == 0u) {
        return Result.Err<Unit, DiagnosticsError>(
            DiagnosticsError.InvalidConfig("app_id/app_version/backend/target/bundle_root must be non-empty"))
    }
    if(cfg.max_log_bytes > MAX_LOG_BYTES) {
        return Result.Err<Unit, DiagnosticsError>(
            DiagnosticsError.TooLarge(MAX_LOG_BYTES as u64, cfg.max_log_bytes as u64))
    }
    if(cfg.max_state_bytes > MAX_STATE_BYTES) {
        return Result.Err<Unit, DiagnosticsError>(
            DiagnosticsError.TooLarge(MAX_STATE_BYTES as u64, cfg.max_state_bytes as u64))
    }

    g_app_id_len = copy_len(&raw mut g_app_id[0], 256u, cfg.app_id.to_view()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    g_app_version_len = copy_len(&raw mut g_app_version[0], 128u, cfg.app_version.to_view()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    g_backend_len = copy_len(&raw mut g_backend[0], 64u, cfg.backend.to_view()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    g_target_len = copy_len(&raw mut g_target[0], 128u, cfg.target.to_view()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    g_root_len = copy_len(&raw mut g_root[0], 2048u, cfg.bundle_root.to_view()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    g_screenshot_path_len = copy_len(&raw mut g_screenshot_path[0], 2048u, cfg.screenshot_path.to_view()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    if(g_app_id_len == 0u || g_app_version_len == 0u || g_backend_len == 0u ||
       g_target_len == 0u || g_root_len == 0u) {
        return Result.Err<Unit, DiagnosticsError>(
            DiagnosticsError.InvalidConfig("a configured value exceeds its fixed buffer"))
    }
    if(cfg.max_log_bytes == 0u) { g_max_log = 16384u } else { g_max_log = cfg.max_log_bytes as size_t }
    if(cfg.max_state_bytes == 0u) { g_max_state = 16384u } else { g_max_state = cfg.max_state_bytes as size_t }
    g_log_len = 0u
    g_state_len = 0u

    var root_text = buffer_view(&raw mut g_root[0], g_root_len) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    var root_path = path::Path.new(root_text)
    var made = fs::create_dir_all(&root_path)
    if(made is Result.Err) {
        return Result.Err<Unit, DiagnosticsError>(take_error_fsunit(made))
    }

    var exe = platform_exe_path()
    g_exe_path_len = copy_len(&raw mut g_exe_path[0], 4096u, exe.to_view()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    var prefix = build_crash_prefix(exe.to_view())
    if(prefix.size() + 1u > CRASH_METADATA_MAX) {
        return Result.Err<Unit, DiagnosticsError>(
            DiagnosticsError.InvalidConfig("crash metadata prefix exceeds its fixed buffer"))
    }
    var copied = copy_text(&raw mut g_meta_prefix[0], CRASH_METADATA_MAX, prefix.to_view()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    if(copied is Result.Err) {
        return Result.Err<Unit, DiagnosticsError>(take_error_size(copied))
    }
    g_meta_prefix_len = prefix.size()
    g_configured = true
    return Result.Ok<Unit, DiagnosticsError>(Unit{})
}

public func is_configured() : bool {
    return g_configured
}

public func is_crash_handler_installed() : bool {
    return g_installed
}

/// Append one bounded UI log line. Safe to call before and after install.
public func record_log(line : string_view) {
    if(line.size() == 0u || g_max_log == 0u) { return }
    var need = line.size() + 1u
    if(need > g_max_log) {
        line = line.subview(line.size() - (g_max_log - 1u), line.size())
        need = g_max_log
    }
    if(g_log_len + need > g_max_log) {
        var drop = (g_log_len + need) - g_max_log
        var keep = g_log_len - drop
        unsafe {
            memmove(&raw mut g_log[0], &raw mut g_log[drop], keep) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
        }
        g_log_len = keep
    }
    unsafe {
        memcpy(&raw mut g_log[g_log_len], line.data() as *void, line.size()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
        g_log[g_log_len + line.size()] = '\n'
    }
    g_log_len = g_log_len + need
}

/// Replace the bounded UI state snapshot. The caller owns the JSON shape; the
/// bytes are written verbatim as `state.json` in a bundle.
public func record_state(json : string_view) {
    if(g_max_state == 0u) { return }
    var chosen = json
    if(chosen.size() > g_max_state) {
        chosen = chosen.subview(0u, g_max_state)
    }
    unsafe {
        if(chosen.size() > 0u) {
            memcpy(&raw mut g_state[0], chosen.data() as *void, chosen.size()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
        }
    }
    g_state_len = chosen.size()
}

func screenshot_bytes(path_text : string_view) : Result<vector<u8>, DiagnosticsError> {
    var p = path::Path.new(path_text)
    var md = fs::metadata(&p)
    if(md is Result.Err) {
        return Result.Err<vector<u8>, DiagnosticsError>(take_error_fsmeta(md))
    }
    var meta = take_fsmeta(md)
    if(meta.len as u64 > MAX_SCREENSHOT_BYTES) {
        return Result.Err<vector<u8>, DiagnosticsError>(
            DiagnosticsError.TooLarge(MAX_SCREENSHOT_BYTES, meta.len as u64))
    }
    var bytes = fs::read(&p)
    if(bytes is Result.Err) {
        return Result.Err<vector<u8>, DiagnosticsError>(take_error_fsbytes(bytes))
    }
    var data = take_fsbytes(bytes)
    if(data.size() as u64 > MAX_SCREENSHOT_BYTES) {
        return Result.Err<vector<u8>, DiagnosticsError>(
            DiagnosticsError.TooLarge(MAX_SCREENSHOT_BYTES, data.size() as u64))
    }
    return Result.Ok<vector<u8>, DiagnosticsError>(data)
}

func copy_screenshot_into(dir : string_view, paths : &mut BundlePaths) : Result<Unit, DiagnosticsError> {
    if(g_screenshot_path_len == 0u) {
        return Result.Ok<Unit, DiagnosticsError>(Unit{})
    }
    var shot_path = buffer_view(&raw mut g_screenshot_path[0], g_screenshot_path_len) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    var data = screenshot_bytes(shot_path)
    if(data is Result.Err) {
        return Result.Err<Unit, DiagnosticsError>(take_error_bytes_result(data))
    }
    var bytes = take_bytes_result(data)
    var written = write_bytes_file(dir, string_view("screenshot.png"), bytes.as_span())
    if(written is Result.Err) {
        return Result.Err<Unit, DiagnosticsError>(take_error_dstring(written))
    }
    var path = take_dstring(written)
    paths.screenshot_png = std::replace(&mut path, string())
    paths.has_screenshot = true
    return Result.Ok<Unit, DiagnosticsError>(Unit{})
}

func make_bundle_paths(dir : string_view) : BundlePaths {
    return BundlePaths {
        dir : string(dir),
        metadata_json : safe_join(dir, string_view("metadata.json")),
        backtrace_txt : safe_join(dir, string_view("backtrace.txt")),
        logs_txt : safe_join(dir, string_view("logs.txt")),
        state_json : safe_join(dir, string_view("state.json")),
        readme_txt : safe_join(dir, string_view("README.txt")),
        screenshot_png : string(),
        has_screenshot : false
    }
}

func new_bundle_dir(kind : string_view) : Result<string, DiagnosticsError> {
    if(!g_configured) {
        return Result.Err<string, DiagnosticsError>(DiagnosticsError.NotConfigured())
    }
    g_bundle_seq = g_bundle_seq + 1u
    var root = buffer_view(&raw mut g_root[0], g_root_len) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    var leaf = string(kind)
    leaf.append('-')
    leaf.append_integer(platform_pid() as bigint)
    leaf.append('-')
    leaf.append_integer(current_epoch() as bigint)
    leaf.append('-')
    leaf.append_uinteger(g_bundle_seq as ubigint)
    var dir = safe_join(root, leaf.to_view())
    var p = path::Path.new(dir.to_view())
    var made = fs::create_dir_all(&p)
    if(made is Result.Err) {
        return Result.Err<string, DiagnosticsError>(take_error_fsunit(made))
    }
    return Result.Ok<string, DiagnosticsError>(dir)
}

func report_metadata(kind : string_view, error_kind : string_view, message : string_view) : string {
    var out = string()
    out.append_view("{\"schema\":1,\"kind\":")
    var kind_json = json_string(kind)
    out.append_view(kind_json.to_view())
    out.append_view(",\"app_id\":")
    var app_json = json_string(buffer_view(&raw mut g_app_id[0], g_app_id_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    out.append_view(app_json.to_view())
    out.append_view(",\"version\":")
    var version_json = json_string(buffer_view(&raw mut g_app_version[0], g_app_version_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    out.append_view(version_json.to_view())
    out.append_view(",\"backend\":")
    var backend_json = json_string(buffer_view(&raw mut g_backend[0], g_backend_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    out.append_view(backend_json.to_view())
    out.append_view(",\"target\":")
    var target_json = json_string(buffer_view(&raw mut g_target[0], g_target_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    out.append_view(target_json.to_view())
    out.append_view(",\"pid\":")
    out.append_integer(platform_pid() as bigint)
    out.append_view(",\"timestamp_unix\":")
    out.append_integer(current_epoch() as bigint)
    out.append_view(",\"timestamp_iso\":")
    var iso = datetime::DateTime.now().to_iso8601()
    var iso_json = json_string(iso.to_view())
    out.append_view(iso_json.to_view())
    out.append_view(",\"exe\":")
    var exe = platform_exe_path()
    var exe_json = json_string(exe.to_view())
    out.append_view(exe_json.to_view())
    out.append_view(",\"error_kind\":")
    var kind_err_json = json_string(error_kind)
    out.append_view(kind_err_json.to_view())
    out.append_view(",\"message\":")
    var message_json = json_string(message)
    out.append_view(message_json.to_view())
    out.append_view(",\"screenshot\":")
    if(g_screenshot_path_len > 0u) {
        var shot_json = json_string(buffer_view(&raw mut g_screenshot_path[0], g_screenshot_path_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
        out.append_view(shot_json.to_view())
    } else {
        out.append_view("null")
    }
    out.append('}')
    return out
}

/// Write a non-crash diagnostics report (typed UI error). Returns the bundle
/// paths on success. The bundle is bounded by the configured log/state sizes
/// and MAX_SCREENSHOT_BYTES.
public func report_error(error_kind : string_view, message : string_view) : Result<BundlePaths, DiagnosticsError> {
    if(!g_configured) {
        return Result.Err<BundlePaths, DiagnosticsError>(DiagnosticsError.NotConfigured())
    }
    var dir_r = new_bundle_dir(string_view("report"))
    if(dir_r is Result.Err) {
        return Result.Err<BundlePaths, DiagnosticsError>(take_error_dstring(dir_r))
    }
    var dir = take_dstring(dir_r)
    var paths = make_bundle_paths(dir.to_view())

    var metadata = report_metadata(string_view("error"), error_kind, message)
    var w = write_text_file(dir.to_view(), string_view("metadata.json"), metadata.to_view())
    if(w is Result.Err) { return Result.Err<BundlePaths, DiagnosticsError>(take_error_dstring(w)) }
    var readme = readme_text()
    w = write_text_file(dir.to_view(), string_view("README.txt"), readme.to_view())
    if(w is Result.Err) { return Result.Err<BundlePaths, DiagnosticsError>(take_error_dstring(w)) }

    if(g_log_len > 0u) {
        w = write_text_file(dir.to_view(), string_view("logs.txt"), buffer_view(&raw mut g_log[0], g_log_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    } else {
        w = write_text_file(dir.to_view(), string_view("logs.txt"), string_view("(no UI log lines recorded)\n"))
    }
    if(w is Result.Err) { return Result.Err<BundlePaths, DiagnosticsError>(take_error_dstring(w)) }

    if(g_state_len > 0u) {
        w = write_text_file(dir.to_view(), string_view("state.json"), buffer_view(&raw mut g_state[0], g_state_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    } else {
        w = write_text_file(dir.to_view(), string_view("state.json"), string_view("{}\n"))
    }
    if(w is Result.Err) { return Result.Err<BundlePaths, DiagnosticsError>(take_error_dstring(w)) }

    var shot = copy_screenshot_into(dir.to_view(), &mut paths)
    if(shot is Result.Err) {
        return Result.Err<BundlePaths, DiagnosticsError>(take_error_dunit(shot))
    }
    return Result.Ok<BundlePaths, DiagnosticsError>(paths)
}

} // namespace diagnostics

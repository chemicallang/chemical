// P8.2a asset resolution for real installed UI apps.
//
// Resolution order:
//   1. `$CHEMICAL_UI_ASSETS` (set by the packaged launcher) — exact asset root.
//   2. Roots derived from the running executable:
//        <prefix>/usr/share/chemical-ui/<app>/assets   (usr/lib install)
//        <prefix>/usr/share/chemical-ui/<app>/assets   (usr/bin install)
//        <exe-dir>/assets                              (portable beside-binary)
//   3. `$PWD/lang/examples/<app>/assets` or `$PWD/assets` only when the explicit
//      `CHEMICAL_UI_ASSETS_DEV=1` opt-in is set. Installed output never contains
//      a developer absolute path.
//
// On Windows, `exe_dir` resolves the real executable path with
// GetModuleFileNameW and both `/` and `\` separators plus drive-letter roots
// are understood, so `<exe-dir>/assets` and `CHEMICAL_UI_ASSETS` work from any
// working directory.
//
// Asset names are validated as relative paths; absolute paths, `..`, empty
// segments, NUL and Windows separators are rejected. A missing asset returns a
// typed AssetError so callers can show a placeholder instead of crashing.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_assets {

public variant AssetError {
    InvalidName(name : string)
    NoRoot(relative : string)
    Missing(root : string, relative : string)

    public func message(&self) : string {
        switch(self) {
            InvalidName(name) => {
                var m = string("invalid asset name: ")
                m.append_string(&name)
                return m
            }
            NoRoot(relative) => {
                var m = string("no asset root for: ")
                m.append_string(&relative)
                return m
            }
            Missing(root, relative) => {
                var m = string("missing asset: ")
                m.append_string(&relative)
                m.append_view(" under ")
                m.append_string(&root)
                return m
            }
        }
    }
}

func env_value_is_true(v : string) : bool {
    return v.equals_with_len("1", 1u) || v.equals_with_len("true", 4u) || v.equals_with_len("yes", 3u)
}

func dev_enabled() : bool {
    var r = environment::var("CHEMICAL_UI_ASSETS_DEV")
    if(r is Result.Err) { return false }
    var Ok(v) = r else return false
    return env_value_is_true(v)
}

public func trace_enabled() : bool {
    var r = environment::var("CHEMICAL_UI_ASSETS_TRACE")
    if(r is Result.Err) { return false }
    var Ok(v) = r else return false
    return env_value_is_true(v)
}

func trace_resolved(path : string_view) {
    if(!trace_enabled()) { return }
    var line = string("ui_assets: resolved ")
    line.append_view(&path)
    line.append('\n')
    var _ = write_stderr(&line)
}

func trace_missing(root : string_view, relative : string_view) {
    if(!trace_enabled()) { return }
    var line = string("ui_assets: missing ")
    line.append_view(&relative)
    line.append_view(" under ")
    line.append_view(&root)
    line.append('\n')
    var _ = write_stderr(&line)
}

func join_path(root : string_view, relative : string_view) : string {
    var out = string(root)
    if(out.size() > 0u) {
        var last = out.at(out.size() - 1u)
        if(last != '/' && last != '\\') { out.append('/') }
    }
    out.append_view(&relative)
    return out
}

func is_separator(c : char) : bool {
    if(c == '/') { return true }
    comptime if(def.windows) {
        if(c == '\\') { return true }
    }
    return false
}

func is_absolute_path_text(text : string_view) : bool {
    var len = text.size()
    if(len == 0u) { return false }
    if(text.at(0u) == '/') { return true }
    comptime if(def.windows) {
        if(text.at(0u) == '\\') { return true }
        if(len >= 2u && text.at(1u) == ':') {
            // Windows drive-letter path (`C:\...`, `C:/...`, or drive-relative `C:foo`).
            return true
        }
    }
    return false
}

func parent_dir(text : string_view) : Option<string> {
    var len = text.size()
    if(len == 0u) { return Option.None<string>() }
    var end = len
    while(end > 0u && is_separator(text.at(end - 1u))) { end = end - 1u }
    if(end == 0u) {
        // Preserve the root separator style (`/` or `\`).
        if(is_separator(text.at(0u))) { return Option.Some<string>(string(text.subview(0u, 1u))) }
        return Option.Some<string>(string("/"))
    }
    comptime if(def.windows) {
        // Keep drive roots intact even with a trailing separator: `C:\` -> `C:\`.
        if(end == 2u && text.size() >= 3u && text.at(1u) == ':' && is_separator(text.at(2u))) {
            return Option.Some<string>(string(text.subview(0u, 3u)))
        }
    }
    var start = end
    while(start > 0u && !is_separator(text.at(start - 1u))) { start = start - 1u }
    if(start == 0u) { return Option.Some<string>(string(".")) }
    var parent_end = start - 1u
    comptime if(def.windows) {
        // Keep Windows drive roots intact: `C:\foo` -> `C:\` (not `C:`).
        if(parent_end == 2u && text.size() >= 3u && text.at(1u) == ':' && is_separator(text.at(2u))) {
            return Option.Some<string>(string(text.subview(0u, 3u)))
        }
    }
    while(parent_end > 1u && is_separator(text.at(parent_end - 1u))) { parent_end = parent_end - 1u }
    if(parent_end == 0u) { parent_end = 1u }
    return Option.Some<string>(string(text.subview(0u, parent_end)))
}

func exe_dir() : Option<string> {
    comptime if(def.windows) {
        var win_exe = win_exe_path()
        if(win_exe is Option.Some) {
            var Some(win_text) = win_exe else return Option.None<string>()
            return parent_dir(win_text.to_view())
        }
    }
    var args = environment::args()
    if(args is Result.Err) { return Option.None<string>() }
    var Ok(argv) = args else return Option.None<string>()
    if(argv.size() == 0u) { return Option.None<string>() }
    var first = argv.get_ptr(0u)
    var view = unsafe(first.to_view())
    if(view.size() == 0u) { return Option.None<string>() }
    var absolute = string()
    if(!is_absolute_path_text(view)) {
        var cwd = environment::current_dir()
        if(cwd is Result.Err) { return Option.None<string>() }
        var Ok(cwd_path) = cwd else return Option.None<string>()
        var cwd_text = cwd_path.as_string()
        if(cwd_text.size() == 0u) { return Option.None<string>() }
        absolute.append_string(&cwd_text)
        if(!is_separator(absolute.at(absolute.size() - 1u))) {
            comptime if(def.windows) {
                var has_backslash = false
                var si : size_t = 0u
                while(si < cwd_text.size()) {
                    if(cwd_text.at(si) == '\\') { has_backslash = true }
                    si = si + 1u
                }
                if(has_backslash) { absolute.append('\\') } else { absolute.append('/') }
            } else {
                absolute.append('/')
            }
        }
    }
    absolute.append_view(&view)
    return parent_dir(absolute.to_view())
}

func is_safe_relative(relative : string_view) : bool {
    if(relative.size() == 0u) { return false }
    if(relative.at(0u) == '/' || relative.at(0u) == '\\') { return false }
    var i : size_t = 0u
    var segment_start : size_t = 0u
    while(i <= relative.size()) {
        if(i == relative.size() || relative.at(i) == '/') {
            var segment_len = i - segment_start
            if(segment_len == 0u) { return false }
            if(segment_len == 2u && relative.at(segment_start) == '.' && relative.at(segment_start + 1u) == '.') {
                return false
            }
            segment_start = i + 1u
        } else {
            var c = relative.at(i)
            if(c == '\\' || c == '\0' || c == ':') { return false }
        }
        i = i + 1u
    }
    return true
}

public func env_root() : Option<string> {
    var r = environment::var("CHEMICAL_UI_ASSETS")
    if(r is Result.Err) { return Option.None<string>() }
    var Ok(v) = r else return Option.None<string>()
    if(v.size() == 0u) { return Option.None<string>() }
    return Option.Some<string>(v)
}

// Candidate asset roots in priority order. `app` is the module/directory name,
// e.g. "ui_media"; it must match the installed share directory.
func candidate_roots(app : string_view) : vector<string> {
    var out = vector<string>()
    var ed = exe_dir()
    if(ed is Option.Some) {
        var Some(dir) = ed else return out
        var dir_view = dir.to_view()
        var install : string

        install = join_path(dir_view, "../../../share/chemical-ui/")
        install.append_view(&app)
        install.append_view("/assets")
        out.push(install)

        install = join_path(dir_view, "../share/chemical-ui/")
        install.append_view(&app)
        install.append_view("/assets")
        out.push(install)

        out.push(join_path(dir_view, "assets"))
    }
    if(dev_enabled()) {
        var dev = string("./lang/examples/")
        dev.append_view(&app)
        dev.append_view("/assets")
        out.push(dev)
        out.push(string("./assets"))
    }
    return out
}

func is_dir_path(which : string_view) : bool {
    return fs::is_dir(&path::Path.new(std::str.make_view(which)))
}

func is_file_path(which : string_view) : bool {
    return fs::is_file(&path::Path.new(std::str.make_view(which)))
}

func resolve_under(root : string_view, relative : string_view) : Result<string, AssetError> {
    var full = join_path(root, relative)
    if(is_file_path(full.to_view())) {
        trace_resolved(full.to_view())
        return Result.Ok<string, AssetError>(full)
    }
    trace_missing(root, relative)
    return Result.Err<string, AssetError>(AssetError.Missing(string(root), string(relative)))
}

/// Resolve one bundled asset for `app`.
///
/// `$CHEMICAL_UI_ASSETS` wins when set. Otherwise executable-relative roots are
/// tried, then the explicit dev opt-in. The returned path is owned.
public func resolve(app : string_view, relative : string_view) : Result<string, AssetError> {
    if(!is_safe_relative(relative)) {
        return Result.Err<string, AssetError>(AssetError.InvalidName(string(relative)))
    }
    var env = env_root()
    if(env is Option.Some) {
        var Some(root) = env else return Result.Err<string, AssetError>(AssetError.NoRoot(string(relative)))
        return resolve_under(root.to_view(), relative)
    }
    var roots = candidate_roots(app)
    var first_existing = string()
    var have_first = false
    var i : size_t = 0u
    while(i < roots.size()) {
        var root_ptr = roots.get_ptr(i)
        var root_view = unsafe(root_ptr.to_view())
        if(is_dir_path(root_view)) {
            if(!have_first) {
                first_existing = string(root_view)
                have_first = true
            }
            var full = join_path(root_view, relative)
            if(is_file_path(full.to_view())) {
                trace_resolved(full.to_view())
                return Result.Ok<string, AssetError>(full)
            }
        }
        i = i + 1u
    }
    if(have_first) {
        trace_missing(first_existing.to_view(), relative)
        return Result.Err<string, AssetError>(AssetError.Missing(first_existing, string(relative)))
    }
    return Result.Err<string, AssetError>(AssetError.NoRoot(string(relative)))
}

} // namespace ui_assets

// P8.2b opt-in crash and diagnostics bundles for UI apps.
public namespace diagnostics {

using std::Result;
using std::Unit;
using std::string;

public comptime const MAX_LOG_BYTES : u32 = 65536u32
public comptime const MAX_STATE_BYTES : u32 = 65536u32
public comptime const MAX_SCREENSHOT_BYTES : u64 = 8388608u64
public comptime const CRASH_METADATA_MAX : size_t = 8192u

@direct_init
public struct DiagnosticsConfig {
    /// Stable application id, e.g. "ui_settings".
    var app_id : string
    /// Human-readable app version.
    var app_version : string
    /// Build backend, e.g. "tcc" or "llvm".
    var backend : string
    /// Target, e.g. "linux-x86_64".
    var target : string
    /// Directory under which crash-/report- subdirectories are created.
    var bundle_root : string
    /// Maximum bytes retained from `record_log` (capped at MAX_LOG_BYTES).
    var max_log_bytes : u32
    /// Maximum bytes retained from `record_state` (capped at MAX_STATE_BYTES).
    var max_state_bytes : u32
    /// Optional real screenshot file copied into a bundle. Empty means none.
    var screenshot_path : string

    @make
    func make(app_id_ : string, app_version_ : string, backend_ : string,
              target_ : string, bundle_root_ : string) : DiagnosticsConfig {
        return DiagnosticsConfig {
            app_id : app_id_,
            app_version : app_version_,
            backend : backend_,
            target : target_,
            bundle_root : bundle_root_,
            max_log_bytes : 16384u32,
            max_state_bytes : 16384u32,
            screenshot_path : string()
        }
    }
}

public variant DiagnosticsError {
    NotConfigured()
    AlreadyConfigured()
    InvalidConfig(reason : string)
    Unsupported(reason : string)
    TooLarge(limit : u64, actual : u64)
    Io(message : string)
    OutOfMemory()

    public func message(&self) : string {
        switch(self) {
            NotConfigured() => { return string("diagnostics is not configured") }
            AlreadyConfigured() => { return string("diagnostics is already configured") }
            InvalidConfig(reason) => {
                var out = string("invalid diagnostics config: ")
                out.append_string(&reason)
                return out
            }
            Unsupported(reason) => {
                var out = string("diagnostics unsupported: ")
                out.append_string(&reason)
                return out
            }
            TooLarge(limit, actual) => {
                var out = string("file is ")
                out.append_uinteger(actual)
                out.append_view(" bytes; limit is ")
                out.append_uinteger(limit)
                return out
            }
            Io(message) => {
                var out = string("I/O error: ")
                out.append_string(&message)
                return out
            }
            OutOfMemory() => { return string("out of memory") }
        }
    }
}

/// Paths written by a non-crash report or installed crash bundle.
@direct_init
public struct BundlePaths {
    var dir : string
    var metadata_json : string
    var backtrace_txt : string
    var logs_txt : string
    var state_json : string
    var readme_txt : string
    var screenshot_png : string
    var has_screenshot : bool
}

} // namespace diagnostics

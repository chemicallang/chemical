// Other hosts (not Linux, not Windows): no crash handler is installed. Reports
// and configuration remain real; only crash capture is typed Unsupported.
public namespace diagnostics {

using std::Result;
using std::string;

public func platform_pid() : int {
    return 0
}

public func platform_exe_path() : string {
    return string()
}

public func install_crash_handler() : Result<string, DiagnosticsError> {
    return Result.Err<string, DiagnosticsError>(
        DiagnosticsError.Unsupported("signal crash bundles are implemented on Linux only"))
}

} // namespace diagnostics

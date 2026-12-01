// P3.3/P3.4 feasibility stubs. These are compile-time-safe typed errors only;
// they do not create windows, surfaces, or present anything.
using std::string_view;

public enum HostSupport { Supported, PlatformNotSupported }

public func windows_host_support() : HostSupport { return HostSupport.PlatformNotSupported }
public func macos_host_support() : HostSupport { return HostSupport.PlatformNotSupported }

public func windows_host_unavailable() : UiError {
    return UiError.make(ErrorCode.Platform, "PlatformNotSupported: Windows Win32 host is not built on this runner")
}
public func macos_host_unavailable() : UiError {
    return UiError.make(ErrorCode.Platform, "PlatformNotSupported: macOS Cocoa host is not built on this runner")
}

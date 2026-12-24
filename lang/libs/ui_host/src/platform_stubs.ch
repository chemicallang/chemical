// P3.3/P3.4 platform support reporting. Windows reports Supported (the Win32
// host in ui_native is built on Windows); macOS remains a typed unavailable
// PlatformNotSupported result.
using std::string_view;

public enum HostSupport { Supported, PlatformNotSupported }

public func windows_host_support() : HostSupport {
    comptime if(def.windows) {
        return HostSupport.Supported
    } else {
        return HostSupport.PlatformNotSupported
    }
}
public func macos_host_support() : HostSupport { return HostSupport.PlatformNotSupported }

public func windows_host_unavailable() : UiError {
    return UiError.make(ErrorCode.Platform, "PlatformNotSupported: Windows Win32 host is not built on this runner")
}
public func macos_host_unavailable() : UiError {
    return UiError.make(ErrorCode.Platform, "PlatformNotSupported: macOS Cocoa host is not built on this runner")
}

// ui_cli — typed client surface for the Chemical UI debug protocol.
//
// The types here are intentionally small: the wire format is JSON-RPC 2.0 over
// newline-delimited TCP (see lang/docs/ui/PROTOCOL.md). The CLI maps every
// failure onto one of the stable exit codes from PROTOCOL.md §3; no operation
// reports success unless the server answered with a real `result` object.
public namespace ui_cli {

using std::Result;
using std::string;
using std::string_view;

public func protocol_name() : string_view { return string_view("ui.debug.v1") }
public const PROTOCOL_VERSION : int = 1

/// Stable CLI exit codes (PROTOCOL.md §3).
public const EXIT_SUCCESS : int = 0
public const EXIT_USAGE : int = 2
public const EXIT_NOT_FOUND : int = 3
public const EXIT_APP : int = 4
public const EXIT_TIMEOUT : int = 5
public const EXIT_GATE : int = 6

/// Typed CLI failure. Variants carry a human-readable message; `App` also
/// carries the server's JSON-RPC code and `data.ui_code`/`data.detail`.
public variant UiCliError {
    Usage(message : string)
    Discovery(message : string)
    Connect(message : string)
    Timeout(message : string)
    NotFound(message : string)
    Unauthorized(message : string)
    Unsupported(message : string)
    Protocol(message : string)
    App(code : int, ui_code : string, message : string, detail : string)
    Io(message : string)
    Gate(errors : int)

    /// PROTOCOL.md §3 exit code: 0 success, 2 usage, 3 not found, 4 app or
    /// protocol error, 5 timeout, 6 gate failure.
    public func exit_code(&self) : int {
        switch(self) {
            Usage(_) => return EXIT_USAGE
            Discovery(_) => return EXIT_NOT_FOUND
            NotFound(_) => return EXIT_NOT_FOUND
            Timeout(_) => return EXIT_TIMEOUT
            Gate(_) => return EXIT_GATE
            Connect(_) => return EXIT_APP
            Unauthorized(_) => return EXIT_APP
            Unsupported(_) => return EXIT_APP
            Protocol(_) => return EXIT_APP
            App(_, _, _, _) => return EXIT_APP
            Io(_) => return EXIT_APP
        }
    }

    /// Short machine code used in the `error.code` field.
    public func code(&self) : string_view {
        switch(self) {
            Usage(_) => return string_view("Usage")
            Discovery(_) => return string_view("DiscoveryNotFound")
            Connect(_) => return string_view("ConnectFailed")
            Timeout(_) => return string_view("Timeout")
            NotFound(_) => return string_view("NotFound")
            Unauthorized(_) => return string_view("Unauthorized")
            Unsupported(_) => return string_view("Unsupported")
            Protocol(_) => return string_view("ProtocolError")
            App(_, ui_code, _, _) => return ui_code.to_view()
            Io(_) => return string_view("Io")
            Gate(_) => return string_view("GateFailed")
        }
    }

    public func message(&self) : string_view {
        switch(self) {
            Usage(m) => return m.to_view()
            Discovery(m) => return m.to_view()
            Connect(m) => return m.to_view()
            Timeout(m) => return m.to_view()
            NotFound(m) => return m.to_view()
            Unauthorized(m) => return m.to_view()
            Unsupported(m) => return m.to_view()
            Protocol(m) => return m.to_view()
            App(_, _, message, _) => return message.to_view()
            Io(m) => return m.to_view()
            Gate(errors) => {
                // Built by callers; this arm is only used by exits that did
                // not provide a message.
                if(errors > 0) { return string_view("gate failed") }
                return string_view("gate failed")
            }
        }
    }

    public func jsonrpc_code(&self) : int {
        switch(self) {
            Unauthorized(_) => return -32001
            NotFound(_) => return -32002
            Unsupported(_) => return -32004
            App(code, _, _, _) => return code
            Protocol(_) => return -32600
            Timeout(_) => return -32006
            default => return 0
        }
    }

    public func detail(&self) : string_view {
        switch(self) {
            App(_, _, _, detail) => return detail.to_view()
            default => return string_view("")
        }
    }
}

/// Parsed discovery record written by the debug host.
@direct_init
public struct Discovery {
    public var pid : int
    public var port : u16
    public var token : string
    public var protocol : string
    public var protocol_version : int
    public var started_ms : i64

    public func protocol_ok(&self) : bool {
        return self.protocol.starts_with(&string_view("ui.debug."))
    }
}

} // namespace ui_cli

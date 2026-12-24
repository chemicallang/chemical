// Windows crash handler and process identity for P8.2b.
//
// Design constraints:
//   * `platform_pid` uses GetCurrentProcessId; `platform_exe_path` uses
//     GetModuleFileNameW and converts UTF-16 to owned UTF-8.
//   * `install_crash_handler` pre-creates the crash bundle directory, copies
//     README/screenshot, precomputes UTF-16 file paths and resolves
//     MiniDumpWriteDump dynamically from dbghelp.dll (no import library).
//   * The unhandled-exception filter uses only fixed buffers and Win32 file
//     APIs (CreateFileW/WriteFile/CloseHandle) so it does not allocate while
//     writing metadata/backtrace/logs/state. When dbghelp is available it
//     also writes a real minidump using the exception pointers.
public namespace diagnostics {

using std::Result;
using std::Unit;
using std::string;
using std::string_view;

comptime const CP_UTF8_WIN : u32 = 65001u32
comptime const WIN_GENERIC_WRITE : u32 = 0x40000000u32
comptime const WIN_CREATE_ALWAYS : u32 = 2u32
comptime const WIN_FILE_ATTRIBUTE_NORMAL : u32 = 0x80u32
comptime const WIN_CRASH_FRAME_MAX : int = 64

@repr("C")
struct WinFileTime {
    var dwLowDateTime : u32
    var dwHighDateTime : u32
}

@repr("C")
struct WinExceptionRecord {
    var ExceptionCode : u32
    var ExceptionFlags : u32
    var ExceptionRecord : *mut void
    var ExceptionAddress : *mut void
    var NumberParameters : u32
    // ULONG_PTR ExceptionInformation[15]; pointer-width so 32-bit x86 and
    // 64-bit x64 both match the Win32 EXCEPTION_RECORD layout. @repr("C")
    // inserts the 4-byte padding before this field on x64.
    var ExceptionInformation : [15]usize
}

@repr("C")
struct WinExceptionPointers {
    var ExceptionRecord : *mut WinExceptionRecord
    var ContextRecord : *mut void
}

@repr("C")
struct WinMiniDumpExceptionInfo {
    var ThreadId : u32
    var ExceptionPointers : *mut void
    var ClientPointers : i32
}

type WinUnhandledExceptionFilter = (info : *mut WinExceptionPointers) => i32
type WinVectoredExceptionHandler = (info : *mut WinExceptionPointers) => i32
type WinMiniDumpWriteDumpFn = (hProcess : *mut void, processId : u32,
                               hFile : *mut void, dumpType : u32,
                               exceptionParam : *mut void, userStreamParam : *mut void,
                               callbackParam : *mut void) => i32

@extern @stdcall @dllimport unsafe func GetModuleFileNameW(hModule : *mut void, lpFilename : *mut u16, nSize : u32) : u32
@extern @stdcall @dllimport unsafe func CreateFileW(lpFileName : *u16, dwDesiredAccess : u32, dwShareMode : u32,
    lpSecurityAttributes : *mut void, dwCreationDisposition : u32, dwFlagsAndAttributes : u32,
    hTemplateFile : *mut void) : *mut void
@extern @stdcall @dllimport unsafe func WriteFile(hFile : *mut void, lpBuffer : *void, nNumberOfBytesToWrite : u32,
    lpNumberOfBytesWritten : *mut u32, lpOverlapped : *mut void) : i32
@extern @stdcall @dllimport func CloseHandle(hObject : *mut void) : i32
@extern @stdcall @dllimport func GetCurrentProcess() : *mut void
@extern @stdcall @dllimport func GetCurrentThreadId() : u32
@extern @stdcall @dllimport unsafe func GetSystemTimeAsFileTime(lpSystemTimeAsFileTime : *mut WinFileTime) : void
@extern @stdcall @dllimport unsafe func SetUnhandledExceptionFilter(filter : WinUnhandledExceptionFilter) : *mut void
@extern @stdcall @dllimport unsafe func RtlCaptureStackBackTrace(framesToSkip : u32, framesToCapture : u32,
    backTrace : *mut *mut void, backTraceHash : *mut u32) : u16
@extern @stdcall @dllimport func LoadLibraryW(lpLibFileName : *u16) : *mut void
@extern @stdcall @dllimport func AddVectoredExceptionHandler(first : u32, handler : WinVectoredExceptionHandler) : *mut void
@extern @stdcall @dllimport func ExitProcess(uExitCode : u32) : void

@thread_local
var g_win_crash_dir_w : [2048]u16
@thread_local
var g_win_crash_dir_w_len : size_t = 0u
@thread_local
var g_win_dbghelp : *mut void = null
@thread_local
var g_win_minidump_fn : WinMiniDumpWriteDumpFn = null
@thread_local
var g_win_veh_handle : *mut void = null

public func platform_pid() : int {
    return unsafe(GetCurrentProcessId()) as int
}

public func platform_exe_path() : string {
    var wbuf : [4096]u16
    var n : u32 = 0u32
    unsafe {
        n = GetModuleFileNameW(null, &raw mut wbuf[0], 4096u32)
    }
    if(n == 0u32 || n >= 4096u32) { return string() }
    var out = string()
    unsafe {
        var needed = WideCharToMultiByte(CP_UTF8_WIN, 0u32, &raw wbuf[0], n as int, null, 0, null, null)
        if(needed <= 0) { return string() }
        out.resize(needed as size_t)
        var got = WideCharToMultiByte(CP_UTF8_WIN, 0u32, &raw wbuf[0], n as int,
                                      out.mutable_data(), needed, null, null)
        if(got <= 0) { return string() }
        out.resize(got as size_t)
    }
    return out
}

unsafe func win_write_all(h : *mut void, data : *void, count : size_t) { unsafe {
    var offset : size_t = 0u
    var remaining : size_t = count
    while(remaining > 0u) {
        var chunk : u32 = 0x40000000u32
        if(remaining < (chunk as size_t)) { chunk = remaining as u32 }
        var written : u32 = 0u32
        var ptr = (data as *u8) + offset
        var rc = WriteFile(h, ptr as *void, chunk, &raw mut written, null)
        if(rc == 0 || written == 0u32) { return }
        offset = offset + (written as size_t)
        remaining = remaining - (written as size_t)
    }
}}

unsafe func win_write_view(h : *mut void, text : string_view) { unsafe {
    if(text.size() == 0u) { return }
    win_write_all(h, text.data() as *void, text.size())
}}

unsafe func win_write_unsigned(h : *mut void, value : u64) { unsafe {
    var buf : [24]u8
    var pos : size_t = 24u
    if(value == 0u64) {
        pos = pos - 1u
        buf[pos] = '0' as u8
    } else {
        var v = value
        while(v > 0u64) {
            pos = pos - 1u
            buf[pos] = ('0' as u8) + ((v % 10u64) as u8)
            v = v / 10u64
        }
    }
    win_write_all(h, &raw mut buf[pos] as *void, 24u - pos)
}}

unsafe func win_write_hex_u64(h : *mut void, value : u64) { unsafe {
    win_write_view(h, string_view("0x"))
    var digits = "0123456789abcdef"
    var buf : [16]u8
    var pos : size_t = 16u
    if(value == 0u64) {
        pos = 15u
        buf[pos] = '0' as u8
    } else {
        var v = value
        while(v > 0u64) {
            pos = pos - 1u
            buf[pos] = digits[(v & 0xFu64) as size_t] as u8
            v = v >> 4u64
        }
    }
    win_write_all(h, &raw mut buf[pos] as *void, 16u - pos)
}}

unsafe func win_open_crash_file(path : *u16) : *mut void { unsafe {
    var h = CreateFileW(path, WIN_GENERIC_WRITE, 0u32, null, WIN_CREATE_ALWAYS,
                        WIN_FILE_ATTRIBUTE_NORMAL, null)
    if(h == INVALID_HANDLE_VALUE) { return null }
    return h
}}

unsafe func win_build_crash_path(out : *mut u16, leaf : string_view) { unsafe {
    var i : size_t = 0u
    while(i < g_win_crash_dir_w_len) {
        out[i] = g_win_crash_dir_w[i]
        i = i + 1u
    }
    out[i] = '\\' as u16
    i = i + 1u
    var k : size_t = 0u
    while(k < leaf.size()) {
        out[i + k] = (leaf.at(k) as u8) as u16
        k = k + 1u
    }
    out[i + k] = 0u16
}}

unsafe func win_current_epoch() : i64 { unsafe {
    var ft : WinFileTime
    GetSystemTimeAsFileTime(&raw mut ft)
    var ticks : u64 = ((ft.dwHighDateTime as u64) << 32u64) | (ft.dwLowDateTime as u64)
    var unix100ns : i64 = (ticks as i64) - 116444736000000000i64
    if(unix100ns < 0i64) { return 0i64 }
    return unix100ns / 10000000i64
}}

unsafe func win_crash_write_metadata(code : u32, address : *mut void) { unsafe {
    var path : [2600]u16
    win_build_crash_path(&raw mut path[0], string_view("metadata.json"))
    var h = win_open_crash_file(&raw mut path[0])
    if(h == null) { return }
    if(g_meta_prefix_len > 0u) {
        win_write_all(h, &raw mut g_meta_prefix[0] as *void, g_meta_prefix_len)
    }
    win_write_unsigned(h, platform_pid() as u64)
    win_write_view(h, string_view(",\"timestamp_unix\":"))
    win_write_unsigned(h, win_current_epoch() as u64)
    win_write_view(h, string_view(",\"exception_code\":"))
    win_write_unsigned(h, code as u64)
    win_write_view(h, string_view(",\"exception_address\":\""))
    win_write_hex_u64(h, address as u64)
    win_write_view(h, string_view("\"}"))
    CloseHandle(h)
}}

unsafe func win_crash_write_backtrace(code : u32) { unsafe {
    var frames : [WIN_CRASH_FRAME_MAX]*mut void
    var n = RtlCaptureStackBackTrace(0u32, WIN_CRASH_FRAME_MAX as u32,
                                     &raw mut frames[0], null) as int
    var path : [2600]u16
    win_build_crash_path(&raw mut path[0], string_view("backtrace.txt"))
    var h = win_open_crash_file(&raw mut path[0])
    if(h == null) { return }
    win_write_view(h, string_view("Chemical UI crash backtrace\nexception="))
    win_write_hex_u64(h, code as u64)
    win_write_view(h, string_view("\nexe="))
    if(g_exe_path_len > 0u) {
        win_write_all(h, &raw mut g_exe_path[0] as *void, g_exe_path_len)
    }
    win_write_view(h, string_view("\nframes (raw return addresses):\n"))
    var i : int = 0
    while(i < n) {
        win_write_view(h, string_view("["))
        win_write_unsigned(h, i as u64)
        win_write_view(h, string_view("] "))
        win_write_hex_u64(h, frames[i] as u64)
        win_write_view(h, string_view("\n"))
        i = i + 1
    }
    win_write_view(h, string_view("-- END OF BACKTRACE --\n"))
    CloseHandle(h)
}}

unsafe func win_crash_write_logs() { unsafe {
    var path : [2600]u16
    win_build_crash_path(&raw mut path[0], string_view("logs.txt"))
    var h = win_open_crash_file(&raw mut path[0])
    if(h == null) { return }
    if(g_log_len > 0u) {
        win_write_all(h, &raw mut g_log[0] as *void, g_log_len)
    } else {
        win_write_view(h, string_view("(no UI log lines recorded)\n"))
    }
    CloseHandle(h)
}}

unsafe func win_crash_write_state() { unsafe {
    var path : [2600]u16
    win_build_crash_path(&raw mut path[0], string_view("state.json"))
    var h = win_open_crash_file(&raw mut path[0])
    if(h == null) { return }
    if(g_state_len > 0u) {
        win_write_all(h, &raw mut g_state[0] as *void, g_state_len)
    } else {
        win_write_view(h, string_view("{}\n"))
    }
    CloseHandle(h)
}}

unsafe func win_crash_write_minidump(info : *mut WinExceptionPointers) { unsafe {
    if(g_win_minidump_fn == null) { return }
    var path : [2600]u16
    win_build_crash_path(&raw mut path[0], string_view("minidump.dmp"))
    var h = win_open_crash_file(&raw mut path[0])
    if(h == null) { return }
    var mei : WinMiniDumpExceptionInfo
    mei.ThreadId = GetCurrentThreadId()
    mei.ExceptionPointers = info as *mut void
    mei.ClientPointers = 0
    var wrote = g_win_minidump_fn(GetCurrentProcess(), platform_pid() as u32, h, 0u32,
                                  &raw mut mei as *mut void, null, null)
    CloseHandle(h)
    if(wrote == 0) {
        // Some dbghelp builds reject an embedded exception stream in a
        // same-process crash. Fall back to a real process/thread/module dump
        // without the exception stream; metadata/backtrace still carry the
        // exception code and address.
        h = win_open_crash_file(&raw mut path[0])
        if(h != null) {
            var _ = g_win_minidump_fn(GetCurrentProcess(), platform_pid() as u32, h, 0u32,
                                      null, null, null)
            CloseHandle(h)
        }
    }
}}

@stdcall
func win_unhandled_exception_filter(info : *mut WinExceptionPointers) : i32 {
    unsafe {
        var code : u32 = 0xC0000005u32
        var address : *mut void = null
        if(info != null && info.ExceptionRecord != null) {
            code = info.ExceptionRecord.ExceptionCode
            address = info.ExceptionRecord.ExceptionAddress
        }
        if(g_crashing != 0) {
            ExitProcess(code)
            return 1
        }
        if(g_win_crash_dir_w_len == 0u) {
            // Configuration/paths are thread-local; a crash on a thread other
            // than the one that installed the handler has no bundle directory.
            ExitProcess(code)
            return 1
        }
        g_crashing = 1
        win_crash_write_metadata(code, address)
        win_crash_write_backtrace(code)
        win_crash_write_logs()
        win_crash_write_state()
        win_crash_write_minidump(info)
        ExitProcess(code)
        return 1
    }
}

unsafe func win_is_fatal_exception(code : u32) : bool { unsafe {
    if(code == 0xC0000005u32) { return true } // access violation
    if(code == 0xC000001Du32) { return true } // illegal instruction
    if(code == 0xC0000094u32) { return true } // integer divide by zero
    if(code == 0xC0000095u32) { return true } // integer overflow
    if(code == 0xC000008Eu32) { return true } // float divide by zero
    if(code == 0xC00000FDu32) { return true } // stack overflow
    if(code == 0xC0000409u32) { return true } // fail fast
    if(code == 0xC0000374u32) { return true } // heap corruption
    return false
}}

@stdcall
func win_vectored_exception_handler(info : *mut WinExceptionPointers) : i32 {
    var fatal = false
    unsafe {
        var code : u32 = 0u32
        if(info != null && info.ExceptionRecord != null) {
            code = info.ExceptionRecord.ExceptionCode
        }
        fatal = win_is_fatal_exception(code)
    }
    if(!fatal) { return 0 } // EXCEPTION_CONTINUE_SEARCH
    return win_unhandled_exception_filter(info)
}

unsafe func win_load_minidump() { unsafe {
    var wpath : [64]u16
    var name = "dbghelp.dll"
    var n = MultiByteToWideChar(CP_UTF8_WIN, 0u32, name as *char, -1, &raw mut wpath[0] as *mut ushort, 64)
    if(n <= 0) { return }
    var h = LoadLibraryW(&raw mut wpath[0])
    if(h == null) { return }
    g_win_dbghelp = h
    var sym = "MiniDumpWriteDump\0" as *char
    var p = GetProcAddress(h, sym)
    if(p != null) {
        g_win_minidump_fn = p as WinMiniDumpWriteDumpFn
    }
}}

/// Install the Windows unhandled-exception filter and pre-create the bounded
/// bundle directory. Returns the directory path.
public func install_crash_handler() : Result<string, DiagnosticsError> {
    if(!g_configured) {
        return Result.Err<string, DiagnosticsError>(DiagnosticsError.NotConfigured())
    }
    if(g_installed) {
        return Result.Err<string, DiagnosticsError>(DiagnosticsError.AlreadyConfigured())
    }
    var root = buffer_view(&raw mut g_root[0], g_root_len) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    var leaf = string("crash-")
    leaf.append_integer(platform_pid() as bigint)
    leaf.append('-')
    leaf.append_integer(current_epoch() as bigint)
    var dir = safe_join(root, leaf.to_view())
    var dir_path = path::Path.new(dir.to_view())
    var made = fs::create_dir_all(&dir_path)
    if(made is Result.Err) {
        return Result.Err<string, DiagnosticsError>(take_error_fsunit(made))
    }
    var readme = readme_text()
    var wrote = write_text_file(dir.to_view(), string_view("README.txt"), readme.to_view())
    if(wrote is Result.Err) {
        return Result.Err<string, DiagnosticsError>(take_error_dstring(wrote))
    }
    if(g_screenshot_path_len > 0u) {
        var shot_path = buffer_view(&raw mut g_screenshot_path[0], g_screenshot_path_len) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
        var data = screenshot_bytes(shot_path)
        if(data is Result.Err) {
            return Result.Err<string, DiagnosticsError>(take_error_bytes_result(data))
        }
        var bytes = take_bytes_result(data)
        var shot_written = write_bytes_file(dir.to_view(), string_view("screenshot.png"), bytes.as_span())
        if(shot_written is Result.Err) {
            return Result.Err<string, DiagnosticsError>(take_error_dstring(shot_written))
        }
    }
    g_crash_dir_len = copy_len(&raw mut g_crash_dir[0], 2048u, dir.to_view()) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape

    var wlen : int = 0
    unsafe {
        wlen = MultiByteToWideChar(CP_UTF8_WIN, 0u32, dir.c_str(), -1,
                                   &raw mut g_win_crash_dir_w[0] as *mut ushort, 2048)
    }
    if(wlen <= 0) {
        return Result.Err<string, DiagnosticsError>(
            DiagnosticsError.Io("cannot convert crash bundle path to UTF-16"))
    }
    g_win_crash_dir_w_len = (wlen as size_t) - 1u
    unsafe {
        win_load_minidump()
        g_win_veh_handle = AddVectoredExceptionHandler(1u32, win_vectored_exception_handler as WinVectoredExceptionHandler)
        SetUnhandledExceptionFilter(win_unhandled_exception_filter as WinUnhandledExceptionFilter)
    }
    g_installed = true
    return Result.Ok<string, DiagnosticsError>(dir)
}

} // namespace diagnostics

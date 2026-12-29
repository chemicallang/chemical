// Linux crash handler for P8.2b.
//
// Design constraints:
//   * The bundle directory and its fd are created at install time.
//   * The handler uses only openat/write/close/time/_exit and stack buffers.
//   * Backtraces are raw addresses (bounded to 64 frames). Resolving symbols
//     with addr2line/backtrace_symbols is intentionally left to the reader
//     because backtrace_symbols allocates.
//   * `backtrace` is warmed once at install; glibc may allocate on its first
//     call, so the handler is best-effort async-signal-safe, not a claim of
//     strict POSIX async-signal-safety.
public namespace diagnostics {

using std::Result;
using std::Unit;
using std::string;
using std::string_view;

const O_DIRECTORY_FLAG : int = 0o200000
const O_CLOEXEC_FLAG : int = 0o2000000
const O_NOFOLLOW_X86 : int = 0o400000
const O_NOFOLLOW_ASM_GENERIC : int = 0o100000
const CRASH_FRAME_MAX : int = 64

@extern
public unsafe func openat(dirfd : int, path : *char, flags : int, mode : u32) : int

@extern
public unsafe func readlink(path : *char, buf : *mut char, bufsiz : size_t) : isize

@extern
public func getpid() : int

@extern
public func _exit(status : int) : void

@extern
public unsafe func backtrace(buffer : *mut *void, size : int) : int

public func platform_pid() : int {
    return unsafe(getpid())
}

public func platform_exe_path() : string {
    var buf : [4096]char
    var n = unsafe(readlink("/proc/self/exe", &raw mut buf[0], 4096u))
    if(n <= 0) { return string() }
    return unsafe(string.make_no_len(&raw mut buf[0]))
}

func crash_open_flags() : int {
    var flags : int = O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC_FLAG
    comptime if(def.x86_64 || def.i386) { flags = flags | O_NOFOLLOW_X86 }
    comptime if(def.arm || def.aarch64 || def.riscv64) { flags = flags | O_NOFOLLOW_ASM_GENERIC }
    return flags
}

func fd_write_all(fd : int, data : *void, count : size_t) : void {
    var off : size_t = 0u
    while(off < count) {
        var n = unsafe(write(fd, (data as *char + off) as *void, (count - off) as ulong))
        if(n <= 0) { return }
        off = off + (n as size_t)
    }
}

func fd_write_view(fd : int, text : string_view) : void {
    fd_write_all(fd, text.data() as *void, text.size())
}

func fd_write_unsigned(fd : int, value : u64) : void {
    var buf : [24]char
    var pos : int = 24
    if(value == 0u64) {
        pos = pos - 1
        buf[pos] = '0'
    } else {
        var v = value
        while(v > 0u64) {
            pos = pos - 1
            buf[pos] = ('0' as int + (v % 10u64) as int) as char
            v = v / 10u64
        }
    }
    fd_write_all(fd, unsafe((buf as *char + pos) as *void), (24 - pos) as size_t)
}

func fd_write_hex(fd : int, value : u64) : void {
    var prefix = string_view("0x")
    fd_write_view(fd, prefix)
    var digits = "0123456789abcdef"
    var buf : [16]char
    var pos : int = 16
    if(value == 0u64) {
        pos = 15
        buf[pos] = '0'
    } else {
        var v = value
        while(v > 0u64) {
            pos = pos - 1
            buf[pos] = digits[(v & 0xFu64) as size_t]
            v = v >> 4u64
        }
    }
    fd_write_all(fd, unsafe((buf as *char + pos) as *void), (16 - pos) as size_t)
}

func crash_write_metadata(sig : int, now : i64) : void {
    var flags = crash_open_flags()
    var fd = unsafe(openat(g_crash_dir_fd, "metadata.json", flags, 0o600u))
    if(fd < 0) { return }
    fd_write_all(fd, &raw mut g_meta_prefix[0] as *void, g_meta_prefix_len) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    fd_write_unsigned(fd, platform_pid() as u64)
    var ts_key = string_view(",\"timestamp_unix\":")
    fd_write_view(fd, ts_key)
    fd_write_unsigned(fd, now as u64)
    var sig_key = string_view(",\"signal\":")
    fd_write_view(fd, sig_key)
    fd_write_unsigned(fd, sig as u64)
    var close_brace = string_view("}")
    fd_write_view(fd, close_brace)
    unsafe { close(fd) }
}

func crash_write_backtrace(sig : int) : void {
    var flags = crash_open_flags()
    var fd = unsafe(openat(g_crash_dir_fd, "backtrace.txt", flags, 0o600u))
    if(fd < 0) { return }
    var header = string_view("Chemical UI crash backtrace\nsignal=")
    fd_write_view(fd, header)
    fd_write_unsigned(fd, sig as u64)
    var nl = string_view("\nexe=")
    fd_write_view(fd, nl)
    if(g_exe_path_len > 0u) {
        fd_write_view(fd, buffer_view(&raw mut g_exe_path[0], g_exe_path_len)) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    }
    var nl2 = string_view("\nframes (raw return addresses):\n")
    fd_write_view(fd, nl2)

    var frames : [CRASH_FRAME_MAX]*void
    var n = unsafe(backtrace(&raw mut frames[0], CRASH_FRAME_MAX))
    if(n < 0) { n = 0 }
    var i : int = 0
    while(i < n) {
        var lb = string_view("[")
        fd_write_view(fd, lb)
        fd_write_unsigned(fd, i as u64)
        var rb = string_view("] ")
        fd_write_view(fd, rb)
        fd_write_hex(fd, frames[i] as ubigint)
        fd_write_view(fd, string_view("\n"))
        i = i + 1
    }
    var footer = string_view("-- END OF BACKTRACE --\n")
    fd_write_view(fd, footer)
    unsafe { close(fd) }
}

func crash_write_logs() : void {
    var flags = crash_open_flags()
    var fd = unsafe(openat(g_crash_dir_fd, "logs.txt", flags, 0o600u))
    if(fd < 0) { return }
    if(g_log_len > 0u) {
        fd_write_all(fd, &raw mut g_log[0] as *void, g_log_len) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    } else {
        fd_write_view(fd, string_view("(no UI log lines recorded)\n"))
    }
    unsafe { close(fd) }
}

func crash_write_state() : void {
    var flags = crash_open_flags()
    var fd = unsafe(openat(g_crash_dir_fd, "state.json", flags, 0o600u))
    if(fd < 0) { return }
    if(g_state_len > 0u) {
        fd_write_all(fd, &raw mut g_state[0] as *void, g_state_len) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    } else {
        fd_write_view(fd, string_view("{}\n"))
    }
    unsafe { close(fd) }
}

func crash_entry(sig : int) : void {
    unsafe { handle_crash(sig) }
}

func handle_crash(sig : int) : void {
    if(g_crashing != 0) {
        unsafe { _exit(128 + sig) }
    }
    g_crashing = 1
    g_handled_signal = sig
    var t : time_t = 0
    unsafe { time(&raw mut t) }
    crash_write_metadata(sig, t as i64)
    crash_write_backtrace(sig)
    crash_write_logs()
    crash_write_state()
    if(g_crash_dir_fd >= 0) {
        unsafe { close(g_crash_dir_fd) }
        g_crash_dir_fd = -1
    }
    unsafe { _exit(128 + sig) }
}

/// Install the Linux SIGSEGV/SIGFPE/SIGILL handlers and pre-create the bounded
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
    var flags : int = O_RDONLY | O_DIRECTORY_FLAG | O_CLOEXEC_FLAG
    var fd = unsafe(open(&raw mut g_crash_dir[0], flags, 0))
    if(fd < 0) {
        return Result.Err<string, DiagnosticsError>(
            DiagnosticsError.Io(string("cannot open crash bundle directory")))
    }
    g_crash_dir_fd = fd
    g_crashing = 0

    // Warm glibc's backtrace path outside the signal handler.
    var warm : [8]*void
    var warm_rc = unsafe(backtrace(&raw mut warm[0], 8))

    var sig_segv = unsafe(signal(SIGSEGV, crash_entry))
    var sig_fpe = unsafe(signal(SIGFPE, crash_entry))
    var sig_ill = unsafe(signal(SIGILL, crash_entry))
    g_installed = true
    return Result.Ok<string, DiagnosticsError>(dir)
}

} // namespace diagnostics

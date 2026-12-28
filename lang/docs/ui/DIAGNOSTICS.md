# diagnostics — opt-in crash and error bundles

`diagnostics` writes bounded local bundles for typed UI errors and, on Linux
for `SIGSEGV`/`SIGFPE`/`SIGILL` crashes and on Windows for fatal SEH
exceptions (access violation, illegal instruction, divide-by-zero/overflow,
stack overflow, fail-fast, heap corruption). It never uploads anything.

## Configure

```chemical
var cfg = diagnostics::DiagnosticsConfig.make(
    "ui_settings", "1.0.0", "tcc", "linux-x86_64",
    "/tmp/ui-settings-diagnostics")
cfg.screenshot_path = "/tmp/last-frame.png"   // optional
diagnostics::configure(&cfg)

diagnostics::record_log("ui: clicked save")
diagnostics::record_state("{\"screen\":\"settings\"}")
var installed = diagnostics::install_crash_handler()   // Linux / Windows
```

`configure` creates the root, keeps app/version/backend/target in fixed buffers,
and copies the optional real screenshot at install/report time (bounded to
8 MiB). `record_log` keeps the last configured bytes (16384 by default, capped
at 65536); `record_state` keeps the latest bounded JSON snapshot.

## Non-crash report

```chemical
var report = diagnostics::report_error("ui_error", "failed to save: disk full")
```

The report directory contains:

| File | Contents |
|------|----------|
| `metadata.json` | schema, kind=`error`, app/version/backend/target, pid, Unix + ISO timestamp, exe, error kind/message, screenshot source |
| `logs.txt` | bounded recent UI log lines |
| `state.json` | latest bounded UI state snapshot (`{}` if none) |
| `README.txt` | bundle contract and privacy note |
| `screenshot.png` | optional real screenshot bytes |

## Crash bundle (Linux)

`install_crash_handler` pre-creates `crash-<pid>-<epoch>/`, pre-opens its
directory fd, copies the optional screenshot, warms `backtrace`, and installs
handlers for `SIGSEGV`, `SIGFPE`, and `SIGILL`. In the handler:

* `metadata.json` is written through `openat` + `write` (no allocation);
* `backtrace.txt` contains up to 64 raw return addresses and the executable
  path (`addr2line`/`llvm-symbolizer` can resolve them later);
* `logs.txt` and `state.json` are written from the fixed snapshots;
* `README.txt` was pre-created.

`_exit(128 + signal)` then terminates the process (139/136/132). The handler
uses signal-safe syscalls and stack buffers. `backtrace` itself is warmed
outside the handler and is best-effort, not a strict POSIX
async-signal-safety claim. Bundle sizes are bounded by the fixed log/state
buffers, 64 frames, and `MAX_SCREENSHOT_BYTES`.

Other targets return `DiagnosticsError.Unsupported` from
`install_crash_handler`; configuration and non-crash reports remain available.

## Crash bundle (Windows)

On Windows, `install_crash_handler` pre-creates `crash-<pid>-<epoch>/`, copies
README/screenshot, converts the bundle path to UTF-16, loads `dbghelp.dll`
dynamically (no import library) and installs `AddVectoredExceptionHandler`
(first-chance handling for fatal SEH exception codes) with
`SetUnhandledExceptionFilter` as a fallback. `platform_pid()` uses
`GetCurrentProcessId`; `platform_exe_path()` uses `GetModuleFileNameW` and
UTF-8 conversion, so non-crash reports also have a real pid/exe on Windows.

In the handler (fixed buffers and Win32 `CreateFileW`/`WriteFile` only):

* `metadata.json` has the usual fields plus decimal `exception_code` (for
  example `3221225477` for `0xC0000005`) and `exception_address` (`"0x..."`);
* `backtrace.txt` records the exception code, executable path and up to 64 raw
  return addresses captured with `RtlCaptureStackBackTrace` (handler frames
  included; not symbolized);
* `logs.txt` and `state.json` come from the bounded snapshots; `README.txt` and
  the optional `screenshot.png` were pre-created at install time;
* when `MiniDumpWriteDump` is available through `dbghelp.dll`, a real
  `minidump.dmp` is written. If the local dbghelp rejects an embedded exception
  stream, the handler falls back to a real process/thread/module dump without
  that stream; the exception code and address remain in metadata/backtrace.

The process then exits with the exception code (for example `0xC0000005`).
Configuration and handler state are thread-local; install/configure on the
thread that will crash. As on Linux there is no symbolization or network
upload.

## Limits

* The handler is installed on Linux and Windows only; no macOS handler is
  claimed.
* Configuration is thread-local. Install/configure on the thread that will
  crash (normally the UI/main thread).
* The crash directory is created at install time; a crash before install
  writes no bundle.
* No symbolization, minidump, network upload, or retry queue is included.

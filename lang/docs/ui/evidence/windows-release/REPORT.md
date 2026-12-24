# Windows release platform slice (P8.2b update/crash + P8.2a assets/bundle)

Worktree: `C:\Users\ACER\AppData\Local\Temp\opencode\wt-windows-release` (branch `ui/windows-release`)
Host: Windows 11 Pro x64 (10.0.26300), LLVM `Compiler.exe`, OpenSSL 3.2.1, Python 3.12.

## Commands and results

1. Windows-native validation harness (67 checks, all PASS):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui-p82b-windows.ps1 `
  -Compiler "D:\Programming\Chemical\chemical\cmake-build-debug\Compiler.exe" `
  -OutDir "out\windows-release" `
  -LogDir "lang\docs\ui\evidence\windows-release\logs"
```

Result: `PASS=67 FAIL=0` (see `harness.log` and `logs/*.log`). The harness stages a
copy of the debug compiler beside a junction to this worktree's `lang/libs` and
passes the clang resource dir, so the worktree libraries are what get compiled.

2. Windows bundle packager (real `ui_media` assets, 6 covers, relocatable ZIP):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui-bundle-windows.ps1 `
  -App media -Version 0.6.0 -OutDir out\windows-release-bundle `
  -Binary out\windows-release\ui_windows_release_probe.exe -NoBuild
```

Result: `PASS app=media module=ui_media assets=6`, `chemical-ui-media-0.6.0-windows-x64.zip`
(330668 bytes, sha256 `e96f56cbf49165cb12d035d72eca0756b29c08984ffda34ec8bc85c1ca43a4d6`).
The harness extracts that ZIP to a relocated directory, runs the `.cmd` launcher
from an unrelated CWD with `CHEMICAL_UI_ASSETS` unset, and resolves both
`manifest.json` and `covers/cover_0.png` from the extracted bundle. It also
checks the extracted bundle contains no developer repository path.

3. Chemical-only UI audit:

```bash
bash scripts/ui-chemical-only.sh
```

Result: `PASS (18 UI source tree(s), 0 forbidden source files, 0 link c entries)`.

## What is implemented and verified

### P8.2b Windows update feed (`lang/libs/update_feed`)

- New pure-Chemical RFC 8032 Ed25519 verifier in `windows/verify.ch` (no C shim,
  no OpenSSL DLL, no new `link c`). It uses the pure-Chemical SHA-512 from `crypto`,
  8x32-bit field limbs, extended twisted-Edwards point arithmetic, canonical
  point decoding (rejects `y >= p`, invalid square roots, `x=0` with sign 1),
  small-order point rejection, strict `S < L`, and verifies `[S]B = R + [k]A`.
  Ed25519 verification inputs are public data, so this path is not constant-time.
- `chemical.mod` selects the real OpenSSL verifier on Linux, the pure-Chemical
  verifier on Windows, and typed `CryptoUnsupported()` elsewhere.
- `file_url_path` accepts Windows drive-letter file URLs (`file:///C:/...` and
  `file://C:/...`) while preserving the POSIX branch.
- Existing manifest parsing, canonical payload, semver, SHA-256 (pure Chemical),
  size/download checks and atomic `.part` rename work on Windows.
- Verified with real OpenSSL-generated Ed25519 signatures: canonical payload,
  available/up-to-date/incompatible, base64 signature, Windows `file://C:/...`
  URL, tampered manifest, wrong key, app/channel mismatch, unknown field,
  prerelease ordering, download bytes, reuse, no `.part` leftovers, SHA-256
  mismatch leaves no destination, signed size lie, unsupported https URL,
  missing manifest typed I/O error.

### P8.2b Windows diagnostics/crash (`lang/libs/diagnostics`)

- `windows/crash_windows.ch` provides `platform_pid()` via `GetCurrentProcessId`
  and `platform_exe_path()` via `GetModuleFileNameW` + UTF-8 conversion.
- Non-crash error report works on Windows with real pid/exe, metadata/logs/state/
  README/screenshot; tested with and without screenshot.
- `install_crash_handler()` pre-creates `crash-<pid>-<epoch>/`, copies README and
  optional screenshot, converts the path to UTF-16, dynamically loads
  `dbghelp.dll` (`MiniDumpWriteDump`) and installs `AddVectoredExceptionHandler`
  (fatal SEH codes) plus `SetUnhandledExceptionFilter` fallback.
- The handler writes `metadata.json` (`exception_code`, `exception_address`),
  `backtrace.txt` (raw frames via `RtlCaptureStackBackTrace`),
  `logs.txt`, `state.json`, and attempts a real `minidump.dmp`; it uses fixed
  buffers/Win32 file APIs and exits with the exception code.
- Verified with a real child-process access violation: exit code `0xC0000005`,
  crash directory and all seven files non-empty; metadata has exception code
  `3221225477` and address `0x...`; logs/state captured; minidump non-empty.
- Minidump caveat: on this host `MiniDumpWriteDump` with a non-null exception-info
  struct returns failure `0x800703E6` (ERROR_NOACCESS); the handler falls back to
  a real `MiniDumpWriteDump` process/thread/module snapshot without the embedded
  exception stream (verified non-empty, 39 KB in the harness run). Exception code
  and address remain in `metadata.json`/`backtrace.txt`; this is documented in the
  library README rather than hidden.

### P8.2a Windows assets/bundle (`lang/libs/ui_assets`, `scripts/ui-bundle-windows.ps1`)

- `exe_dir` on Windows uses `GetModuleFileNameW` (UTF-16 -> UTF-8) in
  `win/path.ch`; `parent_dir` handles `/` and `\`, drive-letter roots (`C:\foo`
  -> `C:\`) and quoted/spaced invocations. POSIX behavior is unchanged.
- `CHEMICAL_UI_ASSETS` root, `<exe-dir>/assets` portable root,
  missing/traversal/backslash/colon/absolute asset handling verified from an
  unrelated CWD (including relative executable invocation).
- `scripts/ui-bundle-windows.ps1` validates and stages assets/manifest hashes,
  copies a binary (built or supplied via `-Binary`), writes a `.cmd` launcher that
  sets `CHEMICAL_UI_ASSETS=%~dp0assets`, places the exe beside `assets/` for
  exe-relative resolution, neutralizes embedded developer root paths, and produces
  a relocatable folder + ZIP. It honestly fails with a clear message if asked to
  build the example app while the Win32 host is missing.
- Scope note: this is a relocatable folder/ZIP, not an MSI/MSIX installer.

## Blockers / remaining work

- Building the four real UI example apps on Windows is still blocked by the
  separate Win32 host workstream: an attempted `ui_settings` app build fails in
  existing `lang/libs/ui_debug/src/debug.ch` (missing switch defaults, unresolved
  `pthread_create`/`pthread_join`). Bundle validation therefore packages the
  standalone probe binary with the real `ui_media` example assets and exercises
  the launcher/asset resolution path; re-running `ui-bundle-windows.ps1` without
  `-Binary` once the host lands will package the real app binary.
- Minidump exception stream is absent on this host due to the dbghelp failure
  above; the fallback is a real dump but has no exception stream.
- Crash backtrace frames are raw handler-stack addresses (not symbolized);
  `exception_address` is the real faulting instruction.
- Linux runtime was not re-run on this Windows host; Linux source selection and
  implementations (`posix/verify.ch`, `posix/crash_linux.ch`, POSIX transport
  branch) were kept unchanged.

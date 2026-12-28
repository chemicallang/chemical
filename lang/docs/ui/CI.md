# UI CI matrix and flake policy (P6.5)

**State:** Linux and Windows jobs are hard gates in `.github/workflows/ui.yml`.
The Windows `windows-native` job runs on `windows-latest` and gates the
headless/device-independent UI suite plus standalone Windows test modules when
present; it has been validated locally/structurally on a Windows host but has
**not been run on GitHub Actions yet**, and it makes no full-GPU-renderer or
golden-parity claim. macOS, GPU functional CI and WASM Playwright are
**blocked** or **not-applicable** in this packet; they are never represented by
a green placeholder job, a `continue-on-error` scaffold, or a silent skip.

Run the local checker:

```bash
./scripts/ui-ci-check.sh --check
./scripts/ui-ci-check.sh --matrix
./scripts/ui-ci-check.sh --self-test
```

`scripts/ui-ci-check.sh` validates the workflow YAML, job names, action pins,
script paths, shell script flags, PowerShell script parameters (statically from
the declared `$Param` names, so no `pwsh` is needed on Linux), artifact
retention, Windows static-check tools and path triggers, and the absence of
`continue-on-error`/`if: false` on required UI jobs. It prints the target matrix
below. It requires `python3-yaml` (`sudo apt-get install -y python3-yaml`).

## Target matrix

| Target | Status | What actually runs / why not |
|---|---|---|
| Linux contracts | implemented | `contracts`: harness self-test, API index, P0.3a verification, bench self-test, CI policy checker + self-test |
| Linux headless | implemented | `linux-headless`: TCC build, `--filter headless`, `uitest`, `semantics`, `audit`; logs uploaded |
| Linux Xvfb + GTK3 + llvmpipe | implemented | `linux-xvfb-gtk`: apt GTK/WebKit/Xvfb/Mesa, `xvfb-run` with `LIBGL_ALWAYS_SOFTWARE=1`; `--filter gtk`, `headless`, `a11y` fixture under `dbus-run-session`; logs uploaded |
| Linux Wayland headless | implemented | `linux-wayland-headless`: Weston headless backend (`--use-pixman`) + `GDK_BACKEND=wayland`; `--filter gtk`; not exercised on the development host because it has no compositor |
| Linux goldens | implemented | `linux-goldens`: `scripts/ui-goldens.sh --check`; pixel/file hashes gated; logs uploaded |
| Linux LLVM | implemented | `contract-snippets`: TCC + LLVM builds, TCC/LLVM contract, LLVM `headless` + `uitest` |
| Linux bench counters | implemented | `bench-counters`: TCC + LLVM, all 7 scenes, deterministic counter gate + report; artifacts uploaded |
| UI comparison matrix | implemented | separate `ui-compare.yml` (P6.7): egui/iced/Qt/GTK/Flutter matrix + Chemical reference; report job fails with `--strict` when no same-scenario pair exists |
| Flake policy | implemented | this document + `scripts/ui-ci-check.sh` |
| Windows native | **implemented** | `windows-native` on `windows-latest`: `scripts/setup.ps1 -WithLlvm` (Git submodules, libtcc, prebuilt LLVM under Git Bash), `scripts/build.ps1 -Jobs 4` (locates VS via vswhere/known paths, loads `vcvars64.bat`, configures CMake+Ninja, builds `Compiler` and `TCCCompiler`, validates both executables and `--version`), then `scripts/ui-ci-windows.ps1 -Compiler llvm`: read-only Python static checks (`ui_catalog.py --check`, `ui_gen_theme.py --check`, `ui_goldens.py check`, `ui_bench.py self-test`, `ui_lint.py` full-tree + `--fixtures`, `ui_api_index.py --check`, `ui_chemical_only.py` + `--self-test`), LLVM contract compile+run (`scripts/ui-test.ps1 -Filter contract`, expects `ui contract PASS`), default headless/device-independent suite (`scaffold`, `headless`, `uitest`, `semantics`, `audit`, `windows`; rejects `BLOCKED`/`SKIPPED`), and standalone modules `lang/tests/ui_win32`, `lang/tests/ui_windows_text`, `lang/tests/ui_windows_gpu` when present (compile with LLVM `Compiler.exe`, exit 0, no `FAIL`/`BLOCKED`/`SKIPPED`; a missing module is printed explicitly as `NOT PRESENT` and never counted as a pass). Logs uploaded as a diagnostic artifact with 14-day retention (`if-no-files-found: warn`: an early setup/build failure can occur before any log exists; the step exit codes are the gate). `TCCCompiler` is built and `--version`-checked, but CI uses the LLVM `Compiler` for UI test binaries because TCC app linking/GPU startup on Windows is still being fixed; the standalone modules exercise real Win32/DirectWrite/Vulkan-WSI paths (including per-rect partial present, DwmFlush vsync, tray notifications, Unicode clipboard and MSAA; native UIA remains open), but no full GPU display-list renderer or golden parity is gated here. The Win32 debug probe `lang/tests/ui_windows_debug` (driven by `probe.py` against a built app) and the Windows `ui_cli`/MCP/debug PowerShell wrappers are not in the default module list, so `ui-ci-windows.ps1` does not gate them. This job has not yet run on GitHub Actions. |
| macOS native | **blocked** | No native macOS runner job is claimed. The Cocoa host (P3.4) is not implemented/verified. |
| GPU functional (lavapipe) | **not-applicable** | P3.11a has a real offscreen clear/readback primitive, P3.11b a real headless-surface/swapchain/acquire/present primitive, P3.11c a real Wayland/X11 window surface + swapchain + acquire/clear/readback/`vkQueuePresentKHR` path, P3.11d real committed SPIR-V shader modules, a graphics pipeline and a `vkCmdDraw(3)` pipeline draw/readback, and P3.11e real UI-frame texture upload, nearest sampling and GPU readback/present, all exercised by `--filter gpu` (and `--filter texture`/`--filter pipeline`) on RADV and llvmpipe. There is still no GPU display-list UI renderer, so no functional GPU *UI render* CI job is claimed. |
| GPU functional (SwiftShader) | **not-applicable** | No WebGPU/WebGL renderer or JS/WASM backend exists in this packet. |
| GPU functional (WARP) | **not-applicable** | No D3D12 renderer and no functional GPU UI render CI claim; the Windows job is headless/device-independent only. |
| WASM Playwright | **not-applicable** | No WASM backend/bundle exists (P3.7/P3.13). No Playwright job is claimed. |

`implemented` means the job exists in `.github/workflows/ui.yml` and is a hard
gate. `blocked` means a real native host/implementation is missing.
`not-applicable` means the backend/renderer does not exist in this packet.

## Windows local commands (same scripts as CI)

```powershell
./scripts/setup.ps1 -WithLlvm                 # submodules + lib/tcc + out/host (Git Bash helpers)
./scripts/build.ps1                           # locate VS, vcvars64, CMake/Ninja, Compiler + TCCCompiler
./scripts/build.ps1 -Jobs 4                   # bounded parallelism
./scripts/build.ps1 -Configure                # force CMake reconfigure (cache exists otherwise)
./scripts/build.ps1 -NoLlvm -Target TCCCompiler
./scripts/build.ps1 -SkipBuild                # locate VS/CMake and report plan/prerequisites only
./scripts/ui-test.ps1 -ListFilters            # default/blocked/likely-filter list
./scripts/ui-test.ps1 -Compiler llvm -Filter contract
./scripts/ui-test.ps1 -Filter lint            # python scripts/ui_lint.py + fixtures + JSON (no compiler needed)
./scripts/ui-test.ps1 -Compiler llvm          # default suite: scaffold headless uitest semantics audit windows
./scripts/ui-test.ps1 -Compiler llvm -BuildOnly
./scripts/ui-test.ps1 -Compiler llvm -NoBuild -Filter headless
./scripts/ui-test.ps1 -Compiler llvm -Smoke -Example ui_settings   # compile + --ui-headless run
./scripts/ui-ci-windows.ps1 -Compiler llvm    # same gate as the windows-native job
```

`scripts/ui-test.ps1` uses `Compiler.exe`/`TCCCompiler.exe` under
`cmake-build-debug` (or `-CompilerPath`), writes the executable and logs under
the ignored `lang/tests/ui/build/windows/` directory, and invokes the test binary
with `--filter <tag>`. `-Filter lint` runs the cross-platform
`scripts/ui_lint.py` directly (no compiler binary needed) and writes
`lint.log`, `lint-fixtures.log` and `lint.json` under the same ignored logs
directory. It prints `BLOCKED` and exits `3` for GTK/Linux-only filters (`gtk`,
`a11y`, `a11y_text`, `system_ime`, `native`, `multiwindow`, `chat_native`,
`media_native`, `*`) and for bash-runner probe modes not ported to PowerShell
(`cli`, `mcp`, `debug`, `watch`, `p82b`, `update`, `diagnostics`); it never
converts them to `PASS`. `-Smoke` cannot be combined with `-Filter` (it exits `2`
with a usage hint); the example smoke mode runs `-Smoke -Example ui_settings`
with `--ui-headless` (one deterministic headless frame) and a timeout;
interactive window/GUI smoke is covered by the standalone `lang/tests/ui_win32`
module (real Win32 window tests), not by `-Smoke`.

`scripts/ui_lint.py`, `scripts/ui_api_index.py` and `scripts/ui_chemical_only.py`
are the cross-platform Python ports of the rule engines previously inline in
`scripts/ui-lint.sh`, `scripts/ui-api-index.sh` and `scripts/ui-chemical-only.sh`.
The three `.sh` files remain as thin `python3`/`python` wrappers with the same
CLI, markers and exit codes, so Linux CI runs the same Python logic. They use
`python` on Windows (not the Store `python3` alias), LF output and universal
newlines for stable line numbers.

## Flake policy — no silent skips

1. **No retries by default.** A failing required job fails the workflow. There
   is no automatic retry action and no `continue-on-error: true` on a required
   UI job.
2. **A retry requires a recorded flake.** If a retry is ever added, it must
   reference a tracked issue with a `FLAKE-ID: <id>` comment next to the retry
   and record the retry in the job log. The checker rejects retry machinery
   without a `FLAKE-ID`.
3. **No silent skip.** `if: false`, `continue-on-error`, and swallowing
   commands (`|| true`) are not allowed on required UI jobs. A test that cannot
   run must fail or report an explicit `blocked`/`not-applicable` status.
4. **Display tests assert not-blocked.** The GTK and Wayland jobs grep their
   own log for `gtk BLOCKED` and fail if the display-dependent tests fell back
   to the no-display pass. The a11y probe exits `3` when AT-SPI/display is
   unavailable, which fails the job. Feature-level typed `BLOCKED` lines (for
   example a clipboard manager that the compositor does not provide) remain
   visible in the uploaded log; they are never converted into a green job by
   `continue-on-error`.
5. **Windows gates assert not-blocked and not-skipped.** `scripts/ui-test.ps1`
   rejects `BLOCKED`/`SKIPPED` output and requires the expected
   `ui <filter> PASS` marker for the required filters (`scaffold`, `headless`,
   `uitest`, `semantics`, `audit`, `windows`, `contract`). `-Filter lint`
   requires the full-tree lint, fixtures and JSON checks to all exit `0`.
   `scripts/ui-ci-windows.ps1` also runs the full Python static gates
   (`ui_catalog`, `ui_gen_theme`, `ui_goldens`, `ui_bench`, `ui_lint` +
   fixtures, `ui_api_index --check`, `ui_chemical_only` + self-test), compiles
   and runs present standalone modules as hard gates, and prints `NOT PRESENT`
   for absent modules without counting them as a pass.
6. **Artifacts are retained.** Every upload declares `retention-days` (14 days
   for PR jobs, 30 days for the nightly) and `if-no-files-found: error` where
   the artifact is the gate evidence. The Windows `ui-windows-logs` artifact is
   a log-only diagnostic upload with `if-no-files-found: warn` (an early
   setup/build failure can happen before any log exists); the gate evidence is
   the step exit codes, not the artifact.
7. **Wall-clock is not a shared-runner gate.** Nightly wall-clock samples are
   recorded and uploaded, but only deterministic counters gate on a shared
   runner. A pinned reference machine is required before cross-run p99 gating.

## Local limitations

The Linux development host is Linux/Wayland with GTK3 runtime libraries but no
Xvfb, no Wayland compositor, and no GTK development headers. Therefore the
Xvfb and Wayland jobs cannot be exercised locally; their commands and flags are
validated by `scripts/ui-ci-check.sh`, and GitHub Actions is the authoritative
run. No local result is claimed for them.

Windows scripts are validated locally on a Windows 11 x64 host with Visual
Studio 2022 (MSVC 14.44), CMake, Ninja, Git Bash, Python 3.12 (`python`, not the
Windows Store `python3` alias) and the prebuilt libtcc/LLVM artifacts:
PowerShell syntax checks, `build.ps1 -SkipBuild`, `ui-test.ps1 -ListFilters`,
blocked-filter exit code `3`, `-Smoke -Filter` usage error, `ui-test.ps1 -Filter
contract` and `-Filter lint` against the rebuilt compilers pass. On this host
`python scripts/ui_lint.py --fixtures` passes all fixture checks (15 rules, 16
bad-fixture checks, seeded multi-rule fixture caught 5 rules), full-tree
`python scripts/ui_lint.py` reports `pass (0 findings; UI-PANIC-003 30 hits, 30
whitelisted)` (the stale gitignored `lang/compiled/ui_probe/window1` whitelist
row was removed), `python scripts/ui_api_index.py --check` matches the committed
baseline byte-for-byte, and `python scripts/ui_chemical_only.py` passes across
all 18 UI source trees plus its `--self-test`. The Windows host/text/Vulkan/
debug slices are merged on `main`: `scripts/ui-test.ps1 -Compiler llvm` passes
the default suite (`scaffold`, `headless`, `uitest`, `semantics`, `audit`,
`windows`) plus additional `host`, `shaper` and `gpu` filters, and the
standalone `ui_win32`, `ui_windows_text` and `ui_windows_gpu` modules pass
(real Win32 host/DirectWrite/Vulkan WSI); the real-TCP
`lang/tests/ui_windows_debug/probe.py` passes 266 checks + fallback (`cceb136a8`,
not in default modules); Windows `ui_cli`/MCP/probe tooling (`15f8746b0`) is
verified by `ui-probe-windows.ps1` (exit 0; `ui_cli_probe.py` 117 checks/70
calls, temp discovery 113/69, `ui-mcp-probe.py` 147 checks/29 tools, wrapper
handshake tool_count=29); Windows MSAA a11y is externally verified while
native UIA remains unimplemented (`18b74043d`); and `win_gpu PASS` covers the
new shape/effect shaders, display-list conversion parity and bounded
recovery/CPU fallback (`89044bfc4`, injected only, `renderer_implemented`
still false). `scripts/ui-ci-check.sh --check/--self-test/--matrix/--json`
passes for the workflow. On final merged main the integrated local verification
PASSED: `scripts/ui-ci-windows.ps1 -Compiler llvm` exit 0 (static checks,
contract, default suite, `ui_win32`/`ui_windows_text`/`ui_windows_gpu` modules)
and `scripts/ui-probe-windows.ps1 -SkipBuild -WithTempDiscovery -WithRawProbe`
exit 0 (smoke, `ui_cli_probe.py` 117 checks/70 calls, temp discovery 113/69,
`ui-mcp-probe.py` 147 checks/29 tools, raw debug probe 266 checks + fallback;
one stale probe a11y assertion updated to expect `HostCaps.a11y=true` for
MSAA). The `windows-native` GitHub Actions job has not yet run on GitHub
Actions (local Windows host only); do not report that job as green until it
does. Native Windows UIA, live physical IME composition, real hardware device
loss and full GPU renderer/golden parity remain open.
`TCCCompiler.exe` builds and passes the contract check locally, but direct TCC
app/hello linking on Windows still reports `unresolved reference to main` and
TCC-built apps crash in `ui_gpu::resolve`/`vkCreateInstance` (`e06d7363`,
reproduced in reduced C under TCC). A TCC `ui_settings` build previously failed
in `RegOpenKeyExA` translation; the type mismatch in
`lang/libs/ui_fonts/win/registry.ch` was fixed in `56f34f0e3` (re-verification
pending). Do not claim TCC-native app support on Windows until those are fixed;
use the LLVM `Compiler.exe` for Windows UI binaries.

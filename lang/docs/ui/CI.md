# UI CI matrix and flake policy (P6.5)

**State:** Linux jobs are real GitHub Actions gates. Windows, macOS, GPU
functional CI and WASM Playwright are **blocked** or **not-applicable** in this
packet; they are never represented by a green placeholder job, a
`continue-on-error` scaffold, or a silent skip.

Run the local checker:

```bash
./scripts/ui-ci-check.sh --check
./scripts/ui-ci-check.sh --matrix
./scripts/ui-ci-check.sh --self-test
```

`scripts/ui-ci-check.sh` validates the workflow YAML, job names, action pins,
script paths, script flags, artifact retention, and the absence of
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
| Windows native | **blocked** | No native Windows runner job is claimed. The Win32 host (P3.3) is not implemented/verified, so a `windows-*` job would be a false claim. |
| macOS native | **blocked** | No native macOS runner job is claimed. The Cocoa host (P3.4) is not implemented/verified. |
| GPU functional (lavapipe) | **not-applicable** | P3.11a has a real offscreen clear/readback primitive, P3.11b a real headless-surface/swapchain/acquire/present primitive, P3.11c a real Wayland/X11 window surface + swapchain + acquire/clear/readback/`vkQueuePresentKHR` path, P3.11d real committed SPIR-V shader modules, a graphics pipeline and a `vkCmdDraw(3)` pipeline draw/readback, and P3.11e real UI-frame texture upload, nearest sampling and GPU readback/present, all exercised by `--filter gpu` (and `--filter texture`/`--filter pipeline`) on RADV and llvmpipe. There is still no GPU display-list UI renderer, so no functional GPU *UI render* CI job is claimed. |
| GPU functional (SwiftShader) | **not-applicable** | No WebGPU/WebGL renderer or JS/WASM backend exists in this packet. |
| GPU functional (WARP) | **not-applicable** | No D3D12 renderer and no native Windows host. |
| WASM Playwright | **not-applicable** | No WASM backend/bundle exists (P3.7/P3.13). No Playwright job is claimed. |

`implemented` means the job exists in `.github/workflows/ui.yml` and is a hard
gate. `blocked` means a real native host/implementation is missing.
`not-applicable` means the backend/renderer does not exist in this packet.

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
5. **Artifacts are retained.** Every upload declares `retention-days` (14 days
   for PR jobs, 30 days for the nightly) and `if-no-files-found: error` where
   the artifact is the gate evidence.
6. **Wall-clock is not a shared-runner gate.** Nightly wall-clock samples are
   recorded and uploaded, but only deterministic counters gate on a shared
   runner. A pinned reference machine is required before cross-run p99 gating.

## Local limitations

The development host is Linux/Wayland with GTK3 runtime libraries but no
Xvfb, no Wayland compositor, and no GTK development headers. Therefore the
Xvfb and Wayland jobs cannot be exercised locally; their commands and flags are
validated by `scripts/ui-ci-check.sh`, and GitHub Actions is the authoritative
run. No local result is claimed for them.

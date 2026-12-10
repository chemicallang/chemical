# P6.5 — Cross-platform CI matrix expansion: report

**Branch:** `main` · **Commit:** `a8cc413a7` · tag `ui-P6.5`  
**State:** `review`  
**Date:** 2026-12-11  
**Scope:** GitHub Actions workflows, local CI policy checker, flake policy  
**Host used for local checks:** Linux x86_64, GTK3 runtime only; no Xvfb,
no Wayland compositor, no GTK development headers.

The Linux jobs are real gates. Windows, macOS, GPU functional CI and WASM
Playwright are **blocked** or **not-applicable** in this packet. No placeholder
job, `continue-on-error` scaffold, or silent skip is used for them. That is why
the packet is `review`, not `done`.

---

## 1. What replaced the old scaffold

The old `.github/workflows/ui.yml` had two `continue-on-error: true` jobs
(`scaffold-macos`, `scaffold-windows`) that did not prove anything on a native
host, and a `scaffold-linux` step that asserted `ui-shot.sh` returned
`EX_CONFIG` (stale since P1.10). Those were removed.

The new `ui.yml` contains only hard gates:

| Job | Runs on | What it actually executes |
|---|---|---|
| `contracts` | ubuntu-24.04 | checker + self-test, `ui-verify --self-test`, API index, P0.3a packet, bench self-test |
| `linux-headless` | ubuntu-24.04 | TCC build + `--filter headless`, `uitest`, `semantics`, `audit` (built once, later filters `--no-build`) |
| `linux-xvfb-gtk` | ubuntu-24.04 | apt Xvfb/GTK3/WebKit/Mesa/AT-SPI; `xvfb-run` + `LIBGL_ALWAYS_SOFTWARE=1` + `GALLIUM_DRIVER=llvmpipe`; `--filter gtk`, `headless`, and the real `a11y` fixture under `dbus-run-session` |
| `linux-wayland-headless` | ubuntu-24.04 | Weston headless backend (`--use-pixman`), `GDK_BACKEND=wayland`, `--filter gtk` |
| `linux-goldens` | ubuntu-24.04 | `scripts/ui-goldens.sh --check` (file + pixel hashes) |
| `contract-snippets` | ubuntu-24.04 | TCC + LLVM builds, contract checks on both, LLVM `headless` + `uitest` |
| `bench-counters` | ubuntu-24.04 | TCC + LLVM, all 7 scenes, deterministic counter gate + report |

Every test job fails if its own log reports `BLOCKED`/`SKIPPED`; the GTK step
specifically greps for `gtk BLOCKED` so a display-less fallback cannot pass.
Logs and bench results are uploaded as artifacts with explicit
`retention-days` (14 PR, 30 nightly).

`ui-bench-nightly.yml` keeps the real TCC+LLVM counter gates and wall-clock
samples, adds `permissions: contents: read`, explicit `timeout-minutes`, and
30-day artifact retention.

## 2. Target matrix

Produced by `scripts/ui-ci-check.sh --matrix`:

```
TARGET                      STATUS          NOTE
linux-contracts             implemented     contracts: self-test, API index, P0.3a, bench self-test, CI policy
linux-headless              implemented     linux-headless: headless, uitest, semantics, audit (TCC)
linux-xvfb-gtk              implemented     linux-xvfb-gtk: Xvfb + GTK3 + llvmpipe; gtk, headless, a11y fixture
linux-wayland-headless      implemented     linux-wayland-headless: weston headless + GTK; unverified on this host
linux-goldens               implemented     linux-goldens: ui-goldens.sh --check (TCC)
linux-llvm-headless         implemented     contract-snippets: LLVM contract + headless + uitest
linux-bench-counters        implemented     bench-counters: deterministic counters, TCC + LLVM
flake-policy                implemented     lang/docs/ui/CI.md + checker: no continue-on-error/retry without FLAKE-ID
windows-native              blocked         no native Windows CI host/host implementation verified in this packet
macos-native                blocked         no native macOS CI host/host implementation verified in this packet
gpu-functional-lavapipe     not-applicable  P3.11 GPU renderer not implemented; no functional render/readback
gpu-functional-swiftshader  not-applicable  no WebGPU/WebGL renderer or JS/WASM backend
gpu-functional-warp         not-applicable  no D3D12 renderer or native Windows host
wasm-playwright             not-applicable  no WASM backend/bundle in this packet (P3.7/P3.13)
```

`implemented` means the job exists and is a hard gate. `blocked` means a native
host/implementation is missing. `not-applicable` means the backend/renderer
does not exist in this packet. None of the blocked/not-applicable entries has a
job that could report a false pass.

## 3. Local checks

All commands below ran on the development host. Logs are in
`lang/docs/ui/evidence/P6.5/logs/`.

| Command | Result | Log |
|---|---|---|
| `scripts/ui-ci-check.sh --check` | PASS (YAML shape, required jobs, script paths/flags, action pins, retention, no `continue-on-error`, flake policy) | `ci-check.log` |
| `scripts/ui-ci-check.sh --self-test` | PASS (rejected injected `continue-on-error`, unpinned action, missing required job) | `ci-self-test.log` |
| `scripts/ui-ci-check.sh --matrix` | PASS (14-row matrix printed) | `ci-matrix.txt` |
| YAML parse via PyYAML | PASS (both workflows) | `yaml-parse.log` |
| `scripts/ui-test.sh --tcc --filter headless` | PASS (`ui headless PASS`) | `ui-headless.log` |
| `scripts/ui-test.sh --tcc --no-build --filter uitest` | PASS (`ui uitest PASS`) | `ui-uitest.log` |
| `scripts/ui-test.sh --tcc --no-build --filter semantics` | PASS (`ui semantics PASS`) | `ui-semantics.log` |
| `scripts/ui-test.sh --tcc --no-build --filter audit` | PASS (`ui semantics PASS`) | `ui-audit.log` |
| `scripts/ui-bench.sh --self-test` | PASS (17 checks) | `ui-bench-self-test.log` |
| `scripts/ui-docs-check.sh` | PASS (13 files, 330 links, 20 commands) | `ui-docs-check.log` |
| `scripts/ui-lint.sh` | PASS (0 findings; 31/31 panic guards whitelisted) | `ui-lint.log` |
| `scripts/ui-api-index.sh --check` | PASS (508 declarations, index matches baseline) | `ui-api-index.log` |
| `scripts/ui-catalog.sh --check` | PASS | `ui-catalog.log` |
| `scripts/ui-verify.sh --packet P6.5` | PASS (manifest + evidence) | `ui-verify.log` |

The local headless run exercises the same command/flags as `linux-headless`.
Xvfb, Wayland, GTK and a11y cannot run on this host; their commands are
validated structurally, and GitHub Actions is the authoritative run. No local
pass is claimed for them.

## 4. Flake policy (no silent skips)

`lang/docs/ui/CI.md` is the policy and the checker enforces its structural
parts:

- no automatic retries and no `continue-on-error` on required UI jobs;
- a retry must reference a recorded `FLAKE-ID`;
- no `if: false` or swallowing commands on required jobs;
- display-dependent jobs fail when the GTK tests fall back to `gtk BLOCKED`
  (no display) or the a11y probe exits blocked; feature-level typed `BLOCKED`
  lines stay visible in the uploaded log;
- artifact retention is explicit (14 days PR, 30 days nightly);
- wall-clock is recorded but not cross-run gated on a shared runner.

## 5. Why this is `review`, not `done`

P6.5 asks for Linux Xvfb + llvmpipe, Wayland headless, Windows, macOS, WASM
Playwright, and GPU functional CI on lavapipe/SwiftShader/WARP. Only the Linux
targets are real:

- **Windows/macOS:** no native host or runner was verified, and the Win32/
  Cocoa host code is still blocked (P3.3/P3.4). Adding a `continue-on-error` job
  would be a false claim, so no job is present.
- **GPU functional CI:** P3.10 has a Vulkan probe (including software-device
  enumeration) but P3.11 has no renderer, device/queue/swapchain path, or
  readback. No functional GPU render test exists to gate.
- **WASM Playwright:** no WASM backend or browser bundle exists (P3.7/P3.13).
- **Wayland/Xvfb:** the jobs are real in GitHub Actions, but this host has no
  compositor/Xvfb/GTK dev headers, so they were not exercised locally.

## 6. Files

New/changed:

- `.github/workflows/ui.yml` — real Linux matrix; removed false scaffolds
- `.github/workflows/ui-bench-nightly.yml` — retention/security/timeout refresh
- `scripts/ui-ci-check.sh` — local CI workflow/matrix checker + self-test
- `lang/docs/ui/CI.md` — target matrix and flake policy
- `lang/docs/ui/packets/P6.5.json`
- `lang/docs/ui/evidence/P6.5/` — this report and logs
- `lang/docs/ui/STATUS.md` / `STATUS.json` — P6.5 row

Unrelated concurrent working-tree changes (P6.3 report/log/packet) were
preserved and not modified by this packet.

# 8. Release checklist (P8.1 stub)

**Status:** P8.1 (release gate audit) has **not** passed (blocked by budgets /
PSS / public promotion; see [`../STATUS.md`](../STATUS.md)). P8.2a (Linux bundles,
Windows relocatable ZIP + `.cmd`, assets) and P8.2b (update/crash reporting,
Linux + Windows slice) are implemented and evidenced. Do not use this chapter as
a release certificate.

Canonical packet list: [`../EXECUTION.md`](../EXECUTION.md) Stage 8.
Live status: [`../STATUS.md`](../STATUS.md).

## 8.1 What currently exists

| Area | State | Evidence |
|---|---|---|
| Four apps build/run (TCC + LLVM) | Implemented | [`../evidence/P7.8b/`](../evidence/P7.8b/REPORT.md) |
| Linux `.deb` + portable `.tar.gz` | Implemented (P8.2a) | [`../evidence/P8.2a/`](../evidence/P8.2a/REPORT.md), [`../BUNDLES.md`](../BUNDLES.md) |
| Windows relocatable ZIP + `.cmd` launcher | Implemented (P8.2a Windows slice) | [`../evidence/windows-release/REPORT.md`](../evidence/windows-release/REPORT.md) |
| MSI/MSIX, macOS `.app`, WASM, AppImage packaging | Not implemented / not claimed | typed stubs/scaffold |
| Updates / crash reporting | Implemented (P8.2b Linux + Windows slice; no network upload/symbolization) | [`../evidence/P8.2b/REPORT.md`](../evidence/P8.2b/REPORT.md), [`../evidence/windows-release/REPORT.md`](../evidence/windows-release/REPORT.md) |
| Release gate audit | Not passed (P8.1 blocked) | [`../evidence/P8.1d/REPORT.md`](../evidence/P8.1d/REPORT.md) |

## 8.2 Gate checklist (must be filled with real results)

Copy this list into the release packet and attach logs. A blank row is not a
pass.

| Gate | Command | Result |
|---|---|---|
| API freeze diff | `scripts/ui-api-index.sh --check` | |
| Catalog/generated docs | `scripts/ui-catalog.sh --check` | |
| Source lint | `scripts/ui-lint.sh` | |
| Lint fixtures | `scripts/ui-lint.sh --fixtures` | |
| Docs/link/command check | `scripts/ui-docs-check.sh --full` | |
| Packet/evidence verifier | `scripts/ui-verify.sh --self-test` | |
| Full UI suite TCC | `scripts/ui-test.sh --tcc --filter '*'` | |
| Full UI suite LLVM | `scripts/ui-test.sh --llvm --filter '*'` | |
| Headless ASAN/UBSAN | `scripts/ui-test.sh --llvm --filter '*' --sanitize=address,undefined` | |
| Four app tours | `... --filter <app>_tour` × 4 | |
| Benchmarks re-measured | per-app `bench/` + `bench.json` | |
| Bundle acceptance | `scripts/ui-bundle-test.sh --all` | |
| AT-SPI automated | `scripts/ui-a11y.sh --tcc` | |
| Manual a11y | [`../A11Y-CHECKLIST.md`](../A11Y-CHECKLIST.md) | |
| Panic whitelist review | [`../PANIC_WHITELIST.md`](../PANIC_WHITELIST.md) | |
| License/asset audit | examples/assets/fonts/icons | |
| Debug-server security review | [`../PROTOCOL.md`](../PROTOCOL.md) §1 | |
| Fresh-clone examples build | P8.1/P8.2b | |
| Public `ui-examples` URL | P8.1 (`gh repo view`) | |

## 8.3 Claim rules

- Performance claims name the LLVM backend and the machine; do not copy numbers
  between machines.
- Full-frame headless rebuilds and damage-only/event paths are distinct; do not
  merge them into one “8 ms” claim.
- Runtime 200% reflow, live system IME, GTK ASAN leak cleanliness, macOS/WASM
  hosts, native Windows UIA (MSAA is implemented), Windows touch, clipboard
  images/drop files, a full GPU renderer, MSI/MSIX/AppImage packaging, and
  TCC-native Windows UI binaries are **not** claimed until implemented and
  evidenced. Windows Win32 host features and the Windows relocatable ZIP are
  implemented and evidenced in [`../WINDOWS_HANDOFF.md`](../WINDOWS_HANDOFF.md).
- If a gate cannot run in the release environment, record it as blocked with the
  exact reason; never convert it to a pass.

## 8.4 Definition of done for the release packet

1. Every checklist row has a real command/log/result.
2. The four apps are public (P8.1) and reproduce on both backends.
3. Bundles install/run from an unrelated CWD and resolve assets.
4. No unapproved API break; deprecations documented.
5. `STATUS.md`/`STATUS.json` are current.
6. The parent has reviewed screenshots, benchmark JSON, and the evidence tree.

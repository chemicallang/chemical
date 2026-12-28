# 5. Debugging guide

This guide assumes the real tools in this repository. A pass means a command
ran and its log shows success; a skipped tool is not a pass. Canonical details:
[`../AGENT-TOOLS.md`](../AGENT-TOOLS.md), [`../PROTOCOL.md`](../PROTOCOL.md),
[`../HOST.md`](../HOST.md), [`../A11Y-CHECKLIST.md`](../A11Y-CHECKLIST.md).

## 5.1 First triage: which host am I in?

| Symptom | Likely host/path | Check |
|---|---|---|
| No window, exits immediately | `--ui-headless` or no display | Re-run without `--ui-headless` under a display |
| Window opens then command times out | Native host smoke used `timeout` | That is the expected smoke result; inspect exit/log |
| Debug CLI cannot connect | Headless run (server not started) or discovery not ready | Use a native host (GTK3 or Win32) with `Options.debug_port`, wait for `hello` |
| Wrong/missing Media covers | Development asset root | Set `CHEMICAL_UI_ASSETS_DEV=1` or `CHEMICAL_UI_ASSETS=<...>/assets` |
| GTK ASAN reports leaks in GTK/Pango/fontconfig | GTK leak detection blocked | Use headless ASAN for leak claims |

Headless is the deterministic path used by tests/screenshots. The native debug
server runs on both real hosts (GTK3 on Linux, Win32 on Windows); headless runs
do not start it.

## 5.2 Keys, semantics, and audit

Use `ui_cli` to inspect the live tree before guessing:

```bash
scripts/ui-cli.sh --pid <pid> tree --json
scripts/ui-cli.sh --pid <pid> find --role button --name Save
scripts/ui-cli.sh --pid <pid> inspect test_id=save
scripts/ui-cli.sh --pid <pid> audit --json
```

- `audit.run` reports the live semantic tree. Exit code `6` means real
  `errors > 0`; fix the screen or document a reviewed exception.
- `ui_lint` is a **separate source-level** gate (raw tokens, unsafe/panic
  heuristics, duplicate keys, icon/token checks). Passing one does not pass the
  other. Run both:
  ```bash
  scripts/ui-lint.sh
  scripts/ui-cli.sh --pid <pid> audit --json
  ```
- Stable keys are load-bearing. Duplicate keys across sibling component roots
  are a real bug (P7.1 fixed repeated `key("...")` roots by using
  `key_of("...", id)`). If rows reorder, key by stable identity.
- `UI-A11Y-006` (preferred 44px target) warnings are common in compact app
  surfaces. The enforced minimum is 24px; justify compact targets rather than
  silencing the audit.
- `node.highlight` is a real live node overlay (apply/clear/expiry); non-press
  `action.invoke` remains typed `Unsupported`. A failure there is a protocol
  limitation, not a missing node.

In `ui_test`, assert names/roles and overflow directly:

```chemical
var _ = h.assert_semantics(&ComponentSpec.make().with_role(Role.Button).with_name("Save"))
var _ = h.assert_no_overflow()   // scroll containers excluded by design
var rep = h.audit()
```

## 5.3 `ui_test` filters and failures

Run the narrow filter first:

```bash
scripts/ui-test.sh --tcc --filter uitest
scripts/ui-test.sh --tcc --filter kit
scripts/ui-test.sh --tcc --filter semantics
scripts/ui-test.sh --tcc --filter a11y
scripts/ui-test.sh --llvm --filter media --sanitize=address,undefined
```

Exit codes: `0` pass, `1` test/build failure, `2` usage, `3` blocked (no
display/sanitizer runtime). A sanitizer run on TCC is rejected: TCC has no
instrumentation. Use `--tcc --emit-c --cc-sanitize` if you need TCC-generated C
with the system compiler, or use LLVM sanitizers.

If a test fails, read the build/run logs under `lang/tests/ui/build/`
(`ui-test-build.log`, `ui-test-run.log`). For a single case, copy the test into
a standalone module and compile it directly (see the
[`testing` skill](../../../../.agents/skills/testing/SKILL.md)).

## 5.4 `ui_cli` and MCP

Build once, then use exactly one selector:

```bash
scripts/ui-cli.sh build
scripts/ui-cli.sh run /tmp/ui_settings_llvm
scripts/ui-cli.sh --pid <pid> hello
scripts/ui-cli.sh --pid <pid> info
scripts/ui-cli.sh --pid <pid> wait idle --timeout-ms 2000
```

Selectors: `--pid`, `--discovery <file>`, or `--port <n> --token <hex>`. Discovery
is asynchronous; wait for `hello` before other methods (the `run` command does
this). Exit codes: `0` success · `2` usage · `3` not found · `4` app/protocol or
typed `Unsupported` · `5` timeout · `6` audit gate failure.

MCP:

```bash
scripts/ui-cli.sh mcp
python3 scripts/ui-mcp.py --help
python3 scripts/ui-mcp.py --cli lang/tests/ui/build/cli/ui_cli
```

MCP stdout is protocol only (logs go to stderr). `ui_capabilities` advertises the
implemented surface. `ui_state`, `ui_window`, `ui_relay`, `ui_gpu`, `ui_fonts`,
and `ui_catalog` return typed `Unsupported` on the native server; do not treat
that as a tool bug.

## 5.5 Screenshot, capture, replay, diff

```bash
scripts/ui-cli.sh --pid <pid> shot --out /tmp/ui.png --scale 2
scripts/ui-cli.sh --pid <pid> capture start --path /tmp/cap --fps 30 --max-frames 120
scripts/ui-cli.sh --pid <pid> capture stop
scripts/ui-cli.sh --pid <pid> replay /tmp/cap
scripts/ui-cli.sh --pid <pid> diff /tmp/a.png /tmp/b.png --max-diff-pixels 0
```

- The server returns real PNG bytes, `width`, `height`, `frame`, and an FNV-1a
  `hash`; verify the decoded PNG/hash instead of trusting a path.
- Capture writes a bounded manifest + PNGs under a canonicalized root (no
  symlinks); historical `capture.start` with `at_time` is typed `Unsupported`.
- Replay is deterministic for the supported action/press subset; pointer/key/
  text replay is not claimed complete.
- Overlays are opt-in and restore the same hash when disabled. Region/scale are
  bounded. Inline screenshots are capped (16 MiB Base64).

Standalone headless fixture:

```bash
scripts/ui-shot.sh --headless --theme dark --scale 2 --out /tmp/fixture.png
```

It refuses to overwrite an existing file. Use a fresh path.

## 5.6 Native hosts (GTK3/AT-SPI, Win32) and IME

Automated AT-SPI (Linux/GTK3 only):

```bash
scripts/ui-a11y.sh --tcc
scripts/ui-a11y.sh --llvm --no-build
python3 scripts/ui_a11y_examples.py --backend tcc --dump-tree
```

The script runs the four-app AT-SPI smoke, the P3.8 fixture, and the headless
semantics/audit suite. It explicitly prints the manual items and does **not** turn
them into passes:

- full keyboard-only traversal (requires a native key injector),
- Orca screen-reader walkthrough,
- runtime 200% reflow.

Known limits: the mirror is a zero-opacity pass-through GTK overlay, 512-node
cap per window, read-only entry mirrors, and ATK focus round-trips into `UiCtx`
(P6.6b). Windows has an MSAA `IAccessible` bridge verified by an external
cross-process PowerShell probe (primary window); native UIA provider is not
implemented, and macOS a11y is not implemented.

IME: the GTK multicontext path is tested; Windows has synthetic Imm32
composition/commit/cancel and `WM_IME_*` routing tests. A live system
ibus/fcitx daemon and live physical Windows IME candidate UI are not automated.
Deterministic preedit/commit/cancel and composition screenshots are headless. Do
not claim live system IME support from the headless composition test.

## 5.7 Common failures and exact responses

| Failure | Cause | Response |
|---|---|---|
| `ui-test: no test matches filter '...'` | Typo/unsupported filter | Use a filter from `scripts/ui-test.sh --help` |
| `ui-test: --sanitize is LLVM-only` | TCC has no instrumentation | Use `--llvm --sanitize=...` or `--tcc --emit-c --cc-sanitize` |
| `BLOCKED: LLVM sanitizer runtime is not installed` | Missing `out/host/lib/clang` runtime | Use `--tcc --emit-c --cc-sanitize` or install the runtime |
| `ui_cli` exit 3 | Discovery/node not found | Check `--pid`/`--discovery`; retry `hello` after launch |
| `ui_cli` exit 4 `Unsupported` | Native server has no such RPC | Use the implemented subset; see PROTOCOL §2 |
| `ui_cli` exit 5 | Timeout | Use `wait idle --timeout-ms`; check the app is alive |
| `ui_cli audit` exit 6 | Real audit errors | Read findings; fix or justify warnings explicitly |
| Media covers missing | Wrong asset root | `CHEMICAL_UI_ASSETS_DEV=1` from repo root or set `CHEMICAL_UI_ASSETS` |
| Budget miss on a full frame | Headless full-tree rebuild | Report it; only the named event/paint path is claimed |
| 200% screenshot looks like 2× raster | Headless text-scale gap | Do not claim runtime reflow; see P7.4 gap |
| GTK ASAN leak failure | GTK/Pango/fontconfig allocations | Use headless ASAN for leak claims; record GTK as blocked |
| Catalog/API check fails after a component change | Generated docs/index stale | Regenerate via `scripts/ui-catalog.sh`, `scripts/ui-api-index.sh` |
| Duplicate-key semantics errors | Unstable/repeated root keys | Use `key_of(name, id)` for sibling component roots |

## 5.8 Reporting a bug without faking evidence

Collect, at minimum:

1. Exact command(s) and working directory.
2. Backend (`tcc`/`llvm`), host (`--ui-headless`/GTK3/Win32), commit if available.
3. The JSON-RPC method/`ui_cli` exit code and `ui_code` for protocol failures.
4. A real screenshot/hash or capture directory; do not hand-edit PNGs.
5. `ui-test` log and the narrow filter that reproduces it.
6. Whether the behavior is a known documented limit (link it) or new.

Put packet evidence under [`../evidence/`](../evidence/) using the existing
packet layout and update [`../STATUS.md`](../STATUS.md) only with real results.

## Test windows

Repository tests create real GTK/WebKit windows (layout, input, JS, present
and screenshots all run), but `scripts/ui-test.sh` and `scripts/test.sh` set
`CHEMICAL_UI_TEST_HIDDEN=1` by default. The window is mapped at zero opacity,
undecorated, and skipped from taskbars/pagers so hundreds of tests do not flash
windows on the desktop. Set `CHEMICAL_UI_TEST_HEADED=1` (or use
`--ut-headed` for universal tests) only when debugging a test interactively.
The production app path never sets this variable.

# Chemical UI — agent guide

**Use this skill before writing or reviewing Chemical UI code.** It routes you
to the right library, shows the component/API rules, and gives the exact debug,
test, and audit commands. The component catalog is generated from
`lang/docs/ui/catalog.json`; this file is the hand-written guide.

Canonical docs:
[`README`](../../../lang/docs/ui/README.md) ·
[`API`](../../../lang/docs/ui/API.md) ·
[`CATALOG`](../../../lang/docs/ui/CATALOG.md) ·
[`DESIGN`](../../../lang/docs/ui/DESIGN.md) ·
[`GUIDELINES`](../../../lang/docs/ui/GUIDELINES.md) ·
[`HOST`](../../../lang/docs/ui/HOST.md) ·
[`PROTOCOL`](../../../lang/docs/ui/PROTOCOL.md) ·
[`AGENT-TOOLS`](../../../lang/docs/ui/AGENT-TOOLS.md) ·
[`BENCHMARKS`](../../../lang/docs/ui/BENCHMARKS.md) ·
[`CLI`](../../../lang/docs/ui/CLI.md) ·
[`CONTRIBUTING`](../../../lang/docs/ui/CONTRIBUTING.md) ·
[`WINDOWS_HANDOFF`](../../../lang/docs/ui/WINDOWS_HANDOFF.md) ·
[`STATUS`](../../../lang/docs/ui/STATUS.md).
Per-component pages: [`lang/docs/ui/components/`](../../../lang/docs/ui/components/README.md).
Charts/patterns: [`CHARTS-PATTERNS`](../../../lang/docs/ui/CHARTS-PATTERNS.md).
Machine catalog: [`lang/docs/ui/llms.txt`](../../../lang/docs/ui/llms.txt),
[`catalog.json`](../../../lang/docs/ui/catalog.json).

---

## 1. Task routing

| Task | Read / do |
|---|---|
| Build a screen from kit components | §2, §3; `ui_kit` `components()` catalog; examples in `lang/examples/ui_*` |
| Add or change a component | `CONTRIBUTING.md`, `CATALOG.md`, `API.md` §11; update catalog metadata + tests |
| Style / layout / responsive | §3, `DESIGN.md`, `GUIDELINES.md`, `tokens.json` |
| Semantics, focus, keyboard, a11y | §4, `A11Y-CHECKLIST.md`, `semantics_audit` |
| Linux GTK3 / Windows Win32 window, input, IME | `HOST.md` §3, `lang/libs/ui_native`; Windows build/test/gaps in `WINDOWS_HANDOFF.md` |
| Debug an app live | §6, `PROTOCOL.md`, `scripts/ui-cli.sh` (Windows: `scripts/ui-cli-windows.ps1`) |
| Write a test | §7, `.agents/skills/testing`, `lang/libs/ui_test` |
| Check agent-built screens | §8, `scripts/ui-eval.sh` |
| Performance / budgets | `BENCHMARKS.md`; do not regress p95 or allocations |

Dependency direction is one-way: `ui` → never imports a host/widget/debug
server; `ui_kit` → never imports a host; hosts contain no widget logic.

---

## 2. Component rules

Use `ui_kit` components. They are pure `ViewBuilder` functions that take
`(builder, key, Props)` and return a `NodeId`; metadata is exported by
`components()`.

```chemical
using ui;
using ui_kit;

var node = button(b, key("save"),
    ButtonProps.make("Save", CommandId.make(1u32), ButtonVariant.Primary))
b.child(parent, node)
```

Rules:

1. **Stable keys.** Every node needs a stable `Key` (`key("name")`,
   `key_of("row", i)`). Never use pointer identity or a fresh random key per
   frame. Keyed lists must be keyed by stable identity, not array index alone
   when items reorder.
2. **Props, not field pokes.** Construct with `Props.make(...)`; do not mutate
   component internals. Props are catalog-owned.
3. **Commands, not callbacks in `view`.** Interactive components take a
   `CommandId`; dispatch/commit in `update`, never in `view`.
4. **Controlled state.** `value`, `checked`, `selected`, `open`, `scroll
   offset`, etc. live in the app model and are passed back each frame.
5. **Tokens only.** No raw hex colours, pixel spacing, font sizes, radii, or
   durations in app chrome. Use `ColorToken`, `Space`, `Radius`, `TextRole`,
   `Elevation`, `Duration`.
6. **Semantic intent.** Prefer real components over div/row lookalikes. Use
   `Text`/`Heading`, `Button`, `TextField`, `Table`, `Dialog` etc. so the
   semantic tree, audit, and debug protocol work.
7. **Accessible name.** Components that require `name` must get a label / alt /
   aria-like name. Icon-only actions use `IconButton` with `label`.
8. **Free-form children** only where the catalog says `children: true` or the
   props expose an input slot. Otherwise compose with container components.

Full prop tables, defaults, examples, semantics, and do/don't for all 73
components are in [`lang/docs/ui/components/`](../../../lang/docs/ui/components/README.md)
and `llms.txt`.

### Key component quick reference

| Need | Use | Notes |
|---|---|---|
| Action | `button` / `icon_button` | variant + size; `loading`/`disabled` from model |
| Text entry | `text_input`, `text_area`, `search_field`, `password_field`, `number_field` | controlled; wrap in `form_field` for label/help/error |
| Form | `form`, `form_section`, `form_field`, `form_actions`, `form_error_summary` | submit/cancel are commands; `invalid` from validation |
| Toggle/select | `checkbox`, `switch`, `radio_group`, `segmented_control`, `toggle_group`, `slider` | one command per option / `command_base` |
| Overlay | `menu`, `popover`, `tooltip`, `command_palette` | anchored to a real `NodeId`; close command |
| Modal | `dialog`, `alert_dialog`, `confirm_dialog`, `sheet` | app owns open state; component owns focus trap |
| Toast | `toast_host` + `toast` | bounded stack, live rows, data-only auto-dismiss |
| Long list | `virtual_list_view` | implement `ItemSource`; visible + overscan only |
| Table | `table_view` | implement `TableSource`; sticky header, sort/filter hooks |
| Tree | `tree_view` | implement `TreeSource`; flattened rows |
| Date/time | `calendar`, `date_picker`, `date_range_picker`, `time_picker` | UTC civil dates / fixed offset; no tzdb/DST |
| Colour | `color_picker` | token swatches first, validated custom field |
| Feedback | `alert`, `callout`, `progress_bar`, `spinner`, `empty_state`, `error_state`, `stat`, `kbd`, `status_dot` | semantic tone/variant/live regions |
| Layout/nav | `grid`, `wrap`, `split_pane`, `sidebar`, `shell`, `tabs`, `navbar`, `breadcrumb`, `pagination`, `toolbar`, `status_bar` | token gaps; responsive breakpoints |
| Charts | `ui_charts` (`Chart` + `chart_view`) | v1 Canvas + a11y table fallback; see `CHARTS-PATTERNS.md` |

---

## 3. Layout, style, and tokens

- `Style.new()` is the only styling surface. Use `.width()/.height()`,
  `.padding()`, `.gap()`, `.background()`, `.foreground()`, `.radius()`,
  `.border()`, `.shadow()`, `.text()`, `.wrap()`, `.text_align()`.
- Sizing: `Dim.Fill()`, `Dim.Fr(n)`, `Dim.Px(n as a token-derived value)`,
  `Dim.Percent(x)`, `Dim.Auto()`. Let layout compute; avoid magic widths.
- Spacing: `Space.XXS..XXXL`. Density (comfortable/compact) and text scale are
  runtime theme features; do not bake in `px * 1.25` hacks.
- Typography: `TextRole` (`Display`, `H1`–`H4`, `Body`, `BodyStrong`, `Label`,
  `Caption`, `Code`). Headings are semantic nodes, not just big text.
- Colour: `ColorToken` only. Contrast is audited; check dark/high-contrast.
- Themes: Light/Dark/HighContrast, comfortable/compact, 1x/2x, 100–200% text.
  Test at least light + dark + compact; high-contrast and 200% where the
  component is text-heavy.
- Responsive: use the shell/nav components and 640/1024/1440 breakpoints. Do
  not branch on width in app `view` unless the component has no responsive
  behavior.
- Motion: `Skeleton`/`Spinner`/animations must stop or simplify under reduced
  motion. Respect `frame.reduced_motion`.

Do: compose with token gaps and `Dim.Fill()` children.
Don't: absolute-position chrome, hard-code 44px targets, or duplicate spacing
constants.

---

## 4. Semantics and accessibility

Every visual node should publish a semantic counterpart. Components do this;
custom nodes use `b.semantics(node, sem)` and `b.test_id(node, "id")`.

- Roles: `Button`, `TextField`, `MultilineTextField`, `Checkbox`, `Switch`,
  `Radio`, `Slider`, `Table`, `Tree`, `List`, `Dialog`, `AlertDialog`,
  `Menu`, `Navigation`, `Status`, `Heading`, `Image`, etc.
- States: disabled, checked, selected, expanded, busy, invalid, readonly,
  required, focusable, live.
- Relations: `labelled_by`, `described_by` are emitted by form components.
- Keyboard: every interactive node must be Tab-reachable and Space/Enter
  activatable; overlays trap/restore focus and close on Escape.
- Audit rules include missing name (`UI-A11Y-001`), target size
  (`UI-A11Y-005`), contrast (`UI-A11Y-007`), heading order (`UI-A11Y-010`),
  and overflow (`UI-A11Y-013`). `audit.run` / `h.audit()` runs the same rules
  on the real semantic tree; `ui_lint` catches source-level issues.
- 44px is the preferred target; 24px is the enforced minimum. Justify target
  warnings when a compact control is intentional.

Do: test the keyboard path and give stable `test_id`s for debug/tests.
Don't: rely on colour alone or hand-roll a focus trap.

---

## 5. Hosts (real vs. not)

| Target | State |
|---|---|
| Headless | Real; first-class CI target (`Options.headless`, `ui_test`) |
| Linux GTK3 (X11/Wayland via GTK) | Real native window, input, menus/dialogs/notifications, AT-SPI mirror |
| Windows Win32 | Real native Win32 host (`ui_native/src/win32.ch`, selected by `if(def.windows)` in `ui_host`): window/DIB/GDI present, input/Unicode text, multi-window, Imm32 IME, native popup menus + file/message dialogs, `Shell_NotifyIconW` tray-balloon notifications, Unicode `CF_UNICODETEXT` clipboard, damage-rect partial present + `DwmFlush` pacing, DirectWrite shaper/font discovery, MSAA `IAccessible` a11y, Vulkan Win32 WSI, TCP debug server/inspector. Gaps: native UIA provider not implemented, `clipboard_images`/`drop_files` false, no touch, live physical IME/OS file dialog manual, TCC-native app linking/`vkCreateInstance` broken (use LLVM `Compiler.exe` for Windows UI binaries). See `WINDOWS_HANDOFF.md`. |
| macOS Cocoa | Typed `PlatformNotSupported` stubs; no host |
| WASM/browser | `ui_web` scaffold; not a shipped host |
| GPU | Vulkan primitives, single-pass scene compositor and DisplayList conversion exist, but no full renderer wired to `select()`/presenter (`renderer_implemented=false`); CPU is the reference |

Use `ui_host` to launch; `ui_native` provides the Linux GTK3 host and the Windows
Win32 host (`run_gtk_selected` / `run_win32_selected`). Headless apps take the
same `Application` path (`on_start`/`view`/`update`/`paint`/`on_close`). The
debug server runs on the native hosts (GTK3 and Win32; headless does not start
it). Build Windows UI binaries with the LLVM `Compiler.exe` (`scripts/build.ps1`,
`scripts/ui-test.ps1 -Compiler llvm`).

---

## 6. Debug CLI and protocol

Start the server with `Options.debug_port` (or `--ui-debug-port=N`). Discovery
is `$XDG_RUNTIME_DIR/chemical-ui-<pid>.json` (fallback `/tmp`), mode `0600`,
on Windows `%LOCALAPPDATA%\chemical-ui-<pid>.json` (fallback `%TEMP%`),
removed on clean exit. Every request carries the 128-bit token. On Windows use
the PowerShell wrappers: `scripts/ui-cli-windows.ps1`, `scripts/ui-mcp-windows.ps1`,
`scripts/ui-probe-windows.ps1`.

```bash
scripts/ui-cli.sh build
scripts/ui-cli.sh run path/to/app --audit-fixture
scripts/ui-cli.sh --pid 1234 hello
scripts/ui-cli.sh --pid 1234 tree --json
scripts/ui-cli.sh --pid 1234 find --role button --name Save
scripts/ui-cli.sh --pid 1234 inspect test_id=save
scripts/ui-cli.sh --pid 1234 click test_id=save
scripts/ui-cli.sh --pid 1234 type test_id=name "Ada"
scripts/ui-cli.sh --pid 1234 shot --out /tmp/ui.png
scripts/ui-cli.sh --pid 1234 audit --json
scripts/ui-cli.sh --pid 1234 perf --window 120
scripts/ui-cli.sh --pid 1234 capture start --path /tmp/cap
scripts/ui-cli.sh --pid 1234 capture stop
scripts/ui-cli.sh --pid 1234 log --limit 20
scripts/ui-cli.sh --pid 1234 wait idle --timeout-ms 2000
scripts/ui-cli.sh --pid 1234 shutdown
```

Output is one JSON object per line (`{"ok":true,"command":...,"result":...}` or
`{"ok":false,...,"exit_code":N}`); `--human` prints a summary. Exit codes:
`0` success · `2` usage · `3` not found · `4` app/protocol/error or unsupported
· `5` timeout · `6` gate failure (`audit` with errors). The wrapper also exits
`1` on a build failure.

Implemented server surface: `hello`, `app.info`, `tree.snapshot`,
`tree.find`, `node.inspect`, `action.invoke` (press), `input.click/double_click/
move/press/release/drag/scroll/key/text/ime`, `input.status`, `frame.step`,
`wait.idle`, `clock.*`, `animation.*`, `screenshot`, `capture.start/stop/replay`,
`audit.run`, `perf.stats`, `log.tail`, `events.subscribe/unsubscribe`,
`inspector.set/get`, `state.snapshot/restore`, `theme.set`/`density.set`/
`scale.set`, `window.list/focus/close`, `shutdown`. MCP (`scripts/ui-mcp.py`),
PNG `diff` (`scripts/ui-diff.py`), and state snapshot/restore are implemented.
The native host is one TCP client at a time; Win32 uses its own DIB buffers and
the same protocol. Typed `Unsupported`: WebSocket/WASM relay, live GPU/font/
catalog RPCs, `window.open` (app-owned content), primary `window.close`, and
non-press `action.invoke` verbs.

Screenshots are PNG + Base64 + FNV-1a hash; capture writes a confined
frame/input manifest. Verify the PNG and hash instead of trusting a path.

---

## 7. Test harness (`ui_test`)

```chemical
using ui_test;

var h_r = make_harness(&mut app, options())   // generic; make_harness, not UiHarness.new
var Ok(h) = h_r else return
var _ = h.settle()
var _ = h.frame()

var Some(node) = h.find_test_id("save") else return
var _ = h.click(node)
var _ = h.type_text("Ada")
var _ = h.key(KeyCode.Tab, Modifiers { shift:false, ctrl:false, alt:false, meta:false, caps:false })
var _ = h.command(node_key)                    // emit the command bound to a real node key
var _ = h.assert_semantics(&ComponentSpec.make().with_role(Role.Button).with_name("Save"))
var _ = h.assert_no_overflow()
var report = h.audit()                         // report.errors / warnings / findings
var shot = h.screenshot("out.png")             // writes a real PNG, returns hash
```

The harness drives the production view → reconcile → layout → display →
semantics pipeline and routes input through the real `UiEvent` path. It offers
scoped/stale queries (`find_*`, `within`, `by_key`), bounded `settle`,
`wait_for`, input (`click`, `double_click`, `hover`, `press`, `release`, `drag`,
`touch`, `scroll`, `key`, `tab`, `command`, `type_text`, `ime_*`), `assert_semantics`,
`assert_no_overflow`, `screenshot`, `assert_golden`, `audit`.

Run the suites:

```bash
scripts/ui-test.sh --tcc --filter uitest
scripts/ui-test.sh --tcc --filter kit
scripts/ui-test.sh --llvm --filter forms
scripts/ui-test.sh --tcc --filter lint
scripts/ui-lint.sh
scripts/ui-api-index.sh --check
scripts/ui-catalog.sh --check
scripts/ui-verify.sh --packet P5.8
```

On Windows (use the LLVM `Compiler.exe` for UI binaries):

```powershell
scripts/ui-test.ps1 -Compiler llvm -Filter uitest
scripts/ui-ci-windows.ps1 -Compiler llvm
scripts/ui-probe-windows.ps1 -Compiler cmake-build-debug\Compiler.exe -WithTempDiscovery -WithRawProbe
```

GTK/Linux-only filters (`gtk`, `a11y`, `a11y_text`, `system_ime`, `native`,
`multiwindow`, `chat_native`, `media_native`, `*`) and unported bash probe
filters report `BLOCKED` (exit 3) on Windows; use the PowerShell wrappers and
`lang/tests/ui_windows_debug/probe.py` instead.

`--filter` groups include `scaffold core design geometry error arena keys view
reconcile style theme layout layout_v2 display raster headless input inputs
pickers forms overlays dialogs navigation table virtual tree feedback patterns
charts settings dashboard chat media semantics audit uitest eval errors gtk native
fonts icons images effects animation gpu host a11y debug cli lint contract`.
Exit codes: `0` pass, `1` test/build failure, `2` usage, `3` blocked (no
display/sanitizer runtime).

---

## 8. Agent eval harness

`scripts/ui-eval.sh` runs two real suites:

- **scenes** — the 12 single-screen prompts in `lang/tests/ui_eval` through
  `ui_test` (`lang/tests/ui/src/eval.ch`), with `lang/tests/ui_eval/results/`.
- **apps** — the 12 multi-screen scenarios in `lang/tests/ui_eval_apps` over the
  four production example apps (`settings`, `dashboard`, `chat`, `media`), with
  real navigation/input and `lang/tests/ui_eval_apps/results/`.

```bash
scripts/ui-eval.sh              # both suites (TCC)
scripts/ui-eval.sh --scenes     # 12 single-screen scenes only
scripts/ui-eval.sh --apps       # 12 multi-screen app scenarios only
scripts/ui-eval.sh --no-build   # reuse the last binaries
```

A prompt fails if the module does not compile, the scene does not settle, a
required semantic node is missing, audit reports errors, or no screenshot is
written. A pass is real evidence from that run; do not hand-edit scores.

---

## 9. Common failure modes

| Symptom | Cause / fix |
|---|---|
| `if` needs an `else` | Chemical requires `else` on every `if`; add it or use a `switch` |
| `struct has a constructor` on `T{}` | Struct has `@make` but not `@direct_init`; use `T.make(...)` |
| `vector<T>{}` fails standalone | Use `vector<T>()`; aggregate init only inside `@direct_init` context |
| double-free / corrupt string | `vector<T>.get(i)` copies; use `.get_ptr(i)` for destructor-bearing types |
| float arg rejects `0.5` | `0.5` is `double`; use `0.5f` |
| uninitialized variable error | Declare `var x : T`; wrap the *access* in `unsafe(...)`, never add `unsafe` to the declaration |
| `&raw mut ptr` corrupts memory | If `ptr` is already `*mut T`, pass `ptr` to `memcpy`, not `&raw mut ptr` |
| unused receiver variable in method chain | C codegen bug class; keep the receiver only when the method has `&self` |
| text clipped / Fill text wraps oddly | Give wrapped `Dim.Fill()` text an explicit width or bounded container |
| duplicate-key finding | Keys must be stable and unique within a keyed list/block |
| theme mismatch | Set `Options.theme`/`ThemeMode`; do not hard-code colours |
| audit overflow | A visible node escapes its clip/viewport; scroll descendants are excluded |
| CLI `Unsupported` (exit 4) | That verb is not implemented (WebSocket/WASM relay, live GPU/font/catalog RPCs, `window.open`, primary `window.close`, non-press actions) |

---

## 10. Do / don't

**Do**

- Start from an existing example (`lang/examples/ui_settings`, `ui_dashboard`,
  `ui_chat`, `ui_media`) and the four app READMEs.
- Keep `view` pure: read model state, create nodes, return the root.
- Use one primary action per surface and a clear empty/loading/error state.
- Add `test_id` to nodes the agent or tests must find.
- Run `ui-test --filter kit`, `ui-lint`, `ui-api-index --check`,
  `ui-catalog --check`, and the eval harness before claiming done.
- Record real command output, not invented scores.

**Don't**

- Don't invent props or copy stale P0/P1 APIs; read `catalog.json`/`llms.txt`.
- Don't mutate the model, start work, or dispatch commands in `view`.
- Don't hand-roll form label/error relations, focus traps, or virtual scrolling.
- Don't use raw colours/px in chrome, or colour alone for status.
- Don't assume macOS/WASM hosts, tzdb/DST, multi/range table selection,
  trailing pinned columns, or WebSocket/MCP relay transports exist. The Windows
  Win32 host exists, but do not claim UIA (MSAA only), touch, clipboard images,
  drop files, live physical IME automation, or TCC-native Windows binaries.
  MCP, PNG diff, state snapshot/restore and window list/focus/close do exist.
- Don't commit generated evidence by hand or claim a suite passed without the
  log.

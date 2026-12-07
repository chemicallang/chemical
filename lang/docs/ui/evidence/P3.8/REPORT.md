# P3.8 — Native Linux accessibility (real AT-SPI tree → GTK widget mirror)

**Packet:** P3.8 · **State:** done · **Date:** 2026-12-07
**Branch:** `main` · **Uncommitted** (parent review)
**Scope:** Linux GTK3 host only. No Windows/macOS accessibility.

## Files changed

| File | Change |
|---|---|
| `lang/libs/ui/src/semantics.ch` | New `semantics_build_into` so a host can retain a `SemanticsTree` without a struct copy; `semantics_build` now delegates to it. |
| `lang/libs/ui_native/src/gtk.ch` | `GtkOverlay` + zero-opacity pass-through `GtkFixed`; `GtkA11y`/`GtkA11yWidget`; role→widget/ATK-role mirror; stable signature; 512-node cap; `gtk_host_activate_semantic`; `gtk_a11y_clear`; `HostCaps.a11y` is state-derived. |
| `lang/libs/ui_native/chemical.mod` | Links `libatk-1.0.so.0` on Linux. |
| `scripts/ui_a11y_probe.py` | Real PyGObject/AT-SPI probe: finds the frame by PID, walks the tree, asserts heading/text/entry/button, invokes the button `click` action, waits for `A11Y_ACTIVATED`, optional `--dump-tree`. |
| `scripts/ui-test.sh` | `--filter a11y`: builds `lang/tests/ui/a11y_app` with `TCCCompiler` and runs the probe; exit 3 with `a11y BLOCKED` on a host without display/AT-SPI. |
| `lang/tests/ui/a11y_app/` | Standalone `ui_a11y_app`: heading, text, "Accessible Save" button (command), "Name" text field seeded with "Ada Lovelace"; the command prints `A11Y_ACTIVATED` then quits. |
| `lang/docs/ui/HOST.md`, `API.md`, `STATUS.md/json`, `packets/P3.8.json` | Documented proven behavior/limits and packet state. |

## What is real

- The host builds the semantic tree with `semantics_build_into` after layout and
  stores it in `GtkHost`. A `GtkOverlay` wraps the existing drawing area; the
  overlay child is a `GtkFixed` with `gtk_overlay_set_overlay_pass_through(TRUE)`
  and `gtk_widget_set_opacity(0.0)`.
- The mirror creates **real GTK widgets** (`GtkButton`, `GtkCheckButton`,
  `GtkEntry`, `GtkLabel`) at logical semantic bounds with a size request. They
  are mapped GTK widgets, so AT-SPI exposes them even though they are invisible
  and pointer-transparent.
- Widget rebuilds happen only when the semantic signature changes (roles, stable
  keys, bounds, accessible text, disabled/checked/selected, clipping, heading
  level). Frame-local `NodeId` generations are ignored because the view arena
  reissues them; stable `Key.id/tag` is used instead. The 2× Wayland run settles
  after the first allocation and does not rebuild per frame.
- ATK roles: native widget role where possible, explicit
  `atk_object_set_role` where it differs (link 86, menu item 34, list item 31,
  page tab 36, radio 43, entry 77, heading 81, text 60, progress 41, separator
  49, panel 38, frame 22, label 28, image 27).
- The `clicked` signal of a mirrored button calls
  `gtk_host_activate_semantic(host, node)`. It injects press/release at the node
  center into the existing host event queue; the normal hit-test/focus/command
  dispatch runs. No callback is invoked directly and no command is fabricated.
- `HostCaps.a11y` is true only when the mirror has at least one live widget; it
  is false when the overlay cannot be created or nothing is mirrored.
- `gtk_a11y_clear` destroys mirror children and the fixed overlay while the
  window still exists, before GTK's normal destroy path.

## Real AT-SPI probe (mandatory)

`scripts/ui-test.sh --tcc --filter a11y` → **PASS** on this machine:

```
a11y PASS frame='Chemical UI P1.14' button='Accessible Save' role='button' entry='Name' value='Ada Lovelace' activated=1
  A11Y_MIRROR mirrored=7 total=7 clipped=0 roles=0 cap=512 truncated=0 overflow=0 active=1
ui-test: PASS (tcc, filter=a11y)
```

The probe is not a mock. It talks to the live AT-SPI bus, matches the GTK app by
PID, walks the real accessibility tree, and invokes `do_action` on the button.
The application's normal command callback wrote `A11Y_ACTIVATED` to stdout and
quit.

Observed tree under the main frame (`a11y-tree.log`):

```
ATSPI frame 'Chemical UI P1.14'
ATSPI   ...
ATSPI   panel ''
ATSPI     drawing area ''
ATSPI     panel ''
ATSPI       heading 'Accessibility'
ATSPI       text 'Native GTK accessibility mirror'
ATSPI       button 'Accessible Save' actions=['click']
ATSPI       text 'Accessible Save'
ATSPI       text 'Name'
ATSPI       entry 'Name' actions=['activate']
ATSPI       text 'Ada Lovelace'
```

This proves the heading/text/entry roles and value, the button role, the AT-SPI
`Action` interface with `click`, and that invoking it reached the real app
command.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter a11y` | PASS (real AT-SPI) | `ui-test-a11y.log`, `a11y-tree.log` |
| `scripts/ui_a11y_probe.py --exe ... --dump-tree` | PASS | `a11y-tree.log` |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS | `gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS | `gtk-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter native` | PASS | `native-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter native` | PASS | `native-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter headless` | PASS | `headless-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter headless` | PASS | `headless-llvm.log` |
| `scripts/ui-test.sh --llvm --filter headless --sanitize=address,undefined` | PASS | `headless-asan.log` |
| `scripts/ui-test.sh --tcc --no-build --filter '*'` | PASS | `full-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter '*'` | PASS | `full-llvm.log` |
| `scripts/ui-lint.sh` | PASS, 0 findings | `ui-lint.log` |
| `scripts/ui-api-index.sh --check` | PASS, 485 declarations | `api-index.log` |
| `scripts/ui-catalog.sh --check` | OK | `catalog-check.log` |
| `scripts/ui-test.sh --tcc --no-build --filter a11y` with no DISPLAY | BLOCKED (exit 3, no success claim) | `blocked.log` |
| `scripts/ui-verify.sh --packet P3.8` | PASS | `verify.log` |

`a11y BLOCKED` is a non-zero (exit 3) result; the probe never claims success
without a live display, DBus session bus and AT-SPI. This machine has GTK
3.24.52, `gail:atk-bridge`, the AT-SPI bus launcher/registry, and PyGObject
`Atspi`; environment details are in `environment.txt`.

## Honest limitations

- **Editable text is a read-only mirror.** `GtkEntry` is created with
  `gtk_editable_set_editable(FALSE)`, `can_focus = FALSE` and an empty event
  mask; AT-SPI text edits are not written back to the UI model.
  The probe asserts role and current value only, not edit round-trip.
- **512-node cap.** Additional mirrorable nodes set `truncated` and an overflow
  counter. The real probe exercises 7 nodes; the cap itself is not stress-tested
  in this packet.
- **Offscreen mirror.** The widgets are zero-opacity and pass-through; they do
  not render pixels. This is a semantic/action mirror, not a second visual tree.
- **Screen-reader depth.** The full tree was walked for the test app; deep
  navigation across large virtualized apps is not stress-tested.
- **Focus is not mirrored back** from ATK into `UiCtx`; the click action goes
  through the normal host path, but ATK-only focus changes are not routed.
- **Linux/GTK3 only.** No Windows (UIA/MSAA) or macOS (AX) accessibility.
- **Leak measurement:** rebuilds destroy the previous widgets and clear the
  vector, and shutdown clears the mirror before GTK destruction. GTK-only ASAN
  leak detection remains blocked by upstream GTK/Pango/fontconfig
  process-global allocations (same blocker as P3.9), so no leak-growth claim is
  made from ASAN.
- The injected coordinate is compensated for the host's existing
  physical/logical event mapping; on the tested 2× Wayland session it hits the
  semantic node and dispatches the command. This compensation is not a claim
  that the whole host input mapping is scale-clean for arbitrary non-origin
  targets.

## Self-review

- No existing tests were deleted, weakened, or skipped; `a11y` is additive.
- The probe uses the real AT-SPI bus and the real app command path. It would fail
  if the button were a mock or if the command were fabricated.
- `HostCaps.a11y` was not hardcoded true: it is `hp.a11y.active`, set only after
  a mirror with at least one widget is built.
- The mirror reuses the existing hit-test/focus/command dispatch; the AT-SPI
  action only supplies the click.
- Rebuild churn is bounded by the semantic signature; the stable-key change
  removed per-frame rebuilds caused by frame-local `NodeId` generations.

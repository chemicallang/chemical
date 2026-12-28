# Chemical UI — accessibility checklist (P6.6)

Automated coverage is real AT-SPI: the four example apps expose semantic
frames, buttons, entries, tabs/list items and labels, and one safe idempotent
action is invoked per app while the tree stays alive. The P3.8 fixture also
checks names/roles and reports whether ATK focus state is exposed.

```bash
./scripts/ui-a11y.sh --tcc
./scripts/ui-a11y.sh --llvm --no-build
python3 scripts/ui_a11y_examples.py --backend tcc --dump-tree
```

## Automated (this repository)

| Area | Check | Status |
|---|---|---|
| AT-SPI tree | Settings, Dashboard, Chat, Media each expose a non-empty frame and interactive roles | automated |
| Names/roles | Interactive nodes have non-empty accessible names; no empty duplicate frame | automated |
| Actions | Safe action (navigation/refresh/channel/play) leaves a live tree | automated |
| Fixture | `a11y_app` heading/text/entry/button roles + `A11Y_ACTIVATED` from the normal command path | automated |
| Semantics/audit | Headless semantics tree and audit suite | automated |
| Contrast/target size | Existing audit rules/fixtures | automated in audit suite |
| Reduced motion | Existing animation/reduced-motion tests | automated separately |
| 200% text goldens | Existing light/dark/compact/text200 gallery goldens | automated separately |
| Keyboard focus state / traversal | Real Tab/Shift+Tab/Escape/arrow/Enter/Space through every initial focusable control; semantic focus ↔ AT-SPI FOCUSED asserted after every step; offscreen controls reached by real scroll | automated (P6.6b) |
| Orca walkthrough | Real Orca 50.3 `--debug-file` speech for Settings/Dashboard/Chat/Media; exact `SPEECH OUTPUT` lines recorded | automated (P6.6b) |
| Runtime 200% reflow | Live `Ctrl+=` to `text_scale=2.0` at wide/narrow; zero audit errors, zero `UI-A11Y-013`; focus round-trip | automated (P6.6b) |
| ATK focus round-trip | App focus → ATK `STATE_FOCUSED` and AT-SPI `Component.grab_focus` → app focus; survives scale/theme rebuild | automated (P6.6b) |

## Automated P6.6b commands

```bash
scripts/ui-orca-probe.sh --tcc
scripts/ui-orca-probe.sh --llvm --no-build
python3 scripts/ui_keyboard_probe.py --backend tcc
python3 scripts/ui_text200_live.py --backend tcc
```

## Manual (must be performed, not claimed by automation)

1. **Forms and errors** — submit an invalid form, confirm the error summary is
   announced and focus moves to the first invalid field.
2. **Dialogs and live regions** — open/close dialogs, confirm focus trap and
   restore, toasts/status announcements.
3. **High contrast / reduced motion** — verify token contrast, visible focus,
   and that motion is suppressed.
4. **Multi-window (P3.6c)** — primary and extra windows have independent
   per-window content/a11y/IME/damage on GTK3; the Windows external MSAA probe
   is primary-window only.
5. **Screen reader + IME** — compose text with the system IME (ibus/fcitx) and
   confirm preedit/commit/caret/candidate placement. The live GTK multicontext
   path is tested, but system-daemon IME is not; Windows has synthetic Imm32
   composition/commit/cancel + `WM_IME_*` routing tests (`ui_win32`), while a
   live physical IME candidate UI is manual.
6. **Windows/macOS** — Windows has an MSAA `IAccessible` bridge (native UIA
   provider is not implemented); macOS AX is not implemented. Automated a11y
   checks in this file cover Linux GTK3/AT-SPI; Windows evidence is in
   [`WINDOWS_HANDOFF.md`](WINDOWS_HANDOFF.md).

## Known limits

- The P3.8 mirror is a zero-opacity, pass-through GTK widget overlay; it is not
  a second visual tree.
- The mirror caps at 512 nodes per window and is Linux/GTK3-only. Clipped scroll
  content (labels/text/images) is included for screen readers; focusable controls
  are mirrored as focusable ATK objects.
- ATK focus changes now route back into `UiCtx` (P6.6b), including after a
  scale/theme rebuild.
- Entry mirrors are read-only; AT-SPI text editing is not round-tripped.
- Extra P3.6c windows own per-window a11y/IME/damage on GTK3; the Windows
  external MSAA probe is primary-only.
- Windows MSAA `IAccessible` is implemented (no native UIA provider); macOS AX
  is not implemented.
- On this XWayland host Orca must be started as the direct background job of the
  isolated `dbus-run-session` shell; a Python-child Orca can block before
  opening its debug log. `scripts/ui-orca-probe.sh` uses the working shape.

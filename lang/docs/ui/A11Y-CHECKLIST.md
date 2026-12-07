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
| Keyboard focus state | Reports `KEYBOARD-AUTO` when ATK exposes focusable/focused; currently reports manual | partial |

## Manual (must be performed, not claimed by automation)

1. **Orca walkthrough** — launch each app, navigate landmarks/regions, buttons,
   list items, tabs and entries; activate one safe action; confirm focus and
   reading order. Record the Orca version and backend (Wayland/X11).
2. **Keyboard-only traversal** — no pointer: Tab/Shift+Tab through every
   interactive control, Enter/Space activation, arrow-key lists/tabs, Escape
   dialogs, type in each text field, confirm visible focus.
3. **Forms and errors** — submit an invalid form, confirm the error summary is
   announced and focus moves to the first invalid field.
4. **Dialogs and live regions** — open/close dialogs, confirm focus trap and
   restore, toasts/status announcements.
5. **200% runtime text** — change text scale at runtime (not only the golden
   build), confirm reflow, no clipped labels or overlapping controls.
6. **High contrast / reduced motion** — verify token contrast, visible focus,
   and that motion is suppressed.
7. **Multi-window (P3.6a)** — primary window is the a11y/IME surface; extra
   windows currently share content and are not claimed as independently
   accessible.
8. **Screen reader + IME** — compose text with the system IME (ibus/fcitx) and
   confirm preedit/commit/caret/candidate placement. The live GTK multicontext
   path is tested, but system-daemon IME is not.

## Known limits

- The P3.8 mirror is a zero-opacity, pass-through GTK widget overlay; it is not
  a second visual tree.
- The mirror caps at 512 nodes and is Linux/GTK3-only.
- ATK-only focus changes are not routed back into `UiCtx`.
- Entry mirrors are read-only; AT-SPI text editing is not round-tripped.
- Extra P3.6a windows are primary-only for a11y, IME and damage present.
- No Windows UI Automation/MSAA or macOS AX implementation yet.

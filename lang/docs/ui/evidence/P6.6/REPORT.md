# P6.6 — Accessibility automation and manual checklist

> **P6.6b update (2026-12-11):** the manual items in this report are now
> automated on Linux GTK3/AT-SPI — real Orca walkthrough, keyboard-only
> traversal, ATK focus round-trip and live 200% reflow for all four apps on
> TCC+LLVM. See [`../P6.6b/REPORT.md`](../P6.6b/REPORT.md). Windows/macOS
> accessibility remains unimplemented.

**Packet:** P6.6 · **State:** review · **Date:** 2026-12-07
**Branch:** `main` · **Commit:** `22d4e1d18` · tag `ui-P6.6a` · **Scope:** Linux GTK3/AT-SPI. No Windows/macOS accessibility.

## What is automated

`scripts/ui_a11y_examples.py` builds/launches each of the four real example
apps, finds the AT-SPI application root by PID, waits for a stable tree, and
asserts:

- exactly one non-empty top-level frame;
- at least 20 accessible nodes;
- buttons and entries exist, and every interactive role has a non-empty
  accessible name;
- app-specific labels: Settings (Appearance/Profile/Notifications/Security),
  Dashboard (Analytics/Refresh/Export), Chat (Channels/Send), Media (Now
  playing/Play/track);
- one safe, idempotent action per app is invoked through the real AT-SPI
  `Action` interface (Appearance, Refresh, Channel, Play), after which the tree
  must remain alive and named.

`scripts/ui-a11y.sh` also runs the P3.8 real AT-SPI fixture probe and the
headless semantics/audit suite. The manual checklist is
`lang/docs/ui/A11Y-CHECKLIST.md`.

## Real results

TCC and LLVM both pass all four apps:

| App | Nodes | Buttons | Entries | Safe action |
|---|---:|---:|---:|---|
| Settings | 51 | 7 | 5 | Appearance |
| Dashboard | 58 | 10 | 1 | Refresh |
| Chat | 62 | 7 | 2 | Channel |
| Media | 52 | 19 | 1 | Play |

```
a11y-examples PASS app=settings nodes=51 buttons=7 entries=5 frame='Chemical UI P1.14' action=Appearance
a11y-examples PASS app=dashboard nodes=58 buttons=10 entries=1 frame='Chemical UI P1.14' action=Refresh
a11y-examples PASS app=chat nodes=62 buttons=7 entries=2 frame='Chemical UI P1.14' action=Channel
a11y-examples PASS app=media nodes=52 buttons=19 entries=1 frame='Chemical UI P1.14' action=Play
```

The P3.8 fixture still passes the normal command path:

```
a11y PASS ... button='Accessible Save' role='button' entry='Name' value='Ada Lovelace' activated=1
```

Fixture keyboard/state automation reports:

```
KEYBOARD-AUTO PASS names-roles interactive=5 buttons=4 entries=1
KEYBOARD-MANUAL focus-state-not-exposed (ATK focus round-trip not implemented)
KEYBOARD-MANUAL tab-focus-not-automated (no native key injector)
```

## Verification

| Command | Result |
|---|---|
| `scripts/ui-a11y.sh --tcc` | PASS |
| `python3 scripts/ui_a11y_examples.py --backend llvm --keyboard` | PASS |
| `scripts/ui-test.sh --tcc --filter a11y` | PASS |
| `scripts/ui-test.sh --tcc --filter semantics` | PASS |
| existing audit/contrast/target/reduced-motion suites | unchanged/pass |
| `ui-lint`, API index, catalog, packet verify, self-test | PASS |

Logs: `a11y-examples-tcc.log`, `a11y-examples-llvm.log`,
`ui-a11y-tcc.log`.

## Honest limits (why **review**, not done)

- **Full keyboard-only traversal is manual.** No native key injector
  (`xdotool`/`wtype`) is installed; the suite verifies names/roles and reports
  `KEYBOARD-MANUAL` rather than claiming a pass.
- **Orca screen-reader walkthrough is manual** and was not performed in this
  packet; `A11Y-CHECKLIST.md` records the required steps.
- **200% runtime reflow is manual.** The golden suites produce 200% images,
  but the suite does not drive a live scale change and assert reflow.
- **ATK focus state is not exposed** by the P3.8 mirror; focus round-trip into
  `UiCtx` is not implemented.
- Extra P3.6a windows are primary-only for a11y/IME/damage.
- Mirror limits inherit P3.8: 512 nodes, read-only entries, Linux/GTK3 only.
- No Windows UIA/MSAA or macOS AX.

The automated portions are real and green; the packet stays `review` until the
manual and runtime-200% items are completed.

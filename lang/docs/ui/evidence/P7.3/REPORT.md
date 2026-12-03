# P7.3 — real Chat example app

**State:** done (audit 0 errors; target warnings documented) · **Date:** 2026-12-03
**Branch:** `feature/ui-v1` · **Base:** P7.2 `5575a1d5d`
**Scope:** real app, tests, benchmark, screen tour; P7.4 was not started.

## Delivered

- `lang/examples/ui_chat/src/chat.ch` — app model, deterministic 10k message data,
  channel/DM state, commands and `ItemSource`.
- `lang/examples/ui_chat/src/ui.ch` — real chat UI using public `ui_kit` components.
- `lang/compiled/ui_chat/` — TCC/LLVM application entry.
- `lang/compiled/ui_chat_bench/` — LLVM release benchmark app.
- `lang/tests/ui/src/chat.ch` — semantic audit, interactions, virtualization and
  state tests.
- `lang/tests/ui/src/main.ch`, `chemical.mod`, `scripts/ui-test.sh` — chat and
  chat_tour filters wired into the suite.
- `lang/compiled/ui_chat/{README.md,bench.json,screenshots/}` and
  `lang/docs/ui/packets/P7.3.json`.
- No code editor. No color emoji; avatars are text initials.

## Features

- Workspace sidebar with Channels and Direct messages, unread badges and active
  state.
- Conversation header with channel/DM title, member count, search, Commands and
  Threads.
- Channel / Threads tabs.
- 10,000-message virtualized list. `ItemSource` is called only for visible
  rows; messages show author, time, body, initials and a selection state.
- Composer using the public `TextArea`/text-edit model. `Ctrl+Enter` sends,
  clears the field, shows a toast and records a last-sent status. IME text
  commits enter through the same edit state.
- Search filters author/body text and rebuilds the visible order.
- Command palette (`Ctrl+K`) with conversations, refresh/send, thread, reaction
  and demo-state commands.
- Thread split pane (horizontal at wide, vertical at narrow) with selected
  message, replies, and a shared-file list.
- Context menu with reaction `+1`, reply in thread, mark unread, copy status and
  a local leave-channel dialog.
- Toast host for send/reaction/leave feedback.
- Loading, empty and error states with spinner/skeleton, Clear/Refresh and Retry.
- Light/dark/high-contrast themes, compact density, focusable controls and
  semantic roles.

## Audit

Default `AuditOptions.make()`; no rules disabled and no thresholds changed.

| scene | findings | errors | warnings |
|---|---:|---:|---:|
| Conversation light 1440×900 | 6 | **0** | 6 |
| Conversation dark 1440×900 | 6 | **0** | 6 |
| Compact 1024×768 | 6 | **0** | 6 |
| Conversation 640×900 | 6 | **0** | 6 |
| Loading 1440×900 | 5 | **0** | 5 |
| Empty 1440×900 | 6 | **0** | 6 |
| Error 1440×900 | 6 | **0** | 6 |

All remaining findings are `UI-A11Y-006` preferred-44px target warnings for
dense controls/rows; the minimum 24px target passes. No contrast, missing-name,
duplicate-key or clipping errors.

## Screenshots and review

| file | review | FNV-1a |
|---|---|---|
| `conversation_light.png` | Message bubbles, selected row, composer and send action visible | `0x71f2a6c61a0b7db5` |
| `conversation_dark.png` | Dark tokens and message contrast | `0x8a6466e239143bfd` |
| `messages_10000.png` | Anchored near message 9,990 of the 10k stream | `0x2dca62c9649c2901` |
| `composer_ime.png` | Focused composer with draft text and caret | `0x6481a7a0e1402001` |
| `command_palette.png` | Palette with conversations/actions/states | `0x393c94597cb0c744` |
| `thread_split.png` | Split thread pane with replies and shared files | `0x5060a635e80fd63d` |
| `conversation_1024.png` | Responsive 1024 conversation | `0x37e50a0bf1cb7f25` |
| `conversation_640.png` | 640 conversation: stacked header, readable messages, composer/send visible | `0x87155a8e3f7642a6` |
| `compact_200.png` | Compact 2× raster capture (2880×1800) | `0xd5d85e7624e0335d` |
| `loading_light.png` | Loading skeleton/spinner | `0xef1dcf5ebe7cb90b` |
| `empty_light.png` | Empty workspace with Refresh | `0x9a223d0ad1a0d1af` |
| `error_light.png` | Error workspace with Retry | `0x1b078e408d3cb8c9` |

Full SHA256 values are in `screenshot-hashes.txt`. The 200% evidence is a 2×
raster capture of a compact layout; runtime text-scale reflow remains a P7.4
gap.

## Benchmark

Final LLVM release measurements:

| metric | value |
|---|---:|
| LLVM binary | 2,936,064 bytes |
| headless startup (median of 3) | 60 ms |
| max RSS (median) | 40,464 KB |
| full conversation frame (5 runs) | p50 45,937 µs; p95/p99 60,370 µs |
| 10k scroll update (31 iterations) | p50/p95/p99 **0 µs** (below timer resolution) |
| keystroke/composer update (31 iterations) | p50/p95/p99 **0 µs** (below timer resolution) |
| TCC binary | 3,805,404 bytes |
| TCC startup / RSS | 320 ms / 41,136 KB |

The scroll-event and keystroke update paths meet the 8ms/update and
keystroke-latency intent. The headless full frame is a full-tree rebuild and is
reported separately; it is not a damage-only scroll frame and is not claimed as
an 8ms full-frame result. This is recorded for P7.4/P7.5 rather than hidden.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter chat` | PASS; 7 audit scenes, 0 errors |
| `ui-test --llvm --filter chat` | PASS |
| `ui-test --llvm --filter chat --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter chat_tour` | PASS; 12 screenshots |
| Full `--filter '*'` TCC/LLVM/ASAN | PASS |
| Catalog, lint, lint fixtures, API 476, theme/design | PASS |
| TCC and LLVM release app builds + headless runs | PASS |
| Native GTK launch | No error; 10s sanity timeout (124) |

The chat tests verify channel switching, send/toast, search filtering, palette,
thread split toggle, context/reaction, leave dialog, keyboard navigation,
visible-only 10k virtualization and loading/empty/error states. Full logs are in
this directory.

## P7.4 API gaps recorded

1. **No damage-only scroll path in the headless harness.** Full frames rebuild
   everything; scroll/keystroke update budgets are reported on the event paths.
2. **Virtual list scroll is app-owned.** `VirtualListProps` takes offset but the
   list does not own clamping or input routing; the app handles scroll.
3. **No typed message model/source.** Messages are generated from deterministic
   row IDs; a real app would need a message aggregate and edit/delete events.
4. **Context menu anchors to the list, not the exact message row.** `MenuProps`
   takes a `NodeId`; the app cannot easily obtain the virtual row node from a
   source item without exposing builder internals.
5. **Split-pane interaction is app-driven.** The divider exposes a command but
   not a ratio-change event; this app uses a fixed split for the thread.
6. **No native IME composition test.** Headless text commits exercise the same
   edit state; live GTK composition is not scripted.
7. **200% text reflow.** The compact/200 evidence uses a 2× raster capture
   because headless runtime text-scale reflow remains incomplete.
8. **No file upload/download.** Shared files are local display-only demo data.
9. **No emoji or code editor by design.** Text avatars avoid tofu; code-editor
   functionality is explicitly out of scope for v1.1.

## Limitations

- Simulated local conversation data only; no network, real users, or persistence.
- Native GTK interaction is not scripted; headless tests drive behavior.
- Full-frame performance remains above 8ms on this host; only the event/update
  metrics are claimed against the specific budgets.

# P3.6b — Native menus, file/message dialogs, notifications

**State:** review (implementation + real-display evidence complete; parent audits/commits)
**Date:** 2026-12-07 · **Branch:** `feature/ui-linux-completion`
**Scope:** GTK3 Linux only. Tray, multi-window (P3.6a), IME (P3.5), a11y (P3.8),
Windows/macOS native shells are **not** claimed.

## What changed

- `lang/libs/ui_native/src/native_shell.ch` (new)
  - `GtkNativeMenu`: bounded 32-item GTK `GtkMenu` builder, separators,
    insensitive items, `show_at`/`show_at_rect` via `gtk_menu_popup_at_rect`,
    `activate_index` through the GTK `activate` signal, `snapshot_png`.
  - `GtkFileDialog`: `GtkFileChooserDialog` open/save with `<=8` name/pattern
    filters, non-blocking `open` + response signal, `take_path(): Option<string>`,
    explicit `run_modal` (`gtk_dialog_run`), `set_filename`/`set_current_name`/
    `set_start_folder`, `snapshot_png`.
  - `GtkMessageDialog`: info/warning/error/question with GTK icon, `<=3` bounded
    buttons, non-zero action ids, `take_action(): Option<u32>`, explicit
    `run_modal`, `snapshot_png`.
  - `NativeNotification`: libnotify create/show/close with init refcount,
    honest typed `UiError.Platform` + `error()` text on failure.
- `lang/libs/ui_native/src/gtk.ch`: `gtk_host_current`, `gtk_host_area`,
  `gtk_host_window`, `gtk_host_enqueue_command`; `HostCaps.native_menus` and
  `HostCaps.notifications` are now `true` for the GTK host.
- `lang/libs/ui_native/src/presenter.ch`: same two caps `true` for the GTK
  presenter (other caps unchanged).
- `lang/libs/ui_native/chemical.mod`: Linux-only `link ":libnotify.so.4"`.
- `lang/tests/ui/src/native.ch` (new) + `main.ch` `native` filter.
- `scripts/ui-test.sh`: `--filter native`.
- `lang/docs/ui/HOST.md` §3.1: normative native-shell API/blocking/caps notes.
- `lang/docs/ui/packets/P3.6b.json`, `STATUS.md`/`STATUS.json`.

## Public API (ui_native)

```chemical
NativeMenuItem { label, command, enabled, separator } + item()/sep()
GtkNativeMenu.build(items) / show_at(host,x,y) / show_at_rect(host,rect)
              / activate_index(i) / item_count() / snapshot_png(path)
              / popdown() / close()
NativeFileFilter { name, pattern } + filter()
GtkFileDialog.open(title, filters, save, parent, start_path="")
              / status() / is_pending() / take_path() / run_modal()
              / respond(response) / respond_cancel() / respond_accept()
              / set_filename() / set_current_name() / set_start_folder()
              / snapshot_png(path) / close()
NativeMessageButton { label, action, is_default } + button()
GtkMessageDialog.open(title, message, kind, buttons, parent)
              / status() / is_pending() / take_action() / run_modal()
              / respond(action) / snapshot_png(path) / close()
NativeNotification.create(title, body, icon) / show() / error() / close()
```

(Exact signatures are in `HOST.md` §3.1; no core `UiCtx` contract was changed.)

## Semantics proven

- **Menu → command:** real GTK menu is built and shown; activating the enabled
  item through `gtk_menu_item_activate` (the GTK `activate` signal) enqueues one
  `EventKind.Command` with id 301 into the live GTK host queue. The disabled
  item (302) and separator do **not** fire. This is not GDK key simulation.
- **Open/cancel:** real `GtkFileChooserDialog` (Open, filter `Text *.txt`) is
  shown; a GLib timer fires the GTK `response` signal with `GTK_RESPONSE_CANCEL`;
  status becomes `Cancelled` and `take_path()` is `None`. No hang.
- **Save/accept:** real save chooser is shown; a timer sets `/tmp` + a new file
  name and clicks the GTK Save button; status becomes `Accepted` and
  `take_path()` returns `/tmp/ui_native_dialog_target_new.txt`. The non-blocking
  path is proven because the dialog was opened and answered from timers.
- **Message action:** real question dialog with Yes(401)/No(402) returns 401
  through the GTK response signal.
- **Explicit modal:** a timer opens an info dialog, schedules a 250 ms responder,
  then calls `run_modal()`; it returns 502 instead of deadlocking.
- **Notifications:** libnotify init/ref/unref, empty-title rejection, two-client
  refcount, real `show()` against the running `gnome-shell` notification daemon
  (`GetServerInformation` = gnome-shell/GNOME), then refs back to 0.

## Commands and results

| Command | Result |
|---|---|
| `./scripts/ui-test.sh --tcc --filter native` | **PASS** (TCC; real Wayland display) |
| `./scripts/ui-test.sh --llvm --filter native` | **PASS** (LLVM; real Wayland display) |
| `env -u DISPLAY -u WAYLAND_DISPLAY ./scripts/ui-test.sh --llvm --filter native --no-build` | **PASS** (headless regression: GTK paths BLOCKED, no hang) |
| `env -u DISPLAY -u WAYLAND_DISPLAY ./scripts/ui-test.sh --llvm --filter native --sanitize=address,undefined` | **PASS** (headless ASAN/UBSAN, no GTK) |
| `./scripts/ui-test.sh --llvm --filter native --sanitize=address,undefined` (real display) | behavior **PASS** (`ui native PASS`), leak check **BLOCKED**: 296502 B / 7258 allocs from GTK/Pango/fontconfig process globals (same upstream block as P3.2) |
| `./scripts/ui-test.sh --tcc --filter gtk` | **PASS** (regression) |
| `./scripts/ui-test.sh --llvm --filter gtk` | **PASS** (regression) |
| `./scripts/ui-test.sh --tcc --filter '*'` | **PASS** (full TCC suite) |
| `./scripts/ui-test.sh --llvm --filter '*'` | **PASS** (full LLVM suite) |
| `env -u DISPLAY -u WAYLAND_DISPLAY ./scripts/ui-test.sh --tcc --emit-c --cc-sanitize --filter native` | **BLOCKED** by pre-existing unrelated `font_cache` C-emission errors (see blocker 6) |
| `./scripts/ui-lint.sh` | **PASS**, 0 findings |
| `./scripts/ui-api-index.sh --check` | **PASS**, 476 declarations |
| `./scripts/ui-catalog.sh --check` | **PASS** |

Raw logs: `native-tcc.log`, `native-llvm.log`, `native-headless.log`,
`native-headless-asan.log`, `native-asan-gtk.log`, `gtk-tcc.log`, `gtk-llvm.log`, `full-tcc.log`, `full-llvm.log`, `emit-c-blocked.log`,
`ui-lint.log`, `api-index.log`, `catalog-check.log`, `verify.log`.

## Screenshots (real GTK widgets, rendered by `snapshot_png`)

The compositor denies capture on this Wayland session (GNOME Shell
`org.gnome.Shell.Screenshot` → `AccessDenied`; `grim` → no
`wlr-screencopy-unstable-v1`). `snapshot_png` therefore calls cairo
`gtk_widget_draw` on the real GTK menu/dialog widgets — not a Chemical-drawn
fake. Images were inspected:

| File | Inspected content |
|---|---|
| `menu.png` | Dark GTK menu: Open, disabled grey **Disabled**, separator, **Quit**. |
| `file-open-cancel.png` | GTK Open chooser with Recent/Home/Documents sidebar, file list, `Text` filter, Open/Cancel buttons. |
| `file-save-accept.png` | GTK Save chooser in `/tmp`, Name = `ui_native_dialog_target_new.txt`, **Save**/Cancel buttons, `Text` filter. |
| `message-question.png` | GTK Question dialog (?) with message “Continue?” and Yes/No buttons. |
| `message-modal-info.png` | GTK Info dialog (i) “Modal path” with OK/Cancel buttons, produced by the blocking `run_modal` path. |

Hashes: `screenshot-hashes.txt`. Environment/daemon/interface versions:
`environment.txt`.

## Blockers / limits

1. **Compositor screenshot capture is BLOCKED** (Wayland session security).
   Evidence uses real-GTK-widget cairo renders; no full-screen compositor
   capture is claimed.
2. **No notification popup screenshot.** The daemon owns that surface and
   compositor capture is denied. `show()` succeeded and the daemon was probed
   independently; no image is fabricated.
3. **Open-dialog accept is not automated.** GTK’s file list cannot be seeded
   reliably in this headless-display harness (`gtk_file_chooser_set_filename`
   returned true but left no selected row); open **cancel** and save **accept**
   are both proven. The open accept API exists for real user selection.
4. **Real-GTK ASAN leak check BLOCKED** by upstream GTK/Pango/fontconfig process
   globals (296502 B / 7258 allocs), matching P3.2. Headless ASAN/UBSAN passes.
5. **GTK3 Linux only.** Windows/macOS native shells remain blocked; no tray
   (v1.1), no simultaneous windows (P3.6a), no IME/a11y changes.
6. **Whole-suite `--emit-c --cc-sanitize` is BLOCKED** by pre-existing, unrelated
   C-emission errors in `font_cache` tests (`assignment of member evictions/
   next_seq in read-only object`). The native/TCC library code itself is
   translated and compiled by TCC in every PASS above; this is not a P3.6b
   source error. Log: `emit-c-blocked.log`.
7. `HostCaps.multi_window/ime/clipboard_images/drop_files/a11y` remain unchanged
   (false). Only `native_menus` and `notifications` became true.

## Self-review

- No fake menu/dialog drawing: all popup/dialog widgets are GTK; activation and
  responses go through GTK signals. `snapshot_png` renders the same GTK widget.
- No skipped or weakened test: disabled/separator no-fire, cancel/accept,
  message action, modal return, notification refcount/failure path are asserted.
- No `panic`/`unreachable`/`unwrap` added in shipped code; `ui-lint` 0 findings.
- All new bounded inputs (32 items, 8 filters, 3 buttons, 256/128/4096-byte
  texts) return typed `InvalidArgument` before touching GTK.
- Notifications report `UiError.Platform` and `error()` instead of fake success.
- Deferred exactly as scoped: tray, multi-window, IME, a11y, Windows/macOS.

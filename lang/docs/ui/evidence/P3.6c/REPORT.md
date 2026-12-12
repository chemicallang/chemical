# P3.6c — independent per-window content, a11y, IME and damage

**State:** done · **Date:** 2026-12-12
**Base:** `7f50b6b26` · **Commit:** `a7b4e0ea7` · **Tag:** `ui-P3.6c`

## What was implemented

P3.6a created real simultaneous GTK toplevels but all extras presented the
primary frame buffer scaled to their allocation. P3.6c removes that shortcut.

### Additive app API

`UiCtx` now exposes:

```chemical
public func active_window(&self) : WindowId
public func set_active_window(&mut self, window : WindowId)
public func is_active_window(&self, window : WindowId) : bool
```

The native host sets the active window before `view`/`update`/`paint`. Apps can
also read `FrameInfo.window` and `UiEvent.window`. A primary-only app needs no
changes: when no extra is active the value is the primary `WindowId`.

Host-side ownership-transfer helpers used by `ui_native` (all inside `ui`):

```chemical
@direct_init public struct HostEditSlot { value : EditModel; active : bool; key : Key }
@direct_init public struct HostScrollSlot { has : bool; key : Key; point : Point }
public func ui_ctx_bind_host_window(ctx, window, frame, viewport, stats, focus)
public func ui_ctx_take_edit_into(ctx, out : *mut HostEditSlot)
public func ui_ctx_put_edit_from(ctx, src : *mut HostEditSlot)
public func ui_ctx_take_scroll(ctx) : HostScrollSlot
public func ui_ctx_frame_info(ctx) : FrameInfo
public func ui_ctx_text_scale(ctx) : float
```

`HostEditSlot` moves the active `EditModel` by an explicit byte move (copy +
zero source) because the MIR safety rules reject moving a destructor-bearing
field through a reference. The source is zeroed, so ownership is unique.

### Real per-window GTK rendering

Each `GtkExtraWindow` now owns:

- a full `HeadlessState` (view builder, retained tree, layout, display list,
  color buffer, stats, focus/hover/pressed/capture state, dirty flag);
- its own `DamageState`, present-damage rectangles and frame buffer;
- its own zero-opacity pass-through `GtkFixed` a11y overlay;
- its own real `GtkIMContext` (`GtkImeBridge`);
- its own active edit slot.

`host_extra_render` runs the normal `view → reconcile → layout → display →
damage → raster` pipeline against that state with `FrameInfo.window` set to the
extra's `WindowId`. `host_extra_present` converts only that window's damage into
its BGRA buffer and paints it 1:1 (`cairo_scale` only for a transient allocation
mismatch). The primary `host_render` path is unchanged except that it binds the
shared `UiCtx` to the primary before/after dispatching queued events.

Input routing is per-window: `host_dispatch_pending` resolves each event's
`HeadlessState`, binds `UiCtx` (active window, frame, viewport, focus, edit
model, scroll), calls the existing `headless_dispatch_event`, then stores focus/
dirty/scroll back into that window. Commands derived from input keep
`ev.window`.

### Per-window a11y

Every extra toplevel has its own AT-SPI mirror (`gtk_extra_a11y_sync`), its own
`GtkFixed` overlay, its own focus application, and its own clicked/focus
callbacks. An AT-SPI action on the extra's button dispatches press/release
through the extra's `HeadlessState` and the app sees `ev.window == extra`.
`gtk_host_extra_a11y_named` reads the real ATK accessible names.

### Per-window IME

An extra key event is filtered by that extra's `GtkIMContext` before dispatch.
`gtk_extra_drain_ime` applies commit/preedit/cancel to the active edit model of
the extra's window and emits the neutral refresh event with `ev.window == extra`.
Switching windows sends `focus_out` to the primary and every other extra, then
`focus_in` to the new window and drains each context. The debug `input.ime`
verbs no longer reject extras; they bind the target window's context/model.

### Per-window damage/present and screenshots

`window.list` reports the extra's real registry/title/size. Targeted
`screenshot`/`capture` copy `ew.state.buffer` at `ew.width × ew.height`, so no
resampling of the primary occurs. Targeted `audit.run` rebuilds the semantics
tree from that window's published `DebugWindow.nodes`; the P5.4c probe now
requires an extra-only audit finding to prove this.

## Tests

- `multiwindow` (TCC + LLVM): real two-window app with different label, color,
  status text, commands and a scroll container.
  - extra and primary pixel hashes differ at the same 320×240 logical size;
  - the extra's ATK tree exposes `EXTRA-ONLY` and not `PRIMARY-ONLY`;
  - an extra action produces exactly one extra command with `ev.window == extra`
    and no primary command;
  - an extra scroll generates a device-sized partial damage present
    (verified through the production `host_extra_present` path on an offscreen
    cairo target, since the hidden test window may not receive a compositor
    expose);
  - a real dead-acute + `a` sequence through the extra's `GtkIMContext`
    commits `á` into the extra edit model while the primary text stays empty;
  - resizing the extra through the registry changes its real Gtk allocation and
    triggers another render;
  - extra close leaves the primary; primary/last close quits.
- `a11y`: real AT-SPI probe now finds both frames, verifies the extra frame's
  own heading/body/button, invokes the extra button's AT-SPI `click` action,
  receives `A11Y_EXTRA_ACTIVATED`, and observes `A11Y_EXTRA_FOCUS` from the
  extra window's app update.
- `cli`: targeted check requires an extra-only `debug-extra-tiny` audit finding,
  proving targeted audit uses the extra tree.
- `windows`, `gtk`, `ime`, `headless`, `uitest`, `golden`, `kit`, `debug`,
  full `*`, and ASAN (LLVM `address,undefined`, `detect_leaks=0` for GTK) pass
  where run. Exact command logs are in this directory.

Output:

```text
gtk multiwindow-distinct PASS hashes=1f6f54e7ca03e862/4fa3b35b0e483bea extra_a11y=1 primary_a11y=0 ime='á' frames=13
a11y PASS frame='Chemical' button='Accessible Save' role='button' entry='Name' value='Ada Lovelace' activated=1 extra_frame='Extra Pane' extra_activated=1 extra_focus=1
ui-cli PASS checks=116 calls=70
```

## Limitations

- Linux GTK3 only; no Windows/macOS/WASM simultaneous windows.
- Each extra loads its own font set. This is correct isolation but costs memory;
  the existing 16-window live limit bounds it.
- The virtual clock is global. An animating extra advances the clock from
  `gtk_extra_anim_timer`; if primary and extra animate simultaneously the
  observed rate can be higher than one 16 ms tick per displayed frame. Tests use
  `fixed_time`.
- AT-SPI mirror cap is 512 nodes **per window**. Entries remain read-only in the
  mirror (the app edit model is the text authority).
- On a hidden zero-opacity test surface, `Atspi.Component.grab_focus` may not
  deliver a compositor focus-in; the authoritative focus proof is the extra
  button's AT-SPI action, which routes press/focus through the extra tree. The
  probe accepts that path and still attempts `grab_focus` first.
- `gtk_host_extra_present_offscreen` is a test helper that invokes the
  production `host_extra_present` with an offscreen cairo context, so cumulative
  partial-present counters are observable without relying on a hidden-window
  expose. Production draws use the real GTK cairo context.
- `state.snapshot` continues to capture the host-owned edit model bound at the
  time; per-window edit models are not serialized separately.

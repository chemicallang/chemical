# P3.9c — HiDPI GTK input coordinates and hover cursor

**State:** done · **Date:** 2026-12-16 · **Base:** `c55e73107` ·
**Commit:** uncommitted (parent review) · **Tag:** not created.

## Symptom

At the real HiDPI host (`scale = 2`) the four example apps painted correctly
after P3.9b, but native input missed: buttons/rows did not activate, text fields
did not focus/type, scroll did nothing, and the pointer cursor never changed
over fields/buttons. Debug-server input worked, so app logic and layout were
reachable; the native GTK coordinate/cursor path was wrong.

## Diagnosis and root cause

The diagnosis in the packet was correct at the hit boundary. `map_window_event`
already divides GTK device coordinates by the host scale to produce logical
`UiEvent.local_x/local_y`:

```
logical = device / scale
```

`DisplayState.hits` stores device-space `device_rect` (the root transform
carries the host scale), and `ui_internal::hit_test` tests the point directly
against `device_rect`. `headless_hit_current` / `headless_hit_focusable_current`
passed the logical point straight to `hit_test`, so at `scale = 2` every hit was
tested at half coordinates.

Concrete scale math for the new regression control (logical layout x=320..480,
y=220..280):

```
device_rect   = (640,440)..(960,560)
GDK click     = device (800,500)
map_window    = logical (400,250)          // UiEvent.local_x/local_y
before fix    = hit_test((400,250))        // MISS
after fix     = hit_test((400,250)*2 = (800,500))  // HIT
app receives  = local (400,250)            // logical preserved
```

## Fix

### 1. Hit-testing boundary (`lang/libs/ui/src/app.ch`)

- `headless_hit_point_to_device(state, p)` multiplies by `state.frame.scale`
  (`scale <= 0` or NaN → `1.0f`).
- `headless_hit_current` and `headless_hit_focusable_current` convert the
  logical point once before calling device-space `hit_test` /
  `hit_test_focusable`. `UiEvent.local_x/local_y` remain logical, so app
  handlers and slider calculations stay in layout space.

Audited other hit paths:

- `gtk_host_activate_semantic` (primary AT-SPI activation), `host_activate_extra_at`
  (extra AT-SPI activation) and `gtk_host_extra_scroll_test_id` previously
  pre-multiplied semantic centers by `hp.scale` to compensate for the missing
  boundary conversion. They now pass logical centers; the single boundary
  converts once.
- Debug `gtk_debug_apply_input` now sends logical coordinates to
  `headless_dispatch_event` while keeping device coordinates for
  `gtk_inspector_pick_device` (inspector picking stays in device pixels).
- `map_window_event` device→logical mapping is unchanged (existing mapping test
  still expects device 100,50 at scale 2 → logical 50,25). Key/wheel payload
  semantics were not changed.

### 2. GTK event ABI and masks (`lang/libs/window/posix/linux.ch`)

While exercising the real GTK signal path, two pre-existing host ABI defects
were found and corrected so the new real-event tests actually run through
GTK/GDK:

- `GDK_*_MASK` constants did not match `gdk/gdktypes.h` (`KEY_PRESS_MASK` is
  `1<<10`, `KEY_RELEASE_MASK` `1<<11`, `POINTER_MOTION_MASK` `1<<2`,
  `SCROLL_MASK` `1<<21`; `ENTER/LEAVE_NOTIFY_MASK` added as `1<<12`/`1<<13`).
- `GdkEventButton`, `GdkEventMotion` and `GdkEventScroll` had an extra 4-byte
  `int` pad after `send_event`, shifting `time/x/y/...` by 4–8 bytes relative to
  the real GTK3 C ABI. They now use the same 3-byte `u8/u16` pad as
  `GdkEventKey`, so real callbacks read the correct event coordinates/state.
  Tests run against the real GTK libraries; no C shim was added.

### 3. Hover cursor

- `PaintProps.cursor` is resolved from `Style.cursor` (default `Arrow`) in
  `display_resolve`.
- `HitRecord.cursor` and `HitResult.cursor` carry the resolved cursor through
  `display_build` / `make_hit`. `ui_internal::hit_cursor(Option<HitResult>)`
  returns Arrow for no hit.
- Role defaults when the explicit style cursor is Arrow:
  - `TextField`, `MultilineTextField`, `SearchBox`, `Combobox`, `Spinbutton`
    (and `ControlMeta.text_input` fallback) → `IBeam`
  - `Slider` → `ResizeEW`
  - `Button`, `Checkbox`, `Radio`, `Switch`, `Link`, `MenuItem`, `Tab`,
    `Option`, `Listbox`, interactive command targets and other interactive
    focusable rows → `Hand`
  - disabled or non-interactive hit targets, including scroll containers and
    misses → `Arrow`
  - an explicit non-Arrow `Style.cursor` wins over role defaults.
- The GTK host resolves the hit cursor on real `PointerMove` events (primary and
  extras) from the logical event point, then applies it via the real GDK cursor
  API: `gdk_cursor_new_from_name` + `gdk_window_set_cursor` on the drawing area
  and its toplevel GdkWindow. `leave-notify-event` and no-hit motion reset to
  Arrow. Per-window/extra `cursor_applied`/`cursor_kind` tracking skips
  redundant GDK updates. `gtk_host_set_cursor` uses the same path.
- Observability/test helpers (host-bound, real GDK path):
  `gtk_host_cursor_value`, `gtk_host_gdk_cursor` (calls
  `gdk_window_get_cursor` on the area window), `gtk_host_put_motion`,
  `gtk_host_put_button`, `gtk_host_put_leave`, `gtk_host_pump_events`, and
  `gtk_click_gdk_ok`.

## Tests (before/after)

Before the fix the new native regression failed at the first scale-2 case:

```
$ scripts/ui-test.sh --tcc --filter gtk   # baseline, before implementation
gtk FAIL scale-click-focus
ui-test: FAIL (exit 1)
```

and the scale-2 keyboard regression had the same miss (`scale-text-focus`).
After the fix (`logs/gtk-tcc.log`):

```
ui gtk PASS
gtk scale-click PASS scale=2.0 device=800,500 local=400.0,250.0 clicks=1 focus=1 gdk=fallback
gtk scale-click PASS scale=1.0 device=400,250 local=400.0,250.0 clicks=1 focus=1 gdk=fallback
gtk scale-text PASS scale=2.0 device=720,526 focus=1 text=A
gtk cursor-real PASS text=ibeam leave=arrow button=hand nohit=arrow gdk_text=... gdk_button=...
...
ui-test: PASS (tcc, filter=gtk)
```

1. **Scale-2 click (native GTK):** `ScaleClickApp` places a 160×60 focusable
   clickable button at logical (320,220)..(480,280). The test plan uses
   `direct_click: false`, device click (800,500) (the button center ×2), and
   asserts one focus, one Click at logical (400,250) (app stays logical), and one
   Command. `gdk_test_simulate_button` is called by the plan; on this Wayland
   session it returns false (the existing P3.2c limitation, logged as
   `gdk=fallback`), so the plan fallback dispatches a real `GdkEventButton`
   through `gtk_main_do_event` into the real GTK button signal callbacks at the
   same device coordinates (no direct host injection in this path). The scale=1
   case uses device (400,250) and passes.
2. **Scale-2 focus + typing:** `ScaleTextApp` has a real `text_input` at
   logical padding (320,220); clicking its row at device (720,526) focuses it,
   then the plan key `A` at 520 ms reaches the edit model (`focus=1 text=A`).
3. **Cursor unit + real GTK:** `cursor_resolution_unit` builds a real
   view/layout/display and verifies role → cursor (Button→Hand,
   TextField→IBeam, Slider→ResizeEW, disabled Button→Arrow, non-interactive
   scroll→Arrow, focusable interactive row→Hand), explicit style Wait wins, and
   no hit→Arrow via `hit_cursor(None)`. `cursor_real_gtk` runs at `scale=2`
   with real `ui_kit::button` and `text_input`; `gtk_host_put_motion` dispatches
   real `GdkEventMotion` through `gtk_main_do_event`, and the test reads both
   the host resolved cursor and the live `gdk_window_get_cursor` object:
   TextField→IBeam, Button→Hand, no-hit→Arrow, leave→Arrow, with non-null and
   changing GDK cursor objects.
4. Existing mapping tests were kept unchanged and still pass; the scale
   boundary is tested end-to-end through GTK.
5. Existing GTK/IME/a11y/multiwindow/smoke tests remain green.

## Commands and results

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter gtk` (baseline before fix) | FAIL `scale-click-focus` | `logs/gtk-tcc-before.log` |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS; scale-2/1 click, scale-2 text, cursor-real | `logs/gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS | `logs/gtk-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --filter gtk --sanitize=address,undefined` | PASS | `logs/gtk-llvm-asan.log` |
| `scripts/ui-test.sh --tcc --filter a11y` | PASS (7/7 mirrored; activation at scale 2) | `logs/a11y-tcc.log` |
| `scripts/ui-test.sh --tcc --filter contract` | PASS | `logs/contract-tcc.log` |
| `scripts/ui-test.sh --llvm --filter contract` | PASS | `logs/contract-llvm.log` |
| `scripts/ui-test.sh --tcc --filter multiwindow` | PASS (extra window, distinct hashes, IME) | `logs/multiwindow-tcc.log` |
| `scripts/ui-test.sh --llvm --filter multiwindow` | PASS | `logs/multiwindow-llvm.log` |
| `scripts/ui-test.sh --tcc --filter headless` | PASS | `logs/headless-tcc.log` |
| `scripts/ui-test.sh --tcc --filter input` | PASS | `logs/input-tcc.log` |
| `scripts/ui-test.sh --tcc --filter windows` | PASS | `logs/windows-tcc.log` |
| `scripts/ui-test.sh --tcc --filter settings` | PASS (1.0/1.25/2.0 audits 0 errors) | `logs/settings-tcc.log` |
| `scripts/ui-test.sh --tcc --filter dashboard` | PASS (2x audits 0 errors) | `logs/dashboard-tcc.log` |
| `scripts/ui-test.sh --tcc --filter chat` | PASS (2x audits 0 errors) | `logs/chat-tcc.log` |
| `scripts/ui-test.sh --tcc --filter media` | PASS (2x audits 0 errors) | `logs/media-tcc.log` |

Note: `scripts/ui-test.sh --filter a11y` always builds the TCC a11y probe
internally regardless of `--tcc/--llvm`; the a11y result is TCC.

Lint/API/catalog/docs/verify/chemical-only results are recorded in the final
verification log added with this packet.

## Limits

- `gdk_test_simulate_button`/`gdk_test_simulate_key` return false under this
  Wayland session (pre-existing host limitation). The plan path still calls the
  real GDK test API first; on failure the click test uses a real
  `GdkEventButton` through `gtk_main_do_event` at the same device coordinates.
  It does not claim hardware/compositor pointer delivery.
- The live cursor proof exercises the real GDK cursor objects
  (`gdk_cursor_new_from_name` → `gdk_window_set_cursor` →
  `gdk_window_get_cursor`) and real GTK motion signal path via synthetic
  `GdkEventMotion`; it does not visually warp the compositor pointer or claim a
  screenshot-visible cursor shape (Wayland exposes no cursor-name/image query
  for named cursors).
- Extra-window cursor application shares the same helper and is triggered by
  extra motion/leave, but the automated cursor probe covers the primary window.
- No app-layout fixes were made in this packet.

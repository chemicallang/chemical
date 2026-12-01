# P3.1 — platform interface and present contract

**State:** done (parent review) · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** Stage 2 merge `8ab56bdd8`

## Contract

Added `lang/libs/ui/src/host_contract.ch` (no OS types):

| object | behavior |
|---|---|
| `SurfaceDesc` | physical width/height/stride/format; checked `stride >= width*4`, size <= u32 surface bound |
| `SurfaceFormat` | `Bgra8Premul`, `Rgba8Premul`, `Rgba8SrgbPremul` |
| `Surface<'a>` | lifetime-bound descriptor, byte count and writable buffer; never retained by core |
| `Presenter` | `acquire`, `present(damage)`, `resize`, `request_frame`, `set_cursor`, `set_ime_rect`, `close`, `info` |
| `HostCaps` | partial present, vsync, multi-window, IME, clipboard images, file drop, native menus, notifications, a11y |
| `HostInfo` | backend, scale, monitor count, caps (additive host-info wrapper required by P3.1) |
| units | `logical_to_physical` truncates positive/negative values toward zero at one boundary; `physical_to_logical` divides by scale |
| input | bounded `HostInputQueue` (default 64, hard cap 4096) with pointer/touch/drag/file-drop/key/text kinds |
| close | explicit idempotent `close`; acquire/present after close fail typed `Surface` |

`Surface` exposes `bytes` and `data`; callers must validate before writing. The
core contract does not import GTK, Win32, Cocoa, or `window` types.

## Headless presenter

`lang/libs/ui_host/src/headless_presenter.ch`:

- deterministic front/back `vector<u8>` buffers, `Rgba8Premul`;
- `acquire` validates and returns a lifetime-bound writable surface;
- `present` swaps buffers, records damage count/bounds (bounded to 64) and
  increments the present count; no timer or OS call;
- `resize` reallocates both buffers and clears damage;
- `request_frame` increments a counter only; idle has zero wakeups;
- `close` is idempotent, releases buffers, and rejects later acquire/present;
- `info` reports `backend="headless"`, scale, 1 monitor, vsync caps.

## GTK adapter

`lang/libs/ui_native/src/presenter.ch` wraps the existing CPU `ColorBuffer`:

- `GtkPresenter` implements acquire/present/resize/request_frame/close/info;
- `host_present` now acquires the cairo source through `GtkPresenter` instead of
  taking the raw buffer directly; GTK widgets stay outside the render/present
  contract implementation;
- `HostInfo.backend = "gtk3"`; `partial_present=false` because cairo presents
  the full image, `vsync=true`; IME, clipboard images, file drop, native menus,
  notifications, a11y are reported false (typed capability fallback, not faked).
- real-window screenshot/click/resize/animation smoke remains green.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter host` | PASS |
| `ui-test --llvm --filter host` | PASS |
| `ui-test --llvm --filter host --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter present` | PASS |
| `DISPLAY=:0 ui-test --tcc --filter gtk` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `ui-gen-theme.sh --check` | PASS |
| `ui-gen-design.sh --check` | PASS |
| `ui-api-index.sh --check` | PASS, 469 declarations |
| `ui-lint` | PASS, 0 findings |

## Limitations / blockers

1. GTK reports `partial_present=false`; Cairo full-frame present is explicit.
2. GTK input-to-`HostInput`/`UiEvent` drag/drop mapping and IME remain P3.2/P3.5;
   the contract queue and payloads exist but are not wired into GDK events yet.
3. Headless stores damage count/bounds, not the full arbitrary damage list, to
   keep the presenter deterministic and bounded; partial present is false.
4. `HostCaps` remains the frozen flag set; backend/scale/monitors use additive
   `HostInfo` (documented in API §1.6).
5. No multi-window, IME, menus, WASM, or GPU work was started.

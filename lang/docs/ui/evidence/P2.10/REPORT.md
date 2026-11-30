# P2.10 — animation system, layout/color integration and reduced motion

**State:** done · **Date:** 2026-11-30 · **Branch:** `feature/ui-v1`
**Base:** P2.9 `7ccbf6822`

## Core

`lang/libs/ui/src/anim.ch` is a deterministic, caller-clocked animation engine:

- `AnimationSpec`: duration, delay, easing, repeat, alternate. Negative/NaN
  durations snap, delay and repeat are clamped, duration is capped at 600 s.
- Easing: Linear, EaseIn, EaseOut, EaseInOut, Spring. Endpoints are 0/1;
  midpoints are 0.5, 0.25, 0.75, 0.5, 0.75. Spring is a deterministic
  damped-cosine approximation, not a physics solver.
- Float entries are keyed by `(Key, AnimProperty)`; color entries are packed
  sRGB and keyed the same way. Entries support start, retarget/interrupt,
  cancel, remove, finish, delay, repeat/alternate and prune. Bounded at 4,096
  entries each for floats and colors.
- Reduced motion snaps to the target and clears active state.
- Time is advanced only by `begin_frame(now_ms, reduced)`; there is no wall
  clock, sleep or hidden worker.

## Multiple properties and integration

- Up to 8 simultaneous float properties per node in `NodeMeta`, keyed
  independently. `animate`/`animate_spec` update an existing property or append.
- Display consumes opacity, TranslateX/TranslateY, Scale and Rotate through the
  normal transform/opacity path. `Background`, `Foreground`, `Border` and
  `Radius` are consumed through `animate_style`/`animate_state`.
- Layout consumes Width, Height, Basis, InsetTop, InsetRight, InsetBottom and
  InsetLeft through a pre-layout sample pass. The pass bumps `layout_epoch`
  once per animated node per frame, so layout runs once per frame, not per
  property.
- `animate_style(node, target, spec)` interpolates background, foreground,
  border color and radius from the resolved base style to the merged target.
- `animate_state(node, WidgetState.Hover/Focus/Pressed/Disabled, target, spec)`
  selects the active target from `DisplayState.hover_key`/`focus_key`/
  `pressed_key` and the disabled flag. Releasing the state retargets to the base
  style; redraw/reorder does not restart a settled entry.
- Color interpolation is sRGB byte interpolation; packed u32 values avoid a
  release-backend struct-return issue observed with by-value `Color` results.
- Headless animation mode (`max_frames == 0`) extends frames while active, capped
  at 600; idle headless runs one frame.

## Host scheduling

- GTK schedules one `g_timeout_add(16, ...)` tick only while
  `DisplayState.anim.active()` and no tick is already pending. The tick clears
  the pending flag and queues a draw only if still active; settled/idle hosts
  schedule nothing.
- The GTK test app completes with `views=8` and `gtk anim PASS`; the normal GTK
  smoke remains green.
- No 1 ms pump was installed.

## Tests / goldens

`lang/tests/ui/src/animation.ch` covers easing endpoints/midpoints, spring,
delay, retarget, repeat/alternate, cancel/remove, reduced motion, keyed state,
invalid specs, color endpoints/midpoint, width layout interpolation,
hover style-transition interpolation, and 1k keyed ticks.

Animation PNGs at t0/mid/t1 (headless, 16 ms virtual frames; box fades, moves,
grows; a second swatch changes Primary→Danger):

| fixture | sha256 |
|---|---|
| `anim_t0.png` | `9be595c10910098b4314b518fcddc8a5736c91795bc6958343532660aaf58b17` |
| `anim_mid.png` | `6ace3def9fb08a2310d9439a1288898ae39b9ae8b4f015b8429a10dbbebffdeb` |
| `anim_t1.png` | `c5335665ec9b3d445a5584ec165d64798a5553a281710df63841c5e788d7502e` |

Review: t0 opaque box plus Primary swatch; mid partially faded/moved/grown box
plus mixed purple swatch; t1 box gone plus Danger red swatch. No clipping or
unexpected color shift.

## Timing (1k keyed animation ticks)

| build | p50 | p95 | total (24 frames) |
|---|---:|---:|---:|
| LLVM `release_fast` | **993 µs** | **1,049 µs** | 23,894 µs |
| TCC `release_fast` (functional) | 13,209 µs | 13,577 µs | 311,376 µs |
| LLVM debug | 3,913 µs | 4,004 µs | 92,817 µs |
| TCC debug | 12,183 µs | 12,309 µs | 292,799 µs |

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter animation` | PASS |
| `ui-test --llvm --filter animation` | PASS |
| `ui-test --llvm --filter animation --sanitize=address,undefined` | PASS, no LeakSanitizer report |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `DISPLAY=:0 ui-test --tcc --filter gtk` | PASS (`gtk anim PASS views=8`) |
| `ui-test --llvm --release --filter animation` | PASS |
| `ui-test --tcc --release --filter animation` | PASS (functional) |
| `ui-lint` | PASS, 0 findings |
| `ui-api-index --check` | PASS, 457 declarations |

## Limitations

1. Spring is a deterministic damped-cosine approximation; no physics solver.
2. At most 8 simultaneous float properties per node; additional properties are
   bounded/ignored rather than unbounded.
3. Width/Height/Basis animate as `Dim.Px`; percent/fill bases are sampled as
   their numeric value and inset animation targets float pixels.
4. Color interpolation is sRGB byte-space, not linear-light premultiplied.
5. `animate_state` requires an explicit spec; motion-token defaults are the
   caller's choice. `animate_style` targets a Style, not arbitrary color pairs.
6. GTK uses a bounded 16 ms timeout tick, not vsync-aligned presentation.
7. No animation editor/timeline, filters, blend modes or caret animation.

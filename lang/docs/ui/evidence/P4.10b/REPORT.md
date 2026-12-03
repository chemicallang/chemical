# P4.10b — feedback component clipping fix

**State:** done · **Date:** 2026-12-02
**Branch:** `feature/ui-v1` · **Base:** P4.10 (uncommitted)

## Root cause

Two independent issues caused the clipped alert/callout bodies:

1. **Duplicate child keys across sibling feedback cards.** Gallery/test cards used
   `key("...")` (id 0) for multiple alerts/callouts. Their child keys
   (`feedback_title`, `feedback_body`, `feedback_content`) therefore collided, so
   layout/key lookup could resolve one card's title/body to another card's node.
   Gallery, bounds, and test cards now use unique `key_of(..., id)` roots.
2. **The body line box was too small and the card had too little bottom padding.**
   Body copy used the `Caption` line box (16 px logical) and the card reserved only
   2 px below the content. Descenders touched/crossed the card border. Body copy is
   now `Body` (20 px line box), titles/icons have explicit logical line boxes, and
   cards reserve 6 px bottom padding. Empty/Error actions also get a 6 px spacer
   before the button so the body/details cannot be covered.

Body text width is capped from the viewport before layout so wrapped copy reports
its true intrinsic height instead of a one-line height.

## Per-mode review

| mode | reviewed |
|---|---|
| light comfortable 1× | PASS — alert/callout body, empty/error body and actions clear of borders |
| light comfortable 2× | PASS — no clipping; actions remain inside cards |
| dark comfortable 1× | PASS |
| dark comfortable 2× | PASS |
| light compact 1× | PASS |
| light compact 2× | PASS |
| dark compact 1× | PASS |
| dark compact 2× | PASS |

ProgressBar labels, Stat deltas, Skeleton, Spinner, Kbd and StatusDot were also
reviewed at 1×/2× and compact; no clipping or overlap.

## Gallery hashes

| file | raw FNV | sha256 |
|---|---|---|
| `feedback_light_1x.png` | `0x46cbc661b5d5cc40` | `f65101dc60ec7b7b337c3c871356702e890b7c05de093b93104cb794ad130c96` |
| `feedback_light_2x.png` | `0x2c28e6d55e2d527d` | `6628a329850a29838a21a5db110278147c3b22f969c62c94c043cc395bcdd071` |
| `feedback_light_compact_1x.png` | `0xad029f2701dec070` | `012e9c28a5e3a9d0bedbb89f5fdfb08ea9540f4b2c1e5d9c34451acfb9fa2f2f` |
| `feedback_light_compact_2x.png` | `0x7f0ba8c3d40ddafd` | `96dfef57f89bf0f78ca154c33c963bea6688fa47d3a0c9fd9dd6770668153844` |
| `feedback_dark_1x.png` | `0xa43635d3a688995e` | `989ab12f249376af5db2d71c40cf399e620f836bc2a4330c139711fd23b03ac9` |
| `feedback_dark_2x.png` | `0x96376dee7ac31fd5` | `050a30d3f389496480a875ee0f16b3147dff1b85b56fd5968bfc03da91cc55e8` |
| `feedback_dark_compact_1x.png` | `0x312c9a17228e8b1e` | `2425ab0d1f87c0b9a752884625ac81cea73b60f771b510cce87c865c3f005393` |
| `feedback_dark_compact_2x.png` | `0xf02e9f225e6612d5` | `fb313c0cd6f494bd519a453a6f1d1525b46ac998f611d4942c1dc6e29d484671` |

## Invariant added

`feedback_tests::bounds_checks()` runs layout at 1×/2× and comfortable/compact and
asserts:

- alert/callout title + body are inside the card;
- alert actions are inside the card and do not overlap the body;
- empty/error title/body/action are inside the card and do not overlap;
- empty body/action and error details/retry do not overlap;
- title/body line boxes meet minimum heights;
- progress head/track, stat label/value/delta, kbd and status-dot label are
  inside their components.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter feedback` | PASS |
| `ui-test --llvm --filter feedback` | PASS |
| `ui-test --llvm --filter feedback --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter kit` | PASS |
| `ui-test --tcc --filter design` | PASS |
| `ui-test --tcc --filter controls` | PASS |
| `ui-test --tcc --filter table` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `ui-catalog.sh --check` | PASS |
| `ui-lint` / `--fixtures` | PASS, 0 findings |
| `ui-api-index --check` | PASS, 476 declarations |
| `ui-gen-theme.sh --check` | PASS |
| `ui-gen-design.sh --check` | PASS |

## Limitations

No new components or tokens. The existing P4.10 limitations remain: native GTK
routing pending, Alert uses a text `Dismiss`, indeterminate progress motion is
deterministic fill translation, and P4.11/P4.12 have not started.

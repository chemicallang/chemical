# P4.10 — feedback and status components

**State:** done (documented limitations) · **Date:** 2026-12-02
**Branch:** `feature/ui-v1` · **Base:** P4.8 `9fd4d32fb`
**Follow-up:** P4.10b fixed feedback card clipping — see [`P4.10b/REPORT.md`](../P4.10b/REPORT.md)

## Feedback matrix

| component | implemented | verification |
|---|---|---|
| `Alert` | tones Neutral/Info/Success/Warning/Danger, Soft/Outline, Sm/Md/Lg, icon, title/body, action + dismiss commands, `Role.Alert`, tone-driven polite/assertive live region | builder + action/close command tests; gallery all tones/variants |
| `Callout` | tones, Soft/Outline, sizes, icon, title/body, `Role.Status`, live region | builder semantics; gallery info/warning |
| `ProgressBar` | determinate clamped value/max, value label, indeterminate 32% animated fill, tone, height, `Role.ProgressBar` + busy/value semantics, reduced-motion stops motion | value clamp/40%, indeterminate busy/value, animation tests |
| `Spinner` | size, label, tone, optional rotation, `Role.ProgressBar` busy/indeterminate; reduced-motion static | semantics + reduced-motion animation tests |
| `Skeleton` | static or animated opacity pulse, width/height/radius, `Role.ProgressBar` busy; reduced-motion static | static/animated/reduced-motion tests |
| `EmptyState` | icon, title, body, optional primary action, `Role.Status` | builder semantics + action command |
| `ErrorState` | error icon, title/body/details, optional retry, `Role.Alert` assertive live region | builder semantics; gallery error/retry |
| `Stat` | label/value/delta, positive/negative/neutral delta tone, Sm/Md/Lg, `Role.Status` value/description | builder semantics; gallery positive/negative/neutral |
| `Kbd` | token keycap with code text, `Role.Text` | builder semantics; gallery shortcut |
| `StatusDot` | tone dot, optional label/pulse, `Role.Status`, tone live region; reduced-motion static | builder semantics; gallery success/warning/danger |
| `InlineCode` | existing `Code` component covers inline code; no duplicate public spelling added | catalog `Code` remains |

No new color/spacing/type tokens were added; all visuals use existing tokens.
No charts, forms/pickers, or native menus were added.

## Catalog / examples

Catalog grew from 54 to **63 components** (`Alert`, `Callout`, `ProgressBar`,
`Spinner`, `EmptyState`, `ErrorState`, `Stat`, `Kbd`, `StatusDot`; `Skeleton`
updated for static/animated). `ui-catalog --check` is green, including
generated `generated_catalog.ch`, `catalog.json`, `catalog.generated.md`, `llms.txt`, and
the UI skill. `catalog_snippets.ch` compiles the new examples.

## Gallery

8 feedback goldens at light/dark, comfortable/compact, 1×/2×. They show all
tones/variants, determinate + indeterminate progress, spinner, static/animated
skeleton, positive/negative/neutral stats, Kbd, status dots, empty and error
states. All were inspected; progress labels and stats/keyboard rows were adjusted
to remove clipping/overlap.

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

Full 72-image SHA list: `gallery-sha256-all.txt`.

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
| `ui-catalog.sh --check` | PASS, 63 components |
| `ui-lint` | PASS, 0 findings |
| `ui-lint --fixtures` | PASS |
| `ui-api-index --check` | PASS, 476 declarations |
| `ui-gen-theme.sh --check` | PASS |
| `ui-gen-design.sh --check` | PASS |

## Limitations / follow-ups

- Native GTK command routing remains pending; alert/callout actions are commands
  only.
- `Alert` uses a visible `Dismiss` text button rather than an icon-only close.
- `ProgressBar` indeterminate motion is a deterministic token-free fill
  translation; reduced motion stops it.
- `Skeleton`/`Spinner` animation is a visual pulse/rotation only; no host
  animation clock was added.
- No InlineCode duplicate: `Code` already covers inline code.
- No charts (P4.12), forms/pickers (P4.9), or native menus were started.

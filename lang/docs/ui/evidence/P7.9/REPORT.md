# P7.9 — publish `chemicallang/ui-examples`

**Status:** private repo created and pushed. **Date:** 2026-12-03.

- Repository: https://github.com/chemicallang/ui-examples
- Visibility: **private** (public promotion remains P8.1)
- Branch: `main`
- Initial commit: `051056c`; current HEAD: `54f38e6` (nested `lang/examples` layout)
- Contents: Settings, Analytics Dashboard, Chat, Media Library; per-app
  `app/`, `bench/`, `README.md`, `bench.json`, screenshots; root `README.md`,
  `BENCHMARKS.md`, `MACHINE.md`, `SCREENSHOTS.md`, `LICENSE`, `.gitignore`.
- Build model: the apps live at `lang/examples/ui_*` and import the first-party
  UI packages from a matching Chemical checkout; clone/place this repo at
  `lang/examples` of Chemical, build `Compiler`/`TCCCompiler`, then run the
  commands in the root README.
- Verification: repository view confirms private/main; no build artifacts or
  absolute host paths are committed; 44 deterministic screenshots and measured
  `bench.json` files are included.
- No public announcement or release claim is made. Windows/macOS host work and
  P8.1 release audit remain open.

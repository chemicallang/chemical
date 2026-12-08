# P8.2a — Linux bundles, assets and installed-path resolution

**State:** done (Linux `.deb` + portable `.tar.gz` slice; committed `0d7ffb114` tag `ui-P8.2a`)
**Date:** 2026-12-08 · **Branch:** `main` · **Base:** P7.8b
**Scope:** four UI example apps — Settings, Analytics Dashboard, Chat, Media
Library. Not committed by the subagent.

> This packet slice does **not** claim AppImage, Windows MSI/MSIX, macOS
> `.app`/notarization, WASM packaging, or `chemical new --ui`. Those remain
> separate P8.2a host slices / P8.2b work.

## Delivered

- `lang/libs/ui_assets/` — typed asset resolver (`resolve`, `env_root`,
  `trace_enabled`, `AssetError`), executable-relative/install-prefix lookup,
  explicit dev-only fallback, relative-name validation.
- `lang/examples/ui_media/chemical.mod` + `src/media.ch` — cover paths now go
  through `ui_assets::resolve("ui_media", "covers/cover_N.png")`.
- `lang/examples/*/assets/manifest.json` — per-app schema-1 manifest; Media lists
  six covers with size + SHA-256; the other three carry an empty list.
- `scripts/ui-bundle-linux.sh` — TCC build/stage, launcher, `.desktop`, icon,
  license/README, deterministic tar, real `dpkg-deb` package.
- `scripts/ui-bundle-test.sh` — artifact/deb/tar assertions, manifest hash check,
  temp-prefix install, headless runs from unrelated CWDs, missing-asset typed
  fallback, developer-path leak checks.
- `lang/docs/ui/BUNDLES.md`, root examples README and Media README updates.
- `scripts/ui-test.sh` exports `CHEMICAL_UI_ASSETS_DEV=1` because the UI test
  runner executes from the repository root; packaged apps use the launcher root.

## Asset resolution

Order:

1. `$CHEMICAL_UI_ASSETS` (launcher-provided exact root; missing file is typed and
   does not fall back).
2. Executable-relative `<prefix>/usr/share/chemical-ui/<app>/assets` (both
   `usr/lib` and `usr/bin` install shapes) and `<exe-dir>/assets`.
3. `$PWD/lang/examples/<app>/assets` / `$PWD/assets` **only** with
   `CHEMICAL_UI_ASSETS_DEV=1`.

Names are rejected if absolute, contain `..`, empty segments, NUL, `\`, or `:`.
A missing asset returns `AssetError.Missing`; Media passes the empty name to the
normal image path, which shows the placeholder and records
`ErrorCode.InvalidArgument`. `CHEMICAL_UI_ASSETS_TRACE=1` emits
`ui_assets: resolved …` / `ui_assets: missing …` stderr lines for evidence.

## Bundles (TCC, version 0.6.0, amd64)

| app | binary | `.deb` bytes / SHA-256 | `.tar.gz` bytes / SHA-256 |
|---|---:|---|---|
| Settings | 4,948,588 | 891,312 / `14e977893b00483d6e9c960bccf11e85ce083f2cca6063c47f30244513963c29` | 1,255,907 / `99a943c39f4b060ac1365d043f46222340c3dbec715c8d9ebedae2f1e20a4a97` |
| Dashboard | 5,053,500 | 928,162 / `7f2c0727d09faa4d1e101a613976168d983653ec4cf67f38e9d398ef871b63a1` | 1,306,913 / `dcb5bb0a1d02f3b9618b39a250bc48dbc4227b93944f8f5608117bd4c8151607` |
| Chat | 4,966,204 | 894,906 / `51d3213c3e9b716326cb56ebe1f3df1f6cf857922369a39f135a65e15e810490` | 1,262,091 / `493869e8b4ff726e8fb983ea95b85c086ece35a1361cb9b86acf154e6070b508` |
| Media | 4,969,132 | 912,302 / `a6b399e6c2b486c97a01c82b3b6e60595713e6833a13bbf184eb2d7efef1b5b2` | 1,284,400 / `c3406d71941879c1cf19c0c2f70bd0283f73260812960cdccac9addc1e32d69d` |

Artifacts are in `out/ui-bundles/` (gitignored). The bundle script also writes
`out/ui-bundles/SHA256SUMS`.

Staged layout per app:

```
usr/bin/chemical-ui-<app>
usr/lib/chemical-ui/<module>/<module>_app
usr/share/chemical-ui/<module>/assets/{manifest.json,...}
usr/share/applications/chemical-ui-<app>.desktop
usr/share/icons/hicolor/256x256/apps/chemical-ui-<app>.png
usr/share/doc/chemical-ui-<app>/{LICENSE,README.md,copyright}
```

The launcher resolves its own real path, derives `<prefix>` from
`usr/bin/..`, exports `CHEMICAL_UI_ASSETS=<prefix>/usr/share/chemical-ui/<module>/assets`,
unsets the dev opt-in, and `exec`s `<prefix>/usr/lib/chemical-ui/<module>/<module>_app`.
No build directory or repository path is copied into a bundle. Compiler-embedded
source-file diagnostic strings are rewritten to a neutral same-length
`/opt/chemical-ui...` prefix; runtime behaviour is unchanged.

## Install and run evidence

The acceptance test extracted each `.deb` with `dpkg-deb -x` into a temporary
prefix and ran each launcher from a temp directory outside the repository, with
`CHEMICAL_UI_ASSETS_TRACE=1`:

| app | installed run | relocated tar run | resolved asset root |
|---|---|---|---|
| Settings | rc 0 | rc 0 | no runtime assets |
| Dashboard | rc 0 | rc 0 | no runtime assets |
| Chat | rc 0 | rc 0 | no runtime assets |
| Media | rc 0 | rc 0 | six covers under `<prefix>/usr/share/chemical-ui/ui_media/assets` |

Media's installed run resolved all six covers plus the now-playing cover under
the install prefix. Removing `cover_5.png` from a copy produced
`ui_assets: missing covers/cover_5.png under …` and still exited 0 (visible
placeholder, no crash). Logs are under `logs/`.

## Desktop/icon validation

- `desktop-file-validate` accepted all four `.desktop` entries (logs empty).
- `Exec`/`TryExec` point at the launcher; `Icon` matches the installed PNG.
- Categories: Settings `Settings;`, Dashboard `Office;`, Chat `Network;`,
  Media `AudioVideo;Audio;`.
- Icons are generated from real committed app screenshots (center-cropped
  256×256); Media's icon is 23,399 bytes, all four are valid PNGs.

## Verification

| command | result |
|---|---|
| `scripts/ui-bundle-test.sh --all` | PASS; 4/4 deb+tar, install/run, manifest, desktop, missing asset |
| `ui-test.sh --tcc --filter media` | PASS; 6 image-cache entries, 7 audit scenes |
| `ui-test.sh --tcc --no-build --filter settings` | PASS |
| `ui-test.sh --tcc --no-build --filter dashboard` | PASS |
| `ui-test.sh --tcc --no-build --filter chat` | PASS |
| `ui-test.sh --tcc --no-build --filter media_tour` | PASS; screenshots regenerated with dev asset opt-in |
| `ui-test.sh --llvm --filter media` | PASS; same 6 image-cache entries, 0 audit errors |
| `ui-test.sh --llvm --no-build --filter settings/dashboard/chat` | PASS |
| `scripts/ui-lint.sh` + `--fixtures` | PASS; 0 findings, fixtures green |
| `scripts/ui-api-index.sh --check` | PASS; 486 declarations |
| `scripts/ui-catalog.sh --check` | PASS; 73 components |
| `scripts/ui-gen-theme.sh --check` / `--gen-design --check` | PASS |
| `scripts/ui-verify.sh --packet P8.2a` / `--self-test` | PASS; 101 manifests valid |

Logs are the files in `logs/` plus the top-level `*-tcc.log` files.

## Limits

- Linux x86-64 only; no AppImage/Windows/macOS/WASM artifact or claim.
- Bundles use the TCC/C backend (`TCCCompiler`) at `release_fast`; no LLVM bundle
  claim.
- Dependencies in `DEBIAN/control` are manual (`libc6`, `libgtk-3-0`,
  `libnotify4`), not generated by `dpkg-shlibdeps`.
- Icons are screenshot crops rather than designed brand icons.
- `chemical new --ui` template and update/crash reporting are not part of this
  slice; P8.2b remains open.

# Bundles, assets and installed apps (P8.2a Linux slice)

The four UI examples are real applications, but a development binary launched
from `/tmp` cannot assume the repository working directory. P8.2a adds a small
asset resolver, per-app asset manifests, and relocatable Linux bundles.

> Scope: this slice covers **Linux `.deb` + portable `.tar.gz`**. It does **not**
> claim AppImage, Windows MSI/MSIX, macOS `.app`/notarization, WASM packaging, or
> an update/crash-reporting channel. Those remain P8.2a host slices / P8.2b.

## Asset resolver (`lang/libs/ui_assets`)

Apps resolve bundled assets through `ui_assets::resolve(app, relative_name)`.
The returned path is owned; a failure is a typed `AssetError`, never a crash.

Resolution order:

1. `$CHEMICAL_UI_ASSETS` — exact asset root, normally set by the packaged
   launcher. A missing file under this root is a typed error (no fallback).
2. Executable-relative install roots:
   - `<prefix>/usr/share/chemical-ui/<app>/assets` (binary in `usr/lib`)
   - `<prefix>/usr/share/chemical-ui/<app>/assets` (binary in `usr/bin`)
   - `<exe-dir>/assets` (portable beside-binary)
3. **Explicit dev fallback only**: when `CHEMICAL_UI_ASSETS_DEV=1`, try
   `$PWD/lang/examples/<app>/assets` and `$PWD/assets`.

Installed output never embeds a developer absolute path. The bundle script
rewrites any compiler-embedded source-path diagnostics to a neutral same-length
prefix (`/opt/chemical-ui...`) so panic locations do not leak the build tree;
runtime behaviour is unchanged.

Asset names are validated as relative paths: absolute paths, `..`, empty
segments, NUL, `\`, and `:` are rejected. `scripts/ui-test.sh` sets
`CHEMICAL_UI_ASSETS_DEV=1` because tests run from the repository root; packaged
apps use the launcher-provided `CHEMICAL_UI_ASSETS`.

### Manifest

Each app has `assets/manifest.json`:

```json
{
  "schema": 1,
  "app": "ui_media",
  "assets": [
    { "name": "covers/cover_0.png", "size": 49348, "sha256": "..." }
  ]
}
```

Apps with no runtime assets (`settings`, `dashboard`, `chat`) still carry an
empty manifest so packaging and validation are uniform. Media lists its six
covers; the bundle script refuses to stage an unlisted, missing, wrong-size, or
wrong-hash asset.

Media cover loads go through the resolver; a missing cover becomes the normal
image placeholder and records `ErrorCode.InvalidArgument` in the view, with an
optional `CHEMICAL_UI_ASSETS_TRACE=1` stderr line for tests/debugging.

## Bundles

```bash
scripts/ui-bundle-linux.sh --all
scripts/ui-bundle-linux.sh --app media
scripts/ui-bundle-linux.sh --app media --no-build --out /tmp/ui-bundles
scripts/ui-bundle-test.sh --all
```

Staged layout (deterministic under `<out>/stage/<app>`):

```
usr/bin/chemical-ui-<app>                          launcher; sets CHEMICAL_UI_ASSETS
usr/lib/chemical-ui/<module>/<module>_app          TCC native binary
usr/share/chemical-ui/<module>/assets/             manifest + assets
usr/share/applications/chemical-ui-<app>.desktop
usr/share/icons/hicolor/256x256/apps/chemical-ui-<app>.png
usr/share/doc/chemical-ui-<app>/{LICENSE,README.md,copyright}
```

Artifacts per app:

```
chemical-ui-<app>_<version>_<arch>.deb
chemical-ui-<app>-<version>-linux-<arch>.tar.gz
```

The launcher resolves its own path (`readlink -f`), derives the install prefix,
exports the asset root, and `exec`s the binary. The package can be extracted
anywhere (tar) or installed under `/usr` via the `.deb`; no CWD or repository
path is required. `--no-build` reuses cached TCC binaries; `--app`, `--all`,
`--out`, and typed failures are supported.

## Test

`scripts/ui-bundle-test.sh` builds/stages/installs the bundles and asserts:

- `.tar.gz` and `.deb` contents, control fields, and no AppImage claim;
- installed manifest sizes and SHA-256 values;
- `.desktop` validation (or key parsing), executable launcher, PNG icon;
- headless run from a directory unrelated to the repository, for both a
  `.deb`-extracted prefix and a relocated tar prefix;
- Media resolves all six covers under the installed prefix (trace evidence);
- a deliberately missing cover is a typed trace + placeholder, exit 0;
- no repository/developer absolute path in installed files, binary strings, or
  the run log.

Logs are written under `--log-dir` (default `out/ui-bundle-test-logs/`).

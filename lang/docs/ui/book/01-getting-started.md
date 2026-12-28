# 1. Getting started

This chapter is executable: the commands below were run for P7.7 and their logs
are in [`../evidence/P7.7/`](../evidence/P7.7/REPORT.md). Replace paths only if
your checkout/compiler location differs.

## 1.1 Prerequisites

- Linux (native host: GTK3/X11/Wayland) or Windows 10/11 x64 (native host: Win32);
  headless works without a display.
- A C++20 toolchain, CMake, and the repository's `scripts/setup.sh` dependencies.
  On Windows use `scripts/setup.ps1 -WithLlvm` + `scripts/build.ps1` (MSVC,
  prebuilt LLVM; see [`../WINDOWS_HANDOFF.md`](../WINDOWS_HANDOFF.md)).
- GTK3 development packages only if you want to run the real Linux window.
  Headless builds/tests do not need a display.
- Python 3 for the check/eval/MCP helper scripts (standard library only; use
  `python` on Windows, not the Store `python3` alias).

The compiler binaries used by the examples live at
`cmake-build-debug/TCCCompiler` and `cmake-build-debug/Compiler`. If they do not
exist, build them first.

## 1.2 Build TCC and LLVM

One-time setup and configure (skip steps you have already done):

```bash
./scripts/setup.sh                 # downloads libtcc + submodules
./scripts/setup.sh --with-llvm     # optional: prebuilt LLVM
./scripts/configure.sh             # or: ./scripts/configure.sh --no-llvm
```

Build both compilers:

```bash
./scripts/build.sh --tcc           # fast-iteration C/TinyCC backend
./scripts/build.sh --llvm          # LLVM/Clang backend (benchmark backend)
```

Verify:

```bash
cmake-build-debug/TCCCompiler -v
cmake-build-debug/Compiler -v
```

The TCC path is fully functional for the same language/semantics/golden suite.
Performance claims are LLVM-only unless a page explicitly says otherwise.

## 1.3 Run a real example app

The four examples are self-contained; see [`lang/examples/README.md`](../../../examples/README.md).
Settings is the smallest:

```bash
cmake-build-debug/TCCCompiler lang/examples/ui_settings/app/chemical.mod \
    -o /tmp/ui_settings_tcc --mode release_fast --no-cache
/tmp/ui_settings_tcc              # native window (GTK3 on Linux, Win32 on Windows)
/tmp/ui_settings_tcc --ui-headless  # one deterministic frame, no window
```

On Windows build UI binaries with the LLVM `Compiler.exe` (`scripts/build.ps1`),
not `TCCCompiler.exe`: TCC-native app linking and `vkCreateInstance` are
currently broken on Windows (see [`../WINDOWS_HANDOFF.md`](../WINDOWS_HANDOFF.md)).

```bash
cmake-build-debug/Compiler lang/examples/ui_settings/app/chemical.mod \
    -o /tmp/ui_settings_llvm --mode release_fast --no-cache
/tmp/ui_settings_llvm
/tmp/ui_settings_llvm --ui-headless
```

Media resolves committed covers through `ui_assets`; development runs use the
explicit dev fallback:

```bash
cmake-build-debug/Compiler lang/examples/ui_media/app/chemical.mod \
    -o /tmp/ui_media_llvm --mode release_fast --no-cache
CHEMICAL_UI_ASSETS_DEV=1 /tmp/ui_media_llvm
CHEMICAL_UI_ASSETS="$(pwd)/lang/examples/ui_media/assets" /tmp/ui_media_llvm --ui-headless
```

The other two apps use the same shape:

```bash
cmake-build-debug/Compiler lang/examples/ui_dashboard/app/chemical.mod \
    -o /tmp/ui_dashboard_llvm --mode release_fast --no-cache
cmake-build-debug/Compiler lang/examples/ui_chat/app/chemical.mod \
    -o /tmp/ui_chat_llvm --mode release_fast --no-cache
/tmp/ui_dashboard_llvm --ui-headless
/tmp/ui_chat_llvm --ui-headless
```

## 1.4 Hello-world UI (real, runnable)

The book ships a minimal app at
[`book/examples/hello`](examples/hello/README.md). Its whole view is:

```chemical
@direct_init
public struct HelloApp { }

impl Application for HelloApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId, UiError> {
        var root = ui_internal::view_root(b)
        var page = b.column(key("hello_page"),
            Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.XL).gap(Space.MD).background(ColorToken.Surface))
        b.child(root, page)
        var title = b.text(key("hello_title"), "Hello, Chemical UI",
            Style.new().height(Dim.Px(44.0f)).text(TextRole.H1).foreground(ColorToken.OnSurface))
        b.child(page, title)
        var card = b.column(key("hello_card"),
            Style.new().width(Dim.Px(280.0f)).padding_all(Space.LG).background(ColorToken.SurfaceRaised).radius(Radius.LG))
        var text = b.text(key("hello_card_text"), "Edit src/main.ch and rebuild.",
            Style.new().text(TextRole.Label).foreground(ColorToken.OnSurface))
        b.child(card, text)
        b.child(page, card)
        return Result.Ok<NodeId, UiError>(root)
    }
    // update / paint / on_close omitted here; see the full file.
}

public func main(argc : int, argv : **char) : int {
    var app = HelloApp{}
    return run(&mut app, argc, argv)
}
```

Build and run it (verified in P7.7):

```bash
cmake-build-debug/TCCCompiler lang/docs/ui/book/examples/hello/chemical.mod \
    -o /tmp/ui_hello_tcc --mode release_fast --no-cache
/tmp/ui_hello_tcc --ui-headless

cmake-build-debug/Compiler lang/docs/ui/book/examples/hello/chemical.mod \
    -o /tmp/ui_hello_llvm --mode release_fast --no-cache
/tmp/ui_hello_llvm --ui-headless
```

Remove `--ui-headless` (and run under a display) for the native window (GTK3 on
Linux, Win32 on Windows; on Windows build with the LLVM `Compiler.exe`). The
`main()` shape is the same as all four examples: build an `Application`, call
`ui_host::run`.

## 1.5 Package a Linux bundle

P8.2a ships Linux `.deb` + portable `.tar.gz` bundles for the four examples:

```bash
scripts/ui-bundle-linux.sh --app settings
scripts/ui-bundle-test.sh --app settings   # extracts/installs and launches it
```

Artifacts land under `out/ui-bundles/`:

```text
chemical-ui-settings_<version>_<arch>.deb
chemical-ui-settings-<version>-linux-<arch>.tar.gz
```

To build all four:

```bash
scripts/ui-bundle-linux.sh --all
scripts/ui-bundle-test.sh --all
```

The launcher sets `CHEMICAL_UI_ASSETS`; installed apps run from an arbitrary
working directory. Windows has a relocatable ZIP + `.cmd` launcher
(`scripts/ui-bundle-windows.ps1`), not MSI/MSIX; AppImage, macOS `.app`, and WASM
packaging are **not** claimed. Details: [`../BUNDLES.md`](../BUNDLES.md) and
[`../WINDOWS_HANDOFF.md`](../WINDOWS_HANDOFF.md).

## 1.6 Run tests and checks

Narrow first, then the relevant suite:

```bash
scripts/ui-test.sh --tcc --filter uitest
scripts/ui-test.sh --tcc --filter kit
scripts/ui-test.sh --llvm --filter media
scripts/ui-test.sh --llvm --filter media --sanitize=address,undefined
```

The `--filter` values used by this book include `uitest`, `kit`, `forms`,
`table`, `charts`, `chat`, `media`, `settings`, `dialog`, `overlays`,
`navigation`, `theme`, `semantics`, `a11y`, `debug`, `cli`, `mcp`, `lint`.

Catalog/API/source checks:

```bash
scripts/ui-catalog.sh --check
scripts/ui-api-index.sh --check
scripts/ui-lint.sh
scripts/ui-verify.sh --self-test
```

Exit codes: `ui-test.sh` returns `0` pass, `1` test/build failure, `2` usage,
`3` blocked (display/sanitizer runtime). A suite that was skipped is not a pass.

On Windows use the PowerShell wrappers with the LLVM compiler:
`scripts/ui-test.ps1 -Compiler llvm -Filter <group>`; GTK-only filters
(`gtk`, `a11y`, `a11y_text`, `system_ime`, `native`, `multiwindow`, `*`) report
`BLOCKED` (exit 3) on Windows. Full local gate:
`scripts/ui-ci-windows.ps1 -Compiler llvm`.

## 1.7 Use `ui_cli` and MCP

Build the debug CLI (cached TCC build):

```bash
scripts/ui-cli.sh build
```

Launch an app with the debug server and wait for discovery/`hello`:

```bash
scripts/ui-cli.sh run /tmp/ui_settings_llvm
```

Attach to an already-running native app (exactly one selector):

```bash
scripts/ui-cli.sh --pid 1234 hello
scripts/ui-cli.sh --pid 1234 tree --json
scripts/ui-cli.sh --pid 1234 find --role button --name Save
scripts/ui-cli.sh --pid 1234 inspect test_id=save
scripts/ui-cli.sh --pid 1234 click test_id=save
scripts/ui-cli.sh --pid 1234 type test_id=name "Ada"
scripts/ui-cli.sh --pid 1234 shot --out /tmp/ui.png
scripts/ui-cli.sh --pid 1234 audit --json
scripts/ui-cli.sh --pid 1234 wait idle --timeout-ms 2000
scripts/ui-cli.sh --pid 1234 shutdown
```

MCP is a real stdio server over the same CLI/socket:

```bash
scripts/ui-cli.sh mcp
python3 scripts/ui-mcp.py --help
python3 scripts/ui-mcp.py --cli lang/tests/ui/build/cli/ui_cli
```

The native hosts (GTK3 on Linux, Win32 on Windows) start the debug server;
headless runs do not. On Windows use `scripts/ui-cli-windows.ps1`,
`scripts/ui-mcp-windows.ps1`, and `scripts/ui-probe-windows.ps1` with an
LLVM-built app. The CLI/MCP contract and the typed `Unsupported` methods are in
[`../AGENT-TOOLS.md`](../AGENT-TOOLS.md), [`../PROTOCOL.md`](../PROTOCOL.md), and
[`../CLI.md`](../CLI.md).

## 1.8 Next steps

- Build a screen: [Cookbook](04-cookbook.md).
- Find a component: [Component gallery index](03-component-gallery.md).
- Diagnose a failure: [Debugging guide](05-debugging.md).
- Change a frozen API: [Migration and versioning](07-migration-versioning.md).
- Full API/behavior contracts: [`../API.md`](../API.md), [`../HOST.md`](../HOST.md),
  [`../PROTOCOL.md`](../PROTOCOL.md).

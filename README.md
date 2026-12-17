<div align="center" style="display:grid;place-items:center;">
<p>
    <a href="https://chemical.qinetik.org/" target="_blank"><img height="220" src="https://raw.githubusercontent.com/chemicallang/chemical/main/lang/assets/Logo.svg?sanitize=true" alt="Chemical logo"></a>
</p>
<h1>The Chemical Programming Language</h1>

[Website](https://chemicallang.com)
| [Docs](https://docs.chemicallang.com)
| [Changelog](https://github.com/chemicallang/chemical/releases)
| [Contributing & compiler design](https://github.com/chemicallang/chemical/blob/main/CONTRIBUTING.md)

</div>

<div align="center" style="display:grid;place-items:center;">

[![Sponsor][SponsorBadge]][SponsorUrl]
[![Patreon][PatreonBadge]][PatreonUrl]
[![Discord][DiscordBadge]][DiscordUrl]
[![X][XBadge]][XUrl]

</div>

## 🚀 Overview

Chemical is an innovative, performant, type-safe, and user-friendly programming language with a low memory footprint. It comes with first-class tooling out of the box, all customizable by developers.

---

> [!IMPORTANT]  
> Chemical is in pre-alpha state, expect breaking changes and do not use in production.

---

## ⚙️ Installation

1. Download & Extract the latest ZIP from the [Releases](https://github.com/chemicallang/chemical/releases) page.
2. Inside the folder, run `./chemical --configure` or `./chemical.exe --configure`
3. Verify by running `chemical --version`

---

## 🌟 Features

- **Easy to Learn:** Master in under a week.
- **Great IDE Support:** LSP with syntax highlighting, completions, diagnostics, and more.
- **Compile-Time Evaluation:** Powerful `comptime` features.
- **Low Memory Footprint:** Tiny executables, no garbage collector.
- **Multiple Backends:** LLVM & C (both fully functional).
- **C Interop:** Translate between C & Chemical.
- **Flexible Build System:** Custom DSL for builds and modules.

---

## 🖥️ Chemical UI (experimental, Linux/headless)

Chemical ships a native UI toolkit (`lang/libs/ui*`): a pure-Chemical core over
thin hosts, a typed token/component kit, a deterministic CPU renderer, a
semantic tree + audit, and a local debug CLI/MCP surface. Four real example apps
exercise forms, 100k-row tables, charts, chat/IME text, images, menus, animation,
themes, and keyboard/a11y.

| App | What it proves | LLVM release (`release_fast`, AMD Ryzen 5 7430U) |
|---|---|---|
| [Settings](lang/examples/ui_settings/README.md) | forms, validation, appearance, dialogs | 2,927,248 B · 70 ms startup · 40,048 KB RSS · frame p99 63,790 µs |
| [Dashboard](lang/examples/ui_dashboard/README.md) | 100k virtualized table, charts, filters | 2,989,064 B · 80 ms · 41,004 KB · 100k scroll update p99 5 µs · chart p99 520 µs |
| [Chat](lang/examples/ui_chat/README.md) | 10k messages, composer/IME path, threads | 2,936,064 B · 60 ms · 40,464 KB · frame p99 60,370 µs |
| [Media Library](lang/examples/ui_media/README.md) | album grid, covers, Canvas visualizer | 2,933,744 B · 70 ms · 40,672 KB · visualizer p99 10 µs |

These are full headless rebuild frames, not damage-only scroll claims. The
numbers come from the committed `bench.json` files and are not invented or
transferred from another machine. Example screenshots are real deterministic
renders, not mock images.

[![Settings example](lang/examples/ui_settings/screenshots/profile_light.png)](lang/examples/ui_settings/screenshots/profile_light.png)

Quick start (build the compiler first; see below):

```bash
cmake-build-debug/Compiler lang/examples/ui_settings/app/chemical.mod \
    -o /tmp/ui_settings --mode release_fast --no-cache
/tmp/ui_settings --ui-headless     # deterministic frame, no window
/tmp/ui_settings                   # Linux GTK3 window

# or the TCC path
cmake-build-debug/TCCCompiler lang/examples/ui_settings/app/chemical.mod \
    -o /tmp/ui_settings_tcc --mode release_fast --no-cache
/tmp/ui_settings_tcc --ui-headless
```

- Read the book: [Getting started](lang/docs/ui/book/01-getting-started.md) ·
  [Architecture](lang/docs/ui/book/02-architecture.md) ·
  [Cookbook](lang/docs/ui/book/04-cookbook.md) ·
  [Agent guide](lang/docs/ui/book/06-agent-guide.md) ·
  [Book index](lang/docs/ui/book/README.md).
- Contracts: [`API.md`](lang/docs/ui/API.md) · [`HOST.md`](lang/docs/ui/HOST.md) ·
  [`PROTOCOL.md`](lang/docs/ui/PROTOCOL.md) · [`CATALOG.md`](lang/docs/ui/CATALOG.md).
- Component pages: [73 generated pages](lang/docs/ui/components/README.md).
- Agent skill: [`.agents/skills/ui/SKILL.md`](.agents/skills/ui/SKILL.md).
- Packaging: [`BUNDLES.md`](lang/docs/ui/BUNDLES.md) (Linux `.deb` + `.tar.gz`);
  AppImage, Windows/macOS/WASM packaging and GPU rendering are **not** claimed.
- Verify docs: `scripts/ui-docs-check.sh --full`.

---

## 📊 Progress & Roadmap

| Component                     | Status         |
|-------------------------------|----------------|
| Lexer, Parser, Sym Res        | ✅              |
| Native Codegen (LLVM)         | ✅              |
| C Translation & TCC JIT       | ✅              |
| Basic Build System            | ✅              |
| Basic Multi-threading         | ✅              |
| Basic LSP                     | ✅              |
| Standard Library & Docs       | 🔄 In Progress |
| Embedded Languages            | 🔄 In Progress |
| Advanced LSP Support          | 🔄 Planned     |
| Memory Management & Safety    | 🔄 Partial     |
| Advanced Build System Support | 🔄 Planned     |
| Comptime Features             | 🔄 Planned     |
| Compiler Plugins              | 🔄 Planned     |
| Mobile & Web Support          | 🔄 Planned     |

---

## 📚 Language Features

These features should give you an idea about features I have worked on

- C-like syntax with structs & namespaces
- Arrays, enums, unions
- Native lambdas (with capture)
- Macros & annotations
- Implicit & explicit casting
- Extension functions (like Kotlin)
- Raw pointers & memory control
- Full constructors & destructors
- Explicit copying (`.copy()` required)
- Comptime support & generics
- Overloading, variants, type aliases
- Trait & impl (Rust-like)
- Name mangling & conflict detection

---

## 🛠️ Build (From Source)

### Quick Start

```bash
# 0. One-time setup (after cloning) — downloads dependencies & submodules
./scripts/setup.sh
# Or with LLVM support:
./scripts/setup.sh --with-llvm

# 1. Configure CMake
./scripts/configure.sh            # (use --no-llvm if you didn't pass --with-llvm to setup)

# 2. Build
./scripts/build.sh --tcc          # TCCCompiler (fast, no LLVM)

# 3. Test
./scripts/test.sh --tcc           # Build & run tests
```

**Interactive TUI:** `./scripts/tui.sh` provides a curses menu to run all scripts, tweak options, and save/load configs.

For detailed instructions covering all platforms, IDEs, and scenarios, see the [Building Chemical](lang/docs/build/BUILDING.md) guide.

### Requirements

- 8–16 GB RAM
- C++20 toolchain
- LLVM (optional, for Compiler target)
- CMake 3.15+

### Scripts

| Script | Purpose |
|--------|---------|
| `scripts/tui.sh` | **Interactive TUI** — curses-based menu to run all scripts, tweak options, save/load configs |
| `scripts/setup.sh` | **One-time setup after cloning:** downloads libtcc, updates submodules, (optionally LLVM with `--with-llvm`) |
| `scripts/configure.sh` | Configure CMake project (use `--no-llvm` to skip LLVM) |
| `scripts/build.sh` | Build targets: `--tcc`, `--llvm`, `--lsp`, `--all` |
| `scripts/test.sh` | Build & run tests: `--tcc`, `--llvm`, `--plugins`, `--no-run`, `--no-build` |

> ⚠️ **`--no-build`**: Skips rebuilding the C++ compiler — changes to `.cpp`/`.h` files are **ignored**.
> Only use when iterating on `.ch` test files without compiler changes.

#### LSP

1. Clone `chemical-vscode` for the VS Code extension.
2. Build the LSP server: `./scripts/build.sh --lsp`
3. Launch the LSP server before launching the extension.

*Open an issue for any build errors.*

---

# 🎯 Vision & Design Goals

## Compiler plugins and language extensions — Scalability

Chemical exists to let you embed complex, domain-specific syntax into the language via compiler plugins. Extensions are first-class: add new syntax and behaviors without touching the core. Tooling (syntax highlighting, editor parsing) must continue to work for extended syntax. Scalability and extensibility are part of Chemical’s DNA.

## Comprehensive features

Real projects frequently need features a language didn’t originally include. Chemical aims to provide the capabilities you actually need while avoiding “syntax pollution.” Powerful, composable abstractions for library authors and power users come with sensible defaults and a gentle learning curve for beginners. The goal: lots of capability, minimal surprise.

## Memory safety — without the cost of simplicity

Long-term, Chemical will promote memory safety while keeping the language simple to use. Safety is a priority but not yet fully enforced — the initial focus is on core functionality and tooling. Once the core is stable, compiler-enforced safety checks will be added progressively; the beta compiler will enforce baseline safety guarantees.

---

## 🤝 Contributing

We welcome all contributions! See [CONTRIBUTING.md](https://github.com/chemicallang/chemical/blob/main/CONTRIBUTING.md) for guidelines.

---

## 📄 License

Chemical compiler is MIT-licensed and will remain open source. Use it freely—credit is appreciated but not required.

---

<!-- Badges -->
[WorkflowBadge]: https://github.com/vlang/v/workflows/CI/badge.svg
[DiscordBadge]: https://img.shields.io/discord/1206227290359337062?label=Discord&logo=discord&logoColor=white
[PatreonBadge]: https://img.shields.io/endpoint.svg?url=https%3A%2F%2Fshieldsio-patreon.vercel.app%2Fapi%3Fusername%3Dwakaztahir%26type%3Dpatrons&style=flat
[SponsorBadge]: https://img.shields.io/github/sponsors/wakaztahir?style=flat&logo=github&logoColor=white
[XBadge]: https://img.shields.io/badge/follow-%40qinetikorg-1DA1F2?logo=x&style=flat&logoColor=white

[WorkflowUrl]: https://github.com/chemicallang/chemical/commits/main
[DiscordUrl]: https://discord.gg/uYU4SV9avu
[PatreonUrl]: https://patreon.com/wakaztahir
[SponsorUrl]: https://github.com/sponsors/wakaztahir
[XUrl]: https://x.com/qinetikorg

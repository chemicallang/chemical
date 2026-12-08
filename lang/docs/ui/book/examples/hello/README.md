# Hello-world UI example

A minimal real Chemical UI application used by
[Getting started](../../01-getting-started.md). It has one column, a heading, body
text, and a token-styled card. It is intentionally small so the docs check can
compile it on both backends.

## Build and run

TCC (fast iteration):

```bash
cmake-build-debug/TCCCompiler lang/docs/ui/book/examples/hello/chemical.mod \
    -o /tmp/ui_hello_tcc --mode release_fast --no-cache --build-dir /tmp/ui_hello_tcc_build
/tmp/ui_hello_tcc --ui-headless
```

LLVM:

```bash
cmake-build-debug/Compiler lang/docs/ui/book/examples/hello/chemical.mod \
    -o /tmp/ui_hello_llvm --mode release_fast --no-cache --build-dir /tmp/ui_hello_llvm_build
/tmp/ui_hello_llvm --ui-headless
```

Remove `--ui-headless` under a display to open the real GTK3 window.

## Files

- `chemical.mod` — application module; imports `std`, `ui`, `ui_kit`, `ui_host`.
- `src/main.ch` — `HelloApp` (`Application` impl) and `main()`.

The app has no assets, network, audio, or native-only code. The same
`Application` shape drives headless tests and the GTK host. See
[Architecture](../../02-architecture.md) for the pipeline and
[Cookbook](../../04-cookbook.md) for real app patterns.

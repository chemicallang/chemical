# P9.8b — Chemical-only SPIR-V shader generator

**State:** done · **Date:** 2026-12-16 · **Base:** `c3c61d24d` ·
**Commit:** `c91656507` · **Tag:** `ui-P9.8b`.

## Outcome

The last non-Chemical implementation source in the UI trees is gone. All ten
GLSL `.vert`/`.frag` files under `lang/libs/ui_gpu/shaders/` were deleted and
replaced by a Chemical-only SPIR-V builder/assembler under
`lang/tools/ui_shader_gen/`. The committed `.spv` binaries, `SHA256SUMS`, and
generated `lang/libs/ui_gpu/src/spirv_embed.ch` are reproduced byte-for-byte:
**no shader bytes, SHA-256 sums, FNV-1a hashes, or tests changed**.

Deleted source files (10 files, 215 lines):

| Source | Lines |
|---|---:|
| `fullscreen.vert` | 13 |
| `fullscreen.frag` | 32 |
| `textured.vert` | 14 |
| `textured.frag` | 15 |
| `rect.vert` | 24 |
| `rect.frag` | 14 |
| `glyph.vert` | 29 |
| `glyph.frag` | 20 |
| `image.vert` | 29 |
| `image.frag` | 25 |
| **Total** | **215** |

Kept generated GPU machine-code artifacts: the ten `*.spv` binaries and
`SHA256SUMS` in `lang/libs/ui_gpu/shaders/`, plus
`lang/libs/ui_gpu/src/spirv_embed.ch` (469 lines). A filesystem scan of
`lang/libs/ui_gpu`, `lang/tests/ui`, and `lang/examples` (excluding `build/`
and `lang/tests/ui_probe`) finds **0** `.c/.h/.cc/.cpp/.rs/.js/.ts/.vert/.frag/
.glsl/.hlsl/.wgsl/.msl/.metal` files and `lang/libs/ui*/chemical.mod` has zero
`link c` entries.

## Generator design

New standalone Chemical application `lang/tools/ui_shader_gen/` (7-line
`chemical.mod` importing `cstd`, `std`, `crypto`; 1,387 source lines total):

- **`src/spirv.ch` (539 lines)** — SPIR-V assembler/builder:
  - named constants for every opcode used (`OP_CAPABILITY`, `OP_ENTRY_POINT`,
    `OP_TYPE_*`, `OP_DECORATE`, `OP_VARIABLE`, `OP_ACCESS_CHAIN`, `OP_LOAD`,
    `OP_STORE`, `OP_COMPOSITE_*`, `OP_EXT_INST`, `OP_PHI`, `OP_SELECTION_MERGE`,
    `OP_BRANCH*`, `OP_RETURN`, ...), capabilities, execution models/modes,
    memory model, storage classes, decorations, BuiltIn values, image dim/format,
    GLSL.std.450 extended instruction numbers, and named IEEE-754 F32 bit
    constants (`F32_ZERO`, `F32_HALF`, `F32_ONE`, `F32_TWO`, `F32_NEG_ONE`);
  - `SpvModule` struct with a `vector<u32>` word stream, header constructor
    (`SPV_MAGIC`, version 1.3, glslang/Shaderc generator word, bound, schema),
    generic `emit`/`emit_empty`/prefixed/tail emitters, UTF-8 literal-string
    word encoder (`OpEntryPoint`/`OpExtInstImport`), and typed semantic methods
    for every instruction class used (capabilities, entry points, execution
    modes, decorations, bindings, descriptor sets, locations, member
    BuiltIn/Offset decorations, void/bool/int/float/vector/image/sampled-image/
    array/struct/pointer/function types, constants/composites, functions,
    labels, variables, access chains, loads/stores, vector shuffle,
    composite construct/extract, implicit-lod sample, SToF conversion, FSub/
    FMul/FDiv, vector-times-scalar, select, FOrdLessThan, shift-left-logical,
    bitwise-and, GLSL FClamp/FMix/Fma, phi/selection-merge/branch/branch-
    conditional/return);
  - little-endian byte serialization, FNV-1a, `crypto::sha256` hex helper, and
    `fopen`/`fwrite`/`fclose` output helper.
- **`src/shaders.ch` (674 lines)** — ten documented builder functions
  (`build_fullscreen_{vert,frag}`, `build_textured_{vert,frag}`,
  `build_rect_{vert,frag}`, `build_glyph_{vert,frag}`, `build_image_{vert,frag}`),
  557 explicit `m.*` builder calls. They declare the exact entry points,
  interfaces, locations, descriptor-set/binding decorations, push-constant
  blocks, types, constants, control flow (`OpSelectionMerge`/`OpPhi` for the
  four-quadrant fragment shader), math, texture sampling, and stores. The
  instruction stream uses named opcodes/operands and readable typed methods
  rather than opaque hex blobs; only numeric SSA ids/words remain, matching the
  committed compiler output exactly.
- **`src/main.ch` (167 lines)** — builds all ten modules, computes SHA-256 and
  FNV-1a, writes the ten `.spv` files plus `SHA256SUMS`, renders
  `spirv_embed.ch` with the exact committed header/constants/word wrapping, and
  prints per-shader bytes/SHA-256/FNV-1a. CLI:
  `ui_shader_gen <shader-dir> <spirv-embed-path>`.

## Rebuild / hash comparison

`scripts/ui-gpu-shaders.sh --check` compiles the Chemical generator with the
available `TCCCompiler`/`Compiler` into a temporary build dir, runs it into a
temporary output dir, and byte-compares every `.spv`, `SHA256SUMS`, and
`spirv_embed.ch` against the committed files. `--update` writes the same
generator output into the tree (via a temp dir) and is idempotent here: it
produced zero diffs. With no compiler in `PATH`/build dirs, `--check` still
verifies committed `.spv` against `SHA256SUMS` and parses `spirv_embed.ch` to
verify bytes/word counts/FNV-1a/all words match the binaries. Optional
`spirv-val --target-env vulkan1.1` validation ran on this host (NDK tools were
present) and passed; `glslc`/GLSL tooling is never consulted.

Exact preserved outputs:

| Shader | Bytes | Words | FNV-1a | SHA-256 |
|---|---:|---:|---|---|
| `fullscreen.vert.spv` | 916 | 229 | `0x931e1ed5` | `1b15a50cf013dd74b1b4ff5c14349afdd3cac5ac995fc7d49df9a7d6cda9924e` |
| `fullscreen.frag.spv` | 1108 | 277 | `0xd3f263bc` | `9758258e0832a84ac04ae377075d7b018467ff9647587691cea7ceec7c2566c7` |
| `textured.vert.spv` | 916 | 229 | `0x931e1ed5` | `1b15a50cf013dd74b1b4ff5c14349afdd3cac5ac995fc7d49df9a7d6cda9924e` |
| `textured.frag.spv` | 476 | 119 | `0xb5d9dcd9` | `99d1a014c5306de966a67bcf7efac9993dfe6b8063def527c1dd0d3ce2d54c10` |
| `rect.vert.spv` | 1104 | 276 | `0x14ecb52c` | `58b9e48c14f4e2fc57d3c2feb2cb702e7c7de7980ca21a6a0bf6e67c80d5b60c` |
| `rect.frag.spv` | 312 | 78 | `0xa7d9b0f9` | `b577f9f6579a45871c0657aa68742e78fff4d20b63a657410f814bae9ef287e8` |
| `glyph.vert.spv` | 1336 | 334 | `0x37ef99c1` | `4a9574bbd57141b584b9204323900e2884fba8941aa1348fbf7bbdbc64fdc388` |
| `glyph.frag.spv` | 960 | 240 | `0xc07c58a9` | `b4cff63255f48469eea767e6a6ba82b2f238348e4e455ab337c6aa08239e7c36` |
| `image.vert.spv` | 1324 | 331 | `0x290c8ae1` | `5dddd6c8fae47edb781c9fad8b97934aaa8c4871575281b3abb4ca3d15a82fd8` |
| `image.frag.spv` | 1064 | 266 | `0xafdd1e22` | `6da8104b732d69ab2527b03c4a9600e52e58abe73a86106122701db2c36adf05` |

## Audit gate extension

`scripts/ui-chemical-only.sh` now also rejects shader-language source
extensions: `.glsl`, `.vert`, `.frag`, `.geom`, `.tesc`, `.tese`, `.comp`,
`.hlsl`, `.wgsl`, `.msl`, `.metal`, `.shader` alongside the existing
C/C++/Rust/JS/TS/etc. list. Generated `.spv` stays allowed and the PASS line
says so explicitly. `--self-test` proves clean passes, generated `.spv`
passes, and `.c`, `link c`, `.js`, `.vert`, and `.glsl` are rejected. The
existing `ui-verify --self-test`, `ui-docs-check --full`, and CI `contracts`
job paths exercise it; the CI contracts job now also runs
`scripts/ui-gpu-shaders.sh --check`.

## Tests

| Command | Result | Log |
|---|---|---|
| `scripts/ui-gpu-shaders.sh --check` (TCCCompiler generator build) | PASS, exact rebuild match | `logs/shaders-check.log` |
| `CHEMICAL_COMPILER=$PWD/cmake-build-debug/Compiler scripts/ui-gpu-shaders.sh --check` | PASS, exact rebuild match with LLVM Compiler | `logs/shaders-check-llvm.log` |
| `scripts/ui-gpu-shaders.sh --update` | PASS, idempotent (no committed byte changed) | `logs/shaders-update.log` |
| no-compiler fallback (`PATH=/usr/bin:/bin`, fake checkout root) | PASS, hash + embed consistency check | `logs/shaders-fallback.log` |
| `scripts/ui-chemical-only.sh` | PASS (18 UI trees, 0 forbidden files, 0 link c) | `logs/gate.log` |
| `scripts/ui-chemical-only.sh --self-test` | PASS (clean/`.spv` accepted; `.c`, link c, `.js`, `.vert`, `.glsl` rejected) | `logs/gate-selftest.log` |
| focused GPU filters `pipeline`, `texture`, `quad`, `gpu_glyph`, `gpu_image`, `gpu` on TCC | all six PASS | `logs/gpu-tcc.log` |
| same six focused GPU filters on LLVM | all six PASS (LLVM rebuilt normally with `Compiler`) | `logs/gpu-llvm.log` |
| same six focused GPU filters on LLVM ASAN+UBSAN (`ASAN_OPTIONS=detect_leaks=0`, built with `--sanitize=address,undefined`) | all six PASS | `logs/gpu-asan.log` |
| `scripts/ui-lint.sh` | PASS (0 findings; 31/31 whitelisted) | `logs/lint.log` |
| `scripts/ui-api-index.sh --check` | PASS (579 declarations; baseline line numbers refreshed for the API.md text edit) | `logs/api.log` |
| `scripts/ui-catalog.sh --check` | PASS (73 components, 78 files) | `logs/catalog.log` |
| `scripts/ui-docs-check.sh --full` | PASS (includes catalog/API/lint/verify self-test) | `logs/docs.log` |
| `scripts/ui-verify.sh --self-test` | PASS (bad red, good green, 146 manifests valid, Chemical-only gate) | `logs/verify.log` |
| `scripts/ui-ci-check.sh --check` | PASS (workflow, commands/flags, action pins, flake policy) | `logs/ci.log` |

No shader hash, golden, test, budget, or compiler behavior was changed. The
`*.spv` files and `spirv_embed.ch` remain byte-identical to the base commit;
the shader tests still assert the same bytes/FNV-1a values.

## Limits

- The Chemical generator is a readable SPIR-V builder/assembler for this ten
  module set, not a general GLSL compiler. Any future shader change is authored
  in the Chemical builder and pinned by `scripts/ui-gpu-shaders.sh --update`
  plus the existing tests; the hashes are meant to catch accidental drift.
- Without a compiler, `--check` verifies pinned `.spv` SHA-256 sums and checks
  `spirv_embed.ch` contents against the `.spv` binaries, but cannot prove the
  generator reproduces the bytes. With a compiler (normal CI/developer path
  here), it rebuilds and byte-compares all outputs.
- Optional `spirv-val` validation only runs when installed; it is not required
  for `--update`/`--check`.
- `lang/tests/ui_probe` research probes remain deliberately excluded from the
  UI audit gate; they are not linked into UI libraries/tests.
- P3.11 remains **review** for the broader UI renderer/parity/device-loss/
  benchmark scope; this packet only completes the shader-source/audit part.

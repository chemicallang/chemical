# 7. Migration and versioning

This chapter turns the contract in [`../API.md`](../API.md) §13 into a concrete
process. It does not replace that section; if they disagree, `API.md` wins and
the amendment must be recorded there.

## 7.1 Current version and scope

- Code constant: `public const API_VERSION : u32 = 1` in
  [`../../../libs/ui/src/version.ch`](../../../libs/ui/src/version.ch).
- Contract text: package version starts at `1.0.0`; `ui::API_VERSION = 1`
  ([`../API.md`](../API.md) §13).
- This book describes the frozen **v1 CPU/headless/Linux-GTK3 and Windows Win32**
  surface (Windows Win32 verified locally on Windows 11 x64; see
  [`../WINDOWS_HANDOFF.md`](../WINDOWS_HANDOFF.md)). It does not claim a tagged
  release, macOS/WASM host, full GPU renderer/presenter parity,
  MSI/MSIX/AppImage packaging, or a passed P8.1 release gate.
- Generated API index: [`../ui_api_index.json`](../ui_api_index.json) is the
  machine-checked freeze. `scripts/ui-api-index.sh --check` fails on a removed/
  renamed symbol, changed signature/default, or changed `Props`/slot.

## 7.2 Additive vs breaking

**Additive (minor release)** is allowed only when the API index diff is additive
and existing construction/defaults remain compatible:

- a new method with a default/compatible receiver;
- a new component or a new optional `Props` field with a default;
- a new protocol method that clients can ignore;
- a new semantic role/state that existing consumers can ignore;
- a new catalog page/golden.

**Breaking (major release, e.g. `ui2`, or an explicit parent-approved amendment)**
includes:

- removing/renaming a public symbol, `Props` field, slot, enum member, or
  protocol method;
- changing a default value or the meaning of an existing field;
- changing layout/input/semantics behavior in a way that invalidates existing
  goldens/tests without an approved visual review;
- adding a required `Application` method (use an optional companion interface or
  a default method where the language supports it);
- changing `UiError` matching in a way that breaks exhaustive matches (prefer
  `ErrorCode` + `Other` + detail code for new expected failures).

Rules:

1. Freeze applies to package names, `Application`, `ViewBuilder`, `Key`/`NodeId`,
   `Style`/tokens, layout semantics §4.2, `UiEvent`/`Payload`, `UiError`,
   component naming/prop conventions, and `ui.debug.v1`.
2. Internal names are prefixed `internal_` or live in `ui::internal`; they are
   not contract.
3. No feature may regress compile time, peak memory, generated-code quality, or
   a benchmark gate. A “small API addition” with a perf regression is rejected.

## 7.3 Breaking-change process

1. **Proposal.** Write the change in the packet manifest/notes and, when it
   changes the contract, add an amendment row to [`../API.md`](../API.md) §14.
   The parent approves or rejects; no silent landing.
2. **Index diff.** Run:
   ```bash
   scripts/ui-api-index.sh --check
   ```
   Inspect the diff. If the script cannot express the change, update the
   extraction/schema first; do not hand-edit the index.
3. **Migration note.** Add a section to this chapter (and the component/page
   doc) with old → new, why, and the exact replacement command/code.
4. **Tests/goldens.** Add or update semantic/geometry/golden tests; regenerate
   only the affected goldens and record the review.
5. **Docs.** Regenerate `catalog.json`, `llms.txt`, `catalog.generated.md`,
   `components/*.md`; update the skill/AGENTS if rules changed; run
   `scripts/ui-docs-check.sh --full`.
6. **Status/evidence.** Record the packet evidence and update `STATUS.md`/
   `STATUS.json` only with real results.
7. **Same major only if additive.** Otherwise create the next major package (for
   example `ui2`) or follow the approved amendment; do not break v1 silently.

## 7.4 Deprecation policy

Chemical supports `@deprecated("use replacement")` on functions/structs. The UI
v1 tree currently has **no** deprecated public UI symbol (verify with
`git grep -n "@deprecated" lang/libs/ui*`).

When deprecating:

1. Mark the old symbol `@deprecated("use X")`; keep it working.
2. Add a note to the generated component page metadata/source and to this
   chapter. (Until the catalog schema carries a `deprecated` field, the
   component page and skill must carry the note; do not fake generated output.)
3. Keep the old symbol for at least one minor release; removal is breaking
   (§7.2).
4. Add a test that the replacement works and, where practical, that the old
   symbol still compiles.
5. Update `API.md` (deprecation is a contract note) and the migration table
   below.

| Deprecated | Replacement | Since | Remove no earlier than |
|---|---|---|---|
| — | — | — | — |

## 7.5 Documentation versioning

- The book is versioned with the source tree; it describes **v1**. When the
  contract changes, update the affected chapter in the same change.
- Canonical contracts are not duplicated here. `API.md`, `HOST.md`,
  `PROTOCOL.md`, `TEXT.md`, `CONTRACTS.md`, `DESIGN.md`, and `GUIDELINES.md`
  remain the normative pages; the book is a task-oriented index.
- Generated component pages/catalog are versioned by their generator
  (`scripts/ui_catalog.py`) and drift-checked:
  ```bash
  scripts/ui-catalog.sh --check
  ```
- Link and command drift is checked:
  ```bash
  scripts/ui-docs-check.sh
  scripts/ui-docs-check.sh --full
  ```
- The book does not claim a published static site. Markdown is the source of
  truth; no site generator is required.

## 7.6 Release checklist stub

The full release gate is [Chapter 8](08-release-checklist.md) and `P8.1`/
`P8.2b` in [`../EXECUTION.md`](../EXECUTION.md). At minimum, a release review
must verify:

- `scripts/ui-api-index.sh --check` (additive diff only, or approved amendment);
- `scripts/ui-catalog.sh --check` and generated docs unchanged or reviewed;
- `scripts/ui-lint.sh` + fixtures clean (or reviewed whitelist);
- full UI suite on TCC + LLVM (and sanitizer/headless where available);
- packet verifier `scripts/ui-verify.sh --self-test`;
- docs check `scripts/ui-docs-check.sh --full`;
- real app screenshots/benchmarks unchanged or re-measured;
- no fake/unsupported host or packaging claim.

This stub is intentionally incomplete until P8.1 runs the release audit.

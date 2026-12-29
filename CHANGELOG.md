# Changelog

All notable changes to Chemical are documented here. This file is part of the
binding proof policy in [`AGENTS.md`](AGENTS.md): **no performance, size,
safety, or comparison claim is listed without a validated same-host receipt**
under `bench/competitive/results/<version>/` and a generated report
(`scripts/bench-prove.sh report` / `gen_report.py --check`). Never paste
unmeasured rival numbers, never include Bend in runtime/RSS/binary-size rows,
and never delete a loss or unavailable-rival note.

**Status of this file (updated 2026-12-29 #3, post v0.6.11 candidate build + final verification + B-22/B-13/B-12a-d/B-21 completion; chemical HEAD `0de8f8341`; supersedes previous current-status wording; earlier summary retained as history):** Release A is a **DRAFT, not released. NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts; no tag/publish.** Latest completed work: v0.6.11 candidate built/verified — version bump 0.6.10→0.6.11 `a9502bf37` (OD-01; tag still pending), candidate pins `0517d792a`, release TCC **3,969,672 B** sha `8831d80a459ab643c9bd0d0478aac3b30679908a373f6723fff5c7a0b7ccd709` (gate PASS, 30,328 B under 4 MB), release LLVM **199,965,096 B** sha `a1892c86c734f6da6cbedbac679144179db6006c893691317d4a7f8a2007734e`, both report `Chemical v0.6.11`; final verification TCC+LLVM safety 284/284, libs 1044/1044, API 4/4, lambda 6/6, plugins 1330/1330, negative 1169/1169, determinism PASS, web typing 60≤124, audits 0/exit0, migration 18/18, deletion-gate 20/20, compat 14/14, UI smoke, size gate PASS; metrics sample **542 ms / 57,668 KiB** (2026-12-29, `docs/memory-safety-v0.6.11-final-verification.md`). Completed: **B-22** `54f477d07` direct local aggregate-lambda-variable call fix + async determinism fixture (residual annotated aggregate lambda param `SymResLinkBody` null-linked crash documented/open); **B-13** PASS WITH DOCUMENTED EXCEPTIONS (65 modules × TCC+LLVM = 130/130 binaries, pthread-only strict disclosure, json/templates unavailable, baseline LLVM absent/TCC-only diff); **B-12a/d** (baseline LLVM v0.6.10 built, compat 13 matched + 1 additive `07_origin_inference_default` both backends, layout/ABI/API/FFI clean, 0 blockers; **B-12b/c exhaustive parity pending**); **B-21** Linux TCC UI 55/55 + LLVM subset 14/14 + lint after `0de8f8341` (Windows-only UI platform-limited). Claim prep: pinned clang-23/Rust 1.100.1 + scoped gate/self-build ready; disk 12 GiB free; preflight **12 pass/2 warn/2 blockers** (powersave governor needs root; load_1m 0.62 >0.5); worktree clean; **0 claim-grade receipts**; host quiescing per owner; C6 unpublished. Remaining blockers: OD-01 tag not done (version bumped v0.6.11; tag pending receipts/sign-off); 0 claim-grade receipts/quiesced-host runs/owner review/C6 unpublished; deletion gate NOT READY/B2 gated; remaining sanitizer gaps (full TSAN negative skipped/LLVM sanitizers not run/harness artifacts); origin target miss accepted; B-12b/c pending; Windows-only UI; residual annotated aggregate-lambda crash; migration tool false positives fixed; origin inference gaps for B2. See latest dated update below; earlier summaries retained as history.

> **Latest current-status update (2026-12-29 #3, post v0.6.11 candidate build + final verification + B-22/B-13/B-12a-d/B-21 completion; chemical HEAD `0de8f8341`; supersedes previous update for current status; earlier dated updates remain history):**
>
> - **Release A remains DRAFT / NOT RELEASED; NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts; no tag/publish.** No report grants release sign-off; no tests/baselines weakened.
> - **v0.6.11 candidate / commits (compiler source unchanged since build; post-build UI/tests/docs only):** `a9502bf37` release version bump 0.6.10→0.6.11 (OD-01 policy; tag pending); `0517d792a` pin Release A v0.6.11 candidate binaries (pins/targets/host-fingerprint/preflight updated); `54f477d07` B-22 fix; `e9bdcfcaa` negative harness parent-dir + refreshed UI API snapshots/unsafe maps; `0de8f8341` B-21 UI fixes/docs (latest HEAD). Release binaries: TCC **3,969,672 B** sha256 `8831d80a459ab643c9bd0d0478aac3b30679908a373f6723fff5c7a0b7ccd709`, LLVM **199,965,096 B** sha256 `a1892c86c734f6da6cbedbac679144179db6006c893691317d4a7f8a2007734e`, both `Chemical v0.6.11`; sizes unchanged; gate PASS (30,328 B under 4 MB); metrics sample **542 ms / 57,668 KiB** (`measured_at` 2026-12-29; source `docs/memory-safety-v0.6.11-final-verification.md`).
> - **v0.6.11 final verification PASS (`docs/memory-safety-v0.6.11-final-verification.md`):** TCC+LLVM safety **284/284**, libs **1044/1044** (new B-22 test), API **4/4**, lambda **6/6**, plugins **1330/1330**, negative **1169/1169** both (LLVM initial 1167/1169 parent-dir harness race fixed/rerun; `e9bdcfcaa` creates parent + refreshes snapshots/maps), determinism gate PASS both, web typing 60≤124, raw/API audits 0/exit0, migration **18/18**, deletion-gate tests **20/20**, compat **14/14** both, UI compile smoke both, size gate PASS.
> - **B-22 COMPLETED (`54f477d07`; `docs/memory-safety-b22-lambda-async-fix.md`):** direct local aggregate-lambda-variable call crash fixed (`needs_this = lamb->isCapturing() && lamb->capture_instance_type != nullptr` in `MIRLowerLambda.cpp`); async closure/async function capture cases added to determinism fixture/gate; probes 9/9, targeted libs 6/6 TCC+LLVM, async determinism gate PASS. Remaining limitation documented/open: explicitly annotated aggregate lambda param inside annotated callable still hits unrelated `SymResLinkBody` null-linked type crash.
> - **B-13 COMPLETED — PASS WITH DOCUMENTED EXCEPTIONS (`docs/memory-safety-b13-zero-runtime-audit.md`):** 65 executable modules × TCC+LLVM = **130/130 binaries**; 130/130 `--allow-pthread` ok=true, forbidden_count 0, forbidden_strings[], unexpected_libs[]; strict rc1 only pre-existing pthread_create/pthread_join from std concurrency (no detach/forbidden runtime/GC/scheduler/RC/unwind); baseline TCC/final same pthread/NEEDED, hello_min byte-identical; 1/66 `json/templates` template fragment unavailable; A1.17 par/simd probes strict rc0 both; baseline pre-A LLVM absent → baseline diff TCC-only, final LLVM standalone.
> - **B-12a/d COMPLETED (`docs/memory-safety-b12-compat-baseline.md`; exploratory audit evidence):** baseline LLVM built from `6d2e95dd6` (Compiler 198,883,176 B sha `7ca21063a86f538673e0fc9cfdaffdd070c8e29dd47a70ce35ad9f10608fcdc`, v0.6.10); TCC+LLVM compat corpus each **13 matched + 1 expected additive `07_origin_inference_default`** (baseline compile rc1→final rc0; 0 other diffs; outputs byte-identical TCC/LLVM); layout/ABI 4 arms identical; API snapshot diff 49 removed-looking (47 A1.23 lifetime-erasure + 2 body-only unsafe wrappers), 274 added (49 counterparts + 225 additive), 271 unsafe markings, baseline raw 276→final 0; FFI/layout unchanged; 0 unexpected blockers; unsafe maps 83 exact/10 order-only, 0 content-stale. **B-12b/c exhaustive parity/repro register pending.**
> - **B-21 COMPLETED (`docs/memory-safety-b21-ui-verification.md` + `docs/memory-safety-b21-ui-fixes.md`):** full Linux TCC UI **55/55 PASS** after `0de8f8341`; LLVM subset **14/14 PASS**; lint PASS (archived ui_probe scratch); fixed table Percent geometry/header containment (`ui_kit/component.ch`), unique chat sidebar test ids (`ui_chat/ui.ch`), reviewed/refreshed stale goldens/fixtures (design/errors/kit/inputs/pickers/forms/patterns) + `ui_goldens/corpus.json`; Windows-only UI modules/scripts/CI platform-limited pending Windows host.
> - **Claim prep / remaining blockers:** pinned clang-23/Rust 1.100.1 + scoped gate/self-build ready; disk 12 GiB free; preflight **12 pass/2 warn/2 blockers** (powersave governor; load_1m 0.62 >0.5); 0 claim-grade receipts; host quiescing per owner; C6 unpublished. Open rows: OD-01 tag pending receipts/sign-off (v0.6.11 bumped, not tagged); claim-grade receipts/quiesced-host runs/owner review/C6; deletion gate NOT READY/B2 gated; B deferred; full TSAN negative skipped/LLVM sanitizers not run/harness timeout artifacts; origin target miss accepted; B-12b/c pending; Windows-only UI; residual annotated aggregate-lambda `SymResLinkBody` crash; migration false positives fixed; origin inference gaps for B2. **Verdict remains NOT certified / NOT signed off / NOT READY TO TAG; DRAFT / NOT RELEASED; 0 claim-grade receipts; no tag/publish.**

> **Prior current-status update (2026-12-29 #2, post UBSan/ASAN/TSAN matrix + pinned-host provisioning/scoped gate/self-build + migration tool fix; chemical `aecbbe409` pushed to origin/main; supersedes previous update for current status; earlier dated updates remain history):**
>
> - **Release A remains DRAFT / NOT RELEASED; NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts; no tag/publish.** No report grants release sign-off; no tests/baselines weakened.
> - **UBSan/sanitizer matrix complete verification-only with documented gaps (`docs/memory-safety-ubsan-matrix.md`):** `ENABLE_UBSAN` default OFF (Debug GCC/Clang TCCCompiler only, `-fsanitize=undefined -fno-sanitize-recover=undefined -fno-omit-frame-pointer`). ASAN+UBSan binary 356,190,736 B sha `19066bbf…3e9e3` links libasan+libubsan: libs **1043/1043**, API **4/4**, safety **282/284** (same two known harness artifacts: env-cleared LeakSanitizer leak + 60 s compile timeout; **0 memory/UB diagnostics**), full negative **1169/1169** (1:23:11), **0 AddressSanitizer/UBSan diagnostics** across all logs. TSAN rebuilt after latest source (2:56.41 incremental; 123,088,288 B sha `a7a4f03a…589894`): **4/4 fresh safety-runner builds exit 0, 0 reports**; negative-runner/libs builds 0 reports; focused fixture expected rc1/`SAFE-MOVE-004`/0 reports; targeted negative **14/14** 0 reports; libs **1043/1043**, API **4/4** 0; full safety **282/284** (26:00, 0 TSAN reports, same two known timeout artifacts); prior LinkSignature/BaseType race not reproduced. **Remaining gaps:** full TSAN negative skipped, LLVM sanitizers not run, harness timeout/leak artifacts remain 282/284, TSAN cannot prove global cleanliness. Release binaries unchanged TCC **3,969,672 B** sha `348073f5…ec82e`, LLVM **199,965,096 B** sha `56ed312f…2b0d8`.
> - **Pinned-host provisioning/scoped gate/self-build implemented (`docs/memory-safety-pinned-host-provisioning.md` + prep):** owner chose provision exact pinned tools (done), quiesce host then run claim-grade, scoped C/clang/Rust/self gate. Rust/Cargo **1.100.1** via rustup (default stable 1.96 untouched); clang-23 **23.1.9** extracted locally from apt.llvm.org resolute packages (no sudo/system; C hello works); pins/targets/host-fingerprint updated with explicit SHA+version fail-closed resolution; `bench-pinned-preflight.sh`/`bench-pinned-run.sh`; fail-closed `bench-prove.sh gate --scope release-a` requires pinned clang-23+Rust 1.100.1 and claim-grade `clbg-kernels`/`micro`/`self-build`, JSON correctness-only (no perf claim), Goose/Goose-evals/UI/Blood/Bend/suites-local out of scope, default `gate --all` unchanged; self-build suite (175-file corpus, dry-run default, cold/warm edit TCC vs LLVM self arm, 10 runs/3 warmups ABBA, CPU pin/load gate, A/A, parity, schema; dry-run pass; exploratory smoke schema valid but busy-host A/A fails honestly; **0 claim-grade receipts**); clean results policy `results/v0.6.11/README.md`; validation 11/11 unit, 32/32 self-test; preflight **10 pass/2 warn/4 blockers** (load ~8–12/powersave/disk <10 GiB/dirty worktree/external processes/version bump/tag pending/perf denied); claim runs pending quiesced host + owner review.
> - **Migration tool fix:** `scripts/migrate-lifetimes.py` masks raw `#universal`/html/css/js/json/globaljs/globalcss/styled/shell blocks opaque; fixes 3 JS/CSS false positives; dry-run `lang/libs/page|components|ui` **71 files, 0 would-migrate, 0 manual-review**; tests **18/18**; committed `aecbbe409`. B2 remains gated/deferred; legacy accepted; deletion gate NOT READY.
> - **Owner decisions:** origin optimization **accepted with target miss recorded** (same-run ratio ~0.95–0.96 not ≤0.85; pre-change improvement −21.8% TCC/−34.3% LLVM; no false claim); B2 gated/deferred; sanitizer done with documented gaps.
> - **Remaining blockers:** OD-01 version bump/tag not done (`0.6.10`, `v0.6.11` pending sign-off); **0 claim-grade receipts/quiesced-host claim runs/owner review/C6 unpublished**; deletion gate NOT READY/B2 gated; remaining sanitizer gaps; origin inference gaps for B2; full UI/Windows-only/LLVM UI subset gaps; direct local aggregate-lambda-variable crash untouched; async closure not in determinism fixture; B-12/B-13 audits. **Verdict remains NOT certified / NOT signed off / NOT READY TO TAG; DRAFT / NOT RELEASED; 0 claim-grade receipts.**

> **Prior current-status update (2026-12-29, owner decisions received + integration fixes committed chemical `ec189f5e7` pushed to origin/main; supersedes previous r3 update for current status; earlier dated updates remain history):** Release A is a **DRAFT, not released. NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts; no tag/publish.** Latest owner decisions (2026-12-29): pinned claim-grade host = **this machine** (fingerprint recorded; prepare/run harness only idle/quiesced; receipts gated on clean run + owner review; core suites C/clang/Rust/self only; no rival provisioning); origin perf **investigate/optimize before release (done; same-run ≤0.85 target gap remains recorded)**; sanitizer **add UBSan and rerun matrix (in progress by another agent; pending until `docs/memory-safety-ubsan-matrix.md` exists/agent finishes — do not claim)**; B2 deletion gate **keep gated/deferred (legacy accepted; no removal evidence/approval now)**; known pre-existing issues **fix all before sign-off** — raw/API checked wrappers + all 279 raw APIs `unsafe func` + 93-lib API audit/unsafe maps + 2 `*_safe` predicates allowlisted, web baseline 13 components typed to 60 ≤ pinned 124 + WEB-BODY-009 docs, strict jobs1-vs-jobsN C/object/binary determinism + gate — implemented/committed `ec189f5e7` (pushed to origin/main). Final integrated suites clean on TCC+LLVM (libs 1043/1043, API 4/4, lambda 5/5, plugins 1330/1330, safety 284/284, negative 1169/1169); raw audit **0 exit 0**; API audit **exit 0 over 93 libs**; feature audit CLEAN 0/2004; migration 18/18; deletion-gate tests 20/20; final release sizes TCC **3,969,672 B** (gate PASS, **30,328 B under 4 MB goal**), LLVM **199,965,096 B**. Remaining blockers: UBSan/TSAN rerun pending; pinned-host claim-grade receipts not yet prepared/run (0 receipts); deletion gate NOT READY/B2 gated; B deferred; C6 unpublished; version bump/tag not done; migration tool 3 false-positive refusals; origin inference gaps for B2; full UI/Windows-only/LLVM UI gap; direct local aggregate-lambda-variable crash untouched; async closure not in determinism fixture. A1.23 implementation + final r3 verification PASS clean on both backends, committed `e96d8c479` (pushed); legacy accepted; no B2 removal; see dated update below; earlier summary retained as history.

> **Latest current-status update (2026-12-29, owner decisions received + integration fixes committed chemical `ec189f5e7` pushed to origin/main; supersedes previous r3 update for current status; earlier dated updates remain history):**
>
> - **Release A remains DRAFT / NOT RELEASED; NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts; no tag/publish.** No report grants release sign-off; no tests/baselines weakened.
> - **Owner decisions received 2026-12-29:** pinned claim-grade host = **this machine** (fingerprint recorded: `wakaztahir`, Linux `7.0.0-48-generic` x86_64, AMD Ryzen 5 7430U with Radeon Graphics, 12 logical CPUs; record fingerprint/prepare/run harness only idle/quiesced; claim-grade receipts gated on clean run + owner review; core suites C/clang/Rust/self only; no rival provisioning); origin perf **investigate/optimize before release (work done; same-run ≤0.85 target gap remains recorded)**; sanitizer **add UBSan and rerun matrix (in progress by another agent; pending until `docs/memory-safety-ubsan-matrix.md` exists/agent finishes — do not claim)**; B2 deletion gate **keep gated/deferred (legacy accepted; no removal evidence/approval now)**; known pre-existing issues **fix all before sign-off** (raw/API add checked wrappers then mark all 279 raw APIs `unsafe func`; expand API audit/unsafe-map to all 93 libs; allowlist 2 `*_safe` predicates no rename; web baseline type 13 components back to ≤124 + sync WEB-BODY-009 docs; strict jobs1-vs-jobsN C/object/binary determinism + gate) — implemented/committed chemical `ec189f5e7` (pushed to origin/main).
> - **New reports (untracked setup docs, 2026-12-29):** `docs/memory-safety-origin-inference-performance.md` (MIRBorrowCheck bitset liveness/O(1) conflict optimization; TCC check ratio 1.2091→0.9586 final / 0.9705 lower-load, compile 0.9796; LLVM check 1.1665→0.9504, compile 1.0037; same-run ≤0.85 NOT met ~10–12 point gap shared startup/std; inferred check vs pre-change explicit baseline −21.8% TCC/−34.3% LLVM; exploratory `claim=false`/`load_ok=false`); `docs/memory-safety-lambda-determinism-fixes.md` (moved-payload lambda fixed, targeted libs 5/5 both backends; deterministic lambda/capture/async/named/for-in counters, inline/type ordering, diagnostic sorting, canonical type identity; `scripts/emit-determinism-test.sh` + `lang/tests/fixtures/emit_determinism/` gate passes jobs1/4/8 C/object/binary TCC+LLVM; direct local aggregate-lambda-variable crash untouched; async closure not in fixture); `docs/memory-safety-b8-audit-fixes.md` (checked wrappers `web::App.handle_request`, `webserve::serve_site`, internal `hydration_check_body_impl`; 7 B8/diagnostics public `unsafe`; `API_SCOPE.tsv` 93 libs, `API_SAFE_NAMED_ALLOWLIST.tsv` 2 predicates, 93 snapshots/unsafe maps); `docs/memory-safety-ui-raw-conversion.md` (272 UI public funcs `unsafe func`, 23 portable checked wrappers, 518+ caller wraps; raw gate 0 exit 0); `docs/memory-safety-plugin-ssr-fixes.md` (4 plugin/SSR failures fixed + relational tests; plugins 1330/1330); `docs/memory-safety-web-typing-fix.md` (WEB-BODY-005 228→60 vs pinned 124; 13 components fixed; WEB-BODY-009 docs synced); `docs/memory-safety-integration-fixes.md` (compiler fixes `MIRDeclEmitter.cpp` early generic declaration/comptime-if forward declaration, `web/app.ch` cast, missing UI unsafe wraps, raster chain tests, hoist helper; integrated verification).
> - **Final integrated verification (chemical `ec189f5e7`):** raw audit **0 exit 0**; API audit **exit 0 over 93 libs** (`RAW_PUBLIC 1666`, `RAW_NONRAW 1103`, `UNSAFE_PUBLIC 1503`, `SAFE_NAMED 0` + 2 allowlisted); 93 unsafe maps; snapshots refreshed; feature audit CLEAN **0/2004**; self-test OK; migration **18/18**; deletion-gate tests **20/20**; TCC libs **1043/1043**, API **4/4**, lambda **5/5**, plugins **1330/1330**, safety **284/284**, negative **1169/1169**; LLVM same all clean (libs 1043, API 4, lambda, plugins 1330, safety, negative 1169); plugins/web typing **60/124**/web-body/UI contract/compile/focused TCC UI filters/determinism PASS; final release sizes TCC **3,969,672 B** (sha256 `348073f56f2d6e3d3af3f735f5b5384c979d5c5c8ebf73b357eee7f3f05ec82e`; gate PASS, **30,328 B under 4 MB goal**, 1,030,328 B under 5 MB ceiling), LLVM **199,965,096 B** (sha256 `56ed312f0c1b5c1781932580cf5b519d5b47c5b793164b99d4d0c599a362b0d8`); metrics refreshed TCC 3,969,672 / stripped 3,969,672 / LLVM 199,965,096 measured true / sample 604 ms / 58,544 KiB / 2026-12-29.
> - **Remaining blockers/gaps:** UBSan matrix + TSAN rerun in progress (not claimed); full TSAN negative/LLVM sanitizers pending UBSan report; pinned-host claim-grade receipts **not yet prepared/run (0 receipts; next track)**; deletion gate **NOT READY/B2 gated/deferred**; B deferred; C6 unpublished; version bump/tag not done (`CMakeLists.txt` `0.6.10`; OD-01 policy `v0.6.11`/`v0.7.0`); migration tool 3 false-positive refusals; origin inference gaps documented for B2; full UI suite/Windows-only UI/LLVM UI subset not rerun in integration; direct local aggregate-lambda-variable crash untouched; async closure not in determinism fixture; origin same-run ≤0.85 target gap remains recorded. **Verdict remains NOT certified / NOT signed off / NOT READY TO TAG; DRAFT / NOT RELEASED.**

> **Prior current-status update (2026-12-29, r3 final verification COMPLETE — A1.23 implementation + final verification PASS clean on both TCC and LLVM; committed chemical `e96d8c479`, pushed to origin/main; supersedes r3 "verification in progress/uncommitted/pending final LLVM negative/r3 report pending" wording; earlier dated updates remain history):**
>
> - **Release A remains DRAFT / NOT RELEASED; NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts; no tag/publish.** No report grants release sign-off; no tests/baselines weakened.
> - **A1.23 implementation + final r3 verification PASS clean on both backends:** report `docs/memory-safety-a1.23-verification-r3.md` complete (2026-12-28 23:40 → 2026-12-29 00:20 +05:00); committed chemical `e96d8c479` (`feat(A1.23): migrate first-party code to origin-only lifetimes`; pushed to origin/main). r2 fixes confirmed: true zero-sized Copy `std::OriginBorrowMarker` in `lang/libs/std/src/phantom.ch` + `string_view.ch` (layout probe `string_view`/`str`/`span`/`mut_span` **16 B**, `OriginBorrowMarker` 0/1); compiler `origin_borrow_view_name` in `AnnotationController.cpp` recognizes `OriginBorrowMarker` (+ resolved linked name); `LinkSignature.cpp` `type_carries_borrow` recognizes borrow-view names (`OriginBorrowMarker`, `span`, `mut_span`, `string_view`, `str`, `FutureHandle`, `Chunk`, `slice_pair`) on `Linked`/`Generic` canonical types, restoring async `FutureHandle` borrow inference; removed incorrect `@from(app_)`/`@from(app)` from `lang/libs/ui_test/src/harness.ch` and `lang/tests/ui/contracts/src/main.ch` (UI apps/contracts compile both backends); API snapshots `lang/docs/safety-sharpen/api/{http,net,std,tls}.txt` regenerated/reviewed (106 insertions/105 deletions; fresh diff **0**); 18 HRTB probes (197 uses) archived to `/var/tmp/chem-legacy-probes-archive/`; audit **CLEAN 0 uses** (1,999 files, self-test OK); migration tests **18/18**; deletion-gate tests **20/20**.
> - **Final r3 release binaries and suites:** release TCC **3,941,000 B** sha256 `6b8d182b7e96499ccd20ed8268472d791ee5526bca7bd0be04a1f386dd30378d`; release LLVM **199,936,424 B** sha256 `4a551911d570099eaf05b77dad348b84cc8054a9e0675aad9f6d2929bd7ea3fc` (release TCC unchanged after LLVM; gate **PASS 3,941,000 / 5,000,000**, **59,000 B under 4 MB goal**). **Full suites clean:** TCC safety **284/284**, libs **1041/1041**, API **4/4**, negative **1169/1169**; LLVM safety **284/284**, libs **1041/1041**, API **4/4**, **full LLVM negative 1169/1169** (13:14.30). Targeted 3-test negative (`neg_future_handle_cannot_return_local_view`, `neg_p25_window_handle_is_not_send`, `neg_p25_webview_handle_is_not_send`) passed **3/3 twice both backends**; compat **14/14 both**; UI apps/contracts compile both; examples **4/4**; strict smoke both; latest read-only `safety-sharpen-metrics.sh` sample **553 ms / 57,380 KiB**; gate PASS.
> - **OD-21 / deletion gate:** A1.23 migration implementation/verification complete; OD-21 authorized migration only. **B2 removal still NOT approved** (OD-19/OD-20/OD-21 removal approvals + `docs/evidence/deletion-gate/lifetimes` missing); deletion gate **NOT READY** despite `zero_legacy_usage` passing 0 uses; legacy lifetime syntax accepted; no B2 removal.
> - **Known gaps:** migration tool 3 false-positive `#universal` JS/template manual refusals (`Sheet.ch:83`, `Surface.ch:315`, `theme.ch:62`; no source corruption); origin-inference microbench r1 exploratory inferred slower than explicit (target fail; `claim=false`); origin inference gaps for variant payloads/`%maybe_runtime`/scope/async fallback (documented for B2); 18 archived HRTB probes await origin-inferred higher-ranked callbacks.
> - **Final audit status — verification blockers reduced, still NOT READY:** **13 open blocker rows remain** (A1.23 implementation/verification complete; B-05 remains open only on deletion-gate removal approvals/evidence). Still **NOT certified / NOT signed off / NOT READY TO TAG** due to **0 claim-grade receipts/pinned host not provisioned** (OD-10 in principle; OD-11 core suites C/clang/Rust/self only); **pre-existing raw/API audits red** (276 raw; API 276 raw + 2 `*_safe`, partial/omitted `universal_cbi`); **deletion gate NOT READY/B2 removal not approved**; **B deferred**; **C6 unpublished**; **sanitizer gaps** (UBSan absent/not run, full TSAN negative skipped, LLVM sanitizers not run, ASAN/TSAN safety 282/284 harness artifacts); **origin micro target fail + inference gaps**; **migration tool 3 false-positive refusals**; **version bump/tag not done** (`CMakeLists.txt` `0.6.10`); **pre-existing known issues** (moved-payload lambda, plugins 1324/1328, stale web baseline, jobs>1 byte-identical check pending).

> **Prior current-status update (2026-12-28, post A1.23 migration implementation — working tree complete/uncommitted pending combined TCC/LLVM verification; supersedes A1.23 "in progress/not started/tooling+agents in progress" and "deletion gate NOT READY 35,630 uses/64 files" wording; earlier dated updates remain history):**
>
> - **Release A remains DRAFT / NOT RELEASED; NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts; no tag/publish.** No report grants release sign-off; no tests/baselines weakened.
> - **A1.23 implementation complete in working tree — UNCOMMITTED, combined verification pending:** consolidated report `docs/memory-safety-migration-report.md`. Strict mode `--deny-legacy-lifetimes` implemented (`SAFE-LIFETIME-001`, default off; legacy syntax remains accepted); `scripts/migrate-lifetimes.py` + 8 golden cases (`lang/tests/migration/lifetimes/**`) + 11 strict negatives + manual-review refusal cases; migration tool tests **18/18** (after `string_view` borrow marker fix from `PhantomData<&char>` to `[0]&char` zero-length array — prior safety-smoke `SAFE-COPY-003` resolved, check passes). **Combined TCC/LLVM full verification is in progress/uncommitted by another agent — results not claimed yet.**
> - **Usage audit clean / deletion gate still NOT READY:** `python3 scripts/feature-usage-audit.py --feature lifetimes --summary` → **CLEAN 0 uses / 0 files** (1,999 files scanned); self-test OK; deletion gate tests **20/20**; migration tool tests **18/18**. Original **35,630 uses / 64 files** accounted for: **44 files migrated** (34 git-tracked libs: std 15 files/173 uses + non-std 19 files/143 uses; 4 git-tracked tests/64 uses; 6 git-ignored `lang/compiled` probes/22 uses incl. 1 false positive); **18 HRTB-only git-ignored probes (197 uses) archived out of repo** to `/var/tmp/chem-legacy-probes-archive/` (`MANIFEST.txt`); **2 exact bench/compat fixtures (35,031 uses) intentionally excluded** (explicit micro baseline 35,000 + frozen compat 06 31; default-excluded, fail-closed allowlisted). Deletion gate dry-run `--feature lifetimes --root .. --dry-run --json` → **exit 1 NOT READY**: `zero_legacy_usage` **passed** (0 uses), `owner_approval` **failed** (OD-19/OD-20/OD-21 removal approvals pending), `evidence_bundle` **failed** (`docs/evidence/deletion-gate/lifetimes` absent). **Legacy accepted; no B2 removal; OD-21 migration-only authorization unchanged.**
> - **Manual-review/follow-ups:** `Surface.borrow_marker` additive public zero-sized field needs API/layout/ABI snapshot review; origin inference gaps for variant payloads (`mut_pair`/`arena_mut`/`compact_mut`, multi-ref `get_disjoint_mut`), `%maybe_runtime` span constructors, conservative scope spawn union; async `FutureHandle<T>` compiler fallback review; `'static` generic-arg review; archived HRTB probes await origin-inferred higher-ranked callback support.
> - **Release-level blockers unchanged:** LLVM release verification is **STALE** relative to latest race fixes `68980ecef`/`d53215fd5` (existing 199,932,328 B measurement/report setup `ca58ac2` predates them; release LLVM rebuild + full verification/negative pending); sanitizer matrix completed verification-only with documented gaps (UBSan absent/not run, full TSAN negative skipped, LLVM sanitizers not run, ASAN/TSAN safety 282/284 harness artifacts); 0 claim-grade receipts / pinned host not provisioned; pre-existing raw/API audits red (276 raw + 2 `*_safe`, partial `universal_cbi`); B deferred; C6 unpublished; version bump/tag not done; pre-existing known issues (plugins 1324/1328, stale web baseline, moved-payload lambda, jobs>1 byte-identical check pending). Current release TCC remains **3,936,904 B** (under 4 MB goal by 63,096 B, gate PASS; OD-15 accepted size class).

> **Prior current-status update (2026-12-28, post sanitizer matrix report `docs/memory-safety-final-sanitizer-matrix.md` setup `308e2a6`, LinkedType atomic publication fix chemical `68980ecef` / report `docs/memory-safety-linkedtype-race-fix.md` setup `5f519f7`, MIR type publication fix chemical `d53215fd5` / report `docs/memory-safety-mir-type-race-fix.md` setup `4f520fc`, metrics refresh, and A1.23 migration start; retained as history, superseded for A1.23 status by the latest update above):**

> **Latest current-status update (2026-12-28, post sanitizer matrix report `docs/memory-safety-final-sanitizer-matrix.md` setup `308e2a6`, LinkedType atomic publication fix chemical `68980ecef` / report `docs/memory-safety-linkedtype-race-fix.md` setup `5f519f7`, MIR type publication fix chemical `d53215fd5` / report `docs/memory-safety-mir-type-race-fix.md` setup `4f520fc`, metrics refresh, and A1.23 migration start; supersedes prior "sanitizer matrix in progress", "A1.23 not started", "release TCC 3,932,808 B", "release LLVM verified/current", and "LLVM verification report current" wording; earlier dated updates remain history):**
>
> - **Release A remains DRAFT / NOT RELEASED; NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts; no tag/publish.** No report grants release sign-off; no tests/baselines weakened.
> - **Sanitizer matrix completed (verification only, report setup `308e2a6`):** ASAN-only build (`ENABLE_ASAN=ON`; **no UBSan flags/runtime**), binary 133,530,208 B sha256 `ea65766e...`; TSAN build 122,518,160 B sha256 `6fad3d8a...`; no source change since frontend race fix at that audit. **ASAN:** libs 1041/1041, API 4/4, safety 282/284 (2 harness artifacts: env-cleared LeakSanitizer exposure on process-lifetime `MIRArena` + `SymResLinkBody` `ReferenceType`; 60 s harness compile timeout on large fixture, standalone clean 1:16), **full negative 1169/1169** (1:10:27), 0 ASAN memory errors; leak detection disabled (`detect_leaks=0`) for suites. **TSAN:** focused repro 0 warnings, libs 1041/1041, API 4/4, safety 282/284 (2 60 s compile timeouts, standalone clean, 0 suite TSAN warnings), targeted negative 14/14; **full TSAN negative skipped**; 3 residual reports at that time in safety-runner build (`LinkedType::linked` write vs `BaseType::canonical` read), since fixed below. **Documented gaps:** UBSan absent/not run; full TSAN negative skipped; LLVM sanitizers not run; ASAN/TSAN safety 282/284 harness artifacts; verification-only/no signoff.
> - **LinkedType atomic publication fix committed chemical `68980ecef` (report setup `5f519f7`):** replaced raw `LinkedType::linked` with pointer-sized `LinkedNodeRef` using C++20 `atomic_ref` acquire/release and implicit pointer conversion across 9 files; all reads/writes route through it. Validation: exact TSAN safety-runner builds 4 fresh runs -> LinkedType race 0/4 (runs 1/2/4 exit 0/0 reports; run 3 exposed unrelated `MIRTypeBuilder` race, fixed below); TSAN focused 0, ASAN focused 0, TSAN targeted negative 14/14, TCC negative 1169/1169, safety 284/284, libs 1041/1041, API 4/4; release size 3,932,808 B unchanged; A/B median +1.69%.
> - **MIR type publication fix committed chemical `d53215fd5` (report setup `4f520fc`):** added `MIRAtomicScalar<bool>` `atomic_ref` wrapper for `MIRTypeRecord::contains_future_handle`/`contains_borrow_view`, and guarded lazy `fat_pointer_type()` with recursive `builder_mtx_` in multi-threaded mode (2 files, +51/-2). Validation: **4/4 fresh exact TSAN safety-runner builds exit 0 with 0 report files** (no `exitcode=0` masking); TSAN focused 0, targeted negative 14/14, ASAN focused 0, TCC negative 1169/1169, safety 284/284, libs 1041/1041, API 4/4; debug MIRTests 5817, CacheTests 363, AllocatorTests OK. Final release TCC **3,936,904 B**, sha256 `2f4081769fda851d04b6381de9e371d02c53696ef4ba819ac7b1b9da69690db9`, gate **PASS 3,936,904 / 5,000,000**; **63,096 B under 4 MB goal**; A/B +1.72%.
> - **LLVM verification is STALE relative to latest race fixes:** release LLVM `Compiler` measurement remains **199,932,328 B** (sha256 `825e5378...ec366`) from report setup `ca58ac2`, but that binary/report predates chemical `68980ecef` and `d53215fd5`; the release LLVM binary has **not** been rebuilt/re-verified after these commits. LLVM build/size + full LLVM verification/negative must be rebuilt and re-run (or marked pending); do not claim the post-fix LLVM binary includes those commits or is final.
> - **`metrics.json` updated:** `release_tcc_compiler_bytes: 3936904`, `release_tcc_compiler_stripped_bytes: 3936904`, sample **518 ms / 58,672 KiB**, `measured_at` 2026-12-28; `release_llvm_compiler_bytes` kept **199932328** measured value with notes that it predates `68980ecef`/`d53215fd5` and rebuild/re-verify is pending; `measurement_source`/`notes` include sanitizer matrix, LinkedType and MIR race-fix reports.
> - **Release TCC / OD-15:** current measured release TCC **3,936,904 B** (under 4 MB goal by **63,096 B**, under 5 MB ceiling by **1,063,096 B**, gate PASS); **OD-15 evidence updated** to current measured 3,936,904 B under the 4 MB goal (accepted size class under 4 MB goal; no new blocker); RELR caveat retained.
> - **A1.23 migration now in progress/uncommitted:** owner authorized A1.23 first-party origin-only migration now while legacy lifetime syntax remains accepted; tooling/strict mode + std/other libs migration agents in progress, **no commits yet; not done**; deletion gate remains **NOT READY**; **B2 removal remains gated/not approved**; all B1/B3–B10 deferred.
> - **Remaining blockers:** LLVM release rebuild + reverify/full LLVM negative after latest race fixes (verification report `ca58ac2` stale); sanitizer documented gaps (UBSan absent/not run, full TSAN negative skipped, LLVM sanitizers not run, ASAN/TSAN safety 282/284 harness artifacts); 0 claim-grade receipts / pinned host not provisioned; pre-existing raw/API audits red (276 raw + 2 `*_safe`, partial `universal_cbi`); deletion gate **NOT READY** / A1.23 in progress; B deferred; C6 unpublished; version bump/tag not done; pre-existing known issues (plugins 1324/1328, stale web baseline, moved-payload lambda, jobs>1 byte-identical check pending).
> - **Final audit:** **13 open blocker rows**; §6.4 item 2/3/6 updated for sanitizer matrix + race fixes + TCC 3,936,904 B; LLVM release verification is **stale relative to `68980ecef`/`d53215fd5`** and requires rebuild/re-run; verdict remains **NOT certified / NOT signed off / NOT READY TO TAG**.

> **Prior current-status update (2026-12-28, post release LLVM build/size + full LLVM verification report setup `ca58ac2`, `docs/memory-safety-final-llvm-release-verification.md`; retained as history; superseded for sanitizer/race-fix/TCC-size/LLVM-staleness/A1.23 current status by the latest update above):**
>
> - **Release A remains DRAFT / NOT RELEASED; NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts; no tag/publish.** Verification report grants no release sign-off; no tests/baselines weakened.
> - **Release LLVM build + size PASS:** release `Compiler` built in `cmake-build-release` (Release, `-DBUILD_COMPILER=ON`, `out/host/bin/llvm-config` LLVM 22.1.8, 242 objects, 0 errors, build **4:55.62**, max RSS **1,148,880 KB**) at **199,932,328 B** (sha256 `825e5378766c50f53d7ca5a0e4a92b04d87bfc27b202faea33fb765e2a2ec366`, ELF64 PIE stripped, RUNPATH `$ORIGIN`, deps only libtcc/libm/libc/ld-linux). **TCC unchanged check PASS:** `TCCCompiler` remains **3,932,808 B** (sha256 `8d9ccd41024c5b4ee4dc7d0b66c74090ae65cb2b3d33dce67918922d1eba4454`).
> - **Full LLVM verification PASS (isolated release runners, controlled `--skip-sequential --jobs 2`):** release LLVM smoke hello rc0 (0.25 s compile, 113,596 KB); **LLVM libs 1041/1041** (6.98 s), **API 4/4**, **LLVM safety 284/284** (6:36.48), **full LLVM negative 1169/1169** (16:11.21, exit 0, 0 failures/no retries). Read-only metrics script reported `release_llvm_compiler_bytes 199932328`; TCC gate PASS. **B-08 and B-10 resolved**; **13 open blocker rows** remain.
> - **`metrics.json` updated:** `release_llvm_compiler_bytes: 199932328`, `release_llvm_compiler_measured: true`, status `built and measured (Release, CMake Source cxx; full LLVM verification passed)`; source/notes include the release LLVM report; TCC fields remain **3,932,808 B / 3,932,808 B / 546 ms / 58,576 KiB**; `--update` metadata caveat still applies.
> - **Release TCC / OD-15 unchanged:** measured **3,932,808 B** (under 4 MB goal by 67,192 B, under 5 MB ceiling by 1,067,192 B, gate PASS); OD-15 accepted size class under 4 MB goal; no new blocker.
> - **Remaining blockers:** **full sanitizer matrix in progress/uncommitted** (full ASAN/UBSAN/TSAN matrix and full LLVM with sanitizers pending — do not claim yet; focused TSAN/ASAN clean only); **0 claim-grade receipts / pinned host not provisioned** (OD-10 approved in principle; OD-11 core suites C/clang/Rust/self only); pre-existing raw-surface **276** / API audit red (**276 + 2 `*_safe`**, partial `universal_cbi`); deletion gate **NOT READY** / **A1.23 not started** (owner authorized migration now, next after sanitizer matrix/Release A verification); all B deferred; C6 unpublished/blocked; pre-existing known issues (plugins **1324/1328**, stale web baseline, moved-payload lambda, jobs>1 byte-identical check pending); version bump/tag not done (OD-01 policy approved `v0.6.11` patch / `v0.7.0` minor).
> - **Final audit:** **13 open blocker rows**; verdict remains **NOT certified / NOT signed off / NOT READY TO TAG**; no tag/publish; DRAFT / NOT RELEASED; 0 claim-grade receipts.

> **Prior current-status update (2026-12-28, post frontend race fix chemical `e29d39995`, report setup `d467d78`; retained as history; superseded for release-LLVM/full-LLVM-negative/blocker-count current status by the latest update above):**
>
> - **Frontend race fix committed chemical `e29d39995` (report `docs/memory-safety-frontend-race-fix.md`, setup `d467d78`; 24 files, 313 insertions/108 deletions; no tests/baselines weakened):** fixed parallel frontend shared-state races in generic master/signature/body publication (`body_linked`, live `instantiations`, `FinalizeBody` on shared master AST nodes), cross-file generic-master linking pass 1, shared mutable `ReferenceType` in `ReferenceOfValue::copy`, and metadata races (non-atomic `has_usage`, top-level `VarInitStatement::type`, redundant `LinkedType::linked` writes, lifetime elision mutation, unlocked MIR source/region/module metadata). Fix locks generic snapshot/publication/signature finalization; serializes generic-master body-link pass 1 (pass 2 + typecheck stay parallel); deep-copies `ReferenceOfValue` `ReferenceType`; atomic usage flag; locked `VarInit` inference/cross-file reads; sequential lifetime-elision prepass; locked MIR metadata/source readers. **Audit B-20 is RESOLVED** and removed from the open blocker list.
> - **Clean validation (final binary):** stress **2000/2000** two-worker compiles 0 anomalies; focused TSAN **0 warnings**; focused ASAN/UBSAN **0 diagnostics**; controlled TCC negative **1169/1169 twice** (4:49/4:53, `--skip-sequential --jobs 2`); TCC safety **284/284**, libs **1041/1041**, API **4/4**; release size gate **PASS**; A/B compile median **+2.08%** within 5% guard.
> - **Release TCC size / OD-15:** final measured release TCC **3,932,808 B** (sha256 `8d9ccd41024c5b4ee4dc7d0b66c74090ae65cb2b3d33dce67918922d1eba4454`; stripped same), **+8,192 B** over prior OD-15 accepted **3,924,616 B**, still **67,192 B under the 4 MB goal** and **1,067,192 B under the 5 MB ceiling**; gate PASS. **OD-15:** accepted size class remains under the 4 MB goal; current measured after the race fix is **3,932,808 B**; recorded transparently in the OD-15 row/evidence with **no new blocker**; caveats retained (RELR, exploratory compile overhead, release LLVM unbuilt/unmeasured).
> - **`metrics.json` refreshed:** release TCC `3932808` B (stripped `3932808`), sample **546 ms / 58,576 KiB** (latest single exploratory sample), `measured_at` **2026-12-28**; `measurement_source`/`notes` record frontend race fix + clean negative verification; release LLVM remains numeric `0` placeholder with `release_llvm_compiler_measured:false` + `release_llvm_compiler_status:"unbuilt/unmeasured"` (do not claim measured yet).
> - **Remaining verification:** release LLVM build/size + full LLVM negative **in progress/uncommitted** (do not claim measured/clean); full sanitizer matrix pending; pinned host not provisioned, **0 claim-grade receipts**; pre-existing raw/API audits red (276 raw + 276/2 `*_safe`, partial/omitted `universal_cbi`); deletion gate **NOT READY**, **A1.23 not started** (next after Release A verification; B2 removal NOT approved); all B deferred; C6 unpublished/blocked (pinned-host core suites only C/clang/Rust/self; Blood/Goose/UI unavailable; no publication); pre-existing known issues: moved-payload lambda, plugins 1324/1328, stale web baseline, jobs>1 emission nondeterminism (race fix reduced frontend nondeterminism, but full jobs>1 byte-identical check still pending).
> - **Final audit:** B-20 removed → **15 open blocker rows**; §6.4 item 2 no longer FAIL on TCC negative but remains **PENDING** on full LLVM negative/pre-A comparison; verdict remains **NOT certified / NOT signed off / NOT READY TO TAG**; no tag/publish; DRAFT/NOT RELEASED; 0 claim-grade receipts.

> **Prior owner-decision update (2026-12-28, owner decision round; superseded for race-fix/B-20/clean-negative/size/metrics/blocker-count current status by the latest update above; retained as history):**
>
> - **Release A remains DRAFT / NOT RELEASED; NOT certified / NOT signed off / NOT READY TO TAG; 0 claim-grade receipts.** Verification gaps remain; no release/tag/publish approval.
> - **OD-15 accepted 2026-12-28:** owner explicitly accepted Release A TCC release compiler **3,924,616 B** (chemical `00789df58`, report `docs/memory-safety-size-reduction.md` setup `475a240`; under 4 MB goal by **75,384 B**, under 5 MB ceiling by **1,075,384 B**; post-M1b **4,837,824 → 3,924,616 B**). Caveats retained: RELR needs glibc >= 2.36 / musl >= 1.2.4 with `-DCHEM_TCC_ENABLE_RELR=OFF` fallback; exploratory compile overhead +3.3% median/+4.4% mean; release LLVM still unbuilt/unmeasured; current-HEAD remeasure pending after external commit `958cd7cac` (acceptance stays 3,924,616 B unless later report measured differs).
> - **OD-13 resolved 2026-12-28:** keep current A1.12 `[no_panic]` behavior in Release A (no new default tightening/rejections); stricter opt-in propagation deferred to B with enumerated rejected shapes/evidence + migration diagnostics.
> - **OD-01 policy approved 2026-12-28:** Release A = **`v0.6.11`** (patch bump from `0.6.10`); next breaking Release B = **`v0.7.0`** (minor bump; **no `v1.0.0`**); pre-A baseline commit `6d2e95dd6` (fresh build reports `v0.6.10-21-g6d2e95dd6`); one release branch; version bump/tag only at release-branch cut after final sign-off + owner approval; **no tag/publish now** (tag action pending sign-off; `CMakeLists.txt` remains `0.6.10`).
> - **OD-08 decided/rejected-or-disabled 2026-12-28:** keep M3 disabled; explicit thread APIs are the only thread-launch mechanism; `par for`/`simd for` remain M1/M2 deterministic sequential lowering + static checks/metadata; no implicit thread launch/M3; revisit requires new owner decision.
> - **Claim-grade/benchmark scope 2026-12-28 (OD-10 in principle; OD-11/16/18 restricted; OD-12 note):** pinned host, core suites only **C / clang / Rust / self**; **do not provision Blood/Goose/UI**; Blood/Goose unavailable/out of claim scope, UI unavailable/no UI rows, Bend excluded/skip; no rival/UI/Bend claims; no unapproved compile-scale/target claims; exploratory results stay exploratory; pinned host **not yet provisioned**; **0 claim-grade receipts**; C6 blocked on fresh claim-grade receipts/tag/owner approval, no placeholders.
> - **OD-21 migration authorized now; B2 removal NOT approved 2026-12-28:** A1.23 first-party origin-only migration + migration tool/tests/corpus + `--deny-legacy-lifetimes` authorized while legacy lifetime syntax stays accepted; B2 actual removal in Release B only after deletion gate (100% first-party migrated/zero usage, full TCC+LLVM, migration golden/bench green) **and separate recorded removal approval**; OD-19/OD-20 remain gated; do not record B2 removal approved; legacy stays accepted; A1.23 not started yet (priority: finish Release A verification first).
> - **All B scope deferred until after Release A ships (2026-12-28):** B1, B3–B10 breaking/default-flip work deferred; all B rows remain gated/pending; no B implementation now.
> - **Remaining blockers/verification:** clean exclusive TCC negative rerun + root cause of random failures/compiler crash (post-M1b 1167/1165/1167/1168 of 1169; captured `RUNTIME ERROR: invalid memory access` in `universal_cbi`; current clean verification in progress/uncommitted — do not mark done/claim clean until report exists); clean LLVM rebuild + full LLVM negative; sanitizer matrix; release LLVM build/measure size + zero-runtime re-audit; exhaustive frozen TCC+LLVM pre-A corpus; 0 claim-grade receipts/pinned host not provisioned; pre-existing raw-surface (276) and API audit red; deletion gate NOT READY (35,630 uses/64 files); A1.23 not started; B deferred; pre-existing known issues (moved-payload lambda/plugins 1324/1328/stale web baseline/370 TSAN races); C6 unpublished/blocked.

> **Prior current-status update (2026-12-28, pre-decision-round; superseded for owner-decision/pending-status by the owner-decision update above; retained as history) — originally: post final post-M1b verification setup `75e55de`, metrics chemical `46fc06c83`, revised final audit, and OD-15 size reduction `00789df58`/setup `475a240`; supersedes prior "post-M1b verification in progress/uncommitted", "`metrics.json` not refreshed/still 4,817,216 B", "final audit needs update/re-audit" and "size-reduction in progress" current status; earlier dated updates/addenda remain history):**
>
> - **A1.15 M1b done/committed:** chemical `d0d4b82c4`/setup `46a6d0e` (report `docs/memory-safety-a1.15-m1b.md`) — TCC `--check` per-module `ModuleCheck` cache, dependency interface/Merkle hashes, body-elided interface hashing, lazy declaration-only materialization, quiet diagnostic window/counters, rollback `CHEM_DISABLE_CACHE_DECL_MATERIALIZATION=1`; CacheTests **363**, cache integration **147**, MIRTests **5817**; M1a whole-job cache (`56a32aabf`) remains. **LLVM M1b not integrated/tested** (`process_job_gen` keeps M1a whole-job cache); exploratory 50-package receipts only (`claim=false`; warm 18.3×, edits ~0.42×); no 60 ms/claim-grade claim.
> - **OD-15 size reduction implemented/committed — 3,924,616 B under 4 MB goal, awaiting owner acceptance:** release TCC **4,837,824 → 3,924,616 B** (−913,208 B / −18.88%; sha256 `e8875dfa0533de624807597c275fae1f03546e5589f06ec3281a9f59082eea42`), **75,384 B under the 4 MB goal**, **1,075,384 B under the 5 MB hard ceiling**; RELR link packing behind configure probe with `-DCHEM_TCC_ENABLE_RELR=OFF` switch (requires glibc >= 2.36 / musl >= 1.2.4), extended cold TU list `-Oz`, non-test `ast/`+`parser/` `-Os` for Release TCC only; debug/LLVM/Windows/macOS unaffected; PIE/RELR/ldd and hello smoke no-cache/cache pass; exploratory compile-time **+3.3% median / +4.4% mean** within 5% guard (not claim-grade). **OD-15 remains pending/conditional — owner acceptance of 3,924,616 B not recorded.**
> - **`metrics.json` refreshed — no longer stale/4,817,216 B:** chemical **`46fc06c83`** sets release TCC **3,924,616 B** (stripped same), sample **662 ms / 57,596 KiB**, `measured_at` 2026-12-28, release LLVM explicit `unbuilt/unmeasured` metadata (`release_llvm_compiler_measured:false`, `release_llvm_compiler_status:"unbuilt/unmeasured"`, numeric `0` placeholder retained, not a 0-byte binary). Historical OD-17 4,817,216 B / 917 ms / 58,812 KiB (`5da179610`) and older 3,989,304 B are superseded.
> - **OD-17/OD-22 approved/done:** OD-17 docs cleanup setup `c1fa056`; OD-22 safety-audit re-baseline chemical `bce619419`/setup `547fb0a` → `safety-audit.sh` **exit 0, 96 modules, 0 growth**; raw-surface remains 276 pre-existing; API sharpen 276 raw + 2 `*_safe` with partial/omitted `universal_cbi`.
> - **Post-M1b verification (setup `75e55de`, `docs/memory-safety-final-post-m1b-verification.md`):** TCC controlled `--jobs 2` safety **284/284**, libs **1041/1041**, API **4/4** pass; unit/aux MIRTests 5817, CacheTests 363, integration 147; release smoke hello no-cache/cache pass; RELR/PIE/ldd verified. **TCC negative NOT clean** on clean-release runner: four full runs **1167/1169, 1165/1169, 1167/1169, 1168/1169** with random failures; all failing cases targeted-passed; one captured compiler `RUNTIME ERROR: invalid memory access` during `universal_cbi`; root cause not isolated; **concurrent external session interfered** (uncommitted `MIREmitter.cpp` / `ui_kit/component.ch`, rebuilt/overwrote debug TCC, external timeline project) → clean exclusive workspace rerun + root cause still required. LLVM post-M1b debug build 298.62 s, 372,928,856 B sha `48eec482…` (clean pre-existing `MIREmitter.cpp.o` reused due external edit); LLVM libs **1041/1041** (7.37 s), safety **284/284** (672.34 s), API **4/4**; **full LLVM negative (~48 min) NOT run; full sanitizers NOT run; release LLVM unbuilt/unmeasured**.
> - **Revised final audit (`docs/memory-safety-release-a-audit.md`, Revision 2026-12-28):** **Release A NOT certified, NOT signed off, NOT READY TO TAG**; no confirmed committed breaking source/runtime/API/layout leak in inspected approved work, public API removed/changed = 0, size goal met pending OD-15 owner acceptance; **16 open blockers** (B-02/B-03/B-09/B-14 resolved; new B-20 post-M1b TCC negative not clean); §6.4 revised: item 9 PASS (caveat), items 1/3/4/5/6/8 PENDING, **item 2 FAIL**. **Owner decisions needed next:** OD-15 acceptance; OD-01/13/19/20/21; OD-10/11/12/16 claims/C6; OD-08 pending/no M3; all B gated. **Remaining dev/verification:** clean exclusive TCC negative rerun/root cause; clean LLVM rebuild + full LLVM negative/sanitizers; release LLVM build/size and zero-runtime re-audit; exhaustive frozen TCC+LLVM pre-A corpus on 3,924,616 B; claim-grade receipts or explicit no-claim decision; C6 prerequisites; pre-existing moved-payload lambda/plugins/web/TSAN issues.
> - **Unchanged:** deletion gate **NOT READY** 35,630 uses/64 files with A1.23 absent; pre-existing plugins 1324/1328/web baseline/TSAN races; **0 claim-grade receipts**; **C6 unpublished**; all A1.20/feature receipts exploratory/no-claim; **DRAFT / NOT RELEASED / not signed off**.

**Prior current-status update (2026-12-28, post OD-15 size reduction commit chemical `00789df58` / report setup `475a240`; superseded for verification/metrics/final-audit status by the update above; retained as history — it superseded stale then-current "release size NOT measured after M1b"/"4,817,216 B latest"/"`metrics.json` stale" wording):**

- **OD-15 size reduction implemented/committed — 2026-12-28:** chemical `CMakeLists.txt` commit **`00789df58`** (report `docs/memory-safety-size-reduction.md`, setup `475a240`). Release `TCCCompiler`: post-M1b baseline **4,837,824 B** → **3,924,616 B** (**−913,208 B / −18.88%**), now **75,384 B under the 4 MB goal** and **1,075,384 B under the 5 MB hard ceiling**; sha256 **`e8875dfa0533de624807597c275fae1f03546e5589f06ec3281a9f59082eea42`**; `safety-sharpen-metrics.sh` **PASS** (`release_tcc_compiler_bytes = 3924616`, exploratory single-run sample ~516–517 ms / 55.9 MB max RSS; host-load noisy, not a claim). Changes: RELR link packing `-Wl,-z,pack-relative-relocs` behind a configure-time linker probe with `-DCHEM_TCC_ENABLE_RELR=OFF` (~143 KB; requires glibc >= 2.36 or musl >= 1.2.4, older/cross sysroots can disable); extended cold TU list (cache/MIR analyzers/capability/preprocess/cold utils) at `-Oz`; non-test `ast/` + `parser/` at `-Os` for Release `TCCCompiler` only. Hot `symres`/`typeverify`/MIR core remain `-O2`; Debug/LLVM/Windows/macOS unaffected. Hello smoke passed `--no-cache` and cache-enabled; ELF64 PIE/stripped/link dependencies verified and `DT_RELR`/`DT_RELRSZ`/`DT_RELRENT` + `FLAGS_1: NOW PIE` confirmed; exploratory compile-time A/B **+3.3% median / +4.4% mean** on `--check --no-cache` and **+4.5% wall** on full safety compile, within the 5% guard (not claim-grade). Limitations/rollback in the report.
- **Latest measured release size:** **3,924,616 B** (post-M1b + size reduction), superseding the OD-17/pre-M1b **4,817,216 B** value (kept as history). Committed `metrics.json` still contains **4,817,216 B** and is now stale vs 3,924,616 B; it has **not** been refreshed yet and will be refreshed after post-M1b/post-size verification.
- **OD-15 remains pending/conditional — no owner acceptance recorded:** owner direction 2026-12-28 required further size reduction and did not accept 4,817,216 B as-is; requested reduction is implemented at **3,924,616 B under the 4 MB goal**, **awaiting owner acceptance** (do not mark approved/accepted).
- **Post-M1b/post-size full verification in progress/uncommitted:** final audit re-audit is **NOT done**; final A1.21b artifact `docs/memory-safety-release-a-audit.md` (setup `c1ce8d7`) still carries the old **NOT READY TO TAG / NOT SIGNED OFF / blocked** verdict and must be updated/re-audited after M1b `d0d4b82c4` + size `00789df58` + docs; no confirmed breaking source/runtime leak in its inspected OD-23-approved changes (its 19-item register predates OD-17/OD-22/M1b/size work).
- **Unchanged current gates/status:** OD-17/OD-22 approved/done (docs/README/research cleanup done OD-17; `safety-audit.sh` exit 0 / 96 modules / 0 growth, raw-surface 276 pre-existing); OD-08 pending/no M3; OD-13/01/19/20/21 and all B pending; A1.15 M1a+M1b implemented/committed (`56a32aabf` + `d0d4b82c4`, TCC `--check` only, LLVM M1b not integrated/tested); release LLVM unbuilt/unmeasured; deletion gate NOT READY 35,630/64 (A1.23 absent); pre-existing raw-surface/API audit red; full LLVM negative/ASAN/UBSAN/TSAN/exhaustive corpus missing; 0 claim-grade receipts; C6 unpublished; A1.23/B owner-gated; **DRAFT / NOT RELEASED / not signed off**.

The Release A entry below was populated from completed, committed Phase A tasks
for documentation review (A1.21a) and updated for the committed A1.22 opt-in
linear types, A1.25 parser-only call-site markers, A1.27 wrapper escape
summaries/trusted annotations, A1.13 optional capability manifests/enforcement,
A1.15 M1a+M1b whole-job + per-module/lazy-declaration incremental check cache,
A1.17 M1+M2 parallel/SIMD loops +
`distinct`, pre-A compatibility corpus
preparation, A1.20 benchmark suites and preliminary A1.21b audit notes; it is
**not** an announcement, version bump,
tag, claim-grade benchmark report or release sign-off. **OD-15 size-reduction update (2026-12-28):** chemical `CMakeLists.txt` commit **`00789df58`** (report `docs/memory-safety-size-reduction.md`, setup `475a240`) reduces release `TCCCompiler` from post-M1b **4,837,824 B** to **3,924,616 B** (**−913,208 B / −18.88%**), now **75,384 B under the 4 MB goal** and **1,075,384 B under the 5 MB hard ceiling**; sha256 **`e8875dfa0533de624807597c275fae1f03546e5589f06ec3281a9f59082eea42`**. Changes: RELR `-Wl,-z,pack-relative-relocs` behind configure-time linker probe plus `-DCHEM_TCC_ENABLE_RELR=OFF` (~143 KB; glibc >= 2.36 or musl >= 1.2.4 required, older/cross sysroots can disable); extended cold list (cache/MIR analyzers/capability/preprocess/cold utils) at `-Oz`; non-test `ast/` + `parser/` at `-Os` for Release `TCCCompiler` only; hot `symres`/`typeverify`/MIR core remain `-O2`; Debug/LLVM/Windows/macOS unaffected. `safety-sharpen-metrics.sh` PASS (`release_tcc_compiler_bytes = 3924616`, exploratory single-run sample ~516–517 ms / 55.9 MB; host-load noisy, not claim-grade); Hello smoke passed `--no-cache` and cached; ELF64 PIE/stripped/link deps and `DT_RELR`/`FLAGS_1: NOW PIE` verified; exploratory compile-time A/B +3.3% median/+4.4% mean within 5% guard. Limitations/rollback in report. **Latest measured release size is 3,924,616 B, superseding OD-17/pre-M1b 4,817,216 B (history retained); `metrics.json` was refreshed at chemical `46fc06c83` to 3,924,616 B / 662 ms / 57,596 KiB with release LLVM explicit `unbuilt/unmeasured` metadata (not stale 4,817,216 B).** **OD-15 remains pending/conditional** — requested reduction implemented under the 4 MB goal, **awaiting owner acceptance**, not approved. **Post-M1b/post-size verification is recorded in `docs/memory-safety-final-post-m1b-verification.md` (setup `75e55de`): TCC safety/libs/API pass, TCC negative NOT clean (four runs 1167/1165/1167/1168 of 1169; random failures targeted-passed; captured compiler invalid-memory-access; external concurrency caveat; clean exclusive rerun/root cause pending); LLVM libs/safety/API pass debug-only, full LLVM negative/sanitizers not run, release LLVM unbuilt/unmeasured.** Revised final audit `docs/memory-safety-release-a-audit.md` (Revision 2026-12-28) remains **NOT certified/NOT signed off/NOT READY TO TAG** with 16 open blockers; 0 claim-grade receipts, C6 unpublished, DRAFT/NOT RELEASED, OD-17/OD-22 approved/done, OD-08 pending/no M3, OD-13/01/19/20/21 and B pending.
**A1.15 M1b update
(2026-12-28):** M1b committed in chemical `d0d4b82c4` (report
`docs/memory-safety-a1.15-m1b.md`, setup `46a6d0e`) adds TCC `--check`
per-module `ModuleCheck` cache, dependency interface Merkle hashes, whitelist
body-elided interface hashing, lazy declaration-only materialization/quiet
diagnostic window/counters, rollback `CHEM_DISABLE_CACHE_DECL_MATERIALIZATION=1`;
M1a whole-job cache (`56a32aabf`) and `CHEM_DISABLE_INCREMENTAL_CACHE=1`/
`--no-cache` remain. Targeted tests only: `CacheTests` **363** (+64),
integration **147** (+60), MIRTests **5817**; no full suites/sanitizers; **LLVM
`process_job_gen` keeps M1a whole-job cache only (LLVM M1b not integrated/
tested)**; exploratory 50-pkg/21k-LOC ABBAABBA receipts (`claim=false`): cold
1646.8 vs 1562.6 ms (+5.4%), warm 49.3 vs 901.2 ms (18.3×), comment-edit 393.1
vs 902.4 (0.436), leaf-body 393.0 vs 941.7 (0.417), mid-body 397.8 vs 952.5
(0.418), signature-break 402.7 vs 669.3 (0.602), raw parity warm/edit/signature,
cold normalized pre-existing TCC warning; leaf parsed 6/54, full-checked 5,
materialized `pkg_48`, 49/54 hits; debug binary 117,882,008 B; conservative
whitelist/fallback (`std`/`app`/`cstd`/`core` full rechecks on edit; no AST/MIR
serialization). **Latest measured release size is 3,924,616 B** (post-M1b + size reduction
`00789df58`; supersedes 4,817,216 B pre-M1b/OD-17 value, history retained; see
OD-15 update below); revised final audit report remains **NOT READY TO TAG**
(Revision 2026-12-28; 16 open blockers), with post-M1b/post-size verification
recorded in setup `75e55de` (TCC negative not clean; full LLVM negative/
sanitizers/release LLVM not run). **Post-OD-17/OD-22
update (2026-12-28):** **OD-22 approved** — reviewed safety-audit re-baseline
committed in chemical `bce619419` (only reviewed 64 growth entries/17 totals
across 96 modules; baseline sha256
`af6f306c80d10c9bfb4297c8d31903ce20c995e6f8285caf0895a31838b17ac4`; script
unchanged; `safety-audit.sh` now **exit 0 / 96 modules / 0 growth**; report
`docs/memory-safety-od22-rebaseline.md` setup `547fb0a`; rollback = revert
`bce619419`, never weaken script). Raw-surface audit remains unchanged at 276
pre-existing offenders. **OD-17 approved** — dated docs cleanup setup `c1fa056`
+ metrics refresh chemical `5da179610`: `docs/README.md` index links,
`docs/memory-safety-research.md` dated corrections preserving stale
91.9 MB/SSO/ADOPT NOW/wire-`ReleaseSafe` claims as history, dated addenda in 8
reports; `metrics.json` now **4,817,216 B / sample 917 ms / 58,812 KiB /
`measured_at:2026-12-28`** with `release_llvm_compiler_measured:false` +
`release_llvm_compiler_status:"unbuilt/unmeasured"` (numeric 0 placeholder
retained; rollback = revert `5da179610`, old sha256 `4b4202e5…2036d`).
**OD-08 pending** — owner prefers explicit user/agent-launched threads, no
implicit thread launch, **not approving M3 now** (maybe later if benefits
explained); A1.17 M3 remains unimplemented/not approved, M1+M2 sequential
`syntax`/`simd` remain `9b7c2f5e1`. **OD-15 pending/conditional** — owner
required further size reduction before Release A and did not accept 4,817,216 B
as-is; requested reduction is now implemented/committed (`00789df58`, report
`docs/memory-safety-size-reduction.md` setup `475a240`) at **3,924,616 B under
the 4 MB goal**, **awaiting owner acceptance** (not approved; analysis
`docs/memory-safety-size-reduction-analysis.md` setup `46863c0` historical;
A1.15 M1a+M1b implemented/committed `d0d4b82c4`).
**A1.21b final audit
artifact is committed** as `docs/memory-safety-release-a-audit.md` (setup
`c1ce8d7`) with verdict **Release A NOT certified, NOT signed off, NOT READY
TO TAG / blocked**: no confirmed committed breaking source/runtime/ABI/layout/
API leak was found in inspected OD-23-approved Release A changes (public API
removed/changed 0 after additive fixes `c315a1406`); the original 19-item
blocker register predates OD-17/OD-22 resolution. Remaining blockers: pending
owner decisions OD-01/13/19/20/21 and all B; pre-existing red raw-surface 276,
API audit 276 raw + 2 `*_safe` with partial/omitted `universal_cbi`; deletion
gate NOT READY 35,630 uses/64 files and A1.23 absent; release LLVM
unbuilt/unmeasured, latest measured release TCC **3,924,616 B** PASS under
5 MB hard ceiling and 75,384 B under 4 MB goal (supersedes 4,817,216 B pre-M1b;
`metrics.json` not yet refreshed), OD-15 remaining pending/conditional awaiting
owner acceptance of the implemented reduction; full
LLVM negative/ASAN/UBSAN/TSAN/exhaustive TCC+LLVM pre-A corpus missing;
A1.15 M1a+M1b implemented/committed `d0d4b82c4` (TCC `--check`, targeted tests
only, LLVM M1b not integrated/tested), OD-15 size reduction committed
`00789df58` (3,924,616 B; awaiting owner acceptance; post-size verification in
progress/uncommitted), A1.17 M3 not implemented/OD-08-gated; 0
claim-grade receipts; C6
unpublished with stale playground scripts and PageHead OG/Twitter gap;
pre-existing moved-payload lambda issue; plugins 1324/1328; stale web
baseline; the final
TCC-only verification matrix is recorded in
`docs/memory-safety-release-a-final-audit-tcc.md`, setup `945fc08`, on
chemical `728aa1529`/docs `f7cb6d600`: controlled `--jobs 2` TCC safety
**284/284**, libs **1041/1041**, API **4/4**, negative **1169/1169**; the frozen
TCC compatibility/API/layout audit is recorded in
`docs/memory-safety-release-a-compat-layout-api.md` (setup `7d0ed39`; result
JSON `chemical/bench/competitive/compat-corpus/results/baseline-vs-current-final.json`,
chemical `deea5764c`, sha256
`fd1c8f60872fd2283e6b64b0d4e57a6d68e5b0029795c2a08ac63635a0e59405`: 14-program
corpus 13 matched + 1 expected additive `07_origin_inference_default` mismatch,
deterministic 0 compared-field mismatches, layout/ABI byte parity, API
snapshots 30/30 synced/additive-only, 0 public removed/changed, restored
gzip/body_check confirmed source+emitted C, 66-symbol undefined set unchanged —
TCC-only, not sign-off); the pre-fix LLVM verification matrix is preserved in
`docs/memory-safety-release-a-final-audit-llvm.md` (setup `65c6422`;
debug-only 371,962,968 B binary, safety **284/284**, libs **1040/1041** with
then-deterministic LLVM-only `test_bcrypt_known_answer_cross_compat` failure,
API **4/4**, targeted new-feature negative **151/151** + smoke/removed
**44/44**, full LLVM negative NOT run, 3 limited generated-program ASAN/UBSAN
probes with leak detection disabled/compiler not instrumented, SIMD IR
vectorize-enable metadata verified, known moved-payload lambda probes still
reproduce; release LLVM size still 0/stale/unmeasured). **Bcrypt LLVM libs
failure fixed:** LLVM-only array-row indexing miscompile introduced in
`063ca495a`; `CodegenMir::resolve_addr` double-indexed decayed `[M][N]T` row
pointers; fix `ed609b464` (`compiler/CodegenMir.cpp` only; report
`docs/memory-safety-bcrypt-cross-compat.md`, setup `168f689`) passes expected
pointee type so inside-array GEP applies only to `&[N]T`, restoring whole-row
stride; no test/library change (16/16 bcrypt TCC+LLVM, array probe pass,
MIRTests **5817**, release TCC rebuild unchanged **4,817,216 B PASS**, sample
**902 ms / 58,480 KiB**). Post-fix debug LLVM verification report
`docs/memory-safety-bcrypt-postfix-llvm.md` (setup `1082192`; debug Compiler
371,963,208 B sha256 `453263be…785878` newer than fix) records **full LLVM libs
1041/1041** (9.59 s), **full LLVM safety 284/284** (611.4 s), 0 flakes, 16/16
bcrypt isolated, identical array probe; read-only size gate PASS 4,817,216 B
(report sample 911 ms / 58,428 KiB). Remaining full LLVM negative (~48 min;
prior targeted runs not rerun post-fix), post-fix API/other LLVM suites, full
ASAN/UBSAN/TSAN matrices, LLVM API/layout/ABI recheck, benchmark runtime
re-audit, exhaustive pre-A corpus and release sign-off remain pending/blocked;
all Phase A owner-approved implementation is in place (A1.15 M1a+M1b
implemented/committed `d0d4b82c4`, bounded TCC `--check` with targeted tests/
exploratory receipts, LLVM M1b not integrated/tested, latest measured release
size 3,924,616 B post-M1b/size reduction (`00789df58`) with OD-15 awaiting
owner acceptance; A1.17 M3 not implemented/deferred/
OD-08-gated);
A1.23/B remain owner-gated; the
committed `docs/memory-safety-release-a-audit-preliminary.md` is preliminary
only, not sign-off, and flagged two non-std public signature changes whose
additive fix is **implemented and committed** in `c315a1406` (report
`docs/memory-safety-release-a-api-compat.md`, plan
`docs/memory-safety-release-a-api-compat-plan.md`) and verified by the frozen
TCC audit and final audit (public API removed/changed 0); legacy void gzip
callers still cannot observe OOM (pre-A contract). The committed
`docs/memory-safety-release-a-audit.md` (setup `c1ce8d7`) is the final A1.21b
audit artifact: **NOT READY TO TAG / NOT SIGNED OFF / blocked** (no confirmed
committed breaking source/runtime leak in inspected OD-23-approved changes; its
19-item blocker register predates OD-17/OD-22 resolution — see remaining
blockers in the post-OD-17/OD-22 update above). The
committed `docs/memory-safety-release-a-evidence-map.md` is an inventory only
(not audit/sign-off), `docs/memory-safety-release-checklist.md` remains
DRAFT/not signed off with only 4 Release A evidence boxes checked and 13
unchecked (Release B unchecked; final audit gate NOT PASSED),
`docs/memory-safety-c6-blog-prep.md` is preparation only with a 2026-12-28
status addendum (not published; wait for fresh claim-grade receipts, release
sign-off and owner review),
A1.27 wrapper escape summaries/trusted annotations are **implemented and
committed** in chemical `6d344d80f` (report
`docs/memory-safety-a1.27-wrapper-summaries.md`; targeted TCC at task time,
full TCC matrix verified 2026-12-28; frozen TCC and final debug LLVM matrix recorded with LLVM libs/negative/sanitizer caveats), A1.13
optional `caps` manifests/enforcement are **implemented and
committed** in chemical `ee35a18c9` (report
`docs/memory-safety-a1.13-caps.md`; targeted TCC at task time, full TCC matrix
verified 2026-12-28; frozen TCC and final debug LLVM matrix recorded with LLVM libs/negative/sanitizer caveats; no B7
default-deny, no transitive capability summaries; design
`docs/memory-safety-a1.13-caps-design.md` is historical/implemented), **A1.15
M1a+M1b** are **implemented and committed** — M1a whole-job `--check`
content-addressed cache/build.lab key/diagnostic capture/counters/rollback in
chemical `56a32aabf` (report `docs/memory-safety-a1.15-cache.md`, setup
`ae08d92`), and M1b per-module `ModuleCheck` cache/dependency interface Merkle
hashes/whitelist body-elided interface hashing/lazy declaration-only
materialization/quiet diagnostic window/counters/rollback
`CHEM_DISABLE_CACHE_DECL_MATERIALIZATION=1` in chemical `d0d4b82c4` (report
`docs/memory-safety-a1.15-m1b.md`, setup `46a6d0e`); targeted tests only
(M1b `CacheTests` 363/integration 147/MIRTests 5817; no full suites/
sanitizers), small exploratory 50-pkg/21k-LOC receipts only, LLVM M1b not
integrated/tested (`process_job_gen` keeps M1a whole-job cache), release size
NOT measured after M1b and reduction in progress; no complete/claim-grade
A1.15 claim; design `d06bb4b` historical), and **A1.17 M1+M2 is
implemented and committed** in chemical `9b7c2f5e1` (report
`docs/memory-safety-a1.17-parallel.md`, setup `5b9f137`; contextual `par for`/
`simd for`/`par simd for`, `distinct`, static `SAFE-PAR-*` checker,
deterministic sequential lowering, check-free fixed-array simd + LLVM
vectorize metadata, additive `parallel.ch` chunk facade; targeted TCC at task
time, full TCC matrix verified 2026-12-28; final debug LLVM matrix recorded with LLVM libs/negative/sanitizer caveats; **M3
real-thread `par for` not implemented/deferred/OD-08-gated** (owner 2026-12-28
prefers explicit user/agent-launched threads, no implicit thread launch, not
approving M3 now), sequential fallback,
no speedup claim; report header "no commit created" stale). Pre-A compatibility corpus
preparation is committed in chemical `9a4de02d7` (report
`docs/memory-safety-compat-corpus.md`): exploratory 14/14 current-TCC
compile/run + repeat-match. A **preliminary** pre-A baseline build and
baseline-vs-current TCC corpus comparison is recorded in
`docs/memory-safety-pre-a-baseline-results.md` (setup `35f1a52`; JSON
chemical `fc53b58b6`: baseline `6d2e95dd6` Release/TCC binary 13/14
compile+run with 1 known `07_origin_inference_default` compile-failure
exception vs current 14/14, 13 matched/1 mismatch/`claim=false`, current arm
predates A1.17/used live main stdlib); final frozen baseline-vs-current
TCC+LLVM parity remains pending final audit; the **frozen TCC audit** is now
recorded in `docs/memory-safety-release-a-compat-layout-api.md` (setup
`7d0ed39`; result JSON chemical `deea5764c`, sha256 `fd1c8f60…9405`: 13 matched
+ 1 expected additive mismatch, deterministic 0 compared-field mismatches,
layout/ABI parity, API snapshots 30/30 in sync/additive-only with 0 public
removed/changed, restored gzip/body_check source+emitted C; TCC-only, not final
sign-off; LLVM/exhaustive pre-A corpus remain pending/blocked; final audit
artifact committed `docs/memory-safety-release-a-audit.md` setup `c1ce8d7`
verdict **NOT READY TO TAG / NOT SIGNED OFF** and needs update/re-audit after
size/M1b/docs). Latest measured release gate is release TCC **4,817,216 B /
5,000,000 B PASS** (pre-M1b, final TCC matrix 2026-12-28; sample compile
**917 ms / 58,812 KiB**; prior A1.17 gate sample 465 ms / 58,236 KiB;
**817,216 B over the 4 MB goal**; +53,248 B vs prior A1.15 4,763,968 B);
**release size NOT measured after A1.15 M1b** — latest measured value is
pre-M1b and size-reduction implementation is in progress; release LLVM remains
**0/stale/unmeasured**; committed `metrics.json`
**refreshed 2026-12-28 under OD-17** (chemical `5da179610`: 4,817,216 B /
917 ms / 58,812 KiB / `measured_at:2026-12-28`, pre-M1b; release LLVM
`unbuilt/unmeasured` metadata with numeric 0 placeholder). Release B
remains a template with explicit placeholders. Nothing below is approved or released unless a checked item
links a merged change and a validated receipt; per-feature micro receipts are
exploratory unless stated otherwise. Owner decisions in the
workspace ledger `docs/memory-safety-owner-decisions.md`: OD-23 narrow standing
approval for additive/non-breaking work only (2026-12-26); **OD-17 and OD-22
approved 2026-12-28**; OD-08 (explicit user/agent-launched threads, no implicit
thread launch, M3 not approved) and OD-15 (further size-reduction attempt
required before Release A, 4,817,216 B not accepted as-is) are owner notes only,
not approvals; OD-13, OD-01, OD-19/20/21 and all B decisions remain pending.

Format per release: `Breaking`, `Added (opt-in)`, `Safety rules/tests`,
`Performance (receipt links)`, `Bug fixes`, `Migration`, `Honest gaps/losses`.
Scope/version contract: `docs/memory-safety-release-scope.md`; checklists:
`docs/memory-safety-release-checklist.md`; plan:
`docs/memory-safety-execution-plan.md` §2.5/§6.

---

## v0.6.9 — Baseline (pre-Release-A)

**Status:** baseline release at the start of the two-release memory-safety
program; not a new safety/performance claim.

- Reference baseline version: `v0.6.9` (see `CMakeLists.txt`; execution plan
  §2.5/§7). Historical safety notes remain in
  [`lang/docs/safety-sharpen/RELEASE_NOTES.md`](lang/docs/safety-sharpen/RELEASE_NOTES.md).
- Compiler size baseline recorded for planning (not a new claim): release
  `TCCCompiler` **4,001,592 B** measured in this checkout, and **3,989,304 B**
  recorded in `lang/docs/safety-sharpen/metrics.json`. The 91.9 MB figure in
  `lang/docs/safety/perf-baseline.json` is stale debug-era data.
- Fresh baseline test counts, host fingerprint, and receipts are pending Phase 0
  (`docs/memory-safety-baseline.md`, plan P0.1/P0.2); do not cite old counts as
  current.
- No new features, breaking changes, or benchmark claims in this baseline entry.

---

## Unreleased / Release A (draft; v0.6.11 planned per OD-01 2026-12-28 — NOT RELEASED)

> **Candidate update (2026-12-29 #3):** version bumped 0.6.10→0.6.11 in chemical `a9502bf37` per OD-01 policy (candidate binaries pinned `0517d792a`; TCC 3,969,672 B / LLVM 199,965,096 B, both `Chemical v0.6.11`); **still NOT RELEASED, no tag/publish, DRAFT / NOT certified / NOT signed off / NOT READY TO TAG, 0 claim-grade receipts**. Completed since prior entry: B-22 direct local aggregate-lambda-variable call fix + async determinism fixture (`54f477d07`; residual annotated aggregate-lambda `SymResLinkBody` crash limitation documented/open); B-13 zero-runtime audit PASS WITH DOCUMENTED EXCEPTIONS (65 modules × TCC+LLVM = 130/130 binaries); B-12a/d baseline-vs-final compat/API/layout/FFI audit (baseline LLVM v0.6.10 built; 13 matched + 1 additive `07_origin_inference_default` both backends; B-12b/c exhaustive parity pending); B-21 Linux TCC UI 55/55 + LLVM subset 14/14 after `0de8f8341` (Windows-only platform-limited); final v0.6.11 verification clean both backends (safety 284/284, libs 1044/1044, API 4/4, lambda 6/6, plugins 1330/1330, negative 1169/1169, determinism PASS, web typing 60≤124, audits 0, migration 18/18, deletion-gate 20/20, compat 14/14; metrics 542 ms / 57,668 KiB; report `docs/memory-safety-v0.6.11-final-verification.md`). Remaining blockers: tag pending receipts/sign-off; 0 claim-grade receipts/quiesced host/owner review/C6; deletion gate NOT READY/B2 gated; B deferred; sanitizer gaps (full TSAN negative/LLVM sanitizers/harness artifacts); origin target miss accepted; B-12b/c; Windows-only UI; residual annotated aggregate-lambda crash; origin inference gaps for B2. The status paragraph below is retained as historical context.

**Status:** **DRAFT from completed Phase A tasks — not released, not
version-bumped, not audited/signed off.** This entry reconciles the P0.9
Release A placeholder template with committed work on `chemical` `main` as of
2026-12-27 (A1.21a documentation pass, A1.20 bounded sync, committed A1.22
linear types `1ed64e057`, A1.25 parser-only call-site markers `82a325ded`,
A1.27 wrapper escape summaries/trusted annotations `6d344d80f`, A1.13 optional
capability manifests/enforcement `ee35a18c9`, A1.15 M1a+M1b incremental check
cache `56a32aabf` + `d0d4b82c4` (TCC `--check` per-module cache/interface
Merkle hashes/body-elision/lazy declaration materialization; LLVM M1b not
integrated/tested; release size NOT measured after M1b, reduction in progress)
and pre-A compatibility corpus preparation
`9a4de02d7`, plus preliminary pre-A baseline build/baseline-vs-current TCC
corpus result (report `docs/memory-safety-pre-a-baseline-results.md`, setup
`35f1a52`; JSON chemical `fc53b58b6`, baseline 13/14 with 1 known
`07_origin_inference_default` compile-failure exception vs current 14/14,
`claim=false`, current arm predates A1.17 `9b7c2f5e1`/used live main stdlib;
final frozen TCC+LLVM rerun still pending); A1.17 M1+M2 is implemented and
committed (`9b7c2f5e1`, targeted TCC evidence only; M3 real-thread `par for`
deferred/OD-08-gated — deterministic sequential fallback, no speedup claim)).
Independent final no-breaking-leak audit and release gate (A1.21b) **final
artifact is committed** as `docs/memory-safety-release-a-audit.md` (setup
`c1ce8d7`) with verdict **Release A NOT certified, NOT signed off, NOT READY
TO TAG / blocked**: no confirmed committed breaking source/runtime/ABI/layout/
API leak in inspected OD-23-approved changes (both public API breaks fixed
additively in `c315a1406`; public removed/changed 0), but 19 open blockers
were recorded at audit time (owner decisions OD-01/13/17/19/20/21/22/08/15 and
all B; red/stale safety-audit 96 modules/64 growth entries, raw-surface 276,
API audit 276 raw + 2 `*_safe` partial/omitted `universal_cbi`; deletion gate
NOT READY 35,630/64 with A1.23 absent; release LLVM unbuilt/unmeasured; release
TCC 4,817,216 B pre-M1b PASS under 5 MB ceiling but 817,216 B over 4 MB goal;
stale `metrics.json` 3,989,304 B; full LLVM negative/ASAN/UBSAN/TSAN/exhaustive
corpus missing; 0 claim-grade receipts; C6/pre-existing issues). OD-17/OD-22
resolved; **A1.15 M1a+M1b now implemented/committed `d0d4b82c4`** (TCC
`--check` only, LLVM M1b not integrated/tested; targeted tests only; release
size NOT measured after M1b, reduction in progress); Phase A owner-approved
implementation is in place (A1.17 M3 deferred/OD-08-gated); OD-13/OD-01/19/20/21
and A1.23/B remain pending/owner-gated; final audit artifact needs update/
re-audit after size/M1b/docs; the initial API compatibility signature
exceptions were fixed additively in `c315a1406` (report
`docs/memory-safety-release-a-api-compat.md`).
The committed preliminary audit
(`docs/memory-safety-release-a-audit-preliminary.md`) is historical/preliminary
only, not sign-off. OD-01 policy approved 2026-12-28: Release A is planned as `v0.6.11` (patch from `0.6.10`); next breaking B is `v0.7.0` (minor; no `v1.0.0`); bump/tag only at release-branch cut after final sign-off + owner approval. No tag
or release claim is made. Feature guide:
`docs/memory-safety-release-a-features.md`; reports under `docs/memory-safety-*.md`;
receipts under `chemical/bench/competitive/results/`.

Release A is strictly **non-breaking**: additive/opt-in features, internal
improvements, and documented bug fixes only. Existing valid source keeps
compiling with the same observable semantics except explicitly listed bug fixes;
legacy release defaults (`release_fast`/current default), public APIs, and
ABI/layout for existing code remain unchanged. No Release B item landed
(lifetime removal, checked-default, linear std resources, public layout/niche
default, caps default-deny, call-mode enforcement, closure default rejection).

### Breaking

- None. Legacy defaults, explicit lifetime syntax, existing APIs/layouts/ABI,
  `@repr("C")`/FFI layouts and `release_fast` behavior are preserved. Only
  documented bug fixes and fixes to explicitly opted-in policies change
  behavior (see Bug fixes); OD-13 (`[no_panic]` strictness) resolved 2026-12-28: keep current A1.12 behavior in Release A (no new default tightening/rejections); stricter opt-in propagation deferred to B. OD-01 version policy approved 2026-12-28: Release A `v0.6.11` patch from `0.6.10`, next breaking B `v0.7.0` minor, no `v1.0.0`, no tag yet (pending sign-off).
  OD-22 safety-audit re-baseline was approved 2026-12-28 (reviewed baseline
  only; gate script unchanged; `safety-audit.sh` now exit 0 / 96 modules / 0
  growth; report `docs/memory-safety-od22-rebaseline.md`, setup `547fb0a`;
  rollback = revert baseline commit `bce619419`, never weaken script).

### Added (opt-in)

- **A1.23 strict lifetime mode + migration tooling (implementation + final r3 verification PASS clean on both TCC and LLVM; committed chemical `e96d8c479`, pushed to origin/main):** opt-in `--deny-legacy-lifetimes` rejects written legacy lifetime syntax with stable `SAFE-LIFETIME-001` (default off; legacy syntax remains accepted; compilation cache disabled when strict flag is enabled); `scripts/migrate-lifetimes.py` deterministic token-based migration helper with manual-review refusal/idempotence; 8 golden cases under `lang/tests/migration/lifetimes/**` + 11 strict negatives + tool unit tests (18/18). First-party migration: original audit 35,630 lifetime uses/64 files → default audit CLEAN **0 uses** (34 libs: std 15/173 + non-std 19/143; 4 tests/64; 6 git-ignored `lang/compiled` probes; 18 HRTB probes archived out of repo to `/var/tmp/chem-legacy-probes-archive/`; 2 exact intentional bench/compat fixtures excluded/fail-closed allowlisted). Final r3 verification: release TCC **3,941,000 B** sha `6b8d182b...0378d` (gate PASS, 59,000 B under 4 MB goal), release LLVM **199,936,424 B** sha `4a551911...e3fc`; TCC safety 284/284, libs 1041/1041, API 4/4, negative 1169/1169; LLVM safety 284/284, libs 1041/1041, API 4/4, full negative 1169/1169; layout probe 16 B; API snapshots diff 0; compat 14/14 both; strict smoke both; migration tests 18/18; deletion-gate tests 20/20; audit CLEAN 0 uses; metrics sample 553 ms / 57,380 KiB. Deletion gate remains **NOT READY** (usage passes; owner removal approvals OD-19/20/21 + evidence bundle missing); **B2 removal not approved**; no B2 removal; legacy accepted. Report: `docs/memory-safety-a1.23-verification-r3.md`, `docs/memory-safety-migration-report.md`; slice reports `docs/memory-safety-a1.23-*.md`. Release A remains DRAFT/NOT RELEASED; 0 claim-grade receipts.
- **Origin inference + `@from` (A1.2/A1.1/A1.5):** omitted lifetime binders
  with default union return origin accepted; optional leading or same-line
  trailing `@from(x, y)` / `@from(static)` narrows return origins; explicit
  lifetime syntax remains accepted/unchanged; stable `SAFE-ORIGIN-001..009`
  diagnostics. Cross-module/generic/dyn/async/closure/wrapper integration
  matrix and five narrow fixes. Reports:
  `docs/memory-safety-a1.2-frontend-origin-inference.md`,
  `docs/memory-safety-a1.1-mir-origin-masks.md`,
  `docs/memory-safety-a1.5-origin-integration.md`.
- **Checked-release profile + `@overflow` (P0.5):** opt-in
  `--checked-release` (release_fast + signed overflow traps; rejects `--mode`
  combination) and `@overflow(wrap)`/`@overflow(trap)` function annotations;
  missing `++`/`--` signed overflow checks fixed for the opt-in profile;
  defaults/unsigned/wrapping behavior unchanged. Report:
  `docs/memory-safety-check-audit.md`.
- **Check elision, reports, `@checkfree` (A1.3/A1.4):** MIR range/difference
  analysis facts; provenance-gated check elision (bounds/signed overflow/div/
  shift/provable conditions); deterministic stderr `--check-report` and
  `--bce-report` flags; safe-only `@checkfree` proof obligation
  (`SAFE-CHECKFREE-001..003`). Ordinary builds gate range analysis/elision off
  unless `@checkfree`, a report flag, or `CHEM_ENABLE_CHECK_ELISION=1` is used.
  Reports: `docs/memory-safety-a1.3-range-analysis.md`,
  `docs/memory-safety-a1.4-check-elision.md`.
- **Effect policy completion (A1.12):** existing `[no_panic]`/`[no_alloc]`/
  `[no_unsafe]`/`[no_blocking]`/`[pure]` bits unchanged; module policy defaults
  now reach container methods/generic masters; async/inline-asm fail-closed
  diagnostics completed per effect (async effect annotations still rejected
  fail-closed); no new default-breaking `[no_panic]` strictness (OD-13
  pending). Report: `docs/memory-safety-a1.12-effects.md`.
- **Opt-in linear types + MIR must-consume (A1.22, commit `1ed64e057`):**
  contextual `linear` modifier on `struct`/`variant`/`union` declarations
  (generic/annotated/namespaced/comptime/public forms; identifiers named
  `linear` remain valid); AST `is_linear` + MIR `is_linear`/`contains_linear`/
  non-Copy predicates; new `MIRLinearCheck` must-consume analysis over CFG
  exits/branches/loops/`?`/error paths/variant patterns and `Option<linear T>`
  direct Some/None; stable `SAFE-LINEAR-001/002/003` diagnostics. Opt-in only:
  no std retagging, no runtime/ABI/layout change, no runtime/env toggle
  (rollback by reverting parser/AST/MIR linear changes/tests/report). Report:
  `docs/memory-safety-a1.22-linear.md`.
- **Optional call-site `move`/`mut` markers — parser-only (A1.25, commit
  `82a325ded`):** contextual markers at call-argument start are parsed and
  stripped (same AST/MIR/C as unmarked call), preserving `move`/`mut` as normal
  identifiers/functions/fields/methods; new `SAFE-CALLMODE-001..004` parser
  diagnostics (`f(mut *p)` ambiguous/rejected); fixes `var y = move x`
  silently dropping `x`. **No enforcement:** no `&mut` synthesis, no
  type/borrow/move/drop change, no retained metadata, no `--deny-legacy-modes`;
  B3/OD-03 pending. Rollback: revert parser changes/tests/report. Report:
  `docs/memory-safety-a1.25-call-modes.md`.
- **Arena / GenArena / Handle (A1.6):** additive `std::Arena<T>` +
  `ArenaIndex`/`arena_mut`, `std::GenArena<T>` + `Handle<T>` (8 B/align 4
  token), stale/generation/epoch validation, disjoint access, audit-internal
  unsafe only, normal RAII drops (no `TriviallyDrop` fast path), no
  `get_many_mut`. Report: `docs/memory-safety-a1.6-arena.md`.
- **Disjoint mutable APIs (A1.7):** `std::mut_pair` plus
  `get_disjoint_mut`/`split_at_mut`/`chunks_mut`/`subview` additions on
  `vector`/`mut_span`/`deque`/maps; existing signatures unchanged;
  `iter_mut`/`get_many_mut`/`windows_mut` intentionally omitted (borrow-checker
  gaps). Additive, no unsafe public API. Report:
  `docs/memory-safety-a1.7-disjoint.md`.
- **Compact opt-in types (A1.8):** new `std::CompactVec<T>` (16 B/align 8 vs
  vector 24 B; u32 cap) and `std::VarString` (16 B/align 8 heap-only, no SSO,
  UTF-8-validated; vs string 32 B) in `compact.ch`; existing layouts/defaults
  untouched; no public raw container accessor; `compact_mut` direct-reference
  result workaround. Report: `docs/memory-safety-a1.8-compact-types.md`.
- **Scoped structured concurrency (A1.14):** new `std::concurrency` API
  (`Scope`, `scope`, `scoped_run_closure`, `ScopedTask<'scope,T>`, capture-
  witness spawn helpers); join-before-scope-return via drop guard; borrowed
  captures via `@scoped_callback`/`C:Send`; no hidden runtime/scheduler; no
  cancellation; not linear yet; documented duplicate-`&mut`-capture and
  body-local-borrow gaps. Report:
  `docs/memory-safety-a1.14-scoped-concurrency.md`.
- **Option/Result combinators (A1.18):** additive `Option` methods
  (`map`, `map_or`, `map_or_else`, `and_then`, `or`, `or_else`,
  `unwrap_or_else`, `filter`, `ok_or`, `ok_or_else`, `zip`, `is_some_and`,
  `is_none_or`) and `Result` methods (`ok`, `err`, `unwrap_or`,
  `unwrap_or_else`, `is_ok_and`, `is_err_and`) plus free
  `result_map`/`result_map_err`/`result_and_then`/`result_or_else`;
  additive-only and drop-exact; deferred `&[N]T -> &[T]` coercion, `try_*`
  effects, `@pure_drop`. Report: `docs/memory-safety-a1.18-std-extras.md`.
- **Std integration/API snapshots (A1.19):** regenerated API snapshots
  (`std.txt` declaration diff +212/-1, single `-1` is `vector` `delete` body
  text with same signature), 6-test integration suite, raw-surface hardening
  of 11 `scope.ch` internal helpers. Report:
  `docs/memory-safety-a1.19-std-integration.md`.
- **Internal optimizations:** local non-escaping closure stack capture (A1.9,
  rollback `CHEM_DISABLE_CLOSURE_STACK=1`); alias/range/cold codegen metadata
  (A1.10, rollback `CHEM_DISABLE_ALIAS_FACTS=1`); construct-in-destination +
  move/copy elision (A1.11, rollback `CHEM_DISABLE_CONSTRUCT_IN_DEST=1`);
  versioned layout facts + opt-in hypothetical niche solver (A1.26, not wired
  to emitters, existing layouts byte-identical); per-thread sharded AST bump
  allocator (A1.16, rollback `CHEM_DISABLE_PARALLEL_ALLOC=1`). Reports:
  `docs/memory-safety-a1.9-closures.md`,
  `docs/memory-safety-a1.10-alias-facts.md`,
  `docs/memory-safety-a1.11-construct-in-dest.md`,
  `docs/memory-safety-a1.26-layout-facts.md`,
  `docs/memory-safety-a1.16-parallel-allocator.md`.
- **Incremental check cache — M1a+M1b (A1.15, commits `56a32aabf` + `d0d4b82c4`, reports `docs/memory-safety-a1.15-cache.md` setup `ae08d92` and `docs/memory-safety-a1.15-m1b.md` setup `46a6d0e`; TCC `--check` bounded increment; LLVM M1b not integrated/tested):**
  M1a new `compiler/cache/**` (SHA-256 content hashing, canonical source
  hashing, versioned `CHMCINCR` schema-v1 entries/validation/corruption
  quarantine, content-addressed `CHMDIAG1` diagnostic blobs, stat-key file-hash
  memo with racy-clean rule, bounded GC, JSON report) plus `LabBuildCompiler`
  whole-job `--check` cache integration and `build.lab.o` content-key/sidecar
  SHA-256 validation; structured diagnostic capture/format-count wired into
  `Diagnoser::print_diagnostics`. Eligible cache hits replay exact captured
  stdout/stderr bytes and exit code with no parsing/lowering/formatting.
  **M1b** adds content-addressed per-module `ModuleCheck` payload `CHMMOD01`
  cache in the TCC `--check` path, dependency interface/Merkle hashes
  (`MODULE_FINGERPRINT`/`CONTENT_MERKLE`/`MODULE_INTERFACE`/`MODULE_CHECK_KEY`),
  whitelist body-elided canonical interface hashing, lazy declaration-only
  symres materialization for cached dependencies with quiet diagnostic window
  and retry/full-check fallback, report counters/phases (`module_entries`,
  `modules.decl_materialized`/`cache_hit`/`full_checked_names`, phase counters),
  and rollback `CHEM_DISABLE_CACHE_DECL_MATERIALIZATION=1`; M1a whole-job cache
  and `CHEM_DISABLE_INCREMENTAL_CACHE=1`/`--no-cache` remain. Cache root
  `<job.build_dir>/incremental-cache/v1` or `CHEM_INCREMENTAL_CACHE_DIR/v1`;
  default output semantics unchanged; report/safety/remote/verbose/benchmark
  and `--no-cache` paths excluded. **Targeted tests only:** M1a `CacheTests`
  299 / `scripts/test-incremental-cache.py` 87 / MIRTests 5811; M1b `CacheTests`
  **363 checks OK** (+64) / integration **147 checks OK** (+60) / MIRTests
  **5817**; final TCC matrix 2026-12-28 pre-M1b verified full controlled TCC
  safety 284/284, libs 1041/1041, API 4/4, negative 1169/1169; no full
  suites/sanitizers for M1b, no LLVM build; **LLVM `process_job_gen` keeps M1a
  whole-job cache only (M1b LLVM not integrated/tested)**. Small exploratory
  receipts (`bench/competitive/results/a1.15-cache/`, 50 pkgs/21k LOC, shared
  host, **`claim=false`**): M1a warm no-op **850.3 → 46.2 ms (18.4×)**, RSS
  **35.9 → 13.8 MiB**, cold +4.9% median/+5.1% mean, edits full-job misses;
  M1b ABBAABBA cold 1646.8 vs 1562.6 ms (+5.4%), warm **49.3 vs 901.2 ms
  (18.3×)**, comment-edit 393.1 vs 902.4 (0.436), leaf-body 393.0 vs 941.7
  (0.417), mid-body 397.8 vs 952.5 (0.418), signature-break 402.7 vs 669.3
  (0.602), raw parity warm/edit/signature, cold normalized pre-existing TCC
  warning; leaf edit parsed 6/54, full-checked 5, materialized `pkg_48`, 49/54
  hits; debug binary 117,882,008 B. **Limitations:** conservative whitelist/
  fallback (`std`/`app`/`cstd`/`core` full rechecks on edit; no AST/MIR
  serialization; zero-output-only module entries); no 60/60/35 ms edit /
  20 ms warm / compile-scale 25.7 s-vs-60 ms target claim. Compiler identity
  uses version/flavor/stamp/path/stat + head/tail fingerprint, **not full
  binary SHA-256**; debug shuffle replay relies on `FILE_ORDER_SEED` when set;
  hit replay uses exact captured byte streams; GC no advisory lock caveat.
  M1a integration gate was **4,763,968 B**; latest measured release gate
  **4,817,216 B / 5,000,000 B** pre-M1b; **release size NOT measured after
  M1b** and size-reduction implementation is in progress (do not claim final
  size); release LLVM **unbuilt/unmeasured**; `metrics.json` refreshed under
  OD-17 to 4,817,216 B / 917 ms / 58,812 KiB / 2026-12-28 (pre-M1b).
- **Contextual `par for` / `simd for` / `par simd for` + `distinct` (A1.17
  M1+M2, commit `9b7c2f5e1`; M3 not implemented/deferred/OD-08-gated — owner
  2026-12-28 prefers explicit user/agent-launched threads, no implicit thread
  launch, not approving M3 now):** additive contextual
  loop modifiers (no new lexer keyword/`TokenType`; `par`/`simd`/`distinct`
  remain identifiers elsewhere; `simd par for` and `reversed` on modified loops
  rejected `SAFE-PAR-001`); `&mut x`/`& x` for-in bindings on modified loops
  only (ordinary `for` unchanged); `distinct` parameter modifier with
  call-site disjointness proofs (inside/outside loops; non-pointer-like/
  receivers/generic masters rejected `SAFE-PAR-DIST-003`); read-only
  resolved-AST checker `MIRParallel` with stable `SAFE-PAR-001..006` and
  `SAFE-PAR-DIST-001..003`; deterministic sequential M1 lowering/parity with
  `MIRParallelLoop` metadata; M2 TCC check-free fixed-array counted
  `simd for`/`par simd for` accesses (revalidated, `mut_span` method checks
  retained) and LLVM `!llvm.loop vectorize.enable` metadata (CodegenMir
  syntax-checked only; **LLVM IR execution not run**); additive
  `lang/libs/std/src/parallel.ch` safe `vector<T>`/`mut_span<T>`
  `chunk`/`chunk_count` facade over `subview`/`size` (no existing std/`std.ch`
  edited; `api/std.txt` not edited — snapshot bookkeeping handed to final API
  snapshot/A1.19). **Targeted TCC at task time; final TCC matrix 2026-12-28
  verified full controlled TCC safety 284/284, libs 1041/1041, API 4/4,
  negative 1169/1169:** MIRTests **5817**;
  extracted positive **5/5** compiled+ran exit 0; negative **31/31** expected
  `SAFE-PAR-*` codes; emit-C probe bounds-fail refs **2 plain vs 0 simd**;
  ordinary/simd/par runtime audits `ok=true`, zero pthread/forbidden symbols/
  libs only `libc/libm/ld-linux/vdso`; release TCC **4,817,216 B / 5,000,000 B
  PASS** (**817,216 B over 4 MB goal**; final TCC matrix sample **917 ms /
  58,812 KiB**; release LLVM 0/stale; `metrics.json`
  stale 3,989,304 B). **Limitations:** all modified loops execute
  deterministically sequentially (identical results/order to plain `for`);
  **M3 real threads deferred/OD-08-gated** (no pthread/worker/scheduler/
  thread-pool/runtime/link flags; no speedup claim); reductions/captured mutable
  rejected; body source calls limited; modified loops in generic masters/
  `comptime`/`async`/lambdas rejected; custom `Iterable`/`Chunked`, global
  roots, nested modified loops rejected; elided-lifetime span captures not
  `Sync` for `par`; `mut_span` method bounds checks retained; no LLVM
  suites/LLVM IR execution/TSAN/ASAN/UBSAN; report header "no commit created"
  stale. Rollback: revert parser/AST/checker/metadata edits and delete
  `MIRParallel.{h,cpp}`, `ForExecKind.h`, `parallel.ch` and new tests/receipts;
  ordinary programs unchanged. Report:
  `docs/memory-safety-a1.17-parallel.md` (setup `5b9f137`; design
  `docs/memory-safety-a1.17-parallel-design.md`, `fb7601b` historical).
- **Wrapper escape summaries + narrow audit-gated annotations (A1.27, commit
  `6d344d80f`):** additive opt-in `@trusted_wrapper` (parameterless marker
  accepted only from committed embedded allowlist
  `compiler/frontend/TrustedWrapperAudit.h` keyed by module/path/qualified
  function name; no env/config/CLI fallback), `@noescape(param, ...)` and
  `@returns_scope(param, ...)`; metadata
  `ast/structures/WrapperEscapeMetadata.h` (`@returns_scope` populates existing
  A1.1/A1.2 `ExplicitFrom` origin metadata); TypeVerify body contract rejects
  escaping/storing/casting/forwarding classified parameters outside allowed
  callback/`@noescape` forwarding (`SAFE-TRUSTED-003`); MIR
  `MIRRegionSignature` carries the summary and `MIRBorrowCheck` consults it only
  when present (unannotated signatures keep exact pre-A1.27 hash/
  serialization/paths); new stable diagnostics `SAFE-TRUSTED-001..004`;
  `@trusted_wrapper` never changes `is_unsafe`/call-safety (annotated
  `unsafe func` still requires `unsafe`, `SAFE-UNSAFE-002`). New additive std
  API `std::with_borrowed_mut<T>` in `lang/libs/std/src/borrow_bridge.ch`
  backed by internal audit-listed `@retained @trusted_wrapper
  @noescape(ptr, callback) raw_invoke_mut<T>`; `std.txt` snapshot adds exactly
  2 additive lines, no existing std API changed. Targeted TCC at task time;
  final TCC matrix 2026-12-28 verified full controlled TCC safety 284/284,
  libs 1041/1041, API 4/4, negative 1169/1169: MIRTests **5811** (+24) at task
  time (5817 final matrix), targeted new safety **3/3**, targeted new
  negative **29/29**, existing origin/borrow smoke negative 154/154 + safety
  22/22, raw-surface unchanged 276 pre-existing with no `borrow_bridge.ch`
  entry; release TCC size gate final matrix PASS **4,817,216 B** (sample
  **917 ms / 58,812 KiB**; earlier A1.27 gate 4,493,184 B superseded).
  **Still not verified:** no LLVM build/tests, no ASAN/UBSAN, no pre-change
  compiler for a 5% compile-time sample; `audit-baseline.json` untouched/stale
  (OD-22; 96 modules/64 growth entries) and isolated `borrow_bridge` delta
  source-counted only. Limitations: reviewed
  allowlist is the promise (no arbitrary raw-pointer provenance/global-write
  analysis); no methods/extension/closure/extern/bodyless/async/variadic/
  explicit-lifetime/public-raw signatures; no function-pointer/indirect/extern
  summary propagation; conservative syntactic body contract; no runtime/env
  rollback toggle. Rollback: remove `borrow_bridge.ch` + its two allowlist
  entries, revert two additive `std.txt` lines and A1.27 frontend/typeverify/
  MIR hunks/tests; unannotated paths unchanged. Report:
  `docs/memory-safety-a1.27-wrapper-summaries.md` (design
  `docs/memory-safety-a1.27-wrapper-design.md`, `63e93ab`).
- **Optional capability manifests `caps` + opt-in enforcement (A1.13, commit
  `ee35a18c9`):** optional, non-repeatable top-level
  `caps { fs, net, env, process, unsafe, ffi }` in `chemical.mod` (order-
  independent, commas optional, empty `caps {}` accepted; absent = old
  unrestricted behavior); declared `caps` enforced per **defining module** via
  TypeVerify `CapabilityCheck` + independent MIR fail-closed `CallIndirect`/
  `DynamicCall` guard. Services `fs`/`net`/`env`/`process`, unsafe/raw surface,
  FFI/`@extern`/`@stdcall`; stable diagnostics `SAFE-CAP-001..007` and
  `SAFE-CAP-010..013`; declared `caps` with `link c`/`c_files` but no `ffi`
  rejected `SAFE-CAP-006`. CBI ABI-preserving propagation via
  `ModuleCapabilities.h`/`LabModule` capability fields + additive
  `Module.setCapabilities` (`ModuleOptions`/`LabModuleOptions` layout
  unchanged). Compile-time diagnostics only — no runtime metadata/guards; **no
  B7 downloaded/default-deny, no transitive capability summaries** (an uncapped
  dependency can internally use services and a capped caller may call it);
  service classification uses the committed built-in module-name table (empty
  scope); indirect/dynamic calls require all six capabilities (safe callbacks/
  interfaces rejected in capped modules unless all six granted; per-function
  capability annotations deferred); pointer detection is resolved/syntactic
  type-based, not whole-program provenance; checking skipped if normal type
  verification already failed; `intrinsics::embed_file` currently conservative
  under `fs`. Targeted TCC at task time; final TCC matrix 2026-12-28 verified
  full controlled TCC safety **284/284**, libs **1041/1041**, API **4/4**,
  negative **1169/1169**: MIRTests **5811** at task time (5817 final matrix),
  `scripts/caps-test.sh` **44 checks, 0 failed** (44/44 in final matrix),
  targeted new negative `caps_*` **25/25**; static final TCC audits: raw 276,
  API 276 raw + 2 `*_safe` partial `universal_cbi`, safety-audit 96 modules/64
  growth entries (OD-22). No LLVM build/tests, no ASAN/UBSAN. Main integration
  release gate final TCC matrix: release TCC **4,817,216 B / 5,000,000 B PASS**
  (sample **917 ms / 58,812 KiB**; earlier A1.13 gate 4,530,048 B), release
  LLVM **0/stale**; committed `metrics.json` stale. Rollback:
  remove `caps` statements (absent = old behavior) or revert `ee35a18c9`; no
  runtime/ABI migration; once first-party manifests use `caps`, older compilers
  cannot parse them (forward syntax). Report:
  `docs/memory-safety-a1.13-caps.md` (report header "No commits"/HEAD
  `6d344d80f` is stale bookkeeping; design
  `docs/memory-safety-a1.13-caps-design.md`, `a5ef0d8`, now implemented).
- **Tooling/evidence infrastructure:** competitive harness/receipt schema/
  gates (P0.3/P0.4); deletion-gate + usage-audit tooling (A1.24, verdict
  **NOT READY**); exploratory A1.20 ports for JSON (11), zlib+LZ4 (8),
  image (**8/8 measured**: 3 PNG + baseline JPEG 4:2:0 decode/encode + WebP
  VP8L decode/encode + safe-tier WebP VP8 lossy baseline keyframe decode exact
  RGB parity vs pinned Pillow/libwebp 1.5.0 oracle, chemical `1709fb4cc`; no
  unavailable workload), Goose/evaluations (20).
  Reports:
  `docs/memory-safety-a1.24-deletion-gate.md`,
  `docs/memory-safety-a1.20-json.md`,
  `docs/memory-safety-a1.20-compression.md`,
  `docs/memory-safety-a1.20-image.md`,
  `docs/memory-safety-a1.20-goose.md`.
- **Release A draft/audit preparation docs (docs only; no features):**
  feature guide + this changelog draft (A1.21a, DRAFT/NOT RELEASED);
  preliminary A1.21b no-breaking-leak audit
  (`docs/memory-safety-release-a-audit-preliminary.md`, **preliminary only,
  not sign-off**); evidence inventory
  (`docs/memory-safety-release-a-evidence-map.md`, inventory only — not
  audit/sign-off); DRAFT checklist update
  (`docs/memory-safety-release-checklist.md`, only 4 evidence boxes checked;
  Release B unchecked); C6 blog preparation/handoff
  (`docs/memory-safety-c6-blog-prep.md`, preparation only — not published);
  API compatibility fix implemented in `c315a1406` (report
  `docs/memory-safety-release-a-api-compat.md`; restored pre-A gzip void
  wrappers + `try_gz_*`, 7-arg `body_check` + `body_check_with_resolver`);
  pre-A compatibility corpus preparation committed in `9a4de02d7` (report
  `docs/memory-safety-compat-corpus.md`; `bench/competitive/compat-corpus/`
  runner + 14 programs; current TCC at `6d344d80f` 14/14 compile+run and repeat
  match 14/14, 0 mismatches/0 exceptions, `claim=false`); **preliminary pre-A
  baseline build + baseline-vs-current TCC comparison** recorded in
  `docs/memory-safety-pre-a-baseline-results.md` (setup `35f1a52`; JSON chemical
  `fc53b58b6`; baseline `6d2e95dd6` Release/TCC binary 13/14 with 1 known
  `07_origin_inference_default` compile-failure exception vs current 14/14,
  13 matched/1 mismatch/`claim=false`; current arm predates A1.17/live main
  stdlib); **final frozen baseline-vs-current TCC+LLVM parity still
  pending/blocked**; report "no
  commit" header stale); **final A1.21b audit artifact committed**
  `docs/memory-safety-release-a-audit.md` setup `c1ce8d7` — verdict **NOT
  READY TO TAG / NOT SIGNED OFF / blocked** (no confirmed breaking leak in
  inspected OD-23-approved work; 19 open items); A1.15 cache design spec
  (`docs/memory-safety-a1.15-cache-design.md`) is historical while **A1.15
  M1a+M1b are implemented/committed in `56a32aabf` + `d0d4b82c4`** (reports
  `docs/memory-safety-a1.15-cache.md` setup `ae08d92` and
  `docs/memory-safety-a1.15-m1b.md` setup `46a6d0e`; TCC `--check` bounded
  increment, LLVM M1b not integrated/tested; targeted tests + small exploratory
  receipts only; release size NOT measured after M1b, reduction in progress;
  see Added bullet above); A1.17
  parallel/SIMD design spec (`docs/memory-safety-a1.17-parallel-design.md`
  `fb7601b` historical) has **M1+M2 implemented/committed in chemical
  `9b7c2f5e1`** (report `docs/memory-safety-a1.17-parallel.md`, setup
  `5b9f137`; **M3 real-thread `par for` deferred/OD-08-gated**, deterministic
  sequential fallback, no speedup claim; report header "no commit created"
  stale); A1.27
  wrapper summaries (`6d344d80f`) and A1.13 optional caps (`ee35a18c9`;
  design `docs/memory-safety-a1.13-caps-design.md` now historical/implemented)
  were subsequently implemented/committed (see Added bullets above; full TCC
  matrix verified 2026-12-28 and post-fix debug LLVM libs/safety verified; no
  B7 default-deny/transitive summaries).

**Historical dated status addendum (2026-12-27, image VP8 decoder 8/8 + A1.15 WIP):**
The A1.20 image suite is now **8/8 measured** exploratory safe-tier workloads
(no unavailable workloads; report `docs/memory-safety-a1.20-image.md` updated
setup `d66fd1d`; chemical implementation `1709fb4cc`). New
`webp-vp8-decode` baseline keyframe 8-bit 4:2:0 lossy VP8 decoder achieves
**exact RGB parity** vs pinned Pillow/libwebp 1.5.0 oracle on 3840x2160
`photo.webp`: `max_diff=0`/`mean_abs=0`/`diff_bytes=0`, raw decoded sha256
`ca7c3da5…c0956`; exploratory 5-run median ~3396 ms vs 380 ms bar, RSS
39.86 MiB, compile 1538 ms, and **stripped size 1115.2 KiB > 1024 KiB gate
(honest loss)**. Existing 7 image rows preserved; `webp-vp8l-decode` still
misses the 1024 KiB gate at **1060.0 KiB**; all 8 rows miss their ms bars
(synthetic 4K fixtures, not comparable); all exploratory/no-claim
(`targets_met=false`, `claim=false`, hosts load/comparable=false), rivals
unavailable (Pillow oracle only). A1.15 implementation is **in progress/
uncommitted** (not complete/shipped), A1.17 stays design-only, A1.13 remains
implemented/committed `ee35a18c9`, A1.21b final audit was then pending (later
committed `c1ce8d7`, verdict NOT READY TO TAG / NOT SIGNED OFF), C6
preparation only, owner-gated items unchanged. Historical notes above remain
as history.

**Historical dated status addendum (2026-12-27, A1.15 M1a committed + M1b deferred; A1.17 in progress):**
A1.15 **M1a** (whole-job `--check` content-addressed incremental cache,
`build.lab.o` content-key/sidecar validation, diagnostic capture/counters,
corruption quarantine/GC and rollback) is **implemented and committed** in
chemical `56a32aabf` (report `docs/memory-safety-a1.15-cache.md`, setup
`ae08d92`; design `d06bb4b` historical; see Added bullet above). Targeted
verification only: `CacheTests` **299 checks OK**,
`scripts/test-incremental-cache.py` **87 checks OK**, MIRTests **5811**;
LLVM `process_job_gen` syntax-checked only; no full TCC/LLVM suites or
sanitizers. Small exploratory receipts
(`bench/competitive/results/a1.15-cache/`, 50 pkgs/21k LOC, 4/arm, shared
host, **`claim=false`**): warm no-op check **850.3 → 46.2 ms (18.4×)**, RSS
**35.9 → 13.8 MiB**, cold overhead **+4.9% median / +5.1% mean**;
comment/leaf/mid-body edits are full-job misses (~1.2–2.9% slower) — **M1b
per-module check cache/lazy declaration materialization is deferred**, so no
unrelated-module reuse or 60/60/35 ms edit / 20 ms warm target claim; the
compile-scale 25.7 s vs 60 ms target remains lost. Rollback
`CHEM_DISABLE_INCREMENTAL_CACHE=1` (legacy `build.lab` timestamp reuse, no
sidecar) or `--no-cache` (no cache dir); cache root
`<job.build_dir>/incremental-cache/v1` or `CHEM_INCREMENTAL_CACHE_DIR/v1`.
Compiler identity uses version/flavor/build stamp/path/stat tuple + head/tail
fingerprint, **not full binary SHA-256**; GC has no advisory lock (safe
derived-data prune; concurrent reader may miss/rebuild); debug shuffle replay
ordering relies on `FILE_ORDER_SEED` when set. Main integration release gate:
release TCC **4,763,968 B / 5,000,000 B PASS** (**763,968 B over the 4 MB
goal**; **+233,920 B vs prior A1.13 4,530,048 B**; sample compile **575 ms /
57,976 KiB** max RSS; release LLVM **0/stale**; committed `metrics.json` stale
at 3,989,304 B). **A1.17 M1/M2 implementation was then in progress/uncommitted (later committed `9b7c2f5e1`; M3 deferred/OD-08-gated)**
(not complete; design `fb7601b`; no committed syntax/runtime/feature claim;
OD-08 M3 owner-gated). A1.13/A1.27/API-compat/compat-corpus statuses,
DRAFT/NOT RELEASED status and all owner gates remain in force; historical
notes/addenda above remain as history.

**Historical dated status addendum (2026-12-27, preliminary pre-A baseline build + compatibility corpus):**
Pre-A baseline compiler build and preliminary baseline-vs-current
compatibility-corpus results are recorded in
`docs/memory-safety-pre-a-baseline-results.md` (setup `35f1a52`; JSON chemical
`fc53b58b6`: `chemical/bench/competitive/compat-corpus/results/baseline-vs-current-preliminary.json`).
Baseline worktree `/home/wakaztahir/work/Chemical/chemical-baseline-pre-a`
detached `6d2e95dd6bb3d7d72a4b3d6ee660b29dc5e7526a`
(`v0.6.10-21-g6d2e95dd6`) built Release/TCC-only at
`/var/tmp/chem-baseline-build/TCCCompiler` in 3:22.28 wall (max RSS 835,088
KiB): 4,017,976 B, sha256
`2b21c007cf13cd76e4a21e0fb6ee89bc5bec6b082cc0098dbf3e2d22d7bc06b2`; build log
retained (600,812 B, sha256
`c6fa1c8d5be3c907c4814b236a67b379f39259e2c21dae27ffe2eb8b7e2bdbf6`); runtime
`libs`/`packages/tcc` symlinks added to the build dir (no source/compiler
changes). Current arm snapshot was main release `cmake-build-release/TCCCompiler`
(HEAD `c74e0801535d8e9bc25a4c09644dd3c034f2ac74`, active/uncommitted changes;
4,763,968 B, sha256
`9a3eb95cc4c7c2753bfbe77d87e035eaf1e44c0ebe8c43a7b66b671acdbb0540`; **predates
A1.17** and used live main stdlib). Corpus 14 programs sequential
`--mode debug_quick --no-cache`: baseline **13/14** compile+run with 1 compile
failure (`07_origin_inference_default`, baseline rejects omitted output
lifetime with multiple input lifetimes at `src/main.ch:7:6`/`:11:6`; expected
additive A1.2 acceptance difference, not a runtime output mismatch) vs current
**14/14** compile+run; comparison `matched=13`/`mismatched=1`/
`programs_with_exceptions=1`/`ok=false`; deterministic repeat identical except
`generated_at`. JSON 32,017 B, sha256
`f8e272a5c7d25a7768d403ff1cbb8e0ba0c64d5a0a8578d1a4f2b9a45581dde2`, schema
`chemical.compat-corpus.comparison.v1`, `claim=false`, generated
`2026-12-27T18:36:50Z`. Baseline worktree/build retained for final audit; temp
work dir removed. This is **preliminary/exploratory evidence only, not
claim-grade and not final A1.21b certification**: current arm predates final
A1.17 and used live stdlib, no LLVM arm was built, and the final frozen
baseline-vs-current TCC+LLVM rerun with frozen binaries/resources remains
required after A1.17/owner release. A1.15 M1a/M1b, A1.17
in-progress/uncommitted, A1.13/A1.27/API-compat statuses, all owner gates and
DRAFT/NOT RELEASED remain unchanged; historical notes remain preserved.

**Historical dated status addendum (2026-12-27, A1.17 M1+M2 implemented/committed; M3 deferred/OD-08-gated; A1.21b final audit in progress):**
A1.17 **M1+M2** is implemented and committed in chemical `9b7c2f5e1` (report
`docs/memory-safety-a1.17-parallel.md`, setup `5b9f137`; design `fb7601b`
historical; see Added bullet above): contextual `par for`/`simd for`/`par simd
for`, `&mut x`/`& x` modified-loop bindings, `distinct` modifier + call-site
proofs, read-only `SAFE-PAR-*`/`SAFE-PAR-DIST-*` checker, deterministic
sequential M1 lowering/parity, M2 check-free fixed-array counted simd loops
(`mut_span` method checks retained) + LLVM `!llvm.loop vectorize.enable`
metadata (syntax-checked only), additive `std::parallel`
`vector`/`mut_span` `chunk`/`chunk_count` facade in `parallel.ch` (no existing
std file/`std.ch` edited; `api/std.txt` not edited; snapshot bookkeeping handed
to final API snapshot/A1.19). Targeted TCC evidence only: MIRTests **5817**;
extracted positive **5/5** compiled+ran exit 0; negative **31/31** expected
`SAFE-PAR-*` codes; emit-C probe **2 plain vs 0 simd** bounds-fail refs;
ordinary/simd/par runtime audits `ok=true`, zero pthread/forbidden symbols/libs
only `libc/libm/ld-linux/vdso`; release size gate PASS **4,817,216 B /
5,000,000 B** (**817,216 B over 4 MB goal**; **+53,248 B** vs A1.15 4,763,968 B;
sample compile **465 ms / 58,236 KiB**; release LLVM **0/stale**); committed
`metrics.json` stale at 3,989,304 B. **No full TCC/LLVM suites, no LLVM IR
execution, no TSAN/ASAN/UBSAN.** **M3 real-thread `par for` deferred/
OD-08-gated** (`par for` deterministic sequential fallback; no pthread/worker/
scheduler/thread-pool/runtime/link flags; no speedup claim). Limitations:
reductions/captured mutable/body source calls limited; generic/comptime/async/
lambda modified loops rejected; elided-lifetime span captures not `Sync` for
`par`; `mut_span` checks retained; `parallel.ch` API snapshot pending; report
header "no commit created" stale. Updated counts: **33 completed implemented
(A1.17 bounded M1+M2; M3 deferred/OD-08-gated) / 3 partial (A1.15 M1a committed
+ M1b deferred; A1.20 exploratory/no claim-grade; A1.21 docs done/final audit
in progress) / 0 in-progress-uncommitted / 1 owner-gated (A1.23) / 0
design-only = 37**. All Phase A owner-approved implementation is in place
except A1.15 M1b deferred/A1.17 M3 OD-08-gated; A1.21b final audit in progress;
A1.23/B owner-gated; C6 not published; **0 claim-grade receipts**; all owner
gates and DRAFT/NOT RELEASED remain. Historical addenda above are preserved.

**Historical dated status addendum (2026-12-28, final TCC verification matrix + frozen TCC compatibility/API/layout audit recorded; superseded for final-audit status by the committed final audit artifact `docs/memory-safety-release-a-audit.md` setup `c1ce8d7` — verdict NOT READY TO TAG / NOT SIGNED OFF / blocked):**
The TCC-only final verification matrix report
`docs/memory-safety-release-a-final-audit-tcc.md` (setup `945fc08`) is
recorded on chemical `728aa1529`/docs `f7cb6d600` (compiler binary unchanged):
unit/aux MIRTests **5817**, CacheTests **299**, AllocatorTests OK,
`caps-test.sh` **44/44**, incremental cache **87**, API **4/4**; controlled full
TCC suites with direct runner `--jobs 2`: safety **284/284**, libs **1041/1041**,
API **4/4**, negative **1169/1169** (0 failed). Direct default-parallel runs
flaked (safety 280/284 then 282/284; libs 1040/1041; negative 1131/1169 then
1108/1169) because `scripts/test.sh -j N` does not forward concurrency to the
test runner (default 12-way); targeted/isolated retries and controlled reruns
passed; shared `/tmp` (`fs::raw::temp_dir`) also risks collisions. Static
audits: raw-surface exit 1 **276 pre-existing** offenders; `safety-audit.sh`
exit 1 **96 modules / 64 growth entries** (OD-22 stale/red); API sharpen audit
exit 1 276 raw + 2 `*_safe` names with partial `universal_cbi` coverage;
deletion-gate `--feature lifetimes --root .. --dry-run --json` exit 1 NOT READY
**35,630 legacy uses / 64 files** (OD-19/20/21 pending, evidence absent; bare
gate exit 2 needs `--feature`); release TCC size gate **PASS 4,817,216 B**
(sample **917 ms / 58,812 KiB**); committed `metrics.json` stale at
3,989,304 B.

**Frozen TCC compatibility/API/layout audit now recorded**
(`docs/memory-safety-release-a-compat-layout-api.md`, setup `7d0ed39`; result
JSON `chemical/bench/competitive/compat-corpus/results/baseline-vs-current-final.json`,
chemical `deea5764c`, 32,007 B, sha256
`fd1c8f60872fd2283e6b64b0d4e57a6d68e5b0029795c2a08ac63635a0e59405`): release TCC
sha256 `69388f122ca481f57aa3cdb2fd93c2d58b8c5446d2771374b64602148f36c61f`
(4,817,216 B) vs baseline `6d2e95dd6` TCC sha256
`2b21c007cf13cd76e4a21e0fb6ee89bc5bec6b082cc0098dbf3e2d22d7bc06b2` (4,017,976 B).
14-program corpus: **13 matched observables**, 1 expected additive mismatch
`07_origin_inference_default` (baseline compile fail rc1; current compiles/runs
rc0); deterministic second run/compare **0 compared-field mismatches** (only
path-bearing compiler stdout/stderr digests/timestamps varied). `09_layout_abi`
stdout byte-identical; direct probe values identical (`Option<&int>` 16/8,
string 32/8, function 80/16, enum 4/4, variant 12/4, `HasVariant` 20/4 offsets
shape 4/tail 16, `@repr("C")` `CRepr` 12/4 offsets 0/4/8, `[4]int` 16/4, vector
24/8, `Option<string>` 40/8). API snapshots: current **30/30 in sync**;
baseline tracked snapshots had pre-existing drift (16 stale files + missing
`universal_cbi.txt`); fresh baseline→current normalized diff additive only
(`std` **+216/0 removals**, `compression` +2 public `try_gz_*` with 3 private
helpers `void`→`bool`, `tls` +public unsafe `build_client_hello` same signature,
`universal_cbi` +4 internal helpers with public 7-arg `body_check` unchanged,
`lab` +`Module.setCapabilities`, `dom` body-only; **public removed/changed =
0**); restored void gzip and 7-arg `body_check` confirmed in source and emitted
C symbols/prototypes. Probe binaries had identical 66-symbol undefined set and
only `libc`/`ld-linux`/`vdso`; no new hidden runtime symbols (benchmark runtime
audit referenced, not rerun). Pre-existing red gates unchanged: API sharpen
audit rc1 **276 raw** + 2 `*_safe` + partial `universal_cbi` (baseline drift
pre-existing); raw-surface **276**; safety-audit OD-22 **96 modules / 64 growth
entries**; deletion gate **35,630/64 NOT READY**. Caveats: **TCC-only, not
final sign-off**; report header records chemical HEAD `f7cb6d600` vs result JSON
chemical `deea5764c` (binding discrepancy; release compiler hash `69388f…`
unchanged); `universal_cbi` remains omitted from API/unsafe-map scripts. **Full
LLVM final audit, ASAN/UBSAN/TSAN matrices, benchmark runtime re-audit,
exhaustive pre-A corpus, fresh TCC+LLVM size gate and final
`docs/memory-safety-release-a-audit.md` (A1.21b) remain blocked; that final
artifact was later committed (setup `c1ce8d7`) with verdict NOT READY TO TAG /
NOT SIGNED OFF.** A1.15 M1b/A1.17 M3 OD-08 remain deferred; A1.20
exploratory/no-claim; A1.23/B owner-gated; C6 not published; DRAFT/NOT RELEASED
status and all owner gates remain; historical addenda above preserved.

**Historical dated status addendum (2026-12-28, final LLVM verification matrix recorded; debug-only with known gaps; superseded for bcrypt/final status by later updates):**
The final LLVM verification matrix report
`docs/memory-safety-release-a-final-audit-llvm.md` (setup `65c6422`) is
recorded on clean chemical head `f7cb6d600` (mid-audit docs/bench commits
`deea5764c`/`a09a673e1`/`73fca67c6`; no source/test/baseline edits; final
worktree clean). One incremental debug LLVM build
(`cmake --build cmake-build-debug --target Compiler -j 2`): exit **0**,
elapsed **4:42.29**, max RSS ~1.51 GiB, **13,523 warning lines / 0 errors**;
fresh `cmake-build-debug/Compiler` **371,962,968 B**, sha256
`37e7cbeb5add463015603d8634ad6c71fff49af014d7a490fe4c8e3659ab6c33` (debug
binary; no release LLVM compiler exists and release LLVM remains
**0/stale/unmeasured**, so the 4 MB goal/5 MB ceiling does not apply to this
372 MB debug binary). Controlled direct `--skip-sequential --jobs 2` suites:
safety **284/284 pass** (10:16.47); libs **1040/1041** (~10 s, exit 1) with
deterministic LLVM-only failure `test_bcrypt_known_answer_cross_compat`
(known Python hash mismatch; TCC passes same test; failed twice full + 3/3
isolated; **investigation in progress/uncommitted — do not mark fixed**); API
**4/4 pass**. **Full 1169-test LLVM negative suite NOT run** (est ~48 min from
151-test/2.48 s per test rate, above the 15–20 min threshold); targeted
new-feature negative **151/151 pass** (6:14.54) plus representative
smoke/removed subset **44/44 pass** (0:44.70) = 195 executions / 0 failures.
Sanitizer probes are limited to 3 generated programs (`linear`,
`trusted_wrapper`, `parallel`) compiled `--sanitize=address,undefined` and
exited 0; compiler itself not instrumented, leak detection disabled
(`detect_leaks=0`), `safety-asan.sh` not run. SIMD IR: `--out-ll-all`
fixed-array `simd for` has `!llvm.loop !0` with
`llvm.loop.vectorize.enable = true` and runtime exit 0; no width/interleave
metadata; `--out-ll <path>` alone produced no file. Known pre-existing LLVM
moved-payload lambda probes still reproduce (named-function passes; TCC lambda
translation failure recorded); no controlled flakiness; temp logs cleaned;
builds/runners left in place. **Still pending:** bcrypt LLVM libs
investigation/fix, full LLVM negative, full ASAN/UBSAN/TSAN matrices, LLVM
API/layout/ABI recheck, benchmark runtime re-audit, exhaustive pre-A corpus,
fresh release TCC+LLVM size gate, and final
`docs/memory-safety-release-a-audit.md` (later committed as setup `c1ce8d7`,
verdict NOT READY TO TAG / NOT SIGNED OFF and not signed off). A1.15 M1b/A1.17
M3 OD-08 remain deferred; A1.20 exploratory/no-claim;
A1.23/B owner-gated; C6 not published; **0 claim-grade receipts**; DRAFT/NOT
RELEASED and all owner gates remain; historical addenda above preserved.

**Historical dated status addendum (2026-12-28, bcrypt LLVM array-row-stride miscompile fixed; post-fix debug LLVM verification recorded libs 1041/1041 and safety 284/284; superseded for final-audit status by the committed final audit artifact `docs/memory-safety-release-a-audit.md` setup `c1ce8d7` — verdict NOT READY TO TAG / NOT SIGNED OFF / blocked):**
The pre-fix deterministic LLVM libs failure `test_bcrypt_known_answer_cross_compat`
is **root-caused and fixed**. It was an **LLVM-only** array-row indexing
miscompile introduced in `063ca495a`: `CodegenMir::resolve_addr` double-indexed
decayed `[M][N]T` row pointers. The fix (chemical commit `ed609b464`,
`compiler/CodegenMir.cpp` only; report
`docs/memory-safety-bcrypt-cross-compat.md`, setup `168f689`) passes the
expected pointee type so the inside-array GEP applies only to `&[N]T`,
restoring whole-row stride; **no test or library change**. Fix-time checks:
**16/16** bcrypt tests pass on TCC+LLVM, array-reference parity probe passes,
MIRTests **5817**, release TCC rebuild unchanged **4,817,216 B PASS** (sample
**902 ms / 58,480 KiB**). The post-fix verification report
`docs/memory-safety-bcrypt-postfix-llvm.md` (setup `1082192`) records debug
`cmake-build-debug/Compiler` **371,963,208 B** sha256
`453263be4efd9c98cb4c11ba64c245f9b0dd8b269cb80aca0acf9c985d785878` newer than
the fix/object: **full LLVM libs 1041/1041 pass** (9.59 s), **full LLVM safety
284/284 pass** (611.4 s), **0 flakes**, **16/16 bcrypt isolated**, identical
array-reference probe; read-only size gate PASS 4,817,216 B (report sample
911 ms / 58,428 KiB). This supersedes the pre-fix LLVM libs **1040/1041**
failure/"investigation in progress" status and prior final LLVM verification
results; the pre-fix report remains historical evidence. **Limits/pending:**
full LLVM negative suite (~48 min extrapolated; prior targeted 151/151 + 44/44
runs were not rerun post-fix and remain historical), post-fix API/negative/
other LLVM runners were not rebuilt/rerun post-fix, TCC suites were unchanged/
not rerun (prior full TCC pass stands), sanitizer matrices remain limited/not
full, and LLVM verification is **debug-only** (no release LLVM binary; release
LLVM remains **0/stale/unmeasured**) with no release sign-off. Final A1.21b
artifact `docs/memory-safety-release-a-audit.md` was later **committed (setup
`c1ce8d7`)** with verdict **NOT READY TO TAG / NOT SIGNED OFF / BLOCKED** (no
confirmed breaking leak in inspected approved work; 19 open items);
DRAFT/NOT RELEASED, **0 claim-grade receipts**, OD-13/17/22/01/19/20/21 and B
gates, A1.15 M1b/A1.17 M3 OD-08 deferrals, C6 preparation only (not
published) and stale `metrics.json` (3,989,304 B) remain.
Historical addenda above preserved.

### Changed (internal/non-breaking)

- Range analysis facts and post-CFG check elision are internal, gated and only
  prove-removed checks; survivors unchanged. Layout facts/solver are not used
  by emitters; public layouts/ABI unchanged.
- Alias metadata adds LLVM parameter/return attrs and C `restrict` only for
  proven safe eligible signatures; no signature/ABI change. Closure stack and
  construct-in-destination preserve observable outputs, drop counts/timing and
  public callable/aggregate layouts; allocator sharding preserves `--jobs 1`
  byte identity (pre-existing `--jobs >1` non-byte-identical emission remains).
- Module-policy effect fixes apply only to modules explicitly opting into
  policies; async effect annotations remain rejected fail-closed; no std
  resources retagged.
- Incremental check cache (A1.15 M1a+M1b) is internal derived data for eligible
  `--check` jobs: output/exit semantics are unchanged (fresh runs still print
  live; hits replay the exact captured bytes), cache failures are ignored, and
  rollback `CHEM_DISABLE_INCREMENTAL_CACHE=1` / `--no-cache` disables it
  (legacy `build.lab` timestamp reuse; no cache dir under `--no-cache`); M1b
  adds TCC `--check` per-module `ModuleCheck` cache/interface Merkle hashes/
  whitelist body-elision/lazy declaration-only materialization with rollback
  `CHEM_DISABLE_CACHE_DECL_MATERIALIZATION=1`. No public API/ABI/layout/runtime
  change; LLVM M1b not integrated/tested (LLVM `process_job_gen` keeps M1a
  whole-job cache only); conservative whitelist/fallback/no 60 ms claim; release
  size NOT measured after M1b (latest measured 4,817,216 B pre-M1b, reduction
  in progress).
- **Linear types, call-site markers, caps, parallel/SIMD modifiers and wrapper
  annotations are opt-in/no-op by default:** A1.22 linear metadata/checking
  affects only declarations using `linear` and changes no layout/ABI/runtime;
  A1.25 markers are stripped parser-only acceptance with no enforcement/default
  change (markers emit no metadata for future B3); A1.13 `caps` is opt-in per
  module manifest (absent = old unrestricted behavior; declared enforced per
  defining module; compile-time diagnostics only, no runtime metadata/guards;
  no B7 default-deny); A1.17 `par for`/`simd for`/`par simd for` are contextual
  opt-in modifiers (no new lexer keyword; ordinary `for` unchanged; all
  modified loops lower deterministically in source order on the calling thread,
  `par for` sequential fallback with no thread/scheduler/runtime dependency;
  M3 real threads deferred/OD-08-gated) and `distinct` is opt-in with call-site
  checks; A1.27 `@trusted_wrapper`/`@noescape`/`@returns_scope` and
  `std::with_borrowed_mut` are additive/opt-in with unannotated signatures on
  exact pre-A1.27 paths and no hidden runtime change.
- **Final TCC verification matrix (2026-12-28, report
  `docs/memory-safety-release-a-final-audit-tcc.md`, setup `945fc08`; chemical
  `728aa1529`/docs `f7cb6d600`, compiler binary unchanged):** TCC unit/aux all
  passed — MIRTests **5817**, CacheTests **299**, AllocatorTests **OK**,
  `caps-test.sh` **44/44**, incremental cache **87**, API **4/4**. Controlled
  full TCC suites with direct runner `--jobs 2` (0 failed): safety **284/284**
  (251 s), libs **1041/1041** (14 s), API **4/4** (18 s), negative **1169/1169**
  (858 s). Direct default-parallel/`test.sh ... -j 4` runs flaked (safety
  280/284 then 282/284; libs 1040/1041; negative 1131/1169 then 1108/1169);
  targeted/isolated retries passed. `scripts/test.sh -j N` does **not** forward
  concurrency to the test runner (default 12-way); pass `--jobs 2` to the test
  binary for deterministic runs; shared `/tmp` (`fs::raw::temp_dir`) also
  collides across concurrent runs. Static audits: raw-surface exit 1 **276
  pre-existing** offenders; `safety-audit.sh` exit 1 **96 modules / 64 growth
  entries** (OD-22 stale/red); API sharpen audit exit 1 276 raw + 2 `*_safe`
  names with partial `universal_cbi` coverage; deletion-gate dry-run
  `--feature lifetimes --root .. --dry-run --json` exit 1 NOT READY **35,630
  legacy uses / 64 files** (OD-19/20/21 pending, evidence absent; bare gate
  exits 2 requiring `--feature`); release TCC size gate **PASS 4,817,216 B**
  (sample **917 ms / 58,812 KiB**); committed `metrics.json` stale at
  3,989,304 B.
- **Frozen TCC compatibility/API/layout audit (2026-12-28, report
  `docs/memory-safety-release-a-compat-layout-api.md`, setup `7d0ed39`; result
  JSON chemical `deea5764c`, sha256 `fd1c8f60…9405`, TCC-only, not final
  sign-off):** 14-program baseline-vs-current corpus 13 matched + 1 expected
  additive mismatch `07_origin_inference_default` (baseline compile fail rc1;
  current compiles/runs rc0), deterministic second run/compare 0 compared-field
  mismatches; `09_layout_abi` byte-identical + direct probe layout values
  identical (Option<&int> 16/8, string 32/8, function 80/16, enum 4/4, variant
  12/4, HasVariant 20/4 offsets shape 4/tail 16, `@repr("C")` CRepr 12/4 offsets
  0/4/8, `[4]int` 16/4, vector 24/8, Option<string> 40/8); current API
  snapshots **30/30 in sync**, baseline tracked drift 16/29 + missing
  `universal_cbi.txt` pre-existing, fresh baseline→current normalized diff
  additive-only (`std` +216/0 removals, `compression` +2 public `try_gz_*`/3
  private helpers `void`→`bool`, `tls` +public unsafe `build_client_hello` same
  signature, `universal_cbi` +4 internal/public 7-arg `body_check` unchanged,
  `lab` +`Module.setCapabilities`, `dom` body-only; public removed/changed 0),
  restored void gzip/7-arg `body_check` confirmed source+emitted C, probe
  binaries identical 66-symbol undefined set/no new hidden runtime symbols
  (benchmark runtime audit referenced, not rerun); report header chemical HEAD
  `f7cb6d600` vs result JSON `deea5764c` binding discrepancy noted.
  **Bcrypt LLVM libs failure fixed:** LLVM-only array-row indexing miscompile
  introduced in `063ca495a` (`CodegenMir::resolve_addr` double-indexed decayed
  `[M][N]T` row pointers); fix `ed609b464` (`compiler/CodegenMir.cpp` only;
  report `docs/memory-safety-bcrypt-cross-compat.md`, setup `168f689`) passes
  expected pointee type so inside-array GEP applies only to `&[N]T`, restoring
  whole-row stride; no test/library change (16/16 bcrypt TCC+LLVM, array probe
  pass, MIRTests 5817, release TCC rebuild unchanged **4,817,216 B PASS**,
  sample 902 ms/58,480 KiB). Post-fix debug LLVM report
  `docs/memory-safety-bcrypt-postfix-llvm.md` (setup `1082192`) records **full
  LLVM libs 1041/1041** (9.59 s), **full LLVM safety 284/284** (611.4 s), 0
  flakes, 16/16 bcrypt isolated, identical array probe; debug-only/no release
  LLVM; **full LLVM negative suite not run** (~48 min; prior targeted 151/151
  + smoke 44/44 not rerun post-fix). **Still pending:** full LLVM negative,
  post-fix API/other LLVM suites, LLVM API/layout/ABI recheck, full
  ASAN/UBSAN/TSAN matrices, benchmark runtime re-audit, exhaustive pre-A corpus
  and fresh TCC+LLVM release size gate remain pending/blocked. Full TCC
  safety/libs/API/negative and frozen TCC compatibility are recorded; final
  sign-off remains pending/blocked. Final audit artifact
  `docs/memory-safety-release-a-audit.md` is **committed (setup `c1ce8d7`)**
  with verdict **NOT READY TO TAG / NOT SIGNED OFF** (no confirmed breaking
  leak in inspected OD-23-approved work; 19 open items).
- **Verification state (full vs targeted):** historical last recorded full-suite totals on
  `main` before the final TCC matrix (A1.11/A1.19-era baseline; **not** rerun after
  A1.12/A1.13/A1.15 M1a/A1.17/A1.22/A1.25/A1.27): TCC/LLVM safety 269/269, TCC negative
  1036/1036, TCC libs 1040/1040, API 4/4, TLS 610/610 (TCC counts superseded by
  the final TCC matrix above; LLVM safety/libs superseded by the post-fix
  debug-only LLVM verification above, with full LLVM negative/API/other-suite/
  sanitizer caveats). Current MIRTests:
  **5817 checks** (+6 A1.17 M1+M2; 5811 at A1.15 M1a/A1.13/A1.27; A1.22 +20
  then 5787; A1.25 unchanged at 5787 task time). Targeted-only / historical per-task: A1.12 effect
  negative 82/82, effect safety probes 3/3 (full totals 1072/270 not run);
  A1.13 `caps-test.sh` **44 checks/0 failed**, targeted new negative `caps_*`
  **25/25**, raw-surface/other audits untouched/not rerun, no LLVM/full TCC
  suites/ASAN/UBSAN; A1.15 M1a `CacheTests` **299 checks OK**,
  `scripts/test-incremental-cache.py` **87 checks OK**, MIRTests 5811
  unchanged, LLVM `process_job_gen` syntax-checked only, small exploratory
  receipts only (no full TCC/LLVM suites, sanitizers, medium/large/LLVM
  benchmark); A1.22 linear safety 6/6 incl. 3 new/3 smoke (new linear 3/3),
  negative 26/26 incl. 21 new/5 smoke (new linear 21/21); A1.25 safety 6/6 incl.
  3 new/3 smoke, negative 17/17 new, emit-C plain-vs-marked byte-identical;
  A1.27 targeted new safety 3/3, targeted new negative 29/29, existing
  origin/borrow smoke negative 154/154 + safety 22/22, raw-surface unchanged
  276 pre-existing with no `borrow_bridge.ch` entry, API snapshot +2 additive
  lines, at task time TCC-only (post-fix debug LLVM safety/libs later passed;
  no full LLVM negative/ASAN/UBSAN/full TCC suite/compile-time 5% sample).
  Pre-A compatibility corpus preparation (`9a4de02d7`) is exploratory:
  current TCC 14/14 compile+run, repeat comparison 14/14 matched/0 mismatches/0
  exceptions, `claim=false`; a preliminary pre-A baseline build and
  baseline-vs-current TCC run is recorded (`35f1a52`,
  `memory-safety-pre-a-baseline-results.md`; JSON chemical `fc53b58b6`: baseline
  `6d2e95dd6` 13/14 compile+run with 1 known `07_origin_inference_default`
  compile-failure exception vs current 14/14, 13 matched/1 mismatch, `claim=false`,
  deterministic repeat; current arm predates A1.17 `9b7c2f5e1`/used live main
  stdlib), and final frozen baseline-vs-current TCC+LLVM parity is still
  pending final audit; no LLVM arm. **A1.17 M1+M2 targeted TCC at task time;
  final TCC matrix 2026-12-28 verified full controlled TCC safety 284/284,
  libs 1041/1041, API 4/4, negative 1169/1169:** MIRTests **5817**; extracted
  positive **5/5** compiled+ran exit 0; extracted negative **31/31** expected
  `SAFE-PAR-*` codes; emit-C bounds-fail refs **2 plain vs 0 simd**;
  ordinary/simd/par runtime audits `ok=true`, zero pthread/forbidden
  symbols/libs only `libc/libm/ld-linux/vdso`; release TCC **4,817,216 B
  PASS** (final TCC matrix sample **917 ms / 58,812 KiB**; release LLVM
  0/stale); **post-fix debug LLVM verification later passed full LLVM safety
  284/284 and libs 1041/1041** (`docs/memory-safety-bcrypt-postfix-llvm.md`,
  setup `1082192`; fix `ed609b464`), but no dedicated LLVM IR optimizer
  execution, full LLVM negative, or TSAN/ASAN/UBSAN; **M3 real-thread `par for`
  deferred/OD-08-gated** (`par` deterministic sequential fallback, no speedup
  claim). Frozen TCC compatibility/API/layout audit is now recorded (report
  `docs/memory-safety-release-a-compat-layout-api.md`, setup `7d0ed39`; result
  JSON chemical `deea5764c`, sha256 `fd1c8f60…9405`; TCC-only, no sign-off:
  13 matched + 1 expected additive mismatch, deterministic 0 compared-field
  mismatches, layout/ABI parity, API snapshots 30/30 sync/additive-only, 0
  public removed/changed, restored gzip/body_check source+emitted C, 66-symbol
  undefined set unchanged). Post-fix debug LLVM libs/safety verified; full LLVM
  negative/API/other suites, LLVM API/layout/ABI recheck, sanitizers, benchmark
  runtime re-audit and exhaustive pre-A corpus remain pending/blocked; final
  A1.21b audit artifact is committed `docs/memory-safety-release-a-audit.md`
  setup `c1ce8d7`, verdict **NOT READY TO TAG / NOT SIGNED OFF** (19 open
  items), so release sign-off remains pending/blocked. See
  `docs/memory-safety-progress.md` and per-task reports. Latest recorded release
  size gate **4,817,216 B** (final TCC matrix sample 917 ms / 58,812 KiB max
  RSS; prior A1.17 main integration gate sample 465 ms / 58,236 KiB; +53,248 B
  vs prior A1.15 4,763,968 B; 817,216 B over 4 MB goal; release LLVM
  **0/stale**;
  prior A1.15 4,763,968 B was +233,920 B vs A1.13 4,530,048 B, which was
  +36,864 B vs A1.27 4,493,184 B, which was +143,360 B vs 4,349,824 B
  cumulative A1.22/A1.25/A1.27; prior 4,349,824 B was A1.11-A1.22/A1.25 era;
  A1.25/API compat had no fresh gate). Committed
  `metrics.json` remains stale at 3,989,304 B.

### Safety rules/tests

- New stable diagnostic families added by completed work: `SAFE-ORIGIN-001..009`
  (A1.2/A1.1/A1.5), `SAFE-CHECKFREE-001..003` (A1.4), `SAFE-CAP-001..007` and
  `SAFE-CAP-010..013` (A1.13), `SAFE-LINEAR-001..003` (A1.22),
  `SAFE-CALLMODE-001..004` (A1.25), `SAFE-PAR-001..006` and
  `SAFE-PAR-DIST-001..003` (A1.17), `SAFE-TRUSTED-001..004` (A1.27), and
  A1.23 `SAFE-LIFETIME-001` (`--deny-legacy-lifetimes`, default off; verified on
  both backends, committed chemical `e96d8c479`); existing
  `SAFE-BORROW-*`/`SAFE-LIFE-*`/`SAFE-SEND-*`/`SAFE-VIS-*` and effect codes
  are exercised by new positive/negative tests. No invented codes. A1.23 adds
  `scripts/tests/test_migrate_lifetimes.py` (18/18 pass) and
  `lang/tests/migration/lifetimes/**` (8 golden cases, 11 strict negatives, 2
  manual-review refusals); deletion-gate tests 20/20; feature-usage audit
  self-test OK and `--summary` CLEAN 0 uses.
- Added safety/negative/lib/API tests across A1.1–A1.14/A1.16/A1.18/
  A1.19/A1.22/A1.25/A1.26/A1.27 plus P0.5/P0.7/baseline/security fixes; no
  existing test/baseline deleted/relaxed. A1.13 added `lang/tests/negative/src/
  caps.ch` (25 targeted negative tests) + two dependency fixtures +
  `scripts/caps-test.sh` (44 checks) + `lang/docs/capabilities.md` (targeted
  TCC at task time; full TCC matrix 2026-12-28 verified safety 284/284, libs
  1041/1041, API 4/4, negative 1169/1169; post-fix debug LLVM safety/libs
  verified, full LLVM negative pending); A1.22 added 3 safety
  + 21 negative linear tests (targeted TCC at task time; full TCC matrix
  verified and post-fix debug LLVM safety/libs verified, full LLVM negative
  pending); A1.25 added 3 safety + 17 negative call-mode tests (targeted TCC at
  task time; full TCC matrix verified and post-fix debug LLVM safety/libs
  verified, full LLVM negative pending); A1.27
  added 3 safety + 29 negative trusted-wrapper tests (targeted TCC at task
  time; full TCC matrix verified and post-fix debug LLVM safety/libs verified,
  full LLVM negative pending); A1.17 M1+M2 added 5 safety
  tests (`parallel_loops.ch` 3, `parallel_loops_chunk.ch` 1, `distinct.ch` 1;
  extracted positive 5/5 exit 0) and 31 negative cases (`parallel_loops.ch` 22,
  `distinct.ch` 9; 31/31 expected `SAFE-PAR-*` codes) plus probes/receipts in
  `bench/competitive/results/a1.17-parallel/` (targeted TCC at task time; full
  TCC matrix verified 2026-12-28, no LLVM/LLVM-IR/TSAN/ASAN/UBSAN); A1.15 M1a
  added `CacheTests` (299 checks) + `scripts/test-incremental-cache.py` (87
  checks) covering hashing/canonical source/key sensitivity/entry+diag
  corruption/GC/rollback/override and cold/warm/hit/miss/byte-identical
  diagnostic replay; A1.15 M1b extended `CacheTests` to **363 checks** (+64)
  and `scripts/test-incremental-cache.py` to **147 checks** (+60), MIRTests
  **5817** (SHA-256/body-elision/risk tokens, `ModuleCheckRecord` round-trip/
  rejection, module content/interface/check key sensitivity, module entry
  cache/coexist/corruption/toggle, quiet diagnostics, risk-flag memo;
  module-cache-only, unrelated/leaf comment+edit, signature diagnostic parity,
  mode/target/overflow/debug/test/build-arg/env/build-script/compiler-identity
  invalidation, materialization fallback for `pkg_gen`/`CHEM_DISABLE_CACHE_DECL_MATERIALIZATION=1`,
  re-export recursive materialization, module-entry corruption/quarantine and
  rollback env byte-identical cache tree). Targeted only; no full TCC/LLVM/
  sanitizer run for M1b and release size NOT measured after M1b. See per-task
  reports for exact commands/counts.
  Pre-A compatibility
  corpus preparation (`bench/competitive/compat-corpus/`) adds 14 programs +
  runner + exploratory result (`claim=false`); not compiled into release
  receipts and not part of test suites. Preliminary pre-A baseline build and
  baseline-vs-current TCC corpus result (`35f1a52`, `memory-safety-pre-a-baseline-results.md`;
  JSON chemical `fc53b58b6`: baseline 13/14 with 1 known
  `07_origin_inference_default` compile-failure exception vs current 14/14,
  13 matched/1 mismatch, deterministic repeat, `claim=false`; current arm
  predates A1.17/live main stdlib) is exploratory evidence only, not final audit
  evidence; the frozen TCC audit (`memory-safety-release-a-compat-layout-api.md`,
  setup `7d0ed39`; result JSON chemical `deea5764c`) records 13 matched + 1
  expected additive mismatch, deterministic 0 compared-field mismatches,
  layout/ABI parity and additive-only API snapshots (TCC-only, no sign-off);
  final frozen TCC+LLVM rerun and exhaustive pre-A corpus still required.
- Sanitizer/TSAN evidence: closure, arena, compact, alias, construct-dest,
  scope and layout probes clean where recorded (ASAN/UBSAN); A1.16 allocator
  unit tests clean plain/TSAN/ASAN+UBSAN, compiler TSAN reports **370
  pre-existing** symres/typecheck/MIR races outside allocator; A1.26 layout
  snapshots ASAN/UBSAN clean.
- Audit/baseline status (honest; final TCC matrix 2026-12-28):
  `safety-audit.sh` exits 1 on stale `audit-baseline.json` growth (**96
  modules / 64 growth entries**; earlier A1.19 63/11; OD-22 pending, baseline
  not updated; A1.27 `borrow_bridge.ch` additive delta source-counted only
  because report walker/cache did not reflect standalone file); raw-surface
  audit exits 1 with **276 pre-existing offenders** (0 in std/new files after
  A1.19 fix; no `borrow_bridge.ch` entry at A1.27; includes
  `universal_cbi::body_check` at `sym_res/body_check.ch:2172`); API sharpen
  audit exits 1 on pre-existing 276 raw + **2 `*_safe` names** with partial
  `universal_cbi` coverage (A1.27 `std.txt` snapshot adds 2 additive lines);
  deletion gate NOT READY (A1.23 implementation + final r3 verification
  complete, committed chemical `e96d8c479`; feature-usage audit CLEAN **0 uses
  / 0 files** in default scope, 1,999 scanned; original 35,630 legacy uses/64
  files = 44 migrated files + 18 HRTB probes archived out of repo + 2 exact
  intentional bench/compat fixtures excluded; gate dry-run still exit 1 NOT
  READY because OD-19/20/21 removal approvals are pending and
  `docs/evidence/deletion-gate/lifetimes` is absent; legacy accepted; B2
  removal not approved/no B2 removal; bare gate still exits 2 needing
  `--feature`); `--tcc --plugins` 1324/1328
  pre-existing failures; stale `web-component-typing` baseline unfixed.

### Performance (receipt links)

> All per-feature micros and A1.20 suite ports are **exploratory/no-claim**
> (`claim=false`/`targets_met=false`; host load gates failed, many rivals
> unavailable and corpora synthetic). No claim-grade receipt exists yet and no
> release benchmark table is generated. Do not cite these as claims. Losses
> and unavailable items are listed below.

| Claim / evidence | Suite / workload | Receipt / report | Status |
|---|---|---|---|
| Size gate | per-task release TCC build (`safety-sharpen-metrics.sh`) | per-task reports; `docs/memory-safety-progress.md`; `docs/memory-safety-release-a-final-audit-tcc.md` | PASS vs 5,000,000 B ceiling; latest measured release gate **4,817,216 B** pre-M1b (sample compile **917 ms / 58,812 KiB** max RSS; release LLVM 0/stale/unmeasured) = **817,216 B over 4 MB goal**; prior A1.17 main integration gate 4,817,216 B (sample 465 ms / 58,236 KiB; +53,248 B vs A1.15 4,763,968 B); **release size NOT measured after A1.15 M1b**, size-reduction implementation in progress (OD-15 pending); committed `metrics.json` refreshed under OD-17 to 4,817,216 B / 917 ms / 58,812 KiB / 2026-12-28 (pre-M1b; old 3,989,304 B stale); final TCC+LLVM size gate/LLVM arm pending |
| Parallel/SIMD loops + `distinct` probes (A1.17 M1+M2, tests only) | targeted TCC probes/tests + size + final TCC matrix + post-fix debug LLVM | `docs/memory-safety-a1.17-parallel.md`; `docs/memory-safety-release-a-final-audit-tcc.md`; `docs/memory-safety-bcrypt-postfix-llvm.md`; `chemical/bench/competitive/results/a1.17-parallel/` | **Exploratory/targeted at task time; final TCC matrix verified 2026-12-28, no perf claim:** MIRTests **5817**; extracted positive **5/5** exit 0; negative **31/31** expected `SAFE-PAR-*` codes; emit-C bounds-fail refs **2 plain vs 0 simd**; runtime audits ordinary/simd/par `ok=true`, zero pthread/forbidden symbols/libs only `libc/libm/ld-linux/vdso`; final controlled TCC safety **284/284**, libs **1041/1041**, API **4/4**, negative **1169/1169**; post-fix debug LLVM verification passed full LLVM safety **284/284** and libs **1041/1041** (`memory-safety-bcrypt-postfix-llvm.md`, setup `1082192`; fix `ed609b464`); release TCC **4,817,216 B PASS** (sample **917 ms / 58,812 KiB**; fix-time rebuild sample 902 ms/58,480 KiB; release LLVM 0/stale); **no dedicated LLVM IR optimizer execution, full LLVM negative, or TSAN/ASAN/UBSAN; M3 real-thread `par for` deferred/OD-08-gated (`par` sequential fallback, no speedup claim)**; limitations: reductions/captured mutable/body calls limited, generic/comptime/async/lambda modified loops rejected, span captures not `Sync` for `par`, `mut_span` checks retained, `parallel.ch` API snapshot pending; report header "no commit created" stale |
| Caps manifests/enforcement (A1.13, tests only) | `caps-test.sh` + negative caps + size + final TCC matrix + post-fix debug LLVM | `docs/memory-safety-a1.13-caps.md`; `docs/memory-safety-release-a-final-audit-tcc.md`; `docs/memory-safety-bcrypt-postfix-llvm.md`; `scripts/caps-test.sh` | Targeted TCC at task time; final TCC matrix 2026-12-28 verified `caps-test.sh` **44/44**, MIRTests **5817**, targeted negative 25/25, full controlled TCC safety **284/284**, libs **1041/1041**, API **4/4**, negative **1169/1169**; post-fix debug LLVM verification passed full LLVM safety **284/284** and libs **1041/1041** (`memory-safety-bcrypt-postfix-llvm.md`, setup `1082192`; fix `ed609b464`); release TCC **4,817,216 B PASS** (sample **917 ms / 58,812 KiB**; fix-time rebuild sample 902 ms/58,480 KiB; release LLVM 0/stale); no full LLVM negative/ASAN/UBSAN; no perf claim |
| Incremental check cache M1a+M1b (A1.15, commits `56a32aabf` + `d0d4b82c4`) | small 50 pkgs / 21k LOC, debug TCC, M1a ABBA 4/arm, M1b ABBAABBA 4/arm | `chemical/bench/competitive/results/a1.15-cache/`; `docs/memory-safety-a1.15-cache.md`; `docs/memory-safety-a1.15-m1b.md` | **Exploratory/no claim** (`claim=false`, shared host not CPU-pinned, not medium/large/LLVM): M1a warm no-op **850.3 → 46.2 ms (18.4×)**, RSS **35.9 → 13.8 MiB**, raw parity, cold +4.9% median/+5.1% mean, comment/leaf/mid full-job misses, signature replay byte-identical; **M1b** cold 1646.8 vs 1562.6 ms (+5.4%), warm **49.3 vs 901.2 ms (18.3×)**, comment-edit 393.1 vs 902.4 (0.436), leaf-body 393.0 vs 941.7 (0.417), mid-body 397.8 vs 952.5 (0.418), signature-break 402.7 vs 669.3 (0.602), raw parity warm/edit/signature, cold normalized pre-existing TCC warning; leaf edit parsed 6/54, full-checked 5, materialized `pkg_48`, 49/54 hits; debug binary 117,882,008 B; limits conservative whitelist/fallback (`std`/`app`/`cstd`/`core` full rechecks on edit; no AST/MIR serialization); no 60/60/35/20 ms target claim; targeted tests only (M1b `CacheTests` 363, python 147, MIRTests 5817; LLVM M1b not integrated/tested; `process_job_gen` keeps M1a whole-job cache only); rollback `CHEM_DISABLE_INCREMENTAL_CACHE=1`/`--no-cache` and `CHEM_DISABLE_CACHE_DECL_MATERIALIZATION=1`; release size NOT measured after M1b (latest measured 4,817,216 B pre-M1b, reduction in progress); compiler identity fingerprint not full binary SHA-256; GC advisory-lock caveat |
| Pre-A compatibility corpus + frozen TCC audit (A1.21b) | 14 programs, frozen release TCC `69388f…` vs baseline `6d2e95dd6` `2b21c0…` (+ earlier preliminary TCC) | `docs/memory-safety-compat-corpus.md`; `docs/memory-safety-pre-a-baseline-results.md` (`35f1a52`); `docs/memory-safety-release-a-compat-layout-api.md` (`7d0ed39`); `docs/memory-safety-release-a-audit.md` (`c1ce8d7`); `chemical/bench/competitive/compat-corpus/` (`9a4de02d7`; JSON `fc53b58b6` preliminary; `baseline-vs-current-final.json` chemical `deea5764c`, 32,007 B, sha256 `fd1c8f60872fd2283e6b64b0d4e57a6d68e5b0029795c2a08ac63635a0e59405`) | **Frozen TCC audit recorded — TCC-only, not final sign-off:** release TCC 4,817,216 B vs baseline 4,017,976 B; 14-program corpus **13 matched observables + 1 expected additive mismatch** `07_origin_inference_default` (baseline compile fail rc1; current compiles/runs rc0); deterministic second run/compare **0 compared-field mismatches** (only path-bearing compiler stdout/stderr varied); `09_layout_abi` byte-identical + direct probe layout values identical (Option<&int> 16/8, string 32/8, function 80/16, enum 4/4, variant 12/4, HasVariant 20/4 offsets shape 4/tail 16, `@repr("C")` CRepr 12/4 offsets 0/4/8, `[4]int` 16/4, vector 24/8, Option<string> 40/8); API snapshots 30/30 in sync/additive-only (baseline drift 16/29 + missing `universal_cbi.txt` pre-existing; public removed/changed 0); restored void gzip/7-arg `body_check` confirmed source+emitted C; 66-symbol undefined set unchanged/no new hidden runtime symbols (benchmark runtime audit referenced, not rerun); report header chemical HEAD `f7cb6d600` vs JSON `deea5764c` discrepancy noted; **final audit artifact committed `c1ce8d7` records LLVM arm, exhaustive pre-A corpus, ASAN/UBSAN/TSAN, benchmark runtime re-audit, fresh size gate and release sign-off as remaining blockers (verdict NOT READY TO TAG; 19 open items)**; earlier prelim JSON 32,017 B sha256 `f8e272a5…1dde2` baseline 13/14 vs current 14/14 |
| CLBG local baseline (P0.7) | 5 safe kernels | `chemical/bench/competitive/results/local-baseline-run/`; `docs/memory-safety-progress.md` | Exploratory; Chemical/C geomean 1.4549× slower (checked 1.5009×) vs ≤0.95× target **FAIL**; stripped size bars missed; clang-21 not 23; load gate failed |
| Compile-scale baseline (P0.8) | 1,045,000 LOC / 50 pkgs | `chemical/bench/competitive/results/compile-baseline/`; `docs/memory-safety-progress.md` | Exploratory; `--check` ~25.7 s vs 60 ms target **FAIL** (no persistent check cache at P0.8; A1.15 M1a+M1b committed `56a32aabf`+`d0d4b82c4` but small 50-pkg/21k-LOC exploratory receipts only — no 60 ms/compile-scale/claim-grade claim; LLVM M1b not integrated/tested; release size NOT measured after M1b); cold release 190.5 s LLVM vs 31.6 s Cargo; Blood/Go unavailable |
| Origin-inference compile latency (A1.5) | 5,000 functions, ABBA | `chemical/bench/competitive/results/origin-inference/`; `docs/memory-safety-a1.5-origin-integration.md` | Exploratory; inferred/explicit **1.2269×** check, **1.2243×** full compile; target ≤0.85× **FAIL**; load gate failed |
| Check-elision micro (A1.4) | 8-check accumulate | `chemical/bench/competitive/results/check-elision-micro/`; `docs/memory-safety-a1.4-check-elision.md` | Exploratory; 8/8 eliminated, emitted-C fail calls 8→0, branches 10→2; runtime ratio 0.9915 (noise/load failed); default path 0.97×, forced report path **1.67×** |
| Arena micro (A1.6) | 1M GenArena/Arena ops | `chemical/bench/competitive/results/arena-micro/`; `docs/memory-safety-a1.6-arena.md` | Exploratory; parity ok; GenArena ~141 ns/cycle, Arena ~147 ns/cycle, empty reset 5.8 ns; load failed |
| Compact micro (A1.8) | compact vs std | `chemical/bench/competitive/results/compact-micro/`; `docs/memory-safety-a1.8-compact-types.md` | Exploratory; layout 16/24/16/32 B verified; `str_read` 0.666×, `str_append` 1.564× slower, `str_clear` 4.989× slower; no perf claim |
| Closure-stack micro (A1.9) | 300k capture envs | `chemical/bench/competitive/results/closures-micro/`; `docs/memory-safety-a1.9-closures.md` | Exploratory; 300,000 malloc/free eliminated, emitted-C `make2_refs` 2→0; timing 0.364×/0.410× load failed; no claim |
| Alias facts micro/IR (A1.10) | sum64/add64/dot64 + CLBG | `chemical/bench/competitive/results/alias-facts/`; `docs/memory-safety-a1.10-alias-facts.md` | Exploratory; IR/C metadata verified; timing -0.38% noise; CLBG mixed; load failed; no claim |
| Construct-in-dest micro (A1.11) | struct/vector/Box | `chemical/bench/competitive/results/construct-dest-micro/`; `docs/memory-safety-a1.11-construct-in-dest.md` | Exploratory; `move_init` 28→0, spills 3→0, C assignments 524→351, `memset` +42; wall 0.922×, struct 0.648×; load failed; no claim |
| Scope concurrency micro/probes (A1.14) | 500 two-worker scopes | `chemical/bench/competitive/results/scope-micro/`; `docs/memory-safety-a1.14-scoped-concurrency.md` | Exploratory ~32.1 ms vs ~48.0 ms; TSAN/ASAN/UBSAN probes clean; runtime symbol diff empty; load failed; no claim |
| Allocator micro/compile-scale (A1.16) | 8-thread alloc + compile-scale | `chemical/bench/competitive/results/allocator-micro/`; `docs/memory-safety-a1.16-parallel-allocator.md` | Exploratory; 8-thread slowest alloc 1023.6→25.8 ns/op (39.6×), process wall 601→90 ms; medium cold-check 1.378× @jobs8; RSS +≤1.3%; jobs1 byte-identical; 370 pre-existing TSAN races; no claim |
| JSON suites (A1.20) | 11 workloads | `chemical/bench/competitive/results/a1.20-json/`; `docs/memory-safety-a1.20-json.md` | Exploratory/no claim; validated exploratory receipts; 11/11 exact parity Chemical==C-ref==Python oracle; `targets_met=null`; claim gate fails closed; synthetic fixtures; Blood/yyjson/simdjson **unavailable**; clang-21; load failed; C-ref not rival |
| zlib+LZ4 suites (A1.20) | 8 workloads | `chemical/bench/competitive/results/a1.20-compression/`; `docs/memory-safety-a1.20-compression.md` | Exploratory/no claim; 8/8 exact format/codec parity; synthetic 512 KiB fixture (not Silesia-12); rivals **unavailable**; stripped sizes **miss** (zlib ~994–1091 KiB vs 340 KiB; lz4 ~997–998 KiB vs 200 KiB); `targets_met=false`; load failed |
| Image suite (A1.20) | 8/8 measured (none unavailable) | `chemical/bench/competitive/results/a1.20-image/`; `docs/memory-safety-a1.20-image.md` | Exploratory/no claim; PNG decode/encode + VP8L decode/encode exact lossless parity, baseline JPEG 4:2:0 decode/encode **tolerance-based, not byte-exact** (decode max_diff≤4/mean_abs≤0.25; encode PSNR≥40 dB/mean_abs≤2.0/max_diff≤64), new `webp-vp8-decode` lossy VP8 baseline keyframe 8-bit 4:2:0 decoder (chemical `1709fb4cc`) **exact RGB parity** vs pinned Pillow/libwebp 1.5.0 oracle (`max_diff=0`/`mean_abs=0`/`diff_bytes=0`, raw sha256 `ca7c3da5…c0956`); all 8 ms bars **missed** (synthetic 4K fixtures not comparable; VP8 median ~3396 ms vs 380 ms bar, compile 1538 ms); RSS ≤80 MiB passes all 8 (VP8 39.86 MiB); stripped size 6/8 pass with **two losses: VP8 1115.2 KiB > 1024 KiB and VP8L 1060.0 KiB > 1024 KiB**; rivals unavailable (Pillow oracle only); host load/comparable=false; `targets_met=false` |
| Goose suites (A1.20) | 16 + 4 workloads | `chemical/bench/competitive/results/a1.20-goose/`; `docs/memory-safety-a1.20-goose.md` | Exploratory/no claim; 20/20 exact stdout parity against Python oracle; 3 runs+1 warmup; synthetic fixtures; Goose v2026.6/expert rivals **unavailable**; load failed; `targets_met=false` |
| Deletion gate (A1.24) | usage audit + gate | `docs/memory-safety-a1.24-deletion-gate.md`; `docs/memory-safety-release-a-final-audit-tcc.md`; `chemical/scripts/feature-usage-audit.py` | **NOT READY** (exit 1): final TCC matrix dry-run **35,630 legacy lifetime uses in 64 files** (bench 35,031, compiled 219, libs 316, tests 64; earlier A1.24 35,546/60); OD-19/20/21 pending; evidence dir absent; bare gate exit 2 needs `--feature`; 19 self-tests pass |

### Bug fixes

- **P0.5:** signed `++`/`--` overflow checks were missing; now emitted under
  `--checked-release`/`@overflow(trap)` (`docs/memory-safety-check-audit.md`).
- **Baseline blockers (MS-F1/F2/F3):** explicit-generic `Pin.from_raw<int>(null)`
  reaches `SAFE-UNSAFE-002`; declarations-only-module instantiation import-order
  link fix; missing `WEB-BODY-009` diagnostic added
  (`docs/memory-safety-baseline-fixes.md`).
- **P0.7:** fixed-array reference parameter miscompile/bounds/length checks;
  recursive `Option<Box<Node>>` drop glue (probe RSS 124,464→4,608 KB); float
  exponent literals; top-level `const` arithmetic + const-literal-cast
  regression (`docs/memory-safety-p0.7-fixes.md`).
- **Security:** TLS P-384 partial-malloc leak, `build_client_hello` capacity/
  canary bounds, targeted P-384 key wiping; gzip OOM propagation; DOM host
  string/handle/promise (awaited) leaks; remaining limits in
  `docs/memory-safety-security-fixes.md`.
- **A1.5:** five narrow origin-integration fixes (generic metadata loss,
  multi-origin aggregate/view/future loans, static literals, `DynamicCall`
  loans, aggregate `&self` receiver narrowing).
- **A1.12:** module effect policies now cover methods/generic masters; async
  per-effect diagnostics corrected; `AsyncFrameAlloc`/`AsyncAwait` fail-closed
  classification; inline asm rejected under `[no_alloc]`/`[no_blocking]`
  (opt-in policy).
- **A1.11:** borrow-check sret PlaceId/ValueId collision fixed.
- **A1.16:** allocator move assignment now destroys destination cleanup/ptr
  state before taking ownership.
- **A1.19:** 11 `scope.ch` raw-pointer helpers hardened to `public unsafe func`
  or non-public; safe API unchanged.
- **A1.7:** negative-test capture buffer enlarged 64 KiB→1 MiB static
  (harness fix; no expectation weakened).
- **A1.25 parser hole fix:** `var y = move x` previously silently dropped `x`;
  now rejected with `SAFE-CALLMODE-001` as part of optional call-site marker
  parsing.
- **LLVM array-row-stride miscompile (fixed `ed609b464`):** LLVM-only
  regression introduced in `063ca495a` where `CodegenMir::resolve_addr`
  double-indexed decayed `[M][N]T` row pointers; expected-pointee fix applies
  the inside-array GEP only to `&[N]T`, restoring whole-row stride (no test/
  library change; 16/16 bcrypt tests pass on TCC+LLVM, array-reference parity
  probe passes, MIRTests 5817, release TCC rebuild unchanged 4,817,216 B PASS
  sample 902 ms/58,480 KiB; report
  `docs/memory-safety-bcrypt-cross-compat.md`, setup `168f689`). Post-fix
  debug LLVM verification (`docs/memory-safety-bcrypt-postfix-llvm.md`, setup
  `1082192`) records full LLVM libs **1041/1041** (9.59 s), full LLVM safety
  **284/284** (611.4 s), 0 flakes, 16/16 bcrypt isolated, identical array
  probe; debug-only/no release LLVM; full LLVM negative not run (~48 min;
  prior 151/151 + 44/44 not rerun post-fix); API/negative/other LLVM runners
  not rebuilt/rerun post-fix; TCC suites unchanged/prior full pass.

### Migration

- None required for Release A (additive/opt-in only). Existing valid programs
  compile with the same observable semantics except the documented bug fixes;
  explicit lifetime syntax, legacy release defaults and existing std APIs
  remain accepted and unchanged. A1.22 `linear` and A1.25 `move`/`mut` markers
  are opt-in (no existing source needs changes; no std retagging; no call-mode
  enforcement); A1.13 `caps` manifest syntax is optional/opt-in (absent = old
  behavior; no first-party manifest uses `caps`), A1.17 `par for`/`simd for`/
  `par simd for` are contextual opt-in loop modifiers and `distinct` an opt-in
  parameter modifier (existing source needs no changes; M3 real threads deferred/
  OD-08-gated; `parallel.ch` methods are additive), and A1.27 wrapper annotations
  and `std::with_borrowed_mut` are new opt-in/additive names, no existing
  source needs changes. Once first-party manifests use `caps`, older compilers
  cannot parse them (forward syntax) — keep manifest migration separate.
- No removal (B2) is approved or implemented; legacy lifetime syntax remains
  accepted. A1.23 strict mode `--deny-legacy-lifetimes` (`SAFE-LIFETIME-001`)
  and `scripts/migrate-lifetimes.py` + golden corpus/tests are implemented and
  final-verified on both TCC and LLVM (committed chemical `e96d8c479`, push
  pending/upcoming); first-party migration is complete with feature-usage audit
  CLEAN **0 uses / 0 files** (1,999 scanned) and manual-review/archive caveats
  documented in `docs/memory-safety-migration-report.md` (migration tool 3
  false-positive manual refusals). The deletion gate still reports **NOT READY**
  (exit 1): `zero_legacy_usage` passes at 0 uses, but OD-19/OD-20/OD-21 removal
  approvals are pending and the evidence bundle
  (`docs/evidence/deletion-gate/lifetimes`) is absent; exact intentional
  bench/compat fixtures remain default-excluded/fail-closed allowlisted.
  Release B migration scaffolding remains pending; B2 removal not approved.
- **Compatibility item fixed additively (confirmed by frozen TCC audit):**
  preliminary A1.21b audit flagged two non-std public signature changes from
  Phase 0 fixes (gzip `gz_build_lengths`/`gz_assign_codes` void→bool;
  `universal_cbi::body_check` added resolver param); commit `c315a1406`
  restored the pre-A void wrappers over `try_gz_*` and the 7-arg `body_check`
  wrapper over `body_check_with_resolver`, with updated
  compression/universal_cbi snapshots and targeted tests. Frozen TCC audit
  (`memory-safety-release-a-compat-layout-api.md`, setup `7d0ed39`; result JSON
  chemical `deea5764c`) confirms exact prototypes/symbols in baseline/current
  emitted C, normalized public API removed/changed 0, current snapshots 30/30
  in sync/additive-only (`std` +216/0; baseline drift pre-existing), 14-program
  corpus 13 matched + 1 expected additive mismatch, deterministic 0
  compared-field mismatches, layout/ABI parity — TCC-only, not final sign-off.
  Legacy void gzip callers still cannot observe OOM; WEB-BODY-009 stays active
  on the compiler path. Final LLVM/ABI/full-suite recheck remains pending.

### Honest gaps/losses

- **No claim-grade performance/size/RSS evidence or release benchmark table;**
  all micros/suites are exploratory/no-claim, host load gates failed, many
  rivals/corpora are unavailable or synthetic. Claim gates fail closed.
- **Target misses/losses:** CLBG geomean 1.4549× slower vs ≤0.95×; stripped
  binary bars missed; origin-inference compile latency ~1.22× slower vs ≤0.85×
  (explicit honest loss); compile-scale `--check` ~25.7 s vs 60 ms target
  remains missed (A1.15 M1a+M1b committed `56a32aabf`+`d0d4b82c4` but small
  50-pkg/21k-LOC exploratory receipts only; no 60 ms/compile-scale/claim-grade
  claim; LLVM M1b not integrated/tested; release size NOT measured after M1b);
  all
  8 measured image ms bars missed
  (not comparable; synthetic fixtures), JPEG parity is tolerance-based not
  byte-exact (PNG/VP8L/VP8 exact `max_diff=0`), both VP8 (1115.2 KiB) and VP8L
  (1060.0 KiB) decode stripped sizes miss the 1024 KiB bar, rivals unavailable
  (Pillow oracle only); zlib/LZ4 stripped size bars missed; Goose/compression/image `targets_met=false`
  and JSON `targets_met=null` (claim gate fails closed).
- **Incremental check cache (A1.15 M1a+M1b):** small 50-package / 21k LOC
  exploratory M1a ABBA + M1b ABBAABBA only (`claim=false`); M1a warm no-op
  850.3 → 46.2 ms (18.4×), RSS 35.9 → 13.8 MiB, cold +4.9% median/+5.1% mean,
  edits full-job misses; M1b cold 1646.8 vs 1562.6 ms (+5.4%), warm 49.3 vs
  901.2 ms (18.3×), comment-edit 393.1 vs 902.4 (0.436), leaf-body 393.0 vs
  941.7 (0.417), mid-body 397.8 vs 952.5 (0.418), signature-break 402.7 vs
  669.3 (0.602), raw parity warm/edit/signature, cold normalized pre-existing
  TCC warning; leaf edit parsed 6/54, full-checked 5, materialized `pkg_48`,
  49/54 hits; debug TCC 117,882,008 B. 60/60/35 ms edit and 20 ms warm targets
  are **not claimed**; no medium/large/LLVM benchmark; LLVM `process_job_gen`
  keeps M1a whole-job cache only and M1b LLVM is not integrated/tested (syntax-
  checked only for M1a path); M1b limits conservative whitelist/fallback (`std`
  warnings, `app` risk token, non-whitelisted `cstd`/`core` full rechecks on
  edit; no AST/MIR serialization; module entries only for zero-output
  successes); existing per-module C/object timestamp caches unchanged (M2);
  rollback `CHEM_DISABLE_INCREMENTAL_CACHE=1`/`--no-cache` and
  `CHEM_DISABLE_CACHE_DECL_MATERIALIZATION=1`; compiler identity uses
  version/flavor/build stamp/path/stat tuple + head/tail fingerprint, **not full
  binary SHA-256** (same-stat in-place middle-of-file swap theoretical residual
  risk); diagnostics hit replay uses exact captured byte streams not structured
  re-render; debug multi-error shuffle ordering relies on `FILE_ORDER_SEED`
  when set; GC has no advisory lock (safe derived-data prune; concurrent reader
  may miss/rebuild); no claim-grade receipts; release size NOT measured after
  M1b (latest measured 4,817,216 B pre-M1b).
- **Parallel/SIMD loops + `distinct` (A1.17 M1+M2, committed `9b7c2f5e1`; M3
  not implemented/deferred/OD-08-gated — owner 2026-12-28 prefers explicit
  user/agent-launched threads, no implicit thread launch, not approving M3
  now):** `par for` is a deterministic sequential fallback in
  M1/M2 — real multi-thread M3 is **not implemented** and remains OD-08-gated
  (no pthread/Worker/scheduler/thread-pool/runtime/link flags; no parallel
  speedup claim or measurement); `simd for`/`par simd for` in TCC are
  same-thread check-free scalar requests (TinyCC does not auto-vectorize);
  LLVM vectorize metadata is emitted but **LLVM IR execution/optimizer testing
  was not run**; targeted TCC evidence only (MIRTests 5817, extracted positive
  5/5 exit 0, negative 31/31 expected codes, emit-C bounds refs 2→0,
  ordinary/simd/par runtime audits zero pthread/forbidden symbols only
  `libc/libm/ld-linux/vdso`; no full TCC/LLVM suites, no TSAN/ASAN/UBSAN);
  limitations: reductions/captured mutable writes rejected; body source calls
  limited to chunk pattern/`size`/`len`; modified loops in generic masters/
  `comptime`/`async`/lambdas rejected; custom `Iterable`/`Chunked`, globals as
  roots, `reversed`, nested modified loops rejected; elided-lifetime span
  captures are not `Sync` for `par`; `mut_span` indexing method checks
  retained; `parallel.ch` `vector`/`mut_span` `chunk`/`chunk_count` symbols
  not yet in `api/std.txt`; report header "no commit created" stale; no
  claim-grade receipts.
- **Compiler size:** 5 MB hard ceiling PASS (latest measured release gate
  **4,817,216 B** pre-M1b at A1.17 M1+M2/final TCC matrix, +53,248 B vs prior
  A1.15 4,763,968 B which was +233,920 B vs A1.13 4,530,048 B; sample compile
  **465 ms / 58,236 KiB** at task time and **917 ms / 58,812 KiB** in final TCC
  matrix; release LLVM **unbuilt/unmeasured**) but **817,216 B over the 4 MB
  goal**. **OD-15 pending/conditional (owner direction 2026-12-28):** further
  size reduction must be attempted before Release A ("try to decrease size
  wherever we can, at least try"); 4,817,216 B is not accepted as-is. Analysis
  `docs/memory-safety-size-reduction-analysis.md` (setup `46863c0`) identifies
  RELR ~143.6 KB, extended cold `-Os` list ~220–320 KB, static runtime/broader
  `-Os` options with risks; **release size NOT measured after A1.15 M1b**
  (latest measured value is pre-M1b) and size-reduction implementation is in
  progress. `metrics.json` refreshed under OD-17 (chemical `5da179610`:
  4,817,216 B / 917 ms / 58,812 KiB / 2026-12-28, pre-M1b; release LLVM
  `unbuilt/unmeasured` metadata with numeric 0 placeholder; old stale
  3,989,304 B superseded).
- **A1.4 gating cost:** ordinary builds do not elide checks unless opted in;
  forced report/elision path ~1.67× compile overhead on the sample; range
  analysis lacks cross-function/mixed-width/>64-bit/float precision.
- **Origin integration gaps:** async `@from` precision/ref-return limits, dyn
  borrowed-view/aggregate return lowering gap, `@from` non-generic struct parse
  limitation, unsafe by-ref closure returning reference mutation gap,
  function-type/closure signatures still legacy region/HRTB; full
  `scripts/safety-asan.sh` not run in A1.5.
- **Std/optimization gaps:** Arena no `TriviallyDrop`/O(1) clear, `Option<&mut T>`
  marker-loss workaround, malloc alignment; CompactVec/VarString u32 caps, no
  SSO, UTF-8 cost; no `iter_mut`/`get_many_mut`/`windows_mut`; scoped
  concurrency duplicate-`&mut`-capture/body-local-borrow gaps, no cancellation,
  task not linear, result `T:Send` inference; `&[N]T -> &[T]`/`@pure_drop`/
  `try_*` deferred; alias facts exclude aggregates/FFI/raw/unsafe ops; layout
  facts/solver not wired and lack MIR enum-member/`@repr("C")` metadata;
  closure stack only strict local direct-call shapes; construct-in-dest has
  fallbacks and extra `memset`s; effects async restrictions blocked on
  fallible frame allocation/effect-carrying future protocol, plugin/macro
  defaults not applied, `[pure]` is four-effect conjunction; A1.13 `caps` has
  **no transitive capability summaries/checks** (an uncapped local/std
  dependency can internally use `fs`/`unsafe`/FFI and a capped caller may call
  it), classifies services via the committed built-in module-name table with
  empty scope (unscoped local modules named `fs`/`net`/`environment`/`process`
  are conservatively classified as that service), requires **all six**
  capabilities for indirect/dynamic calls (safe callbacks/interfaces rejected
  unless all six granted; per-function capability annotations deferred), uses
  resolved/syntactic type-based pointer detection (not whole-program
  provenance), skips capability checks when ordinary type verification already
  fails, keeps `intrinsics::embed_file` conservative under `fs`, adds no B7
  default-deny, and has targeted TCC evidence plus post-fix debug LLVM
  safety/libs verification (debug-only; no full LLVM negative/ASAN/UBSAN;
  report header "No commits" stale); A1.22 `linear`
  rejects `linear enum`, rejects linear arguments to non-inline containers
  (`Box`/`vector`/spans), exempts/conservatively handles frozen std `Option`
  helper bodies (`is_some`/`is_none`), and has no std resource retagging; A1.25
  markers are parser-only/no-enforcement, drop metadata, do not synthesize
  `&mut`, and reject ambiguous `f(mut *p)`; A1.27 wrapper summaries/trusted
  annotations verify only the reviewed allowlist's promise (no arbitrary
  raw-pointer provenance/global-write analysis), reject methods/extensions/
  closures/extern/bodyless/async/variadic/explicit-lifetime/public-raw shapes,
  do not propagate summaries through function pointers/indirect/extern calls,
  use a conservative syntactic body contract, and have targeted TCC evidence
  plus post-fix debug LLVM safety/libs verification (debug-only; no full LLVM
  negative/ASAN/UBSAN/compile-time 5% sample; stale OD-22 audit baseline and
  source-counted `borrow_bridge` delta); LLVM debug miscompile of moved
  destructor payloads through `Option.map`/`result_or_else` is
  pre-existing/unfixed.
- **Process/audit gaps (updated 2026-12-28):** OD-13 and OD-01 (plus
  OD-19/20/21 and all B) pending; **OD-17 approved/done 2026-12-28** (report
  `docs/memory-safety-od17-docs-cleanup.md` setup `c1fa056`; metrics chemical
  `5da179610` refreshed; README index links, research dated corrections
  preserving old claims as history, 8 report addenda); **OD-22 approved/done
  2026-12-28** (reviewed re-baseline chemical `bce619419`: only 64 growth
  entries / 17 totals across 96 modules; script unchanged; `safety-audit.sh`
  now **exit 0 / 96 modules / 0 growth**; report
  `docs/memory-safety-od22-rebaseline.md` setup `547fb0a`; rollback = revert
  `bce619419`); **A1.21b final audit
  artifact is committed** as `docs/memory-safety-release-a-audit.md` setup
  `c1ce8d7` with verdict **Release A NOT certified, NOT signed off, NOT READY
  TO TAG / blocked** (no confirmed committed breaking source/runtime leak in
  inspected OD-23-approved changes; 19-item register predates OD-17/OD-22
  resolution; remaining blockers: OD-13/01/19/20/21/B pending, raw/API
  pre-existing red, deletion gate NOT READY, release LLVM unbuilt/unmeasured,
  OD-15 size direction, A1.15 M1a+M1b now implemented/committed `d0d4b82c4`
  (TCC `--check` only, targeted tests, LLVM M1b not integrated/tested; release
  size NOT measured after M1b, reduction in progress; final audit needs
  update/re-audit after size/M1b/docs), A1.17 M3 not
  implemented/OD-08-gated, full LLVM negative/sanitizers/exhaustive corpus
  missing, 0 claim-grade receipts, C6 unpublished); evidence map is inventory
  only; checklist is DRAFT/not signed off with only 4 Release A evidence boxes
  checked (13 unchecked; Release B unchecked; final gate NOT PASSED); its two
  non-std signature exceptions were restored additively in `c315a1406` and
  verified by the frozen TCC and final audits (public removed/changed 0);
  `safety-audit.sh` now green under OD-22 approved reviewed re-baseline
  `bce619419` (**exit 0 / 96 modules / 0 growth**; script unchanged; prior red
  final TCC matrix 96 modules / 64 growth entries superseded, earlier 63/11);
  raw-surface 276
  pre-existing offenders; API sharpen audit 276 raw + 2 `*_safe` names with
  partial `universal_cbi` (frozen TCC audit confirms current snapshots 30/30 in
  sync/additive-only, baseline drift 16/29 + missing `universal_cbi.txt`
  pre-existing, public removed/changed 0, 14-program corpus 13 matched + 1
  expected additive mismatch with deterministic 0 compared-field mismatches,
  layout/ABI byte parity, 66-symbol undefined set unchanged; TCC-only, no final
  sign-off; header chemical HEAD `f7cb6d600` vs result JSON `deea5764c` noted);
  `--tcc --plugins` 1324/1328 pre-existing failures;
  stale web-component-typing baseline; pre-existing parallel
  symres/typecheck/MIR races (370 TSAN reports) and `--jobs >1` emitted
  C/binary not byte-reproducible; `metrics.json` refreshed under OD-17
  (`5da179610`) to 4,817,216 B / 917 ms / 58,812 KiB / 2026-12-28 (pre-M1b;
  release LLVM `unbuilt/unmeasured` with numeric 0 placeholder; old 3,989,304 B
  stale); final TCC matrix 2026-12-28 (pre-M1b) verified full controlled
  TCC safety 284/284, libs 1041/1041, API 4/4, negative 1169/1169 (0 failed;
  direct default-parallel runs flaked because `test.sh -j` is not forwarded to
  the runner); A1.13, A1.15 M1a+M1b, A1.17, A1.22, A1.25 and A1.27 still lack
  full LLVM/sanitizer/LLVM-IR evidence (A1.15 M1a+M1b: M1b targeted `CacheTests`
  363/integration 147/MIRTests 5817 only, no full suites/sanitizers, LLVM M1b
  not integrated/tested, `process_job_gen` keeps M1a whole-job cache only and
  syntax-only; no medium/large/LLVM cache benchmark; release size NOT measured
  after M1b, reduction in progress; A1.17
  no LLVM IR execution and M3 deferred/OD-08-gated, `parallel.ch` API snapshot
  pending; A1.13/A1.17/A1.27 also lack ASAN/UBSAN and A1.27 lacks compile-time
  5% sample; frozen TCC compat/API/layout audit recorded
  (`memory-safety-release-a-compat-layout-api.md`, setup `7d0ed39`; JSON
  chemical `deea5764c`: 13 matched + 1 expected additive mismatch, deterministic
  0 compared-field mismatches, layout/ABI parity, API snapshots 30/30 in
  sync/additive-only, public removed/changed 0, restored gzip/body_check
  source+emitted C, 66-symbol undefined set unchanged — TCC-only/no sign-off;
  header chemical HEAD `f7cb6d600` vs JSON `deea5764c` noted); LLVM API/layout/
  ABI/full-suite recheck, benchmark runtime re-audit and exhaustive pre-A
  corpus remain pending); pre-A compatibility corpus
  preparation (`9a4de02d7`) is exploratory 14/14 current-TCC compile/run +
  repeat match; preliminary pre-A baseline build/baseline-vs-current TCC run
  (`35f1a52`, `memory-safety-pre-a-baseline-results.md`; JSON chemical
  `fc53b58b6`) records baseline 13/14 with 1 known `07_origin_inference_default`
  compile-failure exception vs current 14/14, 13 matched/1 mismatch/`claim=false`,
  deterministic repeat (current arm predates A1.17 `9b7c2f5e1`/live main
  stdlib) —
  **final frozen TCC+LLVM baseline-vs-current parity still pending final
  audit** (no LLVM arm; frozen TCC arm now recorded separately); A1.13/A1.15/
  A1.17/A1.27 report headers still show
  no-commit/unchecked bookkeeping while
  `ee35a18c9`/`56a32aabf`/`d0d4b82c4`/`9b7c2f5e1`/`6d344d80f` exist.
- **Not yet shipped:** A1.15 M1a+M1b are committed (`56a32aabf` + `d0d4b82c4`;
  TCC `--check` only, targeted tests, LLVM M1b not integrated/tested; release
  size NOT measured after M1b, reduction in progress; no 60 ms/claim-grade
  claim), A1.17 M1+M2 (`par for`/`simd for`/`par simd for` + `distinct`) is
  committed (`9b7c2f5e1`, targeted TCC only) but **M3 real-thread `par for` is
  deferred and OD-08-gated** (`par for` deterministic sequential fallback, no
  speedup claim), A1.25 enforcement/B3
  call modes (`--deny-legacy-modes`; parser markers only shipped), A1.23
  migration (owner-gated), A1.21b final independent audit/release gate
  (artifact committed `docs/memory-safety-release-a-audit.md` setup `c1ce8d7`,
  verdict **NOT READY TO TAG / NOT SIGNED OFF / blocked**; predates M1b and
  needs update/re-audit after size/M1b/docs);
  OD-01 version/tag and all Release B items (B1–B10) remain
  pending/not started; C6 blog preparation only with 2026-12-28 addendum (not
  published; final receipts not started).
  A1.13 optional `caps` is implemented/committed (`ee35a18c9`, targeted TCC
  only) but B7 caps default-deny and transitive capability summaries are not
  shipped. Release A is a **draft** until audit and release gate.

---

## v1.0.0 — Release B (template — PLACEHOLDER, not released)

**Status:** **PLACEHOLDER — pending Release A, explicit owner approval, and the
deletion readiness gate.** Release B is the **single one-time breaking bundle**
(v1.0.0 per plan §2.5 unless owner decides otherwise). No B item may land
without its owner decision recorded in `docs/memory-safety-owner-decisions.md`,
full migration tooling/diagnostics, and (for removals) all deletion-gate
conditions met. If any condition is unmet, that legacy feature stays accepted
and the removal slips out of Release B.

### Breaking

> Placeholders from plan §2.2 (B1–B10). Every entry requires owner approval and
> migration evidence; B2 lifetime removal is **pending — no approval given** and
> waits until replacement/migration/probes/apps/benchmarks complete first.

- PENDING — B1: default checked bounds/overflow/div/shift/validity in release
  builds; checked release default; unchecked modes renamed/deprecated; explicit
  `@overflow(wrap)` opt-outs.
- PENDING — B2: lifetime syntax/HRTB removal (ONLY after deletion gate §2.4 and
  recorded owner approval); origin inference default/only surface; direct-ref
  loan fix. **Current decision: pending — no approval given.**
- PENDING — B3: enforce call-site `move`/`mut` (conditional on owner approval;
  recommendation keeps `&T`/`&mut T` type sigils).
- PENDING — B4: linear std resources list post-owner approval (`Fd`, `DirFd`,
  `Task`, `Shared<T>`, lock guards, `FutureHandle`, FFI handles) and consuming
  APIs.
- PENDING — B5: public niche/layout defaults and non-null reference ABI if
  approved after layout audit; `@repr("C")`/FFI layouts unchanged.
- PENDING — B6: non-escaping closures default (conditional on P0.6 audit and
  owner approval); escaping via explicit `std::function`/owned container.
- PENDING — B7: default-deny capability policy for downloaded dependencies
  (conditional on approval; local packages explicit).
- PENDING — B8: raw-surface offenders become `unsafe func` or checked view
  parameters (checked alternatives and callers migrated).
- PENDING — B9: any approved default enum/`vector`/`string`/`str` layout
  change (only if owner approves; versioned ABI/migration).
- PENDING — B10: removal/deprecation of legacy safe APIs if explicitly decided
  (prefer additive; none required by default).

### Migration

- PENDING — migration tool/diagnostics (`scripts/migrate-to-1.0.py` or
  `chemical migrate`) with dry-run default, diff, idempotence, comment/format
  preservation, stable diagnostic codes, and golden corpus under
  `lang/tests/migration/**` (before/after compile+run parity).
- PENDING — per-breaking-item migration notes and manual-review cases; do not
  mark migration complete until all first-party libraries/apps/examples/tests/
  benches/probes are migrated while legacy still worked in A.

### Rollback

- PENDING — Release A (`v0.7.x`) remains the stable rollback target until B
  migration is complete; B reverts as a whole branch if a soundness/ABI
  regression is found (no partial B). Caches are keyed by compiler
  version/target/mode/policy so rollback cannot reuse incompatible artifacts;
  receipts are invalidated on binary hash change and superseded claims are
  marked in generated reports.

### Performance (receipt links)

> Full core-12 fresh same-host claim-grade receipts only; failed targets fixed or
> claim removed; losses published; Bend excluded from runtime tables.

| Claim | Suite / workload | Receipt path | Status |
|---|---|---|---|
| PENDING | PENDING | PENDING | PENDING — no validated receipt |

### Honest gaps/losses

- PENDING — list all failed targets, losses, unavailable rivals, unapproved or
  deferred B items, and migration caveats.

---

## Post-B policy (v1.x)

After `v1.0.0`, normal **minor releases (`v1.x`) only**: stability, additive
improvements, performance work, and small bug fixes. No repeated breaking waves
and no default semantic/ABI/layout/API breaks. Any unavoidable break requires
explicit owner approval via a new major-version process, never a routine
release. Every feature/perf/size/safety claim still requires fresh validated
same-host receipts and the `bench_proof` gates; competitor pins and receipts are
refreshed per release; losses remain published.
